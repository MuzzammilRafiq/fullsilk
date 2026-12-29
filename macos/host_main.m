// FullBleed macOS NSApplication entrypoint, Apple Events, Menus, Document lifecycle & Silk IPC pump.
#import "host_shared.h"
#import <compression.h>

@interface FBOffscreenApplication : NSApplication
@end
@implementation FBOffscreenApplication
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy {
    return [super setActivationPolicy:NSApplicationActivationPolicyProhibited];
}
- (void)activateIgnoringOtherApps:(BOOL)flag {}
- (void)activate {}
@end

static NSData *FBDecompressLZMAFile(NSString *path) {
    NSData *raw = [NSData dataWithContentsOfFile:path];
    if (!raw.length) return nil;
    return [raw decompressedDataUsingAlgorithm:NSDataCompressionAlgorithmLZMA error:nil];
}

@implementation FBAppController

- (instancetype)init {
    self = [super init];
    if (self) {
        _tabs = [NSMutableArray array];
        _closedTabs = [NSMutableArray array];
        _nextTabId = 1;
        _activeTabIndex = 0;
        _viewMode = @"split";
        _editorTool = @"write";
        _detachedSide = @"";
        _showSidebar = NO;
        _showOutline = NO;
        _showFormatBar = NO;
        _showStatsBar = YES;
        _showFindBar = NO;
        _prefs = [NSMutableDictionary dictionary];
        _locations = [NSMutableArray array];
        _folderStyles = [NSMutableDictionary dictionary];
        _recentFiles = [NSMutableArray array];
        _customShortcuts = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSString *)bundledCliPath {
    NSString *res = [[NSBundle mainBundle] pathForResource:@"fullsilk" ofType:nil];
    return res ?: [NSProcessInfo processInfo].arguments.firstObject;
}

- (FBTabDocument *)activeDoc {
    if (self.activeTabIndex >= 0 && self.activeTabIndex < (NSInteger)self.tabs.count) {
        return self.tabs[self.activeTabIndex];
    }
    return nil;
}

- (void)loadPreferences {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *defaults = @{
        @"light_theme": @"Light",
        @"dark_theme": @"Dark",
        @"start_screen": @YES,
        @"zoom": @100,
        @"sync": @YES,
        @"numbers": @YES,
        @"code_numbers": @YES,
        @"slash": @YES,
        @"align_tables": @NO,
        @"remote_images": @YES,
        @"wrap": @YES,
        @"current": @YES,
        @"vertical": @NO,
        @"reverse": @NO,
        @"ratio": @50,
        @"initial": @"split",
        @"editor": @"write",
        @"tabs": @NO,
    };
    self.prefs = [defaults mutableCopy];
    NSDictionary *saved = [ud dictionaryForKey:@"Editor"];
    if (saved) [self.prefs addEntriesFromDictionary:saved];
    self.locations = [[ud stringArrayForKey:@"Locations"] mutableCopy] ?: [NSMutableArray array];
    self.folderStyles = [[ud dictionaryForKey:@"FolderStyles"] mutableCopy] ?: [NSMutableDictionary dictionary];
    self.recentFiles = [[ud stringArrayForKey:@"Recent"] mutableCopy] ?: [NSMutableArray array];
    self.customShortcuts = [[ud dictionaryForKey:@"CommandShortcuts"] mutableCopy] ?: [NSMutableDictionary dictionary];
    self.agentAccess = (uint64_t)[ud integerForKey:@"AgentAccess"];
    if (self.offscreenTesting) {
        NSString *envAcc = [NSProcessInfo processInfo].environment[@"FULLBLEED_TEST_ACCESS"];
        if (envAcc.length) self.agentAccess = (uint64_t)[envAcc integerValue];
    }
}

- (void)savePreferences {
    if (self.offscreenTesting) return;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setObject:self.prefs forKey:@"Editor"];
    [ud setObject:self.locations forKey:@"Locations"];
    [ud setObject:self.folderStyles forKey:@"FolderStyles"];
    [ud setObject:self.recentFiles forKey:@"Recent"];
    [ud setObject:self.customShortcuts forKey:@"CommandShortcuts"];
    [ud setInteger:(NSInteger)self.agentAccess forKey:@"AgentAccess"];
    NSDictionary *tInfo = FBJsonFromSilk(fb_silk_themes_json());
    if (tInfo[@"appearance"]) [ud setObject:tInfo[@"appearance"] forKey:@"Appearance"];
}

- (void)setAgentAccessLevel:(uint64_t)level {
    self.agentAccess = level;
    fb_silk_set_access(level);
    [self savePreferences];
}

- (void)syncTabsToSilk {
    NSMutableArray *arr = [NSMutableArray arrayWithCapacity:self.tabs.count];
    for (NSUInteger i = 0; i < self.tabs.count; i++) {
        FBTabDocument *d = self.tabs[i];
        if ((NSInteger)i == self.activeTabIndex && self.sourceText) {
            d.selection = self.sourceText.selectedRange;
        }
        [arr addObject:@{
            @"id": @(d.tabId),
            @"name": d.name ?: @"Untitled",
            @"path": d.path ?: @"",
            @"source": d.source ?: @"",
            @"revision": d.revision ?: @"",
            @"dirty": @(d.dirty),
            @"selStart": @(d.selection.location),
            @"selLen": @(d.selection.length),
        }];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:arr options:0 error:nil];
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"[]";
    fb_silk_sync_tabs(json.UTF8String, (size_t)MAX(0, self.activeTabIndex));
}

