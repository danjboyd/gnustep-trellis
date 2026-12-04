/* TRToggleButton.h - a <button checked=> (since 0.13; private).

   A toggle whose look follows its state: while it is on, the pack's
   <kind element="button" name="KIND-checked"> declarations apply on top
   of its kind's (KIND is its kind=, or "default" without one). It
   follows a click, the keyboard, -setState: from code and a binding. A filter chip is
   <button kind="pill" checked="no" action="...">.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@class TRBoxView, TRNode;

@interface TRToggleButton : NSButton
/* The pack's on-state CSS (no -tr- directives), and the theme styles
   for on and off (-tr-theme-style; nil: leave it). Set by the loader. */
@property (nonatomic, copy, nullable) NSString *checkedDeclarations;
@property (nonatomic, copy, nullable) NSString *checkedThemeStyle;
@property (nonatomic, copy, nullable) NSString *uncheckedThemeStyle;
/* Called by the box that adopts it, with its node. */
- (void)tr_attachedToBox:(TRBoxView *)box node:(TRNode *)node;
/* Re-reads the state: the node's "checked" state, the theme style. */
- (void)tr_refreshCheckedLook;
@end

NS_ASSUME_NONNULL_END
