/* TRTabView: reordering and saved layout (headless; aimanager-next
   #14185/#14190, Daniel #14474 step 2). A 600 pt window, four tabs, each a
   scrolled NSTextView with its own text, selection and scroll; events go
   through NSApp's queue as the user's do (a drag's down, drags and up are
   all queued first, so the strip's tracking loop takes them).
   K1 Shift-Right in the strip moves the selected tab one place right; the
      strip keeps the keyboard; the delegate hears once, with the new index;
   K2 Shift-Home and Shift-End move it to the ends; Shift-Right at the end
      does nothing and tells nobody (no wrapping);
   K3 the shortcut (Command, Ctrl on GNUstep) with Shift and PageUp from
      inside a text view moves its tab left; the text view keeps the
      keyboard, its selection and scroll;
   D1 dragging a tab past two neighbours' middles puts it after them; it's
      selected, its text view has the keyboard; the delegate hears once;
   D2 a drag Escape cancels leaves the order as it was and tells nobody;
   D3 a drag shorter than 4 pt moves nothing;
   D4 a drag past a neighbour and back to where it began moves nothing and
      tells nobody;
   L1 layoutState: isValidForFormat: is printed for it and for a known-good
      string dictionary, and required for the state only when that control
      passes (else the runtime limit is printed); the exact schema (string
      keys; version the number 1; order distinct strings, the tabs' order;
      selected a string in it); XML written and read back without error, as
      XML, equal; restored from the decoded state: order and selection back,
      YES; a state with NSNull in order: NO, nothing changed;
   L2 states it can't read (not a dictionary, version 2, order not a list,
      a repeated identifier, a non-string identifier, a non-string
      "selected") return NO and change nothing;
   L3 identifiers it doesn't have are ignored; tabs the state doesn't list
      follow the listed ones in their order; its "selected" is selected;
   L4 a state with no tabs of this view's changes nothing but returns YES;
      an empty tab view's state has no "selected";
   O1 at 380 pt (overflowing), Shift-End moves the selected tab last and it
      still shows in the strip;
   T  after every step: each tab's text, selection and scroll are its own,
      the keyboard is on the window or a shown view, and only the selected
      tab's view shows.
   TRSCALE pins GSScaleFactor before NSApplication; the theme and scale in
   effect are printed. Prints TABREORDER OK. */
#import <AppKit/AppKit.h>
#import "TRTabView.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)isKeyWindow { return YES; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Del : NSObject <TRTabViewDelegate>
@property (nonatomic, strong) NSMutableArray<NSString *> *moves, *ends;
@end
@implementation Del
- (instancetype)init { if ((self = [super init])) { _moves = [NSMutableArray array]; _ends = [NSMutableArray array]; } return self; }
- (void)tabView:(TRTabView *)t didMoveTabWithIdentifier:(NSString *)i toIndex:(NSUInteger)n
{
  (void)t;
  [_moves addObject: [NSString stringWithFormat: @"%@->%lu", i, (unsigned long)n]];
}
/* Since 0.14.2: will and cancel go in their own list, so "moves" stays
   the moves that happened. */
- (void)tabView:(TRTabView *)t willMoveTabWithIdentifier:(NSString *)i { (void)t; [_ends addObject: [@"will " stringByAppendingString: i]]; }
- (void)tabView:(TRTabView *)t didCancelMoveTabWithIdentifier:(NSString *)i { (void)t; [_ends addObject: [@"cancel " stringByAppendingString: i]]; }
@end

static KeyWindow *gW;
static TRTabView *gT;
static Del *gDel;
static NSMutableDictionary<NSString *, NSString *> *gText;
static NSMutableDictionary<NSString *, NSTextView *> *gTV;
static NSMutableDictionary<NSString *, NSValue *> *gSel;
static NSMutableDictionary<NSString *, NSNumber *> *gScroll;
static NSTimeInterval gStamp = 1000;

static void Pump(void)
{
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
    [NSApp sendEvent: e];
}

static NSEvent *Mouse(NSEventType type, NSPoint p)
{
  return [NSEvent mouseEventWithType: type location: p modifierFlags: 0 timestamp: ++gStamp
                        windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1
                            pressure: type == NSEventTypeLeftMouseUp ? 0 : 1];
}

static NSEvent *KeyEv(unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: ++gStamp
                      windowNumber: [gW windowNumber] context: nil characters: s charactersIgnoringModifiers: s
                         isARepeat: NO keyCode: 0];
}

