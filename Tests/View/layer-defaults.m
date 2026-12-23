/* @layer defaults { ... } (0.14): an app's own look, below the active
   theme's pack. Its rules come after Trellis's element defaults and
   before the pack's kind= declarations, property by property, so a theme
   that styles a kind keeps its look and the app's defaults fill in what
   the pack leaves alone. The app's ordinary rules still beat the pack.
   aimanager-next asked for it (one app, Adwaita and Cromatica).
   Prints LAYER-DEFAULTS OK. */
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

static NSString *LoadError(NSString *css)
{
  NSError *err = nil;
  NSString *src = [NSString stringWithFormat: @"<column><style>%@</style><label id=\"a\">x</label></column>", css];
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  return doc ? nil : ([err localizedDescription] ?: @"(no message)");
}

static TRBoxView *Load(NSString *css, NSString *body)
{
  NSError *err = nil;
  NSString *src = [NSString stringWithFormat: @"<column><style>%@</style>%@</column>", css, body];
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"l.trellis" error: &err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
  if (b == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  [b setFrame: NSMakeRect(0, 0, 400, 300)];
  [b layoutTrellis];
  return b;
}

static NSSize SizeOf(TRBoxView *b, NSString *ident)
{
  NSView *v = b ? [TRLoader viewWithIdentifier: ident inView: b] : nil;
  return v ? [v frame].size : NSMakeSize(-1, -1);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;

      /* The theme's pack: a label kind that sets a width and a colour. */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><kind element=\"label\" name=\"caption\">width: 90px; color: #008000</kind></components>"
                                                       name: @"layer test pack" error: &err];
      if (p == nil) { printf("FAIL pack: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];

      TRBoxView *b = Load(
        @"@layer defaults {"
        @"  #a, #b, #c { width: 50px; height: 30px }"
        @"  #d { width: 70px }"
        @"}"
        @"#b { width: 40px }"
        @"label { height: 22px }",
        @"<label id=\"a\" kind=\"caption\">a</label>"
        @"<label id=\"b\" kind=\"caption\">b</label>"
        @"<label id=\"c\">c</label>"
        @"<label id=\"d\">d</label>");
      NSSize a = SizeOf(b, @"a"), bs = SizeOf(b, @"b"), c = SizeOf(b, @"c"), d = SizeOf(b, @"d");
      printf("     a %gx%g  b %gx%g  c %gx%g  d %gx%g\n", a.width, a.height, bs.width, bs.height,
             c.width, c.height, d.width, d.height);
      Expect("the pack's kind beats the app's @layer defaults (a: width 90)", fabs(a.width - 90) < 0.5);
      Expect("an ordinary rule beats the pack's kind (b: width 40)", fabs(bs.width - 40) < 0.5);
      Expect("with no kind, @layer defaults applies (c: width 50)", fabs(c.width - 50) < 0.5);
      Expect("an ordinary rule of lower specificity beats a layered one (label height 22, not 30)",
             fabs(a.height - 22) < 0.5 && fabs(c.height - 22) < 0.5);
      Expect("a layered rule still beats Trellis's element defaults (d: width 70)", fabs(d.width - 70) < 0.5);

      /* What the pack leaves alone, @layer defaults fills in, property
         by property: the kind sets the width, the layer the height. */
      TRBoxView *b2 = Load(@"@layer defaults { #e { width: 50px; height: 33px } }",
                           @"<label id=\"e\" kind=\"caption\">e</label>");
      NSSize e = SizeOf(b2, @"e");
      Expect("property by property: width from the pack, height from @layer defaults (e: 90x33)",
             fabs(e.width - 90) < 0.5 && fabs(e.height - 33) < 0.5);

      /* Paint too: the pack's colour wins over the layer's; without a
         kind the layer's colour shows. */
      TRBoxView *bp = Load(@"@layer defaults { label { color: #800000 } }",
                           @"<label id=\"pk\" kind=\"caption\">k</label><label id=\"pn\">n</label>");
      NSColor *ck = [[(NSTextField *)[TRLoader viewWithIdentifier: @"pk" inView: bp] textColor]
                      colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
      NSColor *cn = [[(NSTextField *)[TRLoader viewWithIdentifier: @"pn" inView: bp] textColor]
                      colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
      printf("     kind colour %s, plain colour %s\n", [[ck description] UTF8String], [[cn description] UTF8String]);
      Expect("the pack's kind colour beats the layer's (green, not dark red)",
             ck && [ck greenComponent] > 0.4 && [ck redComponent] < 0.1);
      Expect("without a kind the layer's colour shows (dark red)",
             cn && [cn redComponent] > 0.4 && [cn greenComponent] < 0.1);

      /* (No @theme on this line: the @theme nesting checks are on the 0.14 branch.) */

      /* Inline style= beats everything, as before. */
      TRBoxView *b4 = Load(@"@layer defaults { #h { width: 50px } }",
                           @"<label id=\"h\" kind=\"caption\" style=\"width: 60px\">h</label>");
      Expect("style= beats the pack and @layer defaults (h: width 60)", fabs(SizeOf(b4, @"h").width - 60) < 0.5);

      /* Large stylesheets are parsed once and shared: the layer survives. */
      NSMutableString *big = [NSMutableString stringWithString: @"@layer defaults { #i { width: 50px; height: 36px } }"];
      for (int k = 0; k < 120; k++) [big appendFormat: @".unused-class-%d { min-width: %dpx }", k, k];
      TRBoxView *b5 = Load(big, @"<label id=\"i\" kind=\"caption\">i</label><label id=\"j\" class=\"j\">j</label>");
      TRBoxView *b6 = Load(big, @"<label id=\"i\" kind=\"caption\">i</label>");
      Expect("in a shared (large) stylesheet the layer still sits below the pack (i: 90x36, twice)",
             fabs(SizeOf(b5, @"i").width - 90) < 0.5 && fabs(SizeOf(b5, @"i").height - 36) < 0.5
             && fabs(SizeOf(b6, @"i").width - 90) < 0.5 && fabs(SizeOf(b6, @"i").height - 36) < 0.5);

      /* A kind the theme draws (-tr-theme-style, no paint of its own):
         the layer's surface (background, border, radius, shadow) must
         not cover the theme's drawing; its text colour and metrics
         still apply. A kind without -tr-theme-style keeps the layer's
         surface. aimanager-next's Card Table under Cromatica. */
      TRRolePack *tp = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\">"
        @"<kind element=\"button\" name=\"primary\">-tr-theme-style: accent</kind>"
        @"<kind element=\"button\" name=\"secondary\">font-weight: bold</kind>"
        @"</components>" name: @"theme-drawn pack" error: &err];
      if (tp == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
      [TRRolePack registerPack: tp forTheme: [TRRolePack activeThemeName]];
      NSString *tsrc =
        @"<column><style>@layer defaults { button { background-color: #ff0000; border: 2px solid #00ff00;"
        @" border-radius: 9px; box-shadow: 0 1px 2px #000000; color: #123456; min-width: 77px } }</style>"
        @"<button id=\"p\" kind=\"primary\">P</button><button id=\"s\" kind=\"secondary\">S</button></column>";
      TRMarkupDocument *td = [TRMarkupDocument documentWithString: tsrc name: @"td.trellis" error: &err];
      TRBoxView *tb = td ? [TRLoader loadDocument: td owner: nil error: &err] : nil;
      if (tb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSString *(^decls)(NSString *) = ^NSString *(NSString *ident) {
        NSMutableArray *a = [NSMutableArray array];
        for (TRMarkupElement *el in [td allElements])
          if ([el.attributes[@"id"] isEqualToString: ident])
            for (TRMatchedDeclarations *m in [td declarationsForElement: el]) [a addObject: m.declarations];
        return [a componentsJoinedByString: @" | "];
      };
      NSString *dp = decls(@"p"), *ds = decls(@"s");
      printf("     primary: %s\n     secondary: %s\n", [dp UTF8String], [ds UTF8String]);
      Expect("theme-drawn kind: no layer background, border, radius or shadow",
             [dp rangeOfString: @"#ff0000"].location == NSNotFound && [dp rangeOfString: @"border"].location == NSNotFound
             && [dp rangeOfString: @"box-shadow"].location == NSNotFound);
      Expect("...but the layer's colour and size still apply", [dp rangeOfString: @"#123456"].location != NSNotFound
             && [dp rangeOfString: @"min-width: 77px"].location != NSNotFound);
      Expect("a kind with paint of its own keeps the layer's surface underneath",
             [ds rangeOfString: @"#ff0000"].location != NSNotFound && [ds rangeOfString: @"border-radius"].location != NSNotFound);
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      /* Tokens too (aimanager-next: "my state colours unless the theme
         has its own"): a --tr-* token set in @layer defaults gives way
         where the active pack's <theme-tokens> set it; tokens the pack
         doesn't set, and the app's own names, still apply; an ordinary
         rule still beats the pack. */
      {
        NSString *css = @"@layer defaults { column { --tr-state-info: #112233; --tr-state-error: #445566; --app-ink: #778899 } }"
                        @" .mine { --tr-state-info: #abcdef }";
        NSString *body = @"<label id=\"ti\" style=\"color: var(--tr-state-info)\">i</label>"
                         @"<label id=\"te\" style=\"color: var(--tr-state-error)\">e</label>"
                         @"<label id=\"ta\" style=\"color: var(--app-ink)\">a</label>"
                         @"<row class=\"mine\"><label id=\"tm\" style=\"color: var(--tr-state-info)\">m</label></row>";
        NSColor *(^ink)(TRBoxView *, NSString *) = ^NSColor *(TRBoxView *b, NSString *ident) {
          NSTextField *f = (NSTextField *)[TRLoader viewWithIdentifier: ident inView: b];
          return [[f textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        };
        BOOL (^is)(NSColor *, NSString *) = ^BOOL (NSColor *c, NSString *hex) {
          NSColor *w = [TRColorFromCSS(hex) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          return c && w && fabs([c redComponent] - [w redComponent]) < 0.01 && fabs([c greenComponent] - [w greenComponent]) < 0.01
            && fabs([c blueComponent] - [w blueComponent]) < 0.01;
        };
        TRBoxView *nb = Load(css, body);
        Expect("no pack token: the layer's token applies (#112233)", nb && is(ink(nb, @"ti"), @"#112233"));
        TRRolePack *tp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><theme-tokens>--tr-state-info: #00aa00;</theme-tokens></components>"
                                                          name: @"token pack" error: &err];
        [TRRolePack registerPack: tp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *pb = Load(css, body);
        NSColor *ti = pb ? ink(pb, @"ti") : nil;
        printf("     with the pack: info %.2f %.2f %.2f\n", [ti redComponent], [ti greenComponent], [ti blueComponent]);
        Expect("the pack sets the token: the pack's wins over @layer defaults (#00aa00)", pb && is(ti, @"#00aa00"));
        Expect("...a token the pack doesn't set stays the layer's (#445566)", pb && is(ink(pb, @"te"), @"#445566"));
        Expect("...the app's own names stay (#778899)", pb && is(ink(pb, @"ta"), @"#778899"));
        Expect("...and an ordinary rule still beats the pack (#abcdef)", pb && is(ink(pb, @"tm"), @"#abcdef"));
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* Misplaced or other layers are load errors. */
      NSString *e1 = LoadError(@"@layer base { #a { width: 1px } }");
      Expect("another layer name is a load error naming defaults", e1 && [e1 rangeOfString: @"@layer defaults"].location != NSNotFound);
      NSString *e2 = LoadError(@"@container (min-width: 10px) { @layer defaults { #a { width: 1px } } }");
      Expect("@layer inside @container is a load error", e2 && [e2 rangeOfString: @"top level"].location != NSNotFound);
      NSString *e3 = LoadError(@"@layer defaults { @layer defaults { #a { width: 1px } } }");
      Expect("@layer inside @layer is a load error", e3 && [e3 rangeOfString: @"top level"].location != NSNotFound);
      NSString *e4 = LoadError(@"@layer defaults { #a { colour: red } }");
      Expect("a bad declaration inside @layer defaults is reported", e4 != nil);
      NSString *e5 = LoadError(@"@layer defaults;");
      Expect("a statement @layer (no block) is a load error", e5 != nil);
      Expect("@layer defaults with a :hover rule loads", LoadError(@"@layer defaults { #a:hover { width: 2px } }") == nil);

      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf(gFail ? "LAYER-DEFAULTS FAIL\n" : "LAYER-DEFAULTS OK\n");
    }
  return gFail ? 1 : 0;
}
