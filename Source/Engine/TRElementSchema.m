/* TRElementSchema.m - app-defined elements: props and the allow-list.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRElementSchema.h"
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

/* ---- Props ---- */

@implementation TRProp
{
  TRPropType _type;
  NSArray *_values;
  id _default;
  BOOL _required;
  NSNumber *_min, *_max;
  NSString *_summary;
}

- (instancetype)initWithType:(TRPropType)t values:(NSArray *)v default:(id)d required:(BOOL)r
{
  if ((self = [super init]) != nil)
    {
      _type = t;
      _values = [v copy];
      _default = d;
      _required = r;
    }
  return self;
}

- (TRProp *)copyWithMin:(NSNumber *)mn max:(NSNumber *)mx summary:(NSString *)summary
{
  TRProp *p = [[TRProp alloc] initWithType: _type values: _values default: _default required: _required];
  p->_min = mn;
  p->_max = mx;
  p->_summary = [summary copy];
  return p;
}

- (id)copyWithZone:(NSZone *)zone { (void)zone; return self; }
- (NSNumber *)minimum { return _min; }
- (NSNumber *)maximum { return _max; }
- (NSString *)summary { return _summary; }
- (TRProp *)describedAs:(NSString *)summary { return [self copyWithMin: _min max: _max summary: summary]; }
- (TRPropType)type { return _type; }
- (NSArray *)values { return _values; }
- (id)defaultValue { return _default; }
- (BOOL)isRequired { return _required; }

+ (instancetype)string { return [[self alloc] initWithType: TRPropTypeString values: nil default: nil required: NO]; }
+ (instancetype)stringWithDefault:(NSString *)v { return [[self alloc] initWithType: TRPropTypeString values: nil default: [v copy] required: NO]; }
+ (instancetype)boolean:(BOOL)d { return [[self alloc] initWithType: TRPropTypeBoolean values: nil default: @(d) required: NO]; }
+ (instancetype)booleanWithoutDefault { return [[self alloc] initWithType: TRPropTypeBoolean values: nil default: nil required: NO]; }
+ (instancetype)number { return [[self alloc] initWithType: TRPropTypeNumber values: nil default: nil required: NO]; }
+ (instancetype)numberWithDefault:(double)v { return [[self alloc] initWithType: TRPropTypeNumber values: nil default: @(v) required: NO]; }
+ (instancetype)numberFrom:(double)mn to:(double)mx
{
  return [[self number] copyWithMin: @(mn) max: @(mx) summary: nil];
}
+ (instancetype)numberFrom:(double)mn to:(double)mx default:(double)v
{
  return [[self numberWithDefault: v] copyWithMin: @(mn) max: @(mx) summary: nil];
}
+ (instancetype)enumOf:(NSArray *)values { return [[self alloc] initWithType: TRPropTypeEnum values: values default: nil required: NO]; }
+ (instancetype)enumOf:(NSArray *)values default:(NSString *)v
{
  return [[self alloc] initWithType: TRPropTypeEnum values: values default: [v copy] required: NO];
}
+ (instancetype)listOf:(NSArray *)values { return [[self alloc] initWithType: TRPropTypeList values: values default: nil required: NO]; }
+ (instancetype)keyPath { return [[self alloc] initWithType: TRPropTypeKeyPath values: nil default: nil required: NO]; }

- (TRProp *)required
{
  TRProp *p = [[TRProp alloc] initWithType: _type values: _values default: nil required: YES];
  return [p copyWithMin: _min max: _max summary: _summary];
}

static NSString *TRPropTypeName(TRPropType t)
{
  switch (t)
    {
      case TRPropTypeString: return @"string";
      case TRPropTypeBoolean: return @"boolean";
      case TRPropTypeNumber: return @"number";
      case TRPropTypeEnum: return @"enum";
      case TRPropTypeList: return @"list";
      case TRPropTypeKeyPath: return @"keyPath";
    }
  return @"string";
}

- (NSDictionary *)JSONObject
{
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject: TRPropTypeName(_type) forKey: @"type"];
  if (_values) d[@"values"] = _values;
  if (_default) d[@"default"] = _default;
  if (_required) d[@"required"] = @YES;
  if (_min) d[@"min"] = _min;
  if (_max) d[@"max"] = _max;
  if (_summary) d[@"description"] = _summary;
  return d;
}

