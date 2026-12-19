/* TRMarkup.h - parser for .trellis layout files (Foundation only).

   A .trellis file is HTML-like element markup with one root element, plus
   an optional <style> block of CSS scoped to the file:

     <column id="ask" class="card">
       <label id="title" class="title">Hello</label>
       <button title="OK" action="ok:"/>
     </column>
     <style>
       .card { padding: 16px; gap: 8px; }
       column > label { color: #333; }
       @container (min-width: 560px) { .card { flex-direction: row; } }
     </style>

   Selectors: type, .class, #id, compounds (button.primary), descendant
   (A B) and child (A > B) combinators, comma lists. No pseudo-classes,
   no cascade between files, no inheritance (except `direction` and
   custom properties).

   Custom properties: `--name: value` declares one; it inherits down the
   element tree, and `var(--name)` or `var(--name, fallback)` uses it in
   any value. Built-in tokens (`--tr-font-size`, `--tr-space-m`,
   `--tr-radius`, `--tr-accent`, ...) are defined everywhere; the AppKit
   layer sets the metric ones from the running theme. A custom property
   set inside an @container block applies only within that block. A
   top-level <template>'s copies see the document root's properties.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRMARKUP_H
#define TRELLIS_TRMARKUP_H

#import <Foundation/Foundation.h>
#import "TRDefines.h"

TR_ASSUME_NONNULL_BEGIN

TR_EXTERN NSErrorDomain const TRMarkupErrorDomain;
/* Codes in TRMarkupErrorDomain (since 0.12; the values are those Trellis
   has always used). The message keeps file:line:col; its wording may
   change. */
typedef NS_ENUM(NSInteger, TRMarkupErrorCode) {
  TRMarkupErrorSyntax = 1,              /* the markup or its <style> doesn't parse */
  TRMarkupErrorInvalidAttribute = 2,    /* an attribute value it can't use (dir=) */
  TRMarkupErrorCustomProperty = 3,      /* an undefined var() or a bad value after substitution */
  TRMarkupErrorBuild = 10,              /* building views: unknown element, missing outlet or action */
  TRMarkupErrorTemplate = 11,           /* no such <template>, or not exactly one child */
  TRMarkupErrorSample = 12              /* sample content names a view that isn't there */
};
/* userInfo keys (since 0.13): the source line and column (NSNumber) of
   syntax and build errors, and for build errors what went wrong
   (TRMarkupErrorKindKey: @"element", @"outlet", @"action" or @"prop";
   absent for other build errors). */
TR_EXTERN NSString *const TRMarkupErrorLineKey;
TR_EXTERN NSString *const TRMarkupErrorColumnKey;
TR_EXTERN NSString *const TRMarkupErrorKindKey;

@interface TRMarkupElement : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) NSDictionary<NSString *, NSString *> *attributes;
@property (nonatomic, readonly) NSArray<NSString *> *attributeOrder;
@property (nonatomic, readonly) NSArray<TRMarkupElement *> *children;
@property (nonatomic, readonly, weak, nullable) TRMarkupElement *parent;
/* Since 0.13 (roles): a component body's root, used in another
   component's slot, matches selectors as if it sat there. `host` stands in
   for its parent (the slot's element in the enclosing body, so descendant
   selectors reach that body's elements), and :first-child/:last-child
   count `use` among `siblings` (the slot's children at the use site). */
- (void)setHostParent:(nullable TRMarkupElement *)host siblings:(nullable NSArray<TRMarkupElement *> *)siblings
                  use:(nullable TRMarkupElement *)use;
/* Since 0.13 (roles): a parentless stand-in for this element (same name
   and attributes) that matches selectors as if it sat under `host` among
   `siblings` (which include this element). A role pack's rules reach the
   app's elements in its slots this way: match the stand-in against the
   pack's document. */
- (TRMarkupElement *)hostedStandInWithParent:(TRMarkupElement *)host siblings:(NSArray<TRMarkupElement *> *)siblings;
/* Text content directly inside the element, whitespace-collapsed. */
@property (nonatomic, readonly) NSString *text;
/* The element's text pieces (NSString, not collapsed) and child elements
   (TRMarkupElement) in document order: rich text like
   `Hello <b>there</b>`. */
