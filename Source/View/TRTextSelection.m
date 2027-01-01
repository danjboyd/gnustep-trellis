/* TRTextSelection.m - see TRTextSelection.h.

   The box holds the selection and nothing is kept on a label: an end is a
   label and a place in its text. Which labels are selected, and how far, is
   worked out again whenever an end moves and when the box is drawn.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRTextSelection+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox+Internal.h"
#import "TRTextArea.h"
#import "TRListSelection+Internal.h"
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
- (BOOL)tr_pans;
- (void)tr_dragBegan;
@end
@interface TRRichText (TRTextSelection)
- (NSUInteger)tr_linkIndexAtPoint:(NSPoint)p;
- (void)clickedOnLink:(id)link atIndex:(NSUInteger)i;
@end
@interface NSCell (TRTextSelection)
- (NSAttributedString *)tr_shownText;
@end

/* ---- A label's text ---- */

/* A "label" here is an NSTextField or a <rich-text>. */
static BOOL TRIsRich(NSView *l) { return [l isKindOfClass: [TRRichText class]]; }
static NSString *TRWords(NSView *l) { return TRIsRich(l) ? [(TRRichText *)l string] : [(NSTextField *)l stringValue]; }

static NSAttributedString *TRShown(NSView *l)
{
  if (TRIsRich(l)) return [(TRRichText *)l textStorage];
  id c = [(NSTextField *)l cell];
  return ([c respondsToSelector: @selector(tr_shownText)] ? [c tr_shownText] : nil) ?: [(NSTextField *)l attributedStringValue];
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

/* Where a label's lines are, in it. */
static NSRect TRTextRect(NSView *l)
{
  if (!TRIsRich(l)) return [[(NSTextField *)l cell] titleRectForBounds: [l bounds]];
  NSPoint o = [(TRRichText *)l textContainerOrigin];
  return NSMakeRect(o.x, o.y, [[(TRRichText *)l textContainer] containerSize].width, 1e7);
}
static TRSelectLayout *TRLayOutLabel(NSView *l)
{
  return TRLayOut(TRShown(l), TRTextRect(l).size, TRIsRich(l) ? [[(TRRichText *)l layoutManager] usesScreenFonts] : [[l window] userSpaceScaleFactor] == 1);
}

/* The place in a label's whole text nearest to a point of the window. */
static NSUInteger TRPlaceAt(NSView *l, NSPoint p)
{
  NSString *whole = TRWords(l);
  NSAttributedString *shown = TRShown(l);
  NSRect r = TRTextRect(l);
  p = [l convertPoint: p fromView: nil];
  p.x -= NSMinX(r);
  p.y -= NSMinY(r);
  if (p.y < 0 || [shown length] == 0) return 0;
  __attribute__((objc_precise_lifetime)) TRSelectLayout *t = TRLayOutLabel(l);
  NSRect used = [t->layout usedRectForTextContainer: t->container];
  if (p.y >= NSMaxY(used)) return [whole length];
  CGFloat through = 0;
  NSUInteger g = [t->layout glyphIndexForPoint: p inTextContainer: t->container fractionOfDistanceThroughGlyph: &through];
  NSUInteger i = [t->layout characterIndexForGlyphAtIndex: g], n = [shown length];
  if (i < n && through > 0.5)
    {
      /* Past the end of a line: before what ends it. */
      NSRange c = [[shown string] rangeOfComposedCharacterSequenceAtIndex: i];
      i = [[NSCharacterSet newlineCharacterSet] characterIsMember: [[shown string] characterAtIndex: i]] ? c.location : NSMaxRange(c);
    }
  /* Cut short: the dots stand for the rest. */
  if (i >= n || (i == n - 1 && n < [whole length])) return [whole length];
  if (i > 0 && i < n) i = [[shown string] rangeOfComposedCharacterSequenceAtIndex: i].location;
  return MIN(i, [whole length]);
}

/* The line a place is on, as wide as the place's own edge: in the label. */
static NSRect TRCaret(NSView *l, NSUInteger place)
{
  NSRect r = TRTextRect(l);
  __attribute__((objc_precise_lifetime)) TRSelectLayout *t = TRLayOutLabel(l);
  NSString *s = [t->storage string];
  NSUInteger n = [s length];
  if (n == 0) return NSMakeRect(NSMinX(r), NSMinY(r), 0, NSHeight([l bounds]));
  NSRect extra = [t->layout extraLineFragmentRect];
  if (place >= n && NSHeight(extra) > 0 && [[NSCharacterSet newlineCharacterSet] characterIsMember: [s characterAtIndex: n - 1]])
    return NSMakeRect(NSMinX(r), NSMinY(r) + NSMinY(extra), 0, NSHeight(extra));
  NSUInteger i = MIN(place, n - 1);
  NSRange g = [t->layout glyphRangeForCharacterRange: NSMakeRange(i, 1) actualCharacterRange: NULL];
  NSRect line = [t->layout lineFragmentRectForGlyphAtIndex: g.location effectiveRange: NULL];
  NSRect letter = [t->layout boundingRectForGlyphRange: g inTextContainer: t->container];
  return NSMakeRect(NSMinX(r) + (place >= n ? NSMaxX(letter) : NSMinX(letter)), NSMinY(r) + NSMinY(line), 0, NSHeight(line));
}

/* ---- Links ---- */

static NSUInteger TRLinkAt(NSView *v, NSPoint p)
{
  p = [v convertPoint: p fromView: nil];
  if (TRIsRich(v)) return [(TRRichText *)v tr_linkIndexAtPoint: p];
  return [v isKindOfClass: [TRRichLabel class]] ? [(TRRichLabel *)v linkIndexAtPoint: p] : NSNotFound;
}
static void TRFollow(NSView *v, NSUInteger i)
{
  if (!TRIsRich(v)) { [(TRRichLabel *)v activateLinkAtCharacterIndex: i]; return; }
  NSTextStorage *s = [(TRRichText *)v textStorage];
  id link = i < [s length] ? [s attribute: NSLinkAttributeName atIndex: i effectiveRange: NULL] : nil;
  if (link) [(TRRichText *)v clickedOnLink: link atIndex: i];
}

/* ---- A row of a <virtual> ---- */

/* An end of a selection in a list. Its row's view comes and goes, so it's
   the item (by key, and where that is now), which of the row's texts, and
   a place in that. It keeps the texts as they were last seen. */
@interface TRSelectEnd : NSObject
{
@public
  NSInteger index;         /* NSNotFound: to be looked up by its key */
  id key;
  NSUInteger nth, place;   /* NSNotFound: the row's last text, and its end */
  NSArray<NSString *> *texts;
  NSArray<NSNumber *> *beside;
}
@end
@implementation TRSelectEnd
@end
static NSComparisonResult TREndsInOrder(TRSelectEnd *a, TRSelectEnd *b)
{
  if (a->index != b->index) return a->index < b->index ? NSOrderedAscending : NSOrderedDescending;
  if (a->nth != b->nth) return a->nth < b->nth ? NSOrderedAscending : NSOrderedDescending;
  return a->place == b->place ? NSOrderedSame : a->place < b->place ? NSOrderedAscending : NSOrderedDescending;
}

@interface TRSelectedItem ()
{
@public
  id _key;
  NSInteger _index;
  BOOL _whole;
  NSArray<NSString *> *_texts;
  NSArray<NSNumber *> *_beside;    /* of each text: next to the one before it */
}
@end
@implementation TRSelectedItem
@synthesize key = _key, index = _index, whole = _whole, texts = _texts;
@end

/* ---- The selection ---- */

@interface TRTextSelection ()
{
@public
  __weak NSView *_box;
  SEL _action;
  __weak id _target;
  BOOL _chain, _keys;
  NSString *(^_css)(NSString *);
  __weak NSView *_from, *_to;   /* where it began, and the end that moves */
  NSUInteger _fromPlace, _toPlace;
  BOOL _some;                        /* there are words in it, or may be */
  TRVirtualBox *__weak _list;        /* _box, if it's one; its ends are these, */
  TRSelectEnd *_first, *_last;       /* and _from and _to their labels while they're built */
  CGFloat _across;                   /* Up and Down keep to it, in the window */
  BOOL _keepsAcross;
  NSUInteger _unread;                /* rows whose words weren't to be had */
  NSMapTable<NSView *, NSValue *> *_ranges;   /* worked out from those */
}
- (BOOL)begin:(NSEvent *)event in:(NSView *)view;
- (void)takeOver:(NSEvent *)down now:(NSEvent *)event;
- (BOOL)key:(NSEvent *)event;
- (void)workOut;
- (BOOL)began;
- (void)inserted:(NSInteger)n at:(NSInteger)at;
- (void)removed:(NSInteger)n at:(NSInteger)at;
- (void)moved:(NSInteger)from to:(NSInteger)to;
- (void)reloaded:(NSMapTable *)before;
@end

/* Main thread, as every box. */
static NSMapTable<NSView *, TRTextSelection *> *gSelections;   /* the box -> its own */
static NSMapTable<NSView *, NSNumber *> *gLeftOut;             /* text-selection="no" */
static NSMutableArray<TRTextSelection *> *gActive;             /* with words selected */

static TRTextSelection *TRSelectionOf(NSView *box) { return gTRTextSelecting && box ? [gSelections objectForKey: box] : nil; }

/* The labels of a box in document order; with their window rectangles
   looked up by who needs them. */
static void TRAddLabels(NSView *v, NSMutableArray<NSView *> *out);
static void TRAddLabelsFrom(NSView *s, NSMutableArray<NSView *> *out)
{
  if ([s isHidden] || [gLeftOut objectForKey: s] != nil || TRSelectionOf(s) != nil
      || [s conformsToProtocol: @protocol(TRUnmanagedSubview)] || [s isKindOfClass: [TRVirtualBox class]]) return;
  if ([s isKindOfClass: [NSTextField class]])
    {
      NSTextField *l = (NSTextField *)s;
      if (![l isEditable] && ![l isSelectable] && ![l isBezeled] && ![l isKindOfClass: [TREditableLabel class]]
          && !([l conformsToProtocol: @protocol(TRPressing)] && [l acceptsFirstResponder])
          && [[l stringValue] length]) [out addObject: l];
      return;
    }
  if (TRIsRich(s)) { if ([(TRRichText *)s isSelectable] && [[(TRRichText *)s string] length]) [out addObject: s]; return; }
  if (![s isKindOfClass: [NSControl class]] && ![s isKindOfClass: [NSText class]]) TRAddLabels(s, out);
}
static void TRAddLabels(NSView *v, NSMutableArray<NSView *> *out)
{
  for (NSView *s in [v subviews]) TRAddLabelsFrom(s, out);
}
static NSArray<NSView *> *TRLabelsOfRow(NSView *row)
{
  NSMutableArray *out = [NSMutableArray array];
  if (row) TRAddLabelsFrom(row, out);
  return out;
}

/* Is a text beside the one before it, rather than below? */
static BOOL TRBeside(NSRect at, NSRect before)
{
  CGFloat shared = MIN(NSMaxY(at), NSMaxY(before)) - MAX(NSMinY(at), NSMinY(before));
  return shared > MIN(NSHeight(at), NSHeight(before)) / 2;
}

/* What a row says. */
static void TRReadRow(NSView *row, NSArray **texts, NSArray **beside)
{
  NSMutableArray *t = [NSMutableArray array], *b = [NSMutableArray array];
  NSRect before = NSZeroRect;
  for (NSView *l in TRLabelsOfRow(row))
    {
      NSRect at = [l convertRect: [l bounds] toView: row];
      [b addObject: @((BOOL)([t count] && TRBeside(at, before)))];
      [t addObject: [TRWords(l) copy]];
      before = at;
    }
  *texts = t;
  *beside = b;
}

/* What the person's key bindings make of a key. */
@interface TRSelectKeys : NSResponder
{
@public
  TRTextSelection *selection;
  BOOL moved;
}
@end

@interface TRTextSelection (TRMoves)
- (BOOL)move:(SEL)what;
- (NSUInteger)wordFrom:(NSUInteger)place in:(NSView *)l on:(BOOL)on;
- (BOOL)track:(NSEvent *)event from:(NSPoint)start label:(NSView *)label place:(NSUInteger)place link:(BOOL)link selecting:(BOOL)selecting;
@end

@implementation TRSelectKeys
- (void)doCommandBySelector:(SEL)s { if ([selection move: s]) moved = YES; }
- (void)insertText:(id)text { (void)text; }
@end

@implementation TRTextSelection

- (NSArray<NSView *> *)labels
{
  NSMutableArray *out = [NSMutableArray array];
  NSView *box = _box;
  TRVirtualBox *list = _list;
  if (list)
    {
      NSIndexSet *built = [list realizedIndexes];
      for (NSUInteger i = [built firstIndex]; i != NSNotFound; i = [built indexGreaterThanIndex: i])
        {
          NSView *row = [list viewForItemAtIndex: (NSInteger)i];
          if (row) TRAddLabelsFrom(row, out);
        }
    }
  else if (box) TRAddLabels(box, out);
  return out;
}

- (BOOL)began { return _first != nil || _from != nil; }

- (NSMapTable *)rangesInList:(NSArray<NSView *> *)labels
{
  NSMapTable *now = [NSMapTable weakToStrongObjectsMapTable];
  TRVirtualBox *list = _list;
  _from = _to = nil;
  _some = NO;
  NSInteger count = list.virtualLayout.itemCount;
  BOOL keys = [list.dataSource respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)];
  for (TRSelectEnd *e in _first ? @[ _first, _last ] : @[])
    {
      if (e->index == NSNotFound) e->index = e->key ? [list indexOfItemWithKey: e->key] : NSNotFound;
      if (e->index == NSNotFound || e->index >= count) { _first = _last = nil; return now; }
      if (e->key == nil && keys) e->key = [list.dataSource virtualBox: list keyForItemAtIndex: e->index];
      NSView *row = [list viewForItemAtIndex: e->index];
      NSArray<NSView *> *in = TRLabelsOfRow(row);
      if (row == nil) continue;
      NSArray *texts = nil, *beside = nil;
      TRReadRow(row, &texts, &beside);
      e->texts = texts;
      e->beside = beside;
      if ([in count] == 0) continue;
      NSUInteger nth = MIN(e->nth, [in count] - 1), place = e->nth == nth ? MIN(e->place, [e->texts[nth] length]) : [e->texts[nth] length];
      if (e == _first) { _from = in[nth]; _fromPlace = place; }
      else { _to = in[nth]; _toPlace = place; }
    }
  if (_first == nil) return now;
  TRSelectEnd *a = _first, *b = _last;
  if (TREndsInOrder(a, b) == NSOrderedDescending) { a = _last; b = _first; }
  _some = TREndsInOrder(a, b) != NSOrderedSame;
  NSInteger row = -1;
  NSUInteger nth = 0;
  for (NSView *l in labels)
    {
      NSInteger i = [list indexOfItemView: l];
      nth = i == row ? nth + 1 : 0;
      row = i;
      NSRange r = [self rangeOf: nth length: [TRWords(l) length] in: i from: a to: b];
      if (r.length) [now setObject: [NSValue valueWithRange: r] forKey: l];
    }
  return now;
}

