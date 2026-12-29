// FullBleed main window chrome matching the original design:
// Frameless 40pt top bar beside traffic lights, sleek Start Screen, 36pt bottom mode/status bar,
// 6-dot draggable split grip, Outline panel with rose active bar, and Locations sidebar.
#import "host_shared.h"

@implementation FBTabDocument
- (instancetype)init {
    self = [super init];
    if (self) {
        _name = @"Untitled";
        _path = @"";
        _source = @"";
        _savedSource = @"";
        _revision = [NSUUID UUID].UUIDString;
        _undoManager = [[NSUndoManager alloc] init];
    }
    return self;
}
@end

static NSView *FBHairline(NSRect frame, NSColor *color) {
    NSView *v = [[NSView alloc] initWithFrame:frame];
    v.wantsLayer = YES;
    v.layer.backgroundColor = color.CGColor;
    return v;
}

@implementation FBAppController (EditorWindow)

- (void)setupMainWindow {
    NSRect frame = NSMakeRect(120, 120, 1240, 800);
    if (self.offscreenTesting) frame = NSMakeRect(-4000, -4000, 1240, 800);
    NSWindowStyleMask style = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                              NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable |
                              NSWindowStyleMaskFullSizeContentView;
    self.mainWindow = [[NSWindow alloc] initWithContentRect:frame
                                                  styleMask:style
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
    self.mainWindow.title = @"FullSilk";
    self.mainWindow.titleVisibility = NSWindowTitleHidden;
    self.mainWindow.titlebarAppearsTransparent = YES;
    self.mainWindow.minSize = NSMakeSize(700, 480);
    self.mainWindow.delegate = self;
    [self.mainWindow registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
    if (self.offscreenTesting) self.mainWindow.colorSpace = [NSColorSpace sRGBColorSpace];

    NSView *root = self.mainWindow.contentView;
    root.wantsLayer = YES;

    // 1. Start screen view (full window canvas)
    self.startScreenView = [[FBFlippedView alloc] initWithFrame:root.bounds];
    self.startScreenView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    self.startScreenView.wantsLayer = YES;
    [root addSubview:self.startScreenView];

    // 2. Editor container
    self.editorContainerView = [[NSView alloc] initWithFrame:root.bounds];
    self.editorContainerView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    [root addSubview:self.editorContainerView];

    // Top bar (40pt, houses traffic lights + sidebar/folder icons + filename + Aa + export)
    self.topBarView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.topBarView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.topBarView];

    // Tab strip (36pt when multiple tabs or tabs pref on)
    self.tabStripView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.tabStripView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.tabStripView];

    // Formatting toolbar (36pt when toggled via Aa)
    self.formatToolbarView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.formatToolbarView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.formatToolbarView];

    // Find & Replace bar (40pt when toggled via Cmd+F)
    self.findBarView = [[NSView alloc] initWithFrame:NSZeroRect];
    self.findBarView.wantsLayer = YES;
    [self buildFindBar];
    [self.editorContainerView addSubview:self.findBarView];

    // Left Sidebar (Locations)
    self.sidebarView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.sidebarView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.sidebarView];

    // Right Outline Panel
    self.outlineView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.outlineView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.outlineView];

    // Pane Split View (Source + Preview/Visual)
    self.paneSplitView = [[NSSplitView alloc] initWithFrame:NSZeroRect];
    self.paneSplitView.vertical = YES;
    self.paneSplitView.dividerStyle = NSSplitViewDividerStyleThin;
    self.paneSplitView.delegate = self;
    [self.editorContainerView addSubview:self.paneSplitView];

    // Source ScrollView + NativeText
    self.sourceScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 520, 600)];
    self.sourceScroll.hasVerticalScroller = YES;
    self.sourceScroll.hasHorizontalScroller = NO;
    self.sourceScroll.drawsBackground = YES;
    self.sourceScroll.contentView.postsBoundsChangedNotifications = YES;
    self.sourceText = [[FBNativeText alloc] initWithFrame:self.sourceScroll.bounds];
    self.sourceText.isSourcePane = YES;
    self.sourceText.editable = YES;
    self.sourceText.selectable = YES;
    self.sourceText.richText = NO;
    self.sourceText.allowsUndo = YES;
    self.sourceText.automaticQuoteSubstitutionEnabled = NO;
    self.sourceText.automaticDashSubstitutionEnabled = NO;
    self.sourceText.automaticTextReplacementEnabled = NO;
    self.sourceText.textContainerInset = NSMakeSize(56, 26);
    self.sourceText.autoresizingMask = NSViewWidthSizable;
    self.sourceText.minSize = NSMakeSize(0.0, 0.0);
    self.sourceText.maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
    self.sourceText.horizontallyResizable = NO;
    self.sourceText.verticallyResizable = YES;
    self.sourceText.textContainer.containerSize = NSMakeSize(520.0, FLT_MAX);
    self.sourceText.textContainer.widthTracksTextView = YES;
    self.sourceText.delegate = self;
    self.sourceScroll.documentView = self.sourceText;

    // Preview / Visual ScrollView + NativeText
    self.previewScroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 520, 600)];
    self.previewScroll.hasVerticalScroller = YES;
    self.previewScroll.drawsBackground = YES;
    self.previewScroll.contentView.postsBoundsChangedNotifications = YES;
    self.previewText = [[FBNativeText alloc] initWithFrame:self.previewScroll.bounds];
    self.previewText.isSourcePane = NO;
    self.previewText.editable = NO;
    self.previewText.selectable = YES;
    self.previewText.richText = YES;
    self.previewText.textContainerInset = NSMakeSize(40, 26);
    self.previewText.autoresizingMask = NSViewWidthSizable;
    self.previewText.minSize = NSMakeSize(0.0, 0.0);
    self.previewText.maxSize = NSMakeSize(FLT_MAX, FLT_MAX);
    self.previewText.horizontallyResizable = NO;
    self.previewText.verticallyResizable = YES;
    self.previewText.textContainer.containerSize = NSMakeSize(520.0, FLT_MAX);
    self.previewText.textContainer.widthTracksTextView = YES;
    self.previewScroll.documentView = self.previewText;

    [self wireNativeTextCallbacks];

    [self.paneSplitView addSubview:self.sourceScroll];
    [self.paneSplitView addSubview:self.previewScroll];

    // 6-dot centered drag grip floating on split divider
    self.splitGripView = [[FBDotGripView alloc] initWithFrame:NSMakeRect(0, 0, 14, 42)];
    __weak typeof(self) weakSelf = self;
    self.splitGripView.onDragDelta = ^(CGFloat dx, CGFloat dy) {
        BOOL vert = ![weakSelf.prefs[@"vertical"] boolValue];
        CGFloat total = vert ? weakSelf.paneSplitView.bounds.size.width : weakSelf.paneSplitView.bounds.size.height;
        if (total < 100) return;
        double cur = [weakSelf.prefs[@"ratio"] doubleValue] ?: 50.0;
        double deltaPct = ((vert ? dx : -dy) / total) * 100.0;
        double next = MAX(20.0, MIN(80.0, cur + deltaPct));
        weakSelf.prefs[@"ratio"] = @(next);
        [weakSelf layoutEditorArea];
    };
    self.splitGripView.onClickMenu = ^(NSView *grip) {
        NSMenu *m = [[NSMenu alloc] init];
        NSArray *items = @[
            @[@"Side by Side", @"horizontal"], @[@"Stack Vertically", @"vertical"],
            @[@"Swap Panes", @"swap"], @[@"Balance Panes", @"balance"],
            @[@"Pop Out Preview", @"detachRead"], @[@"Pop Out Editor", @"detachWrite"],
        ];
        for (NSArray *pair in items) {
            NSMenuItem *it = [[NSMenuItem alloc] initWithTitle:pair[0] action:@selector(menuInvoke:) keyEquivalent:@""];
            it.target = weakSelf; it.representedObject = pair[1];
            [m addItem:it];
        }
        [m popUpMenuPositioningItem:nil atLocation:NSMakePoint(0, 0) inView:grip];
    };
    [self.editorContainerView addSubview:self.splitGripView];

    // Bottom status & mode bar (36pt)
    self.bottomBarView = [[FBFlippedView alloc] initWithFrame:NSZeroRect];
    self.bottomBarView.wantsLayer = YES;
    [self.editorContainerView addSubview:self.bottomBarView];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(scrollDidChange:)
                                                 name:NSViewBoundsDidChangeNotification object:self.sourceScroll.contentView];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(scrollDidChange:)
                                                 name:NSViewBoundsDidChangeNotification object:self.previewScroll.contentView];

    [self applyThemeToUI];
    [self layoutEditorArea];
    if (!self.offscreenTesting) {
        [self.mainWindow center];
        [self.mainWindow makeKeyAndOrderFront:nil];
    }
}

