/* A root sized by its content fits that content when laid out again at
   the size it asked for.

   At a fractional pixelScale a text leaf is measured in whole device
   pixels and offered the room rounded down, so it never has a line
   needing part of a pixel more. A free root (no width given) then asked
   for its width rounded to the nearest device pixel, which can be a
   fraction less than padding + text: laid out again at that width, the
   text was offered less than it needs, and wrapped to a second line
   (aimanager-hub-2, about a quarter of the cases at 1.25x and 1.75x).

   For 1.25x, 1.5x and 1.75x, left and right padding 0 to 12 and a text 30
   to 35 points wide (whole numbers, and 30.4 and 33.6): lay the root out
   free, then again at the width it gave; the text keeps one line. A root
   given its width keeps it (the same width is asked back). At 1x and 2x
   the engine rounds as Yoga does, so those aren't checked here. Prints
   FREEROOTFITS OK or FREEROOTFITS FAIL.

   Also: a tree laid out inside a measure block, whose own measure block
   throws, leaves the outer tree's pixel grid as it was. The outer tree
   (no rounding) measures a 30.3 point leaf after the throw: 30.3, not the
   30.4 that the inner tree's 1.25x grid would make it.

   Copyright (C) 2027 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"
#include <math.h>

int main(void)
{
  @autoreleasepool
    {
      const TRFloat scales[] = { 1.25, 1.5, 1.75 };
      const TRFloat texts[] = { 30, 30.4, 31, 32, 33, 33.6, 34, 35 };
      int failures = 0, cases = 0, shown = 0, kept = 0;
      for (size_t si = 0; si < sizeof scales / sizeof *scales; si++)
        {
          TRFloat s = scales[si];
          int wrapped = 0, n = 0;
          for (int pl = 0; pl <= 12; pl++)
            for (int pr = 0; pr <= 12; pr++)
              for (size_t ti = 0; ti < sizeof texts / sizeof *texts; ti++)
                {
                  TRFloat w = texts[ti];
                  TRNode *root = [TRNode nodeWithStyle: [NSString stringWithFormat:
                    @"flex-direction: row; align-items: flex-start; padding-left: %dpx; padding-right: %dpx", pl, pr] children: nil];
                  root.pixelScale = s;
                  TRNode *text = [TRNode nodeWithStyle: @"" children: nil];
                  text.measureBlock = ^TRSize (TRSize available, TRMeasureMode wm, TRMeasureMode hm) {
                    (void)hm;
                    if (wm != TRMeasureModeUndefined && available.width < w - 1e-6)
                      return TRSizeMake(available.width, 40);   /* wraps: two lines */
                    return TRSizeMake(w, 20);
                  };
                  [root addChild: text];
                  [root layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
                  TRFloat asked = root.layoutFrame.width;
                  [root layoutWithAvailableSize: TRSizeMake(asked, NAN)];
                  BOOL one = text.layoutFrame.height < 30;
                  if (fabs(root.layoutFrame.width - asked) > 1e-9)
                    {
                      kept++;
                      if (shown++ < 6)
                        printf("     %.2fx padding %d/%d text %.1f: given %.4f, it took %.4f\n",
                               (double)s, pl, pr, (double)w, (double)asked, (double)root.layoutFrame.width);
                    }
                  n++;
                  if (!one)
                    {
                      wrapped++;
                      if (shown++ < 6)
                        printf("     %.2fx padding %d/%d text %.1f: asked %.4f, the text got %.4f and wrapped\n",
                               (double)s, pl, pr, (double)w, (double)asked, (double)text.layoutFrame.width);
                    }
                }
          cases += n;
          printf("%s %.2fx: laid out again at the width it asked for, the text keeps one line (%d of %d wrap)\n",
                 wrapped ? "FAIL" : "ok  ", (double)s, wrapped, n);
          if (wrapped) failures++;
        }
      printf("%s a root given the width it asked for keeps it (%d don't)\n", kept ? "FAIL" : "ok  ", kept);
      if (kept) failures++;
      {
        TRNode *outer = [TRNode nodeWithStyle: @"flex-direction: row; align-items: flex-start" children: nil];
        outer.pixelScale = 0;
        TRNode *a = [TRNode nodeWithStyle: @"" children: nil], *b = [TRNode nodeWithStyle: @"" children: nil];
        __block BOOL threw = NO;
        a.measureBlock = ^TRSize (TRSize av, TRMeasureMode wm, TRMeasureMode hm) {
          (void)av; (void)wm; (void)hm;
          TRNode *inner = [TRNode nodeWithStyle: @"flex-direction: row" children: nil];
          inner.pixelScale = 1.25;
          TRNode *bad = [TRNode nodeWithStyle: @"" children: nil];
          bad.measureBlock = ^TRSize (TRSize v, TRMeasureMode m1, TRMeasureMode m2) {
            (void)v; (void)m1; (void)m2;
            [NSException raise: NSGenericException format: @"a measure that fails"];
            return TRSizeMake(0, 0);
          };
          [inner addChild: bad];
          @try { [inner layoutWithAvailableSize: TRSizeMake(NAN, NAN)]; }
          @catch (NSException *e) { (void)e; threw = YES; }
          return TRSizeMake(10, 10);
        };
        b.measureBlock = ^TRSize (TRSize av, TRMeasureMode wm, TRMeasureMode hm) {
          (void)av; (void)wm; (void)hm;
          return TRSizeMake(30.3, 10);
        };
        [outer addChild: a];
        [outer addChild: b];
        [outer layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
        TRFloat bw = b.layoutFrame.width;
        BOOL ok = threw && fabs(bw - 30.3) < 1e-6;
        printf("%s after a nested layout threw, the outer tree keeps its own grid (the leaf is %.4f, threw %s)\n",
               ok ? "ok  " : "FAIL", (double)bw, threw ? "yes" : "no");
        if (!ok) failures++;
      }
      printf("%s (%d cases)\n", failures ? "FREEROOTFITS FAIL" : "FREEROOTFITS OK", cases);
      return failures ? 1 : 0;
    }
}
