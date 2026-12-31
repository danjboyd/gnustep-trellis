/* TRToolTip.h - what the boxes tell TRToolTip.m.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <AppKit/AppKit.h>

/* Whether any view has one: a layout asks before it looks. */
extern BOOL gTRToolTips;
/* A layout placed the view. */
void TRToolTipPlaced(NSView *view);
