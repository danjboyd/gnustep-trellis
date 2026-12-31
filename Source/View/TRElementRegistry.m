/* TRElementRegistry.m - app-defined elements.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRElementRegistry.h"
#import "TRBinding.h"
#import "TRMarkup+Internal.h"
#import "TRMarkup+Internal.h"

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
  NSArray *states;        /* TRComponentStates' */
  NSArray *slots;         /* slot names, "" for the unnamed one */
  /* Parsed once: the body with each {prop} a placeholder character, and
     copied per use (-tr_documentForComponent:...). */
  BOOL parsedTried;
  TRMarkupDocument *parsed;     /* nil: this body takes the text path */
  NSArray *keys;                /* placeholder i (U+E000 + i) is {keys[i]} */
  BOOL keysInStyle;             /* a placeholder in class, id, style, ... */
  NSArray *styleSlots;          /* those attribute values, in element order */
  NSMutableSet *validStyles;    /* their values in copies that checked clean, */
  NSDictionary *validTokens;    /* ...under these theme tokens */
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
  NSSet *_elementNames, *_componentNames;   /* asked for every element a load builds: made once, until a registration */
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
  _elementNames = nil;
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
  if (_elementNames == nil)
    _elementNames = [[NSSet setWithArray: [_factories allKeys]] setByAddingObjectsFromArray: [_components allKeys]];
  return _elementNames;
}

- (NSSet *)componentNames
{
  if (_componentNames == nil) _componentNames = [NSSet setWithArray: [_components allKeys]];
  return _componentNames;
}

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
      TRMarkupElement *body = nil, *bad = nil;
      NSArray *states = nil;
      NSString *stateWhy = TRComponentStates(c, &states, &bad);
      if (stateWhy)
        {
          if (error) *error = TRComponentError(name, bad ?: c, stateWhy);
          return NO;
        }
      for (TRMarkupElement *k in c.children)
        {
          if ([k.name isEqualToString: @"state"]) continue;
          if ([k.name isEqualToString: @"prop"])
            {
              NSString *pn = k.attributes[@"name"];
              NSString *why = nil;
              NSDictionary *pj = TRPropJSONForElement(k, &why);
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
      d->states = states;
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
      if ([d->states count]) [_schema tr_setHasState: d->name];
      _components[d->name] = d;
      _elementNames = _componentNames = nil;
    }
  return YES;
}

- (TRComponentState *)tr_newStateForComponent:(NSString *)name props:(NSDictionary *)props error:(NSError **)error
{
  TRComponentDefinition *d = _components[name];
  if ([d->states count] == 0) return nil;
  TRComponentState *st = [TRComponentState new];
  for (NSArray *s in d->states)
    {
      NSString *text = s[2] == [NSNull null] ? nil : s[2], *why = nil;
      for (NSString *p in props)
        text = [text stringByReplacingOccurrencesOfString: [NSString stringWithFormat: @"{%@}", p] withString: TRPropText(props[p])];
      id v = TRStateInitialValue(s[1], text, s[0], &why);
      if (v == nil)
        {
          if (error) *error = TRComponentError(name, nil, why);
          return nil;
        }
      [st tr_add: s[0] type: s[1] value: v];
    }
  return st;
}

- (NSString *)expandedMarkupForComponent:(NSString *)name props:(NSDictionary *)props
{
  TRComponentDefinition *d = _components[name];
  if (d == nil) return nil;
  NSString *t = d->template;
  NSMutableString *out = [NSMutableString stringWithCapacity: [t length] + [d->styles length] + 64];
  NSUInteger i = 0, n = [t length], run = 0;   /* run: start of literal text not yet copied */
  /* Literal text is copied a run at a time (it was a character at a time,
     a string per character: most of a pack load's allocations). */
#define TR_FLUSH(upto) do { if ((upto) > run) [out appendString: [t substringWithRange: NSMakeRange(run, (upto) - run)]]; } while (0)
  while (i < n)
    {
      unichar ch = [t characterAtIndex: i];
      if ((ch == '{' || ch == '}') && i + 1 < n && [t characterAtIndex: i + 1] == ch)
        {
          TR_FLUSH(i);
          [out appendString: ch == '{' ? @"{" : @"}"];
          i += 2;
          run = i;
          continue;
        }
      if (ch == '{')
        {
          NSRange close = [t rangeOfString: @"}" options: 0 range: NSMakeRange(i + 1, n - i - 1)];
          if (close.location != NSNotFound)
            {
              TR_FLUSH(i);
              NSString *key = [t substringWithRange: NSMakeRange(i + 1, close.location - i - 1)];
              [out appendString: TREscapeXML(TRPropText(props[key]), YES)];
              i = NSMaxRange(close);
              run = i;
              continue;
            }
        }
      i++;
    }
  TR_FLUSH(n);
#undef TR_FLUSH
  [out appendString: @"\n"];
  [out appendString: d->styles];
  return out;
}
/* Off only in the test that compares the two paths. */
BOOL gTRParseComponentsOnce = YES;

