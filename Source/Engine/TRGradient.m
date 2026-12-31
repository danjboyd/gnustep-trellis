/* TRGradient.m - see TRGradient.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRGradient.h"
#include <math.h>
#include <stdlib.h>

static NSString *TRTrim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* What's inside "name(...)", or nil. */
static NSString *TRInside(NSString *css, NSString *name)
{
  NSString *t = TRTrim(css ?: @"");
  if (![[t lowercaseString] hasPrefix: [name stringByAppendingString: @"("]] || ![t hasSuffix: @")"]) return nil;
  return [t substringWithRange: NSMakeRange([name length] + 1, [t length] - [name length] - 2)];
}

BOOL TRIsGradient(NSString *css) { return css != nil && [[TRTrim(css) lowercaseString] hasPrefix: @"linear-gradient("]; }

NSArray *TRMaterialNames(void) { return @[ @"window", @"content", @"sidebar", @"inspector", @"header", @"card", @"popover" ]; }

NSString *TRMaterialIn(NSString *css)
{
  NSString *in = css ? TRInside(css, @"-tr-material") : nil;
  return in ? [TRTrim(in) lowercaseString] : nil;
}

/* At the separator, outside brackets; empty pieces kept for commas. */
static NSArray<NSString *> *TRPieces(NSString *s, BOOL commas)
{
  NSMutableArray *out = [NSMutableArray array];
  int depth = 0;
  NSUInteger start = 0, n = [s length];
  for (NSUInteger i = 0; i <= n; i++)
    {
      unichar c = i < n ? [s characterAtIndex: i] : 0;
      if (c == '(') depth++;
      if (c == ')') depth--;
      BOOL cut = i == n || (depth == 0 && (commas ? c == ',' : [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: c]));
      if (!cut) continue;
      NSString *p = TRTrim([s substringWithRange: NSMakeRange(start, i - start)]);
      if (commas || [p length]) [out addObject: p];
      start = i + 1;
    }
  return out;
}

/* A number with its unit; NO when it isn't one. */
static BOOL TRNumber(NSString *s, double *v, NSString **unit)
{
  const char *c = [s UTF8String];
  char *end = NULL;
  if (!(*c == '-' || *c == '+' || *c == '.' || (*c >= '0' && *c <= '9'))) return NO;
  *v = strtod(c, &end);
  if (end == c || !isfinite(*v)) return NO;
  *unit = [[NSString stringWithUTF8String: end] lowercaseString];
  return YES;
}

typedef struct { double at; BOOL has, points; } TRStopPlace;

@implementation TRGradient
{
  double _angle;       /* radians, clockwise from up */
  int _sideX, _sideY;  /* "to right top": 1, -1 (y down); 0, 0: the angle */
  NSArray *_colours;
  TRStopPlace *_places;
}
@synthesize colours = _colours;

- (void)dealloc { free(_places); }

+ (instancetype)gradientWithCSS:(NSString *)css why:(NSString **)why
{
  __autoreleasing NSString *none = nil;
  if (why == NULL) why = &none;
  *why = nil;
  NSString *in = TRInside(css, @"linear-gradient");
  if (in == nil) { *why = @"not a linear-gradient(...)"; return nil; }
  NSMutableArray *parts = [TRPieces(in, YES) mutableCopy];
  TRGradient *g = [TRGradient new];
  g->_angle = M_PI;
  NSString *first = [parts[0] lowercaseString], *unit = nil;
  double v = 0;
  if ([first hasPrefix: @"to "])
    {
      for (NSString *w in TRPieces([first substringFromIndex: 3], NO))
        {
          int x = [w isEqualToString: @"right"] ? 1 : [w isEqualToString: @"left"] ? -1 : 0;
          int y = [w isEqualToString: @"bottom"] ? 1 : [w isEqualToString: @"top"] ? -1 : 0;
          if ((x == 0 && y == 0) || (x && g->_sideX) || (y && g->_sideY))
            {
              *why = [NSString stringWithFormat: @"\"%@\" isn't a direction: to top, right, bottom, left, or two of them", first];
              return nil;
            }
          if (x) g->_sideX = x;
          if (y) g->_sideY = y;
        }
      [parts removeObjectAtIndex: 0];
    }
  else if (TRNumber(first, &v, &unit))
    {
      NSDictionary *turns = @{ @"deg": @(M_PI / 180), @"rad": @1, @"turn": @(2 * M_PI), @"grad": @(M_PI / 200), @"": @0 };
      if (turns[unit] == nil || ([unit length] == 0 && v != 0))
        {
          *why = [NSString stringWithFormat: @"\"%@\" isn't an angle, such as 90deg", first];
          return nil;
        }
      g->_angle = v * [turns[unit] doubleValue];
      [parts removeObjectAtIndex: 0];
    }
  NSMutableArray *colours = [NSMutableArray array];
  g->_places = calloc(2 * [parts count] + 1, sizeof(TRStopPlace));
  for (NSString *p in parts)
    {
      NSMutableArray *words = [TRPieces(p, NO) mutableCopy];
      TRStopPlace at[2];
      int n = 0;
      while ([words count] && n < 2 && TRNumber([words lastObject], &v, &unit))
        {
          if (![unit isEqualToString: @"%"] && ![unit isEqualToString: @"px"] && !([unit length] == 0 && v == 0))
            {
              *why = [NSString stringWithFormat: @"\"%@\": a stop is at a percentage or a length in px", p];
              return nil;
            }
          BOOL points = [unit isEqualToString: @"px"];
          at[n++] = (TRStopPlace){ points ? v : v / 100, YES, points };
          [words removeLastObject];
        }
      if ([words count] != 1)
        {
          *why = [p length] == 0 ? @"an empty colour stop"
               : [words count] == 0 ? [NSString stringWithFormat: @"\"%@\": a place between two colours isn't supported; give each colour one", p]
               : [NSString stringWithFormat: @"\"%@\" isn't a colour with a place, such as red 20%%", p];
          return nil;
        }
      if (n == 0) at[n++] = (TRStopPlace){ 0, NO, NO };
      /* "red 10% 30%": twice, the places as written. */
      while (n > 0)
        {
          g->_places[[colours count]] = at[--n];
          [colours addObject: words[0]];
        }
    }
  if ([colours count] < 2) { *why = @"linear-gradient() needs two colours"; return nil; }
  g->_colours = colours;
  return g;
}

