/* TRPreview.h - the object <preview> creates (since 0.13.4): a quick look.

   <preview id="look" hint="← Prev · → Next · Space close · ↵ Open"
            action-open="openCard:" action-previous="previousCard:"
            action-next="nextCard:" width="640">
     ...any content...
   </preview>

   A large floating panel over its window, over a light scrim, with no
   title bar and no button row; the content scrolls inside when it's
   taller than the window allows. It takes no space where it's written.
   The owner shows and closes it. Keys:
     - nothing focused: Space and Escape close, Left and Right send
       action-previous and action-next, Return sends action-open;
     - a button focused: Space presses it, Left and Right still page;
     - a text field or text view focused: every key is the field's except
       Escape, which closes.
   The keyboard starts on the preview itself (Tab goes to its first
   control) and goes back to the view that had it when it closes. A click
   on the scrim closes it. After any close the owner's
   -trellisPreviewDidClose: is sent, if it has one.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

@class TRBoxView;

NS_ASSUME_NONNULL_BEGIN

@interface TRPreview : NSView
@property (nonatomic, readonly) TRBoxView *contentBox;
@property (nonatomic, copy, nullable) NSString *hint;
@property (nonatomic) CGFloat preferredWidth;            /* width=; default 640 */
@property (nonatomic, weak, nullable) id owner;
@property (nonatomic, nullable) SEL openAction, previousAction, nextAction;

@property (nonatomic, readonly, getter=isShown) BOOL shown;
- (void)showInWindow:(NSWindow *)window;
- (void)close;
/* New content in place (the next card, or news for this one), with no
   animation; the keyboard stays where it is unless it was in the old
   content. A box keeps its document's styles. */
- (void)setContent:(NSView *)content;
@end

@interface NSObject (TRPreviewOwner)
- (void)trellisPreviewDidClose:(TRPreview *)preview;
@end

NS_ASSUME_NONNULL_END
