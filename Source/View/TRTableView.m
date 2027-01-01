/* TRTableView.m - <table>: a header row and a TRVirtualBox of rows. */

#import "TRDrag+Internal.h"
#import "TRTableView+Internal.h"
#import "TRRowSelection+Internal.h"
#import "TREditableLabel+Internal.h"
#import "TRVirtualBox.h"
#import "TRLoader.h"
#import "TRBinding.h"
#import "TRIcon.h"

void TRSetActionArgument(NSView *view, NSString *_Nullable argument);

static NSString *const kTRRowKind = @"tr-table-row";
static NSString *const kTRRowStyle = @"flex-direction: row; align-items: center; gap: 12px; padding: 4px 10px; min-height: 24px";

@implementation TRTableColumn
- (instancetype)init
{
  if ((self = [super init]) != nil) { _align = @"start"; _identifier = @""; _title = @""; }
  return self;
}
@end

@class TRTableView;

/* The header row: a drag at the edge between two header cells resizes
   the columns. */
@interface TRTableHeaderView : TRBoxView
{
@public
  __weak TRTableView *table;
}
@end

@interface TRTableView () <TRRowSelectionHost>
- (void)rowView:(TRTableRowView *)row clicked:(NSEvent *)event;
- (NSInteger)tr_edgeAtPoint:(NSPoint)p inHeader:(NSView *)header;
- (void)tr_dragEdge:(NSInteger)edge withEvent:(NSEvent *)event;
@end

@implementation TRTableRowView
- (void)mouseDown:(NSEvent *)event 
{
  if (gTRDrags) TRDragPress(self, event);
  [table rowView: self clicked: event];
}
@end

@implementation TRTableHeaderView
- (NSView *)hitTest:(NSPoint)p
{
  NSPoint local = [self convertPoint: p fromView: [self superview]];
  if ([table tr_edgeAtPoint: local inHeader: self] != NSNotFound) return self;
  return [super hitTest: p];
}
- (void)mouseDown:(NSEvent *)event
{
  NSInteger edge = [table tr_edgeAtPoint: [self convertPoint: [event locationInWindow] fromView: nil] inHeader: self];
  if (edge != NSNotFound) [table tr_dragEdge: edge withEvent: event];
  else [super mouseDown: event];
}
- (void)resetCursorRects
{
  [super resetCursorRects];
  NSArray *cells = [self subviews];
  for (NSUInteger i = 0; i + 1 < [cells count]; i++)
    [self addCursorRect: NSMakeRect(NSMaxX([cells[i] frame]) + 2, 0, 8, NSHeight([self bounds]))
                 cursor: [NSCursor resizeLeftRightCursor]];
}
@end

static id TRTableValue(id item, NSString *path)
{
  if (item == nil || [path length] == 0) return nil;
  @try { return [item valueForKeyPath: path]; }
  @catch (NSException *x) { return nil; }
}

static NSString *TRCellText(id v)
{
  if (v == nil || v == [NSNull null]) return @"";
  if ([v isKindOfClass: [NSArray class]]) return [v componentsJoinedByString: @", "];
  return [v description];
}

/* As Finder sorts names: case-insensitive, digits by value. Spelled out
   rather than -localizedStandardCompare:, which gnustep-base 1.31 lacks;
   and on lowercased copies rather than NSCaseInsensitiveSearch |
   NSNumericSearch, because 1.31.1 drops the case flag when the numeric
   one is set (capitals then sort first). Names equal but for case fall
   back to the literal order, so the sort stays stable. */
static NSComparisonResult TRStandardCompare(NSString *a, NSString *b)
{
  NSString *la = [a lowercaseString], *lb = [b lowercaseString];
  NSComparisonResult r = [la compare: lb options: NSNumericSearch];
  return r != NSOrderedSame ? r : [a compare: b];
}

/* Values compare as their kind does: strings as Finder sorts them,
   numbers and dates in order; empty values last. */
static NSComparisonResult TRCompareValues(id a, id b)
{
  BOOL na = (a == nil || a == [NSNull null]), nb = (b == nil || b == [NSNull null]);
  if (na || nb) return na == nb ? NSOrderedSame : (na ? NSOrderedDescending : NSOrderedAscending);
  if ([a isKindOfClass: [NSString class]] && [b isKindOfClass: [NSString class]])
    return TRStandardCompare(a, b);
  if ([a respondsToSelector: @selector(compare:)] && [a isKindOfClass: [b class]])
    return [a compare: b];
  return TRStandardCompare([a description], [b description]);
}

