/* State tokens (0.14): --tr-state-<name> with -text (a solid fill and
   the text on it) and -tint with -tint-text (a pale fill and the text on
   it), for neutral, info, accent, success, warning, error, draft and
   attention. One kind list shared by roles (tag, card-heading,
   heading-kind) and apps, which a theme's pack sets in <theme-tokens>.
   Checks: every name is defined and resolves to a colour; text reads on
   its fill under the running theme (4.5:1; a tint is laid over the
   window and over Canvas first); a pack's <theme-tokens> replaces them;
   the fallback tag reads them. aimanager-next asked for them (one app,
   Adwaita and Cromatica). Prints STATETOKENS OK. */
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

static NSArray *States(void)
{
  return @[ @"neutral", @"info", @"accent", @"success", @"warning", @"error", @"draft", @"attention" ];
}

static NSColor *RGB(NSColor *c)
{
#ifdef GNUSTEP
  return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
}

/* c over the opaque background bg. */
static NSColor *Over(NSColor *c, NSColor *bg)
{
  c = RGB(c); bg = RGB(bg);
  CGFloat a = [c alphaComponent];
  return [NSColor colorWithCalibratedRed: [c redComponent] * a + [bg redComponent] * (1 - a)
                                   green: [c greenComponent] * a + [bg greenComponent] * (1 - a)
                                    blue: [c blueComponent] * a + [bg blueComponent] * (1 - a) alpha: 1];
}

static CGFloat Lum(NSColor *c)
{
  c = RGB(c);
  CGFloat v[3] = { [c redComponent], [c greenComponent], [c blueComponent] };
  for (int i = 0; i < 3; i++) v[i] = v[i] <= 0.03928 ? v[i] / 12.92 : pow((v[i] + 0.055) / 1.055, 2.4);
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
}

static CGFloat Contrast(NSColor *a, NSColor *b)
{
  CGFloat x = Lum(a), y = Lum(b);
  return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}

static NSString *Hex(NSColor *c)
{
  c = RGB(c);
  return [NSString stringWithFormat: @"#%02x%02x%02x/%.2f", (int)lround([c redComponent] * 255),
          (int)lround([c greenComponent] * 255), (int)lround([c blueComponent] * 255), [c alphaComponent]];
}

static NSColor *Token(NSString *name)
{
  NSString *v = [TRMarkupDocument builtinCustomProperties][name];
  return v ? TRColorFromCSS(v) : nil;
}

static TRBoxView *Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"st.trellis" error: &err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
  if (b == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  [b setFrame: NSMakeRect(0, 0, 400, 200)];
  [b layoutTrellis];
  return b;
}

static NSTextField *Label(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return (NSTextField *)v;
  for (NSView *s in [v subviews]) { NSTextField *f = Label(s, text); if (f) return f; }
  return nil;
}

