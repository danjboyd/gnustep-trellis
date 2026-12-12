/* Paint effects on boxes (headless; Card Table's item 6, HTML gap G1):
   - opacity: 0.3 on a black box over white reads about #b3b3b3;
   - -tr-hatch draws stripes over part of the box;
   - -tr-tint lays a colour over the background;
   - -tr-pulse brightens and fades over its period, and doesn't run under
     reduced motion.
   Prints PAINTEFFECTS OK. */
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

@interface TRBoxView (PulseTesting)
- (BOOL)tr_isPulsing;
@end

static NSBitmapImageRep *Grab(TRBoxView *root)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  return rep;
}

/* The colour at the centre of a subview. */
static NSColor *At(NSBitmapImageRep *rep, TRBoxView *root, NSView *v, CGFloat dx)
{
  NSRect r = [root convertRect: [v bounds] fromView: v];
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  NSInteger x = (NSInteger)((NSMidX(r) + dx) * k), y = (NSInteger)(NSMidY(r) * k);
  if (![root isFlipped]) y = [rep pixelsHigh] - 1 - y;
  return [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      NSString *src =
        @"<row style=\"flex-grow: 1; background-color: #ffffff; padding: 10px; gap: 10px; align-items: flex-start\">"
        @"<box id=\"ghost\" no-outlet=\"yes\" style=\"width: 60px; height: 60px; background-color: #000000; opacity: 0.3\"/>"
        @"<box id=\"hatch\" no-outlet=\"yes\" style=\"width: 60px; height: 60px; background-color: #ffffff; -tr-hatch: #ff0000 8px 2px\"/>"
        @"<box id=\"tint\" no-outlet=\"yes\" style=\"width: 60px; height: 60px; background-color: #ffffff; -tr-tint: rgba(0, 0, 0, 0.5)\"/>"
        @"<box id=\"pulse\" no-outlet=\"yes\" style=\"width: 60px; height: 60px; background-color: #000000; -tr-pulse: 0.6s #ffffff\"/>"
        @"</row>";
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"paint.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 80) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 320, 80)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSView *ghost = [TRLoader viewWithIdentifier: @"ghost" inView: root];
      NSView *hatch = [TRLoader viewWithIdentifier: @"hatch" inView: root];
      NSView *tint = [TRLoader viewWithIdentifier: @"tint" inView: root];
      TRBoxView *pulse = (TRBoxView *)[TRLoader viewWithIdentifier: @"pulse" inView: root];

      NSBitmapImageRep *rep = Grab(root);
      NSColor *g = At(rep, root, ghost, 0);
      Expect("opacity: 0.3 on a black box over white reads about #b3b3b3",
             fabs([g redComponent] - 0.70) < 0.04 && fabs([g greenComponent] - 0.70) < 0.04);
      printf("     ghost %.3f %.3f %.3f\n", [g redComponent], [g greenComponent], [g blueComponent]);

      /* Hatch: count red-ish pixels across the box's middle row. */
      NSRect hr = [root convertRect: [hatch bounds] fromView: hatch];
      CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
      NSInteger red = 0, total = 0;
      for (CGFloat x = NSMinX(hr) + 2; x < NSMaxX(hr) - 2; x += 0.5)
        {
          NSInteger px = (NSInteger)(x * k), py = (NSInteger)(NSMidY(hr) * k);
          if (![root isFlipped]) py = [rep pixelsHigh] - 1 - py;
          NSColor *c = [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          total++;
          if ([c redComponent] > 0.8 && [c greenComponent] < 0.6) red++;
        }
      Expect("-tr-hatch draws stripes over part of the box (10-60% of a row)", red > total / 10 && red < total * 6 / 10);

      NSColor *t = At(rep, root, tint, 0);
      Expect("-tr-tint rgba(0,0,0,0.5) over white reads about #808080", fabs([t redComponent] - 0.5) < 0.05);

      /* Pulse: brightness over one period. */
      CGFloat lo = 1, hi = 0;
      for (int i = 0; i < 12; i++)
        {
          Turn(0.05);
          NSColor *pc = At(Grab(root), root, pulse, 0);
          lo = MIN(lo, [pc redComponent]);
          hi = MAX(hi, [pc redComponent]);
        }
      Expect("-tr-pulse brightens and fades over its period", hi - lo > 0.15 && [pulse tr_isPulsing]);
      printf("     pulse brightness %.2f..%.2f\n", lo, hi);
      [TRBoxView setReducesMotionOverride: @YES];
      Turn(0.1);
      [pulse display];
      Turn(0.1);
      Expect("...and stops under reduced motion", ![pulse tr_isPulsing]);
      [TRBoxView setReducesMotionOverride: nil];
      [w close];
    }
  printf("%s\n", gFail ? "PAINTEFFECTS FAIL" : "PAINTEFFECTS OK");
  return gFail ? 1 : 0;
}
