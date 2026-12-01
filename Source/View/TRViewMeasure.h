/* TRViewMeasure.h - measuring NSViews for the Trellis engine.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRVIEWMEASURE_H
#define TRELLIS_TRVIEWMEASURE_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

/* Views whose height depends on their width (a text view laid out at its
   natural height, say) implement this; Trellis then measures them in one
   pass. `width` is the width on offer, or CGFLOAT_MAX for the view's
   max-content size. Return the border-box size the view needs at that
   width. After the content changes, call -[TRBoxView invalidateSubview:]. */
@protocol TRSizeForWidth <NSObject>
- (NSSize)trellisSizeForWidth:(CGFloat)width;
@end

/* The content size of a leaf view under a Trellis constraint:
   - views implementing -trellisSizeForWidth: (TRSizeForWidth);
   - cell-based controls: -[NSCell cellSize], or -cellSizeForBounds: at the
     proposed width for wrapping text;
   - other views: intrinsicContentSize where defined, otherwise 0. */
TR_EXTERN TRSize TRMeasureView(NSView *_Nullable view, TRSize available, TRMeasureMode wm, TRMeasureMode hm);

/* A cell's intrinsic size as Trellis sees it: -cellSize with the slider
   corrections (no intrinsic length along a Cocoa track; GNUstep thickness). */
TR_EXTERN NSSize TRCellSize(NSCell *cell);

/* First baseline from the top of the view, at the given size. */
TR_EXTERN TRFloat TRBaselineOfView(NSView *view, TRSize size);

/* A string that changes when the view's measured content may change. */
TR_EXTERN NSString *TRContentSignature(NSView *view);

/* YES if the view's content does not fit its current frame; fills *needed
   with the size it needs. */
TR_EXTERN BOOL TRViewIsClipped(NSView *view, NSSize *_Nullable needed);

TR_ASSUME_NONNULL_END

#endif
