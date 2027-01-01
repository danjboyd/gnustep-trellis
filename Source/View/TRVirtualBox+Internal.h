/* TRVirtualBox+Internal.h - what items= tells a <virtual>.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRVirtualBox.h"

/* The list of items="key.path". Without keys a row whose text is being
   edited follows its item, the same object, through a reload. */
@protocol TRItemSource <TRVirtualDataSource>
- (id)tr_itemAtIndex:(NSInteger)i;
- (NSInteger)tr_indexOfItem:(id)item;   /* or NSNotFound */
@end

/* To read an item of items= that isn't built: a view filled for it, in no
   window, and nil for a data source of the app's; then given back. */
@interface TRVirtualBox (TRSpare)
- (NSView *)tr_spareViewForItem:(NSInteger)i;
- (void)tr_spareViewRead:(NSView *)v;
@end