/* Indexes of items by a key of theirs, equal ones in order. */
typedef struct { __unsafe_unretained NSArray *items; __unsafe_unretained NSString *key; BOOL ascending; } TRTableSort;
static NSInteger TRCompareRows(id x, id y, void *context)
{
  TRTableSort *by = context;
  NSComparisonResult r = TRCompareValues(TRTableValue(by->items[[x unsignedIntegerValue]], by->key),
                                         TRTableValue(by->items[[y unsignedIntegerValue]], by->key));
  if (!by->ascending) r = -r;
  return r != NSOrderedSame ? r : [(NSNumber *)x compare: y];
}

@implementation TRTableView
{
  NSArray<TRTableColumn *> *_columns;
  TRBoxView *_header;
  TRVirtualBox *_body;
  NSMutableDictionary<NSString *, NSView *> *_arrows;   /* column id -> its sort arrow */
  NSArray *_items, *_arranged;
  CGFloat _scrollerInset, _scrollerInsetRight;
  TRRowSelection *_rows;             /* which rows are selected */
  NSUInteger _widthGeneration;
  BOOL _restoring;
}

+ (instancetype)tableWithColumns:(NSArray<TRTableColumn *> *)columns
{
  TRTableView *t = [self boxWithStyle: @"flex-direction: column; flex: 1; min-height: 0; min-width: 0"];
  [t tr_setUpWithColumns: columns];
  return t;
}

static NSString *TRCellStyle(TRTableColumn *c)
{
  NSString *justify = [c.align isEqualToString: @"end"] ? @"flex-end" : [c.align isEqualToString: @"center"] ? @"center" : @"flex-start";
  NSString *size = c.width > 0 ? [NSString stringWithFormat: @"flex: 0 0 %gpx", c.width]
                               : [NSString stringWithFormat: @"flex: 1 1 0px; min-width: %gpx", MAX(c.minWidth, 40)];
  return [NSString stringWithFormat: @"flex-direction: row; align-items: center; justify-content: %@; %@; overflow: hidden",
                   justify, size];
}

- (void)tr_setUpWithColumns:(NSArray<TRTableColumn *> *)columns
{
  _columns = [columns copy];
  _items = @[];
  _arranged = @[];
  _arrows = [NSMutableDictionary dictionary];
  _sortAscending = YES;
  _rows = [TRRowSelection new];
  _rows->host = self;
  TRTableHeaderView *header = [TRTableHeaderView boxWithStyle: kTRRowStyle];
  header->table = self;
  _header = header;
  for (TRTableColumn *c in _columns)
    {
      TRBoxView *hc = [TRBoxView boxWithStyle: [TRCellStyle(c) stringByAppendingString: @"; gap: 4px"]];
      NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];
      [t setEditable: NO]; [t setSelectable: NO]; [t setBordered: NO]; [t setBezeled: NO]; [t setDrawsBackground: NO];
      [t setStringValue: c.title ?: @""];
      if ([c.iconName length])
        {
          /* An icon heading (a flag for "needs you"): the title becomes the
             tooltip and the accessible name. */
          TRIconImageView *ic = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, 14, 14)];
          ic.iconName = c.iconName;
          ic.tr_accessibilityLabel = c.title;
          [hc addSubview: ic style: @"width: 14px; height: 14px; flex-shrink: 0"];
          hc.tr_toolTip = c.title;
          t = nil;
        }
      [t setFont: [NSFont boldSystemFontOfSize: [NSFont smallSystemFontSize]]];
      [[t cell] setWraps: NO];
      [[t cell] setLineBreakMode: NSLineBreakByTruncatingTail];
      [t setTextColor: [NSColor controlTextColor]];
      if (t) [hc addSubview: t style: @"flex-shrink: 1; min-width: 0"];
      if ([c.sortKey length])
        {
          TRIconImageView *arrow = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, 12, 12)];
          arrow.iconName = @"chevron-down";
          [hc addSubview: arrow style: @"width: 12px; height: 12px; flex-shrink: 0"];
          [hc setHidden: YES forSubview: arrow];
          _arrows[c.identifier] = arrow;
          __weak TRTableView *weakSelf = self;
          NSString *ident = c.identifier;
          [hc tr_setClickTarget: nil handler: ^{ [weakSelf tr_headerClicked: ident]; }];
          if ([c.iconName length] == 0) hc.tr_toolTip = [NSString stringWithFormat: @"Sort by %@", c.title];
        }
      [_header addSubview: hc style: nil];
    }
  [self addSubview: _header style: @"flex-shrink: 0; border-bottom: 1px solid -tr-separator"];
  _body = [[TRVirtualBox alloc] initWithMode: TRVirtualModeList];
  _body.estimatedSize = 32;
  __weak TRTableView *weakSelf = self;
  [_body registerViewFactory: ^NSView *{ return [weakSelf tr_makeRow]; } forKind: kTRRowKind];
  _body.defaultTemplate = kTRRowKind;
  _body.dataSource = self;
  [self addSubview: _body style: @"flex: 1; min-height: 0"];
  /* In a page the table's frame is set without its own -layoutTrellis, so
     the scroller's room is found now, at any size that has one. */
  [_body setFrame: NSMakeRect(0, 0, 100, 100)];
  [self tr_insetHeader];
  [_body setFrame: NSZeroRect];
  [self tr_updateArrows];
}

