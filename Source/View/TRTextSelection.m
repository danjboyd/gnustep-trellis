/* TRTextSelection.m - see TRTextSelection.h.

   The box holds the selection and nothing is kept on a label: an end is a
   label and a place in its text. Which labels are selected, and how far, is
   worked out again whenever an end moves and when the box is drawn.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRTextSelection+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TREditableLabel.h"
#import "TRScrolling.h"
#import "TRPress.h"
#import "TRTransition.h"
#import "TRDrag+Internal.h"

BOOL gTRTextSelecting = NO;
NSUInteger gTRTextSelections = 0;

#ifdef GNUSTEP
NSColor *TRColorFromCSS(NSString *css);
BOOL TRPressAlreadyReleased(NSEvent *down);       /* TRLoader.m */
void TRConsumeLooseRelease(void);

static const CGFloat TRSelectThreshold = 4, TRSelectEdge = 24, TRSelectScrollStep = 10;
static const NSTimeInterval TRSelectTick = 0.025;

@interface TRBoxView (TRTextSelection)
- (BOOL)tr_takesPresses;
@end
@interface NSCell (TRTextSelection)
- (NSAttributedString *)tr_shownText;
@end

/* ---- A label's text ---- */

static NSAttributedString *TRShown(NSTextField *l)
{
  id c = [l cell];
  return ([c respondsToSelector: @selector(tr_shownText)] ? [c tr_shownText] : nil) ?: [l attributedStringValue];
}

/* A label's text laid out as it's drawn: no padding beside the lines. The
   storage holds the rest, so keep this while any of it is used. */
@interface TRSelectLayout : NSObject
{
@public
  NSTextStorage *storage;
  NSLayoutManager *layout;
  NSTextContainer *container;
}
@end
@implementation TRSelectLayout
@end
static TRSelectLayout *TRLayOut(NSAttributedString *s, NSSize size, BOOL screenFonts)
{
  TRSelectLayout *l = [TRSelectLayout new];
  l->storage = [[NSTextStorage alloc] initWithAttributedString: s];
  l->layout = [NSLayoutManager new];
  l->container = [[NSTextContainer alloc] initWithContainerSize: size];
  [l->container setLineFragmentPadding: 0];
  [l->layout addTextContainer: l->container];
  [l->storage addLayoutManager: l->layout];
  [l->layout setUsesScreenFonts: screenFonts];
  [l->layout glyphRangeForTextContainer: l->container];
  return l;
}

/* The place in a label's whole text nearest to a point of the window. */
static NSUInteger TRPlaceAt(NSTextField *l, NSPoint p)
{
  NSString *whole = [l stringValue];
  NSAttributedString *shown = TRShown(l);
  NSRect r = [[l cell] titleRectForBounds: [l bounds]];
  p = [l convertPoint: p fromView: nil];
  p.x -= NSMinX(r);
  p.y -= NSMinY(r);
  if (p.y < 0 || [shown length] == 0) return 0;
  __attribute__((objc_precise_lifetime)) TRSelectLayout *t = TRLayOut(shown, r.size, [[l window] userSpaceScaleFactor] == 1);
  NSRect used = [t->layout usedRectForTextContainer: t->container];
  if (p.y >= NSMaxY(used)) return [whole length];
  CGFloat through = 0;
  NSUInteger g = [t->layout glyphIndexForPoint: p inTextContainer: t->container fractionOfDistanceThroughGlyph: &through];
  NSUInteger i = [t->layout characterIndexForGlyphAtIndex: g], n = [shown length];
  if (i < n && through > 0.5) i = NSMaxRange([[shown string] rangeOfComposedCharacterSequenceAtIndex: i]);
  /* Cut short: the dots stand for the rest. */
  if (i >= n || (i == n - 1 && n < [whole length])) return [whole length];
  if (i > 0 && i < n) i = [[shown string] rangeOfComposedCharacterSequenceAtIndex: i].location;
  return MIN(i, [whole length]);
}

/* ---- The selection ---- */

