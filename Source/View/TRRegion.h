/* TRRegion.h - internal: <if>, <else> and <each> (since 0.15): places in
   a box whose views come and go with the data context. They have no view
   or box of their own.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRMarkup.h"

/* What a box (or one copy of an <each>'s content) holds, in order: views
   that are always there, and regions. The box's binding spec keeps it. */
@interface TRSlotList : NSObject
- (instancetype)initWithView:(NSView *)view box:(TRBoxView *)box;
- (void)addView:(NSView *)view;
/* NO and the error if the element is wrong where it is. */
- (BOOL)addRegionFor:(TRMarkupElement *)element document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error;
/* Shows what the context says, now and (observing) as it changes. */
- (void)bindTo:(id)context observe:(BOOL)observe;
- (void)forget;
/* The regions' own views, and every view's element in order. */
- (NSArray<NSView *> *)builtViews;
- (NSArray<TRMarkupElement *> *)liveElements;
@end
