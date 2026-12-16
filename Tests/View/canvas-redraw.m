/* <canvas> drawing (headless, Card Table's two drawing bugs):
   - at a fractional zoom one draw of the world leaves no visible child
     marked, even with an empty or hidden label beside its text (one
     still marked with nothing visible kept its card marked: cardtable) (a child left marked is later drawn alone, without what's
     behind it: text twice, bold and smeared; GNUstep only);
   - a box with opacity added with -addChildView:forKey:position: is
     faded over all of it (the veil followed -setFrameSize: only).
   Prints CANVASREDRAW OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void MarkAll(NSView *v)
{
  [v setNeedsDisplay: YES];
  for (NSView *s in [v subviews]) MarkAll(s);
}

static NSUInteger CountMarked(NSView *v, NSView *world)
{
  NSUInteger n = 0;
  for (NSView *s in [v subviews])
    {
      if ([s needsDisplay] && ![s isHiddenOrHasHiddenAncestor]
          && !NSIsEmptyRect(NSIntersectionRect([world visibleRect], TestRectIn(world, s))))
        n++;
      n += CountMarked(s, world);
    }
  return n;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSMutableString *src = [NSMutableString stringWithString: @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" style=\"flex-grow: 1\">"];
      for (int i = 0; i < 150; i++)
        [src appendFormat: @"<column data-key=\"c%d\" no-outlet=\"yes\" style=\"left: %dpx; top: %dpx; width: 97px; height: 61px; background-color: #f4f4f4; padding: 5px\">"
                           @"<label>Card %d</label><label style=\"height: 0px\"></label><label style=\"display: none\">Hidden</label></column>",
                           i, 13 + (i % 15) * 103, 7 + (i / 15) * 67, i];
      [src appendString: @"</canvas></column>"];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"redraw.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 600) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 900, 600)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRCanvasView *cv = (TRCanvasView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      NSView *world = nil;
      for (NSView *s in [cv subviews])
        if ([s isKindOfClass: NSClassFromString(@"TRCanvasWorld")]) world = s;
      Expect("the canvas has its world view", world != nil);
#ifdef GNUSTEP
      CGFloat scales[] = { 1.0, 1.1, 0.84, 0.76, 0.71, 0.63 };
      NSMutableString *left = [NSMutableString string];
      NSUInteger total = 0;
      for (unsigned k = 0; k < sizeof scales / sizeof *scales; k++)
        {
          [cv setCamera: TRMakeCanvasCamera(3.3, 2.7, scales[k]) animated: NO];
          [root display];
          MarkAll(world);
          [world displayRectIgnoringOpacity: [world visibleRect] inContext: nil];
          NSUInteger n = CountMarked(world, world);
          total += n;
          [left appendFormat: @" %.2f:%lu", scales[k], (unsigned long)n];
        }
      Expect("one draw of the world leaves no visible child marked, at any zoom", total == 0);
      {
        /* A label hidden at the draw, shown after it: it marks itself and
           every ancestor, so it is drawn (cardtable's question). */
        NSView *card = nil, *hid = nil;
        for (NSView *c in [world subviews])
          {
            for (NSView *l in [c subviews]) if ([l isHidden]) { hid = l; break; }
            if (hid) { card = c; break; }
          }
        Expect("(a card has a hidden label)", hid != nil && ![card needsDisplay] && ![world needsDisplay]);
        [hid setHidden: NO];
        [hid setNeedsDisplay: YES];
        Expect("...shown after the draw, it marks its card and the world again", [card needsDisplay] && [world needsDisplay]);
        [hid setHidden: YES];
        [root display];
      }
      printf("     still marked after the draw, by zoom:%s\n", [left UTF8String]);
      /* A miss bigger than libs-gui master's own slack (1e-9 of the
         magnitude) but well inside Trellis's 0.01: this toolchain's NSView
         alone would leave the card marked. */
      {
        [cv setCamera: TRMakeCanvasCamera(3.3, 2.7, 0.84) animated: NO];
        [root display];
        NSView *c0 = [[world subviews] firstObject];
        NSRect f = [c0 frame];
        [c0 setNeedsDisplay: YES];
        [world displayRectIgnoringOpacity: NSInsetRect(f, 0.001, 0.001) inContext: nil];
        Expect("...a drawn rect that misses a card's by 0.001 unmarks it", ![c0 needsDisplay]);
        [c0 setNeedsDisplay: YES];
        [world displayRectIgnoringOpacity: NSInsetRect(f, 2, 2) inContext: nil];
        Expect("...but one that misses it by 2 leaves it marked", [c0 needsDisplay]);
        [root display];
      }
      /* A draw into a bitmap isn't a draw into the window: marks stay. */
      [cv setCamera: TRMakeCanvasCamera(0, 0, 0.84) animated: NO];
      [root display];
      MarkAll(world);
      NSBitmapImageRep *rep = [world bitmapImageRepForCachingDisplayInRect: [world visibleRect]];
      [world cacheDisplayInRect: [world visibleRect] toBitmapImageRep: rep];
      Expect("...but a draw into a bitmap leaves the marks", CountMarked(world, world) > 0);
      [root display];
#endif
      /* Opacity on a child added from code. */
      TRBoxView *card = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column style=\"width: 160px; height: 210px; opacity: 0.62; background-color: #3366cc\"><label>Faded</label></column>" name: @"card.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      [cv setCamera: TRMakeCanvasCamera(0, 0, 1) animated: NO];
      [card setFrame: NSMakeRect(0, 0, 100, 100)];
      [card setFrame: NSMakeRect(0, 0, 160, 210)];
      [cv addChildView: card forKey: @"faded" position: NSMakePoint(40, 40)];
      [root layoutTrellis];
      NSView *veil = nil;
      for (NSView *s in [card subviews])
        if ([NSStringFromClass([s class]) isEqual: @"TRBoxVeil"]) veil = s;
#ifdef GNUSTEP
      Expect("a faded box added from code is faded all over (the veil covers it)",
             veil != nil && NSEqualRects([veil frame], [card bounds]));
      printf("     card %s, veil %s\n", [NSStringFromRect([card bounds]) UTF8String], [NSStringFromRect([veil frame]) UTF8String]);
#else
      (void)veil;
#endif
      [w close];
    }
  printf("%s\n", gFail ? "CANVASREDRAW FAIL" : "CANVASREDRAW OK");
  return gFail ? 1 : 0;
}
