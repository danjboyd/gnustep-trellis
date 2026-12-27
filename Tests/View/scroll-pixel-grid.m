/* At 1.5x (set here), a scroll box between device pixels (gnustep-gui's
   own 19 pt scroller is 28.5 pixels; a 10.5 pt padding too) keeps its scroll position and
   draws its content on whole pixels: the clip view's frame is snapped
   after -tile, and the scroll origin is constrained on the document's
   pixel grid. gnustep-gui rounded it relative to the current origin, so
   each layout moved a scroll at 100 on by half a pixel, and an unscrolled
   view sat off 0. A <scroll> and a virtual list. GNUstep only. Prints
   SCROLLPIXEL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Src : NSObject <TRVirtualDataSource>
@end
@implementation Src
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return 200; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index
{
  (void)box;
  [(NSTextField *)view setStringValue: [NSString stringWithFormat: @"Row %ld", (long)index]];
}
@end

static BOOL Whole(CGFloat v) { return fabs(v - round(v)) < 0.001; }

/* The document's left and top edges in the window, in device pixels. */
static BOOL DocOnPixels(NSScrollView *s)
{
  NSView *doc = [s documentView];
  NSRect d = [doc convertRect: [doc bounds] toView: nil];
  return Whole(NSMinX(d)) && Whole(NSMinY(d)) && Whole(NSMaxY(d));
}

int main(void)
{
#ifndef GNUSTEP
  printf("SCROLLPIXEL SKIP (GNUstep only)\n");
  return 0;
#else
  @autoreleasepool
    {
      /* At 1.5x whatever the run's scale: at whole scales the layout lands
         on pixels anyway. Before the back end starts. */
      NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
      NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
      vol[@"GSScaleFactor"] = @"1.5";
      [ud removeVolatileDomainForName: NSArgumentDomain];
      [ud setVolatileDomain: vol forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      NSMutableString *rows = [NSMutableString string];
      for (int i = 0; i < 60; i++) [rows appendFormat: @"<label no-outlet=\"yes\">Entry %d</label>", i];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
        @"<column style=\"padding-left: 10.5px; padding-top: 7.5px\">"
        @"<scroll id=\"s\" no-outlet=\"yes\" style=\"height: 150.5px\"><column>%@</column></scroll></column>", rows]
                                                              name: @"sp.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
      if (!root) { printf("     load: %s\nSCROLLPIXEL FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSScrollView *s = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: root];
      printf("     scale %.2f\n", [w userSpaceScaleFactor]);
      Expect("the window is at 1.5x", fabs([w userSpaceScaleFactor] - 1.5) < 0.01);
      NSClipView *clip = [s contentView];
      printf("     <scroll> unscrolled: origin %g, %g\n", NSMinX([clip bounds]), NSMinY([clip bounds]));
      Expect("<scroll> unscrolled: origin exactly 0, 0", NSMinX([clip bounds]) == 0 && NSMinY([clip bounds]) == 0);
      Expect("<scroll>: the document on whole device pixels", DocOnPixels(s));
      [clip scrollToPoint: NSMakePoint(0, 100)];
      [s reflectScrolledClipView: clip];
      for (int i = 0; i < 4; i++)
        {
          [root setFrame: NSMakeRect(0, 0, 300 + 10 * (i % 2), 200)];
          [root layoutTrellis];
          [s tile];
        }
      printf("     <scroll> scrolled to 100, after 4 layouts and tiles: %g\n", NSMinY([clip bounds]));
      Expect("<scroll>: a scroll to 100 stays at 100 across layouts", fabs(NSMinY([clip bounds]) - 100) < 0.001);
      Expect("<scroll>: ... with the document on whole device pixels", DocOnPixels(s));
      [w orderOut: nil];

      /* Scrolled sideways (SCROLLSUBCLASS at 1.5x: 400 became 401). */
      NSMutableString *boxes = [NSMutableString string];
      for (int i = 0; i < 5; i++) [boxes appendString: @"<box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>"];
      TRMarkupDocument *hd = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
        @"<column><scroll id=\"h\" no-outlet=\"yes\" horizontal=\"auto\"><row style=\"gap: 0\">%@</row></scroll></column>", boxes]
                                                             name: @"h.trellis" error: &err];
      TRBoxView *hroot = hd ? [TRLoader loadDocument: hd owner: nil options: nil error: &err] : nil;
      NSWindow *hw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered defer: NO];
      [hw setReleasedWhenClosed: NO];
      [hroot setFrame: NSMakeRect(0, 0, 300, 200)];
      [hw setContentView: hroot];
      [hroot layoutTrellis];
      [hw orderFront: nil];
      NSScrollView *h = (NSScrollView *)[TRLoader viewWithIdentifier: @"h" inView: hroot];
      NSClipView *hc = [h contentView];
      [hc scrollToPoint: NSMakePoint(400, 0)];
      [h reflectScrolledClipView: hc];
      [hroot layoutTrellis];
      [hw setContentSize: NSMakeSize(320, 200)];
      [hroot setFrame: NSMakeRect(0, 0, 320, 200)];
      [hroot layoutTrellis];
      printf("     sideways: scrolled to 400, after a layout and a resize: %g\n", NSMinX([hc bounds]));
      Expect("sideways: a scroll to 400 stays at 400", fabs(NSMinX([hc bounds]) - 400) < 0.001);
      Expect("sideways: the document on whole device pixels", DocOnPixels(h));
      [hw orderOut: nil];

      /* A virtual list at a fractional position. */
      NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      TRVirtualBox *vb = [[TRVirtualBox alloc] initWithFrame: NSMakeRect(10.5, 7.5, 280, 180.5)];
      [vb registerViewFactory: ^NSView *{
        NSTextField *t = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 24)];
        [t setEditable: NO]; [t setBezeled: NO];
        return t;
      } forKind: @"default"];
      [vb setEstimatedSize: 24];
      Src *src = [Src new];
      [vb setDataSource: src];
      [[w2 contentView] addSubview: vb];
      [vb reloadData];
      [w2 orderFront: nil];
      NSClipView *vc = [vb contentView];
      [vc scrollToPoint: NSMakePoint(0, 240)];
      [vb reflectScrolledClipView: vc];
      for (int i = 0; i < 4; i++)
        {
          [vb setFrame: NSMakeRect(10.5, 7.5, 280 + 10 * (i % 2), 180.5)];
          [vb tile];
        }
      printf("     virtual list scrolled to 240, after 4 resizes and tiles: %g\n", NSMinY([vc bounds]));
      Expect("virtual list: a scroll to 240 stays at 240", fabs(NSMinY([vc bounds]) - 240) < 0.001);
      Expect("virtual list: the document on whole device pixels", DocOnPixels(vb));
      [w2 orderOut: nil];
      printf(gFail ? "SCROLLPIXEL FAIL\n" : "SCROLLPIXEL OK\n");
      return gFail ? 1 : 0;
    }
#endif
}
