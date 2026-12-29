// Redesigned FullBleed Settings window matching the original:
// Frameless full-size window, colored macOS sidebar icons with crimson active pill,
// System/Light/Dark mini-window cards, live Theme Builder preview + Basics/Interface/Syntax tabs
// + 34-pair WCAG 2.2 contrast report, crimson toggle switches, and grouped Shortcuts cards.
#import "host_shared.h"

@interface FBSettingsController : NSObject <NSWindowDelegate, NSTextFieldDelegate>
@property (nonatomic, weak) FBAppController *app;
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, strong) NSView *sidebarNav;
@property (nonatomic, strong) NSView *detailPane;
@property (nonatomic, assign) NSInteger selectedCategory; // 0=General,1=Appearance,2=Editor,3=Panes,4=Shortcuts
@property (nonatomic, assign) NSInteger builderTab;       // 0=Basics,1=Interface,2=Syntax & buttons
@property (nonatomic, assign) BOOL showContrastModal;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *history;
@property (nonatomic, assign) NSInteger historyPos;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *builderColors;
@property (nonatomic, copy) NSString *builderBaseName;
@property (nonatomic, strong) FBThemeSamplePreview *samplePreview;
@property (nonatomic, strong) NSTextField *builderNameField;
@property (nonatomic, strong) NSTextField *contrastSummaryLabel;
@property (nonatomic, strong) NSTextField *shortcutSearchField;
@property (nonatomic, copy) NSString *shortcutQuery;
@end

static NSView *FBSettingsLine(NSRect f, NSColor *c) {
    NSView *v = [[NSView alloc] initWithFrame:f];
    v.wantsLayer = YES;
    v.layer.backgroundColor = c.CGColor;
    return v;
}

@implementation FBSettingsController

- (instancetype)initWithApp:(FBAppController *)app {
    self = [super init];
    if (self) {
        _app = app;
        _selectedCategory = 1; // Appearance or General
        _builderTab = 0;
        _history = [NSMutableArray arrayWithObject:@1];
        _historyPos = 0;
        _builderColors = [NSMutableDictionary dictionary];
        _shortcutQuery = @"";
        [self loadBuilderFromBase:(app.activeTheme[@"name"] ?: @"Dark")];
    }
    return self;
}

- (void)loadBuilderFromBase:(NSString *)baseName {
    _builderBaseName = baseName ?: @"Dark";
    NSDictionary *info = FBJsonFromSilk(fb_silk_theme_preview(_builderBaseName.UTF8String, "{}"));
    NSDictionary *pal = info[@"palette"];
    [_builderColors removeAllObjects];
    NSArray *keys = @[@"bar", @"panel", @"editor", @"paper", @"ink", @"muted", @"line", @"hover", @"selected",
                      @"accent", @"button", @"buttonText", @"violet", @"blue", @"green", @"gold", @"code"];
    for (NSString *k in keys) if (pal[k]) _builderColors[k] = pal[k];
}

- (void)show {
    if (!_window) {
        NSWindowStyleMask mask = NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                 NSWindowStyleMaskResizable | NSWindowStyleMaskFullSizeContentView;
        _window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 780, 600)
                                              styleMask:mask
                                                backing:NSBackingStoreBuffered defer:NO];
        _window.title = @"Settings";
        _window.titleVisibility = NSWindowTitleHidden;
        _window.titlebarAppearsTransparent = YES;
        _window.minSize = NSMakeSize(680, 480);
        _window.delegate = self;
        _window.releasedWhenClosed = NO;
        [_window setFrameAutosaveName:@"FullBleedSettingsWindow"];

        NSView *root = [[FBFlippedView alloc] initWithFrame:_window.contentView.bounds];
        root.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        root.wantsLayer = YES;
        _window.contentView = root;

        _sidebarNav = [[FBFlippedView alloc] initWithFrame:NSMakeRect(0, 0, 196, root.bounds.size.height)];
        _sidebarNav.autoresizingMask = NSViewHeightSizable;
        _sidebarNav.wantsLayer = YES;
        [root addSubview:_sidebarNav];

        _detailPane = [[FBFlippedView alloc] initWithFrame:NSMakeRect(196, 0, root.bounds.size.width - 196, root.bounds.size.height)];
        _detailPane.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        _detailPane.wantsLayer = YES;
        [root addSubview:_detailPane];

        [_window center];
    }
    [self refreshAll];
    [_window makeKeyAndOrderFront:nil];
}

- (void)refreshAll {
    if (!_window) return;
    NSDictionary *t = _app.activeTheme;
    if (!t) return;
    BOOL isDark = [t[@"dark"] boolValue];
    _window.appearance = [NSAppearance appearanceNamed:(isDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua)];
    _window.contentView.layer.backgroundColor = FBThemeColor(t, @"editor").CGColor;
    _sidebarNav.layer.backgroundColor = FBThemeColor(t, @"panel").CGColor;
    _detailPane.layer.backgroundColor = FBThemeColor(t, @"editor").CGColor;
    [self renderSidebar];
    [self renderDetail];
}

- (void)windowDidResize:(NSNotification *)notification {
    [self refreshAll];
}

