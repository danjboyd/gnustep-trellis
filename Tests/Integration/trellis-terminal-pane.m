/* trellis-terminal-pane.m - integration fixture: CocoaTerminal's
   COTTerminalView in a Trellis <split kind="bottom-panel"> pane.

   Checks, with a real shell in the pane:
   1. the terminal fills the pane (frame = pane size) and its grid follows;
   2. closing the panel (-setHidden:YES forPane:) keeps the session running;
   3. opening it again brings back the same view, at the same height, still
      running, and its grid follows the pane again after a resize.

   Build (needs Trellis >= ee34546 and CocoaTerminal a34d0e4 + libvterm):
     clang $(gnustep-config --objc-flags) -fobjc-arc -fblocks \
       -I$TRELLIS/Source/View -I$TRELLIS/Source/Engine -I$COT/include \
       trellis-terminal-pane.m -o trellis-terminal-pane \
       -L$TRELLIS/obj -lTrellis -lTrellisEngine -L$COT/build -lCocoaTerminal \
       $(gnustep-config --gui-libs)
   Run headless (Trellis's scripts/run-headless.sh, a private GNUSTEP_HOME):
     LD_LIBRARY_PATH=$TRELLIS/obj:$COT/build scripts/run-headless.sh ./trellis-terminal-pane
   Prints ok/FAIL lines; exits 1 on any FAIL. Made-up data only. */

#import <AppKit/AppKit.h>
#import <CocoaTerminal/CocoaTerminal.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

static int failures = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) failures++;
}

static void Spin(NSTimeInterval s)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]];
}

/* Types text as key events through the window, so the pane's terminal gets
   them only if it's first responder. */
static void TypeKeys(NSWindow *w, NSString *text)
{
  for (NSUInteger i = 0; i < [text length]; i++)
    {
      NSString *c = [text substringWithRange: NSMakeRange(i, 1)];
      [w sendEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                                    timestamp: 0 windowNumber: [w windowNumber] context: nil
                                   characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
    }
}

/* Waits for a screen line that is exactly `line`: the command's output, not
   the typed command, which has "echo " and the prompt before it. */
static BOOL WaitForLine(COTTerminalView *term, NSString *line)
{
  for (int i = 0; i < 100; i++)
    {
      for (NSString *l in [term.session visibleLines])
        if ([[l stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] isEqualToString: line]) return YES;
      Spin(0.1);
    }
  for (NSString *l in [term.session visibleLines]) printf("     | %s\n", [l UTF8String]);
  return NO;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src =
        @"<column style=\"width: 100%; height: 100%\">"
        @"<split id=\"bp\" no-outlet=\"yes\" kind=\"bottom-panel\" style=\"flex: 1\">"
        @"<column style=\"flex-grow: 1\"><label>Agents</label></column>"
        @"<column id=\"pane\" no-outlet=\"yes\" style=\"height: 240px\">"
        @"<view id=\"term\" no-outlet=\"yes\" type=\"COTTerminalView\" style=\"flex-grow: 1; align-self: stretch\"/>"
        @"</column></split></column>";
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"terminal-pane" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];
      [w orderFront: nil];

      TRSplitView *bp = (TRSplitView *)[TRLoader viewWithIdentifier: @"bp" inView: root];
      NSView *pane = [TRLoader viewWithIdentifier: @"pane" inView: root];
      COTTerminalView *term = (COTTerminalView *)[TRLoader viewWithIdentifier: @"term" inView: root];
      Expect("the markup made a COTTerminalView in the panel", [term isKindOfClass: [COTTerminalView class]]);
      if (![term isKindOfClass: [COTTerminalView class]]) return 1;

      Expect("the shell starts", [term startTerminalWithError: &err]);
      if (err) printf("     start: %s\n", [[err localizedDescription] UTF8String]);
      Spin(0.5);
      [root layoutTrellis];
      NSUInteger rows1 = term.session.rows, cols1 = term.session.columns;
      Expect("the terminal fills the 240pt pane, and has a grid",
             NSHeight([pane frame]) - NSHeight([term frame]) <= 1.5 && /* the panel's 1pt top border */ fabs(NSHeight([pane frame]) - 240) < 1
             && rows1 > 2 && cols1 > 20);
      printf("     grid %lux%lu, pane %s\n", (unsigned long)cols1, (unsigned long)rows1, [NSStringFromRect([pane frame]) UTF8String]);

      Expect("the terminal takes the keyboard", [w makeFirstResponder: term]);
      TypeKeys(w, @"echo trellis-one\r");
      Expect("a typed command runs, and its output is on screen", WaitForLine(term, @"trellis-one"));

      [bp setHidden: YES forPane: pane];
      [root layoutTrellis];
      Spin(0.3);
      Expect("closed, the panel is out and the shell keeps running",
             [bp isPaneHidden: pane] && [pane window] == nil && term.session.running);

      [w setFrame: NSMakeRect(0, 0, 1000, 700) display: NO];
      [root layoutTrellis];
      [bp setHidden: NO forPane: pane];
      [root layoutTrellis];
      Spin(0.3);
      COTTerminalView *again = (COTTerminalView *)[TRLoader viewWithIdentifier: @"term" inView: root];
      Expect("opened again: the same view, the same height, still running",
             again == term && fabs(NSHeight([pane frame]) - 240) < 1 && term.session.running);
      Expect("...and its grid follows the wider pane",
             term.session.columns > cols1 && term.session.rows == rows1);
      printf("     grid %lux%lu after resize\n", (unsigned long)term.session.columns, (unsigned long)term.session.rows);
      Expect("...and what was on screen is still there", WaitForLine(term, @"trellis-one"));
      printf("     first responder after reopening: %s\n", [w firstResponder] == term ? "the terminal" : "not the terminal");
      [w makeFirstResponder: term];
      TypeKeys(w, @"echo trellis-two\r");
      Expect("typing works again after reopening", WaitForLine(term, @"trellis-two"));
      [w close];
    }
  printf("%s\n", failures ? "TERMINAL-PANE FAIL" : "TERMINAL-PANE OK");
  return failures ? 1 : 0;
}
