// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
//
// NSISO8601DateFormatter without ICU. The layouts are fixed, so the calendar arithmetic is done here: iOS 5's ICU
// lacks the X zone patterns, switches to the Julian calendar before 1582 and costs far more per call. Layout choice,
// parsing leniency and zone spellings follow CFDateFormatterCreateISO8601Formatter (swift-corelibs-foundation);
// Tests/run-linux-tests.sh compares the two on generated input.
#import "FoundationBackportsCore.h"
#import <objc/runtime.h>
#include <math.h>

static const int64_t kSecondsPerDay = 86400;
// Parsing starts from 2000-01-01T00:00:00, so components the layout omits take those values.
static const int64_t kDefaultYear = 2000;

// MARK: - Proleptic Gregorian calendar (days count from 1970-01-01)

static int64_t FloorDivide(int64_t value, int64_t divisor) {
    int64_t quotient = value / divisor;
    return value % divisor < 0 ? quotient - 1 : quotient;
}

static int64_t DaysFromCivil(int64_t year, int64_t month, int64_t day) {
    // Count years from March so the leap day is the last day of the year.
    if (month <= 2) year--;
    int64_t era = FloorDivide(year, 400), yearOfEra = year - era * 400;
    int64_t dayOfYear = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1;
    return era * 146097 + yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear - 719468;
}

static void CivilFromDays(int64_t days, int64_t *year, int *month, int *day) {
    days += 719468;
    int64_t era = FloorDivide(days, 146097);
    int32_t dayOfEra = (int32_t)(days - era * 146097);
    int32_t yearOfEra = (dayOfEra - dayOfEra / 1460 + dayOfEra / 36524 - dayOfEra / 146096) / 365;
    int32_t dayOfYear = dayOfEra - (365 * yearOfEra + yearOfEra / 4 - yearOfEra / 100);
    int32_t monthFromMarch = (5 * dayOfYear + 2) / 153;
    *day = dayOfYear - (153 * monthFromMarch + 2) / 5 + 1;
    *month = monthFromMarch + (monthFromMarch < 10 ? 3 : -9);
    *year = yearOfEra + era * 400 + (*month <= 2);
}

/// 0 = Monday ... 6 = Sunday.
static int WeekdayFromDays(int64_t days) {
    return (int)(days + 3 - FloorDivide(days + 3, 7) * 7);
}

/// The Monday of ISO week 1, the week that contains 4 January.
static int64_t FirstWeekStart(int64_t weekYear) {
    int64_t january4 = DaysFromCivil(weekYear, 1, 4);
    return january4 - WeekdayFromDays(january4);
}

// MARK: - Layout

typedef struct {
    BOOL year, month, week, day, time, fraction, zone;
    BOOL dash, colon, zoneColon, space;
} Layout;

static Layout LayoutFromOptions(FBPISO8601DateFormatOptions options) {
    Layout layout = {
        .year = (options & FBPISOYear) != 0, .month = (options & FBPISOMonth) != 0,
        .week = (options & FBPISOWeek) != 0, .day = (options & FBPISODay) != 0,
        .time = (options & FBPISOTime) != 0, .zone = (options & FBPISOTimeZone) != 0,
        .fraction = (options & FBPISOTime) && (options & FBPISOFraction),
        .dash = (options & FBPISODash) != 0, .colon = (options & FBPISOColon) != 0,
        .zoneColon = (options & FBPISOTZColon) != 0, .space = (options & FBPISOSpace) != 0,
    };
    // The complete internet date-time layout has no week field, even when the option is also set.
    if ((options & FBPISOInternetDateTime) == FBPISOInternetDateTime) layout.week = NO;
    return layout;
}

// MARK: - Formatting

static char *AppendDigits(char *out, uint64_t value, int minimumDigits) {
    char reversed[20];
    int count = 0;
    do { reversed[count++] = (char)('0' + value % 10); value /= 10; } while (value);
    while (count < minimumDigits) reversed[count++] = '0';
    while (count) *out++ = reversed[--count];
    return out;
}

