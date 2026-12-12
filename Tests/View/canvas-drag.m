/* <canvas> direct manipulation (headless, Card Table's item 2):
   - no delegate: nothing drags; a refused began: nothing moves;
   - a drag: began, changed, ended, with proposed positions; live moves
     only when the delegate says YES; NO at the end puts them back;
   - the drop target: c1 dragged onto c2 reports c2;
   - snap-grid 20: a drag to x 103 proposes 100; with Option (Alt), 103;
   - a guide: a drag ending 3 pt off a sibling's top lands on it and
     reports the guide;
   - selection: click, Shift-click, background click; a marquee over
     three children selects exactly those three; a selection drags
     together;
   - Escape cancels a drag; a press on a button inside a child goes to
     the button.
   Prints CANVASDRAG OK. */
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
@property (nonatomic) BOOL acceptBegan, acceptChanged, acceptEnded;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *phases;
@property (nonatomic, strong) TRCanvasDrag *last;
@property (nonatomic, strong) NSMutableArray *clicks;
@property (nonatomic) int selectionChanges;
@end
@implementation Owner
- (BOOL)canvas:(TRCanvasView *)canvas shouldApplyDrag:(TRCanvasDrag *)drag
{
  [self.phases addObject: @(drag.phase)];
  self.last = drag;
  switch (drag.phase)
    {
    case TRCanvasDragPhaseBegan: return self.acceptBegan;
    case TRCanvasDragPhaseChanged: return self.acceptChanged;
    case TRCanvasDragPhaseEnded: return self.acceptEnded;
    default: return NO;
    }
}
- (void)canvas:(TRCanvasView *)canvas didClickKey:(NSString *)key event:(NSEvent *)event
{
  [self.clicks addObject: key ?: [NSNull null]];
}
- (void)canvasSelectionDidChange:(TRCanvasView *)canvas { self.selectionChanges++; }
- (void)noop:(id)sender {}
@end

static NSWindow *gWin;
static TRCanvasView *gCanvas;

static NSEvent *Mouse(NSEventType type, NSPoint canvasPoint, NSUInteger flags)
{
  NSPoint wp = [gCanvas convertPoint: canvasPoint toView: nil];
  return [NSEvent mouseEventWithType: type location: wp modifierFlags: flags timestamp: 0
                        windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

/* A press at a, drags through the points, and a release at the last. */
static void Drag(NSPoint a, NSPoint b, NSUInteger flags)
{
  [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, a, flags)];
  NSPoint mid = NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2);
  [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, mid, flags)];
  [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, b, flags)];
  [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, b, flags)];
}

static void Click(NSPoint a, NSUInteger flags)
{
  [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, a, flags)];
  [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, a, flags)];
}

static NSPoint Pos(NSString *k) { return [gCanvas frameForKey: k].origin; }
static BOOL At(NSString *k, CGFloat x, CGFloat y) { NSPoint p = Pos(k); return fabs(p.x - x) < 0.01 && fabs(p.y - y) < 0.01; }

