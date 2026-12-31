/* A header in the toolbar (a plain window: no theme hosts it) keeps Tab
   on what the toolbar shows as the window narrows and widens, and its
   search field comes back to the toolbar when the search panel closes
   (headless). The header is AIManager Next's (a long title menu, a
   view-switcher, a 280 pt search field in slot="center" with
   header-search="auto", a "New card" primary, an icon-only more menu).
   Steps: W1 1200 pt (all fit), N1 760 pt (the search, New card and more
   go to the toolbar's own overflow), the panel opened with -showSearch:
   and closed, W2 1200 pt, N2 760 pt with the panel opened and closed
   again, W3 1200 pt.
   At each width (after the resize settles):
   T1 a Tab keyDown sent to the window at each step from the body field
      (at most 24) gives the keyboard only to controls the user can see
      (some area showing, and in -[NSToolbar visibleItems]);
   T2 ...and to every shown, focusable control, once, before the body
      has it again;
   T3 a control that had the keyboard and still shows keeps it across
      the resize (the title menu, focused before each resize);
   W  at 1200: -showSearch: focuses the field in the toolbar, no panel.
   After each panel close:
   P1 the same field view is back in the same toolbar item, out of the
      panel; P1w in the main window (none only while that item is in the
      toolbar's overflow, as it was before lending); P1s at the size it
      had in the toolbar (within 1 pt); before and after are printed;
   P2 the panel's close didn't give the field the keyboard;
   P3 the panel reopens and its field takes the keyboard.
   At N2, three more panel rounds, each with every P check; then:
   X1 the panel opens with the field's own editor and typed text reaches it
      (both read while the panel is open, before Escape);
   E1 Escape closes the panel and the body (which had the keyboard) has it
      again, not the field;
   X2 the typed text folds back with the field; X3 it's there when the
      panel reopens.
   The theme in effect is printed; with -GSTheme NAME the run fails unless
   NAME (a bundle) is the theme that loaded (theme fallback runs: built in
   and Adwaita).
   Logged, not asserted (the contract is under review): at W1, N1, W2 and
   W3 the reported search presentation beside the field's item in
   visibleItems, whether the field shows, its window, where -showSearch:
   went (W1, N1; W2 and W3 by their W checks), and the toolbar overflow
   menu's entry for the search with the action it would send (not invoked).
   B  fallback, with a theme that doesn't host the header (both runs): at
      1200 and at 760 (after N1's first panel round, so P1w is checked on
      the first lending), exactly one bar: -placement is the toolbar, the
      window's toolbar is the header's and shows, the window offers no
      title-bar header view, and no header control is also in the window's
      content; the search is reachable: at 1200 inline in the toolbar, at
      760 inline, its button or the toolbar's overflow, and -showSearch:
      gives a field (the toolbar's or the panel's) the keyboard.
   At W2 and W3 (after a panel round):
   F1 the field shows in the toolbar again;
   F2 it is usable there: focused, typed text reaches it.
   S  a control that had the keyboard and goes to the overflow on a
      narrowing (the more menu, then the search field being edited, at
      1200 -> 760) doesn't keep it: a shown control or the body has the
      keyboard, and the next Tab reaches a shown control or the body.
   TRSCALE in the environment pins GSScaleFactor in the argument domain
   before NSApplication starts (the command-line flag didn't apply).
   Whether GNUstep's own overflow menu reaches a view item is not
   tested (unknown). Prints HEADERTOOLBAR OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@end
@implementation Owner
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
static void Settle(void) { for (int i = 0; i < 6; i++) Pump(); }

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
static id Responder(NSWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return fr;
}
static NSView *Owning(id r, NSArray *controls)
{
  if (![r isKindOfClass: [NSView class]]) return nil;
  for (NSView *a = r; a != nil; a = [a superview])
    if ([controls containsObject: a]) return a;
  return nil;
}

static NSWindow *gW;
static NSToolbar *TB(void) { return [gW toolbar]; }
/* The toolbar item holding a control (its view is the control's wrap). */
static NSToolbarItem *ItemOf(NSView *c)
{
  for (NSToolbarItem *it in [TB() items])
    if ([it view] && [c isDescendantOf: [it view]]) return it;
  return nil;
}
static BOOL ToolbarShows(NSView *c)
{
  NSToolbarItem *it = ItemOf(c);
  return it != nil && [[TB() visibleItems] containsObject: it];
}
static BOOL Shown(NSView *c)
{
  if (c == nil || [c window] != gW || ![gW isVisible] || [c isHiddenOrHasHiddenAncestor]) return NO;
  NSRect v = [c visibleRect];
  return NSWidth(v) >= 1 && NSHeight(v) >= 1 && ToolbarShows(c);
}

