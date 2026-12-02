/* trellis-gui-bench - what the user feels: layout plus display per frame,
   with real text and real windows.

   trellis-bench measures the engine with free synthetic text. This tool
   puts a Trellis tree in a window with NSTextField labels and measures each
   interaction the way a frame sees it: the change, the layout, then
   -displayIfNeeded. For every scenario it prints the time per frame (mean
   and worst), the number of box -drawRect: calls per frame and the number
   of -layoutTrellis calls per frame, as `key value` lines a script can
   compare:

     cards.first_ms, cards.unchanged_ms, cards.unchanged_draws
     cards.resize_ms, cards.resize_worst_ms, cards.resize_draws
     cards.resize_layout_ms, cards.resize_boxdraw_ms, cards.resize_labeldraw_ms
                                                  (where a resize step goes)
     cards.restyle_ms, cards.restyle_draws        (one card's background)
     cards.text_ms, cards.text_draws              (one label's text)
     list.scroll_ms, list.scroll_worst_ms, list.scroll_draws, list.scroll_layouts
     list.page_ms, list.page_layouts              (80 px steps: new rows)
     burst.<mode>.layouts, .busy_ms, .late_ticks, .worst_tick_ms,
       .worst_input_ms, .last_shown_ms            (a burst of 120 text changes
                                                   2 ms apart under a 60 Hz frame
                                                   tick; mode turn = today's one
                                                   layout per run-loop turn, frame
                                                   = layout only on the tick, an
                                                   emulated frame-budget scheduler)

   GUI program: run it through scripts/run-headless.sh.
     scripts/run-headless.sh obj/trellis-gui-bench [--cards N] [--wrap 0|1]

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#include <time.h>

static long gDraws = 0, gLayouts = 0;
/* Time inside -layoutTrellis, box -drawRect: and label -drawRect:. */
static double gLayoutTime, gBoxDrawTime, gLabelDrawTime;
static double Now(void);

/* Counting subclass: every box in the scenarios is one of these. */
@interface BenchBox : TRBoxView
@end
@implementation BenchBox
- (void)drawRect:(NSRect)r
{
  double t = Now();
  gDraws++;
  [super drawRect: r];
  gBoxDrawTime += Now() - t;
}
- (void)layoutTrellis
{
  double t = Now();
  gLayouts++;
  [super layoutTrellis];
  gLayoutTime += Now() - t;
}
@end

@interface BenchLabel : NSTextField
@end
@implementation BenchLabel
- (void)drawRect:(NSRect)r
{
  double t = Now();
  [super drawRect: r];
  gLabelDrawTime += Now() - t;
}
@end

static double Now(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec + ts.tv_nsec / 1e9;
}

static void Out(NSString *key, double v)
{
  printf("%-24s %.3f\n", [key UTF8String], v);
  fflush(stdout);
}

