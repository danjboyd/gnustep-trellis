/* TRSwitch.h - what <switch> creates (since 0.13; roles,
   docs/design-roles.md).

   <switch id="needsServer" state="yes" action="toggleServer:"/>
   <switch-row title="Web server" subtitle="An API or a webhook">
     <switch id="needsServer"/>
   </switch-row>

   An on/off setting: NSSwitch, which the theme draws (Adwaita's GtkSwitch,
   WinUI's ToggleSwitch, macOS's switch). Trellis measures it at the size
   the active role pack gives (<kind element="switch" name="default">
   -tr-size: 48 26</kind>), else 40x22. bind= follows a boolean.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRViewMeasure.h"

NS_ASSUME_NONNULL_BEGIN

@interface TRSwitch : NSSwitch <TRSizeForWidth>
@property (nonatomic, getter=isOn) BOOL on;
/* Called whenever the state changes (a click, -toggle, a binding, code). */
@property (nonatomic, copy, nullable) void (^tr_stateDidChange)(TRSwitch *sw);
/* Flips it and sends its action, as a click does (a switch-row's click). */
- (void)toggle;
@end

NS_ASSUME_NONNULL_END
