// Slash command popover + Table grid picker, Language picker, Folder style & Gallery confirmation sheet.
#import "host_shared.h"

@interface FBTableGridView : NSView
@property (nonatomic, assign) NSInteger hoverCols;
@property (nonatomic, assign) NSInteger hoverRows;
@property (nonatomic, copy) void (^onPick)(NSInteger cols, NSInteger rows);
@end

@implementation FBTableGridView
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _hoverCols = 3;
        _hoverRows = 3;
        NSTrackingArea *ta = [[NSTrackingArea alloc] initWithRect:self.bounds
                                                          options:(NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                                            owner:self userInfo:nil];
        [self addTrackingArea:ta];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    CGFloat cell = 18.0, gap = 4.0, pad = 10.0;
    for (NSInteger r = 0; r < 8; r++) {
        for (NSInteger c = 0; c < 10; c++) {
            NSRect box = NSMakeRect(pad + c * (cell + gap), pad + r * (cell + gap), cell, cell);
            NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:box xRadius:3.0 yRadius:3.0];
            if (c < _hoverCols && r < _hoverRows) {
                [[NSColor controlAccentColor] setFill];
                [p fill];
            } else {
                [[NSColor tertiaryLabelColor] setStroke];
                [p stroke];
            }
        }
    }
    NSString *lbl = [NSString stringWithFormat:@"%ld × %ld table", (long)_hoverCols, (long)_hoverRows];
    [lbl drawAtPoint:NSMakePoint(pad, pad + 8 * (cell + gap) + 4)
      withAttributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12 weight:NSFontWeightMedium],
                       NSForegroundColorAttributeName: [NSColor labelColor]}];
}
- (void)mouseMoved:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    NSInteger c = MAX(1, MIN(10, (NSInteger)((pt.x - 10.0) / 22.0) + 1));
    NSInteger r = MAX(1, MIN(8, (NSInteger)((pt.y - 10.0) / 22.0) + 1));
    if (c != _hoverCols || r != _hoverRows) {
        _hoverCols = c; _hoverRows = r;
        [self setNeedsDisplay:YES];
    }
}
- (void)mouseDown:(NSEvent *)event {
    if (self.onPick) self.onPick(_hoverCols, _hoverRows);
}
@end

@interface FBSlashPopoverController : NSViewController <NSTextFieldDelegate>
@property (nonatomic, weak) FBAppController *app;
@property (nonatomic, weak) FBNativeText *targetView;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) NSTextField *searchField;
@property (nonatomic, strong) NSStackView *listStack;
@property (nonatomic, strong) NSArray<NSDictionary *> *items;
@end

@implementation FBSlashPopoverController
- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 260, 320)];
    _searchField = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 284, 240, 26)];
    _searchField.placeholderString = @"Filter slash commands…";
    _searchField.delegate = self;
    [root addSubview:_searchField];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 260, 276)];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    _listStack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 244, 276)];
    _listStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _listStack.alignment = NSLayoutAttributeLeading;
    _listStack.spacing = 2.0;
    _listStack.edgeInsets = NSEdgeInsetsMake(4, 8, 8, 8);
    scroll.documentView = _listStack;
    [root addSubview:scroll];
    self.view = root;
    [self reloadWithQuery:@""];
}