static char *AppendZone(char *out, NSInteger offset, BOOL colon) {
    if (!offset) { *out++ = 'Z'; return out; }
    *out++ = offset < 0 ? '-' : '+';
    int magnitude = (int)labs((long)offset);
    out = AppendDigits(out, magnitude / 3600, 2);
    if (colon) *out++ = ':';
    out = AppendDigits(out, magnitude / 60 % 60, 2);
    // Only historical local mean time offsets have seconds.
    if (magnitude % 60) {
        if (colon) *out++ = ':';
        out = AppendDigits(out, magnitude % 60, 2);
    }
    return out;
}

static NSString *FormatDate(NSDate *date, NSTimeZone *zone, FBPISO8601DateFormatOptions options) {
    Layout layout = LayoutFromOptions(options);
    NSInteger offset = [zone secondsFromGMTForDate:date];
    // Native rounds to the nearest millisecond. The bound keeps the integer conversion defined for any NSDate.
    double milliseconds = floor((date.timeIntervalSinceReferenceDate + NSTimeIntervalSince1970) * 1000.0 + 0.5);
    if (!(fabs(milliseconds) < 9e18)) milliseconds = milliseconds < 0 ? -9e18 : 9e18;
    int64_t instant = (int64_t)milliseconds, seconds = FloorDivide(instant, 1000);
    int millisecond = (int)(instant - seconds * 1000);
    seconds += offset;
    int64_t days = FloorDivide(seconds, kSecondsPerDay);
    int secondOfDay = (int)(seconds - days * kSecondsPerDay);

    int64_t year;
    int month, day;
    CivilFromDays(days, &year, &month, &day);

    char buffer[96], *out = buffer;
    if (layout.week) {
        // An ISO week belongs to the year that holds its Thursday.
        int weekday = WeekdayFromDays(days), ignoredMonth, ignoredDay;
        int64_t weekYear;
        CivilFromDays(days - weekday + 3, &weekYear, &ignoredMonth, &ignoredDay);
        if (layout.year) {
            if (weekYear < 0) *out++ = '-';
            out = AppendDigits(out, (uint64_t)llabs(weekYear), 4);
        }
        if (layout.month) {
            if (layout.dash && out > buffer) *out++ = '-';
            out = AppendDigits(out, month, 2);
        }
        if (layout.dash && out > buffer) *out++ = '-';
        *out++ = 'W';
        out = AppendDigits(out, (uint64_t)((days - FirstWeekStart(weekYear)) / 7 + 1), 2);
        if (layout.day) {
            if (layout.dash) *out++ = '-';
            out = AppendDigits(out, weekday + 1, 2);
        }
    } else {
        // Years before 1 are written as the year of the BC era.
        if (layout.year) out = AppendDigits(out, (uint64_t)(year > 0 ? year : 1 - year), 4);
        if (layout.month) {
            if (layout.dash && out > buffer) *out++ = '-';
            out = AppendDigits(out, month, 2);
        }
        if (layout.day) {
            if (layout.dash && out > buffer) *out++ = '-';
            if (layout.month) out = AppendDigits(out, day, 2);
            else out = AppendDigits(out, (uint64_t)(days - DaysFromCivil(year, 1, 1) + 1), 3);
        }
    }
    if (layout.time) {
        if (out > buffer) *out++ = layout.space ? ' ' : 'T';
        out = AppendDigits(out, secondOfDay / 3600, 2);
        if (layout.colon) *out++ = ':';
        out = AppendDigits(out, secondOfDay / 60 % 60, 2);
        if (layout.colon) *out++ = ':';
        out = AppendDigits(out, secondOfDay % 60, 2);
        if (layout.fraction) { *out++ = '.'; out = AppendDigits(out, millisecond, 3); }
    }
    if (layout.zone) out = AppendZone(out, offset, layout.zoneColon);
    return [[NSString alloc] initWithBytes:buffer length:(NSUInteger)(out - buffer) encoding:NSASCIIStringEncoding];
}

