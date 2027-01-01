/* TRTabView+Internal.h - what a tab strip has in it, for someone who doesn't
   see it. Not installed: not API. A platform whose toolkit takes elements
   feeds them from this list; the test reads it on every platform.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTabView.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRTabPartKind) { TRTabPartTab, TRTabPartClose, TRTabPartOverflow, TRTabPartAdd };

/* One thing in the strip that can be pressed, as it was when the list was made. */
@interface TRTabPart : NSObject
@property (nonatomic, readonly) TRTabPartKind kind;
/* The tab's, for a tab and its close button. */
@property (nonatomic, readonly, copy, nullable) NSString *identifier;
/* What it says: a tab's leading badge and title, "Close TITLE", "3 more tabs", "New tab". */
@property (nonatomic, readonly, copy) NSString *label;
/* A tab's count and "needs attention"; nil for neither. */
@property (nonatomic, readonly, copy, nullable) NSString *value;
@property (nonatomic, readonly) BOOL selected;
/* In the tab view's coordinates. A close button that only shows under the
   pointer has the place it would show in. */
@property (nonatomic, readonly) NSRect frame;
/* What a click on it does, through the same methods. NO: what it was for
   is gone, or the delegate kept the tab. */
- (BOOL)press;
@end

@interface TRTabView (TRTabParts)
/* In reading order: each tab the strip shows with its close button after it,
   the overflow button, "+". The tabs behind the overflow button aren't in
   it. Empty while the strip takes no room. */
- (NSArray<TRTabPart *> *)tr_parts;
@end

NS_ASSUME_NONNULL_END