- (void)renderSidebar {
    for (NSView *v in [_sidebarNav.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = _app.activeTheme;
    CGFloat w = _sidebarNav.bounds.size.width;
    CGFloat h = _sidebarNav.bounds.size.height;
    [_sidebarNav addSubview:FBSettingsLine(NSMakeRect(w - 1, 0, 1, h), FBThemeColor(t, @"line"))];

    NSArray *cats = @[
        @[@"General",    @"gearshape.fill",           @"#6b6e78"],
        @[@"Appearance", @"paintpalette.fill",        @"#8b5cf6"],
        @[@"Editor",     @"square.and.pencil",        @"#2563eb"],
        @[@"Panes",      @"rectangle.split.2x1.fill", @"#ea580c"],
        @[@"Shortcuts",  @"keyboard.fill",            @"#0d9488"],
    ];
    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < cats.count; i++) {
        NSArray *c = cats[i];
        BOOL active = ((NSInteger)i == _selectedCategory);
        FBPillButton *btn = [[FBPillButton alloc] initWithFrame:NSMakeRect(12, 54 + i * 38, w - 24, 34)];
        btn.title = c[0];
        btn.symbolName = c[1];
        btn.badgeIconBgHex = c[2];
        btn.cornerRadius = 8.0;
        btn.fontSize = 13.5;
        btn.fontWeight = active ? NSFontWeightSemibold : NSFontWeightMedium;
        btn.bgColor = active ? FBThemeColor(t, @"button") : [NSColor clearColor];
        btn.hoverBgColor = active ? FBThemeColor(t, @"button") : FBThemeColor(t, @"hover");
        btn.fgColor = active ? FBThemeColor(t, @"buttonText") : FBThemeColor(t, @"ink");
        NSInteger idx = (NSInteger)i;
        btn.onClick = ^(FBPillButton *b) { [weakSelf navigateToCategory:idx]; };
        [_sidebarNav addSubview:btn];
    }
}

- (void)navigateToCategory:(NSInteger)cat {
    if (cat == _selectedCategory) return;
    _selectedCategory = cat;
    if (_historyPos + 1 < (NSInteger)_history.count) {
        [_history removeObjectsInRange:NSMakeRange(_historyPos + 1, _history.count - (_historyPos + 1))];
    }
    [_history addObject:@(cat)];
    _historyPos = _history.count - 1;
    [self refreshAll];
}

- (void)renderDetail {
    for (NSView *v in [_detailPane.subviews copy]) [v removeFromSuperview];
    NSDictionary *t = _app.activeTheme;
    CGFloat w = _detailPane.bounds.size.width;
    CGFloat h = _detailPane.bounds.size.height;

    // Header bar with < > nav chevrons + page title
    __weak typeof(self) weakSelf = self;
    FBPillButton *back = [[FBPillButton alloc] initWithFrame:NSMakeRect(18, 12, 26, 26)];
    back.symbolName = @"chevron.left"; back.centered = YES; back.cornerRadius = 6.0; back.fontSize = 13.0;
    back.fgColor = (_historyPos > 0) ? FBThemeColor(t, @"ink") : [FBThemeColor(t, @"muted") colorWithAlphaComponent:0.4];
    back.hoverBgColor = FBThemeColor(t, @"hover");
    back.onClick = ^(FBPillButton *b) {
        if (weakSelf.historyPos > 0) {
            weakSelf.historyPos--;
            weakSelf.selectedCategory = [weakSelf.history[weakSelf.historyPos] integerValue];
            [weakSelf refreshAll];
        }
    };
    [_detailPane addSubview:back];

    FBPillButton *fwd = [[FBPillButton alloc] initWithFrame:NSMakeRect(46, 12, 26, 26)];
    fwd.symbolName = @"chevron.right"; fwd.centered = YES; fwd.cornerRadius = 6.0; fwd.fontSize = 13.0;
    fwd.fgColor = (_historyPos + 1 < (NSInteger)_history.count) ? FBThemeColor(t, @"ink") : [FBThemeColor(t, @"muted") colorWithAlphaComponent:0.4];
    fwd.hoverBgColor = FBThemeColor(t, @"hover");
    fwd.onClick = ^(FBPillButton *b) {
        if (weakSelf.historyPos + 1 < (NSInteger)weakSelf.history.count) {
            weakSelf.historyPos++;
            weakSelf.selectedCategory = [weakSelf.history[weakSelf.historyPos] integerValue];
            [weakSelf refreshAll];
        }
    };
    [_detailPane addSubview:fwd];

    NSArray *titles = @[@"General", @"Appearance", @"Editor", @"Panes", @"Shortcuts"];
    NSTextField *hdr = [NSTextField labelWithString:titles[_selectedCategory]];
    hdr.font = [NSFont systemFontOfSize:16.5 weight:NSFontWeightSemibold];
    hdr.textColor = FBThemeColor(t, @"ink");
    hdr.frame = NSMakeRect(82, 15, 280, 22);
    [_detailPane addSubview:hdr];

    NSScrollView *scroll = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 48, w, h - 48)];
    scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    scroll.hasVerticalScroller = YES;
    scroll.drawsBackground = NO;

    CGFloat innerW = MAX(420.0, w - 44.0);
    FBFlippedView *doc = [[FBFlippedView alloc] initWithFrame:NSMakeRect(0, 0, w, 860)];
    CGFloat y = 8.0;

    if (_selectedCategory == 0) {
        y = [self buildGeneralInto:doc width:innerW startY:y];
    } else if (_selectedCategory == 1) {
        y = [self buildAppearanceInto:doc width:innerW startY:y];
    } else if (_selectedCategory == 2) {
        y = [self buildEditorInto:doc width:innerW startY:y];
    } else if (_selectedCategory == 3) {
        y = [self buildPanesInto:doc width:innerW startY:y];
    } else {
        y = [self buildShortcutsInto:doc width:innerW startY:y];
    }
    doc.frame = NSMakeRect(0, 0, w, MAX(h - 48, y + 28));
    scroll.documentView = doc;
    [_detailPane addSubview:scroll];
}

