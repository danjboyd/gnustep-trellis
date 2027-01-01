/* TRTabArea.h - tab groups side by side, nested (local prototype on 0.13.7;
   aimanager-next's chat tabs, #14185/#14190, Daniel #14474 step 2).

   A TRTabArea holds one or more groups, each a TRTabView, laid out in
   nested splits: a group can be split to the left, right, top or bottom
   of itself, and a split can hold splits. Tabs move between groups by
   dragging a tab onto another group's strip or onto one of a group's
   edges (which makes a new group there), to its strip or its middle (a
   tab there), or by keys. The area owns the
   groups; the app owns each tab's view, as with TRTabView, and every view
   stays alive (a chat's draft, selection and scroll) through moves and
   splits.

     TRTabArea *area = [[TRTabArea alloc] initWithFrame: NSZeroRect];
     area.delegate = self;
     [area addTabWithIdentifier: @"c1" title: @"Parser" view: chat1 closable: YES];
     [area moveTabWithIdentifier: @"c1" toNewGroupBeside: @"c2" edge: NSMaxXEdge];
     [box addSubview: area style: @"flex-grow: 1"];

   Rules:
   - A group that loses its last tab goes away and its space goes to its
     neighbour; the area itself keeps one empty group so "+" still works.
   - Identifiers are unique across the whole area.
   - Keys (from inside a group): the shortcut modifier with Option and
     Left/Right/Up/Down moves the selected tab to the neighbouring group in
     that direction (none: nothing happens); with Option and Shift it
     splits the group and moves the tab into the new half.
   - A move or split keeps the moved tab selected in its new group and the
     keyboard in it if the keyboard was in it; other groups keep theirs.
   - Divider positions are fractions, kept in the saved layout; a dragged
     divider stops at minimumGroupSize.
   - While a tab is dragged, the area marks exactly where it would land:
     the new group's frame for an edge, the insertion point on a strip,
     the whole group for its middle.

   Saved layout: layoutState is a property list,
     { "version": 1, "root": NODE, "focused": identifier,
       "stripHidden": [identifiers], "zoomed": identifier }   (the last two since 0.14.2, optional)
     NODE = { "tabs": [identifiers], "selected": identifier }
          | { "split": "row" | "column", "fractions": [numbers], "children": [NODE...] }
   restoreLayoutState: rebuilds the groups from it, each with its saved
   selected tab, so it undoes a change exactly; the keyboard stays put if
   its tab is still selected, else goes to the focused group's selected
   tab (or the window). Identifiers the area
   doesn't have are dropped, tabs it doesn't list go to the first group in
   their order, groups left empty go away. A state it can't read (another
   version, a split with fewer than two children, fractions that don't
   match the children or don't sum to 1 within 0.01, a repeated
   identifier, a value of the wrong type) returns NO and changes nothing.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRTabView.h"

NS_ASSUME_NONNULL_BEGIN

@class TRTabArea;

@protocol TRTabAreaDelegate <NSObject>
@optional
/* As TRTabViewDelegate's, for any group; group is the TRTabView. */
- (BOOL)tabArea:(TRTabArea *)area shouldCloseTabWithIdentifier:(NSString *)identifier;
- (void)tabArea:(TRTabArea *)area didCloseTabWithIdentifier:(NSString *)identifier view:(NSView *)view;
- (void)tabArea:(TRTabArea *)area addTabInGroup:(TRTabView *)group;
/* After any change of order, group or split (once per finished move). */
- (void)tabAreaLayoutDidChange:(TRTabArea *)area;
/* Before a move, split, divider drag, close, remove or restore changes the
   layout (since 0.14.2): read layoutState here for Undo or Back; restore
   it with restoreLayoutState:. Once per change, before any of it. */
- (void)tabAreaLayoutWillChange:(TRTabArea *)area;
/* Whether a tab may go into the group of tab other (nil: a new group of
   its own), by drag, key or code (since 0.14.2). NO: a drag shows no mark
   there and the drop does nothing; a move returns NO. Unasked: yes. */
- (BOOL)tabArea:(TRTabArea *)area shouldMoveTabWithIdentifier:(NSString *)identifier
   toGroupOfTab:(nullable NSString *)other;
/* The app's say on a drop's layout, by drag or -dropTab... (since 0.14.4):
   state is what layoutState would be after it. Return the layout to use
   instead (places with a least size that move their neighbours, or fold
   into one), or nil for state as it is. Asked when the place under the
   pointer changes, for the mark, and once more at the drop, whose answer
   is used: the mark is the result only when both answers are the same. On
   the main thread, during the drag: be quick, open nothing, and leave the
   area alone (a call to it from here is ignored and logged). An answer
   restoreLayoutState: wouldn't take, or without the tab, counts as nil. */
- (nullable NSDictionary<NSString *, id> *)tabArea:(TRTabArea *)area layoutForDrop:(NSDictionary<NSString *, id> *)state;
/* focusedGroup is another one now (since 0.14.4): a click, a key, a move, a
   close or a restore. For a window's title, or menus that act on it. */
- (void)tabArea:(TRTabArea *)area didFocusGroup:(TRTabView *)group;
/* The view at a group's strip end (a "..." menu, an enlarge button), asked
   once per group when it's made, or for every group when the delegate is
   set (since 0.14.2). nil: none. */
