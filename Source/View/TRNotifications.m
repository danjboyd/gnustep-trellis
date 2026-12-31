/* TRNotifications.m - desktop notifications and the app badge. */

#import "TRNotifications.h"
#import <AppKit/AppKit.h>
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

#if defined(GNUSTEP) && !defined(_WIN32)
#define TR_NOTIFICATIONS_DBUS 1   /* Linux: the session bus */
static NSString *gTRAppName, *gTRDesktopEntry;
#endif
static NSMutableDictionary<NSString *, NSNumber *> *gTRServerIds;   /* app id -> server id */
static NSMutableDictionary<NSString *, TRNotificationClicked> *gTRClicked;

/* For the test: runs a command (argv), returns its output; on Linux every
   bus call goes through it. nil: the real runner. */
typedef NSString *_Nullable (^TRCommandRunner)(NSArray<NSString *> *argv);
#ifdef TR_NOTIFICATIONS_DBUS
static TRCommandRunner gTRRunner;
void TRNotificationsSetCommandRunner(TRCommandRunner runner) { gTRRunner = [runner copy]; }
#else
void TRNotificationsSetCommandRunner(TRCommandRunner runner) { (void)runner; }
#endif

@interface TRNotifications (Internal)
+ (void)tr_handleMonitorLine:(NSString *)line;
@end

