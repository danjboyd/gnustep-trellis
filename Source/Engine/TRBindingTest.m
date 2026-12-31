/* TRBindingTest.m - conditions in yes/no bindings.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRBindingTest.h"
#include <dispatch/dispatch.h>

typedef enum { TRTestPath, TRTestConstant, TRTestNot, TRTestAnd, TRTestOr, TRTestCompare } TRTestKind;
typedef enum { TROpEqual, TROpNotEqual, TROpLess, TROpLessOrEqual, TROpGreater, TROpGreaterOrEqual } TRTestOp;

#define TR_TEST_DEPTH 32

@interface TRTestNode : NSObject
{
@public
  TRTestKind kind;
  TRTestOp op;
  id value;                 /* a path's text or a constant (nil: nil) */
  TRTestNode *left, *right;
}
@end
@implementation TRTestNode
@end

static NSNumber *TRTestNumber(NSString *s)
{
  NSUInteger n = [s length], i = 0, digits = 0;
  BOOL point = NO;
  if (n && [s characterAtIndex: 0] == '-') i++;
  for (; i < n; i++)
    {
      unichar c = [s characterAtIndex: i];
      if (c >= '0' && c <= '9') digits++;
      else if (c == '.' && !point && digits && i + 1 < n) point = YES;
      else return nil;
    }
  if (digits == 0) return nil;
  return point || digits > 18 ? @([s doubleValue]) : @([s longLongValue]);
}

BOOL TRBindingTruthy(id v)
{
  if (v == nil || v == [NSNull null]) return NO;
  if ([v isKindOfClass: [NSNumber class]]) return [v boolValue];
  if ([v isKindOfClass: [NSString class]]) return [v length] > 0;
  if ([v respondsToSelector: @selector(count)]) return [(NSArray *)v count] > 0;
  return YES;
}

/* NO if the two have no order. A number and text that is a number (a
   component's prop) compare as numbers. */
static BOOL TRTestOrder(id a, id b, NSComparisonResult *order)
{
  Class num = [NSNumber class], str = [NSString class];
  if ([a isKindOfClass: num] && [b isKindOfClass: str]) b = TRTestNumber(b);
  else if ([a isKindOfClass: str] && [b isKindOfClass: num]) a = TRTestNumber(a);
  if (a == nil || b == nil) return NO;
  if ([a isKindOfClass: num] && [b isKindOfClass: num])
    {
      const char *ta = [a objCType], *tb = [b objCType];
      if (*ta == 'd' || *ta == 'f' || *tb == 'd' || *tb == 'f')
        {
          double x = [a doubleValue], y = [b doubleValue];
          if (x != x || y != y) return NO;
          *order = x < y ? NSOrderedAscending : (x > y ? NSOrderedDescending : NSOrderedSame);
        }
      else *order = [(NSNumber *)a compare: b];
      return YES;
    }
  if (([a isKindOfClass: str] && [b isKindOfClass: str])
      || ([a isKindOfClass: [NSDate class]] && [b isKindOfClass: [NSDate class]]))
    {
      *order = [(NSString *)a compare: b];
      return YES;
    }
  return NO;
}

static BOOL TRTestCompareValues(id a, TRTestOp op, id b)
{
  if (a == [NSNull null]) a = nil;
  if (b == [NSNull null]) b = nil;
  NSComparisonResult order = NSOrderedSame;
  BOOL ordered = a != nil && b != nil && TRTestOrder(a, b, &order);
  if (op == TROpEqual || op == TROpNotEqual)
    {
      BOOL text = [a isKindOfClass: [NSString class]] && [b isKindOfClass: [NSString class]];
      BOOL same = a == b || (ordered && !text ? order == NSOrderedSame : [a isEqual: b]);
      return same == (op == TROpEqual);
    }
  if (!ordered) return NO;
  switch (op)
    {
      case TROpLess: return order == NSOrderedAscending;
      case TROpLessOrEqual: return order != NSOrderedDescending;
      case TROpGreater: return order == NSOrderedDescending;
      default: return order != NSOrderedAscending;
    }
}

/* ---- Parsing ---- */

@interface TRTestParser : NSObject
{
@public
  NSString *text;
  NSUInteger at;            /* where the next token is looked for */
  NSUInteger start;         /* where the current one starts */
  NSString *token;          /* nil at the end */
  BOOL quoted;              /* the token is what was in quotes */
  NSString *error;
  NSMutableArray *paths;
}
@end

@implementation TRTestParser

