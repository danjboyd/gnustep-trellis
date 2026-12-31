/* @keyframes and animation (0.16, headless):
   - frames, their curves, delay, count, direction, fill and pause;
   - what they leave out is the style's; a transition goes before them;
   - the frames are the document's: two windows with the same name;
   - no timer once the last is over, nor for one nobody sees (a hidden
     view, a window that's off screen), and it goes on when seen again;
   - reduced motion: a finite one is over at once, an infinite one still.
   Prints KEYFRAMES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRBoxView+Internal.h"
#import "TRLoader.h"
#import "TRMarkup+Internal.h"
#import "TRNode.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static void At(TRBoxView *b, double t) { [TRBoxView setAnimationTimeOverride: @(t)]; [b stepLayoutAnimation]; }
static void Settle(TRBoxView *b) { [b setNeedsTrellisLayout]; [b layoutTrellisAnimated]; }
static void Turn(void) { [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]]; }
/* Turns until the timer is on: when the window system says a window is
   back is its own business. */
static BOOL Armed(TRBoxView *b)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (![b tr_animationTimerArmed] && [until timeIntervalSinceNow] > 0) Turn();
  return [b tr_animationTimerArmed];
}
static void Flip(TRBoxView *b, NSView *v, NSString *c, BOOL on)
{
  [(TRBoxView *)[v superview] setTrellisClass: c enabled: on forSubview: v];
  Settle(b);
}

static TRBoxView *Load(NSString *src, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"k" error: err];
  return d ? [TRLoader loadDocument: d owner: nil error: err] : nil;
}

static NSWindow *Show(TRBoxView *b)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  return w;
}

static double Alpha(NSView *v) { NSString *o = [(TRBoxView *)v tr_paint][@"opacity"]; return o ? [o doubleValue] : 1; }
static NSColor *Rgb(NSColor *c) { return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; }
static double Red(NSView *v) { NSDictionary *d = [(TRBoxView *)v tr_paint]; return [Rgb(TRColorFromCSS(d[@"background-color"] ?: d[@"background"])) redComponent]; }
static BOOL Near(double a, double b) { return fabs(a - b) < 0.01; }

static void Frames(void)
{
  NSError *err = nil;
  TRBoxView *b = Load(@"<column id=\"root\"><box id=\"a\" class=\"b a\"/><box id=\"part\" class=\"b part\"/><box id=\"alt\" class=\"b alt\"/>"
    @"<box id=\"fill\" class=\"b fill\"/><box id=\"wait\" class=\"b wait\"/><box id=\"two\" class=\"b two\"/><label id=\"l\" class=\"l\">x</label><box id=\"none\" class=\"b none\"/></column><style>"
    @".b { height: 9px; background: #000000; } .a { animation: go 2s linear; } .a.still { animation-play-state: paused; }"
    @"@keyframes go { 100% { background: #000000; } 25% { background-color: #ff0000; } 0% { background: var(--from); } }"   /* any order */
    @"#root { --from: #330000; }"
    @"@keyframes dim { from { opacity: 0; } 50% { opacity: 1; animation-timing-function: ease-in; } }"
    @".part { opacity: 0.5; animation: dim 1s linear; } .alt { animation: fade 1s linear 0.25s 2.5 alternate; } .fill { animation: fade 1s linear forwards; }"
    @"@keyframes fade { from { opacity: 0 } to { opacity: 0.8 } } .wait { animation: fade 1s linear 1s backwards; }"
    @".two { transition: opacity 1s linear; animation: fade 4s linear, go 4s linear; } .two.on { opacity: 0.2; }"
    @".l { color: #000000; animation: ink 1s linear infinite; } @keyframes ink { to { color: #ff0000; } } .none { animation: fade 1s linear infinite; } .none.off { animation: none; }</style>", &err);
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  [TRBoxView setAnimationTimeOverride: @100];
  NSWindow *w = Show(b);
  NSView *a = V(b, @"a"), *two = V(b, @"two"), *none = V(b, @"none");
  Expect("it runs from when the window shows it", [b tr_animationTimerArmed] && Near(Red(a), 0.2) && Alpha(V(b, @"fill")) == 0);
  Expect("backwards: the first frame while it waits; none: the style's", Alpha(V(b, @"wait")) == 0 && Alpha(V(b, @"alt")) == 1);
  At(b, 100.25);
  Expect("between two frames", Near(Red(a), 0.6));
  At(b, 100.5);
  Expect("at one", Near(Red(a), 1) && Alpha(V(b, @"part")) == 1);
  Expect("a label's colour", Near([Rgb([(NSTextField *)V(b, @"l") textColor]) redComponent], 0.5));
  At(b, 100.75);
  Expect("a frame's own curve, and the style's value where none is said", Near(Alpha(V(b, @"part")), 1 - 0.5 * 0.3154));
  Expect("after its delay", Near(Alpha(V(b, @"alt")), 0.4));
  Flip(b, a, @"still", YES);
  At(b, 101.5);
  Expect("paused", Near(Red(a), 0.8333));
  Flip(b, a, @"still", NO);
  At(b, 101.75);
  Expect("...and on from there", Near(Red(a), 0.6667));
  Expect("alternate: back again", Near(Alpha(V(b, @"alt")), 0.4));
  At(b, 102);
  Expect("forwards: it stays at its last frame", Alpha(V(b, @"fill")) == 0.8);
  Expect("two at once", Near(Alpha(two), 0.4) && Near(Red(two), 1 - 1.0 / 3));
  Flip(b, two, @"on", YES);
  At(b, 102.5);
  Expect("a transition goes before an animation", Near(Alpha(two), 0.6));
  At(b, 103.2);
  Expect("half a time at the end, then the style's", Alpha(V(b, @"alt")) == 1);
  Flip(b, none, @"off", YES);
  Expect("animation: none ends it", Alpha(none) == 1);
  [b setStyleDeclarations: @"animation: none" forSubview: V(b, @"l")];
  Settle(b);
  At(b, 110);
  Expect("the last over: no timer, the held frame stays", ![b tr_animationTimerArmed] && Alpha(V(b, @"fill")) == 0.8 && Alpha(a) == 1 && Near(Red(a), 0));
  [w close];
}

