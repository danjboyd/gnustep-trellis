/* TRPopover.h - the object <popover> creates (since 0.13).

   <popover id="suggest" anchor="to" action="pickSuggestion:"
            style="width: 380px; padding: 6px; background-color: var(--tr-window)">
     ...rows...
   </popover>

   A floating box under (or above) its anchor element, in a borderless
   child window, so no scroll view or window edge clips it. Trellis lays
   its content out like any box; it takes no space where it's written.
   It never becomes key: the keyboard stays in the anchor field. The owner
   shows and closes it and forwards the field's key commands:

     - (BOOL)control:(NSControl *)c textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd
     { return [self.suggest trellisHandleCommand: cmd]; }

   moveUp:/moveDown: move the selection, insertNewline:/insertTab: send
   the action (when a row is selected), cancelOperation: closes. A click
   on a row selects it and sends the action. It also closes when the
   anchor field (or text view, since 0.23) ends editing and when its window
   stops being key. It follows its anchor, scrolling included (since 0.23).

   With keyboard="yes" (since 0.20) it holds controls instead: a small form
   or a few buttons. Showing it puts the keyboard in its first text field,
   or with none its first control (or in what bind-focus= asks for), Tab stays inside, and Escape closes it,
   as does a click elsewhere. The keyboard then goes back where it was.
   Nothing is selected and no action sent: the controls have their own.

   Rows are the content's children: written in the markup, or, with
   items="key.path" and template="component", one row per item of the
   data context's array (props from each item), kept current. The
   selected row gets selected-style= (default: the theme's highlight
   colours; its color: goes to the row's text).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

@class TRBoxView;

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRPopoverPlacement) {
  TRPopoverPlacementBelow = 0,
  TRPopoverPlacementAbove
};

@interface TRPopover : NSView
@property (nonatomic, readonly) TRBoxView *contentBox;
/* The anchor: an element id in the same document (anchor=), or a view. */
@property (nonatomic, copy, nullable) NSString *anchorIdentifier;
@property (nonatomic, weak, nullable) NSView *anchorView;
/* A rectangle in the anchor view, in its coordinates: the word being typed
   in a text view (since 0.23). The popover sits under (or above) that, and
   on the other side, or further left, where the screen has no room.
   NSZeroRect, the default: the whole view. Setting it moves a popover that
   is shown. It closes when the rectangle is scrolled out of sight. Give
   the popover a width in its style; without one it's 240. */
@property (nonatomic) NSRect anchorRect;
@property (nonatomic) TRPopoverPlacement placement;     /* placement="below|above" */
@property (nonatomic) NSPoint offset;                   /* offset="x y"; default 0 4 */
@property (nonatomic, copy, nullable) NSString *selectedStyle;
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;

/* keyboard="yes" (since 0.20). Set it before -show. */
@property (nonatomic) BOOL takesKeyboard;

@property (nonatomic, readonly, getter=isShown) BOOL shown;
- (void)show;
- (void)close;

@property (nonatomic, readonly) NSArray<NSView *> *rows;
/* -1 for none. Setting it restyles the rows; out-of-range clamps to -1. */
@property (nonatomic) NSInteger selectedIndex;
/* With items=: the selected item (else nil). */
@property (nonatomic, readonly, nullable) id selectedItem;
@property (nonatomic, readonly, copy, nullable) NSArray *items;

/* For the anchor field's -control:textView:doCommandBySelector:. YES if
   the popover handled the command. */
- (BOOL)trellisHandleCommand:(SEL)command;
/* The same for a key event: Up/Down arrows, Return, Tab and Escape map to
   the commands above. For libs-gui versions whose field editor doesn't
   pass moveUp:/moveDown: to the delegate, call it from your window's
   -sendEvent: (return without passing the event on when it says YES). */
- (BOOL)trellisHandleKeyEvent:(NSEvent *)event;
/* The panel's frame on screen while shown (tests, previews). */
@property (nonatomic, readonly) NSRect screenFrame;
@end

NS_ASSUME_NONNULL_END
