/* At a fractional scale factor every view a layout places begins and ends
   on a whole device pixel, and neighbours still meet; at a whole one the
   frames are whole points, as before. Run at 1.25, 1.5, 1 and 2 (each in
   its own process: the back end takes the scale when it starts).
   GNUstep only. Prints WHOLEPIXELS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRCanvasView.h"
#import "TRLoader.h"
#include <sys/wait.h>
#include <unistd.h>

@interface WPPlain : NSView @end
@implementation WPPlain
- (NSSize)intrinsicContentSize { return NSMakeSize(50, 10); }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static BOOL Whole(CGFloat v) { return fabs(v - round(v)) < 0.001; }

#ifdef GNUSTEP
static int gSeen, gOff;
static void Walk(NSView *v)
{
  for (NSView *s in [v subviews])
    {
      if ([s isHidden]) continue;
      NSRect d = [v convertRect: [s frame] toView: nil];
      gSeen++;
      if (!(Whole(NSMinX(d)) && Whole(NSMinY(d)) && Whole(NSMaxX(d)) && Whole(NSMaxY(d))))
        {
          if (gOff++ < 6) printf("     %s off: %s\n", [NSStringFromClass([s class]) UTF8String], [NSStringFromRect(d) UTF8String]);
        }
      Walk(s);
    }
}
static NSRect In(NSView *root, NSString *ident)
{
  NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
  return [v convertRect: [v bounds] toView: nil];
}

static int Run(const char *scale)
{
  @autoreleasepool
    {
      NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
      NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
      vol[@"GSScaleFactor"] = @(scale);
      [ud removeVolatileDomainForName: NSArgumentDomain];
      [ud setVolatileDomain: vol forName: NSArgumentDomain];
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column id=\"all\" no-outlet=\"yes\" style=\"padding: 7px; gap: 3px\">"
        @"<row style=\"gap: 0; height: 31px; align-items: stretch\"><box id=\"a\" no-outlet=\"yes\" style=\"flex: 1\"/><box id=\"b\" no-outlet=\"yes\" style=\"flex: 1\"/><box id=\"c\" no-outlet=\"yes\" style=\"flex: 1\"/></row>"
        @"<column id=\"in\" no-outlet=\"yes\" style=\"border: 1px solid #888; flex: 1; padding: 5px\">"
        @"<row style=\"gap: 1px\"><label no-outlet=\"yes\">Some words</label><button no-outlet=\"yes\">Press</button></row>"
        @"<column style=\"gap: 1px; height: 41px\"><view type=\"WPPlain\" id=\"own\" no-outlet=\"yes\" style=\"flex: 1\"/><box id=\"under\" no-outlet=\"yes\" style=\"flex: 1\"/></column>"
        @"<box id=\"fill\" no-outlet=\"yes\" style=\"flex: 1\"/></column>"
        @"<label id=\"last\" no-outlet=\"yes\">The line at the bottom</label></column>"
                                                              name: @"wp.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
      if (!root) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [w orderFront: nil];
      CGFloat k = [w userSpaceScaleFactor];
      printf("     scale %.2f\n", k);
      Expect("the window has the scale asked for", fabs(k - atof(scale)) < 0.01);
      for (int step = 0; step < 4; step++)
        {
          /* Sizes that are whole pixels, as a window's always are. */
          [root setFrame: NSMakeRect(0, 0, round((320 + 7 * step) * k) / k, round((200 + 5 * step) * k) / k)];
          [root layoutTrellis];
          gSeen = gOff = 0;
          Walk(root);
          char what[120];
          snprintf(what, sizeof what, "%s: size %d: %d views, %d not on whole device pixels", scale, step, gSeen, gOff);
          Expect(what, gSeen >= 8 && gOff == 0);
          NSRect a = In(root, @"a"), b = In(root, @"b"), c = In(root, @"c"), in = In(root, @"in"), fill = In(root, @"fill");
          Expect("neighbours without a gap meet", fabs(NSMaxX(a) - NSMinX(b)) < 0.001 && fabs(NSMaxX(b) - NSMinX(c)) < 0.001);
          CGFloat line = NSMinY(In(root, @"own")) - NSMaxY(In(root, @"under"));
          Expect("the line beside an app's own view is there", line > 0.999 && line < 2.001);
          Expect("a box inside stays inside", NSContainsRect(NSInsetRect(in, -0.001, -0.001), fill) && NSWidth(fill) > 100);
          if (Whole(k))
            {
              BOOL points = YES;
              for (NSString *i in @[@"a", @"b", @"c", @"in", @"fill"])
                {
                  NSRect f = [[TRLoader viewWithIdentifier: i inView: root] frame];
                  points = points && Whole(NSMinX(f)) && Whole(NSMinY(f)) && Whole(NSWidth(f)) && Whole(NSHeight(f));
                }
              Expect("at a whole scale: whole points, as before", points);
            }
        }
      /* A root that itself starts between two pixels, in a view that isn't
         Trellis's; then moved on by part of one, its size the same. */
      NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 400, 240)];
      [w setContentView: host];
      [host addSubview: root];
      NSPoint at[3] = { NSMakePoint(10.3, 12.9), NSMakePoint(10.7, 12.1), NSMakePoint(12, 12) };
      for (int i = 0; i < 3; i++)
        {
          [root setFrame: NSMakeRect(at[i].x, at[i].y, 320, 200)];
          [root layoutTrellisIfNeeded];
          if (Whole(k)) continue;   /* whole points from its origin, as before */
          gSeen = gOff = 0;
          Walk(root);
          char what[120];
          snprintf(what, sizeof what, "%s: starting at %.1f, %.1f: %d views, %d not on whole device pixels", scale, at[i].x, at[i].y, gSeen, gOff);
          Expect(what, gSeen >= 8 && gOff == 0);
          NSRect a = In(root, @"a"), b = In(root, @"b");
          Expect("neighbours meet there too", fabs(NSMaxX(a) - NSMinX(b)) < 0.001);
          /* Without padding the first box starts where the root does, and the last ends there. */
          [root setStyleDeclarations: @"padding: 0" ];
          [root layoutTrellis];
          NSRect r = [root convertRect: [root bounds] toView: nil], last = In(root, @"last");
          a = In(root, @"a");
          gSeen = gOff = 0;
          Walk(root);
          Expect("without padding: on whole pixels, and nothing past the root's edges", gOff == 0 && NSContainsRect(NSInsetRect(r, -0.001, -0.001), a) && NSContainsRect(NSInsetRect(r, -0.001, -0.001), last)
                 && NSMinX(a) - NSMinX(r) < 1 && NSMaxX(r) - NSMaxX(In(root, @"in")) < 1);
          [root setStyleDeclarations: @"padding: 7px"];
        }
      /* Laid over a canvas by the app: on the pixels too. One the canvas
         places keeps whole points, as it does at 1x. */
      TRCanvasView *canvas = [[TRCanvasView alloc] initWithFrame: [host bounds]];
      [host addSubview: canvas];
      [root removeFromSuperview];
      [canvas addSubview: root];
      [root setFrame: NSMakeRect(0, 0, round(320 * k) / k, round(200 * k) / k)];
      [root layoutTrellis];
      gSeen = gOff = 0;
      Walk(root);
      if (!Whole(k)) Expect("a box over a canvas is on whole device pixels", gSeen >= 8 && gOff == 0);
      [root removeFromSuperview];
      [root setFrame: NSMakeRect(0, 0, 320, 200)];
      [canvas addChildView: root forKey: @"card" position: NSMakePoint(10, 10)];
      [root layoutTrellis];
      NSRect f = [[TRLoader viewWithIdentifier: @"in" inView: root] frame];
      Expect("a canvas's child keeps whole points", Whole(NSMinX(f)) && Whole(NSMinY(f)) && Whole(NSWidth(f)) && Whole(NSHeight(f)));
      [w orderOut: nil];
    }
  return gFail ? 1 : 0;
}
#endif

int main(int argc, const char **argv)
{
#ifndef GNUSTEP
  printf("WHOLEPIXELS SKIP (GNUstep only)\n");
  return 0;
#else
  if (argc > 2 && strcmp(argv[1], "--scale") == 0) return Run(argv[2]);
  const char *scales[] = { "1.25", "1.5", "1", "2" };
  for (int i = 0; i < 4; i++)
    {
      pid_t p = fork();
      if (p == 0) { execl("/proc/self/exe", argv[0], "--scale", scales[i], (char *)NULL); _exit(127); }
      int st = 0;
      waitpid(p, &st, 0);
      if (!WIFEXITED(st) || WEXITSTATUS(st) != 0) gFail++;
    }
  printf(gFail ? "WHOLEPIXELS FAIL\n" : "WHOLEPIXELS OK\n");
  return gFail ? 1 : 0;
#endif
}