- (CGFloat)addToggleCardInto:(NSView *)parent title:(NSString *)secTitle rows:(NSArray<NSArray *> *)rows width:(CGFloat)w startY:(CGFloat)y {
    NSDictionary *t = _app.activeTheme;
    NSTextField *sh = [NSTextField labelWithString:secTitle];
    sh.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    sh.textColor = FBThemeColor(t, @"ink");
    sh.frame = NSMakeRect(22, y, w, 20);
    [parent addSubview:sh];
    y += 28;

    CGFloat rowH = 44.0;
    FBCardBox *card = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, rows.count * rowH)];
    card.fillColor = FBThemeColor(t, @"code");
    card.borderColor = FBThemeColor(t, @"line");
    [parent addSubview:card];

    __weak typeof(self) weakSelf = self;
    for (NSUInteger i = 0; i < rows.count; i++) {
        if (i > 0) [card addSubview:FBSettingsLine(NSMakeRect(14, i * rowH, w - 28, 1), FBThemeColor(t, @"line"))];
        NSString *key = rows[i][0], *label = rows[i][1];
        NSTextField *lbl = [NSTextField labelWithString:label];
        lbl.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightRegular];
        lbl.textColor = FBThemeColor(t, @"ink");
        lbl.frame = NSMakeRect(16, i * rowH + 13, w - 80, 18);
        [card addSubview:lbl];

        FBToggleSwitch *sw = [[FBToggleSwitch alloc] initWithFrame:NSMakeRect(w - 54, i * rowH + 11, 38, 22)];
        sw.on = [_app.prefs[key] boolValue];
        sw.onColor = FBThemeColor(t, @"button");
        sw.offColor = FBThemeColor(t, @"line");
        sw.onToggle = ^(BOOL nv) {
            weakSelf.app.prefs[key] = @(nv);
            [weakSelf.app savePreferences];
            [weakSelf.app applyThemeToUI];
            [weakSelf.app layoutEditorArea];
        };
        [card addSubview:sw];
    }
    return y + rows.count * rowH + 22;
}

- (CGFloat)buildGeneralInto:(NSView *)doc width:(CGFloat)w startY:(CGFloat)y {
    NSDictionary *t = _app.activeTheme;
    y = [self addToggleCardInto:doc title:@"Startup & Media" rows:@[
        @[@"start_screen", @"Show start screen on launch"],
        @[@"remote_images", @"Load remote images automatically"],
    ] width:w startY:y];

    // Default Markdown App card
    NSTextField *dh = [NSTextField labelWithString:@"Default Application"];
    dh.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    dh.textColor = FBThemeColor(t, @"ink");
    dh.frame = NSMakeRect(22, y, w, 20); [doc addSubview:dh]; y += 28;

    FBCardBox *defCard = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, 50)];
    defCard.fillColor = FBThemeColor(t, @"code"); defCard.borderColor = FBThemeColor(t, @"line");
    NSTextField *dl = [NSTextField labelWithString:@"Open .md and .markdown files with FullBleed"];
    dl.font = [NSFont systemFontOfSize:13.0]; dl.textColor = FBThemeColor(t, @"ink");
    dl.frame = NSMakeRect(16, 16, w - 160, 18); [defCard addSubview:dl];

    FBPillButton *makeDef = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 134, 10, 120, 30)];
    makeDef.title = @"Make Default"; makeDef.centered = YES; makeDef.cornerRadius = 7.0; makeDef.fontSize = 12.5;
    makeDef.bgColor = FBThemeColor(t, @"hover"); makeDef.hoverBgColor = FBThemeColor(t, @"line");
    makeDef.fgColor = FBThemeColor(t, @"ink"); makeDef.borderColor = FBThemeColor(t, @"line");
    makeDef.onClick = ^(FBPillButton *b) {
        UTType *mdType = [UTType typeWithIdentifier:@"net.daringfireball.markdown"];
        if (mdType) [[NSWorkspace sharedWorkspace] setDefaultApplicationAtURL:[NSBundle mainBundle].bundleURL toOpenContentType:mdType completionHandler:^(NSError *e) {}];
    };
    [defCard addSubview:makeDef];
    [doc addSubview:defCard]; y += 72;

    // CLI & MCP Access
    NSTextField *ah = [NSTextField labelWithString:@"CLI and MCP Access"];
    ah.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    ah.textColor = FBThemeColor(t, @"ink");
    ah.frame = NSMakeRect(22, y, w, 20); [doc addSubview:ah]; y += 28;

    FBCardBox *agCard = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, 106)];
    agCard.fillColor = FBThemeColor(t, @"code"); agCard.borderColor = FBThemeColor(t, @"line");
    NSArray *levels = @[@"Off", @"Read Only", @"Read & Edit"];
    __weak typeof(self) weakSelf = self;
    CGFloat segW = floor((w - 40.0) / 3.0);
    for (NSUInteger i = 0; i < 3; i++) {
        BOOL sel = (_app.agentAccess == i);
        FBPillButton *sb = [[FBPillButton alloc] initWithFrame:NSMakeRect(14 + i * (segW + 6), 14, segW, 32)];
        sb.title = levels[i]; sb.centered = YES; sb.cornerRadius = 7.0; sb.fontSize = 12.5;
        sb.bgColor = sel ? FBThemeColor(t, @"selected") : FBThemeColor(t, @"bar");
        sb.hoverBgColor = FBThemeColor(t, @"hover");
        sb.fgColor = sel ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"ink");
        sb.borderColor = sel ? FBThemeColor(t, @"accent") : FBThemeColor(t, @"line");
        uint64_t lvl = i;
        sb.onClick = ^(FBPillButton *b) { [weakSelf.app setAgentAccessLevel:lvl]; [weakSelf refreshAll]; };
        [agCard addSubview:sb];
    }

    FBPillButton *cpCli = [[FBPillButton alloc] initWithFrame:NSMakeRect(14, 62, 130, 30)];
    cpCli.title = @"Copy CLI Path"; cpCli.centered = YES; cpCli.cornerRadius = 7.0; cpCli.fontSize = 12.5;
    cpCli.bgColor = FBThemeColor(t, @"hover"); cpCli.hoverBgColor = FBThemeColor(t, @"line");
    cpCli.fgColor = FBThemeColor(t, @"ink"); cpCli.borderColor = FBThemeColor(t, @"line");
    cpCli.onClick = ^(FBPillButton *b) {
        NSPasteboard *pb = [NSPasteboard generalPasteboard]; [pb clearContents];
        [pb setString:[weakSelf.app bundledCliPath] forType:NSPasteboardTypeString];
    };
    [agCard addSubview:cpCli];

    FBPillButton *cpMcp = [[FBPillButton alloc] initWithFrame:NSMakeRect(154, 62, 146, 30)];
    cpMcp.title = @"Copy MCP Config"; cpMcp.centered = YES; cpMcp.cornerRadius = 7.0; cpMcp.fontSize = 12.5;
    cpMcp.bgColor = FBThemeColor(t, @"hover"); cpMcp.hoverBgColor = FBThemeColor(t, @"line");
    cpMcp.fgColor = FBThemeColor(t, @"ink"); cpMcp.borderColor = FBThemeColor(t, @"line");
    cpMcp.onClick = ^(FBPillButton *b) {
        NSString *cfg = FBStringFromSilk(fb_silk_mcp_config([weakSelf.app bundledCliPath].UTF8String, weakSelf.app.agentAccess));
        NSPasteboard *pb = [NSPasteboard generalPasteboard]; [pb clearContents];
        [pb setString:cfg forType:NSPasteboardTypeString];
    };
    [agCard addSubview:cpMcp];

    [doc addSubview:agCard];
    return y + 126;
}

