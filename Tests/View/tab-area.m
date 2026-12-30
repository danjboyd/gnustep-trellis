/* TRTabArea: groups side by side, nested, saved (headless; aimanager-next
   #14185/#14190, Daniel #14474 step 2). A 900x500 window, four chats each a
   scrolled NSTextView with its own text, selection and scroll.
   S1 moving c2 beside c1 at the right edge makes two groups side by side
      (c1,c3,c4 | c2), c2 selected in the new one, its text view keeps the
      keyboard;
   S2 c3 below c2: a column inside the right half (nested split);
   M1 the shortcut with Option and Left from inside c3 moves it to the
      group on its left; the emptied group goes and its space with it;
   M2 with Option and Up where there's no group above: nothing moves;
   M3 moving a group's only tab beside itself is NO and changes nothing;
   D1 dragging c4's tab off its strip onto the right group's strip moves it
      there; dragging onto the right quarter of a group splits it;
   D2 such a drag cancelled with Escape changes nothing;
   C1 closing a group's last tab removes the group; the last group stays
      when it empties;
   L1 layoutState round trip: groups, splits, fractions (within 0.01),
      order and selection come back;
   L2 unreadable states (version 2, a split with one child, fractions that
      don't sum to 1, a repeated id, a wrong type) return NO and change
      nothing;
   L3 a state with unknown ids drops them; unlisted tabs go to the first
      group;
   T  after every step: each chat's text, selection and scroll are its own,
      every view still lives in exactly one group, the keyboard is on the
      window or a shown view.
   Prints TABAREA OK. */
#import <AppKit/AppKit.h>
#import "TRTabArea.h"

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

@interface Del : NSObject <TRTabAreaDelegate>
@property (nonatomic) int changes;
@end
@implementation Del
- (void)tabAreaLayoutDidChange:(TRTabArea *)a { (void)a; _changes++; }
@end

static KeyWindow *gW;
static TRTabArea *gA;
static Del *gDel;
static NSMutableDictionary<NSString *, NSString *> *gText;
static NSMutableDictionary<NSString *, NSTextView *> *gTV;
static NSMutableDictionary<NSString *, NSScrollView *> *gSV;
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

/* Area coordinates to window coordinates. */
static NSPoint W(NSPoint p) { return [gA convertPoint: p toView: nil]; }

static void Drag(NSPoint from, NSArray<NSValue *> *through, BOOL escape)
{
  [NSApp postEvent: Mouse(NSEventTypeLeftMouseDown, W(from)) atStart: NO];
  for (NSValue *v in through) [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, W([v pointValue])) atStart: NO];
  if (escape) [NSApp postEvent: KeyEv(0x1b, 0) atStart: NO];
  NSPoint last = [through count] ? [[through lastObject] pointValue] : from;
  [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, W(last)) atStart: NO];
  Pump();
}

static NSView *MakeChat(NSString *ident, int n)
{
  NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
  [sv setHasVerticalScroller: YES];
  NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 380, 300)];
  [tv setVerticallyResizable: YES];
  [tv setAutoresizingMask: NSViewWidthSizable];
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < 200; i++) [s appendFormat: @"Draft %d (%@), line %d: made-up text.\n", n, ident, i];
  [tv setString: s];
  [sv setDocumentView: tv];
  gText[ident] = [s copy]; gTV[ident] = tv; gSV[ident] = sv;
  return sv;
}

static CGFloat ScrollY(NSString *i) { return NSMinY([[gSV[i] contentView] bounds]); }

/* Groups as "c1,c3|c2" with each group's selection starred. */
static NSString *Shape(void)
{
  NSMutableArray *gs = [NSMutableArray array];
  for (TRTabView *g in [gA groups])
    {
      NSMutableArray *ts = [NSMutableArray array];
      for (NSString *i in [g tabIdentifiers])
        [ts addObject: [i isEqual: g.selectedIdentifier] ? [i stringByAppendingString: @"*"] : i];
      [gs addObject: [ts componentsJoinedByString: @","]];
    }
  return [gs componentsJoinedByString: @" | "];
}

static NSString *Keyboard(void)
{
  id fr = [gW firstResponder];
  if (fr == gW) return @"window";
  for (NSString *i in gTV) if (fr == gTV[i]) return [@"text " stringByAppendingString: i];
  return NSStringFromClass([fr class]);
}

static void Show(const char *step)
{
  NSMutableArray *fs = [NSMutableArray array];
  for (TRTabView *g in [gA groups]) [fs addObject: NSStringFromRect([g frame])];
  printf("     %s: %s; keyboard %s; frames %s\n", step, [Shape() UTF8String], [Keyboard() UTF8String],
         [[fs componentsJoinedByString: @" "] UTF8String]);
}

