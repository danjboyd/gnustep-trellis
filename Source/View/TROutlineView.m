/* TROutlineView.m - see TROutlineView.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TROutlineView+Internal.h"
#import "TRTableView+Internal.h"
#import "TRBinding.h"
#import "TRIcon.h"
#import "TRRoles.h"
#import "TRMarkup+Internal.h"

/* The chevron; its row's click otherwise selects. */
@interface TROutlineDisclosure : TRBoxView
{
@public
  __weak TROutlineView *outline;
  __weak TRTableRowView *row;
  TRIconImageView *icon;
  int look;                  /* what it shows, to leave it alone while it's the same */
}
@end

@interface TROutlineView ()
- (void)disclosureClicked:(TROutlineDisclosure *)d;
@end

@implementation TROutlineDisclosure
- (NSView *)hitTest:(NSPoint)p { return [super hitTest: p] != nil && ![icon isHidden] ? self : nil; }
- (void)mouseDown:(NSEvent *)event { (void)event; [outline disclosureClicked: self]; }
@end

static id TRItemValue(id item, NSString *path)
{
  if (item == nil || [path length] == 0) return nil;
  @try { return [item valueForKeyPath: path]; }
  @catch (NSException *x) { return nil; }
}

@implementation TROutlineView
{
  NSArray<NSNumber *> *_levels;                 /* of each row */
  NSSet *_expanded;
  NSMapTable *_watched;                         /* open item -> its children's observer */
  NSMapTable<TRTableRowView *, TROutlineDisclosure *> *_disclosures;
  CGFloat _indent;
  BOOL _soon, _toldTwice;
}

+ (instancetype)outlineWithTemplate:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)document
{
  TRTableColumn *c = [TRTableColumn new];
  c.identifier = @"item";
  c.templateElement = element;
  c.document = document;
  return [self tableWithColumns: @[ c ]];
}

- (void)tr_setUpWithColumns:(NSArray<TRTableColumn *> *)columns
{
  _levels = @[];
  _expanded = [NSSet set];
  _childrenKeyPath = @"children";
  _disclosures = [NSMapTable weakToWeakObjectsMapTable];
  NSString *indent = TRKindDirective(@"outline", @"default", @"indent");
  _indent = [indent length] ? [indent doubleValue] : 16;
  [super tr_setUpWithColumns: columns];
  [self setHidden: YES forSubview: self.headerView];
  [self.bodyView tr_setCollectionRole: @"outline"];
  TRTableColumn *c = columns[0];
  if ([c.document tr_isSticky: c.templateElement.children[0]])
    [self.bodyView tr_setSticky: YES forKind: self.bodyView.defaultTemplate];
}

/* ---- Rows ---- */

- (NSArray *)tr_childrenOf:(id)item
{
  id c = TRItemValue(item, _childrenKeyPath);
  return [c isKindOfClass: [NSArray class]] ? c : @[];
}

- (BOOL)tr_canOpen:(id)item
{
  if ([_expandableKeyPath length]) return TRBindingTruthy(TRItemValue(item, _expandableKeyPath));
  return [[self tr_childrenOf: item] count] > 0;
}

- (NSArray *)tr_arrange
{
  NSMutableArray *rows = [NSMutableArray array], *levels = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  NSMapTable *watched = [NSMapTable strongToStrongObjectsMapTable];
  /* A stack, not recursion: a tree may be deep. Last pushed, first shown. */
  NSMutableArray *stack = [NSMutableArray array];
  void (^push)(NSArray *, NSInteger) = ^(NSArray *items, NSInteger level) {
    for (id item in [items reverseObjectEnumerator]) [stack addObject: @[ item, @(level) ]];
  };
  push(self.items, 0);
  __weak TROutlineView *weakSelf = self;
  while ([stack count])
    {
      id item = [stack lastObject][0];
      NSInteger level = [[stack lastObject][1] integerValue];
      [stack removeLastObject];
      id key = [self keyForItem: item];
      if (key == nil || [seen containsObject: key])
        {
          /* Also how a cycle ends: an item inside itself. */
          if (!_toldTwice) NSLog(@"Trellis: <outline>: an item %@; it's left out", key ? [NSString stringWithFormat: @"with the key \"%@\" is there twice", key] : @"has no key");
          _toldTwice = YES;
          continue;
        }
      [seen addObject: key];
      [rows addObject: item];
      [levels addObject: @(level)];
      if (![_expanded containsObject: key]) continue;
      NSValue *who = [NSValue valueWithNonretainedObject: item];
      id w = [_watched objectForKey: who]
        ?: TRBindingWatch(self, item, _childrenKeyPath, ^(NSView *v) { (void)v; [weakSelf tr_childrenChanged]; });
      if (w) [watched setObject: w forKey: who];
      push([self tr_childrenOf: item], level + 1);
    }
  _watched = watched;
  _levels = levels;
  return rows;
}

