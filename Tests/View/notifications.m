/* TRNotifications (headless): on Linux every call is a gdbus command,
   captured here, with no bus: Notify with the app name, title and body
   quoted (an apostrophe escaped), the desktop-entry hint; posting an id
   again replaces it (the server's id); a click (ActionInvoked) calls the
   block with the app's id; withdraw closes it; the badge is Unity's
   LauncherEntry Update, hidden at 0. Prints NOTIFICATIONS OK. */
#import <AppKit/AppKit.h>
#import "TRNotifications.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

typedef NSString *_Nullable (^TRCommandRunner)(NSArray<NSString *> *argv);
extern void TRNotificationsSetCommandRunner(TRCommandRunner runner);
@interface TRNotifications (Internal)
+ (void)tr_handleMonitorLine:(NSString *)line;
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#if defined(GNUSTEP) && !defined(_WIN32)
      NSMutableArray *calls = [NSMutableArray array];
      TRNotificationsSetCommandRunner(^NSString *(NSArray *argv) {
        [calls addObject: argv];
        return [argv containsObject: @"org.freedesktop.Notifications.Notify"] ? @"(uint32 7,)\n" : @"()\n";
      });
      [TRNotifications setApplicationName: @"Example App" desktopEntry: @"example-app"];
      __block NSString *clicked = nil;
      (void)[TRNotifications post: @{@"id": @"ask-123", @"title": @"Pax's ask", @"body": @"Merge the reader?"}
                    clicked: ^(NSString *ident) { clicked = ident; }];
      NSArray *n1 = [calls lastObject];
      Expect("post: a Notify call with the app name, replaces 0, the title quoted (apostrophe escaped), the body",
             [n1 containsObject: @"org.freedesktop.Notifications.Notify"] && [n1 containsObject: @"'Example App'"]
             && [n1 containsObject: @"uint32 0"] && [n1 containsObject: @"'Pax\\'s ask'"] && [n1 containsObject: @"'Merge the reader?'"]);
      Expect("...and the desktop-entry hint, so the desktop groups them under the app",
             [n1 containsObject: @"{'desktop-entry': <'example-app'>}"]);
      (void)[TRNotifications post: @{@"id": @"ask-123", @"title": @"Pax asks again", @"body": @"Still?"} clicked: ^(NSString *i) { clicked = i; }];
      Expect("posting the same id again replaces it (the server's id)", [[calls lastObject] containsObject: @"uint32 7"]);
      [TRNotifications tr_handleMonitorLine: @"/org/freedesktop/Notifications: org.freedesktop.Notifications.ActionInvoked (uint32 7, 'default')"];
      Expect("a click calls the block with the app's id", [clicked isEqualToString: @"ask-123"]);
      [TRNotifications withdraw: @"ask-123"];
      NSArray *w1 = [calls lastObject];
      Expect("withdraw closes the server's notification", [w1 containsObject: @"org.freedesktop.Notifications.CloseNotification"]
             && [w1 containsObject: @"uint32 7"]);
      [TRNotifications setBadgeCount: 3];
      NSArray *b1 = [calls lastObject];
      Expect("the badge: Unity's LauncherEntry Update for application://example-app.desktop, count 3, visible",
             [b1 containsObject: @"com.canonical.Unity.LauncherEntry.Update"] && [b1 containsObject: @"'application://example-app.desktop'"]
             && [b1 containsObject: @"{'count': <int64 3>, 'count-visible': <true>}"]);
      [TRNotifications setBadgeCount: 0];
      Expect("...and 0 hides it", [[calls lastObject] containsObject: @"{'count': <int64 0>, 'count-visible': <false>}"]);
      NSUInteger before = [calls count];
      BOOL front = [TRNotifications applicationIsInFront];
      BOOL posted = [TRNotifications post: @{@"id": @"ask-9", @"title": @"Quiet", @"onlyIfInactive": @YES} clicked: nil];
      Expect("onlyIfInactive: posted when the app isn't in front (headless: no key window), skipped when it is",
             !front && posted && [calls count] == before + 1);
      TRNotificationsSetCommandRunner(nil);
#else
      Expect("Linux only (the bus calls)", YES);
#endif
    }
  printf("%s\n", gFail ? "NOTIFICATIONS FAIL" : "NOTIFICATIONS OK");
  return gFail ? 1 : 0;
}
