/* A theme's header bar narrower than everything fits (cromatic-theme,
   Cromatica's tool zone): past the icon-only step, start- and end-group
   buttons go into a "more" menu button at the end (tr-header-overflow,
   icon more), last first; then, only where even that doesn't fit, the
   primaries (header-narrow.m). The title item and center items stay.
   Each overflowed button is a menu item with its title, primaries first,
   and choosing it does what the button does. Nothing overlaps;
   -minimumSize is the width with all of them in the menu; wide again,
   they're back and the menu button goes. Prints HEADEROVERFLOW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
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
- (NSArray<NSString *> *)itemKinds;
- (NSArray<NSValue *> *)controlRects;
- (NSSize)naturalSize;
- (NSSize)minimumSize;
- (NSMenu *)trellisOverflowMenu;
@end

@interface Owner : NSObject
@property (nonatomic) int table, build, settings, made;
@end
@implementation Owner
- (void)showTable:(id)s { self.table++; }
- (void)showBuild:(id)s { self.build++; }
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

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      NSError *e = nil;
      NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column><window-header title=\"Agents\">"
        @"<button id=\"tableB\" no-outlet=\"yes\" slot=\"start\" action=\"showTable:\">Table</button>"
        @"<button id=\"buildB\" no-outlet=\"yes\" slot=\"start\" action=\"showBuild:\">Build</button>"
        @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"center\"><view-item>Board</view-item><view-item>List</view-item></view-switcher>"
        @"<button id=\"setB\" no-outlet=\"yes\" action=\"openSettings:\">Settings</button>"
        @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
        @"</window-header></column>" name: @"ov.trellis" error: NULL] owner: o options: nil error: &e];
      if (root == nil) { printf("FAIL load: %s\nHEADEROVERFLOW FAIL\n", [[e localizedDescription] UTF8String]); return 1; }
      BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 200) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      NSView *bar = w.headerView;
      if (bar) [[[w contentView] superview] addSubview: bar];
      NSView *more = FindIn(bar, @"tr-header-overflow");
      NSView *table = FindIn(bar, @"tableB"), *build = FindIn(bar, @"buildB"), *set = FindIn(bar, @"setB");
      NSView *view = FindIn(bar, @"viewS"), *nw = FindIn(bar, @"newB");

      CGFloat natural = [bar naturalSize].width, minW = [bar minimumSize].width;
      printf("     natural %.0f, minimum %.0f\n", natural, minW);
      [bar setFrame: NSMakeRect(0, 0, natural + 20, 40)];
      Expect("wide: every button shows, no more button", bar && Shown(table, bar) && Shown(build, bar) && Shown(set, bar)
             && more != nil && !Shown(more, bar));
      Expect("the more button is an item of kind overflow", [[bar itemKinds] containsObject: @"overflow"]
             && [[bar items] count] == [[bar itemKinds] count]);

      [bar setFrame: NSMakeRect(0, 0, minW + 1, 40)];
      BOOL fits = YES;
      NSArray *rects = [bar controlRects];
      for (NSUInteger i = 0; i < [rects count]; i++)
        {
          NSRect a = [rects[i] rectValue];
          fits = fits && NSMinX(a) >= -0.5 && NSMaxX(a) <= minW + 1.5;
          for (NSUInteger j = i + 1; j < [rects count]; j++) fits = fits && !NSIntersectsRect(NSInsetRect(a, 0.5, 0), [rects[j] rectValue]);
        }
      Expect("at the minimum: the start and end buttons in the menu, the more button shown",
             !Shown(table, bar) && !Shown(build, bar) && !Shown(set, bar) && Shown(more, bar));
      Expect("...the center item stays; the primary went last", Shown(view, bar) && !Shown(nw, bar));
      Expect("...and nothing overlaps or runs off", fits);
      Expect("minimumSize is well under naturalSize", minW < natural - 100);

      NSButton *mb = (NSButton *)([more isKindOfClass: [NSButton class]] ? more : [[more subviews] firstObject]);
      NSMenu *menu = [bar trellisOverflowMenu];
      NSMutableArray *titles = [NSMutableArray array];
      for (NSMenuItem *it in [menu itemArray]) [titles addObject: [it title]];
      printf("     menu: %s\n", [[titles componentsJoinedByString: @", "] UTF8String]);
      Expect("the menu lists the primary first, then the rest in bar order", [titles isEqual: (@[ @"New card", @"Table", @"Build", @"Settings" ])]);
      NSMenuItem *bi = [menu itemWithTitle: @"Build"];
      if (bi) [NSApp sendAction: [bi action] to: [bi target] from: bi];
      Expect("choosing Build does what the button does", o.build == 1 && o.table == 0);
      Expect("the more button is named More, an icon", [[mb toolTip] isEqual: @"More"] && [mb image] != nil);

      /* In between: the start group comes back first, the end group last. */
      CGFloat mid = (minW + natural) / 2;
      [bar setFrame: NSMakeRect(0, 0, mid, 40)];
      printf("     at %.0f: table %d build %d settings %d more %d\n", mid, Shown(table, bar), Shown(build, bar), Shown(set, bar), Shown(more, bar));
      Expect("in between: some back in the bar, the rest still in the menu", Shown(more, bar)
             && (Shown(table, bar) || Shown(build, bar) || Shown(set, bar)));
      [bar setFrame: NSMakeRect(0, 0, natural + 20, 40)];
      Expect("wide again: all back, the more button gone", Shown(table, bar) && Shown(build, bar) && Shown(set, bar) && !Shown(more, bar));

      /* Only a primary: a more button, shown only when even it doesn't fit. */
      NSView *r2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column><window-header title=\"T\"><button id=\"n2\" no-outlet=\"yes\" kind=\"primary\">New</button></window-header></column>"
        name: @"ov2.trellis" error: NULL] owner: nil options: nil error: &e];
      BarWindow *w2 = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      [w2 setContentView: r2];
      NSView *b2 = w2.headerView, *m2 = FindIn(b2, @"tr-header-overflow");
      [b2 setFrame: NSMakeRect(0, 0, [b2 naturalSize].width + 20, 40)];
      Expect("a header with only a primary: no more button while it fits", b2 != nil && !Shown(m2, b2) && Shown(FindIn(b2, @"n2"), b2));
      [w2 close];
      [w close];
      printf("%s\n", gFail ? "HEADEROVERFLOW FAIL" : "HEADEROVERFLOW OK");
    }
  return gFail ? 1 : 0;
}
