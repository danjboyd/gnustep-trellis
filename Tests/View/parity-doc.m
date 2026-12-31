/* docs/swiftui-parity.md (headless): every example loads and lays out,
   and so does the component. (scripts/check-parity-doc.sh lints them;
   some mistakes only loading finds.) */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  if (!ok) gFail++;
}

static NSString *Try(NSString *markup, NSString *name, TRElementRegistry *registry, id model)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: name error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = model;
  o.registry = registry;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) return [err localizedDescription] ?: @"no view";
  [b setFrame: NSMakeRect(0, 0, 800, 600)];
  [b layoutTrellis];
  return nil;
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSString *doc = [NSString stringWithContentsOfFile: @"docs/swiftui-parity.md" encoding: NSUTF8StringEncoding error: NULL];
    TRElementRegistry *r = [TRElementRegistry new];
    [r registerFormatter: ^id(id v) { return [v description]; } forName: @"day"];   /* the app's, in the doc */
    NSUInteger line = 0, n = 0, loaded = 0;
    for (NSString *l in [doc componentsSeparatedByString: @"\n"])
      {
        line++;
        if (![l hasPrefix: @"|"]) continue;
        NSArray *parts = [l componentsSeparatedByString: @"`"];
        for (NSUInteger i = 1; i < [parts count]; i += 2)
          {
            /* An example, not an element's name: it closes. */
            NSString *p = parts[i];
            if (![p hasPrefix: @"<"] || !([p hasSuffix: @"/>"] || ([p hasSuffix: @">"] && [p rangeOfString: @"</"].location != NSNotFound))) continue;
            n++;
            NSString *why = Try([p hasPrefix: @"<column size-window="] ? p : [NSString stringWithFormat: @"<column>%@</column>", p],   /* that one is a root */
                                [NSString stringWithFormat: @"line %lu", (unsigned long)line], r, [NSMutableDictionary dictionary]);
            if (why) Expect([NSString stringWithFormat: @"%@", why], NO);
            else loaded++;
          }
      }
    Expect([NSString stringWithFormat: @"%lu of %lu examples load", (unsigned long)loaded, (unsigned long)n], n > 50 && loaded == n);

    NSRange from = [doc rangeOfString: @"```xml\n"];
    NSRange to = from.length ? [doc rangeOfString: @"```" options: 0 range: NSMakeRange(NSMaxRange(from), [doc length] - NSMaxRange(from))] : from;
    NSString *file = [NSTemporaryDirectory() stringByAppendingPathComponent: [[NSProcessInfo processInfo] globallyUniqueString]];
    if (to.length)
      [[doc substringWithRange: NSMakeRange(NSMaxRange(from), to.location - NSMaxRange(from))]
        writeToFile: file atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    NSError *err = nil;
    BOOL ok = [r registerComponentsFromFile: file error: &err];
    [[NSFileManager defaultManager] removeItemAtPath: file error: NULL];
    Expect([NSString stringWithFormat: @"the component registers %@", err ? [err localizedDescription] : @""], ok);
    NSString *why = ok ? Try(@"<column><x-section title=\"Filters\"><label>Late only</label></x-section></column>", @"use", r, nil) : @"";
    Expect([NSString stringWithFormat: @"...and loads %@", why ?: @""], why == nil);
    printf("PARITY-DOC %s\n", gFail ? "FAIL" : "OK");
  }
  return gFail != 0;
}
