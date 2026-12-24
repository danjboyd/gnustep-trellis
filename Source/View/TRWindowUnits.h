/* Window frames in their own units. On GNUstep at a scale factor
   (-GSScaleFactor 2) a window's frame and screen rects are device pixels
   while views are in points: a frame sized in points comes out half size
   at 2x. Cocoa's frames are in points. Private: not installed. */
#ifndef TR_WINDOW_UNITS_H
#define TR_WINDOW_UNITS_H
#import <AppKit/AppKit.h>

/* Frame units per point: 2 at -GSScaleFactor 2 on GNUstep, else 1. */
static inline CGFloat TRWindowFrameScale(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

/* A size in points as a frame size for window w (a borderless window's
   frame is its content). */
static inline NSSize TRFrameSizeForPoints(NSWindow *w, NSSize points)
{
  CGFloat k = TRWindowFrameScale(w);
  return NSMakeSize(points.width * k, points.height * k);
}

/* A view's rect on screen, in frame units. */
static inline NSRect TRViewRectOnScreen(NSView *v, NSRect r)
{
  NSWindow *w = [v window];
  NSRect base = [v convertRect: r toView: nil];
  return w ? [w convertRectToScreen: base] : base;
}
#endif
