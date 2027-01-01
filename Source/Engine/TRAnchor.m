/* TRAnchor.m - CSS anchor positioning (css-anchor-position-1).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.

   A layout pass places an absolutely positioned box as if it had no
   anchor. Once the pass is done, and the anchors are where they'll be,
   each such box is placed again by its anchor, in the document's order.
   Nothing else depends on where it is, so nothing else is laid out. */

#import "TRNode+Internal.h"

static BOOL gTRAnchorsSeen;

static NSArray<NSString *> *TRAnchorTokens(NSString *s)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *t in [s componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    if ([t length]) [out addObject: t];
  return out;
}

/* ---- anchor() and anchor-size() ---- */

typedef BOOL (^TRAnchorLookup)(NSString *_Nullable name, TRRect *rect);   /* in the containing block */

typedef struct {
  int edge;                   /* the inset it's for, or -1: a size */
  BOOL vertical;
  BOOL mirrored;              /* it was written for the opposite inset */
  BOOL rtl;
  TRFloat block;              /* the containing block along the axis */
} TRAnchorFor;

/* Where a side is along the anchor, 0 to 1 from its left or top; NAN: not
   a side for that inset. */
static double TRAnchorSide(NSString *side, const TRAnchorFor *f)
{
  const BOOL farSide = f->edge == TREdgeRight || f->edge == TREdgeBottom;
  if ([side isEqualToString: @"inside"]) return farSide ? 1 : 0;
  if ([side isEqualToString: @"outside"]) return farSide ? 0 : 1;
  const BOOL back = f->rtl && !f->vertical;
  double t = NAN;
  if ([side isEqualToString: f->vertical ? @"top" : @"left"]) t = 0;
  else if ([side isEqualToString: f->vertical ? @"bottom" : @"right"]) t = 1;
  else if ([side isEqualToString: @"center"]) t = 0.5;
  else if ([side isEqualToString: @"start"] || [side isEqualToString: @"self-start"]) t = back ? 1 : 0;
  else if ([side isEqualToString: @"end"] || [side isEqualToString: @"self-end"]) t = back ? 0 : 1;
  else if ([side hasSuffix: @"%"])
    {
      NSScanner *sc = [NSScanner scannerWithString: [side substringToIndex: [side length] - 1]];
      double p;
      if (![sc scanDouble: &p] || ![sc isAtEnd]) return NAN;
      t = back ? 1 - p / 100 : p / 100;
    }
  return f->mirrored ? 1 - t : t;
}

/* A value with each anchor() and anchor-size() in it as px. nil: not
   valid, or (*missing) there is no such anchor and it says no fallback.
   No lookup: only whether it's valid. */
