/* TRListSelection.m - see TRListSelection.h.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <objc/runtime.h>
#import "TRListSelection+Internal.h"
#import "TRRowSelection+Internal.h"
#import "TRAppKitCompat.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRVirtualBox.h"

BOOL gTRListSelections = NO;

NSString *TRRoleNameOfView(NSView *v);     /* TRRoles.m */
NSArray<NSArray *> *TREachRows(NSView *view);     /* TRRegion.m */

@interface TRVirtualBox (TRListSelection)
- (BOOL)tr_itemHasListRow:(NSInteger)index;
- (BOOL)tr_canSelectItem:(NSInteger)index;
- (void)relinkKeyViews;
@end
@interface TRBoxView (TRListSelection)
- (BOOL)isEnabled;
- (void)tr_press:(BOOL)opens;
@end

/* One list's rows. */
@interface TRListRows : NSObject <TRRowSelectionHost>
{
@public
  __weak NSView *list;
  TRVirtualBox * __weak box;      /* the list, if it's a <virtual> */
  TRRowSelection *rows;
  SEL action;
  __weak id target;
  /* A <row-list>'s rows and their keys, and the row Tab stops at, for one
     click or key, or while the window asks every row in turn. */
  NSArray<NSView *> *views;
  NSArray *keys;
  __weak NSView *stop;
  BOOL stopKnown;
  BOOL going;                     /* the keyboard is on its way to a row */
}
@end

static char kTRListRowsKey;

static BOOL TRIsRow(NSView *v) { return [TRRoleNameOfView(v) isEqualToString: @"list-row"]; }

static void TRCollectRows(NSView *v, NSMutableArray *out)
{
  for (NSView *s in [v subviews])
    {
      if (TRIsRow(s)) [out addObject: s];
      else if (objc_getAssociatedObject(s, &kTRListRowsKey) == nil) TRCollectRows(s, out);
    }
}

@implementation TRListRows

- (NSArray<NSView *> *)views
{
  if (views == nil)
    {
      NSMutableArray *a = [NSMutableArray array];
      if (list) TRCollectRows(list, a);
      views = a;
    }
  return views;
}

/* Look afresh. */
- (void)forget
{
  views = keys = nil;
  stop = nil;
  stopKnown = NO;
}

/* Each row's key, or NSNull: its <each>'s, else its arg= or data-key=. */
- (NSArray *)keys
{
  if (keys) return keys;
  NSMapTable *each = [NSMapTable strongToStrongObjectsMapTable];
  NSMutableArray *out = [NSMutableArray array];
  for (NSView *v in [self views])
    {
      id k = nil;
      for (NSView *p = v; k == nil && p != nil && p != list; p = [p superview])
        {
          if ((k = [each objectForKey: p])) break;
          for (NSArray *e in TREachRows(p)) for (NSView *in in e[1]) [each setObject: e[0] forKey: in];
          k = [each objectForKey: p];
        }
      [out addObject: k ?: [v tr_actionArgument] ?: [NSNull null]];
    }
  return keys = out;
}

- (NSInteger)rowOfView:(NSView *)v
{
  if (box) return [box indexOfItemView: v];
  NSUInteger i = [[self views] indexOfObjectIdenticalTo: v];
  return i == NSNotFound ? NSNotFound : (NSInteger)i;
}

- (NSView *)viewOfRow:(NSInteger)row
{
  if (box == nil) return row >= 0 && row < [self tr_rowCount] ? [self views][(NSUInteger)row] : nil;
  NSView *v = [box viewForItemAtIndex: row];
  if (v == nil || TRIsRow(v)) return v;
  NSMutableArray *in = [NSMutableArray array];
  TRCollectRows(v, in);
  return [in firstObject];
}

- (NSInteger)tr_rowCount { return box ? [box.dataSource numberOfItemsInVirtualBox: box] : (NSInteger)[[self views] count]; }

- (id)tr_keyAtRow:(NSInteger)row
{
  if (row < 0 || row >= [self tr_rowCount]) return nil;
  if (box == nil) { id k = [self keys][(NSUInteger)row]; return k == [NSNull null] ? nil : k; }
  id<TRVirtualDataSource> ds = box.dataSource;
  return [ds respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)] ? [ds virtualBox: box keyForItemAtIndex: row] : nil;
}

- (NSInteger)tr_rowOfKey:(id)key
{
  if (key == nil) return NSNotFound;
  if (box) return [box indexOfItemWithKey: key];
  NSUInteger i = [[self keys] indexOfObject: key];
  return i == NSNotFound ? NSNotFound : (NSInteger)i;
}

- (BOOL)tr_canSelectRow:(NSInteger)row
{
  if (box)
    {
      if (![box tr_itemHasListRow: row]) return NO;
      TRBoxView *v = (TRBoxView *)[self viewOfRow: row];
      if (v != nil && TRIsRow(v) && ![v isEnabled]) return NO;
      return [box tr_canSelectItem: row];
    }
  NSView *view = [self viewOfRow: row];
  if (TRIsRow(view) && ![(TRBoxView *)view isEnabled]) return NO;
  for (NSView *p = view; p != nil && p != list; p = [p superview]) if ([p isHidden]) return NO;
  return YES;
}

