/* <state> in a <component> (0.15, headless):
   - each use has its own values, starting at default= (props put in) or
     its type's own; every binding in the body reads them, bind-value=
     writes them, <if> and <each> follow them;
   - +stateOfComponent: reads, writes and observes them; a value of the
     wrong type is refused, from a control and from code;
   - a state goes before the provided object's key of the same name;
   - an <each> keeps a use's state with its item, +replaceBox: with its
     id, and a <virtual>'s reused row starts anew;
   - a component's bindings in a row aren't given the row's item;
   - wrong ones don't register, with the line.
   Prints COMPONENTSTATE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRNode.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *ident, *title, *name;
@property (nonatomic) BOOL open;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Item
+ (Item *)named:(NSString *)n { Item *i = [Item new]; i.ident = i.title = i.name = n; return i; }
@end

@interface Watcher : NSObject
@property (nonatomic) int seen;
@property (nonatomic, strong) id last;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x
{ (void)c; (void)x; _seen++; self.last = [o valueForKeyPath: k]; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSString *const kLib = @"<components>\n"
  @"<component name=\"x-panel\"><prop name=\"title\" type=\"string\" default=\"Untitled\"/><prop name=\"start\" type=\"number\" default=\"2\"/>"
  @"<state name=\"open\" type=\"boolean\"/><state name=\"count\" type=\"number\" default=\"{start}\" min=\"0\" max=\"9\"/>"
  @"<state name=\"note\" default=\"About {title}\"/><state name=\"tone\" type=\"enum\" values=\"calm, loud\"/>"
  @"<column class=\"panel\"><label id=\"t\" bind=\"title\"/><checkbox id=\"c\" title=\"Open\" bind-value=\"open\"/>"
  @"<label id=\"s\" bind=\"note\"/><field id=\"f\" bind-value=\"note\"/><field id=\"n\" bind-value=\"count\"/>"
  @"<row id=\"b\" class=\"body\" bind-hidden=\"!open\" bind-state=\"loud: open\"><slot/></row>"
  @"<if test=\"open\"><label id=\"more\" bind=\"title\"/></if></column></component>\n"
  @"<component name=\"x-plain\"><prop name=\"title\" type=\"string\"/><row><label id=\"t\" bind=\"title\"/></row></component>\n"
  @"<component name=\"x-shadow\"><state name=\"name\" default=\"mine\"/><row><label id=\"t\" bind=\"name\"/><label id=\"o\" bind=\"title\"/></row></component>\n"
  @"<component name=\"x-root\"><state name=\"open\" type=\"boolean\"/><column class=\"panel\" bind-state=\"mine: open\"><label>x</label><if test=\"open\"><label id=\"y\">y</label></if><label>z</label></column></component>\n"
  @"</components><style>.panel { width: 100px; } .body:state(loud) { height: 33px; } .panel:state(mine) { width: 130px; }</style>";

static TRElementRegistry *gLib;
static TRBoxView *Load(NSString *src, id m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = gLib;
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) printf("     (%s)\n", [[err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 300, 300)];
  [b layoutTrellis];
  return b;
}
static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static NSString *T(NSView *r, NSString *i) { return [(NSTextField *)V(r, i) stringValue]; }
static BOOL Hidden(NSView *r, NSString *i) { NSView *v = V(r, i); return [(TRBoxView *)[v superview] isSubviewHidden: v]; }

static void Uses(void)
{
  TRBoxView *b = Load(@"<column><x-panel id=\"one\" title=\"First\" start=\"4\"><label id=\"in\">x</label></x-panel><x-panel id=\"two\"/></column>", nil);
  if (b == nil) { Expect("it loads", NO); return; }
  NSView *one = V(b, @"one"), *two = V(b, @"two");
  id s1 = [TRLoader stateOfComponent: one], s2 = [TRLoader stateOfComponent: two];
  Expect("each use has its own", s1 != nil && s2 != nil && s1 != s2);
  Expect("...started from the defaults, with the props", [[s1 valueForKey: @"count"] isEqual: @4] && [[s2 valueForKey: @"count"] isEqual: @2]
         && [[s1 valueForKey: @"note"] isEqual: @"About First"] && [[s1 valueForKey: @"open"] isEqual: @NO] && [[s1 valueForKey: @"tone"] isEqual: @"calm"]);
  Expect("...which the body shows", [T(one, @"s") isEqual: @"About First"] && Hidden(one, @"b") && V(one, @"more") == nil && [T(two, @"t") isEqual: @"Untitled"]);
  Expect("nil for a view that isn't a use, or one with no state", [TRLoader stateOfComponent: b] == nil && [TRLoader stateOfComponent: V(one, @"b")] == nil
         && [TRLoader stateOfComponent: Load(@"<column><x-plain id=\"p\" title=\"a\"/></column>", nil)] == nil);

  Watcher *w = [Watcher new];
  [s1 addObserver: w forKeyPath: @"open" options: 0 context: NULL];
  [(NSButton *)V(one, @"c") performClick: nil];
  Turn(); [b layoutTrellis];
  Expect("a control writes it", [[s1 valueForKey: @"open"] isEqual: @YES] && [[s2 valueForKey: @"open"] isEqual: @NO]);
  Expect("...an observer hears it, once", w.seen == 1 && [w.last isEqual: @YES]);
  Expect("...and the body follows, <if> and :state() too", !Hidden(one, @"b") && [T(one, @"more") isEqual: @"First"]
         && fabs(NSHeight([V(one, @"b") frame]) - 33) < 0.6 && Hidden(two, @"b"));
  Expect("...its slot too", [V(one, @"in") superview] != nil && ![V(one, @"in") isHiddenOrHasHiddenAncestor]);
  [s1 setValue: @NO forKey: @"open"];
  Turn();
  Expect("code writes it", w.seen == 2 && Hidden(one, @"b") && [(NSButton *)V(one, @"c") state] == 0 && V(one, @"more") == nil);
  [s1 setValue: @NO forKey: @"open"];
  Expect("the same value again is no change", w.seen == 2);
  [s1 removeObserver: w forKeyPath: @"open"];

  BOOL raised = NO;
  @try { [s1 setValue: @12 forKey: @"count"]; } @catch (NSException *x) { raised = [[x reason] rangeOfString: @"from 0 to 9"].location != NSNotFound; }
  Expect("out of range from code raises", raised && [[s1 valueForKey: @"count"] isEqual: @4]);
  raised = NO;
  @try { [s1 setValue: @"yes" forKey: @"open"]; } @catch (NSException *x) { raised = YES; }
  id v = @"shrill";
  NSError *err = nil;
  Expect("...the wrong type too; -validateValue: says so first", raised && ![s1 validateValue: &v forKey: @"tone" error: &err]
         && [[err localizedDescription] isEqual: @"tone: use calm, loud"]);
  raised = NO;
  @try { [s1 setValue: @1 forKey: @"nope"]; } @catch (NSException *x) { raised = YES; }
  Expect("...and a name that isn't there", raised);
  NSTextField *n = (NSTextField *)V(one, @"n");
  [n setStringValue: @"77"];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSControlTextDidChangeNotification object: n];
  Expect("a control's is refused as a model's would be", [[s1 valueForKey: @"count"] isEqual: @4]);
  [n setStringValue: @"7"];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSControlTextDidChangeNotification object: n];
  Expect("...and a good one written, as a number", [[s1 valueForKey: @"count"] isEqual: @7]);

  [gLib setContextProvider: ^id(TRElementContext *c) { (void)c; return [Item named: @"theirs"]; } forComponent: @"x-shadow"];
  b = Load(@"<column><x-shadow id=\"h\"/></column>", nil);
  Expect("a state goes before the provided object's key", [T(b, @"t") isEqual: @"mine"] && [T(b, @"o") isEqual: @"theirs"]);
}

/* Bindings on the use, over those of the body's own root. */
static void Both(void)
{
  Item *m = [Item new], *a = [Item named: @"a"];
  a.open = YES;
  m.items = @[ a ];
  TRBoxView *b = Load(@"<column><each items=\"items\" key=\"ident\"><x-root bind-state=\"loud: open\" bind-hidden=\"!open\"/></each></column>"
                      @"<style>x-root:state(loud) { height: 44px; }</style>", m);
  NSView *use = [b subviews][0];
  id st = [TRLoader stateOfComponent: use];
  Expect("a use with bindings of its own: both hold", fabs(NSHeight([use frame]) - 44) < 0.6 && [[use subviews] count] == 2);
  [st setValue: @YES forKey: @"open"];
  Turn();
  Expect("...the body's <if> still follows its state, in its place", [[use subviews] count] == 3 && [T(use, @"y") isEqual: @"y"] && [use subviews][1] == V(use, @"y"));
  Item *a2 = [Item named: @"a"];
  m.items = @[ a2 ];
  Turn();
  Expect("...the use follows another item", [b subviews][0] == use && [b isSubviewHidden: use]);
  [st setValue: @NO forKey: @"open"];
  Turn();
  Expect("...and the body its state, still", [[use subviews] count] == 2 && [[b nodeForSubview: use] hasTrellisState: @"mine"] == NO);
  [st setValue: @YES forKey: @"open"];
  Turn();
  Expect("...its root's own bindings too", [[b nodeForSubview: use] hasTrellisState: @"mine"]);
}

