/* :focus, :focus-within and bind-focus= (0.18, headless): styles follow
   the keyboard, and typing styles nothing again; the model's id moves it
   and hears where it went. Prints FOCUS OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
{ NSString *_focused; }
@property (nonatomic, copy) NSString *focused;
@property (nonatomic) BOOL extra, ready, hideCity;
@property (nonatomic) int sets;
@property (nonatomic, copy) NSString *keep;    /* the setter goes back to this */
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
- (NSString *)focused { return _focused; }
- (void)setFocused:(NSString *)f
{
  _sets++;
  _focused = [f copy];
  if (_keep != nil && ![f isEqualToString: _keep]) self.focused = _keep;
}
@end

@interface Owner : NSObject
@end
@implementation Owner
- (void)go:(id)s { (void)s; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Model *gModel;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

/* The end of a turn, or of a few. */
static void Turn(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [gRoot layoutTrellisIfNeeded];
}
static NSView *Has(void)
{
  id fr = [gWin firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}
static BOOL In(NSString *i) { return V(i) != nil && [Has() isDescendantOf: V(i)]; }
static NSString *Colour(NSString *i)
{
  NSView *v = V(i), *s = [v superview];
  TRNode *n = [s isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)s nodeForSubview: v] : nil;
  return (n ?: ((TRBoxView *)v).node).style.otherDeclarations[@"background-color"];
}
static BOOL Lit(NSString *i) { return [Colour(i) isEqual: @"#ff0000"]; }
static BOOL Around(NSString *i) { return [Colour(i) isEqual: @"#00ff00"]; }
static void Key(NSString *c, NSEventModifierFlags m)
{
  [gWin sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                                windowNumber: [gWin windowNumber] context: nil characters: c charactersIgnoringModifiers: c
                                   isARepeat: NO keyCode: [c isEqual: @"x"] ? 7 : 48]];   /* x, Tab */
  [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: gWin];
}
/* How often any node's state was set, or looked at. */
static int gStates, gLooks;
static IMP gSetState, gHasState;
static BOOL HasState(id self, SEL _cmd, NSString *s)
{
  gLooks++;
  return ((BOOL (*)(id, SEL, NSString *))gHasState)(self, _cmd, s);
}
static void SetState(id self, SEL _cmd, NSString *s, BOOL on)
{
  gStates++;
  ((void (*)(id, SEL, NSString *, BOOL))gSetState)(self, _cmd, s, on);
}
static BOOL Is(NSString *a, NSString *b) { return a == b || [a isEqual: b]; }

