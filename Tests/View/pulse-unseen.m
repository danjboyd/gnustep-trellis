/* -tr-pulse costs nothing while nobody can see it (0.14.2, headless): no
   wakeup in a hidden tab or a window that's off screen, and it goes on by
   itself when it's seen again. Prints PULSEUNSEEN OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"

static int gFail = 0, gTicks = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Pump(double s)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: end];
}

/* Wakeups in half a second, once what was under way is over. */
static int Ticks(void)
{
  Pump(0.15);
  gTicks = 0;
  Pump(0.5);
  return gTicks;
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    Method m = class_getInstanceMethod([TRBoxView class], @selector(tr_pulseTick:));
    void (*was)(id, SEL, id) = (void (*)(id, SEL, id))method_getImplementation(m);
    method_setImplementation(m, imp_implementationWithBlock(^(id me, id t) { gTicks++; was(me, @selector(tr_pulseTick:), t); }));

    NSError *err = nil;
    TRMarkupDocument *d = [TRMarkupDocument documentWithString:
      @"<column><column id=\"tab\"><box style=\"width: 10px; height: 10px; flex-shrink: 0; -tr-pulse: 1s\"/></column></column>" name: @"p" error: &err];
    TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
    if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); return 1; }
    NSView *tab = [TRLoader viewWithIdentifier: @"tab" inView: b];
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskMiniaturizable
                                                backing: NSBackingStoreBuffered defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setContentView: b];
    [w orderFront: nil];
    [b layoutTrellis];
    Expect("it pulses in a window", Ticks() >= 5);
    [b setHidden: YES forSubview: tab];
    int n = Ticks();
    if (n) printf("     %d wakeups\n", n);
    Expect("in a hidden tab: no wakeups", n == 0);
    [b setHidden: NO forSubview: tab];
    Expect("shown again, it goes on", Ticks() >= 5);
    [w orderOut: nil];
    n = Ticks();
    if (n) printf("     %d wakeups\n", n);
    Expect("window off screen: no wakeups", n == 0);
    [w displayIfNeeded];
    Expect("...nor after a draw there", Ticks() == 0);
    [w orderFront: nil];
    Expect("back on screen, it goes on", Ticks() >= 5);
    [w orderOut: nil];
    (void)Ticks();
    [w orderFront: nil];
    Expect("...with nothing drawn in between too", Ticks() >= 5);
    [w miniaturize: nil];
    n = Ticks();
    if (n) printf("     %d wakeups\n", n);
    Expect("miniaturized: no wakeups", n == 0);
    [w deminiaturize: nil];
    Expect("...and on again", Ticks() >= 5);
    [w close];
    Expect("closed: no wakeups", Ticks() == 0);
  }
  printf("%s\n", gFail ? "PULSEUNSEEN FAIL" : "PULSEUNSEEN OK");
  return gFail != 0;
}