- (void)tr_childrenChanged
{
  if (_soon) return;
  _soon = YES;
  __weak TROutlineView *weakSelf = self;
  TRBindingSoon(self, TRTurnRegions, ^{ [weakSelf tr_rearrangeNow]; });
}
- (void)tr_rearrangeNow { _soon = NO; [self tr_rearrange]; }

- (TRTableRowView *)tr_makeRow
{
  TRTableRowView *row = [super tr_makeRow];
  TRBoxView *cell = (TRBoxView *)[[row subviews] firstObject];
  NSView *content = [row->cells firstObject];
  TROutlineDisclosure *d = [TROutlineDisclosure boxWithStyle: @"align-items: center; justify-content: center"];
  d->outline = self;
  d->row = row;
  d->look = -1;
  d->icon = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, 12, 12)];
  [d addSubview: d->icon style: @"width: 12px; height: 12px"];
  [content removeFromSuperview];
  [cell addSubview: d style: @""];
  [cell addSubview: content style: @"flex: 1 1 0px; min-width: 0"];
  [_disclosures setObject: d forKey: row];
  return row;
}

- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  [super virtualBox: box configureView: view atIndex: i];
  if ([view isKindOfClass: [TRTableRowView class]]) [self tr_showDisclosureOf: (TRTableRowView *)view atIndex: i];
}

- (BOOL)tr_virtualBox:(TRVirtualBox *)box isSectionAtIndex:(NSInteger)i
{
  return i < (NSInteger)[_levels count] && [_levels[(NSUInteger)i] integerValue] == 0;
}

- (void)tr_styleRow:(TRTableRowView *)row atIndex:(NSInteger)i
{
  [super tr_styleRow: row atIndex: i];
  [self tr_showDisclosureOf: row atIndex: i];
}

- (void)tr_showDisclosureOf:(TRTableRowView *)row atIndex:(NSInteger)i
{
  TROutlineDisclosure *d = [_disclosures objectForKey: row];
  if (d == nil || i < 0 || i >= (NSInteger)[_levels count]) return;
  id item = self.arrangedItems[(NSUInteger)i];
  NSInteger level = [_levels[(NSUInteger)i] integerValue];
  BOOL can = [self tr_canOpen: item], open = can && [_expanded containsObject: [self keyForItem: item]];
  BOOL rtl = [self tr_isRightToLeft];
  int look = (int)level * 16 + (can ? 1 : 0) + (open ? 2 : 0) + (row->selected ? 4 : 0) + (rtl ? 8 : 0);
  if (look == d->look) return;
  d->look = look;
  NSString *css = [NSString stringWithFormat: @"width: 16px; height: 16px; flex-shrink: 0; margin-inline-end: 4px; %@; margin-inline-start: %gpx",
                            TRKindCSS(@"outline", @"disclosure") ?: @"", _indent * level];
  [(TRBoxView *)[d superview] setStyleDeclarations: css forSubview: d];
  d->icon.iconName = open ? @"chevron-down" : @"chevron-right";
  d->icon.mirrored = rtl;
  d->icon.iconColor = row->selected ? TRColorFromCSS(@"AccentColorText") : nil;
  [d setHidden: !can forSubview: d->icon];
#ifndef GNUSTEP
  [row setAccessibilityRole: NSAccessibilityRowRole];
  [row setAccessibilitySubrole: NSAccessibilityOutlineRowSubrole];
  [row setAccessibilityDisclosureLevel: level];
  [row setAccessibilityDisclosed: open];
#endif
}