static BOOL Says(NSString *body, NSString *what)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: body name: @"e.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = [Model new];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: [Owner new] options: o error: &err] : nil;
  NSString *e = b ? @"no error" : [err localizedDescription];
  if ([e rangeOfString: what].location == NSNotFound) { printf("     got: %s\n", [e UTF8String]); return NO; }
  return YES;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gModel = [Model new];
      gModel.rows = @[ @{ @"id": @"a", @"name": @"One" }, @{ @"id": @"b", @"name": @"Two" } ];
      gModel.focused = @"email";
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<style>.f:focus { background-color: #ff0000; } .g:focus-within { background-color: #00ff00; } "
        @".u { background-color: #0000ff; }</style>"
        @"<column id=\"root\" no-outlet=\"yes\"><column id=\"form\" no-outlet=\"yes\" bind-focus=\"focused\">"
        @"<field id=\"name\" no-outlet=\"yes\" class=\"f\"/><field id=\"email\" no-outlet=\"yes\" class=\"f\"/>"
        @"<column id=\"address\" no-outlet=\"yes\" class=\"g\"><field id=\"street\" no-outlet=\"yes\" class=\"f\"/>"
        @"<field id=\"city\" no-outlet=\"yes\" class=\"f\" bind-hidden=\"hideCity\"/></column>"
        @"<textarea id=\"note\" no-outlet=\"yes\" class=\"f\" style=\"height: 40px\"/>"
        @"<if test=\"extra\"><field id=\"more\" no-outlet=\"yes\" class=\"f\"/></if>"
        @"<button id=\"send\" no-outlet=\"yes\" action=\"go:\" class=\"f\" bind-enabled=\"ready\">Send</button>"
        @"<each items=\"rows\" key=\"id\"><field id=\"cell\" no-outlet=\"yes\" class=\"f\"/></each></column>"
        @"<field id=\"outside\" no-outlet=\"yes\" class=\"f\"/>"
        @"</column>" name: @"f.trellis" error: &err];
      TRLoadOptions *opts = [TRLoadOptions new];
      opts.dataContext = gModel;
      gRoot = d ? [TRLoader loadDocument: d owner: [Owner new] options: opts error: &err] : nil;
      if (gRoot == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 500) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: gRoot];
      [gRoot setFrame: NSMakeRect(0, 0, 400, 500)];
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Turn();
      Expect("the model's id has the keyboard from the start", In(@"email") && Is(gModel.focused, @"email"));
      Expect(":focus is on it alone", Lit(@"email") && !Lit(@"name") && !Lit(@"street") && !Around(@"address"));

      gModel.focused = @"street";
      Turn();
      Expect("another id moves it", In(@"street") && Lit(@"street") && !Lit(@"email"));
      Expect(":focus-within is on the box around it", Around(@"address"));

      gModel.sets = 0;
      Key(@"\t", 0);
      Turn();
      Expect("Tab: the model hears, once", In(@"city") && Is(gModel.focused, @"city") && gModel.sets == 1);
      Key([NSString stringWithFormat: @"%C", (unichar)NSBackTabCharacter], NSEventModifierFlagShift);
      Turn();
      Expect("Shift+Tab: two fields share an editor, and it still hears", Is(gModel.focused, @"street") && Lit(@"street") && !Lit(@"city"));

      gModel.sets = 0;
      gSetState = method_setImplementation(class_getInstanceMethod([TRNode class], @selector(setTrellisState:active:)), (IMP)SetState);
      gHasState = method_setImplementation(class_getInstanceMethod([TRNode class], @selector(hasTrellisState:)), (IMP)HasState);
      for (int i = 0; i < 20; i++) Key(@"x", 0);
      int looks = gLooks;
      Turn();
      Expect("a key press looks at no element's state", looks == 0);
      Expect("typing sets no state and writes nothing", gStates == 0 && gModel.sets == 0 && [[(NSTextField *)V(@"street") currentEditor].string length] == 20);

      gModel.focused = @"address";
      Turn();
      Expect("a group that has it already: nothing moves, nothing's written", In(@"street") && Is(gModel.focused, @"address"));
      gModel.focused = @"note";
      Turn();
      Expect("...a move does both", gStates > 0 && gLooks > 0);
      Expect("a textarea, whose text view is inside", In(@"note") && Lit(@"note") && Is(gModel.focused, @"note") && !Around(@"address"));
      gModel.focused = @"address";
      Turn();
      Expect("a group: its first", In(@"street") && Is(gModel.focused, @"address"));
      [gWin makeFirstResponder: V(@"name")];
      Turn();
      Expect("moved by code: the model hears", Is(gModel.focused, @"name") && Lit(@"name"));

      gModel.extra = YES;
      gModel.focused = @"more";
      Turn();
      Expect("one an <if> builds in the same turn", In(@"more") && Lit(@"more"));
      gModel.focused = @"send";
      Turn();
      Expect("disabled: it waits", In(@"more") && Is(gModel.focused, @"send"));
      gModel.ready = YES;
      Turn();
      Expect("...until it's enabled", In(@"send") && Lit(@"send") && !Lit(@"more"));
      gModel.hideCity = YES;
      Turn();
      gModel.focused = @"city";
      Turn();
      Expect("hidden: it waits", In(@"send"));
      gModel.hideCity = NO;
      Turn();
      Expect("...until it's shown", In(@"city"));
      gModel.focused = @"nobody";
      Turn();
      Expect("an id nobody has: the keyboard stays", In(@"city") && Is(gModel.focused, @"nobody"));
      [gWin makeFirstResponder: V(@"name")];
      Turn();
      Expect("...and the person's move is written over it", Is(gModel.focused, @"name"));

      [gWin makeFirstResponder: V(@"cell")];
      Turn();
      Expect("in an <each>'s row: no id, so nil", gModel.focused == nil && In(@"cell"));
      gModel.focused = @"name";
      Turn();
      [gWin makeFirstResponder: V(@"outside")];
      Turn();
      Expect("out of the element: nil", gModel.focused == nil && Lit(@"outside") && !Lit(@"name"));
      gModel.focused = @"name";
      Turn();
      gModel.focused = nil;
      Turn();
      Expect("nil gives it up", !In(@"form") && !Lit(@"name"));
      gModel.sets = 0;
      [gWin makeFirstResponder: V(@"outside")];
      gModel.focused = nil;
      Turn();
      Expect("nil leaves it alone elsewhere", In(@"outside") && gModel.sets == 1);

      gModel.focused = @"email";
      Turn();
      gModel.keep = @"email";
      gModel.sets = 0;
      [gWin makeFirstResponder: V(@"name")];
      for (int i = 0; i < 5; i++) Turn();
      printf("     sets %d\n", gModel.sets);
      Expect("a setter that changes it back: the keyboard goes back, and it ends", In(@"email") && Lit(@"email")
             && Is(gModel.focused, @"email") && gModel.sets <= 2);
      gModel.keep = nil;

      /* Views that go: no state is left behind. */
      gModel.focused = @"more";
      Turn();
      gModel.extra = NO;
      Turn();
      Expect("the focused element goes: the model isn't left naming it", !Is(gModel.focused, @"more"));
      gModel.extra = YES;
      Turn();
      Expect("...and one built again isn't lit unless it has it", Lit(@"more") == In(@"more"));

      /* Not on the group but on each field, as in SwiftUI. */
      TRBoxView *was = gRoot;
      gModel.focused = nil;
      d = [TRMarkupDocument documentWithString: @"<column><field id=\"p\" no-outlet=\"yes\" bind-focus=\"focused\"/>"
        @"<field id=\"q\" no-outlet=\"yes\" bind-focus=\"focused\"/></column>" name: @"g.trellis" error: &err];
      gRoot = [TRLoader loadDocument: d owner: nil options: opts error: &err];
      (void)was;
      [gWin setContentView: gRoot];
      [gRoot setFrame: NSMakeRect(0, 0, 400, 500)];
      [gRoot layoutTrellis];
      gModel.focused = @"p";
      Turn();
      BOOL p = In(@"p");
      [gWin makeFirstResponder: V(@"q")];
      Turn();
      Expect("bind-focus= on each field instead", p && Is(gModel.focused, @"q"));
      [gWin makeFirstResponder: V(@"p")];
      Turn();
      Expect("...in the other order too", Is(gModel.focused, @"p"));

      Expect("a path that isn't one", Says(@"<column bind-focus=\"!x\"/>", @"isn't a key path"));
      Expect(":focus only at the end", Says(@"<style>.a:focus .b { color: red; }</style><column/>", @"at the end only"));
      Expect("bind-state= can't set it", Says(@"<column bind-state=\"focus: extra\"/>", @"focus"));
      [gWin close];
      printf("FOCUS %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