@interface TRTextSelection ()
{
@public
  __weak NSView *_box;
  SEL _action;
  __weak id _target;
  BOOL _chain, _keys;
  NSString *(^_css)(NSString *);
  __weak NSTextField *_from, *_to;   /* where it began, and the end that moves */
  NSUInteger _fromPlace, _toPlace;
  NSMapTable<NSTextField *, NSValue *> *_ranges;   /* worked out from those */
}
- (BOOL)begin:(NSEvent *)event in:(NSView *)view;
- (void)workOut;
@end

/* Main thread, as every box. */
static NSMapTable<NSView *, TRTextSelection *> *gSelections;   /* the box -> its own */
static NSMapTable<NSView *, NSNumber *> *gLeftOut;             /* text-selection="no" */
static NSMutableArray<TRTextSelection *> *gActive;             /* with words selected */

static TRTextSelection *TRSelectionOf(NSView *box) { return gTRTextSelecting && box ? [gSelections objectForKey: box] : nil; }

/* The labels of a box in document order; with their window rectangles
   looked up by who needs them. */
static void TRAddLabels(NSView *v, NSMutableArray<NSTextField *> *out)
{
  for (NSView *s in [v subviews])
    {
      if ([s isHidden] || [gLeftOut objectForKey: s] != nil || TRSelectionOf(s) != nil
          || [s conformsToProtocol: @protocol(TRUnmanagedSubview)] || [s isKindOfClass: [TRVirtualBox class]]) continue;
      if ([s isKindOfClass: [NSTextField class]])
        {
          NSTextField *l = (NSTextField *)s;
          if (![l isEditable] && ![l isSelectable] && ![l isBezeled] && ![l isKindOfClass: [TREditableLabel class]]
              && !([l conformsToProtocol: @protocol(TRPressing)] && [l acceptsFirstResponder])
              && [[l stringValue] length]) [out addObject: l];
          continue;
        }
      if (![s isKindOfClass: [NSControl class]] && ![s isKindOfClass: [NSText class]]) TRAddLabels(s, out);
    }
}

@implementation TRTextSelection

- (NSArray<NSTextField *> *)labels
{
  NSMutableArray *out = [NSMutableArray array];
  NSView *box = _box;
  if (box) TRAddLabels(box, out);
  return out;
}

- (void)workOut
{
  NSMapTable *now = [NSMapTable weakToStrongObjectsMapTable];
  NSTextField *from = _from, *to = _to;
  NSArray<NSTextField *> *labels = [self labels];
  NSUInteger a = from ? [labels indexOfObjectIdenticalTo: from] : NSNotFound, b = to ? [labels indexOfObjectIdenticalTo: to] : NSNotFound;
  if (a == NSNotFound || b == NSNotFound) { _from = nil; _to = nil; }
  else
    {
      NSUInteger start = _fromPlace, end = _toPlace;
      if (a > b || (a == b && start > end)) { NSUInteger t = a; a = b; b = t; t = start; start = end; end = t; }
      for (NSUInteger i = a; i <= b; i++)
        {
          NSUInteger n = [[labels[i] stringValue] length], s = i == a ? MIN(start, n) : 0, e = i == b ? MIN(end, n) : n;
          if (e > s) [now setObject: [NSValue valueWithRange: NSMakeRange(s, e - s)] forKey: labels[i]];
        }
    }
  /* (By the labels: a weak table's keys can't be walked on GNUstep.) */
  for (NSTextField *l in labels)
    {
      NSValue *is = [now objectForKey: l], *was = [_ranges objectForKey: l];
      if (is != was && ![is isEqual: was]) [l setNeedsDisplay: YES];
    }
  _ranges = [now count] ? now : nil;
  if (gActive == nil) gActive = [NSMutableArray array];
  [gActive removeObjectIdenticalTo: self];
  if (_ranges) [gActive addObject: self];
  gTRTextSelections = [gActive count];
}

- (void)clear
{
  _from = nil;
  _to = nil;
  if (_ranges) [self workOut];
}

/* A window has one. */
- (void)clearOthers
{
  NSWindow *w = [_box window];
  for (TRTextSelection *s in [gActive copy])
    if (s != self && (s->_box == nil || [s->_box window] == w)) [s clear];
}

- (void)selectFrom:(NSTextField *)from place:(NSUInteger)start to:(NSTextField *)to place:(NSUInteger)end
{
  _from = from; _fromPlace = start;
  _to = to; _toPlace = end;
  [self clearOthers];
  [self workOut];
}

