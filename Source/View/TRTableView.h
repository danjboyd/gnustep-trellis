/* TRTableView.h - <table> (since 0.13.4): a sortable table of items, one
   row per item, built on TRVirtualBox (only the rows on screen have
   views). docs/design-table.md; phase 2: columns, widths, sorting and
   single selection.

     <table id="projects" items="projects" key="id" selection="single"
            sort="name" action="openProject:" selection-action="picked:">
       <table-column id="name" title="Project" width="flex" sort-key="name">
         <template><row><label bind="name"/></row></template>
       </table-column>
       <table-column id="kind" title="Kind" width="110" sort-key="kind" bind="kind"/>
     </table>

   A column's cell is its <template> (bind= inside reads the row's item),
   or with bind= alone a label showing that property. width= is points or
   "flex" (the columns sharing what's left; min-width= keeps a floor).
   A click on a sortable header (sort-key=) sorts by it, again reverses;
   sort-action= is sent so the app can keep it. sorts="app": Trellis only
   shows the sort and sends sort-action=, the app orders items= itself.
   key= names each item (selection, focus and scroll follow items across
   reloads and sorts). A click selects a row, Up/Down/Home/End move the
   selection, Escape clears it; a double click or Return sends action=
   with the row's key as the sender's tr_actionArgument (and as
   clickedKey).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRBoxView.h"

NS_ASSUME_NONNULL_BEGIN

@class TRVirtualBox, TRMarkupElement, TRMarkupDocument, TRElementRegistry;

@interface TRTableColumn : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy, nullable) NSString *sortKey;
@property (nonatomic, copy, nullable) NSString *bindKey;   /* a label cell showing this property */
@property (nonatomic, copy, nullable) NSString *iconName;  /* icon=: the header shows it, title its tooltip and name */
@property (nonatomic) CGFloat width;                     /* points; 0 = flex */
@property (nonatomic) CGFloat minWidth;
@property (nonatomic, copy) NSString *align;              /* start, center, end */
@property (nonatomic, strong, nullable) TRMarkupElement *templateElement;
@property (nonatomic, strong, nullable) TRMarkupDocument *document;
@end

@interface TRTableView : TRBoxView
+ (instancetype)tableWithColumns:(NSArray<TRTableColumn *> *)columns;
@property (nonatomic, readonly, copy) NSArray<TRTableColumn *> *columns;
@property (nonatomic, readonly) TRBoxView *headerView;
@property (nonatomic, readonly) TRVirtualBox *bodyView;

/* The items, in the app's order; shown sorted unless sortsInApp. */
@property (nonatomic, copy) NSArray *items;
/* The items as shown (sorted). */
@property (nonatomic, readonly, copy) NSArray *arrangedItems;
/* key=: the property that names an item (default: the item itself). */
@property (nonatomic, copy, nullable) NSString *keyPath;
- (nullable id)keyForItem:(id)item;

/* The sort: a column's identifier (nil: unsorted) and direction. */
@property (nonatomic, copy, nullable) NSString *sortColumn;
@property (nonatomic) BOOL sortAscending;
@property (nonatomic) BOOL sortsInApp;
/* As a click on the column's header: sort by it, or reverse it. */
- (void)clickHeaderOfColumn:(NSString *)identifier;

/* Single selection, by key. */
@property (nonatomic) BOOL allowsSelection;               /* selection="none" turns it off */
@property (nonatomic, strong, nullable) id selectedKey;    /* setting it doesn't send selection-action */
@property (nonatomic, readonly, nullable) id selectedItem;
@property (nonatomic, readonly) NSInteger selectedRow;     /* in arrangedItems, or NSNotFound */
@property (nonatomic, readonly, nullable) id clickedKey;   /* the row action= was sent for */

@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;
@property (nonatomic, nullable) SEL selectionAction;
@property (nonatomic, nullable) SEL sortAction;

/* For list cells' bind= (set by the loader). */
@property (nonatomic, strong, nullable) TRElementRegistry *registry;

/* As a click on the row at an index of arrangedItems (double: action=). */
- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount;
@end

NS_ASSUME_NONNULL_END