- (CGFloat)buildAppearanceInto:(NSView *)doc width:(CGFloat)w startY:(CGFloat)y {
    NSDictionary *t = _app.activeTheme;
    NSDictionary *tInfo = FBJsonFromSilk(fb_silk_themes_json());
    NSArray<NSDictionary *> *themes = tInfo[@"themes"] ?: @[];
    NSString *curApp = tInfo[@"appearance"] ?: @"System";

    // 1. 3 Visual Mini-Window Cards (System | Light | Dark) matching v1_04.png!
    CGFloat cardGap = 12.0;
    CGFloat cardW = floor((w - cardGap * 2.0) / 3.0);
    __weak typeof(self) weakSelf = self;
    NSArray *modes = @[@"System", @"Light", @"Dark"];
    for (NSUInteger i = 0; i < 3; i++) {
        FBAppearanceMiniCard *mc = [[FBAppearanceMiniCard alloc] initWithFrame:NSMakeRect(22 + i * (cardW + cardGap), y, cardW, 102)];
        mc.modeTitle = modes[i];
        mc.modeKind = (NSInteger)i;
        mc.themeDict = t;
        mc.selected = [curApp caseInsensitiveCompare:modes[i]] == NSOrderedSame;
        NSString *targetName = modes[i];
        mc.onClick = ^{
            NSString *res = FBStringFromSilk(fb_silk_theme_use(targetName.UTF8String)); (void)res;
            weakSelf.app.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
            [weakSelf.app applyThemeToUI];
            [weakSelf.app savePreferences];
        };
        [doc addSubview:mc];
    }
    y += 118;

    // 2. Theme library card
    NSTextField *tlh = [NSTextField labelWithString:@"Theme library"];
    tlh.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold];
    tlh.textColor = FBThemeColor(t, @"ink");
    tlh.frame = NSMakeRect(22, y, w, 20); [doc addSubview:tlh]; y += 26;

    FBCardBox *libCard = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, 52)];
    libCard.fillColor = FBThemeColor(t, @"code"); libCard.borderColor = FBThemeColor(t, @"line");
    NSPopUpButton *libPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(12, 12, w - 244, 28) pullsDown:NO];
    [libPop addItemWithTitle:@"System"];
    for (NSDictionary *th in themes) [libPop addItemWithTitle:th[@"name"] ?: @""];
    [libPop selectItemWithTitle:curApp];
    libPop.target = self; libPop.action = @selector(selectAppearance:);
    [libCard addSubview:libPop];

    FBPillButton *browseBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 224, 11, 74, 30)];
    browseBtn.title = @"Browse ↗"; browseBtn.centered = YES; browseBtn.cornerRadius = 7.0; browseBtn.fontSize = 12.0;
    browseBtn.bgColor = FBThemeColor(t, @"hover"); browseBtn.hoverBgColor = FBThemeColor(t, @"line");
    browseBtn.fgColor = FBThemeColor(t, @"ink"); browseBtn.borderColor = FBThemeColor(t, @"line");
    browseBtn.onClick = ^(FBPillButton *b) { [[NSWorkspace sharedWorkspace] openURL:[NSURL URLWithString:@"https://fullbleed.app/themes/"]]; };
    [libCard addSubview:browseBtn];

    FBPillButton *folderBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 144, 11, 64, 30)];
    folderBtn.title = @"Folder"; folderBtn.centered = YES; folderBtn.cornerRadius = 7.0; folderBtn.fontSize = 12.0;
    folderBtn.bgColor = FBThemeColor(t, @"hover"); folderBtn.hoverBgColor = FBThemeColor(t, @"line");
    folderBtn.fgColor = FBThemeColor(t, @"ink"); folderBtn.borderColor = FBThemeColor(t, @"line");
    folderBtn.onClick = ^(FBPillButton *b) {
        NSString *dir = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/FullSilk/Themes"];
        [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:dir]];
    };
    [libCard addSubview:folderBtn];

    FBPillButton *reloadBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 74, 11, 62, 30)];
    reloadBtn.title = @"Reload"; reloadBtn.centered = YES; reloadBtn.cornerRadius = 7.0; reloadBtn.fontSize = 12.0;
    reloadBtn.bgColor = FBThemeColor(t, @"hover"); reloadBtn.hoverBgColor = FBThemeColor(t, @"line");
    reloadBtn.fgColor = FBThemeColor(t, @"ink"); reloadBtn.borderColor = FBThemeColor(t, @"line");
    reloadBtn.onClick = ^(FBPillButton *b) { [weakSelf refreshAll]; };
    [libCard addSubview:reloadBtn];
    [doc addSubview:libCard]; y += 68;

    // 3. Follow macOS card (Light mode / Dark mode side by side)
    NSTextField *fmh = [NSTextField labelWithString:@"Follow macOS"];
    fmh.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold]; fmh.textColor = FBThemeColor(t, @"ink");
    fmh.frame = NSMakeRect(22, y, 120, 20); [doc addSubview:fmh];
    NSTextField *fms = [NSTextField labelWithString:@"Choose a pair to turn on System appearance."];
    fms.font = [NSFont systemFontOfSize:12.0]; fms.textColor = FBThemeColor(t, @"muted");
    fms.frame = NSMakeRect(136, y + 1, w - 140, 18); [doc addSubview:fms]; y += 26;

    FBCardBox *pairCard = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, 74)];
    pairCard.fillColor = FBThemeColor(t, @"code"); pairCard.borderColor = FBThemeColor(t, @"line");
    CGFloat halfW = floor((w - 38.0) * 0.5);
    NSTextField *ll = [NSTextField labelWithString:@"Light mode"]; ll.font = [NSFont systemFontOfSize:11.5]; ll.textColor = FBThemeColor(t, @"muted");
    ll.frame = NSMakeRect(14, 10, halfW, 16); [pairCard addSubview:ll];
    NSPopUpButton *lPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(12, 32, halfW, 28) pullsDown:NO];
    for (NSDictionary *th in themes) if (![th[@"dark"] boolValue]) [lPop addItemWithTitle:th[@"name"] ?: @""];
    [lPop selectItemWithTitle:tInfo[@"light"] ?: @"Light"];
    lPop.identifier = @"light"; lPop.target = self; lPop.action = @selector(selectPairTheme:);
    [pairCard addSubview:lPop];

    NSTextField *dl = [NSTextField labelWithString:@"Dark mode"]; dl.font = [NSFont systemFontOfSize:11.5]; dl.textColor = FBThemeColor(t, @"muted");
    dl.frame = NSMakeRect(24 + halfW, 10, halfW, 16); [pairCard addSubview:dl];
    NSPopUpButton *dPop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(22 + halfW, 32, halfW, 28) pullsDown:NO];
    for (NSDictionary *th in themes) if ([th[@"dark"] boolValue]) [dPop addItemWithTitle:th[@"name"] ?: @""];
    [dPop selectItemWithTitle:tInfo[@"dark"] ?: @"Dark"];
    dPop.identifier = @"dark"; dPop.target = self; dPop.action = @selector(selectPairTheme:);
    [pairCard addSubview:dPop];
    [doc addSubview:pairCard]; y += 92;

    // 4. Create a theme (live split preview + Basics / Interface / Syntax & buttons tabs + WCAG contrast!)
    NSTextField *cth = [NSTextField labelWithString:@"Create a theme"];
    cth.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold]; cth.textColor = FBThemeColor(t, @"ink");
    cth.frame = NSMakeRect(22, y, w, 20); [doc addSubview:cth]; y += 26;

    FBCardBox *bCard = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, 380)];
    bCard.fillColor = FBThemeColor(t, @"code"); bCard.borderColor = FBThemeColor(t, @"line");

    NSTextField *swLbl = [NSTextField labelWithString:@"Start with"];
    swLbl.font = [NSFont systemFontOfSize:12.5]; swLbl.textColor = FBThemeColor(t, @"muted");
    swLbl.frame = NSMakeRect(14, 16, 72, 18); [bCard addSubview:swLbl];

    NSPopUpButton *basePop = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(86, 11, w - 178, 28) pullsDown:NO];
    for (NSDictionary *th in themes) [basePop addItemWithTitle:th[@"name"] ?: @""];
    [basePop selectItemWithTitle:_builderBaseName];
    basePop.target = self; basePop.action = @selector(selectBuilderBase:);
    [bCard addSubview:basePop];

    FBPillButton *rstBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 82, 11, 68, 28)];
    rstBtn.title = @"Reset"; rstBtn.centered = YES; rstBtn.cornerRadius = 7.0; rstBtn.fontSize = 12.0;
    rstBtn.bgColor = FBThemeColor(t, @"hover"); rstBtn.hoverBgColor = FBThemeColor(t, @"line");
    rstBtn.fgColor = FBThemeColor(t, @"ink"); rstBtn.borderColor = FBThemeColor(t, @"line");
    rstBtn.onClick = ^(FBPillButton *b) { [weakSelf loadBuilderFromBase:weakSelf.builderBaseName]; [weakSelf refreshAll]; };
    [bCard addSubview:rstBtn];

    // Live split-editor sample preview
    _samplePreview = [[FBThemeSamplePreview alloc] initWithFrame:NSMakeRect(14, 48, w - 28, 114)];
    _samplePreview.palette = _builderColors;
    [bCard addSubview:_samplePreview];

    // 3 group tabs: Basics | Interface | Syntax & buttons
    NSArray *gTabs = @[@"Basics", @"Interface", @"Syntax & buttons"];
    CGFloat gtW = floor((w - 28.0) / 3.0);
    for (NSUInteger i = 0; i < 3; i++) {
        BOOL sel = (_builderTab == (NSInteger)i);
        FBPillButton *tb = [[FBPillButton alloc] initWithFrame:NSMakeRect(14 + i * gtW, 174, gtW - 4, 28)];
        tb.title = gTabs[i]; tb.centered = YES; tb.cornerRadius = 7.0; tb.fontSize = 12.0;
        tb.bgColor = sel ? FBThemeColor(t, @"selected") : [NSColor clearColor];
        tb.hoverBgColor = FBThemeColor(t, @"hover");
        tb.fgColor = sel ? FBThemeColor(t, @"ink") : FBThemeColor(t, @"muted");
        NSInteger idx = (NSInteger)i;
        tb.onClick = ^(FBPillButton *b) { weakSelf.builderTab = idx; [weakSelf refreshAll]; };
        [bCard addSubview:tb];
    }

    NSArray<NSArray *> *groupDefs = @[
        @[@[@"editor", @"Editor"], @[@"paper", @"Preview"], @[@"ink", @"Text"],
          @[@"accent", @"Accent"], @[@"muted", @"Secondary"], @[@"code", @"Code block"]],
        @[@[@"bar", @"Toolbar"], @[@"panel", @"Sidebar"], @[@"line", @"Divider"],
          @[@"hover", @"Hover"], @[@"selected", @"Selection"]],
        @[@[@"violet", @"Keyword"], @[@"blue", @"Function"], @[@"green", @"String"],
          @[@"gold", @"Number"], @[@"button", @"Button"], @[@"buttonText", @"Button text"]],
    ];
    NSArray<NSArray *> *fields = groupDefs[_builderTab];
    CGFloat colW = floor((w - 44.0) / 3.0);
    for (NSUInteger i = 0; i < fields.count; i++) {
        NSUInteger col = i % 3, row = i / 3;
        CGFloat fx = 14 + col * (colW + 8);
        CGFloat fy = 212 + row * 50;
        NSString *key = fields[i][0], *lbl = fields[i][1];
        NSTextField *fl = [NSTextField labelWithString:lbl];
        fl.font = [NSFont systemFontOfSize:11.5]; fl.textColor = FBThemeColor(t, @"muted");
        fl.frame = NSMakeRect(fx, fy, colW, 14); [bCard addSubview:fl];

        NSColorWell *well = [[NSColorWell alloc] initWithFrame:NSMakeRect(fx, fy + 18, 28, 24)];
        well.color = FBColorFromHex(_builderColors[key], [NSColor labelColor]);
        well.identifier = key; well.target = self; well.action = @selector(builderColorChanged:);
        [bCard addSubview:well];

        NSTextField *hx = [NSTextField labelWithString:_builderColors[key] ?: @"#000000"];
        hx.font = [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightRegular];
        hx.textColor = FBThemeColor(t, @"ink");
        hx.frame = NSMakeRect(fx + 34, fy + 21, colW - 36, 18); [bCard addSubview:hx];
    }

    // WCAG footer + Save Theme row
    _contrastSummaryLabel = [NSTextField labelWithString:@""];
    _contrastSummaryLabel.font = [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium];
    _contrastSummaryLabel.textColor = FBThemeColor(t, @"muted");
    _contrastSummaryLabel.frame = NSMakeRect(14, 316, w - 160, 18);
    [bCard addSubview:_contrastSummaryLabel];
    [self updateContrastSummary];

    FBPillButton *chkBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 134, 310, 120, 28)];
    chkBtn.title = @"Check contrast"; chkBtn.centered = YES; chkBtn.cornerRadius = 7.0; chkBtn.fontSize = 12.0;
    chkBtn.bgColor = FBThemeColor(t, @"hover"); chkBtn.hoverBgColor = FBThemeColor(t, @"line");
    chkBtn.fgColor = FBThemeColor(t, @"ink"); chkBtn.borderColor = FBThemeColor(t, @"line");
    chkBtn.onClick = ^(FBPillButton *b) { [weakSelf showContrastReportAlert]; };
    [bCard addSubview:chkBtn];

    _builderNameField = [[NSTextField alloc] initWithFrame:NSMakeRect(14, 344, w - 156, 24)];
    _builderNameField.placeholderString = @"Theme name…";
    [bCard addSubview:_builderNameField];

    FBPillButton *saveBtn = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 134, 342, 120, 28)];
    saveBtn.title = @"Save Theme"; saveBtn.centered = YES; saveBtn.cornerRadius = 7.0; saveBtn.fontSize = 12.5;
    saveBtn.bgColor = FBThemeColor(t, @"button"); saveBtn.hoverBgColor = [FBThemeColor(t, @"button") colorWithAlphaComponent:0.88];
    saveBtn.fgColor = FBThemeColor(t, @"buttonText");
    saveBtn.onClick = ^(FBPillButton *b) { [weakSelf saveBuilderTheme:b]; };
    [bCard addSubview:saveBtn];

    [doc addSubview:bCard];
    return y + 400;
}

