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
/* The schema as JSON for trellis-lint --schema, with an allow-list if
   given. */
- (NSData *)schemaJSONWithAllowedElements:(nullable NSSet<NSString *> *)allowed;
@end

TR_ASSUME_NONNULL_END

#endif
