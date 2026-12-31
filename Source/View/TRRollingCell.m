/* TRRollingCell.m - a label's cell, whose numbers can roll.

   The value, the size and the accessible text are the new ones at once;
   only the digits that changed are drawn on their way, each at its own
   place in its own text, cut off at the line's edges.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRRollingCell.h"
#import "TRRollDigits.h"
#import "TRBoxView.h"
#import "TRBoxView+Internal.h"

/* A text laid out on one line. */
@interface TRRollLine : NSObject
{
@public
  NSTextStorage *storage;
  NSLayoutManager *layout;
  NSTextContainer *container;
  CGFloat width;
}
@end
@implementation TRRollLine
@end

@interface TRRoll : NSObject
{
@public
  NSString *from, *to;
  NSIndexSet *going, *coming;
  BOOL up;
  NSTimeInterval start;
  TRTransitionItem *item;
  /* What the lines were built for. */
  NSAttributedString *drawn;
  NSSize size;
  BOOL screen;
  TRRollLine *old, *now;
}
@end
@implementation TRRoll
@end

static TRRollLine *TRLineOf(NSAttributedString *s, BOOL screen, CGFloat height)
{
  TRRollLine *l = [TRRollLine new];
  l->storage = [[NSTextStorage alloc] initWithAttributedString: s];
  l->layout = [NSLayoutManager new];
  [l->storage addLayoutManager: l->layout];
  l->container = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(1e7, height)];
#ifdef GNUSTEP
  [l->container setLineFragmentPadding: 0];
#else
  [l->container setLineFragmentPadding: 2];
#endif
  [l->layout addTextContainer: l->container];
  [l->layout setUsesScreenFonts: screen];
  [l->layout glyphRangeForTextContainer: l->container];
  l->width = NSWidth([l->layout usedRectForTextContainer: l->container]);
  return l;
}

/* The line in a width; what's wider keeps its own. Returns where its
   container starts in rect. */
static CGFloat TRPlaceLine(TRRollLine *l, NSRect rect, NSTextAlignment align)
{
  CGFloat w = MAX(NSWidth(rect), ceil(l->width) + 1);
  if ([l->container containerSize].width != w)
    {
      [l->container setContainerSize: NSMakeSize(w, NSHeight(rect))];
      [l->layout glyphRangeForTextContainer: l->container];
    }
  CGFloat over = w - NSWidth(rect);
  return NSMinX(rect) - (align == NSTextAlignmentRight ? over : align == NSTextAlignmentCenter ? over / 2 : 0);
}

static void TRDrawCharacters(TRRollLine *l, NSIndexSet *which, NSPoint at)
{
  NSUInteger i = [which firstIndex];
  while (i != NSNotFound)
    {
      NSUInteger e = i + 1;
      while ([which containsIndex: e]) e++;
      NSRange g = [l->layout glyphRangeForCharacterRange: NSMakeRange(i, e - i) actualCharacterRange: NULL];
      [l->layout drawGlyphsForGlyphRange: g atPoint: at];
      i = [which indexGreaterThanOrEqualToIndex: e];
    }
}

@implementation TRRollingCell

- (id)copyWithZone:(NSZone *)zone
{
  TRRollingCell *c = [super copyWithZone: zone];
  /* A cell is copied bit for bit: these aren't the copy's to release. */
  *(void **)(void *)&c->_trSeen = NULL;
  *(void **)(void *)&c->_trRoll = NULL;
  return c;
}