- (NSArray *)columns { return _columns; }
- (TRBoxView *)headerView { return _header; }
- (TRVirtualBox *)bodyView { return _body; }
- (NSArray *)arrangedItems { return _arranged; }

/* ---- Rows ---- */

static TREditableLabel *TREditableLabelIn(NSView *v)
{
  if (v == nil || [v isKindOfClass: [TREditableLabel class]]) return (TREditableLabel *)v;
  for (NSView *s in [v subviews])
    {
      TREditableLabel *l = TREditableLabelIn(s);
      if (l) return l;
    }
  return nil;
}

- (TRTableRowView *)tr_makeRow
{
  TRTableRowView *row = [TRTableRowView boxWithStyle: kTRRowStyle];
  row->table = self;
  row->cells = [NSMutableArray array];
  for (TRTableColumn *c in _columns)
    {
      TRBoxView *cell = [TRBoxView boxWithStyle: TRCellStyle(c)];
      NSView *content = nil;
      if (c.templateElement && c.document)
        {
          NSError *err = nil;
          content = [TRLoader instantiateTemplateElement: c.templateElement ofDocument: c.document error: &err];
          if (c.editsOnDoubleClick) TREditableLabelIn(content).list = self;
          if (content == nil) NSLog(@"<table-column id=\"%@\">: %@", c.identifier, [err localizedDescription]);
        }
      if (content == nil)
        {
          NSTextField *t = [[NSTextField alloc] initWithFrame: NSZeroRect];
          [t setEditable: NO]; [t setSelectable: NO]; [t setBordered: NO]; [t setBezeled: NO]; [t setDrawsBackground: NO];
          [[t cell] setLineBreakMode: NSLineBreakByTruncatingTail];
          content = t;
        }
      if ([content isKindOfClass: [TRBoxView class]]) [(TRBoxView *)content setManagesKeyViewLoop: NO];
      [cell addSubview: content style: @"flex-shrink: 1; min-width: 0"];
      [row addSubview: cell style: nil];
      [row->cells addObject: content];
    }
  return row;
}

- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { return (NSInteger)[_arranged count]; }

- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i
{
  return i < (NSInteger)[_arranged count] ? [self keyForItem: _arranged[i]] : nil;
}

- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  if (![view isKindOfClass: [TRTableRowView class]] || i >= (NSInteger)[_arranged count]) return;
  TRTableRowView *row = (TRTableRowView *)view;
  id item = _arranged[i];
  for (NSUInteger c = 0; c < [_columns count] && c < [row->cells count]; c++)
    {
      TRTableColumn *col = _columns[c];
      NSView *content = row->cells[c];
      if (col.templateElement) TRBindingApplyOnce(content, item, _registry);
      else if ([content isKindOfClass: [NSTextField class]])
        [(NSTextField *)content setStringValue: TRCellText(TRTableValue(item, col.bindKey ?: col.sortKey ?: col.identifier))];
    }
  if (row->widthGeneration != _widthGeneration)
    {
      for (NSUInteger c = 0; c < [_columns count] && c < [[row subviews] count]; c++)
        [(TRBoxView *)[row subviews][c] setStyleDeclarations: TRCellStyle(_columns[c])];
      row->widthGeneration = _widthGeneration;
    }
  [self tr_styleRow: row atIndex: i];
}

/* Selected: the accent fill with its text colour (a theme's selection
   colours can be white on white in GNUstep's default theme), on every
   label in the row; each label's own colour comes back after. */
static void TRCollectLabels(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v isEditable]) { [out addObject: v]; return; }
  for (NSView *s in [v subviews]) TRCollectLabels(s, out);
}

- (BOOL)tr_showsFocusRow
{
  return _rows->multiple && [[self window] firstResponder] == self;
}

- (BOOL)tr_rowIsSelected:(NSInteger)i
{
  return [_rows contains: [self tr_keyAtRow: i]];
}

