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

   Children are dragged, clicked and selected through the delegate (the
   owner, when it adopts TRCanvasDelegate): see TRCanvasDrag. A press on
   a control inside a child (a button, an editable field) goes to the
   control.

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

@class TRCanvasView;

/* Where an overlay sits on its anchor child: a corner, an edge's middle,
   or the centre. The overlay's centre goes there, plus the offset. */
typedef NS_ENUM(NSInteger, TRCanvasAnchor) {
  TRCanvasAnchorTopLeft,
  TRCanvasAnchorTop,
  TRCanvasAnchorTopRight,
  TRCanvasAnchorLeft,
  TRCanvasAnchorCenter,
  TRCanvasAnchorRight,
  TRCanvasAnchorBottomLeft,
  TRCanvasAnchorBottom,
  TRCanvasAnchorBottomRight
};

typedef NS_ENUM(NSInteger, TRCanvasDragPhase) {
  TRCanvasDragPhaseBegan,
  TRCanvasDragPhaseChanged,
  TRCanvasDragPhaseEnded,
  TRCanvasDragPhaseCancelled
};

/* A guide shown while dragging: a line in world coordinates where the
   dragged children's edge or centre lines up with a sibling's. */
@interface TRCanvasGuide : NSObject
@property (nonatomic, readonly) BOOL vertical;       /* YES: x = position */
@property (nonatomic, readonly) CGFloat position;
@property (nonatomic, readonly) CGFloat from, to;    /* the line's extent along it */
@property (nonatomic, readonly, copy) NSString *siblingKey;
@end

/* One drag of children (the selection, or the child under the pointer). */
@interface TRCanvasDrag : NSObject
@property (nonatomic, readonly) TRCanvasDragPhase phase;
/* The child under the pointer when the drag began, and every child that
   moves with it (the selection, that child first). */
@property (nonatomic, readonly, copy) NSString *key;
@property (nonatomic, readonly, copy) NSArray<NSString *> *keys;
/* Where each would go: key -> NSValue (point), world coordinates, after
   the snap grid and the guides. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSValue *> *proposedPositions;
@property (nonatomic, readonly) NSPoint proposedPosition;   /* key's */
/* Where each was when the drag began. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSValue *> *startPositions;
/* NO when Option (Alt) was held, or nothing snapped. */
@property (nonatomic, readonly) BOOL snapped;
@property (nonatomic, readonly, copy) NSArray<TRCanvasGuide *> *guides;
/* The topmost child under the pointer that isn't being dragged (a card
   dropped on another, or on a group behind it), or nil. */
@property (nonatomic, readonly, copy, nullable) NSString *dropTargetKey;
@end

@protocol TRCanvasDelegate <NSObject>
@optional
/* Without a delegate that answers YES, children can't be dragged: only
   the app decides what moves. Began: YES starts it. Changed: YES moves
   the children to the proposed positions now (live), NO leaves them.
   Ended: YES keeps them there, NO glides them back. Cancelled: they go
   back; the answer is ignored. */
- (BOOL)canvas:(TRCanvasView *)canvas shouldApplyDrag:(TRCanvasDrag *)drag;
/* A click (no drag) on a child, or on the background (key nil). */
- (void)canvas:(TRCanvasView *)canvas didClickKey:(nullable NSString *)key event:(NSEvent *)event;
/* Whether the child under a drag takes the drop (the target's hover
   look). Default: every child does. */
- (BOOL)canvas:(TRCanvasView *)canvas canDropKeys:(NSArray<NSString *> *)keys onKey:(NSString *)target;
- (void)canvasSelectionDidChange:(TRCanvasView *)canvas;
/* A click on a connector. */
- (void)canvas:(TRCanvasView *)canvas didClickConnectorKey:(NSString *)key;
@end

@class TRMarkupDocument, TRMarkupElement;

/* A canvas with many children (since 0.14): the app supplies keys,
   world frames and templates, and only the items near the view get
   views (the visible world rect plus overscan), reused per template as
   the camera moves. A realized item is an ordinary child: it drags,
   selects and carries overlays like one. */
