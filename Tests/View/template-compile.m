/* Compiled template styles (headless). <virtual> rows are copies of one
   template; TRLoader matches and parses each template element's style
   once and gives later copies a copy of the parsed style. Each copy must
   come out exactly as one built by parsing every time: the same CSS on
   every node (cssText), the same frames after layout, the same fonts and
   colours on the leaves. Covers classes, ids, a structural pseudo-class,
   var(), an @container rule, inline style= and text styling, for the
   first copy and for later ones. Prints TEMPLATECOMPILE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

extern BOOL gTRCompileTemplateStyles;
static int gFail = 0;

static NSString *const kSpec =
  @"<column>\n"
  @"  <virtual id=\"list\" template=\"row\">\n"
  @"    <template id=\"row\">\n"
  @"      <row class=\"r\"><label class=\"t first\">Name</label><label class=\"t\" id=\"val\">Value</label>\n"
  @"        <box class=\"chip\" style=\"padding: 3px\"><label class=\"c\">Tag</label></box></row>\n"
  @"    </template>\n"
  @"  </virtual>\n"
  @"</column>\n"
  @"<style>\n"
  @"  .r { --gap: 6px; gap: var(--gap); padding: 4px 8px; align-items: center; }\n"
  @"  .t { color: #336699; font-size: 12px; }\n"
  @"  .t:first-child { font-weight: bold; min-width: 80px; }\n"
  @"  #val { flex: 1 1 0; color: GrayText; }\n"
  @"  .chip { background-color: #eeeeee; border-radius: 6px; }\n"
  @"  .c { font-size: 10px; }\n"
  @"  @container (max-width: 300px) { .chip { display: none; } }\n"
  @"</style>\n";

/* Every node's CSS and frame, and every leaf's font and colour, in order. */
static void Describe(NSView *v, TRNode *n, NSMutableArray *out)
{
  TRRect f = n.layoutFrame;
  NSString *leaf = @"";
  if ([v isKindOfClass: [NSTextField class]])
    {
      NSTextField *t = (NSTextField *)v;
      leaf = [NSString stringWithFormat: @" font=%@/%.1f color=%@", [[t font] fontName], [[t font] pointSize],
               [[t textColor] description]];
    }
  [out addObject: [NSString stringWithFormat: @"%@ {%@} %.1f,%.1f %.1fx%.1f%@", NSStringFromClass([v class]),
                   n.style.cssText, f.x, f.y, f.width, f.height, leaf]];
  if ([v isKindOfClass: [TRBoxView class]])
    for (TRNode *c in n.children)
      if ([c.context isKindOfClass: [NSView class]]) Describe(c.context, c, out);
}

static NSArray *Copy(TRMarkupDocument *doc, TRMarkupElement *tmpl, CGFloat width)
{
  NSError *err = nil;
  TRBoxView *row = (TRBoxView *)[TRLoader instantiateTemplateElement: tmpl ofDocument: doc error: &err];
  if (row == nil) { printf("FAIL instantiate: %s\n", [[err localizedDescription] UTF8String]); gFail++; return @[]; }
  [row setFrame: NSMakeRect(0, 0, width, 30)];
  [row layoutTrellis];
  NSMutableArray *out = [NSMutableArray array];
  Describe(row, row.node, out);
  return out;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"tmpl.trellis" error: &err];
      if (doc == nil) { printf("FAIL parse: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      TRMarkupElement *tmpl = nil;
      for (TRMarkupElement *e in [doc allElements])
        if ([e.name isEqualToString: @"template"]) tmpl = e;
      for (NSNumber *w in @[ @480, @240 ])
        {
          CGFloat width = [w doubleValue];
          gTRCompileTemplateStyles = NO;
          NSArray *parsed = Copy(doc, tmpl, width);
          gTRCompileTemplateStyles = YES;
          NSArray *first = Copy(doc, tmpl, width), *later = Copy(doc, tmpl, width);
          BOOL same1 = [parsed isEqualToArray: first], same2 = [parsed isEqualToArray: later];
          /* The rules really applied: :first-child made the first label bold, and
             the @container rule hides the chip at 240 px only. */
          BOOL bold = [later count] > 1 && [later[1] rangeOfString: @"Bold"].location != NSNotFound;
          BOOL chipHidden = [later count] > 3 && [later[3] hasSuffix: @"0.0x0.0"];
          printf("%s at %.0f px: first label bold (:first-child), chip %s (@container)\n",
                 (bold && chipHidden == (width < 300)) ? "ok  " : "FAIL", width, chipHidden ? "hidden" : "shown");
          if (!(bold && chipHidden == (width < 300))) { gFail++; for (NSString *l in later) printf("   %s\n", [l UTF8String]); }
          printf("%s at %.0f px: compiled copies (first and later) match parsed ones (%lu nodes)\n",
                 (same1 && same2) ? "ok  " : "FAIL", width, (unsigned long)[parsed count]);
          if (!(same1 && same2))
            {
              gFail++;
              for (NSUInteger i = 0; i < MAX([parsed count], [later count]); i++)
                printf("   parsed %s\n   later  %s\n", i < [parsed count] ? [parsed[i] UTF8String] : "-",
                       i < [later count] ? [later[i] UTF8String] : "-");
            }
        }
    }
  printf(gFail ? "TEMPLATECOMPILE FAIL (%d)\n" : "TEMPLATECOMPILE OK\n", gFail);
  return gFail ? 1 : 0;
}