+ (instancetype)propWithJSONObject:(id)j
{
  if (![j isKindOfClass: [NSDictionary class]]) return nil;
  NSString *t = j[@"type"];
  NSArray *v = j[@"values"];
  if (v && ![v isKindOfClass: [NSArray class]]) return nil;
  TRPropType type;
  if ([t isEqualToString: @"string"]) type = TRPropTypeString;
  else if ([t isEqualToString: @"boolean"]) type = TRPropTypeBoolean;
  else if ([t isEqualToString: @"number"]) type = TRPropTypeNumber;
  else if ([t isEqualToString: @"enum"]) type = TRPropTypeEnum;
  else if ([t isEqualToString: @"list"]) type = TRPropTypeList;
  else if ([t isEqualToString: @"keyPath"]) type = TRPropTypeKeyPath;
  else return nil;
  if ((type == TRPropTypeEnum || type == TRPropTypeList) && [v count] == 0) return nil;
  NSNumber *mn = [j[@"min"] isKindOfClass: [NSNumber class]] ? j[@"min"] : nil;
  NSNumber *mx = [j[@"max"] isKindOfClass: [NSNumber class]] ? j[@"max"] : nil;
  NSString *desc = [j[@"description"] isKindOfClass: [NSString class]] ? j[@"description"] : nil;
  return [[[TRProp alloc] initWithType: type values: v default: j[@"default"] required: [j[@"required"] boolValue]]
           copyWithMin: mn max: mx summary: desc];
}
@end

NSSet<NSString *> *TRRoleElementNames(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"window-header", @"nav-sidebar", @"nav-item", @"row-list", @"list-row",
                                 @"group", @"entry-row", @"tag", @"badge", @"view-switcher", @"view-item",
                                 @"banner", @"toast", @"empty-state", @"card", @"dialog", @"kbd", @"switch-row", @"page", @"form-actions", @"person", nil];
  });
  return set;
}

BOOL TRIsThemeSpecificAttribute(NSString *name)
{
  return [name hasPrefix: @"gnome-"] || [name hasPrefix: @"winui-"] || [name hasPrefix: @"mac-"];
}

NSSet<NSString *> *TRCommonElementAttributes(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"id", @"class", @"style", @"hidden", @"no-outlet", @"a11y-label",
                                 @"role", @"tabindex", @"label-for", @"disabled", @"dir", @"slot", @"arg",
                                 @"bind", @"bind-hidden", @"bind-invalid", @"format", @"icon", nil];
  });
  return set;
}

/* ---- Schema ---- */

static NSError *TRSchemaError(TRMarkupDocument *doc, TRMarkupElement *e, NSString *kind, NSString *msg)
{
  NSString *full = doc ? [NSString stringWithFormat: @"%@:%lu:%lu: %@", doc.name,
                           (unsigned long)e.line, (unsigned long)e.column, msg] : msg;
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject: full forKey: NSLocalizedDescriptionKey];
  info[@"TRSchemaMessage"] = msg;
  if (e)
    {
      info[TRMarkupErrorLineKey] = @(e.line);
      info[TRMarkupErrorColumnKey] = @(e.column);
    }
  if (kind) info[TRMarkupErrorKindKey] = kind;
  return [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: info];
}

static BOOL TRValidName(NSString *n)
{
  if ([n length] == 0) return NO;
  unichar c0 = [n characterAtIndex: 0];
  if (!(c0 >= 'a' && c0 <= 'z')) return NO;
  for (NSUInteger i = 0; i < [n length]; i++)
    {
      unichar c = [n characterAtIndex: i];
      if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-')) return NO;
    }
  return YES;
}

static BOOL TRIsKeyPath(NSString *s)
{
  NSArray *parts = [s componentsSeparatedByString: @"."];
  for (NSString *p in parts)
    {
      if ([p length] == 0) return NO;
      unichar c0 = [p characterAtIndex: 0];
      if (!((c0 >= 'a' && c0 <= 'z') || (c0 >= 'A' && c0 <= 'Z') || c0 == '_' || c0 == '@')) return NO;
      for (NSUInteger i = 1; i < [p length]; i++)
        {
          unichar c = [p characterAtIndex: i];
          if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_')) return NO;
        }
    }
  return [parts count] > 0;
}

