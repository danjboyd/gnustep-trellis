/* TRSight.m - see TRSight.h.

   What is in sight is looked at once a turn, after the layouts and the
   layout-actions, for the scrollers that moved. In a <virtual> an element
   is known by its row's key (or index), not by its view, which is lent
   from row to row; anywhere else by its view.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRSight.h"
#import "TRLayoutAction.h"
#import "TRScrolling.h"
#import "TRVirtualBox.h"
#import "TRLoader.h"
#import "TRBinding.h"
#import "TRFocus.h"
#import "TRMarkup+Internal.h"

BOOL gTRSights = NO;

/* After TRLayoutAction.m's. */
static const NSUInteger TRSightOrder = 500200;

NSString *TRContextMenuRowKey(NSView *clicked);
void TRSetActionArgument(NSView *view, NSString *argument);

@interface TRSight : NSObject
{
@public
  __weak NSView *view;
  TRMarkupElement *element;
  SEL action;
  __weak id target;
  BOOL chain;            /* never had a target: the responder chain */
  CGFloat margin;
  BOOL inSight;          /* not in a <virtual> */
}
@end
@implementation TRSight
@end

/* Main thread, as every box. */
static NSMutableArray<TRSight *> *gSights;   /* those whose view has gone are dropped at the next look */
static NSMapTable<NSScrollView *, NSSet *> *gRowsInSight;      /* a <virtual>: @[ element, key, nth ] */
static NSMapTable<NSScrollView *, TRScrollKeeper *> *gKeepers;
static NSMutableArray<NSScrollView *> *gMoved;   /* held for the rest of the turn */

@interface TRScrollKeeper ()
- (void)moved;
- (void)write;
@end

@interface TRSightLooker : NSObject
+ (void)look;
@end

static void TRLookSoon(NSScrollView *view)
{
  if (gMoved == nil) gMoved = [NSMutableArray array];
  if ([gMoved indexOfObjectIdenticalTo: view] != NSNotFound) return;
  BOOL asked = [gMoved count] > 0;
  [gMoved addObject: view];
  if (asked) return;
  [[NSRunLoop currentRunLoop] performSelector: @selector(look) target: [TRSightLooker class] argument: nil
                                        order: TRSightOrder
                                        modes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]];
}

void TRVisibleActionSet(NSView *view, TRMarkupElement *element, SEL action, id target, CGFloat margin)
{
  if (gSights == nil)
    {
      gSights = [NSMutableArray array];
      gRowsInSight = [NSMapTable weakToStrongObjectsMapTable];
    }
  TRSight *s = [TRSight new];
  s->element = [element tr_shared] ?: element;
  s->action = action;
  s->target = target;
  s->chain = target == nil;
  s->margin = margin;
  s->view = view;
  [gSights addObject: s];
  gTRSights = gTRScrollActions = YES;
}

void TRSightMoved(NSScrollView *view)
{
  [[gKeepers objectForKey: view] moved];
  if ([gSights count] > 0) TRLookSoon(view);
}

static NSScrollView *TRScrollerOf(NSView *v)
{
  for (NSView *p = [v superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [NSScrollView class]]) return (NSScrollView *)p;
  return nil;
}

/* Whether the two overlap; one without a length counts on the edge too. */
static BOOL TROverlaps(CGFloat a, CGFloat al, CGFloat b, CGFloat bl)
{
  return al <= 0 ? a >= b && a <= b + bl : a < b + bl - 0.01 && b < a + al - 0.01;
}

static BOOL TRIsInSight(NSView *v, TRSight *s, NSScrollView *scroller, NSRect *place)
{
  NSView *doc = [scroller documentView];
  if (doc == nil || ![v isDescendantOf: doc] || [v isHiddenOrHasHiddenAncestor]) return NO;
  NSRect r = [v convertRect: [v bounds] toView: doc];
  if (NSWidth(r) <= 0 && NSHeight(r) <= 0) return NO;
  *place = r;
  NSRect seen = NSInsetRect([scroller documentVisibleRect], -s->margin, -s->margin);
  return TROverlaps(NSMinX(r), NSWidth(r), NSMinX(seen), NSWidth(seen)) && TROverlaps(NSMinY(r), NSHeight(r), NSMinY(seen), NSHeight(seen));
}

/* Up from the view itself (a <virtual>'s rows have no owner): nobody
   clicked, so the key window, where AppKit starts, may be another one. */
static id TRUpFrom(NSView *v, SEL action)
{
  for (NSResponder *r = v; r != nil; r = [r nextResponder])
    if ([r respondsToSelector: action]) return r;
  NSWindow *w = [v window];
  for (id o in @[ w ?: (id)[NSNull null], [w delegate] ?: (id)[NSNull null], [w windowController] ?: (id)[NSNull null], NSApp, [NSApp delegate] ?: (id)[NSNull null] ])
    if ([o respondsToSelector: action]) return o;
  return nil;
}

