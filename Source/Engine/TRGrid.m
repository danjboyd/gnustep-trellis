/* TRGrid.m - CSS Grid Layout (a practical subset of CSS Grid Level 1).

   Supported: grid-template-columns/rows with px, %, fr, auto, min-content,
   max-content, minmax(), repeat(N | auto-fill | auto-fit, ...);
   grid-template-areas; grid-auto-columns/rows; grid-auto-flow row|column;
   placement by line numbers (incl. negative), span N, and area names;
   auto-placement (sparse); gaps; justify/align-items/self; justify- and
   align-content distribution of tracks; rtl.

   Not (yet): subgrid, last-baseline alignment,
   masonry.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRNode+Internal.h"
#import "TRGrid.h"
#include <dispatch/dispatch.h>   /* base 1.32's Foundation.h doesn't */
#include <stdlib.h>

/* ------------------------------------------------------------------ */
#pragma mark Track lists

typedef enum {
  TRBreadthFixed, TRBreadthPercent, TRBreadthFr, TRBreadthAuto,
  TRBreadthMinContent, TRBreadthMaxContent,
  /* fit-content(N) as a maximum: max-content, capped at N (px or %). */
  TRBreadthFitContent, TRBreadthFitContentPercent
} TRBreadthKind;

typedef struct { TRBreadthKind kind; double value; } TRBreadth;
typedef struct { TRBreadth min, max; } TRTrackSize;

typedef struct {
  TRTrackSize size;
  int repeat;            /* 0 = plain track; >0 = repeat count; -1 auto-fill; -2 auto-fit */
} TRTrackEntry;

static NSArray *TRTokenizeTracks(NSString *v)
{
  /* Split on whitespace outside (...) and [...] (line names). */
  NSMutableArray *out = [NSMutableArray array];
  NSMutableString *cur = [NSMutableString string];
  int depth = 0;
  for (NSUInteger i = 0; i < [v length]; i++)
    {
      unichar c = [v characterAtIndex: i];
      if (c == '(' || c == '[') depth++;
      if (c == ')' || c == ']') depth--;
      if (depth == 0 && (c == ' ' || c == '\t' || c == '\n'))
        {
          if ([cur length]) { [out addObject: [cur copy]]; [cur setString: @""]; }
          continue;
        }
      [cur appendFormat: @"%C", c];
    }
  if ([cur length]) [out addObject: cur];
  return depth == 0 ? out : nil;
}

