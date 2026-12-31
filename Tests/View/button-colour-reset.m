/* A button whose style stops naming a colour gets its own title colour
   back: a bezel <button>, a flat one and a styled one (a fill), the
   colour removed with `color: initial` from code and by restyling. An
   attributed title the app set itself is left alone (control). Checked
   by the title's colour attribute, the flat cell's titleColor and the
   ink drawn. Prints BUTTONCOLOUR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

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
#ifdef GNUSTEP
  NSColor *r = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  /* CSS colours are sRGB; macOS's calibrated space is Generic RGB, which
     read #dd0000 back as #d20005 on trellis-conformance's 12-31 run. */
  NSColor *r = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  if (r == nil) return @"(none)";
  return [NSString stringWithFormat: @"#%02x%02x%02x", (int)lround([r redComponent] * 255),
          (int)lround([r greenComponent] * 255), (int)lround([r blueComponent] * 255)];
}
/* The control's own colour, made in the space Hex() reads, so it reads back #0000cc on both. */
static NSColor *AppBlue(void)
{
#ifdef GNUSTEP
  return [NSColor colorWithCalibratedRed: 0 green: 0 blue: 0.8 alpha: 1];
#else
  return [NSColor colorWithSRGBRed: 0 green: 0 blue: 0.8 alpha: 1];
#endif
}
static NSView *Find(NSView *v, NSString *ident)
{
  if ([[v identifier] isEqualToString: ident]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, ident); if (f) return f; }
  return nil;
}
static NSWindow *gW;
static TRBoxView *gRoot;
/* Does the button draw any clearly red pixel? */
static int RedPixels(NSView *v)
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
        if ([c redComponent] > 0.5 && [c greenComponent] < 0.25 && [c blueComponent] < 0.25) n++;
      }
  return n;
}
static NSString *TitleColour(NSButton *b)
{
  NSAttributedString *t = [b attributedTitle];
  if ([t length] == 0) return @"(empty)";
  NSColor *c = [t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
  return c ? Hex(c) : @"(none)";
}
static void Settle(void)
{
  Turn();
  [gRoot layoutTrellis];
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 6px; gap: 6px\">"
        @"<button id=\"bezel\" title=\"Bezel button\"/>"
        @"<button id=\"flat\" bordered=\"no\" title=\"Flat button\"/>"
        @"<button id=\"styled\" title=\"Styled button\" style=\"background-color: #dddddd; border-radius: 6px\"/>"
        @"<button id=\"app\" title=\"App title\"/>"
        @"</column>" name: @"btn.trellis" error: &err];
      gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (gRoot == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gW = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 320, 220) styleMask: NSWindowStyleMaskTitled
                                         backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gW contentView] bounds]];
      [[gW contentView] addSubview: gRoot];
      [gW orderFront: nil];
      Settle();
      for (NSString *ident in @[ @"bezel", @"flat", @"styled" ])
        {
          NSButton *b = (NSButton *)Find(gRoot, ident);
          if (b == nil) { Expect([[ident stringByAppendingString: @": found"] UTF8String], NO); continue; }
          NSString *own = TitleColour(b);
          int ownRed = RedPixels(b);
          [gRoot setStyleDeclarations: @"color: #dd0000" forSubview: b error: NULL];
          Settle();
          NSString *red = TitleColour(b);
          int redPx = RedPixels(b);
          [gRoot setStyleDeclarations: @"color: initial" forSubview: b error: NULL];
          Settle();
          NSString *back = TitleColour(b);
          int backPx = RedPixels(b);
          printf("     %-7s own %s (%d red px)  styled %s (%d)  initial %s (%d)  cell %s\n", [ident UTF8String],
                 [own UTF8String], ownRed, [red UTF8String], redPx, [back UTF8String], backPx,
                 [[b cell] class] == nil ? "-" : [NSStringFromClass([[b cell] class]) UTF8String]);
          Expect([[NSString stringWithFormat: @"%@: styled red draws red", ident] UTF8String],
                 [red isEqualToString: @"#dd0000"] && redPx > 10);
          Expect([[NSString stringWithFormat: @"%@: color: initial gives its own title colour back", ident] UTF8String],
                 [back isEqualToString: own] && backPx <= ownRed);
          Expect([[NSString stringWithFormat: @"%@: title kept", ident] UTF8String],
                 [[b title] hasSuffix: @"button"]);
        }
      /* Control: the app's own coloured attributed title survives restyles that name no colour. */
      NSButton *app = (NSButton *)Find(gRoot, @"app");
      [app setAttributedTitle: [[NSAttributedString alloc] initWithString: @"App title"
        attributes: @{ NSForegroundColorAttributeName: AppBlue() }]];
      [gRoot setStyleDeclarations: @"font-weight: bold" forSubview: app error: NULL];
      Settle();
      [gRoot setStyleDeclarations: @"color: initial" forSubview: app error: NULL];
      Settle();
      printf("     app     title colour after restyles %s\n", [TitleColour(app) UTF8String]);
      Expect("control: an app's own attributed title colour is left alone", [TitleColour(app) isEqualToString: @"#0000cc"]);
      printf("%s\n", gFail ? "BUTTONCOLOUR FAIL" : "BUTTONCOLOUR OK");
      return gFail ? 1 : 0;
    }
}
