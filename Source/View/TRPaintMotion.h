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

/* One view's running transitions. */
@interface TRPaintMotion : NSObject
{
@public
  __weak NSView *view;
}
/* The style in effect went from one to the other: starts, turns or ends
   each property's run, as CSS Transitions 1 (section 3) says. */
- (void)from:(NSDictionary *)old to:(NSDictionary *)now at:(NSTimeInterval)clock;
/* The declarations to paint at a time (`now` with the values on their
   way), nil once every run is over. */
- (NSDictionary *)declarations:(NSDictionary *)now at:(NSTimeInterval)clock;
@end

#endif
