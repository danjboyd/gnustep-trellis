/* TRDrag.m - see TRDrag.h.

   The press is an ordinary one until the pointer has gone 4 points; from
   there a loop of its own takes the events, so a drag has its end even if
   its element is replaced. Each turn of the loop looks whether what's
   dragged is still there before anything is sent.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDrag+Internal.h"
#import "TRContextMenu+Internal.h"
#import "TRFocus.h"
#import "TRTransition.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRScrolling.h"
#import "TROutlineView.h"

#ifdef GNUSTEP
#define TRDragOver NSCompositeSourceOver
static const NSUInteger TRMouseEvents = NSLeftMouseDraggedMask | NSLeftMouseUpMask, TRKeyEvents = NSKeyDownMask | NSFlagsChangedMask;
#else
#define TRDragOver NSCompositingOperationSourceOver
static const NSEventMask TRMouseEvents = NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp,
                         TRKeyEvents = NSEventMaskKeyDown | NSEventMaskFlagsChanged;
#endif

BOOL gTRDrags = NO;

static const CGFloat TRDragThreshold = 4, TRDragEdge = 24, TRDragScrollStep = 10;
static const NSTimeInterval TRDragTick = 0.025;

NSBitmapImageRep *TRViewPicture(NSView *v);       /* TRTransition.m */
BOOL TRAppJustActivated(void);                    /* TRLoader.m, GNUstep */
BOOL TRPressAlreadyReleased(NSEvent *down);
NSColor *TRColorFromCSS(NSString *css);

@interface TRBoxView (TRDrag)
- (void)tr_dragBegan;
@end
@interface TRVirtualBox (TRDrag)
- (NSUInteger)tr_reloads;
@end

@implementation TRDragPlace
@end

@interface TRDrag ()
{
@public
  TRDragPhase _phase;
  id _key, _dropKey, _beforeKey, _parentKey;
  NSString *_type;
  NSPoint _locationInWindow, _startInWindow;
  NSEventModifierFlags _modifierFlags;
  __weak NSWindow *_window;
  __weak NSView *_view;
  __weak NSView *_dropView;
}
@end
@implementation TRDrag
@synthesize phase = _phase, key = _key, dropKey = _dropKey, beforeKey = _beforeKey, parentKey = _parentKey, type = _type;
@synthesize locationInWindow = _locationInWindow, startInWindow = _startInWindow, modifierFlags = _modifierFlags;
@synthesize window = _window, view = _view, dropView = _dropView;
- (NSString *)tr_actionArgument
{
  return _key == nil || [_key isKindOfClass: [NSString class]] ? _key : [_key description];
}
@end

/* ---- What the markup says ---- */

@interface TRDragUse : NSObject
{
@public
  SEL drag, drop, reorder;
  NSString *type;
  NSSet *dropTypes;
  __weak id owner;
  BOOL chain;
}
@end
@implementation TRDragUse
@end

/* Main thread, as every box. */
static NSMapTable<NSView *, TRDragUse *> *gUses;

static TRDragUse *TRUse(NSView *v) { return v == nil ? nil : [gUses objectForKey: v]; }

static TRDragUse *TRUseMake(NSView *v)
{
  gTRDrags = YES;
  if (gUses == nil) gUses = [NSMapTable weakToStrongObjectsMapTable];
  TRDragUse *u = TRUse(v);
  if (u == nil) [gUses setObject: u = [TRDragUse new] forKey: v];
  return u;
}

void TRDragSetAction(NSView *view, NSString *attribute, SEL action, id target)
{
  TRDragUse *u = TRUseMake(view);
  u->owner = target;
  u->chain = target == nil;
  if ([attribute isEqualToString: @"drag-action"]) u->drag = action;
  else if ([attribute isEqualToString: @"drop-action"]) u->drop = action;
  else u->reorder = action;
}

void TRDragSetType(NSView *view, NSString *type) { TRUseMake(view)->type = [type copy]; }
void TRDragSetDropTypes(NSView *view, NSSet *types) { TRUseMake(view)->dropTypes = [types copy]; }