- (void)selectAll
{
  NSArray<NSTextField *> *labels = [self labels];
  NSTextField *last = [labels lastObject];
  if (last) [self selectFrom: labels[0] place: 0 to: last place: [[last stringValue] length]];
}

- (NSString *)string
{
  if (_from == nil) return @"";
  [self workOut];
  NSMutableString *out = [NSMutableString string];
  NSRect before = NSZeroRect;
  for (NSTextField *l in [self labels])
    {
      NSValue *r = [_ranges objectForKey: l];
      if (r == nil) continue;
      NSRect at = [l convertRect: [l bounds] toView: nil];
      if ([out length])
        {
          CGFloat shared = MIN(NSMaxY(at), NSMaxY(before)) - MAX(NSMinY(at), NSMinY(before));
          [out appendString: shared > MIN(NSHeight(at), NSHeight(before)) / 2 ? @" " : @"\n"];
        }
      [out appendString: [[l stringValue] substringWithRange: [r rangeValue]]];
      before = at;
    }
  return out;
}

/* ---- The mouse ---- */

/* The label nearest to a point of the window: on its line first. */
- (NSTextField *)labelAt:(NSPoint)p
{
  NSTextField *best = nil;
  CGFloat bestY = 0, bestX = 0;
  for (NSTextField *l in [self labels])
    {
      NSRect r = [l convertRect: [l bounds] toView: nil];
      CGFloat dy = MAX(0, MAX(NSMinY(r) - p.y, p.y - NSMaxY(r))), dx = MAX(0, MAX(NSMinX(r) - p.x, p.x - NSMaxX(r)));
      if (best != nil && (dy > bestY || (dy == bestY && dx >= bestX))) continue;
      best = l; bestY = dy; bestX = dx;
    }
  return best;
}

- (void)moveTo:(NSPoint)p
{
  NSTextField *l = [self labelAt: p];
  if (l == nil || _from == nil) return;
  NSUInteger place = TRPlaceAt(l, p);
  if (l == _to && place == _toPlace) return;
  [self selectFrom: _from place: _fromPlace to: l place: place];
}

/* Past the edge of what the box scrolls in, or near it. */
- (BOOL)scroll:(NSPoint)p
{
  NSScrollView *sv = [_box enclosingScrollView];
  if (sv == nil) return NO;
  NSRect r = [[sv contentView] convertRect: [[sv contentView] bounds] toView: nil];
  CGFloat edge = MIN(TRSelectEdge, NSHeight(r) / 4), by = 0;
  if (p.y > NSMaxY(r) - edge) by = -TRSelectScrollStep;
  else if (p.y < NSMinY(r) + edge) by = TRSelectScrollStep;
  NSPoint o = [sv trellisScrollOffset];
  CGFloat y = MAX(0, MIN(o.y + by, [sv trellisMaximumScrollOffset].y));
  if (by == 0 || y == o.y) return NO;
  [sv setTrellisScrollOffset: NSMakePoint(o.x, y)];
  return YES;
}

- (void)takeKeys
{
  NSView *box = _box;
  _keys = YES;
  if ([[box window] firstResponder] != box) [[box window] makeFirstResponder: box];
}

