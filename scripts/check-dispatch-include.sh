#!/bin/bash
# Every source that calls libdispatch includes <dispatch/dispatch.h> itself:
# gnustep-base 1.32 no longer pulls it in through Foundation, so a file
# that leans on that builds here and fails there (winuitheme, 0.14.1).
# Run with bash (make check does).
cd "$(dirname "$0")/.." || exit 2
status=0
for f in $(grep -rl --include='*.m' --include='*.h' 'dispatch_' Source Tools); do
  grep -q 'dispatch/dispatch.h' "$f" || { echo "FAIL dispatch-include: $f uses dispatch_ without #include <dispatch/dispatch.h>"; status=1; }
done
[ $status = 0 ] && echo "DISPATCHINCLUDE OK"
exit $status
