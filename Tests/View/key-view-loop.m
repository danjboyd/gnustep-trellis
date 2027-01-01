/* Headless check of the keyboard focus order: tabindex first, then
   document order, skipping tabindex="-1" and views hidden by a container
   query; scrolled content joins the loop. Views hidden with the hidden
   attribute or -setHidden:forSubview: leave the loop and come back when
   shown, and hiding the focused view moves focus on. Tab and Shift-Tab,
   sent as key events, walk through <split> panes (the split itself is a
   stop after its first pane) and a <segmented> control in order. Scrolls
   that change in one layout rebuild the loop once, not once each. Prints KEYVIEW OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static NSString *const kSpec =
  @"<column id=\"root\" class=\"page\">\n"
  @"  <field id=\"a\"/>\n"
  @"  <row><button id=\"b\" action=\"go:\">B</button><checkbox id=\"c\">C</checkbox></row>\n"
  @"  <field id=\"d\" tabindex=\"1\"/>\n"
  @"  <field id=\"e\" tabindex=\"-1\"/>\n"
  @"  <scroll class=\"sc\"><column id=\"sccol\"><field id=\"f\"/></column></scroll>\n"
  @"  <field id=\"g\" class=\"narrow\"/>\n"
  @"  <row id=\"grp\" hidden><field id=\"h\"/></row>\n"
  @"</column>\n"
  @"<style>\n"
  @"  .page { container-type: inline-size; gap: 4px; }\n"
  @"  .sc { flex: none; height: 40px; }\n"
  @"  @container (min-width: 400px) { .narrow { display: none; } }\n"
  @"</style>\n";

static NSString *const kTabSpec =
  @"<column>\n"
  @"  <field id=\"t1\" a11y-label=\"One\"/>\n"
  @"  <split id=\"sp\" class=\"sp\">\n"
  @"    <column class=\"left\"><field id=\"t2\" a11y-label=\"Two\"/></column>\n"
  @"    <column><segmented id=\"seg\" a11y-label=\"View\" items=\"A, B\"/><field id=\"t3\" a11y-label=\"Three\"/></column>\n"
  @"  </split>\n"
  @"  <field id=\"t4\" a11y-label=\"Four\"/>\n"
  @"</column>\n"
  @"<style> .sp { height: 120px; flex: none; } .left { width: 120px; } </style>\n";

/* Three roots: the page, a scroll in it, and a scroll in that. */
static NSString *const kNestedSpec =
  @"<column id=\"nroot\">\n"
  @"  <row id=\"r1\"><field id=\"n1\"/><field id=\"n2\"/></row>\n"
  @"  <scroll id=\"s1\" class=\"s1\"><column id=\"c1\"><field id=\"n3\"/><field id=\"n4\"/>\n"
  @"    <scroll id=\"s2\" class=\"s2\"><column id=\"c2\"><field id=\"n5\"/><field id=\"n6\"/></column></scroll>\n"
  @"  </column></scroll>\n"
  @"  <field id=\"n7\"/>\n"
  @"</column>\n"
  @"<style> .s1 { flex: none; height: 160px; } .s2 { flex: none; height: 60px; } </style>\n";

/* Rebuilds the outermost box was asked for (each walks the window). */
static int gWalks;
static __unsafe_unretained NSView *gOutermost;
static IMP gRebuild;
static void CountedRebuild(id self, SEL _cmd)
{
  if (self == gOutermost) gWalks++;
  ((void (*)(id, SEL))gRebuild)(self, _cmd);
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
}

