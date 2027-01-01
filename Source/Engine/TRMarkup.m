/* TRMarkup.m - parser for .trellis layout files.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRMotion.h"
#import "TRMarkup.h"
#import "TRRecentCache+Internal.h"
#import "TRMarkup+Internal.h"
#import "TRBindingTest.h"
#import "TRStyle.h"
#import "TRStyle+Internal.h"
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

NSErrorDomain const TRMarkupErrorDomain = @"TRMarkupErrorDomain";
NSString *const TRMarkupErrorLineKey = @"line";
NSString *const TRMarkupErrorColumnKey = @"column";
NSString *const TRMarkupErrorKindKey = @"kind";

/* ------------------------------------------------------------------ */
#pragma mark Elements

@interface TRMarkupElement ()
{
@public
  NSString *_name;
  NSMutableDictionary *_attributes;
  NSMutableArray *_attributeOrder;
  NSMutableArray *_children;
  __weak TRMarkupElement *_parent;
  TRMarkupElement *_host;        /* a body root's stand-in parent (roles) */
  NSArray *_hostSiblings;
  __weak TRMarkupElement *_hostUse;
  NSMutableString *_text;
  NSMutableArray *_content;     /* NSString and TRMarkupElement, in order */
  NSUInteger _line, _column;
  NSArray *_classes;            /* -classes, split once per class attribute */
  NSString *_classesSource;
  TRMarkupElement *_source;     /* a copy's element: the parsed one it copies */
  NSMutableDictionary *_cascades; /* a parsed element's declarations for its copies, by their style key, */
  NSDictionary *_cascadeTokens;   /* ...under these built-in tokens */
  NSArray *_live;               /* with <if>/<each> in it: the elements of the views its box has now */
  BOOL _classSet;               /* its class= was changed after parsing, from: */
  NSString *_classWritten;      /* ...nil if it had none */
  __weak TRMarkupElement *_standsFor;   /* a <nav-page>'s copy: the one among its siblings */
  TRMarkupElement *_shared;     /* one view's own copy of a template's element: the shared one */
  NSMutableDictionary *_tests;  /* attribute -> @[its text, what it parses to] (TRBindingTest.h) */
}
@end


static TRKindDeclarationsProvider gTRKindProvider;
void TRSetKindDeclarationsProvider(TRKindDeclarationsProvider provider)
{
  gTRKindProvider = [provider copy];
}

static TRKindThemeDrawnProvider gTRKindThemeDrawn;
void TRSetKindThemeDrawnProvider(TRKindThemeDrawnProvider provider)
{
  gTRKindThemeDrawn = [provider copy];
}

@implementation TRMarkupElement
- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _attributes = [NSMutableDictionary dictionary];
      _attributeOrder = [NSMutableArray array];
      _children = [NSMutableArray array];
      _text = [NSMutableString string];
      _content = [NSMutableArray array];
    }
  return self;
}
- (NSArray *)content { return _content; }
- (NSString *)name { return _name; }
- (NSDictionary *)attributes { return _attributes; }
- (NSArray *)attributeOrder { return _attributeOrder; }
- (NSArray *)children { return _children; }
- (TRMarkupElement *)parent { return _parent; }
- (void)setHostParent:(TRMarkupElement *)host siblings:(NSArray *)siblings use:(TRMarkupElement *)use
{
  _host = host;
  _hostSiblings = [siblings copy];
  _hostUse = use;
}
- (TRMarkupElement *)hostedStandInWithParent:(TRMarkupElement *)host siblings:(NSArray *)siblings
{
  TRMarkupElement *s = [TRMarkupElement new];
  s->_name = [_name copy];
  s->_attributes = [_attributes mutableCopy];
  s->_attributeOrder = [_attributeOrder mutableCopy];
  s->_children = _children;   /* :empty sees the real children */
  s->_line = _line;
  s->_column = _column;
  [s setHostParent: host siblings: siblings use: self];
  return s;
}
- (NSUInteger)line { return _line; }
- (NSUInteger)column { return _column; }
- (NSString *)identifier { return _attributes[@"id"]; }
- (NSString *)text
{
  NSArray *words = [_text componentsSeparatedByCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSMutableArray *w = [NSMutableArray array];
  for (NSString *s in words) if ([s length]) [w addObject: s];
  return [w componentsJoinedByString: @" "];
}
/* Selector matching asks for an element's classes once per compound
   selector it tests; split the attribute once (and again only if the
   attribute object changes). */
- (NSArray *)classes
{
  NSString *attr = _attributes[@"class"];
  if (_classes != nil && attr == _classesSource) return _classes;
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *c in [attr componentsSeparatedByCharactersInSet:
                         [NSCharacterSet whitespaceCharacterSet]])
    if ([c length]) [out addObject: c];
  _classes = [out copy];
  _classesSource = attr;
  return _classes;
}
- (NSString *)description
{
  return [NSString stringWithFormat: @"<%@%@> (line %lu)", _name,
           _attributes[@"id"] ? [@" #" stringByAppendingString: _attributes[@"id"]] : @"",
           (unsigned long)_line];
}
@end

@interface TRMatchedDeclarations ()
{
@public
  NSString *_declarations, *_condition;
  NSUInteger _line;
  BOOL _structural;
  BOOL _defaultsLayer;   /* from @layer defaults: its --tr-* yield to the theme's */
}
@end
@implementation TRMatchedDeclarations
- (NSString *)declarations { return _declarations; }
- (NSString *)condition { return _condition; }
- (NSUInteger)line { return _line; }
- (BOOL)usesStructuralPseudoClass { return _structural; }
@end

/* ------------------------------------------------------------------ */
#pragma mark Selectors and rules

/* A structural pseudo-class: where the element sits among its siblings
   in the markup (not among the visible views: hidden="yes" and
   display: none don't move it, as in CSS). */
typedef NS_ENUM(NSInteger, TRPseudoKind) {
  TRPseudoNthChild,        /* :first-child is 0n+1 */
  TRPseudoNthLastChild,    /* :last-child is 0n+1 from the end */
  TRPseudoNthOfType,
  TRPseudoNthLastOfType,
  TRPseudoOnlyChild,
  TRPseudoOnlyOfType,
  TRPseudoNot
};

@class TRCompound;
@interface TRPseudo : NSObject
{
@public
  TRPseudoKind kind;
  NSInteger a, b;          /* an+b, for the nth kinds */
  TRCompound *negated;     /* for :not() */
}
@end
@implementation TRPseudo
@end

/* A compound selector: type? #id? .class* :pseudo* */
@interface TRCompound : NSObject
{
@public
  NSString *type, *ident;
  NSArray *classes;
  NSArray *pseudos;    /* TRPseudo */
  BOOL child;          /* combinator to the LEFT of this compound is '>' */
}
@end
@implementation TRCompound
@end

@interface TRRule : NSObject
{
@public
  NSArray *compounds;   /* left to right */
  NSString *declarations;
  NSString *condition;  /* @container condition, or nil */
  NSUInteger specificity, order, line;
  NSUInteger pos;       /* its selector's offset in the source */
  BOOL structural;      /* a compound has a structural pseudo-class */
  BOOL defaults;        /* in @layer defaults: below the pack's kinds */
}
@end
@implementation TRRule
@end

/* YES if a position (1-based) is an+b for some n >= 0. */
static BOOL TRNthMatches(NSInteger a, NSInteger b, NSInteger pos)
{
  if (a == 0) return pos == b;
  NSInteger d = pos - b;
  return d % a == 0 && d / a >= 0;
}

static BOOL TRCompoundMatches(TRCompound *c, TRMarkupElement *e);

/* <if>, <else> and <each> (0.15) have no box: to selectors their content
   is directly in the element around them. */
BOOL TRIsRegionName(NSString *n)
{
  return [n isEqualToString: @"if"] || [n isEqualToString: @"each"] || [n isEqualToString: @"else"];
}

static TRMarkupElement *TRStyleParent(TRMarkupElement *e)
{
  TRMarkupElement *p = e->_parent;
  while (p != nil && TRIsRegionName(p->_name)) p = p->_parent;
  return p;
}

static BOOL TRPseudoMatches(TRPseudo *p, TRMarkupElement *e)
{
  if (p->kind == TRPseudoNot) return !TRCompoundMatches(p->negated, e);
  /* The root element is the only child of nothing, unless it's a body
     root in a slot: then it counts as its use site among the slot's. */
  TRMarkupElement *up = TRStyleParent(e);
  NSArray *sibs = up ? (up->_live ?: up->_children) : @[e];
  TRMarkupElement *stands = e->_standsFor;
  TRMarkupElement *me = e->_shared ?: stands ?: e;
  if (up != nil && up->_live != nil && [up->_live indexOfObjectIdenticalTo: e] != NSNotFound) me = e;
  if (e->_parent == nil && e->_hostSiblings != nil && e->_hostUse != nil)
    {
      sibs = e->_hostSiblings;
      me = e->_hostUse;
    }
  BOOL ofType = p->kind == TRPseudoNthOfType || p->kind == TRPseudoNthLastOfType
                || p->kind == TRPseudoOnlyOfType;
  NSInteger before = 0, after = 0;
  BOOL seen = NO;
  for (TRMarkupElement *s in sibs)
    {
      if (s == me) { seen = YES; continue; }
      if (up != nil && up->_live == nil && TRIsRegionName(s->_name)) continue;   /* nothing built yet */
      if (ofType && ![s->_name isEqualToString: me->_name]) continue;
      if (seen) after++; else before++;
    }
  switch (p->kind)
    {
      case TRPseudoNthChild: case TRPseudoNthOfType: return TRNthMatches(p->a, p->b, before + 1);
      case TRPseudoNthLastChild: case TRPseudoNthLastOfType: return TRNthMatches(p->a, p->b, after + 1);
      case TRPseudoOnlyChild: case TRPseudoOnlyOfType: return before == 0 && after == 0;
      default: return NO;
    }
}

static BOOL TRCompoundMatches(TRCompound *c, TRMarkupElement *e)
{
  if (c->type && ![c->type isEqualToString: @"*"] && ![c->type isEqualToString: e->_name]) return NO;
  if (c->ident && ![c->ident isEqualToString: e->_attributes[@"id"]]) return NO;
  if ([c->classes count])
    {
      NSArray *ec = [e classes];
      for (NSString *k in c->classes) if (![ec containsObject: k]) return NO;
    }
  for (TRPseudo *p in c->pseudos)
    if (!TRPseudoMatches(p, e)) return NO;
  return YES;
}

/* "odd", "even", "3", "2n+1", "-n+3", "n" into a and b; NO if malformed. */
static BOOL TRParseNth(NSString *arg, NSInteger *a, NSInteger *b)
{
  NSString *s = [[arg stringByReplacingOccurrencesOfString: @"\x01" withString: @""] lowercaseString];
  if ([s isEqualToString: @"odd"]) { *a = 2; *b = 1; return YES; }
  if ([s isEqualToString: @"even"]) { *a = 2; *b = 0; return YES; }
  NSRange n = [s rangeOfString: @"n"];
  NSScanner *sc;
  if (n.location == NSNotFound)
    {
      NSInteger v;
      sc = [NSScanner scannerWithString: s];
      if (![sc scanInteger: &v] || ![sc isAtEnd]) return NO;
      *a = 0; *b = v;
      return YES;
    }
  NSString *as = [s substringToIndex: n.location], *bs = [s substringFromIndex: NSMaxRange(n)];
  if ([as isEqualToString: @""] || [as isEqualToString: @"+"]) *a = 1;
  else if ([as isEqualToString: @"-"]) *a = -1;
  else
    {
      sc = [NSScanner scannerWithString: as];
      if (![sc scanInteger: a] || ![sc isAtEnd]) return NO;
    }
  if ([bs length] == 0) { *b = 0; return YES; }
  if (![bs hasPrefix: @"+"] && ![bs hasPrefix: @"-"]) return NO;
  sc = [NSScanner scannerWithString: [bs hasPrefix: @"+"] ? [bs substringFromIndex: 1] : bs];
  return [sc scanInteger: b] && [sc isAtEnd];
}

/* Right-to-left matching with backtracking over descendant combinators. */
static BOOL TRMatchFrom(NSArray *compounds, NSInteger idx, TRMarkupElement *e)
{
  TRCompound *c = compounds[idx];
  if (!TRCompoundMatches(c, e)) return NO;
  if (idx == 0) return YES;
  TRMarkupElement *up = TRStyleParent(e) ?: e->_host;
  if (c->child)
    return up != nil && TRMatchFrom(compounds, idx - 1, up);
  for (TRMarkupElement *p = up; p != nil; p = TRStyleParent(p) ?: p->_host)
    if (TRMatchFrom(compounds, idx - 1, p)) return YES;
  return NO;
}

@implementation TRMarkupElement (TRBindingTest)
- (id)tr_parsed:(NSString *)name with:(id (^)(NSString *text))parse
{
  if (_shared) return [_shared tr_parsed: name with: parse];
  NSString *text = _attributes[name];
  if (text == nil) return nil;
  NSArray *had = _tests[name];
  if (had && [had[0] isEqualToString: text]) return had[1];
  id made = parse(text);
  if (made == nil) return nil;
  if (_tests == nil) _tests = [NSMutableDictionary dictionary];
  _tests[name] = @[ text, made ];
  return made;
}
- (id)tr_testForAttribute:(NSString *)name why:(NSString **)why
{
  __block NSString *problem = nil;
  id made = [self tr_parsed: name with: ^id (NSString *text) {
    NSString *bad = nil;
    id p = TRParseTest(text, &bad);
    problem = bad;
    return p;
  }];
  if (made == nil && why) *why = problem;
  return made;
}
- (NSArray *)tr_listForAttribute:(NSString *)name names:(TRBindingNames)names why:(NSString **)why
{
  __block NSString *problem = nil;
  id made = [self tr_parsed: name with: ^id (NSString *text) {
    NSString *bad = nil;
    id p = TRParseBindingList(text, names, &bad);
    problem = bad;
    return p;
  }];
  if (made == nil && why) *why = problem;
  return made;
}
@end

@implementation TRMarkupElement (TRInternalClasses)
- (BOOL)tr_isCopy { return _source != nil; }
- (TRMarkupElement *)tr_shared { return _shared; }
- (BOOL)tr_isInTemplate
{
  for (TRMarkupElement *p = self; p != nil; p = p->_parent)
    if ([p->_name isEqualToString: @"template"] || (p != self && [p->_name isEqualToString: @"each"])) return YES;
  return NO;
}
- (NSArray *)tr_liveChildren { return _live; }
- (void)tr_setLiveChildren:(NSArray *)elements { _live = [elements copy]; }
- (TRMarkupElement *)tr_styleParent { return TRStyleParent(self); }
- (TRMarkupElement *)tr_copyForOneView
{
  TRMarkupElement *c = [TRMarkupElement new];
  c->_shared = _shared ?: self;
  c->_name = _name;
  [c->_attributes setDictionary: _attributes];
  [c->_attributeOrder setArray: _attributeOrder];
  c->_parent = _parent;
  c->_host = _host;
  c->_hostSiblings = _hostSiblings;
  c->_hostUse = _hostUse;
  [c->_children setArray: _children];
  [c->_content setArray: _content];
  [c->_text setString: _text];
  c->_line = _line;
  c->_column = _column;
  return c;
}
- (void)tr_setClassAttribute:(NSString *)value
{
  if (!_classSet) { _classSet = YES; _classWritten = _attributes[@"class"]; }
  if (value) _attributes[@"class"] = [value copy];
  else [_attributes removeObjectForKey: @"class"];
  if (value && ![_attributeOrder containsObject: @"class"]) [_attributeOrder addObject: @"class"];
  if (!value) [_attributeOrder removeObject: @"class"];
  _classes = nil;
  _classesSource = nil;
  _cascades = nil;
}
@end

/* ------------------------------------------------------------------ */
#pragma mark Document

@interface TRMarkupDocument ()
{
  NSString *_name;
  NSString *_src;
  NSUInteger _pos, _len;
  NSUInteger _lcPos, _lcLine, _lcCol;   /* last lineCol: answer, to resume from */
  TRMarkupElement *_root;
  NSMutableDictionary *_templates;
  NSMutableArray *_rules;
  NSString *_owner;
  NSError *_error;
  NSMapTable *_customCache;        /* element -> resolved custom properties */
  NSMapTable *_boundProperties;    /* element -> its bind-var= values now (0.15) */
  NSUInteger _styleGeneration;     /* goes up when styles compiled from it are out of date */
  BOOL _loaded;                    /* views were built from it */
  TRMarkupDocument *_loadedFrom;   /* a later load's copy: the one the app has */
  int _hasRegions;                 /* 1 no, 2 yes, 0 not looked yet */
  NSDictionary *_customCacheTokens;   /* ...made under these built-in tokens */
  NSString *_cascadeKey;           /* a copy: its values in the attributes styles read (nil: not shared) */
  /* Rules by their rightmost compound's id, first class or type, so an
     element is only tested against rules that can match it (Blink and
     Stylo bucket rules the same way). Rebuilt when _rules grows. */
  NSMutableDictionary<NSString *, NSMutableArray *> *_rulesById, *_rulesByClass, *_rulesByType;
  NSMutableArray *_rulesAnywhere;
  NSUInteger _indexedRuleCount;
  NSMutableDictionary<NSString *, NSArray *> *_keyframes;   /* name -> @[ text, offset in the stylesheet, line ] */
  BOOL _parseDefaults;                 /* inside @layer defaults while parsing */
}
@end

