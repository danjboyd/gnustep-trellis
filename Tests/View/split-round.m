/* A <split> lands on the pixel grid as a box does, not as text
   (aimanager-next: in a flex row, a split whose flexed width came out
   fractional ended one pixel over the next item, hiding its border-left;
   Card Table's line between the table and the side pane came and went).
   A measured node is rounded as text is, its far edge pushed out so text
   is never cut; a split is measured (by its panes) but isn't text.
   Rows 1400, 1300 and 1221 wide; the second item grows a little, so the
   split's share is fractional. Expected: the split ends where the next
   item starts, as a <column> does. Prints SPLITROUND OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRLoader.h"
#import "TRBoxView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSArray *firsts = @[ @"<column id=\"a\" class=\"a\"/>",
                           @"<split id=\"a\" direction=\"column\" class=\"a\"><column class=\"o\"/><column class=\"o\"/></split>" ];
      for (NSString *first in firsts)
        {
          BOOL split = [first hasPrefix: @"<split"], overlap = NO, gap = NO;
          for (NSNumber *w in @[ @1400, @1300, @1221 ])
            {
              NSError *e = nil;
              NSString *s = [NSString stringWithFormat:
                @"<row class=\"r\">%@<column id=\"b\" class=\"b\"/></row>"
                @"<style>.r { align-items: stretch; flex-wrap: wrap; } .a { flex-grow: 1000; flex-basis: 320px; min-width: 0; }"
                @" .o { flex-grow: 1; } .b { width: 360px; flex-grow: 1; border-left: 1px solid #888888; }</style>", first];
              TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"sr.trellis" error: &e];
              TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &e] : nil;
              if (b == nil) { printf("FAIL load: %s\n", [[e localizedDescription] UTF8String]); return 1; }
              [b setFrame: NSMakeRect(0, 0, [w doubleValue], 600)];
              [b layoutTrellis];
              NSRect A = [[TRLoader viewWithIdentifier: @"a" inView: b] frame], B = [[TRLoader viewWithIdentifier: @"b" inView: b] frame];
              printf("     %s at %g: ends %g, next starts %g, ends %g\n", split ? "split " : "column", [w doubleValue], NSMaxX(A), NSMinX(B), NSMaxX(B));
              if (NSMaxX(A) > NSMinX(B) + 0.001) overlap = YES;
              if (NSMaxX(A) < NSMinX(B) - 0.001 || !TestIs(NSMaxX(B), [w doubleValue])) gap = YES;
            }
          char what[160];
          snprintf(what, sizeof what, "a %s with a fractional flexed width ends where the next item starts (no overlap, no gap)", split ? "<split>" : "<column>");
          Expect(what, !overlap && !gap);
        }
      printf(gFail ? "SPLITROUND FAIL\n" : "SPLITROUND OK\n");
    }
  return gFail ? 1 : 0;
}