static void Reset(void)
{
  NSDictionary *home = @{ @"c1": @[@0, @0], @"c2": @[@150, @0], @"c3": @[@0, @150], @"c4": @[@400, @400], @"c5": @[@600, @210] };
  for (NSString *k in home) [gCanvas setPosition: NSMakePoint([home[k][0] doubleValue], [home[k][1] doubleValue]) forKey: k];
  gCanvas.selectedKeys = @[];
  gCanvas.camera = TRMakeCanvasCamera(0, 0, 1);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @YES];   /* glides land at once */
      NSString *src =
        @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" style=\"flex-grow: 1\">"
        @"<box data-key=\"c1\" no-outlet=\"yes\" style=\"left: 0px; top: 0px; width: 100px; height: 100px\"><label>One</label></box>"
        @"<box data-key=\"c2\" no-outlet=\"yes\" style=\"left: 150px; top: 0px; width: 100px; height: 100px\"/>"
        @"<box data-key=\"c3\" no-outlet=\"yes\" style=\"left: 0px; top: 150px; width: 100px; height: 100px\"/>"
        @"<box data-key=\"c4\" no-outlet=\"yes\" style=\"left: 400px; top: 400px; width: 100px; height: 100px\"/>"
        @"<box data-key=\"c5\" no-outlet=\"yes\" style=\"left: 600px; top: 210px; width: 100px; height: 100px\">"
        @"<button id=\"b5\" no-outlet=\"yes\" title=\"Open\" action=\"noop:\"/></box>"
        @"</canvas></column>";
      Owner *owner = [Owner new];
      owner.phases = [NSMutableArray array];
      owner.clicks = [NSMutableArray array];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"drag.trellis" error: &err]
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
      Expect("the owner (a TRCanvasDelegate) is the canvas's delegate", gCanvas.delegate == owner);
      Reset();

      /* No delegate: nothing drags. */
      gCanvas.delegate = nil;
      Drag(NSMakePoint(50, 50), NSMakePoint(250, 250), 0);
      Expect("without a delegate a child doesn't move", At(@"c1", 0, 0));
      gCanvas.delegate = owner;

      /* A refused began. */
      owner.acceptBegan = NO;
      [owner.phases removeAllObjects];
      Drag(NSMakePoint(50, 50), NSMakePoint(250, 350), 0);
      Expect("a began the delegate refuses: nothing moves, and no more is asked",
             At(@"c1", 0, 0) && [owner.phases isEqual: @[ @(TRCanvasDragPhaseBegan) ]] && gCanvas.currentDrag == nil);

      /* Live drag, kept. */
      owner.acceptBegan = owner.acceptChanged = owner.acceptEnded = YES;
      [owner.phases removeAllObjects];
      Reset();
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(150, 300), 0)];
      BOOL live = At(@"c1", 100, 250);
      TRCanvasDrag *mid = gCanvas.currentDrag;
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(250, 350), 0)];
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(250, 350), 0)];
      Expect("a drag: began, changed, changed, ended", [owner.phases isEqual: @[ @0, @1, @1, @2 ]]);
      Expect("...moves live when the delegate says YES, and stays at the end",
             live && mid != nil && [mid.key isEqual: @"c1"] && At(@"c1", 200, 300) && gCanvas.currentDrag == nil);
      Expect("...proposedPosition is c1's", NSEqualPoints(owner.last.proposedPosition, NSMakePoint(200, 300))
             && NSEqualPoints([owner.last.startPositions[@"c1"] pointValue], NSZeroPoint));

      /* Not live; put back at the end. */
      Reset();
      owner.acceptChanged = NO;
      owner.acceptEnded = NO;
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(250, 330), 0)];
      BOOL stayed = At(@"c1", 0, 0);
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(250, 330), 0)];
      Expect("changed NO: the child stays put during the drag", stayed);
      Expect("ended NO: it's back where it began", At(@"c1", 0, 0));
      owner.acceptChanged = owner.acceptEnded = YES;

      /* Drop target. */
      Reset();
      NSArray *stack = [[gCanvas.worldView subviews] copy];
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(200, 50), 0)];
      BOOL onTop = [[gCanvas.worldView subviews] lastObject] == [gCanvas childViewForKey: @"c1"];
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(200, 50), 0)];
      Expect("c1 dragged onto c2: dropTargetKey is c2", [owner.last.dropTargetKey isEqual: @"c2"]);
      Expect("the dragged child is in front while it moves, and back in its place after",
             onTop && [[gCanvas.worldView subviews] isEqualToArray: stack]);
      Reset();
      Drag(NSMakePoint(50, 50), NSMakePoint(330, 470), 0);
      Expect("dropped on the background: no drop target", owner.last.dropTargetKey == nil);

      /* Snap grid. */
      Reset();
      gCanvas.snapGrid = 20;
      Drag(NSMakePoint(50, 50), NSMakePoint(153, 50), 0);
      Expect("snap-grid 20: a drag to x 103 proposes 100, snapped", At(@"c1", 100, 0) && owner.last.snapped);
      Reset();
      Drag(NSMakePoint(50, 50), NSMakePoint(153, 50), NSEventModifierFlagOption);
      Expect("...with Option (Alt): 103, not snapped", At(@"c1", 103, 0) && !owner.last.snapped);
      gCanvas.snapGrid = 0;

      /* A guide. */
      Reset();
      Drag(NSMakePoint(50, 50), NSMakePoint(50, 257), 0);
      TRCanvasGuide *hg = nil;
      for (TRCanvasGuide *g in owner.last.guides) if (!g.vertical) hg = g;
      Expect("a drag ending 3 pt off c5's top lands on it (y 210)", At(@"c1", 0, 210));
      Expect("...and reports the guide (y = 210, c5)", hg != nil && fabs(hg.position - 210) < 0.01 && [hg.siblingKey isEqual: @"c5"]
             && hg.from <= 0 && hg.to >= 700);
      gCanvas.snapsToGuides = NO;
      Reset();
      Drag(NSMakePoint(50, 50), NSMakePoint(50, 257), 0);
      Expect("snap-guides off: it lands where it was dropped (207)", At(@"c1", 0, 207) && [owner.last.guides count] == 0);
      gCanvas.snapsToGuides = YES;

      /* Selection. */
      Reset();
      owner.selectionChanges = 0;
      [owner.clicks removeAllObjects];
      Click(NSMakePoint(50, 50), 0);
      Expect("a click selects the child, and tells the delegate", [gCanvas.selectedKeys isEqual: @[ @"c1" ]]
             && owner.selectionChanges == 1 && [owner.clicks isEqual: @[ @"c1" ]]);
      Click(NSMakePoint(200, 50), NSEventModifierFlagShift);
      Expect("Shift-click adds", [gCanvas.selectedKeys isEqual: (@[ @"c1", @"c2" ])]);
      Click(NSMakePoint(50, 50), NSEventModifierFlagShift);
      Expect("Shift-click on a selected one removes it", [gCanvas.selectedKeys isEqual: @[ @"c2" ]]);
      Click(NSMakePoint(300, 120), 0);
      Expect("a background click clears it (and reports a nil key)", [gCanvas.selectedKeys count] == 0 && [[owner.clicks lastObject] isEqual: [NSNull null]]);

      /* Marquee: Shift-drag on the background. */
      Reset();
      gCanvas.camera = TRMakeCanvasCamera(-100, -100, 1);
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(10, 10), NSEventModifierFlagShift)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(200, 200), NSEventModifierFlagShift)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(360, 360), NSEventModifierFlagShift)];
      NSRect mq = gCanvas.marqueeRect;
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(360, 360), NSEventModifierFlagShift)];
      NSSet *got = [NSSet setWithArray: gCanvas.selectedKeys];
      Expect("a marquee over three children selects exactly those three",
             [got isEqual: [NSSet setWithObjects: @"c1", @"c2", @"c3", nil]]);
      Expect("...marqueeRect is in world coordinates while it's drawn, and empty after",
             fabs(NSMinX(mq) + 90) < 0.01 && fabs(NSMaxX(mq) - 260) < 0.01 && NSIsEmptyRect(gCanvas.marqueeRect));
      TRCanvasCamera before = gCanvas.camera;
      gCanvas.backgroundDragSelects = YES;
      Drag(NSMakePoint(700, 20), NSMakePoint(790, 90), 0);
      Expect("background-drag=select: a plain background drag draws a marquee, not a pan",
             NSEqualPoints(gCanvas.camera.offset, before.offset));
      gCanvas.backgroundDragSelects = NO;

      /* A selection drags together. */
      Reset();
      gCanvas.selectedKeys = @[ @"c1", @"c2" ];
      Drag(NSMakePoint(50, 50), NSMakePoint(50, 550), 0);
      Expect("dragging a selected child moves the selection together",
             At(@"c1", 0, 500) && At(@"c2", 150, 500) && [owner.last.keys isEqual: (@[ @"c1", @"c2" ])]);

      /* Escape. */
      Reset();
      [gCanvas mouseDown: Mouse(NSEventTypeLeftMouseDown, NSMakePoint(50, 50), 0)];
      [gCanvas mouseDragged: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(250, 330), 0)];
      [gCanvas cancelOperation: nil];
      Expect("Escape cancels: the children go back, and the delegate hears Cancelled",
             At(@"c1", 0, 0) && gCanvas.currentDrag == nil && [[owner.phases lastObject] intValue] == TRCanvasDragPhaseCancelled);
      [gCanvas mouseUp: Mouse(NSEventTypeLeftMouseUp, NSMakePoint(250, 330), 0)];

      /* A control inside a child keeps its press; a label doesn't. */
      Reset();
      [root display];
      NSView *b5 = [TRLoader viewWithIdentifier: @"b5" inView: root];
      NSPoint bp = [[root superview] convertPoint: NSMakePoint(NSMidX([b5 bounds]), NSMidY([b5 bounds])) fromView: b5];
      NSView *onLabel = [root hitTest: [[root superview] convertPoint: NSMakePoint(10, 10) fromView: gCanvas]];
      Expect("a press on a button inside a child goes to the button", [root hitTest: bp] == b5);
      Expect("a press on a child's label comes to the canvas (to drag it)", onLabel == gCanvas);
      [gWin close];
      [TRBoxView setReducesMotionOverride: nil];
    }
  printf("%s\n", gFail ? "CANVASDRAG FAIL" : "CANVASDRAG OK");
  return gFail ? 1 : 0;
}