/* ---- Custom properties (--name, var()) ---- */

static NSDictionary *gBuiltinCustom;

/* "a: b; c: d(e;f)" -> [[a, b], [c, d(e;f)]]: split on ';' outside
   parentheses, then at the first ':'. Pieces without ':' are kept with
   a nil value (TRStyle reports them). */
static NSArray<NSArray<NSString *> *> *TRSplitDeclarations(NSString *decls)
{
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger n = [decls length], start = 0;
  int depth = 0;
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  for (NSUInteger i = 0; i <= n; i++)
    {
      unichar c = i < n ? [decls characterAtIndex: i] : ';';
      if (c == '(') depth++;
      else if (c == ')' && depth > 0) depth--;
      else if (c == ';' && depth == 0)
        {
          NSString *piece = [[decls substringWithRange: NSMakeRange(start, i - start)] stringByTrimmingCharactersInSet: ws];
          start = i + 1;
          if ([piece length] == 0) continue;
          NSRange colon = [piece rangeOfString: @":"];
          if (colon.location == NSNotFound) { [out addObject: @[piece]]; continue; }
          [out addObject: @[[[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: ws],
                            [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: ws]]];
        }
    }
  return out;
}

static NSString *TRJoinDeclarations(NSArray<NSArray<NSString *> *> *pairs)
{
  NSMutableArray *parts = [NSMutableArray array];
  for (NSArray *p in pairs)
    [parts addObject: [p count] > 1 ? [NSString stringWithFormat: @"%@: %@", p[0], p[1]] : p[0]];
  return [parts componentsJoinedByString: @"; "];
}

/* position: sticky (0.19). */
static BOOL TRSaysSticky(NSString *text)
{
  if ([text rangeOfString: @"sticky" options: NSCaseInsensitiveSearch].location == NSNotFound) return NO;
  for (NSArray *pair in TRSplitDeclarations(text))
    if ([pair count] > 1 && [pair[0] isEqualToString: @"position"] && [[pair[1] lowercaseString] isEqualToString: @"sticky"]) return YES;
  return NO;
}

static NSString *TRWithoutSticky(NSString *text)
{
  if (!TRSaysSticky(text)) return text;
  NSMutableArray *keep = [NSMutableArray array];
  for (NSArray *pair in TRSplitDeclarations(text))
    if (!([pair count] > 1 && [pair[0] isEqualToString: @"position"] && [[pair[1] lowercaseString] isEqualToString: @"sticky"]))
      [keep addObject: pair];
  return TRJoinDeclarations(keep);
}

/* The root of a <template> whose copies are rows: a <virtual>'s, an
   <outline>'s, or one that code registers with a TRVirtualBox. */
static BOOL TRIsListRow(TRMarkupElement *e)
{
  return [e.parent.name isEqualToString: @"template"] && ![e.parent.parent.name isEqualToString: @"table-column"];
}

/* Replaces var(--name) and var(--name, fallback) in a value. Returns nil
   and sets *missing when a variable is undefined and has no fallback. */
static NSString *TRSubstituteVars(NSString *value, NSDictionary *vars, int depth, NSString **missing)
{
  if ([value rangeOfString: @"var("].location == NSNotFound) return value;
  if (depth > 16) { if (missing) *missing = @"(a cycle)"; return nil; }
  NSMutableString *out = [NSMutableString string];
  NSUInteger n = [value length], i = 0;
  while (i < n)
    {
      NSRange r = [value rangeOfString: @"var(" options: 0 range: NSMakeRange(i, n - i)];
      if (r.location == NSNotFound) { [out appendString: [value substringFromIndex: i]]; break; }
      [out appendString: [value substringWithRange: NSMakeRange(i, r.location - i)]];
      /* the matching ')' and the first top-level ',' */
      NSUInteger j = NSMaxRange(r), comma = NSNotFound;
      int d = 1;
      for (; j < n; j++)
        {
          unichar c = [value characterAtIndex: j];
          if (c == '(') d++;
          else if (c == ')' && --d == 0) break;
          else if (c == ',' && d == 1 && comma == NSNotFound) comma = j;
        }
      if (j >= n) { if (missing) *missing = @"(an unclosed var())"; return nil; }
      NSUInteger nameEnd = comma != NSNotFound ? comma : j;
      NSString *name = [[value substringWithRange: NSMakeRange(NSMaxRange(r), nameEnd - NSMaxRange(r))]
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      NSString *rep = vars[name];
      if (rep == nil && comma != NSNotFound)
        rep = [[value substringWithRange: NSMakeRange(comma + 1, j - comma - 1)]
          stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if (rep == nil) { if (missing) *missing = name; return nil; }
      rep = TRSubstituteVars(rep, vars, depth + 1, missing);
      if (rep == nil) return nil;
      [out appendString: rep];
      i = j + 1;
    }
  return out;
}

NSString *TRValueWithProperties(NSString *value, NSDictionary *properties)
{
  return TRSubstituteVars(value, properties, 0, NULL);
}

/* An element's custom properties with its bind-var= values over them. A
   copy per element was a third of the load of a page of bound views: a
   theme has over a hundred tokens. */
@interface TRPropertiesOver : NSDictionary
{
  NSDictionary *_over, *_base;
  NSArray *_keys;
}
- (instancetype)initWithValues:(NSDictionary *)over base:(NSDictionary *)base;
@end

@implementation TRPropertiesOver
- (instancetype)initWithValues:(NSDictionary *)over base:(NSDictionary *)base
{
  if ((self = [super init]) != nil)
    {
      _over = [over copy];
      _base = base;   /* a cached one: never changed */
    }
  return self;
}
- (NSArray *)tr_keys
{
  if (_keys == nil)
    {
      NSMutableArray *k = [[_base allKeys] mutableCopy];
      for (NSString *n in _over) if (_base[n] == nil) [k addObject: n];
      _keys = k;
    }
  return _keys;
}
- (NSUInteger)count { return [[self tr_keys] count]; }
- (id)objectForKey:(id)k { return [_over objectForKey: k] ?: [_base objectForKey: k]; }
- (NSEnumerator *)keyEnumerator { return [[self tr_keys] objectEnumerator]; }
- (id)copyWithZone:(NSZone *)z { (void)z; return self; }
@end

@implementation TRMarkupDocument

+ (instancetype)documentWithContentsOfFile:(NSString *)path error:(NSError **)error
{
  NSError *readError = nil;
  NSString *src = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: &readError];
  if (src == nil)
    {
      /* GNUstep can fail without an error; say what failed. */
      if (readError == nil)
        readError = [NSError errorWithDomain: NSCocoaErrorDomain code: NSFileReadUnknownError
                                    userInfo: @{NSFilePathErrorKey: path ?: @"",
                                                NSLocalizedDescriptionKey: [NSString stringWithFormat:
                                                  @"%@: can't read the file (missing, unreadable or not UTF-8)", path]}];
      if (error) *error = readError;
      return nil;
    }
  return [self documentWithString: src name: path error: error];
}

+ (instancetype)documentWithString:(NSString *)source name:(NSString *)name error:(NSError **)error
{
  TRMarkupDocument *d = [[self alloc] init];
  d->_name = [name copy] ?: @"<string>";
  d->_src = [source copy];
  d->_len = [source length];
  d->_templates = [NSMutableDictionary dictionary];
  d->_rules = [NSMutableArray array];
  if (![d parse])
    {
      if (error) *error = d->_error;
      return nil;
    }
  return d;
}

- (NSString *)name { return _name; }
- (TRMarkupElement *)root { return _root; }
- (NSDictionary *)templates { return _templates; }

/* The built-in tokens are process-wide: the AppKit layer sets them on
   the main thread while a document may be parsed on another. Readers get
   an immutable dictionary under the lock and keep it. */
/* The --tr-* tokens the active theme's pack sets (<theme-tokens>): an
   app's @layer defaults doesn't override these (0.14). Set before the
   tokens, whose change drops the cached cascades. */
static NSSet<NSString *> *gThemeTokenNames;
+ (void)setThemeTokenNames:(NSSet<NSString *> *)names
{
  NSSet *copy = [names copy];
  @synchronized ([TRMarkupDocument class]) { gThemeTokenNames = copy; }
}

+ (NSSet<NSString *> *)themeTokenNames
{
  @synchronized ([TRMarkupDocument class]) { return gThemeTokenNames ?: [NSSet set]; }
}

/* What's under an app's properties: the theme's tokens, once known. */
static NSDictionary *gBuiltinBase;
+ (void)tr_setThemeTokens:(NSDictionary<NSString *, NSString *> *)tokens
{
  NSDictionary *copy = [tokens copy];
  @synchronized ([TRMarkupDocument class]) { gBuiltinBase = copy; }
}

+ (void)setBuiltinCustomProperties:(NSDictionary<NSString *, NSString *> *)properties
{
  /* Trellis's own are always there: without them its role packs and kinds,
     read before the theme's tokens are set, lost what uses one. The same
     dictionary is kept when none is missing (caches go by it). */
  NSDictionary *base, *copy = [properties copy];
  @synchronized ([TRMarkupDocument class])
    {
      if (gBuiltinBase == nil) gBuiltinBase = [self defaultBuiltinCustomProperties];
      base = gBuiltinBase;
    }
  for (NSString *k in base)
    if (copy != nil && copy[k] == nil)
      {
        NSMutableDictionary *all = [base mutableCopy];
        [all addEntriesFromDictionary: copy];
        copy = [all copy];
        break;
      }
  @synchronized ([TRMarkupDocument class]) { gBuiltinCustom = copy; }
}

+ (NSDictionary<NSString *, NSString *> *)builtinCustomProperties
{
  @synchronized ([TRMarkupDocument class])
    {
      if (gBuiltinCustom == nil) gBuiltinCustom = [self defaultBuiltinCustomProperties];
      return gBuiltinCustom;
    }
}

/* Values for a typical desktop theme; the AppKit layer replaces the
   metrics with the running theme's (TRLoader). */
+ (NSDictionary<NSString *, NSString *> *)defaultBuiltinCustomProperties
{
  return @{
    @"--tr-font-size": @"13px", @"--tr-small-font-size": @"11px", @"--tr-label-font-size": @"10px",
    @"--tr-title-font-size": @"17px",
    @"--tr-control-height": @"22px", @"--tr-field-height": @"22px", @"--tr-scroller-width": @"15px",
    @"--tr-space-xs": @"2px", @"--tr-space-s": @"4px", @"--tr-space-m": @"8px", @"--tr-space-l": @"12px",
    @"--tr-space-xl": @"20px",
    /* <action-bar> (0.14): room each side of a command's label, and a
       theme's seam between two commands (Cromatica's curved one). */
    @"--tr-action-bar-item-padding": @"12px",
    @"--tr-action-bar-seam": @"0px",
    @"--tr-radius-s": @"4px", @"--tr-radius": @"6px", @"--tr-radius-l": @"10px",
    /* Motion (0.16): the times Trellis's own motion takes (TRMotionTime),
       and what styles and -animate:changes:completion: can use. */
    @"--tr-motion-fast": @"120ms", @"--tr-motion": @"200ms", @"--tr-motion-slow": @"240ms",
    @"--tr-motion-curve": @"ease-out",
    @"--tr-text": @"CanvasText", @"--tr-surface": @"Canvas", @"--tr-window": @"-tr-window-background",
    @"--tr-muted": @"GrayText", @"--tr-border": @"-tr-separator", @"--tr-accent": @"AccentColor",
    @"--tr-accent-text": @"AccentColorText", @"--tr-link": @"LinkText", @"--tr-danger": @"-tr-error",
    @"--tr-error": @"-tr-error", @"--tr-success": @"-tr-success", @"--tr-success-text": @"-tr-success-text",
    @"--tr-sidebar": @"-tr-window-background",
    /* Since 0.14: the main work area and a side panel beside it. Until a
       theme sets them they are --tr-window and --tr-surface, so nothing
       changes for an app that switches to them (aimanager-next). */
    @"--tr-content": @"var(--tr-window)", @"--tr-inspector": @"var(--tr-surface)",
    @"--tr-warning": @"-tr-warning-background", @"--tr-warning-text": @"-tr-warning-text",
    @"--tr-warning-foreground": @"-tr-warning-foreground", @"--tr-success-tint": @"-tr-success-tint",
    @"--tr-error-tint": @"-tr-error-tint", @"--tr-error-border": @"-tr-error-border", @"--tr-warning-tint": @"-tr-warning-tint",
    @"--tr-highlight": @"Highlight", @"--tr-highlight-text": @"HighlightText",
    /* A sidebar's selected item (unreleased; winuitheme, aimanager-next):
       the selection's colours until a theme gives a quieter one. */
    @"--tr-sidebar-selected": @"var(--tr-highlight)", @"--tr-sidebar-selected-text": @"var(--tr-highlight-text)",
    @"--tr-mark": @"Mark",
    /* text-selection= (0.24): the theme's selected-text pair until an app
       or a theme sets another. */
    @"--tr-selected-text": @"HighlightText", @"--tr-selected-text-background": @"Highlight",
    /* <canvas> (0.14): selection rings, a drop target, alignment guides,
       the snap grid while dragging. */
    @"--tr-canvas-selection": @"AccentColor", @"--tr-canvas-drop": @"AccentColor",
    @"--tr-guide": @"#ff2d78", @"--tr-canvas-grid": @"-tr-separator",
    /* Hover and pressed state layers (0.14), for -tr-tint. */
    @"--tr-hover-fill": @"-tr-hover-fill", @"--tr-pressed-fill": @"-tr-pressed-fill", @"--tr-subtle-fill": @"-tr-subtle-fill",
    /* Code (0.14.1): the fill behind inline <code> and code blocks, and
       their face. The fill is the text colour, faint, so it reads over a
       window, a surface or a panel alike; a pack sets its own in
       <theme-tokens>. */
    @"--tr-code-fill": @"-tr-code-fill", @"--tr-mono-font-family": @"monospace",
    /* The header bar (0.14.2): room at its top that its items keep clear,
       for a theme whose window resize band runs along it (Cromatica: 5). */
    @"--tr-header-top-inset": @"0px",
    /* States (0.14): one kind list for tag, card-heading, heading-kind
       and apps. --tr-state-NAME is a solid fill and -text the text on it;
       -tint a pale (translucent) fill and -tint-text the text on that.
       The values are appearance-aware colours (TRBoxView.m); a theme's
       pack sets its own in <theme-tokens>. */
    @"--tr-state-neutral": @"-tr-state-neutral", @"--tr-state-neutral-text": @"-tr-state-neutral-text",
    @"--tr-state-neutral-tint": @"-tr-state-neutral-tint", @"--tr-state-neutral-tint-text": @"-tr-state-neutral-tint-text",
    @"--tr-state-info": @"-tr-state-info", @"--tr-state-info-text": @"-tr-state-info-text",
    @"--tr-state-info-tint": @"-tr-state-info-tint", @"--tr-state-info-tint-text": @"-tr-state-info-tint-text",
    @"--tr-state-accent": @"-tr-state-accent", @"--tr-state-accent-text": @"-tr-state-accent-text",
    @"--tr-state-accent-tint": @"-tr-state-accent-tint", @"--tr-state-accent-tint-text": @"-tr-state-accent-tint-text",
    @"--tr-state-success": @"-tr-state-success", @"--tr-state-success-text": @"-tr-state-success-text",
    @"--tr-state-success-tint": @"-tr-state-success-tint", @"--tr-state-success-tint-text": @"-tr-state-success-tint-text",
    @"--tr-state-warning": @"-tr-state-warning", @"--tr-state-warning-text": @"-tr-state-warning-text",
    @"--tr-state-warning-tint": @"-tr-state-warning-tint", @"--tr-state-warning-tint-text": @"-tr-state-warning-tint-text",
    @"--tr-state-error": @"-tr-state-error", @"--tr-state-error-text": @"-tr-state-error-text",
    @"--tr-state-error-tint": @"-tr-state-error-tint", @"--tr-state-error-tint-text": @"-tr-state-error-tint-text",
    @"--tr-state-draft": @"-tr-state-draft", @"--tr-state-draft-text": @"-tr-state-draft-text",
    @"--tr-state-draft-tint": @"-tr-state-draft-tint", @"--tr-state-draft-tint-text": @"-tr-state-draft-tint-text",
    @"--tr-state-attention": @"-tr-state-attention", @"--tr-state-attention-text": @"-tr-state-attention-text",
    @"--tr-state-attention-tint": @"-tr-state-attention-tint", @"--tr-state-attention-tint-text": @"-tr-state-attention-tint-text",
    /* <avatar>'s 14 colours (libadwaita's count), each with its text colour. */
    @"--tr-avatar-1": @"#a63030", @"--tr-avatar-1-text": @"#ffffff",
    @"--tr-avatar-2": @"#a66630", @"--tr-avatar-2-text": @"#ffffff",
    @"--tr-avatar-3": @"#a69c30", @"--tr-avatar-3-text": @"#ffffff",
    @"--tr-avatar-4": @"#78a630", @"--tr-avatar-4-text": @"#ffffff",
    @"--tr-avatar-5": @"#42a630", @"--tr-avatar-5-text": @"#ffffff",
    @"--tr-avatar-6": @"#30a654", @"--tr-avatar-6-text": @"#ffffff",
    @"--tr-avatar-7": @"#30a68a", @"--tr-avatar-7-text": @"#ffffff",
    @"--tr-avatar-8": @"#308aa6", @"--tr-avatar-8-text": @"#ffffff",
    @"--tr-avatar-9": @"#3054a6", @"--tr-avatar-9-text": @"#ffffff",
    @"--tr-avatar-10": @"#4230a6", @"--tr-avatar-10-text": @"#ffffff",
    @"--tr-avatar-11": @"#7830a6", @"--tr-avatar-11-text": @"#ffffff",
    @"--tr-avatar-12": @"#a6309c", @"--tr-avatar-12-text": @"#ffffff",
    @"--tr-avatar-13": @"#a63066", @"--tr-avatar-13-text": @"#ffffff",
    @"--tr-avatar-14": @"#727272", @"--tr-avatar-14-text": @"#ffffff",
  };
}

/* The custom properties an element sees: its parent's (a top-level
   template's root sees the document root's), then its own unconditional
   declarations in cascade order, each resolved where it is defined. */
- (NSDictionary<NSString *, NSString *> *)customPropertiesForElement:(TRMarkupElement *)e
{
  NSDictionary *tokens = [TRMarkupDocument builtinCustomProperties];
  if (e == nil) return tokens;
  /* The cache is filled while parsing, often before the AppKit layer has
     installed the theme's tokens (on the first load): a program's first
     page saw only Trellis's defaults (password-manager under Cromatica).
     New tokens, a new cache. */
  if (_customCacheTokens != tokens) { _customCache = nil; _customCacheTokens = tokens; }
  if (_customCache == nil) _customCache = [NSMapTable strongToStrongObjectsMapTable];
  NSDictionary *cached = [_customCache objectForKey: e];
  if (cached) return cached;
  TRMarkupElement *parent = e->_parent;
  BOOL topTemplate = NO;
  if (parent == nil && e != _root)
    for (NSString *k in _templates) if (_templates[k] == e) topTemplate = YES;
  NSDictionary *inherited = parent ? [self customPropertiesForElement: parent]
                           : (topTemplate && _root ? [self customPropertiesForElement: _root]
                              : [[TRMarkupDocument builtinCustomProperties] copy]);
  /* Copied only when the element declares one: one that declares none
     shares its parent's (cromatic-theme: a copy per element was about
     8 ms of a 122-token pack's parse). Cached dictionaries are never
     changed, and a root's is a copy of the built-ins. */
  NSMutableDictionary *vars = nil;
  NSSet *themeOwned = nil;
  for (TRMatchedDeclarations *m in [self rawDeclarationsForElement: e])
    {
      if (m->_condition != nil) continue;
      if ([m->_declarations rangeOfString: @"--"].location == NSNotFound) continue;
      if (m->_defaultsLayer && themeOwned == nil) themeOwned = [TRMarkupDocument themeTokenNames];
      for (NSArray *pair in TRSplitDeclarations(m->_declarations))
        if ([pair count] > 1 && [pair[0] hasPrefix: @"--"])
          {
            /* @layer defaults sits below the theme's pack, tokens too. */
            if (m->_defaultsLayer && [themeOwned containsObject: pair[0]]) continue;
            if (vars == nil) vars = [inherited mutableCopy];
            NSString *v = TRSubstituteVars(pair[1], vars, 0, NULL);
            if (v) vars[pair[0]] = v;
          }
    }
  /* bind-var= (0.15) comes last, as style= would. */
  NSDictionary *bound = [_boundProperties objectForKey: e->_shared ?: e];
  NSDictionary *result = vars ? (NSDictionary *)vars : inherited;
  if ([bound count]) result = [[TRPropertiesOver alloc] initWithValues: bound base: result];
  [_customCache setObject: result forKey: e];
  return result;
}

/* Declarations with custom properties removed and var() replaced. nil
   (and *missing) if a variable is undefined. A conditional block's own
   custom properties apply inside it (they don't inherit). */
- (NSString *)resolveDeclarations:(NSString *)decls vars:(NSDictionary *)vars missing:(NSString **)missing
{
  if ([decls rangeOfString: @"--"].location == NSNotFound && [decls rangeOfString: @"var("].location == NSNotFound)
    return decls;
  NSMutableDictionary *local = nil;
  NSMutableArray *out = [NSMutableArray array];
  for (NSArray *pair in TRSplitDeclarations(decls))
    {
      if ([pair count] > 1 && [pair[0] hasPrefix: @"--"])
        {
          if (local == nil) local = [vars mutableCopy];
          NSString *v = TRSubstituteVars(pair[1], local, 0, NULL);
          if (v) local[pair[0]] = v;
          continue;
        }
      if ([pair count] > 1)
        {
          NSString *v = TRSubstituteVars(pair[1], local ?: vars, 0, missing);
          if (v == nil) return nil;
          [out addObject: @[pair[0], v]];
        }
      else
        [out addObject: pair];
    }
  return TRJoinDeclarations(out);
}
- (NSString *)ownerClassName { return _owner; }

/* ---- Errors with line:column ---- */

/* Positions come in increasing order while parsing, so each call resumes
   from the last one (scanning from the start every time made parsing
   quadratic in the file's size); an earlier position starts over. */
- (void)lineCol:(NSUInteger)pos line:(NSUInteger *)line col:(NSUInteger *)col
{
  NSUInteger i = 0, l = 1, c = 1;
  if (_lcLine > 0 && pos >= _lcPos) { i = _lcPos; l = _lcLine; c = _lcCol; }
  for (; i < pos && i < _len; i++)
    {
      if ([_src characterAtIndex: i] == '\n') { l++; c = 1; }
      else c++;
    }
  _lcPos = i; _lcLine = l; _lcCol = c;
  *line = l; *col = c;
}

- (BOOL)failAt:(NSUInteger)pos message:(NSString *)fmt, ... NS_FORMAT_FUNCTION(2,3)
{
  va_list ap;
  va_start(ap, fmt);
  NSString *m = [[NSString alloc] initWithFormat: fmt arguments: ap];
  va_end(ap);
  NSUInteger l, c;
  [self lineCol: pos line: &l col: &c];
  NSString *full = [NSString stringWithFormat: @"%@:%lu:%lu: %@", _name, (unsigned long)l, (unsigned long)c, m];
  _error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorSyntax
                           userInfo: @{NSLocalizedDescriptionKey: full,
                                       @"line": @(l), @"column": @(c)}];
  return NO;
}

/* ---- Lexing helpers ---- */

- (unichar)peek { return _pos < _len ? [_src characterAtIndex: _pos] : 0; }
- (BOOL)lookingAt:(NSString *)s
{
  return _pos + [s length] <= _len
    && [[_src substringWithRange: NSMakeRange(_pos, [s length])] isEqualToString: s];
}
- (void)skipSpace
{
  while (_pos < _len && [[NSCharacterSet whitespaceAndNewlineCharacterSet]
                          characterIsMember: [_src characterAtIndex: _pos]])
    _pos++;
}
static BOOL TRIsNameChar(unichar c)
{
  return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
    || c == '-' || c == '_' || c == ':' || c == '.';
}
- (NSString *)readName
{
  NSUInteger start = _pos;
  while (_pos < _len && TRIsNameChar([_src characterAtIndex: _pos])) _pos++;
  return _pos > start ? [_src substringWithRange: NSMakeRange(start, _pos - start)] : nil;
}

static NSString *TRDecodeEntities(NSString *s)
{
  if ([s rangeOfString: @"&"].location == NSNotFound) return s;
  /* One pass: the five XML entities, &nbsp;, and numeric references
     (&#10003; and &#x2713;). Anything else stays as written. */
  static NSDictionary *named;
  if (named == nil)
    named = @{ @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"amp": @"&", @"nbsp": @" " };
  NSMutableString *out = [NSMutableString stringWithCapacity: [s length]];
  NSUInteger i = 0, n = [s length];
  while (i < n)
    {
      NSRange amp = [s rangeOfString: @"&" options: 0 range: NSMakeRange(i, n - i)];
      if (amp.location == NSNotFound) { [out appendString: [s substringFromIndex: i]]; break; }
      [out appendString: [s substringWithRange: NSMakeRange(i, amp.location - i)]];
      NSRange semi = [s rangeOfString: @";" options: 0 range: NSMakeRange(amp.location, MIN(n - amp.location, (NSUInteger)12))];
      NSString *name = semi.location == NSNotFound ? nil
        : [s substringWithRange: NSMakeRange(amp.location + 1, semi.location - amp.location - 1)];
      NSString *rep = name ? named[name] : nil;
      if (rep == nil && [name hasPrefix: @"#"] && [name length] > 1)
        {
          unsigned long cp = 0;
          BOOL hex = [name hasPrefix: @"#x"] || [name hasPrefix: @"#X"];
          NSString *digits = [name substringFromIndex: hex ? 2 : 1];
          NSScanner *sc = [NSScanner scannerWithString: digits];
          BOOL ok;
          if (hex) { unsigned long long v = 0; ok = [sc scanHexLongLong: &v] && [sc isAtEnd]; cp = (unsigned long)v; }
          else { long long v = 0; ok = [sc scanLongLong: &v] && [sc isAtEnd] && v >= 0; cp = (unsigned long)v; }
          if (ok && cp > 0 && cp <= 0x10FFFF && !(cp >= 0xD800 && cp <= 0xDFFF))
            {
              if (cp > 0xFFFF)
                {
                  unichar pair[2] = { (unichar)(0xD800 + ((cp - 0x10000) >> 10)), (unichar)(0xDC00 + ((cp - 0x10000) & 0x3FF)) };
                  rep = [NSString stringWithCharacters: pair length: 2];
                }
              else
                {
                  unichar c = (unichar)cp;
                  rep = [NSString stringWithCharacters: &c length: 1];
                }
            }
        }
      if (rep != nil)
        {
          [out appendString: rep];
          i = semi.location + 1;
        }
      else
        {
          [out appendString: @"&"];
          i = amp.location + 1;
        }
    }
  return out;
}

/* ---- Markup ---- */

- (BOOL)parse
{
  NSMutableArray *stack = [NSMutableArray array];
  while (_pos < _len)
    {
      if ([self lookingAt: @"<!--"])
        {
          NSRange end = [_src rangeOfString: @"-->" options: 0 range: NSMakeRange(_pos, _len - _pos)];
          if (end.location == NSNotFound) return [self failAt: _pos message: @"unterminated comment"];
          NSString *body = [_src substringWithRange: NSMakeRange(_pos + 4, end.location - _pos - 4)];
          NSRange o = [body rangeOfString: @"owner:"];
          if (o.location != NSNotFound && _owner == nil)
            _owner = [[body substringFromIndex: NSMaxRange(o)]
              stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          _pos = NSMaxRange(end);
          continue;
        }
      if ([self lookingAt: @"</"])
        {
          NSUInteger at = _pos;
          _pos += 2;
          NSString *n = [self readName];
          [self skipSpace];
          if ([self peek] != '>') return [self failAt: _pos message: @"expected '>'"];
          _pos++;
          TRMarkupElement *top = [stack lastObject];
          if (top == nil) return [self failAt: at message: @"unexpected </%@>", n];
          if (![top->_name isEqualToString: n])
            return [self failAt: at message: @"</%@> does not match <%@> opened at line %lu",
                                 n, top->_name, (unsigned long)top->_line];
          [stack removeLastObject];
          continue;
        }
      if ([self peek] == '<')
        {
          NSUInteger at = _pos;
          _pos++;
          NSString *n = [self readName];
          if (n == nil) return [self failAt: _pos message: @"expected an element name after '<'"];
          TRMarkupElement *e = [TRMarkupElement new];
          e->_name = n;
          [self lineCol: at line: &e->_line col: &e->_column];
          for (;;)
            {
              [self skipSpace];
              unichar c = [self peek];
              if (c == '>' || c == '/') break;
              if (c == 0) return [self failAt: _pos message: @"unterminated <%@>", n];
              NSUInteger attrAt = _pos;
              NSString *an = [self readName];
              if (an == nil) return [self failAt: _pos message: @"bad attribute in <%@>", n];
              [self skipSpace];
              NSString *av = @"yes";
              if ([self peek] == '=')
                {
                  _pos++;
                  [self skipSpace];
                  unichar q = [self peek];
                  if (q != '"' && q != '\'')
                    return [self failAt: _pos message: @"attribute %@ needs a quoted value", an];
                  _pos++;
                  NSUInteger vs = _pos;
                  while (_pos < _len && [_src characterAtIndex: _pos] != q) _pos++;
                  if (_pos >= _len) return [self failAt: vs message: @"unterminated attribute value"];
                  av = TRDecodeEntities([_src substringWithRange: NSMakeRange(vs, _pos - vs)]);
                  _pos++;
                }
              if (e->_attributes[an] != nil)
                return [self failAt: attrAt message: @"duplicate attribute %@", an];
              e->_attributes[an] = av;
              [e->_attributeOrder addObject: an];
            }
          BOOL selfClosing = NO;
          if ([self peek] == '/') { selfClosing = YES; _pos++; }
          if ([self peek] != '>') return [self failAt: _pos message: @"expected '>' to close <%@>", n];
          _pos++;

          if ([n isEqualToString: @"style"])
            {
              if (selfClosing) continue;
              NSRange end = [_src rangeOfString: @"</style>" options: 0 range: NSMakeRange(_pos, _len - _pos)];
              if (end.location == NSNotFound) return [self failAt: at message: @"<style> is not closed"];
              NSUInteger cssStart = _pos;
              _pos = NSMaxRange(end);
              if (![self parseCSS: [_src substringWithRange: NSMakeRange(cssStart, end.location - cssStart)]
                           offset: cssStart condition: nil])
                return NO;
              continue;
            }
          if ([n isEqualToString: @"trellis"])
            {
              /* Optional document wrapper: <trellis owner="Class"> ... </trellis> */
              if (e->_attributes[@"owner"]) _owner = e->_attributes[@"owner"];
              if (!selfClosing) [stack addObject: e];
              e->_name = @"trellis";
              continue;
            }
          TRMarkupElement *parent = [stack lastObject];
          if (parent != nil && ![parent->_name isEqualToString: @"trellis"])
            {
              e->_parent = parent;
              [parent->_children addObject: e];
              [parent->_content addObject: e];
            }
          else if ([n isEqualToString: @"template"])
            {
              NSString *tid = e->_attributes[@"id"];
              if (tid == nil) return [self failAt: at message: @"<template> needs an id"];
              _templates[tid] = e;
            }
          else
            {
              if (_root != nil)
                return [self failAt: at message: @"a .trellis file has one root element; <%@> is a second one (root is <%@> at line %lu)",
                                     n, _root->_name, (unsigned long)_root->_line];
              _root = e;
            }
          if (!selfClosing) [stack addObject: e];
          continue;
        }
      /* Text */
      NSUInteger ts = _pos;
      while (_pos < _len && [_src characterAtIndex: _pos] != '<') _pos++;
      NSString *t = [_src substringWithRange: NSMakeRange(ts, _pos - ts)];
      TRMarkupElement *top = [stack lastObject];
      if (top != nil && ![top->_name isEqualToString: @"trellis"])
        {
          NSString *dt = TRDecodeEntities(t);
          [top->_text appendString: dt];
          [top->_content addObject: dt];
        }
      else if ([[t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length])
        return [self failAt: ts message: @"text outside the root element"];
    }
  if ([stack count] && !([stack count] == 1 && [((TRMarkupElement *)stack[0])->_name isEqualToString: @"trellis"]))
    {
      TRMarkupElement *open = [stack lastObject];
      NSUInteger l = open->_line;
      return [self failAt: _len message: @"<%@> opened at line %lu is never closed", open->_name, (unsigned long)l];
    }
  if (_root == nil) return [self failAt: 0 message: @"no root element"];
  return [self validateStyles];
}

/* Every inline style must parse, so errors point at the element. */
- (BOOL)validateStyles
{
  for (TRMarkupElement *e in [self allElements])
    {
      /* var(): every use must resolve, to a valid value. */
      for (TRMatchedDeclarations *m in [self rawDeclarationsForElement: e])
        {
          if ([m->_declarations rangeOfString: @"var("].location == NSNotFound) continue;
          NSString *missing = nil;
          NSString *r = [self resolveDeclarations: m->_declarations vars: [self customPropertiesForElement: e]
                                          missing: &missing];
          NSError *err = nil;
          NSString *msg = nil;
          if (r == nil)
            msg = [missing hasPrefix: @"("] ? [NSString stringWithFormat: @"var(): %@", [missing substringWithRange: NSMakeRange(1, [missing length] - 2)]]
                : [NSString stringWithFormat: @"var(%@) is not defined here (define it on this element or an ancestor, or give a fallback)", missing];
          else if ([TRStyle styleWithDeclarations: TRWithoutSticky(r) error: &err] == nil)
            msg = [NSString stringWithFormat: @"after var(): %@", [err localizedDescription]];
          if (msg)
            {
              _error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorCustomProperty userInfo: @{
                NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu:%lu: <%@>: %@",
                  _name, (unsigned long)e->_line, (unsigned long)e->_column, e->_name, msg]}];
              return NO;
            }
        }
      NSString *dirAttr = e->_attributes[@"dir"];
      if (dirAttr && !([dirAttr isEqualToString: @"rtl"] || [dirAttr isEqualToString: @"ltr"]))
        {
          _error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorInvalidAttribute userInfo: @{
            NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu:%lu: <%@ dir=\"%@\">: use ltr or rtl",
              _name, (unsigned long)e->_line, (unsigned long)e->_column, e->_name, dirAttr]}];
          return NO;
        }
      NSString *st = e->_attributes[@"style"];
      NSError *err = nil;
      if (st && [st rangeOfString: @"var("].location == NSNotFound && [TRStyle styleWithDeclarations: TRWithoutSticky(st) error: &err] == nil)
        {
          _error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorInvalidAttribute userInfo: @{
            NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu:%lu: <%@ style>: %@",
              _name, (unsigned long)e->_line, (unsigned long)e->_column, e->_name, [err localizedDescription]]}];
          return NO;
        }
    }
  return [self tr_validateSticky];
}

