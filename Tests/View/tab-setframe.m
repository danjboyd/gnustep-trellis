/* TRTabView sized by -setFrame: (as a TRBoxView sizes its children).
   On GNUstep -setFrame: doesn't go through -setFrameSize:, and a tab view
   made with NSZeroRect (as its header shows) was never laid out: strip 0
   wide, content and the tab's view 0x0, a scrolled view's scroll lost
   (feff67c5, #14474).
   Z1 made with NSZeroRect (as the header's example), a scroll view
      scrolled to 500 added before the tab view has a size: its frame, the
      clip and the strip and content frames are printed;
   Z2 the tab view sized with -setFrame: to 600x400 (no -setFrameSize:):
      the strip is 600 wide, the content has a size, the view fills the
      content, and its scroll is still 500;
   Z3 resized live with -setFrame: to 380x300: strip, content and view
      follow; scroll kept;
   Z4 the same tab view inside a TRBoxView (flex-grow), the window resized:
      strip and content follow the box's layout.
   Prints TABSETFRAME OK, or FAIL lines saying which. */
#import <AppKit/AppKit.h>
#import "TRTabView.h"
#import "TRBoxView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); fflush(stdout); if (!ok) gFail++; }
static void Pump(void)
{
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
    [NSApp sendEvent: e];
}
static NSScrollView *Chat(NSTextView **out)
{
  NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
  [sv setHasVerticalScroller: YES];
  NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 380, 300)];
  [tv setVerticallyResizable: YES];
  [tv setAutoresizingMask: NSViewWidthSizable];
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < 200; i++) [s appendFormat: @"Draft line %d: made-up text.\n", i];
  [tv setString: s];
  [sv setDocumentView: tv];
  if (out) *out = tv;
  return sv;
}
static CGFloat Y(NSScrollView *sv) { return NSMinY([[sv contentView] bounds]); }
static void Dump(const char *step, TRTabView *t, NSScrollView *sv)
{
  printf("     %s: tab view %s; strip %s; content %s; view %s; clip y %.1f; doc %s\n", step,
         [NSStringFromRect([t frame]) UTF8String], [NSStringFromRect([[t tabStrip] frame]) UTF8String],
         [NSStringFromRect([[t contentView] frame]) UTF8String], [NSStringFromRect([sv frame]) UTF8String], Y(sv),
         [NSStringFromSize([[sv documentView] frame].size) UTF8String]);
  fflush(stdout);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 700, 500) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 700, 500)];
      [w setContentView: root];
      [w orderFront: nil];

      /* Z1 */
      NSScrollView *sv = Chat(NULL);
      [root addSubview: sv];
      Pump();
      [[sv contentView] scrollToPoint: NSMakePoint(0, 500)];
      [sv reflectScrolledClipView: [sv contentView]];
      [sv removeFromSuperview];
      printf("     Z1 chat scrolled before attaching: clip y %.1f\n", Y(sv));
      Expect("Z1 pre: the chat is scrolled to 500 before it is attached", fabs(Y(sv) - 500) < 1);
      TRTabView *t = [[TRTabView alloc] initWithFrame: NSZeroRect];
      [root addSubview: t];
      [t addTabWithIdentifier: @"a" title: @"Parser" view: sv closable: YES];
      Pump();
      Dump("Z1 attached to an unsized tab view", t, sv);
      Expect("Z1: attaching to an unsized tab view keeps the chat's scroll (500)", fabs(Y(sv) - 500) < 1);

      /* Z2 */
      [t setFrame: NSMakeRect(0, 0, 600, 400)];
      Pump();
      Dump("Z2 after -setFrame: 600x400", t, sv);
      Expect("Z2: -setFrame: lays out the strip (600 wide)", fabs(NSWidth([[t tabStrip] frame]) - 600) < 1);
      Expect("Z2: the content has a size", NSWidth([[t contentView] frame]) >= 1 && NSHeight([[t contentView] frame]) >= 1);
      Expect("Z2: the chat fills the content, and neither is empty",
             !NSIsEmptyRect([[t contentView] bounds]) && !NSIsEmptyRect([sv frame]) && NSEqualRects([sv frame], [[t contentView] bounds]));
      Expect("Z2: the chat's scroll is still 500", fabs(Y(sv) - 500) < 1);

      /* Z3 */
      [t setFrame: NSMakeRect(0, 0, 380, 300)];
      Pump();
      Dump("Z3 after -setFrame: 380x300", t, sv);
      Expect("Z3: the strip follows a live -setFrame: (380 wide)", fabs(NSWidth([[t tabStrip] frame]) - 380) < 1);
      Expect("Z3: the chat fills the content, and neither is empty",
             !NSIsEmptyRect([[t contentView] bounds]) && !NSIsEmptyRect([sv frame]) && NSEqualRects([sv frame], [[t contentView] bounds]));
      Expect("Z3: the chat's scroll is kept", fabs(Y(sv) - 500) < 1);

      /* Z4 */
      [t removeFromSuperview];
      TRBoxView *box = [TRBoxView boxWithStyle: @"display: flex; flex-direction: column"];
      [box setFrame: [root bounds]];
      [box setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [root addSubview: box];
      [box addSubview: t style: @"flex-grow: 1"];
      [box layoutTrellis];
      Pump();
      Dump("Z4 in a box, 700 wide", t, sv);
      BOOL z4a = fabs(NSWidth([[t tabStrip] frame]) - NSWidth([t frame])) < 1 && NSWidth([t frame]) > 600;
      [w setContentSize: NSMakeSize(500, 400)];
      [box setFrame: [[w contentView] bounds]];
      [box layoutTrellis];
      Pump();
      Dump("Z4 window 500 wide", t, sv);
      Expect("Z4: inside a box the strip spans the tab view, before and after a resize",
             z4a && fabs(NSWidth([[t tabStrip] frame]) - NSWidth([t frame])) < 1 && NSWidth([t frame]) < 520);
      Expect("Z4: after the resize the chat fills a non-empty content, still scrolled to 500",
             !NSIsEmptyRect([sv frame]) && NSEqualRects([sv frame], [[t contentView] bounds]) && fabs(Y(sv) - 500) < 1);

      [w close];
      printf("%s\n", gFail ? "TABSETFRAME FAIL" : "TABSETFRAME OK");
    }
  return gFail ? 1 : 0;
}