- (void)wireNativeTextCallbacks {
    __weak typeof(self) weakSelf = self;
    self.sourceText.onSmartReturn = ^(FBNativeText *view) {
        NSRange sel = view.selectedRange;
        NSString *planJson = FBStringFromSilk(fb_silk_smart_return(view.string.UTF8String, sel.location, sel.length));
        NSDictionary *plan = [NSJSONSerialization JSONObjectWithData:[planJson dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
        if ([plan[@"changed"] boolValue]) {
            [weakSelf applyEditPlanJson:planJson];
        } else {
            [view insertText:@"\n" replacementRange:sel];
        }
    };
    self.sourceText.onTableCellReturn = ^(FBNativeText *view) {
        [view insertText:@"<br>" replacementRange:view.selectedRange];
    };
    self.sourceText.onSlashTrigger = ^(FBNativeText *view, NSString *q) {
        [weakSelf showSlashPopoverForView:view query:q];
    };
    self.sourceText.onRichPaste = ^(FBNativeText *view) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        NSArray *imgTypes = @[NSPasteboardTypePNG, @"public.jpeg", @"com.compuserve.gif", @"org.webmproject.webp", NSPasteboardTypeTIFF];
        for (NSString *t in imgTypes) {
            NSData *imgData = [pb dataForType:t];
            if (imgData.length > 0) {
                NSString *mdImg = [[FBImageManager shared] savePastedImageData:imgData docPath:[weakSelf activeDoc].path];
                if (mdImg.length) { [view insertText:mdImg replacementRange:view.selectedRange]; return; }
            }
        }
        NSString *html = [pb stringForType:NSPasteboardTypeHTML];
        if (html.length > 0) {
            NSString *md = FBStringFromSilk(fb_silk_paste_html(html.UTF8String));
            if (md.length > 0) { [view insertText:md replacementRange:view.selectedRange]; return; }
        }
        [view pasteAsPlainText:nil];
    };
    self.sourceText.onFileDrop = ^(NSArray<NSString *> *paths) {
        [weakSelf openMarkdownFiles:paths inNewTabs:(paths.count > 1 || [weakSelf.prefs[@"tabs"] boolValue])];
    };
    self.previewText.onFileDrop = self.sourceText.onFileDrop;

    self.previewText.onCardCopy = ^(NSString *code) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard];
        [pb clearContents];
        [pb setString:code forType:NSPasteboardTypeString];
    };
    self.previewText.onCardLangPick = ^(NSUInteger fenceOffset, NSRect anchorRect) {
        [weakSelf showLanguagePickerForFence:fenceOffset anchorRect:anchorRect inView:weakSelf.previewText];
    };
    self.previewText.onTaskToggle = ^(NSUInteger utf16Offset) {
        FBTabDocument *doc = [weakSelf activeDoc];
        if (!doc || utf16Offset >= doc.source.length) return;
        unichar ch = [doc.source characterAtIndex:utf16Offset];
        NSString *rep = (ch == ' ') ? @"x" : @" ";
        doc.source = [doc.source stringByReplacingCharactersInRange:NSMakeRange(utf16Offset, 1) withString:rep];
        doc.dirty = YES;
        [weakSelf reloadActiveDocumentViews];
    };
    self.previewText.onEditPropertiesToggle = ^{
        FBTabDocument *doc = [weakSelf activeDoc];
        if (!doc) return;
        doc.editingProperties = !doc.editingProperties;
        [weakSelf renderPreviewForActiveDoc];
    };
    self.previewText.onImageClick = ^(NSString *src, NSString *alt, NSImage *img) {
        if (img) {
            [[FBImageManager shared] showLightboxForImage:img title:alt];
        } else if ([src hasPrefix:@"http://"] || [src hasPrefix:@"https://"]) {
            [[FBImageManager shared] requestRemoteLoad:src onUpdated:^{ [weakSelf renderPreviewForActiveDoc]; }];
            [weakSelf renderPreviewForActiveDoc];
        }
    };
}