static void Kept(void)
{
  Item *m = [Item new], *a = [Item named: @"a"], *c = [Item named: @"c"];
  m.items = @[ a, c ];
  TRBoxView *b = Load(@"<column id=\"l\"><each items=\"items\" key=\"ident\"><x-panel/></each></column>", m);
  NSView *use = [b subviews][1];
  [[TRLoader stateOfComponent: use] setValue: @YES forKey: @"open"];
  m.items = @[ [Item named: @"n"], [Item named: @"c"], a ];
  Turn();
  Expect("an <each> keeps it with its item", [b subviews][1] == use && [[[TRLoader stateOfComponent: use] valueForKey: @"open"] boolValue]
         && ![[[TRLoader stateOfComponent: [b subviews][0]] valueForKey: @"open"] boolValue]);

  NSString *src = @"<column><x-panel id=\"one\"/><column><x-panel id=\"two\"/></column><x-panel/></column>";
  b = Load(src, nil);
  [[TRLoader stateOfComponent: V(b, @"two")] setValue: @"typed" forKey: @"note"];
  [[TRLoader stateOfComponent: [b subviews][2]] setValue: @"lost" forKey: @"note"];
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 300, 300) styleMask: NSBorderlessWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  NSError *err = nil;
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = gLib;
  TRBoxView *nb = [TRLoader replaceBox: b withDocument: [TRMarkupDocument documentWithString: src name: @"s" error: &err] owner: nil options: o error: &err];
  Expect("replaceBox: keeps it with its id", nb != nil && nb != b && [T(V(nb, @"two"), @"s") isEqual: @"typed"] && [T(V(nb, @"one"), @"s") isEqual: @"About Untitled"]);
  Expect("...not without one", [[[TRLoader stateOfComponent: [nb subviews][2]] valueForKey: @"note"] isEqual: @"About Untitled"]);
  [w close];
}