- (void)tr_styleRow:(TRTableRowView *)row atIndex:(NSInteger)i
{
  id key = [self tr_keyAtRow: i];
  BOOL sel = [_rows contains: key];
  BOOL foc = !sel && key != nil && [key isEqual: _rows->focusKey] && [self tr_showsFocusRow];
  /* A run of selected rows reads as one block: rounded at its ends only. */
  int joins = sel ? ([self tr_rowIsSelected: i - 1] ? 1 : 0) | ([self tr_rowIsSelected: i + 1] ? 2 : 0) : 0;
  if (row->selected == sel && row->focused == foc && row->multiple == _rows->multiple && row->joins == joins) return;
  BOOL selChanged = row->selected != sel;
  row->selected = sel;
  row->focused = foc;
  row->joins = joins;
  row->multiple = _rows->multiple;
  /* Multiple selection: a 1px border (clear, or the accent on the focus
     row) inside the same padding, so rows don't move. */
  NSString *base = _rows->multiple
    ? [kTRRowStyle stringByAppendingFormat: @"; padding: 3px 9px; border-radius: 6px; border: 1px solid %@",
                   foc || sel ? @"AccentColor" : @"transparent"]
    : kTRRowStyle;
  NSString *corners = [NSString stringWithFormat: @"; border-radius: 6px; border-top-left-radius: %dpx; border-top-right-radius: %dpx;"
                                                  @" border-bottom-left-radius: %dpx; border-bottom-right-radius: %dpx",
                                                  joins & 1 ? 0 : 6, joins & 1 ? 0 : 6, joins & 2 ? 0 : 6, joins & 2 ? 0 : 6];
  /* Declarations are added to what the row has, so an unselected row has
     to say it has no fill. */
  [row setStyleDeclarations: [base stringByAppendingFormat: @"; background-color: %@%@", sel ? @"AccentColor" : @"transparent", corners]];
  if (!selChanged) return;
  static NSMapTable *own;
  if (own == nil) own = [NSMapTable weakToStrongObjectsMapTable];
  NSMutableArray *labels = [NSMutableArray array];
  for (NSView *c in row->cells) TRCollectLabels(c, labels);
  NSColor *onAccent = TRColorFromCSS(@"AccentColorText") ?: [NSColor whiteColor];
  for (NSTextField *t in labels)
    {
      if (sel)
        {
          if ([own objectForKey: t] == nil) [own setObject: [t textColor] ?: [NSColor controlTextColor] forKey: t];
          [t setTextColor: onAccent];
        }
      else if ([own objectForKey: t] != nil)
        {
          [t setTextColor: [own objectForKey: t]];
          [own removeObjectForKey: t];
        }
    }
}

- (void)tr_restyleVisibleRows
{
  NSIndexSet *shown = [_body realizedIndexes];
  for (NSUInteger i = [shown firstIndex]; i != NSNotFound; i = [shown indexGreaterThanIndex: i])
    {
      NSView *v = [_body viewForItemAtIndex: (NSInteger)i];
      if ([v isKindOfClass: [TRTableRowView class]] && i < [_arranged count])
        [self tr_styleRow: (TRTableRowView *)v atIndex: (NSInteger)i];
    }
}

/* ---- Items and sorting ---- */

- (id)keyForItem:(id)item
{
  if ([_keyPath length] == 0) return item;
  return TRTableValue(item, _keyPath);
}

- (NSArray *)items { return _items; }

- (void)setItems:(NSArray *)items
{
  _items = [items copy] ?: @[];
  [self tr_rearrange];
}

- (TRTableColumn *)tr_column:(NSString *)ident
{
  for (TRTableColumn *c in _columns) if ([c.identifier isEqualToString: ident]) return c;
  return nil;
}

- (NSArray *)tr_arrange { return [self tr_sorted: _items]; }

- (NSArray *)tr_sorted:(NSArray *)items
{
  TRTableColumn *c = _sortColumn ? [self tr_column: _sortColumn] : nil;
  if (c == nil || [c.sortKey length] == 0 || _sortsInApp || [items count] < 2) return items;
  /* Stable: equal values keep the app's order. */
  NSMutableArray *idx = [NSMutableArray arrayWithCapacity: [items count]];
  for (NSUInteger i = 0; i < [items count]; i++) [idx addObject: @(i)];
  NSString *key = c.sortKey;
  TRTableSort by = { items, key, _sortAscending };
  [idx sortUsingFunction: TRCompareRows context: &by];
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [idx count]];
  for (NSNumber *n in idx) [out addObject: items[[n unsignedIntegerValue]]];
  return out;
}

- (void)tr_rearrange
{
  _arranged = [self tr_arrange];
  [_rows prune];
  [_body reloadData];
}

- (void)setSortColumn:(NSString *)sortColumn
{
  _sortColumn = [sortColumn copy];
  [self tr_updateArrows];
  [self tr_rearrange];
}

