/* TRTabView: chat tabs inside a view (headless; aimanager-next #14185/#14190).
   A 380 pt window, four closable tabs ("Parser build", "Release notes",
   "Theme review", "Vault checks"), each a scrolled NSTextView with its own
   200 lines; the "+" button on. Clicks and keys go through NSApp's event
   queue (-postEvent:atStart:, then -nextEventMatchingMask: and
   -sendEvent:), as the user's do; the shortcut goes to the window's
   -performKeyEquivalent:, which is where NSApp sends it.
   O1 at 380 pt the strip overflows: some tabs are in the overflow menu,
      the selected one shows;
   M  showsOverflowCount: the overflow button reads "2 more", counts a tab
      added at the same width, keeps its width, and is the dots again where
      a tab and the words don't both fit; off, every rect is as it was;
   O2 choosing a hidden tab from the overflow menu selects it and shows
      it in the strip; the menu lists every tab, the selected one checked;
   R  each tab is given its own caret, selection and scroll offset;
   C1 a click on a tab selects it, shows only its view, and gives the
      keyboard back to its text view, with its selection and scroll;
   K1 with the strip focused: Right, Left, End, Home and a wrapping Left
      select as they should, and the strip keeps the keyboard;
   K2 the shortcut (Command, Ctrl on GNUstep) with PageDown from inside a
      text view selects the next tab and gives it the keyboard;
   X1 a click on an inactive tab's close button closes it; the selection,
      the active text view's keyboard, selection and scroll stay;
   X2 a close the delegate refuses changes nothing;
   A1 "+" asks the delegate, which adds and selects a fifth tab; it shows;
   X3 closing the selected tab while its text view has the keyboard
      selects a neighbour and gives that one the keyboard;
   X4 closing every tab leaves the keyboard on something valid (the window
      or a shown view in it), and no selection;
   H  the pointer coming onto a tab doesn't free its tooltip's tracking
      rect while the window may still be asking the strip's rects;
   T  every remaining tab's text is unchanged after each step, and the
      keyboard is never in a hidden view.
   TRSCALE pins GSScaleFactor before NSApplication starts; the theme and
   the scale in effect are printed. Prints TABVIEW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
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
@property (nonatomic) BOOL veto;
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@property (nonatomic, copy) NSView *(^make)(NSString *ident);
@end
@implementation Del
- (instancetype)init { if ((self = [super init])) _log = [NSMutableArray array]; return self; }
- (void)tabView:(TRTabView *)t didSelectTabWithIdentifier:(NSString *)i { (void)t; [_log addObject: [@"select " stringByAppendingString: i]]; }
- (BOOL)tabView:(TRTabView *)t shouldCloseTabWithIdentifier:(NSString *)i
{
  (void)t;
  [_log addObject: [NSString stringWithFormat: @"should-close %@ -> %@", i, _veto ? @"NO" : @"YES"]];
  return !_veto;
}
- (void)tabView:(TRTabView *)t didCloseTabWithIdentifier:(NSString *)i view:(NSView *)v
{
  (void)t; (void)v;
  [_log addObject: [@"closed " stringByAppendingString: i]];
}
- (void)tabViewAddTab:(TRTabView *)t
{
  [_log addObject: @"add"];
  [t addTabWithIdentifier: @"c5" title: @"New chat" view: _make(@"c5") closable: YES];
  [t selectTabWithIdentifier: @"c5"];
}
@end

static KeyWindow *gW;
static TRTabView *gT;
static NSMutableDictionary<NSString *, NSString *> *gText;      /* ident -> its text */
static NSMutableDictionary<NSString *, NSTextView *> *gTV;     /* ident -> its text view */
static NSMutableDictionary<NSString *, NSValue *> *gSel;       /* ident -> its selection */
static NSMutableDictionary<NSString *, NSNumber *> *gScroll;   /* ident -> its scroll y */

static void Pump(void)
{
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]) != nil)
    [NSApp sendEvent: e];
}

