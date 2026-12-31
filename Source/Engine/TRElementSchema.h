/* TRElementSchema.h - app-defined elements: their props and which
   elements a document may use (since 0.13). Foundation only, so
   trellis-lint checks a plan against an exported schema headless; the
   view layer's TRElementRegistry adds the factories.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRELEMENTSCHEMA_H
#define TRELLIS_TRELEMENTSCHEMA_H

#import <Foundation/Foundation.h>
#import "TRDefines.h"
#import "TRMarkup.h"

TR_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, TRPropType) {
  TRPropTypeString = 0,
  TRPropTypeBoolean,    /* yes/no/true/false; an NSNumber (BOOL) */
  TRPropTypeNumber,     /* a CSS number without a unit; an NSNumber (double) */
  TRPropTypeEnum,       /* one of values; an NSString */
  TRPropTypeList,       /* comma-separated, each one of values, no repeats; an NSArray of NSString */
  TRPropTypeKeyPath     /* identifiers joined by dots; the NSString */
};

/* One prop of an element: its type, allowed values, default, and whether
   it is required. Immutable; -required returns a required copy. */
@interface TRProp : NSObject <NSCopying>
@property (nonatomic, readonly) TRPropType type;
@property (nonatomic, readonly, copy, nullable) NSArray<NSString *> *values;
@property (nonatomic, readonly, nullable) id defaultValue;
@property (nonatomic, readonly) BOOL isRequired;
/* A number's bounds (inclusive), if any. */
@property (nonatomic, readonly, nullable) NSNumber *minimum, *maximum;
/* One line saying what the prop is for (exported with the schema, for
   whoever writes documents: a person or an agent). */
@property (nonatomic, readonly, copy, nullable) NSString *summary;
+ (instancetype)string;
+ (instancetype)stringWithDefault:(NSString *)value;
+ (instancetype)boolean:(BOOL)defaultValue;
+ (instancetype)booleanWithoutDefault;
+ (instancetype)number;
+ (instancetype)numberWithDefault:(double)value;
+ (instancetype)numberFrom:(double)minimum to:(double)maximum;
+ (instancetype)numberFrom:(double)minimum to:(double)maximum default:(double)value;
+ (instancetype)enumOf:(NSArray<NSString *> *)values;
+ (instancetype)enumOf:(NSArray<NSString *> *)values default:(NSString *)value;
+ (instancetype)listOf:(NSArray<NSString *> *)values;
+ (instancetype)keyPath;
/* From the schema JSON form ({"type", "values"?, "default"?, "required"?,
   "min"?, "max"?, "description"?}); nil if it isn't valid. */
+ (nullable instancetype)propWithJSONObject:(id)json;
/* A copy that must be given (its default, if any, is dropped). */
@property (nonatomic, readonly) TRProp *required;
/* A copy with a one-line summary. */
- (TRProp *)describedAs:(NSString *)summary;
- (instancetype)init TR_UNAVAILABLE;
+ (instancetype)new TR_UNAVAILABLE;
@end

/* The attributes every element takes, registered or not: id, class,
   style, hidden, no-outlet, a11y-label, role, tabindex, label-for,
   disabled, dir, slot (which slot of the enclosing component a child
   fills), arg (the argument a control's action reads), bind,
   bind-hidden and format (since 0.13), bind-class, bind-state,
   bind-enabled, bind-value and bind-var (since 0.15). */
TR_EXTERN NSSet<NSString *> *TRCommonElementAttributes(void);

/* The role elements (since 0.13; docs/design-roles.md), drawn by the
   active theme's role pack. They're known to every schema; an app's own
   registered element or component of the same name shadows the role.
   Their props are the fallback pack's; attributes starting gnome-,
   winui- or mac- are theme-specific and pass through unchecked, as
   strings. */
TR_EXTERN NSSet<NSString *> *TRRoleElementNames(void);
TR_EXTERN BOOL TRIsThemeSpecificAttribute(NSString *name);
/* A role pack's <theme-tokens> body as @[name, value] pairs, in order,
   with CSS comments removed (since 0.13.4). A piece with no ':' comes
   back as @[piece, @""]. The pack loader and trellis-lint both read it. */
TR_EXTERN NSArray<NSArray<NSString *> *> *TRThemeTokenDeclarations(NSString *text);

@interface TRElementSchema : NSObject <NSCopying>
- (instancetype)init;
/* name -> prop name -> TRProp. Names are lower case with letters,
   digits and '-', and must not be a built-in element's. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSDictionary<NSString *, TRProp *> *> *elements;
@property (nonatomic, readonly, copy) NSSet<NSString *> *elementsAcceptingChildren;
/* One line per element, exported with the schema. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *elementSummaries;
- (void)setSummary:(NSString *)summary forElement:(NSString *)name;
/* The elements a document may use (registered and built-in); nil: any. */
@property (nonatomic, copy, nullable) NSSet<NSString *> *allowedElements;
- (BOOL)addElement:(NSString *)name props:(NSDictionary<NSString *, TRProp *> *)props
   acceptsChildren:(BOOL)acceptsChildren error:(NSError **)error;

