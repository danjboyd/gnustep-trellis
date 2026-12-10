/* TRTransition.m - transitions between views (see TRTransition.h).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTransition.h"
#import "TRBoxView.h"

#ifdef GNUSTEP
#define TRTransitionOver NSCompositeSourceOver
#else
#define TRTransitionOver NSCompositingOperationSourceOver
#endif

/* The overlay: draws up to two pictures, each at a rect and an opacity. */
@interface TRTransitionOverlay : NSView <TRUnmanagedSubview>
@property (nonatomic, strong) NSBitmapImageRep *first, *second;
@property (nonatomic) NSRect firstRect, secondRect;
@property (nonatomic) CGFloat firstAlpha, secondAlpha;
@property (nonatomic) NSRect clip;   /* empty: none */
@end

@implementation TRTransitionOverlay
- (BOOL)isFlipped { return NO; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r
{
  if (!NSIsEmptyRect(_clip)) NSRectClip(_clip);
  if (_first && _firstAlpha > 0.001)
    [_first drawInRect: _firstRect fromRect: NSZeroRect operation: TRTransitionOver fraction: _firstAlpha respectFlipped: YES hints: nil];
  if (_second && _secondAlpha > 0.001)
    [_second drawInRect: _secondRect fromRect: NSZeroRect operation: TRTransitionOver fraction: _secondAlpha respectFlipped: YES hints: nil];
}
@end

static NSHashTable *gRunning;   /* windows with a transition */

/* A view's picture, even while hidden: shown for the capture with the
   window's flushing off, so the screen never sees it. */
static NSBitmapImageRep *TRPicture(NSView *v)
{
  BOOL wasHidden = [v isHidden];
#ifdef GNUSTEP
  /* GNUstep reads the picture back from the window: draw it there with
     flushing off. Cocoa draws the view straight into the bitmap, and the
     window isn't redrawn before the run loop turns. */
  NSWindow *w = [v window];
  if (wasHidden) [w disableFlushWindow];
#endif
  if (wasHidden) [v setHidden: NO];
  [v displayIfNeeded];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  if (rep) [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  if (wasHidden) [v setHidden: YES];
#ifdef GNUSTEP
  if (wasHidden) [w enableFlushWindow];
#endif
  return rep;
}

/* A view's rect in the overlay's coordinates (the window's content view). */
static NSRect TRRectIn(NSView *overlay, NSView *v)
{
  return [overlay convertRect: [v bounds] fromView: v];
}

static CGFloat TREaseInOut(CGFloat t) { return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2; }

static NSRect TRLerpRect(NSRect a, NSRect b, CGFloat t)
{
  return NSMakeRect(a.origin.x + (b.origin.x - a.origin.x) * t, a.origin.y + (b.origin.y - a.origin.y) * t,
                    a.size.width + (b.size.width - a.size.width) * t, a.size.height + (b.size.height - a.size.height) * t);
}

/* Runs one transition: a timer steps `step(t)` from 0 to 1, then `done`. */
@interface TRTransitionRun : NSObject
@property (nonatomic, strong) TRTransitionOverlay *overlay;
@property (nonatomic, copy) void (^step)(CGFloat t);
@property (nonatomic, copy) void (^done)(void);
@property (nonatomic) NSTimeInterval start, duration;
@property (nonatomic, strong) NSTimer *timer;
@property (nonatomic, weak) NSWindow *window;
@end

@implementation TRTransitionRun
- (void)go
{
  _start = [NSDate timeIntervalSinceReferenceDate];
  _timer = [NSTimer timerWithTimeInterval: 1.0 / 60 target: self selector: @selector(tick:) userInfo: nil repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: _timer forMode: NSDefaultRunLoopMode];
  [self tick: nil];
}
- (void)tick:(NSTimer *)t
{
  CGFloat k = _duration > 0 ? MIN(1, ([NSDate timeIntervalSinceReferenceDate] - _start) / _duration) : 1;
  if (_step) _step(TREaseInOut(k));
  [_overlay setNeedsDisplay: YES];
  if (k < 1) return;
  [_timer invalidate];
  _timer = nil;
  [_overlay removeFromSuperview];
  if (_window) [gRunning removeObject: _window];
  void (^d)(void) = _done;
  _done = nil;
  _step = nil;
  if (d) d();
}
@end

@implementation TRViewTransition

+ (NSView *)viewWithDataKey:(NSString *)key inView:(NSView *)root
{
  if (root == nil || key == nil) return nil;
  if ([[root tr_dataValueForName: @"key"] isEqualToString: key]) return root;
  for (NSView *s in [root subviews])
    {
      NSView *f = [self viewWithDataKey: key inView: s];
      if (f) return f;
    }
  return nil;
}

+ (BOOL)isRunningInWindow:(NSWindow *)window { return window && [gRunning containsObject: window]; }

+ (TRTransitionRun *)runInWindow:(NSWindow *)w duration:(NSTimeInterval)duration
{
  NSView *content = [w contentView];
  TRTransitionOverlay *o = [[TRTransitionOverlay alloc] initWithFrame: [content bounds]];
  [content addSubview: o positioned: NSWindowAbove relativeTo: nil];
  if (gRunning == nil) gRunning = [NSHashTable weakObjectsHashTable];
  [gRunning addObject: w];
  TRTransitionRun *run = [TRTransitionRun new];
  run.overlay = o;
  run.duration = duration;
  run.window = w;
  return run;
}

+ (void)morphFromView:(NSView *)from toView:(NSView *)to duration:(NSTimeInterval)duration
           completion:(void (^)(void))completion
{
  NSWindow *w = [from window];
  if (w == nil || [to window] != w || [TRBoxView reducesMotion] || duration <= 0)
    {
      [to setHidden: NO];
      if (completion) completion();
      return;
    }
  NSBitmapImageRep *a = TRPicture(from), *b = TRPicture(to);
  TRTransitionRun *run = [self runInWindow: w duration: duration];
  TRTransitionOverlay *o = run.overlay;
  NSRect ra = TRRectIn(o, from), rb = TRRectIn(o, to);
  BOOL toWasHidden = [to isHidden];
  [from setHidden: YES];
  [to setHidden: YES];
  o.first = a;
  o.second = b;
  run.step = ^(CGFloat t) {
    NSRect r = TRLerpRect(ra, rb, t);
    o.firstRect = r;
    o.secondRect = r;
    o.firstAlpha = 1 - t;
    o.secondAlpha = t;
  };
  __weak NSView *weakFrom = from, *weakTo = to;
  run.done = ^{
    [weakFrom setHidden: NO];
    [weakTo setHidden: NO];
    (void)toWasHidden;
    if (completion) completion();
  };
  [run go];
}

+ (BOOL)morphKey:(NSString *)key fromView:(NSView *)fromRoot toView:(NSView *)toRoot duration:(NSTimeInterval)duration
      completion:(void (^)(void))completion
{
  NSView *from = [self viewWithDataKey: key inView: fromRoot], *to = [self viewWithDataKey: key inView: toRoot];
  if (from == nil || to == nil) return NO;
  [self morphFromView: from toView: to duration: duration completion: completion];
  return YES;
}

+ (void)slideFromView:(NSView *)from toView:(NSView *)to forward:(BOOL)forward duration:(NSTimeInterval)duration
           completion:(void (^)(void))completion
{
  NSWindow *w = [from window];
  if (w == nil || [to window] != w || [TRBoxView reducesMotion] || duration <= 0)
    {
      [from setHidden: YES];
      [to setHidden: NO];
      if (completion) completion();
      return;
    }
  NSBitmapImageRep *a = TRPicture(from), *b = TRPicture(to);
  TRTransitionRun *run = [self runInWindow: w duration: duration];
  TRTransitionOverlay *o = run.overlay;
  NSRect ra = TRRectIn(o, from);
  /* Forward: the old view leaves toward the leading edge (left in a
     left-to-right layout) and the new one comes in from the trailing. */
  BOOL rtl = [from isKindOfClass: [TRBoxView class]] && ((TRBoxView *)from).inheritedLayoutDirection == TRDirectionRTL;
  CGFloat dir = (forward ? -1 : 1) * (rtl ? -1 : 1);
  CGFloat W = NSWidth(ra);
  o.clip = ra;
  [from setHidden: YES];
  [to setHidden: YES];
  o.first = a;
  o.second = b;
  o.firstAlpha = 1;
  o.secondAlpha = 1;
  run.step = ^(CGFloat t) {
    o.firstRect = NSOffsetRect(ra, dir * W * t, 0);
    o.secondRect = NSOffsetRect(ra, -dir * W * (1 - t), 0);
  };
  __weak NSView *weakFrom = from, *weakTo = to;
  run.done = ^{
    [weakFrom setHidden: YES];
    [weakTo setHidden: NO];
    if (completion) completion();
  };
  [run go];
}

@end