- (void)buildStartScreen {
    for (NSView *v in [self.startScreenView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    self.startScreenView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;

    CGFloat w = self.startScreenView.bounds.size.width;
    CGFloat h = self.startScreenView.bounds.size.height;
    BOOL showRecent = self.recentFiles.count > 0 && w >= 720.0;
    CGFloat x = floor(w * 0.5) - (showRecent ? 320.0 : 136.0);
    CGFloat y = floor(h * 0.5) - 185.0;
    CGFloat titleY = y + 116.0;

    // App Icon (112x112)
    NSImage *appIcon = [NSApp applicationIconImage];
    if (appIcon) {
        NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(x + 80.0, y, 112.0, 112.0)];
        iv.image = appIcon;
        iv.imageScaling = NSImageScaleProportionallyUpOrDown;
        [self.startScreenView addSubview:iv];
    }

    NSTextField *nameLbl = [NSTextField labelWithString:@"FullSilk"];
    nameLbl.font = [NSFont systemFontOfSize:32.0 weight:NSFontWeightSemibold];
    nameLbl.textColor = FBThemeColor(t, @"ink");
    nameLbl.alignment = NSTextAlignmentCenter;
    nameLbl.frame = NSMakeRect(x, titleY, 272.0, 42.0);
    [self.startScreenView addSubview:nameLbl];

    __weak typeof(self) weakSelf = self;
    NSArray *actions = @[
        @[@"new", @"square.and.pencil", @"New Document", @"⌘N"],
        @[@"open", @"doc", @"Open File…", @"⌘O"],
        @[@"openFolder", @"folder", @"Open Folder…", @"⇧⌘O"],
    ];
    for (NSUInteger i = 0; i < actions.count; i++) {
        NSArray *a = actions[i];
        BOOL primary = [a[0] isEqualToString:@"new"];
        FBPillButton *btn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, titleY + 64.0 + i * 50.0, 272.0, 42.0)];
        btn.title = a[2];
        btn.symbolName = a[1];
        btn.shortcutHint = a[3];
        btn.cornerRadius = 10.0;
        btn.fontSize = 14.0;
        btn.bgColor = FBThemeColor(t, primary ? @"button" : @"hover");
        btn.hoverBgColor = primary ? [FBThemeColor(t, @"button") colorWithAlphaComponent:0.88] : FBThemeColor(t, @"line");
        btn.fgColor = FBThemeColor(t, primary ? @"buttonText" : @"ink");
        btn.mutedColor = primary ? [FBThemeColor(t, @"buttonText") colorWithAlphaComponent:0.85] : FBThemeColor(t, @"muted");
        NSString *op = a[0];
        btn.onClick = ^(FBPillButton *b) {
            if ([op isEqualToString:@"new"]) [weakSelf switchToMode:weakSelf.prefs[@"initial"] ?: @"split"];
            else [weakSelf performCommand:op];
        };
        [self.startScreenView addSubview:btn];
    }

    if (showRecent) {
        CGFloat rx = x + 354.0;
        [self.startScreenView addSubview:FBHairline(NSMakeRect(rx - 36.0, y + 6.0, 1.0, 340.0), FBThemeColor(t, @"line"))];
        NSTextField *rh = [NSTextField labelWithString:@"Recent Documents"];
        rh.font = [NSFont systemFontOfSize:15.0 weight:NSFontWeightSemibold];
        rh.textColor = FBThemeColor(t, @"ink");
        rh.frame = NSMakeRect(rx + 10.0, y + 18.0, 280.0, 24.0);
        [self.startScreenView addSubview:rh];

        for (NSUInteger i = 0; i < MIN(6UL, self.recentFiles.count); i++) {
            NSString *path = self.recentFiles[i];
            FBPillButton *rb = [[FBPillButton alloc] initWithFrame:NSMakeRect(rx, y + 52.0 + i * 44.0, 300.0, 38.0)];
            rb.title = path.lastPathComponent;
            rb.symbolName = @"doc.text";
            rb.shortcutHint = [path stringByDeletingLastPathComponent].lastPathComponent;
            rb.cornerRadius = 9.0;
            rb.fontSize = 13.5;
            rb.bgColor = [NSColor clearColor];
            rb.hoverBgColor = FBThemeColor(t, @"hover");
            rb.fgColor = FBThemeColor(t, @"ink");
            rb.mutedColor = FBThemeColor(t, @"muted");
            rb.onClick = ^(FBPillButton *b) { [weakSelf openMarkdownFiles:@[path] inNewTabs:NO]; };
            [self.startScreenView addSubview:rb];
        }
    }

    // Bottom bar of Start Screen: Settings (left) & Don't show again (right)
    FBPillButton *setBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(16.0, h - 42.0, 102.0, 28.0)];
    setBtn.title = @"Settings";
    setBtn.symbolName = @"gearshape";
    setBtn.fontSize = 12.5;
    setBtn.cornerRadius = 7.0;
    setBtn.bgColor = [NSColor clearColor];
    setBtn.hoverBgColor = FBThemeColor(t, @"hover");
    setBtn.fgColor = FBThemeColor(t, @"muted");
    setBtn.onClick = ^(FBPillButton *b) { [weakSelf showSettingsWindow]; };
    [self.startScreenView addSubview:setBtn];

    BOOL startEnabled = [self.prefs[@"start_screen"] boolValue];
    FBPillButton *dontBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 168.0, h - 42.0, 152.0, 28.0)];
    dontBtn.title = @"Don’t show again";
    dontBtn.symbolName = startEnabled ? @"square" : @"checkmark.square.fill";
    dontBtn.fontSize = 12.5;
    dontBtn.cornerRadius = 7.0;
    dontBtn.bgColor = [NSColor clearColor];
    dontBtn.hoverBgColor = FBThemeColor(t, @"hover");
    dontBtn.fgColor = startEnabled ? FBThemeColor(t, @"muted") : FBThemeColor(t, @"accent");
    dontBtn.onClick = ^(FBPillButton *b) {
        weakSelf.prefs[@"start_screen"] = @(![weakSelf.prefs[@"start_screen"] boolValue]);
        [weakSelf savePreferences];
        [weakSelf buildStartScreen];
    };
    [self.startScreenView addSubview:dontBtn];
}

