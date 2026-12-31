/* TRTransform.m - see TRTransform.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTransform.h"

BOOL gTRTransformsSeen = NO;

static NSString *TRTrimmed(NSString *s)
{
  return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* A number and the unit after it. */
static BOOL TRNumberAndUnit(NSString *s, double *number, NSString **unit)
{
  s = TRTrimmed(s);
  const char *c = [s UTF8String];
  char *end = NULL;
  if (c == NULL || *c == 0 || [[NSCharacterSet letterCharacterSet] characterIsMember: [s characterAtIndex: 0]]) return NO;
  double d = strtod(c, &end);
  if (end == c || !isfinite(d)) return NO;
  *number = d;
  *unit = [[NSString stringWithUTF8String: end] lowercaseString] ?: @"";
  return YES;
}

static BOOL TRAngle(NSString *s, double *degrees)
{
  double n = 0;
  NSString *unit = nil;
  if (!TRNumberAndUnit(s, &n, &unit)) return NO;
  if ([unit isEqualToString: @"deg"]) *degrees = n;
  else if ([unit isEqualToString: @"turn"]) *degrees = n * 360;
  else if ([unit isEqualToString: @"grad"]) *degrees = n * 0.9;
  else if ([unit isEqualToString: @"rad"]) *degrees = n * 180 / M_PI;
  else if ([unit length] == 0 && n == 0) *degrees = 0;
  else return NO;
  return YES;
}

BOOL TRTransformFromString(NSString *css, TRTransform *out, NSString **why)
{
  TRTransform t = { 1, 1, 0 };
  NSString *left = [TRTrimmed(css ?: @"none") lowercaseString], *say = nil;
  if ([left isEqualToString: @"none"]) left = @"";
  else if ([left length] == 0) say = @"it's empty";
  while (say == nil && [left length])
    {
      NSRange open = [left rangeOfString: @"("], shut = [left rangeOfString: @")"];
      if (open.location == NSNotFound || shut.location == NSNotFound || shut.location < open.location)
        { say = [NSString stringWithFormat: @"\"%@\" isn't one", left]; break; }
      NSString *f = [left substringToIndex: open.location];
      NSArray<NSString *> *args = [[left substringWithRange: NSMakeRange(NSMaxRange(open), shut.location - NSMaxRange(open))]
                                    componentsSeparatedByString: @","];
      left = TRTrimmed([left substringFromIndex: NSMaxRange(shut)]);
      if ([f isEqualToString: @"rotate"])
        {
          double a = 0;
          if ([args count] != 1 || !TRAngle(args[0], &a)) { say = @"rotate() takes one angle, such as 45deg"; break; }
          /* A stretched view turned and then stretched is a slanted one. */
          if (fabs(t.scaleX - t.scaleY) > 1e-9 && a != 0)
            { say = @"write rotate() before a scale() that isn't the same both ways"; break; }
          t.degrees += a;
          continue;
        }
      BOOL both = [f isEqualToString: @"scale"], x = [f isEqualToString: @"scalex"], y = [f isEqualToString: @"scaley"];
      if (!both && !x && !y) { say = [NSString stringWithFormat: @"%@() isn't here: only scale() and rotate()", f]; break; }
      double v[2] = { 1, 1 };
      BOOL ok = [args count] == 1 || (both && [args count] == 2);
      for (NSUInteger i = 0; ok && i < [args count]; i++)
        {
          NSString *unit = nil;
          ok = TRNumberAndUnit(args[i], &v[i], &unit) && ([unit length] == 0 || [unit isEqualToString: @"%"]);
          if ([unit isEqualToString: @"%"]) v[i] /= 100;
        }
      if (!ok) { say = [NSString stringWithFormat: @"%@() takes %@, such as 1.05", both ? @"scale" : x ? @"scaleX" : @"scaleY",
                                 both ? @"one or two numbers" : @"one number"]; break; }
      if (!y) t.scaleX *= v[0];
      if (!x) t.scaleY *= both && [args count] == 2 ? v[1] : v[0];
    }
  if (say) { if (why) *why = [NSString stringWithFormat: @"transform: %@: %@", css, say]; return NO; }
  if (out) *out = t;
  return YES;
}

NSString *TRTransformText(TRTransform t)
{
  return [NSString stringWithFormat: @"rotate(%.4fdeg) scale(%.5f, %.5f)", t.degrees, t.scaleX, t.scaleY];
}

BOOL TRTransformIsNone(TRTransform t)
{
  return fabs(t.scaleX - 1) < 1e-4 && fabs(t.scaleY - 1) < 1e-4 && fabs(remainder(t.degrees, 360)) < 1e-3;
}

BOOL TRTransformOrigin(NSString *css, double width, double height, double *outX, double *outY)
{
  double at[2] = { 0.5 * width, 0.5 * height };
  BOOL said[2] = { NO, NO };
  NSMutableArray *words = [NSMutableArray array];
  for (NSString *w in [[css ?: @"center" lowercaseString] componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    if ([w length]) [words addObject: w];
  if ([words count] < 1 || [words count] > 2) return NO;
  /* "top left" is "left top". */
  if ([words count] == 2 && ([@[ @"top", @"bottom" ] containsObject: words[0]] || [@[ @"left", @"right" ] containsObject: words[1]]))
    [words exchangeObjectAtIndex: 0 withObjectAtIndex: 1];
  for (NSUInteger i = 0; i < [words count]; i++)
    {
      NSString *w = words[i], *unit = nil;
      double n = 0;
      NSUInteger axis = i;
      if ([w isEqualToString: @"left"] || [w isEqualToString: @"right"]) { axis = 0; n = [w isEqualToString: @"left"] ? 0 : width; }
      else if ([w isEqualToString: @"top"] || [w isEqualToString: @"bottom"]) { axis = 1; n = [w isEqualToString: @"top"] ? 0 : height; }
      else if ([w isEqualToString: @"center"]) n = (i == 0 ? width : height) / 2;
      else if (!TRNumberAndUnit(w, &n, &unit)) return NO;
      else if ([unit isEqualToString: @"%"]) n = n / 100 * (i == 0 ? width : height);
      else if (![unit isEqualToString: @"px"] && !([unit length] == 0 && n == 0)) return NO;
      if (said[axis]) return NO;
      said[axis] = YES;
      at[axis] = n;
    }
  if (outX) *outX = at[0];
  if (outY) *outY = at[1];
  return YES;
}

void TRTransformedBounds(TRTransform t, NSString *origin, const double box[4], double out[4])
{
  double ox = box[2] / 2, oy = box[3] / 2, a = t.degrees * M_PI / 180, c = cos(a), s = sin(a);
  double x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
  TRTransformOrigin(origin, box[2], box[3], &ox, &oy);
  for (int i = 0; i < 4; i++)
    {
      double x = ((i & 1 ? box[2] : 0) - ox) * t.scaleX, y = ((i & 2 ? box[3] : 0) - oy) * t.scaleY;
      double px = box[0] + ox + x * c - y * s, py = box[1] + oy + x * s + y * c;
      x0 = MIN(x0, px); x1 = MAX(x1, px); y0 = MIN(y0, py); y1 = MAX(y1, py);
    }
  out[0] = x0; out[1] = y0; out[2] = x1 - x0; out[3] = y1 - y0;
}