// MARK: - Parsing

typedef struct { const unichar *characters; NSUInteger length, position; } Scanner;

static BOOL IsSpace(unichar c) {
    return (c >= 9 && c <= 13) || c == ' ' || c == 0x85 || c == 0x2028 || c == 0x2029;
}

static int DigitAt(const Scanner *scanner, NSUInteger position) {
    if (position >= scanner->length) return -1;
    unichar c = scanner->characters[position];
    return c >= '0' && c <= '9' ? c - '0' : -1;
}

static void SkipSpace(Scanner *scanner) {
    while (scanner->position < scanner->length && IsSpace(scanner->characters[scanner->position])) scanner->position++;
}

static BOOL ScanCharacter(Scanner *scanner, unichar expected) {
    if (scanner->position >= scanner->length || scanner->characters[scanner->position] != expected) return NO;
    scanner->position++;
    return YES;
}

typedef struct { int width; int64_t minimum, maximum; BOOL isSigned; int64_t value; } NumberField;

/// Scans one number after optional space. A nonzero `width` is an exact field: that many characters must remain and
/// nothing beyond them is read. Otherwise any number of digits is accepted.
static BOOL ScanNumber(Scanner *scanner, NumberField *field, int width) {
    SkipSpace(scanner);
    NSUInteger end = scanner->length;
    if (width) {
        if (scanner->position + (NSUInteger)width > end) return NO;
        end = scanner->position + (NSUInteger)width;
    }
    if (scanner->position >= end) return NO;
    BOOL negative = field->isSigned && scanner->characters[scanner->position] == '-';
    if (negative) scanner->position++;
    int64_t value = 0;
    NSUInteger start = scanner->position;
    int digit;
    while (scanner->position < end && (digit = DigitAt(scanner, scanner->position)) >= 0) {
        if (value > 100000000) return NO;
        value = value * 10 + digit;
        scanner->position++;
    }
    if (scanner->position == start) return NO;
    field->value = negative ? -value : value;
    return field->value >= field->minimum && field->value <= field->maximum;
}

/// Adjacent number fields with no separator. The first field gives up digits until the rest fit, as ICU does.
static BOOL ScanAdjacentNumbers(Scanner *scanner, NumberField **fields, int count) {
    if (count == 1) return ScanNumber(scanner, fields[0], 0);
    NSUInteger start = scanner->position;
    for (int width = fields[0]->width; width > 0; width--) {
        scanner->position = start;
        BOOL matched = ScanNumber(scanner, fields[0], width);
        for (int i = 1; matched && i < count; i++) matched = ScanNumber(scanner, fields[i], fields[i]->width);
        if (matched) return YES;
    }
    return NO;
}

/// "5", "05", "05:30" or "05:30:15". Returns the length used, 0 for none.
static NSUInteger ScanSeparatedOffset(const Scanner *scanner, NSUInteger start, NSInteger *offset) {
    int hour = DigitAt(scanner, start), next = DigitAt(scanner, start + 1);
    if (hour < 0) return 0;
    NSUInteger used = 1;
    if (next >= 0) {
        // An impossible hour is read as its first digit.
        if (hour * 10 + next > 23) { *offset = hour * 3600; return used; }
        hour = hour * 10 + next;
        used = 2;
    }
    *offset = hour * 3600;
    for (NSInteger unit = 60; unit; unit /= 60) {
        if (start + used >= scanner->length || scanner->characters[start + used] != ':') break;
        int tens = DigitAt(scanner, start + used + 1), ones = DigitAt(scanner, start + used + 2);
        if (tens < 0 || ones < 0 || tens > 5) break;
        *offset += (tens * 10 + ones) * unit;
        used += 3;
    }
    return used;
}

