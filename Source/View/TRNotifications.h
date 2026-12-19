/* TRNotifications.h - desktop notifications and the app icon's badge
   (since 0.14).

     [TRNotifications setApplicationName: @"Example" desktopEntry: @"example-app"];
     [TRNotifications post: @{@"id": @"ask-123", @"title": @"Pax asks",
                              @"body": @"Merge the reader?"}
                   clicked: ^(NSString *ident) { ... }];
     [TRNotifications withdraw: @"ask-123"];
     [TRNotifications setBadgeCount: 3];     // 0 hides it

   Posting an id again replaces that notification. A click brings the
   app forward and calls the block with the id (on the main thread).

   Linux: org.freedesktop.Notifications on the session bus (the
   desktop-entry hint groups them under the app, as GNOME does), and the
   badge as Unity's LauncherEntry signal (Dash to Dock, Ubuntu Dock), for
   application://<desktopEntry>.desktop; through glib's gdbus tool.
   macOS: NSUserNotification and the dock tile's badge. Windows: not yet
   (a log line once).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef void (^TRNotificationClicked)(NSString *identifier);

@interface TRNotifications : NSObject
+ (void)setApplicationName:(NSString *)name desktopEntry:(nullable NSString *)desktopEntry;
/* id (required), title, body; @"onlyIfInactive": @YES skips it while the
   app is in front. YES if it was posted. */
+ (BOOL)post:(NSDictionary<NSString *, id> *)notification clicked:(nullable TRNotificationClicked)clicked;
+ (void)withdraw:(NSString *)identifier;
+ (void)setBadgeCount:(NSInteger)count;
/* Whether the app is in front (an app notifies the user only when it isn't):
   active, with a visible key window, or with a visible unminimized
   document window when the window manager left none key (openbox, until
   a window is clicked). A notification posted with
   @"onlyIfInactive": @YES is skipped while this is YES, and -post:
   then returns NO. */
+ (BOOL)applicationIsInFront;
@end

NS_ASSUME_NONNULL_END
