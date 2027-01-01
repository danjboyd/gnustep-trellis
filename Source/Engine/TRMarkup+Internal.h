/* TRMarkup+Internal.h - documents copied per use, for libTrellis only
   (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMarkup.h"
#import "TRElementSchema.h"

TR_ASSUME_NONNULL_BEGIN

@interface TRMarkupDocument (TRInternalCopies)
/* A copy of the document for one use: every element copied, with fn
   applied to each attribute value and each run of text, and the parsed
   rules shared (parsing is over: nothing adds rules after). A component
   parses its body once and copies it per use with the props put in, as
   if each use had been parsed. validate: check the
   copy's styles as parsing does, for when a value put in can change how
   they resolve (class, id, style, ...); a failure returns nil and the
   error parsing would have given. cascadeKey: the values put in the
   attributes styles read (class, id, style, ...), joined; copies with the
   same key match the same rules, so each element's declarations are
   worked out once for all of them (not for a body placed in another
   body's slot). nil: worked out for this copy alone. */
- (nullable TRMarkupDocument *)tr_copySubstituting:(NSString *(^)(NSString *text))fn
                                          validate:(BOOL)validate
                                        cascadeKey:(nullable NSString *)cascadeKey
                                             error:(NSError **)error;
/* The document to build views from: itself the first time, then a copy
   with the same rules and the elements as parsed. Bound classes and
   values are kept on the elements, which rows built later see as their
   ancestors, so two loads can't share them. */
- (TRMarkupDocument *)tr_documentForLoad;
/* An element of its own, in the same place, for a <nav-page> that can be
   open more than once; and when that's gone, what's kept for it. */
- (TRMarkupElement *)tr_copyForPage:(TRMarkupElement *)element;
- (void)tr_forgetCopy:(TRMarkupElement *)copy;
- (nullable TRMarkupDocument *)tr_loadedFrom;   /* the one a copy is of */
@end

@interface TRMarkupDocument (TRInternalTokens)
/* The theme's tokens, under what an app sets with
   +setBuiltinCustomProperties:, which doesn't call this. */
+ (void)tr_setThemeTokens:(NSDictionary<NSString *, NSString *> *)tokens;
@end

/* Classes set from code (0.14, -[TRBoxView setTrellisClass:...]). */
@interface TRMarkupElement (TRInternalClasses)
/* YES for an element copied from another (a role's body, a template's
   instance): its rules are its pack's, shared with the other copies. */
- (BOOL)tr_isCopy;
/* A <template>'s views share its elements, so a class set on one view
   (0.14.2) goes on the view's own copy: the element alone, its parent and
   children the shared ones, and tr_shared the element it copies. */
- (BOOL)tr_isInTemplate;   /* or in an <each>, whose copies share too */
/* Positional selectors (:first-child) in a box with <if> or <each> in it
   (0.15) count the elements of the views it has now; nil: the markup's. */
- (nullable NSArray<TRMarkupElement *> *)tr_liveChildren;
- (void)tr_setLiveChildren:(nullable NSArray<TRMarkupElement *> *)elements;
- (nullable TRMarkupElement *)tr_styleParent;   /* the parent, past <if> and <each> */
- (TRMarkupElement *)tr_copyForOneView;
- (nullable TRMarkupElement *)tr_shared;
/* Replaces the class attribute (nil removes it). The caller then asks
   the document to forget what it worked out. */
- (void)tr_setClassAttribute:(nullable NSString *)value;
@end

@interface TRMarkupDocument (TRInternalClasses)
/* The states its rules' :state(name) selectors name, as @[name, @line]
   in rule order (0.15; Trellis's own states left out): for the lint. */
- (NSArray<NSArray *> *)tr_customStatesUsed;
/* Its @keyframes: name -> @[ text (TRMotion.h), offset, @line ]. */
- (NSDictionary<NSString *, NSArray *> *)tr_keyframes;
/* Forget the custom properties worked out per element, after an
   element's classes changed. */
- (void)tr_forgetCachedStyles;
/* bind-var= (0.15): custom properties an element has over its own rules'
   until set again (nil or empty: none). They inherit as declared ones. */
- (void)tr_setBoundProperties:(nullable NSDictionary<NSString *, NSString *> *)values forElement:(TRMarkupElement *)element;
- (nullable NSDictionary<NSString *, NSString *> *)tr_boundPropertiesForElement:(TRMarkupElement *)element;
/* A style compiled for a template's copies holds for one generation. */
- (BOOL)tr_hasRegions;           /* an <if> or <each> somewhere */
- (BOOL)tr_hasPositionalRules;   /* :first-child and such */
/* All of them at once (nil: none), giving back those there were. */
- (nullable NSMapTable *)tr_swapBoundProperties:(nullable NSMapTable *)table;
- (NSUInteger)tr_styleGeneration;
- (void)tr_compiledStylesChanged;
/* A rule for the element, or its style=, has a var(). */
- (BOOL)tr_elementUsesVars:(TRMarkupElement *)element;
/* Something in the document has var(name). */
- (BOOL)tr_usesProperty:(NSString *)name;
@end

