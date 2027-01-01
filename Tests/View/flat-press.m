/* A flat (bordered="no") button pressed, and the activating click
   (headless; cardtable under GNOME Shell):
   - pressed, its title stays drawn (dark text, not the theme's white
     selected-text colour on a light fill) and a pressed layer darkens it;
   - on GNUstep the click that activates the app acts, once, and leaves
     nothing pressed (its release may have gone during the activation),
     so that click can't leave it stuck pressed; a click into another of
     the app's windows goes through (one click, not two), and a panel
     that becomes key only when needed always lets it through.
   Prints FLATPRESS OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic) int opens;
@end
@implementation Owner
- (void)open:(id)sender { self.opens++; }
@end

static TRBoxView *gRoot;
static NSView *gButton;
#ifdef GNUSTEP
/* The window system's pointer, faked (as in TRLoader.m): up, over the
   button, as after a real click whose release went during the
   activation. Xvfb's own pointer is nowhere near the button. */
typedef enum { TRPointerUnknown = 0, TRPointerUp, TRPointerDown } TRPointerButton;
typedef struct { TRPointerButton button; NSInteger window; NSPoint screen; } TRPointerReading;
extern void TRSetPointerReaderForTesting(TRPointerReading (*reader)(void));
static TRPointerReading UpOverButton(void)
{
  NSWindow *w = [gButton window];
  NSRect s = [w convertRectToScreen: [gButton convertRect: [gButton bounds] toView: nil]];
  TRPointerReading r = { TRPointerUp, [w windowNumber], NSMakePoint(NSMidX(s), NSMidY(s)) };
  return r;
}
#endif
static CGFloat gDark = 1, gMean = 1;

/* Darkest and mean brightness over the button's frame. */
static void Measure(TRBoxView *root, NSView *v, CGFloat *darkest, CGFloat *mean)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect r = TestRectIn(root, v);
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  CGFloat lo = 1, sum = 0;
  int n = 0;
  for (CGFloat y = NSMinY(r) + 1; y < NSMaxY(r) - 1; y += 1)
    for (CGFloat x = NSMinX(r) + 1; x < NSMaxX(r) - 1; x += 1)
      {
        NSInteger py = (NSInteger)(y * k);
        if (![root isFlipped]) py = [rep pixelsHigh] - 1 - py;
        NSColor *c = [[rep colorAtX: (NSInteger)(x * k) y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CGFloat l = 0.3 * [c redComponent] + 0.59 * [c greenComponent] + 0.11 * [c blueComponent];
        lo = MIN(lo, l);
        sum += l;
        n++;
      }
  *darkest = lo;
  *mean = n ? sum / n : 1;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

/* Measures the button once, at the first flush while it shows pressed:
   GNUstep's press doesn't turn the run loop while it's highlighted
   (aimanager: nothing may run between the key and its action), so a
   timer can't see it. */
static BOOL gProbeArmed;
@interface ProbeWindow : NSWindow
@end
@implementation ProbeWindow
- (void)flushWindow
{
  if (gProbeArmed && [[(NSButton *)gButton cell] isHighlighted])
    {
      gProbeArmed = NO;
      Measure(gRoot, gButton, &gDark, &gMean);
    }
  [super flushWindow];
}
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      Owner *owner = [Owner new];
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<row style=\"flex-grow: 1; background-color: #ffffff; padding: 20px\">"
        @"<button id=\"b\" no-outlet=\"yes\" bordered=\"no\" action=\"open:\" style=\"color: #000000\">Hearing data pipeline</button></row>"
        name: @"f.trellis" error: &err] owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[ProbeWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 80) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 80)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSButton *b = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: root];
      CGFloat dark0, mean0, dark1, mean1, dark2, mean2;
      Measure(root, b, &dark0, &mean0);
      /* A highlight with no press behind it (the activating click under
         GNOME Shell left one): no layer. */
      [[b cell] setHighlighted: YES];
      [b setNeedsDisplay: YES];
      Measure(root, b, &dark2, &mean2);
      [[b cell] setHighlighted: NO];
      Expect("a highlight with no press behind it draws no pressed layer", fabs(mean2 - mean0) < 0.01);
      /* A real press: -performClick: highlights for a moment; measured
         at the window's flush while it's highlighted. */
      gRoot = root;
      gButton = b;
      gProbeArmed = YES;
      [b performClick: nil];
      gProbeArmed = NO;
      dark1 = gDark; mean1 = gMean;
      Expect("...and the click sends the action", owner.opens == 1);
#ifdef GNUSTEP
      /* GNUstep's -performClick: flushes the window while the button is
         highlighted (the probe runs then) and the pressed layer is its
         flat cell's; Cocoa's sends the action without a flush and AppKit
         draws its own press. */
      Expect("pressed, a flat button's title stays drawn (dark text)", dark0 < 0.35 && dark1 < 0.35);
      Expect("...and a pressed layer darkens it", mean1 < mean0 - 0.03);
      printf("     darkest %.2f -> %.2f, mean %.2f -> %.2f\n", dark0, dark1, mean0, mean1);
#else
      Expect("the title is drawn (dark text)", dark0 < 0.35);
      (void)dark1; (void)mean1;