static void TRSend(TRDragUse *u, SEL action, TRDrag *d)
{
  id to = u->owner;
  if (action == NULL || (to == nil && !u->chain)) return;
  [NSApp sendAction: action to: to from: d];
}

/* ---- Lists and keys ---- */

/* The <virtual> a view is an item of (its row, not something in it). */
static TRVirtualBox *TRListOfItem(NSView *v)
{
  NSView *l = [[[v superview] superview] superview];
  return [l isKindOfClass: [TRVirtualBox class]] && [(TRVirtualBox *)l documentView] == [v superview] ? (TRVirtualBox *)l : nil;
}

/* The list's own, or the <table>'s or <outline>'s it's the body of. */
static TRDragUse *TRListUse(TRVirtualBox *list, TROutlineView **outline)
{
  if (list == nil) return nil;
  NSView *o = [list superview];
  if ([o isKindOfClass: [TRTableView class]])
    {
      if (outline && [o isKindOfClass: [TROutlineView class]]) *outline = (TROutlineView *)o;
      return TRUse(o);
    }
  return TRUse(list);
}

static id TRKeyAt(TRVirtualBox *list, NSInteger i)
{
  if (i == NSNotFound || i < 0 || i >= [list.dataSource numberOfItemsInVirtualBox: list]
      || ![list.dataSource respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)]) return nil;
  return [list.dataSource virtualBox: list keyForItemAtIndex: i];
}

static id TRRowKey(NSView *v, TRVirtualBox **list)
{
  for (; v != nil; v = [v superview])
    {
      id k = TREachKeyForView(v);
      if (k) return k;
      TRVirtualBox *l = TRListOfItem(v);
      if (l == nil) continue;
      if (list) *list = l;
      return TRKeyAt(l, [l indexOfItemView: v]);
    }
  return nil;
}

static id TRKeyOf(NSView *v)
{
  return [v tr_actionArgument] ?: [v tr_dataValueForName: @"key"] ?: TRRowKey(v, NULL);
}

BOOL TRDragReorders(NSView *v)
{
  TRDragUse *u = TRUse(v);
  if (u != nil && u->reorder != NULL && ![v isKindOfClass: [TRVirtualBox class]] && ![v isKindOfClass: [TRTableView class]]) return YES;
  u = TRListUse(TRListOfItem(v), NULL);
  return u != nil && u->reorder != NULL;
}

BOOL TRDragTakes(NSView *v)
{
  TRDragUse *u = TRUse(v);
  return (u != nil && (u->drag != NULL || u->type != nil)) || TRDragReorders(v);
}

/* ---- What's drawn over the window ---- */

@interface TRDragOverlay : NSView <TRUnmanagedSubview>
{
@public
  NSBitmapImageRep *picture;
  NSRect at, mark;
  BOOL frame;
}
@end
@implementation TRDragOverlay
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)drawRect:(NSRect)r
{
  (void)r;
  if (!NSIsEmptyRect(mark))
    {
      [(TRColorFromCSS(@"AccentColor") ?: [NSColor selectedControlColor]) set];
      if (frame)
        {
          NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(mark, 1, 1) xRadius: 4 yRadius: 4];
          [p setLineWidth: 2];
          [p stroke];
        }
      else NSRectFill(mark);
    }
  if (picture)
    [picture drawInRect: at fromRect: NSZeroRect operation: TRDragOver fraction: 0.75 respectFlipped: YES hints: nil];
}
- (void)showMark:(NSRect)m frame:(BOOL)f
{
  if (NSEqualRects(m, mark) && f == frame) return;
  if (!NSIsEmptyRect(mark)) [self setNeedsDisplayInRect: NSInsetRect(mark, -2, -2)];
  mark = m;
  frame = f;
  if (!NSIsEmptyRect(mark)) [self setNeedsDisplayInRect: NSInsetRect(mark, -2, -2)];
}
- (void)movePictureTo:(NSRect)r
{
  if (picture == nil || NSEqualRects(r, at)) return;
  [self setNeedsDisplayInRect: NSInsetRect(at, -1, -1)];
  at = r;
  [self setNeedsDisplayInRect: NSInsetRect(at, -1, -1)];
}
@end

static NSRect TRInWindow(NSView *v) { return [v convertRect: [v bounds] toView: nil]; }

