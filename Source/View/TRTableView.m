/* TRTableView.m - <table>: a header row and a TRVirtualBox of rows. */

#import "TRDrag+Internal.h"
#import "TRTableView+Internal.h"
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

@interface TRTableView ()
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

/* The modifier that toggles one row (Command on macOS; on GNUstep either
   Control or Command, since a Ctrl key is often mapped to Command). */
static BOOL TRToggleModifier(NSEventModifierFlags m)
{
#ifdef GNUSTEP
  return (m & (NSEventModifierFlagCommand | NSEventModifierFlagControl)) != 0;
#else
  return (m & NSEventModifierFlagCommand) != 0;
#endif
}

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
  NSMutableOrderedSet *_selection;   /* selected keys */
  id _focusKey, _anchorKey;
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
  _allowsSelection = YES;
  _selection = [NSMutableOrderedSet orderedSet];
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
  return _allowsMultipleSelection && [[self window] firstResponder] == self;
}

- (BOOL)tr_rowIsSelected:(NSInteger)i
{
  id k = [self tr_keyAtRow: i];
  return k != nil && [_selection containsObject: k];
}

- (void)tr_styleRow:(TRTableRowView *)row atIndex:(NSInteger)i
{
  id key = [self tr_keyAtRow: i];
  BOOL sel = key != nil && [_selection containsObject: key];
  BOOL foc = !sel && key != nil && [key isEqual: _focusKey] && [self tr_showsFocusRow];
  /* A run of selected rows reads as one block: rounded at its ends only. */
  int joins = sel ? ([self tr_rowIsSelected: i - 1] ? 1 : 0) | ([self tr_rowIsSelected: i + 1] ? 2 : 0) : 0;
  if (row->selected == sel && row->focused == foc && row->multiple == _allowsMultipleSelection && row->joins == joins) return;
  BOOL selChanged = row->selected != sel;
  row->selected = sel;
  row->focused = foc;
  row->joins = joins;
  row->multiple = _allowsMultipleSelection;
  /* Multiple selection: a 1px border (clear, or the accent on the focus
     row) inside the same padding, so rows don't move. */
  NSString *base = _allowsMultipleSelection
    ? [kTRRowStyle stringByAppendingFormat: @"; padding: 3px 9px; border-radius: 6px; border: 1px solid %@",
                   foc || sel ? @"AccentColor" : @"transparent"]
    : kTRRowStyle;
  NSString *corners = [NSString stringWithFormat: @"; border-radius: 6px; border-top-left-radius: %dpx; border-top-right-radius: %dpx;"
                                                  @" border-bottom-left-radius: %dpx; border-bottom-right-radius: %dpx",
                                                  joins & 1 ? 0 : 6, joins & 1 ? 0 : 6, joins & 2 ? 0 : 6, joins & 2 ? 0 : 6];
  [row setStyleDeclarations: sel ? [base stringByAppendingFormat: @"; background-color: AccentColor%@", corners] : base];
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
  /* Selected items that went away are no longer selected. */
  if ([_selection count])
    {
      NSMutableSet *present = [NSMutableSet setWithCapacity: [_arranged count]];
      for (id item in _arranged) { id k = [self keyForItem: item]; if (k) [present addObject: k]; }
      NSMutableOrderedSet *kept = [_selection mutableCopy];
      for (id k in _selection) if (![present containsObject: k]) [kept removeObject: k];
      if ([kept count] != [_selection count]) [self tr_setSelection: kept notify: NO];
      if (_focusKey && ![present containsObject: _focusKey]) _focusKey = nil;
      if (_anchorKey && ![present containsObject: _anchorKey]) _anchorKey = nil;
    }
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

- (NSInteger)selectedRow { return [self tr_rowOfKey: [self selectedKey]]; }

- (id)selectedKey
{
  if ([_selection count] == 0) return nil;
  if (_focusKey && [_selection containsObject: _focusKey]) return _focusKey;
  for (id item in _arranged)
    {
      id k = [self keyForItem: item];
      if (k && [_selection containsObject: k]) return k;
    }
  return [_selection firstObject];
}

- (id)selectedItem
{
  NSInteger r = [self selectedRow];
  return r == NSNotFound ? nil : _arranged[(NSUInteger)r];
}

- (id)focusedKey { return _focusKey; }

/* The row the keyboard is on, for its context menu (TRContextMenu.m). */
- (NSView *)tr_keyboardRowView
{
  NSInteger r = [self tr_rowOfKey: _focusKey];
  if (r == NSNotFound) r = [self selectedRow];
  return r == NSNotFound ? nil : [self.bodyView viewForItemAtIndex: r];
}

- (NSArray *)selectedKeys
{
  NSMutableArray *a = [NSMutableArray arrayWithCapacity: [_selection count]];
  for (id item in _arranged)
    {
      id k = [self keyForItem: item];
      if (k && [_selection containsObject: k]) [a addObject: k];
    }
  return a;
}

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)key
{
  if ([key isEqualToString: @"selectedKeys"] || [key isEqualToString: @"selectedKey"]) return NO;
  return [super automaticallyNotifiesObserversForKey: key];
}