static NSTextField *Label(NSString *s, BOOL wrap)
{
  NSTextField *t = [[BenchLabel alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [t setStringValue: s];
  [t setEditable: NO];
  [t setSelectable: NO];
  [t setBezeled: NO];
  [t setDrawsBackground: NO];
  [[t cell] setWraps: wrap];
  return t;
}

/* Lets queued work that is already due (the coalesced layout, a
   zero-delay timer) run, then draws: a few non-blocking passes, so a
   layout queued by the change always lands in this frame. */
static void Frame(NSWindow *w)
{
  for (int i = 0; i < 4; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate distantPast]];
  [w displayIfNeeded];
}

static NSWindow *Window(NSRect r)
{
  /* Borderless: no title bar is needed (resizing is -setContentSize:),
     and on a shared Mac it is the kind of window a test may show. */
  NSWindow *w = [[NSWindow alloc] initWithContentRect: r
                                            styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered
                                                defer: NO];
  [w setReleasedWhenClosed: NO];
  return w;
}

static void Cards(int nCards, BOOL wrap)
{
  NSWindow *w = Window(NSMakeRect(0, 0, 1200, 800));
  BenchBox *root = [[BenchBox alloc] initWithStyle:
    @"flex-direction: row; flex-wrap: wrap; gap: 8px; padding: 12px; "
    @"align-content: flex-start; background-color: #f4f4f4"];
  NSMutableArray *cards = [NSMutableArray array];
  NSTextField *someLabel = nil;
  for (int c = 0; c < nCards; c++)
    {
      BenchBox *card = [[BenchBox alloc] initWithStyle:
        @"flex: 1 1 220px; flex-direction: column; gap: 4px; padding: 8px; "
        @"border: 1px solid #ccc; border-radius: 4px; background-color: #fff"];
      [root addSubview: card style: @""];
      [cards addObject: card];
      for (int r = 0; r < 4; r++)
        {
          BenchBox *row = [[BenchBox alloc] initWithStyle:
            @"flex-direction: row; gap: 6px; align-items: baseline"];
          [card addSubview: row style: @""];
          [row addSubview: Label(@"Label", NO) style: @"flex: 0 0 auto"];
          NSTextField *v = Label(@"Some value text that may wrap at narrow widths", wrap);
          [row addSubview: v style: @"flex: 1 1 0"];
          if (someLabel == nil) someLabel = v;
        }
    }
  [w setContentView: root];
  [w orderFront: nil];

  double t0 = Now();
  [root layoutTrellis];
  [w display];
  Out(@"cards.first_ms", (Now() - t0) * 1e3);
  Frame(w);

  /* A layout pass where nothing changed. */
  int n = 50;
  gDraws = 0;
  t0 = Now();
  for (int i = 0; i < n; i++) { [root layoutTrellis]; Frame(w); }
  Out(@"cards.unchanged_ms", (Now() - t0) * 1e3 / n);
  Out(@"cards.unchanged_draws", (double)gDraws / n);

  /* Live resize: one width step per frame. */
  int steps = 0;
  double worst = 0, total = 0;
  gDraws = 0;
  gLayoutTime = gBoxDrawTime = gLabelDrawTime = 0;
  for (double width = 1200; width >= 400; width -= 8, steps++)
    {
      t0 = Now();
      [w setContentSize: NSMakeSize(width, 800)];
      Frame(w);
      double dt = Now() - t0;
      total += dt;
      if (dt > worst) worst = dt;
    }
  Out(@"cards.resize_ms", total * 1e3 / steps);
  Out(@"cards.resize_worst_ms", worst * 1e3);
  Out(@"cards.resize_draws", (double)gDraws / steps);
  Out(@"cards.resize_layout_ms", gLayoutTime * 1e3 / steps);
  Out(@"cards.resize_boxdraw_ms", gBoxDrawTime * 1e3 / steps);
  Out(@"cards.resize_labeldraw_ms", gLabelDrawTime * 1e3 / steps);
  [w setContentSize: NSMakeSize(1200, 800)];
  Frame(w);

  /* One card's background colour changes (a hover or selection state). */
  n = 40;
  gDraws = 0;
  t0 = Now();
  for (int i = 0; i < n; i++)
    {
      BenchBox *card = cards[i % [cards count]];
      [card setStyleDeclarations: (i & 1)
        ? @"flex: 1 1 220px; flex-direction: column; gap: 4px; padding: 8px; "
          @"border: 1px solid #ccc; border-radius: 4px; background-color: #fff"
        : @"flex: 1 1 220px; flex-direction: column; gap: 4px; padding: 8px; "
          @"border: 1px solid #ccc; border-radius: 4px; background-color: #eef"];
      Frame(w);
    }
  Out(@"cards.restyle_ms", (Now() - t0) * 1e3 / n);
  Out(@"cards.restyle_draws", (double)gDraws / n);

  /* One label's text changes (a live value). */
  gDraws = 0;
  t0 = Now();
  for (int i = 0; i < n; i++)
    {
      [someLabel setStringValue: (i & 1) ? @"Some value text that may wrap at narrow widths"
                                         : @"A changed value"];
      Frame(w);
    }
  Out(@"cards.text_ms", (Now() - t0) * 1e3 / n);
  Out(@"cards.text_draws", (double)gDraws / n);
  [w orderOut: nil];
}

/* ---- Burst: many changes in a short time ---- */

@interface TRBoxView (BenchScheduling)
- (void)cancelScheduledLayout;
@end

/* Drives a burst: an update timer (text changes), a 60 Hz frame tick that
   draws (as a display link would), and a 5 ms probe standing in for input
   events, whose lateness is how long input would wait. */
@interface BurstDriver : NSObject
{
@public
  NSWindow *win;
  BenchBox *root;
  NSArray *labels;
  BOOL frameMode;          /* emulate a frame-budget scheduler */
  BOOL dirty;
  int updates, updatesLeft;
  unsigned seed;
  double start, nextTick, lastUpdateAt, lastShownAt;
  double busy, worstTick, worstInput, nextProbe;
  int lateTicks, ticks;
  long layoutsAtStart;
}
@end

@implementation BurstDriver
- (void)update:(NSTimer *)t
{
  if (updatesLeft <= 0) { [t invalidate]; return; }
  double t0 = Now();
  seed = seed * 1103515245u + 12345u;
  NSTextField *l = labels[(seed >> 8) % [labels count]];
  [l setStringValue: (updatesLeft & 1) ? @"A changed value" : @"Some value text that may wrap at narrow widths"];
  [(TRBoxView *)[l superview] invalidateSubview: l];   /* as app code tells Trellis */
  if (frameMode)
    {
      /* The change is recorded; the layout waits for the next frame. */
      [root cancelScheduledLayout];
      dirty = YES;
    }
  updatesLeft--;
  lastUpdateAt = Now();
  busy += lastUpdateAt - t0;
}
- (void)tick:(NSTimer *)t
{
  double now = Now();
  double late = now - nextTick;
  if (late > worstTick) worstTick = late;
  if (late > 1.0 / 120) lateTicks++;
  ticks++;
  nextTick += 1.0 / 60;
  while (nextTick < now) nextTick += 1.0 / 60;   /* missed ticks don't pile up */
  double t0 = Now();
  if (frameMode && dirty)
    {
      dirty = NO;
      [root setNeedsTrellisLayout];
      [root layoutTrellisIfNeeded];
    }
  [win displayIfNeeded];
  double t1 = Now();
  busy += t1 - t0;
  if (updatesLeft == 0 && lastShownAt == 0 && !dirty && ![root needsTrellisLayout]) lastShownAt = t1;
}
- (void)probe:(NSTimer *)t
{
  double now = Now();
  double late = now - nextProbe;
  if (late > worstInput) worstInput = late;
  nextProbe += 0.005;
  while (nextProbe < now) nextProbe += 0.005;
}
@end

/* Today's run-loop scheduling: count the layouts and time them too. */
static void RunBurst(NSWindow *w, BenchBox *root, NSArray *labels, BOOL frameMode, NSString *mode)
{
  BurstDriver *d = [BurstDriver new];
  d->win = w; d->root = root; d->labels = labels; d->frameMode = frameMode;
  d->updates = d->updatesLeft = 120;
  d->seed = 7;
  long layouts0 = gLayouts;
  double layoutTime0 = gLayoutTime;
  d->start = Now();
  d->nextTick = d->start + 1.0 / 60;
  d->nextProbe = d->start + 0.005;
  NSTimer *u = [NSTimer scheduledTimerWithTimeInterval: 0.002 target: d selector: @selector(update:)
                                              userInfo: nil repeats: YES];
  NSTimer *f = [NSTimer scheduledTimerWithTimeInterval: 1.0 / 60 target: d selector: @selector(tick:)
                                              userInfo: nil repeats: YES];
  NSTimer *p = [NSTimer scheduledTimerWithTimeInterval: 0.005 target: d selector: @selector(probe:)
                                              userInfo: nil repeats: YES];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.6];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
  [u invalidate]; [f invalidate]; [p invalidate];
  /* Scheduled layouts that ran outside the tick count as busy time too. */
  double outside = (gLayoutTime - layoutTime0);
  if (!frameMode) d->busy += outside;
  Out([NSString stringWithFormat: @"burst.%@.layouts", mode], (double)(gLayouts - layouts0));
  Out([NSString stringWithFormat: @"burst.%@.busy_ms", mode], d->busy * 1e3);
  Out([NSString stringWithFormat: @"burst.%@.late_ticks", mode], (double)d->lateTicks);
  Out([NSString stringWithFormat: @"burst.%@.worst_tick_ms", mode], d->worstTick * 1e3);
  Out([NSString stringWithFormat: @"burst.%@.worst_input_ms", mode], d->worstInput * 1e3);
  Out([NSString stringWithFormat: @"burst.%@.last_shown_ms", mode],
      d->lastShownAt > 0 ? (d->lastShownAt - d->lastUpdateAt) * 1e3 : -1);
}

