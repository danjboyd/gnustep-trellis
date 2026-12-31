/* <field secure="yes" reveal="yes"> (headless; the password is made up):
   a button in the field shows what's typed and hides it again, by mouse,
   by keyboard and while it's being edited, leaving the text, the
   selection and the keyboard as they were. It never comes up shown, and
   it's hidden again when the document is replaced, the field or a box
   round it is hidden, the window is ordered out, code gives it another
   value, it's disabled, or the app calls +hideRevealedFields (a lock).
   A field of the next document with the same id starts hidden.
   Prints REVEAL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

@interface NSTextField (Reveal)
- (BOOL)isRevealed;
- (NSButton *)revealButton;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(NSTimeInterval s)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

static NSWindow *gWin;
static TRMarkupDocument *Doc(NSString *extra)
{
  return [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column id=\"root\" no-outlet=\"yes\" style=\"padding: 10px; gap: 8px\"><column id=\"box\" no-outlet=\"yes\">"
    @"<field id=\"pw\" no-outlet=\"yes\" secure=\"yes\" reveal=\"yes\" placeholder=\"Password\"/></column>"
    @"<field id=\"stock\" no-outlet=\"yes\" secure=\"yes\"/><field id=\"plain\" no-outlet=\"yes\"/>%@</column>", extra] name: @"lock" error: NULL];
}
#define V(box, i) ((NSTextField *)[TRLoader viewWithIdentifier: @i inView: box])

/* A field's picture, without its button. */
static NSData *Look(NSView *v)
{
  [v display];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  CGFloat s = [rep pixelsWide] / NSWidth([v bounds]);
  NSInteger wide = (NSInteger)((NSWidth([v bounds]) - 30) * s);
  NSMutableData *d = [NSMutableData data];
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 4; x < wide; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        unsigned char g = (unsigned char)(255 * [c redComponent]);
        [d appendBytes: &g length: 1];
      }
  return d;
}

