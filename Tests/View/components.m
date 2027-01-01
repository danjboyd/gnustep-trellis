/* Components defined as data (TRElementRegistry
   -registerComponentsFromString:..., headless):
   - {prop} substitution in text and attributes (escaped), defaults,
     {{ }} for literal braces;
   - named slots filled by the use site's children (styled by the using
     document), the unnamed slot, a slot's default content;
   - a component using another component;
   - the body root's own style kept under the use site's class/style;
   - ids inside a body are not outlets; its actions reach the owner;
   - errors: unknown slot, missing required prop, and library definitions
     that don't check (two bodies, a leaf body, a bad prop, a slot twice);
   - the schema JSON lists components with props and description; the
     lint and snapshots expand them;
   - a body is parsed once and copied per use: each copy is the document
     the text path (props put in the markup, then parsed) gives, element
     for element and declaration for declaration, errors included.
   Prints COMPONENTS OK. */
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
@property (nonatomic, strong) NSView *from;     /* an id inside the component: must NOT be bound */
@property (nonatomic, strong) NSView *rowOne;   /* the use site's id: bound */
@property (nonatomic) int opened;
- (void)openThread:(id)sender;
@end
@implementation Owner
- (void)openThread:(id)sender { (void)sender; self.opened++; }
@end

static NSString *const kLibrary =
  @"<components>\n"
  @"  <component name=\"mail-row\" description=\"One thread in a lane\">\n"
  @"    <prop name=\"from\" type=\"string\" required=\"yes\" description=\"Who wrote\"/>\n"
  @"    <prop name=\"subject\" type=\"string\" default=\"(no subject)\"/>\n"
  @"    <prop name=\"density\" type=\"enum\" values=\"comfortable, compact\" default=\"comfortable\"/>\n"
  @"    <prop name=\"unread\" type=\"boolean\" default=\"no\"/>\n"
  @"    <row class=\"mail-row {density}\">\n"
  @"      <label id=\"from\" class=\"from\">{from}</label>\n"
  @"      <label id=\"subject\">{subject} [{unread}] {{literal}}</label>\n"
  @"      <button id=\"open\" action=\"openThread:\">Open</button>\n"
  @"      <slot name=\"actions\"/>\n"
  @"      <slot name=\"empty\"><label id=\"empty-default\">Nothing here.</label></slot>\n"
  @"    </row>\n"
  @"  </component>\n"
  @"  <component name=\"mail-list\">\n"
  @"    <prop name=\"title\" type=\"string\"/>\n"
  @"    <column class=\"comp\">\n"
  @"      <label id=\"title\">{title}</label>\n"
  @"      <mail-row from=\"Inner\" subject=\"From a nested component\"/>\n"
  @"      <slot/>\n"
  @"    </column>\n"
  @"  </component>\n"
  @"</components>\n"
  @"<style>\n"
  @"  .mail-row { gap: 6px; padding: 4px; }\n"
  @"  .compact { padding: 1px; }\n"
  @"  .from { width: 80px; }\n"
  @"  .comp { gap: 2px; }\n"
  @"</style>\n";

@interface TRElementRegistry (TRComponentCopies)
- (TRMarkupDocument *)tr_documentForComponent:(NSString *)name props:(NSDictionary *)props error:(NSError **)error;
@end
extern BOOL gTRParseComponentsOnce;

/* Every element: name, attributes in order, content, and the cascade. */
static void DescribeElement(TRMarkupDocument *d, TRMarkupElement *e, NSMutableString *out)
{
  [out appendFormat: @"<%@", e.name];
  for (NSString *a in e.attributeOrder) [out appendFormat: @" %@=[%@]", a, e.attributes[a]];
  [out appendString: @">"];
  for (TRMatchedDeclarations *m in [d declarationsForElement: e])
    [out appendFormat: @"{%@|%@}", m.declarations, m.condition ?: @""];
  [out appendFormat: @"vars%@", [d customPropertiesForElement: e]];
  [out appendFormat: @"text[%@]", e.text];
  for (id c in e.content)
    {
      if ([c isKindOfClass: [TRMarkupElement class]]) DescribeElement(d, c, out);
      else [out appendFormat: @"\"%@\"", c];
    }
  [out appendFormat: @"</%@>", e.name];
}

