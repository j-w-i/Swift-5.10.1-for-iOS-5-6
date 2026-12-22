//
//  UICLabelAttributedText.m
//  UIKitBackports runtime
//
//  Genuine `UILabel.attributedText` (UIKit 6) for the legacy runtime. The
//  property, its storage and the mirroring of `text` follow UIKit's documented
//  behaviour; drawing and measurement go through CoreText, which consumes the
//  same attribute-name strings UIKit uses (NSFont/NSColor/NSUnderline).
//
//  Attributed runs without a paragraph style take the label's textAlignment and
//  lineBreakMode, and numberOfLines limits and truncates them as it does plain text.
//  An explicit style has to be a CTParagraphStyle: iOS 5 has no NSParagraphStyle.
//

#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#import <objc/message.h>
#import <objc/runtime.h>

UIC_CHECKED_AVAILABILITY_BEGIN  // the iOS 6 names of UITextAlignment and UILineBreakMode values, compiled in

static const void *UICAttributedTextKey = &UICAttributedTextKey;
static const void *UICUniformNativeCacheKey = &UICUniformNativeCacheKey;
static IMP UICOriginalDrawTextInRect = NULL;
static IMP UICOriginalSizeThatFits = NULL;

static NSAttributedString *UICLabelAttributedText(UILabel *label) {
    return objc_getAssociatedObject(label, UICAttributedTextKey);
}

