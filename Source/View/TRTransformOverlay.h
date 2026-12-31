/* TRTransformOverlay.h - draws the views with a transform (not installed;
   TRBoxView.m keeps one per tree of boxes).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRTRANSFORMOVERLAY_H
#define TRELLIS_TRTRANSFORMOVERLAY_H

#import "TRTransition.h"
#import "TRTransform.h"

/* One view with a transform. */
@interface TRTransformed : NSObject
{
@public
  __weak NSView *view;
  TRTransform by;
  NSString *origin;        /* transform-origin, nil for the middle */
  NSRect painted;          /* what it covered when it was last drawn */
}
/* From a style's declarations; nil when they turn and scale nothing. */
+ (TRTransformed *)view:(NSView *)v style:(NSDictionary *)decls;
@end

/* On GNUstep, a view over a tree's outermost box, all of it. The views
   themselves stay where they are, with the mouse and the keyboard: this
   only paints. On Cocoa it isn't shown: it sets the views' layers. */
@interface TRTransformOverlay : NSView <TRUnmanagedSubview>
/* All of them, in tree order. */
- (void)setAll:(NSArray<TRTransformed *> *)all;
/* One view's, on its way; nil when it has none any more. */
- (void)set:(TRTransformed *)one for:(NSView *)view;
- (NSUInteger)count;
@end

/* How many there are in windows. */
extern NSInteger gTRTransformOverlays;
/* r of v was marked for display: a picture it's in, or under, is due too.
   Told by the hook the focus ring has (TRLoader.m), since gnustep-gui draws
   an opaque view (a field's editor) alone, without what's over it. */
void TRTransformMarked(NSView *v, NSRect r);

#endif
