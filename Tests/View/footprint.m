/* What a view costs in memory (GNUstep on glibc, headless):
   1. a bare TRBoxView, a TRNode with its TRStyle, and a row with one label
      from markup stay under a ceiling, in live malloc bytes per copy;
   2. a style without a logical side has no right-to-left half; one with a
      logical side does, its copy has its own, and both read the same;
   3. a box has none of its view tables until it lays out a subview;
   4. a document loaded without options gets no association for them.
   Prints FOOTPRINT OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRStyle.h"
#if defined(__GLIBC__) && (__GLIBC__ > 2 || __GLIBC_MINOR__ >= 33)
#include <malloc.h>
#define MEASURES 1
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A pointer ivar's value, retained by nobody. */
static void *Pointer(id o, const char *name)
{
  Ivar iv = class_getInstanceVariable([o class], name);
  if (iv == NULL) { printf("     no ivar %s\n", name); gFail++; return NULL; }
  return *(void **)((char *)(__bridge void *)o + ivar_getOffset(iv));
}

#ifdef MEASURES
/* Live bytes per copy: the median of five rounds of 200, so that a table
   of the runtime's that grows during one round doesn't count. */
static int Less(const void *a, const void *b) { double x = *(const double *)a, y = *(const double *)b; return (x > y) - (x < y); }
static double Each(id (^make)(void))
{
  enum { COPIES = 200, ROUNDS = 5 };
  double each[ROUNDS];
  NSMutableArray *keep = [NSMutableArray arrayWithCapacity: COPIES * ROUNDS + 1];
  @autoreleasepool { [keep addObject: make()]; }
  for (int r = 0; r < ROUNDS; r++)
    {
      size_t before = mallinfo2().uordblks;
      for (int i = 0; i < COPIES; i++) @autoreleasepool { [keep addObject: make()]; }
      each[r] = (double)(mallinfo2().uordblks - before) / COPIES;
    }
  qsort(each, ROUNDS, sizeof *each, Less);
  return each[ROUNDS / 2];
}
static void Under(const char *what, double ceiling, id (^make)(void))
{
  double each = Each(make);
  printf("     %s: %.0f bytes (ceiling %.0f)\n", what, each, ceiling);
  Expect(what, each > 0 && each < ceiling);
}
#endif

static TRMarkupDocument *Doc(NSString *s) { return [TRMarkupDocument documentWithString: s name: @"f.trellis" error: NULL]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSRect r = NSMakeRect(0, 0, 100, 30);

#ifdef MEASURES
      Under("a node with its style", 3200, ^id { return [TRNode node]; });
      Under("a bare box", 4900, ^id { return [[TRBoxView alloc] initWithFrame: r]; });
      TRMarkupDocument *row = Doc(@"<row><label>Hello</label></row>");
      Under("a row with one label, laid out", 16000, ^id {
        TRBoxView *b = [TRLoader loadDocument: row owner: nil error: NULL];
        [b setFrameSize: NSMakeSize(300, 40)];
        [b layoutTrellis];
        return b;
      });
      /* What one more label adds: a template's rows are made of these. */
      TRMarkupDocument *five = Doc(@"<row><label>a</label><label>b</label><label>c</label><label>d</label><label>e</label></row>");
      Under("a row with five labels, laid out", 44000, ^id {
        TRBoxView *b = [TRLoader loadDocument: five owner: nil error: NULL];
        [b setFrameSize: NSMakeSize(300, 40)];
        [b layoutTrellis];
        return b;
      });
#endif

      TRStyle *ltr = [TRStyle styleWithDeclarations: @"margin: 1px 2px 3px 4px; padding-left: 5px; left: 6px" error: NULL];
      [ltr setMargin: TRPx(9) forEdge: TREdgeRight];
      Expect("a style with physical sides only has no right-to-left half", Pointer(ltr, "_rtl") == NULL && Pointer([ltr copy], "_rtl") == NULL);
      TRStyle *both = [TRStyle styleWithDeclarations: @"margin-inline-start: 7px; padding-inline-end: 3px" error: NULL];
      TRStyle *copy = [both copy];
      Expect("one with a logical side has, and so has its copy, its own",
             Pointer(both, "_rtl") != NULL && Pointer(copy, "_rtl") != NULL && Pointer(both, "_rtl") != Pointer(copy, "_rtl"));
      NSString *text = [both cssText];
      [copy applyDeclarations: @"margin-inline-start: 50px" error: NULL];
      Expect("...a change to the copy leaves the first as it was", [[both cssText] isEqual: text] && ![[copy cssText] isEqual: text]);

#ifdef GNUSTEP
      const char *tables[4] = { "_signatures", "_textCaches", "_appliedStyles", "_placed" };
      TRBoxView *box = [[TRBoxView alloc] initWithFrame: r];
      [box layoutTrellis];
      BOOL empty = YES, filled = YES;
      for (int i = 0; i < 4; i++) if (Pointer(box, tables[i]) != NULL) empty = NO;
      NSTextField *f = [[NSTextField alloc] initWithFrame: r];
      [f setStringValue: @"text"];
      [box addSubview: f];
      [box layoutTrellis];
      for (int i = 0; i < 4; i++) if (Pointer(box, tables[i]) == NULL) filled = NO;
      Expect("a box has no view tables until it lays out a subview", empty && filled);

      /* libobjc2 gives an object with an association a class of its own. */
      TRMarkupDocument *d = Doc(@"<row/>"), *asked = Doc(@"<row/>");
      Class plain = *(Class *)(__bridge void *)d;
      [TRLoader loadDocument: d owner: nil error: NULL];
      [TRLoader loadDocument: asked owner: nil options: [TRLoadOptions new] error: NULL];
      Expect("a document loaded without options has no association for them", *(Class *)(__bridge void *)d == plain);
      Expect("...and one loaded with options has", *(Class *)(__bridge void *)asked != plain);
#endif
    }
  printf("%s\n", gFail ? "FOOTPRINT FAIL" : "FOOTPRINT OK");
  return gFail ? 1 : 0;
}
