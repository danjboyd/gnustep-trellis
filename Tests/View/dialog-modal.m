/* A dialog shown with -beginForWindow:completion: is modal to its window
   (GTK's modal dialogs; aimanager-next found the dimmed window still
   live: a click behind switched its screen with Share still up):
   - clicks on the window's content don't reach it while the dialog is
     shown, and a click there brings the dialog back to the front, key;
   - the window can't become key while it is shown (its keys would go to
     the window's controls): the dialog is made key again (counted, as
     headless there's no window manager to move focus);
   - another window of the app stays live;
   - after the dialog ends, the window's clicks work again.
   Clicks are sent as mouse events through -[NSWindow sendEvent:], as
   the event loop delivers them. Prints DIALOGMODAL OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, strong) id behind, d, other;
@property (nonatomic) int count, otherCount;
@end
@implementation Owner
- (void)count:(id)sender { (void)sender; self.count++; }
- (void)countOther:(id)sender { (void)sender; self.otherCount++; }
@end

/* Headless there's no window manager to move focus, so key state isn't
   reliable: count the dialog asking to be key instead. */
static NSWindow *gPanel;
static int gRaised;
static IMP gMKOF;
static void CountMKOF(id self, SEL _cmd, id sender)
{
  if (self == gPanel) gRaised++;
  ((void (*)(id, SEL, id))gMKOF)(self, _cmd, sender);
}

static void Turn(void)
{
  for (int i = 0; i < 3; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

/* A click at the middle of a view, delivered to its window. GNUstep's
   NSButton tracks the press until the mouse-up, which it takes from the
   queue: post it first. */
static void Click(NSView *v)
{
  NSWindow *w = [v window];
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p modifierFlags: 0 timestamp: 0
                                 windowNumber: [w windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 1];
  NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: p modifierFlags: 0 timestamp: 0
                               windowNumber: [w windowNumber] context: nil eventNumber: 2 clickCount: 1 pressure: 0];
  [NSApp postEvent: up atStart: NO];
  [w sendEvent: down];
  /* Drain the mouse-up if nothing took it. */
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSLeftMouseUpMask untilDate: [NSDate distantPast]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
    [w sendEvent: e];
}

static NSWindow *Window(NSRect r, NSView *content)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: r styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: content];
  [(TRBoxView *)content layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  [w display];
  return w;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Method mk = class_getInstanceMethod([NSWindow class], @selector(makeKeyAndOrderFront:));
      gMKOF = method_setImplementation(mk, (IMP)CountMKOF);
      Owner *o = [Owner new];
      NSError *err = nil;
      NSString *src =
        @"<column style=\"padding: 20px\"><button id=\"behind\" action=\"count:\">Behind</button>"
        @"<dialog id=\"d\" title=\"Open\"><button kind=\"close\">Done</button></dialog></column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"dm.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: o options: nil error: &err] : nil;
      TRMarkupDocument *doc2 = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 20px\"><button id=\"other\" action=\"countOther:\">Other</button></column>" name: @"dm2.trellis" error: &err];
      TRBoxView *root2 = doc2 ? [TRLoader loadDocument: doc2 owner: o options: nil error: &err] : nil;
      if (root == nil || root2 == nil) { printf("FAIL load: %s\nDIALOGMODAL FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = Window(NSMakeRect(100, 100, 480, 320), root);
      NSWindow *w2 = Window(NSMakeRect(640, 100, 240, 120), root2);
      [w makeKeyAndOrderFront: nil];
      Turn();

      NSButton *behind = o.behind;
      Click(behind);
      Expect("without a dialog, a click on the button works", o.count == 1);

      TRDialog *d = o.d;
      __block int ended = 0;
      [d beginForWindow: w completion: ^(NSButton *pressed) { (void)pressed; ended++; }];
      Turn();
      Expect("the dialog shows", [d isShown]);
      NSWindow *panel = [[d contentBox] window];

      int n = o.count;
      Click(behind);
      Turn();
      Expect("while it shows, a click on the window's button doesn't reach it", o.count == n);

      [w makeKeyWindow];
      Turn();
      gPanel = panel; gRaised = 0;
      [w resignKeyWindow];   /* headless its key flag can be stale; -becomeKeyWindow posts only on a change */
      [w becomeKeyWindow];
      Turn();
      Expect("the window made key while the dialog shows: the dialog asks to be key again", gRaised > 0);
      gRaised = 0;
      Click(behind);
      Expect("...and a click on the window brings the dialog to the front", gRaised > 0);

      Click(o.other);
      Expect("another window of the app stays live", o.otherCount == 1);
      [d end];
      Turn();
      Expect("the dialog ended", ![d isShown] && ended == 1);
      n = o.count;
      Click(behind);
      Expect("after it ends, the window's button works again", o.count == n + 1);

      /* Twice: the guard comes back with the next showing, and goes. */
      [d beginForWindow: w completion: nil];
      Turn();
      n = o.count;
      Click(behind);
      Expect("shown again: clicks are held again", o.count == n);
      [d end];
      Turn();
      n = o.count;
      Click(behind);
      Expect("...and released again", o.count == n + 1);
      [w2 orderOut: nil];

      printf(gFail ? "DIALOGMODAL FAIL\n" : "DIALOGMODAL OK\n");
    }
  return gFail ? 1 : 0;
}
