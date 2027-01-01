/* TRStyle.m - CSS layout properties and the declaration parser.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTransform.h"
#import "TRMotion.h"
#import "TRStyle+Internal.h"
#import "TRRecentCache+Internal.h"
#import "TRNode.h"
#import "TRGrid.h"
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

NSErrorDomain const TRStyleErrorDomain = @"TRStyleErrorDomain";

TRStyleStorage TRStyleStorageInitial(void)
{
  TRStyleStorage s;
  memset(&s, 0, sizeof s);
  s.display = TRDisplayFlex;
  s.position = TRPositionRelative;
  s.direction = TRDirectionInherit;
  s.flexDirection = TRFlexDirectionRow;
  s.flexWrap = TRFlexWrapNoWrap;
  s.justifyContent = TRAlignNormal;
  s.alignItems = TRAlignNormal;
  s.alignSelf = TRAlignAuto;
  s.alignContent = TRAlignNormal;
  s.overflow = TROverflowVisible;
  s.boxSizing = TRBoxSizingBorderBox;   /* deliberate departure from CSS */
  s.flexGrow = 0;
  s.flexShrink = 1;
  s.flexBasis = TRAuto;
  s.width = s.height = TRAuto;
  s.minWidth = s.minHeight = TRAuto;
  s.maxWidth = s.maxHeight = TRNone;
  s.aspectRatio = TRUndefined;
  for (int i = 0; i < 4; i++)
    {
      s.margin[i] = TRPx(0);
      s.padding[i] = TRPx(0);
      s.border[i] = TRPx(0);
      s.inset[i] = TRAuto;
    }
  s.rowGap = s.columnGap = TRPx(0);
  s.order = 0;
  s.justifyItems = TRAlignNormal;
  s.justifySelf = TRAlignAuto;
  s.gridAutoFlowColumn = NO;
  return s;
}

/* ------------------------------------------------------------------ */
#pragma mark Parsing helpers

static NSError *TRError(NSString *fmt, ...) NS_FORMAT_FUNCTION(1,2);
static NSError *TRError(NSString *fmt, ...)
{
  va_list ap;
  va_start(ap, fmt);
  NSString *msg = [[NSString alloc] initWithFormat: fmt arguments: ap];
  va_end(ap);
  return [NSError errorWithDomain: TRStyleErrorDomain code: TRStyleErrorInvalidDeclaration
                         userInfo: @{NSLocalizedDescriptionKey: msg}];
}

/* "flexDirection" -> "flex-direction"; "flex-direction" unchanged. */
static NSString *TRKebab(NSString *name)
{
  NSMutableString *out = [NSMutableString stringWithCapacity: [name length] + 4];
  NSUInteger n = [name length];
  for (NSUInteger i = 0; i < n; i++)
    {
      unichar c = [name characterAtIndex: i];
      if (c >= 'A' && c <= 'Z')
        {
          if (i > 0) [out appendString: @"-"];
          [out appendFormat: @"%C", (unichar)(c - 'A' + 'a')];
        }
      else
        [out appendFormat: @"%C", c];
    }
  return out;
}

/* Whitespace-separated tokens, keeping (...) groups such as calc() whole. */
static NSArray<NSString *> *TRTokens(NSString *value)
{
  NSMutableArray *out = [NSMutableArray array];
  NSMutableString *cur = [NSMutableString string];
  int depth = 0;
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  for (NSUInteger i = 0; i < [value length]; i++)
    {
      unichar c = [value characterAtIndex: i];
      if (c == '(') depth++;
      else if (c == ')' && depth > 0) depth--;
      if (depth == 0 && [ws characterIsMember: c])
        {
          if ([cur length]) { [out addObject: [cur copy]]; [cur setString: @""]; }
          continue;
        }
      [cur appendFormat: @"%C", c];
    }
  if ([cur length]) [out addObject: [cur copy]];
  return out;
}

static BOOL TRParseNumber(NSString *s, TRFloat *out)
{
  NSScanner *sc = [NSScanner scannerWithString: s];
  double d;
  if (![sc scanDouble: &d] || ![sc isAtEnd]) return NO;
  *out = d;
  return YES;
}

/* calc(), min(), max() and clamp() (CSS Values 4, 10) of px and
   percentages with + - * / and parentheses. A term is linear, px + pct %,
   or (once a min/max mixes px with %) a small expression tree evaluated at
   layout time against the percentage basis. Parsing returns NO for
   anything else (other units, a length times a length, division by a
   length or by 0, mixing numbers with lengths). */
typedef struct TRMathNode {
  char kind;                    /* 'l' linear, 'm' min, 'M' max, '+' sum, '*' scale */
  double px, pct, k;            /* linear part; scale factor for '*' */
  int n;
  struct TRMathNode **kids;
} TRMathNode;

typedef struct { double px, pct; BOOL num; TRMathNode *node; } TRCalcTerm;

static TRMathNode *TRMathNew(char kind, int n)
{
  TRMathNode *m = calloc(1, sizeof(TRMathNode));
  m->kind = kind;
  m->n = n;
  if (n > 0) m->kids = calloc(n, sizeof(TRMathNode *));
  return m;
}

static void TRMathFree(TRMathNode *m)
{
  if (!m) return;
  for (int i = 0; i < m->n; i++) TRMathFree(m->kids[i]);
  free(m->kids);
  free(m);
}

/* The term as a tree node (a fresh linear leaf for a linear term). */
static TRMathNode *TRCalcNode(TRCalcTerm t)
{
  if (t.node) return t.node;
  TRMathNode *m = TRMathNew('l', 0);
  m->px = t.px; m->pct = t.pct;
  return m;
}

static void TRCalcDrop(TRCalcTerm *t) { TRMathFree(t->node); t->node = NULL; }

static double TRMathEvalNode(const TRMathNode *m, double ref)
{
  switch (m->kind)
    {
      case 'l': return m->px + (m->pct == 0 ? 0 : m->pct * ref / 100);
      case '*': return m->k * TRMathEvalNode(m->kids[0], ref);
      case '+': return TRMathEvalNode(m->kids[0], ref) + TRMathEvalNode(m->kids[1], ref);
      default:
        {
          double r = TRMathEvalNode(m->kids[0], ref);
          for (int i = 1; i < m->n; i++)
            {
              double v = TRMathEvalNode(m->kids[i], ref);
              r = m->kind == 'm' ? MIN(r, v) : MAX(r, v);
            }
          return r;
        }
    }
}

/* Expressions: a TRValue of unit TRUnitMath holds an index into this
   table. An entry is shared by all values of the same text and held by the
   styles that have one (-_holdMath:); it goes with the last of them, and
   its index is used again. Entries never move (chunks of 256), so a
   lookup, which is always for a style that's there, needs no lock. The
   source text is kept for serialisation. */
#define TR_MATH_CHUNK 256
#define TR_MATH_CHUNKS 1024
typedef struct { TRMathNode *node; char *src; } TRMathEntry;
static TRMathEntry *TRMathTable[TR_MATH_CHUNKS];
static int TRMathCount = 0;                    /* the highest index there has been, and one */
static NSMutableIndexSet *gTRMathFree;         /* those below it that are free */

@interface TRMathHold : NSObject
{
@public
  int index;
}
@end
static NSMapTable<NSString *, TRMathHold *> *gTRMathByText;   /* holds weakly */

@implementation TRMathHold
- (void)dealloc
{
  @synchronized ([TRStyle class])
    {
      TRMathEntry *e = &TRMathTable[index / TR_MATH_CHUNK][index % TR_MATH_CHUNK];
      NSString *text = [NSString stringWithUTF8String: e->src];
      /* The text may have another entry by now. */
      if ([gTRMathByText objectForKey: text] == nil) [gTRMathByText removeObjectForKey: text];
      TRMathFree(e->node);
      free(e->src);
      e->node = NULL;
      e->src = NULL;
      if (gTRMathFree == nil) gTRMathFree = [NSMutableIndexSet indexSet];
      [gTRMathFree addIndex: (NSUInteger)index];
    }
}
@end

/* The holds of what's parsed on this thread, for the style being set. */
static __thread __unsafe_unretained NSMutableArray<TRMathHold *> *gTRMathNew;

/* A hold for good: for a value outside any style. */
static void TRMathPin(TRMathHold *h)
{
  static NSMutableSet *pinned;
  @synchronized ([TRStyle class])
    {
      if (pinned == nil) pinned = [NSMutableSet set];
      [pinned addObject: h];
    }
}

int TRMathSlotsInUse(void)
{
  @synchronized ([TRStyle class]) { return TRMathCount - (int)[gTRMathFree count]; }
}

int TRMathTextsKnown(void)
{
  @synchronized ([TRStyle class]) { return (int)[[[gTRMathByText keyEnumerator] allObjects] count]; }   /* weak-table ok: the keys are strong */
}

/* Takes the node, or frees it when the text has an entry. -1: no room. */
static int TRMathIntern(TRMathNode *node, NSString *src)
{
  TRMathHold *h = nil;
  @synchronized ([TRStyle class])
    {
      if (gTRMathByText == nil) gTRMathByText = [NSMapTable strongToWeakObjectsMapTable];
      h = [gTRMathByText objectForKey: src];
      if (h != nil) TRMathFree(node);
      else
        {
          NSUInteger freed = gTRMathFree ? [gTRMathFree firstIndex] : NSNotFound;
          int idx = freed != NSNotFound ? (int)freed : TRMathCount;
          if (idx >= TR_MATH_CHUNK * TR_MATH_CHUNKS) { TRMathFree(node); return -1; }
          if (!TRMathTable[idx / TR_MATH_CHUNK])
            TRMathTable[idx / TR_MATH_CHUNK] = calloc(TR_MATH_CHUNK, sizeof(TRMathEntry));
          TRMathEntry *e = &TRMathTable[idx / TR_MATH_CHUNK][idx % TR_MATH_CHUNK];
          e->node = node;
          e->src = strdup([src UTF8String]);
          if (freed != NSNotFound) [gTRMathFree removeIndex: freed];
          /* Publish the entry before the count that makes it visible:
             readers (TRMathEval) don't take the lock. */
          else __atomic_store_n(&TRMathCount, idx + 1, __ATOMIC_RELEASE);
          h = [TRMathHold new];
          h->index = idx;
          [gTRMathByText setObject: h forKey: src];
        }
    }
  if (gTRMathNew) [gTRMathNew addObject: h]; else TRMathPin(h);
  return h->index;
}

TRFloat TRMathEval(int index, TRFloat ref)
{
  if (index < 0 || index >= __atomic_load_n(&TRMathCount, __ATOMIC_ACQUIRE) || isnan(ref))
    return (TRFloat)NAN;
  const TRMathNode *m = TRMathTable[index / TR_MATH_CHUNK][index % TR_MATH_CHUNK].node;
  return m ? (TRFloat)TRMathEvalNode(m, ref) : (TRFloat)NAN;
}

static NSString *TRMathSource(int index)
{
  if (index < 0 || index >= __atomic_load_n(&TRMathCount, __ATOMIC_ACQUIRE)) return @"";
  const char *src = TRMathTable[index / TR_MATH_CHUNK][index % TR_MATH_CHUNK].src;
  return src ? [NSString stringWithUTF8String: src] : @"";
}

static void TRCalcSkip(const char *s, size_t *i) { while (s[*i] == ' ' || s[*i] == '\t' || s[*i] == '\n') (*i)++; }
static BOOL TRCalcSum(const char *s, size_t *i, TRCalcTerm *out);

