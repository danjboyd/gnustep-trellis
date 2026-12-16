/* A faded box added to a canvas after loading (headless; GNUstep;
   cardtable): opacity fades it toward the canvas's colour, not the
   window's (a light canvas in a dark window faded to dark grey), and
   follows the canvas when its colour changes. Prints CANVASVEIL OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
static NSColor *Centre(NSView *root, NSView *v)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect f = TestRectIn(root, v);
  NSInteger x = (NSInteger)NSMidX(f), y = (NSInteger)([root isFlipped] ? NSMidY(f) : NSHeight([root bounds]) - NSMidY(f));
  return [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setBackgroundColor: [NSColor colorWithCalibratedWhite: 0.1 alpha: 1]];   /* dark */
      TRCanvasView *cv = [[TRCanvasView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
      cv.backgroundColor = [NSColor colorWithCalibratedRed: 0xf6/255.0 green: 0xf5/255.0 blue: 0xf4/255.0 alpha: 1];
      [w setContentView: cv];
      NSError *err = nil;
      TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column class=\"b\" style=\"width: 80px; height: 80px; background-color: #1c71d8; opacity: 0.45\"/>" name: @"b" error: &err]
                                      owner: nil options: nil error: &err];
      [b setFrameSize: NSMakeSize(80, 80)];
      [b layoutTrellis];
      [cv addChildView: b forKey: @"b" position: NSMakePoint(40, 40)];
      [w orderFront: nil];
      NSColor *c = Centre(cv, b);
      /* 0.45 x #1c71d8 + 0.55 x #f6f5f4 = about (0.59, 0.67, 0.87). */
      printf("     centre %.2f %.2f %.2f\n", [c redComponent], [c greenComponent], [c blueComponent]);
      Expect("faded toward the canvas's light colour, not the dark window's", [c redComponent] > 0.5 && [c greenComponent] > 0.55);
      cv.backgroundColor = [NSColor blackColor];
      c = Centre(cv, b);
      Expect("...and toward the new colour when the canvas's changes", [c redComponent] < 0.15 && [c blueComponent] < 0.45);
      [w close];
#else
      printf("     (Cocoa: opacity is the view's alpha)\n");
#endif
    }
  printf("%s\n", gFail ? "CANVASVEIL FAIL" : "CANVASVEIL OK");
  return gFail ? 1 : 0;
}
