/* Which document's Return button a Return presses when a window holds more
   than one (GNUstep; real key events through -sendEvent:):
   - a document that is the window's content, or all there is in it, takes
     Return from anywhere, as an AppKit default button does;
   - any other only while the keyboard is in it: a field, a check box, a
     button; never from another document, a plain view or no view at all,
     whichever document comes first; one inside another keeps its own;
   - a dialog over such a window keeps its Return;
   - in a text area Return is a new line.
   Prints RETURNDOCUMENTS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSMutableString *gLog;
@interface Own : NSObject
@property (nonatomic, copy) NSString *who;
@end
@implementation Own
- (void)send:(id)s { [gLog appendString: self.who]; }
- (void)other:(id)s { [gLog appendString: @"other"]; }
@end

@interface Plain : NSView
@end
@implementation Plain
- (BOOL)acceptsFirstResponder { return YES; }
@end

static NSWindow *gWin;
static Own *gA, *gB;

static TRMarkupDocument *Markup(NSString *who, NSString *attr, NSError **err)
{
  NSString *m = @"<column no-outlet=\"yes\" id=\"rootX\" ATTR><field no-outlet=\"yes\" id=\"fX\"/><textarea no-outlet=\"yes\" id=\"tX\"/>"
    @"<checkbox no-outlet=\"yes\" id=\"cX\" title=\"C\"/><button no-outlet=\"yes\" id=\"bX\" action=\"other:\">Other</button>"
    @"<column no-outlet=\"yes\" id=\"slotX\"/><row-list><list-row title=\"Row\" no-outlet=\"yes\" id=\"rX\" action=\"other:\"/></row-list>"
    @"<button no-outlet=\"yes\" id=\"pX\" kind=\"primary\" default=\"yes\" action=\"send:\">Send</button></column>";
  m = [[m stringByReplacingOccurrencesOfString: @"X\"" withString: [who stringByAppendingString: @"\""]]
        stringByReplacingOccurrencesOfString: @"ATTR" withString: attr];
  return [TRMarkupDocument documentWithString: m name: who error: err];
}

static TRBoxView *Doc(Own *o, NSString *attr)
{
  NSError *err = nil;
  TRMarkupDocument *d = Markup(o.who, attr, &err);
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: o error: &err] : nil;
  if (b == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  return b;
}

static void Turn(NSTimeInterval s)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

/* What a Return typed in `w` presses with the keyboard in v (nil: nowhere). */
static NSUInteger gMods;
static NSString *PressKey(NSWindow *w, NSView *v, NSString *key)
{
  if ([v isKindOfClass: [NSScrollView class]]) v = [(NSScrollView *)v documentView];
  [w makeFirstResponder: nil];
  if (v != nil) [w makeFirstResponder: v];
  [gLog setString: @""];
  for (int up = 0; up < 2; up++)
    [NSApp sendEvent: [NSEvent keyEventWithType: up ? NSEventTypeKeyUp : NSEventTypeKeyDown location: NSZeroPoint modifierFlags: gMods
                                      timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [w windowNumber]
                                        context: nil characters: key charactersIgnoringModifiers: key isARepeat: NO keyCode: 36]];
  Turn(0.02);
  return [gLog copy];
}
static NSString *Press(NSView *v) { return PressKey(gWin, v, @"\r"); }

#define V(box, i) [TRLoader viewWithIdentifier: @i inView: box]

/* From each place in a document: all `want`? But in its text area Return
   is a new line and presses nothing. */
static BOOL All(TRBoxView *box, NSString *who, NSString *want)
{
  BOOL ok = YES;
  NSTextView *ta = (NSTextView *)[TRLoader viewWithIdentifier: [@"t" stringByAppendingString: who] inView: box];
  if ([ta isKindOfClass: [NSScrollView class]]) ta = [(NSScrollView *)ta documentView];
  NSUInteger lines = [[ta string] length];
  if (![Press(ta) isEqualToString: @""] || [[ta string] length] != lines + 1)
    {
      printf("     from t%s: \"%s\", %lu new\n", [who UTF8String], [gLog UTF8String], (unsigned long)([[ta string] length] - lines));
      ok = NO;
    }
  for (NSString *i in @[@"f", @"c", @"b"])
    {
      NSString *got = Press([TRLoader viewWithIdentifier: [i stringByAppendingString: who] inView: box]);
      if ([got isEqualToString: want]) continue;
      printf("     from %s%s: \"%s\"\n", [i UTF8String], [who UTF8String], [got UTF8String]);
      ok = NO;
    }
  return ok;
}

