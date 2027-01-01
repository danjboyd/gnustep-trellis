/* <code-block> (headless): code as written (spaces and line breaks kept,
   the end tag's indentation taken off every line), the pack's code fill and mono
   face, a Copy button that names itself and copies, wrap="yes" (at load
   and set from code), Copy
   still at the end with no language, and the text set again from code
   (through the scroll that holds it). The fill under the code is the
   pack's too: a <scroll> no longer paints the window colour there.
   Prints CODEBLOCK OK. Made-up data. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>   /* sel_isEqual on Cocoa */
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static NSString *const kSpec =
  @"<column style=\"width: 360px; padding: 8px; gap: 8px\">\n"
  @"  <code-block id=\"c1\" no-outlet=\"yes\" lang=\"sh\">\n"
  @"  make clean\n"
  @"    make check TESTS=retry\n"
  @"  </code-block>\n"
  @"  <code-block id=\"c2\" no-outlet=\"yes\" wrap=\"yes\">a line long enough to wrap at three hundred and sixty points wide, and then some more words</code-block>\n"
  @"</column>\n";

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
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"code-block.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 380, 300) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root layoutTrellis];

      TRBoxView *c1 = (TRBoxView *)[TRLoader viewWithIdentifier: @"c1" inView: root];
      NSString *want = @"make clean\n  make check TESTS=retry";
      NSString *got = [c1 tr_roleValueForProp: @"text"];
      printf("     text: \"%s\"\n", [[got stringByReplacingOccurrencesOfString: @"\n" withString: @"\\n"] UTF8String]);
      Expect("<code-block> keeps its spaces and line breaks, less the markup's own indentation (the end tag's line)", [got isEqualToString: want]);
      NSTextField *text = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-code-text" inView: c1];
      Expect("the code is shown as written", [[text stringValue] isEqualToString: want]);
      Expect("in the pack's mono face (fallback monospace)", [[text font] isFixedPitch]
             || [[[text font] familyName] isEqualToString: [[NSFont userFixedPitchFontOfSize: 0] familyName]]);
      {
        /* The block is drawn on the pack's --tr-code-fill: a red one here. */
        TRRolePack *red = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><theme-tokens>--tr-code-fill: #ff0000;</theme-tokens></components>"
                                                           name: @"red code" error: &err];
        [TRRolePack registerPack: red forTheme: [TRRolePack activeThemeName]];
        TRMarkupDocument *d2 = [TRMarkupDocument documentWithString: kSpec name: @"code-block-red.trellis" error: &err];
        TRBoxView *r2 = [TRLoader loadDocument: d2 owner: nil error: &err];
        NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 380, 300) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [w2 setReleasedWhenClosed: NO];
        [w2 setContentView: r2];
        [r2 layoutTrellis];
        [r2 display];
        NSView *b = [TRLoader viewWithIdentifier: @"c1" inView: r2];
        NSBitmapImageRep *rep = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
        [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
        NSColor *px = [[rep colorAtX: 2 y: (NSInteger)(NSHeight([b bounds]) / 2)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        printf("     fill at the block's edge: %.2f %.2f %.2f\n", [px redComponent], [px greenComponent], [px blueComponent]);
        Expect("the block is drawn on the pack's --tr-code-fill",
               px != nil && [px redComponent] > 0.9 && [px greenComponent] < 0.1 && [px blueComponent] < 0.1);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      NSButton *copy = (NSButton *)[TRLoader viewWithIdentifier: @"tr-code-copy" inView: c1];
      Expect("a Copy button, named for the screen reader", [copy isKindOfClass: [NSButton class]]
             && [[copy tr_accessibilityLabel] isEqualToString: @"Copy"]);
      Expect("Copy is wired to the code-block", [copy target] == c1 && sel_isEqual([copy action], @selector(tr_copyCodeBlock:)));
      /* The real Copy, pressed, into a board of the test's own: the shared
         clipboard is never read or written. Nothing set, Copy's board is
         the general one (compared, not touched). */
      Expect("Copy's board is the general pasteboard until an app sets one",
             [TRLoader copyPasteboard] == nil && TRCopyPasteboard() == [NSPasteboard generalPasteboard]);
      NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
      [TRLoader setCopyPasteboard: pb];
      [pb declareTypes: @[NSPasteboardTypeString] owner: nil];
      [pb setString: @"before" forType: NSPasteboardTypeString];
      [copy performClick: nil];
      NSString *pasted = [pb stringForType: NSPasteboardTypeString];
      Expect("Copy puts the code on Copy's board", [pasted isEqualToString: want]);
      [TRLoader setCopyPasteboard: nil];
      Expect("Copy's board is the general one again", TRCopyPasteboard() == [NSPasteboard generalPasteboard]);
      [pb releaseGlobally];

      TRBoxView *c2 = (TRBoxView *)[TRLoader viewWithIdentifier: @"c2" inView: root];
      TRScrollBox *s1 = (TRScrollBox *)[TRLoader viewWithIdentifier: @"tr-code-scroll" inView: c1];
      TRScrollBox *s2 = (TRScrollBox *)[TRLoader viewWithIdentifier: @"tr-code-scroll" inView: c2];
      Expect("long lines scroll sideways; wrap=\"yes\" wraps them instead",
             [s1 scrollsHorizontally] && ![s2 scrollsHorizontally]);
      NSTextField *t2 = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-code-text" inView: c2];
      Expect("a wrapped block's text is more than one line tall, inside the block",
             NSHeight([t2 frame]) > [[t2 font] pointSize] * 2 && NSWidth([t2 frame]) <= NSWidth([c2 frame]));
      NSButton *copy2 = (NSButton *)[TRLoader viewWithIdentifier: @"tr-code-copy" inView: c2];
      NSRect c2r = [c2 convertRect: [copy2 bounds] fromView: copy2];
      Expect("no lang: Copy stays at the end of the head", NSMaxX(c2r) > NSWidth([c2 bounds]) - 16);

      Expect("wrap set from code: the block wraps, and scrolls sideways again when unset",
             [c1 tr_setRoleValue: @"yes" forProp: @"wrap"] && ![s1 scrollsHorizontally]
             && [c1 tr_setRoleValue: @"no" forProp: @"wrap"] && [s1 scrollsHorizontally]);
      Expect("the code set again from code is shown", [c1 tr_setRoleValue: @"ls -l" forProp: @"text"]
             && [[(NSTextField *)[TRLoader viewWithIdentifier: @"tr-code-text" inView: c1] stringValue] isEqualToString: @"ls -l"]);

      printf(gFail ? "CODEBLOCK FAIL (%d)\n" : "CODEBLOCK OK\n", gFail);
      return gFail ? 1 : 0;
    }
}
