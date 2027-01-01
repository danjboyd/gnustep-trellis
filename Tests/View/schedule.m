/* Frame-budget scheduling (TRBoxView.coalescesLayoutToFrames, headless):
   - a lone change (no layout in the last frame) lays out on the next
     run-loop turn, as before;
   - a change within a frame of the last layout waits for the frame's
     deadline: one layout for a burst;
   - -layoutTrellisIfNeeded gives current frames at once, deferred or not;
   - a hit test during a deferred layout finds the view at its new place;
   - the tree doesn't draw while its layout is deferred, and draws laid
     out at the deadline (no frame with new content in old places);
   - live resize lays out at once;
   - after a scattered burst the window shows what a full redraw shows;
   - with coalescesLayoutToFrames = NO every turn lays out.
   Prints SCHEDULE OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#include <time.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static int gLayouts = 0, gDraws = 0;
static id gWatch;              /* the box whose first drawn frame is kept */
static double gWatchDrawnX = -1;
@interface CountBox : TRBoxView
@end
@implementation CountBox
- (void)layoutTrellis { gLayouts++; [super layoutTrellis]; }
- (void)drawRect:(NSRect)r
{
  gDraws++;
  if (self == gWatch && gWatchDrawnX < 0) gWatchDrawnX = NSMinX([self frame]);
  [super drawRect: r];
}
@end

static void Turn(void)
{
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate distantPast]];
}

static void Wait(double seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setCoalescesLayoutToFrames: YES];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      CountBox *root = [[CountBox alloc] initWithStyle: @"flex-direction: row; gap: 0; padding: 0"];
      CountBox *a = [[CountBox alloc] initWithStyle: @"width: 100px; height: 50px; background-color: #ff0000"];
      CountBox *b = [[CountBox alloc] initWithStyle: @"width: 100px; height: 50px; background-color: #0000ff"];
      [root addSubview: a style: @"width: 100px; height: 50px"];
      [root addSubview: b style: @"width: 100px; height: 50px"];
      [w setContentView: root];
      [w orderFront: nil];
      [root setFrame: NSMakeRect(0, 0, 400, 200)];
      [root layoutTrellis];
      [w display];

      /* 1. A lone change: next turn. */
      Wait(0.05);
      gLayouts = 0;
      [root setStyleDeclarations: @"width: 150px; height: 50px" forSubview: a];
      Turn();
      Expect("a lone change lays out on the next turn", gLayouts == 1 && TestIs(NSMinX([b frame]), 150));

      /* 2. A change right after a layout is deferred, and a burst of them
            lays out once. */
      gLayouts = 0;
      [root setStyleDeclarations: @"width: 120px; height: 50px" forSubview: a];
      Turn();
#ifdef GNUSTEP
      Expect("a change within the frame waits (no layout on the next turn)",
             gLayouts == 0 && [root needsTrellisLayout] && TestIs(NSMinX([b frame]), 150));
#else
      /* Cocoa: a display pass in the same turn may lay out first
         (-viewWillDraw); the deferral holds until the next display. */
      Expect("a change within the frame waits or lays out at a display pass",
             gLayouts <= 1);
#endif
      for (int i = 0; i < 5; i++)
        {
          [root setStyleDeclarations: [NSString stringWithFormat: @"width: %dpx; height: 50px", 121 + i] forSubview: a];
          Turn();
        }
      Wait(0.04);
#ifdef GNUSTEP
      Expect("a burst lays out once, at the deadline, with the last values",
             gLayouts == 1 && TestIs(NSMinX([b frame]), 125) && ![root needsTrellisLayout]);
#else
      Expect("a burst lays out at most twice, with the last values",
             gLayouts <= 2 && TestIs(NSMinX([b frame]), 125) && ![root needsTrellisLayout]);
#endif

      /* 3. -layoutTrellisIfNeeded during a deferred layout. */
      [root setStyleDeclarations: @"width: 160px; height: 50px" forSubview: a];   /* within the frame */
      Expect("deferred after a recent layout", [root needsTrellisLayout]);
      [root layoutTrellisIfNeeded];
      Expect("-layoutTrellisIfNeeded gives current frames at once", TestIs(NSMinX([b frame]), 160) && ![root needsTrellisLayout]);

      /* 4. Hit testing during a deferred layout. */
      [root setStyleDeclarations: @"width: 50px; height: 50px" forSubview: a];   /* b moves to x 50 */
      Expect("deferred again", [root needsTrellisLayout] && TestIs(NSMinX([b frame]), 160));
      NSView *hit = [root hitTest: [root convertPoint: NSMakePoint(60, 25) toView: [root superview]]];
      if (hit != b) printf("     hit %s at b.x %g, root flipped %d, a %s\n", [NSStringFromClass([hit class]) UTF8String],
                           NSMinX([b frame]), [root isFlipped], [NSStringFromRect([a frame]) UTF8String]);
      Expect("a hit test lays out first and finds b at its new place (x 50)", hit == b && TestIs(NSMinX([b frame]), 50));

      /* 5. No drawing while deferred; drawn laid out at the deadline. */
      Wait(0.05);
      [root setStyleDeclarations: @"width: 70px; height: 50px" forSubview: a];
      Turn();   /* lone: lays out now */
      gDraws = 0;
      [root setStyleDeclarations: @"width: 90px; height: 50px" forSubview: a];   /* deferred */
      [b setNeedsDisplay: YES];
      [w displayIfNeeded];
