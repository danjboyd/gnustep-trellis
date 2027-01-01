/* TRNode+Internal.h - engine-private state of TRNode.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRNode.h"
#import "TRStyle+Internal.h"

#define TR_CACHE_SIZE 16

typedef struct {
  TRFloat aw, ah;
  TRMeasureMode wm, hm;
  TRFloat ow, oh;
  TRDirection dir;
  BOOL indefH;                   /* the node's _pctIndefH at the time */
  TRSize result;
} TRCacheEntry;

@interface TRNode ()
{
@public
  TRStyle *_style;
  NSMutableArray<TRNode *> *_children;
  __weak TRNode *_parent;
  __weak TRNode *_cqParent;      /* containerQueryParent */
  TRMeasureBlock _measure;
  BOOL _roundsAsBox;
  TRBaselineBlock _baselineFn;
  BOOL _dirty;
  BOOL _rolePart;                /* a view of a role's own template, not one the app added (TRRoles.m) */
  BOOL _hidden;                  /* like display: none, independent of the style */
  /* Set by a flex parent: this node's height is not definite (css-flexbox
     9.8), so its children's percentage heights act as auto even when it
     is laid out at an exact height. */
  BOOL _pctIndefH;
  /* The node -layoutWithAvailableSize: was called on: a containing block
     for abspos descendants even when it is position: static. */
  BOOL _isLayoutRoot;

  /* Results. _rawFrame is unrounded; _frame is what clients see. */
  TRRect _rawFrame;
  TRRect _frame;
  TRFloat _lpad[4], _lborder[4], _lmargin[4];
  TRDirection _ldir;
  TRSize _contentSize;
  id _subgrid;                    /* a grid's tracks for this subgrid in it (TRGrid.m) */
  id _anchorBox;                  /* where an anchored box's layout put it (TRAnchor.m) */
  BOOL _anchorsBelow;             /* it or something in it has had one */
  BOOL _anchorWaits;              /* not placed by its anchor yet, this pass */
  BOOL _hasSubgrids;              /* a grid that gave some out */
  id _sourceElement;              /* the view's markup, and the document it's from: the view layer's (TRLoader.m) */
  id _sourceDocument;
  NSInteger _lineIndex;

  /* Measurement cache, cleared by -markDirty. */
  TRCacheEntry _cache[TR_CACHE_SIZE];
  int _cacheCount, _cacheNext;
  BOOL _hasPerformEntry;
  uint32_t _changes;              /* a root: TRNodeChangeCount() */
  TRCacheEntry _performEntry;

  /* What the last layout of this tree changed (subtreeUnchangedInLastLayout):
     the stamp of that layout, the stamp of the last one that laid this
     node out anew (not from its cache), and whether its place on the
     pixel grid moved. */
  NSUInteger _treeStamp, _performStamp;
  NSUInteger _prevTreeStamp;      /* _treeStamp before the last layout */
  BOOL _fillsAvailable;           /* as a root: own width/height/min/max ignored */
  TRFloat _lastAbsX, _lastAbsY, _lastScale;
  BOOL _gridMoved;

  /* Container queries (TRContainerQuery.m). */
  TRStyle *_baseStyle;            /* the style without conditional overlays */
  NSMutableArray *_conditions;    /* TRCondition objects, in order */
  uint64_t _matchedMask;
  BOOL _cqUnsettled;              /* as a root: its last layout gave up on a container's units */
  TRFloat _matchedWidth;          /* the container's width _matchedMask was worked out at; NAN: never */
  NSMutableSet *_states;          /* "(-tr-state: X)" conditions match these */
  TRFloat _gridX, _gridY;         /* as a root, at a fractional pixelScale: where its origin is from a device pixel (points) */
  TRFloat _zoom;                  /* as a root: the scale "(min-scale:)" conditions see (0 = 1) */
}
/* The child with a context, looking from *at on (and around), where it
   leaves the index it found: callers go through a box in order, and a
   scan from the start each time was half the load of a box of 200. */
