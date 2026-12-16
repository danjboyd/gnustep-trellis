/* App-defined elements (TRElementRegistry, headless):
   - a registered element is built by its factory with checked, typed
     props and defaults; id binds the outlet, class/style apply;
   - every rejection (unknown or disallowed element, missing, unknown or
     invalid prop, children in a leaf element, a factory that fails)
     is a load error with its kind and line, and a lint finding;
   - allowedElements with a name that is neither built in nor registered
     raises;
   - template copies made after the load use the load's registry;
   - under TRLintFindingsForDocument the factory runs with isInspecting
     and no owner;
   - the schema survives a JSON round trip, with ranges and descriptions.
   Writes obj/gui-tests/registry-schema.json and registry-bad.trellis for
   the trellis-lint --schema check in check-gui. Prints REGISTRY OK. */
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
@property (nonatomic, strong) NSView *needsMe;
- (void)openThread:(id)sender;
@end
@implementation Owner
- (void)openThread:(id)sender { (void)sender; }
@end

static NSDictionary *gLastProps;
static id gLastOwner;
static BOOL gLastInspecting;
static int gFactoryCalls;

static TRElementRegistry *Registry(void)
{
  TRElementRegistry *r = [TRElementRegistry new];
  [r registerElement: @"mail-lane"
               props: @{
                 @"kind": [[TRProp enumOf: @[@"needs-me", @"fyi", @"auto-read", @"junk-review", @"trashed"]].required
                            describedAs: @"Which lane: drives styling and default actions"],
                 @"title": [TRProp string].required,
                 @"items": [TRProp keyPath].required,
                 @"folded": [TRProp boolean: NO],
                 @"key": [TRProp string],
                 @"density": [TRProp enumOf: @[@"comfortable", @"compact"] default: @"comfortable"],
                 @"columns": [TRProp listOf: @[@"from", @"subject", @"date", @"reason"]],
                 @"limit": [TRProp numberFrom: 1 to: 50 default: 20] }
             factory: ^NSView *(TRElementContext *ctx, NSError **error) {
               (void)error;
               gFactoryCalls++;
               gLastProps = ctx.props;
               gLastOwner = ctx.owner;
               gLastInspecting = ctx.isInspecting;
               NSTextField *t = TestLabel(ctx.props[@"title"]);
               return t;
             }];
  [r setSummary: @"A lane of threads, with a virtual list inside" forElement: @"mail-lane"];
  [r registerElement: @"undo-bar" props: @{@"batch": [TRProp keyPath]}
             factory: ^NSView *(TRElementContext *ctx, NSError **error) {
               (void)ctx;
               if (error) *error = [NSError errorWithDomain: @"Test" code: 1
                                                   userInfo: @{NSLocalizedDescriptionKey: @"no undo batch store"}];
               return nil;
             }];
  NSError *err = nil;
  BOOL ok = [r registerElement: @"lane-group" props: @{} acceptsChildren: YES
                       factory: ^NSView *(TRElementContext *ctx, NSError **error) {
                         (void)ctx; (void)error;
                         return [[TRBoxView alloc] initWithStyle: @"flex-direction: column; gap: 4px"];
                       } error: &err];
  Expect("register an element that accepts children", ok);
  return r;
}

static NSError *LoadError(NSString *src, TRLoadOptions *o)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"plan.trellis" error: &err];
  if (d == nil) return err;
  TRBoxView *b = [TRLoader loadDocument: d owner: [Owner new] options: o error: &err];
  return b ? nil : err;
}

static void ExpectRejected(const char *what, NSString *src, TRLoadOptions *o, NSString *kind, NSInteger line,
                           NSString *phrase)
{
  NSError *e = LoadError(src, o);
  NSString *msg = [e localizedDescription] ?: @"(loaded)";
  BOOL ok = e != nil && (kind == nil ? e.userInfo[TRMarkupErrorKindKey] == nil
                                     : [e.userInfo[TRMarkupErrorKindKey] isEqualToString: kind])
            && [e.userInfo[TRMarkupErrorLineKey] integerValue] == line
            && [msg rangeOfString: phrase].location != NSNotFound;
  if (!ok) printf("     got: kind %s line %s: %s\n", [[e.userInfo[TRMarkupErrorKindKey] description] UTF8String],
                  [[e.userInfo[TRMarkupErrorLineKey] description] UTF8String], [msg UTF8String]);
  Expect(what, ok);
}

