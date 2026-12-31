/* Replacing a document that has a <window-header> keeps the window's
   size (headless; run with -GSScaleFactor 2 by make check-gui). The
   header's toolbar comes down with the old document and goes up with the
   new one; at a scale factor its height is a fraction of a point
   (44.03pt at 2x), and each swap left the content half a point to a
   point shorter and the window a pixel shorter: a view switcher in the
   header crept up the window at every screen change. Nor may the window
   be seen to shrink and grow back, where libs-gui moves it there over a
   fraction of a second. Prints
   HEADERREPLACE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Pump(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *ev = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                          inMode: NSDefaultRunLoopMode dequeue: YES];
      if (ev) [NSApp sendEvent: ev];
    }
}

static NSString *Doc(int i)
{
  return [NSString stringWithFormat:
    @"<column><window-header title=\"Screen %d\">"
    @"<view-switcher><view-item title=\"Table\" selected=\"%@\"/><view-item title=\"Build\" selected=\"%@\"/></view-switcher>"
    @"<button no-outlet=\"yes\" kind=\"primary\">New</button></window-header><label>Body %d</label></column>",
    i, i % 2 ? @"no" : @"yes", i % 2 ? @"yes" : @"no", i];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(0) name: @"h.trellis" error: &err]
                                      owner: nil options: nil error: &err];
      if (b == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 300)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: b];
      [b layoutTrellis];
      [w orderFront: nil];
      Pump(0.3);
      printf("     scale %g\n", [w userSpaceScaleFactor]);
      NSSize content0 = [[w contentView] frame].size;
      NSRect frame0 = [w frame];
      printf("     first: window %s, content %s\n", [NSStringFromRect(frame0) UTF8String], [NSStringFromSize(content0) UTF8String]);
      CGFloat worstContent = 0, worstFrame = 0, worstOnTheWay = 0;
      for (int i = 1; i <= 6; i++)
        {
          TRMarkupDocument *d = [TRMarkupDocument documentWithString: Doc(i) name: @"h.trellis" error: &err];
          [TRLoader replaceBox: (TRBoxView *)[w contentView] withDocument: d owner: nil options: nil error: &err];
          for (int t = 0; t < 15; t++)
            {
              worstOnTheWay = MAX(worstOnTheWay, fabs(NSHeight([w frame]) - NSHeight(frame0)));
              Pump(0.02);
            }
          NSSize c = [[w contentView] frame].size;
          NSRect f = [w frame];
          worstContent = MAX(worstContent, fabs(c.height - content0.height));
          worstFrame = MAX(worstFrame, MAX(fabs(NSHeight(f) - NSHeight(frame0)), fabs(NSMinY(f) - NSMinY(frame0))));
          printf("     replace %d: window %s, content %s\n", i, [NSStringFromRect(f) UTF8String], [NSStringFromSize(c) UTF8String]);
        }
      Expect("six replacements: the content keeps its height", worstContent < 0.25);
      Expect("...and the window its height and place", worstFrame < 0.5);
      Expect("...all the way through", worstOnTheWay < 0.5);
      [w close];
      if (gFail == 0) printf("HEADERREPLACE OK\n");
    }
  return gFail ? 1 : 0;
}
