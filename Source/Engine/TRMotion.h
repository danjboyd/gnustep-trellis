/* TRMotion.h - CSS transition: declarations and timing (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRMOTION_H
#define TRELLIS_TRMOTION_H

#import <Foundation/Foundation.h>

/* cubic-bezier(x1, y1, x2, y2), or a spring (since 0.21) with a bounce from
   0 (none) to below 1. All doubles: compared byte by byte. */
typedef struct { double x1, y1, x2, y2; double spring, bounce; } TRTiming;

/* The output (0 at 0, 1 at 1) for a part t of the time. */
double TRTimingAt(TRTiming f, double t);
/* What a speed at the start adds, at a part t of the time: of a spring,
   times the speed (per the whole time). 0 at both ends, and for a curve. */
double TRTimingPush(TRTiming f, double t);
/* linear, ease, ease-in, ease-out, ease-in-out, cubic-bezier(), -tr-spring
   or -tr-spring(bounce); NO for anything else. */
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
/* ...and view-transition-name in one. */
extern BOOL gTRNamesSeen;
BOOL TRTransitionNameIsValid(NSString *value);

/* `transition` as its four longhands' values, nil when it isn't valid. */
NSDictionary<NSString *, NSString *> *TRTransitionLonghands(NSString *value);
/* Whether a longhand's value is valid. */
BOOL TRTransitionValueIsValid(NSString *longhand, NSString *value);
/* A style's transitions, nil for none. */
NSArray<TRTransitionItem *> *TRTransitionItems(NSDictionary *declarations);
/* The same with a transition from code under them (nil: none): what the
   style says of a property goes before it, and `transition: none` keeps
   it out. */
NSArray<TRTransitionItem *> *TRTransitionItemsOver(NSDictionary *declarations, TRTransitionItem *given);
BOOL TRTransitionIsNone(NSDictionary *declarations);
/* "250ms ease-out 100ms" as one for all properties, nil if it isn't. */
TRTransitionItem *TRTransitionFromTiming(NSString *timing);
/* -tr-content-transition: none, or numeric with a time (250ms), a curve
   (ease-out) and a delay. NO for anything else; *out is nil for none. */
BOOL TRContentTransition(NSString *css, TRTransitionItem **out);
/* The entry for a property (the last that names it, one of its shorthands
   or all), nil for none. */
TRTransitionItem *TRTransitionFor(NSArray<TRTransitionItem *> *items, NSString *property);

/* ---- animation and @keyframes ---- */

/* One step of an @keyframes. */
@interface TRKeyframe : NSObject
{
@public
  double at;                           /* 0 to 1 */
  NSDictionary *declarations;          /* as TRStyle's otherDeclarations */
  TRTiming timing;                     /* on the way to the next one... */
  BOOL timed;                          /* ...when it says one */
  NSArray<NSString *> *names;          /* the properties as written, for lint */
}
@end

/* One entry of an animation list, with its frames. */
@interface TRAnimationItem : NSObject
{
@public
  NSString *name;
  double duration, delay, count;       /* count: INFINITY for infinite */
  TRTiming timing;
  BOOL reversed, alternates;           /* animation-direction */
  BOOL holdsBefore, holdsAfter;        /* animation-fill-mode */
  BOOL paused;
  NSArray<TRKeyframe *> *frames;       /* by time */
}
@end

/* The property a style carries its animations' frames in, put there by the
   document its rules are from, and one @keyframes as text for it. */
extern NSString *const TRKeyframesProperty;
NSString *TRKeyframesText(NSString *name, NSArray<NSArray *> *steps);   /* steps: @[ @(at), declarations ] */
NSString *TRKeyframesJoin(NSArray<NSString *> *texts);
NSArray<TRKeyframe *> *TRKeyframesNamed(NSString *name, NSString *text);
/* Declarations by name, as written. */
NSDictionary<NSString *, NSString *> *TRMotionDeclarations(NSString *text);

NSDictionary<NSString *, NSString *> *TRAnimationLonghands(NSString *value);
BOOL TRAnimationValueIsValid(NSString *longhand, NSString *value);
/* The names in an animation or animation-name value. */
NSArray<NSString *> *TRAnimationNames(NSDictionary *declarations);
/* A style's animations that have frames, nil for none. */
NSArray<TRAnimationItem *> *TRAnimationItems(NSDictionary *declarations);

/* What a name in transition-property does: it's painted from one value to
   the other, or the box glides to its new frame, or nothing. */
typedef NS_ENUM(NSInteger, TRMotionKind) { TRMotionNone, TRMotionPaint, TRMotionLayout };
TRMotionKind TRMotionKindOf(NSString *property);

#endif
