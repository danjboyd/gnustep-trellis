/* bind-class=, bind-state= and bind-enabled= (0.15, headless):
   - each follows its key path, "!path" negated, a missing key as false;
   - bind-state matches :state(name) rules, on boxes, labels, a role
     (its pack's :state() rules too) and per row in a <virtual>;
   - bind-enabled holds a container's controls; on again leaves a control
     the markup or the app disabled off, and nested ones combine;
   - many changes in a turn make one layout;
   - a change on another thread applies on the main thread, and one whose
     view has gone does nothing;
   - +loadFile:owner:options:error: keeps bindings through hot reload,
     and a keep="yes" view leaves a disabled container enabled;
   - a view with only a state binding keeps its typed text on replaceBox;
   - bad lists, names Trellis sets, and bind-class in a component are
     load errors.
   Prints BINDSTATE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRVirtualBox.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static int gLayouts = 0;
@interface CountBox : TRBoxView
@end
@implementation CountBox
- (void)layoutTrellis { gLayouts++; [super layoutTrellis]; }
@end

/* A custom view that is a control, for keep="yes". */
@interface KeptControl : NSButton
@end
@implementation KeptControl
@end

@interface Item : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic) BOOL picked;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic) BOOL busy, unread, picked, canSend, open;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, retain) Item *item;
@end
@implementation Model
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static BOOL On(NSView *r, NSString *i) { return [(NSControl *)V(r, i) isEnabled]; }
static CGFloat W(NSView *r, NSString *i) { return NSWidth([V(r, i) frame]); }
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }

static TRBoxView *Load(NSString *src, Model *m, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"s.trellis" error: err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: err] : nil;
  [b setFrame: NSMakeRect(0, 0, 400, 400)];
  [b layoutTrellis];
  return b;
}

static void ExpectError(const char *what, NSString *body, NSString *want)
{
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column>\n%@\n</column>", body], [Model new], &err);
  NSString *msg = [err localizedDescription] ?: @"(loaded)";
  BOOL ok = b == nil && [msg rangeOfString: want].location != NSNotFound && [msg hasPrefix: @"s.trellis:2:"];
  if (!ok) printf("     got: %s\n", [msg UTF8String]);
  Expect(what, ok);
}

static NSString *const kStyle =
  @"<style>"
  @" .r { width: 100px; height: 20px; }"
  @" .wide { width: 200px; }"
  @" .quiet { height: 30px; }"
  @" .r:state(picked) { width: 250px; }"
  @" #t:state(picked) { width: 90px; color: #ff0000; }"
  @" @container (min-width: 300px) { .r:state(open) { height: 55px; } }"
  @"</style>";

static void Basics(void)
{
  Model *m = [Model new];
  m.unread = YES;
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat:
    @"<column style=\"align-items: flex-start; container-type: inline-size\">%@"
    @"<row id=\"a\" class=\"r\" bind-class=\"wide: unread; quiet: !busy\"/>"
    @"<row id=\"s\" class=\"r\" bind-state=\"picked: picked; open: open\"/>"
    @"<label id=\"t\" style=\"width: 40px\" bind-state=\"picked: picked\">t</label>"
    @"<row id=\"x\" class=\"r\" bind-class=\"wide: no.such.key\"/>"
    @"</column>", kStyle], m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("loads", NO); return; }
  Expect("bind-class: on at load (200 wide)", Near(W(b, @"a"), 200));
  Expect("bind-class: \"!path\" on while false (30 tall)", Near(NSHeight([V(b, @"a") frame]), 30));
  Expect("a missing key is false", Near(W(b, @"x"), 100));
  Expect("bind-state: off at load (100 wide)", Near(W(b, @"s"), 100));
  m.unread = NO; m.busy = YES; m.picked = YES;
  Turn();
  [b layoutTrellisIfNeeded];
  Expect("bind-class follows (100 wide)", Near(W(b, @"a"), 100));
  Expect("...and the negated one (20 tall)", Near(NSHeight([V(b, @"a") frame]), 20));
  Expect(":state(picked) matches (250 wide)", Near(W(b, @"s"), 250));
  Expect("a :state() rule applies over style=, as @container does", Near(W(b, @"t"), 90));
  NSColor *c = [(NSTextField *)V(b, @"t") textColor];
#ifdef GNUSTEP
  c = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  c = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  Expect("a label's :state() colour applies (red)", c && [c redComponent] > 0.9 && [c greenComponent] < 0.2);
  m.open = YES;
  Turn();
  [b layoutTrellisIfNeeded];
  Expect(":state() inside @container, both states at once", Near(W(b, @"s"), 250) && Near(NSHeight([V(b, @"s") frame]), 55));
  m.picked = NO;
  Turn();
  [b layoutTrellisIfNeeded];
  Expect("a state going off lifts its rule", Near(W(b, @"s"), 100));
}