/* Every selection change goes through here: KVO, the rows' look, and
   selection-action= when the user made it. */
- (void)tr_setSelection:(NSOrderedSet *)keys notify:(BOOL)notify
{
  BOOL changed = ![[NSSet setWithArray: [keys array]] isEqualToSet: [NSSet setWithArray: [_selection array]]];
  if (changed)
    {
      [self willChangeValueForKey: @"selectedKeys"];
      [self willChangeValueForKey: @"selectedKey"];
      _selection = [keys mutableCopy];
      [self didChangeValueForKey: @"selectedKey"];
      [self didChangeValueForKey: @"selectedKeys"];
    }
  [self tr_restyleVisibleRows];
  if (changed && notify && _selectionAction && _target) [NSApp sendAction: _selectionAction to: _target from: self];
}

- (void)setSelectedKeys:(NSArray *)keys
{
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  for (id k in keys) if ([self tr_rowOfKey: k] != NSNotFound) [s addObject: k];
  if (!_allowsMultipleSelection && [s count] > 1) s = [NSMutableOrderedSet orderedSetWithObject: [s firstObject]];
  if ([s count]) _focusKey = _anchorKey = [s lastObject];
  [self tr_setSelection: s notify: NO];
}

- (void)setSelectedKey:(id)key
{
  [self setSelectedKeys: key ? @[ key ] : @[]];
}

- (void)setAllowsMultipleSelection:(BOOL)multiple
{
  _allowsMultipleSelection = multiple;
  if (!multiple && [_selection count] > 1)
    [self tr_setSelection: [NSOrderedSet orderedSetWithObject: [self selectedKey]] notify: NO];
  [self tr_restyleVisibleRows];
}

- (id)tr_keyAtRow:(NSInteger)row
{
  return (row >= 0 && row < (NSInteger)[_arranged count]) ? [self keyForItem: _arranged[(NSUInteger)row]] : nil;
}

- (void)tr_scrollTo:(NSInteger)row
{
  if (row >= 0 && row < (NSInteger)[_arranged count])
    [_body scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
}

/* Selects just this row (none for -1): it becomes the focus and the
   anchor of later Shift ranges. */
- (void)tr_select:(NSInteger)row notify:(BOOL)notify
{
  if (!_allowsSelection) return;
  id key = [self tr_keyAtRow: row];
  _focusKey = _anchorKey = key;
  [self tr_setSelection: key ? [NSOrderedSet orderedSetWithObject: key] : [NSOrderedSet orderedSet] notify: notify];
  [self tr_scrollTo: row];
}

/* The rows from the anchor to this one (multiple selection). */
- (void)tr_selectRangeTo:(NSInteger)row notify:(BOOL)notify
{
  NSInteger a = [self tr_rowOfKey: _anchorKey];
  if (a == NSNotFound) { [self tr_select: row notify: notify]; return; }
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  for (NSInteger i = MIN(a, row); i <= MAX(a, row); i++) { id k = [self tr_keyAtRow: i]; if (k) [s addObject: k]; }
  _focusKey = [self tr_keyAtRow: row];
  [self tr_setSelection: s notify: notify];
  [self tr_scrollTo: row];
}

- (void)tr_toggle:(NSInteger)row notify:(BOOL)notify
{
  id key = [self tr_keyAtRow: row];
  if (key == nil || !_allowsSelection) return;
  NSMutableOrderedSet *s = [_selection mutableCopy];
  if ([s containsObject: key]) [s removeObject: key]; else [s addObject: key];
  _focusKey = _anchorKey = key;
  [self tr_setSelection: s notify: notify];
  [self tr_scrollTo: row];
}

- (void)tr_focus:(NSInteger)row
{
  id key = [self tr_keyAtRow: row];
  if (key == nil) return;
  _focusKey = key;
  [self tr_restyleVisibleRows];
  [self tr_scrollTo: row];
}

- (void)selectAll:(id)sender
{
  if (!_allowsSelection || !_allowsMultipleSelection) return;
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  for (id item in _arranged) { id k = [self keyForItem: item]; if (k) [s addObject: k]; }
  [self tr_setSelection: s notify: YES];
}

- (void)tr_open:(NSInteger)row
{
  if (row < 0 || row >= (NSInteger)[_arranged count]) return;
  _clickedKey = [self keyForItem: _arranged[(NSUInteger)row]];
  id k = _clickedKey;
  TRSetActionArgument(self, [k isKindOfClass: [NSString class]] ? k : [k description]);
  if (_action && _target) [NSApp sendAction: _action to: _target from: self];
}

- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount
{
  [self clickRow: row count: clickCount modifiers: 0];
}

- (void)clickRow:(NSInteger)row count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)m
{
  if (_allowsMultipleSelection && clickCount < 2 && (m & NSEventModifierFlagShift)) [self tr_selectRangeTo: row notify: YES];
  else if (_allowsMultipleSelection && clickCount < 2 && TRToggleModifier(m)) [self tr_toggle: row notify: YES];
  else if (!(clickCount >= 2 && [_selection containsObject: [self tr_keyAtRow: row] ?: [NSNull null]] && [_selection count] > 1))
    [self tr_select: row notify: YES];   /* a double click on a selected row keeps a multiple selection */
  if (clickCount >= 2) [self tr_open: row];
}