/* The window's frame units per point: GNUstep's frames are in device
   pixels at a -GSScaleFactor. */
static CGFloat FrameScale(void)
{
#ifdef GNUSTEP
  return [gW userSpaceScaleFactor];
#else
  return 1;
#endif
}

static void Width(CGFloat W)
{
  NSRect f = [gW frame];
  f.size.width = W * FrameScale();
  [gW setFrame: f display: YES];
  Settle();
}

static void TabWalk(const char *step, CGFloat W, NSView *body, NSArray *controls)
{
  char what[200];
  [gW makeKeyAndOrderFront: nil];
  [gW makeFirstResponder: body];
  unichar tab = '\t';
  NSString *ts = [NSString stringWithCharacters: &tab length: 1];
  NSMutableArray *got = [NSMutableArray array];
  BOOL unseen = NO, back = NO;
  printf("     %s %.0f Tab:", step, W);
  for (int i = 0; i < 24; i++)
    {
      [gW sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: [gW windowNumber] context: nil characters: ts
                   charactersIgnoringModifiers: ts isARepeat: NO keyCode: 23]];
      id r = Responder(gW);
      if (r == body) { back = YES; break; }
      NSView *c = Owning(r, controls);
      printf(" %s%s", c ? [[c identifier] UTF8String] : [NSStringFromClass([r class]) UTF8String], c && !Shown(c) ? "(unseen)" : "");
      if (c == nil) continue;
      if (!Shown(c)) unseen = YES;
      if ([got lastObject] == c) break;
      [got addObject: c];
    }
  printf("%s\n", back ? " -> body" : " (never back)");
  snprintf(what, sizeof what, "%s %.0f T1: Tab gives the keyboard only to controls the toolbar shows", step, W);
  Expect(what, !unseen);
  NSMutableArray *want = [NSMutableArray array];
  for (NSView *c in controls) if (Shown(c) && [c acceptsFirstResponder]) [want addObject: c];
  snprintf(what, sizeof what, "%s %.0f T2: ...to each shown control once, then the body", step, W);
  Expect(what, back && [got isEqualToArray: want]);
}

static void ResizeKeepsFocus(const char *step, CGFloat W, NSView *title)
{
  char what[200];
  [gW makeFirstResponder: title];
  Width(W);
  snprintf(what, sizeof what, "%s %.0f T3: the title menu, still shown, keeps the keyboard across the resize", step, W);
  Expect(what, !Shown(title) || Responder(gW) == title);
}

static void FieldUsable(const char *step, TRWindowHeader *hdr, NSView *field, NSView *body)
{
  char what[200];
  snprintf(what, sizeof what, "%s F1: the search field shows in the toolbar again", step);
  Expect(what, Shown(field));
  [gW makeFirstResponder: body];
  [hdr showSearch: nil];
  Settle();
  id r = Responder(gW);
  BOOL focused = ![hdr searchShown] && r == field;
  NSText *ed = [gW fieldEditor: NO forObject: field];
  if (focused && ed != nil && [ed delegate] == (id)field)
    {
      [ed setString: @""];
      [ed insertText: @"q7"];
    }
  NSString *v = [(NSTextField *)field stringValue];
  NSString *e = ed ? [ed string] : nil;
  printf("     %s F2: focused %d, editor %s, field \"%s\", editor text \"%s\"\n", step, focused,
         ed ? ([ed delegate] == (id)field ? "the field's" : "other") : "none", [v UTF8String], e ? [e UTF8String] : "");
  snprintf(what, sizeof what, "%s F2: the restored field takes the keyboard and typed text", step);
  Expect(what, focused && ed != nil && [ed delegate] == (id)field && [e isEqualToString: @"q7"]);
  [ed setString: @""];
  [gW makeFirstResponder: body];
}

