/* Declarations parsed once per text (cardtable: the same card made 300
   times parsed its declarations 300 times): a fresh style applying text
   it has seen before takes the parsed result, which equals a parse; a
   style already set on, or a copy of one, parses as before (its earlier
   values stay). Prints STYLECACHE OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
      NSString *card = @"display: flex; flex-direction: column; width: 160px; height: 210px; padding: 8px 12px; "
                       @"margin-inline-start: 4px; border: 1px solid #c0c0c0; border-radius: 6px; "
                       @"background-color: #fafafa; gap: 6px; grid-template-columns: 1fr 2fr; opacity: 0.9";
      TRStyle *a = [TRStyle new], *b = [TRStyle new];
      Expect("a fresh style applies the text", [a applyDeclarations: card error: NULL]);
      Expect("...and a second fresh one, from the parsed result", [b applyDeclarations: card error: NULL]);
      Expect("...the same style text", [[a cssText] isEqualToString: [b cssText]]);
      Expect("...the same other declarations", [[a otherDeclarations] isEqualToDictionary: [b otherDeclarations]]);
      Expect("...its own storage (changing one leaves the other)",
             ([b applyDeclarations: @"background-color: #000000" error: NULL], ![[a otherDeclarations][@"background-color"] isEqual: [b otherDeclarations][@"background-color"]]));
      TRStyle *set = [TRStyle new];
      [set applyDeclarations: @"color: #ff0000; width: 99px" error: NULL];
      [set applyDeclarations: card error: NULL];
      Expect("a style already set on keeps its earlier values", [[set otherDeclarations][@"color"] isEqual: @"#ff0000"]);
      TRStyle *cp = [set copy];
      [cp applyDeclarations: card error: NULL];
      Expect("...and so does a copy of one", [[cp otherDeclarations][@"color"] isEqual: @"#ff0000"]);
      TRStyle *bad = [TRStyle new];
      NSError *err = nil;
      Expect("bad text still fails, every time", ![bad applyDeclarations: @"width: banana" error: &err] && err != nil
             && ![[TRStyle new] applyDeclarations: @"width: banana" error: NULL]);
      /* Timing: 3000 fresh styles from one text. */
      NSDate *t0 = [NSDate date];
      for (int i = 0; i < 3000; i++) [[TRStyle new] applyDeclarations: card error: NULL];
      NSTimeInterval cached = -[t0 timeIntervalSinceNow];
      t0 = [NSDate date];
      for (int i = 0; i < 3000; i++) [[TRStyle new] applyDeclarations: [card stringByAppendingFormat: @"; z-index: %d", i] error: NULL];
      NSTimeInterval parsed = -[t0 timeIntervalSinceNow];
      printf("     3000 fresh styles: %.1f ms from one text, %.1f ms from 3000 texts\n", cached * 1000, parsed * 1000);
      Expect("one text is much cheaper the 3000th time than 3000 texts", cached < parsed / 3);
    }
  printf("%s\n", gFail ? "STYLECACHE FAIL" : "STYLECACHE OK");
  return gFail ? 1 : 0;
}
