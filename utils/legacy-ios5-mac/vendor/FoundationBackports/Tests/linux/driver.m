// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
//
// Answers compare.py's questions with the backport. oracle.swift answers the same ones with corelibs Foundation.
#import "../../Core/FoundationBackportsCore.h"
#include <stdio.h>
#include <stdlib.h>

static NSString *Unescape(NSString *text) {
    NSMutableData *bytes = [NSMutableData data];
    for (const char *c = text.UTF8String; *c; c++) {
        unsigned byte = (unsigned char)*c;
        if (byte == '\\') { sscanf(c + 1, "%2x", &byte); c += 2; }
        [bytes appendBytes:&(unsigned char){ (unsigned char)byte } length:1];
    }
    return [[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding];
}
static NSString *Escape(NSString *text) {
    if (!text) return @"~";
    NSMutableString *output = [NSMutableString stringWithString:@"'"];
    for (const unsigned char *c = (const unsigned char *)text.UTF8String; *c; c++)
        [output appendFormat:*c < 32 || *c > 126 || *c == '\\' ? @"\\%02x" : @"%c", *c];
    [output appendString:@"'"];
    return output;
}
static NSString *Describe(NSArray *items) {
    if (!items) return @"~";
    NSMutableArray *output = [NSMutableArray array];
    for (FBPURLQueryItem *item in items) [output addObject:[NSString stringWithFormat:@"%@=%@", Escape(item.name), Escape(item.value)]];
    return [NSString stringWithFormat:@"[%@]", [output componentsJoinedByString:@","]];
}

static NSString *AnswerURL(NSArray *fields) {
    FBPURLComponents *components = [FBPURLComponents componentsWithString:Unescape([fields objectAtIndex:1])];
    if (!components) return @"nil";
    if (fields.count > 2) {
        NSString *key = [fields objectAtIndex:2], *text = [fields objectAtIndex:3];
        id value = [text isEqual:@"~"] ? nil : Unescape(text);
        if ([key isEqual:@"port"] && value) value = [NSNumber numberWithLongLong:[value longLongValue]];
        if ([key hasSuffix:@"ueryItems"] && value) {
            value = [NSMutableArray array];
            for (NSUInteger i = 4; i < fields.count; i += 2) {
                NSString *itemValue = [fields objectAtIndex:i + 1];
                [value addObject:[FBPURLQueryItem queryItemWithName:Unescape([fields objectAtIndex:i])
                                                             value:[itemValue isEqual:@"~"] ? nil : Unescape(itemValue)]];
            }
        }
        [components setValue:value forKey:key];
    }
    NSMutableArray *output = [NSMutableArray array];
    for (NSString *key in @[@"scheme", @"user", @"password", @"host", @"path", @"query", @"fragment", @"percentEncodedUser",
                            @"percentEncodedPassword", @"percentEncodedHost", @"percentEncodedPath", @"percentEncodedQuery",
                            @"percentEncodedFragment"])
        [output addObject:[NSString stringWithFormat:@"%@=%@", key, Escape([components valueForKey:key])]];
    [output addObject:[NSString stringWithFormat:@"port=%@", components.port ?: @"~"]];
    [output addObject:[@"queryItems=" stringByAppendingString:Describe(components.queryItems)]];
    [output addObject:[@"percentEncodedQueryItems=" stringByAppendingString:Describe(components.percentEncodedQueryItems)]];
    [output addObject:[@"string=" stringByAppendingString:Escape(components.string)]];
    if (components.string) {
        const struct { const char *name; NSRange range; } ranges[] = {
            { "scheme", components.rangeOfScheme }, { "user", components.rangeOfUser },
            { "password", components.rangeOfPassword }, { "host", components.rangeOfHost },
            { "port", components.rangeOfPort }, { "path", components.rangeOfPath },
            { "query", components.rangeOfQuery }, { "fragment", components.rangeOfFragment },
        };
        for (size_t i = 0; i < sizeof(ranges) / sizeof(ranges[0]); i++) {
            NSRange range = ranges[i].range;
            NSString *text = range.location == NSNotFound ? @"-" :
                [NSString stringWithFormat:@"%lu+%lu", (unsigned long)range.location, (unsigned long)range.length];
            [output addObject:[NSString stringWithFormat:@"range.%s=%@", ranges[i].name, text]];
        }
    }
    return [output componentsJoinedByString:@"\t"];
}

static NSString *AnswerISO(NSArray *fields) {
    static FBPISO8601DateFormatter *formatter;
    if (!formatter) formatter = [FBPISO8601DateFormatter new];
    NSString *zone = [fields objectAtIndex:2], *payload = [fields objectAtIndex:3];
    formatter.formatOptions = (NSUInteger)[[fields objectAtIndex:1] integerValue];
    BOOL numeric = [zone rangeOfCharacterFromSet:[NSCharacterSet letterCharacterSet]].location == NSNotFound;
    formatter.timeZone = numeric ? [NSTimeZone timeZoneForSecondsFromGMT:zone.integerValue] : [NSTimeZone timeZoneWithName:zone];
    if ([[fields objectAtIndex:0] isEqual:@"format"])
        return [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:strtod(payload.UTF8String, NULL)]];
    NSDate *date = [formatter dateFromString:payload];
    return date ? [NSString stringWithFormat:@"%.3f", date.timeIntervalSince1970] : @"nil";
}

int main(void) {
    char *line = NULL;
    size_t capacity = 0;
    ssize_t length;
    while ((length = getline(&line, &capacity, stdin)) > 0) @autoreleasepool {
        if (line[length - 1] == '\n') line[length - 1] = 0;
        NSArray *fields = [[NSString stringWithUTF8String:line] componentsSeparatedByString:@"\t"];
        NSString *answer;
        @try { answer = [[fields objectAtIndex:0] isEqual:@"url"] ? AnswerURL(fields) : AnswerISO(fields); }
        @catch (NSException *e) { answer = [@"raised " stringByAppendingString:e.name]; }
        puts(answer.UTF8String);
    }
    free(line);
    return 0;
}
