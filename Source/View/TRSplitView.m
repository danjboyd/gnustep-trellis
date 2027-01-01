/* TRSplitView.m - resizable panes with draggable dividers (<split>).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWindowUnits.h"
#import "TRBoxView+Internal.h"
#import "TRSplitView.h"
#import "TRNode+Internal.h"
#import "TRIcon.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRBoxView+Internal.h"

@interface TRSplitPane : NSObject
{
@public
  __weak NSView *view;
  CGFloat initial;     /* NAN: unset */
  CGFloat min, max;    /* 0 / CGFLOAT_MAX: unset */
  CGFloat grow;        /* flex-grow; -1: unset */
  CGFloat size;        /* current size along the split (kept while hidden) */
  BOOL hidden;         /* out of the split's subviews until shown */
  BOOL userHidden;     /* hidden by markup or -setHidden:forPane: */
  BOOL styleHidden;    /* display: none in its resolved style (a container query) */
  BOOL fromStyle;      /* sizes from the pane's style (re-read as it changes) */
  NSView *parked;      /* holds the view while it's out */
  CGFloat collapseBelow;   /* folds away while the split is shorter (0: never) */
  BOOL collapseAuto;       /* ...shorter than this pane plus what the others need */
  BOOL folded;             /* out because the split is too narrow (collapse-below) */
  __weak NSView *focusInside; /* had the keyboard when the pane went out */
}
@end
@implementation TRSplitPane
@end

@class TRSplitView;
@interface TRFoldPanel : NSPanel
{
@public
  __weak TRSplitView *split;
}
@end

@interface TRSplitView ()
- (void)distribute:(CGFloat)delta among:(NSArray<TRSplitPane *> *)panes;
- (CGFloat)available;
- (void)applySizes;
- (void)save;
- (void)park:(TRSplitPane *)p hidden:(BOOL)hidden;
- (BOOL)syncStyleHidden;
@end

/* The light shade over the content while a folded pane is shown over it
   (libadwaita's overlay sidebar dims what's behind); a click on it puts
   the pane back. */
@interface TRFoldDim : NSView
{
@public
  __weak TRSplitView *split;
}
@end
@implementation TRFoldDim
- (void)drawRect:(NSRect)r
{
  [[NSColor colorWithCalibratedWhite: 0 alpha: 0.12] set];
#ifdef GNUSTEP
  NSRectFillUsingOperation(r, NSCompositeSourceOver);
#else
  NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
#endif
}
- (void)mouseDown:(NSEvent *)e { (void)e; [split hideFoldedPane]; }
@end

@implementation TRFoldPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)cancelOperation:(id)sender { (void)sender; [split hideFoldedPane]; }
- (void)keyDown:(NSEvent *)e
{
  if ([[e charactersIgnoringModifiers] isEqualToString: @"\e"]) [split hideFoldedPane];
  else [super keyDown: e];
}
@end

static CGFloat TRClampPane(TRSplitPane *p, CGFloat s)
{
  if (s > p->max) s = p->max;
  if (s < p->min) s = p->min;
  return s;
}


NSTimeInterval TRAnimationClock(void);   /* TRBoxView.m */

@implementation TRSplitView
{
  TRSplitDirection _direction;
  NSMutableArray<TRSplitPane *> *_panes;
  BOOL _sized;          /* sizes chosen by a drag or in code: kept from now on */
  BOOL _applying;       /* setting pane frames ourselves */
  BOOL _inSetFrame;     /* -setFrame: running (Cocoa calls -setFrameSize: from it) */
  BOOL _tracking;       /* the user is dragging a divider */
  BOOL _gripDragging;   /* a pane divider's grip shows the drag (GNUstep) */
  NSInteger _dragDivider;   /* ...the divider dragged, while it is */
  NSString *_lineCSS, *_activeCSS;   /* -tr-divider-color, -tr-divider-active-color */
  BOOL _byKey;              /* a key gave the split the focus, or was pressed in it */
  BOOL _parking;        /* taking a hidden pane out of the subviews */
  NSInteger _keyDivider; /* the divider the keyboard moves */
  BOOL _disabled;        /* no dragging, no keyboard */
  BOOL _syncing;         /* re-reading the panes' display: none */
  TRNode *_ownQueryNode; /* the query container when the split isn't in a box */
  NSPanel *_overlay;       /* a folded pane shown over the content */
  NSView *_dim;            /* ...and the light shade over the content behind it */
  TRSplitPane *_overlaid;  /* ...that pane */
  NSView *_slideView;      /* the overlay's content while it slides in */
  CGFloat _slideFrom;      /* ...its starting x offset (it ends at 0) */
  NSTimeInterval _slideStart, _slideTime;
  NSTimer *_slideTimer;
}

/* Right to left (dir="rtl"), side-by-side panes run from the right: the
   first pane at the right edge (libadwaita's and WinUI's sidebars swap
   sides). Sizes and divider positions stay in reading order; only the
   frames, the divider rects and the pointer are mirrored. gnustep-gui
   doesn't mirror NSSplitView itself (macOS: AppKit does). */
- (BOOL)tr_mirrorsPanes
{
#ifdef GNUSTEP
  return _direction == TRSplitDirectionRow && [self tr_isRightToLeft];
#else
  return NO;
#endif
}
/* A position along the split in reading order (from the right, mirrored). */
- (CGFloat)tr_readingX:(CGFloat)x
{
  return [self tr_mirrorsPanes] ? NSWidth([self bounds]) - x : x;
}

- (instancetype)initWithDirection:(TRSplitDirection)direction
{
  if ((self = [super initWithFrame: NSMakeRect(0, 0, 100, 100)]) != nil)
    {
      _direction = direction;
      _panes = [NSMutableArray array];
      [self setVertical: direction == TRSplitDirectionRow];
      [self setDividerStyle: NSSplitViewDividerStyleThin];
      [super setDelegate: self];
    }
  return self;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [self initWithDirection: TRSplitDirectionRow];
  [self setFrame: frame];
  return self;
}

- (TRSplitDirection)direction { return _direction; }

/* ---- Panes ---- */

- (TRSplitPane *)infoForPane:(NSView *)pane
{
  for (TRSplitPane *p in _panes)
    if (p->view == pane) return p;
  return nil;
}

/* Puts `view` in old's pane, keeping the pane's sizes and hidden state
   (replaceBox's keep="yes"). */
- (BOOL)tr_exchangePane:(NSView *)old withView:(NSView *)view
{
  if (old == nil || view == nil || old == view) return NO;
  for (TRSplitPane *p in _panes)
    {
      if (p->view != old && p->parked != old) continue;
      if ([view superview] != nil) [view removeFromSuperview];
      [view setFrame: [old frame]];
      [view setAutoresizingMask: [old autoresizingMask]];
      if (p->view == old) p->view = view;
      if (p->parked == old) p->parked = view;
      if (p->focusInside != nil && [p->focusInside isDescendantOf: old]) p->focusInside = nil;
      _parking = YES;   /* the pane stays: only its view changes */
      if ([old superview] == self) [self replaceSubview: old with: view];
      else [old removeFromSuperview];
      _parking = NO;
      return YES;
    }
  return NO;
}

- (void)addPane:(NSView *)pane
{
  TRSplitPane *p = [TRSplitPane new];
  p->view = pane;
  p->initial = NAN;
  p->min = 0;
  p->max = CGFLOAT_MAX;
  p->grow = -1;
  p->size = 0;
  [_panes addObject: p];
  [self addSubview: pane];
  [pane setAutoresizingMask: NSViewNotSizable];
  /* The split decides a pane box's size (from its style); the box fills
     what it is given. */
  if ([pane isKindOfClass: [TRBoxView class]]) TRNodeSetFillsAvailable(((TRBoxView *)pane).node, YES);
  _sized = NO;
  [self applySizes];
}

/* A pane hidden by a container query is out of -subviews until it shows
   again; the loader's walks (viewWithIdentifier:inView:, applySample:,
   state kept across a reload) still reach its views (peoplemanager:
   ids in a pane a max-width query hid were "no view with id"). */
