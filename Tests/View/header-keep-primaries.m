/* -minimumSizeKeepingPrimaries (cromatic-theme #8789861): the narrowest
   header bar width at which the primaries are still in the bar
   (icon-only), everything else that can go being in the more menu and
   the title item at 90 pt. -minimumSize is unchanged (header-narrow.m).
   Headless, in a theme's header bar (-setGSThemeTitlebarHeaderView:),
   header-search="auto". Checked:
   1. built-in overflow, one primary: keep > minimum; at exactly keep the
      primary is shown icon-only, the more button shown, nothing overlaps;
      1 pt narrower the primary is in the menu (the boundary is exact);
   2. two primaries: at keep both shown; 1 pt narrower one goes;
   3. no primary: keep == minimum;
   4. only a primary can overflow: at keep no more button, the primary shown;
   5. an end-group kind="menu" icon="more" hosts the overflow: no built-in
      more button; at keep the primary shown and the host menu holds the
      overflowed items;
   6. a hidden item (the theme hides the title item it draws): keep is
      measured again (narrower), and back when shown;
   7. measuring changes nothing: at several widths, with a fresh measure
      forced (the title item hidden, then shown: the measures' key), the
      bar's items, their frames, shown/hidden state and the primaries'
      image positions are the same before and after, and repeated calls
      return the same width.
   Prints HEADERKEEP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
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
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface NSView (HeaderBarTheme)
- (NSArray<NSView *> *)items;
- (NSArray<NSValue *> *)controlRects;
- (NSSize)naturalSize;
- (NSSize)minimumSize;
- (NSSize)compactSize;
- (NSSize)minimumSizeKeepingPrimaries;
- (NSMenu *)trellisOverflowMenu;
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

static NSMutableArray *gWindows;

/* A header with the given items; returns its bar. */
static NSView *Bar(NSString *items)
{
  NSError *e = nil;
  NSString *m = [NSString stringWithFormat: @"<column><window-header title=\"Agents\">%@</window-header></column>", items];
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"keep.trellis" error: NULL]
                                  owner: nil options: nil error: &e];
  if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 200) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  NSView *bar = w.headerView;
  if (bar) [[[w contentView] superview] addSubview: bar];
  [gWindows addObject: w];
  return bar;
}

static NSString *const kTitle = @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline for the quarterly review<item>Rename</item></button>";
static NSString *const kSwitch = @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>";
static NSString *const kSearch = @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>";
static NSString *const kEndB = @"<button id=\"needB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>";
static NSString *const kPrim1 = @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>";
static NSString *const kPrim2 = @"<button id=\"runB\" no-outlet=\"yes\" kind=\"primary\" icon=\"pencil\">Run all</button>";
static NSString *const kHost = @"<button id=\"moreM\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" slot=\"end\"><item>Settings</item></button>";

static void Sizes(NSView *bar, NSString *tag)
{
  printf("     %s: natural %.0f, compact %.0f, keep %.0f, minimum %.0f\n", [tag UTF8String],
         [bar naturalSize].width, [bar compactSize].width, [bar minimumSizeKeepingPrimaries].width, [bar minimumSize].width);
}

static BOOL IconOnly(NSView *bar, NSString *ident)
{
  NSButton *b = (NSButton *)FindIn(bar, ident);
  return [b isKindOfClass: [NSButton class]] && [b imagePosition] == NSImageOnly;
}

