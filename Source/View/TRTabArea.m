/* TRTabArea.m - tab groups side by side, nested (local prototype on 0.13.7).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTabArea.h"
#import "TRBoxView.h"

/* Private TRTabView hooks (TRTabView.m). */
@interface TRTabView (TRTabAreaPrivate)
- (void)tr_setDropTarget:(id)target;
- (NSResponder *)tr_lastResponderForTab:(NSString *)identifier;
@end

/* ---- The tree: a group, or a split of two or more nodes ---------------- */

@interface TRTabAreaNode : NSObject
@property (nonatomic, strong) TRTabView *group;               /* a leaf */
@property (nonatomic) BOOL column;                            /* a split: children top to bottom */
@property (nonatomic, strong) NSMutableArray<TRTabAreaNode *> *children;
@property (nonatomic, strong) NSMutableArray<NSNumber *> *fractions;
@property (nonatomic, weak) TRTabAreaNode *parent;
@property (nonatomic) NSRect frame;                           /* in the area */
@end

@implementation TRTabAreaNode
- (BOOL)isLeaf { return _group != nil; }
@end

static const CGFloat kTRDivider = 1;      /* drawn */
static const CGFloat kTRGrip = 6;         /* the divider's grab area */
static const CGFloat kTRMinPane = 80;

#ifdef GNUSTEP
#define TR_AREA_DRAG_EVENTS (NSLeftMouseDraggedMask | NSLeftMouseUpMask)
#else
#define TR_AREA_DRAG_EVENTS (NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)
#endif

@interface TRTabArea () <TRTabViewDelegate>
@end

@implementation TRTabArea
{
  TRTabAreaNode *_root;
  __weak TRTabView *_focused;
  NSRect _hint;                           /* where a dragged tab would land, area coordinates */
  NSMutableDictionary<NSString *, NSNumber *> *_closable;   /* what each tab was added with */
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) == nil) return nil;
  _root = [self tr_newLeaf];
  [self tr_layout];
  return self;
}

- (BOOL)isFlipped { return YES; }

- (TRTabAreaNode *)tr_newLeaf
{
  TRTabAreaNode *n = [TRTabAreaNode new];
  TRTabView *g = [[TRTabView alloc] initWithFrame: NSZeroRect];
  g.delegate = self;
  g.showsAddButton = YES;
  [g tr_setDropTarget: self];
  n.group = g;
  [self addSubview: g];
  return n;
}

/* ---- Walking the tree ---- */

- (void)tr_leaves:(TRTabAreaNode *)n into:(NSMutableArray<TRTabAreaNode *> *)out
{
  if ([n isLeaf]) { [out addObject: n]; return; }
  for (TRTabAreaNode *c in n.children) [self tr_leaves: c into: out];
}

- (NSArray<TRTabAreaNode *> *)tr_leaves
{
  NSMutableArray *out = [NSMutableArray array];
  [self tr_leaves: _root into: out];
  return out;
}

- (TRTabAreaNode *)tr_leafForGroup:(TRTabView *)g
{
  for (TRTabAreaNode *n in [self tr_leaves]) if (n.group == g) return n;
  return nil;
}

- (NSArray<TRTabView *> *)groups { return [[self tr_leaves] valueForKey: @"group"]; }

- (NSArray<NSString *> *)tabIdentifiers
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRTabView *g in [self groups]) [out addObjectsFromArray: [g tabIdentifiers]];
  return out;
}

- (TRTabView *)groupForTabWithIdentifier:(NSString *)identifier
{
  if (identifier == nil) return nil;
  for (TRTabView *g in [self groups]) if ([[g tabIdentifiers] containsObject: identifier]) return g;
  return nil;
}

- (TRTabView *)focusedGroup
{
  NSArray *gs = [self groups];
  if (_focused && [gs indexOfObjectIdenticalTo: _focused] != NSNotFound) return _focused;
  return [gs firstObject];
}

