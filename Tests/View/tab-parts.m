/* TRTabView -tr_parts: what a tab strip has in it, for a screen reader
   (TRTabView+Internal.h). Two tab views alike: an entry is pressed in one,
   the same place clicked in the other, and both must end up the same, with
   the same said to the delegate.
   L  the list in reading order, its words, values and frames; one tab to
      two and back; a lone tab that is the whole strip;
   A  a tab that comes to the front because the one before it was closed
      needs no attention any more, as when it's clicked;
   N  a strip that takes no room, or has no size, has nothing in it;
   O  tabs go behind the overflow button and come out as the width changes;
   R  right to left, every entry lies where its tab and buttons are;
   P  a press on each kind of entry does what a click there does;
   D  a close the delegate refuses: nothing changes, and the press says NO;
   G  a tab that went to another tab view, or closed, while its entry is
      still held: the press does nothing and says NO.
   Prints TABPARTS OK, or FAIL lines saying which. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRTabView+Internal.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]); fflush(stdout); if (!ok) gFail++; }

static NSMutableArray *gMenus;
static void PopUp(id self, SEL _cmd, NSMenu *menu, NSEvent *e, NSView *v)
{
  (void)self; (void)_cmd;
  NSPoint p = [v convertPoint: [e locationInWindow] fromView: nil];
  [gMenus addObject: [NSString stringWithFormat: @"%ld items, %@", (long)[menu numberOfItems], NSPointInRect(p, [v bounds]) ? @"in the strip" : @"elsewhere"]];
}

@interface Del : NSObject <TRTabViewDelegate>
@property (nonatomic) BOOL veto;
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@end
@implementation Del
- (instancetype)init { if ((self = [super init])) _log = [NSMutableArray array]; return self; }
- (void)tabView:(TRTabView *)t didSelectTabWithIdentifier:(NSString *)i { (void)t; [_log addObject: [@"select " stringByAppendingString: i]]; }
- (BOOL)tabView:(TRTabView *)t shouldCloseTabWithIdentifier:(NSString *)i { (void)t; [_log addObject: [@"ask " stringByAppendingString: i]]; return !_veto; }
- (void)tabView:(TRTabView *)t didCloseTabWithIdentifier:(NSString *)i view:(NSView *)v { (void)t; (void)v; [_log addObject: [@"closed " stringByAppendingString: i]]; }
- (void)tabViewAddTab:(TRTabView *)t { (void)t; [_log addObject: @"add"]; }
@end

/* Each in a window of its own: the keyboard is a window's. */
static TRTabView *Make(Del *d, CGFloat y)
{
  static NSMutableArray *windows;
  if (windows == nil) windows = [NSMutableArray array];
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, y, 720, 200) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w orderFront: nil];
  [windows addObject: w];
  TRTabView *t = [[TRTabView alloc] initWithFrame: NSMakeRect(10, 10, 700, 160)];
  t.delegate = d;
  t.allowsReordering = NO;   /* a click ends at once, with no drag to wait for */
  t.showsAddButton = YES;
  [[w contentView] addSubview: t];
  return t;
}
static void Add(TRTabView *t, NSString *i, NSString *title, BOOL closable)
{
  NSTextView *v = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
  [t addTabWithIdentifier: i title: title view: v closable: closable];
}
static NSString *Says(TRTabView *t)
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRTabPart *p in [t tr_parts])
    [a addObject: [NSString stringWithFormat: @"%@%@%@", p.label, p.selected ? @" (selected)" : @"", p.value ? [NSString stringWithFormat: @" [%@]", p.value] : @""]];
  return [a componentsJoinedByString: @" | "];
}
static void List(NSString *what, TRTabView *t, NSString *want)
{
  NSString *is = Says(t);
  Expect([is isEqualToString: want] ? what : [NSString stringWithFormat: @"%@\n     is   %@\n     want %@", what, is, want], [is isEqualToString: want]);
}
static TRTabPart *Part(TRTabView *t, TRTabPartKind kind, NSString *i)
{
  for (TRTabPart *p in [t tr_parts]) if (p.kind == kind && (i == nil || [p.identifier isEqualToString: i])) return p;
  return nil;
}
/* Every entry where the strip has it, inside the strip, and none over another but a close button over its tab. */
static BOOL Placed(TRTabView *t)
{
  BOOL ok = YES;
  NSRect strip = [[t tabStrip] frame];
  NSArray<TRTabPart *> *all = [t tr_parts];
  for (TRTabPart *p in all)
    {
      NSRect shown = p.kind == TRTabPartTab ? [t rectForTabWithIdentifier: p.identifier] : p.kind == TRTabPartClose ? [t closeButtonRectForTabWithIdentifier: p.identifier]
        : p.kind == TRTabPartAdd ? [t addButtonRect] : [t overflowButtonRect];
      if (!NSIsEmptyRect(shown) && !NSEqualRects(shown, p.frame)) ok = NO;
      if (NSIsEmptyRect(p.frame) || !NSContainsRect(NSInsetRect(strip, -.5, -.5), p.frame)) ok = NO;
      if (p.kind == TRTabPartClose && !NSContainsRect([t rectForTabWithIdentifier: p.identifier], p.frame)) ok = NO;
      for (TRTabPart *q in all)
        if (q != p && p.kind != TRTabPartClose && q.kind != TRTabPartClose && !NSIsEmptyRect(NSIntersectionRect(NSInsetRect(p.frame, .5, .5), NSInsetRect(q.frame, .5, .5)))) ok = NO;
    }
  return ok && [all count] > 0;
}
static void Click(TRTabView *t, NSRect f)
{
  NSPoint at = [t convertPoint: NSMakePoint(NSMidX(f), NSMidY(f)) toView: nil];
  [[t tabStrip] mouseDown: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: at modifierFlags: 0 timestamp: 1
                                          windowNumber: [[t window] windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 1]];
}
static NSString *State(TRTabView *t, Del *d)
{
  NSResponder *fr = [[t window] firstResponder];
  return [NSString stringWithFormat: @"%@; %@; %@; keyboard in %@", [t.tabIdentifiers componentsJoinedByString: @","], t.selectedIdentifier, [d.log componentsJoinedByString: @","],
          [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: [t viewForTabWithIdentifier: t.selectedIdentifier]] ? @"its tab" : @"another place"];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gMenus = [NSMutableArray array];
      method_setImplementation(class_getClassMethod([NSMenu class], @selector(popUpContextMenu:withEvent:forView:)), (IMP)PopUp);
      Del *d = [Del new], *e = [Del new];
      TRTabView *t = Make(d, 40), *u = Make(e, 300);

      /* L */
      List(@"L: no tabs: only the + button", t, @"New tab");
      Add(t, @"a", @"Parser", YES);
      List(@"L: one tab", t, @"Parser (selected) | Close Parser | New tab");
      Add(t, @"b", @"Notes", NO); Add(t, @"c", @"Review", YES);
      List(@"L: three, one that can't be closed", t, @"Parser (selected) | Close Parser | Notes | Review | Close Review | New tab");
      Expect(@"L: each is where the strip has it", Placed(t));
      TRTabAppearance *look = [TRTabAppearance new];
      look.leadingBadge = @"12"; look.trailingCount = 3;
      [t setAppearance: look forTabWithIdentifier: @"c"];
      [t setNeedsAttention: YES forTabWithIdentifier: @"c"];
      [t setNeedsAttention: YES forTabWithIdentifier: @"b"];
      List(@"L: a badge, a count and attention are said", t, @"Parser (selected) | Close Parser | Notes [needs attention] | 12 Review [3, needs attention] | Close Review | New tab");
      [t removeTabWithIdentifier: @"a"]; [t removeTabWithIdentifier: @"b"];
      Expect(@"A: in front because its neighbour closed, it needs no attention", ![t needsAttentionForTabWithIdentifier: @"c"]);
      List(@"L: back to one", t, @"12 Review (selected) [3] | Close Review | New tab");
      t.loneTabFillsStrip = YES;
      List(@"L: alone, as the whole strip", t, @"12 Review (selected) [3] | Close Review | New tab");
      Expect(@"L: it is the strip, with its close button in it", fabs(NSWidth(Part(t, TRTabPartTab, @"c").frame) - 700) < 1
             && NSEqualRects(Part(t, TRTabPartClose, @"c").frame, [t closeButtonRectForTabWithIdentifier: @"c"]));
      t.loneTabFillsStrip = NO;

      /* N */
      [t setStripHidden: YES forTabWithIdentifier: @"c"];
      List(@"N: a strip that takes no room has nothing in it", t, @"");
      Add(t, @"d", @"Checks", YES);
      List(@"N: when it shows, the first can't be closed", t, @"12 Review (selected) [3] | Checks | Close Checks | New tab");
      [t removeTabWithIdentifier: @"d"]; [t setStripHidden: NO forTabWithIdentifier: @"c"];
      TRTabView *none = [[TRTabView alloc] initWithFrame: NSZeroRect];
      Add(none, @"x", @"X", YES);
      List(@"N: nor has one with no size", none, @"");

      /* O */
      [t removeTabWithIdentifier: @"c"]; t.showsAddButton = u.showsAddButton = YES;
      for (TRTabView *v in @[t, u])
        for (int i = 1; i <= 6; i++) Add(v, [NSString stringWithFormat: @"t%d", i], [NSString stringWithFormat: @"Tab %d", i], i != 2);
      NSUInteger wide = [[t tr_parts] count];
      [t setFrameSize: NSMakeSize(360, 160)]; [u setFrameSize: NSMakeSize(360, 160)];
      NSUInteger behind = [t.overflowTabIdentifiers count];
      TRTabPart *more = Part(t, TRTabPartOverflow, nil);
      Expect([NSString stringWithFormat: @"O: %lu behind the button, and it says so (%@)", (unsigned long)behind, more.label],
             behind > 1 && [more.label isEqualToString: [NSString stringWithFormat: @"%lu more tabs", (unsigned long)behind]]);
      BOOL hidden = NO;
      for (TRTabPart *p in [t tr_parts]) if (p.identifier && [t.overflowTabIdentifiers containsObject: p.identifier]) hidden = YES;
      Expect(@"O: those aren't in the list, and the rest is in place", !hidden && Placed(t));
      [t setFrameSize: NSMakeSize(700, 160)];
      Expect(@"O: wide again, all are", Part(t, TRTabPartOverflow, nil) == nil && [[t tr_parts] count] == wide && Placed(t));
      t.minimumTabWidth = 40; t.maximumTabWidth = 60;
      Expect(@"O: narrow tabs show no close button, but each that can be closed has one to press", NSIsEmptyRect([t closeButtonRectForTabWithIdentifier: @"t3"])
             && Part(t, TRTabPartClose, @"t3") && Part(t, TRTabPartClose, @"t2") == nil && Placed(t));
      t.maximumTabWidth = 200; t.minimumTabWidth = 96;

      /* R */
      NSRect left = Part(t, TRTabPartTab, @"t1").frame;
      [t tr_setRightToLeft: YES]; [t setFrameSize: NSMakeSize(699, 160)]; [t setFrameSize: NSMakeSize(700, 160)];
      NSRect right = Part(t, TRTabPartTab, @"t1").frame;
      Expect([NSString stringWithFormat: @"R: right to left the first is at the right (%.0f, then %.0f)", NSMinX(left), NSMinX(right)], NSMinX(right) > NSMinX(left) + 300 && Placed(t));
      Expect(@"R: and its close button at its left", NSMidX(Part(t, TRTabPartClose, @"t1").frame) < NSMidX(right));
      List(@"R: the order is the same", t, @"Tab 1 (selected) | Close Tab 1 | Tab 2 | Tab 3 | Close Tab 3 | Tab 4 | Close Tab 4 | Tab 5 | Close Tab 5 | Tab 6 | Close Tab 6 | New tab");
      [t tr_setRightToLeft: NO]; [t setFrameSize: NSMakeSize(360, 160)];

      /* P */
      [d.log removeAllObjects]; [e.log removeAllObjects];
      for (NSArray *k in @[@[@(TRTabPartTab), @"t2"], @[@(TRTabPartTab), @"t1"], @[@(TRTabPartClose), @"t1"], @[@(TRTabPartAdd)], @[@(TRTabPartOverflow)]])
        {
          NSString *i = [k count] > 1 ? k[1] : nil;
          TRTabPartKind kind = [k[0] integerValue];
          [gMenus removeAllObjects];
          TRTabPart *a = Part(t, kind, i), *b = Part(u, kind, i);
          BOOL did = [a press];
          NSString *one = State(t, d);
          Click(u, b.frame);
          NSString *two = State(u, e);
          Expect([NSString stringWithFormat: @"P: pressed or clicked, %@ is the same: %@", a.label, one], did && a && b && [one isEqualToString: two]);
          if (kind == TRTabPartOverflow)
            Expect([NSString stringWithFormat: @"P: and both open the menu (%@)", [gMenus componentsJoinedByString: @"; "]],
                   [gMenus count] == 2 && [gMenus[0] isEqual: gMenus[1]] && [gMenus[0] hasSuffix: @"in the strip"]);
        }

      /* D */
      [d.log removeAllObjects]; d.veto = YES;
      NSString *before = Says(t);
      TRTabPart *shut = nil;
      for (TRTabPart *p in [t tr_parts]) if (p.kind == TRTabPartClose) { shut = p; break; }
      Expect(@"D: a close the delegate refuses", shut && ![shut press] && [Says(t) isEqualToString: before] && [d.log count] == 1 && [d.log[0] hasPrefix: @"ask "]);
      d.veto = NO;

      /* G */
      TRTabPart *held = Part(t, TRTabPartTab, shut.identifier);
      [t removeTabWithIdentifier: shut.identifier];
      [d.log removeAllObjects];
      Expect(@"G: closed meanwhile: neither its tab nor its close button does anything", ![held press] && ![shut press] && [d.log count] == 0);
      NSString *moves = t.tabIdentifiers[0];
      TRTabPart *from = Part(t, TRTabPartTab, moves), *shuts = Part(t, TRTabPartClose, moves) ?: from;
      NSView *v = [t viewForTabWithIdentifier: moves];
      [t removeTabWithIdentifier: moves]; [u removeTabWithIdentifier: moves];
      [u addTabWithIdentifier: moves title: @"Moved" view: v closable: YES];
      [d.log removeAllObjects]; [e.log removeAllObjects];
      NSString *here = Says(t), *there = Says(u);
      Expect(@"G: moved to another tab view: the entry from here does nothing in either, and it has a new one there", ![from press] && ![shuts press]
             && [here isEqualToString: Says(t)] && [there isEqualToString: Says(u)] && [d.log count] + [e.log count] == 0 && ([there rangeOfString: @"Moved"].length || [u.overflowTabIdentifiers containsObject: moves]));
      TRTabPart *orphan = nil;
      @autoreleasepool
        {
          TRTabView *gone = [[TRTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 100)];
          Add(gone, @"x", @"X", YES);
          orphan = [gone tr_parts][0];
        }
      Expect(@"G: its tab view gone too", ![orphan press]);
      printf(gFail ? "TABPARTS FAIL %d\n" : "TABPARTS OK\n", gFail);
    }
  return gFail ? 1 : 0;
}
