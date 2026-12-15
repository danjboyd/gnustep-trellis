/* View transitions (headless; Card Table's item 7):
   - a card keyed c17 grows into the full view keyed c17 (morphKey:):
     mid-way an overlay draws between the two rects and both views are
     hidden; at the end the full view shows, the card is back, and the
     completion ran; shrinking back works the same way;
   - a forward slide moves the old view's picture left and brings the
     new one in from the right; at the end the old view is hidden;
   - under reduced motion both swap at once;
   - a key that isn't there: NO, nothing runs.
   Prints TRANSITIONS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTransition.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static TRBoxView *Load(NSString *src)
{
  NSError *err = nil;
  TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err] owner: nil options: nil error: &err];
  if (!b) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  return b;
}

static NSView *Overlay(NSView *content)
{
  Class c = NSClassFromString(@"TRTransitionOverlay");
  for (NSView *s in [content subviews]) if ([s isKindOfClass: c]) return s;
  return nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
      [w setContentView: content];
      TRBoxView *table = Load(@"<column style=\"padding: 40px; background-color: #f0f0f0\">"
                              @"<box data-key=\"c17\" no-outlet=\"yes\" style=\"width: 120px; height: 90px; background-color: #3366cc\"/></column>");
      TRBoxView *full = Load(@"<column data-key=\"c17\" style=\"background-color: #ffffff; padding: 20px\"><label>Card c17</label></column>");
      [table setFrame: [content bounds]];
      [full setFrame: [content bounds]];
      [content addSubview: table];
      [content addSubview: full];
      [table layoutTrellis];
      [full layoutTrellis];
      [full setHidden: YES];
      [w orderFront: nil];
      [content display];
      NSView *card = [TRViewTransition viewWithDataKey: @"c17" inView: table];
      Expect("viewWithDataKey: finds the card, and a root keyed itself",
             card != nil && card != table && [TRViewTransition viewWithDataKey: @"c17" inView: full] == full);

      __block int done = 0;
      BOOL started = [TRViewTransition morphKey: @"c17" fromView: table toView: full duration: 0.4 completion: ^{ done++; }];
      Turn(0.17);
      if (getenv("TRANSITION_SHOT"))
        {
          [content display];
          NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect: [content bounds]];
          [content cacheDisplayInRect: [content bounds] toBitmapImageRep: rep];
          [[rep representationUsingType: NSPNGFileType properties: @{}] writeToFile: [NSString stringWithUTF8String: getenv("TRANSITION_SHOT")] atomically: YES];
        }
      NSView *o = Overlay(content);
      NSRect fr = o ? [[o valueForKey: @"firstRect"] rectValue] : NSZeroRect;
      Expect("mid-way: an overlay draws between the card's rect and the full view's",
             started && o != nil && NSWidth(fr) > 125 && NSWidth(fr) < 595 && [TRViewTransition isRunningInWindow: w]);
      Expect("...and both real views are hidden while it runs", [card isHidden] && [full isHidden] && done == 0);
      /* A layout mid-animation (the card's style changes, so its frame is
         set again) doesn't show the card under the overlay (cardtable). */
      [table setStyleDeclarations: @"width: 120px; height: 91px; background-color: #3366cc" forSubview: card error: NULL];
      [table layoutTrellis];
      Expect("...and stay hidden through a layout mid-animation", [card isHidden] && [full isHidden]);
      Turn(0.4);
      Expect("at the end: the full view shows, the card is back, the overlay is gone, the completion ran",
             ![full isHidden] && ![card isHidden] && Overlay(content) == nil && done == 1 && ![TRViewTransition isRunningInWindow: w]);

      /* Back. */
      [TRViewTransition morphKey: @"c17" fromView: full toView: table duration: 0.3 completion: ^{ done++; [full setHidden: YES]; }];
      {
        /* The full view lies over the card: the card's picture is the card,
           not the full view's pixels over it (GNUstep reads pictures back
           from the window; cardtable). */
        NSView *ov = Overlay(content);
        NSBitmapImageRep *second = ov ? [ov valueForKey: @"second"] : nil;
        NSColor *mid = nil;
        if (second)
          mid = [[second colorAtX: [second pixelsWide] / 2 y: [second pixelsHigh] / 2] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        Expect("...a view under the other one is pictured as itself (the card, blue), not the view over it",
               mid != nil && [mid blueComponent] > 0.6 && [mid redComponent] < 0.4);
      }
      Turn(0.5);
      Expect("shrinking back runs too (the completion hides the full view)", done == 2 && [full isHidden] && ![card isHidden]);

      /* Slide between two views in one place. */
      TRBoxView *a = Load(@"<column style=\"background-color: #ff0000\"><label>A</label></column>");
      TRBoxView *b = Load(@"<column style=\"background-color: #00ff00\"><label>B</label></column>");
      [a setFrame: NSMakeRect(100, 50, 300, 200)];
      [b setFrame: NSMakeRect(100, 50, 300, 200)];
      [content addSubview: a];
      [content addSubview: b];
      [a layoutTrellis];
      [b layoutTrellis];
      [b setHidden: YES];
      [content display];
      [TRViewTransition slideFromView: a toView: b forward: YES duration: 0.4 completion: ^{ done++; }];
      Turn(0.17);
      o = Overlay(content);
      NSRect r1 = o ? [[o valueForKey: @"firstRect"] rectValue] : NSZeroRect, r2 = o ? [[o valueForKey: @"secondRect"] rectValue] : NSZeroRect;
      Expect("a forward slide: the old picture moves left, the new one comes in from the right",
             o != nil && NSMinX(r1) < 100 && NSMinX(r2) > 100 && NSMinX(r2) < 400);
      Turn(0.4);
      Expect("...and at the end the old view is hidden and the new one shown", [a isHidden] && ![b isHidden] && done == 3);

      /* Reduced motion. */
      [TRBoxView setReducesMotionOverride: @YES];
      [TRViewTransition slideFromView: b toView: a forward: NO duration: 0.4 completion: ^{ done++; }];
      Expect("under reduced motion a slide swaps at once", done == 4 && ![a isHidden] && [b isHidden] && Overlay(content) == nil);
      [full setHidden: YES];
      [TRViewTransition morphKey: @"c17" fromView: table toView: full duration: 0.4 completion: ^{ done++; }];
      Expect("...and so does a morph", done == 5 && ![full isHidden]);
      Expect("a key that isn't there: NO", ![TRViewTransition morphKey: @"nope" fromView: table toView: full duration: 0.3 completion: nil]);
      [TRBoxView setReducesMotionOverride: nil];
      [w close];
    }
  printf("%s\n", gFail ? "TRANSITIONS FAIL" : "TRANSITIONS OK");
  return gFail ? 1 : 0;
}
