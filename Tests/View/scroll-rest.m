/* A <scroll scrollbar="auto"> being resized (0.23, headless, GNUstep's
   scrollers that take a column): content far too tall is laid out once a
   step, beside its scroller, and whether it needs one is looked at in full
   once the resizing stops. A scroller that's needed is there at once; one
   that isn't goes at once, or at rest when only the width without it makes
   the content fit. Prints SCROLLREST OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

NSUInteger TRArmedDeadlineCount(void);   /* TRBoxView.m */

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turns(NSTimeInterval s) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]]; }

static TRBoxView *gRoot;
static NSScrollView *gScroll;
static NSWindow *gWin;
static void Load(NSString *content, NSSize size)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column><style>.tall { height: 2000px } @container (min-width: 600px) { .tall { display: none } }</style>"
    @"<scroll id=\"s\" no-outlet=\"yes\" scrollbar=\"auto\" style=\"flex: 1 1 0; min-height: 0\"><column>%@</column></scroll></column>", content]
                                                        name: @"s.trellis" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (gRoot == nil) { printf("FAIL load: %s\nSCROLLREST FAIL\n", [[err localizedDescription] UTF8String]); exit(1); }
  [gWin setContentSize: size];
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, size.width, size.height)];
  [gRoot layoutTrellis];
  gScroll = (NSScrollView *)[TRLoader viewWithIdentifier: @"s" inView: gRoot];
}
static void Size(CGFloat w, CGFloat h) { [gRoot setFrame: NSMakeRect(0, 0, w, h)]; [gRoot layoutTrellis]; }
static BOOL Bar(void) { return [gScroll hasVerticalScroller]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 500, 300) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];

      /* Long content, a little narrower at each step. */
      NSMutableString *lines = [NSMutableString string];
      for (int i = 0; i < 60; i++) [lines appendString: @"<text>A paragraph with enough words in it to take another line when the window gets narrower.</text>"];
      Load(lines, NSMakeSize(500, 300));
      [gWin orderFront: nil];
      Turns(0.4);
      Expect(@"long content has its scroller", Bar());
      CGFloat column = NSWidth([gScroll frame]) - [gScroll contentSize].width;
      if (column < 1) { printf("SCROLLREST SKIP: this theme's scrollers take no column\n"); return 0; }
      NSUInteger idle = TRArmedDeadlineCount();
      BOOL steady = YES, placed = YES, waits = YES;
      for (CGFloat w = 490; w > 300; w -= 10)
        {
          Size(w, 300);
          steady &= Bar();
          waits &= TRArmedDeadlineCount() == idle + 1;
          placed &= fabs(NSWidth([[gScroll documentView] frame]) - (w - column)) < 1;
        }
      Expect(@"it stays through a resize, the content beside it", steady && placed);
      Expect(@"the full look is left for later, once", waits);
      CGFloat h = NSHeight([[gScroll documentView] frame]);
      Turns(0.5);
      Expect(@"it's done at rest, and nothing waits any more", TRArmedDeadlineCount() == idle);
      Expect(@"which changes nothing here", Bar() && NSHeight([[gScroll documentView] frame]) == h
             && fabs(NSWidth([[gScroll documentView] frame]) - (310 - column)) < 1);

      /* About twice as tall as the room. */
      Load(@"<box style=\"height: 600px\"/>", NSMakeSize(500, 300));
      steady = Bar();
      for (int i = 0; i < 24; i++) { Size(500 - i, 280 + (i * 7) % 45); steady &= Bar(); }
      Turns(0.5);
      Expect(@"content about twice the room: the scroller doesn't flicker", steady && Bar());
      Size(480, 620);
      Expect(@"room for it all: it goes at once", !Bar());
      Size(480, 590);
      Expect(@"too little again: it's there at once", Bar());

      /* Long below 600, short from there on. */
      NSString *query = @"<box class=\"tall\"/><box style=\"height: 40px\"/>";
      Load(query, NSMakeSize(560, 300));
      Turns(0.4);
      Expect(@"narrow: long, with a scroller", Bar() && NSHeight([[gScroll documentView] frame]) > 1900);
      Size(600 + column - 4, 300);
      Expect(@"only wide enough without the scroller: it may stay a moment", Bar());
      Turns(0.5);
      Expect(@"and goes at rest, the content short and over the full width", !Bar() && NSHeight([[gScroll documentView] frame]) < 310
             && fabs(NSWidth([[gScroll documentView] frame]) - (600 + column - 4)) < 1);
      Size(590, 300);
      Expect(@"long again: the scroller is there at once", Bar() && NSHeight([[gScroll documentView] frame]) > 1900);
      Size(600 + column - 4, 300);
      BOOL stayed = Bar();
      [gScroll viewDidEndLiveResize];
      Expect(@"the end of the drag looks at once", stayed && !Bar());
      Size(590, 300);
      Turns(0.4);
      Size(660, 300);
      Expect(@"short beside the scroller too: it goes at once", !Bar());

      /* Content that changes in between. */
      Load(query, NSMakeSize(560, 300));
      Size(550, 300);
      NSView *tall = [[[gScroll documentView] subviews] firstObject];
      while (tall && NSHeight([tall frame]) != 2000) tall = [[tall subviews] firstObject];
      TRBoxView *in = (TRBoxView *)[tall superview];
      Expect(@"the long part is there", in != nil);
      [in setHidden: YES forSubview: tall];
      [gRoot layoutTrellis];
      Size(540, 300);
      Expect(@"content that got short while it's resized: the scroller goes at once", !Bar());
      [in setHidden: NO forSubview: tall];
      [gRoot layoutTrellis];
      Size(530, 300);
      Expect(@"and comes back at once", Bar());

      /* Closed with the look still to come. */
      Size(520, 300);
      [gWin setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      gRoot = nil; gScroll = nil;
      Turns(0.5);
      Expect(@"gone before it", YES);
      [gWin close];
    }
  printf(gFail ? "SCROLLREST FAIL (%d)\n" : "SCROLLREST OK\n", gFail);
  return gFail != 0;
}
