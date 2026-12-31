/* The toolbar's own overflow route to a header's search (headless).
   With header-search="auto" in a plain window the header's search field
   is a toolbar item; when the window narrows the toolbar moves it into
   its clipped-items menu. This test presses that menu's real entry
   (GNUstep: the clipped-items button's -overflowMenu, as a click builds
   it; elsewhere the item's menu form, which the overflow menu shows) and
   checks what the header reports against what a user can reach:
   R0 at 1200 pt the field shows: Inline (the existing valid case);
   R1 at 760 pt the toolbar no longer shows the field (precondition);
   R2 it reports Overflow, with one presentation notice for the change;
   R3a the real overflow menu holds the search item's own entry (its
      menu form, or GNUstep's default for it), R3b with a non-empty title
      (the placeholder, else a localized "Search");
   R4 pressing it opens the search panel with the field's own editor,
      and typed text reaches it;
   R5 Escape closes the panel, the body has the keyboard again and the
      text folds back with the field;
   R7 at 300 pt, whatever the toolbar still shows: the search isn't
      reported Inline unless shown (no new notice while Overflow);
   R6 widened to 1200 pt: Inline again, one more notice, and
      -showSearch: gives the field the keyboard in the toolbar.
   Two configurations: captions with a placeholder, and
   header-items="native" with no placeholder (the item's label is empty,
   so the entry needs the fallback title). Before the route fix the
   entry exists but sends nothing: R2, R4, R5, R7 and R6 fail, and R3b
   too where the label is empty. With -GSTheme the theme must be the one
   in effect.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif
#import "TRLoader.h"
#import "TRBoxView.h"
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
- (void)newCard:(id)s { (void)s; }
- (void)switchView:(id)s { (void)s; }
- (void)rename:(id)s { (void)s; }
- (void)openSettings:(id)s { (void)s; }
@end

#ifdef GNUSTEP
@interface NSView (TRClippedItems)
- (NSMenu *)overflowMenu;   /* GSToolbarClippedItemsButton */
@end
#endif

static int gNotices = 0;
@interface Counter : NSObject
@end
@implementation Counter
- (void)note:(NSNotification *)n { (void)n; gNotices++; }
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
static const char *SP(TRHeaderSearchPresentation s)
{
  switch (s)
    {
      case TRHeaderSearchAbsent: return "Absent";
      case TRHeaderSearchInline: return "Inline";
      case TRHeaderSearchButton: return "Button";
      case TRHeaderSearchOverflow: return "Overflow";
    }
  return "?";
}
/* GNUstep's clipped-items button: the view in the window's frame that
   builds the toolbar's overflow menu. */
static id ClippedButton(NSView *v)
{
  if ([v respondsToSelector: NSSelectorFromString(@"overflowMenu")]) return v;
  for (NSView *s in [v subviews]) { id b = ClippedButton(s); if (b) return b; }
  return nil;
}

