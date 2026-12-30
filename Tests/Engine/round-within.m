/* Pixel-grid rounding stays inside the box that holds the tree.

   A tree's root may be given a size that isn't on the pixel grid (a
   toolbar item at 1.25x or 1.5x, a pane between two points). Rounding a
   box that fills it to the nearest device pixel can push the box's far
   edge past the root's real edge, where the host clips it: a field's
   right border was not drawn (Vault, 0.13.7 at 1.5x). Labels are rounded
   out on purpose, so their last glyph isn't cut, and stay so.

   For each scale (1.25x, 1.5x; 1x and 2x as integer controls) and each
   root width (integer and fractional), after layout and rounding:
     FIT    every box meant to fit (a flex-grow box, a measured box that
            rounds as a box, an explicit width at, or within 0.001 device
            pixel of, the root's width, including +-1 ulp) ends at or
            before the root's real width, within 0.001 device pixel;
     TEXT   a measured text leaf is never narrower than its content;
     OVER   a box meant to overflow by 0.25 device pixel still ends past
            the root's real width (the fit allowance hides no overflow);
     NEST   a root laid out inside a measure block keeps its own children
            inside its own real width, and the outer siblings laid out
            after it keep theirs;
     NEXT   a second, independent root laid out afterwards with a smaller
            width is bounded by its own width, not the first one's.
   Observations (no assertion) are printed for widths just past the
   allowance. Prints ROUNDWITHIN OK, or ROUNDWITHIN FAIL and exits 1.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"
#include <math.h>

static int failures = 0;

static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}

/* The allowance: 0.001 device pixel, in points. */
static TRFloat Allow(TRFloat scale) { return 0.001 / scale; }

static NSString *Px(TRFloat v) { return [NSString stringWithFormat: @"%.17gpx", (double)v]; }

/* A row root of real width w (and height 20) at scale s. */
static TRNode *Root(TRFloat w, TRFloat s)
{
  TRNode *root = [TRNode nodeWithStyle: [NSString stringWithFormat:
    @"flex-direction: row; width: %@; height: 20px", Px(w)] children: nil];
  root.pixelScale = s;
  return root;
}
static void Lay(TRNode *root, TRFloat w)
{
  [root layoutWithAvailableSize: TRSizeMake(w, 20) direction: TRDirectionLTR];
}
/* A child's far edge, in the root's coordinates, after rounding. */
static TRFloat Right(TRNode *root, TRNode *c)
{
  TRFloat x = 0;
  for (TRNode *n = c; n != nil && n != root; n = n.parent)
    x += n.layoutFrame.x;
  return x + c.layoutFrame.width;
}
static TRNode *Box(NSString *decl) { return [TRNode nodeWithStyle: decl children: nil]; }
static TRNode *Measured(TRFloat cw, BOOL asBox, NSString *decl)
{
  TRNode *n = Box(decl);
  n.measureBlock = ^TRSize(TRSize available, TRMeasureMode wm, TRMeasureMode hm) {
    (void)available; (void)wm; (void)hm;
    return TRSizeMake(cw, 12.3);
  };
  n.roundsAsBox = asBox;
  return n;
}

static void Fits(NSString *what, TRNode *root, TRNode *c, TRFloat w, TRFloat s)
{
  TRFloat r = Right(root, c);
  check(r <= w + Allow(s), [NSString stringWithFormat: @"FIT %@ at %gx, root %.17g: ends at %.17g", what, s, w, r]);
}