/* The deepest view at a point, whichever takes clicks. */
static NSView *TRViewAt(NSView *v, NSPoint windowPoint)
{
  if (v == nil || [v isHidden] || [v isKindOfClass: [TRDragOverlay class]]) return nil;
  if (!NSPointInRect(windowPoint, [v convertRect: [v visibleRect] toView: nil])) return nil;
  for (NSView *s in [[v subviews] reverseObjectEnumerator])
    {
      NSView *in = TRViewAt(s, windowPoint);
      if (in) return in;
    }
  return v;
}

/* ---- Where a row goes ---- */

@interface TRDragRow : NSObject
{
@public
  id key, next;     /* next: the key after it, or nil */
  NSRect rect;      /* in the window */
}
@end
@implementation TRDragRow
@end

static NSArray<TRDragRow *> *TRRowsOf(NSView *source, TRVirtualBox *list)
{
  NSMutableArray *out = [NSMutableArray array];
  if (list)
    {
      [[list realizedIndexes] enumerateIndexesUsingBlock: ^(NSUInteger i, BOOL *stop) {
        (void)stop;
        NSView *v = [list viewForItemAtIndex: (NSInteger)i];
        id k = TRKeyAt(list, (NSInteger)i);
        if (v == nil || k == nil || [v isHidden]) return;
        TRDragRow *r = [TRDragRow new];
        r->key = k;
        r->next = TRKeyAt(list, (NSInteger)i + 1);
        r->rect = TRInWindow(v);
        [out addObject: r];
      }];
      return out;
    }
  TRDragRow *last = nil;
  for (NSArray *e in TREachRows(source))
    {
      NSRect all = NSZeroRect;
      for (NSView *v in e[1]) if (![v isHidden]) all = NSIsEmptyRect(all) ? TRInWindow(v) : NSUnionRect(all, TRInWindow(v));
      if (last) last->next = e[0];
      last = [TRDragRow new];
      last->key = e[0];
      last->rect = all;
      [out addObject: last];
    }
  return out;
}

static CGFloat TRFar(NSPoint p, NSRect r)
{
  CGFloat dx = MAX(0, MAX(NSMinX(r) - p.x, p.x - NSMaxX(r))), dy = MAX(0, MAX(NSMinY(r) - p.y, p.y - NSMaxY(r)));
  return dx * dx + dy * dy;
}

/* Rows beside one another, not above. */
static BOOL TRSideways(TRDragRow *a, TRDragRow *b)
{
  return a != nil && b != nil && MIN(NSMaxY(a->rect), NSMaxY(b->rect)) - MAX(NSMinY(a->rect), NSMinY(b->rect)) > 1;
}

/* Rows above one another. */
static BOOL TRStacked(TRDragRow *a, TRDragRow *b)
{
  return MIN(NSMaxX(a->rect), NSMaxX(b->rect)) - MAX(NSMinX(a->rect), NSMinX(b->rect)) > 1;
}

static TRDragPlace *TRPlaceIn(NSArray<TRDragRow *> *rows, id key, NSPoint p, BOOL rtl)
{
  NSUInteger at = NSNotFound;
  CGFloat best = 0;
  for (NSUInteger i = 0; i < [rows count]; i++)
    {
      if (NSIsEmptyRect(rows[i]->rect)) continue;
      CGFloat d = TRFar(p, rows[i]->rect);
      if (at == NSNotFound || d < best) { at = i; best = d; }
    }
  if (at == NSNotFound) return nil;
  TRDragRow *r = rows[at], *prev = at > 0 ? rows[at - 1] : nil, *next = at + 1 < [rows count] ? rows[at + 1] : nil;
  BOOL side = TRSideways(r, next) || TRSideways(prev, r);
  BOOL after = side ? (p.x > NSMidX(r->rect)) != rtl : p.y < NSMidY(r->rect);
  id before = after ? r->next : r->key;
  if ([before isEqual: key] || (after && [r->key isEqual: key])) return nil;
  /* Before the one that follows it already: it stays. */
  if (!after && prev != nil && [prev->key isEqual: key]) return nil;
  TRDragPlace *place = [TRDragPlace new];
  place->before = before;
  TRDragRow *other = after ? next : prev;
  NSRect q = r->rect;
  if (side)
    {
      BOOL right = after != rtl;
      CGFloat x = right ? NSMaxX(q) : NSMinX(q);
      if (TRSideways(r, other)) x = (x + (right ? NSMinX(other->rect) : NSMaxX(other->rect))) / 2;
      place->mark = NSMakeRect(floor(x) - 1, NSMinY(q), 2, NSHeight(q));
    }
  else
    {
      CGFloat y = after ? NSMinY(q) : NSMaxY(q);
      if (other && !NSIsEmptyRect(other->rect) && TRStacked(r, other)) y = (y + (after ? NSMaxY(other->rect) : NSMinY(other->rect))) / 2;
      place->mark = NSMakeRect(NSMinX(q), floor(y) - 1, NSWidth(q), 2);
    }
  return place;
}