- (NSArray *)trellisAuxiliaryViews
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRSplitPane *p in _panes)
    if (p->view && [p->view superview] != self) [a addObject: p->view];
  return a;
}

- (NSArray<NSView *> *)panes
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRSplitPane *p in _panes)
    if (p->view) [a addObject: p->view];
  return a;
}

/* The panes on screen, in order (NSSplitView's subviews). */
- (NSArray<TRSplitPane *> *)shown
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRSplitPane *p in _panes)
    if (!p->hidden && p->view) [a addObject: p];
  return a;
}

void TRViewTreeChangedAt(NSView *v);   /* TRLoader.m: the id index */
- (void)didAddSubview:(NSView *)subview
{
  TRViewTreeChangedAt(self);
  [super didAddSubview: subview];
}

- (void)willRemoveSubview:(NSView *)subview
{
  TRViewTreeChangedAt(self);
  TRSplitPane *p = _parking ? nil : [self infoForPane: subview];
  if (p) [_panes removeObject: p];
  [super willRemoveSubview: subview];
}

- (void)setCollapseBelow:(CGFloat)length forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil) return;
  p->collapseBelow = MAX(0, length);
  [self applySizes];
}

- (void)setCollapsesWhenNarrowForPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil) return;
  p->collapseAuto = YES;
  p->collapseBelow = 0;
  [self applySizes];
}

/* A main pane (one that doesn't fold) needs its min size, or this much
   when it has none: about a narrow phone's width, as libadwaita's
   breakpoints assume. */
static const CGFloat TRSplitMainFloor = 360;
/* How much wider than its threshold a split must be to unfold a pane. */
static const CGFloat TRSplitUnfoldSlack = 16;

/* What a folding pane would take: its initial size, else its min, else
   its current size. */
static CGFloat TRPaneWant(TRSplitPane *p)
{
  if (!isnan(p->initial)) return TRClampPane(p, p->initial);
  if (p->min > 0) return p->min;
  return p->size > 0 ? p->size : 0;
}

/* The length needed along `row` to show every pane not hidden by markup
   or code, a folding pane at what it would take, a main pane at its
   need: a nested split in the same direction counts its own panes, so an
   outer pane folds before an inner one does. */
- (CGFloat)tr_neededLengthAlongRow:(BOOL)row
{
  CGFloat need = 0;
  NSUInteger n = 0;
  for (TRSplitPane *p in _panes)
    {
      if (p->userHidden) continue;
      n++;
      if (p->collapseAuto || p->collapseBelow > 0) need += TRPaneWant(p);
      else need += [self tr_needOfMainPane: p alongRow: row];
    }
  if (n > 1) need += [self dividerThickness] * (n - 1);
  return need;
}

- (CGFloat)tr_needOfMainPane:(TRSplitPane *)p alongRow:(BOOL)row
{
  NSView *v = p->view ?: p->parked;
  /* A box that holds only a split (how the loader nests one) asks it. */
  while ([v isKindOfClass: [TRBoxView class]] && [[v subviews] count] == 1
         && ![v isKindOfClass: [TRSplitView class]])
    v = [[v subviews] firstObject];
  if ([v isKindOfClass: [TRSplitView class]]
      && ([(TRSplitView *)v direction] == TRSplitDirectionRow) == row)
    return MAX(p->min, [(TRSplitView *)v tr_neededLengthAlongRow: row]);
  return p->min > 0 ? p->min : TRSplitMainFloor;
}

- (BOOL)isPaneHidden:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  return p != nil && p->hidden;
}

- (void)setHidden:(BOOL)hidden forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil) return;
  if (_unhidingShowsFoldedPane && p->folded)
    {
      /* collapsed="overlay": a folded pane opens over the content. */
      if (!hidden)
        {
          p->userHidden = NO;
          if (![self isFoldedPaneShown]) [self showFoldedPane];
          return;
        }
      if ([self isFoldedPaneShown] && [self foldedPane] == pane) [self hideFoldedPane];
    }
  if (p->userHidden == hidden) return;
  p->userHidden = hidden;
  BOOL eff = p->userHidden || p->styleHidden;
  if (eff != p->hidden)
    {
      [self park: p hidden: eff];
      [self applySizes];
    }
  /* Not saved: hiding or showing a pane isn't a size the user chose.
     Saving here wrote whatever sizes the panes had at that moment over
     the saved ones: the starting sizes before the first layout, or sizes
     a small window had squeezed them to (aimanager-next: 971, 616 became
     320, 380 on switching tables). Only a drag, the keyboard and
     -setDividerPositions: save. */
  /* The parent box remeasures the split and rebuilds the key-view loop. */
  NSView *sv = [self superview];
  if ([sv isKindOfClass: [TRBoxView class]]) [(TRBoxView *)sv invalidateSubview: self];
}

/* Takes a pane out of the subviews (focus inside it moves on first) or
   puts it back in its place at its old size. The caller lays out. */
- (void)park:(TRSplitPane *)p hidden:(BOOL)hidden
{
  NSView *pane = hidden ? p->view : p->parked;
  if (pane == nil || p->hidden == hidden) return;
  if (hidden)
    {
      NSWindow *w = [self window];
      id fr = [w firstResponder];
      if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
      p->focusInside = nil;
      if ([fr isKindOfClass: [NSView class]] && [fr isDescendantOf: pane])
        {
          /* Given back when the pane comes back (a terminal panel the
             user was typing in). */
          p->focusInside = fr;
          NSView *target = nil, *v = [fr nextKeyView];
          for (int i = 0; v != nil && v != fr && i < 256; i++, v = [v nextKeyView])
            if (v != self && ![v isDescendantOf: pane] && [v window] == w && [v canBecomeKeyView])
              { target = v; break; }
          [w makeFirstResponder: target];
        }
      p->hidden = YES;
      p->parked = pane;
      _parking = YES;
      [pane removeFromSuperview];
      _parking = NO;
    }
  else
    {
      p->hidden = NO;
      NSView *before = nil;   /* the next shown pane after it */
      NSUInteger i = [_panes indexOfObject: p];
      for (NSUInteger j = i + 1; j < [_panes count] && before == nil; j++)
        if (!_panes[j]->hidden) before = _panes[j]->view;
      if (before) [self addSubview: pane positioned: NSWindowBelow relativeTo: before];
      else [self addSubview: pane];
      p->parked = nil;
      NSView *back = p->focusInside;
      p->focusInside = nil;
      if (back != nil && [back isDescendantOf: pane] && [self window] != nil && [back acceptsFirstResponder])
        [[self window] makeFirstResponder: back];
      if (_sized)
        {
          NSMutableArray *others = [[self shown] mutableCopy];
          [others removeObject: p];
          p->size = TRClampPane(p, p->size);
          CGFloat sum = 0;
          for (TRSplitPane *q in [self shown]) sum += q->size;
          [self distribute: [self available] - sum among: others];
        }
    }
}

/* A pane whose resolved style is display: none (a container query that
   tests the container around the split) is out like a hidden one. Each
   pane's own tree is laid out once to re-evaluate its conditions. YES if
   any pane came or went. */
/* The node container queries in a pane test: the split's own node in the
   box around it, or, when the split isn't in a TRBoxView (an app placed
   it in a plain view or made it a window's content view), a stand-in
   query container the split's size. */
- (TRNode *)tr_queryContainerNode
{
  NSView *sv = [self superview];
  if ([sv isKindOfClass: [TRBoxView class]])
    {
      _ownQueryNode = nil;
      return [(TRBoxView *)sv nodeForSubview: self];
    }
  if (_ownQueryNode == nil)
    _ownQueryNode = [TRNode nodeWithDeclarations: @"container-type: inline-size" error: NULL];
  NSSize s = [self bounds].size;
  [_ownQueryNode layoutWithAvailableSize: TRSizeMake(s.width, s.height)];
  return _ownQueryNode;
}

