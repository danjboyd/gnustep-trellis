/* <canvas> (TRCanvasView, headless):
   - 300 markup children at their left/top, at their width/height, keyed
     by data-key;
   - panning and zooming lay out nothing; nor does moving one child;
   - a zoom keeps the world point under the pointer where it was;
   - min-zoom / max-zoom clamp; -zoomToFitKey: shows the child whole;
   - clicks find a child through the camera; a background drag pans and
     sends pan-action; camera-snapshot="moving" swaps in a picture while
     dragging and back after;
   - -setPosition:forKey:animated: glides there (and doesn't under
     reduced motion); a view added from code gets its content's size;
   - load errors: min-zoom="0", a repeated key, an anchor to no child.
   Prints CANVAS OK. */
#ifndef __APPLE__
#define _GNU_SOURCE   /* dladdr */
#endif
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#ifdef GNUSTEP
#include <dlfcn.h>
#endif
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"
#import "TRInspect.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: window (base) coordinates are device pixels at
   a GNUstep scale factor (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

static int gLayouts;
static IMP gLayout;
static void CountingLayout(id self, SEL _cmd) { gLayouts++; ((void (*)(id, SEL))gLayout)(self, _cmd); }

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.01; }

@interface Owner : NSObject
@property (nonatomic) int pans, zooms;
@end
@implementation Owner
- (void)panned:(id)sender { self.pans++; }
- (void)zoomed:(id)sender { self.zooms++; }
@end

