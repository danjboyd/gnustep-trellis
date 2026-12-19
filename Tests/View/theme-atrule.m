/* @theme NAME { ... } (0.14): rules for the named themes only, matched
   without regard to case, in source order like @media. A document loaded
   under the running theme gets its block's sizes and not another
   theme's; the engine applies none without a theme name (trellis-lint);
   misplaced or malformed blocks are load errors. Mail asked for it: its
   Aqua touches under Gumdrop were set from code. Prints THEME-ATRULE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static TRMarkupElement *ElementWithId(TRMarkupDocument *doc, NSString *ident)
{
  for (TRMarkupElement *e in [doc allElements])
    if ([e.attributes[@"id"] isEqualToString: ident]) return e;
  return nil;
}

/* The declarations of an element's rules (and inline style), in cascade
   order, joined. */
static NSString *Joined(TRMarkupDocument *doc, NSString *ident)
{
  NSMutableArray *a = [NSMutableArray array];
  for (TRMatchedDeclarations *m in [doc rawDeclarationsForElement: ElementWithId(doc, ident)])
    if (m.line != 0) [a addObject: m.declarations];
  return [a componentsJoinedByString: @" | "];
}

static NSString *LoadError(NSString *css)
{
  NSError *err = nil;
  NSString *src = [NSString stringWithFormat: @"<column><style>%@</style><label id=\"a\">x</label></column>", css];
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  return doc ? nil : ([err localizedDescription] ?: @"(no message)");
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;

      /* The engine alone: which blocks apply for a given theme name. */
      NSString *css =
        @"#a { width: 40px }"
        @"@theme Gumdrop, WinUITheme { #a { width: 60px } #b:hover { width: 61px } }"
        @"@theme Adwaita { #a { width: 70px } }"
        @"#c { width: 20px }"
        @"@theme gumdrop { #c { width: 25px } }";
      NSString *src = [NSString stringWithFormat:
        @"<column><style>%@</style><label id=\"a\">a</label><label id=\"b\">b</label><label id=\"c\">c</label></column>", css];
      NSString *saved = [TRMarkupDocument activeThemeName];

      [TRMarkupDocument setActiveThemeName: nil];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
      if (doc == nil) { printf("FAIL parse: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      Expect("no theme name (trellis-lint): no @theme block applies", [Joined(doc, @"a") isEqualToString: @"width: 40px"]);

      [TRMarkupDocument setActiveThemeName: @"WINUITHEME"];
      doc = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
      Expect("a block naming several themes applies to each, without regard to case",
             [Joined(doc, @"a") isEqualToString: @"width: 40px | width: 60px"]);
      Expect("another theme's block doesn't apply", [Joined(doc, @"a") rangeOfString: @"70px"].location == NSNotFound);
      Expect(":hover inside @theme keeps its state condition",
             [[[[doc rawDeclarationsForElement: ElementWithId(doc, @"b")] lastObject] condition] rangeOfString: @"-tr-state: hover"].location != NSNotFound);

      [TRMarkupDocument setActiveThemeName: @"Gumdrop"];
      doc = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
      Expect("a @theme rule after a plain one of the same specificity wins (source order)",
             [Joined(doc, @"c") isEqualToString: @"width: 20px | width: 25px"]);
      [TRMarkupDocument setActiveThemeName: saved];

      /* Errors. */
      NSString *e1 = LoadError(@"@container (min-width: 10px) { @theme Gumdrop { #a { width: 1px } } }");
      Expect("@theme inside @container is a load error", e1 && [e1 rangeOfString: @"top level"].location != NSNotFound);
      NSString *e2 = LoadError(@"@theme Gumdrop { @theme Adwaita { #a { width: 1px } } }");
      Expect("@theme inside @theme is a load error", e2 && [e2 rangeOfString: @"top level"].location != NSNotFound);
      NSString *e3 = LoadError(@"@theme { #a { width: 1px } }");
      Expect("@theme without a name is a load error", e3 && [e3 rangeOfString: @"theme names"].location != NSNotFound);
      NSString *e4 = LoadError(@"@theme Gum drop { #a { width: 1px } }");
      Expect("names separated by spaces, not commas, are a load error", e4 && [e4 rangeOfString: @"theme names"].location != NSNotFound);
      NSString *e5 = LoadError(@"@themes Gumdrop { #a { width: 1px } }");
      Expect("@themes is still an unsupported at-rule", e5 && [e5 rangeOfString: @"unsupported at-rule"].location != NSNotFound);
      NSString *e6 = LoadError(@"@theme Gumdrop { #a { colour: red } }");
      Expect("a bad declaration inside @theme is reported", e6 != nil);

      /* Loaded under the running theme: its block sizes the label. */
      NSString *running = [TRRolePack activeThemeName];
      NSString *live = [NSString stringWithFormat:
        @"<column><style>"
        @"#a { width: 40px; height: 20px }"
        @"@theme %@ { #a { width: 90px } }"
        @"@theme NoSuchTheme { #a { width: 130px } }"
        @"</style><label id=\"a\">x</label></column>", [running uppercaseString]];
      TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: live name: @"l.trellis" error: &err]
                                      owner: nil error: &err];
      if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [b setFrame: NSMakeRect(0, 0, 300, 100)];
      [b layoutTrellis];
      NSView *a = [TRLoader viewWithIdentifier: @"a" inView: b];
      printf("     running theme %s; label width %g\n", [running UTF8String], NSWidth([a frame]));
      Expect("loaded under the running theme, its @theme block applies and another theme's doesn't",
             fabs(NSWidth([a frame]) - 90) < 0.5);
      Expect("the loader told the engine the running theme",
             [[TRMarkupDocument activeThemeName] isEqualToString: running]);

      printf(gFail ? "THEME-ATRULE FAIL\n" : "THEME-ATRULE OK\n");
    }
  return gFail ? 1 : 0;
}
