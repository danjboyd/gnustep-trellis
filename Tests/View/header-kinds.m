/* Header-only pack kinds (0.14, cromatic-theme #13925): a pack's
   <kind element="header-field" name="search"> and <kind
   element="header-view-switcher" name="default|scope"> reach a search
   field and a view-switcher written directly in a <window-header>, and
   nothing else (headless; frames of the controls in the header bar a
   theme takes, -setGSThemeTitlebarHeaderView:). Checked:
   - no pack: the header's field and switchers at their natural heights
     (as the same controls outside the header);
   - a pack with header-field 34 and header-view-switcher default 34: the
     header's search field is 34; switchers with kind omitted, view and
     scope are 34 (scope falling back to default);
   - a pack with a header-view-switcher scope kind of its own: scope takes
     it, default stays;
   - precedence: the general kind (<kind element="field" name="search">)
     loses to the header kind in the header and still applies outside;
     an author class rule and style= win over both;
   - outside the header: a search field and a switcher in the body keep
     their natural (or general-kind) heights;
   - header buttons are unchanged by the pack (no header-button kind in it).
   Prints HEADERKINDS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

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
@end

static NSView *FindIn(NSView *root, NSString *ident)
{
  if ([[root identifier] isEqualToString: ident]) return root;
  for (NSView *s in [root subviews])
    {
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}

static NSString *const kDoc =
  @"<column style=\"padding: 8px; gap: 8px\">"
  @"<window-header title=\"Agents\">"
  @"<field id=\"hF\" no-outlet=\"yes\" kind=\"search\" slot=\"end\" style=\"width: 200px\"/>"
  @"<view-switcher id=\"hV\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>List</view-item></view-switcher>"
  @"<view-switcher id=\"hW\" no-outlet=\"yes\" kind=\"view\" slot=\"start\"><view-item>A</view-item><view-item>B</view-item></view-switcher>"
  @"<view-switcher id=\"hS\" no-outlet=\"yes\" kind=\"scope\" slot=\"start\"><view-item>Mine</view-item><view-item>Everyone</view-item></view-switcher>"
  @"<button id=\"hB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>"
  @"</window-header>"
  @"<field id=\"bF\" no-outlet=\"yes\" kind=\"search\" style=\"width: 200px\"/>"
  @"<view-switcher id=\"bV\" no-outlet=\"yes\"><view-item>Table</view-item><view-item>List</view-item></view-switcher>"
  @"<view-switcher id=\"bS\" no-outlet=\"yes\" kind=\"scope\"><view-item>Mine</view-item><view-item>Everyone</view-item></view-switcher>"
  @"</column>";

/* Heights: id -> the control's frame height, in the header bar or the body. */
static NSDictionary *Heights(NSString *doc)
{
  NSError *e = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: doc name: @"hk.trellis" error: &e];
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil options: nil error: &e] : nil;
  if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return @{}; }
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1000, 300) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 1000, 300)];
  [root layoutTrellis];
  NSView *bar = w.headerView;
  [bar setFrame: NSMakeRect(0, 0, 1000, 44)];
  NSMutableDictionary *h = [NSMutableDictionary dictionary];
  for (NSString *i in @[ @"hF", @"hV", @"hW", @"hS", @"hB" ])
    {
      NSView *v = FindIn(bar, i);
      if (v) h[i] = @(NSHeight([v frame]));
    }
  for (NSString *i in @[ @"bF", @"bV", @"bS" ])
    {
      NSView *v = FindIn(root, i);
      if (v) h[i] = @(NSHeight([v frame]));
    }
  printf("     heights:");
  for (NSString *i in @[ @"hF", @"hV", @"hW", @"hS", @"hB", @"bF", @"bV", @"bS" ])
    printf(" %s %s", [i UTF8String], h[i] ? [[NSString stringWithFormat: @"%.1f", [h[i] doubleValue]] UTF8String] : "missing");
  printf("\n");
  [w close];
  return h;
}

static BOOL Is(NSDictionary *h, NSString *i, CGFloat want) { return h[i] != nil && fabs([h[i] doubleValue] - want) < 0.5; }
static BOOL Same(NSDictionary *a, NSDictionary *b, NSString *i) { return a[i] && b[i] && fabs([a[i] doubleValue] - [b[i] doubleValue]) < 0.5; }

/* The argument domain as launched (-GSScaleFactor and the like), with or
   without TrellisRolePack=hk; no defaults file is written. */
