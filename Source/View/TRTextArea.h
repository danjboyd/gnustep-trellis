/* TRTextArea.h - the view <textarea> creates (since 0.13).

   Multi-line plain text that grows: its height is its text's height at
   the width layout gives it (at least rows= lines, 3 by default), so put
   it in a <scroll> for a scrolling editor. Undo is on. font-size,
   font-weight, font-style, color, line-height and background-color come
   from CSS; placeholder= shows while it's empty. The owner becomes its
   delegate when it implements -textDidChange: (NSTextDelegate). bind=
   sets its text from the data context.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRTextArea : NSTextView <TRSizeForWidth>
@property (nonatomic, copy, nullable) NSString *placeholderString;
@property (nonatomic) NSUInteger minimumLines;   /* rows=; default 3 */
/* Drawn as the theme draws a text field (its bezel and fill), with the
   text inset to match: set for a textarea in an <entry-row>, so it looks
   like the row's other fields. A CSS background-color turns it off. */
@property (nonatomic) BOOL drawsFieldBezel;
/* Its text starts where a bare (unbezeled) text field's does: set with
   an entry-field kind's -tr-bordered: no. */
@property (nonatomic) BOOL bareFieldInset;
/* Applies CSS declarations (Trellis calls this when styles change). */
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)declarations;
@end

NS_ASSUME_NONNULL_END
