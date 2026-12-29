#pragma once
#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>
#import <QuartzCore/QuartzCore.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#include "bridge.h"

static inline NSString *FBStringFromSilk(char *raw) {
    if (!raw) return @"";
    NSString *s = [NSString stringWithUTF8String:raw] ?: @"";
    fb_silk_free(raw);
    return s;
}

static inline id FBJsonFromSilk(char *raw) {
    if (!raw) return nil;
    NSData *data = [NSData dataWithBytes:raw length:strlen(raw)];
    fb_silk_free(raw);
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}

static inline NSColor *FBColorFromHex(NSString *hex, NSColor *fallback) {
    if (![hex isKindOfClass:[NSString class]] || hex.length != 7 || [hex characterAtIndex:0] != '#') {
        return fallback ?: [NSColor labelColor];
    }
    unsigned int rgb = 0;
    NSScanner *sc = [NSScanner scannerWithString:[hex substringFromIndex:1]];
    if (![sc scanHexInt:&rgb]) return fallback ?: [NSColor labelColor];
    CGFloat r = ((rgb >> 16) & 0xFF) / 255.0;
    CGFloat g = ((rgb >> 8) & 0xFF) / 255.0;
    CGFloat b = (rgb & 0xFF) / 255.0;
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1.0];
}

static inline NSString *FBHexFromColor(NSColor *color) {
    NSColor *srgb = [color colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
    if (!srgb) return @"#000000";
    int r = (int)llround(srgb.redComponent * 255.0);
    int g = (int)llround(srgb.greenComponent * 255.0);
    int b = (int)llround(srgb.blueComponent * 255.0);
    return [NSString stringWithFormat:@"#%02x%02x%02x", r, g, b];
}

static inline NSColor *FBThemeColor(NSDictionary *theme, NSString *key) {
    NSString *hex = theme[key];
    return FBColorFromHex(hex, [NSColor labelColor]);
}

// Custom FullBleed-styled UI controls (ui_kit.m)
@interface FBPillButton : NSView
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, copy) NSString *shortcutHint;
@property (nonatomic, copy) NSString *badgeIconBgHex; // optional colored square badge for Settings sidebar
@property (nonatomic, strong) NSColor *bgColor;
@property (nonatomic, strong) NSColor *hoverBgColor;
@property (nonatomic, strong) NSColor *fgColor;
@property (nonatomic, strong) NSColor *mutedColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, assign) CGFloat cornerRadius;
@property (nonatomic, assign) CGFloat fontSize;
@property (nonatomic, assign) NSFontWeight fontWeight;
@property (nonatomic, assign) BOOL centered;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, copy) void (^onClick)(FBPillButton *btn);
@end

@interface FBToggleSwitch : NSView
@property (nonatomic, assign) BOOL on;
@property (nonatomic, strong) NSColor *onColor;
@property (nonatomic, strong) NSColor *offColor;
@property (nonatomic, copy) void (^onToggle)(BOOL newVal);
@end

@interface FBCardBox : NSView
@property (nonatomic, strong) NSColor *fillColor;
@property (nonatomic, strong) NSColor *borderColor;
@property (nonatomic, assign) CGFloat cornerRadius;
@end

@interface FBAppearanceMiniCard : NSView
@property (nonatomic, copy) NSString *modeTitle; // "System", "Light", "Dark"
@property (nonatomic, assign) NSInteger modeKind; // 0=System, 1=Light, 2=Dark
@property (nonatomic, assign) BOOL selected;
@property (nonatomic, copy) NSDictionary *themeDict;
@property (nonatomic, copy) void (^onClick)(void);
@end

@interface FBThemeSamplePreview : NSView
@property (nonatomic, copy) NSDictionary *palette;
@end

@interface FBDotGripView : NSView
@property (nonatomic, copy) NSDictionary *themeDict;
@property (nonatomic, assign) BOOL verticalSplit;
@property (nonatomic, copy) void (^onDragDelta)(CGFloat dx, CGFloat dy);
@property (nonatomic, copy) void (^onClickMenu)(NSView *grip);
@end

@interface FBFlippedView : NSView
@end

