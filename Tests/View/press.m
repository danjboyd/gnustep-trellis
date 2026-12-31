/* action=, long-press-action= and <swipe-actions> on what isn't a control
   (0.21, headless): clicks, keys, Tab, the context menu, what's said to
   assistive apps, rows of lists, right-to-left, and what's refused.
   Prints PRESS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
#import "TRContextMenu.h"
#import "TRVirtualBox.h"
#import "../../Source/View/TRPress.h"
#import "../../Source/View/TRFocus.h"
#import "../../Source/View/TRContextMenu+Internal.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSMutableArray *gHeard;     /* "action:argument" */
static id gSender;
@interface Owner : NSObject
@end
@implementation Owner
- (void)say:(NSString *)what from:(id)s { gSender = s; [gHeard addObject: [NSString stringWithFormat: @"%@:%@", what, [s tr_actionArgument] ?: @""]]; }
- (void)open:(id)s { [self say: @"open" from: s]; }
- (void)rename:(id)s { [self say: @"rename" from: s]; }
- (void)remove:(id)s { [self say: @"remove" from: s]; }
- (void)flag:(id)s { [self say: @"flag" from: s]; }
- (void)inner:(id)s { [self say: @"inner" from: s]; }
@end
static NSString *Heard(void)
{
  NSString *s = [gHeard componentsJoinedByString: @" "];
  [gHeard removeAllObjects];
  return s;
}
static BOOL Said(NSString *want)
{
  NSString *got = Heard();
  if (![got isEqualToString: want]) printf("     heard \"%s\"\n", [got UTF8String]);
  return [got isEqualToString: want];
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *people;
@property (nonatomic) BOOL may;
@end
@implementation Model
@end

static Owner *gOwner;
static Model *gModel;
static NSWindow *gWin;
static TRBoxView *gRoot;
static NSError *gError;
static BOOL Load(NSString *src)
{
  gError = nil;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"p" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gModel;
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWin display];
  [gHeard removeAllObjects];
  return YES;
}
static BOOL Good(NSString *src)
{
  BOOL ok = Load(src);
  if (!ok) { printf("FAIL %s\n", [[gError localizedDescription] UTF8String]); gFail++; }
  return ok;
}
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }
static TRActionBox *B(NSString *i) { return (TRActionBox *)V(i); }
static void Spin(double s) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]]; }
static NSPoint Mid(NSView *v) { NSRect r = [v visibleRect]; return [v convertPoint: NSMakePoint(NSMidX(r), NSMidY(r)) toView: nil]; }
static void Mouse(NSEventType t, NSPoint p)
{
  [gWin sendEvent: [NSEvent mouseEventWithType: t location: p modifierFlags: 0 timestamp: [NSDate timeIntervalSinceReferenceDate]
                                 windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
}
static void Click(NSView *v)
{
  NSPoint p = Mid(v);
  /* A control's own tracking loop reads its release from the queue. */
  if ([v isKindOfClass: [NSButton class]])
    [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: p modifierFlags: 0 timestamp: [NSDate timeIntervalSinceReferenceDate]
                                     windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0] atStart: NO];
  Mouse(NSEventTypeLeftMouseDown, p);
  if (![v isKindOfClass: [NSButton class]]) Mouse(NSEventTypeLeftMouseUp, p);
}
static void Key(NSString *c, NSUInteger mods)
{
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: mods timestamp: [NSDate timeIntervalSinceReferenceDate]
                                windowNumber: [gWin windowNumber] context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
}
/* A wheel's notches, above 0 to the right end. */
static BOOL Wheel(NSView *v, double right, double down)
{
#ifdef GNUSTEP
  NSEvent *e = [NSEvent mouseEventWithType: NSScrollWheel location: Mid(v) modifierFlags: 0 timestamp: [NSDate timeIntervalSinceReferenceDate]
                              windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 0 pressure: 0
                              buttonNumber: 0 deltaX: right deltaY: -down deltaZ: 0];
#else
  CGEventRef c = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 2, (int32_t)-down, (int32_t)-right);
  NSEvent *e = [NSEvent eventWithCGEvent: c];
  CFRelease(c);
#endif
  return [[B(@"r") tr_swipe] wheel: e];
}
static NSArray *Menu(NSView *v)
{
  NSMutableArray *t = [NSMutableArray array];
  for (NSMenuItem *i in [[TRContextMenu menuForView: v] itemArray]) [t addObject: [i isSeparatorItem] ? @"-" : [i title]];
  return t;
}
static void Choose(NSView *v, NSString *title)
{
  NSMenu *m = [TRContextMenu menuForView: v];
  for (NSMenuItem *i in [m itemArray]) if ([[i title] isEqualToString: title]) [NSApp sendAction: [i action] to: [i target] from: i];
}
static double Off(NSString *i) { return [[B(i) tr_swipe] offset]; }

