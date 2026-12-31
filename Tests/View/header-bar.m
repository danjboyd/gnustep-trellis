/* Title-bar header bars (<window-header>, Daniel #13644):
   - slot="center": in the toolbar, between flexible spaces after the
     start group (a centred view switcher or title);
   - a theme window with -setGSThemeTitlebarHeaderView: takes the whole
     header as one view (Adwaita's header bar, WinUI's extended title
     bar, Cromatica's wedge): no toolbar, no separate search hook; the
     view lays out start at the leading edge, center centred in it, end
     at the trailing edge, mirrored right to left; empty space moves
     the window; leaving the window hands it back (nil);
   - a theme that says NO keeps today's toolbar (and the search hook).
   Prints HEADERBAR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRWindowHeader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail = 1;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@property (nonatomic, strong) NSView *accessoryView;
@property (nonatomic) int headerCalls, accessoryCalls, relayouts;
@property (nonatomic) BOOL refuse;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerCalls++; if (self.refuse && v) return NO; self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; self.relayouts++; }
- (BOOL)setGSThemeTitlebarAccessoryView:(NSView *)v { self.accessoryCalls++; self.accessoryView = v; return YES; }
@end

/* The header bar's methods a theme calls (TRWindowHeader.m). */
@interface NSView (HeaderBarTheme)
- (BOOL)hasCenterItems;
- (NSArray<NSView *> *)items;
- (NSArray<NSString *> *)itemKinds;
- (NSArray<NSString *> *)itemSlots;
- (NSArray<NSValue *> *)controlRects;
- (BOOL)isControlAtPoint:(NSPoint)p;
- (NSSize)naturalSize;
- (CGFloat)centerItemsWidth;
- (NSSize)minimumSize;
@end

static NSString *ItemId(NSView *wrap)
{
  return [[[wrap subviews] firstObject] identifier] ?: [wrap identifier] ?: @"?";
}

