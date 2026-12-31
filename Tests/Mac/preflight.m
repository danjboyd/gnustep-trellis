/* macOS preflight for the view tests (make -f Makefile.macos preflight).
   It checks what the GUI tests need from the session they run in, and
   nothing about Trellis:
     1. AppKit starts (-finishLaunching);
     2. there's a main screen with a non-empty frame;
     3. a window ordered front becomes key;
     4. a synthetic mouse down and up on a button in it reach the button's
        action once;
     5. a private named pasteboard keeps what's written to it.
   Prints one line per check and PREFLIGHT OK, or PREFLIGHT FAIL (exit 2).
   A failure means the environment can't run the GUI suite: check-view
   then reports every case NOT_RUN_ENVIRONMENT and fails. It never turns a
   case into a skip, and a pass here doesn't make any case pass. */
#import <AppKit/AppKit.h>

static int gFail = 0;
static void Check(const char *what, BOOL ok, NSString *detail)
{
  printf("%s %s%s%s\n", ok ? "ok  " : "FAIL", what, [detail length] ? ": " : "", [detail length] ? [detail UTF8String] : "");
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(double seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSEventMaskAny untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

@interface PFTarget : NSObject
@property NSInteger hits;
- (void)hit:(id)sender;
@end
@implementation PFTarget
- (void)hit:(id)sender { (void)sender; self.hits++; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp setActivationPolicy: NSApplicationActivationPolicyAccessory];
      [NSApp finishLaunching];
      Check("AppKit started", NSApp != nil, nil);

      NSScreen *screen = [NSScreen mainScreen];
      NSRect sf = screen ? [screen frame] : NSZeroRect;
      Check("a main screen with a non-empty frame", screen != nil && NSWidth(sf) > 0 && NSHeight(sf) > 0,
            [NSString stringWithFormat: @"%lu screens, main %@", (unsigned long)[[NSScreen screens] count],
             screen ? NSStringFromRect(sf) : @"nil"]);
      if (screen == nil)
        {
          printf("PREFLIGHT FAIL\n");
          return 2;
        }

      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 240, 120)
                                                styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(60, 40, 120, 32)];
      [b setTitle: @"Preflight"];
      PFTarget *t = [PFTarget new];
      [b setTarget: t];
      [b setAction: @selector(hit:)];
      [[w contentView] addSubview: b];
      [NSApp activateIgnoringOtherApps: YES];
      [w makeKeyAndOrderFront: nil];
      Turn(0.5);
      Check("a window ordered front becomes key", [w isKeyWindow],
            [NSString stringWithFormat: @"visible %d, key window %@", [w isVisible], [NSApp keyWindow] == w ? @"this one" : @"another or none"]);

      NSPoint p = [b convertPoint: NSMakePoint(NSMidX([b bounds]), NSMidY([b bounds])) toView: nil];
      NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p modifierFlags: 0
                                        timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [w windowNumber]
                                          context: nil eventNumber: 1 clickCount: 1 pressure: 1];
      NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: p modifierFlags: 0
                                      timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [w windowNumber]
                                        context: nil eventNumber: 2 clickCount: 1 pressure: 0];
      [NSApp postEvent: up atStart: NO];   /* the button's tracking loop takes it */
      [w sendEvent: down];
      Turn(0.2);
      Check("a synthetic click reaches the button's action once", t.hits == 1,
            [NSString stringWithFormat: @"%ld actions", (long)t.hits]);

      NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
      NSString *sentinel = [[NSUUID UUID] UUIDString];
      [pb declareTypes: @[ NSPasteboardTypeString ] owner: nil];
      BOOL wrote = [pb setString: sentinel forType: NSPasteboardTypeString];
      NSString *back = [pb stringForType: NSPasteboardTypeString];
      Check("a private named pasteboard keeps what's written", wrote && [back isEqualToString: sentinel],
            [NSString stringWithFormat: @"%@ (%@)", [pb name], back ? @"read back" : @"nothing read"]);
      [pb releaseGlobally];

      [w orderOut: nil];
      printf("%s\n", gFail ? "PREFLIGHT FAIL" : "PREFLIGHT OK");
      return gFail ? 2 : 0;
    }
}