static void RunCase(const char *name, BOOL native)
{
  char what[240];
  NSString *comps = [NSString stringWithFormat: @"<components roles-version=\"%ld\" header-search=\"auto\"%@></components>",
                     (long)TRRolesVersion, native ? @" header-items=\"native\"" : @""];
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: comps name: @"route" error: &pe];
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
  NSString *fieldMarkup = native
    ? @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" style=\"width: 280px\"/>"
    : @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>";
  /* AIManager Next's header (as header-toolbar-overflow): at 760 pt the
     toolbar has no room for the search. */
  NSString *doc = [NSString stringWithFormat:
    @"<column><window-header title=\"Agents\">"
    @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline for the quarterly review<item action=\"rename:\">Rename</item></button>"
    @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\" action=\"switchView:\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
    @"%@"
    @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
    @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item action=\"openSettings:\">Settings</item></button>"
    @"</window-header><field id=\"body\" no-outlet=\"yes\" placeholder=\"Body\"/></column>", fieldMarkup];
  Owner *o = [Owner new];
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"route.trellis" error: NULL]
                                  owner: o options: nil error: &e];
  if (root == nil) { printf("     %s load: %s\n", name, [[e localizedDescription] UTF8String]); Expect("the document loads", NO); return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 80, 1200, 240)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [w makeKeyAndOrderFront: nil];
  Settle();
  TRWindowHeader *hdr = nil;
  for (NSView *v in [root subviews]) if ([v isKindOfClass: [TRWindowHeader class]]) hdr = (TRWindowHeader *)v;
  NSToolbar *tb = [w toolbar];
  NSView *field = nil;
  NSToolbarItem *item = nil;
  for (NSToolbarItem *it in [tb items])
    {
      NSView *f = [it view] ? FindIn([it view], @"goF") : nil;
      if (f) { field = f; item = it; }
    }
  NSView *body = FindIn(root, @"body");
  if (hdr == nil || field == nil || item == nil || body == nil)
    {
      printf("     %s: header %p, field %p, item %p\n", name, (__bridge void *)hdr, (__bridge void *)field, (__bridge void *)item);
      Expect("setup: the header's search field is a toolbar item", NO);
      [w close];
      return;
    }
  printf("     %s: item label \"%s\", palette label \"%s\"\n", name, [[item label] UTF8String], [[item paletteLabel] UTF8String]);

  /* R0: the field shows; Inline. */
  BOOL shown0 = [[tb visibleItems] containsObject: item];
  snprintf(what, sizeof what, "%s R0 1200: the toolbar shows the field and the header reports Inline (%s)", name, SP([hdr searchPresentation]));
  Expect(what, shown0 && [hdr searchPresentation] == TRHeaderSearchInline);

  Counter *c = [Counter new];
  [[NSNotificationCenter defaultCenter] addObserver: c selector: @selector(note:)
                                               name: TRWindowHeaderPresentationDidChangeNotification object: hdr];
  gNotices = 0;

  /* R1, R2: narrowed. */
  NSRect fr = [w frame];
  fr.size.width = 760;
  [w setFrame: fr display: YES];
  Settle();
  BOOL shown1 = [[tb visibleItems] containsObject: item];
  printf("     %s 760: field's item in visibleItems %d; presentation %s; notices %d\n", name, shown1, SP([hdr searchPresentation]), gNotices);
  snprintf(what, sizeof what, "%s R1 760: the toolbar moved the field into its overflow (precondition)", name);
  Expect(what, !shown1);
  snprintf(what, sizeof what, "%s R2 760: the header reports Overflow, with one notice for the change", name);
  Expect(what, [hdr searchPresentation] == TRHeaderSearchOverflow && gNotices == 1);

  /* R3: the overflow menu's entry. */
  NSMenu *menu = nil;
  const char *via = "none";
#ifdef GNUSTEP
  id clipped = ClippedButton([[w contentView] superview] ?: [w contentView]);
  if (clipped != nil) { menu = [(NSView *)clipped overflowMenu]; via = "the clipped-items button's overflow menu"; }
