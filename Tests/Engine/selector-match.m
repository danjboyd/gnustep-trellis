/* Selector matching (the rules are indexed by their rightmost compound's
   id, first class or type): every kind of selector still reaches the
   elements it should, in specificity then source order, and no other.
   Covers *, type, .class, #id, compounds (.a.b in either attribute
   order, type.class, duplicate classes), descendant and child
   combinators ending in each kind, and @container rules. Structural
   pseudo-classes (0.12): position among the markup siblings (a hidden
   element still counts), an+b forms, -of-type, :not(), their
   specificity (each a class; :not() its argument's), and state
   pseudo-classes still refused.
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

      /* Structural pseudo-classes. Positions among #list's children:
         l1 1 (hidden, still first), l2 2, sep 3, l3 4, l4 5, l5 6; among
         its labels l1..l5 are 1..5. Specificity: label:...-of-type is
         (0,1,1), .item:... (0,2,0), .item:not(.skip) (0,2,0). */
      NSString *ps =
        @"<column><column id=\"list\">\n"
        @"  <label id=\"l1\" class=\"item\" hidden=\"yes\">1</label>\n"
        @"  <label id=\"l2\" class=\"item skip\">2</label>\n"
        @"  <separator id=\"sep\"/>\n"
        @"  <label id=\"l3\" class=\"item\">3</label>\n"
        @"  <label id=\"l4\" class=\"item\">4</label>\n"
        @"  <label id=\"l5\" class=\"item\">5</label>\n"
        @"</column>\n"
        @"<box id=\"only\"><label id=\"solo\">S</label></box></column>\n"
        @"<style>\n"
        @"  .item:first-child { order: 21; }\n"
        @"  .item:last-child { order: 22; }\n"
        @"  .item:nth-child(odd) { order: 23; }\n"
        @"  .item:nth-child(2n) { order: 24; }\n"
        @"  label:first-of-type { order: 25; }\n"
        @"  label:last-of-type { order: 26; }\n"
        @"  .item:nth-child(-n+2) { order: 27; }\n"
        @"  .item:nth-last-child(2) { order: 28; }\n"
        @"  .item:not(.skip) { order: 29; }\n"
        @"  #only > :only-child { order: 30; }\n"
        @"  label:nth-of-type(3) { order: 31; }\n"
        @"  .item:nth-child( 3n + 1 ) { order: 32; }\n"
        @"</style>\n";
      d = [TRMarkupDocument documentWithString: ps name: @"pseudo.trellis" error: &err];
      if (d == nil) { printf("FAIL parse: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      Expect("l1: first child although hidden, odd, -n+2, :not(.skip), 3n+1, first label",
             Rules(d, @"l1"), @"order: 25 | order: 21 | order: 23 | order: 27 | order: 29 | order: 32");
      Expect("l2: even, -n+2, not :not(.skip)", Rules(d, @"l2"), @"order: 24 | order: 27");
      Expect("l3: 4th child (the separator counts), 3rd label",
             Rules(d, @"l3"), @"order: 31 | order: 24 | order: 29 | order: 32");
      Expect("l4: odd, second from the end", Rules(d, @"l4"), @"order: 23 | order: 28 | order: 29");
      Expect("l5: last child, last label, even", Rules(d, @"l5"), @"order: 26 | order: 22 | order: 24 | order: 29");
      Expect("solo: an only child (and its parent's first and last label)",
             Rules(d, @"solo"), @"order: 25 | order: 26 | order: 30");

      /* :state(name) (0.15): a state condition, inside @container too. */
      TRMarkupDocument *sd = [TRMarkupDocument documentWithString:
        @"<column><label id=\"s\" class=\"b\">x</label></column>\n<style> .b:state(on) { order: 1; } "
        @".a, .b:nth-child(1):state( off-2 ) { order: 2; } @container (min-width: 100px) { :state(on) { order: 3; } } </style>\n"
        name: @"state.trellis" error: &err];
      Expect(":state(name): alone, after :nth-child() in a list, inside @container (lowest: no class)", sd ? Rules(sd, @"s") : [err localizedDescription],
             @"@(min-width: 100px) and (-tr-state: on) order: 3 | @(-tr-state: on) order: 1 | @(-tr-state: off-2) order: 2");

      /* :focus and :focus-within (0.18), the same way. */
      sd = [TRMarkupDocument documentWithString:
        @"<column><label id=\"s\" class=\"b\">x</label></column>\n<style> .b:focus { order: 1; } .b:focus-within { order: 2; } </style>\n"
        name: @"focus.trellis" error: &err];
      Expect(":focus, :focus-within", sd ? Rules(sd, @"s") : [err localizedDescription],
             @"@(-tr-state: focus) order: 1 | @(-tr-state: focus-within) order: 2");

      /* :hover / :active at the end are accepted since 0.14 (a state
         condition); in the middle of a selector they're still refused. */
      NSArray *refused = @[ @".b:hover .c { order: 1; }", @".b:focus .c { order: 1; }", @".b:focus-visible { order: 1; }", @".b:nth-child(2x) { order: 1; }",
                            @".b:not(.a .c) { order: 1; }", @".b:first-child( { order: 1; }",
                            @".b:state(on) .c { order: 1; }", @".b:state(On) { order: 1; }", @".b:state() { order: 1; }",
                            @".b:state(on):hover { order: 1; }" ];
      for (NSString *rule in refused)
        {
          NSString *doc = [NSString stringWithFormat: @"<column><label class=\"b\">x</label></column>\n<style> %@ </style>\n", rule];
          err = nil;
          TRMarkupDocument *bad = [TRMarkupDocument documentWithString: doc name: @"bad.trellis" error: &err];
          Expect([[NSString stringWithFormat: @"refused: %@", rule] UTF8String],
                 (bad == nil && [[err localizedDescription] rangeOfString: @"unsupported selector"].location != NSNotFound)
                 ? @"refused" : @"accepted", @"refused");
        }
    }
  printf(gFail ? "SELECTORMATCH FAIL (%d)\n" : "SELECTORMATCH OK\n", gFail);
  return gFail ? 1 : 0;
}
