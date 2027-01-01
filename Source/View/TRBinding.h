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
#import "TRBindingTest.h"

@class TRProp;
/* One use's <state>s (0.15): any KVC and KVO client's, with each value
   of its state's type. */
@interface TRComponentState : NSObject
- (void)tr_add:(NSString *)name type:(TRProp *)type value:(id)value;
- (void)tr_startFor:(id)item;
@property (nonatomic, readonly) NSDictionary<NSString *, id> *tr_values;
@end

/* The context bindings inside a component see: its props first, then
   what the registry's context provider returned for this use. */
@interface TRComponentDataContext : NSObject
{
@public
  NSDictionary *props;
  id provided;
  TRComponentState *state;   /* its <state>s (0.15), or nil */
}
@end

/* Records a view's binding spec (keys bind, bind-hidden, format, items,
   template, bind-enabled, and bind-class and bind-state as
   TRParseBindingList's lists; bind-value, with values, by-title or
   radio-value for what the choices write; bindings keep their own state in it) while a document is built; appended to the current load's
   pending list if there is one. */
void TRBindingRecord(NSView *view, NSMutableDictionary *spec);
/* Starts collecting a load's bindings; returns the outer list to give
   back to TRBindingEndLoad. */
NSMutableArray *TRBindingBeginLoad(void);
NSArray *TRBindingEndLoad(NSMutableArray *outer);
/* Binds the collected views to the context: sets their values now and
   keeps them current (KVO). Lists get a data source. */
void TRBindingActivate(NSArray *views, id context, TRElementRegistry *registry, id owner, BOOL observe);
/* Stops following the model for these views. */
void TRBindingForget(NSArray *views);
/* While a list fills a row: with the item it had (by key, or the same
   object), when what a person is typing there stays, or with another.
   Gives what it was, to put back. */
typedef enum { TRRowNone, TRRowOtherItem, TRRowSameItem } TRRowFill;
extern TRRowFill gTRRowFill;
TRRowFill TRBindingFillRow(TRRowFill fill);
/* The edit in a bound field was aborted, which sends no notification. */
void TRTypingForget(NSView *field);
/* Follows a path on a context for a box: apply runs on the main thread
   while the box lives. nil if there's nothing to observe. */
id TRBindingWatch(NSView *box, id context, NSString *path, void (^apply)(NSView *box));
id TRBindingValue(id context, NSString *path);
/* A box's <if> and <each> places (TRRegion.h), kept in its spec. */
@class TRSlotList;
void TRBindingRecordSlots(NSView *view, TRSlotList *slots);
TRSlotList *TRBindingSlots(NSView *view);
/* Those of a load with no data context: every value is nil. */
void TRBindingActivateSlots(NSArray *views);
/* Applies the specs in a subtree once, with no observing (a list row). */
void TRBindingApplyOnce(NSView *root, id context, TRElementRegistry *registry);
/* YES if a path names a component's prop, which nothing can write. */
BOOL TRBindingPathIsFixed(id context, NSString *path);
/* A view's bind-var= values now (0.15), or nil. */
NSDictionary<NSString *, NSString *> *TRBindingVars(NSView *view);
/* TRLoader.m: a view's bind-var= values changed. Styles it and what's in
   it again; NO if a style didn't parse with them. */
BOOL TRRestyleForVars(NSView *view, NSError **error);
void TRVarsAreNow(NSView *view);
NSDictionary *TRVarsBuiltWith(NSView *view);
BOOL TRSetClasses(NSView *view, NSArray<NSArray *> *classes, BOOL *changed);
extern int gTRPrimed;
/* Lists placing their rows now: a row's layout there must not run what
   waits for the end of the turn, which may reload the same list. */
extern int gTRListUpdates;
extern BOOL gTRPrimeFailed;
/* Restyles asked for between Begin and End are done together at End.
   failed: called (in place of a log line) if it or one it is done with
   fails. */
typedef enum { TRRestyleVars, TRRestylePlaces, TRRestyleAll } TRRestyleKind;
void TRRestyleBegin(void);
void TRRestyleLater(NSView *view, TRRestyleKind kind, void (^failed)(void));
void TRRestyleEnd(void);
/* TRBinding.m: puts the first bind-class= and bind-var= values on
   elements about to be built, so that they're styled once. */
void TRBindingPrime(NSArray *elements, TRMarkupDocument *doc, id context);
/* Work for the end of this turn: classes, then <if> and <each>, then
   bind-var= values. Flush: now. */
typedef enum { TRTurnClasses, TRTurnRegions, TRTurnVars } TRTurnPhase;
void TRBindingSoon(NSView *view, TRTurnPhase phase, void (^work)(void));
void TRBindingFlush(void);
/* TRRegion.m: around updates (the restyles, then the keyboard). */
void TRRegionUpdateBegin(void);
void TRRegionUpdateEnd(void);
@interface TRVirtualBox (TRSpareViews)
- (BOOL)tr_canBuild;   /* a size, and a window if it waits for one */
- (void)tr_dropSpareViews;
- (void)tr_remeasureRowOf:(NSView *)view;
@end
/* bind-expanded= on a <disclosure> or a foldable <row-list> (TRLoader.m):
   open as the model says (nil: as the markup does), and where the user's
   change is written. */
void TRFoldBind(NSView *view, id context, NSString *path);
void TRFoldModelChanged(NSView *view);
/* Around moving a live view to another tree (replaceBox's keep="yes"):
   the bind-enabled= containers it leaves give its controls back, those it
   joins take them. */
void TRBindingWillMove(NSView *view);
void TRBindingDidMove(NSView *view);
/* YES if the view's value comes from the model (bind=, bind-value= or items=). */
BOOL TRBindingIsBound(NSView *view);
/* A TRParseTest (a path, !path, or a condition) on a context now, and the
   paths to follow for it. TRBindingTruthy is in TRBindingTest.h. */
BOOL TRBindingTestNow(id test, id context);
NSArray<NSString *> *TRBindingTestPaths(id test);

@interface TRElementRegistry (TRComponentStates)
/* A use's states as they start, nil if the component has none, or the
   error of a default a prop made wrong. */
- (TRComponentState *)tr_newStateForComponent:(NSString *)name props:(NSDictionary *)props error:(NSError **)error;
@end

/* TRLoader.m: the states of the component a view was built as, or nil. */
TRComponentState *TRStateOfUse(NSView *view);
/* YES while a component's body is being built (not its slots' content). */
BOOL TRLoadIsComponentBody(void);
