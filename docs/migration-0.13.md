# Moving from 0.12 to 0.13

0.13 adds roles (`<card>`, `<group>`, `<banner>`, `<list-row>`...) drawn
by the theme's role pack, app-defined elements (`TRElementRegistry`,
`<component>`), new controls (`<switch>`, wrapping checkboxes,
toggle buttons), zoom and pan gestures, and `data-*` values. Nothing was
removed or renamed: every public header from 0.12.1 is unchanged apart
from additions, and the installed header list only grows. For earlier
changes, see [migration-0.12.md](migration-0.12.md).

How this was checked, against v0.12.1:

- v0.12.1's own view tests (26), built against the 0.13 headers and
  libraries, all pass, as do its 204 engine cases and its isolation and
  resize checks.
- Its 28 screens (Examples, dogfood, Tests/Markup/good) lint clean
  under 0.13. Rendered by both versions at 480 and 900 points, every
  view's frame is the same in all 56 renders.
- Nine renders differ in paint, all from the two `border-radius` fixes
  below.

## What may look different

| Change | You'll see it if | Do this |
|---|---|---|
| `border-radius` with two to four values sets each corner (top-left clockwise), as CSS does. 0.12 rounded every corner at the first value. | a style says `border-radius: 8px 8px 0 0` and the screen relied on all four corners being round | nothing, if you meant what you wrote; else give one value |
| A radius larger than the box is scaled down as CSS scales it, so `999px` is a pill, not an ellipse | short boxes with a large radius | nothing |
| Roles are new element names: `window-header`, `nav-sidebar`, `nav-item`, `row-list`, `list-row`, `group`, `entry-row`, `tag`, `badge`, `view-switcher`, `view-item`, `banner`, `toast`, `empty-state`, `card`, `dialog`, `kbd`, `switch-row`, `page`, `form-actions`, `person`; `<switch>` is a new built-in | 0.12 refused unknown elements and had no app-defined ones, so no 0.12 screen uses these names. Only an app that adopted the 0.13 drafts' element registry or `<component>` and named one like a role is affected | nothing: the app's own element still wins. `trellis-lint --roles` warns that it shadows the role; rename it when convenient to get the theme's version |
| On GNUstep a `<scroll>` (`TRScrollBox`) no longer autoresizes its clip view and scrollers; `-tile` places them on every frame change | you added your own subviews to a `TRScrollBox` itself (not its content box) and relied on autoresizing | add them to `contentBox`, or set their frames yourself |
| A thin `<split>` divider grabs from 3pt either side on GNUstep, so a click that close to it moves the divider instead of reaching the pane | a pane has a control within 3pt of a thin divider | pad the pane, or use `divider="thick"` |

## Building

- gnustep-base 1.32 (MSYS2 from 2026-12-04) no longer pulls libdispatch
  in through Foundation. Trellis includes `<dispatch/dispatch.h>` itself
  from draft/0.13-integration 7474e18 on; older Trellis commits don't
  compile against base 1.32.
- `TRToggleButton.m`, `TRWrapButton.m` and the other new sources are in
  both makefiles. A build that lists Trellis's sources itself needs them
  too.

## New, with nothing to change

See CHANGELOG.md for each: roles and role packs
([design-roles.md](design-roles.md)), `kind=` on buttons and fields,
`wraps=` on `<checkbox>` and `<radio>`, `checked=` toggles and their
`KIND-checked` pack look (filter chips), `zoom-action=` / `pan-action=`
gestures and `data-*`, `box-shadow`, per-corner radii, `font-family`,
`-fittingSizeForWidth:` and `-sizeWindowToFitWidth:`, live palette changes,
and `(-tr-state: NAME)` conditions.