static void Burst(int nCards)
{
  NSWindow *w = Window(NSMakeRect(0, 0, 1200, 800));
  BenchBox *root = [[BenchBox alloc] initWithStyle:
    @"flex-direction: row; flex-wrap: wrap; gap: 8px; padding: 12px; "
    @"align-content: flex-start; background-color: #f4f4f4"];
  NSMutableArray *labels = [NSMutableArray array];
  for (int c = 0; c < nCards; c++)
    {
      BenchBox *card = [[BenchBox alloc] initWithStyle:
        @"flex: 1 1 220px; flex-direction: column; gap: 4px; padding: 8px; "
        @"border: 1px solid #ccc; border-radius: 4px; background-color: #fff"];
      [root addSubview: card style: @""];
      for (int r = 0; r < 4; r++)
        {
          BenchBox *row = [[BenchBox alloc] initWithStyle: @"flex-direction: row; gap: 6px; align-items: baseline"];
          [card addSubview: row style: @""];
          [row addSubview: Label(@"Label", NO) style: @"flex: 0 0 auto"];
          NSTextField *v = Label(@"Some value text that may wrap at narrow widths", YES);
          [row addSubview: v style: @"flex: 1 1 0"];
          [labels addObject: v];
        }
    }
  [w setContentView: root];
  [w orderFront: nil];
  [root layoutTrellis];
  [w display];
  Frame(w);
  RunBurst(w, root, labels, NO, @"turn");
  Frame(w);
  RunBurst(w, root, labels, YES, @"frame");
  [w orderOut: nil];
}