/* How much of a row's nth text is between two ends, the first first. */
- (NSRange)rangeOf:(NSUInteger)nth length:(NSUInteger)n in:(NSInteger)i from:(TRSelectEnd *)a to:(TRSelectEnd *)b
{
  if (i < a->index || i > b->index) return NSMakeRange(0, 0);
  NSUInteger s = 0, e = n;
  if (i == a->index) s = nth < a->nth ? n : nth == a->nth ? MIN(a->place, n) : 0;
  if (i == b->index) e = nth > b->nth ? 0 : nth == b->nth ? MIN(b->place, n) : n;
  return e > s ? NSMakeRange(s, e - s) : NSMakeRange(0, 0);
}

- (void)workOut
{
  NSArray<NSView *> *labels = [self labels];
  [self show: _list ? [self rangesInList: labels] : [self rangesIn: labels] in: labels];
}

- (NSMapTable *)rangesIn:(NSArray<NSView *> *)labels
{
  NSMapTable *now = [NSMapTable weakToStrongObjectsMapTable];
  NSView *from = _from, *to = _to;
  NSUInteger a = from ? [labels indexOfObjectIdenticalTo: from] : NSNotFound, b = to ? [labels indexOfObjectIdenticalTo: to] : NSNotFound;
  if (a == NSNotFound || b == NSNotFound) { _from = nil; _to = nil; }
  else
    {
      NSUInteger start = _fromPlace, end = _toPlace;
      if (a > b || (a == b && start > end)) { NSUInteger t = a; a = b; b = t; t = start; start = end; end = t; }
      for (NSUInteger i = a; i <= b; i++)
        {
          NSUInteger n = [TRWords(labels[i]) length], s = i == a ? MIN(start, n) : 0, e = i == b ? MIN(end, n) : n;
          if (e > s) [now setObject: [NSValue valueWithRange: NSMakeRange(s, e - s)] forKey: labels[i]];
        }
    }
  _some = [now count] > 0;
  return now;
}