static NSString *TROrList(NSArray *values)
{
  if ([values count] <= 1) return [values firstObject] ?: @"";
  NSArray *head = [values subarrayWithRange: NSMakeRange(0, [values count] - 1)];
  return [NSString stringWithFormat: @"%@ or %@", [head componentsJoinedByString: @", "], [values lastObject]];
}

@implementation TRElementSchema
{
  NSMutableDictionary *_elements;
  NSMutableSet *_children;
  NSSet *_allowed;
  NSMutableDictionary *_summaries;
}

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _elements = [NSMutableDictionary dictionary];
      _children = [NSMutableSet set];
      _summaries = [NSMutableDictionary dictionary];
    }
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  (void)zone;
  TRElementSchema *c = [TRElementSchema new];
  [c->_elements addEntriesFromDictionary: _elements];
  [c->_children unionSet: _children];
  [c->_summaries addEntriesFromDictionary: _summaries];
  c->_allowed = _allowed;
  return c;
}

+ (NSSet *)builtInElementNames
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"column", @"row", @"box", @"scroll", @"virtual", @"label", @"text",
                                 @"field", @"button", @"checkbox", @"radio", @"popup", @"image", @"slider",
                                 @"progress", @"separator", @"spacer", @"view", @"split", @"segmented",
                                 @"textarea", @"popover", @"tokens", @"switch", nil];
  });
  return set;
}

- (NSDictionary *)elements { return [_elements copy]; }
- (NSSet *)elementsAcceptingChildren { return [_children copy]; }
- (NSDictionary *)elementSummaries { return [_summaries copy]; }
- (void)setSummary:(NSString *)summary forElement:(NSString *)name
{
  if (summary) _summaries[name] = [summary copy]; else [_summaries removeObjectForKey: name];
}
- (NSSet *)allowedElements { return _allowed; }
- (void)setAllowedElements:(NSSet *)allowed { _allowed = [allowed copy]; }

- (BOOL)addElement:(NSString *)name props:(NSDictionary *)props acceptsChildren:(BOOL)accepts error:(NSError **)error
{
  NSString *why = nil;
  if (!TRValidName(name)) why = [NSString stringWithFormat: @"\"%@\" is not an element name (lower-case letters, digits and -)", name];
  else if ([[TRElementSchema builtInElementNames] containsObject: name])
    why = [NSString stringWithFormat: @"<%@> is a built-in element", name];
  else if (_elements[name]) why = [NSString stringWithFormat: @"<%@> is already registered", name];
  else
    for (NSString *p in props)
      {
        if (!TRValidName(p)) { why = [NSString stringWithFormat: @"<%@>: \"%@\" is not a prop name", name, p]; break; }
        if ([TRCommonElementAttributes() containsObject: p])
          { why = [NSString stringWithFormat: @"<%@>: \"%@\" is an attribute every element has", name, p]; break; }
        if (![props[p] isKindOfClass: [TRProp class]]) { why = [NSString stringWithFormat: @"<%@>: %@ is not a TRProp", name, p]; break; }
      }
  if (why)
    {
      if (error) *error = TRSchemaError(nil, nil, nil, why);
      return NO;
    }
  _elements[name] = [props copy];
  if (accepts) [_children addObject: name];
  return YES;
}

- (NSDictionary *)JSONObject
{
  NSMutableDictionary *els = [NSMutableDictionary dictionary];
  for (NSString *name in _elements)
    {
      NSMutableDictionary *props = [NSMutableDictionary dictionary];
      NSDictionary *ps = _elements[name];
      for (NSString *p in ps) props[p] = [ps[p] JSONObject];
      NSMutableDictionary *e = [NSMutableDictionary dictionaryWithObject: props forKey: @"props"];
      if ([_children containsObject: name]) e[@"children"] = @YES;
      if (_summaries[name]) e[@"description"] = _summaries[name];
      els[name] = e;
    }
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithObject: els forKey: @"elements"];
  if (_allowed) d[@"allowed"] = [[_allowed allObjects] sortedArrayUsingSelector: @selector(compare:)];
  return d;
}

