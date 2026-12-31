/* A disclosure the user opens or closes moves what's below it over 200 ms
   (GNOME's and WinUI's expanders animate), stepped frame by frame on a
   fixed clock; under reduced motion it jumps; the window's own layouts
   (a resize) still don't animate. Prints DISCMOTION OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>   /* sel_isEqual on Cocoa */
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"

static NSString *const kSpec =
  @"<column id=\"root\" style=\"padding: 8px; gap: 8px\">\n"
  @"  <disclosure title=\"More\"><label>Hidden until opened.</label><label>A second line.</label></disclosure>\n"
  @"  <label id=\"below\">Below</label>\n"
  @"</column>\n";

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void)
{
  for (int i = 0; i < 5; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static void Step(TRBoxView *root, double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [root stepLayoutAnimation]; }

static NSButton *Toggle(NSView *v)
{
  if ([v isKindOfClass: [NSButton class]] && [(NSButton *)v target] != nil
      && sel_isEqual([(NSButton *)v action], @selector(toggle:))) return (NSButton *)v;
  for (NSView *s in [v subviews]) { NSButton *b = Toggle(s); if (b) return b; }
  return nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      [TRBoxView setAnimationTimeOverride: @0];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"disclosure-motion.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 300)
                                                  styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root layoutTrellis];
      Turn();
      NSView *below = [TRLoader viewWithIdentifier: @"below" inView: root];
      NSButton *t = Toggle(root);
      Expect("the disclosure has its toggle", t != nil);
      if (t == nil) { printf("DISCMOTION FAIL\n"); return 1; }
      BOOL flipped = [root isFlipped];
      CGFloat y0 = NSMinY([below frame]);

      /* Open: "Below" slides down. */
      [TRBoxView setAnimationTimeOverride: @10];
      [t performClick: nil];
      [root layoutTrellisIfNeeded];
      Turn();
      Expect("opening starts an animation", [root isAnimatingLayout]);
      CGFloat yStart = NSMinY([below frame]);
      Step(root, 10.05);
      CGFloat yQuarter = NSMinY([below frame]);
      Step(root, 10.1);
      CGFloat yMid = NSMinY([below frame]);
      Step(root, 11);
      CGFloat y1 = NSMinY([below frame]);
      printf("     below: %.1f | %.1f %.1f %.1f -> %.1f\n", y0, yStart, yQuarter, yMid, y1);
      CGFloat dir = flipped ? 1 : -1;   /* down the window */
      Expect("it moved down by the opened content", (y1 - y0) * dir > 20);
      Expect("starts where it was", fabs(yStart - y0) < 0.5);
      Expect("frame by frame toward the new place (ease-out: over half way at half time)",
             (yQuarter - y0) * dir > 0 && (yMid - yQuarter) * dir > 0 && (yMid - y0) / (y1 - y0) > 0.5 && (y1 - yMid) * dir > 0.5);
      Expect("ends at the new place, not animating", ![root isAnimatingLayout]);

      /* Close: slides back up. */
      [TRBoxView setAnimationTimeOverride: @20];
      [t performClick: nil];
      [root layoutTrellisIfNeeded];
      Turn();
      Step(root, 20.1);
      CGFloat cMid = NSMinY([below frame]);
      Step(root, 21);
      printf("     closing: %.1f -> %.1f -> %.1f\n", y1, cMid, NSMinY([below frame]));
      Expect("closing slides back", (cMid - y1) * dir < -1 && (cMid - y0) * dir > 1 && fabs(NSMinY([below frame]) - y0) < 0.5);

      /* Reduced motion: jumps. */
      [TRBoxView setReducesMotionOverride: @YES];
      [TRBoxView setAnimationTimeOverride: @30];
      [t performClick: nil];
      [root layoutTrellisIfNeeded];
      Turn();
      Expect("reduced motion: no animation, at the new place at once",
             ![root isAnimatingLayout] && fabs(NSMinY([below frame]) - y1) < 0.5);
      [TRBoxView setReducesMotionOverride: @NO];

      /* A later layout of the window's own (a resize) doesn't animate. */
      [win setContentSize: NSMakeSize(300, 280)];
      [root layoutTrellis];
      Turn();
      Expect("a resize after a fold doesn't animate", ![root isAnimatingLayout]);
      [win close];
      printf("DISCMOTION %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
