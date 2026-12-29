/* A virtual list with an auto-hiding scroller whose content sits at the
   fit line (password-manager's Vault, 0.13.4: at 1.25x and 1.5x the
   first show overflowed the stack: -tile snapped the clip view, which
   showed or hid the scroller, which tiled again, without end).
   Below, at and above the fit line, at fractional sizes, with rows of a
   fixed height and rows that grow when narrowed (wrapping text), and
   resized across the line in both directions:
   - -tile nests at most a few levels (a guard here stops a runaway one
     so the test reports instead of crashing);
   - the scroller settles: the same after more run-loop turns;
   - it shows exactly when the content, laid out at the width without
     it, is taller than the viewport;
   - the last row can be scrolled fully into view;
   - rows taller at the full width than beside the scroller (custom
     rows may be: narrowed, everything fits; widened, it overflows) keep
     the scroller, steadily, over repeated reloads and resizes, and the
     last row stays reachable.
   Run it at 1.1x, 1.25x, 1.33x, 1.5x and 1.75x as well (Vault crashed
   at each of those but 1.5x on plain 0.13.4, by password-manager's
   later report; 1.25x and 1.5x by the first). Prints VAUTOHIDE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#import "TRViewMeasure.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

static int gDepth = 0, gMaxDepth = 0;
static BOOL gRunaway = NO;
enum { kRunaway = 12 };

@interface CountingBox : TRVirtualBox
@end
@implementation CountingBox
- (void)tile
{
  if (gDepth >= kRunaway) { gRunaway = YES; return; }
  gDepth++;
  gMaxDepth = MAX(gMaxDepth, gDepth);
  [super tile];
  gDepth--;
}
@end

/* Rows of height h, or h + grow when narrower than wide (wrapping);
   with gWiderTaller, h + grow when at least that wide instead. */
static CGFloat gRowH = 24, gGrow = 0, gWide = 0;
static BOOL gWiderTaller = NO;

static CGFloat RowHeight(CGFloat w)
{
  if (gGrow <= 0) return gRowH;
  BOOL narrow = w < gWide - 0.5;
  return gRowH + ((gWiderTaller ? !narrow : narrow) ? gGrow : 0);
}

@interface Row : NSView <TRSizeForWidth>
@end
@implementation Row
- (NSSize)trellisSizeForWidth:(CGFloat)w
{
  return NSMakeSize(w, RowHeight(w));
}
@end

@interface Src : NSObject <TRVirtualDataSource>
@property (nonatomic) NSInteger count;
@end
@implementation Src
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return self.count; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index
{
  (void)box; (void)view; (void)index;
}
@end

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

/* Shown = takes its column: gnustep-gui's own autohide leaves
   -hasVerticalScroller on and the scroller unhidden, and only tiles the
   clip view over its column. */
static BOOL ScrollerShows(NSScrollView *sv)
{
  return [sv contentSize].width < NSWidth([sv frame]) - 0.5;
}

/* The content's height at width w, as the rows measure. */
static CGFloat ContentHeight(NSInteger n, CGFloat w)
{
  CGFloat rh = RowHeight(w);
  return n * ceil(rh);
}

static CGFloat ScrollerWidth(void)
{
  return [NSScroller scrollerWidth];
}

