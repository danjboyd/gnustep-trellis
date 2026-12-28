/* TRPaneSheet.h - a sheet over one pane (since 0.14; aimanager-next,
   Daniel #13430).

   Content shown over one pane of a window (the table beside a header and
   a side panel), not the whole window: the rest of the window stays
   usable. The pane behind stays drawn and up to date, dimmed, and takes
   no clicks, scrolling or keys. The sheet sits inside the pane with the
   pack's insets (--tr-sheet-inset, 24px by default), and fills the pane
   below --tr-sheet-fill-below (640px by default); contentFrame says where.

   It opens from a view (a card: a data-key in the pane) and closes back
   to where that view is by then, or fades when it's gone or off screen,
   through TRViewTransition (240 ms open, 190 ms close; a fade under
   reduced motion, or none when not animated, as on restoring). Its
   content can be replaced sideways (previous/next card, 260 ms).

   Escape, a click on the dimmed part, and -requestClose ask the delegate
   first; it may refuse (unsaved text). Escape in a menu or a completion
   list goes there first, as AppKit routes it. Focus goes into the sheet
   when it opens and back to the view it came from when it closes; while
   it's up, the pane's views take no focus.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRPANESHEET_H
#define TRELLIS_TRPANESHEET_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"
#import "TRTransition.h"

TR_ASSUME_NONNULL_BEGIN

@class TRPaneSheet;

@protocol TRPaneSheetDelegate <NSObject>
@optional
/* Asked before Escape, a click outside or -requestClose closes it. */
- (BOOL)paneSheetShouldClose:(TRPaneSheet *)sheet;
/* After it has closed (and its animation ended). */
- (void)paneSheetDidClose:(TRPaneSheet *)sheet;
/* The view to close back to (a card, wherever it is now); nil fades. */
- (nullable NSView *)paneSheetViewToCloseTo:(TRPaneSheet *)sheet;
@end

@interface TRPaneSheet : NSView <TRUnmanagedSubview>

- (instancetype)initWithContent:(NSView *)content;
@property (nonatomic, readonly) NSView *content;
@property (nonatomic, weak, nullable) id<TRPaneSheetDelegate> delegate;

/* Shows it over `pane`, from `from` (nil: a fade). */
- (void)showOverView:(NSView *)pane fromView:(nullable NSView *)from animated:(BOOL)animated;
/* Asks the delegate, then closes; NO if refused or not shown. */
- (BOOL)requestClose;
/* Closes without asking. */
- (void)closeAnimated:(BOOL)animated;
/* New content in the same place, sliding in forward or back. */
- (void)replaceContent:(NSView *)content forward:(BOOL)forward animated:(BOOL)animated;

@property (nonatomic, readonly, getter=isShown) BOOL shown;
@property (nonatomic, readonly, weak, nullable) NSView *pane;
/* The content's final rectangle, in the pane's coordinates. */
@property (nonatomic, readonly) NSRect contentFrame;

/* The sheet up over a pane, if any. */
+ (nullable TRPaneSheet *)sheetOverView:(NSView *)pane;

@end

TR_ASSUME_NONNULL_END

#endif
