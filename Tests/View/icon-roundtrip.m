/* An icon label and a text label through light -> dark -> light under a
   theme whose pack sets --tr-font-family and a -tr-system colour token.
   Four detectors, each read from the pixels (or the font) and each shown
   to fire on a deliberate break (negative controls), so a pass means:
   - colour: the ink is the token's colour of now;
   - glyph: the icon still draws (ink pixel count within 30% of the first);
   - clipping: the ink's box is the same as the first's (within 1px);
   - font: the text keeps the theme's family (no fallback font).
   Prints ICONROUNDTRIP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRIcon.h"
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
static TRIconImageView *FindIcon(NSView *v)
{
  if ([v isKindOfClass: [TRIconImageView class]]) return (TRIconImageView *)v;
  for (NSView *s in [v subviews]) { TRIconImageView *i = FindIcon(s); if (i) return i; }
  return nil;
}
static NSTextField *FindText(NSView *v, NSString *s)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: s]) return (NSTextField *)v;
  for (NSView *c in [v subviews]) { NSTextField *f = FindText(c, s); if (f) return f; }
  return nil;
}

typedef struct { int count; NSRect box; NSColor *ink; } Reading;
static NSWindow *gW;
static TRBoxView *gRoot;
/* Ink in the view's area of the window, against the box's own
   background (the window background sampled just outside the view). */
