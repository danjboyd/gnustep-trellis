/* TRRollDigits.h - which characters of a text roll when a number in it
   changes (-tr-content-transition: numeric; not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRROLLDIGITS_H
#define TRELLIS_TRROLLDIGITS_H

#import <Foundation/Foundation.h>

/* Compares the numbers of two texts, first with first: whole parts line up
   at their right, decimals at their left. NO when nothing rolls: no
   numbers, not as many in both, or the same ones. Else the characters
   that go (of from), those that come (of to), and whether the first
   number that differs grew. `point` is the decimal separator; another one
   counts as it when it can't be grouping. */
BOOL TRRollDigits(NSString *from, NSString *to, NSString *point, NSIndexSet **outGoing, NSIndexSet **outComing, BOOL *outUp);

#endif