- (void)reloadWithQuery:(NSString *)q {
    for (NSView *v in [_listStack.arrangedSubviews copy]) {
        [_listStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    NSArray *arr = FBJsonFromSilk(fb_silk_slash_commands(q.UTF8String));
    _items = [arr isKindOfClass:[NSArray class]] ? arr : @[];
    for (NSUInteger i = 0; i < _items.count; i++) {
        NSDictionary *it = _items[i];
        NSButton *btn = [NSButton buttonWithTitle:it[@"label"] ?: @"" target:self action:@selector(pickItem:)];
        btn.tag = (NSInteger)i;
        btn.bezelStyle = NSBezelStyleInline;
        btn.alignment = NSTextAlignmentLeft;
        btn.bordered = NO;
        [btn.widthAnchor constraintEqualToConstant:232].active = YES;
        [btn.heightAnchor constraintEqualToConstant:24].active = YES;
        [_listStack addArrangedSubview:btn];
    }
}

- (void)controlTextDidChange:(NSNotification *)obj {
    [self reloadWithQuery:_searchField.stringValue ?: @""];
}

- (void)pickItem:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_items.count) return;
    NSString *cmdId = _items[idx][@"id"];
    if ([cmdId isEqualToString:@"table"]) {
        // Switch popover content to interactive 10x8 table dimension grid
        FBTableGridView *grid = [[FBTableGridView alloc] initWithFrame:NSMakeRect(0, 0, 240, 214)];
        __weak typeof(self) weakSelf = self;
        grid.onPick = ^(NSInteger cols, NSInteger rows) {
            [weakSelf applySlashOp:[NSString stringWithFormat:@"table:%ldx%ld", (long)cols, (long)rows]];
        };
        self.view = grid;
        self.popover.contentSize = grid.frame.size;
        return;
    }
    [self applySlashOp:cmdId];
}

- (void)applySlashOp:(NSString *)op {
    [self.popover close];
    if (!self.targetView || !self.app) return;
    // Remove leading '/' on current line
    NSRange sel = self.targetView.selectedRange;
    if (sel.location > 0 && [[self.targetView.string substringWithRange:NSMakeRange(sel.location - 1, 1)] isEqualToString:@"/"]) {
        [self.targetView replaceCharactersInRange:NSMakeRange(sel.location - 1, 1) withString:@""];
    }
    [self.app performCommand:op];
}
@end

@interface FBLangPickerController : NSViewController <NSTextFieldDelegate>
@property (nonatomic, weak) FBAppController *app;
@property (nonatomic, assign) NSUInteger fenceOffset;
@property (nonatomic, strong) NSPopover *popover;
@property (nonatomic, strong) NSTextField *searchField;
@property (nonatomic, strong) NSStackView *listStack;
@property (nonatomic, strong) NSArray<NSArray *> *allLangs;
@property (nonatomic, strong) NSMutableArray<NSArray *> *filtered;
@end

@implementation FBLangPickerController
- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 240, 300)];
    _searchField = [[NSTextField alloc] initWithFrame:NSMakeRect(10, 264, 220, 26)];
    _searchField.placeholderString = @"Search language…";
    _searchField.delegate = self;
    [root addSubview:_searchField];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 240, 256)];
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;
    _listStack = [[NSStackView alloc] initWithFrame:NSMakeRect(0, 0, 224, 256)];
    _listStack.orientation = NSUserInterfaceLayoutOrientationVertical;
    _listStack.alignment = NSLayoutAttributeLeading;
    _listStack.spacing = 2.0;
    _listStack.edgeInsets = NSEdgeInsetsMake(4, 8, 8, 8);
    scroll.documentView = _listStack;
    [root addSubview:scroll];
    self.view = root;

    NSArray *cat = FBJsonFromSilk(fb_silk_language_catalog());
    _allLangs = [cat isKindOfClass:[NSArray class]] ? cat : @[];
    _filtered = [NSMutableArray array];
    [self reloadQuery:@""];
}

- (void)reloadQuery:(NSString *)q {
    for (NSView *v in [_listStack.arrangedSubviews copy]) {
        [_listStack removeArrangedSubview:v];
        [v removeFromSuperview];
    }
    [_filtered removeAllObjects];
    NSString *lq = q.lowercaseString;
    for (NSArray *pair in _allLangs) {
        if (pair.count < 2) continue;
        NSString *key = pair[0], *title = pair[1];
        if (lq.length == 0 || [key.lowercaseString containsString:lq] || [title.lowercaseString containsString:lq]) {
            [_filtered addObject:pair];
        }
    }
    for (NSUInteger i = 0; i < _filtered.count; i++) {
        NSArray *pair = _filtered[i];
        NSString *label = [NSString stringWithFormat:@"%@  (%@)", pair[1], pair[0]];
        NSButton *btn = [NSButton buttonWithTitle:label target:self action:@selector(chooseLang:)];
        btn.tag = (NSInteger)i;
        btn.bordered = NO;
        btn.alignment = NSTextAlignmentLeft;
        [btn.widthAnchor constraintEqualToConstant:216].active = YES;
        [btn.heightAnchor constraintEqualToConstant:24].active = YES;
        [_listStack addArrangedSubview:btn];
    }
}