#endif
#ifdef GNUSTEP
      /* The click that activates the app acts (Dan: Mail's Write from
         AIManager), without tracking the usual way: its release may have
         been handled during the activation (cardtable's stuck press). */
      {
        NSPoint bp = [b convertPoint: NSMakePoint(NSMidX([b bounds]), NSMidY([b bounds])) toView: nil];
        NSEvent *(^mev)(NSEventType, NSPoint) = ^NSEvent *(NSEventType t, NSPoint pt) {
          return [NSEvent mouseEventWithType: t location: pt modifierFlags: 0 timestamp: 0
                                windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
        };
        /* Its release already gone: nothing queued, the pointer up over
           the button. */
        int before = owner.opens;
        TRSetPointerReaderForTesting(UpOverButton);
        [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidBecomeActiveNotification object: NSApp];
        NSDate *t0 = [NSDate date];
        [b mouseDown: mev(NSEventTypeLeftMouseDown, bp)];
        NSTimeInterval took = -[t0 timeIntervalSinceNow];
        Expect("the activating click acts when its release went during the activation (once, soon, not left pressed)",
               owner.opens == before + 1 && took < 1.0 && ![[b cell] isHighlighted]);
        /* Its release still to come, over the button. */
        [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidBecomeActiveNotification object: NSApp];
        [NSApp postEvent: mev(NSEventTypeLeftMouseUp, bp) atStart: NO];
        [b mouseDown: mev(NSEventTypeLeftMouseDown, bp)];
        Expect("...and when its release follows, over the button (once)", owner.opens == before + 2 && ![[b cell] isHighlighted]);
        /* Held, dragged off and released elsewhere: no click. */
        NSPoint off = NSMakePoint(bp.x + 500, bp.y + 500);
        [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidBecomeActiveNotification object: NSApp];
        [NSApp postEvent: mev(NSEventTypeLeftMouseDragged, off) atStart: NO];
        [NSApp postEvent: mev(NSEventTypeLeftMouseUp, off) atStart: NO];
        [b mouseDown: mev(NSEventTypeLeftMouseDown, bp)];
        Expect("...but held, dragged off and released elsewhere, it doesn't", owner.opens == before + 2 && ![[b cell] isHighlighted]);
        TRSetPointerReaderForTesting(NULL);
      }
      /* The first click after a window maps under GNOME Shell: mouse-up
         then mouse-down, one timestamp (cardtable's event log). Through
         NSApp, in a key window: the button clicks once, at once (nothing
         else is queued: tracking would wait for ever). */
      {
        Owner *o2 = [Owner new];
        TRBoxView *r2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<row style=\"flex-grow: 1; padding: 20px\"><button id=\"b2\" no-outlet=\"yes\" bordered=\"no\" action=\"open:\">Open</button>"
          @"<box id=\"rowbox\" no-outlet=\"yes\" style=\"width: 60px; height: 30px; background-color: #eeeeee\"/></row>"
          name: @"k.trellis" error: &err] owner: o2 options: nil error: &err];
        KeyWindow *kw = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 80) styleMask: NSWindowStyleMaskBorderless
                                                        backing: NSBackingStoreBuffered defer: NO];
        [kw setReleasedWhenClosed: NO];
        [kw setContentView: r2];
        [r2 setFrame: NSMakeRect(0, 0, 300, 80)];
        [r2 layoutTrellis];
        [kw makeKeyAndOrderFront: nil];
        /* Past the activating-click window of making it key. */
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.4]];
        NSView *b2 = [TRLoader viewWithIdentifier: @"b2" inView: r2];
        NSPoint p2 = [b2 convertPoint: NSMakePoint(NSMidX([b2 bounds]), NSMidY([b2 bounds])) toView: nil];
        NSEvent *(^ev)(NSEventType, NSPoint) = ^NSEvent *(NSEventType t, NSPoint pt) {
          return [NSEvent mouseEventWithType: t location: pt modifierFlags: 0 timestamp: 21754.707
                                windowNumber: [kw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
        };
        [NSApp sendEvent: ev(NSEventTypeLeftMouseUp, p2)];
        [NSApp sendEvent: ev(NSEventTypeLeftMouseDown, p2)];
        Expect("a release that came before its press (GNOME Shell's first click): the button clicks once, at once",
               o2.opens == 1 && ![[(NSButton *)b2 cell] isHighlighted]);
        /* A clickable row: its handler runs, no pressed state waits. */
        TRBoxView *rb = (TRBoxView *)[TRLoader viewWithIdentifier: @"rowbox" inView: r2];
        __block int rowClicks = 0;
        [rb tr_setClickTarget: nil handler: ^{ rowClicks++; }];
        [rb tr_setTracksInteractionStates: YES];
        NSPoint p3 = [rb convertPoint: NSMakePoint(30, 15) toView: nil];
        [NSApp sendEvent: ev(NSEventTypeLeftMouseUp, p3)];
        [NSApp sendEvent: ev(NSEventTypeLeftMouseDown, p3)];
        Expect("...and so does a clickable row, with no pressed state left waiting",
               rowClicks == 1 && ![rb.node hasTrellisState: @"pressed"]);
        [kw close];
      }
      /* First mouse: taken, including the click that activates the app. */
      [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidBecomeActiveNotification object: NSApp];
      Expect("on GNUstep a button takes the click that activates the app (one click, as on GNOME and Windows)", [b acceptsFirstMouse: nil]);
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.4]];
      Expect("...and a click into another of the app's windows", [b acceptsFirstMouse: nil]);
#endif
      [w close];
    }
  printf("%s\n", gFail ? "FLATPRESS FAIL" : "FLATPRESS OK");
  return gFail ? 1 : 0;
}