static void UICSetLabelAttributedText(UILabel *label, NSAttributedString *text) {
    objc_setAssociatedObject(label, UICUniformNativeCacheKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(label, UICAttributedTextKey, [text copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// Tells the Auto Layout engine about new content. Absent on iOS 5 until the engine is first used; Swift must
/// not run during label setup or application startup, so this never installs it.
static void UICInvalidateIntrinsicSize(id label) {
    SEL invalidate = sel_registerName("invalidateIntrinsicContentSize");
    if ([label respondsToSelector:invalidate]) ((void (*)(id, SEL))objc_msgSend)(label, invalidate);
}

/// Paragraph style for runs that carry none: the label's alignment and wrapping. Measuring leaves the alignment out,
/// since it lays text out in a frame far wider than the text.
static CTParagraphStyleRef UICCreateLabelParagraphStyle(UILabel *label, BOOL measuring) {
    CTTextAlignment alignment = measuring ? kCTLeftTextAlignment :
                                label.textAlignment == NSTextAlignmentCenter ? kCTCenterTextAlignment :
                                label.textAlignment == NSTextAlignmentRight ? kCTRightTextAlignment : kCTLeftTextAlignment;
    CTLineBreakMode wrapping = label.lineBreakMode == NSLineBreakByCharWrapping ? kCTLineBreakByCharWrapping : kCTLineBreakByWordWrapping;
    CTParagraphStyleSetting settings[] = {
        { kCTParagraphStyleSpecifierAlignment, sizeof alignment, &alignment },
        { kCTParagraphStyleSpecifierLineBreakMode, sizeof wrapping, &wrapping },
    };
    return CTParagraphStyleCreate(settings, sizeof settings / sizeof settings[0]);
}

/// CoreText on iOS 5 only understands CoreText objects: a UIFont stored under the font key, or a UIColor under the
/// colour key, is dereferenced as a CTFontRef/CGColorRef and faults (EXC_BAD_ACCESS at 0x8 inside CTFramesetter).
/// UIKit 6 accepted UIFont/UIColor there, so callers of the real API pass them. Convert every run to CoreText types
/// and drop attributes CoreText cannot consume (paragraph objects that are not CoreText's, attachments, ...). A label with a
/// missing font gets the label's own font so measuring never sees a run without one.
static NSAttributedString *UICCoreTextSafeString(NSAttributedString *source, UILabel *label, BOOL measuring) {
    NSMutableAttributedString *result = [[NSMutableAttributedString alloc] initWithString:source.string];
    UIFont *labelFont = label.font ?: [UIFont systemFontOfSize:17];
    CTParagraphStyleRef labelParagraph = UICCreateLabelParagraphStyle(label, measuring);
    [source enumerateAttributesInRange:NSMakeRange(0, source.length) options:0
                            usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
        id font = [attrs objectForKey:(__bridge id)kCTFontAttributeName] ?: [attrs objectForKey:@"NSFont"];
        id color = [attrs objectForKey:(__bridge id)kCTForegroundColorAttributeName] ?: [attrs objectForKey:@"NSColor"];
        CTFontRef ctFont = NULL;
        if ([font isKindOfClass:[UIFont class]]) {
            ctFont = CTFontCreateWithName((__bridge CFStringRef)[(UIFont *)font fontName], [(UIFont *)font pointSize], NULL);
        } else if (font && CFGetTypeID((__bridge CFTypeRef)font) == CTFontGetTypeID()) {
            ctFont = (CTFontRef)CFRetain((__bridge CFTypeRef)font);
        }
        if (!ctFont) ctFont = CTFontCreateWithName((__bridge CFStringRef)labelFont.fontName, labelFont.pointSize, NULL);
        NSMutableDictionary *safe = [NSMutableDictionary dictionaryWithCapacity:4];
        if (ctFont) { [safe setObject:(__bridge id)ctFont forKey:(__bridge id)kCTFontAttributeName]; CFRelease(ctFont); }
        CGColorRef cgColor = NULL;
        if ([color isKindOfClass:[UIColor class]]) cgColor = [(UIColor *)color CGColor];
        else if (color && CFGetTypeID((__bridge CFTypeRef)color) == CGColorGetTypeID()) cgColor = (__bridge CGColorRef)color;
        // A run without its own colour takes the label's textColor, as UIKit does (CoreText's default is black).
        if (!cgColor) cgColor = (label.textColor ?: [UIColor blackColor]).CGColor;
        if (cgColor) [safe setObject:(__bridge id)cgColor forKey:(__bridge id)kCTForegroundColorAttributeName];
        id underline = [attrs objectForKey:(__bridge id)kCTUnderlineStyleAttributeName] ?: [attrs objectForKey:@"NSUnderline"];
        if ([underline isKindOfClass:[NSNumber class]]) [safe setObject:underline forKey:(__bridge id)kCTUnderlineStyleAttributeName];
        id paragraph = [attrs objectForKey:(__bridge id)kCTParagraphStyleAttributeName];
        if (!paragraph || CFGetTypeID((__bridge CFTypeRef)paragraph) != CTParagraphStyleGetTypeID()) paragraph = (__bridge id)labelParagraph;
        if (paragraph) [safe setObject:paragraph forKey:(__bridge id)kCTParagraphStyleAttributeName];
        [result setAttributes:safe range:range];
    }];
    if (labelParagraph) CFRelease(labelParagraph);
    return result;
}

static CGFloat UICLineHeight(CTLineRef line) {
    CGFloat ascent = 0, descent = 0, leading = 0;
    CTLineGetTypographicBounds(line, &ascent, &descent, &leading);
    return ascent + descent + leading;
}

// Tall enough that no text is ever dropped for lack of height; finite, because CoreText rejects infinite paths.
static const CGFloat UICLayoutHeight = 100000;

static CTFrameRef UICCreateFrame(CTFramesetterRef framesetter, CGFloat width) {
    CGPathRef path = CGPathCreateWithRect(CGRectMake(0, 0, width, UICLayoutHeight), NULL);
    CTFrameRef frame = CTFramesetterCreateFrame(framesetter, CFRangeMake(0, 0), path, NULL);
    CGPathRelease(path);
    return frame;
}

/// How many laid-out lines numberOfLines leaves visible (0 means all).
static CFIndex UICVisibleLineCount(UILabel *label, CFIndex count) {
    return label.numberOfLines > 0 ? MIN(count, (CFIndex)label.numberOfLines) : count;
}

/// The last visible line of text that goes on beyond it, cut the way the label's lineBreakMode asks. NULL when that
/// is the wrapped line itself. `x` receives the line's position, since its width differs from the wrapped one.
static CTLineRef UICCreateLastLine(UILabel *label, NSAttributedString *text, CFIndex start, CGFloat width, CGFloat *x) {
    if (label.lineBreakMode == NSLineBreakByWordWrapping || label.lineBreakMode == NSLineBreakByCharWrapping) return NULL;
    NSRange range = NSMakeRange((NSUInteger)start, text.length - (NSUInteger)start);
    NSRange newline = [text.string rangeOfString:@"\n" options:NSLiteralSearch range:range];
    BOOL clips = label.lineBreakMode == NSLineBreakByClipping;
    // A CTLine draws nothing for a newline, so the next paragraph must not become part of this line. What the
    // newline cuts off is marked with an ellipsis like any other text, where there is room for one.
    if (newline.length) range.length = newline.location - range.location;
    if (range.length == 0) return NULL;
    NSAttributedString *rest = [text attributedSubstringFromRange:range];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)rest);
    if (line && newline.length && !clips && CTLineGetTypographicBounds(line, NULL, NULL, NULL) <= width) {
        NSMutableAttributedString *cut = [rest mutableCopy];
        [cut.mutableString appendString:@"\u2026"];
        CTLineRef marked = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)cut);
        if (marked && CTLineGetTypographicBounds(marked, NULL, NULL, NULL) <= width) { CFRelease(line); line = marked; }
        else if (marked) CFRelease(marked);
    } else if (line && !clips) {
        CTLineTruncationType type = label.lineBreakMode == NSLineBreakByTruncatingHead ? kCTLineTruncationStart :
                                    label.lineBreakMode == NSLineBreakByTruncatingMiddle ? kCTLineTruncationMiddle : kCTLineTruncationEnd;
        NSAttributedString *ellipsis = [[NSAttributedString alloc] initWithString:@"\u2026" attributes:[rest attributesAtIndex:0 effectiveRange:NULL]];
        CTLineRef token = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)ellipsis);
        CTLineRef truncated = CTLineCreateTruncatedLine(line, width, type, token);
        if (token) CFRelease(token);
        CFRelease(line);
        line = truncated;       // NULL when not even the ellipsis fits
    }
    if (line) {
        CTTextAlignment alignment = kCTNaturalTextAlignment;
        CTParagraphStyleRef paragraph = (__bridge CTParagraphStyleRef)[rest attribute:(__bridge id)kCTParagraphStyleAttributeName atIndex:0 effectiveRange:NULL];
        if (paragraph) CTParagraphStyleGetValueForSpecifier(paragraph, kCTParagraphStyleSpecifierAlignment, sizeof alignment, &alignment);
        CGFloat flush = alignment == kCTCenterTextAlignment ? 0.5 : alignment == kCTRightTextAlignment ? 1 : 0;
        *x = (CGFloat)MAX(0, CTLineGetPenOffsetForFlush(line, flush, width));
    }
    return line;
}