/* Posts the event and delivers the queue up to and including it. */
static void Deliver(NSEvent *ev)
{
  [NSApp postEvent: ev atStart: NO];
  for (int i = 0; i < 50; i++)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) break;
      [NSApp sendEvent: e];
      if ([e type] == [ev type] && [e timestamp] == [ev timestamp]) break;
    }
}

static NSTimeInterval gStamp = 1000;
static void Click(NSRect r)   /* r in the tab view's coordinates */
{
  NSPoint p = [gT convertPoint: NSMakePoint(NSMidX(r), NSMidY(r)) toView: nil];
  NSEvent *d = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p modifierFlags: 0 timestamp: ++gStamp
                              windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
  NSEvent *u = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: p modifierFlags: 0 timestamp: ++gStamp
                              windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0];
  /* Both queued before either is delivered, as a real click arrives: a
     press on a tab waits in the strip's drag loop for its release. */
  [NSApp postEvent: d atStart: NO];
  Deliver(u);
}

static NSEvent *KeyEv(unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: ++gStamp
                      windowNumber: [gW windowNumber] context: nil characters: s charactersIgnoringModifiers: s
                         isARepeat: NO keyCode: 0];
}
static void Key(unichar c) { Deliver(KeyEv(c, 0)); }

static id Owner(id r)
{
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) return [(NSText *)r delegate];
  return r;
}

static NSView *MakeChat(NSString *ident, int n)
{
  NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 380, 240)];
  [sv setHasVerticalScroller: YES];
  NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 360, 240)];
  [tv setVerticallyResizable: YES];
  [tv setAutoresizingMask: NSViewWidthSizable];
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < 200; i++) [s appendFormat: @"Chat %d (%@), line %d: a made-up message.\n", n, ident, i];
  [tv setString: s];
  [sv setDocumentView: tv];
  gText[ident] = [s copy];
  gTV[ident] = tv;
  return sv;
}

static CGFloat ScrollY(NSString *ident)
{
  return NSMinY([[(NSScrollView *)[gT viewForTabWithIdentifier: ident] contentView] bounds]);
}

static const char *Str(NSArray *a) { return [[a componentsJoinedByString: @","] UTF8String]; }

static void Show(const char *step)
{
  id fr = [gW firstResponder];
  NSString *who = @"window";
  for (NSString *i in gTV) if (fr == gTV[i]) who = [@"text " stringByAppendingString: i];
  if (fr == [gT tabStrip]) who = @"strip";
  else if (fr != gW && [who isEqualToString: @"window"]) who = NSStringFromClass([fr class]);
  printf("     %s: selected %s; shown %s; overflow %s; keyboard %s\n", step, [[gT selectedIdentifier] ?: @"-" UTF8String],
         Str([gT shownTabIdentifiers]), Str([gT overflowTabIdentifiers]), [who UTF8String]);
}

/* T: every remaining tab's text is unchanged; the keyboard isn't hidden. */
static void Invariants(const char *step)
{
  char what[200];
  BOOL same = YES;
  for (NSString *i in [gT tabIdentifiers]) if (gTV[i] && ![[gTV[i] string] isEqualToString: gText[i]]) same = NO;
  snprintf(what, sizeof what, "%s T: every remaining tab's text is unchanged", step);
  Expect(what, same);
  id fr = Owner([gW firstResponder]);
  BOOL valid = fr == gW || ([fr isKindOfClass: [NSView class]] && [(NSView *)fr window] == gW
                            && ![(NSView *)fr isHiddenOrHasHiddenAncestor]);
  snprintf(what, sizeof what, "%s T: the keyboard is on the window or a shown view in it", step);
  Expect(what, valid);
  BOOL onlySelected = YES;
  for (NSString *i in [gT tabIdentifiers])
    if ([[gT viewForTabWithIdentifier: i] isHidden] == [i isEqualToString: [gT selectedIdentifier]]) onlySelected = NO;
  snprintf(what, sizeof what, "%s T: only the selected tab's view shows", step);
  Expect(what, onlySelected);
}

