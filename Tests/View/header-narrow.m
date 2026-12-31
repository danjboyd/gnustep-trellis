/* aimanager-next's header narrowed in a theme's header bar down to 420 pt
   (Daniel's narrow form at ~600, cromatic-theme's Cromatica zone), in this
   order, each step only when needed:
     1. the center search becomes its button (header-search="auto");
     2. the primary goes icon-only;
     3. the slot="title" item truncates, down to 90 pt, its full text the
        tooltip;
     4. a start-group view-switcher goes into the overflow: checked items
        as a group; choosing one sets selectedSegment and sends its action;
     5. last, where even that doesn't fit (Cromatica leaves 42 pt at 420):
        the search button, then the primary, go in too, first in the menu;
        only the title item and the more menu stay;
     6. the end group's kind="menu" icon="more" hosts the overflow: its
        items at the top of that menu, then a separator; no second more
        button.
   Wide again, all of it undone. Prints HEADERNARROW OK. */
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
  if (!ok) gFail = 1;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface NSView (HeaderBarTheme)
- (NSArray<NSView *> *)items;
- (NSArray<NSValue *> *)controlRects;
- (NSArray<NSString *> *)itemKinds;
- (NSSize)naturalSize;
- (NSSize)minimumSize;
- (NSSize)compactSize;
@end

