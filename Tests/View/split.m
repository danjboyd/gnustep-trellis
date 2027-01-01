/* <split> (headless): panes sized from their CSS (starting size, limits,
   flex-grow on resize), divider positions set in code and clamped, kept
   across loads with autosave=, stacked panes, the Tab loop through the
   panes, hidden panes (markup and code: their space goes to the others,
   they come back at their size, focus moves out), panes that follow a
   container query on their width until the user drags (and fill the
   frame the split gives them), and load errors.
   Prints SPLIT OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRInspect.h"
#import "TRSplitView.h"

static NSString *const kSpec =
  @"<column>\n"
  @"  <split id=\"main\" autosave=\"split-test\">\n"
  @"    <column id=\"side\" class=\"side\"><button id=\"b1\">One</button></column>\n"
  @"    <column id=\"body\" class=\"body\"><button id=\"b2\">Two</button>\n"
  @"      <split id=\"stack\" direction=\"column\">\n"
  @"        <box id=\"top\" class=\"top\"><label>Top</label></box>\n"
  @"        <box id=\"bottom\"><button id=\"b3\">Three</button></box>\n"
  @"      </split>\n"
  @"    </column>\n"
  @"  </split>\n"
  @"</column>\n"
  @"<style>\n"
  @"  .side { width: 200px; min-width: 120px; max-width: 300px; padding: 8px; }\n"
  @"  .body { flex-grow: 1; }\n"
  @"  .top { height: 100px; min-height: 60px; }\n"
  @"</style>\n";

static NSString *const kHideSpec =
  @"<column>\n"
  @"  <split id=\"hs\">\n"
  @"    <column id=\"nav\" class=\"nav\"><field id=\"navf\" a11y-label=\"Search\"/></column>\n"
  @"    <column id=\"content\" class=\"content\"><field id=\"cf\" a11y-label=\"Body\"/></column>\n"
  @"    <column id=\"insp\" class=\"insp\" hidden><field id=\"inf\" a11y-label=\"Inspector\"/></column>\n"
  @"  </split>\n"
  @"</column>\n"
  @"<style> .nav { width: 200px; } .content { flex-grow: 1; } .insp { width: 180px; } </style>\n";

/* Mail AI's case: the list pane is 430 px, 360 px below 1000. */
static NSString *const kQuerySpec =
  @"<column class=\"root\">\n"
  @"  <split id=\"qs\" class=\"body\">\n"
  @"    <column id=\"list\" class=\"listpane\"><label id=\"ll\">Threads</label></column>\n"
  @"    <column id=\"read\" class=\"reading\"><label>Reading pane</label></column>\n"
  @"  </split>\n"
  @"</column>\n"
  @"<style>\n"
  @"  .root { container-type: inline-size; }\n"
  @"  .body { flex: 1; }\n"
  @"  .listpane { width: 430px; min-width: 300px; max-width: 560px; flex: none; }\n"
  @"  .reading { flex: 1; }\n"
  @"  @container (max-width: 999px) { .listpane { width: 360px; } }\n"
  @"</style>\n";

/* The list pane's width and its label's after laying out at `first` and
   then resizing the window to `w` (first == w: a fresh layout). */
static void QueryWidths(double first, double w, CGFloat *pane, CGFloat *label, TRBoxView **keep, NSWindow **kwin)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kQuerySpec name: @"q.trellis" error: NULL];
  TRBoxView *root = [TRLoader loadDocument: doc owner: nil error: NULL];
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, first, 400)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: root];
  [root setFrame: NSMakeRect(0, 0, first, 400)];
  [root layoutTrellis];
  if (first != w)
    {
      [win setContentSize: NSMakeSize(w, 400)];
      [root layoutTrellis];
    }
  *pane = NSWidth([[TRLoader viewWithIdentifier: @"list" inView: root] frame]);
  *label = NSWidth([[TRLoader viewWithIdentifier: @"ll" inView: root] frame]);
  if (keep) { *keep = root; *kwin = win; }
  else { [win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]]; [win close]; }
}