- (NSInteger)tr_stepForKey:(unichar)c
{
  BOOL grid = box.mode == TRVirtualModeGrid && box != nil, across = grid || box.scrollsHorizontally;
  NSInteger line = grid ? MAX(1, box.virtualLayout.columnCount) : box.scrollsHorizontally ? 0 : 1, next = 1;
  if (grid && box.scrollsHorizontally) { next = line; line = 1; }   /* down a column, then to the next */
  switch (c)
    {
    case NSDownArrowFunctionKey: return line;
    case NSUpArrowFunctionKey: return -line;
    case NSRightArrowFunctionKey: return across ? next : 0;
    case NSLeftArrowFunctionKey: return across ? -next : 0;
    default: return 0;
    }
}

- (NSInteger)tr_rowsPerPage
{
  if (box) return MAX(1, (NSInteger)box.visibleRange.length - 1);
  NSInteger n = 0;
  for (NSView *v in [self views]) if (NSHeight([v visibleRect]) >= NSHeight([v bounds]) / 2 && ![v isHidden]) n++;
  return MAX(1, n - 1);
}

- (void)tr_selectionWillChange
{
  [list willChangeValueForKey: @"tr_selectedKeys"];
  [list willChangeValueForKey: @"tr_selectedKey"];
}
- (void)tr_selectionDidChange
{
  [list didChangeValueForKey: @"tr_selectedKey"];
  [list didChangeValueForKey: @"tr_selectedKeys"];
}
- (void)tr_selectionChangedByUser
{
  if (action) [NSApp sendAction: action to: target from: list];
}

- (void)style:(NSView *)row key:(id)key
{
  if (row == nil) return;
  BOOL on = [rows contains: key], was = [[row tr_roleValueForProp: @"selected"] isEqualToString: @"yes"];
  if (on != was) [row tr_setRoleValue: on ? @"yes" : @"no" forProp: @"selected"];
#ifndef GNUSTEP
  [row setAccessibilitySelected: on];
#endif
}

- (void)tr_restyleVisibleRows
{
  if (box == nil)
    {
      for (NSInteger i = 0; i < [self tr_rowCount]; i++) [self style: [self viewOfRow: i] key: [self tr_keyAtRow: i]];
      return;
    }
  NSIndexSet *shown = [box realizedIndexes];
  NSInteger n = [self tr_rowCount];
  for (NSUInteger i = [shown firstIndex]; i != NSNotFound && (NSInteger)i < n; i = [shown indexGreaterThanIndex: i])
    [self style: [self viewOfRow: (NSInteger)i] key: [self tr_keyAtRow: (NSInteger)i]];
}

