/* -[TRCanvasView cameraDidChange] (aimanager-next's InkKit overlay on
   Card Table): a subclass hears every camera change, with the camera
   already applied: each step of a glide, a pan, a zoom, a set and a
   resize. Prints CANVASCAMERAHOOK OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface InkCanvas : TRCanvasView
@property (nonatomic) int calls;
@property (nonatomic) BOOL stale;   /* a call that saw a camera not yet applied */
@property (nonatomic, strong) NSMutableArray *scales;
@end
@implementation InkCanvas
- (void)cameraDidChange
{
  _calls++;
  TRCanvasCamera c = self.camera;
  NSRect v = [self visibleWorldRect];
  if (fabs(NSMinX(v) - c.offset.x) > 1e-6 || fabs(NSWidth(v) - NSWidth([self bounds]) / c.scale) > 1e-6) _stale = YES;
  [_scales addObject: @(c.scale)];
}
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      InkCanvas *cv = [[InkCanvas alloc] initWithFrame: [[w contentView] bounds]];
      Expect("called once while initializing", cv.calls >= 1);
      cv.scales = [NSMutableArray array];
      [[w contentView] addSubview: cv];
      [w orderFront: nil];

      cv.calls = 0;
      [cv setCamera: TRMakeCanvasCamera(10, 20, 1.5)];
      Expect("-setCamera: calls it once", cv.calls == 1);

      cv.calls = 0;
      [cv panBy: NSMakeSize(15, 0)];
      Expect("-panBy: calls it", cv.calls >= 1);
      cv.calls = 0;
      [cv zoomBy: 1.25 aboutPoint: NSMakePoint(100, 100)];
      Expect("-zoomBy:aboutPoint: calls it", cv.calls >= 1);
      cv.calls = 0;
      [cv setFrameSize: NSMakeSize(380, 280)];
      Expect("a resize calls it", cv.calls >= 1);

      /* A glide: one call per step, the scale moving between the ends. */
      cv.calls = 0;
      [cv.scales removeAllObjects];
      [cv setCamera: TRMakeCanvasCamera(0, 0, 0.5) animated: YES];
      NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 3];
      while ([until timeIntervalSinceNow] > 0
             && !(cv.scales.count > 0 && fabs([cv.scales.lastObject doubleValue] - 0.5) < 1e-9))
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      int mid = 0;
      for (NSNumber *n in cv.scales) if ([n doubleValue] < 1.875 - 1e-6 && [n doubleValue] > 0.5 + 1e-6) mid++;
      printf("     glide: %d calls, %d between the ends\n", cv.calls, mid);
      Expect("a glide calls it at its steps, not only at the end", mid >= 2);
      Expect("the glide's last call has the target camera", fabs([cv.scales.lastObject doubleValue] - 0.5) < 1e-9);
      Expect("every call sees the camera already applied", !cv.stale);

      printf(gFail ? "CANVASCAMERAHOOK FAIL\n" : "CANVASCAMERAHOOK OK\n");
    }
  return gFail ? 1 : 0;
}
