/* TRDatePicker.h - what <date-picker> creates (since 0.20).

     <date-picker bind-value="due" a11y-label="Due"/>
     <date-picker show="date-time" min="2026-01-01" bind-value="starts"/>

   AppKit's NSDatePicker on macOS. gnustep-gui's only shows a date, so
   there it's a control of Trellis's: a part each for day, month, year,
   hour and minute, in the locale's order, and arrows to step the one that
   has the keyboard. Digits type into it, Left and Right move along, Up and
   Down step it.

   The view's class isn't API, as it may become GNUstep's own one day; this
   protocol is.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRDATEPICKER_H
#define TRELLIS_TRDATEPICKER_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

TR_ASSUME_NONNULL_BEGIN

TR_MAIN_THREAD
@protocol TRDatePicking <NSObject>
/* Now, until it's set. A date set in code isn't moved into the range. */
@property (nonatomic, copy) NSDate *dateValue;
@property (nonatomic, copy, nullable) NSDate *minDate;
@property (nonatomic, copy, nullable) NSDate *maxDate;
/* The current ones by default. */
@property (nonatomic, copy, nullable) NSLocale *locale;
@property (nonatomic, copy, nullable) NSTimeZone *timeZone;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic, weak, nullable) id target;
@property (nonatomic, nullable) SEL action;
@end

TR_ASSUME_NONNULL_END

#endif
