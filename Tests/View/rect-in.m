/* TestRectIn() (Tests/View/TestControls.h), and the same two-corner
   conversion in TRBoxView.m, against coordinates worked out by hand from
   the frames: gnustep-gui 0.32.0's -convertRect:fromView: drops the offsets
   without a window, so the tests measure with this instead.
   - root (unflipped, 400x300) > A (unflipped, 10,20 200x150)
       > B (flipped, 5,7 100x80) > C (unflipped, 3,4 30x10).
     C's y in B runs 4..14 from B's top, so 66..76 from its bottom; in A
     73..83; in root 93..103. x: 3+5+10 = 18. Expected {18, 93, 30, 10}.
   - root > D (flipped, 50,60 40x20) > E (unflipped, 2,3 10x5).
     E's y in D: 3..8 from the top, 12..17 from the bottom; in root 72..77.
     Expected {52, 72, 10, 5}.
   - C in A: {8, 73, 30, 10}; C in B: its frame, {3, 4, 30, 10}.
   The same, with root in a window, also against AppKit's own conversion
   (which 0.32.0 gets right in a window). Prints RECTIN OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"

@interface FlippedView : NSView
@end
@implementation FlippedView
- (BOOL)isFlipped { return YES; }
@end

static int gFail;
static void Same(const char *what, NSRect got, NSRect want)
{
  BOOL ok = fabs(got.origin.x - want.origin.x) < 0.01 && fabs(got.origin.y - want.origin.y) < 0.01
         && fabs(got.size.width - want.size.width) < 0.01 && fabs(got.size.height - want.size.height) < 0.01;
  printf("%s %s: %s\n", ok ? "ok  " : "FAIL", what, [NSStringFromRect(got) UTF8String]);
  if (!ok) { printf("     expected %s\n", [NSStringFromRect(want) UTF8String]); gFail = 1; }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 300)];
      NSView *a = [[NSView alloc] initWithFrame: NSMakeRect(10, 20, 200, 150)];
      NSView *b = [[FlippedView alloc] initWithFrame: NSMakeRect(5, 7, 100, 80)];
      NSView *c = [[NSView alloc] initWithFrame: NSMakeRect(3, 4, 30, 10)];
      NSView *d = [[FlippedView alloc] initWithFrame: NSMakeRect(50, 60, 40, 20)];
      NSView *e = [[NSView alloc] initWithFrame: NSMakeRect(2, 3, 10, 5)];
      [root addSubview: a]; [a addSubview: b]; [b addSubview: c];
      [root addSubview: d]; [d addSubview: e];

      for (int pass = 0; pass < 2; pass++)
        {
          NSWindow *w = nil;
          if (pass == 1)
            {
              w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
              [w setReleasedWhenClosed: NO];
              [w setContentView: root];
              [root setFrame: NSMakeRect(0, 0, 400, 300)];
            }
          const char *where = pass ? "in a window" : "no window";
          char m[128];
          snprintf(m, sizeof m, "C in root, through flipped B (%s)", where);
          Same(m, TestRectIn(root, c), NSMakeRect(18, 93, 30, 10));
          snprintf(m, sizeof m, "E in root, in flipped D (%s)", where);
          Same(m, TestRectIn(root, e), NSMakeRect(52, 72, 10, 5));
          snprintf(m, sizeof m, "C in A (%s)", where);
          Same(m, TestRectIn(a, c), NSMakeRect(8, 73, 30, 10));
          snprintf(m, sizeof m, "C in its flipped parent B: its frame (%s)", where);
          Same(m, TestRectIn(b, c), NSMakeRect(3, 4, 30, 10));
          if (pass == 1)
            {
              Same("C in root: AppKit's own conversion, in a window", [root convertRect: [c bounds] fromView: c], NSMakeRect(18, 93, 30, 10));
              Same("E in root: AppKit's own conversion, in a window", [root convertRect: [e bounds] fromView: e], NSMakeRect(52, 72, 10, 5));
              [w setContentView: nil];
              [w close];
            }
        }
    }
  printf("%s\n", gFail ? "RECTIN FAIL" : "RECTIN OK");
  return gFail;
}
