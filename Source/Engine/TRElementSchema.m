/* TRElementSchema.m - app-defined elements: props and the allow-list.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRElementSchema.h"
#import "TRMarkup+Internal.h"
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

/* A <theme-tokens> body as its declarations, in order: CSS comments
   removed (as in <style>), split at ';', each piece trimmed. Each entry is
   @[name, value]; a piece with no ':' has the value @"" and the whole
   piece as its name (the lint reports it). Empty pieces are skipped. */
NSArray<NSArray<NSString *> *> *TRThemeTokenDeclarations(NSString *text)
{
  static NSRegularExpression *comment;
  if (comment == nil)
    comment = [NSRegularExpression regularExpressionWithPattern: @"/\\*.*?(\\*/|$)"
                                                        options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
  NSString *plain = [comment stringByReplacingMatchesInString: text ?: @"" options: 0
                                                        range: NSMakeRange(0, [text length]) withTemplate: @" "];
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *piece in [plain componentsSeparatedByString: @";"])
    {
      NSString *p = [piece stringByTrimmingCharactersInSet: ws];
      if (![p length]) continue;
      NSRange colon = [p rangeOfString: @":"];
      if (colon.location == NSNotFound) { [out addObject: @[p, @""]]; continue; }
      [out addObject: @[[[p substringToIndex: colon.location] stringByTrimmingCharactersInSet: ws],
                        [[p substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: ws]]];
    }
  return out;
}

NSSet<NSString *> *TRRoleElementNames(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"window-header", @"nav-sidebar", @"nav-item", @"row-list", @"list-row",
                                 @"group", @"entry-row", @"tag", @"badge", @"view-switcher", @"view-item",
                                 @"banner", @"toast", @"empty-state", @"card", @"dialog", @"kbd", @"code-block", @"switch-row", @"page", @"form-actions", @"person",
                                 @"avatar", @"avatar-group", @"disclosure", @"action-bar", @"status-mark", nil];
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
                                 @"bind", @"bind-hidden", @"bind-invalid",
                                 @"bind-class", @"bind-state", @"bind-enabled", @"bind-value", @"bind-var", @"format", @"icon", @"layout-action", @"visible-action", @"visible-margin", @"open-action", @"drag-action", @"draggable", @"drop-action", @"drop-types", @"menu", @"tooltip", @"bind-tooltip", @"bind-focus", @"size-window", @"text-selection", @"copy-action", nil];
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
  NSMutableSet *_stateful;     /* components with <state>s */
}

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _elements = [NSMutableDictionary dictionary];
      _children = [NSMutableSet set];
      _summaries = [NSMutableDictionary dictionary];
      _stateful = [NSMutableSet set];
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
  [c->_stateful unionSet: _stateful];
  c->_allowed = _allowed;
  return c;
}

+ (NSSet *)builtInElementNames
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"column", @"row", @"box", @"scroll", @"virtual", @"label", @"text",
                                 @"field", @"button", @"checkbox", @"radio", @"popup", @"image", @"slider", @"stepper", @"color-well", @"date-picker",
                                 @"progress", @"separator", @"spacer", @"view", @"split", @"segmented",
                                 @"textarea", @"popover", @"preview", @"tokens", @"switch", @"fold-button", @"canvas", @"table", @"outline", @"nav-stack", @"nav-page", @"rich-text", @"swipe-actions",
                                 @"if", @"else", @"each", @"menu", nil];
  });
  return set;
}

- (NSDictionary *)elements { return [_elements copy]; }
- (NSSet *)elementsAcceptingChildren { return [_children copy]; }
- (void)tr_setHasState:(NSString *)name { [_stateful addObject: name]; }
- (BOOL)tr_hasState:(NSString *)name { return [_stateful containsObject: name]; }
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
      if ([_stateful containsObject: name]) e[@"state"] = @YES;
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
      if ([e[@"state"] isKindOfClass: [NSNumber class]] && [e[@"state"] boolValue]) [s tr_setHasState: name];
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

id TRPropValueFromText(TRProp *p, NSString *raw, NSString *element, NSString *name, NSString **why)
{
  NSString *w = nil;
  id v = TRCheckValue(p, raw, element, name, &w);
  if (v == nil && why) *why = w;
  return v;
}

/* ---- <state> in a <component> (0.15) ---- */

id TRStateInitialValue(TRProp *p, NSString *text, NSString *name, NSString **why)
{
  if (text != nil) return TRPropValueFromText(p, text, @"state", name, why);
  switch (p.type)
    {
      case TRPropTypeBoolean: return @NO;
      case TRPropTypeNumber:
        {
          double d = 0;
          if (p.minimum && d < [p.minimum doubleValue]) d = [p.minimum doubleValue];
          if (p.maximum && d > [p.maximum doubleValue]) d = [p.maximum doubleValue];
          return @(d);
        }
      case TRPropTypeEnum: return [p.values firstObject];
      case TRPropTypeList: return @[];
      default: return @"";
    }
}

static BOOL TRSlotInRegion(TRMarkupElement *e, BOOL inside, TRMarkupElement **where)
{
  if (inside && [e.name isEqualToString: @"slot"]) { *where = e; return YES; }
  for (TRMarkupElement *c in e.children)
    if (TRSlotInRegion(c, inside || TRIsRegionName(e.name), where)) return YES;
  return NO;
}

/* The {names} in a text, {{ and }} being braces. */
static NSArray *TRNamesIn(NSString *t)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSUInteger i = 0; i < [t length]; i++)
    {
      if ([t characterAtIndex: i] != '{') continue;
      if (i + 1 < [t length] && [t characterAtIndex: i + 1] == '{') { i++; continue; }
      NSRange close = [t rangeOfString: @"}" options: 0 range: NSMakeRange(i, [t length] - i)];
      if (close.location == NSNotFound) break;
      [out addObject: [t substringWithRange: NSMakeRange(i + 1, close.location - i - 1)]];
      i = close.location;
    }
  return out;
}

static TRMarkupElement *TRStateInText(TRMarkupElement *e, NSSet *states, NSString **name)
{
  NSMutableArray *texts = [NSMutableArray arrayWithArray: [e.attributes allValues]];
  for (id c in e.content) if ([c isKindOfClass: [NSString class]]) [texts addObject: c];
  for (NSString *t in texts)
    for (NSString *n in TRNamesIn(t)) if ([states containsObject: n]) { *name = n; return e; }
  for (TRMarkupElement *c in e.children)
    {
      TRMarkupElement *hit = TRStateInText(c, states, name);
      if (hit) return hit;
    }
  return nil;
}

