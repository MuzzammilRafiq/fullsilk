// Custom sleek CoreGraphics UI controls matching FullBleed's native aesthetic.
#import "host_shared.h"

@implementation FBFlippedView
- (BOOL)isFlipped { return YES; }
@end

@implementation FBPillButton {
    BOOL _hovered;
    BOOL _pressed;
    NSTrackingArea *_tracking;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        _cornerRadius = 8.0;
        _fontSize = 13.0;
        _fontWeight = NSFontWeightMedium;
        _centered = NO;
    }
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                             options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                               owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}

- (void)mouseEntered:(NSEvent *)event { _hovered = YES; [self setNeedsDisplay:YES]; }
- (void)mouseExited:(NSEvent *)event  { _hovered = NO; _pressed = NO; [self setNeedsDisplay:YES]; }
- (void)mouseDown:(NSEvent *)event    { _pressed = YES; [self setNeedsDisplay:YES]; }
- (void)mouseUp:(NSEvent *)event {
    BOOL inside = NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds);
    _pressed = NO;
    [self setNeedsDisplay:YES];
    if (inside && self.onClick) self.onClick(self);
}

- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    NSColor *fill = self.bgColor;
    if (_pressed && self.hoverBgColor) fill = [self.hoverBgColor colorWithAlphaComponent:0.85];
    else if (_hovered && self.hoverBgColor) fill = self.hoverBgColor;

    NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(b, 0.5, 0.5)
                                                         xRadius:self.cornerRadius yRadius:self.cornerRadius];
    if (fill) {
        [fill setFill];
        [path fill];
    }
    if (self.borderColor) {
        [self.borderColor setStroke];
        path.lineWidth = 1.0;
        [path stroke];
    }

    NSColor *fg = self.fgColor ?: [NSColor labelColor];
    NSFont *font = [NSFont systemFontOfSize:self.fontSize weight:self.fontWeight];
    NSDictionary *attrs = @{NSFontAttributeName: font, NSForegroundColorAttributeName: fg};

    CGFloat contentW = 0;
    NSSize textSz = self.title.length ? [self.title sizeWithAttributes:attrs] : NSZeroSize;
    CGFloat iconW = self.badgeIconBgHex.length ? 22.0 : (self.symbolName.length ? 16.0 : 0.0);
    CGFloat gap = (iconW > 0 && self.title.length > 0) ? 7.0 : 0.0;
    contentW = iconW + gap + textSz.width;

    CGFloat x = self.centered ? floor((b.size.width - contentW) * 0.5) : 12.0;

    if (self.badgeIconBgHex.length && self.symbolName.length) {
        // Colored macOS Settings-style square icon badge
        NSRect sq = NSMakeRect(x, floor((b.size.height - 22.0) * 0.5), 22.0, 22.0);
        NSBezierPath *sqPath = [NSBezierPath bezierPathWithRoundedRect:sq xRadius:5.5 yRadius:5.5];
        [FBColorFromHex(self.badgeIconBgHex, fg) setFill];
        [sqPath fill];
        NSImage *sym = [NSImage imageWithSystemSymbolName:self.symbolName accessibilityDescription:self.title];
        if (sym) {
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:12.0 weight:NSFontWeightSemibold];
            cfg = [cfg configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[[NSColor whiteColor]]]];
            sym = [sym imageWithSymbolConfiguration:cfg];
            NSSize isz = sym.size;
            CGFloat sc = MIN(1.0, MIN(14.0 / MAX(1.0, isz.width), 14.0 / MAX(1.0, isz.height)));
            CGFloat dw = isz.width * sc, dh = isz.height * sc;
            [sym drawInRect:NSMakeRect(sq.origin.x + (22.0 - dw) * 0.5, sq.origin.y + (22.0 - dh) * 0.5, dw, dh)];
        }
        x += 22.0 + 10.0;
    } else if (self.symbolName.length) {
        NSImage *sym = [NSImage imageWithSystemSymbolName:self.symbolName accessibilityDescription:self.title];
        if (sym) {
            NSImageSymbolConfiguration *cfg = [NSImageSymbolConfiguration configurationWithPointSize:self.fontSize weight:NSFontWeightMedium];
            cfg = [cfg configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[fg]]];
            sym = [sym imageWithSymbolConfiguration:cfg];
            NSSize isz = sym.size;
            CGFloat sc = MIN(1.0, MIN(16.0 / MAX(1.0, isz.width), 16.0 / MAX(1.0, isz.height)));
            CGFloat dw = isz.width * sc, dh = isz.height * sc;
            [sym drawInRect:NSMakeRect(x + (iconW - dw) * 0.5, floor((b.size.height - dh) * 0.5), dw, dh)];
        }
        x += iconW + gap;
    }

    if (self.title.length) {
        [self.title drawAtPoint:NSMakePoint(x, floor((b.size.height - textSz.height) * 0.5)) withAttributes:attrs];
    }

    if (self.shortcutHint.length) {
        NSColor *hintColor = self.mutedColor ?: [fg colorWithAlphaComponent:0.75];
        NSDictionary *hAttrs = @{
            NSFontAttributeName: [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName: hintColor,
        };
        NSSize hSz = [self.shortcutHint sizeWithAttributes:hAttrs];
        [self.shortcutHint drawAtPoint:NSMakePoint(b.size.width - hSz.width - 14.0, floor((b.size.height - hSz.height) * 0.5))
                        withAttributes:hAttrs];
    }
}
@end

