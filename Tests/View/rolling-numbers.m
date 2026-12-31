/* -tr-content-transition: numeric (0.21, headless): which digits roll and
   which way, in several scripts and formats; what's drawn on the way;
   the value and size new at once; and when nothing rolls.
   Prints ROLLINGNUMBERS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
#import "../../Source/View/TRRollingCell.h"
#import "../../Source/Engine/TRRollDigits.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* "from>to" with what goes and comes in brackets, and the way. */
static NSString *Marked(NSString *s, NSIndexSet *which)
{
  NSMutableString *o = [NSMutableString string];
  for (NSUInteger i = 0; i < [s length]; i++)
    [o appendFormat: [which containsIndex: i] ? @"[%C]" : @"%C", [s characterAtIndex: i]];
  return o;
}
static NSString *Roll(NSString *a, NSString *b, NSString *point)
{
  NSIndexSet *g = nil, *c = nil;
  BOOL up = NO;
  if (!TRRollDigits(a, b, point, &g, &c, &up)) return @"none";
  return [NSString stringWithFormat: @"%@ %@ %@", Marked(a, g), Marked(b, c), up ? @"up" : @"down"];
}
static void Rolls(NSString *a, NSString *b, NSString *point, NSString *want)
{
  NSString *got = Roll(a, b, point);
  Expect([[NSString stringWithFormat: @"%@ to %@", a, b] UTF8String], [got isEqualToString: want]);
  if (![got isEqualToString: want]) printf("     %s\n", [got UTF8String]);
}

@interface Model : NSObject
@property (nonatomic) NSInteger count;
@end
@implementation Model
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static BOOL Load(NSString *style, NSString *text)
{
  NSError *err = nil;
  NSString *src = [NSString stringWithFormat: @"<column style=\"width: 300px; height: 100px; background-color: #ffffff; align-items: flex-start\"><label id=\"n\" no-outlet=\"yes\" style=\"color: #000000; font-size: 30px; %@\">%@</label></column>", style, text];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"r" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); gFail++; return NO; }
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 300, 100)];
  [gRoot layoutTrellis];
  [gWin display];
  return YES;
}
static NSTextField *N(void) { return (NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: gRoot]; }
static double Offset(void) { return [(TRRollingCell *)[N() cell] trellisRollOffset]; }
static void Set(NSString *s) { [N() setStringValue: s]; [gRoot invalidateSubview: N()]; [gRoot layoutTrellis]; }
static void Clock(double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [gRoot stepLayoutAnimation]; }
static NSBitmapImageRep *Shoot(void)
{
  [gWin display];
  NSBitmapImageRep *b = [gRoot bitmapImageRepForCachingDisplayInRect: [gRoot bounds]];
  [gRoot cacheDisplayInRect: [gRoot bounds] toBitmapImageRep: b];
  return b;
}
static double Dark(NSBitmapImageRep *b, NSInteger x, NSInteger y)
{
  return 1 - [[[b colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace] greenComponent];
}
/* The sum of what differs between two pictures, from x to x (points). */
static double Differs(NSBitmapImageRep *a, NSBitmapImageRep *b, double from, double to)
{
  double k = [a pixelsWide] / 300.0, sum = 0;
  for (NSInteger x = (NSInteger)(from * k); x < (NSInteger)(to * k); x++)
    for (NSInteger y = 0; y < [a pixelsHigh]; y++) sum += fabs(Dark(a, x, y) - Dark(b, x, y));
  return sum;
}
/* The middle of what's dark, down from the top, in points. */
static double Middle(NSBitmapImageRep *a, double from, double to)
{
  double k = [a pixelsWide] / 300.0, sum = 0, all = 0;
  for (NSInteger x = (NSInteger)(from * k); x < (NSInteger)(to * k); x++)
    for (NSInteger y = 0; y < [a pixelsHigh]; y++) { double d = Dark(a, x, y); all += d; sum += d * y; }
  return all > 0 ? sum / all / k : -1;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Rolls(@"41", @"42", @".", @"4[1] 4[2] up");
      Rolls(@"42", @"41", @".", @"4[2] 4[1] down");
      Rolls(@"9", @"10", @".", @"[9] [1][0] up");
      Rolls(@"1,000 items", @"999 items", @".", @"[1][,][0][0][0] items [9][9][9] items down");
      Rolls(@"$1,234.50", @"$1,235.75", @".", @"$1,23[4].[5][0] $1,23[5].[7][5] up");
      Rolls(@"1.234,50", @"1.235,5", @",", @"1.23[4],5[0] 1.23[5],5 up");
      Rolls(@"-5", @"-3", @".", @"-[5] -[3] up");
      Rolls(@"-5\u00b0", @"3\u00b0", @".", @"-[5]\u00b0 [3]\u00b0 up");
      Rolls(@"12:59", @"13:00", @".", @"1[2]:[5][9] 1[3]:[0][0] up");
      Rolls(@"1\u202f234", @"1\u202f334", @",", @"1\u202f[2]34 1\u202f[3]34 up");
      Rolls(@"0.9", @"0.10", @".", @"0.[9] 0.[1][0] down");
      Rolls(@"1.5", @"1.25", @",", @"1.[5] 1.[2][5] down");
      Rolls(@"\u0664\u0661", @"\u0664\u0663", @".", @"\u0664[\u0661] \u0664[\u0663] up");
      Rolls(@"\u096f", @"\u0967\u0966", @".", @"[\u096f] [\u0967][\u0966] up");
      Rolls(@"3 of 10 done", @"4 of 10 left", @".", @"[3] of 10 done [4] of 10 left up");
      Rolls(@"none", @"some", @".", @"none");
      Rolls(@"none", @"3", @".", @"none");
      Rolls(@"3 left", @"3 gone", @".", @"none");
      Rolls(@"1 of 2", @"3", @".", @"none");

      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 100) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin orderFront: nil];
      [TRBoxView setReducesMotionOverride: @NO];
      [TRBoxView setAnimationTimeOverride: @100];