/* ---- One drag ---- */

@interface TRDragSession : NSObject
{
@public
  __weak NSView *source;
  __weak NSWindow *window;         /* weak: a press that was a click stays in gPress */
  TRDragUse *use, *reorder;        /* the element's, and its list's */
  id key, rowKey;
  __weak TRVirtualBox *list;       /* the row's, in a <virtual> */
  BOOL inList;
  __weak TROutlineView *outline;
  NSUInteger reloads;
  NSPoint start, point;
  NSEventModifierFlags flags;
  TRDragOverlay *overlay;
  NSRect from;                     /* the element's, where it was */
  __weak NSView *shown;              /* with :state(dragging) */
  __weak NSView *target;           /* with :state(drop-target) */
  TRDragPlace *place;
}
@end

static TRDragSession *gPress;      /* pressed, not a drag yet */
static BOOL gDragging;

@implementation TRDragSession

+ (instancetype)sessionFor:(NSView *)view at:(NSPoint)p
{
  NSView *v = view;
  while (v != nil && !TRDragTakes(v)) v = [v superview];
  if (v == nil || [v window] == nil) return nil;
  TRDragSession *s = [TRDragSession new];
  s->source = v;
  s->window = [v window];
  s->start = s->point = p;
  TRDragUse *u = TRUse(v);
  if (u != nil && (u->drag != NULL || u->type != nil)) s->use = u;
  TRVirtualBox *l = nil;
  s->rowKey = TRRowKey(v, &l);
  s->list = l;
  s->inList = l != nil;
  s->reloads = [l tr_reloads];
  if (TRDragReorders(v) && s->rowKey != nil)
    {
      TROutlineView *o = nil;
      TRDragUse *lu = TRListUse(TRListOfItem(v), &o);
      s->reorder = lu != nil && lu->reorder != NULL ? lu : u;
      s->outline = o;
    }
  s->key = s->use ? TRKeyOf(v) : s->rowKey;
  return s->use != nil || s->reorder != nil ? s : nil;
}

/* What's dragged is still what it was. */
- (BOOL)alive
{
  NSView *v = source;
  if (window == nil || ![window isVisible]) return NO;
  if (inList)
    {
      if ([list window] != window) return NO;
      if (rowKey) return [list indexOfItemWithKey: rowKey] != NSNotFound;
      return v != nil && [v window] == window && [list tr_reloads] == reloads;
    }
  if (v == nil || [v window] != window) return NO;
  if (rowKey != nil && ![TRRowKey(v, NULL) isEqual: rowKey]) return NO;
  return use == nil || key == nil || [TRKeyOf(v) isEqual: key];
}

- (TRDrag *)drag:(TRDragPhase)phase key:(id)k
{
  TRDrag *d = [TRDrag new];
  d->_phase = phase;
  d->_key = k;
  d->_type = use ? use->type : nil;
  d->_startInWindow = start;
  d->_locationInWindow = point;
  d->_modifierFlags = flags;
  d->_window = window;
  d->_view = source;
  return d;
}

- (void)say:(TRDragPhase)phase
{
  if (use != nil && use->drag != NULL) TRSend(use, use->drag, [self drag: phase key: key]);
}

