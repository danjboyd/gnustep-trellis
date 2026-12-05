/* A TRScrollBox subclass that resizes its content box after
   [super layoutContent] (a chart wider than the viewport, scrolled
   sideways) must not send the scroll box back into -layoutContent
   without end: the content box's resize asks its scroll view for a
   layout, which called the subclass again, whose resize asked again
   (Workforce's chart scroll box, a stack overflow on v0.13.0).
   And the supported way to do what that subclass did: <scroll
   horizontal="auto"> (scrollsHorizontally) sizes the content to its
   max-content width, shows a horizontal scroller only when needed and
   keeps the scroll position across layouts.
   Prints SCROLLSUBCLASS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRMarkup.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Not public API; Workforce overrides it, so it must be safe to. */
@interface TRScrollBox (Private)
- (void)layoutContent;
@end

static int gDepth = 0, gMaxDepth = 0, gCalls = 0;

@interface WideScrollBox : TRScrollBox
@end
@implementation WideScrollBox
- (void)layoutContent
{
  gCalls++;
  if (++gDepth > gMaxDepth) gMaxDepth = gDepth;
  if (gDepth < 40)   /* cap: the bug overflows the stack */
    {
      [super layoutContent];
      NSRect f = [[self contentBox] frame];
      f.size.width = 800;
      [[self contentBox] setFrame: f];
    }
  gDepth--;
}
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      TRBoxView *root = [TRBoxView boxWithStyle: @"flex-direction: column"];
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [w setContentView: root];
      WideScrollBox *sb = [[WideScrollBox alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
      [sb setHasHorizontalScroller: YES];
      [root addSubview: sb style: @"flex-grow: 1"];
      for (int i = 0; i < 5; i++)
        [[sb contentBox] addSubview: [[TRBoxView alloc] initWithStyle: @"height: 40px"] style: nil];
      gCalls = gMaxDepth = 0;
      [root layoutTrellis];
      printf("     outer layout: %d calls, depth %d\n", gCalls, gMaxDepth);
      Expect("an outer layout reaches the subclass's -layoutContent without recursing", gMaxDepth <= 2 && gCalls >= 1);
      gCalls = gMaxDepth = 0;
      [[sb contentBox] layoutTrellis];
      printf("     content layout: %d calls, depth %d\n", gCalls, gMaxDepth);
      Expect("a layout the content box asks for doesn't recurse either", gMaxDepth <= 2 && gCalls >= 1);
      Expect("...and the subclass's width stands", fabs(NSWidth([[sb contentBox] frame]) - 800) < 0.5);
      gCalls = gMaxDepth = 0;
      [w setContentSize: NSMakeSize(360, 220)];
      [root setFrame: NSMakeRect(0, 0, 360, 220)];
      printf("     resize: %d calls, depth %d\n", gCalls, gMaxDepth);
      Expect("a window resize doesn't recurse", gMaxDepth <= 2);
      [w close];

      /* scrollsHorizontally, from markup. */
      NSError *err = nil;
      NSString *spec = @"<column>\n  <scroll id=\"chart\" horizontal=\"auto\">\n    <row id=\"r\" style=\"gap: 0\">\n"
                       @"      <box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>\n"
                       @"      <box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>\n"
                       @"      <box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>\n"
                       @"      <box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>\n"
                       @"      <box style=\"width: 200px; height: 60px; flex-shrink: 0\"/>\n"
                       @"    </row>\n  </scroll>\n</column>\n";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"chart.trellis" error: &err];
      TRBoxView *croot = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      Expect("<scroll horizontal=\"auto\"> loads", croot != nil);
      NSWindow *cw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                 styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered defer: NO];
      [cw setReleasedWhenClosed: NO];
      [croot setFrame: NSMakeRect(0, 0, 300, 200)];
      [cw setContentView: croot];
      [croot layoutTrellis];
      TRScrollBox *chart = (TRScrollBox *)[TRLoader viewWithIdentifier: @"chart" inView: croot];
      Expect("...as a scroll box that scrolls horizontally", [chart isKindOfClass: [TRScrollBox class]] && chart.scrollsHorizontally);
      NSClipView *clip = [chart contentView];
      printf("     chart: content %s, clip %s, h-scroller %d\n", [NSStringFromRect([[chart contentBox] frame]) UTF8String],
             [NSStringFromRect([clip bounds]) UTF8String], [chart hasHorizontalScroller]);
      Expect("a 1000 px chart in a 300 px scroll: content 1000 wide, a horizontal scroller",
             fabs(NSWidth([[chart contentBox] frame]) - 1000) < 0.5 && [chart hasHorizontalScroller]);
      [clip scrollToPoint: NSMakePoint(400, 0)];
      [chart reflectScrolledClipView: clip];
      [croot layoutTrellis];
      [[chart contentBox] layoutTrellis];
      [cw setContentSize: NSMakeSize(320, 200)];
      [croot setFrame: NSMakeRect(0, 0, 320, 200)];
      printf("     after relayouts and a resize: x %g\n", NSMinX([clip bounds]));
      Expect("the scroll position is kept across layouts and a resize", fabs(NSMinX([clip bounds]) - 400) < 0.5);
      NSView *row = [TRLoader viewWithIdentifier: @"r" inView: croot];
      while ([[row subviews] count] > 1) [[[row subviews] lastObject] removeFromSuperview];
      [croot layoutTrellis];
      [[chart contentBox] layoutTrellis];
      printf("     narrow chart: content %s, h-scroller %d\n", [NSStringFromRect([[chart contentBox] frame]) UTF8String], [chart hasHorizontalScroller]);
      Expect("a chart narrower than the viewport: the viewport's width, no horizontal scroller",
             fabs(NSWidth([[chart contentBox] frame]) - [chart contentSize].width) < 0.5 && ![chart hasHorizontalScroller]
             && NSMinX([clip bounds]) == 0);
      [cw close];
      err = nil;
      doc = [TRMarkupDocument documentWithString: @"<column><scroll horizontal=\"sideways\"/></column>" name: @"bad.trellis" error: &err];
      Expect("horizontal= other than auto or no is an error",
             doc != nil && [TRLoader loadDocument: doc owner: nil error: &err] == nil && [[err localizedDescription] rangeOfString: @"auto or no"].location != NSNotFound);
    }
  printf(gFail ? "SCROLLSUBCLASS FAIL\n" : "SCROLLSUBCLASS OK\n");
  return gFail ? 1 : 0;
}
