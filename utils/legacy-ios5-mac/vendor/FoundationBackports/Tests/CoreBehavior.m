// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
//
// Fixed expectations for the Core fallbacks. Needs no native NSURLComponents or NSISO8601DateFormatter, so it runs
// with any Objective-C Foundation. Build with FBP_FORCE_TEST_RUNTIME=1; run-linux-tests.sh does.
#import "../Core/FoundationBackportsCore.h"
#include <stdio.h>

static NSUInteger checks, failures;
static void Check(BOOL ok, NSString *label) {
    checks++;
    if (!ok) { failures++; fprintf(stderr, "FAIL %s\n", label.UTF8String); }
}
static void CheckEqual(id actual, id expected, NSString *label) {
    BOOL ok = actual == expected || [actual isEqual:expected];
    Check(ok, [NSString stringWithFormat:@"%@: got %@, expected %@", label, actual, expected]);
}
static BOOL Raises(void (^block)(void)) {
    @try { block(); } @catch (NSException *e) { return [e.name isEqual:NSInvalidArgumentException]; }
    return NO;
}
static FBPURLComponents *URL(NSString *string) { return [FBPURLComponents componentsWithString:string]; }
static FBPURLQueryItem *Item(NSString *name, NSString *value) { return [FBPURLQueryItem queryItemWithName:name value:value]; }

static void CheckRange(NSRange range, NSString *string, NSString *part, NSString *label) {
    if (!part) { Check(range.location == NSNotFound && range.length == 0, [label stringByAppendingString:@" absent"]); return; }
    Check(range.location != NSNotFound && NSMaxRange(range) <= string.length, [label stringByAppendingString:@" in bounds"]);
    if (range.location != NSNotFound) CheckEqual([string substringWithRange:range], part, label);
}

static void RangeTests(void) {
    FBPURLComponents *c = URL(@"https://us%20er:pw@host.example:8080/a/b?q=1#frag");
    NSString *s = c.string;
    CheckRange(c.rangeOfScheme, s, @"https", @"range scheme");
    CheckRange(c.rangeOfUser, s, @"us%20er", @"range user");
    CheckRange(c.rangeOfPassword, s, @"pw", @"range password");
    CheckRange(c.rangeOfHost, s, @"host.example", @"range host");
    CheckRange(c.rangeOfPort, s, @"8080", @"range port");
    CheckRange(c.rangeOfPath, s, @"/a/b", @"range path");
    CheckRange(c.rangeOfQuery, s, @"q=1", @"range query");
    CheckRange(c.rangeOfFragment, s, @"frag", @"range fragment");

    // The SDK header's example: every component but the port present and empty.
    c = URL(@"scheme://:@/?#");
    Check(NSEqualRanges(c.rangeOfUser, NSMakeRange(9, 0)), @"empty user range");
    Check(NSEqualRanges(c.rangeOfPassword, NSMakeRange(10, 0)), @"empty password range");
    Check(NSEqualRanges(c.rangeOfHost, NSMakeRange(11, 0)), @"empty host range");
    Check(NSEqualRanges(c.rangeOfQuery, NSMakeRange(13, 0)), @"empty query range");
    Check(NSEqualRanges(c.rangeOfFragment, NSMakeRange(14, 0)), @"empty fragment range");
    CheckRange(c.rangeOfPort, c.string, nil, @"range port");

    c = URL(@"");
    Check(NSEqualRanges(c.rangeOfPath, NSMakeRange(0, 0)), @"empty URL has an empty path");
    CheckRange(c.rangeOfHost, c.string, nil, @"range host");

    c = URL(@"http://host");
    c.path = @"relative";
    CheckEqual(c.string, nil, @"relative path after an authority");
    CheckRange(c.rangeOfScheme, nil, nil, @"range with no string");
}

static void EncodedQueryItemTests(void) {
    FBPURLComponents *c = URL(@"http://h/?a%26=b%3D&&=x&n=1=2");
    NSArray *expected = @[Item(@"a%26", @"b%3D"), Item(@"", nil), Item(@"", @"x"), Item(@"n", @"1=2")];
    CheckEqual(c.percentEncodedQueryItems, expected, @"encoded items keep escapes");
    CheckEqual([[c.queryItems objectAtIndex:0] name], @"a&", @"queryItems decodes");
    CheckEqual(URL(@"http://h").percentEncodedQueryItems, nil, @"no query");
    CheckEqual(URL(@"http://h?").percentEncodedQueryItems, @[], @"empty query");

    c.percentEncodedQueryItems = @[Item(@"x%20", @"a=b+c"), Item(@"flag", nil), Item(@"empty", @"")];
    CheckEqual(c.percentEncodedQuery, @"x%20=a=b+c&flag&empty=", @"set encoded items");
    for (FBPURLQueryItem *bad in @[Item(@"a&b", nil), Item(@"a=b", nil), Item(@"a b", nil), Item(@"a", @"%4"), Item(@"a", @"b c"), Item(@"a", @"#")])
        Check(Raises(^{ c.percentEncodedQueryItems = @[bad]; }), [NSString stringWithFormat:@"raises for %@", bad]);
    CheckEqual(c.percentEncodedQuery, @"x%20=a=b+c&flag&empty=", @"unchanged after raising");
    c.percentEncodedQueryItems = @[];
    CheckEqual(c.string, @"http://h/?", @"empty items");
    c.percentEncodedQueryItems = nil;
    CheckEqual(c.string, @"http://h/", @"nil items");
}

