// Author-owned parser for Apple's documented visual format grammar. See THIRD-PARTY-NOTICES.md.
#import "UICVisualFormat.h"
@protocol UICVFLView
- (id)superview;
- (id)owningView;
@end
// UIKit's wording: the problem, the format, and a caret under the position the parser had reached.
static void UICVFLFail(NSString *format, NSUInteger position, NSString *reason) {
    NSString *caret = [@"" stringByPaddingToLength:position withString:@" " startingAtIndex:0];
    [NSException raise:NSInvalidArgumentException format:@"Unable to parse constraint format: \n%@ \n%@ \n%@^", reason, format, caret];
}
static double UICVFLNumber(NSString *raw, NSString *format, NSUInteger position, NSDictionary *metrics) {
    NSNumber *metric = [metrics objectForKey:raw];
    if (metric) return [metric doubleValue];
    double value = 0;
    NSScanner *scanner = [NSScanner scannerWithString:raw];
    if (![scanner scanDouble:&value] || ![scanner isAtEnd])
        UICVFLFail(format, position, [NSString stringWithFormat:@"Expected a number, or a name from the metrics dictionary, instead of '%@'.", raw]);
    return value;
}
/// One predicate: (<relation>)?(<number, metric or view>)(@<priority>)?
static NSDictionary *UICVFLPredicate(NSString *text, NSString *format, NSUInteger position, NSDictionary *metrics, NSDictionary *views) {
    NSInteger relation = 0;
    if ([text hasPrefix:@">="]) { relation = 1; text = [text substringFromIndex:2]; }
    else if ([text hasPrefix:@"<="]) { relation = -1; text = [text substringFromIndex:2]; }
    else if ([text hasPrefix:@"=="]) text = [text substringFromIndex:2];
    NSArray *parts = [text componentsSeparatedByString:@"@"];
    if ([parts count] > 2) UICVFLFail(format, position, @"A predicate can have only one priority.");
    double priority = 1000;
    if ([parts count] == 2) {
        priority = UICVFLNumber([parts objectAtIndex:1], format, position, metrics);
        if (priority <= 0 || priority > 1000) UICVFLFail(format, position, @"A priority must be greater than 0 and at most 1000.");
    }
    NSString *raw = [parts objectAtIndex:0];
    id other = [metrics objectForKey:raw] ? nil : [views objectForKey:raw];
    double value = other ? 0 : UICVFLNumber(raw, format, position, metrics);
    return @{ @"relation": @(relation), @"priority": @((float)priority), @"value": @(value), @"other": other ?: [NSNull null] };
}
/// A comma-separated predicate list. `views` is nil where a view name is not allowed (spacing).
static NSArray *UICVFLPredicates(NSString *text, NSString *format, NSUInteger position, NSDictionary *metrics, NSDictionary *views) {
    NSMutableArray *result = [NSMutableArray array];
    for (NSString *part in [text componentsSeparatedByString:@","])
        [result addObject:UICVFLPredicate(part, format, position, metrics, views)];
    return result;
}
static id UICVFLSuperview(id view) {
    if ([view respondsToSelector:@selector(superview)]) return [(id<UICVFLView>)view superview];
    return [view respondsToSelector:@selector(owningView)] ? [(id<UICVFLView>)view owningView] : nil;   // layout guide
}
static id UICVFLConstraint(id first, NSInteger firstAttribute, id second, NSInteger secondAttribute, NSDictionary *predicate) {
    id other = [predicate objectForKey:@"other"];
    if (other != [NSNull null]) second = other;
    id result = UICMakeConstraint(first, firstAttribute, [[predicate objectForKey:@"relation"] integerValue], second,
                                 second ? secondAttribute : 0, 1, [[predicate objectForKey:@"value"] doubleValue]);
    [result setValue:[predicate objectForKey:@"priority"] forKey:@"priority"];
    return result;
}
NSArray *UICConstraintsWithVisualFormat(NSString *format, NSUInteger options, NSDictionary *metrics, NSDictionary *views) {
    if (![format isKindOfClass:[NSString class]]) UICVFLFail(format, 0, @"The format must be a string.");
    NSString *text = [[format componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsJoinedByString:@""];
    if ([text length] != [format length]) format = text;     // positions are reported in the text that is parsed
    BOOL vertical = [text hasPrefix:@"V:"], horizontal = !vertical;
    NSUInteger cursor = vertical || [text hasPrefix:@"H:"] ? 2 : 0;      // the orientation is optional: horizontal
    // Alignment bits are 1 << attribute, left (1) to first baseline (12); bits 16 and 17 are the direction.
    const NSUInteger directionMask = 3u << 16, alignmentMask = 0x1ffe;
    NSUInteger direction = options & directionMask;
    if (direction == directionMask || options & ~(directionMask | alignmentMask)) UICVFLFail(format, 0, @"Unsupported format options.");
    NSInteger nearAttribute = horizontal ? (direction == 0 ? 5 : direction == (2u << 16) ? 2 : 1) : 3;
    NSInteger farAttribute = horizontal ? (direction == 0 ? 6 : direction == (2u << 16) ? 1 : 2) : 4;
    NSInteger sizeAttribute = horizontal ? 7 : 8;
    const NSInteger marginOffset = 12;                       // left (1) -> leftMargin (13), and so on
    // The chain: views (NSNull for the container) and the gaps between them. A gap is a list of predicates, or
    // NSNull for the standard spacing a lone "-" stands for.
    NSMutableArray *nodes = [NSMutableArray array], *gaps = [NSMutableArray array], *result = [NSMutableArray array];
    BOOL expectNode = YES;
    while (cursor < [text length]) {
        unichar character = [text characterAtIndex:cursor];
        NSRange rest = NSMakeRange(cursor + 1, [text length] - cursor - 1);
        if (expectNode) {
            if (character == '|') { [nodes addObject:[NSNull null]]; cursor++; }
            else if (character == '[') {
                NSRange close = [text rangeOfString:@"]" options:0 range:rest];
                if (close.location == NSNotFound) UICVFLFail(format, cursor, @"Expected a ']' after the view.");
                NSString *body = [text substringWithRange:NSMakeRange(cursor + 1, close.location - cursor - 1)];
                NSRange opening = [body rangeOfString:@"("];
                NSString *name = opening.location == NSNotFound ? body : [body substringToIndex:opening.location];
                id view = [views objectForKey:name];
                if (!view) UICVFLFail(format, cursor + 1 + [name length], [name stringByAppendingString:@" is not a key in the views dictionary."]);
                [nodes addObject:view];
                if (opening.location != NSNotFound) {
                    if (![body hasSuffix:@")"]) UICVFLFail(format, close.location, @"Expected a ')' after the size.");
                    NSString *raw = [body substringWithRange:NSMakeRange(opening.location + 1, [body length] - opening.location - 2)];
                    for (NSDictionary *predicate in UICVFLPredicates(raw, format, cursor + 2 + opening.location, metrics, views))
                        [result addObject:UICVFLConstraint(view, sizeAttribute, nil, sizeAttribute, predicate)];
                }
                cursor = close.location + 1;
            } else UICVFLFail(format, cursor, @"Expected a view, or '|' for the superview.");
        } else if (character != '-') {
            [gaps addObject:UICVFLPredicates(@"0", format, cursor, nil, nil)];
        } else {
            unichar next = ++cursor < [text length] ? [text characterAtIndex:cursor] : 0;
            if (next == '[' || next == '|') [gaps addObject:[NSNull null]];
            else {
                BOOL list = next == '(';
                if (list) cursor++;
                NSRange close = [text rangeOfString:list ? @")-" : @"-" options:0 range:NSMakeRange(cursor, [text length] - cursor)];
                if (close.location == NSNotFound) UICVFLFail(format, cursor, @"Expected a '-' after the spacing.");
                NSString *raw = [text substringWithRange:NSMakeRange(cursor, close.location - cursor)];
                [gaps addObject:UICVFLPredicates(raw, format, cursor, metrics, nil)];
                cursor = NSMaxRange(close);
            }
        }
        expectNode = !expectNode;
    }
    if (expectNode) UICVFLFail(format, cursor, @"Expected a view.");
    id container = nil;
    NSMutableArray *chained = [NSMutableArray array];
    for (id view in nodes) if (view != [NSNull null]) {
        id candidate = UICVFLSuperview(view);
        if (candidate) { if (container && container != candidate) UICVFLFail(format, cursor, @"The views must share one superview."); container = candidate; }
        [chained addObject:view];
    }
    if (![chained count]) UICVFLFail(format, cursor, @"Expected a view.");
    for (NSUInteger index = 0; index < [gaps count]; index++) {
        id previous = [nodes objectAtIndex:index], next = [nodes objectAtIndex:index + 1], gap = [gaps objectAtIndex:index];
        BOOL start = previous == [NSNull null], end = next == [NSNull null];
        if ((start && index != 0) || (end && index + 2 != [nodes count])) UICVFLFail(format, cursor, @"'|' is allowed only at the ends.");
        if ((start || end) && !container)
            UICVFLFail(format, start ? 0 : cursor, @"Unable to interpret '|' character, because the related view doesn't have a superview");
        NSInteger edge = end ? farAttribute : nearAttribute, previousEdge = start ? nearAttribute : farAttribute;
        if (gap == [NSNull null]) {
            // The standard spacing: 8 between siblings, the container's layoutMargins at its edges.
            if (end) edge += marginOffset;
            if (start) previousEdge += marginOffset;
            gap = UICVFLPredicates(start || end ? @"0" : @"8", format, cursor, nil, nil);
        }
        for (NSDictionary *predicate in gap)
            [result addObject:UICVFLConstraint(end ? container : next, edge, start ? container : previous, previousEdge, predicate)];
    }
    // Aligning along the chain's own axis would contradict it.
    const NSUInteger horizontalEdges = 1u << 1 | 1u << 2 | 1u << 5 | 1u << 6 | 1u << 9;
    if (options & alignmentMask & (horizontal ? horizontalEdges : ~horizontalEdges))
        UICVFLFail(format, cursor, horizontal ?
            @"Options mask required views to be aligned on a horizontal edge, which is not allowed for layout that is also horizontal." :
            @"Options mask required views to be aligned on a vertical edge, which is not allowed for layout that is also vertical.");
    for (NSInteger attribute = 1; attribute <= 12; attribute++) if (options & (1u << attribute)) {
        id first = [chained objectAtIndex:0];
        for (NSUInteger index = 1; index < [chained count]; index++)
            [result addObject:UICMakeConstraint([chained objectAtIndex:index], attribute, 0, first, attribute, 1, 0)];
    }
    return result;
}
