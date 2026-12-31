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
     bound.load_ms, bound.change_ms, bound.kb  (200 labels with bind=: load and first
                                                  layout, one model change to the
                                                  screen, heap per load; the median)
     state.load_ms, state.change_ms, state.kb  (the same with bind-state= and
                                                  bind-enabled= too)
     class.load_ms, class.change_ms, class.kb  (with bind-class= instead)
     field.*, value.*          (200 fields with bind=, and with bind-value=)
     vars.*                                  (with bind-var= instead)
     each.<way>.load_ms, .insert_ms, .built  (an <each> of 50 rows, one put first:
                                                  rows built then; copies: every item
                                                  a new object)
     burst.<mode>.layouts, .box_draws, .busy_ms, .late_ticks, .worst_tick_ms,
       .input_wait_p50_ms/.p95/.max (a 1 ms probe's lateness: how long an
       input event would wait), .click_handle_mean_ms/.max, .last_shown_ms
                                                  (120 text changes 2 ms apart, with
                                                   clicks every 5 ms and autodisplay;
                                                   mode turn = one layout per run-loop
                                                   turn, frame = coalescesLayoutToFrames)

   GUI program: run it through scripts/run-headless.sh.
     scripts/run-headless.sh obj/trellis-gui-bench [--cards N] [--wrap 0|1]

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#import "TRLoader.h"
#include <time.h>
#include <unistd.h>
#ifdef __linux__
#include <malloc.h>
#endif
#ifdef GNUSTEP
#define TRBenchAnyEventMask NSAnyEventMask
#else
#define TRBenchAnyEventMask NSEventMaskAny
#endif

static long gDraws = 0, gLayouts = 0;
/* Time inside -layoutTrellis, box -drawRect: and label -drawRect:. */
static double gLayoutTime, gBoxDrawTime, gLabelDrawTime;
static double Now(void);
static double gLastDraw;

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
  gLastDraw = Now();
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
  gLastDraw = Now();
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

/* gLastDraw: declared above */

/* Drives a burst the way an app sees one: the run loop through NSApp's
   event loop (windows draw by autodisplay, as in a running app), an
   update timer (text changes, -invalidateSubview:), a 60 Hz tick that
   only measures how late it fires (a frame the app would miss), and a
   mouse-down/up pair posted every 5 ms over a card (hit-testing goes
   through the window), whose time from post to handling is the input
   latency. Mode turn: TRBoxView.coalescesLayoutToFrames = NO; frame: YES. */
@interface BurstDriver : NSObject
{
@public
  NSWindow *win;
  NSArray *labels;
  NSPoint click;
  int updatesLeft;
  unsigned seed;
  double nextTick, lastUpdateAt, worstTick;
  int lateTicks;
  double busy;
  double nextProbe;
  NSMutableArray *probeLate;   /* ms each 1 ms probe fired late */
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
  nextTick += 1.0 / 60;
  while (nextTick < now) nextTick += 1.0 / 60;
}
/* A 1 ms timer: how late it fires is how long an input event arriving
   then would wait for the main thread (independent of how the bench
   polls its event queue). */
- (void)probe:(NSTimer *)t
{
  double now = Now();
  [probeLate addObject: @((now - nextProbe) * 1e3)];
  nextProbe += 0.001;
  while (nextProbe < now) nextProbe += 0.001;
}
- (void)post:(NSTimer *)t
{
  NSTimeInterval ts = Now();
  NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: click modifierFlags: 0
                                    timestamp: ts windowNumber: [win windowNumber] context: nil
                                  eventNumber: 0 clickCount: 1 pressure: 1];
  NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: click modifierFlags: 0
                                  timestamp: ts windowNumber: [win windowNumber] context: nil
                                eventNumber: 0 clickCount: 1 pressure: 0];
  [NSApp postEvent: down atStart: NO];
  [NSApp postEvent: up atStart: NO];
}
@end