static void Check(NSWindow *win, Src *src, NSString *what, NSSize size, NSInteger n, BOOL resize, NSSize from)
{
  gMaxDepth = 0; gRunaway = NO;
  CountingBox *vb = [[CountingBox alloc] initWithFrame: NSMakeRect(0, 0, resize ? from.width : size.width,
                                                                   resize ? from.height : size.height)];
  [vb setAutohidesScrollers: YES];
  [vb registerViewFactory: ^NSView *{ return [[Row alloc] initWithFrame: NSMakeRect(0, 0, 10, gRowH)]; }
                  forKind: @"default"];
  [vb setEstimatedSize: gRowH];
  src.count = n;
  [vb setDataSource: src];
  [[win contentView] addSubview: vb];
  [vb reloadData];
  Turn();
  if (resize)
    {
      [vb setFrameSize: size];
      Turn();
    }
  BOOL shows = ScrollerShows(vb);
  Turn(); Turn();
  BOOL settled = (ScrollerShows(vb) == shows);
  /* The viewport as the clip view has it (on whole device pixels). */
  CGFloat full = size.width, viewport = [vb contentSize].height;
  BOOL want = ContentHeight(n, full) > viewport + 0.25;
  /* The last row fully in view after scrolling to it. */
  [vb scrollToItemAtIndex: n - 1 position: TRVirtualScrollPositionBottom];
  Turn();
  NSView *last = [vb viewForItemAtIndex: n - 1];
  NSRect vis = [[vb contentView] documentVisibleRect];
  BOOL reach = last != nil && NSMaxY([last frame]) <= NSMaxY(vis) + 1 && NSMinY([last frame]) >= NSMinY(vis) - 1;
  CGFloat rowW = last ? NSWidth([last frame]) : 0, cw = [vb contentSize].width;
  printf("     %s: %d rows in %.2fx%.2f: depth %d%s, scroller %d (want %d), viewport %.2f, content %.0f, row %.2f of %.2f\n",
         [what UTF8String], (int)n, size.width, size.height, gMaxDepth, gRunaway ? " RUNAWAY" : "",
         shows, want, viewport, NSHeight([[vb documentView] frame]), rowW, cw);
  Expect([[NSString stringWithFormat: @"%@: -tile nests at most 3 deep", what] UTF8String], !gRunaway && gMaxDepth <= 3);
  Expect([[NSString stringWithFormat: @"%@: the scroller settles", what] UTF8String], settled);
  Expect([[NSString stringWithFormat: @"%@: the scroller shows only when the content doesn't fit", what] UTF8String], shows == want);
  Expect([[NSString stringWithFormat: @"%@: the last row scrolls fully into view", what] UTF8String], reach);
  /* Rows lay out on whole points; the clip view on device pixels. */
  Expect([[NSString stringWithFormat: @"%@: rows as wide as the content", what] UTF8String], rowW <= cw + 0.5 && rowW >= cw - 1);
  [vb removeFromSuperview];
}

static BOOL LastRowReachable(TRVirtualBox *vb, NSInteger n)
{
  [vb scrollToItemAtIndex: n - 1 position: TRVirtualScrollPositionBottom];
  Turn();
  NSView *last = [vb viewForItemAtIndex: n - 1];
  NSRect vis = [[vb contentView] documentVisibleRect];
  return last != nil && NSMaxY([last frame]) <= NSMaxY(vis) + 1 && NSMinY([last frame]) >= NSMinY(vis) - 1;
}

/* Rows taller when wider: 4 x 24 beside the scroller fits the viewport,
   4 x 26 at the full width doesn't. The scroller stays, through reloads
   and resizes that don't change the answer. */
