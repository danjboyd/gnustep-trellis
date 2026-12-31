/* A one-row window header stays usable by keyboard and assistive apps as
   it narrows (headless). AIManager Next's header (a long title menu, a
   start view-switcher, a search field, a "New card" primary, an end more
   menu), header-search="auto", at 760, 720, 480, 420 and 360 pt. Run at
   scale 1, 1.5 and 2: TRSCALE in the environment pins GSScaleFactor in
   the argument domain before NSApplication starts (the command-line
   flag didn't apply); the scale in effect is printed.
   Three fixtures:
   - HC: a theme that hosts the header (the window answers
     -setGSThemeTitlebarHeaderView:), the search in slot="center";
   - HS: the same, the search with no slot;
   - PL: a plain window (no hosting: the header falls back to the
     toolbar); the window is resized to each width.
   At each width:
   A1 fallback text: every control shown in the header has text an
      assistive app could use as its name (its a11y label, else its
      title, else the search placeholder, else its tooltip): New card
      keeps "New card" when icon-only, the search button is named
      Search, the more button has a name, and the title menu is named
      with its full text even when truncated; the switcher's segments
      each have a label (the switcher itself isn't required to have a
      name). What NSAccessibility itself answers (-accessibilityLabel)
      is printed, not checked. Each control's full and visible size, its
      container, and whether the more menu holds it are printed; small
      or clipped ones (under 16 pt, or under 70% visible) are flagged,
      not failed;
   A2 Tab. A2r (printed only): the raw nextKeyView chain from the body
      field, and each shown control's focus eligibility. A2k: real
      Tab, -selectNextKeyView: from the body field until the keyboard
      comes back to it (at most 24 steps), printed as the traversal;
      A2k: a Tab keyDown sent to the window at each step (at most 24): every shown, focusable header
      control has the keyboard exactly once, in document order (title,
      switcher, search or its button, New card, more), and nothing
      hidden or in the menu does, and the keyboard comes back to the body;
   A3 Ctrl+K. A3f: -showSearch: (as an app's menu item calls it) gives
      the search field the keyboard, in the bar or in the panel the
      folded search opens; A3t: text typed then (insertText:) goes to
      the field's own editor, with a visible area inside the field (text
      acceptance, not visible ink); A3k(m): a keyDown with the app's Find
      item's own mask (key equivalent "k", default mask) reaches it and
      the field then has the keyboard; A3k(c), printed only: whether an
      explicit Control+K reaches it (how Ctrl maps here). Each from the
      same reset state; no fallback. Between
      checks the field is emptied and any panel closed through the
      search button's action, not by keys;
   A4 the items moved into the more menu each have a title.
   A2 runs twice at each width: before and after the search panel has
   opened and closed. Fixtures HCf, HSf and PLf repeat a fresh window at
   480, 420 and 360 pt, laid out at that width first (no resize history).
   Prints HEADERA11Y OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface Owner : NSObject
@property (nonatomic, weak) TRWindowHeader *header;
@property (nonatomic) int finds;
@end
@implementation Owner
- (void)find:(id)s { (void)s; self.finds++; [self.header showSearch: nil]; }
- (void)switchView:(id)s { (void)s; }
- (void)rename:(id)s { (void)s; }
- (void)openSettings:(id)s { (void)s; }
- (void)newCard:(id)s { (void)s; }
@end

static void Pump(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES]))
    [NSApp sendEvent: e];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

static NSView *FindIn(NSView *root, NSString *ident)
{
  if ([[root identifier] isEqual: ident]) return root;
  for (NSView *s in [root subviews])
    {
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}
/* Shown: in a visible window, no hidden ancestor, and not clipped away
   (some of it inside every ancestor up to the window's content or the
   header bar or panel holding it). */