/* The states follow the row to another view as a list scrolls. */
- (void)showDragging
{
  NSView *v = source;
  if (list && rowKey)
    {
      NSInteger i = [list indexOfItemWithKey: rowKey];
      NSView *item = i == NSNotFound ? nil : [list viewForItemAtIndex: i];
      if (v == nil || item == nil || ![v isDescendantOf: item]) v = item;
    }
  if (v == shown) return;
  if (shown) TRSetBoundState(shown, @"dragging", NO);
  shown = v;
  if (v) TRSetBoundState(v, @"dragging", YES);
}

- (void)setTarget:(NSView *)v
{
  if (v == target) return;
  if (target) TRSetBoundState(target, @"drop-target", NO);
  target = v;
  if (v) TRSetBoundState(v, @"drop-target", YES);
}

- (NSView *)listView
{
  if (reorder == nil) return nil;
  if (outline) return outline;
  return list ?: [source superview];
}

- (void)lookUnder
{
  if (overlay == nil) return;
  NSView *under = TRViewAt([window contentView], point), *lv = [self listView];
  BOOL overList = lv != nil && NSPointInRect(point, [lv convertRect: [lv visibleRect] toView: nil]);
  NSView *to = nil;
  if (use != nil && use->type != nil)
    for (NSView *v = under; v != nil && to == nil; v = [v superview])
      {
        if (overList && v == lv) break;   /* its own list, before what's round it */
        TRDragUse *u = TRUse(v);
        if (u != nil && u->drop != NULL && (u->dropTypes == nil || [u->dropTypes containsObject: use->type])
            && !(source && [v isDescendantOf: source])) to = v;
      }
  [self setTarget: to];
  place = nil;
  if (to == nil && overList)
    place = outline ? [outline tr_dragPlaceForKey: rowKey at: point]
                    : TRPlaceIn(TRRowsOf(source, list), rowKey, point, [lv isKindOfClass: [TRBoxView class]] && [(TRBoxView *)lv tr_isRightToLeft]);
  [overlay showMark: place ? [overlay convertRect: place->mark fromView: nil] : NSZeroRect frame: place && place->inside];
  [overlay movePictureTo: [overlay convertRect: NSOffsetRect(from, point.x - start.x, point.y - start.y) fromView: nil]];
}

/* Near the edge of what scrolls under the pointer. */
- (BOOL)scroll
{
  if (overlay == nil) return NO;
  NSScrollView *sv = [TRViewAt([window contentView], point) enclosingScrollView];
  if (sv == nil) return NO;
  NSRect r = TRInWindow([sv contentView]);
  if ([sv isKindOfClass: [TRVirtualBox class]] && ((TRVirtualBox *)sv).scrollsHorizontally)
    {
      CGFloat side = MIN(TRDragEdge, NSWidth(r) / 4), dx = point.x > NSMaxX(r) - side ? TRDragScrollStep : point.x < NSMinX(r) + side ? -TRDragScrollStep : 0;
      NSPoint was = [sv trellisScrollOffset];
      CGFloat x = MAX(0, MIN(was.x + dx, [sv trellisMaximumScrollOffset].x));
      if (x == was.x) return NO;
      [sv setTrellisScrollOffset: NSMakePoint(x, was.y)];
      return YES;
    }
  CGFloat edge = MIN(TRDragEdge, NSHeight(r) / 4), by = 0;
  if (point.y > NSMaxY(r) - edge) by = -TRDragScrollStep;
  else if (point.y < NSMinY(r) + edge) by = TRDragScrollStep;
  if (by == 0) return NO;
  NSPoint o = [sv trellisScrollOffset];
  CGFloat y = MAX(0, MIN(o.y + by, [sv trellisMaximumScrollOffset].y));
  if (y == o.y) return NO;
  [sv setTrellisScrollOffset: NSMakePoint(o.x, y)];
  return YES;
}

- (void)putAway
{
  [self setTarget: nil];
  if (shown) TRSetBoundState(shown, @"dragging", NO);
  shown = nil;
  [overlay removeFromSuperview];
  overlay = nil;
}

