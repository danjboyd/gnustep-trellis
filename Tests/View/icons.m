/* Icons (icon=, TRIcon.h, headless):
   - every icon draws ink, and no two icons draw the same;
   - directional icons mirror (back mirrored = back flipped), others don't;
   - the theme's symbolic image wins when there is one ("-rtl" first
     when mirrored);
   - <button icon> gets the image (image only without a title, image
     left with one) and keeps its a11y-label; <label icon> is an image
     view; dir="rtl" on an ancestor mirrors;
   - a name neither Trellis nor the theme has loads, title only; text in
     an icon label and icon on a check box are errors;
   - the view layer's names match the engine's list (lint uses that).
   Prints ICONS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRIcon.h"
#import "TRElementSchema.h"

#ifdef GNUSTEP
#define TRSourceOver NSCompositeSourceOver
#define TRCopy NSCompositeCopy
#else
#define TRSourceOver NSCompositingOperationSourceOver
#define TRCopy NSCompositingOperationCopy
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A snapshot at one pixel per point (nearest), so the checks read the
   same pixels at any scale factor (a 1pt ring is 2 pixels at 2x). */
static NSBitmapImageRep *Grab(NSView *v)
{
  NSRect b = [v bounds];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
  [v cacheDisplayInRect: b toBitmapImageRep: rep];
  NSInteger w = (NSInteger)ceil(NSWidth(b)), h = (NSInteger)ceil(NSHeight(b));
  if ([rep pixelsWide] <= w || w <= 0 || h <= 0) return rep;
  CGFloat sx = (CGFloat)[rep pixelsWide] / w, sy = (CGFloat)[rep pixelsHigh] / h;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
                                                               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                              colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
  NSUInteger px[5];
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      {
        px[0] = px[1] = px[2] = 0; px[3] = 255;
        [rep getPixel: px atX: (NSInteger)((x + 0.5) * sx) y: (NSInteger)((y + 0.5) * sy)];
        if ([rep samplesPerPixel] < 4) px[3] = 255;
        [out setPixel: px atX: x y: y];
      }
  return out;
}

/* The image drawn into a 32 x 32 canvas: alpha per pixel (0-255). */
static NSData *Pixels(NSImage *img)
{
  NSImage *canvas = [[NSImage alloc] initWithSize: NSMakeSize(32, 32)];
  [canvas lockFocus];
  [img drawInRect: NSMakeRect(0, 0, 32, 32) fromRect: NSZeroRect operation: TRSourceOver fraction: 1];
  NSBitmapImageRep *b = [[NSBitmapImageRep alloc] initWithFocusedViewRect: NSMakeRect(0, 0, 32, 32)];
  [canvas unlockFocus];
  NSMutableData *alpha = [NSMutableData dataWithLength: 32 * 32];
  unsigned char *a = [alpha mutableBytes];
  for (int y = 0; y < 32; y++)
    for (int x = 0; x < 32; x++)
      {
        NSColor *c = [b colorAtX: x y: y];
        a[y * 32 + x] = c ? (unsigned char)lround([c alphaComponent] * 255) : 0;
      }
  return alpha;
}

static int Ink(NSData *alpha)
{
  int n = 0;
  const unsigned char *a = [alpha bytes];
  for (NSUInteger i = 0; i < [alpha length]; i++) if (a[i] > 64) n++;
  return n;
}

static NSData *FlipX(NSData *alpha)
{
  NSMutableData *o = [NSMutableData dataWithLength: [alpha length]];
  const unsigned char *a = [alpha bytes];
  unsigned char *b = [o mutableBytes];
  for (int y = 0; y < 32; y++) for (int x = 0; x < 32; x++) b[y * 32 + x] = a[y * 32 + (31 - x)];
  return o;
}

/* Pixels that differ by more than a little (antialiasing at a flipped
   edge can round differently). */