static BOOL Shown(NSView *v)
{
  if (v == nil || [v window] == nil || ![[v window] isVisible]) return NO;
  if ([v isHiddenOrHasHiddenAncestor]) return NO;
  NSRect vis = [v visibleRect];
  return NSWidth(vis) >= 1 && NSHeight(vis) >= 1;
}
static NSString *Name(NSView *v)
{
  NSString *s = [v tr_accessibilityLabel];
  if ([s length]) return s;
  if ([v isKindOfClass: [NSPopUpButton class]])
    {
      NSPopUpButton *p = (NSPopUpButton *)v;
      if ([p pullsDown] && [p numberOfItems] > 0 && [[[p itemAtIndex: 0] title] length]) return [[p itemAtIndex: 0] title];
    }
  if ([v isKindOfClass: [NSButton class]] && [[(NSButton *)v title] length]) return [(NSButton *)v title];
  if ([v isKindOfClass: [NSSearchField class]] && [[[(NSSearchField *)v cell] placeholderString] length])
    return [[(NSSearchField *)v cell] placeholderString];
  if ([[v toolTip] length]) return [v toolTip];
  return nil;
}
/* The control a key-loop view stands for: itself, or the header control
   it lies inside (a wrap). */
static NSView *Owning(NSView *v, NSArray *controls)
{
  for (NSView *a = v; a != nil; a = [a superview])
    if ([controls containsObject: a]) return a;
  return nil;
}
static id Responder(NSWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return fr;
}
static BOOL FirstResponderIs(NSView *field)
{
  NSWindow *w = [field window];
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return fr == field && ([w isKeyWindow] || [w isVisible]);
}


enum { kTabBound = 24 };
/* A2r and A2k (see the top), labelled with when they ran. */
/* PL only (diagnostic, nothing checked): where the toolbar puts the
   header's controls. The toolbar's items in order, which of them the
   toolbar itself reports visible (its own overflow is the rest), and for
   each control its frame in window coordinates, its visibleRect, and its
   ancestors up to the window's frame view with their frames, visibleRects
   and hidden flags. Unknown where an API doesn't answer. */
static void ToolbarDiag(const char *k, CGFloat W, const char *phase, NSWindow *w, NSArray *controls)
{
  NSToolbar *tb = [w toolbar];
  NSRect wf = [w frame], cf = [[w contentView] frame];
  NSView *fv = [[w contentView] superview];
  printf("     %s %.0f PL %s: window frame %.1fx%.1f, content view %.1fx%.1f at y %.1f, frame view %.1fx%.1f; toolbar %s, visible %s\n",
         k, W, phase, NSWidth(wf), NSHeight(wf), NSWidth(cf), NSHeight(cf), NSMinY(cf), NSWidth([fv bounds]), NSHeight([fv bounds]),
         tb ? "yes" : "no", tb ? ([tb isVisible] ? "1" : "0") : "-");
  if (tb == nil) return;
  NSArray *vis = [tb respondsToSelector: @selector(visibleItems)] ? [tb visibleItems] : nil;
  printf("     %s %.0f PL %s items:", k, W, phase);
  for (NSToolbarItem *it in [tb items])
    printf(" [%s view %s, toolbar-visible %s]", [[it itemIdentifier] UTF8String], [it view] ? [NSStringFromClass([[it view] class]) UTF8String] : "-",
           vis ? ([vis containsObject: it] ? "yes" : "no") : "unknown");
  printf("\n");
  for (NSView *c in controls)
    {
      NSRect inW = [c convertRect: [c bounds] toView: nil], v = [c visibleRect];
      printf("       %s: in window {%.1f, %.1f, %.1f, %.1f}, visible %.1fx%.1f, window %s; ancestors:", [[c identifier] UTF8String],
             NSMinX(inW), NSMinY(inW), NSWidth(inW), NSHeight(inW), NSWidth(v), NSHeight(v), [c window] == w ? "this" : [c window] ? "other" : "none");
      int n = 0;
      for (NSView *a = [c superview]; a && n < 8; a = [a superview], n++)
        {
          NSRect af = [a frame], av = [a visibleRect];
          printf(" %s{%.1f,%.1f,%.1f,%.1f vis %.1fx%.1f%s}", [NSStringFromClass([a class]) UTF8String], NSMinX(af), NSMinY(af), NSWidth(af), NSHeight(af),
                 NSWidth(av), NSHeight(av), [a isHidden] ? " hidden" : "");
          if (a == fv) break;
        }
      printf("\n");
    }
  fflush(stdout);
}

