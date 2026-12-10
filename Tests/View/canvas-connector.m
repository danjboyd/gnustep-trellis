/* <canvas> connectors (headless, Card Table's item 8):
   - <connector from to> draws an arrow from c1's edge to c2's edge;
   - moving c2 re-routes it; the line is drawn (a pixel on it isn't the
     background);
   - a click on it sends its action, sets clickedConnectorKey and tells
     the delegate; a click away from it doesn't;
   - a connector without to= fails the load.
   Prints CANVASCONNECTOR OK. */
#import <AppKit/AppKit.h>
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

@interface Owner : NSObject <TRCanvasDelegate>
@property (nonatomic) int actions;
@property (nonatomic, strong) NSString *told;
@end
@implementation Owner
- (void)linkClicked:(TRCanvasView *)c { self.actions++; }
- (void)canvas:(TRCanvasView *)c didClickConnectorKey:(NSString *)key { self.told = key; }
@end

static NSWindow *gWin;
static TRCanvasView *gCanvas;
static NSEvent *Mouse(NSEventType t, NSPoint canvasPoint)
{
  return [NSEvent mouseEventWithType: t location: [gCanvas convertPoint: canvasPoint toView: nil] modifierFlags: 0 timestamp: 0
                        windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.5; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src =
        @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" style=\"flex-grow: 1; background-color: #ffffff\">"
        @"<box data-key=\"c1\" no-outlet=\"yes\" style=\"left: 20px; top: 100px; width: 100px; height: 60px; background-color: #dddddd\"/>"
        @"<box data-key=\"c2\" no-outlet=\"yes\" style=\"left: 320px; top: 100px; width: 100px; height: 60px; background-color: #dddddd\"/>"
        @"<connector data-key=\"l1\" from=\"c1\" to=\"c2\" action=\"linkClicked:\" style=\"border-color: #000000; border-width: 3px\"/>"
        @"</canvas></column>";
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"conn.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 300) styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 500, 300)];
      [root layoutTrellis];
      [gWin orderFront: nil];
      gCanvas = (TRCanvasView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);

      NSPoint a, b;
      BOOL got = [gCanvas getConnectorStart: &a end: &b forKey: @"l1"];
      Expect("the connector runs from c1's right edge to c2's left edge",
             got && [gCanvas.connectorKeys isEqual: @[ @"l1" ]] && Near(a.x, 120) && Near(a.y, 130) && Near(b.x, 320) && Near(b.y, 130));

      [root display];
      NSBitmapImageRep *rep = [gCanvas bitmapImageRepForCachingDisplayInRect: [gCanvas bounds]];
      [gCanvas cacheDisplayInRect: [gCanvas bounds] toBitmapImageRep: rep];
      CGFloat k = [rep pixelsWide] / NSWidth([gCanvas bounds]);
      NSColor *mid = [[rep colorAtX: (NSInteger)(220 * k) y: (NSInteger)(130 * k)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect("the line is drawn (dark at its middle)", [mid redComponent] < 0.5);

      [gCanvas setPosition: NSMakePoint(320, 220) forKey: @"c2"];
      [gCanvas getConnectorStart: &a end: &b forKey: @"l1"];
      Expect("moving c2 re-routes it (it now leaves c1 lower down)", b.y > 200 && a.y > 130);
      [gCanvas setPosition: NSMakePoint(320, 100) forKey: @"c2"];

      Expect("the connector is found at its middle, nothing far from it",
             [[gCanvas connectorKeyAtCanvasPoint: NSMakePoint(220, 131)] isEqual: @"l1"] && [gCanvas connectorKeyAtCanvasPoint: NSMakePoint(220, 40)] == nil);
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(220, 131))];
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(220, 131))];
      Expect("a click on it sends its action and tells the delegate",
             owner.actions == 1 && [owner.told isEqual: @"l1"] && [gCanvas.clickedConnectorKey isEqual: @"l1"]);
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(220, 40))];
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(220, 40))];
      Expect("a click away from it doesn't", owner.actions == 1);
      [gCanvas removeConnectorForKey: @"l1"];
      Expect("removeConnectorForKey:", [gCanvas.connectorKeys count] == 0);

      NSError *e1 = nil;
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString: @"<column><canvas><box data-key=\"a\" no-outlet=\"yes\"/><connector from=\"a\"/></canvas></column>"
                                                             name: @"bad.trellis" error: &e1];
      TRBoxView *bad = bd ? [TRLoader loadDocument: bd owner: nil options: nil error: &e1] : nil;
      Expect("a connector without to= fails the load", bad == nil && [[e1 localizedDescription] rangeOfString: @"connector"].location != NSNotFound);
      [gWin close];
    }
  printf("%s\n", gFail ? "CANVASCONNECTOR FAIL" : "CANVASCONNECTOR OK");
  return gFail ? 1 : 0;
}