+ (instancetype)schemaWithJSONObject:(NSDictionary *)json error:(NSError **)error
{
  TRElementSchema *s = [TRElementSchema new];
  NSDictionary *els = [json isKindOfClass: [NSDictionary class]] ? json[@"elements"] : nil;
  if (![els isKindOfClass: [NSDictionary class]])
    {
      if (error) *error = TRSchemaError(nil, nil, nil, @"schema: no \"elements\" object");
      return nil;
    }
  for (NSString *name in els)
    {
      NSDictionary *e = els[name];
      NSDictionary *pj = [e isKindOfClass: [NSDictionary class]] ? e[@"props"] : nil;
      NSMutableDictionary *props = [NSMutableDictionary dictionary];
      for (NSString *p in ([pj isKindOfClass: [NSDictionary class]] ? pj : @{}))
        {
          TRProp *prop = [TRProp propWithJSONObject: pj[p]];
          if (prop == nil)
            {
              if (error) *error = TRSchemaError(nil, nil, nil, [NSString stringWithFormat: @"schema: <%@> prop %@ is not valid", name, p]);
              return nil;
            }
          props[p] = prop;
        }
      if (![s addElement: name props: props acceptsChildren: [e[@"children"] boolValue] error: error]) return nil;
      if ([e[@"description"] isKindOfClass: [NSString class]]) [s setSummary: e[@"description"] forElement: name];
    }
  NSArray *allowed = json[@"allowed"];
  if ([allowed isKindOfClass: [NSArray class]]) s.allowedElements = [NSSet setWithArray: allowed];
  return s;
}