static NSString *Loop(TRBoxView *box)
{
  NSMutableArray *ids = [NSMutableArray array];
  NSView *first = box.firstKeyView, *v = first;
  for (int i = 0; v != nil && i < 32; i++)
    {
      /* On GNUstep the chain wraps through a sentinel outside the tree. */
      if (![v isDescendantOf: box]) { v = [v nextKeyView]; if (v == first) break; continue; }
      [ids addObject: [v identifier] ?: @"?"];
      v = [v nextKeyView];
      if (v == first) break;
    }
  return [ids componentsJoinedByString: @","];
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"keyview.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (box == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      int ok = 1;
      struct { CGFloat w; const char *want; } cases[] = { { 500, "d,a,b,c,f" }, { 300, "d,a,b,c,f,g" } };
      for (int i = 0; i < 2; i++)
        {
          [box setFrame: NSMakeRect(0, 0, cases[i].w, 400)];
          [box layoutTrellis];
          NSString *got = Loop(box);
          printf("width %g: %s (want %s)\n", cases[i].w, [got UTF8String], cases[i].want);
          if (![got isEqualToString: [NSString stringWithUTF8String: cases[i].want]]) ok = 0;
        }

      /* hidden / -setHidden:forSubview:, in a window so focus can move. */
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 400)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [box setFrame: NSMakeRect(0, 0, 300, 400)];
      [win setContentView: box];
      [box layoutTrellis];
      NSView *grp = [TRLoader viewWithIdentifier: @"grp" inView: box];
      NSView *h = [TRLoader viewWithIdentifier: @"h" inView: box];
      NSView *g = [TRLoader viewWithIdentifier: @"g" inView: box];
      NSView *f = [TRLoader viewWithIdentifier: @"f" inView: box];
      NSView *c = [TRLoader viewWithIdentifier: @"c" inView: box];
      TRBoxView *sccol = (TRBoxView *)[TRLoader viewWithIdentifier: @"sccol" inView: box];
      TRBoxView *page = (TRBoxView *)[grp superview];
