// Native TextKit views, custom card/gutter/keycap/checkbox drawing, NSTextTable, SVG figures & paste.
#import "host_shared.h"

static NSAttributedStringKey const FBActionKindKey   = @"FBActionKind";
static NSAttributedStringKey const FBActionArgKey    = @"FBActionArg";
static NSAttributedStringKey const FBActionAltKey    = @"FBActionAlt";
static NSAttributedStringKey const FBActionImageKey  = @"FBActionImage";

static NSImage *FBKeycapImage(NSString *label, NSDictionary *theme, CGFloat zoom) {
    NSFont *font = [NSFont systemFontOfSize:12.5 * zoom weight:NSFontWeightMedium];
    NSDictionary *attrs = @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: FBThemeColor(theme, @"ink"),
        NSKernAttributeName: @(0.8),
    };
    NSSize textSize = [label sizeWithAttributes:attrs];
    NSSize size = NSMakeSize(ceil(textSize.width) + 12.0 * zoom, 22.0 * zoom);
    return [NSImage imageWithSize:size flipped:YES drawingHandler:^BOOL(NSRect dstRect) {
        NSRect r = NSInsetRect(dstRect, 0.75, 0.75);
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:r xRadius:5.0 * zoom yRadius:5.0 * zoom];
        [FBThemeColor(theme, @"hover") setFill];
        [p fill];
        [[FBThemeColor(theme, @"muted") colorWithAlphaComponent:0.46] setStroke];
        p.lineWidth = 1.0;
        [p stroke];
        [label drawAtPoint:NSMakePoint((dstRect.size.width - textSize.width) * 0.5,
                                       (dstRect.size.height - textSize.height) * 0.5)
            withAttributes:attrs];
        return YES;
    }];
}

static NSImage *FBTaskCheckboxImage(BOOL checked, NSDictionary *theme, CGFloat zoom) {
    NSSize size = NSMakeSize(24.0 * zoom, 17.0 * zoom);
    return [NSImage imageWithSize:size flipped:YES drawingHandler:^BOOL(NSRect dstRect) {
        NSRect box = NSMakeRect(1.0, 1.0, 15.0 * zoom, 15.0 * zoom);
        NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:box xRadius:4.2 * zoom yRadius:4.2 * zoom];
        if (checked) {
            [FBThemeColor(theme, @"accent") setFill];
            [p fill];
            NSBezierPath *check = [NSBezierPath bezierPath];
            [check moveToPoint:NSMakePoint(box.origin.x + 3.4 * zoom, box.origin.y + 7.8 * zoom)];
            [check lineToPoint:NSMakePoint(box.origin.x + 6.4 * zoom, box.origin.y + 10.8 * zoom)];
            [check lineToPoint:NSMakePoint(box.origin.x + 11.6 * zoom, box.origin.y + 4.4 * zoom)];
            [FBThemeColor(theme, @"buttonText") setStroke];
            check.lineWidth = 1.9 * zoom;
            check.lineCapStyle = NSLineCapStyleRound;
            check.lineJoinStyle = NSLineJoinStyleRound;
            [check stroke];
        } else {
            [[FBThemeColor(theme, @"muted") colorWithAlphaComponent:0.6] setStroke];
            p.lineWidth = 1.4 * zoom;
            [p stroke];
        }
        return YES;
    }];
}

static NSImage *FBSvgImage(NSString *svgStr, CGFloat maxWidth, CGFloat maxHeight) {
    if (!svgStr.length) return nil;
    NSData *data = [svgStr dataUsingEncoding:NSUTF8StringEncoding];
    NSImage *img = [[NSImage alloc] initWithData:data];
    if (!img || img.size.width <= 0 || img.size.height <= 0) return nil;
    CGFloat w = img.size.width;
    CGFloat h = img.size.height;
    CGFloat scale = 1.0;
    if (maxWidth > 20 && w > maxWidth) scale = MIN(scale, maxWidth / w);
    if (maxHeight > 20 && h > maxHeight) scale = MIN(scale, maxHeight / h);
    img.size = NSMakeSize(floor(w * scale), floor(h * scale));
    return img;
}

@implementation FBNativeText {
    NSMutableArray<NSDictionary *> *_hitRects;
    NSString *_copiedCardKey;
}