#define ROLL @"-tr-content-transition: numeric 1s linear;"
      Load(ROLL, @"41");
      Expect("nothing rolls at first", Offset() == 0);
      NSBitmapImageRep *was = Shoot();
      double w = NSWidth([N() frame]), half = w / 2;
      Set(@"42");
      Expect("a new number: the value is there at once", [[N() stringValue] isEqualToString: @"42"] && fabs(Offset() - 1) < 0.001);
      NSBitmapImageRep *first = Shoot();
      Expect("...and drawn as it was", Differs(was, first, 0, 300) < 2);
      Clock(100.5);
      Expect("...then drawn again as time goes", [N() needsDisplay]);
      NSBitmapImageRep *mid = Shoot();
      Expect("half way", fabs(Offset() - 0.5) < 0.001);
      Clock(100.75);
      NSBitmapImageRep *late = Shoot();
      Clock(101.01);
      NSBitmapImageRep *end = Shoot();
      Expect("over", Offset() == 0);
      Load(ROLL, @"42");
      NSBitmapImageRep *plain = Shoot();
      Expect("...as a label that never rolled", Differs(end, plain, 0, 300) == 0);
      Expect("the digit that stays never moves", Differs(mid, plain, 0, half - 1) < 2 && Differs(late, plain, 0, half - 1) < 2);
      Expect("the one that changes does", Differs(mid, plain, half, w) > 20 && Differs(mid, was, half, w) > 20);
      double low = Middle(late, half, w), there = Middle(plain, half, w);
      printf("     middles: %.1f late, %.1f at the end\n", low, there);
      Expect("growing: up from below", low > there + 1);

      [TRBoxView setAnimationTimeOverride: @200];
      Set(@"41");
      Clock(200.9);     /* what goes is out of the picture */
      Expect("shrinking: down from above", Offset() < 0 && Middle(Shoot(), half, w) < Middle(was, half, w) - 1);
      Set(@"57");
      Expect("another on the way: starts from the last value", fabs(Offset() - 1) < 0.001 && [[N() stringValue] isEqualToString: @"57"]);
      Clock(202);

      Set(@"1234");
      Expect("the size is new at once", NSWidth([N() frame]) > 1.8 * w && Offset() != 0);
      Clock(204);

      /* Kept to its line: nothing of a passing digit outside the label. */
      Load(ROLL @"height: 90px;", @"1");
      Set(@"8");
      Clock(204.3);
      mid = Shoot();
      Clock(210);
      end = Shoot();
      double k = [mid pixelsWide] / 300.0, out = 0, top = 1e9, bottom = 0;
      for (NSInteger y = 0; y < [end pixelsHigh]; y++) for (NSInteger x = 0; x < 60 * k; x++) if (Dark(end, x, y) > 0.5) { top = MIN(top, y); bottom = MAX(bottom, y); }
      for (NSInteger y = 0; y < [mid pixelsHigh]; y++)
        if (y < top - 10 * k || y > bottom + 12 * k)     /* the line's own room */
          for (NSInteger x = 0; x < 60 * k; x++) out += Dark(mid, x, y);
      Expect("cut off at the line's edges", out < 0.5);
      Clock(210);

      Load(ROLL @"width: 200px; text-align: right;", @"100");
      was = Shoot();
      Set(@"99");
      Expect("right-aligned: starts where it was", Offset() == -1 && Differs(was, Shoot(), 0, 300) < 2);
      Clock(212);

      Load(ROLL @"align-self: flex-end; text-align: right;", @"100");
      was = Shoot();
      Set(@"99");
      Expect("...in a label that gets narrower too", Differs(was, Shoot(), 300 - NSWidth([N() frame]) + 1, 300) < 2);
      Clock(214);

      /* What doesn't roll. */
      Load(@"", @"1"); Set(@"2");
      Expect("no roll without the property", Offset() == 0);
      Load(ROLL, @"some"); Set(@"none");
      Expect("...or a number", Offset() == 0);
      Load(ROLL @"width: 30px;", @"123456"); 
      was = Shoot();
      Set(@"123457");
      Expect("cut short: just changes", Differs(was, Shoot(), 0, 300) < 2 && [[N() stringValue] isEqualToString: @"123457"]);
      Load(@"-tr-content-transition: none;", @"1"); Set(@"2");
      Expect("...with none", Offset() == 0);
      [TRBoxView setReducesMotionOverride: @YES];
      Load(ROLL, @"1"); Set(@"2");
      Expect("...under reduced motion", Offset() == 0);
      [TRBoxView setReducesMotionOverride: @NO];
      Set(@"3");
      Expect("......and does again after it", Offset() == 1);

      /* From a binding, by the layout it asks for itself. */
      Model *model = [Model new];
      model.count = 7;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column style=\"width: 300px; height: 100px\"><label id=\"n\" no-outlet=\"yes\" bind=\"count\" style=\"-tr-content-transition: numeric 1s\"/></column>" name: @"b" error: NULL];
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = model;
      gRoot = [TRLoader loadDocument: d owner: nil options: o error: NULL];
      [gRoot setFrame: NSMakeRect(0, 0, 300, 100)];
      [gWin setContentView: gRoot];
      [gRoot layoutTrellis];
      [gWin display];
      model.count = 8;
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
      printf("     bound: %s, %g\n", [[N() stringValue] UTF8String], Offset());
      Expect("a bound number rolls", Offset() == 1 && [[N() stringValue] isEqualToString: @"8"]);
      [gWin display];
      Clock(214.5);
      Expect("...drawn again with no style of its own to set", [N() needsDisplay]);

      [TRBoxView setReducesMotionOverride: nil];
      [TRBoxView setAnimationTimeOverride: nil];
      [gWin close];
    }
  printf("%s\n", gFail ? "ROLLINGNUMBERS FAIL" : "ROLLINGNUMBERS OK");
  return gFail ? 1 : 0;
}