- (void)rowView:(TRTableRowView *)rowView clicked:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  NSInteger row = [_body indexOfItemView: rowView];
  if (row == NSNotFound) return;
  [self clickRow: row count: [event clickCount] modifiers: [event modifierFlags]];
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

- (void)keyDown:(NSEvent *)event
{
  id moving = gTRDrags ? [self focusedKey] ?: [self selectedKey] : nil;
  if (moving != nil && TRDragMoveKey(self, moving, event))
    {
      [self tr_scrollTo: [self tr_rowOfKey: moving]];   /* it stays in sight where it went */
      return;
    }
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags];
  NSInteger n = (NSInteger)[_arranged count];
  NSInteger f = [self tr_rowOfKey: _focusKey];
  if (f == NSNotFound) f = [self selectedRow];
  NSInteger target = NSNotFound;
  switch (c)
    {
    case NSDownArrowFunctionKey: if (n) target = f == NSNotFound ? 0 : MIN(f + 1, n - 1); break;
    case NSUpArrowFunctionKey: if (n) target = f == NSNotFound ? n - 1 : MAX(f - 1, 0); break;
    case NSHomeFunctionKey: if (n) target = 0; break;
    case NSEndFunctionKey: if (n) target = n - 1; break;
    case NSPageDownFunctionKey: if (n) target = f == NSNotFound ? 0 : MIN(f + [self tr_rowsPerPage], n - 1); break;
    case NSPageUpFunctionKey: if (n) target = f == NSNotFound ? 0 : MAX(f - [self tr_rowsPerPage], 0); break;
    case ' ':
      if (f != NSNotFound && _allowsSelection)
        {
          if (_allowsMultipleSelection) [self tr_toggle: f notify: YES];
          else [self tr_select: f notify: YES];
          return;
        }
      break;
    case 'a': case 'A':
      if (TRToggleModifier(m) && _allowsMultipleSelection) { [self selectAll: nil]; return; }
      break;
    case NSCarriageReturnCharacter: case NSEnterCharacter: case NSNewlineCharacter:
      {
        NSInteger r = [_selection containsObject: _focusKey ?: [NSNull null]] ? f : [self selectedRow];
        if (r != NSNotFound) { [self tr_open: r]; return; }
      }
      break;
    case 0x1b:
      if ([_selection count]) { [self tr_setSelection: [NSOrderedSet orderedSet] notify: YES]; return; }
      break;
    }
  if (target != NSNotFound)
    {
      if (_allowsMultipleSelection && (m & NSEventModifierFlagShift)) [self tr_selectRangeTo: target notify: YES];
      else if (_allowsMultipleSelection && TRToggleModifier(m)) [self tr_focus: target];
      else [self tr_select: target notify: YES];
      return;
    }
  [super keyDown: event];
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