- (instancetype)initWithFrame:(NSRect)frameRect {
    self = [super initWithFrame:frameRect];
    if (self) {
        // Opt into TextKit 1 immediately at construction time so accessing self.layoutManager
        // during drawViewBackgroundInRect: never triggers a mid-draw TextKit 2 -> TextKit 1
        // fallback (which otherwise suppresses glyphs on short documents!).
        (void)self.layoutManager;
        _zoomFactor = 1.0;
        _showLineNumbers = YES;
        _highlightCurrentLine = YES;
        _hitRects = [NSMutableArray array];
        [self registerForDraggedTypes:@[NSPasteboardTypeFileURL, NSPasteboardTypeString]];
    }
    return self;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender {
    if ([[sender draggingPasteboard].types containsObject:NSPasteboardTypeFileURL]) {
        NSArray<NSURL *> *urls = [[sender draggingPasteboard] readObjectsForClasses:@[[NSURL class]]
                                                                            options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
        if (urls.count > 0) {
            BOOL allMd = YES;
            for (NSURL *u in urls) {
                if (!u.isFileURL || fb_silk_is_markdown_path(u.path.UTF8String) == 0) { allMd = NO; break; }
            }
            if (allMd) return NSDragOperationCopy;
        }
    }
    return [super draggingEntered:sender];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    if ([[sender draggingPasteboard].types containsObject:NSPasteboardTypeFileURL]) {
        NSArray<NSURL *> *urls = [[sender draggingPasteboard] readObjectsForClasses:@[[NSURL class]]
                                                                            options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
        NSMutableArray<NSString *> *mdPaths = [NSMutableArray array];
        for (NSURL *u in urls) {
            if (u.isFileURL && fb_silk_is_markdown_path(u.path.UTF8String) != 0) [mdPaths addObject:u.path];
        }
        if (mdPaths.count == urls.count && mdPaths.count > 0) {
            if (self.onFileDrop) self.onFileDrop(mdPaths);
            return YES;
        }
    }
    return [super performDragOperation:sender];
}

- (void)keyDown:(NSEvent *)event {
    NSEventModifierFlags mods = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    if ((event.keyCode == 36 || event.keyCode == 76) && mods == NSEventModifierFlagOption) {
        if (self.onTableCellReturn && fb_silk_is_table_cell(self.string.UTF8String, self.selectedRange.location) != 0) {
            self.onTableCellReturn(self);
            return;
        }
    }
    [super keyDown:event];
    if (self.isSourcePane && self.onSlashTrigger && !self.hasMarkedText) {
        NSString *ch = event.characters;
        if ([ch isEqualToString:@"/"]) {
            NSRange sel = self.selectedRange;
            NSRange lineR = [self.string lineRangeForRange:sel];
            NSString *prefix = [[self.string substringWithRange:NSMakeRange(lineR.location, sel.location - lineR.location)]
                                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([prefix isEqualToString:@"/"]) {
                self.onSlashTrigger(self, @"");
            }
        }
    }
}

- (void)insertNewline:(id)sender {
    if (self.isSourcePane && self.onSmartReturn && !self.hasMarkedText) {
        self.onSmartReturn(self);
        return;
    }
    [super insertNewline:sender];
}

- (void)paste:(id)sender {
    if (self.onRichPaste && self.isEditable) {
        self.onRichPaste(self);
        return;
    }
    [super paste:sender];
}

- (void)pasteAsPlainText:(id)sender {
    [super paste:sender];
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint pt = [self convertPoint:event.locationInWindow fromView:nil];
    if (!self.isSourcePane) {
        for (NSDictionary *hr in _hitRects) {
            NSRect r = [hr[@"rect"] rectValue];
            if (NSPointInRect(pt, r)) {
                NSString *kind = hr[@"kind"];
                if ([kind isEqualToString:@"copy"] && self.onCardCopy) {
                    NSString *code = hr[@"code"] ?: @"";
                    self.onCardCopy(code);
                    _copiedCardKey = hr[@"key"];
                    [self setNeedsDisplay:YES];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        self->_copiedCardKey = nil;
                        [self setNeedsDisplay:YES];
                    });
                    return;
                } else if ([kind isEqualToString:@"lang"] && self.onCardLangPick) {
                    self.onCardLangPick([hr[@"fence"] unsignedIntegerValue], r);
                    return;
                } else if ([kind isEqualToString:@"edit"] && self.onCardEditToggle) {
                    self.onCardEditToggle([hr[@"fence"] unsignedIntegerValue]);
                    return;
                }
            }
        }
        NSLayoutManager *lm = self.layoutManager;
        NSTextContainer *tc = self.textContainer;
        if (lm && tc && self.textStorage.length > 0) {
            NSPoint textPt = NSMakePoint(pt.x - self.textContainerOrigin.x, pt.y - self.textContainerOrigin.y);
            NSUInteger glyphIdx = [lm glyphIndexForPoint:textPt inTextContainer:tc];
            NSUInteger charIdx = [lm characterIndexForGlyphAtIndex:glyphIdx];
            if (charIdx < self.textStorage.length) {
                NSDictionary *attrs = [self.textStorage attributesAtIndex:charIdx effectiveRange:NULL];
                NSString *ak = attrs[FBActionKindKey];
                if ([ak isEqualToString:@"task"] && self.onTaskToggle) {
                    self.onTaskToggle([attrs[FBActionArgKey] unsignedIntegerValue]);
                    return;
                }
                if ([ak isEqualToString:@"editProperties"] && self.onEditPropertiesToggle) {
                    self.onEditPropertiesToggle();
                    return;
                }
                if ([ak isEqualToString:@"image"] && self.onImageClick) {
                    self.onImageClick(attrs[FBActionArgKey] ?: @"", attrs[FBActionAltKey] ?: @"", attrs[FBActionImageKey]);
                    return;
                }
            }
        }
    }
    [super mouseDown:event];
}

- (void)drawViewBackgroundInRect:(NSRect)rect {
    [super drawViewBackgroundInRect:rect];
    NSDictionary *theme = self.themeDict;
    if (!theme) return;
    CGFloat z = MAX(0.7, self.zoomFactor);

    if (self.isSourcePane) {
        NSLayoutManager *lm = self.layoutManager;
        NSTextContainer *tc = self.textContainer;
        NSString *str = self.string;
        if (!lm || !tc) return;

        // Current line highlight across full viewport width
        if (self.highlightCurrentLine) {
            NSRange sel = self.selectedRange;
            NSUInteger pos = MIN(sel.location, str.length);
            NSRect lineRect = NSZeroRect;
            if (str.length == 0 || (pos == str.length && [str characterAtIndex:str.length - 1] == '\n')) {
                lineRect = lm.extraLineFragmentRect;
            } else {
                NSRange gr = [lm glyphRangeForCharacterRange:NSMakeRange(pos, 0) actualCharacterRange:NULL];
                lineRect = (gr.location < lm.numberOfGlyphs)
                    ? [lm lineFragmentRectForGlyphAtIndex:gr.location effectiveRange:NULL]
                    : lm.extraLineFragmentRect;
            }
            if (lineRect.size.height > 0) {
                NSRect hl = NSMakeRect(0, lineRect.origin.y + self.textContainerOrigin.y, self.bounds.size.width, lineRect.size.height);
                [[FBThemeColor(theme, @"accent") colorWithAlphaComponent:0.06] setFill];
                NSRectFillUsingOperation(hl, NSCompositingOperationSourceOver);
            }
        }

        // Line numbers gutter
        if (self.showLineNumbers) {
            NSFont *numFont = [NSFont monospacedSystemFontOfSize:12.0 * z weight:NSFontWeightRegular];
            NSColor *mutedColor = [FBThemeColor(theme, @"muted") colorWithAlphaComponent:0.65];
            NSColor *accentColor = FBThemeColor(theme, @"accent");
            CGFloat gutterRight = self.textContainerInset.width - 14.0 * z;
            NSUInteger selLoc = self.selectedRange.location;

            if (str.length == 0) {
                NSRect extra = lm.extraLineFragmentRect;
                NSDictionary *attrs = @{NSFontAttributeName: numFont, NSForegroundColorAttributeName: accentColor};
                NSSize ns = [@"1" sizeWithAttributes:attrs];
                CGFloat drawY = extra.origin.y + self.textContainerOrigin.y + (extra.size.height - ns.height) * 0.5;
                [@"1" drawAtPoint:NSMakePoint(MAX(6.0, gutterRight - ns.width), drawY) withAttributes:attrs];
                return;
            }

            NSRect vis = NSIntersectionRect(rect, self.visibleRect);
            NSRange visGlyphs = [lm glyphRangeForBoundingRect:NSMakeRect(0, vis.origin.y - self.textContainerOrigin.y, self.bounds.size.width, vis.size.height)
                                               inTextContainer:tc];
            NSRange visChars = [lm characterRangeForGlyphRange:visGlyphs actualGlyphRange:NULL];
            NSUInteger lineNum = 1;
            for (NSUInteger i = 0; i < visChars.location && i < str.length; i++) {
                if ([str characterAtIndex:i] == '\n') lineNum++;
            }

            NSUInteger idx = visChars.location;
            while (idx <= NSMaxRange(visChars) && idx < str.length) {
                NSRange lineRange = [str lineRangeForRange:NSMakeRange(idx, 0)];
                NSUInteger gIdx = [lm glyphIndexForCharacterAtIndex:lineRange.location];
                NSRect frag = (gIdx < lm.numberOfGlyphs)
                    ? [lm lineFragmentRectForGlyphAtIndex:gIdx effectiveRange:NULL]
                    : lm.extraLineFragmentRect;
                BOOL isCur = (selLoc >= lineRange.location && selLoc < NSMaxRange(lineRange)) ||
                             (selLoc == str.length && NSMaxRange(lineRange) == str.length && [str characterAtIndex:str.length - 1] != '\n');
                NSString *numStr = [NSString stringWithFormat:@"%lu", (unsigned long)lineNum];
                NSDictionary *attrs = @{NSFontAttributeName: numFont, NSForegroundColorAttributeName: isCur ? accentColor : mutedColor};
                NSSize ns = [numStr sizeWithAttributes:attrs];
                CGFloat drawY = frag.origin.y + self.textContainerOrigin.y + (frag.size.height - ns.height) * 0.5;
                [numStr drawAtPoint:NSMakePoint(MAX(6.0, gutterRight - ns.width), drawY) withAttributes:attrs];
                lineNum++;
                if (NSMaxRange(lineRange) <= idx) break;
                idx = NSMaxRange(lineRange);
            }
            if (str.length > 0 && [str characterAtIndex:str.length - 1] == '\n') {
                NSRect extra = lm.extraLineFragmentRect;
                if (extra.size.height > 0) {
                    BOOL isCur = (selLoc == str.length);
                    NSString *numStr = [NSString stringWithFormat:@"%lu", (unsigned long)lineNum];
                    NSDictionary *attrs = @{NSFontAttributeName: numFont, NSForegroundColorAttributeName: isCur ? accentColor : mutedColor};
                    NSSize ns = [numStr sizeWithAttributes:attrs];
                    CGFloat drawY = extra.origin.y + self.textContainerOrigin.y + (extra.size.height - ns.height) * 0.5;
                    [numStr drawAtPoint:NSMakePoint(MAX(6.0, gutterRight - ns.width), drawY) withAttributes:attrs];
                }
            }
        }
        return;
    }

    // Preview / Visual pane: draw Callout cards, Blockquote bars, and Code/Diagram cards cleanly without ever overlapping prose!
    [_hitRects removeAllObjects];
    NSLayoutManager *lm = self.layoutManager;
    NSTextContainer *tc = self.textContainer;
    if (!lm || !tc || self.cards.count == 0) return;

    BOOL isDark = [theme[@"dark"] boolValue];
    NSColor *codeBg = FBThemeColor(theme, @"code");
    NSColor *lineCol = FBThemeColor(theme, @"line");
    NSColor *inkCol = FBThemeColor(theme, @"ink");
    NSColor *mutedCol = FBThemeColor(theme, @"muted");
    NSColor *hoverCol = FBThemeColor(theme, @"hover");
    NSColor *accentCol = FBThemeColor(theme, @"accent");

    for (NSUInteger ci = 0; ci < self.cards.count; ci++) {
        NSDictionary *card = self.cards[ci];
        NSUInteger charStart = [card[@"charStart"] unsignedIntegerValue];
        NSUInteger charLen = [card[@"charLen"] unsignedIntegerValue];
        if (charStart >= self.textStorage.length || charLen == 0) continue;
        NSRange charRange = NSMakeRange(charStart, MIN(charLen, self.textStorage.length - charStart));
        NSRange glyphRange = [lm glyphRangeForCharacterRange:charRange actualCharacterRange:NULL];
        if (glyphRange.length == 0) continue;

        NSRect firstLine = [lm lineFragmentRectForGlyphAtIndex:glyphRange.location effectiveRange:NULL];
        NSRect lastLine = [lm lineFragmentRectForGlyphAtIndex:NSMaxRange(glyphRange) - 1 effectiveRange:NULL];
        CGFloat topY = firstLine.origin.y + self.textContainerOrigin.y;
        CGFloat botY = NSMaxY(lastLine) + self.textContainerOrigin.y;
        CGFloat leftX = self.textContainerInset.width;
        CGFloat cardW = MAX(140.0, self.bounds.size.width - leftX * 2.0);
        NSRect cardRect = NSMakeRect(leftX, topY, cardW, MAX(38.0, botY - topY));
        if (!NSIntersectsRect(cardRect, rect)) continue;

        BOOL isCode = [card[@"code"] boolValue];
        NSString *alert = card[@"alert"];
        NSString *toneKey = card[@"tone"];
        NSColor *toneColor = toneKey.length ? FBThemeColor(theme, toneKey) : mutedCol;

        if (isCode) {
            // Code/diagram card has a dedicated 36pt header spacer line AT charStart, so topY IS the exact top of the header!
            CGFloat headerH = 36.0 * z;
            NSRect fullCard = NSMakeRect(cardRect.origin.x, topY, cardRect.size.width, MAX(headerH + 34.0, (botY - topY) + 10.0 * z));
            NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:fullCard xRadius:12.0 * z yRadius:12.0 * z];
            [codeBg setFill];
            [bp fill];
            [lineCol setStroke];
            bp.lineWidth = 1.0;
            [bp stroke];

            // Header bar tint + bottom hairline
            NSGraphicsContext *gctx = [NSGraphicsContext currentContext];
            [gctx saveGraphicsState];
            [bp addClip];
            [[inkCol colorWithAlphaComponent:0.032] setFill];
            NSRectFillUsingOperation(NSMakeRect(fullCard.origin.x, fullCard.origin.y, fullCard.size.width, headerH), NSCompositingOperationSourceOver);
            [gctx restoreGraphicsState];

            [lineCol setFill];
            NSRectFill(NSMakeRect(fullCard.origin.x, fullCard.origin.y + headerH, fullCard.size.width, 1.0));

            // Language pill badge on left (icon dot + capitalized name + chevrons)
            NSString *rawLang = [card[@"lang"] length] ? card[@"lang"] : @"text";
            NSString *dispLang = [rawLang isEqualToString:@"text"] ? @"Plain Text" : rawLang.capitalizedString;
            NSFont *badgeFont = [NSFont systemFontOfSize:12.0 * z weight:NSFontWeightMedium];
            NSDictionary *badgeAttrs = @{NSFontAttributeName: badgeFont, NSForegroundColorAttributeName: inkCol};
            NSSize ls = [dispLang sizeWithAttributes:badgeAttrs];
            CGFloat pillW = ls.width + 42.0 * z;
            NSRect langRect = NSMakeRect(fullCard.origin.x + 10.0 * z, fullCard.origin.y + (headerH - 24.0 * z) * 0.5, pillW, 24.0 * z);
            NSBezierPath *lp = [NSBezierPath bezierPathWithRoundedRect:langRect xRadius:7.0 * z yRadius:7.0 * z];
            [hoverCol setFill];
            [lp fill];
            [[mutedCol colorWithAlphaComponent:0.25] setStroke];
            lp.lineWidth = 1.0;
            [lp stroke];

            // Small accent symbol inside badge
            NSImage *langSym = [NSImage imageWithSystemSymbolName:([card[@"diagram"] boolValue] ? @"point.3.connected.trianglepath.dotted" : @"chevron.left.forwardslash.chevron.right")
                                         accessibilityDescription:dispLang];
            if (langSym) {
                NSImageSymbolConfiguration *sc = [NSImageSymbolConfiguration configurationWithPointSize:10.5 * z weight:NSFontWeightSemibold];
                sc = [sc configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[accentCol]]];
                langSym = [langSym imageWithSymbolConfiguration:sc];
                [langSym drawInRect:NSMakeRect(langRect.origin.x + 8.0 * z, langRect.origin.y + 6.0 * z, 12.0 * z, 12.0 * z)];
            }
            [dispLang drawAtPoint:NSMakePoint(langRect.origin.x + 24.0 * z, langRect.origin.y + (langRect.size.height - ls.height) * 0.5)
                   withAttributes:badgeAttrs];
            NSImage *chev = [NSImage imageWithSystemSymbolName:@"chevron.up.chevron.down" accessibilityDescription:@"Select"];
            if (chev) {
                NSImageSymbolConfiguration *sc = [NSImageSymbolConfiguration configurationWithPointSize:8.5 * z weight:NSFontWeightMedium];
                sc = [sc configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[mutedCol]]];
                chev = [chev imageWithSymbolConfiguration:sc];
                [chev drawInRect:NSMakeRect(NSMaxX(langRect) - 14.0 * z, langRect.origin.y + 7.5 * z, 9.0 * z, 9.0 * z)];
            }
            [_hitRects addObject:@{@"rect": [NSValue valueWithRect:langRect], @"kind": @"lang", @"fence": card[@"fence"] ?: @0}];

            // Copy button with doc.on.doc icon on right
            NSString *cardKey = [NSString stringWithFormat:@"card-%lu", (unsigned long)ci];
            NSString *copyTitle = [_copiedCardKey isEqualToString:cardKey] ? @"Copied" : @"Copy";
            NSDictionary *actAttrs = @{NSFontAttributeName: badgeFont, NSForegroundColorAttributeName: mutedCol};
            NSSize cs = [copyTitle sizeWithAttributes:actAttrs];
            CGFloat copyW = cs.width + 26.0 * z;
            NSRect copyRect = NSMakeRect(NSMaxX(fullCard) - copyW - 10.0 * z, langRect.origin.y, copyW, 24.0 * z);
            NSImage *copyIcon = [NSImage imageWithSystemSymbolName:@"doc.on.doc" accessibilityDescription:@"Copy"];
            if (copyIcon) {
                NSImageSymbolConfiguration *sc = [NSImageSymbolConfiguration configurationWithPointSize:11.0 * z weight:NSFontWeightRegular];
                sc = [sc configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[mutedCol]]];
                copyIcon = [copyIcon imageWithSymbolConfiguration:sc];
                [copyIcon drawInRect:NSMakeRect(copyRect.origin.x + 4.0 * z, copyRect.origin.y + 6.0 * z, 12.0 * z, 12.0 * z)];
            }
            [copyTitle drawAtPoint:NSMakePoint(copyRect.origin.x + 20.0 * z, copyRect.origin.y + (copyRect.size.height - cs.height) * 0.5)
                    withAttributes:actAttrs];
            [_hitRects addObject:@{@"rect": [NSValue valueWithRect:copyRect], @"kind": @"copy", @"code": card[@"source"] ?: @"", @"key": cardKey}];
        } else if (alert.length > 0) {
            NSRect alertRect = NSMakeRect(cardRect.origin.x, topY - 4.0 * z, cardRect.size.width, (botY - topY) + 12.0 * z);
            NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:alertRect xRadius:10.0 * z yRadius:10.0 * z];
            [[toneColor colorWithAlphaComponent:(isDark ? 0.085 : 0.055)] setFill];
            [bp fill];
            [[toneColor colorWithAlphaComponent:0.22] setStroke];
            bp.lineWidth = 1.0;
            [bp stroke];
            NSString *sym = card[@"symbol"];
            if (sym.length > 0) {
                NSImage *icon = [NSImage imageWithSystemSymbolName:sym accessibilityDescription:alert];
                if (icon) {
                    NSImageSymbolConfiguration *sc = [NSImageSymbolConfiguration configurationWithPointSize:14.0 * z weight:NSFontWeightMedium];
                    sc = [sc configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[toneColor]]];
                    icon = [icon imageWithSymbolConfiguration:sc];
                    [icon drawInRect:NSMakeRect(alertRect.origin.x + 14.0 * z, alertRect.origin.y + 10.0 * z, 17.0 * z, 17.0 * z)];
                }
            }
        } else {
            NSRect bar = NSMakeRect(cardRect.origin.x + 2.0 * z, topY + 2.0 * z, 3.0 * z, MAX(14.0, (botY - topY) - 4.0 * z));
            NSBezierPath *bp = [NSBezierPath bezierPathWithRoundedRect:bar xRadius:1.5 * z yRadius:1.5 * z];
            [toneColor setFill];
            [bp fill];
        }
    }
}

