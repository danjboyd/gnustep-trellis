/* -tr-spring as a curve (0.21, headless): the curve against the motion's
   equation, where it ends, a painted value sent elsewhere on its way (no
   jump in place or speed), values kept in range, glides, completions.
   Prints SPRING OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "../../Source/View/TRBoxView+Internal.h"
#import "../../Source/Engine/TRMotion.h"
#import "../../Source/Engine/TRTransform.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static TRBoxView *gRoot;
static NSWindow *gWin;
static BOOL Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"s" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); gFail++; return NO; }
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 200)];
  [gRoot layoutTrellis];
  return YES;
}
static TRBoxView *V(NSString *i) { return (TRBoxView *)[TRLoader viewWithIdentifier: i inView: gRoot]; }
static void Clock(double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [gRoot stepLayoutAnimation]; }
static void Put(NSString *c, BOOL on) { [gRoot setTrellisClass: c enabled: on forSubview: V(@"a")]; [gRoot layoutTrellisAnimated]; }
static double Turn(void)
{
  TRTransform t = { 1, 1, 0 };
  TRTransformFromString([V(@"a") tr_paint][@"transform"], &t, NULL);
  return t.degrees;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRTiming f;
      BOOL read = TRTimingFromString(@"-tr-spring", &f) && f.spring && f.bounce == 0 && TRTimingFromString(@" -TR-SPRING( .3 ) ", &f) && f.bounce == 0.3;
      for (NSString *s in @[ @"-tr-spring()", @"-tr-spring(1)", @"-tr-spring(-0.1)", @"-tr-spring(0.2, 1)", @"-tr-spring(nan)", @"-tr-springs", @"spring" ])
        if (TRTimingFromString(s, NULL)) read = NO;
      Expect("-tr-spring and -tr-spring(0.3), nothing else", read);

      /* x'' = w^2 (1 - x) - 2 z w x', from the curve's own values. What's
         given out at the end is under a thousandth of the way, so the
         check is on the first half, where it's under a tenth of that. */
      BOOL holds = YES, ends = YES, over = YES, small = YES;
      for (int b = 0; b < 10; b++)
        {
          TRTiming s = { 0, 0, 0, 0, 1, b / 10.0 };
          double z = 1 - s.bounce, w = 9.2335 / z, h = 1e-4, most = 0;
          for (double t = 0.02; t < 0.5; t += 0.01)
            {
              double x0 = TRTimingAt(s, t - h), x = TRTimingAt(s, t), x1 = TRTimingAt(s, t + h);
              double a = (x1 - 2 * x + x0) / (h * h), v = (x1 - x0) / (2 * h), want = w * w * (1 - x) - 2 * z * w * v;
              if (fabs(a - want) > 0.01 * w * w) holds = NO;
            }
          for (double t = 0; t <= 1; t += 0.001) most = MAX(most, TRTimingAt(s, t));
          if (TRTimingAt(s, 0) != 0 || TRTimingAt(s, 1) != 1 || TRTimingAt(s, 2) != 1 || fabs(TRTimingAt(s, 0.9999) - 1) > 0.0001) ends = NO;
          /* The first swing goes past by e^(-pi z / sqrt(1 - z^2)). */
          double past = b ? exp(-M_PI * z / sqrt(1 - z * z)) : 0;
          if (fabs(most - 1 - past) > 0.01) over = NO;
          if (fabs(TRTimingPush(s, 1)) > 1e-9 || TRTimingPush(s, 0) != 0 || fabs(TRTimingPush(s, 1e-5) / 1e-5 - 1) > 0.01) small = NO;
        }
      Expect("the curve is a damped spring's", holds);
      Expect("...from 0 to 1, there when the time is over", ends);
      Expect("...past the end by as much as its bounce says, none for none", over);
      Expect("...and a push starts at its speed and ends at nothing", small);

      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin orderFront: nil];
      [TRBoxView setReducesMotionOverride: @NO];
      [TRBoxView setAnimationTimeOverride: @100];
      NSString *page = @"<box style=\"width: 400px; height: 200px\"><style>.a { position: absolute; left: 0; top: 0; width: 100px; height: 20px; opacity: 1; background-color: #000000; transition: %@; }"
        @".a.on { transform: rotate(100deg); } .a.far { transform: rotate(-40deg); } .a.wide { width: 200px; } .a.none { width: 0; } .a.dim { opacity: 0; background-color: #ffffff; }</style><box id=\"a\" no-outlet=\"yes\" class=\"a\"/></box>";

      Load([NSString stringWithFormat: page, @"transform 1s -tr-spring(0.4)"]);
      Put(@"on", YES);
      Clock(100.2);
      double at = Turn();
      Expect("a transition by it", fabs(at - 100 * TRTimingAt((TRTiming){ 0, 0, 0, 0, 1, 0.4 }, 0.2)) < 0.01 && at > 30);
      Clock(100.199);
      double before = (at - Turn()) / 0.001;
      Clock(100.2);
      Put(@"far", YES);
      double same = Turn();
      Clock(100.201);
      double after = (Turn() - same) / 0.001;
      printf("     %.1f deg/s before, %.1f after\n", before, after);
      Expect("sent elsewhere on its way: from where it is", fabs(same - at) < 0.01);
      Expect("...at the speed it has", before > 50 && fabs(after - before) < 0.05 * fabs(before) + 15);
      Clock(100.7);
      Expect("...and on to there, in all of its time", Turn() != 0 && [gRoot tr_paintMotionCount] == 1);
      Clock(101.21);
      Expect("......over by then", Turn() == -40 && [gRoot tr_paintMotionCount] == 0);

      Load([NSString stringWithFormat: page, @"transform 1s ease"]);
      Put(@"on", YES);
      Clock(101.5);
      at = Turn();
      Put(@"on", NO);
      Clock(101.501);
      Expect("a curve turned back: from rest, as before", Turn() < at);

      /* Past the end, a colour and an opacity stay ones. */
      [TRBoxView setAnimationTimeOverride: @200];
      Load([NSString stringWithFormat: page, @"all 1s -tr-spring(0.8)"]);
      Put(@"dim", YES);
      BOOL inside = YES;
      for (double t = 0; t < 1; t += 0.01)
        {
          Clock(200 + t);
          NSDictionary *d = [V(@"a") tr_paint];
          double o = [d[@"opacity"] doubleValue];
          NSColor *c = [TRColorFromCSS(d[@"background-color"]) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          if (c == nil || o < 0 || o > 1 || [c redComponent] < 0 || [c redComponent] > 1) inside = NO;
        }
      Expect("opacity and colours stay in range", inside);

      /* A glide: past its width and back; never below nothing. */
      [TRBoxView setAnimationTimeOverride: @300];
      Load([NSString stringWithFormat: page, @"width 1s -tr-spring(0.5)"]);
      Put(@"wide", YES);
      double most = 0, least = 1000;
      for (double t = 0; t < 1.05; t += 0.01) { Clock(300 + t); most = MAX(most, NSWidth([V(@"a") frame])); }
      Expect("a width goes past and comes back", most > 205 && NSWidth([V(@"a") frame]) == 200);
      Put(@"none", YES);
      for (double t = 0; t < 1.05; t += 0.01) { Clock(301.05 + t); least = MIN(least, NSWidth([V(@"a") frame])); }
      Expect("...to nothing, and not below", least == 0);

      [TRBoxView setAnimationTimeOverride: @400];
      Load(@"<column style=\"width: 400px; -tr-layout-transition: 1s -tr-spring(0.5)\"><box id=\"b\" no-outlet=\"yes\" style=\"height: 20px\"/><box id=\"a\" no-outlet=\"yes\" style=\"height: 20px\"/></column>");
      [V(@"b") setStyleDeclarations: @"height: 120px"];
      [gRoot layoutTrellisAnimated];
      most = 0;
      for (double t = 0; t < 1.05; t += 0.01) { Clock(400 + t); most = MAX(most, NSMinY([V(@"a") frame])); }
      Expect("-tr-layout-transition takes one", most > 125 && NSMinY([V(@"a") frame]) == 120);

      /* The time is when it's over. */
      [TRBoxView setAnimationTimeOverride: @500];
      Load([NSString stringWithFormat: page, @"opacity 0s"]);
      __block int told = 0;
      [gRoot animate: @"1s -tr-spring(0.6)" changes: ^{ [gRoot setTrellisClass: @"on" enabled: YES forSubview: V(@"a")]; } completion: ^(BOOL done) { told = done ? 1 : -1; }];
      Clock(500.98);
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
      BOOL early = told != 0;
      Clock(501.001);
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
      Expect("a completion comes when the time is over, not before", !early && told == 1);

      [TRBoxView setReducesMotionOverride: nil];
      [TRBoxView setAnimationTimeOverride: nil];
      [gWin close];
    }
  printf("%s\n", gFail ? "SPRING FAIL" : "SPRING OK");
  return gFail ? 1 : 0;
}
