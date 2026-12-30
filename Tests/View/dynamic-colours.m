/* Dynamic colours through light -> dark -> light, with synthetic colours.
   A "flip" changes System colour-list keys and posts
   NSSystemColorsDidChangeNotification, as a light/dark switch does; pack
   tokens that are -tr-system(key, fallback) follow it. Checked by the
   control's textColor and by the ink drawn on screen.
   - two packs naming the same tokens: registration order, no residue, and a
     registered pack over the user's built-in pack (NeXT);
   - caption, dim (and the fallback status bar's text, where the line has
     <status-bar>) under nested --tr-muted overrides: kinds take the
     nearest ancestor's value; a pack component's text keeps the pack's
     (recorded baseline);
   - class, inline and container colours vs pack tokens and overridden tokens;
   - removing an override class returns to the nearest ancestor's value
     (where the line has -setTrellisClass:enabled:forSubview:);
   - a view out of the window during a flip, added back or reused elsewhere,
     shows the colours of now;
   - cycles and missing fallbacks keep their error texts.
   Prints DYNCOLOURS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

NSColor *TRColorFromCSS(NSString *css);
static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void)
{
  for (int i = 0; i < 5; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static NSString *Hex(NSColor *c)
{
  NSColor *r = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (r == nil) return @"(none)";
  return [NSString stringWithFormat: @"#%02x%02x%02x", (int)lround([r redComponent] * 255),
          (int)lround([r greenComponent] * 255), (int)lround([r blueComponent] * 255)];
}
static NSView *Find(NSView *v, NSString *ident)
{
  if ([[v identifier] isEqualToString: ident]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, ident); if (f) return f; }
  return nil;
}
static NSTextField *Text(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return (NSTextField *)v;
  for (NSView *s in [v subviews]) { NSTextField *f = Text(s, text); if (f) return f; }
  return nil;
}
static TRBoxView *Load(NSString *src, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"dyn.trellis" error: err];
  return d ? [TRLoader loadDocument: d owner: nil error: err] : nil;
}
static TRRolePack *Pack(NSString *name, NSString *tokens)
{
  NSError *e = nil;
  TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
      @"<components roles-version=\"%ld\"><theme-tokens>%@</theme-tokens></components>", (long)TRRolesVersion, tokens]
                                                  name: name error: &e];
  if (p == nil) printf("     pack %s: %s\n", [name UTF8String], [[e localizedDescription] UTF8String]);
  return p;
}
static NSString *Colour(NSView *root, NSString *ident)
{
  NSView *v = Find(root, ident);
  return [v respondsToSelector: @selector(textColor)] ? Hex([(NSTextField *)v textColor]) : @"(absent)";
}

static NSWindow *gW;
static TRBoxView *gRoot;
/* The text's ink: the pixel in the view farthest from the view's corner
   pixel, and how many pixels differ clearly from it. */
