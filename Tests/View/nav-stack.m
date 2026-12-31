/* <nav-stack> (headless, 0.19): pushing and popping from the model, from
   code, the button and the keys; a setter that keeps the page; what a
   covered page keeps; a popped one freed; one slide a turn, and a push
   during one; replacing the path, unknown pages, right-to-left, bar="no",
   one kind of page open twice, each with its own classes
   and values; load errors. Prints NAVSTACK OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNavStack.h"
#import "TRTransition.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *kind, *name, *kind2;   /* kind2: a width */
@property (nonatomic) BOOL late;
@end
@implementation Item
@end
static Item *I(NSString *kind, NSString *name)
{
  Item *i = [Item new];
  i.kind = kind;
  i.name = name;
  return i;
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *path;
@property (nonatomic, copy) NSString *who;
@property (nonatomic) BOOL keeps;      /* refuses a shorter path */
@property (nonatomic) int writes;
@end
@implementation Model
- (void)setPath:(NSArray *)p
{
  self.writes++;
  if (self.keeps && [p count] < [_path count]) return;
  _path = [p copy];
}
@end

static NSString *Spec(NSString *attrs, NSString *dir)
{
  NSMutableString *tall = [NSMutableString string];
  for (int i = 0; i < 40; i++) [tall appendFormat: @"<label>Line %d</label>", i];
  return [NSString stringWithFormat:
    @"<column dir=\"%@\"><nav-stack id=\"nav\" no-outlet=\"yes\" bind-path=\"path\" page=\"kind\" %@>"
    @"<nav-page name=\"home\" title=\"Projects\"><field id=\"find\" no-outlet=\"yes\" a11y-label=\"Find\"/><button id=\"other\" no-outlet=\"yes\">Other</button>"
    @"  <scroll id=\"s\" no-outlet=\"yes\" style=\"flex: 1; min-height: 0\"><column>%@</column></scroll></nav-page>"
    @"<nav-page name=\"project\" bind-title=\"name\" style=\"padding: 10px\" bind-class=\"late: late\"><label id=\"p\" no-outlet=\"yes\" bind=\"name\"/><field id=\"note\" no-outlet=\"yes\" a11y-label=\"Note\"/></nav-page>"
    @"<nav-page name=\"about\" title=\"About\"><if test=\"who\"><label id=\"w\" no-outlet=\"yes\" bind=\"who\"/></if></nav-page>"
    @"</nav-stack></column>", dir, attrs, tall];
}

static NSWindow *gWindow;
static TRBoxView *gRoot;
static TRNavStack *Load(Model *m, NSString *spec)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: spec name: @"n.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  gRoot = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (gRoot == nil) { printf("FAIL loads: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  gWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered defer: NO];
  [gWindow setReleasedWhenClosed: NO];
  [gWindow setContentView: gRoot];
  [gRoot layoutTrellis];
  [gWindow makeKeyAndOrderFront: nil];
  return (TRNavStack *)[TRLoader viewWithIdentifier: @"nav" inView: gRoot];
}

static void Run(NSTimeInterval t)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: t]];
}
/* The turn's changes, and the slide to its end. */
static void Settle(void)
{
  Run(0.03);
  for (int i = 0; i < 40 && [TRViewTransition isRunningInWindow: gWindow]; i++) Run(0.03);
  [gRoot layoutTrellis];
}

static id In(TRNavStack *n, NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: n.pageView]; }
static NSUInteger Pages(TRNavStack *n) { return [[[n.pageView superview] subviews] count]; }