static BOOL TRParseBreadth(NSString *t, TRBreadth *b)
{
  t = [[t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([t isEqualToString: @"auto"]) { b->kind = TRBreadthAuto; b->value = 0; return YES; }
  if ([t isEqualToString: @"min-content"]) { b->kind = TRBreadthMinContent; b->value = 0; return YES; }
  if ([t isEqualToString: @"max-content"]) { b->kind = TRBreadthMaxContent; b->value = 0; return YES; }
  TRBreadthKind k = TRBreadthFixed;
  NSString *num = t;
  if ([t hasSuffix: @"fr"]) { k = TRBreadthFr; num = [t substringToIndex: [t length] - 2]; }
  else if ([t hasSuffix: @"%"]) { k = TRBreadthPercent; num = [t substringToIndex: [t length] - 1]; }
  else if ([t hasSuffix: @"px"]) num = [t substringToIndex: [t length] - 2];
  NSScanner *sc = [NSScanner scannerWithString: num];
  double d;
  if (![sc scanDouble: &d] || ![sc isAtEnd] || d < 0) return NO;
  b->kind = k;
  b->value = d;
  return YES;
}

static BOOL TRParseTrackSize(NSString *t, TRTrackSize *ts)
{
  NSString *lt = [t lowercaseString];
  if ([lt hasPrefix: @"minmax("] && [lt hasSuffix: @")"])
    {
      NSString *inner = [t substringWithRange: NSMakeRange(7, [t length] - 8)];
      NSArray *parts = [inner componentsSeparatedByString: @","];
      if ([parts count] != 2) return NO;
      if (!TRParseBreadth(parts[0], &ts->min) || !TRParseBreadth(parts[1], &ts->max)) return NO;
      if (ts->min.kind == TRBreadthFr) return NO;   /* fr is not allowed as a minimum */
      return YES;
    }
  if ([lt hasPrefix: @"fit-content("] && [lt hasSuffix: @")"])
    {
      /* fit-content(N) = minmax(auto, max-content), the limit capped at N. */
      TRBreadth n;
      if (!TRParseBreadth([t substringWithRange: NSMakeRange(12, [t length] - 13)], &n)) return NO;
      if (n.kind != TRBreadthFixed && n.kind != TRBreadthPercent) return NO;
      ts->min.kind = TRBreadthAuto; ts->min.value = 0;
      ts->max.kind = n.kind == TRBreadthFixed ? TRBreadthFitContent : TRBreadthFitContentPercent;
      ts->max.value = n.value;
      return YES;
    }
  TRBreadth b;
  if (!TRParseBreadth(t, &b)) return NO;
  if (b.kind == TRBreadthFr)
    { ts->min.kind = TRBreadthAuto; ts->min.value = 0; ts->max = b; }   /* 1fr = minmax(auto, 1fr) */
  else
    { ts->min = b; ts->max = b; }
  return YES;
}

BOOL TRGridIsName(NSString *v);

/* "[a b]": the names on one grid line, or nil if the token isn't a valid
   line-names list. */
static NSArray<NSString *> *TRLineNamesToken(NSString *tok)
{
  if (![tok hasPrefix: @"["] || ![tok hasSuffix: @"]"]) return nil;
  NSString *inner = [tok substringWithRange: NSMakeRange(1, [tok length] - 2)];
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *x in [inner componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    {
      if ([x length] == 0) continue;
      if (!TRGridIsName(x) || [[x lowercaseString] isEqualToString: @"span"]) return nil;
      [names addObject: x];
    }
  return names;
}

/* Parses a track list into entries; repeat() groups are flattened with
   their repeat marker on each entry and a group id. */
typedef struct { TRTrackEntry *entries; int count; int groupStart, groupLen; int groupRepeat; } TRTrackList;

static BOOL TRParseTrackList(NSString *v, TRTrackList *out, BOOL singleOnly)
{
  out->entries = NULL; out->count = 0; out->groupStart = -1; out->groupLen = 0; out->groupRepeat = 0;
  NSArray *toks = TRTokenizeTracks(v);
  if (toks == nil || [toks count] == 0) return NO;
  NSMutableData *buf = [NSMutableData data];
  int n = 0;
  for (NSString *tok in toks)
    {
      if ([tok hasPrefix: @"["])
        {
          if (singleOnly || TRLineNamesToken(tok) == nil) return NO;
          continue;
        }
      NSString *lt = [tok lowercaseString];
      if ([lt hasPrefix: @"repeat("] && [lt hasSuffix: @")"])
        {
          if (singleOnly) return NO;
          NSString *inner = [tok substringWithRange: NSMakeRange(7, [tok length] - 8)];
          NSRange comma = [inner rangeOfString: @","];
          if (comma.location == NSNotFound) return NO;
          NSString *countS = [[[inner substringToIndex: comma.location]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
          int rep;
          if ([countS isEqualToString: @"auto-fill"]) rep = -1;
          else if ([countS isEqualToString: @"auto-fit"]) rep = -2;
          else { rep = [countS intValue]; if (rep < 1) return NO; }
          if (rep < 0 && out->groupStart >= 0) return NO;   /* one auto repeat per list */
          NSArray *innerToks = TRTokenizeTracks([inner substringFromIndex: NSMaxRange(comma)]);
          if ([innerToks count] == 0) return NO;
          int start = n;
          int before = n;
          for (NSString *it in innerToks)
            {
              if ([it hasPrefix: @"["])
                {
                  if (TRLineNamesToken(it) == nil) return NO;
                  continue;
                }
              TRTrackEntry e;
              if (!TRParseTrackSize(it, &e.size)) return NO;
              if (rep < 0 && (e.size.min.kind != TRBreadthFixed && e.size.min.kind != TRBreadthPercent)
                  && (e.size.max.kind != TRBreadthFixed && e.size.max.kind != TRBreadthPercent))
                return NO;   /* auto repeats need a definite size */
              e.repeat = rep;
              [buf appendBytes: &e length: sizeof e];
              n++;
            }
          if (n == before) return NO;   /* names only, no track */
          if (rep < 0) { out->groupStart = start; out->groupLen = n - start; out->groupRepeat = rep; }
          else
            {
              /* Expand fixed repeats now. */
              NSData *group = [buf subdataWithRange: NSMakeRange(start * sizeof(TRTrackEntry), (n - start) * sizeof(TRTrackEntry))];
              for (int r = 1; r < rep; r++) { [buf appendData: group]; n += (int)([group length] / sizeof(TRTrackEntry)); }
            }
          continue;
        }
      TRTrackEntry e;
      if (!TRParseTrackSize(tok, &e.size)) return NO;
      e.repeat = 0;
      [buf appendBytes: &e length: sizeof e];
      n++;
    }
  if (singleOnly && n < 1) return NO;
  out->entries = malloc(sizeof(TRTrackEntry) * (n ? n : 1));
  memcpy(out->entries, [buf bytes], sizeof(TRTrackEntry) * n);
  out->count = n;
  return YES;
}

/* `subgrid` and the names of its lines, one [...] each, with repeat()s of
   them: an array of names a line, for `lines` lines (auto-fill takes what
   the others leave; 0: once). nil: not that. */
static NSArray<NSArray<NSString *> *> *TRSubgridNames(NSString *v, NSInteger lines)
{
  if (v == nil || ![[v lowercaseString] hasPrefix: @"subgrid"]) return nil;
  NSArray *toks = TRTokenizeTracks(v);
  if ([toks count] == 0 || ![[toks[0] lowercaseString] isEqualToString: @"subgrid"]) return nil;
  NSArray *(^names)(NSString *) = ^NSArray *(NSString *t) {
    if (![t hasPrefix: @"["] || ![t hasSuffix: @"]"]) return nil;
    NSString *in = [[t substringWithRange: NSMakeRange(1, [t length] - 2)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
    return [in length] ? TRLineNamesToken(t) : @[];
  };
  NSMutableArray *out = [NSMutableArray array];
  NSArray *fill = nil;
  NSUInteger fillAt = 0;
  for (NSString *t in [toks subarrayWithRange: NSMakeRange(1, [toks count] - 1)])
    {
      if ([[t lowercaseString] hasPrefix: @"repeat("] && [t hasSuffix: @")"])
        {
          NSString *inner = [t substringWithRange: NSMakeRange(7, [t length] - 8)];
          NSRange comma = [inner rangeOfString: @","];
          if (comma.location == NSNotFound) return nil;
          NSString *count = [[[inner substringToIndex: comma.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
          NSMutableArray *group = [NSMutableArray array];
          for (NSString *g in TRTokenizeTracks([inner substringFromIndex: NSMaxRange(comma)]))
            {
              NSArray *n = names(g);
              if (n == nil) return nil;
              [group addObject: n];
            }
          if ([group count] == 0) return nil;
          if ([count isEqualToString: @"auto-fill"])
            {
              if (fill) return nil;
              fill = group;
              fillAt = [out count];
              continue;
            }
          int k = [count intValue];
          if (k < 1) return nil;
          for (int r = 0; r < k && [out count] < 10000; r++) [out addObjectsFromArray: group];
          continue;
        }
      NSArray *n = names(t);
      if (n == nil) return nil;
      [out addObject: n];
    }
  if (fill)
    for (NSInteger room = lines - (NSInteger)[out count]; room >= (NSInteger)[fill count]; room -= [fill count])
      [out replaceObjectsInRange: NSMakeRange(fillAt, 0) withObjectsFromArray: fill];
  return out;
}

BOOL TRGridValidateTrackList(NSString *value, BOOL singleTracksOnly)
{
  if (!singleTracksOnly && TRSubgridNames(value, 0) != nil) return YES;
  TRTrackList l;
  BOOL ok = TRParseTrackList(value, &l, singleTracksOnly);
  free(l.entries);
  return ok;
}

/* ------------------------------------------------------------------ */
#pragma mark Lines and areas

typedef enum { TRLineAuto, TRLineNumber, TRLineSpan, TRLineName } TRLineKind;
/* The name of a TRLineName line is returned separately (strong), so it
   cannot dangle. */
typedef struct { TRLineKind kind; NSInteger n; } TRLine;

BOOL TRGridIsName(NSString *v)
{
  if ([v length] == 0) return NO;
  unichar c = [v characterAtIndex: 0];
  NSString *lv = [v lowercaseString];
  /* A CSS identifier may start with '-' when a letter, '_' or '-'
     follows ("-start"); "-1" stays a number. */
  if (c == '-' && [v length] > 1)
    c = [v characterAtIndex: 1] == '-' ? 'a' : [v characterAtIndex: 1];
  /* One identifier: "span row" or "col 2" is a line, not a name (the
     grid-row/column shorthands copy only a lone name to the end). */
  return ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_')
    && ![lv isEqualToString: @"auto"] && ![lv isEqualToString: @"span"]
    && [v rangeOfCharacterFromSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]].location == NSNotFound;
}

/* A grid-*-start/end value: auto; <integer>; <name>; <integer> <name> (in
   either order); span [<integer>] [<name>] (in any order). A name with no
   integer is TRLineName; with one (or after span) the name goes to
   nameOut and the kind stays TRLineNumber or TRLineSpan. */
static BOOL TRParseLine(NSString *v, TRLine *l, NSString *__strong *nameOut)
{
  v = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  l->kind = TRLineAuto; l->n = 0;
  if (nameOut) *nameOut = nil;
  if ([v length] == 0 || [[v lowercaseString] isEqualToString: @"auto"]) return YES;
  NSArray *t = [v componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  BOOL span = NO, haveN = NO;
  NSInteger n = 0;
  NSString *name = nil;
  for (NSString *x in t)
    {
      if ([x length] == 0) continue;
      NSScanner *sc = [NSScanner scannerWithString: x];
      NSInteger k;
      if ([[x lowercaseString] isEqualToString: @"span"])
        {
          if (span) return NO;
          span = YES;
        }
      else if ([sc scanInteger: &k] && [sc isAtEnd])
        {
          if (haveN || k == 0) return NO;
          haveN = YES; n = k;
        }
      else if (TRGridIsName(x))
        {
          if (name) return NO;
          name = x;
        }
      else
        return NO;
    }
  if (span)
    {
      if (!haveN && !name) return NO;
      if (haveN && n < 1) return NO;
      l->kind = TRLineSpan; l->n = haveN ? n : 1;
    }
  else if (haveN)
    {
      l->kind = TRLineNumber; l->n = n;
    }
  else if (name)
    {
      l->kind = TRLineName; l->n = 1;
    }
  else
    return NO;
  if (nameOut) *nameOut = [name copy];
  return YES;
}

BOOL TRGridValidateLine(NSString *value)
{
  TRLine l;
  return TRParseLine(value, &l, NULL);
}

NSArray<NSArray<NSString *> *> *TRGridParseAreas(NSString *value)
{
  /* A plain character loop: NSScanner's whitespace skipping differs
     between GNUstep and Apple when a scan fails. */
  NSMutableArray *rows = [NSMutableArray array];
  NSUInteger i = 0, n = [value length];
  while (i < n)
    {
      unichar c = [value characterAtIndex: i];
      if (c == ' ' || c == '\t' || c == '\n' || c == '\r') { i++; continue; }
      if (c != '"') return nil;
      NSUInteger start = ++i;
      while (i < n && [value characterAtIndex: i] != '"') i++;
      if (i >= n) return nil;
      NSString *row = [value substringWithRange: NSMakeRange(start, i - start)];
      i++;
      NSMutableArray *cells = [NSMutableArray array];
      for (NSString *cell in [row componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
        if ([cell length]) [cells addObject: ([cell hasPrefix: @"."] ? @"." : cell)];
      if ([cells count] == 0) return nil;
      if ([rows count] && [cells count] != [rows[0] count]) return nil;
      [rows addObject: cells];
    }
  if ([rows count] == 0) return nil;
  /* Every named area must be a rectangle. */
  NSMutableDictionary *bounds = [NSMutableDictionary dictionary];
  for (NSUInteger r = 0; r < [rows count]; r++)
    for (NSUInteger c = 0; c < [rows[r] count]; c++)
      {
        NSString *n = rows[r][c];
        if ([n isEqualToString: @"."]) continue;
        NSArray *b = bounds[n];
        NSUInteger r0 = b ? [b[0] unsignedIntegerValue] : r, c0 = b ? [b[1] unsignedIntegerValue] : c;
        NSUInteger r1 = b ? MAX([b[2] unsignedIntegerValue], r) : r, c1 = b ? MAX([b[3] unsignedIntegerValue], c) : c;
        bounds[n] = @[@(MIN(r0, r)), @(MIN(c0, c)), @(r1), @(c1)];
      }
  for (NSString *n in bounds)
    {
      NSArray *b = bounds[n];
      for (NSUInteger r = [b[0] unsignedIntegerValue]; r <= [b[2] unsignedIntegerValue]; r++)
        for (NSUInteger c = [b[1] unsignedIntegerValue]; c <= [b[3] unsignedIntegerValue]; c++)
          if (![rows[r][c] isEqualToString: n]) return nil;
    }
  return rows;
}

/* ------------------------------------------------------------------ */
#pragma mark Layout

typedef struct {
  TRTrackSize size;
  double base, limit;      /* limit may be INFINITY */
  BOOL collapsed;          /* empty auto-fit track */
  double pos;
} TRTrack;

typedef struct {
  __unsafe_unretained TRNode *node;
  const TRStyleStorage *s;
  BOOL resolved;              /* s has size keywords: kw is it with those measured without an area */
  TRStyleStorage kw;          /* read either with TRItemStyle(): items move, so nothing points here */
  NSInteger r0, r1, c0, c1;   /* [start, end) track indices */
  double margin[4];
  BOOL marginAuto[4];
  double minW, maxW;          /* min-/max-content border-box widths (+ margins) */
  double w, h;                /* final border-box size */
  double x, y;
  NSInteger docOrder;
  BOOL autoMinW, autoMinH;    /* content-based (automatic) minimum size in that axis */
  /* Row-axis baseline alignment (css-align-3 9): an item in one row with
     align-self: baseline; baseAsc is its baseline from its top margin
     edge (synthesized from the border box's bottom when it has none). */
  BOOL inBase;
  double baseAsc;
  BOOL subC, subR;            /* a subgrid along the columns, the rows */
} TRGridItem;

static inline const TRStyleStorage *TRItemStyle(const TRGridItem *it)
{
  return it->resolved ? &it->kw : it->s;
}

/* A grid's tracks for a subgrid in it (CSS Grid 2, 9), [0] columns and
   [1] rows, along the axes it asks for them. */
@interface TRSubgrid : NSObject
{
@public
  void *parent;               /* the node's parent then: not for another */
  NSInteger count[2];         /* the tracks it spans; 0: an axis of its own */
  double gap[2];              /* the grid's */
  NSDictionary *names[2];     /* the grid's lines in it: name -> its own indices */
  BOOL known[2];              /* sized by now, as: */
  NSMutableData *tracks[2];   /* start, end and shared ascent (rows; NAN: none) of each, from the area's start */
  double size[2];             /* the area's */
}
@end
@implementation TRSubgrid
@end

/* What a grid's items add to the tracks of the one it's a subgrid of. */
typedef struct {
  int axis;
  NSMutableData *items;       /* TRGridItems, in the subgrid's tracks */
} TRGridUp;

static void TRForgetLayout(TRNode *n)
{
  n->_cacheCount = n->_cacheNext = 0;
  n->_hasPerformEntry = NO;
}

/* The grid isn't one any more. */
void TRForgetSubgrids(TRNode *node)
{
  node->_hasSubgrids = NO;
  for (TRNode *c in TRLayoutChildren(node))
    if (c->_subgrid) { c->_subgrid = nil; TRForgetLayout(c); }
}

static inline double TRGZero(double v) { return isnan(v) ? 0 : v; }

static inline double TRGResolve(TRValue v, double ref)
{
  switch (v.unit)
    {
      case TRUnitPoint: return v.value;
      case TRUnitPercent: return isnan(ref) ? NAN : v.value * ref / 100.0;
      case TRUnitCalc: return isnan(ref) ? NAN : v.value + v.pct * ref / 100.0;
      case TRUnitMath: return TRMathEval((int)v.value, ref);
      default: return NAN;
    }
}

/* A width or height as a border-box size: content-box sizes add the
   item's padding and border (percent padding against padRef). */
static inline TRValue TRZeroValue(void) { TRValue r = { 0, TRUnitPoint }; return r; }

static double TRGBox(const TRStyleStorage *s, TRValue v, double ref, BOOL horizontal, double padRef)
{
  double r = TRGResolve(v, ref);
  if (isnan(r)) return NAN;
  TREdge a = horizontal ? TREdgeLeft : TREdgeTop, b = horizontal ? TREdgeRight : TREdgeBottom;
  double pb = 0;
  TREdge es[2] = { a, b };
  for (int i = 0; i < 2; i++)
    {
      double pd = TRGResolve(s->padding[es[i]], padRef), bd = TRGResolve(s->border[es[i]], NAN);
      pb += (isnan(pd) ? 0 : MAX(0, pd)) + (isnan(bd) ? 0 : MAX(0, bd));
    }
  if (s->boxSizing == TRBoxSizingContentBox) return MAX(0, r) + pb;
  return MAX(r, pb);
}

/* An item's justify-self: auto takes the container's justify-items, whose
   own auto computes to normal (no legacy keyword is inherited). */
static inline TRAlign TRGJustifySelf(const TRStyleStorage *item, const TRStyleStorage *grid, TRDirection dir)
{
  TRAlign js = item->justifySelf == TRAlignAuto ? grid->justifyItems : item->justifySelf;
  BOOL isSelf = item->justifySelf == TRAlignAuto ? grid->justifyItemsSelf : item->justifySelfSelf;
  js = TRSelfAlignFlip(js, isSelf, YES, item, dir);
  return js == TRAlignAuto ? TRAlignNormal : js;
}

static inline BOOL TRIsFitContent(TRBreadthKind k)
{
  return k == TRBreadthFitContent || k == TRBreadthFitContentPercent;
}

static double TRBreadthFixedValue(TRBreadth b, double avail)
{
  if (b.kind == TRBreadthFixed) return b.value;
  if (b.kind == TRBreadthPercent) return isnan(avail) ? NAN : b.value * avail / 100.0;
  return NAN;
}

/* Expands a template + auto-repeat into concrete tracks. */
static TRTrack *TRBuildTracks(NSString *tmpl, double avail, double gap, NSInteger *count,
                              NSInteger *autoFitStart, NSInteger *autoFitLen,
                              double minAvail, double maxAvail, int *autoReps)
{
  *autoFitStart = -1; *autoFitLen = 0; *autoReps = 0;
  TRTrackList l = {0};
  if (tmpl == nil || !TRParseTrackList(tmpl, &l, NO)) { *count = 0; return NULL; }
  int reps = 1;
  if (l.groupStart >= 0)
    {
      /* auto-fill/fit: as many repetitions as fit (at least 1). */
      double fixedOther = 0;
      int others = 0;
      for (int i = 0; i < l.count; i++)
        if (i < l.groupStart || i >= l.groupStart + l.groupLen)
          {
            double v = TRBreadthFixedValue(l.entries[i].size.max, avail);
            if (isnan(v)) v = TRBreadthFixedValue(l.entries[i].size.min, avail);
            fixedOther += isnan(v) ? 0 : v;
            others++;
          }
      double groupSize = 0;
      for (int i = l.groupStart; i < l.groupStart + l.groupLen; i++)
        {
          TRTrackSize ts = l.entries[i].size;
          double v = TRBreadthFixedValue(ts.max, avail);
          double mn = TRBreadthFixedValue(ts.min, avail);
          if (isnan(v) || (!isnan(mn) && mn > v)) v = mn;
          groupSize += isnan(v) ? 0 : v;
        }
      /* CSS Grid 7.2.3.2: with an indefinite size, as many as fit in the
         max size, or else the fewest that reach the min size. */
      double room = !isnan(avail) ? avail : maxAvail;
      double per = groupSize + gap * l.groupLen;
      if (!isnan(room) && groupSize > 0)
        {
          double space = room - fixedOther - gap * others;
          reps = (int)floor((space + gap) / per);
          if (reps < 1) reps = 1;
        }
      else if (!isnan(minAvail) && groupSize > 0)
        {
          double space = minAvail - fixedOther - gap * others;
          reps = (int)ceil((space + gap) / per);
          if (reps < 1) reps = 1;
        }
    }
  if (l.groupStart >= 0) *autoReps = reps;
  NSInteger n = l.count + (l.groupStart >= 0 ? (reps - 1) * l.groupLen : 0);
  TRTrack *t = calloc(n ? n : 1, sizeof(TRTrack));
  NSInteger k = 0;
  for (int i = 0; i < l.count; i++)
    {
      if (i == l.groupStart)
        {
          if (l.groupRepeat == -2) { *autoFitStart = k; *autoFitLen = reps * l.groupLen; }
          for (int r = 0; r < reps; r++)
            for (int j = 0; j < l.groupLen; j++)
              t[k++].size = l.entries[l.groupStart + j].size;
          i += l.groupLen - 1;
          continue;
        }
      t[k++].size = l.entries[i].size;
    }
  free(l.entries);
  *count = n;
  return t;
}

/* grid-auto-rows/columns: one or more sizes (no repeat()). Implicit
   tracks cycle through them: forwards after the explicit grid, backwards
   from the last before it. */
typedef struct { TRTrackSize sizes[16]; int count; } TRAutoTracks;

static TRAutoTracks TRAutoTrackSizes(NSString *autoTracks)
{
  TRAutoTracks at;
  at.count = 1;
  at.sizes[0] = (TRTrackSize){ { TRBreadthAuto, 0 }, { TRBreadthAuto, 0 } };
  if (autoTracks)
    {
      TRTrackList l;
      if (TRParseTrackList(autoTracks, &l, YES) && l.count > 0)
        {
          at.count = MIN(l.count, 16);
          for (int i = 0; i < at.count; i++) at.sizes[i] = l.entries[i].size;
        }
      free(l.entries);
    }
  return at;
}

static inline TRTrackSize TRAutoAfter(const TRAutoTracks *at, NSInteger k)    /* k-th track after */
{
  return at->sizes[k % at->count];
}

static inline TRTrackSize TRAutoBefore(const TRAutoTracks *at, NSInteger k)   /* k-th track before (0 = adjacent) */
{
  return at->sizes[at->count - 1 - (k % at->count)];
}

/* The explicit grid's named lines for one axis: name -> ascending line
   indices (line i is the start edge of track i). From the template's
   [names] (repeat() expanded, auto repeats autoReps times) and from the
   areas' implicit name-start/name-end lines (CSS Grid 7.3.2). */
static NSDictionary<NSString *, NSArray<NSNumber *> *> *TRLineNameMap(NSString *tmpl, int autoReps,
                                                                      NSDictionary *areaEdges)
{
  NSMutableDictionary<NSString *, NSMutableOrderedSet *> *m = [NSMutableDictionary dictionary];
  void (^add)(NSString *, NSInteger) = ^(NSString *nm, NSInteger line) {
    NSMutableOrderedSet *set = m[nm];
    if (set == nil) m[nm] = set = [NSMutableOrderedSet orderedSet];
    [set addObject: @(line)];
  };
  NSInteger line = 0;
  for (NSString *tok in (tmpl ? TRTokenizeTracks(tmpl) : nil))
    {
      if ([tok hasPrefix: @"["])
        {
          for (NSString *nm in TRLineNamesToken(tok)) add(nm, line);
          continue;
        }
      NSString *lt = [tok lowercaseString];
      if ([lt hasPrefix: @"repeat("] && [lt hasSuffix: @")"])
        {
          NSString *inner = [tok substringWithRange: NSMakeRange(7, [tok length] - 8)];
          NSRange comma = [inner rangeOfString: @","];
          if (comma.location == NSNotFound) continue;
          NSString *countS = [[[inner substringToIndex: comma.location]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
          int reps = ([countS isEqualToString: @"auto-fill"] || [countS isEqualToString: @"auto-fit"])
            ? autoReps : [countS intValue];
          NSArray *innerToks = TRTokenizeTracks([inner substringFromIndex: NSMaxRange(comma)]);
          for (int r = 0; r < reps; r++)
            for (NSString *it in innerToks)
              {
                if ([it hasPrefix: @"["])
                  for (NSString *nm in TRLineNamesToken(it)) add(nm, line);
                else
                  line++;
              }
          continue;
        }
      line++;
    }
  for (NSString *nm in areaEdges)
    {
      NSArray *edge = areaEdges[nm];
      add([nm stringByAppendingString: @"-start"], [edge[0] integerValue]);
      add([nm stringByAppendingString: @"-end"], [edge[1] integerValue]);
    }
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  for (NSString *nm in m)
    out[nm] = [[m[nm] array] sortedArrayUsingSelector: @selector(compare:)];
  return out;
}

/* A subgrid's named lines: its own, its areas' and its grid's. */
static NSDictionary *TRSubgridLines(NSString *tmpl, NSInteger count, NSDictionary *areas, NSDictionary *grids)
{
  NSMutableDictionary<NSString *, NSMutableSet *> *m = [NSMutableDictionary dictionary];
  void (^add)(NSString *, NSNumber *) = ^(NSString *nm, NSNumber *line) {
    if ([line integerValue] < 0 || [line integerValue] > count) return;
    if (m[nm] == nil) m[nm] = [NSMutableSet set];
    [m[nm] addObject: line];
  };
  NSInteger line = 0;
  for (NSArray *names in TRSubgridNames(tmpl, count + 1))
    {
      for (NSString *nm in names) add(nm, @(line));
      line++;
    }
  for (NSDictionary *d in @[ areas ?: @{}, grids ?: @{} ])
    for (NSString *nm in d) for (NSNumber *l in d[nm]) add(nm, l);
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  for (NSString *nm in m) out[nm] = [[m[nm] allObjects] sortedArrayUsingSelector: @selector(compare:)];
  return out;
}

/* The n-th line named `name` (n < 0 counts from the end). With fewer such
   lines, every implicit line past the explicit grid on that side counts
   as having the name (CSS Grid 8.3.1). */
static NSInteger TRNthNamedLine(NSArray<NSNumber *> *lines, NSInteger n, NSInteger explicitCount)
{
  NSInteger count = (NSInteger)[lines count];
  if (n > 0) return n <= count ? [lines[n - 1] integerValue] : explicitCount + (n - count);
  NSInteger m = -n;
  return m <= count ? [lines[count - m] integerValue] : -(m - count);
}

/* Line -> line index for one axis (negative: before the explicit grid;
   the caller adds implicit tracks there). Returns NO for auto and span. */
static BOOL TRResolveLine(TRLine l, NSString *name, NSInteger explicitCount, NSDictionary *lineNames,
                          BOOL isStart, NSInteger *out)
{
  if (l.kind == TRLineNumber && name == nil)
    {
      *out = l.n > 0 ? l.n - 1 : explicitCount + 1 + l.n;
      return YES;
    }
  if (l.kind == TRLineNumber)
    {
      *out = TRNthNamedLine(lineNames[name], l.n, explicitCount);
      return YES;
    }
  if (l.kind == TRLineName)
    {
      /* name-start / name-end first (an area's edge, or lines so named),
         else the first line called name. */
      NSArray *edge = lineNames[[name stringByAppendingString: isStart ? @"-start" : @"-end"]];
      if (edge) { *out = [edge[0] integerValue]; return YES; }
      *out = TRNthNamedLine(lineNames[name], 1, explicitCount);
      return YES;
    }
  return NO;
}

/* A span against a definite line: n lines (or the n-th line named `name`)
   forward from `from` (end side) or backward (start side). Implicit lines
   count as having the name, as in TRNthNamedLine. */
static NSInteger TRSpanLine(TRLine span, NSString *name, NSInteger from, BOOL forward,
                            NSInteger explicitCount, NSDictionary *lineNames)
{
  if (name == nil) return forward ? from + span.n : from - span.n;
  NSArray<NSNumber *> *lines = lineNames[name];
  NSInteger found = 0;
  if (forward)
    {
      for (NSNumber *x in lines)
        if ([x integerValue] > from && ++found == span.n) return [x integerValue];
      return MAX(from, explicitCount) + (span.n - found);
    }
  for (NSNumber *x in [lines reverseObjectEnumerator])
    if ([x integerValue] < from && ++found == span.n) return [x integerValue];
  return MIN(from, 0) - (span.n - found);
}

/* "Distribute extra space" (CSS Grid 2, 12.5.1) into the base sizes of
   tracks a..b-1, for one item: up to limits (each track's growth limit,
   capped by a fit-content() argument) among the affected tracks; then into
   the spanned tracks that aren't affected, up to their limits (CSSWG
   #3648); then beyond limits, into the affected tracks with an intrinsic
   max (maxContent: a max-content max; fit-content counts as max-content),
   or all affected tracks if none has one. */
static void TRDistributeBase(TRTrack *tr, const BOOL *limitSet, NSInteger a, NSInteger b,
                             double space, const BOOL *affected, BOOL maxContent)
{
  if (space <= 0) return;
  NSInteger n = b - a;
  double inc[n ? n : 1];
  for (NSInteger j = 0; j < n; j++) inc[j] = 0;
  double (^limitOf)(NSInteger) = ^double(NSInteger i) {
      double L = (limitSet[i] && !isinf(tr[i].limit)) ? tr[i].limit : INFINITY;
      if (tr[i].size.max.kind == TRBreadthFitContent) L = MIN(L, tr[i].size.max.value);
      return L;
  };
  double rem = space;
  for (int round = 0; round < 2 && rem > 0.0001; round++)
    {
      /* round 0: affected tracks; round 1: the spanned tracks that aren't. */
      BOOL any = NO;
      for (NSInteger i = a; i < b; i++)
        if (!tr[i].collapsed && (affected[i - a] == (round == 0))) any = YES;
      if (!any) continue;
      if (round == 1)
        {
          BOOL anyAffected = NO;
          for (NSInteger i = a; i < b; i++) if (affected[i - a]) anyAffected = YES;
          if (!anyAffected) continue;
        }
      for (int guard = 0; guard < 64 && rem > 0.0001; guard++)
        {
          int open = 0;
          for (NSInteger i = a; i < b; i++)
            if (!tr[i].collapsed && affected[i - a] == (round == 0)
                && tr[i].base + inc[i - a] < limitOf(i) - 0.0001) open++;
          if (open == 0) break;
          double share = rem / open;
          for (NSInteger i = a; i < b; i++)
            {
              if (tr[i].collapsed || affected[i - a] != (round == 0)) continue;
              double room = limitOf(i) - tr[i].base - inc[i - a];
              if (room <= 0.0001) continue;
              double add = MIN(share, room);
              inc[i - a] += add;
              rem -= add;
            }
        }
    }
  if (rem > 0.0001)
    {
      BOOL take[n ? n : 1];
      int nt = 0, na = 0;
      for (NSInteger i = a; i < b; i++)
        {
          take[i - a] = NO;
          if (!affected[i - a] || tr[i].collapsed) continue;
          na++;
          TRBreadthKind xk = tr[i].size.max.kind;
          take[i - a] = xk == TRBreadthMaxContent || xk == TRBreadthAuto || TRIsFitContent(xk)
                        || (!maxContent && xk == TRBreadthMinContent);
          if (take[i - a]) nt++;
        }
      for (NSInteger i = a; i < b; i++)
        {
          if (!affected[i - a] || tr[i].collapsed) continue;
          if (nt > 0 && take[i - a]) inc[i - a] += rem / nt;
          else if (nt == 0) inc[i - a] += rem / na;
        }
    }
  for (NSInteger i = a; i < b; i++) tr[i].base += inc[i - a];
}

static void TRSizeTracks(TRTrack *tr, NSInteger n, double avail, double gap,
                         TRGridItem *items, NSInteger nItems, BOOL columns,
                         TRAlign contentAlign, double minAvail, double maxAvail)
{
  /* Initialise. */
  for (NSInteger i = 0; i < n; i++)
    {
      if (tr[i].collapsed) { tr[i].base = tr[i].limit = 0; continue; }
      double mn = TRBreadthFixedValue(tr[i].size.min, avail);
      double mx = TRBreadthFixedValue(tr[i].size.max, avail);
      tr[i].base = isnan(mn) ? 0 : mn;
      if (tr[i].size.max.kind == TRBreadthFr) tr[i].limit = INFINITY;
      else tr[i].limit = isnan(mx) ? INFINITY : mx;
      if (!isnan(mx) && tr[i].limit < tr[i].base) tr[i].limit = tr[i].base;
    }
  BOOL limitSet[n ? n : 1];
  for (NSInteger i = 0; i < n; i++)
    limitSet[i] = !isinf(tr[i].limit) || tr[i].size.max.kind == TRBreadthFr;

  /* Intrinsic contributions: single-span items first, then spanning
     items distribute any shortfall over their intrinsic tracks. */
  for (int pass = 0; pass < 2; pass++)
    for (NSInteger k = 0; k < nItems; k++)
      {
        TRGridItem *it = &items[k];
        NSInteger a = columns ? it->c0 : it->r0, b = columns ? it->c1 : it->r1;
        NSInteger span = b - a;
        if ((pass == 0) != (span == 1)) continue;
        double minC = columns ? it->minW : it->h;      /* rows: content height at the column width */
        double maxC = columns ? it->maxW : it->h;
        BOOL crossesFlex = NO;
        for (NSInteger i = a; i < b; i++) if (tr[i].size.max.kind == TRBreadthFr) crossesFlex = YES;
        if (span == 1)
          {
            TRTrack *t = &tr[a];
            if (t->collapsed) continue;
            TRBreadthKind mk = t->size.min.kind;
            /* An automatic minimum is clamped so the margin box fits a fixed
               maximum track size (CSS Grid 6.6). */
            double minA = minC;
            double mg = columns ? it->margin[TREdgeLeft] + it->margin[TREdgeRight]
                                : it->margin[TREdgeTop] + it->margin[TREdgeBottom];
            TRValue autoSize = columns ? TRItemStyle(it)->width : TRItemStyle(it)->height;
            BOOL sizeAuto = autoSize.unit != TRUnitPoint && !TRIsPct(autoSize.unit);
            if (mk == TRBreadthAuto && (columns ? it->autoMinW : it->autoMinH))
              {
                /* The content-box part is clamped to the stretch fit (the max
                   less margins, padding and border), which still count. */
                double fx = TRBreadthFixedValue(t->size.max, avail);
                double pb = TRGBox(TRItemStyle(it), TRZeroValue(), NAN, columns, NAN);
                if (!isnan(fx)) minA = MIN(minC - mg - pb, MAX(0, fx - mg - pb)) + mg + pb;
              }
            else if (mk == TRBreadthAuto && sizeAuto)
              {
                /* An explicit min-width/height replaces the automatic minimum:
                   the contribution is that size (a border box) plus margins. */
                TRValue mv = columns ? TRItemStyle(it)->minWidth : TRItemStyle(it)->minHeight;
                double mn = TRGBox(TRItemStyle(it), mv, NAN, columns, NAN);
                /* A percentage can't resolve while the tracks are sized: 0. */
                if (isnan(mn) && TRIsPct(mv.unit)) mn = TRGBox(TRItemStyle(it), TRZeroValue(), NAN, columns, NAN);
                if (!isnan(mn)) minA = mn + mg;
              }
            if (mk == TRBreadthAuto) t->base = MAX(t->base, minA);
            else if (mk == TRBreadthMinContent)
              t->base = MAX(t->base, minC);
            else if (mk == TRBreadthMaxContent)
              t->base = MAX(t->base, maxC);
            TRBreadthKind xk = t->size.max.kind;
            if (xk == TRBreadthAuto || xk == TRBreadthMaxContent || TRIsFitContent(xk))
              { t->limit = limitSet[a] ? MAX(t->limit, maxC) : maxC; limitSet[a] = YES; }
            else if (xk == TRBreadthMinContent)
              { t->limit = limitSet[a] ? MAX(t->limit, minC) : minC; limitSet[a] = YES; }
          }
        else if (!crossesFlex)
          {
            /* A spanning item, in the phases of CSS Grid 12.5.1. */
            const double gapsS = gap * (span - 1);
            /* Its automatic minimum is clamped to the stretch fit when every
               spanned track has a fixed maximum (CSS Grid 6.6). */
            if (columns ? it->autoMinW : it->autoMinH)
              {
                double fixedSum = gapsS;
                BOOL allFixed = YES;
                for (NSInteger i = a; i < b && allFixed; i++)
                  {
                    double fx = TRBreadthFixedValue(tr[i].size.max, avail);
                    if (isnan(fx)) allFixed = NO; else fixedSum += fx;
                  }
                if (allFixed)
                  {
                    double mg = columns ? it->margin[TREdgeLeft] + it->margin[TREdgeRight]
                                        : it->margin[TREdgeTop] + it->margin[TREdgeBottom];
                    double pb = TRGBox(TRItemStyle(it), TRZeroValue(), NAN, columns, NAN);
                    minC = MIN(minC - mg - pb, MAX(0, fixedSum - mg - pb)) + mg + pb;
                  }
              }
            /* 1. Intrinsic minimums take its minimum contribution. */
            BOOL aff[span];
            double have = gapsS;
            for (NSInteger i = a; i < b; i++)
              {
                have += tr[i].base;
                TRBreadthKind mk = tr[i].size.min.kind;
                aff[i - a] = (mk == TRBreadthAuto || mk == TRBreadthMinContent || mk == TRBreadthMaxContent);
              }
            TRDistributeBase(tr, limitSet, a, b, minC - have, aff, NO);
            /* 2. Max-content minimums take its max-content contribution;
               so do auto minimums when the grid is sized under a
               max-content constraint (an indefinite width). */
            {
              double haveB = gapsS;
              const BOOL maxConstraint = columns && isnan(avail);
              for (NSInteger i = a; i < b; i++)
                {
                  haveB += tr[i].base;
                  TRBreadthKind mk = tr[i].size.min.kind;
                  aff[i - a] = (mk == TRBreadthMaxContent || (maxConstraint && mk == TRBreadthAuto));
                }
              TRDistributeBase(tr, limitSet, a, b, maxC - haveB, aff, YES);
            }
            /* 3. Growth limits, from the bases as they are now; a limit is
               never below its base. Intrinsic maximums take the min-content
               contribution, then max-content/auto/fit-content maximums take
               the max-content contribution. */
            for (int phase = 0; phase < 2; phase++)
              {
                double target = phase == 0 ? minC : maxC;
                double haveL = gapsS;
                int nTracks = 0;
                for (NSInteger i = a; i < b; i++)
                  {
                    haveL += (limitSet[i] && !isinf(tr[i].limit)) ? MAX(tr[i].limit, tr[i].base) : tr[i].base;
                    TRBreadthKind xk = tr[i].size.max.kind;
                    BOOL takes = phase == 0
                      ? (xk == TRBreadthAuto || xk == TRBreadthMaxContent || xk == TRBreadthMinContent || TRIsFitContent(xk))
                      : (xk == TRBreadthAuto || xk == TRBreadthMaxContent || TRIsFitContent(xk));
                    if (takes) nTracks++;
                  }
                double extraL = target - haveL;
                if (nTracks == 0 || extraL <= 0) continue;
                for (NSInteger i = a; i < b; i++)
                  {
                    TRBreadthKind xk = tr[i].size.max.kind;
                    BOOL takes = phase == 0
                      ? (xk == TRBreadthAuto || xk == TRBreadthMaxContent || xk == TRBreadthMinContent || TRIsFitContent(xk))
                      : (xk == TRBreadthAuto || xk == TRBreadthMaxContent || TRIsFitContent(xk));
                    if (!takes) continue;
                    double cur = (limitSet[i] && !isinf(tr[i].limit)) ? MAX(tr[i].limit, tr[i].base) : tr[i].base;
                    tr[i].limit = cur + extraL / nTracks;
                    limitSet[i] = YES;
                  }
              }
          }
      }
  for (NSInteger i = 0; i < n; i++)
    {
      if (!limitSet[i] && tr[i].size.max.kind != TRBreadthFr) tr[i].limit = tr[i].base;
      TRBreadthKind xk = tr[i].size.max.kind;
      if (TRIsFitContent(xk))
        {
          /* Capped at N; a percentage of an indefinite size leaves it uncapped. */
          double cap = xk == TRBreadthFitContent ? tr[i].size.max.value
            : (isnan(avail) ? INFINITY : tr[i].size.max.value * avail / 100.0);
          tr[i].limit = MIN(tr[i].limit, cap);
        }
      if (tr[i].limit < tr[i].base) tr[i].limit = tr[i].base;
    }

  double gaps = 0;
  NSInteger visible = 0;
  for (NSInteger i = 0; i < n; i++) if (!tr[i].collapsed) visible++;
  gaps = visible > 1 ? gap * (visible - 1) : 0;

  /* Maximise (CSS Grid 12.6). With an indefinite size (a max-content
     measurement) the free space is infinite: every track grows to its
     growth limit. Min-content measurements come in with a definite 0. */
  if (isnan(avail))
    for (NSInteger i = 0; i < n; i++)
      {
        if (tr[i].size.max.kind != TRBreadthFr && !isinf(tr[i].limit) && tr[i].limit > tr[i].base)
          tr[i].base = tr[i].limit;
      }
  else
    for (int guard = 0; guard < 8; guard++)
      {
        double used = gaps;
        int growable = 0;
        for (NSInteger i = 0; i < n; i++)
          {
            used += tr[i].base;
            if (tr[i].size.max.kind != TRBreadthFr && !isinf(tr[i].limit) && tr[i].limit > tr[i].base + 0.0001)
              growable++;
          }
        double free = avail - used;
        if (free <= 0.0001 || growable == 0) break;
        double share = free / growable;
        for (NSInteger i = 0; i < n; i++)
          if (tr[i].size.max.kind != TRBreadthFr && !isinf(tr[i].limit) && tr[i].limit > tr[i].base + 0.0001)
            tr[i].base = MIN(tr[i].limit, tr[i].base + share);
      }

  /* Flexible tracks. */
  BOOL anyFr = NO;
  for (NSInteger i = 0; i < n; i++) if (tr[i].size.max.kind == TRBreadthFr && !tr[i].collapsed) anyFr = YES;
  if (anyFr)
    {
      double frSize = 0;
      /* "Find the size of an fr" in a definite space. */
      double (^frFor)(double) = ^double(double space) {
          double fs = 0;
          BOOL inflexible[n ? n : 1];
          for (NSInteger i = 0; i < n; i++) inflexible[i] = (tr[i].size.max.kind != TRBreadthFr) || tr[i].collapsed;
          for (int guard = 0; guard < 16; guard++)
            {
              double leftover = space - gaps, sumFr = 0;
              for (NSInteger i = 0; i < n; i++)
                {
                  if (inflexible[i]) leftover -= tr[i].base;
                  else sumFr += tr[i].size.max.value;
                }
              if (sumFr <= 0) break;
              fs = MAX(0, leftover) / MAX(1.0, sumFr);
              BOOL changed = NO;
              for (NSInteger i = 0; i < n; i++)
                if (!inflexible[i] && tr[i].size.max.value * fs < tr[i].base)
                  { inflexible[i] = YES; changed = YES; }
              if (!changed) break;
            }
          return fs;
      };
      if (!isnan(avail))
        frSize = frFor(avail);
      else
        {
          /* Indefinite: the largest of each flexible track's base (divided
             by its flex factor when that is above 1) and each item's
             max-content over its flexible tracks (CSS Grid 12.7.1). */
          for (NSInteger i = 0; i < n; i++)
            if (tr[i].size.max.kind == TRBreadthFr && tr[i].size.max.value > 0)
              frSize = MAX(frSize, tr[i].base / MAX(1.0, tr[i].size.max.value));
          for (NSInteger k = 0; k < nItems; k++)
            {
              TRGridItem *it = &items[k];
              NSInteger a = columns ? it->c0 : it->r0, b = columns ? it->c1 : it->r1;
              double sumFr = 0, fixed = gap * (b - a - 1);
              for (NSInteger i = a; i < b; i++)
                {
                  if (tr[i].size.max.kind == TRBreadthFr) sumFr += tr[i].size.max.value;
                  else fixed += tr[i].base;
                }
              double maxC = columns ? it->maxW : it->h;
              if (sumFr > 0) frSize = MAX(frSize, (maxC - fixed) / MAX(1.0, sumFr));
            }
          /* If that would make the grid larger than its max (smaller than
             its min), redo it with that size as definite space. */
          double total = gaps;
          for (NSInteger i = 0; i < n; i++)
            total += (tr[i].size.max.kind == TRBreadthFr && !tr[i].collapsed)
              ? MAX(tr[i].base, tr[i].size.max.value * frSize) : tr[i].base;
          if (!isnan(maxAvail) && total > maxAvail) frSize = frFor(maxAvail);
          else if (!isnan(minAvail) && total < minAvail) frSize = frFor(minAvail);
        }
      for (NSInteger i = 0; i < n; i++)
        if (tr[i].size.max.kind == TRBreadthFr && !tr[i].collapsed)
          tr[i].base = MAX(tr[i].base, tr[i].size.max.value * frSize);
    }

  /* Stretch auto tracks into remaining space. */
  if (!isnan(avail) && (contentAlign == TRAlignNormal || contentAlign == TRAlignStretch))
    {
      double used = gaps;
      int autos = 0;
      for (NSInteger i = 0; i < n; i++)
        {
          used += tr[i].base;
          if (tr[i].size.max.kind == TRBreadthAuto && !tr[i].collapsed) autos++;
        }
      double free = avail - used;
      if (free > 0 && autos > 0)
        for (NSInteger i = 0; i < n; i++)
          if (tr[i].size.max.kind == TRBreadthAuto && !tr[i].collapsed) tr[i].base += free / autos;
    }
}

/* Positions tracks along an axis, honouring justify/align-content. */
static double TRPlaceTracks(TRTrack *tr, NSInteger n, double gap, double avail, TRAlign align, BOOL safe)
{
  double total = 0;
  NSInteger visible = 0;
  for (NSInteger i = 0; i < n; i++) if (!tr[i].collapsed) { total += tr[i].base; visible++; }
  total += visible > 1 ? gap * (visible - 1) : 0;
  double free = isnan(avail) ? 0 : avail - total;
  if (safe && free < 0) align = TRAlignStart;   /* safe: overflow aligns as start */
  double lead = 0, between = 0;
  switch (align)
    {
      case TRAlignEnd: case TRAlignFlexEnd: case TRAlignRight: lead = free; break;
      case TRAlignCenter: lead = free / 2; break;
      case TRAlignSpaceBetween: if (free > 0 && visible > 1) between = free / (visible - 1); break;
      case TRAlignSpaceAround: if (free > 0 && visible > 0) { between = free / visible; lead = between / 2; } break;
      case TRAlignSpaceEvenly: if (free > 0) { between = free / (visible + 1); lead = between; } break;
      default: break;
    }
  double pos = lead;
  BOOL first = YES;
  for (NSInteger i = 0; i < n; i++)
    {
      if (tr[i].collapsed) { tr[i].pos = pos; continue; }
      if (!first) pos += gap + between;
      tr[i].pos = pos;
      pos += tr[i].base;
      first = NO;
    }
  return total;
}

static double TRSpanSize(TRTrack *tr, NSInteger a, NSInteger b)
{
  if (b <= a) return 0;
  NSInteger last = b - 1;
  return tr[last].pos + tr[last].base - tr[a].pos;
}

static int TRCompareItemOrder(const void *x, const void *y)
{
  const TRGridItem *a = x, *b = y;
  if (a->s->order != b->s->order) return a->s->order < b->s->order ? -1 : 1;
  return a->docOrder < b->docOrder ? -1 : (a->docOrder > b->docOrder ? 1 : 0);
}

static TRSize TRGridRun(TRNode *node, const TRStyleStorage *s, const TRFloat pad[4], const TRFloat border[4],
                        TRFloat aw, TRFloat ah, TRMeasureMode wm, TRMeasureMode hm,
                        TRFloat ow, TRFloat oh, BOOL perform, TRDirection dir, TRGridUp *up);

TRSize TRLayoutGrid(TRNode *node, const TRStyleStorage *s, TRFloat pad[4], TRFloat border[4],
                    TRFloat aw, TRFloat ah, TRMeasureMode wm, TRMeasureMode hm,
                    TRFloat ow, TRFloat oh, BOOL perform, TRDirection dir);

TRSize TRLayoutGrid(TRNode *node, const TRStyleStorage *s, TRFloat pad[4], TRFloat border[4],
                    TRFloat aw, TRFloat ah, TRMeasureMode wm, TRMeasureMode hm,
                    TRFloat ow, TRFloat oh, BOOL perform, TRDirection dir)
{
  return TRGridRun(node, s, pad, border, aw, ah, wm, hm, ow, oh, perform, dir, NULL);
}

/* An edge of a subgrid along an axis: its margin, border and padding. */
static double TRSubgridEdge(const TRStyleStorage *cs, TREdge e, double areaW)
{
  return TRGZero(TRGResolve(cs->margin[e], areaW)) + TRGZero(TRGResolve(cs->border[e], areaW)) + TRGZero(TRGResolve(cs->padding[e], areaW));
}

static inline TREdge TRStartEdge(int axis, TRDirection dir)
{
  return axis ? TREdgeTop : dir == TRDirectionRTL ? TREdgeRight : TREdgeLeft;
}
static inline TREdge TREndEdge(int axis, TRDirection dir)
{
  return axis ? TREdgeBottom : dir == TRDirectionRTL ? TREdgeLeft : TREdgeRight;
}

/* Half of what a subgrid's gap is over its grid's: its inner tracks are
   that much smaller at each side, with their gaps centred on the grid's
   (CSS Grid 2, 9). */
static double TRSubgridShift(const TRStyleStorage *cs, const TRSubgrid *g, int axis, double inner)
{
  BOOL set = axis ? cs->rowGapSet : cs->columnGapSet;
  return set ? (MAX(0, TRGZero(TRGResolve(axis ? cs->rowGap : cs->columnGap, inner))) - g->gap[axis]) / 2 : 0;
}

/* The items the tracks of an axis are sized by: a subgrid along it counts
   by its own items, and as an empty one with its edges. NULL: no
   subgrid, the grid's own. */
static NSMutableData *TRTrackItems(TRGridItem *items, NSInteger n, int axis, TRDirection dir, const double *widths)
{
  BOOL any = NO;
  for (NSInteger k = 0; k < n && !any; k++) any = axis ? items[k].subR : items[k].subC;
  if (!any) return nil;
  NSMutableData *all = [NSMutableData data];
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      if (!(axis ? it->subR : it->subC)) { [all appendBytes: it length: sizeof *it]; continue; }
      const TRStyleStorage *cs = it->s;
      TRSubgrid *g = it->node->_subgrid;
      double areaW = widths ? widths[k] : NAN;
      TRGridUp up = { axis, [NSMutableData data] };
      TRFloat pad[4], border[4];
      for (int e = 0; e < 4; e++)
        {
          pad[e] = TRGZero(TRGResolve(cs->padding[e], areaW));
          border[e] = TRGZero(TRGResolve(cs->border[e], areaW));
        }
      double w = NAN;
      if (axis) w = it->w;
      TRGridRun(it->node, cs, pad, border, w, NAN, isnan(w) ? TRMeasureModeUndefined : TRMeasureModeExactly, TRMeasureModeUndefined,
                areaW, NAN, NO, dir, &up);
      const double start = TRSubgridEdge(cs, TRStartEdge(axis, dir), areaW), end = TRSubgridEdge(cs, TREndEdge(axis, dir), areaW);
      const double shift = TRSubgridShift(cs, g, axis, NAN);
      TRGridItem empty = *it;
      empty.resolved = NO;
      empty.subC = empty.subR = empty.inBase = NO;
      empty.autoMinW = empty.autoMinH = NO;
      empty.minW = empty.maxW = empty.h = start + end;
      /* Its own sizes don't count along a subgridded axis. */
      static TRStyleStorage plain;
      static dispatch_once_t once;
      dispatch_once(&once, ^{ plain = TRStyleStorageInitial(); });
      empty.s = &plain;
      empty.autoMinW = empty.autoMinH = YES;
      [all appendBytes: &empty length: sizeof empty];
      TRGridItem *in = [up.items mutableBytes];
      const NSInteger count = [up.items length] / sizeof(TRGridItem), from = axis ? it->r0 : it->c0;
      for (NSInteger j = 0; j < count; j++)
        {
          NSInteger a = axis ? in[j].r0 : in[j].c0, b = axis ? in[j].r1 : in[j].c1;
          double before = a == 0 ? start : shift, after = b == g->count[axis] ? end : shift;
          in[j].margin[TRStartEdge(axis, dir)] += before;
          in[j].margin[TREndEdge(axis, dir)] += after;
          if (axis) { in[j].h += before + after; in[j].baseAsc += before; in[j].r0 = from + a; in[j].r1 = from + b; }
          else { in[j].minW += before + after; in[j].maxW += before + after; in[j].c0 = from + a; in[j].c1 = from + b; }
        }
      [all appendData: up.items];
    }
  return all;
}

/* Gives a subgrid the tracks a..b of an axis, sized. */
static void TRGiveTracks(TRGridItem *it, int axis, const TRTrack *tr, const double *ascents)
{
  TRSubgrid *g = it->node->_subgrid;
  NSInteger a = axis ? it->r0 : it->c0, b = axis ? it->r1 : it->c1;
  NSMutableData *d = [NSMutableData dataWithLength: sizeof(double) * 3 * (b - a)];
  double *v = [d mutableBytes];
  for (NSInteger i = a; i < b; i++)
    {
      v[3 * (i - a)] = tr[i].pos - tr[a].pos;
      v[3 * (i - a) + 1] = tr[i].pos + tr[i].base - tr[a].pos;
      v[3 * (i - a) + 2] = ascents ? ascents[i] : 0;
    }
  if (g->known[axis] && [g->tracks[axis] isEqualToData: d]) return;
  g->known[axis] = YES;
  g->tracks[axis] = d;
  g->size[axis] = v[3 * (b - a) - 2];
  TRForgetLayout(it->node);
}

/* A subgrid's own tracks from those: without its edges, and with its gap. */
static void TRTakeTracks(const TRSubgrid *g, int axis, const TRStyleStorage *cs, TRDirection dir, double areaW, TRTrack *tr)
{
  const double *v = [g->tracks[axis] bytes];
  const double start = TRSubgridEdge(cs, TRStartEdge(axis, dir), areaW), end = TRSubgridEdge(cs, TREndEdge(axis, dir), areaW);
  const double shift = TRSubgridShift(cs, g, axis, MAX(0, g->size[axis] - start - end)), inner = MAX(0, g->size[axis] - start - end);
  for (NSInteger i = 0; i < g->count[axis]; i++)
    {
      double a = i == 0 ? 0 : v[3 * i] + shift - start;
      double b = i == g->count[axis] - 1 ? inner : v[3 * i + 1] - shift - start;
      a = MIN(MAX(0, a), inner);
      tr[i].pos = a;
      tr[i].base = MAX(0, MIN(b, inner) - a);
      tr[i].limit = tr[i].base;
      tr[i].size.min.kind = tr[i].size.max.kind = TRBreadthFixed;
      tr[i].size.min.value = tr[i].size.max.value = tr[i].base;
    }
}

static TRSize TRGridRun(TRNode *node, const TRStyleStorage *s, const TRFloat pad[4], const TRFloat border[4],
                        TRFloat aw, TRFloat ah, TRMeasureMode wm, TRMeasureMode hm,
                        TRFloat ow, TRFloat oh, BOOL perform, TRDirection dir, TRGridUp *up)
{
  TRStyle *st = node->_style;
  const double pbW = pad[TREdgeLeft] + pad[TREdgeRight] + border[TREdgeLeft] + border[TREdgeRight];
  const double pbH = pad[TREdgeTop] + pad[TREdgeBottom] + border[TREdgeTop] + border[TREdgeBottom];
  const double innerW = wm == TRMeasureModeUndefined ? NAN : MAX(0, aw - pbW);
  const double innerH = hm == TRMeasureModeExactly ? MAX(0, ah - pbH) : NAN;
  /* A subgrid's axes, with the tracks it was given. */
  TRSubgrid *given = node->_subgrid;
  if (given && given->parent != (__bridge void *)node->_parent) given = nil;
  const BOOL subC = given && given->count[0] > 0, subR = given && given->count[1] > 0;
  const BOOL hasC = subC && given->known[0], hasR = subR && given->known[1];
  double colGap = MAX(0, isnan(TRGResolve(s->columnGap, innerW)) ? 0 : TRGResolve(s->columnGap, innerW));
  double rowGap = MAX(0, isnan(TRGResolve(s->rowGap, innerH)) ? 0 : TRGResolve(s->rowGap, innerH));
  if (subC && !s->columnGapSet) colGap = given->gap[0];
  if (subR && !s->rowGapSet) rowGap = given->gap[1];
  const BOOL rtl = (dir == TRDirectionRTL);
  /* The grid's own min/max as inner sizes (NAN = none), which bound fr
     tracks in an indefinite space. */
  double mxW = TRGBox(s, s->maxWidth, ow, YES, ow), mnW = TRGBox(s, s->minWidth, ow, YES, ow);
  double mxH = TRGBox(s, s->maxHeight, oh, NO, ow), mnH = TRGBox(s, s->minHeight, oh, NO, ow);
  const double minInnerW = isnan(mnW) ? NAN : MAX(0, mnW - pbW), minInnerH = isnan(mnH) ? NAN : MAX(0, mnH - pbH);
  /* A min larger than the max wins (CSS 2.1 10.4/10.7). */
  const double maxInnerW = isnan(mxW) ? NAN : MAX(MAX(0, mxW - pbW), isnan(minInnerW) ? 0 : minInnerW);
  const double maxInnerH = isnan(mxH) ? NAN : MAX(MAX(0, mxH - pbH), isnan(minInnerH) ? 0 : minInnerH);

  /* ---- Explicit grid ---- */
  NSInteger nCols = 0, nRows = 0, fitStartC, fitLenC, fitStartR, fitLenR;
  /* A shrink-to-fit width is indefinite while the tracks are found: with a
     definite max-width (or else min-width), auto-repeat counts against
     that (7.2.3.2). */
  const double repInnerW = (wm == TRMeasureModeAtMost && (!isnan(maxInnerW) || !isnan(minInnerW))) ? NAN : innerW;
  int autoRepsC = 0, autoRepsR = 0;
  TRTrack *colsT = TRBuildTracks(st->_gridTemplateColumns, repInnerW, colGap, &nCols, &fitStartC, &fitLenC, minInnerW, maxInnerW, &autoRepsC);
  TRTrack *rowsT = TRBuildTracks(st->_gridTemplateRows, innerH, rowGap, &nRows, &fitStartR, &fitLenR, minInnerH, maxInnerH, &autoRepsR);
  for (int axis = 0; axis < 2; axis++)
    if (axis ? subR : subC)
      {
        TRTrack **tp = axis ? &rowsT : &colsT;
        NSInteger count = given->count[axis];
        free(*tp);
        *tp = calloc((size_t)count, sizeof(TRTrack));
        for (NSInteger i = 0; i < count; i++) (*tp)[i].size = (TRTrackSize){ { TRBreadthAuto, 0 }, { TRBreadthAuto, 0 } };
        if (given->known[axis]) TRTakeTracks(given, axis, s, dir, ow, *tp);
        if (axis) { nRows = count; fitStartR = -1; } else { nCols = count; fitStartC = -1; }
      }
  NSArray *areas = st->_gridTemplateAreas;
  NSInteger areaRows = [areas count], areaCols = areaRows ? [areas[0] count] : 0;
  NSInteger explicitCols = subC ? nCols : MAX(nCols, areaCols), explicitRows = subR ? nRows : MAX(nRows, areaRows);
  NSMutableDictionary *colAreas = [NSMutableDictionary dictionary], *rowAreas = [NSMutableDictionary dictionary];
  for (NSInteger r = 0; r < areaRows; r++)
    for (NSInteger c = 0; c < areaCols; c++)
      {
        NSString *nm = areas[r][c];
        if ([nm isEqualToString: @"."]) continue;
        NSArray *cl = colAreas[nm], *rl = rowAreas[nm];
        colAreas[nm] = @[@(cl ? MIN([cl[0] integerValue], c) : c), @(cl ? MAX([cl[1] integerValue], c + 1) : c + 1)];
        rowAreas[nm] = @[@(rl ? MIN([rl[0] integerValue], r) : r), @(rl ? MAX([rl[1] integerValue], r + 1) : r + 1)];
      }
  /* `subgrid` with no grid around it is none (CSS Grid 2, 9). */
  BOOL noneC = subC || TRSubgridNames(st->_gridTemplateColumns, 0) != nil, noneR = subR || TRSubgridNames(st->_gridTemplateRows, 0) != nil;
  NSDictionary *colLines = TRLineNameMap(noneC ? nil : st->_gridTemplateColumns, autoRepsC, colAreas);
  NSDictionary *rowLines = TRLineNameMap(noneR ? nil : st->_gridTemplateRows, autoRepsR, rowAreas);
  if (subC) colLines = TRSubgridLines(st->_gridTemplateColumns, given->count[0], colLines, given->names[0]);
  if (subR) rowLines = TRSubgridLines(st->_gridTemplateRows, given->count[1], rowLines, given->names[1]);

  /* ---- Items and placement ---- */
  NSArray *children = TRLayoutChildren(node);
  NSUInteger nc = [children count];
  TRGridItem *items = calloc(nc ? nc : 1, sizeof(TRGridItem));
  NSInteger n = 0;
  for (NSUInteger i = 0; i < nc; i++)
    {
      TRNode *c = children[i];
      const TRStyleStorage *cs = TRChildStyle(c, dir);
      if (TRNodeIsNone(c)) continue;
      c->_pctIndefH = NO;   /* a grid area is definite */
      if (cs->position == TRPositionAbsolute) continue;
      items[n].node = c; items[n].s = cs; items[n].docOrder = (NSInteger)i;
      n++;
    }
  if (n > 1) qsort(items, (size_t)n, sizeof(TRGridItem), TRCompareItemOrder);
  /* Size keywords: measured without a grid area for the track sizing
     (fit-content is max-content, stretch auto); measured again in the
     area once it is known. */
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      const TRStyleStorage *r = TRResolveSizeKeywords(it->node, it->s, &it->kw, NAN, NAN, NAN, NAN, YES, dir);
      it->resolved = r != it->s;
    }

  BOOL colFlow = s->gridAutoFlowColumn;
  const BOOL dense = s->gridAutoFlowDense;
  NSInteger gridCols = MAX(explicitCols, 1), gridRows = MAX(explicitRows, 0);
  /* Occupancy, grown on demand: major axis = rows for row flow. */
  /* __block: the minor axis can widen below, and the blocks must see it. */
  __block NSMutableData *occ = [NSMutableData data];
  __block NSInteger occMinor = colFlow ? MAX(explicitRows, 1) : gridCols;
  #define OCC(major, minor) (((char *)[occ mutableBytes])[(major) * occMinor + (minor)])

  BOOL (^fits)(NSInteger, NSInteger, NSInteger, NSInteger) = ^BOOL(NSInteger maj, NSInteger min, NSInteger majSpan, NSInteger minSpan) {
    if (min + minSpan > occMinor) return NO;
    NSInteger rowsNeeded = maj + majSpan;
    if ((NSInteger)[occ length] < rowsNeeded * occMinor) [occ setLength: rowsNeeded * occMinor];
    for (NSInteger a = maj; a < maj + majSpan; a++)
      for (NSInteger b = min; b < min + minSpan; b++)
        if (OCC(a, b)) return NO;
    return YES;
  };
  void (^mark)(NSInteger, NSInteger, NSInteger, NSInteger) = ^(NSInteger maj, NSInteger min, NSInteger majSpan, NSInteger minSpan) {
    NSInteger rowsNeeded = maj + majSpan;
    if ((NSInteger)[occ length] < rowsNeeded * occMinor) [occ setLength: rowsNeeded * occMinor];
    for (NSInteger a = maj; a < maj + majSpan; a++)
      for (NSInteger b = min; b < min + minSpan; b++)
        OCC(a, b) = 1;
  };

  /* Resolve definite lines first; items spanning past the explicit
     minor axis widen it before any auto-placement. */
  typedef struct { BOOL rDef, cDef; NSInteger rs, rspan, cs, cspan; } TRPlace;
  TRPlace *pl = calloc(n ? n : 1, sizeof(TRPlace));
  for (NSInteger k = 0; k < n; k++)
    {
      TRStyle *cst = items[k].node->_style;
      TRLine a, b;
      for (int axis = 0; axis < 2; axis++)
        {
          NSString *sv = axis == 0 ? cst->_gridRowStart : cst->_gridColumnStart;
          NSString *ev = axis == 0 ? cst->_gridRowEnd : cst->_gridColumnEnd;
          NSString *aName = nil, *bName = nil;
          TRParseLine(sv, &a, &aName);
          TRParseLine(ev, &b, &bName);
          NSInteger expl = axis == 0 ? explicitRows : explicitCols;
          NSDictionary *names = axis == 0 ? rowLines : colLines;
          NSInteger si = 0, ei = 0;
          BOOL sDef = TRResolveLine(a, aName, expl, names, YES, &si);
          BOOL eDef = TRResolveLine(b, bName, expl, names, NO, &ei);
          NSInteger span = 1;
          /* A subgrid that names its lines spans them, unless told. */
          if (a.kind == TRLineAuto && b.kind == TRLineAuto && items[k].s->display == TRDisplayGrid)
            span = MAX(1, (NSInteger)[TRSubgridNames(axis == 0 ? cst->_gridTemplateRows : cst->_gridTemplateColumns, 0) count] - 1);
          BOOL def = NO;
          NSInteger start = 0;
          if (sDef && !eDef && b.kind == TRLineSpan) { ei = TRSpanLine(b, bName, si, YES, expl, names); eDef = YES; }
          else if (eDef && !sDef && a.kind == TRLineSpan) { si = TRSpanLine(a, aName, ei, NO, expl, names); sDef = YES; }
          if (sDef && eDef) { if (ei < si) { NSInteger t = si; si = ei; ei = t; } if (ei == si) ei = si + 1; start = si; span = ei - si; def = YES; }
          else if (sDef) { start = si; span = 1; def = YES; }
          else if (eDef) { start = ei - 1; span = 1; def = YES; }
          /* Auto-placed: a span to a named line counts as span 1 (8.3.1). */
          else if (a.kind == TRLineSpan) span = aName ? 1 : a.n;
          else if (b.kind == TRLineSpan) span = bName ? 1 : b.n;
          if (axis == 0 ? subR : subC)
            {
              /* No lines outside a subgrid's own. */
              NSInteger to = MIN(MAX(start + span, 1), expl);
              start = MIN(MAX(start, 0), expl - 1);
              span = def ? MAX(1, to - start) : MIN(span, expl);
            }
          if (axis == 0) { pl[k].rDef = def; pl[k].rs = start; pl[k].rspan = span; }
          else { pl[k].cDef = def; pl[k].cs = start; pl[k].cspan = span; }
        }
      NSInteger minorEnd = colFlow ? (pl[k].rDef ? pl[k].rs + pl[k].rspan : pl[k].rspan)
                                   : (pl[k].cDef ? pl[k].cs + pl[k].cspan : pl[k].cspan);
      if (minorEnd > occMinor)
        {
          /* Widen the minor axis: re-layout occupancy rows. */
          NSInteger rowsHave = [occ length] / (occMinor ? occMinor : 1);
          NSMutableData *n2 = [NSMutableData dataWithLength: rowsHave * minorEnd];
          for (NSInteger r = 0; r < rowsHave; r++)
            memcpy((char *)[n2 mutableBytes] + r * minorEnd, (char *)[occ bytes] + r * occMinor, occMinor);
          occ = n2;
          occMinor = minorEnd;
        }
    }
  /* Lines before the explicit grid (CSS Grid 8.3): implicit tracks are
     added there, and every placement shifts by their count. */
  NSInteger offR = 0, offC = 0;
  for (NSInteger k = 0; k < n; k++)
    {
      if (pl[k].rDef) offR = MAX(offR, -pl[k].rs);
      if (pl[k].cDef) offC = MAX(offC, -pl[k].cs);
    }
  if (offR > 0 || offC > 0)
    {
      NSInteger minorNeed = occMinor + (colFlow ? offR : offC);
      for (NSInteger k = 0; k < n; k++)
        {
          if (pl[k].rDef) pl[k].rs += offR;
          if (pl[k].cDef) pl[k].cs += offC;
          NSInteger minorEnd = colFlow ? (pl[k].rDef ? pl[k].rs + pl[k].rspan : pl[k].rspan)
                                       : (pl[k].cDef ? pl[k].cs + pl[k].cspan : pl[k].cspan);
          minorNeed = MAX(minorNeed, minorEnd);
        }
      occ = [NSMutableData data];   /* nothing is marked yet */
      occMinor = minorNeed;
      gridRows += offR; gridCols += offC;
    }

  /* 1. fully definite items */
  for (NSInteger k = 0; k < n; k++)
    if (pl[k].rDef && pl[k].cDef)
      {
        NSInteger maj = colFlow ? pl[k].cs : pl[k].rs, min = colFlow ? pl[k].rs : pl[k].cs;
        NSInteger ms = colFlow ? pl[k].cspan : pl[k].rspan, ns = colFlow ? pl[k].rspan : pl[k].cspan;
        mark(maj, min, ms, ns);
      }
  /* Widens the minor axis (adds implicit tracks), keeping the marks. */
  void (^widen)(NSInteger) = ^(NSInteger minorEnd) {
    if (minorEnd <= occMinor) return;
    NSInteger rowsHave = [occ length] / (occMinor ? occMinor : 1);
    NSMutableData *n2 = [NSMutableData dataWithLength: rowsHave * minorEnd];
    for (NSInteger r = 0; r < rowsHave; r++)
      memcpy((char *)[n2 mutableBytes] + r * minorEnd, (char *)[occ bytes] + r * occMinor, occMinor);
    occ = n2;
    occMinor = minorEnd;
  };

  /* 2. items locked to a major line (CSS Grid 8.5 step 2), in order: each
     goes past the previous one placed in its line, adding minor tracks
     when it runs out. */
  NSMutableDictionary *lineCursor = [NSMutableDictionary dictionary];
  for (NSInteger k = 0; k < n; k++)
    {
      if (pl[k].rDef && pl[k].cDef) continue;
      BOOL majDef = colFlow ? pl[k].cDef : pl[k].rDef;
      if (!majDef) continue;
      NSInteger maj = colFlow ? pl[k].cs : pl[k].rs;
      NSInteger majSpan = colFlow ? pl[k].cspan : pl[k].rspan, minSpan = colFlow ? pl[k].rspan : pl[k].cspan;
      /* dense: search from the start of the line, not past earlier items. */
      NSInteger min = dense ? 0 : [lineCursor[@(maj)] integerValue];
      for (;;)
        {
          widen(min + minSpan);
          if (fits(maj, min, majSpan, minSpan)) break;
          min++;
        }
      mark(maj, min, majSpan, minSpan);
      lineCursor[@(maj)] = @(min + minSpan);
      if (colFlow) { pl[k].rs = min; } else { pl[k].cs = min; }
      if (colFlow) pl[k].rDef = YES; else pl[k].cDef = YES;   /* placed */
    }

  /* 3. the rest, in order, with a sparse cursor */
  NSInteger curMaj = 0, curMin = 0;
  for (NSInteger k = 0; k < n; k++)
    {
      if (pl[k].rDef && pl[k].cDef) continue;
      BOOL majDef = colFlow ? pl[k].cDef : pl[k].rDef;
      BOOL minDef = colFlow ? pl[k].rDef : pl[k].cDef;
      NSInteger majStart = colFlow ? pl[k].cs : pl[k].rs, minStart = colFlow ? pl[k].rs : pl[k].cs;
      NSInteger majSpan = colFlow ? pl[k].cspan : pl[k].rspan, minSpan = colFlow ? pl[k].rspan : pl[k].cspan;
      NSInteger maj, min;
      if (dense) { curMaj = 0; curMin = 0; }   /* dense: every search starts at the beginning */
      if (majDef)
        {
          maj = majStart;   /* not reached: placed in step 2 */
          min = 0;
        }
      else if (minDef)
        {
          min = minStart;
          maj = curMaj;
          if (min < curMin) maj++;
          while (!fits(maj, min, majSpan, minSpan)) maj++;
          curMaj = maj; curMin = min + minSpan;
        }
      else
        {
          maj = curMaj; min = curMin;
          for (;;)
            {
              if (min + minSpan > occMinor) { maj++; min = 0; continue; }
              if (fits(maj, min, majSpan, minSpan)) break;
              min++;
            }
          curMaj = maj; curMin = min + minSpan;
        }
      mark(maj, min, majSpan, minSpan);
      if (colFlow) { pl[k].cs = maj; pl[k].rs = min; } else { pl[k].rs = maj; pl[k].cs = min; }
    }
  for (NSInteger k = 0; k < n; k++)
    {
      /* What found no room in a subgrid goes over its last tracks. */
      if (subR) pl[k].rs = MIN(pl[k].rs, nRows - pl[k].rspan);
      if (subC) pl[k].cs = MIN(pl[k].cs, nCols - pl[k].cspan);
      items[k].r0 = pl[k].rs; items[k].r1 = pl[k].rs + pl[k].rspan;
      items[k].c0 = pl[k].cs; items[k].c1 = pl[k].cs + pl[k].cspan;
      gridRows = MAX(gridRows, items[k].r1);
      gridCols = MAX(gridCols, items[k].c1);
    }
  free(pl);
  #undef OCC

  /* ---- Implicit tracks ---- */
  TRAutoTracks autoCols = TRAutoTrackSizes(st->_gridAutoColumns), autoRows = TRAutoTrackSizes(st->_gridAutoRows);
  for (int axis = 0; axis < 2; axis++)
    {
      NSInteger off = axis == 0 ? offR : offC;
      if (off <= 0) continue;
      TRTrack **tp = axis == 0 ? &rowsT : &colsT;
      NSInteger *np = axis == 0 ? &nRows : &nCols;
      TRTrack *nt = calloc((size_t)(*np + off), sizeof(TRTrack));
      for (NSInteger i = 0; i < off; i++)
        nt[i].size = TRAutoBefore(axis == 0 ? &autoRows : &autoCols, off - 1 - i);
      if (*np) memcpy(nt + off, *tp, sizeof(TRTrack) * (size_t)*np);
      free(*tp);
      *tp = nt;
      *np += off;
      if (axis == 0) { if (fitStartR >= 0) fitStartR += off; }
      else { if (fitStartC >= 0) fitStartC += off; }
    }
  if (gridCols > nCols)
    {
      colsT = realloc(colsT, sizeof(TRTrack) * gridCols);
      for (NSInteger i = nCols; i < gridCols; i++)
        { memset(&colsT[i], 0, sizeof(TRTrack)); colsT[i].size = TRAutoAfter(&autoCols, i - nCols); }
      nCols = gridCols;
    }
  if (gridRows > nRows)
    {
      rowsT = realloc(rowsT, sizeof(TRTrack) * (gridRows ? gridRows : 1));
      for (NSInteger i = nRows; i < gridRows; i++)
        { memset(&rowsT[i], 0, sizeof(TRTrack)); rowsT[i].size = TRAutoAfter(&autoRows, i - nRows); }
      nRows = gridRows;
    }
  /* auto-fit: empty repeated tracks collapse. */
  for (int axis = 0; axis < 2; axis++)
    {
      NSInteger fs = axis ? fitStartR : fitStartC, fl = axis ? fitLenR : fitLenC;
      TRTrack *t = axis ? rowsT : colsT;
      for (NSInteger i = fs; fs >= 0 && i < fs + fl; i++)
        {
          BOOL used = NO;
          for (NSInteger k = 0; k < n && !used; k++)
            used = axis ? (items[k].r0 <= i && i < items[k].r1) : (items[k].c0 <= i && i < items[k].c1);
          t[i].collapsed = !used;
        }
    }

  /* ---- Subgrids among the items ---- */
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      TRStyle *cst = it->node->_style;
      TRDirection own = cst->_s.direction == TRDirectionInherit ? dir : cst->_s.direction;
      BOOL isGrid = it->s->display == TRDisplayGrid;
      /* One that runs the other way would have the columns in reverse:
         it keeps its own. */
      it->subC = isGrid && own == dir && TRSubgridNames(cst->_gridTemplateColumns, 0) != nil;
      it->subR = isGrid && TRSubgridNames(cst->_gridTemplateRows, 0) != nil;
      if (!it->subC && !it->subR)
        {
          if (it->node->_subgrid) { it->node->_subgrid = nil; TRForgetLayout(it->node); }
          continue;
        }
      node->_hasSubgrids = YES;
      TRSubgrid *was = it->node->_subgrid, *g = [TRSubgrid new];
      g->parent = (__bridge void *)it->node->_parent;
      for (int axis = 0; axis < 2; axis++)
        {
          if (!(axis ? it->subR : it->subC)) continue;
          NSInteger from = axis ? it->r0 : it->c0;
          g->count[axis] = (axis ? it->r1 : it->c1) - from;
          g->gap[axis] = axis ? rowGap : colGap;
          NSDictionary *lines = axis ? rowLines : colLines;
          NSMutableDictionary *mine = [NSMutableDictionary dictionary];
          for (NSString *nm in lines)
            {
              NSMutableArray *at = [NSMutableArray array];
              for (NSNumber *l in lines[nm])
                {
                  NSInteger i = [l integerValue] + (axis ? offR : offC) - from;
                  if (i >= 0 && i <= g->count[axis]) [at addObject: @(i)];
                }
              if ([at count]) mine[nm] = at;
            }
          g->names[axis] = mine;
        }
      /* The tracks it has from the last run stay until this one has sized
         them: the same again, and its layout is still good. */
      BOOL same = was && was->parent == g->parent;
      for (int axis = 0; axis < 2 && same; axis++)
        same = was->count[axis] == g->count[axis] && was->gap[axis] == g->gap[axis]
               && (was->names[axis] == g->names[axis] || [was->names[axis] isEqual: g->names[axis]]);
      if (!same) { it->node->_subgrid = g; TRForgetLayout(it->node); }
    }

  /* ---- Item resolved margins and content widths ---- */
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      const TRStyleStorage *cs = TRItemStyle(it);
      for (int e = 0; e < 4; e++)
        {
          it->marginAuto[e] = cs->margin[e].unit == TRUnitAuto;
          /* Percentages resolve against the grid area's width, which isn't
             known yet: they count as 0 while the columns are sized. */
          double m = TRGResolve(cs->margin[e], NAN);
          it->margin[e] = isnan(m) ? 0 : m;
        }
      double mh = it->margin[TREdgeLeft] + it->margin[TREdgeRight];
      it->autoMinW = cs->width.unit != TRUnitPoint && !TRIsPct(cs->width.unit) && cs->minWidth.unit == TRUnitAuto;
      it->autoMinH = cs->height.unit != TRUnitPoint && !TRIsPct(cs->height.unit) && cs->minHeight.unit == TRUnitAuto;
      if (it->subC)
        {
          /* Always as wide as its columns, whatever its style. */
          it->marginAuto[TREdgeLeft] = it->marginAuto[TREdgeRight] = NO;
          continue;
        }
      double sw = TRGBox(cs, cs->width, NAN, YES, NAN);
      if (!isnan(sw))
        it->minW = it->maxW = sw + mh;
      else
        {
          TRSize mn = TRLayoutNode(it->node, 0, NAN, TRMeasureModeAtMost, TRMeasureModeUndefined, NAN, NAN, NO, dir);
          TRSize mx = TRLayoutNode(it->node, NAN, NAN, TRMeasureModeUndefined, TRMeasureModeUndefined, NAN, NAN, NO, dir);
          it->minW = mn.width + mh;
          it->maxW = MAX(mx.width, mn.width) + mh;
        }
    }

  /* ---- Columns ---- */
  NSMutableData *forCols = TRTrackItems(items, n, 0, dir, NULL);
  TRGridItem *colItems = forCols ? [forCols mutableBytes] : items;
  const NSInteger nColItems = forCols ? (NSInteger)([forCols length] / sizeof(TRGridItem)) : n;
  if (up && up->axis == 0)
    {
      [up->items appendBytes: colItems length: sizeof(TRGridItem) * (size_t)nColItems];
      free(items); free(colsT); free(rowsT);
      return TRSizeMake(0, 0);
    }
  /* Percentage columns in a grid whose width depends on its tracks (CSS
     Grid 7.2.1): sized as auto to find the width, then resolved against
     it; the grid keeps that width. */
  BOOL percentCols = NO;
  TRTrackSize savedCols[nCols ? nCols : 1];
  if (wm != TRMeasureModeExactly)
    for (NSInteger i = 0; i < nCols; i++)
      {
        savedCols[i] = colsT[i].size;
        if (colsT[i].size.min.kind == TRBreadthPercent) { colsT[i].size.min.kind = TRBreadthAuto; percentCols = YES; }
        if (colsT[i].size.max.kind == TRBreadthPercent) { colsT[i].size.max.kind = TRBreadthAuto; percentCols = YES; }
      }
  /* Auto tracks stretch only into definite free space (CSS Grid 12.8): a
     grid whose width is only bounded (shrink-to-fit) sizes to its tracks,
     and stretches once it is laid out at that width. */
  TRAlign colStretch = wm == TRMeasureModeAtMost ? TRAlignStart : s->justifyContent;
  if (!hasC) TRSizeTracks(colsT, nCols, innerW, colGap, colItems, nColItems, YES, colStretch, minInnerW, maxInnerW);
  double contentW = NAN;
  if (percentCols)
    {
      double used = 0;
      NSInteger vis = 0;
      for (NSInteger i = 0; i < nCols; i++) if (!colsT[i].collapsed) { used += colsT[i].base; vis++; }
      used += vis > 1 ? colGap * (vis - 1) : 0;
      /* The tracks never shrink below their bases: the width they give
         holds even past a bounded space (shrink-to-fit overflows). */
      contentW = used;
      if (!isnan(minInnerW)) contentW = MAX(contentW, minInnerW);
      if (!isnan(maxInnerW)) contentW = MIN(contentW, maxInnerW);
      for (NSInteger i = 0; i < nCols; i++) colsT[i].size = savedCols[i];
      TRSizeTracks(colsT, nCols, contentW, colGap, colItems, nColItems, YES, colStretch, minInnerW, maxInnerW);
    }
  /* left/right are physical: columns are placed from the inline start and
     mirrored for rtl, where left is the end and right the start. */
  TRAlign colAlign = s->justifyContent;
  if (colAlign == TRAlignLeft) colAlign = rtl ? TRAlignEnd : TRAlignStart;
  else if (colAlign == TRAlignRight) colAlign = rtl ? TRAlignStart : TRAlignEnd;
  double colsTotal = hasC ? colsT[nCols - 1].pos + colsT[nCols - 1].base
    : TRPlaceTracks(colsT, nCols, colGap, isnan(contentW) ? innerW : contentW, colAlign, s->justifyContentSafe);
  if (!isnan(contentW)) colsTotal = contentW;

  /* Percentage margins, against each item's grid-area width (CSS Grid 6.5). */
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      double areaW = TRSpanSize(colsT, it->c0, it->c1);
      for (int e = 0; e < 4; e++)
        if (TRIsPct(it->s->margin[e].unit))
          it->margin[e] = TRGResolve(it->s->margin[e], areaW);
    }

  for (NSInteger k = 0; k < n; k++) if (items[k].subC) TRGiveTracks(&items[k], 0, colsT, NULL);

  /* ---- Row contributions: content height at the resolved column width ---- */
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      double areaW = TRSpanSize(colsT, it->c0, it->c1);
      TRStyleStorage kwArea;
      const TRStyleStorage *cs = it->resolved ? TRResolveSizeKeywords(it->node, it->s, &kwArea, areaW, NAN, areaW, NAN, YES, dir) : it->s;
      double mh = it->margin[TREdgeLeft] + it->margin[TREdgeRight];
      double mv = it->margin[TREdgeTop] + it->margin[TREdgeBottom];
      double sh = TRGBox(cs, cs->height, NAN, NO, NAN);
      if (!isnan(sh) && !it->subR) { it->h = sh + mv; continue; }
      TRAlign js = TRGJustifySelf(cs, s, dir);
      double sw = it->subC ? NAN : TRGBox(cs, cs->width, areaW, YES, areaW);
      BOOL stretchW = isnan(sw) && (js == TRAlignNormal || js == TRAlignStretch)
                      && !it->marginAuto[TREdgeLeft] && !it->marginAuto[TREdgeRight];
      if (it->subC) stretchW = YES;
      double w = !isnan(sw) ? sw : MAX(0, areaW - mh);
      if (it->subR)
        {
          /* It counts by its own items, at this width. */
          it->marginAuto[TREdgeTop] = it->marginAuto[TREdgeBottom] = NO;
          if (!stretchW && isnan(sw))
            w = TRLayoutNode(it->node, w, NAN, TRMeasureModeAtMost, TRMeasureModeUndefined, areaW, NAN, NO, dir).width;
          it->w = w;
          continue;
        }
      /* A definite width transfers through the aspect ratio. This includes
         a percentage height, which counts as auto while the rows are sized. */
      if (!isnan(cs->aspectRatio) && (stretchW || !isnan(sw)))
        { it->h = w / cs->aspectRatio + mv; continue; }
      TRSize sz = TRLayoutNode(it->node, w, NAN, (stretchW || !isnan(sw)) ? TRMeasureModeExactly : TRMeasureModeAtMost,
                               TRMeasureModeUndefined, areaW, NAN, NO, dir);
      it->h = sz.height + mv;
    }
  /* Baseline sharing groups: items starting in the same row that align
     to the baseline. Each one's contribution grows by the shim that lines
     its baseline up with the group's lowest one (CSS Grid 12.5). */
  double *rowAsc = calloc(nRows ? nRows : 1, sizeof(double));
  for (NSInteger k = 0; k < n; k++)
    {
      TRGridItem *it = &items[k];
      const TRStyleStorage *cs = TRItemStyle(it);
      TRAlign as = cs->alignSelf == TRAlignAuto ? s->alignItems : cs->alignSelf;
      if (it->subR || as != TRAlignBaseline || it->r1 - it->r0 != 1 || it->marginAuto[TREdgeTop] || it->marginAuto[TREdgeBottom])
        continue;
      double areaW = TRSpanSize(colsT, it->c0, it->c1);
      double mh = it->margin[TREdgeLeft] + it->margin[TREdgeRight];
      double mv = it->margin[TREdgeTop] + it->margin[TREdgeBottom];
      double sw = it->subC ? NAN : TRGBox(cs, cs->width, areaW, YES, areaW), w;
      TRAlign js = TRGJustifySelf(cs, s, dir);
      if (!isnan(sw)) w = sw;
      else if (it->subC) w = MAX(0, areaW - mh);
      else if ((js == TRAlignNormal || js == TRAlignStretch) && !it->marginAuto[TREdgeLeft] && !it->marginAuto[TREdgeRight])
        w = MAX(0, areaW - mh);
      else
        w = TRLayoutNode(it->node, MAX(0, areaW - mh), NAN, TRMeasureModeAtMost, TRMeasureModeUndefined, areaW, NAN, NO, dir).width;
      double h = MAX(0, it->h - mv);
      TRLayoutNode(it->node, w, h, TRMeasureModeExactly, TRMeasureModeExactly, areaW, NAN, YES, dir);
      it->inBase = YES;
      it->baseAsc = TRComputeBaseline(it->node) + it->margin[TREdgeTop];
    }
  /* Along with the baselines in subgrids of these rows. */
  double widths[n ? n : 1];
  for (NSInteger k = 0; k < n; k++) widths[k] = TRSpanSize(colsT, items[k].c0, items[k].c1);
  NSMutableData *forRows = TRTrackItems(items, n, 1, dir, widths);
  TRGridItem *rowItems = forRows ? [forRows mutableBytes] : items;
  const NSInteger nRowItems = forRows ? (NSInteger)([forRows length] / sizeof(TRGridItem)) : n;
  if (up)
    {
      [up->items appendBytes: rowItems length: sizeof(TRGridItem) * (size_t)nRowItems];
      free(items); free(colsT); free(rowsT); free(rowAsc);
      return TRSizeMake(0, 0);
    }
  for (NSInteger k = 0; k < nRowItems; k++)
    if (rowItems[k].inBase) rowAsc[rowItems[k].r0] = MAX(rowAsc[rowItems[k].r0], rowItems[k].baseAsc);
  if (hasR)
    {
      /* The grid's own, from this one's tracks' starts. */
      const double *v = [given->tracks[1] bytes];
      const double shift = TRSubgridShift(s, given, 1, innerH), start = TRSubgridEdge(s, TREdgeTop, ow);
      for (NSInteger i = 0; i < nRows; i++) rowAsc[i] = v[3 * i + 2] - (i == 0 ? start : shift);
    }
  for (NSInteger k = 0; k < nRowItems; k++)
    if (rowItems[k].inBase) rowItems[k].h += rowAsc[rowItems[k].r0] - rowItems[k].baseAsc;

  /* Percentage rows in a grid of indefinite height (CSS Grid 7.2.1): size
     them as auto to find the grid's height, then resolve them against that
     height and size the rows again. The grid keeps the first height. */
  BOOL percentRows = NO;
  TRTrackSize savedRows[nRows ? nRows : 1];
  if (isnan(innerH))
    for (NSInteger i = 0; i < nRows; i++)
      {
        savedRows[i] = rowsT[i].size;
        if (rowsT[i].size.min.kind == TRBreadthPercent) { rowsT[i].size.min.kind = TRBreadthAuto; percentRows = YES; }
        if (rowsT[i].size.max.kind == TRBreadthPercent) { rowsT[i].size.max.kind = TRBreadthAuto; percentRows = YES; }
      }
  if (!hasR) TRSizeTracks(rowsT, nRows, innerH, rowGap, rowItems, nRowItems, NO, s->alignContent, minInnerH, maxInnerH);
  double rowsTotal = hasR ? rowsT[nRows - 1].pos + rowsT[nRows - 1].base
    : TRPlaceTracks(rowsT, nRows, rowGap, innerH, s->alignContent, s->alignContentSafe);
  double contentH = rowsTotal;
  if (percentRows)
    {
      for (NSInteger i = 0; i < nRows; i++) rowsT[i].size = savedRows[i];
      TRSizeTracks(rowsT, nRows, contentH, rowGap, rowItems, nRowItems, NO, s->alignContent, minInnerH, maxInnerH);
      rowsTotal = TRPlaceTracks(rowsT, nRows, rowGap, contentH, s->alignContent, s->alignContentSafe);
    }
  /* A percentage row-gap in an indefinite height counts as 0 while the
     height is found, then resolves against it (the grid keeps that height,
     so the rows may overflow). */
  if (isnan(innerH) && !hasR && TRIsPct(s->rowGap.unit))
    {
      double g = MAX(0, TRValueAt(s->rowGap, contentH));
      rowsTotal = TRPlaceTracks(rowsT, nRows, g, contentH, s->alignContent, s->alignContentSafe);
    }

  /* ---- Container size ---- */
  double W = wm == TRMeasureModeExactly ? aw : colsTotal + pbW;
  /* Shrink-to-fit: the tracks never shrink below their bases, so a grid
     narrower than its min-content overflows its space rather than
     collapsing (css-sizing-3 fit-content). */
  if (wm == TRMeasureModeAtMost) W = MIN(MAX(aw, colsTotal + pbW), W);
  double H = hm == TRMeasureModeExactly ? ah : contentH + pbH;
  if (hm == TRMeasureModeAtMost) H = MIN(ah, H);
  W = MAX(W, pbW);
  H = MAX(H, pbH);

  /* The grid's own min/max size, which TRLayoutNode applies afterwards,
     already holds here: abspos boxes are placed against the final box. */
  if (perform && hm != TRMeasureModeExactly)
    {
      double mn = TRGBox(s, s->minHeight, oh, NO, ow), mx = TRGBox(s, s->maxHeight, oh, NO, ow);
      if (!isnan(mx)) H = MIN(H, mx);
      if (!isnan(mn)) H = MAX(H, mn);
      H = MAX(H, pbH);
    }
  if (perform && wm != TRMeasureModeExactly)
    {
      double mn = TRGBox(s, s->minWidth, ow, YES, ow), mx = TRGBox(s, s->maxWidth, ow, YES, ow);
      if (!isnan(mx)) W = MIN(W, mx);
      if (!isnan(mn)) W = MAX(W, mn);
      W = MAX(W, pbW);
    }
  if (perform)
    {
      double innerFinalW = W - pbW;
      double maxX = 0, maxY = 0;
      for (NSInteger k = 0; k < n; k++) if (items[k].subR) TRGiveTracks(&items[k], 1, rowsT, rowAsc);
      for (NSInteger k = 0; k < n; k++)
        {
          TRGridItem *it = &items[k];
          double ax = colsT[it->c0].pos, ay = rowsT[it->r0].pos;
          double areaW = TRSpanSize(colsT, it->c0, it->c1), areaH = TRSpanSize(rowsT, it->r0, it->r1);
          TRStyleStorage kwArea;
          const TRStyleStorage *cs = it->resolved ? TRResolveSizeKeywords(it->node, it->s, &kwArea, areaW, areaH, areaW, areaH, YES, dir) : it->s;
          double mh = it->margin[TREdgeLeft] + it->margin[TREdgeRight];
          double mv = it->margin[TREdgeTop] + it->margin[TREdgeBottom];
          TRAlign js = TRGJustifySelf(cs, s, dir);
          TRAlign as = cs->alignSelf == TRAlignAuto ? s->alignItems : cs->alignSelf;
          /* safe: an item that overflows its area aligns as start. */
          const BOOL jsSafe = cs->justifySelf == TRAlignAuto ? s->justifyItemsSafe : cs->justifySelfSafe;
          const BOOL asSafe = cs->alignSelf == TRAlignAuto ? s->alignItemsSafe : cs->alignSelfSafe;
          double sw = TRGBox(cs, cs->width, areaW, YES, areaW), sh = TRGBox(cs, cs->height, areaH, NO, areaW);
          double ar = it->subC || it->subR ? NAN : cs->aspectRatio;
          if (it->subC) sw = MAX(0, areaW - mh);
          if (it->subR) sh = MAX(0, areaH - mv);
          if (isnan(sw) && !isnan(sh) && !isnan(ar)) sw = sh * ar;
          if (isnan(sh) && !isnan(sw) && !isnan(ar)) sh = sw / ar;
          BOOL autoL = it->marginAuto[TREdgeLeft], autoR = it->marginAuto[TREdgeRight];
          BOOL autoT = it->marginAuto[TREdgeTop], autoB = it->marginAuto[TREdgeBottom];
          double w, h;
          if (!isnan(sw)) w = sw;
          else if ((js == TRAlignNormal || js == TRAlignStretch) && !autoL && !autoR) w = MAX(0, areaW - mh);
          else
            {
              TRSize sz = TRLayoutNode(it->node, MAX(0, areaW - mh), NAN, TRMeasureModeAtMost, TRMeasureModeUndefined,
                                       areaW, areaH, NO, dir);
              w = sz.width;
            }
          double minw = TRGBox(cs, cs->minWidth, areaW, YES, areaW), maxw = TRGBox(cs, cs->maxWidth, areaW, YES, areaW);
          if (!isnan(maxw) && !it->subC) w = MIN(w, maxw);
          if (!isnan(minw) && !it->subC) w = MAX(w, minw);
          if (!isnan(sh)) h = sh;
          else if ((as == TRAlignNormal || as == TRAlignStretch) && !autoT && !autoB && isnan(ar)) h = MAX(0, areaH - mv);
          else
            {
              TRSize sz = TRLayoutNode(it->node, w, NAN, TRMeasureModeExactly, TRMeasureModeUndefined, areaW, areaH, NO, dir);
              h = sz.height;
            }
          double minh = TRGBox(cs, cs->minHeight, areaH, NO, areaW), maxh = TRGBox(cs, cs->maxHeight, areaH, NO, areaW);
          if (!isnan(maxh) && !it->subR) h = MIN(h, maxh);
          if (!isnan(minh) && !it->subR) h = MAX(h, minh);

          double freeW = areaW - mh - w, freeH = areaH - mv - h;
          /* x is computed from the inline start and mirrored for rtl, so
             the start-side margin is the right one there. */
          if (rtl) { BOOL t = autoL; autoL = autoR; autoR = t; }
          double offX = rtl ? it->margin[TREdgeRight] : it->margin[TREdgeLeft], offY = it->margin[TREdgeTop];
          if (autoL && autoR) offX += MAX(0, freeW) / 2;
          else if (autoL) offX += MAX(0, freeW);
          else if (!autoR && !(jsSafe && freeW < 0))
            {
              if (js == TRAlignCenter) offX += freeW / 2;
              /* left/right are physical: from the inline start, right is
                 the end in ltr and left is the end in rtl. */
              else if (js == TRAlignEnd || js == TRAlignFlexEnd
                       || js == (rtl ? TRAlignLeft : TRAlignRight)) offX += freeW;
            }
          if (it->inBase) offY += rowAsc[it->r0] - it->baseAsc;
          else if (autoT && autoB) offY += MAX(0, freeH) / 2;
          else if (autoT) offY += MAX(0, freeH);
          else if (!autoB && !(asSafe && freeH < 0))
            {
              if (as == TRAlignCenter) offY += freeH / 2;
              else if (as == TRAlignEnd || as == TRAlignFlexEnd) offY += freeH;
            }
          double x = ax + offX, y = ay + offY;
          if (rtl) x = innerFinalW - x - w;
          x += pad[TREdgeLeft] + border[TREdgeLeft];
          y += pad[TREdgeTop] + border[TREdgeTop];
          if (it->s->position == TRPositionRelative)
            {
              /* Relative offsets, against the grid area (CSS Grid 9). With
                 both left and right, the grid's direction picks. */
              double l = TRGResolve(it->s->inset[TREdgeLeft], areaW), r = TRGResolve(it->s->inset[TREdgeRight], areaW);
              double t = TRGResolve(it->s->inset[TREdgeTop], areaH), b = TRGResolve(it->s->inset[TREdgeBottom], areaH);
              if (!isnan(l) && !(rtl && !isnan(r))) x += l;
              else if (!isnan(r)) x -= r;
              y += !isnan(t) ? t : (!isnan(b) ? -b : 0);
            }
          TRLayoutNode(it->node, w, h, TRMeasureModeExactly, TRMeasureModeExactly, areaW, areaH, YES, dir);
          TRNode *c = it->node;
          c->_rawFrame = TRRectMake(x, y, w, h);
          c->_lineIndex = it->r0 == 0 ? 0 : 1;
          for (int e = 0; e < 4; e++) c->_lmargin[e] = it->margin[e];
          maxX = MAX(maxX, x + w + it->margin[TREdgeRight]);
          maxY = MAX(maxY, y + h + it->margin[TREdgeBottom]);
        }
      /* Absolutely positioned children (CSS Grid 9.1): the containing block
         is the grid area named by grid-row/grid-column. An auto line, or a
         line outside the grid, is the padding edge; a start line is the
         start of the track after it and an end line the end of the track
         before it, so gutters are excluded. */
      /* Lines only exist for tracks that really exist: explicit ones and
         those in-flow items occupy (placement always keeps one column). */
      NSInteger realRows = MIN(nRows, offR + explicitRows), realCols = MIN(nCols, offC + explicitCols);
      for (NSInteger k = 0; k < n; k++)
        {
          realRows = MAX(realRows, items[k].r1);
          realCols = MAX(realCols, items[k].c1);
        }
      /* The grid area named by an abspos box's grid-row/grid-column, in the
         grid's border-box coordinates: [0] rows (y), [1] columns (x). Used
         for children and for abspos boxes inside static descendants. */
      void (^gridArea)(TRNode *, double *, double *) = ^(TRNode *c, double *cbStart, double *cbEnd) {
      TRStyle *cst = c->_style;
      for (int axis = 0; axis < 2; axis++)
        {
          TRTrack *tr = axis == 0 ? rowsT : colsT;
          NSInteger nt = axis == 0 ? realRows : realCols;
          double origin = axis == 0 ? pad[TREdgeTop] + border[TREdgeTop]
                                    : pad[TREdgeLeft] + border[TREdgeLeft];
          double padStart = axis == 0 ? border[TREdgeTop] : border[TREdgeLeft];
          double padEnd = axis == 0 ? H - border[TREdgeBottom] : W - border[TREdgeRight];
          NSString *sv = axis == 0 ? cst->_gridRowStart : cst->_gridColumnStart;
          NSString *ev = axis == 0 ? cst->_gridRowEnd : cst->_gridColumnEnd;
          NSString *aName = nil, *bName = nil;
          TRLine a, b;
          TRParseLine(sv, &a, &aName);
          TRParseLine(ev, &b, &bName);
          NSInteger expl = axis == 0 ? explicitRows : explicitCols;
          NSDictionary *names = axis == 0 ? rowLines : colLines;
          NSInteger si = 0, ei = 0;
          BOOL sDef = TRResolveLine(a, aName, expl, names, YES, &si);
          BOOL eDef = TRResolveLine(b, bName, expl, names, NO, &ei);
          if (sDef && !eDef && b.kind == TRLineSpan) { ei = TRSpanLine(b, bName, si, YES, expl, names); eDef = YES; }
          else if (eDef && !sDef && a.kind == TRLineSpan) { si = TRSpanLine(a, aName, ei, NO, expl, names); sDef = YES; }
          NSInteger off = axis == 0 ? offR : offC;
          si += off; ei += off;
          if (sDef && eDef && ei < si) { NSInteger t = si; si = ei; ei = t; }
          if (sDef && (si < 0 || si > nt)) sDef = NO;
          if (eDef && (ei < 0 || ei > nt)) eDef = NO;
          /* si/ei are in 0..nt when defined (checked above). */
          double sp = !sDef ? 0 : (si < nt ? tr[si].pos : (nt ? tr[nt - 1].pos + tr[nt - 1].base : 0));
          double ep = !eDef ? 0 : (ei == 0 ? (nt ? tr[0].pos : 0) : tr[ei - 1].pos + tr[ei - 1].base);
          if (axis == 1 && rtl)
            {
              /* Columns run right to left: the start line is the right edge. */
              double inner = W - pbW;
              cbStart[axis] = !eDef ? padStart : origin + inner - ep;
              cbEnd[axis] = !sDef ? padEnd : origin + inner - sp;
            }
          else
            {
              cbStart[axis] = !sDef ? padStart : origin + sp;
              cbEnd[axis] = !eDef ? padEnd : origin + ep;
            }
          if (cbEnd[axis] < cbStart[axis]) cbEnd[axis] = cbStart[axis];
        }
      };
      for (NSUInteger i = 0; i < nc; i++)
        {
          TRNode *c = children[i];
          const TRStyleStorage *cs = TRChildStyle(c, dir);
          if (TRNodeIsNone(c) || cs->position != TRPositionAbsolute) continue;
          /* A static grid isn't a containing block: an ancestor places it. */
          if (s->position == TRPositionStatic && !node->_isLayoutRoot) continue;
          double cbStart[2], cbEnd[2];
          gridArea(c, cbStart, cbEnd);
          double cbX = cbStart[1], cbY = cbStart[0];
          double cbW = cbEnd[1] - cbStart[1], cbH = cbEnd[0] - cbStart[0];
          double L = TRGResolve(cs->inset[TREdgeLeft], cbW), R = TRGResolve(cs->inset[TREdgeRight], cbW);
          double T = TRGResolve(cs->inset[TREdgeTop], cbH), B = TRGResolve(cs->inset[TREdgeBottom], cbH);
          /* Margins (percentages against the containing block's width;
             auto counts as 0). */
          double mL = TRGZero(TRGResolve(cs->margin[TREdgeLeft], cbW)), mR = TRGZero(TRGResolve(cs->margin[TREdgeRight], cbW));
          double mT = TRGZero(TRGResolve(cs->margin[TREdgeTop], cbW)), mB = TRGZero(TRGResolve(cs->margin[TREdgeBottom], cbW));
          /* Self-alignment (CSS Grid 9.1 and css-align-3): in an axis
             whose insets are both auto, an explicit justify-self /
             align-self (or the container's -items) aligns the margin box
             in the grid area. A set inset positions the box as in CSS 2,
             and so does normal. */
          TRAlign js = TRGJustifySelf(cs, s, dir);
          TRAlign as = cs->alignSelf == TRAlignAuto ? s->alignItems : cs->alignSelf;
          if (js == TRAlignAuto || !isnan(L) || !isnan(R)) js = TRAlignNormal;
          if (as == TRAlignAuto || !isnan(T) || !isnan(B)) as = TRAlignNormal;
          double imX = cbX + (isnan(L) ? 0 : L), imW = MAX(0, cbW - (isnan(L) ? 0 : L) - (isnan(R) ? 0 : R));
          double imY = cbY + (isnan(T) ? 0 : T), imH = MAX(0, cbH - (isnan(T) ? 0 : T) - (isnan(B) ? 0 : B));
          double w = TRGBox(cs, cs->width, cbW, YES, cbW), h = TRGBox(cs, cs->height, cbH, NO, cbW);
          if (isnan(w) && ((!isnan(L) && !isnan(R)) || js == TRAlignStretch)) w = MAX(0, imW - mL - mR);
          if (isnan(h) && ((!isnan(T) && !isnan(B)) || as == TRAlignStretch)) h = MAX(0, imH - mT - mB);
          if (isnan(w) || isnan(h))
            {
              TRSize sz = TRLayoutNode(c, isnan(w) ? MAX(0, imW - mL - mR) : w, isnan(h) ? NAN : h,
                                       isnan(w) ? TRMeasureModeAtMost : TRMeasureModeExactly,
                                       isnan(h) ? TRMeasureModeUndefined : TRMeasureModeExactly, cbW, cbH, NO, dir);
              if (isnan(w)) w = sz.width;
              if (isnan(h)) h = sz.height;
            }
          double minw = TRGBox(cs, cs->minWidth, cbW, YES, cbW), maxw = TRGBox(cs, cs->maxWidth, cbW, YES, cbW);
          if (!isnan(maxw)) w = MIN(w, maxw);
          if (!isnan(minw)) w = MAX(w, minw);
          double minh = TRGBox(cs, cs->minHeight, cbH, NO, cbW), maxh = TRGBox(cs, cs->maxHeight, cbH, NO, cbW);
          if (!isnan(maxh)) h = MIN(h, maxh);
          if (!isnan(minh)) h = MAX(h, minh);
          TRLayoutNode(c, w, h, TRMeasureModeExactly, TRMeasureModeExactly, cbW, cbH, YES, dir);
          double x, y;
          /* Physical left/right; start/end follow the grid's direction. */
          TRAlign jx = js;
          if (jx == TRAlignFlexStart || jx == TRAlignBaseline) jx = TRAlignStart;
          if (jx == TRAlignFlexEnd || jx == TRAlignLastBaseline) jx = TRAlignEnd;
          if (jx == TRAlignStart) jx = rtl ? TRAlignRight : TRAlignLeft;
          else if (jx == TRAlignEnd) jx = rtl ? TRAlignLeft : TRAlignRight;
          if (jx == TRAlignLeft) x = imX + mL;
          else if (jx == TRAlignRight) x = imX + imW - mR - w;
          else if (jx == TRAlignCenter) x = imX + mL + (imW - mL - mR - w) / 2;
          else
            {
              /* normal/stretch: CSS 2. Over-constrained (both insets and
                 a width): the containing block's direction decides, so rtl
                 keeps right (CSS 2 10.3.7). */
              BOOL useRight = !isnan(R) && (isnan(L) || rtl);
              x = useRight ? cbX + cbW - R - mR - w
                           : (!isnan(L) ? cbX + L + mL : (rtl ? cbX + cbW - mR - w : cbX + mL));
            }
          TRAlign ay = as;
          if (ay == TRAlignFlexStart || ay == TRAlignBaseline) ay = TRAlignStart;
          if (ay == TRAlignFlexEnd || ay == TRAlignLastBaseline) ay = TRAlignEnd;
          if (ay == TRAlignStart) y = imY + mT;
          else if (ay == TRAlignEnd) y = imY + imH - mB - h;
          else if (ay == TRAlignCenter) y = imY + mT + (imH - mT - mB - h) / 2;
          else y = !isnan(T) ? cbY + T + mT : (!isnan(B) ? cbY + cbH - B - mB - h : cbY + mT);
          c->_rawFrame = TRRectMake(x, y, w, h);
          c->_lineIndex = -1;
          TRNoteAnchored(c, dir, cbX, cbY, cbW, cbH, dir);
        }
      /* Abspos boxes in static descendants: the grid's padding box. */
      if (s->position != TRPositionStatic || node->_isLayoutRoot)
        TRLayoutStaticDescendants(node, dir, 0, 0, border[TREdgeLeft], border[TREdgeTop],
                                  W - border[TREdgeLeft] - border[TREdgeRight],
                                  H - border[TREdgeTop] - border[TREdgeBottom],
                                  ^(TRNode *a, TRFloat *x, TRFloat *y, TRFloat *w, TRFloat *h) {
                                    double st[2], en[2];
                                    gridArea(a, st, en);
                                    *x = st[1]; *y = st[0]; *w = en[1] - st[1]; *h = en[0] - st[0];
                                  });
      node->_contentSize = TRSizeMake(MAX(W, maxX + pad[TREdgeRight] + border[TREdgeRight]),
                                      MAX(H, maxY + pad[TREdgeBottom] + border[TREdgeBottom]));
    }
  free(items);
  free(colsT);
  free(rowsT);
  free(rowAsc);
  return TRSizeMake(W, H);
}
