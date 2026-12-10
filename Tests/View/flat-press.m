/* A flat (bordered="no") button pressed, and the activating click
   (headless; cardtable under GNOME Shell):
   - pressed, its title stays drawn (dark text, not the theme's white
     selected-text colour on a light fill) and a pressed layer darkens it;
   - on GNUstep a button doesn't take the click that activates its
     window (as on Cocoa), so that click can't leave it stuck pressed;
     a panel that becomes key only when needed still lets it through.
   Prints FLATPRESS OK. */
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

@interface Owner : NSObject
@end
@implementation Owner
- (void)open:(id)sender {}
@end

/* Darkest and mean brightness over the button's frame. */
static void Measure(TRBoxView *root, NSView *v, CGFloat *darkest, CGFloat *mean)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect r = [root convertRect: [v bounds] fromView: v];
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  CGFloat lo = 1, sum = 0;
  int n = 0;
  for (CGFloat y = NSMinY(r) + 1; y < NSMaxY(r) - 1; y += 1)
    for (CGFloat x = NSMinX(r) + 1; x < NSMaxX(r) - 1; x += 1)
      {
        NSInteger py = (NSInteger)(y * k);
        if (![root isFlipped]) py = [rep pixelsHigh] - 1 - py;
        NSColor *c = [[rep colorAtX: (NSInteger)(x * k) y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        CGFloat l = 0.3 * [c redComponent] + 0.59 * [c greenComponent] + 0.11 * [c blueComponent];
        lo = MIN(lo, l);
        sum += l;
        n++;
      }
  *darkest = lo;
  *mean = n ? sum / n : 1;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<row style=\"flex-grow: 1; background-color: #ffffff; padding: 20px\">"
        @"<button id=\"b\" no-outlet=\"yes\" bordered=\"no\" action=\"open:\" style=\"color: #000000\">Hearing data pipeline</button></row>"
        name: @"f.trellis" error: &err] owner: [Owner new] options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 80) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 80)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSButton *b = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: root];
      CGFloat dark0, mean0, dark1, mean1;
      Measure(root, b, &dark0, &mean0);
      [[b cell] setHighlighted: YES];
      [b setNeedsDisplay: YES];
      Measure(root, b, &dark1, &mean1);
      [[b cell] setHighlighted: NO];
      Expect("pressed, a flat button's title stays drawn (dark text)", dark0 < 0.35 && dark1 < 0.35);
      Expect("...and a pressed layer darkens it", mean1 < mean0 - 0.03);
      printf("     darkest %.2f -> %.2f, mean %.2f -> %.2f\n", dark0, dark1, mean0, mean1);
#ifdef GNUSTEP
      Expect("on GNUstep a button doesn't take the activating click (as on Cocoa)", ![b acceptsFirstMouse: nil]);
      NSPanel *p = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, 100, 40) styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
      [p setBecomesKeyOnlyIfNeeded: YES];
      NSButton *pb = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 24)];
      [[p contentView] addSubview: pb];
      Expect("...but one in a panel that becomes key only when needed still does", [pb acceptsFirstMouse: nil]);
#endif
      [w close];
    }
  printf("%s\n", gFail ? "FLATPRESS FAIL" : "FLATPRESS OK");
  return gFail ? 1 : 0;
}