static void StrandCheck(const char *step, NSView *more, NSView *body, NSArray *controls)
/* more: the control focused at 1200 (the more menu, or the search field, edited) */
{
  char what[200];
  unichar tab = '\t';
  NSString *ts = [NSString stringWithCharacters: &tab length: 1];
  Width(1200);
  BOOL had = [gW makeFirstResponder: more] && Owning(Responder(gW), controls) == more;
  Width(760);
  id r = Responder(gW);
  NSView *c = Owning(r, controls);
  printf("     %s S: %s focused at 1200 %d; at 760 it shows %d, responder %s\n", step, [[more identifier] UTF8String], had, Shown(more),
         c ? [[c identifier] UTF8String] : [NSStringFromClass([r class]) UTF8String]);
  if (!had || Shown(more))
    {
      printf("UNSUPPORTED %s S: %s %s\n", step, [[more identifier] UTF8String], had ? "still shows at 760" : "didn't take the keyboard at 1200");
      gFail++;
      return;
    }
  snprintf(what, sizeof what, "%s S: the overflowed control doesn't keep the keyboard unseen: a shown control or the body has it", step);
  Expect(what, r == body || (c != nil && Shown(c)));
  [gW sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                              windowNumber: [gW windowNumber] context: nil characters: ts
               charactersIgnoringModifiers: ts isARepeat: NO keyCode: 23]];
  r = Responder(gW);
  c = Owning(r, controls);
  printf("     %s S: after Tab, responder %s\n", step, c ? [[c identifier] UTF8String] : r == body ? "body" : [NSStringFromClass([r class]) UTF8String]);
  snprintf(what, sizeof what, "%s S: the next Tab reaches a shown control or the body", step);
  Expect(what, r == body || (c != nil && Shown(c)));
}

static const char *WinName(NSWindow *w, NSWindow *panel)
{
  return w == gW ? "main" : w == nil ? "none" : w == panel ? "panel" : "other";
}

/* Log only (no assertion; the API contract is under review): what the
   header reports for its search against what shows. */
static void Presentation(const char *step, int width, TRWindowHeader *hdr, NSView *field)
{
  NSWindow *fw = [field window];
  printf("     %s %d presentation: searchPresentation %ld; field's item in visibleItems %d; field shown %d; field window %s; panel shown %d\n",
         step, width, (long)[hdr searchPresentation], ItemOf(field) != nil && ToolbarShows(field), Shown(field),
         fw == nil ? "none" : (fw == gW ? "main" : "other"), [hdr searchShown]);
  /* The toolbar's own overflow route for the search, as its clipped-items
     menu would build it (not invoked): the entry's title, and the action
     and target the press would send. */
  NSToolbarItem *it = ItemOf(field);
  NSMenuItem *mi = it ? [it menuFormRepresentation] : nil;
  const char *src = mi ? "its own" : "none";
#ifdef GNUSTEP
  if (it && !mi && [it respondsToSelector: @selector(_defaultMenuFormRepresentation)])
    { mi = [it performSelector: @selector(_defaultMenuFormRepresentation)]; src = mi ? "default" : "none"; }
#endif
  printf("     %s %d overflow route: menu entry %s \"%s\"; item action %s, target %s, enabled %d\n", step, width, src,
         mi ? [[mi title] UTF8String] : "", it && [it action] ? sel_getName([it action]) : "(none)",
         it && [it target] ? object_getClassName([it target]) : "(none)", it ? [it isEnabled] : 0);
  fflush(stdout);
}

/* B: one usable bar with no theme hosting the header, and the search
   reachable (see the header comment). */
