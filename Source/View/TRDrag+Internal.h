/* TRDrag+Internal.h - what the loader, the boxes and the lists need of
   TRDrag.m.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDrag.h"

/* Whether anything can be dragged: asked before the calls below. */
extern BOOL gTRDrags;
/* attribute: drag-action, drop-action or reorder-action. The target is
   held weakly; nil is the responder chain. */
void TRDragSetAction(NSView *view, NSString *attribute, SEL action, id target);
void TRDragSetType(NSView *view, NSString *type);
void TRDragSetDropTypes(NSView *view, NSSet<NSString *> *types);

/* The view is something to drag: it takes the clicks on its text. */
BOOL TRDragTakes(NSView *view);
/* A row of an <each>, or of a <virtual>, with reorder-action=. */
BOOL TRDragReorders(NSView *view);
/* A press on the view or something in it, then each move of the mouse:
   YES when it became a drag, which is over when this returns. */
void TRDragPress(NSView *view, NSEvent *event);
/* The press did something else: it becomes no drag. */
void TRDragPressTaken(void);
BOOL TRDragMoved(NSView *view, NSEvent *event);
/* A button's press: YES when it became a drag, so there's no click. */
BOOL TRDragButtonPress(NSButton *button, NSEvent *event);
/* Option and an arrow, on the row with the keyboard. key: the row's, or
   nil to look it up. */
BOOL TRDragMoveKey(NSView *view, id key, NSEvent *event);

/* Where a row would go. */
@interface TRDragPlace : NSObject
{
@public
  id before, parent;
  NSRect mark;       /* in the window: a line, or a frame round a row it goes in */
  BOOL inside;
}
@end

/* TRRegion.m: the rows of the <each> a view is in, in order: @[ key, @[ views ] ]. */
NSArray<NSArray *> *TREachRows(NSView *view);
/* TROutlineView.m, and a <table>'s step in TRTableView.m */
@interface NSView (TRDragOutline)
- (TRDragPlace *)tr_dragPlaceForKey:(id)key at:(NSPoint)windowPoint;
- (TRDragPlace *)tr_dragStepForKey:(id)key by:(int)step;
@end
