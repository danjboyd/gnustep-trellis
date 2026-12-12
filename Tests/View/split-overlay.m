/* <split collapsed="overlay"> (headless; Card Table's chat inspector):
   - folded at 1200 (collapse-below 1600), -setHidden:NO forPane: shows
     the pane over the content and the main pane's frame doesn't change;
   - -setHidden:YES puts it back;
   - at 1700 it docks and the main pane narrows;
   - without collapsed="overlay", -setHidden:NO on a folded pane leaves
     it folded (as before);
   - collapsed="sideways" fails the load.
   Prints SPLITOVERLAY OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSString *Doc(NSString *collapsed)
{
  return [NSString stringWithFormat:
    @"<column style=\"flex-grow: 1\"><split id=\"sp\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"1600px\" %@ style=\"flex-grow: 1\">"
    @"<column id=\"main\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Canvas</label></column>"
    @"<column id=\"chat\" no-outlet=\"yes\" style=\"width: 320px\"><label>Chat</label></column>"
    @"</split></column>", collapsed ?: @""];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(@"collapsed=\"overlay\"") name: @"o.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 500) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 1200, 500)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRSplitView *sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: root];
      NSView *main = [TRLoader viewWithIdentifier: @"main" inView: root], *chat = [TRLoader viewWithIdentifier: @"chat" inView: root];
      NSRect before = [main frame];
      Expect("at 1200 the chat is folded and the canvas has the width",
             [sp foldedPane] == chat && fabs(NSWidth(before) - 1200) < 1 && sp.unhidingShowsFoldedPane);
      [sp setHidden: NO forPane: chat];
      [root layoutTrellis];
      Expect("collapsed=overlay: -setHidden:NO shows it over the content", [sp isFoldedPaneShown]);
      Expect("...and the canvas's frame doesn't change", NSEqualRects([main frame], before));
      [sp setHidden: YES forPane: chat];
      Expect("-setHidden:YES puts it back", ![sp isFoldedPaneShown]);
      [sp setHidden: NO forPane: chat];
      [sp hideFoldedPane];
      [w setContentSize: NSMakeSize(1700, 500)];
      [root setFrame: NSMakeRect(0, 0, 1700, 500)];
      [root layoutTrellis];
      Expect("at 1700 it docks and the canvas narrows",
             [sp foldedPane] == nil && [chat superview] == sp && NSWidth([main frame]) < 1700 - 300);
      [w close];

      /* Without the attribute: as before. */
      TRBoxView *r2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(nil) name: @"h.trellis" error: &err]
                                       owner: nil options: nil error: &err];
      NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 500) styleMask: NSWindowStyleMaskTitled
                                                   backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      [w2 setContentView: r2];
      [r2 setFrame: NSMakeRect(0, 0, 1200, 500)];
      [r2 layoutTrellis];
      TRSplitView *sp2 = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: r2];
      NSView *chat2 = [TRLoader viewWithIdentifier: @"chat" inView: r2];
      [sp2 setHidden: NO forPane: chat2];
      Expect("without collapsed=overlay, -setHidden:NO on a folded pane leaves it folded", ![sp2 isFoldedPaneShown] && [sp2 foldedPane] == chat2);
      [w2 close];

      NSError *e3 = nil;
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString: Doc(@"collapsed=\"sideways\"") name: @"b.trellis" error: &e3];
      TRBoxView *bad = bd ? [TRLoader loadDocument: bd owner: nil options: nil error: &e3] : nil;
      Expect("collapsed=\"sideways\" fails the load", bad == nil && [[e3 localizedDescription] rangeOfString: @"collapsed"].location != NSNotFound);
    }
  printf("%s\n", gFail ? "SPLITOVERLAY FAIL" : "SPLITOVERLAY OK");
  return gFail ? 1 : 0;
}