/* The group holding the keyboard now, if any. */
- (TRTabView *)tr_groupWithKeyboard
{
  id fr = [[self window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor] && [[(NSText *)fr delegate] isKindOfClass: [NSView class]])
    fr = [(NSText *)fr delegate];
  if (![fr isKindOfClass: [NSView class]]) return nil;
  for (TRTabView *g in [self groups]) if ([(NSView *)fr isDescendantOf: g]) return g;
  return nil;
}

- (void)tr_noteChange
{
  if ([_delegate respondsToSelector: @selector(tabAreaLayoutDidChange:)]) [_delegate tabAreaLayoutDidChange: self];
}

/* ---- Tabs ---- */

- (void)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view closable:(BOOL)closable
{
  if (identifier == nil || view == nil || [self groupForTabWithIdentifier: identifier]) return;
  [self tr_closableRecord][identifier] = @(closable);
  [[self focusedGroup] addTabWithIdentifier: identifier title: title view: view closable: closable];
}

- (BOOL)closeTabWithIdentifier:(NSString *)identifier
{
  TRTabView *g = [self groupForTabWithIdentifier: identifier];
  return g ? [g closeTabWithIdentifier: identifier] : NO;
}

- (void)removeTabWithIdentifier:(NSString *)identifier
{
  TRTabView *g = [self groupForTabWithIdentifier: identifier];
  if (g == nil) return;
  [g removeTabWithIdentifier: identifier];
  [_closable removeObjectForKey: identifier];
  [self tr_collapseIfEmpty: g];
}

/* A group left without tabs goes, unless it's the only one; its space
   goes to its neighbours; a split left with one child is replaced by it. */
- (void)tr_collapseIfEmpty:(TRTabView *)g
{
  if ([[g tabIdentifiers] count] > 0) return;
  TRTabAreaNode *leaf = [self tr_leafForGroup: g];
  TRTabAreaNode *parent = leaf.parent;
  if (leaf == nil || parent == nil) return;   /* the only group stays */
  NSUInteger i = [parent.children indexOfObjectIdenticalTo: leaf];
  CGFloat gone = [parent.fractions[i] doubleValue];
  [parent.children removeObjectAtIndex: i];
  [parent.fractions removeObjectAtIndex: i];
  CGFloat rest = 1 - gone;
  for (NSUInteger k = 0; k < [parent.fractions count]; k++)
    parent.fractions[k] = @(rest > 0 ? [parent.fractions[k] doubleValue] / rest : 1.0 / [parent.fractions count]);
  [g removeFromSuperview];
  if ([parent.children count] == 1)
    {
      TRTabAreaNode *only = parent.children[0];
      TRTabAreaNode *gp = parent.parent;
      only.parent = gp;
      if (gp == nil) _root = only;
      else gp.children[[gp.children indexOfObjectIdenticalTo: parent]] = only;
    }
  if (_focused == g) _focused = nil;
  [self tr_layout];
}

/* Out of one group into another, at an index; the view, its draft,
   selection and scroll go with it, and the keyboard if it was in it. */
- (BOOL)tr_moveTab:(NSString *)identifier from:(TRTabView *)src to:(TRTabView *)dst atIndex:(NSUInteger)index
{
  if (src == nil || dst == nil || identifier == nil) return NO;
  if (src == dst)
    {
      [src moveTabWithIdentifier: identifier toIndex: index];
      return YES;
    }
  NSWindow *w = [self window];
  NSView *view = [src viewForTabWithIdentifier: identifier];
  NSString *title = [src titleForTabWithIdentifier: identifier];
  BOOL closable = YES;
  NSResponder *had = [src tr_lastResponderForTab: identifier];
  TRTabView *kb = [self tr_groupWithKeyboard];
  BOOL keyboardWithIt = kb == src && [src.selectedIdentifier isEqual: identifier] && had != nil;
  /* TRTabView doesn't say whether a tab is closable: the area's record. */
  NSNumber *c = [self tr_closableRecord][identifier];
  if (c) closable = [c boolValue];
  [src removeTabWithIdentifier: identifier];
  [dst insertTabWithIdentifier: identifier title: title view: view closable: closable
                       atIndex: MIN(index, [[dst tabIdentifiers] count])];
  [dst selectTabWithIdentifier: identifier];
  if (keyboardWithIt && [had isKindOfClass: [NSView class]] && [(NSView *)had isDescendantOf: view])
    [w makeFirstResponder: had];
  _focused = dst;
  [self tr_collapseIfEmpty: src];
  [self tr_layout];
  return YES;
}