/* ---- position: sticky (0.19) ---- */

- (BOOL)tr_isSticky:(TRMarkupElement *)e
{
  NSString *position = nil;
  for (TRMatchedDeclarations *m in [self tr_declarationsWithSticky: e])
    if (m->_condition == nil)
      for (NSArray *pair in TRSplitDeclarations(m->_declarations))
        if ([pair count] > 1 && [pair[0] isEqualToString: @"position"]) position = [pair[1] lowercaseString];
  return [position isEqualToString: @"sticky"];
}

- (BOOL)tr_mentionsSticky
{
  for (TRRule *r in _rules)
    if ([r->declarations rangeOfString: @"sticky" options: NSCaseInsensitiveSearch].location != NSNotFound) return YES;
  for (TRMarkupElement *e in [self allElements])
    if ([e->_attributes[@"style"] rangeOfString: @"sticky" options: NSCaseInsensitiveSearch].length > 0) return YES;
  return NO;
}

- (BOOL)tr_validateSticky
{
  if (![self tr_mentionsSticky]) return YES;
  for (TRMarkupElement *e in [self allElements])
    {
      BOOL said = NO;
      NSString *top = nil, *why = nil;
      for (TRMatchedDeclarations *m in [self tr_declarationsWithSticky: e])
        {
          BOOL here = TRSaysSticky(m->_declarations);
          if (here && m->_condition != nil) why = @"it can't depend on a state or a container";
          said = said || here;
          for (NSArray *pair in TRSplitDeclarations(m->_declarations))
            if ([pair count] > 1 && [pair[0] isEqualToString: @"top"]) top = pair[1];
        }
      if (!said) continue;
      if (!TRIsListRow(e)) why = TR_STICKY_PLACE;
      else if ([e->_parent->_parent->_attributes[@"axis"] isEqualToString: @"horizontal"])
        why = @"a <virtual axis=\"horizontal\"> has no section headers";
      else if (why == nil && !([top length] && [[NSScanner scannerWithString: top] scanFloat: NULL] && [top doubleValue] == 0))
        why = @"it needs top: 0, the one place it sticks to";
      if (why == nil) continue;
      _error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorInvalidAttribute userInfo: @{
        NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu:%lu: <%@>: position: sticky: %@",
          _name, (unsigned long)e->_line, (unsigned long)e->_column, e->_name, why]}];
      return NO;
    }
  return YES;
}