static id TRCheckValue(TRProp *p, NSString *raw, NSString *name, NSString *prop, NSString **why)
{
  switch (p.type)
    {
      case TRPropTypeString:
        return raw;
      case TRPropTypeBoolean:
        {
          NSString *l = [raw lowercaseString];
          if ([l isEqualToString: @"yes"] || [l isEqualToString: @"true"]) return @YES;
          if ([l isEqualToString: @"no"] || [l isEqualToString: @"false"]) return @NO;
          *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: use yes or no", name, prop, raw];
          return nil;
        }
      case TRPropTypeNumber:
        {
          NSScanner *sc = [NSScanner scannerWithString: raw];
          double d;
          if (!([raw length] && [sc scanDouble: &d] && [sc isAtEnd] && isfinite(d)))
            {
              *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: not a number", name, prop, raw];
              return nil;
            }
          if ((p.minimum && d < [p.minimum doubleValue]) || (p.maximum && d > [p.maximum doubleValue]))
            {
              *why = p.minimum && p.maximum
                ? [NSString stringWithFormat: @"<%@ %@=\"%@\">: use a number from %@ to %@", name, prop, raw, p.minimum, p.maximum]
                : p.minimum ? [NSString stringWithFormat: @"<%@ %@=\"%@\">: use %@ or more", name, prop, raw, p.minimum]
                            : [NSString stringWithFormat: @"<%@ %@=\"%@\">: use %@ or less", name, prop, raw, p.maximum];
              return nil;
            }
          return @(d);
        }
      case TRPropTypeEnum:
        if ([p.values containsObject: raw]) return raw;
        *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: use %@", name, prop, raw, TROrList(p.values)];
        return nil;
      case TRPropTypeList:
        {
          NSMutableArray *out = [NSMutableArray array];
          NSString *trimmed = [raw stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          if ([trimmed length] == 0) return out;
          for (NSString *piece in [raw componentsSeparatedByString: @","])
            {
              NSString *t = [piece stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
              if (![p.values containsObject: t])
                {
                  *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: %@ is not one of %@", name, prop, raw,
                           [t length] ? t : @"an empty item", [p.values componentsJoinedByString: @", "]];
                  return nil;
                }
              if ([out containsObject: t])
                {
                  *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: %@ is listed twice", name, prop, raw, t];
                  return nil;
                }
              [out addObject: t];
            }
          return out;
        }
      case TRPropTypeKeyPath:
        if (TRIsKeyPath(raw)) return raw;
        *why = [NSString stringWithFormat: @"<%@ %@=\"%@\">: not a key path (names joined by dots)", name, prop, raw];
        return nil;
    }
  return raw;
}

- (NSDictionary *)checkElement:(TRMarkupElement *)e inDocument:(TRMarkupDocument *)doc error:(NSError **)error
{
  NSString *name = e.name;
  NSDictionary *props = _elements[name];
  /* A role is known too, unless a registered element of that name shadows it. */
  BOOL builtIn = [[TRElementSchema builtInElementNames] containsObject: name] || [TRRoleElementNames() containsObject: name];
  if (_allowed && ![_allowed containsObject: name])
    {
      if (error)
        *error = TRSchemaError(doc, e, @"element", [NSString stringWithFormat: @"<%@> is not allowed here (allowed: %@)", name,
                   [[[_allowed allObjects] sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @", "]]);
      return nil;
    }
  if (props == nil)
    {
      if (builtIn) return @{};
      if (error) *error = TRSchemaError(doc, e, @"element", [NSString stringWithFormat: @"unknown element <%@>", name]);
      return nil;
    }
  NSUInteger kids = 0;
  for (TRMarkupElement *c in e.children) if (![c.name isEqualToString: @"fallback"]) kids++;   /* an error boundary's */
  if (kids && ![_children containsObject: name])
    {
      if (error)
        *error = TRSchemaError(doc, e, @"element", [NSString stringWithFormat: @"<%@> has no children (register it with acceptsChildren)", name]);
      return nil;
    }
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  NSDictionary *a = e.attributes;
  for (NSString *attr in e.attributeOrder)
    {
      if ([TRCommonElementAttributes() containsObject: attr] || [attr hasPrefix: @"data-"]) continue;
      if (TRIsThemeSpecificAttribute(attr) && [TRRoleElementNames() containsObject: name])
        {
          out[attr] = a[attr];
          continue;
        }
      TRProp *p = props[attr];
      if (p == nil)
        {
          if (error)
            *error = TRSchemaError(doc, e, @"prop", [NSString stringWithFormat: @"<%@>: unknown prop \"%@\" (props: %@)", name, attr,
                       [[[props allKeys] sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @", "]]);
          return nil;
        }
      NSString *why = nil;
      id v = TRCheckValue(p, a[attr], name, attr, &why);
      if (v == nil)
        {
          if (error) *error = TRSchemaError(doc, e, @"prop", why);
          return nil;
        }
      out[attr] = v;
    }
  for (NSString *pn in [[props allKeys] sortedArrayUsingSelector: @selector(compare:)])
    {
      if (out[pn]) continue;
      TRProp *p = props[pn];
      if (p.isRequired)
        {
          if (error) *error = TRSchemaError(doc, e, @"prop", [NSString stringWithFormat: @"<%@>: missing required prop %@", name, pn]);
          return nil;
        }
      if (p.defaultValue) out[pn] = p.defaultValue;
    }
  return out;
}

static void TRCollectFindings(TRElementSchema *s, TRMarkupElement *e, TRMarkupDocument *doc, NSString *path,
                              NSSet *inlineNames, NSMutableArray *out)
{
  NSString *n = e.name;
  /* Elements inside a view-building element that the view handles itself
     (rich-text runs, popup and segmented items, a virtual's templates). */
  BOOL handled = [inlineNames containsObject: n] || [n isEqualToString: @"item"] || [n isEqualToString: @"template"]
                 || [n isEqualToString: @"fallback"];
  if (!handled)
    {
      NSError *err = nil;
      if ([s checkElement: e inDocument: doc error: &err] == nil)
        [out addObject: @{@"rule": err.userInfo[TRMarkupErrorKindKey] ?: @"build", @"severity": @"error",
                          @"path": path, @"message": err.userInfo[@"TRSchemaMessage"] ?: [err localizedDescription],
                          @"line": err.userInfo[TRMarkupErrorLineKey] ?: @0,
                          @"column": err.userInfo[TRMarkupErrorColumnKey] ?: @0}];
    }
  NSUInteger i = 0;
  for (TRMarkupElement *c in e.children)
    TRCollectFindings(s, c, doc, [path stringByAppendingFormat: @"/%lu", (unsigned long)i++], inlineNames, out);
}

- (NSArray *)findingsForDocument:(TRMarkupDocument *)doc
{
  NSMutableArray *out = [NSMutableArray array];
  NSSet *inl = [NSSet setWithObjects: @"b", @"strong", @"i", @"em", @"code", @"a", @"br", @"span", nil];
  TRCollectFindings(self, doc.root, doc, @"root", inl, out);
  for (NSString *tid in doc.templates)
    {
      TRMarkupElement *t = doc.templates[tid];
      NSUInteger i = 0;
      for (TRMarkupElement *c in t.children)
        TRCollectFindings(self, c, doc, [NSString stringWithFormat: @"template:%@/%lu", tid, (unsigned long)i++], inl, out);
    }
  return out;
}

@end


/* ---- Tokens only ---- */

static NSSet *TRCSSColourNames(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithArray: [@"aliceblue antiquewhite aqua aquamarine azure beige bisque black blanchedalmond blue "
      @"blueviolet brown burlywood cadetblue chartreuse chocolate coral cornflowerblue cornsilk crimson cyan darkblue "
      @"darkcyan darkgoldenrod darkgray darkgreen darkgrey darkkhaki darkmagenta darkolivegreen darkorange darkorchid "
      @"darkred darksalmon darkseagreen darkslateblue darkslategray darkturquoise darkviolet deeppink deepskyblue "
      @"dimgray dodgerblue firebrick floralwhite forestgreen fuchsia gainsboro ghostwhite gold goldenrod gray green "
      @"greenyellow grey honeydew hotpink indianred indigo ivory khaki lavender lawngreen lemonchiffon lightblue "
      @"lightcoral lightcyan lightgray lightgreen lightgrey lightpink lightsalmon lightseagreen lightskyblue "
      @"lightslategray lightsteelblue lightyellow lime limegreen linen magenta maroon mediumblue mediumorchid "
      @"mediumpurple mediumseagreen mediumslateblue mediumspringgreen mediumturquoise mediumvioletred midnightblue "
      @"mintcream mistyrose moccasin navajowhite navy oldlace olive olivedrab orange orangered orchid palegreen "
      @"paleturquoise palevioletred papayawhip peachpuff peru pink plum powderblue purple rebeccapurple red rosybrown "
      @"royalblue saddlebrown salmon sandybrown seagreen seashell sienna silver skyblue slateblue slategray snow "
      @"springgreen steelblue tan teal thistle tomato turquoise violet wheat white whitesmoke yellow yellowgreen"
      componentsSeparatedByString: @" "]];
  });
  return set;
}