- (void)show:(NSMapTable *)now in:(NSArray<NSView *> *)labels
{
  /* (By the labels: a weak table's keys can't be walked on GNUstep.) */
  for (NSView *l in labels)
    {
      NSValue *is = [now objectForKey: l], *was = [_ranges objectForKey: l];
      if (is != was && ![is isEqual: was]) [l setNeedsDisplay: YES];
    }
  _ranges = [now count] ? now : nil;
  if (gActive == nil) gActive = [NSMutableArray array];
  [gActive removeObjectIdenticalTo: self];
  if (_some) [gActive addObject: self];
  gTRTextSelections = [gActive count];
}

- (void)clear
{
  _from = nil;
  _to = nil;
  _first = _last = nil;
  if (_some) [self workOut];
}

/* A window has one. */
- (void)clearOthers
{
  NSWindow *w = [_box window];
  for (TRTextSelection *s in [gActive copy])
    if (s != self && (s->_box == nil || [s->_box window] == w)) [s clear];
}

- (void)selectFrom:(NSView *)from place:(NSUInteger)start to:(NSView *)to place:(NSUInteger)end
{
  _from = from; _fromPlace = start;
  if (_list) _first = [self endAt: from place: start];
  [self selectTo: to place: end];
}

/* Moves the end last set. */
- (void)selectTo:(NSView *)to place:(NSUInteger)end
{
  _to = to; _toPlace = end;
  if (_list) _last = [self endAt: to place: end];
  _keepsAcross = NO;
  [self clearOthers];
  [self workOut];
}

