/* TROutlineView+Internal.h - bind-expanded= hears from here.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TROutlineView.h"

@interface TROutlineView ()
/* The person opened or closed the item with this key. */
@property (nonatomic, copy) void (^tr_expandedByUser)(id key, BOOL open);
@end
