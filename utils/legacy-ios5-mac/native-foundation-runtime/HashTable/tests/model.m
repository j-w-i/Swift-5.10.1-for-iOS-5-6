// FBPHashTable against a plain list model, with no native NSHashTable needed. Compile without ARC.
#import "../private/FBPHashTable.h"
#include <stdio.h>
#include <stdlib.h>
#include <time.h>

@interface FBPHashTable (Testing)
- (NSArray *)slots;
@end

static NSUInteger checks;
#define CHECK(x) do { ++checks; if (!(x)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #x); exit(1); } } while (0)

@interface Value : NSObject { @public int key; }
@end
@implementation Value
- (NSUInteger)hash { return key % 5; }  // collide on purpose
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[Value class]] && ((Value *)o)->key == key; }
@end
static Value *MakeValue(int key) { Value *v = [[[Value alloc] init] autorelease]; v->key = key; return v; }

/// Strong and weak tables, by equality and by pointer, under random additions and removals.
static void Random(NSUInteger options, unsigned seed) {
    srand(seed);
    BOOL identity = (options & 0x200) != 0;
    NSMutableArray *pool = [NSMutableArray array], *model = [NSMutableArray array];
    for (int i = 0; i < 60; i++) [pool addObject:MakeValue(i % 40)];  // some are equal but distinct
    FBPHashTable *table = [[FBPHashTable alloc] initWithOptions:options capacity:0];
    for (int step = 0; step < 2000; step++) {
        Value *v = [pool objectAtIndex:rand() % [pool count]];
        NSUInteger found = identity ? [model indexOfObjectIdenticalTo:v] : [model indexOfObject:v];
        CHECK([table containsObject:v] == (found != NSNotFound));
        CHECK([table member:v] == (found == NSNotFound ? nil : [model objectAtIndex:found]));
        int action = rand() % 100;
        if (action < 55) { [table addObject:v]; if (found == NSNotFound) [model addObject:v]; }
        else if (action < 99) { [table removeObject:v]; if (found != NSNotFound) [model removeObjectAtIndex:found]; }
        else { [table removeAllObjects]; [model removeAllObjects]; }
        CHECK([table count] == [model count]);
        if (step % 50) continue;
        CHECK([[table allObjects] isEqual:model]);
        CHECK([[[table objectEnumerator] allObjects] isEqual:model]);
        NSMutableArray *fast = [NSMutableArray array];
        for (id o in table) [fast addObject:o];
        CHECK([fast isEqual:model]);
        CHECK([table anyObject] == ([model count] ? [model objectAtIndex:0] : nil));
        FBPHashTable *copy = [[table copy] autorelease];
        CHECK([copy isEqualToHashTable:(id)table] && [[copy allObjects] isEqual:model]);
    }
    [table release];
}

/// Adding short-lived objects must not accumulate dead slots.
static void WeakChurn(void) {
    FBPHashTable *table = [[FBPHashTable alloc] initWithOptions:5 capacity:0];
    Value *survivor = [[Value alloc] init];
    survivor->key = -5;
    @autoreleasepool { [table addObject:survivor]; }
    for (int i = 0; i < 5000; i++) @autoreleasepool { [table addObject:MakeValue(i)]; }
    @autoreleasepool {
        CHECK([[table slots] count] <= 16);
        CHECK([[table allObjects] count] == 1 && [table anyObject] == survivor && [table count] == 1);
    }
    [survivor release];
    @autoreleasepool { CHECK([table count] == 0 && [table anyObject] == nil); }
    [table release];
}

static BOOL Raises(FBPHashTable *table, int changeAt) {
    @try {
        int i = 0;
        for (id o in table) { (void)o; if (i++ == changeAt) [table removeObject:[table anyObject]]; }
    } @catch (id e) { return YES; }
    return NO;
}
/// A change on any iteration but the last raises, including at the end of a 16-object batch.
static void MutationWhileEnumerating(void) {
    for (int changeAt = 0; changeAt < 39; changeAt++) @autoreleasepool {
        FBPHashTable *table = [[[FBPHashTable alloc] initWithOptions:0 capacity:0] autorelease];
        for (int i = 0; i < 40; i++) [table addObject:MakeValue(i)];
        CHECK(Raises(table, changeAt));
    }
    // Removing on the final iteration, for example the only observer removing itself, does not.
    const int counts[] = { 1, 2, 15, 16, 17, 32, 40 };
    for (size_t c = 0; c < sizeof(counts) / sizeof(counts[0]); c++) @autoreleasepool {
        FBPHashTable *table = [[[FBPHashTable alloc] initWithOptions:0 capacity:0] autorelease];
        for (int i = 0; i < counts[c]; i++) [table addObject:MakeValue(i)];
        CHECK(!Raises(table, counts[c] - 1));
        CHECK([table count] == (NSUInteger)counts[c] - 1);
    }
}

@interface Reentrant : NSObject { @public FBPHashTable *table; }
@end
@implementation Reentrant
- (void)dealloc { [table addObject:@"left behind"]; [table removeObject:@"absent"]; [super dealloc]; }
@end
static void ReentrantRemoval(void) {
    FBPHashTable *table = [[FBPHashTable alloc] initWithOptions:0 capacity:0];
    @autoreleasepool {
        for (int i = 0; i < 3; i++) { Reentrant *r = [[Reentrant alloc] init]; r->table = table; [table addObject:r]; [r release]; }
    }
    @autoreleasepool { [table removeAllObjects]; }
    CHECK([table count] == 1 && [table containsObject:@"left behind"]);
    [table release];
}

static double Milliseconds(int count) {
    NSMutableArray *objects = [NSMutableArray array];
    for (int i = 0; i < count; i++) [objects addObject:[[[NSObject alloc] init] autorelease]];
    clock_t start = clock();
    FBPHashTable *table = [[FBPHashTable alloc] initWithOptions:0x205 capacity:0];
    for (id o in objects) [table addObject:o];
    for (id o in objects) CHECK([table containsObject:o]);
    for (id o in objects) [table removeObject:o];
    [table release];
    return (double)(clock() - start) * 1000 / CLOCKS_PER_SEC;
}

int main(void) {
    @autoreleasepool {
        const NSUInteger options[] = { 0, 5, 0x200, 0x205 };
        for (int i = 0; i < 4; i++) for (unsigned seed = 1; seed <= 5; seed++) @autoreleasepool { Random(options[i], seed); }
        WeakChurn();
        MutationWhileEnumerating();
        ReentrantRemoval();
        printf("hash table: %lu checks, 0 failures; add, find and remove 5000 weak objects: %.1f ms\n",
               (unsigned long)checks, Milliseconds(5000));
    }
    return 0;
}