- (nullable NSView *)tabArea:(TRTabArea *)area accessoryViewForGroup:(TRTabView *)group;
/* As TRTabViewDelegate's, for a tab in any group (since 0.14.2): the
   selection changed in a group (a click, a key, the menu, code). */
- (void)tabArea:(TRTabArea *)area didSelectTabWithIdentifier:(NSString *)identifier;
- (void)tabArea:(TRTabArea *)area didDoubleClickTabWithIdentifier:(NSString *)identifier;
- (nullable NSMenu *)tabArea:(TRTabArea *)area menuForTabWithIdentifier:(NSString *)identifier;
@end

@interface TRTabArea : NSView

@property (nonatomic, weak, nullable) id<TRTabAreaDelegate> delegate;
/* The smallest a group gets when a divider is dragged (since 0.14.2):
   width in a row, height in a column. Default 120 x 80. */
@property (nonatomic) NSSize minimumGroupSize;

/* Adds to the focused group (the last one that had the keyboard, else the first). */
- (void)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view closable:(BOOL)closable;
- (BOOL)closeTabWithIdentifier:(NSString *)identifier;
- (void)removeTabWithIdentifier:(NSString *)identifier;

/* Every tab, group by group in layout order. */
@property (nonatomic, readonly) NSArray<NSString *> *tabIdentifiers;
/* The groups in layout order (depth first), and the one holding a tab. */
@property (nonatomic, readonly) NSArray<TRTabView *> *groups;
- (nullable TRTabView *)groupForTabWithIdentifier:(NSString *)identifier;
@property (nonatomic, readonly, nullable) TRTabView *focusedGroup;
/* YES: with two groups or more, and the window key, a 2 pt line round the
   focused one (--tr-tab-group-focus, else --tr-accent; since 0.14.4). The
   groups lie 2 pt inside their places then, so the line covers nothing.
   None while one is enlarged, while a drag shows its mark, or while the
   keyboard is in a view outside the area (of two areas, one has the line).
   Default NO. */
@property (nonatomic) BOOL outlinesFocusedGroup;
/* TRTabView's, for every group, those made later too. Since 0.14.5. */
@property (nonatomic) BOOL loneTabFillsStrip;
/* Since 0.14.6. The groups' showsOverflowCount (TRTabView.h). Default NO. */
@property (nonatomic) BOOL showsOverflowCount;

/* Into another group, at an index (clamped). NO if either is unknown. */
- (BOOL)moveTabWithIdentifier:(NSString *)identifier toGroupOfTab:(NSString *)other atIndex:(NSUInteger)index;
/* Splits other's group at edge (NSMinXEdge, NSMaxXEdge, NSMinYEdge for
   the top in this flipped view, NSMaxYEdge for the bottom) and moves the
   tab into the new half. Moving a group's only tab beside itself is NO. */
- (BOOL)moveTabWithIdentifier:(NSString *)identifier toNewGroupBeside:(NSString *)other edge:(NSRectEdge)edge;

/* Since 0.14.2. A new tab straight into the group of tab other (at its
   end), or into a new group on edge of other's group: one will-change and
   one did-change. NO (nothing added) if other isn't here or the
   identifier is taken. */
- (BOOL)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                    closable:(BOOL)closable inGroupOfTab:(NSString *)other;
- (BOOL)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                    closable:(BOOL)closable besideTab:(NSString *)other edge:(NSRectEdge)edge;

/* Since 0.14.2. Per tab, kept through moves, splits and restores:
   TRTabView's appearance and attention, and a strip hidden while the
   tab is alone in its group (a place with no tab; it can't be closed,
   dragged or moved by keys). The strip-hidden set is in layoutState. */
- (void)setAppearance:(nullable TRTabAppearance *)appearance forTabWithIdentifier:(NSString *)identifier;
- (void)setNeedsAttention:(BOOL)flag forTabWithIdentifier:(NSString *)identifier;
- (void)setStripHidden:(BOOL)flag forTabWithIdentifier:(NSString *)identifier;
- (void)setToolTip:(nullable NSString *)toolTip forTabWithIdentifier:(NSString *)identifier;

/* Since 0.14.2. Enlarge: the group of this tab fills the area; the others
   stay alive (views, drafts, scroll) and hidden. nil puts them back.
   Dividers and drops onto hidden groups are off meanwhile; closing the
   zoomed group's last tab ends the zoom. layoutState keeps it ("zoomed",
   a tab of that group). One will-change and one did-change. */
@property (nonatomic, copy, nullable) NSString *zoomedTabIdentifier;

/* Since 0.14.2. A drag that began outside the area (a canvas child, a list
   row), p in window coordinates. identifier is what would be added (or
   moved, if the area has it), for the may-move check. Shows the same mark
   a tab's drag shows; YES if a drop there would be taken. A group whose
   strip is hidden takes a drop on its edges only, not in its middle. */
- (BOOL)showDropOfIdentifier:(NSString *)identifier atWindowPoint:(NSPoint)p;
/* Takes the mark away (the drag was cancelled, or left the area). */
- (void)hideDrop;
/* The drop: into the group, or the new group, the mark showed; a tab the
   area already has is moved there (view and title are then ignored).
   One will-change and one did-change; NO and nothing changes elsewhere. */
- (BOOL)dropTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(nullable NSView *)view
                     closable:(BOOL)closable atWindowPoint:(NSPoint)p;

@property (nonatomic, readonly) NSDictionary<NSString *, id> *layoutState;
- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state;

@end

NS_ASSUME_NONNULL_END
