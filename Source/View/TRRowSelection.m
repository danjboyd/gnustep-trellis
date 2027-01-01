/* TRRowSelection.m - see TRRowSelection+Internal.h.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRRowSelection+Internal.h"
#import "TRAppKitCompat.h"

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

@implementation TRRowSelection
{
  NSMutableOrderedSet *_keys;
}

- (instancetype)init
{
  self = [super init];
  if (self) { _keys = [NSMutableOrderedSet orderedSet]; allows = YES; }
  return self;
}

- (NSUInteger)count { return [_keys count]; }
- (BOOL)contains:(id)key { return key != nil && [_keys containsObject: key]; }

- (NSArray *)keys
{
  NSMutableArray *a = [NSMutableArray arrayWithCapacity: [_keys count]];
  NSInteger n = [_keys count] ? [host tr_rowCount] : 0;
  for (NSInteger i = 0; i < n && [a count] < [_keys count]; i++)
    {
      id k = [host tr_keyAtRow: i];
      if ([self contains: k]) [a addObject: k];
    }
  return a;
}

- (id)key
{
  if ([_keys count] == 0) return nil;
  if ([self contains: focusKey]) return focusKey;
  NSInteger n = [host tr_rowCount];
  for (NSInteger i = 0; i < n; i++)
    {
      id k = [host tr_keyAtRow: i];
      if ([self contains: k]) return k;
    }
  return [_keys firstObject];
}

- (NSInteger)row { return [host tr_rowOfKey: [self key]]; }

/* Every change goes through here: KVO, the rows' look, and the action
   when the user made it. */
- (void)set:(NSOrderedSet *)keys notify:(BOOL)notify
{
  id<TRRowSelectionHost> h = host;
  BOOL changed = ![[keys set] isEqualToSet: [_keys set]];
  if (changed)
    {
      [h tr_selectionWillChange];
      _keys = [keys mutableCopy];
      [h tr_selectionDidChange];
    }
  [h tr_restyleVisibleRows];
  if (changed && notify) [h tr_selectionChangedByUser];
}

- (void)setKeys:(NSArray *)keys
{
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  for (id k in keys) if ([host tr_rowOfKey: k] != NSNotFound) [s addObject: k];
  if (!multiple && [s count] > 1) s = [NSMutableOrderedSet orderedSetWithObject: [s firstObject]];
  if ([s count]) focusKey = anchorKey = [s lastObject];
  [self set: s notify: NO];
}

- (void)setMultiple:(BOOL)yn
{
  multiple = yn;
  if (!yn && [_keys count] > 1) [self set: [NSOrderedSet orderedSetWithObject: [self key]] notify: NO];
  [host tr_restyleVisibleRows];
}

- (void)prune
{
  if ([_keys count] == 0) return;
  NSInteger n = [host tr_rowCount];
  NSMutableSet *present = [NSMutableSet setWithCapacity: (NSUInteger)n];
  for (NSInteger i = 0; i < n; i++) { id k = [host tr_keyAtRow: i]; if (k) [present addObject: k]; }
  NSMutableOrderedSet *kept = [_keys mutableCopy];
  for (id k in _keys) if (![present containsObject: k]) [kept removeObject: k];
  if ([kept count] != [_keys count]) [self set: kept notify: NO];
  if (focusKey && ![present containsObject: focusKey]) focusKey = nil;
  if (anchorKey && ![present containsObject: anchorKey]) anchorKey = nil;
}

- (void)select:(NSInteger)row notify:(BOOL)notify
{
  if (!allows) return;
  id key = [host tr_keyAtRow: row];
  focusKey = anchorKey = key;
  [self set: key ? [NSOrderedSet orderedSetWithObject: key] : [NSOrderedSet orderedSet] notify: notify];
  [host tr_goToRow: row];
}

/* The rows from the anchor to this one. */
- (void)selectTo:(NSInteger)row
{
  NSInteger a = [host tr_rowOfKey: anchorKey];
  if (a == NSNotFound) { [self select: row notify: YES]; return; }
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  for (NSInteger i = MIN(a, row); i <= MAX(a, row); i++)
    {
      id k = [host tr_canSelectRow: i] ? [host tr_keyAtRow: i] : nil;
      if (k) [s addObject: k];
    }
  focusKey = [host tr_keyAtRow: row];
  [self set: s notify: YES];
  [host tr_goToRow: row];
}