static void TabCheck(const char *k, CGFloat W, const char *when, NSWindow *w, NSView *body, NSArray *controls, NSArray *shown)
{
  char what[300];
  /* A2r: the raw chain, printed only. */
  printf("     %s %.0f %s A2r raw chain (bound 64):", k, W, when);
  NSView *v = [body nextKeyView];
  int n = 0;
  for (; n < 64 && v != nil && v != body; n++, v = [v nextKeyView])
    {
      NSView *c = Owning(v, controls);
      if (c) printf(" %s%s%s", [[c identifier] UTF8String], Shown(c) ? "" : "(not shown)", [v window] == w ? "" : "(other window)");
    }
  printf("%s\n", v == nil ? " -> nil" : v == body ? " -> body" : " -> bound reached");
  /* Focus eligibility of what's shown. */
  NSMutableArray *expect = [NSMutableArray array];
  printf("     %s %.0f %s eligibility:", k, W, when);
  for (NSView *c in shown)
    {
      NSView *f = c;
      if (![c acceptsFirstResponder])
        for (NSView *s2 in [c subviews]) if ([s2 acceptsFirstResponder]) { f = s2; break; }
      printf(" %s accepts %d canBecomeKey %d;", [[c identifier] UTF8String], [f acceptsFirstResponder], [f canBecomeKeyView]);
      if ([f acceptsFirstResponder]) [expect addObject: c];
    }
  printf("\n");
  /* Traversal (printed only): -selectNextKeyView: from the body. */
  [w makeKeyAndOrderFront: nil];
  [w makeFirstResponder: body];
  printf("     %s %.0f %s traversal (selectNextKeyView, bound %d):", k, W, when, kTabBound);
  for (int i = 0; i < kTabBound; i++)
    {
      [w selectNextKeyView: nil];
      id r = Responder(w);
      if (r == body) { printf(" -> body"); break; }
      NSView *c = [r isKindOfClass: [NSView class]] ? Owning(r, controls) : nil;
      printf(" %s", c ? [[c identifier] UTF8String] : [NSStringFromClass([r class]) UTF8String]);
    }
  printf("\n");
  /* A2k: real Tab, a keyDown sent to the window at every step. */
  [w makeFirstResponder: body];
  NSMutableArray *got = [NSMutableArray array];
  BOOL hiddenGot = NO, back = NO;
  int steps = 0;
  unichar tab = '\t';
  NSString *ts = [NSString stringWithCharacters: &tab length: 1];
  for (; steps < kTabBound; steps++)
    {
      [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                 windowNumber: [w windowNumber] context: nil characters: ts
                  charactersIgnoringModifiers: ts isARepeat: NO keyCode: 23]];
      id r = Responder(w);
      if (r == body) { back = YES; break; }
      NSView *c = [r isKindOfClass: [NSView class]] ? Owning(r, controls) : nil;
      if (c == nil) { printf("     %s %.0f %s A2k: Tab %d: the keyboard went to %s\n", k, W, when, steps + 1, [NSStringFromClass([r class]) UTF8String]); continue; }
      if (!Shown(c)) hiddenGot = YES;
      if (k[0] == 'P')
        {
          NSRect inW = [c convertRect: [c bounds] toView: nil];
          printf("     %s %.0f %s A2k: Tab %d to %s, in window {%.1f, %.1f, %.1f, %.1f}, visible %.1fx%.1f\n", k, W, when, steps + 1,
                 [[c identifier] UTF8String], NSMinX(inW), NSMinY(inW), NSWidth(inW), NSHeight(inW), NSWidth([c visibleRect]), NSHeight([c visibleRect]));
        }
      if ([got lastObject] != c) [got addObject: c];
      else { printf("     %s %.0f %s A2k: Tab %d left the keyboard on %s\n", k, W, when, steps + 1, [[c identifier] UTF8String]); break; }
    }
  printf("     %s %.0f %s A2k Tab keyDowns (bound %d, %d sent):", k, W, when, kTabBound, steps + 1);
  for (NSView *c in got) printf(" %s", [[c identifier] UTF8String]);
  printf("%s\n", back ? " -> body" : " (never back to the body)");
  NSCountedSet *counts = [[NSCountedSet alloc] initWithArray: got];
  BOOL once = YES;
  for (NSView *c in expect) if ([counts countForObject: c] != 1) once = NO;
  snprintf(what, sizeof what, "%s %.0f %s A2k: Tab keyDowns give every shown, focusable header control the keyboard exactly once, then the body", k, W, when);
  Expect(what, once && back);
  snprintf(what, sizeof what, "%s %.0f %s A2k: ...in document order", k, W, when);
  Expect(what, once && [got isEqual: expect]);
  snprintf(what, sizeof what, "%s %.0f %s A2k: nothing hidden or in the menu gets the keyboard", k, W, when);
  Expect(what, !hiddenGot);
}

