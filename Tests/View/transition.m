/* CSS transition (0.16, headless; also at 1.5x):
   - colours, opacity and radii go from one style to the other over the
     time said, on boxes and on text, whatever changed the style; not at
     the first layout, nor under reduced motion, nor in a row filled for
     another item;
   - turned back halfway, it takes as long as it had come (CSS
     Transitions 1, "faster reversing of interrupted transitions");
   - a layout property makes the box glide, and it ends on the very frame
     a jump gives;
   - @starting-style is where a view that comes, or is shown again, starts;
   - no timer when nothing moves, nor for styles without one.
   Prints CSSTRANSITION OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRBoxView+Internal.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRMotion.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static double gClock = 100;
static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static void At(TRBoxView *b, double t) { gClock = t; [TRBoxView setAnimationTimeOverride: @(t)]; [b stepLayoutAnimation]; }
/* What a style change schedules, now. */
static void Settle(TRBoxView *b) { [b setNeedsTrellisLayout]; [b layoutTrellisAnimated]; }
static void Flip(TRBoxView *b, NSView *v, NSString *c, BOOL on)
{
  [(TRBoxView *)[v superview] setTrellisClass: c enabled: on forSubview: v];
  Settle(b);
}

static TRBoxView *Load(NSString *src, id m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  return b;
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

/* A box's painted number or red, as declared text. */
static double Num(NSView *v, NSString *k) { return [[(TRBoxView *)v tr_paint][k] doubleValue]; }
static NSColor *Rgb(NSColor *c) { return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; }
static double Red(NSView *v, NSString *k) { return [Rgb(TRColorFromCSS([(TRBoxView *)v tr_paint][k])) redComponent]; }
static BOOL Near(double a, double b, double by) { return fabs(a - b) <= by; }

static void Timing(void)
{
  TRTiming f;
  Expect("ease at a half", TRTimingFromString(@"ease", &f) && Near(TRTimingAt(f, 0.5), 0.8024, 0.001));
  Expect("ease-in-out at a quarter", TRTimingFromString(@"ease-in-out", &f) && Near(TRTimingAt(f, 0.25), 0.1292, 0.001));
  Expect("a curve past its end", TRTimingFromString(@"cubic-bezier(0.34, 1.56, 0.64, 1)", &f) && TRTimingAt(f, 0.7) > 1);
  Expect("every curve starts at 0 and ends at 1", TRTimingAt(f, 0) == 0 && TRTimingAt(f, 1) == 1);
  NSArray *bad = @[ @"opacity 1", @"opacity 1s 2s 3s", @"opacity -1s", @"opacity 1s cubic-bezier(2, 0, 1, 1)",
                    @"none, opacity 1s", @"opacity 1s fast slow", @"" ];
  BOOL refused = YES;
  for (NSString *s in bad)
    {
      NSError *err = nil;
      TRStyle *st = [TRStyle new];
      if ([st setCSSValue: s forProperty: @"transition" error: &err]) { refused = NO; printf("     took \"%s\"\n", [s UTF8String]); }
    }
  Expect("a list that isn't valid is an error", refused);
  NSError *why = nil;
  [[TRStyle new] setCSSValue: @"1x" forProperty: @"transition-duration" error: &why];
  Expect("...that says so", [[why localizedDescription] rangeOfString: @"invalid value"].location != NSNotFound);
}

static void Paint(void)
{
  TRBoxView *b = Load(@"<column id=\"root\"><box id=\"a\" class=\"a\"/><label id=\"t\" class=\"t\">x</label><box id=\"n\" class=\"n\"/>"
    @"<box id=\"r\" class=\"r\"/><box id=\"f\" class=\"f\"/></column><style>"
    @".r.other { cursor: pointer; } .f { height: 5px; transition: background-color 1s linear; } .f.on { background-color: rgba(102, 0, 0, 0.5); }"
    @".a { height: 40px; background: #000000; border: 2px solid #000000; border-radius: 0; transition: background-color 1s linear, border-color 1s linear, opacity 1s linear 1s, border-radius 2s linear; }"
    @".a.on { background: #ff0000; border-color: #ff0000; opacity: 0; border-radius: 10px; }"
    @".t { color: #000000; transition: color 1s linear; } .t.on { color: #ff0000; }"
    @".n { height: 5px; background: #000000; } .n.on { background: #ff0000; }"
    @".r { height: 5px; background: #000000; transition: all 1s linear; } .r:state(lit) { background: #ff0000; }</style>", nil);
  At(b, 100);
  NSWindow *w = Show(b);
  NSView *a = V(b, @"a"), *n = V(b, @"n"), *r = V(b, @"r");
  NSTextField *t = (NSTextField *)V(b, @"t");
  Expect("none at the first layout, no timer", [b tr_paintMotionCount] == 0 && ![b tr_animationTimerArmed]);

  Flip(b, n, @"on", YES);
  Expect("a style without one jumps, no timer", Near(Red(n, @"background"), 1, 0.01) && ![b tr_animationTimerArmed]);

  Flip(b, a, @"on", YES);
  Flip(b, t, @"on", YES);
  Expect("it starts from what was there", Near(Red(a, @"background-color"), 0, 0.01) && Near([Rgb([t textColor]) redComponent], 0, 0.01)
         && [b tr_animationTimerArmed] && [b tr_paintMotionCount] == 2);
  At(b, 100.5);
  Expect("a background halfway", Near(Red(a, @"background-color"), 0.5, 0.01));
  Expect("a border's colour", Near(Red(a, @"border-color"), 0.5, 0.01) && Near(Red(a, @"border-top-color"), 0.5, 0.01));
  Expect("a radius, on its own time", Near(Num(a, @"border-top-left-radius"), 2.5, 0.05));
  Expect("a delay holds the old value", Near(Num(a, @"opacity"), 1, 0.001));
  Expect("a label's colour", Near([Rgb([t textColor]) redComponent], 0.5, 0.02));
  [b setNeedsTrellisLayout];
  [b layoutTrellisAnimated];
  Expect("another layout leaves it on its way", Near(Red(a, @"background-color"), 0.5, 0.01));
  At(b, 101.5);
  Expect("the first are there, the delayed one halfway", Near(Red(a, @"background"), 1, 0.01) && Near(Num(a, @"opacity"), 0.5, 0.01)
         && Near([Rgb([t textColor]) redComponent], 1, 0.01));
  At(b, 103);
  Expect("at the end: the style itself, and no timer", [b tr_paintMotionCount] == 0 && ![b tr_animationTimerArmed]
         && [(TRBoxView *)a tr_paint] == [b nodeForSubview: a].style.otherDeclarations);

  /* Off and on halfway, as a pointer crossing an edge does. */
  At(b, 200);
  [[b nodeForSubview: r] setTrellisState: @"lit" active: YES];
  Settle(b);
  At(b, 200.25);
  [[b nodeForSubview: r] setTrellisState: @"lit" active: NO];
  Settle(b);
  Expect("on the way a box isn't opaque: what's behind it is drawn too", ![r isOpaque]);
  Expect("turned back: from where it is", Near(Red(r, @"background-color"), 0.25, 0.01));
  At(b, 200.375);
  Expect("...in the time it had come", Near(Red(r, @"background-color"), 0.125, 0.01));
  [[b nodeForSubview: r] setTrellisState: @"lit" active: YES];
  Settle(b);
  Expect("...and on again, still from there", Near(Red(r, @"background-color"), 0.125, 0.01));
  At(b, 200.375 + 0.4375);
  Expect("...for the rest of the way", Near(Red(r, @"background-color"), 0.5625, 0.01));
  At(b, 200.375 + 0.875 + 0.001);
  Expect("...and there in time", ![b tr_animationTimerArmed] && Near(Red(r, @"background"), 1, 0.01));

  Expect("...an opaque one again", [r isOpaque]);

  /* A change of something else on the way: no fresh start. */
  At(b, 250);
  [[b nodeForSubview: r] setTrellisState: @"lit" active: NO];
  Settle(b);
  At(b, 250.5);
  Flip(b, r, @"other", YES);
  At(b, 250.75);
  Expect("a change of something else leaves it on its way", Near(Red(r, @"background-color"), 0.25, 0.01));
  At(b, 252);

  /* From nothing to a see-through colour: that colour all along. */
  Flip(b, V(b, @"f"), @"on", YES);
  At(b, 252.5);
  NSColor *f = Rgb(TRColorFromCSS([(TRBoxView *)V(b, @"f") tr_paint][@"background-color"]));
  Expect("a fade in keeps its colour", Near([f redComponent], 0.4, 0.01) && Near([f alphaComponent], 0.25, 0.01));
  At(b, 254);

  [TRBoxView setReducesMotionOverride: @YES];
  Flip(b, a, @"on", NO);
  Expect("reduced motion jumps", ![b tr_animationTimerArmed] && Near(Red(a, @"background"), 0, 0.01));
  [TRBoxView setReducesMotionOverride: @NO];

  At(b, 300);
  Flip(b, a, @"on", YES);
  [b setStyleDeclarations: @"transition: none" forSubview: a];
  Settle(b);
  Expect("a style that says none stops it", Near(Red(a, @"background"), 1, 0.01) && ![b tr_animationTimerArmed]);
  At(b, 310);
  [b layoutTrellis];
  [b setStyleDeclarations: @"transition: background-color 1s linear; background: #000000" forSubview: a];
  Expect("a change of paint alone asks for the layout that takes it up", [b needsTrellisLayout]);
  Settle(b);
  At(b, 310.5);
  Expect("declarations set from code too", Near(Red(a, @"background-color"), 0.5, 0.01));
  [a removeFromSuperview];
  At(b, 310.6);
  Expect("a view that left is painted as its style says, and the timer stops",
         ![b tr_animationTimerArmed] && Near(Red(a, @"background"), 0, 0.01));
  [w close];
}

static void Glide(void)
{
  NSString *const page = @"<column style=\"align-items: stretch\"><row class=\"line\"><box id=\"a\" class=\"a\"/><box id=\"next\" class=\"b\"/><label id=\"l\">text</label></row>"
    @"<row id=\"off\" style=\"-tr-layout-transition: none\"><box id=\"c\" class=\"a\"/><box id=\"d\" class=\"b\"/></row></column><style>"
    @".line { gap: 7px; } .a { width: 33.3px; height: 20.7px; %@ } .a.wide { width: 101.1px; height: 40.1px; margin: 3.3px; } .b { width: 21.3px; height: 11.9px; }</style>";
  TRBoxView *b = Load([NSString stringWithFormat: page, @"transition: width 1s linear;"], nil);
  TRBoxView *j = Load([NSString stringWithFormat: page, @""], nil);
  At(b, 100);
  NSWindow *w = Show(b), *w2 = Show(j);
  NSArray *ids = @[ @"a", @"next", @"l", @"c", @"d" ];
  NSView *a = V(b, @"a"), *next = V(b, @"next");
  CGFloat w0 = NSWidth([a frame]), x0 = NSMinX([next frame]);
  Flip(b, a, @"wide", YES);
  Flip(j, V(j, @"a"), @"wide", YES);
  CGFloat w1 = NSWidth([V(j, @"a") frame]), x1 = NSMinX([V(j, @"next") frame]);
  Expect("a width glides from where it was", [b isAnimatingLayout] && NSWidth([a frame]) == w0 && w1 > w0);
  At(b, 100.5);
  Expect("...halfway", Near(NSWidth([a frame]), (w0 + w1) / 2, 0.05));
  Expect("...what's beside it goes along", Near(NSMinX([next frame]), (x0 + x1) / 2, 0.05));
  At(b, 101.01);
  BOOL same = YES;
  for (NSString *i in ids) if (!NSEqualRects([V(b, i) frame], [V(j, i) frame])) same = NO;
  Expect("...and ends on the very frames a jump gives", same && ![b isAnimatingLayout] && ![b tr_animationTimerArmed]);

  Flip(b, V(b, @"c"), @"wide", YES);
  CGFloat d1 = NSMinX([V(b, @"d") frame]);
  Expect("in a box that says none, the box itself glides", [b isAnimatingLayout] && NSWidth([V(b, @"c") frame]) == w0);
  At(b, 102.5);
  Expect("...and the rest is there", NSMinX([V(b, @"d") frame]) == d1);

  /* Turned back a quarter of the way: a quarter of the time. */
  At(b, 200);
  Flip(b, a, @"wide", NO);
  At(b, 200.25);
  CGFloat q = NSWidth([a frame]);
  Flip(b, a, @"wide", YES);
  Expect("a glide turned back goes from where it is", Near(q, w1 + (w0 - w1) / 4, 0.05) && NSWidth([a frame]) == q);
  At(b, 200.375);
  Expect("...in the time it had come", Near(NSWidth([a frame]), w1 + (w0 - w1) / 8, 0.05));
  At(b, 200.51);
  Expect("...to the same frame", ![b isAnimatingLayout] && NSEqualRects([a frame], [V(j, @"a") frame]));
  At(b, 210);
  Flip(b, a, @"wide", NO);
  At(b, 210.5);
  [b setStyleDeclarations: @"padding: 0" error: NULL];
  [w setContentSize: NSMakeSize(390, 300)];
  Expect("a window's resize ends it at once", ![b isAnimatingLayout] && NSWidth([a frame]) == w0);
  [w close];
  [w2 close];
}

@interface Model : NSObject
@property (nonatomic) BOOL on;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

static double Alpha(NSView *v) { NSString *o = [(TRBoxView *)v tr_paint][@"opacity"]; return o ? [o doubleValue] : 1; }

static void Starting(void)
{
  Model *m = [Model new];
  m.items = @[ @"a" ];
  TRBoxView *b = Load(@"<column id=\"root\"><box id=\"first\" class=\"t\"/><if test=\"on\"><column id=\"new\" class=\"t\"><box id=\"in\" class=\"u\"/></column></if>"
    @"<each items=\"items\"><box class=\"t\"/></each><column id=\"h\" bind-hidden=\"!on\"><box id=\"hin\" class=\"t\"/></column></column><style>"
    @".t { min-height: 9px; background: #ff0000; transition: opacity 1s linear, background-color 1s linear; }"
    @".u { height: 5px; transition: opacity 1s linear, height 1s linear; }"
    @"@starting-style { .t { opacity: 0; height: 90px } .u { opacity: 0.5; height: 50px } }"
    @"@container (min-width: 1000px) { @starting-style { .t { background: #000000 } } }</style>", m);
  At(b, 100);
  NSWindow *w = Show(b);
  Expect("@starting-style: not when the window opens", [b tr_paintMotionCount] == 0 && Alpha(V(b, @"first")) == 1);
  Expect("...nor is it the style in effect", NSHeight([V(b, @"first") frame]) < 10);
  m.on = YES;
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellisIfNeeded];
  NSView *n = V(b, @"new"), *in = V(b, @"in"), *hin = V(b, @"hin");
  Expect("a view that comes starts from it", n != nil && Alpha(n) == 0 && [b tr_animationTimerArmed]);
  Expect("...what's in it too", Alpha(in) == 0.5);
  Expect("...and what's shown again", Alpha(hin) == 0);
  Expect("...the others stay", Alpha(V(b, @"first")) == 1 && [b tr_paintMotionCount] == 3);
  Expect("...and it has its place at once", ![b isAnimatingLayout] && NSHeight([n frame]) < 10 && NSHeight([n frame]) > 8);
  At(b, 100.5);
  Expect("...to its own", Near(Alpha(n), 0.5, 0.01) && Near(Alpha(in), 0.75, 0.01) && Near(Red(n, @"background"), 1, 0.01));
  At(b, 101.01);
  Expect("...and there", Alpha(n) == 1 && ![b tr_animationTimerArmed]);

  /* Gone and back within a turn: it never went. */
  m.on = NO;
  m.on = YES;
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellisIfNeeded];
  Expect("gone and back in one turn isn't coming", [b tr_paintMotionCount] == 0 && V(b, @"new") == n && Alpha(n) == 1);
  [b setHidden: YES forSubview: V(b, @"first")];
  [b setHidden: NO forSubview: V(b, @"first")];
  [b layoutTrellisIfNeeded];
  Expect("...nor is hidden and shown", [b tr_paintMotionCount] == 0 && Alpha(V(b, @"first")) == 1);
  [TRBoxView setReducesMotionOverride: @YES];
  m.on = NO;
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellisIfNeeded];
  m.on = YES;
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellisIfNeeded];
  Expect("reduced motion: there as it is", V(b, @"new") != nil && V(b, @"new") != n && Alpha(V(b, @"new")) == 1 && ![b tr_animationTimerArmed]);
  [TRBoxView setReducesMotionOverride: @NO];
  [w setContentSize: NSMakeSize(1100, 300)];
  [b layoutTrellis];
  m.items = @[ @"a", @"b" ];
  [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellisIfNeeded];
  NSView *last = nil;
  for (NSView *v in [b subviews]) if ([(TRBoxView *)v isKindOfClass: [TRBoxView class]] && v != V(b, @"h")) last = v;
  Expect("an <each>'s new item; in a @container by its width", [b tr_paintMotionCount] == 1 && Alpha(last) == 0 && Near(Red(last, @"background-color"), 0, 0.01));
  [w close];
}

