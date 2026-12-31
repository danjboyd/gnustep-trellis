/* TRValueControls.h - what <stepper> and <color-well> create (since 0.20).

     <stepper min="0" max="10" step="0.5" bind-value="dose" a11y-label="Dose"/>
     <color-well bind-value="tint" a11y-label="Tint"/>

   AppKit's own controls, with the keyboard GNUstep's lack: Up and Down
   (and Left and Right) step a stepper, Home and End go to its ends; Space
   or Return opens the colour panel for a well.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRVALUECONTROLS_H
#define TRELLIS_TRVALUECONTROLS_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"
#import "TRViewMeasure.h"

TR_ASSUME_NONNULL_BEGIN

/* Its value is a multiple of the step from the minimum, or from 0 without
   one, with no trace of adding 0.1 ten times. It doesn't wrap. */
TR_MAIN_THREAD
@interface TRStepper : NSStepper
@end

TR_MAIN_THREAD
@interface TRColorWell : NSColorWell <TRSizeForWidth>
@end

TR_ASSUME_NONNULL_END

#endif
