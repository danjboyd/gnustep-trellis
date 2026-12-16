/* :hover / :active rules and hover-popover (headless; Card Table's item
   9, HTML gap G9 in part):
   - .card:hover { background-color } applies while the pointer is over
     the box, and goes when it leaves;
   - .key:active applies while the box is held down;
   - :hover in the middle of a selector fails the load, by name;
   - hover-popover="pop" opens that popover after a short hover and
     closes it when the pointer leaves.
   Prints HOVERSTATES OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"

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

static NSColor *Centre(TRBoxView *root, NSView *v)
{
  [root layoutTrellis];
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect r = TestRectIn(root, v);
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  NSInteger x = (NSInteger)(NSMidX(r) * k), y = (NSInteger)(NSMidY(r) * k);
  if (![root isFlipped]) y = [rep pixelsHigh] - 1 - y;
  return [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src =
        @"<row style=\"flex-grow: 1; background-color: #ffffff; padding: 10px; gap: 10px; align-items: flex-start\">"
        @"<box id=\"card\" no-outlet=\"yes\" class=\"card\" style=\"width: 60px; height: 60px\"/>"
        @"<box id=\"key\" no-outlet=\"yes\" class=\"key\" style=\"width: 60px; height: 60px\"/>"
        @"<box id=\"token\" no-outlet=\"yes\" hover-popover=\"pop\" style=\"width: 30px; height: 30px; background-color: #333333\"/>"
        @"<popover id=\"pop\" no-outlet=\"yes\"><label>Queue: 3 cards</label></popover>"
        @"</row>"
        @"<style> .card { background-color: #ffffff } .card:hover { background-color: #ff0000 }"
        @"        .key { background-color: #ffffff } .key:active { background-color: #00ff00 } </style>";
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"hover.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 100)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRBoxView *card = (TRBoxView *)[TRLoader viewWithIdentifier: @"card" inView: root];
      TRBoxView *key = (TRBoxView *)[TRLoader viewWithIdentifier: @"key" inView: root];
      TRBoxView *token = (TRBoxView *)[TRLoader viewWithIdentifier: @"token" inView: root];
      TRPopover *pop = (TRPopover *)[TRLoader viewWithIdentifier: @"pop" inView: root];
      NSEvent *enter = [NSEvent enterExitEventWithType: NSEventTypeMouseEntered location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];
      NSEvent *leave = [NSEvent enterExitEventWithType: NSEventTypeMouseExited location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];

      Expect("a box with a :hover rule tracks hover", [card tr_tracksInteractionStates] && [key tr_tracksInteractionStates]);
      NSColor *rest = Centre(root, card);
      [card mouseEntered: enter];
      NSColor *over = Centre(root, card);
      [card mouseExited: leave];
      NSColor *after = Centre(root, card);
      Expect(".card:hover applies while the pointer is over it, and goes after",
             [rest greenComponent] > 0.9 && [over redComponent] > 0.9 && [over greenComponent] < 0.1 && [after greenComponent] > 0.9);

      NSPoint kp = [key convertPoint: NSMakePoint(30, 30) toView: nil];
      NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: kp modifierFlags: 0 timestamp: 0
                                     windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
      NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: kp modifierFlags: 0 timestamp: 0
                                   windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
      [key mouseDown: down];
      NSColor *held = Centre(root, key);
      [key mouseUp: up];
      NSColor *let = Centre(root, key);
      Expect(".key:active applies while it's held down", [held greenComponent] > 0.9 && [held redComponent] < 0.1 && [let redComponent] > 0.9);

      NSError *e1 = nil;
      TRMarkupDocument *bad = [TRMarkupDocument documentWithString: @"<column/><style> .a:hover .b { color: red } </style>" name: @"b.trellis" error: &e1];
      Expect(":hover in the middle of a selector fails the load", bad == nil && [[e1 localizedDescription] rangeOfString: @":hover"].location != NSNotFound);

      Expect("hover-popover: the box tracks hover, the popover starts closed",
             [token tr_tracksInteractionStates] && [[token tr_hoverPopoverIdentifier] isEqual: @"pop"] && ![pop isShown]);
      [token mouseEntered: enter];
      Turn(0.2);
      BOOL early = [pop isShown];
      Turn(0.6);
      BOOL opened = [pop isShown];
      [token mouseExited: leave];
      Expect("...it opens after a short hover, not at once", !early && opened);
      Expect("...and closes when the pointer leaves", ![pop isShown]);
      [w close];
    }
  printf("%s\n", gFail ? "HOVERSTATES FAIL" : "HOVERSTATES OK");
  return gFail ? 1 : 0;
}