- (TRSelectEnd *)endAt:(NSView *)label place:(NSUInteger)place
{
  TRVirtualBox *list = _list;
  TRSelectEnd *e = [TRSelectEnd new];
  e->index = [list indexOfItemView: label];
  e->nth = e->index == NSNotFound ? 0 : [TRLabelsOfRow([list viewForItemAtIndex: e->index]) indexOfObjectIdenticalTo: label];
  e->place = place;
  return e;
}

/* ---- The list changes ---- */

- (void)inserted:(NSInteger)n at:(NSInteger)at
{
  for (TRSelectEnd *e in _first ? @[ _first, _last ] : @[])
    if (e->index != NSNotFound && e->index >= at) e->index += n;
}

/* To the nearest row that's still between the ends. */
- (void)put:(TRSelectEnd *)e at:(NSInteger)i upper:(BOOL)upper
{
  e->index = i;
  e->key = nil;
  e->texts = nil;
  e->nth = e->place = upper ? 0 : NSNotFound;
}

- (void)removed:(NSInteger)n at:(NSInteger)at
{
  if (_first == nil) return;
  BOOL turned = TREndsInOrder(_first, _last) == NSOrderedDescending;
  TRSelectEnd *a = turned ? _last : _first, *b = turned ? _first : _last;
  if (a->index == NSNotFound || b->index == NSNotFound) return;
  NSInteger end = at + n;
  BOOL goneA = a->index >= at && a->index < end, goneB = b->index >= at && b->index < end;
  if (goneA && goneB) { [self clear]; return; }
  if (goneA) [self put: a at: at upper: YES]; else if (a->index >= end) a->index -= n;
  if (goneB) [self put: b at: at - 1 upper: NO]; else if (b->index >= end) b->index -= n;
}

- (void)moved:(NSInteger)from to:(NSInteger)to
{
  for (TRSelectEnd *e in _first ? @[ _first, _last ] : @[])
    {
      if (e->index == NSNotFound) continue;
      if (e->index == from) { e->index = to; continue; }
      if (e->index > from) e->index--;
      if (e->index >= to) e->index++;
    }
}

/* before: where each key was. nil: what an index means now isn't known. */
- (void)reloaded:(NSMapTable *)before
{
  TRVirtualBox *list = _list;
  if (_first == nil) return;
  if (_first->key == nil || _last->key == nil) { [self clear]; return; }
  if (before == nil) { _first->index = _last->index = NSNotFound; return; }
  BOOL turned = TREndsInOrder(_first, _last) == NSOrderedDescending;
  TRSelectEnd *a = turned ? _last : _first, *b = turned ? _first : _last;
  NSInteger atA = [list indexOfItemWithKey: a->key], atB = [list indexOfItemWithKey: b->key];
  if (atA == NSNotFound || atB == NSNotFound)
    {
      NSNumber *wasA = [before objectForKey: a->key], *wasB = [before objectForKey: b->key];
      id up = nil, down = nil;
      NSInteger upAt = 0, downAt = 0;
      if (wasA != nil && wasB != nil)
        for (id k in before)
          {
            NSInteger was = [[before objectForKey: k] integerValue];
            if (was < [wasA integerValue] || was > [wasB integerValue] || [list indexOfItemWithKey: k] == NSNotFound) continue;
            if (up == nil || was < upAt) { up = k; upAt = was; }
            if (down == nil || was > downAt) { down = k; downAt = was; }
          }
      if (up == nil) { [self clear]; return; }
      if (atA == NSNotFound) { [self put: a at: atA = [list indexOfItemWithKey: up] upper: YES]; a->key = up; }
      if (atB == NSNotFound) { [self put: b at: atB = [list indexOfItemWithKey: down] upper: NO]; b->key = down; }
    }
  a->index = atA;
  b->index = atB;
}