static void Unseen(void)
{
  NSError *err = nil;
  TRBoxView *b = Load(@"<column id=\"root\"><column id=\"tab\"><box id=\"run\" class=\"run\"/></column></column><style>"
    @".run { height: 9px; animation: pulse 1s linear infinite alternate; } @keyframes pulse { to { opacity: 0; } }</style>", &err);
  [TRBoxView setAnimationTimeOverride: @100];
  [b layoutTrellis];
  Expect("no window, no timer", ![b tr_animationTimerArmed]);
  NSWindow *w = Show(b);
  At(b, 100.5);
  Expect("an infinite one runs", [b tr_animationTimerArmed] && Near(Alpha(V(b, @"run")), 0.5));
  [b setHidden: YES forSubview: V(b, @"tab")];
  Settle(b);
  At(b, 101);
  Expect("in a hidden tab: nothing at all", ![b tr_animationTimerArmed] && [b tr_paintMotionCount] == 0);
  [b setHidden: NO forSubview: V(b, @"tab")];
  Settle(b);
  At(b, 101.25);
  Expect("...shown again, it starts again", [b tr_animationTimerArmed] && Near(Alpha(V(b, @"run")), 0.75));
  [w orderOut: nil];
  At(b, 102);
  Expect("a window that's off screen: no timer", ![b tr_animationTimerArmed]);
  Turn();
  [w orderFront: nil];
  Turn();
  Expect("...back by itself", Armed(b));
  [w orderOut: nil];
  At(b, 102.5);
  Turn();
  [w display];
  Turn();
  Settle(b);
  Expect("...nor after a draw and a layout there", ![b tr_animationTimerArmed]);
  [w orderFront: nil];
  Turn();   /* nothing asks for a redraw but the window */
  Expect("...and on when it's back", Armed(b));
  [w close];
}

/* An animation without end of 1s or more: 30 frames a second, on the one
   timer. */