NSString *TRComponentStates(TRMarkupElement *component, NSArray **states, TRMarkupElement **where)
{
  NSMutableSet *props = [NSMutableSet set], *names = [NSMutableSet set];
  NSMutableArray *out = [NSMutableArray array];
  for (TRMarkupElement *k in component.children)
    if ([k.name isEqualToString: @"prop"] && k.attributes[@"name"]) [props addObject: k.attributes[@"name"]];
  for (TRMarkupElement *k in component.children)
    {
      *where = k;
      if (![k.name isEqualToString: @"state"])
        {
          TRMarkupElement *slot = nil;
          if (![k.name isEqualToString: @"prop"] && TRSlotInRegion(k, NO, &slot))
            {
              *where = slot;
              return @"a <slot> can't be inside an <if> or <each>: put it in a <box bind-hidden=>";
            }
          continue;
        }
      NSDictionary *a = k.attributes;
      NSString *n = a[@"name"] ?: @"", *why = nil;
      for (NSString *attr in k.attributeOrder)
        if (![@[ @"name", @"type", @"values", @"default", @"min", @"max", @"description" ] containsObject: attr])
          return [NSString stringWithFormat: @"<state name=\"%@\"> doesn't take %@=", n, attr];
      if (!TRValidName(n)) return [NSString stringWithFormat: @"<state name=\"%@\">: a name is lower-case letters, digits and -", n];
      if ([props containsObject: n]) return [NSString stringWithFormat: @"<state name=\"%@\">: there's a <prop> with that name", n];
      if ([names containsObject: n]) return [NSString stringWithFormat: @"<state name=\"%@\"> is there twice", n];
      [names addObject: n];
      /* Its default is text until a use has the props to put in. */
      NSMutableDictionary *j = [[TRPropJSONForElement(k, &why) ?: @{} mutableCopy] ?: [NSMutableDictionary dictionary] mutableCopy];
      if ([j count] == 0) j[@"type"] = a[@"type"] ?: @"string";
      why = nil;
      if (a[@"values"] && j[@"values"] == nil)
        {
          NSMutableArray *vs = [NSMutableArray array];
          for (NSString *v in [a[@"values"] componentsSeparatedByString: @","])
            [vs addObject: [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
          j[@"values"] = vs;
        }
      [j removeObjectForKey: @"default"];
      TRProp *p = [TRProp propWithJSONObject: j];
      if (p == nil || p.type == TRPropTypeKeyPath)
        return [NSString stringWithFormat: @"<state name=\"%@\">: use a type of string, boolean, number, enum or list (enum and list need values=)", n];
      NSString *d = a[@"default"];
      NSArray *used = d ? TRNamesIn(d) : @[];
      for (NSString *u in used)
        if (![props containsObject: u]) return [NSString stringWithFormat: @"<state name=\"%@\" default=\"%@\">: no <prop> is named \"%@\"", n, d, u];
      if ([used count] == 0 && TRStateInitialValue(p, d, n, &why) == nil) return why;
      [out addObject: @[ n, p, d ?: [NSNull null] ]];
    }
  NSString *name = nil;
  for (TRMarkupElement *k in component.children)
    {
      if ([k.name isEqualToString: @"prop"] || [k.name isEqualToString: @"state"] || [names count] == 0) continue;
      TRMarkupElement *hit = TRStateInText(k, names, &name);
      if (hit == nil) continue;
      *where = hit;
      return [NSString stringWithFormat: @"{%@} is a <state>, and braces are for props: use bind=\"%@\"", name, name];
    }
  *where = nil;
  if (states) *states = out;
  return nil;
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
      if ([attr isEqualToString: @"bind-expanded"] && ([name isEqualToString: @"disclosure"] || [name isEqualToString: @"row-list"])) continue;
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
                 || [n isEqualToString: @"fallback"] || [n isEqualToString: @"menu"] || TRIsRegionName(n);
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
    {
      /* The columns of a <table> or an <outline> are its own (TRTableView):
         only their cell templates are documents. */
      if (([n isEqualToString: @"table"] || [n isEqualToString: @"outline"]) && [c.name isEqualToString: @"table-column"])
        {
          NSUInteger j = 0;
          NSString *cp = [path stringByAppendingFormat: @"/%lu", (unsigned long)i++];
          for (TRMarkupElement *t in c.children)
            TRCollectFindings(s, t, doc, [cp stringByAppendingFormat: @"/%lu", (unsigned long)j++], inlineNames, out);
          continue;
        }
      TRCollectFindings(s, c, doc, [path stringByAppendingFormat: @"/%lu", (unsigned long)i++], inlineNames, out);
    }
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


/* ---- The roles' schema, for lint (Foundation only) ---- */

/* A <prop> element as the schema's JSON form. */
NSDictionary *TRPropJSONForElement(TRMarkupElement *p, NSString **why)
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


/* The fallback role pack: plain boxes and labels drawn from the theme's
   --tr-* tokens, so every role renders under any theme. Its props are the
   roles' schema (Trellis owns them). */
static NSString *const kTRFallbackRoles =
  @"<components roles-version=\"1\">\n"
  @"<style>\n"
  @"  .tr-tag { align-self: flex-start; align-items: center; padding: 1px var(--tr-space-s); border-radius: 999px;\n"
  @"            background-color: var(--tr-surface); border: 1px solid var(--tr-border); }\n"
  @"  .tr-tag-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-tag-accent { background-color: var(--tr-state-accent); border-color: var(--tr-state-accent); }\n"
  @"  .tr-tag-accent .tr-tag-label { color: var(--tr-state-accent-text); }\n"
  @"  .tr-tag-warning { background-color: var(--tr-state-warning-tint); border-color: transparent; }\n"
  @"  .tr-tag-warning .tr-tag-label { color: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-tag-success { background-color: var(--tr-state-success-tint); border-color: transparent; }\n"
  @"  .tr-tag-success .tr-tag-label { color: var(--tr-state-success-tint-text); }\n"
  @"  .tr-tag-error { background-color: var(--tr-state-error-tint); border-color: transparent; }\n"
  @"  .tr-tag-error .tr-tag-label { color: var(--tr-state-error-tint-text); }\n"
  @"  /* tone= (tag, badge, banner, list-row, card): the state colours. --tr-tone and its\n"
  @"     -text, -tint and -tint-text name the tone's --tr-state-* pair on the role, for packs\n"
  @"     to style every role alike. Tinted by default; emphasis=\"strong\" solid, \"quiet\" text\n"
  @"     only, \"outline\" a ring in the tone with no fill (it carries meaning: keep it). */\n"
  @"  .tr-tone-neutral { --tr-tone: var(--tr-state-neutral); --tr-tone-text: var(--tr-state-neutral-text);\n"
  @"                --tr-tone-tint: var(--tr-state-neutral-tint); --tr-tone-tint-text: var(--tr-state-neutral-tint-text); }\n"
  @"  .tr-tag.tr-tone-neutral, .tr-badge.tr-tone-neutral, .tr-banner.tr-tone-neutral, .tr-list-row.tr-tone-neutral { background-color: var(--tr-state-neutral-tint); border-color: transparent; }\n"
  @"  .tr-tone-neutral .tr-tag-label, .tr-tone-neutral .tr-badge-label, .tr-tone-neutral .tr-banner-title, .tr-tone-neutral .tr-banner-text { color: var(--tr-state-neutral-tint-text); }\n"
  @"  .tr-card.tr-tone-neutral { border-color: var(--tr-state-neutral); }\n"
  @"  .tr-tone-neutral.tr-emphasis-strong { background-color: var(--tr-state-neutral); border-color: var(--tr-state-neutral); }\n"
  @"  .tr-tone-neutral.tr-emphasis-strong .tr-tag-label, .tr-tone-neutral.tr-emphasis-strong .tr-badge-label, .tr-tone-neutral.tr-emphasis-strong .tr-banner-title, .tr-tone-neutral.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-neutral-text); }\n"
  @"  .tr-tone-neutral.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-neutral); }\n"
  @"  .tr-tone-neutral.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-info { --tr-tone: var(--tr-state-info); --tr-tone-text: var(--tr-state-info-text);\n"
  @"                --tr-tone-tint: var(--tr-state-info-tint); --tr-tone-tint-text: var(--tr-state-info-tint-text); }\n"
  @"  .tr-tag.tr-tone-info, .tr-badge.tr-tone-info, .tr-banner.tr-tone-info, .tr-list-row.tr-tone-info { background-color: var(--tr-state-info-tint); border-color: transparent; }\n"
  @"  .tr-tone-info .tr-tag-label, .tr-tone-info .tr-badge-label, .tr-tone-info .tr-banner-title, .tr-tone-info .tr-banner-text { color: var(--tr-state-info-tint-text); }\n"
  @"  .tr-card.tr-tone-info { border-color: var(--tr-state-info); }\n"
  @"  .tr-tone-info.tr-emphasis-strong { background-color: var(--tr-state-info); border-color: var(--tr-state-info); }\n"
  @"  .tr-tone-info.tr-emphasis-strong .tr-tag-label, .tr-tone-info.tr-emphasis-strong .tr-badge-label, .tr-tone-info.tr-emphasis-strong .tr-banner-title, .tr-tone-info.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-info-text); }\n"
  @"  .tr-tone-info.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-info); }\n"
  @"  .tr-tone-info.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-accent { --tr-tone: var(--tr-state-accent); --tr-tone-text: var(--tr-state-accent-text);\n"
  @"                --tr-tone-tint: var(--tr-state-accent-tint); --tr-tone-tint-text: var(--tr-state-accent-tint-text); }\n"
  @"  .tr-tag.tr-tone-accent, .tr-badge.tr-tone-accent, .tr-banner.tr-tone-accent, .tr-list-row.tr-tone-accent { background-color: var(--tr-state-accent-tint); border-color: transparent; }\n"
  @"  .tr-tone-accent .tr-tag-label, .tr-tone-accent .tr-badge-label, .tr-tone-accent .tr-banner-title, .tr-tone-accent .tr-banner-text { color: var(--tr-state-accent-tint-text); }\n"
  @"  .tr-card.tr-tone-accent { border-color: var(--tr-state-accent); }\n"
  @"  .tr-tone-accent.tr-emphasis-strong { background-color: var(--tr-state-accent); border-color: var(--tr-state-accent); }\n"
  @"  .tr-tone-accent.tr-emphasis-strong .tr-tag-label, .tr-tone-accent.tr-emphasis-strong .tr-badge-label, .tr-tone-accent.tr-emphasis-strong .tr-banner-title, .tr-tone-accent.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-accent-text); }\n"
  @"  .tr-tone-accent.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-accent); }\n"
  @"  .tr-tone-accent.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-success { --tr-tone: var(--tr-state-success); --tr-tone-text: var(--tr-state-success-text);\n"
  @"                --tr-tone-tint: var(--tr-state-success-tint); --tr-tone-tint-text: var(--tr-state-success-tint-text); }\n"
  @"  .tr-tag.tr-tone-success, .tr-badge.tr-tone-success, .tr-banner.tr-tone-success, .tr-list-row.tr-tone-success { background-color: var(--tr-state-success-tint); border-color: transparent; }\n"
  @"  .tr-tone-success .tr-tag-label, .tr-tone-success .tr-badge-label, .tr-tone-success .tr-banner-title, .tr-tone-success .tr-banner-text { color: var(--tr-state-success-tint-text); }\n"
  @"  .tr-card.tr-tone-success { border-color: var(--tr-state-success); }\n"
  @"  .tr-tone-success.tr-emphasis-strong { background-color: var(--tr-state-success); border-color: var(--tr-state-success); }\n"
  @"  .tr-tone-success.tr-emphasis-strong .tr-tag-label, .tr-tone-success.tr-emphasis-strong .tr-badge-label, .tr-tone-success.tr-emphasis-strong .tr-banner-title, .tr-tone-success.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-success-text); }\n"
  @"  .tr-tone-success.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-success); }\n"
  @"  .tr-tone-success.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-warning { --tr-tone: var(--tr-state-warning); --tr-tone-text: var(--tr-state-warning-text);\n"
  @"                --tr-tone-tint: var(--tr-state-warning-tint); --tr-tone-tint-text: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-tag.tr-tone-warning, .tr-badge.tr-tone-warning, .tr-banner.tr-tone-warning, .tr-list-row.tr-tone-warning { background-color: var(--tr-state-warning-tint); border-color: transparent; }\n"
  @"  .tr-tone-warning .tr-tag-label, .tr-tone-warning .tr-badge-label, .tr-tone-warning .tr-banner-title, .tr-tone-warning .tr-banner-text { color: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-card.tr-tone-warning { border-color: var(--tr-state-warning); }\n"
  @"  .tr-tone-warning.tr-emphasis-strong { background-color: var(--tr-state-warning); border-color: var(--tr-state-warning); }\n"
  @"  .tr-tone-warning.tr-emphasis-strong .tr-tag-label, .tr-tone-warning.tr-emphasis-strong .tr-badge-label, .tr-tone-warning.tr-emphasis-strong .tr-banner-title, .tr-tone-warning.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-warning-text); }\n"
  @"  .tr-tone-warning.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-warning); }\n"
  @"  .tr-tone-warning.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-error { --tr-tone: var(--tr-state-error); --tr-tone-text: var(--tr-state-error-text);\n"
  @"                --tr-tone-tint: var(--tr-state-error-tint); --tr-tone-tint-text: var(--tr-state-error-tint-text); }\n"
  @"  .tr-tag.tr-tone-error, .tr-badge.tr-tone-error, .tr-banner.tr-tone-error, .tr-list-row.tr-tone-error { background-color: var(--tr-state-error-tint); border-color: transparent; }\n"
  @"  .tr-tone-error .tr-tag-label, .tr-tone-error .tr-badge-label, .tr-tone-error .tr-banner-title, .tr-tone-error .tr-banner-text { color: var(--tr-state-error-tint-text); }\n"
  @"  .tr-card.tr-tone-error { border-color: var(--tr-state-error); }\n"
  @"  .tr-tone-error.tr-emphasis-strong { background-color: var(--tr-state-error); border-color: var(--tr-state-error); }\n"
  @"  .tr-tone-error.tr-emphasis-strong .tr-tag-label, .tr-tone-error.tr-emphasis-strong .tr-badge-label, .tr-tone-error.tr-emphasis-strong .tr-banner-title, .tr-tone-error.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-error-text); }\n"
  @"  .tr-tone-error.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-error); }\n"
  @"  .tr-tone-error.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-draft { --tr-tone: var(--tr-state-draft); --tr-tone-text: var(--tr-state-draft-text);\n"
  @"                --tr-tone-tint: var(--tr-state-draft-tint); --tr-tone-tint-text: var(--tr-state-draft-tint-text); }\n"
  @"  .tr-tag.tr-tone-draft, .tr-badge.tr-tone-draft, .tr-banner.tr-tone-draft, .tr-list-row.tr-tone-draft { background-color: var(--tr-state-draft-tint); border-color: transparent; }\n"
  @"  .tr-tone-draft .tr-tag-label, .tr-tone-draft .tr-badge-label, .tr-tone-draft .tr-banner-title, .tr-tone-draft .tr-banner-text { color: var(--tr-state-draft-tint-text); }\n"
  @"  .tr-card.tr-tone-draft { border-color: var(--tr-state-draft); }\n"
  @"  .tr-tone-draft.tr-emphasis-strong { background-color: var(--tr-state-draft); border-color: var(--tr-state-draft); }\n"
  @"  .tr-tone-draft.tr-emphasis-strong .tr-tag-label, .tr-tone-draft.tr-emphasis-strong .tr-badge-label, .tr-tone-draft.tr-emphasis-strong .tr-banner-title, .tr-tone-draft.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-draft-text); }\n"
  @"  .tr-tone-draft.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-draft); }\n"
  @"  .tr-tone-draft.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-tone-attention { --tr-tone: var(--tr-state-attention); --tr-tone-text: var(--tr-state-attention-text);\n"
  @"                --tr-tone-tint: var(--tr-state-attention-tint); --tr-tone-tint-text: var(--tr-state-attention-tint-text); }\n"
  @"  .tr-tag.tr-tone-attention, .tr-badge.tr-tone-attention, .tr-banner.tr-tone-attention, .tr-list-row.tr-tone-attention { background-color: var(--tr-state-attention-tint); border-color: transparent; }\n"
  @"  .tr-tone-attention .tr-tag-label, .tr-tone-attention .tr-badge-label, .tr-tone-attention .tr-banner-title, .tr-tone-attention .tr-banner-text { color: var(--tr-state-attention-tint-text); }\n"
  @"  .tr-card.tr-tone-attention { border-color: var(--tr-state-attention); }\n"
  @"  .tr-tone-attention.tr-emphasis-strong { background-color: var(--tr-state-attention); border-color: var(--tr-state-attention); }\n"
  @"  .tr-tone-attention.tr-emphasis-strong .tr-tag-label, .tr-tone-attention.tr-emphasis-strong .tr-badge-label, .tr-tone-attention.tr-emphasis-strong .tr-banner-title, .tr-tone-attention.tr-emphasis-strong .tr-banner-text { color: var(--tr-state-attention-text); }\n"
  @"  .tr-tone-attention.tr-emphasis-outline { background-color: transparent; border: 1.5px solid var(--tr-state-attention); }\n"
  @"  .tr-tone-attention.tr-emphasis-quiet { background-color: transparent; border-color: transparent; }\n"
  @"  .tr-card.tr-emphasis-strong { border-width: 2px; }\n"
  @"  .tr-card.tr-tone-neutral.tr-emphasis-strong, .tr-card.tr-tone-info.tr-emphasis-strong { background-color: var(--tr-surface); }\n"
  @"  .tr-pattern-paused { -tr-hatch: var(--tr-border); }\n"
  @"  .tr-tone-neutral.tr-pattern-paused { -tr-hatch: var(--tr-state-neutral-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-neutral.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-neutral-text) 8px 2px 35%; }\n"
  @"  .tr-tone-info.tr-pattern-paused { -tr-hatch: var(--tr-state-info-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-info.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-info-text) 8px 2px 35%; }\n"
  @"  .tr-tone-accent.tr-pattern-paused { -tr-hatch: var(--tr-state-accent-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-accent.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-accent-text) 8px 2px 35%; }\n"
  @"  .tr-tone-success.tr-pattern-paused { -tr-hatch: var(--tr-state-success-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-success.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-success-text) 8px 2px 35%; }\n"
  @"  .tr-tone-warning.tr-pattern-paused { -tr-hatch: var(--tr-state-warning-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-warning.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-warning-text) 8px 2px 35%; }\n"
  @"  .tr-tone-error.tr-pattern-paused { -tr-hatch: var(--tr-state-error-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-error.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-error-text) 8px 2px 35%; }\n"
  @"  .tr-tone-draft.tr-pattern-paused { -tr-hatch: var(--tr-state-draft-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-draft.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-draft-text) 8px 2px 35%; }\n"
  @"  .tr-tone-attention.tr-pattern-paused { -tr-hatch: var(--tr-state-attention-tint-text) 8px 2px 35%; }\n"
  @"  .tr-tone-attention.tr-emphasis-strong.tr-pattern-paused { -tr-hatch: var(--tr-state-attention-text) 8px 2px 35%; }\n"
  @"  /* status-mark: a small shape and its word (aimanager-next spec 1). form=\"mark\" hides\n"
  @"     the word (it stays the accessible name); \"pill\" a tinted pill; \"text\" and \"auto\" the\n"
  @"     shape beside the word. Never a control. */\n"
  @"  .tr-status-mark { align-self: center; align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-status-mark-dot { width: 8px; height: 8px; min-width: 8px; border-radius: 999px; background-color: var(--tr-muted); }\n"
  @"  .tr-status-mark-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-status-mark-pill { padding: 1px var(--tr-space-s); border-radius: 999px; }\n"
  @"  .tr-status-mark-mark .tr-status-mark-label { display: none; }\n"
  @"  .tr-tone-neutral .tr-status-mark-dot { background-color: var(--tr-state-neutral); }\n"
  @"  .tr-tone-neutral .tr-status-mark-label { color: var(--tr-state-neutral-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-neutral { background-color: var(--tr-state-neutral-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-neutral.tr-emphasis-strong { background-color: var(--tr-state-neutral); }\n"
  @"  .tr-status-mark-pill.tr-tone-neutral.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-neutral.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-neutral-text); background-color: var(--tr-state-neutral-text); }\n"
  @"  .tr-tone-neutral.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-neutral); }\n"
  @"  .tr-tone-info .tr-status-mark-dot { background-color: var(--tr-state-info); }\n"
  @"  .tr-tone-info .tr-status-mark-label { color: var(--tr-state-info-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-info { background-color: var(--tr-state-info-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-info.tr-emphasis-strong { background-color: var(--tr-state-info); }\n"
  @"  .tr-status-mark-pill.tr-tone-info.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-info.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-info-text); background-color: var(--tr-state-info-text); }\n"
  @"  .tr-tone-info.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-info); }\n"
  @"  .tr-tone-accent .tr-status-mark-dot { background-color: var(--tr-state-accent); }\n"
  @"  .tr-tone-accent .tr-status-mark-label { color: var(--tr-state-accent-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-accent { background-color: var(--tr-state-accent-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-accent.tr-emphasis-strong { background-color: var(--tr-state-accent); }\n"
  @"  .tr-status-mark-pill.tr-tone-accent.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-accent.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-accent-text); background-color: var(--tr-state-accent-text); }\n"
  @"  .tr-tone-accent.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-accent); }\n"
  @"  .tr-tone-success .tr-status-mark-dot { background-color: var(--tr-state-success); }\n"
  @"  .tr-tone-success .tr-status-mark-label { color: var(--tr-state-success-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-success { background-color: var(--tr-state-success-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-success.tr-emphasis-strong { background-color: var(--tr-state-success); }\n"
  @"  .tr-status-mark-pill.tr-tone-success.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-success.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-success-text); background-color: var(--tr-state-success-text); }\n"
  @"  .tr-tone-success.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-success); }\n"
  @"  .tr-tone-warning .tr-status-mark-dot { background-color: var(--tr-state-warning); }\n"
  @"  .tr-tone-warning .tr-status-mark-label { color: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-warning { background-color: var(--tr-state-warning-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-warning.tr-emphasis-strong { background-color: var(--tr-state-warning); }\n"
  @"  .tr-status-mark-pill.tr-tone-warning.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-warning.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-warning-text); background-color: var(--tr-state-warning-text); }\n"
  @"  .tr-tone-warning.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-warning); }\n"
  @"  .tr-tone-error .tr-status-mark-dot { background-color: var(--tr-state-error); }\n"
  @"  .tr-tone-error .tr-status-mark-label { color: var(--tr-state-error-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-error { background-color: var(--tr-state-error-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-error.tr-emphasis-strong { background-color: var(--tr-state-error); }\n"
  @"  .tr-status-mark-pill.tr-tone-error.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-error.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-error-text); background-color: var(--tr-state-error-text); }\n"
  @"  .tr-tone-error.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-error); }\n"
  @"  .tr-tone-draft .tr-status-mark-dot { background-color: var(--tr-state-draft); }\n"
  @"  .tr-tone-draft .tr-status-mark-label { color: var(--tr-state-draft-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-draft { background-color: var(--tr-state-draft-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-draft.tr-emphasis-strong { background-color: var(--tr-state-draft); }\n"
  @"  .tr-status-mark-pill.tr-tone-draft.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-draft.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-draft-text); background-color: var(--tr-state-draft-text); }\n"
  @"  .tr-tone-draft.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-draft); }\n"
  @"  .tr-tone-attention .tr-status-mark-dot { background-color: var(--tr-state-attention); }\n"
  @"  .tr-tone-attention .tr-status-mark-label { color: var(--tr-state-attention-tint-text); }\n"
  @"  .tr-status-mark-pill.tr-tone-attention { background-color: var(--tr-state-attention-tint); }\n"
  @"  .tr-status-mark-pill.tr-tone-attention.tr-emphasis-strong { background-color: var(--tr-state-attention); }\n"
  @"  .tr-status-mark-pill.tr-tone-attention.tr-emphasis-strong .tr-status-mark-label, .tr-status-mark-pill.tr-tone-attention.tr-emphasis-strong .tr-status-mark-dot { color: var(--tr-state-attention-text); background-color: var(--tr-state-attention-text); }\n"
  @"  .tr-tone-attention.tr-emphasis-outline .tr-status-mark-dot { background-color: transparent; border: 1.5px solid var(--tr-state-attention); }\n"
  @"  /* card parts (aimanager-next spec 1, Daniel #13430): title, status, footer,\n"
  @"     title-end; size; states drawn inside the frame the app sets. */\n"
  @"  .tr-card-head { align-items: flex-start; gap: var(--tr-space-xs); }\n"
  @"  .tr-card-title { font-weight: bold; flex-grow: 1; flex-shrink: 1; min-width: 0; -tr-max-lines: 2; }\n"
  @"  .tr-card-status { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-card-status-dot { width: 8px; height: 8px; min-width: 8px; border-radius: 999px; background-color: var(--tr-muted); }\n"
  @"  .tr-card-status-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-card-footer { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-card.tr-card-size-compact { padding: var(--tr-space-s); gap: var(--tr-space-xs); }\n"
  @"  .tr-card.tr-card-size-large .tr-card-title { font-size: var(--tr-title-font-size); }\n"
  @"  .tr-card.tr-surface-overlay { background-color: transparent; }\n"
  @"  .tr-card.tr-surface-overlay .tr-card-head { background-color: var(--tr-surface); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-tag.tr-surface-overlay, .tr-badge.tr-surface-overlay { border: 2px solid var(--tr-surface); }\n"
  @"  .tr-card.tr-tone-neutral .tr-card-head { background-color: var(--tr-state-neutral-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-neutral .tr-card-title { color: var(--tr-state-neutral-tint-text); }\n"
  @"  .tr-card.tr-tone-neutral.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-neutral); }\n"
  @"  .tr-card.tr-tone-neutral.tr-emphasis-strong .tr-card-title { color: var(--tr-state-neutral-text); }\n"
  @"  .tr-card-status.tr-tone-neutral .tr-card-status-dot { background-color: var(--tr-state-neutral); }\n"
  @"  .tr-card-status.tr-tone-neutral .tr-card-status-label { color: var(--tr-state-neutral-tint-text); }\n"
  @"  .tr-card.tr-tone-info .tr-card-head { background-color: var(--tr-state-info-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-info .tr-card-title { color: var(--tr-state-info-tint-text); }\n"
  @"  .tr-card.tr-tone-info.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-info); }\n"
  @"  .tr-card.tr-tone-info.tr-emphasis-strong .tr-card-title { color: var(--tr-state-info-text); }\n"
  @"  .tr-card-status.tr-tone-info .tr-card-status-dot { background-color: var(--tr-state-info); }\n"
  @"  .tr-card-status.tr-tone-info .tr-card-status-label { color: var(--tr-state-info-tint-text); }\n"
  @"  .tr-card.tr-tone-accent .tr-card-head { background-color: var(--tr-state-accent-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-accent .tr-card-title { color: var(--tr-state-accent-tint-text); }\n"
  @"  .tr-card.tr-tone-accent.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-accent); }\n"
  @"  .tr-card.tr-tone-accent.tr-emphasis-strong .tr-card-title { color: var(--tr-state-accent-text); }\n"
  @"  .tr-card-status.tr-tone-accent .tr-card-status-dot { background-color: var(--tr-state-accent); }\n"
  @"  .tr-card-status.tr-tone-accent .tr-card-status-label { color: var(--tr-state-accent-tint-text); }\n"
  @"  .tr-card.tr-tone-success .tr-card-head { background-color: var(--tr-state-success-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-success .tr-card-title { color: var(--tr-state-success-tint-text); }\n"
  @"  .tr-card.tr-tone-success.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-success); }\n"
  @"  .tr-card.tr-tone-success.tr-emphasis-strong .tr-card-title { color: var(--tr-state-success-text); }\n"
  @"  .tr-card-status.tr-tone-success .tr-card-status-dot { background-color: var(--tr-state-success); }\n"
  @"  .tr-card-status.tr-tone-success .tr-card-status-label { color: var(--tr-state-success-tint-text); }\n"
  @"  .tr-card.tr-tone-warning .tr-card-head { background-color: var(--tr-state-warning-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-warning .tr-card-title { color: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-card.tr-tone-warning.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-warning); }\n"
  @"  .tr-card.tr-tone-warning.tr-emphasis-strong .tr-card-title { color: var(--tr-state-warning-text); }\n"
  @"  .tr-card-status.tr-tone-warning .tr-card-status-dot { background-color: var(--tr-state-warning); }\n"
  @"  .tr-card-status.tr-tone-warning .tr-card-status-label { color: var(--tr-state-warning-tint-text); }\n"
  @"  .tr-card.tr-tone-error .tr-card-head { background-color: var(--tr-state-error-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-error .tr-card-title { color: var(--tr-state-error-tint-text); }\n"
  @"  .tr-card.tr-tone-error.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-error); }\n"
  @"  .tr-card.tr-tone-error.tr-emphasis-strong .tr-card-title { color: var(--tr-state-error-text); }\n"
  @"  .tr-card-status.tr-tone-error .tr-card-status-dot { background-color: var(--tr-state-error); }\n"
  @"  .tr-card-status.tr-tone-error .tr-card-status-label { color: var(--tr-state-error-tint-text); }\n"
  @"  .tr-card.tr-tone-draft .tr-card-head { background-color: var(--tr-state-draft-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-draft .tr-card-title { color: var(--tr-state-draft-tint-text); }\n"
  @"  .tr-card.tr-tone-draft.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-draft); }\n"
  @"  .tr-card.tr-tone-draft.tr-emphasis-strong .tr-card-title { color: var(--tr-state-draft-text); }\n"
  @"  .tr-card-status.tr-tone-draft .tr-card-status-dot { background-color: var(--tr-state-draft); }\n"
  @"  .tr-card-status.tr-tone-draft .tr-card-status-label { color: var(--tr-state-draft-tint-text); }\n"
  @"  .tr-card.tr-tone-attention .tr-card-head { background-color: var(--tr-state-attention-tint); padding: 2px var(--tr-space-xs); border-radius: var(--tr-radius-s); }\n"
  @"  .tr-card.tr-tone-attention .tr-card-title { color: var(--tr-state-attention-tint-text); }\n"
  @"  .tr-card.tr-tone-attention.tr-emphasis-strong .tr-card-head { background-color: var(--tr-state-attention); }\n"
  @"  .tr-card.tr-tone-attention.tr-emphasis-strong .tr-card-title { color: var(--tr-state-attention-text); }\n"
  @"  .tr-card-status.tr-tone-attention .tr-card-status-dot { background-color: var(--tr-state-attention); }\n"
  @"  .tr-card-status.tr-tone-attention .tr-card-status-label { color: var(--tr-state-attention-tint-text); }\n"
  @"  .tr-card.tr-card-highlighted-yes { outline: 2px solid var(--tr-accent); outline-offset: -2px; }\n"
  @"  .tr-card.tr-card-draft-yes { border-style: dashed; opacity: 0.75; }\n"
  @"  .tr-card.tr-card-dimmed-yes { opacity: 0.55; }\n"
  @"  .tr-card.tr-card-stale-yes { border-style: dotted; }\n"
  @"  .tr-badge { align-self: center; align-items: center; padding: 0 var(--tr-space-s); border-radius: 999px;\n"
  @"              background-color: var(--tr-muted); }\n"
  @"  .tr-badge-label { color: var(--tr-window); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-card { gap: var(--tr-space-s); padding: var(--tr-space-m); border-radius: var(--tr-radius-l);\n"
  @"             background-color: var(--tr-surface); border: 1px solid var(--tr-muted); }\n"
  /* card kind=: an in-content callout. The fallback tints only the outline, as the
     error and success tags do; a pack fills it (libadwaita's error/warning/success tints). */
  @"  .tr-card-info { border-color: var(--tr-accent); }\n"
  @"  .tr-card-success { border-color: var(--tr-success); }\n"
  @"  .tr-card-warning { border-color: var(--tr-warning-text); }\n"
  @"  .tr-card-error { border-color: var(--tr-error-border); }\n"
  @"  .tr-group { gap: var(--tr-space-s); }\n"
  @"  .tr-group-heading { font-weight: bold; }\n"
  @"  .tr-group-description { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-group-body { border: 1px solid var(--tr-border); border-radius: var(--tr-radius); background-color: var(--tr-surface);\n"
  @"                   -tr-separators: 1px solid var(--tr-border); }\n"
  @"  .tr-empty-state { flex-grow: 1; align-items: center; justify-content: center; gap: var(--tr-space-m);\n"
  @"                    padding: var(--tr-space-xl); }\n"
  @"  .tr-empty-state-icon { width: 48px; height: 48px; color: var(--tr-muted); }\n"
  @"  .tr-empty-state-icon- { display: none; }\n"
  @"  .tr-empty-state-title { font-size: var(--tr-title-font-size); font-weight: bold; }\n"
  @"  .tr-empty-state-text { color: var(--tr-muted); text-align: center; }\n"
  @"  .tr-empty-state-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-empty-state-compact-yes { flex-grow: 0; gap: var(--tr-space-s); padding: var(--tr-space-m) 0; }\n"  @"  .tr-empty-state-compact-yes .tr-empty-state-icon { width: 24px; height: 24px; }\n"
  @"  .tr-empty-state-compact-yes .tr-empty-state-icon { width: 24px; height: 24px; }\n"
  @"  .tr-form-actions { align-items: center; justify-content: flex-end; gap: var(--tr-space-m); padding: var(--tr-space-m); }\n"
  @"  .tr-form-actions-hint { flex-grow: 1; flex-shrink: 1; min-width: 0; align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-form-actions-buttons { align-items: center; gap: var(--tr-space-s); flex-shrink: 0; }\n"
  @"  .tr-avatar { border-radius: 999px; align-items: center; justify-content: center; flex-shrink: 0; align-self: center; }\n"
  @"  .tr-avatar-initials { font-weight: bold; }\n"
  @"  .tr-avatar-group { align-items: center; align-self: flex-start; }\n"
  @"  .tr-avatar-group-more { background-color: var(--tr-surface); border: 1px solid var(--tr-border); }\n"
  @"  .tr-avatar-group-more .tr-avatar-initials { color: var(--tr-text); }\n"
  @"  .tr-avatar-color-1 { background-color: var(--tr-avatar-1); } .tr-avatar-color-1 .tr-avatar-initials { color: var(--tr-avatar-1-text); }\n"
  @"  .tr-avatar-color-2 { background-color: var(--tr-avatar-2); } .tr-avatar-color-2 .tr-avatar-initials { color: var(--tr-avatar-2-text); }\n"
  @"  .tr-avatar-color-3 { background-color: var(--tr-avatar-3); } .tr-avatar-color-3 .tr-avatar-initials { color: var(--tr-avatar-3-text); }\n"
  @"  .tr-avatar-color-4 { background-color: var(--tr-avatar-4); } .tr-avatar-color-4 .tr-avatar-initials { color: var(--tr-avatar-4-text); }\n"
  @"  .tr-avatar-color-5 { background-color: var(--tr-avatar-5); } .tr-avatar-color-5 .tr-avatar-initials { color: var(--tr-avatar-5-text); }\n"
  @"  .tr-avatar-color-6 { background-color: var(--tr-avatar-6); } .tr-avatar-color-6 .tr-avatar-initials { color: var(--tr-avatar-6-text); }\n"
  @"  .tr-avatar-color-7 { background-color: var(--tr-avatar-7); } .tr-avatar-color-7 .tr-avatar-initials { color: var(--tr-avatar-7-text); }\n"
  @"  .tr-avatar-color-8 { background-color: var(--tr-avatar-8); } .tr-avatar-color-8 .tr-avatar-initials { color: var(--tr-avatar-8-text); }\n"
  @"  .tr-avatar-color-9 { background-color: var(--tr-avatar-9); } .tr-avatar-color-9 .tr-avatar-initials { color: var(--tr-avatar-9-text); }\n"
  @"  .tr-avatar-color-10 { background-color: var(--tr-avatar-10); } .tr-avatar-color-10 .tr-avatar-initials { color: var(--tr-avatar-10-text); }\n"
  @"  .tr-avatar-color-11 { background-color: var(--tr-avatar-11); } .tr-avatar-color-11 .tr-avatar-initials { color: var(--tr-avatar-11-text); }\n"
  @"  .tr-avatar-color-12 { background-color: var(--tr-avatar-12); } .tr-avatar-color-12 .tr-avatar-initials { color: var(--tr-avatar-12-text); }\n"
  @"  .tr-avatar-color-13 { background-color: var(--tr-avatar-13); } .tr-avatar-color-13 .tr-avatar-initials { color: var(--tr-avatar-13-text); }\n"
  @"  .tr-avatar-color-14 { background-color: var(--tr-avatar-14); } .tr-avatar-color-14 .tr-avatar-initials { color: var(--tr-avatar-14-text); }\n"
  @"  .tr-person { align-items: center; gap: var(--tr-space-s); align-self: flex-start; }\n"
  @"  .tr-person-picture { width: 28px; height: 28px; border-radius: 999px; background-color: var(--tr-accent);\n"
  @"                       align-items: center; justify-content: center; flex-shrink: 0; }\n"
  @"  .tr-person-initials { color: var(--tr-accent-text); font-size: var(--tr-small-font-size); font-weight: bold; }\n"
  @"  .tr-person-image { width: 28px; height: 28px; }\n"
  @"  .tr-person-remove-no { display: none; }\n"
  @"  .tr-page { flex-grow: 1; align-items: center; padding: var(--tr-space-l) var(--tr-space-m); }\n"
  @"  .tr-page-body { width: 100%; max-width: 640px; gap: var(--tr-space-l); }\n"
  @"  .tr-banner { align-items: center; gap: var(--tr-space-s) var(--tr-space-m); padding: var(--tr-space-s) var(--tr-space-m);\n"
  @"               flex-wrap: wrap; background-color: var(--tr-surface); border-bottom: 1px solid var(--tr-border); }\n"
  /* Narrow: the text keeps a readable measure and the buttons wrap to
     their own line, at the end (the pack gallery's stress view at 480). */
  @"  .tr-banner-text { flex-grow: 1; flex-shrink: 1; flex-basis: 200px; min-width: 160px; }\n"
  @"  .tr-banner-actions { margin-left: auto; }\n"
  @"  .tr-banner-title { font-weight: bold; flex-shrink: 0; }\n"
  @"  .tr-banner-warning .tr-banner-title { color: var(--tr-warning-text); }\n"
  @"  .tr-banner-error .tr-banner-title { color: var(--tr-danger); }\n"
  @"  .tr-banner-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-banner-warning { background-color: var(--tr-warning); }\n"
  @"  .tr-banner-warning .tr-banner-text { color: var(--tr-warning-text); }\n"
  @"  .tr-banner-error .tr-banner-text { color: var(--tr-danger); }\n"
  @"  .tr-row-list { gap: var(--tr-space-xs); }\n"
  @"  .tr-row-list-head { align-items: baseline; gap: var(--tr-space-s); }\n"
  @"  .tr-row-list-heading { font-weight: bold; }\n"
  @"  .tr-row-list-head-space { flex-grow: 1; }\n"
  @"  .tr-row-list-head-end { align-items: center; gap: var(--tr-space-s); }\n"
  @"  .tr-list-row-detail { gap: var(--tr-space-xs); flex-wrap: wrap; padding-top: var(--tr-space-xs); }\n"
  @"  .tr-row-list-count { color: var(--tr-muted); }\n"
  @"  .tr-row-list-toggle { align-self: center; width: 24px; height: 24px; margin-inline-start: -4px; }\n"
  @"  .tr-row-list-foldable-no { display: none; }\n"
  @"  .tr-disclosure { gap: var(--tr-space-xs); }\n"
  @"  .tr-disclosure-head { align-items: center; }\n"
  @"  .tr-disclosure-toggle { color: var(--tr-muted); }\n"
  @"  .tr-disclosure-content { gap: var(--tr-space-xs); padding-inline-start: 20px; }\n"
  @"  .tr-row-list-rows { border: 1px solid var(--tr-border); border-radius: var(--tr-radius); background-color: var(--tr-surface);\n"
  @"                      -tr-separators: 1px solid var(--tr-border); }\n"
  @"  .tr-list-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  /* The end rows of a boxed list follow its corners, inside its 1px border,
     so a focus ring or a selection doesn't cut across them. */
  @"  .tr-row-list-rows > .tr-list-row:first-child, .tr-group-body > .tr-list-row:first-child {\n"
  @"    border-top-left-radius: calc(var(--tr-radius) - 1px); border-top-right-radius: calc(var(--tr-radius) - 1px); }\n"
  @"  .tr-row-list-rows > .tr-list-row:last-child, .tr-group-body > .tr-list-row:last-child {\n"
  @"    border-bottom-left-radius: calc(var(--tr-radius) - 1px); border-bottom-right-radius: calc(var(--tr-radius) - 1px); }\n"
  @"  .tr-list-row-start { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-list-row-end { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-list-row-text { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-list-row-subtitle { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-list-row-meta { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-list-row-unread-yes .tr-list-row-title { font-weight: bold; }\n"
  @"  .tr-list-row-selected-yes { background-color: var(--tr-highlight); color: var(--tr-highlight-text); }\n"
  @"  .tr-list-row-selected-yes .tr-list-row-title { color: var(--tr-highlight-text); }\n"
  @"  .tr-toast { align-items: center; gap: var(--tr-space-m); padding: var(--tr-space-s) var(--tr-space-m);\n"
  @"              border-radius: var(--tr-radius-l); background-color: var(--tr-text); }\n"
  @"  .tr-toast-text { color: var(--tr-window); }\n"
  @"  .tr-toast-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-dialog { width: 380px; gap: var(--tr-space-m); padding: var(--tr-space-l);\n"
  @"               background-color: var(--tr-window); border: 1px solid var(--tr-border); border-radius: var(--tr-radius-l); }\n"
  @"  .tr-dialog-title { font-size: var(--tr-title-font-size); font-weight: bold; }\n"
  @"  .tr-dialog-actions { justify-content: flex-end; gap: var(--tr-space-s); }\n"
  @"  .tr-nav-sidebar { gap: 2px; padding: var(--tr-space-s); }\n"
  @"  .tr-nav-item { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-xs) var(--tr-space-s);\n"
  @"                 border-radius: var(--tr-radius); }\n"
  @"  .tr-nav-item-selected-yes { background-color: var(--tr-highlight); }\n"
  @"  .tr-nav-item-selected-yes .tr-nav-item-title { color: var(--tr-highlight-text); }\n"
  @"  .tr-nav-item-icon { width: 16px; height: 16px; }\n"
  @"  .tr-nav-item-icon- { display: none; }\n"
  @"  .tr-nav-item-space { flex-grow: 1; }\n"
  @"  .tr-nav-item-badge { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-nav-item-badge- { display: none; }\n"
  @"  .tr-nav-item-badge-kind-accent { color: var(--tr-accent); font-weight: bold; }\n"
  @"  .tr-nav-item-badge-kind-warning { color: var(--tr-warning-text); font-weight: bold; }\n"
  @"  .tr-nav-item-badge-kind-error { color: var(--tr-danger); font-weight: bold; }\n"
  @"  .tr-nav-item-key { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-entry-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-entry-row-label { color: var(--tr-muted); flex-shrink: 0; }\n"
  @"  .tr-entry-row-field { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-entry-row-end { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-switch-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-switch-row-text { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-switch-row-subtitle { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-switch-row-end { align-items: center; flex-shrink: 0; gap: var(--tr-space-s); }\n"
  @"  .tr-switch-row-start { align-items: center; flex-shrink: 0; }\n"
  @"  .tr-switch-row-state { color: var(--tr-muted); }\n"
  @"  .tr-kbd { align-self: center; padding: 0 var(--tr-space-xs); border: 1px solid var(--tr-border);\n"
  @"            border-bottom-width: 2px; border-radius: var(--tr-radius-s); background-color: var(--tr-surface); }\n"
  @"  .tr-kbd-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-code-block { border-radius: var(--tr-radius-s); background-color: var(--tr-code-fill); }\n"
  @"  .tr-code-block-head { align-items: center; gap: var(--tr-space-xs); padding: var(--tr-space-xs) var(--tr-space-xs) 0 var(--tr-space-s); }\n"
  @"  .tr-code-block-lang { flex-grow: 1; min-width: 0; color: var(--tr-text); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-code-block-copy { margin-inline-start: auto; }\n"
  @"  .tr-code-block-scroll { max-height: 480px; }\n"
  @"  .tr-code-block-body { padding: 0 var(--tr-space-s) var(--tr-space-s) var(--tr-space-s); }\n"
  @"  .tr-code-block-text { font-family: var(--tr-mono-font-family); white-space: pre; }\n"
  @"  .tr-code-block-wrap-yes .tr-code-block-text { white-space: pre-wrap; }\n"
  @"  .tr-entry-row-meta { gap: var(--tr-space-s); margin: 0 var(--tr-space-m) var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-entry-row-help { color: var(--tr-muted); font-size: 11px; flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-entry-row-status { font-size: 11px; flex-shrink: 0; }\n"
  @"  .tr-entry-row-status-success { color: var(--tr-success-text); }\n"
  @"  .tr-entry-row-status-error { color: var(--tr-error); }\n"
  @"  .tr-entry-row-count { color: var(--tr-muted); font-size: 11px; flex-shrink: 0; }\n"
  @"</style>\n"
  @"<kind element=\"label\" name=\"title\">font-size: 20px; font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"subtitle\">font-size: var(--tr-title-font-size); font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"body-strong\">font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"caption\">font-size: var(--tr-small-font-size); color: var(--tr-muted)</kind>\n"
  @"<kind element=\"label\" name=\"caption-heading\">font-size: var(--tr-small-font-size); font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"dim\">color: var(--tr-muted)</kind>\n"
  /* A focused action row (keyboard): an inset ring, so nothing moves. */
  @"<kind element=\"list-row\" name=\"focus\">outline: 2px solid var(--tr-accent); outline-offset: -2px</kind>\n"
  /* background: -tr-material(name): flat here; a pack may give one a
     gradient or, with -tr-theme-style, the theme's own surface. */
  @"<kind element=\"material\" name=\"window\">background: var(--tr-window)</kind>\n"
  @"<kind element=\"material\" name=\"content\">background: var(--tr-content)</kind>\n"
  @"<kind element=\"material\" name=\"sidebar\">background: var(--tr-sidebar)</kind>\n"
  @"<kind element=\"material\" name=\"inspector\">background: var(--tr-inspector)</kind>\n"
  @"<kind element=\"material\" name=\"header\">background: var(--tr-window)</kind>\n"
  @"<kind element=\"material\" name=\"card\">background: var(--tr-surface)</kind>\n"
  @"<kind element=\"material\" name=\"popover\">background: var(--tr-surface)</kind>\n"
  /* <date-picker> on GNUstep (TRDatePicker.m): the field, a part, and the
     part the keyboard is in. */
  @"<kind element=\"date-picker\" name=\"default\">background-color: Canvas; color: CanvasText; border: 1px solid var(--tr-border); border-radius: var(--tr-radius-s); padding: 1px 3px 1px 6px</kind>\n"
  @"<kind element=\"date-picker\" name=\"part\">border-radius: 3px; padding: 1px 2px</kind>\n"
  @"<kind element=\"date-picker\" name=\"part-active\">background-color: AccentColor; color: AccentColorText</kind>\n"
  /* A chat drawn as one text view reads these from code (TRSurfaceStyle;
     aimanager-next): mine tinted, the other side plain, events small. */
  @"<kind element=\"message\" name=\"me\">background-color: var(--tr-state-accent-tint); padding: var(--tr-space-s) var(--tr-space-m); border-radius: var(--tr-radius-l)</kind>\n"
  @"<kind element=\"message\" name=\"other\">padding: var(--tr-space-s) 0</kind>\n"
  @"<kind element=\"message\" name=\"event\">font-size: var(--tr-small-font-size); color: var(--tr-muted)</kind>\n"
  @"<kind element=\"message\" name=\"code\">font-family: monospace; background-color: var(--tr-state-neutral-tint); padding: var(--tr-space-s) var(--tr-space-m); border-radius: var(--tr-radius-s)</kind>\n"
  @"<kind element=\"message\" name=\"code-inline\">font-family: monospace; background-color: var(--tr-state-neutral-tint); padding: 0 2px; border-radius: var(--tr-radius-s)</kind>\n"

  @"<component name=\"tag\" description=\"A short status label on a row\">\n"
  @"  <prop name=\"surface\" type=\"enum\" values=\"normal, overlay\" default=\"normal\"/>\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"none\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"pattern\" type=\"enum\" values=\"none, paused\" default=\"none\"/>\n"
  @"  <prop name=\"kind\" type=\"enum\" values=\"neutral, accent, warning, success, error\" default=\"neutral\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-tag tr-tag-{kind} tr-tone-{tone} tr-emphasis-{emphasis} tr-pattern-{pattern} tr-surface-{surface}\" style=\"max-width: 100%; min-width: 0\"><label id=\"tr-tag-text\" class=\"tr-tag-label\" style=\"min-width: 0; flex-shrink: 1\">{text}</label></row>\n"
  @"</component>\n"
  @"<component name=\"badge\" description=\"A count\">\n"
  @"  <prop name=\"surface\" type=\"enum\" values=\"normal, overlay\" default=\"normal\"/>\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"none\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"pattern\" type=\"enum\" values=\"none, paused\" default=\"none\"/>\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-badge tr-tone-{tone} tr-emphasis-{emphasis} tr-pattern-{pattern} tr-surface-{surface}\"><label class=\"tr-badge-label\">{count}</label></row>\n"
  @"</component>\n"
  @"<component name=\"card\" description=\"A grouped block of content; kind tints it as a callout\">\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"none\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"pattern\" type=\"enum\" values=\"none, paused\" default=\"none\"/>\n"
  @"  <prop name=\"kind\" type=\"enum\" values=\"neutral, info, success, warning, error\" default=\"neutral\"/>\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"status\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"size\" type=\"enum\" values=\"normal, compact, large\" default=\"normal\"/>\n"
  @"  <prop name=\"surface\" type=\"enum\" values=\"normal, overlay\" default=\"normal\"/>\n"
  @"  <prop name=\"highlighted\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"draft\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"dimmed\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"stale\" type=\"boolean\" default=\"no\"/>\n"
  @"  <column class=\"tr-card tr-card-{kind} tr-tone-{tone} tr-emphasis-{emphasis} tr-pattern-{pattern} tr-card-size-{size} tr-surface-{surface} tr-card-highlighted-{highlighted} tr-card-draft-{draft} tr-card-dimmed-{dimmed} tr-card-stale-{stale}\"><row id=\"tr-card-head\" class=\"tr-card-head\"><label id=\"tr-card-title\" class=\"tr-card-title\" wraps=\"yes\">{title}</label><slot name=\"title-end\"/></row><row id=\"tr-card-status\" class=\"tr-card-status tr-tone-{tone}\"><row class=\"tr-card-status-dot\"/><label id=\"tr-card-status-text\" class=\"tr-card-status-label\">{status}</label></row><slot/><row class=\"tr-card-footer\"><slot name=\"footer\"/></row></column>\n"
  @"</component>\n"
  @"<component name=\"group\" description=\"A titled set of rows\">\n"
  @"  <prop name=\"heading\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"description\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-group\">\n"
  @"    <label class=\"tr-group-heading\">{heading}</label>\n"
  @"    <label class=\"tr-group-description\" wraps=\"yes\">{description}</label>\n"
  @"    <column class=\"tr-group-body\"><slot/></column>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"empty-state\" description=\"Nothing to show yet\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"compact\" type=\"enum\" values=\"no, yes\" default=\"no\"/>\n"
  @"  <column class=\"tr-empty-state tr-empty-state-compact-{compact}\">\n"
  @"    <label class=\"tr-empty-state-icon tr-empty-state-icon-{icon}\" icon=\"{icon}\"/>\n"
  @"    <label class=\"tr-empty-state-title\">{title}</label>\n"
  @"    <label id=\"tr-empty-state-text\" class=\"tr-empty-state-text\" wraps=\"yes\">{text}</label>\n"
  @"    <row class=\"tr-empty-state-actions\"><slot/></row>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"banner\" description=\"A lasting message across the window\">\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"none\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"pattern\" type=\"enum\" values=\"none, paused\" default=\"none\"/>\n"
  @"  <prop name=\"kind\" type=\"enum\" values=\"info, warning, error, success\" default=\"info\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-banner tr-banner-{kind} tr-tone-{tone} tr-emphasis-{emphasis} tr-pattern-{pattern}\">\n"
  @"    <label id=\"tr-banner-title\" class=\"tr-banner-title\">{title}</label>\n"
  @"    <label id=\"tr-banner-text\" class=\"tr-banner-text\" wraps=\"yes\">{text}</label>\n"
  @"    <row class=\"tr-banner-actions\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"row-list\" description=\"A list of things to act on\">\n"
  @"  <prop name=\"heading\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"foldable\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"folded\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"selection\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"selection-action\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"action\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"autosave\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-row-list\">\n"
  @"    <row class=\"tr-row-list-head\"><label class=\"tr-row-list-heading\">{heading}</label>"
  @"<label class=\"tr-row-list-count\">{count}</label><button id=\"tr-fold-toggle\" "
  @"class=\"tr-row-list-toggle tr-row-list-foldable-{foldable}\" bordered=\"no\" icon=\"chevron-down\"/>"
  @"<box class=\"tr-row-list-head-space\"/>"
  @"<row class=\"tr-row-list-head-end\"><slot name=\"heading-end\"/></row></row>\n"
  @"    <column class=\"tr-row-list-rows\"><slot/></column>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"list-row\" description=\"One row of a row-list\">\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"none\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"pattern\" type=\"enum\" values=\"none, paused\" default=\"none\"/>\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"subtitle\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"meta\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"unread\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"selected\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"action\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-list-row tr-list-row-unread-{unread} tr-list-row-selected-{selected} tr-tone-{tone} tr-emphasis-{emphasis} tr-pattern-{pattern}\">\n"
  @"    <row class=\"tr-list-row-start\"><label class=\"tr-list-row-icon tr-list-row-icon-{icon}\" icon=\"{icon}\"/><slot name=\"start\"/></row>\n"
  @"    <column class=\"tr-list-row-text\"><label class=\"tr-list-row-title\">{title}</label>"
  @"<label class=\"tr-list-row-subtitle\">{subtitle}</label>"
  @"<row class=\"tr-list-row-detail\"><slot name=\"detail\"/></row></column>\n"
  @"    <label class=\"tr-list-row-meta\">{meta}</label>\n"
  @"    <row class=\"tr-list-row-end\"><slot name=\"end\"/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"toast\" description=\"A passing message with an undo\">\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"timeout\" type=\"number\" min=\"0\" default=\"5\"/>\n"
  @"  <row class=\"tr-toast\">\n"
  @"    <label id=\"tr-toast-text\" class=\"tr-toast-text\">{text}</label>\n"
  @"    <row class=\"tr-toast-actions\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"dialog\" description=\"A question the window asks\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-dialog\">\n"
  @"    <label id=\"tr-dialog-title\" class=\"tr-dialog-title\" wraps=\"yes\">{title}</label>\n"
  @"    <label id=\"tr-dialog-text\" class=\"tr-dialog-text\" wraps=\"yes\">{text}</label>\n"
  @"    <column class=\"tr-dialog-content\"><slot/></column>\n"
  @"    <row id=\"tr-dialog-actions\" class=\"tr-dialog-actions\"/>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"nav-sidebar\" description=\"The window's top-level places\">\n"
  @"  <column class=\"tr-nav-sidebar\"><slot/></column>\n"
  @"</component>\n"
  @"<component name=\"nav-item\" description=\"One place in a nav-sidebar\">\n"
  @"  <prop name=\"title\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"action\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"badge\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"key\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"selected\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"badge-kind\" type=\"enum\" values=\"neutral, accent, warning, error\" default=\"neutral\"/>\n"
  @"  <row class=\"tr-nav-item tr-nav-item-selected-{selected}\">\n"
  @"    <label class=\"tr-nav-item-icon tr-nav-item-icon-{icon}\" icon=\"{icon}\"/>\n"
  @"    <button class=\"tr-nav-item-title\" bordered=\"no\" action=\"{action}\" arg=\"{arg}\">{title}</button>\n"
  @"    <box class=\"tr-nav-item-space\"/>\n"
  @"    <label class=\"tr-nav-item-badge tr-nav-item-badge-kind-{badge-kind} tr-nav-item-badge-{badge}\">{badge}</label>\n"
  @"    <label class=\"tr-nav-item-key\">{key}</label>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"disclosure\" description=\"A line that opens to show more (an expander)\">\n"
  @"  <prop name=\"title\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"expanded\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"action\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"autosave\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-disclosure tr-disclosure-expanded-{expanded}\">\n"
  @"    <row class=\"tr-disclosure-head\"><button id=\"tr-fold-toggle\" class=\"tr-disclosure-toggle\" bordered=\"no\" "
  @"icon=\"chevron-right\">{title}</button></row>\n"
  @"    <column class=\"tr-disclosure-content\"><slot/></column>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"form-actions\" description=\"A form's commit buttons (and a hint), placed by the pack\">\n"
  @"  <row class=\"tr-form-actions\">\n"
  @"    <row class=\"tr-form-actions-hint\"><slot name=\"hint\"/></row>\n"
  @"    <row class=\"tr-form-actions-buttons\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"avatar\" description=\"A person's initials on a colour picked from their name (AdwAvatar)\">\n"
  @"  <prop name=\"name\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"size\" type=\"number\" min=\"16\" max=\"128\" default=\"32\"/>\n"
  @"  <row class=\"tr-avatar tr-avatar-color-{color}\">"
  @"<label id=\"tr-avatar-initials\" class=\"tr-avatar-initials\">{initials}</label></row>\n"
  @"</component>\n"
  @"<component name=\"avatar-group\" description=\"People's avatars stacked, each overlapping the last (a chat's members)\">\n"
  @"  <prop name=\"max\" type=\"number\" min=\"1\" max=\"20\" default=\"3\"/>\n"
  @"  <prop name=\"size\" type=\"number\" min=\"16\" max=\"128\" default=\"24\"/>\n"
  @"  <row class=\"tr-avatar-group\"><slot/>"
  @"<row id=\"tr-avatar-group-more\" class=\"tr-avatar tr-avatar-group-more\">"
  @"<label id=\"tr-avatar-group-more-text\" class=\"tr-avatar-initials\">{more}</label></row></row>\n"
  @"</component>\n"
  @"<component name=\"person\" description=\"A person: their picture (or initials) and name, optionally removable\">\n"
  @"  <prop name=\"name\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"initials\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"image\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"removable\" type=\"enum\" values=\"no, yes\" default=\"no\"/>\n"
  @"  <row class=\"tr-person\">\n"
  @"    <row class=\"tr-person-picture\">\n"
  @"      <label id=\"tr-person-initials\" class=\"tr-person-initials\">{initials}</label>\n"
  @"      <image id=\"tr-person-image\" class=\"tr-person-image\" name=\"{image}\"/>\n"
  @"    </row>\n"
  @"    <label id=\"tr-person-name\" class=\"tr-person-name\">{name}</label>\n"
  @"    <row class=\"tr-person-remove-{removable}\"><slot name=\"remove\"/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"page\" description=\"A page of content, centred at a readable width (AdwClamp)\">\n"
  @"  <column class=\"tr-page\"><column class=\"tr-page-body\"><slot/></column></column>\n"
  @"</component>\n"
  @"<component name=\"switch-row\" description=\"An on/off setting: a title (and subtitle) with a switch at the end\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"subtitle\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-switch-row\">\n"
  @"    <row class=\"tr-switch-row-start\"><slot name=\"start\"/></row>\n"
  @"    <column class=\"tr-switch-row-text\">\n"
  @"      <label class=\"tr-switch-row-title\" wraps=\"yes\">{title}</label>\n"
  @"      <label class=\"tr-switch-row-subtitle\" wraps=\"yes\">{subtitle}</label>\n"
  @"    </column>\n"
  @"    <row class=\"tr-switch-row-end\"><label id=\"tr-switch-row-state\" class=\"tr-switch-row-state\"></label><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"status-mark\" description=\"A small state shape and its word; never a control\">\n"
  @"  <prop name=\"label\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"tone\" type=\"enum\" values=\"none, neutral, info, accent, success, warning, error, draft, attention\" default=\"neutral\"/>\n"
  @"  <prop name=\"emphasis\" type=\"enum\" values=\"normal, strong, quiet, outline\" default=\"normal\"/>\n"
  @"  <prop name=\"form\" type=\"enum\" values=\"auto, text, pill, mark\" default=\"auto\"/>\n"
  @"  <row class=\"tr-status-mark tr-status-mark-{form} tr-tone-{tone} tr-emphasis-{emphasis}\" a11y-label=\"{label}\">"
  @"<row class=\"tr-status-mark-dot\"/><label id=\"tr-status-mark-text\" class=\"tr-status-mark-label\">{label}</label></row>\n"
  @"</component>\n"
  @"<component name=\"kbd\" description=\"A key, as on the keyboard (a keycap)\">\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-kbd\"><label id=\"tr-kbd-text\" class=\"tr-kbd-label\">{text}</label></row>\n"
  @"</component>\n"
  @"<component name=\"code-block\" description=\"Code as written, on the code fill, with a Copy button\">\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"lang\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"wrap\" type=\"boolean\" default=\"no\"/>\n"
  @"  <column class=\"tr-code-block tr-code-block-wrap-{wrap}\">\n"
  @"    <row class=\"tr-code-block-head\"><label class=\"tr-code-block-lang\">{lang}</label>"
  @"<button id=\"tr-code-copy\" class=\"tr-code-block-copy\" bordered=\"no\" icon=\"copy\" a11y-label=\"Copy\"/></row>\n"
  @"    <scroll id=\"tr-code-scroll\" class=\"tr-code-block-scroll\" horizontal=\"auto\" scrollbar=\"auto\"><column class=\"tr-code-block-body\">"
  @"<label id=\"tr-code-text\" class=\"tr-code-block-text\">{text}</label></column></scroll>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"entry-row\" description=\"A labelled field (a field, tokens or textarea child)\">\n"
  @"  <prop name=\"label\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"help\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"invalid\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"status\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"status-kind\" type=\"enum\" values=\"none, success, error\" default=\"none\"/>\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"layout\" type=\"enum\" values=\"stacked, inline\" default=\"stacked\"/>\n"
  @"  <column class=\"tr-entry-row-wrap tr-entry-row-layout-{layout}\">\n"
  @"    <row class=\"tr-entry-row\">\n"
  @"      <label id=\"tr-entry-row-label\" class=\"tr-entry-row-label\">{label}</label>\n"
  @"      <column class=\"tr-entry-row-field\"><slot/></column>\n"
  @"      <row class=\"tr-entry-row-end\"><slot name=\"end\"/></row>\n"
  @"    </row>\n"
  @"    <row id=\"tr-entry-row-meta\" class=\"tr-entry-row-meta\">\n"
  @"      <label id=\"tr-entry-row-help\" class=\"tr-entry-row-help\" wraps=\"yes\">{help}</label>\n"
  @"      <label id=\"tr-entry-row-status\" class=\"tr-entry-row-status tr-entry-row-status-{status-kind}\">{status}</label>\n"
  @"      <label id=\"tr-entry-row-count\" class=\"tr-entry-row-count\">{count}</label>\n"
  @"    </row>\n"
  @"  </column>\n"
  @"</component>\n"
  @"</components>\n";

/* Trellis's own tests only: a fallback source to use instead, set before
   anything loads (fallback-recursion gives a component a kind). */
static NSString *gTRFallbackRolesOverride;
void TRSetFallbackRolesSourceForTesting(NSString *source) { gTRFallbackRolesOverride = [source copy]; }

NSString *TRFallbackRolesSource(void) { return gTRFallbackRolesOverride ?: kTRFallbackRoles; }

/* Parsed once, for the roles' props here and for the fallback pack
   (TRRolePack): it was parsed twice at launch (mail-client). */
TRMarkupDocument *TRFallbackRolesDocument(void)
{
  static TRMarkupDocument *doc;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    NSError *err = nil;
    doc = [TRMarkupDocument documentWithString: TRFallbackRolesSource() name: @"Trellis fallback roles" error: &err];
  });
  return doc;
}

NSArray<NSString *> *TRLabelKinds(void) { return @[ @"title", @"subtitle", @"body-strong", @"caption", @"caption-heading", @"dim" ]; }

/* The roles' props, from the fallback pack's <component>s. */
TRElementSchema *TRRolePropsSchema(void)
{
  static TRElementSchema *schema;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    TRElementSchema *s = [TRElementSchema new];
    TRMarkupDocument *d = TRFallbackRolesDocument();
    for (TRMarkupElement *c in d.root.children)
      {
        if (![c.name isEqualToString: @"component"] || [c.attributes[@"name"] length] == 0) continue;
        NSMutableDictionary *props = [NSMutableDictionary dictionary];
        BOOL slot = NO;
        NSMutableArray *walk = [NSMutableArray arrayWithArray: c.children];
        while ([walk count])
          {
            TRMarkupElement *k = [walk lastObject];
            [walk removeLastObject];
            if ([k.name isEqualToString: @"slot"]) slot = YES;
            [walk addObjectsFromArray: k.children];
          }
        for (TRMarkupElement *k in c.children)
          if ([k.name isEqualToString: @"prop"] && [k.attributes[@"name"] length])
            {
              NSString *why = nil;
              NSDictionary *pj = TRPropJSONForElement(k, &why);
              TRProp *p = pj ? [TRProp propWithJSONObject: pj] : nil;
              if (p) props[k.attributes[@"name"]] = p;
            }
        [s addElement: c.attributes[@"name"] props: props acceptsChildren: slot error: NULL];
      }
    schema = s;
  });
  return schema;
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
      /* What the loader rejects: a role's unknown or mistyped props, and a
         label kind that isn't on the type ramp. */
      if (role && TRRolePropsSchema().elements[n] != nil)
        {
          NSError *perr = nil;
          if ([TRRolePropsSchema() checkElement: e inDocument: doc error: &perr] == nil)
            {
              NSString *m = [perr localizedDescription] ?: @"bad props";
              NSRange colon = [m rangeOfString: @": <"];   /* drop the file:line: prefix */
              if (colon.location != NSNotFound) m = [m substringFromIndex: colon.location + 2];
              TRRoleFinding(out, @"error", e.line, m);
            }
        }
      if (([n isEqualToString: @"label"] || [n isEqualToString: @"text"]) && kind != nil && ![TRLabelKinds() containsObject: kind])
        TRRoleFinding(out, @"error", e.line, [NSString stringWithFormat:
          @"<%@ kind=\"%@\">: use %@", n, kind, [TRLabelKinds() componentsJoinedByString: @", "]]);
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
            @"search", @"more", @"check", @"plus", @"minus", @"attach", @"sidebar-show",
            @"bold", @"italic", @"underline", @"list-bullet", @"list-numbered", @"link", @"quote",
            @"grid", @"list", @"filter", @"image", @"open-menu", @"flag", @"copy", @"pencil" ];
}