- (BOOL)syncStyleHidden
{
  if (_syncing) return NO;
  _syncing = YES;
  BOOL changed = NO, foldChanged = NO;
  TRNode *cq = [self tr_queryContainerNode];
  for (TRSplitPane *p in [_panes copy])
    {
      NSView *v = p->view ?: p->parked;
      if (![v isKindOfClass: [TRBoxView class]]) continue;
      TRBoxView *b = (TRBoxView *)v;
      b.node.containerQueryParent = cq;
      NSSize fs = [b frame].size;
      [b tr_layoutInSize: TRSizeMake(fs.width, fs.height) direction: [b inheritedLayoutDirection]];
      CGFloat len = [self length];
      CGFloat below = p->collapseBelow;
      if (p->collapseAuto)
        {
          /* This pane, a divider, and what the panes that stay need. */
          BOOL row = (_direction == TRSplitDirectionRow);
          below = TRPaneWant(p);
          NSUInteger others = 0;
          for (TRSplitPane *q in _panes)
            {
              if (q == p || q->userHidden) continue;
              others++;
              if ((q->collapseAuto || q->collapseBelow > 0)) { if (!q->hidden) below += TRPaneWant(q); }
              else below += [self tr_needOfMainPane: q alongRow: row];
            }
          below += [self dividerThickness] * others;
        }
      /* Folded, it comes back only with some room to spare: the split's
         own remeasure after a fold (a nested split's need, a theme's
         metrics) can't flip it back and forth at one width. */
      BOOL foldedNow = below > 0 && len > 0 && len < below + (p->folded ? TRSplitUnfoldSlack : 0);
      p->styleHidden = (b.node.style.display == TRDisplayNone) || foldedNow;
      if (foldedNow != p->folded) { p->folded = foldedNow; foldChanged = YES; }
      BOOL eff = p->userHidden || p->styleHidden;
      /* Room again: an overlaid pane goes back into the split. */
      if (!eff && p == _overlaid) [self hideFoldedPane];
      if (eff != p->hidden) { [self park: p hidden: eff]; changed = YES; }
    }
  _syncing = NO;
  if (foldChanged)
    [[NSNotificationCenter defaultCenter] postNotificationName: TRSplitViewFoldDidChangeNotification object: self];
  return changed;
}

- (void)setInitialSize:(CGFloat)size forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil) return;
  p->initial = size;
  p->fromStyle = NO;
  _sized = NO;
  [self applySizes];
}

- (void)setMinimumSize:(CGFloat)min maximumSize:(CGFloat)max forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil) return;
  p->min = MAX(0, min);
  p->max = max > 0 ? max : CGFLOAT_MAX;
  p->fromStyle = NO;
  [self applySizes];
}

- (void)setGrowWeight:(CGFloat)weight forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p) p->grow = weight;
}

static CGFloat TRPoints(TRValue v, CGFloat unset)
{
  return v.unit == TRUnitPoint ? v.value : unset;
}

static void TRReadPaneSizing(TRSplitPane *p, TRStyle *st, BOOL row)
{
  p->initial = TRPoints(row ? st.width : st.height, NAN);
  if (isnan(p->initial)) p->initial = TRPoints(st.flexBasis, NAN);
  p->min = MAX(0, TRPoints(row ? st.minWidth : st.minHeight, 0));
  p->max = TRPoints(row ? st.maxWidth : st.maxHeight, CGFLOAT_MAX);
  if (p->max <= 0) p->max = CGFLOAT_MAX;
  if (st.flexGrow > 0) p->grow = st.flexGrow;
}

- (void)setSizingFromStyle:(TRStyle *)st forPane:(NSView *)pane
{
  TRSplitPane *p = [self infoForPane: pane];
  if (p == nil || st == nil) return;
  TRReadPaneSizing(p, st, _direction == TRSplitDirectionRow);
  p->fromStyle = YES;
  _sized = NO;
  [self applySizes];
}

/* ---- Sizing ---- */

- (CGFloat)length
{
  NSSize s = [self bounds].size;
  return _direction == TRSplitDirectionRow ? s.width : s.height;
}

- (CGFloat)available
{
  NSUInteger n = [[self shown] count];
  CGFloat d = n > 1 ? [self dividerThickness] * (n - 1) : 0;
  return MAX(0, [self length] - d);
}


/* Gives `delta` (positive or negative) to the panes, by grow weight
   (the last pane when none has one), within their limits; what a pane
   can't take goes to the others. */
- (void)distribute:(CGFloat)delta
{
  [self distribute: delta among: [self shown]];
}

- (void)distribute:(CGFloat)delta among:(NSArray<TRSplitPane *> *)panes
{
  NSUInteger n = [panes count];
  if (n == 0) return;
  BOOL anyGrow = NO;
  for (TRSplitPane *p in panes) if (p->grow > 0) anyGrow = YES;
  NSMutableArray *open = [NSMutableArray array];
  for (NSUInteger i = 0; i < n; i++)
    {
      TRSplitPane *p = panes[i];
      if (anyGrow ? p->grow > 0 : i == n - 1) [open addObject: p];
    }
  for (int pass = 0; pass < 3 && fabs(delta) >= 0.5; pass++)
    {
      if ([open count] == 0)
        {
          /* The preferred panes are at their limits: the rest, last first. */
          for (NSInteger i = (NSInteger)n - 1; i >= 0; i--) [open addObject: panes[i]];
        }
      CGFloat total = 0;
      for (TRSplitPane *p in open) total += anyGrow && p->grow > 0 ? p->grow : 1;
      CGFloat left = delta;
      NSMutableArray *still = [NSMutableArray array];
      for (TRSplitPane *p in open)
        {
          CGFloat w = (anyGrow && p->grow > 0 ? p->grow : 1) / total;
          CGFloat want = p->size + delta * w;
          CGFloat got = TRClampPane(p, want);
          left -= got - p->size;
          p->size = got;
          if (got == want) [still addObject: p];
        }
      delta = left;
      open = still;
    }
}

/* Sizes from the preferences: saved ones, else each pane's initial size,
   the rest shared out among the panes without one. Until a drag or
   -setDividerPositions: picks sizes, every layout starts from here, so a
   split that is small for a moment (before its first real layout)
   doesn't squeeze its panes for good. */
- (void)assignInitialSizes
{
  CGFloat avail = [self available];
  NSUInteger n = [_panes count];
  NSArray *saved = nil;
  if ([_autosave length])
    saved = [[NSUserDefaults standardUserDefaults] arrayForKey:
              [@"TRSplitView Panes " stringByAppendingString: _autosave]];
  NSArray *shown = [self shown];
  if ([saved count] == n)
    {
      for (NSUInteger i = 0; i < n; i++)
        _panes[i]->size = TRClampPane(_panes[i], [saved[i] doubleValue]);
    }
  else
    {
      CGFloat used = 0;
      NSUInteger open = 0;
      for (TRSplitPane *p in _panes)
        {
          if (!isnan(p->initial)) { p->size = TRClampPane(p, p->initial); if (!p->hidden) used += p->size; }
          else { p->size = 0; if (!p->hidden) open++; }
        }
      if (open)
        {
          CGFloat share = MAX(0, avail - used) / open;
          for (TRSplitPane *p in shown)
            if (isnan(p->initial)) p->size = TRClampPane(p, share);
        }
    }
  CGFloat sum = 0;
  for (TRSplitPane *p in shown) sum += p->size;
  [self distribute: avail - sum];
}

