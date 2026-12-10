/* Logical sides in TRStyle: declarationString writes them back as logical
   sides, so a style read back from its string lays out the same in rtl;
   -copy keeps them; typed setters after a logical side override it in
   both directions. Prints LOGICALSTYLE OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

/* x of a 20px-wide child with the given style in a 100px row. */
static double ChildX(TRStyle *st, TRDirection dir)
{
  TRNode *root = [TRNode nodeWithStyle: @"width: 100px; height: 20px" children: nil];
  TRNode *c = [TRNode node];
  c.style = st;
  [root addChild: c];
  [root layoutWithAvailableSize: TRSizeMake(100, 20) direction: dir];
  return c.layoutFrame.x;
}

int main(void)
{
  @autoreleasepool
    {
      TRStyle *s = [TRStyle styleWithDeclarations: @"width: 20px; margin-inline-start: 10px; padding-left: 3px" error: NULL];
      NSString *str = [s cssText];
      Expect("logical side written as logical", [str rangeOfString: @"margin-inline-start: 10px"].location != NSNotFound);
      Expect("physical side written as physical", [str rangeOfString: @"padding-left: 3px"].location != NSNotFound);
      Expect("no margin-left in the string", [str rangeOfString: @"margin-left"].location == NSNotFound);
      TRStyle *back = [TRStyle styleWithDeclarations: str error: NULL];
      Expect("ltr x 10", ChildX(s, TRDirectionLTR) == 10);
      Expect("rtl x 70", ChildX(s, TRDirectionRTL) == 70);
      Expect("read back: rtl x 70", ChildX(back, TRDirectionRTL) == 70);
      Expect("copy: rtl x 70", ChildX([s copy], TRDirectionRTL) == 70);

      TRStyle *t = [TRStyle styleWithDeclarations: @"width: 20px; margin-inline-start: 10px" error: NULL];
      [t setMargin: TRPx(4) forEdge: TREdgeRight];
      Expect("setMargin:forEdge: after a logical side: rtl right margin 4", ChildX(t, TRDirectionRTL) == 76);
      [t setMarginForAllEdges: TRPx(0)];
      Expect("setMarginForAllEdges: clears both directions", ChildX(t, TRDirectionRTL) == 80 && ChildX(t, TRDirectionLTR) == 0);

      TRStyle *u = [TRStyle styleWithDeclarations: @"width: 20px; margin-inline: 6px 2px" error: NULL];
      Expect("margin-inline written as start/end",
             [[u cssText] rangeOfString: @"margin-inline-end: 2px"].location != NSNotFound);
      /* Overflow alignment on self-alignment survives declarationString. */
      TRStyle *sa = [TRStyle styleWithDeclarations:
        @"justify-items: safe center; align-self: safe end; justify-self: unsafe end; align-items: center"
                                             error: NULL];
      NSString *sas = [sa cssText];
      Expect("justify-items keeps safe", [sas rangeOfString: @"justify-items: safe center"].location != NSNotFound);
      Expect("align-self keeps safe", [sas rangeOfString: @"align-self: safe end"].location != NSNotFound);
      Expect("unsafe is the default, written plain", [sas rangeOfString: @"justify-self: end"].location != NSNotFound
             && [sas rangeOfString: @"unsafe"].location == NSNotFound);
      Expect("safe read back", [[[TRStyle styleWithDeclarations: sas error: NULL] cssText] isEqualToString: sas]);
      /* border-radius: one to four values set the corners (top-left
         clockwise); a later shorthand replaces earlier longhands. */
      NSDictionary *r4 = [TRStyle styleWithDeclarations: @"border-radius: 10px 0 10px 0" error: NULL].otherDeclarations;
      Expect("border-radius 4 values: TL 10, TR 0, BR 10, BL 0",
             [r4[@"border-top-left-radius"] doubleValue] == 10 && [r4[@"border-top-right-radius"] doubleValue] == 0
             && [r4[@"border-bottom-right-radius"] doubleValue] == 10 && [r4[@"border-bottom-left-radius"] doubleValue] == 0);
      /* Painting reads a corner with -doubleValue: calc() is worked out
         to px when the style is set (a calc() radius drew square). */
      NSDictionary *rc = [TRStyle styleWithDeclarations:
        @"border-radius: calc(6px - 1px) max(2px, 3px); border-bottom-left-radius: calc(4px * 2)" error: NULL].otherDeclarations;
      printf("     calc radii: %s %s %s %s\n", [rc[@"border-top-left-radius"] UTF8String], [rc[@"border-top-right-radius"] UTF8String],
             [rc[@"border-bottom-right-radius"] UTF8String], [rc[@"border-bottom-left-radius"] UTF8String]);
      Expect("border-radius with calc()/max(): worked out to px (TL/BR 5, TR 3, BL longhand 8)",
             [rc[@"border-top-left-radius"] doubleValue] == 5 && [rc[@"border-bottom-right-radius"] doubleValue] == 5
             && [rc[@"border-top-right-radius"] doubleValue] == 3 && [rc[@"border-bottom-left-radius"] doubleValue] == 8);
      /* font-size is read with -doubleValue too: a pack scales its small
         size with the body (adwaita: calc(var(--tr-font-size) * 0.82)). */
      NSDictionary *fc = [TRStyle styleWithDeclarations: @"font-size: calc(12px * 0.82)" error: NULL].otherDeclarations;
      Expect("font-size: calc(12px * 0.82) is worked out to px (9.84)", fabs([fc[@"font-size"] doubleValue] - 9.84) < 0.001);
      NSDictionary *r1c = [TRStyle styleWithDeclarations: @"border-radius: calc(10px + 2px)" error: NULL].otherDeclarations;
      Expect("...and a one-value calc() shorthand", [r1c[@"border-radius"] doubleValue] == 12);
      NSDictionary *rdiv = [TRStyle styleWithDeclarations: @"border-radius: calc(12px / 2)" error: NULL].otherDeclarations;
      NSDictionary *rslash = [TRStyle styleWithDeclarations:
        @"border-radius: calc(12px / 2) min(8px, 3px) / 4px" error: NULL].otherDeclarations;
      Expect("radius division inside calc is not the elliptical-radius separator",
             [rdiv[@"border-radius"] doubleValue] == 6
             && [rslash[@"border-top-left-radius"] doubleValue] == 6
             && [rslash[@"border-top-right-radius"] doubleValue] == 3);
      NSDictionary *r2 = [TRStyle styleWithDeclarations: @"border-radius: 8px 2px / 4px" error: NULL].otherDeclarations;
      Expect("border-radius 2 values (and a / part): TL/BR 8, TR/BL 2",
             [r2[@"border-top-left-radius"] doubleValue] == 8 && [r2[@"border-bottom-right-radius"] doubleValue] == 8
             && [r2[@"border-top-right-radius"] doubleValue] == 2 && [r2[@"border-bottom-left-radius"] doubleValue] == 2);
      NSDictionary *r3 = [TRStyle styleWithDeclarations: @"border-radius: 1px 2px 3px" error: NULL].otherDeclarations;
      Expect("border-radius 3 values: BL takes TR's",
             [r3[@"border-bottom-right-radius"] doubleValue] == 3 && [r3[@"border-bottom-left-radius"] doubleValue] == 2);
      NSDictionary *r1 = [TRStyle styleWithDeclarations: @"border-top-left-radius: 0; border-radius: 6px" error: NULL].otherDeclarations;
      Expect("border-radius after a longhand replaces it",
             r1[@"border-top-left-radius"] == nil && [r1[@"border-radius"] doubleValue] == 6);
      NSDictionary *r5 = [TRStyle styleWithDeclarations: @"border-radius: 6px; border-top-left-radius: 0" error: NULL].otherDeclarations;
      Expect("a longhand after border-radius overrides that corner",
             [r5[@"border-top-left-radius"] doubleValue] == 0 && r5[@"border-top-left-radius"] != nil && [r5[@"border-radius"] doubleValue] == 6);
      TRStyle *rs = [TRStyle styleWithDeclarations: @"border-radius: 10px 0 10px 0; border-color: red; border-bottom-color: blue" error: NULL];
      NSDictionary *rb = [TRStyle styleWithDeclarations: [rs cssText] error: NULL].otherDeclarations;
      Expect("cssText read back keeps per-corner radii and per-side colours",
             [rb[@"border-bottom-right-radius"] doubleValue] == 10 && rb[@"border-bottom-left-radius"] != nil
             && [rb[@"border-bottom-left-radius"] doubleValue] == 0 && [rb[@"border-bottom-color"] isEqualToString: @"blue"]);
      /* The names deprecated in 0.12 still work. */
      /* otherDeclarations is cached between changes (0.13.1): a later
         change shows, an earlier result doesn't change under its holder,
         and a copy doesn't share the cache. */
      {
        TRStyle *cs = [TRStyle styleWithDeclarations: @"color: red; box-shadow: 0 1px 2px black" error: NULL];
        NSDictionary *d1 = cs.otherDeclarations, *d1b = cs.otherDeclarations;
        [cs setCSSValue: @"blue" forProperty: @"color" error: NULL];
        [cs setCSSValue: @"4px" forProperty: @"border-radius" error: NULL];
        NSDictionary *d2 = cs.otherDeclarations;
        TRStyle *cc = [cs copy];
        [cc setCSSValue: @"none" forProperty: @"box-shadow" error: NULL];
        Expect("otherDeclarations: cached until a change, which then shows; a copy keeps its own",
               d1 == d1b && [d1[@"color"] isEqual: @"red"] && d1[@"border-radius"] == nil
               && [d2[@"color"] isEqual: @"blue"] && [d2[@"border-radius"] isEqual: @"4px"]
               && [cc.otherDeclarations[@"box-shadow"] isEqual: @"none"]
               && [cs.otherDeclarations[@"box-shadow"] isEqual: @"0 1px 2px black"]);
      }
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      TRStyle *old = [TRStyle styleWithDeclarations: @"width: 5px"];
      [old setValue: @"7px" forProperty: @"height" error: NULL];
      [old setMargin: TRPx(1)];
      [old setPadding: TRPx(2)];
      [old setGap: TRPx(3)];
      Expect("deprecated aliases still work",
             [[old declarationString] isEqualToString: [old cssText]]
             && [[old cssText] rangeOfString: @"height: 7px"].location != NSNotFound
             && old.rowGap.value == 3 && [old marginForEdge: TREdgeTop].value == 1
             && [old paddingForEdge: TREdgeLeft].value == 2);
#pragma clang diagnostic pop
      printf("%s\n", gFail ? "LOGICALSTYLE FAIL" : "LOGICALSTYLE OK");
    }
  return gFail ? 1 : 0;
}
