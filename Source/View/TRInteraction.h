/* TRInteraction.h - what people do with a loaded document (since 0.13).

   Set TRLoadOptions.interactionObserver and Trellis reports, for the
   elements with an id: actions sent (with arg=), focus moving to an
   element, scrolling (at most once per run-loop turn per scroll view),
   and elements in a scroll view coming into or leaving its visible area.
   Each event names the element's id and the document's id
   (TRLoadOptions.documentIdentifier, or the document's name). Events
   arrive on the main thread. Nothing leaves the process: what the
   observer does with them is the app's business.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NSString *TRInteractionKind;
extern TRInteractionKind const TRInteractionAction;     /* a control sent its action */
extern TRInteractionKind const TRInteractionFocus;      /* an element got the keyboard focus */
extern TRInteractionKind const TRInteractionScroll;     /* a scroll view scrolled (offset) */
extern TRInteractionKind const TRInteractionAppear;     /* an element came into its scroll view's visible area */
extern TRInteractionKind const TRInteractionDisappear;  /* and left it */

@interface TRInteraction : NSObject
@property (nonatomic, readonly, copy) TRInteractionKind kind;
@property (nonatomic, readonly, copy) NSString *elementIdentifier;
@property (nonatomic, readonly, copy) NSString *documentIdentifier;
/* Actions: the selector name and the element's arg=. */
@property (nonatomic, readonly, copy, nullable) NSString *action;
@property (nonatomic, readonly, copy, nullable) NSString *argument;
/* Scroll: the visible area's origin, in the document view's coordinates. */
@property (nonatomic, readonly) NSPoint scrollOffset;
@property (nonatomic, readonly) NSTimeInterval timestamp;   /* NSDate reference time */
/* {kind, element, document, action?, arg?, x?, y?, time}: ready for JSON. */
- (NSDictionary<NSString *, id> *)dictionaryRepresentation;
@end

@protocol TRInteractionObserver <NSObject>
- (void)trellisInteraction:(TRInteraction *)interaction;
@end

NS_ASSUME_NONNULL_END
