/* TRDrag.h - dragging, dropping and reordering (since 0.20).

     <button drag-action="agentDragged:" arg="a1">Agent</button>

     <row draggable="card" arg="c1">...</row>
     <column drop-action="cardDropped:" drop-types="card" arg="done">...</column>

     <each items="cards" key="key" reorder-action="cardMoved:">...</each>

   drag-action= hears each step of a drag and shows nothing itself: the app
   draws what it likes. draggable= names a kind of thing; a picture of the
   element follows the pointer, and an element with a drop-action= that
   takes the kind hears of a drop. reorder-action= on an <each>, <virtual>, <table>
   or <outline> with key= lets a person drag its rows, or move the one with
   the keyboard with Option (Alt) and an arrow; the app then changes its
   model. Trellis moves nothing itself.

   A drag begins 4 points from the press; until then it's a click, and
   after it no click is sent. Every drag that began ends once, with ended
   or cancelled: Escape cancels it, and so does its element going away (or
   its row, or the window). Drags stay in their window.

   :state(dragging) is on what's dragged with draggable= or
   reorder-action=, and :state(drop-target) on what would take the drop.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRDRAG_H
#define TRELLIS_TRDRAG_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRDragPhase) {
  TRDragPhaseBegan,
  TRDragPhaseChanged,     /* the pointer moved, or a modifier key changed */
  TRDragPhaseEnded,       /* let go; also a drop's and a move's */
  TRDragPhaseCancelled
};

/* The sender of drag-action=, drop-action= and reorder-action=: one state
   of the drag, which doesn't change afterwards. */
TR_MAIN_THREAD
@interface TRDrag : NSObject
@property (nonatomic, readonly) TRDragPhase phase;
/* What's dragged: the element's arg=, else its data-key=, else the key of
   the row it's in. For reorder-action= always the row's key. */
@property (nonatomic, readonly, strong, nullable) id key;
/* The same as text. */
@property (nonatomic, readonly, copy, nullable) NSString *tr_actionArgument;
/* draggable='s kind. */
@property (nonatomic, readonly, copy, nullable) NSString *type;
/* In the window's coordinates. */
@property (nonatomic, readonly) NSPoint locationInWindow;
@property (nonatomic, readonly) NSPoint startInWindow;
@property (nonatomic, readonly) NSEventModifierFlags modifierFlags;
@property (nonatomic, readonly, weak, nullable) NSWindow *window;
@property (nonatomic, readonly, weak, nullable) NSView *view;
/* drop-action=: what it was dropped on, named as key is. */
@property (nonatomic, readonly, weak, nullable) NSView *dropView;
@property (nonatomic, readonly, strong, nullable) id dropKey;
/* reorder-action=: the row it goes before; nil: at the end. */
@property (nonatomic, readonly, strong, nullable) id beforeKey;
/* In an <outline>, the row it goes in; nil: the top level. */
@property (nonatomic, readonly, strong, nullable) id parentKey;
@end

TR_ASSUME_NONNULL_END

#endif
