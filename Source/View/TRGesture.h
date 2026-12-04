/* TRGesture.h - zoom and pan gestures on a box (since 0.13).

   A <row>, <column> or <box> with zoom-action= or pan-action= (or a
   TRBoxView with zoomAction / panAction set) sends that action, with a
   TRGesture as the sender, for:

     zoom   a trackpad pinch (AppKit), or the scroll wheel with Ctrl (or
            Command) held;
     pan    a scroll along the box's gesture axis (gesture-axis=
            "horizontal", the default, or "vertical"): a two-finger swipe,
            a tilt wheel, or the wheel with Shift held (horizontal axis);
            or a drag on the box's background (not on a control).

   Trellis reports raw deltas: it knows nothing of what the box shows. The
   app changes its content (new children, new flex weights) and lays out;
   a -tr-layout-transition on the box animates that, and a child with the
   same data-key as one it replaced moves from where that one was.

   Scrolling across the gesture axis is left alone: a scroll view inside
   the box still scrolls, and so does one around it. Momentum after a
   swipe is not reported (the gesture ends when the fingers lift).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRGESTURE_H
#define TRELLIS_TRGESTURE_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRGestureKind) {
  TRGestureKindZoom,
  TRGestureKindPan
};

/* Every gesture is began, any number of changed, then ended. A scroll
   wheel has no phases of its own: its gesture begins at the first notch
   and ends a moment (0.3s) after the last. */
typedef NS_ENUM(NSInteger, TRGesturePhase) {
  TRGesturePhaseBegan,
  TRGesturePhaseChanged,
  TRGesturePhaseEnded
};

typedef NS_ENUM(NSInteger, TRGestureAxis) {
  TRGestureAxisHorizontal,
  TRGestureAxisVertical
};

@interface TRGesture : NSObject
@property (nonatomic, readonly) TRGestureKind kind;
@property (nonatomic, readonly) TRGesturePhase phase;
/* Zoom: this event's factor, multiplicative; above 1 zooms in (1 on an
   ended event, and for pans). */
@property (nonatomic, readonly) CGFloat zoomFactor;
/* Pan: this event's distance along the axis, in points, the way the
   content should follow: positive is a drag (or a natural-scrolling
   swipe) to the right, or down on the vertical axis (0 on an ended
   event, and for zooms). */
@property (nonatomic, readonly) CGFloat panDelta;
/* Pan, on ended: points per second at release, when known (a drag), else 0. */
@property (nonatomic, readonly) CGFloat velocity;
/* The pointer, in the box's coordinates. */
@property (nonatomic, readonly) NSPoint locationInView;
/* The data-key of the box's child under the pointer (nil: none, or no
   data-key). Read at the event, before the app re-lays out. */
@property (nonatomic, readonly, copy, nullable) NSString *childKey;
/* The box, and the event (nil for an ended event a wheel's pause made). */
@property (nonatomic, readonly, weak, nullable) NSView *view;
@property (nonatomic, readonly, nullable) NSEvent *event;
@end

/* data-NAME="value" on any element (since 0.13): a value the app reads
   back from the view (a key for what a child shows). Code-built views
   can set them too. */
@interface NSView (TRDataValues)
- (nullable NSString *)tr_dataValueForName:(NSString *)name TR_SWIFT_NAME(trellisDataValue(forName:));
- (void)tr_setDataValue:(nullable NSString *)value forName:(NSString *)name TR_SWIFT_NAME(trellisSetDataValue(_:forName:));
@end

TR_ASSUME_NONNULL_END

#endif