- (void)controlTextDidChange:(NSNotification *)obj {
    [self reloadQuery:_searchField.stringValue ?: @""];
}

- (void)chooseLang:(NSButton *)sender {
    NSInteger idx = sender.tag;
    if (idx < 0 || idx >= (NSInteger)_filtered.count) return;
    NSString *langKey = _filtered[idx][0];
    [self.popover close];
    FBTabDocument *doc = [self.app activeDoc];
    if (!doc || _fenceOffset >= doc.source.length) return;
    NSRange lineR = [doc.source lineRangeForRange:NSMakeRange(_fenceOffset, 0)];
    NSString *line = [doc.source substringWithRange:lineR];
    NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *marker = [trimmed hasPrefix:@"~~~"] ? @"~~~" : @"```";
    NSString *replacement = [NSString stringWithFormat:@"%@%@\n", marker, langKey];
    NSString *updated = [doc.source stringByReplacingCharactersInRange:lineR withString:replacement];
    doc.source = updated;
    doc.dirty = YES;
    [self.app reloadActiveDocumentViews];
}
@end

@interface FBFolderStylePopoverController : NSViewController
@property (nonatomic, weak) FBAppController *app;
@property (nonatomic, copy) NSString *folderPath;
@property (nonatomic, strong) NSPopover *popover;
@end

@implementation FBFolderStylePopoverController
- (void)loadView {
    NSView *root = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 290, 260)];
    NSArray<NSString *> *tints = @[@"", @"#ed6561", @"#e58a36", @"#d8ab21", @"#57b863", @"#38aeae", @"#548cde", @"#9762dc", @"#d3669b"];
    NSTextField *colHdr = [NSTextField labelWithString:@"Folder Color"];
    colHdr.frame = NSMakeRect(12, 232, 200, 18);
    colHdr.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    [root addSubview:colHdr];

    for (NSUInteger i = 0; i < tints.count; i++) {
        NSButton *sw = [[NSButton alloc] initWithFrame:NSMakeRect(12 + i * 29, 202, 22, 22)];
        sw.title = tints[i].length == 0 ? @"×" : @"";
        sw.bordered = NO;
        sw.wantsLayer = YES;
        sw.layer.cornerRadius = 11.0;
        sw.layer.backgroundColor = (tints[i].length ? FBColorFromHex(tints[i], [NSColor secondaryLabelColor]) : [NSColor tertiaryLabelColor]).CGColor;
        sw.tag = (NSInteger)i;
        sw.target = self;
        sw.action = @selector(pickTint:);
        [root addSubview:sw];
    }

    NSTextField *symHdr = [NSTextField labelWithString:@"Folder Icon"];
    symHdr.frame = NSMakeRect(12, 174, 200, 18);
    symHdr.font = [NSFont systemFontOfSize:11 weight:NSFontWeightSemibold];
    [root addSubview:symHdr];

    NSArray<NSString *> *symbols = @[
        @"folder", @"tray", @"star", @"archivebox", @"briefcase", @"hammer", @"pencil.line", @"lightbulb",
        @"magnifyingglass", @"chevron.left.forwardslash.chevron.right", @"paintbrush", @"graduationcap",
        @"house", @"airplane", @"heart", @"music.note", @"photo", @"person", @"book", @"globe",
        @"tag", @"bookmark", @"clock", @"bubble.left", @"link"
    ];
    for (NSUInteger i = 0; i < symbols.count; i++) {
        NSUInteger col = i % 9;
        NSUInteger row = i / 9;
        NSButton *sb = [[NSButton alloc] initWithFrame:NSMakeRect(12 + col * 29, 140 - row * 30, 26, 26)];
        sb.image = [NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:symbols[i]];
        sb.bordered = NO;
        sb.tag = (NSInteger)i;
        sb.target = self;
        sb.action = @selector(pickSymbol:);
        [root addSubview:sb];
    }

    NSButton *resetBtn = [NSButton buttonWithTitle:@"Reset" target:self action:@selector(resetStyle:)];
    resetBtn.frame = NSMakeRect(12, 12, 72, 26);
    [root addSubview:resetBtn];

    if ([self.app.locations containsObject:self.folderPath]) {
        NSButton *remBtn = [NSButton buttonWithTitle:@"Remove from Sidebar" target:self action:@selector(removeLocation:)];
        remBtn.frame = NSMakeRect(110, 12, 168, 26);
        [root addSubview:remBtn];
    }
    self.view = root;
}