- (void)toggle:(NSInteger)row
{
  id key = [host tr_keyAtRow: row];
  if (key == nil || !allows) return;
  NSMutableOrderedSet *s = [_keys mutableCopy];
  if ([s containsObject: key]) [s removeObject: key]; else [s addObject: key];
  focusKey = anchorKey = key;
  [self set: s notify: YES];
  [host tr_goToRow: row];
}

- (void)focus:(NSInteger)row
{
  id key = [host tr_keyAtRow: row];
  if (key == nil) return;
  focusKey = key;
  [host tr_restyleVisibleRows];
  [host tr_goToRow: row];
}

- (void)selectAll
{
  if (!allows || !multiple) return;
  NSMutableOrderedSet *s = [NSMutableOrderedSet orderedSet];
  NSInteger n = [host tr_rowCount];
  for (NSInteger i = 0; i < n; i++)
    {
      id k = [host tr_canSelectRow: i] ? [host tr_keyAtRow: i] : nil;
      if (k) [s addObject: k];
    }
  [self set: s notify: YES];
}

- (BOOL)click:(NSInteger)row count:(NSInteger)clickCount modifiers:(NSEventModifierFlags)m
{
  if (multiple && clickCount < 2 && (m & NSEventModifierFlagShift)) { [self selectTo: row]; return YES; }
  if (multiple && clickCount < 2 && TRToggleModifier(m)) { [self toggle: row]; return YES; }
  /* A double click on a selected row keeps a multiple selection. */
  if (!(clickCount >= 2 && [_keys count] > 1 && [self contains: [host tr_keyAtRow: row]])) [self select: row notify: YES];
  return NO;
}

/* The row n places from f, or the first past it (then before it) that can
   be selected. */
- (NSInteger)rowFrom:(NSInteger)f by:(NSInteger)n
{
  id<TRRowSelectionHost> h = host;
  NSInteger last = [h tr_rowCount] - 1, to = MAX(0, MIN(f + n, last)), way = n < 0 ? -1 : 1;
  for (NSInteger i = to; i >= 0 && i <= last; i += way) if ([h tr_canSelectRow: i]) return i;
  for (NSInteger i = to - way; i >= 0 && i <= last; i -= way) if ([h tr_canSelectRow: i]) return i;
  return NSNotFound;
}

- (BOOL)takesKey:(NSEvent *)event
{
  id<TRRowSelectionHost> h = host;
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags];
  NSInteger n = [h tr_rowCount];
  NSInteger f = [h tr_rowOfKey: focusKey];
  if (f == NSNotFound) f = [self row];
  BOOL none = f == NSNotFound;
  NSInteger target = NSNotFound, step = [h tr_stepForKey: c];
  if (step != 0)
    {
      if (n == 0) return NO;
      if (none) target = step > 0 ? [self rowFrom: 0 by: 0] : [self rowFrom: n - 1 by: 0];
      else target = (f + step < 0 || f + step >= n) && ABS(step) > 1 ? f : [self rowFrom: f by: step];
    }
  else
    {
      switch (c)
        {
        case NSHomeFunctionKey: if (n) target = [self rowFrom: 0 by: 0]; break;
        case NSEndFunctionKey: if (n) target = [self rowFrom: n - 1 by: 0]; break;
        case NSPageDownFunctionKey: if (n) target = none ? [self rowFrom: 0 by: 0] : [self rowFrom: f by: [h tr_rowsPerPage]]; break;
        case NSPageUpFunctionKey: if (n) target = none ? [self rowFrom: 0 by: 0] : [self rowFrom: f by: -[h tr_rowsPerPage]]; break;
        case ' ':
          if (none || !allows) break;
          if (![h tr_canSelectRow: f]) return YES;
          if (multiple) [self toggle: f];
          else [self select: f notify: YES];
          return YES;
        case 'a': case 'A':
          if (!TRToggleModifier(m) || !multiple) break;
          [self selectAll];
          return YES;
        case NSCarriageReturnCharacter: case NSEnterCharacter: case NSNewlineCharacter:
          {
            /* Held down it opens once: the repeats are taken, and do nothing. */
            NSInteger r = [self contains: focusKey] ? f : [self row];
            if (r != NSNotFound && [event isARepeat]) return YES;
            return r != NSNotFound && [h tr_openRow: r];
          }
        case 0x1b:
          if ([_keys count] == 0) break;
          [self set: [NSOrderedSet orderedSet] notify: YES];
          return YES;
        }
    }
  if (target == NSNotFound) return NO;
  if (multiple && (m & NSEventModifierFlagShift)) [self selectTo: target];
  else if (multiple && TRToggleModifier(m)) [self focus: target];
  else [self select: target notify: YES];
  return YES;
}
@end