static void Enabled(void)
{
  Model *m = [Model new];
  m.canSend = YES;
  NSError *err = nil;
  TRBoxView *b = Load(@"<column>"
    @"<column id=\"form\" bind-enabled=\"!busy\">"
    @"<button id=\"b1\">One</button><button id=\"b2\" disabled=\"yes\">Two</button><button id=\"b3\">Three</button>"
    @"<row><button id=\"send\" bind-enabled=\"canSend\">Send</button></row>"
    @"</column><button id=\"out\" bind-enabled=\"no.such.key\">Out</button></column>", m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("loads", NO); return; }
  [(NSControl *)V(b, @"b3") setEnabled: NO];   /* the app's own */
  Expect("bind-enabled: on at load, disabled= kept", On(b, @"b1") && !On(b, @"b2") && On(b, @"send"));
  Expect("a missing key disables", !On(b, @"out"));
  m.busy = YES;
  Expect("off disables every control inside, at once", !On(b, @"b1") && !On(b, @"b2") && !On(b, @"send"));
  m.busy = NO;
  Expect("on again enables them", On(b, @"b1") && On(b, @"send"));
  Expect("...but not the one with disabled=", !On(b, @"b2"));
  Expect("...nor the one the app disabled", !On(b, @"b3"));
  m.busy = YES; m.canSend = NO; m.busy = NO;
  Expect("nested: the container on, the control's own off", !On(b, @"send") && On(b, @"b1"));
  m.busy = YES; m.canSend = YES;
  Expect("nested: the control's own on, the container off", !On(b, @"send"));
  m.busy = NO;
  Expect("nested: both on", On(b, @"send"));
  m.canSend = NO; m.busy = YES; m.canSend = YES; m.busy = NO;
  Expect("nested: off inner first, on inner first", On(b, @"send"));
}

static void Coalesces(void)
{
  Model *m = [Model new];
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column style=\"align-items: flex-start\">%@"
    @"<row id=\"a\" class=\"r\" bind-class=\"wide: unread\" bind-state=\"picked: picked\"/>"
    @"<row id=\"s\" class=\"r\" bind-state=\"picked: picked; open: open\"/></column>", kStyle], m, &err);
  CountBox *root = [[CountBox alloc] initWithStyle: @"flex-direction: column"];
  [root setFrame: NSMakeRect(0, 0, 400, 400)];
  if (b) [root addSubview: b style: @""];
  [root layoutTrellis];
  Turn();
  gLayouts = 0;
  for (int i = 0; i < 5; i++) { m.unread = !m.unread; m.picked = !m.picked; m.open = !m.open; }
  Expect("nothing is laid out while the changes are made", gLayouts == 0);
  Turn();
  if (gLayouts != 1) printf("     %d layouts\n", gLayouts);
  Expect("15 changes in a turn make one layout", gLayouts == 1);
  Expect("...with the last values", Near(W(b, @"a"), 250) && Near(W(b, @"s"), 250));
}

/* Runs a change on a thread of its own and waits for it (no libdispatch:
   the tests link only the libraries gnustep-config names). */
@interface Background : NSObject
{
@public
  void (^work)(void);
  NSCondition *lock;
  BOOL done;
}
@end
@implementation Background
- (void)run
{
  @autoreleasepool { work(); }
  [lock lock];
  done = YES;
  [lock signal];
  [lock unlock];
}
@end

static BOOL InBackground(void (^work)(void))
{
  Background *b = [Background new];
  b->work = [work copy];
  b->lock = [NSCondition new];
  [b performSelectorInBackground: @selector(run) withObject: nil];
  [b->lock lock];
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 5];
  while (!b->done && [b->lock waitUntilDate: late]) ;
  BOOL done = b->done;
  [b->lock unlock];
  return done;
}

static void Threads(void)
{
  Model *m = [Model new];
  NSError *err = nil;
  __weak NSView *gone = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column style=\"align-items: flex-start\">%@"
    @"<row id=\"s\" class=\"r\" bind-state=\"picked: picked\"/></column>", kStyle], m, &err);
  BOOL came = InBackground(^{ m.picked = YES; });
  Expect("a change on another thread waits for the main thread", came && ![[b nodeForSubview: V(b, @"s")] hasTrellisState: @"picked"]);
  Turn();
  [b layoutTrellisIfNeeded];
  Expect("...then applies", Near(W(b, @"s"), 250));

  @autoreleasepool
    {
      TRBoxView *b2 = Load(@"<column><button id=\"q\" bind-enabled=\"!busy\">Q</button></column>", m, &err);
      gone = b2;
      InBackground(^{ m.busy = YES; });
      b2 = nil;
    }
  Expect("the view is gone before the main thread turns", gone == nil);
  Turn();
  Expect("a change for a view that has gone does nothing", YES);   /* run under NSZombieEnabled */
}

