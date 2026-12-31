/* <card> parts (aimanager-next spec 1, Daniel #13430), under the fallback,
   NeXT and macOS packs: title= and status= show a head and a status (a
   plain card shows neither); the title clamps to two lines and keeps the
   status on the card; the tone tints the head (solid for strong) and the
   status dot; title-end and footer slots; size=large a larger title;
   highlighted, draft and dimmed draw inside the frame the app sets;
   surface="overlay" on card, tag and badge; one accessible name
   "title, status"; tr_setRoleValue: changes tone and status on the same
   views and keeps the app's children. Prints CARDPARTS OK. */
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
#ifdef GNUSTEP
  NSColor *r = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  /* CSS colours are sRGB; macOS's calibrated space is Generic RGB. Pixels
     (PixelsNear) keep their reading, as the 12-29 sRGB fixes found. */
  NSColor *r = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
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

static TRBoxView *Box(NSString *ident) { return (TRBoxView *)Find(gRoot, ident); }
static NSString *DeclOf(NSView *v, NSString *prop)
{
  NSView *sup = [v superview];
  if (![sup isKindOfClass: [TRBoxView class]]) return nil;
  return [(TRBoxView *)sup nodeForSubview: v].style.otherDeclarations[prop];
}
static BOOL Shown(NSView *v)
{
  if (v == nil) return NO;
  NSView *sup = [v superview];
  if ([sup isKindOfClass: [TRBoxView class]] && [(TRBoxView *)sup isSubviewHidden: v]) return NO;
  return ![v isHidden] && NSWidth([v frame]) > 0 && NSHeight([v frame]) > 0;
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
        @"--tr-state-info: #1144cc; --tr-state-info-text: #ffffff; --tr-state-info-tint: #ccd8f6; --tr-state-info-tint-text: #08245e; "
        @"--tr-state-error: #cc1111; --tr-state-error-text: #ffffff; --tr-state-error-tint: #f6cccc; --tr-state-error-tint-text: #6a0808; "
        @"--tr-state-success: #11aa11; --tr-state-success-text: #ffffff; --tr-state-success-tint: #ccf0cc; --tr-state-success-tint-text: #0b4f0b;"
        @"</theme-tokens></components>", (long)TRRolesVersion] name: @"cards" error: &err];
      if (p == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<row style=\"padding: 8px; gap: 8px; font-size: 13px; align-items: flex-start; flex-wrap: wrap\">"
        @"<card id=\"c-plain\" style=\"width: 160px\"><label id=\"plain-body\">Plain card</label></card>"
        @"<card id=\"c-info\" tone=\"info\" title=\"Parser\" status=\"Building\" style=\"width: 160px; height: 213px\">"
        @"<label id=\"info-body\" wraps=\"yes\">Turns dockets into rows.</label>"
        @"<label id=\"info-foot\" slot=\"footer\">4 of 7 closed</label>"
        @"<button id=\"info-end\" slot=\"title-end\" no-outlet=\"yes\">Open</button></card>"
        @"<card id=\"c-strong\" tone=\"success\" emphasis=\"strong\" title=\"Ready\" status=\"Ready to merge\" style=\"width: 160px\"><label>Body</label></card>"
        @"<card id=\"c-long\" tone=\"error\" title=\"A very long card title that goes on and on well past two lines of text in a narrow card\" status=\"Broken\" style=\"width: 160px; height: 120px\"><label>Body</label></card>"
        @"<card id=\"c-large\" size=\"large\" title=\"Parser\" style=\"width: 160px\"><label>Body</label></card>"
        @"<card id=\"c-normal\" title=\"Parser\" style=\"width: 160px\"><label>Body</label></card>"
        @"<card id=\"c-hl\" highlighted=\"yes\" title=\"Named\" style=\"width: 160px; height: 100px\"><label>Body</label></card>"
        @"<card id=\"c-hl-off\" title=\"Named\" style=\"width: 160px; height: 100px\"><label>Body</label></card>"
        @"<card id=\"c-draft\" draft=\"yes\" title=\"Proposed\" style=\"width: 160px\"><label>Body</label></card>"
        @"<card id=\"c-dim\" dimmed=\"yes\" title=\"Archived\" style=\"width: 160px\"><label>Body</label></card>"
        @"<card id=\"c-over\" surface=\"overlay\" title=\"Over a picture\" style=\"width: 160px\"><label>Body</label></card>"
        @"<tag id=\"t-over\" surface=\"overlay\" tone=\"success\" emphasis=\"strong\" text=\"Ready\"/>"
        @"<badge id=\"b-over\" surface=\"overlay\" count=\"1\"/>"
        @"</row>" name: @"cards.trellis" error: &err];
      gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (gRoot == nil) { Expect([[err localizedDescription] UTF8String], NO); return; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 760, 760) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gW contentView] bounds]];
      [[gW contentView] addSubview: gRoot];
      [gW orderFront: nil];
      Turn(); [gRoot layoutTrellis]; Turn();

      NSView *(^part)(NSString *, NSString *) = ^NSView *(NSString *card, NSString *ident) {
        return [TRLoader viewWithIdentifier: ident inView: Find(gRoot, card)];
      };
      for (NSString *c in @[ @"c-plain", @"c-info", @"c-strong", @"c-long", @"c-large", @"c-hl", @"c-draft", @"c-over" ])
        {
          NSView *h = part(c, @"tr-card-head"), *st = part(c, @"tr-card-status"), *t = part(c, @"tr-card-title");
          TRBoxView *rb = RoleBox(c);
          printf("     %-8s frame %.0fx%.0f head %d %s status %d title %.0fx%.0f colour %s a11y '%s' outline %s opacity %s\n", [c UTF8String],
                 NSWidth([Find(gRoot, c) frame]), NSHeight([Find(gRoot, c) frame]), Shown(h),
                 [Hex(TRColorFromCSS(DeclOf(h, @"background-color") ?: @"transparent")) UTF8String], Shown(st),
                 NSWidth([t frame]), NSHeight([t frame]), [t isKindOfClass: [NSTextField class]] ? [Hex([(NSTextField *)t textColor]) UTF8String] : "-",
                 [[rb tr_accessibilityLabel] ?: [Find(gRoot, c) tr_accessibilityLabel] ?: @"" UTF8String],
                 [rb.node.style.otherDeclarations[@"outline"] ?: @"-" UTF8String], [rb.node.style.otherDeclarations[@"opacity"] ?: @"-" UTF8String]);
        }
      Expect("a plain card shows no head and no status", !Shown(part(@"c-plain", @"tr-card-head")) && !Shown(part(@"c-plain", @"tr-card-status"))
             && Shown(Find(gRoot, @"plain-body")));
      Expect("title= and status= show the head and the status", Shown(part(@"c-info", @"tr-card-head")) && Shown(part(@"c-info", @"tr-card-status"))
             && [[(NSTextField *)part(@"c-info", @"tr-card-title") stringValue] isEqualToString: @"Parser"]
             && [[(NSTextField *)part(@"c-info", @"tr-card-status-text") stringValue] isEqualToString: @"Building"]);
      NSString *a11y = [RoleBox(@"c-info") tr_accessibilityLabel] ?: [Find(gRoot, @"c-info") tr_accessibilityLabel];
      Expect("one accessible name: title, status", [a11y isEqualToString: @"Parser, Building"]);
      printf("     tone=info: head %s (want #ccd8f6), title %s (want #08245e); strong: head %s (want #11aa11), title %s (want #ffffff)\n",
             [Hex(TRColorFromCSS(DeclOf(part(@"c-info", @"tr-card-head"), @"background-color") ?: @"transparent")) UTF8String],
             [Hex([(NSTextField *)part(@"c-info", @"tr-card-title") textColor]) UTF8String],
             [Hex(TRColorFromCSS(DeclOf(part(@"c-strong", @"tr-card-head"), @"background-color") ?: @"transparent")) UTF8String],
             [Hex([(NSTextField *)part(@"c-strong", @"tr-card-title") textColor]) UTF8String]);
      Expect("tone=info: the head on the tint, the title in the tint text",
             [Hex(TRColorFromCSS(DeclOf(part(@"c-info", @"tr-card-head"), @"background-color"))) isEqualToString: @"#ccd8f6"]
             && [Hex([(NSTextField *)part(@"c-info", @"tr-card-title") textColor]) isEqualToString: @"#08245e"]);
      NSView *dot = [[part(@"c-info", @"tr-card-status") subviews] firstObject];
      Expect("...and the status dot in the tone", [Hex(TRColorFromCSS(DeclOf(dot, @"background-color"))) isEqualToString: @"#1144cc"]);
      Expect("emphasis=strong: a solid head, the -text title",
             [Hex(TRColorFromCSS(DeclOf(part(@"c-strong", @"tr-card-head"), @"background-color"))) isEqualToString: @"#11aa11"]
             && [Hex([(NSTextField *)part(@"c-strong", @"tr-card-title") textColor]) isEqualToString: @"#ffffff"]);
      Expect("the footer and title-end slots hold the app's views", Shown(Find(gRoot, @"info-foot")) && Shown(Find(gRoot, @"info-end"))
             && [Find(gRoot, @"info-end") isDescendantOf: part(@"c-info", @"tr-card-head")]);
      Expect("the app's width and height stay the card's frame", NSWidth([Find(gRoot, @"c-info") frame]) == 160 && NSHeight([Find(gRoot, @"c-info") frame]) == 213);
      NSTextField *lt = (NSTextField *)part(@"c-long", @"tr-card-title");
      CGFloat line = ceil([[NSLayoutManager new] defaultLineHeightForFont: [lt font]]);
      NSView *lst = part(@"c-long", @"tr-card-status");
      NSRect stIn = [lst convertRect: [lst bounds] toView: Find(gRoot, @"c-long")];
      printf("     long title %.1f high (line %.1f), status at %s in the card %s\n", NSHeight([lt frame]), line,
             [NSStringFromRect(stIn) UTF8String], [NSStringFromRect([Find(gRoot, @"c-long") bounds]) UTF8String]);
      Expect("a long title stops at two lines", NSHeight([lt frame]) <= 2 * line + 4);
      [gW display];
      NSString *drawn = [[lt cell] respondsToSelector: @selector(trellisDrawnString)] ? [[lt cell] performSelector: @selector(trellisDrawnString)] : nil;
      printf("     long title drawn as '%s'\n", [drawn ?: @"(no TRLabelCell)" UTF8String]);