/* Multiplies a term by a number. */
static void TRCalcScale(TRCalcTerm *t, double k)
{
  if (!t->node) { t->px *= k; t->pct *= k; return; }
  TRMathNode *m = TRMathNew('*', 1);
  m->k = k;
  m->kids[0] = t->node;
  t->node = m;
}

/* min/max over terms (consumed): folds to a linear term when every
   argument is px only, or % only (percentage bases are never negative). */
static BOOL TRCalcCombine(char kind, TRCalcTerm *args, int n, TRCalcTerm *out)
{
  BOOL ok = n > 0;
  for (int a = 1; ok && a < n; a++)
    if (args[a].num != args[0].num) ok = NO;
  if (!ok)
    {
      for (int a = 0; a < n; a++) TRCalcDrop(&args[a]);
      return NO;
    }
  BOOL allPx = YES, allPct = YES;
  for (int a = 0; a < n; a++)
    {
      if (args[a].node || args[a].pct != 0) allPx = NO;
      if (args[a].node || args[a].px != 0) allPct = NO;
    }
  out->num = args[0].num;
  out->node = NULL;
  if (allPx || allPct)
    {
      double r = allPx ? args[0].px : args[0].pct;
      for (int a = 1; a < n; a++)
        {
          double v = allPx ? args[a].px : args[a].pct;
          r = kind == 'm' ? MIN(r, v) : MAX(r, v);
        }
      out->px = allPx ? r : 0;
      out->pct = allPx ? 0 : r;
      return YES;
    }
  TRMathNode *m = TRMathNew(kind, n);
  for (int a = 0; a < n; a++) m->kids[a] = TRCalcNode(args[a]);
  out->px = out->pct = 0;
  out->node = m;
  return YES;
}

/* A comma-separated argument list up to and including ')'. */
static int TRCalcArgs(const char *s, size_t *i, TRCalcTerm *args, int max)
{
  int n = 0;
  for (;;)
    {
      if (n == max || !TRCalcSum(s, i, &args[n])) break;
      n++;
      TRCalcSkip(s, i);
      if (s[*i] == ',') { (*i)++; continue; }
      if (s[*i] == ')') { (*i)++; return n; }
      break;
    }
  for (int a = 0; a < n; a++) TRCalcDrop(&args[a]);
  return -1;
}

static BOOL TRCalcFactor(const char *s, size_t *i, TRCalcTerm *out)
{
  TRCalcSkip(s, i);
  out->node = NULL;
  if (strncmp(s + *i, "calc(", 5) == 0) { *i += 4; }
  TRCalcTerm args[32];
  int n;
  if (strncmp(s + *i, "min(", 4) == 0 || strncmp(s + *i, "max(", 4) == 0)
    {
      char kind = s[*i + 1] == 'i' ? 'm' : 'M';
      *i += 4;
      return (n = TRCalcArgs(s, i, args, 32)) > 0 && TRCalcCombine(kind, args, n, out);
    }
  if (strncmp(s + *i, "clamp(", 6) == 0)
    {
      /* clamp(MIN, VAL, MAX) = max(MIN, min(VAL, MAX)) */
      *i += 6;
      n = TRCalcArgs(s, i, args, 3);
      if (n != 3)
        {
          for (int a = 0; a < n; a++) TRCalcDrop(&args[a]);
          return NO;
        }
      TRCalcTerm inner;
      if (!TRCalcCombine('m', args + 1, 2, &inner)) { TRCalcDrop(&args[0]); return NO; }
      args[1] = inner;
      return TRCalcCombine('M', args, 2, out);
    }
  if (s[*i] == '(')
    {
      (*i)++;
      if (!TRCalcSum(s, i, out)) return NO;
      TRCalcSkip(s, i);
      if (s[*i] != ')') { TRCalcDrop(out); return NO; }
      (*i)++;
      return YES;
    }
  /* A CSS number, read by hand: strtod follows the C locale, which an
     app may have set to one with a decimal comma. */
  size_t j = *i;
  double sign = 1, v = 0;
  if (s[j] == '+' || s[j] == '-') { if (s[j] == '-') sign = -1; j++; }
  BOOL digits = NO;
  while (isdigit((unsigned char)s[j])) { v = v * 10 + (s[j] - '0'); j++; digits = YES; }
  if (s[j] == '.' && isdigit((unsigned char)s[j + 1]))
    {
      double f = 0.1;
      for (j++; isdigit((unsigned char)s[j]); j++, f /= 10) v += (s[j] - '0') * f;
      digits = YES;
    }
  if (!digits) return NO;
  if ((s[j] == 'e' || s[j] == 'E') && (isdigit((unsigned char)s[j + 1])
      || ((s[j + 1] == '+' || s[j + 1] == '-') && isdigit((unsigned char)s[j + 2]))))
    {
      j++;
      int es = 1, e = 0;
      if (s[j] == '+' || s[j] == '-') { if (s[j] == '-') es = -1; j++; }
      while (isdigit((unsigned char)s[j])) { e = e * 10 + (s[j] - '0'); j++; }
      v *= pow(10, es * e);
    }
  v *= sign;
  *i = j;
  out->px = out->pct = 0; out->num = NO;
  if (s[*i] == '%') { out->pct = v; (*i)++; }
  else if (strncmp(s + *i, "px", 2) == 0) { out->px = v; *i += 2; }
  else if (isalpha((unsigned char)s[*i])) return NO;   /* another unit */
  else { out->px = v; out->num = YES; }
  return YES;
}

static BOOL TRCalcProduct(const char *s, size_t *i, TRCalcTerm *out)
{
  if (!TRCalcFactor(s, i, out)) return NO;
  for (;;)
    {
      TRCalcSkip(s, i);
      char op = s[*i];
      if (op != '*' && op != '/') return YES;
      (*i)++;
      TRCalcTerm r;
      if (!TRCalcFactor(s, i, &r)) { TRCalcDrop(out); return NO; }
      if (op == '*')
        {
          if (!out->num && !r.num) { TRCalcDrop(out); TRCalcDrop(&r); return NO; }   /* length * length */
          /* A number term is always linear px (numbers never mix with %). */
          TRCalcTerm l = out->num ? r : *out;
          double k = out->num ? out->px : r.px;
          BOOL num = out->num && r.num;
          if (out->num) TRCalcDrop(out); else TRCalcDrop(&r);
          TRCalcScale(&l, k);
          *out = l;
          out->num = num;
        }
      else
        {
          if (!r.num || r.node || r.px == 0) { TRCalcDrop(out); TRCalcDrop(&r); return NO; }
          TRCalcScale(out, 1 / r.px);
        }
    }
}

static BOOL TRCalcSum(const char *s, size_t *i, TRCalcTerm *out)
{
  if (!TRCalcProduct(s, i, out)) return NO;
  for (;;)
    {
      TRCalcSkip(s, i);
      char op = s[*i];
      if (op != '+' && op != '-') return YES;
      (*i)++;
      TRCalcTerm r;
      if (!TRCalcProduct(s, i, &r)) { TRCalcDrop(out); return NO; }
      BOOL rZero = !r.node && r.px == 0 && r.pct == 0;
      BOOL lZero = !out->node && out->px == 0 && out->pct == 0;
      if (r.num != out->num && !rZero && !lZero) { TRCalcDrop(out); TRCalcDrop(&r); return NO; }
      double k = op == '+' ? 1 : -1;
      BOOL num = out->num && r.num;
      if (!out->node && !r.node)
        {
          out->px += k * r.px; out->pct += k * r.pct;
        }
      else
        {
          TRCalcScale(&r, k);
          TRMathNode *m = TRMathNew('+', 2);
          m->kids[0] = TRCalcNode(*out);
          m->kids[1] = TRCalcNode(r);
          out->px = out->pct = 0;
          out->node = m;
        }
      out->num = num;
    }
}

static BOOL TRIsMathFunction(NSString *t)
{
  return [t hasPrefix: @"calc("] || [t hasPrefix: @"min("]
    || [t hasPrefix: @"max("] || [t hasPrefix: @"clamp("];
}

static BOOL TRParseCalc(NSString *t, TRValue *out)
{
  if (!TRIsMathFunction(t) || ![t hasSuffix: @")"]) return NO;
  const char *s = [t UTF8String];
  size_t i = 0;
  TRCalcTerm r;
  if (!TRCalcFactor(s, &i, &r)) return NO;
  TRCalcSkip(s, &i);
  if (s[i] != 0) { TRCalcDrop(&r); return NO; }
  if (r.node)
    {
      NSString *src = [[t componentsSeparatedByCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                        componentsJoinedByString: @" "];
      while ([src rangeOfString: @"  "].location != NSNotFound)
        src = [src stringByReplacingOccurrencesOfString: @"  " withString: @" "];
      int idx = TRMathIntern(r.node, src);
      if (idx < 0) return NO;
      TRValue v = { idx, TRUnitMath, 0 };
      *out = v;
      return YES;
    }
  if (r.pct == 0) *out = TRPx(r.px);
  else if (r.px == 0) *out = TRPercent(r.pct);
  else { TRValue v = { r.px, TRUnitCalc, r.pct }; *out = v; }
  return YES;
}

/* Parses a length-percentage, plus auto/none when allowed. */
/* A corner radius is read with -doubleValue when painting, so a math
   function in one is worked out here, to px, when it has no percentage
   part (radius percentages aren't supported). Other tokens are kept. */
static NSString *TRPaintLengthToken(NSString *t)
{
  TRValue v;
  if (TRIsMathFunction(t) && TRParseCalc(t, &v)
      && (v.unit == TRUnitPoint || (v.unit == TRUnitCalc && v.pct == 0)))
    return [NSString stringWithFormat: @"%gpx", v.value];
  return t;
}

static BOOL TRParseLength(NSString *tok, TRValue *out, BOOL allowAuto, BOOL allowNone)
{
  NSString *t = [tok lowercaseString];
  if ([t isEqualToString: @"auto"])
    {
      if (!allowAuto) return NO;
      *out = TRAuto;
      return YES;
    }
  if ([t isEqualToString: @"none"])
    {
      if (!allowNone) return NO;
      *out = TRNone;
      return YES;
    }
  if (TRIsMathFunction(t)) return TRParseCalc(t, out);
  TRFloat v;
  if ([t hasSuffix: @"%"])
    {
      if (!TRParseNumber([t substringToIndex: [t length] - 1], &v)) return NO;
      *out = TRPercent(v);
      return YES;
    }
  if ([t hasSuffix: @"px"])
    t = [t substringToIndex: [t length] - 2];
  else if ([t hasSuffix: @"pt"])
    t = [t substringToIndex: [t length] - 2];
  /* Unitless numbers are accepted as px (CSS only allows 0); trellis-lint
     warns about them. */
  if (!TRParseNumber(t, &v)) return NO;
  *out = TRPx(v);
  return YES;
}

BOOL TRLengthNow(NSString *text, TRFloat whole, TRFloat *out)
{
  /* Not kept: its px are another every time. */
  __attribute__((objc_precise_lifetime)) NSMutableArray *mine = [NSMutableArray array];
  __unsafe_unretained NSMutableArray *was = gTRMathNew;
  gTRMathNew = mine;
  TRValue v;
  BOOL ok = TRParseLength([text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]], &v, NO, NO);
  gTRMathNew = was;
  if (ok) *out = v.unit == TRUnitPoint ? v.value : TRValueAt(v, whole);
  return ok;
}