- (void)setSortAscending:(BOOL)asc
{
  _sortAscending = asc;
  [self tr_updateArrows];
  [self tr_rearrange];
}

- (void)setSortsInApp:(BOOL)inApp
{
  _sortsInApp = inApp;
  [self tr_rearrange];
}

- (void)tr_updateArrows
{
  for (NSString *ident in _arrows)
    {
      TRIconImageView *a = (TRIconImageView *)_arrows[ident];
      BOOL on = [ident isEqualToString: _sortColumn];
      TRBoxView *cell = (TRBoxView *)[a superview];
      if ([cell isKindOfClass: [TRBoxView class]]) [cell setHidden: !on forSubview: a];   /* out of the layout too */
      else [a setHidden: !on];
      a.iconName = _sortAscending ? @"chevron-up" : @"chevron-down";
      [a setNeedsDisplay: YES];
    }
}

- (void)tr_headerClicked:(NSString *)ident { [self clickHeaderOfColumn: ident]; }

- (void)clickHeaderOfColumn:(NSString *)ident
{
  TRTableColumn *c = [self tr_column: ident];
  if ([c.sortKey length] == 0) return;
  if ([_sortColumn isEqualToString: ident]) _sortAscending = !_sortAscending;
  else { _sortColumn = [ident copy]; _sortAscending = !c.sortsDescendingFirst; }
  [self tr_updateArrows];
  [self tr_rearrange];
  [self tr_autosave];
  if (_sortAction && _target) [NSApp sendAction: _sortAction to: _target from: self];
}

/* ---- Selection ---- */

- (NSInteger)tr_rowOfKey:(id)key
{
  if (key == nil) return NSNotFound;
  for (NSUInteger i = 0; i < [_arranged count]; i++)
    if ([[self keyForItem: _arranged[i]] isEqual: key]) return (NSInteger)i;
  return NSNotFound;
}

- (NSInteger)selectedRow { return [_rows row]; }
- (id)selectedKey { return [_rows key]; }

- (id)selectedItem
{
  NSInteger r = [self selectedRow];
  return r == NSNotFound ? nil : _arranged[(NSUInteger)r];
}

- (id)focusedKey { return _rows->focusKey; }

/* The row the keyboard is on, for its context menu (TRContextMenu.m). */
- (NSView *)tr_keyboardRowView
{
  NSInteger r = [self tr_rowOfKey: _rows->focusKey];
  if (r == NSNotFound) r = [self selectedRow];
  return r == NSNotFound ? nil : [self.bodyView viewForItemAtIndex: r];
}

- (NSArray *)selectedKeys { return [_rows keys]; }

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
  if ([key isEqualToString: @"selectedKeys"] || [key isEqualToString: @"selectedKey"]) return NO;
  return [super automaticallyNotifiesObserversForKey: key];
}

- (void)tr_selectionWillChange
{
  [self willChangeValueForKey: @"selectedKeys"];
  [self willChangeValueForKey: @"selectedKey"];
}
- (void)tr_selectionDidChange
{
  [self didChangeValueForKey: @"selectedKey"];
  [self didChangeValueForKey: @"selectedKeys"];
}
- (void)tr_selectionChangedByUser
{
  if (_selectionAction && _target) [NSApp sendAction: _selectionAction to: _target from: self];
}

- (void)setSelectedKeys:(NSArray *)keys { [_rows setKeys: keys]; }

- (void)setSelectedKey:(id)key
{
  [self setSelectedKeys: key ? @[ key ] : @[]];
}

- (BOOL)allowsSelection { return _rows->allows; }
- (void)setAllowsSelection:(BOOL)allows { _rows->allows = allows; }
- (BOOL)allowsMultipleSelection { return _rows->multiple; }
- (void)setAllowsMultipleSelection:(BOOL)multiple { [_rows setMultiple: multiple]; }

- (NSInteger)tr_rowCount { return (NSInteger)[_arranged count]; }
- (BOOL)tr_canSelectRow:(NSInteger)row { return YES; }
- (NSInteger)tr_stepForKey:(unichar)c { return c == NSDownArrowFunctionKey ? 1 : c == NSUpArrowFunctionKey ? -1 : 0; }
- (id)tr_keyAtRow:(NSInteger)row
{
  return (row >= 0 && row < (NSInteger)[_arranged count]) ? [self keyForItem: _arranged[(NSUInteger)row]] : nil;
}