/* var()s replaced from these properties; nil when one is missing. */
NSString *_Nullable TRValueWithProperties(NSString *value, NSDictionary<NSString *, NSString *> *properties);

/* bind-class= and bind-state= (0.15): "name: key.path; other: !path" as
   @[name, path, @negate] in order, or nil and why it doesn't parse. A
   condition (0.22) is a TRBindingTest in the path's place.
   bind-var='s names are custom properties, and it has no !path. */
typedef NS_ENUM(NSInteger, TRBindingNames) {
  TRBindingNamesClasses = 0, TRBindingNamesStates, TRBindingNamesProperties
};
TR_EXTERN NSArray<NSArray *> * _Nullable TRParseBindingList(NSString *text, TRBindingNames names, NSString * _Nullable * _Nullable why);
/* Lower-case letters, digits and '-', starting with a letter. */
TR_EXTERN BOOL TRIsStateName(NSString *name);
/* What -setTrellisClass: takes: letters, digits, '-' and '_'. */
TR_EXTERN BOOL TRIsClassName(NSString *name);
/* bind-enabled='s value: a key path, or "!path". */
TR_EXTERN BOOL TRIsBindingPath(NSString *text);
#define TR_BIND_CLASS_SHARED "bind-class= can't be used inside a component: every use shares " \
  "the element's classes; use bind-state= and :state(name)"
/* Why an element can't have the bind-value= it has, or nil if it can
   (0.15): the elements with a value, a plain key path, no bind= or
   format= beside it. */
TR_EXTERN NSString * _Nullable TRBindValueProblem(TRMarkupElement *element);
/* key= on a <button> (0.18): "s", "shift+s", "f5", "command+return".
   The key equivalent (an upper-case letter with shift) and the modifiers;
   nil and why when it isn't one. Command goes with everything but
   return, escape and f1 to f12, which work alone. */
typedef NS_OPTIONS(NSUInteger, TRKeyModifiers) {
  TRKeyShift = 1, TRKeyAlt = 2, TRKeyCommand = 4
};
TR_EXTERN NSString * _Nullable TRParseKey(NSString *text, TRKeyModifiers * _Nullable modifiers, NSString * _Nullable * _Nullable why);
/* What's wrong with an element's bind-focus= (0.18), or nil. */
TR_EXTERN NSString * _Nullable TRBindFocusProblem(TRMarkupElement *e);
/* What's wrong with bind-expanded= on a <disclosure> or <row-list>, or nil. */
TR_EXTERN NSString * _Nullable TRFoldProblem(TRMarkupElement *e);
/* What's wrong with an <outline>, or nil. */
TR_EXTERN NSString * _Nullable TROutlineProblem(TRMarkupElement *e);
/* edit-on= and open-action= on a <table-column>. */
TR_EXTERN NSString * _Nullable TRTableColumnProblem(TRMarkupElement *e);
TR_EXTERN NSString * _Nullable TRStepperProblem(TRMarkupElement *e);
/* What's wrong with an <image>'s src=, bind-src= or placeholder=, or nil. */
TR_EXTERN NSString * _Nullable TRImageProblem(TRMarkupElement *e);
/* What's wrong with a <popover>'s keyboard=, or nil. */
TR_EXTERN NSString * _Nullable TRPopoverProblem(TRMarkupElement *e, TRMarkupDocument *doc);
TR_EXTERN NSString * _Nullable TRDatePickerProblem(TRMarkupElement *e);
/* <date-picker min=>: "2026-08-06", or "2026-08-06 09:30", local time. */
TR_EXTERN NSDate * _Nullable TRDateFromMarkup(NSString *text);
TR_EXTERN NSInteger TRDaysIn(NSInteger month, NSInteger year);
/* draggable=, drop-types= and reorder-action=, on any element. */
/* What's wrong with visible-action= and visible-margin=, or bind-scroll=
   (0.22), or nil. */
TR_EXTERN NSString * _Nullable TRSightProblem(TRMarkupElement *e);
/* What's wrong with size-window= (0.22), or nil: "height", on the document's
   root. */
