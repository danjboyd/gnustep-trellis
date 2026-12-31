/* TRPaintMotion.h - what a view paints on the way from one style to
   another (not installed; TRBoxView.m runs it).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRPAINTMOTION_H
#define TRELLIS_TRPAINTMOTION_H

#import <AppKit/AppKit.h>
#import "TRMotion.h"

/* A box's outline as declared. The colour is nil when none is said. */
BOOL TROutlineOf(NSDictionary *decls, CGFloat *width, NSString **colour);

/* One view's running transitions and animations. */
@interface TRPaintMotion : NSObject
{
@public
  __weak NSView *view;
  NSTimeInterval rolls;     /* until when its numbers roll, or 0 */
  NSTimeInterval stepped;   /* when it was last painted, by the timer */
}
/* The style in effect went from one to the other: starts, turns or ends
   each property's run, as CSS Transitions 1 (section 3) says. */
- (void)from:(NSDictionary *)old to:(NSDictionary *)now given:(TRTransitionItem *)given at:(NSTimeInterval)clock;
/* Whether a transition from code is still on its way. */
- (BOOL)movesGiven;
/* No transitions any more: each value as the style says. */
- (void)stopTransitions;
/* The animations the style in effect asks for (nil: none). One that runs
   already goes on; another starts. `still`: under reduced motion, where
   each is over at once. */
- (void)animate:(NSArray<TRAnimationItem *> *)items at:(NSTimeInterval)clock still:(BOOL)still;
/* The declarations to paint at a time (`now` with the values on their
   way), nil when that's `now` itself. */
- (NSDictionary *)declarations:(NSDictionary *)now at:(NSTimeInterval)clock;
/* Whether anything is still to change by itself, and whether there's
   nothing left at all (a finished animation may hold its last frame). */
- (BOOL)movesAt:(NSTimeInterval)clock;
/* ...and needs every frame for it: an animation without end of 1s or more
   is painted 30 times a second. */
- (BOOL)movesFastAt:(NSTimeInterval)clock;
- (BOOL)isEmpty;
@end

#endif
