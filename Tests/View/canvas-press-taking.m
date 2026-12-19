/* TRCanvasPressTaking (aimanager-next's InkKit overlay on Card Table): a
   view over the canvas, or in it, that adopts the protocol gets the
   presses on it (and on its subviews), where a plain view's go to the
   canvas to drag and select. An overlay whose -hitTest: returns nil
   while idle lets presses through to a child's control under it, or to
   the canvas. Prints CANVASPRESSTAKING OK. */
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

@interface InkOverlay : NSView <TRCanvasPressTaking>
@property (nonatomic) BOOL drawing;   /* a drawing tool is on */
@end
@implementation InkOverlay
- (NSView *)hitTest:(NSPoint)p { return _drawing ? [super hitTest: p] : nil; }
@end

@interface PinView : NSView <TRCanvasPressTaking>
@end
@implementation PinView
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      NSView *content = [w contentView];
      TRCanvasView *cv = [[TRCanvasView alloc] initWithFrame: [content bounds]];
      [content addSubview: cv];
      [cv setCamera: TRMakeCanvasCamera(0, 0, 1)];

      /* A child with a button, at the world's origin. */
      NSView *card = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 120, 80)];
      NSButton *button = [[NSButton alloc] initWithFrame: NSMakeRect(10, 10, 60, 24)];
      [card addSubview: button];
      [cv addChildView: card forKey: @"card" position: NSMakePoint(40, 40)];
      [w orderFront: nil];
      NSPoint onButton = [content convertPoint: NSMakePoint(20, 20) fromView: button];
      NSPoint onCard = [content convertPoint: NSMakePoint(100, 70) fromView: card];
      NSPoint empty = NSMakePoint(350, 250);

      Expect("a press on a child's button goes to the button", [content hitTest: onButton] == button);
      Expect("a press on a child's background goes to the canvas", [content hitTest: onCard] == cv);

      /* A plain view over the canvas: the canvas takes its presses. */
      NSView *plain = [[NSView alloc] initWithFrame: [cv bounds]];
      [cv addSubview: plain];
      Expect("a plain view over the canvas: the canvas has the press", [content hitTest: empty] == cv);
      [plain removeFromSuperview];

      /* An overlay adopting the protocol, over the whole canvas. */
      InkOverlay *ink = [[InkOverlay alloc] initWithFrame: [cv bounds]];
      [cv addSubview: ink];
      ink.drawing = YES;
      Expect("drawing: the overlay has a press on empty canvas", [content hitTest: empty] == ink);
      Expect("drawing: the overlay has a press over a child's button", [content hitTest: onButton] == ink);
      ink.drawing = NO;
      Expect("idle: a press on a child's button goes to the button", [content hitTest: onButton] == button);
      Expect("idle: a press on empty canvas goes to the canvas", [content hitTest: empty] == cv);

      /* A subview of an adopting view has its presses too. */
      ink.drawing = YES;
      NSView *nib = [[NSView alloc] initWithFrame: NSMakeRect(300, 200, 80, 80)];
      [ink addSubview: nib];
      Expect("a subview of the overlay has its presses", [content hitTest: empty] == nib);
      [ink removeFromSuperview];

      /* A canvas child adopting it: presses on it are its own. */
      PinView *m = [[PinView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
      [cv addChildView: m forKey: @"marker" position: NSMakePoint(300, 200)];
      NSPoint onMarker = [content convertPoint: NSMakePoint(25, 25) fromView: m];
      Expect("a canvas child adopting it has its presses", [content hitTest: onMarker] == m);

      [w close];
      printf(gFail ? "CANVASPRESSTAKING FAIL\n" : "CANVASPRESSTAKING OK\n");
    }
  return gFail ? 1 : 0;
}