/* ---- What's copied from a list ---- */

- (NSArray<TRSelectedItem *> *)items
{
  TRVirtualBox *list = _list;
  if (list == nil || _first == nil) return @[];
  [self workOut];
  if (!_some) return @[];
  TRSelectEnd *a = _first, *b = _last;
  if (TREndsInOrder(a, b) == NSOrderedDescending) { a = _last; b = _first; }
  id<TRVirtualDataSource> ds = list.dataSource;
  BOOL keys = [ds respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)];
  BOOL says = [ds respondsToSelector: @selector(virtualBox:selectableTextsOfItemAtIndex:)];
  NSCharacterSet *shown = [[NSCharacterSet whitespaceAndNewlineCharacterSet] invertedSet];
  NSMutableArray *out = [NSMutableArray array];
  for (NSInteger i = a->index; i <= b->index; i++)
    @autoreleasepool
      {
        NSArray<NSString *> *texts = nil;
        NSArray<NSNumber *> *beside = nil;
        NSView *row = [list viewForItemAtIndex: i];
        TRSelectEnd *end = i == a->index && a->texts ? a : i == b->index && b->texts ? b : nil;
        if (row) TRReadRow(row, &texts, &beside);
        else if (end) { texts = end->texts; beside = end->beside; }
        else if (says) texts = [ds virtualBox: list selectableTextsOfItemAtIndex: i];
        else if ((row = [list tr_spareViewForItem: i]) != nil) { TRReadRow(row, &texts, &beside); [list tr_spareViewRead: row]; }
        TRSelectedItem *it = [TRSelectedItem new];
        NSMutableArray *parts = [NSMutableArray array], *next = [NSMutableArray array];
        it->_whole = YES;
        for (NSUInteger nth = 0; nth < [texts count]; nth++)
          {
            NSString *t = texts[nth];
            NSRange r = [self rangeOf: nth length: [t length] in: i from: a to: b];
            NSRange letters = [t rangeOfCharacterFromSet: shown];
            NSUInteger end = NSMaxRange([t rangeOfCharacterFromSet: shown options: NSBackwardsSearch]);
            if (letters.length && (r.location > letters.location || NSMaxRange(r) < end)) it->_whole = NO;
            if (r.length == 0) continue;
            [next addObject: @((BOOL)(nth < [beside count] && [beside[nth] boolValue]))];
            [parts addObject: [t substringWithRange: r]];
          }
        /* A row at an end is in it when something of it is. */
        if ([parts count] == 0 && [texts count] && (i == a->index || i == b->index)) continue;
        it->_index = i;
        it->_key = keys ? [ds virtualBox: list keyForItemAtIndex: i] : nil;
        it->_texts = parts;
        it->_beside = next;
        if (texts == nil) _unread++;
        [out addObject: it];
      }
  return out;
}

- (NSString *)stringOfList
{
  NSMutableString *out = [NSMutableString string];
  _unread = 0;
  for (TRSelectedItem *it in [self items])
    for (NSUInteger i = 0; i < [it->_texts count]; i++)
      {
        if ([out length]) [out appendString: i > 0 && [it->_beside[i] boolValue] ? @" " : @"\n"];
        [out appendString: it->_texts[i]];
      }
  static BOOL told;
  if (_unread > 0 && !told)
    {
      told = YES;
      NSLog(@"Trellis: text-selection= on a <virtual>: %lu selected rows aren't built, and were left out of what's copied. "
            @"Give the data source -virtualBox:selectableTextsOfItemAtIndex:", (unsigned long)_unread);
    }
  return out;
}

- (void)selectAll
{
  TRVirtualBox *list = _list;
  if (list)
    {
      NSInteger n = list.virtualLayout.itemCount;
      if (n == 0) return;
      _first = [TRSelectEnd new];
      _last = [TRSelectEnd new];
      [self put: _last at: n - 1 upper: NO];
      _keepsAcross = NO;
      [self clearOthers];
      [self workOut];
      return;
    }
  NSArray<NSView *> *labels = [self labels];
  NSView *last = [labels lastObject];
  if (last) [self selectFrom: labels[0] place: 0 to: last place: [TRWords(last) length]];
}

- (NSString *)string
{
  if (_list) return [self stringOfList];
  if (_from == nil) return @"";
  [self workOut];
  NSMutableString *out = [NSMutableString string];
  NSRect before = NSZeroRect;
  for (NSView *l in [self labels])
    {
      NSValue *r = [_ranges objectForKey: l];
      if (r == nil) continue;
      NSRect at = [l convertRect: [l bounds] toView: nil];
      if ([out length])
        [out appendString: TRBeside(at, before) ? @" " : @"\n"];
      [out appendString: [TRWords(l) substringWithRange: [r rangeValue]]];
      before = at;
    }
  return out;
}

/* ---- The mouse ---- */

/* The label nearest to a point of the window: on its line first. */
- (NSView *)labelAt:(NSPoint)p
{
  NSView *best = nil;
  CGFloat bestY = 0, bestX = 0;
  for (NSView *l in [self labels])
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
  NSView *l = [self labelAt: p];
  if (l == nil || ![self began]) return;
  NSUInteger place = TRPlaceAt(l, p);
  /* (In a list the same view may be another row's by now.) */
  if (l == _to && place == _toPlace && _list == nil) return;
  [self selectTo: l place: place];
}

