/* +[NSTextField labelWithString:] and +[NSButton buttonWithTitle:target:action:]
   for the view tests. gnustep-gui 0.32.0 (Debian 13's) doesn't declare
   them, so on GNUstep these build the same controls by hand; on Cocoa
   they are the real methods. */
#import <AppKit/AppKit.h>

static inline NSTextField *TestLabel(NSString *s)
{
#ifdef GNUSTEP
  NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];
  [t setStringValue: s ? s : @""];
  [t setEditable: NO];
  [t setSelectable: NO];
  [t setBezeled: NO];
  [t setBordered: NO];
  [t setDrawsBackground: NO];
  [t sizeToFit];
  return t;
#else
  return [NSTextField labelWithString: s];
#endif
}

static inline NSButton *TestButton(NSString *title)
{
#ifdef GNUSTEP
  NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];
  [b setTitle: title];
  [b setButtonType: NSMomentaryPushInButton];
  [b setBezelStyle: NSRoundedBezelStyle];
  [b sizeToFit];
  return b;
#else
  return [NSButton buttonWithTitle: title target: nil action: NULL];
#endif
}

/* v's bounds in another view's coordinates. gnustep-gui 0.32.0's
   -convertRect:fromView: and -convertRect:toView: drop the offsets when
   the views aren't in a window (fixed upstream in 008bce5c8), and many
   tests measure documents that aren't; -convertPoint: is right there.
   No rotation or scaling in these trees, so two corners do. */
static inline NSRect TestRectIn(NSView *to, NSView *v)
{
#ifdef GNUSTEP
  NSRect b = [v bounds];
  NSPoint p = [to convertPoint: b.origin fromView: v];
  NSPoint q = [to convertPoint: NSMakePoint(NSMaxX(b), NSMaxY(b)) fromView: v];
  return NSMakeRect(MIN(p.x, q.x), MIN(p.y, q.y), fabs(q.x - p.x), fabs(q.y - p.y));
#else
  return [to convertRect: [v bounds] fromView: v];
#endif
}

/* At a fractional GSScaleFactor a layout's frames are whole device pixels,
   not whole points (Tests/View/whole-pixels.m), so a number of points is
   met to within a pixel. At a whole scale, and on Cocoa, exactly. */
static inline __attribute__((unused)) CGFloat TestPixel(void)
{
#ifdef GNUSTEP
  CGFloat k = [[NSUserDefaults standardUserDefaults] floatForKey: @"GSScaleFactor"];
  if (k > 0 && fabs(k - round(k)) > 0.001) return 1 / k + 0.001;
#endif
  return 0;
}
static inline __attribute__((unused)) BOOL TestIs(CGFloat value, CGFloat points) { return fabs(value - points) <= TestPixel(); }