- (void)pullTabsFromSilk {
    NSDictionary *snap = FBJsonFromSilk(fb_silk_snapshot_tabs());
    if (![snap isKindOfClass:[NSDictionary class]]) return;
    NSArray *rawTabs = snap[@"tabs"];
    if (![rawTabs isKindOfClass:[NSArray class]] || rawTabs.count == 0) return;
    NSMutableArray<FBTabDocument *> *next = [NSMutableArray arrayWithCapacity:rawTabs.count];
    for (NSDictionary *t in rawTabs) {
        FBTabDocument *d = [[FBTabDocument alloc] init];
        d.tabId = [t[@"id"] unsignedLongLongValue];
        d.name = t[@"name"] ?: @"Untitled";
        d.path = t[@"path"] ?: @"";
        d.source = t[@"source"] ?: @"";
        d.revision = t[@"revision"] ?: [NSUUID UUID].UUIDString;
        d.dirty = [t[@"dirty"] boolValue];
        d.selection = NSMakeRange([t[@"selStart"] unsignedIntegerValue], [t[@"selLen"] unsignedIntegerValue]);
        if (d.tabId >= self.nextTabId) self.nextTabId = d.tabId + 1;
        [next addObject:d];
    }
    self.tabs = next;
    self.activeTabIndex = [snap[@"activeIndex"] integerValue];
    if ([self.viewMode isEqualToString:@"start"]) {
        self.viewMode = self.prefs[@"initial"] ?: @"split";
    }
    [self reloadActiveDocumentViews];
}

- (void)reloadActiveDocumentViews {
    FBTabDocument *doc = [self activeDoc];
    if (!doc) return;
    self.mainWindow.title = doc.name ?: @"FullSilk";
    [self.mainWindow setDocumentEdited:doc.dirty];
    NSRange savedSel = doc.selection;
    if (self.sourceText && ![self.sourceText.string isEqualToString:doc.source]) {
        self.sourceText.string = doc.source ?: @"";
        CGFloat zoom = ([self.prefs[@"zoom"] doubleValue] ?: 100.0) / 100.0;
        FBHighlightSourceTextView(self.sourceText, self.activeTheme, zoom);
    }
    doc.selection = savedSel;
    if (self.sourceText && NSMaxRange(savedSel) <= self.sourceText.string.length) {
        [self.sourceText setSelectedRange:savedSel];
        [self.sourceText scrollRangeToVisible:savedSel];
    }
    [self renderPreviewForActiveDoc];
    [self refreshTabStrip];
    [self refreshStats];
    [self layoutEditorArea];
    [self syncTabsToSilk];
}

- (void)renderPreviewForActiveDoc {
    FBTabDocument *doc = [self activeDoc];
    if (!doc || !self.previewText) return;
    NSDictionary *page = FBJsonFromSilk(fb_silk_parse_page(doc.source.UTF8String, doc.tabId, doc.editingProperties ? 1 : 0));
    if (![page isKindOfClass:[NSDictionary class]]) return;
    self.currentHeadings = page[@"headings"] ?: @[];
    CGFloat zoom = ([self.prefs[@"zoom"] doubleValue] ?: 100.0) / 100.0;
    __weak typeof(self) weakSelf = self;
    FBRenderPageIntoTextView(
        self.previewText,
        page,
        self.activeTheme,
        doc.path,
        [self.viewMode isEqualToString:@"visual"],
        [self.prefs[@"code_numbers"] boolValue],
        [self.prefs[@"remote_images"] boolValue],
        zoom,
        ^{ [weakSelf renderPreviewForActiveDoc]; }
    );
    [self refreshOutline];
}

- (void)textDidChange:(NSNotification *)notification {
    if (notification.object != self.sourceText) return;
    FBTabDocument *doc = [self activeDoc];
    if (!doc) return;
    doc.source = [self.sourceText.string copy] ?: @"";
    doc.dirty = YES;
    doc.revision = [NSUUID UUID].UUIDString;
    doc.selection = self.sourceText.selectedRange;
    [self.mainWindow setDocumentEdited:YES];
    CGFloat zoom = ([self.prefs[@"zoom"] doubleValue] ?: 100.0) / 100.0;
    FBHighlightSourceTextView(self.sourceText, self.activeTheme, zoom);
    [self renderPreviewForActiveDoc];
    [self refreshTabStrip];
    [self refreshStats];
    [self syncTabsToSilk];
}

- (void)textViewDidChangeSelection:(NSNotification *)notification {
    if (notification.object == self.sourceText) {
        FBTabDocument *doc = [self activeDoc];
        if (doc) doc.selection = self.sourceText.selectedRange;
        [self.sourceText setNeedsDisplay:YES];
        [self refreshStats];
        [self syncTabsToSilk];
    }
}

