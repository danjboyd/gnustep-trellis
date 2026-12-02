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

/* One component defined as data. */
@interface TRComponentDefinition : NSObject
{
@public
  NSString *name;
  NSString *template;     /* the body as markup, slots as placeholders, {prop} left in */
  NSString *styles;       /* the library's <style> blocks */
  NSArray *slots;         /* slot names, "" for the unnamed one */
}
@end
@implementation TRComponentDefinition
@end

static NSString *TREscapeXML(NSString *s, BOOL attr)
{
  NSMutableString *m = [s mutableCopy];
  [m replaceOccurrencesOfString: @"&" withString: @"&amp;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"<" withString: @"&lt;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @">" withString: @"&gt;" options: 0 range: NSMakeRange(0, [m length])];
  if (attr) [m replaceOccurrencesOfString: @"\"" withString: @"&quot;" options: 0 range: NSMakeRange(0, [m length])];
  return m;
}

/* The element back to markup; <slot> elements become placeholders the
   loader fills: a display: contents box with the slot's default content. */
static void TRSerialize(TRMarkupElement *e, NSMutableString *out, NSMutableArray *slots)
{
  if ([e.name isEqualToString: @"slot"])
    {
      NSString *sn = e.attributes[@"name"] ?: @"";
      [slots addObject: sn];
      [out appendFormat: @"<box id=\"trslot-%@\" style=\"display: contents\">", TREscapeXML(sn, YES)];
      for (id c in e.content)
        {
          if ([c isKindOfClass: [NSString class]]) [out appendString: TREscapeXML(c, NO)];
          else TRSerialize(c, out, slots);
        }
      [out appendString: @"</box>"];
      return;
    }
  [out appendFormat: @"<%@", e.name];
  for (NSString *a in e.attributeOrder)
    [out appendFormat: @" %@=\"%@\"", a, TREscapeXML(e.attributes[a], YES)];
  if ([e.content count] == 0) { [out appendString: @"/>"]; return; }
  [out appendString: @">"];
  for (id c in e.content)
    {
      if ([c isKindOfClass: [NSString class]]) [out appendString: TREscapeXML(c, NO)];
      else TRSerialize(c, out, slots);
    }
  [out appendFormat: @"</%@>", e.name];
}

static NSError *TRComponentError(NSString *docName, TRMarkupElement *e, NSString *msg)
{
  NSString *full = e ? [NSString stringWithFormat: @"%@:%lu:%lu: %@", docName, (unsigned long)e.line,
                        (unsigned long)e.column, msg] : [NSString stringWithFormat: @"%@: %@", docName, msg];
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject: full forKey: NSLocalizedDescriptionKey];
  if (e) { info[TRMarkupErrorLineKey] = @(e.line); info[TRMarkupErrorColumnKey] = @(e.column); }
  return [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: info];
}

/* A <prop> element as the schema's JSON form. */
static NSDictionary *TRPropJSON(TRMarkupElement *p, NSString **why)
{
  NSDictionary *a = p.attributes;
  NSString *type = a[@"type"] ?: @"string";
  NSMutableDictionary *j = [NSMutableDictionary dictionaryWithObject: type forKey: @"type"];
  if (a[@"values"])
    {
      NSMutableArray *vs = [NSMutableArray array];
      for (NSString *v in [a[@"values"] componentsSeparatedByString: @","])
        {
          NSString *t = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          if ([t length]) [vs addObject: t];
        }
      j[@"values"] = vs;
    }
  NSString *req = [a[@"required"] lowercaseString];
  if ([req isEqualToString: @"yes"] || [req isEqualToString: @"true"]) j[@"required"] = @YES;
  if (a[@"min"]) j[@"min"] = @([a[@"min"] doubleValue]);
  if (a[@"max"]) j[@"max"] = @([a[@"max"] doubleValue]);
  if (a[@"description"]) j[@"description"] = a[@"description"];
  NSString *d = a[@"default"];
  if (d)
    {
      if ([type isEqualToString: @"boolean"])
        {
          NSString *l = [d lowercaseString];
          if ([l isEqualToString: @"yes"] || [l isEqualToString: @"true"]) j[@"default"] = @YES;
          else if ([l isEqualToString: @"no"] || [l isEqualToString: @"false"]) j[@"default"] = @NO;
          else { *why = [NSString stringWithFormat: @"default=\"%@\": use yes or no", d]; return nil; }
        }
      else if ([type isEqualToString: @"number"]) j[@"default"] = @([d doubleValue]);
      else if ([type isEqualToString: @"list"])
        {
          NSMutableArray *vs = [NSMutableArray array];
          for (NSString *v in [d componentsSeparatedByString: @","])
            {
              NSString *t = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
              if ([t length]) [vs addObject: t];
            }
          j[@"default"] = vs;
        }
      else j[@"default"] = d;
    }
  return j;
}

