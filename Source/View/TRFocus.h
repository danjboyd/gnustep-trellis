/* TRFocus.h - internal: :focus, :focus-within and bind-focus= (0.18).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import <AppKit/AppKit.h>

/* Whether anything follows the keyboard, and whether a bind-focus= is
   waiting for an element that can take it: asked before the calls below. */
extern BOOL gTRFocusWatched, gTRFocusWanted;
/* The view's styles have a focus or focus-within state. */
void TRFocusTrack(NSView *view);
/* Looks at the end of this turn whether the keyboard moved in the window,
   and gives it to what waits for it. */
void TRFocusSoon(NSWindow *window);

/* bind-focus= on a view: the path's value is the id of the element, in the
   view or itself, that has the keyboard. */
@interface TRFocusBinding : NSObject
- (instancetype)initWithView:(NSView *)view path:(NSString *)path;
- (void)bindTo:(id)context;
- (void)modelChanged;
@end

/* TRBoxView.m: what Tab stops at in the view, in the document's order. */
NSArray<NSView *> *TRKeyViewsIn(NSView *view);
/* TRBinding.m */
void TRSetBoundState(NSView *view, NSString *name, BOOL on);
/* Sets a key path; NO (logged once a path) if it can't be. */
BOOL TRBindingWrite(id context, NSString *path, id value);
