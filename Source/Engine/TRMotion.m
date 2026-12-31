/* TRMotion.m - CSS transition: declarations and timing.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMotion.h"
#import "TRStyle.h"
#include <math.h>
#include <dispatch/dispatch.h>

BOOL gTRTransitionsSeen = NO;
BOOL gTRNamesSeen = NO;

@implementation TRTransitionItem
@end

/* ---- Timing ---- */

static double TRBezierAxis(double a, double b, double s)
{
  double r = 1 - s;
  return 3 * r * r * s * a + 3 * r * s * s * b + s * s * s;
}

/* ---- Springs ----
   A mass on a damped spring, let go at 0 and drawn to 1: with a damping
   ratio z = 1 - bounce, x'' = w^2 (1 - x) - 2 z w x'. The time is when it's
   over: z w is such that a ten-thousandth of the way is left by then (a
   thousandth with no bounce, which comes in slower), and that is given
   out along the way, so it ends at 1. */
#define TR_SPRING_DECAY 9.2335

/* The way and the push at t, before what's left is given out. */
static void TRSpring(double bounce, double t, double *way, double *push)
{
  double z = 1 - bounce, w = TR_SPRING_DECAY / z, fade = exp(-TR_SPRING_DECAY * t);
  if (z > 0.9999)
    {
      *push = t * fade;
      *way = 1 - fade * (1 + w * t);
      return;
    }
  double wd = w * sqrt(1 - z * z);
  *push = fade * sin(wd * t) / wd;
  *way = 1 - fade * (cos(wd * t) + z * w / wd * sin(wd * t));
}

static double TRSpringAt(TRTiming f, double t, BOOL push)
{
  if (!(t > 0) || t >= 1) return push || !(t > 0) ? 0 : 1;
  double way, speed, endWay, endSpeed;
  TRSpring(f.bounce, t, &way, &speed);
  TRSpring(f.bounce, 1, &endWay, &endSpeed);
  double late = t * t * t * t;
  return push ? speed - endSpeed * late : way + (1 - endWay) * late;
}

double TRTimingPush(TRTiming f, double t) { return f.spring != 0 ? TRSpringAt(f, t, YES) : 0; }

double TRTimingAt(TRTiming f, double t)
{
  if (f.spring != 0) return TRSpringAt(f, t, NO);
  if (!(t > 0)) return 0;
  if (t >= 1) return 1;
  if (f.x1 == f.y1 && f.x2 == f.y2) return t;
  /* x grows with s (x1 and x2 are within 0 to 1), so halving finds it. */
  double lo = 0, hi = 1, s = t;
  for (int i = 0; i < 40; i++)
    {
      double x = TRBezierAxis(f.x1, f.x2, s);
      if (fabs(x - t) < 1e-7) break;
      if (x < t) lo = s; else hi = s;
      s = (lo + hi) / 2;
    }
  return TRBezierAxis(f.y1, f.y2, s);
}

static NSString *TRTrim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* A whole number of characters read as a number, nothing left over. */
static BOOL TRNumberIn(NSString *s, double *out)
{
  s = TRTrim(s);
  if ([s length] == 0) return NO;
  const char *c = [s UTF8String];
  char *end = NULL;
  double d = strtod(c, &end);
  if (end == c || *end != 0 || !isfinite(d)) return NO;
  *out = d;
  return YES;
}

BOOL TRTimingFromString(NSString *s, TRTiming *out)
{
  s = [TRTrim(s) lowercaseString];
  static const struct { __unsafe_unretained NSString *name; TRTiming f; } named[] = {
    { @"linear", { 0, 0, 1, 1 } }, { @"ease", { 0.25, 0.1, 0.25, 1 } }, { @"ease-in", { 0.42, 0, 1, 1 } },
    { @"ease-out", { 0, 0, 0.58, 1 } }, { @"ease-in-out", { 0.42, 0, 0.58, 1 } } };
  for (int i = 0; i < 5; i++)
    if ([s isEqualToString: named[i].name]) { if (out) *out = named[i].f; return YES; }
  if ([s isEqualToString: @"-tr-spring"] || ([s hasPrefix: @"-tr-spring("] && [s hasSuffix: @")"]))
    {
      double b = 0;
      if ([s length] > 10 && (!TRNumberIn([s substringWithRange: NSMakeRange(11, [s length] - 12)], &b) || b < 0 || b >= 1)) return NO;
      if (out) *out = (TRTiming){ 0, 0, 0, 0, 1, b };
      return YES;
    }
  if (![s hasPrefix: @"cubic-bezier("] || ![s hasSuffix: @")"]) return NO;
  NSArray *p = [[s substringWithRange: NSMakeRange(13, [s length] - 14)] componentsSeparatedByString: @","];
  double v[4];
  if ([p count] != 4) return NO;
  for (int i = 0; i < 4; i++) if (!TRNumberIn(p[i], &v[i])) return NO;
  if (v[0] < 0 || v[0] > 1 || v[2] < 0 || v[2] > 1) return NO;
  if (out) *out = (TRTiming){ v[0], v[1], v[2], v[3] };
  return YES;
}