static NSString *TRWithoutAnchors(NSString *v, const TRAnchorFor *f, TRAnchorLookup lookup, BOOL *missing)
{
  NSMutableString *out = [NSMutableString string];
  NSUInteger at = 0;
  for (;;)
    {
      NSRange rest = NSMakeRange(at, [v length] - at);
      NSRange a = [v rangeOfString: @"anchor(" options: NSCaseInsensitiveSearch range: rest];
      NSRange z = [v rangeOfString: @"anchor-size(" options: NSCaseInsensitiveSearch range: rest];
      BOOL size = z.location != NSNotFound && (a.location == NSNotFound || z.location < a.location);
      NSRange r = size ? z : a;
      if (r.location == NSNotFound) break;
      if (r.location > 0)
        {
          unichar before = [v characterAtIndex: r.location - 1];
          if (before == '-' || before == '_' || [[NSCharacterSet alphanumericCharacterSet] characterIsMember: before]) return nil;
        }
      NSUInteger end = NSMaxRange(r), comma = NSNotFound;
      int depth = 1;
      for (; end < [v length]; end++)
        {
          unichar c = [v characterAtIndex: end];
          if (c == '(') depth++;
          else if (c == ')' && --depth == 0) break;
          else if (c == ',' && depth == 1 && comma == NSNotFound) comma = end;
        }
      if (depth != 0 || (!size && f->edge < 0)) return nil;
      NSUInteger first = NSMaxRange(r), last = comma == NSNotFound ? end : comma;
      NSString *name = nil, *what = nil;
      for (NSString *t in TRAnchorTokens([v substringWithRange: NSMakeRange(first, last - first)]))
        {
          if ([t hasPrefix: @"--"] && name == nil) name = t;
          else if (what == nil) what = [t lowercaseString];
          else return nil;
        }
      NSString *fallback = nil;
      if (comma != NSNotFound)
        {
          BOOL none = NO;
          fallback = TRWithoutAnchors([v substringWithRange: NSMakeRange(comma + 1, end - comma - 1)], f, lookup, &none);
          if (fallback == nil && !none) return nil;
        }
      double t = 0;
      BOOL tall = f->vertical;
      if (!size)
        {
          if (what == nil) return nil;
          t = TRAnchorSide(what, f);
          if (isnan(t)) return nil;
        }
      else if (what)
        {
          if ([@[ @"width", @"inline", @"self-inline" ] containsObject: what]) tall = NO;
          else if ([@[ @"height", @"block", @"self-block" ] containsObject: what]) tall = YES;
          else return nil;
        }
      [out appendString: [v substringWithRange: NSMakeRange(at, r.location - at)]];
      TRRect box = { 0, 0, 0, 0 };
      if (lookup && !lookup(name, &box))
        {
          if (fallback == nil) { *missing = YES; return nil; }
          [out appendString: [fallback stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
        }
      else
        {
          double px;
          if (size) px = tall ? box.height : box.width;
          else
            {
              px = f->vertical ? box.y + t * box.height : box.x + t * box.width;
              if (f->edge == TREdgeRight || f->edge == TREdgeBottom) px = f->block - px;
            }
          /* In thousandths: a printf's %g has the locale's decimal comma. */
          long long k = llround(px * 1000);
          [out appendFormat: @"%s%lld.%03lldpx", k < 0 ? "-" : "", llabs(k) / 1000, llabs(k) % 1000];
        }
      at = end + 1;
    }
  [out appendString: [v substringFromIndex: at]];
  return out;
}

/* ---- position-area ---- */

/* The part of the grid the anchor cuts its containing block into, along
   x and y: 1 before the anchor, 2 beside it, 4 after it. */
static BOOL TRParseArea(NSString *v, BOOL rtl, int *x, int *y)
{
  NSArray *t = TRAnchorTokens([v lowercaseString]);
  if ([t count] < 1 || [t count] > 2) return NO;
  int axis[2], bits[2];      /* 0 x, 1 y, 2 either */
  BOOL logical[2];           /* by the text's direction, when it's x */
  for (NSUInteger i = 0; i < [t count]; i++)
    {
      NSString *w = t[i];
      axis[i] = 2;
      logical[i] = NO;
      if ([w isEqualToString: @"center"]) { bits[i] = 2; continue; }
      if ([w isEqualToString: @"span-all"]) { bits[i] = 7; continue; }
      BOOL span = [w hasPrefix: @"span-"];
      if (span) w = [w substringFromIndex: 5];
      BOOL after;
      if ([w isEqualToString: @"left"] || [w isEqualToString: @"right"]) { axis[i] = 0; after = [w isEqualToString: @"right"]; }
      else if ([w isEqualToString: @"top"] || [w isEqualToString: @"bottom"]) { axis[i] = 1; after = [w isEqualToString: @"bottom"]; }
      else
        {
          if ([w hasPrefix: @"inline-"]) { axis[i] = 0; w = [w substringFromIndex: 7]; }
          else if ([w hasPrefix: @"block-"]) { axis[i] = 1; w = [w substringFromIndex: 6]; }
          else if ([w hasPrefix: @"x-"]) { axis[i] = 0; w = [w substringFromIndex: 2]; }
          else if ([w hasPrefix: @"y-"]) { axis[i] = 1; w = [w substringFromIndex: 2]; }
          if (![w isEqualToString: @"start"] && ![w isEqualToString: @"end"]) return NO;
          after = [w isEqualToString: @"end"];
          logical[i] = YES;
        }
      bits[i] = (after ? 4 : 1) | (span ? 2 : 0);
    }
  int xi, yi;
  if ([t count] == 1)
    {
      xi = axis[0] == 1 ? -1 : 0;
      yi = axis[0] == 0 ? -1 : 0;
    }
  else
    {
      if (axis[0] != 2 && axis[0] == axis[1]) return NO;
      xi = axis[0] == 0 || axis[1] == 1 ? 0 : 1;
      yi = 1 - xi;
    }
  *x = xi < 0 ? 7 : bits[xi];
  *y = yi < 0 ? 7 : bits[yi];
  if (rtl && xi >= 0 && logical[xi] && *x != 7) *x = (*x & 2) | (*x & 1 ? 4 : 0) | (*x & 4 ? 1 : 0);
  return YES;
}

/* One of position-try-fallbacks: flips, or an area. */
static BOOL TRParseTry(NSString *v, BOOL *flipY, BOOL *flipX, NSString **area)
{
  *flipY = *flipX = NO;
  *area = nil;
  NSArray *t = TRAnchorTokens([v lowercaseString]);
  if ([t count] == 0) return NO;
  if (![t[0] hasPrefix: @"flip-"])
    {
      int x, y;
      *area = v;
      return TRParseArea(v, NO, &x, &y);
    }
  for (NSString *w in t)
    {
      if ([w isEqualToString: @"flip-block"] && !*flipY) *flipY = YES;
      else if ([w isEqualToString: @"flip-inline"] && !*flipX) *flipX = YES;
      else return NO;
    }
  return YES;
}

/* ---- The style ---- */

static NSString *const kEdgeNames[4] = { @"left", @"top", @"right", @"bottom" };
static NSString *const kSizeNames[6] = { @"width", @"height", @"min-width", @"min-height", @"max-width", @"max-height" };

BOOL TRHasAnchors(NSString *v)
{
  return [v rangeOfString: @"anchor(" options: NSCaseInsensitiveSearch].location != NSNotFound
    || [v rangeOfString: @"anchor-size(" options: NSCaseInsensitiveSearch].location != NSNotFound;
}

/* A declaration of these: 1 taken into *anchor, 0 not valid, -1 another. */
int TRSetAnchorDeclaration(NSString *p, NSString *v, NSDictionary **anchor)
{
  NSString *keep = nil;
  if ([p isEqualToString: @"anchor-name"] || [p isEqualToString: @"position-anchor"])
    {
      NSString *off = [p isEqualToString: @"anchor-name"] ? @"none" : @"auto";
      if (![[v lowercaseString] isEqualToString: off])
        {
          NSArray *names = [v componentsSeparatedByString: @","];
          if ([names count] > 1 && [off isEqualToString: @"auto"]) return 0;
          for (NSString *n in names)
            {
              NSArray *t = TRAnchorTokens(n);
              if ([t count] != 1 || ![t[0] hasPrefix: @"--"] || [t[0] length] < 3) return 0;
            }
          keep = v;
        }
    }
  else if ([p isEqualToString: @"position-area"])
    {
      int x, y;
      if (![[v lowercaseString] isEqualToString: @"none"])
        {
          if (!TRParseArea(v, NO, &x, &y)) return 0;
          keep = v;
        }
    }
  else if ([p isEqualToString: @"position-try-fallbacks"])
    {
      if (![[v lowercaseString] isEqualToString: @"none"])
        {
          BOOL fy, fx;
          NSString *area;
          for (NSString *one in [v componentsSeparatedByString: @","])
            if (!TRParseTry(one, &fy, &fx, &area)) return 0;
          keep = v;
        }
    }
  else if (TRHasAnchors(v))
    {
      TRAnchorFor f = { -1, NO, NO, NO, 0 };
      BOOL mine = NO, none = NO;
      for (int e = 0; e < 4; e++)
        if ([p isEqualToString: kEdgeNames[e]]) { mine = YES; f.edge = e; f.vertical = e == TREdgeTop || e == TREdgeBottom; }
      for (int i = 0; i < 6; i++)
        if ([p isEqualToString: kSizeNames[i]]) { mine = YES; f.vertical = i % 2; }
      NSString *px = mine ? TRWithoutAnchors(v, &f, nil, &none) : nil;
      TRFloat ignored;
      if (px == nil || !TRLengthNow(px, 100, &ignored)) return 0;
      keep = v;
    }
  else
    {
      /* A plain value over one of those. */
      if (*anchor == nil) return -1;
      NSArray *over = @[ p ];
      if ([p isEqualToString: @"inset"]) over = @[ @"left", @"top", @"right", @"bottom" ];
      else if ([p isEqualToString: @"inset-block"]) over = @[ @"top", @"bottom" ];
      else if ([p isEqualToString: @"inset-inline"]) over = @[ @"left", @"right" ];
      else if ([p isEqualToString: @"inset-block-start"]) over = @[ @"top" ];
      else if ([p isEqualToString: @"inset-block-end"]) over = @[ @"bottom" ];
      else if ([p isEqualToString: @"inset-inline-start"]) over = @[ @"left" ];
      else if ([p isEqualToString: @"inset-inline-end"]) over = @[ @"right" ];
      NSMutableDictionary *d = [*anchor mutableCopy];
      [d removeObjectsForKeys: over];
      *anchor = [d count] ? [d copy] : nil;
      return -1;
    }
  NSMutableDictionary *d = *anchor ? [*anchor mutableCopy] : [NSMutableDictionary dictionary];
  if (keep) d[p] = keep; else [d removeObjectForKey: p];
  *anchor = [d count] ? [d copy] : nil;
  if (keep) gTRAnchorsSeen = YES;
  return 1;
}

/* ---- Placing ---- */

/* What the layout pass placed a box by. */
typedef struct {
  TRDirection cbDir, pdir;
  TRRect cb;                  /* its containing block, in its parent */
  TRFloat x, y;               /* where it put it: for an axis with no anchor in it */
} TRAnchorBox;

static BOOL TRIsAnchored(TRNode *n)
{
  NSDictionary *a = n->_style->_anchor;
  return a != nil && [a count] > (a[@"anchor-name"] != nil) && n->_style->_s.position == TRPositionAbsolute;
}

void TRNoteAnchored(TRNode *c, TRDirection cbDir, TRFloat cbX, TRFloat cbY, TRFloat cbW, TRFloat cbH, TRDirection pdir)
{
  if (!gTRAnchorsSeen) return;
  if (!TRIsAnchored(c)) { c->_anchorBox = nil; return; }
  TRAnchorBox b = { cbDir, pdir, { cbX, cbY, cbW, cbH }, c->_rawFrame.x, c->_rawFrame.y };
  c->_anchorBox = [NSData dataWithBytes: &b length: sizeof b];
  c->_anchorsBelow = YES;
  TRAnchorsMoved(c);
}

void TRAnchorsMoved(TRNode *n)
{
  if (!n->_anchorsBelow) return;
  for (TRNode *up = n->_parent; up != nil && !up->_anchorsBelow; up = up->_parent) up->_anchorsBelow = YES;
}

static void TRSayNoAnchor(NSString *name, TRNode *n)
{
  static NSMutableSet *said;
  NSString *key = name ?: @"(no position-anchor)";
  @synchronized ([NSData class])
    {
      if (said == nil) said = [NSMutableSet set];
      if ([said containsObject: key]) return;
      [said addObject: key];
    }
  NSString *who = n.identifier ?: n.context ? NSStringFromClass([n.context class]) : @"an element";
  NSLog(@"Trellis: %@ is placed by the anchor %@, which isn't in the layout; it's placed without", who, key);
}

static int TRFlipBits(int b, BOOL flip) { return flip ? (b & 2) | (b & 1 ? 4 : 0) | (b & 4 ? 1 : 0) : b; }

static TRAlign TRFlipAlign(TRAlign a, BOOL flip)
{
  if (!flip) return a;
  switch (a)
    {
      case TRAlignStart: return TRAlignEnd;
      case TRAlignEnd: return TRAlignStart;
      case TRAlignFlexStart: return TRAlignFlexEnd;
      case TRAlignFlexEnd: return TRAlignFlexStart;
      case TRAlignLeft: return TRAlignRight;
      case TRAlignRight: return TRAlignLeft;
      default: return a;
    }
}

/* A box of `size` with its margins, along one axis of its area: against
   the anchor, or as its align-self or justify-self says. One that has no
   room there keeps within the containing block when it can, over its
   anchor if it must: outside, its parent's view clips it. */
static TRFloat TRAlignInArea(TRAlign a, int bits, BOOL rtl, TRFloat from, TRFloat room, TRFloat size, TRFloat whole)
{
  BOOL own = YES;
  switch (a)
    {
      case TRAlignStart: case TRAlignFlexStart: case TRAlignStretch: a = rtl ? TRAlignRight : TRAlignLeft; break;
      case TRAlignEnd: case TRAlignFlexEnd: a = rtl ? TRAlignLeft : TRAlignRight; break;
      case TRAlignLeft: case TRAlignRight: case TRAlignCenter: break;
      default:
        own = NO;
        a = bits == 1 || bits == 3 ? TRAlignRight : bits == 4 || bits == 6 ? TRAlignLeft : TRAlignCenter;
    }
  TRFloat x = from;
  if (a == TRAlignRight) x = from + room - size;
  else if (a == TRAlignCenter) x = from + (room - size) / 2;
  if (own || (x >= from - 0.001 && x + size <= from + room + 0.001)) return x;
  return MAX(0, MIN(x, whole - size));
}

/* Lays the box out and places it for one of its options. YES: it has room
   there. */
static BOOL TRPlaceByAnchor(TRNode *n, const TRAnchorBox *b, BOOL flipY, BOOL flipX, NSString *area,
                            TRAnchorLookup lookup)
{
  NSDictionary *a = n->_style->_anchor;
  TRStyleStorage s = *TRStyleStorageForDirection(n->_style, b->pdir), was = s;
  const BOOL rtl = b->cbDir == TRDirectionRTL;
  const TRFloat W = b->cb.width, H = b->cb.height;
  TRRect in = { 0, 0, W, H };
  int bx = 7, by = 7;
  TRRect anchor;
  /* With no such anchor, position-area says nothing. */
  if (area && !lookup(nil, &anchor)) area = nil;
  if (area)
    {
      TRParseArea(area, rtl, &bx, &by);
      bx = TRFlipBits(bx, flipX);
      by = TRFlipBits(by, flipY);
      TRFloat xs[4] = { MIN(0, anchor.x), anchor.x, anchor.x + anchor.width, MAX(W, anchor.x + anchor.width) };
      TRFloat ys[4] = { MIN(0, anchor.y), anchor.y, anchor.y + anchor.height, MAX(H, anchor.y + anchor.height) };
      /* All of an axis is the containing block's, and centred on the anchor. */
      if (bx == 7) { xs[0] = 0; xs[3] = W; }
      if (by == 7) { ys[0] = 0; ys[3] = H; }
      TRFloat l = xs[bx & 1 ? 0 : bx & 2 ? 1 : 2], r = xs[bx & 4 ? 3 : bx & 2 ? 2 : 1];
      TRFloat t = ys[by & 1 ? 0 : by & 2 ? 1 : 2], o = ys[by & 4 ? 3 : by & 2 ? 2 : 1];
      in = TRRectMake(l, t, MAX(0, r - l), MAX(0, o - t));
    }
  TRAnchorLookup inArea = ^BOOL(NSString *name, TRRect *rect) {
    if (!lookup(name, rect)) return NO;
    rect->x -= in.x;
    rect->y -= in.y;
    return YES;
  };
  for (int e = 0; e < 4; e++)
    {
      BOOL vertical = e == TREdgeTop || e == TREdgeBottom, flip = vertical ? flipY : flipX, none = NO;
      int from = flip ? (e + 2) % 4 : e;
      s.margin[e] = was.margin[from];
      s.inset[e] = was.inset[from];
      NSString *said = a[kEdgeNames[from]];
      if (said == nil) continue;
      TRAnchorFor f = { e, vertical, flip, rtl, vertical ? in.height : in.width };
      NSString *px = TRWithoutAnchors(said, &f, inArea, &none);
      TRFloat v;
      s.inset[e] = px && TRLengthNow(px, f.block, &v) ? TRPx(v) : TRAuto;
    }
  TRValue *sizes[6] = { &s.width, &s.height, &s.minWidth, &s.minHeight, &s.maxWidth, &s.maxHeight };
  for (int i = 0; i < 6; i++)
    {
      NSString *said = a[kSizeNames[i]];
      if (said == nil) continue;
      BOOL none = NO;
      TRAnchorFor f = { -1, i % 2, NO, rtl, i % 2 ? in.height : in.width };
      NSString *px = TRWithoutAnchors(said, &f, inArea, &none);
      TRFloat v;
      if (px && TRLengthNow(px, f.block, &v)) *sizes[i] = TRPx(MAX(0, v));
    }
  s.justifySelf = TRFlipAlign(s.justifySelf, flipX);
  s.alignSelf = TRFlipAlign(s.alignSelf, flipY);
  if (area)
    {
      /* Stretched: over all of the area. */
      if (s.justifySelf == TRAlignStretch && s.width.unit == TRUnitAuto)
        for (int e = 0; e < 4; e += 2) if (s.inset[e].unit == TRUnitAuto) s.inset[e] = TRPx(0);
      if (s.alignSelf == TRAlignStretch && s.height.unit == TRUnitAuto)
        for (int e = 1; e < 4; e += 2) if (s.inset[e].unit == TRUnitAuto) s.inset[e] = TRPx(0);
    }

  TRLayoutAbsChild(n, b->cbDir, b->cb.x + in.x, b->cb.y + in.y, in.width, in.height, NULL, b->pdir, 0, 0, NULL, NULL, &s);
  TRFloat at[4];
  for (int e = 0; e < 4; e++)
    at[e] = s.inset[e].unit == TRUnitAuto ? NAN : TRValueAt(s.inset[e], e % 2 ? in.height : in.width);
  const TRFloat *m = n->_lmargin;
  const TRFloat w = n->_rawFrame.width + m[TREdgeLeft] + m[TREdgeRight], h = n->_rawFrame.height + m[TREdgeTop] + m[TREdgeBottom];
  const TRFloat left = isnan(at[TREdgeLeft]) ? 0 : at[TREdgeLeft], right = isnan(at[TREdgeRight]) ? 0 : at[TREdgeRight];
  const TRFloat top = isnan(at[TREdgeTop]) ? 0 : at[TREdgeTop], bottom = isnan(at[TREdgeBottom]) ? 0 : at[TREdgeBottom];
  const TRFloat roomX = in.width - left - right, roomY = in.height - top - bottom;
  if (area)
    {
      n->_rawFrame.x = b->cb.x + m[TREdgeLeft] + (bx == 7 && s.justifySelf == TRAlignAuto
        ? MAX(left, MIN(anchor.x + (anchor.width - w) / 2, in.width - right - w))
        : TRAlignInArea(s.justifySelf, bx, rtl, in.x + left, roomX, w, W));
      n->_rawFrame.y = b->cb.y + m[TREdgeTop] + (by == 7 && s.alignSelf == TRAlignAuto
        ? MAX(top, MIN(anchor.y + (anchor.height - h) / 2, in.height - bottom - h))
        : TRAlignInArea(s.alignSelf, by, NO, in.y + top, roomY, h, H));
      return w <= roomX + 0.001 && h <= roomY + 0.001;
    }
  const BOOL byX = !isnan(at[TREdgeLeft]) || !isnan(at[TREdgeRight]), byY = !isnan(at[TREdgeTop]) || !isnan(at[TREdgeBottom]);
  if (!byX) n->_rawFrame.x = b->x;
  if (!byY) n->_rawFrame.y = b->y;
  return (!byX || w <= roomX + 0.001) && (!byY || h <= roomY + 0.001);
}

static void TRCollectAnchors(TRNode *n, NSMutableDictionary<NSString *, NSMutableArray *> *named, NSMutableArray<TRNode *> *placed)
{
  NSString *names = n->_style->_anchor[@"anchor-name"];
  for (NSString *each in names ? [names componentsSeparatedByString: @","] : @[])
    {
      NSString *name = TRAnchorTokens(each)[0];
      if (named[name] == nil) named[name] = [NSMutableArray array];
      [named[name] addObject: n];
    }
  if (n->_anchorBox && TRIsAnchored(n)) { n->_anchorWaits = YES; [placed addObject: n]; }
  for (TRNode *c in n->_children) if (!TRNodeIsNone(c)) TRCollectAnchors(c, named, placed);
}

static TRPoint TROriginOf(TRNode *n, TRNode *root)
{
  TRPoint p = { 0, 0 };
  for (; n != nil && n != root; n = n->_parent) { p.x += n->_rawFrame.x; p.y += n->_rawFrame.y; }
  return p;
}

void TRPlaceAnchored(TRNode *root)
{
  if (!root->_anchorsBelow) return;
  NSMutableDictionary *named = [NSMutableDictionary dictionary];
  NSMutableArray<TRNode *> *placed = [NSMutableArray array];
  TRCollectAnchors(root, named, placed);
  for (TRNode *n in placed)
    {
      TRAnchorBox b;
      [(NSData *)n->_anchorBox getBytes: &b length: sizeof b];
      const TRRect before = n->_rawFrame;
      NSDictionary *a = n->_style->_anchor;
      NSString *own = a[@"position-anchor"];
      TRPoint cb = TROriginOf(n->_parent, root);
      cb.x += b.cb.x;
      cb.y += b.cb.y;
      TRAnchorLookup lookup = ^BOOL(NSString *name, TRRect *rect) {
        NSString *of = name ?: own;
        /* The last with that name that's in its place by now, and not in
           this box itself. */
        for (TRNode *x in of ? [(NSArray *)named[of] reverseObjectEnumerator] : nil)
          {
            BOOL ready = YES;
            for (TRNode *up = x; up != nil && ready; up = up->_parent) ready = !up->_anchorWaits;
            if (!ready) continue;
            TRPoint o = TROriginOf(x, root);
            *rect = TRRectMake(o.x - cb.x, o.y - cb.y, x->_rawFrame.width, x->_rawFrame.height);
            return YES;
          }
        TRSayNoAnchor(of, n);
        return NO;
      };
      if (!TRPlaceByAnchor(n, &b, NO, NO, a[@"position-area"], lookup) && a[@"position-try-fallbacks"])
        {
          BOOL fits = NO;
          for (NSString *one in [a[@"position-try-fallbacks"] componentsSeparatedByString: @","])
            {
              BOOL flipY, flipX;
              NSString *area;
              TRParseTry(one, &flipY, &flipX, &area);
              if ((fits = TRPlaceByAnchor(n, &b, flipY, flipX, area ?: a[@"position-area"], lookup))) break;
            }
          if (!fits) TRPlaceByAnchor(n, &b, NO, NO, a[@"position-area"], lookup);
        }
      n->_anchorWaits = NO;
      const TRRect now = n->_rawFrame;
      if (n->_performStamp == TRCurrentLayoutStamp() || now.x != before.x || now.y != before.y
          || now.width != before.width || now.height != before.height)
        for (TRNode *up = n->_parent; up != nil; up = up->_parent) up->_performStamp = TRCurrentLayoutStamp();
    }
}