- (void)run:(NSEvent *)event
{
  gDragging = YES;
  NSWindow *hold = window;
  (void)hold;
  for (NSView *v = source; v != nil; v = [v superview])
    if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v tr_dragBegan];
  if (reorder != nil || (use != nil && use->type != nil))
    {
      NSView *root = [window contentView];
      from = TRInWindow(source);
      overlay = [[TRDragOverlay alloc] initWithFrame: [root bounds]];
      overlay->picture = TRViewPicture(source);
      [overlay setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [root addSubview: overlay];
      overlay->at = [overlay convertRect: from fromView: nil];
      [self showDragging];
    }
  flags = [event modifierFlags];
  NSPoint now = [event locationInWindow];
  point = start;
  [self say: TRDragPhaseBegan];
  point = now;
  TRDragPhase end = TRDragPhaseCancelled;
  BOOL told = NO;
  while ([self alive])
    {
      if (!told)
        {
          told = YES;
          [self say: TRDragPhaseChanged];
          if (![self alive]) break;
          [self lookUnder];
          [window displayIfNeeded];
        }
      NSEvent *e = [NSApp nextEventMatchingMask: TRMouseEvents | TRKeyEvents untilDate: [NSDate dateWithTimeIntervalSinceNow: TRDragTick]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (![self alive]) break;
      if (overlay) [self showDragging];
      if (e == nil)
        {
          if ([self scroll]) { [self lookUnder]; [window displayIfNeeded]; }
          continue;
        }
      if ([e type] == NSEventTypeKeyDown)
        {
          if ([[e charactersIgnoringModifiers] isEqualToString: @"\033"]) break;
          continue;
        }
      BOOL moved = [e type] != NSEventTypeFlagsChanged && !NSEqualPoints(point, [e locationInWindow]);
      if (moved) point = [e locationInWindow];
      if ([e modifierFlags] != flags) { flags = [e modifierFlags]; moved = YES; }
      if ([e type] == NSEventTypeLeftMouseUp)
        {
          if (moved) [self lookUnder];
          end = TRDragPhaseEnded;
          break;
        }
      if (moved) told = NO;
    }
  NSView *to = target;
  TRDragPlace *at = place;
  id toKey = to ? TRKeyOf(to) : nil;
  [self putAway];
  gDragging = NO;
  [self say: end];
  if (end != TRDragPhaseEnded || (to == nil && at == nil) || ![self alive]) return;
  if (to != nil && [to window] == window)
    {
      TRDrag *d = [self drag: TRDragPhaseEnded key: key];
      d->_dropView = to;
      d->_dropKey = toKey;
      TRDragUse *u = TRUse(to);
      if (u) TRSend(u, u->drop, d);
    }
  else if (at != nil) [self moveTo: at];
}

- (void)moveTo:(TRDragPlace *)at
{
  TRDrag *d = [self drag: TRDragPhaseEnded key: rowKey];
  d->_beforeKey = at->before;
  d->_parentKey = at->parent;
  TRSend(reorder, reorder->reorder, d);
}
@end

/* ---- The press ---- */

void TRDragPress(NSView *view, NSEvent *event)
{
  if (gDragging || [event type] != NSEventTypeLeftMouseDown) return;
  /* The innermost view hears of a press first, and those round it after. */
  if (gPress != nil && gPress->window == [view window] && NSEqualPoints(gPress->start, [event locationInWindow]) && [gPress alive]) return;
  gPress = [TRDragSession sessionFor: view at: [event locationInWindow]];
}

void TRDragPressTaken(void) { gPress = nil; }

static BOOL TRFarEnough(NSPoint a, NSPoint b) { return hypot(a.x - b.x, a.y - b.y) >= TRDragThreshold; }

BOOL TRDragMoved(NSView *view, NSEvent *event)
{
  (void)view;
  if (gPress == nil || gDragging || !TRFarEnough([event locationInWindow], gPress->start)) return NO;
  TRDragSession *s = gPress;
  gPress = nil;
  if (![s alive]) return NO;
  [s run: event];
  return YES;
}

BOOL TRDragButtonPress(NSButton *b, NSEvent *event)
{
  if (gDragging || ![b isEnabled] || [event type] != NSEventTypeLeftMouseDown || !TRDragTakes(b)) return NO;
#ifdef GNUSTEP
  if (TRPressAlreadyReleased(event)) return NO;
  /* The press that activated the app: its release may have gone there, so
     nothing for half a second is a click (TRActivatingClick). */
  NSDate *over = TRAppJustActivated() ? [NSDate dateWithTimeIntervalSinceNow: 0.5] : nil;
#endif
  TRDragSession *s = [TRDragSession sessionFor: b at: [event locationInWindow]];
  if (s == nil) return NO;
  [b highlight: YES];
  [[b window] displayIfNeeded];
  BOOL gone = NO, dragged = NO;
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: TRMouseEvents
                                      untilDate: [NSDate dateWithTimeIntervalSinceNow: TRDragTick]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (![s alive]) { gone = YES; break; }
#ifdef GNUSTEP
      if (e == nil && over != nil && [over timeIntervalSinceNow] < 0)
        {
          [b highlight: NO];
          [b performClick: b];
          return YES;
        }
      if (e != nil) over = nil;
#endif
      if (e == nil) continue;
      if ([e type] == NSEventTypeLeftMouseUp) { [NSApp postEvent: e atStart: YES]; break; }   /* a click, which the button makes */
      if (!TRFarEnough([e locationInWindow], s->start)) continue;
      [b highlight: NO];
      dragged = YES;
      [s run: e];
      break;
    }
  if (gone) [b highlight: NO];
  return gone || dragged;
}