static BOOL TRTimeFromString(NSString *s, double *out)
{
  s = [TRTrim(s) lowercaseString];
  double d = 0, unit = 1;
  if ([s hasSuffix: @"ms"]) { s = [s substringToIndex: [s length] - 2]; unit = 0.001; }
  else if ([s hasSuffix: @"s"]) s = [s substringToIndex: [s length] - 1];
  else return NO;
  if ([s length] == 0 || [[NSCharacterSet whitespaceCharacterSet] characterIsMember: [s characterAtIndex: [s length] - 1]]) return NO;
  if (!TRNumberIn(s, &d)) return NO;
  *out = d * unit;
  return YES;
}

/* ---- Lists ---- */

/* Splits at a separator outside parentheses. */
static NSArray<NSString *> *TRSplitOutside(NSString *s, BOOL spaces)
{
  NSMutableArray *out = [NSMutableArray array];
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSUInteger n = [s length], from = 0;
  int depth = 0;
  for (NSUInteger i = 0; i <= n; i++)
    {
      unichar c = i < n ? [s characterAtIndex: i] : 0;
      if (c == '(') depth++;
      else if (c == ')') depth--;
      BOOL cut = i == n || (depth == 0 && (spaces ? [ws characterIsMember: c] : c == ','));
      if (!cut) continue;
      NSString *piece = TRTrim([s substringWithRange: NSMakeRange(from, i - from)]);
      if ([piece length] || !spaces) [out addObject: piece];
      from = i + 1;
    }
  return out;
}

static BOOL TRIsPropertyName(NSString *s)
{
  static NSCharacterSet *other;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    other = [[NSCharacterSet characterSetWithCharactersInString: @"abcdefghijklmnopqrstuvwxyz0123456789-_"] invertedSet];
  });
  if ([s length] == 0 || [s rangeOfCharacterFromSet: other].location != NSNotFound) return NO;
  unichar c = [s characterAtIndex: 0];
  return !(c >= '0' && c <= '9');
}

NSDictionary *TRTransitionLonghands(NSString *value)
{
  NSMutableArray *props = [NSMutableArray array], *times = [NSMutableArray array],
    *curves = [NSMutableArray array], *delays = [NSMutableArray array];
  NSArray *entries = TRSplitOutside([value lowercaseString], NO);
  for (NSString *entry in entries)
    {
      NSString *prop = nil, *time = nil, *delay = nil, *curve = nil;
      double d;
      for (NSString *w in TRSplitOutside(entry, YES))
        {
          if (TRTimeFromString(w, &d))
            {
              if (time == nil) { if (d < 0) return nil; time = w; }
              else if (delay == nil) delay = w;
              else return nil;
            }
          else if (curve == nil && TRTimingFromString(w, NULL)) curve = w;
          else if (prop == nil && TRIsPropertyName(w)) prop = w;
          else return nil;
        }
      if (prop == nil && time == nil && curve == nil) return nil;
      if ([prop isEqualToString: @"none"] && [entries count] > 1) return nil;
      [props addObject: prop ?: @"all"];
      [times addObject: time ?: @"0s"];
      [curves addObject: curve ?: @"ease"];
      [delays addObject: delay ?: @"0s"];
    }
  return @{ @"transition-property": [props componentsJoinedByString: @", "],
            @"transition-duration": [times componentsJoinedByString: @", "],
            @"transition-timing-function": [curves componentsJoinedByString: @", "],
            @"transition-delay": [delays componentsJoinedByString: @", "] };
}