- (void)refreshTopBar {
    for (NSView *v in [self.topBarView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = self.topBarView.bounds.size.width;
    CGFloat h = self.topBarView.bounds.size.height;
    self.topBarView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;

    __weak typeof(self) weakSelf = self;
    // Left icons right next to macOS traffic lights (x = 78)
    FBPillButton *sb = [[FBPillButton alloc] initWithFrame:NSMakeRect(78, 6, 30, 28)];
    sb.symbolName = @"sidebar.left";
    sb.centered = YES; sb.cornerRadius = 7.0; sb.fontSize = 13.5;
    sb.bgColor = self.showSidebar ? FBThemeColor(t, @"selected") : [NSColor clearColor];
    sb.hoverBgColor = FBThemeColor(t, @"hover");
    sb.fgColor = self.showSidebar ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"muted");
    sb.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"sidebar"]; };
    [self.topBarView addSubview:sb];

    FBPillButton *fld = [[FBPillButton alloc] initWithFrame:NSMakeRect(112, 6, 30, 28)];
    fld.symbolName = @"folder";
    fld.centered = YES; fld.cornerRadius = 7.0; fld.fontSize = 13.5;
    fld.bgColor = [NSColor clearColor];
    fld.hoverBgColor = FBThemeColor(t, @"hover");
    fld.fgColor = FBThemeColor(t, @"muted");
    fld.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"openFolder"]; };
    [self.topBarView addSubview:fld];

    FBTabDocument *doc = [self activeDoc];
    NSString *title = doc ? (doc.dirty ? [NSString stringWithFormat:@"%@  •", doc.name] : doc.name) : @"Untitled";
    NSTextField *docLbl = [NSTextField labelWithString:title];
    docLbl.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightMedium];
    docLbl.textColor = FBThemeColor(t, @"ink");
    docLbl.frame = NSMakeRect(150, 10, MAX(120, w - 260), 20);
    [self.topBarView addSubview:docLbl];

    // Right: Aa formatting bar toggle + Share/Export button
    FBPillButton *aa = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 78, 6, 32, 28)];
    aa.title = @"Aa";
    aa.centered = YES; aa.cornerRadius = 7.0; aa.fontSize = 13.0;
    aa.bgColor = self.showFormatBar ? FBThemeColor(t, @"selected") : [NSColor clearColor];
    aa.hoverBgColor = FBThemeColor(t, @"hover");
    aa.fgColor = self.showFormatBar ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"muted");
    aa.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"format"]; };
    [self.topBarView addSubview:aa];

    FBPillButton *exp = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 42, 6, 30, 28)];
    exp.symbolName = @"square.and.arrow.up";
    exp.centered = YES; exp.cornerRadius = 7.0; exp.fontSize = 13.5;
    exp.bgColor = [NSColor clearColor];
    exp.hoverBgColor = FBThemeColor(t, @"hover");
    exp.fgColor = FBThemeColor(t, @"muted");
    exp.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"export"]; };
    [self.topBarView addSubview:exp];

    [self.topBarView addSubview:FBHairline(NSMakeRect(0, h - 1, w, 1), FBThemeColor(t, @"line"))];
}

- (void)refreshFormatToolbar {
    for (NSView *v in [self.formatToolbarView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = self.formatToolbarView.bounds.size.width;
    CGFloat h = self.formatToolbarView.bounds.size.height;
    self.formatToolbarView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;

    NSArray *btns = @[
        @[@"B", @"bold"], @[@"I", @"italic"], @[@"S", @"strike"], @[@"==", @"highlight"],
        @[@"H", @"heading"], @[@"Link", @"link"], @[@"Code", @"code"], @[@"Fence", @"fence"],
        @[@"List", @"list"], @[@"Task", @"task"], @[@"Quote", @"quote"], @[@"Table", @"table"],
        @[@"Align", @"formatTable"], @[@"Mermaid", @"diagram"], @[@"Math", @"math"], @[@"Props", @"properties"],
    ];
    __weak typeof(self) weakSelf = self;
    CGFloat x = 14;
    for (NSArray *pair in btns) {
        NSString *lbl = pair[0], *op = pair[1];
        CGFloat bw = MAX(32.0, lbl.length * 7.5 + 16.0);
        FBPillButton *b = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, bw, 24)];
        b.title = lbl;
        b.centered = YES; b.cornerRadius = 6.0; b.fontSize = 12.0;
        b.bgColor = [NSColor clearColor];
        b.hoverBgColor = FBThemeColor(t, @"hover");
        b.fgColor = FBThemeColor(t, @"ink");
        b.onClick = ^(FBPillButton *btn) { [weakSelf performCommand:op]; };
        [self.formatToolbarView addSubview:b];
        x += bw + 4;
    }
    [self.formatToolbarView addSubview:FBHairline(NSMakeRect(0, h - 1, w, 1), FBThemeColor(t, @"line"))];
}

- (void)buildFindBar {
    self.findQueryField = [[NSTextField alloc] initWithFrame:NSMakeRect(14, 8, 220, 24)];
    self.findQueryField.placeholderString = @"Find…";
    self.findQueryField.target = self; self.findQueryField.action = @selector(findNextAction:);
    [self.findBarView addSubview:self.findQueryField];

    self.findReplaceField = [[NSTextField alloc] initWithFrame:NSMakeRect(242, 8, 180, 24)];
    self.findReplaceField.placeholderString = @"Replace…";
    [self.findBarView addSubview:self.findReplaceField];

    __weak typeof(self) weakSelf = self;
    self.findCaseBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(430, 8, 34, 24)];
    self.findCaseBtn.title = @"Aa"; self.findCaseBtn.centered = YES; self.findCaseBtn.cornerRadius = 6.0; self.findCaseBtn.fontSize = 12.0;
    self.findCaseBtn.onClick = ^(FBPillButton *b) {
        weakSelf.findMatchCase = !weakSelf.findMatchCase;
        [weakSelf updateFindBarStyles];
        [weakSelf runFindSearch];
    };
    [self.findBarView addSubview:self.findCaseBtn];

    self.findRegexBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(468, 8, 34, 24)];
    self.findRegexBtn.title = @".*"; self.findRegexBtn.centered = YES; self.findRegexBtn.cornerRadius = 6.0; self.findRegexBtn.fontSize = 12.0;
    self.findRegexBtn.onClick = ^(FBPillButton *b) {
        weakSelf.findUseRegex = !weakSelf.findUseRegex;
        [weakSelf updateFindBarStyles];
        [weakSelf runFindSearch];
    };
    [self.findBarView addSubview:self.findRegexBtn];

    FBPillButton *prev = [[FBPillButton alloc] initWithFrame:NSMakeRect(508, 8, 28, 24)];
    prev.symbolName = @"chevron.up"; prev.centered = YES; prev.cornerRadius = 6.0;
    prev.onClick = ^(FBPillButton *b) { [weakSelf findPrevAction:b]; };
    [self.findBarView addSubview:prev];

    FBPillButton *next = [[FBPillButton alloc] initWithFrame:NSMakeRect(540, 8, 28, 24)];
    next.symbolName = @"chevron.down"; next.centered = YES; next.cornerRadius = 6.0;
    next.onClick = ^(FBPillButton *b) { [weakSelf findNextAction:b]; };
    [self.findBarView addSubview:next];

    FBPillButton *repAll = [[FBPillButton alloc] initWithFrame:NSMakeRect(576, 8, 86, 24)];
    repAll.title = @"Replace All"; repAll.centered = YES; repAll.cornerRadius = 6.0; repAll.fontSize = 12.0;
    repAll.onClick = ^(FBPillButton *b) { [weakSelf replaceAllAction:b]; };
    [self.findBarView addSubview:repAll];

    self.findCountLabel = [NSTextField labelWithString:@""];
    self.findCountLabel.frame = NSMakeRect(670, 11, 110, 18);
    self.findCountLabel.font = [NSFont systemFontOfSize:11.5];
    [self.findBarView addSubview:self.findCountLabel];

    FBPillButton *closeBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(786, 8, 24, 24)];
    closeBtn.symbolName = @"xmark"; closeBtn.centered = YES; closeBtn.cornerRadius = 6.0; closeBtn.fontSize = 11.0;
    closeBtn.onClick = ^(FBPillButton *b) { weakSelf.showFindBar = NO; [weakSelf layoutEditorArea]; };
    [self.findBarView addSubview:closeBtn];
}

