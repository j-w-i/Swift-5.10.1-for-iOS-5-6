// See CoreText/CoreText.h. Compiled without ARC.
#import <CoreText/CoreText.h>

static const CGFloat Advance = 10, LineHeight = 20, Descent = 5;
#define KEY(name, value) const CFStringRef name = (CFStringRef)value
KEY(kCTFontAttributeName, @"NSFont"); KEY(kCTForegroundColorAttributeName, @"CTForegroundColor");
KEY(kCTUnderlineStyleAttributeName, @"NSUnderline"); KEY(kCTParagraphStyleAttributeName, @"NSParagraphStyle"); KEY(kCTKernAttributeName, @"NSKern");
NSMutableArray *UICHostDrawnLines;

@interface CTFontStandIn : NSObject @end @implementation CTFontStandIn @end
@interface CGColorStandIn : NSObject @end @implementation CGColorStandIn @end
@interface CTStyleStandIn : NSObject { @public CTTextAlignment alignment; CTLineBreakMode wrapping; } @end @implementation CTStyleStandIn @end
@interface CTLineStandIn : NSObject { @public NSString *text; NSRange range; } @end
@implementation CTLineStandIn - (void)dealloc { [text release]; [super dealloc]; } @end
@interface CTFrameStandIn : NSObject { @public NSMutableArray *lines; CGPoint *origins; } @end
@implementation CTFrameStandIn - (void)dealloc { [lines release]; free(origins); [super dealloc]; } @end

CFTypeRef CFRetain(CFTypeRef o) { return [(id)o retain]; }
void CFRelease(CFTypeRef o) { [(id)o release]; }
CFTypeID CFGetTypeID(CFTypeRef o) { return (CFTypeID)[(id)o class]; }
CFTypeID CTFontGetTypeID(void) { return (CFTypeID)[CTFontStandIn class]; }
CFTypeID CGColorGetTypeID(void) { return (CFTypeID)[CGColorStandIn class]; }
CFTypeID CTParagraphStyleGetTypeID(void) { return (CFTypeID)[CTStyleStandIn class]; }
CTFontRef CTFontCreateWithName(CFStringRef n, CGFloat s, const CGAffineTransform *m) { return [CTFontStandIn new]; }
CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting *s, size_t count) {
    CTStyleStandIn *style = [CTStyleStandIn new];
    style->alignment = kCTNaturalTextAlignment;
    for (size_t i = 0; i < count; i++)
        if (s[i].spec == kCTParagraphStyleSpecifierAlignment) style->alignment = *(CTTextAlignment *)s[i].value;
        else style->wrapping = *(CTLineBreakMode *)s[i].value;
    return style;
}
bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef s, uint32_t spec, size_t size, void *value) {
    *(CTTextAlignment *)value = ((CTStyleStandIn *)s)->alignment; return true;
}
CGPathRef CGPathCreateWithRect(CGRect r, const CGAffineTransform *m) { return [[NSValue valueWithRect:r] retain]; }
void CGPathRelease(CGPathRef p) { [(id)p release]; }
CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef s) { return [(id)s copy]; }