static void Bar(const char *step, int width, TRWindowHeader *hdr, NSView *root, NSView *field, NSArray<NSView *> *controls, BOOL wide)
{
  char what[200];
  NSToolbar *tb = [gW toolbar];
  BOOL themeOffer = [gW respondsToSelector: NSSelectorFromString(@"setGSThemeTitlebarHeaderView:")];
  BOOL dup = NO;
  for (NSView *c in controls) if ([c isDescendantOf: root]) dup = YES;
  TRHeaderSearchPresentation sp = [hdr searchPresentation];
  printf("     %s %d B: placement %ld; toolbar %s%s; theme title-bar offer %s; a control also in the content %s; search presentation %ld\n",
         step, width, (long)[hdr placement], tb == nil ? "none" : (tb == [hdr toolbar] ? "the header's" : "another"),
         tb && [tb isVisible] ? ", shown" : "", themeOffer ? "yes" : "no", dup ? "yes" : "no", (long)sp);
  fflush(stdout);
  snprintf(what, sizeof what, "%s %d B: exactly one bar: the header's toolbar, shown; no title-bar offer; no control also in the content", step, width);
  Expect(what, [hdr placement] == TRHeaderPlacementToolbar && tb != nil && tb == [hdr toolbar] && [tb isVisible] && !themeOffer && !dup);
  snprintf(what, sizeof what, "%s %d B: the search is reachable (%s)", step, width, wide ? "inline" : "inline, its button or the overflow");
  Expect(what, wide ? sp == TRHeaderSearchInline
                    : (sp == TRHeaderSearchInline || sp == TRHeaderSearchButton || sp == TRHeaderSearchOverflow));
  Presentation(step, width, hdr, field);
  NSView *body = FindIn(root, @"body");
  [gW makeFirstResponder: body];
  [hdr showSearch: nil];
  Settle();
  NSWindow *fw = [field window];
  BOOL panel = [hdr searchShown];
  printf("     %s %d route: -showSearch: went to %s\n", step, width, panel ? "the panel" : "the toolbar field");
  fflush(stdout);
  snprintf(what, sizeof what, "%s %d B: -showSearch: gives the search field the keyboard (%s)", step, width, panel ? "in the panel" : "in the toolbar");
  Expect(what, fw != nil && Responder(fw) == field && (panel ? fw != gW : fw == gW));
  if (panel)   /* the button's toggle closes it, as in PanelRound */
    { [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil]; Settle(); }
  [gW makeFirstResponder: body];
  Settle();
}

static void PanelRound(const char *step, TRWindowHeader *hdr, NSView *field, NSView *body)
{
  char what[200];
  NSToolbarItem *home = ItemOf(field);
  NSView *homeView = [home view];
  NSSize before = [homeView frame].size;
  NSWindow *winBefore = [field window];
  BOOL shownBefore = home != nil && ToolbarShows(field);
  printf("     %s: before lending, field window %s, toolbar item %s (in visibleItems %d), item view %p, size %.1fx%.1f\n", step,
         WinName(winBefore, nil), home ? [[home itemIdentifier] UTF8String] : "-", shownBefore, (__bridge void *)homeView,
         before.width, before.height);
  [gW makeFirstResponder: body];
  [hdr showSearch: nil];
  Settle();
  NSWindow *panel = [field window];
  snprintf(what, sizeof what, "%s P3: the panel opens and its field takes the keyboard", step);
  Expect(what, [hdr searchShown] && panel != nil && panel != gW && Responder(panel) == field);
  [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];   /* the button's toggle: closes */
  Settle();
  NSToolbarItem *now = ItemOf(field);
  NSWindow *winAfter = [field window];
  BOOL shownAfter = now != nil && ToolbarShows(field);
  NSSize after = [[now view] frame].size;
  printf("     %s: after return, field window %s, toolbar item %s (in visibleItems %d), item view %p, size %.1fx%.1f\n", step,
         WinName(winAfter, panel), now ? [[now itemIdentifier] UTF8String] : "-", shownAfter, (__bridge void *)[now view],
         after.width, after.height);
  snprintf(what, sizeof what, "%s P1: closed, the same field view is back in the same toolbar item, out of the panel", step);
  Expect(what, ![hdr searchShown] && now != nil && now == home && [now view] == homeView && [field isDescendantOf: homeView]
               && winAfter != panel && (panel == nil || ![field isDescendantOf: [panel contentView]]));
  /* The window: the main one, or none only where the item was already
     in the toolbar's overflow, detached, before lending, and still is. */
  snprintf(what, sizeof what, "%s P1w: its window is the main one (none only while overflowed, as before lending)", step);
  Expect(what, winAfter == gW || (winAfter == nil && winBefore == nil && !shownBefore && !shownAfter));
  snprintf(what, sizeof what, "%s P1s: at the size it had in the toolbar (within 1 pt)", step);
  Expect(what, fabs(after.width - before.width) < 1 && fabs(after.height - before.height) < 1);
  snprintf(what, sizeof what, "%s P2: the close didn't give the field the keyboard", step);
  Expect(what, Responder(gW) != field);
}

/* Text typed in the panel folds back with the field; Escape closes the
   panel and gives the keyboard back to what had it, never to the field
   hidden in the toolbar's overflow; the text is still there next time. */
