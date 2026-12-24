/* TRColorFromCSS resolves var() (aimanager-next: a TRCanvasView's
   background, set in code, must follow the theme's tokens like the
   styles around it): against the token table, the active theme's pack
   included, with nested fallbacks; nil when nothing resolves.
   Prints TOKENCOLOUR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSColor *RGB(NSColor *c)
{
#ifdef GNUSTEP
  return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
}
static BOOL Same(NSColor *a, NSColor *b)
{
  a = RGB(a); b = RGB(b);
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.01 && fabs([a greenComponent] - [b greenComponent]) < 0.01
    && fabs([a blueComponent] - [b blueComponent]) < 0.01 && fabs([a alphaComponent] - [b alphaComponent]) < 0.01;
}
static NSString *Token(NSString *name) { return [TRMarkupDocument builtinCustomProperties][name]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column/>" name: @"a.trellis" error: &err] owner: nil error: &err];

      Expect("var(--tr-state-error) is the token's colour",
             Same(TRColorFromCSS(@"var(--tr-state-error)"), TRColorFromCSS(Token(@"--tr-state-error"))));
      Expect("var(--tr-surface) is the content colour (Canvas)",
             Same(TRColorFromCSS(@"var(--tr-surface)"), TRColorFromCSS(@"Canvas")));
      Expect("an unknown token takes its fallback (a colour)", Same(TRColorFromCSS(@"var(--tr-no-such, #336699)"), TRColorFromCSS(@"#336699")));
      Expect("...or a nested var() (aimanager-next's var(--tr-content, var(--tr-window)))",
             Same(TRColorFromCSS(@"var(--tr-content, var(--tr-window))"), TRColorFromCSS(Token(@"--tr-window"))));
      Expect("an unknown token without a fallback: nil", TRColorFromCSS(@"var(--tr-no-such)") == nil);
      Expect("unclosed var(): nil", TRColorFromCSS(@"var(--tr-window") == nil);
      Expect("a token that isn't a colour: nil", TRColorFromCSS(@"var(--tr-space-m)") == nil);
      Expect("--tr-content (the main work area) is --tr-window's colour unless a theme sets it",
             Same(TRColorFromCSS(@"var(--tr-content)"), TRColorFromCSS(@"var(--tr-window)")));
      Expect("--tr-inspector (a side panel) is --tr-surface's colour unless a theme sets it",
             Same(TRColorFromCSS(@"var(--tr-inspector)"), TRColorFromCSS(@"var(--tr-surface)")));
      Expect("plain colours still work", Same(TRColorFromCSS(@"#ff0000"), [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1]));

      /* The theme's pack defines the token: code gets the pack's colour. */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>--tr-content: #123456; --tr-window: #654321;</theme-tokens></components>"
                                                       name: @"token colour pack" error: &err];
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column/>" name: @"b.trellis" error: &err] owner: nil error: &err];
      Expect("a token the pack defines: the pack's colour (#123456)",
             Same(TRColorFromCSS(@"var(--tr-content, var(--tr-window))"), TRColorFromCSS(@"#123456")));
      Expect("...and a Trellis token the pack overrides: the pack's (#654321)",
             Same(TRColorFromCSS(@"var(--tr-window)"), TRColorFromCSS(@"#654321")));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      /* A pack that sets only --tr-window: --tr-content follows it. */
      p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>--tr-window: #654321; --tr-surface: #fedcba;</theme-tokens></components>"
                                         name: @"window only pack" error: &err];
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column/>" name: @"c.trellis" error: &err] owner: nil error: &err];
      Expect("a pack that sets only --tr-window: --tr-content follows it (#654321)", Same(TRColorFromCSS(@"var(--tr-content)"), TRColorFromCSS(@"#654321")));
      Expect("...and --tr-inspector follows --tr-surface (#fedcba)", Same(TRColorFromCSS(@"var(--tr-inspector)"), TRColorFromCSS(@"#fedcba")));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      /* Inside a kind, the pack's token beats Trellis's default of the
         same name (cromatic-theme's question). */
      p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>--tr-content: #123456;</theme-tokens>"
        @"<kind element=\"button\" name=\"primary\">background-color: var(--tr-content)</kind></components>"
                                         name: @"kind token pack" error: &err];
      Expect("the kind pack loads", p != nil);
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRBoxView *kr = [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column><button id=\"k\" kind=\"primary\">T</button></column>" name: @"k.trellis" error: &err] owner: nil error: &err];
      NSView *kb = [TRLoader viewWithIdentifier: @"k" inView: kr];
      NSString *kbg = [(TRBoxView *)[kb superview] nodeForSubview: kb].style.otherDeclarations[@"background-color"];
      printf("     kind's background-color: %s\n", [kbg UTF8String]);
      Expect("in a kind, var(--tr-content) is the pack's (#123456), not Trellis's default", Same(TRColorFromCSS(kbg), TRColorFromCSS(@"#123456")));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      printf(gFail ? "TOKENCOLOUR FAIL\n" : "TOKENCOLOUR OK\n");
    }
  return gFail ? 1 : 0;
}