- (void)tr_goToRow:(NSInteger)row
{
  if (row >= 0 && row < (NSInteger)[_arranged count])
    [_body scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
}

- (void)tr_select:(NSInteger)row notify:(BOOL)notify { [_rows select: row notify: notify]; }
- (void)tr_focus:(NSInteger)row { [_rows focus: row]; }
- (void)selectAll:(id)sender { [_rows selectAll]; }
- (BOOL)tr_openRow:(NSInteger)row { [self tr_open: row column: nil]; return YES; }

- (void)tr_open:(NSInteger)row column:(TRTableColumn *)column
{
  if (row < 0 || row >= (NSInteger)[_arranged count]) return;
  _clickedKey = [self keyForItem: _arranged[(NSUInteger)row]];
  id k = _clickedKey;
  TRSetActionArgument(self, [k isKindOfClass: [NSString class]] ? k : [k description]);
  SEL open = column.openAction ?: _action;
  _clickedColumn = [column.identifier copy];
  if (open && _target) [NSApp sendAction: open to: _target from: self];
}

- (BOOL)tr_edit:(NSInteger)row column:(TRTableColumn *)c
{
  NSUInteger at = c.editsOnDoubleClick ? [_columns indexOfObject: c] : NSNotFound;
  if (at == NSNotFound || row < 0 || row >= (NSInteger)[_arranged count]) return NO;
  [self tr_goToRow: row];
  TRTableRowView *view = (TRTableRowView *)[_body viewForItemAtIndex: row];
  if (![view isKindOfClass: [TRTableRowView class]] || at >= [view->cells count]) return NO;
  TREditableLabel *l = TREditableLabelIn(view->cells[at]);
  [l beginEditingInPlace];
  if (gTRDrags) TRDragPressTaken();   /* not a drag of the row from here */
  return [l isEditingInPlace];
}

- (TRTableColumn *)tr_firstEditable
{
  for (TRTableColumn *c in _columns) if (c.editsOnDoubleClick) return c;
  return nil;
}

- (BOOL)editRowWithKey:(id)key column:(NSString *)identifier
{
  return [self tr_edit: [self tr_rowOfKey: key] column: identifier ? [self tr_column: identifier] : [self tr_firstEditable]];
}

- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount
{
  [self clickRow: row count: clickCount modifiers: 0];
}

- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)m
{
  [self clickRow: row column: nil count: clickCount modifiers: m];
}

- (void)clickRow:(NSInteger)row column:(NSString *)identifier count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)m
{
  TRTableColumn *c = identifier ? [self tr_column: identifier] : nil;
  [_rows click: row count: clickCount modifiers: m];
  if (clickCount < 2) return;
  BOOL plain = (m & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand)) == 0;
  /* A column's own double click is once; a third click adds nothing. */
  if (clickCount > 2 && (c.openAction || (c.editsOnDoubleClick && plain))) return;
  if (c.editsOnDoubleClick && plain) { [self tr_edit: row column: c]; return; }
  [self tr_open: row column: c];
}

/* The column at a point in a row; between two, the nearer. */
- (TRTableColumn *)tr_columnAt:(NSPoint)p inRow:(NSView *)rowView
{
  NSArray *cells = [rowView subviews];
  TRTableColumn *best = nil;
  CGFloat away = 0;
  for (NSUInteger i = 0; i < [cells count] && i < [_columns count]; i++)
    {
      NSRect r = [cells[i] frame];
      CGFloat d = MAX(0, MAX(NSMinX(r) - p.x, p.x - NSMaxX(r)));
      if (best == nil || d < away) { best = _columns[i]; away = d; }
    }
  return best;
}

- (void)rowView:(TRTableRowView *)rowView clicked:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  NSInteger row = [_body indexOfItemView: rowView];
  if (row == NSNotFound) return;
  TRTableColumn *c = [self tr_columnAt: [rowView convertPoint: [event locationInWindow] fromView: nil] inRow: rowView];
  [self clickRow: row column: c.identifier count: [event clickCount] modifiers: [event modifierFlags]];
}

/* ---- reorder-action= (TRDrag.h) ---- */

/* Where Option and an arrow move a row: past the one above or below. */
- (TRDragPlace *)tr_dragStepForKey:(id)key by:(int)step
{
  NSInteger i = [self tr_rowOfKey: key], n = (NSInteger)[_arranged count];
  if (i == NSNotFound || i + step < 0 || i + step >= n) return nil;
  TRDragPlace *p = [TRDragPlace new];
  p->before = [self tr_keyAtRow: step < 0 ? i - 1 : i + 2];
  return p;
}

/* ---- Keyboard: the table is one Tab stop; the selection moves in it. ---- */

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return ![self isHiddenOrHasHiddenAncestor]; }

- (BOOL)becomeFirstResponder
{
  BOOL ok = [super becomeFirstResponder];
  if (ok) [self tr_restyleVisibleRows];
  return ok;
}