@interface BenchSource : NSObject <TRVirtualDataSource>
@end
@implementation BenchSource
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return 10000; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  NSTextField *t = [[v subviews] objectAtIndex: 0];
  [t setStringValue: [NSString stringWithFormat:
    @"Item %ld: a title that wraps at narrow widths", (long)i]];
}
@end

static void List(void)
{
  NSWindow *w = Window(NSMakeRect(0, 0, 600, 800));
  TRVirtualBox *vb = [[TRVirtualBox alloc] initWithMode: TRVirtualModeList];
  [vb setContainerDeclarations: @"gap: 4px; padding: 6px" error: NULL];
  vb.estimatedSize = 44;
  [vb registerViewFactory: ^NSView *{
      BenchBox *b = [[BenchBox alloc] initWithStyle:
        @"flex-direction: column; padding: 6px 8px; background-color: #fff; "
        @"border: 1px solid #ddd"];
      [b addSubview: Label(@"", YES) style: @""];
      [b addSubview: Label(@"meta", NO) style: @""];
      return b;
    } forKind: @"default"];
  BenchSource *ds = [BenchSource new];
  [w setContentView: vb];
  vb.dataSource = ds;
  [vb updateVirtualContent];
  [w orderFront: nil];
  [w display];
  NSClipView *clip = [vb contentView];

  /* 1 px per frame: no new rows, only movement. */
  int n = 200;
  double worst = 0, total = 0;
  gDraws = 0;
  gLayouts = 0;
  for (int i = 1; i <= n; i++)
    {
      double t0 = Now();
      [clip scrollToPoint: NSMakePoint(0, i)];
      [vb reflectScrolledClipView: clip];
      Frame(w);
      double dt = Now() - t0;
      total += dt;
      if (dt > worst) worst = dt;
    }
  Out(@"list.scroll_ms", total * 1e3 / n);
  Out(@"list.scroll_worst_ms", worst * 1e3);
  Out(@"list.scroll_draws", (double)gDraws / n);
  Out(@"list.scroll_layouts", (double)gLayouts / n);

  /* 80 px per frame: about two new rows each time. */
  n = 100;
  CGFloat y = n;
  gLayouts = 0;
  double t0 = Now();
  for (int i = 0; i < n; i++)
    {
      y += 80;
      [clip scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: clip];
      Frame(w);
    }
  Out(@"list.page_ms", (Now() - t0) * 1e3 / n);
  Out(@"list.page_layouts", (double)gLayouts / n);
  [w orderOut: nil];
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      int nCards = 40;
      BOOL wrap = YES;
      for (int i = 1; i < argc; i++)
        {
          if (!strcmp(argv[i], "--cards") && i + 1 < argc) nCards = atoi(argv[++i]);
          else if (!strcmp(argv[i], "--wrap") && i + 1 < argc) wrap = atoi(argv[++i]) != 0;
          else { fprintf(stderr, "usage: trellis-gui-bench [--cards N] [--wrap 0|1]\n"); return 2; }
        }
      [NSApplication sharedApplication];
      Cards(nCards, wrap);
      List();
      Burst(nCards);
    }
  return 0;
}
