/* TRContextMenu+Internal.h - what the loader and the boxes need of
   TRContextMenu.m.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRContextMenu.h"
@class TRMarkupElement;

/* view opens the <menu> element; its items send to owner. */
void TRContextMenuSet(NSView *view, TRMarkupElement *menu, id owner);
/* Whether any element has one: boxes ask before they look. */
extern BOOL gTRContextMenus;
/* The Menu key or Shift+F10: opens the menu of what has the keyboard. */
BOOL TRContextMenuFromKey(NSEvent *event, NSWindow *window);
/* The open one (GNUstep: AppKit's takes its keys itself) takes them all. */
BOOL TRContextMenuTakesKey(NSEvent *event, NSWindow *window);
void TRContextMenuClose(void);
/* The key of the row a view is in (an <each key=>'s, a <virtual>'s), as
   an action's argument. */
NSString *TRContextMenuRowKey(NSView *view);

#ifdef GNUSTEP
/* A menu opened as a pull-down, driven by keys: gnustep-gui's menus follow
   only the mouse. Item 0 is the pull-down's hidden title. */
BOOL TRMenuChoosable(NSMenu *menu, NSInteger index);
/* Moves the highlight. NSNotFound, or the item chosen, or -1 to close. */
NSInteger TRMenuKey(NSMenu *menu, NSEvent *event);
#endif

/* TRLoader.m: an NSMenuItem for each <item> and <separator/>. */
NSArray<NSMenuItem *> *TRMenuItemsFrom(TRMarkupElement *menu, id owner);
/* TRLoader.m: the <menu> with this id in the document a view, or the
   nearest view around it that was loaded, is from. */
TRMarkupElement *TRMenuForCode(NSString *ident, NSView *view);
/* TRRegion.m: the key of the <each> copy a view is in, if it has key=. */
id TREachKeyForView(NSView *view);
