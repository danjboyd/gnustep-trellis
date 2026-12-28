/* A label's cell can be copied (a table or matrix copying cells, a
   measuring probe): GNUstep copies cells bit for bit (NSCopyObject), so
   the copy must not release the original's text storage, layout or font
   when it clears its own (they were never retained for it). Draws a
   label, copies its cell, drops the copies, and draws the original and
   a copy again. With zombies on, a freed object used is a failure.
   Prints LABELCOPY OK. */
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
        @"<column style=\"padding: 8px; width: 200px\"><label id=\"l\" wraps=\"yes\">A label that wraps onto a second line here</label></column>"
                                                       name: @"copy.trellis" error: &err];
      TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load\nLABELCOPY FAIL\n"); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 240, 120) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setContentView: root];
      [w orderFront: nil];
      [root layoutTrellis];
      NSTextField *label = (NSTextField *)[TRLoader viewWithIdentifier: @"l" inView: root];
      [w display];   /* builds the cell's own text storage */
      NSCell *kept = nil;
      for (int i = 0; i < 4; i++)
        @autoreleasepool
          {
            NSCell *c = [[label cell] copy];
            [c setStringValue: [NSString stringWithFormat: @"Copy %d", i]];
            if (i == 3) kept = c;
          }
      [label setNeedsDisplay: YES];
      [w display];
      [label setStringValue: @"The original, drawn again after its copies are gone"];
      [w display];
      NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(200, 40)];
      [img lockFocus];
      [kept drawWithFrame: NSMakeRect(0, 0, 200, 40) inView: label];
      [img unlockFocus];
      Expect("the original draws after its copies are freed, and a copy draws", [[label stringValue] hasPrefix: @"The original"]
             && [[kept stringValue] isEqualToString: @"Copy 3"]);
      [w orderOut: nil];
      printf("%s\n", gFail ? "LABELCOPY FAIL" : "LABELCOPY OK");
      return gFail ? 1 : 0;
    }
}