static void Pace(void)
{
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><box id=\"slow\" class=\"slow\"/><box id=\"quick\" class=\"none\"/><box id=\"once\" class=\"once\"/></column><style>box { height: 9px; } @keyframes b { to { opacity: 0; } } "
    @".slow { animation: b 2s linear infinite; } .quick { animation: b 0.5s linear infinite; } .once { opacity: 1; } .once.go { opacity: 0; transition: opacity 1s linear; }</style>", &err);
  [TRBoxView setAnimationTimeOverride: @100];
  NSWindow *w = Show(b);
  NSView *slow = V(b, @"slow"), *quick = V(b, @"quick");
  Expect("without end, 2s: 30 a second", Near([b tr_animationInterval] * 30, 1));
  Flip(b, V(b, @"once"), @"go", YES);
  Expect("a transition beside it: 60", Near([b tr_animationInterval] * 60, 1));
  At(b, 100 + 1.0 / 60);
  Expect("...where it waits for every other frame", Alpha(slow) == 1 && Alpha(V(b, @"once")) < 1);
  At(b, 100 + 2.0 / 60);
  Expect("...and is painted then", fabs(Alpha(slow) - (1 - 1.0 / 60)) < 0.001);
  At(b, 101.5);
  Expect("the transition over: 30 again", Near([b tr_animationInterval] * 30, 1));
  Flip(b, quick, @"quick", YES);
  Expect("under 1s: 60", Near([b tr_animationInterval] * 60, 1));
  [w close];
}

/* What's drawn, by view: the frames of an animation touch their own view. */
static NSMutableArray *gDrawn;
@interface DrawnView : NSView
@end
@implementation DrawnView
- (void)drawRect:(NSRect)r { [gDrawn addObject: self]; }
@end
@interface DrawnBox : TRBoxView
@end
@implementation DrawnBox
- (void)drawRect:(NSRect)r { [gDrawn addObject: [NSValue valueWithRect: r]]; [super drawRect: r]; }
@end

