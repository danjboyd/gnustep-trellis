/* TRTabArea: groups side by side, nested, saved (headless; aimanager-next
   #14185/#14190, Daniel #14474 step 2). A 900x500 window, four chats each a
   scrolled NSTextView with its own text, selection and scroll.
   S1 moving c2 beside c1 at the right edge makes two groups side by side
      (c1,c3,c4 | c2), c2 selected in the new one, its text view keeps the
      keyboard;
   P1 a press on an inactive tab in the other group selects it there,
      shows only its view and gives its text view the keyboard; the
      other group keeps its selection;
   U1 a move says will-change once, first, with the layout before it;
      restoring that undoes it; U2 a move the delegate refuses: NO, no
      mark over that strip, the drop does nothing; U3 the mark over an
      edge is above the groups and exactly the new group's frame after the
      drop, gone when the drag ends; over a strip, an insertion bar; U4 a
      dragged divider stops at minimumGroupSize (all since 0.14.2);
   N1 a strip-hidden sole tab: no strip, can't close or drag, the strip
      shows with a second tab; N2 each group's end view, after the tabs;
      N3 adding into a group or beside a tab, one will/did each; N4 a
      tab's look makes room and survives moves and restores; attention
      clears on select; N5 zoom: fills, others hidden, saved, restored,
      ends when the group goes; N7 a drop from outside: the mark, a
      hidden-strip group's edges only, add, move, nowhere; N8 setFrame: lays
      out, zoomed and not, with one frame change and no re-add while zoomed
      (all since 0.14.2); N9 a sole tab drags to another group, will
      before a reorder and a strip close, double click, menu, didSelect,
      middle click, tooltips, tintText and count colours, a tint fallback; N11 the middle of a
      group takes a tab as its strip does; N10 the theme tab hook,
      --tr-tab-strip-gap, --tr-state-NAME-text;
   N14 --tr-tab-group-gap and --tr-tab-group-radius: gap, saved layout,
      corners in the window's pixels as text under them draws and scrolls,
      divider, mark, focus line, zoom; N15 loneTabFillsStrip: the whole
      strip, 2 tabs and back, the theme's state, drag and close;
      N16 an area at an odd number of window pixels both ways: every
      group edge on a whole window pixel, the scroll stays put (0.14.12);
   S2 c3 below c2: a column inside the right half (nested split);
   M1 the shortcut with Option and Left from inside c3 moves it to the
      group on its left; the emptied group goes and its space with it;
   M2 with Option and Up where there's no group above: nothing moves;
   M3 moving a group's only tab beside itself is NO and changes nothing;
   D1 dragging c4's tab off its strip onto the right group's strip moves it
      there; dragging onto the right quarter of a group splits it;
   D2 such a drag cancelled with Escape changes nothing;
   H1/H2 a tab dragged along the strips' row only (same height) onto the
      other group's strip joins it, left to right and right to left, one
      notice each; H3 along the row into the other strip and back: nothing
      moves, no notice;
   C1 closing a group's last tab removes the group; the last group stays
      when it empties;
   L1 layoutState: isValidForFormat: printed beside a known-good string
      dictionary and required only when that control passes; the exact
      schema; XML written and read back without error, as XML, equal;
      restored from the decoded state: groups, splits, order and selection
      come back; NSNull among the tabs: NO, nothing changed;
   L2 unreadable states (version 2, a split with one child, fractions that
      don't sum to 1, a repeated id, a wrong type) return NO and change
      nothing;
   L3 a state with unknown ids drops them; unlisted tabs go to the first
      group;
   T  after every step: each chat's text, selection and scroll are its own
      (three checks; each chat's selection, clip origin, document and
      viewport sizes, scroll range and first visible character are printed
      and compared with before S1),
      every view still lives in exactly one group, the keyboard is on the
      window or a shown view.
   Prints TABAREA OK. */
#import <AppKit/AppKit.h>
#import "TRTabArea.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static BOOL gNotKey;   /* the test's window isn't the key one just now */
@interface KeyWindow : NSWindow
@end
static BOOL gRecordEvents = NO;   /* D2: print each event the window dispatches */
/* The view a window point hits. -hitTest: takes a point in the receiver's
   superview's coordinates: the content view (the flipped area here) is
   asked with a point in its superview's. */
static NSView *Hit(NSPoint windowPoint);
@implementation KeyWindow
- (void)sendEvent:(NSEvent *)e
{
  if (gRecordEvents)
    {
      NSView *hit = nil;
      if ([e type] == NSEventTypeLeftMouseDown || [e type] == NSEventTypeLeftMouseUp || [e type] == NSEventTypeLeftMouseDragged)
        hit = Hit([e locationInWindow]);
      id fr = [self firstResponder];
      printf("     D2 event: type %lu at (%.1f,%.1f); hit %s; first responder %s\n", (unsigned long)[e type],
             [e locationInWindow].x, [e locationInWindow].y, hit ? [NSStringFromClass([hit class]) UTF8String] : "-",
             fr ? [NSStringFromClass([fr class]) UTF8String] : "nil");
      fflush(stdout);
    }
  [super sendEvent: e];
}
- (BOOL)isKeyWindow { return !gNotKey; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Del : NSObject <TRTabAreaDelegate>
@property (nonatomic) int changes;
@property (nonatomic) int willChanges;
@property (nonatomic, strong) NSDictionary *before;      /* layoutState at the last will-change */
@property (nonatomic, copy) NSString *refuseInto;        /* a tab whose group refuses moves in */
@property (nonatomic) BOOL refuseNewGroup;
@end
@implementation Del
- (void)tabAreaLayoutDidChange:(TRTabArea *)a { (void)a; _changes++; }
- (void)tabAreaLayoutWillChange:(TRTabArea *)a { _willChanges++; _before = [a layoutState]; }
- (BOOL)tabArea:(TRTabArea *)a shouldMoveTabWithIdentifier:(NSString *)i toGroupOfTab:(NSString *)o
{
  (void)i;
  if (o == nil) return !_refuseNewGroup;
  return !(_refuseInto && [[[a groupForTabWithIdentifier: _refuseInto] tabIdentifiers] containsObject: o]);
}
@end

/* The area's drag hooks (what TRTabView calls while a tab is dragged off
   its strip), and the mark it shows. */
@interface TRTabArea (TestDrag2)
@end
@interface TRTabArea (TestDrag)
- (void)tr_tabView:(TRTabView *)t dragTab:(NSString *)i overWindowPoint:(NSPoint)p;
- (BOOL)tr_tabView:(TRTabView *)t dropTab:(NSString *)i atWindowPoint:(NSPoint)p;
- (NSRect)tr_dropMarkFrame;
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

static NSView *Hit(NSPoint windowPoint)
{
  NSView *cv = [gW contentView], *sup = [cv superview];
  return [cv hitTest: sup ? [sup convertPoint: windowPoint fromView: nil] : windowPoint];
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

/* The saved layout's schema, exactly: a leaf is {tabs: distinct strings,
   selected: one of them (optional)}; a split is {split: row|column,
   fractions: positive numbers summing to 1 (0.01), children: two or more
   nodes, as many as fractions}; ids distinct across the whole tree. */
static BOOL NodeOK(id n, NSMutableArray *ids, int depth)
{
  if (![n isKindOfClass: [NSDictionary class]] || depth > 16) return NO;
  for (id k in n) if (![k isKindOfClass: [NSString class]]) return NO;
  NSSet *keys = [NSSet setWithArray: [n allKeys]];
  if (n[@"tabs"] != nil)
    {
      if (![keys isSubsetOfSet: [NSSet setWithObjects: @"tabs", @"selected", nil]] || ![n[@"tabs"] isKindOfClass: [NSArray class]])
        return NO;
      for (id x in n[@"tabs"]) { if (![x isKindOfClass: [NSString class]] || [ids containsObject: x]) return NO; [ids addObject: x]; }
      return n[@"selected"] == nil || ([n[@"selected"] isKindOfClass: [NSString class]] && [n[@"tabs"] containsObject: n[@"selected"]]);
    }
  if (![keys isEqualToSet: [NSSet setWithObjects: @"split", @"fractions", @"children", nil]]) return NO;
  if (!([n[@"split"] isEqual: @"row"] || [n[@"split"] isEqual: @"column"])) return NO;
  NSArray *fr = n[@"fractions"], *kids = n[@"children"];
  if (![fr isKindOfClass: [NSArray class]] || ![kids isKindOfClass: [NSArray class]] || [kids count] < 2 || [fr count] != [kids count])
    return NO;
  double sum = 0;
  for (id f in fr) { if (![f isKindOfClass: [NSNumber class]] || [f doubleValue] <= 0) return NO; sum += [f doubleValue]; }
  if (fabs(sum - 1) > 0.01) return NO;
  for (id k in kids) if (!NodeOK(k, ids, depth + 1)) return NO;
  return YES;
}

static CGFloat ScrollY(NSString *i) { return NSMinY([[gSV[i] contentView] bounds]); }

/* What a chat shows: selection, clip origin, document and viewport sizes,
   the valid scroll range, and the first visible character and how far
   its line starts above the viewport's top. */
static NSString *Snap(NSString *i)
{
  NSTextView *tv = gTV[i];
  NSClipView *cv = [gSV[i] contentView];
  NSRect b = [cv bounds];
  NSSize doc = [[gSV[i] documentView] frame].size;
  CGFloat maxY = MAX(0, doc.height - NSHeight(b));
  NSUInteger ch = NSNotFound;
  CGFloat off = 0;
  NSLayoutManager *lm = [tv layoutManager];
  NSTextContainer *tc = [tv textContainer];
  if (lm && tc && [[tv string] length])
    {
      NSPoint top = NSMakePoint(1, NSMinY(b) - [tv textContainerOrigin].y + 1);
      NSUInteger g = [lm glyphIndexForPoint: top inTextContainer: tc];
      ch = [lm characterIndexForGlyphAtIndex: g];
      NSRect line = [lm lineFragmentRectForGlyphAtIndex: g effectiveRange: NULL];
      off = NSMinY(b) - [tv textContainerOrigin].y - NSMinY(line);
    }
  NSRange sel = [tv selectedRange];
  return [NSString stringWithFormat: @"sel %lu+%lu clip (%.1f,%.1f) doc %.1fx%.1f view %.1fx%.1f range 0..%.1f first char %ld off %.1f",
          (unsigned long)sel.location, (unsigned long)sel.length, NSMinX(b), NSMinY(b), doc.width, doc.height,
          NSWidth(b), NSHeight(b), maxY, ch == NSNotFound ? -1L : (long)ch, off];
}
static NSMutableDictionary<NSString *, NSString *> *gBase;

/* A boundary, flushed, so a hang shows where it was. */
static void Mark(const char *what) { printf("     -- %s\n", what); fflush(stdout); }

/* Trace (diagnostic): c2's clip bounds and scroll view frame as they
   change, with where the scroll view is, the document size and the first
   responder; the first change of the clip's y to 0 also prints its call
   stack. Product code is untouched. */
static const char *gPhase = "setup";
static BOOL gTraceReset = NO;
@interface Tracer : NSObject
@end
@implementation Tracer
- (void)changed:(NSNotification *)n
{
  NSScrollView *sv = gSV[@"c2"];
  NSClipView *cv = [sv contentView];
  NSRect b = [cv bounds], f = [sv frame];
  NSView *sup = [sv superview];
  id fr = [[sv window] firstResponder];
  NSRect supB = sup ? [sup bounds] : NSZeroRect;
  printf("     trace c2 [%s] %s: clip (%.1f,%.1f %.1fx%.1f) sv frame (%.1f,%.1f %.1fx%.1f) in %s (bounds %.1fx%.1f)%s, doc %.1fx%.1f, window %s, keyboard %s\n",
         gPhase, [[n name] isEqualToString: NSViewBoundsDidChangeNotification] ? "clip bounds" : "frame",
         NSMinX(b), NSMinY(b), NSWidth(b), NSHeight(b), NSMinX(f), NSMinY(f), NSWidth(f), NSHeight(f),
         sup ? [NSStringFromClass([sup class]) UTF8String] : "nil", NSWidth(supB), NSHeight(supB),
         sup && [sup isHiddenOrHasHiddenAncestor] ? " (hidden)" : "",
         NSWidth([[sv documentView] frame]), NSHeight([[sv documentView] frame]), [sv window] ? "yes" : "nil",
         fr == gTV[@"c2"] ? "c2's text" : (fr ? [NSStringFromClass([fr class]) UTF8String] : "nil"));
  if (!gTraceReset && NSMinY(b) < 1 && strcmp(gPhase, "setup") != 0)
    {
      gTraceReset = YES;
      printf("     trace c2 FIRST RESET TO 0 [%s]; call stack:\n", gPhase);
      for (NSString *l in [NSThread callStackSymbols]) printf("       %s\n", [l UTF8String]);
    }
  fflush(stdout);
}
@end
static Tracer *gTracer;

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

/* A 1 pt gap between groups: exactly 1 at 1x; at a fractional scale up to
   the next device pixel edge (groups lie on device pixels). */
static BOOL OneGap(CGFloat g, CGFloat k)
{
  return k <= 1 ? fabs(g - 1) < 0.001 : g > 0.999 && g < 1 + 1 / k + 0.001;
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
  char mk[64]; snprintf(mk, sizeof mk, "%s invariants begin", step); Mark(mk);
  BOOL text = YES, sel = YES, scroll = YES, once = YES;
  for (NSString *i in [[gTV allKeys] sortedArrayUsingSelector: @selector(compare:)])
    {
      BOOL t = [[gTV[i] string] isEqualToString: gText[i]];
      BOOL s = NSEqualRanges([gTV[i] selectedRange], [gSel[i] rangeValue]);
      BOOL y = fabs(ScrollY(i) - [gScroll[i] doubleValue]) < 1;
      char m[64];
      snprintf(m, sizeof m, "%s %s lookup begins", step, [i UTF8String]); Mark(m);
      NSString *now = Snap(i);
      snprintf(m, sizeof m, "%s %s lookup ends", step, [i UTF8String]); Mark(m);
      BOOL same = [now isEqualToString: gBase[i]];
      printf("     %s %s: %s%s%s%s%s\n", step, [i UTF8String], [now UTF8String], same ? " (as before S1)" : " (CHANGED since before S1)",
             t ? "" : " [text differs]", s ? "" : " [selection differs]", y ? "" : " [scroll differs]");
      if (!same) printf("     %s %s before S1: %s\n", step, [i UTF8String], [gBase[i] UTF8String]);
      if (!t) text = NO;
      if (!s) sel = NO;
      if (!y) scroll = NO;
      int n = 0;
      for (TRTabView *g in [gA groups]) if ([g viewForTabWithIdentifier: i] == gSV[i]) n++;
      BOOL inArea = [[gA tabIdentifiers] containsObject: i];
      if (inArea ? n != 1 : n != 0) once = NO;
    }
  snprintf(what, sizeof what, "%s T: each chat's text is its own", step);
  Expect(what, text);
  snprintf(what, sizeof what, "%s T: each chat's selection is its own", step);
  Expect(what, sel);
  snprintf(what, sizeof what, "%s T: each chat's scroll is its own", step);
  Expect(what, scroll);
  snprintf(what, sizeof what, "%s T: each view lives in exactly one group", step);
  Expect(what, once);
  id fr = [gW firstResponder];
  BOOL valid = fr == gW || ([fr isKindOfClass: [NSView class]] && [(NSView *)fr window] == gW
                            && ![(NSView *)fr isHiddenOrHasHiddenAncestor]);
  snprintf(what, sizeof what, "%s T: the keyboard is on the window or a shown view", step);
  Expect(what, valid);
  snprintf(mk, sizeof mk, "%s invariants end", step); Mark(mk);
}


/* ---- N: places for aimanager-next's tiles (since 0.14.2) ---- */

@interface AccDel : NSObject <TRTabAreaDelegate>
@property (nonatomic) int will, did, asked;
@end
@implementation AccDel
- (void)tabAreaLayoutWillChange:(TRTabArea *)a { (void)a; _will++; }
- (void)tabAreaLayoutDidChange:(TRTabArea *)a { (void)a; _did++; }
- (NSView *)tabArea:(TRTabArea *)a accessoryViewForGroup:(TRTabView *)g
{
  (void)a; (void)g;
  _asked++;
  NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 24, 24)];
  [b setTitle: @"..."];
  return b;
}
@end

