/* WIN-03 follow-up: Search chosen from the more menu once the folded
   search's button is in it (cromatic-theme's opt-in, -tr-shrink-to:
   130px). Headless, isolated: a theme header bar in a private Xvfb, no
   desktop input. Every activation here is ACTION DISPATCH only: the menu
   item's action is performed (-performActionForItemAtIndex:), text is
   inserted into the field editor (-insertText:) and Escape is the
   panel's -cancelOperation:. No mouse or key events are synthesized, so
   nothing here shows that a real click or key press reaches these
   paths. Cases, each printing the panel's and the window's frames:
   1. the built-in more menu, title and primary present: Search opens the
      panel; it's visible, inside the screen's visible frame, and its
      first responder is the field's editor (typing reaches the field);
      the primary stays in the bar; -cancelOperation: closes it;
      widening to the natural width puts the field back in the bar,
      its text kept, the search button hidden;
   2. widening while the panel is open closes it and puts the field back;
   3. an end-group kind="menu" icon="more" hosts the overflow: its menu's
      Search opens the panel the same way;
   4. no slot="title" item: the same, from the built-in more menu.
   5. reopened without widening (the field still in the closed panel);
   6. teardown while lent: the content moved out of its window with the
      panel closed, put in another window, Search there, then taken out
      with the panel open;
   7. a window off the screen's right, then left edge: the panel held at
      that edge of the screen's visible frame.
   9. the toolbar path (header-search="button"): the panel opened three
      times, its size steady;
   8. the visible search button, without and with the opt-in: open,
      close, open again, widen with it open.
   In every open: the panel under the visible more control (not the
   hidden search button's last spot), and -items keeping the real
   field's wrap (a TRBoxView) at the same count.
   The bar sits at the window frame view's top edge, as a theme's title
   bar puts it. The panel is looked up among the bar window's child
   windows. Printed for each: the panel's, window's, bar's, more
   control's and hidden search button's screen rects, whether the panel
   is a child, visible and key, and where the field is. Asserted besides:
   the panel within the window's horizontal extent and not above the
   bar's top. Prints HEADERSEARCHMENU OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0, gEdges = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v
{
  printf("     (hook) -setGSThemeTitlebarHeaderView: window %p, bar %p\n", (__bridge void *)self, (__bridge void *)v);
  self.headerView = v;
  return YES;
}
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface NSView (HeaderBarTheme)
- (NSSize)naturalSize;
- (NSSize)minimumSizeKeepingPrimaries;
- (NSMenu *)trellisOverflowMenu;
- (NSArray<NSView *> *)items;
- (NSArray *)trellisAuxiliaryViews;   /* TRWindowHeader's, not in a public header */
@end

static NSView *FindIn(NSView *root, NSString *ident)
{
  for (NSView *s in [root subviews])
    {
      if ([[s identifier] isEqual: ident]) return s;
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}
static BOOL Shown(NSView *v, NSView *bar)
{
  if (v == nil || ![v isDescendantOf: bar]) return NO;
  for (NSView *a = v; a != nil && a != bar; a = [a superview]) if ([a isHidden]) return NO;
  return YES;
}

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

static NSDictionary *gArgs;
static NSMutableArray *gWindows;

static NSString *gSearchMode = @"auto";
static void UsePack(NSString *kinds)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [gArgs mutableCopy] ?: [NSMutableDictionary dictionary];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  if (kinds == nil) { [ud setVolatileDomain: vol forName: NSArgumentDomain]; return; }
  vol[@"TrellisRolePack"] = @"searchmenu";
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\" header-search=\"%@\">%@</components>", (long)TRRolesVersion, gSearchMode, kinds] name: @"searchmenu" error: &pe];
  if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
}