/* Sets the pane frames from the sizes (fitting them to the split first). */
- (void)applySizes
{
  BOOL came = [self syncStyleHidden];
  NSArray<TRSplitPane *> *shown = [self shown];
  NSUInteger n = [shown count];
  if ([_panes count] == 0 || [self length] <= 0) return;
  if (!_sized)
    {
      /* Until the user picks sizes, a pane box sized by its style follows
         that style as container queries change it (syncStyleHidden just
         resolved them against the container outside the split). */
      BOOL row = (_direction == TRSplitDirectionRow);
      for (TRSplitPane *p in _panes)
        if (p->fromStyle && [p->view isKindOfClass: [TRBoxView class]])
          TRReadPaneSizing(p, ((TRBoxView *)p->view).node.style, row);
      [self assignInitialSizes];
    }
  else
    {
      CGFloat sum = 0;
      for (TRSplitPane *p in shown) sum += p->size;
      [self distribute: [self available] - sum];
    }
  /* Container queries in a pane test the container outside the split. */
  TRNode *cq = [self tr_queryContainerNode];
  for (TRSplitPane *p in _panes)
    if ([p->view isKindOfClass: [TRBoxView class]]) ((TRBoxView *)p->view).node.containerQueryParent = cq;
  NSSize s = [self bounds].size;
  CGFloat pos = 0, thick = [self dividerThickness];
  BOOL mirror = [self tr_mirrorsPanes];
  _applying = YES;
  for (NSUInteger i = 0; i < n; i++)
    {
      TRSplitPane *p = shown[i];
      CGFloat sz = MAX(0, round(p->size));   /* never negative (gnustep-trellis #3) */
      if (i == n - 1) sz = MAX(0, [self length] - pos);   /* absorb rounding */
      NSRect f = _direction == TRSplitDirectionRow ? NSMakeRect(mirror ? s.width - pos - sz : pos, 0, sz, s.height)
                                                   : NSMakeRect(0, pos, s.width, sz);
      if (!NSEqualRects([p->view frame], f)) [p->view setFrame: f];
      else if ([p->view isKindOfClass: [TRBoxView class]] && !_syncing
               && !((TRBoxView *)p->view).node.subtreeUnchangedInLastLayout)
        /* Same frame, but resolving its container queries above (against
           the container outside the split) changed its layout: apply it.
           Nothing changed (the usual resize step): nothing to do. */
        [(TRBoxView *)p->view layoutTrellis];
      pos += sz + thick;
    }
  _applying = NO;
  [self setNeedsDisplay: YES];
  /* A pane that came or went: the parent box remeasures the split and
     rebuilds the key-view loop, as for -setHidden:forPane:. */
  if (came)
    {
      NSView *outer = [self superview];
      if ([outer isKindOfClass: [TRBoxView class]]) [(TRBoxView *)outer invalidateSubview: self];
    }
}

/* Reads the sizes back from the pane frames (after AppKit moved a divider). */
- (void)syncSizesFromFrames
{
  for (TRSplitPane *p in [self shown])
    {
      NSRect f = [p->view frame];
      p->size = _direction == TRSplitDirectionRow ? NSWidth(f) : NSHeight(f);
    }
}

/* Saves the pane sizes: called only for sizes the user or the app chose
   (a drag, the keyboard, -setDividerPositions:). */
- (void)save
{
  if (![_autosave length]) return;
  NSMutableArray *a = [NSMutableArray array];
  for (TRSplitPane *p in _panes) [a addObject: @(round(p->size))];
  [[NSUserDefaults standardUserDefaults] setObject: a forKey:
    [@"TRSplitView Panes " stringByAppendingString: _autosave]];
}

- (NSArray<NSNumber *> *)dividerPositions
{
  NSMutableArray *a = [NSMutableArray array];
  NSArray<TRSplitPane *> *shown = [self shown];
  CGFloat pos = 0, thick = [self dividerThickness];
  for (NSUInteger i = 0; i + 1 < [shown count]; i++)
    {
      pos += shown[i]->size;
      [a addObject: @(round(pos))];
      pos += thick;
    }
  return a;
}

- (void)setDividerPositions:(NSArray<NSNumber *> *)positions
{
  NSArray<TRSplitPane *> *shown = [self shown];
  NSUInteger n = [shown count];
  if (n < 2) return;
  if (!_sized && [self length] > 0) [self assignInitialSizes];
  CGFloat thick = [self dividerThickness], start = 0, length = [self length];
  for (NSUInteger i = 0; i + 1 < n && i < [positions count]; i++)
    {
      /* No further than leaves the panes after it their minimums: End
         asks for "as far as it goes", and a pane taken past that was
         squeezed back below where it started. */
      CGFloat rest = 0;
      for (NSUInteger j = i + 1; j < n; j++) rest += shown[j]->min;
      CGFloat want = MIN([positions[i] doubleValue] - start, length - start - (n - 1 - i) * thick - rest);
      shown[i]->size = TRClampPane(shown[i], MAX(0, want));
      start += shown[i]->size + thick;
    }
  /* The last pane takes the rest, within its limits (applySizes fits). */
  CGFloat used = 0;
  for (NSUInteger i = 0; i + 1 < n; i++) used += shown[i]->size;
  shown[n - 1]->size = MAX(0, [self available] - used);
  _sized = YES;
  [self applySizes];
  [self save];
}

/* NSSplitView's own call goes through the same clamping and saving. */
- (void)setPosition:(CGFloat)position ofDividerAtIndex:(NSInteger)index
{
  NSMutableArray *a = [[self dividerPositions] mutableCopy];
  if (index < 0 || index >= (NSInteger)[a count]) return;
  a[index] = @(position);
  [self setDividerPositions: a];
}

- (NSString *)paneSizesAutosaveName { return _autosave; }
- (void)setAutosave:(NSString *)name { [self setPaneSizesAutosaveName: name]; }

- (void)setPaneSizesAutosaveName:(NSString *)name
{
  _autosave = [name copy];
  _sized = NO;
  [self applySizes];
}

/* ---- NSSplitView ---- */

/* Cocoa's -setFrame: calls -setFrameSize:; GNUstep's doesn't. Apply the
   pane sizes once either way. */
- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  if (!_inSetFrame) [self applySizes];
}

- (void)setFrame:(NSRect)frame
{
  BOOL outer = !_inSetFrame;
  _inSetFrame = YES;
  [super setFrame: frame];
  if (!outer) return;
  _inSetFrame = NO;
  [self applySizes];
}


- (void)splitView:(NSSplitView *)sender resizeSubviewsWithOldSize:(NSSize)oldSize
{
  [self applySizes];
}

- (void)splitView:(NSSplitView *)sender constrainMinCoordinate:(CGFloat *)min
    maxCoordinate:(CGFloat *)max ofSubviewAt:(NSInteger)offset
{
  CGFloat lo = [self splitView: sender constrainMinCoordinate: *min ofSubviewAt: offset];
  CGFloat hi = [self splitView: sender constrainMaxCoordinate: *max ofSubviewAt: offset];
  if (lo > *min) *min = lo;
  if (hi < *max) *max = hi;
}

/* The leading edge of pane i and the trailing edge of pane i + 1. */
- (void)edgesAround:(NSInteger)i start:(CGFloat *)start end:(CGFloat *)end
{
  NSArray<TRSplitPane *> *shown = [self shown];
  NSRect a = [shown[i]->view frame], b = [shown[i + 1]->view frame];
  BOOL row = (_direction == TRSplitDirectionRow);
  *start = row ? NSMinX(a) : NSMinY(a);
  *end = row ? NSMaxX(b) : NSMaxY(b);
}

- (CGFloat)splitView:(NSSplitView *)sender constrainMinCoordinate:(CGFloat)proposed
         ofSubviewAt:(NSInteger)i
{
  NSArray<TRSplitPane *> *shown = [self shown];
  if (i < 0 || i + 1 >= (NSInteger)[shown count]) return proposed;
  CGFloat start, end, thick = [self dividerThickness];
  [self edgesAround: i start: &start end: &end];
  CGFloat lo = start + shown[i]->min;
  if (shown[i + 1]->max < CGFLOAT_MAX) lo = MAX(lo, end - shown[i + 1]->max - thick);
  return MAX(proposed, lo);
}