/* A plain view (a text view would size its own height to its text). */
/* An app that has its own say on a drop's layout. */
@interface Fits : NSObject <TRTabAreaDelegate>
@property (nonatomic, copy) NSDictionary *(^fit)(NSDictionary *state, int time);
@property (nonatomic) int asked, will, did;
@property (nonatomic, strong) NSDictionary *last;
@property (nonatomic, weak) TRTabView *focus;
@property (nonatomic) int focused;
@end
@implementation Fits
- (void)tabArea:(TRTabArea *)a didFocusGroup:(TRTabView *)g { (void)a; _focus = g; _focused++; }
- (NSDictionary *)tabArea:(TRTabArea *)a layoutForDrop:(NSDictionary *)state { (void)a; _asked++; _last = state; return _fit ? _fit(state, _asked) : nil; }
- (void)tabAreaLayoutWillChange:(TRTabArea *)a { (void)a; _will++; }
- (void)tabAreaLayoutDidChange:(TRTabArea *)a { (void)a; _did++; }
@end

/* Draws all of itself, over what's above it too. */
@interface Paper : NSView
@end
@implementation Paper
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r { (void)r; [[NSColor whiteColor] set]; NSRectFill([self bounds]); }
@end

static NSView *Chat(NSString *name)
{
  (void)name;
  return [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
}

#ifdef GNUSTEP
/* N10: a theme that draws tabs, as a category so the running theme
   answers; off unless gThemeTabs. */
static BOOL gThemeTabs;
static NSMutableArray<NSDictionary *> *gThemeCalls;
@interface GSTheme (TabHookTest)
- (BOOL)drawTrellisTabStyle:(NSString *)style frame:(NSRect)frame state:(NSDictionary *)state view:(NSView *)view;
@end
@implementation GSTheme (TabHookTest)
- (BOOL)drawTrellisTabStyle:(NSString *)style frame:(NSRect)frame state:(NSDictionary *)state view:(NSView *)view
{
  (void)view;
  if (!gThemeTabs) return NO;
  NSMutableDictionary *d = [state mutableCopy];
  d[@"style"] = style; d[@"frame"] = [NSValue valueWithRect: frame];
  [gThemeCalls addObject: d];
  [[NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1] set];
  NSRectFill(frame);
  return YES;
}
@end
#endif

@interface SevenDel : NSObject <TRTabAreaDelegate>
@property (nonatomic) int will, did;
@property (nonatomic) BOOL willBeforeDid;
@property (nonatomic, copy) NSString *doubled, *selected;
@end
@implementation SevenDel
- (void)tabAreaLayoutWillChange:(TRTabArea *)a { (void)a; _will++; _willBeforeDid = _did == 0; }
- (void)tabAreaLayoutDidChange:(TRTabArea *)a { (void)a; _did++; }
- (void)tabArea:(TRTabArea *)a didDoubleClickTabWithIdentifier:(NSString *)i { (void)a; _doubled = i; }
- (void)tabArea:(TRTabArea *)a didSelectTabWithIdentifier:(NSString *)i { (void)a; _selected = i; }
- (NSMenu *)tabArea:(TRTabArea *)a menuForTabWithIdentifier:(NSString *)i { (void)a; return [[NSMenu alloc] initWithTitle: i]; }
@end

@interface FrameCount : NSObject
@property (nonatomic) int count;
- (void)changed:(NSNotification *)n;
@end
@implementation FrameCount
- (void)changed:(NSNotification *)n { (void)n; _count++; }
@end

static void Extras(void)
{
  TRTabArea *a = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
  [gW setContentView: a];
  AccDel *d = [AccDel new];
  a.delegate = d;
  Pump();

  /* N1 (a): a place with no strip. */
  [a addTabWithIdentifier: @"tbl" title: @"Table" view: Chat(@"table") closable: YES];
  [a setStripHidden: YES forTabWithIdentifier: @"tbl"];
  Pump();
  TRTabView *g = [a groupForTabWithIdentifier: @"tbl"];
  NSView *tv = [g viewForTabWithIdentifier: @"tbl"];
  NSRect tvf = [tv convertRect: [tv bounds] toView: g];
  printf("     N1 strip %.0f, collapsed %d, table view at %s\n", g.stripHeight, g.stripCollapsed, [NSStringFromRect(tvf) UTF8String]);
  Expect("N1: a sole strip-hidden tab: no strip, its view from the top", g.stripCollapsed && g.stripHeight == 0 && [[g tabStrip] isHidden] && NSMinY(tvf) < 1);
  Expect("N1: it can't be closed", ![a closeTabWithIdentifier: @"tbl"] && [a groupForTabWithIdentifier: @"tbl"] != nil);
  [a tr_tabView: g dragTab: @"tbl" overWindowPoint: [a convertPoint: NSMakePoint(800, 450) toView: nil]];
  Expect("N1: dragging it marks nowhere", NSIsEmptyRect([a tr_dropMarkFrame]));
  [a tr_tabView: g dragTab: nil overWindowPoint: NSZeroPoint];
  Expect("N1: layoutState lists it", [[a layoutState][@"stripHidden"] isEqual: @[ @"tbl" ]]);

  /* N3 (f): opening where the app says, one will and one did each. */
  d.will = d.did = 0;
  BOOL f1 = [a addTabWithIdentifier: @"k1" title: @"Card 1" view: Chat(@"k1") closable: YES inGroupOfTab: @"tbl"];
  Pump();
  Expect("N3: added into the table's group: the strip shows, the new tab in front, one will and one did",
         f1 && [a groupForTabWithIdentifier: @"k1"] == g && !g.stripCollapsed && g.stripHeight > 0
         && [g.selectedIdentifier isEqual: @"k1"] && d.will == 1 && d.did == 1);
  Expect("N1: with a second tab, the table tab still can't close", ![a closeTabWithIdentifier: @"tbl"]);
  d.will = d.did = 0;
  BOOL f2 = [a addTabWithIdentifier: @"k2" title: @"Card 2" view: Chat(@"k2") closable: YES besideTab: @"tbl" edge: NSMaxXEdge];
  Pump();
  TRTabView *g2 = [a groupForTabWithIdentifier: @"k2"];
  Expect("N3: added beside: a new group to the right, one will and one did",
         f2 && g2 != g && [[a groups] count] == 2 && NSMinX([g2 frame]) > NSMinX([g frame]) && d.will == 1 && d.did == 1);
  Expect("N3: a taken identifier or an unknown neighbour adds nothing",
         ![a addTabWithIdentifier: @"k2" title: @"x" view: Chat(@"x") closable: YES inGroupOfTab: @"tbl"]
         && ![a addTabWithIdentifier: @"k9" title: @"x" view: Chat(@"x") closable: YES besideTab: @"nope" edge: NSMinXEdge]);
  BOOL m1 = [a moveTabWithIdentifier: @"k1" toGroupOfTab: @"k2" atIndex: 0];
  Pump();
  Expect("N1: the second tab leaves: the strip hides again", m1 && g.stripCollapsed);

  /* N2 (c): the strip's end view. */
  NSView *acc = g2.accessoryView;
  NSRect af = acc ? [acc convertRect: [acc bounds] toView: g2] : NSZeroRect;
  NSRect last = [g2 rectForTabWithIdentifier: [[g2 shownTabIdentifiers] lastObject]];
  printf("     N2 asked %d; accessory %s; last tab %s; group %s\n", d.asked, [NSStringFromRect(af) UTF8String],
         [NSStringFromRect(last) UTF8String], [NSStringFromRect([g2 frame]) UTF8String]);
  Expect("N2: every group got its end view; it sits at the strip's trailing end, after the tabs",
         acc != nil && g.accessoryView != nil && d.asked >= 2 && NSMaxX(af) <= NSWidth([g2 frame]) && NSMaxX(af) > NSWidth([g2 frame]) - 10
         && NSMaxX(last) <= NSMinX(af) && NSMaxY(af) <= g2.stripHeight);
  Expect("N2: a collapsed strip hides it", [g.accessoryView isHiddenOrHasHiddenAncestor]);

  /* N4 (b): how a tab looks; it travels with the tab. */
  NSRect w0 = [g2 rectForTabWithIdentifier: @"k2"];
  TRTabAppearance *ap = [TRTabAppearance new];
  ap.tint = @"--tr-accent"; ap.leadingBadge = @"12"; ap.trailingCount = 3; ap.trailingIcon = @"flag";
  [a setAppearance: ap forTabWithIdentifier: @"k2"];
  Pump();
  NSRect w1 = [g2 rectForTabWithIdentifier: @"k2"];
  printf("     N4 width %.0f -> %.0f\n", NSWidth(w0), NSWidth(w1));
  Expect("N4: the badges make room", NSWidth(w1) > NSWidth(w0));
  [a setNeedsAttention: YES forTabWithIdentifier: @"k2"];
  Expect("N4: attention on a tab behind", [g2 needsAttentionForTabWithIdentifier: @"k2"] == ![g2.selectedIdentifier isEqual: @"k2"]);
  [a moveTabWithIdentifier: @"k2" toNewGroupBeside: @"tbl" edge: NSMaxYEdge];
  Pump();
  TRTabView *g3 = [a groupForTabWithIdentifier: @"k2"];
  Expect("N4: the look stays through a move", [[g3 appearanceForTabWithIdentifier: @"k2"] isEqual: ap]);
  NSDictionary *st = [a layoutState];
  [a restoreLayoutState: st];
  Pump();
  Expect("N4: and through a restore; the strip-hidden table too",
         [[[a groupForTabWithIdentifier: @"k2"] appearanceForTabWithIdentifier: @"k2"] isEqual: ap]
         && [[a groupForTabWithIdentifier: @"tbl"] stripCollapsed]);
  [g3 setNeedsAttention: YES forTabWithIdentifier: @"k2"];
  TRTabView *g4 = [a groupForTabWithIdentifier: @"k2"];
  [g4 addTabWithIdentifier: @"k3" title: @"Card 3" view: Chat(@"k3") closable: YES];
  [g4 selectTabWithIdentifier: @"k3"];
  [g4 setNeedsAttention: YES forTabWithIdentifier: @"k2"];
  BOOL on = [g4 needsAttentionForTabWithIdentifier: @"k2"];
  [g4 selectTabWithIdentifier: @"k2"];
  Expect("N4: selecting a tab clears its attention", on && ![g4 needsAttentionForTabWithIdentifier: @"k2"]);
  TRTabView *pair = [[TRTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
  for (NSString *k in @[@"one", @"two"]) [pair addTabWithIdentifier: k title: k view: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)] closable: YES];
  [pair setNeedsAttention: YES forTabWithIdentifier: @"two"];
  on = [pair needsAttentionForTabWithIdentifier: @"two"];
  [pair closeTabWithIdentifier: @"one"];
  Expect("N4: so does coming to the front because its neighbour closed", on && [pair.selectedIdentifier isEqual: @"two"] && ![pair needsAttentionForTabWithIdentifier: @"two"]);

  /* N5 (d): enlarge. */
  Pump();
  NSUInteger groupsBefore = [[a groups] count];
  d.will = d.did = 0;
  a.zoomedTabIdentifier = @"k2";
  Pump();
  TRTabView *gz = [a groupForTabWithIdentifier: @"k2"];
  BOOL othersHidden = YES;
  for (TRTabView *x in [a groups]) if (x != gz && ![x isHidden]) othersHidden = NO;
  Expect("N5: the group fills the area, the others hidden and kept; one will and one did",
         NSEqualRects([gz frame], [a bounds]) && othersHidden && [[a groups] count] == groupsBefore
         && [[a zoomedTabIdentifier] length] && d.will == 1 && d.did == 1);
  NSDictionary *zs = [a layoutState];
  Expect("N5: layoutState keeps it", zs[@"zoomed"] != nil);
  a.zoomedTabIdentifier = nil;
  Pump();
  BOOL allShown = YES;
  for (TRTabView *x in [a groups]) if ([x isHidden]) allShown = NO;
  Expect("N5: nil puts everything back", allShown && !NSEqualRects([gz frame], [a bounds]) && [a zoomedTabIdentifier] == nil);
  [a restoreLayoutState: zs];
  Pump();
  Expect("N5: restoring a zoomed state zooms", [a zoomedTabIdentifier] != nil && NSEqualRects([[a groupForTabWithIdentifier: @"k2"] frame], [a bounds]));
  for (NSString *i in [[[a groupForTabWithIdentifier: @"k2"] tabIdentifiers] copy]) [a removeTabWithIdentifier: i];
  Pump();
  allShown = YES;
  for (TRTabView *x in [a groups]) if ([x isHidden]) allShown = NO;
  Expect("N5: removing the zoomed group's tabs ends the zoom", [a zoomedTabIdentifier] == nil && allShown);

  /* N7: a drop from outside the area. Groups now: tbl (strip hidden) and
     the others; put a known shape first. */
  {
    while ([[a groups] count] > 0 && [[a tabIdentifiers] count] > 0)
      for (NSString *i in [[a tabIdentifiers] copy]) [a removeTabWithIdentifier: i];
    [a addTabWithIdentifier: @"tbl" title: @"Table" view: Chat(@"t") closable: NO];
    [a setStripHidden: YES forTabWithIdentifier: @"tbl"];
    [a addTabWithIdentifier: @"q1" title: @"Card 1" view: Chat(@"q1") closable: YES besideTab: @"tbl" edge: NSMaxXEdge];
    Pump();
    TRTabView *tg = [a groupForTabWithIdentifier: @"tbl"], *qg = [a groupForTabWithIdentifier: @"q1"];
    NSRect tf = [tg frame], qf = [qg frame];
    NSPoint mid = [a convertPoint: NSMakePoint(NSMidX(tf), NSMidY(tf)) toView: nil];
    NSPoint top = [a convertPoint: NSMakePoint(NSMidX(tf), NSMinY(tf) + 10) toView: nil];
    NSPoint bottomEdge = [a convertPoint: NSMakePoint(NSMidX(tf), NSMaxY(tf) - 10) toView: nil];
    NSPoint qstrip = [a convertPoint: NSMakePoint(NSMidX(qf), NSMinY(qf) + qg.stripHeight / 2) toView: nil];
    BOOL sMid = [a showDropOfIdentifier: @"n1" atWindowPoint: mid];
    BOOL sTop = [a showDropOfIdentifier: @"n1" atWindowPoint: top];
    NSRect topMark = [a tr_dropMarkFrame];
    printf("     N7 middle %d, top %d (mark %s)\n", sMid, sTop, [NSStringFromRect(topMark) UTF8String]);
    Expect("N7: the hidden-strip table takes no drop in its middle; its top edge offers a new group above",
           !sMid && sTop && NSMaxY(topMark) <= NSMidY(tf) + 1);
    [a hideDrop];
    Expect("N7: hideDrop takes the mark away", NSIsEmptyRect([a tr_dropMarkFrame]));
    BOOL sq = [a showDropOfIdentifier: @"n1" atWindowPoint: qstrip];
    NSRect qm = [a tr_dropMarkFrame];
    Expect("N7: over a strip, the insertion bar", sq && NSWidth(qm) <= 4 && NSWidth(qm) > 0);
    d.will = d.did = 0;
    BOOL dr = [a dropTabWithIdentifier: @"n1" title: @"Card 9" view: Chat(@"n1") closable: YES atWindowPoint: qstrip];
    Pump();
    Expect("N7: the drop adds it to that group, in front, mark gone; one will and one did",
           dr && [a groupForTabWithIdentifier: @"n1"] == qg && [qg.selectedIdentifier isEqual: @"n1"]
           && NSIsEmptyRect([a tr_dropMarkFrame]) && d.will == 1 && d.did == 1);
    NSUInteger before = [[a groups] count];
    d.will = d.did = 0;
    BOOL dm = [a dropTabWithIdentifier: @"n1" title: @"ignored" view: nil closable: YES atWindowPoint: bottomEdge];
    Pump();
    TRTabView *ng = [a groupForTabWithIdentifier: @"n1"];
    Expect("N7: an identifier the area has is moved: a new group below the table; one will and one did",
           dm && [[a groups] count] == before + 1 && ng != qg && NSMinY([ng frame]) > NSMinY([tg frame])
           && [[ng titleForTabWithIdentifier: @"n1"] isEqual: @"Card 9"] && d.will == 1 && d.did == 1);
    tf = [[a groupForTabWithIdentifier: @"tbl"] frame];   /* smaller now: n1 went below it */
    mid = [a convertPoint: NSMakePoint(NSMidX(tf), NSMidY(tf)) toView: nil];
    d.will = d.did = 0;
    Expect("N7: nowhere to land: NO, nothing changes",
           ![a dropTabWithIdentifier: @"n2" title: @"x" view: Chat(@"x") closable: YES atWindowPoint: mid]
           && [a groupForTabWithIdentifier: @"n2"] == nil && d.will == 0 && d.did == 0);
  }

#ifdef GNUSTEP
  /* N7b: what's under the mark is drawn again during the drag (a canvas
     whose child moves). The mark still shows, on the window itself. */
  {
    Paper *paper = [[Paper alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    [a removeTabWithIdentifier: @"n1"];
    [a removeTabWithIdentifier: @"tbl"];
    [a addTabWithIdentifier: @"tbl" title: @"Table" view: paper closable: NO besideTab: @"q1" edge: NSMinXEdge];
    Pump();
    NSRect f = [[a groupForTabWithIdentifier: @"tbl"] frame];
    NSPoint p = [a convertPoint: NSMakePoint(NSMidX(f), NSMaxY(f) - 10) toView: nil];
    CGFloat (^seen)(void) = ^{   /* how far the mark's middle is from white */
      NSRect mk = [a tr_dropMarkFrame];
      NSRect one = NSMakeRect(floor(NSMidX(mk)), floor(NSMidY(mk)), 4, 4);
      [a lockFocus];
      NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: one];
      [a unlockFocus];
      NSColor *c = [[rep colorAtX: 1 y: 1] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      return (CGFloat)(3 - [c redComponent] - [c greenComponent] - [c blueComponent]);
    };
    [gW orderFront: nil];
    BOOL on = [a showDropOfIdentifier: @"n3" atWindowPoint: p];
    [gW displayIfNeeded];
    CGFloat first = seen();
    [paper setNeedsDisplay: YES];
    [a showDropOfIdentifier: @"n3" atWindowPoint: NSMakePoint(p.x + 3, p.y)];
    [gW displayIfNeeded];
    CGFloat then = seen();
    [a hideDrop];
    printf("     N7b the mark's tint %.2f, and with the tab under it drawn again %.2f\n", first, then);
    Expect("N7b: the mark still shows when what's under it draws during the drag", on && first > 0.05 && first < 2 && fabs(first - then) < 0.02);
  }
#endif

  /* N12: -tabArea:layoutForDrop:, the app's say on a drop's layout. */
  {
    Fits *f = [Fits new];
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: z];
    [z addTabWithIdentifier: @"a" title: @"A" view: Chat(@"a") closable: YES];
    [z addTabWithIdentifier: @"b" title: @"B" view: Chat(@"b") closable: YES besideTab: @"a" edge: NSMaxXEdge];
    z.delegate = f;
    NSDictionary *start = [z layoutState];
    __block NSPoint at = NSZeroPoint;
    __block NSRect mark = NSZeroRect;
    void (^over)(void) = ^{   /* the right edge of b */
      NSRect r = [[z groupForTabWithIdentifier: @"b"] frame];
      at = [z convertPoint: NSMakePoint(NSMaxX(r) - 8, NSMidY(r)) toView: nil];
      [z showDropOfIdentifier: @"c" atWindowPoint: at];
      mark = [[z valueForKey: @"tr_dropMarkFrame"] rectValue];
    };
    BOOL (^drop)(void) = ^{ f.will = f.did = 0; return [z dropTabWithIdentifier: @"c" title: @"C" view: Chat(@"c") closable: YES atWindowPoint: at]; };
    NSRect (^where)(NSString *) = ^(NSString *i) { return [[z groupForTabWithIdentifier: i] frame]; };
    NSDictionary *(^thirds)(void) = ^{ return @{ @"version": @1, @"focused": @"c", @"root": @{ @"split": @"row", @"fractions": @[ @0.3, @0.3, @0.4 ],
      @"children": @[ @{ @"tabs": @[ @"a" ] }, @{ @"tabs": @[ @"b" ] }, @{ @"tabs": @[ @"c" ], @"selected": @"c" } ] } }; };
    NSDictionary *(^joined)(void) = ^{ return @{ @"version": @1, @"focused": @"c", @"root": @{ @"split": @"row", @"fractions": @[ @0.5, @0.5 ],
      @"children": @[ @{ @"tabs": @[ @"a" ] }, @{ @"tabs": @[ @"b", @"c" ], @"selected": @"c" } ] } }; };

    f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)st; (void)n; return nil; };
    over();
    NSRect own = mark;
    [z showDropOfIdentifier: @"c" atWindowPoint: NSMakePoint(at.x - 3, at.y)];
    int hovered = f.asked;
    NSDictionary *told = f.last;
    BOOL ok = drop();
    Expect("N12: nil: the area's own layout, asked once for a place and once at the drop",
           ok && hovered == 1 && f.asked == 2 && NSEqualRects(own, where(@"c")) && f.will == 1 && f.did == 1);
    Expect("N12: it's told what layoutState then is", [told isEqual: [z layoutState]]);
    [z removeTabWithIdentifier: @"c"]; [z restoreLayoutState: start];

    f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)st; (void)n; return thirds(); };
    over(); ok = drop();
    Expect("N12: neighbours that make room: the mark is where it lands, one will and one did",
           ok && !NSEqualRects(mark, own) && NSEqualRects(mark, where(@"c")) && NSWidth(where(@"a")) < 300 && f.will == 1 && f.did == 1);
    [z removeTabWithIdentifier: @"c"]; [z restoreLayoutState: start];

    f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)st; (void)n; return joined(); };
    over(); ok = drop();
    Expect("N12: two places made one: the mark is the whole of it", ok && NSEqualRects(mark, where(@"c")) && [[z groups] count] == 2
           && [z groupForTabWithIdentifier: @"b"] == [z groupForTabWithIdentifier: @"c"] && [[z groupForTabWithIdentifier: @"c"].selectedIdentifier isEqual: @"c"]);
    [z removeTabWithIdentifier: @"c"]; [z restoreLayoutState: start];

    for (NSDictionary *no in @[ start, @{ @"version": @1, @"root": @{ @"split": @"row", @"children": @[] } }, @{ @"version": @7 } ])
      {
        f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)st; (void)n; return no; };
        over(); ok = drop();
        Expect("N12: a layout without the tab, or one that can't be used: the area's own", ok && NSEqualRects(mark, own) && NSEqualRects(where(@"c"), own));
        [z removeTabWithIdentifier: @"c"]; [z restoreLayoutState: start];
      }

    f.asked = 0;
    f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)st; return n == 1 ? thirds() : joined(); };
    over(); ok = drop();
    Expect("N12: another answer at the drop: that one is used", ok && NSWidth(mark) < 400 && [z groupForTabWithIdentifier: @"b"] == [z groupForTabWithIdentifier: @"c"]);
    [z removeTabWithIdentifier: @"c"]; [z restoreLayoutState: start];

    __block int took = 0;
    __weak TRTabArea *wz = z;
    f.fit = ^NSDictionary *(NSDictionary *st, int n) {
      (void)st; (void)n;
      took += [wz restoreLayoutState: joined()] + [wz closeTabWithIdentifier: @"a"] + [wz dropTabWithIdentifier: @"b" title: @"" view: nil closable: YES atWindowPoint: NSMakePoint(5, 250)];
      [wz removeTabWithIdentifier: @"a"]; [wz hideDrop]; wz.zoomedTabIdentifier = @"a";
      return nil;
    };
    f.will = 0; over();
    Expect("N12: calls to the area from inside it are ignored", took == 0 && f.will == 0 && [[z layoutState][@"root"] isEqual: start[@"root"]] && NSEqualRects(mark, own));
    [z hideDrop];

    /* its own tab, alone in its group, onto the other one's right edge */
    f.fit = ^NSDictionary *(NSDictionary *st, int n) { (void)n; NSMutableDictionary *d = [st mutableCopy]; NSMutableDictionary *r = [st[@"root"] mutableCopy]; r[@"fractions"] = @[ @0.25, @0.75 ]; d[@"root"] = r; return d; };
    TRTabView *src = [z groupForTabWithIdentifier: @"a"];
    NSRect r = where(@"b");
    at = [z convertPoint: NSMakePoint(NSMaxX(r) - 8, NSMidY(r)) toView: nil];
    [z tr_tabView: src dragTab: @"a" overWindowPoint: at];
    mark = [[z valueForKey: @"tr_dropMarkFrame"] rectValue];
    ok = [z tr_tabView: src dropTab: @"a" atWindowPoint: at];
    Expect("N12: the same for a tab of its own", ok && NSEqualRects(mark, where(@"a")) && NSWidth(mark) > 660 && NSMinX(where(@"b")) == 0);
    z.delegate = nil;
  }

  /* N13: the focused group's line, and -tabArea:didFocusGroup:. */
  {
    Fits *f = [Fits new];
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: z];
    [gW makeKeyAndOrderFront: nil];
    NSRect (^line)(void) = ^{ return [[z valueForKey: @"tr_outlineFrame"] rectValue]; };
    void (^update)(void) = ^{ [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: gW]; };
    NSTextField *fa = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 100, 24)], *fb = [[NSTextField alloc] initWithFrame: NSMakeRect(10, 10, 100, 24)];
    NSView *va = Chat(@"a"), *vb = Chat(@"b");
    [va addSubview: fa]; [vb addSubview: fb];
    [z addTabWithIdentifier: @"a" title: @"A" view: va closable: YES];
    z.delegate = f;
    z.outlinesFocusedGroup = YES;
    Expect("N13: one group: no line, and it fills the area", NSIsEmptyRect(line()) && NSEqualRects([[z groups][0] frame], [z bounds]));
    [z addTabWithIdentifier: @"b" title: @"B" view: vb closable: YES besideTab: @"a" edge: NSMaxXEdge];
    TRTabView *ga = [z groupForTabWithIdentifier: @"a"], *gb = [z groupForTabWithIdentifier: @"b"];
    [gW makeFirstResponder: fa]; update();
    BOOL key = [gW isKeyWindow];
    int n = f.focused;
    Expect("N13: a click in a's field: the app is told", f.focus == ga && z.focusedGroup == ga);
    NSRect la = line();
    Expect("N13: the line is round it, outside its views", key && NSEqualRects(la, NSInsetRect([ga frame], -2, -2)) && !NSIntersectsRect(la, [gb frame]));
    [gW makeFirstResponder: fb]; update(); update();
    Expect("N13: it goes with the keyboard, said once", f.focus == gb && f.focused == n + 1 && NSEqualRects(line(), NSInsetRect([gb frame], -2, -2)));
    z.zoomedTabIdentifier = @"b";
    Expect("N13: none while one is enlarged, which has the whole area", NSIsEmptyRect(line()) && NSEqualRects([gb frame], [z bounds]));
    z.zoomedTabIdentifier = nil;
    NSPoint p = [z convertPoint: NSMakePoint(8, 250) toView: nil];
    [z showDropOfIdentifier: @"c" atWindowPoint: p];
    NSRect mark = [[z valueForKey: @"tr_dropMarkFrame"] rectValue];
    BOOL hidden = NSIsEmptyRect(line());
    [z hideDrop];
    Expect("N13: none while a drag shows its mark, and back after it", hidden && !NSIsEmptyRect(line()));
    NSDictionary *was = [z layoutState];
    [z dropTabWithIdentifier: @"c" title: @"C" view: Chat(@"c") closable: YES atWindowPoint: p];
    Expect("N13: the mark is still exactly where it lands", NSEqualRects(mark, [[z groupForTabWithIdentifier: @"c"] frame]));
    [z removeTabWithIdentifier: @"c"];
    [z moveTabWithIdentifier: @"b" toGroupOfTab: @"a" atIndex: 1];
    n = f.focused;
    [z restoreLayoutState: was];
    Expect("N13: a restore tells the app too", f.focused > n && f.focus == z.focusedGroup);
    NSTextField *out = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)];
    NSView *both = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 900, 524)];
    [gW setContentView: both]; [both addSubview: z]; [both addSubview: out];
    [gW makeFirstResponder: fb]; update(); [gW displayIfNeeded];
    BOOL in = !NSIsEmptyRect(line());
    n = f.focused;
    [gW makeFirstResponder: out]; update();
    Expect("N13: none while the keyboard is outside the area; the group is still the focused one", in && NSIsEmptyRect(line()) && [z needsDisplay] && f.focused == n);
    [gW makeFirstResponder: fb]; update();
    [gW displayIfNeeded];
    gNotKey = YES;
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidResignKeyNotification object: gW];
    Expect("N13: none in a window that isn't key, drawn anew as it stops being", NSIsEmptyRect(line()) && [z needsDisplay]);
    gNotKey = NO;
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidBecomeKeyNotification object: gW];
    Expect("N13: and back with it", !NSIsEmptyRect(line()));
    /* What's in the group draws alone: the line isn't under it. */
    [[z groupForTabWithIdentifier: @"b"] setNeedsDisplay: YES];
    [gW displayIfNeeded];
    BOOL clear = YES;
    for (TRTabView *g in [z groups]) if (NSIntersectsRect(NSInsetRect(line(), 2, 2), [g frame]) && !NSContainsRect(NSInsetRect(line(), 2, 2), [g frame])) clear = NO;
    Expect("N13: no group lies under the line", clear);
    z.outlinesFocusedGroup = NO;
    Expect("N13: off: no line, no room for it", NSIsEmptyRect(line()) && NSMinX([[z groups][0] frame]) == 0 && NSMinY([[z groups][0] frame]) == 0);
    z.delegate = nil;
  }