static void SetterTests(void) {
    FBPURLComponents *c = [FBPURLComponents new];
    c.password = @"p:w";
    CheckEqual(c.percentEncodedPassword, @"p%3Aw", @"password escapes ':'");
    CheckEqual(c.percentEncodedUser, @"", @"a password implies a user");
    CheckEqual(c.percentEncodedHost, @"", @"a password implies a host");
    CheckEqual(c.string, @"//:p%3Aw@", @"password without a user is kept");
    CheckEqual(URL(@"http://u:p:q@h").percentEncodedPassword, @"p:q", @"':' in a parsed password");

    for (NSArray *pair in @[@[@"[::1]", @"[::1]"], @[@"[fe80::1%en0]", @"[fe80::1%25en0]"], @[@"::1", @"%3A%3A1"],
                            @[@"a[b]", @"a%5Bb%5D"], @[@"a b", @"a%20b"], @[@"a.example", @"a.example"]]) {
        c = [FBPURLComponents new];
        c.host = [pair objectAtIndex:0];
        CheckEqual(c.percentEncodedHost, [pair objectAtIndex:1], @"host setter");
        CheckEqual(c.host, [pair objectAtIndex:0], @"host round trip");
    }
    c = [FBPURLComponents new];
    c.path = @"a:b/c:d e";
    CheckEqual(c.string, @"a%3Ab/c:d%20e", @"a ':' in the first segment cannot end a scheme");
    c.path = @"/a:b";
    CheckEqual(c.string, @"/a:b", @"a ':' after a slash is plain");
    c.path = nil;
    CheckEqual(c.path, @"", @"a path is never absent");
    CheckEqual(URL(@"http://h/a:b").percentEncodedPath, @"/a:b", @"a ':' already in a URL stays");
    Check(Raises(^{ [FBPURLComponents new].percentEncodedPath = @"/%zz"; }), @"bad escape raises");
    Check(Raises(^{ [FBPURLComponents new].percentEncodedUser = @"a b"; }), @"unescaped character raises");
    Check(Raises(^{ [FBPURLComponents new].port = @(-1); }), @"negative port raises");
    Check(Raises(^{ [FBPURLComponents new].scheme = @"1x"; }), @"bad scheme raises");
}

static void InternationalHostTests(void) {
    for (NSArray *pair in @[@[@"☃.net", @"xn--n3h.net"], @[@"München.DE", @"xn--mnchen-3ya.de"], @[@"例え。テスト", @"xn--r8jz45g.xn--zckzah"],
                            @[@"straße.de", @"xn--strae-oqa.de"], @[@"a.\U00010437", @"a.xn--wj8c"]]) {
        FBPURLComponents *c = URL([NSString stringWithFormat:@"https://%@/p", [pair objectAtIndex:0]]);
        NSString *expected = [NSString stringWithFormat:@"https://%@/p", [pair objectAtIndex:1]];
        CheckEqual(c.string, expected, @"international host");
        CheckEqual(c.host, [pair objectAtIndex:0], @"host stays readable");
        CheckRange(c.rangeOfHost, c.string, [pair objectAtIndex:1], @"range of international host");
        CheckEqual(c.URL.absoluteString, expected, @"URL is created");
    }
    // Not a host name: the escapes stay, so the decoded '/' cannot move the path.
    CheckEqual(URL(@"http://%E2%98%83%2Fx/p").string, @"http://%E2%98%83%2Fx/p", @"reserved character in a Unicode host");
}

static void DescriptionTests(void) {
    NSString *item = [Item(@"n", nil) description], *components = [URL(@"http://h/p?q") description];
    Check([item hasPrefix:@"<NSURLQueryItem 0x"] && [item hasSuffix:@"> {name = n, value = (null)}"], item);
    Check([components hasPrefix:@"<NSURLComponents 0x"] &&
          [components hasSuffix:@"> {scheme = http, user = (null), password = (null), host = h, port = (null), "
                                @"path = /p, query = q, fragment = (null)}"], components);
}