static NSString *DescribeUse(TRElementRegistry *r, NSString *name, NSDictionary *props, BOOL once)
{
  gTRParseComponentsOnce = once;
  NSError *err = nil;
  TRMarkupDocument *d = [r tr_documentForComponent: name props: props error: &err];
  gTRParseComponentsOnce = YES;
  if (d == nil) return [@"error: " stringByAppendingString: [err localizedDescription] ?: @"(none)"];
  NSMutableString *out = [NSMutableString string];
  DescribeElement(d, d.root, out);
  return out;
}

static NSView *Find(NSView *root, NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: root]; }

static NSError *LoadError(TRElementRegistry *r, NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"use.trellis" error: &err];
  if (d == nil) return err;
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = r;
  return [TRLoader loadDocument: d owner: nil options: o error: &err] ? nil : err;
}

static void ExpectLibraryError(const char *what, NSString *lib, NSString *phrase)
{
  TRElementRegistry *r = [TRElementRegistry new];
  NSError *err = nil;
  BOOL ok = [r registerComponentsFromString: lib name: @"lib.trellis" error: &err];
  BOOL good = !ok && [[err localizedDescription] rangeOfString: phrase].location != NSNotFound;
  if (!good) printf("     got: %s\n", ok ? "registered" : [[err localizedDescription] UTF8String]);
  Expect(what, good);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *r = [TRElementRegistry new];
      NSError *err = nil;
      BOOL reg = [r registerComponentsFromString: kLibrary name: @"lib.trellis" error: &err];
      if (!reg) printf("     %s\n", [[err localizedDescription] UTF8String]);
      Expect("a component library registers", reg && [r.componentNames isEqual: ([NSSet setWithObjects: @"mail-row", @"mail-list", nil])]);

      NSString *use =
        @"<column>\n"
        @"  <mail-row id=\"rowOne\" class=\"lane-row\" from=\"Ada &amp; Bo &lt;club&gt;\" density=\"compact\">\n"
        @"    <button id=\"reply\" no-outlet=\"yes\" slot=\"actions\" class=\"wide\">Reply</button>\n"
        @"  </mail-row>\n"
        @"  <mail-list id=\"list\" no-outlet=\"yes\" title=\"Lane\">\n"
        @"    <label id=\"extra\" no-outlet=\"yes\" class=\"wide\">Added to the unnamed slot</label>\n"
        @"  </mail-list>\n"
        @"</column>\n"
        @"<style> .wide { width: 150px; } .lane-row { background-color: #eeeeee; } </style>\n";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: use name: @"use.trellis" error: &err];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = r;
      Owner *owner = [Owner new];
      TRBoxView *box = [TRLoader loadDocument: doc owner: owner options: o error: &err];
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      Expect("a document using components loads", box != nil);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 600, 300)];
      [box layoutTrellis];

      NSTextField *from = (NSTextField *)Find(box, @"from");
      NSTextField *subject = (NSTextField *)Find(box, @"subject");
      Expect("{prop} in text, escaped values come through as text", [[from stringValue] isEqual: @"Ada & Bo <club>"]);
      Expect("defaults and {{ }}: subject text", [[subject stringValue] isEqual: @"(no subject) [no] {literal}"]);
      Expect("library style applies inside the body (.from width 80)", TestIs(NSWidth([from frame]), 80));
      NSView *reply = Find(box, @"reply");
      Expect("a named slot takes the use site's child, styled by the using document (.wide 150)",
             reply != nil && TestIs(NSWidth([reply frame]), 150));
      Expect("an unfilled slot keeps its default content", Find(box, @"empty-default") != nil);
      NSView *extra = Find(box, @"extra");
      Expect("the unnamed slot takes children without slot=", extra != nil && TestIs(NSWidth([extra frame]), 150));
      NSView *innerFrom = nil;
      NSView *list = Find(box, @"list");
      innerFrom = list ? Find(list, @"from") : nil;
      Expect("a component used inside a component expands",
             [innerFrom isKindOfClass: [NSTextField class]] && [[(NSTextField *)innerFrom stringValue] isEqual: @"Inner"]);
      TRBoxView *rowOne = (TRBoxView *)Find(box, @"rowOne");
      TRStyle *rs = [box nodeForSubview: rowOne].style;
      NSString *css = [rs cssText];
      Expect("the use site's class adds to the body root's own style (padding from .compact, background from .lane-row)",
             [css rangeOfString: @"background"].location != NSNotFound && [css rangeOfString: @"padding"].location != NSNotFound);
      if ([css length] && [css rangeOfString: @"background"].location == NSNotFound) printf("     css: %s\n", [css UTF8String]);
      Expect("ids inside a body are not outlets; the use site's id is", owner.from == nil && owner.rowOne == rowOne);
      NSButton *open = (NSButton *)Find(box, @"open");
      [open performClick: nil];
      Expect("an action in the body reaches the owner", owner.opened == 1);
      [w close];

      /* A filled slot drops its default content. */
      {
        TRMarkupDocument *d2 = [TRMarkupDocument documentWithString:
          @"<column><mail-row from=\"x\"><label id=\"mine\" no-outlet=\"yes\" slot=\"empty\">Mine</label></mail-row></column>"
                                                               name: @"fill.trellis" error: &err];
        TRBoxView *b2 = [TRLoader loadDocument: d2 owner: nil options: o error: &err];
        Expect("a filled slot replaces its default content",
               b2 != nil && Find(b2, @"mine") != nil && Find(b2, @"empty-default") == nil);
      }

      /* Errors at the use site. */
      NSError *e1 = LoadError(r, @"<column>\n  <mail-row from=\"x\"><label slot=\"nope\">x</label></mail-row>\n</column>\n");
      Expect("unknown slot: element error at its line",
             [e1.userInfo[TRMarkupErrorKindKey] isEqual: @"element"] && [e1.userInfo[TRMarkupErrorLineKey] integerValue] == 2);
      NSError *e2 = LoadError(r, @"<column>\n  <mail-row subject=\"x\"/>\n</column>\n");
      Expect("missing required prop: prop error",
             [e2.userInfo[TRMarkupErrorKindKey] isEqual: @"prop"] && [[e2 localizedDescription] rangeOfString: @"from"].location != NSNotFound);
      NSError *e3 = LoadError(r, @"<column>\n  <mail-row from=\"x\" density=\"huge\"/>\n</column>\n");
      Expect("bad enum value on a component: prop error", [e3.userInfo[TRMarkupErrorKindKey] isEqual: @"prop"]);

      /* Library definitions that don't check. */
      ExpectLibraryError("two body elements",
        @"<components><component name=\"a-b\"><row/><row/></component></components>", @"more than one body element");
      ExpectLibraryError("a leaf body",
        @"<components><component name=\"a-b\"><label>x</label></component></components>", @"one <column>, <row> or <box>");
      ExpectLibraryError("a bad prop type",
        @"<components><component name=\"a-b\"><prop name=\"x\" type=\"colour\"/><row/></component></components>", @"valid type");
      ExpectLibraryError("a slot named twice",
        @"<components><component name=\"a-b\"><row><slot name=\"s\"/><slot name=\"s\"/></row></component></components>", @"used twice");
      ExpectLibraryError("a built-in name",
        @"<components><component name=\"label\"><row/></component></components>", @"built-in");

      /* Schema and lint. */
      NSData *sj = [r schemaJSONWithAllowedElements: nil];
      NSDictionary *json = [NSJSONSerialization JSONObjectWithData: sj options: 0 error: NULL];
      NSDictionary *row = json[@"elements"][@"mail-row"];
      Expect("the schema lists the component with props, description and children",
             [row[@"description"] isEqual: @"One thread in a lane"] && [row[@"props"][@"from"][@"required"] boolValue]
             && [row[@"children"] boolValue]);
      TRInspectOptions *io = [TRInspectOptions new];
      io.registry = r;
      NSArray *fs = TRLintFindingsForDocument(doc, @[@600], io);
      int structural = 0;
      for (TRLintFinding *f in fs)
        if ([f.rule isEqual: TRLintRuleElement] || [f.rule isEqual: TRLintRuleProp] || [f.rule isEqual: TRLintRuleBuild]) structural++;
      Expect("the lint expands components (no element/prop/build findings)", structural == 0);
      NSData *png = [TRSnapshot PNGForDocument: doc width: 500 appearance: TRSnapshotAppearanceCurrent options: io error: &err];
      Expect("a snapshot draws components", png != nil);
    }
  @autoreleasepool
    {
      /* Parsed once, copied per use: the same document as the text path. */
      TRElementRegistry *r = [TRElementRegistry new];
      NSError *err = nil;
      NSString *lib =
        @"<components>\n"
        @"  <component name=\"msg\">\n"
        @"    <prop name=\"from\" type=\"string\"/><prop name=\"tone\" type=\"string\" default=\"plain\"/>\n"
        @"    <prop name=\"count\" type=\"number\"/><prop name=\"flag\" type=\"boolean\"/><prop name=\"tags\" type=\"string\"/>\n"
        @"    <row class=\"msg {tone}\" title=\"{from} ({count})\">\n"
        @"      <label class=\"from\">{from} &amp; co {{literal}} {from}</label>\n"
        @"      <label class=\"n\">{count} {flag} {tags}</label>\n"
        @"      <box class=\"chip\"><label>Tag</label></box>\n"
        @"      <slot name=\"extra\"><label>Default</label></slot>\n"
        @"    </row>\n"
        @"  </component>\n"
        @"  <component name=\"plain\"><prop name=\"t\" type=\"string\"/>\n"
        @"    <column class=\"p\"><label class=\"x\">{t}</label><label>{ not a prop</label></column>\n"
        @"  </component>\n"
        @"</components>\n"
        @"<style>\n"
        @"  .msg { --pad: 4px; gap: 6px; padding: var(--pad); }\n"
        @"  .msg.loud { --pad: 8px; font-weight: bold; }\n"
        @"  .msg.broken { width: var(--nope); }\n"
        @"  .msg > .from:first-child { color: #224466; }\n"
        @"  .chip { padding: 1px 6px; border-radius: 6px; }\n"
        @"  .x { color: GrayText; }\n"
        @"  @container (max-width: 300px) { .chip { display: none; } }\n"
        @"</style>\n";
      BOOL reg = [r registerComponentsFromString: lib name: @"copies.trellis" error: &err];
      if (!reg) printf("     %s\n", [[err localizedDescription] UTF8String]);
      NSArray *uses = @[
        @[@"msg", @{@"from": @"Ada", @"tone": @"plain", @"count": @3, @"flag": @YES, @"tags": @[@"a", @"b"]}],
        @[@"msg", @{@"from": @"Cy", @"tone": @"plain", @"count": @1}],
        @[@"msg", @{@"from": @"Bo & <Cy> \"quoted\" {x} {{y}} &amp; &lt;", @"tone": @"loud", @"count": @2.5, @"flag": @NO}],
        @[@"msg", @{@"from": @"\uE000\uE001 placeholder characters", @"tone": @"loud plain"}],
        @[@"msg", @{@"tone": @"broken"}],
        @[@"msg", @{}],
        @[@"plain", @{@"t": @"Text"}],
        @[@"plain", @{@"t": @"Another, its declarations from the first copy's"}],
      ];
      int same = 0;
      for (NSArray *u in uses)
        {
          NSString *once = DescribeUse(r, u[0], u[1], YES), *text = DescribeUse(r, u[0], u[1], NO);
          if ([once isEqualToString: text]) same++;
          else printf("     <%s %s>\n       once: %s\n       text: %s\n", [u[0] UTF8String],
                      [[[u[1] description] stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String],
                      [once UTF8String], [text UTF8String]);
        }
      Expect("a body parsed once and copied per use is the document the text path gives (8 uses, errors too)",
             reg && same == (int)[uses count]);
      Expect("...a prop in a class that breaks a var() reports it, as parsing does",
             [DescribeUse(r, @"msg", @{@"tone": @"broken"}, YES) rangeOfString: @"var(--nope)"].location != NSNotFound);
      /* Copies are independent: a host parent set on one isn't on another. */
      TRMarkupDocument *d1 = [r tr_documentForComponent: @"msg" props: @{@"from": @"A"} error: &err];
      TRMarkupDocument *d2 = [r tr_documentForComponent: @"msg" props: @{@"from": @"B"} error: &err];
      Expect("...and each use gets its own elements", d1.root != d2.root && ![[d1.root.children[0] text] isEqual: [d2.root.children[0] text]]);
    }
  printf("%s\n", gFail ? "COMPONENTS FAIL" : "COMPONENTS OK");
  return gFail ? 1 : 0;
}
