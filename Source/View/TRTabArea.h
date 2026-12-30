/* TRTabArea.h - tab groups side by side, nested (local prototype on 0.13.7;
   aimanager-next's chat tabs, #14185/#14190, Daniel #14474 step 2).

   A TRTabArea holds one or more groups, each a TRTabView, laid out in
   nested splits: a group can be split to the left, right, top or bottom
   of itself, and a split can hold splits. Tabs move between groups by
   dragging a tab onto another group's strip or onto one of a group's
   edges (which makes a new group there), or by keys. The area owns the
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
   - Divider positions are fractions, kept in the saved layout.

   Saved layout: layoutState is a property list,
     { "version": 1, "root": NODE, "focused": identifier }
     NODE = { "tabs": [identifiers], "selected": identifier }
          | { "split": "row" | "column", "fractions": [numbers], "children": [NODE...] }
   restoreLayoutState: rebuilds the groups from it: identifiers the area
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
@end

@interface TRTabArea : NSView

@property (nonatomic, weak, nullable) id<TRTabAreaDelegate> delegate;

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

/* Into another group, at an index (clamped). NO if either is unknown. */
- (BOOL)moveTabWithIdentifier:(NSString *)identifier toGroupOfTab:(NSString *)other atIndex:(NSUInteger)index;
/* Splits other's group at edge (NSMinXEdge, NSMaxXEdge, NSMinYEdge for
   the top in this flipped view, NSMaxYEdge for the bottom) and moves the
   tab into the new half. Moving a group's only tab beside itself is NO. */
- (BOOL)moveTabWithIdentifier:(NSString *)identifier toNewGroupBeside:(NSString *)other edge:(NSRectEdge)edge;

@property (nonatomic, readonly) NSDictionary<NSString *, id> *layoutState;
- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state;

@end

NS_ASSUME_NONNULL_END