#define CHECK(label, cond) do { BOOL _c = (cond); printf("%s: %s\n", _c ? "ok" : "FAIL", label); if (!_c) ok = 0; } while (0)
      CHECK("hidden attribute keeps h out", [Loop(box) isEqualToString: @"d,a,b,c,f,g"]);
      [page setHidden: NO forSubview: grp];
      [box layoutTrellis];
      CHECK("shown again: h joins at its place", [Loop(box) isEqualToString: @"d,a,b,c,f,g,h"]);

      /* Hiding the focused view moves focus to the next one. */
      [win makeFirstResponder: g];
      NSView *fr = (NSView *)[win firstResponder];
      if ([fr isKindOfClass: [NSText class]]) fr = (NSView *)[(NSText *)fr delegate];
      CHECK("g has focus", fr == g);
      [page setHidden: YES forSubview: g];
      [box layoutTrellis];
      fr = (NSView *)[win firstResponder];
      if ([fr isKindOfClass: [NSText class]]) fr = (NSView *)[(NSText *)fr delegate];
      printf("after hiding g, focus is %s\n", [[fr identifier] ?: NSStringFromClass([fr class]) UTF8String]);
      CHECK("focus moved to h", fr == h);
      CHECK("g left the loop", [Loop(box) isEqualToString: @"d,a,b,c,f,h"]);

      /* Hiding a whole box with the focus inside it. */
      [page setHidden: YES forSubview: grp];
      [box layoutTrellis];
      fr = (NSView *)[win firstResponder];
      if ([fr isKindOfClass: [NSText class]]) fr = (NSView *)[(NSText *)fr delegate];
      printf("after hiding grp, focus is %s\n", [[fr identifier] ?: NSStringFromClass([fr class]) UTF8String]);
      CHECK("focus wrapped to d", [fr identifier] && [[fr identifier] isEqualToString: @"d"]);

      /* Scrolled content hiding its own child updates the outer loop. */
      [sccol setHidden: YES forSubview: f];
      [sccol layoutTrellis];
      CHECK("scrolled f left the loop", [Loop(box) isEqualToString: @"d,a,b,c"]);
      [sccol setHidden: NO forSubview: f];
      [sccol layoutTrellis];
      CHECK("scrolled f is back", [Loop(box) isEqualToString: @"d,a,b,c,f"]);
      (void)c;
      [win close];

      /* Tab through a split and a segmented control, with key events. */
      {
        TRMarkupDocument *td = [TRMarkupDocument documentWithString: kTabSpec name: @"tab.trellis" error: &err];
        TRBoxView *tb = td ? [TRLoader loadDocument: td owner: nil error: &err] : nil;
        if (tb == nil) { printf("tab spec failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 260)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tb setFrame: NSMakeRect(0, 0, 360, 260)];
        [tw setContentView: tb];
        [tw orderFront: nil];
        [tb layoutTrellis];
        /* Whether a segmented control takes focus is a system setting on
           macOS (keyboard navigation); expect what it says. */
        NSMutableArray *want = [NSMutableArray array];
        for (NSString *i in @[ @"t1", @"t2", @"sp", @"seg", @"t3", @"t4" ])
          if ([[TRLoader viewWithIdentifier: i inView: tb] canBecomeKeyView]) [want addObject: i];
        NSString *fwd = [[want arrayByAddingObject: want[0]] componentsJoinedByString: @","];
        NSString *back = [[[[want reverseObjectEnumerator] allObjects] arrayByAddingObject: want[[want count] - 1]]
                           componentsJoinedByString: @","];
        [tw makeFirstResponder: [TRLoader viewWithIdentifier: want[0] inView: tb]];
        NSMutableArray *got = [NSMutableArray arrayWithObject: [Focused(tw) identifier] ?: @"?"];
        for (NSUInteger i = 0; i < [want count]; i++)
          { SendTab(tw, NO); [got addObject: [Focused(tw) identifier] ?: @"?"]; }
        NSString *gotFwd = [got componentsJoinedByString: @","];
        printf("Tab: %s (want %s)\n", [gotFwd UTF8String], [fwd UTF8String]);
        CHECK("Tab walks split panes and segmented in order", [gotFwd isEqualToString: fwd]);
        [tw makeFirstResponder: [TRLoader viewWithIdentifier: [want lastObject] inView: tb]];
        got = [NSMutableArray arrayWithObject: [Focused(tw) identifier] ?: @"?"];
        for (NSUInteger i = 0; i < [want count]; i++)
          { SendTab(tw, YES); [got addObject: [Focused(tw) identifier] ?: @"?"]; }
        NSString *gotBack = [got componentsJoinedByString: @","];
        printf("Shift-Tab: %s (want %s)\n", [gotBack UTF8String], [back UTF8String]);
        CHECK("Shift-Tab walks back", [gotBack isEqualToString: back]);
        [tw close];
      }

      /* One layout, three roots that changed: the loop is rebuilt once. */
      {
        Method m = class_getInstanceMethod([TRBoxView class], @selector(recalculateTrellisKeyViewLoop));
        gRebuild = method_setImplementation(m, (IMP)CountedRebuild);
        TRMarkupDocument *nd = [TRMarkupDocument documentWithString: kNestedSpec name: @"nested.trellis" error: &err];
        TRBoxView *nb = nd ? [TRLoader loadDocument: nd owner: nil error: &err] : nil;
        if (nb == nil) { printf("nested spec failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *nw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 400)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [nw setReleasedWhenClosed: NO];
        [nb setFrame: NSMakeRect(0, 0, 360, 400)];
        [nw setContentView: nb];
        [nb layoutTrellis];
        [nw orderFront: nil];   /* straight after a nested layout, with no run loop turn */
        CHECK("shown right after a nested layout: every field, in order", [Loop(nb) isEqualToString: @"n1,n2,n3,n4,n5,n6,n7"]);
        NSView *(^at)(NSString *) = ^(NSString *i) { return [TRLoader viewWithIdentifier: i inView: nb]; };
        void (^hide)(NSString *, BOOL) = ^(NSString *i, BOOL yn) { [(TRBoxView *)[at(i) superview] setHidden: yn forSubview: at(i)]; };
        gOutermost = nb;
        gWalks = 0;
        for (NSString *i in @[ @"n2", @"n4", @"n6" ]) hide(i, YES);
        [nb layoutTrellis];
        printf("one hidden in each of three roots: %d rebuild(s), %s\n", gWalks, [Loop(nb) UTF8String]);
        CHECK("three roots changed in one layout: one rebuild", gWalks == 1);
        CHECK("...without the views they hid", [Loop(nb) isEqualToString: @"n1,n3,n5,n7"]);
        hide(@"s2", YES);
        [nb layoutTrellis];
        CHECK("a hidden scroll leaves nothing behind", [Loop(nb) isEqualToString: @"n1,n3,n7"] && [at(@"n5") nextKeyView] == nil);
        hide(@"s2", NO);
        for (NSString *i in @[ @"n2", @"n4", @"n6" ]) hide(i, NO);
        [nb layoutTrellis];
        CHECK("all shown again, in order", [Loop(nb) isEqualToString: @"n1,n2,n3,n4,n5,n6,n7"]);
        gWalks = 0;
        hide(@"n6", YES);
        [(TRBoxView *)at(@"c2") layoutTrellis];
        printf("the inner scroll alone: %d rebuild(s), %s\n", gWalks, [Loop(nb) UTF8String]);
        CHECK("scrolled content laid out alone rebuilds the loop at once", gWalks >= 1 && [Loop(nb) isEqualToString: @"n1,n2,n3,n4,n5,n7"]);
        [nw close];
        gOutermost = nil;
      }

      printf(ok ? "KEYVIEW OK\n" : "KEYVIEW FAIL\n");
      return ok ? 0 : 1;
    }
}