- (TRNode *)tr_childWithContext:(id)context near:(NSUInteger *)at;
/* The same children in another order. */
- (void)tr_orderChildren:(NSArray<TRNode *> *)order;
@end

/* A layout may give the node another style: conditions, or container
   query units. */
static inline BOOL TRNodeVaries(TRNode *n)
{
  return n->_conditions != nil || n->_style->_written != nil;
}

/* Out of the layout: hidden, or display: none. */
static inline BOOL TRNodeIsNone(TRNode *n)
{
  return n->_hidden || n->_style->_s.display == TRDisplayNone;
}

/* display: contents (CSS Display 2.5): the node generates no box; its
   children take part in its parent's layout as if they were the parent's
   own. TRLayoutChildren is a node's children with every such child
   replaced, recursively, by its children (node->_children itself when
   there is none). The contents node keeps a zero frame at the parent's
   origin, so its children's frames read the same relative to it. */
static inline BOOL TRIsContents(TRNode *n)
{
  return !n->_hidden && n->_style->_s.display == TRDisplayContents;
}
NSArray<TRNode *> *TRLayoutChildren(TRNode *node);

/* A style's storage with its logical sides (margin-inline-start and so
   on) mapped for the box's direction (TRStyle.m). */
const TRStyleStorage *TRStyleStorageForDirection(TRStyle *st, TRDirection dir);
/* Whether the style has text-align, or box-shadow, without a lookup. */
TR_EXTERN BOOL TRStyleAlignsText(TRStyle *st);
TR_EXTERN BOOL TRStyleCastsShadow(TRStyle *st);

/* A child's storage, mapped for its own direction (its direction
   property, or its parent's when that's inherit). */
static inline const TRStyleStorage *TRChildStyle(TRNode *c, TRDirection parentDir)
{
  TRDirection d = c->_style->_s.direction;
  if (d == TRDirectionInherit) d = parentDir;
  return TRStyleStorageForDirection(c->_style, d);
}

/* self-start / self-end (css-align-3): start and end in the item's own
   direction. In the inline axis an item whose direction differs from its
   container's swaps them; in the block axis they equal start and end.
   item is the item's storage (its direction field, or inherit). */
static inline TRAlign TRSelfAlignFlip(TRAlign a, BOOL isSelf, BOOL inlineAxis,
                                      const TRStyleStorage *item, TRDirection containerDir)
{
  if (!isSelf || !inlineAxis) return a;
  TRDirection d = item->direction == TRDirectionInherit ? containerDir : item->direction;
  if (d == containerDir) return a;
  return a == TRAlignStart ? TRAlignEnd : (a == TRAlignEnd ? TRAlignStart : a);
}

/* Places the abspos boxes inside cur's static descendants against a
   containing block's padding box (cbX, cbY, cbW, cbH); (ox, oy) is cur's
   origin in the containing block's border-box coordinates (TRLayout.m).
   area, when set, gives an abspos box its own containing block instead (a
   grid area, in the containing block's border-box coordinates). */
typedef void (^TRAbsAreaBlock)(TRNode *abs, TRFloat *x, TRFloat *y, TRFloat *w, TRFloat *h);
void TRLayoutStaticDescendants(TRNode *cur, TRDirection cbDir, TRFloat ox, TRFloat oy,
                               TRFloat cbX, TRFloat cbY, TRFloat cbW, TRFloat cbH,
                               TRAbsAreaBlock area);

/* The style with min-content / max-content / fit-content / stretch sizes
   measured and written as px into buf (or cs itself when it has none).
   availW/availH: the space the parent offers the margin box (NAN when
   indefinite); refW/refH: percentage bases; mainIsWidth: flex-basis axis. */