/* TRTabView doesn't say whether a tab is closable; the area remembers
   what it was told. */
- (NSMutableDictionary<NSString *, NSNumber *> *)tr_closableRecord
{
  if (_closable == nil) _closable = [NSMutableDictionary dictionary];
  return _closable;
}

- (BOOL)moveTabWithIdentifier:(NSString *)identifier toGroupOfTab:(NSString *)other atIndex:(NSUInteger)index
{
  TRTabView *src = [self groupForTabWithIdentifier: identifier], *dst = [self groupForTabWithIdentifier: other];
  if (src == nil || dst == nil) return NO;
  BOOL ok = [self tr_moveTab: identifier from: src to: dst atIndex: index];
  if (ok) [self tr_noteChange];
  return ok;
}

/* Splits leaf at edge with a new group; returns the new group. */
- (TRTabView *)tr_splitLeaf:(TRTabAreaNode *)leaf edge:(NSRectEdge)edge
{
  BOOL column = edge == NSMinYEdge || edge == NSMaxYEdge;
  BOOL before = edge == NSMinXEdge || edge == NSMinYEdge;
  if ([self tr_isRightToLeft] && !column) before = !before;   /* leading and trailing follow the layout direction */
  TRTabAreaNode *fresh = [self tr_newLeaf];
  TRTabAreaNode *parent = leaf.parent;
  if (parent != nil && parent.column == column)
    {
      NSUInteger i = [parent.children indexOfObjectIdenticalTo: leaf];
      CGFloat half = [parent.fractions[i] doubleValue] / 2;
      parent.fractions[i] = @(half);
      NSUInteger at = before ? i : i + 1;
      [parent.children insertObject: fresh atIndex: at];
      [parent.fractions insertObject: @(half) atIndex: at];
      fresh.parent = parent;
    }
  else
    {
      TRTabAreaNode *split = [TRTabAreaNode new];
      split.column = column;
      split.children = [NSMutableArray arrayWithObjects: before ? fresh : leaf, before ? leaf : fresh, nil];
      split.fractions = [NSMutableArray arrayWithObjects: @0.5, @0.5, nil];
      split.parent = parent;
      if (parent == nil) _root = split;
      else parent.children[[parent.children indexOfObjectIdenticalTo: leaf]] = split;
      leaf.parent = split;
      fresh.parent = split;
    }
  return fresh.group;
}

- (BOOL)moveTabWithIdentifier:(NSString *)identifier toNewGroupBeside:(NSString *)other edge:(NSRectEdge)edge
{
  TRTabView *src = [self groupForTabWithIdentifier: identifier], *dst = [self groupForTabWithIdentifier: other];
  if (src == nil || dst == nil) return NO;
  if (src == dst && [[src tabIdentifiers] count] < 2) return NO;   /* nothing would be left beside it */
  TRTabView *fresh = [self tr_splitLeaf: [self tr_leafForGroup: dst] edge: edge];
  [self tr_layout];
  [self tr_moveTab: identifier from: src to: fresh atIndex: 0];
  [self tr_noteChange];
  return YES;
}

/* ---- Keys: the shortcut modifier with Option and an arrow ---- */

