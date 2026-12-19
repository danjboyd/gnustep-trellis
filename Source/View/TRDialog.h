/* TRDialog.h - what <dialog> creates, and confirm= (since 0.13; roles,
   docs/design-roles.md).

   <dialog id="sendBack" title="Send back to the agent?" text="Say what to change.">
     <textarea id="note" placeholder="Note"/>
     <button kind="secondary">Cancel</button>
     <button kind="primary" action="sendBack:">Send back</button>
   </dialog>

   A question the window asks. It takes no space where it's written;
   -beginForWindow:completion: shows it over the window (in a key child
   window) with its buttons in the order the active theme's role pack
   gives (TRRolePack.dialogOrder: cancel first and the default last in
   the fallback, Adwaita and macOS; WinUI puts primary first). Return
   presses the primary button and Escape the secondary or close one. A
   button sends its own action (if it has one), then the dialog ends and
   the completion gets the button. To keep it up (a form that isn't
   valid), the action calls [[TRDialog dialogForButton: sender] keepOpen],
   or its target answers NO to -trellisDialog:shouldEndWithButton:.

   confirm="Delete 3 messages?" on a <button> asks first, with a dialog
   built from the same pack: the button's action is sent only when the
   person confirms.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"

@class TRBoxView;

NS_ASSUME_NONNULL_BEGIN

/* Around a shown dialog, for a theme that dims the window behind it (as
   libadwaita's AdwDialog does): object is the window; userInfo has the
   dialog's panel under TRDialogPanelKey. WillShow comes once the panel
   is placed, before it is ordered front; DidEnd after it is ordered out. */
TR_EXTERN NSString *const TRDialogWillShowNotification;
TR_EXTERN NSString *const TRDialogDidEndNotification;
TR_EXTERN NSString *const TRDialogPanelKey;

typedef void (^TRDialogCompletion)(NSButton * _Nullable pressed);

@interface TRDialog : NSView
/* content: the pack's dialog, with its actions row (id
   "tr-dialog-actions") still empty; buttons with their kinds. */
- (instancetype)initWithContent:(TRBoxView *)content buttons:(NSArray<NSButton *> *)buttons
                          kinds:(NSArray<NSString *> *)kinds;
/* A confirmation in the active pack's dialog: Cancel and actionTitle
   (destructive or primary). */
+ (nullable TRDialog *)confirmationWithText:(NSString *)text actionTitle:(NSString *)actionTitle
                                destructive:(BOOL)destructive;
@property (nonatomic, readonly) TRBoxView *contentBox;
/* The pack's title and text labels (ids tr-dialog-title, tr-dialog-text). */
@property (nonatomic, copy, nullable) NSString *title;
@property (nonatomic, copy, nullable) NSString *text;
/* In the pack's order. */
@property (nonatomic, readonly) NSArray<NSButton *> *buttons;
@property (nonatomic, readonly, getter=isShown) BOOL shown;
/* The size it opens at: its content's natural size under the pack (a
   renderer drawing the dialog without a window: trellis-render
   --dialog). Since 0.14. */
@property (nonatomic, readonly) NSSize naturalSize;
- (void)beginForWindow:(NSWindow *)window completion:(nullable TRDialogCompletion)completion;
/* A shown dialog follows its content: when the content lays out at a
   new size (a replaceBox:, rows added), the panel resizes about its
   centre. This measures again now, for content changed in ways layout
   doesn't see (a view's own frame set by hand). */
- (void)sizeToContent;
/* Ends it as if no button was pressed (the completion gets nil). */
- (void)end;
/* Called from a button's action: the dialog stays up after it (a form
   that isn't valid yet). Or the action's target can answer NO to
   -trellisDialog:shouldEndWithButton:. */
- (void)keepOpen;
/* The shown dialog a button belongs to (from an action: sender). */
+ (nullable TRDialog *)dialogForButton:(NSButton *)button;
/* The dialog showing over a window, if any (tests, previews). */
+ (nullable TRDialog *)shownDialogForWindow:(NSWindow *)window;
@property (nonatomic, readonly) NSRect screenFrame;
@end

/* Implemented by a dialog button's action target: asked after the action
   is sent; NO keeps the dialog up. */
@interface NSObject (TRDialogValidation)
- (BOOL)trellisDialog:(TRDialog *)dialog shouldEndWithButton:(NSButton *)button;
@end

NS_ASSUME_NONNULL_END