/* Past the edge of what the box scrolls in, or near it. */
- (BOOL)scroll:(NSPoint)p
{
  NSScrollView *sv = _list ?: [_box enclosingScrollView];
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
  NSPoint start = [event locationInWindow];
  NSUInteger link = TRLinkAt(view, start);
  if (TRPressAlreadyReleased(event))
    {
      TRConsumeLooseRelease();
      if (link != NSNotFound) TRFollow(view, link);
      else [self clear];
      return YES;
    }
  NSView *label = [self labelAt: start];
  if (label == nil) return NO;
  NSUInteger place = TRPlaceAt(label, start);
  BOOL selecting = NO;
  NSInteger clicks = [event clickCount];
  if (link == NSNotFound)
    {
      [self takeKeys];
      if (([event modifierFlags] & NSShiftKeyMask) && [self began])
        {
          [self moveTo: start];
          selecting = YES;
        }
      else if (clicks >= 2 && NSPointInRect(start, [label convertRect: [label bounds] toView: nil]))
        {
          NSString *s = TRWords(label);
          NSRange r = NSMakeRange(0, [s length]);
          if (clicks == 2)
            r = [TRIsRich(label) ? TRShown(label) : [(NSTextField *)label attributedStringValue] doubleClickAtIndex: MIN(place, r.length - 1)];
          else if (TRIsRich(label))
            {
              NSUInteger end = 0;
              [s getParagraphStart: &r.location end: NULL contentsEnd: &end forRange: NSMakeRange(MIN(place, r.length - 1), 0)];
              r.length = end - r.location;
            }
          [self selectFrom: label place: r.location to: label place: NSMaxRange(r)];
        }
      else [self clear];
    }
  if ([self track: event from: start label: label place: place link: link != NSNotFound selecting: selecting]) TRFollow(view, link);
  return YES;
}

/* A row's press that became a drag: as if it had begun here. */
- (void)takeOver:(NSEvent *)down now:(NSEvent *)event
{
  NSPoint start = [down locationInWindow];
  NSView *label = [self labelAt: start];
  if (label == nil) return;
  NSUInteger place = TRPlaceAt(label, start);
  [self takeKeys];
  [self selectFrom: label place: place to: label place: place];
  [self moveTo: [event locationInWindow]];
  [self track: event from: start label: label place: place link: NO selecting: YES];
}

/* Until the button is let go. YES: on the link it went down on. */
- (BOOL)track:(NSEvent *)event from:(NSPoint)start label:(NSView *)label place:(NSUInteger)place link:(BOOL)link selecting:(BOOL)selecting
{
  NSView *box = _box;
  NSWindow *window = [box window];
  NSPoint p = [event locationInWindow];
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                      untilDate: [NSDate dateWithTimeIntervalSinceNow: TRSelectTick]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      /* The app may have put something else in its place. */
      if ([box window] != window || ![window isVisible]) return NO;
      if (e != nil) p = [e locationInWindow];
      BOOL up = [e type] == NSLeftMouseUp && e != nil;
      if (!selecting && e != nil && hypot(p.x - start.x, p.y - start.y) >= TRSelectThreshold)
        {
          selecting = YES;
          if (link || ![self began])
            {
              if ([label window] != window) return NO;
              [self takeKeys];
              [self selectFrom: label place: place to: label place: place];
            }
        }
      if (selecting)
        {
          BOOL scrolled = e == nil && [self scroll: p];
          if (e != nil || scrolled) { [self moveTo: p]; [window displayIfNeeded]; }
        }
      if (up) return !selecting && link && [label window] == window;
    }
}

/* ---- Shift and the arrows ---- */

/* The next label up or down from a line, nearest to a place across. */
- (NSView *)labelFrom:(NSRect)line down:(BOOL)down across:(CGFloat)x
{
  NSView *best = nil;
  CGFloat bestY = 0, bestX = 0, middle = NSMidY(line);
  for (NSView *l in [self labels])
    {
      NSRect r = [l convertRect: [l bounds] toView: nil];
      if (down ? NSMaxY(r) > middle : NSMinY(r) < middle) continue;
      CGFloat dy = down ? middle - NSMaxY(r) : NSMinY(r) - middle, dx = MAX(0, MAX(NSMinX(r) - x, x - NSMaxX(r)));
      if (best != nil && (dy > bestY || (dy == bestY && dx >= bestX))) continue;
      best = l; bestY = dy; bestX = dx;
    }
  return best;
}

