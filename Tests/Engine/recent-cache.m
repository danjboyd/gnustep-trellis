/* The caches of parsed styles, stylesheets and icon masks have a limit
   that holds (0.14.2). An NSCache's is only a hint: a style was kept for
   every text there had been.
   Prints RECENTCACHE OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"
#import "TRRecentCache+Internal.h"

extern int TRMathSlotsInUse(void);
static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}

int main(void)
{
  @autoreleasepool
    {
      TRRecentCache *c = [[TRRecentCache alloc] initWithLimit: 10];
      BOOL recent = YES, bound = YES;
      [c setObject: @"first" forKey: @"first"];
      for (int i = 0; i < 1000; i++)
        {
          [c setObject: @(i) forKey: @(i)];
          bound = bound && [c count] <= 10;
          for (int k = MAX(0, i - 3); k <= i; k++) recent = recent && [[c objectForKey: @(k)] intValue] == k;
          recent = recent && [[c objectForKey: @"first"] isEqual: @"first"];
        }
      check(bound, @"never more than its limit");
      check(recent, @"the last ones, and one asked for all the time, are there");
      check([c objectForKey: @(500)] == nil, @"an old one isn't");
      [c setObject: @"again" forKey: @(999)];
      check([[c objectForKey: @(999)] isEqual: @"again"], @"set again");

      /* A style for each of 5000 texts, each with an expression to count. */
      int before = TRMathSlotsInUse();
      for (int i = 0; i < 5000; i++)
        @autoreleasepool { [TRStyle styleWithDeclarations: [NSString stringWithFormat: @"width: min(50%%, %dpx)", i] error: NULL]; }
      int kept = TRMathSlotsInUse() - before;
      check(kept >= 256 && kept <= 512, [NSString stringWithFormat: @"5000 texts of declarations: the last are kept parsed (%d)", kept]);

      /* What a cached one gave outlives it. */
      @autoreleasepool { [TRStyle styleWithDeclarations: @"width: min(50%, 7px)" error: NULL]; }
      TRStyle *s = [TRStyle styleWithDeclarations: @"width: min(50%, 7px)" error: NULL];
      for (int i = 0; i < 2000; i++)
        @autoreleasepool { [TRStyle styleWithDeclarations: [NSString stringWithFormat: @"height: min(50%%, %dpx)", i] error: NULL]; }
      check([s.cssText isEqualToString: @"width: min(50%, 7px)"], @"a style whose text has gone from the cache");
    }
  printf("%s\n", failures ? "RECENTCACHE FAIL" : "RECENTCACHE OK");
  return failures != 0;
}