static void RunBurst(NSWindow *w, NSArray *labels, NSPoint click, BOOL coalesce, NSString *mode)
{
  [TRBoxView setCoalescesLayoutToFrames: coalesce];
  BurstDriver *d = [BurstDriver new];
  d->win = w; d->labels = labels; d->click = click;
  d->updatesLeft = 120;
  d->seed = 7;
  long layouts0 = gLayouts, draws0 = gDraws;
  double layoutTime0 = gLayoutTime, boxDraw0 = gBoxDrawTime, labelDraw0 = gLabelDrawTime;
  double start = Now();
  d->nextTick = start + 1.0 / 60;
  d->nextProbe = start + 0.001;
  d->probeLate = [NSMutableArray array];
  NSTimer *pr = [NSTimer scheduledTimerWithTimeInterval: 0.001 target: d selector: @selector(probe:) userInfo: nil repeats: YES];
  NSTimer *u = [NSTimer scheduledTimerWithTimeInterval: 0.002 target: d selector: @selector(update:) userInfo: nil repeats: YES];
  NSTimer *f = [NSTimer scheduledTimerWithTimeInterval: 1.0 / 60 target: d selector: @selector(tick:) userInfo: nil repeats: YES];
  /* Clicks every TRELLIS_BENCH_CLICK_MS ms (default 100: a fast user;
     5 shows what a hit-test flush does to coalescing). */
  const char *cms = getenv("TRELLIS_BENCH_CLICK_MS");
  double clickEvery = (cms && atof(cms) > 0) ? atof(cms) / 1000.0 : 0.1;
  NSTimer *p = [NSTimer scheduledTimerWithTimeInterval: clickEvery target: d selector: @selector(post:) userInfo: nil repeats: YES];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.6];
  double worstClick = 0, sumClick = 0;
  int clicks = 0;
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: TRBenchAnyEventMask untilDate: until
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) continue;
      double h0 = Now();
      [NSApp sendEvent: e];
      if ([e type] == NSEventTypeLeftMouseDown)
        {
          /* Handling a click: hit-testing, which runs a pending layout. */
          double h = Now() - h0;
          if (h > worstClick) worstClick = h;
          sumClick += h;
          clicks++;
        }
    }
  [p invalidate]; [u invalidate]; [f invalidate]; [pr invalidate];
  /* Drain the clicks still queued. */
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: TRBenchAnyEventMask untilDate: [NSDate distantPast]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil) ;
  double busy = d->busy + (gLayoutTime - layoutTime0) + (gBoxDrawTime - boxDraw0) + (gLabelDrawTime - labelDraw0);
  Out([NSString stringWithFormat: @"burst.%@.layouts", mode], (double)(gLayouts - layouts0));
  Out([NSString stringWithFormat: @"burst.%@.box_draws", mode], (double)(gDraws - draws0));
  Out([NSString stringWithFormat: @"burst.%@.busy_ms", mode], busy * 1e3);
  Out([NSString stringWithFormat: @"burst.%@.late_ticks", mode], (double)d->lateTicks);
  Out([NSString stringWithFormat: @"burst.%@.worst_tick_ms", mode], d->worstTick * 1e3);
  NSArray *pl = [d->probeLate sortedArrayUsingSelector: @selector(compare:)];
  double p50 = [pl count] ? [pl[[pl count] / 2] doubleValue] : -1;
  double p95 = [pl count] ? [pl[([pl count] * 95) / 100] doubleValue] : -1;
  double pmax = [pl count] ? [[pl lastObject] doubleValue] : -1;
  Out([NSString stringWithFormat: @"burst.%@.input_wait_p50_ms", mode], p50);
  Out([NSString stringWithFormat: @"burst.%@.input_wait_p95_ms", mode], p95);
  Out([NSString stringWithFormat: @"burst.%@.input_wait_max_ms", mode], pmax);
  Out([NSString stringWithFormat: @"burst.%@.click_handle_mean_ms", mode], clicks ? sumClick / clicks * 1e3 : -1);
  Out([NSString stringWithFormat: @"burst.%@.click_handle_max_ms", mode], worstClick * 1e3);
  Out([NSString stringWithFormat: @"burst.%@.last_shown_ms", mode],
      gLastDraw > d->lastUpdateAt ? (gLastDraw - d->lastUpdateAt) * 1e3 : -1);
}