#ifdef GNUSTEP
  /* N14: --tr-tab-group-gap and --tr-tab-group-radius (since 0.14.5). */
  {
    NSError *err = nil;
    TRRolePack *pk = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"tabgroups" error: &err];
    NSString *themeName = [TRRolePack activeThemeName];
    [pk setValue: @"#00ff00" forThemeToken: @"--tr-tab-group-behind"];
    [pk setValue: @"#0000ff" forThemeToken: @"--tr-border"];
    [pk setValue: @"#ff00ff" forThemeToken: @"--tr-tab-group-focus"];
    [TRRolePack registerPack: pk forTheme: themeName];
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: z];
    [gW makeKeyAndOrderFront: nil];
    /* A long text in black on red, scrolled, to its edges. */
    NSScrollView *(^red)(void) = ^{
      NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
      NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
      [tv setBackgroundColor: [NSColor redColor]]; [tv setDrawsBackground: YES];
      [tv setAutoresizingMask: NSViewWidthSizable];
      [tv setVerticallyResizable: YES]; [tv setMaxSize: NSMakeSize(1e6, 1e6)];
      [tv setString: [@"" stringByPaddingToLength: 6000 withString: @"line\n" startingAtIndex: 0]];
      [sv setDocumentView: tv];
      [tv sizeToFit];
      return sv;
    };
    NSScrollView *ta = red(), *tb = red();
    [z addTabWithIdentifier: @"a" title: @"A" view: ta closable: YES];
    [z addTabWithIdentifier: @"b" title: @"B" view: tb closable: YES besideTab: @"a" edge: NSMaxXEdge];
    [z addTabWithIdentifier: @"c" title: @"C" view: Chat(@"c") closable: YES besideTab: @"b" edge: NSMaxYEdge];
    TRTabView *ga = [z groupForTabWithIdentifier: @"a"], *gb = [z groupForTabWithIdentifier: @"b"], *gc = [z groupForTabWithIdentifier: @"c"];
    /* 1 pt, or at a fractional scale the next device pixel edge after it
       (groups lie on device pixels, 0.14.11): never less, never a pixel
       more. */
    {
      CGFloat k = MAX(1, [[z window] userSpaceScaleFactor]);
      CGFloat gx = NSMinX([gb frame]) - NSMaxX([ga frame]), gy = NSMinY([gc frame]) - NSMaxY([gb frame]);
      printf("     N14: gaps %.3f and %.3f at %.2fx\n", gx, gy, k);
      Expect("N14: without the tokens: 1 pt between (a device pixel more at most), no corners",
             OneGap(gx, k) && OneGap(gy, k) && [[ga subviews] count] == 2);
    }
    NSDictionary *was = [z layoutState];
    [pk setValue: @"4px" forThemeToken: @"--tr-tab-group-gap"];
    [pk setValue: @"8px" forThemeToken: @"--tr-tab-group-radius"];
    [TRRolePack registerPack: pk forTheme: themeName];
    [z setFrame: NSMakeRect(0, 0, 900, 499)]; [z setFrame: NSMakeRect(0, 0, 900, 500)];
    Expect("N14: a gap of 4, and the groups fill the rest", NSMinX([gb frame]) - NSMaxX([ga frame]) == 4 && NSMinY([gc frame]) - NSMaxY([gb frame]) == 4
           && NSMinX([ga frame]) == 0 && NSMaxX([gb frame]) == 900 && NSMaxY([gc frame]) == 500);
    Expect("N14: the saved layout is the same with another gap", [was isEqual: [z layoutState]]);
    [z restoreLayoutState: was];
    ga = [z groupForTabWithIdentifier: @"a"]; gb = [z groupForTabWithIdentifier: @"b"]; gc = [z groupForTabWithIdentifier: @"c"];
    Expect("N14: and restores to it", [was isEqual: [z layoutState]] && NSMinX([gb frame]) - NSMaxX([ga frame]) == 4);

    /* Pixels of the window, as shown. */
    NSBitmapImageRep *(^shot)(void) = ^{
      [z lockFocus];
      NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [z bounds]];
      [z unlockFocus];
      return r;
    };
    NSColor *(^at)(NSBitmapImageRep *, CGFloat, CGFloat) = ^(NSBitmapImageRep *r, CGFloat x, CGFloat y) {
      CGFloat k = [r pixelsWide] / NSWidth([z bounds]);
      return [[r colorAtX: (NSInteger)(x * k) y: (NSInteger)(y * k)] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
    };
    BOOL (^green)(NSColor *) = ^(NSColor *c) { return (BOOL)([c greenComponent] > 0.8 && [c redComponent] < 0.3); };
    BOOL (^corners)(void) = ^{
      NSBitmapImageRep *r = shot();
      BOOL all = YES;
      for (TRTabView *g in [z groups])
        {
          NSRect f = [g frame];
          NSPoint q[4] = { NSMakePoint(NSMinX(f) + 0.5, NSMinY(f) + 0.5), NSMakePoint(NSMaxX(f) - 1.5, NSMinY(f) + 0.5),
                           NSMakePoint(NSMinX(f) + 0.5, NSMaxY(f) - 1.5), NSMakePoint(NSMaxX(f) - 1.5, NSMaxY(f) - 1.5) };
          for (int i = 0; i < 4; i++) if (!green(at(r, q[i].x, q[i].y)))
            {
              NSColor *c = at(r, q[i].x, q[i].y);
              printf("     N14 corner %d of %s: %.2f %.2f %.2f\n", i, [[g selectedIdentifier] UTF8String], [c redComponent], [c greenComponent], [c blueComponent]);
              all = NO;
            }
        }
      return all;
    };
    Pump(); [gW display]; [gW flushWindow];
    Expect("N14: every corner shows what's behind", corners());
    NSRect fa = [ga frame];
    NSColor *edge = at(shot(), NSMinX(fa) + 0.5, NSMidY(fa));
    Expect("N14: a 1 pt line along the edge", [edge blueComponent] > 0.8 && [edge redComponent] < 0.4);

    /* What's under a corner draws alone, as typing and a blinking cursor do. */
    [[ta documentView] setNeedsDisplay: YES];
    [gW displayIfNeeded];
    Expect("N14: still there after the text under them drew alone", corners());
    /* It scrolls: the pixels move, the corners' don't stay behind. A text
       view draws itself whole; a plain view only what's new to it. */
    NSScrollView *plain = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
    Paper *paper = [[Paper alloc] initWithFrame: NSMakeRect(0, 0, 2000, 3000)];
    [plain setDocumentView: paper];
    [z addTabWithIdentifier: @"p" title: @"P" view: plain closable: YES inGroupOfTab: @"a"];
    for (NSString *tab in @[ @"a", @"p" ])
      {
        NSScrollView *sv = [tab isEqual: @"p"] ? plain : ta;
        [ga selectTabWithIdentifier: tab];
        Pump(); [gW display];
        BOOL clean = YES;
        CGFloat y0 = NSMinY([[sv contentView] bounds]);
        for (int i = 1; i <= 12 && clean; i++)
          {
            NSClipView *cv = [sv contentView];
            [cv scrollToPoint: NSMakePoint(0, y0 + i * 2)];
            [sv reflectScrolledClipView: cv];
            [gW displayIfNeeded];
            NSBitmapImageRep *r = shot();
            clean = corners();
            NSRect t = [z convertRect: [cv bounds] fromView: cv];
            for (CGFloat y = NSMinY(t) + 9; y < NSMaxY(t) - 9; y += 1)
              for (int k = 0; k < 2; k++)
                {
                  NSColor *c = at(r, k ? NSMaxX(fa) - 2.5 : NSMinX(fa) + 1.5, y);
                  if (!green(c) && !([c blueComponent] > 0.8 && [c redComponent] < 0.5)) continue;
                  if (clean) printf("     N14 smear in %s on side %d at %.0f after %d\n", [tab UTF8String], k, y, i);
                  clean = NO;
                }
          }
        printf("     N14 %s scrolled by %.0f\n", [tab UTF8String], NSMinY([[sv contentView] bounds]) - y0);
        Expect([tab isEqual: @"p"] ? "N14: a plain view that scrolls leaves no trace of them" : "N14: nor does a text", clean && fabs(NSMinY([[sv contentView] bounds]) - y0) == 24);
      }
    [z removeTabWithIdentifier: @"p"];
    Expect("N14: a click in a corner goes to what's under it", ![[z hitTest: NSMakePoint(NSMaxX(fa) - 2, NSMaxY(fa) - 2)] isKindOfClass: NSClassFromString(@"TRTabGroupFrame")]);

    /* The whole gap drags; the least size counts it. */
    CGFloat before = NSWidth([ga frame]);
    CGFloat px = [z convertSize: NSMakeSize(1, 0) toView: nil].width;
    NSPoint from = [z convertPoint: NSMakePoint(NSMaxX([ga frame]) + 3.5, 120) toView: nil], to = NSMakePoint(from.x - 100 * px, from.y);
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, to) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, to) atStart: NO];
    [z mouseDown: Mouse(NSEventTypeLeftMouseDown, from)];
    Expect("N14: the divider drags from the gap's far edge", fabs(before - NSWidth([ga frame]) - 100) < 2 && NSMinX([gb frame]) - NSMaxX([ga frame]) == 4);
    to = NSMakePoint(from.x - 800 * px, from.y); from.x -= 100 * px;
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, to) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, to) atStart: NO];
    [z mouseDown: Mouse(NSEventTypeLeftMouseDown, from)];
    Expect("N14: and stops at the least size", fabs(NSWidth([ga frame]) - z.minimumGroupSize.width) < 1.5);
    [z restoreLayoutState: was];

    /* A drop's mark is where it lands. */
    NSPoint p = [z convertPoint: NSMakePoint(10, 260) toView: nil];
    [z showDropOfIdentifier: @"d" atWindowPoint: p];
    NSRect m = [z tr_dropMarkFrame];
    [z dropTabWithIdentifier: @"d" title: @"D" view: Chat(@"d") closable: YES atWindowPoint: p];
    Expect("N14: the mark is exactly the new group", !NSIsEmptyRect(m) && NSEqualRects(m, [[z groupForTabWithIdentifier: @"d"] frame]));

    /* The focus line bends with them. */
    z.outlinesFocusedGroup = YES;
    [gW makeFirstResponder: [tb documentView]];
    [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: gW];
    Pump(); [gW display];
    gb = [z groupForTabWithIdentifier: @"b"];
    NSRect fb = [gb frame];
    NSBitmapImageRep *r = shot();
    NSColor *side = at(r, NSMinX(fb) - 1, NSMidY(fb)), *bend = at(r, NSMinX(fb) + 1.5, NSMinY(fb) + 1.5), *out = at(r, NSMinX(fb) - 1.5, NSMinY(fb) - 1.5);
    printf("     N14 line: side %.2f %.2f %.2f; bend %.2f %.2f %.2f; outside %.2f %.2f %.2f\n", [side redComponent], [side greenComponent], [side blueComponent],
           [bend redComponent], [bend greenComponent], [bend blueComponent], [out redComponent], [out greenComponent], [out blueComponent]);
    Expect("N14: the focused group's line is round and whole at the bend", z.focusedGroup == gb && [side redComponent] > 0.8 && [side blueComponent] > 0.8 && [side greenComponent] < 0.3
           && [bend redComponent] > 0.4 && [bend blueComponent] > 0.4 && !([out redComponent] > 0.8 && [out greenComponent] < 0.3));

    z.zoomedTabIdentifier = @"a";
    Expect("N14: an enlarged group has the whole area and square corners", NSEqualRects([[z groupForTabWithIdentifier: @"a"] frame], [z bounds])
           && [[[z groupForTabWithIdentifier: @"a"] subviews] count] == 2);
    z.zoomedTabIdentifier = nil;
    for (NSString *i in @[ @"b", @"c", @"d" ]) [z removeTabWithIdentifier: i];
    Expect("N14: one group: no gap, no corners", NSEqualRects([[z groups][0] frame], [z bounds]) && [[[z groups][0] subviews] count] == 2);
    [TRRolePack registerPack: nil forTheme: themeName];
  }

  /* N15: a tab that's alone is the whole strip (since 0.14.5). */
  {
    NSError *err = nil;
    TRRolePack *pk = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"lone" error: &err];
    NSString *themeName = [TRRolePack activeThemeName];
    [pk setValue: @"TestTab" forThemeToken: @"--tr-tab-theme-style"];
    [pk setValue: @"#ff0000" forThemeToken: @"--tr-state-info"];
    [pk setValue: @"#00ffff" forThemeToken: @"--tr-state-info-text"];
    [TRRolePack registerPack: pk forTheme: themeName];
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 300)];
    [gW setContentView: z];
    z.loneTabFillsStrip = YES;
    z.showsOverflowCount = YES;
    [z addTabWithIdentifier: @"l1" title: @"One" view: Chat(@"l1") closable: YES];
    TRTabView *g = [z groups][0];
    NSView *end = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 60, 24)];
    Expect("N15 a group gets the area's showsOverflowCount", g.showsOverflowCount);
    g.accessoryView = end;
    TRTabAppearance *ap = [TRTabAppearance new];
    ap.tint = @"--tr-state-info";
    [g setAppearance: ap forTabWithIdentifier: @"l1"];
    NSRect r = [g rectForTabWithIdentifier: @"l1"], x = [g closeButtonRectForTabWithIdentifier: @"l1"], e = [g convertRect: [end bounds] fromView: end], add = [g addButtonRect];
    Expect("N15: a lone tab is the whole strip, its close button last, the end view and + before it",
           NSMinX(r) == 0 && NSWidth(r) == 900 && NSHeight(r) == [g stripHeight] && NSMaxX(x) > 880 && NSMaxX(e) <= NSMinX(x) && NSMaxX(add) <= NSMinX(e) + 1 && NSMinX(add) > 700);
    gThemeTabs = YES; gThemeCalls = [NSMutableArray array];
    [[g tabStrip] display];
    NSDictionary *c = [gThemeCalls lastObject];
    Expect("N15: the theme gets alone, and the whole strip", [c[@"state"] ? c[@"state"][@"alone"] : c[@"alone"] boolValue] && NSWidth([c[@"frame"] rectValue]) == 900);
    /* A second tab, and away again: as drawn at each step. */
    gThemeCalls = [NSMutableArray array];
    [z addTabWithIdentifier: @"l2" title: @"Two" view: Chat(@"l2") closable: YES inGroupOfTab: @"l1"];
    [gW displayIfNeeded];
    BOOL two = [gThemeCalls count] >= 2;
    for (NSDictionary *d in gThemeCalls) if ([d[@"alone"] boolValue] || NSWidth([d[@"frame"] rectValue]) > 300) two = NO;
    Expect("N15: two tabs are tabs, from the first drawing", two && NSWidth([g rectForTabWithIdentifier: @"l1"]) <= g.maximumTabWidth);
    gThemeCalls = [NSMutableArray array];
    [z removeTabWithIdentifier: @"l2"];
    [gW displayIfNeeded];
    BOOL one = [gThemeCalls count] >= 1;
    for (NSDictionary *d in gThemeCalls) if (![d[@"alone"] boolValue]) one = NO;
    Expect("N15: and one is the whole strip again, with no plain strip between", one);
    gThemeTabs = NO;
    [pk setValue: @"" forThemeToken: @"--tr-tab-theme-style"];
    [TRRolePack registerPack: pk forTheme: themeName];
    [gW display];
    NSView *st = [g tabStrip];
    [st lockFocus];
    NSBitmapImageRep *b = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [st bounds]];
    [st unlockFocus];
    CGFloat k = [b pixelsWide] / 900.0;
    BOOL filled = YES;
    for (NSNumber *px in @[ @1, @450, @600, @898 ])
      {
        NSColor *q = [[b colorAtX: (NSInteger)([px doubleValue] * k) y: (NSInteger)(2 * k)] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
        if ([q redComponent] < 0.8 || [q greenComponent] > 0.3) { filled = NO; printf("     N15 at %s: %.2f %.2f %.2f\n", [[px description] UTF8String], [q redComponent], [q greenComponent], [q blueComponent]); }
      }
    Expect("N15: drawn flat, the tint fills it from edge to edge", filled);
    /* The close button closes; a drag from the far end is the tab's. */
    [z addTabWithIdentifier: @"l3" title: @"Three" view: Chat(@"l3") closable: YES besideTab: @"l1" edge: NSMaxXEdge];
    TRTabView *g1 = [z groupForTabWithIdentifier: @"l1"], *g3 = [z groupForTabWithIdentifier: @"l3"];
    Expect("N15: a group made later does it too", fabs(NSWidth([g3 rectForTabWithIdentifier: @"l3"]) - NSWidth([g3 frame])) < 0.001);
    NSPoint from = [g3 convertPoint: NSMakePoint(NSWidth([g3 frame]) / 2, 10) toView: nil];
    NSRect s1 = [g1 convertRect: [[g1 tabStrip] frame] toView: nil];
    NSPoint to = NSMakePoint(NSMidX(s1), NSMidY(s1));
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(from.x - 20, from.y - 40)) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, to) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, to) atStart: NO];
    [[g3 tabStrip] mouseDown: Mouse(NSEventTypeLeftMouseDown, from)];
    Pump();
    Expect("N15: it drags by its middle into the other group", [[z groups] count] == 1 && [[[z groups][0] tabIdentifiers] count] == 2);
    [z removeTabWithIdentifier: @"l1"];
    g = [z groups][0];
    x = [g closeButtonRectForTabWithIdentifier: @"l3"];
    NSPoint cp = [g convertPoint: NSMakePoint(NSMidX(x), NSMidY(x)) toView: nil];
    [[g tabStrip] mouseDown: Mouse(NSEventTypeLeftMouseDown, cp)];
    Expect("N15: its close button closes it", [[z tabIdentifiers] count] == 0);
    [TRRolePack registerPack: nil forTheme: themeName];
  }