static BOOL TRValueFromObject(id obj, TRValue *out, BOOL allowAuto, BOOL allowNone)
{
  if ([obj isKindOfClass: [NSNumber class]])
    {
      *out = TRPx([obj doubleValue]);
      return YES;
    }
  if ([obj isKindOfClass: [NSString class]])
    return TRParseLength([obj stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceCharacterSet]],
                         out, allowAuto, allowNone);
  return NO;
}

/* min-content, max-content, fit-content and stretch (with the prefixed
   spellings of stretch) for the size properties. */
static BOOL TRSizeKeyword(id obj, TRValue *out)
{
  if (![obj isKindOfClass: [NSString class]]) return NO;
  NSString *t = [[obj stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  TRUnit u;
  if ([t isEqualToString: @"min-content"]) u = TRUnitMinContent;
  else if ([t isEqualToString: @"max-content"]) u = TRUnitMaxContent;
  else if ([t isEqualToString: @"fit-content"]) u = TRUnitFitContent;
  else if ([t isEqualToString: @"stretch"] || [t isEqualToString: @"-webkit-fill-available"]
           || [t isEqualToString: @"-moz-available"]) u = TRUnitStretch;
  else return NO;
  out->value = 0;
  out->unit = u;
  return YES;
}

typedef struct { const char *name; int value; } TRKeyword;

static BOOL TRLookup(NSString *tok, const TRKeyword *table, int *out)
{
  const char *s = [[tok lowercaseString] UTF8String];
  for (const TRKeyword *k = table; k->name; k++)
    if (strcmp(k->name, s) == 0) { *out = k->value; return YES; }
  return NO;
}

static const TRKeyword kDisplay[] = {
  {"flex", TRDisplayFlex}, {"none", TRDisplayNone},
  /* No CSS block/inline flow: block is a column flex container. Margins
     never collapse, so every block already establishes its own formatting
     context, which is all flow-root adds. */
  {"block", TRDisplayBlock}, {"flow-root", TRDisplayBlock},
  {"inline-flex", TRDisplayFlex},
  {"grid", TRDisplayGrid}, {"inline-grid", TRDisplayGrid},
  {"contents", TRDisplayContents}, {NULL, 0}};
static const TRKeyword kPosition[] = {
  {"relative", TRPositionRelative}, {"static", TRPositionStatic},
  {"absolute", TRPositionAbsolute}, {NULL, 0}};
static const TRKeyword kDirection[] = {
  {"ltr", TRDirectionLTR}, {"rtl", TRDirectionRTL},
  {"inherit", TRDirectionInherit}, {NULL, 0}};
static const TRKeyword kFlexDirection[] = {
  {"row", TRFlexDirectionRow}, {"row-reverse", TRFlexDirectionRowReverse},
  {"column", TRFlexDirectionColumn},
  {"column-reverse", TRFlexDirectionColumnReverse}, {NULL, 0}};
static const TRKeyword kFlexWrap[] = {
  {"nowrap", TRFlexWrapNoWrap}, {"wrap", TRFlexWrapWrap},
  {"wrap-reverse", TRFlexWrapWrapReverse}, {NULL, 0}};
static const TRKeyword kAlign[] = {
  {"auto", TRAlignAuto}, {"normal", TRAlignNormal},
  {"flex-start", TRAlignFlexStart}, {"flex-end", TRAlignFlexEnd},
  {"start", TRAlignStart}, {"end", TRAlignEnd},
  {"self-start", TRAlignStart}, {"self-end", TRAlignEnd},
  {"center", TRAlignCenter}, {"stretch", TRAlignStretch},
  {"baseline", TRAlignBaseline}, {"first baseline", TRAlignBaseline},
  {"last baseline", TRAlignLastBaseline},
  {"space-between", TRAlignSpaceBetween},
  {"space-around", TRAlignSpaceAround},
  {"space-evenly", TRAlignSpaceEvenly}, {NULL, 0}};
static BOOL TRIsSelfAlign(NSString *kw)
{
  return [[kw lowercaseString] hasPrefix: @"self-"];
}

/* justify-* also accept the physical left/right. */
static const TRKeyword kJustify[] = {
  {"auto", TRAlignAuto}, {"normal", TRAlignNormal},
  {"flex-start", TRAlignFlexStart}, {"flex-end", TRAlignFlexEnd},
  {"start", TRAlignStart}, {"end", TRAlignEnd},
  {"self-start", TRAlignStart}, {"self-end", TRAlignEnd},
  {"left", TRAlignLeft}, {"right", TRAlignRight},
  {"center", TRAlignCenter}, {"stretch", TRAlignStretch},
  {"baseline", TRAlignBaseline}, {"first baseline", TRAlignBaseline},
  {"space-between", TRAlignSpaceBetween},
  {"space-around", TRAlignSpaceAround},
  {"space-evenly", TRAlignSpaceEvenly}, {NULL, 0}};
static const TRKeyword kOverflow[] = {
  {"visible", TROverflowVisible}, {"hidden", TROverflowHidden},
  {"clip", TROverflowHidden}, {"scroll", TROverflowScroll},
  {"auto", TROverflowAuto}, {NULL, 0}};
static const TRKeyword kBoxSizing[] = {
  {"content-box", TRBoxSizingContentBox},
  {"border-box", TRBoxSizingBorderBox}, {NULL, 0}};

/* Declarations that are not layout but are understood by the view layer.
   Anything else is an error, so typos surface immediately. */
static NSSet *TRVisualProperties(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects:
      @"background", @"background-color", @"color", @"opacity",
      @"font", @"font-family", @"font-size", @"font-weight", @"font-style",
      @"line-height", @"letter-spacing", @"text-align", @"white-space", @"text-overflow",
      @"border-color", @"border-style", @"border-radius",
      @"border-top-left-radius", @"border-top-right-radius", @"border-bottom-right-radius", @"border-bottom-left-radius",
      @"border-top-color", @"border-right-color", @"border-bottom-color",
      @"border-left-color", @"border-top-style", @"border-right-style",
      @"border-bottom-style", @"border-left-style", @"box-shadow", @"visibility", @"z-index",
      @"cursor", @"content", @"container-type", @"container-name",
      @"outline", @"outline-color", @"outline-style", @"outline-width", @"outline-offset",
      @"animation", @"animation-name", @"animation-duration", @"animation-timing-function", @"animation-delay",
      @"animation-iteration-count", @"animation-direction", @"animation-fill-mode", @"animation-play-state",
      @"transition", @"transition-property", @"transition-duration", @"transition-timing-function", @"transition-delay",
      @"view-transition-name", @"transform", @"transform-origin",
      @"-tr-layout-transition", @"-tr-separators", @"-tr-tint", @"-tr-hatch", @"-tr-pulse", @"-tr-theme-style", @"-tr-max-lines", @"-tr-content-transition",
      @"-tr-divider-color", @"-tr-divider-active-color", nil];
  });
  return set;
}

/* Accepted (so stylesheets written for browsers load) but not applied
   by anything yet; trellis-lint warns about each. Tests/Scripts/
   dead-properties.py keeps this list in step with what the code reads. */
NSSet<NSString *> *TRUnsupportedProperties(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects:
      @"font", @"text-overflow",
      @"visibility", @"cursor",
      @"container-name", nil];
  });
  return set;
}

/* Expands a 1-4 value box shorthand into left/top/right/bottom. */
static BOOL TRParseBox(NSString *value, TRValue out[4], BOOL allowAuto)
{
  NSArray *t = TRTokens(value);
  TRValue v[4];
  NSUInteger n = [t count];
  if (n < 1 || n > 4) return NO;
  for (NSUInteger i = 0; i < n; i++)
    if (!TRParseLength(t[i], &v[i], allowAuto, NO)) return NO;
  TRValue top = v[0];
  TRValue right = n > 1 ? v[1] : v[0];
  TRValue bottom = n > 2 ? v[2] : v[0];
  TRValue left = n > 3 ? v[3] : right;
  out[TREdgeTop] = top; out[TREdgeRight] = right;
  out[TREdgeBottom] = bottom; out[TREdgeLeft] = left;
  return YES;
}

/* rtl: map the inline logical sides for a right-to-left box (inline-start
   is the right edge). Block sides are top and bottom either way
   (horizontal-tb only). */
static int TREdgeFromSuffix(NSString *suffix, BOOL rtl)
{
  if ([suffix isEqualToString: @"left"]) return TREdgeLeft;
  if ([suffix isEqualToString: @"top"]) return TREdgeTop;
  if ([suffix isEqualToString: @"right"]) return TREdgeRight;
  if ([suffix isEqualToString: @"bottom"]) return TREdgeBottom;
  if ([suffix isEqualToString: @"inline-start"]) return rtl ? TREdgeRight : TREdgeLeft;
  if ([suffix isEqualToString: @"inline-end"]) return rtl ? TREdgeLeft : TREdgeRight;
  if ([suffix isEqualToString: @"block-start"]) return TREdgeTop;
  if ([suffix isEqualToString: @"block-end"]) return TREdgeBottom;
  return -1;
}

/* ------------------------------------------------------------------ */

/* The edges of a style as mapped for a right-to-left box, and its values
   with them (built on demand). Only a style with a logical side set has one. */
typedef struct {
  TRValue edges[4][4];          /* margin, padding, border, inset */
  TRStyleStorage s;
} TRStyleRTL;

@implementation TRStyle
{
  NSMutableDictionary<NSString *, NSString *> *_other;
  NSArray<TRMathHold *> *_math; /* the expressions its values have */
  NSDictionary<NSString *, NSString *> *_otherSnapshot;   /* -otherDeclarations' copy until the next change */
  /* Logical sides (margin-inline-start and so on) map to different
     physical edges in a right-to-left box. _s holds the edges as mapped
     for ltr; once a logical side is set (_hasLogical), _rtl holds them as
     mapped for rtl, kept in step with every later declaration, so
     declaration order decides between a logical and a physical side as in
     CSS. It's 1 KB that few styles need, so it's made then. */
  BOOL _hasLogical, _mapRTL, _rtlValid;
  BOOL _alignsText, _castsShadow;   /* what _otherSnapshot has, asked of every view at every layout */
  BOOL _touched;                /* anything set since -init (see -applyDeclarations:) */
  BOOL _writing;                /* in a declaration that is kept as written, or in one again */
  TRStyleRTL *_rtl;
}

@synthesize owner = _owner;

+ (instancetype)style
{
  return [[self alloc] init];
}

+ (instancetype)styleWithDeclarations:(NSString *)declarations
{
  return [self styleWithDeclarations: declarations error: NULL];
}

+ (instancetype)styleWithDeclarations:(NSString *)declarations error:(NSError **)error
{
  TRStyle *s = [[self alloc] init];
  if (![s applyDeclarations: declarations error: error]) return nil;
  return s;
}

+ (instancetype)styleWithDictionary:(NSDictionary *)dict error:(NSError **)error
{
  TRStyle *s = [[self alloc] init];
  if (![s applyDictionary: dict error: error]) return nil;
  return s;
}

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _s = TRStyleStorageInitial();
      _other = [NSMutableDictionary dictionary];
    }
  return self;
}

- (void)dealloc
{
  free(_rtl);
}

/* The logical sides of another style, or none. */
- (void)_takeLogicalOf:(TRStyle *)o
{
  _hasLogical = o->_hasLogical;
  _rtlValid = NO;
  if (!_hasLogical) return;
  if (_rtl == NULL) _rtl = calloc(1, sizeof *_rtl);
  memcpy(_rtl->edges, o->_rtl->edges, sizeof _rtl->edges);
}

