/* TRCanvasView.m - <canvas> (see TRCanvasView.h).

   The canvas clips; inside it the camera view fills it, and its bounds
   are the camera: origin the offset, size the canvas's size over the
   scale. The children are the camera view's subviews, at world
   coordinates, so a camera change is one -setBounds: and nothing lays
   out.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRCanvasView.h"
#import "TRBoxView.h"
#import "TRLoader.h"

#ifdef GNUSTEP
#define TRCanvasSourceOver NSCompositeSourceOver
#else
#define TRCanvasSourceOver NSCompositingOperationSourceOver
#endif

static const NSTimeInterval kTRCanvasGlide = 0.25;

/* The camera view: flipped, so world y runs down as in the box model. */
@interface TRCanvasWorld : NSView
@end
@implementation TRCanvasWorld
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
@end

/* While moving (camera-snapshot="moving"): the picture taken at the
   start, drawn where the camera now puts it. */
@interface TRCanvasSnapshot : NSView
@property (nonatomic, strong) NSBitmapImageRep *rep;
@property (nonatomic) TRCanvasCamera taken;
@property (nonatomic) TRCanvasCamera now;
@end
@implementation TRCanvasSnapshot
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r
{
  if (_rep == nil || _taken.scale <= 0) return;
  CGFloat k = _now.scale / _taken.scale;
  NSSize s = [self bounds].size;
  NSRect dst = NSMakeRect((_taken.offset.x - _now.offset.x) * _now.scale,
                          (_taken.offset.y - _now.offset.y) * _now.scale,
                          s.width * k, s.height * k);
  [_rep drawInRect: dst fromRect: NSZeroRect operation: TRCanvasSourceOver fraction: 1 respectFlipped: YES hints: nil];
}
@end

@implementation TRCanvasView
{
  TRCanvasWorld *_world;
  TRCanvasCamera _camera;
  NSMutableDictionary<NSString *, NSView *> *_children;
  NSMutableArray<NSString *> *_order;
  NSMapTable<NSView *, NSString *> *_keyOfView;
  /* A glide of the camera or of children. */
  NSTimer *_timer;
  NSTimeInterval _start;
  TRCanvasCamera _from, _to;
  BOOL _cameraGliding;
  int _glideAction;   /* at the end of a camera glide: 0 none, 1 pan, 2 zoom */
  NSMutableDictionary<NSString *, NSArray *> *_glides;   /* key -> @[from, to] (NSValue points) */
  /* Background drag, and a moving snapshot. */
  BOOL _panning;
  NSPoint _lastDrag;
  TRCanvasSnapshot *_snapshot;
  NSTimer *_restTimer;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _camera = TRMakeCanvasCamera(0, 0, 1);
      _minZoom = 0.1;
      _maxZoom = 4;
      _children = [NSMutableDictionary dictionary];
      _order = [NSMutableArray array];
      _keyOfView = [NSMapTable weakToStrongObjectsMapTable];
      _glides = [NSMutableDictionary dictionary];
      _world = [[TRCanvasWorld alloc] initWithFrame: [self bounds]];
      [self addSubview: _world];
      [self setAutoresizesSubviews: NO];
      [self applyCamera];
    }
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_restTimer invalidate];
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)isOpaque { return _backgroundColor != nil && [_backgroundColor alphaComponent] >= 1; }

- (void)setBackgroundColor:(NSColor *)c
{
  _backgroundColor = [c copy];
  [self setNeedsDisplay: YES];
}

- (void)drawRect:(NSRect)r
{
  if (_backgroundColor == nil) return;
  [_backgroundColor set];
  NSRectFillUsingOperation(r, TRCanvasSourceOver);
}
- (NSView *)worldView { return _world; }

/* ---- Camera ---- */

- (CGFloat)clampScale:(CGFloat)s
{
  CGFloat lo = _minZoom > 0 ? _minZoom : 0.01, hi = _maxZoom >= lo ? _maxZoom : lo;
  if (!(s > 0)) s = 1;
  return MAX(lo, MIN(hi, s));
}