/* ---- Binding lists and state names (0.15) ---- */

NSSet<NSString *> *TRReservedStates(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"hover", @"pressed", @"focus", @"focus-within", @"checked", nil];
  });
  return set;
}

/* Plain loops: -invertedSet builds a bitmap of all of Unicode (140 KB)
   each time, and these run per bound view. */
BOOL TRIsStateName(NSString *s)
{
  NSUInteger n = [s length];
  for (NSUInteger i = 0; i < n; i++)
    {
      unichar c = [s characterAtIndex: i];
      if (!((c >= 'a' && c <= 'z') || (i > 0 && ((c >= '0' && c <= '9') || c == '-')))) return NO;
    }
  return n > 0;
}

BOOL TRIsClassName(NSString *s)
{
  NSUInteger n = [s length];
  for (NSUInteger i = 0; i < n; i++)
    {
      unichar c = [s characterAtIndex: i];
      if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_')) return NO;
    }
  return n > 0;
}

BOOL TRIsBindingPath(NSString *text)
{
  NSString *p = [text hasPrefix: @"!"] ? [text substringFromIndex: 1] : text;
  if ([p rangeOfCharacterFromSet: [NSCharacterSet characterSetWithCharactersInString: @" \t\r\n;:!"]].location != NSNotFound) return NO;
  for (NSString *key in [p componentsSeparatedByString: @"."])
    if ([key length] == 0) return NO;   /* "", "a..b", "a." */
  return YES;
}

NSString *TRParseKey(NSString *text, TRKeyModifiers *modifiers, NSString **why)
{
  static NSDictionary *names;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    /* AppKit's function key characters, which the engine doesn't import. */
    NSMutableDictionary *d = [@{ @"return": @"\r", @"escape": @"\e",
      @"backspace": @"\x7f", @"delete": [NSString stringWithFormat: @"%C", (unichar)0xF728],
      @"up": [NSString stringWithFormat: @"%C", (unichar)0xF700], @"down": [NSString stringWithFormat: @"%C", (unichar)0xF701],
      @"left": [NSString stringWithFormat: @"%C", (unichar)0xF702], @"right": [NSString stringWithFormat: @"%C", (unichar)0xF703],
      @"home": [NSString stringWithFormat: @"%C", (unichar)0xF729], @"end": [NSString stringWithFormat: @"%C", (unichar)0xF72B],
      @"page-up": [NSString stringWithFormat: @"%C", (unichar)0xF72C], @"page-down": [NSString stringWithFormat: @"%C", (unichar)0xF72D],
    } mutableCopy];
    for (int i = 1; i <= 12; i++) d[[NSString stringWithFormat: @"f%d", i]] = [NSString stringWithFormat: @"%C", (unichar)(0xF704 + i - 1)];
    names = d;
  });
  NSString *rest = [text lowercaseString];
  TRKeyModifiers m = 0;
  NSDictionary *prefixes = @{ @"shift+": @(TRKeyShift), @"alt+": @(TRKeyAlt), @"command+": @(TRKeyCommand) };
  for (BOOL more = YES; more; )
    {
      more = NO;
      for (NSString *p in prefixes)
        if ([rest hasPrefix: p] && [rest length] > [p length])
          { m |= [prefixes[p] unsignedIntegerValue]; rest = [rest substringFromIndex: [p length]]; more = YES; }
    }
  NSString *key = names[rest];
  unichar c = [rest length] == 1 ? [rest characterAtIndex: 0] : 0;
  BOOL letter = c >= 'a' && c <= 'z';
  if (key == nil && c > ' ' && c < 0x7f) key = letter && (m & TRKeyShift) ? [rest uppercaseString] : rest;
  if (key == nil)
    {
      if (why) *why = [NSString stringWithFormat: @"key=\"%@\": a character, return, escape, backspace, delete, up, down, left, right, "
                                                  @"home, end, page-up, page-down or f1 to f12, after shift+, alt+ or command+", text];
      return nil;
    }
  /* What shift makes of another character depends on the keyboard. */
  if (c != 0 && !letter && (m & TRKeyShift))
    {
      if (why) *why = [NSString stringWithFormat: @"key=\"%@\": shift+ goes with a letter or a named key; write the character itself", text];
      return nil;
    }
  BOOL alone = [rest isEqualToString: @"return"] || [rest isEqualToString: @"escape"] || ([rest hasPrefix: @"f"] && c == 0);
  if (!alone) m |= TRKeyCommand;
  if (modifiers) *modifiers = m;
  return key;
}

static TRMarkupElement *TRMenuIn(TRMarkupElement *e, NSString *ident)
{
  if ([e.name isEqualToString: @"menu"]) return [e.attributes[@"id"] isEqualToString: ident] ? e : nil;
  for (TRMarkupElement *c in e.children)
    {
      TRMarkupElement *m = TRMenuIn(c, ident);
      if (m) return m;
    }
  return nil;
}

TRMarkupElement *TRMenuNamed(NSString *ident, TRMarkupElement *from, TRMarkupDocument *doc)
{
  TRMarkupElement *top = from;
  while (top.parent) top = top.parent;
  TRMarkupElement *m = TRMenuIn(top, ident);
  return m ?: (doc.root ? TRMenuIn(doc.root, ident) : nil);
}

NSString *TRMenuProblem(TRMarkupElement *e)
{
  if ([e.attributes[@"id"] length] == 0) return @"<menu> needs an id=, for menu= to name";
  for (NSString *k in e.attributeOrder)
    if (![k isEqualToString: @"id"]) return [NSString stringWithFormat: @"<menu> doesn't take %@=", k];
  if (![@[ @"column", @"row", @"box" ] containsObject: e.parent.name ?: @""])
    return @"<menu> goes directly in a <column>, <row> or <box>";
  BOOL any = NO;
  for (TRMarkupElement *c in e.children)
    {
      if ([c.name isEqualToString: @"separator"]) continue;
      if (![c.name isEqualToString: @"item"])
        return [NSString stringWithFormat: @"<menu> holds <item>s and <separator/>s, not <%@>", c.name];
      any = YES;
      if (c.attributes[@"action"] == nil && ![c.attributes[@"enabled"] isEqualToString: @"no"])
        return @"an <item> in a <menu> needs action= (or enabled=\"no\")";
      NSString *why = nil;
      if (c.attributes[@"key"] && TRParseKey(c.attributes[@"key"], NULL, &why) == nil) return why;
    }
  return any ? nil : @"<menu> has no <item>s";
}

NSString *TRRegionProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *n = e.name;
  NSSet *takes = [n isEqualToString: @"if"] ? [NSSet setWithObject: @"test"]
    : ([n isEqualToString: @"each"] ? [NSSet setWithObjects: @"items", @"key", @"reorder-action", nil] : [NSSet set]);
  for (NSString *k in e.attributeOrder)
    if (![takes containsObject: k])
      return [NSString stringWithFormat: @"<%@> has no box and doesn't take %@=; put it on what's inside", n, k];
  NSArray *in = @[ @"column", @"row", @"box", @"scroll", @"popover", @"preview", @"nav-page", @"if", @"else", @"each" ];
  if (e.parent == nil || ![in containsObject: e.parent.name])
    return [NSString stringWithFormat: @"<%@> goes directly in a <column>, <row>, <box>, <scroll>, <popover> or <preview>, "
                                       @"or in another <if>, <else> or <each>", n];
  if ([e.children count] == 0) return [NSString stringWithFormat: @"<%@> is empty", n];
  if ([[[e text] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length])
    return [NSString stringWithFormat: @"text directly in <%@>; put it in a <label>", n];
  if ([n isEqualToString: @"if"])
    {
      NSString *why = nil;
      if ([a[@"test"] length] == 0) return @"<if> needs test=\"key.path\" (or \"!key.path\", or a condition such as \"count > 3\")";
      if ([e tr_testForAttribute: @"test" why: &why] == nil) return [NSString stringWithFormat: @"test=\"%@\": %@", a[@"test"], why];
    }
  if ([n isEqualToString: @"each"])
    {
      if (a[@"items"] == nil || !TRIsBindingPath(a[@"items"]) || [a[@"items"] hasPrefix: @"!"]) return @"<each> needs items=\"key.path\"";
      if (a[@"key"] && (!TRIsBindingPath(a[@"key"]) || [a[@"key"] hasPrefix: @"!"]))
        return [NSString stringWithFormat: @"key=\"%@\" isn't a key path", a[@"key"]];
      if (a[@"reorder-action"] && a[@"key"] == nil) return @"reorder-action= names rows by key: give the <each> key=";
    }
  if ([n isEqualToString: @"else"])
    {
      TRMarkupElement *before = nil;
      for (id c in e.parent->_content)
        {
          if (c == e) break;
          if ([c isKindOfClass: [TRMarkupElement class]]) before = c;
          else if ([[c stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length]) before = nil;
        }
      if (![before.name isEqualToString: @"if"]) return @"<else> goes right after an <if>";
    }
  return nil;
}

NSString *TRBindValueProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *n = e.name, *p = a[@"bind-value"];
  NSArray *with = @[ @"field", @"textarea", @"tokens", @"checkbox", @"radio", @"switch", @"switch-row", @"slider",
                     @"stepper", @"color-well", @"date-picker", @"popup", @"segmented", @"view-switcher" ];
  if (![with containsObject: n] && !([n isEqualToString: @"button"] && a[@"checked"]))
    return [NSString stringWithFormat: @"<%@> has no value to write (it's for %@ and <button checked=>; bind= shows one)", n,
                                       [with componentsJoinedByString: @", "]];
  if ([p hasPrefix: @"!"] || !TRIsBindingPath(p)) return [NSString stringWithFormat: @"\"%@\" isn't a key path", p];
  if (a[@"bind"]) return @"bind= is the one-way form; use one of them";
  if (a[@"format"]) return @"format= is one way (shown, never read back); use it with bind=";
  if ([n isEqualToString: @"segmented"] && [a[@"tracking"] isEqualToString: @"momentary"])
    return @"tracking=\"momentary\" keeps no selection";
  if ([n isEqualToString: @"textarea"] && a[@"rich"] && ![[a[@"rich"] lowercaseString] isEqualToString: @"no"])
    return @"a rich=\"yes\" textarea's content isn't plain text; read tr_HTMLString";
  return nil;
}

NSString *TRBindFocusProblem(TRMarkupElement *e)
{
  NSString *p = e.attributes[@"bind-focus"];
  if ([p hasPrefix: @"!"] || !TRIsBindingPath(p)) return [NSString stringWithFormat: @"\"%@\" isn't a key path", p];
  for (TRMarkupElement *x = e.parent; x != nil; x = x.parent)
    if ([x.name isEqualToString: @"template"]) return @"a <template>'s rows are used again; put it around the list";
  return nil;
}

NSString *TRStepperProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  for (NSString *k in @[ @"min", @"max", @"step", @"value" ])
    {
      if (a[k] == nil) continue;
      double d = 0;
      NSScanner *sc = [NSScanner scannerWithString: a[k]];
      if (![sc scanDouble: &d] || ![sc isAtEnd]) return [NSString stringWithFormat: @"<stepper %@=\"%@\">: not a number", k, a[k]];
    }
  if (a[@"step"] && [a[@"step"] doubleValue] <= 0) return @"<stepper step=>: more than 0";
  if (a[@"min"] && a[@"max"] && [a[@"min"] doubleValue] >= [a[@"max"] doubleValue]) return @"<stepper>: min= is less than max=";
  return nil;
}

/* gnustep-base's -rangeOfUnit:inUnit:forDate: has no answer for this. */
NSInteger TRDaysIn(NSInteger month, NSInteger year)
{
  if (month == 2) return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28;
  return month == 4 || month == 6 || month == 9 || month == 11 ? 30 : 31;
}

NSDate *TRDateFromMarkup(NSString *text)
{
  int y = 0, m = 0, d = 0, h = 0, min = 0, used = 0;
  const char *s = [text UTF8String];
  BOOL ok = sscanf(s, "%4d-%2d-%2d%n", &y, &m, &d, &used) == 3;
  if (ok && s[used] != 0)
    {
      int more = 0;
      ok = (s[used] == ' ' || s[used] == 'T') && sscanf(s + used + 1, "%2d:%2d%n", &h, &min, &more) == 2 && s[used + 1 + more] == 0;
    }
  if (!ok || y < 1 || m < 1 || m > 12 || d < 1 || d > TRDaysIn(m, y) || h < 0 || h > 23 || min < 0 || min > 59) return nil;
  NSDateComponents *c = [NSDateComponents new];
  [c setYear: y]; [c setMonth: m]; [c setDay: d]; [c setHour: h]; [c setMinute: min]; [c setSecond: 0];
  NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [cal setTimeZone: [NSTimeZone localTimeZone]];
  return [cal dateFromComponents: c];
}

NSString *TRImageProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *src = a[@"src"], *path = a[@"bind-src"];
  if (path && ([path hasPrefix: @"!"] || !TRIsBindingPath(path))) return [NSString stringWithFormat: @"<image bind-src=\"%@\">: use a key path", path];
  if (path && (src || a[@"name"] || a[@"bind"])) return @"<image bind-src=>: it replaces src=, name= and bind=; use one";
  NSRange c = src ? [src rangeOfString: @"://"] : NSMakeRange(NSNotFound, 0);
  if (c.location != NSNotFound && ![@[ @"https", @"file" ] containsObject: [[src substringToIndex: c.location] lowercaseString]])
    return [NSString stringWithFormat: @"<image src=\"%@\">: an https address, or a file", src];
  if (a[@"placeholder"] && path == nil && c.location == NSNotFound)
    return @"<image placeholder=>: only with bind-src= or an https src=; a file is there at once";
  return nil;
}

