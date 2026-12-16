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
@property (nonatomic, strong) TREditableLabel *title, *note, *summary;
@property (nonatomic) int renamed, closed, limits, begins, ends;
@property (nonatomic) BOOL refuseEmpty;
@property (nonatomic, copy) NSString *last;
@end
@implementation Owner
- (void)renamed:(id)s { self.renamed++; self.last = [s stringValue]; }
- (void)closeIt:(id)s { self.closed++; }
- (BOOL)editableLabel:(TREditableLabel *)l shouldSaveText:(NSString *)t { return !(self.refuseEmpty && [t length] == 0); }
- (void)editableLabelDidReachMaxLength:(TREditableLabel *)l { self.limits++; }
- (void)editableLabelDidBeginEditing:(TREditableLabel *)l { self.begins++; }
- (void)editableLabelDidEndEditing:(TREditableLabel *)l { self.ends++; }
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
        @"<text id=\"note\" editable=\"in-place\" max-lines=\"3\" style=\"width: 160px\">A longer note that wraps</text>"
        @"<box style=\"background-color: #1c71d8; padding: 4px\"><label id=\"summary\" editable=\"in-place\" placeholder=\"Add a summary\" action=\"renamed:\" style=\"color: #ffffff\"></label></box>"
        @"<button id=\"close\" no-outlet=\"yes\" action=\"closeIt:\">Close</button></column>" name: @"e.trellis" error: &err];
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
      /* cardtable's six. */
      TREditableLabel *sm = o.summary;
      [(NSButton *)[TRLoader viewWithIdentifier: @"close" inView: root] setKeyEquivalent: @"\e"];   /* "Close (Esc)" */
      Expect("placeholder=: an empty label shows the hint, which isn't its text",
             [[sm placeholderString] isEqualToString: @"Add a summary"] && [[sm stringValue] length] == 0);
      [sm beginEditingInPlace];
      NSColor *tc = [[sm textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      NSColor *want = [[NSColor textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect("editing: the theme's text colour (a white heading on blue isn't edited white on white), and the hint isn't edited",
             sm.editingInPlace && [[[sm currentEditor] string] length] == 0 && tc && want
             && fabs([tc redComponent] - [want redComponent]) < 0.01 && fabs([tc greenComponent] - [want greenComponent]) < 0.01
             && o.begins >= 1);
      /* Escape through the application, with a button whose key is Escape. */
      [NSApp sendEvent: Key(w, @"\e")];
      NSColor *back = [[sm textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect("Escape cancels the edit even with an Escape button in the window (not pressed), and the label's colour returns",
             !sm.editingInPlace && o.closed == 0 && back && [back redComponent] > 0.99 && [back blueComponent] > 0.99 && o.ends >= 1);
      /* (Headless there's no key window for NSApp to hand the key to: ask
         the label and the window directly.) */
      Expect("...not editing: the label lets Escape go, and it's the button's again",
             !TREditableLabelTakesKey(Key(w, @"\e")) && [w performKeyEquivalent: Key(w, @"\e")] && o.closed == 1);
      /* Refusing a save. */
      o.refuseEmpty = YES;
      [t beginEditingInPlaceWithText: @"" original: [t stringValue]];
      int before = o.renamed;
      [(NSTextView *)[t currentEditor] doCommandBySelector: @selector(insertNewline:)];
      Expect("shouldSaveText: NO keeps the editor open on Return, no action", t.editingInPlace && o.renamed == before);
      [(NSTextView *)[t currentEditor] setString: @"Kept"];
      [(NSTextView *)[t currentEditor] doCommandBySelector: @selector(insertNewline:)];
      Expect("...a text it accepts saves", !t.editingInPlace && o.renamed == before + 1 && [[t stringValue] isEqualToString: @"Kept"]);
      /* Reopening with given text. */
      [t beginEditingInPlaceWithText: @"Typed earlier" original: @"Kept"];
      Expect("beginEditingInPlaceWithText:original: opens with the given text", [[[t currentEditor] string] isEqualToString: @"Typed earlier"]);
      [(NSTextView *)[t currentEditor] doCommandBySelector: @selector(cancelOperation:)];
      Expect("...and Escape goes back to the original", [[t stringValue] isEqualToString: @"Kept"]);
      /* The limit is reported. */
      int lim = o.limits;
      [t beginEditingInPlace];
      [(NSTextView *)[t currentEditor] insertText: @"abcdefghijklmnopqrstu"];
      Expect("max-length: the owner is told when typing was cut", o.limits == lim + 1);
      [t endEditingInPlaceSaving: NO];
      Expect("endEditingInPlaceSaving: NO from code restores", !t.editingInPlace && [[t stringValue] isEqualToString: @"Kept"]);
      /* max-lines on a <text>. */
      TREditableLabel *nt = o.note;
      int lim2 = o.limits;
      [nt beginEditingInPlace];
      NSTextView *ned = (NSTextView *)[nt currentEditor];
      [ned setString: @""];
      [ned insertText: @"one"];
      [ned insertText: @"\n"]; [ned insertText: @"two"];
      [ned insertText: @"\n"]; [ned insertText: @"three"];
      NSString *three = [[ned string] copy];
      [ned insertText: @"\n"]; [ned insertText: @"four"];
      Expect("max-lines=3: a fourth typed line is refused (typing goes on in the third), and the owner told",
             [[[ned string] componentsSeparatedByString: @"\n"] count] == 3 && [[ned string] hasPrefix: three] && o.limits > lim2);
      [ned setString: @""];
      int lim3 = o.limits;
      [ned insertText: [@"" stringByPaddingToLength: 400 withString: @"long words wrap " startingAtIndex: 0]];
      Expect("...long text with no break wraps past three lines at this width and is allowed (typed lines, not wrapped)",
             [[ned string] length] == 400 && o.limits == lim3);
      [nt endEditingInPlaceSaving: NO];
      NSError *bad = nil;
      TRBoxView *bb = [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column><label editable=\"yes\">A</label></column>"
                                                                                 name: @"b.trellis" error: NULL] owner: nil options: nil error: &bad];
      Expect("editable= other than in-place is an error", bb == nil && [[bad localizedDescription] rangeOfString: @"use in-place"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "EDITABLELABEL FAIL" : "EDITABLELABEL OK");
  return gFail ? 1 : 0;
}
