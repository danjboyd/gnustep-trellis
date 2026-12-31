/* TRContextMenu.h - context menus (since 0.18).

     <menu id="rowMenu">
       <item action="open:" key="command+return">Open</item>
       <separator/>
       <item action="remove:" icon="trash">Remove</item>
     </menu>
     <table items="projects" key="id" menu="rowMenu">...</table>

   menu="ID" on any element: a right click on it or in it (a Ctrl-click
   too on macOS), or the Menu key or Shift+F10 while it or something in it
   has the keyboard, opens the <menu> with that id. The nearest element
   with a menu= has it; text being edited keeps its own menu.

   Items send their actions to the owner, which may enable and disable
   them (-validateMenuItem:). [sender tr_actionArgument] is the item's
   arg=; without one, the element's arg= or data-key=, or else the key of
   the row that was clicked (a <table>'s, a <virtual>'s, an <each key=>'s).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TRContextMenu : NSObject
/* What the last menu was opened on: the view clicked, or the one with the
   keyboard. For an action that needs more than the argument. */
+ (nullable NSView *)clickedView;
/* The menu a right click on this view opens, or nil. */
+ (nullable NSMenu *)menuForView:(NSView *)view;

/* From code (since 0.22), for a button of your own, or a place a click
   chose. */

/* The items of <menu id="ident"> in the document `view` was loaded from,
   sending to owner; nil if it has no such menu. Each item's
   tr_actionArgument is its arg=, else `argument`. Needs no menu=. */
+ (nullable NSMenu *)menuWithIdentifier:(NSString *)ident forView:(NSView *)view
                                  owner:(nullable id)owner argument:(nullable NSString *)argument;
/* Opens any NSMenu under view, or at a point of it: above when there's no
   room below, and always whole on the screen if it fits there. Up, Down,
   Home, End, Return and Escape work it; a click elsewhere or another
   window closes it. Under GNUstep these return at once, on macOS when the
   menu has closed. NO without a window, or an item. */
+ (BOOL)openMenu:(NSMenu *)menu fromView:(NSView *)view;
+ (BOOL)openMenu:(NSMenu *)menu atPoint:(NSPoint)point inView:(NSView *)view;
@end

NS_ASSUME_NONNULL_END
