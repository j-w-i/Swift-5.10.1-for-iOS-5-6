// Shared fixture for the host tests: a data source over arrays of strings, whose cells remember their item.
#import "PSTCollectionView.h"

extern int HostFailures;
#define CHECK(condition, ...) do { if (!(condition)) { HostFailures++; \
    printf("  FAIL %s:%d: %s\n", __FILE_NAME__, __LINE__, [NSString stringWithFormat:@"" __VA_ARGS__].UTF8String); } } while (0)
/// Runs `body`; an exception it does not expect counts as a failure.
void HostScenario(const char *name, void (^body)(void));
/// The exception `body` raises, or nil.
NSException *HostExceptionFrom(void (^body)(void));
int HostFinish(void);

static inline NSIndexPath *Path(NSInteger section, NSInteger item) { return [NSIndexPath indexPathForRow:item inSection:section]; }

@interface HostCell : PSTCollectionViewCell
@property (nonatomic, copy) NSString *text;
@end
@interface HostHeader : PSTCollectionReusableView
@property (nonatomic, copy) NSString *text;
@end

@interface HostSource : NSObject <PSTCollectionViewDataSource, PSTCollectionViewDelegate>
@property (nonatomic, strong) NSMutableArray *sections;   // NSMutableArray<NSMutableArray<NSString *> *>
@property (nonatomic, strong) NSMutableArray *titles;     // one header text per section
@property (nonatomic, strong) NSMutableArray *log;        // delegate callbacks, as text
@property (nonatomic) BOOL refuseSelection, refuseDeselection;
- (id)initWithCounts:(NSArray *)counts;
@end

/// A 320x480 view over `source`, one 320-wide row per item, already laid out.
PSTCollectionView *HostCollectionView(HostSource *source, PSTCollectionViewFlowLayout *layout);
PSTCollectionViewFlowLayout *HostRowLayout(CGFloat height);
/// Checks that exactly the items in the viewport are on screen, each at its index path and frame, with no strays.
void HostCheckConsistent(PSTCollectionView *view, HostSource *source, NSString *context);
void HostTouch(PSTCollectionView *view, CGPoint down, CGPoint up);