static BOOL BackKey(void)
{
#ifdef GNUSTEP
  NSString *c = [NSString stringWithFormat: @"%C", (unichar)NSLeftArrowFunctionKey];
  NSEventModifierFlags m = NSEventModifierFlagOption;
#else
  NSString *c = @"[";
  NSEventModifierFlags m = NSEventModifierFlagCommand;
#endif
  return [gWindow performKeyEquivalent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
    windowNumber: [gWindow windowNumber] context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
}

static BOOL HasKeyboard(NSView *v)
{
  id fr = [gWindow firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return v != nil && fr == v;
}

static void Basics(void)
{
  Model *m = [Model new];
  m.who = @"Fern";
  TRNavStack *n = Load(m, Spec(@"", @"ltr"));
  Expect("the first page shows, with its title and no way back",
         [n.pageName isEqual: @"home"] && [n.pageTitle isEqual: @"Projects"] && [n.backButton isHidden] && Pages(n) == 1);
  NSTextField *find = In(n, @"find");
  TRScrollBox *s = In(n, @"s");
  [find setStringValue: @"typed"];
  [[s contentView] scrollToPoint: NSMakePoint(0, 120)];
  [s reflectScrolledClipView: [s contentView]];
  NSButton *other = In(n, @"other");
  [gWindow makeFirstResponder: other];
  BOOL took = [gWindow firstResponder] == other;

  Item *fern = I(@"project", @"Fern field"), *moss = I(@"project", @"Moss");
  __weak NSView *page = nil;
  int writes = 0;
  @autoreleasepool {
  m.path = @[ fern ];
  Run(0.03);
  Expect("a push slides", [TRViewTransition isRunningInWindow: gWindow]);
  Settle();
  Expect("...to the item's page, bound to the item",
         [n.pageName isEqual: @"project"] && [[In(n, @"p") stringValue] isEqual: @"Fern field"] && [n.pageTitle isEqual: @"Fern field"]);
  Expect("...with a button named for the page before", ![n.backButton isHidden] && [[n.backButton title] isEqual: @"Projects"]);
  Expect("...which fills the place", fabs(NSWidth([n.pageView frame]) - 400) < 0.5 && [find isHiddenOrHasHiddenAncestor]);
  Expect("...the keyboard goes along, not into a text, which would take the key", !took || HasKeyboard(n.backButton)
         || ([gWindow firstResponder] == gWindow && ![n.backButton canBecomeKeyView]));
  fern.name = @"Fern garden"; Settle();
  Expect("...and the title follows the item", [n.pageTitle isEqual: @"Fern garden"] && [[In(n, @"p") stringValue] isEqual: @"Fern garden"]);

  writes = m.writes;
  page = n.pageView;
  }
  @autoreleasepool { [n.backButton performClick: nil]; Settle(); }
  Expect("the button writes the shorter path", [m.path isEqual: @[]] && m.writes == writes + 1 && [n.pageName isEqual: @"home"]);
  Expect("...and what was typed and scrolled is there",
         In(n, @"find") == find && [[find stringValue] isEqual: @"typed"] && fabs([[s contentView] bounds].origin.y - 120) < 1);
  Expect("...the keyboard is where it was", !took || [gWindow firstResponder] == other);
  @autoreleasepool { Run(0.1); }
  Expect("...and the popped page is freed", page == nil && Pages(n) == 1);
  fern.name = @"Fern again";   /* nothing watches it */

  /* The key. */
  [gWindow makeFirstResponder: nil];
  Expect("the key does nothing at the root", !BackKey());
  m.path = @[ fern, moss ]; Settle();
  Expect("two at once: the last shows, the one between isn't built", [n.pageTitle isEqual: @"Moss"] && Pages(n) == 2
         && [[n.backButton title] isEqual: @"Fern again"]);
  [gWindow makeFirstResponder: In(n, @"note")];
  Expect("a text being edited keeps the key", !BackKey() && [m.path count] == 2);
  [gWindow makeFirstResponder: nil];
  Expect("else it goes back", BackKey() && [m.path isEqual: @[ fern ]]);
  Settle();
  Expect("...to a page that's built now", [n.pageTitle isEqual: @"Fern again"] && Pages(n) == 2);

  /* A field that had the keyboard gets it again. */
  m.path = @[]; Settle();
  [gWindow makeFirstResponder: find];
  BOOL edits = HasKeyboard(find);
  m.path = @[ fern ]; Settle();
  BOOL left = !HasKeyboard(find);
  m.path = @[]; Settle();
  Expect("a covered field gives the keyboard up, and gets it back", edits && left && HasKeyboard(find));
  [gWindow makeFirstResponder: nil];
  m.path = @[ fern ]; Settle();

  /* A setter that keeps the page. */
  m.keeps = YES;
  Expect("a refused pop says so", ![n pop]);
  Settle();
  Expect("...and stays", [n.pageTitle isEqual: @"Fern again"] && [n.path isEqual: @[ fern ]]);
  m.keeps = NO;

  /* From code; a page a string names; to the root. */
  __weak NSView *a = nil;
  __weak NSView *b = nil;
  @autoreleasepool {
  [n pushItem: @"about"]; Settle();
  Expect("a string names a page, bound as the stack is", [m.path isEqual: (@[ fern, @"about" ])] && [n.pageTitle isEqual: @"About"]
         && [[In(n, @"w") stringValue] isEqual: @"Fern"]);
  m.who = nil; Settle();
  Expect("...<if> works in it", In(n, @"w") == nil);
  a = n.pageView;
  b = [[[n.pageView superview] subviews] objectAtIndex: 1];
  }
  @autoreleasepool { [n popToRoot]; Settle(); Run(0.1); }
  Expect("to the root: the page showing and the ones between are freed", a == nil && b == nil && Pages(n) == 1 && [n.pageName isEqual: @"home"]);

  /* Replaced, unknown. */
  m.path = @[ fern ]; Settle();
  m.path = @[ moss ]; Settle();
  Expect("another item in its place has a page of its own", [n.pageTitle isEqual: @"Moss"] && Pages(n) == 2 && [[n.backButton title] isEqual: @"Projects"]);
  m.path = @[ moss, I(@"nope", @"?"), fern ]; Settle();
  Expect("an unknown page is logged; it stops before it", [n.pageTitle isEqual: @"Moss"]);
  [n popToRoot]; Settle();

  /* Slides. */
  m.path = @[ moss ]; Settle();
  moss.late = YES; Run(0.03);
  [n pushItem: fern]; Run(0.03);
  Expect("restyled pages still share one place in a slide", NSEqualRects([n.pageView frame], [[[[n.pageView superview] subviews] objectAtIndex: 1] frame])
         && NSMinY([n.pageView frame]) == 0);
  [n popToRoot]; Settle();
  m.path = @[ fern ]; m.path = @[]; m.path = @[ moss ]; Run(0.03);
  Expect("changes in one turn make one slide", [TRViewTransition isRunningInWindow: gWindow] && [n.pageTitle isEqual: @"Moss"]);
  m.path = @[ moss, fern ]; Run(0.03);
  int overlays = 0;
  for (NSView *v in [gRoot subviews]) if ([NSStringFromClass([v class]) isEqual: @"TRTransitionOverlay"]) overlays++;
  Expect("a push during a slide ends that one", overlays == 1 && [n.pageTitle isEqual: @"Fern again"]);
  Settle();
  int showing = 0;
  for (NSView *v in [[n.pageView superview] subviews]) if (![v isHidden]) showing++;
  Expect("...and one page shows after", showing == 1 && ![n.pageView isHidden] && Pages(n) == 3);
  m.path = @[ moss ]; m.path = @[ moss, fern ]; Run(0.03);
  Expect("a path that ends as it was doesn't slide", ![TRViewTransition isRunningInWindow: gWindow]);
  [gWindow close];
}

static void Others(void)
{
  Model *m = [Model new];
  m.path = @[ I(@"project", @"Moss") ];
  TRNavStack *n = Load(m, Spec(@"", @"rtl"));
  Expect("it can start with a path, without a slide", [n.pageTitle isEqual: @"Moss"] && ![TRViewTransition isRunningInWindow: gWindow]);
  NSRect r = [n.backButton convertRect: [n.backButton bounds] toView: gRoot];
  Expect("right-to-left: the way back is on the right, its arrow after the name",
         NSMinX(r) > 200 && NSMaxX(r) > 380 && ([n.backButton imagePosition] == NSImageRight || [n.backButton imagePosition] == NSImageOnly
                                                || [n.backButton imagePosition] == NSImageAbove));
  [gWindow close];

  m.path = @[];
  n = Load(m, Spec(@"bar=\"no\"", @"ltr"));
  Expect("bar=\"no\": no bar, the page has it all", n.backButton == nil && fabs(NSHeight([n.pageView frame]) - NSHeight([gRoot frame])) < 0.5);
  [gWindow makeFirstResponder: nil];
  [n pushItem: I(@"project", @"Moss")]; Settle();
  Expect("...and the key still goes back", BackKey());
  Settle();
  Expect("...to the root", [n.pageName isEqual: @"home"]);
  [gWindow close];

  /* Reduced motion. */
  [[NSUserDefaults standardUserDefaults] setBool: YES forKey: @"TRReduceMotion"];
  __weak TRNavStack *weak = nil;
  @autoreleasepool {
  n = Load(m, Spec(@"", @"ltr"));
  [n pushItem: I(@"project", @"Moss")]; Run(0.03);
  Expect("no slide under reduced motion", [n.pageTitle isEqual: @"Moss"] && ![TRViewTransition isRunningInWindow: gWindow]);
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRReduceMotion"];

  /* The stack goes, in a slide too. */
    {
      [n pushItem: @"about"]; Run(0.03);
      weak = n;
      n = nil;
      [gWindow setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [gWindow close];
      gWindow = nil;
      gRoot = nil;
    }
  }
  @autoreleasepool { Run(0.6); }
  Expect("the stack is freed with its window, in the middle of a slide", weak == nil);
  m.path = @[];
}

/* A project in a project: one <nav-page>, two pages of it. */
static CGFloat Wide(NSString *text, NSString *ident)
{
  for (NSView *page in [[(NSView *)[TRLoader viewWithIdentifier: ident inView: gRoot] superview] superview].subviews)
    if ([[(NSTextField *)[TRLoader viewWithIdentifier: @"p" inView: page] stringValue] isEqual: text])
      return NSWidth([[TRLoader viewWithIdentifier: ident inView: page] frame]);
  return -1;
}

static BOOL Widths(NSString *ident, CGFloat one, CGFloat two)
{
  [TRLoader applyPendingBindings];
  [gRoot layoutTrellis];
  CGFloat a = Wide(@"One", ident), b = Wide(@"Two", ident);
  if (fabs(a - one) < 0.51 && fabs(b - two) < 0.51) return YES;
  printf("     %s: %g %g, not %g %g\n", [ident UTF8String], a, b, one, two);
  return NO;
}

static void Twice(void)
{
  Model *m = [Model new];
  Load(m, @"<style>.b { height: 5px; width: 50px } .late { width: 200px } .v { width: var(--w) } nav-page:nth-child(2) .n { width: 33px }</style>"
    @"<column><nav-stack id=\"nav\" no-outlet=\"yes\" bind-path=\"path\" page=\"kind\"><nav-page name=\"home\"><label>x</label></nav-page>"
    @"<nav-page name=\"project\" style=\"align-items: flex-start\"><label id=\"p\" no-outlet=\"yes\" bind=\"name\"/>"
    @"<box id=\"c\" no-outlet=\"yes\" class=\"b\" bind-class=\"late: late\"/><box id=\"v\" no-outlet=\"yes\" class=\"v\" style=\"--w: 1px\" bind-var=\"--w: kind2\"/>"
    @"<box id=\"n\" no-outlet=\"yes\" class=\"b n\"/></nav-page></nav-stack></column>");
  Item *one = I(@"project", @"One"), *two = I(@"project", @"Two");
  one.late = YES; one.kind2 = @"30px"; two.kind2 = @"60px";
  m.path = @[ one ];
  [TRLoader applyPendingBindings];
  m.path = @[ one, two ];
  Expect("one kind of page twice: a class of the first's", Widths(@"c", 200, 50));
  Expect("...a value each", Widths(@"v", 30, 60));
  Expect("...both in the page's place among the pages", Widths(@"n", 33, 33));
  two.late = YES; one.late = NO;
  Expect("...the other way round", Widths(@"c", 50, 200));
  two.kind2 = @"70px";
  Expect("...a new value in the second", Widths(@"v", 30, 70));
  m.path = @[ one ];
  [TRLoader applyPendingBindings];
  m.path = @[ one, I(@"project", @"Two") ];
  Expect("...and one opened later starts as the markup says", Widths(@"c", 50, 50));
  [gWindow close];
}

static NSString *LoadError(NSString *in)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column>%@</column>", in] name: @"e.trellis" error: &err];
  if (d == nil) return [err localizedDescription];
  return [TRLoader loadDocument: d owner: nil options: nil error: &err] ? nil : [err localizedDescription] ?: @"";
}
#define SAYS(IN, WHAT) ([LoadError(IN) rangeOfString: WHAT].length > 0)

static void Errors(void)
{
  Expect("a stack with one page loads", LoadError(@"<nav-stack><nav-page name=\"a\"><label>x</label></nav-page></nav-stack>") == nil);
  Expect("...none is an error", SAYS(@"<nav-stack/>", @"needs a <nav-page>"));
  Expect("...another element in it", SAYS(@"<nav-stack><label>x</label></nav-stack>", @"not <label>"));
  Expect("...a page with no name", SAYS(@"<nav-stack><nav-page/></nav-stack>", @"name="));
  Expect("...two with one name", SAYS(@"<nav-stack><nav-page name=\"a\"/><nav-page name=\"a\"/></nav-stack>", @"two pages"));
  Expect("...both titles", SAYS(@"<nav-stack><nav-page name=\"a\" title=\"A\" bind-title=\"t\"/></nav-stack>", @"not both"));
  Expect("...a page elsewhere", SAYS(@"<nav-page name=\"a\"/>", @"belongs in"));
  Expect("...bar=\"maybe\"", SAYS(@"<nav-stack bar=\"maybe\"><nav-page name=\"a\"/></nav-stack>", @"yes or no"));
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Basics();
      Others();
      Twice();
      Errors();
      printf(gFail ? "NAVSTACK FAIL (%d)\n" : "NAVSTACK OK\n", gFail);
    }
  return gFail != 0;
}