static BOOL TRIsColourProperty(NSString *p)
{
  return [p isEqualToString: @"color"] || [p hasPrefix: @"background"] || [p hasSuffix: @"shadow"] /* any shadow colour, whether or not Trellis draws it */
      || ([p hasPrefix: @"border"] && ([p hasSuffix: @"color"] || [p isEqualToString: @"border"]
                                      || [@[@"border-top", @"border-right", @"border-bottom", @"border-left"] containsObject: p]))
      || [p hasPrefix: @"outline"];
}

static BOOL TRIsTokenLengthProperty(NSString *p)
{
  return [p hasPrefix: @"padding"] || [p hasPrefix: @"margin"] || [p isEqualToString: @"gap"]
      || [p isEqualToString: @"row-gap"] || [p isEqualToString: @"column-gap"] || [p hasPrefix: @"border-radius"]
      || [p hasSuffix: @"-radius"] || [p isEqualToString: @"font-size"] || [p isEqualToString: @"line-height"]
      || [p isEqualToString: @"letter-spacing"];
}

/* The value with every var(...) removed, lower case. */
static NSString *TRWithoutVars(NSString *v)
{
  NSMutableString *out = [NSMutableString string];
  NSString *l = [v lowercaseString];
  NSUInteger i = 0, n = [l length];
  while (i < n)
    {
      if (i + 4 <= n && [[l substringWithRange: NSMakeRange(i, 4)] isEqualToString: @"var("])
        {
          int depth = 0;
          for (; i < n; i++)
            {
              unichar c = [l characterAtIndex: i];
              if (c == '(') depth++;
              else if (c == ')' && --depth == 0) { i++; break; }
            }
          [out appendString: @" "];
          continue;
        }
      [out appendFormat: @"%C", [l characterAtIndex: i]];
      i++;
    }
  return out;
}

static NSString *TRLiteralColour(NSString *value)
{
  NSString *v = TRWithoutVars(value);
  if ([v rangeOfString: @"#"].location != NSNotFound) return @"a #hex colour";
  for (NSString *f in @[@"rgb(", @"rgba(", @"hsl(", @"hsla("])
    if ([v rangeOfString: f].location != NSNotFound) return [NSString stringWithFormat: @"%@)", f];
  NSCharacterSet *sep = [NSCharacterSet characterSetWithCharactersInString: @" ,()/\t"];
  for (NSString *w in [v componentsSeparatedByCharactersInSet: sep])
    if ([TRCSSColourNames() containsObject: w]) return [NSString stringWithFormat: @"the colour name %@", w];
  return nil;
}