- (void)pickTint:(NSButton *)sender {
    NSArray<NSString *> *tints = @[@"", @"#ed6561", @"#e58a36", @"#d8ab21", @"#57b863", @"#38aeae", @"#548cde", @"#9762dc", @"#d3669b"];
    NSMutableDictionary *st = [self.app.folderStyles[self.folderPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    st[@"tint"] = tints[sender.tag];
    self.app.folderStyles[self.folderPath] = st;
    [self.app savePreferences];
    [self.app refreshSidebar];
}

- (void)pickSymbol:(NSButton *)sender {
    NSArray<NSString *> *symbols = @[
        @"folder", @"tray", @"star", @"archivebox", @"briefcase", @"hammer", @"pencil.line", @"lightbulb",
        @"magnifyingglass", @"chevron.left.forwardslash.chevron.right", @"paintbrush", @"graduationcap",
        @"house", @"airplane", @"heart", @"music.note", @"photo", @"person", @"book", @"globe",
        @"tag", @"bookmark", @"clock", @"bubble.left", @"link"
    ];
    NSMutableDictionary *st = [self.app.folderStyles[self.folderPath] mutableCopy] ?: [NSMutableDictionary dictionary];
    st[@"symbol"] = symbols[sender.tag];
    self.app.folderStyles[self.folderPath] = st;
    [self.app savePreferences];
    [self.app refreshSidebar];
}

- (void)resetStyle:(id)sender {
    [self.app.folderStyles removeObjectForKey:self.folderPath];
    [self.app savePreferences];
    [self.app refreshSidebar];
    [self.popover close];
}

- (void)removeLocation:(id)sender {
    [self.app.locations removeObject:self.folderPath];
    [self.app savePreferences];
    [self.app refreshSidebar];
    [self.popover close];
}
@end

@implementation FBAppController (Popovers)

- (void)showSlashPopoverForView:(FBNativeText *)view query:(NSString *)query {
    if (![self.prefs[@"slash"] boolValue]) return;
    NSPopover *pop = [[NSPopover alloc] init];
    pop.behavior = NSPopoverBehaviorTransient;
    FBSlashPopoverController *vc = [[FBSlashPopoverController alloc] init];
    vc.app = self;
    vc.targetView = view;
    vc.popover = pop;
    pop.contentViewController = vc;
    NSRect caretRect = [view firstRectForCharacterRange:view.selectedRange actualRange:NULL];
    NSRect winRect = [view.window convertRectFromScreen:caretRect];
    NSRect viewRect = [view convertRect:winRect fromView:nil];
    if (viewRect.size.height < 4) viewRect = NSMakeRect(40, 40, 4, 16);
    [pop showRelativeToRect:viewRect ofView:view preferredEdge:NSRectEdgeMaxY];
    [pop.contentViewController.view.window makeFirstResponder:vc.searchField];
}

- (void)showLanguagePickerForFence:(NSUInteger)fenceOffset anchorRect:(NSRect)rect inView:(NSView *)view {
    NSPopover *pop = [[NSPopover alloc] init];
    pop.behavior = NSPopoverBehaviorTransient;
    FBLangPickerController *vc = [[FBLangPickerController alloc] init];
    vc.app = self;
    vc.fenceOffset = fenceOffset;
    vc.popover = pop;
    pop.contentViewController = vc;
    [pop showRelativeToRect:rect ofView:view preferredEdge:NSRectEdgeMaxY];
    [pop.contentViewController.view.window makeFirstResponder:vc.searchField];
}

- (void)showFolderStylePopoverForPath:(NSString *)path relativeToView:(NSView *)view {
    NSPopover *pop = [[NSPopover alloc] init];
    pop.behavior = NSPopoverBehaviorTransient;
    FBFolderStylePopoverController *vc = [[FBFolderStylePopoverController alloc] init];
    vc.app = self;
    vc.folderPath = path;
    vc.popover = pop;
    pop.contentViewController = vc;
    [pop showRelativeToRect:view.bounds ofView:view preferredEdge:NSRectEdgeMaxX];
}

- (void)handleDeepLinkURL:(NSString *)urlStr {
    if (!urlStr.length || urlStr.length > 128 || !self.catalogDict) return;
    NSURL *u = [NSURL URLWithString:urlStr];
    if (![u.scheme.lowercaseString isEqualToString:@"fullsilk"] && ![u.scheme.lowercaseString isEqualToString:@"fullbleed"]) return;
    NSString *host = u.host.lowercaseString;
    NSString *key = [u.path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    if (!key.length) return;
    NSDictionary *palettes = self.catalogDict[@"palettes"];
    NSDictionary *families = self.catalogDict[@"families"];
    if ([host isEqualToString:@"theme"] && palettes[key]) {
        NSDictionary *pal = palettes[key];
        NSString *name = pal[@"name"] ?: key;
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithFormat:@"Use %@?", name];
        alert.informativeText = @"Install this theme from FullBleed's bundled catalog and apply it now.";
        [alert addButtonWithTitle:@"Use Theme"];
        [alert addButtonWithTitle:@"Cancel"];
        NSData *pData = [NSJSONSerialization dataWithJSONObject:pal options:0 error:nil];
        NSString *pJson = [[NSString alloc] initWithData:pData encoding:NSUTF8StringEncoding];
        NSString *svg = FBStringFromSilk(fb_silk_gallery_svg(pJson.UTF8String));
        if (svg.length) {
            NSImage *img = [[NSImage alloc] initWithData:[svg dataUsingEncoding:NSUTF8StringEncoding]];
            NSImageView *iv = [[NSImageView alloc] initWithFrame:NSMakeRect(0, 0, 170, 78)];
            iv.image = img;
            alert.accessoryView = iv;
        }
        if ([alert runModal] == NSAlertFirstButtonReturn) {
            NSString *res = FBStringFromSilk(fb_silk_theme_use(name.UTF8String));
            (void)res;
            self.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
            [self applyThemeToUI];
            [self savePreferences];
        }
    } else if ([host isEqualToString:@"family"] && families[key]) {
        NSDictionary *fam = families[key];
        NSString *title = fam[@"name"] ?: key;
        NSString *lightSlug = fam[@"light"];
        NSString *darkSlug = fam[@"dark"];
        NSDictionary *lPal = palettes[lightSlug];
        NSDictionary *dPal = palettes[darkSlug];
        if (!lPal || !dPal) return;
        NSAlert *alert = [[NSAlert alloc] init];
        alert.messageText = [NSString stringWithFormat:@"Install the %@ family?", title];
        alert.informativeText = @"Pair light and dark themes with macOS System appearance.";
        [alert addButtonWithTitle:@"Use Family"];
        [alert addButtonWithTitle:@"Cancel"];
        if ([alert runModal] == NSAlertFirstButtonReturn) {
            NSString *lName = lPal[@"name"];
            NSString *dName = dPal[@"name"];
            NSString *res = FBStringFromSilk(fb_silk_theme_pair(lName.UTF8String, dName.UTF8String));
            (void)res;
            self.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
            [self applyThemeToUI];
            [self savePreferences];
        }
    }
}

@end
