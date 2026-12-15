# Trellis plugin for Claude Code

Helps Claude write [Trellis](https://github.com/danjboyd/gnustep-trellis)
layouts: `.trellis` files, markup plus CSS that lay out native GNUstep and
Cocoa views with Flexbox and Grid.

- **trellis-write** (a skill Claude uses on its own when it works on a
  `.trellis` file): the roles to reach for (`list-row`, `group`,
  `entry-row`, `card`, `dialog`, ...), theme tokens, what differs from
  the browser, and the write–lint–look loop. It carries the full agent
  guide and the roles reference, generated from this repo.
- **A lint hook:** after Claude writes or edits a `.trellis` file, it
  runs `trellis-lint` on it. Errors go back to Claude to fix in the same
  turn; warnings as context.
- **/trellis:trellis-render** `<file>`: renders the file headless, light
  and dark at 340, 520 and 900 wide, and has Claude look at the PNGs.

## Install

```
/plugin marketplace add danjboyd/gnustep-trellis
/plugin install trellis@trellis
```

## Trellis tools (for the hook and rendering)

The skill works on its own. The lint hook and rendering need Trellis
built on the machine; without it the hook stays silent. Tell the plugin
where Trellis is with one of:

- `TRELLIS_CHECKOUT`: a built checkout (`. scripts/env.sh && make`; see
  docs/building.md). Rendering uses its `scripts/run-headless.sh`, so on
  Linux you also need Xvfb.
- `TRELLIS_PREFIX`: an install made by `scripts/trellis-update.sh`.
- `TRELLIS_LINT`, or `trellis-lint` on `PATH`: lint only.

Rendering is Linux (GNUstep) first; on macOS the render skill runs
`build/trellis-render` directly.

## For Trellis maintainers

The reference files under `skills/trellis-write/reference/` are generated
from `docs/agents.md`, `docs/design-roles.md` and
`trellis-lint --print-roles`. After changing those, run
`scripts/build-claude-plugin.sh`; `scripts/build-claude-plugin.sh --check`
fails while they're out of date.