- (void)updateFindBarStyles {
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    self.findBarView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;
    self.findCountLabel.textColor = FBThemeColor(t, @"muted");
    for (NSView *sub in self.findBarView.subviews) {
        if ([sub isKindOfClass:[FBPillButton class]]) {
            FBPillButton *b = (FBPillButton *)sub;
            BOOL active = (b == self.findCaseBtn && self.findMatchCase) || (b == self.findRegexBtn && self.findUseRegex);
            b.bgColor = active ? FBThemeColor(t, @"selected") : FBThemeColor(t, @"hover");
            b.hoverBgColor = FBThemeColor(t, @"line");
            b.fgColor = active ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"ink");
            [b setNeedsDisplay:YES];
        }
    }
}

- (void)runFindSearch {
    NSString *q = self.findQueryField.stringValue ?: @"";
    if (!q.length) { self.findMatches = @[]; self.findCountLabel.stringValue = @""; return; }
    NSDictionary *res = FBJsonFromSilk(fb_silk_find(self.sourceText.string.UTF8String, q.UTF8String,
                                                    self.findMatchCase ? 1 : 0, self.findUseRegex ? 1 : 0));
    NSString *err = res[@"error"];
    if (err.length > 0) { self.findMatches = @[]; self.findCountLabel.stringValue = err; return; }
    self.findMatches = res[@"matches"] ?: @[];
    NSUInteger count = [res[@"count"] unsignedIntegerValue];
    self.findCountLabel.stringValue = [NSString stringWithFormat:@"%lu matches", (unsigned long)count];
    if (self.findMatches.count > 0) { self.currentMatchIndex = 0; [self selectCurrentFindMatch]; }
}

- (void)selectCurrentFindMatch {
    if (self.findMatches.count == 0) return;
    NSInteger idx = (self.currentMatchIndex % (NSInteger)self.findMatches.count + (NSInteger)self.findMatches.count) % (NSInteger)self.findMatches.count;
    self.currentMatchIndex = idx;
    NSArray *m = self.findMatches[idx];
    NSRange r = NSMakeRange([m[0] unsignedIntegerValue], [m[1] unsignedIntegerValue]);
    if (NSMaxRange(r) <= self.sourceText.string.length) {
        [self.sourceText setSelectedRange:r];
        [self.sourceText scrollRangeToVisible:r];
    }
    self.findCountLabel.stringValue = [NSString stringWithFormat:@"%ld / %lu", (long)(idx + 1), (unsigned long)self.findMatches.count];
}
- (void)findNextAction:(id)sender { if (self.findMatches.count == 0) { [self runFindSearch]; return; } self.currentMatchIndex++; [self selectCurrentFindMatch]; }
- (void)findPrevAction:(id)sender { if (self.findMatches.count == 0) { [self runFindSearch]; return; } self.currentMatchIndex--; [self selectCurrentFindMatch]; }
- (void)replaceAllAction:(id)sender {
    NSString *q = self.findQueryField.stringValue ?: @"";
    if (!q.length) return;
    NSString *repl = self.findReplaceField.stringValue ?: @"";
    NSString *updated = FBStringFromSilk(fb_silk_replace_all(self.sourceText.string.UTF8String, q.UTF8String, repl.UTF8String,
                                                             self.findMatchCase ? 1 : 0, self.findUseRegex ? 1 : 0));
    FBTabDocument *doc = [self activeDoc];
    if (doc && ![updated isEqualToString:doc.source]) {
        doc.source = updated; doc.dirty = YES;
        [self reloadActiveDocumentViews]; [self runFindSearch];
    }
}

- (void)refreshBottomBar {
    for (NSView *v in [self.bottomBarView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = self.bottomBarView.bounds.size.width;
    self.bottomBarView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;
    [self.bottomBarView addSubview:FBHairline(NSMakeRect(0, 0, w, 1), FBThemeColor(t, @"line"))];

    __weak typeof(self) weakSelf = self;
    BOOL isEdit = [self.viewMode isEqualToString:@"write"] || [self.viewMode isEqualToString:@"visual"];
    BOOL isSplit = [self.viewMode isEqualToString:@"split"];
    BOOL isPreview = [self.viewMode isEqualToString:@"read"];

    CGFloat x = 10.0;
    // Edit | Split | Preview pills (exact match to split.webp & visual.webp!)
    FBPillButton *editBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, 62, 26)];
    editBtn.title = @"Edit"; editBtn.symbolName = @"pencil"; editBtn.centered = YES; editBtn.cornerRadius = 13.0; editBtn.fontSize = 12.5;
    editBtn.bgColor = isEdit ? FBThemeColor(t, @"hover") : [NSColor clearColor];
    editBtn.hoverBgColor = FBThemeColor(t, @"hover");
    editBtn.fgColor = isEdit ? FBThemeColor(t, @"ink") : FBThemeColor(t, @"muted");
    editBtn.onClick = ^(FBPillButton *b) { [weakSelf switchToMode:weakSelf.editorTool ?: @"write"]; };
    [self.bottomBarView addSubview:editBtn];
    x += 66.0;

    FBPillButton *splitBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, 66, 26)];
    splitBtn.title = @"Split"; splitBtn.symbolName = @"rectangle.split.2x1"; splitBtn.centered = YES; splitBtn.cornerRadius = 13.0; splitBtn.fontSize = 12.5;
    splitBtn.bgColor = isSplit ? FBThemeColor(t, @"hover") : [NSColor clearColor];
    splitBtn.hoverBgColor = FBThemeColor(t, @"hover");
    splitBtn.fgColor = isSplit ? FBThemeColor(t, @"ink") : FBThemeColor(t, @"muted");
    splitBtn.onClick = ^(FBPillButton *b) { [weakSelf switchToMode:@"split"]; };
    [self.bottomBarView addSubview:splitBtn];
    x += 70.0;

    FBPillButton *prevBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, 84, 26)];
    prevBtn.title = @"Preview"; prevBtn.symbolName = @"eye"; prevBtn.centered = YES; prevBtn.cornerRadius = 13.0; prevBtn.fontSize = 12.5;
    prevBtn.bgColor = isPreview ? FBThemeColor(t, @"hover") : [NSColor clearColor];
    prevBtn.hoverBgColor = FBThemeColor(t, @"hover");
    prevBtn.fgColor = isPreview ? FBThemeColor(t, @"ink") : FBThemeColor(t, @"muted");
    prevBtn.onClick = ^(FBPillButton *b) { [weakSelf switchToMode:@"read"]; };
    [self.bottomBarView addSubview:prevBtn];
    x += 92.0;

    if (isEdit) {
        FBPillButton *flipBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, 82, 26)];
        flipBtn.title = [self.viewMode isEqualToString:@"visual"] ? @"Visual" : @"Source";
        flipBtn.symbolName = @"arrow.left.arrow.right"; flipBtn.centered = YES; flipBtn.cornerRadius = 8.0; flipBtn.fontSize = 12.0;
        flipBtn.bgColor = [NSColor clearColor];
        flipBtn.hoverBgColor = FBThemeColor(t, @"hover");
        flipBtn.fgColor = FBThemeColor(t, @"muted");
        flipBtn.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"flipEditor"]; };
        [self.bottomBarView addSubview:flipBtn];
    }

    // Centered status bar stats
    self.statsLabel = [NSTextField labelWithString:@""];
    self.statsLabel.alignment = NSTextAlignmentCenter;
    self.statsLabel.font = [NSFont monospacedDigitSystemFontOfSize:12.0 weight:NSFontWeightRegular];
    self.statsLabel.textColor = FBThemeColor(t, @"muted");
    self.statsLabel.frame = NSMakeRect(floor((w - 360.0) * 0.5), 9, 360.0, 18);
    [self.bottomBarView addSubview:self.statsLabel];
    [self refreshStats];

    // Right icons: Outline + Find (matching preview.webp!)
    FBPillButton *outBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 76, 5, 30, 26)];
    outBtn.symbolName = @"list.bullet.indent"; outBtn.centered = YES; outBtn.cornerRadius = 7.0; outBtn.fontSize = 13.0;
    outBtn.bgColor = self.showOutline ? FBThemeColor(t, @"selected") : [NSColor clearColor];
    outBtn.hoverBgColor = FBThemeColor(t, @"hover");
    outBtn.fgColor = self.showOutline ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"muted");
    outBtn.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"outline"]; };
    [self.bottomBarView addSubview:outBtn];

    FBPillButton *findBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 40, 5, 30, 26)];
    findBtn.symbolName = @"magnifyingglass"; findBtn.centered = YES; findBtn.cornerRadius = 7.0; findBtn.fontSize = 13.0;
    findBtn.bgColor = self.showFindBar ? FBThemeColor(t, @"selected") : [NSColor clearColor];
    findBtn.hoverBgColor = FBThemeColor(t, @"hover");
    findBtn.fgColor = self.showFindBar ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"muted");
    findBtn.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"find"]; };
    [self.bottomBarView addSubview:findBtn];
}