- (CGFloat)buildEditorInto:(NSView *)doc width:(CGFloat)w startY:(CGFloat)y {
    y = [self addToggleCardInto:doc title:@"Documents" rows:@[
        @[@"tabs", @"Open documents in tabs"],
    ] width:w startY:y];
    y = [self addToggleCardInto:doc title:@"Writing" rows:@[
        @[@"numbers", @"Show line numbers in Source"],
        @[@"code_numbers", @"Show line numbers in code blocks"],
        @[@"wrap", @"Wrap long lines"],
        @[@"current", @"Highlight the current line"],
        @[@"slash", @"Enable slash commands in Source and Visual"],
        @[@"align_tables", @"Automatically align Markdown tables"],
    ] width:w startY:y];
    return y;
}

- (CGFloat)buildPanesInto:(NSView *)doc width:(CGFloat)w startY:(CGFloat)y {
    y = [self addToggleCardInto:doc title:@"Split Panes" rows:@[
        @[@"sync", @"Synchronize scrolling in Split mode"],
        @[@"vertical", @"Stack panes vertically"],
        @[@"reverse", @"Swap pane order (Preview first)"],
    ] width:w startY:y];
    return y;
}

- (CGFloat)buildShortcutsInto:(NSView *)doc width:(CGFloat)w startY:(CGFloat)y {
    NSDictionary *t = _app.activeTheme;
    NSTextField *hint = [NSTextField labelWithString:@"Built-in keyboard shortcuts across FullBleed."];
    hint.font = [NSFont systemFontOfSize:12.0]; hint.textColor = FBThemeColor(t, @"muted");
    hint.frame = NSMakeRect(22, y, w, 18); [doc addSubview:hint]; y += 28;

    NSArray *sections = @[
        @[@"FullSilk", @[@[@"Settings…", @"⌘ ,"]]],
        @[@"File", @[@[@"New", @"⌘ N"], @[@"Open…", @"⌘ O"], @[@"Open Folder…", @"⇧ ⌘ O"],
                     @[@"Save", @"⌘ S"], @[@"Save As…", @"⇧ ⌘ S"], @[@"Export HTML…", @"⇧ ⌘ E"],
                     @[@"Print Preview / PDF…", @"⌘ P"], @[@"Close Tab or Window", @"⌘ W"]]],
        @[@"Format", @[@[@"Bold", @"⌘ B"], @[@"Italic", @"⌘ I"], @[@"Strikethrough", @"⇧ ⌘ X"],
                       @[@"Link", @"⌘ K"], @[@"Inline Code", @"⌘ E"], @[@"Code Block…", @"⇧ ⌘ L"], @[@"Note Callout", @"⇧ ⌘ A"]]],
        @[@"View", @[@[@"Source / Split / Preview / Visual", @"⌘ 1–4"], @[@"Toggle Sidebar", @"⇧ ⌘ B"],
                     @[@"Formatting Toolbar", @"⇧ ⌘ F"], @[@"Status Bar", @"⌘ /"], @[@"Swap Panes", @"⇧ ⌘ R"], @[@"Pop Out Preview", @"⇧ ⌘ P"]]],
    ];
    for (NSArray *sec in sections) {
        NSTextField *sh = [NSTextField labelWithString:sec[0]];
        sh.font = [NSFont systemFontOfSize:13.0 weight:NSFontWeightSemibold]; sh.textColor = FBThemeColor(t, @"ink");
        sh.frame = NSMakeRect(22, y, w, 20); [doc addSubview:sh]; y += 26;

        NSArray *rows = sec[1];
        CGFloat rowH = 42.0;
        FBCardBox *card = [[FBCardBox alloc] initWithFrame:NSMakeRect(22, y, w, rows.count * rowH)];
        card.fillColor = FBThemeColor(t, @"code"); card.borderColor = FBThemeColor(t, @"line");
        for (NSUInteger i = 0; i < rows.count; i++) {
            if (i > 0) [card addSubview:FBSettingsLine(NSMakeRect(14, i * rowH, w - 28, 1), FBThemeColor(t, @"line"))];
            NSTextField *lbl = [NSTextField labelWithString:rows[i][0]];
            lbl.font = [NSFont systemFontOfSize:13.0]; lbl.textColor = FBThemeColor(t, @"ink");
            lbl.frame = NSMakeRect(16, i * rowH + 12, w - 130, 18); [card addSubview:lbl];

            FBPillButton *kp = [[FBPillButton alloc] initWithFrame:NSMakeRect(w - 104, i * rowH + 8, 90, 26)];
            kp.title = rows[i][1]; kp.centered = YES; kp.cornerRadius = 6.0; kp.fontSize = 12.0;
            kp.bgColor = FBThemeColor(t, @"bar"); kp.fgColor = FBThemeColor(t, @"ink");
            kp.borderColor = FBThemeColor(t, @"line");
            [card addSubview:kp];
        }
        [doc addSubview:card];
        y += rows.count * rowH + 20;
    }
    return y;
}

