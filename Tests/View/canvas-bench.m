/* Canvas camera cost (Card Table's request 1): 300 card-sized boxes
   (a strip, two labels and a footer row) placed at x,y in a world view;
   a camera (offset + scale) applied as the world view's bounds, so the
   cards never lay out again. A pinch is simulated frame by frame, zooming
   1.0 -> 0.2 -> 1.0 about the centre, and each frame is timed two ways:

     views     the real views, scaled, drawn every frame;
     snapshot  a bitmap of the canvas taken at rest, drawn scaled.

   Prints per-scale frame times (median and 95th percentile, ms), the
   load time, and the number of card layout passes during the pinch
   (should be 0). Prints CANVASBENCH OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSDisplayServer.h>
#include <X11/Xlib.h>
/* The X server finishes the frame (Xvfb copies the window): an on-screen frame time. */
static void SyncServer(void) { Display *d = (Display *)[GSCurrentServer() serverDevice]; if (d) XSync(d, False); }
#else
static void SyncServer(void) {}
#endif

static int gLayouts;
static IMP gLayout;
static void CountingLayout(id self, SEL _cmd) { gLayouts++; ((void (*)(id, SEL))gLayout)(self, _cmd); }

#ifdef GNUSTEP
#define TRCompositeSourceOver NSCompositeSourceOver
#else
#define TRCompositeSourceOver NSCompositingOperationSourceOver
#endif

static double Now(void) { return [NSDate timeIntervalSinceReferenceDate]; }
static double gDraw, gFlush;
/* One frame: draw, then flush; the two times are kept apart. */
static void Frame(NSView *v, NSWindow *w)
{
  @autoreleasepool
    {
      double a = Now();
      [v displayIfNeeded];
      double b = Now();
      [w flushWindow];
      SyncServer();
      gDraw += b - a; gFlush += Now() - b;
    }
}
static void Split(const char *how, int n)
{
  printf("     %-9s per frame: draw %.1f ms, flush+X %.1f ms\n", how, gDraw * 1000 / n, gFlush * 1000 / n);
  gDraw = gFlush = 0;
}

static BOOL gLowQuality;

@interface SnapshotView : NSView
@property (nonatomic, strong) NSBitmapImageRep *rep;
@property (nonatomic) CGFloat scale;   /* relative to the snapshot's */
@property (nonatomic) NSPoint anchor;  /* in this view */
@end
@implementation SnapshotView
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(r);
  NSSize s = [self bounds].size;
  NSRect dst = NSMakeRect(_anchor.x - _anchor.x * _scale, _anchor.y - _anchor.y * _scale, s.width * _scale, s.height * _scale);
  [[NSGraphicsContext currentContext] setImageInterpolation: gLowQuality ? NSImageInterpolationNone : NSImageInterpolationDefault];
  [_rep drawInRect: dst fromRect: NSZeroRect operation: TRCompositeSourceOver fraction: 1 respectFlipped: YES hints: nil];
}
@end

static int Cmp(const void *a, const void *b) { double x = *(double *)a, y = *(double *)b; return x < y ? -1 : x > y; }

