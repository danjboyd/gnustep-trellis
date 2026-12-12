/* TRTransition.h - transitions between views (since 0.14).

   A shared-element transition: a view (a card on a canvas) grows into
   another (the card's full-screen view), matched by data-key across two
   trees, and shrinks back (on Escape). A sideways slide between two views
   in the same place (moving between linked cards), forward or back.

   Both draw pictures of the views (taken at the start) on an overlay over
   the window, so nothing lays out while they run; the real views are
   hidden for the duration and shown at the end. Under reduced motion they
   swap at once. The completion runs either way.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRTRANSITION_H
#define TRELLIS_TRTRANSITION_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

/* Views a TRBoxView keeps out of its layout (an overlay, a veil). */
@protocol TRUnmanagedSubview
@end

@interface TRViewTransition : NSObject

/* The view in a tree with data-key="key" (the root itself counts). */
+ (nullable NSView *)viewWithDataKey:(NSString *)key inView:(NSView *)root;

/* `from` grows (or shrinks) into `to`'s frame, cross-fading from its
   picture to `to`'s. `to` must be in the same window, laid out; it may be
   hidden (it is shown at the end). `from` is hidden while it runs and
   shown again after; hide it in the completion if it should stay hidden. */
+ (void)morphFromView:(NSView *)from toView:(NSView *)to duration:(NSTimeInterval)duration
           completion:(nullable void (^)(void))completion;
/* The same, matching by data-key: the view keyed `key` in fromRoot to the
   one in toRoot. NO (and nothing runs) if either is missing. */
+ (BOOL)morphKey:(NSString *)key fromView:(NSView *)fromRoot toView:(NSView *)toRoot duration:(NSTimeInterval)duration
      completion:(nullable void (^)(void))completion;

/* `from` slides out and `to` slides in over `from`'s frame: forward, to
   the leading side (left in left-to-right); back, the other way. `to`
   may be hidden; at the end it's shown and `from` is hidden. */
+ (void)slideFromView:(NSView *)from toView:(NSView *)to forward:(BOOL)forward duration:(NSTimeInterval)duration
           completion:(nullable void (^)(void))completion;

/* YES while a transition runs in the window. */
+ (BOOL)isRunningInWindow:(nullable NSWindow *)window;

@end

TR_ASSUME_NONNULL_END

#endif
