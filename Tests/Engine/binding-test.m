/* Conditions in yes/no bindings: what they mean, and that everything
   else is refused, with the column. Prints BINDINGTEST OK. */
#import <Foundation/Foundation.h>
#import "TRBindingTest.h"

static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}

static void holds(NSString *text, BOOL want)
{
  NSDictionary *m = @{ @"count": @4, @"zero": @0, @"half": @0.5, @"big": @9007199254740993LL, @"near": @9007199254740992LL, @"minus": @-2,
    @"kind": @"card", @"other": @"card", @"empty": @"", @"prop": @"4", @"yes": @YES, @"no": @NO, @"null": [NSNull null], @"list": @[ @1 ],
    @"early": [NSDate dateWithTimeIntervalSince1970: 10], @"late": [NSDate dateWithTimeIntervalSince1970: 20], @"nan": @(NAN), @"and": @YES };
  NSString *why = nil;
  id t = TRParseTest(text, &why);
  BOOL got = [t isKindOfClass: [TRBindingTest class]] && [(TRBindingTest *)t isTrueWith: ^(NSString *p) { return [m valueForKeyPath: p]; }];
  check([t isKindOfClass: [TRBindingTest class]] && got == want, [NSString stringWithFormat: @"%@: %@%@", text, want ? @"yes" : @"no", why ? [@" -- " stringByAppendingString: why] : @""]);
}

static void refused(NSString *text, NSUInteger column, NSString *about)
{
  NSString *why = nil;
  id t = TRParseTest(text, &why);
  check(t == nil && [why hasPrefix: [NSString stringWithFormat: @"column %lu: ", (unsigned long)column]] && [why rangeOfString: about].location != NSNotFound,
        [NSString stringWithFormat: @"refused: %@ -- %@", text, why]);
}

int main(void)
{
  @autoreleasepool
    {
      for (NSString *p in @[ @"count", @"!count", @"a.b", @"and", @"nil", @"items.@count" ])
        check([TRParseTest(p, NULL) isEqual: p], [p stringByAppendingString: @": a plain path stays as it was"]);
      holds(@"count > 3", YES); holds(@"count>3", YES); holds(@"count gt 4", NO); holds(@"count >= 4", YES); holds(@"count ge 5", NO);
      holds(@"count < 5", YES); holds(@"count lt 4", NO); holds(@"count <= 4", YES); holds(@"count le 3", NO); holds(@"3 < count", YES);
      holds(@"count = 4", YES); holds(@"count == 4.0", YES); holds(@"count != 4", NO); holds(@"half < 0.75", YES); holds(@"minus = -2", YES); holds(@"minus < -1.5", YES);
      holds(@"big != near", YES); holds(@"big > near", YES);
      holds(@"kind = 'card'", YES); holds(@"kind != \"card\"", NO); holds(@"kind == other", YES); holds(@"kind = 'Card'", NO); holds(@"kind < 'cart'", YES);
      holds(@"kind = 'a and b'", NO); holds(@"empty = ''", YES); holds(@"empty = nil", NO);
      holds(@"missing = nil", YES); holds(@"null = nil", YES); holds(@"kind != nil", YES); holds(@"missing != 'card'", YES); holds(@"missing = gone", YES);
      holds(@"missing > 3", NO); holds(@"missing <= 3", NO); holds(@"kind > 3", NO); holds(@"nan = nan", YES); holds(@"nan < 1", NO); holds(@"nan >= 1", NO);
      holds(@"prop = 4", YES); holds(@"prop > 3", YES); holds(@"prop = '4'", YES); holds(@"prop = '4.0'", NO); holds(@"prop = count", YES);
      holds(@"early < late", YES); holds(@"early = early", YES); holds(@"list = 1", NO); holds(@"yes = 1", YES);
      holds(@"yes and not no", YES); holds(@"yes and no", NO); holds(@"no or yes", YES); holds(@"!no and !zero", YES);
      holds(@"yes or no and no", YES); holds(@"(yes or no) and no", NO); holds(@"not count = 4", NO); holds(@"not (no or zero)", YES); holds(@"!(no or zero)", YES);
      holds(@"not not list", YES); holds(@"empty or kind = 'card' and count > 3", YES); holds(@"((count > 3))", YES);
      TRBindingTest *t = TRParseTest(@"a > 3 and b.c or a = b.c and 'd' != e", NULL);
      check([[t paths] isEqual: (@[ @"a", @"b.c", @"e" ])], @"each path once, and no text or number among them");

      refused(@"", 1, @"empty"); refused(@"count >", 8, @"not the end"); refused(@"count > 3 3", 11, @"isn't expected"); refused(@"count > > 3", 9, @"needs a key path");
      refused(@"a b", 3, @"isn't expected"); refused(@"a && b", 3, @"write \"and\""); refused(@"a || b", 3, @"write \"or\"");
      refused(@"kind = 'card", 8, @"doesn't end"); refused(@"(a or b", 1, @"isn't closed"); refused(@"a or b)", 7, @"isn't expected"); refused(@"()", 2, @"needs a key path"); refused(@"(count) > 3", 9, @"isn't expected");
      refused(@"'a'", 1, @"a value alone");
      refused(@"3 > 2", 1, @"no key path"); refused(@"a > nil", 1, @"neither more nor less"); refused(@"!a = b", 1, @"not a = b"); refused(@"!(a) = b", 1, @"not a = b");
      refused(@"a = b = c", 7, @"isn't expected"); refused(@"a and", 6, @"the end"); refused(@"and and a", 1, @"needs a key path"); refused(@"a..b = 1", 1, @"isn't a key path");
      refused(@"count + 1 > 3", 7, @"isn't expected"); refused(@"length(a) > 3", 7, @"isn't expected"); refused(@"a; b", 2, @"isn't expected"); refused(@"a != !b", 6, @"needs a key path"); refused(@"!'a'", 1, @"goes before");
      NSMutableString *deep = [NSMutableString string];
      for (int i = 0; i < 100000; i++) [deep appendString: @"("];
      NSString *why = nil;
      check(TRParseTest(deep, &why) == nil && [why rangeOfString: @"too many"].location != NSNotFound, @"100,000 brackets: refused, no crash");
      printf("BINDINGTEST %s\n", failures ? "FAIL" : "OK");
    }
  return failures != 0;
}