static NSString *Ink(NSView *v, int *count)
{
  *count = 0;
  if (v == nil || [v window] != gW) return @"(off-window)";
  [gW display];
  NSRect r = [v convertRect: [v bounds] toView: gRoot];
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  NSColor *bg = [[rep colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSColor *best = nil;
  double bd = -1;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        double d = fabs([c redComponent] - [bg redComponent]) + fabs([c greenComponent] - [bg greenComponent])
                 + fabs([c blueComponent] - [bg blueComponent]);
        if (d > 0.3) (*count)++;
        if (d > bd) { bd = d; best = c; }
      }
  return Hex(best);
}
static BOOL Near(NSString *a, NSString *b)
{
  if ([a length] != 7 || [b length] != 7) return NO;
  for (int i = 0; i < 3; i++)
    {
      unsigned x = 0, y = 0;
      [[NSScanner scannerWithString: [a substringWithRange: NSMakeRange(1 + i * 2, 2)]] scanHexInt: &x];
      [[NSScanner scannerWithString: [b substringWithRange: NSMakeRange(1 + i * 2, 2)]] scanHexInt: &y];
      if (abs((int)x - (int)y) > 16) return NO;
    }
  return YES;
}
/* Colour and ink both what's expected; one matrix line for the report. */
static void Shows(const char *phase, NSString *ident, NSString *source, NSString *want)
{
  NSView *v = Find(gRoot, ident);
  NSString *tc = Colour(gRoot, ident);
  int n = 0;
  NSString *ink = Ink(v, &n);
  printf("     MATRIX %-12s %-14s %-34s want %s textColor %s ink %s (%d px)\n", phase, [ident UTF8String],
         [source UTF8String], [want UTF8String], [tc UTF8String], [ink UTF8String], n);
  Expect([[NSString stringWithFormat: @"%s: %@ (%@) is %@ (colour and ink)", phase, ident, source, want] UTF8String],
         [tc isEqualToString: want] && Near(ink, want) && n > 20);
}
static void SetSys(NSString *k, NSString *hex)
{
  [[NSColorList colorListNamed: @"System"] setColor: TRColorFromCSS(hex) forKey: k];
}
static void Flip(BOOL dark)
{
  SetSys(@"TRDynA", dark ? @"#ff6666" : @"#cc0000");
  SetSys(@"TRDynB", dark ? @"#6666ff" : @"#0000cc");
  SetSys(@"TRDynM", dark ? @"#66ff66" : @"#008800");
  [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
  Turn();
  [gRoot layoutTrellis];
  Turn();
}
static NSString *LoadError(NSString *src)
{
  NSError *e = nil;
  TRBoxView *r = Load(src, &e);
  return r ? [@"loaded " stringByAppendingString: Colour(r, @"t")] : [e localizedDescription];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *theme = [TRRolePack activeThemeName];
      NSError *err = nil;
      NSString *doc = @"<column><label id=\"t\" style=\"color: var(--tr-zz)\">t</label></column>";

      /* 1. Two packs, same token names, different values; order. */
      [TRRolePack registerPack: Pack(@"A", @"--tr-zz: #110000; --tr-only-a: #00aa00") forTheme: theme];
      TRBoxView *d1 = Load(doc, &err);
      [TRRolePack registerPack: Pack(@"B", @"--tr-zz: #000011; --tr-only-b: #0000aa") forTheme: theme];
      TRBoxView *d2 = Load(doc, &err);
      NSDictionary *tok = [TRRolePack themeTokensForActiveTheme];
      Expect("packs A then B: B's value for the shared name", [Colour(d2, @"t") isEqualToString: @"#000011"]);
      Expect("...and none of A's own tokens left", tok[@"--tr-only-a"] == nil && [tok[@"--tr-only-b"] isEqualToString: @"#0000aa"]);
      Expect("...a document loaded under A keeps A's value (resolved at its load)", [Colour(d1, @"t") isEqualToString: @"#110000"]);
      [TRRolePack registerPack: Pack(@"A2", @"--tr-zz: #110000; --tr-only-a: #00aa00") forTheme: theme];
      TRBoxView *d3 = Load(doc, &err);
      tok = [TRRolePack themeTokensForActiveTheme];
      Expect("A again: A's value, none of B's tokens left", [Colour(d3, @"t") isEqualToString: @"#110000"] && tok[@"--tr-only-b"] == nil);
      /* A registered pack over the user's built-in pack (both name --tr-muted). */
      /* Base 1.31.1 refuses a volatile domain whose name exists (NSArgumentDomain
         always does): keep the launch arguments, remove, then set; restored below. */
      NSUserDefaults *trUD = [NSUserDefaults standardUserDefaults];
      NSDictionary *trArgs = [[trUD volatileDomainForName: NSArgumentDomain] copy] ?: @{};
      NSMutableDictionary *trVol = [trArgs mutableCopy];
      trVol[@"TrellisRolePack"] = @"NeXT";
      [trUD removeVolatileDomainForName: NSArgumentDomain];
      [trUD setVolatileDomain: trVol forName: NSArgumentDomain];
      NSString *cap = @"<column><label id=\"c\" kind=\"caption\">c</label></column>";
      [TRRolePack registerPack: Pack(@"M", @"--tr-muted: #aa0000") forTheme: theme];
      TRBoxView *d4 = Load(cap, &err);
      NSString *withM = Colour(d4, @"c");
      [TRRolePack registerPack: nil forTheme: theme];
      TRBoxView *d5 = Load(cap, &err);
      NSString *nextOnly = Colour(d5, @"c");
      NSString *nextMuted = [TRRolePack builtinPackNamed: @"NeXT"].themeTokens[@"--tr-muted"];
      [trUD removeVolatileDomainForName: NSArgumentDomain];
      [trUD setVolatileDomain: trArgs forName: NSArgumentDomain];
      printf("     NeXT + M caption %s; NeXT alone %s (NeXT's --tr-muted %s)\n", [withM UTF8String], [nextOnly UTF8String],
             [nextMuted UTF8String] ?: "-");
      Expect("a registered pack beats the user's built-in pack for a shared token", [withM isEqualToString: @"#aa0000"]);
      Expect("...and without it the built-in pack's value shows", nextMuted != nil && [nextOnly isEqualToString: Hex(TRColorFromCSS(nextMuted))]);

      /* 2-4. One window: dynamic tokens, statics, nested overrides. */
      SetSys(@"TRDynA", @"#cc0000"); SetSys(@"TRDynB", @"#0000cc"); SetSys(@"TRDynM", @"#008800");
      [TRRolePack registerPack: Pack(@"dyn", @"--tr-dyn: -tr-system(TRDynA, #808080); --tr-muted: -tr-system(TRDynM, #777777)") forTheme: theme];
      BOOL hasStatusBar = Load(@"<column><status-bar text=\"s\"></status-bar></column>", &err) != nil;
      NSString *sb = hasStatusBar
        ? @"<status-bar text=\"SB0\"></status-bar>"
          @"<column style=\"--tr-muted: #aa00aa\"><status-bar text=\"SB1\"></status-bar>"
          @"<row style=\"--tr-muted: #00aaaa\"><status-bar text=\"SB2\"></status-bar></row></column>"
        : @"";
      gRoot = Load([NSString stringWithFormat:
        @"<column style=\"padding: 6px; gap: 2px; font-size: 18px; font-weight: bold\">"
        @"<style>.c { color: #aa5500 }</style>"
        @"<label id=\"pack\" style=\"color: var(--tr-dyn)\">Pack</label>"
        @"<label id=\"cls\" class=\"c\">Class</label>"
        @"<label id=\"inl\" style=\"color: #0055aa\">Inline</label>"
        @"<label id=\"plain\">Plain</label>"
        @"<column style=\"color: #aa0000\"><label id=\"inh\">Inherit</label></column>"
        @"<column id=\"ovbox\" style=\"--tr-dyn: #00aa00\"><label id=\"ovr\" style=\"color: var(--tr-dyn)\">Over</label></column>"
        @"<column style=\"--tr-dyn: -tr-system(TRDynB, #444444)\"><label id=\"ovrs\" style=\"color: var(--tr-dyn)\">OverSys</label></column>"
        @"<label id=\"cap\" kind=\"caption\">Caption</label><label id=\"dim\" kind=\"dim\">Dim</label>"
        @"<column style=\"--tr-muted: #aa00aa\"><label id=\"capo\" kind=\"caption\">CapO</label>"
        @"  <row style=\"--tr-muted: #00aaaa\"><label id=\"dimi\" kind=\"dim\">DimI</label>"
        @"    <column><label id=\"capi\" kind=\"caption\">CapI</label></column></row>"
        @"  <label id=\"dimo\" kind=\"dim\">DimO</label></column>"
        @"%@"
        @"<column id=\"holder\"><column id=\"det\"><label id=\"detl\" style=\"color: var(--tr-dyn)\">Detach</label></column></column>"
        @"</column>", sb], &err);
      if (gRoot == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      if (hasStatusBar)
        {
          /* The fallback's status-bar text has no id of its own per bar: name them. */
          [Text(gRoot, @"SB0") setIdentifier: @"sb0"];
          [Text(gRoot, @"SB1") setIdentifier: @"sb1"];
          [Text(gRoot, @"SB2") setIdentifier: @"sb2"];
        }
      else printf("     (this line has no <status-bar>: its checks don't apply)\n");
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 760) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      [gW setContentView: gRoot];
      [gRoot layoutTrellis];
      [gW orderFront: nil];
      Turn();
      NSString *plain = Colour(gRoot, @"plain");
      for (int phase = 0; phase < 3; phase++)
        {
          BOOL dark = phase == 1;
          const char *ph = phase == 0 ? "light" : (dark ? "dark" : "light again");
          if (phase > 0) Flip(dark);
          Shows(ph, @"pack", @"var(--tr-dyn) pack -tr-system", dark ? @"#ff6666" : @"#cc0000");
          Shows(ph, @"cls", @"class rule #aa5500", @"#aa5500");
          Shows(ph, @"inl", @"inline #0055aa", @"#0055aa");
          Shows(ph, @"ovr", @"ancestor --tr-dyn #00aa00", @"#00aa00");
          Shows(ph, @"ovrs", @"ancestor --tr-dyn -tr-system B", dark ? @"#6666ff" : @"#0000cc");
          Shows(ph, @"cap", @"caption, pack --tr-muted", dark ? @"#66ff66" : @"#008800");
          Shows(ph, @"dim", @"dim, pack --tr-muted", dark ? @"#66ff66" : @"#008800");
          Shows(ph, @"capo", @"caption, outer --tr-muted", @"#aa00aa");
          Shows(ph, @"dimo", @"dim after inner, outer", @"#aa00aa");
          Shows(ph, @"dimi", @"dim, inner --tr-muted", @"#00aaaa");
          Shows(ph, @"capi", @"caption below inner", @"#00aaaa");
          if (hasStatusBar)
            {
              Shows(ph, @"sb0", @"status bar, pack --tr-muted", dark ? @"#66ff66" : @"#008800");
              /* Baseline (recorded, not endorsed): a component's template
                 sees the document root's tokens, not its use site's
                 ancestors', so a nested --tr-muted doesn't reach the
                 status bar's text: it keeps the pack's (dynamic) value. */
              Shows(ph, @"sb1", @"status bar, outer (baseline: pack)", dark ? @"#66ff66" : @"#008800");
              Shows(ph, @"sb2", @"status bar, inner (baseline: pack)", dark ? @"#66ff66" : @"#008800");
            }
          /* color inherits from the enclosing box since 0.14 (color-inherit.m);
             before, a label keeps the plain colour. Either way it holds
             through the flips. */
          NSString *inh = Colour(gRoot, @"inh");
          if (phase == 0) printf("     color in a coloured column: %s\n", [inh isEqualToString: plain] ? "not inherited (this line)" : "inherited (0.14)");
          Expect([[NSString stringWithFormat: @"%s: a label in a #aa0000 column: inherited, or the plain colour, and unchanged by flips", ph] UTF8String],
                 [inh isEqualToString: @"#aa0000"] || [inh isEqualToString: plain]);
        }

      if (hasStatusBar)
        {
          /* Baseline (recorded, not endorsed): not even the document
             root's --tr-muted reaches a pack component's text: the pack's
             templates resolve in the pack's own scope. */
          TRBoxView *rr = Load(@"<column style=\"--tr-muted: #aa00aa\"><status-bar text=\"R\"></status-bar></column>", &err);
          NSString *rc = rr ? Hex([Text(rr, @"R") textColor]) : @"(load failed)";
          printf("     status bar under a root --tr-muted #aa00aa: %s\n", [rc UTF8String]);
          Expect("baseline: a root --tr-muted doesn't reach the fallback status bar's text (pack value)", [rc isEqualToString: @"#008800"]);
        }

      /* 5. Out of the window during a flip; added back; reused elsewhere. */
      NSView *det = Find(gRoot, @"det");
      TRBoxView *holder = (TRBoxView *)Find(gRoot, @"holder");
      [det removeFromSuperview];
      Flip(YES);
      [holder addSubview: det];
      [gRoot layoutTrellis];
      Turn();
      Shows("re-added", @"detl", @"out of window during flip", @"#ff6666");
      [det removeFromSuperview];
      Flip(NO);
      [(TRBoxView *)Find(gRoot, @"ovbox") addSubview: det];
      [gRoot layoutTrellis];
      Turn();
      Shows("reused", @"detl", @"moved under --tr-dyn #00aa00", @"#cc0000");
      printf("     (a moved view keeps the tokens it resolved at load: --tr-dyn from the pack, not the new parent's)\n");

      /* Removing an override returns to the nearest ancestor's value. */
      if ([gRoot respondsToSelector: @selector(setTrellisClass:enabled:forSubview:)])
        {
          TRBoxView *r = Load(@"<column style=\"--tr-muted: #00aa00\"><style>.ov { --tr-muted: #0000aa }</style>"
                              @"<column id=\"in\" class=\"ov\"><label id=\"c\" kind=\"caption\">c</label></column></column>", &err);
          TRBoxView *r2 = Load(@"<column><style>.ov { --tr-muted: #0000aa }</style>"
                               @"<column id=\"in\" class=\"ov\"><label id=\"c\" kind=\"caption\">c</label></column></column>", &err);
          SEL s = @selector(setTrellisClass:enabled:forSubview:);
          void (*toggle)(id, SEL, NSString *, BOOL, NSView *) = (void (*)(id, SEL, NSString *, BOOL, NSView *))[r methodForSelector: s];
          NSString *with = Colour(r, @"c");
          toggle(r, s, @"ov", NO, Find(r, @"in"));
          NSString *without = Colour(r, @"c");
          toggle(r, s, @"ov", YES, Find(r, @"in"));
          NSString *back = Colour(r, @"c");
          toggle(r2, s, @"ov", NO, Find(r2, @"in"));
          NSString *toTheme = Colour(r2, @"c");
          printf("     class override: with %s, removed %s, back %s; no outer, removed %s\n", [with UTF8String],
                 [without UTF8String], [back UTF8String], [toTheme UTF8String]);
          Expect("removing an override class returns to the ancestor's value, and adding it back restores it",
                 [with isEqualToString: @"#0000aa"] && [without isEqualToString: @"#00aa00"] && [back isEqualToString: @"#0000aa"]);
          Expect("with no ancestor override, removal returns to the theme's (light) token", [toTheme isEqualToString: @"#008800"]);
          /* The removed-to-theme view, out of a window, then shown after a flip. */
          Flip(YES);
          NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(400, 0, 200, 100) styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered defer: NO];
          [w2 setReleasedWhenClosed: NO];
          [w2 setContentView: r2];
          Turn();
          Expect("...and a tree first put in a window after a flip shows the dark token", [Colour(r2, @"c") isEqualToString: @"#66ff66"]);
          [w2 close];
          Flip(NO);
        }
      else printf("     (this line has no -setTrellisClass:enabled:forSubview:: removal checks don't apply)\n");

      /* 6. Cycles and missing fallbacks: today's error texts, unchanged. */
      NSString *undefA = @"dyn.trellis:1:%d: <label>: var(--a) is not defined here (define it on this element or an ancestor, or give a fallback)";
      Expect("a self cycle: its use is undefined",
             [LoadError(@"<column style=\"--a: var(--a)\"><label id=\"t\" style=\"color: var(--a)\">t</label></column>") isEqualToString: [NSString stringWithFormat: undefA, 31]]);
      Expect("a three-token cycle: its use is undefined",
             [LoadError(@"<column style=\"--a: var(--b); --b: var(--c); --c: var(--a)\"><label id=\"t\" style=\"color: var(--a)\">t</label></column>") isEqualToString: [NSString stringWithFormat: undefA, 61]]);
      Expect("a cycle used with a fallback takes the fallback",
             [LoadError(@"<column style=\"--a: var(--b); --b: var(--a)\"><label id=\"t\" style=\"color: var(--a, #00aa00)\">t</label></column>") isEqualToString: @"loaded #00aa00"]);
      Expect("missing, no fallback: names it",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--nope)\">t</label></column>") isEqualToString:
               @"dyn.trellis:1:9: <label>: var(--nope) is not defined here (define it on this element or an ancestor, or give a fallback)"]);
      Expect("missing with a missing fallback: names the fallback's",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--nope, var(--nor))\">t</label></column>") isEqualToString:
               @"dyn.trellis:1:9: <label>: var(--nor) is not defined here (define it on this element or an ancestor, or give a fallback)"]);
      Expect("nested fallbacks resolve",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--nope, var(--nor, #00aa00))\">t</label></column>") isEqualToString: @"loaded #00aa00"]);
      NSString *chain = @"--v0: #00aa00";
      for (int i = 1; i < 20; i++) chain = [chain stringByAppendingFormat: @"; --v%d: var(--v%d)", i, i - 1];
      Expect("a 20-token chain resolves",
             [LoadError([NSString stringWithFormat: @"<column style=\"%@\"><label id=\"t\" style=\"color: var(--v19)\">t</label></column>", chain]) isEqualToString: @"loaded #00aa00"]);
      /* Recorded as today's behaviour (not endorsed): an invalid colour in a
         fallback, and an unclosed var(, load and draw the default colour. */
      NSString *bad = LoadError(@"<column><label id=\"t\" style=\"color: var(--nope, notacolour)\">t</label></column>");
      NSString *unclosed = LoadError(@"<column><label id=\"t\" style=\"color: var(--nope\">t</label></column>");
      printf("     invalid fallback colour: %s; unclosed var(: %s\n", [bad UTF8String], [unclosed UTF8String]);
      Expect("baseline: an invalid fallback colour and an unclosed var( load (no error)", [bad hasPrefix: @"loaded"] && [unclosed hasPrefix: @"loaded"]);
      TRRolePack *cyc = Pack(@"cyc", @"--tr-p: var(--tr-q); --tr-q: var(--tr-p); --tr-m: var(--tr-nothing)");
      Expect("a pack whose tokens cycle still loads (its uses fail)", cyc != nil);
      [TRRolePack registerPack: cyc forTheme: theme];
      Expect("using a pack's cyclic token: \"a cycle\"",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--tr-p)\">t</label></column>") isEqualToString: @"dyn.trellis:1:9: <label>: var(): a cycle"]);
      Expect("baseline: a pack's cyclic token with a fallback is still \"a cycle\" (unlike a document's)",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--tr-p, #00aa00)\">t</label></column>") isEqualToString: @"dyn.trellis:1:9: <label>: var(): a cycle"]);
      Expect("using a pack token that names a missing one: names the missing one",
             [LoadError(@"<column><label id=\"t\" style=\"color: var(--tr-m)\">t</label></column>") isEqualToString:
               @"dyn.trellis:1:9: <label>: var(--tr-nothing) is not defined here (define it on this element or an ancestor, or give a fallback)"]);
      [TRRolePack registerPack: nil forTheme: theme];
      [gW close];
      printf("DYNCOLOURS %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
