/* TRSurfaceStyle.m - a role pack's style for a kind, read from code.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRSurfaceStyle.h"
#import "TRRoles.h"
#import "TRBoxView.h"
#import "TRBoxView+Internal.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

NSFont *TRFontForCSS(NSString *family, CGFloat size, NSString *weight);   /* TRBoxView.m */

#ifdef GNUSTEP
@protocol TRSurfaceStyleThemeSurface
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path
                          frame:(NSRect)frame view:(NSView *)view;
@end
#endif

static CGFloat TRSurfacePx(NSString *v)
{
  v = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  return MAX(0, [v doubleValue]);
}

/* 1 to 4 lengths, as CSS's padding shorthand. */
static TRSurfaceInsets TRInsetsFromCSS(NSString *v)
{
  NSMutableArray *w = [NSMutableArray array];
  for (NSString *p in [v componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
    if ([p length]) [w addObject: p];
  TRSurfaceInsets e = { 0, 0, 0, 0 };
  if ([w count] == 0) return e;
  CGFloat a = TRSurfacePx(w[0]);
  CGFloat b = [w count] > 1 ? TRSurfacePx(w[1]) : a;
  CGFloat c = [w count] > 2 ? TRSurfacePx(w[2]) : a;
  CGFloat d = [w count] > 3 ? TRSurfacePx(w[3]) : b;
  e.top = a; e.right = b; e.bottom = c; e.left = d;
  return e;
}

static void TRCornerTo(NSBezierPath *p, NSPoint corner, NSPoint next, CGFloat r)
{
  if (r <= 0) [p lineToPoint: corner];
  else [p appendBezierPathWithArcFromPoint: corner toPoint: next radius: r];
}

/* Corners top-left, top-right, bottom-right, bottom-left as seen, in a
   flipped or unflipped view. */
static NSBezierPath *TRSurfacePath(NSRect r, const CGFloat rad[4], BOOL flipped)
{
  CGFloat x0 = NSMinX(r), x1 = NSMaxX(r);
  CGFloat top = flipped ? NSMinY(r) : NSMaxY(r), bot = flipped ? NSMaxY(r) : NSMinY(r);
  CGFloat dn = flipped ? 1 : -1;   /* the direction from top to bottom */
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p moveToPoint: NSMakePoint(x0 + rad[0], top)];
  [p lineToPoint: NSMakePoint(x1 - rad[1], top)];
  TRCornerTo(p, NSMakePoint(x1, top), NSMakePoint(x1, top + dn * rad[1]), rad[1]);
  [p lineToPoint: NSMakePoint(x1, bot - dn * rad[2])];
  TRCornerTo(p, NSMakePoint(x1, bot), NSMakePoint(x1 - rad[2], bot), rad[2]);
  [p lineToPoint: NSMakePoint(x0 + rad[3], bot)];
  TRCornerTo(p, NSMakePoint(x0, bot), NSMakePoint(x0, bot - dn * rad[3]), rad[3]);
  [p lineToPoint: NSMakePoint(x0, top + dn * rad[0])];
  TRCornerTo(p, NSMakePoint(x0, top), NSMakePoint(x0 + rad[0], top), rad[0]);
  [p closePath];
  return p;
}

@implementation TRSurfaceStyle
{
  NSString *_declarations;
  NSDictionary<NSString *, NSString *> *_d;
  NSString *_themeStyle;
}

+ (instancetype)styleForElement:(NSString *)element kind:(NSString *)kind
{
  NSString *css = TRResolvedKindCSS(element, kind);
  NSString *theme = TRKindDirective(element, kind, @"theme-style");
  if (css == nil && theme == nil) return nil;
  TRSurfaceStyle *s = [self new];
  s->_declarations = [css copy] ?: @"";
  s->_themeStyle = [theme length] ? [theme copy] : nil;
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  for (NSString *piece in [s->_declarations componentsSeparatedByString: @";"])
    {
      NSRange colon = [piece rangeOfString: @":"];
      if (colon.location == NSNotFound) continue;
      NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
      NSString *k = [[[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: ws] lowercaseString];
      NSString *v = [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: ws];
      if ([k length] && [v length]) d[k] = v;
    }
  s->_d = d;
  return s;
}

- (NSString *)declarations { return _declarations; }
- (NSString *)themeStyle { return _themeStyle; }

- (NSColor *)textColor { return _d[@"color"] ? TRColorFromCSS(_d[@"color"]) : nil; }

- (NSFont *)font
{
  NSString *fam = _d[@"font-family"], *size = _d[@"font-size"], *weight = _d[@"font-weight"];
  if (fam == nil && size == nil && weight == nil) return nil;
  CGFloat pt = [NSFont systemFontSize];
  if (size) pt = TRFontSizeFor(size, pt);
  return TRFontForCSS(fam, pt, weight);
}

- (TRSurfaceInsets)padding
{
  TRSurfaceInsets e = _d[@"padding"] ? TRInsetsFromCSS(_d[@"padding"]) : (TRSurfaceInsets){ 0, 0, 0, 0 };
  if (_d[@"padding-top"]) e.top = TRSurfacePx(_d[@"padding-top"]);
  if (_d[@"padding-right"]) e.right = TRSurfacePx(_d[@"padding-right"]);
  if (_d[@"padding-bottom"]) e.bottom = TRSurfacePx(_d[@"padding-bottom"]);
  if (_d[@"padding-left"]) e.left = TRSurfacePx(_d[@"padding-left"]);
  return e;
}

- (NSColor *)backgroundColor
{
  NSString *bg = _d[@"background-color"] ?: _d[@"background"];
  return bg ? TRColorFromCSS(bg) : nil;
}

/* border: <width> <style> <colour>, in any order; border-color and
   border-width override it. */
- (void)tr_border:(CGFloat *)width color:(NSColor **)color
{
  CGFloat w = 0;
  NSColor *c = nil;
  NSString *b = _d[@"border"];
  if (b && ![b isEqualToString: @"none"])
    {
      /* A colour may hold spaces (rgb(1, 2, 3)): the words that aren't a
         length or a style make it up. */
      NSMutableArray *rest = [NSMutableArray array];
      NSSet *styles = [NSSet setWithObjects: @"solid", @"dashed", @"dotted", @"double", @"none", nil];
      for (NSString *word in [b componentsSeparatedByString: @" "])
        {
          if ([word length] == 0) continue;
          unichar f = [word characterAtIndex: 0];
          if ((f >= '0' && f <= '9') || f == '.') w = TRSurfacePx(word);
          else if (![styles containsObject: word]) [rest addObject: word];
        }
      if ([rest count]) c = TRColorFromCSS([rest componentsJoinedByString: @" "]);
      if (c && w == 0) w = 1;
    }
  if (_d[@"border-width"]) w = TRSurfacePx(_d[@"border-width"]);
  if (_d[@"border-color"]) c = TRColorFromCSS(_d[@"border-color"]);
  *width = c ? w : 0;
  *color = w > 0 ? c : nil;
}

- (NSColor *)borderColor { CGFloat w; NSColor *c; [self tr_border: &w color: &c]; return c; }
- (CGFloat)borderWidth { CGFloat w; NSColor *c; [self tr_border: &w color: &c]; return w; }

- (CGFloat)cornerRadiusAtIndex:(NSUInteger)corner
{
  static NSString *const keys[4] = { @"border-top-left-radius", @"border-top-right-radius",
                                     @"border-bottom-right-radius", @"border-bottom-left-radius" };
  if (corner > 3) return 0;
  NSString *v = _d[keys[corner]] ?: _d[@"border-radius"];
  return v ? TRSurfacePx(v) : 0;
}

- (void)drawInRect:(NSRect)r inView:(NSView *)view
{
  if (NSIsEmptyRect(r)) return;
  CGFloat rad[4];
  for (int k = 0; k < 4; k++)
    rad[k] = MIN([self cornerRadiusAtIndex: k], MIN(NSWidth(r), NSHeight(r)) / 2);
  BOOL flipped = view ? [view isFlipped] : NO;
  NSBezierPath *path = TRSurfacePath(r, rad, flipped);
  BOOL drawn = NO;
#ifdef GNUSTEP
  if (_themeStyle)
    {
      id theme = [GSTheme theme];
      if ([theme respondsToSelector: @selector(drawTrellisSurfaceStyle:inPath:frame:view:)])
        {
          [NSGraphicsContext saveGraphicsState];
          drawn = [(id<TRSurfaceStyleThemeSurface>)theme drawTrellisSurfaceStyle: _themeStyle inPath: path frame: r view: view];
          [NSGraphicsContext restoreGraphicsState];
        }
    }
#endif
  NSColor *bg = drawn ? nil : [self backgroundColor];
  if (bg)
    {
      [bg set];
      [path fill];
    }
  CGFloat bw;
  NSColor *bc;
  [self tr_border: &bw color: &bc];
  if (bc && bw > 0)
    {
      CGFloat in[4];
      for (int k = 0; k < 4; k++) in[k] = MAX(0, rad[k] - bw / 2);
      NSBezierPath *stroke = TRSurfacePath(NSInsetRect(r, bw / 2, bw / 2), in, flipped);
      [stroke setLineWidth: bw];
      [bc set];
      [stroke stroke];
    }
}
@end