/// "5", "05", "530", "0530", "53015" or "053015": the longest prefix that is a valid time.
static NSUInteger ScanAdjacentOffset(const Scanner *scanner, NSUInteger start, NSInteger *offset) {
    int digits[6];
    NSUInteger count = 0;
    while (count < 6 && (digits[count] = DigitAt(scanner, start + count)) >= 0) count++;
    for (; count; count--) {
        NSUInteger hourDigits = count % 2 ? 1 : 2;
        int hour = hourDigits == 1 ? digits[0] : digits[0] * 10 + digits[1];
        int minute = count > 2 ? digits[hourDigits] * 10 + digits[hourDigits + 1] : 0;
        int second = count > 4 ? digits[hourDigits + 2] * 10 + digits[hourDigits + 3] : 0;
        if (hour > 23 || minute > 59 || second > 59) continue;
        *offset = hour * 3600 + minute * 60 + second;
        return count;
    }
    return 0;
}

static NSUInteger GMTPrefixLength(const Scanner *scanner) {
    static const char *const names[] = { "gmt", "utc", "ut" };
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
        NSUInteger length = strlen(names[i]), matched = 0;
        while (matched < length && scanner->position + matched < scanner->length &&
               (scanner->characters[scanner->position + matched] | 0x20) == names[i][matched]) matched++;
        if (matched == length) return length;
    }
    return 0;
}

static BOOL ScanZone(Scanner *scanner, NSInteger *offset) {
    SkipSpace(scanner);
    if (scanner->position >= scanner->length) return NO;
    *offset = 0;
    unichar first = scanner->characters[scanner->position];
    if (first == 'Z' || first == 'z') return YES;
    NSUInteger prefix = GMTPrefixLength(scanner), sign = scanner->position + prefix;
    if (sign >= scanner->length || (scanner->characters[sign] != '+' && scanner->characters[sign] != '-'))
        return prefix != 0;
    NSInteger separated = 0, adjacent = 0;
    NSUInteger separatedLength = ScanSeparatedOffset(scanner, sign + 1, &separated);
    NSUInteger adjacentLength = ScanAdjacentOffset(scanner, sign + 1, &adjacent);
    if (!separatedLength) return prefix != 0;
    // "GMT+0530" stops after the hour; "+0530", "UTC+0530" and "GMT+05:30" do not.
    BOOL isGMT = prefix && (scanner->characters[scanner->position] | 0x20) == 'g';
    NSInteger magnitude = adjacentLength > separatedLength && !isGMT ? adjacent : separated;
    *offset = scanner->characters[sign] == '-' ? -magnitude : magnitude;
    return YES;
}

/// The instant at which `zone`'s clocks read `localSeconds`. A repeated time is the later one; a skipped time moves
/// forward by the size of the gap.
static int64_t InstantFromLocalSeconds(int64_t localSeconds, NSTimeZone *zone) {
    NSInteger (^offsetAt)(int64_t) = ^(int64_t instant) {
        return [zone secondsFromGMTForDate:[NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)instant]];
    };
    NSInteger before = offsetAt(localSeconds - kSecondsPerDay), after = offsetAt(localSeconds + kSecondsPerDay);
    if (before == after || offsetAt(localSeconds - after) == after) return localSeconds - after;
    return localSeconds - before;
}