static void Key(unichar c, NSEventModifierFlags m) { [NSApp postEvent: KeyEv(c, m) atStart: NO]; Pump(); }

static NSPoint InWindow(CGFloat x, CGFloat y) { return [gT convertPoint: NSMakePoint(x, y) toView: nil]; }

/* A drag from (x0, y) through xs to the last x; escape: an Escape key
   before the mouse goes up. All queued first, then delivered. */
static void Drag(CGFloat x0, CGFloat y, NSArray<NSNumber *> *xs, BOOL escape)
{
  [NSApp postEvent: Mouse(NSEventTypeLeftMouseDown, InWindow(x0, y)) atStart: NO];
  for (NSNumber *x in xs) [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, InWindow([x doubleValue], y)) atStart: NO];
  if (escape) [NSApp postEvent: KeyEv(0x1b, 0) atStart: NO];
  CGFloat last = [xs count] ? [[xs lastObject] doubleValue] : x0;
  [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, InWindow(last, y)) atStart: NO];
  Pump();
}

static id Owner(id r)
{
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) return [(NSText *)r delegate];
  return r;
}

static CGFloat ScrollY(NSString *i)
{
  return NSMinY([[(NSScrollView *)[gT viewForTabWithIdentifier: i] contentView] bounds]);
}

static NSView *MakeChat(NSString *ident, int n)
{
  NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 600, 240)];
  [sv setHasVerticalScroller: YES];
  NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 580, 240)];
  [tv setVerticallyResizable: YES];
  [tv setAutoresizingMask: NSViewWidthSizable];
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < 200; i++) [s appendFormat: @"Draft %d (%@), line %d: made-up text.\n", n, ident, i];
  [tv setString: s];
  [sv setDocumentView: tv];
  gText[ident] = [s copy];
  gTV[ident] = tv;
  return sv;
}

static const char *Order(void) { return [[[gT tabIdentifiers] componentsJoinedByString: @","] UTF8String]; }

static void Show(const char *step)
{
  id fr = [gW firstResponder];
  NSString *who = fr == gW ? @"window" : NSStringFromClass([fr class]);
  for (NSString *i in gTV) if (fr == gTV[i]) who = [@"text " stringByAppendingString: i];
  if (fr == [gT tabStrip]) who = @"strip";
  printf("     %s: order %s; selected %s; keyboard %s; moves [%s]\n", step, Order(),
         [[gT selectedIdentifier] ?: @"-" UTF8String], [who UTF8String],
         [[gDel.moves componentsJoinedByString: @" "] UTF8String]);
}

static void Invariants(const char *step)
{
  char what[200];
  BOOL own = YES;
  for (NSString *i in [gT tabIdentifiers])
    {
      if (![[gTV[i] string] isEqualToString: gText[i]]) own = NO;
      if (!NSEqualRanges([gTV[i] selectedRange], [gSel[i] rangeValue])) own = NO;
      if (fabs(ScrollY(i) - [gScroll[i] doubleValue]) >= 1) own = NO;
    }
  snprintf(what, sizeof what, "%s T: each tab's text, selection and scroll are its own", step);
  Expect(what, own);
  id fr = Owner([gW firstResponder]);
  BOOL valid = fr == gW || ([fr isKindOfClass: [NSView class]] && [(NSView *)fr window] == gW
                            && ![(NSView *)fr isHiddenOrHasHiddenAncestor]);
  snprintf(what, sizeof what, "%s T: the keyboard is on the window or a shown view", step);
  Expect(what, valid);
  BOOL onlySel = YES;
  for (NSString *i in [gT tabIdentifiers])
    if ([[gT viewForTabWithIdentifier: i] isHidden] == [i isEqualToString: [gT selectedIdentifier] ?: @""]) onlySel = NO;
  snprintf(what, sizeof what, "%s T: only the selected tab's view shows", step);
  Expect(what, onlySel);
}

static BOOL OrderIs(NSArray *want) { return [[gT tabIdentifiers] isEqualToArray: want]; }

