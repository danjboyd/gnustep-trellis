/* background: linear-gradient() and -tr-material() (0.20, headless): the
   geometry of CSS Images 3, then pixels: directions, stops, a fade to
   transparent, corners, tokens, a scroll; and a material's look from the
   pack. Prints GRADIENTS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRVirtualBox.h"
#import "../../Source/Engine/TRGradient.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static BOOL Eq(double a, double b) { return fabs(a - b) < 1e-6; }

/* The line's ends in a 200x100 box, as "x,y x,y". */
static BOOL Line(NSString *dir, double x1, double y1, double x2, double y2)
{
  TRGradient *g = [TRGradient gradientWithCSS: [NSString stringWithFormat: @"linear-gradient(%@red, blue)", dir] why: NULL];
  TRPoint a = { 0, 0 }, b = { 0, 0 };
  [g getStart: &a end: &b inSize: TRSizeMake(200, 100)];
  BOOL ok = g != nil && Eq(a.x, x1) && Eq(a.y, y1) && Eq(b.x, x2) && Eq(b.y, y2);
  if (!ok) printf("     %g,%g %g,%g\n", a.x, a.y, b.x, b.y);
  return ok;
}
static BOOL Places(NSString *stops, double length, NSArray *want)
{
  TRGradient *g = [TRGradient gradientWithCSS: [NSString stringWithFormat: @"linear-gradient(%@)", stops] why: NULL];
  if ([g.colours count] != [want count]) return NO;
  double p[16];
  [g getPlaces: p forLength: length];
  for (NSUInteger i = 0; i < [want count]; i++) if (!Eq(p[i], [want[i] doubleValue])) { printf("     %lu: %g\n", (unsigned long)i, p[i]); return NO; }
  return YES;
}
static NSString *Why(NSString *css) { return TRBackgroundProblem(css) ?: @""; }

static NSBitmapImageRep *gShot;
static NSWindow *gWin;
/* A 200x100 box with the style, on white. */
static void Draw(NSString *markup)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    [NSString stringWithFormat: @"<column style=\"background-color: #ffffff\">%@</column>", markup] name: @"g.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  [gWin setContentView: b];
  [b setFrame: NSMakeRect(0, 0, 200, 100)];
  [b layoutTrellis];
  [b display];
  gShot = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
  [b cacheDisplayInRect: [b bounds] toBitmapImageRep: gShot];
}
static BOOL At(double x, double y, int r, int g, int b)
{
  double k = [gShot pixelsWide] / 200.0;
  NSUInteger p[5] = { 0, 0, 0, 255, 0 };
  [gShot getPixel: p atX: (NSInteger)(x * k) y: (NSInteger)(y * k)];
  BOOL ok = labs((long)p[0] - r) <= 6 && labs((long)p[1] - g) <= 6 && labs((long)p[2] - b) <= 6;
  if (!ok) printf("     at %g,%g: %lu %lu %lu\n", x, y, (unsigned long)p[0], (unsigned long)p[1], (unsigned long)p[2]);
  return ok;
}
/* A list's rows used again for other items: each 100 tall, one at a time in
   sight. Every third has a gradient by its class, a third another one of the
   same size, and a third a plain colour. */