@implementation FBToggleSwitch
- (BOOL)isFlipped { return YES; }
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds)) {
        self.on = !self.on;
        [self setNeedsDisplay:YES];
        if (self.onToggle) self.onToggle(self.on);
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect track = NSMakeRect(1, floor((self.bounds.size.height - 20.0) * 0.5), 36.0, 20.0);
    NSBezierPath *tp = [NSBezierPath bezierPathWithRoundedRect:track xRadius:10.0 yRadius:10.0];
    [(self.on ? (self.onColor ?: [NSColor systemPinkColor]) : (self.offColor ?: [NSColor colorWithWhite:0.45 alpha:0.6])) setFill];
    [tp fill];
    CGFloat kx = self.on ? (track.origin.x + track.size.width - 18.0) : (track.origin.x + 2.0);
    NSRect knob = NSMakeRect(kx, track.origin.y + 2.0, 16.0, 16.0);
    NSBezierPath *kp = [NSBezierPath bezierPathWithOvalInRect:knob];
    [[NSColor whiteColor] setFill];
    [kp fill];
}
@end

@implementation FBCardBox
- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) { _cornerRadius = 10.0; }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    NSRect r = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:self.cornerRadius yRadius:self.cornerRadius];
    if (self.fillColor) { [self.fillColor setFill]; [p fill]; }
    if (self.borderColor) { [self.borderColor setStroke]; p.lineWidth = 1.0; [p stroke]; }
}
@end