@interface FBTabDocument : NSObject
@property (nonatomic, assign) uint64_t tabId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *path;
@property (nonatomic, copy) NSString *source;
@property (nonatomic, copy) NSString *savedSource;
@property (nonatomic, copy) NSString *revision;
@property (nonatomic, assign) BOOL dirty;
@property (nonatomic, assign) BOOL crlf;
@property (nonatomic, assign) BOOL editingProperties;
@property (nonatomic, assign) NSRange selection;
@property (nonatomic, assign) CGFloat sourceScrollY;
@property (nonatomic, assign) CGFloat previewScrollY;
@property (nonatomic, strong) NSUndoManager *undoManager;
@end

@interface FBImageManager : NSObject <NSURLSessionDataDelegate>
+ (instancetype)shared;
- (NSImage *)imageForSource:(NSString *)src
                   docPath:(NSString *)docPath
                autoRemote:(BOOL)autoRemote
                 onUpdated:(void (^)(void))onUpdated;
- (void)requestRemoteLoad:(NSString *)url onUpdated:(void (^)(void))onUpdated;
- (NSString *)placeholderLabelForSource:(NSString *)src alt:(NSString *)alt;
- (void)showLightboxForImage:(NSImage *)img title:(NSString *)title;
- (NSString *)savePastedImageData:(NSData *)data docPath:(NSString *)docPath;
@end

@interface FBNativeText : NSTextView
@property (nonatomic, assign) BOOL isSourcePane;
@property (nonatomic, copy) NSDictionary *themeDict;
@property (nonatomic, copy) NSArray<NSDictionary *> *cards;
@property (nonatomic, assign) BOOL showLineNumbers;
@property (nonatomic, assign) BOOL highlightCurrentLine;
@property (nonatomic, assign) CGFloat zoomFactor;
@property (nonatomic, copy) void (^onSmartReturn)(FBNativeText *view);
@property (nonatomic, copy) void (^onTableCellReturn)(FBNativeText *view);
@property (nonatomic, copy) void (^onSlashTrigger)(FBNativeText *view, NSString *query);
@property (nonatomic, copy) void (^onRichPaste)(FBNativeText *view);
@property (nonatomic, copy) void (^onCardCopy)(NSString *code);
@property (nonatomic, copy) void (^onCardEditToggle)(NSUInteger fenceOffset);
@property (nonatomic, copy) void (^onCardLangPick)(NSUInteger fenceOffset, NSRect anchorRect);
@property (nonatomic, copy) void (^onTaskToggle)(NSUInteger utf16Offset);
@property (nonatomic, copy) void (^onEditPropertiesToggle)(void);
@property (nonatomic, copy) void (^onImageClick)(NSString *src, NSString *alt, NSImage *img);
@property (nonatomic, copy) void (^onFileDrop)(NSArray<NSString *> *paths);
@end

@interface FBAppController : NSObject <NSApplicationDelegate, NSWindowDelegate, NSTextViewDelegate, NSSplitViewDelegate>
@property (nonatomic, strong) NSWindow *mainWindow;
@property (nonatomic, strong) NSWindow *detachedWindow;
@property (nonatomic, strong) NSWindow *settingsWindow;
@property (nonatomic, strong) NSMutableArray<FBTabDocument *> *tabs;
@property (nonatomic, strong) NSMutableArray<FBTabDocument *> *closedTabs;
@property (nonatomic, assign) NSInteger activeTabIndex;
@property (nonatomic, assign) uint64_t nextTabId;
@property (nonatomic, copy) NSString *viewMode;     // "start", "write", "split", "read", "visual"
@property (nonatomic, copy) NSString *editorTool;   // "write", "visual"
@property (nonatomic, copy) NSString *detachedSide; // "", "read", "write"
@property (nonatomic, strong) NSDictionary *activeTheme;
@property (nonatomic, strong) NSDictionary *catalogDict;
@property (nonatomic, strong) NSDictionary *languageIcons;
@property (nonatomic, strong) NSMutableDictionary *prefs;
@property (nonatomic, strong) NSMutableArray<NSString *> *locations;
@property (nonatomic, strong) NSMutableDictionary *folderStyles;
@property (nonatomic, strong) NSMutableArray<NSString *> *recentFiles;
@property (nonatomic, strong) NSMutableDictionary *customShortcuts;
@property (nonatomic, assign) uint64_t agentAccess;
@property (nonatomic, assign) BOOL offscreenTesting;