/* A path with a key that isn't there, before its last one. With
   gnustep-base's old KVO (Debian's 1.31.1 packages) observing it left KVO
   locked, and the next change on another thread never came back. First of
   all, as any earlier one would do it. */
static BOOL MissingKeys(void)
{
  for (NSString *path in @[ @"nokey.x", @"item.nokey.x", @"item.name.nokey.x" ])
    {
      Model *m = [Model new];
      m.item = [Item new];
      m.item.name = @"a";
      NSError *err = nil;
      TRBoxView *b = Load([NSString stringWithFormat: @"<column style=\"align-items: flex-start\">%@"
        @"<row id=\"a\" class=\"r\" bind-state=\"picked: %@\"/><row id=\"s\" class=\"r\" bind-state=\"picked: picked\"/></column>", kStyle, path], m, &err);
      BOOL came = b != nil && InBackground(^{ m.picked = YES; });
      Expect([[NSString stringWithFormat: @"%@, then a change on another thread: it comes back", path] UTF8String], came);
      if (!came) return NO;
      Turn();
      [b layoutTrellisIfNeeded];
      Expect("...and is shown; the missing one is false", Near(W(b, @"s"), 250) && Near(W(b, @"a"), 100));
    }
  return YES;
}

static void Rows(void)
{
  Item *a = [Item new], *c = [Item new];
  a.name = @"a"; c.name = @"c"; c.picked = YES;
  Model *m = [Model new];
  m.items = @[ a, c ];
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><style> .in:state(picked) { width: 150px; } .row:state(picked) { padding-left: 33px; } </style>"
    @"<virtual id=\"list\" items=\"items\" template=\"t\" style=\"height: 200px\"><template id=\"t\">"
    @"<row class=\"row\" bind-state=\"picked: picked\"><label class=\"in\" style=\"height: 18px\" bind=\"name\" bind-state=\"picked: picked\"/></row>"
    @"</template></virtual></column>", m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("rows load", NO); return; }
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"list");
  [vb updateVirtualContent];
  TRBoxView *r0 = (TRBoxView *)[vb viewForItemAtIndex: 0], *r1 = (TRBoxView *)[vb viewForItemAtIndex: 1];
  [r0 layoutTrellisIfNeeded]; [r1 layoutTrellisIfNeeded];
  NSView *l0 = [[r0 subviews] firstObject], *l1 = [[r1 subviews] firstObject];
  Expect("a state is per row: the second only", !Near(NSWidth([l0 frame]), 150) && Near(NSWidth([l1 frame]), 150));
  Expect("...and on the row's own box", Near(NSMinX([l0 frame]), 0) && Near(NSMinX([l1 frame]), 33));
  a.picked = YES; c.picked = NO;
  m.items = @[ a, c ];
  Turn();
  [vb updateVirtualContent];
  r0 = (TRBoxView *)[vb viewForItemAtIndex: 0]; r1 = (TRBoxView *)[vb viewForItemAtIndex: 1];
  [r0 layoutTrellisIfNeeded]; [r1 layoutTrellisIfNeeded];
  l0 = [[r0 subviews] firstObject]; l1 = [[r1 subviews] firstObject];
  Expect("reused rows take their item's state", Near(NSWidth([l0 frame]), 150) && !Near(NSWidth([l1 frame]), 150));
}

/* A component library's own :state() rule (what a role pack uses). */
static void Library(void)
{
  TRElementRegistry *r = [TRElementRegistry new];
  NSError *err = nil;
  BOOL reg = [r registerComponentsFromString:
    @"<components><style> .chip { width: 60px; height: 20px; } .chip:state(picked) { width: 140px; } </style>"
    @"<component name=\"x-chip\"><row class=\"chip\"/></component></components>" name: @"lib" error: &err];
  if (!reg) printf("     %s\n", [[err localizedDescription] UTF8String]);
  Model *m = [Model new];
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = r;
  o.dataContext = m;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column style=\"align-items: flex-start\"><x-chip id=\"c\" bind-state=\"picked: picked\"/></column>" name: @"u" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 400, 100)];
  [b layoutTrellis];
  CGFloat before = W(b, @"c");
  m.picked = YES;
  Turn();
  [b layoutTrellisIfNeeded];
  if (!Near(before, 60) || !Near(W(b, @"c"), 140)) printf("     %g then %g\n", before, W(b, @"c"));
  Expect("a component's own :state() rule follows its use's bind-state", b && Near(before, 60) && Near(W(b, @"c"), 140));
}