NSString *TRPopoverProblem(TRMarkupElement *e, TRMarkupDocument *doc)
{
  NSDictionary *a = e.attributes;
  if (a[@"keyboard"] == nil) return nil;
  if (![@[ @"yes", @"no" ] containsObject: a[@"keyboard"]]) return [NSString stringWithFormat: @"<popover keyboard=\"%@\">: yes or no", a[@"keyboard"]];
  if (![a[@"keyboard"] isEqualToString: @"yes"]) return nil;
  for (NSString *k in @[ @"action", @"selected-style", @"kind" ])
    if (a[k]) return [NSString stringWithFormat: @"<popover keyboard=\"yes\"> has controls, not rows to pick: %@= does nothing on it. Put action= on them", k];
  if (a[@"id"])
    for (TRMarkupElement *x in [doc allElements])
      if ([x.attributes[@"hover-popover"] isEqualToString: a[@"id"]])
        return @"a hover-popover= can't have keyboard=\"yes\": the pointer passing over would take the keyboard";
  return nil;
}

NSString *TRDatePickerProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *show = a[@"show"];
  if (show && ![@[ @"date", @"time", @"date-time" ] containsObject: show])
    return [NSString stringWithFormat: @"<date-picker show=\"%@\">: date, time or date-time", show];
  NSString *calendar = a[@"calendar"];
  if (calendar && ![@[ @"popover", @"inline" ] containsObject: calendar])
    return [NSString stringWithFormat: @"<date-picker calendar=\"%@\">: popover or inline", calendar];
  if (calendar && [show isEqualToString: @"time"])
    return @"<date-picker calendar=>: a calendar picks a day, and show=\"time\" has none";
  for (NSString *k in @[ @"min", @"max" ])
    if (a[k] && TRDateFromMarkup(a[k]) == nil)
      return [NSString stringWithFormat: @"<date-picker %@=\"%@\">: a date as 2026-08-06, or 2026-08-06 09:30", k, a[k]];
  if (a[@"min"] && a[@"max"] && [TRDateFromMarkup(a[@"min"]) compare: TRDateFromMarkup(a[@"max"])] == NSOrderedDescending)
    return @"<date-picker>: min= is after max=";
  return nil;
}

NSString *TRVirtualProblem(TRMarkupElement *e)
{
  NSString *layout = e.attributes[@"layout"], *axis = e.attributes[@"axis"];
  if (layout && ![@[ @"list", @"grid" ] containsObject: layout]) return [NSString stringWithFormat: @"<virtual layout=\"%@\">: use list or grid", layout];
  if (axis && ![@[ @"vertical", @"horizontal" ] containsObject: axis])
    return [NSString stringWithFormat: @"<virtual axis=\"%@\">: use vertical or horizontal", axis];
  if ([axis isEqualToString: @"horizontal"] && [layout isEqualToString: @"grid"]) return @"<virtual axis=\"horizontal\"> is a list: a grid only runs down";
  return nil;
}

BOOL TRVisibleMargin(NSString *text, double *margin)
{
  NSString *t = [text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([t hasSuffix: @"px"]) t = [t substringToIndex: [t length] - 2];
  NSScanner *sc = [NSScanner scannerWithString: t];
  double d = 0;
  if ([t length] == 0 || ![sc scanDouble: &d] || ![sc isAtEnd] || !(d >= 0 && d < 1e6)) return NO;
  *margin = d;
  return YES;
}

NSString *TRSightProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  double m = 0;
  if (a[@"visible-margin"] && a[@"visible-action"] == nil) return @"visible-margin= says how near visible-action= counts: there is none here";
  if (a[@"visible-margin"] && !TRVisibleMargin(a[@"visible-margin"], &m))
    return [NSString stringWithFormat: @"visible-margin=\"%@\": use a length from 0 up, such as 200px", a[@"visible-margin"]];
  NSString *p = a[@"bind-scroll"];
  if (p == nil) return nil;
  if (![e.name isEqualToString: @"scroll"] && ![e.name isEqualToString: @"virtual"])
    return [NSString stringWithFormat: @"<%@> has no bind-scroll=: put it on a <scroll> or a <virtual>", e.name];
  if ([p hasPrefix: @"!"] || !TRIsBindingPath(p)) return [NSString stringWithFormat: @"bind-scroll=\"%@\": use a key path", p];
  return nil;
}

NSString *TRSizeWindowProblem(TRMarkupElement *e)
{
  NSString *v = e.attributes[@"size-window"];
  if (v == nil) return nil;
  if (e.parent != nil) return @"size-window= goes on the document's root element";
  if (![v isEqualToString: @"height"]) return [NSString stringWithFormat: @"size-window=\"%@\": use \"height\"", v];
  return nil;
}

TRMarkupElement *TRFirstListRow(TRMarkupElement *e)
{
  if ([e.name isEqualToString: @"list-row"]) return e;
  for (TRMarkupElement *c in e.children) { TRMarkupElement *r = TRFirstListRow(c); if (r) return r; }
  return nil;
}
BOOL TRHoldsListRow(TRMarkupElement *e) { return TRFirstListRow(e) != nil; }

BOOL TRSelecting(TRMarkupElement *e)
{
  NSString *s = e.attributes[@"selection"];
  return [s length] && ![s isEqualToString: @"none"] && ([e.name isEqualToString: @"virtual"] || [e.name isEqualToString: @"row-list"]);
}

BOOL TRInSelectingList(TRMarkupElement *row)
{
  for (TRMarkupElement *p = row.parent; p != nil; p = p.parent) if (TRSelecting(p)) return YES;
  return NO;
}

/* A row written out in a <row-list>, or in an <each> there, that nothing
   names. */
static NSString *TRUnnamedRow(TRMarkupElement *e, BOOL keyed)
{
  for (TRMarkupElement *c in e.children)
    {
      if (TRSelecting(c) || [c.name isEqualToString: @"virtual"] || [c.name isEqualToString: @"table"]) continue;
      if ([c.name isEqualToString: @"list-row"])
        {
          if (keyed || c.attributes[@"arg"] || c.attributes[@"data-key"]) continue;
          return @"selection= names rows by key: give the <each> key=, or a <list-row> written out arg= or data-key=";
        }
      NSString *why = TRUnnamedRow(c, keyed || ([c.name isEqualToString: @"each"] && c.attributes[@"key"] != nil));
      if (why) return why;
    }
  return nil;
}

NSString *TRSelectionProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *s = a[@"selection"], *n = e.name;
  BOOL sends = [a[@"selection-action"] length] > 0;   /* a role's props not set are empty */
  if ([s length] == 0 && !sends) return nil;
  if (![n isEqualToString: @"virtual"] && ![n isEqualToString: @"row-list"]) return nil;   /* <table>'s own; else no attribute at all */
  if ([s length] && ![@[ @"none", @"single", @"multiple" ] containsObject: s])
    return [NSString stringWithFormat: @"<%@ selection=\"%@\">: none, single or multiple", n, s];
  if (sends && !TRSelecting(e)) return @"selection-action= needs selection=\"single\" or \"multiple\"";
  if (!TRSelecting(e)) return nil;
  if ([n isEqualToString: @"row-list"]) return TRUnnamedRow(e, NO);
  if (!TRHoldsListRow(e)) return @"selection= selects <list-row>s: write one in a <template> (one inside a component doesn't count)";
  if (a[@"items"] && a[@"key"] == nil) return @"selection= names rows by key: give the <virtual> key=";
  return nil;
}

NSString *TRTextSelectionProblem(TRMarkupElement *e)
{
  NSString *s = e.attributes[@"text-selection"], *n = e.name;
  if ([s length] && ![@[ @"yes", @"no" ] containsObject: s]) return [NSString stringWithFormat: @"<%@ text-selection=\"%@\">: yes or no", n, s];
  BOOL yes = [s isEqualToString: @"yes"];
  if (yes && ![@[ @"column", @"row", @"box", @"virtual" ] containsObject: n])
    return [NSString stringWithFormat: @"<%@> can't have text-selection=\"yes\": put it on the <column>, <row> or <box> round the text, or on a <virtual>", n];
  if (yes && e.attributes[@"selection"])
    return [NSString stringWithFormat: @"<%@>: text-selection= or selection=, not both: Select All and Shift with the arrows can't be for the text and for the rows", n];
  if (yes && [e.attributes[@"axis"] isEqualToString: @"horizontal"])
    return [NSString stringWithFormat: @"<%@ axis=\"horizontal\"> can't have text-selection=\"yes\"", n];
  if ([e.attributes[@"copy-action"] length] && !yes) return @"copy-action= needs text-selection=\"yes\" on the same element";
  return nil;
}

static BOOL TRHasSelectableText(TRMarkupElement *e)
{
  if ([e.attributes[@"text-selection"] isEqualToString: @"no"]) return NO;
  if ([@[ @"label", @"text", @"rich-text" ] containsObject: e.name]) return YES;
  for (TRMarkupElement *c in e.children) if (TRHasSelectableText(c)) return YES;
  return NO;
}

NSString *TRTextSelectionWarning(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *drag = a[@"drag-action"] ? @"drag-action" : a[@"draggable"] ? @"draggable"
    : a[@"reorder-action"] && [@[ @"each", @"virtual" ] containsObject: e.name] ? @"reorder-action" : nil;
  if (drag == nil || !TRHasSelectableText(e)) return nil;
  for (TRMarkupElement *p = e; p != nil; p = p.parent)
    {
      NSString *s = p.attributes[@"text-selection"];
      if ([s isEqualToString: @"no"]) return nil;
      if ([s isEqualToString: @"yes"])
        return [NSString stringWithFormat: @"<%@ %@=>: a press on its text drags it, so the text can't be selected from there. "
                                           @"Give it text-selection=\"no\", or a handle of its own to drag by", e.name, drag];
    }
  return nil;
}

NSString *TRDragProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *n = e.name;
  if (a[@"reorder-action"] && ![@[ @"each", @"virtual", @"table", @"outline" ] containsObject: n])
    return [NSString stringWithFormat: @"reorder-action= is for <each>, <virtual>, <table> and <outline>, not <%@>", n];
  if (a[@"reorder-action"] && [n isEqualToString: @"table"])
    {
      BOOL sorts = a[@"sort"] != nil || a[@"sorts"] != nil;
      for (TRMarkupElement *c in e.children) if (c.attributes[@"sort-key"]) sorts = YES;
      if (sorts) return @"<table>: sorting (sort-key=, sort=, sorts=) or reorder-action=, not both: a sorted row has no place of its own";
      if ([a[@"key"] length] == 0) return @"reorder-action= names rows by key: give the <table> key=";
    }
  if (a[@"reorder-action"] && [n isEqualToString: @"virtual"] && a[@"items"] && a[@"key"] == nil)
    return @"reorder-action= names rows by key: give the <virtual> key=";
  if ([n isEqualToString: @"virtual"] && a[@"key"] && (!TRIsBindingPath(a[@"key"]) || [a[@"key"] hasPrefix: @"!"]))
    return [NSString stringWithFormat: @"key=\"%@\" isn't a key path", a[@"key"]];
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSString *type = a[@"draggable"];
  if (type && ([type length] == 0 || [type rangeOfCharacterFromSet: space].location != NSNotFound))
    return [NSString stringWithFormat: @"draggable=\"%@\": one word for the kind of thing it is, which a drop-types= names", type];
  if (a[@"drop-types"] && a[@"drop-action"] == nil) return @"drop-types= needs drop-action=";
  if (a[@"drop-types"] && [[a[@"drop-types"] stringByTrimmingCharactersInSet: space] length] == 0)
    return @"drop-types= is empty: leave it out to take every kind";
  return nil;
}

NSString *TRFoldProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  NSString *p = a[@"bind-expanded"];
  if (p == nil) return nil;
  if ([p hasPrefix: @"!"] || !TRIsBindingPath(p))
    return [NSString stringWithFormat: @"<%@ bind-expanded=\"%@\">: use a key path", e.name, p];
  if ([e.name isEqualToString: @"row-list"] && a[@"foldable"] == nil && a[@"folded"] == nil)
    return @"<row-list bind-expanded=>: it needs foldable=\"yes\"";
  if (a[@"autosave"])
    return [NSString stringWithFormat: @"<%@>: bind-expanded= or autosave=, not both: each keeps what's open", e.name];
  return nil;
}

/* The labels that edit in place in a cell, as it's written. */
static NSUInteger TRInPlaceLabels(TRMarkupElement *e)
{
  NSUInteger n = [e.attributes[@"editable"] isEqualToString: @"in-place"] ? 1 : 0;
  for (TRMarkupElement *c in e.children) n += TRInPlaceLabels(c);
  return n;
}

NSString *TRTableColumnProblem(TRMarkupElement *e)
{
  NSString *on = e.attributes[@"edit-on"], *open = e.attributes[@"open-action"];
  if (on == nil && open == nil) return nil;
  if ([e.parent.name isEqualToString: @"outline"])
    return [NSString stringWithFormat: @"%@= is for a <table>'s columns: in an <outline> a double click is the row's own action=", on ? @"edit-on" : @"open-action"];
  if (on && ![on isEqualToString: @"double-click"]) return [NSString stringWithFormat: @"edit-on=\"%@\": use double-click", on];
  if (on && open) return @"edit-on= or open-action=, not both: each is the column's double click";
  if (open) return [open length] ? nil : @"open-action= names an action";
  if (TRInPlaceLabels(e) != 1) return @"edit-on= edits the cell's label: give its <template> one <label editable=\"in-place\">";
  return nil;
}

NSString *TROutlineProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  TRMarkupElement *t = [e.children firstObject];
  if ([t.name isEqualToString: @"table-column"])
    {
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"table-column"])
            return [NSString stringWithFormat: @"<outline> holds <table-column>s or one <template>, not both: there's a <%@>", c.name];
          if (c.attributes[@"sort-key"] && a[@"reorder-action"])
            return @"<outline>: sort-key= or reorder-action=, not both: a sorted row has no place of its own";
        }
      if (a[@"autosave"] && [a[@"autosave"] length] == 0) return @"<outline autosave=>: give it a name";
    }
  else if ([e.children count] != 1 || ![t.name isEqualToString: @"template"] || [t.children count] != 1)
    return @"<outline> holds one <template> with one child (the row), or <table-column>s";
  if ([a[@"key"] length] == 0)
    return @"<outline> needs key=, the property that names an item: what's open and selected goes by it";
  if (a[@"selection-fallback"] && ![@[ @"none", @"parent" ] containsObject: a[@"selection-fallback"]])
    return [NSString stringWithFormat: @"<outline selection-fallback=\"%@\">: none (the default) or parent", a[@"selection-fallback"]];
  NSString *p = a[@"bind-expanded"];
  if (p && ([p hasPrefix: @"!"] || !TRIsBindingPath(p)))
    return [NSString stringWithFormat: @"<outline bind-expanded=\"%@\">: use a key path", p];
  return nil;
}

/* Why a label can't be: it's another view, with clicks of its own. */
static NSString *TRUnpressable(TRMarkupElement *e)
{
  if ([e.attributes[@"icon"] length]) return @"with an icon";
  if (e.attributes[@"editable"] && ![e.attributes[@"editable"] isEqualToString: @"no"]) return @"that's edited";
  return [e.children count] ? @"with formatted text" : nil;
}

BOOL TRPresses(TRMarkupElement *e)
{
  static NSArray *boxes, *all;
  if (boxes == nil)
    {
      boxes = @[ @"row", @"column", @"box" ];
      all = [boxes arrayByAddingObjectsFromArray: @[ @"label", @"text", @"image" ]];
    }
  if ((e.attributes[@"action"] || e.attributes[@"long-press-action"]) && [all containsObject: e.name])
    return [boxes containsObject: e.name] || TRUnpressable(e) == nil;
  if ([boxes containsObject: e.name]) for (TRMarkupElement *c in e.children) if ([c.name isEqualToString: @"swipe-actions"]) return YES;
  return NO;
}

