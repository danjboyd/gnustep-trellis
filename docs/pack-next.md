# The NeXT pack

A role pack built into Trellis that draws ordinary Trellis files as
NeXTSTEP 3.3 did: greys, bevels, square corners and Helvetica, under the
plain GNUstep theme. Its source is `Resources/Packs/NeXT/roles.trellis`;
`scripts/embed-packs.py` compiles it into libTrellis
(`Source/View/TRBuiltinPacks.m`).

## Turning it on

It's opt-in; the plain GNUstep theme's default look doesn't change.

- **A user**, for every Trellis app: `defaults write NSGlobalDomain
  TrellisRolePack NeXT`. It applies while the plain GNUstep theme is
  active, and is ignored under any other theme.
- **An app**, for itself:
  `[TRRolePack registerPack: [TRRolePack builtinPackNamed: @"NeXT"] forTheme: @"GNUstep"]`.
- **To look at it:** `trellis-render file.trellis -TrellisRolePack NeXT`, or
  `scripts/pack-check.sh --theme GNUstep --pack Resources/Packs/NeXT/roles.trellis --appearances light`.

## The look

NeXTSTEP drew with four greys, and so does the pack.

| Token | Value | Used for |
|---|---|---|
| `--tr-next-black` | #000000 | text, the dark edge of a bevel, emphasis (an error tag's 2px border) |
| `--tr-next-dark` | #555555 | the dark edge of a sunken bevel, separators in grey matrices |
| `--tr-next-grey` | #aaaaaa | the window, panels, cards, the selected cell |
| `--tr-next-light` | #ffffff | the lit edge of a bevel, text areas, list matrices, the selected browser cell |

- **Bevels:** 1px, lit from the top left. Raised (a card, a tag, a key,
  an avatar): white top and left, black bottom and right. Sunken (a group
  body, a list): the reverse.
- **Corners:** square everywhere (`--tr-radius*: 0`).
- **Type:** Helvetica (`--tr-font-family`: Nimbus Sans or TeX Gyre Heros
  where Helvetica isn't installed; Helvetica comes last because GNUstep
  answers for that name even when it only has a substitute).
- **Buttons:** square bevel buttons (`-tr-bezel: square`), the primary in
  bold. NeXTSTEP drew a return-arrow glyph on the default button; the
  bold title stands in for it.
- **Lists:** a white matrix, sunken, with light grey rules; the selected
  row light grey, as NeXTSTEP selected text and cells.
- **The sidebar:** a browser column: grey cells with dark rules, the
  selected one white and bold.
- **Emphasis without colour:** NeXTSTEP was monochrome on most machines.
  Accent is black with white text; warning, success and info are white
  panels; error adds a 2px black border. Nothing depends on hue, so the
  pack also reads on a greyscale display.
- **The header:** `header-items="native"`: icon buttons are native toolbar
  items with their caption under the icon.
- **No dark appearance:** NeXTSTEP had none. pack-check reports dark as
  not supported rather than pretending.

## Self-review against the gallery (2026-12-09)

All gallery views render with no lint errors and no role falling
through to the fallback (pack-check, light, 480/900/1280).

- **Hierarchy:** the bold primary, the black accent tag and the 2px error
  border carry emphasis without colour.
- **Spacing:** the token scale is the fallback's (2/4/8/12/20), which
  matches NeXTSTEP's dense 4pt rhythm; list rows are tighter (3px).
- **Alignment:** entry-row labels right-align in a shared column, as
  NeXTSTEP's forms did.
- **States:** selected rows and cells, unread (bold), disabled (the
  theme's grey title) and checked (pressed bevel) all show.
- **Known gaps:**
  - a textarea's placeholder and text use the system font, not Helvetica
    (a text view isn't a control);
  - the window's title bar is the window manager's, not NeXTSTEP's black
    bar;
  - scrollers are on the left because the plain GNUstep theme puts them
    there, which is also NeXT.
