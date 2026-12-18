/* Box painting and hiding (headless): dashed and dotted borders leave
   gaps along an edge, solid and double ones don't; `border: 2px none` has
   no width; per-side borders (border-right: ...) paint
   their side only. hidden="yes" and -setHidden:forSubview: take a view out of
   the layout without touching its style, so showing it again restores
   the style's own display. AccentColor and LinkText are never grey. A
   button with background-color and border-radius draws them (R5).
   Box colours parsed once and reused (Phase D) still follow every
   restyle, every spelling, and a system colour's change between draws.
   Prints BOXPAINT OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Renders a 120x40 box with the given style on white and counts the
   pixels along row y (from the top) that are mostly red. */
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
/* A theme that paints one surface style itself (red, in the path it's
   given) and declines every other. */
static NSUInteger gSurfaceCalls;
@interface GSTheme (TestSurface)
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path frame:(NSRect)frame view:(NSView *)view;
@end
@implementation GSTheme (TestSurface)
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path frame:(NSRect)frame view:(NSView *)view
{
  gSurfaceCalls++;
  if (![style isEqualToString: @"TestSatin"]) return NO;
  [[NSColor redColor] set];
  [path fill];
  return YES;
}
@end
#endif

static NSBitmapImageRep *Render(NSString *style)
{
  TRBoxView *outer = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 0"];
  TRBoxView *b = [[TRBoxView alloc] initWithStyle: style];
  [outer addSubview: b style: @"width: 120px; height: 40px"];
  /* GNUstep draws only views in a window. */
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 40)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: outer];
  [outer setFrame: NSMakeRect(0, 0, 120, 40)];
  [outer layoutTrellis];
  [outer display];
  NSBitmapImageRep *rep = [outer bitmapImageRepForCachingDisplayInRect: [outer bounds]];
  [outer cacheDisplayInRect: [outer bounds] toBitmapImageRep: rep];
  return rep;
}

static BOOL IsRed(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return [c redComponent] > 0.7 && [c greenComponent] < 0.4 && [c blueComponent] < 0.4;
}

static NSInteger RedRun(NSBitmapImageRep *rep, NSInteger y, NSInteger *transitions)
{
  NSInteger n = 0, t = 0;
  BOOL prev = NO;
  /* Skip the corners. */
  for (NSInteger x = 12; x < [rep pixelsWide] - 12; x++)
    {
      BOOL red = IsRed(rep, x, y);
      if (red) n++;
      if (x > 12 && red != prev) t++;
      prev = red;
    }
  if (transitions) *transitions = t;
  return n;
}