static void FoldedText(const char *step, TRWindowHeader *hdr, NSView *field, NSView *body)
{
  char what[220];
  [(NSTextField *)field setStringValue: @""];
  [gW makeFirstResponder: body];
  [hdr showSearch: nil];
  Settle();
  NSWindow *panel = [field window];
  BOOL open = [hdr searchShown] && panel != nil && panel != gW && Responder(panel) == field;
  NSText *ed = open ? [panel fieldEditor: NO forObject: field] : nil;
  BOOL edOK = ed != nil && [ed delegate] == (id)field;   /* while open, before Escape ends the edit */
  if (edOK) { [ed setString: @""]; [ed insertText: @"draft 12"]; }
  NSString *typed = edOK ? [[ed string] copy] : nil;
  printf("     %s X1 while open: editor %s, its text \"%s\"\n", step,
         ed ? (edOK ? "the field's" : "other") : "none", typed ? [typed UTF8String] : "");
  fflush(stdout);
  NSEvent *esc = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                              windowNumber: [panel windowNumber] context: nil characters: @"\x1b"
               charactersIgnoringModifiers: @"\x1b" isARepeat: NO keyCode: 9];
  if (open) [panel sendEvent: esc];
  Settle();
  NSString *v = [(NSTextField *)field stringValue];
  printf("     %s X: panel open %d, editor (while open) %s; after Escape: shown %d, field window %s, main keyboard %s, field \"%s\"\n", step,
         open, ed ? (edOK ? "the field's" : "other") : "none", [hdr searchShown],
         WinName([field window], panel), Responder(gW) == body ? "body" : (Responder(gW) == field ? "field" : "other"), [v UTF8String]);
  snprintf(what, sizeof what, "%s X1: the panel opens with the field's editor; typed text reaches it", step);
  Expect(what, open && edOK && [typed isEqualToString: @"draft 12"]);
  snprintf(what, sizeof what, "%s E1: Escape closes the panel; the body has the keyboard again, not the field", step);
  Expect(what, ![hdr searchShown] && Responder(gW) == body);
  snprintf(what, sizeof what, "%s X2: the typed text folds back with the field (\"draft 12\")", step);
  Expect(what, [v isEqualToString: @"draft 12"]);
  [hdr showSearch: nil];
  Settle();
  NSString *again = [(NSTextField *)field stringValue];
  snprintf(what, sizeof what, "%s X3: reopened, the panel's field still has the text", step);
  Expect(what, [hdr searchShown] && [again isEqualToString: @"draft 12"]);
  [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];
  Settle();
  [(NSTextField *)field setStringValue: @""];
  [gW makeFirstResponder: body];
}

int main(void)
{
  @autoreleasepool
    {
      const char *sc = getenv("TRSCALE");
      /* Added to the command line's own arguments, not in place of them:
         replacing the domain dropped -GSTheme, so every "Adwaita" run of
         this test ran the built-in theme (hdr2-adw-1x, fc6be95b). */
      NSMutableDictionary *args = [NSMutableDictionary dictionaryWithDictionary:
        [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain] ?: @{}];
      args[@"TrellisRolePack"] = @"tbo";
      if (sc && *sc) args[@"GSScaleFactor"] = [NSString stringWithUTF8String: sc];
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: args forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      NSError *pe = nil;
      printf("     scale pin: %s; defaults GSScaleFactor %s\n", sc && *sc ? sc : "(none)",
             [[[[NSUserDefaults standardUserDefaults] objectForKey: @"GSScaleFactor"] description] UTF8String] ?: "(none)");
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"tbo" error: &pe];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      Owner *o = [Owner new];
      NSError *e = nil;
      NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column><window-header title=\"Agents\">"
        @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline for the quarterly review<item action=\"rename:\">Rename</item></button>"
        @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\" action=\"switchView:\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
        @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
        @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
        @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item action=\"openSettings:\">Settings</item></button>"
        @"</window-header><field id=\"body\" no-outlet=\"yes\" placeholder=\"Body\"/></column>"
                                                                             name: @"tbo.trellis" error: NULL]
                                      owner: o options: nil error: &e];
      if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); Expect("the document loads", NO); return 1; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 80, 1200, 240) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                          backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      if (NSWidth([[NSScreen mainScreen] frame]) < 1200 * FrameScale())
        {
          printf("HEADERTOOLBAR SKIP: the screen is %g wide, and 1200 pt is %g here\n", NSWidth([[NSScreen mainScreen] frame]), 1200 * FrameScale());
          return 0;
        }
      [gW setContentView: root];
      [gW makeKeyAndOrderFront: nil];
      Settle();
      TRWindowHeader *hdr = nil;
      for (NSView *v in [root subviews]) if ([v isKindOfClass: [TRWindowHeader class]]) hdr = (TRWindowHeader *)v;
      NSView *(^find)(NSString *) = ^NSView *(NSString *ident) {
        for (NSToolbarItem *it in [TB() items]) { NSView *f = [it view] ? FindIn([it view], ident) : nil; if (f) return f; }
        return (NSView *)nil;
      };
      NSView *title = find(@"titleM"), *seg = find(@"viewS"), *field = find(@"goF"), *nb = find(@"newB"), *more = find(@"moreM");
      NSView *body = FindIn(root, @"body");
      BOOL all = hdr && TB() && title && seg && field && nb && more && body;
      Expect("the header is in the toolbar with every control", all);
      if (!all) return 1;
      NSArray *controls = @[ title, seg, field, nb, more ];
      printf("     scale: window frame %.1f for 1200 requested\n", NSWidth([gW frame]));
