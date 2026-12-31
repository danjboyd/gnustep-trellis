/* TRTransform.h - CSS transform: scale() and rotate(), parsed (not
   installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRTRANSFORM_H
#define TRELLIS_TRTRANSFORM_H

#import <Foundation/Foundation.h>

/* Scaled first, then turned, clockwise: as `rotate() scale()` reads. */
typedef struct { double scaleX, scaleY, degrees; } TRTransform;

/* none, or scale(), scaleX(), scaleY() and rotate(), any number of each. NO
   for anything else, with why. */
BOOL TRTransformFromString(NSString *css, TRTransform *out, NSString **why);
/* ...and as text again. */
NSString *TRTransformText(TRTransform t);
/* Whether it leaves everything where it is (a whole turn does). */
BOOL TRTransformIsNone(TRTransform t);
/* transform-origin in a box of a size: keywords, px and %; NO when it
   isn't one. The middle for nil. */
BOOL TRTransformOrigin(NSString *css, double width, double height, double *x, double *y);

/* x, y, width and height of what a box covers with one. */
void TRTransformedBounds(TRTransform t, NSString *origin, const double box[4], double out[4]);

/* YES once a style in this process had a transform. */
extern BOOL gTRTransformsSeen;

#endif
