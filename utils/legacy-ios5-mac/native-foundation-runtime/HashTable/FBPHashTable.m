// Source-only bounded Apple-selector backend. Compile without ARC: weak runtime
// slots are explicit so enumeration returns autoreleased +1 weak loads safely.
#import "private/FBPHashTable.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <string.h>

extern id objc_initWeak(id *, id);
extern id objc_loadWeakRetained(id *);
extern void objc_destroyWeak(id *);

static void FBPInvalid(NSString *reason) {
    [NSException raise:NSInvalidArgumentException format:@"FBPHashTable: %@", reason];
}
static void FBPValidate(NSUInteger o) {
    NSUInteger memory = o & 0xff, personality = o & 0xff00;
    if ((o & ~(NSUInteger)0x2ff) || (memory != 0 && memory != 5) ||
        (personality != 0 && personality != 0x200))
        FBPInvalid(@"unsupported memory/personality/options; only strong or ARC zeroing-weak object/object-pointer storage is implemented");
}
static NSUInteger FBPHash(const void *p, NSUInteger (*size)(const void *)) { return [(id)p hash]; }
static NSUInteger FBPPointerHash(const void *p, NSUInteger (*size)(const void *)) { return ((NSUInteger)p) >> 3; }
static BOOL FBPEqual(const void *a, const void *b, NSUInteger (*size)(const void *)) { return [(id)a isEqual:(id)b]; }
static BOOL FBPPointerEqual(const void *a, const void *b, NSUInteger (*size)(const void *)) { return a == b; }
static NSString *FBPDescribe(const void *p) { return [(id)p description]; }
static void *FBPAcquire(const void *p, NSUInteger (*size)(const void *), BOOL copy) { return copy ? [(id)p copy] : [(id)p retain]; }
static void FBPRelinquish(const void *p, NSUInteger (*size)(const void *)) { [(id)p release]; }

@interface FBPPointerFunctions () { @package NSUInteger _options; }
@end
@implementation FBPPointerFunctions
- (instancetype)init { return [self initWithOptions:0]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)o {
    if ((self = [super init])) { @try { FBPValidate(o); _options = o; } @catch (id e) { [self release]; @throw; } } return self;
}
+ (NSPointerFunctions *)pointerFunctionsWithOptions:(NSPointerFunctionsOptions)o { return (id)[[[self alloc] initWithOptions:o] autorelease]; }
- (id)copyWithZone:(NSZone *)z { return [[[self class] allocWithZone:z] initWithOptions:_options]; }
- (NSUInteger (*)(const void *, NSUInteger (*)(const void *)))hashFunction { return (_options & 0x200) ? FBPPointerHash : FBPHash; }
- (BOOL (*)(const void *, const void *, NSUInteger (*)(const void *)))isEqualFunction { return (_options & 0x200) ? FBPPointerEqual : FBPEqual; }
- (NSUInteger (*)(const void *))sizeFunction { return NULL; }
- (NSString *(*)(const void *))descriptionFunction { return FBPDescribe; }
- (void (*)(const void *, NSUInteger (*)(const void *)))relinquishFunction { return (_options & 0xff) == 5 ? NULL : FBPRelinquish; }
- (void *(*)(const void *, NSUInteger (*)(const void *), BOOL))acquireFunction { return (_options & 0xff) == 5 ? NULL : FBPAcquire; }
- (BOOL)usesStrongWriteBarrier { return NO; }
- (BOOL)usesWeakReadAndWriteBarriers { return (_options & 0xff) == 5; }
// Unsupported customization fails immediately, including setters to an unchanged
// function: there is no silent acceptance of a configuration we cannot preserve.
- (void)setHashFunction:(NSUInteger (*)(const void *, NSUInteger (*)(const void *)))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setIsEqualFunction:(BOOL (*)(const void *, const void *, NSUInteger (*)(const void *)))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setSizeFunction:(NSUInteger (*)(const void *))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setDescriptionFunction:(NSString *(*)(const void *))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setRelinquishFunction:(void (*)(const void *, NSUInteger (*)(const void *)))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setAcquireFunction:(void *(*)(const void *, NSUInteger (*)(const void *), BOOL))f { FBPInvalid(@"custom pointer functions require importer gating"); }
- (void)setUsesStrongWriteBarrier:(BOOL)b { FBPInvalid(@"custom barriers require importer gating"); }
- (void)setUsesWeakReadAndWriteBarriers:(BOOL)b { FBPInvalid(@"custom barriers require importer gating"); }
@end

// One member. A table links it into its bucket's chain and into a list in insertion order.
@interface FBPHashSlot : NSObject {
    @public
    id value;
    BOOL weak;
    NSUInteger hash;
    FBPHashSlot *nextInBucket, *previous, *next;  // not retained; the table owns every slot it links
}
- (id)initWithObject:(id)o options:(NSUInteger)options;
- (id)object;
@end
@implementation FBPHashSlot
- (id)initWithObject:(id)o options:(NSUInteger)options {
    if ((self = [super init])) {
        weak = (options & 0xff) == 5;
        if (weak) objc_initWeak(&value, o);
        else value = [o retain];
        hash = (options & 0x200) ? FBPPointerHash(o, NULL) : [o hash];
    }
    return self;
}
- (id)object { return weak ? [objc_loadWeakRetained(&value) autorelease] : value; }
- (void)dealloc { if (weak) objc_destroyWeak(&value); else [value release]; [super dealloc]; }
@end