static BOOL TRHasTitle(TRMarkupElement *b)
{
  return [b.attributes[@"title"] length] || [b.attributes[@"a11y-label"] length] || b.attributes[@"bind"] != nil
    || [[[b text] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length];
}

NSString *TRPressProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  BOOL box = [@[ @"row", @"column", @"box" ] containsObject: e.name];
  if (a[@"open-action"] && ![@[ @"list-row", @"table-column" ] containsObject: e.name])
    return [NSString stringWithFormat: @"open-action= is for <list-row> and <table-column>, not <%@>", e.name];
  if (a[@"open-action"] && [a[@"open-action"] length] == 0) return @"open-action= names an action";
  if (a[@"long-press-title"] && a[@"long-press-action"] == nil) return @"long-press-title= names long-press-action=, which isn't here";
  if (a[@"long-press-action"])
    {
      if (!box && ![@[ @"label", @"text", @"image" ] containsObject: e.name])
        return [NSString stringWithFormat: @"long-press-action= is for <row>, <column>, <box>, <label>, <text> and <image>, not <%@>", e.name];
      if ([[a[@"long-press-title"] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
        return @"long-press-action= needs long-press-title=, its name in the context menu (\"Rename\")";
    }
  if (box && a[@"pan-action"] && TRPresses(e))
    return @"pan-action= takes the drags and clicks: put action=, long-press-action= or <swipe-actions> on another element";
  /* A label edited in place has an action= of its own, for the edit. */
  NSString *un = [@[ @"label", @"text" ] containsObject: e.name] ? TRUnpressable(e) : nil;
  if (un && (a[@"long-press-action"] || (a[@"action"] && a[@"editable"] == nil)))
    return [NSString stringWithFormat: @"a <%@> %@ can't be pressed: put the action on a <box> around it", e.name, un];
  if ([e.name isEqualToString: @"swipe-actions"])
    {
      if (![@[ @"row", @"column", @"box" ] containsObject: e.parent.name ?: @""]) return @"<swipe-actions> goes directly in a <row>, <column> or <box>";
      NSString *edge = a[@"edge"] ?: @"trailing";
      if (![@[ @"leading", @"trailing" ] containsObject: edge]) return [NSString stringWithFormat: @"<swipe-actions edge=\"%@\">: leading or trailing", edge];
      for (TRMarkupElement *c in e.parent.children)
        if (c != e && [c.name isEqualToString: @"swipe-actions"] && [(c.attributes[@"edge"] ?: @"trailing") isEqualToString: edge])
          return [NSString stringWithFormat: @"two <swipe-actions> on the %@ edge", edge];
      if ([e.children count] == 0) return @"<swipe-actions> is empty: give it <button>s";
      for (TRMarkupElement *b in e.children)
        {
          if (![b.name isEqualToString: @"button"] || [b.attributes[@"kind"] isEqualToString: @"menu"])
            return [NSString stringWithFormat: @"<swipe-actions> holds plain <button>s, not <%@%@>", b.name, [b.attributes[@"kind"] isEqualToString: @"menu"] ? @" kind=\"menu\"" : @""];
          if (b.attributes[@"action"] == nil) return @"a <button> in <swipe-actions> needs action=";
          if (!TRHasTitle(b)) return @"a <button> in <swipe-actions> needs a title or an a11y-label=: the context menu shows it";
        }
    }
  return nil;
}

NSString *TRNavProblem(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  if ([e.name isEqualToString: @"nav-page"])
    {
      if (![e.parent.name isEqualToString: @"nav-stack"]) return @"<nav-page> belongs in a <nav-stack>";
      if ([a[@"name"] length] == 0) return @"<nav-page> needs name=, which the path shows it by";
      if (a[@"title"] && a[@"bind-title"]) return @"<nav-page>: use title= or bind-title=, not both";
      if (a[@"bind-title"] && !TRIsBindingPath(a[@"bind-title"]))
        return [NSString stringWithFormat: @"<nav-page bind-title=\"%@\">: use a key path", a[@"bind-title"]];
      return nil;
    }
  NSMutableSet *names = [NSMutableSet set];
  for (TRMarkupElement *p in e.children)
    {
      if (![p.name isEqualToString: @"nav-page"]) return [NSString stringWithFormat: @"<nav-stack> holds <nav-page>s, not <%@>", p.name];
      NSString *name = p.attributes[@"name"];
      if (name && [names containsObject: name]) return [NSString stringWithFormat: @"<nav-stack>: two pages with the name \"%@\"", name];
      if (name) [names addObject: name];
    }
  if ([e.children count] == 0) return @"<nav-stack> needs a <nav-page>: the first is the one it starts with";
  NSString *p = a[@"bind-path"];
  if (p && ([p hasPrefix: @"!"] || !TRIsBindingPath(p)))
    return [NSString stringWithFormat: @"<nav-stack bind-path=\"%@\">: use a key path", p];
  if (a[@"bar"] && ![@[ @"yes", @"no" ] containsObject: [a[@"bar"] lowercaseString]])
    return [NSString stringWithFormat: @"<nav-stack bar=\"%@\">: use yes or no", a[@"bar"]];
  return nil;
}

/* --name: letters, digits, '-' and '_'. */
static BOOL TRIsPropertyName(NSString *s) { return [s length] > 2 && [s hasPrefix: @"--"] && TRIsClassName(s); }

/* Split at each ; that isn't in quoted text. */
static NSArray *TRBindingListPieces(NSString *text)
{
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger from = 0, n = [text length];
  unichar quote = 0;
  for (NSUInteger i = 0; i < n; i++)
    {
      unichar c = [text characterAtIndex: i];
      if (quote) { if (c == quote) quote = 0; }
      else if (c == '\'' || c == '"') quote = c;
      else if (c == ';')
        {
          [out addObject: [text substringWithRange: NSMakeRange(from, i - from)]];
          from = i + 1;
        }
    }
  [out addObject: [text substringFromIndex: from]];
  return out;
}

NSArray<NSArray *> *TRParseBindingList(NSString *text, TRBindingNames names, NSString **why)
{
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSMutableArray *out = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  for (NSString *raw in TRBindingListPieces(text))
    {
      NSString *piece = [raw stringByTrimmingCharactersInSet: ws];
      if ([piece length] == 0) continue;
      NSRange colon = [piece rangeOfString: @":"];
      NSString *name = colon.location == NSNotFound ? piece
        : [[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: ws];
      NSString *path = colon.location == NSNotFound ? @""
        : [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: ws];
      NSString *bad = nil;
      id test = nil;
      if (names != TRBindingNamesProperties && [path length] && ![path isEqualToString: @"!"])
        {
          test = TRParseTest(path, &bad);
          if (bad) bad = [NSString stringWithFormat: @"\"%@\": %@ (separate entries with ;)", path, bad];
        }
      BOOL condition = test != nil && ![test isKindOfClass: [NSString class]];
      BOOL negate = !condition && [path hasPrefix: @"!"];
      if (negate) path = [[path substringFromIndex: 1] stringByTrimmingCharactersInSet: ws];
      if (bad)
        ;
      else if ([path length] == 0)
        bad = [NSString stringWithFormat: @"\"%@\" needs a key path (name: key.path; other: !key.path)", piece];
      else if (!condition && (!TRIsBindingPath(path) || [path hasPrefix: @"!"]))
        bad = [NSString stringWithFormat: @"\"%@\" isn't a key path (separate entries with ;)", path];
      else if (names == TRBindingNamesProperties && negate)
        bad = [NSString stringWithFormat: @"\"!%@\": it takes a value, not yes or no", path];
      else if (names == TRBindingNamesProperties && !TRIsPropertyName(name))
        bad = [NSString stringWithFormat: @"\"%@\" isn't a custom property (--name)", name];
      else if (names == TRBindingNamesStates && !TRIsStateName(name))
        bad = [NSString stringWithFormat: @"\"%@\" isn't a state name (lower-case letters, digits and -)", name];
      else if (names == TRBindingNamesStates && [TRReservedStates() containsObject: name])
        bad = [NSString stringWithFormat: @"Trellis sets the state \"%@\" itself; use another name", name];
      else if (names == TRBindingNamesClasses && !TRIsClassName(name))
        bad = [NSString stringWithFormat: @"\"%@\" isn't a class name", name];
      else if ([seen containsObject: name])
        bad = [NSString stringWithFormat: @"\"%@\" is there twice", name];
      if (bad) { if (why) *why = bad; return nil; }
      [seen addObject: name];
      [out addObject: @[ name, condition ? test : path, @(negate) ]];
    }
  if ([out count] == 0) { if (why) *why = @"empty (name: key.path; other: !key.path)"; return nil; }
  return out;
}

/* ---- CSS ---- */

/* One compound, "type#id.class:pseudo(...)", with no combinators. Adds its
   specificity to a (ids), b (classes and pseudo-classes) and c (types);
   *structural is set when it has a structural pseudo-class. nil if it
   uses anything else (attribute selectors, state pseudo-classes). */
static TRCompound *TRParseCompound(NSString *tok, NSUInteger *a, NSUInteger *b, NSUInteger *c, BOOL *structural)
{
  if ([tok length] == 0 || [tok rangeOfString: @"["].location != NSNotFound) return nil;
  TRCompound *cp = [TRCompound new];
  NSMutableArray *classes = [NSMutableArray array], *pseudos = [NSMutableArray array];
  NSScanner *sc = [NSScanner scannerWithString: tok];
  [sc setCharactersToBeSkipped: nil];
  NSCharacterSet *stop = [NSCharacterSet characterSetWithCharactersInString: @".#:("];
  NSString *part;
  if ([sc scanUpToCharactersFromSet: stop intoString: &part])
    {
      cp->type = part;
      if (![part isEqualToString: @"*"]) (*c)++;
    }
  while (![sc isAtEnd])
    {
      unichar k = [tok characterAtIndex: [sc scanLocation]];
      [sc setScanLocation: [sc scanLocation] + 1];
      if (k == '(' || ![sc scanUpToCharactersFromSet: stop intoString: &part]) return nil;
      if (k == '.') { [classes addObject: part]; (*b)++; continue; }
      if (k == '#') { cp->ident = part; (*a)++; continue; }
      /* k == ':' */
      NSString *arg = nil;
      if (![sc isAtEnd] && [tok characterAtIndex: [sc scanLocation]] == '(')
        {
          NSUInteger open = [sc scanLocation], depth = 0, i;
          for (i = open; i < [tok length]; i++)
            {
              unichar ch = [tok characterAtIndex: i];
              if (ch == '(') depth++;
              else if (ch == ')' && --depth == 0) break;
            }
          if (i >= [tok length]) return nil;
          arg = [tok substringWithRange: NSMakeRange(open + 1, i - open - 1)];
          [sc setScanLocation: i + 1];
        }
      NSString *name = [part lowercaseString];
      TRPseudo *p = [TRPseudo new];
      p->a = 0; p->b = 1;
      if (arg == nil)
        {
          if ([name isEqualToString: @"first-child"]) p->kind = TRPseudoNthChild;
          else if ([name isEqualToString: @"last-child"]) p->kind = TRPseudoNthLastChild;
          else if ([name isEqualToString: @"first-of-type"]) p->kind = TRPseudoNthOfType;
          else if ([name isEqualToString: @"last-of-type"]) p->kind = TRPseudoNthLastOfType;
          else if ([name isEqualToString: @"only-child"]) p->kind = TRPseudoOnlyChild;
          else if ([name isEqualToString: @"only-of-type"]) p->kind = TRPseudoOnlyOfType;
          else return nil;
          (*b)++;
        }
      else if ([name isEqualToString: @"not"])
        {
          /* :not(compound): its specificity is its argument's. */
          BOOL inner = NO;
          if ([arg rangeOfString: @"\x01"].location != NSNotFound) return nil;
          p->kind = TRPseudoNot;
          p->negated = TRParseCompound(arg, a, b, c, &inner);
          if (p->negated == nil) return nil;
          if (inner) *structural = YES;
        }
      else
        {
          if ([name isEqualToString: @"nth-child"]) p->kind = TRPseudoNthChild;
          else if ([name isEqualToString: @"nth-last-child"]) p->kind = TRPseudoNthLastChild;
          else if ([name isEqualToString: @"nth-of-type"]) p->kind = TRPseudoNthOfType;
          else if ([name isEqualToString: @"nth-last-of-type"]) p->kind = TRPseudoNthLastOfType;
          else return nil;
          if (!TRParseNth(arg, &p->a, &p->b)) return nil;
          (*b)++;
        }
      if (p->kind != TRPseudoNot) *structural = YES;
      [pseudos addObject: p];
    }
  cp->classes = classes;
  cp->pseudos = pseudos;
  return cp;
}

- (NSArray *)parseSelector:(NSString *)sel at:(NSUInteger)pos specificity:(NSUInteger *)spec
{
  return [self parseSelector: sel at: pos specificity: spec structural: NULL];
}

- (NSArray *)parseSelector:(NSString *)sel at:(NSUInteger)pos specificity:(NSUInteger *)spec
                structural:(BOOL *)structuralOut
{
  NSMutableArray *out = [NSMutableArray array];
  /* Spaces inside parentheses aren't combinators: they become U+0001,
     which an+b ignores (":nth-child(2n + 1)") and :not() refuses (it
     takes one compound, so ":not(.a .b)" is an error, not ".a.b"). */
  NSMutableString *s = [NSMutableString string];
  NSInteger depth = 0;
  for (NSUInteger i = 0; i < [sel length]; i++)
    {
      unichar ch = [sel characterAtIndex: i];
      if (ch == '(') depth++;
      else if (ch == ')') depth--;
      if (depth > 0 && (ch == ' ' || ch == '\t' || ch == '\n')) { [s appendString: @"\x01"]; continue; }
      if (depth == 0 && ch == '>') { [s appendString: @" > "]; continue; }
      [s appendFormat: @"%C", ch];
    }
  if (depth != 0) return nil;
  BOOL nextIsChild = NO, structural = NO;
  NSUInteger a = 0, b = 0, c = 0;
  for (NSString *tok in [s componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]])
    {
      if ([tok length] == 0) continue;
      if ([tok isEqualToString: @">"]) { nextIsChild = YES; continue; }
      TRCompound *cp = TRParseCompound(tok, &a, &b, &c, &structural);
      if (cp == nil) return nil;
      cp->child = nextIsChild;
      nextIsChild = NO;
      [out addObject: cp];
    }
  if ([out count] == 0 || nextIsChild || ((TRCompound *)out[0])->child) return nil;
  *spec = a * 10000 + b * 100 + c;
  if (structuralOut) *structuralOut = structural;
  return out;
}

/* A large stylesheet parsed once, its rules shared: every component
   instance's document carries its library's whole <style> (a role pack's
   is ~12 KB), and parsing it again for each instance was most of a pack
   screen's load time (fun-themes' allocation trace). Rules are read-only
   once made; each document gets its own copies with its own order and
   line numbers. */
static TRRecentCache *gTRParsedCSS;   /* text -> @[ its rules, and with any, its @keyframes, where it was ] */

/* The last @keyframes of a name counts. */
- (void)tr_addKeyframes:(NSDictionary *)frames
{
  if ([frames count] == 0) return;
  if (_keyframes == nil) _keyframes = [NSMutableDictionary dictionary];
  [_keyframes addEntriesFromDictionary: frames];
}

/* @keyframes name { from { ... } 40%, 60% { ... } to { ... } } (0.16). */
- (BOOL)tr_parseKeyframes:(NSString *)name body:(NSString *)body offset:(NSUInteger)offset at:(NSUInteger)at
{
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  if ([TRAnimationNames(@{ @"animation-name": name }) count] != 1 || !TRAnimationValueIsValid(@"animation-name", name))
    return [self failAt: at message: @"@keyframes needs a name, not '%@'", name];
  NSMutableArray *steps = [NSMutableArray array];
  NSUInteger i = 0, n = [body length];
  while (i < n)
    {
      while (i < n && [ws characterIsMember: [body characterAtIndex: i]]) i++;
      if (i + 1 < n && [body characterAtIndex: i] == '/' && [body characterAtIndex: i + 1] == '*')
        {
          NSRange e = [body rangeOfString: @"*/" options: 0 range: NSMakeRange(i + 2, n - i - 2)];
          if (e.location == NSNotFound) return [self failAt: offset + i message: @"unterminated CSS comment"];
          i = NSMaxRange(e);
          continue;
        }
      if (i >= n) break;
      NSRange open = [body rangeOfString: @"{" options: 0 range: NSMakeRange(i, n - i)];
      NSRange close = open.location == NSNotFound ? open : [body rangeOfString: @"}" options: 0 range: NSMakeRange(open.location, n - open.location)];
      if (close.location == NSNotFound) return [self failAt: offset + i message: @"in @keyframes %@: expected '{ ... }'", name];
      NSString *decls = [[body substringWithRange: NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))] stringByTrimmingCharactersInSet: ws];
      NSMutableArray *plain = [NSMutableArray array];
      for (NSArray *pair in TRSplitDeclarations(decls))
        if (!([pair count] > 1 && [pair[1] rangeOfString: @"var("].location != NSNotFound)) [plain addObject: pair];
      NSError *err = nil;
      if ([TRStyle styleWithDeclarations: TRJoinDeclarations(plain) error: &err] == nil)
        return [self failAt: offset + i message: @"in @keyframes %@: %@", name, [err localizedDescription]];
      for (NSString *piece in [[body substringWithRange: NSMakeRange(i, open.location - i)] componentsSeparatedByString: @","])
        {
          NSString *k = [[piece stringByTrimmingCharactersInSet: ws] lowercaseString];
          NSScanner *sc = [NSScanner scannerWithString: k];
          double d = 0;
          if ([k isEqualToString: @"from"]) d = 0;
          else if ([k isEqualToString: @"to"]) d = 100;
          else if (![sc scanDouble: &d] || ![sc scanString: @"%" intoString: NULL] || ![sc isAtEnd] || d < 0 || d > 100)
            return [self failAt: offset + i message: @"in @keyframes %@: '%@' isn't from, to or a percentage from 0%% to 100%%", name, k];
          [steps addObject: @[ @(d / 100), decls ]];
        }
      i = NSMaxRange(close);
    }
  if ([steps count] == 0) return [self failAt: at message: @"@keyframes %@ is empty", name];
  NSUInteger l, cc;
  [self lineCol: at line: &l col: &cc];
  [self tr_addKeyframes: @{ name: @[ TRKeyframesText(name, steps), @(at), @(l) ] }];
  return YES;
}

/* A rule that names animations carries their frames along: the box that
   runs them knows no stylesheet. */
- (NSString *)tr_withKeyframes:(NSString *)decls vars:(NSDictionary *)vars
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  for (NSArray *p in TRSplitDeclarations(decls)) if ([p count] > 1) d[[p[0] lowercaseString]] = p[1];
  NSMutableArray *texts = [NSMutableArray array];
  for (NSString *n in TRAnimationNames(d)) if (_keyframes[n]) [texts addObject: _keyframes[n][0]];
  if ([texts count] == 0) return decls;
  NSString *t = TRKeyframesJoin(texts);
  if ([t rangeOfString: @"var("].location != NSNotFound) t = TRSubstituteVars(t, vars, 0, NULL) ?: t;
  return [decls stringByAppendingFormat: @"; %@: %@", TRKeyframesProperty, t];
}

