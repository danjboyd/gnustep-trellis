/* cqi in a font size and a width (0.17, headless): the label's font and
   its size follow the window in the same layout, a transition goes from
   one to the other, and what comes later (a class, an <if>) has the size
   at once. Prints CQVIEW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
@interface Model : NSObject
@property (nonatomic) BOOL more;
@end
@implementation Model
@end

static double Font(NSView *v) { return [[(NSControl *)v font] pointSize]; }
static void Turn(void)
{
  for (int i = 0; i < 4; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    NSError *err = nil;
    TRMarkupDocument *d = [TRMarkupDocument documentWithString:
      @"<column class=\"root\"><label id=\"t\" class=\"t\">Title</label><row id=\"bar\" class=\"bar\"/><if test=\"more\"><label id=\"m\" class=\"t\">More</label></if></column>"
      @"<style>.root { container-type: size; align-items: flex-start; } .t { font-size: clamp(12px, 4cqi, 30px); }"
      @" .bar { width: 50cqw; height: 10cqh; } .big { font-size: 6cqi; } .slow { transition: width 1s linear; }</style>" name: @"cq" error: &err];
    Model *m = [Model new];
    TRLoadOptions *o = [TRLoadOptions new];
    o.dataContext = m;
    TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
    if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); return 1; }
    [TRBoxView setAnimationTimeOverride: @100];
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setContentView: b];
    [w orderFront: nil];
    [b layoutTrellis];
    NSView *t = [TRLoader viewWithIdentifier: @"t" inView: b], *bar = [TRLoader viewWithIdentifier: @"bar" inView: b];
    double h500 = NSHeight([t frame]);
    Expect("4cqi of 500 is a 20px font", fabs(Font(t) - 20) < 0.01);
    Expect("50cqw and 10cqh", NSWidth([bar frame]) == 250 && NSHeight([bar frame]) == 30);
    [w setContentSize: NSMakeSize(700, 300)];
    [b layoutTrellis];
    Expect("wider: 28px, measured in the same layout", fabs(Font(t) - 28) < 0.01 && NSHeight([t frame]) > h500 && NSWidth([bar frame]) == 350);
    [w setContentSize: NSMakeSize(1000, 300)];
    [b layoutTrellis];
    Expect("clamp()'s end", fabs(Font(t) - 30) < 0.01);
    [w setContentSize: NSMakeSize(500, 300)];
    [b layoutTrellis];
    Expect("and back", fabs(Font(t) - 20) < 0.01 && fabs(NSHeight([t frame]) - h500) < 0.01);

    [(TRBoxView *)[t superview] setTrellisClass: @"big" enabled: YES forSubview: t];
    Turn();
    [b layoutTrellisIfNeeded];
    Expect("a class with another: 30px", fabs(Font(t) - 30) < 0.01);
    m.more = YES;
    Turn();
    [b layoutTrellisIfNeeded];
    NSView *more = [TRLoader viewWithIdentifier: @"m" inView: b];
    Expect("what an <if> brings has it too", more != nil && fabs(Font(more) - 20) < 0.01);

    [(TRBoxView *)[bar superview] setTrellisClass: @"slow" enabled: YES forSubview: bar];
    Turn();
    [b layoutTrellisIfNeeded];
    Expect("a transition alone moves nothing", NSWidth([bar frame]) == 250 && ![b isAnimatingLayout]);
    [b setStyleDeclarations: @"padding: 0 50px" error: NULL];
    Turn();
    [b layoutTrellisIfNeeded];
    [TRBoxView setAnimationTimeOverride: @100.5];
    [b stepLayoutAnimation];
    Expect("a narrower container: its transition goes there", fabs(NSWidth([bar frame]) - 225) < 1.01);
    [TRBoxView setAnimationTimeOverride: @102];
    [b stepLayoutAnimation];
    Expect("...and arrives", NSWidth([bar frame]) == 200);
    [w close];
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "CQVIEW FAIL" : "CQVIEW OK");
  return gFail != 0;
}
