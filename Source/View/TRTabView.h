/* TRTabView.h - tabs inside a view: a strip and the selected tab's view
   (local prototype on 0.13.7; aimanager-next's chat tabs, #14185/#14190).

   A row of tabs above a content area. Each tab holds a view the app
   gives it; the selected one shows, the others are hidden but kept in
   place, so a text view keeps its text, selection and scroll position
   across switches. Code API only (no markup element yet): put it in a
   document with -[TRBoxView addSubview:style:].

     TRTabView *tabs = [[TRTabView alloc] initWithFrame: NSZeroRect];
     tabs.delegate = self;
     [tabs addTabWithIdentifier: @"c1" title: @"Parser" view: chatView1 closable: YES];
     [box addSubview: tabs style: @"flex-grow: 1"];

   The strip:
   - Tabs are as wide as their titles, between minimumTabWidth and
     maximumTabWidth, shrinking toward the minimum when space is short.
     When even that doesn't fit, the tabs that don't go to an overflow
     button ("..."), whose menu lists every tab; the selected tab always
     shows in the strip.
   - showsAddButton adds a "+" at the end, which asks the delegate
     (-tabViewAddTab:).
   - A closable tab shows a close button when it's selected, when the
     pointer is over it, and on any tab wide enough for it. Closing asks
     the delegate first (-tabView:shouldCloseTabWithIdentifier:); a NO
     leaves everything as it was. Closing an inactive tab doesn't change
     the selection or move the keyboard.
   - Keyboard: the strip is one Tab stop. Left and Right select the
     previous and next tab (mirrored right to left), Home and End the
     ends; Delete or Backspace closes the selected tab if it's closable.
     The default shortcut modifier (Command, Ctrl on GNUstep) with
     PageUp/PageDown selects the previous or next tab from anywhere
     inside the view.
   - Reordering (allowsReordering, default YES): drag a tab along the
     strip (Escape while dragging puts it back), Shift with Left/Right in
     the strip (mirrored right to left) or Shift with Home/End, or the
     shortcut modifier with Shift and PageUp/PageDown from anywhere inside.
     A move keeps the selection, the keyboard and every view as they were;
     the delegate hears of it once, when it's done.
   - Saved layout: layoutState is a property list (the order and the
     selected tab) an app can keep; restoreLayoutState: puts it back,
     ignoring tabs it doesn't have and keeping new tabs after the listed
     ones. A state it can't read changes nothing and returns NO.
   - Focus: each tab remembers what had the keyboard inside it; a click
     on a tab gives the keyboard back to that, else to the tab view's
     first key view. Keyboard selection in the strip keeps the keyboard
     in the strip. A keyboard left in a view that closes moves to the
     newly selected tab, else to the strip, else to the window.
   - Colours are Trellis's tokens (--tr-text, --tr-muted, --tr-accent,
     --tr-border, --tr-hover-fill, --tr-pressed-fill), so the strip
     follows the theme and its light or dark appearance.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"

NS_ASSUME_NONNULL_BEGIN

@class TRTabView;

/* A theme that draws tabs (since 0.14.2; GNUstep; cromatic-theme). With
   --tr-tab-theme-style: NAME in the active pack, a GSTheme answering this
   is asked to draw each tab's background: frame is the whole tab, from
   the strip's top to its bottom edge (the strip is flipped); state has
   "selected", "hover", "attention", "first", "last" (NSNumber BOOLs) and
   "tint" (NSColor, absent when the tab has none). YES: Trellis skips its
   fill, tint line, selection indicator and the strip's hairline under
   the selected tab, and draws the title, badge, count, icon, close button
   and attention dot over it (the dot with a 1.5 pt ring in the text
   colour). NO, or no method: the flat drawing. */
@protocol TRThemeTab
- (BOOL)drawTrellisTabStyle:(NSString *)style frame:(NSRect)frame
                      state:(NSDictionary *)state view:(NSView *)view;
@end

@protocol TRTabViewDelegate <NSObject>
@optional
/* After the selection changes (a click, a key, the overflow menu, code,
   or a close that selected a neighbour). */
- (void)tabView:(TRTabView *)tabView didSelectTabWithIdentifier:(NSString *)identifier;
/* Before a tab closes (its close button, Delete, -closeTabWithIdentifier:).
   NO keeps it, and nothing changes. Not asked by -removeTabWithIdentifier:. */
