/* TREditableLabel+Internal.h - what bindings and lists need of a label that
   edits in place.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TREditableLabel.h"

@interface TREditableLabel (TRInternal)
/* Its bind= has new text. YES while it's edited: the typing stays, and the
   new text shows if the edit ends without a change. */
- (BOOL)tr_keepsTypingOver:(NSString *)text;
@end