@implementation FBAppearanceMiniCard
- (BOOL)isFlipped { return YES; }
- (void)mouseUp:(NSEvent *)event {
    if (NSPointInRect([self convertPoint:event.locationInWindow fromView:nil], self.bounds) && self.onClick) {
        self.onClick();
    }
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect b = self.bounds;
    NSRect outer = NSInsetRect(b, 1.0, 1.0);
    NSBezierPath *op = [NSBezierPath bezierPathWithRoundedRect:outer xRadius:10.0 yRadius:10.0];
    [FBThemeColor(self.themeDict, @"code") setFill];
    [op fill];
    [(self.selected ? FBThemeColor(self.themeDict, @"accent") : FBThemeColor(self.themeDict, @"line")) setStroke];
    op.lineWidth = self.selected ? 1.8 : 1.0;
    [op stroke];

    // Mini window preview area
    NSRect win = NSMakeRect(8, 8, b.size.width - 16, b.size.height - 34);
    NSBezierPath *wp = [NSBezierPath bezierPathWithRoundedRect:win xRadius:6.0 yRadius:6.0];
    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    [ctx saveGraphicsState];
    [wp addClip];

    BOOL leftLight = (self.modeKind == 0 || self.modeKind == 1);
    BOOL rightLight = (self.modeKind == 1);
    NSColor *lightBg = [NSColor colorWithSRGBRed:0.99 green:0.99 blue:1.0 alpha:1.0];
    NSColor *darkBg  = [NSColor colorWithSRGBRed:0.12 green:0.12 blue:0.15 alpha:1.0];
    CGFloat mid = win.origin.x + floor(win.size.width * 0.5);

    [(leftLight ? lightBg : darkBg) setFill];
    NSRectFill(NSMakeRect(win.origin.x, win.origin.y, mid - win.origin.x, win.size.height));
    [(rightLight ? lightBg : darkBg) setFill];
    NSRectFill(NSMakeRect(mid, win.origin.y, NSMaxX(win) - mid, win.size.height));

    // Traffic dots
    NSArray *dots = @[[NSColor colorWithSRGBRed:1.0 green:0.37 blue:0.34 alpha:1.0],
                      [NSColor colorWithSRGBRed:1.0 green:0.74 blue:0.18 alpha:1.0],
                      [NSColor colorWithSRGBRed:0.15 green:0.79 blue:0.25 alpha:1.0]];
    for (NSUInteger i = 0; i < 3; i++) {
        [dots[i] setFill];
        [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(win.origin.x + 6 + i * 7, win.origin.y + 5, 4.5, 4.5)] fill];
    }

    // Syntax lines left & right
    NSColor *cRed   = [NSColor colorWithSRGBRed:0.12 green:0.72 blue:0.44 alpha:1.0];
    NSColor *cBlue  = [NSColor colorWithSRGBRed:0.26 green:0.55 blue:0.90 alpha:1.0];
    NSColor *cGreen = [NSColor colorWithSRGBRed:0.20 green:0.68 blue:0.55 alpha:1.0];
    NSColor *cMutedL = [NSColor colorWithWhite:0.55 alpha:0.6];
    NSColor *cMutedD = [NSColor colorWithWhite:0.70 alpha:0.45];

    CGFloat lx = win.origin.x + 8, rx = mid + 8;
    CGFloat barW = (mid - win.origin.x) - 18;
    [cRed setFill];   [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(lx, win.origin.y + 18, barW * 0.72, 3.5) xRadius:1.7 yRadius:1.7] fill];
    [cGreen setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(lx, win.origin.y + 26, barW * 0.55, 3.0) xRadius:1.5 yRadius:1.5] fill];
    [cBlue setFill];  [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(lx, win.origin.y + 34, barW * 0.85, 3.0) xRadius:1.5 yRadius:1.5] fill];
    [(leftLight ? cMutedL : cMutedD) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(lx, win.origin.y + 42, barW * 0.60, 3.0) xRadius:1.5 yRadius:1.5] fill];

    [cRed setFill]; [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(rx, win.origin.y + 18, barW * 0.65, 4.0) xRadius:2.0 yRadius:2.0] fill];
    [(rightLight ? cMutedL : cMutedD) setFill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(rx, win.origin.y + 27, barW * 0.88, 3.0) xRadius:1.5 yRadius:1.5] fill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(rx, win.origin.y + 35, barW * 0.75, 3.0) xRadius:1.5 yRadius:1.5] fill];
    [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(rx, win.origin.y + 43, barW * 0.50, 3.0) xRadius:1.5 yRadius:1.5] fill];
    [ctx restoreGraphicsState];

    [FBThemeColor(self.themeDict, @"line") setStroke];
    wp.lineWidth = 1.0;
    [wp stroke];

    NSDictionary *la = @{
        NSFontAttributeName: [NSFont systemFontOfSize:12.0 weight:(self.selected ? NSFontWeightSemibold : NSFontWeightMedium)],
        NSForegroundColorAttributeName: self.selected ? FBThemeColor(self.themeDict, @"ink") : FBThemeColor(self.themeDict, @"muted"),
    };
    NSSize ls = [self.modeTitle sizeWithAttributes:la];
    [self.modeTitle drawAtPoint:NSMakePoint(floor((b.size.width - ls.width) * 0.5), b.size.height - 21.0) withAttributes:la];
}
@end

