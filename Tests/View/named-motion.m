/* view-transition-name (0.16, headless), by the pixels:
   - auto: a view that leaves fades out, one that comes fades in;
   - a name another view takes: that one grows out of the first's place;
   - the same view, one with no name, one name on two views, reduced
     motion: no pictures;
   - the real views keep the keyboard and the mouse.
   Prints NAMEDMOTION OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRBoxView+Internal.h"
#import "TRLoader.h"
#import "TRNode.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic) BOOL a, b, c, d, e;
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static void At(TRBoxView *b, double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [b stepLayoutAnimation]; }
static void Turn(void) { [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]]; }
static BOOL Near(double a, double b) { return fabs(a - b) < 0.04; }

static NSWindow *w;
static TRBoxView *Make(NSString *body, NSString *css, Model *m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column id=\"root\" class=\"root\">%@</column><style>.root { background: #000000; align-items: flex-start; } .x { width: 40px; height: 40px; flex-shrink: 0; background: #ff0000; } %@</style>", body, css] name: @"n" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [TRBoxView setAnimationTimeOverride: @100];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  Turn();
  return b;
}

static NSUInteger Pictures(TRBoxView *b)
{
  NSUInteger n = 0;
  for (NSView *v in [b subviews]) if ([NSStringFromClass([v class]) isEqualToString: @"TRNamedOverlay"]) n++;
  return n;
}

/* Red, green and blue on screen at a point from the top left. */
static void Pixel(TRBoxView *b, double x, double y, double c[3])
{
  [b displayRect: [b bounds]];
  NSBitmapImageRep *rep = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
  [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
  double k = [rep pixelsWide] / NSWidth([b bounds]);
  NSColor *p = [[rep colorAtX: (NSInteger)(x * k) y: (NSInteger)(y * k)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  c[0] = [p redComponent]; c[1] = [p greenComponent]; c[2] = [p blueComponent];
}
static BOOL Is(TRBoxView *b, double x, double y, double r, double g, double u)
{
  double c[3];
  Pixel(b, x, y, c);
  BOOL ok = Near(c[0], r) && Near(c[1], g) && Near(c[2], u);
  if (!ok) printf("     at %.0f,%.0f: %.2f %.2f %.2f, not %.2f %.2f %.2f\n", x, y, c[0], c[1], c[2], r, g, u);
  return ok;
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    __block int calls = 0, yes = 0;
    void (^count)(BOOL) = ^(BOOL f) { calls++; yes += f; };

    /* auto */
    Model *m = [Model new];
    m.a = YES;
    TRBoxView *b = Make(@"<if test=\"a\"><box class=\"x auto\"/></if><if test=\"b\"><box class=\"x\"/></if><if test=\"c\"><box id=\"new\" class=\"x auto green\"/></if>",
                        @".auto { view-transition-name: auto; } .green { background: #00ff00; }", m);
    Expect("on screen", Is(b, 20, 20, 1, 0, 0));
    [b animate: @"1s linear" changes: ^{ m.a = NO; } completion: count];
    Expect("one that leaves is still there at first", Pictures(b) == 1 && Is(b, 20, 20, 1, 0, 0));
    At(b, 100.5);
    Expect("...half gone at half time", Is(b, 20, 20, 0.5, 0, 0));
    Turn();
    Expect("...completion waits", calls == 0);
    At(b, 101);
    Turn();
    Expect("...and gone, with its picture: YES", Pictures(b) == 0 && Is(b, 20, 20, 0, 0, 0) && calls == 1 && yes == 1);
    [b animate: @"1s linear" changes: ^{ m.c = YES; } completion: count];
    Expect("one that comes isn't there at first", Is(b, 20, 20, 0, 0, 0));
    At(b, 101.25);
    Expect("...a quarter there", Is(b, 20, 20, 0, 0.25, 0));
    NSPoint p = [b convertPoint: NSMakePoint(20, 20) toView: [b superview]];
    Expect("...but the mouse finds it", [b hitTest: p] == V(b, @"new"));
    At(b, 102);
    Turn();
    Expect("...then all there", Pictures(b) == 0 && Is(b, 20, 20, 0, 1, 0) && calls == 2 && yes == 2);
    [b animate: @"1s linear" changes: ^{ m.b = YES; } completion: count];
    Expect("without a name: no pictures; the other glides off it", Pictures(b) == 0 && Is(b, 20, 20, 0, 1, 0));
    [b animate: @"1s linear" changes: ^{ m.b = NO; m.c = NO; } completion: nil];
    [b animate: @"1s linear" changes: ^{ m.b = YES; } completion: nil];
    Expect("another call takes the pictures away", Pictures(b) == 0);
    [b animate: @"1s linear" changes: ^{ m.c = YES; } completion: count];
    Turn();
    calls = yes = 0;
    [w setContentSize: NSMakeSize(280, 200)];
    At(b, 102.1);
    Turn();
    if (calls != 1 || [b tr_animationTimerArmed]) printf("     calls %d, timer %d, pictures %d\n", calls, [b tr_animationTimerArmed], (int)Pictures(b));
    Expect("a resize ends it", Pictures(b) == 0 && ![b tr_animationTimerArmed] && calls == 1);
    m.c = NO;
    Turn();
    [b layoutTrellisIfNeeded];
    [TRBoxView setReducesMotionOverride: @YES];
    [b animate: @"1s linear" changes: ^{ m.c = YES; } completion: count];
    Expect("reduced motion: no pictures", Pictures(b) == 0 && Is(b, 20, 60, 0, 1, 0));
    [TRBoxView setReducesMotionOverride: @NO];
    [w close];

    /* One name, two views: a small red one, and a large blue one with a field. */
    m = [Model new];
    m.a = YES;
    b = Make(@"<if test=\"a\"><box class=\"x card\"/></if><if test=\"b\"><box id=\"big\" class=\"big card\"><field id=\"f\" class=\"f\"/></box></if>",
             @".card { view-transition-name: card; } .big { width: 200px; height: 160px; background: #0000ff; align-items: flex-start; justify-content: flex-end; } .f { width: 60px; }", m);
    __block BOOL focused = NO;
    [b animate: @"1s linear" changes: ^{ m.a = NO; m.b = YES; [TRLoader applyPendingBindings]; [b layoutTrellis]; focused = [w makeFirstResponder: V(b, @"f")]; } completion: count];
    Expect("a name another view takes: it starts as the first, where that was", Pictures(b) == 1 && Is(b, 20, 20, 1, 0, 0) && Is(b, 60, 60, 0, 0, 0));
    At(b, 100.5);
    Expect("...grows, one picture into the other", Is(b, 60, 60, 0.5, 0, 0.5) && Is(b, 150, 60, 0, 0, 0));
    NSResponder *fr = [w firstResponder];
    if ([fr isKindOfClass: [NSText class]]) fr = (NSResponder *)[(NSText *)fr delegate];
    Expect("...and keeps the keyboard", focused && fr == V(b, @"f") && ![V(b, @"big") isHidden]);
    At(b, 101);
    Expect("...to its own place", Pictures(b) == 0 && Is(b, 150, 60, 0, 0, 1));
    [w close];

    /* The same view; a row of an <each>; one name twice. */
    m = [Model new];
    m.rows = @[ @{ @"k": @1 }, @{ @"k": @2 }, @{ @"k": @3 } ];
    b = Make(@"<each items=\"rows\" key=\"k\"><box class=\"x row\"/></each><box id=\"same\" class=\"x same\"/><if test=\"d\"><box class=\"x twice\"/><box class=\"x twice\"/></if>"
             @"<if test=\"e\"><box class=\"x start\"/></if>",
             @".x { height: 30px; } .row { view-transition-name: auto; } .same { view-transition-name: same; background: #00ff00; } .twice { view-transition-name: twice; } "
             @".start { view-transition-name: auto; } @starting-style { .start { opacity: 0.5; } }", m);
    [b animate: @"1s linear" changes: ^{ m.rows = @[ m.rows[0], m.rows[2] ]; } completion: nil];
    At(b, 100.5);
    Expect("a row leaves by auto, and what's below glides, without a picture", Pictures(b) == 1 && Is(b, 20, 35, 0.5, 0, 0) && Near(NSMinY([V(b, @"same") frame]) / 75, 1));
    At(b, 101);
    [b animate: @"1s linear" changes: ^{ m.d = YES; } completion: nil];
    Expect("one name on two views: neither", Pictures(b) == 0);
    [b animate: @"1s linear" changes: ^{ m.d = NO; m.e = YES; } completion: nil];
    Expect("a @starting-style goes before", Pictures(b) == 0 && [b tr_paintMotionCount] == 1);
    [w close];

    /* One in another goes with it, once: coming, then leaving. */
    m = [Model new];
    b = Make(@"<if test=\"a\"><box class=\"x named\"><box class=\"in named\"/></box></if>",
             @".named { view-transition-name: auto; } .in { width: 40px; height: 40px; background: #00ff00; }", m);
    [b animate: @"1s linear" changes: ^{ m.a = YES; } completion: nil];
    At(b, 100.5);
    Expect("one named view in another fades in once", Is(b, 20, 20, 0, 0.5, 0));
    At(b, 101);
    [b animate: @"1s linear" changes: ^{ m.a = NO; } completion: nil];
    At(b, 101.5);
    Expect("...and out once", Is(b, 20, 20, 0, 0.5, 0));
    [w close];
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "NAMEDMOTION FAIL" : "NAMEDMOTION OK");
  return gFail != 0;
}
