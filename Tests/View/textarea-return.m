/* Return in a several-line text area is a new line, not the form's primary
   button's (App Starter: a regular window; a <dialog> had this already).
   GNUstep: Control or Command with Return presses the primary from there.
   Prints TEXTAREARETURN OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Own : NSObject
@property (nonatomic) NSInteger pressed;
@end
@implementation Own
- (void)doSendBack:(id)s { self.pressed++; }
@end

static NSWindow *gWin;
static NSEvent *Key(NSString *key, NSEventModifierFlags m)
{
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m
                         timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [gWin windowNumber] context: nil
                        characters: key charactersIgnoringModifiers: key isARepeat: NO keyCode: 36];
}

static NSTextView *Text(TRBoxView *b, NSString *ident)
{
  id v = [TRLoader viewWithIdentifier: ident inView: b];
  return [v isKindOfClass: [NSScrollView class]] ? [(NSScrollView *)v documentView] : v;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      Own *o = [Own new];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><textarea id=\"tarea\" no-outlet=\"yes\"/><field id=\"name\" no-outlet=\"yes\"/>"
        @"<form-actions><button no-outlet=\"yes\" kind=\"secondary\">Cancel</button>"
        @"<button id=\"go\" no-outlet=\"yes\" kind=\"primary\" action=\"doSendBack:\">Start</button></form-actions></column>" name: @"form" error: &err];
      TRBoxView *b = d ? [TRLoader loadDocument: d owner: o error: &err] : nil;
      if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 300) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: b];
      [b layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      NSTextView *t = Text(b, @"tarea");
      [gWin makeFirstResponder: t];
      for (NSString *k in @[@"\r", @"\x03"])
        {
          Expect("Return, then Enter, in the text area isn't a button's", ![gWin performKeyEquivalent: Key(k, 0)] && o.pressed == 0);
          NSUInteger n = [[t string] length];
          [NSApp sendEvent: Key(k, 0)];
          if ([k isEqualToString: @"\r"]) Expect("...typed, it's a new line", [[t string] length] == n + 1 && o.pressed == 0);
        }
#ifdef GNUSTEP
      Expect("Control and Command with Return are the primary's",
             [gWin performKeyEquivalent: Key(@"\r", NSEventModifierFlagControl)] && o.pressed == 1
             && [gWin performKeyEquivalent: Key(@"\r", NSEventModifierFlagCommand)] && o.pressed == 2);
      Expect("...not with Shift too",
             ![gWin performKeyEquivalent: Key(@"\r", NSEventModifierFlagCommand | NSEventModifierFlagShift)] && o.pressed == 2);
      [(NSButton *)[TRLoader viewWithIdentifier: @"go" inView: b] setEnabled: NO];
      Expect("...nor when it's disabled", ![gWin performKeyEquivalent: Key(@"\r", NSEventModifierFlagControl)] && o.pressed == 2);
      [(NSButton *)[TRLoader viewWithIdentifier: @"go" inView: b] setEnabled: YES];
#endif
      o.pressed = 0;
      [t setEditable: NO];
      [gWin makeFirstResponder: t];
      [NSApp sendEvent: Key(@"\r", 0)];
      Expect("a text area that can't be typed in leaves Return to it", o.pressed == 1);
      [gWin makeFirstResponder: [TRLoader viewWithIdentifier: @"name" inView: b]];
      [NSApp sendEvent: Key(@"\r", 0)];
      Expect("...and so does a field", o.pressed == 2);
      [gWin close];
      printf("%s\n", gFail ? "TEXTAREARETURN FAIL" : "TEXTAREARETURN OK");
    }
  return gFail ? 1 : 0;
}