static NSDate *ParseDate(NSString *string, NSTimeZone *zone, FBPISO8601DateFormatOptions options) {
    // Only a prefix is parsed, so anything past a generous bound cannot matter.
    unichar characters[256];
    NSUInteger length = MIN(string.length, sizeof(characters) / sizeof(characters[0]));
    [string getCharacters:characters range:NSMakeRange(0, length)];
    Scanner scanner = { characters, length, 0 };
    Layout layout = LayoutFromOptions(options);

    NumberField year = { 4, -100000000, 100000000, YES, kDefaultYear };
    NumberField month = { 2, 1, 12, NO, 1 }, day = { 2, 1, 31, NO, 1 };
    NumberField week = { 2, 0, 100000000, NO, 1 }, weekday = { 2, 0, 100000000, NO, 1 };
    NumberField ordinal = { 3, 0, 100000000, NO, 1 };
    NumberField hour = { 2, 0, 24, NO, 0 }, minute = { 2, 0, 59, NO, 0 }, second = { 2, 0, 59, NO, 0 };

    NumberField *date[4];
    int dateCount = 0, weekIndex = -1;
    if (layout.year) date[dateCount++] = &year;
    if (layout.month) date[dateCount++] = &month;
    if (layout.week) { weekIndex = dateCount; date[dateCount++] = &week; }
    if (layout.day) date[dateCount++] = layout.week ? &weekday : layout.month ? &day : &ordinal;
    // Fields run together until a separator: every dash, and the W before the week.
    for (int i = 0; i < dateCount;) {
        if (i && layout.dash && !ScanCharacter(&scanner, '-')) return nil;
        if (i == weekIndex && !ScanCharacter(&scanner, 'W')) return nil;
        int end = i + 1;
        while (!layout.dash && end < dateCount && end != weekIndex) end++;
        if (!ScanAdjacentNumbers(&scanner, date + i, end - i)) return nil;
        i = end;
    }

    int64_t milliseconds = 0;
    if (layout.time) {
        if (dateCount) {
            if (!ScanCharacter(&scanner, layout.space ? ' ' : 'T')) return nil;
        }
        if (layout.colon) {
            if (!ScanNumber(&scanner, &hour, 0) || !ScanCharacter(&scanner, ':') || !ScanNumber(&scanner, &minute, 0) ||
                !ScanCharacter(&scanner, ':') || !ScanNumber(&scanner, &second, 0)) return nil;
        } else {
            NumberField *time[] = { &hour, &minute, &second };
            if (!ScanAdjacentNumbers(&scanner, time, 3)) return nil;
        }
        if (layout.fraction) {
            if (!ScanCharacter(&scanner, '.')) return nil;
            SkipSpace(&scanner);
            int digit, scale = 100;
            if (DigitAt(&scanner, scanner.position) < 0) return nil;
            for (; (digit = DigitAt(&scanner, scanner.position)) >= 0; scanner.position++, scale /= 10)
                milliseconds += digit * scale;
        }
    }
    NSInteger offset = 0;
    if (layout.zone && !ScanZone(&scanner, &offset)) return nil;

    int64_t days;
    if (layout.week) days = FirstWeekStart(year.value) + (week.value - 1) * 7 + (weekday.value + 6) % 7;
    else if (layout.day && !layout.month) days = DaysFromCivil(year.value, 1, 1) + ordinal.value - 1;
    else days = DaysFromCivil(year.value, month.value, day.value);
    int64_t local = days * kSecondsPerDay + hour.value * 3600 + minute.value * 60 + second.value;
    int64_t instant = layout.zone ? local - offset : InstantFromLocalSeconds(local, zone);
    return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)instant + (NSTimeInterval)milliseconds / 1000.0];
}

// MARK: - Formatter

// Dynamic messages avoid a strong link to the iOS 10 class while keeping correctly typed option integers.
@protocol FBPISONative <NSObject>
@property(copy) NSTimeZone *timeZone;
@property NSUInteger formatOptions;
- (NSString *)stringFromDate:(NSDate *)date;
- (NSDate *)dateFromString:(NSString *)string;
@end

@implementation FBPISO8601DateFormatter {
    id<FBPISONative> _native;
    BOOL _nativeDirty;
    NSTimeZone *_timeZone;
    FBPISO8601DateFormatOptions _formatOptions;
}
@synthesize timeZone = _timeZone, formatOptions = _formatOptions;

+ (void)load {
    if (objc_getClass("NSISO8601DateFormatter")) return;
    Class alias = objc_allocateClassPair(self, "NSISO8601DateFormatter", 0);
    if (alias) objc_registerClassPair(alias);
}
+ (BOOL)supportsSecureCoding { return YES; }

