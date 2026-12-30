/* TRScrollMirror+Internal.h - Trellis scroll views' parts: the vertical
   scroller on the left in right to left, and the clip view, scrollers and
   scroll origin on whole device pixels at a fractional scale factor
   (Trellis-internal, not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRSCROLLMIRROR_INTERNAL_H
#define TRELLIS_TRSCROLLMIRROR_INTERNAL_H

#import <AppKit/AppKit.h>
#import "TRBoxView.h"

/* gnustep-gui's -tile puts the vertical scroller on the right in the
   Macintosh and Windows interface styles (Trellis's default), on the
   left in NeXT's, whatever the direction.
   Called after [super tile] in a right-to-left scroll view, this mirrors
   the clip view and scrollers across the view: the vertical scroller goes
   to the left edge, the clip view beside it, and a horizontal scroller
   starts after the corner. Cocoa mirrors by itself (the view's
   userInterfaceLayoutDirection, which -tr_setRightToLeft: sets), so this
   does nothing there. */
static inline void TRMirrorScrollPartsIfRightToLeft(NSScrollView *sv)
{
#ifdef GNUSTEP
  NSScroller *vs = [sv verticalScroller];
  if (![sv hasVerticalScroller] || vs == nil || [vs isHidden] || [vs superview] != sv
      || ![sv tr_isRightToLeft])
    return;
  NSRect b = [sv bounds];
  /* Already on the left (gnustep-gui's NeXT interface style puts it
     there): nothing to do. */
  if (NSMidX([vs frame]) < NSMidX(b)) return;
  CGFloat minX = NSMinX(b), maxX = NSMaxX(b);
  NSView *parts[3] = { [sv contentView], vs, [sv hasHorizontalScroller] ? [sv horizontalScroller] : nil };
  for (int i = 0; i < 3; i++)
    {
      NSView *p = parts[i];
      if (p == nil || [p superview] != sv) continue;
      NSRect f = [p frame];
      f.origin.x = minX + (maxX - NSMaxX(f));
      [p setFrame: f];
    }
#else
  (void)sv;
#endif
}

/* Scroll origins on whole device pixels from the document's origin
   (GNUstep). gnustep-gui's -constrainScrollPoint: rounds the origin to a
   whole pixel in the window, relative to the current origin: with the
   clip view between pixels (at 1.5x its own 19 pt scroller is 28.5
   pixels) each constraint moved a scroll at 400 on by a third of a point
   (401.67 after a few layouts), and an unscrolled view sat a third of a
   point (or 1e-14) off 0. TRClipView keeps gnustep-gui's limits and
   rounds on the document's grid instead: a scroll that is a whole number
   of pixels stays put, whatever the clip view's frame. */
#ifdef GNUSTEP
@interface TRClipView : NSClipView
@end

/* At a fractional scale (1.5x) gnustep-gui's scroller draws edges
   between pixels that it doesn't cover fully, yet says it is opaque: each
   redraw of its knob slot blended those edges again over the last
   (darker than a fresh render: REPAINT at 1.5x). TRScroller says it isn't
   opaque there, so what is under it redraws first. */
@interface TRScroller : NSScroller
@end

/* Before -setDocumentView:. */
static inline void TRUsePixelClipView(NSScrollView *sv)
{
  /* A new clip view draws its background: keep what the scroll view was
     set to (a <scroll> is transparent unless it has a background). */
  BOOL draws = [sv drawsBackground];
  NSColor *bg = [sv backgroundColor];
  [sv setContentView: [[TRClipView alloc] initWithFrame: [[sv contentView] frame]]];
  if (bg) [sv setBackgroundColor: bg];
  [sv setDrawsBackground: draws];
  /* gnustep-gui adds a new scroller to the view only from
     -setHasVerticalScroller: (and horizontal): say it again. */
  BOOL hv = [sv hasVerticalScroller], hh = [sv hasHorizontalScroller];
  [sv setVerticalScroller: [[TRScroller alloc] initWithFrame: NSMakeRect(0, 0, [NSScroller scrollerWidth], 100)]];
  [sv setHorizontalScroller: [[TRScroller alloc] initWithFrame: NSMakeRect(0, 0, 100, [NSScroller scrollerWidth])]];
  [sv setHasVerticalScroller: !hv];
  [sv setHasVerticalScroller: hv];
  [sv setHasHorizontalScroller: !hh];
  [sv setHasHorizontalScroller: hh];
}
#endif

/* The clip view's and scrollers' frames on whole device pixels
   (GNUstep), last in -tile: off them, the document draws between pixels
   (blurred text at 1.5x), and a scroller's anti-aliased edge darkened
   each time part of it redrew over itself (REPAINT at 1.5x). Edges round
   to the nearest pixel, so neighbours keep meeting. */
static inline void TRSnapViewToDevicePixels(NSScrollView *sv, NSView *v)
{
#ifdef GNUSTEP
  if (v == nil || [v superview] != sv || [v isHidden]) return;
  NSRect f = [v frame];
  NSRect d = [sv convertRect: f toView: nil];
  NSRect r = NSMakeRect(round(NSMinX(d)), round(NSMinY(d)), 0, 0);
  r.size.width = MAX(0, round(NSMaxX(d)) - NSMinX(r));
  r.size.height = MAX(0, round(NSMaxY(d)) - NSMinY(r));
  if (NSEqualRects(r, d)) return;
  NSRect g = [sv convertRect: r fromView: nil];
  if (fabs(NSMinX(g) - NSMinX(f)) <= 1 && fabs(NSMinY(g) - NSMinY(f)) <= 1
      && fabs(NSWidth(g) - NSWidth(f)) <= 2 && fabs(NSHeight(g) - NSHeight(f)) <= 2)
    [v setFrame: g];
#else
  (void)sv; (void)v;
#endif
}

static inline void TRSnapClipViewToDevicePixels(NSScrollView *sv)
{
#ifdef GNUSTEP
  if ([sv window] == nil) return;
  TRSnapViewToDevicePixels(sv, [sv contentView]);
  if ([sv hasVerticalScroller]) TRSnapViewToDevicePixels(sv, [sv verticalScroller]);
  if ([sv hasHorizontalScroller]) TRSnapViewToDevicePixels(sv, [sv horizontalScroller]);
#else
  (void)sv;
#endif
}

#endif
