/* TRMotion.h - CSS transition: declarations and timing (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRMOTION_H
#define TRELLIS_TRMOTION_H

#import <Foundation/Foundation.h>

/* cubic-bezier(x1, y1, x2, y2). */
typedef struct { double x1, y1, x2, y2; } TRTiming;

/* The output (0 at 0, 1 at 1) for a part t of the time. */
double TRTimingAt(TRTiming f, double t);
/* linear, ease, ease-in, ease-out, ease-in-out or cubic-bezier(); NO for
   anything else. */
BOOL TRTimingFromString(NSString *s, TRTiming *out);

/* One entry of a transition list. */
@interface TRTransitionItem : NSObject
{
@public
  NSString *property;        /* as written, lower case; "all" */
  double duration, delay;    /* seconds; the delay may be negative */
  TRTiming timing;
}
@end

/* YES once a style in this process had a transition: without one, nobody
   has to look for them. */
extern BOOL gTRTransitionsSeen;

/* `transition` as its four longhands' values, nil when it isn't valid. */
NSDictionary<NSString *, NSString *> *TRTransitionLonghands(NSString *value);
/* Whether a longhand's value is valid. */
BOOL TRTransitionValueIsValid(NSString *longhand, NSString *value);
/* A style's transitions, nil for none. */
NSArray<TRTransitionItem *> *TRTransitionItems(NSDictionary *declarations);
/* The entry for a property (the last that names it, one of its shorthands
   or all), nil for none. */
TRTransitionItem *TRTransitionFor(NSArray<TRTransitionItem *> *items, NSString *property);

/* What a name in transition-property does: it's painted from one value to
   the other, or the box glides to its new frame, or nothing. */
typedef NS_ENUM(NSInteger, TRMotionKind) { TRMotionNone, TRMotionPaint, TRMotionLayout };
TRMotionKind TRMotionKindOf(NSString *property);

#endif
