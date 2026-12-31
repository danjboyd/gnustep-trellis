/* TRTelemetry.h - internal: wiring for TRInteractionObserver.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRInteraction.h"

/* Routes a control's action through a relay that sends it on (same
   target, selector and sender) and then reports it. */
void TRTelemetryRelayAction(NSControl *control);
/* ...or says that a view that isn't one sent it. */
void TRTelemetryAction(NSView *view, SEL action);
/* Starts reporting for a loaded root box. */
void TRTelemetryStart(NSView *root, id<TRInteractionObserver> observer, NSString *documentId);