- (void)getStart:(TRPoint *)start end:(TRPoint *)end inSize:(TRSize)size
{
  double x = sin(_angle), y = -cos(_angle);
  if (_sideX || _sideY)
    {
      x = _sideX;
      y = _sideY;
      /* To a corner: its middle colour goes through the other two. */
      if (_sideX && _sideY) { x *= size.height; y *= size.width; }
      double l = hypot(x, y);
      if (l > 0) { x /= l; y /= l; }
    }
  double half = (fabs(size.width * x) + fabs(size.height * y)) / 2;
  start->x = size.width / 2 - x * half;
  start->y = size.height / 2 - y * half;
  end->x = size.width / 2 + x * half;
  end->y = size.height / 2 + y * half;
}

- (void)getPlaces:(double *)out forLength:(double)length
{
  NSUInteger n = [_colours count];
  double least = -INFINITY;
  BOOL has[n];
  for (NSUInteger i = 0; i < n; i++)
    {
      TRStopPlace p = _places[i];
      has[i] = p.has || i == 0 || i + 1 == n;
      if (!has[i]) continue;
      out[i] = !p.has ? (i == 0 ? 0 : 1) : p.points ? (length > 0 ? p.at / length : 0) : p.at;
      if (out[i] < least) out[i] = least;
      least = out[i];
    }
  /* The ones without: evenly between their neighbours. */
  for (NSUInteger i = 1; i < n; i++)
    {
      if (has[i]) continue;
      NSUInteger j = i;
      while (!has[j]) j++;
      double from = out[i - 1], step = (out[j] - from) / (double)(j - i + 1);
      for (NSUInteger k = i; k < j; k++) out[k] = from + step * (double)(k - i + 1);
      i = j;
    }
}
@end

NSString *TRBackgroundProblem(NSString *css)
{
  NSString *t = [TRTrim(css) lowercaseString];
  if ([t rangeOfString: @"("].location == NSNotFound) return nil;
  if ([t hasPrefix: @"-tr-material("])
    {
      NSString *m = TRMaterialIn(t);
      return m && [TRMaterialNames() containsObject: m] ? nil
        : [NSString stringWithFormat: @"%@: the materials are %@", t, [TRMaterialNames() componentsJoinedByString: @", "]];
    }
  if ([t rangeOfString: @"gradient("].location == NSNotFound)
    return [t hasPrefix: @"url("] ? @"url() isn't drawn: use an <image>" : nil;
  if (!TRIsGradient(t)) return [NSString stringWithFormat: @"%@ isn't drawn: only linear-gradient() is", [t substringToIndex: [t rangeOfString: @"("].location]];
  if ([TRPieces(t, YES) count] > 1) return @"one linear-gradient(), and its colour in background-color: layers aren't drawn";
  NSString *why = nil;
  return [TRGradient gradientWithCSS: css why: &why] ? nil : why;
}