@end

void FBHighlightSourceTextView(FBNativeText *sourceView, NSDictionary *themeDict, CGFloat zoom) {
    if (!sourceView || !themeDict) return;
    NSString *src = sourceView.string ?: @"";
    NSTextStorage *ts = sourceView.textStorage;
    NSFont *mono = [NSFont monospacedSystemFontOfSize:13.5 * zoom weight:NSFontWeightRegular];
    NSColor *ink = FBThemeColor(themeDict, @"ink");
    NSColor *muted = FBThemeColor(themeDict, @"muted");
    NSColor *accent = FBThemeColor(themeDict, @"accent");
    NSColor *blue = FBThemeColor(themeDict, @"blue");
    NSColor *violet = FBThemeColor(themeDict, @"violet");
    NSColor *green = FBThemeColor(themeDict, @"green");
    NSColor *gold = FBThemeColor(themeDict, @"gold");

    [ts beginEditing];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 5.0 * zoom;
    [ts setAttributes:@{
        NSFontAttributeName: mono,
        NSForegroundColorAttributeName: ink,
        NSParagraphStyleAttributeName: ps,
    } range:NSMakeRange(0, ts.length)];

    NSUInteger pos = 0;
    BOOL inFence = NO;
    NSString *fenceLang = @"";
    NSUInteger fenceBodyStart = 0;

    while (pos < src.length) {
        NSRange lr = [src lineRangeForRange:NSMakeRange(pos, 0)];
        NSString *line = [src substringWithRange:lr];
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([trimmed hasPrefix:@"```"] || [trimmed hasPrefix:@"~~~"]) {
            [ts addAttribute:NSForegroundColorAttributeName value:muted range:lr];
            if (!inFence) {
                inFence = YES;
                NSString *rest = [[trimmed substringFromIndex:3] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                fenceLang = rest.length ? [rest componentsSeparatedByString:@" "].firstObject : @"text";
                if (rest.length > 0) {
                    NSRange langRange = [line rangeOfString:fenceLang];
                    if (langRange.location != NSNotFound) {
                        [ts addAttribute:NSForegroundColorAttributeName value:violet range:NSMakeRange(lr.location + langRange.location, langRange.length)];
                    }
                }
                fenceBodyStart = NSMaxRange(lr);
            } else {
                // Highlight the closed code block using Silk's syntax highlighter!
                if (lr.location > fenceBodyStart && fenceLang.length > 0) {
                    NSString *blockCode = [src substringWithRange:NSMakeRange(fenceBodyStart, lr.location - fenceBodyStart)];
                    NSArray *triples = FBJsonFromSilk(fb_silk_highlight(fenceLang.UTF8String, blockCode.UTF8String));
                    if ([triples isKindOfClass:[NSArray class]]) {
                        for (NSArray *tr in triples) {
                            if (tr.count < 3) continue;
                            NSUInteger s = [tr[0] unsignedIntegerValue];
                            NSUInteger l = [tr[1] unsignedIntegerValue];
                            if (fenceBodyStart + s + l <= ts.length) {
                                [ts addAttribute:NSForegroundColorAttributeName value:FBThemeColor(themeDict, tr[2])
                                           range:NSMakeRange(fenceBodyStart + s, l)];
                            }
                        }
                    }
                }
                inFence = NO;
                fenceLang = @"";
            }
        } else if (!inFence) {
            BOOL isHeadingOrRule = NO;
            if ([trimmed hasPrefix:@"#"]) {
                [ts addAttribute:NSForegroundColorAttributeName value:accent range:lr];
                [ts addAttribute:NSFontAttributeName value:[NSFont monospacedSystemFontOfSize:13.5 * zoom weight:NSFontWeightMedium] range:lr];
                isHeadingOrRule = YES;
            } else if ([trimmed hasPrefix:@"---"] || [trimmed hasPrefix:@"***"]) {
                [ts addAttribute:NSForegroundColorAttributeName value:muted range:lr];
                isHeadingOrRule = YES;
            } else if ([trimmed hasPrefix:@"> [!"]) {
                [ts addAttribute:NSForegroundColorAttributeName value:green range:lr];
            } else if ([trimmed hasPrefix:@">"]) {
                [ts addAttribute:NSForegroundColorAttributeName value:muted range:NSMakeRange(lr.location, MIN(2UL, lr.length))];
            } else if ([trimmed hasPrefix:@"- [x]"] || [trimmed hasPrefix:@"- [ ]"]) {
                [ts addAttribute:NSForegroundColorAttributeName value:accent range:NSMakeRange(lr.location, MIN(6UL, lr.length))];
            }

            if (!isHeadingOrRule) {
                // Highlight ALL inline occurrences of ==mark==, **bold**, and `code` on any non-fence line
                NSUInteger scan = 0;
                while (scan < line.length) {
                    NSRange r1 = [line rangeOfString:@"==" options:0 range:NSMakeRange(scan, line.length - scan)];
                    if (r1.location == NSNotFound) break;
                    NSRange r2 = [line rangeOfString:@"==" options:0 range:NSMakeRange(NSMaxRange(r1), line.length - NSMaxRange(r1))];
                    if (r2.location == NSNotFound) break;
                    [ts addAttribute:NSBackgroundColorAttributeName value:[gold colorWithAlphaComponent:0.24]
                               range:NSMakeRange(lr.location + r1.location, NSMaxRange(r2) - r1.location)];
                    scan = NSMaxRange(r2);
                }
                scan = 0;
                while (scan < line.length) {
                    NSRange r1 = [line rangeOfString:@"**" options:0 range:NSMakeRange(scan, line.length - scan)];
                    if (r1.location == NSNotFound) break;
                    NSRange r2 = [line rangeOfString:@"**" options:0 range:NSMakeRange(NSMaxRange(r1), line.length - NSMaxRange(r1))];
                    if (r2.location == NSNotFound) break;
                    [ts addAttribute:NSForegroundColorAttributeName value:violet
                               range:NSMakeRange(lr.location + r1.location, NSMaxRange(r2) - r1.location)];
                    scan = NSMaxRange(r2);
                }
                scan = 0;
                while (scan < line.length) {
                    NSRange r1 = [line rangeOfString:@"`" options:0 range:NSMakeRange(scan, line.length - scan)];
                    if (r1.location == NSNotFound) break;
                    NSRange r2 = [line rangeOfString:@"`" options:0 range:NSMakeRange(NSMaxRange(r1), line.length - NSMaxRange(r1))];
                    if (r2.location == NSNotFound) break;
                    [ts addAttribute:NSForegroundColorAttributeName value:blue
                               range:NSMakeRange(lr.location + r1.location, NSMaxRange(r2) - r1.location)];
                    scan = NSMaxRange(r2);
                }
            }
        }
        pos = NSMaxRange(lr);
    }
    // Unclosed fence highlighting (while user is actively typing a code block!)
    if (inFence && src.length > fenceBodyStart && fenceLang.length > 0) {
        NSString *blockCode = [src substringFromIndex:fenceBodyStart];
        NSArray *triples = FBJsonFromSilk(fb_silk_highlight(fenceLang.UTF8String, blockCode.UTF8String));
        if ([triples isKindOfClass:[NSArray class]]) {
            for (NSArray *tr in triples) {
                if (tr.count < 3) continue;
                NSUInteger s = [tr[0] unsignedIntegerValue];
                NSUInteger l = [tr[1] unsignedIntegerValue];
                if (fenceBodyStart + s + l <= ts.length) {
                    [ts addAttribute:NSForegroundColorAttributeName value:FBThemeColor(themeDict, tr[2])
                               range:NSMakeRange(fenceBodyStart + s, l)];
                }
            }
        }
    }

    [ts endEditing];
    sourceView.typingAttributes = @{
        NSFontAttributeName: mono,
        NSForegroundColorAttributeName: ink,
        NSParagraphStyleAttributeName: ps,
    };
    [sourceView.layoutManager ensureLayoutForTextContainer:sourceView.textContainer];
    [sourceView setNeedsDisplay:YES];
}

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
) {
    if (!textView || !pageDict || !themeDict) return;
    NSArray<NSDictionary *> *runs = pageDict[@"runs"];
    NSArray<NSDictionary *> *rawCards = pageDict[@"cards"];
    NSMutableAttributedString *out = [[NSMutableAttributedString alloc] init];
    NSMutableArray<NSDictionary *> *renderedCards = [NSMutableArray array];

    NSMutableDictionary<NSNumber *, NSNumber *> *runStartChar = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSNumber *, NSNumber *> *runEndChar = [NSMutableDictionary dictionary];

    NSColor *ink = FBThemeColor(themeDict, @"ink");
    NSColor *muted = FBThemeColor(themeDict, @"muted");
    NSColor *accent = FBThemeColor(themeDict, @"accent");
    NSColor *lineCol = FBThemeColor(themeDict, @"line");
    NSColor *hoverCol = FBThemeColor(themeDict, @"hover");
    NSColor *codeCol = FBThemeColor(themeDict, @"code");
    NSColor *paperCol = FBThemeColor(themeDict, @"paper");
    NSColor *goldCol = FBThemeColor(themeDict, @"gold");
    NSString *themeJsonStr = [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:themeDict options:0 error:nil]
                                                   encoding:NSUTF8StringEncoding] ?: @"{}";

    CGFloat contentWidth = MAX(320.0, textView.bounds.size.width - textView.textContainerInset.width * 2.0 - 28.0);
    NSTextTable *activeTable = nil;
    NSInteger tableRow = -1, tableCol = 0, tableCols = 0;
    NSString *tableRowKind = @"";
    BOOL insideQuote = NO;

    for (NSUInteger i = 0; i < runs.count; i++) {
        NSDictionary *r = runs[i];
        runStartChar[@(i)] = @(out.length);
        if ([r[@"folded"] boolValue]) {
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        NSString *kind = r[@"kind"] ?: @"text";
        NSString *text = r[@"text"] ?: @"";
        NSString *arg = r[@"arg"] ?: @"";
        NSString *renderedSvg = r[@"rendered"];
        NSString *toneKey = r[@"tone"] ?: @"ink";
        NSString *fgHex = r[@"fg"];
        NSString *deco = r[@"deco"] ?: @"";
        CGFloat sizePt = ([r[@"size"] doubleValue] > 0 ? [r[@"size"] doubleValue] : 16.0) * zoom;
        BOOL bold = [r[@"bold"] boolValue];
        BOOL italic = [r[@"italic"] boolValue];
        BOOL strike = [r[@"strike"] boolValue];
        BOOL marked = [r[@"marked"] boolValue];

        if ([kind isEqualToString:@"quoteEnd"]) {
            insideQuote = NO;
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"hide"] || [kind isEqualToString:@"comment"] || [kind isEqualToString:@"detailsEnd"]) {
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        // Tables
        if ([kind isEqualToString:@"table"]) {
            activeTable = [[NSTextTable alloc] init];
            tableCols = MAX(1, (NSInteger)arg.length);
            activeTable.numberOfColumns = tableCols;
            activeTable.collapsesBorders = YES;
            [activeTable setContentWidth:100.0 type:NSTextBlockPercentageValueType];
            tableRow = -1;
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"row"]) {
            tableRow++; tableCol = 0; tableRowKind = text;
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"cell"] && activeTable) {
            NSTextTableBlock *blk = [[NSTextTableBlock alloc] initWithTable:activeTable
                                                                startingRow:tableRow rowSpan:1
                                                             startingColumn:tableCol columnSpan:1];
            [blk setWidth:8.0 * zoom type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockPadding];
            [blk setWidth:1.0 type:NSTextBlockAbsoluteValueType forLayer:NSTextBlockBorder];
            [blk setBorderColor:lineCol];
            blk.backgroundColor = [tableRowKind isEqualToString:@"header"] ? hoverCol : ([tableRowKind isEqualToString:@"even"] ? codeCol : paperCol);
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.textBlocks = @[blk];
            ps.lineSpacing = 2.0 * zoom;
            if ([arg isEqualToString:@"center"]) ps.alignment = NSTextAlignmentCenter;
            else if ([arg isEqualToString:@"right"]) ps.alignment = NSTextAlignmentRight;
            else ps.alignment = NSTextAlignmentLeft;
            NSFont *f = [NSFont systemFontOfSize:sizePt weight:(bold ? NSFontWeightSemibold : NSFontWeightRegular)];
            NSFont *fb = [NSFont systemFontOfSize:sizePt weight:NSFontWeightBold];
            NSFont *fm = [NSFont monospacedSystemFontOfSize:(sizePt - 1.5 * zoom) weight:NSFontWeightRegular];
            NSString *rawCell = [text stringByReplacingOccurrencesOfString:@"<br>" withString:@"\u2028"];
            NSMutableAttributedString *cellAttr = [[NSMutableAttributedString alloc] init];
            NSUInteger cp = 0;
            while (cp < rawCell.length) {
                if (cp + 4 < rawCell.length && [[rawCell substringWithRange:NSMakeRange(cp, 2)] isEqualToString:@"**"]) {
                    NSRange closeR = [rawCell rangeOfString:@"**" options:0 range:NSMakeRange(cp + 2, rawCell.length - (cp + 2))];
                    if (closeR.location != NSNotFound) {
                        NSString *inner = [rawCell substringWithRange:NSMakeRange(cp + 2, closeR.location - (cp + 2))];
                        [cellAttr appendAttributedString:[[NSAttributedString alloc] initWithString:inner attributes:@{
                            NSFontAttributeName: fb, NSForegroundColorAttributeName: ink, NSParagraphStyleAttributeName: ps,
                        }]];
                        cp = NSMaxRange(closeR);
                        continue;
                    }
                }
                if ([rawCell characterAtIndex:cp] == '`') {
                    NSRange closeR = [rawCell rangeOfString:@"`" options:0 range:NSMakeRange(cp + 1, rawCell.length - (cp + 1))];
                    if (closeR.location != NSNotFound) {
                        NSString *inner = [rawCell substringWithRange:NSMakeRange(cp + 1, closeR.location - (cp + 1))];
                        [cellAttr appendAttributedString:[[NSAttributedString alloc] initWithString:inner attributes:@{
                            NSFontAttributeName: fm, NSForegroundColorAttributeName: accent, NSBackgroundColorAttributeName: codeCol, NSParagraphStyleAttributeName: ps,
                        }]];
                        cp = NSMaxRange(closeR);
                        continue;
                    }
                }
                [cellAttr appendAttributedString:[[NSAttributedString alloc] initWithString:[rawCell substringWithRange:NSMakeRange(cp, 1)] attributes:@{
                    NSFontAttributeName: f, NSForegroundColorAttributeName: ink, NSParagraphStyleAttributeName: ps,
                }]];
                cp++;
            }
            [cellAttr appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{
                NSFontAttributeName: f, NSParagraphStyleAttributeName: ps,
            }]];
            [out appendAttributedString:cellAttr];
            tableCol++;
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        activeTable = nil;

        // Properties frontmatter
        if ([kind isEqualToString:@"properties"]) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"Properties   " attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:13.0 * zoom weight:NSFontWeightSemibold],
                NSForegroundColorAttributeName: muted,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"editProperties"]) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", text] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:12.5 * zoom weight:NSFontWeightMedium],
                NSForegroundColorAttributeName: accent,
                FBActionKindKey: @"editProperties",
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"propertyKey"]) {
            NSInteger depth = [arg integerValue];
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.headIndent = (14.0 + depth * 14.0) * zoom;
            ps.firstLineHeadIndent = ps.headIndent;
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@: ", text] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:13.0 * zoom weight:NSFontWeightMedium],
                NSForegroundColorAttributeName: muted, NSParagraphStyleAttributeName: ps,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"propertyValue"]) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", text] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:13.0 * zoom weight:NSFontWeightRegular],
                NSForegroundColorAttributeName: ink,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"propertyEnd"]) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n" attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:6.0 * zoom]}]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }
        if ([kind isEqualToString:@"yaml"]) {
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", text] attributes:@{
                NSFontAttributeName: [NSFont monospacedSystemFontOfSize:13.0 * zoom weight:NSFontWeightRegular],
                NSForegroundColorAttributeName: ink, NSBackgroundColorAttributeName: codeCol,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"rule"]) {
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.paragraphSpacingBefore = 10.0 * zoom;
            ps.paragraphSpacing = 10.0 * zoom;
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"────────────────────────────────────────────────\n" attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:10.0 * zoom],
                NSForegroundColorAttributeName: lineCol, NSParagraphStyleAttributeName: ps,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        // CRITICAL FIX: Reserve an actual 42pt header line for code/diagram cards so the header NEVER overlaps preceding lines!
        if ([kind isEqualToString:@"language"]) {
            if (out.length > 0 && ![out.string hasSuffix:@"\n"]) {
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
            }
            // Start card right after preceding newline
            runStartChar[@(i)] = @(out.length);
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.minimumLineHeight = 42.0 * zoom;
            ps.maximumLineHeight = 42.0 * zoom;
            ps.paragraphSpacingBefore = 10.0 * zoom;
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:@" \n" attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:1.0],
                NSForegroundColorAttributeName: [NSColor clearColor],
                NSParagraphStyleAttributeName: ps,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        // SVG Diagram / Math / Equation
        if (([kind isEqualToString:@"diagram"] || [kind isEqualToString:@"math"] || [kind isEqualToString:@"equation"])
            && renderedSvg.length > 0 && [renderedSvg hasPrefix:@"<svg "]) {
            NSString *tinted = FBStringFromSilk(fb_silk_tint_svg(renderedSvg.UTF8String, themeJsonStr.UTF8String));
            BOOL isBlock = ![kind isEqualToString:@"math"];
            NSImage *svgImg = FBSvgImage(tinted, contentWidth - 20.0, isBlock ? 420.0 * zoom : 80.0 * zoom);
            if (svgImg) {
                NSTextAttachment *att = [[NSTextAttachment alloc] init];
                att.image = svgImg;
                att.bounds = NSMakeRect(0, isBlock ? 0 : -4.0 * zoom, svgImg.size.width, svgImg.size.height);
                NSMutableAttributedString *as = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
                [as addAttribute:FBActionKindKey value:@"image" range:NSMakeRange(0, as.length)];
                [as addAttribute:FBActionAltKey value:(isBlock ? @"Diagram" : @"Equation") range:NSMakeRange(0, as.length)];
                [as addAttribute:FBActionImageKey value:svgImg range:NSMakeRange(0, as.length)];
                if (isBlock) {
                    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
                    ps.alignment = NSTextAlignmentCenter;
                    ps.paragraphSpacingBefore = 10.0 * zoom;
                    ps.paragraphSpacing = 16.0 * zoom;
                    [as appendAttributedString:[[NSAttributedString alloc] initWithString:@"\n"]];
                    [as addAttribute:NSParagraphStyleAttributeName value:ps range:NSMakeRange(0, as.length)];
                }
                [out appendAttributedString:as];
                runEndChar[@(i)] = @(out.length);
                continue;
            }
        }

        // Code block body (sits cleanly underneath the reserved 42pt header line)
        if ([kind isEqualToString:@"code"] || [kind isEqualToString:@"diagram"]) {
            NSFont *mono = [NSFont monospacedSystemFontOfSize:13.0 * zoom weight:NSFontWeightRegular];
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.headIndent = 16.0 * zoom;
            ps.firstLineHeadIndent = 16.0 * zoom;
            ps.tailIndent = -16.0 * zoom;
            ps.paragraphSpacing = 14.0 * zoom;
            ps.lineSpacing = 4.0 * zoom;
            NSString *bodyStr = text.length > 0 ? [text stringByAppendingString:@"\n"] : @" \n";
            NSMutableAttributedString *codeAttr = [[NSMutableAttributedString alloc] initWithString:bodyStr attributes:@{
                NSFontAttributeName: mono,
                NSForegroundColorAttributeName: ink,
                NSParagraphStyleAttributeName: ps,
            }];
            NSArray *triples = FBJsonFromSilk(fb_silk_highlight(arg.UTF8String, text.UTF8String));
            BOOL isDiff = ([arg.lowercaseString isEqualToString:@"diff"] || [arg.lowercaseString isEqualToString:@"patch"]);
            if ([triples isKindOfClass:[NSArray class]]) {
                for (NSArray *tr in triples) {
                    if (tr.count < 3) continue;
                    NSUInteger s = [tr[0] unsignedIntegerValue];
                    NSUInteger l = [tr[1] unsignedIntegerValue];
                    NSString *tk = tr[2];
                    if (s + l <= text.length) {
                        NSColor *c = FBThemeColor(themeDict, tk);
                        [codeAttr addAttribute:NSForegroundColorAttributeName value:c range:NSMakeRange(s, l)];
                        if (isDiff && ([tk isEqualToString:@"green"] || [tk isEqualToString:@"accent"])) {
                            [codeAttr addAttribute:NSBackgroundColorAttributeName value:[c colorWithAlphaComponent:0.13] range:NSMakeRange(s, l)];
                        }
                    }
                }
            }
            [out appendAttributedString:codeAttr];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"keycap"]) {
            NSImage *kImg = FBKeycapImage(text, themeDict, zoom);
            NSTextAttachment *att = [[NSTextAttachment alloc] init];
            att.image = kImg;
            att.bounds = NSMakeRect(0, -5.0 * zoom, kImg.size.width, kImg.size.height);
            [out appendAttributedString:[NSAttributedString attributedStringWithAttachment:att]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"task"]) {
            BOOL done = [arg isEqualToString:@"yes"];
            NSImage *cbImg = FBTaskCheckboxImage(done, themeDict, zoom);
            NSTextAttachment *att = [[NSTextAttachment alloc] init];
            att.image = cbImg;
            att.bounds = NSMakeRect(0, -3.5 * zoom, cbImg.size.width, cbImg.size.height);
            NSMutableParagraphStyle *tps = [[NSMutableParagraphStyle alloc] init];
            tps.lineSpacing = 6.0 * zoom;
            tps.paragraphSpacing = 5.0 * zoom;
            NSMutableAttributedString *as = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
            [as addAttribute:NSParagraphStyleAttributeName value:tps range:NSMakeRange(0, as.length)];
            [as addAttribute:FBActionKindKey value:@"task" range:NSMakeRange(0, as.length)];
            [as addAttribute:FBActionArgKey value:@([r[@"taskOffset"] integerValue]) range:NSMakeRange(0, as.length)];
            [out appendAttributedString:as];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"image"]) {
            NSImage *img = [[FBImageManager shared] imageForSource:arg docPath:docPath autoRemote:autoRemoteImages onUpdated:onImageUpdated];
            if (img) {
                CGFloat w = img.size.width, h = img.size.height;
                if (w > contentWidth && w > 0) { h = h * (contentWidth / w); w = contentWidth; }
                NSTextAttachment *att = [[NSTextAttachment alloc] init];
                att.image = img;
                att.bounds = NSMakeRect(0, 0, floor(w), floor(h));
                NSMutableAttributedString *as = [[NSAttributedString attributedStringWithAttachment:att] mutableCopy];
                [as addAttribute:FBActionKindKey value:@"image" range:NSMakeRange(0, as.length)];
                [as addAttribute:FBActionArgKey value:arg range:NSMakeRange(0, as.length)];
                [as addAttribute:FBActionAltKey value:text range:NSMakeRange(0, as.length)];
                [as addAttribute:FBActionImageKey value:img range:NSMakeRange(0, as.length)];
                [out appendAttributedString:as];
            } else {
                NSString *label = [[FBImageManager shared] placeholderLabelForSource:arg alt:text];
                [out appendAttributedString:[[NSAttributedString alloc] initWithString:label attributes:@{
                    NSFontAttributeName: [NSFont systemFontOfSize:13.0 * zoom weight:NSFontWeightMedium],
                    NSForegroundColorAttributeName: accent,
                    NSBackgroundColorAttributeName: hoverCol,
                    FBActionKindKey: @"image",
                    FBActionArgKey: arg,
                    FBActionAltKey: text,
                }]];
            }
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"details"]) {
            BOOL isOpen = [arg isEqualToString:@"open"];
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.paragraphSpacingBefore = 8.0 * zoom;
            ps.paragraphSpacing = 6.0 * zoom;
            NSString *prefix = isOpen ? @"▾  " : @"▸  ";
            NSMutableAttributedString *ds = [[NSMutableAttributedString alloc] initWithString:prefix attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:14.0 * zoom weight:NSFontWeightMedium],
                NSForegroundColorAttributeName: muted,
                NSParagraphStyleAttributeName: ps,
            }];
            [ds appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", text] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:15.5 * zoom weight:NSFontWeightSemibold],
                NSForegroundColorAttributeName: ink,
                NSParagraphStyleAttributeName: ps,
            }]];
            [out appendAttributedString:ds];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"alert"]) {
            insideQuote = YES;
            NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
            ps.headIndent = 38.0 * zoom;
            ps.firstLineHeadIndent = 38.0 * zoom;
            ps.paragraphSpacingBefore = 12.0 * zoom;
            ps.paragraphSpacing = 5.0 * zoom;
            [out appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", text] attributes:@{
                NSFontAttributeName: [NSFont systemFontOfSize:14.5 * zoom weight:NSFontWeightSemibold],
                NSForegroundColorAttributeName: FBThemeColor(themeDict, toneKey),
                NSParagraphStyleAttributeName: ps,
            }]];
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        if ([kind isEqualToString:@"quote"]) {
            insideQuote = YES;
            runEndChar[@(i)] = @(out.length);
            continue;
        }

        // Prose / headings / inline code / links / emoji / bullets
        NSFont *font = nil;
        if ([kind isEqualToString:@"inline"]) {
            font = [NSFont monospacedSystemFontOfSize:13.5 * zoom weight:NSFontWeightRegular];
        } else {
            NSFontWeight wt = bold ? NSFontWeightBold : NSFontWeightRegular;
            font = [NSFont systemFontOfSize:sizePt weight:wt];
            if (italic) font = [[NSFontManager sharedFontManager] convertFont:font toHaveTrait:NSFontItalicTrait];
        }
        NSColor *fgColor = fgHex.length ? FBColorFromHex(fgHex, ink) : FBThemeColor(themeDict, toneKey);
        NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
        ps.lineSpacing = 5.5 * zoom;
        if (insideQuote) {
            ps.headIndent = 38.0 * zoom;
            ps.firstLineHeadIndent = 38.0 * zoom;
            ps.tailIndent = -16.0 * zoom;
        }
        if (sizePt >= 20.0 * zoom) {
            ps.paragraphSpacingBefore = 14.0 * zoom;
            ps.paragraphSpacing = 6.0 * zoom;
        }
        NSMutableDictionary *attrs = [@{
            NSFontAttributeName: font,
            NSForegroundColorAttributeName: fgColor,
            NSParagraphStyleAttributeName: ps,
        } mutableCopy];
        if (strike) attrs[NSStrikethroughStyleAttributeName] = @(NSUnderlineStyleSingle);
        if (marked) attrs[NSBackgroundColorAttributeName] = [goldCol colorWithAlphaComponent:0.28];
        if ([kind isEqualToString:@"inline"]) attrs[NSBackgroundColorAttributeName] = codeCol;
        if ([deco isEqualToString:@"u"] || [kind isEqualToString:@"link"]) attrs[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
        if ([deco isEqualToString:@"sup"]) attrs[NSSuperscriptAttributeName] = @(1);
        if ([deco isEqualToString:@"sub"]) attrs[NSSuperscriptAttributeName] = @(-1);
        if ([kind isEqualToString:@"link"] && arg.length > 0) {
            NSURL *u = [NSURL URLWithString:arg];
            if (u) attrs[NSLinkAttributeName] = u;
        }
        [out appendAttributedString:[[NSAttributedString alloc] initWithString:text attributes:attrs]];
        runEndChar[@(i)] = @(out.length);
    }

    for (NSDictionary *c in rawCards) {
        NSUInteger fIdx = [c[@"first"] unsignedIntegerValue];
        NSUInteger eIdx = [c[@"end"] unsignedIntegerValue];
        if (eIdx == 0 || fIdx >= runs.count) continue;
        NSUInteger cStart = [runStartChar[@(fIdx)] unsignedIntegerValue];
        NSUInteger lastIdx = MIN(eIdx - 1, runs.count - 1);
        NSUInteger cEnd = [runEndChar[@(lastIdx)] unsignedIntegerValue];
        if (cEnd > cStart) {
            NSMutableDictionary *mc = [c mutableCopy];
            mc[@"charStart"] = @(cStart);
            mc[@"charLen"] = @(cEnd - cStart);
            [renderedCards addObject:mc];
        }
    }

    textView.cards = renderedCards;
    textView.themeDict = themeDict;
    textView.zoomFactor = zoom;
    [textView.textStorage setAttributedString:out];
    [textView setNeedsDisplay:YES];
}