static NSArray *Wrap(NSString *text, CGFloat width) {
    NSMutableArray *ranges = [NSMutableArray array];
    NSUInteger per = MAX(1, (NSUInteger)(width / Advance)), i = 0;
    while (i < text.length) {
        NSUInteger end = MIN(text.length, i + per);
        NSRange newline = [text rangeOfString:@"\n" options:0 range:NSMakeRange(i, end - i)];
        if (newline.length) end = NSMaxRange(newline);
        else if (end < text.length && [text characterAtIndex:end] == ' ') end++;
        else if (end < text.length) {
            NSRange space = [text rangeOfString:@" " options:NSBackwardsSearch range:NSMakeRange(i, end - i)];
            if (space.length) end = NSMaxRange(space);
        }
        [ranges addObject:[NSValue valueWithRange:NSMakeRange(i, end - i)]];
        i = end;
    }
    return ranges;
}
static CGFloat Width(NSString *text) {
    return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]].length * Advance;
}
static CTLineStandIn *Line(NSString *text, NSRange range) {
    CTLineStandIn *line = [CTLineStandIn new]; line->text = [text copy]; line->range = range; return line;
}
CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef setter, CFRange r, CGPathRef path, const void *a) {
    NSAttributedString *s = (id)setter; NSRect box = [(NSValue *)path rectValue];
    NSArray *ranges = Wrap(s.string, box.size.width);
    CTFrameStandIn *frame = [CTFrameStandIn new];
    frame->lines = [NSMutableArray new]; frame->origins = calloc(ranges.count + 1, sizeof(CGPoint));
    for (NSUInteger i = 0; i < ranges.count; i++) {
        NSRange range = [[ranges objectAtIndex:i] rangeValue];
        CTLineStandIn *line = [Line([s.string substringWithRange:range], range) autorelease];
        CTStyleStandIn *style = [s attribute:@"NSParagraphStyle" atIndex:range.location effectiveRange:NULL];
        CGFloat slack = box.size.width - Width(line->text);
        CTTextAlignment al = style ? style->alignment : kCTNaturalTextAlignment;
        frame->origins[i] = CGPointMake(al == kCTCenterTextAlignment ? slack / 2 : al == kCTRightTextAlignment ? slack : 0,
                                        box.size.height - (i + 1) * LineHeight + Descent);
        [frame->lines addObject:line];
    }
    return frame;
}
CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef setter, CFRange r, const void *a, CGSize limit, CFRange *fit) {
    NSString *text = [(NSAttributedString *)setter string]; if (r.length) text = [text substringWithRange:NSMakeRange(r.location, r.length)];
    CGFloat width = 0; NSArray *ranges = Wrap(text, limit.width);
    for (NSValue *v in ranges) width = MAX(width, Width([text substringWithRange:v.rangeValue]));
    return CGSizeMake(width, ranges.count * LineHeight);
}
CFArrayRef CTFrameGetLines(CTFrameRef f) { return ((CTFrameStandIn *)f)->lines; }
void CTFrameGetLineOrigins(CTFrameRef f, CFRange r, CGPoint *out) {
    CTFrameStandIn *frame = (id)f; if (!r.length) r.length = frame->lines.count - r.location;
    memcpy(out, frame->origins + r.location, r.length * sizeof(CGPoint));
}
CFIndex CFArrayGetCount(CFArrayRef a) { return [(NSArray *)a count]; }
const void *CFArrayGetValueAtIndex(CFArrayRef a, CFIndex i) { return [(NSArray *)a objectAtIndex:i]; }
CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef s) {
    id font = [(NSAttributedString *)s length] ? [(NSAttributedString *)s attribute:@"NSFont" atIndex:0 effectiveRange:NULL] : nil;
    if (font && ![font isKindOfClass:[CTFontStandIn class]]) [NSException raise:@"BadAccess" format:@"iOS 5 faults on a %@ here", [font class]];
    NSString *t = [(NSAttributedString *)s string]; return Line(t, NSMakeRange(0, t.length)); }
CTLineRef CTLineCreateTruncatedLine(CTLineRef l, double width, CTLineTruncationType type, CTLineRef tokenRef) {
    CTLineStandIn *line = (id)l, *token = (id)tokenRef; NSUInteger fits = width / Advance, n = line->text.length;
    if (n <= fits) return [line retain];
    if (fits < token->text.length) return NULL;
    NSUInteger keep = fits - token->text.length, head = type == kCTLineTruncationStart ? 0 : type == kCTLineTruncationEnd ? keep : (keep + 1) / 2;
    return Line([NSString stringWithFormat:@"%@%@%@", [line->text substringToIndex:head], token->text, [line->text substringFromIndex:n - (keep - head)]], line->range);
}
CFRange CTLineGetStringRange(CTLineRef l) { NSRange r = ((CTLineStandIn *)l)->range; return CFRangeMake(r.location, r.length); }
double CTLineGetTypographicBounds(CTLineRef l, CGFloat *a, CGFloat *d, CGFloat *g) {
    if (a) *a = LineHeight - Descent; if (d) *d = Descent; if (g) *g = 0; return Width(((CTLineStandIn *)l)->text);
}
double CTLineGetPenOffsetForFlush(CTLineRef l, CGFloat flush, double width) { return flush * (width - Width(((CTLineStandIn *)l)->text)); }

static CGFloat TX, TY; static CGPoint Pen;
void CGContextSaveGState(CGContextRef c) { TX = TY = 0; } void CGContextRestoreGState(CGContextRef c) {}
void CGContextTranslateCTM(CGContextRef c, CGFloat x, CGFloat y) { TX += x; TY += y; } void CGContextScaleCTM(CGContextRef c, CGFloat x, CGFloat y) {}
void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t) {} void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y) { Pen = CGPointMake(x, y); }
void CTLineDraw(CTLineRef l, CGContextRef c) {
    NSString *text = [((CTLineStandIn *)l)->text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [UICHostDrawnLines addObject:[NSString stringWithFormat:@"%@@%g,%g", text, TX + Pen.x, TY - Pen.y]];
}