/* The built-in element names (column, row, label, ...). */
+ (NSSet<NSString *> *)builtInElementNames;

/* {"elements": {name: {"description"?, "props": {p: {"type", "values"?,
   "default"?, "required"?, "min"?, "max"?, "description"?}},
   "children"?: true}}, "allowed"?: [...]}. */
- (NSDictionary<NSString *, id> *)JSONObject;
+ (nullable instancetype)schemaWithJSONObject:(NSDictionary<NSString *, id> *)json error:(NSError **)error;

/* For one element of a document: nil and an error (TRMarkupErrorBuild,
   kind element or prop, line and column) if the element isn't allowed,
   isn't known (registered or built in), or a registered element's props
   don't check; otherwise the typed props of a registered element
   (defaults filled in), or an empty dictionary for a built-in one. */
- (nullable NSDictionary<NSString *, id> *)checkElement:(TRMarkupElement *)element
                                             inDocument:(TRMarkupDocument *)document
                                                  error:(NSError **)error;
/* Every element and prop error in a document, as lint findings
   ({rule, severity: error, path, message, line, column}; the message
   without the file:line:col prefix); trellis-lint --schema. */
- (NSArray<NSDictionary<NSString *, id> *> *)findingsForDocument:(TRMarkupDocument *)document;
@end

/* Tokens only (since 0.13): for documents an agent writes, every colour
   and every spacing, radius and type length must come from a design token
   (var(--name)), so drafted screens stay consistent. Findings (rule
   "token", error, with line) for each declaration, in the document's
   stylesheet or a style="" attribute, that sets
   - a colour (color, background, border and outline colours, box-shadow)
     to a literal: #hex, rgb()/rgba()/hsl()/hsla(), or a CSS colour name
     (system colour names like textColor, transparent and currentColor are
     fine);
   - padding, margin, gap, border-radius, font-size, line-height or
     letter-spacing to a literal length (px, pt, em, rem, ch, vw, vh);
     0, keywords, percentages and calc() of tokens are fine. */
TR_EXTERN NSArray<NSDictionary<NSString *, id> *> *TRTokensOnlyFindings(TRMarkupDocument *document);

/* Roles lint (since 0.13; docs/design-roles.md): findings (rule "role",
   with line) for documents written with roles:
   - error: a look property (colour, background, border, radius, padding,
     font, shadow) set by the author on a role element or a kinded
     button or field; their look is the theme pack's. Layout properties
     (flex, gap, sizes, margin, order, display) are fine.
   - warning: <button kind="destructive"> without confirm=; a secondary
     button in <window-header> without icon=; order: on a button in
     <window-header> or <dialog> (the pack places them by kind). */
TR_EXTERN NSArray<NSDictionary<NSString *, id> *> *TRRolesFindings(TRMarkupDocument *document);
/* The fallback role pack's source (since 0.13): a component library whose
   props are the roles' schema. TRRolePropsSchema() is that schema, for
   checking role props without AppKit; TRLabelKinds() the label type ramp. */
TR_EXTERN NSString *TRFallbackRolesSource(void);
/* For Trellis's own tests only; call before anything loads. */
TR_EXTERN void TRSetFallbackRolesSourceForTesting(NSString *source);
TR_EXTERN TRElementSchema *TRRolePropsSchema(void);
/* The fallback pack's source, parsed once (since 0.14): its props here,
   its components in TRRolePack. Read-only. */
@class TRMarkupDocument;
TR_EXTERN TRMarkupDocument *TRFallbackRolesDocument(void);
TR_EXTERN NSArray<NSString *> *TRLabelKinds(void);
/* A component library's <prop> element as a TRProp JSON object (nil and
   *why when it's malformed). */
TR_EXTERN NSDictionary<NSString *, id> * _Nullable TRPropJSONForElement(TRMarkupElement *prop, NSString * _Nullable * _Nullable why);

/* The names icon= accepts (since 0.13; drawn by the view layer, TRIcon.h). */
TR_EXTERN NSArray<NSString *> *TRIconNameList(void);

/* A role pack's source with what this Trellis can't read dropped:
   declarations naming an unknown property, or using a --tr-* token it
   doesn't define without a fallback. Each name is added to skipped once
   (since 0.14.2; trellis-lint reports them as warnings). */
TR_EXTERN NSString *TRReadablePackSource(NSString *source, NSString *name, NSMutableArray *skipped);

TR_ASSUME_NONNULL_END

#endif
