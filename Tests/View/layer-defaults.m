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

      /* The theme's pack: a label kind that sets a width only. */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><kind element=\"label\" name=\"big\">width: 90px</kind></components>"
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
        @"<label id=\"a\" kind=\"big\">a</label>"
        @"<label id=\"b\" kind=\"big\">b</label>"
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
                           @"<label id=\"e\" kind=\"big\">e</label>");
      NSSize e = SizeOf(b2, @"e");
      Expect("property by property: width from the pack, height from @layer defaults (e: 90x33)",
             fabs(e.width - 90) < 0.5 && fabs(e.height - 33) < 0.5);

      /* @theme inside it, and it inside @theme. */
      NSString *t = [TRRolePack activeThemeName];
      TRBoxView *b3 = Load([NSString stringWithFormat:
        @"@layer defaults { @theme %@ { #f { height: 34px } } @theme NoSuchTheme { #f { height: 80px } } }"
        @"@theme %@ { @layer defaults { #g { width: 44px; height: 35px } } }", t, t],
                           @"<label id=\"f\">f</label><label id=\"g\" kind=\"big\">g</label>");
      Expect("@theme inside @layer defaults applies under that theme (f: height 34)", fabs(SizeOf(b3, @"f").height - 34) < 0.5);
      Expect("@layer defaults inside @theme stays below the pack (g: 90x35)",
             fabs(SizeOf(b3, @"g").width - 90) < 0.5 && fabs(SizeOf(b3, @"g").height - 35) < 0.5);

      /* Inline style= beats everything, as before. */
      TRBoxView *b4 = Load(@"@layer defaults { #h { width: 50px } }",
                           @"<label id=\"h\" kind=\"big\" style=\"width: 60px\">h</label>");
      Expect("style= beats the pack and @layer defaults (h: width 60)", fabs(SizeOf(b4, @"h").width - 60) < 0.5);

      /* Large stylesheets are parsed once and shared: the layer survives. */
      NSMutableString *big = [NSMutableString stringWithString: @"@layer defaults { #i { width: 50px; height: 36px } }"];
      for (int k = 0; k < 120; k++) [big appendFormat: @".unused-class-%d { min-width: %dpx }", k, k];
      TRBoxView *b5 = Load(big, @"<label id=\"i\" kind=\"big\">i</label><label id=\"j\" class=\"j\">j</label>");
      TRBoxView *b6 = Load(big, @"<label id=\"i\" kind=\"big\">i</label>");
      Expect("in a shared (large) stylesheet the layer still sits below the pack (i: 90x36, twice)",
             fabs(SizeOf(b5, @"i").width - 90) < 0.5 && fabs(SizeOf(b5, @"i").height - 36) < 0.5
             && fabs(SizeOf(b6, @"i").width - 90) < 0.5 && fabs(SizeOf(b6, @"i").height - 36) < 0.5);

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