- (void)refreshTabStrip {
    for (NSView *v in [self.tabStripView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = self.tabStripView.bounds.size.width;
    CGFloat h = self.tabStripView.bounds.size.height;
    self.tabStripView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;

    __weak typeof(self) weakSelf = self;
    CGFloat x = 10;
    for (NSUInteger i = 0; i < self.tabs.count; i++) {
        FBTabDocument *d = self.tabs[i];
        BOOL active = ((NSInteger)i == self.activeTabIndex);
        NSString *title = d.dirty ? [NSString stringWithFormat:@"● %@", d.name] : d.name;
        CGFloat tw = MAX(92.0, MIN(200.0, title.length * 7.5 + 28.0));
        FBPillButton *tb = [[FBPillButton alloc] initWithFrame:NSMakeRect(x, 5, tw, 26)];
        tb.title = title; tb.cornerRadius = 7.0; tb.fontSize = 12.5;
        tb.bgColor = active ? FBThemeColor(t, @"selected") : [NSColor clearColor];
        tb.hoverBgColor = FBThemeColor(t, @"hover");
        tb.fgColor = active ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"muted");
        NSInteger idx = (NSInteger)i;
        tb.onClick = ^(FBPillButton *b) {
            weakSelf.activeTabIndex = idx;
            [weakSelf reloadActiveDocumentViews];
        };
        [self.tabStripView addSubview:tb];
        x += tw + 4;
    }
    FBPillButton *addBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(x + 2, 5, 26, 26)];
    addBtn.symbolName = @"plus"; addBtn.centered = YES; addBtn.cornerRadius = 7.0; addBtn.fontSize = 12.0;
    addBtn.bgColor = [NSColor clearColor]; addBtn.hoverBgColor = FBThemeColor(t, @"hover");
    addBtn.fgColor = FBThemeColor(t, @"muted");
    addBtn.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"newTab"]; };
    [self.tabStripView addSubview:addBtn];

    [self.tabStripView addSubview:FBHairline(NSMakeRect(0, h - 1, w, 1), FBThemeColor(t, @"line"))];
}

- (void)refreshSidebar {
    for (NSView *v in [self.sidebarView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = MAX(180, self.sidebarView.bounds.size.width);
    CGFloat h = self.sidebarView.bounds.size.height;
    self.sidebarView.layer.backgroundColor = FBThemeColor(t, @"panel").CGColor;

    NSTextField *hdr = [NSTextField labelWithString:@"Locations"];
    hdr.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    hdr.textColor = FBThemeColor(t, @"muted");
    hdr.frame = NSMakeRect(16, 12, w - 52, 18);
    [self.sidebarView addSubview:hdr];

    __weak typeof(self) weakSelf = self;
    FBPillButton *addLoc = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 34, 8, 24, 24)];
    addLoc.symbolName = @"plus"; addLoc.centered = YES; addLoc.cornerRadius = 6.0; addLoc.fontSize = 12.0;
    addLoc.bgColor = [NSColor clearColor]; addLoc.hoverBgColor = FBThemeColor(t, @"hover");
    addLoc.fgColor = FBThemeColor(t, @"muted");
    addLoc.onClick = ^(FBPillButton *b) { [weakSelf performCommand:@"openFolder"]; };
    [self.sidebarView addSubview:addLoc];

    CGFloat y = 40.0;
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *loc in self.locations) {
        if (y > h - 60) break;
        NSDictionary *style = self.folderStyles[loc];
        NSString *sym = [style[@"symbol"] length] ? style[@"symbol"] : @"bookmark";
        NSColor *tint = [style[@"tint"] length] ? FBColorFromHex(style[@"tint"], FBThemeColor(t, @"accent")) : FBThemeColor(t, @"accent");

        FBPillButton *lb = [[FBPillButton alloc] initWithFrame:NSMakeRect(8, y, w - 16, 28)];
        lb.title = loc.lastPathComponent; lb.symbolName = sym; lb.cornerRadius = 7.0; lb.fontSize = 13.0; lb.fontWeight = NSFontWeightSemibold;
        lb.bgColor = [NSColor clearColor]; lb.hoverBgColor = FBThemeColor(t, @"hover");
        lb.fgColor = tint;
        lb.onClick = ^(FBPillButton *b) { [weakSelf showFolderStylePopoverForPath:loc relativeToView:b]; };
        [self.sidebarView addSubview:lb];
        y += 30.0;

        NSArray<NSString *> *items = [[fm contentsOfDirectoryAtPath:loc error:nil]
                                      sortedArrayUsingSelector:@selector(localizedStandardCompare:)];
        for (NSString *name in items) {
            if (y > h - 54) break;
            if ([name hasPrefix:@"."]) continue;
            NSString *full = [loc stringByAppendingPathComponent:name];
            if (fb_silk_is_markdown_path(full.UTF8String) == 0) continue;
            BOOL isCur = [[self activeDoc].path isEqualToString:full];
            FBPillButton *fb = [[FBPillButton alloc] initWithFrame:NSMakeRect(16, y, w - 24, 26)];
            fb.title = name; fb.symbolName = @"doc.text"; fb.cornerRadius = 7.0; fb.fontSize = 12.5;
            fb.bgColor = isCur ? FBThemeColor(t, @"selected") : [NSColor clearColor];
            fb.hoverBgColor = FBThemeColor(t, @"hover");
            fb.fgColor = isCur ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"ink");
            fb.onClick = ^(FBPillButton *b) { [weakSelf openMarkdownFiles:@[full] inNewTabs:[weakSelf.prefs[@"tabs"] boolValue]]; };
            [self.sidebarView addSubview:fb];
            y += 28.0;
        }
    }

    FBPillButton *setBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(10, h - 38, w - 20, 28)];
    setBtn.title = @"Settings"; setBtn.symbolName = @"gearshape"; setBtn.shortcutHint = @"⌘,";
    setBtn.cornerRadius = 7.0; setBtn.fontSize = 12.5;
    setBtn.bgColor = [NSColor clearColor]; setBtn.hoverBgColor = FBThemeColor(t, @"hover");
    setBtn.fgColor = FBThemeColor(t, @"muted");
    setBtn.onClick = ^(FBPillButton *b) { [weakSelf showSettingsWindow]; };
    [self.sidebarView addSubview:setBtn];

    [self.sidebarView addSubview:FBHairline(NSMakeRect(w - 1, 0, 1, h), FBThemeColor(t, @"line"))];
}

