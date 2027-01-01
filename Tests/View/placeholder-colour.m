/* An empty field's hint takes the theme's placeholderTextColor, a key in its
   System colour list, and the disabled-text colour when the theme has none
   (mail-client: Cromatica's darker hints didn't reach Trellis's fields,
   whose cells draw the hint themselves). Checked by the pixels drawn, so a
   cell with a drawing path of its own can't slip past, in a <field>, a
   search field, <tokens> and a <textarea>: with the key added and taken
   away again; through theme switches on the same window, light and dark,
   with the contrast against the background that is really behind the hint;
   and where it must not change: a disabled field, an app's own attributed
   placeholder, typed text. Prints PLACEHOLDERCOLOUR OK. */
#import <AppKit/AppKit.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSColor *Hex(unsigned v)
{
  return [NSColor colorWithCalibratedRed: ((v >> 16) & 255) / 255.0 green: ((v >> 8) & 255) / 255.0 blue: (v & 255) / 255.0 alpha: 1];
}
static NSColor *RGB(NSColor *c) { return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace]; }
static NSString *Name(NSColor *c)
{
  return c == nil ? @"nothing" : [NSString stringWithFormat: @"#%02x%02x%02x", (int)lround([c redComponent] * 255),
          (int)lround([c greenComponent] * 255), (int)lround([c blueComponent] * 255)];
}
static double Apart(NSColor *a, NSColor *b)
{
  return MAX(fabs([a redComponent] - [b redComponent]),
             MAX(fabs([a greenComponent] - [b greenComponent]), fabs([a blueComponent] - [b blueComponent])));
}
/* `c` as it looks on `bg`. */
static NSColor *Over(NSColor *c, NSColor *bg)
{
  c = RGB(c);
  CGFloat a = [c alphaComponent], w = 1 - a;
  return [NSColor colorWithCalibratedRed: [c redComponent] * a + [bg redComponent] * w green: [c greenComponent] * a + [bg greenComponent] * w
                                    blue: [c blueComponent] * a + [bg blueComponent] * w alpha: 1];
}
static double Lin(double v) { return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); }
static double Lum(NSColor *c) { return 0.2126 * Lin([c redComponent]) + 0.7152 * Lin([c greenComponent]) + 0.0722 * Lin([c blueComponent]); }
static double Ratio(NSColor *a, NSColor *b)
{
  double x = Lum(a), y = Lum(b);
  return (MAX(x, y) + 0.05) / (MIN(x, y) + 0.05);
}

static NSWindow *gW;
static TRBoxView *gRoot;
/* The pixel farthest from the background inside the view, its border and a
   search field's icon left out; *bg is the background there. */
static NSColor *Ink(NSString *ident, NSColor **bg)
{
  NSView *v = [TRLoader viewWithIdentifier: ident inView: gRoot];
  if (v == nil) return nil;
  NSRect r = NSInsetRect([v convertRect: [v bounds] toView: gRoot], 30, 6);
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  NSColor *back = RGB([rep colorAtX: [rep pixelsWide] - 1 y: 0]), *best = back;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = RGB([rep colorAtX: x y: y]);
        if (Apart(c, back) > Apart(best, back)) best = c;
      }
  *bg = back;
  return best;
}
static void Is(NSString *when, NSString *ident, NSColor *want)
{
  NSColor *bg = nil, *ink = Ink(ident, &bg), *w = ink ? Over(want, bg) : nil;
  Expect([NSString stringWithFormat: @"%@: %@ is %@ on %@ (drawn: %@)", when, ident, Name(w), Name(bg), Name(ink)], ink && Apart(ink, w) < 0.07);
}
/* The hints' colour; contrast > 0: at least that, by the pixels. */
static void Hints(NSString *when, NSColor *want, double contrast)
{
  [gW display];
  for (NSString *ident in @[ @"field", @"search", @"tokens", @"area" ])
    {
#ifndef GNUSTEP
      if (![ident isEqualToString: @"area"]) continue;   /* AppKit draws a field's hint */
#endif
      Is(when, ident, want);
      NSColor *bg = nil, *ink = Ink(ident, &bg);
      if (contrast > 0)
        Expect([NSString stringWithFormat: @"%@: ...at %.2f:1 in %@", when, Ratio(ink, bg), ident], Ratio(ink, bg) >= contrast);
    }
}

