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
