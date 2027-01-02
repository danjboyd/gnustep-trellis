/* --tr-link-decoration: a theme says whether links are underlined. Unset,
   underline and none, in a <label>'s link and a rich <textarea>'s, each
   after a theme switch on views that are already there; and an app reads
   the word through builtinCustomProperties. The underline is also looked
   for in the pixels. The writer's own <u> isn't a link's: it stays with
   none, and a link's never gets into the HTML. A label's link takes
   --tr-link, as the textarea's do, an app's own included (0.23). Prints
   LINKDECO OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"
#import "TRRoles.h"

NSColor *TRColorFromCSS(NSString *css);   /* TRBoxView.m */
static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void)
{
  for (int i = 0; i < 8; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static id Find(NSView *v, Class c)
{
  if ([v isKindOfClass: c]) return v;
  for (NSView *s in [v subviews]) { id f = Find(s, c); if (f) return f; }
  return nil;
}
/* The longest unbroken line of ink in the view, in points: an underline is
   as long as its words, and no letter of them comes near that. */
static CGFloat Line(NSView *v)
{
  [[v window] display];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  NSInteger w = [rep pixelsWide], h = [rep pixelsHigh], best = 0;
  NSColor *bg = [[rep colorAtX: w - 1 y: h / 2] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  for (NSInteger y = 2; y < h - 2; y++)
    for (NSInteger x = 2, run = 0; x < w - 2; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        double d = fabs([c redComponent] - [bg redComponent]) + fabs([c greenComponent] - [bg greenComponent])
                 + fabs([c blueComponent] - [bg blueComponent]);
        run = d > 0.3 ? run + 1 : 0;
        best = MAX(best, run);
      }
  return best * NSWidth([v bounds]) / MAX(w, 1);
}
/* A theme's pack with this token, or a theme that says nothing. */
static void Theme(NSString *word)
{
  NSError *err = nil;
  NSString *tokens = word ? [NSString stringWithFormat: @"--tr-link-decoration: %@", word] : @"--tr-radius: 6px";
  TRRolePack *p = [TRRolePack packWithComponentsString:
    [NSString stringWithFormat: @"<components roles-version=\"%ld\"><theme-tokens>%@</theme-tokens></components>", (long)TRRolesVersion, tokens]
                                                 name: @"link-pack" error: &err];
  if (p == nil) { printf("FAIL pack: %s\n", [[err localizedDescription] UTF8String]); exit(2); }
  [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 8px; gap: 8px; width: 400px\"><label style=\"font-size: 20px\"><a href=\"https://example.org\">wwwwww nnnnnn</a></label>"
        @"<textarea rich=\"yes\" rows=\"3\" style=\"font-size: 20px; border: none\" html=\"&lt;p&gt;&lt;a href='https://example.org'&gt;wwwwww nnnnnn&lt;/a&gt;&lt;/p&gt;\"/></column>"
                                                               name: @"links.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];
      [w orderFront: nil];
      Turn();
      TRRichLabel *label = Find(root, [TRRichLabel class]);
      TRTextArea *area = Find(root, [TRTextArea class]);
      if (!label || !area) { printf("FAIL no label or textarea\n"); return 2; }
      NSString *steps[] = { nil, @"none", @"underline", @" None ", @"wavy", nil };
      BOOL want[] = { YES, NO, YES, NO, YES, YES };   /* both have underlined theirs all along: that's theirs when a theme doesn't say */
      for (int i = 0; i < 6; i++)
        {
          if (i) Theme(steps[i]);
          NSString *s = [NSString stringWithFormat: @"%d, %@", i, steps[i] ?: @"unset"];
          id word = [TRMarkupDocument builtinCustomProperties][@"--tr-link-decoration"];
          Expect([NSString stringWithFormat: @"%@: an app reads %@", s, word ?: @"nothing"], steps[i] ? [word isEqual: [steps[i] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]] : word == nil);
          BOOL l = [[[label attributedStringValue] attribute: NSUnderlineStyleAttributeName atIndex: 0 effectiveRange: NULL] integerValue] != 0;
          BOOL a = [[area linkTextAttributes][NSUnderlineStyleAttributeName] integerValue] != 0;
          Expect([NSString stringWithFormat: @"%@: the label's link is %@underlined", s, l ? @"" : @"not "], l == want[i]);
          Expect([NSString stringWithFormat: @"%@: the textarea's links are %@underlined", s, a ? @"" : @"not "], a == want[i]);
          CGFloat ll = Line(label), al = Line(area);
#ifdef GNUSTEP
          /* gnustep-gui leaves out a label's underline under an href: it's only
             there when the theme asks for it, and nothing changes otherwise. */
          BOOL seen = i == 2;
#else
          BOOL seen = want[i];
#endif
          Expect([NSString stringWithFormat: @"%@: %@ in the label (a line of %.0f)", s, seen ? @"seen" : @"not seen", ll], (ll > 60) == seen);
          Expect([NSString stringWithFormat: @"%@: %@ in the textarea (a line of %.0f)", s, want[i] ? @"seen" : @"not seen", al], (al > 60) == want[i]);
          Expect([NSString stringWithFormat: @"%@: no <u> in the HTML", s], [[area tr_HTMLString] rangeOfString: @"<u>"].location == NSNotFound);
        }
      /* The colour (0.23): a label's link takes --tr-link, as the textarea's
         do; LinkText until someone sets it. An app sets both tokens for
         itself, with a theme that says nothing. */
      {
        Theme(nil);
        BOOL (^same)(NSColor *, NSColor *) = ^BOOL (NSColor *x, NSColor *y) {
          x = [x colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; y = [y colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          return x && y && fabs([x redComponent] - [y redComponent]) < 0.01 && fabs([x greenComponent] - [y greenComponent]) < 0.01
                 && fabs([x blueComponent] - [y blueComponent]) < 0.01;
        };
        NSColor *(^labelLink)(void) = ^{ return (NSColor *)[[label attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]; };
        NSColor *linkText = TRColorFromCSS(@"LinkText");
        Expect(@"colour, unset: the label's link is LinkText", same(labelLink(), linkText));
        NSDictionary *saved = [TRMarkupDocument builtinCustomProperties];
        NSMutableDictionary *mine = [saved mutableCopy];
        mine[@"--tr-link"] = @"#ff0000";
        mine[@"--tr-link-decoration"] = @"underline";
        [TRMarkupDocument setBuiltinCustomProperties: mine];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
        Turn();
        NSColor *red = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
        Expect(@"colour, set by the app: the label's link takes --tr-link", same(labelLink(), red));
        Expect(@"colour, set by the app: so do the textarea's", same([area linkTextAttributes][NSForegroundColorAttributeName], red));
        Expect(@"set by the app: the label's link is underlined",
               [[[label attributedStringValue] attribute: NSUnderlineStyleAttributeName atIndex: 0 effectiveRange: NULL] integerValue] != 0);
        [TRMarkupDocument setBuiltinCustomProperties: saved];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
        Turn();
        Expect(@"colour, the app's taken back: LinkText again", same(labelLink(), linkText));
      }
      /* The app over a theme that sets both tokens (0.23.1, cromatic-theme):
         what the app sets wins in the label and the textarea alike, and
         the theme's come back when the app takes its own back. */
      {
        BOOL (^same)(NSColor *, NSColor *) = ^BOOL (NSColor *x, NSColor *y) {
          x = [x colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; y = [y colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          return x && y && fabs([x redComponent] - [y redComponent]) < 0.01 && fabs([x greenComponent] - [y greenComponent]) < 0.01
                 && fabs([x blueComponent] - [y blueComponent]) < 0.01;
        };
        NSError *perr = nil;
        TRRolePack *p = [TRRolePack packWithComponentsString:
          [NSString stringWithFormat: @"<components roles-version=\"%ld\"><theme-tokens>--tr-link: #00ff00; --tr-link-decoration: none</theme-tokens></components>", (long)TRRolesVersion]
                                                       name: @"link-pack" error: &perr];
        [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
        Turn();
        NSColor *green = [NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1], *red = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
        NSColor *(^lc)(void) = ^{ return (NSColor *)[[label attributedStringValue] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]; };
        BOOL (^lu)(void) = ^{ return (BOOL)([[[label attributedStringValue] attribute: NSUnderlineStyleAttributeName atIndex: 0 effectiveRange: NULL] integerValue] != 0); };
        NSColor *(^ac)(void) = ^{ return (NSColor *)[area linkTextAttributes][NSForegroundColorAttributeName]; };
        BOOL (^au)(void) = ^{ return (BOOL)([[area linkTextAttributes][NSUnderlineStyleAttributeName] integerValue] != 0); };
        Expect(@"a theme's --tr-link and none: the label and the textarea take them", same(lc(), green) && same(ac(), green) && !lu() && !au());
        NSDictionary *saved = [TRMarkupDocument builtinCustomProperties];
        NSMutableDictionary *mine = [saved mutableCopy];
        mine[@"--tr-link"] = @"#ff0000";
        mine[@"--tr-link-decoration"] = @"underline";
        [TRMarkupDocument setBuiltinCustomProperties: mine];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
        Turn();
        printf("     over the theme: label %s %s, textarea %s %s\n", [[lc() description] UTF8String], lu() ? "underlined" : "plain", [[ac() description] UTF8String], au() ? "underlined" : "plain");
        Expect(@"the app's over the theme's: the label's link is its colour and underlined", same(lc(), red) && lu());
        Expect(@"...and so are the textarea's", same(ac(), red) && au());
        [TRMarkupDocument setBuiltinCustomProperties: saved];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
        Turn();
        Expect(@"the app's taken back: the theme's in both again", same(lc(), green) && same(ac(), green) && !lu() && !au());
        Theme(nil);
      }
      Theme(@"none");
      [area tr_setHTMLString: @"<p><a href=\"https://example.org\"><u>own</u></a></p>"];
      Expect(@"none: the writer's own <u> on a link stays", [[area tr_HTMLString] rangeOfString: @"<u>"].location != NSNotFound
             && [[[area textStorage] attribute: NSUnderlineStyleAttributeName atIndex: 0 effectiveRange: NULL] integerValue] != 0);
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      [w close];
      printf("LINKDECO %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
