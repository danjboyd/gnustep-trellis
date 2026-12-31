/* <if>, <else> and <each> (0.15, headless):
   - their views are children of the box around them, in the markup's
     order: no gap for what isn't there, "test" and "!test", <else>;
   - :first-child and "a > b" count the views that are there now;
   - an <each>'s copies follow the items: kept by key= with their typed
     text and the keyboard, moved without leaving the box, only new ones
     built; each binds its own item, and has its own classes;
   - they nest, also in a <virtual>'s rows;
   - a component's use in one: its bindings and its body's root's stay
     apart when another item takes the row;
   - an <if>'s outlets are set and set back to nil; the keyboard goes on
     to the next view that stays;
   - many changes in a turn make one layout, and one in the wrong place is
     a load error.
   Prints IFEACH OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import "TRNode.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static int gBuilt = 0;
@interface CountedView : NSView
@end
@implementation CountedView
- (id)initWithFrame:(NSRect)f { gBuilt++; return [super initWithFrame: f]; }
@end

@interface Item : NSObject
@property (nonatomic, copy) NSString *ident, *name;
@property (nonatomic) BOOL picked;
@property (nonatomic, copy) NSArray *tags;
@end
@implementation Item
+ (Item *)named:(NSString *)n { Item *i = [Item new]; i.ident = n; i.name = n; return i; }
@end

@interface Model : NSObject
@property (nonatomic) BOOL on, busy;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSTextField *name;
@property (nonatomic, strong) NSTextField *after;
@property (nonatomic) int sets;
@end
@implementation Owner
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x
{ (void)k; (void)o; (void)c; (void)x; _sets++; }
@end

static int gLayouts = 0;
@interface CountBox : TRBoxView
@end
@implementation CountBox
- (void)layoutTrellis { gLayouts++; [super layoutTrellis]; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static CGFloat X(NSView *v) { return NSMinX([v frame]); }
static CGFloat Wd(NSView *v) { return NSWidth([v frame]); }
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }

static TRBoxView *Load(NSString *src, id owner, id m, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"i.trellis" error: err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: owner options: o error: err] : nil;
  if (b == nil && *err != nil && m != nil) printf("     (%s)\n", [[*err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 400, 400)];
  [b layoutTrellis];
  return b;
}
static void Settle(TRBoxView *b) { Turn(); [b layoutTrellis]; }

static NSWindow *Show(NSView *b)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 400) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w makeKeyAndOrderFront: nil];
  Turn();
  return w;
}

static NSArray *Names(NSView *box)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSView *v in [box subviews])
    {
      NSTextField *t = [v isKindOfClass: [NSTextField class]] ? (NSTextField *)v : (NSTextField *)V(v, @"n");
      [a addObject: [t stringValue] ?: @"-"];
    }
  return a;
}

static void If(void)
{
  Model *m = [Model new];
  m.title = @"T";
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><row id=\"list\" class=\"list\">"
    @"<if test=\"on\"><row class=\"row\"><label bind=\"title\"/></row><!-- two --><row class=\"row\"/></if>"
    @"  <!-- between --> <else><row class=\"row other\"/></else>"
    @"<row class=\"row\"/><if test=\"!busy\"><row class=\"row\"/></if><row class=\"row last\"/></row></column>"
    @"<style> .list { gap: 10px; } .row { width: 20px; height: 20px; flex: none; } "
    @".list > .row:first-child { width: 50px; } .list > .row:nth-child(2) { height: 30px; } .other { width: 40px; } "
    @".list > .row:last-child { width: 25px; } </style>", nil, m, &err);
  if (b == nil) { Expect("<if> loads", NO); return; }
  NSView *list = V(b, @"list");
  NSArray *s = [list subviews];
  Expect("off: the <else> is there, and !busy", [s count] == 4 && Near(X(s[1]), 60) && Near(X(s[3]), 120));
  Expect("...as the first child, the next the second", Near(Wd(s[0]), 50) && Near(NSHeight([s[1] frame]), 30) && Near(Wd(s[3]), 25));
  NSView *kept = s[1];
  m.on = YES;
  Settle(b);
  s = [list subviews];
  Expect("on: its views in place of it, no box between", [s count] == 5 && s[2] == kept && [s[0] superview] == list
         && Near(X(s[1]), 60) && Near(X(s[2]), 90));
  Expect("...:first-child and :nth-child() are the new ones", Near(Wd(s[0]), 50) && Near(NSHeight([s[1] frame]), 30)
         && Near(Wd(kept), 20) && Near(NSHeight([kept frame]), 20));
  Expect("...and it reads the data context", [[(NSTextField *)[[s[0] subviews] firstObject] stringValue] isEqual: @"T"]);
  m.busy = YES;
  Settle(b);
  s = [list subviews];
  Expect("!busy goes", [s count] == 4 && Near(Wd(s[3]), 25));
  m.busy = NO; m.on = NO;
  Settle(b);
  Expect("and back", [[list subviews] count] == 4 && Near(Wd([list subviews][0]), 50) && [list subviews][1] == kept);
  NSView *was = [list subviews][0];
  m.on = YES; m.on = NO;
  Settle(b);
  Expect("on and off in a turn builds nothing", [list subviews][0] == was);
}

static void Keyboard(void)
{
  Model *m = [Model new];
  m.on = YES;
  Owner *o = [Owner new];
  [o addObserver: o forKeyPath: @"name" options: 0 context: NULL];
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><if test=\"on\"><field id=\"name\"/></if><field id=\"after\"/></column>", o, m, &err);
  if (b == nil) { Expect("the outlets load", NO); [o removeObserver: o forKeyPath: @"name"]; return; }
  NSWindow *w = Show(b);
  Expect("an <if>'s outlet is set when it's built", o.name != nil && o.sets == 1);
  [w makeFirstResponder: o.name];
  [(NSText *)[o.name currentEditor] insertText: @"typed"];
  __weak NSView *gone = o.name;
  m.on = NO;
  Settle(b);
  Expect("...and nil when it goes, with KVO", o.name == nil && o.sets == 2);
  Expect("the keyboard goes on to the next field", [o.after currentEditor] != nil);
  Expect("...and the view is let go", [gone superview] == nil);
  m.on = YES;
  Settle(b);
  Expect("on again: a new one, the outlet too", o.name != nil && [o.name superview] == b && [b subviews][0] == o.name);
  Expect("...which leaves the keyboard alone", [o.after currentEditor] != nil);
  [w makeFirstResponder: o.name];
  Expect("Tab goes from it to the next", [o.name nextValidKeyView] == o.after);
  [w makeFirstResponder: nil];
  [w close];
  [o removeObserver: o forKeyPath: @"name"];
}

static void Each(void)
{
  Model *m = [Model new];
  Item *a = [Item named: @"a"], *c = [Item named: @"c"], *d = [Item named: @"d"];
  m.items = @[ a, c, d ];
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><column id=\"list\" class=\"list\"><label id=\"head\">head</label>"
    @"<each items=\"items\" key=\"ident\"><row class=\"item\" bind-class=\"picked: picked\" bind-state=\"open: picked\">"
    @"<label id=\"n\" class=\"in\" bind=\"name\"/><field id=\"f\"/><view id=\"c\" type=\"CountedView\" style=\"width: 1px\"/>"
    @"<each items=\"tags\"><label class=\"tag\">t</label></each></row></each>"
    @"<label id=\"foot\">foot</label></column></column>"
    @"<style> .list { align-items: flex-start; } .item { width: 200px; height: 24px; } .picked .in { width: 77px; } "
    @".item:nth-child(2) { width: 220px; } .item:nth-child(2) .in { height: 11px; } .item:state(open) { height: 40px; } </style>", nil, m, &err);
  if (b == nil) { Expect("<each> loads", NO); return; }
  NSWindow *w = Show(b);
  NSView *list = V(b, @"list");
  NSArray *s = [list subviews];
  Expect("a copy per item, between the others", [Names(list) isEqual: (@[ @"head", @"a", @"c", @"d", @"foot" ])]);
  Expect("...the first is the second child", Near(Wd(s[1]), 220) && Near(Wd(s[2]), 200)
         && Near(NSHeight([V(s[1], @"n") frame]), 11) && !Near(NSHeight([V(s[2], @"n") frame]), 11));
  NSView *ra = s[1], *rc = s[2], *rd = s[3];
  NSTextField *fc = (NSTextField *)V(rc, @"f");
  [w makeFirstResponder: fc];
  [(NSText *)[fc currentEditor] insertText: @"typed"];
  id editor = [fc currentEditor];

  Item *z = [Item named: @"z"];
  gBuilt = 0;
  m.items = @[ z, a, c, d ];
  Settle(b);
  s = [list subviews];
  Expect("one put first: only it is built", gBuilt == 1 && s[2] == ra && s[3] == rc && s[4] == rd
         && [Names(list) isEqual: (@[ @"head", @"z", @"a", @"c", @"d", @"foot" ])]);
  Expect("...and it's the second child now, with what's in it", Near(Wd(s[1]), 220) && Near(Wd(ra), 200)
         && Near(NSHeight([V(s[1], @"n") frame]), 11) && !Near(NSHeight([V(ra, @"n") frame]), 11));
  m.items = @[ d, c, z, a ];
  Settle(b);
  s = [list subviews];
  Expect("another order moves the same views", gBuilt == 1 && s[1] == rd && s[2] == rc && s[4] == ra
         && NSMinY([rd frame]) != NSMinY([rc frame]) && [Names(list) isEqual: (@[ @"head", @"d", @"c", @"z", @"a", @"foot" ])]);
  Expect("...in their new places", (NSMinY([rd frame]) < NSMinY([rc frame])) == (NSMinY([rc frame]) < NSMinY([ra frame])));
  Expect("...the field keeps the keyboard and its text", editor != nil && [fc currentEditor] == editor && [[editor string] isEqual: @"typed"]);

  c.name = @"C!";
  c.picked = YES;
  Settle(b);
  Expect("a copy follows its item", [[(NSTextField *)V(rc, @"n") stringValue] isEqual: @"C!"] && Near(NSHeight([rc frame]), 40));
  Expect("...with a class of its own", Near(Wd(V(rc, @"n")), 77) && !Near(Wd(V(rd, @"n")), 77));
  Item *c2 = [Item named: @"c"];
  c2.name = @"new c";
  c2.tags = @[ @1, @2 ];
  m.items = @[ d, c2 ];
  Settle(b);
  Expect("another object with the key takes the view over", [list subviews][2] == rc && [fc currentEditor] == editor
         && [[(NSTextField *)V(rc, @"n") stringValue] isEqual: @"new c"] && !Near(Wd(V(rc, @"n")), 77) && [[list subviews] count] == 4);
  Expect("...and what's nested follows it", [[rc subviews] count] == 5);
  c.name = @"old";
  Settle(b);
  Expect("...the old object no longer", [[(NSTextField *)V(rc, @"n") stringValue] isEqual: @"new c"]);
  m.items = @[ c2, c2, d ];
  Settle(b);
  Expect("the same key twice is two copies", [[list subviews] count] == 5 && [list subviews][1] == rc);
  m.items = nil;
  Settle(b);
  Expect("none", [Names(list) isEqual: (@[ @"head", @"foot" ])]);
  Expect("...and the keyboard isn't left behind", [w firstResponder] == w);
  [w close];
}

static void Nested(void)
{
  Model *m = [Model new];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 100; i++)
    {
      Item *it = [Item named: [NSString stringWithFormat: @"%d", i]];
      it.picked = i % 3 == 0;
      NSMutableArray *t = [NSMutableArray array];
      for (int k = 0; k < i % 4; k++) [t addObject: [Item named: [NSString stringWithFormat: @"%d.%d", i, k]]];
      it.tags = t;
      [items addObject: it];
    }
  m.items = items;
  NSError *err = nil;
  TRBoxView *b = Load(@"<column style=\"align-items: stretch\"><virtual id=\"list\" items=\"items\" template=\"t\" style=\"height: 200px\"><template id=\"t\">"
    @"<row style=\"height: 20px\" bind-class=\"third: picked\"><label id=\"n\" bind=\"name\"/><if test=\"picked\"><label id=\"mark\">*</label></if>"
    @"<each items=\"tags\" key=\"ident\"><label class=\"tag\" bind=\"name\"/></each></row></template></virtual></column>"
    @"<style> .third > label:first-child { width: 88px; } </style>", nil, m, &err);
  if (b == nil) { Expect("in a <virtual>'s rows", NO); return; }
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"list");
  BOOL right = YES, classes = YES;
  int seen = 0;
  for (int y = 0; y < 1800; y += 130)
    {
      [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: [vb contentView]];
      [vb updateVirtualContent];
      for (NSView *r in [vb visibleItemViews])
        {
          Item *it = items[[vb indexOfItemView: r]];
          NSMutableArray *want = [NSMutableArray arrayWithObject: it.name];
          if (it.picked) [want addObject: @"*"];
          for (Item *t in it.tags) [want addObject: t.name];
          if (![Names(r) isEqual: want]) right = NO;
          [(TRBoxView *)r layoutTrellisIfNeeded];
          if (Near(Wd(V(r, @"n")), 88) != it.picked) classes = NO;
          seen++;
        }
    }
  Expect("in a <virtual>'s rows, reused ones too", right && seen > 50);
  Expect("...each with bind-class= classes of its own", classes);

  m.on = YES;
  b = Load(@"<column id=\"c\" bind-enabled=\"!busy\"><if test=\"on\"><if test=\"busy\"><button id=\"stop\">Stop</button></if>"
           @"<each items=\"items\"><if test=\"picked\"><button id=\"n\">B</button></if></each></if></column>", nil, m, &err);
  if (b == nil) { Expect("nested", NO); return; }
  Expect("one in another", [[b subviews] count] == 34);
  m.busy = YES;
  Settle(b);
  Expect("built where a container is off: off too", [[b subviews] count] == 35 && ![(NSButton *)V(b, @"stop") isEnabled]);
  m.on = NO;
  [items[1] setPicked: YES];
  Settle(b);
  Expect("the outer goes, the inner with it", [[b subviews] count] == 0);
}

static void Turns(void)
{
  Model *m = [Model new];
  NSError *err = nil;
  CountBox *outer = [CountBox boxWithStyle: @"flex-direction: column"];
  TRBoxView *b = Load(@"<column><if test=\"on\"><label>x</label></if><each items=\"items\"><label bind=\"name\"/></each></column>", nil, m, &err);
  if (b == nil) { Expect("loads", NO); return; }
  [outer addSubview: b style: @""];
  [outer setFrame: NSMakeRect(0, 0, 300, 300)];
  Turn();
  gLayouts = 0;
  for (int i = 0; i < 30; i++)
    {
      m.on = i % 2;
      m.items = [(m.items ?: @[]) arrayByAddingObject: [Item named: @"i"]];
    }
  Expect("nothing changes while the model does", [[b subviews] count] == 0 && gLayouts == 0);
  Turn();
  Expect("a turn's changes: one update, one layout", [[b subviews] count] == 31 && gLayouts == 1);

  b = Load(@"<column><if test=\"!on\"><label>x</label></if><if test=\"on\"><label>y</label></if><else><label>z</label></else></column>", nil, nil, &err);
  Expect("with no data context every value is no", [Names(b) isEqual: (@[ @"x", @"z" ])]);
  __weak TRBoxView *weak = nil;
  @autoreleasepool { TRBoxView *t = Load(@"<column><if test=\"on\"><label>x</label></if></column>", nil, m, &err); weak = t; m.on = !m.on; }
  Turn();
  Expect("a box that goes takes its places along", weak == nil);
}

/* A component's use with bindings of its own, on the view its body's root
   was built as: each keeps to its own object, also when another item
   takes the row. */