@protocol TRCanvasDataSource <NSObject>
- (NSInteger)numberOfItemsInCanvas:(TRCanvasView *)canvas;
- (NSString *)canvas:(TRCanvasView *)canvas keyForItemAtIndex:(NSInteger)index;
/* World coordinates; the size is the view's. */
- (NSRect)canvas:(TRCanvasView *)canvas frameForItemAtIndex:(NSInteger)index;
/* Fill a view made from the item's template. A reused view still holds
   the last item's content: set everything the template shows. */
- (void)canvas:(TRCanvasView *)canvas configureView:(NSView *)view forItemAtIndex:(NSInteger)index;
@optional
/* The template (or factory) name; default: defaultTemplate. */
- (nullable NSString *)canvas:(TRCanvasView *)canvas templateForItemAtIndex:(NSInteger)index;
@end

/* A view in the canvas (a child, an overlay, or one the app added over
   the canvas) that takes presses itself, as a control does, rather than
   the canvas taking them to drag and select: a drawing overlay, say.
   Presses on its subviews are its own too. To let presses through while
   it's idle (no drawing tool on), have its -hitTest: return nil then, as
   in AppKit: the press goes to what's under it (a child's control, or
   the canvas). Since 0.14. */
@protocol TRCanvasPressTaking
@end

@interface TRCanvasView : NSView

/* Camera. Setting it clamps the scale to minZoom...maxZoom. */
@property (nonatomic) TRCanvasCamera camera;
- (void)setCamera:(TRCanvasCamera)camera animated:(BOOL)animated;
/* For subclasses: called after every camera change has been applied, so
   at each step of a glide (-setCamera:animated:, -zoomToFitKey:animated:),
   at each pan and zoom (input, -panBy:, -zoomBy:aboutPoint:) and when the
   canvas is resized. Also called once from the initializer, before a
   subclass's own initialization runs. Does nothing by default; a
   subclass needn't call super. Since 0.14. */
- (void)cameraDidChange;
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
/* Overlays: a child placed on another child's edge or corner (a pin, a
   token, a presence avatar), taking no room and moving with it. In
   markup: anchor="c17" anchor-at="top-right" anchor-offset="-6px 6px"
   (x then y; one value for both), and anchor-scale="none" to keep its
   size on screen while the canvas zooms (the offset is then in screen
   points, else world units). An overlay can be any element (a <label>
   too). It hides while its anchor is missing or hidden. Overlays aren't
   dragged, marquee-selected, snapped to or dropped on; a click on one is
   reported with its key. */
- (void)addOverlayView:(NSView *)view forKey:(NSString *)key anchorKey:(NSString *)anchorKey
                    at:(TRCanvasAnchor)at offset:(NSPoint)offset scalesWithCanvas:(BOOL)scales;
- (nullable NSString *)anchorKeyForKey:(NSString *)key;
/* z-index among the canvas's children (and among overlays that keep
   their screen size, which are always above). Default 0, and 1 for an
   overlay; equal ones stay in the order they were added. */
- (void)setZIndex:(NSInteger)z forKey:(NSString *)key;
/* A child that ignores the mouse: presses, clicks and drags go to what is
   under it, or to the background (a scrim behind a few raised children);
   a marquee and drops pass it by too. */
- (void)setIgnoresMouse:(BOOL)ignores forKey:(NSString *)key;
- (BOOL)ignoresMouseForKey:(NSString *)key;
- (NSInteger)zIndexForKey:(NSString *)key;

/* Connectors (since 0.14): an arrow from one child's edge to another's,
   along the line between their centres, under the children, redrawn as
   either moves. In markup: <connector from="c3" to="c9" action="openLink:"
   style="border-style: dashed; border-color: GrayText; border-width: 1.5px"/>
   (data-key or id names it). The width stays the same on screen while
   zooming. A click within a few screen points of one sends its action
   (to the target, the canvas as sender, clickedConnectorKey set) and
   tells the delegate. */
- (void)addConnectorFrom:(NSString *)fromKey to:(NSString *)toKey forKey:(NSString *)key
                   dashed:(BOOL)dashed colour:(nullable NSColor *)colour width:(CGFloat)width action:(nullable SEL)action;
