/* TRElementRegistry.m - app-defined elements.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRElementRegistry.h"

@implementation TRElementContext
{
  NSDictionary *_props;
  NSString *_name, *_identifier;
  __weak id _owner;
  BOOL _inspecting;
  NSUInteger _line;
}

- (instancetype)initWithProps:(NSDictionary *)props name:(NSString *)name identifier:(NSString *)ident
                        owner:(id)owner inspecting:(BOOL)inspecting line:(NSUInteger)line
{
  if ((self = [super init]) != nil)
    {
      _props = [props copy];
      _name = [name copy];
      _identifier = [ident copy];
      _owner = owner;
      _inspecting = inspecting;
      _line = line;
    }
  return self;
}

- (NSDictionary *)props { return _props; }
- (NSString *)elementName { return _name; }
- (NSString *)identifier { return _identifier; }
- (id)owner { return _owner; }
- (BOOL)isInspecting { return _inspecting; }
- (NSUInteger)line { return _line; }
@end

@implementation TRElementRegistry
{
  TRElementSchema *_schema;
  NSMutableDictionary *_factories;
}

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _schema = [TRElementSchema new];
      _factories = [NSMutableDictionary dictionary];
    }
  return self;
}

- (BOOL)registerElement:(NSString *)name props:(NSDictionary *)props acceptsChildren:(BOOL)accepts
                factory:(TRElementFactory)factory error:(NSError **)error
{
  if (factory == nil)
    {
      if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild
                                          userInfo: @{NSLocalizedDescriptionKey: [NSString stringWithFormat: @"<%@>: no factory", name]}];
      return NO;
    }
  if (![_schema addElement: name props: props ?: @{} acceptsChildren: accepts error: error]) return NO;
  _factories[name] = [factory copy];
  return YES;
}

- (void)registerElement:(NSString *)name props:(NSDictionary *)props factory:(TRElementFactory)factory
{
  NSError *err = nil;
  if (![self registerElement: name props: props acceptsChildren: NO factory: factory error: &err])
    [NSException raise: NSInvalidArgumentException format: @"%@", [err localizedDescription]];
}

- (NSSet *)elementNames { return [NSSet setWithArray: [_factories allKeys]]; }
- (void)setSummary:(NSString *)summary forElement:(NSString *)name { [_schema setSummary: summary forElement: name]; }
- (TRElementSchema *)schema { return [_schema copy]; }
- (TRElementFactory)factoryForElement:(NSString *)name { return _factories[name]; }

- (NSData *)schemaJSONWithAllowedElements:(NSSet *)allowed
{
  TRElementSchema *s = [_schema copy];
  s.allowedElements = allowed;
  return [NSJSONSerialization dataWithJSONObject: [s JSONObject]
                                         options: NSJSONWritingPrettyPrinted error: NULL] ?: [NSData data];
}

@end