#define TR_PLACEHOLDER_BASE 0xE000
#define TR_PLACEHOLDER_MAX  0x1000

static BOOL TRIsPropKey(NSString *k)
{
  NSUInteger n = [k length];
  if (n == 0) return NO;
  for (NSUInteger i = 0; i < n; i++)
    {
      unichar c = [k characterAtIndex: i];
      if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.'))
        return NO;
    }
  return YES;
}

/* The body parsed once, {prop} as placeholders, or NO when this body
   must go the text path: a {...} that isn't a plain name (it could span
   markup), a placeholder character already in the text, a comment or
   <style> (a placeholder there isn't text or an attribute value), or a
   placeholder somewhere parsing rejects (an element or attribute name):
   the text path then gives the same result, or error, as before. */
static void TRParseDefinitionOnce(TRComponentDefinition *d)
{
  d->parsedTried = YES;
  NSString *t = d->template;
  if ([t rangeOfString: @"<style"].location != NSNotFound || [t rangeOfString: @"<!--"].location != NSNotFound) return;
  NSCharacterSet *reserved = [NSCharacterSet characterSetWithRange: NSMakeRange(TR_PLACEHOLDER_BASE, TR_PLACEHOLDER_MAX)];
  if ([t rangeOfCharacterFromSet: reserved].location != NSNotFound) return;
  NSMutableArray *keys = [NSMutableArray array];
  NSMutableString *out = [NSMutableString stringWithCapacity: [t length] + [d->styles length] + 2];
  NSUInteger i = 0, n = [t length], run = 0;
#define TR_FLUSH(upto) do { if ((upto) > run) [out appendString: [t substringWithRange: NSMakeRange(run, (upto) - run)]]; } while (0)
  /* The same scan as -expandedMarkupForComponent:props:. */
  while (i < n)
    {
      unichar ch = [t characterAtIndex: i];
      if ((ch == '{' || ch == '}') && i + 1 < n && [t characterAtIndex: i + 1] == ch)
        {
          TR_FLUSH(i);
          [out appendString: ch == '{' ? @"{" : @"}"];
          i += 2;
          run = i;
          continue;
        }
      if (ch == '{')
        {
          NSRange close = [t rangeOfString: @"}" options: 0 range: NSMakeRange(i + 1, n - i - 1)];
          if (close.location != NSNotFound)
            {
              TR_FLUSH(i);
              NSString *key = [t substringWithRange: NSMakeRange(i + 1, close.location - i - 1)];
              if (!TRIsPropKey(key)) return;
              NSUInteger k = [keys indexOfObject: key];
              if (k == NSNotFound) { k = [keys count]; [keys addObject: key]; }
              if (k >= TR_PLACEHOLDER_MAX) return;
              unichar p = (unichar)(TR_PLACEHOLDER_BASE + k);
              [out appendString: [NSString stringWithCharacters: &p length: 1]];
              i = NSMaxRange(close);
              run = i;
              continue;
            }
        }
      i++;
    }
  TR_FLUSH(n);
#undef TR_FLUSH
  [out appendString: @"\n"];
  [out appendString: d->styles];
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: out
                                                          name: [NSString stringWithFormat: @"component %@", d->name]
                                                         error: NULL];
  if (doc == nil) return;
  /* The attributes styles read (selectors, element defaults, kinds). */
  static NSArray *styleAttrs;
  if (styleAttrs == nil) styleAttrs = @[@"class", @"id", @"style", @"dir", @"kind", @"spinner"];
  NSCharacterSet *used = [NSCharacterSet characterSetWithRange: NSMakeRange(TR_PLACEHOLDER_BASE, [keys count])];
  NSMutableArray *slots = [NSMutableArray array];
  for (TRMarkupElement *e in [doc allElements])
    for (NSString *a in styleAttrs)
      {
        /* Not there: nothing to check (a message to nil answers location 0,
           not NSNotFound, so ask only when there's a value). */
        NSString *v = e.attributes[a];
        if (v != nil && [v rangeOfCharacterFromSet: used].location != NSNotFound) [slots addObject: v];
      }
  d->keys = keys;
  d->keysInStyle = [slots count] > 0;
  d->styleSlots = slots;
  d->parsed = doc;
}

