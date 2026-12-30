/* tone=, emphasis= and pattern= on tag, badge, banner, list-row and card,
   under the fallback pack and under the NeXT pack (which draws these
   roles itself): each role's root and text take the tone's --tr-state-*
   pair, set here by a registered pack to distinct colours. Tinted by
   default, solid for emphasis="strong", no fill for "quiet" and
   "outline" (a ring in the tone). pattern="paused" hatches. A role
   without tone= keeps its own look. tr_setRoleValue: changes a tone on
   the same views; an unknown tone is refused. Checked by the resolved
   style and the ink drawn. Prints TONEROLES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

NSColor *TRColorFromCSS(NSString *css);
static int gFail = 0;
static NSString *gPack = @"";
static void Expect(const char *what, BOOL ok)
{
  printf("%s [%s] %s\n", ok ? "ok  " : "FAIL", [gPack UTF8String], what);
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
static NSTextField *FirstText(NSView *v)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] length]) return (NSTextField *)v;
  for (NSView *s in [v subviews]) { NSTextField *f = FirstText(s); if (f) return f; }
  return nil;
}
static TRBoxView *gRoot;
static NSWindow *gW;
/* The role's root box: the view with the id, or its first box. */
static TRBoxView *RoleBox(NSString *ident)
{
  NSView *v = Find(gRoot, ident);
  while (v && ![v isKindOfClass: [TRBoxView class]]) v = [[v subviews] firstObject];
  return (TRBoxView *)v;
}
static NSString *Decl(TRBoxView *b, NSString *prop)
{
  NSString *v = b.node.style.otherDeclarations[prop];
  return v ? Hex(TRColorFromCSS(v)) : @"(unset)";
}
static NSString *Border(TRBoxView *b)
{
  NSDictionary *o = b.node.style.otherDeclarations;
  NSString *v = o[@"border-color"] ?: o[@"border-top-color"];
  return v ? Hex(TRColorFromCSS(v)) : @"(unset)";
}
static NSString *TextColour(NSString *ident)
{
  NSTextField *t = FirstText(Find(gRoot, ident));
  return t ? Hex([t textColor]) : @"(no text)";
}
/* How many pixels in the view are close to the colour. */
static int PixelsNear(NSView *v, NSString *hex)
{
  [gW display];
  NSColor *want = TRColorFromCSS(hex);
  NSRect r = [v convertRect: [v bounds] toView: gRoot];
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  int n = 0;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if (fabs([c redComponent] - [want redComponent]) < 0.07 && fabs([c greenComponent] - [want greenComponent]) < 0.07
            && fabs([c blueComponent] - [want blueComponent]) < 0.07) n++;
      }
  return n;
}

/* Pixels darker than the fill (#dddddd) by more than `by`. */
static int DarkerThan(NSView *v, CGFloat by)
{
  [gW display];
  NSRect r = [v convertRect: [v bounds] toView: gRoot];
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  int n = 0;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CGFloat l = ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3;
        if (l < 0xdd / 255.0 - by && l > 0x40 / 255.0) n++;   /* not the label's text */
      }
  return n;
}

