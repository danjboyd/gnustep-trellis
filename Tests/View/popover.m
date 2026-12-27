/* <popover> (TRPopover, headless):
   - takes no space where it's written; shows in a child window under its
     anchor (left edges aligned, offset 4), at the style's width, its
     height from its content;
   - rows from items= + template= (a component, props from each item),
     following the data (KVO): fewer items, a shorter popover;
   - the owner forwards key commands: moveDown/moveUp select (the
     selected row's text takes selected-style's color), insertNewline
     sends the action with the popover as sender and selectedItem set,
     cancelOperation closes;
   - a click on a row selects it and sends the action (static rows);
   - the anchor field ending editing closes it;
   - errors: no anchor, items= without a component template, a bad
     placement.
   Prints POPOVER OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: at a scale factor GNUstep's window frames are
   device pixels (2 per point at -GSScaleFactor 2). */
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

@interface FocusWindow : NSWindow
@end
@implementation FocusWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Owner : NSObject
@property (nonatomic, copy) NSArray *suggestions;
@property (nonatomic, strong) id picked;
@property (nonatomic, weak) id pickedFrom;
@property (nonatomic) int picks;
@end
@implementation Owner
- (void)pick:(TRPopover *)sender { self.picks++; self.pickedFrom = sender; self.picked = sender.selectedItem ?: @(sender.selectedIndex); }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

static NSArray *People(int n)
{
  NSArray *all = @[ @{@"name": @"Ada Example", @"address": @"ada@example.invalid"},
                    @{@"name": @"Ben Sample", @"address": @"ben@example.invalid"},
                    @{@"name": @"Cy Placeholder", @"address": @"cy@example.invalid"} ];
  return [all subarrayWithRange: NSMakeRange(0, n)];
}

static NSColor *RGB(NSColor *c) { return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; }
static BOOL Same(NSColor *a, NSColor *b)
{
  a = RGB(a); b = RGB(b);
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.01 && fabs([a greenComponent] - [b greenComponent]) < 0.01
         && fabs([a blueComponent] - [b blueComponent]) < 0.01;
}