static void Burst(int nCards)
{
  NSWindow *w = Window(NSMakeRect(0, 0, 1200, 800));
  BenchBox *root = [[BenchBox alloc] initWithStyle:
    @"flex-direction: row; flex-wrap: wrap; gap: 8px; padding: 12px; "
    @"align-content: flex-start; background-color: #f4f4f4"];
  NSMutableArray *labels = [NSMutableArray array];
  BenchBox *firstCard = nil;
  for (int c = 0; c < nCards; c++)
    {
      BenchBox *card = [[BenchBox alloc] initWithStyle:
        @"flex: 1 1 220px; flex-direction: column; gap: 4px; padding: 8px; "
        @"border: 1px solid #ccc; border-radius: 4px; background-color: #fff"];
      [root addSubview: card style: @""];
      if (firstCard == nil) firstCard = card;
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
  /* A click on the first card's padding (window coordinates). */
  NSRect cf = [firstCard convertRect: [firstCard bounds] toView: nil];
  NSPoint click = NSMakePoint(NSMinX(cf) + 3, NSMinY(cf) + 3);
  BOOL was = [TRBoxView coalescesLayoutToFrames];
  RunBurst(w, labels, click, NO, @"turn");
  Frame(w);
  RunBurst(w, labels, click, YES, @"frame");
  [TRBoxView setCoalescesLayoutToFrames: was];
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

/* ---- Bindings: 200 bound views of one model ---- */

@interface BenchModel : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL on;
@end
@implementation BenchModel
@end

static double HeapKB(void)
{
#if defined(__linux__) && defined(__GLIBC__)
  return mallinfo2().uordblks / 1024.0;
#else
  return 0;
#endif
}

static double Median(double *v, int n)
{
  for (int i = 1; i < n; i++)
    for (int j = i; j > 0 && v[j] < v[j - 1]; j--) { double t = v[j]; v[j] = v[j - 1]; v[j - 1] = t; }
  return v[n / 2];
}

static void Bound(NSString *key, NSString *view, BOOL flag)
{
  /* bind= alone names nothing new, so older versions run it too. */
  NSMutableString *src = [NSMutableString stringWithString: @"<column>"];
  if (flag) [src appendString: @"<style> .hot { padding-left: 4px; color: #aa0000; } "
                               @".l:state(hot) { padding-left: 4px; color: #aa0000; } "
                               @".v { padding-left: calc(var(--on, 0) * 4px); } </style>"];
  for (int i = 0; i < 200; i++) [src appendFormat: @"<%@/>", view];
  [src appendString: @"</column>"];
  enum { N = 15 };
  double load[N], change[N], kb[N];
  for (int i = 0; i < N; i++)
    @autoreleasepool
      {
        BenchModel *m = [BenchModel new];
        m.name = @"Row";
        TRLoadOptions *o = [TRLoadOptions new];
        o.dataContext = m;
        NSError *err = nil;
        NSWindow *w = Window(NSMakeRect(0, 0, 400, 800));
        double h0 = HeapKB(), t0 = Now();
        TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"bound" error: &err];
        TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
        if (b == nil) { fprintf(stderr, "%s: %s\n", [key UTF8String], [[err localizedDescription] UTF8String]); return; }
        [w setContentView: b];
        [b layoutTrellis];
        load[i] = (Now() - t0) * 1e3;
        kb[i] = HeapKB() - h0;
        [w orderFront: nil];
        Frame(w);
        usleep(20000);   /* past the frame interval, so the change isn't deferred */
        t0 = Now();
        if (flag) m.on = YES; else m.name = @"Changed";
        /* bind-class= and bind-var= are taken up at the end of the turn. */
        if (flag) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate date]];
        [b layoutTrellisIfNeeded];
        [w displayIfNeeded];
        change[i] = (Now() - t0) * 1e3;
        [w close];
      }
  Out([key stringByAppendingString: @".load_ms"], Median(load, N));
  Out([key stringByAppendingString: @".change_ms"], Median(change, N));
  Out([key stringByAppendingString: @".kb"], Median(kb, N));
}

