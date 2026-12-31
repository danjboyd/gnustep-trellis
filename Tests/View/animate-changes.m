/* -[TRBoxView animate:changes:completion:] (0.16, headless):
   - what the block changes moves: paint, places, bindings;
   - what was changed before it doesn't, and nothing after it;
   - a view's own transition goes before it, and none keeps out;
   - completion: later, once, YES when there, NO when cut short;
   - reduced motion, nothing to move, a call in a call, a bad time.
   Prints ANIMATECHANGES OK. */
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
@property (nonatomic) BOOL open, late;
@end
@implementation Model
@end

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static void At(TRBoxView *b, double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [b stepLayoutAnimation]; }
static void Turn(void) { [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]]; }
static double Alpha(NSView *v) { NSString *o = [(TRBoxView *)v tr_paint][@"opacity"]; return o ? [o doubleValue] : 1; }
static BOOL Near(double a, double b) { return fabs(a - b) < 0.02; }
static void Put(NSView *v, NSString *c, BOOL on) { [(TRBoxView *)[v superview] setTrellisClass: c enabled: on forSubview: v]; }

/* Whether the class counts on a plain document, without any transition in
   its styles: the API has to work where nothing else moves. */
static NSString *const kPlain = @"<column id=\"root\"><box id=\"a\" class=\"b\"/><box id=\"next\" class=\"b\"/><if test=\"open\"><box id=\"extra\" class=\"b\"/></if>"
  @"<box id=\"below\" class=\"b\" bind-class=\"late: late\"/></column>"
  @"<style>.b { height: 20px; flex-shrink: 0; opacity: 1; } .dim { opacity: 0; } .tall { height: 60px; } .late { opacity: 0; } .other { min-width: 1px; }%@</style>";

static NSWindow *w;

static TRBoxView *Make(NSString *more, Model *m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: kPlain, more] name: @"a" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [TRBoxView setAnimationTimeOverride: @100];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  Turn();
  return b;
}

static double Y(NSView *v) { return NSMinY([v frame]); }

/* A <scroll>'s content lays itself out: it's part of the window's change
   all the same, asked for from either side of it. */