- (TRTabView *)tr_neighbourOf:(TRTabView *)g toward:(NSRectEdge)edge
{
  NSRect f = [g frame];
  TRTabView *best = nil;
  CGFloat bestOverlap = 0;
  for (TRTabView *o in [self groups])
    {
      if (o == g) continue;
      NSRect r = [o frame];
      BOOL adjacent = NO;
      CGFloat overlap = 0;
      switch (edge)
        {
          case NSMinXEdge: adjacent = NSMaxX(r) <= NSMinX(f) + kTRGrip && NSMaxX(r) >= NSMinX(f) - kTRGrip - kTRDivider;
            overlap = MIN(NSMaxY(r), NSMaxY(f)) - MAX(NSMinY(r), NSMinY(f)); break;
          case NSMaxXEdge: adjacent = NSMinX(r) >= NSMaxX(f) - kTRGrip && NSMinX(r) <= NSMaxX(f) + kTRGrip + kTRDivider;
            overlap = MIN(NSMaxY(r), NSMaxY(f)) - MAX(NSMinY(r), NSMinY(f)); break;
          case NSMinYEdge: adjacent = NSMaxY(r) <= NSMinY(f) + kTRGrip && NSMaxY(r) >= NSMinY(f) - kTRGrip - kTRDivider;
            overlap = MIN(NSMaxX(r), NSMaxX(f)) - MAX(NSMinX(r), NSMinX(f)); break;
          case NSMaxYEdge: adjacent = NSMinY(r) >= NSMaxY(f) - kTRGrip && NSMinY(r) <= NSMaxY(f) + kTRGrip + kTRDivider;
            overlap = MIN(NSMaxX(r), NSMaxX(f)) - MAX(NSMinX(r), NSMinX(f)); break;
        }
      if (adjacent && overlap > bestOverlap) { best = o; bestOverlap = overlap; }
    }
  return best;
}

- (BOOL)performKeyEquivalent:(NSEvent *)e
{
  NSEventModifierFlags m = [e modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagShift
                                                | NSEventModifierFlagOption | NSEventModifierFlagControl);
  NSString *s = [e charactersIgnoringModifiers];
  unichar c = [s length] ? [s characterAtIndex: 0] : 0;
  NSRectEdge edge;
  BOOL rtl = [self tr_isRightToLeft];
  switch (c)
    {
      case NSLeftArrowFunctionKey: edge = rtl ? NSMaxXEdge : NSMinXEdge; break;
      case NSRightArrowFunctionKey: edge = rtl ? NSMinXEdge : NSMaxXEdge; break;
      case NSUpArrowFunctionKey: edge = NSMinYEdge; break;
      case NSDownArrowFunctionKey: edge = NSMaxYEdge; break;
      default: return [super performKeyEquivalent: e];
    }
  NSEventModifierFlags move = NSEventModifierFlagCommand | NSEventModifierFlagOption;
  if (m != move && m != (move | NSEventModifierFlagShift)) return [super performKeyEquivalent: e];
  TRTabView *g = [self tr_groupWithKeyboard];
  NSString *ident = g.selectedIdentifier;
  if (g == nil || ident == nil) return [super performKeyEquivalent: e];
  if (m == move)
    {
      TRTabView *n = [self tr_neighbourOf: g toward: edge];
      if (n) { [self tr_moveTab: ident from: g to: n atIndex: [[n tabIdentifiers] count]]; [self tr_noteChange]; }
      return YES;   /* no neighbour: nothing happens, but the keys are ours */
    }
  [self moveTabWithIdentifier: ident toNewGroupBeside: ident edge: edge];
  return YES;
}

/* ---- Dragging a tab off its strip ---- */

/* Where a drop at p lands: another group's strip (that group, at the end),
   a group's outer quarter (a new group on that side), else nowhere. */