/* ---- Opening and closing ---- */

- (NSSet *)expandedKeys { return _expanded; }

- (void)setChildrenKeyPath:(NSString *)path { _childrenKeyPath = [path copy]; _watched = nil; [self tr_rearrange]; }
- (void)setExpandableKeyPath:(NSString *)path { _expandableKeyPath = [path copy]; [self tr_rearrange]; }

/* The rows closing takes away include the selected one, or the keyboard's:
   the nearest one around it that stays has it then. */
- (void)tr_setExpanded:(NSSet *)keys notify:(BOOL)notify
{
  if ([_expanded isEqualToSet: keys]) return;
  NSInteger at = [self tr_rowOfKey: self.focusedKey], stays = NSNotFound;
  if (at == NSNotFound) at = self.selectedRow;
  if (at != NSNotFound)
    {
      NSInteger level = [_levels[(NSUInteger)at] integerValue];
      for (NSInteger i = at - 1; i >= 0 && level > 0; i--)
        if ([_levels[(NSUInteger)i] integerValue] < level)
          {
            level = [_levels[(NSUInteger)i] integerValue];
            if (![keys containsObject: [self tr_keyAtRow: i]]) stays = i;
          }
    }
  if (stays != NSNotFound)
    {
      if ([self.selectedKeys count]) [self tr_select: stays notify: notify];
      else [self tr_focus: stays];
    }
  _expanded = [keys copy];
  [self tr_rearrange];
}

- (void)setExpandedKeys:(NSSet *)keys { [self tr_setExpanded: keys ?: [NSSet set] notify: NO]; }
- (BOOL)isKeyExpanded:(id)key { return key != nil && [_expanded containsObject: key]; }

- (NSInteger)levelOfKey:(id)key
{
  NSInteger r = [self tr_rowOfKey: key];
  return r == NSNotFound ? NSNotFound : [_levels[(NSUInteger)r] integerValue];
}

- (void)setKey:(id)key expanded:(BOOL)open
{
  if (key == nil || [self isKeyExpanded: key] == open) return;
  NSMutableSet *s = [_expanded mutableCopy];
  if (open) [s addObject: key]; else [s removeObject: key];
  [self tr_setExpanded: s notify: YES];
  if (_tr_expandedByUser) _tr_expandedByUser(key, open);
}

- (void)disclosureClicked:(TROutlineDisclosure *)d
{
  [[self window] makeFirstResponder: self];
  NSInteger i = d->row ? [self.bodyView indexOfItemView: d->row] : NSNotFound;
  id key = i == NSNotFound ? nil : [self tr_keyAtRow: i];
  [self setKey: key expanded: ![self isKeyExpanded: key]];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                    | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  if ((c != NSLeftArrowFunctionKey && c != NSRightArrowFunctionKey) || m != 0) { [super keyDown: event]; return; }
  NSInteger i = [self tr_rowOfKey: self.focusedKey];
  if (i == NSNotFound) i = self.selectedRow;
  if (i == NSNotFound) return;
  id key = [self tr_keyAtRow: i];
  NSInteger level = [_levels[(NSUInteger)i] integerValue], to = NSNotFound;
  BOOL can = [self tr_canOpen: self.arrangedItems[(NSUInteger)i]], open = can && [self isKeyExpanded: key];
  if ((c == NSRightArrowFunctionKey) != [self tr_isRightToLeft])
    {
      if (can && !open) [self setKey: key expanded: YES];
      else if (open && i + 1 < (NSInteger)[_levels count] && [_levels[(NSUInteger)i + 1] integerValue] > level) to = i + 1;
    }
  else if (open) [self setKey: key expanded: NO];
  else
    for (NSInteger j = i - 1; j >= 0 && to == NSNotFound; j--)
      if ([_levels[(NSUInteger)j] integerValue] < level) to = j;
  if (to == NSNotFound) return;
  if (self.allowsSelection) [self tr_select: to notify: YES]; else [self tr_focus: to];
}

@end