/* A prop's value as text for {name}. */
static NSString *TRPropText(id v)
{
  if (v == nil) return @"";
  if ([v isKindOfClass: [NSArray class]]) return [v componentsJoinedByString: @", "];
  if ([v isKindOfClass: [NSNumber class]])
    {
      if (strcmp([v objCType], @encode(BOOL)) == 0 || [v class] == [@YES class]) return [v boolValue] ? @"yes" : @"no";
      return [NSString stringWithFormat: @"%g", [v doubleValue]];
    }
  return [v description];
}

@implementation TRElementRegistry
{
  TRElementSchema *_schema;
  NSMutableDictionary *_factories;
  NSMutableDictionary *_components;   /* name -> TRComponentDefinition */
  NSMutableDictionary *_formatters, *_providers;
}

- (void)registerFormatter:(TRFormatter)f forName:(NSString *)name
{
  if (_formatters == nil) _formatters = [NSMutableDictionary dictionary];
  if (f) _formatters[name] = [f copy]; else [_formatters removeObjectForKey: name];
}
- (TRFormatter)formatterForName:(NSString *)name { return _formatters[name]; }
- (void)setContextProvider:(TRContextProvider)p forComponent:(NSString *)name
{
  if (_providers == nil) _providers = [NSMutableDictionary dictionary];
  if (p) _providers[name] = [p copy]; else [_providers removeObjectForKey: name];
}
- (TRContextProvider)contextProviderForComponent:(NSString *)name { return _providers[name]; }

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _schema = [TRElementSchema new];
      _factories = [NSMutableDictionary dictionary];
      _components = [NSMutableDictionary dictionary];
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

- (NSSet *)elementNames
{
  return [[NSSet setWithArray: [_factories allKeys]] setByAddingObjectsFromArray: [_components allKeys]];
}

- (NSSet *)componentNames { return [NSSet setWithArray: [_components allKeys]]; }

- (NSArray *)slotNamesForComponent:(NSString *)name
{
  TRComponentDefinition *d = _components[name];
  return d ? d->slots : nil;
}

- (BOOL)registerComponentsFromFile:(NSString *)path error:(NSError **)error
{
  NSError *err = nil;
  NSString *src = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: &err];
  if (src == nil)
    {
      if (error) *error = TRComponentError(path, nil, [NSString stringWithFormat: @"can't read the file (%@)",
                                                         [err localizedDescription] ?: @"not UTF-8"]);
      return NO;
    }
  return [self registerComponentsFromString: src name: path error: error];
}