- (BOOL)tr_landingAt:(NSPoint)p forTab:(NSString *)ident group:(TRTabView **)outGroup edge:(NSRectEdge *)outEdge
                rect:(NSRect *)outRect
{
  for (TRTabView *g in [self groups])
    {
      NSRect f = [g frame];
      if (!NSPointInRect(p, f)) continue;
      NSRect strip = NSMakeRect(NSMinX(f), NSMinY(f), NSWidth(f), [g stripHeight]);
      if (NSPointInRect(p, strip))
        {
          if (outGroup) *outGroup = g;
          if (outEdge) *outEdge = (NSRectEdge)-1;
          if (outRect) *outRect = strip;
          return ![[g tabIdentifiers] containsObject: ident];
        }
      NSRect body = NSMakeRect(NSMinX(f), NSMaxY(strip), NSWidth(f), NSHeight(f) - NSHeight(strip));
      CGFloat fx = (p.x - NSMinX(body)) / MAX(1, NSWidth(body)), fy = (p.y - NSMinY(body)) / MAX(1, NSHeight(body));
      NSRectEdge edge;
      CGFloat d[4] = { fx, 1 - fx, fy, 1 - fy };   /* min x, max x, top, bottom */
      int k = 0;
      for (int j = 1; j < 4; j++) if (d[j] < d[k]) k = j;
      if (d[k] > 0.25) return NO;
      edge = k == 0 ? NSMinXEdge : k == 1 ? NSMaxXEdge : k == 2 ? NSMinYEdge : NSMaxYEdge;
      if (g == [self groupForTabWithIdentifier: ident] && [[g tabIdentifiers] count] < 2) return NO;
      NSRect r = body;
      if (k == 0) r.size.width /= 2;
      else if (k == 1) { r.size.width /= 2; r.origin.x += r.size.width; }
      else if (k == 2) r.size.height /= 2;
      else { r.size.height /= 2; r.origin.y += r.size.height; }
      if (outGroup) *outGroup = g;
      if (outEdge) *outEdge = edge;
      if (outRect) *outRect = r;
      return YES;
    }
  return NO;
}

- (void)tr_tabView:(TRTabView *)tabView dragTab:(NSString *)identifier overWindowPoint:(NSPoint)point
{
  (void)tabView;
  NSRect old = _hint;
  _hint = NSZeroRect;
  if (identifier != nil)
    {
      NSRect r;
      if ([self tr_landingAt: [self convertPoint: point fromView: nil] forTab: identifier group: NULL edge: NULL rect: &r])
        _hint = r;
    }
  if (!NSEqualRects(old, _hint)) [self setNeedsDisplay: YES];
}

- (BOOL)tr_tabView:(TRTabView *)tabView dropTab:(NSString *)identifier atWindowPoint:(NSPoint)point
{
  TRTabView *g = nil;
  NSRectEdge edge = 0;
  if (![self tr_landingAt: [self convertPoint: point fromView: nil] forTab: identifier group: &g edge: &edge rect: NULL])
    return NO;
  if ((NSInteger)edge == -1)
    [self tr_moveTab: identifier from: tabView to: g atIndex: [[g tabIdentifiers] count]];
  else
    {
      TRTabView *fresh = [self tr_splitLeaf: [self tr_leafForGroup: g] edge: edge];
      [self tr_layout];
      [self tr_moveTab: identifier from: tabView to: fresh atIndex: 0];
    }
  [self tr_noteChange];
  return YES;
}

/* ---- Group delegate ---- */

- (void)tabView:(TRTabView *)t didSelectTabWithIdentifier:(NSString *)i
{
  (void)i;
  if ([self tr_groupWithKeyboard] == t) _focused = t;
}

- (BOOL)tabView:(TRTabView *)t shouldCloseTabWithIdentifier:(NSString *)i
{
  (void)t;
  if ([_delegate respondsToSelector: @selector(tabArea:shouldCloseTabWithIdentifier:)])
    return [_delegate tabArea: self shouldCloseTabWithIdentifier: i];
  return YES;
}

- (void)tabView:(TRTabView *)t didCloseTabWithIdentifier:(NSString *)i view:(NSView *)v
{
  [_closable removeObjectForKey: i];
  if ([_delegate respondsToSelector: @selector(tabArea:didCloseTabWithIdentifier:view:)])
    [_delegate tabArea: self didCloseTabWithIdentifier: i view: v];
  [self tr_collapseIfEmpty: t];
  [self tr_noteChange];
}

- (void)tabViewAddTab:(TRTabView *)t
{
  _focused = t;
  if ([_delegate respondsToSelector: @selector(tabArea:addTabInGroup:)]) [_delegate tabArea: self addTabInGroup: t];
}

- (void)tabView:(TRTabView *)t didMoveTabWithIdentifier:(NSString *)i toIndex:(NSUInteger)n
{
  (void)t; (void)i; (void)n;
  [self tr_noteChange];
}