@implementation FBThemeSamplePreview
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)dirtyRect {
    NSDictionary *p = self.palette;
    if (!p) return;
    NSRect b = NSInsetRect(self.bounds, 0.5, 0.5);
    NSBezierPath *outer = [NSBezierPath bezierPathWithRoundedRect:b xRadius:10.0 yRadius:10.0];
    [FBThemeColor(p, @"editor") setFill];
    [outer fill];

    NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
    [ctx saveGraphicsState];
    [outer addClip];

    // Header bar
    CGFloat barH = 32.0;
    [FBThemeColor(p, @"bar") setFill];
    NSRectFill(NSMakeRect(b.origin.x, b.origin.y, b.size.width, barH));
    [FBThemeColor(p, @"line") setFill];
    NSRectFill(NSMakeRect(b.origin.x, b.origin.y + barH, b.size.width, 1.0));

    [@"Field Notes.md" drawAtPoint:NSMakePoint(14, 8) withAttributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:12.0 weight:NSFontWeightMedium],
        NSForegroundColorAttributeName: FBThemeColor(p, @"muted"),
    }];

    // Accent Edit pill on right of sample bar
    NSRect editPill = NSMakeRect(b.size.width - 54, 5, 44, 22);
    NSBezierPath *ep = [NSBezierPath bezierPathWithRoundedRect:editPill xRadius:6.0 yRadius:6.0];
    [FBThemeColor(p, @"button") setFill];
    [ep fill];
    [@"Edit" drawAtPoint:NSMakePoint(editPill.origin.x + 11, editPill.origin.y + 3) withAttributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:11.5 weight:NSFontWeightSemibold],
        NSForegroundColorAttributeName: FBThemeColor(p, @"buttonText"),
    }];

    // Right preview half
    CGFloat mid = floor(b.size.width * 0.52);
    [FBThemeColor(p, @"paper") setFill];
    NSRectFill(NSMakeRect(mid, barH + 1, b.size.width - mid, b.size.height - barH - 1));
    [FBThemeColor(p, @"line") setFill];
    NSRectFill(NSMakeRect(mid, barH + 1, 1.0, b.size.height - barH - 1));

    // Left source sample
    NSRect selLine = NSMakeRect(b.origin.x, barH + 6, mid - b.origin.x, 22);
    [[FBThemeColor(p, @"selected") colorWithAlphaComponent:0.75] setFill];
    NSRectFill(selLine);

    NSFont *mono = [NSFont monospacedSystemFontOfSize:12.0 weight:NSFontWeightRegular];
    [@"# Morning light" drawAtPoint:NSMakePoint(14, barH + 9) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"accent"),
    }];
    [@"const" drawAtPoint:NSMakePoint(14, barH + 34) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"violet"),
    }];
    [@" sky = " drawAtPoint:NSMakePoint(52, barH + 34) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"ink"),
    }];
    [@"'rose'" drawAtPoint:NSMakePoint(104, barH + 34) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"green"),
    }];
    [@"paint" drawAtPoint:NSMakePoint(14, barH + 54) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"blue"),
    }];
    [@"(sky, " drawAtPoint:NSMakePoint(52, barH + 54) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"ink"),
    }];
    [@"42" drawAtPoint:NSMakePoint(96, barH + 54) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"gold"),
    }];
    [@")" drawAtPoint:NSMakePoint(112, barH + 54) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"ink"),
    }];

    // Right preview sample
    [@"Morning light" drawAtPoint:NSMakePoint(mid + 14, barH + 10) withAttributes:@{
        NSFontAttributeName: [NSFont systemFontOfSize:17.0 weight:NSFontWeightBold],
        NSForegroundColorAttributeName: FBThemeColor(p, @"ink"),
    }];
    NSRect codeBox = NSMakeRect(mid + 14, barH + 40, b.size.width - mid - 28, 30);
    NSBezierPath *cp = [NSBezierPath bezierPathWithRoundedRect:codeBox xRadius:6.0 yRadius:6.0];
    [FBThemeColor(p, @"code") setFill];
    [cp fill];
    [FBThemeColor(p, @"line") setStroke];
    [cp stroke];
    [@"paint(sky, 42)" drawAtPoint:NSMakePoint(codeBox.origin.x + 10, codeBox.origin.y + 7) withAttributes:@{
        NSFontAttributeName: mono, NSForegroundColorAttributeName: FBThemeColor(p, @"ink"),
    }];

    [ctx restoreGraphicsState];
    [FBThemeColor(p, @"line") setStroke];
    outer.lineWidth = 1.0;
    [outer stroke];
}
@end