- (id)copyWithZone:(NSZone *)zone
{
  TRStyle *c = [[[self class] allocWithZone: zone] init];
  c->_s = _s;
  c->_other = [_other mutableCopy];
  c->_math = _math;
  c->_gridTemplateColumns = _gridTemplateColumns;
  c->_gridTemplateRows = _gridTemplateRows;
  c->_gridAutoColumns = _gridAutoColumns;
  c->_gridAutoRows = _gridAutoRows;
  c->_gridTemplateAreas = _gridTemplateAreas;
  c->_gridRowStart = _gridRowStart;
  c->_gridRowEnd = _gridRowEnd;
  c->_gridColumnStart = _gridColumnStart;
  c->_gridColumnEnd = _gridColumnEnd;
  [c _takeLogicalOf: self];
  c->_touched = _touched;   /* a copy of a set style isn't fresh */
  c->_written = [_written mutableCopy];
  c->_anchor = _anchor;
  c->_cqWidth = _cqWidth;
  c->_cqHeight = _cqHeight;
  return c;
}

/* Read on every draw (the box's outline, each child's shadow), so the
   copy is made once per change, not per call. */
- (NSDictionary *)otherDeclarations
{
  if (_otherSnapshot == nil)
    {
      _otherSnapshot = [_other copy];
      _alignsText = _otherSnapshot[@"text-align"] != nil;
      _castsShadow = _otherSnapshot[@"box-shadow"] != nil;
    }
  return _otherSnapshot;
}

/* The copy a box keeps to tell a change by: the very dictionary. */
- (void)tr_shareDeclarationsOf:(TRStyle *)s { _otherSnapshot = s.otherDeclarations; }

BOOL TRStyleAlignsText(TRStyle *st)
{
  if (st == nil) return NO;
  if (st->_otherSnapshot == nil) (void)st.otherDeclarations;
  return st->_alignsText;
}

BOOL TRStyleCastsShadow(TRStyle *st)
{
  if (st == nil) return NO;
  if (st->_otherSnapshot == nil) (void)st.otherDeclarations;
  return st->_castsShadow;
}

- (void)changed
{
  _touched = YES;
  _rtlValid = NO;
  [_owner markDirty];
}

static void TRGetEdges(const TRStyleStorage *s, TRValue out[4][4])
{
  memcpy(out[0], s->margin, sizeof s->margin);
  memcpy(out[1], s->padding, sizeof s->padding);
  memcpy(out[2], s->border, sizeof s->border);
  memcpy(out[3], s->inset, sizeof s->inset);
}

static void TRPutEdges(TRStyleStorage *s, TRValue in[4][4])
{
  memcpy(s->margin, in[0], sizeof s->margin);
  memcpy(s->padding, in[1], sizeof s->padding);
  memcpy(s->border, in[2], sizeof s->border);
  memcpy(s->inset, in[3], sizeof s->inset);
}

static BOOL TRIsEdgeProperty(NSString *p)
{
  return [p hasPrefix: @"margin"] || [p hasPrefix: @"padding"]
    || [p hasPrefix: @"border"] || [p hasPrefix: @"inset"]
    || [p isEqualToString: @"left"] || [p isEqualToString: @"right"]
    || [p isEqualToString: @"top"] || [p isEqualToString: @"bottom"];
}

const TRStyleStorage *TRStyleStorageForDirection(TRStyle *st, TRDirection dir)
{
  if (dir != TRDirectionRTL || !st->_hasLogical) return &st->_s;
  if (!st->_rtlValid)
    {
      st->_rtl->s = st->_s;
      TRPutEdges(&st->_rtl->s, st->_rtl->edges);
      st->_rtlValid = YES;
    }
  return &st->_rtl->s;
}

/* Declarations applied to a fresh style, parsed once per text: the same
   component made 300 times (cardtable's cards) parsed its declarations
   300 times. Only a style nothing has been set on can take a cached
   result, which is then exactly what parsing would have made. */
static TRRecentCache *gTRFreshStyles;

- (void)tr_adoptStateOf:(TRStyle *)o
{
  _s = o->_s;
  _other = [o->_other mutableCopy];
  _math = o->_math;
  _otherSnapshot = nil;
  _gridTemplateColumns = o->_gridTemplateColumns;
  _gridTemplateRows = o->_gridTemplateRows;
  _gridAutoColumns = o->_gridAutoColumns;
  _gridAutoRows = o->_gridAutoRows;
  _gridTemplateAreas = o->_gridTemplateAreas;
  _gridRowStart = o->_gridRowStart;
  _gridRowEnd = o->_gridRowEnd;
  _gridColumnStart = o->_gridColumnStart;
  _gridColumnEnd = o->_gridColumnEnd;
  [self _takeLogicalOf: o];
  _written = [o->_written mutableCopy];
  _anchor = o->_anchor;
  if (_written && (_cqWidth != o->_cqWidth || _cqHeight != o->_cqHeight))
    [self tr_resolveForContainerWidth: _cqWidth height: _cqHeight];
}

- (BOOL)applyDeclarations:(NSString *)declarations error:(NSError **)error
{
  BOOL fresh = !_touched && [declarations length] > 0;
  if (fresh)
    {
      static dispatch_once_t once;
      dispatch_once(&once, ^{ gTRFreshStyles = [[TRRecentCache alloc] initWithLimit: 512]; });
      TRStyle *parsed = [gTRFreshStyles objectForKey: declarations];
      if (parsed != nil)
        {
          [self tr_adoptStateOf: parsed];
          [self changed];
          return YES;
        }
    }
  if (![self tr_parseDeclarations: declarations error: error]) return NO;
  if (fresh) [gTRFreshStyles setObject: [self copy] forKey: [declarations copy]];
  return YES;
}

- (BOOL)tr_parseDeclarations:(NSString *)declarations error:(NSError **)error
{
  for (NSString *decl in [declarations componentsSeparatedByString: @";"])
    {
      NSString *d = [decl stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([d length] == 0) continue;
      NSRange colon = [d rangeOfString: @":"];
      if (colon.location == NSNotFound)
        {
          if (error) *error = TRError(@"expected 'property: value' in \"%@\"", d);
          return NO;
        }
      NSString *prop = [[d substringToIndex: colon.location]
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      NSString *val = [[d substringFromIndex: NSMaxRange(colon)]
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([val hasSuffix: @"!important"])
        val = [[val substringToIndex: [val length] - 10]
          stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if (![self setCSSValue: val forProperty: prop error: error]) return NO;
    }
  return YES;
}

- (BOOL)applyDictionary:(NSDictionary *)dict error:(NSError **)error
{
  for (NSString *key in dict)
    if (![self setCSSValue: dict[key] forProperty: key error: error]) return NO;
  return YES;
}

- (BOOL)setValue:(id)value forProperty:(NSString *)property error:(NSError **)error
{
  return [self setCSSValue: value forProperty: property error: error];
}

/* ---- Container query units (0.17) ---- */

/* A value with its cqw, cqh, cqi, cqb, cqmin and cqmax as px, for a
   container of this size (writing is horizontal, so cqi is cqw). The same
   object when it has none. */
static NSString *TRWithoutContainerUnits(NSString *v, TRFloat w, TRFloat h)
{
  if ([v rangeOfString: @"cq" options: NSCaseInsensitiveSearch].location == NSNotFound) return v;
  static NSRegularExpression *re;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    re = [NSRegularExpression regularExpressionWithPattern: @"(?<![\\w.#-])([-+]?(?:\\d+\\.?\\d*|\\.\\d+))cq(min|max|w|h|i|b)(?![\\w-])"
                                                   options: NSRegularExpressionCaseInsensitive error: NULL];
  });
  NSArray *found = [re matchesInString: v options: 0 range: NSMakeRange(0, [v length])];
  if ([found count] == 0) return v;
  NSMutableString *out = [v mutableCopy];
  for (NSTextCheckingResult *m in [found reverseObjectEnumerator])
    {
      NSString *unit = [[v substringWithRange: [m rangeAtIndex: 2]] lowercaseString];
      TRFloat of = [unit isEqualToString: @"min"] ? MIN(w, h) : [unit isEqualToString: @"max"] ? MAX(w, h)
        : [unit isEqualToString: @"h"] || [unit isEqualToString: @"b"] ? h : w;
      /* In thousandths: a printf's %g has the locale's decimal comma. */
      long long k = llround([[v substringWithRange: [m rangeAtIndex: 1]] doubleValue] * of * 10);
      [out replaceCharactersInRange: [m range] withString:
        [NSString stringWithFormat: @"%s%lld.%03lldpx", k < 0 ? "-" : "", llabs(k) / 1000, llabs(k) % 1000]];
    }
  return out;
}

- (void)tr_resolveForContainerWidth:(TRFloat)width height:(TRFloat)height
{
  _cqWidth = width;
  _cqHeight = height;
  _writing = YES;
  for (NSArray *d in _written)
    [self tr_setCSSValue: TRWithoutContainerUnits(d[1], width, height) forProperty: d[0] error: NULL];
  _writing = NO;
  [self changed];
}

/* What was parsed for one of its values, with what it had: those that a
   value still has. */
- (void)_holdMath:(NSArray<TRMathHold *> *)parsed
{
  TRValue all[42];   /* 9, 16 edges, and 16 more as mapped for rtl */
  int n = 0;
  const TRValue own[9] = { _s.flexBasis, _s.width, _s.height, _s.minWidth, _s.minHeight, _s.maxWidth, _s.maxHeight, _s.rowGap, _s.columnGap };
  for (int i = 0; i < 9; i++) all[n++] = own[i];
  TRValue ltr[4][4];
  TRGetEdges(&_s, ltr);
  for (int i = 0; i < 16; i++) { all[n++] = ltr[i / 4][i % 4]; if (_hasLogical) all[n++] = _rtl->edges[i / 4][i % 4]; }
  NSMutableArray *keep = [NSMutableArray array];
  for (NSArray *some in @[ _math ?: @[], parsed ])
    for (TRMathHold *h in some)
      for (int i = 0; i < n; i++)
        if (all[i].unit == TRUnitMath && (int)all[i].value == h->index)
          {
            if ([keep indexOfObjectIdenticalTo: h] == NSNotFound) [keep addObject: h];
            break;
          }
  _math = [keep count] ? keep : nil;
}

/* A value read from outside may outlive the style. */
- (TRValue)_given:(TRValue)v
{
  if (v.unit == TRUnitMath)
    for (TRMathHold *h in _math) if (h->index == (int)v.value) TRMathPin(h);
  return v;
}

- (BOOL)setCSSValue:(id)value forProperty:(NSString *)property error:(NSError **)error
{
  id px = !_writing && [value isKindOfClass: [NSString class]] ? TRWithoutContainerUnits(value, _cqWidth, _cqHeight) : value;
  if (_writing || (px == value && _written == nil)) return [self tr_setCSSValue: value forProperty: property error: error];
  _writing = YES;
  BOOL ok = [self tr_setCSSValue: px forProperty: property error: error];
  _writing = NO;
  if (!ok) return NO;
  /* What's said after one counts over it, so it's kept too. */
  if (_written == nil) _written = [NSMutableArray array];
  [_written addObject: @[ property, value ]];
  return YES;
}

- (BOOL)tr_setCSSValue:(id)value forProperty:(NSString *)property error:(NSError **)error
{
  _touched = YES;
  /* Custom properties (--name) are resolved by the markup layer; a style
     set from code accepts and ignores them. */
  if ([property hasPrefix: @"--"]) return YES;
  NSString *p = TRKebab(property);
  /* Logical sizes; horizontal-tb only, so inline is width either way. */
  static NSDictionary *logicalSizes;
  static dispatch_once_t sizesOnce;
  dispatch_once(&sizesOnce, ^{
    logicalSizes = @{ @"inline-size": @"width", @"block-size": @"height",
      @"min-inline-size": @"min-width", @"min-block-size": @"min-height",
      @"max-inline-size": @"max-width", @"max-block-size": @"max-height" };
  });
  if (logicalSizes[p]) p = logicalSizes[p];
  NSString *sv = [value isKindOfClass: [NSString class]]
    ? [(NSString *)value stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceCharacterSet]]
    : [value description];
  BOOL edges = TRIsEdgeProperty(p);
  if (edges && !_hasLogical && [p rangeOfString: @"inline"].location != NSNotFound)
    {
      if (_rtl == NULL) _rtl = calloc(1, sizeof *_rtl);
      TRGetEdges(&_s, _rtl->edges);
      _hasLogical = YES;
    }
  NSMutableArray *math = [sv rangeOfString: @"("].location != NSNotFound ? [NSMutableArray array] : nil;
  gTRMathNew = math;
  BOOL ok = YES;
  if (edges && _hasLogical)
    {
      /* The same declaration as mapped for rtl, into _rtl. Side
         styles and colours (border-inline-start: 1px solid red) are kept
         for ltr only, so -otherDeclarations comes from the ltr pass. */
      TRValue ltr[4][4];
      TRGetEdges(&_s, ltr);
      TRPutEdges(&_s, _rtl->edges);
      NSMutableDictionary *other = [_other mutableCopy];
      _mapRTL = YES;
      ok = [self _set: p value: value string: sv];
      _mapRTL = NO;
      if (ok) TRGetEdges(&_s, _rtl->edges);
      TRPutEdges(&_s, ltr);
      _other = other;
      _otherSnapshot = nil;
    }
  if (ok) ok = [self _set: p value: value string: sv];
  gTRMathNew = nil;
  if ([math count]) [self _holdMath: math];
  if (!ok)
    {
      if (error)
        {
          BOOL known = [self _isKnownProperty: p];
          *error = known && [p isEqualToString: @"position"] && [[sv lowercaseString] isEqualToString: @"sticky"]
            ? TRError(@"position: sticky: %@", TR_STICKY_PLACE) : known
            ? TRError(@"invalid value \"%@\" for %@", sv, p)
            : TRError(@"unknown property \"%@\"", property);
        }
      return NO;
    }
  [self changed];
  return YES;
}

- (BOOL)_isKnownProperty:(NSString *)p
{
  static NSSet *layout;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    layout = [NSSet setWithObjects: @"display", @"position", @"direction",
      @"flex-direction", @"flex-wrap", @"flex-flow", @"justify-content",
      @"align-items", @"align-self", @"align-content", @"place-content",
      @"place-items", @"place-self", @"overflow", @"box-sizing", @"flex",
      @"flex-grow", @"flex-shrink", @"flex-basis", @"width", @"height",
      @"min-width", @"min-height", @"max-width", @"max-height",
      @"aspect-ratio", @"margin", @"padding", @"border", @"border-width",
      @"inset", @"gap", @"row-gap", @"column-gap", @"order", @"left",
      @"top", @"right", @"bottom", @"grid-template-columns", @"grid-template-rows",
      @"grid-template-areas", @"grid-auto-columns", @"grid-auto-rows", @"grid-auto-flow",
      @"grid-row", @"grid-column", @"grid-area", @"grid-row-start", @"grid-row-end",
      @"grid-column-start", @"grid-column-end", @"justify-items", @"justify-self",
      @"place-items", @"place-self", @"anchor-name", @"position-anchor",
      @"position-area", @"position-try-fallbacks", nil];
  });
  return [layout containsObject: p] || [p isEqualToString: @"transition"] || [p isEqualToString: @"animation"]
    || (([p hasPrefix: @"transition-"] || [p hasPrefix: @"animation-"]) && [TRVisualProperties() containsObject: p]);
}

