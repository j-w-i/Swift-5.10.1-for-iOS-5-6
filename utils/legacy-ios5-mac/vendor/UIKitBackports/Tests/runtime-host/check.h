#import <Foundation/Foundation.h>
static int failures;
#define CHECK(condition, ...) do { if (!(condition)) { failures++; \
    fprintf(stderr, "FAIL %s:%d: %s  %s\n", strrchr("/" __FILE__, '/') + 1, __LINE__, #condition, [[NSString stringWithFormat:@"" __VA_ARGS__] UTF8String]); } } while (0)
#define FINISH(name) do { if (failures) { fprintf(stderr, "%s: %d failure(s)\n", name, failures); return 1; } printf("PASS: %s\n", name); return 0; } while (0)