int main(void)
{
  @autoreleasepool
    {
      const char *sc = getenv("TRSCALE");
      if (sc && *sc)
        [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{ @"GSScaleFactor": [NSString stringWithUTF8String: sc] }
                                                         forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gText = [NSMutableDictionary dictionary]; gTV = [NSMutableDictionary dictionary];
      gSel = [NSMutableDictionary dictionary]; gScroll = [NSMutableDictionary dictionary];

      gW = [[KeyWindow alloc] initWithContentRect: NSMakeRect(40, 80, 600, 320) styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 320)];
      [gW setContentView: root];
      gT = [[TRTabView alloc] initWithFrame: [root bounds]];
      [gT setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [root addSubview: gT];
      gDel = [Del new];
      gT.delegate = gDel;
      NSArray *ids = @[ @"c1", @"c2", @"c3", @"c4" ];
      NSArray *titles = @[ @"Parser build", @"Release notes", @"Theme review", @"Vault checks" ];
      for (int i = 0; i < 4; i++) [gT addTabWithIdentifier: ids[i] title: titles[i] view: MakeChat(ids[i], i + 1) closable: YES];
      [gW makeKeyAndOrderFront: nil];
      Pump();
      printf("     scale pin: %s; window userSpaceScaleFactor %.2f; frame %.1f wide; tab view %.1f wide\n",
             sc && *sc ? sc : "(none)", [gW userSpaceScaleFactor], NSWidth([gW frame]), NSWidth([gT bounds]));
#ifdef GNUSTEP
      printf("     theme: %s (%s)\n", [[[GSTheme theme] name] UTF8String] ?: "?",
             [[[[GSTheme theme] bundle] bundlePath] UTF8String] ?: "built in");
#endif
      int k = 1;
      for (NSString *i in ids)
        {
          [gT selectTabWithIdentifier: i];
          [gW makeFirstResponder: gTV[i]];
          [gTV[i] setSelectedRange: NSMakeRange(k * 50, 5)];
          NSScrollView *sv = (NSScrollView *)[gT viewForTabWithIdentifier: i];
          [[sv contentView] scrollToPoint: NSMakePoint(0, k * 250)];
          [sv reflectScrolledClipView: [sv contentView]];
          gSel[i] = [NSValue valueWithRange: [gTV[i] selectedRange]];
          gScroll[i] = @(ScrollY(i));
          k++;
        }
      Expect("setup: all four tabs show at 600 pt", [[gT overflowTabIdentifiers] count] == 0);
      Expect("setup: reordering is on by default", gT.allowsReordering);

      /* K1 */
      [gT selectTabWithIdentifier: @"c2"];
      [gW makeFirstResponder: [gT tabStrip]];
      [gDel.moves removeAllObjects];
      Key(NSRightArrowFunctionKey, NSEventModifierFlagShift);
      Show("K1 Shift-Right");
      Expect("K1: c2 moves one place right; still selected; the strip keeps the keyboard; told once",
             OrderIs(@[ @"c1", @"c3", @"c2", @"c4" ]) && [[gT selectedIdentifier] isEqual: @"c2"]
             && [gW firstResponder] == [gT tabStrip] && [gDel.moves isEqualToArray: @[ @"c2->2" ]]);
      Invariants("K1");

      /* K2 */
      [gDel.moves removeAllObjects];
      Key(NSHomeFunctionKey, NSEventModifierFlagShift);
      BOOL home = OrderIs(@[ @"c2", @"c1", @"c3", @"c4" ]);
      Key(NSEndFunctionKey, NSEventModifierFlagShift);
      BOOL end = OrderIs(@[ @"c1", @"c3", @"c4", @"c2" ]);
      Key(NSRightArrowFunctionKey, NSEventModifierFlagShift);
      Show("K2 Shift-Home, Shift-End, Shift-Right at the end");
      Expect("K2: Shift-Home and Shift-End move it to the ends; Shift-Right at the end does nothing",
             home && end && OrderIs(@[ @"c1", @"c3", @"c4", @"c2" ]) && [gDel.moves isEqualToArray: @[ @"c2->0", @"c2->3" ]]);
      Invariants("K2");

      /* K3 */
      [gT selectTabWithIdentifier: @"c4"];
      [gW makeFirstResponder: gTV[@"c4"]];
      [gDel.moves removeAllObjects];
      BOOL handled = [gW performKeyEquivalent: KeyEv(NSPageUpFunctionKey, NSEventModifierFlagCommand | NSEventModifierFlagShift)];
      Pump();
      Show("K3 shortcut+Shift+PageUp");
      Expect("K3: handled; c4 moves left; its text view keeps the keyboard",
             handled && OrderIs(@[ @"c1", @"c4", @"c3", @"c2" ]) && [gW firstResponder] == gTV[@"c4"]
             && [gDel.moves isEqualToArray: @[ @"c4->1" ]]);
      Invariants("K3");

      /* D1: drag c1 past c4's and c3's middles. */
      [gDel.moves removeAllObjects];
      NSRect r1 = [gT rectForTabWithIdentifier: @"c1"], r3 = [gT rectForTabWithIdentifier: @"c3"];
      NSRect c1close = [gT closeButtonRectForTabWithIdentifier: @"c1"];
      CGFloat grabX = NSMinX(r1) + 12;   /* on the title, clear of the close button */
      if (!NSIsEmptyRect(c1close) && grabX >= NSMinX(c1close)) grabX = NSMinX(r1) + 2;
      CGFloat y = NSMidY(r1);
      CGFloat target = NSMidX(r3) + 10;
      printf("     D1: grab c1 at %.1f, drag to %.1f (c3's middle %.1f)\n", grabX, target, NSMidX(r3));
      Drag(grabX, y, @[ @(grabX + 6), @((grabX + target) / 2), @(target) ], NO);
      Show("D1 drag");
      Expect("D1: c1 lands after c4 and c3; selected; its text view has the keyboard; told once at the end",
             OrderIs(@[ @"c4", @"c3", @"c1", @"c2" ]) && [[gT selectedIdentifier] isEqual: @"c1"]
             && [gW firstResponder] == gTV[@"c1"] && [gDel.moves isEqualToArray: @[ @"c1->2" ]]);
      Invariants("D1");

      /* D2: drag c2 all the way left, then Escape. */
      [gDel.moves removeAllObjects];
      [gDel.ends removeAllObjects];
      NSArray *before = [gT tabIdentifiers];
      NSRect r2 = [gT rectForTabWithIdentifier: @"c2"];
      CGFloat g2 = NSMinX(r2) + 12;
      Drag(g2, NSMidY(r2), @[ @(g2 - 8), @(NSMinX([gT rectForTabWithIdentifier: @"c3"]) + 4), @(6) ], YES);
      Show("D2 cancelled drag");
      Expect("D2: Escape puts it back; nobody is told", [[gT tabIdentifiers] isEqualToArray: before] && [gDel.moves count] == 0);
      Expect("D2: its will is closed by a cancel (since 0.14.2)", [gDel.ends isEqualToArray: @[ @"will c2", @"cancel c2" ]]);
      Invariants("D2");

      /* D3: a 3 pt drag. */
      [gDel.moves removeAllObjects];
      before = [gT tabIdentifiers];
      NSRect r4 = [gT rectForTabWithIdentifier: @"c4"];
      Drag(NSMinX(r4) + 12, NSMidY(r4), @[ @(NSMinX(r4) + 15) ], NO);
      Show("D3 short drag");
      Expect("D3: a drag under 4 pt moves nothing", [[gT tabIdentifiers] isEqualToArray: before] && [gDel.moves count] == 0);
      Invariants("D3");

      /* D4: drag c4 past its neighbour and back to where it began. */
      [gDel.moves removeAllObjects];
      [gDel.ends removeAllObjects];
      before = [gT tabIdentifiers];
      NSString *firstId = before[0];
      NSRect rf = [gT rectForTabWithIdentifier: firstId], rn = [gT rectForTabWithIdentifier: before[1]];
      CGFloat gf = NSMinX(rf) + 12;
      Drag(gf, NSMidY(rf), @[ @(gf + 6), @(NSMidX(rn) + 10), @(gf + 1) ], NO);
      Show("D4 drag out and back");
      Expect("D4: a drag that ends where it began moves nothing; nobody is told",
             [[gT tabIdentifiers] isEqualToArray: before] && [gDel.moves count] == 0);
      Expect("D4: its will is closed by a cancel (since 0.14.2)",
             [gDel.ends isEqualToArray: @[ [@"will " stringByAppendingString: firstId], [@"cancel " stringByAppendingString: firstId] ]]);
      Invariants("D4");

      /* L1 */
      NSDictionary *saved = [gT layoutState];
      NSString *savedSel = [gT selectedIdentifier];
      NSArray *savedOrder = [gT tabIdentifiers];
      printf("     L1 saved (%s): %s\n", [NSStringFromClass([saved class]) UTF8String],
             [[[saved description] stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String]);
      printf("     L1 version: %s (%s), want 1\n", [[saved[@"version"] description] UTF8String] ?: "nil",
             [NSStringFromClass([saved[@"version"] class]) UTF8String]);
      printf("     L1 order: %s (%s), want %s\n", [[saved[@"order"] componentsJoinedByString: @","] UTF8String] ?: "nil",
             [NSStringFromClass([saved[@"order"] class]) UTF8String], [[savedOrder componentsJoinedByString: @","] UTF8String]);
      printf("     L1 selected: %s (%s), want %s\n", [[saved[@"selected"] description] UTF8String] ?: "nil",
             [NSStringFromClass([saved[@"selected"] class]) UTF8String], [savedSel UTF8String] ?: "nil");
      /* The runtime's validator, beside a known-good string dictionary on
         the same runtime: required for the state only where the control
         passes (on this toolchain's Base it says NO for any dictionary:
         plprobe2, 9db9424b). */
      BOOL ctl = [NSPropertyListSerialization propertyList: @{ @"a": @"b" } isValidForFormat: NSPropertyListXMLFormat_v1_0];
      BOOL val = [NSPropertyListSerialization propertyList: saved isValidForFormat: NSPropertyListXMLFormat_v1_0];
      printf("     L1 isValidForFormat(XML): control {a = b} %d; saved state %d\n", ctl, val);
      if (ctl)
        Expect("L1: the runtime's validator accepts the saved state (its control passes)", val);
      else
        printf("     L1 RUNTIME LIMIT: this runtime's isValidForFormat: rejects a known-good string dictionary;"
               " the state's validity isn't taken from it here\n");
      /* The schema, exactly. */
      NSSet *keys = [NSSet setWithArray: [saved allKeys]];
      BOOL keysOK = [keys isSubsetOfSet: [NSSet setWithObjects: @"version", @"order", @"selected", nil]]
                    && [keys containsObject: @"version"] && [keys containsObject: @"order"];
      for (id k in saved) if (![k isKindOfClass: [NSString class]]) keysOK = NO;
      Expect("L1: string keys, only version, order and (optional) selected", keysOK);
      Expect("L1: version is the number 1", [saved[@"version"] isKindOfClass: [NSNumber class]] && [saved[@"version"] isEqual: @1]);
      NSArray *ord = saved[@"order"];
      BOOL ordOK = [ord isKindOfClass: [NSArray class]] && [[NSSet setWithArray: ord] count] == [ord count];
      for (id x in ord) if (![x isKindOfClass: [NSString class]]) ordOK = NO;
      Expect("L1: order is a list of distinct strings, the tabs' order", ordOK && [ord isEqualToArray: savedOrder]);
      Expect("L1: selected is a string in order, the selected tab",
             [saved[@"selected"] isKindOfClass: [NSString class]] && [ord containsObject: saved[@"selected"]]
             && [saved[@"selected"] isEqual: savedSel]);
      /* Written as XML and read back, as an app saving it would. */
      NSError *werr = nil, *rerr = nil;
      NSData *xml = [NSPropertyListSerialization dataWithPropertyList: saved format: NSPropertyListXMLFormat_v1_0
                                                              options: 0 error: &werr];
      NSPropertyListFormat fmt = 0;
      id back = xml ? [NSPropertyListSerialization propertyListWithData: xml options: NSPropertyListImmutable
                                                                 format: &fmt error: &rerr] : nil;
      printf("     L1 XML: %lu bytes; write error %s; read error %s; read format %s; read back %s\n", (unsigned long)[xml length],
             werr ? [[werr description] UTF8String] : "none", rerr ? [[rerr description] UTF8String] : "none",
             !back ? "-" : fmt == NSPropertyListXMLFormat_v1_0 ? "xml" : "other", back ? [NSStringFromClass([back class]) UTF8String] : "nil");
      Expect("L1: it writes as XML and reads back without error, as XML, equal",
             xml != nil && werr == nil && back != nil && rerr == nil && fmt == NSPropertyListXMLFormat_v1_0 && [back isEqual: saved]);
      [gT moveTabWithIdentifier: @"c2" toIndex: 0];
      [gT selectTabWithIdentifier: @"c3"];
      [gW makeFirstResponder: gTV[@"c3"]];
      /* Restored from the state as read back from XML. */
      BOOL restored = [back isKindOfClass: [NSDictionary class]] && [gT restoreLayoutState: back];
      Pump();
      Show("L1 restored");
      Expect("L1: restore from the decoded state puts the order and the selection back, YES",
             restored && [[gT tabIdentifiers] isEqualToArray: savedOrder] && [[gT selectedIdentifier] isEqual: savedSel]);
      /* A malformed member (NSNull in order) is refused and changes nothing. */
      NSArray *oN = [gT tabIdentifiers];
      NSString *sN = [gT selectedIdentifier];
      id kN = [gW firstResponder];
      NSUInteger mN = [gDel.moves count];
      BOOL nul = [gT restoreLayoutState: @{ @"version": @1, @"order": @[ @"c1", [NSNull null] ], @"selected": @"c1" }];
      Pump();
      Expect("L1: a state with NSNull in order returns NO and changes nothing",
             !nul && [[gT tabIdentifiers] isEqualToArray: oN] && [[gT selectedIdentifier] isEqual: sN]
             && [gW firstResponder] == kN && [gDel.moves count] == mN);
      Invariants("L1");

      /* L2 */
      NSArray *bad = @[ (id)@"not a dictionary",
                        @{ @"version": @2, @"order": savedOrder },
                        @{ @"version": @1, @"order": @"c1,c2" },
                        @{ @"version": @1, @"order": @[ @"c1", @"c1" ] },
                        @{ @"version": @1, @"order": @[ @"c1", @5 ] },
                        @{ @"version": @1, @"order": savedOrder, @"selected": @5 } ];
      NSArray *o0 = [gT tabIdentifiers];
      NSString *s0 = [gT selectedIdentifier];
      id k0 = [gW firstResponder];
      BOOL allNo = YES, unchanged = YES;
      for (id state in bad)
        {
          if ([gT restoreLayoutState: state]) allNo = NO;
          if (![[gT tabIdentifiers] isEqualToArray: o0] || ![[gT selectedIdentifier] isEqual: s0] || [gW firstResponder] != k0)
            unchanged = NO;
        }
      Show("L2 unreadable states");
      Expect("L2: each unreadable state returns NO and changes nothing", allNo && unchanged);
      Invariants("L2");

      /* L3 */
      BOOL ok3 = [gT restoreLayoutState: @{ @"version": @1, @"order": @[ @"zz", @"c4", @"c2" ], @"selected": @"c4" }];
      Pump();
      NSMutableArray *rest = [o0 mutableCopy];
      [rest removeObject: @"c4"]; [rest removeObject: @"c2"];
      NSArray *want3 = [@[ @"c4", @"c2" ] arrayByAddingObjectsFromArray: rest];
      Show("L3 partial state");
      Expect("L3: unknown ignored, listed first, the rest after in their order, selected c4",
             ok3 && [[gT tabIdentifiers] isEqualToArray: want3] && [[gT selectedIdentifier] isEqual: @"c4"]);
      Invariants("L3");

      /* L4 */
      NSArray *o4 = [gT tabIdentifiers];
      BOOL ok4 = [gT restoreLayoutState: @{ @"version": @1, @"order": @[ @"x1", @"x2" ], @"selected": @"x1" }];
      TRTabView *empty = [[TRTabView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
      Expect("L4: a state with none of its tabs changes nothing, YES; an empty view's state has no selected",
             ok4 && [[gT tabIdentifiers] isEqualToArray: o4] && [[empty layoutState][@"order"] count] == 0
             && [empty layoutState][@"selected"] == nil);
      Invariants("L4");

      /* O1: narrow it. */
      [gW setContentSize: NSMakeSize(380, 320)];
      [gT setFrame: [[gW contentView] bounds]];
      Pump();
      [gT selectTabWithIdentifier: @"c2"];
      [gW makeFirstResponder: [gT tabStrip]];
      [gDel.moves removeAllObjects];
      Key(NSEndFunctionKey, NSEventModifierFlagShift);
      Show("O1 380 pt, Shift-End");
      Expect("O1: at 380 pt the strip overflows; Shift-End moves c2 last; it still shows",
             [[gT overflowTabIdentifiers] count] > 0 && [[[gT tabIdentifiers] lastObject] isEqual: @"c2"]
             && [[gT shownTabIdentifiers] containsObject: @"c2"] && [gDel.moves count] == 1);
      printf("     O1: tab view %.1f wide; shown %s; overflow %s\n", NSWidth([gT bounds]),
             [[[gT shownTabIdentifiers] componentsJoinedByString: @","] UTF8String],
             [[[gT overflowTabIdentifiers] componentsJoinedByString: @","] UTF8String]);
      Invariants("O1");

      [gW setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [gW close];
      printf("%s\n", gFail ? "TABREORDER FAIL" : "TABREORDER OK");
    }
  return gFail ? 1 : 0;
}
