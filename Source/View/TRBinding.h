/* TRBinding.h - internal: bind=, bind-hidden=, format= and
   <virtual items=> (since 0.13). The public side is
   TRLoadOptions.dataContext and TRElementRegistry's formatters and
   context providers.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRElementRegistry.h"
#import "TRVirtualBox.h"

/* The context bindings inside a component see: its props first, then
   what the registry's context provider returned for this use. */
@interface TRComponentDataContext : NSObject
{
@public
  NSDictionary *props;
  id provided;
}
@end

/* Records a view's binding spec (keys bind, bind-hidden, format, items,
   template) while a document is built; appended to the current load's
   pending list if there is one. */
void TRBindingRecord(NSView *view, NSDictionary *spec);
/* Starts collecting a load's bindings; returns the outer list to give
   back to TRBindingEndLoad. */
NSMutableArray *TRBindingBeginLoad(void);
NSArray *TRBindingEndLoad(NSMutableArray *outer);
/* Binds the collected views to the context: sets their values now and
   keeps them current (KVO). Lists get a data source. */
void TRBindingActivate(NSArray *views, id context, TRElementRegistry *registry, id owner);
/* Applies the specs in a subtree once, with no observing (a list row). */
void TRBindingApplyOnce(NSView *root, id context, TRElementRegistry *registry);
/* YES if the view has a binding (its value comes from the model). */
BOOL TRBindingIsBound(NSView *view);
/* Truthiness for bind-hidden. */
BOOL TRBindingTruthy(id value);
