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

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail = 1;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@property (nonatomic, strong) NSView *accessoryView;
@property (nonatomic) int headerCalls, accessoryCalls;
@property (nonatomic) BOOL refuse;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerCalls++; if (self.refuse && v) return NO; self.headerView = v; return YES; }
- (BOOL)setGSThemeTitlebarAccessoryView:(NSView *)v { self.accessoryCalls++; self.accessoryView = v; return YES; }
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
        NSRect b = [back convertRect: [back bounds] toView: bar], v = [view convertRect: [view bounds] toView: bar];
        NSRect f = [find convertRect: [find bounds] toView: bar], n = [nw convertRect: [nw bounds] toView: bar];
        Expect("...start at the leading edge", NSMinX(b) < 12);
        Expect("...center centred in the bar", fabs(NSMidX(v) - 450) <= 1);
        Expect("...the primary at the trailing edge, the search before it", NSMaxX(n) > 888 && NSMaxX(f) <= NSMinX(n));
        Expect("...vertically centred", fabs(NSMidY(n) - 20) <= 1 && fabs(NSMidY(b) - 20) <= 1);
        Expect("...and nothing overlaps", !NSIntersectsRect(b, v) && !NSIntersectsRect(v, f) && !NSIntersectsRect(f, n));
        [bar setFrame: NSMakeRect(0, 0, NSMaxX(b) + NSWidth(v) + NSWidth(f) + NSWidth(n) + 40, 40)];
        b = [back convertRect: [back bounds] toView: bar]; v = [view convertRect: [view bounds] toView: bar];
        f = [find convertRect: [find bounds] toView: bar];
        Expect("narrow: the center item moves aside rather than overlap", NSMinX(v) >= NSMaxX(b) && NSMaxX(v) <= NSMinX(f));
        Expect("empty bar space moves the window", [bar mouseDownCanMoveWindow]);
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
        NSRect b = [back convertRect: [back bounds] toView: bar], n = [nw convertRect: [nw bounds] toView: bar];
        Expect("dir=rtl: back at the right edge, the primary at the left", bar && NSMaxX(b) > 888 && NSMinX(n) < 12);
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
