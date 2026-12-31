/* TRTransformOverlay.m - see TRTransformOverlay.h.

   On GNUstep the views' own -drawRect: are called again under a turned
   coordinate system: first what's behind the view, without it, where it
   is; then the view, where it goes. Text stays sharp and nothing is read
   back. On Cocoa each view gets a layer, and the layer the transform.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTransformOverlay.h"
#import "TRBoxView+Internal.h"
#import "TRStyle.h"
#import "TRNode.h"
#ifndef GNUSTEP
#import <QuartzCore/QuartzCore.h>
#endif

NSInteger gTRTransformOverlays = 0;

@interface TRBoxView (TRTurned)
- (TRTransformOverlay *)tr_turnedOverlay;
@end

@implementation TRTransformed
+ (TRTransformed *)view:(NSView *)v style:(NSDictionary *)decls
{
  TRTransform t;
  NSString *css = decls[@"transform"];
  if (css == nil || !TRTransformFromString(css, &t, NULL) || TRTransformIsNone(t)) return nil;
  TRTransformed *o = [TRTransformed new];
  o->view = v;
  o->by = t;
  o->origin = [decls[@"transform-origin"] copy];
  return o;
}

- (BOOL)isEqual:(TRTransformed *)o
{
  return [o isKindOfClass: [TRTransformed class]] && view == o->view && by.scaleX == o->by.scaleX && by.scaleY == o->by.scaleY
    && by.degrees == o->by.degrees && (origin == o->origin || [origin isEqual: o->origin]);
}
- (NSUInteger)hash { return (NSUInteger)(__bridge void *)view >> 4; }

/* Within the view's rect `at`, in flipped coordinates: clockwise. */
- (NSAffineTransform *)about:(NSRect)at
{
  double x = NSWidth(at) / 2, y = NSHeight(at) / 2;
  TRTransformOrigin(origin, NSWidth(at), NSHeight(at), &x, &y);
  NSAffineTransform *t = [NSAffineTransform transform];
  [t translateXBy: NSMinX(at) + x yBy: NSMinY(at) + y];
  [t rotateByDegrees: by.degrees];
  [t scaleXBy: by.scaleX yBy: by.scaleY];
  [t translateXBy: -NSMinX(at) - x yBy: -NSMinY(at) - y];
  return t;
}
@end

static NSRect TRTurned(NSRect r, NSAffineTransform *t)
{
  NSPoint p[4] = { { NSMinX(r), NSMinY(r) }, { NSMaxX(r), NSMinY(r) }, { NSMaxX(r), NSMaxY(r) }, { NSMinX(r), NSMaxY(r) } };
  CGFloat x0 = INFINITY, y0 = INFINITY, x1 = -INFINITY, y1 = -INFINITY;
  for (int i = 0; i < 4; i++)
    {
      p[i] = [t transformPoint: p[i]];
      x0 = MIN(x0, p[i].x); y0 = MIN(y0, p[i].y); x1 = MAX(x1, p[i].x); y1 = MAX(y1, p[i].y);
    }
  /* A pixel for what's drawn softly at the edge. */
  return NSMakeRect(x0 - 1, y0 - 1, x1 - x0 + 2, y1 - y0 + 2);
}

@implementation TRTransformOverlay
{
  NSMutableArray<TRTransformed *> *_all;
  BOOL _drawing, _counted;
}