static void Invariants(const char *step)
{
  char what[200];
  BOOL own = YES, once = YES;
  for (NSString *i in gTV)
    {
      if (![[gTV[i] string] isEqualToString: gText[i]]) own = NO;
      if (!NSEqualRanges([gTV[i] selectedRange], [gSel[i] rangeValue])) own = NO;
      if (fabs(ScrollY(i) - [gScroll[i] doubleValue]) >= 1) own = NO;
      int n = 0;
      for (TRTabView *g in [gA groups]) if ([g viewForTabWithIdentifier: i] == gSV[i]) n++;
      BOOL inArea = [[gA tabIdentifiers] containsObject: i];
      if (inArea ? n != 1 : n != 0) once = NO;
    }
  snprintf(what, sizeof what, "%s T: each chat's text, selection and scroll are its own", step);
  Expect(what, own);
  snprintf(what, sizeof what, "%s T: each view lives in exactly one group", step);
  Expect(what, once);
  id fr = [gW firstResponder];
  BOOL valid = fr == gW || ([fr isKindOfClass: [NSView class]] && [(NSView *)fr window] == gW
                            && ![(NSView *)fr isHiddenOrHasHiddenAncestor]);
  snprintf(what, sizeof what, "%s T: the keyboard is on the window or a shown view", step);
  Expect(what, valid);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gText = [NSMutableDictionary dictionary]; gTV = [NSMutableDictionary dictionary]; gSV = [NSMutableDictionary dictionary];
      gSel = [NSMutableDictionary dictionary]; gScroll = [NSMutableDictionary dictionary];
      gW = [[KeyWindow alloc] initWithContentRect: NSMakeRect(40, 40, 900, 500) styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      gA = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
      [gA setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [gW setContentView: gA];
      gDel = [Del new];
      gA.delegate = gDel;
      NSArray *ids = @[ @"c1", @"c2", @"c3", @"c4" ];
      NSArray *titles = @[ @"Parser build", @"Release notes", @"Theme review", @"Vault checks" ];
      for (int i = 0; i < 4; i++) [gA addTabWithIdentifier: ids[i] title: titles[i] view: MakeChat(ids[i], i + 1) closable: YES];
      [gW makeKeyAndOrderFront: nil];
      Pump();
      int k = 1;
      TRTabView *g0 = [[gA groups] firstObject];
      for (NSString *i in ids)
        {
          [g0 selectTabWithIdentifier: i];
          [gW makeFirstResponder: gTV[i]];
          [gTV[i] setSelectedRange: NSMakeRange(k * 50, 5)];
          [[gSV[i] contentView] scrollToPoint: NSMakePoint(0, k * 250)];
          [gSV[i] reflectScrolledClipView: [gSV[i] contentView]];
          gSel[i] = [NSValue valueWithRange: [gTV[i] selectedRange]];
          gScroll[i] = @(ScrollY(i));
          k++;
        }
      Show("setup");
      Expect("setup: one group with all four", [[gA groups] count] == 1 && [[gA tabIdentifiers] isEqualToArray: ids]);

      /* S1 */
      [g0 selectTabWithIdentifier: @"c2"];
      [gW makeFirstResponder: gTV[@"c2"]];
      gDel.changes = 0;
      BOOL s1 = [gA moveTabWithIdentifier: @"c2" toNewGroupBeside: @"c1" edge: NSMaxXEdge];
      Pump();
      Show("S1 c2 beside c1, right");
      NSArray *gs = [gA groups];
      Expect("S1: two groups side by side; c2 selected in the right one; its text view keeps the keyboard; told once",
             s1 && [gs count] == 2
             && [[gs[1] tabIdentifiers] isEqualToArray: @[ @"c2" ]] && NSMinX([gs[1] frame]) > NSMaxX([gs[0] frame]) - 1
             && fabs(NSMinY([gs[0] frame]) - NSMinY([gs[1] frame])) < 1 && [gW firstResponder] == gTV[@"c2"] && gDel.changes == 1);
      Invariants("S1");

      /* S2 */
      BOOL s2 = [gA moveTabWithIdentifier: @"c3" toNewGroupBeside: @"c2" edge: NSMaxYEdge];
      Pump();
      Show("S2 c3 below c2");
      gs = [gA groups];
      Expect("S2: three groups; c3's below c2's in the right half, the left one full height",
             s2 && [gs count] == 3 && [[gs[1] tabIdentifiers] isEqualToArray: @[ @"c2" ]]
             && [[gs[2] tabIdentifiers] isEqualToArray: @[ @"c3" ]] && NSMinY([gs[2] frame]) >= NSMaxY([gs[1] frame])
             && fabs(NSMinX([gs[1] frame]) - NSMinX([gs[2] frame])) < 1 && fabs(NSHeight([gs[0] frame]) - 500) < 1);
      Invariants("S2");

      /* M1 */
      TRTabView *gc3 = [gA groupForTabWithIdentifier: @"c3"];
      [gc3 selectTabWithIdentifier: @"c3"];
      [gW makeFirstResponder: gTV[@"c3"]];
      BOOL h1 = [gW performKeyEquivalent: KeyEv(NSLeftArrowFunctionKey, NSEventModifierFlagCommand | NSEventModifierFlagOption)];
      Pump();
      Show("M1 shortcut+Option+Left from c3");
      gs = [gA groups];
      Expect("M1: handled; c3 joins the left group; its group goes; c2's takes the right half's height; keyboard stays in c3",
             h1 && [gs count] == 2 && [[gs[0] tabIdentifiers] containsObject: @"c3"]
             && [[gs[1] tabIdentifiers] isEqualToArray: @[ @"c2" ]] && fabs(NSHeight([gs[1] frame]) - 500) < 1
             && [gW firstResponder] == gTV[@"c3"]);
      Invariants("M1");

      /* M2 */
      NSString *before = Shape();
      BOOL h2 = [gW performKeyEquivalent: KeyEv(NSUpArrowFunctionKey, NSEventModifierFlagCommand | NSEventModifierFlagOption)];
      Pump();
      Expect("M2: no group above: the keys are taken, nothing moves", h2 && [Shape() isEqualToString: before]);
      Invariants("M2");

      /* M3 */
      gDel.changes = 0;
      BOOL m3 = [gA moveTabWithIdentifier: @"c2" toNewGroupBeside: @"c2" edge: NSMinXEdge];
      Expect("M3: a group's only tab beside itself: NO, nothing changes, nobody told",
             !m3 && [Shape() isEqualToString: before] && gDel.changes == 0);
      Invariants("M3");

      /* D1: c4's tab onto the right group's strip, then c1 onto the right quarter of the right group. */
      TRTabView *left = [gA groups][0], *right = [gA groups][1];
      NSRect t4 = [left convertRect: [left rectForTabWithIdentifier: @"c4"] toView: gA];
      NSRect rstrip = NSMakeRect(NSMinX([right frame]), NSMinY([right frame]), NSWidth([right frame]), right.stripHeight);
      NSPoint p0 = NSMakePoint(NSMinX(t4) + 12, NSMidY(t4));
      NSPoint p1 = NSMakePoint(NSMidX(rstrip), NSMidY(rstrip) + 2);
      gDel.changes = 0;
      Drag(p0, @[ [NSValue valueWithPoint: NSMakePoint(p0.x, p0.y + 40)], [NSValue valueWithPoint: NSMakePoint(p1.x, p1.y + 60)],
                  [NSValue valueWithPoint: p1] ], NO);
      Show("D1 c4 onto the right strip");
      BOOL d1a = [[right tabIdentifiers] isEqualToArray: @[ @"c2", @"c4" ]] && [right.selectedIdentifier isEqual: @"c4"]
                 && ![[left tabIdentifiers] containsObject: @"c4"] && gDel.changes == 1;
      left = [gA groups][0]; right = [gA groups][1];
      NSRect t1 = [left convertRect: [left rectForTabWithIdentifier: @"c1"] toView: gA];
      NSRect rf = [right frame];
      NSPoint q0 = NSMakePoint(NSMinX(t1) + 12, NSMidY(t1));
      NSPoint q1 = NSMakePoint(NSMaxX(rf) - 20, NSMidY(rf) + 40);
      Drag(q0, @[ [NSValue valueWithPoint: NSMakePoint(q0.x, q0.y + 40)], [NSValue valueWithPoint: q1] ], NO);
      Show("D1 c1 onto the right group's right quarter");
      gs = [gA groups];
      Expect("D1: onto a strip joins that group; onto a group's right quarter makes a new group right of it",
             d1a && [gs count] == 3 && [[[gs lastObject] tabIdentifiers] isEqualToArray: @[ @"c1" ]]
             && NSMinX([[gs lastObject] frame]) > NSMinX([gs[1] frame]));
      Invariants("D1");

      /* D2 */
      before = Shape();
      gDel.changes = 0;
      TRTabView *gx = [gA groupForTabWithIdentifier: @"c2"];
      NSRect t2 = [gx convertRect: [gx rectForTabWithIdentifier: @"c2"] toView: gA];
      NSPoint r0 = NSMakePoint(NSMinX(t2) + 12, NSMidY(t2));
      Drag(r0, @[ [NSValue valueWithPoint: NSMakePoint(r0.x, r0.y + 60)], [NSValue valueWithPoint: NSMakePoint(20, 250)] ], YES);
      Show("D2 cancelled");
      Expect("D2: Escape: nothing moves, nobody told", [Shape() isEqualToString: before] && gDel.changes == 0);
      Invariants("D2");

      /* L1 */
      NSDictionary *saved = [gA layoutState];
      NSString *savedShape = Shape();
      Expect("L1: layoutState is a property list", [NSPropertyListSerialization propertyList: saved
                                                                       isValidForFormat: NSPropertyListXMLFormat_v1_0]);
      [gA moveTabWithIdentifier: @"c1" toGroupOfTab: @"c3" atIndex: 0];
      [gA moveTabWithIdentifier: @"c4" toGroupOfTab: @"c3" atIndex: 0];
      Show("L1 changed");
      BOOL r1 = [gA restoreLayoutState: saved];
      Pump();
      Show("L1 restored");
      NSDictionary *again = [gA layoutState];
      Expect("L1: restore brings back groups, order and selection; the state reads back the same",
             r1 && [Shape() isEqualToString: savedShape] && [again[@"root"] isEqual: saved[@"root"]]);
      Invariants("L1");

      /* L2 */
      before = Shape();
      NSArray *bad = @[ @{ @"version": @2, @"root": saved[@"root"] },
                        @{ @"version": @1, @"root": @{ @"split": @"row", @"fractions": @[ @1 ], @"children": @[ @{ @"tabs": @[ @"c1" ] } ] } },
                        @{ @"version": @1, @"root": @{ @"split": @"row", @"fractions": @[ @0.5, @0.3 ],
                                                     @"children": @[ @{ @"tabs": @[ @"c1" ] }, @{ @"tabs": @[ @"c2" ] } ] } },
                        @{ @"version": @1, @"root": @{ @"split": @"row", @"fractions": @[ @0.5, @0.5 ],
                                                     @"children": @[ @{ @"tabs": @[ @"c1" ] }, @{ @"tabs": @[ @"c1" ] } ] } },
                        @{ @"version": @1, @"root": @{ @"tabs": @"c1" } },
                        @{ @"version": @1, @"root": @{ @"split": @"diagonal", @"fractions": @[ @0.5, @0.5 ],
                                                     @"children": @[ @{ @"tabs": @[ @"c1" ] }, @{ @"tabs": @[ @"c2" ] } ] } } ];
      BOOL allNo = YES;
      for (id st in bad) if ([gA restoreLayoutState: st]) allNo = NO;
      Expect("L2: each unreadable state returns NO and changes nothing", allNo && [Shape() isEqualToString: before]);
      Invariants("L2");

      /* L3 */
      BOOL r3 = [gA restoreLayoutState: @{ @"version": @1, @"root": @{ @"split": @"row", @"fractions": @[ @0.5, @0.5 ],
                                           @"children": @[ @{ @"tabs": @[ @"zz", @"c3" ] }, @{ @"tabs": @[ @"c2", @"yy" ], @"selected": @"c2" } ] } }];
      Pump();
      Show("L3 partial");
      gs = [gA groups];
      Expect("L3: unknown dropped; unlisted tabs follow in the first group; two groups",
             r3 && [gs count] == 2 && [[gs[0] tabIdentifiers] count] == 3 && [[gs[0] tabIdentifiers][0] isEqual: @"c3"]
             && [[gs[1] tabIdentifiers] isEqualToArray: @[ @"c2" ]]);
      Invariants("L3");

      /* C1 */
      BOOL c1 = [gA closeTabWithIdentifier: @"c2"];
      Pump();
      Show("C1 close c2");
      Expect("C1: closing a group's last tab removes the group", c1 && [[gA groups] count] == 1);
      for (NSString *i in [[gA tabIdentifiers] copy]) [gA closeTabWithIdentifier: i];
      Pump();
      Show("C1 close all");
      Expect("C1: the last group stays when it empties", [[gA groups] count] == 1 && [[gA tabIdentifiers] count] == 0);

      [gW close];
      printf("%s\n", gFail ? "TABAREA FAIL" : "TABAREA OK");
    }
  return gFail ? 1 : 0;
}
