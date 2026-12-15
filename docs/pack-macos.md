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
  bezel. The primary in a dialog or `<form-actions>` has Return as its
  key equivalent, so AppKit makes it the window's default button, in the
  user's accent colour. A window has one default button: a primary
  elsewhere is a plain push button.
- **A search field is AppKit's `NSSearchField`** (`field kind="search"`
  on Cocoa): rounded, the magnifier, a clear button. It sends its action
  on Return, as a text field does.
- **A view switcher** keeps its own width and is centred
  (`<kind element="view-switcher" name="default">`), as AppKit sizes a
  segmented control.
- **Dialog buttons in Apple's order:** a destructive alternative (Don't
  Save) far left, then the others, Cancel next to the default, the
  default far right (`dialog-order`).
- **Header items** are native toolbar items (`header-items="native"`).
- **Colours** are the fallback's, which on Cocoa are AppKit's dynamic
  system colours (`windowBackgroundColor`, `controlAccentColor`,
  `separatorColor` and the rest), so Light, Dark, Increase Contrast and
  the accent setting follow the system.
- **Step 2: the sidebar, grouped rows and lists** are the pack's own
  (the fallback's templates, the pack's look):
  - `nav-sidebar`, `nav-item`: a source list. 28 pt rows inset 10 pt
    from the edges, 6 pt corners; the selection a neutral fill
    (`--tr-pressed-fill`, AppKit's unemphasized source-list selection),
    the title keeping the text colour; icons in the accent; no hover
    highlight.
  - `group`, `entry-row`, `switch-row`: System Settings' inset groups.
    A 10 pt rounded box a shade off the window (`-tr-subtle-fill`, the
    text colour at 4%, so it darkens in Light and lightens in Dark), no
    outline, rows split by hairlines, the control at the trailing edge.
  - `row-list`, `list-row`: an inset list. Rows rounded inside the box
    (5 pt in), no hairlines; the selection in the accent, its text white.
  - `banner`: an info bar across the content (as in Mail and Safari):
    a faint fill and a hairline under it. Warning and error tint it with
    the system orange or red (`-tr-warning-tint`, `-tr-error-tint`), the
    text staying in the text colour, so it reads, and AppKit's buttons on
    it draw, in Light and Dark. (The fallback's fixed cream warning fill
    left Dark's white-titled buttons unreadable.)
  - `card`, `tag`, `badge`: quiet. A card is a rounded fill with no
    outline (warning and error tinted, info and success outlined in their
    colour); a tag a faint capsule (success outlined in green); a badge a
    grey capsule with secondary text.
  - `empty-state`: as SwiftUI's ContentUnavailableView: a 40 pt icon in
    secondary text, a bold title, the description in secondary text,
    centred and kept to 360 pt.
  - `toast`: macOS has no toasts, so it's a transient HUD: a rounded
    panel in the content colour with a hairline and the window shadow,
    centred at the bottom (`toast-placement="bottom"`), its text in the
    text colour (the fallback's inverted fill reads as GNOME's).
  - `button kind="pill"`: a scope-bar button (Finder's search bar):
    AppKit's recessed bezel (`-tr-bezel: recessed`), a toggle whose on
    state AppKit draws; `pill-checked` is empty, so nothing is painted
    over it.
  - `dialog`: an alert as macOS 11 and later draw one (NSAlert): 260 pt
    wide, the app icon (64 pt) centred at the top, the message in bold
    and the informative text small, centred; two buttons share the
    width side by side, three or more are stacked full width with the
    default on top (`flex-wrap: wrap-reverse`). Content (a field) spans
    the width.
- **To check on the Mac:** an invalid `entry-row`'s red label on a
  group's fill (systemRed on the window colour is already about 3:1).

## The next Mac slot (checklist)

Pinned to the agent branch at the commit that carries this list (the
view-test fixes for the 31b8a30 run). Headless steps run before the
slot; only the runs need the screen.

1. **Before the slot (headless, -j2, own checkout):** check out the pinned
   commit; `make -f Makefile.macos -j2 gui`; compile every view test
   without running it (the `check-view` compile loop).
2. **Block A, view tests (about 1 minute):** every test passes. The three
   that failed at 31b8a30 now check the fallback with
   `TrellisRolePack=none` (volatile, no defaults file) and the macOS pack
   explicitly:
   - header: the secondary is a native item (`item:Find`) between the
     same flexible spaces; the primary is AppKit's button (plain cell);
   - roles: a primary under the macOS pack is a plain cell;
   - dialog: the confirm puts Delete before Cancel; Cancel takes no
     action.
3. **Block B, pack gallery (light and dark, 44 renders):** every case
   exits 0; compare against trellis-conformance's dd4633b baseline (the
   fallback on Cocoa) as below.

What the 31b8a30 gallery showed against dd4633b (the macOS pack's step 1
changes only buttons; every component role still comes from the
fallback):

| Seen | Against the HIG | Next |
|---|---|---|
| `field kind="search"` is a plain text field | A search field is `NSSearchField`: rounded, a magnifier, a clear button | Done: an `NSSearchField` on Cocoa (and on GNUstep since 0.13.4, drawn by its theme). Check its look in the next gallery |
| The view switcher stretches across the window | A segmented control fits its segments and is centred (or sits in the toolbar) | Done: its own width, centred. Check in the next gallery |
| A primary outside a dialog or form actions draws as a plain button ("Nudge", "Relaunch", "Retry") | One default button per window; other actions plain | Matches the HIG; step 1 above now says so |
| "Delete" (destructive) is a plain button | No red push buttons; destructive alternatives sit far left in alerts | Leave plain; the dialog order covers it |
| Cards, tags, badges, banners, lists: pixel-equal to the fallback | See the table below | The component-role review below |

## Next: the review against the HIG

The acceptance fixture is the shared pack gallery
(`scripts/pack-check.sh --theme Cocoa`), in Light and Dark, at the Mac's
display scale. Each role is checked against the HIG and against what
AppKit apps (Finder, Mail, System Settings) do:

| Role | What the HIG and AppKit apps do | Likely change |
|---|---|---|
| `nav-sidebar`, `nav-item` | A source list on the sidebar material; rounded selection inset from the edges; 13pt rows, section headings in secondary text | Done (step 2): inset rounded selection, 28 pt rows, accent icons. Still open: the sidebar material (an `NSVisualEffectView`: AppKit code) |
| `group`, `entry-row`, `switch-row` | System Settings: a rounded inset box (about 10pt corners) on a slightly darker window, rows split by inset separators, the control at the trailing edge | Done (step 2): grouped box, trailing control. Still open: separators inset from the leading edge (`-tr-separators` has no inset) |
| `row-list`, `list-row` | Inset rows, rounded selection in the accent (unemphasized grey when the list isn't key) | Done (step 2): rounded inset selection in the accent, no hairlines. Still open: grey when the list isn't key |
| `dialog` | An alert (macOS 11+): narrow, the app icon centred on top, bold message, small informative text, buttons sharing the width (stacked when three) | Done: NSAlert's layout. Check on the Mac |
| `banner`, `toast` | No toasts on macOS; an inline banner in the content, or a notification | Done: banner (an info bar, tinted for warning and error); toast as a HUD at the bottom |
| `button kind="pill"` | A capsule or recessed button | Done: recessed (a scope-bar button). Check its look on the Mac |
| `card`, `empty-state`, `tag`, `badge` | Quiet fills, secondary text, no heavy borders | Done: card, tag, badge (step 2); empty-state as ContentUnavailableView |

Changes that need AppKit code (a sidebar material view, a recessed or
capsule bezel) go on the agent branch, and reach integration only after
trellis-conformance's macOS run passes.