static void Reload(void)
{
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"bindstate-%d", [[NSProcessInfo processInfo] processIdentifier]]];
  [[NSFileManager defaultManager] createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  NSString *path = [dir stringByAppendingPathComponent: @"r.trellis"];
  NSString *src = @"<column><button id=\"b\" bind-enabled=\"!busy\">%@</button></column>";
  [[NSString stringWithFormat: src, @"Old"] writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  Model *m = [Model new];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  NSError *err = nil;
  [TRLoader setHotReloadEnabled: YES];
  TRBoxView *b = [TRLoader loadFile: path owner: nil options: o error: &err];
  NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
  if (b) { [b setFrame: [host bounds]]; [host addSubview: b]; }
  m.busy = YES;
  Expect("+loadFile:owner:options:error: binds", b && !On(b, @"b"));
  [[NSString stringWithFormat: src, @"New title"] writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
  Expect("the file reloads", [TRLoader reloadChangedFiles] == 1);
  NSView *now = [[host subviews] firstObject];
  Expect("the reloaded view has the model's value", now != b && !On(now, @"b"));
  m.busy = NO;
  Expect("...and follows it", On(now, @"b"));
  [TRLoader setHotReloadEnabled: NO];
  [[NSFileManager defaultManager] removeItemAtPath: dir error: NULL];
}

static void Replace(void)
{
  Model *m = [Model new];
  m.busy = YES;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  NSError *err = nil;
  NSString *held = @"<column><field id=\"f\" bind-state=\"picked: picked\"/>"
    @"<column bind-enabled=\"!busy\"><view type=\"KeptControl\" id=\"k\" keep=\"yes\"/></column></column>";
  NSString *freed = @"<column><field id=\"f\" bind-state=\"picked: picked\"/>"
    @"<column><view type=\"KeptControl\" id=\"k\" keep=\"yes\"/></column></column>";
  TRBoxView *b = Load(held, m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("loads", NO); return; }
  NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 400)];
  [host addSubview: b];
  NSView *k = V(b, @"k");
  [(NSTextField *)V(b, @"f") setStringValue: @"typed"];
  Expect("a kept control is off in its container", ![(NSControl *)k isEnabled]);
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: freed name: @"n" error: &err];
  TRBoxView *n = [TRLoader replaceBox: b withDocument: d owner: nil options: o error: &err];
  Expect("the same view moves over", n && V(n, @"k") == k);
  Expect("...and is on again without the binding", [(NSControl *)k isEnabled]);
  Expect("a field with only a state binding keeps its typed text",
         [[(NSTextField *)V(n, @"f") stringValue] isEqual: @"typed"]);
  d = [TRMarkupDocument documentWithString: held name: @"n2" error: &err];
  TRBoxView *n2 = [TRLoader replaceBox: n withDocument: d owner: nil options: o error: &err];
  Expect("moved into a container that is off, it goes off", n2 && V(n2, @"k") == k && ![(NSControl *)k isEnabled]);
  m.busy = NO;
  Expect("...and on with it", [(NSControl *)k isEnabled]);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* (Nothing else can be tried once KVO is locked.) */
      if (!MissingKeys()) { printf("BINDSTATE FAIL\n"); return 1; }
      Basics();
      Enabled();
      Coalesces();
      Threads();
      Rows();
      Library();
      Reload();
      Replace();
      ExpectError("bind-class with no path", @"<row bind-class=\"wide\"/>", @"needs a key path");
      ExpectError("bind-class with a bad name", @"<row bind-class=\"a b: x\"/>", @"isn't a class name");
      ExpectError("bind-state with an upper-case name", @"<row bind-state=\"Picked: x\"/>", @"isn't a state name");
      ExpectError("bind-state on a state Trellis sets", @"<row bind-state=\"hover: x\"/>", @"Trellis sets the state");
      ExpectError("a name twice", @"<row bind-state=\"a: x; a: y\"/>", @"there twice");
      ExpectError("a path with an empty key", @"<row bind-state=\"a: x..y\"/>", @"isn't a key path");
      ExpectError("bind-enabled with a path ending in a dot", @"<button bind-enabled=\"x.\">B</button>", @"isn't a key path");
      ExpectError("bind-enabled with two paths", @"<button bind-enabled=\"a b\">B</button>", @"column 3: \"b\" isn't expected");

      NSError *err = nil;
      TRElementRegistry *lib = [TRElementRegistry new];
      [lib registerComponentsFromString: @"<components><component name=\"x-row\"><row bind-class=\"wide: x\"/></component></components>"
                                   name: @"lib" error: &err];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = lib;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column><x-row/></column>" name: @"t" error: &err];
      TRBoxView *made = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
      if (d == nil || made) printf("     got: %s\n", [[err localizedDescription] UTF8String]);
      Expect("bind-class in a component is an error that names bind-state", d && made == nil
             && [[err localizedDescription] rangeOfString: @"use bind-state="].location != NSNotFound);
    }
  printf("%s\n", gFail ? "BINDSTATE FAIL" : "BINDSTATE OK");
  return gFail ? 1 : 0;
}
