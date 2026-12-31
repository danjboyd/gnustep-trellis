/* TRRollingCell.h - a label's cell, whose numbers can roll
   (-tr-content-transition: numeric; not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRROLLINGCELL_H
#define TRELLIS_TRROLLINGCELL_H

#import <AppKit/AppKit.h>
#import "TRMotion.h"

/* The time animations go by; a test may set it (TRBoxView.m). */
NSTimeInterval TRAnimationClock(void);

@class TRRoll;

#ifdef GNUSTEP
/* Whether text drawn here now uses screen fonts (TRLoader.m). */
BOOL TRScreenFontsNow(void);
#endif

@interface TRRollingCell : NSTextFieldCell
{
  NSString *_trSeen;     /* the text at the last layout */
  TRRoll *_trRoll;
}
/* The text now against the one at the last layout. A roll that starts
   takes `item`'s time (nil: none does); returns when it's over, or 0. */
- (NSTimeInterval)tr_settleText:(TRTransitionItem *)item at:(NSTimeInterval)clock;
/* Draws the text on its way. NO when it isn't: draw it as ever. */
- (BOOL)tr_drawRollIn:(NSRect)rect;
/* The characters on their way, for tests: how many lines' heights the ones
   that come are from their place (0: none are). */
- (double)trellisRollOffset;
@end

#endif