static BOOL Same(NSColor *a, NSColor *b)
{
  a = RGB(a); b = RGB(b);
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.01 && fabs([a greenComponent] - [b greenComponent]) < 0.01
    && fabs([a blueComponent] - [b blueComponent]) < 0.01 && fabs([a alphaComponent] - [b alphaComponent]) < 0.01;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      /* A load installs the running theme's tokens. */
      Load(@"<column><label>x</label></column>");
      printf("     theme %s\n", [[TRRolePack activeThemeName] UTF8String]);

      NSDictionary *defaults = [TRMarkupDocument defaultBuiltinCustomProperties];
      NSMutableArray *missing = [NSMutableArray array], *unresolved = [NSMutableArray array];
      for (NSString *s in States())
        for (NSString *suffix in @[ @"", @"-text", @"-tint", @"-tint-text" ])
          {
            NSString *n = [NSString stringWithFormat: @"--tr-state-%@%@", s, suffix];
            if (defaults[n] == nil || [TRMarkupDocument builtinCustomProperties][n] == nil) [missing addObject: n];
            else if (Token(n) == nil) [unresolved addObject: [NSString stringWithFormat: @"%@ (%@)", n, defaults[n]]];
          }
      if ([missing count]) printf("     missing: %s\n", [[missing componentsJoinedByString: @", "] UTF8String]);
      if ([unresolved count]) printf("     not a colour: %s\n", [[unresolved componentsJoinedByString: @", "] UTF8String]);
      Expect("all 32 state tokens are defined, by default and once a theme is loaded", [missing count] == 0);
      Expect("each resolves to a colour", [missing count] == 0 && [unresolved count] == 0);

      /* Text reads on its fill. */
      NSColor *window = TRColorFromCSS(@"-tr-window-background"), *canvas = TRColorFromCSS(@"Canvas");
      NSMutableArray *low = [NSMutableArray array];
      for (NSString *s in States())
        {
          NSString *p = [@"--tr-state-" stringByAppendingString: s];
          NSColor *solid = Token(p), *text = Token([p stringByAppendingString: @"-text"]);
          NSColor *tint = Token([p stringByAppendingString: @"-tint"]), *ttext = Token([p stringByAppendingString: @"-tint-text"]);
          if (!solid || !text || !tint || !ttext || !window || !canvas) continue;
          CGFloat c1 = Contrast(text, Over(solid, window));
          CGFloat c2 = Contrast(ttext, Over(tint, window)), c3 = Contrast(ttext, Over(tint, canvas));
          printf("     %-9s solid %s text %s %.1f:1 | tint %s text %s %.1f:1 on the window, %.1f:1 on Canvas\n",
                 [s UTF8String], [Hex(solid) UTF8String], [Hex(text) UTF8String], c1,
                 [Hex(tint) UTF8String], [Hex(ttext) UTF8String], c2, c3);
          /* accent's solid pair is the theme's own AccentColor and
             AccentColorText (Adwaita's is 3.8:1): reported, not Trellis's
             to change. */
          if (c1 < 4.5 && [s isEqualToString: @"accent"]) printf("     note: the theme's own accent pair is %.1f:1\n", c1);
          else if (c1 < 4.5) [low addObject: [s stringByAppendingString: @" solid"]];
          if (c2 < 4.5 || c3 < 4.5) [low addObject: [s stringByAppendingString: @" tint"]];
        }
      if ([low count]) printf("     below 4.5:1: %s\n", [[low componentsJoinedByString: @", "] UTF8String]);
      Expect("every text token reads on its fill at 4.5:1 or better (accent's solid pair is the theme's)", [missing count] == 0 && [low count] == 0);
      Expect("tints are pale: lighter on a light window than the solid fill",
             Lum(window) < 0.5 || (Token(@"--tr-state-error-tint") && Token(@"--tr-state-error")
                                   && Lum(Over(Token(@"--tr-state-error-tint"), window)) > Lum(Over(Token(@"--tr-state-error"), window))));

      /* The fallback tag reads them: a success tag is the success tint
         and text, not the accent. */
      BOOL fallbackTag = [TRRolePack packForRole: @"tag"] == [TRRolePack fallbackPack];
      if (!fallbackTag) printf("     the theme's pack draws tag: its fallback checks are skipped\n");
      TRBoxView *tb = Load(@"<column><tag kind=\"success\">Done</tag><tag kind=\"warning\">Late</tag>"
                           @"<tag kind=\"error\">Failed</tag><tag kind=\"accent\">New</tag></column>");
      NSTextField *done = Label(tb, @"Done"), *late = Label(tb, @"Late"), *failed = Label(tb, @"Failed"), *nw = Label(tb, @"New");
      Expect("tag success: --tr-state-success-tint-text", !fallbackTag || (done && Same([done textColor], Token(@"--tr-state-success-tint-text"))));
      Expect("tag warning: --tr-state-warning-tint-text", !fallbackTag || (late && Same([late textColor], Token(@"--tr-state-warning-tint-text"))));
      Expect("tag error: --tr-state-error-tint-text", !fallbackTag || (failed && Same([failed textColor], Token(@"--tr-state-error-tint-text"))));
      Expect("tag accent stays solid: --tr-state-accent-text", !fallbackTag || (nw && Same([nw textColor], Token(@"--tr-state-accent-text"))));

      /* A theme's pack sets them, and documents and the tag follow. */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>"
        @"--tr-state-info: #1c71d8; --tr-state-info-text: #ffffff;"
        @"--tr-state-info-tint: #dbe7f9; --tr-state-info-tint-text: #1a5fb4;"
        @"--tr-state-success-tint-text: #0b6e2b;"
        @"</theme-tokens></components>" name: @"state pack" error: &err];
      if (p == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRBoxView *pb = Load(@"<column>"
                           @"<label style=\"color: var(--tr-state-info-tint-text); background-color: var(--tr-state-info-tint)\">Chip</label>"
                           @"<label style=\"color: var(--tr-state-info-text, #000000)\">Solid</label>"
                           @"<tag kind=\"success\">Shipped</tag></column>");
      NSTextField *chip = Label(pb, @"Chip"), *solid = Label(pb, @"Solid"), *shipped = Label(pb, @"Shipped");
      Expect("a pack's <theme-tokens> sets a state pair (chip text #1a5fb4)", chip && Same([chip textColor], TRColorFromCSS(@"#1a5fb4")));
      Expect("a defined state token beats a var() fallback (#ffffff, not #000000)",
             solid && Same([solid textColor], TRColorFromCSS(@"#ffffff")));
      Expect("the fallback tag follows the pack's token (#0b6e2b)", !fallbackTag || shipped && Same([shipped textColor], TRColorFromCSS(@"#0b6e2b")));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      printf(gFail ? "STATETOKENS FAIL\n" : "STATETOKENS OK\n");
    }
  return gFail ? 1 : 0;
}