@interface Hot : NSObject
@property (nonatomic) NSInteger kind;
@end
@implementation Hot
- (BOOL)red { return _kind == 0; }
- (BOOL)green { return _kind == 1; }
+ (NSSet *)keyPathsForValuesAffectingRed { return [NSSet setWithObject: @"kind"]; }
+ (NSSet *)keyPathsForValuesAffectingGreen { return [NSSet setWithObject: @"kind"]; }
@end
@interface Rows : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Rows
@end
static void Shoot(NSView *b)
{
  [b display];
  gShot = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
  [b cacheDisplayInRect: [b bounds] toBitmapImageRep: gShot];
}
static BOOL Shows(NSInteger kind)
{
  if (kind == 0) return At(50, 2, 250, 0, 5) && At(50, 97, 5, 0, 250);
  if (kind == 1) return At(50, 2, 0, 250, 5) && At(50, 97, 0, 5, 250);
  return At(50, 2, 128, 128, 128) && At(50, 97, 128, 128, 128);
}
static void RowsUsedAgain(void)
{
  Rows *m = [Rows new];
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = 0; i < 40; i++) { Hot *h = [Hot new]; h.kind = i % 3; [a addObject: h]; }
  m.rows = a;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column><style>.r { height: 100px; background: #808080 } .hot { background: linear-gradient(#ff0000, #0000ff) } .go { background: linear-gradient(#00ff00, #0000ff) }</style>"
    @"<virtual id=\"v\" no-outlet=\"yes\" items=\"rows\" estimated-size=\"100\" height=\"100\"><template id=\"t\"><box class=\"r\" bind-class=\"hot: red; go: green\"/></template></virtual></column>"
                                                      name: @"rows.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  [gWin setContentView: b];
  [b setFrame: NSMakeRect(0, 0, 200, 100)];
  [b layoutTrellis];
  TRVirtualBox *v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: b];
  NSMutableSet *views = [NSMutableSet set];
  NSInteger right = 0;
  for (NSInteger n = 0; n < 80; n++)
    {
      NSInteger i = n < 40 ? n : (n * 7) % 40;   /* down, then about */
      [v scrollToItemAtIndex: i position: TRVirtualScrollPositionTop];
      [b layoutTrellis];
      Shoot(b);
      NSView *row = [v viewForItemAtIndex: i];
      if (row) [views addObject: [NSValue valueWithNonretainedObject: row]];
      if (Shows(i % 3)) right++; else printf("     item %ld\n", (long)i);
    }
  printf("     %ld of 80 right, in %lu views\n", (long)right, (unsigned long)[views count]);
  Expect("a row used again has its own item's gradient, or none", right == 80 && [views count] < 20);
}