static NSString *const gRowList = @"<column style=\"align-items: stretch\"><virtual id=\"v\" items=\"items\" template=\"r\" style=\"height: 200px\"><template id=\"r\">"
    @"<row style=\"height: 100px\"><label id=\"mine\" bind=\"name\"/><x-panel id=\"p\" title=\"Fixed\"><label id=\"in\" bind=\"name\"/></x-panel></row></template></virtual></column>";

static void Rows(void)
{
  Item *m = [Item new];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 60; i++) { Item *it = [Item named: [NSString stringWithFormat: @"%d", i]]; it.open = YES; [items addObject: it]; }
  m.items = items;
  TRBoxView *b = Load(gRowList, m);
  if (b == nil) { Expect("in a <virtual>", NO); return; }
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"v");
  [vb updateVirtualContent];
  NSView *r = [vb visibleItemViews][0];
  Expect("a component in a row reads its own, not the row's item", [T(r, @"t") isEqual: @"Fixed"] && Hidden(r, @"b") && [T(r, @"s") isEqual: @"About Fixed"]);
  Expect("...what's in its slot, the item", [T(r, @"in") isEqual: [items[[vb indexOfItemView: r]] name]]);
  for (NSView *x in [vb visibleItemViews]) [[TRLoader stateOfComponent: V(x, @"p")] setValue: @YES forKey: @"open"];
  BOOL anew = YES;
  int seen = 0, again = 0;
  NSMutableArray *changed = [[vb visibleItemViews] mutableCopy];
  for (int y = 900; y < 5000; y += 300)
    {
      [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: [vb contentView]];
      [vb updateVirtualContent];
      for (NSView *x in [vb visibleItemViews])
        {
          seen++;
          if ([changed indexOfObjectIdenticalTo: x] != NSNotFound) again++;
          if ([[[TRLoader stateOfComponent: V(x, @"p")] valueForKey: @"open"] boolValue] || !Hidden(x, @"b")) anew = NO;
          if (![T(x, @"in") isEqual: [items[[vb indexOfItemView: x]] name]]) anew = NO;
          [[TRLoader stateOfComponent: V(x, @"p")] setValue: @YES forKey: @"open"];
          [changed addObject: x];
        }
    }
  Expect("a row used for another item starts anew", anew && again > 0);
  if (again == 0) printf("     %d rows seen, none of the first ones again\n", seen);

  /* One row: a reload fills it again, for the same item and for another. */
  m = [Item new];
  m.items = @[ items[0] ];
  b = Load(gRowList, m);
  vb = (TRVirtualBox *)V(b, @"v");
  [vb updateVirtualContent];
  NSView *x = [vb visibleItemViews][0];
  [[TRLoader stateOfComponent: V(x, @"p")] setValue: @YES forKey: @"open"];
  m.items = @[ items[0] ];
  Turn();
  [vb updateVirtualContent];
  Expect("filled again for the same item, it goes on", [vb visibleItemViews][0] == x && [[[TRLoader stateOfComponent: V(x, @"p")] valueForKey: @"open"] boolValue]);
  m.items = @[ items[1] ];
  Turn();
  [vb updateVirtualContent];
  Expect("...for another, anew", [vb visibleItemViews][0] == x && ![[[TRLoader stateOfComponent: V(x, @"p")] valueForKey: @"open"] boolValue]);
}

