/* <canvas> overlays and z-index (headless, Card Table's item 5):
   - a <label> pin anchored to c17's top-right with an offset, kept at
     its screen size (anchor-scale="none"); a token at the bottom-left
     that scales with the canvas;
   - moving c17 (setPosition, a drag) moves both; zooming to 0.3 keeps
     the pin's size on screen and its place on the corner;
   - an overlay isn't a drop target, isn't marquee-selected, and a click
     on it reports its key; it hides when its anchor goes;
   - z-index orders the canvas's children (a group behind its cards);
     -setZIndex:forKey: reorders;
   - load errors: anchor-at, anchor-offset, anchor-scale.
   Prints CANVASANCHOR OK. */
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

static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }

@interface Owner : NSObject <TRCanvasDelegate>
@property (nonatomic, strong) TRCanvasDrag *last;
@property (nonatomic, strong) NSMutableArray *clicks;
@end
@implementation Owner
- (BOOL)canvas:(TRCanvasView *)c shouldApplyDrag:(TRCanvasDrag *)d { self.last = d; return YES; }
- (void)canvas:(TRCanvasView *)c didClickKey:(NSString *)key event:(NSEvent *)e { [self.clicks addObject: key ?: [NSNull null]]; }
@end

static NSWindow *gWin;
static TRCanvasView *gCanvas;

static NSEvent *Mouse(NSEventType type, NSPoint canvasPoint, NSUInteger flags)
{
  NSPoint wp = [gCanvas convertPoint: canvasPoint toView: nil];
  return [NSEvent mouseEventWithType: type location: wp modifierFlags: flags timestamp: 0
                        windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

static void Drag(NSPoint a, NSPoint b, NSUInteger flags)
{
  [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, a, flags)];
  [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2), flags)];
  [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, b, flags)];
  [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, b, flags)];
}

/* An overlay's centre in the canvas's coordinates. */
static NSPoint Centre(NSString *key)
{
  NSView *v = [gCanvas childViewForKey: key];
  NSRect r = [gCanvas convertRect: [v bounds] fromView: v];
  return NSMakePoint(NSMidX(r), NSMidY(r));
}
static NSSize ScreenSize(NSString *key)
{
  NSView *v = [gCanvas childViewForKey: key];
  return [gCanvas convertRect: [v bounds] fromView: v].size;
}