- (BOOL)move:(SEL)what
{
  static NSDictionary *moves;
  if (moves == nil)
    moves = @{ @"moveForward": @"+c", @"moveRight": @"+c", @"moveBackward": @"-c", @"moveLeft": @"-c",
               @"moveWordForward": @"+w", @"moveWordRight": @"+w", @"moveWordBackward": @"-w", @"moveWordLeft": @"-w",
               @"moveDown": @"+l", @"moveUp": @"-l",
               @"moveToEndOfParagraph": @"+p", @"moveToBeginningOfParagraph": @"-p",
               @"moveToEndOfDocument": @"+a", @"moveToBeginningOfDocument": @"-a" };
  NSString *name = NSStringFromSelector(what), *tail = @"AndModifySelection:";
  NSString *m = [name hasSuffix: tail] ? moves[[name substringToIndex: [name length] - [tail length]]] : nil;
  if (m == nil || ![self began]) return NO;
  BOOL on = [m hasPrefix: @"+"];
  unichar by = [m characterAtIndex: 1];
  TRVirtualBox *list = _list;
  if (list && by == 'a')
    {
      _last = [TRSelectEnd new];
      NSInteger to = on ? list.virtualLayout.itemCount - 1 : 0;
      [self put: _last at: to upper: !on];
      _keepsAcross = NO;
      [self workOut];
      [list scrollToItemAtIndex: to position: on ? TRVirtualScrollPositionBottom : TRVirtualScrollPositionTop];
      return YES;
    }
  if (list)
    {
      /* The row the end is in and the one it may go to have to be built. */
      for (NSInteger k = 0; k < 2; k++)
        {
          NSInteger row = _last->index + (on ? k : -k);
          if (row < 0 || row >= list.virtualLayout.itemCount || [list viewForItemAtIndex: row]) continue;
          [list scrollToItemAtIndex: row position: TRVirtualScrollPositionNearest];
          [list updateVirtualContent];
        }
      [self workOut];
    }
  NSArray<NSView *> *labels = [self labels];
  NSView *l = _to;
  NSUInteger i = l ? [labels indexOfObjectIdenticalTo: l] : NSNotFound;
  if (i == NSNotFound) return NO;
  NSString *s = TRWords(l);
  NSUInteger n = [s length], place = MIN(_toPlace, n);
  if (by == 'l')
    {
      NSRect caret = [l convertRect: TRCaret(l, place) toView: nil];
      CGFloat x = _keepsAcross ? _across : NSMinX(caret);
      /* A line on in this label, else the nearest one's first or last. */
      NSPoint p = NSMakePoint(x, on ? NSMinY(caret) - 1 : NSMaxY(caret) + 1);
      CGFloat last = NSMinY([l convertRect: TRCaret(l, n) toView: nil]), first = NSMaxY([l convertRect: TRCaret(l, 0) toView: nil]);
      NSView *to = l;
      if (on ? p.y <= last : p.y >= first)
        {
          to = [self labelFrom: caret down: on across: x];
          if (to != nil)
            {
              NSRect line = [to convertRect: TRCaret(to, on ? 0 : [TRWords(to) length]) toView: nil];
              p.y = NSMidY(line);
            }
        }
      [self selectTo: to ?: l place: to ? TRPlaceAt(to, p) : on ? n : 0];
      _keepsAcross = YES;
      _across = x;
    }
  else
    {
      if (by == 'a') { l = on ? [labels lastObject] : labels[0]; place = on ? [TRWords(l) length] : 0; }
      else if (by == 'p' && place != (on ? n : 0)) place = on ? n : 0;
      else if (place == (on ? n : 0))   /* on into the next label */
        {
          if (on ? i + 1 == [labels count] : i == 0) return YES;
          l = labels[on ? i + 1 : i - 1];
          s = TRWords(l);
          n = [s length];
          place = on ? 0 : n;
          if (by != 'c') place = by == 'p' ? (on ? n : 0) : [self wordFrom: place in: l on: on];
        }
      else if (by == 'c')
        {
          NSRange c = [s rangeOfComposedCharacterSequenceAtIndex: on ? place : place - 1];
          place = on ? NSMaxRange(c) : c.location;
        }
      else place = [self wordFrom: place in: l on: on];
      [self selectTo: l place: place];
    }
  NSView *now = _to;
  [now scrollRectToVisible: NSInsetRect(TRCaret(now, _toPlace), -2, 0)];
  return YES;
}

- (NSUInteger)wordFrom:(NSUInteger)place in:(NSView *)l on:(BOOL)on
{
  NSAttributedString *s = TRIsRich(l) ? TRShown(l) : [(NSTextField *)l attributedStringValue];
  NSUInteger to = [s nextWordFromIndex: place forward: on], n = [s length];
  if (to == NSNotFound || to > n || (on ? to <= place : to >= place)) to = on ? n : 0;
  return to;
}

- (BOOL)key:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  if (![self began] || !([event modifierFlags] & NSShiftKeyMask) || [cs length] != 1) return NO;
  unichar c = [cs characterAtIndex: 0];
  if (c < 0xF700 || c > 0xF8FF) return NO;
  TRSelectKeys *k = [TRSelectKeys new];
  k->selection = self;
  [k interpretKeyEvents: @[ event ]];
  return k->moved;
}
@end

/* A press a row has kept so far. */
static __weak NSView *gHeldRow;
static __weak TRTextSelection *gHeldFor;
static NSEvent *gHeld;

BOOL TRTextSelectionPress(NSView *view, NSEvent *event)
{
  /* One that's another's goes on up through the boxes, also to this one's. */
  static __weak NSEvent *others;
  TRTextSelection *s = nil;
  if ([event type] != NSLeftMouseDown || event == others) return NO;
  NSView *row = nil;
  gHeld = nil;
  for (NSView *v = view; v != nil; v = [v superview])
    {
      BOOL box = [v isKindOfClass: [TRBoxView class]];
      BOOL pressed = (box && [(TRBoxView *)v tr_takesPresses]) || ([v conformsToProtocol: @protocol(TRPressing)] && [v acceptsFirstResponder]);
      /* A row's press is its own until it moves; a drag, a pan and a row
         that's selected keep theirs. (A <rich-text> never gave its to the
         row round it.) */
      if ((gTRDrags && TRDragTakes(v)) || (box && ([(TRBoxView *)v tr_pans] || TRListSelectionHasRow(v)))
          || (pressed && !(box && v == view) && !TRIsRich(view)))
        {
          others = event;
          return NO;
        }
      if (pressed && v == view) row = v;
      if ((s = TRSelectionOf(v)) != nil) break;
    }
  if (s == nil) return NO;
  if (row == nil) return [s begin: event in: view];
  [s clear];
  others = gHeld = event;
  gHeldRow = row;
  gHeldFor = s;
  return NO;
}

