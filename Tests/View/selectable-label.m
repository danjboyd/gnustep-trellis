/* Text selected in a label the app made selectable, then the focus moved on
   (headless; GNUstep): the cell's value is set while the label still has its
   field editor, where -stringValue asks the control to validate, which sets
   the value again. 0.14.5 went round until the stack ran out. The same for
   one the app made editable (Workforce), typed in: its value read, set and
   emptied, then left.
   Prints SELECTABLELABEL OK. */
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

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"width: 260px; padding: 8px; gap: 6px\">"
        @"<label id=\"a\" no-outlet=\"yes\">Some text to copy</label>"
        @"<button id=\"b\" no-outlet=\"yes\">Next</button></column>" name: @"s.trellis" error: &err];
      TRBoxView *box = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      Expect("the document loads", box != nil);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 260, 100) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [w makeKeyAndOrderFront: nil];
      NSTextField *a = (NSTextField *)[TRLoader viewWithIdentifier: @"a" inView: box];
      NSButton *b = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: box];
      [a setSelectable: YES];

      [a selectText: nil];
      Expect("the label's text is selected", [a currentEditor] != nil);
      [w makeFirstResponder: b];
      Expect("the focus moves on", [a currentEditor] == nil);
      Expect("the text is as it was", [[a stringValue] isEqualToString: @"Some text to copy"]);

      [a selectText: nil];
      [[a cell] setStringValue: @"Set meanwhile"];
      Expect("a value set on the cell while its text is selected comes back", YES);
      [w makeFirstResponder: b];

      [a setStringValue: @""];
      [a selectText: nil];
      [w makeFirstResponder: b];
      Expect("an empty one too", [[a stringValue] length] == 0);

      [a setEditable: YES];
      [a setStringValue: @"Some text"];
      [a selectText: nil];
      NSTextView *ed = (NSTextView *)[a currentEditor];
      [ed insertText: @"typed"];
      Expect("typed in an editable one: read while it's edited", ed != nil && [[a stringValue] isEqualToString: @"typed"]);
      [a setStringValue: @"set"];
      Expect("...set", [[a stringValue] isEqualToString: @"set"]);
      [a setObjectValue: @"object"];
      Expect("...set as an object", [[a stringValue] isEqualToString: @"object"]);
      [a setStringValue: @""];
      Expect("...emptied", [[a stringValue] length] == 0);
      [a setStringValue: @"kept"];
      [w makeFirstResponder: b];
      Expect("...and left", [a currentEditor] == nil && [[a stringValue] isEqualToString: @"kept"]);
      [w close];
    }
  if (gFail) { printf("%d FAIL\n", gFail); return 1; }
  printf("SELECTABLELABEL OK\n");
  return 0;
}