static NSEvent *Mouse(NSEventType type, NSWindow *w, NSPoint windowPoint)
{
  return [NSEvent mouseEventWithType: type location: windowPoint modifierFlags: 0 timestamp: 0
                        windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

static NSError *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"bad.trellis" error: &err];
  if (d == nil) return err;
  TRBoxView *b = [TRLoader loadDocument: d owner: [Owner new] options: nil error: &err];
  return b ? nil : err;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSMutableString *src = [NSMutableString stringWithString:
        @"<column style=\"flex-grow: 1\"><canvas id=\"table\" no-outlet=\"yes\" min-zoom=\"0.1\" max-zoom=\"2\" "
        @"zoom-action=\"zoomed:\" pan-action=\"panned:\" style=\"flex-grow: 1\">\n"];
      for (int i = 0; i < 300; i++)
        [src appendFormat:
          @"<column data-key=\"c%d\" no-outlet=\"yes\" style=\"left: %dpx; top: %dpx; width: 180px; height: 240px; background-color: Canvas\">"
          @"<label>Card %d</label><label wraps=\"yes\">Summary</label></column>\n", i, 40 + (i % 20) * 220, 40 + (i / 20) * 280, i];
      [src appendString: @"</canvas></column>"];
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"canvas.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 800, 600)];
      [root layoutTrellis];
      [w orderFront: nil];
      Turn(0.05);
      TRCanvasView *cv = (TRCanvasView *)[TRLoader viewWithIdentifier: @"table" inView: root];
      Expect("<canvas> loads as a TRCanvasView filling its column",
             [cv isKindOfClass: [TRCanvasView class]] && Near(NSWidth([cv frame]), 800) && Near(NSHeight([cv frame]), 600));
      Expect("its 300 children are keyed by data-key", [[cv childKeys] count] == 300 && [cv childViewForKey: @"c17"] != nil);
      NSRect f17 = [cv frameForKey: @"c17"];
      Expect("a child sits at its left/top at its width/height (c17: 3780,96 180x240)",
             Near(f17.origin.x, 40 + 17 * 220) && Near(f17.origin.y, 40) && Near(f17.size.width, 180) && Near(f17.size.height, 240));
      Expect("min-zoom and max-zoom are read", Near(cv.minZoom, 0.1) && Near(cv.maxZoom, 2));

      Method lm = class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis));
      gLayout = method_setImplementation(lm, (IMP)CountingLayout);
      gLayouts = 0;

      /* Pan and zoom: nothing lays out. */
      for (int i = 0; i < 20; i++) [cv panBy: NSMakeSize(-15, -10)];
      for (int i = 0; i < 20; i++) [cv zoomBy: 0.93 aboutPoint: NSMakePoint(400, 300)];
      [cv setCamera: TRMakeCanvasCamera(-50, -50, 0.3)];
      [cv display];
      Expect("panning and zooming a 300-child canvas lays out no child", gLayouts == 0);
      if (gLayouts) printf("     %d layout passes\n", gLayouts);

      /* Zoom about a point. */
      [cv setCamera: TRMakeCanvasCamera(100, 200, 1)];
      NSPoint at = NSMakePoint(250, 120);
      NSPoint before = [cv worldPointForCanvasPoint: at];
      [cv zoomBy: 1.5 aboutPoint: at];
      NSPoint after = [cv worldPointForCanvasPoint: at];
      Expect("zooming keeps the world point under the pointer", Near(before.x, after.x) && Near(before.y, after.y) && Near(cv.camera.scale, 1.5));
      NSPoint back = [cv canvasPointForWorldPoint: after];
      Expect("canvas <-> world points round-trip", Near(back.x, at.x) && Near(back.y, at.y));
      [cv zoomBy: 100 aboutPoint: at];
      Expect("zooming in stops at max-zoom", Near(cv.camera.scale, 2));
      [cv setCamera: TRMakeCanvasCamera(0, 0, 0.001)];
      Expect("a camera below min-zoom is clamped", Near(cv.camera.scale, 0.1));
      NSRect vis = cv.visibleWorldRect;
      Expect("visibleWorldRect is the canvas over the scale", Near(NSWidth(vis), 8000) && Near(NSHeight(vis), 6000));

      /* Fit one child. */
      owner.zooms = 0;
      [cv zoomToFitKey: @"c17" animated: NO];
      vis = cv.visibleWorldRect;
      Expect("zoomToFitKey: shows the child whole, centred", NSContainsRect(vis, f17)
             && Near(NSMidX(vis), NSMidX(f17)) && Near(NSMidY(vis), NSMidY(f17)));
      Expect("...and sends zoom-action", owner.zooms == 1);
      Expect("zoomToFitKey: of no child is NO", ![cv zoomToFitKey: @"nope" animated: NO]);

      /* Hit-testing through the camera. */
      [cv setCamera: TRMakeCanvasCamera(3700, 0, 0.5)];
      [cv display];
      NSPoint onCard = [cv canvasPointForWorldPoint: NSMakePoint(NSMidX(f17), NSMidY(f17))];
      NSView *hit = [root hitTest: [[root superview] convertPoint: onCard fromView: cv]];   /* hitTest: takes the superview's coordinates */
      NSView *c17 = [cv childViewForKey: @"c17"];
      Expect("a press on a child comes to the canvas, which finds the child through the camera's scale",
             hit == cv && [[cv keyAtCanvasPoint: onCard] isEqual: @"c17"]);
      (void)c17;

      /* Moving one child. */
      gLayouts = 0;
      NSRect f18 = [cv frameForKey: @"c18"];
      [cv setPosition: NSMakePoint(5000, 900) forKey: @"c17"];
      Expect("setPosition:forKey: moves that child", NSEqualPoints([cv frameForKey: @"c17"].origin, NSMakePoint(5000, 900)));
      Expect("...lays out nothing, and leaves the others", gLayouts == 0 && NSEqualRects([cv frameForKey: @"c18"], f18));

      /* Background drag pans; pan-action follows. */
      [cv setCamera: TRMakeCanvasCamera(-1000, -1000, 1)];   /* nothing under the pointer */
      owner.pans = 0;
      NSPoint wp = [cv convertPoint: NSMakePoint(400, 300) toView: nil];
      TRCanvasCamera c0 = cv.camera;
      [cv mouseDown: Mouse(NSEventTypeLeftMouseDown, w, wp)];
      [cv mouseDragged: Mouse(NSEventTypeLeftMouseDragged, w, NSMakePoint(wp.x + 30 * K(w), wp.y))];
      [cv mouseDragged: Mouse(NSEventTypeLeftMouseDragged, w, NSMakePoint(wp.x + 60 * K(w), wp.y))];
      [cv mouseUp: Mouse(NSEventTypeLeftMouseUp, w, NSMakePoint(wp.x + 60 * K(w), wp.y))];
      Expect("a background drag pans the camera by the drag", Near(cv.camera.offset.x, c0.offset.x - 60) && Near(cv.camera.offset.y, c0.offset.y));
      Expect("...and sends pan-action", owner.pans == 2);

      /* camera-snapshot="moving". */
      cv.snapshotsWhileMoving = YES;
      NSUInteger idle = [[cv subviews] count];
      [cv mouseDown: Mouse(NSEventTypeLeftMouseDown, w, wp)];
      [cv mouseDragged: Mouse(NSEventTypeLeftMouseDragged, w, NSMakePoint(wp.x + 10 * K(w), wp.y))];
      NSUInteger layers = [[cv subviews] count] - 1;
      BOOL swapped = [[cv worldView] isHidden];
      [cv mouseUp: Mouse(NSEventTypeLeftMouseUp, w, NSMakePoint(wp.x + 10 * K(w), wp.y))];
      Expect("camera-snapshot: a picture while dragging, the real views after",
             swapped && layers == idle && ![[cv worldView] isHidden] && [[cv subviews] count] == idle);
      cv.snapshotsWhileMoving = NO;

      /* Glides. */
      [TRBoxView setReducesMotionOverride: @NO];
      [cv setPosition: NSMakePoint(10, 10) forKey: @"c1" animated: YES];
      Expect("an animated move reports where it's going at once", NSEqualPoints([cv positionForKey: @"c1"], NSMakePoint(10, 10)));
      Turn(0.4);
      Expect("...and gets there", NSEqualPoints([cv frameForKey: @"c1"].origin, NSMakePoint(10, 10)));
      [TRBoxView setReducesMotionOverride: @YES];
      [cv setPosition: NSMakePoint(20, 20) forKey: @"c1" animated: YES];
      Expect("with reduced motion it moves at once", NSEqualPoints([cv frameForKey: @"c1"].origin, NSMakePoint(20, 20)));
      [cv setCamera: TRMakeCanvasCamera(0, 0, 1) animated: YES];
      Expect("...and so does the camera", Near(cv.camera.offset.x, 0) && Near(cv.camera.scale, 1));
      [TRBoxView setReducesMotionOverride: nil];

      /* From code. */
      method_setImplementation(lm, gLayout);
      TRBoxView *mine = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                           @"<column style=\"padding: 8px\"><label>Built by the app</label></column>" name: @"m.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      [cv addChildView: mine forKey: @"app-1" position: NSMakePoint(-300, -40)];
      NSRect fm = [cv frameForKey: @"app-1"];
      Expect("a view from code: at its position (negative is fine), at its content's size",
             Near(fm.origin.x, -300) && Near(fm.origin.y, -40) && fm.size.width > 40 && fm.size.height > 16);
      [cv removeChildForKey: @"app-1"];
      Expect("...and removed by key", [cv childViewForKey: @"app-1"] == nil && [mine superview] == nil);

      /* Pixels: a child far from the canvas's init size is drawn (GNUstep's
         -setFrame: skips -setFrameSize:; found by cardtable), and the
         canvas paints its background-color. */
      {
        NSString *ps = @"<column style=\"flex-grow: 1\"><canvas id=\"pc\" no-outlet=\"yes\" style=\"flex-grow: 1; background-color: #00ff00\">"
          @"<column data-key=\"far\" no-outlet=\"yes\" style=\"left: 400px; top: 300px; width: 120px; height: 90px; background-color: #e01b24\"/>"
          @"</canvas></column>";
        TRBoxView *pr = [TRLoader loadDocument: [TRMarkupDocument documentWithString: ps name: @"px.trellis" error: &err]
                                         owner: nil options: nil error: &err];
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 680) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        [pw setContentView: pr];
        [pr setFrame: NSMakeRect(0, 0, 900, 680)];
        [pr layoutTrellis];
        [pw orderFront: nil];
        [pr display];
        TRCanvasView *pc = (TRCanvasView *)[TRLoader viewWithIdentifier: @"pc" inView: pr];
        NSBitmapImageRep *rep = [pc bitmapImageRepForCachingDisplayInRect: [pc bounds]];
        [pc cacheDisplayInRect: [pc bounds] toBitmapImageRep: rep];
        CGFloat sx = [rep pixelsWide] / NSWidth([pc bounds]);
        NSColor *mid = [[rep colorAtX: (NSInteger)(460 * sx) y: (NSInteger)(345 * sx)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *bgc = [[rep colorAtX: (NSInteger)(50 * sx) y: (NSInteger)(50 * sx)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        Expect("a child at 400,300 in a 900x680 canvas is drawn (its colour at its centre)",
               [mid redComponent] > 0.8 && [mid greenComponent] < 0.3);
        Expect("<canvas background-color> is painted", [bgc greenComponent] > 0.9 && [bgc redComponent] < 0.1);
        NSDictionary *tree = TRFrameTreeForView(pr);
        NSDictionary *cn = [tree[@"children"] firstObject];
        NSDictionary *kid = [cn[@"children"] firstObject];
        Expect("the frame tree lists a canvas's children with key and world position",
               [cn[@"canvas"][@"count"] intValue] == 1 && [kid[@"key"] isEqual: @"far"]
               && [kid[@"world"][@"x"] doubleValue] == 400 && [kid[@"width"] doubleValue] == 120);
        [pw close];
      }

      /* Zoomed text keeps its measured width (GNUstep's cairo back end
         drew glyphs at its own hinted advances under a scale: gaps in
         words, clipped labels; found by cardtable). The ink of a long
         line at 0.8 is 0.8 of its ink at 1, within 2 px. */
      {
        NSString *ts = @"<column style=\"flex-grow: 1\"><canvas id=\"tc\" no-outlet=\"yes\" style=\"flex-grow: 1; background-color: #ffffff\">"
          @"<row data-key=\"t\" no-outlet=\"yes\" style=\"left: 10px; top: 10px\"><label style=\"color: #000000; font-size: %@px\">"
          @"Turns scraped hearing dockets into rows; well lookup by API number</label></row>"
          @"</canvas></column>";
        ts = [NSString stringWithFormat: ts, @"12"];
        TRBoxView *tr = [TRLoader loadDocument: [TRMarkupDocument documentWithString: ts name: @"tx.trellis" error: &err]
                                         owner: nil options: nil error: &err];
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 120) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tr];
        [tr setFrame: NSMakeRect(0, 0, 700, 120)];
        [tr layoutTrellis];
        [tw orderFront: nil];
        TRCanvasView *tc = (TRCanvasView *)[TRLoader viewWithIdentifier: @"tc" inView: tr];
        CGFloat (^ink)(CGFloat) = ^CGFloat(CGFloat scale) {
          tc.camera = TRMakeCanvasCamera(0, 0, scale);
          [tr display];
          NSBitmapImageRep *rep = [tc bitmapImageRepForCachingDisplayInRect: [tc bounds]];
          [tc cacheDisplayInRect: [tc bounds] toBitmapImageRep: rep];
          CGFloat k = [rep pixelsWide] / NSWidth([tc bounds]);
          NSInteger lo = NSIntegerMax, hi = -1;
          for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
            for (NSInteger x = 0; x < [rep pixelsWide]; x++)
              {
                NSUInteger px[4] = {0};
                [rep getPixel: px atX: x y: y];
                if (px[0] < 128) { if (x < lo) lo = x; if (x > hi) hi = x; }
              }
          return hi >= lo ? (hi - lo + 1) / k : 0;
        };
        CGFloat w1 = ink(1), w8 = ink(0.8);
        Expect("zoomed text keeps its measured width (ink at 0.8 is 0.8 of ink at 1, within 2 px)",
               w1 > 200 && fabs(w8 - 0.8 * w1) <= 2);
        if (!(w1 > 200 && fabs(w8 - 0.8 * w1) <= 2)) printf("     ink %.1f at 1, %.1f at 0.8 (want %.1f)\n", w1, w8, 0.8 * w1);
#ifdef GNUSTEP
        /* Under the default theme the hinted advances happen to round to
           the same width (Adwaita's settings show the difference, 3 px
           here), so also check the mechanism: once a zoomed canvas has
           drawn, the cairo back end's glyph drawing is Trellis's. */
        {
          Class cfi = NSClassFromString(@"CairoFontInfo");
          IMP imp = cfi ? class_getMethodImplementation(cfi, NSSelectorFromString(@"drawGlyphs:length:on:")) : NULL;
          Dl_info di;
          BOOL ours = imp && dladdr((void *)imp, &di) && di.dli_fname && strstr(di.dli_fname, "libTrellis") != NULL
                      && strstr(di.dli_fname, "libTrellisEngine") == NULL;
          Expect("a zoomed canvas draws its glyphs at the layout's advances (CairoFontInfo's drawing is Trellis's)",
                 cfi == nil || ours || [[NSUserDefaults standardUserDefaults] boolForKey: @"TrellisCanvasHintedText"]);
        }
#endif
        [tw close];
      }

      /* Errors. */
      NSError *e1 = LoadError(@"<column><canvas min-zoom=\"0\"/></column>");
      Expect("min-zoom=\"0\" fails the load", e1 != nil && [[e1 localizedDescription] rangeOfString: @"min-zoom"].location != NSNotFound);
      NSError *e2 = LoadError(@"<column><canvas><box data-key=\"a\" no-outlet=\"yes\"/><box data-key=\"a\" no-outlet=\"yes\"/></canvas></column>");
      Expect("two children with one key fail the load", e2 != nil && [[e2 localizedDescription] rangeOfString: @"key"].location != NSNotFound);
      NSError *e3 = LoadError(@"<column><canvas><label anchor=\"nope\">3</label></canvas></column>");
      Expect("an overlay anchored to a key no child has fails the load", e3 != nil && [[e3 localizedDescription] rangeOfString: @"nope"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "CANVAS FAIL" : "CANVAS OK");
  return gFail ? 1 : 0;
}
