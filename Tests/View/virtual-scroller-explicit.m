/* A virtual list's scrollers when the app sets them, and rows whose
   height depends on the scroller's width (headless; follow-up to the
   Vault fix, 5f611613: Trellis decides an auto-hiding vertical scroller
   itself on GNUstep). Checked in every state:
   - -tile nests at most 3 deep (a guard stops a runaway one);
   - no horizontal scroller (TRVirtualBox lays items out at the content
     width; nothing should scroll sideways);
   - reachability: when the laid-out content is taller than the viewport,
     the vertical scroller takes its column (or the app turned it off).
   Cases:
   A. autohide off, the app's setHasVerticalScroller: NO: no scroller, through
      overflowing reloads and resizes;
   B. autohide on, then the app's setHasVerticalScroller: NO: Trellis decides
      at the next change, as AppKit's autohide does (shown while the content
      overflows, hidden when it fits);
   C. autohide switched on, then off: the scroller is on again (Trellis's
      documented reset); the app's setHasVerticalScroller: NO after that stays;
   D. rows tall beside the scroller and short at the full width (a factor 3,
      past 1 + overscan), at the default overscan and at 0.25, at offset 0 and
      scrolled: for each, the full-width fit and the narrow state are printed
      with the visible and realized ranges, and whether a scroller is kept
      while everything would fit at the full width (an observation, not an
      expectation either way: 7066de78 keeps it while an item is unrealized);
      then a resize to a viewport where everything fits even beside the
      scroller: it goes (recovery), and the result settles.
   Prints VSCROLLEXPLICIT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#import "TRViewMeasure.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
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

/* Rows: gRowH, or gRowH * gFactor when narrower than gFull (beside the
   scroller). gFactor 1: a fixed height. */
static CGFloat gRowH = 20, gFactor = 1, gFull = 0;

@interface Row : NSView <TRSizeForWidth>
@end
@implementation Row
- (NSSize)trellisSizeForWidth:(CGFloat)w
{
  BOOL narrow = gFull > 0 && w < gFull - 0.5;
  return NSMakeSize(w, narrow ? gRowH * gFactor : gRowH);
}
@end

@interface Src : NSObject <TRVirtualDataSource>
@property (nonatomic) NSInteger count;
@end
@implementation Src
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return self.count; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index { (void)box; (void)view; (void)index; }
@end

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

/* Takes its column: the content is narrower than the box. */
static BOOL VShows(NSScrollView *sv) { return [sv contentSize].width < NSWidth([sv frame]) - 0.5; }
/* A horizontal scroller would take a row: the content is lower than the box. */
static BOOL HShows(NSScrollView *sv) { return [sv hasHorizontalScroller] || [sv contentSize].height < NSHeight([sv frame]) - 0.5; }

static CountingBox *Make(NSWindow *win, Src *src, NSSize size, NSInteger n)
{
  CountingBox *vb = [[CountingBox alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)];
  [vb registerViewFactory: ^NSView *{ return [[Row alloc] initWithFrame: NSMakeRect(0, 0, 10, gRowH)]; } forKind: @"default"];
  [vb setEstimatedSize: gRowH];
  src.count = n;
  [vb setDataSource: src];
  [[win contentView] addSubview: vb];
  return vb;
}

static NSString *Range(NSRange r) { return r.length ? [NSString stringWithFormat: @"%lu..%lu", (unsigned long)r.location, (unsigned long)NSMaxRange(r) - 1] : @"none"; }
static NSString *Indexes(NSIndexSet *s) { return [s count] ? [NSString stringWithFormat: @"%lu..%lu (%lu)", (unsigned long)[s firstIndex], (unsigned long)[s lastIndex], (unsigned long)[s count]] : @"none"; }