- (BOOL)parseCSS:(NSString *)css offset:(NSUInteger)offset condition:(NSString *)cond
{
  if (cond != nil || [css length] < 2048) return [self tr_parseCSS: css offset: offset condition: cond];
  NSArray *kept;
  NSArray<TRRule *> *shared;
  @synchronized ([TRMarkupDocument class])
    {
      if (gTRParsedCSS == nil) { gTRParsedCSS = [[TRRecentCache alloc] initWithLimit: 64]; }
      kept = [gTRParsedCSS objectForKey: css];
      shared = kept[0];
    }
  if (shared == nil)
    {
      NSUInteger before = [_rules count];
      NSMutableDictionary *framesBefore = _keyframes;
      _keyframes = nil;
      if (![self tr_parseCSS: css offset: offset condition: nil]) return NO;
      NSMutableDictionary *frames = _keyframes;
      _keyframes = framesBefore;
      [self tr_addKeyframes: frames];
      NSMutableArray *protos = [NSMutableArray array];
      for (NSUInteger k = before; k < [_rules count]; k++)
        {
          TRRule *r = _rules[k], *p = [TRRule new];
          p->compounds = r->compounds; p->declarations = r->declarations; p->condition = r->condition;
          p->specificity = r->specificity; p->structural = r->structural; p->defaults = r->defaults;
          p->pos = r->pos - offset;   /* relative to the stylesheet */
          [protos addObject: p];
        }
      @synchronized ([TRMarkupDocument class]) { [gTRParsedCSS setObject: frames ? @[ protos, frames, @(offset) ] : @[ protos ] forKey: [css copy]]; }
      return YES;
    }
  if ([kept count] > 1)
    {
      NSMutableDictionary *mine = [NSMutableDictionary dictionary];
      for (NSString *k in kept[1])
        {
          NSUInteger l, cc;
          [self lineCol: offset + [kept[1][k][1] unsignedIntegerValue] - [kept[2] unsignedIntegerValue] line: &l col: &cc];
          mine[k] = @[ kept[1][k][0], kept[1][k][1], @(l) ];
        }
      [self tr_addKeyframes: mine];
    }
  for (TRRule *p in shared)
    {
      TRRule *r = [TRRule new];
      r->compounds = p->compounds; r->declarations = p->declarations; r->condition = p->condition;
      r->specificity = p->specificity; r->structural = p->structural; r->defaults = p->defaults;
      r->order = [_rules count];
      r->pos = offset + p->pos;
      NSUInteger l, cc;
      [self lineCol: r->pos line: &l col: &cc];
      r->line = l;
      [_rules addObject: r];
    }
  return YES;
}