static void Report(const char *how, double *t, CGFloat *sc, int n)
{
  /* Buckets by scale. */
  CGFloat edges[] = { 1.01, 0.8, 0.6, 0.4, 0.2 };
  for (int b = 0; b < 4; b++)
    {
      double v[256]; int m = 0;
      for (int i = 0; i < n; i++) if (sc[i] <= edges[b] && sc[i] > edges[b + 1] - 0.001) v[m++] = t[i] * 1000;
      if (m == 0) continue;
      qsort(v, m, sizeof(double), Cmp);
      printf("     %-8s scale %.1f-%.1f: median %6.1f ms, p95 %6.1f ms (%d frames)\n",
             how, edges[b + 1], edges[b] > 1 ? 1.0 : edges[b], v[m / 2], v[(int)(m * 0.95)], m);
    }
  double all[512]; for (int i = 0; i < n; i++) all[i] = t[i] * 1000;
  qsort(all, n, sizeof(double), Cmp);
  printf("     %-8s all: median %.1f ms, p95 %.1f ms, max %.1f ms\n", how, all[n / 2], all[(int)(n * 0.95)], all[n - 1]);
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      int cards = argc > 1 ? atoi(argv[1]) : 300;
      int cols = 20, rows = (cards + cols - 1) / cols;
      CGFloat cw = 180, ch = 240, gap = 40;
      CGFloat W = cols * (cw + gap) + gap, H = rows * (ch + gap) + gap;
      NSMutableString *src = [NSMutableString stringWithFormat:
        @"<box style=\"width: %.0fpx; height: %.0fpx; background-color: -tr-window-background\">\n", W, H];
      for (int i = 0; i < cards; i++)
        [src appendFormat:
          @"<column data-key=\"c%d\" no-outlet=\"yes\" style=\"position: absolute; left: %.0fpx; top: %.0fpx; width: %.0fpx; height: %.0fpx; "
          @"background-color: Canvas; border: 1px solid -tr-separator; border-radius: 8px\">"
          @"<box style=\"height: 6px; background-color: AccentColor\"/>"
          @"<column style=\"padding: 8px; gap: 4px; flex-grow: 1\"><label style=\"font-weight: bold\">Card %d title</label>"
          @"<label wraps=\"yes\" style=\"color: GrayText\">A summary of what this card is about, two lines or so.</label></column>"
          @"<row style=\"padding: 6px 8px; gap: 6px; border-top: 1px solid -tr-separator\"><label>3 tasks</label><box style=\"flex-grow: 1\"/><label>Wed</label></row>"
          @"</column>\n",
          i, gap + (i % cols) * (cw + gap), gap + (i / cols) * (ch + gap), cw, ch, i];
      [src appendString: @"</box>\n"];

      Method lm = class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis));
      gLayout = method_setImplementation(lm, (IMP)CountingLayout);

      double t0 = Now();
      NSError *err = nil;
      TRBoxView *world = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"canvas.trellis" error: &err]
                                          owner: nil options: nil error: &err];
      if (!world) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [world setFrame: NSMakeRect(0, 0, W, H)];
      [world layoutTrellis];
      double tLoad = Now() - t0;
      NSUInteger nviews = 0;
      NSMutableArray *stack = [NSMutableArray arrayWithObject: world];
      while ([stack count]) { NSView *v = [stack lastObject]; [stack removeLastObject]; nviews++; [stack addObjectsFromArray: [v subviews]]; }

      NSRect vr = NSMakeRect(0, 0, 1280, 800);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: vr styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      NSView *canvas = [[NSView alloc] initWithFrame: vr];
      [w setContentView: canvas];
      NSView *cam = [[NSView alloc] initWithFrame: vr];
      [canvas addSubview: cam];
      [cam addSubview: world];
      [w orderFront: nil];

      /* Camera: the world point at the canvas's centre, and a scale. */
      NSPoint centre = NSMakePoint(W / 2, H / 2);
      void (^apply)(CGFloat) = ^(CGFloat s) {
        NSSize vis = NSMakeSize(vr.size.width / s, vr.size.height / s);
        [cam setFrame: vr];
        [cam setBounds: NSMakeRect(centre.x - vis.width / 2, centre.y - vis.height / 2, vis.width, vis.height)];
        [cam setNeedsDisplay: YES];
      };
      apply(1);
      [canvas display];

      enum { N = 120 };
      double tv[N], ts[N]; CGFloat sc[N];
      for (int i = 0; i < N; i++)
        {
          double f = i < N / 2 ? (double)i / (N / 2 - 1) : (double)(N - 1 - i) / (N / 2 - 1);
          sc[i] = 1.0 - 0.8 * f;
        }
      int layoutsBefore = gLayouts;
      for (int i = 0; i < N; i++)
        {
          double a = Now();
          apply(sc[i]);
          Frame(canvas, w);
          tv[i] = Now() - a;
        }
      Split("views", N);
      int pinchLayouts = gLayouts - layoutsBefore;

      /* Level of detail: labels hidden below 0.4 (what @zoom rules would do). */
      NSMutableArray *labels = [NSMutableArray array];
      [stack addObject: world];
      while ([stack count]) { NSView *v = [stack lastObject]; [stack removeLastObject];
        if ([v isKindOfClass: [NSTextField class]]) [labels addObject: v]; [stack addObjectsFromArray: [v subviews]]; }
      double tl[N];
      BOOL hidden = NO;
      for (int i = 0; i < N; i++)
        {
          double a = Now();
          BOOL want = sc[i] < 0.4;
          if (want != hidden) { for (NSView *l in labels) [l setHidden: want]; hidden = want; }
          apply(sc[i]);
          Frame(canvas, w);
          tl[i] = Now() - a;
        }
      Split("views+lod", N);
      for (NSView *l in labels) [l setHidden: NO];

      /* Baseline: the same window, nothing in it. */
      double te[N];
      [cam setHidden: YES];
      for (int i = 0; i < N; i++)
        {
          double a = Now();
          [canvas setNeedsDisplay: YES];
          Frame(canvas, w);
          te[i] = Now() - a;
        }
      Split("empty", N);
      [cam setHidden: NO];

      /* Snapshot: taken at rest at scale 1, drawn scaled about the centre. */
      apply(1);
      [canvas display];
      double s0 = Now();
      NSBitmapImageRep *rep = [canvas bitmapImageRepForCachingDisplayInRect: [canvas bounds]];
      [canvas cacheDisplayInRect: [canvas bounds] toBitmapImageRep: rep];
      double tSnap = Now() - s0;
      SnapshotView *snap = [[SnapshotView alloc] initWithFrame: vr];
      snap.rep = rep;
      snap.anchor = NSMakePoint(vr.size.width / 2, vr.size.height / 2);
      [cam setHidden: YES];
      [canvas addSubview: snap];
      for (int i = 0; i < N; i++)
        {
          double a = Now();
          snap.scale = sc[i];
          [snap setNeedsDisplay: YES];
          Frame(canvas, w);
          ts[i] = Now() - a;
        }
      Split("snapshot", N);

      printf("     %d cards, %lu views, world %.0fx%.0f, window %.0fx%.0f, theme %s\n", cards, (unsigned long)nviews, W, H,
             vr.size.width, vr.size.height, [[[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"] ?: @"default" UTF8String]);
      printf("     load + first layout: %.0f ms; snapshot at rest: %.1f ms\n", tLoad * 1000, tSnap * 1000);
      Report("views", tv, sc, N);
      Report("snapshot", ts, sc, N);
      Report("views+lod", tl, sc, N);
      double tq[N];
      gLowQuality = YES;
      for (int i = 0; i < N; i++)
        {
          double a = Now();
          snap.scale = sc[i];
          [snap setNeedsDisplay: YES];
          Frame(canvas, w);
          tq[i] = Now() - a;
        }
      Split("snap-low", N);
      Report("snap-low", tq, sc, N);
      Report("empty", te, sc, N);
      /* The real <canvas> (TRCanvasView), the same 300 cards as markup
         children, the same pinch: what Card Table gets, zoomed text fix
         included. */
      {
        NSMutableString *cs = [NSMutableString stringWithString:
          @"<column style=\"flex-grow: 1\"><canvas id=\"cv\" no-outlet=\"yes\" style=\"flex-grow: 1; background-color: -tr-window-background\">"];
        for (int i = 0; i < cards; i++)
          [cs appendFormat:
            @"<column data-key=\"c%d\" no-outlet=\"yes\" style=\"left: %.0fpx; top: %.0fpx; width: %.0fpx; height: %.0fpx; "
            @"background-color: Canvas; border: 1px solid -tr-separator; border-radius: 8px\">"
            @"<box style=\"height: 6px; background-color: AccentColor\"/>"
            @"<column style=\"padding: 8px; gap: 4px; flex-grow: 1\"><label style=\"font-weight: bold\">Card %d title</label>"
            @"<label wraps=\"yes\" style=\"color: GrayText\">A summary of what this card is about, two lines or so.</label></column>"
            @"<row style=\"padding: 6px 8px; gap: 6px; border-top: 1px solid -tr-separator\"><label>3 tasks</label><box style=\"flex-grow: 1\"/><label>Wed</label></row>"
            @"</column>", i, gap + (i % cols) * (cw + gap), gap + (i / cols) * (ch + gap), cw, ch, i];
        [cs appendString: @"</canvas></column>"];
        NSError *ce = nil;
        double c0 = Now();
        TRBoxView *croot = [TRLoader loadDocument: [TRMarkupDocument documentWithString: cs name: @"cv.trellis" error: &ce] owner: nil options: nil error: &ce];
        [cam setHidden: YES];
        [snap removeFromSuperview];
        [croot setFrame: vr];
        [canvas addSubview: croot];
        [croot layoutTrellis];
        double tcLoad = Now() - c0;
        TRCanvasView *tc = (TRCanvasView *)[TRLoader viewWithIdentifier: @"cv" inView: croot];
        double tcv[N];
        int before = gLayouts;
        for (int i = 0; i < N; i++)
          {
            double a = Now();
            tc.camera = TRMakeCanvasCamera(W / 2 - vr.size.width / 2 / sc[i], H / 2 - vr.size.height / 2 / sc[i], sc[i]);
            Frame(canvas, w);
            tcv[i] = Now() - a;
          }
        Split("canvas", N);
        printf("     <canvas> load + first layout: %.0f ms; its pinch laid out %d boxes\n", tcLoad * 1000, gLayouts - before);
        Report("canvas", tcv, sc, N);
      }
      printf("     card layout passes during the pinch: %d\n", pinchLayouts);
      printf("%s\n", pinchLayouts == 0 ? "CANVASBENCH OK" : "CANVASBENCH FAIL");
      [w close];
      return pinchLayouts == 0 ? 0 : 1;
    }
}