@implementation FBDotGripView {
    NSPoint _dragOrigin;
    BOOL _dragged;
    BOOL _hovered;
    NSTrackingArea *_tracking;
}
- (BOOL)isFlipped { return YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_tracking) [self removeTrackingArea:_tracking];
    _tracking = [[NSTrackingArea alloc] initWithRect:self.bounds
                                             options:(NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect)
                                               owner:self userInfo:nil];
    [self addTrackingArea:_tracking];
}
- (void)mouseEntered:(NSEvent *)event {
    _hovered = YES;
    [(self.verticalSplit ? [NSCursor resizeLeftRightCursor] : [NSCursor resizeUpDownCursor]) set];
    [self setNeedsDisplay:YES];
}
- (void)mouseExited:(NSEvent *)event {
    _hovered = NO;
    [[NSCursor arrowCursor] set];
    [self setNeedsDisplay:YES];
}
- (void)mouseDown:(NSEvent *)event {
    _dragOrigin = event.locationInWindow;
    _dragged = NO;
}
- (void)mouseDragged:(NSEvent *)event {
    NSPoint cur = event.locationInWindow;
    CGFloat dx = cur.x - _dragOrigin.x;
    CGFloat dy = cur.y - _dragOrigin.y;
    if (fabs(dx) > 2.0 || fabs(dy) > 2.0) _dragged = YES;
    _dragOrigin = cur;
    if (_dragged && self.onDragDelta) self.onDragDelta(dx, dy);
}
- (void)mouseUp:(NSEvent *)event {
    if (!_dragged && self.onClickMenu) self.onClickMenu(self);
}
- (void)drawRect:(NSRect)dirtyRect {
    NSRect r = NSInsetRect(self.bounds, 1.0, 1.0);
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:7.0 yRadius:7.0];
    [FBThemeColor(self.themeDict, _hovered ? @"hover" : @"bar") setFill];
    [p fill];
    [FBThemeColor(self.themeDict, @"line") setStroke];
    p.lineWidth = 1.0;
    [p stroke];
    [FBThemeColor(self.themeDict, @"muted") setFill];
    for (int row = 0; row < 3; row++) {
        for (int col = 0; col < 2; col++) {
            CGFloat cx = floor(self.bounds.size.width * 0.5) - 2.5 + col * 4.0;
            CGFloat cy = floor(self.bounds.size.height * 0.5) - 5.5 + row * 4.5;
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(cx, cy, 2.2, 2.2)] fill];
        }
    }
}
@end
