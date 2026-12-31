/* TRMotion.m - CSS transition: declarations and timing.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMotion.h"
#include <math.h>
#include <dispatch/dispatch.h>

BOOL gTRTransitionsSeen = NO;

@implementation TRTransitionItem
@end

/* ---- Timing ---- */

static double TRBezierAxis(double a, double b, double s)
{
  double r = 1 - s;
  return 3 * r * r * s * a + 3 * r * s * s * b + s * s * s;
}

double TRTimingAt(TRTiming f, double t)
{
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
      @"border-bottom-left-radius", @"border", @"border-left", @"border-top", @"border-right", @"border-bottom", nil];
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
