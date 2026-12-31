/* TRMarkup+Internal.h - documents copied per use, for libTrellis only
   (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMarkup.h"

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
@end

/* Classes set from code (0.14, -[TRBoxView setTrellisClass:...]). */
@interface TRMarkupElement (TRInternalClasses)
/* YES for an element copied from another (a role's body, a template's
   instance): its rules are its pack's, shared with the other copies. */
- (BOOL)tr_isCopy;
/* Replaces the class attribute (nil removes it). The caller then asks
   the document to forget what it worked out. */
- (void)tr_setClassAttribute:(nullable NSString *)value;
@end

@interface TRMarkupDocument (TRInternalClasses)
/* The states its rules' :state(name) selectors name, as @[name, @line]
   in rule order (0.15; Trellis's own states left out): for the lint. */
- (NSArray<NSArray *> *)tr_customStatesUsed;
/* Forget the custom properties worked out per element, after an
   element's classes changed. */
- (void)tr_forgetCachedStyles;
@end

/* bind-class= and bind-state= (0.15): "name: key.path; other: !path" as
   @[name, path, @negate] in order, or nil and why it doesn't parse.
   states: names are state names (:state(name)), else class names. */
TR_EXTERN NSArray<NSArray *> * _Nullable TRParseBindingList(NSString *text, BOOL states, NSString * _Nullable * _Nullable why);
/* Lower-case letters, digits and '-', starting with a letter. */
TR_EXTERN BOOL TRIsStateName(NSString *name);
/* What -setTrellisClass: takes: letters, digits, '-' and '_'. */
TR_EXTERN BOOL TRIsClassName(NSString *name);
/* bind-enabled='s value: a key path, or "!path". */
TR_EXTERN BOOL TRIsBindingPath(NSString *text);
#define TR_BIND_CLASS_SHARED "bind-class= can't be used inside a <template> or a component: every copy shares " \
  "the element's classes; use bind-state= and :state(name)"
/* Why an element can't have the bind-value= it has, or nil if it can
   (0.15): the elements with a value, a plain key path, no bind= or
   format= beside it. */
TR_EXTERN NSString * _Nullable TRBindValueProblem(TRMarkupElement *element);
/* The states Trellis sets itself: hover, pressed, focus-within, checked. */
TR_EXTERN NSSet<NSString *> *TRReservedStates(void);

/* @layer defaults (0.14): YES when the active pack's kind for an
   element hands its surface to the theme (-tr-theme-style), so the
   layer's background, border, radius and shadow don't apply to it. Set
   by the view layer (TRRoles.m) beside the kind declarations. */
typedef BOOL (^TRKindThemeDrawnProvider)(NSString *element, NSString *kind);
TR_EXTERN void TRSetKindThemeDrawnProvider(TRKindThemeDrawnProvider _Nullable provider);

TR_ASSUME_NONNULL_END