static NSArray *ToolbarOrder(NSWindow *w)
{
  NSMutableArray *o = [NSMutableArray array];
  for (NSToolbarItem *it in [[w toolbar] items])
    [o addObject: [[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ? @"|" : ItemId([it view])];
  return o;
}

static NSView *Load(NSString *m)
{
  NSError *e = nil;
  NSView *v = [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"hb.trellis" error: NULL]
                               owner: nil options: nil error: &e];
  if (v == nil) printf("     load: %s\n", [[e localizedDescription] UTF8String]);
  return v;
}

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

static NSString *const kDoc =
  @"<column><window-header title=\"Agents\" %@>"
  @"<button id=\"backB\" no-outlet=\"yes\" kind=\"close\">Close</button>"
  @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"center\"><view-item>Board</view-item><view-item>List</view-item></view-switcher>"
  @"<field id=\"findF\" no-outlet=\"yes\" kind=\"search\" placeholder=\"Search\"/>"
  @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\">New</button>"
  @"</window-header></column>";

/* A view's bounds in an ancestor's coordinates, from the frames alone.
   gnustep-gui 0.32.0's -convertRect:toView: ignores the views between
   when they're in no window (newer libs-gui doesn't); the bars here are
   often in none. */
static NSRect RectIn(NSView *v, NSView *ancestor)
{
  NSRect r = [v bounds];
  r.origin = NSZeroPoint;
  for (NSView *c = v; c != nil && c != ancestor; c = [c superview])
    {
      NSView *p = [c superview];
      if (p == nil) break;
      NSRect f = [c frame];
      if ([c isFlipped] != [p isFlipped]) r.origin.y = NSHeight(f) - NSMaxY(r);
      r.origin.x += NSMinX(f);
      r.origin.y += NSMinY(f);
    }
  return r;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];

      /* 1. slot="center" in the toolbar. */
      {
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load([NSString stringWithFormat: kDoc, @""])];
        NSArray *o = ToolbarOrder(w);
        NSUInteger c = [o indexOfObject: @"viewS"];
        BOOL ok = c != NSNotFound && c > 0 && c + 1 < [o count]
                  && [o[c - 1] isEqual: @"|"] && [o[c + 1] isEqual: @"|"]
                  && [o indexOfObject: @"backB"] < c && [o indexOfObject: @"newB"] > c && [o indexOfObject: @"findF"] > c;
        Expect("slot=center: between flexible spaces, after the start group, before the rest", ok);
        if (!ok) printf("     order: %s\n", [[o componentsJoinedByString: @" "] UTF8String]);
        [w setContentView: Load(@"<column><window-header title=\"T\"><button id=\"onlyC\" no-outlet=\"yes\" slot=\"center\">Mid</button>"
                                @"</window-header></column>")];
        o = ToolbarOrder(w);
        Expect("a lone center item keeps both flexible spaces", [o isEqual: (@[ @"|", @"onlyC", @"|" ])]);
        if (![o isEqual: (@[ @"|", @"onlyC", @"|" ])]) printf("     order: %s\n", [[o componentsJoinedByString: @" "] UTF8String]);
        {
          NSError *e = nil;
          NSView *bad = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                           @"<column><window-header title=\"T\"><button no-outlet=\"yes\" slot=\"middle\">X</button></window-header></column>"
                                                                                 name: @"hb.trellis" error: NULL] owner: nil options: nil error: &e];
          Expect("slot=\"middle\" is still an error, naming center", bad == nil && [[e localizedDescription] rangeOfString: @"center"].location != NSNotFound);
        }
        [w close];
      }

      /* 1b. slot="start": first, in markup order, before the pack's order. */
      {
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load(@"<column><window-header title=\"T\">"
                                @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\">New</button>"
                                @"<button id=\"menuB\" no-outlet=\"yes\" kind=\"menu\" slot=\"start\">Agent<item>One</item></button>"
                                @"<button id=\"titleB\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Pipeline<item>Rename</item></button>"
                                @"<view-switcher id=\"tabsS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
                                @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to\"/>"
                                @"</window-header></column>")];
        NSArray *o = ToolbarOrder(w);
        BOOL ok = [o count] >= 5 && [o[0] isEqual: @"titleB"] && [o[1] isEqual: @"menuB"] && [o[2] isEqual: @"tabsS"]
                  && [o indexOfObject: @"goF"] > 1 && [o indexOfObject: @"newB"] > [o indexOfObject: @"goF"];
        Expect("slot=title leads, then slot=start in markup order (menu, switcher), then center, then the rest", ok);
        if (!ok) printf("     order: %s\n", [[o componentsJoinedByString: @" "] UTF8String]);
        [w close];
      }

      /* 2. The whole header to the theme. */
      {
        BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load([NSString stringWithFormat: kDoc, @""])];
        NSView *bar = w.headerView;
        Expect("a theme with -setGSThemeTitlebarHeaderView: gets one view, and the window no toolbar",
               bar != nil && w.headerCalls == 1 && [w toolbar] == nil);
        Expect("...the search isn't offered separately", w.accessoryCalls == 0);
        NSView *back = FindIn(bar, @"backB"), *view = FindIn(bar, @"viewS"), *find = FindIn(bar, @"findF"), *nw = FindIn(bar, @"newB");
        Expect("...holding every item", back && view && find && nw);
        Expect("...at a natural size: as tall as its tallest item, with width for all",
               NSHeight([bar frame]) >= NSHeight([nw frame]) && NSWidth([bar frame]) >= NSWidth([back frame]) + NSWidth([view frame]) + NSWidth([nw frame]));
        if (bar == nil || !(back && view && find && nw)) { printf("HEADERBAR FAIL\n"); return 1; }
        [bar setFrame: NSMakeRect(0, 0, 900, 40)];
        NSRect b = RectIn(back, bar), v = RectIn(view, bar);
        NSRect f = RectIn(find, bar), n = RectIn(nw, bar);
        Expect("...start at the leading edge", NSMinX(b) < 12);
        Expect("...center centred in the bar", fabs(NSMidX(v) - 450) <= 1);
        Expect("...the primary at the trailing edge, the search before it", NSMaxX(n) > 888 && NSMaxX(f) <= NSMinX(n));
        Expect("...vertically centred", fabs(NSMidY(n) - 20) <= 1 && fabs(NSMidY(b) - 20) <= 1);
        Expect("...and nothing overlaps", !NSIntersectsRect(b, v) && !NSIntersectsRect(v, f) && !NSIntersectsRect(f, n));
        [bar setFrame: NSMakeRect(0, 0, NSMaxX(b) + NSWidth(v) + NSWidth(f) + NSWidth(n) + 40, 40)];
        b = RectIn(back, bar); v = RectIn(view, bar);
        f = RectIn(find, bar);
        Expect("narrow: the center item moves aside rather than overlap", NSMinX(v) >= NSMaxX(b) && NSMaxX(v) <= NSMinX(f));
        {
          /* Adwaita: the center group's width, and a callback when the natural size changes. */
          id hb = bar;
          CGFloat (*cw)(id, SEL) = (CGFloat (*)(id, SEL))[hb methodForSelector: @selector(centerItemsWidth)];
          NSSize (*ns)(id, SEL) = (NSSize (*)(id, SEL))[hb methodForSelector: @selector(naturalSize)];
          NSView *nwWrap = [nw superview];
          while (nwWrap != nil && [nwWrap superview] != bar) nwWrap = [nwWrap superview];
          NSView *vWrap = [view superview];
          while (vWrap != nil && [vWrap superview] != bar) vWrap = [vWrap superview];
          BOOL widthOK = cw != NULL && vWrap != nil && fabs(cw(hb, @selector(centerItemsWidth)) - NSWidth([vWrap frame])) < 0.5;
          Expect("-centerItemsWidth is the center group's width", widthOK);
          /* In the window, as a theme puts it (its frame view). */
          NSView *frameView = [[w contentView] superview];
          [frameView addSubview: bar];
          [bar setFrame: NSMakeRect(0, 0, 900, 40)];
          CGFloat before = ns ? ns(hb, @selector(naturalSize)).width : 0;
          int calls = w.relayouts;
          [nwWrap setFrameSize: NSMakeSize(NSWidth([nwWrap frame]) + 30, NSHeight([nwWrap frame]))];
          CGFloat after = ns ? ns(hb, @selector(naturalSize)).width : 0;
          NSRect n2 = [nwWrap frame];
          Expect("an item growing: -naturalSize grows with it, the window hears -headerViewNeedsLayout:, the bar lays out again",
                 fabs(after - before - 30) < 0.5 && w.relayouts == calls + 1 && NSMaxX(n2) > 888);
          Expect("items stay vertically centred in a taller bar (Adwaita's 47 px)",
                 ([bar setFrame: NSMakeRect(0, 0, 900, 47)], fabs(NSMidY([nwWrap frame]) - 23.5) <= 1));
          [bar setFrame: NSMakeRect(0, 0, 900, 40)];
        }
        {
          /* A5: kinds and slots in step with the items. */
          id hb = bar;
          NSArray *items = [hb items], *kinds = [hb itemKinds], *slots = [hb itemSlots];
          /* Leave out the overflow's more button (hidden until needed). */
          if ([[kinds lastObject] isEqual: @"overflow"])
            {
              items = [items subarrayWithRange: NSMakeRange(0, [items count] - 1)];
              kinds = [kinds subarrayWithRange: NSMakeRange(0, [kinds count] - 1)];
              slots = [slots subarrayWithRange: NSMakeRange(0, [slots count] - 1)];
            }
          NSUInteger vi = NSNotFound;
          for (NSUInteger i = 0; i < [items count]; i++) if (FindIn(items[i], @"viewS") || [ItemId(items[i]) isEqual: @"viewS"]) vi = i;
          Expect("-items/-itemKinds/-itemSlots in step: the switcher is a center view-switcher, the last item the primary",
                 [items count] == 4 && [kinds count] == 4 && vi != NSNotFound && [kinds[vi] isEqual: @"view-switcher"]
                 && [slots[vi] isEqual: @"center"] && [[kinds lastObject] isEqual: @"primary"]);
        }
        {
          /* A1: in a window, centred on the window, not the bar. */
          NSWindow *ww = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1000, 200) styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered defer: NO];
          [ww setReleasedWhenClosed: NO];
          NSView *cv = [ww contentView];
          NSView *holder = [bar superview];
          [cv addSubview: bar];
          [bar setFrame: NSMakeRect(200, 100, 700, 40)];
          NSRect vw = [view convertRect: [view bounds] toView: cv];
          CGFloat winMid = [cv convertPoint: NSMakePoint(NSWidth([ww frame]) / 2, 0) fromView: nil].x;
          Expect("in a window: the center group is centred on the window, not on the bar", fabs(NSMidX(vw) - winMid) <= 1);
          if (fabs(NSMidX(vw) - winMid) > 1) printf("     center %.1f, window middle %.1f\n", NSMidX(vw), winMid);
          [bar removeFromSuperview];
          if (holder) [holder addSubview: bar];
          [bar setFrame: NSMakeRect(0, 0, 900, 40)];
          [ww close];
        }
        Expect("empty bar space moves the window", [bar mouseDownCanMoveWindow]);
        {
          /* A theme's hit test (WinUI's WM_NCHITTEST): controls vs caption. */
          id hb = bar;
          NSArray *rects = [hb respondsToSelector: @selector(controlRects)] ? [hb controlRects] : nil;
          BOOL (*isCtl)(id, SEL, NSPoint) = (BOOL (*)(id, SEL, NSPoint))[hb methodForSelector: @selector(isControlAtPoint:)];
          NSRect nb = RectIn(nw, bar);
          Expect("-controlRects: one per item, -isControlAtPoint: YES on the primary, NO on empty space",
                 [rects count] == 4 && isCtl != NULL
                 && isCtl(hb, @selector(isControlAtPoint:), NSMakePoint(NSMidX(nb), NSMidY(nb)))
                 && !isCtl(hb, @selector(isControlAtPoint:), NSMakePoint((NSMaxX(b) + NSMinX(v)) / 2, 20)));
        }
        [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        Expect("leaving the window hands the view back (nil)", w.headerView == nil && w.headerCalls == 2);
        [w close];
      }

      /* 3. Right to left. */
      {
        BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load([NSString stringWithFormat: kDoc, @"dir=\"rtl\""])];
        NSView *bar = w.headerView;
        [bar setFrame: NSMakeRect(0, 0, 900, 40)];
        NSView *back = FindIn(bar, @"backB"), *nw = FindIn(bar, @"newB");
        NSRect b = RectIn(back, bar), n = RectIn(nw, bar);
        Expect("dir=rtl: back at the right edge, the primary at the left", bar && NSMaxX(b) > 888 && NSMinX(n) < 12);
        [w close];
      }

      /* 3b. Narrow (header-search="auto", adwaita): the centred search
         becomes the search button below its room, then the primary goes
         icon-only; nothing is dropped; wide again, all back. */
      {
        [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{@"TrellisRolePack": @"narrow"} forName: NSArgumentDomain];
        NSError *pe = nil;
        TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
          @"<components roles-version=\"%ld\" header-search=\"auto\"></components>", (long)TRRolesVersion] name: @"narrow" error: &pe];
        if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
        [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
        BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load(@"<column><window-header title=\"Agents\">"
                                @"<button id=\"menuB\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline<item>Rename</item></button>"
                                @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
                                @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>"
                                @"</window-header></column>")];
        NSView *bar = w.headerView;
        NSView *frameView = [[w contentView] superview];
        if (bar) [frameView addSubview: bar];
        NSView *field = FindIn(bar, @"goF"), *sbtn = FindIn(bar, @"tr-header-search-button");
        NSButton *nb = (NSButton *)FindIn(bar, @"newB");
        BOOL (^shown)(NSView *) = ^BOOL(NSView *v) {
          for (NSView *a = v; a != nil && a != bar; a = [a superview]) if ([a isHidden]) return NO;
          return v != nil && [v isDescendantOf: bar];
        };
        CGFloat natural = [bar naturalSize].width;
        [bar setFrame: NSMakeRect(0, 0, natural + 40, 40)];
        Expect("auto, wide: the field shows, no search button, the primary with its label",
               bar && shown(field) && sbtn != nil && !shown(sbtn) && [nb imagePosition] != NSImageOnly);
        [bar setFrame: NSMakeRect(0, 0, natural - 60, 40)];
        Expect("narrower than the field needs: the search button in its place, the primary still labelled",
               !shown(field) && shown(sbtn) && [nb imagePosition] != NSImageOnly);
        CGFloat minW = [bar minimumSize].width;
        Expect("measuring the minimum leaves the primary's label and width as they were (the measure cache is invalidated)",
               [nb imagePosition] != NSImageOnly && NSWidth([[nb superview] frame]) > 60);
        /* Narrower, but short of the overflow (at -minimumSize the primary
           is in the more menu too: header-narrow.m). */
        CGFloat iw = natural - 60;
        while (iw > minW && !([nb imagePosition] == NSImageOnly && shown(nb))) { iw -= 2; [bar setFrame: NSMakeRect(0, 0, iw, 40)]; }
        Expect("narrower still: the primary icon-only, its title kept as the tooltip",
               shown(sbtn) && shown(nb) && [nb imagePosition] == NSImageOnly && [[nb toolTip] isEqual: @"New card"] && [[nb title] isEqual: @"New card"]);
        BOOL fits = YES;
        for (NSValue *r in [bar controlRects]) fits = fits && NSMaxX([r rectValue]) <= iw + 0.5 && NSMinX([r rectValue]) >= -0.5;
        Expect("...and everything still fits: nothing off the end", fits && shown(FindIn(bar, @"menuB")));
        [bar setFrame: NSMakeRect(0, 0, natural + 40, 40)];
        Expect("wide again: the field back, the button gone, the label back",
               shown(field) && !shown(sbtn) && [nb imagePosition] != NSImageOnly);
        Expect("minimumSize is narrower than naturalSize", minW < natural - 60);
        /* The toolbar (a theme without the hook) keeps the field. */
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: Load(@"<column><window-header title=\"T\"><field id=\"goT\" no-outlet=\"yes\" kind=\"search\" slot=\"center\"/>"
                                 @"<button id=\"newT\" no-outlet=\"yes\" kind=\"primary\">New</button></window-header></column>")];
        NSArray *o = ToolbarOrder(tw);
        Expect("auto in the toolbar: the field, no search button", [o containsObject: @"goT"] && ![o containsObject: @"tr-header-search-button"]);
        if (![o containsObject: @"goT"]) printf("     order: %s\n", [[o componentsJoinedByString: @" "] UTF8String]);
        [tw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        [w close];
      }

      /* 4. A theme that says NO: today's toolbar, and the search hook. */
      {
        BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        w.refuse = YES;
        [w setReleasedWhenClosed: NO];
        [w setContentView: Load([NSString stringWithFormat: kDoc, @""])];
        Expect("refused: the toolbar, with the search offered to the title bar as before",
               w.headerView == nil && [w toolbar] != nil && w.accessoryCalls == 1 && FindIn(w.accessoryView, @"findF") != nil);
        [w close];
      }
    }
  printf("%s\n", gFail ? "HEADERBAR FAIL" : "HEADERBAR OK");
  return gFail ? 1 : 0;
}
