/* A segmented control and a view switcher are as tall as a push button
   in the same theme (libadwaita's linked buttons, WinUI's and Aqua's
   segmented controls; gnustep-gui alone sizes them from the font: 26pt
   under Adwaita against a 34pt button). Run in the default theme and
   Adwaita (GNUmakefile). Prints SEGHEIGHT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *src = @"<column style=\"padding: 12px; gap: 12px\">"
        @"<row><button id=\"b\" no-outlet=\"yes\">Cancel</button></row>"
        @"<row><segmented id=\"s\"><item>Day</item><item>Week</item></segmented></row>"
        @"<row><view-switcher id=\"v\"><view-item title=\"Mail\" selected=\"yes\"/><view-item title=\"Calendar\"/></view-switcher></row>"
        @"</column>";
      TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"h.trellis" error: &err] owner: nil options: nil error: &err];
      if (b == nil) { printf("FAIL load: %s\nSEGHEIGHT FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: b];
      /* -layoutTrellis, not AppKit's -layoutSubtreeIfNeeded: gnustep-gui 0.32.0's
         constraint engine corrupts the heap there, even in a window with no Trellis
         views; a Trellis tree lays itself out. */
      [b layoutTrellis];
      CGFloat bh = NSHeight([[TRLoader viewWithIdentifier: @"b" inView: b] frame]);
      CGFloat sh = NSHeight([[TRLoader viewWithIdentifier: @"s" inView: b] frame]);
      CGFloat vh = NSHeight([[TRLoader viewWithIdentifier: @"v" inView: b] frame]);
      printf("     button %.0f, segmented %.0f, view switcher %.0f\n", bh, sh, vh);
      Expect("a segmented control is as tall as a push button", sh >= bh - 0.5);
      Expect("a view switcher is as tall as a push button", vh >= bh - 0.5);
      [w close];
      printf(gFail ? "SEGHEIGHT FAIL\n" : "SEGHEIGHT OK\n");
      return gFail ? 1 : 0;
    }
}