- (void)switchToMode:(NSString *)mode {
    self.viewMode = mode;
    if ([mode isEqualToString:@"write"] || [mode isEqualToString:@"visual"]) {
        self.editorTool = mode;
    }
    if (![mode isEqualToString:@"split"] && self.detachedSide.length > 0) {
        [self performCommand:@"dock"];
    }
    [self layoutEditorArea];
    [self renderPreviewForActiveDoc];
}

- (void)applyEditPlanJson:(NSString *)json {
    NSDictionary *plan = [NSJSONSerialization JSONObjectWithData:[json dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    if (![plan isKindOfClass:[NSDictionary class]]) return;
    if ([plan[@"changed"] boolValue]) {
        NSRange r = NSMakeRange([plan[@"start"] unsignedIntegerValue], [plan[@"length"] unsignedIntegerValue]);
        NSString *rep = plan[@"text"] ?: @"";
        if (NSMaxRange(r) <= self.sourceText.string.length) {
            [self.sourceText replaceCharactersInRange:r withString:rep];
            [self textDidChange:[NSNotification notificationWithName:NSTextDidChangeNotification object:self.sourceText]];
        }
    }
    NSRange nextSel = NSMakeRange([plan[@"caret"] unsignedIntegerValue], [plan[@"selected"] unsignedIntegerValue]);
    if (NSMaxRange(nextSel) <= self.sourceText.string.length) {
        [self.sourceText setSelectedRange:nextSel];
        [self.sourceText scrollRangeToVisible:nextSel];
    }
}

- (void)openMarkdownFiles:(NSArray<NSString *> *)paths inNewTabs:(BOOL)newTabs {
    for (NSString *p in paths) {
        if (!p.length) continue;
        // Reuse existing open tab if already open
        NSInteger existing = -1;
        for (NSUInteger i = 0; i < self.tabs.count; i++) {
            if ([self.tabs[i].path isEqualToString:p]) { existing = (NSInteger)i; break; }
        }
        if (existing >= 0) {
            self.activeTabIndex = existing;
            continue;
        }
        NSData *raw = [NSData dataWithContentsOfFile:p];
        if (!raw) continue;
        NSString *str = [[NSString alloc] initWithData:raw encoding:NSUTF8StringEncoding] ?: @"";
        BOOL crlf = [str containsString:@"\r\n"];
        NSString *norm = [str stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
        FBTabDocument *doc = [[FBTabDocument alloc] init];
        doc.tabId = self.nextTabId++;
        doc.name = p.lastPathComponent;
        doc.path = p;
        doc.source = norm;
        doc.savedSource = norm;
        doc.crlf = crlf;
        doc.dirty = NO;

        if (!newTabs && self.tabs.count == 1 && !self.tabs[0].dirty && self.tabs[0].path.length == 0 && self.tabs[0].source.length == 0) {
            self.tabs[0] = doc;
            self.activeTabIndex = 0;
        } else if (!newTabs && ![self.prefs[@"tabs"] boolValue] && self.tabs.count == 1 && !self.tabs[0].dirty) {
            self.tabs[0] = doc;
            self.activeTabIndex = 0;
        } else {
            [self.tabs addObject:doc];
            self.activeTabIndex = (NSInteger)self.tabs.count - 1;
        }
        // Record in recent files (max 6)
        [self.recentFiles removeObject:p];
        [self.recentFiles insertObject:p atIndex:0];
        if (self.recentFiles.count > 6) [self.recentFiles removeLastObject];
    }
    if ([self.viewMode isEqualToString:@"start"]) {
        self.viewMode = self.prefs[@"initial"] ?: @"split";
    }
    [self savePreferences];
    [self reloadActiveDocumentViews];
}

- (void)performCommand:(NSString *)op {
    if (!op.length) return;
    if ([op isEqualToString:@"settings"]) { [self showSettingsWindow]; return; }
    if ([op isEqualToString:@"quit"]) { [NSApp terminate:nil]; return; }
    if ([op isEqualToString:@"write"] || [op isEqualToString:@"split"] || [op isEqualToString:@"read"] || [op isEqualToString:@"visual"]) {
        [self switchToMode:op]; return;
    }
    if ([op isEqualToString:@"flipEditor"]) {
        [self switchToMode:[self.viewMode isEqualToString:@"visual"] ? @"write" : @"visual"]; return;
    }
    if ([op isEqualToString:@"sidebar"]) { self.showSidebar = !self.showSidebar; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"outline"]) { self.showOutline = !self.showOutline; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"format"]) { self.showFormatBar = !self.showFormatBar; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"stats"]) { self.showStatsBar = !self.showStatsBar; [self refreshStats]; return; }
    if ([op isEqualToString:@"find"]) {
        self.showFindBar = YES;
        [self layoutEditorArea];
        [self.mainWindow makeFirstResponder:self.findQueryField];
        return;
    }
    if ([op isEqualToString:@"sync"]) {
        self.prefs[@"sync"] = @(![self.prefs[@"sync"] boolValue]); [self savePreferences]; return;
    }
    if ([op isEqualToString:@"horizontal"]) { self.prefs[@"vertical"] = @NO; [self savePreferences]; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"vertical"]) { self.prefs[@"vertical"] = @YES; [self savePreferences]; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"swap"]) {
        self.prefs[@"reverse"] = @(![self.prefs[@"reverse"] boolValue]);
        NSArray *subs = [self.paneSplitView.subviews copy];
        if (subs.count == 2) {
            [subs[0] removeFromSuperview];
            [self.paneSplitView addSubview:subs[0]];
        }
        [self savePreferences]; [self layoutEditorArea]; return;
    }
    if ([op isEqualToString:@"balance"]) { self.prefs[@"ratio"] = @50; [self savePreferences]; [self layoutEditorArea]; return; }
    if ([op isEqualToString:@"detachRead"] || [op isEqualToString:@"detachWrite"]) {
        NSString *side = [op isEqualToString:@"detachRead"] ? @"read" : @"write";
        if ([self.detachedSide isEqualToString:side]) { [self performCommand:@"dock"]; return; }
        self.detachedSide = side;
        if (!self.detachedWindow) {
            self.detachedWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(200, 200, 620, 700)
                                                              styleMask:(NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskResizable)
                                                                backing:NSBackingStoreBuffered defer:NO];
            self.detachedWindow.delegate = self;
            self.detachedWindow.releasedWhenClosed = NO;
            [self.detachedWindow setFrameAutosaveName:@"FullBleedPane"];
        }
        NSScrollView *target = [side isEqualToString:@"read"] ? self.previewScroll : self.sourceScroll;
        [target removeFromSuperview];
        target.frame = self.detachedWindow.contentView.bounds;
        target.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        target.hidden = NO;
        [self.detachedWindow.contentView addSubview:target];
        self.detachedWindow.title = [side isEqualToString:@"read"] ? @"FullBleed — Preview" : @"FullBleed — Source";
        [self.detachedWindow makeKeyAndOrderFront:nil];
        [self layoutEditorArea];
        return;
    }
    if ([op isEqualToString:@"dock"]) {
        if (!self.detachedSide.length) return;
        NSScrollView *target = [self.detachedSide isEqualToString:@"read"] ? self.previewScroll : self.sourceScroll;
        [target removeFromSuperview];
        [self.paneSplitView addSubview:target];
        self.detachedSide = @"";
        [self.detachedWindow orderOut:nil];
        [self layoutEditorArea];
        return;
    }
    if ([op isEqualToString:@"larger"] || [op isEqualToString:@"smaller"] || [op isEqualToString:@"reset"]) {
        NSInteger z = [self.prefs[@"zoom"] integerValue] ?: 100;
        if ([op isEqualToString:@"larger"]) z = MIN(180, z + 10);
        else if ([op isEqualToString:@"smaller"]) z = MAX(70, z - 10);
        else z = 100;
        self.prefs[@"zoom"] = @(z);
        [self savePreferences];
        [self applyThemeToUI];
        [self refreshStats];
        return;
    }
    if ([op isEqualToString:@"new"] || [op isEqualToString:@"newTab"]) {
        FBTabDocument *doc = [[FBTabDocument alloc] init];
        doc.tabId = self.nextTabId++;
        [self.tabs addObject:doc];
        self.activeTabIndex = (NSInteger)self.tabs.count - 1;
        if ([self.viewMode isEqualToString:@"start"]) self.viewMode = self.editorTool ?: @"write";
        [self reloadActiveDocumentViews];
        return;
    }
    if ([op isEqualToString:@"close"]) {
        if (self.detachedWindow.isKeyWindow) { [self performCommand:@"dock"]; return; }
        if (self.tabs.count <= 1) { [self.mainWindow close]; return; }
        FBTabDocument *closing = self.tabs[self.activeTabIndex];
        [self.closedTabs addObject:closing];
        if (self.closedTabs.count > 20) [self.closedTabs removeObjectAtIndex:0];
        [self.tabs removeObjectAtIndex:self.activeTabIndex];
        if (self.activeTabIndex >= (NSInteger)self.tabs.count) self.activeTabIndex = (NSInteger)self.tabs.count - 1;
        [self reloadActiveDocumentViews];
        return;
    }
    if ([op isEqualToString:@"reopen"]) {
        if (self.closedTabs.count == 0) return;
        FBTabDocument *restored = self.closedTabs.lastObject;
        [self.closedTabs removeLastObject];
        [self.tabs addObject:restored];
        self.activeTabIndex = (NSInteger)self.tabs.count - 1;
        [self reloadActiveDocumentViews];
        return;
    }
    if ([op isEqualToString:@"prevTab"] || [op isEqualToString:@"nextTab"]) {
        if (self.tabs.count <= 1) return;
        NSInteger delta = [op isEqualToString:@"nextTab"] ? 1 : -1;
        self.activeTabIndex = (self.activeTabIndex + delta + (NSInteger)self.tabs.count) % (NSInteger)self.tabs.count;
        [self reloadActiveDocumentViews];
        return;
    }
    if ([op isEqualToString:@"open"]) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = YES;
        panel.canChooseDirectories = NO;
        panel.allowsMultipleSelection = YES;
        if ([panel runModal] == NSModalResponseOK) {
            NSMutableArray *paths = [NSMutableArray array];
            for (NSURL *u in panel.URLs) if (u.path) [paths addObject:u.path];
            [self openMarkdownFiles:paths inNewTabs:(paths.count > 1 || [self.prefs[@"tabs"] boolValue])];
        }
        return;
    }
    if ([op isEqualToString:@"openFolder"]) {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = NO;
        panel.canChooseDirectories = YES;
        if ([panel runModal] == NSModalResponseOK && panel.URL.path) {
            if (![self.locations containsObject:panel.URL.path]) {
                [self.locations addObject:panel.URL.path];
                [self savePreferences];
            }
            self.showSidebar = YES;
            if ([self.viewMode isEqualToString:@"start"]) self.viewMode = self.prefs[@"initial"] ?: @"split";
            [self layoutEditorArea];
            [self refreshSidebar];
        }
        return;
    }
    if ([op isEqualToString:@"save"] || [op isEqualToString:@"saveAs"]) {
        FBTabDocument *doc = [self activeDoc];
        if (!doc) return;
        NSString *dest = ([op isEqualToString:@"save"] && doc.path.length > 0) ? doc.path : nil;
        if (!dest) {
            NSSavePanel *sp = [NSSavePanel savePanel];
            sp.nameFieldStringValue = doc.path.length ? doc.path.lastPathComponent : @"Untitled.md";
            if ([sp runModal] != NSModalResponseOK || !sp.URL.path) return;
            dest = sp.URL.path;
        }
        NSString *outStr = doc.crlf ? [doc.source stringByReplacingOccurrencesOfString:@"\n" withString:@"\r\n"] : doc.source;
        NSError *err = nil;
        if ([outStr writeToFile:dest atomically:YES encoding:NSUTF8StringEncoding error:&err]) {
            doc.path = dest;
            doc.name = dest.lastPathComponent;
            doc.savedSource = doc.source;
            doc.dirty = NO;
            [self reloadActiveDocumentViews];
        }
        return;
    }
    if ([op isEqualToString:@"export"]) {
        FBTabDocument *doc = [self activeDoc];
        if (!doc) return;
        NSSavePanel *sp = [NSSavePanel savePanel];
        NSString *base = [doc.name stringByDeletingPathExtension];
        sp.nameFieldStringValue = [NSString stringWithFormat:@"%@.html", base.length ? base : @"Document"];
        if ([sp runModal] == NSModalResponseOK && sp.URL.path) {
            NSString *html = FBStringFromSilk(fb_silk_export_html(doc.name.UTF8String, doc.source.UTF8String));
            [html writeToFile:sp.URL.path atomically:YES encoding:NSUTF8StringEncoding error:nil];
        }
        return;
    }
    if ([op isEqualToString:@"print"]) {
        [self.previewText.layoutManager ensureLayoutForTextContainer:self.previewText.textContainer];
        [self.previewText print:nil];
        return;
    }
    if ([op isEqualToString:@"undo"]) { [self.sourceText.undoManager undo]; return; }
    if ([op isEqualToString:@"redo"]) { [self.sourceText.undoManager redo]; return; }

    // Formatting / insert commands delegated to Silk editing engine
    if ([self.viewMode isEqualToString:@"read"]) {
        [self switchToMode:[op isEqualToString:@"properties"] ? @"visual" : @"split"];
    }
    NSRange sel = self.sourceText.selectedRange;
    NSString *planJson = FBStringFromSilk(fb_silk_format_action(self.sourceText.string.UTF8String, op.UTF8String, sel.location, sel.length));
    [self applyEditPlanJson:planJson];
}

