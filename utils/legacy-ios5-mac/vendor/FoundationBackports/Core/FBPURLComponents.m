// Copyright (c) 2026 FoundationBackports contributors. SPDX-License-Identifier: MIT
//
// NSURLComponents and NSURLQueryItem. Components are stored percent-encoded, as in the URL. Setter escaping, empty
// authority parts and ranges follow CFURLComponents (swift-corelibs-foundation); Tests/run-linux-tests.sh compares
// the two on generated input.
#import "FoundationBackportsCore.h"
#import <objc/runtime.h>
#import <dispatch/dispatch.h>

// MARK: - Native backing

@protocol FBPNativeURLComponents <NSObject, NSCopying>
@property(copy) NSString *scheme, *user, *password, *host, *path, *query, *fragment;
@property(copy) NSString *percentEncodedUser, *percentEncodedPassword, *percentEncodedHost;
@property(copy) NSString *percentEncodedPath, *percentEncodedQuery, *percentEncodedFragment;
@property(copy) NSNumber *port;
@property(copy) NSArray *queryItems;
@property(readonly, copy) NSString *string;
- (NSURL *)URLRelativeToURL:(NSURL *)baseURL;
@optional  // iOS 9
@property(readonly) NSRange rangeOfScheme, rangeOfUser, rangeOfPassword, rangeOfHost;
@property(readonly) NSRange rangeOfPort, rangeOfPath, rangeOfQuery, rangeOfFragment;
@end

// iOS 7 has NSURLComponents but lacks the iOS 8 string/queryItems surface.
// Use one complete backend, never forward a selector missing on that runtime.
static Class NativeComponentsClass(void) {
#if FBP_FORCE_TEST_RUNTIME
    return Nil;
#else
    static Class result;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Class components = objc_getClass("NSURLComponents"), item = objc_getClass("NSURLQueryItem");
        if (!components || [components isSubclassOfClass:[FBPURLComponents class]]) return;
        if (!item || [item isSubclassOfClass:[FBPURLQueryItem class]]) return;
        if (![item instancesRespondToSelector:@selector(initWithName:value:)]) return;
        for (NSString *name in @[@"init", @"initWithString:", @"initWithURL:resolvingAgainstBaseURL:", @"string",
                                 @"URL", @"URLRelativeToURL:", @"copyWithZone:", @"isEqual:"])
            if (![components instancesRespondToSelector:NSSelectorFromString(name)]) return;
        for (NSString *name in @[@"scheme", @"user", @"password", @"host", @"port", @"path", @"query", @"fragment",
                                 @"percentEncodedUser", @"percentEncodedPassword", @"percentEncodedHost",
                                 @"percentEncodedPath", @"percentEncodedQuery", @"percentEncodedFragment",
                                 @"queryItems"]) {
            NSString *setter = [NSString stringWithFormat:@"set%@%@:", [[name substringToIndex:1] uppercaseString],
                                                          [name substringFromIndex:1]];
            if (![components instancesRespondToSelector:NSSelectorFromString(name)]) return;
            if (![components instancesRespondToSelector:NSSelectorFromString(setter)]) return;
        }
        result = components;
    });
    return result;
#endif
}

static void RegisterNativeName(Class cls, const char *name) {
    if (objc_getClass(name)) return;
    Class alias = objc_allocateClassPair(cls, name, 0);
    if (alias) objc_registerClassPair(alias);
}

// MARK: - Percent encoding

/// The characters a component may contain besides unreserved ones, as bits of AllowedMask().
typedef NS_OPTIONS(uint8_t, Allowed) {
    AllowedUser = 1 << 0,       // user, and a password given unencoded
    AllowedPassword = 1 << 1,   // a password as it appears in a URL, where only the first ':' is a delimiter
    AllowedHost = 1 << 2,       // a host as it appears in a URL, including IP literals
    AllowedPath = 1 << 3,
    AllowedQuery = 1 << 4,      // query and fragment
    AllowedQueryItem = 1 << 5,  // query without the item delimiters
    AllowedFirstSegment = 1 << 6,  // path before its first '/', where ':' could be read as the end of a scheme
};

