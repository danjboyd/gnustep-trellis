/* A role pack written for a newer Trellis, and the header bar's pack
   hooks for Cromatica (0.14.2; cromatic-theme via deployment):
   N1 a pack naming a property, a --tr-* token, a component role and an
      inherited role this Trellis doesn't know loads; each is skipped
      once (+lastLoadSkipped) and the rest stays (its kbd component, its
      kinds, its tokens, its known inherited role);
   N2 still not lenient: an unreadable pack, an unnamed component;
   H1 <kind element="button" name="header-search"> styles the folded
      search button, over the header-button look;
   H2 --tr-header-top-inset: the bar's measures are that much taller and
      its items keep clear of the band; the band and empty space are not
      controls, and empty space moves the window.
   Prints PACKNEWER OK. */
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
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface NSView (HeaderBarTheme)
- (NSArray<NSValue *> *)controlRects;
- (BOOL)isControlAtPoint:(NSPoint)p;
- (NSSize)naturalSize;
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

static TRRolePack *Pack(NSString *body, NSError **e)
{
  return [TRRolePack packWithComponentsString: [NSString stringWithFormat: @"<components roles-version=\"%ld\" %@</components>",
                                                (long)TRRolesVersion, body] name: @"newer" error: e];
}

static NSString *const kHeader =
  @"<column><window-header title=\"Agents\">"
  @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" placeholder=\"Search\"/>"
  @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\">New</button>"
  @"</window-header></column>";

/* A bar window with kHeader under pack; its bar (in the frame view). */
static NSView *Bar(TRRolePack *pack, BarWindow **outW)
{
  [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  NSError *e = nil;
  NSView *v = [TRLoader loadDocument: [TRMarkupDocument documentWithString: kHeader name: @"pn.trellis" error: NULL]
                               owner: nil options: nil error: &e];
  if (v == nil) printf("     load: %s\n", [[e localizedDescription] UTF8String]);
  [w setContentView: v];
  NSView *bar = w.headerView;
  if (bar) [[[w contentView] superview] addSubview: bar];
  *outW = w;
  return bar;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];

      /* N1 */
      {
        NSError *e = nil;
        TRRolePack *p = Pack(@"><theme-tokens>--tr-radius: 3px</theme-tokens>"
                             @"<inherit roles=\"avatar, tab-strip\"/>"
                             @"<kind element=\"button\" name=\"header-search\">color: red</kind>"
                             @"<component name=\"kbd\"><prop name=\"text\" type=\"string\"/>"
                             @"<row style=\"padding: 2px; frobnicate: 3px; margin-top: var(--tr-future-gap); gap: 2px\"><label>{text}</label></row></component>"
                             @"<component name=\"tab-strip\"><row/></component>", &e);
        NSArray *sk = [TRRolePack lastLoadSkipped];
        printf("     N1 %s; skipped: %s\n", p ? "loaded" : [[e localizedDescription] UTF8String], [[sk componentsJoinedByString: @", "] UTF8String]);
        Expect("N1: a pack with a newer Trellis's names loads", p != nil);
        Expect("N1: each unknown name skipped once: the property, the token, the component, the inherited role",
               [sk count] == 4 && [sk containsObject: @"property frobnicate"] && [sk containsObject: @"token --tr-future-gap"]
               && [sk containsObject: @"component tab-strip"] && [sk containsObject: @"inherit tab-strip"]);
        Expect("N1: the rest stays: kbd, the kind, the token, avatar inherited",
               [p.roleNames containsObject: @"kbd"] && ![p.roleNames containsObject: @"tab-strip"]
               && [[p declarationsForElement: @"button" kind: @"header-search"] isEqual: @"color: red"]
               && [p.themeTokens[@"--tr-radius"] isEqual: @"3px"] && [p.inheritedRoles isEqual: [NSSet setWithObject: @"avatar"]]);
        TRRolePack *clean = Pack(@"><component name=\"kbd\"><prop name=\"text\" type=\"string\"/><row><label>{text}</label></row></component>", &e);
        Expect("N1: a pack with nothing unknown skips nothing", clean != nil && [[TRRolePack lastLoadSkipped] count] == 0);
      }

      /* N2 */
      {
        NSError *e = nil;
        TRRolePack *bad = Pack(@"><component name=\"kbd\"><row>", &e);
        Expect("N2: an unreadable pack still fails, with its error", bad == nil && e != nil);
        e = nil;
        TRRolePack *unnamed = Pack(@"><component><row/></component>", &e);
        Expect("N2: an unnamed component still fails the pack", unnamed == nil && [[e localizedDescription] rangeOfString: @"name="].location != NSNotFound);
      }

      /* H1 and H2: the header in a theme's title bar, header-search=button. */
      {
        NSError *e = nil;
        TRRolePack *plain = Pack(@"header-search=\"button\">", &e);
        BarWindow *w0 = nil;
        NSView *bar0 = Bar(plain, &w0);
        NSView *sb0 = FindIn(bar0, @"tr-header-search-button");
        CGFloat h0 = [bar0 naturalSize].height, sw0 = NSWidth([sb0 frame]);
        [w0 close];

        TRRolePack *styled = Pack(@"header-search=\"button\"><theme-tokens>--tr-header-top-inset: 5px</theme-tokens>"
                                  @"<kind element=\"button\" name=\"header-search\">min-width: 52px</kind>", &e);
        if (styled == nil) printf("     pack: %s\n", [[e localizedDescription] UTF8String]);
        BarWindow *w = nil;
        NSView *bar = Bar(styled, &w);
        NSView *sb = FindIn(bar, @"tr-header-search-button");
        printf("     H search button width %.1f -> %.1f; natural height %.1f -> %.1f\n", sw0, NSWidth([sb frame]), h0, [bar naturalSize].height);
        Expect("H1: the folded search button takes <kind element=button name=header-search>", sb0 && sb && sw0 < 52 && NSWidth([sb frame]) >= 51.5);
        Expect("H1: it is named Search", [[sb tr_accessibilityLabel] isEqual: @"Search"]);
        CGFloat H = [bar naturalSize].height;
        Expect("H2: the bar's natural height is 5 more with --tr-header-top-inset: 5px", fabs(H - h0 - 5) < 0.5);
        [bar setFrame: NSMakeRect(0, 0, MAX(600, [bar naturalSize].width + 20), H)];
        BOOL clear = [[bar controlRects] count] > 0;
        for (NSValue *r in [bar controlRects])
          {
            NSRect c = [r rectValue];
            clear = clear && NSMaxY(c) <= H - 5 + 0.5 && NSMinY(c) >= -0.5;
            if (!(NSMaxY(c) <= H - 5 + 0.5)) printf("     control %s reaches the band (height %.1f)\n", [NSStringFromRect(c) UTF8String], H);
          }
        Expect("H2: every control keeps clear of the top 5 pt", clear);
        NSRect nb = [FindIn(bar, @"newB") frame];
        nb = [bar convertRect: nb fromView: [FindIn(bar, @"newB") superview]];
        Expect("H2: the band over a control is not a control; the control is",
               ![bar isControlAtPoint: NSMakePoint(NSMidX(nb), H - 2)] && [bar isControlAtPoint: NSMakePoint(NSMidX(nb), NSMidY(nb))]);
        Expect("H2: empty bar space moves the window", [bar mouseDownCanMoveWindow] && ![bar isControlAtPoint: NSMakePoint(NSWidth([bar frame]) / 2, H / 2)]);
        [w close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      printf("%s\n", gFail ? "PACKNEWER FAIL" : "PACKNEWER OK");
    }
  return gFail;
}
