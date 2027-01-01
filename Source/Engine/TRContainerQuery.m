/* TRContainerQuery.m - CSS container queries (width conditions) and units.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRNode+Internal.h"

@interface TRCondition : NSObject
{
@public
  NSString *text;
  NSString *declarations;
  TRFloat min, max;          /* NAN = unbounded */
  BOOL minStrict, maxStrict;
  NSString *state;           /* "(-tr-state: focus-within)": a state, not a width */
  BOOL starting;             /* "(-tr-starting)": @starting-style, never in effect itself */
  TRFloat zoomMin, zoomMax;  /* "(min-scale: 1.6)", "(max-scale: 0.4)": NAN = unbounded */
}
@end
@implementation TRCondition
@end

static NSError *TRCQError(NSString *msg)
{
  return [NSError errorWithDomain: TRStyleErrorDomain code: TRStyleErrorInvalidCondition
                         userInfo: @{NSLocalizedDescriptionKey: msg}];
}

static BOOL TRParsePx(NSString *s, TRFloat *out)
{
  s = [[s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([s hasSuffix: @"px"]) s = [s substringToIndex: [s length] - 2];
  NSScanner *sc = [NSScanner scannerWithString: s];
  double d;
  if (![sc scanDouble: &d] || ![sc isAtEnd]) return NO;
  *out = d;
  return YES;
}

static TRCondition *TRParseCondition(NSString *cond, NSError **error)
{
  TRCondition *c = [TRCondition new];
  c->text = [cond copy];
  c->min = c->max = TRUndefined;
  c->zoomMin = c->zoomMax = TRUndefined;
  NSString *s = [[cond lowercaseString] stringByReplacingOccurrencesOfString: @"(" withString: @" "];
  s = [s stringByReplacingOccurrencesOfString: @")" withString: @" "];
  for (NSString *raw in [s componentsSeparatedByString: @" and "])
    {
      NSString *part = [raw stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([part length] == 0) continue;
      if ([part isEqualToString: @"-tr-starting"]) { c->starting = YES; continue; }
      TRFloat v;
      NSRange colon = [part rangeOfString: @":"];
      if (colon.location != NSNotFound)
        {
          NSString *k = [[part substringToIndex: colon.location]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          if ([k isEqualToString: @"-tr-state"])
            {
              NSString *st = [[part substringFromIndex: NSMaxRange(colon)]
                stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
              if ([st length] == 0) goto bad;
              c->state = st;
              continue;
            }
          if (!TRParsePx([part substringFromIndex: NSMaxRange(colon)], &v)) goto bad;
          if ([k isEqualToString: @"min-scale"] || [k isEqualToString: @"max-scale"])
            {
              if (!(v > 0)) goto bad;
              if ([k isEqualToString: @"min-scale"]) c->zoomMin = v; else c->zoomMax = v;
              continue;
            }
          if ([k isEqualToString: @"min-width"]) c->min = v;
          else if ([k isEqualToString: @"max-width"]) c->max = v;
          else goto bad;
          continue;
        }
      if (![part hasPrefix: @"width"]) goto bad;
      NSString *rest = [[part substringFromIndex: 5]
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([rest hasPrefix: @">="]) { if (!TRParsePx([rest substringFromIndex: 2], &v)) goto bad; c->min = v; }
      else if ([rest hasPrefix: @"<="]) { if (!TRParsePx([rest substringFromIndex: 2], &v)) goto bad; c->max = v; }
      else if ([rest hasPrefix: @">"]) { if (!TRParsePx([rest substringFromIndex: 1], &v)) goto bad; c->min = v; c->minStrict = YES; }
      else if ([rest hasPrefix: @"<"]) { if (!TRParsePx([rest substringFromIndex: 1], &v)) goto bad; c->max = v; c->maxStrict = YES; }
      else goto bad;
    }
  if (!c->starting && isnan(c->min) && isnan(c->max) && c->state == nil && isnan(c->zoomMin) && isnan(c->zoomMax)) goto bad;
  return c;
bad:
  if (error) *error = TRCQError([NSString stringWithFormat: @"cannot parse container condition \"%@\"", cond]);
  return nil;
}

/* Zoom bounds: min-scale inclusive, max-scale inclusive. */
static BOOL TRZoomMatches(TRCondition *c, TRFloat z)
{
  if (!isnan(c->zoomMin) && !(z >= c->zoomMin - 0.000001)) return NO;
  if (!isnan(c->zoomMax) && !(z <= c->zoomMax + 0.000001)) return NO;
  return YES;
}

static BOOL TRConditionMatches(TRCondition *c, TRFloat w)
{
  if (!isnan(c->min) && (c->minStrict ? !(w > c->min) : !(w >= c->min - 0.0001))) return NO;
  if (!isnan(c->max) && (c->maxStrict ? !(w < c->max) : !(w <= c->max + 0.0001))) return NO;
  return YES;
}

@implementation TRNode (ContainerQueries)

- (TRNode *)containerQueryParent { return _cqParent; }
- (void)setContainerQueryParent:(TRNode *)p
{
  if (_cqParent == p) return;
  _cqParent = p;
  [self markDirty];
}

- (BOOL)addConditionalStyle:(NSString *)declarations when:(NSString *)condition error:(NSError **)error
{
  TRCondition *c = TRParseCondition(condition, error);
  if (c == nil) return NO;
  /* Validate the declarations now, so errors surface at the call. */
  if ([TRStyle styleWithDeclarations: declarations error: error] == nil) return NO;
  if (_conditions == nil)
    {
      _conditions = [NSMutableArray array];
      _baseStyle = [_style copy];
    }
  if ([_conditions count] >= 64)
    {
      if (error) *error = TRCQError(@"at most 64 container conditions per node");
      return NO;
    }
  c->declarations = [declarations copy];
  [_conditions addObject: c];
  [self markDirty];
  return YES;
}

- (void)setTrellisState:(NSString *)state active:(BOOL)active
{
  if (state == nil || active == [_states containsObject: state]) return;
  if (_states == nil) _states = [NSMutableSet set];
  if (active) [_states addObject: state];
  else [_states removeObject: state];
  [self markDirty];
}

- (BOOL)hasTrellisState:(NSString *)state { return [_states containsObject: state]; }

- (CGFloat)trellisZoom { return _zoom > 0 ? _zoom : 1; }

static void TRCollectZoom(TRNode *n, NSMutableSet *out)
{
  for (TRCondition *c in n->_conditions)
    {
      if (!isnan(c->zoomMin)) [out addObject: @(c->zoomMin)];
      if (!isnan(c->zoomMax)) [out addObject: @(c->zoomMax)];
    }
  for (TRNode *child in n->_children) TRCollectZoom(child, out);
}

- (NSSet<NSNumber *> *)zoomThresholds
{
  NSMutableSet *out = [NSMutableSet set];
  TRCollectZoom(self, out);
  return out;
}

- (void)setTrellisZoom:(CGFloat)z
{
  if (!(z > 0)) z = 1;
  if (fabs(z - [self trellisZoom]) < 0.000001) return;
  _zoom = z;
  NSMutableSet *t = [NSMutableSet set];
  TRCollectZoom(self, t);
  if ([t count]) [self markDirty];
}

- (NSArray<NSString *> *)matchedConditions
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_conditions count]; i++)
    if (_matchedMask & (1ULL << i))
      [out addObject: ((TRCondition *)_conditions[i])->text];
  return out;
}

@end

static BOOL TRIsContainer(TRNode *n)
{
  NSString *t = [n->_style otherDeclarations][@"container-type"];
  return t != nil && ![t isEqualToString: @"normal"];
}

/* The nearest ancestor with container-type. At the top of a tree the walk
   continues from its containerQueryParent (scrolled content: the
   scroller's node in the outer tree); without one, the root is used.
   By height only a container-type: size counts. */
static TRNode *TRFindContainer(TRNode *n, TRNode *root, BOOL byHeight)
{
  TRNode *c = n->_parent ? n->_parent : n.containerQueryParent;
  for (int guard = 0; c != nil && guard < 100000; guard++)
    {
      if (TRIsContainer(c) && (!byHeight || [[c->_style otherDeclarations][@"container-type"] isEqualToString: @"size"])) return c;
      c = c->_parent ? c->_parent : c.containerQueryParent;
    }
  return root;
}

/* The zoom a node's zoom conditions see: its tree root's (through a
   scroller's content tree to the tree around it). */
static TRFloat TRZoomOf(TRNode *n)
{
  TRNode *r = n;
  for (int guard = 0; guard < 1000; guard++)
    {
      TRNode *up = r->_parent ? r->_parent : r.containerQueryParent;
      if (up == nil) break;
      r = up;
    }
  return r->_zoom > 0 ? r->_zoom : 1;
}

static TRFloat TRContentWidth(TRNode *c)
{
  return c->_rawFrame.width - c->_lpad[TREdgeLeft] - c->_lpad[TREdgeRight] - c->_lborder[TREdgeLeft] - c->_lborder[TREdgeRight];
}
static TRFloat TRContentHeight(TRNode *c)
{
  return c->_rawFrame.height - c->_lpad[TREdgeTop] - c->_lpad[TREdgeBottom] - c->_lborder[TREdgeTop] - c->_lborder[TREdgeBottom];
}

/* The conditions that hold for a node now, a bit each, and the container
   width they saw; those of @starting-style only when asked for. */
static uint64_t TRMatchingMask(TRNode *n, TRNode *root, BOOL starting, TRFloat *width)
{
  uint64_t mask = 0;
  TRFloat w = TRContentWidth(TRFindContainer(n, root, NO));
  for (NSUInteger i = 0; i < [n->_conditions count]; i++)
    {
      TRCondition *cd = n->_conditions[i];
      if (cd->starting && !starting) continue;
      BOOL m = cd->state ? [n->_states containsObject: cd->state]
                           && ((isnan(cd->min) && isnan(cd->max)) || TRConditionMatches(cd, w))
                         : TRConditionMatches(cd, w);
      if (m && (!isnan(cd->zoomMin) || !isnan(cd->zoomMax))) m = TRZoomMatches(cd, TRZoomOf(n));
      if (m) mask |= (1ULL << i);
    }
  if (width) *width = w;
  return mask;
}

/* The base style with the conditions of a mask over it, in their order. */
static TRStyle *TRStyleForMask(TRNode *n, uint64_t mask)
{
  TRStyle *st = [n->_baseStyle copy];
  if (st->_written) [st tr_resolveForContainerWidth: n->_style->_cqWidth height: n->_style->_cqHeight];
  else { st->_cqWidth = n->_style->_cqWidth; st->_cqHeight = n->_style->_cqHeight; }
  for (NSUInteger i = 0; i < [n->_conditions count]; i++)
    if (mask & (1ULL << i))
      [st applyDeclarations: ((TRCondition *)n->_conditions[i])->declarations error: NULL];
  return st;
}

/* What a view that appears starts from (@starting-style), nil when no
   rule says. */
TRStyle *TRStartingStyle(TRNode *n)
{
  BOOL any = NO;
  for (TRCondition *c in n->_conditions) if (c->starting) { any = YES; break; }
  if (!any) return nil;
  TRNode *root = n;
  while (root->_parent) root = root->_parent;
  uint64_t mask = TRMatchingMask(n, root, YES, NULL);
  return mask == n->_matchedMask ? nil : TRStyleForMask(n, mask);
}

static void TRSayUnsettled(TRNode *c)
{
  NSString *name = c.identifier ?: c.context ? NSStringFromClass([c.context class]) : @"(no name)";
  static NSMutableSet *said;
  @synchronized ([TRCondition class])
    {
      if (said == nil) said = [NSMutableSet set];
      if ([said containsObject: name]) return;
      [said addObject: name];
    }
  NSLog(@"Trellis: container %@ takes its size from content sized in its own cq units, so it doesn't settle; give it a size of its own", name);
}

void TRRestartContainerUnits(TRNode *n)
{
  if (n->_style->_written != nil)
    {
      TRStyle *st = [n->_style copy];
      [st tr_resolveForContainerWidth: 0 height: 0];
      st.owner = n;
      n->_style = st;
      [n markDirty];
    }
  for (TRNode *c in n->_children) TRRestartContainerUnits(c);
}

static BOOL TRApply(TRNode *n, TRNode *root, BOOL last)
{
  BOOL changed = NO;
  if (TRNodeVaries(n))
    {
      TRStyle *st = n->_style;
      if (n->_conditions != nil)
        {
          uint64_t mask = TRMatchingMask(n, root, NO, &n->_matchedWidth);
          if (mask != n->_matchedMask)
            {
              n->_matchedMask = mask;
              st = TRStyleForMask(n, mask);
            }
        }
      if (st->_written != nil)
        {
          TRNode *across = TRFindContainer(n, root, NO), *down = TRFindContainer(n, root, YES);
          TRFloat w = MAX(0, TRContentWidth(across)), h = MAX(0, TRContentHeight(down));
          BOOL wider = fabs(w - st->_cqWidth) > 0.01;
          if (last && (wider || fabs(h - st->_cqHeight) > 0.01))
            {
              root->_cqUnsettled = YES;
              TRSayUnsettled(wider ? across : down);
            }
          else if (wider || fabs(h - st->_cqHeight) > 0.01)
            {
              /* Another object, as for a condition: the views go by that. */
              if (st == n->_style) { st = [st copy]; st.owner = nil; }
              [st tr_resolveForContainerWidth: w height: h];
            }
        }
      if (st != n->_style)
        {
          st.owner = n;
          n->_style = st;
          [n markDirty];
          changed = YES;
        }
    }
  for (TRNode *child in n->_children)
    changed |= TRApply(child, root, last);
  return changed;
}

BOOL TRApplyContainerQueries(TRNode *root, BOOL last)
{
  return TRApply(root, root, last);
}

/* A new style for a node between layouts. While its container is as wide
   as when its conditions were matched, and they match the same, they are
   laid over the new style now, so it can be compared with the old one: YES.
   Otherwise they wait for the next layout, as after -setStyle:, and it's NO. */
BOOL TRSetStyleKeepingMatches(TRNode *n, TRStyle *style)
{
  uint64_t was = n->_matchedMask;
  n.style = style;
  if (n->_conditions == nil) return YES;
  if (isnan(n->_matchedWidth)) return NO;
  TRNode *top = n;
  while (top->_parent != nil) top = top->_parent;
  TRFloat w = NAN;
  if (TRMatchingMask(n, top, NO, &w) != was || fabs(w - n->_matchedWidth) >= 0.0001) return NO;
  if (was != 0)
    {
      n->_matchedMask = was;
      TRStyle *st = TRStyleForMask(n, was);
      st.owner = n;
      n->_style = st;
    }
  return YES;
}