const TRStyleStorage *TRResolveSizeKeywords(TRNode *c, const TRStyleStorage *cs, TRStyleStorage *buf,
                                            TRFloat availW, TRFloat availH, TRFloat refW, TRFloat refH,
                                            BOOL mainIsWidth, TRDirection dir);

/* The layout algorithm (TRLayout.m). Returns the node's border-box size.
   aw/ah: border-box constraint, read according to wm/hm.
   ow/oh: the containing block's inner size, for percentages.
   perform: NO = measure only (no frames are written anywhere). */
TRSize TRLayoutNode(TRNode *node, TRFloat aw, TRFloat ah,
                    TRMeasureMode wm, TRMeasureMode hm,
                    TRFloat ow, TRFloat oh, BOOL perform,
                    TRDirection parentDirection);

/* Re-evaluates container queries after a layout pass; YES if any node's
   effective style changed (and so another pass is needed). */
/* The last pass leaves container units as they were laid out, and notes on
   the root (and once in the log) that they hadn't settled. */
BOOL TRApplyContainerQueries(TRNode *root, BOOL last);
void TRRestartContainerUnits(TRNode *root);

/* Lays out and places an abspos child in its containing block. With a
   style of its own (TRAnchor.m) it needs nothing of the parent, and a
   side with no inset is left for the caller. */
void TRLayoutAbsChild(TRNode *c, TRDirection cbDir, TRFloat cbX, TRFloat cbY, TRFloat cbW, TRFloat cbH,
                      const TRStyleStorage *ps, TRDirection pdir, TRFloat pW, TRFloat pH,
                      const TRFloat *ppad, const TRFloat *pborder,
                      const TRStyleStorage *own);
/* An abspos child was placed: kept if it goes by an anchor... */
void TRNoteAnchored(TRNode *c, TRDirection cbDir, TRFloat cbX, TRFloat cbY, TRFloat cbW, TRFloat cbH, TRDirection pdir);
/* Once n has a new parent: that has what n has. */
void TRAnchorsMoved(TRNode *n);
/* ...which this does for all of a tree, after a layout pass. */
void TRPlaceAnchored(TRNode *root);
BOOL TRSetStyleKeepingMatches(TRNode *n, TRStyle *style);

/* freeW, freeH: the root sized that dimension itself (no size was given). */
void TRRoundTree(TRNode *node, TRFloat parentAbsX, TRFloat parentAbsY, TRFloat scale, BOOL freeW, BOOL freeH);
/* The stamp of the layout running on this thread (one tree per thread). */
NSUInteger TRCurrentLayoutStamp(void);
/* For view layers that skip copying unchanged frames: the stamp of the
   last layout of the node's tree, and whether the subtree is unchanged
   since the layout with the given stamp. subtreeUnchangedInLastLayout
   compares with the layout before the last one, which is wrong when that
   layout's frames never reached the views (a measuring pass, or a second
   layout before any frame pass): the views then hold an older layout. */
TR_EXTERN NSUInteger TRNodeTreeStamp(TRNode *node);
/* A root laid out at exactly the available size, whatever its own
   width, height, min and max say: a split pane, whose size the split
   decides from those properties (TRSplitView). */
TR_EXTERN void TRNodeSetFillsAvailable(TRNode *node, BOOL fills);
/* How often something in a root's tree was marked dirty: the same number
   means the same content, also after a layout has cleared isDirty. */
TR_EXTERN uint32_t TRNodeChangeCount(TRNode *root);
TR_EXTERN BOOL TRNodeSubtreeUnchangedSinceStamp(TRNode *node, NSUInteger stamp);
TRFloat TRSetLayoutGrid(TRFloat scale);          /* the grid before it, to set again */
NSUInteger TRBeginLayoutStamp(void);          /* the stamp before it, for -End */
void TREndLayoutStamp(NSUInteger outer);
TRFloat TRComputeBaseline(TRNode *node);

/* @starting-style: what a node that appears starts from, or nil. */
TRStyle *TRStartingStyle(TRNode *n);
