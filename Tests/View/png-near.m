/* png-near A.png B.png: for render-tiles.sh. Exit 0 when the two PNGs
   are the same pixels; at a fractional GSScaleFactor (1.5x) also when a
   few pixels differ a little. There gnustep-gui's anti-aliased drawing of
   a tile isn't quite the drawing of the same area in the whole window:
   at 1.5x, 18 of 921,600 pixels differ, most by 1 level in 255 and none
   by more than 16 (sidebar-list-detail, 2026-12-27). Whole scales stay
   exact. Prints what it found. */
#import <AppKit/AppKit.h>

static NSBitmapImageRep *Load(const char *path)
{
  NSData *d = [NSData dataWithContentsOfFile: [NSString stringWithUTF8String: path]];
  return d ? [NSBitmapImageRep imageRepWithData: d] : nil;
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      if (argc != 3) { fprintf(stderr, "usage: png-near A.png B.png\n"); return 2; }
      NSBitmapImageRep *a = Load(argv[1]), *b = Load(argv[2]);
      if (a == nil || b == nil) { printf("png-near: can't read the PNGs\n"); return 1; }
      if ([a pixelsWide] != [b pixelsWide] || [a pixelsHigh] != [b pixelsHigh])
        { printf("png-near: sizes differ\n"); return 1; }
      NSInteger w = [a pixelsWide], h = [a pixelsHigh], n = 0, worst = 0;
      NSUInteger pa[5], pb[5];
      for (NSInteger y = 0; y < h; y++)
        for (NSInteger x = 0; x < w; x++)
          {
            [a getPixel: pa atX: x y: y];
            [b getPixel: pb atX: x y: y];
            NSInteger d = 0;
            for (NSInteger c = 0; c < MIN(4, [a samplesPerPixel]); c++)
              d = MAX(d, labs((long)pa[c] - (long)pb[c]));
            if (d > 0) { n++; worst = MAX(worst, d); }
          }
      double scale = [[NSUserDefaults standardUserDefaults] doubleForKey: @"GSScaleFactor"];
      BOOL fractional = scale > 0 && fabs(scale - round(scale)) > 0.001;
      printf("png-near: %ld of %ld pixels differ, by at most %ld (scale %g)\n", (long)n, (long)(w * h), (long)worst, scale);
      if (n == 0) return 0;
      if (fractional && n <= 64 && worst <= 24) return 0;
      return 1;
    }
}