- (TRMarkupDocument *)tr_documentForComponent:(NSString *)name props:(NSDictionary *)props error:(NSError **)error
{
  TRComponentDefinition *d = _components[name];
  if (d == nil) return nil;
  if (gTRParseComponentsOnce)
    @synchronized (d)
      {
        if (!d->parsedTried) TRParseDefinitionOnce(d);
      }
  if (!gTRParseComponentsOnce || d->parsed == nil)
    return [TRMarkupDocument documentWithString: [self expandedMarkupForComponent: name props: props]
                                           name: [NSString stringWithFormat: @"component %@", name]
                                          error: error];
  NSUInteger nk = [d->keys count];
  NSMutableArray *values = [NSMutableArray arrayWithCapacity: nk];
  for (NSString *k in d->keys) [values addObject: TRPropText(props[k])];
  NSCharacterSet *used = nk ? [NSCharacterSet characterSetWithRange: NSMakeRange(TR_PLACEHOLDER_BASE, nk)] : nil;
  NSString *(^fn)(NSString *) = ^NSString *(NSString *s) {
    if (used == nil || [s rangeOfCharacterFromSet: used].location == NSNotFound) return s;
    NSMutableString *m = [NSMutableString stringWithCapacity: [s length] + 16];
    NSUInteger len = [s length], run = 0;
    for (NSUInteger j = 0; j < len; j++)
      {
        unichar c = [s characterAtIndex: j];
        if (c < TR_PLACEHOLDER_BASE || c >= TR_PLACEHOLDER_BASE + nk) continue;
        if (j > run) [m appendString: [s substringWithRange: NSMakeRange(run, j - run)]];
        [m appendString: values[c - TR_PLACEHOLDER_BASE]];
        run = j + 1;
      }
    if (len > run) [m appendString: [s substringFromIndex: run]];
    return m;
  };
  /* The style checks depend on the tree, which is fixed, the values put
     in the attributes styles read, and the theme's tokens and kinds (a
     new tokens dictionary whenever the theme or a pack changes): a set of
     values that checked clean under these tokens needs no second check
     (a list's rows mostly repeat them). */
  if (!d->keysInStyle) return [d->parsed tr_copySubstituting: fn validate: NO cascadeKey: @"" error: error];
  NSMutableString *styleKey = [NSMutableString string];
  for (NSString *v in d->styleSlots) { [styleKey appendString: fn(v)]; [styleKey appendString: @"\x1f"]; }
  NSDictionary *tokens = [TRMarkupDocument builtinCustomProperties];
  BOOL known;
  @synchronized (d)
    {
      if (d->validTokens != tokens) { d->validTokens = tokens; [d->validStyles removeAllObjects]; }
      known = [d->validStyles containsObject: styleKey];
    }
  TRMarkupDocument *copy = [d->parsed tr_copySubstituting: fn validate: !known cascadeKey: styleKey error: error];
  if (copy != nil && !known)
    @synchronized (d)
      {
        if (d->validStyles == nil) d->validStyles = [NSMutableSet set];
        if (d->validTokens == tokens && [d->validStyles count] < 512) [d->validStyles addObject: styleKey];
      }
  return copy;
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