#define LONG @"long-press-action=\"rename:\" long-press-title=\"Rename\""
#define ROW(ATTRS, MORE) @"<column style=\"width: 400px; height: 300px\"><row id=\"r\" no-outlet=\"yes\" " ATTRS @" style=\"height: 40px\"><label id=\"name\" no-outlet=\"yes\">Ada</label>" MORE @"</row><button id=\"after\" no-outlet=\"yes\" action=\"inner:\">After</button></column>"
#define SWIPE @"<swipe-actions id=\"t\" no-outlet=\"yes\"><button id=\"del\" no-outlet=\"yes\" action=\"remove:\">Delete</button></swipe-actions>"

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gHeard = [NSMutableArray array];
      gOwner = [Owner new];
      gModel = [Model new];
      gModel.may = YES;
      gModel.people = @[ @{ @"id": @"a", @"name": @"Ada" }, @{ @"id": @"b", @"name": @"Ben" } ];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [NSApp setDelegate: (id)gOwner];     /* a <virtual>'s rows send up the responder chain, as their buttons do */
      [gWin makeKeyAndOrderFront: nil];
      [TRBoxView setReducesMotionOverride: @YES];

      /* ---- action= ---- */
      Good(ROW(@"action=\"open:\" arg=\"7\"", @"<button id=\"in\" no-outlet=\"yes\" action=\"inner:\">In</button><row style=\"width: 40px; height: 40px\"/>"));
      Click(V(@"name"));
      Expect("a click on a row's text sends its action", Said(@"open:7") && gSender == V(@"r"));
      Click(V(@"in"));
      Expect("a button in it keeps its click", Said(@"inner:"));
      NSPoint p = Mid(V(@"name"));
      Mouse(NSEventTypeLeftMouseDown, p);
      Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x, p.y - 100));
      Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x, p.y - 100));
      Expect("let go outside: no click", Said(@""));
      Expect("a stop for Tab", [TRKeyViewsIn(gRoot) isEqual: (@[ V(@"r"), V(@"in"), V(@"after") ])] && [V(@"r") acceptsFirstResponder]);
      [gWin makeFirstResponder: V(@"r")];
      Key(@" ", 0); Key(@"\r", 0); Key(@"\003", 0);
      Expect("Space, Return and Enter", Said(@"open:7 open:7 open:7"));
      Key(@"\r", NSEventModifierFlagOption); Key(@"\r", NSEventModifierFlagShift);
      Expect("...not with other keys held", Said(@""));
      [gWin makeFirstResponder: V(@"in")];
      [V(@"in") keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: [gWin windowNumber]
                                          context: nil characters: @"\r" charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: 0]];
      NSString *h = Heard();
      Expect("a key the button in it leaves isn't the row's", [h rangeOfString: @"open"].length == 0);
      Expect("it's a button to assistive apps", [[V(@"r") tr_accessibilityRole] isEqualToString: @"button"]);
      [B(@"r") setEnabled: NO];
      Click(V(@"name"));
      Expect("disabled: nothing, and no Tab stop", Said(@"") && ![V(@"r") acceptsFirstResponder]);

      Good(@"<column><row id=\"r\" no-outlet=\"yes\" bind-enabled=\"!may\" action=\"open:\"><label id=\"name\" no-outlet=\"yes\">Ada</label></row></column>");
      Click(V(@"name"));
      Expect("bind-enabled= holds it", Said(@""));
      gModel.may = NO;
      [TRLoader applyPendingBindings];
      Click(V(@"name"));
      Expect("...and gives it back", Said(@"open:"));
      gModel.may = YES;

      Good(@"<column style=\"align-items: flex-start\"><label id=\"l\" no-outlet=\"yes\" action=\"open:\" arg=\"l\">One</label><text id=\"t\" no-outlet=\"yes\" action=\"open:\" arg=\"t\">Two</text>"
           @"<image id=\"i\" no-outlet=\"yes\" action=\"open:\" arg=\"i\" a11y-label=\"Three\" style=\"width: 30px; height: 30px\"/><label id=\"plain\" no-outlet=\"yes\">Four</label></column>");
      Click(V(@"l")); Click(V(@"t")); Click(V(@"i")); Click(V(@"plain"));
      Expect("a label, a text and an image", Said(@"open:l open:t open:i"));
      Expect("...in the Tab order, a plain label not", [TRKeyViewsIn(gRoot) isEqual: (@[ V(@"l"), V(@"t"), V(@"i") ])]);
      BOOL keys = YES;
      for (NSString *n in @[ @"l", @"t", @"i" ])
        {
          if (![gWin makeFirstResponder: V(n)] || [gWin firstResponder] != V(n)) keys = NO;
          Key(@" ", 0);
        }
      Expect("...with Space, and no field editor", Said(@"open:l open:t open:i") && keys);

      Good(@"<column><box id=\"out\" no-outlet=\"yes\" action=\"open:\" style=\"width: 200px; height: 60px\"><box id=\"r\" no-outlet=\"yes\" action=\"inner:\" style=\"width: 50px; height: 20px\"/><label id=\"l\" no-outlet=\"yes\" action=\"inner:\" " LONG @">In</label></box></column>");
      Click(V(@"r"));
      Click(V(@"l"));
      Expect("one in another keeps its click", Said(@"inner: inner:"));
      [(NSTextField *)V(@"l") setEnabled: NO];
      Click(V(@"l"));
      Choose(V(@"l"), @"Rename");
      Expect("a disabled label: nothing, from the menu either", Said(@""));

      /* ---- long-press-action= ---- */
      Good(ROW(@"action=\"open:\" arg=\"7\" " LONG, @"<field id=\"f\" no-outlet=\"yes\" a11y-label=\"F\"/>"));
      p = Mid(V(@"name"));
      Mouse(NSEventTypeLeftMouseDown, p);
      Spin(0.3);
      BOOL early = [gHeard count] != 0;
      Spin(0.35);
      Expect("held for half a second", !early && Said(@"rename:7"));
      Mouse(NSEventTypeLeftMouseUp, p);
      Expect("...and letting go is no click", Said(@""));
      Click(V(@"name"));
      Spin(0.6);
      Expect("a short one is a click, and nothing after it", Said(@"open:7"));
      Mouse(NSEventTypeLeftMouseDown, p);
      Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x + 8, p.y));
      Spin(0.6);
      Expect("moved: not held", Said(@""));
      Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x + 8, p.y));
      Heard();
      [gWin makeFirstResponder: V(@"r")];
      Key(@"\r", NSEventModifierFlagOption);
      Expect("Option-Return", Said(@"rename:7"));
      [gWin makeFirstResponder: V(@"f")];
      Key(@"x", 0);
      Key(@"\r", NSEventModifierFlagOption);
      Expect("...not from a field in it", Said(@""));
      Expect("in the context menu by its title", [Menu(V(@"name")) isEqual: @[ @"Rename" ]]);
      Choose(V(@"name"), @"Rename");
      Expect("...which does it", Said(@"rename:7") && gSender == V(@"r"));
      Expect("...and among its accessibility actions", [[V(@"r") tr_accessibilityActions] isEqual: @[ @"Rename" ]] && [[V(@"after") tr_accessibilityActions] count] == 0);
      Good(@"<column style=\"align-items: flex-start\"><label id=\"r\" no-outlet=\"yes\" " LONG @">One</label></column>");
      Key(@"\t", 0);
      [gWin makeFirstResponder: V(@"r")];
      Key(@"\r", NSEventModifierFlagOption); Key(@" ", 0);
      Expect("a label with only that: a Tab stop, Space does nothing", Said(@"rename:") && [TRKeyViewsIn(gRoot) isEqual: @[ V(@"r") ]]);

      /* ---- <swipe-actions> ---- */
      Good(ROW(@"action=\"open:\" menu=\"m\"", SWIPE @"<swipe-actions edge=\"leading\"><button action=\"flag:\">Flag</button></swipe-actions><menu id=\"m\"><item action=\"open:\">Open</item></menu>"));
      double w = NSWidth([V(@"r") frame]);
      NSRect before = [V(@"name") frame];
      Expect("hidden, and no Tab stop, until it's pulled", [V(@"t") isHiddenOrHasHiddenAncestor] && [TRKeyViewsIn(gRoot) count] == 2);
      Expect("in the menu, after the element's own items", [Menu(V(@"name")) isEqual: (@[ @"Open", @"-", @"Flag", @"Delete" ])]);
      Choose(V(@"name"), @"Delete");
      Expect("...which presses it", Said(@"remove:") && gSender == V(@"del"));
      Expect("...and said to assistive apps", [[V(@"r") tr_accessibilityActions] isEqual: (@[ @"Flag", @"Delete" ])]);
      Expect("a wheel up or down isn't for it", !Wheel(V(@"r"), 0, 1) && !Wheel(V(@"r"), 1, 1) && Off(@"r") == 0);
      Expect("one to the right end is", Wheel(V(@"r"), 1, 0));
      Spin(0.3);
      double dw = NSWidth([V(@"t") frame]);
      NSRect d = [V(@"del") convertRect: [V(@"del") bounds] toView: V(@"r").superview], r = [V(@"r") frame];
      Expect("...and opens it: the buttons are at the row's end, in it", Off(@"r") == dw && dw > 20 && NSMinX(d) > NSMinX(r) + w - dw - 1 && NSMaxX(d) <= NSMaxX(r) + 0.5
             && NSMinY(d) >= NSMinY(r) && NSMaxY(d) <= NSMaxY(r));
      Expect("...nothing is laid out again", NSEqualRects(before, [V(@"name") frame]) && NSEqualRects(r, [V(@"r") frame]) && NSWidth(r) == w);
      Click(V(@"del"));
      Expect("a click on one", Said(@"remove:"));
      [gRoot layoutTrellis];
      Expect("...closes it", Off(@"r") == 0 && [V(@"t") isHiddenOrHasHiddenAncestor]);
      Wheel(V(@"r"), -1, 0);
      Spin(0.3);
      Expect("the other way: the leading ones", Off(@"r") < -20);
      Click(V(@"name"));
      Expect("a click on the row closes it, and only that", Off(@"r") == 0 && Said(@""));
      p = Mid(V(@"name"));
      Mouse(NSEventTypeLeftMouseDown, p);
      Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x - 10, p.y + 1));
      BOOL going = Off(@"r") == 10;
      Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x - 1000, p.y));
      Expect("dragged: it follows, as far as the buttons go", going && Off(@"r") == dw);
      Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x - 1000, p.y));
      Expect("...stays open, and isn't a click", Off(@"r") == dw && Said(@""));
      [gWin makeFirstResponder: V(@"r")];
      Key(@"\e", 0);
      Expect("Escape closes it", Off(@"r") == 0);
      Mouse(NSEventTypeLeftMouseDown, p);
      Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x - 6, p.y));
      Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x - 6, p.y));
      Expect("a little way: goes back", Off(@"r") == 0 && Said(@""));

      Good(@"<column style=\"width: 400px\" dir=\"rtl\"><row id=\"r\" no-outlet=\"yes\" style=\"height: 40px\"><label id=\"name\" no-outlet=\"yes\">Ada</label>" SWIPE @"</row></column>");
      Expect("right to left: nothing to the right end", !Wheel(V(@"r"), 1, 0));
      Wheel(V(@"r"), -1, 0);
      Spin(0.3);
      Expect("...the trailing ones are on the left", Off(@"r") < -20);

      /* Rows of a list: the key, one open at a time, reuse. */
      Good(@"<column style=\"width: 400px\"><each items=\"people\" key=\"id\"><row class=\"p\" action=\"open:\" style=\"height: 30px\"><label bind=\"name\"/>"
           @"<swipe-actions><button action=\"remove:\">Delete</button></swipe-actions></row></each></column>");
      NSArray *rows = [gRoot subviews];
      TRActionBox *one = rows[0], *two = rows[1];
      Click([one subviews][0]);
      Expect("in an <each>: the row's key", Said(@"open:a"));
      [[one tr_swipe] pullBy: 1000];
      [[two tr_swipe] pullBy: 1000];
      Expect("one open at a time", [[one tr_swipe] offset] == 0 && [[two tr_swipe] offset] > 0);
      Click([[two tr_swipe] buttons][0]);
      Expect("...its button says the row's key too", Said(@"remove:b"));

      Good(@"<column style=\"width: 400px; height: 300px\"><virtual id=\"v\" no-outlet=\"yes\" items=\"people\" key=\"id\"><template id=\"t\"><row action=\"open:\" style=\"height: 30px\"><label bind=\"name\"/>"
           @"<swipe-actions><button action=\"remove:\">Delete</button></swipe-actions></row></template></virtual></column>");
      TRVirtualBox *v = (TRVirtualBox *)V(@"v");
      gModel.people = @[ gModel.people[0] ];     /* one row, so it's the one used again */
      [v reloadData];
      [gRoot layoutTrellis];
      one = (TRActionBox *)[v viewForItemAtIndex: 0];
      NSSize content = [[v documentView] frame].size;
      [[one tr_swipe] pullBy: 1000];
      [gRoot layoutTrellis];
      Expect("in a <virtual>: open, and the list no wider", [[one tr_swipe] offset] > 0 && NSEqualSizes(content, [[v documentView] frame].size));
      gModel.people = @[ @{ @"id": @"c", @"name": @"Cy" } ];
      [v reloadData];
      [gRoot layoutTrellis];
      one = (TRActionBox *)[v viewForItemAtIndex: 0];
      Expect("a row filled for another item is closed", [[one tr_swipe] offset] == 0);
      Click([one subviews][0]);
      Expect("...and its key is the new one", Said(@"open:c"));
      gModel.people = @[];

      /* A swipe in a scroll doesn't make it wider. */
      Good(@"<column style=\"width: 400px; height: 300px\"><scroll horizontal=\"auto\"><column id=\"c\" no-outlet=\"yes\"><row id=\"r\" no-outlet=\"yes\" style=\"height: 40px\"><label>Ada</label>" SWIPE @"</row></column></scroll></column>");
      if (gRoot)
        {
          NSScrollView *sv = [V(@"c") enclosingScrollView];
          CGFloat was = NSWidth([[sv documentView] frame]);
          [[B(@"r") tr_swipe] pullBy: 1000];
          [gRoot layoutTrellis];
          Expect("a <scroll> around it gets no wider", NSWidth([[sv documentView] frame]) == was && Off(@"r") > 0);
        }

      Good(@"<column><label action=\"open:\">a <b>b</b></label><label id=\"e\" no-outlet=\"yes\" editable=\"in-place\" action=\"open:\">c</label></column>");
      Expect("formatted and edited labels load as they did", ![V(@"e") conformsToProtocol: @protocol(TRPressing)] && [NSStringFromSelector([(NSTextField *)V(@"e") action]) isEqualToString: @"open:"]);

      /* ---- Refused ---- */
      struct { NSString *src, *says; } bad[] = {
        { @"<column><box long-press-action=\"rename:\"/></column>", @"needs long-press-title=" },
        { @"<column><button long-press-action=\"rename:\" long-press-title=\"R\">B</button></column>", @"is for <row>" },
        { @"<column><box action=\"open:\" pan-action=\"open:\"/></column>", @"pan-action= takes" },
        { @"<column><label " LONG @">a <b>b</b></label></column>", @"formatted text" },
        { @"<column><box action=\"nothing:\"/></column>", @"does not implement" },
        { @"<column><row><swipe-actions/></row></column>", @"is empty" },
        { @"<column><row><swipe-actions><label>x</label></swipe-actions></row></column>", @"holds plain <button>s" },
        { @"<column><row><swipe-actions edge=\"left\"><button action=\"remove:\">D</button></swipe-actions></row></column>", @"leading or trailing" },
        { @"<column><row>" SWIPE SWIPE @"</row></column>", @"two <swipe-actions>" },
        { @"<column><scroll>" SWIPE @"</scroll></column>", @"goes directly in" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof bad[0]; i++)
        {
          BOOL no = !Load(bad[i].src) && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0;
          Expect([[@"refused: " stringByAppendingString: bad[i].says] UTF8String], no);
          if (!no) printf("     %s\n", gError ? [[gError localizedDescription] UTF8String] : "loaded");
        }
      [TRBoxView setReducesMotionOverride: nil];
      [gWin close];
    }
  printf("%s\n", gFail ? "PRESS FAIL" : "PRESS OK");
  return gFail ? 1 : 0;
}