/* A role pack's source as this Trellis can read it: a declaration
   naming a property it doesn't know, or using a --tr-* token it doesn't
   define (without a fallback), is dropped, and each such name is logged
   and added to skipped once. Other errors are left for the caller. */
NSString *TRReadablePackSource(NSString *source, NSString *name, NSMutableArray *skipped)
{
  for (int tries = 0; tries < 64; tries++)
    {
      NSError *err = nil;
      if ([TRMarkupDocument documentWithString: source name: name error: &err] != nil) return source;
      NSString *msg = [err localizedDescription] ?: @"";
      NSString *pattern = nil, *what = nil;
      NSRange r = [msg rangeOfString: @"unknown property \""];
      if (r.location != NSNotFound)
        {
          NSUInteger start = NSMaxRange(r);
          NSRange end = [msg rangeOfString: @"\"" options: 0 range: NSMakeRange(start, [msg length] - start)];
          if (end.location == NSNotFound) return source;
          NSString *prop = [msg substringWithRange: NSMakeRange(start, end.location - start)];
          what = [NSString stringWithFormat: @"property %@", prop];
          NSLog(@"Trellis: role pack %@: dropping unknown property \"%@\" (written for a newer Trellis?)", name, prop);
          pattern = [NSString stringWithFormat: @"%@\\s*:[^;}\"]*;?", [NSRegularExpression escapedPatternForString: prop]];
        }
      else if ((r = [msg rangeOfString: @"var(--tr-"]).location != NSNotFound
               && [msg rangeOfString: @") is not defined here"].location != NSNotFound)
        {
          NSUInteger start = r.location + 4;
          NSRange end = [msg rangeOfString: @")" options: 0 range: NSMakeRange(start, [msg length] - start)];
          if (end.location == NSNotFound) return source;
          NSString *token = [msg substringWithRange: NSMakeRange(start, end.location - start)];
          what = [NSString stringWithFormat: @"token %@", token];
          NSLog(@"Trellis: role pack %@: dropping declarations that use %@, which this Trellis doesn't define (written for a newer one?)",
                name, token);
          pattern = [NSString stringWithFormat: @"[-A-Za-z0-9]+\\s*:[^;}\"]*var\\(\\s*%@\\s*\\)[^;}\"]*;?",
                                                [NSRegularExpression escapedPatternForString: token]];
        }
      else return source;
      NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern: pattern options: 0 error: NULL];
      NSString *next = re ? [re stringByReplacingMatchesInString: source options: 0
                                                           range: NSMakeRange(0, [source length]) withTemplate: @""] : source;
      if ([next isEqualToString: source]) return source;
      if (![skipped containsObject: what]) [skipped addObject: what];
      source = next;
    }
  return source;
}