/* ---- The keyboard ---- */

BOOL TRDragMoveKey(NSView *view, id key, NSEvent *event)
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                    | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  BOOL up = c == NSUpArrowFunctionKey, down = c == NSDownArrowFunctionKey;
  BOOL left = c == NSLeftArrowFunctionKey, right = c == NSRightArrowFunctionKey;
  if (gDragging || m != NSEventModifierFlagOption || !(up || down || left || right)) return NO;
  if ([view isKindOfClass: [TRTableView class]])
    {
      TRDragUse *u = TRUse(view);
      if (u == nil || u->reorder == NULL || key == nil || left || right) return NO;
      TRDragPlace *p = [(TRTableView *)view tr_dragStepForKey: key by: up ? -1 : 1];
      if (p == nil) return YES;
      TRDragSession *s = [TRDragSession new];
      s->reorder = u;
      s->rowKey = key;
      s->window = [view window];
      s->source = view;
      s->flags = [event modifierFlags];
      [s moveTo: p];
      return YES;
    }
  if (!TRDragReorders(view)) return NO;
  TRDragSession *s = [TRDragSession sessionFor: view at: [event locationInWindow]];
  if (s == nil || s->reorder == nil) return NO;
  NSArray<TRDragRow *> *rows = TRRowsOf(view, s->list);
  NSUInteger i = 0;
  while (i < [rows count] && ![rows[i]->key isEqual: s->rowKey]) i++;
  if (i == [rows count]) return NO;
  if (left || right)
    {
      /* Only for rows beside one another, and in a grid that runs across. */
      if (!s->list.scrollsHorizontally && !TRSideways(rows[i], i + 1 < [rows count] ? rows[i + 1] : nil) && !(i > 0 && TRSideways(rows[i - 1], rows[i]))) return NO;
      NSView *lv = [s listView];
      BOOL rtl = [lv isKindOfClass: [TRBoxView class]] && [(TRBoxView *)lv tr_isRightToLeft];
      up = left != rtl;
    }
  s->flags = [event modifierFlags];
  s->start = s->point = NSMakePoint(NSMidX(rows[i]->rect), NSMidY(rows[i]->rect));
  TRDragPlace *p = [TRDragPlace new];
  if (up)
    {
      id prev = s->list ? TRKeyAt(s->list, [s->list indexOfItemWithKey: s->rowKey] - 1) : (i > 0 ? rows[i - 1]->key : nil);
      if (prev == nil) return YES;
      p->before = prev;
    }
  else
    {
      if (rows[i]->next == nil) return YES;   /* the last */
      if (s->list) p->before = TRKeyAt(s->list, [s->list indexOfItemWithKey: s->rowKey] + 2);
      else p->before = rows[i + 1]->next;
    }
  [s moveTo: p];
  return YES;
}
