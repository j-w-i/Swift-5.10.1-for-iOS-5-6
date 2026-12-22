// Host-side behaviour tests for the *same* bounded parser built into the runtime.
#import "UICVisualFormat.h"
@interface UICProbeView : NSObject
@property(nonatomic, strong) id superview;
@end
@implementation UICProbeView @end
id UICMakeConstraint(id first, NSInteger attribute, NSInteger relation, id second, NSInteger secondAttribute, CGFloat multiplier, CGFloat constant) {
    return [@{@"first": first, @"attribute": @(attribute), @"relation": @(relation),
              @"second": second ?: [NSNull null], @"secondAttribute": @(secondAttribute),
              @"multiplier": @(multiplier), @"constant": @(constant)} mutableCopy];
}
@interface UICProbeGuide : NSObject
@property(nonatomic, strong) id owningView;
@end
@implementation UICProbeGuide @end
/// "first.attribute relation second.attribute + constant @ priority" with N for the container and views by name.
static NSString *describe(NSDictionary *constraint, NSDictionary *views, id container) {
    NSString *(^name)(NSString *) = ^NSString *(NSString *key) {
        id item = [constraint objectForKey:key];
        if (item == container) return @"|";
        return item == [NSNull null] ? @"-" : [[views allKeysForObject:item] objectAtIndex:0];
    };
    return [NSString stringWithFormat:@"%@.%@ %@ %@.%@ %g@%g", name(@"first"), [constraint objectForKey:@"attribute"],
            [constraint objectForKey:@"relation"], name(@"second"), [constraint objectForKey:@"secondAttribute"],
            [[constraint objectForKey:@"constant"] doubleValue], [[constraint objectForKey:@"priority"] ?: @1000 doubleValue]];
}
static void require(BOOL condition, NSString *message) { if (!condition) [NSException raise:@"TestFailure" format:@"%@", message]; }
int main(void) { @autoreleasepool {
    UICProbeView *container = [UICProbeView new], *view = [UICProbeView new], *other = [UICProbeView new];
    view.superview = container; other.superview = container;
    NSDictionary *views = @{ @"view": view, @"previousView": other, @"other": other };
    NSDictionary *metrics = @{ @"firstMargin": @7, @"lastMargin": @9, @"gap": @12, @"priority": @750 };
    // Literal OAStackView format families (both axis choices and spacing relations).
    for (NSString *axis in @[@"H", @"V"]) {
        NSArray *formats = @[[axis stringByAppendingString:@":[view]-(lastMargin)-|"],
                             [axis stringByAppendingString:@":|-(firstMargin)-[view]"],
                             [axis stringByAppendingString:@":[previousView]-(==12.000000)-[view]"],
                             [axis stringByAppendingString:@":[previousView]-(>=12.000000)-[view]"],
                             [axis stringByAppendingString:@":|-(==firstMargin)-[view]-(>=lastMargin)-|"]];
        for (NSString *format in formats) require([UICConstraintsWithVisualFormat(format, 0, metrics, views) count] > 0, format);
    }
    NSArray *constraints = UICConstraintsWithVisualFormat(@"H:|-(gap@priority)-[view(>=40@750)]-[other(==view)]-|", 1u << 10, metrics, views);
    require([constraints count] == 6, @"size+chain+alignment constraint count");
    NSDictionary *size = [constraints objectAtIndex:0];
    require([[size objectForKey:@"attribute"] integerValue] == 7 && [[size objectForKey:@"relation"] integerValue] == 1, @"width inequality");
    require([[size objectForKey:@"constant"] doubleValue] == 40 && [[size objectForKey:@"priority"] floatValue] == 750, @"constant and priority");
    NSDictionary *gap = [constraints objectAtIndex:2];
    require([[gap objectForKey:@"constant"] doubleValue] == 12 && [[gap objectForKey:@"priority"] floatValue] == 750, @"metric spacing priority");
    require([[gap objectForKey:@"attribute"] integerValue] == 5, @"leading-to-trailing default");
    require([UICConstraintsWithVisualFormat(@"H:[view]-[other]", 1u << 11, nil, views) count] == 2, @"baseline alignment option");
    require([UICConstraintsWithVisualFormat(@"V:[view][other]", (1u << 1) | (1u << 2), nil, views) count] == 3, @"left/right alignment options");
    NSArray *unsupported = @[@"H:[view(other*2)]", @"H:[view]-?-[other]", @"H:|[missing]|", @"H:[view(40@0)]", @"H:[view]-", @"H:[view]-(4-[other]", @"H:||", @"H:|-|[view]", @""];
    for (NSString *format in unsupported) {
        BOOL rejected = NO;
        @try { UICConstraintsWithVisualFormat(format, 0, metrics, views); }
        @catch (NSException *error) { rejected = [error.name isEqual:NSInvalidArgumentException] && [error.reason rangeOfString:format].location != NSNotFound; }
        require(rejected, [@"unsupported format not clearly rejected: " stringByAppendingString:format]);
    }
    // Forms from the visual format grammar in Apple's Auto Layout Guide, with the exact constraints.
    NSDictionary *named = @{ @"view": view, @"other": other };
    NSArray *expectations = @[
        @[@"[view]-[other]", @0, @[@"other.5 0 view.6 8@1000"]],                    // the orientation defaults to H
        @[@"[view][other]", @0, @[@"other.5 0 view.6 0@1000"]],
        @[@"[view(>=70,<=100)]", @0, @[@"view.7 1 -.0 70@1000", @"view.7 -1 -.0 100@1000"]],
        @[@"V:[view(==other,>=44@250)]", @0, @[@"view.8 0 other.8 0@1000", @"view.8 1 -.0 44@250"]],
        @[@"[view]-(>=5,==9@priority)-[other]", @0, @[@"other.5 1 view.6 5@1000", @"other.5 0 view.6 9@750"]],
        @[@"H:|-[view]-|", @0, @[@"view.5 0 |.17 0@1000", @"|.18 0 view.6 0@1000"]],  // the superview's layoutMargins
        @[@"V:|-[view]-|", @0, @[@"view.3 0 |.15 0@1000", @"|.16 0 view.4 0@1000"]],
        @[@"H:|-[view]-|", @(2u << 16), @[@"view.2 0 |.14 0@1000", @"|.13 0 view.1 0@1000"]],
        @[@"H:|-8-[view]|", @0, @[@"view.5 0 |.5 8@1000", @"|.6 0 view.6 0@1000"]],
        @[@"H:[view]-[other]", @(1u << 12), @[@"other.5 0 view.6 8@1000", @"other.12 0 view.12 0@1000"]],
    ];
    for (NSArray *expectation in expectations) {
        NSString *format = [expectation objectAtIndex:0];
        NSMutableArray *actual = [NSMutableArray array];
        for (NSDictionary *constraint in UICConstraintsWithVisualFormat(format, [[expectation objectAtIndex:1] unsignedIntegerValue], metrics, named))
            [actual addObject:describe(constraint, named, container)];
        require([actual isEqual:[expectation objectAtIndex:2]], [NSString stringWithFormat:@"%@: %@", format, actual]);
    }
    UICProbeGuide *guide = [UICProbeGuide new];
    guide.owningView = container;
    require([UICConstraintsWithVisualFormat(@"V:|[guide]|", 0, nil, @{ @"guide": guide }) count] == 2, @"a layout guide's container is its owning view");
    // UIKit's messages: the problem, the format, and a caret where the parser stopped.
    UICProbeView *orphan = [UICProbeView new];
    NSArray *failures = @[
        @[@"H:|[label]|", @0, @"Unable to parse constraint format: \nlabel is not a key in the views dictionary. \nH:|[label]| \n         ^"],
        @[@"H:|[orphan]", @0, @"Unable to parse constraint format: \nUnable to interpret '|' character, because the related view doesn't have a superview \nH:|[orphan] \n^"],
        @[@"H:[orphan]", @(1u << 5), @"Options mask required views to be aligned on a horizontal edge, which is not allowed for layout that is also horizontal."],
        @[@"V:[orphan]", @(1u << 12), @"Options mask required views to be aligned on a vertical edge, which is not allowed for layout that is also vertical."],
    ];
    for (NSArray *failure in failures) {
        NSString *reason = nil;
        @try { UICConstraintsWithVisualFormat([failure objectAtIndex:0], [[failure objectAtIndex:1] unsignedIntegerValue], nil, @{ @"orphan": orphan }); }
        @catch (NSException *error) { reason = error.reason; }
        require([reason rangeOfString:[failure objectAtIndex:2]].location != NSNotFound, [NSString stringWithFormat:@"message for %@: %@", [failure objectAtIndex:0], reason]);
    }
    puts("PASS: OAStackView VFL families, metrics/priorities/relations/alignment, documented grammar, UIKit messages and unsupported-format exceptions");
} return 0; }
