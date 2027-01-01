/* TRListSelection+Internal.h - what the loader, the rows and the lists
   need of TRListSelection.m.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRListSelection.h"

@class TRBoxView;

/* Whether any list has selection=: asked before the calls below. */
extern BOOL gTRListSelections;
void TRListSelectionSet(NSView *list, BOOL multiple, SEL action, id target);

/* The row is in such a list. */
BOOL TRListSelectionHasRow(NSView *row);
/* A click that's over. YES: it only changed the selection. */
BOOL TRListSelectionClick(TRBoxView *row, NSEvent *event);
/* A key on the row with the keyboard. YES: taken. */
BOOL TRListSelectionKey(TRBoxView *row, NSEvent *event);
BOOL TRListSelectionTakesAll(NSView *row);        /* Select All is for its list */
void TRListSelectionAll(NSView *row);
void TRListSelectionFocused(NSView *row);         /* it got the keyboard */
/* The nearest row that can be selected and is built, this one if it can. */
NSView *TRListSelectionRowNear(NSView *row);
/* The list is one Tab stop: whether this is the row it stops at. */
BOOL TRListSelectionIsTabStop(NSView *row);
/* The list's rows changed (a view in it, or the list itself). */
void TRListSelectionRowsChanged(NSView *view);
/* A <virtual>'s item view was filled for this item. */
void TRListSelectionStyleItem(NSView *list, NSView *item, NSInteger index);