/* The invariants, and a line describing the state. */
static void State(CountingBox *vb, NSString *what, BOOL appOff)
{
  CGFloat viewport = [vb contentSize].height, content = NSHeight([[vb documentView] frame]);
  BOOL v = VShows(vb), h = HShows(vb);
  printf("     %s: scroller %d, has %d, autohide %d; viewport %.1f, content %.1f; visible %s, realized %s; offset %.1f; depth %d%s\n",
         [what UTF8String], v, [vb hasVerticalScroller], [vb autohidesScrollers], viewport, content,
         [Range([vb visibleRange]) UTF8String], [Indexes([vb realizedIndexes]) UTF8String],
         [[vb contentView] bounds].origin.y, gMaxDepth, gRunaway ? " RUNAWAY" : "");
  Expect([NSString stringWithFormat: @"%@: -tile nests at most 3 deep", what], !gRunaway && gMaxDepth <= 3);
  Expect([NSString stringWithFormat: @"%@: no horizontal scroller", what], !h);
  if (!appOff)
    Expect([NSString stringWithFormat: @"%@: content taller than the viewport has the scroller", what], content <= viewport + 0.25 || v);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 700) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [win orderFront: nil];
      Src *src = [Src new];
      CGFloat sw = [NSScroller scrollerWidth];
      printf("     scale %.2f, scroller %.0f\n", [win userSpaceScaleFactor], sw);

      /* A. autohide off, the app turns the scroller off. */
      gMaxDepth = 0; gRunaway = NO; gFactor = 1; gFull = 0;
      CountingBox *a = Make(win, src, NSMakeSize(300, 200), 40);
      [a setHasVerticalScroller: NO];
      [a reloadData]; Turn();
      State(a, @"A: autohide off, scroller off, 40 rows", YES);
      Expect(@"A: the scroller stays off", !VShows(a) && ![a hasVerticalScroller]);
      [a setFrameSize: NSMakeSize(300, 150)]; Turn();
      src.count = 60; [a reloadData]; Turn();
      State(a, @"A: after a resize and a reload", YES);
      Expect(@"A: ...still off", !VShows(a) && ![a hasVerticalScroller]);
      [a removeFromSuperview];

      /* B. autohide on, then the app turns it off: Trellis decides. */
      gMaxDepth = 0; gRunaway = NO;
      CountingBox *b = Make(win, src, NSMakeSize(300, 200), 40);
      [b setAutohidesScrollers: YES];
      [b reloadData]; Turn();
      [b setHasVerticalScroller: NO];
      Turn();
      State(b, @"B: autohide on, the app's NO, before a change", YES);
      src.count = 41; [b reloadData]; Turn();
      State(b, @"B: after a change (41 rows, overflowing)", NO);
      Expect(@"B: Trellis shows it again while the content overflows", VShows(b));
      src.count = 3; [b reloadData]; Turn();
      State(b, @"B: 3 rows (fits)", NO);
      Expect(@"B: ...and hides it when the content fits", !VShows(b));
      [b removeFromSuperview];

      /* C. autohide on, then off; then the app's NO. */
      gMaxDepth = 0; gRunaway = NO;
      CountingBox *c = Make(win, src, NSMakeSize(300, 200), 3);
      [c setAutohidesScrollers: YES];
      [c reloadData]; Turn();
      State(c, @"C: autohide on, 3 rows", NO);
      Expect(@"C: hidden while the rows fit", !VShows(c));
      [c setAutohidesScrollers: NO]; Turn();
      State(c, @"C: autohide switched off", NO);
      Expect(@"C: the scroller is on again", VShows(c) && [c hasVerticalScroller] && ![c autohidesScrollers]);
      [c setHasVerticalScroller: NO]; Turn();
      src.count = 40; [c reloadData]; Turn();
      [c setFrameSize: NSMakeSize(300, 180)]; Turn();
      State(c, @"C: then the app's NO, 40 rows, resized", YES);
      Expect(@"C: the app's NO stays", !VShows(c) && ![c hasVerticalScroller]);
      [c removeFromSuperview];

      /* D. Rows 3x as tall beside the scroller as at the full width. */
      CGFloat overscans[2] = { 1, 0.25 };
      for (int oi = 0; oi < 2; oi++)
        for (int scrolled = 0; scrolled < 2; scrolled++)
          {
            gMaxDepth = 0; gRunaway = NO;
            gRowH = 20; gFactor = 3; gFull = 300;
            NSInteger n = scrolled ? 24 : 9;
            NSString *tag = [NSString stringWithFormat: @"D: overscan %.2f, %@", overscans[oi], scrolled ? @"scrolled" : @"at the top"];
            CountingBox *d = Make(win, src, NSMakeSize(300, 100), n);
            [d setOverscan: overscans[oi]];
            [d setAutohidesScrollers: YES];
            [d reloadData]; Turn();
            if (scrolled)
              {
                NSClipView *clip = [d contentView];
                [clip scrollToPoint: NSMakePoint(0, round(NSHeight([[d documentView] frame]) / 2))];
                [d reflectScrolledClipView: clip];
                [d updateVirtualContent];
                Turn();
              }
            State(d, [NSString stringWithFormat: @"%@, 100 high", tag], NO);
            /* A viewport where everything fits at the full width
               (n x 20) but not beside the scroller (n x 60). */
            CGFloat fitH = scrolled ? 500 : 200;
            [d setFrameSize: NSMakeSize(300, fitH)]; Turn(); Turn();
            CGFloat vp = [d contentSize].height;
            BOOL kept = VShows(d);
            printf("     %s, %.0f high: full-width content %.0f, beside the scroller %.0f, viewport %.1f; scroller kept while it would all fit at the full width: %s\n",
                   [tag UTF8String], fitH, n * gRowH, n * gRowH * gFactor, vp,
                   kept && n * gRowH <= vp + 0.25 ? "yes" : "no");
            State(d, [NSString stringWithFormat: @"%@, %.0f high", tag, fitH], NO);
            /* Recovery: a viewport where everything fits beside the scroller too. */
            [d setFrameSize: NSMakeSize(300, n * gRowH * gFactor + 40)]; Turn();
            BOOL hidden = !VShows(d);
            Turn(); Turn();
            State(d, [NSString stringWithFormat: @"%@, everything fits", tag], NO);
            Expect([NSString stringWithFormat: @"%@: once everything fits beside it, the scroller goes", tag], hidden);
            Expect([NSString stringWithFormat: @"%@: ...and stays gone", tag], hidden && !VShows(d));
            [d removeFromSuperview];
          }
      gFactor = 1; gFull = 0;
      [win close];
    }
  printf(gFail ? "VSCROLLEXPLICIT FAIL\n" : "VSCROLLEXPLICIT OK\n");
  return gFail ? 1 : 0;
}