- (NSMenuItem *)menuItem:(NSString *)title op:(NSString *)op key:(NSString *)key mods:(NSEventModifierFlags)mods {
    NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:title action:@selector(menuInvoke:) keyEquivalent:key ?: @""];
    it.target = self;
    it.representedObject = op;
    it.keyEquivalentModifierMask = mods;
    return it;
}

- (void)menuInvoke:(NSMenuItem *)sender {
    if ([sender.representedObject isKindOfClass:[NSString class]]) {
        [self performCommand:sender.representedObject];
    }
}

- (void)buildMainMenu {
    NSMenu *bar = [[NSMenu alloc] init];
    NSEventModifierFlags cmd = NSEventModifierFlagCommand;
    NSEventModifierFlags shiftCmd = NSEventModifierFlagShift | NSEventModifierFlagCommand;

    // App menu
    NSMenuItem *appItem = [[NSMenuItem alloc] init];
    NSMenu *appMenu = [[NSMenu alloc] initWithTitle:@"FullSilk"];
    [appMenu addItemWithTitle:@"About FullSilk" action:@selector(orderFrontStandardAboutPanel:) keyEquivalent:@""];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItem:[self menuItem:@"Settings…" op:@"settings" key:@"," mods:cmd]];
    [appMenu addItem:[NSMenuItem separatorItem]];
    [appMenu addItemWithTitle:@"Hide FullSilk" action:@selector(hide:) keyEquivalent:@"h"];
    [appMenu addItemWithTitle:@"Quit FullSilk" action:@selector(terminate:) keyEquivalent:@"q"];
    appItem.submenu = appMenu;
    [bar addItem:appItem];

    // File menu
    NSMenuItem *fileItem = [[NSMenuItem alloc] init];
    NSMenu *fileMenu = [[NSMenu alloc] initWithTitle:@"File"];
    [fileMenu addItem:[self menuItem:@"New" op:@"new" key:@"n" mods:cmd]];
    [fileMenu addItem:[self menuItem:@"Open…" op:@"open" key:@"o" mods:cmd]];
    [fileMenu addItem:[self menuItem:@"Open Folder…" op:@"openFolder" key:@"o" mods:shiftCmd]];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItem:[self menuItem:@"Save" op:@"save" key:@"s" mods:cmd]];
    [fileMenu addItem:[self menuItem:@"Save As…" op:@"saveAs" key:@"s" mods:shiftCmd]];
    [fileMenu addItem:[self menuItem:@"Export HTML…" op:@"export" key:@"e" mods:shiftCmd]];
    [fileMenu addItem:[self menuItem:@"Print Preview / PDF…" op:@"print" key:@"p" mods:cmd]];
    [fileMenu addItem:[NSMenuItem separatorItem]];
    [fileMenu addItem:[self menuItem:@"Close Tab or Window" op:@"close" key:@"w" mods:cmd]];
    fileItem.submenu = fileMenu;
    [bar addItem:fileItem];

    // Edit menu
    NSMenuItem *editItem = [[NSMenuItem alloc] init];
    NSMenu *editMenu = [[NSMenu alloc] initWithTitle:@"Edit"];
    [editMenu addItem:[self menuItem:@"Undo" op:@"undo" key:@"z" mods:cmd]];
    [editMenu addItem:[self menuItem:@"Redo" op:@"redo" key:@"z" mods:shiftCmd]];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItem:[self menuItem:@"Find and Replace…" op:@"find" key:@"f" mods:cmd]];
    [editMenu addItem:[NSMenuItem separatorItem]];
    [editMenu addItemWithTitle:@"Cut" action:@selector(cut:) keyEquivalent:@"x"];
    [editMenu addItemWithTitle:@"Copy" action:@selector(copy:) keyEquivalent:@"c"];
    [editMenu addItemWithTitle:@"Paste" action:@selector(paste:) keyEquivalent:@"v"];
    NSMenuItem *pastePlain = [[NSMenuItem alloc] initWithTitle:@"Paste as Plain Text" action:@selector(pasteAsPlainText:) keyEquivalent:@"v"];
    pastePlain.keyEquivalentModifierMask = shiftCmd;
    [editMenu addItem:pastePlain];
    [editMenu addItemWithTitle:@"Select All" action:@selector(selectAll:) keyEquivalent:@"a"];
    editItem.submenu = editMenu;
    [bar addItem:editItem];

    // Format menu
    NSMenuItem *fmtItem = [[NSMenuItem alloc] init];
    NSMenu *fmtMenu = [[NSMenu alloc] initWithTitle:@"Format"];
    [fmtMenu addItem:[self menuItem:@"Bold" op:@"bold" key:@"b" mods:cmd]];
    [fmtMenu addItem:[self menuItem:@"Italic" op:@"italic" key:@"i" mods:cmd]];
    [fmtMenu addItem:[self menuItem:@"Strikethrough" op:@"strike" key:@"x" mods:shiftCmd]];
    [fmtMenu addItem:[self menuItem:@"Highlight" op:@"highlight" key:@"" mods:0]];
    [fmtMenu addItem:[self menuItem:@"Link" op:@"link" key:@"k" mods:cmd]];
    [fmtMenu addItem:[self menuItem:@"Inline Code" op:@"code" key:@"e" mods:cmd]];
    [fmtMenu addItem:[self menuItem:@"Code Block / Language…" op:@"fence" key:@"l" mods:shiftCmd]];
    [fmtMenu addItem:[self menuItem:@"Mermaid Diagram" op:@"diagram" key:@"" mods:0]];
    [fmtMenu addItem:[self menuItem:@"Equation" op:@"math" key:@"" mods:0]];
    [fmtMenu addItem:[self menuItem:@"Table" op:@"table" key:@"" mods:0]];
    [fmtMenu addItem:[self menuItem:@"Format Table" op:@"formatTable" key:@"" mods:0]];
    [fmtMenu addItem:[self menuItem:@"Document Properties" op:@"properties" key:@"" mods:0]];
    NSMenuItem *callItem = [[NSMenuItem alloc] initWithTitle:@"Callout" action:nil keyEquivalent:@""];
    NSMenu *callMenu = [[NSMenu alloc] initWithTitle:@"Callout"];
    [callMenu addItem:[self menuItem:@"Note" op:@"callout:NOTE" key:@"a" mods:shiftCmd]];
    [callMenu addItem:[self menuItem:@"Tip" op:@"callout:TIP" key:@"" mods:0]];
    [callMenu addItem:[self menuItem:@"Important" op:@"callout:IMPORTANT" key:@"" mods:0]];
    [callMenu addItem:[self menuItem:@"Warning" op:@"callout:WARNING" key:@"" mods:0]];
    [callMenu addItem:[self menuItem:@"Caution" op:@"callout:CAUTION" key:@"" mods:0]];
    callItem.submenu = callMenu;
    [fmtMenu addItem:callItem];
    fmtItem.submenu = fmtMenu;
    [bar addItem:fmtItem];

    // View menu
    NSMenuItem *viewItem = [[NSMenuItem alloc] init];
    NSMenu *viewMenu = [[NSMenu alloc] initWithTitle:@"View"];
    [viewMenu addItem:[self menuItem:@"Source" op:@"write" key:@"1" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Split" op:@"split" key:@"2" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Preview" op:@"read" key:@"3" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Visual" op:@"visual" key:@"4" mods:cmd]];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItem:[self menuItem:@"Toggle Sidebar" op:@"sidebar" key:@"b" mods:shiftCmd]];
    [viewMenu addItem:[self menuItem:@"Toggle Outline" op:@"outline" key:@"" mods:0]];
    [viewMenu addItem:[self menuItem:@"Formatting Toolbar" op:@"format" key:@"f" mods:shiftCmd]];
    [viewMenu addItem:[self menuItem:@"Status Bar" op:@"stats" key:@"/" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Synchronize Scrolling" op:@"sync" key:@"" mods:0]];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItem:[self menuItem:@"Side by Side" op:@"horizontal" key:@"" mods:0]];
    [viewMenu addItem:[self menuItem:@"Stack Vertically" op:@"vertical" key:@"" mods:0]];
    [viewMenu addItem:[self menuItem:@"Swap Panes" op:@"swap" key:@"r" mods:shiftCmd]];
    [viewMenu addItem:[self menuItem:@"Balance Panes" op:@"balance" key:@"" mods:0]];
    [viewMenu addItem:[self menuItem:@"Pop Out Preview" op:@"detachRead" key:@"p" mods:shiftCmd]];
    [viewMenu addItem:[self menuItem:@"Pop Out Editor" op:@"detachWrite" key:@"" mods:0]];
    [viewMenu addItem:[self menuItem:@"Dock Panes" op:@"dock" key:@"" mods:0]];
    [viewMenu addItem:[NSMenuItem separatorItem]];
    [viewMenu addItem:[self menuItem:@"Zoom In" op:@"larger" key:@"=" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Zoom Out" op:@"smaller" key:@"-" mods:cmd]];
    [viewMenu addItem:[self menuItem:@"Actual Size" op:@"reset" key:@"0" mods:cmd]];
    viewItem.submenu = viewMenu;
    [bar addItem:viewItem];

    // Tabs menu
    NSMenuItem *tabItem = [[NSMenuItem alloc] init];
    NSMenu *tabMenu = [[NSMenu alloc] initWithTitle:@"Tabs"];
    [tabMenu addItem:[self menuItem:@"New Tab" op:@"newTab" key:@"t" mods:cmd]];
    [tabMenu addItem:[self menuItem:@"Reopen Closed Tab" op:@"reopen" key:@"t" mods:shiftCmd]];
    [tabMenu addItem:[self menuItem:@"Previous Tab" op:@"prevTab" key:@"[" mods:shiftCmd]];
    [tabMenu addItem:[self menuItem:@"Next Tab" op:@"nextTab" key:@"]" mods:shiftCmd]];
    tabItem.submenu = tabMenu;
    [bar addItem:tabItem];

    [NSApp setMainMenu:bar];
}

- (void)handleGetURL:(NSAppleEventDescriptor *)event withReplyEvent:(NSAppleEventDescriptor *)replyEvent {
    NSString *urlStr = [event paramDescriptorForKeyword:keyDirectObject].stringValue;
    if (urlStr.length) [self handleDeepLinkURL:urlStr];
}

- (BOOL)application:(NSApplication *)sender openFile:(NSString *)filename {
    [self openMarkdownFiles:@[filename] inNewTabs:[self.prefs[@"tabs"] boolValue]];
    return YES;
}

- (void)application:(NSApplication *)sender openFiles:(NSArray<NSString *> *)filenames {
    [self openMarkdownFiles:filenames inNewTabs:(filenames.count > 1 || [self.prefs[@"tabs"] boolValue])];
    [sender replyToOpenOrPrint:NSApplicationDelegateReplySuccess];
}

- (BOOL)windowShouldClose:(NSWindow *)sender {
    if (sender == self.detachedWindow) {
        [self performCommand:@"dock"];
        return NO;
    }
    return YES;
}

- (void)applicationDidFinishLaunching:(NSNotification *)notification {
    NSDictionary *env = [NSProcessInfo processInfo].environment;
    self.offscreenTesting = [env[@"FULLBLEED_TEST"] length] > 0;
    [self loadPreferences];

    // Load bundled Themes.xz catalog & Languages.xz icon map
    NSString *themesXz = [[NSBundle mainBundle] pathForResource:@"Themes" ofType:@"xz"];
    NSData *catalogData = themesXz ? FBDecompressLZMAFile(themesXz) : nil;
    NSString *catalogJson = catalogData ? [[NSString alloc] initWithData:catalogData encoding:NSUTF8StringEncoding] : @"";
    if (catalogData) {
        self.catalogDict = [NSJSONSerialization JSONObjectWithData:catalogData options:0 error:nil];
    }
    NSString *langsXz = [[NSBundle mainBundle] pathForResource:@"Languages" ofType:@"xz"];
    NSData *langData = langsXz ? FBDecompressLZMAFile(langsXz) : nil;
    if (langData) {
        self.languageIcons = [NSPropertyListSerialization propertyListWithData:langData options:0 format:NULL error:nil];
    }

    // Initialize Silk core state + theme library
    NSString *themesDir = [NSHomeDirectory() stringByAppendingPathComponent:
                           self.offscreenTesting ? @"Library/Application Support/FullSilk/TestThemes"
                                                 : @"Library/Application Support/FullSilk/Themes"];
    [[NSFileManager defaultManager] createDirectoryAtPath:themesDir withIntermediateDirectories:YES attributes:nil error:nil];
    fb_silk_init(themesDir.UTF8String, catalogJson.UTF8String, self.offscreenTesting ? 1 : 0);

    NSAppearanceName best = [NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]];
    fb_silk_set_system_dark([best isEqualToString:NSAppearanceNameDarkAqua] ? 1 : 0);

    NSString *savedApp = [[NSUserDefaults standardUserDefaults] stringForKey:@"Appearance"];
    if (savedApp.length) {
        NSString *res = FBStringFromSilk(fb_silk_theme_use(savedApp.UTF8String));
        (void)res;
    }
    self.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());

    // Initial tab (only if AppKit did not already open a file before finishLaunching)
    if (self.tabs.count == 0) {
        FBTabDocument *doc = [[FBTabDocument alloc] init];
        doc.tabId = self.nextTabId++;
        [self.tabs addObject:doc];
        self.activeTabIndex = 0;
    }

    // Open CLI-passed files if any
    NSArray<NSString *> *args = [NSProcessInfo processInfo].arguments;
    NSMutableArray<NSString *> *initFiles = [NSMutableArray array];
    for (NSUInteger i = 1; i < args.count; i++) {
        NSString *arg = args[i];
        if (![arg hasPrefix:@"-"] && fb_silk_is_markdown_path(arg.UTF8String) != 0) {
            [initFiles addObject:arg];
        }
    }
    if (initFiles.count > 0) {
        self.viewMode = self.prefs[@"initial"] ?: @"split";
    } else if ([self.prefs[@"start_screen"] boolValue] && !self.offscreenTesting) {
        self.viewMode = @"start";
    } else {
        self.viewMode = self.prefs[@"initial"] ?: @"split";
    }

    // Register fullbleed:// URL scheme handler
    [[NSAppleEventManager sharedAppleEventManager] setEventHandler:self
                                                       andSelector:@selector(handleGetURL:withReplyEvent:)
                                                     forEventClass:kInternetEventClass
                                                        andEventID:kAEGetURL];

    [self buildMainMenu];
    [self setupMainWindow];
    if (initFiles.count > 0) {
        [self openMarkdownFiles:initFiles inNewTabs:(initFiles.count > 1)];
    } else {
        [self reloadActiveDocumentViews];
    }

    // Start local Unix socket agent server if enabled
    fb_silk_set_access(self.agentAccess);
    [NSTimer scheduledTimerWithTimeInterval:0.015 repeats:YES block:^(NSTimer * _Nonnull timer) {
        int32_t mask = fb_silk_poll_agent();
        if (mask & 1) {
            [self pullTabsFromSilk];
        }
        if (mask & 2) {
            self.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
            [self applyThemeToUI];
        }
    }];

    if ([env[@"FULLSILK_OPEN_SETTINGS"] length] > 0) {
        [self showSettingsWindow];
    }
    if (!self.offscreenTesting) {
        [NSApp activateIgnoringOtherApps:YES];
    }
}

- (void)applicationWillTerminate:(NSNotification *)notification {
    fb_silk_set_access(0);
    [self savePreferences];
}

@end

// C entrypoints invoked from Silk `main.silk`
int32_t fb_host_run_gui(int32_t argc, char **argv) {
    @autoreleasepool {
        BOOL offscreen = (getenv("FULLBLEED_TEST") != NULL);
        NSApplication *app = offscreen ? [FBOffscreenApplication sharedApplication] : [NSApplication sharedApplication];
        if (!offscreen) {
            [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        }
        FBAppController *delegate = [[FBAppController alloc] init];
        app.delegate = delegate;
        [app run];
    }
    return 0;
}

int32_t fb_host_open_files_in_app(const char *filesJson) {
    @autoreleasepool {
        if (!filesJson) return 1;
        NSData *data = [NSData dataWithBytes:filesJson length:strlen(filesJson)];
        NSArray *files = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![files isKindOfClass:[NSArray class]] || files.count == 0) return 1;
        NSString *bundlePath = [NSBundle mainBundle].bundlePath;
        NSMutableArray<NSString *> *args = [NSMutableArray arrayWithObjects:@"-a", bundlePath, nil];
        for (NSString *f in files) {
            [args addObject:[[NSURL fileURLWithPath:f] path]];
        }
        NSTask *task = [[NSTask alloc] init];
        task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/open"];
        task.arguments = args;
        NSError *err = nil;
        if (![task launchAndReturnError:&err]) return 1;
        [task waitUntilExit];
        return task.terminationStatus;
    }
}
