/* --tr-motion and its kin (0.16, headless, fixed clock): a pack's times are
   the ones a disclosure, a folded pane, a pane sheet, a stylesheet and
   -animate:changes:completion: take; 0s is no motion, a value that isn't a
   time counts for nothing, and reduced motion goes before them all.
   Prints MOTIONTOKENS OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>   /* sel_isEqual on Cocoa */
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRBoxView+Internal.h"
#import "TRLoader.h"
#import "TRPaneSheet.h"
#import "TRRoles.h"
#import "TRSplitView.h"

@interface TRSplitView (Slide)
- (void)tr_stepFoldSlide;
- (BOOL)tr_isSlidingFoldedPane;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void)
{
  for (int i = 0; i < 5; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static NSButton *Toggle(NSView *v)
{
  if ([v isKindOfClass: [NSButton class]] && [(NSButton *)v target] != nil
      && sel_isEqual([(NSButton *)v action], @selector(toggle:))) return (NSButton *)v;
  for (NSView *s in [v subviews]) { NSButton *b = Toggle(s); if (b) return b; }
  return nil;
}

static NSWindow *w;
static TRBoxView *Load(NSString *markup)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"t" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [TRBoxView setAnimationTimeOverride: @100];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 400) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  Turn();
  return b;
}

static void Pack(NSString *tokens)
{
  NSError *err = nil;
  TRRolePack *p = tokens ? [TRRolePack packWithComponentsString:
    [NSString stringWithFormat: @"<components roles-version=\"1\"><theme-tokens>%@</theme-tokens></components>", tokens] name: @"motion" error: &err] : nil;
  if (tokens && p == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
}

/* Whether a disclosure's opening still moves what's below `after` seconds on. */
static BOOL Discloses(double after)
{
  TRBoxView *b = Load(@"<column><disclosure title=\"More\"><label>One</label><label>Two</label></disclosure><label>Below</label></column>");
  [Toggle(b) performClick: nil];
  [b layoutTrellisIfNeeded];
  Turn();
  [TRBoxView setAnimationTimeOverride: @(100 + after)];
  [b stepLayoutAnimation];
  BOOL moves = [b isAnimatingLayout];
  [w close];
  return moves;
}

static BOOL Slides(double after)
{
  TRBoxView *b = Load(@"<column style=\"flex-grow: 1\"><split id=\"sp\" kind=\"sidebar\" collapse-below=\"1600px\" style=\"flex-grow: 1\">"
                      @"<column style=\"width: 240px\"><label>Pane</label></column><column style=\"flex-grow: 1\"><label>Content</label></column></split></column>");
  TRSplitView *sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: b];
  [sp showFoldedPane];
  [TRBoxView setAnimationTimeOverride: @(100 + after)];
  [sp tr_stepFoldSlide];
  BOOL moves = [sp isFoldedPaneShown] && [sp tr_isSlidingFoldedPane];
  [sp hideFoldedPane];
  [w close];
  return moves;
}

/* A sheet runs on the real clock: whether it's still opening after a while. */
static BOOL Opens(double after)
{
  TRBoxView *b = Load(@"<column id=\"pane\" style=\"flex-grow: 1\"><row id=\"card\" style=\"width: 80px; height: 30px\"/></column>");
  TRPaneSheet *s = [[TRPaneSheet alloc] initWithContent: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)]];
  [s showOverView: b fromView: [TRLoader viewWithIdentifier: @"card" inView: b] animated: YES];
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: after];
  while (after > 0 && [end timeIntervalSinceNow] > 0) Turn();
  BOOL moves = [s.content isHidden];
  [s closeAnimated: NO];
  [w close];
  return moves;
}

