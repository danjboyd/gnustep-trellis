/* TRBoxView+Testing.h - hooks for tests of Trellis layout transitions.

   Moved out of TRBoxView.h in 0.12: they exist for tests, not apps.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRBOXVIEW_TESTING_H
#define TRELLIS_TRBOXVIEW_TESTING_H

#import "TRBoxView.h"

TR_ASSUME_NONNULL_BEGIN

@interface TRBoxView (Testing)
/* A fixed animation clock (seconds; nil: real time), and one frame of
   the running animation now, at that clock. With both, a test steps an
   animation deterministically, however slowly timers fire. */
+ (void)setAnimationTimeOverride:(nullable NSNumber *)seconds;
- (void)stepLayoutAnimation;
@end

TR_ASSUME_NONNULL_END

#endif
