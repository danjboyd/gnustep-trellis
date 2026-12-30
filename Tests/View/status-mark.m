/* <status-mark tone= emphasis= form= label=>: a small shape and its word
   (aimanager-next spec 1, Daniel #13430), under the fallback pack and
   under NeXT (its own template: a square mark). The
   text form shows the tone's dot beside the word; pill a tinted pill
   (solid for strong); mark the shape only, the word staying the
   accessible name; outline a ring. Neutral without a tone. Not a
   control. tr_setRoleValue: changes the tone. Prints STATUSMARK OK. */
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
      NSError *err = nil;
      TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\"><theme-tokens>"
        @"--tr-state-success: #11aa11; --tr-state-success-text: #ffffff; --tr-state-success-tint: #ccf0cc; --tr-state-success-tint-text: #0b4f0b; "
        @"--tr-state-error: #cc1111; --tr-state-error-text: #ffffff; --tr-state-error-tint: #f6cccc; --tr-state-error-tint-text: #6a0808; "
        @"--tr-state-neutral: #555555; --tr-state-neutral-text: #ffffff; --tr-state-neutral-tint: #dddddd; --tr-state-neutral-tint-text: #222222;"
        @"</theme-tokens></components>", (long)TRRolesVersion] name: @"tones" error: &err];
      if (p == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 8px; gap: 8px; font-size: 16px\">"
        @"<status-mark id=\"m-text\" tone=\"success\" label=\"Done\"/>"
        @"<status-mark id=\"m-pill\" tone=\"error\" form=\"pill\" label=\"Broken\"/>"
        @"<status-mark id=\"m-strong\" tone=\"success\" form=\"pill\" emphasis=\"strong\" label=\"Ready to merge\"/>"
        @"<status-mark id=\"m-mark\" tone=\"error\" form=\"mark\" label=\"Broken\"/>"
        @"<status-mark id=\"m-outline\" tone=\"success\" emphasis=\"outline\" label=\"Done, unsure\"/>"
        @"<status-mark id=\"m-default\" label=\"Queued\"/>"
        @"</column>" name: @"marks.trellis" error: &err];
      gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (gRoot == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 420, 300) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gW contentView] bounds]];
      [[gW contentView] addSubview: gRoot];
      [gW orderFront: nil];
      Turn(); [gRoot layoutTrellis]; Turn();
      for (NSString *ident in @[ @"m-text", @"m-pill", @"m-strong", @"m-mark", @"m-outline", @"m-default" ])
        {
          TRBoxView *b = RoleBox(ident);
          TRBoxView *dot = nil;
          for (NSView *s in [b subviews]) if ([s isKindOfClass: [TRBoxView class]]) { dot = (TRBoxView *)s; break; }
          NSTextField *t = nil;
          for (NSView *s in [b subviews]) if ([s isKindOfClass: [NSTextField class]]) t = (NSTextField *)s;
          printf("     %-9s bg %-8s dot %-8s dot-border %-8s dot %.0fx%.0f text %-8s shown %d a11y %s\n", [ident UTF8String],
                 [Decl(b, @"background-color") UTF8String], [Decl(dot, @"background-color") UTF8String], [Border(dot) UTF8String],
                 [dot frame].size.width, [dot frame].size.height, t ? [Hex([t textColor]) UTF8String] : "-",
                 t && ![t isHidden] && [t frame].size.width > 0,
                 [[b tr_accessibilityLabel] ?: [Find(gRoot, ident) tr_accessibilityLabel] ?: @"(nil)" UTF8String]);
        }
#define DOT(ident) ({ TRBoxView *_d = nil; for (NSView *s in [RoleBox(ident) subviews]) if ([s isKindOfClass: [TRBoxView class]]) { _d = (TRBoxView *)s; break; } _d; })
#define TXT(ident) ({ NSTextField *_t = nil; for (NSView *s in [RoleBox(ident) subviews]) if ([s isKindOfClass: [NSTextField class]]) _t = (NSTextField *)s; _t; })
      Expect("text form: the tone's dot and tint text beside the word", [Decl(DOT(@"m-text"), @"background-color") isEqualToString: @"#11aa11"]
             && [Hex([TXT(@"m-text") textColor]) isEqualToString: @"#0b4f0b"] && NSWidth([DOT(@"m-text") frame]) >= 6);
      Expect("pill form: tinted pill", [Decl(RoleBox(@"m-pill"), @"background-color") isEqualToString: @"#f6cccc"]);
      Expect("strong pill: solid fill, -text word", [Decl(RoleBox(@"m-strong"), @"background-color") isEqualToString: @"#11aa11"]
             && [Hex([TXT(@"m-strong") textColor]) isEqualToString: @"#ffffff"]);
      NSTextField *markText = TXT(@"m-mark");
      Expect("mark form: the shape only (the word not shown)", markText == nil || [markText isHidden] || NSWidth([markText frame]) == 0);
      NSString *a11y = [RoleBox(@"m-mark") tr_accessibilityLabel] ?: [Find(gRoot, @"m-mark") tr_accessibilityLabel];
      printf("     mark's accessible name: %s\n", [a11y ?: @"(nil)" UTF8String]);
      Expect("...its word stays the accessible name", [a11y isEqualToString: @"Broken"]);
      Expect("outline: a ring in the tone, no fill", [Border(DOT(@"m-outline")) isEqualToString: @"#11aa11"]
             && ![Decl(DOT(@"m-outline"), @"background-color") isEqualToString: @"#11aa11"]);
      Expect("no tone given: neutral", [Decl(DOT(@"m-default"), @"background-color") isEqualToString: @"#555555"]);
      Expect("not a control: takes no key focus", ![RoleBox(@"m-text") acceptsFirstResponder]);
      BOOL set = [Find(gRoot, @"m-text") tr_setRoleValue: @"error" forProp: @"tone"];
      Turn(); [gRoot layoutTrellis]; Turn();
      Expect("tr_setRoleValue: tone restyles it", set && [Decl(DOT(@"m-text"), @"background-color") isEqualToString: @"#cc1111"]);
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
      printf("%s\n", gFail ? "STATUSMARK FAIL" : "STATUSMARK OK");
      return gFail ? 1 : 0;
    }
}