- (void)removeConnectorForKey:(NSString *)key;
@property (nonatomic, readonly) NSArray<NSString *> *connectorKeys;
/* The connector at a point in the canvas's coordinates (nil: none). */
- (nullable NSString *)connectorKeyAtCanvasPoint:(NSPoint)p;
/* The endpoints of a connector in world coordinates, as drawn now. */
- (BOOL)getConnectorStart:(NSPoint *)start end:(NSPoint *)end forKey:(NSString *)key;
@property (nonatomic, readonly, nullable) NSString *clickedConnectorKey;

/* The topmost child at a point in the canvas's coordinates (nil: the
   background). */
- (nullable NSString *)keyAtCanvasPoint:(NSPoint)p;
/* The child's world frame (NSZeroRect: none). */
- (NSRect)frameForKey:(NSString *)key;

/* Selection: a click selects a child, Shift-click adds or removes it, a
   click on the background clears it, and a marquee (a background drag
   with Shift held, or any background drag with backgroundDragSelects)
   selects the children it touches. Each selected child gets a ring
   (--tr-canvas-selection). Setting it doesn't tell the delegate. */
@property (nonatomic, copy) NSArray<NSString *> *selectedKeys;
@property (nonatomic) BOOL backgroundDragSelects;   /* background-drag="select"; default pan */
/* snap-grid= (world units; 0 off): a drag's proposed positions are
   snapped to it, and the grid is drawn faintly while dragging. */
@property (nonatomic) CGFloat snapGrid;
/* Alignment guides while dragging (snap-guides="no" turns them off):
   within a few screen points of a sibling's left, centre or right (top,
   middle or bottom), the drag snaps to it and a --tr-guide line shows. */
@property (nonatomic) BOOL snapsToGuides;   /* default YES */
@property (nonatomic, weak, nullable) id<TRCanvasDelegate> delegate;
/* The drag in progress (nil when none). */
@property (nonatomic, readonly, nullable) TRCanvasDrag *currentDrag;
/* The world rect a marquee covers while one is drawn (NSZeroRect: none). */
@property (nonatomic, readonly) NSRect marqueeRect;

/* zoom-action= / pan-action=: sent to the target with the canvas as the
   sender, after the camera changed (from input, or -zoomToFitKey:). */
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL zoomAction;
@property (nonatomic, nullable) SEL panAction;

/* Virtual items (TRCanvasDataSource). Setting a data source loads it;
   -reloadData after the items change (count, keys, frames), and
   -reloadItemsForKeys: when only their content did. Templates come from
   <template id="..."> children of <canvas> (the first is the default),
   or from factories. Items with views come and go as the camera moves;
   their keys work everywhere a key does (frameForKey:, zoomToFitKey:,
   selectedKeys, anchor=), realized or not. */
@property (nonatomic, weak, nullable) id<TRCanvasDataSource> dataSource;
- (void)reloadData;
- (void)reloadItemsForKeys:(NSArray<NSString *> *)keys;
- (void)registerTemplateElement:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)document;
- (void)registerViewFactory:(NSView *(^)(void))factory forTemplate:(NSString *)name;
@property (nonatomic, copy, nullable) NSString *defaultTemplate;
/* Beyond the visible rect, in screen points (default 200). */
@property (nonatomic) CGFloat overscan;
@property (nonatomic, readonly) NSArray<NSString *> *realizedKeys;
@property (nonatomic, readonly) NSUInteger pooledViewCount;
@property (nonatomic, readonly) NSInteger virtualItemCount;

/* Zoom-level styles: @zoom (max-scale: 0.4) { ... } and
   @zoom (min-scale: 1.6) { ... } apply inside the canvas's children while
   the camera's scale is within them (paint and display changes: a child
   lays itself out again at a crossing, never the canvas). Children
   re-evaluate only when the scale crosses a threshold.
   zoom-threshold-action= is sent to the target (the canvas as sender)
   once per threshold crossed, with crossedThreshold set; the thresholds
   are the children's @zoom values plus zoom-thresholds="0.4, 1.6". */
@property (nonatomic, nullable) SEL zoomThresholdAction;
@property (nonatomic, copy) NSArray<NSNumber *> *extraZoomThresholds;
@property (nonatomic, readonly) NSArray<NSNumber *> *zoomThresholds;   /* ascending */
@property (nonatomic, readonly) CGFloat crossedThreshold;
/* YES when the last crossing went down through it (zooming out). */
@property (nonatomic, readonly) BOOL crossedZoomingOut;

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
