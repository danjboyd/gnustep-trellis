/* A <button kind="menu"> near the screen's right edge (aimanager-next: a
   trailing ⋯ whose menu was cut off at the screen edge): the menu is
   right-aligned to the button and wholly on screen. Far from the edge it
   still drops from the button's left. Prints MENUEDGE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail = 1;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSRect sf = [[NSScreen mainScreen] frame];
      NSString *m = @"<row style=\"padding: 8px\"><spacer/><button id=\"m\" kind=\"menu\" no-outlet=\"yes\" a11y-label=\"More\">More"
        @"<item action=\"a:\">Snooze until tomorrow 8 AM</item>"
        @"<item action=\"b:\">Ask a long and careful question first…</item></button></row>";
      for (int nearEdge = 0; nearEdge < 2; nearEdge++)
        {
          /* 300 wide; its right edge 20 px in from the screen's, or at x 100. */
          CGFloat wx = nearEdge ? NSMaxX(sf) - 320 : NSMinX(sf) + 100;
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(wx, NSMinY(sf) + 400, 300, 80)
                                                    styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          /* Placed by its frame, which is in device pixels at a scale
             factor (600 wide at 2x): its right edge 20 in from the screen's. */
          if (nearEdge) [w setFrameOrigin: NSMakePoint(NSMaxX(sf) - NSWidth([w frame]) - 20, NSMinY([w frame]))];
          NSError *err = nil;
          TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"m.trellis" error: &err]
                                             owner: nil options: nil error: &err];
          [w setContentView: root];
          [root setFrame: NSMakeRect(0, 0, 300, 80)];
          [root layoutTrellis];
          [w orderFront: nil];
          [w display];
          NSPopUpButton *b = (NSPopUpButton *)[TRLoader viewWithIdentifier: @"m" inView: root];
          /* The button's left and right on screen, in the window's own
             units (device pixels at a scale factor, as the menu's frame). */
          NSRect inRoot = [b convertRect: [b bounds] toView: nil];
          CGFloat bl = [w convertBaseToScreen: inRoot.origin].x, br = bl + NSWidth(inRoot);
          [[b cell] attachPopUpWithFrame: [b bounds] inView: b];
          NSRect mf = [[[[b menu] menuRepresentation] window] frame];
          [[b cell] dismissPopUp];
          char what[240];
          if (nearEdge)
            {
              snprintf(what, sizeof what, "near the right edge: the menu ends at the button's right and on screen (menu %.0f..%.0f, button %.0f..%.0f, screen to %.0f)",
                       NSMinX(mf), NSMaxX(mf), bl, br, NSMaxX(sf));
              Expect(what, NSWidth(mf) > NSWidth(inRoot) + 40 && fabs(NSMaxX(mf) - br) < 1.5 && NSMaxX(mf) <= NSMaxX(sf));
            }
          else
            {
              snprintf(what, sizeof what, "with room: the menu still drops from the button's left (menu %.0f..%.0f, button %.0f..%.0f)",
                       NSMinX(mf), NSMaxX(mf), bl, br);
              Expect(what, NSWidth(mf) > NSWidth(inRoot) + 40 && fabs(NSMinX(mf) - bl) < 4 && NSMaxX(mf) > br + 30);
            }
          [w close];
        }
    }
  printf("%s\n", gFail ? "MENUEDGE FAIL" : "MENUEDGE OK");
  return gFail;
}