- (instancetype)init {
    if ((self = [super init])) {
        _timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
        _formatOptions = FBPISOInternetDateTime;
        _nativeDirty = YES;
#if !FBP_FORCE_TEST_RUNTIME
        Class native = objc_getClass("NSISO8601DateFormatter");
        if (native && ![native isSubclassOfClass:[FBPISO8601DateFormatter class]]) _native = [[native alloc] init];
#endif
    }
    return self;
}

- (NSTimeZone *)timeZone { @synchronized(self) { return _timeZone; } }
- (void)setTimeZone:(NSTimeZone *)timeZone {
    // null_resettable: nil restores GMT.
    @synchronized(self) { _timeZone = [timeZone copy] ?: [NSTimeZone timeZoneForSecondsFromGMT:0]; _nativeDirty = YES; }
}
- (FBPISO8601DateFormatOptions)formatOptions { @synchronized(self) { return _formatOptions; } }
- (void)setFormatOptions:(FBPISO8601DateFormatOptions)options {
    @synchronized(self) { _formatOptions = options; _nativeDirty = YES; }
}

/// The native formatter for the current options, or nil to use this file's implementation. Call with self locked.
- (id<FBPISONative>)nativeFormatter {
    if (!_native) return nil;
    // iOS 10 silently ignores the fractional seconds option.
    if (_formatOptions & FBPISOFraction) { if (@available(iOS 11.0, macOS 10.13, *)) {} else return nil; }
    if (_nativeDirty) {
        _native.timeZone = _timeZone;
        _native.formatOptions = _formatOptions;
        _nativeDirty = NO;
    }
    return _native;
}

- (NSString *)stringFromDate:(NSDate *)date {
    if (!date) return nil;
    @synchronized(self) {
        id<FBPISONative> native = [self nativeFormatter];
        return native ? [native stringFromDate:date] : FormatDate(date, _timeZone, _formatOptions);
    }
}

- (NSDate *)dateFromString:(NSString *)string {
    if (!string) return nil;
    @synchronized(self) {
        id<FBPISONative> native = [self nativeFormatter];
        return native ? [native dateFromString:string] : ParseDate(string, _timeZone, _formatOptions);
    }
}

+ (NSString *)stringFromDate:(NSDate *)date timeZone:(NSTimeZone *)timeZone formatOptions:(FBPISO8601DateFormatOptions)options {
    FBPISO8601DateFormatter *formatter = [[self alloc] init];
    formatter.timeZone = timeZone;
    formatter.formatOptions = options;
    return [formatter stringFromDate:date];
}

- (NSString *)stringForObjectValue:(id)object {
    return [object isKindOfClass:[NSDate class]] ? [self stringFromDate:object] : nil;
}

- (BOOL)getObjectValue:(out id *)object forString:(NSString *)string errorDescription:(out NSString **)error {
    NSDate *date = [self dateFromString:string];
    if (object) *object = date;
    if (!date && error) *error = @"Invalid ISO 8601 date";
    return date != nil;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    if ((self = [self init])) {
        id timeZone;
        if (@available(iOS 6.0, *)) timeZone = [coder decodeObjectOfClass:[NSTimeZone class] forKey:@"timeZone"];
        else timeZone = [coder decodeObjectForKey:@"timeZone"];
        if (timeZone && ![timeZone isKindOfClass:[NSTimeZone class]])
            [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid time zone"];
        self.timeZone = timeZone;
        self.formatOptions = (NSUInteger)[coder decodeInt64ForKey:@"formatOptions"];
    }
    return self;
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:self.timeZone forKey:@"timeZone"];
    [coder encodeInt64:(int64_t)self.formatOptions forKey:@"formatOptions"];
}

- (id)copyWithZone:(NSZone *)zone {
    FBPISO8601DateFormatter *copy = [[[self class] allocWithZone:zone] init];
    copy.timeZone = self.timeZone;
    copy.formatOptions = self.formatOptions;
    return copy;
}
@end