static void ISOTests(void) {
    FBPISO8601DateFormatter *f = [FBPISO8601DateFormatter new];
    NSDate *leapDay = [NSDate dateWithTimeIntervalSince1970:1709251199.125];  // 2024-02-29T23:59:59.125Z, a Thursday
    const struct { NSUInteger options; NSString *__unsafe_unretained string; } layouts[] = {
        { FBPISOInternetDateTime, @"2024-02-29T23:59:59Z" },
        { FBPISOInternetDateTime | FBPISOWeek, @"2024-02-29T23:59:59Z" },
        { FBPISOInternetDateTime | FBPISOFraction, @"2024-02-29T23:59:59.125Z" },
        { FBPISOYear | FBPISOWeek | FBPISODay | FBPISODash, @"2024-W09-04" },
        { FBPISOYear | FBPISOWeek | FBPISODay, @"2024W0904" },
        { FBPISOYear | FBPISOWeek | FBPISODash, @"2024-W09" },
        { FBPISOYear | FBPISODay | FBPISODash, @"2024-060" },
        { FBPISOMonth | FBPISODay | FBPISODash, @"02-29" },
        { FBPISOTime | FBPISOColon, @"23:59:59" },
        { FBPISOYear | FBPISOTime | FBPISOTimeZone, @"2024T235959Z" },
    };
    for (size_t i = 0; i < sizeof(layouts) / sizeof(layouts[0]); i++) {
        f.formatOptions = layouts[i].options;
        CheckEqual([f stringFromDate:leapDay], layouts[i].string, @"ISO layout");
    }

    // Week-year edges, then the parse of the same string.
    f.formatOptions = FBPISOYear | FBPISOWeek | FBPISODay | FBPISODash;
    for (NSArray *pair in @[@[@1609459200, @"2020-W53-05"], @[@1609718400, @"2021-W01-01"], @[@1230681600, @"2009-W01-03"],
                            @[@1262476800, @"2009-W53-07"], @[@1704067200, @"2024-W01-01"], @[@1735516800, @"2025-W01-01"]]) {
        NSDate *date = [NSDate dateWithTimeIntervalSince1970:[[pair objectAtIndex:0] doubleValue]];
        CheckEqual([f stringFromDate:date], [pair objectAtIndex:1], @"ISO week");
        CheckEqual([f dateFromString:[pair objectAtIndex:1]], date, @"ISO week parse");
    }

    f.formatOptions = FBPISOInternetDateTime;
    for (NSArray *pair in @[@[@"2024-02-30T00:00:00Z", @1709251200], @[@"2024-02-28T24:00:00Z", @1709164800],
                            @[@"2024-02-29T05:30:00+0530", @1709164800], @[@"2024-02-29T05:30:15+05:30:15", @1709164800],
                            @[@"2024-02-28T16:00:00-08", @1709164800], @[@"2024-02-29T00:00:00 utc", @1709164800],
                            @[@"1500-03-01T00:00:00Z", @(-14826672000)], @[@"2024-02-29T00:00:00Ztail", @1709164800]])
        CheckEqual([f dateFromString:[pair objectAtIndex:0]],
                   [NSDate dateWithTimeIntervalSince1970:[[pair objectAtIndex:1] doubleValue]], [pair objectAtIndex:0]);
    for (NSString *bad in @[@"", @"2024-13-01T00:00:00Z", @"2024-02-32T00:00:00Z", @"2024-02-29T25:00:00Z", @"2024-02-29T00:60:00Z",
                            @"2024-02-29T00:00:60Z", @"2024-02-29T00:00:00", @"2024-02-29t00:00:00Z", @"2024-02-29 00:00:00Z",
                            @"2024-02-29T00:00:00.5Z", @"2024-02-29T00:00:00PST", @"20240229T000000Z", @"not a date"])
        CheckEqual([f dateFromString:bad], nil, bad);

    f.formatOptions = FBPISOTime | FBPISOColon;
    CheckEqual([f dateFromString:@"00:00:01"], [NSDate dateWithTimeIntervalSince1970:946684801], @"a time alone is on 2000-01-01");

    // Milliseconds round, and carry into the next second.
    f.formatOptions = FBPISOInternetDateTime | FBPISOFraction;
    CheckEqual([f stringFromDate:[NSDate dateWithTimeIntervalSince1970:0.9996]], @"1970-01-01T00:00:01.000Z", @"fraction rounds");
    CheckEqual([f stringFromDate:[NSDate dateWithTimeIntervalSince1970:-0.25]], @"1969-12-31T23:59:59.750Z", @"before 1970");

    f.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:19800];
    f.timeZone = nil;
    CheckEqual(f.timeZone, [NSTimeZone timeZoneForSecondsFromGMT:0], @"nil time zone resets to GMT");

    // Wall-clock times with no zone field: the skipped hour moves forward, the repeated hour is the later one.
    f.timeZone = [NSTimeZone timeZoneWithName:@"America/New_York"];
    f.formatOptions = FBPISOFullDate | FBPISOTime | FBPISOColon;
    CheckEqual([f dateFromString:@"2024-03-10T02:30:00"], [NSDate dateWithTimeIntervalSince1970:1710055800], @"skipped time");
    CheckEqual([f dateFromString:@"2024-11-03T01:30:00"], [NSDate dateWithTimeIntervalSince1970:1730615400], @"repeated time");
}

int main(void) {
    @autoreleasepool {
        RangeTests();
        EncodedQueryItemTests();
        SetterTests();
        InternationalHostTests();
        DescriptionTests();
        ISOTests();
        printf("Core behavior: %lu checks, %lu failures\n", (unsigned long)checks, (unsigned long)failures);
    }
    return failures ? 1 : 0;
}