static int Diff(NSData *x, NSData *y)
{
  int n = 0;
  const unsigned char *a = [x bytes], *b = [y bytes];
  for (NSUInteger i = 0; i < [x length]; i++) if (abs((int)a[i] - (int)b[i]) > 96) n++;
  return n;
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

static TRBoxView *Load(NSString *src, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"i.trellis" error: err];
  return d ? [TRLoader loadDocument: d owner: nil error: err] : nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSArray *names = TRIconNames();
      Expect("the view layer's names match the engine's list", [names isEqual: TRIconNameList()] && [names count] == 30);

      /* 1. Vector icons. */
      NSMutableArray *drawn = [NSMutableArray array];
      BOOL allInk = YES;
      for (NSString *n in names)
        {
          NSData *px = Pixels(TRIconVectorImage(n, 16, NO));
          if (Ink(px) < 8) { allInk = NO; printf("     no ink: %s\n", [n UTF8String]); }
          [drawn addObject: px];
        }
      Expect("every icon draws ink", allInk);
      BOOL distinct = YES;
      for (NSUInteger i = 0; i < [drawn count]; i++)
        for (NSUInteger j = i + 1; j < [drawn count]; j++)
          if (Diff(drawn[i], drawn[j]) < 8) { distinct = NO; printf("     same: %s %s\n", [names[i] UTF8String], [names[j] UTF8String]); }
      Expect("no two icons draw the same", distinct);
      NSData *back = Pixels(TRIconVectorImage(@"back", 16, NO));
      NSData *backM = Pixels(TRIconVectorImage(@"back", 16, YES));
      Expect("back mirrored is back flipped", Diff(backM, FlipX(back)) <= 4 && Diff(backM, back) > 8);
      Expect("close doesn't mirror", Diff(Pixels(TRIconVectorImage(@"close", 16, YES)), Pixels(TRIconVectorImage(@"close", 16, NO))) == 0);
      Expect("an unknown name gives nil", TRIconImage(@"kitten", 16, NO) == nil && TRIconSymbolicName(@"kitten") == nil);
      Expect("symbolic names follow freedesktop", [TRIconSymbolicName(@"close") isEqual: @"window-close-symbolic"]
             && [TRIconSymbolicName(@"more") isEqual: @"view-more-symbolic"]);

      /* 2. The theme's image first. A stand-in theme image: a solid square. */
      /* A bitmap rep, as a theme's file-loaded image has (an image drawn
         with lockFocus holds a window cache that doesn't travel). */
      NSBitmapImageRep *opaque = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 16 pixelsHigh: 16
                                                                    bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                                   colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 64 bitsPerPixel: 32];
      unsigned char *px = [opaque bitmapData];
      for (int i = 0; i < 16 * 16; i++) { px[4 * i] = px[4 * i + 1] = px[4 * i + 2] = 0; px[4 * i + 3] = 255; }
      NSImage *solid = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
      [solid addRepresentation: opaque];
      [solid setName: @"window-close-symbolic"];
      Expect("a theme image named window-close-symbolic is used for close", Ink(Pixels(TRIconImage(@"close", 16, NO))) > 900);
      {
        /* A symbolic icon's tinted mask is made once, not on every draw
           (each one is a new X window on GNUstep; mail-client). */
        extern NSUInteger TRIconMaskBuildCount(void);
        TRIconImageView *iv = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, 16, 16)];
        NSUInteger n0 = TRIconMaskBuildCount();
        iv.iconName = @"close";
        [iv setImage: TRIconImage(@"close", 16, NO)];
        NSWindow *iw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 64, 64) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [iw setReleasedWhenClosed: NO];
        [[iw contentView] addSubview: iv];
        [iw orderFront: nil];
        /* -drawRect: itself, into an image: the same on both kits
           (Cocoa's -display of a layer-backed image view may draw at the
           next commit; GNUstep's -cacheDisplayInRect: reads the window). */
        void (^draw)(NSView *) = ^(NSView *v) {
          NSImage *im = [[NSImage alloc] initWithSize: [v bounds].size];
          [im lockFocus];
          [v drawRect: [v bounds]];
          [im unlockFocus];
        };
        for (int i = 0; i < 5; i++) draw(iv);
        Expect("a symbolic icon shown and drawn five more times builds its tinted mask once",
               TRIconImageIsSymbolic([iv image]) && TRIconMaskBuildCount() - n0 == 1);
        if (!(TRIconImageIsSymbolic([iv image]) && TRIconMaskBuildCount() - n0 == 1))
          printf("     symbolic %d, masks built %lu, in a window %d, window visible %d\n", TRIconImageIsSymbolic([iv image]),
                 (unsigned long)(TRIconMaskBuildCount() - n0), [iv window] != nil, [[iv window] isVisible]);
        /* The same constructor both times: Cocoa's redColor is sRGB and
           a calibrated red generic RGB, two colours (mac-02). */
        iv.iconColor = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
        draw(iv);
        draw(iv);
        Expect("...a new colour builds it once more", TRIconMaskBuildCount() - n0 == 2);
        iv.iconColor = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
        draw(iv);
        Expect("...the same colour made anew doesn't", TRIconMaskBuildCount() - n0 == 2);
        /* The same symbolic image drawn larger (no icon name: not redrawn for the size). */
        NSImage *sym = [iv image];
        iv.iconName = nil;
        [iv setFrame: NSMakeRect(0, 0, 32, 32)];
        [iv setImage: sym];
        draw(iv);
        Expect("...nor does a new size skip it", TRIconMaskBuildCount() - n0 == 3);
        /* Rows: a second view of the same icon, tint and size shares the
           first's mask (each TRIconImage() is a new image over the
           theme's representations). */
        {
          TRIconImageView *r1 = [[TRIconImageView alloc] initWithFrame: NSMakeRect(40, 0, 16, 16)];
          TRIconImageView *r2 = [[TRIconImageView alloc] initWithFrame: NSMakeRect(40, 20, 16, 16)];
          r1.iconName = @"close";
          r2.iconName = @"close";
          [r1 setImage: TRIconImage(@"close", 16, NO)];
          [r2 setImage: TRIconImage(@"close", 16, NO)];
          r1.iconColor = [NSColor blueColor];
          r2.iconColor = [NSColor blueColor];
          [[iw contentView] addSubview: r1];
          [[iw contentView] addSubview: r2];
          NSUInteger before = TRIconMaskBuildCount();
          draw(r1);
          draw(r2);
          Expect("two rows' views of one icon, tint and size build one mask between them",
                 [r1 image] != [r2 image] && TRIconMaskBuildCount() - before == 1);
        }
        {
          /* Not asserted: whether an on-screen -display reached -drawRect:
             (a new tint would build a mask). */
          NSUInteger before = TRIconMaskBuildCount();
          iv.iconColor = [NSColor greenColor];
          [iv display];
          NSUInteger now = TRIconMaskBuildCount() - before;
          [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
          printf("     on-screen -display drew at once: %s; after a run-loop turn: %s\n", now ? "yes" : "no",
                 TRIconMaskBuildCount() - before ? "yes" : "no");
        }
        [iw close];
      }
      Expect("an icon the theme lacks falls back to the vector one",
             Diff(Pixels(TRIconImage(@"plus", 16, NO)), Pixels(TRIconVectorImage(@"plus", 16, NO))) == 0);
      NSImage *rtl = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
      [rtl addRepresentation: opaque];
      [rtl setName: @"go-previous-symbolic-rtl"];
      Expect("mirrored: the theme's -rtl image first", Ink(Pixels(TRIconImage(@"back", 16, YES))) > 900
             && Diff(Pixels(TRIconImage(@"back", 16, NO)), back) == 0);

      /* 3. Markup. */
      NSError *err = nil;
      TRBoxView *box = Load(
        @"<column>\n"
        @"  <button id=\"x\" no-outlet=\"yes\" icon=\"plus\" a11y-label=\"Add\"/>\n"
        @"  <button id=\"po\" no-outlet=\"yes\" icon=\"pop-out\">Pop out</button>\n"
        @"  <label id=\"deco\" no-outlet=\"yes\" icon=\"search\" role=\"none\"/>\n"
        @"  <row dir=\"rtl\"><button id=\"bk\" no-outlet=\"yes\" icon=\"back\" a11y-label=\"Back\"/></row>\n"
        @"</column>", &err);
      if (!box) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSButton *x = (NSButton *)Find(box, @"x"), *po = (NSButton *)Find(box, @"po"), *bk = (NSButton *)Find(box, @"bk");
      Expect("<button icon> without a title: image only, a11y-label kept",
             [x image] != nil && [x imagePosition] == NSImageOnly && [[x tr_accessibilityLabel] isEqual: @"Add"]);
      Expect("<button icon> with a title: image left", [po image] != nil && [po imagePosition] == NSImageLeft
             && [[po title] isEqual: @"Pop out"]);
      NSView *deco = Find(box, @"deco");
      Expect("<label icon> is an image view with the icon", [deco isKindOfClass: [NSImageView class]] && [(NSImageView *)deco image] != nil);
      Expect("dir=\"rtl\" on an ancestor mirrors back (theme -rtl image here)", Ink(Pixels([bk image])) > 900);

      /* 4. A name that's neither Trellis's nor the theme's: the title only. */
      {
        NSError *e = nil;
        TRBoxView *b = Load(@"<row><button id=\"k\" no-outlet=\"yes\" icon=\"kitten\">Pet</button></row>", &e);
        NSButton *k = (NSButton *)Find(b, @"k");
        Expect("an icon neither Trellis nor the theme has: it loads, title only", b != nil && [k image] == nil
               && [[k title] isEqual: @"Pet"]);
        {
          BOOL allFormat = YES;
          for (NSString *f in @[ @"bold", @"italic", @"underline", @"list-bullet", @"list-numbered", @"link", @"quote" ])
            allFormat = allFormat && TRIconVectorImage(f, 16, NO) != nil && [TRIconNames() containsObject: f] && TRIconSymbolicName(f) != nil;
          Expect("the formatting icons (bold ... quote) have vector drawings and symbolic names", allFormat);
        }
        Expect("sidebar-show is a Trellis icon", TRIconVectorImage(@"sidebar-show", 16, NO) != nil
               && [TRIconNames() containsObject: @"sidebar-show"]);
        /* pencil (edit; aimanager-next: Card Table's Draw used U+270E, which
           Windows' UI font lacks). */
        {
          NSError *pe = nil;
          TRBoxView *pb = Load(@"<row><button id=\"d\" no-outlet=\"yes\" icon=\"pencil\">Draw</button></row>", &pe);
          NSButton *d = (NSButton *)Find(pb, @"d");
          Expect("pencil is a Trellis icon (vector, document-edit-symbolic), and <button icon=\"pencil\"> shows it",
                 TRIconVectorImage(@"pencil", 16, NO) != nil && [TRIconNames() containsObject: @"pencil"]
                 && [TRIconSymbolicName(@"pencil") isEqual: @"document-edit-symbolic"] && [d image] != nil);
        }
      }

      /* 5. Errors. */
      struct { const char *src, *want; } bad[] = {
        { "<row><label icon=\"close\">Close</label></row>", "must be empty" },
        { "<row><checkbox icon=\"check\" title=\"Done\"/></row>", "is for <button> and <label>" },
      };
      for (int i = 0; i < 2; i++)
        {
          NSError *e = nil;
          TRBoxView *b = Load([NSString stringWithUTF8String: bad[i].src], &e);
          NSString *msg = [NSString stringWithFormat: @"error: %s", bad[i].want];
          Expect([msg UTF8String], b == nil && [[e localizedDescription] rangeOfString: [NSString stringWithUTF8String: bad[i].want]].location != NSNotFound);
        }
    }
  {
    /* A theme's 16px raster for a large icon: our vector instead (crisp);
       at its own size the theme's raster stays. */
    NSBitmapImageRep *br = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 16 pixelsHigh: 16
                                                              bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                             colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
    NSImage *small = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
    [small addRepresentation: br];
    NSImage *prev = [NSImage imageNamed: @"edit-find-symbolic"];
    [prev setName: nil];
    [small setName: @"edit-find-symbolic"];
    NSImage *big = TRIconImage(@"search", 64, NO);
    NSImage *at16 = TRIconImage(@"search", 16, NO);
    BOOL bigVector = [[big representations] count] > 0 && ![[[big representations] firstObject] isKindOfClass: [NSBitmapImageRep class]];
    BOOL smallTheme = [[at16 representations] containsObject: br];
    Expect("a theme's 16px raster isn't scaled up to 64: the vector icon is used", bigVector && NSEqualSizes([big size], NSMakeSize(64, 64)));
    Expect("...and at 16 the theme's own raster stays", smallTheme);
    [small setName: nil];
    if (prev) [prev setName: @"edit-find-symbolic"];
  }
  {
    /* Icons take their colour (Adwaita dark: the empty state's 64pt icon
       and a disclosure's chevron drew black on the dark window). An icon
       label large enough for our vector icon follows its CSS colour, and
       a flat button's icon its title's, whatever colour was current
       before it drew. */
    NSError *ce = nil;
    TRMarkupDocument *cd = [TRMarkupDocument documentWithString:
      @"<column style=\"padding: 8px; gap: 8px; align-items: start; background-color: #ffffff\">"
      @"<label id=\"big\" no-outlet=\"yes\" icon=\"search\" style=\"width: 64px; height: 64px; color: #ff0000\"/>"
      @"<button id=\"fb\" no-outlet=\"yes\" bordered=\"no\" icon=\"chevron-right\" style=\"color: #ff0000\">Go on</button>"
      @"</column>" name: @"c.trellis" error: &ce];
    TRBoxView *cr = [TRLoader loadDocument: cd owner: nil options: nil error: &ce];
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 140) styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setContentView: cr];
    [cr setFrame: NSMakeRect(0, 0, 200, 140)];
    [cr layoutTrellis];
    [cr display];
    NSBitmapImageRep *rep = Grab(cr);
    /* Red and dark pixels in a rect of root's (bitmap rows run top down). */
    void (^count)(NSRect, int *, int *) = ^(NSRect r, int *red, int *dark) {
      *red = 0; *dark = 0;
      for (int y = (int)NSMinY(r); y < (int)NSMaxY(r); y++)
        for (int x = (int)NSMinX(r); x < (int)NSMaxX(r); x++)
          {
            int row = [cr isFlipped] ? y : (int)NSHeight([cr bounds]) - 1 - y;
            NSColor *c = [[rep colorAtX: x y: row] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (c == nil) continue;
            if ([c redComponent] > 0.6 && [c greenComponent] < 0.45 && [c blueComponent] < 0.45) (*red)++;
            else if ([c redComponent] < 0.35 && [c greenComponent] < 0.35 && [c blueComponent] < 0.35) (*dark)++;
          }
    };
    NSView *big = [TRLoader viewWithIdentifier: @"big" inView: cr];
    NSView *fb = [TRLoader viewWithIdentifier: @"fb" inView: cr];
    NSRect bf = big ? [cr convertRect: [big bounds] fromView: big] : NSZeroRect;
    NSRect ff = fb ? [cr convertRect: [fb bounds] fromView: fb] : NSZeroRect;
    /* The button's icon is its leading part, before the title. */
    NSRect fi = NSMakeRect(NSMinX(ff), NSMinY(ff), MIN(NSHeight(ff), NSWidth(ff)) * 0.8, NSHeight(ff));
    int red = 0, dark = 0, fred = 0, fdark = 0;
    count(bf, &red, &dark);
    count(fi, &fred, &fdark);
    printf("     64pt icon: %d red, %d dark; button icon: %d red, %d dark\n", red, dark, fred, fdark);
    Expect("a 64pt icon label (our vector icon) takes its CSS colour", big && red > 40 && dark < red / 4);
    Expect("a flat button's icon takes its title's colour, not the colour left current", fb && fred > 6 && fdark < fred / 4);
    [w close];
  }
  {
    /* Only a template takes the title's colour: a full-colour image on a
       flat button keeps its own (green here, the title red), and a
       disabled button's template icon is dimmed once (red at half on
       white: pink, not full red, not paler than half). */
    NSError *ce = nil;
    TRMarkupDocument *cd = [TRMarkupDocument documentWithString:
      @"<column style=\"padding: 8px; gap: 8px; align-items: start; background-color: #ffffff\">"
      @"<button id=\"fc\" no-outlet=\"yes\" bordered=\"no\" icon=\"chevron-right\" style=\"color: #ff0000\">Go on</button>"
      @"<button id=\"fd\" no-outlet=\"yes\" bordered=\"no\" icon=\"chevron-right\" style=\"color: #ff0000\">Go on</button>"
      @"</column>" name: @"f.trellis" error: &ce];
    TRBoxView *cr = [TRLoader loadDocument: cd owner: nil options: nil error: &ce];
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 140) styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setContentView: cr];
    [cr setFrame: NSMakeRect(0, 0, 200, 140)];
    NSButton *fc = (NSButton *)[TRLoader viewWithIdentifier: @"fc" inView: cr];
    NSButton *fd = (NSButton *)[TRLoader viewWithIdentifier: @"fd" inView: cr];
    NSSize gs = fc ? [[fc image] size] : NSMakeSize(16, 16);
    if (gs.width < 1 || gs.height < 1) gs = NSMakeSize(16, 16);
    NSBitmapImageRep *gr = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: (NSInteger)gs.width pixelsHigh: (NSInteger)gs.height
                                                              bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                             colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
    for (NSInteger y = 0; y < [gr pixelsHigh]; y++)
      for (NSInteger x = 0; x < [gr pixelsWide]; x++)
        [gr setColor: [NSColor colorWithCalibratedRed: 0 green: 0.8 blue: 0 alpha: 1] atX: x y: y];
    NSImage *green = [[NSImage alloc] initWithSize: gs];
    [green addRepresentation: gr];
    [fc setImage: green];
    [fd setEnabled: NO];
    [cr layoutTrellis];
    [cr display];
    NSBitmapImageRep *rep = Grab(cr);
    /* Green, red, pink and dark pixels in the leading (icon) part of a button. */
    void (^count)(NSView *, int *, int *, int *, int *) = ^(NSView *b, int *gn, int *rd, int *pk, int *dk) {
      *gn = *rd = *pk = *dk = 0;
      if (b == nil) return;
      NSRect f = [cr convertRect: [b bounds] fromView: b];
      NSRect r = NSMakeRect(NSMinX(f), NSMinY(f), MIN(NSHeight(f), NSWidth(f)) * 0.8, NSHeight(f));
      for (int y = (int)NSMinY(r); y < (int)NSMaxY(r); y++)
        for (int x = (int)NSMinX(r); x < (int)NSMaxX(r); x++)
          {
            int row = [cr isFlipped] ? y : (int)NSHeight([cr bounds]) - 1 - y;
            NSColor *c = [[rep colorAtX: x y: row] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (c == nil) continue;
            CGFloat R = [c redComponent], G = [c greenComponent], B = [c blueComponent];
            if (G > 0.6 && R < 0.3 && B < 0.3) (*gn)++;
            else if (R > 0.6 && G < 0.3 && B < 0.3) (*rd)++;
            else if (R > 0.85 && G > 0.35 && G < 0.7 && B > 0.35 && B < 0.7) (*pk)++;
            else if (R < 0.35 && G < 0.35 && B < 0.35) (*dk)++;
          }
    };
    int cg, crd, cpk, cdk, dg, drd, dpk, ddk;
    count(fc, &cg, &crd, &cpk, &cdk);
    count(fd, &dg, &drd, &dpk, &ddk);
    printf("     full-colour icon: %d green, %d red; disabled template: %d pink, %d red, %d dark\n", cg, crd, dpk, drd, ddk);
    Expect("a flat button's full-colour (non-template) icon keeps its own colour", fc && cg > 20 && crd < cg / 4);
    Expect("a disabled flat button's template icon is its title's colour at half, once", fd && dpk > 6 && drd < dpk / 4 && ddk < dpk / 4);
    [w close];
  }
  printf("%s\n", gFail ? "ICONS FAIL" : "ICONS OK");
  return gFail ? 1 : 0;
}