- (void)refreshOutline {
    for (NSView *v in [self.outlineView.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    CGFloat w = MAX(180, self.outlineView.bounds.size.width);
    CGFloat h = self.outlineView.bounds.size.height;
    self.outlineView.layer.backgroundColor = FBThemeColor(t, @"panel").CGColor;
    [self.outlineView addSubview:FBHairline(NSMakeRect(0, 0, 1, h), FBThemeColor(t, @"line"))];

    NSTextField *hdr = [NSTextField labelWithString:@"Outline"];
    hdr.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    hdr.textColor = FBThemeColor(t, @"muted");
    hdr.frame = NSMakeRect(18, 14, w - 30, 18);
    [self.outlineView addSubview:hdr];

    __weak typeof(self) weakSelf = self;
    CGFloat y = 40.0;
    for (NSUInteger i = 0; i < self.currentHeadings.count && y < h - 24; i++) {
        NSDictionary *hd = self.currentHeadings[i];
        NSInteger lvl = MAX(1, [hd[@"level"] integerValue]);
        NSInteger lineNo = [hd[@"line"] integerValue];
        BOOL first = (i == 0);
        FBPillButton *hb = [[FBPillButton alloc] initWithFrame:NSMakeRect(10, y, w - 20, 30)];
        hb.title = [NSString stringWithFormat:@"%@%@", (lvl > 1 ? @"  " : @""), hd[@"title"] ?: @""];
        hb.cornerRadius = 7.0; hb.fontSize = 12.5;
        hb.fontWeight = (lvl == 1) ? NSFontWeightMedium : NSFontWeightRegular;
        hb.bgColor = first ? FBThemeColor(t, @"selected") : [NSColor clearColor];
        hb.hoverBgColor = FBThemeColor(t, @"hover");
        hb.fgColor = first ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"ink");
        hb.onClick = ^(FBPillButton *b) {
            NSString *s = weakSelf.sourceText.string ?: @"";
            NSUInteger line = 1, pos = 0;
            while (pos < s.length && (NSInteger)line < lineNo) {
                NSRange r = [s lineRangeForRange:NSMakeRange(pos, 0)];
                pos = NSMaxRange(r);
                line++;
            }
            [weakSelf.sourceText setSelectedRange:NSMakeRange(pos, 0)];
            [weakSelf.sourceText scrollRangeToVisible:NSMakeRange(pos, 0)];
        };
        [self.outlineView addSubview:hb];
        if (first) {
            [self.outlineView addSubview:FBHairline(NSMakeRect(12, y + 6, 2.5, 18), FBThemeColor(t, @"accent"))];
        }
        y += 32.0;
    }
}

- (void)refreshStats {
    FBTabDocument *doc = [self activeDoc];
    if (!doc || !self.statsLabel) return;
    NSDictionary *st = FBJsonFromSilk(fb_silk_stats(doc.source.UTF8String, self.sourceText.selectedRange.location));
    NSInteger zoom = [self.prefs[@"zoom"] integerValue] ?: 100;
    self.statsLabel.stringValue = [NSString stringWithFormat:@"%lu words  ·  %lu min read  ·  Ln %lu, Col %lu  ·  %ld%%",
                                   [st[@"words"] unsignedLongValue], [st[@"minutes"] unsignedLongValue],
                                   [st[@"line"] unsignedLongValue], [st[@"col"] unsignedLongValue], (long)zoom];
    self.statsLabel.hidden = !self.showStatsBar;
}

- (void)applyThemeToUI {
    NSDictionary *t = self.activeTheme;
    if (!t) return;
    BOOL isDark = [t[@"dark"] boolValue];
    self.mainWindow.appearance = [NSAppearance appearanceNamed:(isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua)];
    self.mainWindow.contentView.layer.backgroundColor = FBThemeColor(t, @"bar").CGColor;

    self.sourceScroll.backgroundColor = FBThemeColor(t, @"editor");
    self.sourceText.backgroundColor = FBThemeColor(t, @"editor");
    self.sourceText.insertionPointColor = FBThemeColor(t, @"accent");
    self.sourceText.selectedTextAttributes = @{NSBackgroundColorAttributeName: FBThemeColor(t, @"selected")};
    self.sourceText.themeDict = t;
    self.sourceText.showLineNumbers = [self.prefs[@"numbers"] boolValue];
    self.sourceText.highlightCurrentLine = [self.prefs[@"current"] boolValue];

    self.previewScroll.backgroundColor = FBThemeColor(t, @"paper");
    self.previewText.backgroundColor = FBThemeColor(t, @"paper");
    self.previewText.selectedTextAttributes = @{NSBackgroundColorAttributeName: FBThemeColor(t, @"selected")};
    self.previewText.themeDict = t;

    self.splitGripView.themeDict = t;
    [self.splitGripView setNeedsDisplay:YES];

    CGFloat zoom = ([self.prefs[@"zoom"] doubleValue] ?: 100.0) / 100.0;
    self.sourceText.zoomFactor = zoom;
    self.previewText.zoomFactor = zoom;
    self.sourceText.textContainerInset = NSMakeSize(self.sourceText.showLineNumbers ? 56.0 * zoom : 22.0 * zoom, 26.0 * zoom);
    self.previewText.textContainerInset = NSMakeSize(40.0 * zoom, 26.0 * zoom);

    FBHighlightSourceTextView(self.sourceText, t, zoom);
    [self renderPreviewForActiveDoc];
    [self refreshTopBar];
    [self refreshFormatToolbar];
    [self updateFindBarStyles];
    [self refreshTabStrip];
    [self refreshSidebar];
    [self refreshOutline];
    [self refreshBottomBar];
    if ([self.viewMode isEqualToString:@"start"]) [self buildStartScreen];
    [self refreshSettingsAppearance];
}

- (void)layoutEditorArea {
    BOOL isStart = [self.viewMode isEqualToString:@"start"];
    self.startScreenView.hidden = !isStart;
    self.editorContainerView.hidden = isStart;
    if (isStart) {
        [self buildStartScreen];
        return;
    }

    NSRect b = self.editorContainerView.bounds;
    CGFloat topY = b.size.height;
    CGFloat botH = 36.0;
    self.bottomBarView.frame = NSMakeRect(0, 0, b.size.width, botH);

    // 40pt custom top bar
    CGFloat topBarH = 40.0;
    topY -= topBarH;
    self.topBarView.frame = NSMakeRect(0, topY, b.size.width, topBarH);

    BOOL showTabs = [self.prefs[@"tabs"] boolValue] || self.tabs.count > 1;
    CGFloat tabH = showTabs ? 36.0 : 0.0;
    self.tabStripView.hidden = !showTabs;
    if (showTabs) {
        topY -= tabH;
        self.tabStripView.frame = NSMakeRect(0, topY, b.size.width, tabH);
    }

    CGFloat fmtH = self.showFormatBar ? 34.0 : 0.0;
    self.formatToolbarView.hidden = !self.showFormatBar;
    if (self.showFormatBar) {
        topY -= fmtH;
        self.formatToolbarView.frame = NSMakeRect(0, topY, b.size.width, fmtH);
    }

    CGFloat findH = self.showFindBar ? 40.0 : 0.0;
    self.findBarView.hidden = !self.showFindBar;
    if (self.showFindBar) {
        topY -= findH;
        self.findBarView.frame = NSMakeRect(0, topY, b.size.width, findH);
    }

    CGFloat bodyH = MAX(100.0, topY - botH);
    CGFloat leftX = 0.0, rightW = 0.0;
    if (self.showSidebar) {
        CGFloat sw = 224.0;
        self.sidebarView.hidden = NO;
        self.sidebarView.frame = NSMakeRect(0, botH, sw, bodyH);
        leftX = sw;
    } else {
        self.sidebarView.hidden = YES;
    }
    if (self.showOutline) {
        rightW = 224.0;
        self.outlineView.hidden = NO;
        self.outlineView.frame = NSMakeRect(b.size.width - rightW, botH, rightW, bodyH);
    } else {
        self.outlineView.hidden = YES;
    }

    NSRect splitFrame = NSMakeRect(leftX, botH, MAX(200, b.size.width - leftX - rightW), bodyH);
    self.paneSplitView.frame = splitFrame;
    BOOL vertSplit = ![self.prefs[@"vertical"] boolValue];
    self.paneSplitView.vertical = vertSplit;
    self.splitGripView.verticalSplit = vertSplit;

    BOOL showSource = ([self.viewMode isEqualToString:@"write"] || [self.viewMode isEqualToString:@"split"])
                      && ![self.detachedSide isEqualToString:@"write"];
    BOOL showPreview = ([self.viewMode isEqualToString:@"read"] || [self.viewMode isEqualToString:@"split"] || [self.viewMode isEqualToString:@"visual"])
                       && ![self.detachedSide isEqualToString:@"read"];

    self.sourceScroll.hidden = !showSource;
    self.previewScroll.hidden = !showPreview;
    self.splitGripView.hidden = !(showSource && showPreview);

    if (showSource && showPreview) {
        CGFloat ratio = ([self.prefs[@"ratio"] doubleValue] ?: 50.0) / 100.0;
        CGFloat total = vertSplit ? splitFrame.size.width : splitFrame.size.height;
        CGFloat divPos = floor(total * ratio);
        [self.paneSplitView setPosition:divPos ofDividerAtIndex:0];
        if (vertSplit) {
            self.splitGripView.frame = NSMakeRect(splitFrame.origin.x + divPos - 7.0,
                                                  splitFrame.origin.y + floor((splitFrame.size.height - 42.0) * 0.5),
                                                  14.0, 42.0);
        } else {
            self.splitGripView.frame = NSMakeRect(splitFrame.origin.x + floor((splitFrame.size.width - 42.0) * 0.5),
                                                  splitFrame.origin.y + splitFrame.size.height - divPos - 7.0,
                                                  42.0, 14.0);
        }
        [self.splitGripView setNeedsDisplay:YES];
    }

    [self refreshTopBar];
    [self refreshFormatToolbar];
    [self refreshTabStrip];
    [self refreshSidebar];
    [self refreshOutline];
    [self refreshBottomBar];
}

- (void)scrollDidChange:(NSNotification *)note {
    if (self.syncingScroll || ![self.viewMode isEqualToString:@"split"] || ![self.prefs[@"sync"] boolValue]) return;
    NSClipView *fromClip = note.object;
    NSClipView *toClip = (fromClip == self.sourceScroll.contentView) ? self.previewScroll.contentView : self.sourceScroll.contentView;
    NSView *fromDoc = fromClip.documentView;
    NSView *toDoc = toClip.documentView;
    if (!fromDoc || !toDoc) return;
    CGFloat fromMax = MAX(1.0, fromDoc.bounds.size.height - fromClip.bounds.size.height);
    CGFloat toMax = MAX(0.0, toDoc.bounds.size.height - toClip.bounds.size.height);
    CGFloat ratio = fromClip.bounds.origin.y / fromMax;
    self.syncingScroll = YES;
    [toClip scrollToPoint:NSMakePoint(0, floor(ratio * toMax))];
    [[toClip enclosingScrollView] reflectScrolledClipView:toClip];
    self.syncingScroll = NO;
}

- (void)windowDidResize:(NSNotification *)notification {
    if (notification.object == self.mainWindow) {
        [self layoutEditorArea];
    }
}

@end
