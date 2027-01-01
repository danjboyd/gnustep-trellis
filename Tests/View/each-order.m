/* An <each>'s new order (0.15, headless): the views, and where they lie,
   follow the data, one the app added stays after the view it was after,
   and the time grows with the number of items, not its square: 2,000 cost
   under three times what 1,000 do. Prints EACHORDER OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#include <time.h>

enum { ROUNDS = 60 };

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *name;
@end
@implementation Item
+ (Item *)named:(NSString *)n { Item *i = [Item new]; i.name = n; return i; }
@end

@interface Model : NSObject
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

static double Now(void)
{
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e3 + t.tv_nsec / 1e6;
}

static TRBoxView *Load(Model *m)
{
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column><label>top</label><each items=\"items\" key=\"name\"><label bind=\"name\"/></each><label>end</label></column>" name: @"t" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [b setFrame: NSMakeRect(0, 0, 400, 300)];
  [b layoutTrellis];
  return b;
}

/* The texts from the top down, by the subviews and by their frames. */
static BOOL Shows(TRBoxView *b, NSString *want)
{
  [TRLoader applyPendingBindings];
  [b layoutTrellis];
  NSMutableArray *views = [NSMutableArray array], *frames = [NSMutableArray array];
  CGFloat last = -1;
  BOOL inPlace = YES;
  for (NSView *v in [b subviews])
    {
      [views addObject: [(NSTextField *)v stringValue]];
      if (NSMinY([v frame]) <= last) inPlace = NO;
      last = NSMinY([v frame]);
      [frames addObject: @(last)];
    }
  NSString *got = [views componentsJoinedByString: @" "];
  if ([got isEqualToString: want] && inPlace) return YES;
  printf("     %s at %s, not %s\n", [got UTF8String], [[frames componentsJoinedByString: @" "] UTF8String], [want UTF8String]);
  return NO;
}

/* A list of n items to reverse, and the least time a reversal took. */
typedef struct { __strong Model *model; __strong TRBoxView *box; double best; } List;

static List Items(NSUInteger n)
{
  Model *m = [Model new];
  NSMutableArray *a = [NSMutableArray array];
  for (NSUInteger i = 0; i < n; i++) [a addObject: [Item named: [NSString stringWithFormat: @"%lu", (unsigned long)i]]];
  m.items = a;
  return (List){ m, Load(m), INFINITY };
}

static void Reverse(List *l)
{
  @autoreleasepool
    {
      l->model.items = [[l->model.items reverseObjectEnumerator] allObjects];
      double t = Now();
      [TRLoader applyPendingBindings];
      l->best = MIN(l->best, Now() - t);
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Model *m = [Model new];
      Item *a = [Item named: @"a"], *b = [Item named: @"b"], *c = [Item named: @"c"], *d = [Item named: @"d"];
      m.items = @[ a, b, c, d ];
      TRBoxView *box = Load(m);
      Expect("as given", Shows(box, @"top a b c d end"));
      m.items = @[ d, c, b, a ];
      Expect("reversed", Shows(box, @"top d c b a end"));
      m.items = @[ c, b, a, d ];
      Expect("the first moved to the end", Shows(box, @"top c b a d end"));
      m.items = @[ [Item named: @"n"], d, a, c ];
      Expect("one added, one gone, the rest moved", Shows(box, @"top n d a c end"));

      NSTextField *own = [[NSTextField alloc] initWithFrame: NSZeroRect];
      [own setStringValue: @"own"];
      NSView *after = [box subviews][2];
      [box addSubview: own positioned: NSWindowAbove relativeTo: after];
      m.items = @[ c, d, a ];
      Expect("a view of the app's stays after the one it was after", Shows(box, @"top c d own a end"));

      /* Turn about, so other work on the machine slows both; the best of
         many rounds, so one quiet moment for each is enough. */
      List one = Items(1000), two = Items(2000);
      for (int i = 0; i < ROUNDS; i++) { Reverse(&one); Reverse(&two); }
      printf("     1000 items %.1f ms, 2000 items %.1f ms: %.1f times\n", one.best, two.best, two.best / one.best);
      Expect("twice the items take under three times as long", two.best < 3 * one.best);
    }
  printf("%s\n", gFail ? "EACHORDER FAIL" : "EACHORDER OK");
  return gFail ? 1 : 0;
}
