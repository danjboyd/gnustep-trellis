---
name: trellis-render
description: Render a .trellis file headless (light and dark, several widths) with trellis-render and lint it, then look at the PNGs. Use after writing or changing a Trellis layout, to see it instead of guessing.
argument-hint: "<path/to/Screen.trellis> [--widths 340,520,900] [--theme Adwaita]"
allowed-tools: Bash, Read
---

# Render a Trellis layout

Render `$ARGUMENTS` and look at the result.

1. Find Trellis: `$TRELLIS_CHECKOUT` (a built checkout of
   https://github.com/danjboyd/gnustep-trellis) or `$TRELLIS_PREFIX` (an
   install from its `scripts/trellis-update.sh`). If neither is set, say
   so and stop: rendering needs Trellis built (Linux: the GNUstep
   toolchain and Xvfb; see the plugin README).
2. Render into a new empty directory, never over an earlier run:

   ```sh
   out="$(mktemp -d)"
   cd "$TRELLIS_CHECKOUT" && . scripts/env.sh
   skills/trellis-mockup/render.sh <file> "$out" --no-preview
   ```

   It runs trellis-lint, then trellis-render in light and dark at 340,
   520 and 900 wide (`--widths`, `--height`, `--theme` change that) through
   `scripts/run-headless.sh`, which gives each run a private display and a
   throwaway GNUstep home. Never run the Trellis GUI tools outside it.
   On macOS, run `build/trellis-render <file> --widths 340,520,900 --png
   "$out/s.png" --json "$out/s.json" --lint` instead.
   If render.sh says the theme isn't installed, it lists where it looked:
   copy an existing `Adwaita.theme` into the first folder (a private
   GNUstep home, never the user's own `~/GNUstep`), or pass `--theme` with
   one that is installed. Don't install themes into the toolchain.
3. Read every PNG it lists with the Read tool, light and dark. Say what
   you see: anything clipped, overlapping, crowded, centred when it
   should stretch, or unreadable in dark mode. The `.json` next to each
   PNG holds every view's frame if you need numbers.
4. Fix the file and render again until lint is clean and the pictures
   look right. Report the output directory.