- (BOOL)begin:(NSEvent *)event in:(NSView *)view
{
  NSView *box = _box;
  NSWindow *window = [box window];
  NSPoint start = [event locationInWindow], p = start;
  TRRichLabel *rich = [view isKindOfClass: [TRRichLabel class]] ? (TRRichLabel *)view : nil;
  NSUInteger link = rich ? [rich linkIndexAtPoint: [rich convertPoint: start fromView: nil]] : NSNotFound;
  if (TRPressAlreadyReleased(event))
    {
      TRConsumeLooseRelease();
      if (link != NSNotFound) [rich activateLinkAtCharacterIndex: link];
      else [self clear];
      return YES;
    }
  NSTextField *label = [self labelAt: start];
  if (label == nil) return NO;
  NSUInteger place = TRPlaceAt(label, start);
  BOOL selecting = NO;
  NSInteger clicks = [event clickCount];
  if (link == NSNotFound)
    {
      [self takeKeys];
      if (([event modifierFlags] & NSShiftKeyMask) && _from != nil)
        {
          [self moveTo: start];
          selecting = YES;
        }
      else if (clicks >= 2 && NSPointInRect(start, [label convertRect: [label bounds] toView: nil]))
        {
          NSString *s = [label stringValue];
          NSRange r = NSMakeRange(0, [s length]);
          if (clicks == 2)
            r = [[label attributedStringValue] doubleClickAtIndex: MIN(place, r.length - 1)];
          [self selectFrom: label place: r.location to: label place: NSMaxRange(r)];
        }
      else [self clear];
    }
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                      untilDate: [NSDate dateWithTimeIntervalSinceNow: TRSelectTick]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      /* The app may have put something else in its place. */
      if ([box window] != window || ![window isVisible]) return YES;
      if (e != nil) p = [e locationInWindow];
      BOOL up = [e type] == NSLeftMouseUp && e != nil;
      if (!selecting && e != nil && hypot(p.x - start.x, p.y - start.y) >= TRSelectThreshold)
        {
          selecting = YES;
          if (link != NSNotFound || _from == nil)
            {
              if ([label window] != window) return YES;
              [self takeKeys];
              [self selectFrom: label place: place to: label place: place];
            }
        }
      if (selecting)
        {
          BOOL scrolled = e == nil && [self scroll: p];
          if (e != nil || scrolled) { [self moveTo: p]; [window displayIfNeeded]; }
        }
      if (!up) continue;
      if (!selecting && link != NSNotFound && [rich window] == window) [rich activateLinkAtCharacterIndex: link];
      return YES;
    }
}
@end

BOOL TRTextSelectionPress(NSView *view, NSEvent *event)
{
  /* One that's another's goes on up through the boxes, also to this one's. */
  static __weak NSEvent *others;
  TRTextSelection *s = nil;
  if ([event type] != NSLeftMouseDown || event == others) return NO;
  for (NSView *v = view; v != nil; v = [v superview])
    {
      /* A row or a drag round the text takes the press. */
      if (([v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v tr_takesPresses]) || (gTRDrags && TRDragTakes(v))
          || ([v conformsToProtocol: @protocol(TRPressing)] && [v acceptsFirstResponder]))
        {
          others = event;
          return NO;
        }
      if ((s = TRSelectionOf(v)) != nil) break;
    }
  return s != nil && [s begin: event in: view];
}

/* ---- Drawing ---- */

void TRTextSelectionRefresh(NSView *box)
{
  /* One whose box has gone. */
  for (TRTextSelection *old in [gActive copy]) if (old->_box == nil) [old clear];
  TRTextSelection *s = TRSelectionOf(box);
  if (s && s->_ranges) [s workOut];
}

static NSColor *TRSelectColour(TRTextSelection *s, NSString *token, NSColor *theme)
{
  NSString *css = s->_css ? s->_css([NSString stringWithFormat: @"var(%@)", token]) : nil;
  return ([css length] ? TRColorFromCSS(css) : nil) ?: theme;
}

void TRTextSelectionDraw(NSView *label, NSAttributedString *shown, NSRect rect, BOOL screenFonts)
{
  TRTextSelection *s = nil;
  NSValue *v = nil;
  for (s in gActive) if ((v = [s->_ranges objectForKey: (NSTextField *)label]) != nil) break;
  if (v == nil) return;
  NSRange all = NSMakeRange(0, [shown length]), r = NSIntersectionRange([v rangeValue], all);
  if (r.length == 0) return;
  NSColor *back = TRSelectColour(s, @"--tr-selected-text-background", [NSColor selectedTextBackgroundColor]);
  NSColor *ink = TRSelectColour(s, @"--tr-selected-text", [NSColor selectedTextColor]);
  NSMutableAttributedString *m = [shown mutableCopy];
  [m removeAttribute: NSBackgroundColorAttributeName range: all];
  [m removeAttribute: NSLinkAttributeName range: all];
  [m addAttribute: NSForegroundColorAttributeName value: ink range: all];
  __attribute__((objc_precise_lifetime)) TRSelectLayout *t = TRLayOut(m, rect.size, screenFonts);
  NSRange g = [t->layout glyphRangeForCharacterRange: r actualCharacterRange: NULL];
  NSRange laid = [t->layout glyphRangeForTextContainer: t->container];
  g = NSIntersectionRange(g, laid);
  for (NSUInteger i = g.location; i < NSMaxRange(g); )
    {
      NSRange line;
      NSRect whole = [t->layout lineFragmentRectForGlyphAtIndex: i effectiveRange: &line];
      NSRange part = NSIntersectionRange(line, g);
      NSRect b = [t->layout boundingRectForGlyphRange: part inTextContainer: t->container];
      b.origin.y = NSMinY(whole);
      b.size.height = NSHeight(whole);
      b = NSIntersectionRect(NSOffsetRect(b, NSMinX(rect), NSMinY(rect)), rect);
      if (!NSIsEmptyRect(b))
        {
          [NSGraphicsContext saveGraphicsState];
          NSRectClip(b);
          [back set];
          NSRectFillUsingOperation(b, NSCompositeSourceOver);
          [t->layout drawGlyphsForGlyphRange: line atPoint: rect.origin];
          [NSGraphicsContext restoreGraphicsState];
        }
      i = MAX(i + 1, NSMaxRange(line));
    }
}