BOOL TRTransitionValueIsValid(NSString *longhand, NSString *value)
{
  NSArray *list = TRSplitOutside([value lowercaseString], NO);
  double d = 0;
  for (NSString *v in list)
    {
      if ([longhand isEqualToString: @"transition-property"])
        { if (!TRIsPropertyName(v) || ([v isEqualToString: @"none"] && [list count] > 1)) return NO; }
      else if ([longhand isEqualToString: @"transition-timing-function"])
        { if (!TRTimingFromString(v, NULL)) return NO; }
      else if (!TRTimeFromString(v, &d) || (d < 0 && [longhand isEqualToString: @"transition-duration"])) return NO;
    }
  return [list count] > 0;
}

NSArray *TRTransitionItems(NSDictionary *decls)
{
  NSString *time = decls[@"transition-duration"], *delay = decls[@"transition-delay"];
  if (time == nil && delay == nil) return nil;
  NSString *prop = decls[@"transition-property"] ?: @"all", *curve = decls[@"transition-timing-function"] ?: @"ease";
  static NSMutableDictionary *cache;   /* main thread, as every box */
  if (cache == nil) cache = [NSMutableDictionary dictionary];
  NSString *key = [NSString stringWithFormat: @"%@|%@|%@|%@", prop, time, delay, curve];
  NSArray *was = cache[key];
  if (was) return [was count] ? was : nil;
  NSArray *times = TRSplitOutside([time ?: @"0s" lowercaseString], NO), *delays = TRSplitOutside([delay ?: @"0s" lowercaseString], NO),
    *curves = TRSplitOutside([curve lowercaseString], NO);
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i = 0;
  for (NSString *p in TRSplitOutside([prop lowercaseString], NO))
    {
      TRTransitionItem *it = [TRTransitionItem new];
      it->property = p;
      /* A shorter list starts over. */
      TRTimeFromString(times[i % [times count]], &it->duration);
      TRTimeFromString(delays[i % [delays count]], &it->delay);
      TRTimingFromString(curves[i % [curves count]], &it->timing);
      i++;
      if (![p isEqualToString: @"none"]) [out addObject: it];
    }
  if ([cache count] < 512) cache[key] = out;
  return [out count] ? out : nil;
}

/* Whether a name in transition-property covers a longhand. */
static BOOL TRCovers(NSString *name, NSString *property)
{
  if ([name isEqualToString: property] || [name isEqualToString: @"all"]) return YES;
  if ([name isEqualToString: @"background"]) return [property isEqualToString: @"background-color"];
  if ([name isEqualToString: @"outline"]) return [property isEqualToString: @"outline-color"];
  if ([name isEqualToString: @"gap"]) return [property isEqualToString: @"row-gap"] || [property isEqualToString: @"column-gap"];
  if ([name isEqualToString: @"inset"])
    return [@[ @"left", @"top", @"right", @"bottom" ] containsObject: property] || [property hasPrefix: @"inset-"];
  if ([name isEqualToString: @"border-color"] || [name isEqualToString: @"border-width"] || [name isEqualToString: @"border-radius"])
    return [property hasPrefix: @"border-"] && [property hasSuffix: [name substringFromIndex: 6]];
  if ([name isEqualToString: @"border"])
    return [property hasPrefix: @"border-"] && ([property hasSuffix: @"-color"] || [property hasSuffix: @"-width"]);
  if ([@[ @"border-left", @"border-top", @"border-right", @"border-bottom", @"margin", @"padding", @"flex" ] containsObject: name])
    return [property hasPrefix: [name stringByAppendingString: @"-"]] && ![property hasSuffix: @"-radius"]
      && ![property isEqualToString: @"flex-direction"] && ![property isEqualToString: @"flex-wrap"];
  return NO;
}

BOOL TRTransitionIsNone(NSDictionary *decls)
{
  return [[decls[@"transition-property"] lowercaseString] isEqualToString: @"none"];
}

NSArray *TRTransitionItemsOver(NSDictionary *decls, TRTransitionItem *given)
{
  NSArray *own = TRTransitionItems(decls);
  if (given == nil) return own;
  if (TRTransitionIsNone(decls)) return nil;
  return own ? [@[ given ] arrayByAddingObjectsFromArray: own] : @[ given ];
}

