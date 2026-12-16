/* What an app needs to show documents an agent writes (headless):
   - TRLoadOptions.allowedActions: an action outside the list is a load
     error (kind action, with its line) on a control, on a rich-text link
     and inside a component's body; listed actions load;
   - arg= on a control is readable as -tr_actionArgument;
   - isolatesElementErrors: a registered element or component that fails
     renders its <fallback> (or a placeholder) and the rest loads; the
     error is in boundaryErrors; off, the load fails as before;
   - TRTokensOnlyFindings: literal colours and spacing/type lengths are
     findings with their line; tokens, 0, keywords, percentages and system
     colour names are not; TRInspectOptions.tokensOnly adds them to the
     lint.
   Writes obj/gui-tests/tokens-bad.trellis for trellis-lint --tokens-only.
   Prints AGENTSAFE OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRInspect.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, copy) NSString *lastArg;
- (void)openMessage:(id)sender;
- (void)reply:(id)sender;
- (void)deleteEverything:(id)sender;
@end
@implementation Owner
- (void)openMessage:(id)sender { self.lastArg = [sender tr_actionArgument]; }
- (void)reply:(id)sender { (void)sender; }
- (void)deleteEverything:(id)sender { (void)sender; }
@end

static TRElementRegistry *Registry(void)
{
  TRElementRegistry *r = [TRElementRegistry new];
  [r registerElement: @"mail-card" props: @{@"id-ref": [TRProp string].required}
             factory: ^NSView *(TRElementContext *c, NSError **e) {
               (void)e;
               return TestLabel(c.props[@"id-ref"]);
             }];
  NSError *err = nil;
  [r registerComponentsFromString:
    @"<components>\n"
    @"  <component name=\"danger-row\"><row><button action=\"deleteEverything:\">Delete</button></row></component>\n"
    @"  <component name=\"two-slots\"><row><slot name=\"a\"/></row></component>\n"
    @"</components>\n" name: @"lib" error: &err];
  return r;
}

static NSError *Load(NSString *src, TRLoadOptions *o, TRBoxView **out)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"answer.trellis" error: &err];
  if (d == nil) return err;
  TRBoxView *b = [TRLoader loadDocument: d owner: [Owner new] options: o error: &err];
  if (out) *out = b;
  return b ? nil : err;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *r = Registry();
      NSSet *allowed = [NSSet setWithObjects: @"openMessage:", @"reply:", nil];

      /* 1. Action allow-list. */
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = r;
      o.allowedActions = allowed;
      Expect("listed actions load",
             Load(@"<column><button action=\"openMessage:\" arg=\"m-1\">Open</button><button action=\"reply:\">Reply</button></column>", o, NULL) == nil);
      NSError *e1 = Load(@"<column>\n  <button action=\"deleteEverything:\">Delete</button>\n</column>", o, NULL);
      Expect("an unlisted action on a control: action error at line 2",
             [e1.userInfo[TRMarkupErrorKindKey] isEqual: @"action"] && [e1.userInfo[TRMarkupErrorLineKey] integerValue] == 2
             && [[e1 localizedDescription] rangeOfString: @"not allowed here"].location != NSNotFound);
      NSError *e2 = Load(@"<column>\n\n  <label>See <a action=\"deleteEverything:\">this</a></label>\n</column>", o, NULL);
      Expect("an unlisted action on a rich-text link: action error",
             [e2.userInfo[TRMarkupErrorKindKey] isEqual: @"action"] && [e2.userInfo[TRMarkupErrorLineKey] integerValue] == 3);
      NSError *e3 = Load(@"<column>\n  <danger-row/>\n</column>", o, NULL);
      Expect("an unlisted action inside a component's body: the load fails, naming it",
             e3 != nil && [[e3 localizedDescription] rangeOfString: @"deleteEverything:"].location != NSNotFound);
      TRLoadOptions *open = [TRLoadOptions new];
      open.registry = r;
      Expect("no allow-list: the same component loads", Load(@"<column><danger-row/></column>", open, NULL) == nil);

      /* 2. arg= reaches the action. */
      TRMarkupDocument *ad = [TRMarkupDocument documentWithString:
        @"<column><button id=\"b\" no-outlet=\"yes\" action=\"openMessage:\" arg=\"m-1012\">Open</button></column>"
                                                               name: @"arg.trellis" error: NULL];
      Owner *owner = [Owner new];
      TRBoxView *ab = [TRLoader loadDocument: ad owner: owner options: o error: NULL];
      NSButton *btn = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: ab];
      [btn performClick: nil];
      Expect("arg= is the sender's -tr_actionArgument in the action",
             [[btn tr_actionArgument] isEqual: @"m-1012"] && [owner.lastArg isEqual: @"m-1012"]);

      /* 3. Error boundaries. */
      TRLoadOptions *iso = [TRLoadOptions new];
      iso.registry = r;
      iso.allowedActions = allowed;
      iso.isolatesElementErrors = YES;
      TRBoxView *bb = nil;
      NSError *e4 = Load(@"<column>\n"
                         @"  <label id=\"before\" no-outlet=\"yes\">Before</label>\n"
                         @"  <mail-card>\n"                                  /* missing required prop */
                         @"    <fallback><label id=\"fb\" no-outlet=\"yes\">Card unavailable</label></fallback>\n"
                         @"  </mail-card>\n"
                         @"  <danger-row/>\n"                                /* unlisted action in its body */
                         @"  <two-slots><label slot=\"nope\">x</label></two-slots>\n"   /* unknown slot */
                         @"  <label id=\"after\" no-outlet=\"yes\">After</label>\n"
                         @"</column>", iso, &bb);
      Expect("with boundaries the document loads despite three failing parts", e4 == nil && bb != nil);
      Expect("the rest of the document is there",
             [TRLoader viewWithIdentifier: @"before" inView: bb] && [TRLoader viewWithIdentifier: @"after" inView: bb]);
      Expect("a failing element shows its <fallback>", [TRLoader viewWithIdentifier: @"fb" inView: bb] != nil);
      Expect("each failure is in boundaryErrors (3)", [iso.boundaryErrors count] == 3);
      BOOL placeholder = NO;
      for (NSView *v in [bb subviews])
        for (NSView *k in [v subviews])
          if ([k isKindOfClass: [NSTextField class]] && [[(NSTextField *)k stringValue] hasSuffix: @"couldn't be shown"]) placeholder = YES;
      Expect("one without <fallback> shows a placeholder", placeholder);
      Expect("without boundaries the same document fails to load",
             Load(@"<column><mail-card><fallback><label>x</label></fallback></mail-card></column>", o, NULL) != nil);
      TRInspectOptions *io = [TRInspectOptions new];
      io.registry = r;
      io.allowedActions = allowed;
      NSArray *lf = TRLintFindingsForDocument([TRMarkupDocument documentWithString:
        @"<column>\n  <mail-card><fallback><label>x</label></fallback></mail-card>\n</column>" name: @"l" error: NULL], @[@400], io);
      Expect("the lint still reports the failure (no boundaries there)",
             [lf count] == 1 && [[lf[0] rule] isEqual: TRLintRuleProp]);

      /* 4. Tokens only. */
      NSString *bad =
        @"<column style=\"--space-2: 8px; --radius: 4px; --text-base: 13px; padding: var(--space-2); gap: 0\">\n"
        @"  <label class=\"t\">A</label>\n"
        @"  <label style=\"color: #ff0000; margin: 4px\">B</label>\n"
        @"  <label style=\"color: textColor; padding: 10%; background-color: transparent\">C</label>\n"
        @"</column>\n"
        @"<style>\n"
        @"  .t { color: red; font-size: calc(var(--text-base) * 1.2); border-radius: var(--radius); }\n"

        @"</style>\n";
      NSError *terr = nil;
      TRMarkupDocument *td = [TRMarkupDocument documentWithString: bad name: @"tokens.trellis" error: &terr];
      if (td == nil) printf("     parse: %s\n", [[terr localizedDescription] UTF8String]);
      NSArray *tf = TRTokensOnlyFindings(td);
      NSMutableArray *msgs = [NSMutableArray array];
      for (NSDictionary *f in tf) [msgs addObject: [NSString stringWithFormat: @"%@:%@", f[@"line"], f[@"message"]]];
      NSString *all = [msgs componentsJoinedByString: @" | "];
      printf("     token findings: %s\n", [all UTF8String]);
      Expect("tokens-only finds the literal colours and length (3: #ff0000, 4px, red)", [tf count] == 3
             && [all rangeOfString: @"#ff0000"].location != NSNotFound && [all rangeOfString: @"4px"].location != NSNotFound
             && [all rangeOfString: @"colour name red"].location != NSNotFound);
      Expect("tokens, 0, %, system colour names, transparent and calc of tokens are not findings",
             [all rangeOfString: @"textColor"].location == NSNotFound && [all rangeOfString: @"10%"].location == NSNotFound
             && [all rangeOfString: @"calc"].location == NSNotFound && [all rangeOfString: @"--space-2"].location == NSNotFound);
      Expect("inline findings carry their element's line (3)", [all rangeOfString: @"3:color"].location != NSNotFound);
      TRInspectOptions *to = [TRInspectOptions new];
      to.tokensOnly = YES;
      int tokenFindings = 0;
      for (TRLintFinding *f in TRLintFindingsForDocument(td, @[@400], to))
        if ([f.rule isEqual: TRLintRuleToken]) tokenFindings++;
      Expect("TRInspectOptions.tokensOnly adds them to the lint", tokenFindings == 3);
      [[NSFileManager defaultManager] createDirectoryAtPath: @"obj/gui-tests" withIntermediateDirectories: YES
                                                 attributes: nil error: NULL];
      [bad writeToFile: @"obj/gui-tests/tokens-bad.trellis" atomically: YES encoding: NSUTF8StringEncoding error: NULL];
    }
  printf("%s\n", gFail ? "AGENTSAFE FAIL" : "AGENTSAFE OK");
  return gFail ? 1 : 0;
}