@interface Owner : NSObject
@property (nonatomic) int views, renames, settings, made;
@property (nonatomic) NSInteger lastSegment;
@property (nonatomic, weak) id lastSender;
@end
@implementation Owner
- (void)switchView:(NSSegmentedControl *)s { self.views++; self.lastSegment = [s selectedSegment]; self.lastSender = s; }
- (void)rename:(id)s { self.renames++; }
- (void)openSettings:(id)s { self.settings++; }
- (void)newCard:(id)s { self.made++; }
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
static BOOL Fits(NSView *bar, CGFloat W)
{
  NSArray *rects = [bar controlRects];
  for (NSUInteger i = 0; i < [rects count]; i++)
    {
      NSRect a = [rects[i] rectValue];
      if (NSMinX(a) < -0.5 || NSMaxX(a) > W + 0.5) return NO;
      for (NSUInteger j = i + 1; j < [rects count]; j++)
        if (NSIntersectsRect(NSInsetRect(a, 0.5, 0), [rects[j] rectValue])) return NO;
    }
  return YES;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *pe = nil;
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{@"TrellisRolePack": @"narrow"} forName: NSArgumentDomain];
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"narrow" error: &pe];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      Owner *o = [Owner new];
      NSError *e = nil;
      NSString *longName = @"Hearing data pipeline for the quarterly review";
      NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: [NSString stringWithFormat:
        @"<column><window-header title=\"Agents\">"
        @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">%@<item action=\"rename:\">Rename</item></button>"
        @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\" action=\"switchView:\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
        @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
        @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
        @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item action=\"openSettings:\">Settings</item></button>"
        @"</window-header></column>", longName] name: @"next.trellis" error: NULL] owner: o options: nil error: &e];
      if (root == nil) { printf("FAIL load: %s\nHEADERNARROW FAIL\n", [[e localizedDescription] UTF8String]); return 1; }
      BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 200) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      NSView *bar = w.headerView;
      if (bar) [[[w contentView] superview] addSubview: bar];
      NSPopUpButton *title = (NSPopUpButton *)FindIn(bar, @"titleM"), *more = (NSPopUpButton *)FindIn(bar, @"moreM");
      NSSegmentedControl *seg = (NSSegmentedControl *)FindIn(bar, @"viewS");
      NSButton *nb = (NSButton *)FindIn(bar, @"newB");
      NSView *field = FindIn(bar, @"goF"), *sbtn = FindIn(bar, @"tr-header-search-button");

      CGFloat natural = [bar naturalSize].width, minW = [bar minimumSize].width;
      [bar setFrame: NSMakeRect(0, 0, natural + 10, 40)];
      CGFloat titleW = NSWidth([title frame]);
      NSInteger moreItems = [[more menu] numberOfItems];
      printf("     natural %.0f, minimum %.0f, title %.0f wide, more menu %ld items\n", natural, minW, titleW, (long)moreItems);
      Expect("wide: everything in the bar, at full size", Shown(field, bar) && Shown(seg, bar) && [nb imagePosition] != NSImageOnly && titleW > 150);
      Expect("an end-group more menu: no second more button", FindIn(bar, @"tr-header-overflow") == nil && ![[bar itemKinds] containsObject: @"overflow"]);
      Expect("minimumSize fits 420 pt", minW <= 420);
      Expect("the main menu (kind=menu icon=more) is outermost, after the primary (GNOME, WinUI)",
             NSMinX([[more superview] frame]) > NSMinX([[nb superview] frame]) && [[[bar items] lastObject] isEqual: [more superview]]);

      /* -compactSize: the cheap steps only (cromatic-theme caps a title it
         draws itself against it). Not dependent on the current width. */
      CGFloat compact = [bar compactSize].width;
      [bar setFrame: NSMakeRect(0, 0, 500, 40)];
      CGFloat compact2 = [bar compactSize].width;
      printf("     compact %.0f (at 500: %.0f)\n", compact, compact2);
      Expect("-compactSize is between the minimum and the natural width, the same whatever the bar's width",
             compact > minW && compact < natural && fabs(compact - compact2) < 0.5);
      [bar setFrame: NSMakeRect(0, 0, compact + 1, 40)];
      Expect("...at that width: the search a button, the primary icon-only, the switcher and the whole title still in the bar",
             !Shown(field, bar) && Shown(sbtn, bar) && [nb imagePosition] == NSImageOnly && Shown(seg, bar)
             && fabs(NSWidth([title frame]) - titleW) < 1 && Fits(bar, compact + 1));
      [bar setFrame: NSMakeRect(0, 0, natural + 10, 40)];

      /* Step by step. */
      NSUInteger steps = 0;
      BOOL order = YES, sawField = YES, sawIcon = NO, sawShort = NO, sawSwitch = NO;
      CGFloat switchW = 0;   /* a width with the switcher in the menu, the search button still in the bar */
      for (CGFloat W = natural; W >= minW; W -= 10)
        {
          [bar setFrame: NSMakeRect(0, 0, W, 40)];
          BOOL fieldGone = !Shown(field, bar), icon = [nb imagePosition] == NSImageOnly;
          BOOL shortT = NSWidth([title frame]) < titleW - 1, switched = !Shown(seg, bar);
          if (icon && !fieldGone) { printf("     %.0f: icon-only before the field went\n", W); order = NO; }
          if (shortT && !icon) { printf("     %.0f: title short before icon-only\n", W); order = NO; }
          /* The switcher goes only once the title has had to shorten (the
             room it frees then goes back to the title). */
          if (switched && !sawShort) { printf("     %.0f: switcher moved before the title shortened\n", W); order = NO; }
          if (!Fits(bar, W)) { printf("     overlap at %.0f\n", W); order = NO; }
          /* The field gone: its button in the bar, until the last step. */
          if (fieldGone && !Shown(sbtn, bar) && !switched) { printf("     %.0f: no search button before the last step\n", W); sawField = NO; }
          if (switched && Shown(sbtn, bar) && Shown(nb, bar)) switchW = W;
          if (!Shown(nb, bar) && Shown(sbtn, bar)) { printf("     %.0f: the primary went before the search button\n", W); order = NO; }
          sawIcon |= icon; sawShort |= shortT; sawSwitch |= switched;
          steps++;
        }
      Expect("narrowing 10 pt at a time to the minimum: field, then icon-only, then a shorter title, then the switcher; never an overlap",
             order && sawField && sawIcon && sawShort && sawSwitch);

      [bar setFrame: NSMakeRect(0, 0, 420, 40)];
      Expect("420 pt fits, the title and primary in the bar, the title truncated with its tooltip",
             Fits(bar, 420) && Shown(title, bar) && Shown(nb, bar) && NSWidth([title frame]) < titleW - 1 && [[title toolTip] isEqual: longName]);
      [bar setFrame: NSMakeRect(0, 0, switchW, 40)];
      printf("     at %.0f: title %.0f wide, tooltip \"%s\", switcher shown %d, more menu %ld items\n", switchW, NSWidth([title frame]),
             [[title toolTip] UTF8String], Shown(seg, bar), (long)[[more menu] numberOfItems]);
      Expect("switcher in the menu: the title at 90 or more, its full text the tooltip", NSWidth([title frame]) >= 89.5 && [[title toolTip] isEqual: longName]);
      Expect("...the title still in the bar", Shown(title, bar));
      NSMenu *m = [more menu];
      NSInteger first = [more pullsDown] ? 1 : 0;
      NSMenuItem *t0 = [m numberOfItems] > first ? [m itemAtIndex: first] : nil, *t1 = [m numberOfItems] > first + 1 ? [m itemAtIndex: first + 1] : nil;
      NSMenuItem *sep = [m numberOfItems] > first + 2 ? [m itemAtIndex: first + 2] : nil;
      Expect("...the switcher's items at the top of the more menu (Table, Build), then a separator, then Settings",
             [[t0 title] isEqual: @"Table"] && [[t1 title] isEqual: @"Build"] && [sep isSeparatorItem]
             && [[[m itemAtIndex: [m numberOfItems] - 1] title] isEqual: @"Settings"]);
      Expect("...checked as the switcher is", [t0 state] == ([seg selectedSegment] == 0 ? NSOnState : NSOffState)
             && [t1 state] == ([seg selectedSegment] == 1 ? NSOnState : NSOffState));
      if (t1) [NSApp sendAction: [t1 action] to: [t1 target] from: t1];
      Expect("choosing Build: selectedSegment 1, the switcher's action with the switcher as sender",
             o.views == 1 && o.lastSegment == 1 && o.lastSender == seg && [seg selectedSegment] == 1);

      /* The last step (aimanager-next, Cromatica's 42 pt at 420): the
         search button, then the primary, go into the menu too, first in it. */
      CGFloat minAll = [bar minimumSize].width;
      [bar setFrame: NSMakeRect(0, 0, minAll + 1, 40)];
      printf("     at %.0f: search button %d, primary %d; menu:", minAll + 1, Shown(sbtn, bar), Shown(nb, bar));
      for (NSMenuItem *it in [m itemArray]) printf(" [%s]", [[it title] UTF8String]);
      printf("\n");
      NSInteger f0 = [more pullsDown] ? 1 : 0;
      Expect("at the minimum: only the title and the more menu in the bar; New card and Search first in the menu",
             !Shown(nb, bar) && !Shown(sbtn, bar) && Shown(title, bar) && Shown(more, bar)
             && [[[m itemAtIndex: f0] title] isEqual: @"New card"] && [[[m itemAtIndex: f0 + 1] title] isEqual: @"Search"]);
      NSMenuItem *ni = [m itemAtIndex: f0];
      [NSApp sendAction: [ni action] to: [ni target] from: ni];
      Expect("...choosing New card sends its action", o.made == 1);
      [nb setEnabled: NO];
      [bar setFrame: NSMakeRect(0, 0, minAll + 2, 40)];
      Expect("...greyed when the button is", ![[m itemAtIndex: f0] isEnabled]);
      [nb setEnabled: YES];
      Expect("-minimumSize: the title at 90 and the more button", Fits(bar, minAll + 2) && minAll < 200);

      /* The measures are kept per layout (cromatic-theme asks them while
         drawing): asking again touches no item; a theme hiding the title
         item it draws itself is seen. */
      [bar setFrame: NSMakeRect(0, 0, 300, 40)];
      [bar naturalSize];
      __block int changes = 0;
      id obs = [[NSNotificationCenter defaultCenter] addObserverForName: NSViewFrameDidChangeNotification object: nil queue: nil
                                                             usingBlock: ^(NSNotification *n) { if ([[n object] isDescendantOf: bar]) changes++; }];
      NSString *before = [[bar controlRects] description];
      for (int i = 0; i < 3; i++) { [bar naturalSize]; [bar compactSize]; [bar minimumSize]; }
      [[NSNotificationCenter defaultCenter] removeObserver: obs];
      Expect("asking the measures again moves or resizes nothing", changes == 0 && [[[bar controlRects] description] isEqual: before]);
      [[title superview] setHidden: YES];
      CGFloat nHidden = [bar naturalSize].width, cHidden = [bar compactSize].width;
      [[title superview] setHidden: NO];
      printf("     title hidden: natural %.0f, compact %.0f (shown: %.0f, %.0f)\n", nHidden, cHidden, natural, compact);
      Expect("...a hidden title item is left out of them, and counted again when shown",
             nHidden < natural - 80 && cHidden < compact - 80 && fabs([bar naturalSize].width - natural) < 0.5);

      [bar setFrame: NSMakeRect(0, 0, natural + 10, 40)];
      printf("     wide again: field %d seg %d icon %d title %.0f (was %.0f) menu %ld (was %ld)\n", Shown(field, bar), Shown(seg, bar),
             [nb imagePosition] == NSImageOnly, NSWidth([title frame]), titleW, (long)[[more menu] numberOfItems], (long)moreItems);
      Expect("wide again: all undone, the more menu as it was", Shown(field, bar) && Shown(seg, bar) && [nb imagePosition] != NSImageOnly
             && fabs(NSWidth([title frame]) - titleW) < 1 && [[more menu] numberOfItems] == moreItems);
      [w close];
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf("%s\n", gFail ? "HEADERNARROW FAIL" : "HEADERNARROW OK");
    }
  return gFail ? 1 : 0;
}