- (CGFloat)splitView:(NSSplitView *)sender constrainMaxCoordinate:(CGFloat)proposed
         ofSubviewAt:(NSInteger)i
{
  NSArray<TRSplitPane *> *shown = [self shown];
  if (i < 0 || i + 1 >= (NSInteger)[shown count]) return proposed;
  CGFloat start, end, thick = [self dividerThickness];
  [self edgesAround: i start: &start end: &end];
  CGFloat hi = end - shown[i + 1]->min - thick;
  if (shown[i]->max < CGFLOAT_MAX) hi = MIN(hi, start + shown[i]->max);
  return MIN(proposed, hi);
}

- (CGFloat)splitView:(NSSplitView *)sender constrainSplitPosition:(CGFloat)proposed
         ofSubviewAt:(NSInteger)i
{
  CGFloat lo = [self splitView: sender constrainMinCoordinate: proposed ofSubviewAt: i];
  return [self splitView: sender constrainMaxCoordinate: lo ofSubviewAt: i];
}

- (BOOL)splitView:(NSSplitView *)sender canCollapseSubview:(NSView *)subview
{
  return NO;
}

- (void)splitViewDidResizeSubviews:(NSNotification *)note
{
  if (!_applying && _tracking) [self syncSizesFromFrames];
}

#ifdef GNUSTEP
/* A thin divider is 1pt to grab on GNUstep (AppKit grabs it from a wider
   band than it draws), and GNUstep's -mouseDown: drops a click inside the
   first pane's frame, so a wider band can't go through it: the band is
   3pt either side, -hitTest: hands it to the split, and the split drags
   the divider itself (gnustep-trellis; from Mail under Adwaita). */
static const CGFloat TRSplitGrab = 3;

- (NSInteger)tr_dividerAtPoint:(NSPoint)p
{
  NSInteger n = (NSInteger)[[self shown] count] - 1;
  BOOL row = (_direction == TRSplitDirectionRow);
  CGFloat grab = [self dividerThickness] < 2 * TRSplitGrab ? TRSplitGrab : 0;
  NSInteger best = -1;
  CGFloat bestDist = CGFLOAT_MAX;
  for (NSInteger i = 0; i < n; i++)
    {
      NSRect r = NSInsetRect([self rectOfDivider: i], row ? -grab : 0, row ? 0 : -grab);
      if (!NSPointInRect(p, r)) continue;
      CGFloat d = row ? fabs(p.x - NSMidX(r)) : fabs(p.y - NSMidY(r));
      if (d < bestDist) { bestDist = d; best = i; }
    }
  return best;
}

/* divider="pane": libs-gui draws the wide divider as a strip with the
   theme's dimple (a dot in the default theme, none under Adwaita), and
   nothing says it drags (cardtable). A short rounded grip along the
   divider, in the pack's muted colour, stronger while it's dragged.
   macOS draws its own pane splitter. */
static NSColor *TRSplitGripColor(void)
{
  NSString *c = [TRRolePack themeTokensForActiveTheme][@"--tr-muted"] ?: [TRMarkupDocument builtinCustomProperties][@"--tr-muted"];
  return (c ? TRColorFromCSS(c) : nil) ?: [NSColor disabledControlTextColor];
}

/* The split's own declarations, at load and whenever they change. The
   colours are read as they're drawn, so they follow light and dark.
   GNUstep only so far: on macOS nothing reads them. */
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)decls
{
  NSString *line = decls[@"-tr-divider-color"], *active = decls[@"-tr-divider-active-color"];
  if ((line == _lineCSS || [line isEqualToString: _lineCSS]) && (active == _activeCSS || [active isEqualToString: _activeCSS])) return;
  _lineCSS = [line copy];
  _activeCSS = [active copy];
  [self setNeedsDisplay: YES];
}

/* Whether a pane beside this divider draws a border on the edge facing
   it: a side pane's kind in the built-in packs does (the sidebar's
   border-right, the inspector's border-left, the bottom panel's
   border-top), and the thin divider drew a second line beside it. */
- (BOOL)tr_paneBordersDivider:(NSRect)rect
{
  BOOL vertical = [self isVertical];
  for (NSView *v in [self subviews])
    {
      if (![v isKindOfClass: [TRBoxView class]] || [v isHidden]) continue;
      TRNode *n = [(TRBoxView *)v node];
      NSRect f = [v frame];
      if (vertical)
        {
          if (fabs(NSMaxX(f) - NSMinX(rect)) < 0.5 && [n layoutBorderForEdge: TREdgeRight] > 0) return YES;
          if (fabs(NSMinX(f) - NSMaxX(rect)) < 0.5 && [n layoutBorderForEdge: TREdgeLeft] > 0) return YES;
        }
      else
        {
          /* Stacked panes: the edge toward the divider depends on the
             split's flip (rects are in its own coordinates). */
          BOOL flipped = [self isFlipped];
          TREdge beforeEdge = flipped ? TREdgeBottom : TREdgeTop, afterEdge = flipped ? TREdgeTop : TREdgeBottom;
          if (fabs(NSMaxY(f) - NSMinY(rect)) < 0.5 && [n layoutBorderForEdge: beforeEdge] > 0) return YES;
          if (fabs(NSMinY(f) - NSMaxY(rect)) < 0.5 && [n layoutBorderForEdge: afterEdge] > 0) return YES;
        }
    }
  return NO;
}

- (void)drawDividerInRect:(NSRect)rect
{
  /* A thin divider is the line between two panes. Where a pane already
     draws its border on that edge (a pack's side pane), that border is
     the line: the divider adds none, or the seam showed two lines in two
     greys (GTK and AppKit draw one). */
  if ([self dividerStyle] == NSSplitViewDividerStyleThin && [self tr_paneBordersDivider: rect])
    return;
#ifdef GNUSTEP
  NSColor *line = _lineCSS ? TRColorFromCSS(_lineCSS) : nil;
  if (line != nil && [self dividerStyle] != NSSplitViewDividerStylePaneSplitter)
    {
      [line set];
      NSRectFillUsingOperation(rect, NSCompositeSourceOver);
      return;
    }
#else
  NSColor *line = nil;
#endif
  /* NSSplitView draws only its dimple image here (the default theme's
     dot, nothing under Adwaita): a pane divider shows the grip instead. */
  if ([self dividerStyle] != NSSplitViewDividerStylePaneSplitter)
    {
      [super drawDividerInRect: rect];
      return;
    }
  BOOL row = (_direction == TRSplitDirectionRow);
  CGFloat along = row ? NSHeight(rect) : NSWidth(rect);
  CGFloat across = row ? NSWidth(rect) : NSHeight(rect);
  CGFloat len = MIN((CGFloat)36, along - 8), thick = MIN((CGFloat)3, across - 2);
  if (len < 12 || thick < 1) return;
  NSRect g = row ? NSMakeRect(NSMidX(rect) - thick / 2, NSMidY(rect) - len / 2, thick, len)
                 : NSMakeRect(NSMidX(rect) - len / 2, NSMidY(rect) - thick / 2, len, thick);
  g = [self centerScanRect: g];
  [line ?: [TRSplitGripColor() colorWithAlphaComponent: _gripDragging ? 0.9 : 0.55] set];
  [[NSBezierPath bezierPathWithRoundedRect: g xRadius: thick / 2 yRadius: thick / 2] fill];
}

- (NSView *)hitTest:(NSPoint)point
{
  if (!_disabled && ![self isHidden] && NSPointInRect(point, [self frame]))
    {
      NSPoint p = [self convertPoint: point fromView: [self superview]];
      if ([self tr_dividerAtPoint: p] >= 0) return self;
    }
  return [super hitTest: point];
}

- (void)resetCursorRects
{
  NSInteger n = (NSInteger)[[self shown] count] - 1;
  BOOL row = (_direction == TRSplitDirectionRow);
  CGFloat grab = [self dividerThickness] < 2 * TRSplitGrab ? TRSplitGrab : 0;
  NSCursor *c = row ? [NSCursor resizeLeftRightCursor] : [NSCursor resizeUpDownCursor];
  for (NSInteger i = 0; i < n && !_disabled; i++)
    [self addCursorRect: NSInsetRect([self rectOfDivider: i], row ? -grab : 0, row ? 0 : -grab) cursor: c];
}