static BOOL Retained(NSString *i)
{
  NSRange want = [gSel[i] rangeValue], got = [gTV[i] selectedRange];
  BOOL ok = NSEqualRanges(want, got) && fabs(ScrollY(i) - [gScroll[i] doubleValue]) < 1;
  printf("     %s: selection %lu+%lu (want %lu+%lu), scroll %.1f (want %.1f)\n", [i UTF8String],
         (unsigned long)got.location, (unsigned long)got.length, (unsigned long)want.location, (unsigned long)want.length,
         ScrollY(i), [gScroll[i] doubleValue]);
  return ok;
}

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
      char what[200];

      gW = [[KeyWindow alloc] initWithContentRect: NSMakeRect(40, 80, 380, 320) styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 380, 320)];
      [gW setContentView: root];
      gT = [[TRTabView alloc] initWithFrame: [root bounds]];
      [gT setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [root addSubview: gT];
      Del *del = [Del new];
      del.make = ^NSView *(NSString *ident) { return MakeChat(ident, 5); };
      gT.delegate = del;
      gT.showsAddButton = YES;
      NSArray *ids = @[ @"c1", @"c2", @"c3", @"c4" ];
      NSArray *titles = @[ @"Parser build", @"Release notes", @"Theme review", @"Vault checks" ];
      for (int i = 0; i < 4; i++) [gT addTabWithIdentifier: ids[i] title: titles[i] view: MakeChat(ids[i], i + 1) closable: YES];
      [gW makeKeyAndOrderFront: nil];
      Pump();

      printf("     scale pin: %s; window userSpaceScaleFactor %.2f; frame %.1f wide\n", sc && *sc ? sc : "(none)",
             [gW userSpaceScaleFactor], NSWidth([gW frame]));
#ifdef GNUSTEP
      printf("     theme: %s (%s); text background luminance %.2f\n", [[[GSTheme theme] name] UTF8String] ?: "?",
             [[[[GSTheme theme] bundle] bundlePath] UTF8String] ?: "built in",
             [[[NSColor textBackgroundColor] colorUsingColorSpaceName: NSCalibratedWhiteColorSpace] whiteComponent]);
#endif
      printf("     strip %.1f high; tab view %.1f wide\n", [gT stripHeight], NSWidth([gT bounds]));
      Show("loaded");

      /* O1 */
      Expect("O1: at 380 pt some tabs are in the overflow menu", [[gT overflowTabIdentifiers] count] > 0
             && [[gT shownTabIdentifiers] count] + [[gT overflowTabIdentifiers] count] == 4);
      Expect("O1: the selected tab shows in the strip", [[gT shownTabIdentifiers] containsObject: [gT selectedIdentifier] ?: @""]);
      Expect("O1: the overflow and add buttons are laid out", !NSIsEmptyRect([gT overflowButtonRect]) && !NSIsEmptyRect([gT addButtonRect]));
      for (NSString *i in [gT shownTabIdentifiers])
        {
          NSRect r = [gT rectForTabWithIdentifier: i];
          printf("     %s at %.1f..%.1f, close %s\n", [i UTF8String], NSMinX(r), NSMaxX(r),
                 NSIsEmptyRect([gT closeButtonRectForTabWithIdentifier: i]) ? "no" : "yes");
        }
      BOOL inside = YES;
      for (NSString *i in [gT shownTabIdentifiers]) if (NSMaxX([gT rectForTabWithIdentifier: i]) > NSWidth([gT bounds]) + 0.5) inside = NO;
      if (NSMaxX([gT addButtonRect]) > NSWidth([gT bounds]) + 0.5) inside = NO;
      Expect("O1: every shown tab and button is inside the strip", inside);

      /* M: the overflow button says how many (showsOverflowCount) */
      {
        NSRect dots = [gT overflowButtonRect], first = [gT rectForTabWithIdentifier: [[gT shownTabIdentifiers] firstObject]];
        NSString *sel = [gT selectedIdentifier];
        Expect("M0: off, the button is the dots", !gT.showsOverflowCount && gT.overflowTitle == nil);
        gT.showsOverflowCount = YES;
        Pump();
        NSUInteger n = [[gT overflowTabIdentifiers] count];
        NSString *want = [NSString stringWithFormat: @"%lu more", (unsigned long)n];
        printf("     M1: %s, %.0f wide (the dots: %.0f); shown %s\n", [gT.overflowTitle UTF8String] ?: "-", NSWidth([gT overflowButtonRect]),
               NSWidth(dots), Str([gT shownTabIdentifiers]));
        Expect("M1: it reads the number of tabs that aren't shown", n > 0 && [gT.overflowTitle isEqual: want]);
        CGFloat w = [want sizeWithAttributes: @{ NSFontAttributeName: [NSFont systemFontOfSize: [NSFont systemFontSize]] }].width;
        Expect("M1: and is wide enough for it", NSWidth([gT overflowButtonRect]) >= w);
        Expect("M1: the selected tab still shows, and every button is inside the strip", [[gT shownTabIdentifiers] containsObject: sel]
               && NSMaxX([gT addButtonRect]) <= NSWidth([gT bounds]) + 0.5 && NSMinX([gT addButtonRect]) >= NSMaxX([gT overflowButtonRect]) - 0.5);
        Expect("M1: its menu says what it lists", [[[gT overflowMenu] title] hasPrefix: want] && [[gT overflowMenu] numberOfItems] == 4);
        CGFloat before = NSWidth([gT overflowButtonRect]);
        [gT addTabWithIdentifier: @"c5" title: @"One more" view: MakeChat(@"c5", 9) closable: YES];
        [gT selectTabWithIdentifier: sel];
        Pump();
        Expect("M2: a tab added at the same width counts", [[gT overflowTabIdentifiers] count] == n + 1
               && [gT.overflowTitle isEqual: ([NSString stringWithFormat: @"%lu more", (unsigned long)n + 1])]);
        Expect("M2: and the button keeps its width", fabs(NSWidth([gT overflowButtonRect]) - before) < 0.5);
        [gT closeTabWithIdentifier: @"c5"];
        Pump();
        Expect("M2: closed, it's as before", [gT.overflowTitle isEqual: want]);
        NSRect was = [gT frame];
        [gT setAutoresizingMask: 0];
        [gT setFrame: NSMakeRect(NSMinX(was), NSMinY(was), gT.minimumTabWidth + 60, NSHeight(was))];
        Pump();
        Expect("M3: no room for a tab and the words: the dots", gT.overflowTitle == nil && NSWidth([gT overflowButtonRect]) == NSWidth(dots)
               && [[gT shownTabIdentifiers] isEqual: @[ sel ]]);
        [gT setFrame: was];
        [gT setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
        gT.showsOverflowCount = NO;
        Pump();
        Expect("M4: off again, every rect is as it was", NSEqualRects([gT overflowButtonRect], dots)
               && NSEqualRects([gT rectForTabWithIdentifier: [[gT shownTabIdentifiers] firstObject]], first));
      }

      /* O2 */
      NSString *hidden = [[gT overflowTabIdentifiers] firstObject];
      NSMenu *menu = [gT overflowMenu];
      NSInteger at = -1, checked = 0;
      id checkedIdent = nil;
      for (NSInteger k = 0; k < [menu numberOfItems]; k++)
        {
          NSMenuItem *mi = [menu itemAtIndex: k];
          if ([[mi representedObject] isEqual: hidden]) at = k;
          if ([mi state] == NSControlStateValueOn) { checked++; checkedIdent = [mi representedObject]; }
        }
      printf("     O2: menu %ld items, %ld checked (%s), hidden %s at %ld\n", (long)[menu numberOfItems], (long)checked,
             [[checkedIdent description] UTF8String] ?: "-", [hidden UTF8String] ?: "-", (long)at);
      Expect("O2: the overflow menu lists every tab, the selected one checked",
             [menu numberOfItems] == 4 && checked == 1 && [checkedIdent isEqual: [gT selectedIdentifier]]);
      if (at >= 0) [menu performActionForItemAtIndex: at];
      Pump();
      Show("O2 chose the hidden tab");
      snprintf(what, sizeof what, "O2: choosing hidden %s selects it and shows it in the strip", hidden ? [hidden UTF8String] : "-");
      Expect(what, hidden != nil && [[gT selectedIdentifier] isEqual: hidden] && [[gT shownTabIdentifiers] containsObject: hidden]);
      Invariants("O2");

      /* R: each tab its own caret, selection and scroll. */
      int k = 1;
      for (NSString *i in ids)
        {
          [gT selectTabWithIdentifier: i];
          [gW makeFirstResponder: gTV[i]];
          [gTV[i] setSelectedRange: NSMakeRange(k * 40, 7)];
          [[(NSScrollView *)[gT viewForTabWithIdentifier: i] contentView] scrollToPoint: NSMakePoint(0, k * 300)];
          [(NSScrollView *)[gT viewForTabWithIdentifier: i] reflectScrolledClipView:
             [(NSScrollView *)[gT viewForTabWithIdentifier: i] contentView]];
          gSel[i] = [NSValue valueWithRange: [gTV[i] selectedRange]];
          gScroll[i] = @(ScrollY(i));
          k++;
        }
      /* Back to c1 by code; the keyboard was in c4's text view, so it goes to c1's. */
      [gT selectTabWithIdentifier: @"c1"];
      Pump();
      Show("R set");
      Invariants("R");

      /* C1: click c2 (shown or not: select via its rect if shown, else the menu). */
      NSString *target = [[gT shownTabIdentifiers] containsObject: @"c2"] ? @"c2" : [[gT shownTabIdentifiers] lastObject];
      if ([target isEqual: [gT selectedIdentifier]])
        for (NSString *i in [gT shownTabIdentifiers]) if (![i isEqual: [gT selectedIdentifier]]) { target = i; break; }
      NSRect tr = [gT rectForTabWithIdentifier: target];
      NSRect cr = [gT closeButtonRectForTabWithIdentifier: target];
      NSRect hit = tr;
      if (!NSIsEmptyRect(cr)) hit.size.width = NSMinX(cr) - NSMinX(tr) - 2;   /* the title, not the close button */
      Click(hit);
      Show("C1 clicked a tab");
      snprintf(what, sizeof what, "C1: a click on %s selects it", [target UTF8String]);
      Expect(what, [[gT selectedIdentifier] isEqual: target]);
      snprintf(what, sizeof what, "C1: and gives its text view the keyboard, with its selection and scroll");
      Expect(what, [gW firstResponder] == gTV[target] && Retained(target));
      Invariants("C1");

      /* K1: the strip focused. */
      [gW makeFirstResponder: [gT tabStrip]];
      NSArray *order = [gT tabIdentifiers];
      NSUInteger s0 = [order indexOfObject: [gT selectedIdentifier]];
      Key(NSRightArrowFunctionKey);
      BOOL r1 = [[gT selectedIdentifier] isEqual: order[(s0 + 1) % 4]];
      Key(NSLeftArrowFunctionKey);
      BOOL r2 = [[gT selectedIdentifier] isEqual: order[s0]];
      Key(NSEndFunctionKey);
      BOOL r3 = [[gT selectedIdentifier] isEqual: [order lastObject]];
      Key(NSHomeFunctionKey);
      BOOL r4 = [[gT selectedIdentifier] isEqual: order[0]];
      Key(NSLeftArrowFunctionKey);
      BOOL r5 = [[gT selectedIdentifier] isEqual: [order lastObject]];
      Show("K1 keys");
      printf("     K1: right %d, left %d, end %d, home %d, wrap %d\n", r1, r2, r3, r4, r5);
      Expect("K1: Right, Left, End, Home and a wrapping Left select as they should", r1 && r2 && r3 && r4 && r5);
      Expect("K1: the strip keeps the keyboard", [gW firstResponder] == [gT tabStrip]);
      Expect("K1: the selected tab shows in the strip", [[gT shownTabIdentifiers] containsObject: [gT selectedIdentifier]]);
      Invariants("K1");

      /* K2: the shortcut from inside a text view. */
      [gT selectTabWithIdentifier: @"c1"];
      [gW makeFirstResponder: gTV[@"c1"]];
      gSel[@"c1"] = [NSValue valueWithRange: [gTV[@"c1"] selectedRange]];
      BOOL handled = [gW performKeyEquivalent: KeyEv(NSPageDownFunctionKey, NSEventModifierFlagCommand)];
      Pump();
      Show("K2 shortcut");
      Expect("K2: the shortcut with PageDown is handled", handled);
      Expect("K2: it selects the next tab and gives its text view the keyboard",
             [[gT selectedIdentifier] isEqual: @"c2"] && [gW firstResponder] == gTV[@"c2"] && Retained(@"c2"));
      Invariants("K2");

      /* X1: close an inactive tab by its close button. */
      [gT selectTabWithIdentifier: @"c1"];
      [gW makeFirstResponder: gTV[@"c1"]];
      [gTV[@"c1"] setSelectedRange: NSMakeRange(123, 4)];
      gSel[@"c1"] = [NSValue valueWithRange: [gTV[@"c1"] selectedRange]];
      gScroll[@"c1"] = @(ScrollY(@"c1"));
      NSString *victim = nil;
      for (NSString *i in [gT shownTabIdentifiers])
        if (![i isEqual: @"c1"] && !NSIsEmptyRect([gT closeButtonRectForTabWithIdentifier: i])) { victim = i; break; }
      if (victim == nil)
        {
          printf("UNSUPPORTED X1: no shown inactive tab with a close button\n");
          gFail++;
        }
      else
        {
          Click([gT closeButtonRectForTabWithIdentifier: victim]);
          Show("X1 closed an inactive tab");
          snprintf(what, sizeof what, "X1: %s is closed, and the delegate was asked and told", [victim UTF8String]);
          Expect(what, ![[gT tabIdentifiers] containsObject: victim]
                       && [del.log containsObject: [NSString stringWithFormat: @"should-close %@ -> YES", victim]]
                       && [del.log containsObject: [@"closed " stringByAppendingString: victim]]);
          Expect("X1: c1 stays selected, its text view keeps the keyboard, selection and scroll",
                 [[gT selectedIdentifier] isEqual: @"c1"] && [gW firstResponder] == gTV[@"c1"] && Retained(@"c1"));
          Invariants("X1");
        }

      /* X2: a refused close. */
      del.veto = YES;
      NSArray *before = [gT tabIdentifiers];
      NSString *refused = [before lastObject];
      BOOL closed = [gT closeTabWithIdentifier: refused];
      Pump();
      Show("X2 refused close");
      Expect("X2: a refused close changes nothing", !closed && [[gT tabIdentifiers] isEqualToArray: before]
             && [[gT selectedIdentifier] isEqual: @"c1"] && [gW firstResponder] == gTV[@"c1"] && Retained(@"c1"));
      Invariants("X2");
      del.veto = NO;

      /* A1: "+" */
      Click([gT addButtonRect]);
      Pump();
      Show("A1 added");
      Expect("A1: \"+\" asks the delegate, which adds and selects a fifth tab that shows",
             [del.log containsObject: @"add"] && [[gT selectedIdentifier] isEqual: @"c5"]
             && [[gT shownTabIdentifiers] containsObject: @"c5"]);
      Invariants("A1");

      /* X3: close the selected tab while its text view has the keyboard. */
      [gW makeFirstResponder: gTV[@"c5"]];
      NSArray *pre = [gT tabIdentifiers];
      NSUInteger at5 = [pre indexOfObject: @"c5"];
      NSString *neighbour = at5 + 1 < [pre count] ? pre[at5 + 1] : pre[at5 - 1];
      [gT closeTabWithIdentifier: @"c5"];
      Pump();
      Show("X3 closed the selected tab");
      snprintf(what, sizeof what, "X3: its neighbour %s is selected and its text view has the keyboard", [neighbour UTF8String]);
      Expect(what, [[gT selectedIdentifier] isEqual: neighbour] && Owner([gW firstResponder]) == gTV[neighbour]);
      Invariants("X3");

      /* X4: close them all. */
      for (NSString *i in [[gT tabIdentifiers] copy])
        {
          [gW makeFirstResponder: gTV[[gT selectedIdentifier]]];
          [gT closeTabWithIdentifier: i];
          Pump();
        }
      Show("X4 closed every tab");
      Expect("X4: no tabs, no selection", [[gT tabIdentifiers] count] == 0 && [gT selectedIdentifier] == nil);
      Invariants("X4");

      /* Z0: size A, then empty, a tab added while empty, then A again by
         -setFrame: (the size the view last laid out at): the new tab has
         a place in the strip and a click on it reaches the tab strip and
         selects it. */
      {
        NSRect A = [gT frame];
        [gT addTabWithIdentifier: @"z1" title: @"Before empty" view: MakeChat(@"z1", 2) closable: YES];
        Pump();
        [gT setFrame: NSMakeRect(NSMinX(A), NSMinY(A), 0, 0)];
        [gT addTabWithIdentifier: @"z2" title: @"Added empty" view: MakeChat(@"z2", 3) closable: YES];
        [gT setFrame: A];
        Pump();
        NSRect r = [gT rectForTabWithIdentifier: @"z2"];
        NSPoint p = NSMakePoint(NSMidX(r), NSMidY(r));
        NSView *cv = [gW contentView], *sup = [cv superview];   /* -hitTest: takes the superview's coordinates */
        NSPoint wp0 = [gT convertPoint: p toView: nil];
        NSView *hit = NSIsEmptyRect(r) ? nil : [cv hitTest: sup ? [sup convertPoint: wp0 fromView: nil] : wp0];
        printf("     Z0 A %s; z2 rect %s; shown %s; hit %s\n", [NSStringFromRect(A) UTF8String], [NSStringFromRect(r) UTF8String],
               [[[gT shownTabIdentifiers] componentsJoinedByString: @","] UTF8String], hit ? [NSStringFromClass([hit class]) UTF8String] : "nil");
        fflush(stdout);
        Expect("Z0: a tab added while empty has a non-empty strip rect when the old size comes back",
               !NSIsEmptyRect(r) && [[gT shownTabIdentifiers] containsObject: @"z2"]);
        Expect("Z0: the point in its middle hits the tab strip", hit == [gT tabStrip]);
        if (hit == [gT tabStrip])
          {
            NSPoint wp = [gT convertPoint: p toView: nil];
            NSEvent *dn = [NSEvent mouseEventWithType: NSLeftMouseDown location: wp modifierFlags: 0 timestamp: 0
                                         windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
            NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: wp modifierFlags: 0 timestamp: 0
                                         windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0];
            [NSApp postEvent: up atStart: NO];
            [gW sendEvent: dn];
            Pump();
          }
        Expect("Z0: a click on it selects it", [[gT selectedIdentifier] isEqual: @"z2"]);
      }

#ifdef GNUSTEP
      /* H: the pointer comes onto a tab with a tooltip */
      {
        [gT setToolTip: @"The whole name" forTabWithIdentifier: [gT selectedIdentifier]];
        Pump();
        NSView *strip = [gT tabStrip];
        __weak id tip = nil;
        NSUInteger before = 0;
        @autoreleasepool { NSArray *a = [strip valueForKey: @"_tracking_rects"]; before = [a count]; tip = [a lastObject]; }
        NSRect r = [gT rectForTabWithIdentifier: [gT selectedIdentifier]];
        NSEvent *mv = [NSEvent mouseEventWithType: NSMouseMoved location: [gT convertPoint: NSMakePoint(NSMidX(r), NSMidY(r)) toView: nil]
                                    modifierFlags: 0 timestamp: 0 windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 0 pressure: 0];
        @autoreleasepool { [strip mouseMoved: mv]; }
        Expect("H: the tooltips' rects outlive the event that brings the pointer in", before == 2 && tip != nil);
        Pump();
        @autoreleasepool { Expect("H: and there's one for each afterwards", [[strip valueForKey: @"_tracking_rects"] count] == before); }
      }
#endif

      [gW setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [gW close];
      printf("%s\n", gFail ? "TABVIEW FAIL" : "TABVIEW OK");
    }
  return gFail ? 1 : 0;
}
