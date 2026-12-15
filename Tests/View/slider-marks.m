/* Slider marks (headless; cardtable's History slider): <slider> is a
   TRSlider; marks are drawn on its track at their values (where the knob
   would be), in their colour, under the knob; values map along the
   track in order. Prints SLIDERMARKS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSlider.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static BOOL RedNear(NSBitmapImageRep *rep, CGFloat sx, CGFloat sy, NSView *root)
{
  for (int dx = -2; dx <= 2; dx++)
    for (int dy = -5; dy <= 5; dy++)
      {
        NSInteger x = (NSInteger)(sx + dx), y = (NSInteger)([root isFlipped] ? sy + dy : NSHeight([root bounds]) - (sy + dy));
        if (x < 0 || y < 0 || x >= [rep pixelsWide] || y >= [rep pixelsHigh]) continue;
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if ([c redComponent] > 0.8 && [c greenComponent] < 0.3 && [c blueComponent] < 0.3) return YES;
      }
  return NO;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 20px; background-color: #ffffff\"><slider id=\"t\" no-outlet=\"yes\" min=\"0\" max=\"1\" value=\"1\" style=\"width: 300px\"/></column>"
        name: @"s.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 80) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 360, 80)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRSlider *s = (TRSlider *)[TRLoader viewWithIdentifier: @"t" inView: root];
      Expect("<slider> is a TRSlider", [s isKindOfClass: [TRSlider class]]);
      NSPoint p0 = [s tr_pointForValue: 0], p5 = [s tr_pointForValue: 0.5], p1 = [s tr_pointForValue: 1];
      Expect("values map along the track, in order, inside the slider",
             p0.x < p5.x && p5.x < p1.x && p0.x >= 0 && p1.x <= NSWidth([s bounds]));
      s.marks = @[ @{@"value": @0.3, @"color": @"#ff0000", @"tip": @"Merged"} ];
      [root display];
      NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
      [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
      NSPoint m = [root convertPoint: [s tr_pointForValue: 0.3] fromView: s];
      NSPoint none = [root convertPoint: [s tr_pointForValue: 0.7] fromView: s];
      Expect("a mark is drawn on the track at its value, in its colour (and none elsewhere)",
             RedNear(rep, m.x, m.y, root) && !RedNear(rep, none.x, none.y, root));
      [w close];
    }
  printf("%s\n", gFail ? "SLIDERMARKS FAIL" : "SLIDERMARKS OK");
  return gFail ? 1 : 0;
}