- (BOOL)resignFirstResponder
{
  BOOL ok = [super resignFirstResponder];
  if (ok) [self performSelector: @selector(tr_restyleVisibleRows) withObject: nil afterDelay: 0];
  return ok;
}

/* Rows a Page Up or Page Down moves by: what the body shows. */
- (NSInteger)tr_rowsPerPage
{
  NSIndexSet *shown = [_body realizedIndexes];
  NSView *v = [shown count] ? [_body viewForItemAtIndex: (NSInteger)[shown firstIndex]] : nil;
  CGFloat rowH = v ? NSHeight([v frame]) : _body.estimatedSize;
  return MAX(1, (NSInteger)floor(NSHeight([[_body contentView] bounds]) / MAX(rowH, 1)) - 1);
}

/* F2, in a table with an edit-on= column: the row Return would open. */
- (BOOL)tr_editsForKey:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  TRTableColumn *c = [cs length] == 1 && [cs characterAtIndex: 0] == NSF2FunctionKey ? [self tr_firstEditable] : nil;
  if (c == nil || ([event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand))) return NO;
  id key = [_rows contains: _rows->focusKey] ? _rows->focusKey : [self selectedKey];
  return key != nil && [self tr_edit: [self tr_rowOfKey: key] column: c];
}

- (void)keyDown:(NSEvent *)event
{
  id moving = gTRDrags ? [self focusedKey] ?: [self selectedKey] : nil;
  if (moving != nil && TRDragMoveKey(self, moving, event))
    {
      [self tr_goToRow: [self tr_rowOfKey: moving]];   /* it stays in sight where it went */
      return;
    }
  if ([self tr_editsForKey: event]) return;
  if (![_rows takesKey: event]) [super keyDown: event];
}

/* ---- Column widths: dragging the edge between two headers. ---- */

- (CGFloat)widthOfColumn:(NSString *)ident { return [self tr_column: ident].width; }

- (void)tr_applyWidths
{
  _widthGeneration++;
  NSArray *hcells = [_header subviews];
  for (NSUInteger c = 0; c < [_columns count] && c < [hcells count]; c++)
    [(TRBoxView *)hcells[c] setStyleDeclarations: [TRCellStyle(_columns[c]) stringByAppendingString: @"; gap: 4px"]];
  NSIndexSet *shown = [_body realizedIndexes];
  for (NSUInteger i = [shown firstIndex]; i != NSNotFound; i = [shown indexGreaterThanIndex: i])
    {
      NSView *v = [_body viewForItemAtIndex: (NSInteger)i];
      if (![v isKindOfClass: [TRTableRowView class]]) continue;
      TRTableRowView *row = (TRTableRowView *)v;
      for (NSUInteger c = 0; c < [_columns count] && c < [[row subviews] count]; c++)
        [(TRBoxView *)[row subviews][c] setStyleDeclarations: TRCellStyle(_columns[c])];
      row->widthGeneration = _widthGeneration;
    }
  [self layoutTrellis];
  [_header setNeedsDisplay: YES];
  [[self window] invalidateCursorRectsForView: _header];
}

- (void)setWidth:(CGFloat)width ofColumn:(NSString *)ident
{
  TRTableColumn *c = [self tr_column: ident];
  if (c == nil) return;
  c.width = width > 0 ? MAX(width, MAX(c.minWidth, 24)) : 0;
  [self tr_applyWidths];
  [self tr_autosave];
}

/* The edge after header cell i, if p (in the header) is within 4 points
   of it: NSNotFound otherwise. */
- (NSInteger)tr_edgeAtPoint:(NSPoint)p inHeader:(NSView *)header
{
  NSArray *cells = [header subviews];
  for (NSUInteger i = 0; i + 1 < [cells count] && i + 1 < [_columns count]; i++)
    {
      /* The edge is midway through the gap between the two cells. */
      CGFloat x = (NSMaxX([cells[i] frame]) + NSMinX([cells[i + 1] frame])) / 2;
      if (fabs(p.x - x) <= 4 && p.y >= 0 && p.y <= NSHeight([header bounds])) return (NSInteger)i;
    }
  return NSNotFound;
}

/* Moves the edge after column i by dx from the widths at the start, so
   it follows the pointer: the left column takes the new width (a flex one
   becomes fixed) while another flex column fills the table; when the
   left one is the only flex column, the fixed column on the right gives
   or takes the room instead, and the table still fills. */