static uint8_t AllowedMask(uint8_t character) {
    static uint8_t masks[128];
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        const struct { const char *characters; uint8_t components; } sets[] = {
            { "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~", 0xFF },
            { "!$'()*+,;", 0xFF },
            { "&=", AllowedUser | AllowedPassword | AllowedHost | AllowedPath | AllowedFirstSegment | AllowedQuery },
            { ":", AllowedPassword | AllowedHost | AllowedPath | AllowedQuery | AllowedQueryItem },
            { "[]", AllowedHost },
            { "@/", AllowedPath | AllowedFirstSegment | AllowedQuery | AllowedQueryItem },
            { "?", AllowedQuery | AllowedQueryItem },
        };
        for (size_t i = 0; i < sizeof(sets) / sizeof(sets[0]); i++)
            for (const char *c = sets[i].characters; *c; c++) masks[(uint8_t)*c] |= sets[i].components;
    });
    return character < 128 ? masks[character] : 0;
}

/// Escapes every byte the component does not allow. `keepEscapes` leaves '%' alone, for text already validated.
static NSString *EncodeBytes(const uint8_t *bytes, NSUInteger length, Allowed component, BOOL keepEscapes) {
    static const char hex[] = "0123456789ABCDEF";
    if (!length) return @"";  // `bytes` may be NULL
    NSUInteger escaped = 0;
    for (NSUInteger i = 0; i < length; i++)
        if (!(AllowedMask(bytes[i]) & component) && !(keepEscapes && bytes[i] == '%')) escaped++;
    if (!escaped) return [[NSString alloc] initWithBytes:bytes length:length encoding:NSASCIIStringEncoding];
    NSMutableData *output = [NSMutableData dataWithLength:length + escaped * 2];
    uint8_t *out = output.mutableBytes;
    for (NSUInteger i = 0; i < length; i++) {
        uint8_t byte = bytes[i];
        if ((AllowedMask(byte) & component) || (keepEscapes && byte == '%')) { *out++ = byte; continue; }
        *out++ = '%';
        *out++ = (uint8_t)hex[byte >> 4];
        *out++ = (uint8_t)hex[byte & 15];
    }
    return [[NSString alloc] initWithData:output encoding:NSASCIIStringEncoding];
}

static NSString *Encode(NSString *string, Allowed component) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    return data ? EncodeBytes(data.bytes, data.length, component, NO) : nil;
}

static NSString *EncodeHost(NSString *host) {
    // Only an IP literal keeps its brackets and colons.
    BOOL literal = [host hasPrefix:@"["] && [host hasSuffix:@"]"];
    return Encode(host, literal ? AllowedHost : AllowedUser);
}

static NSString *EncodePath(NSString *path) {
    if (!path) return @"";
    NSUInteger slash = [path rangeOfString:@"/"].location;
    if (slash == NSNotFound) return Encode(path, AllowedFirstSegment);
    if (!slash) return Encode(path, AllowedPath);
    NSString *first = Encode([path substringToIndex:slash], AllowedFirstSegment);
    return [first stringByAppendingString:Encode([path substringFromIndex:slash], AllowedPath) ?: @""];
}

