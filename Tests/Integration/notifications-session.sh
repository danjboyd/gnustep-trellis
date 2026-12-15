#!/usr/bin/env bash
# TRNotifications on a real desktop session (GNOME Shell, or any
# freedesktop notification daemon, with a window manager): builds
# notifications-session.m against this checkout, records the D-Bus
# traffic to org.freedesktop.Notifications, runs the six steps, and
# checks the log for the replace and the close.
#
#   source scripts/env.sh && make            # once
#   Tests/Integration/notifications-session.sh [click-wait-seconds]
#
# Run it on the session's display and bus (DISPLAY and
# DBUS_SESSION_BUS_ADDRESS set), not under run-headless.sh. Step 4 waits
# for a click on the "click me" notification (default 60 s).
set -u
cd "$(dirname "$0")/../.."
out=$(mktemp -d "${TMPDIR:-/tmp}/trnotify.XXXX")
cc=$(gnustep-config --variable=CC 2>/dev/null || echo clang)
$cc $(gnustep-config --objc-flags) -fobjc-arc -fblocks -ISource/View -ISource/Engine \
  Tests/Integration/notifications-session.m -o "$out/notifications-session" \
  -L./obj -lTrellis -lTrellisEngine $(gnustep-config --gui-libs) || { echo "build failed"; exit 2; }
dbus-monitor --session "interface='org.freedesktop.Notifications'" > "$out/dbus.log" 2>&1 &
mon=$!
sleep 0.5
LD_LIBRARY_PATH="$PWD/obj:${LD_LIBRARY_PATH:-}" "$out/notifications-session" "${1:-60}" | tee "$out/steps.log"
status=${PIPESTATUS[0]}
sleep 0.5
kill $mon 2>/dev/null
# The log: two Notify calls for check-1, the second replacing the first's
# id; a CloseNotification; ActionInvoked for the click; and no "must NOT
# appear" notification.
notifies=$(grep -c 'member=Notify$' "$out/dbus.log")
closes=$(grep -c 'member=CloseNotification' "$out/dbus.log")
invoked=$(grep -c 'member=ActionInvoked' "$out/dbus.log")
notshown=$(grep -c 'must NOT appear' "$out/dbus.log")
replaces=$(grep -A4 'member=Notify$' "$out/dbus.log" | grep -A0 -E '^ +uint32 [1-9]' | head -1)
echo "D-BUS Notify calls: $notifies (expect 4: check-1 twice, check-2, check-4)"
echo "D-BUS second check-1 replaces an id: ${replaces:-none} (expect a non-zero uint32)"
echo "D-BUS CloseNotification calls: $closes (expect 3)"
echo "D-BUS ActionInvoked signals: $invoked (expect at least 1)"
echo "D-BUS 'must NOT appear' notifications: $notshown (expect 0)"
[ "$notifies" -eq 4 ] && [ -n "$replaces" ] && [ "$closes" -ge 3 ] && [ "$invoked" -ge 1 ] && [ "$notshown" -eq 0 ] || status=1
echo "logs: $out"
[ $status -eq 0 ] && echo "NOTIFYSESSION CHECK OK" || echo "NOTIFYSESSION CHECK FAIL"
exit $status
