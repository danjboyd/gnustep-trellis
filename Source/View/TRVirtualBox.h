/* TRVirtualBox.h - a scroll view that builds views only for the items
   on screen (virtualized lists and grids).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRVIRTUALBOX_H
#define TRELLIS_TRVIRTUALBOX_H

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualLayout.h"

TR_ASSUME_NONNULL_BEGIN

@class TRVirtualBox, TRMarkupDocument, TRMarkupElement;

/* The app's data. The box keeps no copy of it: it asks for the count,
   and fills a view (fresh or reused) whenever an item comes on screen. */
@protocol TRVirtualDataSource <NSObject>
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box;
/* Fill a view made from the item's template. A reused view still holds
   the last item's content: set everything the template shows. */
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index;
@optional
/* The template (or factory kind) of an item; default: defaultTemplate.
   Asked for every index when rows are rebuilt, so keep it cheap. */
- (nullable NSString *)virtualBox:(TRVirtualBox *)box templateForItemAtIndex:(NSInteger)index;
/* A better estimate than estimatedSize for an item never measured. */
- (CGFloat)virtualBox:(TRVirtualBox *)box estimatedSizeAtIndex:(NSInteger)index;
/* The item's identity (since 0.13.4), e.g. its id: with keys, -reloadData
   keeps what belongs to an item with the item, wherever it moved (a
   sort, a refresh from the hub): its view, the keyboard focus in it, the
   scroll position anchored to it, and its measured height. Asked for every
   index on a reload, so keep it cheap. Keys are compared with -isEqual:.
   (Inside -performBatchUpdates:, -reloadData is still by index.) */
- (nullable id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)index;
/* What the bind-*= in the item's template read and write (since 0.23), as
   with items=: the row is bound to it before
   -virtualBox:configureView:atIndex:, which sets the rest. A change made
   in code to an item on show needs -reloadItemsAtIndexes:. */
- (nullable id)virtualBox:(TRVirtualBox *)box objectForItemAtIndex:(NSInteger)index;
/* With selection=, whether the item's row can be selected (since 0.23);
   default: YES, unless the template disables it, or its bind-enabled= does
   for the item's object. Asked for rows that
   aren't built too, so it has to agree with a row that
   -virtualBox:configureView:atIndex: disables. */
- (BOOL)virtualBox:(TRVirtualBox *)box canSelectItemAtIndex:(NSInteger)index;
@end

typedef NS_ENUM(NSInteger, TRVirtualScrollPosition) {
  TRVirtualScrollPositionNearest = 0,   /* the least scrolling that shows it */
  TRVirtualScrollPositionTop,
  TRVirtualScrollPositionCenter,
  TRVirtualScrollPositionBottom,
  /* The names before 0.12 (Swift couldn't shorten them). */
  TRVirtualScrollNearest TR_DEPRECATED("Use TRVirtualScrollPositionNearest") = TRVirtualScrollPositionNearest,
  TRVirtualScrollTop TR_DEPRECATED("Use TRVirtualScrollPositionTop") = TRVirtualScrollPositionTop,
  TRVirtualScrollCenter TR_DEPRECATED("Use TRVirtualScrollPositionCenter") = TRVirtualScrollPositionCenter,
  TRVirtualScrollBottom TR_DEPRECATED("Use TRVirtualScrollPositionBottom") = TRVirtualScrollPositionBottom
};

/* Markup: <virtual layout="list|grid" template="row" estimated-size="44"
   overscan="1"> with <template id="..."> children. The element's style
   (padding, gap, grid-template-columns) lays out the items; a template
   whose root has grid-column: 1 / -1 takes a whole row (group headers).
   See docs/design-virtualization.md.

   - Only items in the viewport plus `overscan` viewports above and below
     have views. A view that leaves that range goes to a pool per template
     and is reused; the item holding keyboard focus is never recycled, nor
     one under a held mouse button (since 0.23).
   - Items are measured when they come on screen: a template's box is laid
     out at its slot width, and the height replaces the estimate. Scroll
     anchoring keeps the item at the top of the viewport still while sizes
     above it change or items are inserted or removed (at the very top,
     the view stays at the top).
   - Keyboard: on-screen items join the window's key-view loop in index
     order. Tab past the last one (or Shift-Tab before the first) scrolls
     the next item in and focuses it.
   - Accessibility: the box has role "list" or "grid" with the full item
     count (and column count); each item view records its index, row and
     column (TRAccessibilityPosition). On Cocoa these are NSAccessibility
     attributes too. */
TR_MAIN_THREAD
@interface TRVirtualBox : NSScrollView <TRKeyViewProvider>