/* Drags divider k until the button comes up, through -setDividerPositions:
   (the panes' limits, saving), as the keyboard moves one. */
- (void)tr_dragDivider:(NSInteger)k from:(NSEvent *)down
{
  BOOL row = (_direction == TRSplitDirectionRow);
  NSPoint p = [self convertPoint: [down locationInWindow] fromView: nil];
  NSRect r = [self rectOfDivider: k];
  (void)r;
  NSArray *start = [self dividerPositions];
  if (k >= (NSInteger)[start count]) return;
  CGFloat offset = (row ? [self tr_readingX: p.x] : p.y) - [start[k] doubleValue];
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                      untilDate: [NSDate distantFuture]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (e == nil) break;
      /* Only the newest position counts: a relayout can take longer than
         the pointer's next move, and replaying every queued drag left the
         divider crawling after the mouse, its button-up last in line
         (Mail, Dan chat #8260). */
      while ([e type] != NSLeftMouseUp)
        {
          NSEvent *next = [NSApp nextEventMatchingMask: NSLeftMouseDraggedMask | NSLeftMouseUpMask
                                             untilDate: [NSDate distantPast]
                                                inMode: NSEventTrackingRunLoopMode dequeue: YES];
          if (next == nil) break;
          e = next;
        }
      NSPoint q = [self convertPoint: [e locationInWindow] fromView: nil];
      NSMutableArray *a = [[self dividerPositions] mutableCopy];
      if (k < (NSInteger)[a count])
        {
          a[k] = @((row ? [self tr_readingX: q.x] : q.y) - offset);
          [self setDividerPositions: a];
          [self displayIfNeeded];
        }
      if ([e type] == NSLeftMouseUp) break;
    }
}
#endif

- (void)mouseDown:(NSEvent *)event
{
  if (_disabled) return;
#ifdef GNUSTEP
  NSInteger k = [self tr_dividerAtPoint: [self convertPoint: [event locationInWindow] fromView: nil]];
  if (k >= 0)
    {
      _gripDragging = YES;
      _dragDivider = k;
      if ([self dividerStyle] == NSSplitViewDividerStylePaneSplitter || _activeCSS) [self setNeedsDisplay: YES];
      if (_activeCSS) [self displayIfNeeded];   /* from the press, not the first move */
      [self tr_dragDivider: k from: event];
      _gripDragging = NO;
      if ([self dividerStyle] == NSSplitViewDividerStylePaneSplitter || _activeCSS) [self setNeedsDisplay: YES];
      [[self window] invalidateCursorRectsForView: self];
      if (_action && _target)
        [NSApp sendAction: _action to: _target from: self];
      return;
    }
#endif
  /* NSSplitView tracks the drag inside -mouseDown: on both platforms. */
  _tracking = YES;
  [super mouseDown: event];
  _tracking = NO;
  [self syncSizesFromFrames];
  _sized = YES;
  [self applySizes];   /* whole points, and the limits, whatever AppKit did */
  [self save];
  if (_action && _target)
    [NSApp sendAction: _action to: _target from: self];
}

/* ---- Trellis ---- */

/* The split itself is a Tab stop after its first pane (the WAI-ARIA
   window splitter): arrow keys move a divider. */
- (NSArray<NSView *> *)trellisKeyViewSubtrees
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRSplitPane *p in [self shown])
    {
      [a addObject: p->view];
      if ([a count] == 1 && [[self shown] count] > 1) [a addObject: self];
    }
  return a;
}

/* ---- Keyboard ---- */

- (BOOL)isEnabled { return !_disabled; }
- (void)setEnabled:(BOOL)enabled
{
  _disabled = !enabled;
  if (_disabled && [[self window] firstResponder] == self) [[self window] selectNextKeyView: self];
  [self setNeedsDisplay: YES];
}

- (BOOL)acceptsFirstResponder
{
  if (_disabled || [[self shown] count] < 2) return NO;
#ifdef GNUSTEP
  /* A Tab stop, but a click doesn't focus it, as on macOS: GNUstep's
     window makes the clicked view first responder, and a split that
     kept the focus after a divider drag took Home, End and the arrows
     meant for the content around it (Workforce, workforce-winqa). */
  NSEvent *e = [NSApp currentEvent];
  NSEventType t = [e type];
  if (t == NSEventTypeLeftMouseDown || t == NSEventTypeRightMouseDown || t == NSEventTypeOtherMouseDown)
    return NO;
  return YES;
#else
  /* Like buttons: a Tab stop only with full keyboard access on. */
  return [NSApp isFullKeyboardAccessEnabled];
#endif
}

- (BOOL)becomeFirstResponder
{
  NSEventType t = [[NSApp currentEvent] type];
  _byKey = t == NSEventTypeKeyDown;
  [self setNeedsDisplay: YES];
  return YES;
}
- (BOOL)resignFirstResponder { _byKey = NO; [self setNeedsDisplay: YES]; return YES; }

- (NSRect)rectOfDivider:(NSInteger)i
{
  NSArray<TRSplitPane *> *shown = [self shown];
  if (i < 0 || i + 1 >= (NSInteger)[shown count]) return NSZeroRect;
  NSRect f = [shown[i]->view frame], b = [self bounds];
  CGFloat t = [self dividerThickness];
  if ([self tr_mirrorsPanes]) return NSMakeRect(NSMinX(f) - t, 0, t, NSHeight(b));
  return _direction == TRSplitDirectionRow ? NSMakeRect(NSMaxX(f), 0, t, NSHeight(b))
                                           : NSMakeRect(0, NSMaxY(f), NSWidth(b), t);
}

- (void)drawRect:(NSRect)dirty
{
  /* gnustep-gui draws each divider after its subview's right edge. */
  if ([self tr_mirrorsPanes])
    for (NSInteger i = 0; i + 1 < (NSInteger)[[self shown] count]; i++)
      [self drawDividerInRect: [self rectOfDivider: i]];
  else
    [super drawRect: dirty];
  NSColor *active = nil;
#ifdef GNUSTEP
  if (_activeCSS) active = TRColorFromCSS(_activeCSS);
#endif
  BOOL dragged = _gripDragging && active != nil;
  /* -tr-divider-active-color is for whoever works from the keyboard, as
     CSS's :focus-visible: a window that opens with the split as its first
     key view shows no bar (Workforce). Without it, as it always was. */
  if (!dragged && ([[self window] firstResponder] != self || (active != nil && !_byKey))) return;
  NSInteger n = (NSInteger)[[self shown] count] - 1;
  if (n <= 0) return;
  if (_keyDivider >= n) _keyDivider = n - 1;
  /* The focused divider, or the one being dragged: a 3pt band in the
     selection colour, or -tr-divider-active-color. */
  NSRect r = NSInsetRect([self rectOfDivider: dragged ? _dragDivider : _keyDivider],
                         _direction == TRSplitDirectionRow ? -1 : 0,
                         _direction == TRSplitDirectionRow ? 0 : -1);
  [active ?: [NSColor keyboardFocusIndicatorColor] set];
  NSRectFill(r);
}

/* Moves the keyboard's divider to `pos` (clamped), saves, tells target. */
- (void)moveKeyDividerTo:(CGFloat)pos
{
  NSMutableArray *a = [[self dividerPositions] mutableCopy];
  if (_keyDivider < 0 || _keyDivider >= (NSInteger)[a count]) return;
  a[_keyDivider] = @(pos);
  [self setDividerPositions: a];
  [self setNeedsDisplay: YES];
  if (_action && _target) [NSApp sendAction: _action to: _target from: self];
}

