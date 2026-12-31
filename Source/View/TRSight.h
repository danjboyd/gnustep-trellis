/* TRSight.h - visible-action= and bind-scroll= (0.22): an element that
   comes into sight in its scroller tells the owner, and a scroller's
   place is kept in the model. Not installed: not API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRSIGHT_H
#define TRELLIS_TRSIGHT_H

#import <AppKit/AppKit.h>
#import "TRMarkup.h"

/* element: what the view was built from, which a list's rows share.
   target nil: the responder chain. */
void TRVisibleActionSet(NSView *view, TRMarkupElement *element, SEL action, id target, CGFloat margin);
/* Follows path on a context for a scroller, both ways, for as long as the
   returned object lives. changed: the model has another value. */
@interface TRScrollKeeper : NSObject
- (instancetype)initWithView:(NSScrollView *)view context:(id)context path:(NSString *)path;
- (void)modelChanged;
@end
/* From TRScrollActionMoved: the scroller, or its content, was scrolled or
   sized. */
extern BOOL gTRSights;
void TRSightMoved(NSScrollView *view);

#endif
