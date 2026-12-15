#!/bin/bash
# build-claude-plugin.sh: regenerate claude-plugin's reference files from
# this checkout, so the plugin's skill says what this Trellis does.
#   scripts/build-claude-plugin.sh          write them
#   scripts/build-claude-plugin.sh --check  exit 1 if they're out of date
# Needs obj/trellis-lint (make) for the roles source.
set -euo pipefail
repo="$(cd "$(dirname "$0")/.." && pwd)"
ref="$repo/claude-plugin/skills/trellis-write/reference"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

cp "$repo/docs/agents.md" "$tmp/agents.md"
# The roles table: from "## The roles" up to the next heading.
{
  echo "<!-- Generated from docs/design-roles.md by scripts/build-claude-plugin.sh. -->"
  awk '/^## The roles/{on=1} on && /^###? / && !/^## The roles/{exit} on' "$repo/docs/design-roles.md"
} > "$tmp/roles.md"
lint="$repo/obj/trellis-lint"
[ -x "$lint" ] || { echo "build-claude-plugin.sh: build Trellis first (make): no $lint" >&2; exit 2; }
( set +u; . "$repo/scripts/env.sh" >/dev/null 2>&1
  LD_LIBRARY_PATH="$repo/obj${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$lint" --print-roles ) > "$tmp/roles.trellis"
[ -s "$tmp/roles.trellis" ] || { echo "build-claude-plugin.sh: trellis-lint --print-roles printed nothing" >&2; exit 1; }

if [ "${1:-}" = --check ]; then
  status=0
  for f in agents.md roles.md roles.trellis; do
    cmp -s "$tmp/$f" "$ref/$f" || { echo "claude-plugin: $f is out of date (run scripts/build-claude-plugin.sh)"; status=1; }
  done
  exit $status
fi
mkdir -p "$ref"
cp "$tmp/agents.md" "$tmp/roles.md" "$tmp/roles.trellis" "$ref/"
echo "claude-plugin: wrote $(ls "$ref" | tr '\n' ' ')"
