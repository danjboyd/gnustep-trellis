/* A layout of a document's root also lays out the <scroll>s inside it
   that have changes waiting (headless). AIManager's ask view hides and
   shows buttons in a row inside a <scroll>, then lays out the pane's
   root: on 0.12 and 0.13 the frame pass skipped the unchanged subtree
   holding the scroll, so the content box kept the old frames until its
   own scheduled layout ran on a later turn. Prints SCROLLROOT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRMarkup.h"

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
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column><row><label>Title</label></row>"
        @"<column id=\"pane\" style=\"flex: 1\"><scroll id=\"sc\" style=\"flex: 1\">"
        @"<column id=\"other\"><row id=\"optionRow\" style=\"gap: 4px; padding: 5px 9px\"/></column>"
        @"</scroll></column></column>" name: @"probe.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("spec: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [root setFrame: NSMakeRect(0, 0, 400, 300)];
      [w setContentView: root];
      [root layoutTrellis];
      TRBoxView *row = (TRBoxView *)[TRLoader viewWithIdentifier: @"optionRow" inView: root];
      NSButton *b0 = [NSButton buttonWithTitle: @"First" target: nil action: NULL];
      NSButton *b1 = [NSButton buttonWithTitle: @"Second" target: nil action: NULL];
      [row addSubview: b0 style: @"display: none"];
      [row addSubview: b1 style: @""];
      [root layoutTrellis];
      Expect("after adding: b0 hidden, b1 shown", [b0 isHidden] && ![b1 isHidden]);
      /* Swap them, then lay out the root: no run-loop turn between. */
      for (int round = 0; round < 4; round++)
        {
          BOOL showFirst = (round % 2 == 0);
          [row setStyleDeclarations: showFirst ? @"display: flex" : @"display: none" forSubview: b0];
          [row setStyleDeclarations: showFirst ? @"display: none" : @"display: flex" forSubview: b1];
          if (round == 3) [root layoutTrellisIfNeeded];   /* the root itself has nothing waiting */
          else [root layoutTrellis];
          NSButton *on = showFirst ? b0 : b1, *off = showFirst ? b1 : b0;
          printf("     round %d (%s): shown %s frame %s\n", round, round == 3 ? "IfNeeded" : "layoutTrellis", [[on title] UTF8String],
                 [NSStringFromRect([on frame]) UTF8String]);
          Expect("root layout applies the change inside the scroll",
                 ![on isHidden] && [off isHidden] && NSMinX([on frame]) == 9 && NSMinY([on frame]) == 5);
        }
      /* Autohiding (AIManager sets it on its scrolls): Trellis decides,
         and on GNUstep the kit's own autohiding stays off (gnustep-gui
         0.32's recursed with content at the fit line). */
      NSScrollView *sc = (NSScrollView *)[TRLoader viewWithIdentifier: @"sc" inView: root];
      [sc setAutohidesScrollers: YES];
      [root layoutTrellis];
      Expect("autohidesScrollers reads back YES", [sc autohidesScrollers]);
#ifdef GNUSTEP
      Expect("short content: no vertical scroller", ![sc hasVerticalScroller]);
#else
      Expect("short content: AppKit hides the enabled vertical scroller",
             [sc hasVerticalScroller] && [[sc verticalScroller] isHidden]);
#endif
#ifdef GNUSTEP
      Expect("gnustep-gui's own autohiding stays off", ![[sc valueForKey: @"_autohidesScrollers"] boolValue]);
#endif
      [w close];
    }
  printf("SCROLLROOT %s\n", gFail ? "FAIL" : "OK");
  return gFail ? 1 : 0;
}