static NSError *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"bad.trellis" error: &err];
  if (d == nil) return err;
  TRBoxView *b = [TRLoader loadDocument: d owner: nil options: nil error: &err];
  return b ? nil : err;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @YES];
      NSString *src =
        @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" style=\"flex-grow: 1\">"
        @"<box data-key=\"c17\" no-outlet=\"yes\" style=\"left: 100px; top: 100px; width: 180px; height: 240px; background-color: Canvas\"/>"
        @"<box data-key=\"c2\" no-outlet=\"yes\" style=\"left: 400px; top: 100px; width: 180px; height: 240px\"/>"
        @"<box data-key=\"group\" no-outlet=\"yes\" style=\"left: 60px; top: 60px; width: 560px; height: 320px; z-index: -1\"/>"
        @"<label data-key=\"pin\" no-outlet=\"yes\" anchor=\"c17\" anchor-at=\"top-right\" anchor-offset=\"-6px 6px\" anchor-scale=\"none\">3</label>"
        @"<box data-key=\"tok\" no-outlet=\"yes\" anchor=\"c17\" anchor-at=\"bottom-left\" style=\"width: 20px; height: 20px\"/>"
        @"</canvas></column>";
      Owner *owner = [Owner new];
      owner.clicks = [NSMutableArray array];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"anchor.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600) styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 800, 600)];
      [root layoutTrellis];
      [gWin orderFront: nil];
      gCanvas = (TRCanvasView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);

      NSPoint pc = Centre(@"pin");
      Expect("the pin sits on c17's top-right corner, offset -6,6 (centre 274,106)", Near(pc.x, 280 - 6) && Near(pc.y, 100 + 6));
      NSPoint tc = Centre(@"tok");
      Expect("the token sits on c17's bottom-left (centre 100,340)", Near(tc.x, 100) && Near(tc.y, 340));
      Expect("overlays know their anchor", [[gCanvas anchorKeyForKey: @"pin"] isEqual: @"c17"] && [gCanvas anchorKeyForKey: @"c17"] == nil);
      NSSize pinSize = ScreenSize(@"pin");
      Expect("a <label> pin has its text's size", pinSize.width > 4 && pinSize.height > 8);

      /* Moving the anchor. */
      [gCanvas setPosition: NSMakePoint(150, 120) forKey: @"c17"];
      pc = Centre(@"pin"); tc = Centre(@"tok");
      Expect("moving c17 moves its pin and its token", Near(pc.x, 330 - 6) && Near(pc.y, 126) && Near(tc.x, 150) && Near(tc.y, 360));

      /* Zoom. */
      [gCanvas setCamera: TRMakeCanvasCamera(0, 0, 0.3)];
      pc = Centre(@"pin");
      NSPoint corner = [gCanvas canvasPointForWorldPoint: NSMakePoint(330, 120)];
      NSSize z = ScreenSize(@"pin"), tz = ScreenSize(@"tok");
      Expect("zoomed to 0.3, the pin keeps its size on screen", Near(z.width, pinSize.width) && Near(z.height, pinSize.height));
      Expect("...and stays on the corner (offset in screen points)", Near(pc.x, corner.x - 6) && Near(pc.y, corner.y + 6));
      Expect("...while the token scales with the canvas (20 -> 6)", Near(tz.width, 6) && Near(tz.height, 6));
      gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);

      /* A drag of c17 carries them. */
      Drag(NSMakePoint(200, 200), NSMakePoint(240, 260), 0);
      NSPoint c17 = [gCanvas positionForKey: @"c17"];
      pc = Centre(@"pin");
      Expect("dragging c17 carries its pin", Near(c17.x, 190) && Near(c17.y, 180) && Near(pc.x, 190 + 180 - 6) && Near(pc.y, 186));

      /* Not a drop target, not in a marquee; a click reports it. */
      NSPoint onTok = Centre(@"tok");
      onTok = NSMakePoint(onTok.x + 5, onTok.y - 5);   /* over the token and inside c17 */
      Drag(NSMakePoint(480, 200), onTok, 0);
      Expect("an overlay isn't a drop target (c2 dropped on the token: c17)", [owner.last.dropTargetKey isEqual: @"c17"]);
      [gCanvas setPosition: NSMakePoint(400, 100) forKey: @"c2"];
      gCanvas.selectedKeys = @[];
      Drag(NSMakePoint(5, 5), NSMakePoint(795, 595), NSEventModifierFlagShift);
      Expect("a marquee over everything leaves overlays out", ![gCanvas.selectedKeys containsObject: @"pin"]
             && ![gCanvas.selectedKeys containsObject: @"tok"] && [gCanvas.selectedKeys containsObject: @"c17"]);
      [owner.clicks removeAllObjects];
      NSArray *selBefore = gCanvas.selectedKeys;
      NSPoint pinAt = Centre(@"pin");
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, pinAt, 0)];
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, pinAt, 0)];
      Expect("a click on the pin reports its key and leaves the selection",
             [owner.clicks isEqual: @[ @"pin" ]] && [gCanvas.selectedKeys isEqual: selBefore]);
      NSPoint pinBefore = Centre(@"pin");
      Drag(pinAt, NSMakePoint(pinAt.x + 80, pinAt.y + 80), 0);
      Expect("dragging a pin doesn't move it", Near(Centre(@"pin").x, pinBefore.x) && Near(Centre(@"pin").y, pinBefore.y));

      /* During a drag, a card's overlays come to the front with it: those
         with z < 0 stay just under it, the rest over it. */
      NSView *peek = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 160, 20)];
      [gCanvas addOverlayView: peek forKey: @"peek" anchorKey: @"c17" at: TRCanvasAnchorTop offset: NSMakePoint(0, -6) scalesWithCanvas: YES];
      [gCanvas setZIndex: -1 forKey: @"peek"];
      gCanvas.selectedKeys = @[];
      NSRect cf = [gCanvas frameForKey: @"c17"];
      NSPoint grab = [gCanvas canvasPointForWorldPoint: NSMakePoint(NSMidX(cf), NSMidY(cf))];
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, grab, 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(grab.x + 20, grab.y), 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(grab.x + 40, grab.y), 0)];
      NSArray *mid = [gCanvas.worldView subviews];
      NSUInteger iCard = [mid indexOfObjectIdenticalTo: [gCanvas childViewForKey: @"c17"]];
      NSUInteger iTok = [mid indexOfObjectIdenticalTo: [gCanvas childViewForKey: @"tok"]];
      NSUInteger iPeek = [mid indexOfObjectIdenticalTo: peek];
      NSUInteger iC2 = [mid indexOfObjectIdenticalTo: [gCanvas childViewForKey: @"c2"]];
      Expect("mid-drag, the dragged card's token stays over it", iTok == [mid count] - 1 && iCard == iTok - 1);
      Expect("...and its z -1 overlay stays just under it, above the other cards", iPeek == iCard - 1 && iPeek > iC2);
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(grab.x + 40, grab.y), 0)];
      [gCanvas removeChildForKey: @"peek"];

      /* z-index. */
      NSArray *stack = [gCanvas.worldView subviews];
      NSView *g = [gCanvas childViewForKey: @"group"];
      Expect("z-index -1: the group, written after the cards, is behind them", [stack firstObject] == g);
      Expect("an overlay that scales is above the cards (z 1 by default)", [stack lastObject] == [gCanvas childViewForKey: @"tok"]);
      [gCanvas setZIndex: 5 forKey: @"group"];
      Expect("setZIndex:forKey: reorders", [[gCanvas.worldView subviews] lastObject] == g && [gCanvas zIndexForKey: @"group"] == 5);
      [gCanvas setZIndex: -1 forKey: @"group"];

      /* A child that ignores the mouse: a scrim over everything. */
      NSView *scrim = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 4000, 4000)];
      [gCanvas addChildView: scrim forKey: @"scrim" position: NSMakePoint(-2000, -2000)];
      [gCanvas setZIndex: 50 forKey: @"scrim"];
      NSRect c17f = [gCanvas frameForKey: @"c17"];
      NSPoint onCard = [gCanvas canvasPointForWorldPoint: NSMakePoint(NSMidX(c17f), NSMidY(c17f))];
      Expect("a scrim on top is what a press finds", [[gCanvas keyAtCanvasPoint: onCard] isEqualToString: @"scrim"]);
      [gCanvas setIgnoresMouse: YES forKey: @"scrim"];
      Expect("setIgnoresMouse: the press finds the card under it",
             [gCanvas ignoresMouseForKey: @"scrim"] && [[gCanvas keyAtCanvasPoint: onCard] isEqualToString: @"c17"]);
      gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);
      NSPoint empty = NSMakePoint(NSMaxX([gCanvas bounds]) - 5, NSMaxY([gCanvas bounds]) - 5);
      Expect("...and on empty table, nothing", [gCanvas keyAtCanvasPoint: empty] == nil);
      Drag(empty, NSMakePoint(empty.x - 30, empty.y - 20), 0);
      Expect("a drag that starts on the scrim pans the table", fabs(gCanvas.camera.offset.x - 30) < 0.5 && fabs(gCanvas.camera.offset.y - 20) < 0.5);
      gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);
      [gCanvas removeChildForKey: @"scrim"];
      Expect("removing it forgets the flag", ![gCanvas ignoresMouseForKey: @"scrim"]);

      /* The anchor goes. */
      [gCanvas removeChildForKey: @"c17"];
      Expect("removing the anchor hides its overlays", [[gCanvas childViewForKey: @"pin"] isHidden] && [[gCanvas childViewForKey: @"tok"] isHidden]);

      /* Errors. */
      NSError *e1 = LoadError(@"<column><canvas><box data-key=\"a\" no-outlet=\"yes\"/><label anchor=\"a\" anchor-at=\"top-middle\">x</label></canvas></column>");
      Expect("anchor-at=\"top-middle\" fails the load", e1 != nil && [[e1 localizedDescription] rangeOfString: @"anchor-at"].location != NSNotFound);
      NSError *e2 = LoadError(@"<column><canvas><box data-key=\"a\" no-outlet=\"yes\"/><label anchor=\"a\" anchor-offset=\"1px 2px 3px\">x</label></canvas></column>");
      Expect("anchor-offset with three values fails the load", e2 != nil && [[e2 localizedDescription] rangeOfString: @"anchor-offset"].location != NSNotFound);
      NSError *e3 = LoadError(@"<column><canvas><box data-key=\"a\" no-outlet=\"yes\"/><label anchor=\"a\" anchor-scale=\"fixed\">x</label></canvas></column>");
      Expect("anchor-scale=\"fixed\" fails the load", e3 != nil && [[e3 localizedDescription] rangeOfString: @"anchor-scale"].location != NSNotFound);
      [gWin close];
      [TRBoxView setReducesMotionOverride: nil];
    }
  printf("%s\n", gFail ? "CANVASANCHOR FAIL" : "CANVASANCHOR OK");
  return gFail ? 1 : 0;
}
