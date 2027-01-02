/* TRTabArea.m - tab groups side by side, nested (local prototype on 0.13.7).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTabArea.h"
#import "TRBoxView.h"
#import "TRMarkup.h"
#import "TRRoles.h"
#import "TRWindowUnits.h"

/* Private TRTabView hooks (TRTabView.m). */
@interface TRTabView (TRTabAreaPrivate)
- (void)tr_setDropTarget:(id)target;
- (void)tr_setCornerRadius:(CGFloat)radius;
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
/* A copy's leaf, for a drop that's only tried: what its group would hold. */
@property (nonatomic, copy) NSArray<NSString *> *tabs;
@property (nonatomic, copy) NSString *selected;
@end

@implementation TRTabAreaNode
- (BOOL)isLeaf { return _group != nil; }
@end

static const CGFloat kTRGrip = 6;         /* a divider's grab area, at least */

/* A length token: the active pack's, else the fallback. */
static CGFloat TRAreaLength(NSString *name, CGFloat fallback, CGFloat most)
{
  NSString *v = [[TRRolePack themeTokensForActiveTheme][name] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  unichar c = [v length] ? [v characterAtIndex: 0] : 0;
  return (c >= '0' && c <= '9') || c == '.' ? MIN(most, [v doubleValue]) : fallback;
}

/* The space between two groups: --tr-tab-group-gap, 1 (a drawn line). */
static CGFloat TRAreaGap(void) { return MAX(1, floor(TRAreaLength(@"--tr-tab-group-gap", 1, 24))); }
/* A group's corners, beside others: --tr-tab-group-radius, 0. */
static CGFloat TRAreaRadius(void) { return TRAreaLength(@"--tr-tab-group-radius", 0, 24); }

/* The tree's own steps, with no view touched, so a drag can try them on a
   copy (tr_landingAt:): each returns the root. */

/* fresh gets half of leaf's part, on one side of it. */
static TRTabAreaNode *TRNodeSplit(TRTabAreaNode *root, TRTabAreaNode *leaf, TRTabAreaNode *fresh, BOOL column, BOOL before)
{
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
      return root;
    }
  TRTabAreaNode *split = [TRTabAreaNode new];
  split.column = column;
  split.children = [NSMutableArray arrayWithObjects: before ? fresh : leaf, before ? leaf : fresh, nil];
  split.fractions = [NSMutableArray arrayWithObjects: @0.5, @0.5, nil];
  split.parent = parent;
  if (parent == nil) root = split;
  else parent.children[[parent.children indexOfObjectIdenticalTo: leaf]] = split;
  leaf.parent = split;
  fresh.parent = split;
  return root;
}

/* leaf goes, and the others share its part. The only one stays. */
static TRTabAreaNode *TRNodeRemove(TRTabAreaNode *root, TRTabAreaNode *leaf)
{
  TRTabAreaNode *parent = leaf.parent;
  if (parent == nil) return root;
  NSUInteger i = [parent.children indexOfObjectIdenticalTo: leaf];
  CGFloat gone = [parent.fractions[i] doubleValue];
  [parent.children removeObjectAtIndex: i];
  [parent.fractions removeObjectAtIndex: i];
  CGFloat rest = 1 - gone;
  for (NSUInteger k = 0; k < [parent.fractions count]; k++)
    parent.fractions[k] = @(rest > 0 ? [parent.fractions[k] doubleValue] / rest : 1.0 / [parent.fractions count]);
  if ([parent.children count] == 1)
    {
      TRTabAreaNode *only = parent.children[0];
      TRTabAreaNode *gp = parent.parent;
      only.parent = gp;
      if (gp == nil) root = only;
      else gp.children[[gp.children indexOfObjectIdenticalTo: parent]] = only;
    }
  return root;
}

/* Where a tab area's edges may fall: on device pixels. At a fractional
   scale (GNUstep, -GSScaleFactor 1.5) a whole point can lie between two
   pixels; a group there has its scroll views' clip origins re-rounded at
   every layout, a third of a point further each time (0.14.11). scale 1 is
   whole points, as before. ox and oy make the area's coordinates the
   window's, so that "on a pixel" is the window's pixel. */
typedef struct { CGFloat scale, ox, oy; } TRAreaGrid;

static CGFloat TRGridSnap(CGFloat v, CGFloat o, CGFloat k)
{
  return k > 1 ? round((v + o) * k) / k - o : v;
}
/* The first pixel edge at or after v, so a gap never shrinks. */
static CGFloat TRGridCeil(CGFloat v, CGFloat o, CGFloat k)
{
  return k > 1 ? ceil((v + o) * k - 1e-6) / k - o : v;
}
static NSRect TRGridRect(NSRect r, TRAreaGrid g)
{
  if (g.scale <= 1) return r;
  CGFloat x0 = TRGridSnap(NSMinX(r), g.ox, g.scale), x1 = TRGridSnap(NSMaxX(r), g.ox, g.scale);
  CGFloat y0 = TRGridSnap(NSMinY(r), g.oy, g.scale), y1 = TRGridSnap(NSMaxY(r), g.oy, g.scale);
  return NSMakeRect(x0, y0, MAX(0, x1 - x0), MAX(0, y1 - y0));
}

static void TRNodeLayOut(TRTabAreaNode *n, NSRect r, BOOL isRightToLeft, CGFloat gap, TRAreaGrid g)
{
  n.frame = r;
  NSUInteger k = [n.children count];
  if (k == 0) return;
  CGFloat total = (n.column ? NSHeight(r) : NSWidth(r)) - gap * (k - 1);
  CGFloat at = n.column ? NSMinY(r) : NSMinX(r);
  CGFloat o = n.column ? g.oy : g.ox;
  BOOL rtl = !n.column && isRightToLeft;
  for (NSUInteger i = 0; i < k; i++)
    {
      CGFloat end = i + 1 == k ? (n.column ? NSMaxY(r) : NSMaxX(r))
                               : TRGridSnap(at + floor(total * [n.fractions[i] doubleValue]), o, g.scale);
      CGFloat len = end - at;
      NSRect c = n.column ? NSMakeRect(NSMinX(r), at, NSWidth(r), MAX(0, len))
                          : NSMakeRect(at, NSMinY(r), MAX(0, len), NSHeight(r));
      /* Mirrored, the edges stay on pixels only if the area's own do;
         snapped again so they do in any case. */
      if (rtl) { c.origin.x = NSMinX(r) + NSMaxX(r) - NSMaxX(c); c = TRGridRect(c, g); }
      TRNodeLayOut(n.children[i], c, isRightToLeft, gap, g);
      at = TRGridCeil(end + gap, o, g.scale);
    }
}

