// A CoreText with a fixed-pitch font: every character is 10 wide and every line 20 high (descent 5). Wrapping
// is by word, or by character for one that does not fit. Implemented in ../CoreTextStandIn.m.
#pragma once
#import <UIKit/UIKit.h>
typedef const void *CTFontRef, *CTLineRef, *CTFrameRef, *CTFramesetterRef, *CTParagraphStyleRef, *CGPathRef,
    *CFAttributedStringRef;
typedef unsigned long CFTypeID;
typedef struct { CFIndex location, length; } CFRange;
#define CFRangeMake(l, n) ((CFRange){ (l), (n) })

static const CGAffineTransform CGAffineTransformIdentity = { 1, 0, 0, 1, 0, 0 };
typedef NS_ENUM(uint8_t, CTTextAlignment) { kCTLeftTextAlignment, kCTRightTextAlignment, kCTCenterTextAlignment, kCTJustifiedTextAlignment, kCTNaturalTextAlignment };
typedef NS_ENUM(uint8_t, CTLineBreakMode) { kCTLineBreakByWordWrapping, kCTLineBreakByCharWrapping };
typedef NS_ENUM(uint32_t, CTLineTruncationType) { kCTLineTruncationStart, kCTLineTruncationEnd, kCTLineTruncationMiddle };
enum { kCTParagraphStyleSpecifierAlignment = 0, kCTParagraphStyleSpecifierLineBreakMode = 6 };
typedef struct { uint32_t spec; size_t valueSize; const void *value; } CTParagraphStyleSetting;
extern const CFStringRef kCTFontAttributeName, kCTForegroundColorAttributeName, kCTUnderlineStyleAttributeName, kCTParagraphStyleAttributeName, kCTKernAttributeName;
CFTypeRef CFRetain(CFTypeRef object); void CFRelease(CFTypeRef object); CFTypeID CFGetTypeID(CFTypeRef object);
CFTypeID CTFontGetTypeID(void); CFTypeID CGColorGetTypeID(void); CFTypeID CTParagraphStyleGetTypeID(void);
CTFontRef CTFontCreateWithName(CFStringRef name, CGFloat size, const CGAffineTransform *matrix);
CTParagraphStyleRef CTParagraphStyleCreate(const CTParagraphStyleSetting *settings, size_t count);
bool CTParagraphStyleGetValueForSpecifier(CTParagraphStyleRef style, uint32_t specifier, size_t size, void *value);
CGPathRef CGPathCreateWithRect(CGRect rect, const CGAffineTransform *matrix); void CGPathRelease(CGPathRef path);
CTFramesetterRef CTFramesetterCreateWithAttributedString(CFAttributedStringRef string);
CTFrameRef CTFramesetterCreateFrame(CTFramesetterRef setter, CFRange range, CGPathRef path, const void *attributes);
CGSize CTFramesetterSuggestFrameSizeWithConstraints(CTFramesetterRef setter, CFRange range, const void *attributes, CGSize limit, CFRange *fit);
CFArrayRef CTFrameGetLines(CTFrameRef frame); void CTFrameGetLineOrigins(CTFrameRef frame, CFRange range, CGPoint *origins);
CFIndex CFArrayGetCount(CFArrayRef array); const void *CFArrayGetValueAtIndex(CFArrayRef array, CFIndex index);
CTLineRef CTLineCreateWithAttributedString(CFAttributedStringRef string);
CTLineRef CTLineCreateTruncatedLine(CTLineRef line, double width, CTLineTruncationType type, CTLineRef token);
CFRange CTLineGetStringRange(CTLineRef line); double CTLineGetPenOffsetForFlush(CTLineRef line, CGFloat flush, double width);
double CTLineGetTypographicBounds(CTLineRef line, CGFloat *ascent, CGFloat *descent, CGFloat *leading);
void CTLineDraw(CTLineRef line, CGContextRef context);
void CGContextSaveGState(CGContextRef c); void CGContextRestoreGState(CGContextRef c);
void CGContextTranslateCTM(CGContextRef c, CGFloat x, CGFloat y); void CGContextScaleCTM(CGContextRef c, CGFloat x, CGFloat y);
void CGContextSetTextMatrix(CGContextRef c, CGAffineTransform t); void CGContextSetTextPosition(CGContextRef c, CGFloat x, CGFloat y);
/// What CTLineDraw drew since the array was last emptied: "text@x,y", y in label coordinates of the baseline.
extern NSMutableArray *UICHostDrawnLines;