TR_EXTERN NSString * _Nullable TRSizeWindowProblem(TRMarkupElement *e);
/* visible-margin="200px" (or 200) in points; NO if it isn't one. */
TR_EXTERN BOOL TRVisibleMargin(NSString *text, double *margin);
TR_EXTERN NSString * _Nullable TRDragProblem(TRMarkupElement *e);
/* selection= and selection-action= on a <virtual> or a <row-list> (0.23). */
TR_EXTERN NSString * _Nullable TRSelectionProblem(TRMarkupElement *e);
/* text-selection= and copy-action= (0.24). */
TR_EXTERN NSString * _Nullable TRTextSelectionProblem(TRMarkupElement *e);
/* Text that can't be selected where it looks as if it could. */
TR_EXTERN NSString * _Nullable TRTextSelectionWarning(TRMarkupElement *e);
/* It's a <virtual> or a <row-list> with selection= other than "none". */
TR_EXTERN BOOL TRSelecting(TRMarkupElement *e);
/* The <list-row> it is or has in it, the first. */
TR_EXTERN TRMarkupElement * _Nullable TRFirstListRow(TRMarkupElement *e);
/* A <list-row>, or something with one in it. */
TR_EXTERN BOOL TRHoldsListRow(TRMarkupElement *e);
/* The <list-row> is in a list with selection=. */
TR_EXTERN BOOL TRInSelectingList(TRMarkupElement *row);
/* Whether it can be pressed (0.21): action= or long-press-action= on a box,
   a label or an image, or <swipe-actions> in a box. And what's wrong with
   them, on any element. */
TR_EXTERN BOOL TRPresses(TRMarkupElement *e);
TR_EXTERN NSString * _Nullable TRPressProblem(TRMarkupElement *e);
/* ...or a <virtual>'s layout= and axis=. */
TR_EXTERN NSString * _Nullable TRVirtualProblem(TRMarkupElement *e);
/* ...or a <nav-stack> or <nav-page>. */
TR_EXTERN NSString * _Nullable TRNavProblem(TRMarkupElement *e);
/* position: sticky (0.19), on the root of a list's <template>: its items
   are section headers. The other elements' styles refuse it. */
@interface TRMarkupDocument (TRSticky)
- (BOOL)tr_isSticky:(TRMarkupElement *)e;
@end
/* <menu> (0.18): what's wrong with one, or nil; and the one a menu=
   names, in the element's own tree, else in the document. */
TR_EXTERN NSString * _Nullable TRMenuProblem(TRMarkupElement *menu);
TR_EXTERN TRMarkupElement * _Nullable TRMenuNamed(NSString *ident, TRMarkupElement *from, TRMarkupDocument * _Nullable document);
#define TR_BIND_VAR_SHARED "bind-var= can't be used inside a component; put it on the element around the component's use, or in a <template>"
/* <if>, <else> or <each> (0.15), and what's wrong with one, or nil. */
TR_EXTERN BOOL TRIsRegionName(NSString *name);
TR_EXTERN NSString * _Nullable TRRegionProblem(TRMarkupElement *element);
/* Components with <state>s (0.15), for lint ("state": true in the JSON). */
@interface TRElementSchema (TRComponentStates)
- (void)tr_setHasState:(NSString *)name;
- (BOOL)tr_hasState:(NSString *)name;
@end
/* A prop's value from an attribute's text, or nil and why. */
TR_EXTERN id _Nullable TRPropValueFromText(TRProp *prop, NSString *text, NSString *element, NSString *name, NSString * _Nullable * _Nullable why);
/* A <component>'s <state>s (0.15) as @[name, TRProp, default text or
   NSNull], or what's wrong with them (or with a <slot>), and where. */
TR_EXTERN NSString * _Nullable TRComponentStates(TRMarkupElement *component, NSArray<NSArray *> * _Nullable * _Nullable states,
                                                 TRMarkupElement * _Nullable * _Nonnull where);
/* What a state starts as: its default's text (props put in), or nil for
   its type's own (no, 0, "", the first value, an empty list). */
TR_EXTERN id _Nullable TRStateInitialValue(TRProp *prop, NSString * _Nullable text, NSString *name, NSString * _Nullable * _Nullable why);
/* The states Trellis sets itself: hover, pressed, focus, focus-within, checked. */
TR_EXTERN NSSet<NSString *> *TRReservedStates(void);

/* @layer defaults (0.14): YES when the active pack's kind for an
   element hands its surface to the theme (-tr-theme-style), so the
   layer's background, border, radius and shadow don't apply to it. Set
   by the view layer (TRRoles.m) beside the kind declarations. */
typedef BOOL (^TRKindThemeDrawnProvider)(NSString *element, NSString *kind);
TR_EXTERN void TRSetKindThemeDrawnProvider(TRKindThemeDrawnProvider _Nullable provider);

TR_ASSUME_NONNULL_END
