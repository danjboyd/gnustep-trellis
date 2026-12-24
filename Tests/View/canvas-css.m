/* A canvas takes background-color from its element's CSS, whoever made it
   (aimanager-next: a registered element whose factory returns a
   TRCanvasView and sets backgroundColor in code; under Cromatica the
   table must follow the theme's tokens from its markup, with no code).
   - <canvas> and a registered element's canvas: CSS background-color,
     var() included, sets backgroundColor;
   - CSS wins over the factory's colour; without CSS the factory's stays;
   - a class added from code or a style set from code changes it, and
     taking the class away puts the factory's colour back.
   Prints CANVASCSS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSColor *RGB(NSColor *c)
{
#ifdef GNUSTEP
  return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
}
static BOOL Same(NSColor *a, NSColor *b)
{
  a = RGB(a); b = RGB(b);
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.01 && fabs([a greenComponent] - [b greenComponent]) < 0.01
    && fabs([a blueComponent] - [b blueComponent]) < 0.01;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSColor *red = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
      TRElementRegistry *reg = [TRElementRegistry new];
      [reg registerElement: @"test-table" props: @{} acceptsChildren: NO
                   factory: ^NSView *(TRElementContext *c, NSError **e) {
                     (void)c; (void)e;
                     TRCanvasView *cv = [[TRCanvasView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
                     cv.backgroundColor = red;   /* the app's colour, in code */
                     return cv;
                   } error: NULL];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = reg;
      NSError *err = nil;
      NSString *src =
        @"<column id=\"root\"><style> .green { background-color: #00ff00; } </style>"
        @"<canvas id=\"plain\" style=\"background-color: var(--tr-window); height: 40px\"/>"
        @"<test-table id=\"styled\" style=\"background-color: var(--tr-surface); height: 40px\"/>"
        @"<test-table id=\"bare\" style=\"height: 40px\"/>"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"cc.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: o error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nCANVASCSS FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];
      TRCanvasView *plain = (TRCanvasView *)[TRLoader viewWithIdentifier: @"plain" inView: root];
      TRCanvasView *styled = (TRCanvasView *)[TRLoader viewWithIdentifier: @"styled" inView: root];
      TRCanvasView *bare = (TRCanvasView *)[TRLoader viewWithIdentifier: @"bare" inView: root];

      Expect("<canvas>: background-color var(--tr-window) sets its colour", Same(plain.backgroundColor, TRColorFromCSS(@"var(--tr-window)")));
      Expect("a registered element's canvas: CSS wins over the factory's colour (--tr-surface)",
             Same(styled.backgroundColor, TRColorFromCSS(@"var(--tr-surface)")));
      Expect("...without CSS, the factory's colour stays (red)", Same(bare.backgroundColor, red));

      TRBoxView *box = (TRBoxView *)[bare superview];
      [box setTrellisClass: @"green" enabled: YES forSubview: bare];
      Expect("a class added from code sets it (green)", Same(bare.backgroundColor, TRColorFromCSS(@"#00ff00")));
      [box setTrellisClass: @"green" enabled: NO forSubview: bare];
      Expect("...and taking the class away puts the factory's colour back (red)", Same(bare.backgroundColor, red));
      [box setStyleDeclarations: @"height: 40px; background-color: var(--tr-surface)" forSubview: bare];
      Expect("a style set from code sets it (--tr-surface)", Same(bare.backgroundColor, TRColorFromCSS(@"var(--tr-surface)")));

      printf(gFail ? "CANVASCSS FAIL\n" : "CANVASCSS OK\n");
    }
  return gFail ? 1 : 0;
}
