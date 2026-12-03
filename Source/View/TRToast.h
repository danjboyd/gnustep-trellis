/* TRToast.h - what <toast> creates (since 0.13; roles,
   docs/design-roles.md).

   <toast id="undoToast" text="Moved to FYI" timeout="5">
     <button kind="undo" action="undoMove:">Undo</button>
   </toast>

   A passing message with an optional undo. It takes no space where it's
   written; -show puts it up over its window, where the active theme's
   role pack places it (TRRolePack.toastPlacement: bottom centre in the
   fallback and Adwaita, a corner on WinUI), in a child window of its
   own, so the app needs no overlay box. It goes after `timeout` seconds,
   when one of its buttons is clicked (after the button's action is
   sent), on -hide, and when the view leaves its window.

   One outlet serves every message: -showWithText: sets the text first.
   The pack's toast draws the text in a view with id "tr-toast-text".

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

@class TRBoxView;

NS_ASSUME_NONNULL_BEGIN

@interface TRToast : NSView
- (instancetype)initWithContent:(TRBoxView *)content;
@property (nonatomic, readonly) TRBoxView *contentBox;
@property (nonatomic, copy, nullable) NSString *text;
/* Seconds; 0 stays until -hide. Default 5. */
@property (nonatomic) NSTimeInterval timeout;
@property (nonatomic, readonly, getter=isShown) BOOL shown;
- (void)show;
- (void)showWithText:(NSString *)text;
- (void)hide;
/* While shown, its frame on screen (tests, previews). */
@property (nonatomic, readonly) NSRect screenFrame;
@end

NS_ASSUME_NONNULL_END