- (id)fail:(NSString *)what at:(NSUInteger)where
{
  if (error == nil) error = [NSString stringWithFormat: @"column %lu: %@", (unsigned long)where + 1, what];
  token = nil;
  return nil;
}

- (NSString *)shown { return token ? [NSString stringWithFormat: @"\"%@\"", token] : @"the end"; }

- (void)next
{
  static NSCharacterSet *ws, *stop;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
    stop = [NSCharacterSet characterSetWithCharactersInString: @" \t\r\n()<>=!'\"&|;:"];
  });
  NSUInteger n = [text length];
  token = nil;
  quoted = NO;
  if (error) return;
  while (at < n && [ws characterIsMember: [text characterAtIndex: at]]) at++;
  start = at;
  if (at >= n) return;
  unichar c = [text characterAtIndex: at];
  if (c == '\'' || c == '"')
    {
      NSRange end = [text rangeOfString: c == '"' ? @"\"" : @"'" options: NSLiteralSearch range: NSMakeRange(at + 1, n - at - 1)];
      if (end.location == NSNotFound) { [self fail: @"the quoted text doesn't end" at: at]; return; }
      token = [text substringWithRange: NSMakeRange(at + 1, end.location - at - 1)];
      quoted = YES;
      at = NSMaxRange(end);
      return;
    }
  if (c == '&' || c == '|') { [self fail: c == '&' ? @"write \"and\" for &&" : @"write \"or\" for ||" at: at]; return; }
  if ([stop characterIsMember: c])
    {
      NSUInteger len = at + 1 < n && [text characterAtIndex: at + 1] == '=' && (c == '=' || c == '!' || c == '<' || c == '>') ? 2 : 1;
      token = [text substringWithRange: NSMakeRange(at, len)];
      at += len;
      return;
    }
  while (at < n && ![stop characterIsMember: [text characterAtIndex: at]]) at++;
  token = [text substringWithRange: NSMakeRange(start, at - start)];
}

- (BOOL)is:(NSString *)t { return !quoted && [token isEqualToString: t]; }

- (BOOL)takeOp:(TRTestOp *)op
{
  static NSDictionary *ops;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    ops = @{ @"=": @(TROpEqual), @"==": @(TROpEqual), @"!=": @(TROpNotEqual),
             @"<": @(TROpLess), @"lt": @(TROpLess), @"<=": @(TROpLessOrEqual), @"le": @(TROpLessOrEqual),
             @">": @(TROpGreater), @"gt": @(TROpGreater), @">=": @(TROpGreaterOrEqual), @"ge": @(TROpGreaterOrEqual) };
  });
  NSNumber *n = quoted || token == nil ? nil : ops[token];
  if (n == nil) return NO;
  *op = (TRTestOp)[n intValue];
  [self next];
  return YES;
}

- (TRTestNode *)value
{
  static NSSet *words;
  static NSCharacterSet *marks;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ words = [NSSet setWithArray: @[ @"and", @"or", @"not", @"lt", @"le", @"gt", @"ge" ]];
    marks = [NSCharacterSet characterSetWithCharactersInString: @"()<>="]; });
  TRTestNode *v = [TRTestNode new];
  v->kind = TRTestConstant;
  if (quoted) v->value = token;
  else if (token == nil || [words containsObject: token] || [@"!;:" rangeOfString: token].location != NSNotFound
           || [token rangeOfCharacterFromSet: marks].location != NSNotFound)
    return [self fail: [NSString stringWithFormat: @"needs a key path, a number, 'text' or nil here, not %@", [self shown]] at: start];
  else if (!TRIsBindingPath(token)) return [self fail: [NSString stringWithFormat: @"\"%@\" isn't a key path", token] at: start];
  else if (![token isEqualToString: @"nil"] && (v->value = TRTestNumber(token)) == nil)
    {
      v->kind = TRTestPath;
      v->value = token;
      if (![paths containsObject: token]) [paths addObject: token];
    }
  [self next];
  return error ? nil : v;
}

- (TRTestNode *)group:(NSUInteger)depth
{
  NSUInteger open = start;
  [self next];
  TRTestNode *t = [self any: depth + 1];
  if (t == nil) return nil;
  if (![self is: @")"])
    return token ? [self unexpected] : [self fail: @"this ( isn't closed" at: open];
  [self next];
  return error ? nil : t;
}

- (id)unexpected
{
  return [self fail: [NSString stringWithFormat: @"%@ isn't expected here (and, or, a comparison or the end is)", [self shown]] at: start];
}