static NSString *TRLiteralLength(NSString *value)
{
  NSString *v = TRWithoutVars(value);
  NSUInteger i = 0, n = [v length];
  while (i < n)
    {
      unichar c = [v characterAtIndex: i];
      BOOL startsNumber = (c >= '0' && c <= '9')
        || (c == '.' && i + 1 < n && [v characterAtIndex: i + 1] >= '0' && [v characterAtIndex: i + 1] <= '9');
      if (!startsNumber) { i++; continue; }
      /* Digits inside a name (a token like --space-2, h1) aren't lengths. */
      BOOL inName = NO;
      if (i > 0)
        {
          unichar prev = [v characterAtIndex: i - 1];
          inName = (prev >= 'a' && prev <= 'z') || prev == '-' || prev == '_';
        }
      NSUInteger start = i;
      while (i < n && ((([v characterAtIndex: i] >= '0') && ([v characterAtIndex: i] <= '9')) || [v characterAtIndex: i] == '.')) i++;
      double d = [[v substringWithRange: NSMakeRange(start, i - start)] doubleValue];
      NSUInteger us = i;
      while (i < n && [v characterAtIndex: i] >= 'a' && [v characterAtIndex: i] <= 'z') i++;
      NSString *unit = [v substringWithRange: NSMakeRange(us, i - us)];
      if (inName) continue;
      if (d != 0 && [@[@"px", @"pt", @"em", @"rem", @"ch", @"vw", @"vh", @"ex", @"cm", @"mm", @"in"] containsObject: unit])
        return [NSString stringWithFormat: @"%g%@", d, unit];
    }
  return nil;
}

