/* <split divider="pane"> draws a grip (headless; cardtable): a short
   rounded bar in the middle of the divider, along it (upright between
   side-by-side panes, flat between stacked ones), in place of the theme's
   dimple; divider="thick" keeps the theme's strip (no bar 15pt off the
   middle). Compares the divider's middle with its ends. GNUstep only:
   macOS draws its own pane splitter. Prints SPLITGRIP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

@interface TRSplitView (GripTest)
- (NSRect)rectOfDivider:(NSInteger)i;   /* TRSplitView.m */
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

/* The pixel at (x, y) in view points (y up), as 0..255 RGB. */
static void Pixel(NSBitmapImageRep *rep, CGFloat scale, NSPoint p, NSUInteger px[4])
{
  NSInteger H = [rep pixelsHigh];
  px[0] = px[1] = px[2] = px[3] = 0;
  [rep getPixel: px atX: (NSInteger)(p.x * scale) y: H - 1 - (NSInteger)(p.y * scale)];
}

static double Diff(const NSUInteger a[4], const NSUInteger b[4])
{
  return (fabs((double)a[0] - b[0]) + fabs((double)a[1] - b[1]) + fabs((double)a[2] - b[2])) / 255.0;
}

/* The colour at the divider's middle and at a point near its end. */
/* Returns how far the divider's middle is from its end (-1: no sample),
   and in *along whether 15pt off the middle along the divider looks like
   the middle (pane) or like the end (thick). */
static double Sample(NSString *divider, NSString *direction, BOOL *along)
{
  NSString *src = [NSString stringWithFormat:
    @"<column style=\"padding: 0\"><split id=\"sp\" no-outlet=\"yes\" style=\"flex-grow: 1\" divider=\"%@\" direction=\"%@\">"
    @"<column class=\"a\"><label no-outlet=\"yes\">One</label></column>"
    @"<column class=\"b\"><label no-outlet=\"yes\">Two</label></column></split>"
    @"</column>"
    @"<style>.a { width: 200px; height: 150px; padding: 12px; } .b { flex-grow: 1; padding: 12px; }</style>",
    divider, direction];
  NSError *err = nil;
  TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"g.trellis" error: &err]
                                    owner: nil options: nil error: &err];
  *along = NO;
  if (box == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return -1; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 400)
                                            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: box];
  [w orderFront: nil];
  Turn();
  TRSplitView *sv = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: box];
  [sv display];
  NSRect d = [sv rectOfDivider: 0];
  NSBitmapImageRep *rep = [sv bitmapImageRepForCachingDisplayInRect: [sv bounds]];
  [sv cacheDisplayInRect: [sv bounds] toBitmapImageRep: rep];
  BOOL row = [direction isEqualToString: @"row"];
  CGFloat scale = [rep pixelsHigh] / NSHeight([sv bounds]);
  NSPoint m = NSMakePoint(NSMidX(d), NSMidY(d));
  NSPoint e = row ? NSMakePoint(NSMidX(d), NSMinY(d) + 3) : NSMakePoint(NSMinX(d) + 3, NSMidY(d));
  /* Along the divider, 15pt from the middle: still the grip (36pt long). */
  NSPoint a = row ? NSMakePoint(m.x, m.y + 15) : NSMakePoint(m.x + 15, m.y);
  if ([sv isFlipped])
    {
      CGFloat h = NSHeight([sv bounds]);
      m.y = h - m.y; e.y = h - e.y; a.y = h - a.y;
    }
  NSUInteger pm[4], pe[4], pa[4];
  Pixel(rep, scale, m, pm);
  Pixel(rep, scale, e, pe);
  Pixel(rep, scale, a, pa);
  *along = [divider isEqualToString: @"pane"] ? Diff(pa, pm) < 0.05 : Diff(pa, pe) < 0.02;
  double diff = Diff(pm, pe);
  printf("     %s %s: divider %.0fx%.0f, middle vs end %.3f\n", [divider UTF8String], [direction UTF8String],
         NSWidth(d), NSHeight(d), diff);
  [w orderOut: nil];
  return diff;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      BOOL along = NO;
      for (NSString *dir in @[ @"row", @"column" ])
        {
          double diff = Sample(@"pane", dir, &along);
          char what[120];
          snprintf(what, sizeof what, "divider=\"pane\" (%s): a grip in the middle, unlike the ends", [dir UTF8String]);
          Expect(what, diff > 0.1);
          snprintf(what, sizeof what, "...and it lies along the divider (%s)", [dir UTF8String]);
          Expect(what, along);
          diff = Sample(@"thick", dir, &along);
          snprintf(what, sizeof what, "divider=\"thick\" (%s): no grip, the theme's strip as before", [dir UTF8String]);
          Expect(what, diff >= 0 && along);
        }
#else
      printf("ok   macOS draws its own pane splitter (skipped)\n");
#endif
      if (gFail == 0) printf("SPLITGRIP OK\n");
    }
  return gFail ? 1 : 0;
}
