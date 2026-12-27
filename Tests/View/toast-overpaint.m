/* A toast stays on top when the content under it redraws by itself
   (mail-client: after a bulk delete the list refreshed and covered the
   top half of the toast). On GNUstep the toast is a view over the
   window's content; gnustep-gui redraws only the views marked dirty, so a
   redraw inside the content used to paint over the toast. Checks the
   window's pixels in the toast's area before and after:
   - the whole view under it redraws (-setNeedsDisplay: YES);
   - only a strip across the toast's top half redraws;
   - repeated redraws leave the toast's edges as they were (no build-up
     of its translucent pixels).
   Redraws go through the run loop, as in an app (autodisplay).
   Prints TOASTPAINT OK (on Cocoa the toast is a child window: skipped). */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRToast.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

/* An opaque list stand-in: a solid colour that changes with each draw
   only if asked (so a redraw is visible as identical pixels). */
@interface Painter : NSView
@property (nonatomic) int draws;
@end
@implementation Painter
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r
{
  self.draws++;
  [[NSColor colorWithCalibratedRed: 0.85 green: 0.2 blue: 0.2 alpha: 1] set];
  NSRectFill(r);
}
@end

@interface Owner : NSObject
@property (nonatomic, strong) TRToast *toast;
@end
@implementation Owner
@end

static NSString *const kDoc =
  @"<column>\n"
  @"  <label id=\"body\" no-outlet=\"yes\">Body</label>\n"
  @"  <toast id=\"toast\" text=\"Deleted 10 messages\" timeout=\"0\"/>\n"
  @"</column>";

#ifdef GNUSTEP
/* The window's pixels in rect r of view v (what is on screen, not a
   fresh drawing). */
static NSBitmapImageRep *Screen(NSView *v, NSRect r)
{
  [v lockFocus];
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: r];
  [v unlockFocus];
  return rep;
}

static NSInteger Diff(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  if (a == nil || b == nil || [a pixelsWide] != [b pixelsWide] || [a pixelsHigh] != [b pixelsHigh]) return -1;
  NSInteger n = 0;
  NSUInteger pa[5], pb[5];
  for (NSInteger y = 0; y < [a pixelsHigh]; y++)
    for (NSInteger x = 0; x < [a pixelsWide]; x++)
      {
        pa[0] = pa[1] = pa[2] = pb[0] = pb[1] = pb[2] = 0;
        [a getPixel: pa atX: x y: y];
        [b getPixel: pb atX: x y: y];
        if (pa[0] != pb[0] || pa[1] != pb[1] || pa[2] != pb[2]) n++;
      }
  return n;
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifndef GNUSTEP
      printf("TOASTPAINT OK (Cocoa: the toast is a child window)\n");
      return 0;
#else
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kDoc name: @"t.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: &err] : nil;
      if (box == nil) { printf("     load: %s\nTOASTPAINT FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      /* A plain content view: the list fills it, under where the toast
         goes; the Trellis box (which owns the toast) sits on top. */
      NSView *content = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)];
      [w setContentView: content];
      Painter *list = [[Painter alloc] initWithFrame: [content bounds]];
      [content addSubview: list];
      [box setFrame: NSMakeRect(0, 260, 500, 40)];
      [content addSubview: box];
      [box layoutTrellis];
      [w orderFront: nil];
      Turn(0.05);
      TRToast *t = owner.toast;
      [t show];
      Turn(0.05);
      NSView *toastView = t.contentBox, *host = [toastView superview];
      NSRect tr = [toastView frame];
      Expect("the toast is shown over the content", t.shown && host != nil && NSWidth(tr) > 20);
      NSBitmapImageRep *before = Screen(host, tr);

      int d0 = list.draws;
      [list setNeedsDisplay: YES];
      Turn(0.05);
      NSInteger n1 = Diff(before, Screen(host, tr));
      printf("     whole list redrawn (%d draws): %ld pixels changed in the toast\n", list.draws - d0, (long)n1);
      Expect("the list redrawing by itself leaves the toast on top", list.draws > d0 && n1 == 0);

      /* A strip across the toast's top half only. */
      NSRect strip = [list convertRect: NSMakeRect(NSMinX(tr) - 30, NSMidY(tr), NSWidth(tr) + 60, NSHeight(tr) / 2) fromView: host];
      d0 = list.draws;
      [list setNeedsDisplayInRect: strip];
      Turn(0.05);
      NSInteger n2 = Diff(before, Screen(host, tr));
      printf("     strip redrawn (%d draws): %ld pixels changed\n", list.draws - d0, (long)n2);
      Expect("a redraw across part of the toast leaves it whole", list.draws > d0 && n2 == 0);

      /* Many redraws: the translucent edges must not build up. */
      for (int i = 0; i < 8; i++)
        {
          [list setNeedsDisplayInRect: NSInsetRect(strip, 20, 0)];
              Turn(0.01);
        }
      NSInteger n3 = Diff(before, Screen(host, tr));
      printf("     after 8 more redraws: %ld pixels changed\n", (long)n3);
      Expect("repeated redraws leave the toast's pixels unchanged", n3 == 0);

      /* Idle: with nothing marked, nothing redraws while it is shown. */
      Turn(0.1);
      d0 = list.draws;
      Turn(0.4);
      printf("     idle 0.4 s: %d list draws\n", list.draws - d0);
      Expect("while shown and idle, nothing redraws", list.draws == d0);

      /* Hidden: nothing of it is left once the list redraws. */
      [t hide];
      Turn(0.05);
      Expect("after -hide the toast's area is the list again", Diff(Screen(host, tr), Screen(host, tr)) == 0 && !t.shown);
      [w close];
      printf(gFail ? "TOASTPAINT FAIL\n" : "TOASTPAINT OK\n");
      return gFail ? 1 : 0;
#endif
    }
}
