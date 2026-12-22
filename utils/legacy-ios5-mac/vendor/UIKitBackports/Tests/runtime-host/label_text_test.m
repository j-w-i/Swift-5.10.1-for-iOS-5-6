// UILabel.attributedText: storage rules, line limits, truncation and alignment. Text is 10 wide per character
// and 20 high per line (see CoreText/CoreText.h).
#import <CoreText/CoreText.h>
#import "check.h"

static NSAttributedString *Mixed(NSString *string) {        // two fonts, so the CoreText path is taken
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] initWithString:string];
    [s addAttribute:@"NSFont" value:[UIFont fontWithName:@"Bold" size:17] range:NSMakeRange(0, 1)];
    return s;
}
static NSString *Draw(UILabel *label, CGFloat width, CGFloat height) {
    UICHostDrawnLines = [NSMutableArray array];
    label.frame = CGRectMake(0, 0, width, height);
    [label drawTextInRect:label.bounds];
    return [UICHostDrawnLines componentsJoinedByString:@"|"];
}
#define EXPECT(actual, expected) do { NSString *a = (actual); CHECK([a isEqualToString:(expected)], "got %@", a); } while (0)

/// The engine measures an observed label from inside -setNeedsDisplay.
@interface Measured : UILabel @property(nonatomic) int stale; @end
@implementation Measured
- (void)setNeedsDisplay {
    [super setNeedsDisplay];
    if (self.attributedText && ![self.attributedText.string isEqualToString:self.text]) self.stale++;
}
@end

int main(void) { @autoreleasepool {
    UILabel *label = [UILabel new];
    // Works before the Auto Layout engine has added -invalidateIntrinsicContentSize to UIView.
    label.attributedText = Mixed(@"abcdef");
    CHECK([label.text isEqualToString:@"abcdef"] && [label.attributedText isEqual:Mixed(@"abcdef")]);

    // text replaces the attributed string, the same characters included.
    NSUInteger drawn = label.displayRequests;
    label.text = @"abcdef";
    CHECK(label.attributedText == nil && label.displayRequests > drawn);
    label.attributedText = Mixed(@"xy"); label.text = @"plain";
    CHECK(label.attributedText == nil); EXPECT(Draw(label, 100, 20), @"");     // drawn by UILabel itself
    label.attributedText = Mixed(@"xy"); label.attributedText = nil;
    CHECK(label.text == nil && label.attributedText == nil);

    Measured *measured = [Measured new];
    measured.attributedText = Mixed(@"old"); measured.attributedText = Mixed(@"new one"); measured.text = @"plain";
    CHECK(measured.stale == 0, "the outgoing string was still in place while text was assigned");

    // font and textColor apply to the whole string.
    UIFont *other = [UIFont fontWithName:@"Other" size:12];
    label.attributedText = Mixed(@"abc");
    label.font = other; label.textColor = [UIColor redColor];
    NSRange run; NSDictionary *attributes = [label.attributedText attributesAtIndex:0 longestEffectiveRange:&run inRange:NSMakeRange(0, 3)];
    CHECK(run.length == 3 && [attributes objectForKey:@"NSFont"] == other && [attributes objectForKey:@"NSColor"] == [UIColor redColor], "%@", label.attributedText);

    // numberOfLines and lineBreakMode.
    label = [UILabel new];
    label.attributedText = Mixed(@"hello wide world");
    EXPECT(Draw(label, 100, 20), @"hello wid\u2026@0,15");
    label.lineBreakMode = NSLineBreakByTruncatingMiddle; EXPECT(Draw(label, 100, 20), @"hello\u2026orld@0,15");
    label.lineBreakMode = NSLineBreakByTruncatingHead; EXPECT(Draw(label, 100, 20), @"\u2026ide world@0,15");
    label.lineBreakMode = NSLineBreakByWordWrapping; EXPECT(Draw(label, 100, 20), @"hello wide@0,15");
    label.lineBreakMode = NSLineBreakByClipping; EXPECT(Draw(label, 100, 20), @"hello wide world@0,15");
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    CHECK(NSEqualSizes([label sizeThatFits:CGSizeMake(100, 1000)], CGSizeMake(160, 20)));
    label.numberOfLines = 2; EXPECT(Draw(label, 60, 40), @"hello@0,15|wide \u2026@0,35");
    CHECK(NSEqualSizes([label sizeThatFits:CGSizeMake(60, 1000)], CGSizeMake(50, 40)));
    label.numberOfLines = 0; EXPECT(Draw(label, 60, 60), @"hello@0,15|wide@0,35|world@0,55");
    CHECK(NSEqualSizes([label sizeThatFits:CGSizeMake(60, 1000)], CGSizeMake(50, 60)));

    // A cut between paragraphs: the next one must not run on into the last visible line.
    UILabel *paragraphs = [UILabel new];
    paragraphs.attributedText = Mixed(@"Title\nSubtitle");
    EXPECT(Draw(paragraphs, 200, 20), @"Title\u2026@0,15");
    EXPECT(Draw(paragraphs, 50, 20), @"Title@0,15");        // its measured width, with no room for an ellipsis
    paragraphs.lineBreakMode = NSLineBreakByClipping; EXPECT(Draw(paragraphs, 200, 20), @"Title@0,15");
    paragraphs.lineBreakMode = NSLineBreakByTruncatingTail;
    paragraphs.attributedText = Mixed(@"a long title\nSubtitle"); EXPECT(Draw(paragraphs, 80, 20), @"a long \u2026@0,15");
    paragraphs.attributedText = Mixed(@"\nSubtitle"); EXPECT(Draw(paragraphs, 200, 20), @"@0,15");
    paragraphs.attributedText = Mixed(@"Title\n"); EXPECT(Draw(paragraphs, 200, 20), @"Title@0,15");

    // textAlignment, for whole lines, the truncated line and shorter lines alike.
    label.textAlignment = NSTextAlignmentCenter; EXPECT(Draw(label, 60, 60), @"hello@5,15|wide@10,35|world@5,55");
    CHECK(NSEqualSizes([label sizeThatFits:CGSizeMake(60, 1000)], CGSizeMake(50, 60)));
    label.textAlignment = NSTextAlignmentRight; EXPECT(Draw(label, 60, 60), @"hello@10,15|wide@20,35|world@10,55");
    label.numberOfLines = 1; EXPECT(Draw(label, 105, 20), @"hello wid\u2026@5,15");
    label.attributedText = Mixed(@"ab"); EXPECT(Draw(label, 100, 20), @"ab@80,15");

    // A CoreText paragraph style in the string wins over the label's alignment.
    CTTextAlignment center = kCTCenterTextAlignment;
    CTParagraphStyleSetting setting = { kCTParagraphStyleSpecifierAlignment, sizeof center, &center };
    CTParagraphStyleRef style = CTParagraphStyleCreate(&setting, 1);
    NSMutableAttributedString *styled = [Mixed(@"ab") mutableCopy];
    [styled addAttribute:@"NSParagraphStyle" value:(__bridge id)style range:NSMakeRange(0, 2)];
    CFRelease(style);
    label.attributedText = styled; EXPECT(Draw(label, 100, 20), @"ab@40,15");
    FINISH("label attributed text");
} }