- (instancetype)initWithFrame:(NSRect)f
{
  if ((self = [super initWithFrame: f]) != nil)
    _all = [NSMutableArray new];
  return self;
}
- (void)count:(BOOL)on
{
#ifdef GNUSTEP
  if (on != _counted) gTRTransformOverlays += on ? 1 : -1;
#endif
  _counted = on;
}
- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self count: [self window] != nil];
}
- (void)dealloc
{
  [self count: NO];
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (NSUInteger)count { return [_all count]; }

/* The view with a transform that v is in, nil for none. */
- (TRTransformed *)around:(NSView *)v
{
  for (NSView *a = [v superview]; a != nil && a != [self superview]; a = [a superview])
    for (TRTransformed *o in _all) if (o->view == a) return o;
  return nil;
}

/* Where a view is, and all it and its picture cover. NO when it doesn't
   show. */
- (BOOL)place:(TRTransformed *)o at:(NSRect *)at covers:(NSRect *)covers
{
  NSView *v = o->view;
  if (v == nil || [v window] != [self window] || [v isHiddenOrHasHiddenAncestor]) return NO;
  *at = [self convertRect: [v bounds] fromView: v];
  if (NSIsEmptyRect(*at)) return NO;
  *covers = NSUnionRect(*at, TRTurned(*at, [o about: *at]));
  return YES;
}

#ifndef GNUSTEP
/* AppKit keeps a view's layer where the view is, and may set its geometry
   again with a new frame, so the anchor point is left alone: the transform
   goes about transform-origin by itself. Both are in a flipped box. */
static void TRLayerTransform(NSView *v, TRTransformed *o)
{
  if (v == nil) return;
  if (o) [v setWantsLayer: YES];
  CALayer *l = [v layer];
  CGAffineTransform t = CGAffineTransformIdentity;
  if (o)
    {
      double w = NSWidth([v bounds]), h = NSHeight([v bounds]), x = w / 2, y = h / 2;
      TRTransformOrigin(o->origin, w, h, &x, &y);
      x -= l.anchorPoint.x * w;
      y -= l.anchorPoint.y * h;
      t = CGAffineTransformMakeTranslation(x, y);
      t = CGAffineTransformRotate(t, o->by.degrees * M_PI / 180);
      t = CGAffineTransformScale(t, o->by.scaleX, o->by.scaleY);
      t = CGAffineTransformTranslate(t, -x, -y);
    }
  l.affineTransform = t;
}
#endif

/* One in another moves with it. */
- (void)mark:(TRTransformed *)o
{
#ifndef GNUSTEP
  TRLayerTransform(o->view, [_all indexOfObjectIdenticalTo: o] == NSNotFound ? nil : o);
  return;
#endif
  NSRect at, covers;
  TRTransformed *a = o;
  for (TRTransformed *up = a; up != nil; up = [self around: up->view]) a = up;
  if (!NSIsEmptyRect(a->painted)) [self setNeedsDisplayInRect: a->painted];
  if ([self place: a at: &at covers: &covers]) [self setNeedsDisplayInRect: covers];
}

/* r of v is to be drawn. When v, or what it's in, is one of them, its
   whole picture is due; and what's drawn over what others are, again. */
- (void)marked:(NSView *)v rect:(NSRect)r
{
  if (_drawing || [_all count] == 0) return;
  TRTransformed *in = [self around: v];
  if (in == nil) for (TRTransformed *k in _all) if (k->view == v) { in = k; break; }
  if (in) { [self mark: in]; return; }
  r = [self convertRect: r fromView: v];
  /* All of r, not only what's under a picture: then one pass draws both,
     in order. An opaque view with some of its own left goes last. */
  for (TRTransformed *o in _all)
    if (NSIntersectsRect(o->painted, r)) { [self setNeedsDisplayInRect: r]; return; }
}

- (void)setAll:(NSArray<TRTransformed *> *)all
{
  if (![_all isEqualToArray: all])
    {
      NSArray *was = [_all copy];
      [_all setArray: all];
      for (TRTransformed *o in was) [self mark: o];
      for (TRTransformed *o in _all) [self mark: o];
      return;
    }
  /* The same, and maybe somewhere else. */
  for (TRTransformed *o in _all)
    {
#ifdef GNUSTEP
      NSRect at, covers = NSZeroRect;
      if (![self place: o at: &at covers: &covers]) covers = NSZeroRect;
      if (NSEqualRects(covers, o->painted)) continue;
#endif
      [self mark: o];
    }
}

- (void)set:(TRTransformed *)one for:(NSView *)view
{
  NSUInteger i = 0;
  while (i < [_all count] && _all[i]->view != view) i++;
  TRTransformed *was = i < [_all count] ? _all[i] : nil;
  if (was == one || [was isEqual: one]) return;
  if (was && one) _all[i] = one;
  else if (was) [_all removeObjectAtIndex: i];
  else [_all addObject: one];
  if (was) [self mark: was];
  if (one) [self mark: one];
}

/* What clips a view on the way up, in here: a box with an overflow. */
- (NSRect)clipOf:(NSView *)v
{
  NSRect clip = [self bounds];
  for (NSView *a = [v superview]; a != nil && a != [self superview]; a = [a superview])
    if (![a isKindOfClass: [TRBoxView class]] || ((TRBoxView *)a).node.style.overflow != TROverflowVisible)
      clip = NSIntersectionRect(clip, [self convertRect: [a bounds] fromView: a]);
  return clip;
}

/* v as it would draw itself in r, and all that's in it. Those with a
   transform: turned, or left out (they're drawn after). */
- (void)draw:(NSView *)v in:(NSRect)r turned:(BOOL)turned
{
  [NSGraphicsContext saveGraphicsState];
  NSRectClip(r);
  [v drawRect: r];
  [NSGraphicsContext restoreGraphicsState];
  for (NSView *s in [v subviews])
    {
      if ([s isHidden] || s == self) continue;
      TRTransformed *o = nil;
      for (TRTransformed *k in _all) if (k->view == s) { o = k; break; }
      if (o != nil && !turned) continue;
      NSRect whole = [s bounds], part = whole;
      NSAffineTransform *t = nil;
      if (o) t = [o about: [s frame]];
      else part = NSIntersectionRect(whole, [s convertRect: r fromView: v]);
      if (NSIsEmptyRect(part)) continue;
      [NSGraphicsContext saveGraphicsState];
      if (t) { NSRectClip(r); [t concat]; }
      NSPoint z = [v convertPoint: NSZeroPoint fromView: s], x = [v convertPoint: NSMakePoint(1, 0) fromView: s],
        y = [v convertPoint: NSMakePoint(0, 1) fromView: s];
      NSAffineTransform *to = [NSAffineTransform transform];
      [to setTransformStruct: (NSAffineTransformStruct){ x.x - z.x, x.y - z.y, y.x - z.x, y.y - z.y, z.x, z.y }];
      [to concat];
      [self draw: s in: part turned: turned];
      [NSGraphicsContext restoreGraphicsState];
    }
}

- (void)drawRect:(NSRect)r
{
  NSView *top = [self superview];
  NSRect at, covers;
  _drawing = YES;      /* the cells set things as they draw: not news */
  NSMutableArray<TRTransformed *> *outer = [NSMutableArray array];
  for (TRTransformed *o in _all) if ([self around: o->view] == nil && [self place: o at: &at covers: &covers]) [outer addObject: o];
  /* Behind each first, so that none covers another's picture. */
  for (TRTransformed *o in outer)
    {
      [self place: o at: &at covers: &covers];
      NSRect hole = NSIntersectionRect(NSIntersectionRect(at, r), [self clipOf: o->view]);
      if (NSIsEmptyRect(hole)) continue;
      [self draw: top in: hole turned: NO];
    }
  for (TRTransformed *o in outer)
    {
      NSView *v = o->view;
      [self place: o at: &at covers: &covers];
      o->painted = covers;
      if (!NSIntersectsRect(covers, r)) continue;
      [NSGraphicsContext saveGraphicsState];
      NSRectClip([self clipOf: v]);
      [[o about: at] concat];
      NSPoint z = [self convertPoint: NSZeroPoint fromView: v], x = [self convertPoint: NSMakePoint(1, 0) fromView: v],
        y = [self convertPoint: NSMakePoint(0, 1) fromView: v];
      NSAffineTransform *to = [NSAffineTransform transform];
      [to setTransformStruct: (NSAffineTransformStruct){ x.x - z.x, x.y - z.y, y.x - z.x, y.y - z.y, z.x, z.y }];
      [to concat];
      [self draw: v in: [v bounds] turned: YES];
      [NSGraphicsContext restoreGraphicsState];
    }
  _drawing = NO;
}

@end

void TRTransformMarked(NSView *v, NSRect r)
{
  static BOOL marking;      /* marking an overlay marks what it's in */
  if (marking) return;
  marking = YES;
  /* One in a scroll has the boxes around it over it as well. */
  for (NSView *a = v; a != nil; a = [a superview])
    if ([a isKindOfClass: [TRBoxView class]]) [[(TRBoxView *)a tr_turnedOverlay] marked: v rect: r];
  marking = NO;
}
