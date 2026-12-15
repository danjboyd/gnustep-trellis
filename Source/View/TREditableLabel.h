/* TREditableLabel.h - <label editable="in-place"> and <text editable=
   "in-place"> (since 0.13.4): a heading that becomes an editor of the same
   font and frame when clicked, or on Return or Space while it has the
   keyboard.

     <label id="title" kind="title" editable="in-place" max-length="80"
            action="renamed:">Parser</label>

   Return or leaving it saves (the action is sent, the label as sender,
   only when the text changed); Escape puts the old text back. A <label>
   is one line; a <text> wraps, Return still saves and Ctrl+Return (Option
   on macOS) starts a new line. max-length= caps the text.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TREditableLabel : NSTextField
@property (nonatomic) NSUInteger maxLength;          /* 0: no limit */
@property (nonatomic) BOOL multiLine;
@property (nonatomic, readonly, getter=isEditingInPlace) BOOL editingInPlace;
- (void)beginEditingInPlace;
@end

NS_ASSUME_NONNULL_END