static NSTextField *FirstLabel(NSView *v)
{
  if ([v isKindOfClass: [NSTextField class]]) return (NSTextField *)v;
  for (NSView *c in [v subviews]) { NSTextField *t = FirstLabel(c); if (t) return t; }
  return nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *reg = [TRElementRegistry new];
      NSError *err = nil;
      [reg registerComponentsFromString:
        @"<components><component name=\"suggestion\"><prop name=\"name\" type=\"string\"/><prop name=\"address\" type=\"string\"/>\n"
        @"  <row style=\"padding: 6px 8px; gap: 8px\"><label>{name}</label><label>{address}</label></row>\n"
        @"</component></components>" name: @"lib" error: &err];
      Owner *owner = [Owner new];
      owner.suggestions = People(3);
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = reg;
      o.dataContext = owner;
      NSString *src =
        @"<column style=\"padding: 20px; gap: 8px\">\n"
        @"  <row style=\"gap: 8px\"><label>To</label><field id=\"to\" no-outlet=\"yes\" placeholder=\"To\" style=\"width: 200px\"/></row>\n"
        @"  <popover id=\"sug\" no-outlet=\"yes\" anchor=\"to\" items=\"suggestions\" template=\"suggestion\" action=\"pick:\"\n"
        @"           selected-style=\"background-color: #3584e4; color: #ffffff\" style=\"width: 300px; padding: 6px\"/>\n"
        @"  <label id=\"after\" no-outlet=\"yes\">Subject line</label>\n"
        @"  <popover id=\"static\" no-outlet=\"yes\" anchor=\"after\" placement=\"above\" offset=\"10 2\" action=\"pick:\">\n"
        @"    <label>First</label><label>Second</label>\n"
        @"  </popover>\n"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"pop.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: o error: &err] : nil;
      if (!box) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[FocusWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 500, 300)];
      [box layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      Turn();

      TRPopover *sug = (TRPopover *)Find(box, @"sug");
      NSView *to = Find(box, @"to"), *after = Find(box, @"after");
      Expect("<popover> is a TRPopover, closed, taking no space",
             [sug isKindOfClass: [TRPopover class]] && !sug.shown && NSHeight([sug frame]) == 0
             && NSMinY([after frame]) - NSMaxY([[to superview] frame]) < 9);

      /* 1. Show under the anchor. */
      [w makeFirstResponder: to];
      [sug show];
      Turn();
      NSRect ar = [w convertRectToScreen: [to convertRect: [to bounds] toView: nil]];
      NSRect pf = sug.screenFrame;
      Expect("shown in a child window", sug.shown && [[w childWindows] count] >= 1);
      /* A window starts on a whole device pixel; at a fractional scale the
         anchor need not (1.5x: anchor at x 164.5, panel at 164), so the
         left edges agree to within one device pixel. */
      Expect("under the anchor: left edges aligned, 4 below, 300 wide",
             fabs(NSMinX(pf) - NSMinX(ar)) < 1.0 && fabs(NSMaxY(pf) - (NSMinY(ar) - 4 * K(w))) < 0.5 && fabs(NSWidth(pf) / K(w) - 300) < 0.5);
      Expect("rows from items= + template=: 3, built from the component",
             [sug.rows count] == 3 && [[FirstLabel(sug.rows[1]) stringValue] isEqual: @"Ben Sample"]);
      CGFloat h3 = NSHeight(pf);
      Expect("its height comes from its content (> 3 rows' text)", h3 > 3 * 14);

      /* 2. Keyboard, forwarded by the owner. */
      NSColor *plain = [FirstLabel(sug.rows[0]) textColor];
      Expect("moveDown: selects the first row", [sug trellisHandleCommand: @selector(moveDown:)] && sug.selectedIndex == 0);
      [sug trellisHandleCommand: @selector(moveDown:)];
      Expect("moveDown: again selects the second", sug.selectedIndex == 1);
      Expect("the selected row's text takes selected-style's color, others keep theirs",
             Same([FirstLabel(sug.rows[1]) textColor], [NSColor whiteColor]) && Same([FirstLabel(sug.rows[0]) textColor], plain));
      [sug trellisHandleCommand: @selector(moveUp:)];
      [sug trellisHandleCommand: @selector(moveDown:)];
      Expect("insertNewline: sends the action with the popover and its selected item",
             [sug trellisHandleCommand: @selector(insertNewline:)] && owner.picks == 1 && owner.pickedFrom == sug
             && [owner.picked[@"name"] isEqual: @"Ben Sample"]);
      Expect("a command it doesn't handle returns NO", ![sug trellisHandleCommand: @selector(deleteBackward:)]);
      NSString *up = [NSString stringWithFormat: @"%C", (unichar)NSUpArrowFunctionKey];
      NSEvent *key = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: [w windowNumber] context: nil characters: up charactersIgnoringModifiers: up
                                     isARepeat: NO keyCode: 0];
      NSInteger before = sug.selectedIndex;
      Expect("trellisHandleKeyEvent: maps the Up arrow to moveUp:", [sug trellisHandleKeyEvent: key] && sug.selectedIndex == before - 1);
      NSEvent *letter = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                     windowNumber: [w windowNumber] context: nil characters: @"k" charactersIgnoringModifiers: @"k"
                                        isARepeat: NO keyCode: 0];
      Expect("and leaves other keys alone", ![sug trellisHandleKeyEvent: letter]);
      sug.selectedIndex = before;

      /* 3. The data changes. */
      owner.suggestions = People(1);
      Turn();
      Expect("fewer items: fewer rows and a shorter popover", [sug.rows count] == 1 && NSHeight(sug.screenFrame) < h3 - 10
             && sug.selectedIndex == 0);
      Expect("cancelOperation: closes", [sug trellisHandleCommand: @selector(cancelOperation:)] && !sug.shown);

      /* 4. The anchor field ending editing closes it. */
      [sug show];
      [[NSNotificationCenter defaultCenter] postNotificationName: NSControlTextDidEndEditingNotification object: to];
      Expect("the anchor field ending editing closes it", !sug.shown);

      /* 5. Static rows, above, with an offset; a click picks. */
      TRPopover *st = (TRPopover *)Find(box, @"static");
      [st show];
      Turn();
      NSRect sr = [w convertRectToScreen: [after convertRect: [after bounds] toView: nil]];
      NSRect sf = st.screenFrame;
      Expect("placement=above offset=\"10 2\": 10 right of the anchor, 2 above it",
             fabs(NSMinX(sf) - (NSMinX(sr) + 10 * K(w))) < 0.5 && fabs(NSMinY(sf) - (NSMaxY(sr) + 2 * K(w))) < 0.5);
      Expect("static rows: the popover's children", [st.rows count] == 2);
      NSView *row1 = st.rows[1];
      NSWindow *panel = [row1 window];
      NSPoint p = [row1 convertPoint: NSMakePoint(NSMidX([row1 bounds]), NSMidY([row1 bounds])) toView: nil];
      NSEvent *click = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p modifierFlags: 0 timestamp: 0
                                      windowNumber: [panel windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
      [panel sendEvent: click];
      Expect("a click on a row selects it and sends the action", st.selectedIndex == 1 && owner.picks == 2
             && owner.pickedFrom == st && [owner.picked isEqual: @1]);
      [st close];

      /* 6. Errors. */
      struct { const char *src, *want; } bad[] = {
        { "<column><popover><label>x</label></popover></column>", "needs anchor=" },
        { "<column><field id=\"f\" no-outlet=\"yes\"/><popover anchor=\"f\" items=\"x\"/></column>", "naming a registered component" },
        { "<column><field id=\"f\" no-outlet=\"yes\"/><popover anchor=\"f\" placement=\"left\"/></column>", "use below or above" },
      };
      for (int i = 0; i < 3; i++)
        {
          NSError *e = nil;
          TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithUTF8String: bad[i].src] name: @"b" error: NULL];
          TRBoxView *b = [TRLoader loadDocument: d owner: nil options: o error: &e];
          NSString *msg = [NSString stringWithFormat: @"error: %s", bad[i].want];
          Expect([msg UTF8String], b == nil && [[e localizedDescription] rangeOfString: [NSString stringWithUTF8String: bad[i].want]].location != NSNotFound);
        }
      [w close];
    }
  printf("%s\n", gFail ? "POPOVER FAIL" : "POPOVER OK");
  return gFail ? 1 : 0;
}
