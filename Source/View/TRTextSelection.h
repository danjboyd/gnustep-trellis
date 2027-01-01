/* TRTextSelection.h - selecting text across labels (since 0.24).
     <scroll><column text-selection="yes" copy-action="copyLog:">
       <label text-selection="no">Ann, 10:42</label>
       <text>A drag selects from here...</text>
       <text>...to here.</text>
     </column></scroll>
   A drag, a double click (a word), a triple click (a whole label) and a
   click with Shift select in the <label>s, <text>s and <rich-text>s of the
   box, in document order; Select All, Copy and Shift with the arrows work
   while the box has the keyboard, which a press on its text gives it. A window has one such selection.
   On macOS the attributes load and do nothing yet.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRTEXTSELECTION_H
#define TRELLIS_TRTEXTSELECTION_H

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TRTextSelection : NSObject
/* The selected words, as Copy writes them without copy-action=: a space
   between labels side by side, a new line between others. Empty when
   nothing is selected. */
@property (nonatomic, readonly, copy) NSString *string;
- (void)selectAll;
- (void)clear;
@end

@interface NSView (TRTextSelection)
/* On the box with text-selection="yes", which is also the sender of
   copy-action=; nil on any other view. */
@property (nonatomic, readonly, nullable) TRTextSelection *tr_textSelection;
@end

NS_ASSUME_NONNULL_END

#endif
