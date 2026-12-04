/* TRTextArea.h - the view <textarea> creates (since 0.13).

   Multi-line plain text that grows: its height is its text's height at
   the width layout gives it (at least rows= lines, 3 by default), so put
   it in a <scroll> for a scrolling editor. Undo is on. font-size,
   font-weight, font-style, color, line-height, background-color and
   padding come from CSS; placeholder= shows while it's empty. kind=
   "document" (a flat editor filling its place, a composer's body) and
   "quote" (muted quoted text) are drawn by the theme's role pack. The owner becomes its
   delegate when it implements -textDidChange: (NSTextDelegate). bind=
   sets its text from the data context.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"
#import "TrellisEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRTextArea : NSTextView <TRSizeForWidth>
@property (nonatomic, copy, nullable) NSString *placeholderString;
@property (nonatomic) NSUInteger minimumLines;   /* rows=; default 3 */
/* Tab and Shift-Tab move focus, as a form field's do (AdwEntryRow, a
   WinUI TextBox); accepts-tab="yes" (YES here) types a tab instead, for
   a code-style area (since 0.13). */
@property (nonatomic) BOOL acceptsTab;
/* Drawn as the theme draws a text field (its bezel and fill), with the
   text inset to match: set for a textarea in an <entry-row>, so it looks
   like the row's other fields. A CSS background-color turns it off. */
@property (nonatomic) BOOL drawsFieldBezel;
/* Its text starts where a bare (unbezeled) text field's does: set with
   an entry-field kind's -tr-bordered: no. */
@property (nonatomic) BOOL bareFieldInset;
/* Applies CSS declarations (Trellis calls this when styles change). */
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)declarations;
/* CSS padding (since 0.13): the text is inset by it inside the view's
   frame. Trellis calls this when it lays the textarea out. */
- (void)tr_setTextPadding:(NSSize)padding;

/* Marks (since 0.13): a range of the text drawn on the pack's
   --tr-mark colour, as HTML's <mark> is (an agent's edit, a search
   hit). Marks move with the text as it's edited and survive restyling. */
- (void)tr_markRange:(NSRange)range TR_SWIFT_NAME(trellisMark(_:));
- (void)tr_clearMarks TR_SWIFT_NAME(trellisClearMarks());
@property (nonatomic, readonly) NSArray<NSValue *> *tr_markedRanges;
@end

NS_ASSUME_NONNULL_END