static void TRCheckDeclarations(NSString *decls, NSUInteger line, NSString *where, NSMutableArray *out)
{
  for (NSString *piece in [decls componentsSeparatedByString: @";"])
    {
      NSRange colon = [piece rangeOfString: @":"];
      if (colon.location == NSNotFound) continue;
      NSString *prop = [[[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet:
                          [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
      NSString *val = [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet:
                        [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([prop hasPrefix: @"--"]) continue;   /* defining a token is fine */
      NSString *lit = nil, *kind = nil;
      if (TRIsColourProperty(prop) && (lit = TRLiteralColour(val)) != nil) kind = @"colour";
      else if (TRIsTokenLengthProperty(prop) && (lit = TRLiteralLength(val)) != nil) kind = @"length";
      if (kind)
        [out addObject: @{@"rule": @"token", @"severity": @"error", @"path": where, @"line": @(line), @"column": @0,
                          @"message": [NSString stringWithFormat: @"%@: %@ uses %@; use a design token, var(--name)",
                                       prop, val, lit]}];
    }
}

NSArray *TRTokensOnlyFindings(TRMarkupDocument *doc)
{
  NSMutableArray *out = [NSMutableArray array];
  if (doc == nil || doc.root == nil) return out;
  NSMutableSet *seen = [NSMutableSet set];
  /* As written (var() unresolved); includes the style="" attribute. */
  NSMutableArray *stack = [NSMutableArray arrayWithObject: doc.root];
  for (TRMarkupElement *t in [doc.templates allValues]) [stack addObject: t];
  while ([stack count])
    {
      TRMarkupElement *e = [stack lastObject];
      [stack removeLastObject];
      for (TRMatchedDeclarations *m in [doc rawDeclarationsForElement: e])
        {
          if (m.line == 0) continue;   /* Trellis's element defaults, not the author's */
          NSUInteger line = m.line ?: e.line;
          NSString *key = [NSString stringWithFormat: @"%lu|%@", (unsigned long)line, m.declarations];
          if ([seen containsObject: key]) continue;
          [seen addObject: key];
          TRCheckDeclarations(m.declarations, line, m.condition ? @"style @container" : @"style", out);
        }
      [stack addObjectsFromArray: e.children];
    }
  return out;
}

/* Roles lint: the look of a role (or a kinded button or field) is its
   pack's. */
static BOOL TRIsLookProperty(NSString *p)
{
  static NSSet *exact;
  if (exact == nil)
    exact = [NSSet setWithObjects: @"color", @"background", @"background-color", @"box-shadow", @"outline",
                                   @"outline-color", @"opacity", @"text-shadow", nil];
  return [exact containsObject: p] || [p hasPrefix: @"border"] || [p hasPrefix: @"padding"] || [p hasPrefix: @"font"]
      || [p isEqualToString: @"line-height"] || [p isEqualToString: @"letter-spacing"];
}

static void TRRoleFinding(NSMutableArray *out, NSString *severity, NSUInteger line, NSString *msg)
{
  [out addObject: @{@"rule": @"role", @"severity": severity, @"path": @"", @"line": @(line), @"column": @0, @"message": msg}];
}

NSArray *TRRolesFindings(TRMarkupDocument *doc)
{
  NSMutableArray *out = [NSMutableArray array];
  if (doc == nil || doc.root == nil) return out;
  NSMutableSet *seen = [NSMutableSet set];
  NSMutableArray *stack = [NSMutableArray arrayWithObject: doc.root];
  for (TRMarkupElement *t in [doc.templates allValues]) [stack addObject: t];
  while ([stack count])
    {
      TRMarkupElement *e = [stack lastObject];
      [stack removeLastObject];
      [stack addObjectsFromArray: e.children];
      NSString *n = e.name;
      NSString *kind = e.attributes[@"kind"];
      BOOL role = [TRRoleElementNames() containsObject: n];
      BOOL kinded = kind != nil && ([n isEqualToString: @"button"] || [n isEqualToString: @"field"]);
      if (role || kinded)
        for (TRMatchedDeclarations *m in [doc rawDeclarationsForElement: e])
          {
            if (m.line == 0) continue;   /* Trellis's defaults and the pack's kind declarations */
            NSUInteger line = m.line;
            for (NSString *piece in [m.declarations componentsSeparatedByString: @";"])
              {
                NSRange colon = [piece rangeOfString: @":"];
                if (colon.location == NSNotFound) continue;
                NSString *prop = [[[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet:
                                    [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
                if (!TRIsLookProperty(prop)) continue;
                NSString *key = [NSString stringWithFormat: @"%lu|%@|%@", (unsigned long)line, n, prop];
                if ([seen containsObject: key]) continue;
                [seen addObject: key];
                TRRoleFinding(out, @"error", line, [NSString stringWithFormat:
                  @"<%@%@>: %@ is the theme's to choose (the role pack draws it); keep layout properties only",
                  n, kinded ? [NSString stringWithFormat: @" kind=\"%@\"", kind] : @"", prop]);
              }
          }
      BOOL inDialog = NO;
      for (TRMarkupElement *p = e.parent; p != nil && !inDialog; p = p.parent)
        inDialog = [p.name isEqualToString: @"dialog"];
      if (kinded && [n isEqualToString: @"button"] && [kind isEqualToString: @"destructive"] && e.attributes[@"confirm"] == nil
          && !inDialog)   /* a dialog is the confirmation */
        TRRoleFinding(out, @"warning", e.line,
          @"<button kind=\"destructive\"> without confirm=: under WinUI it looks like any other button, so ask first "
          @"(confirm=\"...\") unless the action can be undone");
      if ([n isEqualToString: @"window-header"] || [n isEqualToString: @"dialog"])
        for (TRMarkupElement *c in e.children)
          {
            if (![c.name isEqualToString: @"button"]) continue;
            if ([n isEqualToString: @"window-header"] && [c.attributes[@"kind"] isEqualToString: @"secondary"]
                && [c.attributes[@"icon"] length] == 0)
              TRRoleFinding(out, @"warning", c.line,
                @"a secondary button in <window-header> without icon=: WinUI command bars show an icon on every command");
            for (TRMatchedDeclarations *m in [doc rawDeclarationsForElement: c])
              if (m.line != 0 && [m.declarations rangeOfString: @"order"].location != NSNotFound)
                {
                  TRRoleFinding(out, @"warning", c.line, [NSString stringWithFormat:
                    @"order: on a button in <%@>: the theme places these by kind, so order has no effect", n]);
                  break;
                }
          }
    }
  return out;
}

NSArray *TRIconNameList(void)
{
  return @[ @"close", @"pop-out", @"back", @"forward",
            @"chevron-up", @"chevron-down", @"chevron-left", @"chevron-right",
            @"search", @"more", @"check", @"plus", @"minus", @"attach", @"sidebar-show" ];
}