TRTransitionItem *TRTransitionFromTiming(NSString *timing)
{
  NSDictionary *l = [timing length] ? TRTransitionLonghands(timing) : nil;
  if (l == nil || ![l[@"transition-property"] isEqualToString: @"all"]) return nil;
  NSArray *items = TRTransitionItems(l);
  return [items count] == 1 ? items[0] : nil;
}

BOOL TRContentTransition(NSString *css, TRTransitionItem **out)
{
  if (out) *out = nil;
  NSString *s = [[css lowercaseString] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if (s == nil || [s isEqualToString: @"none"]) return s != nil;
  if (![s hasPrefix: @"numeric"]) return NO;
  NSString *rest = [[s substringFromIndex: 7] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([rest length] && ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [s characterAtIndex: 7]]) return NO;
  double d;
  NSString *curve = @" ease-out";
  for (NSString *w in TRSplitOutside(rest, YES)) if (TRTimingFromString(w, NULL)) curve = @"";
  BOOL timed = NO;
  for (NSString *w in TRSplitOutside(rest, YES)) if (TRTimeFromString(w, &d)) timed = YES;
  TRTransitionItem *it = TRTransitionFromTiming([NSString stringWithFormat: @"%@ %@%@", timed ? @"" : @"250ms", rest, curve]);
  if (it == nil) return NO;
  if (out) *out = it;
  return YES;
}

TRTransitionItem *TRTransitionFor(NSArray *items, NSString *property)
{
  for (TRTransitionItem *it in [items reverseObjectEnumerator])
    if (TRCovers(it->property, property)) return it;
  return nil;
}

TRMotionKind TRMotionKindOf(NSString *p)
{
  static NSSet *paint, *layout;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    paint = [NSSet setWithObjects: @"background", @"background-color", @"color", @"opacity", @"outline", @"outline-color",
      @"border-color", @"border-left-color", @"border-top-color", @"border-right-color", @"border-bottom-color",
      @"border-radius", @"border-top-left-radius", @"border-top-right-radius", @"border-bottom-right-radius",
      @"border-bottom-left-radius", @"border", @"border-left", @"border-top", @"border-right", @"border-bottom", @"transform", nil];
    layout = [NSSet setWithObjects: @"width", @"height", @"min-width", @"min-height", @"max-width", @"max-height",
      @"inline-size", @"block-size", @"min-inline-size", @"min-block-size", @"max-inline-size", @"max-block-size",
      @"flex", @"flex-basis", @"flex-grow", @"flex-shrink", @"gap", @"row-gap", @"column-gap", @"inset", @"left", @"top",
      @"right", @"bottom", @"margin", @"padding", @"border-width", @"aspect-ratio",
      @"grid-template-columns", @"grid-template-rows", nil];
  });
  if ([paint containsObject: p]) return TRMotionPaint;
  if ([layout containsObject: p] || [p hasPrefix: @"margin-"] || [p hasPrefix: @"padding-"] || [p hasPrefix: @"inset-"]
      || ([p hasPrefix: @"border-"] && [p hasSuffix: @"-width"])) return TRMotionLayout;
  return TRMotionNone;
}

/* ---- animation and @keyframes ---- */

@implementation TRKeyframe
@end
@implementation TRAnimationItem
@end

NSString *const TRKeyframesProperty = @"-trellis-keyframes";

/* Private characters between the parts, so that what splits declarations
   at ; and : leaves the text whole. */
static NSString *const kAnim = @"\uE000", *const kStep = @"\uE001", *const kPart = @"\uE002", *const kSemi = @"\uE003";

NSString *TRKeyframesText(NSString *name, NSArray<NSArray *> *steps)
{
  NSMutableString *t = [NSMutableString stringWithString: name];
  for (NSArray *s in steps)
    [t appendFormat: @"%@%@%@%@", kStep, s[0], kPart, [s[1] stringByReplacingOccurrencesOfString: @";" withString: kSemi]];
  return t;
}

NSString *TRKeyframesJoin(NSArray<NSString *> *texts) { return [texts componentsJoinedByString: kAnim]; }

NSDictionary *TRMotionDeclarations(NSString *text)
{
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  for (NSString *decl in [text componentsSeparatedByString: @";"])
    {
      NSRange colon = [decl rangeOfString: @":"];
      if (colon.location != NSNotFound)
        out[[TRTrim([decl substringToIndex: colon.location]) lowercaseString]] = TRTrim([decl substringFromIndex: NSMaxRange(colon)]);
    }
  return out;
}