- (instancetype)initWithMode:(TRVirtualMode)mode;
@property (nonatomic, readonly) TRVirtualMode mode;
/* A list that runs and scrolls from left to right (since 0.21; markup:
   axis="horizontal"), item 0 at the left in a right-to-left app too.
   Items are as tall as the box and as wide as they measure;
   estimatedSize is a width. TRVirtualScrollPositionTop is the left edge,
   ...Bottom the right. No section headers. A grid (since 0.23) has the
   rows of grid-template-rows, and fills a column from the top before the
   next. The keys nothing in an item takes scroll it (Left, Right, Page Up, Page Down,
   Home, End); a wheel turned up or down is left to what's around it. */
@property (nonatomic) BOOL scrollsHorizontally;
/* The window engine (read its results; don't change its items directly). */
@property (nonatomic, readonly) TRVirtualLayout *virtualLayout;

@property (nonatomic, weak, nullable) id<TRVirtualDataSource> dataSource;

/* padding, row-gap / column-gap / gap, grid-template-columns. */
- (BOOL)setContainerDeclarations:(NSString *)declarations error:(NSError **)error;
@property (nonatomic) CGFloat estimatedSize;            /* default 44 */
@property (nonatomic) CGFloat overscan;                 /* viewports, default 1 */
/* No rows are made or measured while the list has no width or height; an
   item scrolled to before that shows once it has (since 0.23). YES: nor
   before it's in a window the first time (markup: wait-for-window="yes"). */
@property (nonatomic) BOOL waitsForWindow;
/* The row at the top of what shows keeps its place when rows come, go or
   change size above it. At the very top it doesn't: new first rows show.
   YES (since 0.23; markup: keep-place="always"): there too, so older
   messages can load above the one being read. */
@property (nonatomic) BOOL keepsPlaceAtTop;
/* A chat's scrolling (since 0.23; markup: follow="end"), as
   TRScrollBox.followsEnd: it opens at its end and stays there as rows
   come or grow and the list is resized. A scroll by the user or the app
   that ends more than 24 points from the end stops it; one that comes
   back starts it again. TRScrollBoxFollowingDidChangeNotification, with
   the list as its object, says when atEnd changes. */
@property (nonatomic) BOOL followsEnd;
/* While followsEnd: following. Otherwise: within 24 points of the end. */
@property (nonatomic, readonly) BOOL atEnd;
/* To the end now (no animation), following again when followsEnd. */
- (void)scrollToEnd;
@property (nonatomic, copy, nullable) NSString *defaultTemplate;

/* Where item views come from: a <template id="..."> of a document (the
   kind is the template id), or a block. */
- (BOOL)registerTemplate:(NSString *)templateId ofDocument:(TRMarkupDocument *)document
                   error:(NSError **)error;
- (void)registerTemplateElement:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)document;
- (void)registerViewFactory:(NSView *(^)(void))factory forKind:(NSString *)kind;

/* Changes are reported, never diffed. With item keys (above),
   -reloadData follows each item by its key. */
- (void)reloadData;
/* With item keys: the index of the item with this key, or NSNotFound. */
- (NSInteger)indexOfItemWithKey:(id)key;
- (void)insertItemsAtIndexes:(NSIndexSet *)indexes;
- (void)removeItemsAtIndexes:(NSIndexSet *)indexes;
- (void)moveItemAtIndex:(NSInteger)from toIndex:(NSInteger)to;
/* Content changed: configure the on-screen ones again and remeasure. */
- (void)reloadItemsAtIndexes:(NSIndexSet *)indexes;
/* Several of the changes above as one (since 0.12): the scroll anchor is
   taken before the first and the views are realized, measured and placed
   once, when the block returns, instead of after each change. Nests. */
- (void)performBatchUpdates:(void (NS_NOESCAPE ^)(void))updates;

- (void)scrollToItemAtIndex:(NSInteger)index position:(TRVirtualScrollPosition)position;
/* Scrolls the item in and makes its first (or last) key view first
   responder. NO if it has none. */
- (BOOL)focusFirstKeyViewOfItemAtIndex:(NSInteger)index;
- (BOOL)focusLastKeyViewOfItemAtIndex:(NSInteger)index;
- (BOOL)focusItemAtIndex:(NSInteger)index last:(BOOL)last
    TR_DEPRECATED("Use -focusFirstKeyViewOfItemAtIndex: or -focusLastKeyViewOfItemAtIndex:");

/* Realized views (on screen plus overscan, plus the focused item). */
- (nullable NSView *)viewForItemAtIndex:(NSInteger)index;   /* nil if not realized */
/* The item whose view is or contains `view`; NSNotFound if none. */
- (NSInteger)indexOfItemView:(NSView *)view;
@property (nonatomic, readonly) NSIndexSet *realizedIndexes;
@property (nonatomic, readonly) NSUInteger pooledViewCount;
/* The views of the visible items, in index order (for tools). */
@property (nonatomic, readonly) NSArray<NSView *> *visibleItemViews;
/* Items at least partly in the viewport. */
@property (nonatomic, readonly) NSRange visibleRange;

/* Bring the views up to date now (normally done on scroll and resize). */
- (void)updateVirtualContent;

@end

TR_ASSUME_NONNULL_END

#endif
