/* TRTableView.m - <table>: a header row and a TRVirtualBox of rows. */

#import "TRTableView.h"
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

/* A row: its cells, one per column. A click selects it (the labels in it
   pass mouse-downs up). */
@interface TRTableRowView : TRBoxView
{
@public
  __weak TRTableView *table;
  NSMutableArray<NSView *> *cells;   /* each cell's content */
  BOOL selected;
}
@end

@interface TRTableView () <TRVirtualDataSource>
- (void)rowView:(TRTableRowView *)row clicked:(NSEvent *)event;
@end

@implementation TRTableRowView
- (void)mouseDown:(NSEvent *)event { [table rowView: self clicked: event]; }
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
   rather than -localizedStandardCompare:, which gnustep-base 1.31 lacks. */
static NSComparisonResult TRStandardCompare(NSString *a, NSString *b)
{
  return [a compare: b
            options: NSCaseInsensitiveSearch | NSNumericSearch
              range: NSMakeRange(0, [a length])
             locale: [NSLocale currentLocale]];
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

@implementation TRTableView
{
  NSArray<TRTableColumn *> *_columns;
  TRBoxView *_header;
  TRVirtualBox *_body;
  NSMutableDictionary<NSString *, NSView *> *_arrows;   /* column id -> its sort arrow */
  NSArray *_items, *_arranged;
  CGFloat _scrollerInset, _scrollerInsetRight;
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
  _header = [TRBoxView boxWithStyle: kTRRowStyle];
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
          [ic setToolTip: c.title];
          ic.tr_accessibilityLabel = c.title;
          [hc addSubview: ic style: @"width: 14px; height: 14px; flex-shrink: 0"];
          [hc setToolTip: c.title];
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
          if ([c.iconName length] == 0) [hc setToolTip: [NSString stringWithFormat: @"Sort by %@", c.title]];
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
  [self tr_styleRow: row selected: _selectedKey != nil && [[self keyForItem: item] isEqual: _selectedKey]];
}

/* Selected: the accent fill with its text colour (a theme's selection
   colours can be white on white in GNUstep's default theme), on every
   label in the row; each label's own colour comes back after. */
static void TRCollectLabels(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v isEditable]) { [out addObject: v]; return; }
  for (NSView *s in [v subviews]) TRCollectLabels(s, out);
}

- (void)tr_styleRow:(TRTableRowView *)row selected:(BOOL)sel
{
  if (row->selected == sel) return;
  row->selected = sel;
  [row setStyleDeclarations: sel ? [kTRRowStyle stringByAppendingString: @"; background-color: AccentColor; border-radius: 6px"]
                                 : kTRRowStyle];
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
  [[_body realizedIndexes] enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
    NSView *v = [_body viewForItemAtIndex: (NSInteger)i];
    if ([v isKindOfClass: [TRTableRowView class]] && i < [_arranged count])
      [self tr_styleRow: (TRTableRowView *)v selected: _selectedKey != nil && [[self keyForItem: _arranged[i]] isEqual: _selectedKey]];
  }];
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