- (BOOL)tabView:(TRTabView *)tabView shouldCloseTabWithIdentifier:(NSString *)identifier;
/* After a tab closed; its view is out of the tab view. */
- (void)tabView:(TRTabView *)tabView didCloseTabWithIdentifier:(NSString *)identifier view:(NSView *)view;
/* The "+" button. The delegate adds the tab (and usually selects it). */
- (void)tabViewAddTab:(TRTabView *)tabView;
/* After a tab moved (a drag that ended somewhere new, a key, or
   -moveTabWithIdentifier:toIndex:): its new index. Not sent for a drag
   Escape cancelled, or one that ended where it began. */
- (void)tabView:(TRTabView *)tabView didMoveTabWithIdentifier:(NSString *)identifier toIndex:(NSUInteger)index;
/* Since 0.14.2. Before a move changes the order (a key, code, or a drag at
   the moment the tab first leaves its place): once per move. A drag that
   then ends where it began, or that Escape cancels or that leaves the
   strip, ends with -tabView:didCancelMoveTabWithIdentifier: instead of
   -tabView:didMoveTabWithIdentifier:toIndex:, so every will is followed
   by exactly one of the two, and didMove still means the order changed. */
- (void)tabView:(TRTabView *)tabView willMoveTabWithIdentifier:(NSString *)identifier;
/* Since 0.14.2. A move announced by willMove didn't happen: the order is
   as before. */
- (void)tabView:(TRTabView *)tabView didCancelMoveTabWithIdentifier:(NSString *)identifier;
/* Since 0.14.2. A double click on a tab (not its close button). */
- (void)tabView:(TRTabView *)tabView didDoubleClickTabWithIdentifier:(NSString *)identifier;
/* Since 0.14.2. The menu for a right click (Ctrl-click on macOS) on a tab;
   nil: none. The selection doesn't change. */
- (nullable NSMenu *)tabView:(TRTabView *)tabView menuForTabWithIdentifier:(NSString *)identifier;
@end

/* How one tab looks beyond its title (since 0.14.2). Colours are token
   names ("--card-blue" or "--tr-accent"), so the role pack decides; a name
   the pack doesn't define draws nothing. A fallback after a comma is used
   where the pack lacks the token: "--tr-state-info, #1c71d8". */
@interface TRTabAppearance : NSObject <NSCopying>
/* The selected tab is filled with it; the others get a 2 pt line on top. */
@property (nonatomic, copy, nullable) NSString *tint;
/* A short text before the title (a card's number), on the tint or the
   muted fill. */
@property (nonatomic, copy, nullable) NSString *leadingBadge;
/* A count after the title; 0 shows none. */
@property (nonatomic) NSInteger trailingCount;
/* A Trellis icon name after the title ("pencil", "flag"). */
@property (nonatomic, copy, nullable) NSString *trailingIcon;
/* The text colour on the tint (since 0.14.2): the selected tab's title,
   badge, close button and icon, and an unselected tab's badge. nil: the
   selected text colour. */
@property (nonatomic, copy, nullable) NSString *tintText;
/* The count's fill and text ("--tr-state-error"); nil: a quiet fill in the
   text colour. */
@property (nonatomic, copy, nullable) NSString *countTint;
@property (nonatomic, copy, nullable) NSString *countText;
@end

@interface TRTabView : NSView <TRSizeForWidth>

@property (nonatomic, weak, nullable) id<TRTabViewDelegate> delegate;

/* Tabs, in order. */
@property (nonatomic, readonly) NSArray<NSString *> *tabIdentifiers;
- (void)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view closable:(BOOL)closable;
/* index clamped to the tabs' count. A repeated identifier is ignored. */
- (void)insertTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                       closable:(BOOL)closable atIndex:(NSUInteger)index;
/* Removes it without asking the delegate. Its view leaves the tab view. */
- (void)removeTabWithIdentifier:(NSString *)identifier;
/* As the close button does: asks the delegate. YES if it closed. */
- (BOOL)closeTabWithIdentifier:(NSString *)identifier;

/* index clamped to the last index. Keeps the selection, the keyboard
   and every view; tells the delegate if the tab moved. */
- (void)moveTabWithIdentifier:(NSString *)identifier toIndex:(NSUInteger)index;
@property (nonatomic) BOOL allowsReordering;           /* default YES; drag and keys */

/* { "version": 1, "order": [identifiers], "selected": identifier } (no
   "selected" when there are no tabs). A property list: keep it in the
   app's defaults or document. */
@property (nonatomic, readonly) NSDictionary<NSString *, id> *layoutState;
/* Puts a saved order and selection back. Identifiers this view doesn't
   have are ignored; its tabs the state doesn't list keep their order,
   after the listed ones; a "selected" it doesn't have keeps the current
   selection. NO, changing nothing, for anything else: not a dictionary,
   another version, an order that isn't a list of distinct strings, or a
   "selected" that isn't a string. Restoring selects as code does (the
   keyboard stays where it is unless it was in the old tab). */
- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state;

- (nullable NSString *)titleForTabWithIdentifier:(NSString *)identifier;
- (void)setTitle:(NSString *)title forTabWithIdentifier:(NSString *)identifier;
- (nullable NSView *)viewForTabWithIdentifier:(NSString *)identifier;

/* nil when there are no tabs. The first tab added is selected. */
@property (nonatomic, readonly, nullable) NSString *selectedIdentifier;
- (void)selectTabWithIdentifier:(NSString *)identifier;

@property (nonatomic) BOOL showsAddButton;             /* default NO */
@property (nonatomic) CGFloat minimumTabWidth;         /* default 96 */
@property (nonatomic) CGFloat maximumTabWidth;         /* default 200 */

/* The strip as laid out now: which tabs it shows (the rest are in the
   overflow menu), and the rects of a tab, its close button and the
   buttons, in this view's coordinates (NSZeroRect when not shown). */
@property (nonatomic, readonly) NSArray<NSString *> *shownTabIdentifiers;
@property (nonatomic, readonly) NSArray<NSString *> *overflowTabIdentifiers;
- (NSRect)rectForTabWithIdentifier:(NSString *)identifier;
- (NSRect)closeButtonRectForTabWithIdentifier:(NSString *)identifier;
@property (nonatomic, readonly) NSRect addButtonRect;
@property (nonatomic, readonly) NSRect overflowButtonRect;
/* The overflow button's menu: every tab, the selected one checked;
   choosing one selects it. nil when nothing overflows. */
- (nullable NSMenu *)overflowMenu;

/* The strip (the Tab stop) and the area the selected view fills. */
/* Since 0.14.2. Attention: a dot before the title in --tr-tab-attention
   until the tab is selected or it's set to NO. */
- (void)setNeedsAttention:(BOOL)flag forTabWithIdentifier:(NSString *)identifier;
- (BOOL)needsAttentionForTabWithIdentifier:(NSString *)identifier;
- (void)setAppearance:(nullable TRTabAppearance *)appearance forTabWithIdentifier:(NSString *)identifier;
- (nullable TRTabAppearance *)appearanceForTabWithIdentifier:(NSString *)identifier;
/* A tab alone in its view can hide the strip (a place with no tab, such
   as a table). While it's the only tab, the strip takes no room; when
   another joins, the strip shows. That tab can't be closed (by click,
   key or -closeTabWithIdentifier:) or dragged. */
- (void)setStripHidden:(BOOL)flag forTabWithIdentifier:(NSString *)identifier;
- (BOOL)stripHiddenForTabWithIdentifier:(NSString *)identifier;
/* Since 0.14.2. A tab's tooltip (nil: none). A middle click on a tab
   closes it as its close button does. */
- (void)setToolTip:(nullable NSString *)toolTip forTabWithIdentifier:(NSString *)identifier;
- (nullable NSString *)toolTipForTabWithIdentifier:(NSString *)identifier;
/* YES while the strip takes no room (see above). */
@property (nonatomic, readonly) BOOL stripCollapsed;
/* The app's view at the strip's trailing end (a "..." or enlarge button);
   the strip keeps its width for it, the overflow button sits before it. */
@property (nonatomic, strong, nullable) NSView *accessoryView;
/* Since 0.14.5. YES: a tab that's alone is the whole strip, a title bar in
   its tint, with its close button last and the end view before it. A
   second tab makes it a tab again. The end view then stands on the tint:
   give its text and icons the tab's tintText. A theme that draws tabs
   gets `alone` in the state, and the strip as the frame. Default NO. */
@property (nonatomic) BOOL loneTabFillsStrip;
/* Since 0.14.6. YES: the overflow button reads "3 more", the number of
   tabs that aren't shown, in place of the three dots. Where one tab at its
   least width and the words don't both fit, it's the dots again. The words
   are "%lu more" and "%lu more tabs" in Trellis's strings. Default NO. */
@property (nonatomic) BOOL showsOverflowCount;
/* What the overflow button reads; nil while it's the dots or not there. */
@property (nonatomic, readonly, nullable) NSString *overflowTitle;

@property (nonatomic, readonly) NSView *tabStrip;
@property (nonatomic, readonly) NSView *contentView;
/* The strip's height: --tr-tab-height if the pack sets it, else the
   control height; 0 while stripCollapsed. */
@property (nonatomic, readonly) CGFloat stripHeight;

@end

NS_ASSUME_NONNULL_END
