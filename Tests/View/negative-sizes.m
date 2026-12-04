/* No view gets a negative frame (gnustep-trellis #3): a box smaller than
   its padding, a scroll box narrower than its scroller (GNUstep 0.31
   reported a negative content size there; faked here), a root laid out
   at 0x0. Every -setFrame: is watched. Prints NEGATIVE-SIZES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import <objc/runtime.h>

static int gFail = 0, gNegative = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static IMP gSetFrame, gContentSize;
static BOOL gFakeNegative = NO;
static void WatchSetFrame(id self, SEL _cmd, NSRect r)
{
  if (r.size.width < 0 || r.size.height < 0)
    {
      gNegative++;
      printf("     negative frame on %s: %s\n", object_getClassName(self), [NSStringFromRect(r) UTF8String]);
    }
  ((void (*)(id, SEL, NSRect))gSetFrame)(self, _cmd, r);
}
static NSSize FakeContentSize(id self, SEL _cmd)
{
  NSSize s = ((NSSize (*)(id, SEL))gContentSize)(self, _cmd);
  /* GNUstep 0.31: frame width minus a legacy scroller, unclamped. */
  if (gFakeNegative) s.width = [self frame].size.width - 15;
  return s;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Method m = class_getInstanceMethod([NSView class], @selector(setFrame:));
      gSetFrame = method_setImplementation(m, (IMP)WatchSetFrame);
      Method c = class_getInstanceMethod([NSScrollView class], @selector(contentSize));
      gContentSize = class_replaceMethod([TRScrollBox class], @selector(contentSize), (IMP)FakeContentSize, method_getTypeEncoding(c));
      if (gContentSize == NULL) gContentSize = method_getImplementation(c);

      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<row no-outlet=\"yes\">"
        @"<column no-outlet=\"yes\" style=\"width: 5px; padding: 8px; border: 2px solid black\">"
        @"  <scroll no-outlet=\"yes\" id=\"inner\" style=\"height: 30px\"><column><label>a</label><label>b</label><label>c</label></column></scroll>"
        @"  <label>squeezed</label></column>"
        @"<scroll no-outlet=\"yes\" id=\"thin\" style=\"width: 6px\"><column style=\"padding: 4px\"><label>y</label></column></scroll>"
        @"<column style=\"display: contents\"><label>c</label></column>"
        @"<scroll no-outlet=\"yes\" id=\"wide\" style=\"flex: 1; height: 50px\"><column><label>one</label><label>two</label><label>three</label><label>four</label><label>five</label><label>six</label></column></scroll>"
        @"</row>" name: @"n.trellis" error: &err];
      TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (b == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      gFakeNegative = YES;
      [b setFrame: NSMakeRect(0, 0, 0, 0)];
      [b layoutTrellis];
      Expect("a root laid out at 0x0, a box smaller than its padding: no negative frames", gNegative == 0);
      [b setFrame: NSMakeRect(0, 0, 300, 200)];
      [b layoutTrellis];
      [b setFrame: NSMakeRect(0, 0, 4, 4)];
      [b layoutTrellis];
      Expect("a scroll box narrower than its scroller (negative content size): no negative frames", gNegative == 0);
      /* GNUstep's own path: a wide scroll box shrinking below its scroller.
         -[NSScrollView setFrame:] autoresized the clip view (old width plus
         the change: negative) before -tile placed it. */
      gFakeNegative = NO;
      gNegative = 0;
      NSScrollView *wide = (NSScrollView *)[TRLoader viewWithIdentifier: @"wide" inView: b];
      [b setFrame: NSMakeRect(0, 0, 300, 60)];
      [b layoutTrellis];
#ifdef GNUSTEP
      Expect("GNUstep: a scroll box leaves its subviews to -tile (no autoresize pass to go negative)",
             [wide hasVerticalScroller] && ![wide autoresizesSubviews]);
#endif
      [wide setFrame: NSMakeRect(0, 0, 3, 3)];
      Expect("a wide scroll box shrunk below its scroller: no negative clip view or scroller", gNegative == 0);
      [b setFrame: NSMakeRect(0, 0, 300, 60)];
      [b layoutTrellis];
      NSRect clip = [[wide contentView] frame];
      Expect("grown back, its clip view fills the content area again",
             NSWidth([wide frame]) > 50 && fabs(NSWidth(clip) - [wide contentSize].width) < 0.5
             && fabs(NSHeight(clip) - [wide contentSize].height) < 0.5 && NSWidth(clip) > 30);
      NSScrollView *thin = (NSScrollView *)[TRLoader viewWithIdentifier: @"thin" inView: b];
      Expect("its content box is 0 wide, not negative", [[thin documentView] frame].size.width >= 0);
    }
  printf("%s\n", gFail ? "NEGATIVE-SIZES FAIL" : "NEGATIVE-SIZES OK");
  return gFail ? 1 : 0;
}