/* Rows of a list, by key or not. */
@interface Source : NSObject <TRVirtualDataSource>
@property (nonatomic, strong) NSMutableArray *picked;
@end
@implementation Source
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return (NSInteger)[_picked count]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  (void)box;
  [[(TRBoxView *)view nodeForSubview: V(view, @"k")] setTrellisState: @"picked" active: [_picked[i] boolValue]];
  [(TRBoxView *)view setNeedsTrellisLayout];
}
@end
@interface KeyedSource : Source
@end
@implementation KeyedSource
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { (void)box; return @(i); }
@end

static void Pump(void)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.08];
  while ([end timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: end];
}

/* In a <scroll>, whose content is laid out from inside the window's. */
static void GlideInScroll(void)
{
  for (int k = 0; k < 3; k++)
    {
      gClock = 100;
      [TRBoxView setAnimationTimeOverride: @(gClock)];
      NSString *how = k == 0 ? @".b { transition: height 1s linear; }" : k == 1 ? @"#in { -tr-layout-transition: 1s linear; }"
        : @".b { transition: height 1s linear; } #f { height: 400px; flex-shrink: 0; }";
      TRBoxView *b = Load([NSString stringWithFormat: @"<column><scroll class=\"s\"><column id=\"in\"><box id=\"a\" class=\"b\"/><label id=\"n\">one</label><box id=\"f\"/></column></scroll></column>"
        @"<style>.b { height: 20px; flex-shrink: 0; } .s { height: 200px; } .tall { height: 60px; } %@</style>", how], nil);
      NSWindow *w = Show(b);
      Pump();
      NSView *a = V(b, @"a"), *n = V(b, @"n");
      TRBoxView *in = (TRBoxView *)[a superview];
      double y = NSMinY([n frame]);
      [in setTrellisClass: @"tall" enabled: YES forSubview: a];
      Pump();
      At(in, 100.5);
      Expect(k == 0 ? "a height glides in a <scroll>" : k == 1 ? "...and by -tr-layout-transition" : "...and in one that scrolls",
             Near(NSHeight([a frame]), 40, 0.6) && Near(NSMinY([n frame]), y + 20, 0.6));
      /* Something else changes on the way: a text of the same size. */
      [(NSTextField *)n setStringValue: @"eno"];
      [in setNeedsTrellisLayout];
      [b layoutTrellisIfNeeded];
      [in layoutTrellisIfNeeded];
      Expect("...a layout that moves nothing leaves it going", [[in rootBox] isAnimatingLayout] && Near(NSHeight([a frame]), 40, 0.6));
      At(in, 101);
      Expect("...to the end", ![[in rootBox] isAnimatingLayout] && NSHeight([a frame]) == 60);
      [w close];
    }
}

