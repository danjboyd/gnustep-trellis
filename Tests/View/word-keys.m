/* Ctrl+Left/Right move by word in a text field and a text area, Shift
   extends the selection, Ctrl+Home/End go to the ends (GTK's keys;
   Daniel). Ctrl may arrive as Control or as Command (Daniel maps it);
   both work. Alt keeps GNUstep's own. GNUstep only (Cocoa keeps Option
   for words): SKIPs elsewhere. Prints WORDKEYS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

extern SEL TRTextWordCommand(NSEvent *e);

/* A text view that handles Ctrl+Home itself and asks for it first; and
   one that has its own -keyDown: but doesn't ask (keeps Trellis's words). */
@interface WKOwnKeys : NSTextView
@property (nonatomic) BOOL asks;
@property (nonatomic) NSUInteger keyDowns;
@end
@implementation WKOwnKeys
- (BOOL)tr_wantsKeyDownFirst:(NSEvent *)event
{
  return self.asks && [[event charactersIgnoringModifiers] isEqualToString:
                        [NSString stringWithFormat: @"%C", (unichar)NSHomeFunctionKey]];
}
- (void)keyDown:(NSEvent *)event { self.keyDowns++; }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSEvent *Key(NSWindow *w, unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: s charactersIgnoringModifiers: s
                         isARepeat: NO keyCode: 0];
}

int main(void)
{
  @autoreleasepool
    {
#ifndef GNUSTEP
      printf("SKIP word keys are GNUstep's (Cocoa keeps Option)\nWORDKEYS OK\n");
      return 0;
#else
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><field id=\"f\" no-outlet=\"yes\" value=\"alpha beta gamma\"/>"
        @"<textarea id=\"t\" no-outlet=\"yes\" style=\"height: 80px\"/></column>" name: @"w.trellis" error: &err];
      TRBoxView *b = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: b];
      [b layoutTrellis];
      [w orderFront: nil];
      NSTextField *f = (NSTextField *)[TRLoader viewWithIdentifier: @"f" inView: b];
      [f setStringValue: @"alpha beta gamma"];
      [w makeFirstResponder: f];
      NSTextView *fe = (NSTextView *)[w firstResponder];
      Expect("the field is editing (its field editor has the keyboard)", [fe isKindOfClass: [NSTextView class]]);
      [fe setSelectedRange: NSMakeRange(0, 0)];
      NSEventModifierFlags mods[2] = { NSEventModifierFlagControl, NSEventModifierFlagCommand };
      const char *names[2] = { "Control", "Command" };
      for (int k = 0; k < 2; k++)
        {
          NSEventModifierFlags m = mods[k];
          [fe setSelectedRange: NSMakeRange(0, 0)];
          [NSApp sendEvent: Key(w, NSRightArrowFunctionKey, m)];
          NSRange r1 = [fe selectedRange];
          [NSApp sendEvent: Key(w, NSRightArrowFunctionKey, m)];
          NSRange r2 = [fe selectedRange];
          printf("     %s+Right twice: %lu, %lu\n", names[k], (unsigned long)r1.location, (unsigned long)r2.location);
          Expect([[NSString stringWithFormat: @"%s+Right moves a word at a time", names[k]] UTF8String],
                 r1.length == 0 && r1.location == 5 && r2.location == 10);
          [NSApp sendEvent: Key(w, NSLeftArrowFunctionKey, m)];
          Expect([[NSString stringWithFormat: @"%s+Left moves back a word", names[k]] UTF8String],
                 [fe selectedRange].location == 6 && [fe selectedRange].length == 0);
          [NSApp sendEvent: Key(w, NSRightArrowFunctionKey, m | NSEventModifierFlagShift)];
          NSRange sel = [fe selectedRange];
          Expect([[NSString stringWithFormat: @"%s+Shift+Right selects the word", names[k]] UTF8String],
                 sel.location == 6 && sel.length == 4 && [[[fe string] substringWithRange: sel] isEqualToString: @"beta"]);
          [NSApp sendEvent: Key(w, NSHomeFunctionKey, m)];
          Expect([[NSString stringWithFormat: @"%s+Home goes to the start", names[k]] UTF8String],
                 NSEqualRanges([fe selectedRange], NSMakeRange(0, 0)));
          [NSApp sendEvent: Key(w, NSEndFunctionKey, m | NSEventModifierFlagShift)];
          Expect([[NSString stringWithFormat: @"%s+Shift+End selects to the end", names[k]] UTF8String],
                 NSEqualRanges([fe selectedRange], NSMakeRange(0, 16)));
        }
      Expect("Alt+Left is left to GNUstep's bindings (no Trellis command)",
             TRTextWordCommand(Key(w, NSLeftArrowFunctionKey, NSEventModifierFlagOption)) == NULL
             && TRTextWordCommand(Key(w, NSLeftArrowFunctionKey, NSEventModifierFlagOption | NSEventModifierFlagControl)) == NULL);
      Expect("a plain arrow isn't a word key", TRTextWordCommand(Key(w, NSLeftArrowFunctionKey, 0)) == NULL);

      NSTextView *ta = (NSTextView *)[TRLoader viewWithIdentifier: @"t" inView: b];
      if (![ta isKindOfClass: [NSTextView class]])
        for (NSView *v in [[TRLoader viewWithIdentifier: @"t" inView: b] subviews])
          if ([v isKindOfClass: [NSClipView class]]) ta = (NSTextView *)[(NSClipView *)v documentView];
      if ([ta isKindOfClass: [NSTextView class]])
        {
          [ta setString: @"one two\nthree four"];
          [w makeFirstResponder: ta];
          [ta setSelectedRange: NSMakeRange(18, 0)];
          [NSApp sendEvent: Key(w, NSLeftArrowFunctionKey, NSEventModifierFlagCommand | NSEventModifierFlagShift)];
          NSRange sel = [ta selectedRange];
          Expect("in a text area too: Ctrl+Shift+Left selects the last word",
                 [[[ta string] substringWithRange: sel] isEqualToString: @"four"]);
        }
      else Expect("found the text area's text view", NO);

      /* Asking first (since 0.14.1). */
      WKOwnKeys *own = [[WKOwnKeys alloc] initWithFrame: NSMakeRect(0, 0, 200, 40)];
      [own setString: @"alpha beta"];
      [b addSubview: own];
      own.asks = YES;
      [w makeFirstResponder: own];
      [own setSelectedRange: NSMakeRange(10, 0)];
      [NSApp sendEvent: Key(w, NSHomeFunctionKey, NSEventModifierFlagControl)];
      Expect("a text view that asks first gets Ctrl+Home in its own -keyDown:",
             own.keyDowns == 1 && [own selectedRange].location == 10);
      [NSApp sendEvent: Key(w, NSLeftArrowFunctionKey, NSEventModifierFlagControl)];
      Expect("it asked only for Ctrl+Home: Ctrl+Left still moves by word",
             own.keyDowns == 1 && [own selectedRange].location == 6);
      own.asks = NO;
      [own setSelectedRange: NSMakeRange(10, 0)];
      [NSApp sendEvent: Key(w, NSHomeFunctionKey, NSEventModifierFlagControl)];
      Expect("a text view that doesn't ask keeps Trellis's Ctrl+Home",
             own.keyDowns == 1 && [own selectedRange].location == 0);
      [own removeFromSuperview];
      [w close];
#endif
    }
  printf("%s\n", gFail ? "WORDKEYS FAIL" : "WORDKEYS OK");
  return gFail ? 1 : 0;
}