/* The colour at the middle of each subview of root, from the top-left. */
static NSColor *PixelIn(TRBoxView *root, NSView *v, CGFloat dx, CGFloat dy)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  CGFloat sc = [rep pixelsWide] / NSWidth([root bounds]);
  NSRect f = TestRectIn(root, v);
  CGFloat y = [root isFlipped] ? NSMinY(f) + dy : NSHeight([root bounds]) - NSMaxY(f) + dy;
  return [[rep colorAtX: (NSInteger)((NSMinX(f) + dx) * sc) y: (NSInteger)(y * sc)]
           colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

static BOOL Near(NSColor *c, CGFloat r, CGFloat g, CGFloat b)
{
  return c != nil && fabs([c redComponent] - r) < 0.1 && fabs([c greenComponent] - g) < 0.1
         && fabs([c blueComponent] - b) < 0.1;
}

static BOOL SameColor(NSColor *a, NSColor *b)
{
  return Near(a, [b redComponent], [b greenComponent], [b blueComponent]);
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      NSInteger span = 120 - 24, t = 0, n;
      CGFloat scale = 1;

      NSBitmapImageRep *solid = Render(@"border: 4px solid #ff0000");
      scale = [solid pixelsWide] / 120.0;
      n = RedRun(solid, (NSInteger)(2 * scale), &t);
      Expect("solid: the top edge is unbroken", n >= (NSInteger)(span * scale) - 1 && t == 0);

      NSBitmapImageRep *dashed = Render(@"border: 4px dashed #ff0000");
      n = RedRun(dashed, (NSInteger)(2 * scale), &t);
      printf("     dashed: %ld red of %ld, %ld transitions\n", (long)n, (long)(span * scale), (long)t);
      Expect("dashed: the top edge has gaps", n > span * scale * 0.4 && n < span * scale * 0.8 && t >= 6);

      NSBitmapImageRep *dotted = Render(@"border: 4px dotted #ff0000");
      n = RedRun(dotted, (NSInteger)(2 * scale), &t);
      printf("     dotted: %ld red of %ld, %ld transitions\n", (long)n, (long)(span * scale), (long)t);
      Expect("dotted: the top edge is dots", n > span * scale * 0.2 && n < span * scale * 0.7 && t >= 16);

      NSBitmapImageRep *dbl = Render(@"border: 6px double #ff0000");
      Expect("double: outer line drawn", RedRun(dbl, (NSInteger)(1 * scale), NULL) >= (NSInteger)(span * scale) - 1);
      Expect("double: gap between the lines", RedRun(dbl, (NSInteger)(3 * scale), NULL) == 0);
      Expect("double: inner line drawn", RedRun(dbl, (NSInteger)(5 * scale), NULL) >= (NSInteger)(span * scale) - 1);

      /* The standalone property works too. */
      NSBitmapImageRep *longhand = Render(@"border-width: 4px; border-style: dashed; border-color: #ff0000");
      RedRun(longhand, (NSInteger)(2 * scale), &t);
      printf("     longhand: %ld transitions\n", (long)t);
      Expect("border-style: dashed (longhand) has gaps", t >= 6);

      TRBoxView *none = [[TRBoxView alloc] initWithStyle: @"border: 2px none #ff0000"];
      [none setFrame: NSMakeRect(0, 0, 50, 50)];
      [none layoutTrellis];
      Expect("border: 2px none has no width", [none.node layoutBorderForEdge: TREdgeTop] == 0);

      /* Per-side borders: a sidebar's right divider only. */
      {
        NSBitmapImageRep *side = Render(@"border-right: 4px solid #ff0000");
        NSInteger right = [side pixelsWide] - (NSInteger)(2 * scale), mid = [side pixelsHigh] / 2;
        Expect("border-right paints the right edge", IsRed(side, right, mid));
        Expect("and not the left or top", !IsRed(side, (NSInteger)(2 * scale), mid)
               && !IsRed(side, [side pixelsWide] / 2, (NSInteger)(2 * scale)));
        NSBitmapImageRep *mixed = Render(@"border: 4px solid #ff0000; border-bottom: 4px dashed #ff0000");
        NSInteger bt = 0;
        RedRun(mixed, [mixed pixelsHigh] - (NSInteger)(2 * scale) - 1, &bt);
        Expect("border-bottom: dashed after border: solid dashes the bottom only",
               bt >= 6 && RedRun(mixed, (NSInteger)(2 * scale), NULL) >= (NSInteger)(span * scale) - 1);
        NSBitmapImageRep *none = Render(@"border-left: 4px solid #ff0000; border: none");
        Expect("border: none afterwards clears a side", !IsRed(none, (NSInteger)(2 * scale), [none pixelsHigh] / 2));
        TRBoxView *b = [[TRBoxView alloc] initWithStyle: @"border-top: 2px solid -tr-separator; border-left: 1px dotted red"];
        Expect("side widths go into layout", [b.node.style borderWidthForEdge: TREdgeTop].value == 2
               && [b.node.style borderWidthForEdge: TREdgeLeft].value == 1
               && [b.node.style borderWidthForEdge: TREdgeRight].value == 0);
        Expect("a side's colour and style are kept",
               [b.node.style.otherDeclarations[@"border-top-color"] isEqualToString: @"-tr-separator"]
               && [b.node.style.otherDeclarations[@"border-left-style"] isEqualToString: @"dotted"]);
      }

      /* AccentColor and LinkText have a hue even in GNUstep's default
         theme, whose selectedControlColor is white. */
      for (NSString *name in @[@"AccentColor", @"LinkText"])
        {
          NSColor *c = [TRColorFromCSS(name) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          CGFloat r = [c redComponent], g = [c greenComponent], bl = [c blueComponent];
          printf("     %s: %.2f %.2f %.2f\n", [name UTF8String], r, g, bl);
          Expect([[name stringByAppendingString: @" is a colour, not grey or white"] UTF8String],
                 c != nil && MAX(r, MAX(g, bl)) - MIN(r, MIN(g, bl)) >= 0.15);
        }

      /* A consumer's path: `border: 2px solid accentcolor` (lowercase) set
         with -setStyleDeclarations:forSubview: after the first layout. */
      {
        TRBoxView *outer = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff"];
        TRBoxView *row = [[TRBoxView alloc] initWithStyle: nil];
        [outer addSubview: row style: @"width: 120px; height: 40px"];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 40)
                                                  styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: outer];
        [outer setFrame: NSMakeRect(0, 0, 120, 40)];
        [outer layoutTrellis];
        [outer display];
        [outer setStyleDeclarations: @"border: 2px solid accentcolor" forSubview: row];
        [outer layoutTrellis];
        [outer display];
        NSBitmapImageRep *rep = [outer bitmapImageRepForCachingDisplayInRect: [outer bounds]];
        [outer cacheDisplayInRect: [outer bounds] toBitmapImageRep: rep];
        NSColor *c = [[rep colorAtX: [rep pixelsWide] / 2 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        printf("     accent border pixel: %.2f %.2f %.2f\n", [c redComponent], [c greenComponent], [c blueComponent]);
        Expect("border: 2px solid accentcolor set after layout paints a blue edge",
               [c blueComponent] > 0.6 && [c redComponent] < 0.5);
      }


      /* Phase D: box colours are parsed once per CSS text and reused.
         Every restyle must still repaint with the new colour, a box
         sharing the old text keeps it, other spellings of a colour work,
         border colours follow too, and a system colour (canvas) is never
         frozen: it follows a change of the system colours between draws. */
      {
        TRBoxView *root = [[TRBoxView alloc] initWithStyle:
          @"flex-direction: row; gap: 4px; padding: 4px; background-color: #ffffff"];
        TRBoxView *p = [[TRBoxView alloc] initWithStyle: nil];
        TRBoxView *q = [[TRBoxView alloc] initWithStyle: nil];
        TRBoxView *u = [[TRBoxView alloc] initWithStyle: nil];
        TRBoxView *s = [[TRBoxView alloc] initWithStyle: nil];
        [root addSubview: p style: @"width: 40px; height: 40px; background-color: #ff0000"];
        [root addSubview: q style: @"width: 40px; height: 40px; background-color: #ff0000"];
        [root addSubview: u style: @"width: 40px; height: 40px; background-color: #FF0000"];
        [root addSubview: s style: @"width: 40px; height: 40px; background-color: canvas"];
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 184, 48)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        [pw setContentView: root];
        [root setFrame: NSMakeRect(0, 0, 184, 48)];
        [root layoutTrellis];
        Expect("paint cache: two boxes with the same colour text both paint it",
               Near(PixelIn(root, p, 20, 20), 1, 0, 0) && Near(PixelIn(root, q, 20, 20), 1, 0, 0));
        Expect("paint cache: an upper-case spelling paints the same colour",
               Near(PixelIn(root, u, 20, 20), 1, 0, 0));
        [root setStyleDeclarations: @"background-color: #00ff00" forSubview: p];
        [root layoutTrellis];
        Expect("paint cache: a restyled box repaints with its new colour",
               Near(PixelIn(root, p, 20, 20), 0, 1, 0));
        Expect("paint cache: the box still using the old text keeps it",
               Near(PixelIn(root, q, 20, 20), 1, 0, 0));
        [root setStyleDeclarations: @"background-color: rgb(0, 0, 255)" forSubview: p];
        [root layoutTrellis];
        Expect("paint cache: rgb() after a hex colour repaints",
               Near(PixelIn(root, p, 20, 20), 0, 0, 1));
        [root setStyleDeclarations: @"background-color: #ff0000" forSubview: p];
        [root layoutTrellis];
        Expect("paint cache: going back to a cached text repaints it",
               Near(PixelIn(root, p, 20, 20), 1, 0, 0));
        [root setStyleDeclarations: @"border: 4px solid #0000ff" forSubview: q];
        [root layoutTrellis];
        Expect("paint cache: a border colour paints", Near(PixelIn(root, q, 20, 1), 0, 0, 1));
        [root setStyleDeclarations: @"border-top-color: #00ff00" forSubview: q];
        [root layoutTrellis];
        Expect("paint cache: a per-side colour change repaints that side only",
               Near(PixelIn(root, q, 20, 1), 0, 1, 0) && Near(PixelIn(root, q, 1, 20), 0, 0, 1));

        NSColor *before = PixelIn(root, s, 20, 20);
#ifdef GNUSTEP
        /* GNUstep has no appearance API: change the system colour list
           the way a theme change does, then redraw. */
        NSColorList *sys = [NSColorList colorListNamed: @"System"];
        NSColor *old = [sys colorWithKey: @"textBackgroundColor"];
        NSColor *probe = [NSColor colorWithCalibratedRed: 0.2 green: 0.6 blue: 0.4 alpha: 1];
        [sys setColor: probe forKey: @"textBackgroundColor"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification
                                                            object: nil];
        [s setNeedsDisplay: YES];
        NSColor *after = PixelIn(root, s, 20, 20);
        printf("     canvas: %.2f %.2f %.2f -> %.2f %.2f %.2f\n", [before redComponent], [before greenComponent],
               [before blueComponent], [after redComponent], [after greenComponent], [after blueComponent]);
        Expect("paint cache: canvas follows a system colour change between draws",
               Near(after, 0.2, 0.6, 0.4));
        if (old) [sys setColor: old forKey: @"textBackgroundColor"];
        [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification
                                                            object: nil];
#else
        [root setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameDarkAqua]];
        [s setNeedsDisplay: YES];
        NSColor *after = PixelIn(root, s, 20, 20);
        printf("     canvas: %.2f %.2f %.2f -> %.2f %.2f %.2f\n", [before redComponent], [before greenComponent],
               [before blueComponent], [after redComponent], [after greenComponent], [after blueComponent]);
        Expect("paint cache: canvas follows the appearance between draws",
               !SameColor(before, after) && [after redComponent] < 0.5);
        [root setAppearance: [NSAppearance appearanceNamed: NSAppearanceNameAqua]];
        [s setNeedsDisplay: YES];
        Expect("paint cache: and back", SameColor(PixelIn(root, s, 20, 20), before));
#endif
      }

      /* Hiding. */
      NSString *spec =
        @"<row id=\"bar\">\n"
        @"  <label id=\"a\" hidden>Alpha</label>\n"
        @"  <label id=\"b\">Beta</label>\n"
        @"  <box id=\"card\" class=\"card\" hidden=\"yes\"><label>Card</label></box>\n"
        @"</row>\n"
        @"<style> .card { display: grid; width: 40px; } </style>\n";
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"hide.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      [root setFrame: NSMakeRect(0, 0, 300, 40)];
      [root layoutTrellis];
      NSView *a = [TRLoader viewWithIdentifier: @"a" inView: root];
      NSView *b = [TRLoader viewWithIdentifier: @"b" inView: root];
      TRBoxView *card = (TRBoxView *)[TRLoader viewWithIdentifier: @"card" inView: root];
      Expect("a bare hidden attribute hides", [a isHidden] && [root isSubviewHidden: a]);
      Expect("hidden=yes hides", [card isHidden]);
      Expect("hidden views take no space", NSMinX([b frame]) < 1);
      [root setHidden: NO forSubview: a];
      [root layoutTrellis];
      Expect("setHidden:NO shows it again", ![a isHidden] && NSMinX([b frame]) > 10);
      /* A merge of other declarations doesn't change it either way. */
      [root setStyleDeclarations: @"width: 40px" forSubview: card];
      [root layoutTrellis];
      Expect("setStyleDeclarations: leaves a hidden view hidden", [card isHidden]);
      [root setHidden: NO forSubview: card];
      [root layoutTrellis];
      Expect("shown again with the style's own display (grid)",
             ![card isHidden] && card.node.style.display == TRDisplayGrid);
      [root setStyleDeclarations: @"display: none" forSubview: b];
      [root layoutTrellis];
      Expect("isSubviewHidden: is YES for display: none too", [b isHidden] && [root isSubviewHidden: b]);
      [root setHidden: NO forSubview: b];
      [root layoutTrellis];
      Expect("setHidden:NO doesn't override display: none", [b isHidden]);

      NSString *bad = @"<column><label hidden=\"maybe\">X</label></column>\n";
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString: bad name: @"bad.trellis" error: &err];
      err = nil;
      Expect("hidden=\"maybe\" is a load error",
             bd && [TRLoader loadDocument: bd owner: nil error: &err] == nil && err != nil);

      /* A button styled with a background and border-radius (R5 in
         Tests/Reference/html) draws them itself and is its padding
         around one line of title, as in a browser. */
      {
        NSString *bs = @"<column class=\"c\"><row><button id=\"go\" class=\"go\">Ask</button>"
          @"<button id=\"plain\">Ask</button></row><row><label id=\"line\" class=\"go\">Ask</label></row></column>\n"
          @"<style> .c { background-color: #ffffff; padding: 0; } "
          @".go { background-color: #ff0000; border-radius: 10px; padding: 6px 12px; } "
          @"#go { color: #ffffff; } </style>\n";
        err = nil;
        TRMarkupDocument *bdoc = [TRMarkupDocument documentWithString: bs name: @"btn.trellis" error: &err];
        TRBoxView *broot = bdoc ? [TRLoader loadDocument: bdoc owner: nil error: &err] : nil;
        if (broot == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
        NSWindow *bw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 60)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [bw setReleasedWhenClosed: NO];
        [bw setContentView: broot];
        [broot setFrame: NSMakeRect(0, 0, 200, 60)];
        [broot layoutTrellis];
        NSButton *go = (NSButton *)[TRLoader viewWithIdentifier: @"go" inView: broot];
        NSButton *plain = (NSButton *)[TRLoader viewWithIdentifier: @"plain" inView: broot];
        NSTextField *line = (NSTextField *)[TRLoader viewWithIdentifier: @"line" inView: broot];
        CGFloat lineH = NSHeight([line frame]) - 12;   /* the label has the same padding */
        Expect("a styled button is its padding around one line of title",
               fabs(NSHeight([go frame]) - (lineH + 12)) <= 1);
        printf("     go %.1f x %.1f, line %.1f x %.1f\n", NSWidth([go frame]), NSHeight([go frame]),
               NSWidth([line frame]), NSHeight([line frame]));
        /* Against the title's own size: on Cocoa a label is 4 px wider than
           its text (NSTextField's inset; B3 in design-html-gaps.md). */
        Expect("and 12 px of padding each side of the title",
               fabs(NSWidth([go frame]) - (ceil([[go attributedTitle] size].width) + 24)) <= 1);
        Expect("a plain button keeps its bezel cell",
               ![[plain cell] isKindOfClass: [TRFlatButtonCell class]]);
        [broot display];
        NSBitmapImageRep *rep = [broot bitmapImageRepForCachingDisplayInRect: [broot bounds]];
        [broot cacheDisplayInRect: [broot bounds] toBitmapImageRep: rep];
        CGFloat sc = [rep pixelsWide] / 200.0;
        NSRect f = [go frame];
        /* Pixel rows count from the top; the box is flipped or not. */
        NSInteger midY = (NSInteger)(([broot isFlipped] ? NSMidY(f) : 60 - NSMidY(f)) * sc);
        NSInteger topY = (NSInteger)(([broot isFlipped] ? NSMinY(f) + 0.5 : 60 - NSMaxY(f) + 0.5) * sc);
        Expect("its background fills the padding",
               IsRed(rep, (NSInteger)((NSMinX(f) + 3) * sc), midY));
        Expect("and its corners are rounded", !IsRed(rep, (NSInteger)((NSMinX(f) + 0.5) * sc), topY));
        /* Restyling the button updates its fill. */
        [(TRBoxView *)[go superview] setStyleDeclarations: @"background-color: #0000ff" forSubview: go];
        [broot layoutTrellis];
        [broot display];
        [broot cacheDisplayInRect: [broot bounds] toBitmapImageRep: rep];
        Expect("a new background-color repaints it", !IsRed(rep, (NSInteger)((NSMinX(f) + 3) * sc), midY));
        /* A new title keeps the style's colour and re-sizes the button. */
        [go setTitle: @"Ask a colleague"];
        [broot layoutTrellis];
        NSColor *tc = [[[go attributedTitle] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]
                        colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        Expect("-setTitle: on a styled button keeps its colour",
               tc != nil && [tc redComponent] > 0.95 && [tc greenComponent] > 0.95 && [tc blueComponent] > 0.95);
        Expect("and the button follows the new title's width",
               fabs(NSWidth([go frame]) - (ceil([[go attributedTitle] size].width) + 24)) <= 1
               && NSWidth([go frame]) > NSWidth(f) + 20);
      }
    }
  /* -tr-separators: a line between rows, none after the last. */
  {
    TRBoxView *outer = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 0"];
    TRBoxView *list = [[TRBoxView alloc] initWithStyle: @"flex-direction: column; -tr-separators: 2px solid #ff0000"];
    for (int i = 0; i < 3; i++)
      [list addSubview: [[TRBoxView alloc] initWithFrame: NSZeroRect] style: @"height: 20px"];
    [outer addSubview: list style: @"width: 120px; height: 60px"];
    NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 60)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
    [win setReleasedWhenClosed: NO];
    [win setContentView: outer];
    [outer setFrame: NSMakeRect(0, 0, 120, 60)];
    [outer layoutTrellis];
    [outer display];
    NSBitmapImageRep *rep = [outer bitmapImageRepForCachingDisplayInRect: [outer bounds]];
    [outer cacheDisplayInRect: [outer bounds] toBitmapImageRep: rep];
    CGFloat sc = [rep pixelsHigh] / 60.0;
    NSInteger reds = 0, x = (NSInteger)(60 * sc);
    BOOL prev = NO;
    for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
      {
        BOOL r = IsRed(rep, x, y);
        if (r && !prev) reds++;
        prev = r;
      }
    BOOL bottomClear = !IsRed(rep, x, [rep pixelsHigh] - 2) && !IsRed(rep, x, 1);
    Expect("-tr-separators: two lines between three rows, none at the ends", reds == 2 && bottomClear);
    /* A translucent colour blends over the background (it isn't copied). */
    [list setStyleDeclarations: @"-tr-separators: 2px solid rgba(255, 0, 0, 0.6)"];
    [outer display];
    NSBitmapImageRep *rep2 = [outer bitmapImageRepForCachingDisplayInRect: [outer bounds]];
    [outer cacheDisplayInRect: [outer bounds] toBitmapImageRep: rep2];
    NSInteger tinted = 0;
    for (NSInteger y = 0; y < [rep2 pixelsHigh]; y++)
      {
        NSColor *pc = [[rep2 colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if ([pc redComponent] > 0.9 && [pc greenComponent] > 0.2 && [pc greenComponent] < 0.7 && [pc alphaComponent] > 0.99) tinted++;
      }
    Expect("-tr-separators with a translucent colour blends over the background (pink, opaque pixels)", tinted >= 2);
    /* Rows found through a display: contents wrapper count; a display:
       none row doesn't (it lays out empty, and its node says none). */
    {
      TRBoxView *outer3 = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 0"];
      TRBoxView *list3 = [[TRBoxView alloc] initWithStyle: @"flex-direction: column; -tr-separators: 2px solid #ff0000"];
      [list3 addSubview: [[TRBoxView alloc] initWithFrame: NSZeroRect] style: @"height: 20px"];
      [list3 addSubview: [[TRBoxView alloc] initWithFrame: NSZeroRect] style: @"height: 20px; display: none"];
      TRBoxView *wrap = [[TRBoxView alloc] initWithFrame: NSZeroRect];
      [list3 addSubview: wrap style: @"display: contents"];
      [wrap addSubview: [[TRBoxView alloc] initWithFrame: NSZeroRect] style: @"height: 20px"];
      [wrap addSubview: [[TRBoxView alloc] initWithFrame: NSZeroRect] style: @"height: 20px"];
      [outer3 addSubview: list3 style: @"width: 120px; height: 60px"];
      NSWindow *w3 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 60) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w3 setReleasedWhenClosed: NO];
      [w3 setContentView: outer3];
      [outer3 setFrame: NSMakeRect(0, 0, 120, 60)];
      [outer3 layoutTrellis];
      [outer3 display];
      NSBitmapImageRep *rep3 = [outer3 bitmapImageRepForCachingDisplayInRect: [outer3 bounds]];
      [outer3 cacheDisplayInRect: [outer3 bounds] toBitmapImageRep: rep3];
      NSInteger reds3 = 0;
      BOOL prev3 = NO;
      for (NSInteger y = 0; y < [rep3 pixelsHigh]; y++)
        {
          BOOL r = IsRed(rep3, x, y);
          if (r && !prev3) reds3++;
          prev3 = r;
        }
      if (reds3 != 2) printf("     separator runs (contents, none): %ld\n", (long)reds3);
      Expect("-tr-separators: rows inside a display: contents wrapper count, a display: none row doesn't", reds3 == 2);
      [w3 close];
    }

    {
      /* border-radius: 999px is a pill (radius = half the height), not an
         ellipse: on a 200x40 box the point 30px in on the middle line is
         inside, and so is (25, 6); an ellipse would leave (25, 6) out. */
      TRBoxView *pill = [[TRBoxView alloc] initWithStyle: @"background-color: #ff0000; border-radius: 999px"];
      NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 40)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [pw setReleasedWhenClosed: NO];
      [pw setContentView: pill];
      [pill setFrame: NSMakeRect(0, 0, 200, 40)];
      [pill display];
      NSBitmapImageRep *pr = [pill bitmapImageRepForCachingDisplayInRect: [pill bounds]];
      [pill cacheDisplayInRect: [pill bounds] toBitmapImageRep: pr];
      NSColor *mid = [[pr colorAtX: 30 y: 20] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      NSColor *nearTop = [[pr colorAtX: 25 y: 6] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      NSColor *corner = [[pr colorAtX: 1 y: 1] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect("border-radius: 999px draws a pill (radius clamped to half the height), not an ellipse",
             [mid redComponent] > 0.9 && [mid alphaComponent] > 0.9
             && [nearTop redComponent] > 0.9 && [nearTop alphaComponent] > 0.9
             /* the window shows through the corner (GNUstep reads back the window) */
             && !([corner redComponent] > 0.9 && [corner greenComponent] < 0.2 && [corner alphaComponent] > 0.9));
    }
    {
      /* Per-corner radii: only the top-left rounded (a first row in a boxed list). */
      TRBoxView *pc = [[TRBoxView alloc] initWithStyle: @"background-color: #ff0000; border-top-left-radius: 16px"];
      NSWindow *pw2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 40)
                                                  styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [pw2 setReleasedWhenClosed: NO];
      [pw2 setContentView: pc];
      [pc setFrame: NSMakeRect(0, 0, 200, 40)];
      [pc display];
      NSBitmapImageRep *pr2 = [pc bitmapImageRepForCachingDisplayInRect: [pc bounds]];
      [pc cacheDisplayInRect: [pc bounds] toBitmapImageRep: pr2];
      BOOL (^Red)(NSInteger, NSInteger) = ^BOOL (NSInteger x, NSInteger y) {
        NSColor *c = [[pr2 colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        return [c redComponent] > 0.9 && [c greenComponent] < 0.2 && [c alphaComponent] > 0.9;
      };
      Expect("border-top-left-radius rounds only that corner (top-right, bottom corners square)",
             !Red(1, 1) && Red(198, 1) && Red(1, 38) && Red(198, 38) && Red(30, 20));
    }
    {
      /* Uneven border widths keep their rounded corners (a keycap). */
      TRBoxView *kc = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; border: 2px solid #ff0000; border-bottom-width: 6px; border-radius: 12px"];
      NSWindow *kw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 50)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [kw setReleasedWhenClosed: NO];
      [kw setContentView: kc];
      [kc setFrame: NSMakeRect(0, 0, 100, 50)];
      [kc display];
      NSBitmapImageRep *kr = [kc bitmapImageRepForCachingDisplayInRect: [kc bounds]];
      [kc cacheDisplayInRect: [kc bounds] toBitmapImageRep: kr];
      NSColor *(^K)(NSInteger, NSInteger) = ^NSColor *(NSInteger x, NSInteger y) {
        return [[kr colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      };
      NSColor *corner = K(0, 0), *bottom = K(50, 46), *top = K(50, 0);
      Expect("uneven border widths keep rounded corners; the bottom edge is the heavier one",
             !([corner redComponent] > 0.9 && [corner greenComponent] < 0.2 && [corner alphaComponent] > 0.9)
             && [bottom redComponent] > 0.9 && [bottom greenComponent] < 0.2 && [top redComponent] > 0.9 && [top greenComponent] < 0.2);
    }
    {
      /* box-shadow: painted by the parent, outside the child's box. */
      TRBoxView *outer2 = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 20px"];
      TRBoxView *card = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; width: 100px; height: 40px; box-shadow: 4px 4px 0 0 #ff0000"];
      TRBoxView *soft = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; width: 100px; height: 40px; margin-top: 20px; box-shadow: 0 6px 8px 0 rgba(0, 0, 0, 0.6)"];
      [outer2 addSubview: card];
      [outer2 addSubview: soft];
      NSWindow *sw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 160, 160)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [sw setReleasedWhenClosed: NO];
      [sw setContentView: outer2];
      [outer2 setFrame: NSMakeRect(0, 0, 160, 160)];
      [outer2 layoutTrellis];
      [outer2 display];
      NSBitmapImageRep *sr = [outer2 bitmapImageRepForCachingDisplayInRect: [outer2 bounds]];
      [outer2 cacheDisplayInRect: [outer2 bounds] toBitmapImageRep: sr];
      NSColor *(^At)(NSInteger, NSInteger) = ^NSColor *(NSInteger x, NSInteger y) {
        return [[sr colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      };
      NSRect cf = [card frame], sf = [soft frame];
      NSColor *below = At((NSInteger)NSMidX(cf), (NSInteger)NSMaxY(cf) + 2);
      NSColor *inside = At((NSInteger)NSMidX(cf), (NSInteger)NSMidY(cf));
      NSColor *softBelow = At((NSInteger)NSMidX(sf), (NSInteger)NSMaxY(sf) + 3);
      NSColor *softFar = At((NSInteger)NSMidX(sf), (NSInteger)NSMaxY(sf) + 18);
      Expect("box-shadow: a hard offset shadow shows outside the box, not inside it",
             [below redComponent] > 0.9 && [below greenComponent] < 0.2 && [inside greenComponent] > 0.9);
      Expect("box-shadow: a blurred one darkens just below the box and fades out",
             [softBelow redComponent] < 0.85 && [softFar redComponent] > [softBelow redComponent]);
    }
    {
      /* A shadow that spills past the box that paints it (adwaita: a card
         exactly as wide as its page column had no side shadow) is painted
         by the ancestors, as CSS does, once: the same pixels as a card
         whose parent has room. */
      NSString *cardStyle = @"background-color: #ffffff; width: 100px; height: 40px; box-shadow: 0 2px 8px 2px rgba(0, 0, 0, 0.5)";
      TRBoxView *outer3 = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 20px; flex-direction: row; gap: 30px; align-items: flex-start"];
      TRBoxView *clamp = [[TRBoxView alloc] initWithStyle: @"width: 100px; height: 40px"];
      TRBoxView *inClamp = [[TRBoxView alloc] initWithStyle: cardStyle];
      TRBoxView *roomy = [[TRBoxView alloc] initWithStyle: cardStyle];
      [clamp addSubview: inClamp];
      [outer3 addSubview: clamp];
      [outer3 addSubview: roomy];
      NSWindow *cw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [cw setReleasedWhenClosed: NO];
      [cw setContentView: outer3];
      [outer3 setFrame: NSMakeRect(0, 0, 300, 100)];
      [outer3 layoutTrellis];
      [outer3 display];
      NSBitmapImageRep *cr = [outer3 bitmapImageRepForCachingDisplayInRect: [outer3 bounds]];
      [outer3 cacheDisplayInRect: [outer3 bounds] toBitmapImageRep: cr];
      NSRect a = [clamp frame], b = [roomy frame];
      /* Left, right, above and below each card, the same offsets. */
      CGFloat offs[4][2] = { { -3, 20 }, { 103, 20 }, { 50, -2 }, { 50, 44 } };
      CGFloat worst = 0, darkest = 1;
      for (int i = 0; i < 4; i++)
        {
          NSColor *pa = [[cr colorAtX: (NSInteger)(NSMinX(a) + offs[i][0]) y: (NSInteger)(NSMinY(a) + offs[i][1])] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          NSColor *pb = [[cr colorAtX: (NSInteger)(NSMinX(b) + offs[i][0]) y: (NSInteger)(NSMinY(b) + offs[i][1])] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          worst = MAX(worst, fabs([pa redComponent] - [pb redComponent]));
          darkest = MIN(darkest, [pa redComponent]);
        }
      printf("     spilled shadow: largest difference %.3f, darkest %.3f\n", worst, darkest);
      Expect("box-shadow: a shadow past its parent's edge shows on every side, as one whose parent has room",
             darkest < 0.95 && worst < 0.02);
      [cw close];
    }
    if (reds != 2) printf("     separator runs: %ld\n", (long)reds);
    [win close];
  }
#ifdef GNUSTEP
  /* -tr-theme-style on a box: the theme paints its surface in the
     border-box shape, or declines and the background-color shows. */
  {
    gSurfaceCalls = 0;
    NSBitmapImageRep *ts = Render(@"background-color: #00ff00; border-radius: 12px; -tr-theme-style: TestSatin");
    NSBitmapImageRep *tn = Render(@"background-color: #00ff00; -tr-theme-style: Other");
    NSColor *declined = [[tn colorAtX: 60 y: 20] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    printf("     theme surface calls: %lu\n", (unsigned long)gSurfaceCalls);
    Expect("-tr-theme-style on a box: the theme paints the surface, in the rounded shape",
           IsRed(ts, 60, 20) && !IsRed(ts, 0, 0) && gSurfaceCalls >= 2);
    Expect("...and when it declines, the background-color shows",
           [declined greenComponent] > 0.9 && [declined redComponent] < 0.1);
  }
#endif
  /* outline (libadwaita's focus ring): painted inside with a negative
     offset, no layout space, so the box keeps its frame. */
  {
    NSBitmapImageRep *o = Render(@"background-color: #00ff00; outline: 2px solid #ff0000; outline-offset: -2px");
    NSInteger midY = [o pixelsHigh] / 2;
    BOOL edge = IsRed(o, 60, 0) && IsRed(o, 0, midY) && IsRed(o, 119, midY);
    NSColor *in = [[o colorAtX: 60 y: midY] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
    Expect("outline: 2px with outline-offset: -2px paints a ring at the box's edge, inside it",
           edge && [in greenComponent] > 0.9 && [in redComponent] < 0.1);
    TRBoxView *t = [[TRBoxView alloc] initWithStyle: @"padding: 0"];
    TRBoxView *a = [TRBoxView boxWithStyle: @"width: 50px; height: 20px; outline: 2px solid red; outline-offset: -2px"];
    TRBoxView *p2 = [TRBoxView boxWithStyle: @"width: 50px; height: 20px"];
    [t addSubview: a];
    [t addSubview: p2];
    [t setFrame: NSMakeRect(0, 0, 200, 40)];
    [t layoutTrellis];
    Expect("...and takes no layout space", NSEqualSizes([a frame].size, [p2 frame].size));
    NSBitmapImageRep *rr = Render(@"background-color: #00ff00; border-radius: 12px; outline: 2px solid #ff0000; outline-offset: -2px");
    Expect("...following the border's rounded corners (a corner pixel isn't ringed; an edge's middle is)",
           !IsRed(rr, 1, 1) && IsRed(rr, 60, 0) && IsRed(rr, 0, [rr pixelsHigh] / 2));
    /* A borderless button's title too long for it: cut at its end with an
       ellipsis, starting at the leading edge (it was centred and clipped
       on both sides: "...onger place na..."). */
    {
      TRBoxView *bo = [[TRBoxView alloc] initWithStyle: @"background-color: #ffffff; padding: 0"];
      NSButton *lb = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [lb setCell: [[TRFlatButtonCell alloc] initTextCell: @""]];
      [lb setBordered: NO];
      [lb setTitle: @"A much longer place name here"];
      [bo addSubview: lb style: @"width: 90px; min-width: 0; height: 20px"];
      NSWindow *bw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 120, 20) styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [bw setReleasedWhenClosed: NO];
      [bw setContentView: bo];
      [bo setFrame: NSMakeRect(0, 0, 120, 20)];
      [bo layoutTrellis];
      [bo display];
      NSBitmapImageRep *br = [bo bitmapImageRepForCachingDisplayInRect: [bo bounds]];
      [bo cacheDisplayInRect: [bo bounds] toBitmapImageRep: br];
      NSInteger firstInk = -1, lastInk = -1;
      for (NSInteger x = 0; x < 90; x++)
        for (NSInteger y = 0; y < 20; y++)
          {
            NSColor *c = [[br colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if ([c redComponent] < 0.5) { if (firstInk < 0) firstInk = x; lastInk = x; break; }
          }
      printf("     truncated title ink from x=%ld to x=%ld (button 90 wide)\n", (long)firstInk, (long)lastInk);
      Expect("a borderless button's too-long title starts at its leading edge and ends with an ellipsis inside it",
             firstInk >= 0 && firstInk <= 4 && lastInk < 89);
      [bw close];
    }
    NSBitmapImageRep *n = Render(@"background-color: #00ff00; outline: none");
    Expect("outline: none paints nothing", !IsRed(n, 60, 0));
  }
  printf(gFail ? "BOXPAINT FAIL (%d)\n" : "BOXPAINT OK\n", gFail);
  return gFail ? 1 : 0;
}