static void Key(NSString *s)
{
  for (int up = 0; up < 2; up++)
    [NSApp sendEvent: [NSEvent keyEventWithType: up ? NSEventTypeKeyUp : NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0
                                      timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [gWin windowNumber]
                                        context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
}

static void Click(NSView *v)
{
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  NSTimeInterval t = [[NSProcessInfo processInfo] systemUptime];
  NSEvent *(^ev)(NSEventType) = ^NSEvent *(NSEventType type) {
    return [NSEvent mouseEventWithType: type location: p modifierFlags: 0 timestamp: t windowNumber: [gWin windowNumber]
                               context: nil eventNumber: 1 clickCount: 1 pressure: 1];
  };
  [NSApp postEvent: ev(NSEventTypeLeftMouseUp) atStart: NO];
  [NSApp sendEvent: ev(NSEventTypeLeftMouseDown)];
  Turn(0.05);
}

static TRBoxView *Fresh(void)
{
  TRBoxView *root = [TRLoader loadDocument: Doc(@"") owner: nil error: NULL];
  [gWin setContentView: root];
  [root layoutTrellis];
  [V(root, "pw") setStringValue: @"swordfish"];
  [root display];
  return root;
}

/* Shown, then hidden by `act`. */
static void Hides(const char *what, void (^act)(TRBoxView *root, NSTextField *f))
{
  TRBoxView *root = Fresh();
  NSTextField *f = V(root, "pw");
  [[f revealButton] performClick: nil];
  BOOL was = [f isRevealed];
  act(root, f);
  Expect(what, was && ![f isRevealed]);
}

static void Shows(void)
{
  TRBoxView *root = Fresh();
  NSTextField *f = V(root, "pw");
  NSButton *b = [f revealButton];
  [V(root, "stock") setStringValue: @"swordfish"];
  [V(root, "plain") setStringValue: @"swordfish"];
  Expect("it comes up hidden, with a button", b != nil && ![f isRevealed]);
  Expect("the button says what it does", [[b toolTip] isEqualToString: @"Show what's typed"]);
  NSData *hidden = Look(f), *stock = Look(V(root, "stock")), *plain = Look(V(root, "plain"));
  Expect("hidden it looks like any secure field", [hidden isEqual: stock] && ![hidden isEqual: plain]);
  Click(b);
  Expect("a click on the button shows the text, as a plain field draws it", [f isRevealed] && [Look(f) isEqual: plain]);
  Expect("...and the button now hides it", [[b toolTip] isEqualToString: @"Hide what's typed"]);
  Click(b);
  Expect("...as a second click does", ![f isRevealed] && [Look(f) isEqual: hidden]);

  /* While it's edited. */
  [gWin makeFirstResponder: f];
  NSText *ed = [f currentEditor];
  [ed setSelectedRange: NSMakeRange(5, 0)];
  Key(@"X");
  NSData *bullets = Look(f);
  Click(b);
  ed = [f currentEditor];
  Expect("while it's edited too: the text, the caret and the keyboard stay",
         [f isRevealed] && ed != nil && [[ed string] isEqualToString: @"swordXfish"] && [ed selectedRange].location == 6);
  Expect("...and it's drawn", ![Look(f) isEqual: bullets]);
  Key(@"Y");
  Expect("...typing goes on", [[[f currentEditor] string] isEqualToString: @"swordXYfish"]);
  [[f currentEditor] selectAll: nil];
  NSPasteboard *pb = [NSPasteboard generalPasteboard];
  [pb declareTypes: @[NSPasteboardTypeString] owner: nil];
  [pb setString: @"before" forType: NSPasteboardTypeString];
  [(NSTextView *)[f currentEditor] copy: nil];
  Expect("...and it can't be copied, shown or not", [[pb stringForType: NSPasteboardTypeString] isEqualToString: @"before"]);
  Click(b);
  Expect("...and hidden again", ![f isRevealed] && [[[f currentEditor] string] isEqualToString: @"swordXYfish"]);

  /* The keyboard alone. */
  [gWin makeFirstResponder: f];
  Key(@"\t");
  Expect("Tab goes from the field to its button", [gWin firstResponder] == b);
  Key(@" ");
  Expect("...where Space shows the text", [f isRevealed] && [[f stringValue] isEqualToString: @"swordXYfish"]);
  Key(@"\t");
  Expect("...and Tab goes on to the next field", [V(root, "stock") currentEditor] != nil);
}

static void Errors(void)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column><field no-outlet=\"yes\" id=\"x\" reveal=\"yes\"/></column>" name: @"x" error: NULL];
  Expect("reveal= without secure=\"yes\" is a load error", [TRLoader loadDocument: d owner: nil error: &err] == nil
         && [[err localizedDescription] rangeOfString: @"only with secure"].location != NSNotFound);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      Turn(0.05);
      Shows();
      __block TRBoxView *next = nil;
      Hides("a replaced document's field is hidden", ^(TRBoxView *root, NSTextField *f) {
        next = [TRLoader replaceBox: root withDocument: Doc(@"<label>Locked</label>") owner: nil options: nil error: NULL];
      });
      NSTextField *n = next ? V(next, "pw") : nil;
      Expect("...and the next one's with its id starts hidden", n != nil && ![n isRevealed]);
      Hides("...also one replaced while its text was edited", ^(TRBoxView *root, NSTextField *f) {
        [gWin makeFirstResponder: f];
        next = [TRLoader replaceBox: root withDocument: Doc(@"") owner: nil options: nil error: NULL];
      });
      n = next ? V(next, "pw") : nil;
      Expect("......with the next one's hidden", n != nil && ![n isRevealed]);
      Hides("+hideRevealedFields (an app's lock) hides it", ^(TRBoxView *root, NSTextField *f) { [TRLoader hideRevealedFields]; });
      Hides("...while it's edited", ^(TRBoxView *root, NSTextField *f) {
        [gWin makeFirstResponder: f];
        [TRLoader hideRevealedFields];
      });
      Hides("hiding the field hides the text", ^(TRBoxView *root, NSTextField *f) { [f setHidden: YES]; });
      Hides("hiding the box round it does, within half a second", ^(TRBoxView *root, NSTextField *f) {
        [root setHidden: YES forSubview: V(root, "box")];
        [root layoutTrellis];
        Turn(0.5);
      });
      Hides("ordering the window out does", ^(TRBoxView *root, NSTextField *f) { [gWin orderOut: nil]; Turn(0.5); });
      [gWin makeKeyAndOrderFront: nil];
      Hides("another value from code does", ^(TRBoxView *root, NSTextField *f) { [f setStringValue: @"marlin"]; });
      Hides("disabling it does", ^(TRBoxView *root, NSTextField *f) { [f setEnabled: NO]; });
      {
        __weak NSTextField *gone = nil;
        @autoreleasepool
          {
            TRBoxView *root = Fresh();
            gone = V(root, "pw");
            [[gone revealButton] performClick: nil];
            [gWin setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
            root = nil;
          }
        Turn(0.5);
        Expect("a field that was shown isn't kept alive", gone == nil);
      }
      {
        __weak NSTextField *gone = nil;
        @autoreleasepool
          {
            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
            [w setReleasedWhenClosed: NO];
            TRBoxView *root = [TRLoader loadDocument: Doc(@"") owner: nil error: NULL];
            [w setContentView: root];
            [w orderFront: nil];
            gone = V(root, "pw");
            [[gone revealButton] performClick: nil];
            Expect("shown in a window of its own", [gone isRevealed]);
            [w close];
          }
        Turn(0.5);
        Expect("...and gone with it when that closes", gone == nil);
      }
      Errors();
      [gWin close];
      printf("%s\n", gFail ? "REVEAL FAIL" : "REVEAL OK");
    }
  return gFail ? 1 : 0;
}