NSArray<TRKeyframe *> *TRKeyframesNamed(NSString *name, NSString *text)
{
  for (NSString *a in [text componentsSeparatedByString: kAnim])
    {
      NSArray *steps = [a componentsSeparatedByString: kStep];
      if (![steps[0] isEqualToString: name]) continue;
      NSMutableArray *out = [NSMutableArray array];
      for (NSUInteger i = 1; i < [steps count]; i++)
        {
          NSArray *p = [steps[i] componentsSeparatedByString: kPart];
          if ([p count] != 2) continue;
          TRKeyframe *k = [TRKeyframe new];
          k->at = [p[0] doubleValue];
          TRStyle *st = [TRStyle new];
          NSString *said = [p[1] stringByReplacingOccurrencesOfString: kSemi withString: @";"];
          [st applyDeclarations: said error: NULL];
          k->names = [TRMotionDeclarations(said) allKeys];
          k->declarations = st.otherDeclarations;
          k->timed = k->declarations[@"animation-timing-function"] != nil
            && TRTimingFromString(k->declarations[@"animation-timing-function"], &k->timing);
          /* In order of their percentages, equal ones as written. */
          NSUInteger j = [out count];
          while (j > 0 && ((TRKeyframe *)out[j - 1])->at > k->at) j--;
          [out insertObject: k atIndex: j];
        }
      return out;
    }
  return nil;
}

/* animation's longhands, and their values when it doesn't say. */
static NSArray *TRAnimationKeys(void)
{
  return @[ @"animation-name", @"animation-duration", @"animation-timing-function", @"animation-delay",
            @"animation-iteration-count", @"animation-direction", @"animation-fill-mode", @"animation-play-state" ];
}
static NSArray *TRAnimationInitials(void) { return @[ @"none", @"0s", @"ease", @"0s", @"1", @"normal", @"none", @"running" ]; }

static BOOL TRIsAnimationName(NSString *s)
{
  static NSCharacterSet *other;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSMutableCharacterSet *m = [NSMutableCharacterSet alphanumericCharacterSet];
    [m addCharactersInString: @"-_"];
    other = [m invertedSet];
  });
  if ([s length] == 0 || [s rangeOfCharacterFromSet: other].location != NSNotFound) return NO;
  unichar c = [s characterAtIndex: 0];
  return !(c >= '0' && c <= '9');
}

static BOOL TRCountFromString(NSString *s, double *out)
{
  if ([[TRTrim(s) lowercaseString] isEqualToString: @"infinite"]) { *out = INFINITY; return YES; }
  return TRNumberIn(s, out) && *out >= 0;
}

static NSArray *TRDirections(void) { return @[ @"normal", @"reverse", @"alternate", @"alternate-reverse" ]; }
static NSArray *TRFills(void) { return @[ @"none", @"forwards", @"backwards", @"both" ]; }

NSDictionary *TRAnimationLonghands(NSString *value)
{
  NSArray *keys = TRAnimationKeys(), *initial = TRAnimationInitials();
  NSMutableArray *lists = [NSMutableArray array];
  for (NSUInteger i = 0; i < [keys count]; i++) [lists addObject: [NSMutableArray array]];
  for (NSString *entry in TRSplitOutside(value, NO))
    {
      NSMutableDictionary *got = [NSMutableDictionary dictionary];
      double d;
      for (NSString *word in TRSplitOutside(entry, YES))
        {
          NSString *w = [word lowercaseString];
          if (TRTimeFromString(w, &d))
            {
              if (got[@1] == nil) { if (d < 0) return nil; got[@1] = w; }
              else if (got[@3] == nil) got[@3] = w;
              else return nil;
            }
          else if (got[@2] == nil && TRTimingFromString(w, NULL)) got[@2] = w;
          else if (got[@4] == nil && TRCountFromString(w, &d)) got[@4] = w;
          else if (got[@5] == nil && [TRDirections() containsObject: w]) got[@5] = w;
          else if (got[@6] == nil && [TRFills() containsObject: w]) got[@6] = w;
          else if (got[@7] == nil && [@[ @"running", @"paused" ] containsObject: w]) got[@7] = w;
          else if (got[@0] == nil && TRIsAnimationName(word)) got[@0] = word;
          else return nil;
        }
      if ([got count] == 0) return nil;
      for (NSUInteger i = 0; i < [keys count]; i++) [lists[i] addObject: got[@(i)] ?: initial[i]];
    }
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  for (NSUInteger i = 0; i < [keys count]; i++)
    out[keys[i]] = [lists[i] componentsJoinedByString: @", "];
  return out;
}

