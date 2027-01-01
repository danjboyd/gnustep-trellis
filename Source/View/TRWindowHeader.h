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
     - unreleased: a window answering -(BOOL)setGSThemeTitlebarHeaderView:
       is offered the whole header as one view for its title bar (a
       header bar, an extended title bar): start group at the left edge,
       slot="center" items centred, end group at the right edge, mirrored
       right to left; the view lays itself out whenever the theme sets
       its frame, starts at its natural size, says -mouseDownCanMoveWindow
       YES and -hasCenterItems (NO: the middle is free for the theme's
       title). YES: no toolbar and no separate search offer; NO: as
       below. nil when the header leaves. The view also answers -items,
       -itemKinds and -itemSlots (visual order), -controlRects and
       -isControlAtPoint: (hit testing), -naturalSize, -minimumSize,
       -centerItemsWidth and -trellisOverflowMenu, and tells the window
       -headerViewNeedsLayout: when its natural size changes. Narrower
       than it needs, it collapses in steps: a header-search="auto" search
       becomes its button, primaries go icon-only, the slot="title"
       item truncates down to 90 pt (its full text the tooltip), then
       into a more button at the end (id tr-header-overflow, item kind
       "overflow") go start- and end-group buttons (last first), a
       start- or end-group view-switcher (checked items; choosing one
       sets selectedSegment and sends its action), and last the search
       button and the primaries (first in the menu). An end-group
       kind="menu" icon="more" hosts the overflow instead: the items go
       at the top of its menu, then a separator. Only the title item and
       center items never leave. -minimumSize is the width with all of
       that done; -compactSize (unreleased) the width after the first two
       steps only, for a theme that caps a title it draws itself;
       -minimumSizeKeepingPrimaries (0.14) the width with all of it
       done except the primaries, which stay in the bar icon-only (a
       theme's minimum window width that keeps the main actions). A
       pack's <kind element="header-field" name="search">-tr-shrink-to:
       130px</kind> (0.14, WIN-03) changes the order: the search field
       shrinks first (never under its own min-width, never wider than
       it is), then the start- and end-group buttons and switchers go
       into the overflow, then the primaries go icon-only, then a center
       search folds to its button, then its button goes into the
       overflow, and only then does the title truncate; the primaries
       still go last. The value is a
       positive number, bare or in px; anything else is ignored, and a
       field whose min-width isn't in px keeps today's order. A
       kind="menu" icon="more" outside the start and title slots is the
       window's main menu and goes outermost, after the primary;
     - slot="center" (unreleased) in the toolbar: between flexible spaces
       after the start group; slot="end": the trailing group;
     - a window answering -(BOOL)setGSThemeTitlebarAccessoryView: is
       offered the search field for its title bar; YES means it took it
       (the search leaves the toolbar), NO keeps it in the toolbar; nil
       when the header leaves;
     - buttons in the header take <kind element="header-button" name=...>
       from the pack on top of their kind: -tr-image-position: above|left|
       only and -tr-bordered: no set up the button (WinUI's AppBarButton:
       icon over label), and its CSS styles it;
     - the subtitle goes to -setSubtitle:, else -setGSThemeSubtitle:.
   Where it went (unreleased): -placement and -searchPresentation say
   what Trellis did with this header, not what an app should do; they
   name no theme. TRWindowHeaderPresentationDidChangeNotification
   follows a change (below). The choice between header bar and toolbar
   is made when the header joins a window and holds until it leaves (a
   live theme change doesn't move it); the search's presentation follows
   the bar's width. Which items a theme's bar takes, or folds, can depend
   on the items themselves: read the state, don't assume it.
   It takes the toolbar away again when the view leaves the window, so a
   swap in place (+replaceBox:...) puts the new document's header up.
   Items keep their outlets, actions, bindings and styles; they're found
   by +[TRLoader viewWithIdentifier:inView:] from the document's root.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/* Where the header is (unreleased). */
typedef NS_ENUM(NSInteger, TRHeaderPlacement) {
  TRHeaderPlacementNone = 0,      /* not in a window */
  TRHeaderPlacementToolbar,       /* in the toolbar it gave the window */
  TRHeaderPlacementTitlebar,      /* the window's theme took it whole (-setGSThemeTitlebarHeaderView: YES) */
  TRHeaderPlacementTitleOnly      /* in a window with no command row: no items, or none left (a
                                     search the title bar's accessory took counts as none left) */
};

@class TRBoxView;

/* How its search is shown (unreleased). */
typedef NS_ENUM(NSInteger, TRHeaderSearchPresentation) {
  TRHeaderSearchAbsent = 0,       /* no search shown: none in the header, the header isn't in a window, or
                                     the toolbar moved the field into its overflow with no searchFieldItem
                                     to open (no entry there opens it) */
  TRHeaderSearchInline,           /* the field, shown in the bar, the toolbar or the title bar's accessory */
  TRHeaderSearchButton,           /* its button, shown (the field opens in a panel under it) */
  TRHeaderSearchOverflow          /* in a more menu: the bar's (its button), or the toolbar's own overflow
                                     (an entry that opens the search panel; needs searchFieldItem).
                                     Read from the toolbar's layout only while its window is
                                     visible: before it's first shown, and while it's hidden
                                     again, a toolbar search reads Inline. */
};

/* Posted (object: the header, no userInfo) once at the end of a run-loop
   turn in which -placement or -searchPresentation ended up different from
   what the last notice reported (the first: from None and Absent). Not
   for states passed through within the turn (a detach and re-attach in
   one turn that ends where it began posts nothing), never from inside a
   layout, an install or an uninstall; reading the properties doesn't
   change what's reported. An observer may read the properties and change
   the window; a change it makes is reported at the next turn. */
extern NSString * const TRWindowHeaderPresentationDidChangeNotification;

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
/* header-search="auto" on a slot="center" search (unreleased): both the
   field and the search button are items; the toolbar shows the field,
   a theme's header bar the field while it fits, else the button. */
@property (nonatomic) BOOL searchAuto;
/* Gives the search field the keyboard, for a Ctrl+K menu item: with a
   search button (header-search="button", or "auto" folded), opens the
   search panel with the field focused; otherwise focuses the field where
   it shows (header bar, toolbar or title bar). Does nothing when the
   field isn't shown (in the toolbar's own overflow, say). */
- (IBAction)showSearch:(nullable id)sender;
/* Whether the search panel is open. */
@property (nonatomic, readonly) BOOL searchShown;
/* Where the header is, and how its search is shown (unreleased): right
   as soon as the header is in a window, before it's first shown; the
   settled state, never a step of a layout. */
@property (nonatomic, readonly) TRHeaderPlacement placement;
@property (nonatomic, readonly) TRHeaderSearchPresentation searchPresentation;
/* Presses the item in the toolbar or title bar whose button has this key
   equivalent; the document's root box asks. */
- (BOOL)tr_performItemKeyEquivalent:(NSEvent *)event;
/* Right to left (dir="rtl" on the header or an ancestor, or an rtl
   language): the bar is mirrored, its leading items on the right and the
   primary on the left. Set before the header goes up. */
@property (nonatomic) BOOL rightToLeft;
/* keep-row="yes" (unreleased): with no items, the row stays where the
   header is a row inside the window (GNUstep's toolbar): an empty bar as
   tall as rowSample, so that what's below doesn't move between pages
   with and without items. Where the theme's title bar takes the header,
   and on Cocoa, it changes nothing. Set before the header goes up. */
@property (nonatomic) BOOL keepsRow;
/* A button as an item would be. It's measured, and never shown. */
@property (nonatomic, strong, nullable) TRBoxView *rowSample;
@end

NS_ASSUME_NONNULL_END
