/* <canvas> zoom-level styles (headless, Card Table's item 3):
   - @zoom (max-scale: 0.4) hides .summary below 0.4 and shows it again
     above; @zoom (min-scale: 1.6) swaps .fan for .subtable;
   - zoom-threshold-action is sent once per threshold crossed, in the
     direction of travel, with crossedThreshold and crossedZoomingOut;
   - between crossings nothing lays out (zoom, pan);
   - zoom-thresholds= adds thresholds without rules;
   - a malformed @zoom fails the load.
   Prints CANVASZOOM OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static int gLayouts;
static IMP gLayout;
static void CountingLayout(id self, SEL _cmd) { gLayouts++; ((void (*)(id, SEL))gLayout)(self, _cmd); }

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray *crossings;   /* @[threshold, out?] */
@end
@implementation Owner
- (void)crossed:(TRCanvasView *)c { [self.crossings addObject: @[ @(c.crossedThreshold), @(c.crossedZoomingOut) ]]; }
@end

/* (KVC's valueForKey: on an array of arrays recurses into them.) */
static NSArray *Firsts(NSArray *pairs)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSArray *p in pairs) [out addObject: p[0]];
  return out;
}

static BOOL Hidden(NSView *v) { return v == nil || [v isHiddenOrHasHiddenAncestor]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src =
        @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" zoom-threshold-action=\"crossed:\" zoom-thresholds=\"0.7\" style=\"flex-grow: 1\">"
        @"<column data-key=\"s1\" no-outlet=\"yes\" class=\"card\" style=\"left: 20px; top: 20px; width: 180px; height: 240px\">"
        @"<label id=\"title\" no-outlet=\"yes\">Stack</label>"
        @"<label id=\"summary\" no-outlet=\"yes\" class=\"summary\" wraps=\"yes\">Three cards about the scrapers</label>"
        @"<row id=\"fan\" no-outlet=\"yes\" class=\"fan\"><label>fan</label></row>"
        @"<column id=\"sub\" no-outlet=\"yes\" class=\"subtable\"><label>sub-table</label></column>"
        @"</column>"
        @"<column data-key=\"plain\" no-outlet=\"yes\" style=\"left: 300px; top: 20px; width: 100px; height: 100px\"><label>No rules</label></column>"
        @"</canvas></column>"
        @"<style>"
        @"  .subtable { display: none }"
        @"  @zoom (max-scale: 0.4) { .card .summary { display: none } }"
        @"  @zoom (min-scale: 1.6) { .stack-fan, .fan { display: none } .subtable { display: flex } }"
        @"</style>";
      Owner *owner = [Owner new];
      owner.crossings = [NSMutableArray array];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"zoom.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 800, 600)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRCanvasView *cv = (TRCanvasView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      NSView *summary = [TRLoader viewWithIdentifier: @"summary" inView: root];
      NSView *fan = [TRLoader viewWithIdentifier: @"fan" inView: root];
      NSView *sub = [TRLoader viewWithIdentifier: @"sub" inView: root];

      Expect("the thresholds: the children's @zoom values and zoom-thresholds",
             [cv.zoomThresholds isEqual: (@[ @0.4, @0.7, @1.6 ])]);
      Expect("at 1: the summary and the fan show, the sub-table doesn't", !Hidden(summary) && !Hidden(fan) && Hidden(sub));

      cv.camera = TRMakeCanvasCamera(0, 0, 0.5);
      [owner.crossings removeAllObjects];
      cv.camera = TRMakeCanvasCamera(0, 0, 0.3);
      Expect("crossing 0.4 going out hides the summary", Hidden(summary) && !Hidden(fan));
      Expect("...and sends the action once, for 0.4, zooming out",
             [owner.crossings isEqual: (@[ @[ @0.4, @YES ] ])]);
      cv.camera = TRMakeCanvasCamera(0, 0, 0.6);
      Expect("crossing back shows it, and sends the action once more",
             !Hidden(summary) && [owner.crossings count] == 2 && [owner.crossings[1] isEqual: (@[ @0.4, @NO ])]);

      Method lm = class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis));
      gLayout = method_setImplementation(lm, (IMP)CountingLayout);
      gLayouts = 0;
      [owner.crossings removeAllObjects];
      cv.camera = TRMakeCanvasCamera(0, 0, 0.62);
      cv.camera = TRMakeCanvasCamera(0, 0, 0.66);
      [cv panBy: NSMakeSize(40, 30)];
      [cv zoomBy: 1.02 aboutPoint: NSMakePoint(100, 100)];
      Expect("between thresholds, zooming and panning lay out nothing and send nothing",
             gLayouts == 0 && [owner.crossings count] == 0);

      cv.camera = TRMakeCanvasCamera(0, 0, 0.8);
      Expect("crossing 0.7 (zoom-thresholds only): the action; only the child with @zoom rules lays out",
             [owner.crossings isEqual: (@[ @[ @0.7, @NO ] ])] && gLayouts <= 1);
      method_setImplementation(lm, gLayout);

      [owner.crossings removeAllObjects];
      cv.camera = TRMakeCanvasCamera(0, 0, 2);
      Expect("crossing 1.6 going in: the fan goes and the sub-table comes", Hidden(fan) && !Hidden(sub) && !Hidden(summary));
      cv.camera = TRMakeCanvasCamera(0, 0, 0.3);
      Expect("2 -> 0.3 crosses 1.6, 0.7 and 0.4: three actions, in that order",
             [Firsts(owner.crossings) isEqual: (@[ @1.6, @1.6, @0.7, @0.4 ])]);
      Expect("...and leaves the summary hidden, the fan back", Hidden(summary) && !Hidden(fan) && Hidden(sub));

      /* A child added later sees the current scale. */
      TRBoxView *late = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                           @"<column class=\"card\"><label id=\"ls\" no-outlet=\"yes\" class=\"summary\">late</label></column>"
                           @"<style> @zoom (max-scale: 0.4) { .summary { display: none } } </style>" name: @"l.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      [cv addChildView: late forKey: @"late" position: NSMakePoint(500, 300)];
      Expect("a child added while zoomed out applies its @zoom rule at once",
             Hidden([TRLoader viewWithIdentifier: @"ls" inView: late]));

      /* A font-size in an @zoom rule is measured in the same layout: a
         wrapping title that fits one line at 13px takes two at 14px
         (cardtable: the second line was clipped until the next layout). */
      {
        NSString *fs = @"<column style=\"flex-grow: 1\"><canvas id=\"fz\" no-outlet=\"yes\" style=\"flex-grow: 1\">"
          @"<column id=\"fzc\" data-key=\"c\" no-outlet=\"yes\" style=\"left: 0px; top: 0px; width: 196px\">"
          @"<row no-outlet=\"yes\" style=\"padding: 8px 10px; gap: 10px; align-items: flex-start\">"
          @"<label id=\"tt\" no-outlet=\"yes\" class=\"tt\" wraps=\"yes\" style=\"flex: 1; min-width: 0; font-weight: bold\">Database schema</label>"
          @"<label no-outlet=\"yes\" style=\"flex: none; font-size: 11px\">Done</label></row></column>"
          @"</canvas></column><style> .tt { font-size: 13px } @zoom (max-scale: 0.69) { .tt { font-size: 14px } } </style>";
        TRBoxView *fr = [TRLoader loadDocument: [TRMarkupDocument documentWithString: fs name: @"fz.trellis" error: &err]
                                         owner: nil options: nil error: &err];
        NSWindow *fw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [fw setReleasedWhenClosed: NO];
        [fw setContentView: fr];
        [fr setFrame: NSMakeRect(0, 0, 400, 300)];
        [fr layoutTrellis];
        TRCanvasView *fc = (TRCanvasView *)[TRLoader viewWithIdentifier: @"fz" inView: fr];
        NSTextField *tt = (NSTextField *)[TRLoader viewWithIdentifier: @"tt" inView: fr];
        /* Size the card for this platform's fonts: the title's own width
           between its 13px and 14px needs (Linux and macOS differ). */
        {
          CGFloat n13 = [[tt cell] cellSize].width;
          fc.camera = TRMakeCanvasCamera(0, 0, 0.6);
          CGFloat n14 = [[tt cell] cellSize].width;
          fc.camera = TRMakeCanvasCamera(0, 0, 1);
          TRBoxView *card = (TRBoxView *)[TRLoader viewWithIdentifier: @"fzc" inView: fr];
          CGFloat cw = NSWidth([card frame]) + floor((n13 + n14) / 2) - NSWidth([tt frame]);
          [card setStyleDeclarations: [NSString stringWithFormat: @"width: %.0fpx", cw]];
          [fr layoutTrellis];
        }
        CGFloat one = NSHeight([tt frame]);
        CGFloat need13 = [[tt cell] cellSize].width;
        fc.camera = TRMakeCanvasCamera(0, 0, 0.6);
        CGFloat two = NSHeight([tt frame]);
        CGFloat need14 = [[tt cell] cellSize].width;
        fc.camera = TRMakeCanvasCamera(0, 0, 1);
        CGFloat back = NSHeight([tt frame]);
        BOOL setupOK = need13 <= NSWidth([tt frame]) && need14 > NSWidth([tt frame]);
        Expect("a font-size in @zoom is measured in the same layout (one line at 13px, two at 14px, one again)",
               setupOK && two > one * 1.6 && fabs(back - one) < 0.5);
        if (!(setupOK && two > one * 1.6 && fabs(back - one) < 0.5))
          printf("     heights %.0f, %.0f, %.0f; widths 13px %.0f, 14px %.0f, label %.0f\n", one, two, back, need13, need14, NSWidth([tt frame]));
        [fw close];
      }

      /* Errors. */
      NSError *e1 = nil;
      TRMarkupDocument *bad = [TRMarkupDocument documentWithString: @"<column/><style> @zoom (max-width: 3px) { .a { color: red } } </style>"
                                                              name: @"bad.trellis" error: &e1];
      Expect("@zoom (max-width: 3px) fails the load", bad == nil && [[e1 localizedDescription] rangeOfString: @"@zoom"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "CANVASZOOM FAIL" : "CANVASZOOM OK");
  return gFail ? 1 : 0;
}