- (void)keyDown:(NSEvent *)event
{
  /* Only when the split has the focus: a key a pane's view doesn't
     handle comes up the responder chain through here, and Home in a
     read-only transcript moved the divider (Workforce, workforce-winqa). */
  if (_disabled || [[self window] firstResponder] != self) { [super keyDown: event]; return; }
  NSString *chars = [event charactersIgnoringModifiers];
  if (!_byKey) { _byKey = YES; if (_activeCSS) [self setNeedsDisplay: YES]; }
  NSArray *pos = [self dividerPositions];
  NSInteger n = (NSInteger)[pos count];
  if ([chars length] != 1 || n == 0) { [super keyDown: event]; return; }
  if (_keyDivider >= n) _keyDivider = n - 1;
  unichar c = [chars characterAtIndex: 0];
  BOOL row = (_direction == TRSplitDirectionRow);
  CGFloat step = ([event modifierFlags] & NSEventModifierFlagOption) ? 1 : 10;
  CGFloat at = [pos[_keyDivider] doubleValue];
  /* Mirrored, the arrows still move the divider the way they point. */
  if ([self tr_mirrorsPanes] && (c == NSLeftArrowFunctionKey || c == NSRightArrowFunctionKey))
    c = (c == NSLeftArrowFunctionKey) ? NSRightArrowFunctionKey : NSLeftArrowFunctionKey;
  if ((row && c == NSLeftArrowFunctionKey) || (!row && c == NSUpArrowFunctionKey))
    [self moveKeyDividerTo: at - step];
  else if ((row && c == NSRightArrowFunctionKey) || (!row && c == NSDownArrowFunctionKey))
    [self moveKeyDividerTo: at + step];
  else if (c == NSHomeFunctionKey)
    [self moveKeyDividerTo: 0];
  else if (c == NSEndFunctionKey)
    [self moveKeyDividerTo: CGFLOAT_MAX / 4];
  else if (c == '[' || c == ']')
    {
      _keyDivider = (_keyDivider + (c == ']' ? 1 : n - 1)) % n;
      [self setNeedsDisplay: YES];
    }
  else
    [super keyDown: event];
}

static NSSize TRPaneNaturalSize(NSView *v, CGFloat width)
{
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *b = (TRBoxView *)v;
      if (width >= CGFLOAT_MAX / 2)
        {
          [b tr_layoutInSize: TRSizeMake(NAN, NAN) direction: [b inheritedLayoutDirection]];
          TRRect f = b.node.layoutFrame;
          NSSize s = NSMakeSize(f.width, f.height);
          [b layoutTrellis];   /* back to its real size */
          return s;
        }
      return NSMakeSize(width, [b heightForWidth: width]);
    }
  if ([v conformsToProtocol: @protocol(TRSizeForWidth)])
    return [(id<TRSizeForWidth>)v trellisSizeForWidth: width];
  BOOL definite = width < CGFLOAT_MAX / 2;
  TRSize s = TRMeasureView(v, TRSizeMake(definite ? width : NAN, NAN),
                           definite ? TRMeasureModeExactly : TRMeasureModeUndefined, TRMeasureModeUndefined);
  return NSMakeSize(definite ? width : s.width, s.height);
}

/* What the split needs inside its parent box: along the split, the panes'
   starting (or minimum, or natural) sizes and the dividers; across it,
   the tallest (widest) pane. */
- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  NSArray<TRSplitPane *> *shown = [self shown];
  NSUInteger n = [shown count];
  CGFloat thick = n > 1 ? [self dividerThickness] * (n - 1) : 0;
  BOOL row = (_direction == TRSplitDirectionRow);
  CGFloat along = thick, across = 0;
  for (TRSplitPane *p in shown)
    {
      CGFloat sz = !isnan(p->initial) ? p->initial : p->min;
      if (row)
        {
          NSSize nat = TRPaneNaturalSize(p->view, sz > 0 ? sz : CGFLOAT_MAX);
          if (sz <= 0) sz = nat.width;
          along += sz;
          across = MAX(across, nat.height);
        }
      else
        {
          NSSize nat = TRPaneNaturalSize(p->view, width);
          if (sz <= 0) sz = nat.height;
          along += sz;
          across = MAX(across, width < CGFLOAT_MAX / 2 ? width : nat.width);
        }
    }
  return row ? NSMakeSize(width < CGFLOAT_MAX / 2 ? width : along, across)
             : NSMakeSize(across, along);
}


/* ---- A folded pane shown over the content ---- */

NSString *const TRSplitViewFoldDidChangeNotification = @"TRSplitViewFoldDidChangeNotification";

- (NSView *)foldedPane
{
  for (TRSplitPane *p in _panes)
    if (p->folded && !p->userHidden) return p->view ?: p->parked;
  return nil;
}

- (BOOL)isFoldedPaneShown { return _overlay != nil && [_overlay isVisible]; }

- (BOOL)foldedPaneIsAtEnd
{
  NSView *v = [self foldedPane];
  TRSplitPane *p = v ? [self infoForPane: v] : nil;
  return p != nil && p == [_panes lastObject] && [_panes count] > 1;
}

- (void)toggleFoldedPane:(id)sender
{
  (void)sender;
  if ([self isFoldedPaneShown]) [self hideFoldedPane]; else [self showFoldedPane];
}

- (void)tr_overlayBack:(id)sender { (void)sender; [self hideFoldedPane]; }