static void CheckWiderTaller(NSWindow *win, Src *src, CGFloat width, CGFloat height)
{
  gGrow = 2; gWide = width; gWiderTaller = YES;
  gMaxDepth = 0; gRunaway = NO;
  CountingBox *vb = [[CountingBox alloc] initWithFrame: NSMakeRect(0, 0, width, height)];
  [vb setAutohidesScrollers: YES];
  [vb registerViewFactory: ^NSView *{ return [[Row alloc] initWithFrame: NSMakeRect(0, 0, 10, gRowH)]; }
                  forKind: @"default"];
  [vb setEstimatedSize: gRowH];
  src.count = 4;
  [vb setDataSource: src];
  [[win contentView] addSubview: vb];
  [vb reloadData];
  Turn();
  BOOL first = ScrollerShows(vb), steady = YES, reach = LastRowReachable(vb, 4);
  NSMutableString *seen = [NSMutableString stringWithFormat: @"%d", first];
  for (int k = 0; k < 4; k++)
    {
      [vb reloadData];
      Turn();
      BOOL s = ScrollerShows(vb);
      [seen appendFormat: @"%d", s];
      steady = steady && s == first;
      reach = reach && LastRowReachable(vb, 4);
    }
  for (int k = 0; k < 4; k++)
    {
      [vb setFrameSize: NSMakeSize(width + ((k % 2) ? 0 : 0.4), height)];
      Turn();
      BOOL s = ScrollerShows(vb);
      [seen appendFormat: @"%d", s];
      steady = steady && s == first;
      reach = reach && LastRowReachable(vb, 4);
    }
  printf("     wider rows taller, %.1f x %.1f: depth %d%s, scroller over updates %s, viewport %.2f\n",
         width, height, gMaxDepth, gRunaway ? " RUNAWAY" : "", [seen UTF8String], [vb contentSize].height);
  NSString *what = [NSString stringWithFormat: @"wider rows taller, %.1f x %.1f", width, height];
  Expect([[NSString stringWithFormat: @"%@: -tile nests at most 3 deep", what] UTF8String], !gRunaway && gMaxDepth <= 3);
  Expect([[NSString stringWithFormat: @"%@: the scroller shows (the rows overflow at the full width)", what] UTF8String], first);
  Expect([[NSString stringWithFormat: @"%@: ...and stays over reloads and resizes", what] UTF8String], steady);
  Expect([[NSString stringWithFormat: @"%@: the last row stays reachable", what] UTF8String], reach);
  [vb removeFromSuperview];
  gGrow = 0; gWiderTaller = NO;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 320) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      Src *src = [Src new];
      printf("     scale %.2f, scroller %.0f\n", [w userSpaceScaleFactor], ScrollerWidth());

      /* Four rows of 24 (96) against viewports just under, at and over. */
      CGFloat widths[] = { 300, 300.4, 301.2 };
      CGFloat heights[] = { 95, 95.6, 96, 96.4, 97 };
      for (int i = 0; i < 3; i++)
        for (int j = 0; j < 5; j++)
          Check(w, src, [NSString stringWithFormat: @"fixed rows, %.1f x %.1f", widths[i], heights[j]],
                NSMakeSize(widths[i], heights[j]), 4, NO, NSZeroSize);

      /* Rows that grow when the scroller narrows them: fit at full width,
         wouldn't with the scroller. */
      gGrow = 2;
      for (int i = 0; i < 3; i++)
        {
          gWide = widths[i];
          for (int j = 0; j < 5; j++)
            Check(w, src, [NSString stringWithFormat: @"wrapping rows, %.1f x %.1f", widths[i], heights[j]],
                  NSMakeSize(widths[i], heights[j]), 4, NO, NSZeroSize);
        }

      /* Resized across the line, both ways. */
      gWide = 300.4;
      Check(w, src, @"wrapping rows, grown to fit", NSMakeSize(300.4, 96.4), 4, YES, NSMakeSize(300.4, 60));
      Check(w, src, @"wrapping rows, shrunk below fit", NSMakeSize(300.4, 60), 4, YES, NSMakeSize(300.4, 96.4));
      gGrow = 0;
      Check(w, src, @"fixed rows, grown to fit", NSMakeSize(300.4, 96.4), 4, YES, NSMakeSize(300.4, 60));
      Check(w, src, @"fixed rows, shrunk below fit", NSMakeSize(300.4, 60), 4, YES, NSMakeSize(300.4, 96.4));

      /* Rows taller when wider. */
      CheckWiderTaller(w, src, 300, 97);
      CheckWiderTaller(w, src, 300.4, 96.4);
      CheckWiderTaller(w, src, 301.2, 100);

      [w close];
      printf(gFail ? "VAUTOHIDE FAIL\n" : "VAUTOHIDE OK\n");
      return gFail ? 1 : 0;
    }
}