#ifdef GNUSTEP
      /* GNUstep: the draw waits for the deadline. */
      Expect("a deferred tree doesn't draw", gDraws == 0 && [root needsTrellisLayout]);
      Wait(0.04);
      [w displayIfNeeded];
      Expect("at the deadline it lays out, then draws", gDraws > 0 && TestIs(NSMinX([b frame]), 90));
#else
      /* Cocoa: a draw that comes lays out first (-viewWillDraw). A
         layer-backed window doesn't draw in -displayIfNeeded; it draws
         when Core Animation commits, so flush that and see where b was
         when it was drawn. */
      gWatch = b;
      gWatchDrawnX = -1;
      [(id)NSClassFromString(@"CATransaction") performSelector: @selector(flush)];   /* check-view links AppKit only */
      Turn();
      if (gWatchDrawnX != 90) printf("     b drawn at x %g, now %g, pending %d\n", gWatchDrawnX,
                                     NSMinX([b frame]), [root needsTrellisLayout]);
      Expect("a draw during a deferred layout lays out first (no stale frame)",
             gWatchDrawnX == 90 && TestIs(NSMinX([b frame]), 90) && ![root needsTrellisLayout]);
      gWatch = nil;
#endif

      /* 6. Live resize lays out at once. */
      [root setStyleDeclarations: @"width: 100px; height: 50px" forSubview: a];   /* deferred */
      [w setContentSize: NSMakeSize(300, 200)];
      Expect("a window resize lays out at once", NSWidth([root frame]) == 300 && TestIs(NSMinX([b frame]), 100));

      /* 6b. Pixels after a scattered burst equal a full redraw (the rects
             held during the deferral are all drawn). GNUstep only: there
             -cacheDisplayInRect: reads the window's backing store. */
#ifdef GNUSTEP
      {
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        CountBox *pr = [[CountBox alloc] initWithStyle:
          @"flex-direction: row; flex-wrap: wrap; gap: 4px; padding: 4px; align-content: flex-start; background-color: #f4f4f4"];
        NSMutableArray *labels = [NSMutableArray array];
        for (int c = 0; c < 6; c++)
          {
            CountBox *card = [[CountBox alloc] initWithStyle:
              @"flex: 1 1 80px; flex-direction: column; padding: 3px; border-radius: 4px; background-color: #ffffff"];
            [pr addSubview: card style: @""];
            NSTextField *t = TestLabel(@"Value");
            [card addSubview: t style: @""];
            [labels addObject: t];
          }
        [pw setContentView: pr];
        [pw orderFront: nil];
        [pr setFrame: NSMakeRect(0, 0, 300, 200)];
        [pr layoutTrellis];
        [pw display];
        for (int i = 0; i < 6; i++)
          {
            NSTextField *t = labels[(i * 5) % 6];
            [t setStringValue: (i & 1) ? @"A much longer value text" : @"Hi"];
            [(TRBoxView *)[t superview] invalidateSubview: t];
            Turn();
          }
        Wait(0.05);
        [pw displayIfNeeded];
        NSRect b = [pr bounds];
        NSBitmapImageRep *shown = [pr bitmapImageRepForCachingDisplayInRect: b];
        [pr cacheDisplayInRect: b toBitmapImageRep: shown];
        [pr display];
        NSBitmapImageRep *fresh = [pr bitmapImageRepForCachingDisplayInRect: b];
        [pr cacheDisplayInRect: b toBitmapImageRep: fresh];
        long diff = 0;
        for (int y = 0; y < (int)NSHeight(b); y++)
          for (int x = 0; x < (int)NSWidth(b); x++)
            {
              NSUInteger p1[4] = {0}, p2[4] = {0};
              [shown getPixel: p1 atX: x y: y];
              [fresh getPixel: p2 atX: x y: y];
              if (p1[0] != p2[0] || p1[1] != p2[1] || p1[2] != p2[2]) diff++;
            }
        Expect("after a scattered burst the window shows a full redraw's pixels", diff == 0);
        if (diff) printf("     %ld pixels differ\n", diff);
        [pw orderOut: nil];
      }
#endif

      /* 7. Off: every turn lays out. */
      [TRBoxView setCoalescesLayoutToFrames: NO];
      gLayouts = 0;
      for (int i = 0; i < 4; i++)
        {
          [root setStyleDeclarations: [NSString stringWithFormat: @"width: %dpx; height: 50px", 101 + i] forSubview: a];
          Turn();
        }
      Expect("coalescesLayoutToFrames = NO: one layout per turn", gLayouts == 4 && TestIs(NSMinX([b frame]), 104));
      [TRBoxView setCoalescesLayoutToFrames: YES];
      [w orderOut: nil];
    }
  printf("%s\n", gFail ? "SCHEDULE FAIL" : "SCHEDULE OK");
  return gFail ? 1 : 0;
}
