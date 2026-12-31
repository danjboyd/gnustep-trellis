/* min(), max() and clamp() of px and % (0.14.2): an expression is kept
   while a style has it, shared by its text, and goes with the last: a
   style that changes for hours doesn't fill the table, nor slow down.
   Prints MATHTABLE OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"

extern int TRMathSlotsInUse(void), TRMathTextsKnown(void);
static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}
/* Not a new style's first declarations: those are kept parsed, by text. */
static TRStyle *S(NSString *d)
{
  TRStyle *s = [TRStyle styleWithDeclarations: @"flex-shrink: 0" error: NULL];
  [s applyDeclarations: d error: NULL];
  return s;
}
static double Width(TRNode *root, TRNode *n, double w)
{
  [root layoutWithAvailableSize: TRSizeMake(w, 100)];
  return n.layoutFrame.width;
}

int main(void)
{
  int before = TRMathSlotsInUse(), texts = TRMathTextsKnown();
  @autoreleasepool
    {
      TRNode *a = [TRNode nodeWithStyle: @"width: min(50%, 300px); height: clamp(10px, 5%, 40px)" children: nil];
      TRNode *root = [TRNode nodeWithStyle: @"align-items: flex-start" children: @[ a ]];
      a.pixelScale = root.pixelScale = 0;
      int one = TRMathSlotsInUse();
      check(one - before == 2, @"two expressions");
      BOOL right = YES;
      for (int i = 0; i < 2000; i++) @autoreleasepool { double w = 100 + i * 0.5; right = right && fabs(Width(root, a, w) - MIN(w / 2, 300)) < 0.01; }
      check(right && TRMathSlotsInUse() == one, @"a parent of 2000 sizes: no more");
      for (int i = 0; i < 2000; i++)
        @autoreleasepool {
          a.style = S([NSString stringWithFormat: @"width: min(50%%, %dpx)", i + 1]);
          right = right && fabs(Width(root, a, 1000) - MIN(500, i + 1)) < 0.01;
        }
      check(right, @"2000 values one after the other are right");
      int then = TRMathSlotsInUse() - before;
      for (int i = 0; i < 20000; i++) @autoreleasepool { a.style = S([NSString stringWithFormat: @"width: min(50%%, %d.5px)", i + 1]); }
      check(then <= 3 && TRMathSlotsInUse() - before <= 3, @"...and 20,000 more keep no more than those");
      int others = TRMathSlotsInUse();
      TRStyle *mine = [TRStyle styleWithDeclarations: @"width: 1px" error: NULL];
      for (int i = 0; i < 2000; i++)
        @autoreleasepool {
          [mine applyDeclarations: [NSString stringWithFormat: @"width: max(10%%, %dpx); margin: min(1%%, %dpx) max(2%%, %dpx)", i + 1, i + 1, i + 1] error: NULL];
          [mine applyDeclarations: [NSString stringWithFormat: @"margin-inline-start: min(3%%, %dpx)", i + 1] error: NULL];
        }
      check(TRMathSlotsInUse() - others <= 5, @"...none when one style is set again and again");
      check([mine.cssText rangeOfString: @"max(10%, 2000px)"].location != NSNotFound, @"...which says what it has");
    }
  check(TRMathSlotsInUse() - before <= 2, @"none once the styles are gone, but the first two, kept parsed");
  check(TRMathTextsKnown() - texts <= 2, [NSString stringWithFormat: @"...nor their texts (%d)", TRMathTextsKnown() - texts]);

  @autoreleasepool
    {
      TRStyle *copy = nil;
      @autoreleasepool { copy = [S(@"width: min(50%, 77px)") copy]; }
      for (int i = 0; i < 50; i++) S([NSString stringWithFormat: @"height: min(1%%, %dpx)", i]);
      TRNode *n = [TRNode nodeWithStyle: @"" children: nil], *root = [TRNode nodeWithStyle: @"" children: @[ n ]];
      n.style = copy;
      check(fabs(Width(root, n, 400) - 77) < 0.01, @"a copy outlives its original");
      @autoreleasepool { n.style = S(@"padding-left: 1px"); }
      TRStyle *to = [TRStyle new];
      @autoreleasepool { to.width = S(@"width: min(50%, 88px)").width; }
      for (int i = 0; i < 50; i++) @autoreleasepool { S([NSString stringWithFormat: @"height: min(2%%, %dpx)", i]); }
      n.style = to;
      check(fabs(Width(root, n, 400) - 88) < 0.01, @"a value read from a style outlives it");
      TRStyle *rtl = S(@"margin-inline-start: min(50%, 33px)");
      n.style = rtl;
      [root layoutWithAvailableSize: TRSizeMake(400, 100) direction: TRDirectionLTR];
      double left = n.layoutFrame.x;
      n.style = S(@"margin-inline-start: min(50%, 33px); width: 100px");
      [root layoutWithAvailableSize: TRSizeMake(400, 100) direction: TRDirectionRTL];
      check(left == 33 && n.layoutFrame.x == 267, @"logical sides, both directions");
      n.style = S(@"margin-inline-start: min(50%, 34px); margin-left: 5px; width: min(90%, 100px)");
      for (int i = 0; i < 50; i++) @autoreleasepool { S([NSString stringWithFormat: @"height: min(3%%, %dpx)", i]); }
      [root layoutWithAvailableSize: TRSizeMake(400, 100) direction: TRDirectionRTL];
      check(n.layoutFrame.x == 266, @"one that only right to left has");
    }

  /* Styles made and dropped on several threads. */
  __block int wrong = 0;
  NSMutableArray *threads = [NSMutableArray array];
  NSCondition *done = [NSCondition new];
  __block int left = 4;
  for (int t = 0; t < 4; t++)
    {
      NSThread *th = [[NSThread alloc] initWithBlock: ^{
        int bad = 0;
        for (int i = 0; i < 3000; i++)
          @autoreleasepool {
            int px = 1 + (i * (t + 1)) % 40;   /* shared with the others now and then */
            TRNode *n = [TRNode nodeWithStyle: [NSString stringWithFormat: @"width: min(50%%, %dpx)", px] children: nil];
            TRNode *root = [TRNode nodeWithStyle: @"" children: @[ n ]];
            if (fabs(Width(root, n, 400) - px) > 0.01) bad++;
          }
        [done lock];
        wrong += bad;
        left--;
        [done signal];
        [done unlock];
      }];
      [threads addObject: th];
      [th start];
    }
  [done lock];
  while (left > 0) [done wait];
  [done unlock];
  check(wrong == 0, @"four threads with the same texts");
  printf("%s\n", failures ? "MATHTABLE FAIL" : "MATHTABLE OK");
  return failures != 0;
}