- (void)tr_rearrange
{
  TRTableColumn *c = _sortColumn ? [self tr_column: _sortColumn] : nil;
  if (c == nil || [c.sortKey length] == 0 || _sortsInApp)
    _arranged = _items;
  else
    {
      /* Stable: equal values keep the app's order. */
      NSMutableArray *idx = [NSMutableArray arrayWithCapacity: [_items count]];
      for (NSUInteger i = 0; i < [_items count]; i++) [idx addObject: @(i)];
      NSString *key = c.sortKey;
      BOOL asc = _sortAscending;
      NSArray *items = _items;
      [idx sortUsingComparator: ^NSComparisonResult (NSNumber *x, NSNumber *y) {
        NSComparisonResult r = TRCompareValues(TRTableValue(items[[x unsignedIntegerValue]], key),
                                               TRTableValue(items[[y unsignedIntegerValue]], key));
        if (!asc) r = -r;
        return r != NSOrderedSame ? r : [x compare: y];
      }];
      NSMutableArray *out = [NSMutableArray arrayWithCapacity: [idx count]];
      for (NSNumber *n in idx) [out addObject: items[[n unsignedIntegerValue]]];
      _arranged = out;
    }
  /* A selected item that went away: no selection. */
  if (_selectedKey != nil && [self tr_rowOfKey: _selectedKey] == NSNotFound) _selectedKey = nil;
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
  else { _sortColumn = [ident copy]; _sortAscending = YES; }
  [self tr_updateArrows];
  [self tr_rearrange];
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

- (NSInteger)selectedRow { return [self tr_rowOfKey: _selectedKey]; }

- (id)selectedItem
{
  NSInteger r = [self selectedRow];
  return r == NSNotFound ? nil : _arranged[(NSUInteger)r];
}

- (void)setSelectedKey:(id)key
{
  _selectedKey = (key != nil && [self tr_rowOfKey: key] != NSNotFound) ? key : nil;
  [self tr_restyleVisibleRows];
}

- (void)tr_select:(NSInteger)row notify:(BOOL)notify
{
  if (!_allowsSelection) return;
  id key = (row >= 0 && row < (NSInteger)[_arranged count]) ? [self keyForItem: _arranged[(NSUInteger)row]] : nil;
  BOOL changed = !((key == nil && _selectedKey == nil) || [key isEqual: _selectedKey]);
  _selectedKey = key;
  [self tr_restyleVisibleRows];
  if (row >= 0 && row < (NSInteger)[_arranged count])
    [_body scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
  if (changed && notify && _selectionAction && _target) [NSApp sendAction: _selectionAction to: _target from: self];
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
  [self tr_select: row notify: YES];
  if (clickCount >= 2) [self tr_open: row];
}

- (void)rowView:(TRTableRowView *)rowView clicked:(NSEvent *)event
{
  [[self window] makeFirstResponder: self];
  NSInteger row = [_body indexOfItemView: rowView];
  if (row == NSNotFound) return;
  [self clickRow: row count: [event clickCount]];
}

/* ---- Keyboard: the table is one Tab stop; the selection moves in it. ---- */

- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return ![self isHiddenOrHasHiddenAncestor]; }

- (void)keyDown:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSInteger n = (NSInteger)[_arranged count], r = [self selectedRow];
  switch (c)
    {
    case NSDownArrowFunctionKey: if (n) [self tr_select: r == NSNotFound ? 0 : MIN(r + 1, n - 1) notify: YES]; return;
    case NSUpArrowFunctionKey: if (n) [self tr_select: r == NSNotFound ? n - 1 : MAX(r - 1, 0) notify: YES]; return;
    case NSHomeFunctionKey: if (n) [self tr_select: 0 notify: YES]; return;
    case NSEndFunctionKey: if (n) [self tr_select: n - 1 notify: YES]; return;
    case NSCarriageReturnCharacter: case NSEnterCharacter: case NSNewlineCharacter:
      if (r != NSNotFound) { [self tr_open: r]; return; }
      break;
    case 0x1b:
      if (_selectedKey != nil) { [self tr_select: -1 notify: YES]; return; }
      break;
    }
  [super keyDown: event];
}

/* ---- Layout: the header's columns line up with the rows' when the
   body shows a vertical scroller (it takes width from the rows only, on
   the right or, in GNUstep's default theme, on the left). */

- (void)layoutTrellis
{
  [super layoutTrellis];
  NSRect clip = [[_body contentView] frame];
  CGFloat left = MAX(0, NSMinX(clip)), right = MAX(0, NSWidth([_body frame]) - NSMaxX(clip));
  if (fabs(left - _scrollerInset) > 0.5 || fabs(right - _scrollerInsetRight) > 0.5)
    {
      _scrollerInset = left;
      _scrollerInsetRight = right;
      [_header setStyleDeclarations: [kTRRowStyle stringByAppendingFormat: @"; padding-left: %gpx; padding-right: %gpx",
                                                                          10 + left, 10 + right]];
      [super layoutTrellis];
    }
}
@end