- (void)selectAppearance:(NSPopUpButton *)sender {
    NSString *title = sender.titleOfSelectedItem ?: @"System";
    NSString *res = FBStringFromSilk(fb_silk_theme_use(title.UTF8String)); (void)res;
    _app.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
    [_app applyThemeToUI];
    [_app savePreferences];
}

- (void)selectPairTheme:(NSPopUpButton *)sender {
    NSDictionary *info = FBJsonFromSilk(fb_silk_themes_json());
    NSString *light = [sender.identifier isEqualToString:@"light"] ? sender.titleOfSelectedItem : (info[@"light"] ?: @"Light");
    NSString *dark  = [sender.identifier isEqualToString:@"dark"]  ? sender.titleOfSelectedItem : (info[@"dark"] ?: @"Dark");
    NSString *res = FBStringFromSilk(fb_silk_theme_pair(light.UTF8String, dark.UTF8String)); (void)res;
    _app.activeTheme = FBJsonFromSilk(fb_silk_active_theme_json());
    [_app applyThemeToUI];
    [_app savePreferences];
}

- (void)selectBuilderBase:(NSPopUpButton *)sender {
    [self loadBuilderFromBase:(sender.titleOfSelectedItem ?: @"Dark")];
    [self refreshAll];
}

- (void)builderColorChanged:(NSColorWell *)sender {
    if (!sender.identifier) return;
    _builderColors[sender.identifier] = FBHexFromColor(sender.color);
    _samplePreview.palette = _builderColors;
    [_samplePreview setNeedsDisplay:YES];
    [self updateContrastSummary];
}