/* An opacity that gets to 1, or leaves it, while a view glides. */
static void GlideAndFade(void)
{
  gClock = 100;
  [TRBoxView setAnimationTimeOverride: @(gClock)];
  TRBoxView *b = Load(@"<column><box id=\"a\" class=\"a\"/><box id=\"f\" class=\"f\"/></column><style>.a { width: 20px; height: 20px; transition: width 2s linear; } "
    @".a.wide { width: 100px; } .f { height: 9px; opacity: 0; transition: opacity 1s linear; } .f.in { opacity: 1; }</style>", nil);
  NSWindow *w = Show(b);
  NSView *a = V(b, @"a"), *f = V(b, @"f");
  [(TRBoxView *)[a superview] setTrellisClass: @"wide" enabled: YES forSubview: a];
  [(TRBoxView *)[f superview] setTrellisClass: @"in" enabled: YES forSubview: f];
  Settle(b);
  At(b, 101);
  [b layoutTrellisIfNeeded];
  Expect("an opacity that gets to 1 leaves a glide alone", [b isAnimatingLayout] && Near(NSWidth([a frame]), 60, 0.6));
  [w close];
}

static void Rows(BOOL keyed)
{
  TRBoxView *b = Load(@"<column style=\"align-items: stretch\"><virtual id=\"v\" template=\"r\" style=\"flex: 1\"><template id=\"r\">"
    @"<row><box id=\"k\" class=\"k\"/></row></template></virtual></column>"
    @"<style>.k { width: 10px; height: 21px; background: #000000; transition: background-color 1s linear; } .k:state(picked) { background: #ff0000; }</style>", nil);
  Source *src = keyed ? [KeyedSource new] : [Source new];
  src.picked = [NSMutableArray array];
  for (int i = 0; i < 100; i++) [src.picked addObject: @(i % 2 == 1)];
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"v");
  [vb setDataSource: src];
  NSWindow *w = Show(b);
  [vb reloadData];
  [vb updateVirtualContent];
  BOOL right = YES, still = YES;
  int again = 0;
  NSMutableArray *seen = [NSMutableArray array];
  for (int y = 0; y < 1500; y += 231)   /* an odd number of rows: each view gets the other look */
    {
      [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: [vb contentView]];
      [vb updateVirtualContent];
      for (NSView *row in [vb visibleItemViews])
        {
          if ([seen indexOfObjectIdenticalTo: row] != NSNotFound) again++;
          else [seen addObject: row];
          [(TRBoxView *)row layoutTrellisIfNeeded];
          if (!Near(Red(V(row, @"k"), @"background"), [src.picked[[vb indexOfItemView: row]] doubleValue], 0.01)) right = NO;
          if ([(TRBoxView *)row tr_paintMotionCount]) still = NO;
        }
    }
  Expect("a row filled for another item shows its looks at once", right && still && again > 5);
  TRBoxView *row = [vb visibleItemViews][3];
  NSInteger i = [vb indexOfItemView: row];
  [[row nodeForSubview: V(row, @"k")] setTrellisState: @"picked" active: ![src.picked[i] boolValue]];
  Settle(row);
  Expect("...a change of its own goes over", [row tr_paintMotionCount] == 1);
  At(row, gClock + 5);
  src.picked[i] = @(![src.picked[i] boolValue]);
  [vb reloadData];
  [vb updateVirtualContent];
  for (NSView *x in [vb visibleItemViews]) if ([vb indexOfItemView: x] == i) row = (TRBoxView *)x;
  [row layoutTrellisIfNeeded];
  src.picked[i] = @(![src.picked[i] boolValue]);
  [vb reloadData];
  [vb updateVirtualContent];
  for (NSView *x in [vb visibleItemViews]) if ([vb indexOfItemView: x] == i) row = (TRBoxView *)x;
  [row layoutTrellisIfNeeded];
  Expect(keyed ? "...and by key, a reload's" : "...a reload without keys shows it at once", [row tr_paintMotionCount] == (keyed ? 1 : 0));
  [w close];
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    [TRBoxView setAnimationTimeOverride: @(gClock)];
    Timing();
    Paint();
    Glide();
    Starting();
    GlideAndFade();
    GlideInScroll();
    Rows(NO);
    Rows(YES);
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "CSSTRANSITION FAIL" : "CSSTRANSITION OK");
  return gFail != 0;
}