static void RunChecks(NSString *packName)
{
  @autoreleasepool
    {
      gPack = packName;
      /* Base 1.31.1 refuses a volatile domain whose name exists (NSArgumentDomain
         always does): keep the launch arguments, remove, then set; restored below. */
      NSUserDefaults *trUD = [NSUserDefaults standardUserDefaults];
      NSDictionary *trArgs = [[trUD volatileDomainForName: NSArgumentDomain] copy] ?: @{};
      NSMutableDictionary *trVol = [trArgs mutableCopy];
      trVol[@"TrellisRolePack"] = packName;
      [trUD removeVolatileDomainForName: NSArgumentDomain];
      [trUD setVolatileDomain: trVol forName: NSArgumentDomain];
      /* Distinct colours per tone, so each check names its source. */
      NSDictionary *tones = @{ @"success": @[ @"#11aa11", @"#ffffff", @"#ccf0cc", @"#0b4f0b" ],
                               @"error": @[ @"#cc1111", @"#ffffff", @"#f6cccc", @"#6a0808" ],
                               @"attention": @[ @"#aa11aa", @"#ffffff", @"#f0ccf0", @"#550855" ],
                               @"neutral": @[ @"#555555", @"#ffffff", @"#dddddd", @"#222222" ] };
      NSMutableString *tok = [NSMutableString string];
      for (NSString *t in tones)
        [tok appendFormat: @"--tr-state-%@: %@; --tr-state-%@-text: %@; --tr-state-%@-tint: %@; --tr-state-%@-tint-text: %@; ",
          t, tones[t][0], t, tones[t][1], t, tones[t][2], t, tones[t][3]];
      NSError *err = nil;
      TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\"><theme-tokens>%@</theme-tokens></components>", (long)TRRolesVersion, tok]
                                                   name: @"tones" error: &err];
      if (p == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 8px; gap: 6px; font-size: 16px\">"
        @"<row style=\"gap: 6px\">"
        @"<tag id=\"t-plain\" text=\"Plain\"/>"
        @"<tag id=\"t-ok\" tone=\"success\" text=\"Done\"/>"
        @"<tag id=\"t-strong\" tone=\"success\" emphasis=\"strong\" text=\"Ready to merge\"/>"
        @"<tag id=\"t-outline\" tone=\"success\" emphasis=\"outline\" text=\"Done, unsure\"/>"
        @"<tag id=\"t-quiet\" tone=\"neutral\" emphasis=\"quiet\" text=\"Requirement\"/>"
        @"</row>"
        @"<row style=\"gap: 6px\"><badge id=\"b-att\" tone=\"attention\" count=\"3\"/><badge id=\"b-plain\" count=\"4\"/>"
        @"<tag id=\"t-paused\" tone=\"neutral\" pattern=\"paused\" text=\"On hold\"/></row>"
        @"<banner id=\"bn\" tone=\"error\" title=\"Broken\" text=\"The build failed.\"/>"
        @"<card id=\"c\" tone=\"error\"><label>Card body</label></card>"
        @"<card id=\"c-plain\"><label>Plain card</label></card>"
        @"</column>" name: @"tones.trellis" error: &err];
      gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (gRoot == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 640, 360) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gW contentView] bounds]];
      [[gW contentView] addSubview: gRoot];
      [gW orderFront: nil];
      Turn(); [gRoot layoutTrellis]; Turn();

      for (NSString *ident in @[ @"t-plain", @"t-ok", @"t-strong", @"t-outline", @"t-quiet", @"b-att", @"b-plain", @"t-paused", @"bn", @"c", @"c-plain" ])
        {
          TRBoxView *b = RoleBox(ident);
          printf("     %-10s bg %-8s border %-8s text %-8s hatch %s\n", [ident UTF8String], [Decl(b, @"background-color") UTF8String],
                 [Border(b) UTF8String], [TextColour(ident) UTF8String],
                 [b.node.style.otherDeclarations[@"-tr-hatch"] ?: @"-" UTF8String]);
        }
      Expect("tag tone=success: tint fill, tint text", [Decl(RoleBox(@"t-ok"), @"background-color") isEqualToString: @"#ccf0cc"]
             && [TextColour(@"t-ok") isEqualToString: @"#0b4f0b"]);
      Expect("...emphasis=strong: solid fill, -text", [Decl(RoleBox(@"t-strong"), @"background-color") isEqualToString: @"#11aa11"]
             && [TextColour(@"t-strong") isEqualToString: @"#ffffff"]);
      Expect("...emphasis=outline: no fill, a ring in the tone", ![Decl(RoleBox(@"t-outline"), @"background-color") isEqualToString: @"#ccf0cc"]
             && [Border(RoleBox(@"t-outline")) isEqualToString: @"#11aa11"]);
      Expect("...emphasis=quiet: no fill, the tone's text", ![Decl(RoleBox(@"t-quiet"), @"background-color") isEqualToString: @"#dddddd"]
             && [TextColour(@"t-quiet") isEqualToString: @"#222222"]);
      Expect("a tag without tone keeps its own fill", ![Decl(RoleBox(@"t-plain"), @"background-color") isEqualToString: @"#ccf0cc"]
             && ![TextColour(@"t-plain") isEqualToString: @"#0b4f0b"]);
      Expect("badge tone=attention", [Decl(RoleBox(@"b-att"), @"background-color") isEqualToString: @"#f0ccf0"]
             && [TextColour(@"b-att") isEqualToString: @"#550855"]);
      Expect("...a badge without tone unchanged", ![Decl(RoleBox(@"b-plain"), @"background-color") isEqualToString: @"#f0ccf0"]);
      NSString *hatch = RoleBox(@"t-paused").node.style.otherDeclarations[@"-tr-hatch"];
      int dark = DarkerThan(Find(gRoot, @"t-paused"), 0x55 / 255.0);
      printf("     paused hatch '%s': %d px darker than the fill\n", [hatch ?: @"-" UTF8String], dark);
      Expect("pattern=paused hatches in the tone's text, faint", [hatch hasPrefix: @"#222222"] && [hatch hasSuffix: @"%"]);
      Expect("...and the stripes show on a light fill", dark > 20);
      Expect("banner tone=error: tint fill, tint text", [Decl(RoleBox(@"bn"), @"background-color") isEqualToString: @"#f6cccc"]
             && [TextColour(@"bn") isEqualToString: @"#6a0808"]);
      Expect("card tone=error: the tone's border", [Border(RoleBox(@"c")) isEqualToString: @"#cc1111"]);
      Expect("...a card without tone keeps its border", ![Border(RoleBox(@"c-plain")) isEqualToString: @"#cc1111"]);
      int solid = PixelsNear(Find(gRoot, @"t-strong"), @"#11aa11"), tint = PixelsNear(Find(gRoot, @"t-ok"), @"#ccf0cc");
      printf("     drawn: strong %d px of #11aa11, tinted %d px of #ccf0cc\n", solid, tint);
      Expect("drawn: the strong tag solid, the tinted tag tinted", solid > 40 && tint > 40);

      /* Changing the tone at run time: same views. */
      NSView *okView = Find(gRoot, @"t-ok");
      NSTextField *okText = FirstText(okView);
      BOOL set = [okView tr_setRoleValue: @"error" forProp: @"tone"];
      Turn(); [gRoot layoutTrellis]; Turn();
      printf("     after tone=error: bg %s text %s (same view %d, same label %d)\n", [Decl(RoleBox(@"t-ok"), @"background-color") UTF8String],
             [TextColour(@"t-ok") UTF8String], Find(gRoot, @"t-ok") == okView, FirstText(okView) == okText);
      Expect("tr_setRoleValue: tone=error restyles the same tag", set && Find(gRoot, @"t-ok") == okView && FirstText(okView) == okText
             && [Decl(RoleBox(@"t-ok"), @"background-color") isEqualToString: @"#f6cccc"] && [TextColour(@"t-ok") isEqualToString: @"#6a0808"]);
      Expect("an unknown tone is refused", ![okView tr_setRoleValue: @"ready" forProp: @"tone"]);

      [trUD removeVolatileDomainForName: NSArgumentDomain];
      [trUD setVolatileDomain: trArgs forName: NSArgumentDomain];
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      [gW orderOut: nil];
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      RunChecks(@"none");
      RunChecks(@"NeXT");
      printf("%s\n", gFail ? "TONEROLES FAIL" : "TONEROLES OK");
      return gFail ? 1 : 0;
    }
}