// An attributed string with exactly the label's plain font/color is already
// representable by iOS5 UILabel. Keep its native wrapping, baseline rasterization,
// truncation and sizing instead of approximating those rules in CoreText. Unknown
// attributes deliberately exclude this path (including paragraph/underline/etc).
static BOOL UICCanUseNativeLabelText(UILabel *label, NSAttributedString *text) {
    if (![label.text isEqualToString:text.string]) return NO;
    __block BOOL plain = YES;
    [text enumerateAttributesInRange:NSMakeRange(0, text.length) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
        for (id key in attrs) {
            id value = [attrs objectForKey:key];
            if ([key isEqual:@"NSFont"]) {
                if (![value isKindOfClass:[UIFont class]] || ![value isEqual:label.font]) plain = NO;
            } else if ([key isEqual:@"NSColor"]) {
                if (![value isKindOfClass:[UIColor class]] || ![value isEqual:label.textColor]) plain = NO;
            } else {
                plain = NO;
            }
        }
        if (!plain) *stop = YES;
    }];
    return plain;
}

// A uniform effective font/color is still representable by
// plain native UIKit even when it differs from the label's default properties.
// Use an unattached reference label; never temporarily mutate the live control.
@interface UICUniformNativeCache : NSObject
@property(nonatomic,strong) NSAttributedString *source;
@property(nonatomic,strong) UIFont *defaultFont;
@property(nonatomic,strong) UIColor *defaultColor;
@property(nonatomic,strong) UILabel *reference;
@end
@implementation UICUniformNativeCache
@end

static void UICSyncUniformNativeReference(UILabel *reference, UILabel *label) {
    if (reference.numberOfLines != label.numberOfLines) reference.numberOfLines = label.numberOfLines;
    if (reference.lineBreakMode != label.lineBreakMode) reference.lineBreakMode = label.lineBreakMode;
    if (reference.textAlignment != label.textAlignment) reference.textAlignment = label.textAlignment;
    if (!CGRectEqualToRect(reference.bounds,label.bounds)) reference.bounds = label.bounds;
}