/* ---- <each>: 50 items, one more put first ---- */

@interface BenchItem : NSObject
@property (nonatomic, copy) NSString *ident, *name;
@end
@implementation BenchItem
@end

@interface BenchList : NSObject
@property (nonatomic, copy) NSArray *items;
@end
@implementation BenchList
@end

static int gBenchBuilt = 0;
@interface BenchBuilt : NSView
@end
@implementation BenchBuilt
- (id)initWithFrame:(NSRect)f { gBenchBuilt++; return [super initWithFrame: f]; }
@end

static BenchItem *EachItem(int i)
{
  BenchItem *it = [BenchItem new];
  it.ident = it.name = [NSString stringWithFormat: @"Item %d", i];
  return it;
}

/* copies: every item is a new object with the same key. */
static void Each(NSString *key, NSString *attr, BOOL copies)
{
  NSString *src = [NSString stringWithFormat: @"<column><each items=\"items\" %@><row><label bind=\"name\"/><label>State</label>"
                                              @"<view type=\"BenchBuilt\"/></row></each></column>", attr];
  enum { N = 15 };
  double load[N], insert[N];
  int built = 0;
  for (int k = 0; k < N; k++)
    @autoreleasepool
      {
        NSMutableArray *items = [NSMutableArray array];
        for (int i = 0; i < 50; i++) [items addObject: EachItem(i)];
        BenchList *m = [BenchList new];
        m.items = items;
        TRLoadOptions *o = [TRLoadOptions new];
        o.dataContext = m;
        NSError *err = nil;
        NSWindow *w = Window(NSMakeRect(0, 0, 400, 1200));
        double t0 = Now();
        TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"each" error: &err];
        TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
        if (b == nil) { fprintf(stderr, "%s: %s\n", [key UTF8String], [[err localizedDescription] UTF8String]); return; }
        [w setContentView: b];
        [b layoutTrellis];
        load[k] = (Now() - t0) * 1e3;
        [w orderFront: nil];
        Frame(w);
        usleep(20000);
        gBenchBuilt = 0;
        NSMutableArray *next = [NSMutableArray arrayWithObject: EachItem(100)];
        if (copies) for (int i = 0; i < 50; i++) [next addObject: EachItem(i)];
        else [next addObjectsFromArray: items];
        t0 = Now();
        m.items = next;
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate date]];
        [b layoutTrellisIfNeeded];
        [w displayIfNeeded];
        insert[k] = (Now() - t0) * 1e3;
        built = gBenchBuilt;
        [w close];
      }
  Out([key stringByAppendingString: @".load_ms"], Median(load, N));
  Out([key stringByAppendingString: @".insert_ms"], Median(insert, N));
  Out([key stringByAppendingString: @".built"], built);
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
      Bound(@"bound", @"label class=\"l\" bind=\"name\"", NO);
      Bound(@"state", @"label class=\"l\" bind=\"name\" bind-state=\"hot: on\" bind-enabled=\"on\"", YES);
      Bound(@"class", @"label class=\"l\" bind=\"name\" bind-class=\"hot: on\"", YES);
      Bound(@"field", @"field bind=\"name\"", NO);
      Bound(@"value", @"field bind-value=\"name\"", NO);
      Bound(@"vars", @"label class=\"v\" bind=\"name\" bind-var=\"--on: on\"", YES);
      Each(@"each.keyed", @"key=\"ident\"", NO);
      Each(@"each.keyed-copies", @"key=\"ident\"", YES);
      Each(@"each.identity-copies", @"", YES);
      Burst(nCards);
    }
  return 0;
}
