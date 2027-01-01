/* TRDatePicker+Internal.h - the one place that says which view a
   <date-picker> is.
   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDatePicker.h"

/* calendar=, since 0.23. On macOS a field all the same, for now. */
typedef NS_ENUM(NSInteger, TRDateCalendar) { TRDateCalendarNone, TRDateCalendarPopover, TRDateCalendarInline };

NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time, TRDateCalendar calendar);
