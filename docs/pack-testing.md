# Testing a role pack

One process for every theme's role pack (Adwaita, WinUITheme, Gumdrop,
NeXT, and any new one): the same standard screens, the same runner, the
same written review. Agreed with adwaita, winuitheme and fun-themes in
December 2026.

## The pack gallery

`Tests/Packs/gallery/` holds standard screens written only with roles and
layout, with made-up data and no theme styling. A pack that makes these
look right makes ordinary Trellis files look right. The list and each
screen's size are in `Tests/Packs/gallery/views.txt`, in contact-sheet
order.

| View | What it exercises |
|---|---|
| every-role | each role in each of its kinds, side by side: buttons (disabled too), the type ramp, tags, badges, avatars, view switcher, banners, cards with dim text on the tint, lists, groups, disclosures, an empty state |
| settings | a preferences page: groups with descriptions, switch, entry, choice, slider, check box and radio rows, rows and switch-rows with a leading icon (16px, or the pack's `--tr-row-icon-size`), help lines, a destructive action |
| sidebar-list-detail | the three-pane app at 480, 900 and 1280: nav items with icons and badges of each kind, selected and unread rows, foldable and folded lists, an inspector; both splits use `collapse-below="auto"` |
| form-dialog | validation (`invalid=`, `status-kind`), help and counts, tokens, a disabled primary, form actions with a hint, a destructive dialog, a toast with Undo |
| form-real | App Starter's New app window (`Tests/Markup/good/app-starter-form.trellis`): a real form, which caught a clipped focus ring the made-up views missed |
| chat | a transcript: avatars, an avatar group, short and long messages, a folded tool call, a composer |
| dashboard | banners of every kind with and without a title and buttons, stat cards, callout cards, tags, progress |
| states | empty, loading and error pages, and a compact empty state in a list |
| dense-list | a long list in a scroll that overflows its box, so the scroller shows |
| content-dialog | a `<dialog>` with a primary, a secondary and a close button, drawn as it opens over a dimmed backdrop (views.txt's `FILE#ID`, trellis-render `--dialog ID`): WinUI's ContentDialog, AdwAlertDialog, NSAlert |
| stress | long German compounds, wrapping check box and radio titles, right-to-left rows, a 4-digit badge, long button labels |

Add a screen when a pack bug got past all of these: send it to the
Trellis owner as a made-up fixture.

## The runner: `scripts/pack-check.sh`

```sh
scripts/pack-check.sh --theme Adwaita --theme-bundle ../adwaita/Adwaita.theme \
    --appearances "light dark" --out /tmp/pack-check/adwaita
```

It renders every view at each of its widths and each appearance with
`trellis-render`, under `scripts/run-headless.sh` (a private Xvfb display
and a private home, `~/.cache/trellis-pack-check/THEME`; the theme bundle
is copied into it). It writes:

- `png/VIEW-APPEARANCE-WIDTH.png` and `json/…` (frames, lint, and
  `rolePacks`: which pack drew each role);
- `summary.json`: one entry per render, with lint errors, the roles that
  fell through to the fallback pack, pack load errors and load errors;
- `index.html`: the contact sheet, one row per view in the same order for
  every theme, so two sheets compare tile for tile.

**Exit status:** 0 clean; 1 a lint error, a gallery screen that didn't
load, or a pack file that doesn't lint clean (the pack, `--pack` or the
bundle's `Resources/Trellis/roles.trellis`, goes through `trellis-lint`
first, into `log/pack-lint.log`: the loader drops a `<theme-tokens>` entry
it can't use with only a log line); 3 the theme's role pack didn't load (`trellis-render` exits 3 when
`+[TRRolePack packLoadError]` is set, so a broken pack can't pass on the
fallback); 2 a usage error or a render that crashed.

**Reported, not failed:**
- roles that fell through to the fallback pack. A partial pack is
  allowed; this keeps it a choice, not an accident. A role the pack
  leaves to the fallback on purpose is declared in the pack,
  `<components inherit-roles="avatar, avatar-group">` (or an
  `<inherit roles="..."/>` element, which Trellis 0.13.x rejects, so a
  pack for several versions uses the attribute), and listed apart,
  under `rolesInherited` (a name that isn't a role fails the load);
- an appearance the theme doesn't support: when every render in an
  appearance is identical to the first appearance's, the summary lists it
  under `appearancesNotSupported` and the sheet says so. It doesn't count
  as dark-mode parity.

**Options:** `--widths` overrides the widths in views.txt; `--views`
renders a subset; `--trellis DIR` uses another Trellis build (to check a
pack against an older tag); `--env-hook FILE` is sourced before each
render with the appearance as `$1`, for a theme that takes its settings
from somewhere other than `--appearance` (Adwaita: a GSettings keyfile
with `GSETTINGS_BACKEND=keyfile` and a private `XDG_CONFIG_HOME`, for the
colour scheme, accent, high contrast and text scale).

**macOS:** `scripts/pack-check.sh --theme Cocoa --appearances "light dark"`
renders with AppKit in the logged-in session: no Xvfb and no private
GNUstep home (there is nothing of GNUstep's to isolate), and the
appearance goes to `trellis-render --appearance`.

**Windows (MSYS2):** the runner is bash and runs in the hosted job's
`msys2` shell. `run-headless.sh` needs `TRELLIS_TEST_USER` set to the
user running it. Older gnustep-base takes the home folder from
`HOMEDRIVE`/`HOMEPATH`, not `GNUSTEP_HOME`; see docs/windows.md.

## The lint gate

The frame lint fails a render on `overlap`, `clipped-text`, `offscreen`,
`undersized`, `touch-target`, `narrow-field`, `split-pane-squeezed` and
`low-contrast` errors. An avatar group's overlap and a list row's title,
subtitle and meta ending in "…" are meant, and not reported.

## The written review

The lint can't judge beauty. Each pack's owner reviews its contact sheet
against its platform's guidelines (GNOME HIG, WinUI 3, the Aqua HIG, the
NeXTSTEP User Interface Guidelines) and writes down what they found:

- hierarchy: is the primary action and the most important text obvious?
- spacing rhythm: are gaps from the token scale, and consistent?
- alignment: do edges line up across rows, groups and panes?
- states: selected, unread, disabled, checked, error: each visible?
- dark parity, if the theme has a dark appearance;
- density at each width, and how the three-pane screen folds.

Keep the last approved contact sheet, and attach the before and after
sheets to each pack change.

## The Pack Gallery app

```sh
TrellisPreview --gallery Tests/Packs/gallery/views.txt --pack path/roles.trellis
```

Trellis Preview with a Gallery menu (each standard screen, Command+1 to 9:
Alt by default on GNUstep, or wherever your Command modifier is mapped)
and a Pack menu (the theme's own pack, a built-in pack such as NeXT, or a
pack file), beside its Theme, Light/Dark and Width menus and the live
reload of the pack file. It shows what the contact sheet can't: hover,
pressed and keyboard focus, Tab order (View > Focus Order), and folding
as you drag the window narrower.

## Not covered yet

- **Forced states in the contact sheet:** hover, pressed and keyboard
  focus show only in the Pack Gallery app; a render flag would put them
  on the sheet.
- **Native window parts:** `trellis-render` captures the content view,
  not the toolbar or title bar a header is placed into.
- **Scale and accent:** HiDPI (GSScaleFactor 2, Windows 125% and 150%),
  accent colours and high contrast come through `--env-hook` per theme
  for now.
- **Interaction:** Return, Escape and Space, a disabled primary not
  firing, row activation, dialog dismissal: the GUI tests cover the
  roles; a pack-level interaction pass is planned.
