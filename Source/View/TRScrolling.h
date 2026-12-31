/* TRScrolling.h - where a <scroll> or a <virtual> is (since 0.17), and
   going to a place in one. Markup's scroll-action="listScrolled:" tells the
   owner when that changes.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRSCROLLING_H
#define TRELLIS_TRSCROLLING_H

#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRVirtualBox.h"

TR_ASSUME_NONNULL_BEGIN

/* For a TRScrollBox and a TRVirtualBox. The rest is NSScrollView's:
   -contentSize is the size of what shows, [documentView frame].size the
   whole content's. */
TR_MAIN_THREAD
@interface NSScrollView (TrellisScrolling)
/* How far the content is scrolled: y from its top, x from its leading edge
   (the right one, right to left). Setting it lays out what is waiting for
   a layout and stops at the ends; there is no animation. */
@property (nonatomic) NSPoint trellisScrollOffset;
/* The furthest it goes; 0 on an axis where everything fits. */
@property (nonatomic, readonly) NSPoint trellisMaximumScrollOffset;
@end

TR_MAIN_THREAD
@interface TRScrollBox (TrellisScrolling)
/* The section someone is reading: which of these ids (in the order they
   come in the content) was last to reach the top of what shows. The first
   before any has; the last at the very end, which a short one may not be
   able to reach the top from. Ids that aren't there or are hidden don't
   count; nil when none is left. */
- (nullable NSString *)currentIdentifierAmong:(NSArray<NSString *> *)identifiers;
/* Scrolls to the view with this id, sideways only as far as it takes to
   show it. NO when it isn't there or is hidden. */
- (BOOL)scrollToIdentifier:(NSString *)identifier position:(TRVirtualScrollPosition)position;
@end

TR_ASSUME_NONNULL_END

#endif