int main(int argc, const char **argv)
{
  (void)argc; (void)argv;
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *r = Registry();
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = r;

      /* 1. A registered element, built. */
      NSString *good =
        @"<column>\n"
        @"  <mail-lane id=\"needsMe\" class=\"lane\" style=\"width: 200px\" kind=\"needs-me\" title=\"Needs Me\"\n"
        @"             items=\"lanes.needsMe.threads\" columns=\"from, subject\" limit=\"5\"/>\n"
        @"</column>\n";
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *gd = [TRMarkupDocument documentWithString: good name: @"good.trellis" error: &err];
      TRBoxView *box = [TRLoader loadDocument: gd owner: owner options: o error: &err];
      if (box == nil) printf("     load error: %s\n", [[err localizedDescription] UTF8String]);
      Expect("a document with a registered element loads", box != nil);
      Expect("the factory gets typed props",
             [gLastProps[@"kind"] isEqual: @"needs-me"] && [gLastProps[@"items"] isEqual: @"lanes.needsMe.threads"]
             && [gLastProps[@"columns"] isEqual: (@[@"from", @"subject"])] && [gLastProps[@"limit"] doubleValue] == 5);
      Expect("defaults fill in (folded no, density comfortable); absent optional props are absent",
             [gLastProps[@"folded"] isEqual: @NO] && [gLastProps[@"density"] isEqual: @"comfortable"]
             && gLastProps[@"key"] == nil);
      Expect("common attributes are not props", gLastProps[@"class"] == nil && gLastProps[@"id"] == nil);
      Expect("the factory gets the owner, not inspecting", gLastOwner == owner && !gLastInspecting);
      Expect("id binds the factory's view as the owner's outlet", [owner.needsMe isKindOfClass: [NSTextField class]]);
      [box setFrame: NSMakeRect(0, 0, 400, 100)];
      [box layoutTrellis];
      Expect("style applies to the factory's view (width: 200px)", NSWidth([owner.needsMe frame]) == 200);

      /* 2. Rejections, each with its kind and line. */
      ExpectRejected("unknown element", @"<column>\n  <mail-lan kind=\"fyi\"/>\n</column>\n", o, @"element", 2,
                     @"unknown element <mail-lan>");
      ExpectRejected("missing required prop", @"<column>\n\n  <mail-lane kind=\"fyi\" items=\"a.b\"/>\n</column>\n", o, @"prop", 3,
                     @"missing required prop title");
      ExpectRejected("unknown prop", @"<column>\n  <mail-lane kind=\"fyi\" titel=\"x\" title=\"x\" items=\"a\"/>\n</column>\n", o,
                     @"prop", 2, @"unknown prop \"titel\"");
      ExpectRejected("bad enum value", @"<column>\n  <mail-lane kind=\"needs_me\" title=\"x\" items=\"a\"/>\n</column>\n", o,
                     @"prop", 2, @"use needs-me, fyi, auto-read, junk-review or trashed");
      ExpectRejected("bad boolean", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" folded=\"maybe\"/>\n</column>\n", o,
                     @"prop", 2, @"use yes or no");
      ExpectRejected("bad key path", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"lanes..x\"/>\n</column>\n", o,
                     @"prop", 2, @"not a key path");
      ExpectRejected("number out of range", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" limit=\"100000\"/>\n</column>\n", o,
                     @"prop", 2, @"use a number from 1 to 50");
      ExpectRejected("not a number", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" limit=\"ten\"/>\n</column>\n", o,
                     @"prop", 2, @"not a number");
      ExpectRejected("bad list item", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" columns=\"from,size\"/>\n</column>\n", o,
                     @"prop", 2, @"size is not one of from, subject, date, reason");
      ExpectRejected("list item twice", @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" columns=\"from,from\"/>\n</column>\n", o,
                     @"prop", 2, @"from is listed twice");
      ExpectRejected("children in a leaf element",
                     @"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\"><label>x</label></mail-lane>\n</column>\n", o,
                     @"element", 2, @"has no children");
      ExpectRejected("a factory that fails (its message, rule build)", @"<column>\n  <row/>\n  <undo-bar batch=\"undo.last\"/>\n</column>\n", o,
                     nil, 3, @"no undo batch store");
      NSError *ce = LoadError(@"<column>\n  <lane-group>\n    <label id=\"x\" no-outlet=\"yes\">In a group</label>\n  </lane-group>\n</column>\n", o);
      Expect("an element that accepts children builds them into its box", ce == nil);

      /* 3. The allow-list. */
      TRLoadOptions *ao = [TRLoadOptions new];
      ao.registry = r;
      ao.allowedElements = [r.elementNames setByAddingObjectsFromArray: @[@"column", @"row", @"label"]];
      ExpectRejected("a built-in element outside the allow-list", @"<column>\n  <label>ok</label>\n  <button>no</button>\n</column>\n", ao,
                     @"element", 3, @"<button> is not allowed here");
      Expect("an allowed document loads",
             LoadError(@"<column>\n  <label>ok</label>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\"/>\n</column>\n", ao) == nil);
      BOOL raised = NO;
      @try { ao.allowedElements = [NSSet setWithObjects: @"column", @"mail-lan", nil]; }
      @catch (NSException *x) { raised = [[x name] isEqualToString: NSInvalidArgumentException]; }
      Expect("allowedElements with an unknown name raises", raised);
      raised = NO;
      TRLoadOptions *late = [TRLoadOptions new];
      late.allowedElements = [NSSet setWithObjects: @"column", nil];
      @try { late.registry = r; }
      @catch (NSException *x) { raised = YES; }
      Expect("setting the registry after a valid allow-list doesn't raise", !raised);
      raised = NO;
      @try { [r registerElement: @"label" props: @{} factory: ^NSView *(TRElementContext *c, NSError **e) { (void)c; (void)e; return nil; }]; }
      @catch (NSException *x) { raised = YES; }
      Expect("registering a built-in name raises", raised);
      NSError *re = nil;
      Expect("a prop named like a common attribute is refused",
             ![r registerElement: @"x-y" props: @{@"class": [TRProp string]} acceptsChildren: NO
                         factory: ^NSView *(TRElementContext *c, NSError **e) { (void)c; (void)e; return nil; } error: &re]
             && re != nil);

      /* 4. Template copies made after the load use its registry. */
      NSString *tsrc =
        @"<column>\n"
        @"  <virtual id=\"list\" no-outlet=\"yes\" template=\"row\">\n"
        @"    <template id=\"row\"><mail-lane kind=\"fyi\" title=\"From a template\" items=\"a\"/></template>\n"
        @"  </virtual>\n"
        @"</column>\n";
      TRMarkupDocument *td = [TRMarkupDocument documentWithString: tsrc name: @"t.trellis" error: &err];
      TRBoxView *tb = [TRLoader loadDocument: td owner: nil options: o error: &err];
      gFactoryCalls = 0;
      TRMarkupElement *tmpl = td.root.children[0].children[0];
      NSView *copy = tb ? [TRLoader instantiateTemplateElement: tmpl ofDocument: td error: &err] : nil;
      if (copy == nil) printf("     template: tb %d err %s\n", tb != nil, [[err localizedDescription] UTF8String]);
      Expect("a template copy built later uses the load's registry",
             copy != nil && gFactoryCalls == 1 && [[(NSTextField *)copy stringValue] isEqual: @"From a template"]);

      /* 5. Lint and inspecting. */
      TRInspectOptions *io = [TRInspectOptions new];
      io.registry = r;
      io.ownerClass = [Owner class];
      NSArray *ok = TRLintFindingsForDocument(gd, @[@400], io);
      Expect("lint of a valid plan: the factory ran inspecting, with no owner",
             gLastInspecting && gLastOwner == nil);
      (void)ok;
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString:
        @"<column>\n  <mail-lane id=\"needsMe\" kind=\"fyi\" title=\"x\" items=\"a\" folded=\"perhaps\"/>\n</column>\n"
                                                                name: @"bad.trellis" error: &err];
      NSArray *bf = TRLintFindingsForDocument(bd, @[@400], io);
      Expect("lint of a bad prop: one prop finding at line 2",
             [bf count] == 1 && [[bf[0] rule] isEqualToString: TRLintRuleProp] && [bf[0] line] == 2);
      NSData *png = [TRSnapshot PNGForDocument: gd width: 300 appearance: TRSnapshotAppearanceCurrent options: io error: &err];
      Expect("a snapshot draws registered elements", png != nil);

      /* 6. The schema, as JSON and back. */
      NSData *sj = [r schemaJSONWithAllowedElements: ao.allowedElements];
      id json = [NSJSONSerialization JSONObjectWithData: sj options: 0 error: NULL];
      TRElementSchema *back = [TRElementSchema schemaWithJSONObject: json error: &err];
      Expect("the schema survives a JSON round trip", back != nil && [[back JSONObject] isEqual: json]);
      NSDictionary *lane = json[@"elements"][@"mail-lane"];
      Expect("the schema has descriptions and ranges",
             [lane[@"description"] length] > 0 && [lane[@"props"][@"kind"][@"description"] length] > 0
             && [lane[@"props"][@"limit"][@"min"] doubleValue] == 1 && [lane[@"props"][@"limit"][@"max"] doubleValue] == 50
             && [lane[@"props"][@"kind"][@"required"] boolValue] && [json[@"allowed"] containsObject: @"label"]);
      /* For check-gui's trellis-lint --schema run. */
      [[NSFileManager defaultManager] createDirectoryAtPath: @"obj/gui-tests" withIntermediateDirectories: YES
                                                 attributes: nil error: NULL];
      [sj writeToFile: @"obj/gui-tests/registry-schema.json" atomically: YES];
      [@"<column>\n  <mail-lane kind=\"fyi\" title=\"x\" items=\"a\" folded=\"perhaps\"/>\n  <button>no</button>\n"
       @"  <mail-lane kind=\"fyi\" items=\"a\"/>\n</column>\n"
        writeToFile: @"obj/gui-tests/registry-bad.trellis" atomically: YES encoding: NSUTF8StringEncoding error: NULL];

      printf("%s\n", gFail ? "REGISTRY FAIL" : "REGISTRY OK");
    }
  return gFail ? 1 : 0;
}
