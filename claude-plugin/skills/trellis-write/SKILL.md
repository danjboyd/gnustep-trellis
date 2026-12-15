---
name: trellis-write
description: Write or change Trellis layouts (.trellis files, markup plus CSS that lay out native GNUstep and Cocoa views with Flexbox and Grid) so they look native and pass trellis-lint. Use whenever creating or editing a .trellis file, a Trellis component library, or Objective-C that loads Trellis (TRLoader, TRBoxView), and when reviewing a Trellis screen.
---

# Writing Trellis layouts

Trellis lays out real AppKit views (GNUstep and Cocoa) with CSS Flexbox
and Grid. A `.trellis` file is one root element (`<column>`, `<row>` or
`<box>`), its children, and one `<style>` block. If you know CSS you know
most of it; this skill is what differs, and what makes a screen look
native rather than like a web page.

Full guide: `reference/agents.md` (read sections 2 to 4 before your first
screen, section 5 for patterns). Roles and their props:
`reference/roles.md` (what each theme draws) and `reference/roles.trellis`
(the exact props, defaults and the fallback styles).

## Reach for roles first

A role is a native pattern each theme draws its own way (libadwaita on
GNOME, WinUI on Windows, AppKit on macOS). Use one whenever it fits,
instead of building the same thing from boxes and labels: it looks right
in every theme, and it gets keyboard focus, accessibility and dark mode
for free.

| You're building | Use |
|---|---|
| A list of items with title, subtitle, accessories | `<row-list>` of `<list-row title=… subtitle=…>` (`action=` makes the row clickable) |
| Settings | `<group heading=…>` of `<entry-row label=…>` and `<switch-row title=…>` |
| A sidebar | `<split kind="sidebar">` with `<nav-sidebar>` of `<nav-item>` |
| The window's top bar | `<window-header title=…>` with buttons and `<field kind="search">` |
| "Nothing here yet" | `<empty-state icon=… title=… text=…>` |
| A callout or a panel | `<card>` (`kind="warning"` and so on for a callout) |
| A status strip | `<banner kind=… text=…>` |
| A transient message | `<toast text=…>` |
| Confirm, rename, delete | `<dialog title=… text=…>` with buttons |
| OK / Cancel at the bottom | `<form-actions>` |
| Filter chips | `<button kind="pill">` |
| Headings and small text | `<label kind="title|subtitle|caption|dim">`, not font sizes |
| A people stack | `<avatar name=…>`, `<avatar-group>` |

Button kinds: `primary` (the default action, Return presses it),
`secondary`, `destructive`, `flat`, `pill`, `close`, `undo` (in a
toast). Don't colour buttons yourself.

## Rules that keep it native

- **Theme tokens, not literal values.** Spacing `var(--tr-space-s|m|l|xl)`,
  radii `var(--tr-radius|--tr-radius-l)`, colours `var(--tr-text)`,
  `var(--tr-muted)`, `var(--tr-surface)`, `var(--tr-border)`,
  `var(--tr-accent)`, `var(--tr-danger)`. Each theme sets them, and dark
  mode follows. A literal `#333` text colour is unreadable in dark mode.
- **Only boxes draw backgrounds and borders.** A background on a `<label>`
  draws nothing (lint: `leaf-box-style`). Wrap it in a `<row>`. Buttons
  and `<scroll>` draw their own.
- **Text that should wrap** is `<text>` or `<label wraps="yes">`; a plain
  `<label>` is one line and clips (lint: `clipped-text`).
- **Fields have no useful natural width.** Give a `<field>` `flex: 1`, a
  `width` or a `min-width` (lint: `narrow-field`).
- **Lists:** `items="A, B, C"` with commas; `A|B` is one item.
- **Responsive:** `container-type: inline-size` on the root, then
  `@container (max-width: 520px) { … }`. Check about 340, 520 and 900 wide.
- **Ids are outlets.** Every `id` must match a property of the owner class
  (`<!-- owner: MyController -->` and `MyController.h` next to the file),
  every `action=` a method. Mark decoration `no-outlet="yes"`.
- **Lengths need units** (`8px`, not `8`).
- **Not the browser:** no block or inline flow, floats or tables (use rows
  and columns); no `:hover` or other state pseudo-classes, attribute
  selectors, `+` or `~` (structural ones like `:first-child` and
  `:nth-child()` work); `position: absolute` is relative to the parent box,
  since boxes default to `position: relative`. See `reference/agents.md`
  sections 3 and 4.

## The loop

1. Write or edit the file. If this plugin's lint hook is active, it runs
   `trellis-lint` after every save and tells you what to fix. Fix every
   error before going on.
2. Look at it: run `/trellis:trellis-render <file>` (needs Trellis built;
   see the README), then read the PNGs, light and dark, at each width.
   Lint can't tell you that a card is centred when it should stretch.
3. If the app has a component library or a custom registry, lint with
   its schema: `trellis-lint Screen.trellis --schema Schema.json`.

## Data in examples and mockups

Use obviously fake data ("Example Sender", "DEMO-101", "example-host").
Never real names, addresses, tickets or messages: mockups travel further
than you expect.
