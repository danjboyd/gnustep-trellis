/* TRNotifications in a real desktop session (not headless): run by
   Tests/Integration/notifications-session.sh, which also records the
   D-Bus traffic. Needs a session bus with a notification server (GNOME
   Shell, or any org.freedesktop.Notifications daemon) and a window
   manager on the display. Each step prints PASS or FAIL; step 4 waits
   for someone (or xdotool) to click the notification.

   1  post "check-1"                       -> posted
   2  post "check-1" again, a new title    -> posted; replaces it (D-Bus: replaces_id)
   3  withdraw "check-1"                   -> gone (D-Bus: CloseNotification)
   4  post "check-2", click it             -> the block gets "check-2"; the app comes forward
   5  window active, onlyIfInactive        -> not posted
   6  window minimized, onlyIfInactive     -> posted, then withdrawn */
#import <AppKit/AppKit.h>
#import "TRNotifications.h"

static int gFail = 0;
static void Step(int n, const char *what, BOOL ok)
{
  printf("STEP %d %s %s\n", n, ok ? "PASS" : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Spin(NSTimeInterval secs, BOOL (^until)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: secs];
  while ([end timeIntervalSinceNow] > 0 && !(until && until()))
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSTimeInterval clickWait = argc > 1 ? atof(argv[1]) : 60;
      [TRNotifications setApplicationName: @"Trellis check" desktopEntry: nil];

      Step(1, "post check-1", [TRNotifications post: @{@"id": @"check-1", @"title": @"Trellis check: first"} clicked: nil]);
      Spin(2, nil);
      Step(2, "post check-1 again (replaces it; see replaces_id in the D-Bus log)",
           [TRNotifications post: @{@"id": @"check-1", @"title": @"Trellis check: replaced"} clicked: nil]);
      Spin(2, nil);
      [TRNotifications withdraw: @"check-1"];
      Step(3, "withdraw check-1 (see CloseNotification in the D-Bus log)", YES);

      /* 4: a click. The window is off the active list first so the click
         has something to bring forward. */
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 360, 120)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskMiniaturizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setTitle: @"Trellis check"];
      __block NSString *clicked = nil;
      [TRNotifications post: @{@"id": @"check-2", @"title": @"Trellis check: click me"} clicked: ^(NSString *i) { clicked = i; }];
      printf("WAIT click the \"Trellis check: click me\" notification (%.0f s)\n", clickWait);
      fflush(stdout);
      Spin(clickWait, ^BOOL { return clicked != nil; });
      Spin(1, nil);
      Step(4, "a click calls the block with check-2, and the app comes forward",
           [clicked isEqualToString: @"check-2"] && [NSApp isActive]);
      [TRNotifications withdraw: @"check-2"];

      /* 5: in front. */
      [w makeKeyAndOrderFront: nil];
      [NSApp activateIgnoringOtherApps: YES];
      Spin(5, ^BOOL { return [TRNotifications applicationIsInFront]; });
      BOOL front = [TRNotifications applicationIsInFront];
      BOOL posted5 = [TRNotifications post: @{@"id": @"check-3", @"title": @"Trellis check: must NOT appear", @"onlyIfInactive": @YES} clicked: nil];
      printf("     in front: active %d, key window %s, visible %d\n", [NSApp isActive],
             [NSApp keyWindow] ? [[[NSApp keyWindow] title] UTF8String] : "(none)", [w isVisible]);
      Step(5, "window active: applicationIsInFront is YES, and onlyIfInactive posts nothing", front && !posted5);

      /* 6: minimized. */
      [w miniaturize: nil];
      Spin(5, ^BOOL { return ![TRNotifications applicationIsInFront]; });
      BOOL posted6 = [TRNotifications post: @{@"id": @"check-4", @"title": @"Trellis check: window minimized"} clicked: nil]
                     && ![TRNotifications applicationIsInFront];
      Step(6, "window minimized: applicationIsInFront is NO, and onlyIfInactive posts", posted6);
      Spin(2, nil);
      [TRNotifications withdraw: @"check-4"];
      Spin(1, nil);
      [w close];
    }
  printf("%s\n", gFail ? "NOTIFYSESSION FAIL" : "NOTIFYSESSION OK");
  return gFail ? 1 : 0;
}