#define BOX(css) @"<box style=\"width: 200px; height: 100px; " css @"\"/>"

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Expect("no direction: down", Line(@"", 100, 0, 100, 100));
      Expect("90deg: to the right", Line(@"90deg, ", 0, 50, 200, 50) && Line(@"to right, ", 0, 50, 200, 50) && Line(@"0.25turn, ", 0, 50, 200, 50));
      Expect("0deg: up", Line(@"0deg, ", 100, 100, 100, 0) && Line(@"to top, ", 100, 100, 100, 0));
      Expect("45deg reaches the corners' level", Line(@"45deg, ", 25, 125, 175, -25));
      Expect("to a corner: the middle colour is on the other diagonal", Line(@"to top right, ", 60, 130, 140, -30) && Line(@"to right top, ", 60, 130, 140, -30));
      Expect("places: spread evenly", Places(@"red, lime, blue", 100, @[ @0, @0.5, @1 ]) && Places(@"red, lime 20%, blue, black", 100, @[ @0, @0.2, @0.6, @1 ]));
      Expect("places: px, twice, and never back", Places(@"red 10px, blue 50%", 200, @[ @0.05, @0.5 ])
             && Places(@"red 0 50%, blue 50% 100%", 100, @[ @0, @0.5, @0.5, @1 ]) && Places(@"red 60%, blue 20%", 100, @[ @0.6, @0.6 ]));
      Expect("a comma in a colour isn't a stop's", Places(@"rgba(1, 2, 3, 0.5), rgb(1 2 3) 40%", 100, @[ @0, @0.4 ]));
      Expect("what's wrong is said", [Why(@"linear-gradient(red)") rangeOfString: @"two colours"].length && [Why(@"linear-gradient(to up, red, blue)") rangeOfString: @"direction"].length
             && [Why(@"linear-gradient(90, red, blue)") rangeOfString: @"angle"].length && [Why(@"linear-gradient(red, 40%, blue)") rangeOfString: @"between two colours"].length
             && [Why(@"linear-gradient(red 2em, blue)") rangeOfString: @"px"].length && [Why(@"conic-gradient(red, blue)") rangeOfString: @"only linear"].length
             && [Why(@"linear-gradient(red, blue), linear-gradient(red, blue)") rangeOfString: @"layers"].length && [Why(@"linear-gradient(red,, blue)") rangeOfString: @"empty"].length);
      Expect("...and nothing of what's right", [Why(@"rgba(1, 2, 3, 0.4)") length] == 0 && [Why(@"linear-gradient(red, blue)") length] == 0 && [Why(@"-tr-material(card)") length] == 0);

      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 200, 100) styleMask: NSWindowStyleMaskBorderless
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      Draw(BOX(@"background: linear-gradient(to right, #ff0000, #0000ff)"));
      Expect("to the right: red, purple, blue", At(1, 50, 254, 0, 1) && At(100, 50, 127, 0, 127) && At(198, 50, 2, 0, 253));
      Draw(BOX(@"background: linear-gradient(#ff0000, #0000ff)"));
      Expect("down: red at the top", At(100, 1, 251, 0, 4) && At(100, 98, 4, 0, 251));
      Draw(BOX(@"background: linear-gradient(90deg, #ff0000 0 50%, #0000ff 50% 100%)"));
      Expect("a hard edge", At(96, 50, 255, 0, 0) && At(104, 50, 0, 0, 255));
      Draw(BOX(@"background: linear-gradient(90deg, #ff0000 25%, #0000ff 75%)"));
      Expect("before the first and after the last stop: their colours", At(10, 50, 255, 0, 0) && At(190, 50, 0, 0, 255) && At(100, 50, 127, 0, 127));
      Draw(BOX(@"background: linear-gradient(90deg, #ff0000 -50%, #0000ff 150%)"));
      Expect("stops outside the box", At(1, 50, 191, 0, 64) && At(198, 50, 64, 0, 191));
      Draw(BOX(@"background: linear-gradient(90deg, #ff0000, transparent)"));
      Expect("a fade is of its own colour, not to grey", At(100, 50, 255, 127, 127));
      Draw(BOX(@"background-color: #00ff00; background: linear-gradient(90deg, #ff0000, transparent)"));
      Expect("...over background-color", At(1, 50, 254, 1, 0) && At(198, 50, 2, 253, 0));
      Draw(BOX(@"border-radius: 40px; background: linear-gradient(#ff0000, #ff0000)"));
      Expect("inside the corners", At(3, 3, 255, 255, 255) && At(100, 50, 255, 0, 0));
      Draw(@"<box style=\"--a: #ff0000; --way: to left; width: 200px; height: 100px; background: linear-gradient(var(--way), var(--a), #0000ff)\"/>");
      Expect("var() in it", At(198, 50, 253, 0, 2) && At(1, 50, 1, 0, 254));
      Draw(@"<scroll style=\"width: 200px; height: 100px; background: linear-gradient(90deg, #ff0000, #0000ff)\"><box style=\"height: 10px\"/></scroll>");
      Expect("on a <scroll>", At(40, 50, 204, 0, 51) && At(150, 50, 64, 0, 191));

      RowsUsedAgain();

      NSColor *side = TRColorFromCSS(@"var(--tr-sidebar)"), *mat = TRColorFromCSS(@"-tr-material(sidebar)");
      Expect("a material without a pack's look: its token's colour", mat != nil && [mat isEqual: side]);
      BOOL all = YES;
      for (NSString *m in TRMaterialNames()) if (TRColorFromCSS([NSString stringWithFormat: @"-tr-material(%@)", m]) == nil) { printf("     %s\n", [m UTF8String]); all = NO; }
      Expect("every material has one", all);
      NSError *err = nil;
      TRRolePack *pack = [TRRolePack packWithComponentsString:
        @"<components><kind element=\"material\" name=\"sidebar\">background: linear-gradient(90deg, #ff0000, #0000ff)</kind>"
        @"<kind element=\"material\" name=\"card\">background-color: #008000</kind>"
        @"<kind element=\"material\" name=\"header\">background: -tr-material(header)</kind></components>" name: @"p" error: &err];
      if (pack == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
      Draw(BOX(@"background: -tr-material(sidebar)"));
      Expect("the pack's gradient", At(1, 50, 254, 0, 1) && At(198, 50, 2, 0, 253));
      Draw(BOX(@"background: -tr-material(card)"));
      Expect("the pack's colour", At(100, 50, 0, 128, 0));
      Draw(BOX(@"background: -tr-material(header)"));
      Expect("one that names itself draws nothing, and ends", At(100, 50, 255, 255, 255));
      [gWin close];
    }
  printf("%s\n", gFail ? "GRADIENTS FAIL" : "GRADIENTS OK");
  return gFail ? 1 : 0;
}