static NSView *Focused(NSWindow *win)
{
  id fr = [win firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

@interface Owner : NSObject
{
@public
  int dragged;
}
- (void)splitMoved:(id)sender;
@end
@implementation Owner
- (void)splitMoved:(id)sender { dragged++; }
@end

static NSEvent *Mouse(NSEventType type, NSWindow *win, NSPoint p)
{
  return [NSEvent mouseEventWithType: type location: p modifierFlags: 0 timestamp: 0
                        windowNumber: [win windowNumber] context: nil eventNumber: 0
                          clickCount: 1 pressure: 1];
}

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: window (base) coordinates are device pixels at
   a GNUstep scale factor (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

static TRBoxView *Load(NSString *spec, NSError **err)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"split.trellis" error: err];
  return doc ? [TRLoader loadDocument: doc owner: nil error: err] : nil;
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      NSString *key = @"TRSplitView Panes split-test";
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: key];
      NSError *err = nil;
      TRBoxView *root = Load(kSpec, &err);
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 400)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 800, 400)];
      [root layoutTrellis];
      TRSplitView *split = (TRSplitView *)[TRLoader viewWithIdentifier: @"main" inView: root];
      TRBoxView *side = (TRBoxView *)[TRLoader viewWithIdentifier: @"side" inView: root];
      NSView *body = [TRLoader viewWithIdentifier: @"body" inView: root];
      CGFloat thick = [split dividerThickness];
      Expect("<split> is a TRSplitView", [split isKindOfClass: [TRSplitView class]]);
      Expect("the split fills its column", NSWidth([split frame]) == 800 && NSHeight([split frame]) == 400);
      printf("     side %.0f, body %.0f, divider %.0f\n", NSWidth([side frame]), NSWidth([body frame]), thick);
      Expect("a pane's width is its starting size", NSWidth([side frame]) == 200);
      Expect("the other pane takes the rest", fabs(NSWidth([body frame]) - (800 - 200 - thick)) < 1);
      Expect("panes fill the split's height", NSHeight([side frame]) == 400);
      NSView *b1 = [TRLoader viewWithIdentifier: @"b1" inView: root];
      Expect("a pane lays out its content at the split's size (padding 8)",
             fabs(NSWidth([b1 frame]) - (200 - 16)) < 1);
      Expect("dividerPositions", [[split dividerPositions] isEqual: @[@200]]);

      [root setFrame: NSMakeRect(0, 0, 1000, 400)];
      [root layoutTrellis];
      Expect("growing the split grows the flex-grow pane only",
             NSWidth([side frame]) == 200 && fabs(NSWidth([body frame]) - (1000 - 200 - thick)) < 1);

      [split setDividerPositions: @[@50]];
      Expect("a divider can't go below the pane's min-width", NSWidth([side frame]) == 120);
      [split setDividerPositions: @[@600]];
      Expect("nor above its max-width", NSWidth([side frame]) == 300);
      [split setDividerPositions: @[@250]];
      Expect("setDividerPositions: moves it", TestIs(NSWidth([side frame]), 250)
             && TestIs(NSWidth([b1 frame]), 250 - 16));
      Expect("drag limits come from min/max",
             [split splitView: split constrainSplitPosition: 10 ofSubviewAt: 0] == 120
             && [split splitView: split constrainSplitPosition: 900 ofSubviewAt: 0] == 300);
      NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey: key];
      Expect("autosave stores the pane sizes", [saved count] == 2 && [saved[0] intValue] == 250);

      /* A real drag: down on the divider, drag far left, up. The drag
         stops at min-width; the result is saved and the action sent. */
      {
        Owner *owner = [Owner new];
        split.target = owner;
        split.action = @selector(splitMoved:);
        [win orderFront: nil];
        [root display];
        CGFloat divX = NSMaxX([side frame]) + thick / 2;
        NSPoint at = [split convertPoint: NSMakePoint(divX, 200) toView: nil];
        NSPoint to = NSMakePoint(at.x - 200 * K(win), at.y);
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, win, to) atStart: NO];
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, win, to) atStart: NO];
        [split mouseDown: Mouse(NSEventTypeLeftMouseDown, win, at)];
        printf("     after drag: side %.0f\n", NSWidth([side frame]));
        Expect("dragging the divider stops at the pane's min-width", NSWidth([side frame]) == 120);
        Expect("the drag sends the split's action", owner->dragged == 1);
        Expect("the drag is saved", [[[NSUserDefaults standardUserDefaults] arrayForKey: key][0] intValue] == 120);
        [root setFrame: NSMakeRect(0, 0, 1100, 400)];
        [root layoutTrellis];
        Expect("after a drag, resizing keeps the dragged size", NSWidth([side frame]) == 120);
        [split setDividerPositions: @[@250]];
      }

      /* Stacked panes. */
      TRSplitView *stack = (TRSplitView *)[TRLoader viewWithIdentifier: @"stack" inView: root];
      NSView *top = [TRLoader viewWithIdentifier: @"top" inView: root];
      NSView *bottom = [TRLoader viewWithIdentifier: @"bottom" inView: root];
      printf("     stack %.0fx%.0f, top %.0f, bottom %.0f at y %.0f\n", NSWidth([stack frame]), NSHeight([stack frame]),
             NSHeight([top frame]), NSHeight([bottom frame]), NSMinY([bottom frame]));
      Expect("direction=column stacks the panes (first on top)",
             NSHeight([top frame]) == 100 && NSMinY([top frame]) == 0
             && NSMinY([bottom frame]) >= 100 && NSWidth([top frame]) == NSWidth([stack frame]));
      Expect("the stacked split fills the rest of its column", NSHeight([stack frame]) > 300);

      /* Tab goes through the panes in order. */
      NSView *b2 = [TRLoader viewWithIdentifier: @"b2" inView: root];
      NSView *b3 = [TRLoader viewWithIdentifier: @"b3" inView: root];
      [root recalculateTrellisKeyViewLoop];
      TRSplitView *mainSplit = (TRSplitView *)[TRLoader viewWithIdentifier: @"main" inView: root];
      Expect("key loop: b1 -> main split -> b2 -> stack split -> b3",
             root.firstKeyView == b1 && [b1 nextKeyView] == mainSplit && [mainSplit nextKeyView] == b2
             && [b2 nextKeyView] == stack && [stack nextKeyView] == b3);

      /* A second load restores the saved position. */
      TRBoxView *root2 = Load(kSpec, &err);
      [root2 setFrame: NSMakeRect(0, 0, 800, 400)];
      [root2 layoutTrellis];
      NSView *side2 = [TRLoader viewWithIdentifier: @"side" inView: root2];
      Expect("autosave restores the pane sizes on the next load", NSWidth([side2 frame]) == 250);

      /* Hidden panes. */
      {
        TRBoxView *hr = Load(kHideSpec, &err);
        if (hr == nil) { printf("hide spec: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *hw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 300)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [hw setReleasedWhenClosed: NO];
        [hr setFrame: NSMakeRect(0, 0, 800, 300)];
        [hw setContentView: hr];
        [hr layoutTrellis];
        TRSplitView *hs = (TRSplitView *)[TRLoader viewWithIdentifier: @"hs" inView: hr];
        NSView *nav = [TRLoader viewWithIdentifier: @"nav" inView: hr];
        NSView *content = [TRLoader viewWithIdentifier: @"content" inView: hr];
        NSView *insp = [[hs panes] lastObject];
        CGFloat thick = [hs dividerThickness];
        Expect("hidden pane: three panes, two on screen", [[hs panes] count] == 3 && [[hs subviews] count] == 2);
        Expect("isPaneHidden", [hs isPaneHidden: insp] && ![hs isPaneHidden: nav]);
        Expect("hidden pane: one divider", [[hs dividerPositions] count] == 1);
        printf("     nav %.0f, content %.0f\n", NSWidth([nav frame]), NSWidth([content frame]));
        Expect("hidden pane: the others fill the split",
               NSWidth([nav frame]) == 200 && NSWidth([content frame]) == 800 - 200 - thick);
        [hr recalculateTrellisKeyViewLoop];
        NSView *navf = [TRLoader viewWithIdentifier: @"navf" inView: hr];
        NSView *cf = [TRLoader viewWithIdentifier: @"cf" inView: hr];
        Expect("hidden pane: out of the key loop", hr.firstKeyView == navf && [cf nextKeyView] != [insp subviews].firstObject);

        [hs setHidden: NO forPane: insp];
        [hr layoutTrellis];
        printf("     shown: nav %.0f, content %.0f, insp %.0f at %.0f\n", NSWidth([nav frame]),
               NSWidth([content frame]), NSWidth([insp frame]), NSMinX([insp frame]));
        Expect("shown: last again, at its starting size",
               [[hs subviews] lastObject] == insp && NSWidth([insp frame]) == 180 && NSWidth([nav frame]) == 200
               && NSMaxX([insp frame]) == 800);
        NSView *inf = [TRLoader viewWithIdentifier: @"inf" inView: hr];
        Expect("shown: back in the key loop", [cf nextKeyView] == inf);

        [hs setDividerPositions: @[ @150, @600 ]];
        CGFloat inspW = NSWidth([insp frame]);
        [hs setHidden: YES forPane: insp];
        printf("     hidden after sizing: nav %.0f, content %.0f\n", NSWidth([nav frame]), NSWidth([content frame]));
        Expect("hiding gives its space to the others", NSWidth([nav frame]) == 150
               && NSWidth([content frame]) == 800 - 150 - thick);
        [hs setHidden: NO forPane: insp];
        printf("     shown after sizing: nav %.0f, content %.0f, insp %.0f (was %.0f)\n", NSWidth([nav frame]),
               NSWidth([content frame]), NSWidth([insp frame]), inspW);
        Expect("shown again at the size it had", NSWidth([insp frame]) == inspW && NSWidth([nav frame]) == 150);

        /* Focus in a pane being hidden moves out of it. */
        [hw makeFirstResponder: navf];
        Expect("nav field has focus", Focused(hw) == navf);
        [hs setHidden: YES forPane: nav];
        [hr layoutTrellis];
        printf("     focus after hiding nav: %s\n", [[Focused(hw) identifier] ?: @"(none)" UTF8String]);
        Expect("focus moved to the next pane", Focused(hw) == cf);
        Expect("first pane hidden: content starts at 0", NSMinX([content frame]) == 0);
        [hs setHidden: NO forPane: nav];
        Expect("first pane shown: first again", [[hs subviews] firstObject] == nav && NSWidth([nav frame]) == 150);
        [hw close];
      }
      /* Keyboard: arrows move the divider, Option for 1pt, Home/End to
         the limits, [ and ] pick the divider. */
      {
        TRBoxView *kr = Load(@"<column><split id=\"ks\" class=\"ks\"><box class=\"a\"/><box/><box class=\"c\"/></split></column>"
                             @"<style> .a { width: 200px; min-width: 100px; max-width: 300px; } .c { width: 150px; } </style>", &err);
        NSWindow *kw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [kw setReleasedWhenClosed: NO];
        [kr setFrame: NSMakeRect(0, 0, 800, 200)];
        [kw setContentView: kr];
        [kw orderFront: nil];
        [kr layoutTrellis];
        TRSplitView *ks = (TRSplitView *)[TRLoader viewWithIdentifier: @"ks" inView: kr];
        BOOL focusable = [ks acceptsFirstResponder];
        if (focusable) [kw makeFirstResponder: ks];
        printf("     split takes focus: %s\n", focusable ? "yes" : "no (macOS, full keyboard access off)");
        if (focusable) Expect("the split has focus", [kw firstResponder] == ks);
        void (^key)(unichar, NSEventModifierFlags) = ^(unichar c, NSEventModifierFlags mods) {
          NSString *s = [NSString stringWithCharacters: &c length: 1];
          NSEvent *e = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: mods
                                       timestamp: 0 windowNumber: [kw windowNumber] context: nil
                                      characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0];
          [kw sendEvent: e];
        };
        if (!focusable) printf("     SKIP keyboard checks: the split isn't a Tab stop here\n");
        else {
        CGFloat d0 = [[ks dividerPositions][0] doubleValue];
        key(NSRightArrowFunctionKey, 0);
        Expect("Right moves the divider 10pt", [[ks dividerPositions][0] doubleValue] == d0 + 10);
        key(NSLeftArrowFunctionKey, NSEventModifierFlagOption);
        Expect("Option-Left moves it 1pt", [[ks dividerPositions][0] doubleValue] == d0 + 9);
        key(NSHomeFunctionKey, 0);
        Expect("Home: the first pane's minimum", [[ks dividerPositions][0] doubleValue] == 100);
        key(NSEndFunctionKey, 0);
        Expect("End: the first pane's maximum", [[ks dividerPositions][0] doubleValue] == 300);
        CGFloat d1 = [[ks dividerPositions][1] doubleValue];
        key(']', 0);
        key(NSLeftArrowFunctionKey, 0);
        printf("     second divider %.0f -> %.0f, first %.0f\n", d1, [[ks dividerPositions][1] doubleValue],
               [[ks dividerPositions][0] doubleValue]);
        Expect("] then Left moves the second divider", [[ks dividerPositions][1] doubleValue] == d1 - 10
               && [[ks dividerPositions][0] doubleValue] == 300);
        /* A key that comes up the responder chain from a pane's content
           (the split isn't first responder) leaves the divider alone
           (Workforce: Home in a read-only transcript moved it). */
        [kw makeFirstResponder: nil];
        NSArray *d2 = [ks dividerPositions];
        unichar home = NSHomeFunctionKey;
        NSString *hs = [NSString stringWithCharacters: &home length: 1];
        [ks keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                     timestamp: 0 windowNumber: [kw windowNumber] context: nil
                                    characters: hs charactersIgnoringModifiers: hs isARepeat: NO keyCode: 0]];
        Expect("Home bubbling up from a pane doesn't move the divider", [[ks dividerPositions] isEqual: d2]);
#ifdef GNUSTEP
        /* A divider drag doesn't make the split first responder. */
        {
          NSRect f0 = [[[ks subviews] firstObject] frame];
          NSRect dr = [ks convertRect: NSMakeRect(NSMaxX(f0), 0, [ks dividerThickness], NSHeight([ks bounds])) toView: nil];
          NSPoint at = NSMakePoint(NSMidX(dr), NSMidY(dr));
          NSEvent *(^mouse)(NSEventType) = ^(NSEventType t) {
            return [NSEvent mouseEventWithType: t location: at modifierFlags: 0 timestamp: 0
                                  windowNumber: [kw windowNumber] context: nil eventNumber: 0
                                    clickCount: 1 pressure: 1];
          };
          /* Through the event queue, as a real click comes (it sets
             NSApp's current event). */
          [NSApp postEvent: mouse(NSEventTypeLeftMouseDown) atStart: NO];
          [NSApp postEvent: mouse(NSEventTypeLeftMouseUp) atStart: NO];
          NSEvent *down = [NSApp nextEventMatchingMask: NSLeftMouseDownMask untilDate: [NSDate distantPast]
                                                inMode: NSDefaultRunLoopMode dequeue: YES];
          if (down != nil) [kw sendEvent: down];
          printf("     after a divider click the first responder is %s\n",
                 [[[kw firstResponder] className] UTF8String]);
          Expect("a divider click doesn't focus the split", [kw firstResponder] != ks);
        }
#endif
        }
        /* Disabled: no keyboard moves, no focus. */
        ks.enabled = NO;
        CGFloat before = [[ks dividerPositions][1] doubleValue];
        [ks keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                     timestamp: 0 windowNumber: [kw windowNumber] context: nil
                                    characters: @"[" charactersIgnoringModifiers: @"[" isARepeat: NO keyCode: 0]];
        key(NSLeftArrowFunctionKey, 0);
        Expect("disabled split: keys don't move it, no focus",
               [[ks dividerPositions][1] doubleValue] == before && ![ks acceptsFirstResponder]);
        [kw close];
      }
      /* End goes as far as leaves the panes after it their minimums
         (Workforce's drawer: End squeezed the top pane instead). */
      {
        TRBoxView *er = Load(@"<column><split id=\"es\" direction=\"column\" class=\"es\"><box class=\"top\"/><box class=\"drawer\"/></split></column>"
                             @"<style> .es { flex: 1; } .top { min-height: 100px; } .drawer { height: 150px; min-height: 80px; } </style>", &err);
        if (er == nil) { printf("end spec: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *ew = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 500)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [ew setReleasedWhenClosed: NO];
        [er setFrame: NSMakeRect(0, 0, 400, 500)];
        [ew setContentView: er];
        [er layoutTrellis];
        TRSplitView *es = (TRSplitView *)[TRLoader viewWithIdentifier: @"es" inView: er];
        CGFloat len = NSHeight([es bounds]), thick = [es dividerThickness];
        [es setDividerPositions: @[ @(CGFLOAT_MAX / 4) ]];
        NSArray *sub = [es subviews];
        printf("     end: split %.0f, top %.0f, drawer %.0f\n", len,
               NSHeight([sub[0] frame]), NSHeight([sub[1] frame]));
        Expect("as far as it goes: the drawer at its minimum", NSHeight([sub[1] frame]) == 80
               && NSHeight([sub[0] frame]) == len - thick - 80);
        [es setDividerPositions: @[ @0 ]];
        Expect("Home: the top pane at its minimum", NSHeight([sub[0] frame]) == 100);
        [ew close];
      }
      /* A container query's display: none hides a pane like hidden, and
         it comes back when the query stops matching. */
      {
        TRBoxView *cr = Load(@"<column class=\"wrap\"><split id=\"cs\" class=\"cs\">"
                             @"<box id=\"side\" class=\"side\"><label id=\"sl\" no-outlet=\"yes\">Side</label></box><box id=\"main\"/></split></column>"
                             @"<style> .wrap { container-type: inline-size; } .cs { height: 100px; flex: none; }"
                             @" .side { width: 120px; }"
                             @" @container (max-width: 500px) { .side { display: none; } } </style>", &err);
        if (cr == nil) { printf("cq spec: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *cw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [cw setReleasedWhenClosed: NO];
        [cr setFrame: NSMakeRect(0, 0, 800, 200)];
        [cw setContentView: cr];
        [cr layoutTrellis];
        TRSplitView *cs = (TRSplitView *)[TRLoader viewWithIdentifier: @"cs" inView: cr];
        NSView *side = [TRLoader viewWithIdentifier: @"side" inView: cr];
        NSView *mainPane = [TRLoader viewWithIdentifier: @"main" inView: cr];
        Expect("container query: wide, the side pane is shown", ![cs isPaneHidden: side] && [[cs subviews] count] == 2);
        [cr setFrame: NSMakeRect(0, 0, 400, 200)];
        [cr layoutTrellis];
        Expect("container query display: none hides the pane", [cs isPaneHidden: side] && [[cs subviews] count] == 1);
        Expect("the other pane takes the width", fabs(NSWidth([mainPane frame]) - NSWidth([cs bounds])) < 1);
        /* Its views can still be found and sampled while it's out
           (peoplemanager: "sample: no view with id"). */
        NSError *serr = nil;
        BOOL sampled = [TRLoader applySample: @{ @"sl": @"Sampled" } toView: cr error: &serr];
        NSTextField *sl = (NSTextField *)[TRLoader viewWithIdentifier: @"sl" inView: cr];
        if (!sampled) printf("     sample: %s\n", [[serr localizedDescription] UTF8String]);
        Expect("...its views are still found by id and take a sample",
               [TRLoader viewWithIdentifier: @"side" inView: cr] == side && sl != nil && sampled
               && [[sl stringValue] isEqualToString: @"Sampled"]);
        [cr setFrame: NSMakeRect(0, 0, 800, 200)];
        [cr layoutTrellis];
        Expect("wider again: the side pane comes back at its size",
               ![cs isPaneHidden: side] && fabs(NSWidth([side frame]) - 120) < 1);
        [cs setHidden: YES forPane: side];
        Expect("hidden in code stays hidden while the query doesn't match", [cs isPaneHidden: side]);
        [cs setHidden: NO forPane: side];
        [cr setFrame: NSMakeRect(0, 0, 400, 200)];
        [cr layoutTrellis];
        Expect("shown in code but display: none: still out", [cs isPaneHidden: side]);
        [cw close];
      }
      /* Outside a TRBoxView (an app put the split in a plain view), the
         split itself is the query container: its width decides. */
      {
        TRBoxView *pr = Load(@"<column class=\"wrap\"><split id=\"ps\"><box id=\"pside\" class=\"side\"/><box id=\"pmain\"/></split></column>"
                             @"<style> .wrap { container-type: inline-size; } .side { width: 120px; }"
                             @" @container (max-width: 500px) { .side { display: none; } } </style>", &err);
        if (pr == nil) { printf("plain spec: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        [pr setFrame: NSMakeRect(0, 0, 800, 200)];
        [pr layoutTrellis];
        TRSplitView *ps = (TRSplitView *)[TRLoader viewWithIdentifier: @"ps" inView: pr];
        NSView *pside = [TRLoader viewWithIdentifier: @"pside" inView: pr];
        Expect("(the side pane is found)", pside != nil);
        NSView *plain = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 800, 200)];
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        [pw setContentView: plain];
        [ps removeFromSuperview];
        [plain addSubview: ps];
        [ps setFrame: NSMakeRect(0, 0, 800, 200)];
        /* No -layoutSubtreeIfNeeded here: gnustep-gui 0.32.0's constraint engine
           corrupts the heap in it, Trellis or not. -adjustSubviews is what lays
           a split out in a plain parent. */
        [ps adjustSubviews];
        Expect("split in a plain view, 800 wide: the side pane is shown", ![ps isPaneHidden: pside]);
        [ps setFrame: NSMakeRect(0, 0, 400, 200)];
        [ps adjustSubviews];
        Expect("split in a plain view, 400 wide: the query on the split's width hides it", [ps isPaneHidden: pside]);
        [ps setFrame: NSMakeRect(0, 0, 800, 200)];
        [ps adjustSubviews];
        Expect("...and wider again brings it back", ![ps isPaneHidden: pside]);
        [pw close];
      }
      Expect("hidden=\"maybe\" on a pane is an error",
             Load(@"<column><split><box hidden=\"maybe\"/><box/></split></column>", &err) == nil);

      /* A pane width from a container query, until the user drags. */
      {
        CGFloat pw, lw;
        QueryWidths(1280, 1280, &pw, &lw, NULL, NULL);
        Expect("container query: 430 px at 1280 (fresh)", TestIs(pw, 430) && TestIs(lw, 430));
        QueryWidths(900, 900, &pw, &lw, NULL, NULL);
        Expect("container query: 360 px at 900 (fresh), and the pane's content fills it", TestIs(pw, 360) && TestIs(lw, 360));
        QueryWidths(1280, 900, &pw, &lw, NULL, NULL);
        Expect("resized 1280 -> 900: the pane follows the query to 360", TestIs(pw, 360) && TestIs(lw, 360));
        QueryWidths(480, 1280, &pw, &lw, NULL, NULL);
        Expect("resized 480 -> 1280: back to 430, content too", TestIs(pw, 430) && TestIs(lw, 430));
        TRBoxView *qr = nil;
        NSWindow *qw = nil;
        QueryWidths(1280, 1280, &pw, &lw, &qr, &qw);
        TRSplitView *qs = (TRSplitView *)[TRLoader viewWithIdentifier: @"qs" inView: qr];
        [qs setDividerPositions: @[@500]];
        [qr layoutTrellis];
        [qw setContentSize: NSMakeSize(900, 400)];
        [qr layoutTrellis];
        NSView *list = [TRLoader viewWithIdentifier: @"list" inView: qr];
        NSView *ll = [TRLoader viewWithIdentifier: @"ll" inView: qr];
        Expect("a dragged divider wins over the query (500 px kept at 900), content fills",
               NSWidth([list frame]) == 500 && NSWidth([ll frame]) == 500);
        [qw setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
        [qw close];
      }

#ifdef GNUSTEP
      /* A thin divider grabs from a band wider than it draws: 2pt into
         the first pane (GNUstep's own -mouseDown: drops that click) and
         2pt into the second. The click goes through -hitTest:, as a real
         one does. */
      {
        TRBoxView *tb = Load(@"<column style=\"height: 200px\"><split id=\"thin\" no-outlet=\"yes\" style=\"flex: 1\">"
                             @"<box style=\"width: 200px\"/><box/></split></column>", &err);
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200)
                                                   styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: YES];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tb];
        [tb layoutTrellis];
        TRSplitView *ts = (TRSplitView *)[TRLoader viewWithIdentifier: @"thin" inView: tb];
        CGFloat x0 = [ts.dividerPositions[0] doubleValue];
        BOOL both = YES;
        for (int side = -1; side <= 1; side += 2)
          {
            CGFloat before = [ts.dividerPositions[0] doubleValue];
            NSPoint at = [ts convertPoint: NSMakePoint(before + side * 2 + ([ts dividerThickness] / 2), 100) toView: nil];
            NSView *hit = [[tw contentView] hitTest: [[tw contentView] convertPoint: at fromView: nil]];
            [NSApp postEvent: Mouse(NSLeftMouseDragged, tw, NSMakePoint(at.x + 40 * K(tw), at.y)) atStart: NO];
            [NSApp postEvent: Mouse(NSLeftMouseUp, tw, NSMakePoint(at.x + 40 * K(tw), at.y)) atStart: NO];
            [hit mouseDown: Mouse(NSLeftMouseDown, tw, at)];
            CGFloat after = [ts.dividerPositions[0] doubleValue];
            printf("     thin divider, %s side: hit %s, %.0f -> %.0f\n", side < 0 ? "first-pane" : "second-pane",
                   object_getClassName(hit), before, after);
            if (hit != ts || fabs(after - before - 40) > 1) both = NO;
          }
        Expect("a thin divider drags from 2pt either side of it (GNUstep grabs only its 1pt otherwise)",
               both && [ts.dividerPositions[0] doubleValue] > x0 + 79);
        NSPoint far = [ts convertPoint: NSMakePoint([ts.dividerPositions[0] doubleValue] - 20, 100) toView: nil];
        Expect("...and a click well inside a pane still goes to the pane",
               [[tw contentView] hitTest: [[tw contentView] convertPoint: far fromView: nil]] != ts);
        [tw close];
      }
#endif

      /* A pane's margin is ignored: lint says so. */
      {
        TRMarkupDocument *md = [TRMarkupDocument documentWithString:
          @"<column style=\"height: 200px\"><split style=\"flex: 1\"><box style=\"width: 150px; margin: 12px\"/><box style=\"padding: 12px\"/></split></column>"
          name: @"m.trellis" error: &err];
        NSUInteger hits = 0;
        for (TRLintFinding *f in TRLintFindingsForDocument(md, @[ @480 ], nil))
          if ([f.rule isEqualToString: TRLintRuleSplitPaneMargin]) hits++;
        Expect("a <split> pane with margin: a split-pane-margin warning (padding gets none)", hits == 1);
      }

      /* Errors. */
      Expect("direction=\"diagonal\" is an error",
             Load(@"<column><split direction=\"diagonal\"><box/></split></column>", &err) == nil);
      Expect("an empty <split> is an error", Load(@"<column><split></split></column>", &err) == nil);
      Expect("divider=\"wavy\" is an error",
             Load(@"<column><split divider=\"wavy\"><box/></split></column>", &err) == nil);
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: key];
    }
  printf(gFail ? "SPLIT FAIL (%d)\n" : "SPLIT OK\n", gFail);
  return gFail ? 1 : 0;
}