/* ---- The keyboard ---- */

BOOL TRTextSelectionHasKeys(NSView *box)
{
  TRTextSelection *s = TRSelectionOf(box);
  return s != nil && s->_keys;
}
BOOL TRTextSelectionCanCopy(NSView *box)
{
  TRTextSelection *s = TRSelectionOf(box);
  return s != nil && s->_ranges != nil && [[box window] firstResponder] == box;
}
BOOL TRTextSelectionCanSelectAll(NSView *box)
{
  return TRSelectionOf(box) != nil && [[box window] firstResponder] == box;
}

void TRTextSelectionCopy(NSView *box)
{
  TRTextSelection *s = TRSelectionOf(box);
  if (s == nil) return;
  id to = s->_target;
  if (s->_action != NULL)
    {
      if (to != nil || s->_chain) [NSApp sendAction: s->_action to: to from: box];
      return;
    }
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  [pb declareTypes: @[ NSStringPboardType ] owner: nil];
  [pb setString: s.string forType: NSStringPboardType];
}

void TRTextSelectionSet(NSView *box, SEL action, id target, NSString *(^css)(NSString *var))
{
  gTRTextSelecting = YES;
  if (gSelections == nil) gSelections = [NSMapTable weakToStrongObjectsMapTable];
  TRTextSelection *s = [TRTextSelection new];
  s->_box = box;
  s->_action = action;
  s->_target = target;
  s->_chain = target == nil;
  s->_css = [css copy];
  [gSelections setObject: s forKey: box];
}

void TRTextSelectionLeaveOut(NSView *view)
{
  if (gLeftOut == nil) gLeftOut = [NSMapTable weakToStrongObjectsMapTable];
  [gLeftOut setObject: @YES forKey: view];
}

@implementation NSView (TRTextSelection)
- (TRTextSelection *)tr_textSelection { return TRSelectionOf(self); }
@end

#else   /* Not on macOS yet: the attributes load and do nothing. */

@implementation TRTextSelection
- (NSString *)string { return @""; }
- (void)selectAll {}
- (void)clear {}
@end
@implementation NSView (TRTextSelection)
- (TRTextSelection *)tr_textSelection { return nil; }
@end
void TRTextSelectionSet(NSView *box, SEL action, id target, NSString *(^css)(NSString *var)) { (void)box; (void)action; (void)target; (void)css; }
void TRTextSelectionLeaveOut(NSView *view) { (void)view; }
BOOL TRTextSelectionPress(NSView *view, NSEvent *event) { (void)view; (void)event; return NO; }
void TRTextSelectionRefresh(NSView *box) { (void)box; }
void TRTextSelectionDraw(NSView *label, NSAttributedString *shown, NSRect rect, BOOL screenFonts) { (void)label; (void)shown; (void)rect; (void)screenFonts; }
BOOL TRTextSelectionHasKeys(NSView *box) { (void)box; return NO; }
BOOL TRTextSelectionCanCopy(NSView *box) { (void)box; return NO; }
BOOL TRTextSelectionCanSelectAll(NSView *box) { (void)box; return NO; }
void TRTextSelectionCopy(NSView *box) { (void)box; }
#endif
