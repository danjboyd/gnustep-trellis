/* A TRScrollBox subclass that resizes its content box after
   [super layoutContent] (a chart wider than the viewport, scrolled
   sideways) must not send the scroll box back into -layoutContent
   without end: the content box's resize asks its scroll view for a
   layout, which called the subclass again, whose resize asked again
   (Workforce's chart scroll box, a stack overflow on v0.13.0).
   Prints SCROLLSUBCLASS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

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
    }
  printf(gFail ? "SCROLLSUBCLASS FAIL\n" : "SCROLLSUBCLASS OK\n");
  return gFail ? 1 : 0;
}