static void ExpectError(const char *what, NSString *inner, NSString *want)
{
  NSError *err = nil;
  TRElementRegistry *r = [TRElementRegistry new];
  BOOL ok = ![r registerComponentsFromString: [NSString stringWithFormat: @"<components><component name=\"x-a\"><prop name=\"p\" type=\"string\"/>\n%@</component></components>", inner]
                                        name: @"lib" error: &err];
  NSString *msg = [err localizedDescription] ?: @"(registered)";
  ok = ok && [msg rangeOfString: want].location != NSNotFound && [msg hasPrefix: @"lib:2:"];
  if (!ok) printf("     got: %s\n", [msg UTF8String]);
  Expect(what, ok);
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSError *err = nil;
    gLib = [TRElementRegistry new];
    if (![gLib registerComponentsFromString: kLib name: @"lib" error: &err])
      { printf("FAIL %s\nCOMPONENTSTATE FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
    NSDictionary *els = [NSJSONSerialization JSONObjectWithData: [gLib schemaJSONWithAllowedElements: nil] options: 0 error: NULL][@"elements"];
    Expect("the schema says which have one, for lint", [els[@"x-panel"][@"state"] boolValue] && els[@"x-plain"][@"state"] == nil);
    Uses();
    Both();
    Kept();
    Rows();
    ExpectError("a state named as a prop", @"<state name=\"p\"/><row/>", @"there's a <prop> with that name");
    ExpectError("one twice", @"<state name=\"a\"/><state name=\"a\"/><row/>", @"is there twice");
    ExpectError("a bad name", @"<state name=\"Open\"/><row/>", @"lower-case letters");
    ExpectError("a bad type", @"<state name=\"a\" type=\"date\"/><row/>", @"use a type of string");
    ExpectError("an enum with no values", @"<state name=\"a\" type=\"enum\"/><row/>", @"need values=");
    ExpectError("a bad default", @"<state name=\"a\" type=\"boolean\" default=\"maybe\"/><row/>", @"use yes or no");
    ExpectError("a default out of range", @"<state name=\"a\" type=\"number\" max=\"3\" default=\"5\"/><row/>", @"3 or less");
    ExpectError("a default with no such prop", @"<state name=\"a\" default=\"{q}\"/><row/>", @"no <prop> is named \"q\"");
    ExpectError("another attribute", @"<state name=\"a\" value=\"3\"/><row/>", @"doesn't take value=");
    ExpectError("a state in braces", @"<state name=\"a\"/><row><label>{a}</label></row>", @"use bind=\"a\"");
    ExpectError("a slot in an <if>", @"<state name=\"a\"/><row><if test=\"a\"><row><slot/></row></if></row>", @"a <slot> can't be inside an <if>");
    ExpectError("...with no state either", @"<row><each items=\"a\"><slot/></each></row>", @"a <slot> can't be inside an <if>");

    TRElementRegistry *r = [TRElementRegistry new];
    [r registerComponentsFromString: @"<components><component name=\"x-n\"><prop name=\"n\" type=\"string\"/><state name=\"a\" type=\"number\" default=\"{n}\"/><row/></component></components>" name: @"l" error: &err];
    TRLoadOptions *o = [TRLoadOptions new];
    o.registry = r;
    err = nil;
    TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column>\n<x-n n=\"many\"/></column>" name: @"s" error: NULL] owner: nil options: o error: &err];
    if (b || err == nil || [[err localizedDescription] rangeOfString: @"not a number"].location == NSNotFound) printf("     got: %s\n", [[err localizedDescription] UTF8String]);
    Expect("a prop that makes a default wrong: a load error", b == nil && [[err localizedDescription] rangeOfString: @"not a number"].location != NSNotFound
           && [[err localizedDescription] hasPrefix: @"s:2:"]);
  }
  printf("%s\n", gFail ? "COMPONENTSTATE FAIL" : "COMPONENTSTATE OK");
  return gFail != 0;
}
