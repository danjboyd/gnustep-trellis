/* Right to left (dir="rtl"), a side-by-side split runs from the right:
   the first pane (the sidebar) at the right edge, its divider at its left,
   and the arrow keys move the divider the way they point. Top-to-bottom
   splits and left-to-right ones are unchanged. Prints SPLITRTL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

@interface TRSplitView (Private)
- (NSRect)rectOfDivider:(NSInteger)i;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

static TRSplitView *Load(NSString *dir, NSWindow **outW)
{
  NSString *src = [NSString stringWithFormat:
    @"<column %@ style=\"height: 300px\"><split id=\"sp\" style=\"flex: 1\">"
    @"<column id=\"side\" style=\"width: 160px\"><label>Side</label></column>"
    @"<column id=\"main\"><label>Main</label></column></split></column>", dir];
  NSError *err = nil;
  TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err] owner: nil options: nil error: &err];
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 520, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  /* -layoutTrellis, not AppKit's -layoutSubtreeIfNeeded: gnustep-gui 0.32.0's
     constraint engine corrupts the heap there, even in a window with no Trellis
     views; a Trellis tree lays itself out. */
  [b layoutTrellis];
  *outW = w;
  return (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: b];
}

static void Key(NSWindow *w, NSView *v, unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  NSEvent *e = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                            windowNumber: [w windowNumber] context: nil characters: s
             charactersIgnoringModifiers: s isARepeat: NO keyCode: 0];
  [v keyDown: e];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = nil;
      TRSplitView *sp = Load(@"dir=\"rtl\"", &w);
      if (sp == nil) { printf("SPLITRTL FAIL\n"); return 1; }
      NSView *side = [TRLoader viewWithIdentifier: @"side" inView: sp];
      NSView *main_ = [TRLoader viewWithIdentifier: @"main" inView: sp];
      NSRect sf = [side frame], mf = [main_ frame];
      printf("     rtl: side x %.0f w %.0f, main x %.0f w %.0f\n", NSMinX(sf), NSWidth(sf), NSMinX(mf), NSWidth(mf));
      Expect("the first pane is at the right edge", fabs(NSMaxX(sf) - NSWidth([sp bounds])) < 0.5 && NSMinX(mf) < 0.5);
      NSRect dr = [sp rectOfDivider: 0];
      Expect("its divider is at its left", fabs(NSMaxX(dr) - NSMinX(sf)) < 0.5 && NSMinX(dr) >= NSMaxX(mf) - 0.5);
      CGFloat before = NSWidth(sf);
      [w makeFirstResponder: sp];
      Key(w, sp, NSRightArrowFunctionKey);
      [(TRBoxView *)[sp superview] layoutTrellis];
      CGFloat afterRight = NSWidth([side frame]);
      printf("     right arrow: side %.0f -> %.0f\n", before, afterRight);
      Expect("the right arrow moves the divider right (the sidebar narrows)", afterRight < before - 0.5);
      Expect("the sidebar still ends at the right edge", fabs(NSMaxX([side frame]) - NSWidth([sp bounds])) < 0.5);
      [w close];

      NSWindow *w2 = nil;
      TRSplitView *sp2 = Load(@"", &w2);
      NSView *side2 = [TRLoader viewWithIdentifier: @"side" inView: sp2];
      Expect("left to right, the first pane is at the left", NSMinX([side2 frame]) < 0.5);
      [w2 close];
      printf(gFail ? "SPLITRTL FAIL\n" : "SPLITRTL OK\n");
      return gFail ? 1 : 0;
    }
}
