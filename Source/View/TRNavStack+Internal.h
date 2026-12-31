/* TRNavStack+Internal.h - for the loader and the bindings.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRNavStack.h"
#import "TRLoader.h"

@interface TRNavStack (TRInternal)
/* Builds the bar and the first page, in the load that's running. */
+ (TRNavStack *)tr_stackFor:(TRMarkupElement *)element document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error;
- (void)tr_bindTo:(id)context path:(NSString *)path observe:(BOOL)observe;
- (void)tr_modelChanged;
@end

/* TRLoader.m: the pack's header-button look for a button in a box. tip:
   whether a label that the look hides becomes the tooltip. */
void TRStyleHeaderButton(NSButton *button, NSString *kind, BOOL tip, TRBoxView *box, TRMarkupDocument *doc, TRMarkupElement *e);
