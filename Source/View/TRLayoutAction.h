/* TRLayoutAction.h - layout-action= and scroll-action= (0.17): an element
   whose frame a layout changed, or a scroll view whose place, size or
   content's size changed, tells the owner. Not installed: not API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRLAYOUTACTION_H
#define TRELLIS_TRLAYOUTACTION_H

#import <AppKit/AppKit.h>

/* target nil: the responder chain. It's held weakly, and once gone
   nothing is sent. */
void TRLayoutActionSet(NSView *view, SEL action, id target);
/* YES once a view has one: without any, nobody has to ask. */
extern BOOL gTRLayoutActions;
/* A layout put a view that shows there (its final frame, for one that
   glides). */
void TRLayoutActionPlaced(NSView *view, NSRect frame);

/* The same for a scroll view: it, or its content, was scrolled or sized. */
void TRScrollActionSet(NSScrollView *view, SEL action, id target);
extern BOOL gTRScrollActions;
void TRScrollActionMoved(NSScrollView *view);

#endif