static UILabel *UICCreateUniformNativeLabel(UILabel *label, NSAttributedString *text) {
    if (!text.length || label.adjustsFontSizeToFitWidth || label.highlighted ||
        !label.enabled || label.shadowColor) return nil;
    // A plain reference cannot reproduce a subclass's custom measurement rect.
    SEL textRect = @selector(textRectForBounds:limitedToNumberOfLines:);
    if (class_getMethodImplementation(object_getClass(label),textRect) !=
        class_getMethodImplementation([UILabel class],textRect)) return nil;
    // The production setter copies its attributed string. Direct test callers
    // with mutable strings must reclassify rather than reuse a stale descriptor.
    BOOL cacheable = ![text isKindOfClass:[NSMutableAttributedString class]];
    UICUniformNativeCache *cache = cacheable ? objc_getAssociatedObject(label,UICUniformNativeCacheKey) : nil;
    if (cache.source == text &&
        (cache.defaultFont == label.font || [cache.defaultFont isEqual:label.font]) &&
        (cache.defaultColor == label.textColor || [cache.defaultColor isEqual:label.textColor])) {
        if (cache.reference) UICSyncUniformNativeReference(cache.reference,label);
        return cache.reference;
    }
    __block UIFont *uniformFont = nil;
    __block UIColor *uniformColor = nil;
    __block BOOL supported = YES;
    [text enumerateAttributesInRange:NSMakeRange(0,text.length) options:0 usingBlock:^(NSDictionary *attrs, NSRange range, BOOL *stop) {
        id font = [attrs objectForKey:@"NSFont"] ?: label.font;
        id color = [attrs objectForKey:@"NSColor"] ?: label.textColor;
        if (![font isKindOfClass:[UIFont class]] || ![color isKindOfClass:[UIColor class]] ||
            (uniformFont && ![uniformFont isEqual:font]) || (uniformColor && ![uniformColor isEqual:color])) supported = NO;
        for (id key in attrs) if (![key isEqual:@"NSFont"] && ![key isEqual:@"NSColor"]) supported = NO;
        if (!supported) { *stop = YES; return; }
        uniformFont = font; uniformColor = color;
    }];
    UILabel *reference = nil;
    if (supported && uniformFont && uniformColor) {
        reference = [UILabel new];
        reference.font = uniformFont; reference.textColor = uniformColor;
        reference.text = text.string;
        UICSyncUniformNativeReference(reference,label);
    }
    if (cacheable) {
        cache = [UICUniformNativeCache new];
        cache.source = text; cache.defaultFont = label.font; cache.defaultColor = label.textColor;
        cache.reference = reference;
        objc_setAssociatedObject(label,UICUniformNativeCacheKey,cache,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return reference;
}

/// Uses native UILabel when attributes are exactly representable, and CoreText otherwise. Baselines of
/// lines that mix fonts have not been compared with UIKit's.
static void UICDrawLabelAttributedText(UILabel *label, CGRect bounds, NSAttributedString *text) {
    CGContextRef context = UIGraphicsGetCurrentContext();
    if (!context || text.length == 0) return;
    if (UICOriginalDrawTextInRect && UICCanUseNativeLabelText(label, text)) {
        ((void (*)(id, SEL, CGRect))UICOriginalDrawTextInRect)(label, @selector(drawTextInRect:), bounds);
        return;
    }

    UILabel *uniform = UICCreateUniformNativeLabel(label,text);
    if (uniform && UICOriginalDrawTextInRect) {
        ((void (*)(id, SEL, CGRect))UICOriginalDrawTextInRect)(uniform,@selector(drawTextInRect:),bounds);
        return;
    }
    text = UICCoreTextSafeString(text, label, NO);
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    if (!framesetter) return;
    CGFloat width = CGRectGetWidth(bounds);
    CTFrameRef frame = UICCreateFrame(framesetter, width);
    CFRelease(framesetter);
    if (!frame) return;
    CFArrayRef lines = CTFrameGetLines(frame);
    CFIndex count = CFArrayGetCount(lines), visible = UICVisibleLineCount(label, count);
    CGPoint *origins = visible > 0 ? calloc((size_t)visible, sizeof(CGPoint)) : NULL;
    if (origins) {
        CTFrameGetLineOrigins(frame, CFRangeMake(0, visible), origins);
        // Frame origins include CoreText's actual inter-line advances. Summing
        // glyph typographic heights omits that spacing and can drop final lines.
        CGFloat descent = 0;
        CTLineGetTypographicBounds((CTLineRef)CFArrayGetValueAtIndex(lines, visible - 1), NULL, &descent, NULL);
        CGFloat usedHeight = UICLayoutHeight - origins[visible - 1].y + descent;
        // The frame is sized from the text, never from the label's bounds: bounds are the ceil()ed measured size (or
        // smaller when constraints compress the label), and a CoreText path shorter than the text silently drops whole
        // lines. The graphics context clips anything outside the label, which is what UILabel does too.
        CGFloat top = CGRectGetMinY(bounds) + (CGRectGetHeight(bounds) - usedHeight) / 2;

        CGContextSaveGState(context);
        CGContextTranslateCTM(context, CGRectGetMinX(bounds), top + UICLayoutHeight);
        CGContextScaleCTM(context, 1, -1);
        CGContextSetTextMatrix(context, CGAffineTransformIdentity);
        for (CFIndex i = 0; i < visible; i++) {
            CTLineRef line = (CTLineRef)CFArrayGetValueAtIndex(lines, i), last = NULL;
            CGFloat x = origins[i].x;
            if (i == visible - 1 && visible < count) last = UICCreateLastLine(label, text, CTLineGetStringRange(line).location, width, &x);
            CGContextSetTextPosition(context, x, origins[i].y);
            CTLineDraw(last ?: line, context);
            if (last) CFRelease(last);
        }
        CGContextRestoreGState(context);
        free(origins);
    }
    CFRelease(frame);
}

@implementation UILabel (UICLegacyAttributedText)

- (NSAttributedString *)uic_attributedText { return UICLabelAttributedText(self); }

- (void)uic_setAttributedText:(NSAttributedString *)text {
    // UIKit keeps `text` in sync with the attributed string's characters. This goes first, because
    // assigning `text` discards the attributed string.
    self.text = text.string;
    UICSetLabelAttributedText(self, text);
    [self setNeedsDisplay];
    UICInvalidateIntrinsicSize(self);
    [self setNeedsLayout];
}

- (void)uic_drawTextInRect:(CGRect)rect {
    NSAttributedString *text = UICLabelAttributedText(self);
    if (text) { UICDrawLabelAttributedText(self, rect, text); return; }
    if (UICOriginalDrawTextInRect)
        ((void (*)(id, SEL, CGRect))UICOriginalDrawTextInRect)(self, @selector(drawTextInRect:), rect);
}

- (CGSize)uic_sizeThatFits:(CGSize)size {
    NSAttributedString *text = UICLabelAttributedText(self);
    if (!text || text.length == 0) {
        if (UICOriginalSizeThatFits)
            return ((CGSize (*)(id, SEL, CGSize))UICOriginalSizeThatFits)(self, @selector(sizeThatFits:), size);
        return CGSizeZero;
    }
    if (UICOriginalSizeThatFits && UICCanUseNativeLabelText(self, text)) {
        return ((CGSize (*)(id, SEL, CGSize))UICOriginalSizeThatFits)(self, @selector(sizeThatFits:), size);
    }
    UILabel *uniform = UICCreateUniformNativeLabel(self,text);
    if (uniform && UICOriginalSizeThatFits) return ((CGSize (*)(id, SEL, CGSize))UICOriginalSizeThatFits)(uniform,@selector(sizeThatFits:),size);
    // A one-line label does not wrap, so its size is that of the whole line whatever width is offered.
    CGFloat maxWidth = size.width;
    if (maxWidth <= 0 || maxWidth > UICLayoutHeight || self.numberOfLines == 1) maxWidth = UICLayoutHeight;
    text = UICCoreTextSafeString(text, self, YES);
    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString((__bridge CFAttributedStringRef)text);
    if (!framesetter) return CGSizeZero;
    // Draw centres the summed line heights inside the label, so the label must be at least that tall or the last
    // row (descenders) lands outside it and is clipped.
    CGFloat summed = 0;
    CFRange measured = CFRangeMake(0, 0);       // everything
    CTFrameRef frame = UICCreateFrame(framesetter, maxWidth);
    if (frame) {
        CFArrayRef lines = CTFrameGetLines(frame);
        CFIndex count = CFArrayGetCount(lines), visible = UICVisibleLineCount(self, count);
        for (CFIndex i = 0; i < visible; i++) summed += UICLineHeight((CTLineRef)CFArrayGetValueAtIndex(lines, i));
        if (visible > 0 && visible < count) {
            CFRange last = CTLineGetStringRange((CTLineRef)CFArrayGetValueAtIndex(lines, visible - 1));
            measured.length = last.location + last.length;
        }
        CFRelease(frame);
    }
    CGSize suggested = CTFramesetterSuggestFrameSizeWithConstraints(
        framesetter, measured, NULL, CGSizeMake(maxWidth, UICLayoutHeight), NULL);
    CFRelease(framesetter);
    return CGSizeMake((CGFloat)ceil(suggested.width), (CGFloat)ceil(MAX(suggested.height, summed)));
}

@end

// UILabel predates intrinsic-size invalidation. iOS 5's native text setter need not call UIView's public
// display/layout hooks, so arranged labels could keep the size measured for their original text. Assigning
// `text` also replaces the attributed string, formatting included.
static void (*UICOriginalSetText)(id, SEL, NSString *);
static void UICSetText(id self, SEL _cmd, NSString *text) {
    NSString *old = [(UILabel *)self text];
    BOOL changed = old != text && ![old isEqualToString:text], styled = UICLabelAttributedText(self) != nil;
    // Dropped first: the engine may measure from inside the setter, and the outgoing string is the slow kind.
    if (styled) UICSetLabelAttributedText(self, nil);
    UICOriginalSetText(self, _cmd, text);
    if (styled) [(UILabel *)self setNeedsDisplay];
    if (changed || styled) UICInvalidateIntrinsicSize(self);
}

// Assigning `font` or `textColor` to a label showing attributed text applies it to the whole string.
static void (*UICOriginalSetFont)(id, SEL, UIFont *), (*UICOriginalSetTextColor)(id, SEL, UIColor *);
static void UICRestyleAttributedText(UILabel *label, NSString *key, id value) {
    NSAttributedString *text = UICLabelAttributedText(label);
    if (!text.length || !value) return;
    NSRange all = NSMakeRange(0, text.length);
    NSMutableAttributedString *restyled = [text mutableCopy];
    // CoreText's own colour key would win over UIKit's; its font key is the same string as UIKit's.
    if ([key isEqualToString:@"NSColor"]) [restyled removeAttribute:(__bridge id)kCTForegroundColorAttributeName range:all];
    [restyled addAttribute:key value:value range:all];
    UICSetLabelAttributedText(label, restyled);
    [label setNeedsDisplay];
}
static void UICSetFont(id self, SEL _cmd, UIFont *font) {
    UICOriginalSetFont(self, _cmd, font);
    UICRestyleAttributedText(self, @"NSFont", font);
}
static void UICSetTextColor(id self, SEL _cmd, UIColor *color) {
    UICOriginalSetTextColor(self, _cmd, color);
    UICRestyleAttributedText(self, @"NSColor", color);
}

__attribute__((constructor)) static void UICInstallLabelAttributedText(void) {
    @autoreleasepool {
        Class labelClass = [UILabel class];
        if (!labelClass) return;
        if (!class_getInstanceMethod(object_getClass([UIView class]), sel_registerName("requiresConstraintBasedLayout"))) {
            Method setter = class_getInstanceMethod(labelClass, @selector(setText:));
            if (setter) UICOriginalSetText = (void *)method_setImplementation(setter, (IMP)UICSetText);
        }
        // Never replace a native implementation (iOS 6+ remains authoritative).
        if (!class_getInstanceMethod(labelClass, @selector(attributedText))) {
            class_addMethod(labelClass, @selector(setAttributedText:),
                            class_getMethodImplementation([UILabel class], @selector(uic_setAttributedText:)), "v@:@");
            class_addMethod(labelClass, @selector(attributedText),
                            class_getMethodImplementation([UILabel class], @selector(uic_attributedText)), "@@:");

            Method font = class_getInstanceMethod(labelClass, @selector(setFont:));
            Method color = class_getInstanceMethod(labelClass, @selector(setTextColor:));
            if (font) UICOriginalSetFont = (void *)method_setImplementation(font, (IMP)UICSetFont);
            if (color) UICOriginalSetTextColor = (void *)method_setImplementation(color, (IMP)UICSetTextColor);

            Method draw = class_getInstanceMethod(labelClass, @selector(drawTextInRect:));
            if (draw) {
                UICOriginalDrawTextInRect = method_getImplementation(draw);
                class_replaceMethod(labelClass, @selector(drawTextInRect:),
                                    class_getMethodImplementation([UILabel class], @selector(uic_drawTextInRect:)), method_getTypeEncoding(draw));
            }
            Method fit = class_getInstanceMethod(labelClass, @selector(sizeThatFits:));
            if (fit) {
                UICOriginalSizeThatFits = method_getImplementation(fit);
                class_replaceMethod(labelClass, @selector(sizeThatFits:),
                                    class_getMethodImplementation([UILabel class], @selector(uic_sizeThatFits:)), method_getTypeEncoding(fit));
            }
        }
    }
}

UIC_CHECKED_AVAILABILITY_END