#ifdef GNUSTEP
      /* The theme in effect; a run meant for one (-GSTheme) fails unless
         it's the one that loaded. The toolbar placement is the same with
         any theme that doesn't host the header itself. */
      {
        GSTheme *theme = [GSTheme theme];
        NSString *asked = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"];
        printf("     theme: %s (%s); asked for: %s\n", [[theme name] UTF8String] ?: "?",
               [[[theme bundle] bundlePath] UTF8String] ?: "built in", [asked length] ? [asked UTF8String] : "(none)");
        /* A theme named on the command line must reach the defaults; a
           run that asked for one and shows none fails here, not silently. */
        BOOL onCommandLine = [[[NSProcessInfo processInfo] arguments] containsObject: @"-GSTheme"];
        if (onCommandLine)
          Expect("-GSTheme on the command line reached the defaults", [asked length] > 0);
        if ([asked length])
          Expect("the theme asked for is the one in effect", [[theme name] isEqualToString: asked] && [theme bundle] != nil);
      }
#endif

      Bar("W1", 1200, hdr, root, field, controls, YES);
      TabWalk("W1", 1200, body, controls);
      Expect("W1 1200: the search field shows in the toolbar", Shown(field));
      [gW makeFirstResponder: body];
      [hdr showSearch: nil];
      Settle();
      Expect("W1 1200 W: -showSearch: focuses the field in the toolbar, no panel", ![hdr searchShown] && Responder(gW) == field);

      ResizeKeepsFocus("N1", 760, title);
      TabWalk("N1", 760, body, controls);
      PanelRound("N1", hdr, field, body);   /* the first lending: P1w before B opens the panel */
      Bar("N1", 760, hdr, root, field, controls, NO);
      TabWalk("N1 after the panel", 760, body, controls);

      ResizeKeepsFocus("W2", 1200, title);
      TabWalk("W2", 1200, body, controls);
      [gW makeFirstResponder: body];
      [hdr showSearch: nil];
      Settle();
      Expect("W2 1200 W: -showSearch: focuses the field in the toolbar, no panel", ![hdr searchShown] && Responder(gW) == field);
      Presentation("W2", 1200, hdr, field);
      FieldUsable("W2", hdr, field, body);

      ResizeKeepsFocus("N2", 760, title);
      PanelRound("N2", hdr, field, body);
      TabWalk("N2 after the panel", 760, body, controls);
      /* Repeated rounds: each keeps every P check. */
      for (int k = 1; k <= 3; k++)
        {
          char step[24];
          snprintf(step, sizeof step, "N2 cycle %d", k);
          PanelRound(step, hdr, field, body);
        }
      FoldedText("N2", hdr, field, body);
      TabWalk("N2 after Escape", 760, body, controls);
      ResizeKeepsFocus("W3", 1200, title);
      TabWalk("W3", 1200, body, controls);
      Presentation("W3", 1200, hdr, field);
      FieldUsable("W3", hdr, field, body);
      StrandCheck("S more", more, body, controls);
      StrandCheck("S search", field, body, controls);

      [gW setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [gW close];
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf("%s\n", gFail ? "HEADERTOOLBAR FAIL" : "HEADERTOOLBAR OK");
    }
  return gFail ? 1 : 0;
}