/* ---- Layout and dividers ---- */

- (void)setFrameSize:(NSSize)size { [super setFrameSize: size]; [self tr_layout]; }

- (void)tr_layoutNode:(TRTabAreaNode *)n inRect:(NSRect)r
{
  n.frame = r;
  if ([n isLeaf]) { [n.group setFrame: r]; return; }
  NSUInteger k = [n.children count];
  CGFloat total = (n.column ? NSHeight(r) : NSWidth(r)) - kTRDivider * (k - 1);
  CGFloat at = n.column ? NSMinY(r) : NSMinX(r);
  BOOL rtl = !n.column && [self tr_isRightToLeft];
  for (NSUInteger i = 0; i < k; i++)
    {
      CGFloat len = i + 1 == k ? (n.column ? NSMaxY(r) : NSMaxX(r)) - at : floor(total * [n.fractions[i] doubleValue]);
      NSRect c = n.column ? NSMakeRect(NSMinX(r), at, NSWidth(r), MAX(0, len))
                          : NSMakeRect(at, NSMinY(r), MAX(0, len), NSHeight(r));
      if (rtl) c.origin.x = NSMinX(r) + NSMaxX(r) - NSMaxX(c);
      [self tr_layoutNode: n.children[i] inRect: c];
      at += len + kTRDivider;
    }
}

- (void)tr_layout
{
  [self tr_layoutNode: _root inRect: [self bounds]];
  [self setNeedsDisplay: YES];
}

- (void)tr_dividers:(TRTabAreaNode *)n into:(NSMutableArray *)out
{
  if ([n isLeaf]) return;
  for (NSUInteger i = 0; i + 1 < [n.children count]; i++)
    {
      NSRect a = n.children[i].frame;
      BOOL rtl = !n.column && [self tr_isRightToLeft];
      NSRect d = n.column ? NSMakeRect(NSMinX(n.frame), NSMaxY(a), NSWidth(n.frame), kTRDivider)
                          : NSMakeRect(rtl ? NSMinX(a) - kTRDivider : NSMaxX(a), NSMinY(n.frame), kTRDivider, NSHeight(n.frame));
      [out addObject: @[ [NSValue valueWithRect: d], n, @(i) ]];
    }
  for (TRTabAreaNode *c in n.children) [self tr_dividers: c into: out];
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSMutableArray *ds = [NSMutableArray array];
  [self tr_dividers: _root into: ds];
  NSColor *line = TRColorFromCSS(@"var(--tr-border)") ?: [NSColor gridColor];
  [line set];
  for (NSArray *d in ds) NSRectFill([d[0] rectValue]);
  if (!NSIsEmptyRect(_hint))
    {
      NSColor *accent = TRColorFromCSS(@"var(--tr-accent)") ?: [NSColor selectedControlColor];
      [[accent colorWithAlphaComponent: 0.18] set];
#ifdef GNUSTEP
      NSRectFillUsingOperation(_hint, NSCompositeSourceOver);
#else
      NSRectFillUsingOperation(_hint, NSCompositingOperationSourceOver);
#endif
      [accent set];
      NSFrameRectWithWidth(NSInsetRect(_hint, 1, 1), 2);
    }
}