@property (nonatomic, readonly) NSArray<id> *content;
@property (nonatomic, readonly) NSUInteger line, column;
@property (nonatomic, readonly) NSArray<NSString *> *classes;
/* The id attribute, if any. */
- (nullable NSString *)identifier;
@end

/* One matched set of declarations, with the condition it applies under
   (nil = always). */
@interface TRMatchedDeclarations : NSObject
@property (nonatomic, readonly) NSString *declarations;
@property (nonatomic, readonly, nullable) NSString *condition;
@property (nonatomic, readonly) NSUInteger line;
/* YES if the rule's selector has a structural pseudo-class (:first-child,
   :nth-child() ...; since 0.12). */
@property (nonatomic, readonly) BOOL usesStructuralPseudoClass;
@end

/* Roles (since 0.13): declarations for an element written with kind=
   (<button kind="primary">), placed under the stylesheet's and the
   style attribute's, so those still win. The view layer sets it to the
   active role pack's (TRRoles.h); nil, or a nil result, adds nothing. */
typedef NSString * _Nullable (^TRKindDeclarationsProvider)(NSString *element, NSString *kind);
TR_EXTERN void TRSetKindDeclarationsProvider(TRKindDeclarationsProvider _Nullable provider);

@interface TRMarkupDocument : NSObject

+ (nullable instancetype)documentWithContentsOfFile:(NSString *)path error:(NSError **)error;
+ (nullable instancetype)documentWithString:(NSString *)source name:(NSString *)name
                                      error:(NSError **)error;

@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) TRMarkupElement *root;
/* <template id="..."> elements, by id. */
@property (nonatomic, readonly) NSDictionary<NSString *, TRMarkupElement *> *templates;
/* The owner class named by <!-- owner: Class --> or <trellis owner="...">, if any. */
@property (nonatomic, readonly, nullable) NSString *ownerClassName;

/* The declarations that apply to an element, in cascade order (lowest
   first): built-in element defaults, matching rules by specificity then
   source order, then the inline style="" attribute. Rules inside
   @container blocks come back with their condition. Custom properties
   are resolved: declarations come back without --name entries and with
   var() replaced. */
- (NSArray<TRMatchedDeclarations *> *)declarationsForElement:(TRMarkupElement *)element;
/* The same as written (since 0.13): var() and --name entries left as
   they are, Trellis's own element defaults first (line 0). */
- (NSArray<TRMatchedDeclarations *> *)rawDeclarationsForElement:(TRMarkupElement *)element;

/* Custom properties in effect at an element (built-ins included). */
- (NSDictionary<NSString *, NSString *> *)customPropertiesForElement:(TRMarkupElement *)element;
/* The built-in tokens, for every document. Set by libTrellis from the
   theme (names starting --tr-); defaults are typical desktop values. */
+ (void)setBuiltinCustomProperties:(NSDictionary<NSString *, NSString *> *)properties;
+ (NSDictionary<NSString *, NSString *> *)builtinCustomProperties;
+ (NSDictionary<NSString *, NSString *> *)defaultBuiltinCustomProperties;
/* The theme `@theme NAME { ... }` blocks are matched against (0.14),
   compared without regard to case. Set by libTrellis with the theme
   tokens; nil (the default, as in trellis-lint) applies no @theme block. */
+ (void)setActiveThemeName:(nullable NSString *)name;
+ (nullable NSString *)activeThemeName;
/* The document's @theme blocks, in source order (for trellis-lint):
   @{@"themes": names as written, @"line": NSNumber, @"column": NSNumber}.
   Since 0.14. */
@property (nonatomic, readonly) NSArray<NSDictionary *> *themeBlocks;

/* Every element, depth first. */
- (NSArray<TRMarkupElement *> *)allElements;

@end

TR_ASSUME_NONNULL_END

#endif