BOOL TRAnimationValueIsValid(NSString *longhand, NSString *value)
{
  NSString *k = [longhand substringFromIndex: 10];
  NSArray *list = TRSplitOutside(value, NO);
  double d = 0;
  for (NSString *word in list)
    {
      NSString *v = [word lowercaseString];
      BOOL ok = [k isEqualToString: @"name"] ? TRIsAnimationName(word)
        : [k isEqualToString: @"duration"] ? TRTimeFromString(v, &d) && d >= 0
        : [k isEqualToString: @"delay"] ? TRTimeFromString(v, &d)
        : [k isEqualToString: @"timing-function"] ? TRTimingFromString(v, NULL)
        : [k isEqualToString: @"iteration-count"] ? TRCountFromString(v, &d)
        : [k isEqualToString: @"direction"] ? [TRDirections() containsObject: v]
        : [k isEqualToString: @"fill-mode"] ? [TRFills() containsObject: v]
        : [k isEqualToString: @"play-state"] && [@[ @"running", @"paused" ] containsObject: v];
      if (!ok) return NO;
    }
  return [list count] > 0;
}

NSArray *TRAnimationNames(NSDictionary *d)
{
  NSString *names = d[@"animation-name"] ?: (d[@"animation"] ? TRAnimationLonghands(d[@"animation"])[@"animation-name"] : nil);
  if (names == nil) return @[];
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *n in TRSplitOutside(names, NO)) if (![[n lowercaseString] isEqualToString: @"none"]) [out addObject: n];
  return out;
}

NSArray *TRAnimationItems(NSDictionary *decls)
{
  NSString *names = decls[@"animation-name"], *frames = decls[TRKeyframesProperty];
  if (names == nil || frames == nil) return nil;
  static NSMutableDictionary *cache;   /* main thread, as every box */
  if (cache == nil) cache = [NSMutableDictionary dictionary];
  NSArray *keys = TRAnimationKeys(), *initial = TRAnimationInitials();
  NSMutableArray *values = [NSMutableArray array];
  for (NSUInteger i = 1; i < [keys count]; i++) [values addObject: decls[keys[i]] ?: initial[i]];
  NSString *key = [[@[ names, frames ] arrayByAddingObjectsFromArray: values] componentsJoinedByString: @"|"];
  NSArray *was = cache[key];
  if (was) return [was count] ? was : nil;
  NSMutableArray *lists = [NSMutableArray array];
  for (NSString *v in values) [lists addObject: TRSplitOutside([v lowercaseString], NO)];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i = 0;
  for (NSString *n in TRSplitOutside(names, NO))
    {
      NSString *w[7];
      for (int k = 0; k < 7; k++) w[k] = lists[k][i % [lists[k] count]];
      i++;
      TRAnimationItem *it = [TRAnimationItem new];
      it->name = n;
      it->frames = TRKeyframesNamed(n, frames);
      if ([it->frames count] == 0) continue;
      TRTimeFromString(w[0], &it->duration);
      TRTimingFromString(w[1], &it->timing);
      TRTimeFromString(w[2], &it->delay);
      TRCountFromString(w[3], &it->count);
      it->reversed = [w[4] isEqualToString: @"reverse"] || [w[4] isEqualToString: @"alternate-reverse"];
      it->alternates = [w[4] hasPrefix: @"alternate"];
      it->holdsBefore = [w[5] isEqualToString: @"backwards"] || [w[5] isEqualToString: @"both"];
      it->holdsAfter = [w[5] isEqualToString: @"forwards"] || [w[5] isEqualToString: @"both"];
      it->paused = [w[6] isEqualToString: @"paused"];
      [out addObject: it];
    }
  if ([cache count] < 512) cache[key] = out;
  return [out count] ? out : nil;
}

BOOL TRTransitionNameIsValid(NSString *value) { return TRIsAnimationName(TRTrim(value)); }
