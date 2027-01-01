/* TRTextSelection+Internal.h - what the loader, the boxes and the labels
   need of TRTextSelection.m.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRTextSelection.h"

/* Any text-selection="yes" was loaded; and how many have words selected.
   Asked before the calls below. */
extern BOOL gTRTextSelecting;
extern NSUInteger gTRTextSelections;

/* text-selection="yes" on a box. action NULL: Copy writes plain text. The
   target is held weakly; nil is the responder chain. css: what a var()
   comes to for the element. */
void TRTextSelectionSet(NSView *box, SEL action, id target, NSString *(^css)(NSString *var));
/* text-selection="no". */
void TRTextSelectionLeaveOut(NSView *view);

/* A press on a label with a link or on a box: YES when it was the
   selection's, and is over. */
BOOL TRTextSelectionPress(NSView *view, NSEvent *event);
/* A row that kept its press has moved: YES when it's a selection from now
   on, and by now over. */
BOOL TRTextSelectionTakesOver(NSView *row, NSEvent *event);
/* Shift with an arrow and the like, as the key bindings have them. */
BOOL TRTextSelectionKey(NSView *box, NSEvent *event);
/* The box is drawn: its labels are after it. */
void TRTextSelectionRefresh(NSView *box);
/* What a <virtual> does to its items, for the ends of a selection in it.
   before: where each key was; nil when that isn't known. */
@class TRVirtualBox;
void TRTextSelectionInserted(TRVirtualBox *list, NSInteger at, NSInteger n);
void TRTextSelectionRemoved(TRVirtualBox *list, NSInteger at, NSInteger n);
void TRTextSelectionMoved(TRVirtualBox *list, NSInteger from, NSInteger to);
void TRTextSelectionReloaded(TRVirtualBox *list, NSMapTable *before);
/* A label has drawn its text in rect: shown is that text. */
void TRTextSelectionDraw(NSView *label, NSAttributedString *shown, NSRect rect, BOOL screenFonts);
/* The box takes the keyboard for its selection: no Tab stop, no ring. */
BOOL TRTextSelectionHasKeys(NSView *box);
BOOL TRTextSelectionCanCopy(NSView *box);
BOOL TRTextSelectionCanSelectAll(NSView *box);
void TRTextSelectionCopy(NSView *box);
