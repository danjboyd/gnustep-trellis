/* TRElementRegistry.h - app-defined elements for .trellis documents
   (since 0.13): <mail-lane kind="needs-me" items="lanes.needsMe"/> built
   by a factory the app registers, with typed, checked props.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRELEMENTREGISTRY_H
#define TRELLIS_TRELEMENTREGISTRY_H

#import <AppKit/AppKit.h>
#import "TRElementSchema.h"

TR_ASSUME_NONNULL_BEGIN

/* What a factory gets for one element. */
TR_MAIN_THREAD
@interface TRElementContext : NSObject
/* The props, checked and typed (NSString, NSNumber, NSArray of NSString
   for a list), defaults filled in; absent optional props are absent. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, id> *props;
@property (nonatomic, readonly, copy) NSString *elementName;
/* The element's id attribute, if any (the loader binds the outlet). */
@property (nonatomic, readonly, copy, nullable) NSString *identifier;
/* The loader's owner, for actions; nil while inspecting. */
@property (nonatomic, readonly, weak, nullable) id owner;
/* YES under TRLintFindingsForDocument or TRSnapshot: build the view as it
   would look, but don't reach into the app (owner, data, timers). */
@property (nonatomic, readonly) BOOL isInspecting;
/* Where the element is, for the factory's own errors. */
@property (nonatomic, readonly) NSUInteger line;
- (instancetype)init TR_UNAVAILABLE;
+ (instancetype)new TR_UNAVAILABLE;
@end

/* Returns the element's view, or nil and an error (reported at the
   element's line, rule build). With acceptsChildren the view must be a
   TRBoxView; the element's children are built into it. */
typedef NSView * _Nullable (^TRElementFactory)(TRElementContext *context, NSError **error);

/* format="name" on a bound element (since 0.13): the value in, an
   NSString or NSAttributedString out (nil renders empty). */
typedef id _Nullable (^TRFormatter)(id _Nullable value);
/* The data a component's bindings see besides its props, for one use
   (since 0.13): for example the rows a "query" prop selects. */
typedef id _Nullable (^TRContextProvider)(TRElementContext *context);

TR_MAIN_THREAD
@interface TRElementRegistry : NSObject
/* NO and an error for a bad name (lower-case letters, digits, '-'; not a
   built-in element; not registered yet) or prop (not one of the common
   attributes: TRCommonElementAttributes()). */
- (BOOL)registerElement:(NSString *)name
                  props:(NSDictionary<NSString *, TRProp *> *)props
        acceptsChildren:(BOOL)acceptsChildren
                factory:(TRElementFactory)factory
                  error:(NSError **)error;
/* The same without children; raises NSInvalidArgumentException on a bad
   name or prop (a programming error). */
- (void)registerElement:(NSString *)name
                  props:(NSDictionary<NSString *, TRProp *> *)props
                factory:(TRElementFactory)factory;
@property (nonatomic, readonly, copy) NSSet<NSString *> *elementNames;
/* One line saying what an element is for, exported with the schema. */
- (void)setSummary:(NSString *)summary forElement:(NSString *)name;
/* The props and children flags, without factories (Foundation only). */
@property (nonatomic, readonly, copy) TRElementSchema *schema;
- (nullable TRElementFactory)factoryForElement:(NSString *)name;
/* Components defined as data (since 0.13): a library document

     <components>
       <component name="mail-row" description="One thread in a lane">
         <prop name="from" type="string" required="yes"/>
         <prop name="unread" type="boolean" default="no"/>
         <prop name="density" type="enum" values="comfortable, compact" default="comfortable"/>
         <row class="mail-row {density}">
           <label class="from">{from}</label>
           <slot name="actions"/>
           <slot name="empty"><label>Nothing here.</label></slot>
         </row>
       </component>
     </components>
     <style> .mail-row { gap: 6px } </style>

   registers each <component> as an element: its <prop>s (type string,
   boolean, number, enum, list or keyPath; values=, default=, required=,
   min=, max=, description=) are checked like a registered element's, and
   its body (one <column>, <row> or <box>) is expanded where it is used:
   {name} in its text and attributes becomes the prop's value ({{ and }}
   for literal braces), and each <slot> takes the use site's children with
   slot="that name" (unnamed slot: children without slot=), or keeps its
   own default content when there are none. The body is styled by the
   library's <style>, ids in it are not outlets, its actions go to the
   owner, and it may use other components. The use site's class= and
   style= add to the body root's own style. NO and an error (with the
   line) for a definition that doesn't check.

   <state name="open" type="boolean" default="no"/> beside the <prop>s
   (since 0.15) is a value each use has of its own: the body's bindings
   read it by name and bind-value= writes it (+[TRLoader
   stateOfComponent:] from code). */
- (BOOL)registerComponentsFromString:(NSString *)source name:(NSString *)name error:(NSError **)error;
- (BOOL)registerComponentsFromFile:(NSString *)path error:(NSError **)error;
/* Formatters for format= (since 0.13). */
- (void)registerFormatter:(TRFormatter)formatter forName:(NSString *)name;
- (nullable TRFormatter)formatterForName:(NSString *)name;
/* What a component's bind= paths see besides its props (since 0.13):
   called for each use with its typed props; inside the component,
   bind="rows" reads [provided valueForKeyPath:@"rows"] and follows its
   changes (KVO) while bind="title" reads the title prop. */
- (void)setContextProvider:(nullable TRContextProvider)provider forComponent:(NSString *)name;
- (nullable TRContextProvider)contextProviderForComponent:(NSString *)name;
/* The names of the components registered (a subset of elementNames). */
@property (nonatomic, readonly, copy) NSSet<NSString *> *componentNames;
/* The markup a component use expands to, with its library's <style>
   (for the loader; also handy to inspect what an agent's use produces). */
- (nullable NSString *)expandedMarkupForComponent:(NSString *)name props:(NSDictionary<NSString *, id> *)props;
/* The slot names of a component ("" is the unnamed slot). */
- (nullable NSArray<NSString *> *)slotNamesForComponent:(NSString *)name;
/* The schema as JSON for trellis-lint --schema, with an allow-list if
   given. */
- (NSData *)schemaJSONWithAllowedElements:(nullable NSSet<NSString *> *)allowed;
@end

TR_ASSUME_NONNULL_END

#endif