static void Uses(void)
{
  static Model *given;
  NSString *const bodies[3] = {
    @"<column bind-state=\"mine: on\"><label>x</label></column>",
    @"<column bind-hidden=\"on\"><label>x</label></column>",
    @"<column><label>x</label><if test=\"on\"><label>y</label></if></column>" };
  const char *const names[3] = { "bind-state=", "bind-hidden=", "an <if>" };
  for (int k = 0; k < 3; k++)
    {
      NSError *err = nil;
      TRElementRegistry *r = [TRElementRegistry new];
      given = [Model new];
      BOOL ok = [r registerComponentsFromString: [NSString stringWithFormat: @"<components><component name=\"x-root\">%@</component></components>", bodies[k]]
                                           name: @"lib" error: &err];
      [r setContextProvider: ^id(TRElementContext *c) { (void)c; return given; } forComponent: @"x-root"];
      Model *m = [Model new];
      Item *it = [Item named: @"a"];
      m.items = @[ it ];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = r;
      o.dataContext = m;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><each items=\"items\" key=\"name\"><x-root bind-state=\"theirs: picked\"/></each></column>" name: @"u" error: &err];
      TRBoxView *b = [TRLoader loadDocument: d owner: nil options: o error: &err];
      if (!ok || b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); gFail++; continue; }
      [b setFrame: NSMakeRect(0, 0, 300, 300)];
      Settle(b);
      NSView *v = [b subviews][0];
      TRNode *n = [b nodeForSubview: v];
      BOOL body = YES, use = YES;
      for (int pass = 0; pass < 5; pass++)
        {
          BOOL on = pass % 2 == 0;
          if (pass == 2)
            {
              it = [Item named: @"a"];
              m.items = @[ it ];
              Settle(b);
              Expect("another item with its key takes the row", [b subviews][0] == v);
            }
          given.on = on;
          Settle(b);
          BOOL shown = k == 0 ? [n hasTrellisState: @"mine"] : k == 1 ? [b isSubviewHidden: v] : [[v subviews] count] == 2;
          if (shown != on) body = NO;
          if ([n hasTrellisState: @"theirs"] != it.picked) use = NO;
          it.picked = on;
          Settle(b);
          if ([n hasTrellisState: @"theirs"] != on) use = NO;
        }
      Expect([[NSString stringWithFormat: @"%s in a component's root, bind-state= on its use: the body's", names[k]] UTF8String], body);
      Expect("...and the use's", use);
    }
}