BOOL TRTextSelectionTakesOver(NSView *row, NSEvent *event)
{
  TRTextSelection *s = gHeldFor;
  NSEvent *down = gHeld;
  if (down == nil || s == nil || gHeldRow != row || [event windowNumber] != [down windowNumber]) return NO;
  NSPoint a = [down locationInWindow], b = [event locationInWindow];
  if (hypot(b.x - a.x, b.y - a.y) < TRSelectThreshold) return NO;
  gHeld = nil;
  /* (A long press that was sent is over.) */
  if ([row conformsToProtocol: @protocol(TRPressing)] && ![[(id<TRPressing>)row tr_press] isDown]) return NO;
  [(TRBoxView *)row tr_dragBegan];
  [s takeOver: down now: event];
  return YES;
}

/* ---- Drawing ---- */

void TRTextSelectionRefresh(NSView *box)
{
  /* One whose box has gone. */
  for (TRTextSelection *old in [gActive copy]) if (old->_box == nil) [old clear];
  TRTextSelection *s = TRSelectionOf(box);
  if (s && s->_some) [s workOut];
  /* A row of a list. */
  if (s == nil)
    for (TRTextSelection *l in [gActive copy])
      if (l->_list != nil && [box superview] == [l->_list documentView]) [l workOut];
}

void TRTextSelectionInserted(TRVirtualBox *list, NSInteger at, NSInteger n) { [TRSelectionOf(list) inserted: n at: at]; }
void TRTextSelectionRemoved(TRVirtualBox *list, NSInteger at, NSInteger n) { [TRSelectionOf(list) removed: n at: at]; }
void TRTextSelectionMoved(TRVirtualBox *list, NSInteger from, NSInteger to) { [TRSelectionOf(list) moved: from to: to]; }
void TRTextSelectionReloaded(TRVirtualBox *list, NSMapTable *before) { [TRSelectionOf(list) reloaded: before]; }


static NSColor *TRSelectColour(TRTextSelection *s, NSString *token, NSColor *theme)
{
  NSString *css = s->_css ? s->_css([NSString stringWithFormat: @"var(%@)", token]) : nil;
  return ([css length] ? TRColorFromCSS(css) : nil) ?: theme;
}

void TRTextSelectionDraw(NSView *label, NSAttributedString *shown, NSRect rect, BOOL screenFonts)
{
  TRTextSelection *s = nil;
  NSValue *v = nil;
  for (s in gActive) if ((v = [s->_ranges objectForKey: label]) != nil) break;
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
  return s != nil && s->_some && [[box window] firstResponder] == box;
}
BOOL TRTextSelectionCanSelectAll(NSView *box)
{
  return TRSelectionOf(box) != nil && [[box window] firstResponder] == box;
}

BOOL TRTextSelectionKey(NSView *box, NSEvent *event)
{
  TRTextSelection *s = TRSelectionOf(box);
  return s != nil && [[box window] firstResponder] == box && [s key: event];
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
  if ([box isKindOfClass: [TRVirtualBox class]]) s->_list = (TRVirtualBox *)box;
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

@implementation TRSelectedItem
- (id)key { return nil; }
- (NSInteger)index { return 0; }
- (BOOL)isWhole { return NO; }
- (NSArray *)texts { return @[]; }
@end
@implementation TRTextSelection
- (NSString *)string { return @""; }
- (NSArray *)items { return @[]; }
- (void)selectAll {}
- (void)clear {}
@end
@implementation NSView (TRTextSelection)
- (TRTextSelection *)tr_textSelection { return nil; }
@end
void TRTextSelectionSet(NSView *box, SEL action, id target, NSString *(^css)(NSString *var)) { (void)box; (void)action; (void)target; (void)css; }
void TRTextSelectionLeaveOut(NSView *view) { (void)view; }
BOOL TRTextSelectionPress(NSView *view, NSEvent *event) { (void)view; (void)event; return NO; }
BOOL TRTextSelectionTakesOver(NSView *row, NSEvent *event) { (void)row; (void)event; return NO; }
BOOL TRTextSelectionKey(NSView *box, NSEvent *event) { (void)box; (void)event; return NO; }
void TRTextSelectionRefresh(NSView *box) { (void)box; }
void TRTextSelectionInserted(TRVirtualBox *list, NSInteger at, NSInteger n) { (void)list; (void)at; (void)n; }
void TRTextSelectionRemoved(TRVirtualBox *list, NSInteger at, NSInteger n) { (void)list; (void)at; (void)n; }
void TRTextSelectionMoved(TRVirtualBox *list, NSInteger from, NSInteger to) { (void)list; (void)from; (void)to; }
void TRTextSelectionReloaded(TRVirtualBox *list, NSMapTable *before) { (void)list; (void)before; }
void TRTextSelectionDraw(NSView *label, NSAttributedString *shown, NSRect rect, BOOL screenFonts) { (void)label; (void)shown; (void)rect; (void)screenFonts; }
BOOL TRTextSelectionHasKeys(NSView *box) { (void)box; return NO; }
BOOL TRTextSelectionCanCopy(NSView *box) { (void)box; return NO; }
BOOL TRTextSelectionCanSelectAll(NSView *box) { (void)box; return NO; }
void TRTextSelectionCopy(NSView *box) { (void)box; }
#endif