#endif
  if (menu == nil && [item menuFormRepresentation] != nil)
    {
      menu = [[NSMenu alloc] initWithTitle: @""];
      [menu addItem: [[item menuFormRepresentation] copy]];
      via = "the item's menu form";
    }
  /* The search item's own entry: its menu form itself (the menu adds
     that object), or GNUstep's default for it (a press sends the item's
     action, so its target is the item). Nothing else counts. */
  NSInteger idx = -1;
  NSMenuItem *form = [item menuFormRepresentation];
  for (NSInteger k = 0; k < [menu numberOfItems]; k++)
    {
      NSMenuItem *mi = [menu itemAtIndex: k];
      if ((form != nil && mi == form) || (form == nil && [mi target] == (id)item)) idx = k;
    }
  NSMenuItem *entry = idx >= 0 ? [menu itemAtIndex: idx] : nil;
  const char *found = menu == nil ? "no overflow menu found" : (entry == nil ? "menu has no entry for the search item"
                      : ([[entry title] length] ? "entry found, titled" : "entry found, EMPTY title"));
  printf("     %s menu via %s: %ld entries; %s: entry %ld \"%s\" (%s), action %s, target %s\n", name, via,
         (long)[menu numberOfItems], found, (long)idx, entry ? [[entry title] UTF8String] : "",
         entry == nil ? "-" : (entry == form ? "the item's menu form" : "GNUstep's default for the item"),
         entry && [entry action] ? sel_getName([entry action]) : "(none)",
         entry && [entry target] ? object_getClassName([entry target]) : "(none)");
  snprintf(what, sizeof what, "%s R3a: the real overflow menu holds the search item's own entry", name);
  Expect(what, entry != nil);
  snprintf(what, sizeof what, "%s R3b: that entry's title is not empty", name);
  Expect(what, entry != nil && [[entry title] length] > 0);

  /* R4: press it. */
  [w makeFirstResponder: body];
  if (entry != nil) [menu performActionForItemAtIndex: idx];
  Settle();
  NSWindow *panel = [field window];
  BOOL open = [hdr searchShown] && panel != nil && panel != w && Responder(panel) == field;
  NSText *ed = open ? [panel fieldEditor: NO forObject: field] : nil;
  BOOL edOK = ed != nil && [ed delegate] == (id)field;
  if (edOK) { [ed setString: @""]; [ed insertText: @"draft 7"]; }
  NSString *typed = edOK ? [[ed string] copy] : nil;
  printf("     %s pressed: panel shown %d, field window %s, editor %s, its text \"%s\"\n", name, [hdr searchShown],
         panel == nil ? "none" : (panel == w ? "main" : "other"), ed ? (edOK ? "the field's" : "other") : "none",
         typed ? [typed UTF8String] : "");
  snprintf(what, sizeof what, "%s R4: the entry opens the search panel with the field's editor; typed text reaches it", name);
  Expect(what, open && edOK && [typed isEqualToString: @"draft 7"]);

  /* R5: Escape. */
  if (open)
    {
      NSEvent *esc = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: [panel windowNumber] context: nil characters: @"\x1b"
                   charactersIgnoringModifiers: @"\x1b" isARepeat: NO keyCode: 9];
      [panel sendEvent: esc];
      Settle();
    }
  NSString *v = [(NSTextField *)field stringValue];
  snprintf(what, sizeof what, "%s R5: Escape closes the panel, the body has the keyboard, the text folds back", name);
  Expect(what, open && ![hdr searchShown] && Responder(w) == body && [v isEqualToString: @"draft 7"]);

  /* R7: extreme narrow, the toolbar may show little or nothing: what it
     doesn't show isn't reported Inline (an empty visibleItems included). */
  int before7 = gNotices;
  fr = [w frame];
  fr.size.width = 300;
  [w setFrame: fr display: YES];
  Settle();
  BOOL shown7 = [[tb visibleItems] containsObject: item];
  printf("     %s 300: window %.0f wide; visibleItems %lu; field's item in them %d; presentation %s; notices +%d\n", name,
         NSWidth([w frame]), (unsigned long)[[tb visibleItems] count], shown7, SP([hdr searchPresentation]), gNotices - before7);
  snprintf(what, sizeof what, "%s R7 300: not shown, so Overflow (no new notice); shown, Inline", name);
  Expect(what, shown7 ? [hdr searchPresentation] == TRHeaderSearchInline
                      : ([hdr searchPresentation] == TRHeaderSearchOverflow && gNotices == before7));

  /* R6: widened. */
  int before = gNotices;
  fr = [w frame];
  fr.size.width = 1200;
  [w setFrame: fr display: YES];
  Settle();
  BOOL shown6 = [[tb visibleItems] containsObject: item];
  [w makeFirstResponder: body];
  [hdr showSearch: nil];
  Settle();
  printf("     %s 1200 again: field's item in visibleItems %d; presentation %s; notices +%d; keyboard %s, panel %d\n", name, shown6,
         SP([hdr searchPresentation]), gNotices - before, Responder(w) == field ? "field (toolbar)" : "other", [hdr searchShown]);
  snprintf(what, sizeof what, "%s R6 1200: Inline again with one more notice; -showSearch: gives the field the keyboard in the toolbar", name);
  Expect(what, shown6 && [hdr searchPresentation] == TRHeaderSearchInline && gNotices - before == 1
         && Responder(w) == field && ![hdr searchShown]);

  [[NSNotificationCenter defaultCenter] removeObserver: c];
  [w close];
  Settle();
}

int main(void)
{
  @autoreleasepool
    {
      /* Added to the command line's own arguments (-GSTheme), not in place of them. */
      NSMutableDictionary *args = [NSMutableDictionary dictionaryWithDictionary:
        [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain] ?: @{}];
      args[@"TrellisRolePack"] = @"route";
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: args forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
#ifdef GNUSTEP
      /* The theme in effect (its bundle path is checked outside the test). */
      {
        GSTheme *theme = [GSTheme theme];
        NSString *asked = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"];
        printf("     theme: %s (%s); asked for: %s\n", [[theme name] UTF8String] ?: "?",
               [[[theme bundle] bundlePath] UTF8String] ?: "built in", [asked length] ? [asked UTF8String] : "(none)");
        if ([[[NSProcessInfo processInfo] arguments] containsObject: @"-GSTheme"])
          Expect("-GSTheme on the command line reached the defaults", [asked length] > 0);
        if ([asked length])
          Expect("the theme asked for is the one in effect", [[theme name] isEqualToString: asked] && [theme bundle] != nil);
      }
#endif
      RunCase("captions", NO);
      RunCase("native, no placeholder", YES);
      printf("HEADEROVERFLOWROUTE %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail ? 1 : 0;
}