/// Enumerates the slots present when it was created; members that die meanwhile are skipped.
@interface FBPHashEnumerator : NSEnumerator { NSArray *_slots; NSUInteger _index; }
- (id)initWithSlots:(NSArray *)slots;
@end
@implementation FBPHashEnumerator
- (id)initWithSlots:(NSArray *)slots { if ((self = [super init])) _slots = [slots copy]; return self; }
- (id)nextObject { while (_index < [_slots count]) { id o = [[_slots objectAtIndex:_index++] object]; if (o) return o; } return nil; }
- (void)dealloc { [_slots release]; [super dealloc]; }
@end

@interface FBPHashTable () {
    NSUInteger _options;
    FBPHashSlot **_buckets;
    NSUInteger _bucketCount;  // a power of two
    NSUInteger _slotCount;    // linked slots, including weak ones whose object has died
    FBPHashSlot *_first, *_last;
    unsigned long _mutation;
}
@end
@implementation FBPHashTable
- (instancetype)init { return [self initWithOptions:0 capacity:0]; }
- (instancetype)initWithOptions:(NSPointerFunctionsOptions)o capacity:(NSUInteger)c {
    if ((self = [super init])) {
        @try { FBPValidate(o); } @catch (id e) { [self release]; @throw; }
        _options = o;
        _mutation = 1;
        // The capacity is a hint; past this bound the table grows on demand instead.
        [self resizeForCount:MIN(c, (NSUInteger)4096)];
    }
    return self;
}
- (instancetype)initWithPointerFunctions:(NSPointerFunctions *)f capacity:(NSUInteger)c {
    if (![f isMemberOfClass:[FBPPointerFunctions class]]) { [self release]; FBPInvalid(@"only unmodified private-backend pointer functions supported"); return nil; }
    return [self initWithOptions:((FBPPointerFunctions *)(id)f)->_options capacity:c];
}
+ (NSHashTable *)hashTableWithOptions:(NSPointerFunctionsOptions)o { return (id)[[[self alloc] initWithOptions:o capacity:0] autorelease]; }
+ (NSHashTable *)weakObjectsHashTable { return [self hashTableWithOptions:5]; }
- (void)dealloc { [self releaseAllSlots]; free(_buckets); [super dealloc]; }

- (void)releaseAllSlots {
    FBPHashSlot *slot = _first;
    _first = _last = nil;
    _slotCount = 0;
    memset(_buckets, 0, _bucketCount * sizeof(*_buckets));
    // Unlinked first: a member's -dealloc may use the table.
    while (slot) { FBPHashSlot *next = slot->next; [slot release]; slot = next; }
}
- (FBPHashSlot **)bucketForHash:(NSUInteger)hash {
    // Object hashes are often pointers or small integers; fold the high bits into the index.
    return &_buckets[(hash ^ (hash >> 7) ^ (hash >> 16)) & (_bucketCount - 1)];
}
- (void)resizeForCount:(NSUInteger)count {
    NSUInteger bucketCount = 8;
    while (bucketCount < count) bucketCount *= 2;
    FBPHashSlot **buckets = calloc(bucketCount, sizeof(*buckets));
    if (!buckets) [NSException raise:NSMallocException format:@"FBPHashTable: out of memory"];
    free(_buckets);
    _buckets = buckets;
    _bucketCount = bucketCount;
    for (FBPHashSlot *slot = _first; slot; slot = slot->next) {
        FBPHashSlot **bucket = [self bucketForHash:slot->hash];
        slot->nextInBucket = *bucket;
        *bucket = slot;
    }
}
- (void)unlinkSlot:(FBPHashSlot *)slot {
    FBPHashSlot **link = [self bucketForHash:slot->hash];
    while (*link != slot) link = &(*link)->nextInBucket;
    *link = slot->nextInBucket;
    if (slot->previous) slot->previous->next = slot->next; else _first = slot->next;
    if (slot->next) slot->next->previous = slot->previous; else _last = slot->previous;
    --_slotCount;
    [slot release];
}
/// Makes room for one more slot. Dead weak slots are dropped first, so a table with churn does not grow.
- (void)reserveSlot {
    if (_slotCount < _bucketCount) return;
    if ((_options & 0xff) == 5) {
        for (FBPHashSlot *slot = _first, *next; slot; slot = next) {
            next = slot->next;
            id object = objc_loadWeakRetained(&slot->value);
            if (object) [object autorelease];
            else [self unlinkSlot:slot];
        }
    }
    // Leave at least a quarter free, so the sweep above is not repeated for every addition.
    if (_slotCount >= _bucketCount / 4 * 3) [self resizeForCount:_bucketCount * 2];
}
- (FBPHashSlot *)slotForObject:(id)o {
    BOOL identity = (_options & 0x200) != 0;
    NSUInteger h = identity ? FBPPointerHash(o, NULL) : [o hash];
    for (FBPHashSlot *slot = *[self bucketForHash:h]; slot; slot = slot->nextInBucket) {
        if (slot->hash != h) continue;
        id v = [slot object];
        if (v && (v == o || (!identity && [v isEqual:o]))) return slot;
    }
    return nil;
}
/// Every linked slot in insertion order. The array keeps them alive if the table changes.
- (NSArray *)slots {
    NSMutableArray *slots = [NSMutableArray arrayWithCapacity:_slotCount];
    for (FBPHashSlot *slot = _first; slot; slot = slot->next) [slots addObject:slot];
    return slots;
}

