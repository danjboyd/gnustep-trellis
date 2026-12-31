/* TRTransition+Internal.h - a slide that can be ended early.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRTransition.h"

@interface TRSlide : NSObject
/* As -[TRViewTransition slideFromView:...]; nil if it was over at once. */
+ (TRSlide *)slideFromView:(NSView *)from toView:(NSView *)to forward:(BOOL)forward duration:(NSTimeInterval)duration
                completion:(void (^)(void))completion;
/* To its end now, completion too. Nothing if it's over. */
- (void)finish;
@end
