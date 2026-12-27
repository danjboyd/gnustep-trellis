/* TRScrollMirror+Internal.h - the vertical scroller on the left in
   right-to-left scroll views (Trellis-internal, not installed).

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

#endif