- (void)applyCamera
{
  NSRect b = [self bounds];
  [_world setFrame: b];
  CGFloat s = _camera.scale;
  [_world setBounds: NSMakeRect(_camera.offset.x, _camera.offset.y, NSWidth(b) / s, NSHeight(b) / s)];
  [_world setNeedsDisplay: YES];
  if (_snapshot)
    {
      _snapshot.now = _camera;
      [_snapshot setNeedsDisplay: YES];
    }
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize: (found by
   cardtable: the world kept its 100x100 init size). */
- (void)setFrame:(NSRect)frame
{
  [super setFrame: frame];
  if (_snapshot) [_snapshot setFrame: [self bounds]];
  [self applyCamera];
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  if (_snapshot) [_snapshot setFrame: [self bounds]];
  [self applyCamera];
}

- (TRCanvasCamera)camera { return _camera; }

- (void)setCamera:(TRCanvasCamera)camera
{
  [self stopCameraGlide];
  camera.scale = [self clampScale: camera.scale];
  _camera = camera;
  [self applyCamera];
}

- (void)setCamera:(TRCanvasCamera)camera animated:(BOOL)animated
{
  camera.scale = [self clampScale: camera.scale];
  if (!animated || [TRBoxView reducesMotion] || [self window] == nil)
    {
      [self setCamera: camera];
      return;
    }
  _from = _camera;
  _to = camera;
  _cameraGliding = YES;
  [self startTimer];
}

- (void)setMinZoom:(CGFloat)z { _minZoom = z; [self setCamera: _camera]; }
- (void)setMaxZoom:(CGFloat)z { _maxZoom = z; [self setCamera: _camera]; }

- (NSRect)visibleWorldRect
{
  NSRect b = [self bounds];
  return NSMakeRect(_camera.offset.x, _camera.offset.y, NSWidth(b) / _camera.scale, NSHeight(b) / _camera.scale);
}

- (NSPoint)worldPointForCanvasPoint:(NSPoint)p
{
  return NSMakePoint(_camera.offset.x + p.x / _camera.scale, _camera.offset.y + p.y / _camera.scale);
}

- (NSPoint)canvasPointForWorldPoint:(NSPoint)p
{
  return NSMakePoint((p.x - _camera.offset.x) * _camera.scale, (p.y - _camera.offset.y) * _camera.scale);
}

- (void)panBy:(NSSize)d
{
  TRCanvasCamera c = _camera;
  c.offset.x -= d.width / c.scale;
  c.offset.y -= d.height / c.scale;
  [self setCamera: c];
}

- (void)zoomBy:(CGFloat)factor aboutPoint:(NSPoint)p
{
  if (!(factor > 0)) return;
  NSPoint w = [self worldPointForCanvasPoint: p];
  TRCanvasCamera c = _camera;
  c.scale = [self clampScale: c.scale * factor];
  /* The world point under p stays under p. */
  c.offset = NSMakePoint(w.x - p.x / c.scale, w.y - p.y / c.scale);
  [self setCamera: c];
}

- (TRCanvasCamera)cameraFittingRect:(NSRect)r margin:(CGFloat)margin
{
  NSRect b = [self bounds];
  CGFloat aw = MAX(1, NSWidth(b) - 2 * margin), ah = MAX(1, NSHeight(b) - 2 * margin);
  CGFloat s = [self clampScale: MIN(aw / MAX(1, NSWidth(r)), ah / MAX(1, NSHeight(r)))];
  return TRMakeCanvasCamera(NSMidX(r) - NSWidth(b) / s / 2, NSMidY(r) - NSHeight(b) / s / 2, s);
}

- (BOOL)zoomToFitKey:(NSString *)key { return [self zoomToFitKey: key animated: YES]; }

- (BOOL)zoomToFitKey:(NSString *)key animated:(BOOL)animated
{
  NSView *v = _children[key];
  if (v == nil) return NO;
  [self glideCameraTo: [self cameraFittingRect: [v frame] margin: 24] animated: animated];
  return YES;
}

- (void)zoomToFitAllAnimated:(BOOL)animated
{
  NSRect all = NSZeroRect;
  for (NSView *v in [_children objectEnumerator]) all = NSIsEmptyRect(all) ? [v frame] : NSUnionRect(all, [v frame]);
  if (NSIsEmptyRect(all)) return;
  [self glideCameraTo: [self cameraFittingRect: all margin: 24] animated: animated];
}

/* A camera move of Trellis's own: the zoom (or pan) action follows when
   the camera gets there. */
- (void)glideCameraTo:(TRCanvasCamera)c animated:(BOOL)animated
{
  BOOL zoomed = fabs([self clampScale: c.scale] - _camera.scale) > 1e-9;
  [self setCamera: c animated: animated];
  if (_cameraGliding) _glideAction = zoomed ? 2 : 1;
  else [self sendCameraActionZoomed: zoomed];
}

- (void)sendCameraActionZoomed:(BOOL)zoomed
{
  SEL a = zoomed ? _zoomAction : _panAction;
  if (a == NULL || _target == nil) return;
  [NSApp sendAction: a to: _target from: self];
}

/* ---- Glides ---- */

- (void)startTimer
{
  _start = [NSDate timeIntervalSinceReferenceDate];
  if (_timer) return;
  _timer = [NSTimer timerWithTimeInterval: 1.0 / 60 target: self selector: @selector(tick:) userInfo: nil repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: _timer forMode: NSRunLoopCommonModes];
}

- (void)stopCameraGlide
{
  _cameraGliding = NO;
  _glideAction = 0;
  if ([_glides count] == 0) { [_timer invalidate]; _timer = nil; }
}

static CGFloat TREase(CGFloat t) { return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2; }

- (void)tick:(NSTimer *)t
{
  CGFloat k = MIN(1, ([NSDate timeIntervalSinceReferenceDate] - _start) / kTRCanvasGlide);
  CGFloat e = TREase(k);
  if (_cameraGliding)
    {
      /* The scale glides geometrically, and the centre follows it. */
      NSRect b = [self bounds];
      CGFloat s = _from.scale * pow(_to.scale / _from.scale, e);
      NSPoint c0 = NSMakePoint(_from.offset.x + NSWidth(b) / _from.scale / 2, _from.offset.y + NSHeight(b) / _from.scale / 2);
      NSPoint c1 = NSMakePoint(_to.offset.x + NSWidth(b) / _to.scale / 2, _to.offset.y + NSHeight(b) / _to.scale / 2);
      NSPoint c = NSMakePoint(c0.x + (c1.x - c0.x) * e, c0.y + (c1.y - c0.y) * e);
      _camera = TRMakeCanvasCamera(c.x - NSWidth(b) / s / 2, c.y - NSHeight(b) / s / 2, s);
      if (k >= 1) { _camera = _to; _cameraGliding = NO; }
      [self applyCamera];
      if (!_cameraGliding && _glideAction) { int ga = _glideAction; _glideAction = 0; [self sendCameraActionZoomed: ga == 2]; }
    }
  for (NSString *key in [_glides allKeys])
    {
      NSView *v = _children[key];
      NSPoint a = [_glides[key][0] pointValue], z = [_glides[key][1] pointValue];
      [v setFrameOrigin: NSMakePoint(a.x + (z.x - a.x) * e, a.y + (z.y - a.y) * e)];
      [_world setNeedsDisplay: YES];
      if (k >= 1) [_glides removeObjectForKey: key];
    }
  if (k >= 1 && !_cameraGliding && [_glides count] == 0) { [_timer invalidate]; _timer = nil; }
}

/* ---- Children ---- */

/* A TRBoxView's size: its style's px width and height, else what its
   content needs. Another view keeps its frame size (its fitting size if
   it has none). */
static NSSize TRCanvasChildSize(NSView *v)
{
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *b = (TRBoxView *)v;
      TRStyle *st = b.style;
      BOOL hasW = st.width.unit == TRUnitPoint, hasH = st.height.unit == TRUnitPoint;
      CGFloat w = hasW ? st.width.value : 0;
      if (hasW && hasH) return NSMakeSize(w, st.height.value);
      NSSize fit = [b fittingSizeForWidth: w];
      return NSMakeSize(hasW ? w : fit.width, hasH ? st.height.value : fit.height);
    }
  NSSize s = [v frame].size;
  if (s.width <= 0 || s.height <= 0)
    {
#ifdef GNUSTEP
      NSSize f = [v isKindOfClass: [NSControl class]] ? [[(NSControl *)v cell] cellSize] : NSMakeSize(100, 100);
#else
      NSSize f = [v fittingSize];
#endif
      if (s.width <= 0) s.width = f.width;
      if (s.height <= 0) s.height = f.height;
    }
  return s;
}