/* The bar's state: each item's frame and shown flag, the primaries' image positions. */
static NSString *Snapshot(NSView *bar)
{
  NSMutableString *s = [NSMutableString string];
  for (NSView *v in [bar subviews])
    [s appendFormat: @"%@ %d; ", NSStringFromRect([v frame]), [v isHidden]];
  for (NSString *i in @[ @"newB", @"runB" ])
    {
      NSButton *b = (NSButton *)FindIn(bar, i);
      if (b) [s appendFormat: @"%@ %ld; ", i, (long)[b imagePosition]];
    }
  return s;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWindows = [NSMutableArray array];
      NSError *pe = nil;
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{@"TrellisRolePack": @"keep"} forName: NSArgumentDomain];
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"keep" error: &pe];
      if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];

      /* 1. Built-in overflow, one primary. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB, kPrim1 ] componentsJoinedByString: @""]);
        Sizes(bar, @"1");
        CGFloat keep = [bar minimumSizeKeepingPrimaries].width, minW = [bar minimumSize].width;
        Expect(@"1: keep is wider than the minimum and no wider than compact", keep > minW + 0.5 && keep <= [bar compactSize].width + 0.5);
        [bar setFrame: NSMakeRect(0, 0, keep, 40)];
        NSView *nb = FindIn(bar, @"newB"), *ov = FindIn(bar, @"tr-header-overflow");
        Expect(@"1: at exactly keep the primary is in the bar, icon-only", Shown(nb, bar) && IconOnly(bar, @"newB"));
        Expect(@"1: ...the more button is shown, nothing overlaps", Shown(ov, bar) && Fits(bar, keep));
        Expect(@"1: ...the switcher and the plain button are in the menu", !Shown(FindIn(bar, @"viewS"), bar) && !Shown(FindIn(bar, @"needB"), bar));
        [bar setFrame: NSMakeRect(0, 0, keep - 1, 40)];
        Expect(@"1: 1 pt narrower the primary is in the menu", !Shown(nb, bar) && Shown(ov, bar));
        [bar setFrame: NSMakeRect(0, 0, keep, 40)];
        Expect(@"1: back at keep, the primary is back", Shown(nb, bar));
      }

      /* 2. Two primaries. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB, kPrim1, kPrim2 ] componentsJoinedByString: @""]);
        Sizes(bar, @"2");
        CGFloat keep = [bar minimumSizeKeepingPrimaries].width;
        [bar setFrame: NSMakeRect(0, 0, keep, 40)];
        Expect(@"2: at keep both primaries are in the bar", Shown(FindIn(bar, @"newB"), bar) && Shown(FindIn(bar, @"runB"), bar));
        Expect(@"2: ...both icon-only", IconOnly(bar, @"newB") && IconOnly(bar, @"runB"));
        Expect(@"2: ...nothing overlaps", Fits(bar, keep));
        [bar setFrame: NSMakeRect(0, 0, keep - 1, 40)];
        int shown = Shown(FindIn(bar, @"newB"), bar) + Shown(FindIn(bar, @"runB"), bar);
        Expect(@"2: 1 pt narrower one primary has gone into the menu", shown == 1);
      }

      /* 3. No primary. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB ] componentsJoinedByString: @""]);
        Sizes(bar, @"3");
        Expect(@"3: no primary: keep equals the minimum", fabs([bar minimumSizeKeepingPrimaries].width - [bar minimumSize].width) < 0.5);
      }

      /* 4. Only a primary can overflow. */
      {
        NSView *bar = Bar([@[ kTitle, kPrim1 ] componentsJoinedByString: @""]);
        Sizes(bar, @"4");
        CGFloat keep = [bar minimumSizeKeepingPrimaries].width;
        [bar setFrame: NSMakeRect(0, 0, keep, 40)];
        Expect(@"4: only the primary could go: at keep no more button, the primary shown",
               !Shown(FindIn(bar, @"tr-header-overflow"), bar) && Shown(FindIn(bar, @"newB"), bar) && Fits(bar, keep));
        Expect(@"4: keep is wider than the minimum (which has the primary in the menu)", keep > [bar minimumSize].width + 0.5);
      }

      /* 5. The app's more menu hosts the overflow. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB, kPrim1, kHost ] componentsJoinedByString: @""]);
        Sizes(bar, @"5");
        CGFloat keep = [bar minimumSizeKeepingPrimaries].width;
        [bar setFrame: NSMakeRect(0, 0, keep, 40)];
        NSPopUpButton *host = (NSPopUpButton *)FindIn(bar, @"moreM");
        NSMutableArray *titles = [NSMutableArray array];
        for (NSMenuItem *it in [[host menu] itemArray]) [titles addObject: [it title] ?: @""];
        printf("     5: host menu at keep: %s\n", [[titles componentsJoinedByString: @" | "] UTF8String]);
        Expect(@"5: no built-in more button", FindIn(bar, @"tr-header-overflow") == nil);
        Expect(@"5: at keep the primary is in the bar, the host shown, nothing overlaps",
               Shown(FindIn(bar, @"newB"), bar) && Shown(host, bar) && Fits(bar, keep));
        Expect(@"5: ...the host's menu holds the overflowed button", [titles containsObject: @"Needs you"] && ![titles containsObject: @"New card"]);
        [bar setFrame: NSMakeRect(0, 0, keep - 1, 40)];
        Expect(@"5: 1 pt narrower the primary is in the menu", !Shown(FindIn(bar, @"newB"), bar));
      }

      /* 6. A hidden item: the theme hides the title item it draws. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB, kPrim1 ] componentsJoinedByString: @""]);
        CGFloat keep = [bar minimumSizeKeepingPrimaries].width;
        NSView *titleWrap = [FindIn(bar, @"titleM") superview];
        [titleWrap setHidden: YES];
        CGFloat keepHidden = [bar minimumSizeKeepingPrimaries].width;
        printf("     6: keep %.0f, title hidden %.0f\n", keep, keepHidden);
        Expect(@"6: with the title item hidden, keep is measured again and is narrower", keepHidden < keep - 50);
        [bar setFrame: NSMakeRect(0, 0, keepHidden, 40)];
        Expect(@"6: ...and at that width the primary is in the bar", Shown(FindIn(bar, @"newB"), bar) && Fits(bar, keepHidden));
        [titleWrap setHidden: NO];
        Expect(@"6: shown again, keep is back", fabs([bar minimumSizeKeepingPrimaries].width - keep) < 0.5);
      }

      /* 7. Measuring has no side effects. */
      {
        NSView *bar = Bar([@[ kTitle, kSwitch, kSearch, kEndB, kPrim1, kPrim2 ] componentsJoinedByString: @""]);
        CGFloat natural = [bar naturalSize].width, minW = [bar minimumSize].width;
        BOOL same = YES, stable = YES;
        for (CGFloat W = natural + 20; W >= minW; W -= (natural - minW) / 4)
          {
            [bar setFrame: NSMakeRect(0, 0, W, 40)];
            /* Hiding and showing the title item changes the measures' key,
               so each first call below measures afresh (the steps run). */
            NSView *titleWrap = [FindIn(bar, @"titleM") superview];
            for (int pass = 0; pass < 2; pass++)
              {
                [titleWrap setHidden: pass == 0];
                NSString *before = Snapshot(bar);
                CGFloat k0 = [bar minimumSizeKeepingPrimaries].width;
                for (int i = 0; i < 3; i++)
                  {
                    stable &= fabs([bar minimumSizeKeepingPrimaries].width - k0) < 0.5;
                    (void)[bar minimumSize]; (void)[bar compactSize]; (void)[bar naturalSize];
                  }
                NSString *after = Snapshot(bar);
                if (![before isEqual: after]) { same = NO; printf("     7: at %.0f (title %s) the bar changed:\n       %s\n       %s\n", W, pass == 0 ? "hidden" : "shown", [before UTF8String], [after UTF8String]); }
              }
          }
        Expect(@"7: measuring at several widths leaves the bar as it was", same);
        Expect(@"7: ...and returns the same width each time", stable);
      }

      for (NSWindow *w in gWindows) [w close];
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
    }
  printf(gFail ? "HEADERKEEP FAIL\n" : "HEADERKEEP OK\n");
  return gFail ? 1 : 0;
}
