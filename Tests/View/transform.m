/* transform: scale() rotate() (0.21, headless): pixels where they should
   be, frames and clicks unmoved, what's inside repainted, over a list,
   clipped in a scroll, one in another, in transitions, animations and
   under reduced motion, and a field being edited. Prints TRANSFORM OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRBoxView+Testing.h"
#import "../../Source/View/TRBoxView+Internal.h"
#import "../../Source/View/TRTransformOverlay.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSWindow *gWin;
static TRBoxView *gRoot;
static int gClicks;
@interface Owner : NSObject
@end
@implementation Owner
- (void)go:(id)s { (void)s; gClicks++; }
@end
static Owner *gOwner;

static BOOL Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return NO; }
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 300, 200)];
  [gRoot layoutTrellis];
  [gWin display];
  return YES;
}
static TRBoxView *V(NSString *i) { return (TRBoxView *)[TRLoader viewWithIdentifier: i inView: gRoot]; }
static void Spin(double s) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]]; }

static NSBitmapImageRep *gShot;
static void Shoot(void)
{
  [gWin displayIfNeeded];
  Spin(0.02);       /* what was marked for the next turn */
  [gWin displayIfNeeded];
  gShot = [gRoot bitmapImageRepForCachingDisplayInRect: [gRoot bounds]];
  [gRoot cacheDisplayInRect: [gRoot bounds] toBitmapImageRep: gShot];
}
/* 'r', 'g', 'b', 'w' or 'k', '?' for anything between. */
static char At(double x, double y)
{
  double k = [gShot pixelsWide] / NSWidth([gRoot bounds]);
  NSColor *c = [[gShot colorAtX: (NSInteger)(x * k) y: (NSInteger)(y * k)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  int r = [c redComponent] > 0.8, g = [c greenComponent] > 0.8, b = [c blueComponent] > 0.8;
  int dark = ([c redComponent] < 0.2) + ([c greenComponent] < 0.2) + ([c blueComponent] < 0.2);
  if (r + g + b + dark != 3) return '?';
  return r && g && b ? 'w' : r && !g && !b ? 'r' : g && !r && !b ? 'g' : b && !r && !g ? 'b' : dark == 3 ? 'k' : '?';
}
static int Marks(NSRect in, char what)
{
  int n = 0;
  for (double y = NSMinY(in); y < NSMaxY(in); y++) for (double x = NSMinX(in); x < NSMaxX(in); x++) if (At(x, y) == what) n++;
  return n;
}
static void Clock(double t)
{
  [TRBoxView setAnimationTimeOverride: @(t)];
  [gRoot stepLayoutAnimation];
}

#define BASE @"<box style=\"width: 300px; height: 200px; background-color: #ffffff\">"
#define BOX(ID, MORE) @"<box id=\"" ID @"\" no-outlet=\"yes\" style=\"position: absolute; left: 100px; top: 80px; width: 80px; height: 40px; background-color: #ff0000; " MORE @"\"/>"

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gOwner = [Owner new];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin orderFront: nil];

      /* The text of it. */
      TRTransform t;
      Expect("rotate(90deg) scale(2, 3)", TRTransformFromString(@"rotate(0.25turn) scale(2, 300%)", &t, NULL) && t.degrees == 90 && t.scaleX == 2 && t.scaleY == 3);
      Expect("several multiply and add", TRTransformFromString(@"scale(2) rotate(10deg) scaleX(2) scaleY(-1)", &t, NULL) && t.degrees == 10 && t.scaleX == 4 && t.scaleY == -2);
      Expect("a whole turn is none", TRTransformFromString(@"rotate(360deg)", &t, NULL) && TRTransformIsNone(t));
      BOOL none = YES;
      for (NSString *s in @[ @"", @"translate(4px)", @"rotate(3)", @"rotate(1deg, 2deg)", @"scale()", @"scale(1, 2, 3)", @"scale(2px)", @"rotate(1deg", @"skew(1deg)", @"scale(1, 2) rotate(3deg)", @"scale(nan)", @"scale(inf)" ])
        if (TRTransformFromString(s, NULL, NULL)) { printf("     taken: %s\n", [s UTF8String]); none = NO; }
      Expect("nothing else is one", none);
      double x, y;
      Expect("origins", TRTransformOrigin(@"top right", 40, 20, &x, &y) && x == 40 && y == 0 && TRTransformOrigin(@"25% 5px", 40, 20, &x, &y) && x == 10 && y == 5
             && TRTransformOrigin(@"bottom", 40, 20, &x, &y) && x == 20 && y == 20 && !TRTransformOrigin(@"left right", 1, 1, NULL, NULL) && !TRTransformOrigin(@"3em", 1, 1, NULL, NULL));

#ifdef GNUSTEP
      /* A quarter turn: 80 by 40 is 40 by 80, about (140, 100). */
      Load([NSString stringWithFormat: @"%@%@</box>", BASE, BOX(@"a", @"transform: rotate(90deg)")]);
      Shoot();
      Expect("turned a quarter: up and down, not left and right", At(140, 65) == 'r' && At(140, 135) == 'r' && At(105, 100) == 'w' && At(175, 100) == 'w' && At(117, 100) == 'w' && At(123, 100) == 'r');
      Expect("...its frame is where it was", NSEqualRects([V(@"a") frame], NSMakeRect(100, 80, 80, 40)));
      Load([NSString stringWithFormat: @"%@%@</box>", BASE, BOX(@"a", @"transform: scale(0.5); transform-origin: top left")]);
      Shoot();
      Expect("half as big, from its top left", At(102, 82) == 'r' && At(138, 98) == 'r' && At(142, 90) == 'w' && At(110, 102) == 'w');
      Load([NSString stringWithFormat: @"%@%@</box>", BASE, BOX(@"a", @"transform: rotate(30deg); transform-origin: left")]);
      Shoot();
      Expect("clockwise", At(100 + 60 * 0.866, 100 + 60 * 0.5) == 'r' && At(100 + 60 * 0.866, 100 - 60 * 0.5) == 'w');

      /* Over something, and in a box that isn't its size. */
      Load([NSString stringWithFormat: @"%@<box style=\"position: absolute; left: 0; top: 0; width: 300px; height: 100px; background-color: #0000ff\"/>"
            @"<box style=\"position: absolute; left: 100px; top: 80px; width: 80px; height: 40px\"><box id=\"a\" no-outlet=\"yes\" style=\"width: 80px; height: 40px; background-color: #ff0000; transform: rotate(90deg)\"/></box></box>", BASE]);
      Shoot();
      Expect("what's behind shows where it was", At(105, 90) == 'b' && At(105, 110) == 'w' && At(175, 90) == 'b');
      Expect("...and it reaches out of the box it's in", At(140, 65) == 'r');
      Load([NSString stringWithFormat: @"%@<box style=\"position: absolute; left: 100px; top: 80px; width: 80px; height: 40px; overflow: hidden\"><box id=\"a\" no-outlet=\"yes\" style=\"width: 80px; height: 40px; background-color: #ff0000; transform: rotate(90deg)\"/></box></box>", BASE]);
      Shoot();
      Expect("...unless that clips", At(140, 65) == 'w' && At(140, 100) == 'r');

      /* What changes in it is painted in its place. */
      Load([NSString stringWithFormat: @"%@<box id=\"a\" no-outlet=\"yes\" style=\"position: absolute; left: 100px; top: 80px; width: 80px; height: 40px; background-color: #ff0000; transform: rotate(90deg)\">"
            @"<box id=\"in\" no-outlet=\"yes\" style=\"position: absolute; left: 0; top: 0; width: 20px; height: 40px; background-color: #00ff00\"/></box></box>", BASE]);
      Shoot();
      Expect("one inside turns with it", At(140, 65) == 'g' && At(140, 85) == 'r');
      [V(@"in") setStyleDeclarations: @"background-color: #0000ff"];
      [gRoot layoutTrellis];
      Shoot();
      Expect("...and changes with it, all of it", Marks(NSMakeRect(122, 62, 36, 16), 'b') == 36 * 16 && Marks(NSMakeRect(0, 0, 300, 200), 'g') == 0);
      [V(@"a") setStyleDeclarations: @"left: 180px"];
      [gRoot layoutTrellis];
      Shoot();
      Expect("moved by a layout: nothing's left behind", At(220, 65) == 'b' && Marks(NSMakeRect(0, 0, 199, 200), 'w') == 199 * 200);
      @autoreleasepool
        {
          [V(@"a") setStyleDeclarations: @"transform: none"];
          [gRoot layoutTrellis];
        }
      Shoot();
      Expect("none again: as any box", At(185, 100) == 'b' && At(255, 100) == 'r' && At(220, 65) == 'w' && gTRTransformOverlays == 0);

      /* A neighbour it reaches over is opaque, and draws itself alone. */
      Load([NSString stringWithFormat: @"%@%@<box id=\"n\" no-outlet=\"yes\" style=\"position: absolute; left: 130px; top: 125px; width: 60px; height: 40px; background-color: #0000ff\"/></box>", BASE, BOX(@"a", @"transform: rotate(90deg)")]);
      Shoot();
      Expect("over one that comes after it", At(140, 135) == 'r' && At(180, 135) == 'b');
      Expect("...which is opaque", [V(@"n") isOpaque]);
      [V(@"n") setNeedsDisplay: YES];
      Shoot();
      Expect("...and stays over it when that's drawn again", At(140, 135) == 'r' && At(180, 135) == 'b');

      /* The box around it moves: its picture goes along, all of it, with
         what was to the left of the box and isn't in where it was. */
      Load([NSString stringWithFormat: @"%@<box id=\"wrap\" no-outlet=\"yes\" style=\"position: absolute; left: 20px; top: 60px; width: 100px; height: 80px\"><box style=\"position: absolute; left: 10px; top: 20px; width: 80px; height: 40px; background-color: #ff0000; transform: scale(1.5)\"/></box></box>", BASE]);
      Shoot();
      Expect("reaching out on both sides", At(12, 100) == 'r' && At(128, 100) == 'r' && At(8, 100) == 'w');
      [V(@"wrap") setStyleDeclarations: @"left: 160px"];
      [gRoot layoutTrellis];
      Shoot();
      Expect("the box around it moved: nothing's left behind", At(152, 100) == 'r' && Marks(NSMakeRect(0, 0, 148, 200), 'w') == 148 * 200);

      /* One in another. */
      Load([NSString stringWithFormat: @"%@<box style=\"position: absolute; left: 100px; top: 60px; width: 80px; height: 80px; transform: rotate(90deg)\">"
            @"<box id=\"a\" no-outlet=\"yes\" style=\"position: absolute; left: 0; top: 30px; width: 40px; height: 20px; background-color: #ff0000; transform: rotate(90deg)\"/></box></box>", BASE]);
      Shoot();
      /* The inner: its middle (120, 100) goes to (140, 80); turned twice, it lies flat again. */
      Expect("one in another: both turns", At(125, 80) == 'r' && At(155, 80) == 'r' && At(140, 95) == 'w' && At(120, 100) == 'w');

      /* The mouse: where the view is. */
      Load([NSString stringWithFormat: @"%@<row id=\"a\" no-outlet=\"yes\" style=\"position: absolute; left: 100px; top: 80px; width: 80px; height: 40px; transform: rotate(90deg)\"><button id=\"b\" no-outlet=\"yes\" title=\"Go\" action=\"go:\"/></row></box>", BASE]);
      Shoot();
      NSView *b = V(@"b");
      NSPoint mid = [b convertPoint: NSMakePoint(NSMidX([b bounds]), NSMidY([b bounds])) toView: nil];
      Expect("a click finds the button where it is", [[gWin contentView] hitTest: [[[gWin contentView] superview] convertPoint: mid fromView: nil]] == b);
      [(NSButton *)b performClick: nil];
      Expect("...and works", gClicks == 1);

      /* A field being edited: its caret, its text and its selection. */
      Load([NSString stringWithFormat: @"%@<row id=\"a\" no-outlet=\"yes\" style=\"position: absolute; left: 60px; top: 80px; width: 180px; height: 30px; transform: rotate(90deg)\"><field id=\"f\" no-outlet=\"yes\" value=\"MMMMMMMM\" style=\"flex: 1; background-color: #ffffff; color: #000000\"/></row></box>", BASE]);
      [gWin makeKeyWindow];
      NSTextField *f = (NSTextField *)V(@"f");
      [gWin makeFirstResponder: f];
      NSText *ed = [f currentEditor];
      [ed setSelectedRange: NSMakeRange(8, 0)];
      Shoot();
      int before = Marks(NSMakeRect(60, 80, 70, 30), 'k') + Marks(NSMakeRect(170, 80, 70, 30), 'k');
      int text = Marks(NSMakeRect(135, 10, 30, 180), 'k');
      Expect("edited: its text is turned, none where the field is", ed != nil && text > 20 && before == 0);
      double until = [NSDate timeIntervalSinceReferenceDate] + 1.6;
      BOOL stray = NO;
      while ([NSDate timeIntervalSinceReferenceDate] < until)
        {
          Shoot();
          if (Marks(NSMakeRect(60, 82, 70, 26), 'k') + Marks(NSMakeRect(170, 82, 70, 26), 'k')) stray = YES;
        }
      Expect("...the caret blinks in the picture, not beside it", !stray);
      [ed setSelectedRange: NSMakeRange(0, 8)];
      Shoot();
      NSBitmapImageRep *selected = gShot;
      [ed setSelectedRange: NSMakeRange(0, 0)];
      Shoot();
      int differ = 0, beside = 0;
      double k = [gShot pixelsWide] / 300.0;
      for (int py = 0; py < 200; py++) for (int px = 0; px < 300; px++)
        if (![[selected colorAtX: (NSInteger)(px * k) y: (NSInteger)(py * k)] isEqual: [gShot colorAtX: (NSInteger)(px * k) y: (NSInteger)(py * k)]])
          { if (px >= 134 && px <= 166) differ++; else beside++; }
      Expect("...so does the selection", differ > 200 && beside == 0);
      Expect("...and it's still being edited", [f currentEditor] == ed);
      [gWin makeFirstResponder: nil];

      /* In a scroll: with it, and clipped by it. */
      Load([NSString stringWithFormat: @"%@<scroll style=\"width: 300px; height: 100px\"><box id=\"doc\" no-outlet=\"yes\" style=\"width: 280px; height: 400px; background-color: #ffffff\">"
            @"<box id=\"a\" no-outlet=\"yes\" style=\"position: absolute; left: 100px; top: 60px; width: 80px; height: 40px; background-color: #ff0000; transform: rotate(90deg)\"/></box></scroll></box>", BASE]);
      Shoot();
      NSPoint c = [gRoot convertPoint: NSMakePoint(40, 20) fromView: V(@"a")];
      Expect("in a scroll: turned, and cut off at its edge", At(c.x, 45) == 'r' && At(c.x, 97) == 'r' && At(c.x, 103) == 'w');
      NSScrollView *sv = [V(@"a") enclosingScrollView];
      [[sv contentView] scrollToPoint: NSMakePoint(0, 30)];
      [sv reflectScrolledClipView: [sv contentView]];
      Shoot();
      Expect("...and scrolls with it", At(c.x, 12) == 'r' && At(c.x, 87) == 'r' && At(c.x, 93) == 'w' && At(c.x - 35, 50) == 'w');
#else
      Load([NSString stringWithFormat: @"%@%@</box>", BASE, BOX(@"a", @"transform: rotate(90deg)")]);
      CALayer *l = [V(@"a") layer];
      CGRect on = [l convertRect: l.bounds toLayer: [gRoot layer]];
      Expect("the layer is turned about its middle", fabs(CGRectGetWidth(on) - 40) < 0.1 && fabs(CGRectGetHeight(on) - 80) < 0.1
             && fabs(CGRectGetMidX(on) - 140) < 0.1 && fabs(CGRectGetMidY(on) - 100) < 0.1);
      Expect("...its frame is where it was", NSEqualRects([V(@"a") frame], NSMakeRect(100, 80, 80, 40)));
      [V(@"a") setStyleDeclarations: @"transform: none"];
      [gRoot layoutTrellis];
      Expect("none again", CGAffineTransformIsIdentity([V(@"a") layer].affineTransform));
#endif

      /* On its way. */
      [TRBoxView setReducesMotionOverride: @NO];
      [TRBoxView setAnimationTimeOverride: @100];
      NSString *moves = @"<box style=\"width: 300px; height: 200px; background-color: #ffffff\"><style>.b { position: absolute; left: 100px; top: 80px; width: 80px; height: 40px; background-color: #ff0000; transition: transform 1s linear; } .b.on { transform: rotate(90deg) scale(0.5); }"
        @"@keyframes spin { to { transform: rotate(360deg); } } .s { position: absolute; left: 0; top: 0; width: 40px; height: 20px; background-color: #0000ff; animation: spin 4s linear infinite; }</style>"
        @"<box id=\"a\" no-outlet=\"yes\" class=\"b\"/><box id=\"s\" no-outlet=\"yes\" class=\"s\"/></box>";
      if (Load(moves))
        {
          [gRoot setTrellisClass: @"on" enabled: YES forSubview: V(@"a")];
          [gRoot layoutTrellis];
          Clock(100.5);
          NSString *half = [V(@"a") tr_paint][@"transform"];
          TRTransform h = { 0, 0, 0 };
          TRTransformFromString(half, &h, NULL);
          Expect("half way: 45 degrees, three quarters as big", fabs(h.degrees - 45) < 0.01 && fabs(h.scaleX - 0.75) < 0.001);
          TRTransformFromString([V(@"s") tr_paint][@"transform"], &h, NULL);
          Expect("an animation turns too", fabs(h.degrees - 45) < 0.01);
#ifdef GNUSTEP
          Clock(101);
          Shoot();
          Expect("...and it's there, turned a quarter", At(20, -7 + 0 + 10) == 'b' && At(3, 10) == 'w' && At(20, 27) == 'b');
          Expect("over: the last of it", At(140, 82) == 'r' && At(140, 77) == 'w' && At(105, 100) == 'w');
#endif
        }
      [TRBoxView setReducesMotionOverride: @YES];
      if (Load(moves))
        Expect("reduced motion: no turning", [V(@"s") tr_paint][@"transform"] == nil);
      [TRBoxView setReducesMotionOverride: nil];
      [TRBoxView setAnimationTimeOverride: nil];
      @autoreleasepool { [gWin setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 1, 1)]]; gRoot = nil; }
      Expect("all gone", gTRTransformOverlays == 0);
      [gWin close];
    }
  printf("%s\n", gFail ? "TRANSFORM FAIL" : "TRANSFORM OK");
  return gFail ? 1 : 0;
}