static NSString *Doc(BOOL title, BOOL host)
{
  return [NSString stringWithFormat:
    @"<column><window-header title=\"Agents\">%@"
    @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
    @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
    @"<button id=\"needB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>"
    @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>%@"
    @"</window-header></column>",
    title ? @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline for the quarterly review<item>Rename</item></button>" : @"",
    host ? @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item>Settings</item></button>" : @""];
}

static BarWindow *gLast;
static NSView *Place(NSView *root, NSRect content);
static NSView *Bar(NSString *doc)
{
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"searchmenu.trellis" error: NULL]
                                  owner: nil options: nil error: &e];
  if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  return Place(root, NSMakeRect(100, 100, 1000, 300));
}
/* root as the content of a new theme-bar window at content rect r. */
static NSView *Place(NSView *root, NSRect r)
{
  BarWindow *w = [[BarWindow alloc] initWithContentRect: r styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  NSView *bar = w.headerView;
  NSView *frameView = [[w contentView] superview];
  if (bar) [frameView addSubview: bar];
  /* At the frame view's top edge, as a theme's title bar puts it, and kept
     there (MenuWidth sets only its width). */
  [bar setAutoresizingMask: NSViewMinYMargin];
  [w makeKeyAndOrderFront: nil];
  Turn();
  [gWindows addObject: w];
  gLast = w;
  return bar;
}

/* The widest width at which the field has folded and its button is in the menu. */
static CGFloat MenuWidth(NSView *bar)
{
  NSView *field = FindIn(bar, @"goF"), *sbtn = FindIn(bar, @"tr-header-search-button");
  for (CGFloat W = [bar naturalSize].width; W >= [bar minimumSizeKeepingPrimaries].width; W -= 2)
    {
      [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, W, 40)];
      if (!Shown(field, bar) && !Shown(sbtn, bar)) return W;
    }
  return 0;
}

/* This header's panel: a TRHeaderSearchPanel that's a child of the bar's
   window, else (not a child) any visible one, reported as such. */
static NSWindow *Panel(NSWindow *parent)
{
  for (NSWindow *w in [parent childWindows])
    if ([NSStringFromClass([w class]) isEqual: @"TRHeaderSearchPanel"]) return w;
  for (NSWindow *w in [NSApp windows])
    if ([NSStringFromClass([w class]) isEqual: @"TRHeaderSearchPanel"] && [w isVisible])
      { printf("     (a visible panel that isn't a child of the window)\n"); return w; }
  return nil;
}
static NSRect OnScreen(NSView *v)
{
  if (v == nil || [v window] == nil) return NSZeroRect;
  return [[v window] convertRectToScreen: [v convertRect: [v bounds] toView: nil]];
}

static NSInteger IndexOf(NSMenu *m, NSString *title)
{
  for (NSInteger i = 0; i < [m numberOfItems]; i++)
    if ([[[m itemAtIndex: i] title] isEqual: title]) return i;
  return -1;
}

/* Opens Search from menu m and checks the panel; returns the panel.
   edge: the window runs off the screen (the caller checks where the
   panel went), so the window-extent and under-the-more-control checks
   are left out. */