- (void)updateContrastSummary {
    NSData *d = [NSJSONSerialization dataWithJSONObject:_builderColors options:0 error:nil];
    NSString *cJson = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}";
    NSDictionary *res = FBJsonFromSilk(fb_silk_theme_preview(_builderBaseName.UTF8String, cJson.UTF8String));
    NSArray<NSDictionary *> *checks = res[@"contrast"] ?: @[];
    NSInteger passed = 0;
    for (NSDictionary *c in checks) if ([c[@"aa"] boolValue]) passed++;
    _contrastSummaryLabel.stringValue = [NSString stringWithFormat:@"WCAG AA  ·  %ld of %lu pairs pass", (long)passed, (unsigned long)checks.count];
}

- (void)showContrastReportAlert {
    NSData *d = [NSJSONSerialization dataWithJSONObject:_builderColors options:0 error:nil];
    NSString *cJson = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}";
    NSDictionary *res = FBJsonFromSilk(fb_silk_theme_preview(_builderBaseName.UTF8String, cJson.UTF8String));
    NSArray<NSDictionary *> *checks = res[@"contrast"] ?: @[];
    NSMutableString *txt = [NSMutableString string];
    for (NSDictionary *c in checks) {
        [txt appendFormat:@"%@  %-10s on %-8s  %4.2f:1  (%@)\n",
            [c[@"aa"] boolValue] ? @"✓" : @"✗", [c[@"foreground"] UTF8String], [c[@"background"] UTF8String],
            [c[@"ratio"] doubleValue], c[@"kind"]];
    }
    NSAlert *a = [[NSAlert alloc] init];
    a.messageText = _contrastSummaryLabel.stringValue;
    NSScrollView *sc = [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 420, 260)];
    sc.hasVerticalScroller = YES;
    NSTextView *tv = [[NSTextView alloc] initWithFrame:sc.bounds];
    tv.editable = NO; tv.font = [NSFont monospacedSystemFontOfSize:11.5 weight:NSFontWeightRegular]; tv.string = txt;
    sc.documentView = tv;
    a.accessoryView = sc;
    [a runModal];
}

- (void)saveBuilderTheme:(id)sender {
    NSString *name = [_builderNameField.stringValue stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!name.length) return;
    NSData *d = [NSJSONSerialization dataWithJSONObject:_builderColors options:0 error:nil];
    NSString *cJson = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"{}";
    NSDictionary *res = FBJsonFromSilk(fb_silk_theme_create(name.UTF8String, _builderBaseName.UTF8String, cJson.UTF8String));
    if (res[@"error"]) {
        NSAlert *a = [[NSAlert alloc] init]; a.messageText = @"Could not save theme"; a.informativeText = res[@"error"]; [a runModal];
    } else {
        _builderNameField.stringValue = @"";
        [self refreshAll];
    }
}

@end

static FBSettingsController *gSettingsCtrl = nil;

@implementation FBAppController (Settings)
- (void)showSettingsWindow {
    if (!gSettingsCtrl) gSettingsCtrl = [[FBSettingsController alloc] initWithApp:self];
    [gSettingsCtrl show];
}
- (void)refreshSettingsAppearance {
    if (gSettingsCtrl) [gSettingsCtrl refreshAll];
}
@end