- (void)tr_moveEdge:(NSInteger)i by:(CGFloat)dx startLeft:(CGFloat)l startRight:(CGFloat)r
{
  TRTableColumn *left = _columns[(NSUInteger)i], *right = _columns[(NSUInteger)i + 1];
  NSUInteger flex = 0;
  for (TRTableColumn *c in _columns) if (c.width <= 0) flex++;
  if (left.width <= 0 && flex == 1 && right.width > 0)
    right.width = MAX(MAX(right.minWidth, 24), round(r - dx));
  else
    left.width = MAX(MAX(left.minWidth, 24), round(l + dx));
  [self tr_applyWidths];
}

- (void)dragEdgeAfterColumn:(NSString *)ident by:(CGFloat)dx
{
  NSUInteger i = [_columns indexOfObject: [self tr_column: ident]];
  if (i == NSNotFound || i + 1 >= [_columns count]) return;
  NSArray *cells = [_header subviews];
  [self tr_moveEdge: (NSInteger)i by: dx startLeft: NSWidth([cells[i] frame]) startRight: NSWidth([cells[i + 1] frame])];
  [self tr_autosave];
}

- (void)tr_dragEdge:(NSInteger)i withEvent:(NSEvent *)down
{
  NSArray *cells = [_header subviews];
  CGFloat l = NSWidth([cells[(NSUInteger)i] frame]), r = NSWidth([cells[(NSUInteger)i + 1] frame]);
  /* In the header's own units: an event's window location is in device
     pixels at a GNUstep scale factor, and a column moved twice as far as
     the pointer at 2x. */
  CGFloat x0 = [_header convertPoint: [down locationInWindow] fromView: nil].x;
  NSWindow *w = [self window];
  for (;;)
    {
#ifdef GNUSTEP
      NSEvent *e = [w nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask];
#else
      NSEvent *e = [w nextEventMatchingMask: NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp];
#endif
      [self tr_moveEdge: i by: [_header convertPoint: [e locationInWindow] fromView: nil].x - x0 startLeft: l startRight: r];
      if ([e type] == NSEventTypeLeftMouseUp) break;
    }
  [self tr_autosave];
}

/* ---- autosave= ---- */

- (NSString *)tr_autosaveKey { return [@"TRTable " stringByAppendingString: _autosaveName]; }

- (void)tr_autosave
{
  if ([_autosaveName length] == 0 || _restoring) return;
  NSMutableDictionary *widths = [NSMutableDictionary dictionary];
  for (TRTableColumn *c in _columns) widths[c.identifier] = @(c.width);
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject: widths forKey: @"widths"];
  if (_sortColumn) { d[@"sort"] = _sortColumn; d[@"ascending"] = @(_sortAscending); }
  [[NSUserDefaults standardUserDefaults] setObject: d forKey: [self tr_autosaveKey]];
}

- (void)setAutosaveName:(NSString *)name
{
  _autosaveName = [name copy];
  if ([_autosaveName length] == 0) return;
  NSDictionary *d = [[NSUserDefaults standardUserDefaults] dictionaryForKey: [self tr_autosaveKey]];
  if (d == nil) return;
  _restoring = YES;
  NSDictionary *widths = [d[@"widths"] isKindOfClass: [NSDictionary class]] ? d[@"widths"] : nil;
  for (TRTableColumn *c in _columns)
    {
      id w = widths[c.identifier];
      if ([w respondsToSelector: @selector(doubleValue)]) c.width = MAX(0, [w doubleValue]);
    }
  [self tr_applyWidths];
  NSString *sort = [d[@"sort"] isKindOfClass: [NSString class]] ? d[@"sort"] : nil;
  if (sort && [[self tr_column: sort].sortKey length])
    {
      _sortColumn = [sort copy];
      _sortAscending = [d[@"ascending"] respondsToSelector: @selector(boolValue)] ? [d[@"ascending"] boolValue] : YES;
      [self tr_updateArrows];
      [self tr_rearrange];
    }
  _restoring = NO;
}

/* ---- Layout: the header's columns line up with the rows' when the
   body shows a vertical scroller (it takes width from the rows only, on
   the right or, in GNUstep's default theme, on the left). */

- (BOOL)tr_insetHeader
{
  NSRect clip = [[_body contentView] frame];
  CGFloat left = MAX(0, NSMinX(clip)), right = MAX(0, NSWidth([_body frame]) - NSMaxX(clip));
  if (fabs(left - _scrollerInset) <= 0.5 && fabs(right - _scrollerInsetRight) <= 0.5) return NO;
  _scrollerInset = left;
  _scrollerInsetRight = right;
  [_header setStyleDeclarations: [kTRRowStyle stringByAppendingFormat: @"; padding-left: %gpx; padding-right: %gpx",
                                                                      10 + left, 10 + right]];
  return YES;
}

- (void)layoutTrellis
{
  [super layoutTrellis];
  if ([self tr_insetHeader]) [super layoutTrellis];
}
@end
