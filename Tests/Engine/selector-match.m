/* Selector matching (the rules are indexed by their rightmost compound's
   id, first class or type): every kind of selector still reaches the
   elements it should, in specificity then source order, and no other.
   Covers *, type, .class, #id, compounds (.a.b in either attribute
   order, type.class, duplicate classes), descendant and child
   combinators ending in each kind, and @container rules.
   Prints SELECTORMATCH OK. */
#import <Foundation/Foundation.h>
#import "TRMarkup.h"

static int gFail = 0;
static void Expect(const char *what, NSString *got, NSString *want)
{
  BOOL ok = [got isEqualToString: want];
  printf("%s %s: %s\n", ok ? "ok  " : "FAIL", what, [got UTF8String]);
  if (!ok) { printf("     want: %s\n", [want UTF8String]); gFail++; }
}

/* The rule declarations that apply to an element, in order, joined with
   " | " (element defaults and conditions left out of the string unless
   conditional: those show as "@cond decl"). */
static NSString *Rules(TRMarkupDocument *d, NSString *ident)
{
  TRMarkupElement *e = nil;
  for (TRMarkupElement *x in [d allElements])
    if ([[x identifier] isEqualToString: ident]) e = x;
  if (e == nil) return @"(no element)";
  NSMutableArray *out = [NSMutableArray array];
  for (TRMatchedDeclarations *m in [d declarationsForElement: e])
    {
      NSString *decl = [m.declarations stringByTrimmingCharactersInSet:
                         [NSCharacterSet characterSetWithCharactersInString: @"; "]];
      if (![decl hasPrefix: @"--mark"] && [decl rangeOfString: @"order:"].location == NSNotFound) continue;
      [out addObject: m.condition ? [NSString stringWithFormat: @"@%@ %@", m.condition, decl] : decl];
    }
  return [out componentsJoinedByString: @" | "];
}

int main(void)
{
  @autoreleasepool
    {
      NSString *src =
        @"<column id=\"root\" class=\"page\">\n"
        @"  <row id=\"r1\" class=\"a b\">\n"
        @"    <label id=\"l1\" class=\"b a b\">One</label>\n"
        @"    <box id=\"inner\"><label id=\"deep\" class=\"x\">Deep</label></box>\n"
        @"  </row>\n"
        @"  <row id=\"r2\" class=\"b\"><button id=\"b1\" class=\"x\" title=\"Go\"/></row>\n"
        @"</column>\n"
        @"<style>\n"
        @"  * { order: 1; }\n"
        @"  label { order: 2; }\n"
        @"  .a.b { order: 3; }\n"
        @"  label.b { order: 4; }\n"
        @"  #l1 { order: 5; }\n"
        @"  .page label { order: 6; }\n"
        @"  row > label { order: 7; }\n"
        @"  #r1 .x { order: 8; }\n"
        @"  .b > button { order: 9; }\n"
        @"  .missing, #b1 { order: 10; }\n"
        @"  @container (min-width: 100px) { .x { order: 11; } }\n"
        @"</style>\n";
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"sel.trellis" error: &err];
      if (d == nil) { printf("FAIL parse: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      /* Specificity (id, class, type) then source order: label.b and
         .page label are both (0,1,1), so source order puts label.b first. */
      Expect("root: universal only", Rules(d, @"root"), @"order: 1");
      Expect("r1 (class=\"a b\"): .a.b", Rules(d, @"r1"), @"order: 1 | order: 3");
      Expect("l1 (class=\"b a b\"): every kind, each once",
             Rules(d, @"l1"), @"order: 1 | order: 2 | order: 7 | order: 4 | order: 6 | order: 3 | order: 5");
      Expect("deep: descendant of #r1 ending in .x, conditional .x",
             Rules(d, @"deep"), @"order: 1 | order: 2 | order: 6 | order: 8 | @(min-width: 100px) order: 11");
      Expect("b1: child of .b, #b1 in a list, conditional .x",
             Rules(d, @"b1"), @"order: 1 | order: 9 | order: 10 | @(min-width: 100px) order: 11");
      Expect("inner: universal only", Rules(d, @"inner"), @"order: 1");
    }
  printf(gFail ? "SELECTORMATCH FAIL (%d)\n" : "SELECTORMATCH OK\n", gFail);
  return gFail ? 1 : 0;
}
