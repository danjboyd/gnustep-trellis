# Design: `<table>`, a sortable, multi-select table

Status (2026-12-15): phases 1 (TRVirtualBox item keys) and 2 (`<table>`:
columns, widths, sorting, single selection, the keyboard) are built;
`Tests/View/virtual-keys.m`, `Tests/View/table.m`. For the new AIManager
app's list view of projects (deployment's projects-table mockup; Dan
#10389, #12283). Differences from the proposal below: columns are
`<table-column>` (a `<column>` is a box), cells bind with `bind=` as
`<virtual>` templates do (not `{name}`), and a selected row is the
accent fill with its text colour until phase 4's pack kinds.

## Why

The list view of All projects is a table: about 53 projects, columns
(name, kind, owner, status, last activity, needs-you count), sorting by
any column, several rows selected for bulk actions (archive, share,
move to an area), and keyboard use throughout. Today an app would build
that from a `<virtual>` list and its own header row, selection, sort and
key handling: exactly the hand-built substitute Dan's rule (#10418)
rules out.

## What the app writes

```xml
<table id="projects" items="projects" key="id" selection="multiple"
       sort="activity" sort-direction="descending" action="openProject:"
       selection-action="selectionChanged:">
  <column id="name" title="Project" width="flex" sort-key="name">
    <template> <row class="cell"><avatar name="{owner}" size="20"/><label>{name}</label></row> </template>
  </column>
  <column id="kind" title="Kind" width="110" sort-key="kind">
    <template> <tag kind="{kindTone}">{kind}</tag> </template>
  </column>
  <column id="needs" title="Needs you" width="90" align="end" sort-key="needsCount">
    <template> <badge count="{needsCount}"/> </template>
  </column>
  <column id="activity" title="Last activity" width="140" sort-key="activityDate">
    <template> <label class="muted">{activityText}</label> </template>
  </column>
</table>
```

- **`items=`**: a key path in the data context (an array of
  dictionaries or objects), as `<virtual>` and `<popover items=>` take.
  **`key=`**: the property naming each item, so selection, focus and
  scroll position follow items across reloads and sorts (not indexes:
  `<virtual>` has no item keys yet, and a table needs them).
- **`<column>`**: `title`, `width` (points, or `flex` for the remaining
  width; more than one flex column shares it), `min-width`, `align`
  (start, center, end), `sort-key` (the item property it sorts by; no
  sort-key, not sortable), and one `<template>`: a cell, laid out by
  Trellis with the item's properties as props, like a component.
- **Sorting** is Trellis's: a click on a sortable header sorts by it
  (again: reverses), the header shows the arrow, and `sort-action=` is
  sent so the app can persist it. `sort=` and `sort-direction=` set the
  start. An app that sorts on the hub instead sets `sorts="app"`, and
  Trellis only shows the arrow and sends the action.
- **Selection**: `selection="none|single|multiple"`. Multiple follows
  each platform: click selects one, Ctrl+click (Command on macOS)
  toggles, Shift+click extends, Ctrl+A selects all, and Space toggles
  the focused row. `selectedKeys` (KVO-observable) holds the keys, with
  `selection-action=` sent on change. A double click or Return on a row
  sends `action=` with the row's key as the sender's `tr_actionArgument`.
- **Bulk actions** stay the app's: a `<banner>` or `<window-header>`
  buttons bound to `selectedKeys.@count`. No toolbar of its own.

## How it's built

**On Trellis's own virtualization, not NSTableView.** libs-gui has a
view-based NSTableView (NSTableRowView, NSTableCellView), but its row,
header and selection drawing is the theme's code, out of reach of role
packs, and cells that are Trellis layouts would need their own sizing
bridge. `<virtual>` already windows rows, measures them and keeps focus
on visible items (design-virtualization.md), at 0.25 ms per step for
100,000 items, so the table reuses it and packs style every part.
(Checking the view-based NSTableView under each theme stays worth doing
before phase 2; if it proves solid, the header and keyboard work below
carry over.)

- **TRTableView** (`<table>`): a column of a header row (TRBoxView) and
  a TRVirtualBox of rows. Each row is a TRBoxView of cells, the column
  widths shared: worked out once per width change from the columns'
  points, flex shares and min-widths, and applied to the header and
  every realized row. Columns resize by dragging a header's edge (a
  `TRSplitView`-style handle); `autosave=` keeps widths and the sort.
- **Item keys in TRVirtualBox**: `-keyForItemAtIndex:` (planned in the
  virtualization design, not built). Selection, the focused row and the
  scroll anchor are stored by key, so a reload or a sort keeps them.
- **Rows are roles**: a `table-row` role (selected, focused, hovered
  states) and `table-header-cell` (sortable, sorted ascending or
  descending), so each theme pack draws them. In the fallback pack,
  rows have hairline separators and the accent fill when selected.
- **Accessibility**: the table reports as a table (rows, columns,
  header cells) through the existing a11y layer; a row's label is its
  cells' text joined, unless `a11y-label=` on the column template says
  otherwise.

## Per theme

| | Adwaita | WinUI | macOS | Fallback |
|---|---|---|---|---|
| Rows | GtkColumnView: flat rows, rounded selection, separators | ListView/DataGrid: row hover, selection with accent bar | NSTableView look: alternating rows off, inset selection | hairlines, accent fill |
| Header | flat, bold, the sort arrow after the title | DataGrid column header, sort glyph | table header view look | a bordered row |
| Density | 40px rows | 40px | 24px (Mac's regular table) | from `--tr-control-height` |

Each is the pack's `table-row` and `table-header-cell` kinds and a
`--tr-table-row-height` token; no theme code is needed for a first
version.

## Keyboard

Up and Down move the focus row (Shift extends the selection; Ctrl moves
focus without selecting), Home and End go to the ends, Page Up and Page
Down by a screen, Return opens, Space toggles the focused row's
selection (multiple) or selects it (single), Ctrl+A selects all, Escape
clears the selection, and Tab leaves the table to the next control (a
table is one Tab stop; focus inside it is the focus row, as in GTK and
WinUI). Controls inside a cell (a button) are reached with the arrow
keys' cell mode only if a later version adds it; not in the first.

## Testing

- `Tests/View/table.m`: column widths (points, flex, min), sorting by
  click and back, `sorts="app"`, every selection gesture and key, keys
  surviving a reload and a sort, `action=` on double click and Return,
  the header's arrow, autosave.
- Benchmark: 10,000 rows, sorting and a full reload, against the
  `<virtual>` numbers.
- The pack gallery gets a table page in every theme.

## Phases

1. **TRVirtualBox item keys** (small, also useful to `<virtual>` users).
2. **`<table>` with columns, flex widths, sorting and single selection**,
   the fallback pack's look; table.m.
3. **Multiple selection, the keyboard and column resize with autosave.** Done (0.13.4).
4. **Pack kinds** for Adwaita, WinUI and macOS (with their owners), the
   gallery page, the benchmark.

Phases 2 and 3 are what the All projects list view needs; 4 makes it
look native in each theme.

## Decided (deployment, 2026-12-15)

- **Trellis sorts by default;** `sorts="app"` for paged lists the hub
  orders (History, Activity). In both modes the header shows the sort the
  user picked (the arrow on that column, its direction), so they look the
  same.
- **No grouping in v1.** The approved list view (#12283) is flat (sorted
  by ⚑ then name, with an Area column); grouping is a later phase, with
  room left for `<virtual>`'s group templates as section rows.
- **Phases 1–3** are the list view; phase 4 (the native look per theme)
  follows when adwaita and winuitheme have time.
