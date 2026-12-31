/* TRDatePicker+Internal.h - the one place that says which view a
   <date-picker> is.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDatePicker.h"

NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time);
/* min= and max=: "2026-08-06", or "2026-08-06 09:30", local time. */
NSDate *TRDateFromMarkup(NSString *text);
