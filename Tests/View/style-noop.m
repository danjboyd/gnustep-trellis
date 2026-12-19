/* Setting a style a box or subview already has does nothing: no layout,
   no repaint (Mail set the same inline styles on every layout pass, and
   each set asked for another pass, which looked like a hang). A real
   change still applies, lays out and repaints, also while a layout is
   pending, and a :hover box (styles with conditions) gets the same
   treatment. Prints STYLENOOP OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"

@interface TRBoxView (Pending)
- (BOOL)layoutPending;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static long gAsks;
static IMP gAskIMP;
static void AskHook(id self, SEL _cmd, NSRect r)
{
  gAsks++;
  ((void (*)(id, SEL, NSRect))gAskIMP)(self, _cmd, r);
}

static void Settle(NSWindow *w, TRBoxView *root)
{
  [root layoutTrellisIfNeeded];
  [w displayIfNeeded];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Method m = class_getInstanceMethod([NSView class], @selector(setNeedsDisplayInRect:));
      gAskIMP = method_setImplementation(m, (IMP)AskHook);

      NSError *err = nil;
      NSString *src =
        @"<column id=\"root\"><box id=\"card\" style=\"padding: 4px\"><label id=\"name\">Name</label></box>"
        @"<box id=\"hov\" class=\"h\"><label>Hover</label></box></column>"
        @"<style>.h:hover { background-color: #eeeeee }</style>";
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"n.trellis" error: &err]
                                         owner: nil error: &err];
      if (root == nil) { printf("FAIL load: %s\n", [[err description] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      [root setFrame: [[w contentView] bounds]];
      [[w contentView] addSubview: root];
      [w orderFront: nil];
      TRBoxView *card = (TRBoxView *)[TRLoader viewWithIdentifier: @"card" inView: root];
      TRBoxView *hov = (TRBoxView *)[TRLoader viewWithIdentifier: @"hov" inView: root];
      NSView *name = [TRLoader viewWithIdentifier: @"name" inView: root];
      Settle(w, root);

      /* The box's own style. */
      [card setStyleDeclarations: @"background-color: #ff0000; padding: 6px"];
      Settle(w, root);
      gAsks = 0;
      [card setStyleDeclarations: @"background-color: #ff0000; padding: 6px"];
      Expect("the same style again asks for no layout", ![card layoutPending] && ![root layoutPending]);
      Expect("the same style again asks for no repaint", gAsks == 0);

      [card setStyleDeclarations: @"padding: 9px"];
      Expect("a new padding asks for a layout", [card layoutPending] || [root layoutPending]);
      Settle(w, root);
      Expect("and gets it", fabs(NSMinX([name frame]) - 9) < 0.5);
      gAsks = 0;
      [card setStyleDeclarations: @"background-color: #0000ff"];
      Expect("a new colour asks for a repaint", gAsks > 0);
      Settle(w, root);

      /* While a layout is pending (Mail sets its styles from its layout
         pass): the same style adds nothing. */
      [root setNeedsTrellisLayout];
      gAsks = 0;
      [card setStyleDeclarations: @"background-color: #0000ff; padding: 9px"];
      Expect("with a layout pending, the same style asks for no repaint", gAsks == 0);
      Settle(w, root);

      /* A subview's style. */
      [card setStyleDeclarations: @"color: #00aa00" forSubview: name];
      Settle(w, root);
      gAsks = 0;
      [card setStyleDeclarations: @"color: #00aa00" forSubview: name];
      Expect("a subview's same style asks for no layout or repaint", gAsks == 0 && ![card layoutPending]);
      [card setStyleDeclarations: @"margin-left: 3px" forSubview: name];
      Settle(w, root);
      Expect("a subview's new margin applies", fabs(NSMinX([name frame]) - 12) < 0.5);

      /* A box with :hover rules (conditions). */
      [hov setStyleDeclarations: @"padding: 2px"];
      Settle(w, root);
      gAsks = 0;
      [hov setStyleDeclarations: @"padding: 2px"];
      Expect("a :hover box's same style asks for no layout or repaint", gAsks == 0 && ![hov layoutPending] && ![root layoutPending]);
      [hov setStyleDeclarations: @"padding: 5px"];
      Settle(w, root);
      NSView *hl = [[hov subviews] firstObject];
      Expect("a :hover box's new padding applies", fabs(NSMinX([hl frame]) - 5) < 0.5);

      printf(gFail ? "STYLENOOP FAIL\n" : "STYLENOOP OK\n");
    }
  return gFail ? 1 : 0;
}
