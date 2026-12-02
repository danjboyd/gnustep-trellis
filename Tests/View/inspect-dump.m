/* inspect-dump FILE W1 W2 ...: prints each TRLintFindingsForDocument
   finding as "S<width>\t<rule>\t<message>" for one call per width, then
   "M<width>\t..." for one call with every width. FILE's .sample.json is
   applied when present, and the viewport height is 900, as
   Tests/View/inspect-parity.py runs trellis-render. */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRInspect.h"

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      if (argc < 3) return 2;
      [NSApplication sharedApplication];
      NSString *path = [NSString stringWithUTF8String: argv[1]];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: path error: &err];
      if (doc == nil) { printf("PARSEFAIL\t%s\n", [[err localizedDescription] UTF8String]); return 0; }
      TRInspectOptions *o = [TRInspectOptions new];
      o.height = 900;
      NSData *sd = [NSData dataWithContentsOfFile:
        [[path stringByDeletingPathExtension] stringByAppendingPathExtension: @"sample.json"]];
      if (sd) o.sample = [NSJSONSerialization JSONObjectWithData: sd options: 0 error: NULL];
      NSMutableArray *widths = [NSMutableArray array];
      for (int i = 2; i < argc; i++) [widths addObject: @(atof(argv[i]))];
      for (NSNumber *w in widths)
        for (TRLintFinding *f in TRLintFindingsForDocument(doc, @[w], o))
          printf("S%g\t%s\t%s\n", f.width, [f.rule UTF8String], [f.message UTF8String]);
      for (TRLintFinding *f in TRLintFindingsForDocument(doc, widths, o))
        printf("M%g\t%s\t%s\n", f.width, [f.rule UTF8String], [f.message UTF8String]);
      printf("DONE\n");
    }
  return 0;
}