- (BOOL)registerComponentsFromString:(NSString *)source name:(NSString *)name error:(NSError **)error
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: source name: name error: error];
  if (doc == nil) return NO;
  /* The library's stylesheets, for each expansion. */
  NSMutableString *styles = [NSMutableString string];
  NSRange r = NSMakeRange(0, [source length]);
  while (1)
    {
      NSRange open = [source rangeOfString: @"<style>" options: 0 range: r];
      if (open.location == NSNotFound) break;
      NSRange close = [source rangeOfString: @"</style>" options: 0
                                      range: NSMakeRange(NSMaxRange(open), [source length] - NSMaxRange(open))];
      if (close.location == NSNotFound) break;
      [styles appendFormat: @"<style>%@</style>\n",
        [source substringWithRange: NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))]];
      r = NSMakeRange(NSMaxRange(close), [source length] - NSMaxRange(close));
    }
  TRMarkupElement *rootEl = doc.root;
  NSArray *defs = [rootEl.name isEqualToString: @"component"] ? @[rootEl]
                : ([rootEl.name isEqualToString: @"components"] ? rootEl.children : nil);
  if (defs == nil)
    {
      if (error) *error = TRComponentError(name, rootEl, @"a component library's root is <components> (or one <component>)");
      return NO;
    }
  NSMutableArray *pending = [NSMutableArray array];
  for (TRMarkupElement *c in defs)
    {
      if (![c.name isEqualToString: @"component"])
        {
          if (error) *error = TRComponentError(name, c, [NSString stringWithFormat: @"<%@> in a component library: only <component>", c.name]);
          return NO;
        }
      NSString *cn = c.attributes[@"name"];
      NSMutableDictionary *props = [NSMutableDictionary dictionary];
      TRMarkupElement *body = nil;
      for (TRMarkupElement *k in c.children)
        {
          if ([k.name isEqualToString: @"prop"])
            {
              NSString *pn = k.attributes[@"name"];
              NSString *why = nil;
              NSDictionary *pj = TRPropJSON(k, &why);
              TRProp *p = pj ? [TRProp propWithJSONObject: pj] : nil;
              if ([pn length] == 0 || p == nil)
                {
                  if (error) *error = TRComponentError(name, k, why ?: [NSString stringWithFormat:
                    @"<prop>: needs a name and a valid type (string, boolean, number, enum, list or keyPath; enum and list need values=)"]);
                  return NO;
                }
              props[pn] = p;
            }
          else if (body == nil) body = k;
          else
            {
              if (error) *error = TRComponentError(name, k, [NSString stringWithFormat:
                @"<component name=\"%@\"> has more than one body element (<%@> after <%@>)", cn, k.name, body.name]);
              return NO;
            }
        }
      if (body == nil || ![@[@"column", @"row", @"box"] containsObject: body.name])
        {
          if (error) *error = TRComponentError(name, body ?: c, [NSString stringWithFormat:
            @"<component name=\"%@\">: its body is one <column>, <row> or <box>", cn]);
          return NO;
        }
      NSMutableString *tpl = [NSMutableString string];
      NSMutableArray *slots = [NSMutableArray array];
      TRSerialize(body, tpl, slots);
      if ([[NSSet setWithArray: slots] count] != [slots count])
        {
          if (error) *error = TRComponentError(name, c, [NSString stringWithFormat: @"<component name=\"%@\">: a slot name is used twice", cn]);
          return NO;
        }
      NSError *err = nil;
      TRElementSchema *trial = [_schema copy];
      if (![trial addElement: cn ?: @"" props: props acceptsChildren: [slots count] > 0 error: &err])
        {
          if (error) *error = TRComponentError(name, c, [err localizedDescription]);
          return NO;
        }
      TRComponentDefinition *d = [TRComponentDefinition new];
      d->name = cn;
      d->template = tpl;
      d->styles = styles;
      d->slots = slots;
      [pending addObject: @[d, props, c.attributes[@"description"] ?: @""]];
    }
  for (NSArray *p in pending)
    {
      TRComponentDefinition *d = p[0];
      NSError *err = nil;
      if (![_schema addElement: d->name props: p[1] acceptsChildren: [d->slots count] > 0 error: &err])
        {
          if (error) *error = err;
          return NO;
        }
      if ([p[2] length]) [_schema setSummary: p[2] forElement: d->name];
      _components[d->name] = d;
    }
  return YES;
}

- (NSString *)expandedMarkupForComponent:(NSString *)name props:(NSDictionary *)props
{
  TRComponentDefinition *d = _components[name];
  if (d == nil) return nil;
  NSString *t = d->template;
  NSMutableString *out = [NSMutableString stringWithCapacity: [t length] + 64];
  NSUInteger i = 0, n = [t length];
  while (i < n)
    {
      unichar ch = [t characterAtIndex: i];
      if (ch == '{' && i + 1 < n && [t characterAtIndex: i + 1] == '{') { [out appendString: @"{"]; i += 2; continue; }
      if (ch == '}' && i + 1 < n && [t characterAtIndex: i + 1] == '}') { [out appendString: @"}"]; i += 2; continue; }
      if (ch == '{')
        {
          NSRange close = [t rangeOfString: @"}" options: 0 range: NSMakeRange(i + 1, n - i - 1)];
          if (close.location != NSNotFound)
            {
              NSString *key = [t substringWithRange: NSMakeRange(i + 1, close.location - i - 1)];
              [out appendString: TREscapeXML(TRPropText(props[key]), YES)];
              i = NSMaxRange(close);
              continue;
            }
        }
      [out appendFormat: @"%C", ch];
      i++;
    }
  [out appendString: @"\n"];
  [out appendString: d->styles];
  return out;
}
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