- (void)mouseDown:(NSEvent *)e
{
  NSPoint p = [self convertPoint: [e locationInWindow] fromView: nil];
  NSMutableArray *ds = [NSMutableArray array];
  [self tr_dividers: _root into: ds];
  for (NSArray *d in ds)
    {
      NSRect grip = NSInsetRect([d[0] rectValue], -kTRGrip / 2, -kTRGrip / 2);
      if (!NSPointInRect(p, grip)) continue;
      TRTabAreaNode *n = d[1];
      NSUInteger i = [d[2] unsignedIntegerValue];
      BOOL rtl = !n.column && [self tr_isRightToLeft];
      CGFloat total = (n.column ? NSHeight(n.frame) : NSWidth(n.frame)) - kTRDivider * ([n.children count] - 1);
      CGFloat pair = [n.fractions[i] doubleValue] + [n.fractions[i + 1] doubleValue];
      CGFloat startA = [n.fractions[i] doubleValue];
      CGFloat origin = n.column ? p.y : p.x;
      for (;;)
        {
          NSEvent *ev = [NSApp nextEventMatchingMask: TR_AREA_DRAG_EVENTS untilDate: [NSDate distantFuture]
                                              inMode: NSEventTrackingRunLoopMode dequeue: YES];
          if (ev == nil || [ev type] == NSEventTypeLeftMouseUp) break;
          NSPoint q = [self convertPoint: [ev locationInWindow] fromView: nil];
          CGFloat delta = ((n.column ? q.y : q.x) - origin) / MAX(1, total);
          if (rtl) delta = -delta;
          CGFloat minF = kTRMinPane / MAX(1, total);
          CGFloat a = MIN(pair - minF, MAX(minF, startA + delta));
          if (pair < 2 * minF) a = pair / 2;
          n.fractions[i] = @(a);
          n.fractions[i + 1] = @(pair - a);
          [self tr_layout];
        }
      [self tr_noteChange];
      return;
    }
  [super mouseDown: e];
}

/* ---- Saved layout ---- */

- (NSDictionary *)tr_stateOf:(TRTabAreaNode *)n
{
  if ([n isLeaf])
    {
      NSMutableDictionary *d = [@{ @"tabs": [n.group tabIdentifiers] } mutableCopy];
      if (n.group.selectedIdentifier) d[@"selected"] = n.group.selectedIdentifier;
      return d;
    }
  NSMutableArray *kids = [NSMutableArray array];
  for (TRTabAreaNode *c in n.children) [kids addObject: [self tr_stateOf: c]];
  return @{ @"split": n.column ? @"column" : @"row", @"fractions": [n.fractions copy], @"children": kids };
}

- (NSDictionary<NSString *, id> *)layoutState
{
  NSMutableDictionary *d = [@{ @"version": @1, @"root": [self tr_stateOf: _root] } mutableCopy];
  TRTabView *f = [self focusedGroup];
  if (f.selectedIdentifier) d[@"focused"] = f.selectedIdentifier;
  return d;
}

/* Checks a node; collects its identifiers. NO for anything unreadable. */
- (BOOL)tr_checkNode:(id)node seen:(NSMutableSet *)seen depth:(int)depth
{
  if (![node isKindOfClass: [NSDictionary class]] || depth > 16) return NO;
  NSDictionary *d = node;
  if (d[@"tabs"] != nil)
    {
      if (d[@"split"] != nil || ![d[@"tabs"] isKindOfClass: [NSArray class]]) return NO;
      for (id x in d[@"tabs"])
        {
          if (![x isKindOfClass: [NSString class]] || [seen containsObject: x]) return NO;
          [seen addObject: x];
        }
      return d[@"selected"] == nil || [d[@"selected"] isKindOfClass: [NSString class]];
    }
  if (![d[@"split"] isKindOfClass: [NSString class]] || !([d[@"split"] isEqual: @"row"] || [d[@"split"] isEqual: @"column"]))
    return NO;
  NSArray *kids = d[@"children"], *fr = d[@"fractions"];
  if (![kids isKindOfClass: [NSArray class]] || ![fr isKindOfClass: [NSArray class]] || [kids count] < 2 || [fr count] != [kids count])
    return NO;
  double sum = 0;
  for (id f in fr)
    {
      if (![f isKindOfClass: [NSNumber class]] || [f doubleValue] <= 0) return NO;
      sum += [f doubleValue];
    }
  if (fabs(sum - 1) > 0.01) return NO;
  for (id k in kids) if (![self tr_checkNode: k seen: seen depth: depth + 1]) return NO;
  return YES;
}

/* Builds the tree from a checked state; the groups get their tabs later
   (into `fill`, as [leaf, its node]), once the tree is laid out, so no
   view is framed in a group that has no size yet. */