/* A stylesheet's var(), and animate:'s; both from red to blue. */
static double Blue(BOOL fromCode, double after)
{
  TRBoxView *b = Load([NSString stringWithFormat: @"<column><row id=\"r\" class=\"r\"/></column><style>.r { background: #ff0000; height: 20px; %@ } .on { background: #0000ff; }</style>",
                       fromCode ? @"" : @"transition: background-color var(--tr-motion-fast) var(--tr-motion-curve);"]);
  TRBoxView *r = (TRBoxView *)[TRLoader viewWithIdentifier: @"r" inView: b];
  void (^change)(void) = ^{ [(TRBoxView *)[r superview] setTrellisClass: @"on" enabled: YES forSubview: r]; };
  if (fromCode) [b animate: @"var(--tr-motion-fast) var(--tr-motion-curve)" changes: change completion: nil];
  else { change(); [b layoutTrellisIfNeeded]; }
  [TRBoxView setAnimationTimeOverride: @(100 + after)];
  [b stepLayoutAnimation];
  NSColor *c = [TRColorFromCSS([r tr_paint][@"background-color"] ?: [r tr_paint][@"background"]) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  [w close];
  return [c blueComponent];
}
static BOOL Near(double a, double b) { return fabs(a - b) < 0.03; }

/* Nothing of all that moves. */
static BOOL Still(void)
{
  BOOL d = Discloses(0), f = Slides(0), o = Opens(0);
  double css = Blue(NO, 0), code = Blue(YES, 0);
  if (d || f || o || !Near(css, 1) || !Near(code, 1))
    printf("     disclosure %d, pane %d, sheet %d, blue %.2f and %.2f\n", d, f, o, css, code);
  return !d && !f && !o && Near(css, 1) && Near(code, 1);
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    Expect("by default as before: a disclosure takes 200 ms", Discloses(0.15) && !Discloses(0.25));
    Expect("...a folded pane too", Slides(0.15) && !Slides(0.25));
    Expect("...a sheet 240", Opens(0) && !Opens(0.5));

    Pack(@"--tr-motion: 0.6s; --tr-motion-slow: 5s; --tr-motion-fast: 1s; --tr-motion-curve: linear;");
    Expect("a pack's times: a disclosure", Discloses(0.5) && !Discloses(0.7));
    Expect("...a folded pane", Slides(0.5) && !Slides(0.7));
    Expect("...a sheet", Opens(0.5));
    Expect("...a stylesheet, with its curve", Near(Blue(NO, 0.25), 0.25));
    Expect("...and animate:", Near(Blue(YES, 0.25), 0.25));
    [TRBoxView setReducesMotionOverride: @YES];
    Expect("reduced motion goes before all of them", Still());
    [TRBoxView setReducesMotionOverride: @NO];

    Pack(@"--tr-motion: 0s; --tr-motion-slow: 0s; --tr-motion-fast: 0s;");
    Expect("0s: no motion", Still());
    Pack(@"--tr-motion: soon; --tr-motion-slow: 12px;");
    Expect("what isn't a time counts for nothing", Discloses(0.15) && !Discloses(0.25) && Opens(0) && !Opens(0.5));
    Pack(nil);
    TRBoxView *b = Load(@"<column><row id=\"r\" style=\"height: 20px\"/><style>.on { opacity: 0; }</style></column>");
    TRBoxView *r = (TRBoxView *)[TRLoader viewWithIdentifier: @"r" inView: b];
    Pack(@"--tr-motion: 2s;");
    [b animate: @"var(--tr-motion) linear" changes: ^{ [(TRBoxView *)[r superview] setTrellisClass: @"on" enabled: YES forSubview: r]; } completion: nil];
    [TRBoxView setAnimationTimeOverride: @101];
    [b stepLayoutAnimation];
    Expect("a pack that comes with a window open counts from the next motion", Near([[r tr_paint][@"opacity"] doubleValue], 0.5));
    [w close];
    Pack(nil);
    BOOL raised = NO;
    @try { [Load(@"<column/>") animate: @"var(--nothing)" changes: ^{} completion: nil]; }
    @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
    Expect("animate: with a token there isn't: an exception, as for any bad time", raised);
    [w close];
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "MOTIONTOKENS FAIL" : "MOTIONTOKENS OK");
  return gFail != 0;
}