/* The keyboard goes with it, if a row of the list has it. */
- (void)tr_goToRow:(NSInteger)row
{
  if (box) [box scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
  NSView *v = [self viewOfRow: row];
  if (v == nil) return;
  if (box == nil) [v scrollRectToVisible: [v bounds]];
  NSWindow *w = [v window];
  NSResponder *now = [w firstResponder];
  if (now == v || !TRIsRow((NSView *)now) || ![(NSView *)now isDescendantOf: list]) return;
  going = YES;
  [w makeFirstResponder: v];
  going = NO;
  [box relinkKeyViews];
}

- (BOOL)tr_openRow:(NSInteger)row
{
  if (box) [box scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
  TRBoxView *v = (TRBoxView *)[self viewOfRow: row];
  if (v == nil) return NO;
  [v tr_press: YES];
  return YES;
}

/* The row the keyboard was on, else the first selected one, else the
   first: of those in sight, in a <virtual>. */
- (NSView *)tabStop
{
  if (stopKnown) return stop;
  NSInteger n = [self tr_rowCount], from = 0, to = n;
  if (box)
    {
      NSRange shown = box.visibleRange;
      from = (NSInteger)shown.location;
      to = MIN(n, (NSInteger)NSMaxRange(shown));
    }
  NSInteger at = [self tr_rowOfKey: rows->focusKey];
  if (at < from || at >= to || ![self tr_canSelectRow: at]) at = NSNotFound;
  for (NSInteger i = from; at == NSNotFound && [rows count] && i < to; i++)
    if ([rows contains: [self tr_keyAtRow: i]] && [self tr_canSelectRow: i]) at = i;
  for (NSInteger i = from; at == NSNotFound && i < to; i++) if ([self tr_canSelectRow: i]) at = i;
  stop = at == NSNotFound ? nil : [self viewOfRow: at];
  stopKnown = YES;
  /* Until the run loop's next turn: rows can be hidden and scrolled. */
  [self performSelector: @selector(forget) withObject: nil afterDelay: 0
                inModes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]];
  return stop;
}
@end

/* ---- */

static TRListRows *TRRowsOfList(NSView *list) { return list ? objc_getAssociatedObject(list, &kTRListRowsKey) : nil; }

static TRListRows *TRRowsOver(NSView *v)
{
  for (; v != nil; v = [v superview]) { TRListRows *r = TRRowsOfList(v); if (r) return r; }
  return nil;
}
/* The rows a view is among, looked at afresh. */
static TRListRows *TRRowsAround(NSView *v)
{
  TRListRows *r = TRRowsOver(v);
  [r forget];
  return r;
}

void TRListSelectionSet(NSView *list, BOOL multiple, SEL action, id target)
{
  gTRListSelections = YES;
  TRListRows *r = [TRListRows new];
  r->list = list;
  r->box = [list isKindOfClass: [TRVirtualBox class]] ? (TRVirtualBox *)list : nil;
  r->rows = [TRRowSelection new];
  r->rows->host = r;
  r->rows->multiple = multiple;
  r->action = action;
  r->target = target;
  objc_setAssociatedObject(list, &kTRListRowsKey, r, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

BOOL TRListSelectionHasRow(NSView *row) { return TRIsRow(row) && TRRowsOver(row) != nil; }

BOOL TRListSelectionClick(TRBoxView *row, NSEvent *event)
{
  TRListRows *r = TRIsRow(row) ? TRRowsAround(row) : nil;
  NSInteger i = r ? [r rowOfView: row] : NSNotFound;
  if (i == NSNotFound) return NO;
  return [r->rows click: i count: event ? [event clickCount] : 1 modifiers: event ? [event modifierFlags] : 0];
}

BOOL TRListSelectionKey(TRBoxView *row, NSEvent *event)
{
  if ([event modifierFlags] & NSEventModifierFlagOption) return NO;   /* it moves a row (reorder-action=) */
  TRListRows *r = TRIsRow(row) ? TRRowsAround(row) : nil;
  if (r == nil) return NO;
  NSString *c = [event charactersIgnoringModifiers];
  BOOL space = [c isEqualToString: @" "];
  BOOL taken = [r->rows takesKey: event];
  /* Space on a row is a click too, where it's the only one selected. */
  return taken && !(space && !r->rows->multiple);
}

BOOL TRListSelectionTakesAll(NSView *row)
{
  TRListRows *r = TRIsRow(row) ? TRRowsOver(row) : nil;
  return r != nil && r->rows->multiple;
}
void TRListSelectionAll(NSView *row) { [TRRowsAround(row)->rows selectAll]; }

void TRListSelectionFocused(NSView *row)
{
  TRListRows *r = TRIsRow(row) ? TRRowsAround(row) : nil;
  NSInteger i = r && !r->going ? [r rowOfView: row] : NSNotFound;
  if (i != NSNotFound) r->rows->focusKey = [r tr_keyAtRow: i];
}

NSView *TRListSelectionRowNear(NSView *row)
{
  TRListRows *r = TRIsRow(row) ? TRRowsAround(row) : nil;
  NSInteger i = r ? [r rowOfView: row] : NSNotFound;
  if (i != NSNotFound) i = [r->rows rowFrom: i by: 0];
  return (i != NSNotFound ? [r viewOfRow: i] : nil) ?: [r tabStop];
}

BOOL TRListSelectionIsTabStop(NSView *row)
{
  return [[row window] firstResponder] == row || [TRRowsOver(row) tabStop] == row;
}

void TRListSelectionRowsChanged(NSView *view)
{
  TRListRows *r = TRRowsAround(view);
  if (r == nil || ([r->rows count] == 0 && r->box == nil && r->rows->focusKey == nil)) return;
  [r->rows prune];
  [r tr_restyleVisibleRows];
}

void TRListSelectionStyleItem(NSView *list, NSView *item, NSInteger index)
{
  TRListRows *r = TRRowsOfList(list);
  if (r == nil) return;
  NSView *row = item;
  if (!TRIsRow(row))
    {
      NSMutableArray *in = [NSMutableArray array];
      TRCollectRows(item, in);
      row = [in firstObject];
    }
  [r style: row key: [r tr_keyAtRow: index]];
}

@implementation NSView (TRListSelection)
- (NSArray *)tr_selectedKeys
{
  TRListRows *r = TRRowsOfList(self);
  [r forget];
  return r ? [r->rows keys] : @[];
}
- (void)setTr_selectedKeys:(NSArray *)keys
{
  TRListRows *r = TRRowsOfList(self);
  [r forget];
  [r->rows setKeys: keys];
}
- (id)tr_selectedKey
{
  TRListRows *r = TRRowsOfList(self);
  [r forget];
  return r ? [r->rows key] : nil;
}
- (void)setTr_selectedKey:(id)key { self.tr_selectedKeys = key ? @[ key ] : @[]; }
@end
