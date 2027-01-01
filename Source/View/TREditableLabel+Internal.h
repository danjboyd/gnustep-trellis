/* TREditableLabel+Internal.h - what bindings and lists need of a label that
   edits in place.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TREditableLabel.h"

@interface TREditableLabel (TRInternal)
/* The <table> that starts the edit (edit-on=): clicks go on to its row,
   the label isn't a Tab stop, and the table gets the keyboard back. */
@property (nonatomic, weak) NSView *list;
/* Its bind= has new text. YES while it's edited: the typing stays, and the
   new text shows if the edit ends without a change. */
- (BOOL)tr_keepsTypingOver:(NSString *)text;
@end

/* Ends the edit under way in a row whose item has gone, if there is one:
   nothing is saved or sent. NO if none is. */
BOOL TRDropEditIn(NSView *row);