- (void)addChildView:(NSView *)view forKey:(NSString *)key position:(NSPoint)position
{
  if (view == nil || key == nil) return;
  if (_children[key]) [self removeChildForKey: key];
  NSSize s = TRCanvasChildSize(view);
  [view setFrame: NSMakeRect(position.x, position.y, s.width, s.height)];
  [_world addSubview: view];
  _children[key] = view;
  [_order addObject: key];
  [_keyOfView setObject: key forKey: view];
  if ([view isKindOfClass: [TRBoxView class]]) [(TRBoxView *)view layoutTrellis];
  [_world setNeedsDisplay: YES];
}

- (void)removeChildForKey:(NSString *)key
{
  NSView *v = _children[key];
  if (v == nil) return;
  [_glides removeObjectForKey: key];
  [v removeFromSuperview];
  [_children removeObjectForKey: key];
  [_order removeObject: key];
  [_keyOfView removeObjectForKey: v];
  [_world setNeedsDisplay: YES];
}

- (NSView *)childViewForKey:(NSString *)key { return _children[key]; }
- (NSArray<NSString *> *)childKeys { return [_order copy]; }
- (NSPoint)positionForKey:(NSString *)key
{
  NSArray *g = _glides[key];
  return g ? [g[1] pointValue] : [_children[key] frame].origin;
}
- (NSRect)frameForKey:(NSString *)key { NSView *v = _children[key]; return v ? [v frame] : NSZeroRect; }

- (void)setPosition:(NSPoint)position forKey:(NSString *)key
{
  [self setPosition: position forKey: key animated: NO];
}