- (TRTestNode *)one:(NSUInteger)depth
{
  if (depth > TR_TEST_DEPTH) return [self fail: @"too many conditions inside each other" at: start];
  BOOL word = [self is: @"not"];
  if (word || [self is: @"!"])
    {
      NSUInteger bang = start;
      TRTestNode *t = [TRTestNode new];
      t->kind = TRTestNot;
      [self next];
      if (word) t->left = [self one: depth + 1];
      else if ([self is: @"("]) t->left = [self group: depth];
      else
        {
          t->left = [self value];
          if (t->left && t->left->kind != TRTestPath) return [self fail: @"! goes before a key path or a (" at: bang];
        }
      TRTestOp op;
      if (t->left && !word && [self takeOp: &op])
        return [self fail: @"! is for one key path: write not a = b, or a != b" at: bang];
      return t->left ? t : nil;
    }
  if ([self is: @"("]) return [self group: depth];
  NSUInteger from = start;
  TRTestNode *l = [self value];
  if (l == nil) return nil;
  TRTestOp op;
  if (![self takeOp: &op])
    return l->kind == TRTestPath ? l : [self fail: @"a value alone says nothing: compare it with a key path" at: from];
  if (error) return nil;
  TRTestNode *r = [self value];
  if (r == nil) return nil;
  if (l->kind != TRTestPath && r->kind != TRTestPath) return [self fail: @"no key path in this comparison" at: from];
  if (op > TROpNotEqual && ((l->kind == TRTestConstant && l->value == nil) || (r->kind == TRTestConstant && r->value == nil)))
    return [self fail: @"nil is neither more nor less than anything: use = or !=" at: from];
  TRTestNode *c = [TRTestNode new];
  c->kind = TRTestCompare;
  c->op = op;
  c->left = l;
  c->right = r;
  return c;
}

- (TRTestNode *)join:(TRTestKind)kind depth:(NSUInteger)depth
{
  TRTestNode *l = kind == TRTestOr ? [self join: TRTestAnd depth: depth] : [self one: depth];
  while (l && [self is: kind == TRTestOr ? @"or" : @"and"])
    {
      [self next];
      TRTestNode *r = kind == TRTestOr ? [self join: TRTestAnd depth: depth] : [self one: depth];
      if (r == nil) return nil;
      TRTestNode *j = [TRTestNode new];
      j->kind = kind;
      j->left = l;
      j->right = r;
      l = j;
    }
  return l;
}

- (TRTestNode *)any:(NSUInteger)depth { return [self join: TRTestOr depth: depth]; }

@end

/* ---- */

static id TRTestValue(TRTestNode *n, id (^valueOf)(NSString *))
{
  return n->kind == TRTestPath ? valueOf(n->value) : n->value;
}

static BOOL TRTestHolds(TRTestNode *n, id (^valueOf)(NSString *))
{
  switch (n->kind)
    {
      case TRTestNot: return !TRTestHolds(n->left, valueOf);
      case TRTestAnd: return TRTestHolds(n->left, valueOf) && TRTestHolds(n->right, valueOf);
      case TRTestOr: return TRTestHolds(n->left, valueOf) || TRTestHolds(n->right, valueOf);
      case TRTestCompare: return TRTestCompareValues(TRTestValue(n->left, valueOf), n->op, TRTestValue(n->right, valueOf));
      default: return TRBindingTruthy(TRTestValue(n, valueOf));
    }
}

@implementation TRBindingTest
{
  TRTestNode *_top;
}

+ (instancetype)testWithString:(NSString *)text why:(NSString **)why
{
  TRTestParser *p = [TRTestParser new];
  p->text = text;
  p->paths = [NSMutableArray array];
  [p next];
  TRTestNode *top = p->token == nil && p->error == nil ? [p fail: @"empty" at: 0] : [p any: 0];
  if (top && p->error == nil && (p->token || p->quoted)) top = [p unexpected];
  if (top == nil || p->error)
    {
      if (why) *why = p->error;
      return nil;
    }
  TRBindingTest *t = [self new];
  t->_top = top;
  t->_paths = [p->paths copy];
  return t;
}

- (BOOL)isTrueWith:(id (^)(NSString *))valueOfPath { return TRTestHolds(_top, valueOfPath); }

@end

id TRParseTest(NSString *text, NSString **why)
{
  static NSCharacterSet *marks;
  static dispatch_once_t once;
  dispatch_once(&once, ^{ marks = [NSCharacterSet characterSetWithCharactersInString: @"()<>='\"&|"]; });
  if ([text rangeOfCharacterFromSet: marks].location == NSNotFound && TRIsBindingPath(text)) return text;
  return [TRBindingTest testWithString: text why: why];
}