/* Sets one kebab-case property. Returns NO on an invalid value or an
   unknown property. */
/* Splits an optional safe/unsafe overflow-alignment prefix off v; *safe
   is YES for safe (unsafe is the default behaviour). */
static NSString *TRStripOverflowAlign(NSString *v, BOOL *safe)
{
  *safe = NO;
  NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
  if ([v hasPrefix: @"safe "]) { *safe = YES; return [[v substringFromIndex: 5] stringByTrimmingCharactersInSet: ws]; }
  if ([v hasPrefix: @"unsafe "]) return [[v substringFromIndex: 7] stringByTrimmingCharactersInSet: ws];
  return v;
}

- (BOOL)_set:(NSString *)p value:(id)obj string:(NSString *)v
{
  NSDictionary *anchor = _anchor;
  int taken = TRSetAnchorDeclaration(p, v, &anchor);
  _anchor = anchor;
  switch (taken)
    {
      case 0: return NO;
      case 1:
        /* auto until its anchor is found. */
        if (!TRHasAnchors(v)) return YES;
        obj = v = [p hasPrefix: @"max-"] ? @"none" : [p hasPrefix: @"min-"] ? @"0" : @"auto";
    }
  _otherSnapshot = nil;   /* every change to _other comes through here */
  int k;
  TRValue len;
  TRFloat f;

#define KEYWORD(NAME, TABLE, FIELD, TYPE) \
  if ([p isEqualToString: NAME]) { \
    if (!TRLookup(v, TABLE, &k)) return NO; \
    _s.FIELD = (TYPE)k; return YES; }
/* initial is the property's initial value: auto, none (max-*) or 0. */
#define LENGTH(NAME, FIELD, AUTO, NONE) \
  if ([p isEqualToString: NAME]) { \
    if ([obj isKindOfClass: [NSString class]] && [[obj lowercaseString] isEqualToString: @"initial"]) \
      len = (AUTO) ? TRAuto : ((NONE) ? TRNone : TRPx(0)); \
    else if (!TRSizeKeyword(obj, &len) && !TRValueFromObject(obj, &len, AUTO, NONE)) return NO; \
    _s.FIELD = len; return YES; }

  KEYWORD(@"display", kDisplay, display, TRDisplay)
  KEYWORD(@"position", kPosition, position, TRPosition)
  KEYWORD(@"direction", kDirection, direction, TRDirection)
  KEYWORD(@"flex-direction", kFlexDirection, flexDirection, TRFlexDirection)
  KEYWORD(@"flex-wrap", kFlexWrap, flexWrap, TRFlexWrap)
  if ([p isEqualToString: @"justify-content"] || [p isEqualToString: @"align-content"])
    {
      /* An optional safe/unsafe prefix; unsafe is the default behaviour. */
      BOOL safe = NO;
      NSString *kw = v;
      if ([kw hasPrefix: @"safe "]) { safe = YES; kw = [[kw substringFromIndex: 5] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]; }
      else if ([kw hasPrefix: @"unsafe "]) kw = [[kw substringFromIndex: 7] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      BOOL justify = [p isEqualToString: @"justify-content"];
      if (!TRLookup(kw, justify ? kJustify : kAlign, &k)) return NO;
      if (justify) { _s.justifyContent = (TRAlign)k; _s.justifyContentSafe = safe; }
      else { _s.alignContent = (TRAlign)k; _s.alignContentSafe = safe; }
      return YES;
    }
  if ([p isEqualToString: @"align-items"] || [p isEqualToString: @"align-self"])
    {
      BOOL safe;
      NSString *kw = TRStripOverflowAlign(v, &safe);
      if (!TRLookup(kw, kAlign, &k)) return NO;
      BOOL isSelf = TRIsSelfAlign(kw);
      if ([p isEqualToString: @"align-items"]) { _s.alignItems = (TRAlign)k; _s.alignItemsSafe = safe; _s.alignItemsSelf = isSelf; }
      else { _s.alignSelf = (TRAlign)k; _s.alignSelfSafe = safe; _s.alignSelfSelf = isSelf; }
      return YES;
    }
  KEYWORD(@"overflow", kOverflow, overflow, TROverflow)
  KEYWORD(@"box-sizing", kBoxSizing, boxSizing, TRBoxSizing)
  LENGTH(@"width", width, YES, NO)
  LENGTH(@"height", height, YES, NO)
  LENGTH(@"min-width", minWidth, YES, NO)
  LENGTH(@"min-height", minHeight, YES, NO)
  LENGTH(@"max-width", maxWidth, NO, YES)
  LENGTH(@"max-height", maxHeight, NO, YES)
  LENGTH(@"flex-basis", flexBasis, YES, NO)
  /* gap's "normal" is 0 for flex and grid containers. */
  if (([p isEqualToString: @"row-gap"] || [p isEqualToString: @"column-gap"])
      && [v isKindOfClass: [NSString class]]
      && [[[v lowercaseString] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] isEqualToString: @"normal"])
    {
      if ([p isEqualToString: @"row-gap"]) { _s.rowGap = TRPx(0); _s.rowGapSet = NO; }
      else { _s.columnGap = TRPx(0); _s.columnGapSet = NO; }
      return YES;
    }
  if ([p isEqualToString: @"row-gap"]) _s.rowGapSet = YES;
  if ([p isEqualToString: @"column-gap"]) _s.columnGapSet = YES;
  LENGTH(@"row-gap", rowGap, NO, NO)
  LENGTH(@"column-gap", columnGap, NO, NO)
#undef KEYWORD
#undef LENGTH

  if ([p isEqualToString: @"flex-basis"] && [[v lowercaseString] isEqualToString: @"content"])
    { _s.flexBasis = TRAuto; return YES; }
  if ([p isEqualToString: @"flex-grow"] || [p isEqualToString: @"flex-shrink"])
    {
      if (!TRParseNumber(v, &f) || f < 0) return NO;
      if ([p isEqualToString: @"flex-grow"]) _s.flexGrow = f; else _s.flexShrink = f;
      return YES;
    }
  if ([p isEqualToString: @"order"])
    {
      if (!TRParseNumber(v, &f)) return NO;
      _s.order = (NSInteger)f;
      return YES;
    }
  if ([p isEqualToString: @"aspect-ratio"])
    {
      NSString *t = [v stringByReplacingOccurrencesOfString: @" " withString: @""];
      if ([t isEqualToString: @"auto"]) { _s.aspectRatio = TRUndefined; _s.aspectRatioAuto = NO; return YES; }
      /* auto && <ratio>, in either order. */
      BOOL withAuto = NO;
      if ([t hasPrefix: @"auto"]) { withAuto = YES; t = [t substringFromIndex: 4]; }
      else if ([t hasSuffix: @"auto"]) { withAuto = YES; t = [t substringToIndex: [t length] - 4]; }
      NSArray *parts = [t componentsSeparatedByString: @"/"];
      TRFloat a, b = 1;
      if (!TRParseNumber(parts[0], &a)) return NO;
      if ([parts count] == 2 && !TRParseNumber(parts[1], &b)) return NO;
      if ([parts count] > 2 || a < 0 || b < 0) return NO;
      /* A degenerate ratio (0, or x/0) behaves as auto (CSS Values 4). */
      _s.aspectRatio = (a == 0 || b == 0) ? TRUndefined : a / b;
      _s.aspectRatioAuto = withAuto;
      return YES;
    }
  if ([p isEqualToString: @"gap"])
    {
      NSArray *t = TRTokens(v);
      TRValue r, c;
      if ([t count] < 1 || [t count] > 2) return NO;
      BOOL (^gapLen)(NSString *, TRValue *) = ^BOOL(NSString *tok, TRValue *out) {
        if ([[tok lowercaseString] isEqualToString: @"normal"]) { *out = TRPx(0); return YES; }
        return TRParseLength(tok, out, NO, NO);
      };
      if (!gapLen(t[0], &r)) return NO;
      c = r;
      if ([t count] == 2 && !gapLen(t[1], &c)) return NO;
      _s.rowGap = r; _s.columnGap = c;
      _s.rowGapSet = ![[t[0] lowercaseString] isEqualToString: @"normal"];
      _s.columnGapSet = ![[[t lastObject] lowercaseString] isEqualToString: @"normal"];
      return YES;
    }
  if ([p isEqualToString: @"flex"])
    return [self _setFlexShorthand: v];
  if ([p hasPrefix: @"grid"] || [p isEqualToString: @"justify-items"] || [p isEqualToString: @"justify-self"])
    {
      int r = [self _setGrid: p value: v];
      if (r >= 0) return r == 1;
    }
  if ([p isEqualToString: @"flex-flow"])
    {
      for (NSString *t in TRTokens(v))
        {
          if (TRLookup(t, kFlexDirection, &k)) _s.flexDirection = (TRFlexDirection)k;
          else if (TRLookup(t, kFlexWrap, &k)) _s.flexWrap = (TRFlexWrap)k;
          else return NO;
        }
      return YES;
    }
  if ([p hasPrefix: @"place-"])
    {
      NSArray *t = TRTokens(v);
      int a, b;
      if ([t count] < 1 || [t count] > 2) return NO;
      if (!TRLookup(t[0], kAlign, &a)) return NO;
      b = a;
      if ([t count] == 2 && !TRLookup(t[1], kJustify, &b)) return NO;
      if ([p isEqualToString: @"place-content"])
        { _s.alignContent = (TRAlign)a; _s.justifyContent = (TRAlign)b; return YES; }
      if ([p isEqualToString: @"place-items"])
        { _s.alignItems = (TRAlign)a; _s.justifyItems = (TRAlign)b; return YES; }
      if ([p isEqualToString: @"place-self"])
        { _s.alignSelf = (TRAlign)a; _s.justifySelf = (TRAlign)b; return YES; }
      return NO;
    }
  if ([p isEqualToString: @"margin"])
    return TRParseBox(v, _s.margin, YES);
  if ([p isEqualToString: @"padding"])
    return TRParseBox(v, _s.padding, NO);
  if ([p isEqualToString: @"border-width"])
    return TRParseBox(v, _s.border, NO);
  if ([p isEqualToString: @"inset"])
    return TRParseBox(v, _s.inset, YES);
  if ([p isEqualToString: @"left"] || [p isEqualToString: @"top"]
      || [p isEqualToString: @"right"] || [p isEqualToString: @"bottom"])
    {
      if (!TRValueFromObject(obj, &len, YES, NO)) return NO;
      _s.inset[TREdgeFromSuffix(p, NO)] = len;
      return YES;
    }
  if ([p hasSuffix: @"-inline"] || [p hasSuffix: @"-block"])
    {
      /* margin-inline: <start> [<end>], and -block, padding-, inset-. */
      BOOL inl = [p hasSuffix: @"-inline"];
      NSString *base = [p substringToIndex: [p length] - (inl ? 7 : 6)];
      TRValue *box = [base isEqualToString: @"margin"] ? _s.margin
        : [base isEqualToString: @"padding"] ? _s.padding
        : [base isEqualToString: @"inset"] ? _s.inset : NULL;
      if (box == NULL) return NO;
      BOOL allowAuto = box != _s.padding;
      NSArray *t = TRTokens(v);
      TRValue a, b;
      if ([t count] < 1 || [t count] > 2) return NO;
      if (!TRParseLength(t[0], &a, allowAuto, NO)) return NO;
      b = a;
      if ([t count] == 2 && !TRParseLength(t[1], &b, allowAuto, NO)) return NO;
      if (inl)
        {
          box[TREdgeFromSuffix(@"inline-start", _mapRTL)] = a;
          box[TREdgeFromSuffix(@"inline-end", _mapRTL)] = b;
        }
      else { box[TREdgeTop] = a; box[TREdgeBottom] = b; }
      return YES;
    }
  if ([p hasPrefix: @"margin-"] || [p hasPrefix: @"padding-"] || [p hasPrefix: @"inset-"])
    {
      NSRange dash = [p rangeOfString: @"-"];
      NSString *base = [p substringToIndex: dash.location];
      int e = TREdgeFromSuffix([p substringFromIndex: NSMaxRange(dash)], _mapRTL);
      if (e < 0) return NO;
      BOOL allowAuto = ![base isEqualToString: @"padding"];
      if (!TRValueFromObject(obj, &len, allowAuto, NO)) return NO;
      if ([base isEqualToString: @"margin"]) _s.margin[e] = len;
      else if ([base isEqualToString: @"padding"]) _s.padding[e] = len;
      else _s.inset[e] = len;
      return YES;
    }
  if ([p hasPrefix: @"border-"] && [p hasSuffix: @"-width"])
    {
      NSString *mid = [p substringWithRange: NSMakeRange(7, [p length] - 13)];
      int e = TREdgeFromSuffix(mid, _mapRTL);
      if (e < 0) return NO;
      if (!TRValueFromObject(obj, &len, NO, NO)) return NO;
      _s.border[e] = len;
      return YES;
    }
  int borderEdge = -1;
  if ([p hasPrefix: @"border-"] && [p rangeOfString: @"-" options: 0
        range: NSMakeRange(7, [p length] - 7)].location == NSNotFound)
    borderEdge = TREdgeFromSuffix([p substringFromIndex: 7], _mapRTL);
  if ([p isEqualToString: @"border"] || borderEdge >= 0
      || ([p hasPrefix: @"border-"] && [p hasPrefix: @"border-inline-"])
      || ([p hasPrefix: @"border-"] && [p hasPrefix: @"border-block-"]))
    {
      /* border[-side]: <width> || <style> || <color>; only the width is
         layout. A side's style and colour go in border-<side>-style and
         -color; the all-sides shorthand clears those. */
      if (borderEdge < 0 && ![p isEqualToString: @"border"])
        {
          borderEdge = TREdgeFromSuffix([p substringFromIndex: 7], _mapRTL);
          if (borderEdge < 0) return NO;
        }
      static NSSet *styles;
      static dispatch_once_t once;
      dispatch_once(&once, ^{
        styles = [NSSet setWithObjects: @"none", @"hidden", @"solid", @"dashed",
          @"dotted", @"double", @"groove", @"ridge", @"inset", @"outset", nil];
      });
      static NSString *const sideNames[4] = { @"left", @"top", @"right", @"bottom" };
      TRValue w = TRPx(0);
      BOOL sawWidth = NO;
      NSString *bs = nil, *bc = nil;
      for (NSString *t in TRTokens(v))
        {
          if (!sawWidth && TRParseLength(t, &len, NO, NO)) { w = len; sawWidth = YES; }
          else if ([styles containsObject: [t lowercaseString]]) bs = [t lowercaseString];
          else bc = t;
        }
      if ([bs isEqualToString: @"none"] || [bs isEqualToString: @"hidden"])
        w = TRPx(0);   /* CSS: no style means no border, whatever the width */
      else if (!sawWidth && bs != nil)
        w = TRPx(3);   /* CSS 'medium' */
      if (borderEdge < 0)
        {
          if (bs) _other[@"border-style"] = bs;
          if (bc) _other[@"border-color"] = bc;
          for (int i = 0; i < 4; i++)
            {
              [_other removeObjectForKey: [NSString stringWithFormat: @"border-%@-style", sideNames[i]]];
              [_other removeObjectForKey: [NSString stringWithFormat: @"border-%@-color", sideNames[i]]];
              _s.border[i] = w;
            }
        }
      else
        {
          NSString *side = sideNames[borderEdge];
          NSString *sk = [NSString stringWithFormat: @"border-%@-style", side];
          NSString *ck = [NSString stringWithFormat: @"border-%@-color", side];
          if (bs) _other[sk] = bs; else _other[sk] = @"solid";
          if (bc) _other[ck] = bc; else [_other removeObjectForKey: ck];
          _s.border[borderEdge] = w;
        }
      return YES;
    }
  if ([p isEqualToString: @"border-radius"])
    {
      /* The shorthand sets all four corners (css-backgrounds 5.1): one to
         four values, clockwise from top-left as margin's are; only the
         horizontal radii before a "/" (corners are drawn circular). It
         replaces earlier longhands, as a shorthand does. */
      /* A slash inside calc() divides; only a top-level slash separates
         horizontal and vertical radii. */
      NSUInteger end = [v length];
      NSInteger depth = 0;
      for (NSUInteger i = 0; i < [v length]; i++)
        {
          unichar c = [v characterAtIndex: i];
          if (c == '(') depth++;
          else if (c == ')') depth--;
          else if (c == '/' && depth == 0) { end = i; break; }
        }
      NSString *h = [v substringToIndex: end];
      NSMutableArray *t = [NSMutableArray array];
      for (NSString *tok in TRTokens(h)) [t addObject: TRPaintLengthToken(tok)];
      if ([t count] < 1 || [t count] > 4) return NO;
      static NSString *const corners[4] = { @"border-top-left-radius", @"border-top-right-radius",
                                            @"border-bottom-right-radius", @"border-bottom-left-radius" };
      for (int i = 0; i < 4; i++) [_other removeObjectForKey: corners[i]];
      _other[p] = t[0];
      if ([t count] > 1)
        {
          NSUInteger n = [t count];
          NSString *tl = t[0], *tr = t[1], *br = n > 2 ? t[2] : t[0], *bl = n > 3 ? t[3] : t[1];
          NSString *vals[4] = { tl, tr, br, bl };
          for (int i = 0; i < 4; i++) _other[corners[i]] = vals[i];
        }
      return YES;
    }
  if ([p isEqualToString: @"view-transition-name"])
    {
      if (!TRTransitionNameIsValid(v)) return NO;
      _other[p] = v;
      gTRNamesSeen = YES;
      return YES;
    }
  if ([p isEqualToString: @"transform"] || [p isEqualToString: @"transform-origin"])
    {
      _other[p] = v;
      gTRTransformsSeen = YES;
      return YES;
    }
  if ([p isEqualToString: @"-tr-content-transition"])
    {
      _other[p] = v;
      gTRTransitionsSeen = YES;
      return YES;
    }
  if ([p isEqualToString: @"transition"] || [p isEqualToString: @"animation"])
    {
      NSDictionary *l = [p isEqualToString: @"animation"] ? TRAnimationLonghands(v) : TRTransitionLonghands(v);
      if (l == nil) return NO;
      [_other addEntriesFromDictionary: l];
      gTRTransitionsSeen = YES;
      return YES;
    }
  if (([p hasPrefix: @"transition-"] || [p hasPrefix: @"animation-"]) && [TRVisualProperties() containsObject: p])
    {
      if (!([p hasPrefix: @"a"] ? TRAnimationValueIsValid(p, v) : TRTransitionValueIsValid(p, v))) return NO;
      _other[p] = v;
      gTRTransitionsSeen = YES;
      return YES;
    }
  if ([TRVisualProperties() containsObject: p] || [p hasPrefix: @"--"]
      || [p hasPrefix: @"-trellis-"])
    {
      /* An all-sides colour or style replaces the per-side ones. */
      if ([p isEqualToString: @"border-color"] || [p isEqualToString: @"border-style"])
        for (NSString *side in @[@"left", @"top", @"right", @"bottom"])
          [_other removeObjectForKey: [NSString stringWithFormat: @"border-%@-%@", side,
                                         [p substringFromIndex: 7]]];
      if ([p hasSuffix: @"-style"] && [p hasPrefix: @"border-"]) v = [v lowercaseString];
      if ([p hasPrefix: @"border-"] && [p hasSuffix: @"-radius"]) v = TRPaintLengthToken(v);
      /* font-size is read with -doubleValue too: calc(var(--tr-font-size) * 0.82)
         becomes px here (a pack scaling its small size with the body; adwaita). */
      if ([p isEqualToString: @"font-size"]) v = TRPaintLengthToken(v);
      /* initial (or unset): as if never set, so the view's own colour,
         font or fill comes back (color: initial was kept as a value no
         colour parses from, and the override stayed). */
      if ([[v lowercaseString] isEqualToString: @"initial"] || [[v lowercaseString] isEqualToString: @"unset"])
        {
          [_other removeObjectForKey: p];
          return YES;
        }
      _other[p] = v;
      return YES;
    }
  return NO;
}

/* Grid properties. Returns 1 = set, 0 = invalid value, -1 = not a grid property. */
- (int)_setGrid:(NSString *)p value:(NSString *)v
{
  int k;
  if ([p isEqualToString: @"justify-items"] || [p isEqualToString: @"justify-self"])
    {
      BOOL safe;
      NSString *kw = TRStripOverflowAlign(v, &safe);
      if (!TRLookup(kw, kJustify, &k)) return 0;
      BOOL isSelf = TRIsSelfAlign(kw);
      if ([p isEqualToString: @"justify-items"]) { _s.justifyItems = (TRAlign)k; _s.justifyItemsSafe = safe; _s.justifyItemsSelf = isSelf; }
      else { _s.justifySelf = (TRAlign)k; _s.justifySelfSafe = safe; _s.justifySelfSelf = isSelf; }
      return 1;
    }
  if ([p isEqualToString: @"grid-template-columns"] || [p isEqualToString: @"grid-template-rows"]
      || [p isEqualToString: @"grid-auto-columns"] || [p isEqualToString: @"grid-auto-rows"])
    {
      BOOL isAuto = [p hasPrefix: @"grid-auto"];
      NSString *val = [[v lowercaseString] isEqualToString: @"none"] ? nil : v;
      if (val && !TRGridValidateTrackList(val, isAuto)) return 0;
      if ([p isEqualToString: @"grid-template-columns"]) _gridTemplateColumns = val;
      else if ([p isEqualToString: @"grid-template-rows"]) _gridTemplateRows = val;
      else if ([p isEqualToString: @"grid-auto-columns"]) _gridAutoColumns = val;
      else _gridAutoRows = val;
      return 1;
    }
  if ([p isEqualToString: @"grid-template-areas"])
    {
      if ([[v lowercaseString] isEqualToString: @"none"]) { _gridTemplateAreas = nil; return 1; }
      NSArray *areas = TRGridParseAreas(v);
      if (areas == nil) return 0;
      _gridTemplateAreas = areas;
      return 1;
    }
  if ([p isEqualToString: @"grid-auto-flow"])
    {
      /* [row | column] || dense */
      BOOL column = NO, dense = NO, sawAxis = NO;
      for (NSString *t in [[v lowercaseString] componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
        {
          if ([t length] == 0) continue;
          if ([t isEqualToString: @"dense"] && !dense) dense = YES;
          else if (([t isEqualToString: @"row"] || [t isEqualToString: @"column"]) && !sawAxis)
            { sawAxis = YES; column = [t isEqualToString: @"column"]; }
          else return 0;
        }
      if (!sawAxis && !dense) return 0;
      _s.gridAutoFlowColumn = column;
      _s.gridAutoFlowDense = dense;
      return 1;
    }
  if ([p isEqualToString: @"grid-row-start"] || [p isEqualToString: @"grid-row-end"]
      || [p isEqualToString: @"grid-column-start"] || [p isEqualToString: @"grid-column-end"])
    {
      if (!TRGridValidateLine(v)) return 0;
      if ([p isEqualToString: @"grid-row-start"]) _gridRowStart = v;
      else if ([p isEqualToString: @"grid-row-end"]) _gridRowEnd = v;
      else if ([p isEqualToString: @"grid-column-start"]) _gridColumnStart = v;
      else _gridColumnEnd = v;
      return 1;
    }
  if ([p isEqualToString: @"grid-row"] || [p isEqualToString: @"grid-column"])
    {
      NSArray *parts = [v componentsSeparatedByString: @"/"];
      if ([parts count] > 2) return 0;
      NSString *a = [parts[0] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      NSString *b = [parts count] == 2
        ? [parts[1] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] : nil;
      if (!TRGridValidateLine(a) || (b && !TRGridValidateLine(b))) return 0;
      /* A lone area/line name means name / name (CSS); otherwise auto. */
      if (b == nil) b = TRGridIsName(a) ? a : @"auto";
      if ([p isEqualToString: @"grid-row"]) { _gridRowStart = a; _gridRowEnd = b; }
      else { _gridColumnStart = a; _gridColumnEnd = b; }
      return 1;
    }
  if ([p isEqualToString: @"grid-area"])
    {
      NSMutableArray *parts = [NSMutableArray array];
      for (NSString *x in [v componentsSeparatedByString: @"/"])
        [parts addObject: [x stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
      if ([parts count] < 1 || [parts count] > 4) return 0;
      for (NSString *x in parts) if (!TRGridValidateLine(x)) return 0;
      NSString *rs = parts[0];
      NSString *cs = [parts count] > 1 ? parts[1] : (TRGridIsName(rs) ? rs : @"auto");
      NSString *re = [parts count] > 2 ? parts[2] : (TRGridIsName(rs) ? rs : @"auto");
      NSString *ce = [parts count] > 3 ? parts[3] : (TRGridIsName(cs) ? cs : @"auto");
      _gridRowStart = rs; _gridColumnStart = cs; _gridRowEnd = re; _gridColumnEnd = ce;
      return 1;
    }
  return -1;
}

- (BOOL)_setFlexShorthand:(NSString *)v
{
  NSString *lv = [v lowercaseString];
  if ([lv isEqualToString: @"none"])
    { _s.flexGrow = 0; _s.flexShrink = 0; _s.flexBasis = TRAuto; return YES; }
  if ([lv isEqualToString: @"auto"])
    { _s.flexGrow = 1; _s.flexShrink = 1; _s.flexBasis = TRAuto; return YES; }
  if ([lv isEqualToString: @"initial"])
    { _s.flexGrow = 0; _s.flexShrink = 1; _s.flexBasis = TRAuto; return YES; }
  NSArray *t = TRTokens(v);
  if ([t count] < 1 || [t count] > 3) return NO;
  TRFloat nums[2];
  int nn = 0;
  TRValue basis = TRPercent(0);   /* omitted basis in the shorthand is 0 */
  BOOL sawBasis = NO;
  for (NSString *tok in t)
    {
      TRFloat f;
      if (nn < 2 && !sawBasis && TRParseNumber(tok, &f))
        { nums[nn++] = f; continue; }
      if (nn < 2 && sawBasis && TRParseNumber(tok, &f) && nn == 0)
        { nums[nn++] = f; continue; }
      if (!sawBasis && (TRParseLength(tok, &basis, YES, NO)
                        || [[tok lowercaseString] isEqualToString: @"content"]))
        {
          if ([[tok lowercaseString] isEqualToString: @"content"]) basis = TRAuto;
          sawBasis = YES;
          continue;
        }
      if (nn < 2 && TRParseNumber(tok, &f)) { nums[nn++] = f; continue; }
      return NO;
    }
  _s.flexGrow = nn > 0 ? nums[0] : 1;
  _s.flexShrink = nn > 1 ? nums[1] : 1;
  _s.flexBasis = basis;
  return YES;
}

/* ------------------------------------------------------------------ */
#pragma mark Typed accessors

#define VALUE_ACCESSOR(GETTER, SETTER, FIELD) \
  - (TRValue)GETTER { return [self _given: _s.FIELD]; } \
  - (void)SETTER:(TRValue)v { _s.FIELD = v; [self changed]; }
#define ACCESSOR(TYPE, GETTER, SETTER, FIELD) \
  - (TYPE)GETTER { return _s.FIELD; } \
  - (void)SETTER:(TYPE)v { _s.FIELD = v; [self changed]; }

ACCESSOR(TRDisplay, display, setDisplay, display)
ACCESSOR(TRPosition, position, setPosition, position)
ACCESSOR(TRDirection, direction, setDirection, direction)
ACCESSOR(TRFlexDirection, flexDirection, setFlexDirection, flexDirection)
ACCESSOR(TRFlexWrap, flexWrap, setFlexWrap, flexWrap)
ACCESSOR(TRAlign, justifyContent, setJustifyContent, justifyContent)
ACCESSOR(TRAlign, alignItems, setAlignItems, alignItems)
ACCESSOR(TRAlign, alignSelf, setAlignSelf, alignSelf)
ACCESSOR(TRAlign, alignContent, setAlignContent, alignContent)
ACCESSOR(TROverflow, overflow, setOverflow, overflow)
ACCESSOR(TRBoxSizing, boxSizing, setBoxSizing, boxSizing)
ACCESSOR(TRFloat, flexGrow, setFlexGrow, flexGrow)
ACCESSOR(TRFloat, flexShrink, setFlexShrink, flexShrink)
VALUE_ACCESSOR(flexBasis, setFlexBasis, flexBasis)
VALUE_ACCESSOR(width, setWidth, width)
VALUE_ACCESSOR(height, setHeight, height)
VALUE_ACCESSOR(minWidth, setMinWidth, minWidth)
VALUE_ACCESSOR(minHeight, setMinHeight, minHeight)
VALUE_ACCESSOR(maxWidth, setMaxWidth, maxWidth)
VALUE_ACCESSOR(maxHeight, setMaxHeight, maxHeight)
ACCESSOR(TRFloat, aspectRatio, setAspectRatio, aspectRatio)
ACCESSOR(NSInteger, order, setOrder, order)
#undef ACCESSOR
#undef VALUE_ACCESSOR

- (TRValue)marginForEdge:(TREdge)e { return [self _given: _s.margin[e]]; }
- (void)setMargin:(TRValue)v forEdge:(TREdge)e { _s.margin[e] = v; if (_hasLogical) _rtl->edges[0][e] = v; [self changed]; }
- (TRValue)paddingForEdge:(TREdge)e { return [self _given: _s.padding[e]]; }
- (void)setPadding:(TRValue)v forEdge:(TREdge)e { _s.padding[e] = v; if (_hasLogical) _rtl->edges[1][e] = v; [self changed]; }
- (TRValue)borderWidthForEdge:(TREdge)e { return [self _given: _s.border[e]]; }
- (void)setBorderWidth:(TRValue)v forEdge:(TREdge)e { _s.border[e] = v; if (_hasLogical) _rtl->edges[2][e] = v; [self changed]; }
- (TRValue)insetForEdge:(TREdge)e { return [self _given: _s.inset[e]]; }
- (void)setInset:(TRValue)v forEdge:(TREdge)e { _s.inset[e] = v; if (_hasLogical) _rtl->edges[3][e] = v; [self changed]; }
- (void)setMarginForAllEdges:(TRValue)v { for (int i = 0; i < 4; i++) { _s.margin[i] = v; if (_hasLogical) _rtl->edges[0][i] = v; } [self changed]; }
- (void)setPaddingForAllEdges:(TRValue)v { for (int i = 0; i < 4; i++) { _s.padding[i] = v; if (_hasLogical) _rtl->edges[1][i] = v; } [self changed]; }
- (TRValue)rowGap { return [self _given: _s.rowGap]; }
- (void)setRowGap:(TRValue)v { _s.rowGap = v; _s.rowGapSet = YES; [self changed]; }
- (TRValue)columnGap { return [self _given: _s.columnGap]; }
- (void)setColumnGap:(TRValue)v { _s.columnGap = v; _s.columnGapSet = YES; [self changed]; }
- (void)setRowAndColumnGap:(TRValue)v { _s.rowGap = _s.columnGap = v; _s.rowGapSet = _s.columnGapSet = YES; [self changed]; }
- (void)setMargin:(TRValue)v { [self setMarginForAllEdges: v]; }
- (void)setPadding:(TRValue)v { [self setPaddingForAllEdges: v]; }
- (void)setGap:(TRValue)v { [self setRowAndColumnGap: v]; }

/* ------------------------------------------------------------------ */
#pragma mark Serialisation

static NSString *TRValueString(TRValue v)
{
  switch (v.unit)
    {
      case TRUnitAuto: return @"auto";
      case TRUnitUndefined: return @"none";
      case TRUnitPercent: return [NSString stringWithFormat: @"%g%%", v.value];
      case TRUnitPoint: return [NSString stringWithFormat: @"%gpx", v.value];
      case TRUnitCalc: return [NSString stringWithFormat: @"calc(%g%% %@ %gpx)", v.pct,
                                v.value < 0 ? @"-" : @"+", fabs(v.value)];
      case TRUnitMinContent: return @"min-content";
      case TRUnitMaxContent: return @"max-content";
      case TRUnitFitContent: return @"fit-content";
      case TRUnitStretch: return @"stretch";
      case TRUnitMath: return TRMathSource((int)v.value);
    }
  return @"";
}

static NSString *TRKeywordString(const TRKeyword *table, int value)
{
  for (const TRKeyword *k = table; k->name; k++)
    if (k->value == value) return [NSString stringWithUTF8String: k->name];
  return @"?";
}

/* The keyword to write back: self-start/self-end keep their name. */
static NSString *TRSelfAlignName(const TRKeyword *table, TRAlign a, BOOL isSelf)
{
  if (isSelf && a == TRAlignStart) return @"self-start";
  if (isSelf && a == TRAlignEnd) return @"self-end";
  return TRKeywordString(table, a);
}

- (NSString *)declarationString
{
  return [self cssText];
}

- (NSString *)cssText
{
  TRStyleStorage d = TRStyleStorageInitial();
  NSMutableArray *out = [NSMutableArray array];
#define KW(NAME, TABLE, FIELD) \
  if (_s.FIELD != d.FIELD) [out addObject: [NSString stringWithFormat: @"%@: %@", NAME, TRKeywordString(TABLE, _s.FIELD)]];
#define LEN(NAME, FIELD) \
  if (!TRValueEqual(_s.FIELD, d.FIELD)) [out addObject: [NSString stringWithFormat: @"%@: %@", NAME, TRValueString(_s.FIELD)]];
  KW(@"display", kDisplay, display)
  KW(@"position", kPosition, position)
  KW(@"direction", kDirection, direction)
  KW(@"flex-direction", kFlexDirection, flexDirection)
  KW(@"flex-wrap", kFlexWrap, flexWrap)
  if (_s.justifyContent != d.justifyContent || _s.justifyContentSafe)
    [out addObject: [NSString stringWithFormat: @"justify-content: %@%@", _s.justifyContentSafe ? @"safe " : @"",
                     TRKeywordString(kJustify, _s.justifyContent)]];
  if (_s.alignItems != d.alignItems || _s.alignItemsSafe || _s.alignItemsSelf)
    [out addObject: [NSString stringWithFormat: @"align-items: %@%@", _s.alignItemsSafe ? @"safe " : @"", TRSelfAlignName(kAlign, _s.alignItems, _s.alignItemsSelf)]];
  if (_s.alignSelf != d.alignSelf || _s.alignSelfSafe || _s.alignSelfSelf)
    [out addObject: [NSString stringWithFormat: @"align-self: %@%@", _s.alignSelfSafe ? @"safe " : @"", TRSelfAlignName(kAlign, _s.alignSelf, _s.alignSelfSelf)]];
  if (_s.alignContent != d.alignContent || _s.alignContentSafe)
    [out addObject: [NSString stringWithFormat: @"align-content: %@%@", _s.alignContentSafe ? @"safe " : @"",
                     TRKeywordString(kAlign, _s.alignContent)]];
  KW(@"overflow", kOverflow, overflow)
  KW(@"box-sizing", kBoxSizing, boxSizing)
  if (_s.flexGrow != d.flexGrow) [out addObject: [NSString stringWithFormat: @"flex-grow: %g", _s.flexGrow]];
  if (_s.flexShrink != d.flexShrink) [out addObject: [NSString stringWithFormat: @"flex-shrink: %g", _s.flexShrink]];
  LEN(@"flex-basis", flexBasis)
  LEN(@"width", width)
  LEN(@"height", height)
  LEN(@"min-width", minWidth)
  LEN(@"min-height", minHeight)
  LEN(@"max-width", maxWidth)
  LEN(@"max-height", maxHeight)
  if (TRIsDefined(_s.aspectRatio)) [out addObject: [NSString stringWithFormat: @"aspect-ratio: %@%g", _s.aspectRatioAuto ? @"auto " : @"", _s.aspectRatio]];
  static NSString *edges[4] = { @"left", @"top", @"right", @"bottom" };
  static NSString *starts[4] = { @"margin-inline-start", @"padding-inline-start",
    @"border-inline-start-width", @"inset-inline-start" };
  static NSString *ends[4] = { @"margin-inline-end", @"padding-inline-end",
    @"border-inline-end-width", @"inset-inline-end" };
  static NSString *fmt[4] = { @"margin-%@", @"padding-%@", @"border-%@-width", @"%@" };
  TRValue ltr[4][4], init[4][4];
  TRGetEdges(&_s, ltr);
  TRGetEdges(&d, init);
  for (int k = 0; k < 4; k++)
    {
      /* Sides that swap with the direction were set as logical sides and
         are written back as such, so the string reads the same in rtl. A
         mix of logical and physical sides that no single list of
         declarations can say is written as mapped for ltr. */
      const TRValue *rtl = _hasLogical ? _rtl->edges[k] : NULL;
      BOOL logical = rtl != NULL
        && !(TRValueEqual(ltr[k][TREdgeLeft], rtl[TREdgeLeft]) && TRValueEqual(ltr[k][TREdgeRight], rtl[TREdgeRight]))
        && TRValueEqual(ltr[k][TREdgeLeft], rtl[TREdgeRight]) && TRValueEqual(ltr[k][TREdgeRight], rtl[TREdgeLeft]);
      for (int i = 0; i < 4; i++)
        {
          if (TRValueEqual(ltr[k][i], init[k][i])) continue;
          NSString *name = [NSString stringWithFormat: fmt[k], edges[i]];
          if (logical && i == TREdgeLeft) name = starts[k];
          else if (logical && i == TREdgeRight) name = ends[k];
          [out addObject: [NSString stringWithFormat: @"%@: %@", name, TRValueString(ltr[k][i])]];
        }
    }
  LEN(@"row-gap", rowGap)
  LEN(@"column-gap", columnGap)
  if (_s.order != 0) [out addObject: [NSString stringWithFormat: @"order: %ld", (long)_s.order]];
  if (_s.justifyItems != d.justifyItems || _s.justifyItemsSafe || _s.justifyItemsSelf)
    [out addObject: [NSString stringWithFormat: @"justify-items: %@%@", _s.justifyItemsSafe ? @"safe " : @"", TRSelfAlignName(kJustify, _s.justifyItems, _s.justifyItemsSelf)]];
  if (_s.justifySelf != d.justifySelf || _s.justifySelfSafe || _s.justifySelfSelf)
    [out addObject: [NSString stringWithFormat: @"justify-self: %@%@", _s.justifySelfSafe ? @"safe " : @"", TRSelfAlignName(kJustify, _s.justifySelf, _s.justifySelfSelf)]];
  if (_s.gridAutoFlowColumn || _s.gridAutoFlowDense)
    [out addObject: [NSString stringWithFormat: @"grid-auto-flow: %@%@",
                     _s.gridAutoFlowColumn ? @"column" : @"row", _s.gridAutoFlowDense ? @" dense" : @""]];
  if (_gridTemplateColumns) [out addObject: [@"grid-template-columns: " stringByAppendingString: _gridTemplateColumns]];
  if (_gridTemplateRows) [out addObject: [@"grid-template-rows: " stringByAppendingString: _gridTemplateRows]];
  if (_gridAutoColumns) [out addObject: [@"grid-auto-columns: " stringByAppendingString: _gridAutoColumns]];
  if (_gridAutoRows) [out addObject: [@"grid-auto-rows: " stringByAppendingString: _gridAutoRows]];
  if (_gridTemplateAreas)
    {
      NSMutableArray *rows = [NSMutableArray array];
      for (NSArray *r in _gridTemplateAreas)
        [rows addObject: [NSString stringWithFormat: @"\"%@\"", [r componentsJoinedByString: @" "]]];
      [out addObject: [@"grid-template-areas: " stringByAppendingString: [rows componentsJoinedByString: @" "]]];
    }
  if (_gridRowStart || _gridRowEnd)
    [out addObject: [NSString stringWithFormat: @"grid-row: %@ / %@", _gridRowStart ?: @"auto", _gridRowEnd ?: @"auto"]];
  if (_gridColumnStart || _gridColumnEnd)
    [out addObject: [NSString stringWithFormat: @"grid-column: %@ / %@", _gridColumnStart ?: @"auto", _gridColumnEnd ?: @"auto"]];
#undef KW
#undef LEN
  for (NSString *k in [[_anchor allKeys] sortedArrayUsingSelector: @selector(compare:)])
    [out addObject: [NSString stringWithFormat: @"%@: %@", k, _anchor[k]]];
  /* The all-sides shorthands first: read back, each clears its per-side
     (per-corner) longhands, which sort before it ("border-bottom-..."). */
  NSArray *firsts = @[ @"border-color", @"border-style", @"border-radius" ];
  for (NSString *k in firsts)
    if (_other[k]) [out addObject: [NSString stringWithFormat: @"%@: %@", k, _other[k]]];
  for (NSString *k in [[_other allKeys] sortedArrayUsingSelector: @selector(compare:)])
    if (![firsts containsObject: k])
      [out addObject: [NSString stringWithFormat: @"%@: %@", k, _other[k]]];
  return [out componentsJoinedByString: @"; "];
}

- (NSString *)description
{
  return [NSString stringWithFormat: @"<TRStyle %@>", [self cssText]];
}

@end
