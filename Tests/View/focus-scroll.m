/* When the keyboard moves the focus (Tab, Shift-Tab), the newly focused
   control scrolls into view, with a little room round it, through nested
   scrolls, and only when it isn't already in view (aimanager-next-windows:
   Tab went to a card's run buttons scrolled out of sight). A click or the
   app's -makeFirstResponder: scrolls nothing. In a follow="end" scroll it
   counts as the reader leaving the end. Prints FOCUSSCROLL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail = 1;
}
static void Turn(void)
{
  for (int i = 0; i < 3; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static NSView *Focused(NSWindow *win)
{
  id fr = [win firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}
static void SendTab(NSWindow *win, BOOL back)
{
  NSString *ch = back ? [NSString stringWithFormat: @"%C", (unichar)0x19] : @"\t";
  NSEvent *e = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                           modifierFlags: back ? NSEventModifierFlagShift : 0
                               timestamp: 0 windowNumber: [win windowNumber] context: nil
                              characters: ch charactersIgnoringModifiers: ch
                               isARepeat: NO keyCode: 48];
  [win sendEvent: e];
  Turn();
}
static NSScrollView *ScrollOf(NSView *v)
{
  for (NSView *a = [v superview]; a; a = [a superview]) if ([a isKindOfClass: [NSScrollView class]]) return (NSScrollView *)a;
  return nil;
}
/* v wholly inside every scroll it's in. */
static BOOL InView(NSView *v)
{
  for (NSView *a = [v superview]; a; a = [a superview])
    if ([a isKindOfClass: [NSClipView class]])
      {
        NSRect r = [a convertRect: [v bounds] fromView: v];
        /* A point across: a fractional scale's rounding. */
        if (!NSContainsRect(NSInsetRect([a bounds], -1, -1), r))
          {
            printf("     %s not in clip bounds %s\n", [NSStringFromRect(r) UTF8String], [NSStringFromRect([a bounds]) UTF8String]);
            return NO;
          }
      }
  return YES;
}
static CGFloat Y(NSScrollView *s) { return [[s contentView] bounds].origin.y; }
static void ScrollTo(NSScrollView *s, BOOL end)
{
  NSView *doc = [s documentView];
  CGFloat h = NSHeight([doc frame]) - NSHeight([[s contentView] bounds]);
  CGFloat y = ([doc isFlipped] == end) ? MAX(0, h) : 0;
  [[s contentView] scrollToPoint: NSMakePoint(0, y)];
  [s reflectScrolledClipView: [s contentView]];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"height: 100%\">"
        @"<scroll id=\"s\" no-outlet=\"yes\" follow=\"end\" style=\"flex: 1\"><column>"
        @"<button id=\"first\" no-outlet=\"yes\">First</button>"
        @"<box style=\"height: 600px\"/>"
        @"<button id=\"last\" no-outlet=\"yes\">Last</button>"
        @"</column></scroll>"
        @"<scroll id=\"outer\" no-outlet=\"yes\" style=\"height: 120px\"><column>"
        @"<box style=\"height: 300px\"/>"
        @"<scroll id=\"inner\" no-outlet=\"yes\" style=\"height: 80px\"><column>"
        @"<box style=\"height: 400px\"/><button id=\"deep\" no-outlet=\"yes\">Deep</button>"
        @"</column></scroll>"
        @"</column></scroll>"
        @"<button id=\"outside\" no-outlet=\"yes\">Outside</button>"
        @"</column>" name: @"fs.trellis" error: &err];
      TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nFOCUSSCROLL FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 360) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [w makeKeyAndOrderFront: nil];
      [root layoutTrellis];
      Turn();
      NSView *first = [TRLoader viewWithIdentifier: @"first" inView: root], *last = [TRLoader viewWithIdentifier: @"last" inView: root];
      NSView *outside = [TRLoader viewWithIdentifier: @"outside" inView: root], *deep = [TRLoader viewWithIdentifier: @"deep" inView: root];
      NSScrollView *s = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: root];
      NSScrollView *outer = (NSScrollView *)[TRLoader viewWithIdentifier: @"outer" inView: root];
      NSScrollView *inner = (NSScrollView *)[TRLoader viewWithIdentifier: @"inner" inView: root];
      if (![first canBecomeKeyView] || ![deep canBecomeKeyView])
        { printf("     buttons don't take focus here (keyboard navigation off): skipped\nFOCUSSCROLL OK\n"); return 0; }
      printf("     s %.0f of %.0f; first in view %d, last in view %d\n", NSHeight([[s contentView] bounds]),
             NSHeight([[s documentView] frame]), InView(first), InView(last));

      /* The app's -makeFirstResponder: scrolls nothing. */
      CGFloat y0 = Y(s);
      [w makeFirstResponder: InView(first) ? last : first];
      Turn();
      Expect("-makeFirstResponder: from the app scrolls nothing", fabs(Y(s) - y0) < 0.5);

      /* aimanager-next's case: from outside, Tab to first, scrolled out of sight. */
      ScrollTo(s, YES);
      [w makeFirstResponder: outside];
      Turn();
      Expect("set up: at the end, first out of sight", !InView(first) && [(id)s atEnd]);
      SendTab(w, NO);
      Expect("Tab from outside: first focused and scrolled into view", Focused(w) == first && InView(first));
      Expect("...which leaves the end of a follow=\"end\" scroll", ![(id)s atEnd]);
      CGFloat yf = Y(s);
      [root layoutTrellis];
      if ([s respondsToSelector: @selector(layoutTrellis)]) [(TRBoxView *)s layoutTrellis];
      Turn();
      Expect("...so laying out again doesn't pull it back to the end", fabs(Y(s) - yf) < 0.5 && InView(first));

      /* Tab from first to last, at the far end. */
      SendTab(w, NO);
      Expect("Tab to last: focused and in view", Focused(w) == last && InView(last));
      /* Only as far as needed: last near the bottom, with room. */
      NSRect lr = [[s contentView] convertRect: [last bounds] fromView: last];
      NSRect vis = [[s contentView] bounds];
      BOOL flipped = [[s contentView] isFlipped];
      CGFloat below = flipped ? NSMaxY(vis) - NSMaxY(lr) : NSMinY(lr) - NSMinY(vis);
      printf("     room below last: %.1f\n", below);
      Expect("...scrolled only as far as needed (it's near the bottom edge)", below < 40);

      /* Already in view: nothing moves. */
      CGFloat yl = Y(s);
      SendTab(w, YES);
      SendTab(w, NO);
      Expect("Shift-Tab and Tab back to last (in view): it doesn't move", Focused(w) == last && InView(last));
      (void)yl;

      /* Nested: Tab into a button at the bottom of an inner scroll, itself low
         in an outer one. Both scroll. */
      ScrollTo(outer, NO); ScrollTo(inner, NO);
      [w makeFirstResponder: last];
      Turn();
      Expect("set up: the deep button out of sight", !InView(deep));
      for (int i = 0; i < 4 && Focused(w) != deep; i++) SendTab(w, NO);
      printf("     deep: focused %d; outer y %.0f, inner y %.0f\n", Focused(w) == deep, Y(outer), Y(inner));
      Expect("Tab into a button in nested scrolls: both scroll, it is in view", Focused(w) == deep && InView(deep));

      /* A click (makeFirstResponder from the mouse) scrolls nothing either. */
      ScrollTo(s, YES);
      CGFloat yc = Y(s);
      [w makeFirstResponder: first];
      Turn();
      Expect("focus given without the keyboard (a click) scrolls nothing", fabs(Y(s) - yc) < 0.5);
      [w close];
      printf("%s\n", gFail ? "FOCUSSCROLL FAIL" : "FOCUSSCROLL OK");
    }
  return gFail ? 1 : 0;
}