- (TRTabAreaNode *)tr_buildNode:(NSDictionary *)d fill:(NSMutableArray *)fill
{
  if (d[@"tabs"] != nil)
    {
      TRTabAreaNode *leaf = [self tr_newLeaf];
      [fill addObject: @[ leaf, d ]];
      return leaf;
    }
  TRTabAreaNode *split = [TRTabAreaNode new];
  split.column = [d[@"split"] isEqual: @"column"];
  split.children = [NSMutableArray array];
  split.fractions = [NSMutableArray array];
  NSArray *fr = d[@"fractions"];
  NSUInteger i = 0;
  for (NSDictionary *k in d[@"children"])
    {
      TRTabAreaNode *c = [self tr_buildNode: k fill: fill];
      c.parent = split;
      [split.children addObject: c];
      [split.fractions addObject: fr[i++]];
    }
  return split;
}

- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state
{
  if (![state isKindOfClass: [NSDictionary class]] || ![state[@"version"] isEqual: @1]) return NO;
  if (state[@"focused"] != nil && ![state[@"focused"] isKindOfClass: [NSString class]]) return NO;
  if (![self tr_checkNode: state[@"root"] seen: [NSMutableSet set] depth: 0]) return NO;

  /* Every tab, with what it needs to be re-added, and what had the keyboard. */
  NSWindow *w = [self window];
  TRTabView *kbGroup = [self tr_groupWithKeyboard];
  NSString *kbTab = kbGroup.selectedIdentifier;
  NSResponder *kbResponder = kbTab ? [kbGroup tr_lastResponderForTab: kbTab] : nil;
  NSMutableDictionary *tabs = [NSMutableDictionary dictionary];
  NSMutableArray *order = [NSMutableArray array];
  for (TRTabView *g in [self groups])
    for (NSString *ident in [g tabIdentifiers])
      {
        NSNumber *c = _closable[ident];
        tabs[ident] = @{ @"title": [g titleForTabWithIdentifier: ident] ?: @"", @"view": [g viewForTabWithIdentifier: ident],
                         @"closable": c ?: @YES };
        [order addObject: ident];
      }
  if (kbResponder) [w makeFirstResponder: nil];
  NSArray *old = [self groups];
  for (TRTabView *g in old)
    {
      for (NSString *ident in [[g tabIdentifiers] copy]) [g removeTabWithIdentifier: ident];
      [g removeFromSuperview];
    }
  NSMutableArray *fill = [NSMutableArray array];
  _root = [self tr_buildNode: state[@"root"] fill: fill];
  _root.parent = nil;
  [self tr_layout];   /* every new group has its size before it gets a view */
  for (NSArray *f in fill)
    {
      TRTabAreaNode *leaf = f[0];
      NSDictionary *d = f[1];
      for (NSString *ident in d[@"tabs"])
        {
          NSDictionary *t = tabs[ident];
          if (t == nil) continue;
          [leaf.group addTabWithIdentifier: ident title: t[@"title"] view: t[@"view"] closable: [t[@"closable"] boolValue]];
          [tabs removeObjectForKey: ident];
        }
      if (d[@"selected"] && [[leaf.group tabIdentifiers] containsObject: d[@"selected"]])
        [leaf.group selectTabWithIdentifier: d[@"selected"]];
    }
  /* Tabs the state didn't list: the first group, in their order. */
  TRTabView *first = [[self groups] firstObject];
  for (NSString *ident in order)
    {
      NSDictionary *t = tabs[ident];
      if (t) [first addTabWithIdentifier: ident title: t[@"title"] view: t[@"view"] closable: [t[@"closable"] boolValue]];
    }
  /* Groups left empty go (the only one stays). */
  for (TRTabView *g in [[self groups] copy]) [self tr_collapseIfEmpty: g];
  [self tr_layout];
  _focused = [self groupForTabWithIdentifier: state[@"focused"]];
  if (kbResponder && [kbResponder isKindOfClass: [NSView class]])
    {
      TRTabView *g = [self groupForTabWithIdentifier: kbTab];
      if (g) { [g selectTabWithIdentifier: kbTab]; [w makeFirstResponder: kbResponder]; _focused = g; }
    }
  [self tr_noteChange];
  return YES;
}

@end