static void OnlyItself(void)
{
  NSError *err = nil;
  DrawnBox *root = [[DrawnBox alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
  TRBoxView *b = Load(@"<row style=\"height: 40px\"><box id=\"dot\" class=\"dot\"/></row><style>.dot { width: 10px; height: 10px; flex-shrink: 0; background: #3366cc; "
    @"animation: b 1s linear infinite; } @keyframes b { to { opacity: 0; } }</style>", &err);
  DrawnView *next = [[DrawnView alloc] initWithFrame: NSMakeRect(0, 0, 20, 10)];
  [b addSubview: next style: @"width: 20px; height: 10px"];
  [root addSubview: b style: nil];
  [TRBoxView setAnimationTimeOverride: @100];
  NSWindow *w = Show(root);
  Turn();
  [w displayIfNeeded];
  gDrawn = [NSMutableArray array];
  for (int i = 1; i <= 5; i++) { At(root, 100 + i * 0.1); [w displayIfNeeded]; }
  NSRect dot = NSInsetRect([root convertRect: [V(b, @"dot") bounds] fromView: V(b, @"dot")], -1, -1);
  NSUInteger frames = 0, outside = 0, beside = 0;
  for (id d in gDrawn)
    {
      if (d == next) { beside++; continue; }
      frames++;
      if (!NSContainsRect(dot, [d rectValue])) outside++;
    }
  if (outside || beside || frames != 5) printf("     %lu frames, %lu outside, sibling %lu\n", (unsigned long)frames, (unsigned long)outside, (unsigned long)beside);
  Expect("a frame redraws the view's own rectangle, and nothing beside it", frames == 5 && outside == 0 && beside == 0);
  [w close];
}

static void SameName(void)
{
  NSError *err = nil;
  NSString *page = @"<column><box id=\"x\" class=\"x\"/></column><style>.x { height: 9px; animation: enter 1s linear; } @keyframes enter { from { opacity: %@; } }</style>";
  /* One past 2 KB too: such stylesheets are parsed once and shared. */
  NSString *pad = [@"" stringByPaddingToLength: 3000 withString: @".unused { height: 1px; } " startingAtIndex: 0];
  pad = [pad substringToIndex: [pad rangeOfString: @"}" options: NSBackwardsSearch].location + 1];
  NSString *big = [[NSString stringWithFormat: page, @"0.5"] stringByReplacingOccurrencesOfString: @"</style>" withString: [pad stringByAppendingString: @"</style>"]];
  [TRBoxView setAnimationTimeOverride: @100];
  TRBoxView *b[4] = { Load([NSString stringWithFormat: page, @"0"], &err), Load([NSString stringWithFormat: page, @"0.8"], &err), Load(big, &err), Load(big, &err) };
  if (!b[0] || !b[1] || !b[2] || !b[3]) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w[4];
  for (int i = 0; i < 4; i++) w[i] = Show(b[i]);
  for (int i = 0; i < 4; i++) At(b[i], 100.5);
  Expect("two windows, one name: each its document's frames", Near(Alpha(V(b[0], @"x")), 0.5) && Near(Alpha(V(b[1], @"x")), 0.9));
  Expect("...from a shared stylesheet too", Near(Alpha(V(b[2], @"x")), 0.75) && Near(Alpha(V(b[3], @"x")), 0.75));
  for (int i = 0; i < 4; i++) [w[i] close];
}

static void Still(void)
{
  NSError *err = nil;
  [TRBoxView setReducesMotionOverride: @YES];
  [TRBoxView setAnimationTimeOverride: @100];
  TRBoxView *b = Load(@"<column><box id=\"f\" class=\"f\"/><box id=\"n\" class=\"n\"/><box id=\"i\" class=\"i\"/><box id=\"r\" class=\"r\"/></column><style>"
    @"box { height: 9px; opacity: 0.3; } @keyframes in { from { opacity: 0; } to { opacity: 0.9; } }"
    @".f { animation: in 1s 1s forwards; } .n { animation: in 1s; } .i { animation: in 1s infinite both; } .r { animation: in 1s 2 alternate both; }</style>", &err);
  NSWindow *w = Show(b);
  Expect("reduced motion: forwards is at its last frame at once", Alpha(V(b, @"f")) == 0.9);
  Expect("...an even number of times back and forth, at its first", Alpha(V(b, @"r")) == 0);
  Expect("...with no fill, the style's own", Alpha(V(b, @"n")) == 0.3);
  Expect("...an infinite one stands still", Alpha(V(b, @"i")) == 0.3);
  Expect("...and no timer", ![b tr_animationTimerArmed]);
  [w close];
  [TRBoxView setReducesMotionOverride: @NO];
}

static void Errors(void)
{
  NSArray *bad = @[ @"@keyframes { from { opacity: 0 } }", @"@keyframes a { 120% { opacity: 0 } }", @"@keyframes a { }",
                    @"@keyframes a { from { colour: red } }", @".x { animation: a 1s 2 3 }", @".x { animation-duration: fast }",
                    @"@container (min-width: 1px) { @keyframes a { from { opacity: 0 } } }" ];
  for (NSString *css in bad)
    {
      NSError *err = nil;
      BOOL refused = Load([NSString stringWithFormat: @"<column><box class=\"x\"/></column>\n<style>%@</style>", css], &err) == nil;
      if (!refused || [[err localizedDescription] rangeOfString: @"k:2:"].location == NSNotFound) printf("     %s\n", [[err localizedDescription] UTF8String]);
      Expect([[@"an error with its line: " stringByAppendingString: css] UTF8String], refused && [[err localizedDescription] rangeOfString: @"k:2:"].location != NSNotFound);
    }
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    /* A long stylesheet is parsed once for all its documents. */
    NSString *pad = [@"" stringByPaddingToLength: 3000 withString: @".some { width: 1px; }\n" startingAtIndex: 0];
    pad = [pad substringToIndex: [pad rangeOfString: @"}" options: NSBackwardsSearch].location + 1];
    NSMutableArray *lines = [NSMutableArray array];
    for (int i = 0; i < 2; i++)
      {
        TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"%@<column/><style>%@\n@keyframes blink { 50%% { opacity: 0; } }</style>", i ? @"\n\n" : @"", pad]
                                                              name: @"long" error: NULL];
        [lines addObject: [d tr_keyframes][@"blink"][2] ?: @(-1000)];
      }
    Expect("a stylesheet parsed before has its @keyframes, on their own line", [lines[0] intValue] > 0 && [lines[1] intValue] == [lines[0] intValue] + 2);
    [TRBoxView setReducesMotionOverride: @NO];
    Frames();
    Unseen();
    OnlyItself();
    Pace();
    SameName();
    Still();
    Errors();
    Turn();
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "KEYFRAMES FAIL" : "KEYFRAMES OK");
  return gFail != 0;
}