#ifdef GNUSTEP
      Expect("...ending its last line with an ellipsis, the value whole", [drawn hasSuffix: @"\u2026"] && [drawn length] < [[lt stringValue] length]
             && [[lt stringValue] hasSuffix: @"narrow card"]);
#endif
      Expect("...and the status stays on the card", Shown(lst) && NSContainsRect([Find(gRoot, @"c-long") bounds], stIn));
      CGFloat large = [[(NSTextField *)part(@"c-large", @"tr-card-title") font] pointSize], normal = [[(NSTextField *)part(@"c-normal", @"tr-card-title") font] pointSize];
      printf("     title size: large %.1f, normal %.1f\n", large, normal);
      Expect("size=large: a larger title", large > normal);
      Expect("highlighted: a ring drawn inside, the same frame",
             RoleBox(@"c-hl").node.style.otherDeclarations[@"outline"] != nil
             && NSEqualRects([Find(gRoot, @"c-hl") frame], NSOffsetRect([Find(gRoot, @"c-hl-off") frame], NSMinX([Find(gRoot, @"c-hl") frame]) - NSMinX([Find(gRoot, @"c-hl-off") frame]), NSMinY([Find(gRoot, @"c-hl") frame]) - NSMinY([Find(gRoot, @"c-hl-off") frame])))
             && [RoleBox(@"c-hl").node.style.otherDeclarations[@"outline-offset"] doubleValue] <= -2);
      Expect("draft: dashed and faded", [RoleBox(@"c-draft").node.style.otherDeclarations[@"border-style"] isEqualToString: @"dashed"]
             && [RoleBox(@"c-draft").node.style.otherDeclarations[@"opacity"] doubleValue] < 1);
      Expect("dimmed: faded", [RoleBox(@"c-dim").node.style.otherDeclarations[@"opacity"] doubleValue] < 0.7);
      NSDictionary *to = RoleBox(@"t-over").node.style.otherDeclarations, *bo = RoleBox(@"b-over").node.style.otherDeclarations;
      printf("     overlay tag border %s / %s, badge %s\n", [to[@"border-top-width"] ?: to[@"border-width"] ?: to[@"border"] ?: @"-" UTF8String],
             [Border(RoleBox(@"t-over")) UTF8String], [bo[@"border-top-width"] ?: bo[@"border-width"] ?: bo[@"border"] ?: @"-" UTF8String]);
      Expect("surface=overlay: tag and badge get an outline ring", [Border(RoleBox(@"t-over")) length] && ![Border(RoleBox(@"t-over")) isEqualToString: @"(unset)"]
             && ![Border(RoleBox(@"b-over")) isEqualToString: @"(unset)"]);
      Expect("surface=overlay card: no fill, a solid head", ![Decl(RoleBox(@"c-over"), @"background-color") isEqualToString: @"#ffffff"]
             && DeclOf(part(@"c-over", @"tr-card-head"), @"background-color") != nil);

      /* At run time: tone and status on the same card. */
      NSView *card = Find(gRoot, @"c-info"), *body = Find(gRoot, @"info-body"), *title = part(@"c-info", @"tr-card-title");
      BOOL set = [card tr_setRoleValues: @{ @"tone": @"error", @"status": @"Broken" }];
      Turn(); [gRoot layoutTrellis]; Turn();
      printf("     after tone=error: head %s, status '%s'\n", [Hex(TRColorFromCSS(DeclOf(part(@"c-info", @"tr-card-head"), @"background-color") ?: @"transparent")) UTF8String],
             [[(NSTextField *)part(@"c-info", @"tr-card-status-text") stringValue] UTF8String]);
      Expect("tr_setRoleValues: tone and status restyle the same card", set && Find(gRoot, @"c-info") == card
             && part(@"c-info", @"tr-card-title") == title
             && [Hex(TRColorFromCSS(DeclOf(part(@"c-info", @"tr-card-head"), @"background-color"))) isEqualToString: @"#f6cccc"]
             && [[(NSTextField *)part(@"c-info", @"tr-card-status-text") stringValue] isEqualToString: @"Broken"]);
      Expect("...keeping the app's children", Find(gRoot, @"info-body") == body && Shown(body) && Shown(Find(gRoot, @"info-foot")));
      NSView *pc = Find(gRoot, @"c-plain");
      [pc tr_setRoleValue: @"Queued" forProp: @"status"];
      Turn(); [gRoot layoutTrellis]; Turn();
      Expect("status= set later shows the status", Shown(part(@"c-plain", @"tr-card-status")));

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
      RunChecks(@"macOS");
      printf("%s\n", gFail ? "CARDPARTS FAIL" : "CARDPARTS OK");
      return gFail ? 1 : 0;
    }
}