static NSString *gText = @"";   /* the text the last open left in the field */
static int gTextN = 0;
static NSWindow *Open(NSString *tag, NSView *bar, NSMenu *m, BOOL edge, NSString *expect)
{
  NSUInteger itemsBefore = [[bar items] count];
  NSButton *sbtn = (NSButton *)FindIn(bar, @"tr-header-search-button");
  if (m == nil)   /* the visible search button */
    {
      Expect([NSString stringWithFormat: @"%@: the search button is shown", tag], Shown(sbtn, bar));
      [sbtn performClick: nil];
    }
  else
    {
      NSInteger i = IndexOf(m, @"Search");
      Expect([NSString stringWithFormat: @"%@: the menu has Search", tag], i >= 0);
      if (i < 0) return nil;
      [m performActionForItemAtIndex: i];
    }
  Turn();
  NSWindow *p = Panel([bar window]);
  NSTextField *field = (NSTextField *)FindIn([p contentView], @"goF");
  NSTextField *barField = (NSTextField *)FindIn(bar, @"goF");
  NSRect pf = [p frame], wf = [[bar window] frame];
  NSScreen *scr = [[bar window] screen] ?: [NSScreen mainScreen];
  NSRect vis = [scr visibleFrame];
  NSView *more = m == nil ? sbtn : (FindIn(bar, @"tr-header-overflow") ?: FindIn(bar, @"moreM"));
  printf("     %s: panel %s (child of the window %d, visible %d, key %d), window %s (key %d), screen visible %s\n", [tag UTF8String],
         [NSStringFromRect(pf) UTF8String], p != nil && [[[bar window] childWindows] containsObject: p], [p isVisible], [p isKeyWindow],
         [NSStringFromRect(wf) UTF8String], [[bar window] isKeyWindow], [NSStringFromRect(vis) UTF8String]);
  printf("     %s: bar %s; more control %s; hidden search button %s; panel below the window's top by %.0f, left of the window's right by %.0f\n", [tag UTF8String],
         [NSStringFromRect(OnScreen(bar)) UTF8String], [NSStringFromRect(OnScreen(more)) UTF8String],
         [NSStringFromRect(OnScreen(FindIn(bar, @"tr-header-search-button"))) UTF8String], NSMaxY(wf) - NSMaxY(pf), NSMaxX(wf) - NSMaxX(pf));
  printf("     %s: field in the panel %d, still in the bar %d\n", [tag UTF8String], field != nil, barField != nil);
  Expect([NSString stringWithFormat: @"%@: (dispatch) Search opens this window's panel", tag], p != nil && [[[bar window] childWindows] containsObject: p]);
  Expect([NSString stringWithFormat: @"%@: ...visible", tag], p != nil && [p isVisible]);
  Expect([NSString stringWithFormat: @"%@: ...holding the field", tag], field != nil);
  if (!edge)
    {
      Expect([NSString stringWithFormat: @"%@: ...inside the window's horizontal extent and below the bar's top", tag],
             p != nil && NSMinX(pf) >= NSMinX(wf) - 0.5 && NSMaxX(pf) <= NSMaxX(wf) + 0.5 && NSMaxY(pf) <= NSMaxY(OnScreen(bar)) + 0.5);
      NSRect mr = OnScreen(more);
      Expect([NSString stringWithFormat: m == nil ? @"%@: ...under the search button (overlapping it across, its top below the button's bottom)"
                                                  : @"%@: ...under the visible more control (overlapping it across, its top below the control's bottom)", tag],
             p != nil && more != nil && NSMinX(pf) <= NSMaxX(mr) + 0.5 && NSMaxX(pf) >= NSMinX(mr) - 0.5 && NSMaxY(pf) <= NSMinY(mr) + 0.5);
    }
  /* The public item list while the panel holds the field: the same
     count, the real field's wrap at its place (a TRBoxView, for a
     theme's focus ring). */
  NSView *wrap = [field superview];
  Expect([NSString stringWithFormat: @"%@: ...-items: the same count, holding the field's own wrap (a TRBoxView)", tag],
         [[bar items] count] == itemsBefore && wrap != nil && [[bar items] containsObject: wrap] && [wrap isKindOfClass: [TRBoxView class]]);
  Expect([NSString stringWithFormat: @"%@: ...inside the screen's visible frame", tag], p != nil && NSContainsRect(NSInsetRect(vis, -0.5, -0.5), pf));
  id fr = [p firstResponder];
  BOOL editor = [fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)field;
  Expect([NSString stringWithFormat: @"%@: ...its first responder is the field's editor", tag], editor);
  /* The text kept from before, checked before the selection is touched;
     then select all and replace it with a new string. */
  NSString *before = [field stringValue];
  printf("     %s: before: field \"%s\", editor \"%s\", selection {%lu, %lu}\n", [tag UTF8String], [before UTF8String],
         editor ? [[(NSText *)fr string] UTF8String] : "-", editor ? (unsigned long)[(NSText *)fr selectedRange].location : 0UL,
         editor ? (unsigned long)[(NSText *)fr selectedRange].length : 0UL);
  Expect([NSString stringWithFormat: @"%@: ...the field keeps the text it had (\"%@\")", tag, expect], [before isEqual: expect]);
  NSString *now = [NSString stringWithFormat: @"query %d", ++gTextN];
  if (editor)
    {
      [(NSText *)fr selectAll: nil];
      [(NSText *)fr insertText: now];
      Turn();
    }
  printf("     %s: after: field \"%s\", editor \"%s\"\n", [tag UTF8String], [[field stringValue] UTF8String], editor ? [[(NSText *)fr string] UTF8String] : "-");
  Expect([NSString stringWithFormat: @"%@: ...(dispatch) select all and insert: the field holds \"%@\"", tag, now], editor && [[field stringValue] isEqual: now]);
  gText = now;
  Expect([NSString stringWithFormat: @"%@: ...the primary stays in the bar", tag], Shown(FindIn(bar, @"newB"), bar));
  return p;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];
      gWindows = [NSMutableArray array];
      UsePack(@"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");

      /* 1. Built-in menu, title and primary. */
      {
        NSView *bar = Bar(Doc(YES, NO));
        CGFloat natural = [bar naturalSize].width, W = MenuWidth(bar);
        printf("     1: natural %.0f, search button in the menu from %.0f\n", natural, W);
        Expect(@"1: a width with the search button in the menu", W > 0);
        NSWindow *p = W > 0 ? Open(@"1", bar, [bar trellisOverflowMenu], NO, @"") : nil;
        [(id)p cancelOperation: nil];
        Turn();
        Expect(@"1: (dispatch) -cancelOperation: closes the panel", p != nil && ![p isVisible]);
        [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
        Turn();
        NSTextField *field = (NSTextField *)FindIn(bar, @"goF");
        Expect([NSString stringWithFormat: @"1: widened: the field back in the bar, its text (\"%@\") kept, the search button hidden", gText],
               Shown(field, bar) && [[field stringValue] isEqual: gText] && !Shown(FindIn(bar, @"tr-header-search-button"), bar));
        /* Again after the round trip. */
        if (MenuWidth(bar) > 0)
          {
            NSWindow *p2 = Open(@"1 again", bar, [bar trellisOverflowMenu], NO, gText);
            [(id)p2 cancelOperation: nil];
            Turn();
          }
        [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
      }

      /* 2. Widening while the panel is open. */
      {
        NSView *bar = Bar(Doc(YES, NO));
        CGFloat natural = [bar naturalSize].width;
        NSWindow *p = MenuWidth(bar) > 0 ? Open(@"2", bar, [bar trellisOverflowMenu], NO, @"") : nil;
        [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
        Turn();
        Expect(@"2: widening with the panel open closes it and puts the field back in the bar",
               p != nil && ![p isVisible] && Shown(FindIn(bar, @"goF"), bar));
      }

      /* 3. The app's more menu hosts the overflow. */
      {
        NSView *bar = Bar(Doc(YES, YES));
        CGFloat natural = [bar naturalSize].width, W = MenuWidth(bar);
        NSPopUpButton *host = (NSPopUpButton *)FindIn(bar, @"moreM");
        printf("     3: natural %.0f, search button in the menu from %.0f\n", natural, W);
        Expect(@"3: no built-in more button", FindIn(bar, @"tr-header-overflow") == nil);
        NSWindow *p = W > 0 ? Open(@"3", bar, [host menu], NO, @"") : nil;
        [(id)p cancelOperation: nil];
        Turn();
        Expect(@"3: (dispatch) -cancelOperation: closes the panel", p != nil && ![p isVisible]);
        [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
        Turn();
        Expect(@"3: widened: the field back in the bar", Shown(FindIn(bar, @"goF"), bar));
      }

      /* 4. No title item. */
      {
        NSView *bar = Bar(Doc(NO, NO));
        CGFloat natural = [bar naturalSize].width, W = MenuWidth(bar);
        printf("     4: natural %.0f, search button in the menu from %.0f\n", natural, W);
        Expect(@"4: a width with the search button in the menu", W > 0);
        NSWindow *p = W > 0 ? Open(@"4", bar, [bar trellisOverflowMenu], NO, @"") : nil;
        [(id)p cancelOperation: nil];
        Turn();
        [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
        Turn();
        Expect(@"4: closed, then widened: the field back in the bar", p != nil && ![p isVisible] && Shown(FindIn(bar, @"goF"), bar));
      }

      /* 5. Reopened without widening: closed, the field still in the
         hidden panel, Search again at the same width. */
      {
        NSView *bar = Bar(Doc(YES, NO));
        NSSize inBar = [[FindIn(bar, @"goF") superview] frame].size;   /* at the natural width, shown */
        CGFloat W = MenuWidth(bar);
        NSWindow *p = W > 0 ? Open(@"5", bar, [bar trellisOverflowMenu], NO, @"") : nil;
        [(id)p cancelOperation: nil];
        Turn();
        NSTextField *field = (NSTextField *)FindIn([p contentView], @"goF");
        Expect(@"5: closed: the field still in the (hidden) panel, not shown in the bar", p != nil && ![p isVisible] && field != nil && !Shown(field, bar));
        NSView *wrap = [field superview];
        NSSize panel0 = [p frame].size, wrap0 = [wrap frame].size, editor0 = NSZeroSize;
        printf("     5: first open: panel %s, wrap %s; the wrap in the bar %s\n", [NSStringFromSize(panel0) UTF8String],
               [NSStringFromSize(wrap0) UTF8String], [NSStringFromSize(inBar) UTF8String]);
        Expect(@"5: first open: the field's wrap in the panel is its size in the bar (at least 200 wide)",
               fabs(wrap0.width - MAX(200, inBar.width)) < 0.5 && fabs(wrap0.height - inBar.height) < 0.5);
        for (int cycle = 1; cycle <= 3; cycle++)
          {
            NSString *tag = [NSString stringWithFormat: @"5 reopened %d", cycle];
            NSWindow *p2 = W > 0 ? Open(tag, bar, [bar trellisOverflowMenu], NO, gText) : nil;
            id fr = [p2 firstResponder];
            NSSize ps = [p2 frame].size, ws = [wrap frame].size, es = [fr isKindOfClass: [NSView class]] ? [fr frame].size : NSZeroSize;
            if (cycle == 1) editor0 = es;
            printf("     %s: panel %s, wrap %s, editor %s\n", [tag UTF8String], [NSStringFromSize(ps) UTF8String],
                   [NSStringFromSize(ws) UTF8String], [NSStringFromSize(es) UTF8String]);
            Expect([NSString stringWithFormat: @"%@: the same panel", tag], p2 == p);
            Expect([NSString stringWithFormat: @"%@: panel and wrap the size of the first open (no shrink)", tag],
                   fabs(ps.width - panel0.width) < 0.5 && fabs(ps.height - panel0.height) < 0.5
                   && fabs(ws.width - wrap0.width) < 0.5 && fabs(ws.height - wrap0.height) < 0.5);
            Expect([NSString stringWithFormat: @"%@: the editor the size of the first reopen's", tag],
                   fabs(es.width - editor0.width) < 0.5 && fabs(es.height - editor0.height) < 0.5);
            [(id)p2 cancelOperation: nil];
            Turn();
          }
      }

      /* 6. Teardown while lent: the content moved to another window with
         the panel closed (the field still in it), reopened there, then
         taken out of every window with the panel open. */
      {
        NSView *bar = Bar(Doc(YES, NO));
        BarWindow *w = gLast;
        CGFloat W = MenuWidth(bar);
        NSUInteger nItems = [[bar items] count];
        NSWindow *p = W > 0 ? Open(@"6", bar, [bar trellisOverflowMenu], NO, @"") : nil;
        NSTextField *field = (NSTextField *)FindIn([p contentView], @"goF");
        NSView *wrap = [field superview];
        [(id)p cancelOperation: nil];
        Turn();
        NSView *root = [w contentView];
        [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        Turn();
        printf("     6: after the move out: the wrap's superview %s, the panel visible %d\n",
               [wrap superview] ? [NSStringFromClass([[wrap superview] class]) UTF8String] : "none", [p isVisible]);
        Expect(@"6: uninstalled while lent: the field's wrap left the panel", wrap != nil && [wrap window] != p && ![p isVisible]);
        printf("     6: placing the same root %p in a new window (the header installs from -viewDidMoveToWindow)\n", (__bridge void *)root);
        NSView *bar2 = Place(root, NSMakeRect(150, 150, 1000, 300));
        NSArray *items2 = [bar2 items];
        printf("     6: new window %p, its header bar %p (old bar %p), items %lu (were %lu), holds the wrap %d, the wrap's superview %p %s\n",
               (__bridge void *)gLast, (__bridge void *)bar2, (__bridge void *)bar, (unsigned long)[items2 count], (unsigned long)nItems,
               [items2 containsObject: wrap], (__bridge void *)[wrap superview], [wrap superview] ? [NSStringFromClass([[wrap superview] class]) UTF8String] : "none");
        for (NSView *v in items2)
          printf("       item %p %s%s\n", (__bridge void *)v, [NSStringFromClass([v class]) UTF8String], v == wrap ? " (the field's wrap)" : "");
        Expect(@"6: reinstalled: the new bar shows the field's own wrap, the same item count",
               bar2 != nil && [[bar2 items] containsObject: wrap] && [[bar2 items] count] == nItems && [wrap superview] == bar2);
        /* The old bar, still held here (as a theme might), resized and measured. */
        BOOL hiddenBefore = [wrap isHidden];
        [bar setFrame: NSMakeRect(0, 0, 300, 40)];
        [bar setFrame: NSMakeRect(0, 0, 1200, 40)];
        (void)[bar naturalSize];
        Turn();
        printf("     6: the old bar after a resize and a measure: items %lu, the wrap's superview %p\n",
               (unsigned long)[[bar items] count], (__bridge void *)[wrap superview]);
        Expect(@"6: the retained old bar, resized and measured, has no items and leaves the wrap (and its hidden state) to the new bar",
               [[bar items] count] == 0 && [wrap superview] == bar2 && [wrap isHidden] == hiddenBefore);
        NSWindow *p2 = MenuWidth(bar2) > 0 ? Open(@"6 reinstalled", bar2, [bar2 trellisOverflowMenu], NO, gText) : nil;
        Expect(@"6: reinstalled: Search opens a panel of the new window holding the field",
               p2 != nil && [[gLast childWindows] containsObject: p2] && [field window] == p2);
        [gLast setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        Turn();
        Expect(@"6: uninstalled with the panel open: it closes and the field's wrap leaves it", p2 != nil && ![p2 isVisible] && [wrap window] != p2);
      }

      /* 8. The visible search button (no menu), without and with the
         opt-in: open, close, open again, widen. */
      for (int opt = 0; opt < 2; opt++)
        {
          UsePack(opt ? @"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>" : @"");
          NSView *bar = Bar(Doc(YES, NO));
          NSView *field = FindIn(bar, @"goF"), *sb = FindIn(bar, @"tr-header-search-button");
          CGFloat natural = [bar naturalSize].width, W = 0;
          for (CGFloat x = natural; x >= [bar minimumSizeKeepingPrimaries].width && W == 0; x -= 2)
            {
              [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, x, 40)];
              if (!Shown(field, bar) && Shown(sb, bar)) W = x;
            }
          NSString *tag = opt ? @"8 button, opt-in" : @"8 button";
          printf("     %s: natural %.0f, the search button shown from %.0f\n", [tag UTF8String], natural, W);
          Expect([NSString stringWithFormat: @"%@: a width with the search button shown", tag], W > 0);
          NSWindow *p = W > 0 ? Open(tag, bar, nil, NO, @"") : nil;
          [(id)p cancelOperation: nil];
          Turn();
          Expect([NSString stringWithFormat: @"%@: (dispatch) -cancelOperation: closes the panel", tag], p != nil && ![p isVisible]);
          NSWindow *p2 = W > 0 ? Open([tag stringByAppendingString: @" again"], bar, nil, NO, gText) : nil;
          [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, natural, 40)];
          Turn();
          Expect([NSString stringWithFormat: @"%@: widened with it open: closed, the field back in the bar", tag],
                 p2 != nil && ![p2 isVisible] && Shown(FindIn(bar, @"goF"), bar));
        }
      UsePack(@"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");

      /* 7. A window running off the screen's right, then left edge: the
         panel stays on the screen. */
      for (int side = 0; side < 2; side++)
        {
          NSRect vis = [[NSScreen mainScreen] visibleFrame];
          NSRect r = side == 0 ? NSMakeRect(NSMaxX(vis) - 200, 100, 1000, 300) : NSMakeRect(NSMinX(vis) - 800, 100, 1000, 300);
          NSError *e = nil;
          NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(YES, NO) name: @"searchmenu.trellis" error: NULL]
                                          owner: nil options: nil error: &e];
          NSView *bar = Place(root, r);
          NSString *tag = side == 0 ? @"7 right" : @"7 left";
          NSWindow *p = MenuWidth(bar) > 0 ? Open(tag, bar, [bar trellisOverflowMenu], YES, @"") : nil;
          NSRect pf = [p frame], mr = OnScreen(FindIn(bar, @"tr-header-overflow"));
          printf("     %s: window %s, more control %s, panel %s\n", [tag UTF8String], [NSStringFromRect([[bar window] frame]) UTF8String],
                 [NSStringFromRect(mr) UTF8String], [NSStringFromRect(pf) UTF8String]);
          BOOL past = side == 0 ? NSMinX(mr) + NSWidth(pf) > NSMaxX(vis) : NSMinX(mr) < NSMinX(vis);
          Expect([NSString stringWithFormat: @"%@: the panel is inside the screen's visible frame", tag], p != nil && NSContainsRect(NSInsetRect(vis, -0.5, -0.5), pf));
          if (past)
            {
              gEdges++;
              Expect([NSString stringWithFormat: @"%@: the panel is held at that edge", tag],
                     p != nil && (side == 0 ? fabs(NSMaxX(pf) - NSMaxX(vis)) < 0.5 : fabs(NSMinX(pf) - NSMinX(vis)) < 0.5));
            }
          else
            printf("UNSUPPORTED %s: the window was kept on the screen (asked for %s, got %s); the edge is not exercised\n", [tag UTF8String],
                   [NSStringFromRect(r) UTF8String], [NSStringFromRect([[bar window] frame]) UTF8String]);
          [(id)p cancelOperation: nil];
          Turn();
        }

      /* 9. The toolbar path (header-search="button", no theme bar): the
         search button's panel, opened three times. */
      {
        gSearchMode = @"button";
        UsePack(@"");
        NSError *e = nil;
        NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(YES, NO) name: @"searchmenu.trellis" error: NULL]
                                        owner: nil options: nil error: &e];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1000, 300) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: root];
        [w makeKeyAndOrderFront: nil];
        Turn();
        [gWindows addObject: w];
        id header = nil;
        NSMutableArray *todo = [NSMutableArray arrayWithObject: root];
        while ([todo count] && header == nil)
          {
            NSView *v = [todo lastObject];
            [todo removeLastObject];
            if ([NSStringFromClass([v class]) isEqual: @"TRWindowHeader"]) header = v;
            [todo addObjectsFromArray: [v subviews]];
          }
        NSButton *sb = nil;
        for (NSView *item in [header trellisAuxiliaryViews])
          {
            NSView *f = [[item identifier] isEqual: @"tr-header-search-button"] ? item : FindIn(item, @"tr-header-search-button");
            if ([f isKindOfClass: [NSButton class]]) sb = (NSButton *)f;
          }
        printf("     9: toolbar %p, header %p, search button %p in a window %d\n", (__bridge void *)[w toolbar], (__bridge void *)header,
               (__bridge void *)sb, [sb window] != nil);
        Expect(@"9: the toolbar header has its search button", header != nil && sb != nil);
        NSSize panel0 = NSZeroSize, wrap0 = NSZeroSize;
        NSWindow *p0 = nil;
        for (int cycle = 0; cycle < 3 && sb != nil; cycle++)
          {
            [sb performClick: nil];
            Turn();
            NSWindow *p = nil;
            for (NSWindow *c in [w childWindows]) if ([NSStringFromClass([c class]) isEqual: @"TRHeaderSearchPanel"]) p = c;
            NSTextField *field = (NSTextField *)FindIn([p contentView], @"goF");
            NSSize ps = [p frame].size, ws = [[field superview] frame].size;
            id fr = [p firstResponder];
            printf("     9 open %d: panel %s %s, wrap %s, first responder %s\n", cycle + 1, [NSStringFromRect([p frame]) UTF8String],
                   [p isVisible] ? "visible" : "hidden", [NSStringFromSize(ws) UTF8String], fr ? [NSStringFromClass([fr class]) UTF8String] : "nil");
            if (cycle == 0) { panel0 = ps; wrap0 = ws; p0 = p; }
            Expect([NSString stringWithFormat: @"9 open %d: (dispatch) the panel is open holding the field, its editor first responder", cycle + 1],
                   p != nil && [p isVisible] && field != nil && [fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)field);
            Expect([NSString stringWithFormat: @"9 open %d: the same panel, panel and wrap the size of the first open", cycle + 1],
                   p == p0 && fabs(ps.width - panel0.width) < 0.5 && fabs(ps.height - panel0.height) < 0.5
                   && fabs(ws.width - wrap0.width) < 0.5 && fabs(ws.height - wrap0.height) < 0.5);
            Expect([NSString stringWithFormat: @"9 open %d: on the screen", cycle + 1],
                   p != nil && NSContainsRect(NSInsetRect([[NSScreen mainScreen] visibleFrame], -0.5, -0.5), [p frame]));
            [(id)p cancelOperation: nil];
            Turn();
          }
        gSearchMode = @"auto";
      }

      for (NSWindow *w in gWindows) [w close];
      UsePack(nil);
    }
  printf("     screen edges exercised: %d of 2\n", gEdges);
  printf(gFail ? "HEADERSEARCHMENU FAIL\n" : "HEADERSEARCHMENU OK\n");
  return gFail ? 1 : 0;
}
