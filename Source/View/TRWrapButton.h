/* TRWrapButton.h - a <checkbox> or <radio> whose title wraps (since 0.13).

   <checkbox wraps="yes">Send me a summary of what changed each morning,
     with the agent's notes</checkbox>

   The title word-wraps to the width Trellis gives the button. The check
   mark (or radio dot) is level with the first line, as GNOME, WinUI and
   macOS place it. The theme still draws the mark, at its one-line size;
   when the title needs more than one line, Trellis draws the title.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRWrapButtonCell : NSButtonCell
/* Where the title starts: after the theme's mark and a small gap. */
- (CGFloat)tr_titleX;
/* The title's height wrapped to a text width. */
- (CGFloat)tr_titleHeightForWidth:(CGFloat)textW;
- (CGFloat)tr_lineHeight;
@end

@interface TRWrapButton : NSButton <TRSizeForWidth>
@end

NS_ASSUME_NONNULL_END