/* A copy of the tree; leaves keep their group, to be found by. */
static TRTabAreaNode *TRNodeCopy(TRTabAreaNode *n)
{
  TRTabAreaNode *c = [TRTabAreaNode new];
  c.group = n.group;
  if (n.group) { c.tabs = [n.group tabIdentifiers]; c.selected = n.group.selectedIdentifier; }
  c.column = n.column;
  c.fractions = [n.fractions mutableCopy];
  if (n.children) c.children = [NSMutableArray array];
  for (TRTabAreaNode *k in n.children)
    {
      TRTabAreaNode *kc = TRNodeCopy(k);
      kc.parent = c;
      [c.children addObject: kc];
    }
  return c;
}

static TRTabAreaNode *TRNodeOfGroup(TRTabAreaNode *n, TRTabView *g)
{
  if (n.group == g) return n;
  for (TRTabAreaNode *k in n.children)
    {
      TRTabAreaNode *f = TRNodeOfGroup(k, g);
      if (f) return f;
    }
  return nil;
}

/* A copy as layoutState has it, and back (checked before). */
static NSDictionary *TRNodeState(TRTabAreaNode *n)
{
  if ([n.children count] == 0)
    {
      NSMutableDictionary *d = [@{ @"tabs": n.tabs ?: @[] } mutableCopy];
      if (n.selected) d[@"selected"] = n.selected;
      return d;
    }
  NSMutableArray *kids = [NSMutableArray array];
  for (TRTabAreaNode *c in n.children) [kids addObject: TRNodeState(c)];
  return @{ @"split": n.column ? @"column" : @"row", @"fractions": [n.fractions copy], @"children": kids };
}

static TRTabAreaNode *TRNodeFromState(NSDictionary *d)
{
  TRTabAreaNode *n = [TRTabAreaNode new];
  if (d[@"tabs"]) { n.tabs = d[@"tabs"]; return n; }
  n.column = [d[@"split"] isEqual: @"column"];
  n.fractions = [d[@"fractions"] mutableCopy];
  n.children = [NSMutableArray array];
  for (NSDictionary *k in d[@"children"])
    {
      TRTabAreaNode *c = TRNodeFromState(k);
      c.parent = n;
      [n.children addObject: c];
    }
  return n;
}

static TRTabAreaNode *TRNodeOfTab(TRTabAreaNode *n, NSString *ident)
{
  if ([n.tabs containsObject: ident]) return n;
  for (TRTabAreaNode *k in n.children)
    {
      TRTabAreaNode *f = TRNodeOfTab(k, ident);
      if (f) return f;
    }
  return nil;
}

#ifdef GNUSTEP
#define TR_AREA_DRAG_EVENTS (NSLeftMouseDraggedMask | NSLeftMouseUpMask)
#else
#define TR_AREA_DRAG_EVENTS (NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)
#endif

@interface TRTabArea () <TRTabViewDelegate>
@end

/* Where a dragged tab would land, over the groups (a view of the area's,
   above them; it takes no clicks). */
@interface TRTabAreaMark : NSView
@property (nonatomic) BOOL bar;   /* an insertion bar, not a frame */
@end
@implementation TRTabAreaMark
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSColor *accent = TRColorFromCSS(@"var(--tr-accent)") ?: [NSColor selectedControlColor];
  NSRect b = [self bounds];
  if (_bar) { [accent set]; NSRectFill(b); return; }
  [[accent colorWithAlphaComponent: 0.18] set];
#ifdef GNUSTEP
  NSRectFillUsingOperation(b, NSCompositeSourceOver);
#else
  NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
#endif
  [accent set];
  NSFrameRectWithWidth(NSInsetRect(b, 1, 1), 2);
}
@end

@implementation TRTabArea
{
  TRTabAreaNode *_root;
  __weak TRTabView *_focused;
  NSRect _hint;                           /* where a dragged tab would land, area coordinates */
  TRTabAreaMark *_mark;                   /* draws _hint over the groups */
  NSMutableDictionary<NSString *, NSNumber *> *_closable;   /* what each tab was added with */
  __weak TRTabView *_zoomed;              /* the enlarged group, or nil */
  BOOL _asking, _saidBusy, _saidRefused;  /* in -tabArea:layoutForDrop:; what was logged */
  NSArray *_askedFor;                     /* the place the app was last asked about in this drag, */
  __weak TRTabView *_told;                /* the focused group the app and the line know of */
  BOOL _away;                             /* the keyboard was outside the area */
  __weak NSWindow *_watched;              /* whose updates and key state are observed */
  NSValue *_askedMark;                    /* and the mark that gave, or nil: the area's own */
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) == nil) return nil;
  _root = [self tr_newLeaf];
  _minimumGroupSize = NSMakeSize(120, 80);
  [self tr_layout];
  return self;
}

- (BOOL)isFlipped { return YES; }

- (void)tr_askAccessory:(TRTabView *)g
{
  if ([_delegate respondsToSelector: @selector(tabArea:accessoryViewForGroup:)])
    g.accessoryView = [_delegate tabArea: self accessoryViewForGroup: g];
}

- (void)setDelegate:(id<TRTabAreaDelegate>)d
{
  _delegate = d;
  for (TRTabView *g in [self groups]) [self tr_askAccessory: g];
}