static void Scrolled(BOOL inside)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column id=\"root\"><box id=\"out\" class=\"b\"/><scroll id=\"s\" class=\"s\"><column id=\"in\"><box id=\"a\" class=\"b\"/>"
    @"<box id=\"next\" class=\"b\"/></column></scroll></column><style>.b { height: 20px; flex-shrink: 0; opacity: 1; } .s { height: 200px; } .dim { opacity: 0; } .tall { height: 60px; }</style>" name: @"s" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  [TRBoxView setAnimationTimeOverride: @100];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  Turn();
  NSView *a = V(b, @"a"), *next = V(b, @"next"), *out = V(b, @"out");
  double y = Y(next);
  __block int calls = 0, yes = 0;
  TRBoxView *from = inside ? (TRBoxView *)[a superview] : b;
  [from animate: @"1s linear" changes: ^{ Put(a, @"dim", YES); Put(a, @"tall", YES); Put(out, @"dim", YES); } completion: ^(BOOL f) { calls++; yes += f && Alpha(a) == 0 && Alpha(out) == 0 && Y(next) == y + 40; }];
  [TRBoxView setAnimationTimeOverride: @100.5];
  [b stepLayoutAnimation];
  [(TRBoxView *)[a superview] stepLayoutAnimation];
  if (!Near(Alpha(a), 0.5) || !Near(Y(next), y + 20)) printf("     alpha %.2f, y %.1f from %.1f, outside %.2f\n", Alpha(a), Y(next), y, Alpha(out));
  Expect(inside ? "called on a box in a <scroll>: in it" : "a change in a <scroll>", Near(Alpha(a), 0.5) && Near(Y(next), y + 20));
  Expect(inside ? "...and outside it" : "...with one outside it", Near(Alpha(out), 0.5));
  Turn();
  Expect("...one completion, waiting for both", calls == 0);
  [TRBoxView setAnimationTimeOverride: @101];
  [b stepLayoutAnimation];
  /* The other root goes by its own timer. */
  for (int i = 0; i < 100 && calls == 0; i++) Turn();
  Turn();
  Expect("...then YES, once, with all of it there", calls == 1 && yes == 1);
  [from animate: @"1s linear" changes: ^{ Put(a, @"dim", NO); Put(out, @"dim", NO); } completion: ^(BOOL f) { calls++; yes += f; }];
  [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
  Turn();
  Expect("taken out of its window: NO, once", calls == 2 && yes == 1);
  [w close];
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    Model *m = [Model new];
    TRBoxView *b = Make(@"", m);
    NSView *a = V(b, @"a"), *next = V(b, @"next"), *below = V(b, @"below");
    __block int calls = 0, yes = 0;
    void (^count)(BOOL) = ^(BOOL f) { calls++; yes += f; };
    double y = Y(next), yb = Y(below);

    [b animate: @"1s linear" changes: ^{ Put(a, @"dim", YES); Put(a, @"tall", YES); } completion: count];
    At(b, 100.5);
    Expect("paint and places move, with no transition in the styles", Near(Alpha(a), 0.5) && Near(Y(next), y + 20) && Near(NSHeight([a frame]), 40));
    Turn();
    Expect("completion waits", calls == 0);
    At(b, 101);
    Expect("...and isn't called from the frame", calls == 0 && Alpha(a) == 0 && Y(next) == y + 40);
    Turn();
    Expect("YES, once, when all is there", calls == 1 && yes == 1);

    Put(a, @"dim", NO);
    Put(a, @"tall", NO);
    [b layoutTrellisIfNeeded];
    Expect("a change without it jumps", Alpha(a) == 1 && Y(next) == y);

    m.late = YES;
    Put(a, @"tall", YES);
    [b animate: @"1s linear" changes: ^{ m.open = YES; } completion: count];
    Expect("what came before is there at once", Alpha(below) == 0 && Y(next) == y + 40);
    Expect("...a binding in the block moves what's below", V(b, @"extra") != nil && Near(Y(below), yb + 40));
    At(b, 101.5);
    Expect("...on its way", Near(Y(below), yb + 50));
    m.late = NO;
    Put(next, @"dim", YES);
    Turn();
    [b layoutTrellisIfNeeded];
    Expect("a change after it jumps", Alpha(below) == 1 && Alpha(next) == 0);
    Turn();
    Expect("...and lets it go on, if it moves nothing", calls == 1 && Near(Y(below), yb + 50));
    Put(a, @"tall", NO);
    [b layoutTrellisIfNeeded];
    Turn();
    Expect("...or cuts it short: NO", calls == 2 && yes == 1 && Y(below) == yb + 20);

    [b animate: @"1s linear" changes: ^{ Put(next, @"dim", NO); } completion: count];
    At(b, 102);
    [b animate: @"1s linear" changes: ^{ Put(next, @"dim", YES); } completion: count];
    Turn();
    Expect("another one takes over: NO for the first, from where it was", calls == 3 && yes == 1 && Near(Alpha(next), 0.5));
    At(b, 102.25);
    Put(next, @"other", YES);   /* restyled, to the same opacity */
    [b setNeedsTrellisLayout];
    [b layoutTrellisIfNeeded];
    Turn();
    Expect("a restyle that doesn't change them doesn't stop colours", calls == 3 && Near(Alpha(next), 0.25));
    At(b, 104);
    Turn();
    Expect("...it arrives", calls == 4 && yes == 2 && Alpha(next) == 0);

    [b animate: @"1s" changes: ^{ } completion: count];
    Expect("nothing to move: not inside the call", calls == 4);
    Turn();
    Expect("...but YES in the next turn", calls == 5 && yes == 3);

    m.open = NO;
    Turn();
    [b layoutTrellisIfNeeded];
    Put(a, @"dim", NO);
    [b animate: @"1s linear" changes: ^{ m.open = YES; } completion: nil];
    [below removeFromSuperview];
    [b layoutTrellisIfNeeded];
    Expect("what glided has gone: nothing left on its way", ![b isAnimatingLayout] && ![b tr_animationTimerArmed]);
    m.open = NO;
    Turn();
    [b layoutTrellisIfNeeded];

    __block int inner = 0;
    [b animate: @"1s linear" changes: ^{
      Put(next, @"dim", NO);
      [b animate: @"9s linear" changes: ^{ Put(a, @"dim", YES); } completion: ^(BOOL f) { inner += f; }];
    } completion: count];
    At(b, 104.5);
    Expect("a call in a call goes with the outer one", Near(Alpha(next), 0.5) && Near(Alpha(a), 0.5));
    At(b, 105);
    Turn();
    Expect("...and both hear of it", calls == 6 && yes == 4 && inner == 1);

    [b animate: @"1s linear" changes: ^{ Put(a, @"dim", NO); } completion: count];
    [w orderOut: nil];
    At(b, 105.2);
    Turn();
    Expect("nobody sees it: NO", calls == 7 && yes == 4);
    [w orderFront: nil];
    Turn();

    for (NSString *bad in @[ @"soon", @"", @"opacity 1s", @"1s, 2s", @"none" ])
      {
        BOOL raised = NO, ran = NO;
        __block BOOL *r = &ran;
        @try { [b animate: bad changes: ^{ *r = YES; } completion: count]; }
        @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
        Expect([[@"raises, and changes nothing: " stringByAppendingString: bad] UTF8String], raised && !ran);
      }

    @try { [b animate: @"1s" changes: ^{ [NSException raise: @"Mine" format: @"x"]; } completion: count]; } @catch (NSException *e) { }
    int before = calls;
    [b animate: @"1s linear" changes: ^{ Put(a, @"dim", YES); } completion: count];
    [TRBoxView setAnimationTimeOverride: @110];
    [b stepLayoutAnimation];
    Turn();
    Expect("an exception in a block doesn't stop the next call", calls > before && Alpha(a) == 0);

    [TRBoxView setReducesMotionOverride: @YES];
    int c0 = calls, y0 = yes;
    [b animate: @"1s linear" changes: ^{ Put(a, @"dim", NO); Put(a, @"tall", NO); } completion: count];
    Expect("reduced motion: there at once", Alpha(a) == 1 && Y(next) == y && ![b tr_animationTimerArmed] && calls == c0);
    Turn();
    Expect("...and YES", calls == c0 + 1 && yes == y0 + 1);
    [TRBoxView setReducesMotionOverride: @NO];
    [w close];

    /* The style has the last word. */
    b = Make(@"#a { transition: opacity 2s linear; } #next { transition: none; }", [Model new]);
    a = V(b, @"a"); next = V(b, @"next"); below = V(b, @"below");
    y = Y(next); yb = Y(below);
    [b animate: @"1s linear" changes: ^{ Put(a, @"dim", YES); Put(a, @"tall", YES); Put(next, @"dim", YES); } completion: count];
    At(b, 100.5);
    Expect("a view's own transition for its opacity, the call's for the rest", Near(Alpha(a), 0.75) && Near(NSHeight([a frame]), 40));
    Expect("transition: none: colours and place at once", Alpha(next) == 0 && Y(next) == y + 40);
    Expect("...while what's below it moves", Near(Y(below), yb + 20));
    [w close];
    Scrolled(NO);
    Scrolled(YES);
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "ANIMATECHANGES FAIL" : "ANIMATECHANGES OK");
  return gFail != 0;
}