typedef enum { HC, HS, PL } Kind;

static void Fixture(Kind kind, CGFloat only)
{
  const char *k = only > 0 ? (kind == HC ? "HCf" : kind == HS ? "HSf" : "PLf") : (kind == HC ? "HC" : kind == HS ? "HS" : "PL");
  char what[300];
  Owner *o = [Owner new];
  NSString *longName = @"Hearing data pipeline for the quarterly review";
  NSString *slot = kind == HS ? @"" : @" slot=\"center\"";
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column><window-header title=\"Agents\">"
    @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">%@<item action=\"rename:\">Rename</item></button>"
    @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\" action=\"switchView:\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
    @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\"%@ placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
    @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
    @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item action=\"openSettings:\">Settings</item></button>"
    @"</window-header><field id=\"body\" no-outlet=\"yes\" placeholder=\"Body\"/></column>", longName, slot]
                                                                         name: @"a11y.trellis" error: NULL]
                                  owner: o options: nil error: &e];
  if (root == nil) { snprintf(what, sizeof what, "%s: load: %s", k, [[e localizedDescription] UTF8String]); Expect(what, NO); return; }
  NSWindow *w = kind == PL
    ? [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 760, 240) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                    backing: NSBackingStoreBuffered defer: NO]
    : [[BarWindow alloc] initWithContentRect: NSMakeRect(80, 80, 1200, 240) styleMask: NSWindowStyleMaskTitled
                                     backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  NSView *bar = kind == PL ? nil : ((BarWindow *)w).headerView;
  if (kind != PL)
    {
      if (bar == nil) { snprintf(what, sizeof what, "%s: the hosting window got no header bar", k); Expect(what, NO); [w close]; return; }
      [[[w contentView] superview] addSubview: bar];
    }
  {
    NSMenu *mm = [[NSMenu alloc] initWithTitle: @"App"];
    NSMenuItem *top = [[NSMenuItem alloc] initWithTitle: @"Edit" action: NULL keyEquivalent: @""];
    NSMenu *sub = [[NSMenu alloc] initWithTitle: @"Edit"];
    NSMenuItem *fi = [[NSMenuItem alloc] initWithTitle: @"Find" action: @selector(find:) keyEquivalent: @"k"];
    [fi setTarget: o];
    [sub addItem: fi];
    [top setSubmenu: sub];
    [mm addItem: top];
    [NSApp setMainMenu: mm];
  }
  [w makeKeyAndOrderFront: nil];
  Pump();
  TRWindowHeader *hdr = nil;
  for (NSView *v in [root subviews]) if ([v isKindOfClass: [TRWindowHeader class]]) hdr = (TRWindowHeader *)v;
  NSView *(^find)(NSString *) = ^NSView *(NSString *ident) {
    NSView *f = bar ? FindIn(bar, ident) : nil;
    if (f == nil) f = FindIn([[w contentView] superview], ident);
    if (f == nil && [w toolbar])
      for (NSToolbarItem *it in [[w toolbar] items]) if ([it view] && (f = FindIn([it view], ident))) break;
    return f;
  };
  o.header = hdr;
  NSView *title = find(@"titleM"), *seg = find(@"viewS"), *field = find(@"goF"), *nb = find(@"newB"), *more = find(@"moreM");
  NSView *body = FindIn(root, @"body");
  printf("     %s: header %s, bar %s, title %d seg %d field %d new %d more %d\n", k, hdr ? "yes" : "no", bar ? "yes" : "no",
         title != nil, seg != nil, field != nil, nb != nil, more != nil);
  if (hdr == nil || title == nil || seg == nil || field == nil || nb == nil || more == nil)
    {
      snprintf(what, sizeof what, "%s: every header control was found", k);
      Expect(what, NO);
      [w close];
      return;
    }
  NSArray *docOrder = @[title, seg, field, nb, more];

  CGFloat widths[] = { 760, 720, 480, 420, 360 };
  int nw = 5;
  if (only > 0) { widths[0] = only; nw = 1; }
  for (int wi = 0; wi < nw; wi++)
    {
      CGFloat W = widths[wi];
      if (kind == PL)
        {
          NSRect f = [w frame];
          f.size.width = W;
          [w setFrame: f display: YES];
          ToolbarDiag(k, W, "immediate", w, docOrder);
        }
      else [bar setFrame: NSMakeRect(0, 0, W, 40)];
      Pump();
      if (kind == PL)
        {
          for (int t = 0; t < 5; t++) Pump();
          ToolbarDiag(k, W, "settled", w, docOrder);
        }
      NSView *sbtn = find(@"tr-header-search-button");
      NSMutableArray *shown = [NSMutableArray array];
      for (NSView *v in docOrder) if (Shown(v)) [shown addObject: v];
      if (Shown(sbtn)) [shown insertObject: sbtn atIndex: Shown(field) ? [shown indexOfObject: field] + 1 : MIN([shown count], (NSUInteger)(Shown(seg) ? 2 : 1))];
      printf("     %s %.0f:", k, W);
      for (NSView *v in shown) printf(" [%s \"%s\"]", [[v identifier] UTF8String], [Name(v) ?: @"(no name)" UTF8String]);
      printf("\n");
      /* Geometry, per control (diagnostic): full and visible size, the
         container holding it, whether its window shows, and whether the
         more menu holds an item for it. */
      {
        NSMutableArray *all = [NSMutableArray arrayWithArray: docOrder];
        if (sbtn) [all addObject: sbtn];
        NSMenu *mm = [more isKindOfClass: [NSPopUpButton class]] ? [(NSPopUpButton *)more menu] : nil;
        for (NSView *v in all)
          {
            NSRect f = [v frame], vis = [v visibleRect];
            const char *where = bar && [v isDescendantOf: bar] ? "bar" : [v window] == w ? ([v isDescendantOf: [w contentView]] ? "content" : "frame view/toolbar")
                              : [v window] ? "panel" : "no window";
            NSString *nm = Name(v);
            const char *inMenu = "unknown";
            if (mm && [nm length]) inMenu = [mm itemWithTitle: nm] ? "yes" : "no";
            BOOL small = NSWidth(vis) < 16 || NSHeight(vis) < 16 || NSWidth(vis) * NSHeight(vis) < 0.7 * NSWidth(f) * NSHeight(f);
            printf("       %s: frame %.1fx%.1f, visible %.1fx%.1f, in %s, window shown %d, hidden %d, in the more menu %s%s\n",
                   [[v identifier] UTF8String], NSWidth(f), NSHeight(f), NSWidth(vis), NSHeight(vis), where,
                   [[v window] isVisible], [v isHiddenOrHasHiddenAncestor], inMenu, Shown(v) && small ? " [flag: small or clipped]" : "");
          }
      }

      /* A1 */
      BOOL named = YES;
      for (NSView *v in shown) if (v != seg && [Name(v) length] == 0) named = NO;
      snprintf(what, sizeof what, "%s %.0f A1: every shown header control but the switcher (its segments apart) has a name", k, W);
      Expect(what, named);
      if (Shown(nb))
        {
          snprintf(what, sizeof what, "%s %.0f A1: New card is named New card (icon-only or not)", k, W);
          Expect(what, [Name(nb) isEqual: @"New card"]);
        }
      if (Shown(sbtn))
        {
          snprintf(what, sizeof what, "%s %.0f A1: the search button is named Search", k, W);
          Expect(what, [Name(sbtn) rangeOfString: @"Search" options: NSCaseInsensitiveSearch].location != NSNotFound);
        }
      if (Shown(title))
        {
          snprintf(what, sizeof what, "%s %.0f A1: the title menu is named with its full text", k, W);
          Expect(what, [Name(title) isEqual: longName]);
        }

      if (Shown(seg) && [seg isKindOfClass: [NSSegmentedControl class]])
        {
          NSSegmentedControl *sc = (NSSegmentedControl *)seg;
          BOOL labelled = YES;
          for (NSInteger i = 0; i < [sc segmentCount]; i++) if ([[sc labelForSegment: i] length] == 0) labelled = NO;
          snprintf(what, sizeof what, "%s %.0f A1: each of the switcher's segments has a label", k, W);
          Expect(what, labelled);
        }
      printf("     %s %.0f A1 NSAccessibility labels:", k, W);
      for (NSView *v in shown)
        {
          NSString *ax = [v respondsToSelector: @selector(accessibilityLabel)] ? [(id)v accessibilityLabel] : nil;
          printf(" %s=\"%s\"", [[v identifier] UTF8String], [ax length] ? [ax UTF8String] : "");
        }
      printf("\n");

      /* A2: before any search panel at this width. */
      NSMutableArray *controls = [NSMutableArray arrayWithArray: docOrder];
      if (sbtn) [controls addObject: sbtn];
      TabCheck(k, W, "before", w, body, controls, shown);

      /* A3f, A3t: -showSearch:. */
      [w makeKeyAndOrderFront: nil];
      [w makeFirstResponder: body];
      [hdr showSearch: nil];
      Pump();
      NSWindow *fw = [field window];
      printf("     %s %.0f A3: field in %s, first responder %s\n", k, W, fw == w ? "the window" : fw ? "a panel" : "no window",
             [NSStringFromClass([Responder(fw) class]) UTF8String]);
      snprintf(what, sizeof what, "%s %.0f A3f: -showSearch: gives the search field the keyboard", k, W);
      BOOL focused = fw != nil && FirstResponderIs(field);
      Expect(what, focused);
      if (focused)
        {
          NSText *ed = (NSText *)[fw firstResponder];
          [ed insertText: @"q"];
          NSRect edVis = [ed visibleRect];
          NSRect inField = [field convertRect: [ed bounds] fromView: ed];
          BOOL owned = [ed isFieldEditor] && [ed delegate] == field && [ed isDescendantOf: field];
          BOOL area = NSWidth(edVis) >= 1 && NSHeight(edVis) >= 1 && NSIntersectsRect(inField, [field bounds]);
          printf("     %s %.0f A3t: editor owned by the field %d, its visible area %.1fx%.1f, in the field %d, text \"%s\"\n", k, W,
                 owned, NSWidth(edVis), NSHeight(edVis), NSIntersectsRect(inField, [field bounds]), [[ed string] UTF8String]);
          snprintf(what, sizeof what, "%s %.0f A3t: typed text is accepted by the field's own editor, which has a visible area in the field (not visible ink)", k, W);
          Expect(what, owned && area && [[ed string] isEqual: @"q"]);
        }
      [(NSTextField *)field setStringValue: @""];
      if ([hdr searchShown] && [hdr respondsToSelector: @selector(tr_searchButtonPressed:)])
        [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];
      [w makeKeyAndOrderFront: nil];
      Pump();

      /* A3k: a real keyDown for the app's Find item. */
      {
        NSMenuItem *fi = [[[NSApp mainMenu] itemArray] count] ? (NSMenuItem *)[[[[NSApp mainMenu] itemAtIndex: 0] submenu] itemWithTitle: @"Find"] : nil;
        [w makeFirstResponder: body];
        int before = o.finds;
        /* Two separate tries, each from the same reset state (the body
           with the keyboard, no panel): (m) the item's own mask, the app
           action path; (c) the Control key explicitly, environment
           evidence for how Ctrl maps here. Neither falls back. */
        NSEvent *km = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                                  modifierFlags: [fi keyEquivalentModifierMask] timestamp: 0 windowNumber: [w windowNumber]
                                        context: nil characters: @"k" charactersIgnoringModifiers: @"k" isARepeat: NO keyCode: 45];
        [NSApp sendEvent: km];
        Pump();
        BOOL dispatchedM = o.finds > before;
        BOOL focusedM = [field window] != nil && FirstResponderIs(field);
        printf("     %s %.0f A3k(m): item mask 0x%lx: dispatched to Find %d; the field then has the keyboard %d\n", k, W,
               (unsigned long)[fi keyEquivalentModifierMask], dispatchedM, focusedM);
        snprintf(what, sizeof what, "%s %.0f A3k(m): a keyDown with the item's own mask reaches the app's Find item", k, W);
        Expect(what, fi != nil && dispatchedM);
        snprintf(what, sizeof what, "%s %.0f A3k(m): ...and the field then has the keyboard", k, W);
        Expect(what, dispatchedM && focusedM);
        [(NSTextField *)field setStringValue: @""];
        if ([hdr searchShown] && [hdr respondsToSelector: @selector(tr_searchButtonPressed:)])
          [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];
        [w makeKeyAndOrderFront: nil];
        Pump();
        [w makeFirstResponder: body];
        int beforeC = o.finds;
        NSEvent *kc = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                                  modifierFlags: NSEventModifierFlagControl timestamp: 0 windowNumber: [w windowNumber]
                                        context: nil characters: @"k" charactersIgnoringModifiers: @"k" isARepeat: NO keyCode: 45];
        [NSApp sendEvent: kc];
        Pump();
        printf("     %s %.0f A3k(c) environment: an explicit Control+K dispatched to Find %d (item mask 0x%lx; not checked)\n", k, W,
               o.finds > beforeC, (unsigned long)[fi keyEquivalentModifierMask]);
        [(NSTextField *)field setStringValue: @""];
        if ([hdr searchShown] && [hdr respondsToSelector: @selector(tr_searchButtonPressed:)])
          [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];
        [w makeKeyAndOrderFront: nil];
        Pump();
      }

      /* A2 again, after the search panel has opened and closed. */
      TabCheck(k, W, "after", w, body, controls, shown);

      /* A4 */
      if (Shown(more) && [more isKindOfClass: [NSPopUpButton class]])
        {
          NSMenu *m = [(NSPopUpButton *)more menu];
          BOOL titled = YES;
          NSInteger first = [(NSPopUpButton *)more pullsDown] ? 1 : 0;
          for (NSInteger i = first; i < [m numberOfItems]; i++)
            {
              NSMenuItem *it = [m itemAtIndex: i];
              if (![it isSeparatorItem] && [[it title] length] == 0) titled = NO;
            }
          snprintf(what, sizeof what, "%s %.0f A4: every item in the more menu has a title", k, W);
          Expect(what, titled);
        }
    }
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      const char *sc = getenv("TRSCALE");
      NSMutableDictionary *args = [NSMutableDictionary dictionaryWithObject: @"a11y" forKey: @"TrellisRolePack"];
      if (sc && *sc) args[@"GSScaleFactor"] = [NSString stringWithUTF8String: sc];
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: args forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      NSError *pe = nil;
      {
        NSWindow *probe = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 100) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
        printf("     scale pin: %s; defaults GSScaleFactor %s; a 400 pt window's userSpaceScaleFactor %.2f\n", sc && *sc ? sc : "(none)",
               [[[[NSUserDefaults standardUserDefaults] objectForKey: @"GSScaleFactor"] description] UTF8String] ?: "(none)",
               [probe userSpaceScaleFactor]);
        [probe setReleasedWhenClosed: NO];
        [probe close];
      }
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"a11y" error: &pe];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      Fixture(HC, 0);
      Fixture(HS, 0);
      Fixture(PL, 0);
      /* Fresh windows at the narrower widths: no resize history. */
      CGFloat fresh[] = { 480, 420, 360 };
      for (int i = 0; i < 3; i++) { Fixture(HC, fresh[i]); Fixture(HS, fresh[i]); Fixture(PL, fresh[i]); }
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf("%s\n", gFail ? "HEADERA11Y FAIL" : "HEADERA11Y OK");
    }
  return gFail ? 1 : 0;
}
