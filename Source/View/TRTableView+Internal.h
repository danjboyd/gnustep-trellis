/* TRTableView+Internal.h - what <outline> (TROutlineView) takes over from
   <table>: which rows there are, and what's in one.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRTableView.h"
#import "TRVirtualBox.h"

/* A row: its cells, one per column. A click selects it (the labels in it
   pass mouse-downs up). */
@interface TRTableRowView : TRBoxView
{
@public
  __weak TRTableView *table;
  NSMutableArray<NSView *> *cells;   /* each cell's content */
  BOOL selected, focused, multiple;
  int joins;                         /* 1: selected row above, 2: below */
  NSUInteger widthGeneration;        /* the column widths its cells have */
}
@end

/* Which items are sections, where they all have one template (<outline>):
   with position: sticky, those are the headers. */
@protocol TRVirtualSections <NSObject>
- (BOOL)tr_virtualBox:(TRVirtualBox *)box isSectionAtIndex:(NSInteger)i;
@end

@interface TRVirtualBox (TRInternal)
/* The kind's items are section headers (position: sticky). */
- (void)tr_setSticky:(BOOL)sticky forKind:(NSString *)kind;
/* What accessibility calls it: "outline". */
- (void)tr_setCollectionRole:(NSString *)role;
@end

@interface TRTableView (TRInternal) <TRVirtualDataSource>
- (void)tr_setUpWithColumns:(NSArray<TRTableColumn *> *)columns;
/* The items as shown: sorted, or a tree's open rows. */
- (NSArray *)tr_arrange;
- (void)tr_rearrange;
/* These in the sort's order; as they are without one, or when the app sorts. */
- (NSArray *)tr_sorted:(NSArray *)items;
- (TRTableRowView *)tr_makeRow;
- (void)tr_styleRow:(TRTableRowView *)row atIndex:(NSInteger)i;
- (void)tr_restyleVisibleRows;
- (NSInteger)tr_rowOfKey:(id)key;
- (id)tr_keyAtRow:(NSInteger)row;
- (void)tr_select:(NSInteger)row notify:(BOOL)notify;
- (void)tr_focus:(NSInteger)row;
@end
