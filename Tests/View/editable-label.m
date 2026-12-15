/* <label editable="in-place"> (headless; cardtable): a label until clicked
   (or Return/Space while focused), then an editor in place; leaving or
   Return saves and sends the action only when the text changed; Escape
   restores; max-length caps it; <text> is multi-line. Prints
   EDITABLELABEL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TREditableLabel.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Owner : NSObject
@property (nonatomic, strong) TREditableLabel *title, *note;
@property (nonatomic) int renamed;
@property (nonatomic, copy) NSString *last;
@end
@implementation Owner
- (void)renamed:(id)s { self.renamed++; self.last = [s stringValue]; }
@end

static NSEvent *Key(NSWindow *w, NSString *c)
{
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: c charactersIgnoringModifiers: c
                         isARepeat: NO keyCode: 0];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><label id=\"title\" kind=\"title\" editable=\"in-place\" max-length=\"12\" action=\"renamed:\">Parser</label>"
        @"<text id=\"note\" editable=\"in-place\">A longer note that wraps</text></column>" name: @"e.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: o options: nil error: &err];
      if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 400, 200)];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      TREditableLabel *t = o.title;
      Expect("a label until edited (not editable, no background), but a Tab stop",
             [t isKindOfClass: [TREditableLabel class]] && ![t isEditable] && ![t drawsBackground] && [t acceptsFirstResponder]);
      NSEvent *click = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(10, 10) modifierFlags: 0
                                         timestamp: 0 windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
      [t mouseDown: click];
      Expect("a click edits it in place (a field editor on it)", t.editingInPlace && [t currentEditor] != nil);
      [[t currentEditor] setString: @"Parser v2"];
      [w makeFirstResponder: nil];
      Expect("leaving saves: the action, once, with the new text", !t.editingInPlace && o.renamed == 1
             && [o.last isEqualToString: @"Parser v2"] && ![t isEditable]);
      [t beginEditingInPlace];
      [w makeFirstResponder: nil];
      Expect("...no change, no action", o.renamed == 1);
      [t beginEditingInPlace];
      NSTextView *ed = (NSTextView *)[t currentEditor];
      [ed setString: @"Gone"];
      [ed doCommandBySelector: @selector(cancelOperation:)];
      Expect("Escape restores the old text, no action", !t.editingInPlace && [[t stringValue] isEqualToString: @"Parser v2"] && o.renamed == 1);
      [w makeFirstResponder: t];
      [t keyDown: Key(w, @"\r")];
      Expect("Return while it has the keyboard starts editing", t.editingInPlace);
      ed = (NSTextView *)[t currentEditor];
      [ed setString: @"x"];
      [ed insertText: @"abcdefghijklmnop"];
      Expect("max-length caps the text", [[ed string] length] == 12);
      [ed doCommandBySelector: @selector(insertNewline:)];
      Expect("...and Return saves it", !t.editingInPlace && o.renamed == 2 && [o.last length] == 12);
      Expect("a <text editable=in-place> wraps (several lines)", o.note.multiLine && [[o.note cell] wraps]);
      NSError *bad = nil;
      TRBoxView *bb = [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column><label editable=\"yes\">A</label></column>"
                                                                                 name: @"b.trellis" error: NULL] owner: nil options: nil error: &bad];
      Expect("editable= other than in-place is an error", bb == nil && [[bad localizedDescription] rangeOfString: @"use in-place"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "EDITABLELABEL FAIL" : "EDITABLELABEL OK");
  return gFail ? 1 : 0;
}
