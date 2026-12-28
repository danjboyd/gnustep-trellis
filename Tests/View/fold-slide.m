/* A folded pane shown over the content slides in from its edge (libadwaita's
   overlay sidebar, WinUI's NavigationView pane): 200 ms ease-out, stepped on
   a fixed clock. A sidebar comes from the left, an inspector from the right,
   and right to left they swap; reduced motion shows it at once; hiding
   mid-slide leaves nothing running. Prints FOLDSLIDE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
#import "TRSplitView.h"

@interface TRSplitView (FoldSlideTesting)
- (void)tr_stepFoldSlide;
- (BOOL)tr_isSlidingFoldedPane;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSString *Doc(NSString *kind, NSString *dir)
{
  BOOL side = [kind isEqualToString: @"sidebar"];
  NSString *fold = @"<column id=\"fold\" no-outlet=\"yes\" style=\"width: 240px\"><label>Pane</label></column>";
  NSString *main = @"<column id=\"main\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Content</label></column>";
  return [NSString stringWithFormat:
    @"<column style=\"flex-grow: 1\"%@><split id=\"sp\" no-outlet=\"yes\" kind=\"%@\" collapse-below=\"1600px\" style=\"flex-grow: 1\">%@%@</split></column>",
    dir ? [NSString stringWithFormat: @" dir=\"%@\"", dir] : @"", kind, side ? fold : main, side ? main : fold];
}

/* The pane's content's x in the overlay at each step (the content box is
   the overlay content view's only subview while it slides). */
static void Run(NSString *kind, NSString *dir, BOOL expectFromRight, const char *label)
{
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(kind, dir) name: @"f.trellis" error: &err]
                                     owner: nil options: nil error: &err];
  if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 400) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 900, 400)];
  [root layoutTrellis];
  [w orderFront: nil];
  TRSplitView *sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: root];
  NSView *fold = [TRLoader viewWithIdentifier: @"fold" inView: root];
  char what[160];
  snprintf(what, sizeof what, "%s: folded at 900", label);
  Expect(what, [sp foldedPane] == fold);

  [TRBoxView setAnimationTimeOverride: @100];
  [sp showFoldedPane];
  NSView *box = [fold superview];   /* the overlay's content box */
  CGFloat x0 = NSMinX([box frame]);
  [TRBoxView setAnimationTimeOverride: @100.05];
  [sp tr_stepFoldSlide];
  CGFloat xq = NSMinX([box frame]);
  [TRBoxView setAnimationTimeOverride: @100.1];
  [sp tr_stepFoldSlide];
  CGFloat xm = NSMinX([box frame]);
  [TRBoxView setAnimationTimeOverride: @100.3];
  [sp tr_stepFoldSlide];
  CGFloat x1 = NSMinX([box frame]);
  CGFloat wd = NSWidth([box frame]);
  printf("     %s: x %.0f %.0f %.0f -> %.0f (width %.0f)\n", label, x0, xq, xm, x1, wd);
  snprintf(what, sizeof what, "%s: starts outside, on the %s", label, expectFromRight ? "right" : "left");
  Expect(what, [sp isFoldedPaneShown] && fabs(fabs(x0) - wd) < 1 && (expectFromRight ? x0 > 0 : x0 < 0));
  snprintf(what, sizeof what, "%s: slides in frame by frame, ease-out (past half way at half time)", label);
  Expect(what, fabs(xq) < fabs(x0) && fabs(xm) < fabs(xq) && fabs(xm) < wd / 2 && fabs(xm) > 0);
  snprintf(what, sizeof what, "%s: ends in place, nothing running", label);
  Expect(what, x1 == 0 && ![sp tr_isSlidingFoldedPane]);
  [sp hideFoldedPane];

  /* Hidden mid-slide: stops, nothing left running. */
  [TRBoxView setAnimationTimeOverride: @200];
  [sp showFoldedPane];
  [TRBoxView setAnimationTimeOverride: @200.05];
  [sp tr_stepFoldSlide];
  [sp hideFoldedPane];
  snprintf(what, sizeof what, "%s: hidden mid-slide, the slide stops", label);
  Expect(what, ![sp isFoldedPaneShown] && ![sp tr_isSlidingFoldedPane]);

  /* Reduced motion: in place at once. */
  [TRBoxView setReducesMotionOverride: @YES];
  [sp showFoldedPane];
  snprintf(what, sizeof what, "%s: reduced motion, in place at once", label);
  Expect(what, [sp isFoldedPaneShown] && NSMinX([[fold superview] frame]) == 0 && ![sp tr_isSlidingFoldedPane]);
  [sp hideFoldedPane];
  [TRBoxView setReducesMotionOverride: @NO];
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      Run(@"sidebar", nil, NO, "sidebar");
      Run(@"inspector", nil, YES, "inspector");
      Run(@"sidebar", @"rtl", YES, "sidebar, rtl");
      printf("FOLDSLIDE %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
