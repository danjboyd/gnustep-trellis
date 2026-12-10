/* TRCanvasView.h - <canvas>: children placed by hand in a pannable,
   zoomable world (since 0.14).

   Each child sits at an x,y the app gives it, in world coordinates (y
   down, like the box model), at its own size, and lays out its own
   content. A camera (an offset and a scale) is applied as a view
   transform: panning and zooming never lay the children out again, and
   moving one child (-setPosition:forKey:) lays out nothing.

     <canvas id="table" min-zoom="0.1" max-zoom="2" zoom-action="zoomed:" pan-action="panned:">
       <column data-key="c17" style="left: 420px; top: 96px; width: 180px; height: 240px"> … </column>
     </canvas>

   A markup child is a <row>, <column>, <box> or a registered element; its
   key is its data-key (else its id), its position its left and top, and
   its size its width and height (else what its content needs). From code,
   any view: -addChildView:forKey:position:.

   Input: two-finger scrolling and the wheel pan on both axes at once
   (Shift turns a wheel's vertical scroll sideways); a drag on the
   background pans; a pinch, or the wheel with Ctrl (or Command), zooms
   about the pointer. zoom-action= and pan-action= go to the owner (the
   gesture target) with the canvas as the sender, after the camera moved.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRCANVASVIEW_H
#define TRELLIS_TRCANVASVIEW_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

/* The world point at the canvas's top-left corner, and the scale (2 is
   twice the size on screen). */
typedef struct {
  NSPoint offset;
  CGFloat scale;
} TRCanvasCamera;

static inline TRCanvasCamera TRMakeCanvasCamera(CGFloat x, CGFloat y, CGFloat scale)
{
  TRCanvasCamera c = { { x, y }, scale };
  return c;
}

@interface TRCanvasView : NSView

/* Camera. Setting it clamps the scale to minZoom...maxZoom. */
@property (nonatomic) TRCanvasCamera camera;
- (void)setCamera:(TRCanvasCamera)camera animated:(BOOL)animated;
@property (nonatomic) CGFloat minZoom;   /* default 0.1 */
@property (nonatomic) CGFloat maxZoom;   /* default 4 */
/* The world rect the canvas shows. */
@property (nonatomic, readonly) NSRect visibleWorldRect;
/* Pan and zoom the way input does: by screen points, and by a factor
   about a point in the canvas's own coordinates (the pointer). */
- (void)panBy:(NSSize)screenDelta;
- (void)zoomBy:(CGFloat)factor aboutPoint:(NSPoint)canvasPoint;
/* Pan and zoom so the child fills the canvas, with a margin (animated
   unless the system reduces motion). NO if there's no such child. */
- (BOOL)zoomToFitKey:(NSString *)key;
- (BOOL)zoomToFitKey:(NSString *)key animated:(BOOL)animated;
/* Everything: every child in view. */
- (void)zoomToFitAllAnimated:(BOOL)animated;
- (NSPoint)worldPointForCanvasPoint:(NSPoint)p;
- (NSPoint)canvasPointForWorldPoint:(NSPoint)p;

/* Children, by key. A view added from code keeps its frame size (a
   TRBoxView with no size gets what its content needs) and is laid out by
   itself, once. */
- (void)addChildView:(NSView *)view forKey:(NSString *)key position:(NSPoint)position;
- (void)removeChildForKey:(NSString *)key;
- (nullable NSView *)childViewForKey:(NSString *)key;
@property (nonatomic, readonly) NSArray<NSString *> *childKeys;   /* back to front */
- (NSPoint)positionForKey:(NSString *)key;
/* Moves one child; nothing lays out. Animated: a glide (none when the
   system reduces motion). */
- (void)setPosition:(NSPoint)position forKey:(NSString *)key;
- (void)setPosition:(NSPoint)position forKey:(NSString *)key animated:(BOOL)animated;
/* A child's content changed its size: measure it again (a TRBoxView
   without a fixed size) and lay it out. */
- (void)invalidateSizeForKey:(NSString *)key;
/* The child's world frame (NSZeroRect: none). */
- (NSRect)frameForKey:(NSString *)key;

/* zoom-action= / pan-action=: sent to the target with the canvas as the
   sender, after the camera changed (from input, or -zoomToFitKey:). */
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL zoomAction;
@property (nonatomic, nullable) SEL panAction;

/* camera-snapshot="moving": while a pinch or pan runs, draw a picture of
   the canvas taken when it started, scaled, and the real views again
   when it ends. For slow machines with many children; off by default. */
@property (nonatomic) BOOL snapshotsWhileMoving;

/* Painted under the children (background-color on <canvas>); nil: none. */
@property (nonatomic, copy, nullable) NSColor *backgroundColor;

/* The view the children are in (world coordinates, flipped). */
@property (nonatomic, readonly) NSView *worldView;

@end

TR_ASSUME_NONNULL_END

#endif
