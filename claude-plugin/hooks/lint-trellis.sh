#!/bin/bash
# PostToolUse hook: after a Write or Edit of a .trellis file, run
# trellis-lint on it. Errors go back to Claude as a block decision (the
# edit stands; Claude is told to fix it); warnings as context. Silent for
# other files, and when trellis-lint can't be found (the skill still
# applies without it).
#
# Finding trellis-lint, first that works:
#   $TRELLIS_LINT                         the binary itself
#   trellis-lint on PATH
#   $TRELLIS_PREFIX/current/Tools         an install from scripts/trellis-update.sh
#   $TRELLIS_CHECKOUT/obj                 a built checkout (sources its scripts/env.sh)
set -u
input="$(cat)"
file="$(printf '%s' "$input" | python3 -Ic 'import json,sys
try: print(json.load(sys.stdin).get("tool_input", {}).get("file_path", ""))
except Exception: print("")')"
case "$file" in *.trellis) ;; *) exit 0 ;; esac
[ -f "$file" ] || exit 0

lint=""
if [ -n "${TRELLIS_LINT:-}" ] && [ -x "$TRELLIS_LINT" ]; then lint="$TRELLIS_LINT"
elif command -v trellis-lint >/dev/null 2>&1; then lint="$(command -v trellis-lint)"
elif [ -n "${TRELLIS_PREFIX:-}" ] && [ -x "$TRELLIS_PREFIX/current/Tools/trellis-lint" ]; then
  lint="$TRELLIS_PREFIX/current/Tools/trellis-lint"
  export LD_LIBRARY_PATH="$TRELLIS_PREFIX/current/Library/Libraries${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
elif [ -n "${TRELLIS_CHECKOUT:-}" ] && [ -x "$TRELLIS_CHECKOUT/obj/trellis-lint" ]; then
  lint="$TRELLIS_CHECKOUT/obj/trellis-lint"
  # shellcheck disable=SC1091
  . "$TRELLIS_CHECKOUT/scripts/env.sh" >/dev/null 2>&1 || true
  export LD_LIBRARY_PATH="$TRELLIS_CHECKOUT/obj${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
fi
[ -n "$lint" ] || exit 0

# An owner header next to the file (<!-- owner: Class --> and Class.h)
# lets lint check outlets and actions too.
args=("$file")
owner="$(sed -n 's/.*owner: *\([A-Za-z0-9_]*\).*/\1/p' "$file" | head -1)"
[ -n "$owner" ] && [ -f "$(dirname "$file")/$owner.h" ] && args+=(--owner "$(dirname "$file")/$owner.h")

out="$(timeout 25 "$lint" "${args[@]}" 2>&1)"
rc=$?
[ -n "$out" ] || exit 0
printf '%s' "$out" | python3 -Ic '
import json, sys
out = sys.stdin.read().strip()
rc = int(sys.argv[1])
lines = out.splitlines()
summary = lines[-1] if lines else ""
if len(out) > 6000: out = out[:6000] + "\n... (more findings; run trellis-lint on the file)"
if rc == 1 or " error[" in out or " error [" in out:
    print(json.dumps({"decision": "block",
                      "reason": "trellis-lint found errors in the .trellis file you just edited. Fix them before going on:\n" + out}))
elif "0 warning(s)" not in summary:
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PostToolUse",
                      "additionalContext": "trellis-lint warnings for the .trellis file you just edited:\n" + out}}))
' "$rc"
exit 0
