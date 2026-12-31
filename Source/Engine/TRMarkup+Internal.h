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
- (BOOL)tr_isInTemplate;
- (TRMarkupElement *)tr_copyForOneView;
- (nullable TRMarkupElement *)tr_shared;
/* Replaces the class attribute (nil removes it). The caller then asks
   the document to forget what it worked out. */
- (void)tr_setClassAttribute:(nullable NSString *)value;
@end

@interface TRMarkupDocument (TRInternalClasses)
/* Forget the custom properties worked out per element, after an
   element's classes changed. */
- (void)tr_forgetCachedStyles;
/* A style compiled for a template's copies holds for one generation. */
- (NSUInteger)tr_styleGeneration;
- (void)tr_compiledStylesChanged;
@end

/* @layer defaults (0.14): YES when the active pack's kind for an
   element hands its surface to the theme (-tr-theme-style), so the
   layer's background, border, radius and shadow don't apply to it. Set
   by the view layer (TRRoles.m) beside the kind declarations. */
typedef BOOL (^TRKindThemeDrawnProvider)(NSString *element, NSString *kind);
TR_EXTERN void TRSetKindThemeDrawnProvider(TRKindThemeDrawnProvider _Nullable provider);

TR_ASSUME_NONNULL_END
