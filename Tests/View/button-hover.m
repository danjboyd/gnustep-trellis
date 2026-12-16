/* Hover on flat and styled buttons (headless, X pointer moved with
   XWarpPointer; mail-client: Reply showed no hover). libadwaita buttons
   lighten or darken under the pointer; a flat cell drew no hover:
   - under the pointer a styled button changes (the hover layer), and
     back when the pointer leaves;
   - a disabled one doesn't.
   GNUstep only (AppKit buttons don't hover). Prints BUTTONHOVER OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#ifdef GNUSTEP
#include <X11/Xlib.h>
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static CGFloat Mean(TRBoxView *root, NSView *v)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect r = TestRectIn(root, v);
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]), sum = 0;
  int n = 0;
  for (CGFloat y = NSMinY(r) + 3; y < NSMaxY(r) - 3; y += 1)
    for (CGFloat x = NSMinX(r) + 3; x < NSMinX(r) + 12; x += 1)   /* the left end: no title */
      {
        NSInteger py = (NSInteger)(y * k);
        if (![root isFlipped]) py = [rep pixelsHigh] - 1 - py;
#ifdef GNUSTEP
        NSColor *c = [[rep colorAtX: (NSInteger)(x * k) y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
        NSColor *c = [[rep colorAtX: (NSInteger)(x * k) y: py] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
        sum += 0.3 * [c redComponent] + 0.59 * [c greenComponent] + 0.11 * [c blueComponent];
        n++;
      }
  return n ? sum / n : 0;
}

#ifdef GNUSTEP
static Display *gDpy;
/* Moves the X pointer to the middle of v (GNUstep screen y runs up).
   Xvfb's warped pointer doesn't reach GNUstep's tracking rects, so the
   test sends the enter and exit itself (as hover-states.m does); the
   draw still checks where the real pointer is. */
static void PointAt(NSView *v, NSPoint off)
{
  NSRect wr = [v convertRect: [v bounds] toView: nil];
  NSPoint p = [[v window] convertBaseToScreen: NSMakePoint(NSMidX(wr) + off.x, NSMidY(wr) + off.y)];
  CGFloat sh = NSHeight([[[v window] screen] frame]);
  XWarpPointer(gDpy, None, DefaultRootWindow(gDpy), 0, 0, 0, 0, (int)p.x, (int)(sh - p.y));
  XFlush(gDpy);
  /* Let the X motion reach the window, and its enter/exit the button. */
  for (int i = 0; i < 6; i++)
    [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  if (getenv("HOVER_DEBUG"))
    {
      NSPoint m = [[v window] mouseLocationOutsideOfEventStream];
      printf("     debug: aimed window %s screen %s; X (%d,%d); window sees %s; view frame in window %s\n",
             [NSStringFromPoint(NSMakePoint(NSMidX(wr) + off.x, NSMidY(wr) + off.y)) UTF8String], [NSStringFromPoint(p) UTF8String],
             (int)p.x, (int)(sh - p.y), [NSStringFromPoint(m) UTF8String], [NSStringFromRect(wr) UTF8String]);
    }
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column style=\"flex-grow: 1; background-color: #ffffff; padding: 30px; gap: 30px\">"
        @"<button id=\"reply\" no-outlet=\"yes\" style=\"background-color: #e8e8e8; border-radius: 6px; padding: 6px 16px; color: #000000\">Reply to all</button>"
        @"<button id=\"off\" no-outlet=\"yes\" disabled=\"yes\" style=\"background-color: #e8e8e8; border-radius: 6px; padding: 6px 16px; color: #000000\">Forward</button>"
        @"</column>" name: @"hover.trellis" error: &err] owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
#ifdef GNUSTEP
      gDpy = XOpenDisplay(NULL);
      if (gDpy == NULL) { printf("     no X display\n"); return 1; }
      NSView *reply = [TRLoader viewWithIdentifier: @"reply" inView: root];
      NSView *off = [TRLoader viewWithIdentifier: @"off" inView: root];
      PointAt(root, NSMakePoint(0, -95));   /* away, near the bottom edge */
      CGFloat away = Mean(root, reply), offAway = Mean(root, off);
      PointAt(reply, NSZeroPoint);
      [[(NSButton *)reply cell] mouseEntered: nil];
      CGFloat over = Mean(root, reply);
      PointAt(root, NSMakePoint(0, -95));
      [[(NSButton *)reply cell] mouseExited: nil];
      CGFloat back = Mean(root, reply);
      CGFloat stale;
      {
        /* An enter that arrives with the pointer elsewhere (a stale rect
           after a scroll): the pointer decides, no hover. */
        [[(NSButton *)reply cell] mouseEntered: nil];
        stale = Mean(root, reply);
        [[(NSButton *)reply cell] mouseExited: nil];
      }
      PointAt(off, NSZeroPoint);
      [[(NSButton *)off cell] mouseEntered: nil];
      CGFloat offOver = Mean(root, off);
      printf("     reply: away %.3f, under the pointer %.3f, away again %.3f; disabled %.3f / %.3f\n", away, over, back, offAway, offOver);
      Expect("under the pointer a styled button shows the hover layer", fabs(over - away) > 0.02);
      Expect("...and it goes when the pointer leaves", fabs(back - away) < 0.005);
      Expect("...nor shows for an enter with the pointer elsewhere", fabs(stale - away) < 0.005);
      Expect("a disabled button doesn't hover", fabs(offOver - offAway) < 0.005);
      XCloseDisplay(gDpy);
#endif
      [w close];
    }
  printf("%s\n", gFail ? "BUTTONHOVER FAIL" : "BUTTONHOVER OK");
  return gFail ? 1 : 0;
}