// UI views
@property (nonatomic, strong) NSView *startScreenView;
@property (nonatomic, strong) NSView *editorContainerView;
@property (nonatomic, strong) NSView *topBarView;
@property (nonatomic, strong) NSView *tabStripView;
@property (nonatomic, strong) NSView *formatToolbarView;
@property (nonatomic, strong) NSView *findBarView;
@property (nonatomic, strong) NSView *bottomBarView;
@property (nonatomic, strong) NSView *sidebarView;
@property (nonatomic, strong) NSView *outlineView;
@property (nonatomic, strong) NSSplitView *paneSplitView;
@property (nonatomic, strong) FBDotGripView *splitGripView;
@property (nonatomic, strong) NSScrollView *sourceScroll;
@property (nonatomic, strong) NSScrollView *previewScroll;
@property (nonatomic, strong) FBNativeText *sourceText;
@property (nonatomic, strong) FBNativeText *previewText;
@property (nonatomic, strong) NSTextField *statsLabel;
@property (nonatomic, strong) NSTextField *findQueryField;
@property (nonatomic, strong) NSTextField *findReplaceField;
@property (nonatomic, strong) NSTextField *findCountLabel;
@property (nonatomic, strong) FBPillButton *findCaseBtn;
@property (nonatomic, strong) FBPillButton *findRegexBtn;
@property (nonatomic, assign) BOOL findMatchCase;
@property (nonatomic, assign) BOOL findUseRegex;
@property (nonatomic, assign) BOOL showSidebar;
@property (nonatomic, assign) BOOL showOutline;
@property (nonatomic, assign) BOOL showFormatBar;
@property (nonatomic, assign) BOOL showStatsBar;
@property (nonatomic, assign) BOOL showFindBar;
@property (nonatomic, assign) BOOL syncingScroll;
@property (nonatomic, copy) NSArray<NSDictionary *> *currentHeadings;
@property (nonatomic, copy) NSArray<NSArray *> *findMatches;
@property (nonatomic, assign) NSInteger currentMatchIndex;

// Core methods implemented in host_main.m
- (FBTabDocument *)activeDoc;
- (void)buildMainMenu;
- (void)reloadActiveDocumentViews;
- (void)renderPreviewForActiveDoc;
- (void)syncTabsToSilk;
- (void)pullTabsFromSilk;
- (void)switchToMode:(NSString *)mode;
- (void)openMarkdownFiles:(NSArray<NSString *> *)paths inNewTabs:(BOOL)newTabs;
- (void)performCommand:(NSString *)op;
- (void)applyEditPlanJson:(NSString *)json;
- (void)savePreferences;
- (void)loadPreferences;
- (void)setAgentAccessLevel:(uint64_t)level;
- (NSString *)bundledCliPath;
@end

@interface FBAppController (EditorWindow)
- (void)setupMainWindow;
- (void)applyThemeToUI;
- (void)refreshTopBar;
- (void)refreshBottomBar;
- (void)refreshTabStrip;
- (void)refreshSidebar;
- (void)refreshOutline;
- (void)refreshStats;
- (void)layoutEditorArea;
- (void)runFindSearch;
@end

@interface FBAppController (Popovers)
- (void)handleDeepLinkURL:(NSString *)urlStr;
- (void)showSlashPopoverForView:(FBNativeText *)view query:(NSString *)query;
- (void)showLanguagePickerForFence:(NSUInteger)fenceOffset anchorRect:(NSRect)rect inView:(NSView *)view;
- (void)showFolderStylePopoverForPath:(NSString *)path relativeToView:(NSView *)view;
@end

@interface FBAppController (Settings)
- (void)showSettingsWindow;
- (void)refreshSettingsAppearance;
@end

void FBRenderPageIntoTextView(
    FBNativeText *textView,
    NSDictionary *pageDict,
    NSDictionary *themeDict,
    NSString *docPath,
    BOOL visualMode,
    BOOL codeLineNumbers,
    BOOL autoRemoteImages,
    CGFloat zoom,
    void (^onImageUpdated)(void)
);

void FBHighlightSourceTextView(FBNativeText *sourceView, NSDictionary *themeDict, CGFloat zoom);