- (NSTimeInterval)tr_settleText:(TRTransitionItem *)item at:(NSTimeInterval)clock
{
  id value = [self objectValue];
  NSString *now = [value isKindOfClass: [NSAttributedString class]] ? nil : [self stringValue], *was = _trSeen;
  if (now == was || [now isEqualToString: was]) return 0;
  _trSeen = [now copy];
  _trRoll = nil;
  NSIndexSet *going = nil, *coming = nil;
  BOOL up = YES;
  if (item == nil || item->duration <= 0 || item->duration + item->delay <= 0 || was == nil || now == nil || [self wraps]
      || [was rangeOfString: @"\n"].location != NSNotFound || [now rangeOfString: @"\n"].location != NSNotFound
      || !TRRollDigits(was, now, [[NSLocale currentLocale] objectForKey: NSLocaleDecimalSeparator], &going, &coming, &up))
    return 0;
  _trRoll = [TRRoll new];
  _trRoll->from = was;
  _trRoll->to = _trSeen;
  _trRoll->going = going;
  _trRoll->coming = coming;
  _trRoll->up = up;
  _trRoll->item = item;
  _trRoll->start = clock + item->delay;
  return _trRoll->start + item->duration;
}

/* How far the roll is; NO when there's none, or it's another text's. */
- (BOOL)tr_roll:(double *)part
{
  if (_trRoll == nil) return NO;
  NSTimeInterval t = TRAnimationClock() - _trRoll->start;
  if (t >= _trRoll->item->duration || ![[self stringValue] isEqualToString: _trRoll->to]) { _trRoll = nil; return NO; }
  *part = TRTimingAt(_trRoll->item->timing, MAX(0, t) / _trRoll->item->duration);
  return YES;
}

- (double)trellisRollOffset
{
  double p;
  return [self tr_roll: &p] ? (_trRoll->up ? 1 - p : p - 1) : 0;
}

- (BOOL)tr_drawRollIn:(NSRect)rect
{
  double p;
  if (![self tr_roll: &p]) return NO;
  TRRoll *r = _trRoll;
  BOOL screen = NO;
#ifdef GNUSTEP
  screen = TRScreenFontsNow();
#endif
  NSAttributedString *as = [self attributedStringValue];
  if (![self isEnabled] && [as length])
    {
      NSMutableAttributedString *grey = [as mutableCopy];
      [grey addAttribute: NSForegroundColorAttributeName value: [NSColor disabledControlTextColor] range: NSMakeRange(0, [grey length])];
      as = grey;
    }
  if (r->now == nil || r->screen != screen || !NSEqualSizes(r->size, rect.size) || ![r->drawn isEqualToAttributedString: as])
    {
      r->drawn = as;
      r->screen = screen;
      r->size = rect.size;
      r->now = TRLineOf(as, screen, NSHeight(rect));
      r->old = TRLineOf([[NSAttributedString alloc] initWithString: r->from attributes: [as attributesAtIndex: 0 effectiveRange: NULL]],
                        screen, NSHeight(rect));
    }
  /* Cut short with an ellipsis: that isn't the text that rolls. */
  if (r->now->width > NSWidth(rect) + 0.01) return NO;
  NSTextAlignment align = [self alignment];
  CGFloat x = TRPlaceLine(r->now, rect, align), was = TRPlaceLine(r->old, rect, align);
  NSRect line = [r->now->layout usedRectForTextContainer: r->now->container];
  CGFloat high = NSHeight(line), up = r->up ? 1 : -1;
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(NSIntersectionRect(rect, NSMakeRect(NSMinX(rect), NSMinY(rect) + NSMinY(line), NSWidth(rect), high)));
  NSMutableIndexSet *still = [NSMutableIndexSet indexSetWithIndexesInRange: NSMakeRange(0, [r->to length])];
  [still removeIndexes: r->coming];
  TRDrawCharacters(r->now, still, NSMakePoint(x, NSMinY(rect)));
  TRDrawCharacters(r->now, r->coming, NSMakePoint(x, NSMinY(rect) + up * (1 - p) * high));
  TRDrawCharacters(r->old, r->going, NSMakePoint(was, NSMinY(rect) - up * p * high));
  [NSGraphicsContext restoreGraphicsState];
  return YES;
}

#ifndef GNUSTEP
- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
  if (![[NSGraphicsContext currentContext] isFlipped] || ![self tr_drawRollIn: [self drawingRectForBounds: frame]])
    [super drawInteriorWithFrame: frame inView: view];
}
#endif
@end