static NSString *Decode(NSString *string) {
    if (!string || [string rangeOfString:@"%"].location == NSNotFound) return string;
    return [string stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
}

static BOOL IsHexDigit(uint8_t c) {
    return (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

static BOOL HasValidEscapes(const uint8_t *bytes, NSUInteger length) {
    for (NSUInteger i = 0; i < length; i++) {
        if (bytes[i] != '%') continue;
        if (length - i < 3 || !IsHexDigit(bytes[i + 1]) || !IsHexDigit(bytes[i + 2])) return NO;
        i += 2;
    }
    return YES;
}

/// Raises unless `string` is a correctly encoded component. nil is valid.
static void CheckEncoded(NSString *string, Allowed component) {
    if (!string) return;
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    const uint8_t *bytes = data.bytes;
    BOOL valid = data && HasValidEscapes(bytes, data.length);
    for (NSUInteger i = 0; valid && i < data.length; i++) valid = bytes[i] == '%' || (AllowedMask(bytes[i]) & component);
    if (!valid) [NSException raise:NSInvalidArgumentException format:@"Invalid percent-encoded component: %@", string];
}

static BOOL IsValidScheme(const uint8_t *bytes, NSUInteger length) {
    for (NSUInteger i = 0; i < length; i++) {
        uint8_t c = bytes[i];
        BOOL letter = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
        if (!letter && !(i && ((c >= '0' && c <= '9') || c == '+' || c == '-' || c == '.'))) return NO;
    }
    return length > 0;
}

// MARK: - International host names

/// RFC 3492, section 6.3. `points` are the label's code points; returns nil when a DNS label could not hold the result.
static NSString *PunycodeLabel(const uint32_t *points, NSUInteger count) {
    enum { kBase = 36, kTMin = 1, kTMax = 26, kSkew = 38, kDamp = 700, kMaxLength = 59 };
    char output[kMaxLength + 1];
    NSUInteger length = 0;
    if (count > kMaxLength) return nil;
    for (NSUInteger i = 0; i < count; i++) if (points[i] < 128) output[length++] = (char)points[i];
    uint32_t handled = (uint32_t)length, basic = handled, n = 128, delta = 0, bias = 72;
    if (basic) output[length++] = '-';
    while (handled < count) {
        uint32_t next = UINT32_MAX;
        for (NSUInteger i = 0; i < count; i++) if (points[i] >= n && points[i] < next) next = points[i];
        // At most 59 code points below 0x110000, so this cannot overflow.
        delta += (next - n) * (handled + 1);
        n = next;
        for (NSUInteger i = 0; i < count; i++) {
            if (points[i] < n) delta++;
            if (points[i] != n) continue;
            uint32_t q = delta;
            for (uint32_t k = kBase;; k += kBase) {
                uint32_t t = k <= bias ? kTMin : k >= bias + kTMax ? kTMax : k - bias;
                uint32_t digit = q < t ? q : t + (q - t) % (kBase - t);
                if (length >= kMaxLength) return nil;
                output[length++] = (char)(digit < 26 ? 'a' + digit : '0' + digit - 26);
                if (q < t) break;
                q = (q - t) / (kBase - t);
            }
            delta = handled == basic ? delta / kDamp : delta / 2;
            delta += delta / (handled + 1);
            uint32_t k = 0;
            for (; delta > ((kBase - kTMin) * kTMax) / 2; k += kBase) delta /= kBase - kTMin;
            bias = k + (kBase - kTMin + 1) * delta / (delta + kSkew);
            delta = 0;
            handled++;
        }
        delta++;
        n++;
    }
    return [@"xn--" stringByAppendingString:[[NSString alloc] initWithBytes:output length:length
                                                                  encoding:NSASCIIStringEncoding]];
}

/// The DNS form of a decoded host name with non-ASCII characters, or nil if it is not a host name. iOS 5's NSURL
/// rejects the Unicode form.
static NSString *DNSHost(NSString *host) {
    NSString *mapped = [[host precomposedStringWithCompatibilityMapping] lowercaseString];
    mapped = [mapped stringByReplacingOccurrencesOfString:@"\u3002" withString:@"."];
    NSMutableArray *labels = [NSMutableArray array];
    for (NSString *label in [mapped componentsSeparatedByString:@"."]) {
        NSData *data = [label dataUsingEncoding:NSUTF32LittleEndianStringEncoding];
        const uint32_t *points = data.bytes;
        NSUInteger count = data.length / sizeof(uint32_t);
        BOOL ascii = YES;
        for (NSUInteger i = 0; i < count; i++) {
            uint32_t c = points[i];
            if (c >= 128) ascii = NO;
            else if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return nil;
        }
        NSString *encoded = ascii ? label : PunycodeLabel(points, count);
        if (!encoded) return nil;
        [labels addObject:encoded];
    }
    return [labels componentsJoinedByString:@"."];
}

// MARK: - NSURLQueryItem

@implementation FBPURLQueryItem

+ (void)load { RegisterNativeName(self, "NSURLQueryItem"); }
+ (BOOL)supportsSecureCoding { return YES; }

+ (instancetype)queryItemWithName:(NSString *)name value:(NSString *)value {
    return [[self alloc] initWithName:name value:value];
}

- (instancetype)initWithName:(NSString *)name value:(NSString *)value {
    if (!name) [NSException raise:NSInvalidArgumentException format:@"nil query item name"];
    if ((self = [super init])) { _name = [name copy]; _value = [value copy]; }
    return self;
}

- (instancetype)initWithCoder:(NSCoder *)coder {
    id name, value;
    if (@available(iOS 6.0, *)) {
        name = [coder decodeObjectOfClass:[NSString class] forKey:@"name"];
        value = [coder decodeObjectOfClass:[NSString class] forKey:@"value"];
    } else {
        name = [coder decodeObjectForKey:@"name"];
        value = [coder decodeObjectForKey:@"value"];
    }
    if (![name isKindOfClass:[NSString class]] || (value && ![value isKindOfClass:[NSString class]]))
        [NSException raise:NSInvalidUnarchiveOperationException format:@"Invalid query item"];
    return [self initWithName:name value:value];
}

- (void)encodeWithCoder:(NSCoder *)coder {
    [coder encodeObject:_name forKey:@"name"];
    [coder encodeObject:_value forKey:@"value"];
}

- (id)copyWithZone:(NSZone *)zone { return self; }
- (NSUInteger)hash { return _name.hash ^ _value.hash; }

- (BOOL)isEqual:(id)object {
    if (object == self) return YES;
    if (![object respondsToSelector:@selector(name)] || ![object respondsToSelector:@selector(value)]) return NO;
    return [_name isEqual:[object name]] && (_value == [object value] || [_value isEqual:[object value]]);
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<NSURLQueryItem %p> {name = %@, value = %@}", self, _name, _value];
}
@end

// MARK: - NSURLComponents

/// The parts of a URL in serialization order.
typedef NS_ENUM(NSUInteger, Part) {
    PartScheme, PartUser, PartPassword, PartHost, PartPort, PartPath, PartQuery, PartFragment, PartCount
};

@implementation FBPURLComponents {
    NSString *_scheme, *_percentEncodedUser, *_percentEncodedPassword, *_percentEncodedHost;
    NSString *_percentEncodedPath, *_percentEncodedQuery, *_percentEncodedFragment;
    NSNumber *_port;
    BOOL _emptyPort;  // "host:", which is kept in `string` although `port` is nil
    id<FBPNativeURLComponents> _native;
}

+ (void)load { RegisterNativeName(self, "NSURLComponents"); }

+ (instancetype)componentsWithString:(NSString *)string { return [[self alloc] initWithString:string]; }
+ (instancetype)componentsWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    return [[self alloc] initWithURL:url resolvingAgainstBaseURL:resolve];
}

- (instancetype)initWithNative:(id)native {
    if ((self = [super init])) {
        _percentEncodedPath = @"";
        _native = native;
    }
    return self;
}

- (instancetype)init { return [self initWithNative:[[NativeComponentsClass() alloc] init]]; }

- (instancetype)initWithURL:(NSURL *)url resolvingAgainstBaseURL:(BOOL)resolve {
    Class native = NativeComponentsClass();
    if (!native) return [self initWithString:resolve ? url.absoluteURL.absoluteString : url.relativeString];
    id components = [[native alloc] initWithURL:url resolvingAgainstBaseURL:resolve];
    return components ? [self initWithNative:components] : nil;
}

- (instancetype)initWithString:(NSString *)string {
    Class native = NativeComponentsClass();
    if (native) {
        id components = [[native alloc] initWithString:string];
        return components ? [self initWithNative:components] : nil;
    }
    if (!(self = [self initWithNative:nil])) return nil;
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    if (!data || !HasValidEscapes(data.bytes, data.length)) return nil;
    return [self parseBytes:data.bytes length:data.length] ? self : nil;
}

/// RFC 3986: split at the delimiters first, so escaped ones stay data. Characters a component does not allow are
/// escaped, as current Foundation does. '+' is never form-decoded.
- (BOOL)parseBytes:(const uint8_t *)bytes length:(NSUInteger)length {
    const uint8_t *position = bytes, *end = bytes + length;
    const uint8_t *(^find)(const uint8_t *, const uint8_t *, char) = ^(const uint8_t *from, const uint8_t *to, char c) {
        const uint8_t *found = from < to ? memchr(from, c, (size_t)(to - from)) : NULL;
        return found ?: to;
    };
    const uint8_t *fragment = find(position, end, '#');
    if (fragment < end)
        _percentEncodedFragment = EncodeBytes(fragment + 1, (NSUInteger)(end - fragment - 1), AllowedQuery, YES);
    end = fragment;
    const uint8_t *query = find(position, end, '?');
    if (query < end) _percentEncodedQuery = EncodeBytes(query + 1, (NSUInteger)(end - query - 1), AllowedQuery, YES);
    end = query;

    const uint8_t *colon = find(position, find(position, end, '/'), ':');
    if (colon < end && *colon == ':') {
        if (!IsValidScheme(position, (NSUInteger)(colon - position))) return NO;
        _scheme = [[NSString alloc] initWithBytes:position length:(NSUInteger)(colon - position)
                                         encoding:NSASCIIStringEncoding];
        position = colon + 1;
    }
    if (end - position >= 2 && position[0] == '/' && position[1] == '/') {
        const uint8_t *authorityEnd = find(position + 2, end, '/');
        if (![self parseAuthority:position + 2 end:authorityEnd]) return NO;
        position = authorityEnd;
    }
    _percentEncodedPath = EncodeBytes(position, (NSUInteger)(end - position), AllowedPath, YES);
    return YES;
}

- (BOOL)parseAuthority:(const uint8_t *)position end:(const uint8_t *)end {
    const uint8_t *at = end;
    while (at > position && at[-1] != '@') at--;
    if (at > position) {
        const uint8_t *userEnd = memchr(position, ':', (size_t)(at - 1 - position)) ?: at - 1;
        _percentEncodedUser = EncodeBytes(position, (NSUInteger)(userEnd - position), AllowedUser, YES);
        if (userEnd < at - 1)
            _percentEncodedPassword = EncodeBytes(userEnd + 1, (NSUInteger)(at - 1 - userEnd - 1), AllowedPassword, YES);
        position = at;
    }
    size_t remaining = (size_t)(end - position);
    const uint8_t *hostEnd;
    if (remaining && *position == '[') {
        hostEnd = memchr(position, ']', remaining);
        if (!hostEnd || (++hostEnd < end && *hostEnd != ':')) return NO;
    } else {
        hostEnd = (remaining ? memchr(position, ':', remaining) : NULL) ?: end;
    }
    _percentEncodedHost = EncodeBytes(position, (NSUInteger)(hostEnd - position), AllowedHost, YES);
    if (hostEnd == end) return YES;
    _emptyPort = hostEnd + 1 == end;
    if (_emptyPort) return YES;
    long long port = 0;
    for (const uint8_t *digit = hostEnd + 1; digit < end; digit++) {
        if (*digit < '0' || *digit > '9' || port > (LLONG_MAX - (*digit - '0')) / 10) return NO;
        port = port * 10 + (*digit - '0');
    }
    _port = @(port);
    return YES;
}

- (NSString *)scheme { return _native ? _native.scheme : _scheme; }
- (void)setScheme:(NSString *)scheme {
    NSData *data = [scheme dataUsingEncoding:NSUTF8StringEncoding];
    if (scheme && !IsValidScheme(data.bytes, data.length))
        [NSException raise:NSInvalidArgumentException format:@"Invalid scheme"];
    if (_native) _native.scheme = scheme;
    else _scheme = [scheme copy];
}

- (NSNumber *)port { return _native ? _native.port : _port; }
- (void)setPort:(NSNumber *)port {
    if (_native) { _native.port = port; return; }
    if (port && port.longLongValue < 0) [NSException raise:NSInvalidArgumentException format:@"Negative port"];
    _port = [port copy];
    _emptyPort = NO;
}

// A password implies a user and any of the three implies a host; the missing one reads as empty, as in the URL.
- (NSString *)percentEncodedUser {
    if (_native) return _native.percentEncodedUser;
    return _percentEncodedUser ?: _percentEncodedPassword ? @"" : nil;
}
- (NSString *)percentEncodedPassword { return _native ? _native.percentEncodedPassword : _percentEncodedPassword; }
- (NSString *)percentEncodedHost {
    if (_native) return _native.percentEncodedHost;
    return _percentEncodedHost ?: _percentEncodedUser || _percentEncodedPassword || _port ? @"" : nil;
}
- (NSString *)percentEncodedPath { return _native ? _native.percentEncodedPath : _percentEncodedPath ?: @""; }
- (NSString *)percentEncodedQuery { return _native ? _native.percentEncodedQuery : _percentEncodedQuery; }
- (NSString *)percentEncodedFragment { return _native ? _native.percentEncodedFragment : _percentEncodedFragment; }

#define COMPONENT(Name, name, encoded, Component) \
- (NSString *)name { return _native ? _native.name : Decode(self.percentEncoded##Name); } \
- (void)set##Name:(NSString *)value { \
    if (_native) _native.name = value; \
    else _percentEncoded##Name = encoded; \
} \
- (void)setPercentEncoded##Name:(NSString *)value { \
    if (_native) { _native.percentEncoded##Name = value; return; } \
    CheckEncoded(value, Component); \
    _percentEncoded##Name = [value copy]; \
}
COMPONENT(User, user, Encode(value, AllowedUser), AllowedUser)
COMPONENT(Password, password, Encode(value, AllowedUser), AllowedPassword)
COMPONENT(Host, host, EncodeHost(value), AllowedHost)
COMPONENT(Path, path, EncodePath(value), AllowedPath)
COMPONENT(Query, query, Encode(value, AllowedQuery), AllowedQuery)
COMPONENT(Fragment, fragment, Encode(value, AllowedQuery), AllowedQuery)
#undef COMPONENT

- (NSArray *)itemsDecoding:(BOOL)decode {
    NSString *query = self.percentEncodedQuery;
    if (!query) return nil;
    if (!query.length) return @[];
    NSMutableArray *items = [NSMutableArray array];
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange equals = [pair rangeOfString:@"="];
        NSString *name = pair, *value = nil;
        if (equals.location != NSNotFound) {
            name = [pair substringToIndex:equals.location];
            value = [pair substringFromIndex:equals.location + 1];
        }
        if (decode) { name = Decode(name) ?: @""; value = Decode(value); }
        [items addObject:[FBPURLQueryItem queryItemWithName:name value:value]];
    }
    return items;
}

static NSString *JoinItems(NSArray *items, NSString *(^encode)(NSString *string, BOOL isName)) {
    if (!items) return nil;
    NSMutableArray *pairs = [NSMutableArray array];
    for (FBPURLQueryItem *item in items) {
        NSString *name = encode(item.name, YES), *value = item.value;
        [pairs addObject:value ? [NSString stringWithFormat:@"%@=%@", name, encode(value, NO)] : name];
    }
    return [pairs componentsJoinedByString:@"&"];
}

- (NSArray *)queryItems {
    if (!_native) return [self itemsDecoding:YES];
    NSArray *nativeItems = _native.queryItems;
    if (!nativeItems) return nil;
    NSMutableArray *items = [NSMutableArray array];
    for (FBPURLQueryItem *item in nativeItems)
        [items addObject:[FBPURLQueryItem queryItemWithName:item.name value:item.value]];
    return items;
}

- (void)setQueryItems:(NSArray *)items {
    if (_native) {
        NSMutableArray *converted = items ? [NSMutableArray array] : nil;
        Class nativeItem = objc_getClass("NSURLQueryItem");
        for (FBPURLQueryItem *item in items)
            [converted addObject:[[nativeItem alloc] initWithName:item.name value:item.value]];
        _native.queryItems = converted;
        return;
    }
    _percentEncodedQuery = JoinItems(items, ^(NSString *string, BOOL isName) { return Encode(string, AllowedQueryItem); });
}

// iOS 8-10 lack this pair, so it is always expressed through percentEncodedQuery.
- (NSArray *)percentEncodedQueryItems { return [self itemsDecoding:NO]; }
- (void)setPercentEncodedQueryItems:(NSArray *)items {
    self.percentEncodedQuery = JoinItems(items, ^(NSString *string, BOOL isName) {
        CheckEncoded(string, isName ? AllowedQueryItem : AllowedQuery);
        return string;
    });
}

static void AppendPart(NSMutableString *string, NSRange *ranges, Part part, NSString *text) {
    if (ranges) ranges[part] = NSMakeRange(string.length, text.length);
    [string appendString:text];
}

/// Joins the components, optionally recording where each one lands. nil if they cannot form a URL.
- (NSString *)stringWithRanges:(NSRange *)ranges {
    if (ranges) for (NSUInteger i = 0; i < PartCount; i++) ranges[i] = NSMakeRange(NSNotFound, 0);
    NSString *user = self.percentEncodedUser, *password = self.percentEncodedPassword, *host = self.percentEncodedHost;
    NSString *path = self.percentEncodedPath, *query = self.percentEncodedQuery;
    NSString *fragment = self.percentEncodedFragment, *scheme = self.scheme;
    NSNumber *port = self.port;
    BOOL invalidPath = host ? path.length && ![path hasPrefix:@"/"] : [path hasPrefix:@"//"];
    if (invalidPath) return nil;

    NSMutableString *string = [NSMutableString string];
    if (scheme) { AppendPart(string, ranges, PartScheme, scheme); [string appendString:@":"]; }
    if (host) {
        [string appendString:@"//"];
        if (user) {
            AppendPart(string, ranges, PartUser, user);
            if (password) { [string appendString:@":"]; AppendPart(string, ranges, PartPassword, password); }
            [string appendString:@"@"];
        }
        NSString *decoded = [host rangeOfString:@"%"].location == NSNotFound ? nil : Decode(host);
        BOOL international = decoded && ![decoded canBeConvertedToEncoding:NSASCIIStringEncoding];
        AppendPart(string, ranges, PartHost, (international ? DNSHost(decoded) : nil) ?: host);
        if (port || _emptyPort) [string appendString:@":"];
        if (port) AppendPart(string, ranges, PartPort, port.stringValue);
    }
    AppendPart(string, ranges, PartPath, path);
    if (query) { [string appendString:@"?"]; AppendPart(string, ranges, PartQuery, query); }
    if (fragment) { [string appendString:@"#"]; AppendPart(string, ranges, PartFragment, fragment); }
    return string;
}

- (NSString *)string { return _native ? _native.string : [self stringWithRanges:NULL]; }
- (NSURL *)URL { return [self URLRelativeToURL:nil]; }
- (NSURL *)URLRelativeToURL:(NSURL *)baseURL {
    if (_native) return [_native URLRelativeToURL:baseURL];
    NSString *string = self.string;
    return string ? [NSURL URLWithString:string relativeToURL:baseURL] : nil;
}

- (NSRange)rangeOfPart:(Part)part {
    NSRange ranges[PartCount];
    [self stringWithRanges:ranges];
    return ranges[part];
}
// Native ranges are in the native `string`, which can spell a component differently from this file (an empty port,
// an international host).
#define RANGE(Name) \
- (NSRange)rangeOf##Name { \
    if ([_native respondsToSelector:@selector(rangeOf##Name)]) return _native.rangeOf##Name; \
    return [self rangeOfPart:Part##Name]; \
}
RANGE(Scheme)
RANGE(User)
RANGE(Password)
RANGE(Host)
RANGE(Port)
RANGE(Path)
RANGE(Query)
RANGE(Fragment)
#undef RANGE

- (id)copyWithZone:(NSZone *)zone {
    FBPURLComponents *copy = [[[self class] allocWithZone:zone] initWithNative:[(id)_native copy]];
    if (_native) return copy;
    copy->_scheme = _scheme;
    copy->_port = _port;
    copy->_emptyPort = _emptyPort;
    copy->_percentEncodedUser = _percentEncodedUser;
    copy->_percentEncodedPassword = _percentEncodedPassword;
    copy->_percentEncodedHost = _percentEncodedHost;
    copy->_percentEncodedPath = _percentEncodedPath;
    copy->_percentEncodedQuery = _percentEncodedQuery;
    copy->_percentEncodedFragment = _percentEncodedFragment;
    return copy;
}

static BOOL IsSame(id a, id b) { return a == b || [a isEqual:b]; }

- (BOOL)isEqual:(id)object {
    if (object == self) return YES;
    if (![object isKindOfClass:[FBPURLComponents class]]) return NO;
    FBPURLComponents *other = object;
    if (_native && other->_native) return [_native isEqual:other->_native];
    // Native compares encoded component spellings and numeric ports, ignoring an
    // empty port delimiter. Comparing serialized strings incorrectly includes it.
    return IsSame(self.scheme, other.scheme) && IsSame(self.port, other.port) &&
           IsSame(self.percentEncodedUser, other.percentEncodedUser) &&
           IsSame(self.percentEncodedPassword, other.percentEncodedPassword) &&
           IsSame(self.percentEncodedHost, other.percentEncodedHost) &&
           IsSame(self.percentEncodedPath, other.percentEncodedPath) &&
           IsSame(self.percentEncodedQuery, other.percentEncodedQuery) &&
           IsSame(self.percentEncodedFragment, other.percentEncodedFragment);
}

- (NSUInteger)hash {
    return self.scheme.hash ^ self.port.hash ^ self.percentEncodedUser.hash ^ self.percentEncodedPassword.hash ^
           self.percentEncodedHost.hash ^ self.percentEncodedPath.hash ^ self.percentEncodedQuery.hash ^
           self.percentEncodedFragment.hash;
}

- (NSString *)description {
    return [NSString stringWithFormat:@"<NSURLComponents %p> {scheme = %@, user = %@, password = %@, host = %@, "
                                      @"port = %@, path = %@, query = %@, fragment = %@}", self, self.scheme, self.user,
                                      self.password, self.host, self.port, self.path, self.query, self.fragment];
}
@end