#ifdef TR_NOTIFICATIONS_DBUS
static NSString *TRRun(NSArray<NSString *> *argv)
{
  if (gTRRunner) return gTRRunner(argv);
  NSTask *t = [NSTask new];
  [t setLaunchPath: @"/usr/bin/env"];
  [t setArguments: argv];
  NSPipe *out = [NSPipe pipe];
  [t setStandardOutput: out];
  [t setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  @try { [t launch]; }
  @catch (NSException *x) { return nil; }
  NSData *d = [[out fileHandleForReading] readDataToEndOfFile];
  [t waitUntilExit];
  return [[NSString alloc] initWithData: d encoding: NSUTF8StringEncoding];
}

/* A string in GVariant text form: 'it\'s'. */
static NSString *TRGVariantString(NSString *s)
{
  NSMutableString *m = [NSMutableString stringWithString: s ?: @""];
  [m replaceOccurrencesOfString: @"\\" withString: @"\\\\" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"'" withString: @"\\'" options: 0 range: NSMakeRange(0, [m length])];
  return [NSString stringWithFormat: @"'%@'", m];
}

/* Clicks come back as ActionInvoked signals: one gdbus monitor, read on
   a background thread, lines handed to the main thread. */
static NSTask *gTRMonitor;
static void TRStartMonitor(void)
{
  if (gTRMonitor != nil || gTRRunner != nil) return;
  NSTask *t = [NSTask new];
  [t setLaunchPath: @"/usr/bin/env"];
  [t setArguments: @[ @"gdbus", @"monitor", @"--session", @"--dest", @"org.freedesktop.Notifications",
                      @"--object-path", @"/org/freedesktop/Notifications" ]];
  NSPipe *out = [NSPipe pipe];
  [t setStandardOutput: out];
  [t setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  @try { [t launch]; }
  @catch (NSException *x) { return; }
  gTRMonitor = t;
  NSFileHandle *fh = [out fileHandleForReading];
  [NSThread detachNewThreadWithBlock: ^{
    NSMutableData *buf = [NSMutableData data];
    for (;;)
      {
        @autoreleasepool
          {
            NSData *d = [fh availableData];
            if ([d length] == 0) break;
            [buf appendData: d];
            for (;;)
              {
                const char *bytes = [buf bytes];
                NSUInteger n = [buf length], i = 0;
                while (i < n && bytes[i] != '\n') i++;
                if (i >= n) break;
                NSString *line = [[NSString alloc] initWithBytes: bytes length: i encoding: NSUTF8StringEncoding];
                [buf replaceBytesInRange: NSMakeRange(0, i + 1) withBytes: NULL length: 0];
                if (line)
                  dispatch_async(dispatch_get_main_queue(), ^{ [TRNotifications tr_handleMonitorLine: line]; });
              }
          }
      }
  }];
}
#endif

@implementation TRNotifications

+ (void)setApplicationName:(NSString *)name desktopEntry:(NSString *)desktopEntry
{
#ifdef TR_NOTIFICATIONS_DBUS
  gTRAppName = [name copy];
  gTRDesktopEntry = [desktopEntry copy];
#else
  (void)name; (void)desktopEntry;
#endif
}

+ (BOOL)applicationIsInFront
{
  if (![NSApp isActive]) return NO;
  NSWindow *k = [NSApp keyWindow];
  if (k != nil && [k isVisible] && ![k isMiniaturized]) return YES;
  /* Active but no key window: a window manager that doesn't give input
     focus to a window the app maps itself (openbox, until it's clicked;
     aimanager-next's run) leaves GNUstep without one while the app is in
     front. A visible, unminimized document window of the active app is
     in front too (not a panel, the app icon or a menu). */
  for (NSWindow *w in [NSApp windows])
    if ([w isVisible] && ![w isMiniaturized] && ![w isKindOfClass: [NSPanel class]] && [w canBecomeKeyWindow])
      return YES;
  return NO;
}

+ (BOOL)post:(NSDictionary *)n clicked:(TRNotificationClicked)clicked
{
  NSString *ident = n[@"id"];
  if ([ident length] == 0) return NO;
  if ([n[@"onlyIfInactive"] boolValue] && [self applicationIsInFront]) return NO;
#if defined(GNUSTEP) && defined(_WIN32)
  /* Before the block is kept: nothing here could call it. */
  (void)clicked;
  static BOOL said;
  if (!said) { said = YES; NSLog(@"Trellis: desktop notifications aren't available on this platform yet"); }
  return NO;
#else
  if (gTRServerIds == nil) { gTRServerIds = [NSMutableDictionary dictionary]; gTRClicked = [NSMutableDictionary dictionary]; }
  if (clicked) gTRClicked[ident] = [clicked copy]; else [gTRClicked removeObjectForKey: ident];
#ifdef TR_NOTIFICATIONS_DBUS
  TRStartMonitor();
  NSString *app = gTRAppName ?: [[NSProcessInfo processInfo] processName];
  NSString *hints = gTRDesktopEntry ? [NSString stringWithFormat: @"{'desktop-entry': <%@>}", TRGVariantString(gTRDesktopEntry)] : @"@a{sv} {}";
  NSArray *argv = @[ @"gdbus", @"call", @"--session", @"--dest", @"org.freedesktop.Notifications",
                     @"--object-path", @"/org/freedesktop/Notifications",
                     @"--method", @"org.freedesktop.Notifications.Notify",
                     TRGVariantString(app), [NSString stringWithFormat: @"uint32 %u", [gTRServerIds[ident] unsignedIntValue]],
                     @"''", TRGVariantString(n[@"title"]), TRGVariantString(n[@"body"]),
                     @"['default', 'Open']", hints, @"int32 -1" ];
  NSString *outText = TRRun(argv);
  /* (uint32 7,): the number after the type, not the 32 in it. */
  NSRange u = [outText ?: @"" rangeOfString: @"uint32 "];
  long long sid = 0;
  if (u.location != NSNotFound
      && [[NSScanner scannerWithString: [outText substringFromIndex: NSMaxRange(u)]] scanLongLong: &sid] && sid > 0)
    gTRServerIds[ident] = @(sid);
#else
  NSUserNotification *un = [NSUserNotification new];
  un.identifier = ident;
  un.title = n[@"title"] ?: @"";
  un.informativeText = n[@"body"];
  [[NSUserNotificationCenter defaultUserNotificationCenter] deliverNotification: un];
#endif
  return YES;
#endif
}

+ (void)withdraw:(NSString *)ident
{
  if (ident == nil) return;
  [gTRClicked removeObjectForKey: ident];
#ifdef TR_NOTIFICATIONS_DBUS
  NSNumber *sid = gTRServerIds[ident];
  if (sid == nil) return;
  [gTRServerIds removeObjectForKey: ident];
  TRRun(@[ @"gdbus", @"call", @"--session", @"--dest", @"org.freedesktop.Notifications",
           @"--object-path", @"/org/freedesktop/Notifications",
           @"--method", @"org.freedesktop.Notifications.CloseNotification",
           [NSString stringWithFormat: @"uint32 %u", [sid unsignedIntValue]] ]);
#elif !defined(GNUSTEP)
  NSUserNotificationCenter *c = [NSUserNotificationCenter defaultUserNotificationCenter];
  for (NSUserNotification *un in [c deliveredNotifications])
    if ([un.identifier isEqualToString: ident]) [c removeDeliveredNotification: un];
#endif
}

+ (void)setBadgeCount:(NSInteger)count
{
#ifdef TR_NOTIFICATIONS_DBUS
  NSString *entry = gTRDesktopEntry ?: [[NSProcessInfo processInfo] processName];
  NSString *uri = [NSString stringWithFormat: @"application://%@.desktop", entry];
  TRRun(@[ @"gdbus", @"emit", @"--session", @"--object-path", @"/com/canonical/unity/launcherentry/trellis",
           @"--signal", @"com.canonical.Unity.LauncherEntry.Update", TRGVariantString(uri),
           [NSString stringWithFormat: @"{'count': <int64 %ld>, 'count-visible': <%@>}", (long)MAX(0, count),
                                      count > 0 ? @"true" : @"false"] ]);
#elif !defined(GNUSTEP)
  [[NSApp dockTile] setBadgeLabel: count > 0 ? [NSString stringWithFormat: @"%ld", (long)count] : nil];
#endif
}

/* A monitor line: ActionInvoked (uint32 7, 'default') clicks; a closed
   one forgets its id. */
+ (void)tr_handleMonitorLine:(NSString *)line
{
  BOOL invoked = [line rangeOfString: @".ActionInvoked"].location != NSNotFound;
  BOOL closed = [line rangeOfString: @".NotificationClosed"].location != NSNotFound;
  if (!invoked && !closed) return;
  NSRange u = [line rangeOfString: @"uint32 "];
  if (u.location == NSNotFound) return;
  long long sid = 0;
  NSScanner *sc = [NSScanner scannerWithString: [line substringFromIndex: NSMaxRange(u)]];
  if (![sc scanLongLong: &sid]) return;
  NSString *ident = nil;
  for (NSString *k in gTRServerIds) if ([gTRServerIds[k] longLongValue] == sid) { ident = k; break; }
  if (ident == nil) return;
  if (closed && !invoked) { [gTRServerIds removeObjectForKey: ident]; return; }
  TRNotificationClicked block = gTRClicked[ident];
  [NSApp activateIgnoringOtherApps: YES];
  NSWindow *w = [NSApp keyWindow] ?: [NSApp mainWindow] ?: [[NSApp windows] firstObject];
  [w makeKeyAndOrderFront: nil];
  if (block) block(ident);
}

@end
