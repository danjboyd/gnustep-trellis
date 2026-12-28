/* Token resolution controls: what any reuse of token work must keep.
   Baseline behaviour, recorded before optimizing (goal #2984):
   - an app's own value for a pack token wins inside the app's tree for its
     styles and the pack's kinds (dynamic, not inlined at pack load); a pack
     component's template keeps the pack's value (expanded as its own
     document: baseline, recorded);
   - a new pack for the theme (a theme switch) gives new documents its value;
   - a cycle of tokens fails the load (its use reported undefined);
   - nested fallbacks resolve (var(--a, var(--b, #0000ff)));
   - an invalid value fails with the element's line;
   - two packs for one theme naming the same token: the registered pack wins;
   - a pack's own token is in scope while its components are checked, and
     gone after (not leaked into later documents).
   Prints TOKENCONTROLS OK. */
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
static NSString *Hex(NSColor *c)
{
  NSColor *r = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (r == nil) return @"(none)";
  return [NSString stringWithFormat: @"#%02x%02x%02x", (int)lround([r redComponent] * 255),
          (int)lround([r greenComponent] * 255), (int)lround([r blueComponent] * 255)];
}
static NSTextField *Field(NSView *root, NSString *ident)
{
  return (NSTextField *)[TRLoader viewWithIdentifier: ident inView: root];
}
static NSTextField *Text(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return (NSTextField *)v;
  for (NSView *s in [v subviews]) { NSTextField *f = Text(s, text); if (f) return f; }
  return nil;
}
static TRBoxView *Load(NSString *src, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"controls.trellis" error: err];
  return d ? [TRLoader loadDocument: d owner: nil error: err] : nil;
}
static TRRolePack *Pack(NSString *tokens, NSString *extra)
{
  NSError *e = nil;
  TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
      @"<components roles-version=\"%ld\"><theme-tokens>%@</theme-tokens>"
      @"<kind element=\"label\" name=\"caption\">color: var(--tr-zz)</kind>%@</components>",
      (long)TRRolesVersion, tokens, extra ?: @""] name: @"controls-pack" error: &e];
  if (p == nil) printf("     pack: %s\n", [[e localizedDescription] UTF8String]);
  return p;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *theme = [TRRolePack activeThemeName];
      NSError *err = nil;

      /* A pack for the active theme with --tr-zz, used by a kind. */
      [TRRolePack registerPack: Pack(@"--tr-zz: #ff0000", nil) forTheme: theme];
      TRBoxView *r = Load(@"<column><label id=\"a\" kind=\"caption\">Pack</label><label id=\"b\" style=\"color: var(--tr-zz)\">Doc</label></column>", &err);
      printf("     pack: kind %s, doc %s (load %s)\n", [Hex([Field(r, @"a") textColor]) UTF8String], [Hex([Field(r, @"b") textColor]) UTF8String], r ? "ok" : [[err localizedDescription] UTF8String]);
      Expect("the pack's token reaches its kind and the document", r && [Hex([Field(r, @"a") textColor]) isEqualToString: @"#ff0000"]
             && [Hex([Field(r, @"b") textColor]) isEqualToString: @"#ff0000"]);

      /* The app's own value wins in its tree, for the pack's kind too. */
      r = Load(@"<column style=\"--tr-zz: #00ff00\"><label id=\"a\" kind=\"caption\">Pack</label><label id=\"b\" style=\"color: var(--tr-zz)\">Doc</label></column>"
               , &err);
      if (r == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      printf("     app override: kind %s, doc %s\n", [Hex([Field(r, @"a") textColor]) UTF8String], [Hex([Field(r, @"b") textColor]) UTF8String]);
      Expect("an app's value for a pack token wins for the document's own styles",
             r && [Hex([Field(r, @"b") textColor]) isEqualToString: @"#00ff00"]);
      Expect("...and for the pack's kind inside that tree",
             r && [Hex([Field(r, @"a") textColor]) isEqualToString: @"#00ff00"]);

      /* ...and for the pack's component templates (expanded in the app's tree). */
      [TRRolePack registerPack: Pack(@"--tr-zz: #ff0000",
          @"<component name=\"kbd\"><prop name=\"text\" type=\"string\"/><row><label style=\"color: var(--tr-zz)\">{text}</label></row></component>")
                      forTheme: theme];
      r = Load(@"<column><kbd text=\"K1\"/><row style=\"--tr-zz: #00ff00\"><kbd text=\"K2\"/></row></column>", &err);
      if (r == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      printf("     component: outside %s, inside override %s\n", [Hex([Text(r, @"K1") textColor]) UTF8String], [Hex([Text(r, @"K2") textColor]) UTF8String]);
      /* Baseline (recorded, not endorsed): a component's template is
         expanded as a document of its own, so an ancestor's value for a
         token does not reach it; it sees the pack's/built-in value. Kinds
         (above) do take the app's value. A reuse change must keep both. */
      Expect("a pack component uses the pack's token (outside an override)",
             r && [Hex([Text(r, @"K1") textColor]) isEqualToString: @"#ff0000"]);
      Expect("baseline: an ancestor's override doesn't reach a component's template (pack value)",
             r && [Hex([Text(r, @"K2") textColor]) isEqualToString: @"#ff0000"]);

      /* A theme switch: a new pack, new documents see its value. */
      [TRRolePack registerPack: Pack(@"--tr-zz: #0000ff", nil) forTheme: theme];
      r = Load(@"<column><label id=\"a\" kind=\"caption\">Pack</label><label id=\"b\" style=\"color: var(--tr-zz)\">Doc</label></column>", &err);
      Expect("after a new pack, new documents get its value",
             r && [Hex([Field(r, @"a") textColor]) isEqualToString: @"#0000ff"] && [Hex([Field(r, @"b") textColor]) isEqualToString: @"#0000ff"]);

      /* A cycle fails, saying so. */
      err = nil;
      r = Load(@"<column style=\"--x: var(--y); --y: var(--x)\"><label style=\"color: var(--x)\">C</label></column>", &err);
      printf("     cycle: %s\n", [[err localizedDescription] UTF8String] ?: "(loaded)");
      /* Baseline: the cyclic definitions are dropped, so the use is undefined. */
      Expect("a token cycle fails the load (the use is reported undefined)", r == nil
             && ([[err localizedDescription] rangeOfString: @"cycle"].location != NSNotFound
                 || [[err localizedDescription] rangeOfString: @"var(--x) is not defined"].location != NSNotFound));

      /* Nested fallbacks. */
      r = Load(@"<column><label id=\"n\" style=\"color: var(--nope, var(--nor, #0000ff))\">N</label></column>", &err);
      Expect("nested fallbacks resolve", r && [Hex([Field(r, @"n") textColor]) isEqualToString: @"#0000ff"]);

      /* An invalid value fails with the element's line. */
      err = nil;
      r = Load(@"<column>\n<label>ok</label>\n<label style=\"--bad: 12px; width: var(--bad) var(--bad) var(--bad)\">x</label>\n</column>", &err);
      printf("     invalid: %s\n", [[err localizedDescription] UTF8String] ?: "(loaded)");
      Expect("an invalid value after var() fails with its line", r == nil && [[err localizedDescription] rangeOfString: @":3:"].location != NSNotFound);

      /* An invalid value in a pack's component fails the pack. */
      err = nil;
      TRRolePack *bad = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
          @"<components roles-version=\"%ld\"><theme-tokens>--tr-zz: 12px</theme-tokens>\n"
          @"<component name=\"kbd\"><prop name=\"text\" type=\"string\"/><row><label style=\"width: var(--tr-zz) var(--tr-zz) var(--tr-zz)\">{text}</label></row></component>"
          @"</components>", (long)TRRolesVersion] name: @"bad-pack" error: &err];
      printf("     bad pack: %s\n", [[err localizedDescription] UTF8String] ?: "(loaded)");
      Expect("a pack whose component misuses its own token fails, with a line", bad == nil && [[err localizedDescription] rangeOfString: @"bad-pack:"].location != NSNotFound);

      /* Its token was scoped to its load. */
      NSDictionary *bi = [TRMarkupDocument builtinCustomProperties];
      Expect("a pack's own token is not left in the built-ins after its load", [bi[@"--tr-zz"] isEqualToString: @"#0000ff"]);

      /* Two packs, one token name: the registered pack wins over the theme's. */
      Expect("two packs naming one token: the registered pack's value",
             [[TRRolePack themeTokensForActiveTheme][@"--tr-zz"] isEqualToString: @"#0000ff"]);
      [TRRolePack registerPack: nil forTheme: theme];
      Expect("with the registered pack gone, the token goes with it", [TRRolePack themeTokensForActiveTheme][@"--tr-zz"] == nil);

      printf("TOKENCONTROLS %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
