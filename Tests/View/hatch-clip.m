/* -tr-hatch stays inside the box's round corners also when only a small part
   of it is drawn again: each part, drawn by itself, is as in the whole. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRMarkup.h"
static NSBitmapImageRep *Look(NSView *v) { [v lockFocus]; NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [v bounds]]; [v unlockFocus]; return r; }
int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 160, 88) styleMask: NSBorderlessWindowMask backing: NSBackingStoreBuffered defer: NO];
      NSError *e = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: @"<style>.out { padding: 11px 13px; background-color: #ffffff; } .in { flex: 1; background-color: #5e5c64; border-radius: 10px; -tr-hatch: rgba(0, 0, 0, 0.5) 8px 3px; }</style><column class=\"out\"><box id=\"in\" class=\"in\"/></column>" name: @"hatch.trellis" error: &e];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: [TRLoadOptions new] error: &e] : nil;
      if (root == nil) { printf("FAIL it loads: %s\n", [[e description] UTF8String]); return 1; }
      [w setContentView: root]; [root setFrameSize: NSMakeSize(160, 88)]; [root layoutTrellisIfNeeded]; [w orderFront: nil]; [root display];
      NSBitmapImageRep *all = Look(root); double k = [w userSpaceScaleFactor]; NSInteger W = [all pixelsWide], H = [all pixelsHigh];
      int bad = 0, n = 0; NSMutableString *at = [NSMutableString string];
      for (int size = 2; size <= 6; size++) for (int cy = 8; cy < 26; cy++) for (int cx = (int)(W - 26 * k); cx < W - 12; cx++)
        {
          [root displayRect: NSMakeRect(cx / k, cy / k, size / k, size / k)];
          NSBitmapImageRep *now = Look(root); int off = 0;
          for (NSInteger y = 0; y < H; y++) for (NSInteger x = 0; x < W; x++)
            {
              unsigned char *p = [all bitmapData] + y * [all bytesPerRow] + x * [all samplesPerPixel], *q = [now bitmapData] + y * [now bytesPerRow] + x * [now samplesPerPixel];
              if (abs(p[0] - q[0]) + abs(p[1] - q[1]) + abs(p[2] - q[2]) > 12) off++;
            }
          n++;
          if (off) { if (bad++ < 4) [at appendFormat: @" part %d,%d %dx%d: %d px;", cx, cy, size, size, off]; [root display]; }
        }
      printf("%s a part drawn again is as in the whole (%d of %d aren't:%s)\n", bad ? "FAIL" : "ok  ", bad, n, [at UTF8String]);
      printf(bad ? "HATCHCLIP FAIL\n" : "HATCHCLIP OK\n");
      return bad != 0;
    }
}
