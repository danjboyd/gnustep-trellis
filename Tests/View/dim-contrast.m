/* Secondary text can be read (headless, GNUstep only: Cocoa has its own
   colours): GrayText and -tr-secondary-text, where the theme's secondary
   colour is its text colour, are dimmer than the text and still 4.5:1 or
   better on the window and on a view's background. They took the theme's
   disabled text colour as it was: 3.2:1 on the default theme's window,
   3.8:1 on white under Adwaita (aimanager). With the theme's own colours,
   then with made-up ones, light and dark. A theme's own secondary colour
   is left alone. Run it with -GSTheme Adwaita too: its first line prints
   that theme's colours. Prints DIMCONTRAST OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSColor *RGB(NSColor *c) { return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; }
static NSColor *Hex(unsigned v, CGFloat a)
{
  return [NSColor colorWithCalibratedRed: ((v >> 16) & 0xff) / 255.0 green: ((v >> 8) & 0xff) / 255.0 blue: (v & 0xff) / 255.0 alpha: a];
}
static CGFloat Lin(CGFloat c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }
static CGFloat Lum(CGFloat r, CGFloat g, CGFloat b) { return 0.2126 * Lin(r) + 0.7152 * Lin(g) + 0.0722 * Lin(b); }
static CGFloat Ratio(NSColor *t, NSColor *b)
{
  t = RGB(t);
  b = RGB(b);
  CGFloat a = [t alphaComponent];
  CGFloat x = Lum(a * [t redComponent] + (1 - a) * [b redComponent], a * [t greenComponent] + (1 - a) * [b greenComponent],
                  a * [t blueComponent] + (1 - a) * [b blueComponent]);
  CGFloat y = Lum([b redComponent], [b greenComponent], [b blueComponent]);
  return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}
static NSString *Name(NSColor *c)
{
  c = RGB(c);
  return [NSString stringWithFormat: @"#%02x%02x%02x at %.0f%%", (int)round([c redComponent] * 255), (int)round([c greenComponent] * 255),
                   (int)round([c blueComponent] * 255), [c alphaComponent] * 100];
}

/* The made-up theme: colours by their names in the System list. */
static NSDictionary *gColors;
static IMP gColorWithKey;
static NSColor *ColorWithKey(NSColorList *self, SEL _cmd, NSString *key)
{
  return gColors[key] ?: ((NSColor *(*)(id, SEL, NSString *))gColorWithKey)(self, _cmd, key);
}
static NSColor *Asked(id self, SEL _cmd)
{
  (void)self;
  return gColors[NSStringFromSelector(_cmd)];
}

static void Check(NSString *theme, BOOL dims)
{
  NSColor *text = TRColorFromCSS(@"CanvasText"), *window = TRColorFromCSS(@"-tr-window-background"), *view = TRColorFromCSS(@"Canvas");
  for (NSString *css in @[ @"GrayText", @"-tr-secondary-text" ])
    {
      NSColor *c = TRColorFromCSS(css);
      CGFloat w = Ratio(c, window), v = Ratio(c, view);
      printf("%s: %s is %s (text %s): %.2f on the window %s, %.2f on a view %s\n", [theme UTF8String], [css UTF8String], [Name(c) UTF8String],
             [Name(text) UTF8String], w, [Name(window) UTF8String], v, [Name(view) UTF8String]);
      if (!dims) continue;
      Expect([NSString stringWithFormat: @"%@: %@ reads on both", theme, css], w >= 4.5 && v >= 4.5);
      Expect([NSString stringWithFormat: @"%@: ...and is dimmer than the text", theme], Ratio(c, view) < Ratio(text, view) - 0.5);
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"] ?: @"the default theme";
      printf("%s: secondaryLabelColor %s, disabledControlTextColor %s\n", [theme UTF8String],
             [Name([[NSColorList colorListNamed: @"System"] colorWithKey: @"secondaryLabelColor"]) UTF8String],
             [Name([NSColor disabledControlTextColor]) UTF8String]);
      /* The design: Trellis dims only where the theme's secondary colour
         is its text colour; a theme's own secondary colour is left alone
         (Adwaita's #828282 is libadwaita's 55% dim, 3.7:1, by its design). */
      NSColor *sec = [[NSColorList colorListNamed: @"System"] colorWithKey: @"secondaryLabelColor"];
      BOOL themeOwn = sec != nil && Ratio(sec, TRColorFromCSS(@"CanvasText")) > 1.01;
      Check(theme, !themeOwn);
      if (themeOwn)
        Expect([NSString stringWithFormat: @"%@: its own secondary colour is left alone", theme],
               Ratio(TRColorFromCSS(@"GrayText"), sec) < 1.01 && Ratio(TRColorFromCSS(@"-tr-secondary-text"), sec) < 1.01);

      NSDictionary *light = @{ @"controlTextColor": Hex(0x333333, 1), @"textColor": Hex(0x333333, 1), @"secondaryLabelColor": Hex(0x333333, 1),
                               @"disabledControlTextColor": Hex(0x828282, 1), @"windowBackgroundColor": Hex(0xfafafb, 1),
                               @"textBackgroundColor": Hex(0xffffff, 1) };
      NSDictionary *dark = @{ @"controlTextColor": Hex(0xffffff, 1), @"textColor": Hex(0xffffff, 1), @"secondaryLabelColor": Hex(0xffffff, 1),
                              @"disabledControlTextColor": Hex(0x707070, 1), @"windowBackgroundColor": Hex(0x222226, 1),
                              @"textBackgroundColor": Hex(0x1d1d20, 1) };
      gColorWithKey = method_setImplementation(class_getInstanceMethod([NSColorList class], @selector(colorWithKey:)), (IMP)ColorWithKey);
      for (NSString *key in light)
        class_replaceMethod(object_getClass([NSColor class]), NSSelectorFromString(key), (IMP)Asked, "@@:");
      gColors = light;
      Check(@"made up, light", YES);
      gColors = dark;
      Check(@"made up, dark", YES);

      NSMutableDictionary *own = [light mutableCopy];
      own[@"disabledControlTextColor"] = Hex(0x666666, 1);
      gColors = own;
      Expect(@"a disabled colour that reads is used as it is", Ratio(TRColorFromCSS(@"GrayText"), Hex(0x666666, 1)) < 1.01);
      own[@"secondaryLabelColor"] = Hex(0x999999, 1);
      gColors = [own copy];
      Check(@"made up, with a secondary colour", NO);
      Expect(@"a theme's own secondary colour is left alone", Ratio(TRColorFromCSS(@"GrayText"), Hex(0x999999, 1)) < 1.01);
      printf("%s\n", gFail ? "DIMCONTRAST FAIL" : "DIMCONTRAST OK");
    }
  return gFail ? 1 : 0;
}
