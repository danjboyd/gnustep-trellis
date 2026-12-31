/* TRRollDigits.m - which characters of a text roll when a number in it
   changes.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRRollDigits.h"

@interface TRNumberAt : NSObject
{
@public
  NSRange range;
  BOOL negative;
  NSString *whole, *decimals;      /* the digits, 0 to 9 */
  NSMutableDictionary *places;     /* a place's name -> where it is */
}
@end
@implementation TRNumberAt
@end

/* A digit's value in any script: digits come in runs of ten. */
static unichar TRPlainDigit(unichar c, NSCharacterSet *digits)
{
  int before = 0;
  while (before < 9 && c > before && [digits characterIsMember: (unichar)(c - before - 1)]) before++;
  return (unichar)('0' + before);
}

static NSArray *TRNumbersIn(NSString *s, NSString *point)
{
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet], *letters = [NSCharacterSet alphanumericCharacterSet];
  /* . , ' and their like, and the spaces that keep a number together */
  NSCharacterSet *marks = [NSCharacterSet characterSetWithCharactersInString: @".,'\u2019\u00a0\u202f\u2009\u066b\u066c"];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger n = [s length], i = 0;
  while (i < n)
    {
      if (![digits characterIsMember: [s characterAtIndex: i]]) { i++; continue; }
      NSUInteger e = i, mark = NSNotFound;
      while (e < n)
        {
          unichar c = [s characterAtIndex: e];
          if ([digits characterIsMember: c]) { e++; continue; }
          if (![marks characterIsMember: c] || e + 1 >= n || ![digits characterIsMember: [s characterAtIndex: e + 1]]) break;
          mark = e++;
        }
      /* The last mark is the decimal one when it's the locale's, or can't
         be grouping: not three digits after it. */
      NSUInteger split = e;
      if (mark != NSNotFound)
        {
          unichar c = [s characterAtIndex: mark];
          BOOL space = c == 0xa0 || c == 0x202f || c == 0x2009, again = NO;
          for (NSUInteger k = i; k < mark; k++) if ([s characterAtIndex: k] == c) again = YES;
          if (!space && !again && ([point isEqualToString: [NSString stringWithCharacters: &c length: 1]] || e - mark - 1 != 3)) split = mark;
        }
      TRNumberAt *a = [TRNumberAt new];
      a->range = NSMakeRange(i, e - i);
      a->places = [NSMutableDictionary dictionary];
      NSMutableString *whole = [NSMutableString string], *decimals = [NSMutableString string];
      for (NSUInteger k = i; k < e; k++)
        {
          unichar c = [s characterAtIndex: k];
          if (![digits characterIsMember: c]) continue;
          unichar d = TRPlainDigit(c, digits);
          [k < split ? whole : decimals appendString: [NSString stringWithCharacters: &d length: 1]];
        }
      /* A digit by its place from the point; a mark by the one after it. */
      NSInteger place = (NSInteger)[whole length];
      for (NSUInteger k = i; k < e; k++)
        {
          BOOL digit = [digits characterIsMember: [s characterAtIndex: k]];
          if (digit) place--;
          a->places[[NSString stringWithFormat: digit ? @"d%ld" : @"m%ld", (long)place]] = @(k);
        }
      while ([whole hasPrefix: @"0"]) [whole deleteCharactersInRange: NSMakeRange(0, 1)];
      a->whole = whole;
      a->decimals = decimals;
      if (i > 0)
        {
          unichar c = [s characterAtIndex: i - 1];
          a->negative = (c == '-' || c == 0x2212) && (i == 1 || ![letters characterIsMember: [s characterAtIndex: i - 2]]);
        }
      [out addObject: a];
      i = e;
    }
  return out;
}

static NSComparisonResult TRCompareSizes(TRNumberAt *a, TRNumberAt *b)
{
  if ([a->whole length] != [b->whole length]) return [a->whole length] < [b->whole length] ? NSOrderedAscending : NSOrderedDescending;
  NSComparisonResult r = [a->whole compare: b->whole options: NSLiteralSearch];
  return r != NSOrderedSame ? r : [a->decimals compare: b->decimals options: NSLiteralSearch];
}

BOOL TRRollDigits(NSString *from, NSString *to, NSString *point, NSIndexSet **outGoing, NSIndexSet **outComing, BOOL *outUp)
{
  if ([from length] == 0 || [to length] == 0 || [from length] > 1000 || [to length] > 1000 || [from isEqualToString: to]) return NO;
  NSArray *a = TRNumbersIn(from, point), *b = TRNumbersIn(to, point);
  if ([a count] == 0 || [a count] != [b count]) return NO;
  NSMutableIndexSet *going = [NSMutableIndexSet indexSet], *coming = [NSMutableIndexSet indexSet];
  BOOL told = NO, up = YES;
  for (NSUInteger i = 0; i < [a count]; i++)
    {
      TRNumberAt *x = a[i], *y = b[i];
      if (!told)
        {
          NSComparisonResult r = TRCompareSizes(x, y);
          if (x->negative != y->negative) { told = YES; up = x->negative; }
          else if (r != NSOrderedSame) { told = YES; up = (r == NSOrderedAscending) != x->negative; }
        }
      NSMutableSet *all = [NSMutableSet setWithArray: [x->places allKeys]];
      [all addObjectsFromArray: [y->places allKeys]];
      for (NSString *p in all)
        {
          NSNumber *was = x->places[p], *now = y->places[p];
          if (was && now && [from characterAtIndex: [was unsignedIntegerValue]] == [to characterAtIndex: [now unsignedIntegerValue]]) continue;
          if (was) [going addIndex: [was unsignedIntegerValue]];
          if (now) [coming addIndex: [now unsignedIntegerValue]];
        }
    }
  if ([going count] == 0 && [coming count] == 0) return NO;
  if (outGoing) *outGoing = going;
  if (outComing) *outComing = coming;
  if (outUp) *outUp = up;
  return YES;
}
