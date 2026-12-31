#!/bin/bash
# The two makefiles build the same library sources, and all of them: a file
# added to GNUmakefile alone leaves the macOS library without it.
cd "$(dirname "$0")/.." || exit 1
list() { grep -o 'Source/[A-Za-z]*/[A-Za-z0-9+]*\.m' "$1" | sort -u; }
status=0
for pair in "GNUmakefile Makefile.macos" "Makefile.macos GNUmakefile"; do
  set -- $pair
  while read -r f; do
    [ -n "$f" ] && { echo "FAIL $f is in $1 and not in $2"; status=1; }
  done < <(comm -23 <(list "$1") <(list "$2"))
done
[ $status = 0 ] && echo "SOURCES OK ($(list GNUmakefile | wc -l) files)"
exit $status
