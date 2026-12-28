/* A control moved between Trellis boxes with a plain -addSubview: takes
   the new box's style, not the old box's colour and font (by the layout
   the move schedules: right after -addSubview: it still has the old ones,
   printed as INFO), and `color: initial` puts the control's own colour
   back (it was kept as a value no colour parses from, so the override
   stayed). Checked by textColor, font and ink drawn on screen:
   - a label coloured inline (and bold) in box A, moved to box B: B's plain
     colour and font at once, and still after a flip;
   - moved again with -addSubview:style: : that style at once;
   - moved back and forth three times, a flip each time out of the window;
   - `color: initial; font-weight: initial` set from code puts the plain
     colour and font back; `unset` too;
   - a label that never had a style keeps its colour when moved (control).
   Prints REPARENT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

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
static NSView *Find(NSView *v, NSString *ident)
{
  if ([[v identifier] isEqualToString: ident]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, ident); if (f) return f; }
  return nil;
}
static NSWindow *gW;
static TRBoxView *gRoot;
/* The pixel in the view farthest from its corner pixel, and how many
   pixels differ clearly from the corner. */
static NSString *Ink(NSView *v, int *count)
{
  *count = 0;
  if (v == nil || [v window] != gW) return @"(off-window)";
  [gW display];
  NSRect r = [v convertRect: [v bounds] toView: gRoot];
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: r];
  [gRoot cacheDisplayInRect: r toBitmapImageRep: rep];
  NSColor *bg = [[rep colorAtX: 0 y: 0] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSColor *best = nil;
  double bd = -1;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        double d = fabs([c redComponent] - [bg redComponent]) + fabs([c greenComponent] - [bg greenComponent])
                 + fabs([c blueComponent] - [bg blueComponent]);
        if (d > 0.3) (*count)++;
        if (d > bd) { bd = d; best = c; }
      }
  return Hex(best);
}
static BOOL Near(NSString *a, NSString *b)
{
  if ([a length] != 7 || [b length] != 7) return NO;
  for (int i = 0; i < 3; i++)
    {
      unsigned x = 0, y = 0;
      [[NSScanner scannerWithString: [a substringWithRange: NSMakeRange(1 + i * 2, 2)]] scanHexInt: &x];
      [[NSScanner scannerWithString: [b substringWithRange: NSMakeRange(1 + i * 2, 2)]] scanHexInt: &y];
      if (abs((int)x - (int)y) > 16) return NO;
    }
  return YES;
}
static void Settle(void)
{
  Turn();
  [gRoot layoutTrellis];
  Turn();
}
static void Flip(void)
{
  [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
  Settle();
}
/* Colour, font and ink as expected; frame unchanged in size class (not
   zero). */
static void Shows(const char *phase, NSTextField *t, NSString *want, NSFont *font)
{
  int n = 0;
  NSString *tc = Hex([t textColor]);
  NSString *ink = Ink(t, &n);
  BOOL fontOK = font == nil || ([[[t font] fontName] isEqualToString: [font fontName]]
                                && fabs([[t font] pointSize] - [font pointSize]) < 0.01);
  printf("     %-34s want %s textColor %s ink %s (%d px) font %s %.1f frame %.0fx%.0f\n", phase, [want UTF8String],
         [tc UTF8String], [ink UTF8String], n, [[[t font] fontName] UTF8String], [[t font] pointSize],
         [t frame].size.width, [t frame].size.height);
  Expect([[NSString stringWithFormat: @"%s: colour, ink and font", phase] UTF8String],
         [tc isEqualToString: want] && (want == nil || Near(ink, want) || n == 0) && n > 5 && fontOK
         && [t frame].size.width > 0);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 6px; gap: 6px; font-size: 18px\">"
        @"<column id=\"A\"><label id=\"x\" style=\"color: #aa0000; font-weight: bold\">Moved</label>"
        @"<label id=\"y\">Never styled</label></column>"
        @"<column id=\"B\"><label id=\"p\">Plain</label></column>"
        @"</column>" name: @"rep.trellis" error: &err];
      gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (gRoot == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 360, 260) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gW contentView] bounds]];
      [[gW contentView] addSubview: gRoot];
      [gW orderFront: nil];
      Settle();
      TRBoxView *A = (TRBoxView *)Find(gRoot, @"A"), *B = (TRBoxView *)Find(gRoot, @"B");
      NSTextField *x = (NSTextField *)Find(gRoot, @"x"), *y = (NSTextField *)Find(gRoot, @"y"),
                  *p = (NSTextField *)Find(gRoot, @"p");
      NSString *plain = Hex([p textColor]);
      NSFont *plainFont = [p font];
      NSString *yColour = Hex([y textColor]);
      Expect("setup: the two boxes and three labels", A && B && x && y && p && ![plain isEqualToString: @"#aa0000"]);
      Shows("in A, inline colour", x, @"#aa0000", nil);

      /* R2: plain -addSubview: into B. */
      [x removeFromSuperview];
      [B addSubview: x];
      printf("     INFO right after addSubview:, before layout: %s; theme font-family %s\n", [Hex([x textColor]) UTF8String],
             [[TRMarkupDocument builtinCustomProperties][@"--tr-font-family"] UTF8String] ?: "(none)");
      Settle();
      Shows("moved to B by addSubview:", x, plain, plainFont);
      /* R3: a flip changes nothing. */
      Flip();
      Shows("...after a flip", x, plain, plainFont);
      /* R6: -addSubview:style: brings that style at once. */
      [x removeFromSuperview];
      [A addSubview: x style: @"color: #0000aa"];
      Settle();
      Shows("back to A with style #0000aa", x, @"#0000aa", nil);
      /* R1: back and forth, a flip while out of every window. */
      for (int i = 0; i < 3; i++)
        {
          [x removeFromSuperview];
          Flip();
          [(i % 2 ? A : B) addSubview: x];
          Settle();
          Shows([[NSString stringWithFormat: @"round %d: off-window flip, into %@", i + 1, i % 2 ? @"A" : @"B"] UTF8String],
                x, plain, plainFont);
        }
      /* R4: an override removed in place with initial, then unset. */
      TRBoxView *home = (TRBoxView *)[x superview];
      [home setStyleDeclarations: @"color: #00aa00; font-weight: bold" forSubview: x error: NULL];
      Settle();
      Shows("styled #00aa00 bold in place", x, @"#00aa00", nil);
      Expect("...and bold", ([[NSFontManager sharedFontManager] traitsOfFont: [x font]] & NSBoldFontMask) != 0);
      [home setStyleDeclarations: @"color: initial; font-weight: initial" forSubview: x error: NULL];
      Settle();
      Shows("...color and font-weight: initial", x, plain, plainFont);
      [home setStyleDeclarations: @"color: #00aa00" forSubview: x error: NULL];
      Settle();
      [home setStyleDeclarations: @"color: unset" forSubview: x error: NULL];
      Settle();
      Shows("...color: unset", x, plain, plainFont);
      /* Control: never styled, moved: keeps its colour. */
      [y removeFromSuperview];
      [B addSubview: y];
      Settle();
      Shows("never-styled label moved", y, yColour, plainFont);

      printf("%s\n", gFail ? "REPARENT FAIL" : "REPARENT OK");
      return gFail ? 1 : 0;
    }
}