- (TRTabAreaNode *)tr_newLeaf
{
  TRTabAreaNode *n = [TRTabAreaNode new];
  TRTabView *g = [[TRTabView alloc] initWithFrame: NSZeroRect];
  g.delegate = self;
  g.showsAddButton = YES;
  g.loneTabFillsStrip = _loneTabFillsStrip;
  g.showsOverflowCount = _showsOverflowCount;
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

- (TRTabAreaNode *)tr_newLeafAsking
{
  TRTabAreaNode *n = [self tr_newLeaf];
  [self tr_askAccessory: n.group];
  return n;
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

/* ---- The focused group's line ---- */

static const CGFloat kTROutline = 2;

/* A place's group lies inside the line's room, whether it's drawn or not:
   nothing moves when the focus does. A view above the groups wouldn't do:
   on GNUstep what's under it draws over it whenever it draws alone. */
/* The device-pixel grid for this area's layout (TRAreaGrid). */
- (TRAreaGrid)tr_grid
{
  TRAreaGrid g = { TRWindowFrameScale([self window]), 0, 0 };
  if (g.scale <= 1 || [self window] == nil) return (TRAreaGrid){ 1, 0, 0 };
  /* On GNUstep a point in the window's coordinates is in device pixels
     (TRWindowUnits.h); TRGridSnap wants the offset in the area's points. */
  NSPoint o = [self convertPoint: NSZeroPoint toView: nil];
  g.ox = o.x / g.scale;
  g.oy = ([self isFlipped] ? -o.y : o.y) / g.scale;
  return g;
}

- (NSRect)tr_insideOf:(NSRect)place alone:(BOOL)alone
{
  if (!_outlinesFocusedGroup || alone || NSWidth(place) < 4 * kTROutline || NSHeight(place) < 4 * kTROutline) return place;
  return TRGridRect(NSInsetRect(place, kTROutline, kTROutline), [self tr_grid]);
}

- (void)setOutlinesFocusedGroup:(BOOL)flag
{
  if (_outlinesFocusedGroup == flag) return;
  _outlinesFocusedGroup = flag;
  [self tr_layout];
}

- (void)setLoneTabFillsStrip:(BOOL)flag
{
  _loneTabFillsStrip = flag;
  for (TRTabView *g in [self groups]) g.loneTabFillsStrip = flag;
}

- (void)setShowsOverflowCount:(BOOL)flag
{
  _showsOverflowCount = flag;
  for (TRTabView *g in [self groups]) g.showsOverflowCount = flag;
}

static NSColor *TRAreaRingColour(void)
{
  return TRColorFromCSS(@"var(--tr-tab-group-focus)") ?: TRColorFromCSS(@"var(--tr-accent)") ?: [NSColor selectedControlColor];
}

/* For a rounded group's own frame (TRTabView.m): the line's bends lie in
   its square. */
- (NSColor *)tr_ringColourForGroup:(TRTabView *)g width:(CGFloat *)width
{
  if (NSIsEmptyRect([self tr_outlineFrame]) || g != [self focusedGroup]) return nil;
  if (width) *width = kTROutline;
  return TRAreaRingColour();
}

/* The keyboard is in a view beside this area: another area, a list. */
- (BOOL)tr_keyboardElsewhere
{
  NSView *v = [self tr_keyboardView];
  return v != nil && ![v isDescendantOf: self] && ![self isDescendantOf: v];
}

/* Where the line is drawn, or an empty rect. */
- (NSRect)tr_outlineFrame
{
  if (!_outlinesFocusedGroup || _zoomed || [_root isLeaf] || !NSIsEmptyRect(_hint) || ![[self window] isKeyWindow]
      || [self tr_keyboardElsewhere]) return NSZeroRect;
  /* Round the group as it is: its frame is inset from its place and then
     put on device pixels, so at 1.25x or 1.75x the place itself is no
     longer exactly kTROutline outside it (0.14.12). */
  TRTabView *g = [self focusedGroup];
  return g ? NSInsetRect([g frame], -kTROutline, -kTROutline) : NSZeroRect;
}

- (void)viewWillMoveToWindow:(NSWindow *)w
{
  [super viewWillMoveToWindow: w];
  NSNotificationCenter *c = [NSNotificationCenter defaultCenter];
  NSArray *names = @[ NSWindowDidUpdateNotification, NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification ];
  if (_watched) for (NSString *n in names) [c removeObserver: self name: n object: _watched];
  _watched = w;
  if (w == nil) return;
  [c addObserver: self selector: @selector(tr_focusMayHaveMoved:) name: names[0] object: w];
  [c addObserver: self selector: @selector(tr_keyChanged:) name: names[1] object: w];
  [c addObserver: self selector: @selector(tr_keyChanged:) name: names[2] object: w];
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver: self]; }

- (void)tr_keyChanged:(NSNotification *)n { (void)n; if (_outlinesFocusedGroup) [self setNeedsDisplay: YES]; }

/* After each event the window updates: the keyboard may be elsewhere (a
   click in a field, Tab), and nothing else says so. */
- (void)tr_focusMayHaveMoved:(NSNotification *)n
{
  (void)n;
  TRTabView *k = [self tr_groupWithKeyboard];
  if (k) _focused = k;
  TRTabView *g = [self focusedGroup];
  BOOL away = [self tr_keyboardElsewhere];
  if (away != _away && _outlinesFocusedGroup) [self setNeedsDisplay: YES];
  _away = away;
  if (g == _told) return;
  _told = g;
  if (_outlinesFocusedGroup) [self setNeedsDisplay: YES];
  if ([_delegate respondsToSelector: @selector(tabArea:didFocusGroup:)]) [_delegate tabArea: self didFocusGroup: g];
}

/* The view with the keyboard (the field, not its editor), or nil. */
- (NSView *)tr_keyboardView
{
  id fr = [[self window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor] && [[(NSText *)fr delegate] isKindOfClass: [NSView class]])
    fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

/* The group holding the keyboard now, if any. */
- (TRTabView *)tr_groupWithKeyboard
{
  NSView *fr = [self tr_keyboardView];
  if (fr == nil) return nil;
  for (TRTabView *g in [self groups]) if ([(NSView *)fr isDescendantOf: g]) return g;
  return nil;
}

- (void)tr_noteWillChange
{
  if ([_delegate respondsToSelector: @selector(tabAreaLayoutWillChange:)]) [_delegate tabAreaLayoutWillChange: self];
}

/* other nil: a new group of its own. */
- (BOOL)tr_mayMove:(NSString *)identifier toGroupOfTab:(NSString *)other
{
  if (![_delegate respondsToSelector: @selector(tabArea:shouldMoveTabWithIdentifier:toGroupOfTab:)]) return YES;
  return [_delegate tabArea: self shouldMoveTabWithIdentifier: identifier toGroupOfTab: other];
}

- (void)tr_noteChange
{
  if ([_delegate respondsToSelector: @selector(tabAreaLayoutDidChange:)]) [_delegate tabAreaLayoutDidChange: self];
  [self tr_focusMayHaveMoved: nil];
}

/* ---- Tabs ---- */

- (void)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view closable:(BOOL)closable
{
  if (![self tr_free]) return;
  if (identifier == nil || view == nil || [self groupForTabWithIdentifier: identifier]) return;
  [self tr_closableRecord][identifier] = @(closable);
  [[self focusedGroup] addTabWithIdentifier: identifier title: title view: view closable: closable];
}

- (BOOL)closeTabWithIdentifier:(NSString *)identifier
{
  if (![self tr_free]) return NO;
  TRTabView *g = [self groupForTabWithIdentifier: identifier];
  if (g == nil) return NO;
  return [g closeTabWithIdentifier: identifier];   /* will-change comes from the close question */
}

- (void)removeTabWithIdentifier:(NSString *)identifier
{
  if (![self tr_free]) return;
  TRTabView *g = [self groupForTabWithIdentifier: identifier];
  if (g == nil) return;
  [self tr_noteWillChange];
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
  if (leaf == nil || leaf.parent == nil) return;   /* the only group stays */
  _root = TRNodeRemove(_root, leaf);
  [g removeFromSuperview];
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
  TRTabAppearance *ap = [src appearanceForTabWithIdentifier: identifier];
  BOOL attn = [src needsAttentionForTabWithIdentifier: identifier];
  BOOL hid = [src stripHiddenForTabWithIdentifier: identifier];
  NSString *tip = [src toolTipForTabWithIdentifier: identifier];
  [src removeTabWithIdentifier: identifier];
  [dst insertTabWithIdentifier: identifier title: title view: view closable: closable
                       atIndex: MIN(index, [[dst tabIdentifiers] count])];
  if (ap) [dst setAppearance: ap forTabWithIdentifier: identifier];
  if (hid) [dst setStripHidden: YES forTabWithIdentifier: identifier];
  if (attn) [dst setNeedsAttention: YES forTabWithIdentifier: identifier];
  if (tip) [dst setToolTip: tip forTabWithIdentifier: identifier];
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
  if (![self tr_free]) return NO;
  TRTabView *src = [self groupForTabWithIdentifier: identifier], *dst = [self groupForTabWithIdentifier: other];
  if (src == nil || dst == nil) return NO;
  if (src != dst && ![self tr_mayMove: identifier toGroupOfTab: other]) return NO;
  [self tr_noteWillChange];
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
  TRTabAreaNode *fresh = [self tr_newLeafAsking];
  _root = TRNodeSplit(_root, leaf, fresh, column, before);
  return fresh.group;
}

- (BOOL)moveTabWithIdentifier:(NSString *)identifier toNewGroupBeside:(NSString *)other edge:(NSRectEdge)edge
{
  if (![self tr_free]) return NO;
  TRTabView *src = [self groupForTabWithIdentifier: identifier], *dst = [self groupForTabWithIdentifier: other];
  if (src == nil || dst == nil) return NO;
  if (src == dst && [[src tabIdentifiers] count] < 2) return NO;   /* nothing would be left beside it */
  if (![self tr_mayMove: identifier toGroupOfTab: nil]) return NO;
  [self tr_noteWillChange];
  TRTabView *fresh = [self tr_splitLeaf: [self tr_leafForGroup: dst] edge: edge];
  [self tr_layout];
  [self tr_moveTab: identifier from: src to: fresh atIndex: 0];
  [self tr_noteChange];
  return YES;
}

- (BOOL)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                    closable:(BOOL)closable inGroupOfTab:(NSString *)other
{
  if (![self tr_free]) return NO;
  TRTabView *dst = [self groupForTabWithIdentifier: other];
  if (dst == nil || identifier == nil || [self groupForTabWithIdentifier: identifier] != nil) return NO;
  [self tr_noteWillChange];
  [self tr_closableRecord][identifier] = @(closable);
  [dst addTabWithIdentifier: identifier title: title view: view closable: closable];
  [dst selectTabWithIdentifier: identifier];
  _focused = dst;
  [self tr_layout];
  [self tr_noteChange];
  return YES;
}

- (BOOL)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                    closable:(BOOL)closable besideTab:(NSString *)other edge:(NSRectEdge)edge
{
  if (![self tr_free]) return NO;
  TRTabView *dst = [self groupForTabWithIdentifier: other];
  if (dst == nil || identifier == nil || [self groupForTabWithIdentifier: identifier] != nil) return NO;
  [self tr_noteWillChange];
  TRTabView *fresh = [self tr_splitLeaf: [self tr_leafForGroup: dst] edge: edge];
  [self tr_layout];
  [self tr_closableRecord][identifier] = @(closable);
  [fresh addTabWithIdentifier: identifier title: title view: view closable: closable];
  [fresh selectTabWithIdentifier: identifier];
  _focused = fresh;
  [self tr_layout];
  [self tr_noteChange];
  return YES;
}

- (void)setAppearance:(TRTabAppearance *)appearance forTabWithIdentifier:(NSString *)identifier
{
  [[self groupForTabWithIdentifier: identifier] setAppearance: appearance forTabWithIdentifier: identifier];
}

- (void)setNeedsAttention:(BOOL)flag forTabWithIdentifier:(NSString *)identifier
{
  [[self groupForTabWithIdentifier: identifier] setNeedsAttention: flag forTabWithIdentifier: identifier];
}

- (void)setStripHidden:(BOOL)flag forTabWithIdentifier:(NSString *)identifier
{
  [[self groupForTabWithIdentifier: identifier] setStripHidden: flag forTabWithIdentifier: identifier];
}

- (NSString *)zoomedTabIdentifier
{
  if (_zoomed == nil || [self tr_leafForGroup: _zoomed] == nil) return nil;
  return _zoomed.selectedIdentifier ?: [[_zoomed tabIdentifiers] firstObject];
}

- (void)setZoomedTabIdentifier:(NSString *)identifier
{
  if (![self tr_free]) return;
  TRTabView *g = identifier ? [self groupForTabWithIdentifier: identifier] : nil;
  if (identifier != nil && g == nil) return;
  if ([[self groups] count] < 2 && g != nil) g = nil;   /* nothing to hide */
  if (g == _zoomed) return;
  [self tr_noteWillChange];
  _zoomed = g;
  if (g) _focused = g;
  [self tr_layout];
  [self setNeedsDisplay: YES];
  [self tr_noteChange];
}

/* ---- Keys: the shortcut modifier with Option and an arrow ---- */

- (TRTabView *)tr_neighbourOf:(TRTabView *)g toward:(NSRectEdge)edge
{
  NSRect f = [g frame];
  CGFloat gap = TRAreaGap();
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
          case NSMinXEdge: adjacent = NSMaxX(r) <= NSMinX(f) + kTRGrip && NSMaxX(r) >= NSMinX(f) - kTRGrip - gap;
            overlap = MIN(NSMaxY(r), NSMaxY(f)) - MAX(NSMinY(r), NSMinY(f)); break;
          case NSMaxXEdge: adjacent = NSMinX(r) >= NSMaxX(f) - kTRGrip && NSMinX(r) <= NSMaxX(f) + kTRGrip + gap;
            overlap = MIN(NSMaxY(r), NSMaxY(f)) - MAX(NSMinY(r), NSMinY(f)); break;
          case NSMinYEdge: adjacent = NSMaxY(r) <= NSMinY(f) + kTRGrip && NSMaxY(r) >= NSMinY(f) - kTRGrip - gap;
            overlap = MIN(NSMaxX(r), NSMaxX(f)) - MAX(NSMinX(r), NSMinX(f)); break;
          case NSMaxYEdge: adjacent = NSMinY(r) >= NSMaxY(f) - kTRGrip && NSMinY(r) <= NSMaxY(f) + kTRGrip + gap;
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
  if ([g stripHiddenForTabWithIdentifier: ident] || _zoomed != nil) return YES;   /* keys are ours; nothing moves */
  if (m == move)
    {
      TRTabView *n = [self tr_neighbourOf: g toward: edge];
      if (n && [self tr_mayMove: ident toGroupOfTab: [n selectedIdentifier] ?: [[n tabIdentifiers] firstObject]])
        {
          [self tr_noteWillChange];
          [self tr_moveTab: ident from: g to: n atIndex: [[n tabIdentifiers] count]];
          [self tr_noteChange];
        }
      return YES;   /* no neighbour: nothing happens, but the keys are ours */
    }
  [self moveTabWithIdentifier: ident toNewGroupBeside: ident edge: edge];
  return YES;
}

/* ---- Dragging a tab off its strip ---- */

/* The tree after a drop of ident on g (edge -1: a tab there), tried on a
   copy: a tab that was alone in its group leaves no group behind, and the
   others have grown. */
- (TRTabAreaNode *)tr_treeWithTab:(NSString *)ident droppedOn:(TRTabView *)g edge:(NSRectEdge)edge
{
  TRTabAreaNode *root = TRNodeCopy(_root), *on = TRNodeOfGroup(root, g), *was = TRNodeOfTab(root, ident);
  if ((NSInteger)edge == -1)
    {
      if (was != on) on.tabs = [on.tabs arrayByAddingObject: ident];
      on.selected = ident;
    }
  else
    {
      BOOL column = edge == NSMinYEdge || edge == NSMaxYEdge;
      BOOL before = edge == NSMinXEdge || edge == NSMinYEdge;
      if ([self tr_isRightToLeft] && !column) before = !before;
      TRTabAreaNode *fresh = [TRTabAreaNode new];
      fresh.tabs = @[ ident ];
      fresh.selected = ident;
      root = TRNodeSplit(root, on, fresh, column, before);
    }
  if (was != nil && !(was == on && (NSInteger)edge == -1))
    {
      NSUInteger i = [was.tabs indexOfObject: ident];
      NSMutableArray *left = [was.tabs mutableCopy];
      [left removeObjectAtIndex: i];
      if ([was.selected isEqual: ident]) was.selected = [left count] ? left[MIN(i, [left count] - 1)] : nil;
      was.tabs = left;
      if ([left count] == 0) root = TRNodeRemove(root, was);
    }
  TRNodeLayOut(root, [self bounds], [self tr_isRightToLeft], TRAreaGap(), [self tr_grid]);
  return root;
}

/* NO while the app is asked about a drop: it's to leave the area alone. */
- (BOOL)tr_free
{
  if (!_asking) return YES;
  if (!_saidBusy) NSLog(@"TRTabArea: a change from -tabArea:layoutForDrop: is ignored");
  _saidBusy = YES;
  return NO;
}

/* The app's layout for that tree, or nil: the tree as it is. */
- (NSDictionary *)tr_appsLayoutFor:(TRTabAreaNode *)tree tab:(NSString *)ident
{
  if (_asking || ![_delegate respondsToSelector: @selector(tabArea:layoutForDrop:)]) return nil;
  NSMutableDictionary *state = [[self layoutState] mutableCopy];
  state[@"root"] = TRNodeState(tree);
  state[@"focused"] = ident;
  _asking = YES;
  NSDictionary *is = [_delegate tabArea: self layoutForDrop: state];
  _asking = NO;
  if (is == nil || [is isEqual: state]) return nil;
  if ([self tr_accepts: is] && TRNodeOfTab(TRNodeFromState(is[@"root"]), ident) != nil) return is;
  if (!_saidRefused) NSLog(@"TRTabArea: -tabArea:layoutForDrop: gave a layout that can't be used; the drop's own is");
  _saidRefused = YES;
  return nil;
}

/* Where ident lies in a layout the app gave. */
- (NSRect)tr_frameOfTab:(NSString *)ident inLayout:(NSDictionary *)state
{
  TRTabAreaNode *root = TRNodeFromState(state[@"root"]);
  NSArray *known = [self tabIdentifiers];
  for (BOOL again = YES; again;)   /* groups with no tab that's here go, as in a restore */
    {
      again = NO;
      NSMutableArray *all = [NSMutableArray arrayWithObject: root];
      while ([all count] && !again)
        {
          TRTabAreaNode *n = all[0];
          [all removeObjectAtIndex: 0];
          [all addObjectsFromArray: n.children ?: @[]];
          if ([n.children count] || n.parent == nil) continue;
          BOOL any = NO;
          for (NSString *t in n.tabs) if ([t isEqual: ident] || [known containsObject: t]) any = YES;
          if (!any) { root = TRNodeRemove(root, n); again = YES; }
        }
    }
  TRNodeLayOut(root, [self bounds], [self tr_isRightToLeft], TRAreaGap(), [self tr_grid]);
  TRTabAreaNode *on = TRNodeOfTab(root, ident);
  return state[@"zoomed"] && [on.tabs containsObject: state[@"zoomed"]] ? [self bounds] : [self tr_insideOf: on.frame alone: [root.children count] == 0];
}

/* The mark for a drop there: r is the area's own (a bar over a strip). The
   app is asked once for each place, not at every step. */
- (NSRect)tr_markOfTab:(NSString *)ident droppedOn:(TRTabView *)g edge:(NSRectEdge)edge own:(NSRect)r
{
  if (![_delegate respondsToSelector: @selector(tabArea:layoutForDrop:)]) return r;
  NSArray *place = @[ ident, [NSValue valueWithNonretainedObject: g], @((NSInteger)edge), NSStringFromSize([self bounds].size) ];
  if (![place isEqual: _askedFor])
    {
      NSDictionary *is = [self tr_appsLayoutFor: [self tr_treeWithTab: ident droppedOn: g edge: edge] tab: ident];
      _askedFor = place;
      _askedMark = is ? [NSValue valueWithRect: [self tr_frameOfTab: ident inLayout: is]] : nil;
    }
  return _askedMark ? [_askedMark rectValue] : r;
}
- (void)tr_dragOver { _askedFor = nil; _askedMark = nil; _saidBusy = _saidRefused = NO; }

/* Where a drop at p lands: another group's strip (that group, at the end),
   a group's outer quarter (a new group on that side), else nowhere. */
- (BOOL)tr_landingAt:(NSPoint)p forTab:(NSString *)ident group:(TRTabView **)outGroup edge:(NSRectEdge *)outEdge
                rect:(NSRect *)outRect
{
  if ([[self groupForTabWithIdentifier: ident] stripHiddenForTabWithIdentifier: ident]) return NO;
  for (TRTabView *g in [self groups])
    {
      if ([g isHidden]) continue;   /* zoomed away */
      NSRect f = [g frame];
      if (!NSPointInRect(p, f)) continue;
      /* A group with its strip hidden has no strip to drop on: only its
         edges take a tab, not its middle. */
      NSRect strip = NSMakeRect(NSMinX(f), NSMinY(f), NSWidth(f), [g stripHeight]);
      if (NSPointInRect(p, strip))
        {
          if ([[g tabIdentifiers] containsObject: ident]) return NO;
          NSString *anyTab = g.selectedIdentifier ?: [[g tabIdentifiers] firstObject];
          if (anyTab && ![self tr_mayMove: ident toGroupOfTab: anyTab]) return NO;
          if (outGroup) *outGroup = g;
          if (outEdge) *outEdge = (NSRectEdge)-1;
          if (outRect)
            {
              /* The insertion point: a bar after the last shown tab. */
              NSString *last = [[g shownTabIdentifiers] lastObject];
              NSRect lr = last ? [self convertRect: [g rectForTabWithIdentifier: last] fromView: g] : NSZeroRect;
              CGFloat x = NSIsEmptyRect(lr) ? NSMinX(strip) + 4 : ([self tr_isRightToLeft] ? NSMinX(lr) - 1 : NSMaxX(lr) - 1);
              *outRect = NSMakeRect(x - 1, NSMinY(strip) + 3, 3, NSHeight(strip) - 6);
            }
          return YES;
        }
      NSRect body = NSMakeRect(NSMinX(f), NSMaxY(strip), NSWidth(f), NSHeight(f) - NSHeight(strip));
      CGFloat fx = (p.x - NSMinX(body)) / MAX(1, NSWidth(body)), fy = (p.y - NSMinY(body)) / MAX(1, NSHeight(body));
      NSRectEdge edge;
      CGFloat d[4] = { fx, 1 - fx, fy, 1 - fy };   /* min x, max x, top, bottom */
      int k = 0;
      for (int j = 1; j < 4; j++) if (d[j] < d[k]) k = j;
      if (d[k] > 0.25)
        {
          /* The middle: a tab here, as on the strip, and the mark says so
             over the whole group. */
          if (NSHeight(strip) <= 0 || [[g tabIdentifiers] containsObject: ident]) return NO;
          NSString *anyTab = g.selectedIdentifier ?: [[g tabIdentifiers] firstObject];
          if (anyTab && ![self tr_mayMove: ident toGroupOfTab: anyTab]) return NO;
          if (outGroup) *outGroup = g;
          if (outEdge) *outEdge = (NSRectEdge)-1;
          if (outRect) *outRect = f;
          return YES;
        }
      edge = k == 0 ? NSMinXEdge : k == 1 ? NSMaxXEdge : k == 2 ? NSMinYEdge : NSMaxYEdge;
      if (g == [self groupForTabWithIdentifier: ident] && [[g tabIdentifiers] count] < 2) return NO;
      if (![self tr_mayMove: ident toGroupOfTab: nil]) return NO;
      if (outRect)
        {
          TRTabAreaNode *tree = [self tr_treeWithTab: ident droppedOn: g edge: edge];
          *outRect = [self tr_insideOf: TRNodeOfTab(tree, ident).frame alone: [tree.children count] == 0];
        }
      if (outGroup) *outGroup = g;
      if (outEdge) *outEdge = edge;
      return YES;
    }
  return NO;
}

- (void)tr_tabView:(TRTabView *)tabView dragTab:(NSString *)identifier overWindowPoint:(NSPoint)point
{
  (void)tabView;
  if (![self tr_free]) return;
  if (identifier == nil) { [self hideDrop]; [self tr_dragOver]; return; }
  [self showDropOfIdentifier: identifier atWindowPoint: point];
}

/* At every step of the drag. What's under the mark may be drawing too (a
   canvas whose child is dragged, a list that scrolls), and on GNUstep a
   view with more to draw than the mark covers draws once more after it,
   over it. So the whole of the groups it lies on is drawn, in order. */
- (void)tr_showMarkWas:(NSRect)old
{
  if (!NSEqualRects(old, _hint)) [self tr_showMark];
  if (_outlinesFocusedGroup && NSIsEmptyRect(old) != NSIsEmptyRect(_hint)) [self setNeedsDisplay: YES];   /* the line goes, or is back */
  if (NSIsEmptyRect(_hint)) return;
  for (TRTabView *g in [self groups])
    if (![g isHidden] && NSIntersectsRect([g frame], _hint)) [self setNeedsDisplayInRect: [g frame]];
}

- (void)tr_showMark
{
  if (NSIsEmptyRect(_hint)) { [_mark removeFromSuperview]; return; }
  if (_mark == nil) _mark = [[TRTabAreaMark alloc] initWithFrame: _hint];
  _mark.bar = NSWidth(_hint) <= 4;
  [_mark setFrame: _hint];
  if ([[self subviews] lastObject] != _mark) [self addSubview: _mark positioned: NSWindowAbove relativeTo: nil];
  [_mark setNeedsDisplay: YES];
}

/* For tests: where the mark is now (empty when none). */
- (NSRect)tr_dropMarkFrame { return [_mark superview] ? [_mark frame] : NSZeroRect; }

/* ---- A drag from outside (a canvas child, a list row) ---- */

- (BOOL)showDropOfIdentifier:(NSString *)identifier atWindowPoint:(NSPoint)p
{
  if (![self tr_free]) return NO;
  NSRect old = _hint, r = NSZeroRect;
  TRTabView *g = nil;
  NSRectEdge edge = 0;
  BOOL ok = identifier != nil
    && [self tr_landingAt: [self convertPoint: p fromView: nil] forTab: identifier group: &g edge: &edge rect: &r];
  _hint = ok ? [self tr_markOfTab: identifier droppedOn: g edge: edge own: r] : NSZeroRect;
  [self tr_showMarkWas: old];
  return ok;
}

- (void)hideDrop
{
  if (![self tr_free]) return;
  [self tr_dragOver];
  if (NSIsEmptyRect(_hint)) return;
  _hint = NSZeroRect;
  [self tr_showMark];
  if (_outlinesFocusedGroup) [self setNeedsDisplay: YES];
}

- (BOOL)dropTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                     closable:(BOOL)closable atWindowPoint:(NSPoint)p
{
  if (![self tr_free]) return NO;
  BOOL said = _saidRefused;
  [self hideDrop];
  _saidRefused = said;   /* once in a drag */
  TRTabView *g = nil;
  NSRectEdge edge = 0;
  if (identifier == nil
      || ![self tr_landingAt: [self convertPoint: p fromView: nil] forTab: identifier group: &g edge: &edge rect: NULL])
    return NO;
  TRTabView *src = [self groupForTabWithIdentifier: identifier];
  if (src == nil && view == nil) return NO;
  NSDictionary *apps = [self tr_appsLayoutFor: [self tr_treeWithTab: identifier droppedOn: g edge: edge] tab: identifier];
  [self tr_noteWillChange];
  TRTabView *dst = g;
  if ((NSInteger)edge != -1 && apps == nil)
    {
      dst = [self tr_splitLeaf: [self tr_leafForGroup: g] edge: edge];
      [self tr_layout];
    }
  if (src != nil && apps == nil)
    [self tr_moveTab: identifier from: src to: dst atIndex: [[dst tabIdentifiers] count]];
  else if (src == nil)
    {
      [self tr_closableRecord][identifier] = @(closable);
      [dst addTabWithIdentifier: identifier title: title view: view closable: closable];
      if (apps == nil) [dst selectTabWithIdentifier: identifier];
      _focused = dst;
      [self tr_layout];
    }
  if (apps) [self tr_applyLayout: apps];
  [self tr_noteChange];
  return YES;
}

- (BOOL)tr_tabView:(TRTabView *)tabView dropTab:(NSString *)identifier atWindowPoint:(NSPoint)point
{
  (void)tabView;
  return [self dropTabWithIdentifier: identifier title: @"" view: nil closable: YES atWindowPoint: point];
}

/* ---- Group delegate ---- */

- (void)tabView:(TRTabView *)t didSelectTabWithIdentifier:(NSString *)i
{
  if ([self tr_groupWithKeyboard] == t) _focused = t;
  if ([_delegate respondsToSelector: @selector(tabArea:didSelectTabWithIdentifier:)])
    [_delegate tabArea: self didSelectTabWithIdentifier: i];
}

- (BOOL)tabView:(TRTabView *)t shouldCloseTabWithIdentifier:(NSString *)i
{
  (void)t;
  BOOL ok = ![_delegate respondsToSelector: @selector(tabArea:shouldCloseTabWithIdentifier:)]
            || [_delegate tabArea: self shouldCloseTabWithIdentifier: i];
  if (ok) [self tr_noteWillChange];
  return ok;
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

- (void)tabView:(TRTabView *)t willMoveTabWithIdentifier:(NSString *)i
{
  (void)t; (void)i;
  [self tr_noteWillChange];
}

/* Closes the will-change; the layout is as it was. */
- (void)tabView:(TRTabView *)t didCancelMoveTabWithIdentifier:(NSString *)i
{
  (void)t; (void)i;
  [self tr_noteChange];
}

- (void)tabView:(TRTabView *)t didDoubleClickTabWithIdentifier:(NSString *)i
{
  (void)t;
  if ([_delegate respondsToSelector: @selector(tabArea:didDoubleClickTabWithIdentifier:)])
    [_delegate tabArea: self didDoubleClickTabWithIdentifier: i];
}

- (NSMenu *)tabView:(TRTabView *)t menuForTabWithIdentifier:(NSString *)i
{
  (void)t;
  return [_delegate respondsToSelector: @selector(tabArea:menuForTabWithIdentifier:)]
    ? [_delegate tabArea: self menuForTabWithIdentifier: i] : nil;
}

- (void)setToolTip:(NSString *)toolTip forTabWithIdentifier:(NSString *)identifier
{
  [[self groupForTabWithIdentifier: identifier] setToolTip: toolTip forTabWithIdentifier: identifier];
}

- (void)tabView:(TRTabView *)t didMoveTabWithIdentifier:(NSString *)i toIndex:(NSUInteger)n
{
  (void)t; (void)i; (void)n;
  [self tr_noteChange];
}

/* ---- Layout and dividers ---- */

- (void)setFrameSize:(NSSize)size { [super setFrameSize: size]; [self tr_layout]; }
/* GNUstep's -setFrame: doesn't go through -setFrameSize: (as TRTabView). */
- (void)setFrame:(NSRect)frame { [super setFrame: frame]; [self tr_layout]; }

- (void)tr_layoutNode:(TRTabAreaNode *)n inRect:(NSRect)r
{
  TRNodeLayOut(n, r, [self tr_isRightToLeft], TRAreaGap(), [self tr_grid]);
  /* An enlarged group gets the whole area (tr_layout), never its small
     frame first: its content would lay out twice, once too narrow. */
  for (TRTabAreaNode *leaf in [self tr_leaves]) if (leaf.group != _zoomed) [leaf.group setFrame: [self tr_insideOf: leaf.frame alone: [_root isLeaf]]];
}

- (void)tr_layout
{
  if (_zoomed != nil && [self tr_leafForGroup: _zoomed] == nil) _zoomed = nil;   /* it went */
  [self tr_layoutNode: _root inRect: [self bounds]];
  for (TRTabView *g in [self groups])
    {
      BOOL hide = _zoomed != nil && g != _zoomed;
      if ([g isHidden] != hide) [g setHidden: hide];
    }
  /* The others are hidden, so the enlarged group needn't be moved to the
     top: re-adding it would take it out of the window (keyboard lost). */
  if (_zoomed && !NSEqualRects([_zoomed frame], [self bounds])) [_zoomed setFrame: [self bounds]];
  CGFloat radius = [_root isLeaf] || _zoomed ? 0 : TRAreaRadius();
  for (TRTabView *g in [self groups]) [g tr_setCornerRadius: radius];
  [self setNeedsDisplay: YES];
}

- (void)tr_dividers:(TRTabAreaNode *)n into:(NSMutableArray *)out
{
  if ([n isLeaf]) return;
  CGFloat gap = TRAreaGap();
  for (NSUInteger i = 0; i + 1 < [n.children count]; i++)
    {
      NSRect a = n.children[i].frame;
      BOOL rtl = !n.column && [self tr_isRightToLeft];
      NSRect d = n.column ? NSMakeRect(NSMinX(n.frame), NSMaxY(a), NSWidth(n.frame), gap)
                          : NSMakeRect(rtl ? NSMinX(a) - gap : NSMaxX(a), NSMinY(n.frame), gap, NSHeight(n.frame));
      [out addObject: @[ [NSValue valueWithRect: d], n, @(i) ]];
    }
  for (TRTabAreaNode *c in n.children) [self tr_dividers: c into: out];
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  if (_zoomed) return;   /* no dividers while one group fills the area */
  NSMutableArray *ds = [NSMutableArray array];
  [self tr_dividers: _root into: ds];
  NSColor *line = TRColorFromCSS(@"var(--tr-border)") ?: [NSColor gridColor];
  [line set];
  CGFloat radius = [_root isLeaf] ? 0 : TRAreaRadius();
  if (TRAreaGap() <= 1) for (NSArray *d in ds) NSRectFill([d[0] rectValue]);   /* wider: what's behind shows, and it can still be dragged */
  else if (radius <= 0)   /* rounded groups draw their own (TRTabAreaFrame) */
    for (TRTabView *g in [self groups]) NSFrameRect(NSInsetRect([g frame], -1, -1));
  NSRect ring = [self tr_outlineFrame];
  if (NSIsEmptyRect(ring)) return;
  [TRAreaRingColour() set];
  if (radius <= 0) { NSFrameRectWithWidth(ring, kTROutline); return; }
  NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(ring, kTROutline / 2, kTROutline / 2)
                                                    xRadius: radius + kTROutline / 2 yRadius: radius + kTROutline / 2];
  [p setLineWidth: kTROutline];
  [p stroke];
}

- (void)mouseDown:(NSEvent *)e
{
  if (_zoomed) { [super mouseDown: e]; return; }
  NSPoint p = [self convertPoint: [e locationInWindow] fromView: nil];
  NSMutableArray *ds = [NSMutableArray array];
  [self tr_dividers: _root into: ds];
  for (NSArray *d in ds)
    {
      NSRect r = [d[0] rectValue];
      CGFloat more = MAX(0, (kTRGrip - (((TRTabAreaNode *)d[1]).column ? NSHeight(r) : NSWidth(r))) / 2);
      NSRect grip = NSInsetRect(r, -more, -more);
      if (!NSPointInRect(p, grip)) continue;
      TRTabAreaNode *n = d[1];
      NSUInteger i = [d[2] unsignedIntegerValue];
      BOOL rtl = !n.column && [self tr_isRightToLeft];
      CGFloat total = (n.column ? NSHeight(n.frame) : NSWidth(n.frame)) - TRAreaGap() * ([n.children count] - 1);
      CGFloat pair = [n.fractions[i] doubleValue] + [n.fractions[i + 1] doubleValue];
      CGFloat startA = [n.fractions[i] doubleValue];
      CGFloat origin = n.column ? p.y : p.x;
      [self tr_noteWillChange];
      for (;;)
        {
          NSEvent *ev = [NSApp nextEventMatchingMask: TR_AREA_DRAG_EVENTS untilDate: [NSDate distantFuture]
                                              inMode: NSEventTrackingRunLoopMode dequeue: YES];
          if (ev == nil || [ev type] == NSEventTypeLeftMouseUp) break;
          NSPoint q = [self convertPoint: [ev locationInWindow] fromView: nil];
          CGFloat delta = ((n.column ? q.y : q.x) - origin) / MAX(1, total);
          if (rtl) delta = -delta;
          CGFloat minF = (n.column ? _minimumGroupSize.height : _minimumGroupSize.width) / MAX(1, total);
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

- (NSArray<NSString *> *)tr_stripHiddenIdentifiers
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRTabView *g in [self groups])
    for (NSString *i in [g tabIdentifiers]) if ([g stripHiddenForTabWithIdentifier: i]) [out addObject: i];
  return out;
}

- (NSDictionary<NSString *, id> *)layoutState
{
  NSMutableDictionary *d = [@{ @"version": @1, @"root": [self tr_stateOf: _root] } mutableCopy];
  TRTabView *f = [self focusedGroup];
  if (f.selectedIdentifier) d[@"focused"] = f.selectedIdentifier;
  NSArray *hidden = [self tr_stripHiddenIdentifiers];
  if ([hidden count]) d[@"stripHidden"] = hidden;
  NSString *z = [self zoomedTabIdentifier];
  if (z) d[@"zoomed"] = z;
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
      TRTabAreaNode *leaf = [self tr_newLeafAsking];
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

/* A tab's own state, back after a restore re-adds it; the state's
   stripHidden list wins when it has one. */
- (void)tr_reapply:(NSDictionary *)t to:(TRTabView *)g identifier:(NSString *)ident state:(NSDictionary *)state
{
  if (t[@"appearance"]) [g setAppearance: t[@"appearance"] forTabWithIdentifier: ident];
  if (t[@"toolTip"]) [g setToolTip: t[@"toolTip"] forTabWithIdentifier: ident];
  NSArray *sh = state[@"stripHidden"];
  BOOL hid = sh ? [sh containsObject: ident] : [t[@"hidden"] boolValue];
  if (hid) [g setStripHidden: YES forTabWithIdentifier: ident];
  if ([t[@"attention"] boolValue]) [g setNeedsAttention: YES forTabWithIdentifier: ident];
}

- (BOOL)tr_accepts:(NSDictionary *)state
{
  if (![state isKindOfClass: [NSDictionary class]] || ![state[@"version"] isEqual: @1]) return NO;
  if (state[@"focused"] != nil && ![state[@"focused"] isKindOfClass: [NSString class]]) return NO;
  if (state[@"zoomed"] != nil && ![state[@"zoomed"] isKindOfClass: [NSString class]]) return NO;
  id sh = state[@"stripHidden"];
  if (sh != nil)
    {
      if (![sh isKindOfClass: [NSArray class]]) return NO;
      for (id x in sh) if (![x isKindOfClass: [NSString class]]) return NO;
    }
  return [self tr_checkNode: state[@"root"] seen: [NSMutableSet set] depth: 0];
}

- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state
{
  if (![self tr_free] || ![self tr_accepts: state]) return NO;
  [self tr_noteWillChange];
  [self tr_applyLayout: state];
  [self tr_noteChange];
  return YES;
}

/* An accepted layout, and nothing said. */
- (void)tr_applyLayout:(NSDictionary *)state
{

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
        NSMutableDictionary *t = [@{ @"title": [g titleForTabWithIdentifier: ident] ?: @"",
                                     @"view": [g viewForTabWithIdentifier: ident], @"closable": c ?: @YES,
                                     @"attention": @([g needsAttentionForTabWithIdentifier: ident]),
                                     @"hidden": @([g stripHiddenForTabWithIdentifier: ident]) } mutableCopy];
        TRTabAppearance *ap = [g appearanceForTabWithIdentifier: ident];
        if (ap) t[@"appearance"] = ap;
        NSString *tip = [g toolTipForTabWithIdentifier: ident];
        if (tip) t[@"toolTip"] = tip;
        tabs[ident] = t;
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
          [self tr_reapply: t to: leaf.group identifier: ident state: state];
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
      if (t)
        {
          [first addTabWithIdentifier: ident title: t[@"title"] view: t[@"view"] closable: [t[@"closable"] boolValue]];
          [self tr_reapply: t to: first identifier: ident state: state];
        }
    }
  /* Groups left empty go (the only one stays). */
  for (TRTabView *g in [[self groups] copy]) [self tr_collapseIfEmpty: g];
  [self tr_layout];
  _focused = [self groupForTabWithIdentifier: state[@"focused"]];
  _zoomed = state[@"zoomed"] && [[self groups] count] > 1 ? [self groupForTabWithIdentifier: state[@"zoomed"]] : nil;
  [self tr_layout];
  /* The state's selection wins (Undo and Back restore it exactly). The
     keyboard stays where it was if that tab is still selected; else it
     goes to the focused group's selected tab, as that tab last had it. */
  if (kbResponder && [kbResponder isKindOfClass: [NSView class]])
    {
      TRTabView *g = [self groupForTabWithIdentifier: kbTab];
      if (g && [g.selectedIdentifier isEqual: kbTab]) { [w makeFirstResponder: kbResponder]; _focused = g; }
      else
        {
          TRTabView *fg = _focused ?: g;
          NSString *sel = fg.selectedIdentifier;
          NSResponder *r = sel ? [fg tr_lastResponderForTab: sel] : nil;
          [w makeFirstResponder: r ?: (NSResponder *)w];
          if (fg) _focused = fg;
        }
    }
}

@end