static Reading Read(NSView *v)
{
  Reading out = { 0, NSZeroRect, nil };
  [gW display];
  NSRect r = NSInsetRect([v convertRect: [v bounds] toView: gRoot], -2, -2);
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  NSColor *bg = [[rep colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  /* Coverage relative to the ink's own contrast, so a lighter colour
     (less contrast) doesn't read as fewer pixels or a smaller box. */
  NSInteger w = [rep pixelsWide], h = [rep pixelsHigh];
  double *dist = calloc((size_t)(w * h), sizeof(double));
  double bd = 0;
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        double d = fabs([c redComponent] - [bg redComponent]) + fabs([c greenComponent] - [bg greenComponent])
                 + fabs([c blueComponent] - [bg blueComponent]);
        dist[y * w + x] = d;
        if (d > bd) { bd = d; out.ink = c; }
      }
  NSInteger minX = NSIntegerMax, minY = NSIntegerMax, maxX = -1, maxY = -1;
  for (NSInteger y = 0; bd > 0.15 && y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      if (dist[y * w + x] > 0.4 * bd)
        {
          out.count++;
          minX = MIN(minX, x); minY = MIN(minY, y); maxX = MAX(maxX, x); maxY = MAX(maxY, y);
        }
  free(dist);
  if (maxX >= 0) out.box = NSMakeRect(minX, minY, maxX - minX + 1, maxY - minY + 1);
  return out;
}
static BOOL Near(NSColor *a, NSColor *b)
{
  a = [a colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  b = [b colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.07 && fabs([a greenComponent] - [b greenComponent]) < 0.07
         && fabs([a blueComponent] - [b blueComponent]) < 0.07;
}
static BOOL SameBox(NSRect a, NSRect b)
{
  return fabs(NSMinX(a) - NSMinX(b)) <= 1 && fabs(NSMinY(a) - NSMinY(b)) <= 1
      && fabs(NSWidth(a) - NSWidth(b)) <= 1 && fabs(NSHeight(a) - NSHeight(b)) <= 1;
}
/* The four detectors: YES = this one sees a problem. */
static Reading gFirstIcon, gFirstText;
static BOOL ColourWrong(Reading r, NSString *want) { return !Near(r.ink, TRColorFromCSS(want)); }
static BOOL GlyphLost(Reading r, Reading first) { return r.count < first.count * 0.7; }
static BOOL Clipped(Reading r, Reading first) { return !SameBox(r.box, first.box); }
static BOOL FontFellBack(NSTextField *f) { return ![[[f font] familyName] isEqualToString: @"DejaVu Sans"]; }
static void Report(const char *phase, Reading i, Reading t, NSTextField *f, NSString *want, TRIconImageView *icon)
{
  printf("     MATRIX %-11s icon: image %s, ink %s, %d px, box %s | text: ink %s, %d px, box %s, font %s (want %s)\n",
         phase, [icon image] ? "yes" : "NO", [Hex(i.ink) UTF8String], i.count, [NSStringFromRect(i.box) UTF8String],
         [Hex(t.ink) UTF8String], t.count, [NSStringFromRect(t.box) UTF8String], [[[f font] familyName] UTF8String], [want UTF8String]);
}
static void SetSys(NSString *hex)
{
  [[NSColorList colorListNamed: @"System"] setColor: TRColorFromCSS(hex) forKey: @"TRIconTint"];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
  Turn();
  [gRoot layoutTrellis];
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [[NSColorList colorListNamed: @"System"] setColor: TRColorFromCSS(@"#cc0000") forKey: @"TRIconTint"];
      NSError *err = nil;
      TRRolePack *pack = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\"><theme-tokens>--tr-font-family: DejaVu Sans; --tr-tint: -tr-system(TRIconTint, #808080)</theme-tokens></components>",
        (long)TRRolesVersion] name: @"icon-pack" error: &err];
      if (pack == nil) { printf("pack: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 8px; gap: 8px\">"
        @"<label icon=\"search\" style=\"width: 32px; height: 32px; color: var(--tr-tint)\"></label>"
        @"<label style=\"font-size: 20px; font-weight: bold; color: var(--tr-tint)\">Agh</label></column>"
                                                           name: @"icon.trellis" error: &err];
      gRoot = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (gRoot == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 140) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gW setReleasedWhenClosed: NO];
      [gW setContentView: gRoot];
      [gRoot layoutTrellis];
      [gW orderFront: nil];
      Turn();
      TRIconImageView *icon = FindIcon(gRoot);
      NSTextField *text = FindText(gRoot, @"Agh");
      if (icon == nil || text == nil) { printf("no icon or text\n"); return 2; }
      gFirstIcon = Read(icon);
      gFirstText = Read(text);
      Expect("the icon draws (ink) and the text is in the theme's family",
             [icon image] != nil && gFirstIcon.count > 30 && gFirstText.count > 30 && !FontFellBack(text));

      const char *phases[] = { "light", "dark", "light again" };
      NSString *want[] = { @"#cc0000", @"#ff8080", @"#cc0000" };
      for (int p = 0; p < 3; p++)
        {
          if (p > 0) SetSys(want[p]);
          Reading i = Read(icon), t = Read(text);
          Report(phases[p], i, t, text, want[p], icon);
          Expect([[NSString stringWithFormat: @"%s: icon kept its image, draws as much ink, unclipped", phases[p]] UTF8String],
                 [icon image] != nil && !GlyphLost(i, gFirstIcon) && !Clipped(i, gFirstIcon));
          Expect([[NSString stringWithFormat: @"%s: icon and text ink are the token's colour of now", phases[p]] UTF8String],
                 !ColourWrong(i, want[p]) && !ColourWrong(t, want[p]));
          Expect([[NSString stringWithFormat: @"%s: text keeps its family and glyphs, unclipped", phases[p]] UTF8String],
                 !FontFellBack(text) && !GlyphLost(t, gFirstText) && !Clipped(t, gFirstText));
        }

      /* Negative controls: each detector fires on its own break, and the
         others don't (so a failure says which it is). */
      NSImage *keep = [icon image];
      NSColor *keepColour = [icon iconColor];
      [icon setIconColor: TRColorFromCSS(@"#0000cc")];
      Reading c = Read(icon);
      Expect("control: a changed colour is seen as colour only (glyph and box unchanged)",
             ColourWrong(c, @"#cc0000") && !GlyphLost(c, gFirstIcon) && !Clipped(c, gFirstIcon));
      [icon setIconColor: keepColour];
      [icon setImage: nil];
      Reading l = Read(icon);
      Expect("control: a lost image is seen as a lost glyph", GlyphLost(l, gFirstIcon));
      [icon setImage: keep];
      NSRect fr = [icon frame];
      [icon setFrameSize: NSMakeSize(NSWidth(fr) / 2, NSHeight(fr))];
      Reading k = Read(icon);
      Expect("control: a half-width icon view is seen as clipped", Clipped(k, gFirstIcon));
      [icon setFrame: fr];
      NSFont *keepFont = [text font];
      [text setFont: [NSFont fontWithName: @"DejaVu Serif" size: [keepFont pointSize]] ?: [NSFont userFixedPitchFontOfSize: [keepFont pointSize]]];
      Reading s = Read(text);
      printf("     control font: %s, text box %s (first %s)\n", [[[text font] familyName] UTF8String],
             [NSStringFromRect(s.box) UTF8String], [NSStringFromRect(gFirstText.box) UTF8String]);
      Expect("control: another family is seen as a fallback font", FontFellBack(text));
      [text setFont: keepFont];
      Reading back = Read(icon);
      Expect("after the controls, the icon reads as at first", !GlyphLost(back, gFirstIcon) && !Clipped(back, gFirstIcon)
             && !ColourWrong(back, @"#cc0000"));

      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      [gW close];
      printf("ICONROUNDTRIP %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