- (BOOL)tr_parseCSS:(NSString *)css offset:(NSUInteger)offset condition:(NSString *)cond
{
  NSUInteger i = 0, n = [css length];
  while (i < n)
    {
      /* skip whitespace and comments */
      while (i < n && [[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [css characterAtIndex: i]]) i++;
      if (i + 1 < n && [css characterAtIndex: i] == '/' && [css characterAtIndex: i + 1] == '*')
        {
          NSRange e = [css rangeOfString: @"*/" options: 0 range: NSMakeRange(i + 2, n - i - 2)];
          if (e.location == NSNotFound) return [self failAt: offset + i message: @"unterminated CSS comment"];
          i = NSMaxRange(e);
          continue;
        }
      if (i >= n) break;
      NSRange brace = [css rangeOfString: @"{" options: 0 range: NSMakeRange(i, n - i)];
      if (brace.location == NSNotFound)
        return [self failAt: offset + i message: @"expected '{' in CSS"];
      NSString *prelude = [[css substringWithRange: NSMakeRange(i, brace.location - i)]
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      /* find the matching close brace */
      NSUInteger depth = 0, j = brace.location;
      for (; j < n; j++)
        {
          unichar ch = [css characterAtIndex: j];
          if (ch == '{') depth++;
          else if (ch == '}' && --depth == 0) break;
        }
      if (j >= n) return [self failAt: offset + brace.location message: @"'{' is never closed"];
      NSString *body = [css substringWithRange: NSMakeRange(brace.location + 1, j - brace.location - 1)];
      NSUInteger bodyOffset = offset + brace.location + 1;

      if ([prelude hasPrefix: @"@container"])
        {
          if (cond != nil) return [self failAt: offset + i message: @"nested @container is not supported"];
          NSString *c = [[prelude substringFromIndex: 10]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          /* An optional container name before the condition is ignored. */
          NSRange paren = [c rangeOfString: @"("];
          if (paren.location != NSNotFound && paren.location > 0) c = [c substringFromIndex: paren.location];
          if (![self tr_parseCSS: body offset: bodyOffset condition: c]) return NO;
        }
      else if ([prelude hasPrefix: @"@zoom"])
        {
          /* @zoom (max-scale: 0.4) { ... } (0.14): the scale of the
             <canvas> the element is in. */
          if (cond != nil) return [self failAt: offset + i message: @"@zoom inside @container is not supported"];
          NSString *c = [[prelude substringFromIndex: 5]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([c rangeOfString: @"scale"].location == NSNotFound)
            return [self failAt: offset + i message: @"@zoom takes (min-scale: N) or (max-scale: N), not %@", c];
          if (![self tr_parseCSS: body offset: bodyOffset condition: c]) return NO;
        }
      else if ([prelude hasPrefix: @"@keyframes"])
        {
          if (cond != nil) return [self failAt: offset + i message: @"@keyframes must be at the top level of a stylesheet"];
          NSString *name = [[prelude substringFromIndex: 10] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if (![self tr_parseKeyframes: name body: body offset: bodyOffset at: offset + i]) return NO;
        }
      else if ([prelude isEqualToString: @"@starting-style"])
        {
          /* What a view starts from when it appears (0.16): a condition
             that never holds by itself. */
          if (cond && [cond rangeOfString: @"-tr-starting"].location != NSNotFound)
            return [self failAt: offset + i message: @"@starting-style inside @starting-style"];
          NSString *c = cond ? [cond stringByAppendingString: @" and (-tr-starting)"] : @"(-tr-starting)";
          if (![self tr_parseCSS: body offset: bodyOffset condition: c]) return NO;
        }
      else if ([prelude hasPrefix: @"@layer"]
               && ([prelude length] == 6 || [[NSCharacterSet whitespaceAndNewlineCharacterSet]
                                               characterIsMember: [prelude characterAtIndex: 6]]))
        {
          /* @layer defaults { ... } (0.14): the app's own look, below the
             active theme's pack. Its rules come after Trellis's element
             defaults and before the pack's kind= declarations, so a theme
             that styles a kind keeps it and these fill in the rest;
             ordinary rules still beat the pack. The one layer name. */
          NSString *name = [[prelude substringFromIndex: 6]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if (![name isEqualToString: @"defaults"])
            return [self failAt: offset + i message: @"only @layer defaults is supported (the app's look, below the theme's pack), not '%@'", prelude];
          if (cond != nil || _parseDefaults)
            return [self failAt: offset + i message: @"@layer defaults must be at the top level of a stylesheet"];
          _parseDefaults = YES;
          BOOL ok = [self tr_parseCSS: body offset: bodyOffset condition: nil];
          _parseDefaults = NO;
          if (!ok) return NO;
        }
      else if ([prelude hasPrefix: @"@"])
        return [self failAt: offset + i message: @"unsupported at-rule %@", prelude];
      else
        {
          NSString *decls = [body stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          NSError *err = nil;
          /* Custom properties, and values with var(), are checked per
             element once resolved (-validateStyles). */
          NSMutableArray *plain = [NSMutableArray array];
          for (NSArray *pair in TRSplitDeclarations(decls))
            if (!([pair count] > 1 && ([pair[0] hasPrefix: @"--"] || [pair[1] rangeOfString: @"var("].location != NSNotFound)))
              [plain addObject: pair];
          /* position: sticky depends on the element: -validateStyles. */
          if ([TRStyle styleWithDeclarations: TRWithoutSticky(TRJoinDeclarations(plain)) error: &err] == nil)
            return [self failAt: bodyOffset message: @"in rule '%@': %@", prelude, [err localizedDescription]];
          for (NSString *selTextIn in [prelude componentsSeparatedByString: @","])
            {
              NSUInteger spec = 0;
              BOOL structural = NO;
              /* :hover / :active on the selector's last compound (0.14): a
                 "(-tr-state: hover|pressed)" condition on the element, which
                 the view layer sets from the pointer (a box tracks it);
                 :focus / :focus-within (0.18), from the keyboard. */
              NSString *selText = [selTextIn stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
              NSString *ruleCond = cond;
              for (NSArray *ps in @[ @[ @":hover", @"hover" ], @[ @":active", @"pressed" ],
                                       @[ @":focus", @"focus" ], @[ @":focus-within", @"focus-within" ] ])
                if ([selText hasSuffix: ps[0]])
                  {
                    selText = [selText substringToIndex: [selText length] - [ps[0] length]];
                    NSString *st = [NSString stringWithFormat: @"(-tr-state: %@)", ps[1]];
                    ruleCond = ruleCond ? [NSString stringWithFormat: @"%@ and %@", ruleCond, st] : st;
                    break;
                  }
              /* :state(name) there (0.15): a state bind-state= (or
                 -[TRNode setTrellisState:active:]) sets by name. */
              if (ruleCond == cond && [selText hasSuffix: @")"])
                {
                  NSRange sr = [selText rangeOfString: @":state(" options: NSBackwardsSearch];
                  if (sr.location != NSNotFound)
                    {
                      NSUInteger from = NSMaxRange(sr);
                      NSString *st = [[selText substringWithRange: NSMakeRange(from, [selText length] - 1 - from)]
                        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                      if (TRIsStateName(st))
                        {
                          selText = [selText substringToIndex: sr.location];
                          NSString *sc = [NSString stringWithFormat: @"(-tr-state: %@)", st];
                          ruleCond = ruleCond ? [NSString stringWithFormat: @"%@ and %@", ruleCond, sc] : sc;
                        }
                    }
                }
              if ([selText length] == 0 || [selText hasSuffix: @" "] || [selText hasSuffix: @">"]) selText = [selText stringByAppendingString: @"*"];
              NSArray *compounds = [self parseSelector: selText at: offset + i specificity: &spec
                                            structural: &structural];
              if (ruleCond != cond) spec += 100;   /* :hover, :active and :state() count as a class */
              if (compounds == nil)
                return [self failAt: offset + i message: @"unsupported selector '%@' (type, .class, #id, descendant, '>', "
                                     @"and the structural pseudo-classes :first-child, :last-child, :only-child, "
                                     @":nth-child(), :nth-last-child(), :first-of-type, :last-of-type, :only-of-type, "
                                     @":nth-of-type(), :nth-last-of-type(), :not(), and :hover / :active / :focus / :focus-within / :state(name) at the end only)",
                                     [selText stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
              TRRule *r = [TRRule new];
              r->structural = structural;
              r->compounds = compounds;
              r->declarations = decls;
              r->condition = ruleCond;
              r->defaults = _parseDefaults;
              r->specificity = spec;
              r->order = [_rules count];
              r->pos = offset + i;
              NSUInteger l, cc;
              [self lineCol: offset + i line: &l col: &cc];
              r->line = l;
              [_rules addObject: r];
            }
        }
      i = j + 1;
    }
  return YES;
}

/* Built-in element defaults (the "user agent stylesheet"). */
static NSString *TRElementDefaults(NSString *name)
{
  static NSDictionary *d;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    d = @{
      @"column": @"flex-direction: column",
      @"row": @"flex-direction: row; align-items: center",
      @"spacer": @"flex: 1",
      @"separator": @"align-self: stretch; flex: none; min-height: 1px; min-width: 1px",
      @"scroll": @"flex: 1; min-height: 0; min-width: 0",
      @"virtual": @"flex: 1; min-height: 0; min-width: 0",
      @"table": @"flex: 1; min-height: 0; min-width: 0",
      @"outline": @"flex: 1; min-height: 0; min-width: 0",
      @"nav-stack": @"flex: 1; min-height: 0; min-width: 0; flex-direction: column",
      @"nav-page": @"flex-direction: column; min-height: 0; min-width: 0; grid-area: 1 / 1",
      @"canvas": @"flex: 1; min-height: 0; min-width: 0",
      @"split": @"flex: 1; min-height: 0; min-width: 0; align-self: stretch",
      @"progress": @"min-height: 16px; min-width: 60px",
      /* Beside its row, just past the edge (TRPress.m). */
      @"swipe-actions": @"flex-direction: row; align-items: center; gap: 4px; padding: 0 4px; position: absolute; "
                        @"top: 0; bottom: 0; inset-inline-start: 100%",
      @"image": @"min-width: 16px; min-height: 16px",
    };
  });
  return d[name];
}

/* Conditional rules sort after unconditional ones (they are overlays
   applied after layout, on top of the base style); then @layer defaults
   before the rest; then specificity, then source order. */
static NSInteger TRCompareRules(id x, id y, void *ctx)
{
  TRRule *a = x, *b = y;
  if ((a->condition != nil) != (b->condition != nil)) return a->condition ? NSOrderedDescending : NSOrderedAscending;
  if (a->defaults != b->defaults) return a->defaults ? NSOrderedAscending : NSOrderedDescending;
  if (a->specificity != b->specificity) return a->specificity < b->specificity ? NSOrderedAscending : NSOrderedDescending;
  return a->order < b->order ? NSOrderedAscending : (a->order > b->order ? NSOrderedDescending : NSOrderedSame);
}

- (NSArray<TRMatchedDeclarations *> *)declarationsForElement:(TRMarkupElement *)e
{
  /* Copies of a component body with the same values in the attributes
     styles read match as one another (same tree) unless the body sits in
     another body's slot (its root's stand-in parent reaches outside): one
     copy's declarations serve them all, while the built-in tokens are
     the same. Kept on the parsed element, by the copies' style key. */
  TRMarkupElement *src = nil;
  NSDictionary *tokens = nil;
  if (_cascadeKey != nil && e->_source != nil && ![self tr_hasRegions])
    {
      TRMarkupElement *top = e;
      while (top->_parent != nil) top = top->_parent;
      if (top->_host == nil)
        {
          src = e->_source;
          tokens = [TRMarkupDocument builtinCustomProperties];
          if (src->_cascadeTokens != tokens) { src->_cascades = nil; src->_cascadeTokens = tokens; }
          NSArray *hit = src->_cascades[_cascadeKey];
          if (hit != nil) return hit;
        }
    }
  NSArray *out = [self tr_resolvedDeclarationsForElement: e];
  if (src != nil)
    {
      if (src->_cascades == nil) src->_cascades = [NSMutableDictionary dictionary];
      if ([src->_cascades count] < 64) src->_cascades[_cascadeKey] = [out copy];
    }
  return out;
}

- (NSArray<TRMatchedDeclarations *> *)tr_resolvedDeclarationsForElement:(TRMarkupElement *)e
{
  NSArray *all = [self tr_declarationsWithSticky: e];
  if (!TRIsListRow(e)) return all;
  /* The list does the sticking (TRVirtualBox), not the row's own style. */
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [all count]];
  for (__strong TRMatchedDeclarations *m in all)
    {
      if (TRSaysSticky(m->_declarations))
        {
          TRMatchedDeclarations *r = [TRMatchedDeclarations new];
          r->_declarations = TRWithoutSticky(m->_declarations);
          r->_condition = m->_condition;
          r->_line = m->_line;
          m = r;
        }
      [out addObject: m];
    }
  return out;
}

- (NSArray<TRMatchedDeclarations *> *)tr_declarationsWithSticky:(TRMarkupElement *)e
{
  NSArray *raw = [self rawDeclarationsForElement: e];
  NSDictionary *vars = nil;
  NSMutableArray *out = [NSMutableArray arrayWithCapacity: [raw count]];
  for (__strong TRMatchedDeclarations *m in raw)
    {
      NSString *d = m->_declarations;
      if ([d rangeOfString: @"--"].location != NSNotFound || [d rangeOfString: @"var("].location != NSNotFound)
        {
          if (vars == nil) vars = [self customPropertiesForElement: e];
          TRMatchedDeclarations *r = [TRMatchedDeclarations new];
          /* An undefined variable leaves var() in place: the style then
             reports it (and -validateStyles names the element). */
          r->_declarations = [self resolveDeclarations: d vars: vars missing: NULL] ?: d;
          r->_condition = m->_condition;
          r->_line = m->_line;
          m = r;
        }
      if (_keyframes != nil && [m->_declarations rangeOfString: @"animation"].location != NSNotFound)
        {
          if (vars == nil) vars = [self customPropertiesForElement: e];
          TRMatchedDeclarations *r = [TRMatchedDeclarations new];
          r->_declarations = [self tr_withKeyframes: m->_declarations vars: vars];
          r->_condition = m->_condition;
          r->_line = m->_line;
          m = r;
        }
      [out addObject: m];
    }
  return out;
}

- (void)indexRules
{
  _rulesById = [NSMutableDictionary dictionary];
  _rulesByClass = [NSMutableDictionary dictionary];
  _rulesByType = [NSMutableDictionary dictionary];
  _rulesAnywhere = [NSMutableArray array];
  for (TRRule *r in _rules)
    {
      TRCompound *c = [r->compounds lastObject];
      NSMutableDictionary *bucket = nil;
      NSString *key = nil;
      if (c->ident) { bucket = _rulesById; key = c->ident; }
      else if ([c->classes count]) { bucket = _rulesByClass; key = c->classes[0]; }
      else if (c->type && ![c->type isEqualToString: @"*"]) { bucket = _rulesByType; key = c->type; }
      if (bucket == nil) { [_rulesAnywhere addObject: r]; continue; }
      NSMutableArray *list = bucket[key];
      if (list == nil) bucket[key] = list = [NSMutableArray array];
      [list addObject: r];
    }
  _indexedRuleCount = [_rules count];
}

- (NSArray<TRMatchedDeclarations *> *)rawDeclarationsForElement:(TRMarkupElement *)e
{
  NSMutableArray *out = [NSMutableArray array];
  NSString *def = TRElementDefaults(e->_name);
  /* <progress spinner="yes">: a square loading ring (AppKit's spinning
     style; WinUITheme's ProgressRing), not a 60px bar. */
  if ([e->_name isEqualToString: @"progress"] && [[e->_attributes[@"spinner"] lowercaseString] isEqualToString: @"yes"])
    def = @"width: 32px; height: 32px; min-width: 16px; min-height: 16px";
  /* Its height is its own; one that runs down fills what's left. */
  if ([e->_name isEqualToString: @"virtual"] && [e->_attributes[@"axis"] isEqualToString: @"horizontal"])
    def = @"flex: none; min-height: 0; min-width: 0";
  if ([e->_name isEqualToString: @"swipe-actions"] && [e->_attributes[@"edge"] isEqualToString: @"leading"])
    def = [def stringByReplacingOccurrencesOfString: @"inset-inline-start" withString: @"inset-inline-end"];
  if (def)
    {
      TRMatchedDeclarations *m = [TRMatchedDeclarations new];
      m->_declarations = def;
      [out addObject: m];
    }
  if (_rulesAnywhere == nil || _indexedRuleCount != [_rules count]) [self indexRules];
  NSMutableArray *candidates = [NSMutableArray array];
  NSString *ident = e->_attributes[@"id"];
  if (ident) [candidates addObjectsFromArray: _rulesById[ident] ?: @[]];
  NSArray *classes = [e classes];
  for (NSUInteger i = 0; i < [classes count]; i++)
    if ([classes indexOfObject: classes[i]] == i)   /* "a a": the bucket once */
      [candidates addObjectsFromArray: _rulesByClass[classes[i]] ?: @[]];
  [candidates addObjectsFromArray: _rulesByType[e->_name] ?: @[]];
  [candidates addObjectsFromArray: _rulesAnywhere];
  NSMutableArray *matched = [NSMutableArray array];
  for (TRRule *r in candidates)
    if (TRMatchFrom(r->compounds, (NSInteger)[r->compounds count] - 1, e))
      [matched addObject: r];
  [matched sortUsingFunction: TRCompareRules context: NULL];
  /* @layer defaults (0.14): after the element defaults, before the
     pack's kind= declarations. Where the pack's kind hands the surface
     to the theme (-tr-theme-style), the theme draws it: the layer's
     background, border, radius and shadow are dropped for the element. */
  NSString *layerKind = e->_attributes[@"kind"];
  if ([e->_name isEqualToString: @"view-switcher"] && (layerKind == nil || [layerKind isEqualToString: @"view"]))
    layerKind = @"default";
  BOOL themeDrawn = NO, askedThemeDrawn = NO;
  for (TRRule *r in matched)
    if (r->defaults && r->condition == nil)
      {
        NSString *decls = r->declarations;
        if (layerKind != nil && gTRKindThemeDrawn != nil)
          {
            if (!askedThemeDrawn) { themeDrawn = gTRKindThemeDrawn(e->_name, layerKind); askedThemeDrawn = YES; }
            if (themeDrawn)
              {
                NSMutableArray *keep = [NSMutableArray array];
                for (NSArray *pair in TRSplitDeclarations(decls))
                  {
                    NSString *prop = [pair[0] lowercaseString];
                    if ([prop hasPrefix: @"background"] || [prop hasPrefix: @"border"] || [prop isEqualToString: @"box-shadow"])
                      continue;
                    [keep addObject: pair];
                  }
                decls = TRJoinDeclarations(keep);
                if ([decls length] == 0) continue;
              }
          }
        TRMatchedDeclarations *m = [TRMatchedDeclarations new];
        m->_declarations = decls;
        m->_line = r->line;
        m->_structural = r->structural;
        m->_defaultsLayer = YES;
        [out addObject: m];
      }
  NSString *kind = e->_attributes[@"kind"];
  /* A <view-switcher>'s kind says what it switches: view (the default:
     how the items are shown) is its pack's "default" kind (the macOS pack
     centres it at its own width, as AppKit sizes a segmented control);
     scope (which items) is the pack's "scope" kind, else "default". */
  BOOL switcher = [e->_name isEqualToString: @"view-switcher"];
  if (switcher && (kind == nil || [kind isEqualToString: @"view"])) kind = @"default";
  /* An <action-bar> takes its pack's "default" kind (0.14). */
  if ([e->_name isEqualToString: @"action-bar"])
    {
      if (kind == nil) kind = @"default";
      switcher = YES;
    }
  if (kind != nil && gTRKindProvider != nil)
    {
      NSString *kd = gTRKindProvider(e->_name, kind);
      if (switcher && [kd length] == 0 && ![kind isEqualToString: @"default"]) kd = gTRKindProvider(e->_name, @"default");
      if ([kd length])
        {
          TRMatchedDeclarations *m = [TRMatchedDeclarations new];
          m->_declarations = kd;
          /* line 0: Trellis's (the pack's), not the author's, like element defaults */
          [out addObject: m];
        }
    }
  /* Header-only kinds (0.14, cromatic-theme #13925): a search field or a
     view-switcher written directly in a <window-header> also takes the
     pack's header-field / header-view-switcher kind of the same name
     (search; default or scope, scope falling back to default). After the
     element's own kind, so it wins over it; before the author's rules and
     style=, which still win. A pack without one changes nothing. */
  TRMarkupElement *hp = e->_parent;
  if (gTRKindProvider != nil && hp != nil && [hp->_name isEqualToString: @"window-header"])
    {
      NSString *he = nil, *hk = nil;
      if ([e->_name isEqualToString: @"field"] && [e->_attributes[@"kind"] isEqualToString: @"search"])
        { he = @"header-field"; hk = @"search"; }
      else if ([e->_name isEqualToString: @"view-switcher"])
        { he = @"header-view-switcher"; hk = kind; }   /* default or scope (set above) */
      if (he != nil && hk != nil)
        {
          NSString *hd = gTRKindProvider(he, hk);
          if ([hd length] == 0 && [he isEqualToString: @"header-view-switcher"] && ![hk isEqualToString: @"default"])
            hd = gTRKindProvider(he, @"default");
          if ([hd length])
            {
              TRMatchedDeclarations *m = [TRMatchedDeclarations new];
              m->_declarations = hd;
              [out addObject: m];
            }
        }
    }
  /* dir="rtl" (HTML): direction for the element and, by inheritance, its
     content; style rules and inline styles still override it. */
  NSString *dirAttr = e->_attributes[@"dir"];
  if ([dirAttr isEqualToString: @"rtl"] || [dirAttr isEqualToString: @"ltr"])
    {
      TRMatchedDeclarations *m = [TRMatchedDeclarations new];
      m->_declarations = [@"direction: " stringByAppendingString: dirAttr];
      m->_line = e->_line;
      [out addObject: m];
    }
  for (TRRule *r in matched)
    {
      if (r->defaults && r->condition == nil) continue;   /* emitted before the kind */
      TRMatchedDeclarations *m = [TRMatchedDeclarations new];
      m->_declarations = r->declarations;
      m->_condition = r->condition;
      m->_line = r->line;
      m->_structural = r->structural;
      [out addObject: m];
    }
  NSString *inl = e->_attributes[@"style"];
  if (inl)
    {
      TRMatchedDeclarations *m = [TRMatchedDeclarations new];
      m->_declarations = inl;
      m->_line = e->_line;
      /* Inline styles go before conditional overlays, after base rules. */
      NSUInteger idx = [out count];
      for (NSUInteger k = 0; k < [out count]; k++)
        if (((TRMatchedDeclarations *)out[k])->_condition != nil) { idx = k; break; }
      [out insertObject: m atIndex: idx];
    }
  return out;
}

static void TRCollectElements(TRMarkupElement *e, NSMutableArray *out)
{
  [out addObject: e];
  for (TRMarkupElement *c in e->_children) TRCollectElements(c, out);
}

- (NSArray<TRMarkupElement *> *)allElements
{
  NSMutableArray *out = [NSMutableArray array];
  if (_root) TRCollectElements(_root, out);
  for (NSString *k in [[_templates allKeys] sortedArrayUsingSelector: @selector(compare:)])
    TRCollectElements(_templates[k], out);
  return out;
}

/* ---- Copies per use (TRMarkup+Internal.h) ---- */

static TRMarkupElement *TRCopyElement(TRMarkupElement *e, TRMarkupElement *parent, NSString *(^fn)(NSString *))
{
  TRMarkupElement *c = [TRMarkupElement new];
  c->_name = e->_name;
  c->_source = e;
  for (NSString *a in e->_attributeOrder) c->_attributes[a] = fn(e->_attributes[a]);
  [c->_attributeOrder setArray: e->_attributeOrder];
  c->_parent = parent;
  c->_line = e->_line;
  c->_column = e->_column;
  for (id x in e->_content)
    {
      if ([x isKindOfClass: [TRMarkupElement class]])
        {
          TRMarkupElement *k = TRCopyElement(x, c, fn);
          [c->_children addObject: k];
          [c->_content addObject: k];
        }
      else
        {
          NSString *t = fn(x);
          [c->_text appendString: t];
          [c->_content addObject: t];
        }
    }
  return c;
}

/* An element and its content as parsed: without the classes and live
   children its views have put on it since. */
static TRMarkupElement *TRElementAsWritten(TRMarkupElement *e, TRMarkupElement *parent)
{
  TRMarkupElement *c = [TRMarkupElement new];
  c->_name = e->_name;
  c->_source = e->_source;
  for (NSString *a in e->_attributeOrder)
    {
      NSString *v = e->_classSet && [a isEqualToString: @"class"] ? e->_classWritten : e->_attributes[a];
      if (v == nil) continue;
      c->_attributes[a] = v;
      [c->_attributeOrder addObject: a];
    }
  c->_parent = parent;
  c->_line = e->_line;
  c->_column = e->_column;
  [c->_text setString: e->_text];
  for (id x in e->_content)
    {
      id k = [x isKindOfClass: [TRMarkupElement class]] ? TRElementAsWritten(x, c) : x;
      if (k != x) [c->_children addObject: k];
      [c->_content addObject: k];
    }
  return c;
}

- (TRMarkupElement *)tr_copyForPage:(TRMarkupElement *)e
{
  TRMarkupElement *c = TRElementAsWritten(e, e->_parent);
  c->_standsFor = e;
  return c;
}
- (void)tr_forgetCopy:(TRMarkupElement *)copy
{
  NSMutableArray *all = [NSMutableArray array];
  TRCollectElements(copy, all);
  for (TRMarkupElement *e in all) [_boundProperties removeObjectForKey: e];
  [self tr_forgetCachedStyles];
}
- (TRMarkupDocument *)tr_loadedFrom { return _loadedFrom; }
- (TRMarkupDocument *)tr_documentForLoad
{
  if (!_loaded) { _loaded = YES; return self; }
  TRMarkupDocument *d = [self tr_copySharingRules];
  d->_cascadeKey = _cascadeKey;
  d->_loaded = YES;
  d->_loadedFrom = self;
  if (_root) d->_root = TRElementAsWritten(_root, nil);
  for (NSString *k in _templates) d->_templates[k] = TRElementAsWritten(_templates[k], nil);
  return d;
}

- (TRMarkupDocument *)tr_copySubstituting:(NSString *(^)(NSString *))fn validate:(BOOL)validate
                                 cascadeKey:(NSString *)cascadeKey error:(NSError **)error
{
  TRMarkupDocument *d = [self tr_copySharingRules];
  d->_cascadeKey = [cascadeKey copy];
  if (_root) d->_root = TRCopyElement(_root, nil, fn);
  for (NSString *k in _templates) d->_templates[k] = TRCopyElement(_templates[k], nil, fn);
  if (validate && ![d validateStyles])
    {
      if (error) *error = d->_error;
      return nil;
    }
  return d;
}

/* One with this one's rules and no elements yet. */
- (TRMarkupDocument *)tr_copySharingRules
{
  TRMarkupDocument *d = [[TRMarkupDocument alloc] init];
  d->_name = _name;
  d->_src = _src;
  d->_len = d->_pos = _len;
  d->_owner = _owner;
  d->_rules = _rules;
  d->_keyframes = _keyframes;
  @synchronized (self)
    {
      /* Index once here and share it: the copies only read it. */
      if (_rulesAnywhere == nil || _indexedRuleCount != [_rules count]) [self indexRules];
      d->_rulesById = _rulesById;
      d->_rulesByClass = _rulesByClass;
      d->_rulesByType = _rulesByType;
      d->_rulesAnywhere = _rulesAnywhere;
      d->_indexedRuleCount = _indexedRuleCount;
    }
  d->_templates = [NSMutableDictionary dictionary];
  return d;
}

@end

@implementation TRMarkupDocument (TRInternalClasses)
- (NSDictionary *)tr_keyframes { return _keyframes ?: @{}; }
- (NSArray<NSArray *> *)tr_customStatesUsed
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRRule *r in _rules)
    {
      NSRange k = r->condition ? [r->condition rangeOfString: @"(-tr-state: "] : NSMakeRange(NSNotFound, 0);
      if (k.location == NSNotFound) continue;
      NSString *rest = [r->condition substringFromIndex: NSMaxRange(k)];
      NSRange close = [rest rangeOfString: @")"];
      if (close.location == NSNotFound) continue;
      NSString *st = [rest substringToIndex: close.location];
      if (![TRReservedStates() containsObject: st]) [out addObject: @[ st, @(r->line) ]];
    }
  return out;
}

- (NSDictionary *)tr_boundPropertiesForElement:(TRMarkupElement *)e { return [_boundProperties objectForKey: e]; }

- (void)tr_setBoundProperties:(NSDictionary *)values forElement:(TRMarkupElement *)e
{
  NSDictionary *was = [_boundProperties objectForKey: e];
  if ([values count] ? [was isEqual: values] : was == nil) return;
  if (_boundProperties == nil) _boundProperties = [NSMapTable strongToStrongObjectsMapTable];
  if ([values count]) [_boundProperties setObject: values forKey: e];
  else [_boundProperties removeObjectForKey: e];
  [self tr_forgetCachedStyles];
}

- (BOOL)tr_hasRegions
{
  if (_hasRegions == 0)
    {
      _hasRegions = 1;
      for (TRMarkupElement *e in [self allElements]) if (TRIsRegionName(e->_name)) { _hasRegions = 2; break; }
    }
  return _hasRegions == 2;
}

- (BOOL)tr_hasPositionalRules
{
  for (TRRule *r in _rules) if (r->structural) return YES;
  return NO;
}

- (NSMapTable *)tr_swapBoundProperties:(NSMapTable *)table
{
  NSMapTable *was = _boundProperties;
  _boundProperties = table;
  [self tr_forgetCachedStyles];
  return was;
}
- (NSUInteger)tr_styleGeneration { return _styleGeneration; }
- (void)tr_compiledStylesChanged { _styleGeneration++; }

- (BOOL)tr_elementUsesVars:(TRMarkupElement *)e
{
  for (TRMatchedDeclarations *m in [self rawDeclarationsForElement: e])
    if ([m->_declarations rangeOfString: @"var("].location != NSNotFound) return YES;
  return NO;
}

- (BOOL)tr_usesProperty:(NSString *)name
{
  NSMutableArray *all = [NSMutableArray array];
  for (TRRule *r in _rules) if (r->declarations) [all addObject: r->declarations];
  for (TRMarkupElement *e in [self allElements]) if (e->_attributes[@"style"]) [all addObject: e->_attributes[@"style"]];
  for (NSString *d in all)
    {
      NSRange r = NSMakeRange(0, 0);
      while ((r = [d rangeOfString: @"var(" options: 0 range: NSMakeRange(NSMaxRange(r), [d length] - NSMaxRange(r))]).location != NSNotFound)
        {
          NSString *rest = [d substringFromIndex: NSMaxRange(r)];
          NSUInteger end = [rest rangeOfCharacterFromSet: [NSCharacterSet characterSetWithCharactersInString: @",)"]].location;
          if (end == NSNotFound) break;
          if ([[[rest substringToIndex: end] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                isEqualToString: name]) return YES;
        }
    }
  return NO;
}

- (void)tr_forgetCachedStyles
{
  [_customCache removeAllObjects];
}
@end