static void ExpectError(const char *what, NSString *body, NSString *want)
{
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column>\n%@\n</column>", body], nil, nil, &err);
  NSString *msg = [err localizedDescription] ?: @"(loaded)";
  BOOL ok = b == nil && [msg rangeOfString: want].location != NSNotFound && [msg hasPrefix: @"i.trellis:2:"];
  if (!ok) printf("     got: %s\n", [msg UTF8String]);
  Expect(what, ok);
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    If();
    Keyboard();
    Each();
    Nested();
    Turns();
    Uses();
    ExpectError("no test=", @"<if><label>x</label></if>", @"needs test=");
    ExpectError("no items=", @"<each><label>x</label></each>", @"needs items=");
    ExpectError("an <else> on its own", @"<else><label>x</label></else>", @"right after an <if>");
    ExpectError("one after something else", @"<if test=\"a\"><label>x</label></if><label>y</label><else><label>x</label></else>", @"right after an <if>");
    ExpectError("two", @"<if test=\"a\"><label>x</label></if><else><label>x</label></else><else><label>x</label></else>", @"right after an <if>");
    ExpectError("in a control", @"<popup><if test=\"a\"><item>x</item></if></popup>", @"<if>");
    ExpectError("a style on one", @"<if test=\"a\" class=\"b\"><label>x</label></if>", @"doesn't take class=");
    ExpectError("text in one", @"<if test=\"a\">hello <label>x</label></if>", @"text directly in <if>");
  }
  printf("%s\n", gFail ? "IFEACH FAIL" : "IFEACH OK");
  return gFail != 0;
}