#ifdef GNUSTEP
/* A theme with the System colours of now and some of its own. */
@interface PHTheme : GSTheme
{
  NSString *_title;
  NSColorList *_list;
}
@end
@implementation PHTheme
- (id)initNamed:(NSString *)title colours:(NSDictionary *)own from:(NSColorList *)base
{
  if ((self = [super initWithBundle: [NSBundle mainBundle]]) != nil)
    {
      _title = [title copy];
      _list = [[NSColorList alloc] initWithName: @"System" fromFile: nil];
      for (NSString *k in [base allKeys]) [_list setColor: [base colorWithKey: k] forKey: k];
      for (NSString *k in own) [_list setColor: own[k] forKey: k];
    }
  return self;
}
- (NSString *)name { return _title; }
- (NSColorList *)colors { return _list; }
@end
static void Use(GSTheme *t)
{
  [GSTheme setTheme: t];
  for (int i = 0; i < 5; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *src = @"<column style=\"padding: 20px; gap: 12px; align-items: stretch\">"
        @"<style> .h { font-size: 30px; height: 52px; } </style>"
        @"<field id=\"field\" class=\"h\" placeholder=\"MMMMMM\"/>"
        @"<field id=\"search\" kind=\"search\" class=\"h\" placeholder=\"MMMMMM\"/>"
        @"<tokens id=\"tokens\" class=\"h\" style=\"background-color: Canvas\" placeholder=\"MMMMMM\"/>"
        @"<textarea id=\"area\" class=\"h\" placeholder=\"MMMMMM\"/>"
        @"<field id=\"off\" class=\"h\" placeholder=\"MMMMMM\"/>"
        @"<field id=\"own\" class=\"h\"/>"
        @"<field id=\"typed\" class=\"h\" placeholder=\"MMMMMM\" value=\"MMMMMM\" style=\"color: #008000\"/>"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"placeholder.trellis" error: &err];
      gRoot = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (gRoot == nil) { printf("FAIL load: %s\nPLACEHOLDERCOLOUR FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 480, 520) styleMask: NSTitledWindowMask
                                         backing: NSBackingStoreBuffered defer: NO];
      [gW setContentView: gRoot];
      NSTextField *off = (NSTextField *)[TRLoader viewWithIdentifier: @"off" inView: gRoot];
      NSTextField *own = (NSTextField *)[TRLoader viewWithIdentifier: @"own" inView: gRoot];
      [off setEnabled: NO];
      [[own cell] setPlaceholderAttributedString: [[NSAttributedString alloc] initWithString: @"MMMMMM" attributes:
        @{ NSForegroundColorAttributeName: Hex(0xcc6600), NSFontAttributeName: [NSFont systemFontOfSize: 30] }]];
      [gW orderFront: nil];
      [gW makeFirstResponder: nil];

#ifdef GNUSTEP
      NSColor *disabled = [NSColor disabledControlTextColor];
      NSColorList *system = [NSColorList colorListNamed: @"System"];
      NSColor *had = [[system allKeys] containsObject: @"placeholderTextColor"] ? [system colorWithKey: @"placeholderTextColor"] : nil;
      if (had) printf("     this theme has its own: %s\n", [Name(RGB(had)) UTF8String]);
      Hints(@"as the theme is", had ?: disabled, 0);

      [system setColor: Hex(0xcc0000) forKey: @"placeholderTextColor"];
      Hints(@"with the key", Hex(0xcc0000), 0);
      Is(@"with the key", @"off", disabled);
      Is(@"with the key", @"own", Hex(0xcc6600));
      Is(@"with the key", @"typed", Hex(0x008000));
      [system removeColorWithKey: @"placeholderTextColor"];
      Hints(@"without it again", disabled, 0);

      /* Each theme starts from this one's colours, without the key. */
      NSColor *ink = Hex(0x14262b);
      GSTheme *light = [[PHTheme alloc] initNamed: @"PHLight" colours:
        @{ @"placeholderTextColor": [ink colorWithAlphaComponent: 0.66], @"textBackgroundColor": Hex(0xffffff), @"controlBackgroundColor": Hex(0xffffff),
           @"disabledControlTextColor": [ink colorWithAlphaComponent: 0.4] } from: system];
      GSTheme *dark = [[PHTheme alloc] initNamed: @"PHDark" colours:
        @{ @"placeholderTextColor": [Hex(0xf2efe8) colorWithAlphaComponent: 0.55], @"textBackgroundColor": Hex(0x11191a), @"controlBackgroundColor": Hex(0x11191a),
           @"disabledControlTextColor": [Hex(0xf2efe8) colorWithAlphaComponent: 0.4] } from: system];
      GSTheme *plain = [[PHTheme alloc] initNamed: @"PHPlain" colours: @{ @"disabledControlTextColor": Hex(0x777777) } from: system];
      Use(light);
      Hints(@"a light theme", [ink colorWithAlphaComponent: 0.66], 4.5);
      Is(@"a light theme", @"off", [ink colorWithAlphaComponent: 0.4]);
      Use(dark);
      Hints(@"switched to a dark one", [Hex(0xf2efe8) colorWithAlphaComponent: 0.55], 4.5);
      Use(plain);
      Hints(@"to one without the key", Hex(0x777777), 0);
      Use(light);
      Hints(@"and back to light", [ink colorWithAlphaComponent: 0.66], 4.5);
#else
      Hints(@"macOS's own", [NSColor placeholderTextColor], 0);
#endif
      printf(gFail ? "PLACEHOLDERCOLOUR FAIL\n" : "PLACEHOLDERCOLOUR OK\n");
    }
  return gFail ? 1 : 0;
}
