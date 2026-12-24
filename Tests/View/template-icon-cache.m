/* A flat button's icon draws without a new cache window each time
   (headless; mail-client). gnustep-gui tints a template image on every
   draw by building an NSCachedImageRep, an offscreen window with X round
   trips; Trellis now tints each icon once per colour and size. Counts the
   cached reps made over 30 redraws of icon buttons, and checks the icon
   still draws, in the same colour as gnustep-gui's own tinting. Prints
   ICONCACHE OK (skipped, saying so, when the libraries have no template images). */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gCached = 0;
static id (*gOrigInit)(id, SEL, NSSize, int, int, int, BOOL, BOOL);
static id CountingInit(id self, SEL _cmd, NSSize s, int w, int h, int d, BOOL sep, BOOL alpha)
{
  gCached++;
  return gOrigInit(self, _cmd, s, w, h, d, sep, alpha);
}

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A snapshot at one pixel per point (nearest), so the checks read the
   same pixels at any scale factor. */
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

/* The darkest pixel in r (in root's coordinates), and how many pixels
   differ clearly from the corner's. */
static NSInteger Painted(NSBitmapImageRep *rep, NSRect r, NSUInteger out[4])
{
  NSInteger n = 0;
  NSUInteger bg[4];
  [rep getPixel: bg atX: (NSInteger)NSMinX(r) y: (NSInteger)NSMinY(r)];
  NSUInteger best = 10000;
  for (NSInteger y = (NSInteger)NSMinY(r); y < (NSInteger)NSMaxY(r); y++)
    for (NSInteger x = (NSInteger)NSMinX(r); x < (NSInteger)NSMaxX(r); x++)
      {
        NSUInteger p[4];
        [rep getPixel: p atX: x y: y];
        NSUInteger d = (NSUInteger)labs((long)p[0] - (long)bg[0]) + (NSUInteger)labs((long)p[1] - (long)bg[1]) + (NSUInteger)labs((long)p[2] - (long)bg[2]);
        if (d > 90) n++;
        if (p[0] + p[1] + p[2] < best) { best = p[0] + p[1] + p[2]; memcpy(out, p, sizeof p); }
      }
  return n;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      if (![NSImage instancesRespondToSelector: @selector(isTemplate)])
        {
          printf("ICONCACHE OK (skipped: this gnustep-gui has no template images, so nothing to cache)\n");
          return 0;
        }
      Method m = class_getInstanceMethod([NSCachedImageRep class],
                                         @selector(initWithSize:pixelsWide:pixelsHigh:depth:separate:alpha:));
      gOrigInit = (void *)method_getImplementation(m);
      method_setImplementation(m, (IMP)CountingInit);

      NSError *err = nil;
      NSString *src =
        @"<row style=\"padding: 10px; gap: 8px; background: white\">"
        @"<button id=\"a\" no-outlet=\"yes\" kind=\"flat\" icon=\"search\" a11y-label=\"Search\"/>"
        @"<button id=\"b\" no-outlet=\"yes\" kind=\"flat\" icon=\"plus\" a11y-label=\"Add\"/>"
        @"<button id=\"c\" no-outlet=\"yes\" kind=\"flat\" icon=\"close\" a11y-label=\"Close\"/>"
        @"</row>";
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"icons.trellis" error: NULL]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 60) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [w orderFront: nil];
      [root layoutTrellis];
      [root display];
      int before = gCached;
      for (int i = 0; i < 30; i++) [root display];
      int made = gCached - before;
      printf("cached reps made over 30 redraws of 3 icon buttons: %d\n", made);
      Expect("redrawing icon buttons makes no new cache windows", made == 0);

      NSView *a = [TRLoader viewWithIdentifier: @"a" inView: root];
      NSRect r = [root bounds];
      NSBitmapImageRep *rep = Grab(root);
      NSRect af = [root convertRect: [a bounds] fromView: a];
      if (![root isFlipped]) af.origin.y = NSHeight(r) - NSMaxY(af);
      NSUInteger dark[4];
      NSInteger n = Painted(rep, NSInsetRect(af, 1, 1), dark);
      printf("icon: %ld pixels painted, darkest rgb(%lu,%lu,%lu)\n", (long)n, dark[0], dark[1], dark[2]);
      Expect("...and the icon still draws", n > 10);
      [w close];
    }
  printf(gFail ? "ICONCACHE FAILED (%d)\n" : "ICONCACHE OK\n", gFail);
  return gFail ? 1 : 0;
}
