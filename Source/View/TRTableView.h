/* TRTableView.h - <table> (since 0.13.4): a sortable table of items, one
   row per item, built on TRVirtualBox (only the rows on screen have
   views). docs/design-table.md.
     <table id="projects" items="projects" key="id" selection="multiple"
            sort="name" autosave="projects" action="openProject:"
            selection-action="picked:">
       <table-column id="name" title="Project" width="flex" sort-key="name">
         <template><row><label bind="name"/></row></template>
       </table-column>
       <table-column id="kind" title="Kind" width="110" sort-key="kind" bind="kind"/>
     </table>
   A column's cell is its <template> (bind= inside reads the row's item),
   or with bind= alone a label showing that property. width= is points or
   "flex" (the columns sharing what's left; min-width= keeps a floor).
   A click on a sortable header (sort-key=) sorts by it, again reverses;
   sort-first="descending" on the column begins with the largest;
   sort-action= is sent so the app can keep it. sorts="app": Trellis only
   shows the sort and sends sort-action=, the app orders items= itself.
   Dragging the edge between two headers resizes the columns (the fixed
   one of the two; a flex column next to it gives or takes the rest).
   autosave= keeps the widths and the sort in the user's defaults.
   key= names each item (selection, focus and scroll follow items across
   reloads and sorts).
   selection="single" (the default): a click selects a row, Up/Down/Home/
   End/Page Up/Page Down move the selection, Escape clears it.
   selection="multiple": a click selects one row, Ctrl+click (Command on
   macOS; either on GNUstep) toggles one, Shift+click selects the range
   from the last plain or Ctrl click; Shift+arrow keys extend the range,
   Ctrl+arrow keys move the focus row without selecting, Space toggles
   the focus row, Ctrl+A selects all.
   A double click or Return sends action= with the row's key as the
   sender's tr_actionArgument (and as clickedKey).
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
@property (nonatomic) BOOL sortsDescendingFirst;          /* sort-first="descending": its first click's direction */
@property (nonatomic, copy, nullable) NSString *bindKey;   /* a label cell showing this property */
@property (nonatomic, copy, nullable) NSString *iconName;  /* icon=: the header shows it, title its tooltip and name */
@property (nonatomic) CGFloat width;                     /* points; 0 = flex */
@property (nonatomic) CGFloat minWidth;
@property (nonatomic, copy) NSString *align;              /* start, center, end */
/* edit-on="double-click" (0.23): a double click in the column edits its
   cell's <label editable="in-place">; a single one selects the row. */
@property (nonatomic) BOOL editsOnDoubleClick;
/* open-action= (0.23): a double click in the column, in place of the
   table's action. Return sends the table's: no column has the keyboard. */
@property (nonatomic, nullable) SEL openAction;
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
/* key=: the property that names an item (default: the item itself, which
   needn't be copyable). */
@property (nonatomic, copy, nullable) NSString *keyPath;
- (nullable id)keyForItem:(id)item;

/* The sort: a column's identifier (nil: unsorted) and direction. */
@property (nonatomic, copy, nullable) NSString *sortColumn;
@property (nonatomic) BOOL sortAscending;
@property (nonatomic) BOOL sortsInApp;
/* As a click on the column's header: sort by it, or reverse it. */
- (void)clickHeaderOfColumn:(NSString *)identifier;

/* Selection, by key. Setting it doesn't send selection-action. */
@property (nonatomic) BOOL allowsSelection;               /* selection="none" turns it off */
@property (nonatomic) BOOL allowsMultipleSelection;       /* selection="multiple" */
/* The selected items' keys, in the order shown (KVO-observable). */
@property (nonatomic, copy) NSArray *selectedKeys;
/* One selected key: the focus row's if it's selected, else the first. */
@property (nonatomic, strong, nullable) id selectedKey;
/* The row the keyboard is on (Ctrl+arrows move it without selecting). */
@property (nonatomic, readonly, nullable) id focusedKey;
@property (nonatomic, readonly, nullable) id selectedItem;
@property (nonatomic, readonly) NSInteger selectedRow;     /* in arrangedItems, or NSNotFound */
@property (nonatomic, readonly, nullable) id clickedKey;   /* the row action= was sent for */

@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;
@property (nonatomic, nullable) SEL selectionAction;
@property (nonatomic, nullable) SEL sortAction;

/* The column of the double click action= or open-action= was sent for;
   nil after Return. */
@property (nonatomic, readonly, copy, nullable) NSString *clickedColumn;

/* Edits a row's cell in place, as a double click in an edit-on= column
   or F2 does: a Rename menu item. A nil column is the first that edits.
   NO when there's no such row or column. */
- (BOOL)editRowWithKey:(id)key column:(nullable NSString *)identifier;

/* For list cells' bind= (set by the loader). */
@property (nonatomic, strong, nullable) TRElementRegistry *registry;

/* As a click on the row at an index of arrangedItems (double: action=). */
- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount;
/* ...with the click's modifier keys (multiple selection). */
- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)modifiers;
/* ...in a column (nil: between them, where no column's own edit-on= or
   open-action= counts). */
- (void)clickRow:(NSInteger)row column:(nullable NSString *)identifier count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)modifiers;
/* Ctrl+A, and Edit > Select All (multiple selection). */
- (void)selectAll:(nullable id)sender;
/* Column widths. A fixed column's width in points (0: flex). */
- (CGFloat)widthOfColumn:(NSString *)identifier;
- (void)setWidth:(CGFloat)width ofColumn:(NSString *)identifier;
/* As dragging the edge after a column's header by dx points. */
- (void)dragEdgeAfterColumn:(NSString *)identifier by:(CGFloat)dx;
/* autosave=: the widths and the sort are kept under this name in the
   user's defaults ("TRTable <name>"), and put back when it's set. */
@property (nonatomic, copy, nullable) NSString *autosaveName;
@end

NS_ASSUME_NONNULL_END