static void Cases(TRFloat s, TRFloat w)
{
  /* A flex-grow box filling the row. */
  {
    TRNode *root = Root(w, s), *c = Box(@"flex-grow: 1; height: 10px");
    [root addChild: c]; Lay(root, w);
    Fits(@"flex-grow box", root, c, w, s);
  }
  /* A measured box (a bezelled field, once the view marks it) filling the row. */
  {
    TRNode *root = Root(w, s), *c = Measured(80.3, YES, @"flex-grow: 1");
    [root addChild: c]; Lay(root, w);
    Fits(@"measured box (rounds as a box)", root, c, w, s);
  }
  /* Label, box and measured box side by side: the boxes fit; the label
     is never narrower than its text. */
  {
    TRNode *root = Root(w, s);
    TRNode *label = Measured(61.37, NO, @"flex-shrink: 0");
    TRNode *box = Box(@"width: 40.4px; height: 10px; flex-shrink: 0");
    TRNode *field = Measured(50.2, YES, @"flex-grow: 1");
    [root addChild: label]; [root addChild: box]; [root addChild: field]; Lay(root, w);
    Fits(@"siblings: box", root, box, w, s);
    Fits(@"siblings: measured box", root, field, w, s);
    check(label.layoutFrame.width >= 61.37 - 1e-9,
          [NSString stringWithFormat: @"TEXT label at %gx, root %.17g: width %.17g, content 61.37", s, w, label.layoutFrame.width]);
  }
  /* Explicit widths at the root's edge: exact, +-1 ulp, and within the
     allowance (fit); 0.25 device pixel over (overflow kept). */
  {
    struct { const char *name; TRFloat width; int kind; } fx[] = {
      { "exact", w, 0 },
      { "-1 ulp", nextafter(w, 0), 0 },
      { "+1 ulp", nextafter(w, INFINITY), 0 },
      { "-0.002 px (a gap)", w - 0.002 / s, 0 },
      { "+0.0005 px (inside the allowance)", w + 0.0005 / s, 0 },
      { "+0.002 px (past the allowance)", w + 0.002 / s, 2 },
      { "+0.25 px (meant to overflow)", w + 0.25 / s, 1 },
    };
    for (size_t i = 0; i < sizeof fx / sizeof fx[0]; i++)
      {
        TRNode *root = Root(w, s);
        TRNode *c = Box([NSString stringWithFormat: @"width: %@; height: 10px; flex-shrink: 0", Px(fx[i].width)]);
        [root addChild: c]; Lay(root, w);
        TRFloat r = Right(root, c);
        if (fx[i].kind == 0)
          Fits([NSString stringWithFormat: @"explicit width %s", fx[i].name], root, c, w, s);
        else if (fx[i].kind == 1)
          check(r > w, [NSString stringWithFormat: @"OVER explicit width %s at %gx, root %.17g: ends at %.17g", fx[i].name, s, w, r]);
        else
          printf("obs  explicit width %s at %gx, root %.17g: ends at %.17g\n", fx[i].name, s, w, r);
      }
  }
  /* A root laid out inside a measure block, then a sibling after it. */
  {
    TRFloat iw = floor(w / 3) + 0.25;
    __block TRFloat innerRight = -1, innerW = iw;
    TRNode *root = Root(w, s);
    TRNode *host = Box(@"flex-shrink: 0");
    host.measureBlock = ^TRSize(TRSize available, TRMeasureMode wm, TRMeasureMode hm) {
      (void)available; (void)wm; (void)hm;
      TRNode *inner = Root(innerW, s), *ic = Box(@"flex-grow: 1; height: 10px");
      [inner addChild: ic]; Lay(inner, innerW);
      innerRight = Right(inner, ic);
      return TRSizeMake(innerW, 12);
    };
    host.roundsAsBox = YES;
    TRNode *after = Box(@"flex-grow: 1; height: 10px");
    [root addChild: host]; [root addChild: after]; Lay(root, w);
    check(innerRight >= 0 && innerRight <= iw + Allow(s),
          [NSString stringWithFormat: @"NEST inner root at %gx, width %.17g: its box ends at %.17g", s, iw, innerRight]);
    Fits(@"NEST sibling laid out after the inner root", root, after, w, s);
  }
  /* A second, independent root with a smaller width. */
  {
    TRFloat w2 = floor(w / 2) + 0.25;
    TRNode *first = Root(w, s), *a = Box(@"flex-grow: 1; height: 10px");
    [first addChild: a]; Lay(first, w);
    TRNode *second = Root(w2, s), *b = Box(@"flex-grow: 1; height: 10px");
    [second addChild: b]; Lay(second, w2);
    Fits(@"NEXT second root", second, b, w2, s);
  }
}

int main(void)
{
  @autoreleasepool
    {
      TRFloat scales[] = { 1, 1.25, 1.5, 2 };
      TRFloat widths[] = { 493, 494, 493.5, 217.5, 217.25, 217.6 };
      for (size_t i = 0; i < sizeof scales / sizeof scales[0]; i++)
        for (size_t j = 0; j < sizeof widths / sizeof widths[0]; j++)
          Cases(scales[i], widths[j]);
      printf(failures ? "ROUNDWITHIN FAIL (%d)\n" : "ROUNDWITHIN OK\n", failures);
      fflush(stdout);
      return failures ? 1 : 0;
    }
}