static NSDictionary *gArgs;
static void SetArgs(BOOL ours)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [gArgs mutableCopy] ?: [NSMutableDictionary dictionary];
  if (ours) vol[@"TrellisRolePack"] = @"hk";
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}

static void UsePack(NSString *kinds)
{
  if (kinds == nil)
    {
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      SetArgs(NO);
      return;
    }
  SetArgs(YES);
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\">%@</components>", (long)TRRolesVersion, kinds] name: @"hk" error: &pe];
  if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];

      /* 1. No pack of ours. */
      UsePack(nil);
      NSDictionary *n = Heights(kDoc);
      Expect(@"no pack: every control found", [n count] == 8);
      Expect(@"no pack: the header's search field as tall as the body's", n[@"hF"] && fabs([n[@"hF"] doubleValue] - [n[@"bF"] doubleValue]) < 0.5);
      Expect(@"no pack: the header's switchers as tall as the body's",
             fabs([n[@"hV"] doubleValue] - [n[@"bV"] doubleValue]) < 0.5 && fabs([n[@"hS"] doubleValue] - [n[@"bS"] doubleValue]) < 0.5);

      /* 2. Header kinds: field 34, switcher default 34. */
      UsePack(@"<kind element=\"header-field\" name=\"search\">height: 34px</kind>"
              @"<kind element=\"header-view-switcher\" name=\"default\">height: 34px</kind>");
      NSDictionary *k = Heights(kDoc);
      Expect(@"header kinds: the header's search field is 34", Is(k, @"hF", 34));
      Expect(@"...its switchers with kind omitted and kind=\"view\" are 34", Is(k, @"hV", 34) && Is(k, @"hW", 34));
      Expect(@"...kind=\"scope\" falls back to default: 34", Is(k, @"hS", 34));
      Expect(@"...the body's field and switchers keep their natural heights",
             Same(k, n, @"bF") && Same(k, n, @"bV") && Same(k, n, @"bS"));
      Expect(@"...the header's button is unchanged", Same(k, n, @"hB"));

      /* 3. A scope kind of its own. */
      UsePack(@"<kind element=\"header-view-switcher\" name=\"default\">height: 34px</kind>"
              @"<kind element=\"header-view-switcher\" name=\"scope\">height: 30px</kind>");
      NSDictionary *s = Heights(kDoc);
      Expect(@"scope kind: the header's scope switcher takes it (30)", Is(s, @"hS", 30));
      Expect(@"...default switchers stay 34", Is(s, @"hV", 34) && Is(s, @"hW", 34));
      Expect(@"...the search field, with no header-field kind, is natural", Same(s, n, @"hF"));

      /* 4. Precedence. */
      UsePack(@"<kind element=\"field\" name=\"search\">height: 40px</kind>"
              @"<kind element=\"header-field\" name=\"search\">height: 34px</kind>"
              @"<kind element=\"header-view-switcher\" name=\"default\">height: 34px</kind>");
      NSDictionary *p = Heights(kDoc);
      Expect(@"precedence: the header kind beats the general kind in the header (34)", Is(p, @"hF", 34));
      Expect(@"...the general kind still applies outside (40)", Is(p, @"bF", 40));
      NSString *authored = [[kDoc stringByReplacingOccurrencesOfString: @"id=\"hF\" no-outlet=\"yes\" kind=\"search\" slot=\"end\" style=\"width: 200px\""
                                                             withString: @"id=\"hF\" no-outlet=\"yes\" kind=\"search\" slot=\"end\" style=\"width: 200px; height: 28px\""]
                            stringByReplacingOccurrencesOfString: @"<view-switcher id=\"hV\" no-outlet=\"yes\" slot=\"start\">"
                                                      withString: @"<view-switcher id=\"hV\" no-outlet=\"yes\" slot=\"start\" class=\"short\">"];
      authored = [authored stringByAppendingString: @"<style>.short { height: 29px; }</style>"];
      NSDictionary *a = Heights(authored);
      Expect(@"...an author's style= wins over both (28)", Is(a, @"hF", 28));
      Expect(@"...an author's class rule wins over the header kind (29)", Is(a, @"hV", 29));
      Expect(@"...other header switchers keep the header kind (34)", Is(a, @"hW", 34) && Is(a, @"hS", 34));

      UsePack(nil);
    }
  printf(gFail ? "HEADERKINDS FAIL\n" : "HEADERKINDS OK\n");
  return gFail ? 1 : 0;
}
