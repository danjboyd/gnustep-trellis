/* TRScrolling.m - see TRScrolling.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRScrolling.h"

@interface TRScrollBox (TRScrollingPrivate)
- (BOOL)trellisLayingOutContent;
@end

/* Not a list that runs across: its first item is at the left either way. */
static BOOL TRFromTheRight(NSScrollView *v)
{
  return [v tr_isRightToLeft] && !([v isKindOfClass: [TRVirtualBox class]] && ((TRVirtualBox *)v).scrollsHorizontally);
}

@implementation NSScrollView (TrellisScrolling)

- (NSPoint)trellisMaximumScrollOffset
{
  NSSize all = [[self documentView] frame].size, shown = [[self contentView] bounds].size;
  return NSMakePoint(MAX(0, all.width - shown.width), MAX(0, all.height - shown.height));
}

- (NSPoint)trellisScrollOffset
{
  NSPoint p = [[self contentView] bounds].origin, max = [self trellisMaximumScrollOffset];
  if (TRFromTheRight(self)) p.x = max.x - p.x;
  if (![[self documentView] isFlipped]) p.y = max.y - p.y;
  return p;
}

- (void)setTrellisScrollOffset:(NSPoint)p
{
  if ([self isKindOfClass: [TRVirtualBox class]]) [(TRVirtualBox *)self updateVirtualContent];
  else if ([self isKindOfClass: [TRScrollBox class]] && ![(TRScrollBox *)self trellisLayingOutContent])
    [((TRScrollBox *)self).contentBox layoutTrellisIfNeeded];
  NSPoint max = [self trellisMaximumScrollOffset];
  p.x = MAX(0, MIN(p.x, max.x));
  p.y = MAX(0, MIN(p.y, max.y));
  if (TRFromTheRight(self)) p.x = max.x - p.x;
  if (![[self documentView] isFlipped]) p.y = max.y - p.y;
  [[self contentView] scrollToPoint: p];
  [self reflectScrolledClipView: [self contentView]];
}

@end

@implementation TRScrollBox (TrellisScrolling)

/* The view's place in the content; NO when it isn't there to be seen. */
- (BOOL)tr_place:(NSRect *)r ofIdentifier:(NSString *)identifier
{
  NSView *v = [TRLoader viewWithIdentifier: identifier inView: self.contentBox];
  if (v == nil) return NO;
  for (NSView *up = v; up != nil && up != self.contentBox; up = [up superview])
    if ([up isHidden]) return NO;
  *r = [self.contentBox convertRect: [v bounds] fromView: v];
  return YES;
}

- (NSString *)currentIdentifierAmong:(NSArray<NSString *> *)identifiers
{
  CGFloat y = [[self contentView] bounds].origin.y;
  CGFloat max = [self trellisMaximumScrollOffset].y;
  BOOL end = max > 0 && y >= max - 1;
  NSString *current = nil;
  for (NSString *i in identifiers)
    {
      NSRect r;
      if (![self tr_place: &r ofIdentifier: i]) continue;
      if (current == nil || end || NSMinY(r) <= y + 1) current = i;
    }
  return current;
}

- (BOOL)scrollToIdentifier:(NSString *)identifier position:(TRVirtualScrollPosition)position
{
  if (![self trellisLayingOutContent]) [self.contentBox layoutTrellisIfNeeded];
  NSRect r, shown = [[self contentView] bounds];
  if (![self tr_place: &r ofIdentifier: identifier]) return NO;
  NSPoint p = shown.origin, max = [self trellisMaximumScrollOffset];
  switch (position)
    {
    case TRVirtualScrollPositionTop: p.y = NSMinY(r); break;
    case TRVirtualScrollPositionBottom: p.y = NSMaxY(r) - NSHeight(shown); break;
    case TRVirtualScrollPositionCenter: p.y = NSMidY(r) - NSHeight(shown) / 2; break;
    default:
      if (NSMinY(r) < p.y) p.y = NSMinY(r);
      else if (NSMaxY(r) > NSMaxY(shown)) p.y = MIN(NSMinY(r), NSMaxY(r) - NSHeight(shown));
    }
  /* One wider than what shows: its leading edge. */
  BOOL wide = NSWidth(r) > NSWidth(shown);
  if (wide) p.x = [self tr_isRightToLeft] ? NSMaxX(r) - NSWidth(shown) : NSMinX(r);
  else if (NSMinX(r) < p.x) p.x = NSMinX(r);
  else if (NSMaxX(r) > NSMaxX(shown)) p.x = NSMaxX(r) - NSWidth(shown);
  p.x = MAX(0, MIN(p.x, max.x));
  p.y = MAX(0, MIN(p.y, max.y));
  [[self contentView] scrollToPoint: p];
  [self reflectScrolledClipView: [self contentView]];
  return YES;
}

@end