#endif

  /* N8: -setFrame: lays the area out (GNUstep doesn't route it through
     -setFrameSize:), zoomed and not; while zoomed, a layout gives the
     group only its full frame and never takes it out of the window. */
  {
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: z];
    NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
    [z addTabWithIdentifier: @"z1" title: @"One" view: Chat(@"z1") closable: YES];
    [z addTabWithIdentifier: @"z2" title: @"Two" view: tv closable: YES besideTab: @"z1" edge: NSMaxXEdge];
    Pump();
    [z setFrame: NSMakeRect(0, 0, 700, 500)];
    NSRect g1 = [[z groupForTabWithIdentifier: @"z1"] frame], g2 = [[z groupForTabWithIdentifier: @"z2"] frame];
    Expect("N8: setFrame: lays the groups out across the new width", fabs(NSMaxX(g2) - 700) < 1 && NSWidth(g1) < 360);
    [z setFrame: NSMakeRect(0, 0, 900, 500)];
    z.zoomedTabIdentifier = @"z2";
    Pump();
    TRTabView *zg = [z groupForTabWithIdentifier: @"z2"];
    [gW makeFirstResponder: tv];
    int moved = 0;
    FrameCount *fc = [FrameCount new];
    [zg setPostsFrameChangedNotifications: YES];
    [[NSNotificationCenter defaultCenter] addObserver: fc selector: @selector(changed:) name: NSViewFrameDidChangeNotification object: zg];
    NSView *sup0 = [zg superview];
    NSUInteger idx0 = [[sup0 subviews] indexOfObjectIdenticalTo: zg];
    [z setFrame: NSMakeRect(0, 0, 700, 500)];
    Pump();
    if ([zg superview] != sup0 || [[sup0 subviews] indexOfObjectIdenticalTo: zg] != idx0) moved++;
    printf("     N8 zoomed: group %s in area %s; frame changes %d; keyboard %s\n", [NSStringFromRect([zg frame]) UTF8String],
           [NSStringFromRect([z bounds]) UTF8String], fc.count, [NSStringFromClass([[gW firstResponder] class]) UTF8String]);
    Expect("N8: zoomed, setFrame: gives the group the area's bounds", NSEqualRects([zg frame], [z bounds]));
    Expect("N8: zoomed, one frame change (no narrow pass), not re-added, the keyboard stays",
           fc.count == 1 && moved == 0 && [gW firstResponder] == tv);
    fc.count = 0;
    [z setNeedsDisplay: YES];
    [z setFrame: [z frame]];
    Pump();
    Expect("N8: zoomed, a layout at the same size changes nothing", fc.count == 0 && [gW firstResponder] == tv);
    [[NSNotificationCenter defaultCenter] removeObserver: fc];
    z.zoomedTabIdentifier = nil;
    Pump();
    Expect("N8: unzoomed after a resize: the groups share 700", fabs(NSMaxX([[z groupForTabWithIdentifier: @"z2"] frame]) - 700) < 1
           && NSWidth([[z groupForTabWithIdentifier: @"z1"] frame]) < 360);
  }

  /* N9: the seven (aimanager-next 9010353) and will-change for a reorder. */
  {
    TRTabArea *b = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: b];
    SevenDel *sd = [SevenDel new];
    b.delegate = sd;
    [b addTabWithIdentifier: @"s1" title: @"One" view: Chat(@"s1") closable: YES];
    [b addTabWithIdentifier: @"s2" title: @"Two" view: Chat(@"s2") closable: YES besideTab: @"s1" edge: NSMaxXEdge];
    [b addTabWithIdentifier: @"s3" title: @"Three" view: Chat(@"s3") closable: YES inGroupOfTab: @"s2"];
    Pump();
    TRTabView *ga = [b groupForTabWithIdentifier: @"s1"], *gb = [b groupForTabWithIdentifier: @"s2"];
    NSView *sa = [ga tabStrip], *sb = [gb tabStrip];

    /* 1: a group's only tab drags to another group's strip; its group goes. */
    NSRect r1 = [sa convertRect: [ga rectForTabWithIdentifier: @"s1"] fromView: ga];
    NSPoint from = [sa convertPoint: NSMakePoint(NSMidX(r1), NSMidY(r1)) toView: nil];
    NSRect bs = [gb convertRect: [sb frame] toView: nil];
    NSPoint to = NSMakePoint(NSMaxX(bs) - 60, NSMidY(bs));
    sd.will = sd.did = 0;
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(from.x + 30, from.y + 40)) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, to) atStart: NO];
    [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, to) atStart: NO];
    [sa mouseDown: Mouse(NSEventTypeLeftMouseDown, from)];
    Pump();
    printf("     N9 sole drag: s1 in %s; groups %lu; will %d did %d\n", [b groupForTabWithIdentifier: @"s1"] == gb ? "the other group" : "?",
           (unsigned long)[[b groups] count], sd.will, sd.did);
    Expect("N9: a group's only tab drags into another group, its group goes; one will, one did",
           [b groupForTabWithIdentifier: @"s1"] == gb && [[b groups] count] == 1 && sd.will == 1 && sd.did == 1);

    /* will-change before a reorder by key or code; did after. */
    sd.will = sd.did = 0;
    [gb moveTabWithIdentifier: @"s1" toIndex: 0];
    Expect("N9: a reorder sends will first, then did, once each", sd.will == 1 && sd.did == 1 && sd.willBeforeDid);
    /* A close from the strip (×): will, then did. */
    sd.will = sd.did = 0;
    BOOL cl = [gb closeTabWithIdentifier: @"s3"];
    Expect("N9: a close from the strip sends will and did once each", cl && sd.will == 1 && sd.did == 1);

    /* 4: double click; 6: the menu; didSelect. */
    [b addTabWithIdentifier: @"s4" title: @"Four" view: Chat(@"s4") closable: YES inGroupOfTab: @"s1"];
    Pump();
    NSRect r4 = [sb convertRect: [gb rectForTabWithIdentifier: @"s4"] fromView: gb];
    NSPoint p4 = [sb convertPoint: NSMakePoint(NSMidX(r4), NSMidY(r4)) toView: nil];
    NSEvent *dbl = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p4 modifierFlags: 0 timestamp: ++gStamp
                                  windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 2 pressure: 1];
    [sb mouseDown: dbl];
    Expect("N9: a double click reaches the area's delegate with the tab", [sd.doubled isEqual: @"s4"]);
    NSString *selBefore = gb.selectedIdentifier;
    NSRect r1b = [sb convertRect: [gb rectForTabWithIdentifier: @"s1"] fromView: gb];
    NSPoint p1 = [sb convertPoint: NSMakePoint(NSMidX(r1b), NSMidY(r1b)) toView: nil];
    NSEvent *rc = [NSEvent mouseEventWithType: NSEventTypeRightMouseDown location: p1 modifierFlags: 0 timestamp: ++gStamp
                                 windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
    NSMenu *m = [sb menuForEvent: rc];
    Expect("N9: a right click asks for that tab's menu; the selection stays",
           m != nil && [[m title] isEqual: @"s1"] && [gb.selectedIdentifier isEqual: selBefore]);
    sd.selected = nil;
    [gb selectTabWithIdentifier: @"s1"];
    Expect("N9: the area tells its delegate of a selection", [sd.selected isEqual: @"s1"]);

    /* 5: a middle click closes, as the close button does. */
    NSEvent *mid = [NSEvent mouseEventWithType: NSEventTypeOtherMouseDown location: p4 modifierFlags: 0 timestamp: ++gStamp
                                  windowNumber: [gW windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
    printf("     N9 middle click: synthetic buttonNumber %ld\n", (long)[mid buttonNumber]);
    if ([mid buttonNumber] == 2)
      {
        [sb otherMouseDown: mid];
        Expect("N9: a middle click closes the tab under it", [b groupForTabWithIdentifier: @"s4"] == nil);
      }
    else
      printf("obs  N9: the synthetic event has no button number 2 here; middle click not driven\n");

    /* 7: tooltips travel; 2/3: the new appearance fields compare and copy. */
    [b setToolTip: @"5 · Parallax effect" forTabWithIdentifier: @"s2"];
    [b moveTabWithIdentifier: @"s2" toNewGroupBeside: @"s1" edge: NSMinYEdge];
    Pump();
    NSString *tipMoved = [[b groupForTabWithIdentifier: @"s2"] toolTipForTabWithIdentifier: @"s2"];
    [b restoreLayoutState: [b layoutState]];
    Pump();
    Expect("N9: a tooltip stays through a move and a restore", [tipMoved isEqual: @"5 · Parallax effect"]
           && [[[b groupForTabWithIdentifier: @"s2"] toolTipForTabWithIdentifier: @"s2"] isEqual: @"5 · Parallax effect"]);
    TRTabAppearance *ap1 = [TRTabAppearance new], *ap2;
    ap1.tint = @"--tr-state-info, #1c71d8"; ap1.tintText = @"--tr-accent-text, #ffffff";
    ap1.trailingCount = 1; ap1.countTint = @"--tr-state-error, #c01c28"; ap1.countText = @"--x, #ffffff";
    ap2 = [ap1 copy];
    ap2.countTint = @"--other";
    Expect("N9: tintText, countTint and countText copy and compare", [[ap1 copy] isEqual: ap1] && ![ap2 isEqual: ap1]);
    [b setAppearance: ap1 forTabWithIdentifier: @"s1"];
    TRTabView *g1 = [b groupForTabWithIdentifier: @"s1"];
    [g1 selectTabWithIdentifier: @"s1"];
    Pump();
    NSView *st = [g1 tabStrip];
    NSRect rr = [st convertRect: [g1 rectForTabWithIdentifier: @"s1"] fromView: g1];
    NSBitmapImageRep *rep = [st bitmapImageRepForCachingDisplayInRect: [st bounds]];
    [st cacheDisplayInRect: [st bounds] toBitmapImageRep: rep];
    CGFloat k = [rep pixelsWide] / MAX(1.0, NSWidth([st bounds]));
    NSColor *fill = [[rep colorAtX: (NSInteger)((NSMinX(rr) + 4) * k) y: (NSInteger)(NSMidY(rr) * k)] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
    printf("     N9 tinted fill %.2f %.2f %.2f (fallback #1c71d8)\n", [fill redComponent], [fill greenComponent], [fill blueComponent]);
    Expect("N9: a tint with a fallback colour fills the selected tab with it where the pack lacks the token",
           fill && [fill blueComponent] > 0.7 && [fill redComponent] < 0.3);
  }

#ifdef GNUSTEP
  /* N10: --tr-tab-theme-style hands each tab's background to the theme;
     --tr-tab-strip-gap 0 joins the selected tab to the content;
     --tr-state-NAME-text colours a state tint's selected text. */
  {
    NSError *err = nil;
    TRRolePack *pk = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"tabhook" error: &err];
    [pk setValue: @"TestTab" forThemeToken: @"--tr-tab-theme-style"];
    NSString *themeName = [TRRolePack activeThemeName];
    [TRRolePack registerPack: pk forTheme: themeName];
    TRTabView *t = [[TRTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
    [gW setContentView: t];
    [t addTabWithIdentifier: @"h1" title: @"One" view: Chat(@"h1") closable: NO];
    [t addTabWithIdentifier: @"h2" title: @"Two" view: Chat(@"h2") closable: NO];
    [t addTabWithIdentifier: @"h3" title: @"Three" view: Chat(@"h3") closable: NO];
    TRTabAppearance *ap = [TRTabAppearance new];
    ap.tint = @"--tr-state-info, #1c71d8";
    [t setAppearance: ap forTabWithIdentifier: @"h3"];
    [t selectTabWithIdentifier: @"h2"];
    Pump();
    NSView *strip = [t tabStrip];
    NSColor *(^px)(CGFloat, CGFloat) = ^NSColor *(CGFloat x, CGFloat y) {
      NSBitmapImageRep *rep = [strip bitmapImageRepForCachingDisplayInRect: [strip bounds]];
      [strip cacheDisplayInRect: [strip bounds] toBitmapImageRep: rep];
      CGFloat k = [rep pixelsWide] / MAX(1.0, NSWidth([strip bounds]));
      return [[rep colorAtX: (NSInteger)(x * k) y: (NSInteger)(y * k)] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
    };
    NSRect r2 = [strip convertRect: [t rectForTabWithIdentifier: @"h2"] fromView: t];
    gThemeTabs = YES; gThemeCalls = [NSMutableArray array];
    [strip display];
    NSColor *c = px(NSMinX(r2) + 3, NSMidY(r2));
    NSColor *under = px(NSMidX(r2), NSMaxY([strip bounds]) - 0.5);
    NSDictionary *c1 = nil, *c2 = nil, *c3 = nil;
    for (NSDictionary *d in gThemeCalls)
      {
        NSRect f = [d[@"frame"] rectValue];
        if (NSMidX(f) < NSMinX(r2)) c1 = d; else if (NSMidX(f) > NSMaxX(r2)) c3 = d; else c2 = d;
      }
    printf("     N10 theme calls %lu; selected tab pixel %.2f %.2f %.2f; under it %.2f %.2f %.2f\n", (unsigned long)[gThemeCalls count],
           [c redComponent], [c greenComponent], [c blueComponent], [under redComponent], [under greenComponent], [under blueComponent]);
    Expect("N10: the theme is asked once per shown tab with the style, whole frames and the state",
           [gThemeCalls count] >= 3 && [c2[@"style"] isEqual: @"TestTab"] && [c2[@"selected"] boolValue] && ![c1[@"selected"] boolValue]
           && [c1[@"first"] boolValue] && ![c2[@"first"] boolValue] && [c3[@"last"] boolValue] && c3[@"tint"] != nil && c1[@"tint"] == nil
           && fabs(NSHeight([c2[@"frame"] rectValue]) - NSHeight([strip bounds])) < 1.5);
    Expect("N10: what the theme drew stays (no flat fill over it), down to the strip's edge",
           c && [c greenComponent] > 0.9 && [c redComponent] < 0.1 && under && [under greenComponent] > 0.9);
    /* The attention dot on a theme's background gets a ring in the text
       colour, so a dot the colour of the surface still shows. */
    [t setNeedsAttention: YES forTabWithIdentifier: @"h1"];
    [strip display];
    NSRect r1 = [strip convertRect: [t rectForTabWithIdentifier: @"h1"] fromView: t];
    NSColor *ring = px(NSMinX(r1) + 12 - 0.75, NSMidY(r1));
    printf("     N10 attention ring %.2f %.2f %.2f\n", [ring redComponent], [ring greenComponent], [ring blueComponent]);
    Expect("N10: on a theme's background the attention dot has a ring (not the theme's colour)", ring && [ring greenComponent] < 0.8);
    [t setNeedsAttention: NO forTabWithIdentifier: @"h1"];
    gThemeTabs = NO;
    [strip display];
    c = px(NSMinX(r2) + 3, NSMidY(r2));
    Expect("N10: a theme answering NO gets the flat drawing", c && [c greenComponent] < 0.6);

    /* gap 0, no theme hook: the selected fill reaches the strip's edge. */
    [pk setValue: @"" forThemeToken: @"--tr-tab-theme-style"];
    [pk setValue: @"0" forThemeToken: @"--tr-tab-strip-gap"];
    [pk setValue: @"#ff0000" forThemeToken: @"--tr-tab-selected-fill"];
    [pk setValue: @"#ff00ff" forThemeToken: @"--tr-state-info-text"];
    [TRRolePack registerPack: pk forTheme: themeName];
    [strip display];
    under = px(NSMinX(r2) + 5, NSMaxY([strip bounds]) - 0.5);   /* left of the indicator (8 pt in) */
    NSColor *corner = px(NSMinX(r2) + 3, NSMaxY([strip bounds]) - 1.5);
    printf("     N10 gap 0: under the selected tab %.2f %.2f %.2f; bottom corner %.2f %.2f %.2f\n",
           [under redComponent], [under greenComponent], [under blueComponent], [corner redComponent], [corner greenComponent], [corner blueComponent]);
    Expect("N10: --tr-tab-strip-gap 0: the selected tab covers the hairline, square at the bottom",
           under && [under redComponent] > 0.8 && [under greenComponent] < 0.25 && corner && [corner redComponent] > 0.8 && [corner greenComponent] < 0.25);

    /* --tr-state-info-text on the selected tinted tab's title. */
    [t selectTabWithIdentifier: @"h3"];
    [strip display];
    NSRect r3 = [strip convertRect: [t rectForTabWithIdentifier: @"h3"] fromView: t];
    NSBitmapImageRep *rep = [strip bitmapImageRepForCachingDisplayInRect: [strip bounds]];
    [strip cacheDisplayInRect: [strip bounds] toBitmapImageRep: rep];
    CGFloat k = [rep pixelsWide] / MAX(1.0, NSWidth([strip bounds]));
    int magenta = 0;
    for (CGFloat x = NSMinX(r3) + 8; x < NSMaxX(r3) - 8; x += 0.5)
      for (CGFloat y = NSMinY(r3) + 6; y < NSMaxY(r3) - 6; y += 0.5)
        {
          NSColor *q = [[rep colorAtX: (NSInteger)(x * k) y: (NSInteger)(y * k)] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
          if ([q redComponent] > 0.6 && [q blueComponent] > 0.6 && [q greenComponent] < 0.35) magenta++;
        }
    printf("     N10 state text: %d magenta-ish samples in the title\n", magenta);
    Expect("N10: a state tint's selected title takes --tr-state-NAME-text", magenta > 4);
    [TRRolePack registerPack: nil forTheme: themeName];
  }
#endif

  /* N11: the middle of a group takes a tab as its strip does, for a tab's
     own drag and for a drop from outside. */
  {
    TRTabArea *m = [[TRTabArea alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: m];
    SevenDel *md = [SevenDel new];
    m.delegate = md;
    [m addTabWithIdentifier: @"m1" title: @"One" view: Chat(@"m1") closable: YES];
    [m addTabWithIdentifier: @"m4" title: @"Four" view: Chat(@"m4") closable: YES inGroupOfTab: @"m1"];
    [m addTabWithIdentifier: @"m2" title: @"Two" view: Chat(@"m2") closable: YES besideTab: @"m1" edge: NSMaxXEdge];
    [m addTabWithIdentifier: @"m3" title: @"Three" view: Chat(@"m3") closable: YES inGroupOfTab: @"m2"];
    [m addTabWithIdentifier: @"mt" title: @"Table" view: Chat(@"mt") closable: NO besideTab: @"m1" edge: NSMaxYEdge];
    [m setStripHidden: YES forTabWithIdentifier: @"mt"];
    [[m groupForTabWithIdentifier: @"m2"] selectTabWithIdentifier: @"m2"];
    Pump();
    TRTabView *g1 = [m groupForTabWithIdentifier: @"m1"], *g2 = [m groupForTabWithIdentifier: @"m2"], *gt = [m groupForTabWithIdentifier: @"mt"];
    NSRect f2 = [g2 frame], ft = [gt frame];
    NSPoint (^at)(NSRect, CGFloat, CGFloat) = ^NSPoint (NSRect f, CGFloat x, CGFloat y) {
      return [m convertPoint: NSMakePoint(NSMinX(f) + NSWidth(f) * x, NSMinY(f) + NSHeight(f) * y) toView: nil];
    };
    printf("     N11 group %s, table %s\n", [NSStringFromRect(f2) UTF8String], [NSStringFromRect(ft) UTF8String]);

    /* The mark, zone by zone. */
    BOOL inMid = [m showDropOfIdentifier: @"new" atWindowPoint: at(f2, 0.5, 0.55)];
    NSRect kMid = [m tr_dropMarkFrame];
    NSView *under = [m hitTest: [[m superview] convertPoint: at(f2, 0.5, 0.55) fromView: nil]];
    BOOL markTakes = [NSStringFromClass([under class]) isEqual: @"TRTabAreaMark"];
    BOOL inRight = [m showDropOfIdentifier: @"new" atWindowPoint: at(f2, 0.9, 0.55)];
    NSRect kRight = [m tr_dropMarkFrame];
    BOOL inStrip = [m showDropOfIdentifier: @"new" atWindowPoint: [m convertPoint: NSMakePoint(NSMaxX(f2) - 6, NSMinY(f2) + g2.stripHeight / 2) toView: nil]];
    NSRect kStrip = [m tr_dropMarkFrame];
    BOOL inTable = [m showDropOfIdentifier: @"new" atWindowPoint: at(ft, 0.5, 0.5)];
    NSRect kTable = [m tr_dropMarkFrame];
    BOOL tableEdge = [m showDropOfIdentifier: @"new" atWindowPoint: at(ft, 0.9, 0.5)];
    [m hideDrop];
    printf("     N11 marks: middle %s, right %s, strip %s, table's middle %s\n", [NSStringFromRect(kMid) UTF8String],
           [NSStringFromRect(kRight) UTF8String], [NSStringFromRect(kStrip) UTF8String], [NSStringFromRect(kTable) UTF8String]);
    Expect("N11: in the middle the mark covers the whole group and takes no events", inMid && NSEqualRects(kMid, f2) && under != nil && !markTakes);
    Expect("N11: the outer quarter is still a new group's half", inRight && NSWidth(kRight) < NSWidth(f2) * 0.51 && fabs(NSMaxX(kRight) - NSMaxX(f2)) < 1);
    Expect("N11: the strip is still the insertion bar, to its end", inStrip && NSWidth(kStrip) <= 4 && NSWidth(kStrip) > 0);
    Expect("N11: a group with its strip hidden takes nothing in its middle, only on its edges", !inTable && NSIsEmptyRect(kTable) && tableEdge);

    /* From outside. */
    NSUInteger groups = [[m groups] count];
    md.will = md.did = 0;
    BOOL dropped = [m dropTabWithIdentifier: @"m5" title: @"Five" view: Chat(@"m5") closable: YES atWindowPoint: at(f2, 0.5, 0.55)];
    Pump();
    Expect("N11: a drop from outside in the middle is a tab there, last and selected; one will, one did",
           dropped && [m groupForTabWithIdentifier: @"m5"] == g2 && [[[g2 tabIdentifiers] lastObject] isEqual: @"m5"]
           && [g2.selectedIdentifier isEqual: @"m5"] && [[m groups] count] == groups && md.will == 1 && md.did == 1);

    /* A tab's own drag, by events. */
    void (^drag)(TRTabView *, NSString *, NSPoint) = ^(TRTabView *g, NSString *i, NSPoint to) {
      NSView *st = [g tabStrip];
      NSRect r = [st convertRect: [g rectForTabWithIdentifier: i] fromView: g];
      NSPoint from = [st convertPoint: NSMakePoint(NSMidX(r), NSMidY(r)) toView: nil];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(from.x + 20, from.y - 30)) atStart: NO];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, to) atStart: NO];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, to) atStart: NO];
      [st mouseDown: Mouse(NSEventTypeLeftMouseDown, from)];
      Pump();
    };
    md.will = md.did = 0;
    drag(g1, @"m4", at(f2, 0.5, 0.55));
    Expect("N11: a tab dragged to another group's middle goes there, last and selected; one will, one did",
           [m groupForTabWithIdentifier: @"m4"] == g2 && [[[g2 tabIdentifiers] lastObject] isEqual: @"m4"]
           && [g2.selectedIdentifier isEqual: @"m4"] && md.will == 1 && md.did == 1 && NSIsEmptyRect([m tr_dropMarkFrame]));
    NSArray *order = [[g2 tabIdentifiers] copy];
    md.will = md.did = 0;
    drag(g2, @"m2", at(f2, 0.5, 0.55));
    Expect("N11: let go in its own group's middle, nothing moves: no will, no did",
           [[g2 tabIdentifiers] isEqual: order] && [[m groups] count] == groups && md.will == 0 && md.did == 0
           && NSIsEmptyRect([m tr_dropMarkFrame]));
    [m removeFromSuperview];
  }

  /* N6: the pack's --tr-tab-* tokens: height and the selected fill. */
  {
    NSError *err = nil;
    TRRolePack *pk = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"tabtok" error: &err];
    [pk setValue: @"40px" forThemeToken: @"--tr-tab-height"];
    [pk setValue: @"#ff0000" forThemeToken: @"--tr-tab-selected-fill"];
    [pk setValue: @"0" forThemeToken: @"--tr-tab-radius"];
    NSString *theme = [TRRolePack activeThemeName];
    [TRRolePack registerPack: pk forTheme: theme];
    TRTabView *t = [[TRTabView alloc] initWithFrame: NSMakeRect(0, 0, 400, 200)];
    [gW setContentView: t];
    [t addTabWithIdentifier: @"x1" title: @"One" view: Chat(@"x1") closable: NO];
    [t addTabWithIdentifier: @"x2" title: @"Two" view: Chat(@"x2") closable: NO];
    Pump();
    NSView *strip = [t tabStrip];
    NSRect r = [t rectForTabWithIdentifier: t.selectedIdentifier];
    NSBitmapImageRep *rep = [strip bitmapImageRepForCachingDisplayInRect: [strip bounds]];
    [strip cacheDisplayInRect: [strip bounds] toBitmapImageRep: rep];
    CGFloat k = [rep pixelsWide] / MAX(1.0, NSWidth([strip bounds]));
    NSColor *c = [[rep colorAtX: (NSInteger)((NSMinX(r) + 4) * k) y: (NSInteger)(NSMidY(r) * k)]
                   colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
    printf("     N6 strip %.0f (pack 40); selected fill at its left edge %.2f %.2f %.2f; err %s\n", t.stripHeight,
           [c redComponent], [c greenComponent], [c blueComponent], err ? [[err localizedDescription] UTF8String] : "none");
    Expect("N6: --tr-tab-height sets the strip", fabs(t.stripHeight - 40) < 0.5);
    Expect("N6: --tr-tab-selected-fill fills the selected tab", c && [c redComponent] > 0.8 && [c greenComponent] < 0.25 && [c blueComponent] < 0.25);
    [TRRolePack registerPack: nil forTheme: theme];
  }
  /* N16 (0.14.12): an area placed at an odd number of window pixels both
     ways, as beside a sidebar or in a window of odd height. Its group
     edges must lie on whole window pixels at every scale: the grid's
     offset was taken in device pixels as if points (half a pixel off at
     1.5x whenever the offset was odd). */
  {
    CGFloat k = MAX(1, [gW userSpaceScaleFactor]), px = 1 / k;
    NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 900, 500)];
    [gW setContentView: host];
    NSRect fr = NSMakeRect(3 * px, 5 * px, 700, 400 + 2 * px);
    TRTabArea *z = [[TRTabArea alloc] initWithFrame: fr];
    [host addSubview: z];
    NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
    NSTextView *tv = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 300, 300)];
    [tv setVerticallyResizable: YES]; [tv setMaxSize: NSMakeSize(1e6, 1e6)];
    [tv setString: [@"" stringByPaddingToLength: 6000 withString: @"line\n" startingAtIndex: 0]];
    [sv setDocumentView: tv]; [tv sizeToFit];
    [z addTabWithIdentifier: @"a" title: @"A" view: sv closable: YES];
    [z addTabWithIdentifier: @"b" title: @"B" view: Chat(@"b") closable: YES besideTab: @"a" edge: NSMaxXEdge];
    [z addTabWithIdentifier: @"c" title: @"C" view: Chat(@"c") closable: YES besideTab: @"b" edge: NSMaxYEdge];
    [z addTabWithIdentifier: @"d" title: @"D" view: Chat(@"d") closable: YES besideTab: @"a" edge: NSMaxYEdge];
    [z setFrame: NSInsetRect(fr, 0, px)]; [z setFrame: fr];
    Pump();
    BOOL (^onPixels)(const char *) = ^BOOL(const char *when) {
      BOOL ok = YES;
      for (NSString *i in @[@"a", @"b", @"c", @"d"])
        {
          TRTabView *g = [z groupForTabWithIdentifier: i];
          /* Device pixels on GNUstep; points (k = 1) elsewhere. */
          NSRect r = [g convertRect: [g bounds] toView: nil];
          CGFloat e[4] = { NSMinX(r), NSMaxX(r), NSMinY(r), NSMaxY(r) };
          for (int j = 0; j < 4; j++)
            if (fabs(e[j] - round(e[j])) > 0.01)
              {
                ok = NO;
                printf("     N16 %s: group %s edge %d at window pixel %.3f (%.2fx)\n", when, [i UTF8String], j, e[j], k);
              }
        }
      return ok;
    };
    Expect("N16: every group edge on a whole window pixel", onPixels("laid out"));
    NSClipView *cv = [sv contentView];
    [cv scrollToPoint: NSMakePoint(0, 40)]; [sv reflectScrolledClipView: cv];
    CGFloat y0 = NSMinY([cv bounds]);
    for (int n = 0; n < 4; n++) { [z setFrame: NSInsetRect(fr, 0, px)]; [z setFrame: fr]; }
    Pump();
    printf("     N16 scroll %.3f then %.3f\n", y0, NSMinY([cv bounds]));
    Expect("N16: after four layouts, still on whole pixels", onPixels("relaid"));
    /* (At 1.25x and 1.75x this scroll still creeps, with or without the
       grid's offset: a separate fault, known since 0.14.11.) */
    Expect("N16: and the scroll where it was", fabs(NSMinY([cv bounds]) - y0) < 0.001);
  }
  [gW setContentView: gA];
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
      gTracer = [Tracer new];
      [[gSV[@"c2"] contentView] setPostsBoundsChangedNotifications: YES];
      [gSV[@"c2"] setPostsFrameChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter] addObserver: gTracer selector: @selector(changed:)
                                                   name: NSViewBoundsDidChangeNotification object: [gSV[@"c2"] contentView]];
      [[NSNotificationCenter defaultCenter] addObserver: gTracer selector: @selector(changed:)
                                                   name: NSViewFrameDidChangeNotification object: gSV[@"c2"]];
      gBase = [NSMutableDictionary dictionary];
      for (NSString *i in ids) gBase[i] = Snap(i);
      for (NSString *i in ids)
        {
          BOOL match = NSEqualRanges([gTV[i] selectedRange], [gSel[i] rangeValue]) && fabs(ScrollY(i) - [gScroll[i] doubleValue]) < 1;
          printf("     before S1 %s: %s%s\n", [i UTF8String], [gBase[i] UTF8String],
                 match ? "" : " (BASELINE MISMATCH: differs from what setup set)");
        }
      Expect("setup: one group with all four", [[gA groups] count] == 1 && [[gA tabIdentifiers] isEqualToArray: ids]);

      /* S1 */
      [g0 selectTabWithIdentifier: @"c2"];
      [gW makeFirstResponder: gTV[@"c2"]];
      gDel.changes = 0;
      gPhase = "S1 move (removal, attachment, layout)";
      printf("     S1 before: source group content bounds %s\n", [NSStringFromRect([[g0 contentView] bounds]) UTF8String]);
      Mark("S1 move begins");
      BOOL s1 = [gA moveTabWithIdentifier: @"c2" toNewGroupBeside: @"c1" edge: NSMaxXEdge];
      Mark("S1 move returned");
      gPhase = "S1 pump (run loop, display)";
      Pump();
      Mark("S1 pump done");
      for (TRTabView *g in [gA groups])
        printf("     S1 group %s: frame %s, content bounds %s\n", [[[g tabIdentifiers] componentsJoinedByString: @","] UTF8String],
               [NSStringFromRect([g frame]) UTF8String], [NSStringFromRect([[g contentView] bounds]) UTF8String]);
      gPhase = "after S1";
      Show("S1 c2 beside c1, right");
      NSArray *gs = [gA groups];
      Expect("S1: two groups side by side; c2 selected in the right one; its text view keeps the keyboard; told once",
             s1 && [gs count] == 2
             && [[gs[1] tabIdentifiers] isEqualToArray: @[ @"c2" ]] && NSMinX([gs[1] frame]) > NSMaxX([gs[0] frame]) - 1
             && fabs(NSMinY([gs[0] frame]) - NSMinY([gs[1] frame])) < 1 && [gW firstResponder] == gTV[@"c2"] && gDel.changes == 1);
      Invariants("S1");

      /* P1: a press on an inactive tab in the other group (the keyboard in
         c2's text, right group) selects it there, shows its view, and gives
         its text view the keyboard; the right group keeps c2. Then put back
         as it was, so the later steps start as before. */
      {
        TRTabView *pl = [gA groups][0], *pr = [gA groups][1];
        NSString *wasSel = pl.selectedIdentifier, *target = nil;
        for (NSString *i in [pl shownTabIdentifiers])
          if (![i isEqual: wasSel]) { target = i; break; }
        if (target == nil)
          {
            printf("UNSUPPORTED P1: no shown inactive tab in the left group (shown %s)\n",
                   [[[pl shownTabIdentifiers] componentsJoinedByString: @","] UTF8String]);
            gFail++;
          }
        else
          {
            [gW makeFirstResponder: gTV[@"c2"]];
            Pump();
            NSRect tr = [pl convertRect: [pl rectForTabWithIdentifier: target] toView: gA];
            NSPoint pp = NSMakePoint(NSMinX(tr) + 12, NSMidY(tr));
            Expect("P1 pre: the press point hits the left group's strip; the keyboard is in c2's text",
                   Hit(W(pp)) == [pl tabStrip] && [gW firstResponder] == gTV[@"c2"]);
            Drag(pp, @[], NO);   /* a press and release in place: a click */
            Show("P1 press on an inactive tab");
            char what[200];
            snprintf(what, sizeof what, "P1: the press selects %s in the left group and shows only its view", [target UTF8String]);
            Expect(what, [pl.selectedIdentifier isEqual: target]
                         && [[pl viewForTabWithIdentifier: target] window] == gW && ![[pl viewForTabWithIdentifier: target] isHiddenOrHasHiddenAncestor]
                         && [[pl viewForTabWithIdentifier: wasSel] isHiddenOrHasHiddenAncestor]);
            snprintf(what, sizeof what, "P1: %s's text view has the keyboard; the right group keeps c2; no move notice", [target UTF8String]);
            Expect(what, [gW firstResponder] == gTV[target] && [pr.selectedIdentifier isEqual: @"c2"] && gDel.changes == 1);
            Invariants("P1");
            [pl selectTabWithIdentifier: wasSel];
            [gW makeFirstResponder: gTV[@"c2"]];
            Pump();
          }
      }

      /* X0 control: c4 (scrolled to 1000) into the existing right group and
         back, by the API; its scroll is compared, then the shape put back. */
      {
        NSString *sh0 = Shape();
        CGFloat y0 = ScrollY(@"c4");
        Mark("X0 move c4 to the existing right group");
        [gA moveTabWithIdentifier: @"c4" toGroupOfTab: @"c2" atIndex: NSUIntegerMax];
        Pump();
        CGFloat y1 = ScrollY(@"c4");
        Mark("X0 move c4 back");
        [gA moveTabWithIdentifier: @"c4" toGroupOfTab: @"c1" atIndex: NSUIntegerMax];
        Pump();
        CGFloat y2 = ScrollY(@"c4");
        printf("     X0 c4 scroll: before %.1f, in the right group %.1f, back %.1f; shape %s -> %s\n", y0, y1, y2,
               [sh0 UTF8String], [Shape() UTF8String]);
        Expect("X0 control: moving into an existing group and back keeps c4's scroll", fabs(y1 - y0) < 1 && fabs(y2 - y0) < 1);
        [g0 selectTabWithIdentifier: @"c3"];   /* the selection S1 left in the left group */
        [gW makeFirstResponder: gTV[@"c2"]];
        Pump();
        Expect("X0: the shape and keyboard are as after S1", [Shape() isEqualToString: sh0] && [gW firstResponder] == gTV[@"c2"]);
      }

      /* U1-U4 (since 0.14.2): will-change for Undo, a refused move, the
         mark is exactly the new group's frame, the smallest group size.
         Two groups here: (c1,c3,c4 | c2). Put back afterwards. */
      {
        NSString *sh0 = Shape();
        NSDictionary *st0 = [gA layoutState];
        int ch0 = gDel.changes;
        /* U1 */
        gDel.willChanges = 0; gDel.before = nil;
        BOOL u1 = [gA moveTabWithIdentifier: @"c4" toGroupOfTab: @"c2" atIndex: 1];
        Pump();
        Expect("U1: a move says will-change once, before it, with the layout as it was",
               u1 && gDel.willChanges == 1 && [gDel.before isEqual: st0] && gDel.changes == ch0 + 1);
        NSString *sh1 = Shape();
        BOOL r1 = [gA restoreLayoutState: gDel.before];
        printf("     U1 before %s; moved %s; restored(%d) %s\n", [sh0 UTF8String], [sh1 UTF8String], r1, [Shape() UTF8String]);
        Expect("U1: restoring the will-change state undoes it", r1 && [Shape() isEqualToString: sh0]);
        Pump();
        /* U2 */
        gDel.refuseInto = @"c2";
        int w0 = gDel.willChanges, c0 = gDel.changes;
        BOOL u2 = [gA moveTabWithIdentifier: @"c3" toGroupOfTab: @"c2" atIndex: 0];
        TRTabView *lg = [gA groupForTabWithIdentifier: @"c1"], *rg = [gA groupForTabWithIdentifier: @"c2"];
        NSRect rs = NSMakeRect(NSMinX([rg frame]), NSMinY([rg frame]), NSWidth([rg frame]), rg.stripHeight);
        [gA tr_tabView: lg dragTab: @"c3" overWindowPoint: W(NSMakePoint(NSMidX(rs), NSMidY(rs)))];
        NSRect m2 = [gA tr_dropMarkFrame];
        BOOL d2 = [gA tr_tabView: lg dropTab: @"c3" atWindowPoint: W(NSMakePoint(NSMidX(rs), NSMidY(rs)))];
        [gA tr_tabView: lg dragTab: nil overWindowPoint: NSZeroPoint];
        printf("     U2 move %d mark %s drop %d shape %s will %d/%d changes %d/%d\n", u2, [NSStringFromRect(m2) UTF8String], d2,
               [Shape() UTF8String], gDel.willChanges, w0, gDel.changes, c0);
        Expect("U2: a refused move returns NO, a drag over that strip shows no mark, the drop does nothing, no notices",
               !u2 && NSIsEmptyRect(m2) && !d2 && [Shape() isEqualToString: sh0] && gDel.willChanges == w0 && gDel.changes == c0);
        gDel.refuseInto = nil;
        /* U3: over the right group's bottom quarter, then dropped there. */
        rg = [gA groupForTabWithIdentifier: @"c2"];
        NSRect rf = [rg frame];
        NSPoint bp = NSMakePoint(NSMidX(rf), NSMaxY(rf) - 10);
        [gA tr_tabView: lg dragTab: @"c3" overWindowPoint: W(bp)];
        NSRect m3 = [gA tr_dropMarkFrame];
        NSView *top = [[gA subviews] lastObject];
        BOOL d3 = [gA tr_tabView: lg dropTab: @"c3" atWindowPoint: W(bp)];
        [gA tr_tabView: lg dragTab: nil overWindowPoint: NSZeroPoint];
        Pump();
        NSRect g3 = [[gA groupForTabWithIdentifier: @"c3"] frame];
        printf("     U3 mark %s, new group %s\n", [NSStringFromRect(m3) UTF8String], [NSStringFromRect(g3) UTF8String]);
        Expect("U3: the mark is above the groups, and exactly the new group's frame after the drop",
               d3 && !NSIsEmptyRect(m3) && NSEqualRects(m3, g3) && top != nil && ![top isKindOfClass: [TRTabView class]]);
        Expect("U3: the mark goes when the drag ends", NSIsEmptyRect([gA tr_dropMarkFrame]));
        /* U3b: over a strip, the mark is a narrow insertion bar in it. */
        lg = [gA groupForTabWithIdentifier: @"c1"];
        TRTabView *g3v = [gA groupForTabWithIdentifier: @"c3"];
        NSRect ls = NSMakeRect(NSMinX([lg frame]), NSMinY([lg frame]), NSWidth([lg frame]), lg.stripHeight);
        [gA tr_tabView: g3v dragTab: @"c3" overWindowPoint: W(NSMakePoint(NSMaxX(ls) - 20, NSMidY(ls)))];
        NSRect m3b = [gA tr_dropMarkFrame];
        [gA tr_tabView: g3v dragTab: nil overWindowPoint: NSZeroPoint];
        Expect("U3: over a strip, the mark is an insertion bar inside it", NSWidth(m3b) > 0 && NSWidth(m3b) <= 4 && NSContainsRect(ls, m3b));
        /* U3c: a tab alone in its group takes the group with it, and the
           others grow; the mark knows that, on every edge of every group. */
        NSDictionary *st3 = [gA layoutState];
        int tried = 0, wrong = 0;
        for (NSString *over in @[@"c1", @"c2"])
          for (int side = 0; side < 4; side++)
            {
              [gA restoreLayoutState: st3];
              Pump();
              TRTabView *src = [gA groupForTabWithIdentifier: @"c3"];
              NSRect o = [[gA groupForTabWithIdentifier: over] frame];
              CGFloat sh = [gA groupForTabWithIdentifier: over].stripHeight;
              NSPoint at = side == 0 ? NSMakePoint(NSMinX(o) + 6, NSMidY(o)) : side == 1 ? NSMakePoint(NSMaxX(o) - 6, NSMidY(o))
                : side == 2 ? NSMakePoint(NSMidX(o), NSMinY(o) + sh + 4) : NSMakePoint(NSMidX(o), NSMaxY(o) - 4);
              if ([[src tabIdentifiers] count] != 1) { wrong++; continue; }
              [gA tr_tabView: src dragTab: @"c3" overWindowPoint: W(at)];
              NSRect mark = [gA tr_dropMarkFrame];
              BOOL ok = [gA tr_tabView: src dropTab: @"c3" atWindowPoint: W(at)];
              [gA tr_tabView: src dragTab: nil overWindowPoint: NSZeroPoint];
              Pump();
              NSRect is = [[gA groupForTabWithIdentifier: @"c3"] frame];
              tried++;
              if (!ok || !NSEqualRects(mark, is))
                {
                  wrong++;
                  printf("     U3c %s side %d: mark %s, new group %s\n", [over UTF8String], side, [NSStringFromRect(mark) UTF8String], [NSStringFromRect(is) UTF8String]);
                }
            }
        Expect("U3c: a group's only tab: the mark is exactly where it'll be, once its old group is gone", tried == 8 && wrong == 0);
        [gA restoreLayoutState: st0];
        Pump();
        /* U4: drag the divider far left with a 200-pt minimum. */
        gA.minimumGroupSize = NSMakeSize(200, 80);
        NSRect lf = [[gA groupForTabWithIdentifier: @"c1"] frame];
        NSPoint dv = NSMakePoint(NSMaxX(lf) + 0.5, NSMidY(lf));
        gDel.willChanges = 0;
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, W(NSMakePoint(20, NSMidY(lf)))) atStart: NO];
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, W(NSMakePoint(20, NSMidY(lf)))) atStart: NO];
        [gA mouseDown: Mouse(NSEventTypeLeftMouseDown, W(dv))];
        Pump();
        CGFloat lw = NSWidth([[gA groupForTabWithIdentifier: @"c1"] frame]);
        printf("     U4 left group width after the drag %.1f (minimum 200)\n", lw);
        Expect("U4: a dragged divider stops at minimumGroupSize; will-change once", lw >= 199 && lw < NSWidth(lf) && gDel.willChanges == 1);
        gA.minimumGroupSize = NSMakeSize(120, 80);
        [gA restoreLayoutState: st0];
        Pump();
        [gW makeFirstResponder: gTV[@"c2"]];   /* as after S1 and X0 */
        Pump();
        Expect("U: put back as before", [Shape() isEqualToString: sh0] && [gW firstResponder] == gTV[@"c2"]);
        gDel.changes = ch0;
        Invariants("U");
      }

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

      /* H1-H3: drags along the strips' row only (no vertical excursion):
         another group's strip sits at the same height. */
      {
        TRTabView *lg = [gA groups][0], *rg = [gA groups][1];
        NSString *lt = [[lg tabIdentifiers] lastObject], *rt = [[rg tabIdentifiers] firstObject];
        NSRect a = [lg convertRect: [lg rectForTabWithIdentifier: lt] toView: gA];
        NSRect rs = NSMakeRect(NSMinX([rg frame]), NSMinY([rg frame]), NSWidth([rg frame]), rg.stripHeight);
        NSPoint h0 = NSMakePoint(NSMinX(a) + 12, NSMidY(a));
        NSPoint hBack = h0;
        gDel.changes = 0;
        NSString *shape0 = Shape();
        /* H3 first: into the right strip and back to where it began. */
        Drag(h0, @[ [NSValue valueWithPoint: NSMakePoint(h0.x + 6, h0.y)], [NSValue valueWithPoint: NSMakePoint(NSMidX(rs), h0.y)],
                    [NSValue valueWithPoint: NSMakePoint(hBack.x + 1, hBack.y)] ], NO);
        Show("H3 out along the row and back");
        Expect("H3: dragged along the row into another strip and back: nothing moves, nobody told",
               [Shape() isEqualToString: shape0] && gDel.changes == 0);
        Invariants("H3");
        /* H1: left -> right along the row. */
        gDel.changes = 0;
        Drag(h0, @[ [NSValue valueWithPoint: NSMakePoint(h0.x + 6, h0.y)], [NSValue valueWithPoint: NSMakePoint(NSMidX(rs), h0.y)] ], NO);
        Show("H1 left to right along the row");
        Expect("H1: a tab dragged along the row onto the right strip joins that group; told once",
               [[rg tabIdentifiers] containsObject: lt] && ![[lg tabIdentifiers] containsObject: lt] && gDel.changes == 1);
        Invariants("H1");
        /* H2: right -> left along the row (rt from the right strip onto the left strip). */
        lg = [gA groupForTabWithIdentifier: [[gA groups][0] tabIdentifiers][0]];
        rg = [gA groupForTabWithIdentifier: rt];
        NSRect b2 = [rg convertRect: [rg rectForTabWithIdentifier: rt] toView: gA];
        NSRect ls = NSMakeRect(NSMinX([lg frame]), NSMinY([lg frame]), NSWidth([lg frame]), lg.stripHeight);
        NSPoint k0 = NSMakePoint(NSMinX(b2) + 12, NSMidY(b2));
        gDel.changes = 0;
        Drag(k0, @[ [NSValue valueWithPoint: NSMakePoint(k0.x - 6, k0.y)], [NSValue valueWithPoint: NSMakePoint(NSMaxX(ls) - 30, k0.y)] ], NO);
        Show("H2 right to left along the row");
        Expect("H2: a tab dragged along the row onto the left strip joins that group; told once",
               [[[gA groupForTabWithIdentifier: rt] tabIdentifiers] containsObject: [[gA groups][0] tabIdentifiers][0]]
               && gDel.changes == 1);
        Invariants("H2");
        /* Back to the shape D1 expects: everything as before H1. */
        [gA moveTabWithIdentifier: rt toGroupOfTab: lt atIndex: 0];             /* back into the right group, first */
        [gA moveTabWithIdentifier: lt toGroupOfTab: @"c1" atIndex: NSUIntegerMax]; /* back to the left group's end */
        Pump();
        Show("after H, restored");
        Expect("H: the test's own moves put the shape back as before H", [Shape() isEqualToString: shape0]);
      }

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

      /* D2: a cancelled drag of a shown tab. In the 224-wide middle group
         (c2,c4 with "+") two 96-pt tabs don't fit, so c2 is in its
         overflow menu (tabs8); the drag starts on c1, the shown tab of the
         right group, while the keyboard is in c4's text. */
      before = Shape();
      gDel.changes = 0;
      TRTabView *gm = [gA groupForTabWithIdentifier: @"c2"];
      printf("     D2 middle group %s: shown %s; overflow %s\n", [NSStringFromRect([gm frame]) UTF8String],
             [[[gm shownTabIdentifiers] componentsJoinedByString: @","] UTF8String],
             [[[gm overflowTabIdentifiers] componentsJoinedByString: @","] UTF8String]);
      Expect("D2 pre: in the 224-wide middle group c4 (selected) is shown and c2 is in the overflow menu",
             [[gm shownTabIdentifiers] isEqualToArray: @[ @"c4" ]] && [[gm overflowTabIdentifiers] containsObject: @"c2"]);
      [gW makeFirstResponder: gTV[@"c4"]];   /* the keyboard starts in another group */
      Pump();
      TRTabView *gx = [gA groupForTabWithIdentifier: @"c1"];
      NSRect t2 = [gx convertRect: [gx rectForTabWithIdentifier: @"c1"] toView: gA];
      NSPoint r0 = NSMakePoint(NSMinX(t2) + 12, NSMidY(t2));
      {
        NSRect sf = [gx convertRect: [[gx tabStrip] frame] fromView: gx];
        NSView *hit = Hit([gA convertPoint: r0 toView: nil]);
        NSRect ov = [gx overflowButtonRect];
        printf("     D2 before: c1's group %s; strip %s; shown %s; overflow %s; overflow rect %s; c1 tab rect in group %s, in area %s; press %s; hit %s%s; keyboard %s\n",
               [NSStringFromRect([gx frame]) UTF8String], [NSStringFromRect(sf) UTF8String],
               [[[gx shownTabIdentifiers] componentsJoinedByString: @","] UTF8String],
               [[[gx overflowTabIdentifiers] componentsJoinedByString: @","] UTF8String], [NSStringFromRect(ov) UTF8String],
               [NSStringFromRect([gx rectForTabWithIdentifier: @"c1"]) UTF8String], [NSStringFromRect(t2) UTF8String],
               [NSStringFromPoint(r0) UTF8String], hit ? [NSStringFromClass([hit class]) UTF8String] : "nil",
               hit == [gx tabStrip] ? " (c1's group's strip)" : "", [gW firstResponder] == gTV[@"c4"] ? "text c4" : "elsewhere");
        fflush(stdout);
        Expect("D2 pre: c1's tab is shown with a non-empty rect, the press point hits its group's strip outside the overflow button, and the keyboard is in c4's text",
               [[gx shownTabIdentifiers] containsObject: @"c1"] && !NSIsEmptyRect(t2) && NSPointInRect(r0, t2)
               && hit == [gx tabStrip] && !NSPointInRect([gA convertPoint: r0 toView: gx], ov) && [gW firstResponder] == gTV[@"c4"]);
      }
      gRecordEvents = YES;
      Drag(r0, @[ [NSValue valueWithPoint: NSMakePoint(r0.x, r0.y + 60)], [NSValue valueWithPoint: NSMakePoint(20, 250)] ], YES);
      gRecordEvents = NO;
      Show("D2 cancelled");
      NSString *(^bare)(NSString *) = ^NSString *(NSString *s) { return [s stringByReplacingOccurrencesOfString: @"*" withString: @""]; };
      Expect("D2: Escape: the groups and their order are as before", [bare(Shape()) isEqualToString: bare(before)]);
      Expect("D2: Escape: no move notice", gDel.changes == 0);
      Expect("D2: the press selected c1 in its group (as a click does)", [[gA groupForTabWithIdentifier: @"c1"].selectedIdentifier isEqual: @"c1"]);
      Expect("D2: after Escape the keyboard is in c1's text view (it followed the press, as in tab-reorder D2)", [gW firstResponder] == gTV[@"c1"]);
      Invariants("D2");

      /* L1 */
      NSDictionary *saved = [gA layoutState];
      NSString *savedShape = Shape();
      /* The runtime's validator beside a known-good string dictionary:
         required for the state only where the control passes (this
         toolchain's Base says NO for any dictionary: plprobe2, 9db9424b). */
      BOOL ctl = [NSPropertyListSerialization propertyList: @{ @"a": @"b" } isValidForFormat: NSPropertyListXMLFormat_v1_0];
      BOOL val = [NSPropertyListSerialization propertyList: saved isValidForFormat: NSPropertyListXMLFormat_v1_0];
      printf("     L1 isValidForFormat(XML): control {a = b} %d; saved state %d\n", ctl, val);
      if (ctl)
        Expect("L1: the runtime's validator accepts the saved state (its control passes)", val);
      else
        printf("     L1 RUNTIME LIMIT: this runtime's isValidForFormat: rejects a known-good string dictionary;"
               " the state's validity isn't taken from it here\n");
      NSMutableArray *savedIds = [NSMutableArray array];
      NSSet *top = [NSSet setWithArray: [saved allKeys]];
      BOOL schema = [top isSubsetOfSet: [NSSet setWithObjects: @"version", @"root", @"focused", nil]]
                    && [saved[@"version"] isKindOfClass: [NSNumber class]] && [saved[@"version"] isEqual: @1]
                    && NodeOK(saved[@"root"], savedIds, 0)
                    && [[NSSet setWithArray: savedIds] isEqualToSet: [NSSet setWithArray: [gA tabIdentifiers]]]
                    && (saved[@"focused"] == nil || ([saved[@"focused"] isKindOfClass: [NSString class]] && [savedIds containsObject: saved[@"focused"]]));
      printf("     L1 saved: %s\n", [[[saved description] stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String]);
      Expect("L1: the exact schema (version 1, a valid tree, every tab once, focused one of them)", schema);
      NSError *werr = nil, *rerr = nil;
      NSData *xml = [NSPropertyListSerialization dataWithPropertyList: saved format: NSPropertyListXMLFormat_v1_0
                                                              options: 0 error: &werr];
      NSPropertyListFormat fmt = 0;
      id back = xml ? [NSPropertyListSerialization propertyListWithData: xml options: NSPropertyListImmutable
                                                                 format: &fmt error: &rerr] : nil;
      printf("     L1 XML: %lu bytes; write error %s; read error %s; read format %s\n", (unsigned long)[xml length],
             werr ? [[werr description] UTF8String] : "none", rerr ? [[rerr description] UTF8String] : "none",
             !back ? "-" : fmt == NSPropertyListXMLFormat_v1_0 ? "xml" : "other");
      Expect("L1: it writes as XML and reads back without error, as XML, equal",
             xml != nil && werr == nil && back != nil && rerr == nil && fmt == NSPropertyListXMLFormat_v1_0 && [back isEqual: saved]);
      [gA moveTabWithIdentifier: @"c1" toGroupOfTab: @"c3" atIndex: 0];
      [gA moveTabWithIdentifier: @"c4" toGroupOfTab: @"c3" atIndex: 0];
      Show("L1 changed");
      Mark("L1 restore begins");
      BOOL r1 = [back isKindOfClass: [NSDictionary class]] && [gA restoreLayoutState: back];   /* the decoded state */
      Mark("L1 restore returned");
      Pump();
      Show("L1 restored");
      NSDictionary *again = [gA layoutState];
      Expect("L1: restore brings back groups, order and selection; the state reads back the same",
             r1 && [Shape() isEqualToString: savedShape] && [again[@"root"] isEqual: saved[@"root"]]);
      Invariants("L1");
      /* A malformed member (NSNull among a group's tabs): NO, nothing changes. */
      NSString *sh = Shape();
      int ch = gDel.changes;
      Mark("L1 malformed input begins");
      BOOL nul = [gA restoreLayoutState: @{ @"version": @1, @"root": @{ @"tabs": @[ @"c1", [NSNull null] ] } }];
      Mark("L1 malformed input returned");
      Pump();
      Expect("L1: a state with NSNull among the tabs returns NO and changes nothing",
             !nul && [Shape() isEqualToString: sh] && gDel.changes == ch);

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

      Extras();
      [gW close];
      printf("%s\n", gFail ? "TABAREA FAIL" : "TABAREA OK");
    }
  return gFail ? 1 : 0;
}
