/* TRWindowHeader.h - what <window-header> creates (since 0.13; roles,
   docs/design-roles.md).

   <window-header title="Inbox" subtitle="3 unread">
     <button kind="primary" icon="plus" action="compose:">New</button>
     <button kind="secondary" icon="search" action="find:">Find</button>
     <field kind="search" placeholder="Search"/>
   </window-header>

   It takes no space where it's written. When the document's view joins a
   window, the header sets the window's title (and subtitle, where the
   window has -setSubtitle:) and gives it a toolbar with the items, placed
   by kind in the order the active theme's role pack gives
   (TRRolePack.headerOrder; markup order only orders items of one kind).
   Themes can read and host it:
     - toolbar item identifiers are TRHeader.<kind>.<header>.<index>, so a
       theme can draw each kind its own way;
     - a window answering -(BOOL)setGSThemeTitlebarAccessoryView: is
       offered the search field for its title bar; YES means it took it
       (the search leaves the toolbar), NO keeps it in the toolbar; nil
       when the header leaves;
     - buttons in the header take <kind element="header-button" name=...>
       from the pack on top of their kind: -tr-image-position: above|left|
       only and -tr-bordered: no set up the button (WinUI's AppBarButton:
       icon over label), and its CSS styles it;
     - the subtitle goes to -setSubtitle:, else -setGSThemeSubtitle:.
   It takes the toolbar away again when the view leaves the window, so a
   swap in place (+replaceBox:...) puts the new document's header up.
   Items keep their outlets, actions, bindings and styles; they're found
   by +[TRLoader viewWithIdentifier:inView:] from the document's root.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/* A toolbar item that leaves its button alone when validation doesn't
   change it. NSToolbar validates its items after every event, and
   GNUstep gui 0.32.0's -[NSControl setEnabled:] repaints even when the
   state is the same: the toolbar strip plus a scrolled strip join into one
   dirty rectangle, nearly the whole window on each wheel step. The
   window-header's toolbar uses it; an app's own NSToolbar can too (since
   0.14). */
@interface TRToolbarItem : NSToolbarItem
@end

/* A toolbar that doesn't validate its spaces and separators: gui 0.32.0
   validates a flexible space after every event, and with no target it
   is set disabled again and its button repaints. The window-header's
   toolbar is one; an app's own toolbar can be too (since 0.14). */
@interface TRToolbar : NSToolbar
@end

@interface TRWindowHeader : NSView
/* Setting them while the header is up changes the window's (an app that
   retitles as the user types sets them from code). */
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *subtitle;
/* The items as built (each wrapped in a box), in markup order. */
@property (nonatomic, readonly) NSArray<NSView *> *items;
/* Their kinds: primary, secondary, destructive, close, undo or search. */
@property (nonatomic, readonly) NSArray<NSString *> *itemKinds;
/* The toolbar it put on its window, while it's there. */
@property (nonatomic, readonly, nullable) NSToolbar *toolbar;
- (void)addItem:(NSView *)item kind:(NSString *)kind;
/* slot "end": placed at the order's "end" (the trailing group), whatever
   its kind. */
- (void)addItem:(NSView *)item kind:(NSString *)kind slot:(nullable NSString *)slot;
/* header-title-placement="header": the item showing the title and
   subtitle (#tr-header-title, #tr-header-subtitle); the window's title is
   then the app's. -setTitle: and -setSubtitle: update its labels. */
@property (nonatomic, strong, nullable) NSView *titleItem;
/* header-search="button": the search field's box, shown in a panel under
   the search button instead of in the header. */
@property (nonatomic, strong, nullable) NSView *searchFieldItem;
/* Opens the search panel (header-search="button"), the field focused; a
   no-op otherwise beyond focusing the field. For a Ctrl+K menu item. */
- (IBAction)showSearch:(nullable id)sender;
/* Whether the search panel is open. */
@property (nonatomic, readonly) BOOL searchShown;
/* Presses the native toolbar item (header-items="native") whose button
   has this key equivalent; the document's root box asks. */
- (BOOL)tr_performNativeKeyEquivalent:(NSEvent *)event;
@end

NS_ASSUME_NONNULL_END