@implementation TRSightLooker

+ (void)lookIn:(NSScrollView *)scroller
{
  NSSize shown = [[scroller contentView] bounds].size;
  /* Out of sight as a whole: nothing in it came or went. Without a window
     gnustep-gui doesn't convert between views either. */
  if ([scroller window] == nil || shown.width <= 0 || shown.height <= 0 || [scroller isHiddenOrHasHiddenAncestor]) return;
  TRVirtualBox *list = [scroller isKindOfClass: [TRVirtualBox class]] ? (TRVirtualBox *)scroller : nil;
  id<TRVirtualDataSource> source = list.dataSource;
  BOOL keyed = [source respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)];
  BOOL up = ![[scroller documentView] isFlipped];
  NSSet *was = [gRowsInSight objectForKey: scroller];
  NSMutableSet *now = [NSMutableSet set];
  NSMutableArray *found = [NSMutableArray array];   /* @[ view, sight, y, x ] in sight */
  for (TRSight *s in gSights)
    {
      NSView *v = s->view;
      if (v == nil || TRScrollerOf(v) != scroller) continue;
      NSRect place = NSZeroRect;
      BOOL yes = TRIsInSight(v, s, scroller, &place);
      if (list == nil && !yes) s->inSight = NO;
      if (yes) [found addObject: @[ v, s, @(up ? -NSMaxY(place) : NSMinY(place)), @(NSMinX(place)) ]];
    }
  /* From the top down, whatever order the table has them in. */
  [found sortUsingComparator: ^NSComparisonResult (NSArray *a, NSArray *b) {
    NSComparisonResult r = [(NSNumber *)a[2] compare: b[2]];
    return r != NSOrderedSame ? r : [(NSNumber *)a[3] compare: b[3]];
  }];
  NSMutableArray *send = [NSMutableArray array];
  for (NSArray *f in found)
    {
      TRSight *s = f[1];
      if (list == nil)
        {
          if (!s->inSight) [send addObject: f];
          s->inSight = YES;
          continue;
        }
      NSInteger i = [list indexOfItemView: f[0]];
      if (i == NSNotFound) continue;   /* put aside for reuse */
      id key = (keyed ? [source virtualBox: list keyForItemAtIndex: i] : nil) ?: @(i);
      NSArray *who = nil;
      for (NSUInteger nth = 0; who == nil || [now containsObject: who]; nth++)   /* an <each> in the row: several of one element */
        who = @[ [NSValue valueWithNonretainedObject: s->element], key, @(nth) ];
      [now addObject: who];
      if (![was containsObject: who]) [send addObject: f];
    }
  if (list) [gRowsInSight setObject: now forKey: scroller];
  for (NSArray *f in send)
    {
      NSView *v = f[0];
      TRSight *s = f[1];
      id target = s->target;
      if (target == nil && s->chain) target = TRUpFrom(v, s->action);
      if (target == nil) continue;
      /* Its arg=, or else its key, for this message only: the view may be
         another row's next time. */
      BOOL lent = [v tr_actionArgument] == nil;
      if (lent) TRSetActionArgument(v, [v tr_dataValueForName: @"key"] ?: TRContextMenuRowKey(v));
      @try { [NSApp sendAction: s->action to: target from: v]; }
      @finally { if (lent) TRSetActionArgument(v, nil); }
    }
}

+ (void)look
{
  NSArray *moved = gMoved;
  gMoved = nil;
  for (NSUInteger i = [gSights count]; i-- > 0;)
    if (gSights[i]->view == nil) [gSights removeObjectAtIndex: i];
  for (NSScrollView *v in moved)
    {
      [[gKeepers objectForKey: v] write];
      [self lookIn: v];
    }
}

@end

/* ---- bind-scroll= ---- */

@implementation TRScrollKeeper
{
  __weak NSScrollView *_view;
  __weak id _context;
  NSString *_path;
  id _pending;           /* the model's place, not reached yet: rows and sizes are still to come */
  id _known;             /* the place the model has */
  NSPoint _at;           /* where it was last, with this much content in this much room: */
  NSSize _all, _shown;
  BOOL _writing, _placing;
}

- (instancetype)initWithView:(NSScrollView *)view context:(id)context path:(NSString *)path
{
  if ((self = [super init]) != nil)
    {
      _view = view;
      _context = context;
      _path = [path copy];
      if (gKeepers == nil) gKeepers = [NSMapTable weakToWeakObjectsMapTable];
      [gKeepers setObject: self forKey: view];
      gTRSights = gTRScrollActions = YES;
      [self modelChanged];
    }
  return self;
}

- (BOOL)across
{
  NSScrollView *v = _view;
  return [v isKindOfClass: [TRVirtualBox class]] ? ((TRVirtualBox *)v).scrollsHorizontally : [v hasHorizontalScroller] && ![v hasVerticalScroller];
}

