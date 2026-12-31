#!/bin/sh
# make check: VERSION, GNUmakefile's VERSION line and the newest CHANGELOG
# heading must name the same version, so a release is never built with the
# previous one's library name (v0.14.2 shipped as libTrellis.so.0.14.1).
cd "$(dirname "$0")/.." || exit 1
v=$(tr -d ' \n' < VERSION)
m=$(sed -n 's/^VERSION = //p' GNUmakefile | head -1)
# The newest heading: "## 0.14.3 (date)" must equal VERSION; on a development
# line "## Unreleased (0.21)" must be VERSION's major.minor (0.21.0).
c=$(sed -n -e 's/^## \([0-9][0-9.]*\) .*/\1/p' -e 's/^## Unreleased (\([0-9][0-9.]*\)).*/\1.0/p' CHANGELOG.md | head -1)
if [ "$v" = "$m" ] && [ "$v" = "$c" ]; then echo "VERSION OK ($v)"; exit 0; fi
echo "VERSION FAIL: VERSION=$v GNUmakefile=$m CHANGELOG=$c"; exit 1