- (void)showFoldedPane
{
  NSView *pane = [self foldedPane];
  NSWindow *w = [self window];
  if (pane == nil || w == nil || [self isFoldedPaneShown]) return;
  TRSplitPane *p = [self infoForPane: pane];
  BOOL atEnd = (p == [_panes lastObject] && [_panes count] > 1);
  BOOL row = (_direction == TRSplitDirectionRow);
  /* Its own size, or (an inspector wider than most of the split) the
     whole split, instead of the content, with a back button. */
  /* In points, the split's own; the overlay's frame in its units
     (device pixels at a GNUstep scale factor). */
  NSRect sr = [self bounds];
  CGFloat want = TRPaneWant(p);
  CGFloat full = row ? NSWidth(sr) : NSHeight(sr);
  BOOL instead = atEnd && (want <= 0 || want > full * 0.75);
  CGFloat len = instead ? full : MIN(want > 0 ? want : full * 0.8, full);
  NSRect r = sr;
  if (row) { r.size.width = len; if (atEnd != [self tr_mirrorsPanes]) r.origin.x = NSMaxX(sr) - len; }
  else
    {
      r.size.height = len;
      /* The first pane at the top on screen, the last at the bottom,
         whichever way the split flips. */
      if (atEnd == [self isFlipped]) r.origin.y = NSMaxY(sr) - len;
    }
  NSRect screen = TRViewRectOnScreen(self, r);
  NSSize contentSize = r.size;

  TRBoxView *content = [TRBoxView boxWithStyle: @"flex-direction: column; align-items: stretch"];
  if (atEnd)
    {
      /* The way back to the content (AdwNavigationSplitView's back
         button). */
      TRBoxView *bar = [TRBoxView boxWithStyle: @"flex-direction: row; align-items: center; padding: 4px"];
      NSButton *back = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 24, 24)];
      [back setBordered: NO];
      [back setTitle: @""];
      NSImage *img = TRIconImage(@"back", 16, [self tr_isRightToLeft]);
      if (img) [back setImage: img];
      [back setImagePosition: NSImageOnly];
      [back setTarget: self];
      [back setAction: @selector(tr_overlayBack:)];
      [back setIdentifier: @"tr-fold-back"];
      [back tr_setAccessibilityLabel: @"Back"];
      [bar addSubview: back style: @"width: 24px; height: 24px"];
      [content addSubview: bar];
    }
  _overlaid = p;
  [content addSubview: pane style: @"flex-grow: 1; align-self: stretch"];
  if (_overlay == nil)
    {
      _overlay = [[TRFoldPanel alloc] initWithContentRect: NSMakeRect(0, 0, NSWidth(screen), NSHeight(screen))
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [_overlay setReleasedWhenClosed: NO];
      [_overlay setHasShadow: YES];
      [_overlay setHidesOnDeactivate: NO];
      ((TRFoldPanel *)_overlay)->split = self;
      [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_parentBecameKey:)
                                                   name: NSWindowDidBecomeKeyNotification object: w];
      [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_navActivated:)
                                                   name: @"TRNavItemDidActivateNotification" object: nil];
    }
  [self tr_stopFoldSlide];
  /* Side by side, it slides in from its edge inside the overlay (libadwaita's
     overlay sidebar, WinUI's NavigationView pane), 200 ms ease-out; under
     reduced motion it's just there. */
  _slideTime = TRMotionTime(@"--tr-motion", 0.2);
  BOOL slide = row && _slideTime > 0 && ![TRBoxView reducesMotion];
  NSView *holder = content;
  if (slide)
    {
      holder = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, contentSize.width, contentSize.height)];
      [holder addSubview: content];
    }
  [_overlay setContentView: holder];
  [_overlay setFrame: screen display: NO];
  [content setFrame: NSMakeRect(0, 0, contentSize.width, contentSize.height)];
  [content layoutTrellis];
  if (slide)
    {
      BOOL fromRight = (atEnd != [self tr_mirrorsPanes]);
      _slideView = content;
      _slideFrom = fromRight ? contentSize.width : -contentSize.width;
      _slideStart = TRAnimationClock();
      [content setFrameOrigin: NSMakePoint(_slideFrom, 0)];
      _slideTimer = [NSTimer timerWithTimeInterval: 1.0 / 60 target: self selector: @selector(tr_stepFoldSlide)
                                          userInfo: nil repeats: YES];
      [[NSRunLoop currentRunLoop] addTimer: _slideTimer forMode: NSDefaultRunLoopMode];
      [[NSRunLoop currentRunLoop] addTimer: _slideTimer forMode: NSModalPanelRunLoopMode];
    }
  NSView *sup = [self superview];
  if ([sup isKindOfClass: [TRBoxView class]] && _dim == nil)
    {
      TRFoldDim *dim = [[TRFoldDim alloc] initWithFrame: [self frame]];
      dim->split = self;
      NSRect f = [self frame];
      CGFloat top = [sup isFlipped] ? NSMinY(f) : NSHeight([sup bounds]) - NSMaxY(f);
      [(TRBoxView *)sup addSubview: dim style: [NSString stringWithFormat:
        @"position: absolute; left: %gpx; top: %gpx; width: %gpx; height: %gpx", NSMinX(f), top, NSWidth(f), NSHeight(f)]];
      [(TRBoxView *)sup layoutTrellis];
      _dim = dim;
    }
  [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_parentBecameKey:)
                                               name: NSWindowDidResizeNotification object: w];
  if (![_overlay parentWindow]) [w addChildWindow: _overlay ordered: NSWindowAbove];
  [_overlay makeKeyAndOrderFront: nil];
  [[NSNotificationCenter defaultCenter] postNotificationName: TRSplitViewFoldDidChangeNotification object: self];
}

/* One frame of the slide-in, at the animation clock (tests step it). */
- (void)tr_stepFoldSlide
{
  NSView *v = _slideView;
  if (v == nil) { [self tr_stopFoldSlide]; return; }
  double t = (TRAnimationClock() - _slideStart) / _slideTime;
  if (t >= 1 || t < 0) { [v setFrameOrigin: NSZeroPoint]; [[v superview] setNeedsDisplay: YES]; [self tr_stopFoldSlide]; return; }
  double k = 1 - pow(1 - t, 3);
  [v setFrameOrigin: NSMakePoint(round(_slideFrom * (1 - k)), 0)];
  [[v superview] setNeedsDisplay: YES];
}

- (BOOL)tr_isSlidingFoldedPane { return _slideTimer != nil; }

- (void)tr_stopFoldSlide
{
  [_slideTimer invalidate];
  _slideTimer = nil;
  if (_slideView) [_slideView setFrameOrigin: NSZeroPoint];
  _slideView = nil;
}

- (void)hideFoldedPane
{
  if (_overlay == nil) return;
  [self tr_stopFoldSlide];
  TRSplitPane *p = _overlaid;
  _overlaid = nil;
  NSWindow *parent = [_overlay parentWindow];
  if (parent) [parent removeChildWindow: _overlay];
  [_overlay orderOut: nil];
  /* The pane goes back to being parked: the split puts it in when
     there's room. */
  NSView *pane = p ? (p->view ?: p->parked) : nil;
  if (pane && [pane superview] != self)
    {
      [pane removeFromSuperview];
      if (p->hidden) p->parked = pane;
    }
  [_overlay setContentView: nil];
  [_dim removeFromSuperview];
  _dim = nil;
  [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowDidBecomeKeyNotification object: nil];
  [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowDidResizeNotification object: nil];
  [[NSNotificationCenter defaultCenter] removeObserver: self name: @"TRNavItemDidActivateNotification" object: nil];
  _overlay = nil;
  [parent makeKeyWindow];
  [[NSNotificationCenter defaultCenter] postNotificationName: TRSplitViewFoldDidChangeNotification object: self];
}

/* The user went back to the window: the overlay goes, as a popover does. */
- (void)tr_parentBecameKey:(NSNotification *)n
{
  (void)n;
  if ([self isFoldedPaneShown]) [self hideFoldedPane];
}

/* A place picked in an overlaid sidebar: it has done its job. */
- (void)tr_navActivated:(NSNotification *)n
{
  NSView *row = [n object];
  NSView *pane = _overlaid ? (_overlaid->view ?: _overlaid->parked) : nil;
  if (pane && [row isKindOfClass: [NSView class]] && [row isDescendantOf: pane])
    [self performSelector: @selector(hideFoldedPane) withObject: nil afterDelay: 0];
}

@end

/* <fold-button split="id">: shown only while that split has a pane
   folded away; a click shows it over the content (or puts it back). */
@implementation TRFoldButton
{
  __weak TRSplitView *_split;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]))
    {
      [self setBordered: NO];
      [self setTitle: @""];
      [self setImagePosition: NSImageOnly];
      [self setTarget: self];
      [self setAction: @selector(tr_toggle:)];
      [[self cell] setHighlightsBy: NSNoCellMask];
    }
  return self;
}

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver: self]; }

- (TRSplitView *)split
{
  TRSplitView *sv = _split;
  if (sv == nil && [_splitIdentifier length] && [self window])
    {
      NSView *top = [[self window] contentView];
      NSView *found = [TRLoader viewWithIdentifier: _splitIdentifier inView: top];
      if ([found isKindOfClass: [TRSplitView class]])
        {
          sv = (TRSplitView *)found;
          _split = sv;
          [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_foldChanged:)
                                                       name: TRSplitViewFoldDidChangeNotification object: sv];
        }
    }
  return sv;
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self tr_sync];
}

- (void)tr_foldChanged:(NSNotification *)n { (void)n; [self tr_sync]; }

- (void)tr_sync
{
  TRSplitView *sv = [self split];
  BOOL show = sv != nil && [sv foldedPane] != nil;
  if (show)
    {
      BOOL atEnd = [sv foldedPaneIsAtEnd];
      NSImage *img = TRIconImage(@"sidebar-show", 16, atEnd != [sv tr_isRightToLeft]);
      if (img) [self setImage: img];
      if ([[self tr_accessibilityLabel] length] == 0 || [[self tr_accessibilityLabel] hasPrefix: @"Show "])
        [self tr_setAccessibilityLabel: atEnd ? @"Show details" : @"Show sidebar"];
    }
  NSView *sup = [self superview];
  if ([sup isKindOfClass: [TRBoxView class]])
    {
      if ([(TRBoxView *)sup isSubviewHidden: self] == show) [(TRBoxView *)sup setHidden: !show forSubview: self];
    }
  else if ([self isHidden] == show) [self setHidden: !show];
}

- (void)tr_toggle:(id)sender { [[self split] toggleFoldedPane: sender]; }
@end

