/* TREditableLabel.h - <label editable="in-place"> and <text editable=
   "in-place"> (since 0.13.4): a heading that becomes an editor of the same
   font and frame when clicked, or on Return or Space while it has the
   keyboard.

     <label id="title" kind="title" editable="in-place" max-length="80"
            action="renamed:">Parser</label>

   Return or leaving it saves (the action is sent, the label as sender,
   only when the text changed); Escape puts the old text back. A <label>
   is one line; a <text> wraps, Return still saves and Ctrl+Return (Option
   on macOS) starts a new line. max-length= caps the text; placeholder=
   shows a hint while the text is empty ("Add a summary"), never edited
   as text. While editing, Escape and Return go to the editor before any
   button's key equivalent (a "Close (Esc)" button), and the text is the
   theme's text colour on its text background (a white heading on a blue
   box stays readable).

   In a list's row, what's typed stays through a reload, with its item. If
   the item has gone, the edit ends and no action is sent (0.14.8).

   The target (the owner) may answer, all optional:
     - (BOOL)editableLabel:(TREditableLabel *)l shouldSaveText:(NSString *)t;
         NO keeps the editor open (an empty title refused, with a message).
     - (void)editableLabelDidReachMaxLength:(TREditableLabel *)l;
         typing or a paste was cut at max-length, or a line break
         refused past max-lines= (typed lines, not wrapped ones).
     - (void)editableLabelDidBeginEditing:(TREditableLabel *)l;
     - (void)editableLabelDidEndEditing:(TREditableLabel *)l;

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TREditableLabel : NSTextField
@property (nonatomic) NSUInteger maxLength;          /* 0: no limit */
@property (nonatomic) NSUInteger maxLines;           /* max-lines= (a <text>): typed lines (breaks + 1); 0: no limit */
@property (nonatomic) BOOL multiLine;
@property (nonatomic, readonly, getter=isEditingInPlace) BOOL editingInPlace;
- (void)beginEditingInPlace;
/* Opens the editor holding text, with original as what Escape restores
   and what "changed" compares with (reopening what the owner typed after
   a failed save). */
- (void)beginEditingInPlaceWithText:(NSString *)text original:(NSString *)original;
/* Ends an edit from code: save, or cancel. */
- (void)endEditingInPlaceSaving:(BOOL)save;
@end

/* Escape or Return for the label being edited in the key window: sent
   to it directly (YES), ahead of key equivalents. Trellis calls it. */
BOOL TREditableLabelTakesKey(NSEvent *event);

NS_ASSUME_NONNULL_END
