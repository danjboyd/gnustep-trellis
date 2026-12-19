/* -tr-theme-style on a <label> (mail-client's bead; GNUstep): the theme
   paints the label's surface behind its text, in the shape border-radius
   gives; a theme that declines leaves the background-color; the text sits
   inside the label's padding; a label without it is drawn as before; a
   surface set later shows, and goes when it's removed.
   Prints LABELSURFACE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

#ifndef GNUSTEP
int main(void)
{
  printf("LABELSURFACE OK (GNUstep only: -tr-theme-style is a GNUstep theme hook)\n");
  return 0;
}
#else
#import <GNUstepGUI/GSTheme.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSUInteger gCalls;
@interface GSTheme (TestSurface)
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path frame:(NSRect)frame view:(NSView *)view;
@end
@implementation GSTheme (TestSurface)
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path frame:(NSRect)frame view:(NSView *)view
{
  gCalls++;
  if (![style isEqualToString: @"TestBead"]) return NO;
  [[NSColor redColor] set];
  [path fill];
  return YES;
}
@end

static NSBitmapImageRep *Grab(NSView *root)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  return rep;
}

/* The colour at a point of v (its own coordinates, from its top left). */
static NSColor *At(NSBitmapImageRep *rep, NSView *root, NSView *v, CGFloat x, CGFloat y)
{
  NSRect f = [v convertRect: [v bounds] toView: root];
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  NSInteger px = (NSInteger)((NSMinX(f) + x) * k);
  NSInteger py = (NSInteger)(([root isFlipped] ? NSMinY(f) + y : NSHeight([root bounds]) - NSMaxY(f) + y) * k);
  return [[rep colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}
static BOOL Red(NSColor *c) { return [c redComponent] > 0.9 && [c greenComponent] < 0.15 && [c blueComponent] < 0.15; }
static BOOL Green(NSColor *c) { return [c greenComponent] > 0.9 && [c redComponent] < 0.15; }
static BOOL White(NSColor *c) { return [c redComponent] > 0.95 && [c greenComponent] > 0.95 && [c blueComponent] > 0.95; }

/* The leftmost column of v holding a dark (text) pixel, or -1. */
static NSInteger FirstInk(NSBitmapImageRep *rep, NSView *root, NSView *v)
{
  NSRect b = [v bounds];
  for (NSInteger x = 0; x < (NSInteger)NSWidth(b); x++)
    for (NSInteger y = 0; y < (NSInteger)NSHeight(b); y++)
      {
        NSColor *c = At(rep, root, v, x, y);
        if ([c redComponent] < 0.4 && [c greenComponent] < 0.4 && [c blueComponent] < 0.4) return x;
      }
  return -1;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *src =
        @"<column id=\"root\" style=\"background-color: #ffffff; padding: 10px; gap: 10px; align-items: flex-start\">"
        @"  <label id=\"bead\" class=\"bead\">12</label>"
        @"  <label id=\"declined\" style=\"-tr-theme-style: Other; background-color: #00ff00; padding: 2px 8px\">3</label>"
        @"  <label id=\"plain\" style=\"background-color: #00ff00\">Plain</label>"
        @"  <label id=\"later\">Later</label>"
        @"</column>"
        @"<style>.bead { -tr-theme-style: TestBead; border-radius: 999px; padding: 2px 10px; color: #000000 }</style>";
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err]
                                         owner: nil error: &err];
      if (root == nil) { printf("FAIL load: %s\n", [[err description] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSView *bead = [TRLoader viewWithIdentifier: @"bead" inView: root];
      NSView *declined = [TRLoader viewWithIdentifier: @"declined" inView: root];
      NSView *plain = [TRLoader viewWithIdentifier: @"plain" inView: root];
      TRBoxView *later = (TRBoxView *)[TRLoader viewWithIdentifier: @"later" inView: root];

      gCalls = 0;
      NSBitmapImageRep *rep = Grab(root);
      NSRect bb = [bead bounds];
      printf("     bead %.0fx%.0f, theme calls %lu, text from x=%ld\n", NSWidth(bb), NSHeight(bb),
             (unsigned long)gCalls, (long)FirstInk(rep, root, bead));
      Expect("the theme paints a label's surface (inside its padding too)",
             gCalls >= 1 && Red(At(rep, root, bead, 3, NSHeight(bb) / 2)) && Red(At(rep, root, bead, NSWidth(bb) / 2, 1)));
      Expect("...in the border-radius shape (a corner pixel isn't painted)", White(At(rep, root, bead, 0, 0)));
      Expect("the text sits inside the padding", FirstInk(rep, root, bead) >= 9);
      Expect("a theme that declines leaves the background-color", Green(At(rep, root, declined, 2, NSHeight([declined bounds]) / 2)));
      Expect("a label without -tr-theme-style draws no background, as before", !Green(At(rep, root, plain, 2, 2)));

      [root setStyleDeclarations: @"-tr-theme-style: TestBead; padding: 1px 6px" forSubview: later];
      [root layoutTrellis];
      rep = Grab(root);
      Expect("a surface set later shows", Red(At(rep, root, later, 2, NSHeight([later bounds]) / 2)));
      [root setStyleDeclarations: @"-tr-theme-style: none" forSubview: later];
      [root layoutTrellis];
      rep = Grab(root);
      Expect("...and goes when it's set to none", !Red(At(rep, root, later, 2, NSHeight([later bounds]) / 2)));

      printf(gFail ? "LABELSURFACE FAIL\n" : "LABELSURFACE OK\n");
    }
  return gFail ? 1 : 0;
}
#endif