/* A window with these views side by side in a plain content view. */
static void Window(NSArray *views)
{
  [gWin close];
  gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400) styleMask: NSWindowStyleMaskTitled
                                       backing: NSBackingStoreBuffered defer: NO];
  [gWin setReleasedWhenClosed: NO];
  NSView *cv = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 400)];
  [gWin setContentView: cv];
  CGFloat x = 0, each = 600.0 / [views count];
  for (NSView *v in views)
    {
      [cv addSubview: v];
      [v setFrame: NSMakeRect(x, 0, each, 400)];
      if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v layoutTrellis];
      x += each;
    }
  [gWin makeKeyAndOrderFront: nil];
  Turn(0.05);
}

static void Filling(void)
{
  TRBoxView *a = Doc(gA, @"");
  Window(@[]);
  [gWin setContentView: a];
  [a layoutTrellis];
  Expect("the window is key, and the document its content", [gWin isKeyWindow] && [gWin contentView] == a);
  Expect("a document that is the window's content takes Return from anywhere",
         All(a, @"A", @"A") && [Press(nil) isEqualToString: @"A"]);

  a = Doc(gA, @"");
  Window(@[a]);
  Expect("...Enter too, but not from a row, which it activates",
         [PressKey(gWin, nil, @"\x03") isEqualToString: @"A"] && [PressKey(gWin, V(a, "rA"), @"\x03") isEqualToString: @"other"]);
  Expect("...and one that is all there is in a plain content view",
         All(a, @"A", @"A") && [Press(nil) isEqualToString: @"A"]);
  [a setFrame: NSMakeRect(0, 0, 300, 400)];
  [a layoutTrellis];
  Expect("...but not one that fills half of it", [Press(nil) isEqualToString: @""] && All(a, @"A", @"A"));

}

static void Several(void)
{
  Plain *plain = [Plain new];
  for (int swap = 0; swap < 2; swap++)
    {
      TRBoxView *a = Doc(gA, @""), *b = Doc(gB, @"");
      Window(swap ? @[b, a, plain] : @[a, b, plain]);
      Expect(swap ? "two documents, the other way round: each takes its own Return" : "two documents: each takes its own Return",
             All(a, @"A", @"A") && All(b, @"B", @"B"));
      Expect("...and none from a plain view or from nowhere",
             [Press(plain) isEqualToString: @""] && [Press(nil) isEqualToString: @""]);
      Expect("...nor Enter, which goes to a row first and then to its document's button",
             [PressKey(gWin, plain, @"\x03") isEqualToString: @""] && [PressKey(gWin, V(b, "cB"), @"\x03") isEqualToString: @"B"]
             && [PressKey(gWin, V(b, "rB"), @"\x03") isEqualToString: @"other"]);
      [(NSButton *)V(b, "pB") setEnabled: NO];
      [b layoutTrellis];
      Expect("...and nothing when its own button is disabled, not the other's",
             [Press(V(b, "cB")) isEqualToString: @""] && [Press(V(a, "cA")) isEqualToString: @"A"]);
    }
  {
    TRBoxView *a = Doc(gA, @""), *b = Doc(gB, @"");
    Window(@[a, b]);
    gMods = NSEventModifierFlagCommand;
    NSString *got = Press(nil), *in = Press(V(a, "cA"));
    gMods = 0;
    Expect("Command-Return is another key: it presses neither", [got isEqualToString: @""] && [in isEqualToString: @""]);
  }
  /* A lone document, joined by another. */
  TRBoxView *a = Doc(gA, @""), *b = Doc(gB, @"");
  Window(@[a]);
  BOOL alone = [Press(nil) isEqualToString: @"A"];
  [[gWin contentView] addSubview: b];   /* over it: a's own frame, and so its layout, stay as they were */
  [b setFrame: NSMakeRect(300, 0, 300, 400)];
  Expect("a document joined by another stops taking the window's Return",
         alone && [Press(nil) isEqualToString: @""] && [PressKey(gWin, nil, @"\x03") isEqualToString: @""] && [Press(V(b, "cB")) isEqualToString: @"B"]);

  /* One inside another's box. */
  a = Doc(gA, @"");
  b = Doc(gB, @"");
  Window(@[]);
  [gWin setContentView: a];
  [(TRBoxView *)V(a, "slotA") addSubview: b style: @""];
  [a layoutTrellis];
  Expect("a document inside another keeps its Return, the outer one the rest",
         All(b, @"B", @"B") && All(a, @"A", @"A") && [Press(nil) isEqualToString: @"A"]);
  Expect("...and Enter too", [PressKey(gWin, V(b, "cB"), @"\x03") isEqualToString: @"B"]
         && [PressKey(gWin, nil, @"\x03") isEqualToString: @"A"]);
}

