/* Escape and the keyboard through a sheet's steps (fun-themes' cases):
   - a name page, then a picker of two steps, all swapped in one window
     with +replaceBox:...: the first Escape calls back: once, the second
     cancel: once, and the name page comes back with its text and the
     keyboard in the field;
   - a suggestions <popover> opened from a field, closed by Escape: the
     field still has the keyboard, with the insertion point where it was.
   Prints ESCAPESTEPS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSString *const kName =
  @"<column id=\"root\"><field id=\"name\"/><button id=\"pick\" action=\"pick:\">Choose</button></column>";
static NSString *const kList =
  @"<column id=\"root\"><field id=\"filter\"/><button id=\"more\" action=\"more:\">More</button>"
  @"<form-actions><button action=\"cancel:\">Cancel</button><button kind=\"primary\" action=\"choose:\">Choose</button></form-actions></column>";
static NSString *const kDetail =
  @"<column id=\"root\"><field id=\"note\"/>"
  @"<form-actions><button action=\"back:\">Back</button><button kind=\"primary\" action=\"choose:\">Choose</button></form-actions></column>";

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

@interface Owner : NSObject
@property (nonatomic, strong) TRBoxView *page;
@property (nonatomic, strong) NSWindow *window;
@property (nonatomic, copy) NSString *name;
@property (nonatomic) int backs, cancels;
@end
@implementation Owner
- (void)show:(NSString *)src first:(NSString *)first
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"steps.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.bindsOutlets = NO;
  self.page = self.page ? [TRLoader replaceBox: self.page withDocument: d owner: self options: o error: &err]
                        : [TRLoader loadDocument: d owner: self options: o error: &err];
  if (self.page == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  if ([self.window contentView] != self.page) [self.window setContentView: self.page];
  [self.page layoutTrellis];
  if (first) [self.window makeFirstResponder: V(self.page, first)];
}
- (void)pick:(id)sender
{
  self.name = [(NSTextField *)V(self.page, @"name") stringValue];
  [self show: kList first: @"filter"];
}
- (void)more:(id)sender { [self show: kDetail first: @"note"]; }
- (void)back:(id)sender { self.backs++; [self show: kList first: @"filter"]; }
- (void)cancel:(id)sender
{
  self.cancels++;
  [self show: kName first: nil];
  [(NSTextField *)V(self.page, @"name") setStringValue: self.name];
  [self.window makeFirstResponder: V(self.page, @"name")];
}
- (void)choose:(id)sender {}
@end

static void Key(NSWindow *w, NSString *ch)
{
  NSEvent *e = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: [w windowNumber]
                                 context: nil characters: ch charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
  if (![w performKeyEquivalent: e]) [w sendEvent: e];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
}

/* Is the field the one being edited? */
static NSText *Editing(NSWindow *w, NSView *field)
{
  NSText *ed = [(NSTextField *)field currentEditor];
  return ed != nil && [w firstResponder] == ed ? ed : nil;
}

static NSWindow *Window(void)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 320, 220) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  return w;
}

@interface Forward : NSObject <NSTextFieldDelegate>
@property (nonatomic, weak) TRPopover *pop;
@end
@implementation Forward
- (BOOL)control:(NSControl *)c textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd { return [self.pop trellisHandleCommand: cmd]; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      NSWindow *w = o.window = Window();
      [o show: kName first: @"name"];
      [w makeKeyAndOrderFront: nil];
      [w makeFirstResponder: V(o.page, @"name")];
      [Editing(w, V(o.page, @"name")) insertText: @"Fern"];
      [(NSButton *)V(o.page, @"pick") performClick: nil];
      [(NSButton *)V(o.page, @"more") performClick: nil];
      Expect("the second step has the keyboard", Editing(w, V(o.page, @"note")) != nil);
      Key(w, @"\e");
      printf("     back %d, cancel %d\n", o.backs, o.cancels);
      Expect("the first Escape goes back, once", o.backs == 1 && o.cancels == 0 && Editing(w, V(o.page, @"filter")) != nil);
      Key(w, @"\e");
      printf("     back %d, cancel %d\n", o.backs, o.cancels);
      Expect("the second cancels, once", o.backs == 1 && o.cancels == 1 && V(o.page, @"filter") == nil);
      NSTextField *name = (NSTextField *)V(o.page, @"name");
      Expect("the name field has the keyboard and its text", Editing(w, name) != nil && [[name stringValue] isEqualToString: @"Fern"]);
      Key(w, @"\e");
      Expect("a third Escape calls neither", o.backs == 1 && o.cancels == 1);
      [w close];

      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><field id=\"to\"/><popover id=\"pop\" anchor=\"to\" kind=\"suggestions\" action=\"picked:\" style=\"width: 200px\">"
        @"<row><label>Ada</label></row><row><label>Bo</label></row></popover></column>" name: @"pop.trellis" error: &err];
      TRBoxView *page = [TRLoader loadDocument: d owner: nil error: &err];
      if (page == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *pw = Window();
      [pw setContentView: page];
      [pw makeKeyAndOrderFront: nil];
      [page layoutTrellis];
      NSTextField *to = (NSTextField *)V(page, @"to");
      TRPopover *pop = (TRPopover *)V(page, @"pop");
      Forward *f = [Forward new];
      f.pop = pop;
      [to setDelegate: f];
      [pw makeFirstResponder: to];
      [Editing(pw, to) insertText: @"green"];
      [Editing(pw, to) setSelectedRange: NSMakeRange(2, 0)];
      [pop show];
      Expect("the pop-over shows, and the field keeps the keyboard", [pop isShown] && Editing(pw, to) != nil);
      [Editing(pw, to) doCommandBySelector: @selector(moveDown:)];
      Expect("Down picks a row", pop.selectedIndex == 0);
      [Editing(pw, to) doCommandBySelector: @selector(cancelOperation:)];
      NSText *ed = Editing(pw, to);
      Expect("Escape closes it", ![pop isShown]);
      Expect("the field has the keyboard, its text and the insertion point",
             ed != nil && [[ed string] isEqualToString: @"green"] && NSEqualRanges([ed selectedRange], NSMakeRange(2, 0)));
      [ed insertText: @"X"];
      Expect("typing goes on from there", [[ed string] isEqualToString: @"grXeen"]);
      [pw close];
      printf("%s\n", gFail ? "ESCAPESTEPS FAIL" : "ESCAPESTEPS OK");
    }
  return gFail ? 1 : 0;
}
