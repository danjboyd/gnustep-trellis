/* A one-row window header stays usable by keyboard and assistive apps as
   it narrows (headless). AIManager Next's header (a long title menu, a
   start view-switcher, a search field, a "New card" primary, an end more
   menu), header-search="auto", at 760, 720, 480, 420 and 360 pt. Run at
   -GSScaleFactor 1, 1.5 and 2.
   Three fixtures:
   - HC: a theme that hosts the header (the window answers
     -setGSThemeTitlebarHeaderView:), the search in slot="center";
   - HS: the same, the search with no slot;
   - PL: a plain window (no hosting: the header falls back to the
     toolbar); the window is resized to each width.
   At each width:
   A1 every control shown in the header has a name an assistive app can
      read (its a11y label, else its title, else the search placeholder,
      else its tooltip): New card keeps "New card" when icon-only, the
      search button is named Search, the more button has a name, and the
      title menu is named with its full text even when truncated;
   A2 Tab: the window's key loop holds every shown, focusable header
      control exactly once, in document order (title, switcher, search,
      New card, more), and no control that's hidden or in the menu;
   A3 Ctrl+K (-showSearch:, as an app's menu item calls it): the search
      field has the keyboard afterwards, at every width, in the bar or in
      the panel the folded search opens (closed again afterwards through
      the search button's action, not by keys);
   A4 the items moved into the more menu each have a title, and the
      header's own more button is named.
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
static BOOL Shown(NSView *v)
{
  if (v == nil || [v window] == nil) return NO;
  return ![v isHiddenOrHasHiddenAncestor];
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
static BOOL FirstResponderIs(NSView *field)
{
  NSWindow *w = [field window];
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return fr == field && ([w isKeyWindow] || [w isVisible]);
}

typedef enum { HC, HS, PL } Kind;

static void Fixture(Kind kind)
{
  const char *k = kind == HC ? "HC" : kind == HS ? "HS" : "PL";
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
  for (int wi = 0; wi < 5; wi++)
    {
      CGFloat W = widths[wi];
      if (kind == PL)
        {
          NSRect f = [w frame];
          f.size.width = W;
          [w setFrame: f display: YES];
        }
      else [bar setFrame: NSMakeRect(0, 0, W, 40)];
      Pump();
      NSView *sbtn = find(@"tr-header-search-button");
      NSMutableArray *shown = [NSMutableArray array];
      for (NSView *v in docOrder) if (Shown(v)) [shown addObject: v];
      if (Shown(sbtn)) [shown insertObject: sbtn atIndex: Shown(field) ? [shown indexOfObject: field] + 1 : MIN([shown count], (NSUInteger)(Shown(seg) ? 2 : 1))];
      printf("     %s %.0f:", k, W);
      for (NSView *v in shown) printf(" [%s \"%s\"]", [[v identifier] UTF8String], [Name(v) ?: @"(no name)" UTF8String]);
      printf("\n");

      /* A1 */
      BOOL named = YES;
      for (NSView *v in shown) if ([Name(v) length] == 0) named = NO;
      snprintf(what, sizeof what, "%s %.0f A1: every shown header control has a name", k, W);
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

      /* A2 */
      {
        NSMutableArray *controls = [NSMutableArray arrayWithArray: docOrder];
        if (sbtn) [controls addObject: sbtn];
        NSMutableArray *loop = [NSMutableArray array];
        BOOL hiddenIn = NO;
        NSView *start = body, *v = body;
        for (int i = 0; i < 128 && v != nil; i++)
          {
            NSView *c = Owning(v, controls);
            if (c != nil && [v acceptsFirstResponder])
              {
                if (!Shown(c)) hiddenIn = YES;
                else if ([loop lastObject] != c) [loop addObject: c];
              }
            v = [v nextKeyView];
            if (v == start) break;
          }
        printf("     %s %.0f A2 loop:", k, W);
        for (NSView *c in loop) printf(" %s", [[c identifier] UTF8String]);
        printf("\n");
        NSMutableArray *expect = [NSMutableArray array];
        for (NSView *c in shown) if ([c acceptsFirstResponder] || [[c subviews] count]) [expect addObject: c];
        NSCountedSet *counts = [[NSCountedSet alloc] initWithArray: loop];
        BOOL once = YES;
        for (NSView *c in expect) if ([counts countForObject: c] != 1) once = NO;
        snprintf(what, sizeof what, "%s %.0f A2: Tab reaches every shown header control exactly once", k, W);
        Expect(what, once);
        snprintf(what, sizeof what, "%s %.0f A2: ...in document order", k, W);
        Expect(what, once && [loop isEqual: expect]);
        snprintf(what, sizeof what, "%s %.0f A2: no hidden or menu-held control is in the loop", k, W);
        Expect(what, !hiddenIn);
      }

      /* A3 */
      [w makeFirstResponder: body];
      [hdr showSearch: nil];
      Pump();
      NSWindow *fw = [field window];
      printf("     %s %.0f A3: field in %s, first responder %s\n", k, W, fw == w ? "the window" : fw ? "a panel" : "no window",
             [NSStringFromClass([[fw firstResponder] class]) UTF8String]);
      snprintf(what, sizeof what, "%s %.0f A3: Ctrl+K (-showSearch:) gives the search field the keyboard", k, W);
      Expect(what, fw != nil && FirstResponderIs(field));
      if ([hdr respondsToSelector: @selector(searchShown)] && [(id)hdr searchShown]
          && [hdr respondsToSelector: @selector(tr_searchButtonPressed:)])
        [hdr performSelector: @selector(tr_searchButtonPressed:) withObject: nil];
      [w makeKeyAndOrderFront: nil];
      Pump();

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
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      NSError *pe = nil;
      [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{@"TrellisRolePack": @"a11y"} forName: NSArgumentDomain];
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"a11y" error: &pe];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      Fixture(HC);
      Fixture(HS);
      Fixture(PL);
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf("%s\n", gFail ? "HEADERA11Y FAIL" : "HEADERA11Y OK");
    }
  return gFail ? 1 : 0;
}
