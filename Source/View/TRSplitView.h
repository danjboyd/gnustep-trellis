/* TRSplitView.h - resizable panes with draggable dividers (<split>).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

/* An NSSplitView whose panes are sized from their CSS: along the split's
 * direction, a pane's `width` (or `height`) is its starting size, its
 * `min-`/`max-` sizes limit dragging and resizing, and `flex-grow` says
 * which panes take the extra space when the split grows or shrinks (the
 * last pane when none says). The split sets each pane's frame; a pane
 * that is a TRBoxView lays out its own content.
 *
 * The divider positions can be kept: `autosave="name"` (or the autosave
 * property) stores the pane sizes in the user defaults after each drag
 * and restores them when the split first gets a size. -dividerPositions
 * and -setDividerPositions: read and set them in code.
 */
#ifndef TRELLIS_TRSPLITVIEW_H
#define TRELLIS_TRSPLITVIEW_H

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRViewMeasure.h"

TR_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRSplitDirection) {
  TRSplitDirectionRow = 0,     /* panes side by side, vertical dividers */
  TRSplitDirectionColumn       /* panes stacked, horizontal dividers */
};

TR_MAIN_THREAD
@interface TRSplitView : NSSplitView <TRKeyViewProvider, TRSizeForWidth, NSSplitViewDelegate>

- (instancetype)initWithDirection:(TRSplitDirection)direction;
@property (nonatomic, readonly) TRSplitDirection direction;

/* Adds a pane at the end. */
- (void)addPane:(NSView *)pane;
/* All the panes, hidden ones included. */
@property (nonatomic, readonly) NSArray<NSView *> *panes;

/* Hiding a pane (markup: hidden on a pane) takes it and its divider out;
   the other panes take its space. Shown again, it comes back in its
   place at the size it had, taken from the others. Focus inside a pane
   being hidden moves to the next view. Divider positions count only the
   panes shown; autosave keeps every pane's size, hidden ones too.
   A pane is out while either half says so: this API's (and markup
   hidden=) state, or display: none in the pane's own resolved style (a
   rule or container query). Style wins: -setHidden:NO can't show a pane
   whose style says display: none; change the style instead.
   Container queries in a pane test the nearest container outside the
   split; when the split isn't in a TRBoxView, the split itself is the
   container (its width). */
- (void)setHidden:(BOOL)hidden forPane:(NSView *)pane;
/* The pane folds away while the split is shorter than length along its
   direction (markup: collapse-below= with kind=; since 0.13), and comes
   back when it's longer, unless hidden otherwise. 0: never. */
- (void)setCollapseBelow:(CGFloat)length forPane:(NSView *)pane;
/* The pane folds away while the split is too short for it plus what the
   other panes need: a pane that doesn't fold needs its min size, or 360
   points without one; a split nested in it (same direction) needs what
   its own panes do, so an outer sidebar folds before an inner inspector
   (markup: collapse-below="auto"; since 0.13.1). The app shows a way
   back (a sidebar button) while -isPaneHidden: says it's folded. */
- (void)setCollapsesWhenNarrowForPane:(NSView *)pane;

/* A pane folded away by collapse-below= can be shown over the content
   (since 0.13.1), as AdwOverlaySplitView and NavigationSplitView do: a
   sidebar slides over at its own width; an inspector too, or, wider than
   most of the split, instead of the content with a back button. Esc, a
   click back in the window, the back button, picking a <nav-item> in it,
   or room to show it again puts it back. <fold-button split="id"> is the
   header button for this: shown only while a pane is folded.
   Side by side it slides in from its edge (200 ms; at once under reduced
   motion; since 0.14).
   TRSplitViewFoldDidChangeNotification (object: the split) comes when a
   pane folds or unfolds, and when the overlay opens or closes. */
TR_EXTERN NSString *const TRSplitViewFoldDidChangeNotification;
- (nullable NSView *)foldedPane;
- (BOOL)isFoldedPaneShown;
- (void)showFoldedPane;
- (void)hideFoldedPane;
- (void)toggleFoldedPane:(nullable id)sender;
/* YES when the folded pane is the last (an inspector, not a sidebar). */
- (BOOL)foldedPaneIsAtEnd;
/* collapsed="overlay" (since 0.14): -setHidden:NO on a pane folded away by
   collapse-below shows it over the content (-showFoldedPane) instead of
   doing nothing until there's room, so the content's frame doesn't change
   (a canvas's camera doesn't jump); -setHidden:YES puts it back. With
   room, the pane docks as before. Default NO ("hide"). */
@property (nonatomic) BOOL unhidingShowsFoldedPane;
- (BOOL)isPaneHidden:(NSView *)pane;

/* Sizing along the split's direction. NAN (initial) or 0/CGFLOAT_MAX
   (min/max) mean unset. */
- (void)setInitialSize:(CGFloat)size forPane:(NSView *)pane;
- (void)setMinimumSize:(CGFloat)min maximumSize:(CGFloat)max forPane:(NSView *)pane;
- (void)setGrowWeight:(CGFloat)weight forPane:(NSView *)pane;
/* Reads width/height, min-, max- and flex-grow from a pane's style
   declarations (the loader does this for <split> children). */
- (void)setSizingFromStyle:(TRStyle *)style forPane:(NSView *)pane;

/* Divider positions: the offset of each divider from the split's leading
   (row) or top (column) edge, one fewer than the panes shown. Setting them
   clamps to the panes' limits and saves them under autosave. */
@property (nonatomic, copy) NSArray<NSNumber *> *dividerPositions;

/* User-defaults key suffix for the pane sizes; nil: not kept. Stored as
   "TRSplitView Panes <name>" (an array of pane sizes). Markup: autosave=. */
@property (nonatomic, copy, nullable) NSString *paneSizesAutosaveName;
@property (nonatomic, copy, nullable) NSString *autosave
    TR_DEPRECATED("Use paneSizesAutosaveName (NSSplitView's autosaveName stores something else)");

/* Keyboard: the split is a Tab stop after its first pane (on macOS only
   with full keyboard access, like buttons). Left/Right (Up/Down when
   stacked) move a divider 10pt, 1pt with Option; Home and End move it to
   its limits; [ and ] pick the divider when there are several. */

/* -tr-divider-color and -tr-divider-active-color in the split's style
   (since 0.23; GNUstep only so far, docs/agents.md): the dividers' line,
   and the one being dragged or moved with the keyboard. */

/* NO: the dividers can't be dragged or moved with the keyboard (markup:
   disabled on the split, which also disables the controls in its panes;
   TRSetEnabled does both). */
@property (nonatomic, getter=isEnabled) BOOL enabled;

/* Sent to target after the user drags a divider or moves one with the
   keyboard (the positions are already saved). */
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;

@end

/* <fold-button split="id"> (since 0.13.1): a flat sidebar button shown
   only while the split with that id has a pane folded away; a click
   shows the pane over the content, or puts it back. */
@interface TRFoldButton : NSButton
@property (nonatomic, copy, nullable) NSString *splitIdentifier;
@property (nonatomic, readonly, nullable) TRSplitView *split;
@end


TR_ASSUME_NONNULL_END

#endif