/* A button whose class has its own -performKeyEquivalent: may refuse
   Return (aimanager's Send, while a terminal in the page has the
   keyboard): it's asked, not clicked. */
static BOOL gRefuse;
@interface Refuser : NSButton
@end
@implementation Refuser
- (BOOL)performKeyEquivalent:(NSEvent *)e { return gRefuse ? NO : [super performKeyEquivalent: e]; }
@end
static void Refuses(void)
{
  Plain *plain = [Plain new];
  TRBoxView *a = Doc(gA, @""), *b = Doc(gB, @"");
  Window(@[a, b, plain]);
  /* Its Send swapped for one of a class that overrides -performKeyEquivalent:. */
  NSButton *p = (NSButton *)V(a, "pA");
  Refuser *r = [[Refuser alloc] initWithFrame: [p frame]];
  [r setTitle: [p title]];
  [r setTarget: [p target]];
  [r setAction: [p action]];
  [r setKeyEquivalent: [p keyEquivalent]];
  [[p superview] replaceSubview: p with: r];
  [a layoutTrellis];
  gRefuse = YES;
  NSString *refused = Press(V(a, "cA"));
  gRefuse = NO;
  NSString *taken = Press(V(a, "cA"));
  printf("     refusing: '%s', taking: '%s'\n", [refused UTF8String], [taken UTF8String]);
  Expect("a Return button that refuses its key equivalent isn't clicked", [refused isEqualToString: @""]);
  Expect("...and one that takes it is", [taken isEqualToString: @"A"]);
  Expect("...the other document's isn't pressed either way", [Press(V(b, "cB")) isEqualToString: @"B"]);
  /* One whose override only calls super still takes Enter, and Ctrl+Return from a text area. */
  NSString *enter = PressKey(gWin, V(a, "cA"), @"\x03");
  gMods = NSEventModifierFlagControl;
  NSString *ctrl = PressKey(gWin, V(a, "tA"), @"\r");
  gMods = 0;
  printf("     taking: Enter '%s', Ctrl+Return in the text area '%s'\n", [enter UTF8String], [ctrl UTF8String]);
  Expect("...and takes Enter, and Ctrl+Return from a text area, through super", [enter isEqualToString: @"A"] && [ctrl isEqualToString: @"A"]);
  /* Refused with the keyboard in its document: neither button is pressed. */
  gRefuse = YES;
  NSString *e2 = PressKey(gWin, V(a, "cA"), @"\x03"), *r2 = Press(V(a, "cA"));
  gRefuse = NO;
  printf("     refusing: Enter '%s', Return '%s'\n", [e2 UTF8String], [r2 UTF8String]);
  Expect("a refusal ends there: no other document's button is pressed", [e2 isEqualToString: @""] && [r2 isEqualToString: @""]);
}

static void Dialog(void)
{
  TRBoxView *a = Doc(gA, @""), *b = Doc(gB, @"");
  Window(@[a, b]);
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column no-outlet=\"yes\"><dialog no-outlet=\"yes\" id=\"ask\" title=\"Send it?\">"
    @"<checkbox no-outlet=\"yes\" id=\"dc\" title=\"C\"/>"
    @"<button kind=\"secondary\">No</button><button kind=\"primary\" action=\"send:\">Yes</button></dialog></column>" name: @"ask" error: &err];
  Own *o = [Own new];
  o.who = @"dialog";
  TRBoxView *holder = d ? [TRLoader loadDocument: d owner: o error: &err] : nil;
  TRDialog *dlg = (TRDialog *)V(holder, "ask");
  if (dlg == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  [gWin makeFirstResponder: V(a, "fA")];
  [dlg beginForWindow: gWin completion: nil];
  Turn(0.1);
  NSWindow *p = [NSApp keyWindow];
  NSString *got = p != nil && p != gWin ? PressKey(p, nil, @"\r") : @"no panel";
  if (![got isEqualToString: @"dialog"]) printf("     \"%s\"\n", [got UTF8String]);
  Expect("a dialog over them takes Return from anywhere in it", [got isEqualToString: @"dialog"]);
}

int main(void)
{
#ifndef GNUSTEP
  printf("RETURNDOCUMENTS OK (AppKit's own rule here)\n");
  return 0;
#endif
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gLog = [NSMutableString new];
      gA = [Own new]; gA.who = @"A";
      gB = [Own new]; gB.who = @"B";
      Filling();
      Several();
      Refuses();
      Dialog();
      [gWin close];
      printf("%s\n", gFail ? "RETURNDOCUMENTS FAIL" : "RETURNDOCUMENTS OK");
    }
  return gFail ? 1 : 0;
}
