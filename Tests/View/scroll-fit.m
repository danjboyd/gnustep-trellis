/* A <scroll> with auto height and a max-height is as tall as its content,
   clamped by min-height and max-height, as in CSS (headless). A chat box:
   one line when empty, a line taller for each line typed, scrolling past
   max-height, and back to one line when cleared. A scroll without a
   max-height keeps the size its style gives it. Found by aimanager-next
   (its composer stayed one line tall). Prints SCROLLFIT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Settle(TRBoxView *root)
{
  for (int i = 0; i < 4; i++)
    {
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
      [root layoutTrellis];
    }
}

static void Type(TRTextArea *ta, NSString *s)
{
  [[ta window] makeFirstResponder: ta];
  [ta setSelectedRange: NSMakeRange([[ta string] length], 0)];
  [ta insertText: s];
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      NSError *err = nil;
      NSString *src =
        @"<column style=\"padding: 10px; gap: 10px\">\n"
        @"  <row id=\"composer\" no-outlet=\"yes\" style=\"width: 600px; align-items: flex-end; gap: 10px\">\n"
        @"    <scroll id=\"box\" no-outlet=\"yes\" style=\"flex: 1; min-width: 0; min-height: 22px; max-height: 132px\">\n"
        @"      <textarea id=\"text\" no-outlet=\"yes\" rows=\"1\" placeholder=\"Message\"/>\n"
        @"    </scroll>\n"
        @"    <button id=\"send\" no-outlet=\"yes\">Send</button>\n"
        @"  </row>\n"
        @"  <column style=\"height: 120px\">\n"
        @"    <scroll id=\"plain\" no-outlet=\"yes\" style=\"flex: 1\">\n"
        @"      <textarea id=\"plaintext\" no-outlet=\"yes\" rows=\"1\"/>\n"
        @"    </scroll>\n"
        @"  </column>\n"
        @"</column>\n";
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"fit.trellis" error: NULL]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 640, 400)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [win orderFront: nil];
      Settle(root);

      NSScrollView *box = (NSScrollView *)[TRLoader viewWithIdentifier: @"box" inView: root];
      NSScrollView *plain = (NSScrollView *)[TRLoader viewWithIdentifier: @"plain" inView: root];
      TRTextArea *ta = (TRTextArea *)[TRLoader viewWithIdentifier: @"text" inView: root];
      TRTextArea *pta = (TRTextArea *)[TRLoader viewWithIdentifier: @"plaintext" inView: root];
      NSView *send = [TRLoader viewWithIdentifier: @"send" inView: root];
      CGFloat line = NSHeight([ta frame]);
      CGFloat empty = NSHeight([box frame]);
      printf("empty: box %.1f, text %.1f\n", empty, line);
      Expect("an empty chat box is one line tall, at least its min-height",
             empty >= 22 - 0.5 && fabs(empty - MAX(22, line)) < 1.5);
      CGFloat plainH = NSHeight([plain frame]);
      Expect("a scroll without a max-height has the size its style gives it", fabs(plainH - 120) < 0.5);

      Type(ta, @"first\nsecond\nthird");
      Settle(root);
      CGFloat three = NSHeight([box frame]);
      printf("three lines: box %.1f, text %.1f\n", three, NSHeight([ta frame]));
      Expect("three lines make the box taller", three > empty + 10);
      Expect("...as tall as the text, so nothing scrolls",
             fabs(three - NSHeight([ta frame])) < 1.5 && NSHeight([[box contentView] bounds]) + 0.5 >= NSHeight([ta frame]));
      Expect("...and below max-height", three <= 132 + 0.5);
      Expect("...its bottom stays level with the button's (align-items: flex-end)",
             fabs(NSMinY([[box superview] convertRect: [box frame] toView: nil])
                  - NSMinY([[send superview] convertRect: [send frame] toView: nil])) < 1.5);

      Type(ta, @"\n4\n5\n6\n7\n8\n9\n10\n11\n12");
      Settle(root);
      CGFloat many = NSHeight([box frame]);
      printf("twelve lines: box %.1f, text %.1f\n", many, NSHeight([ta frame]));
      Expect("twelve lines stop the box at max-height", fabs(many - 132) < 0.5);
      Expect("...and the text scrolls inside it", NSHeight([ta frame]) > many + 10);

      [ta setSelectedRange: NSMakeRange(0, [[ta string] length])];
      [ta delete: nil];
      Settle(root);
      CGFloat cleared = NSHeight([box frame]);
      printf("cleared: box %.1f\n", cleared);
      Expect("clearing the text brings the box back to one line", fabs(cleared - empty) < 0.5);

      Type(pta, @"a\nb\nc\nd\ne\nf\ng\nh\ni\nj");
      Settle(root);
      Expect("typing into a scroll without a max-height doesn't change its size",
             fabs(NSHeight([plain frame]) - plainH) < 0.5);

      [win close];
    }
  printf(gFail ? "SCROLLFIT FAILED (%d)\n" : "SCROLLFIT OK\n", gFail);
  return gFail ? 1 : 0;
}
