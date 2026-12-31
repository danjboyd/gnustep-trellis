/* TRBackground.m - see TRBackground.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRBackground.h"
#import "TRGradient.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRStyle.h"
#import "TRMarkup.h"
#import "TRMarkup+Internal.h"

static NSColor *TRRGB(NSColor *c)
{
#ifdef GNUSTEP
  return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
}

static TRGradient *TRParsed(NSString *css)
{
  static NSMutableDictionary *cache;   /* main thread */
  if (cache == nil) cache = [NSMutableDictionary new];
  TRGradient *g = cache[css];
  if (g == nil && (g = [TRGradient gradientWithCSS: css why: NULL]) != nil)
    {
      if ([cache count] >= 256) [cache removeAllObjects];
      cache[css] = g;
    }
  return g;
}

@implementation TRBackground
@synthesize colour = _colour, gradient = _gradient, surface = _surface;

+ (instancetype)of:(NSDictionary *)d
{
  TRBackground *b = [TRBackground new];
  NSString *colour = d[@"background-color"], *all = d[@"background"];
  NSString *material = TRMaterialIn(all) ?: TRMaterialIn(colour);
  if (material)
    {
      NSString *css = TRResolvedKindCSS(@"material", material);
      TRStyle *st = [TRStyle new];
      if (css) [st applyDeclarations: css error: NULL];
      NSString *own = TRMaterialIn(colour) ? nil : colour;
      d = st.otherDeclarations;
      colour = own ?: d[@"background-color"];
      all = d[@"background"];
      if (TRMaterialIn(all) || TRMaterialIn(colour)) return b;   /* a pack's own mistake, not a loop */
      b->_surface = [TRKindDirective(@"material", material, @"theme-style") copy];
    }
  if ([all rangeOfString: @"var("].length) all = TRValueWithProperties(all, [TRMarkupDocument builtinCustomProperties]);
  if (TRIsGradient(all)) b->_gradient = [all copy];
  else if (colour == nil) colour = all;
  b->_colour = [colour copy];
  return b;
}

- (void)drawGradientInPath:(NSBezierPath *)path rect:(NSRect)r flipped:(BOOL)flipped
{
  TRGradient *g = _gradient ? TRParsed(_gradient) : nil;
  if (g == nil || NSWidth(r) <= 0 || NSHeight(r) <= 0) return;
  TRPoint a, z;
  [g getStart: &a end: &z inSize: TRSizeMake(NSWidth(r), NSHeight(r))];
  NSUInteger n = [g.colours count];
  double places[n];
  [g getPlaces: places forLength: hypot(z.x - a.x, z.y - a.y)];
  /* NSGradient's places are from 0 to 1, so its line runs from the first
     stop to the last. */
  double from = places[0], to = places[n - 1];
  if (to - from < 1e-4) to = from + 1e-4;
  NSMutableArray *colours = [NSMutableArray array], *rgb = [NSMutableArray array];
  CGFloat at[2 * n];
  for (NSString *css in g.colours)
    {
      NSColor *c = TRRGB(TRColorFromCSS(css));
      if (c == nil) return;   /* as an unknown colour: nothing */
      [rgb addObject: c];
    }
  for (NSUInteger i = 0; i < n; i++)
    {
      CGFloat p = MIN(1, MAX(0, (places[i] - from) / (to - from)));
      if (i + 1 == n && places[n - 1] - places[0] < 1e-4) p = 1;
      NSColor *c = rgb[i];
      if ([c alphaComponent] > 0)
        {
          at[[colours count]] = p;
          [colours addObject: c];
          continue;
        }
      /* `transparent` is a black: CSS mixes with the alpha counted in, so
         a fade to it has the neighbour's colour, not grey. */
      if (i > 0) { at[[colours count]] = p; [colours addObject: [rgb[i - 1] colorWithAlphaComponent: 0]]; }
      if (i + 1 < n) { at[[colours count]] = p; [colours addObject: [rgb[i + 1] colorWithAlphaComponent: 0]]; }
    }
  NSPoint s = NSMakePoint(a.x + (z.x - a.x) * from, a.y + (z.y - a.y) * from);
  NSPoint e = NSMakePoint(a.x + (z.x - a.x) * to, a.y + (z.y - a.y) * to);
  if (!flipped) { s.y = NSHeight(r) - s.y; e.y = NSHeight(r) - e.y; }
#ifdef GNUSTEP
  NSColorSpace *space = [NSColorSpace genericRGBColorSpace];
#else
  NSColorSpace *space = [NSColorSpace sRGBColorSpace];
#endif
  NSGradient *ns = [[NSGradient alloc] initWithColors: colours atLocations: at colorSpace: space];
  [NSGraphicsContext saveGraphicsState];
  [path addClip];
  [ns drawFromPoint: NSMakePoint(NSMinX(r) + s.x, NSMinY(r) + s.y) toPoint: NSMakePoint(NSMinX(r) + e.x, NSMinY(r) + e.y)
            options: NSGradientDrawsBeforeStartingLocation | NSGradientDrawsAfterEndingLocation];
  [NSGraphicsContext restoreGraphicsState];
}

- (NSColor *)middle
{
  TRGradient *g = _gradient ? TRParsed(_gradient) : nil;
  if (g == nil) return _colour ? TRColorFromCSS(_colour) : nil;
  double v[4] = { 0, 0, 0, 0 }, n = 0;
  for (NSString *css in g.colours)
    {
      NSColor *c = TRRGB(TRColorFromCSS(css));
      if (c == nil) return nil;
      double a = [c alphaComponent];
      v[0] += [c redComponent] * a; v[1] += [c greenComponent] * a; v[2] += [c blueComponent] * a; v[3] += a;
      n++;
    }
  if (v[3] <= 0) return _colour ? TRColorFromCSS(_colour) : nil;
  NSColor *mix = [NSColor colorWithCalibratedRed: v[0] / v[3] green: v[1] / v[3] blue: v[2] / v[3] alpha: v[3] / n];
  NSColor *under = v[3] / n < 0.99 && _colour ? TRRGB(TRColorFromCSS(_colour)) : nil;
  return under && [under alphaComponent] >= 0.99 ? [under blendedColorWithFraction: v[3] / n ofColor: [mix colorWithAlphaComponent: 1]] : mix;
}
@end
