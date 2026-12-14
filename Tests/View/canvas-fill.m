/* Filling a big <canvas> (headless; Card Table, 300 cards: adding was
   n squared, each add sorting every child with an array lookup per
   comparison):
   - an added child goes straight into its place: above everything of
     its z-index or lower, below anything higher;
   - the stack after many adds is what a full sort gives;
   - 600 adds take well under a second.
   Prints CANVASFILL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface TRCanvasView (Private)
- (void)applyZOrder;
@end

static NSView *Card(void)
{
  return [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 40, 30)];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRCanvasView *cv = [[TRCanvasView alloc] initWithFrame: NSMakeRect(0, 0, 800, 600)];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: cv];
      NSView *first = Card(), *top = Card(), *bottom = Card(), *mid = Card();
      [cv addChildView: first forKey: @"first" position: NSMakePoint(0, 0)];
      [cv setZIndex: 5 forKey: @"top"];
      [cv addChildView: top forKey: @"top" position: NSMakePoint(10, 10)];
      NSDate *t0 = [NSDate date];
      for (int i = 0; i < 600; i++)
        [cv addChildView: Card() forKey: [NSString stringWithFormat: @"c%d", i] position: NSMakePoint(i % 30 * 20, i / 30 * 20)];
      NSTimeInterval took = -[t0 timeIntervalSinceNow];
      [cv setZIndex: -1 forKey: @"bottom"];
      [cv addChildView: bottom forKey: @"bottom" position: NSMakePoint(5, 5)];
      [cv addChildView: mid forKey: @"mid" position: NSMakePoint(6, 6)];
      NSView *layer = [first superview];
      NSArray *subs = [layer subviews];
      printf("     600 adds: %.0f ms; %lu views in the layer\n", took * 1000, (unsigned long)[subs count]);
      Expect("a child with a higher z-index stays on top of later adds", [subs lastObject] == top);
      Expect("...a lower one goes to the bottom", [subs firstObject] == bottom);
      Expect("...an equal one goes above the others of its z-index, below the higher",
             [subs indexOfObjectIdenticalTo: mid] == [subs count] - 2
             && [subs indexOfObjectIdenticalTo: first] < [subs indexOfObjectIdenticalTo: mid]);
      Expect("...in the order they were added", [subs indexOfObjectIdenticalTo: first] == 1);
      [cv applyZOrder];
      Expect("the stack is what a full sort gives", [[layer subviews] isEqualToArray: subs]);
      Expect("600 adds take well under a second", took < 0.5);
      {
        /* A z-index set per card (cardtable's opening): only that view moves. */
        NSDate *z0 = [NSDate date];
        for (int i = 0; i < 600; i++) [cv setZIndex: (i % 3) forKey: [NSString stringWithFormat: @"c%d", i]];
        NSTimeInterval zt = -[z0 timeIntervalSinceNow];
        NSArray *after = [layer subviews];
        [cv applyZOrder];
        printf("     600 z-indexes set: %.0f ms\n", zt * 1000);
        Expect("z-indexes set one by one leave the stack a full sort gives", [[layer subviews] isEqualToArray: after]);
        Expect("...and take well under a second (333 ms before: every view re-added)", zt < 0.15);
        NSView *c7 = [cv childViewForKey: @"c7"];
        [cv setZIndex: 9 forKey: @"c7"];
        Expect("...a raised one goes to the top", [[layer subviews] lastObject] == c7);
        [cv setZIndex: -5 forKey: @"c7"];
        Expect("...a lowered one to the bottom", [[layer subviews] firstObject] == c7);
        for (int i = 0; i < 600; i++) [cv setZIndex: 0 forKey: [NSString stringWithFormat: @"c%d", i]];
        [cv setZIndex: 0 forKey: @"c7"];
      }
      [cv removeChildForKey: @"mid"];
      NSView *again = Card();
      [cv addChildView: again forKey: @"mid" position: NSMakePoint(6, 6)];
      Expect("a key removed and added again comes back as the newest", [[layer subviews] indexOfObjectIdenticalTo: again] == [[layer subviews] count] - 2);
      [w close];
    }
  printf("%s\n", gFail ? "CANVASFILL FAIL" : "CANVASFILL OK");
  return gFail ? 1 : 0;
}
