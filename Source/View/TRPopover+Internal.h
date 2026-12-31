/* TRPopover+Internal.h - what the loader and bindings use.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRPopover.h"

@class TRElementRegistry;

@interface TRPopover ()
- (void)trellisSetRowComponent:(NSString *)name registry:(TRElementRegistry *)registry owner:(id)owner;
- (void)trellisSetItems:(NSArray *)items;
- (void)tr_sendAction;
- (void)tr_fit;
- (void)tr_setLoadsRemoteImages:(BOOL)yes;   /* for the rows it builds */
@end