/* Rows are measured as they show, so a distance from the top isn't the
   same place next time: with keys it's a row, and how far into it. */
- (id<TRVirtualDataSource>)keys
{
  NSScrollView *v = _view;
  id<TRVirtualDataSource> s = [v isKindOfClass: [TRVirtualBox class]] ? ((TRVirtualBox *)v).dataSource : nil;
  return [s respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)] ? s : nil;
}

- (id)place
{
  NSScrollView *v = _view;
  if ([v isKindOfClass: [TRScrollBox class]] && ((TRScrollBox *)v).followsEnd && ((TRScrollBox *)v).atEnd) return nil;
  if ([v isKindOfClass: [TRVirtualBox class]] && ((TRVirtualBox *)v).followsEnd && ((TRVirtualBox *)v).atEnd) return nil;
  NSPoint p = [v trellisScrollOffset];
  CGFloat at = [self across] ? p.x : p.y;
  id<TRVirtualDataSource> keys = [self keys];
  if (keys == nil) return @(round(at * 100) / 100);
  TRVirtualBox *list = (TRVirtualBox *)v;
  if (list.virtualLayout.itemCount == 0) return nil;
  TRVirtualAnchor a = [list.virtualLayout anchorForOffset: at];
  id key = a.item == NSNotFound ? nil : [keys virtualBox: list keyForItemAtIndex: a.item];
  return key ? @{ @"key": key, @"offset": @(round(a.delta * 100) / 100) } : nil;
}

- (void)remember
{
  NSScrollView *v = _view;
  _at = [v trellisScrollOffset];
  _all = [[v documentView] frame].size;
  _shown = [[v contentView] bounds].size;
}

- (void)goTo:(CGFloat)at
{
  NSScrollView *v = _view;
  NSPoint p = [v trellisScrollOffset];
  if ([self across]) p.x = at; else p.y = at;
  [v setTrellisScrollOffset: p];
}

- (void)reach
{
  NSScrollView *v = _view;
  if (v == nil || _pending == nil || _placing) return;
  NSSize shown = [[v contentView] bounds].size;
  if (shown.width <= 0 || shown.height <= 0) return;
  if ([v isKindOfClass: [TRVirtualBox class]] && ![(TRVirtualBox *)v tr_canBuild]) return;
  _placing = YES;
  if ([_pending isKindOfClass: [NSNumber class]])
    {
      double at = [_pending doubleValue];
      [self goTo: at];
      NSPoint max = [v trellisMaximumScrollOffset];
      if (([self across] ? max.x : max.y) >= at - 0.5) _pending = nil;   /* else there's more to come */
    }
  else
    {
      TRVirtualBox *list = (TRVirtualBox *)v;
      id key = _pending[@"key"];
      NSInteger i = [self keys] ? [list indexOfItemWithKey: key] : NSNotFound;
      if (i != NSNotFound)
        {
          double into = [_pending[@"offset"] doubleValue];
          [list scrollToItemAtIndex: i position: TRVirtualScrollPositionTop];
          [self goTo: [list.virtualLayout offsetForAnchor: (TRVirtualAnchor){ i, into }]];
          _pending = nil;
        }
    }
  [self remember];
  _placing = NO;
}

- (void)modelChanged
{
  if (_writing) return;
  id now = TRBindingValue(_context, _path);
  /* nil: no place kept, so it stays where it is. */
  if (now == [NSNull null] || !([now isKindOfClass: [NSNumber class]] || ([now isKindOfClass: [NSDictionary class]] && now[@"key"] && [_view isKindOfClass: [TRVirtualBox class]]))) now = nil;
  if (now == nil || [now isEqual: _known]) { if (now == nil) { _pending = nil; _known = nil; } return; }
  _known = _pending = now;
  [self reach];
}

- (void)moved
{
  NSScrollView *v = _view;
  if (v == nil || _placing) return;
  if (_pending)
    {
      NSPoint p = [v trellisScrollOffset];
      BOOL same = NSEqualSizes(_all, [[v documentView] frame].size) && NSEqualSizes(_shown, [[v contentView] bounds].size);
      /* Scrolled by someone while it waited for more: that's the place now. */
      if (same && (fabs(p.x - _at.x) > 0.5 || fabs(p.y - _at.y) > 0.5)) _pending = nil;
      else [self reach];
    }
  if (_pending == nil) TRLookSoon(v);
}

- (void)write
{
  NSScrollView *v = _view;
  id context = _context;
  if (v == nil || context == nil || _pending || [v isHiddenOrHasHiddenAncestor]) return;
  NSSize shown = [[v contentView] bounds].size;
  if (shown.width <= 0 || shown.height <= 0) return;
  id now = [self place];
  if (now == _known || [now isEqual: _known]) return;
  _known = now;
  _writing = YES;
  TRBindingWrite(context, _path, now);
  _writing = NO;
}

@end