- (void)setPosition:(NSPoint)position forKey:(NSString *)key animated:(BOOL)animated
{
  NSView *v = _children[key];
  if (v == nil) return;
  if (!animated || [TRBoxView reducesMotion] || [self window] == nil)
    {
      [_glides removeObjectForKey: key];
      [v setFrameOrigin: position];
      [_world setNeedsDisplay: YES];
      return;
    }
  _glides[key] = @[ [NSValue valueWithPoint: [v frame].origin], [NSValue valueWithPoint: position] ];
  [self startTimer];
}

- (void)invalidateSizeForKey:(NSString *)key
{
  NSView *v = _children[key];
  if (v == nil) return;
  NSSize s = TRCanvasChildSize(v);
  [v setFrameSize: s];
  if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v layoutTrellis];
  [_world setNeedsDisplay: YES];
}

/* ---- Input ---- */

- (BOOL)isBackgroundAt:(NSPoint)windowPoint
{
  NSView *hit = [super hitTest: [[self superview] convertPoint: windowPoint fromView: nil]];
  return hit == nil || hit == self || hit == _world || hit == (NSView *)_snapshot;
}

- (void)beginMoving
{
  if (!_snapshotsWhileMoving || _snapshot != nil || [self window] == nil) return;
  NSRect b = [self bounds];
  NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect: b];
  if (rep == nil) return;
  [self cacheDisplayInRect: b toBitmapImageRep: rep];
  _snapshot = [[TRCanvasSnapshot alloc] initWithFrame: b];
  _snapshot.rep = rep;
  _snapshot.taken = _camera;
  _snapshot.now = _camera;
  [_world setHidden: YES];
  [self addSubview: _snapshot];
}

- (void)endMoving
{
  [_restTimer invalidate];
  _restTimer = nil;
  if (_snapshot == nil) return;
  [_snapshot removeFromSuperview];
  _snapshot = nil;
  [_world setHidden: NO];
  [self setNeedsDisplay: YES];
}

/* A wheel has no end: the gesture ends after a short rest. */
- (void)restSoon
{
  [_restTimer invalidate];
  _restTimer = [NSTimer scheduledTimerWithTimeInterval: 0.15 target: self selector: @selector(restTimer:) userInfo: nil repeats: NO];
}
- (void)restTimer:(NSTimer *)t { _restTimer = nil; [self endMoving]; }

- (void)scrollWheel:(NSEvent *)event
{
  CGFloat dx = [event deltaX], dy = [event deltaY];
  BOOL precise = NO;
  BOOL ended = NO;
#ifndef GNUSTEP
  precise = [event hasPreciseScrollingDeltas];
  dx = [event scrollingDeltaX];
  dy = [event scrollingDeltaY];
  ended = ([event phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0
          || ([event momentumPhase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
#endif
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger mods = [event modifierFlags];
  [self beginMoving];
  if (mods & (NSEventModifierFlagControl | NSEventModifierFlagCommand))
    {
      CGFloat lines = MAX(-10, MIN(10, precise ? dy / 10.0 : dy));
      if (lines != 0)
        {
          [self stopCameraGlide];
          [self zoomBy: pow(1.1, lines) aboutPoint: p];
          [self sendCameraActionZoomed: YES];
        }
    }
  else
    {
      CGFloat line = precise ? 1 : 10;
      if ((mods & NSEventModifierFlagShift) && dx == 0) { dx = dy; dy = 0; }
      if (dx != 0 || dy != 0)
        {
          [self stopCameraGlide];
          [self panBy: NSMakeSize(dx * line, dy * line)];
          [self sendCameraActionZoomed: NO];
        }
    }
  if (ended) [self endMoving]; else [self restSoon];
}

#ifndef GNUSTEP
- (void)magnifyWithEvent:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  [self beginMoving];
  [self stopCameraGlide];
  [self zoomBy: 1 + [event magnification] aboutPoint: p];
  [self sendCameraActionZoomed: YES];
  if ([event phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) { [self endMoving]; return; }
  [self restSoon];
}
#endif

- (void)mouseDown:(NSEvent *)event
{
  if (![self isBackgroundAt: [event locationInWindow]]) { [super mouseDown: event]; return; }
  _panning = YES;
  _lastDrag = [self convertPoint: [event locationInWindow] fromView: nil];
  [self stopCameraGlide];
}

- (void)mouseDragged:(NSEvent *)event
{
  if (!_panning) { [super mouseDragged: event]; return; }
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  [self beginMoving];
  [self panBy: NSMakeSize(p.x - _lastDrag.x, p.y - _lastDrag.y)];
  _lastDrag = p;
  [self sendCameraActionZoomed: NO];
}

- (void)mouseUp:(NSEvent *)event
{
  if (!_panning) { [super mouseUp: event]; return; }
  _panning = NO;
  [self endMoving];
}

@end
