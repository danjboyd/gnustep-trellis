# The macOS pack

A role pack built into Trellis that draws Trellis roles the way AppKit
and Apple's Human Interface Guidelines expect on macOS. Its source is
`Resources/Packs/macOS/roles.trellis`; `scripts/embed-packs.py` compiles
it into libTrellis (`Source/View/TRBuiltinPacks.m`).

It's also the reference for theme packs on other platforms: a pack that
mostly hands roles back to the native toolkit, rather than painting them.

## When it's used

- **On Cocoa,** without asking: the active theme there is "Aqua", and
  `+[TRRolePack builtinPackNameForTheme:]` names "macOS" for it. It comes
  after a pack the app registered for "Aqua", before the fallback.
- **To turn it off** (for comparison, or an app that wants the plain
  fallback): `defaults write NSGlobalDomain TrellisRolePack none`, or
  `-TrellisRolePack none` on the command line.
- **To look at it:** `scripts/pack-check.sh --theme Cocoa --appearances "light dark"`
  on a Mac.

## Step 1 (since 0.14)

- **AppKit draws the push buttons.** The default, secondary, primary,
  destructive and undo kinds are empty, so no box is painted over the
  bezel. A primary has Return as its key equivalent, so AppKit makes it
  the window's default button, in the user's accent colour.
- **Dialog buttons in Apple's order:** a destructive alternative (Don't
  Save) far left, then the others, Cancel next to the default, the
  default far right (`dialog-order`).
- **Header items** are native toolbar items (`header-items="native"`).
- **Colours** are the fallback's, which on Cocoa are AppKit's dynamic
  system colours (`windowBackgroundColor`, `controlAccentColor`,
  `separatorColor` and the rest), so Light, Dark, Increase Contrast and
  the accent setting follow the system.
- **The component roles** are left to the fallback on purpose
  (`<inherit>`), until the macOS gallery renders have been reviewed.

## Next: the review against the HIG

The acceptance fixture is the shared pack gallery
(`scripts/pack-check.sh --theme Cocoa`), in Light and Dark, at the Mac's
display scale. Each role is checked against the HIG and against what
AppKit apps (Finder, Mail, System Settings) do:

| Role | What the HIG and AppKit apps do | Likely change |
|---|---|---|
| `nav-sidebar`, `nav-item` | A source list on the sidebar material; rounded selection inset from the edges; 13pt rows, section headings in secondary text | Transparent sidebar background (the material shows), inset rounded selection |
| `group`, `entry-row`, `switch-row` | System Settings: a rounded inset box (about 10pt corners) on a slightly darker window, rows split by inset separators, the control at the trailing edge | Grouped box, inset separators, trailing switch |
| `row-list`, `list-row` | Inset rows, rounded selection in the accent (unemphasized grey when the list isn't key) | Rounded selection, no hard row borders |
| `dialog` | A sheet: the icon on the left (alerts), bold message, small informative text, buttons at the bottom right | Alert layout per the HIG |
| `banner`, `toast` | No toasts on macOS; an inline banner in the content, or a notification | Banner at the top of the content; toast placement reviewed |
| `button kind="pill"` | A capsule or recessed button | Recessed or capsule bezel |
| `card`, `empty-state`, `tag`, `badge` | Quiet fills, secondary text, no heavy borders | Lighter borders, quaternary fills |

Changes that need AppKit code (a sidebar material view, a recessed or
capsule bezel) go on the agent branch, and reach integration only after
trellis-conformance's macOS run passes.