- (NSPointerFunctions *)pointerFunctions { return (id)[[[FBPPointerFunctions alloc] initWithOptions:_options] autorelease]; }
- (NSUInteger)count {
    if ((_options & 0xff) != 5) return _slotCount;
    NSUInteger c = 0;
    for (FBPHashSlot *slot = _first; slot; slot = slot->next) if ([slot object]) ++c;
    return c;
}
- (id)member:(id)o { return o ? [[self slotForObject:o] object] : nil; }
- (BOOL)containsObject:(id)o { return [self member:o] != nil; }
- (void)addObject:(id)o {
    if (!o || [self slotForObject:o]) return;
    FBPHashSlot *slot = [[FBPHashSlot alloc] initWithObject:o options:_options];
    [self reserveSlot];
    FBPHashSlot **bucket = [self bucketForHash:slot->hash];
    slot->nextInBucket = *bucket;
    *bucket = slot;
    slot->previous = _last;
    if (_last) _last->next = slot; else _first = slot;
    _last = slot;
    ++_slotCount;
    ++_mutation;
}
- (void)removeObject:(id)o {
    FBPHashSlot *slot = o ? [self slotForObject:o] : nil;
    if (!slot) return;
    ++_mutation;
    [self unlinkSlot:slot];
}
- (void)removeAllObjects { if (_slotCount) { ++_mutation; [self releaseAllSlots]; } }
- (NSArray *)allObjects {
    NSMutableArray *a = [NSMutableArray arrayWithCapacity:_slotCount];
    for (FBPHashSlot *slot = _first; slot; slot = slot->next) { id o = [slot object]; if (o) [a addObject:o]; }
    return [[a copy] autorelease];
}
- (id)anyObject {
    for (FBPHashSlot *slot = _first; slot; slot = slot->next) { id o = [slot object]; if (o) return o; }
    return nil;
}
- (NSEnumerator *)objectEnumerator { return [[[FBPHashEnumerator alloc] initWithSlots:[self slots]] autorelease]; }
- (NSSet *)setRepresentation { return [NSSet setWithArray:[self allObjects]]; }
- (id)copyWithZone:(NSZone *)zone { FBPHashTable *t = [[[self class] allocWithZone:zone] initWithOptions:_options capacity:[self count]]; for (id o in self) [t addObject:o]; return t; }
- (BOOL)intersectsHashTable:(NSHashTable *)t { for (id o in self) if ([t containsObject:o]) return YES; return NO; }
- (BOOL)isSubsetOfHashTable:(NSHashTable *)t { for (id o in self) if (![t containsObject:o]) return NO; return YES; }
- (BOOL)isEqualToHashTable:(NSHashTable *)t { return t && [self count] == [t count] && [self isSubsetOfHashTable:t]; }
- (void)intersectHashTable:(NSHashTable *)t { for (id o in [self allObjects]) if (![t containsObject:o]) [self removeObject:o]; }
- (void)minusHashTable:(NSHashTable *)t { for (id o in [self allObjects]) if ([t containsObject:o]) [self removeObject:o]; }
- (void)unionHashTable:(NSHashTable *)t { for (id o in [t allObjects]) [self addObject:o]; }
- (NSUInteger)countByEnumeratingWithState:(NSFastEnumerationState *)state objects:(id *)buffer count:(NSUInteger)len {
    // extra[0] is the next slot and extra[1] the mutation count at the start. A change made by the last iteration
    // of a batch is noticed only here, when that slot may already be gone. With no slot left the loop is over and the
    // change is harmless: the last observer in a table may remove itself while being notified.
    if (!state->state) {
        state->state = 1;
        state->extra[0] = (unsigned long)_first;
        state->extra[1] = _mutation;
    } else if (state->extra[1] != _mutation) {
        if (state->extra[0]) objc_enumerationMutation(self);
        return 0;
    }
    state->mutationsPtr = &_mutation;
    state->itemsPtr = buffer;
    NSUInteger n = 0;
    FBPHashSlot *slot = (FBPHashSlot *)state->extra[0];
    for (; slot && n < len; slot = slot->next) { id o = [slot object]; if (o) buffer[n++] = o; }
    state->extra[0] = (unsigned long)slot;
    return n;
}
@end
