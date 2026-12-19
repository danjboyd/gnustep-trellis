# Moving from 0.13 to 0.14

0.14 adds a pan-and-zoom `<canvas>` (`TRCanvasView`), view transitions
(`TRTransition`), `<table>`, `<preview>`, in-place editable labels,
desktop notifications, slider marks, more roles (`status-bar` among
them), interaction states and `hover-popover=`, `@theme` blocks and
theme-drawn surfaces and focus rings. Nothing was removed or renamed:
every public header from 0.13.3 is unchanged apart from additions, and
the installed header list only grows. For earlier changes, see
[migration-0.13.md](migration-0.13.md).

How this was checked, against v0.13.3:

- The public headers: no declaration was removed. `TRTextArea`'s
  superclass is now `TRTextView`, itself an `NSTextView`, so code that
  treats a text area as an `NSTextView` is unaffected.
- v0.13.3's own tests, built from its own headers and run against the
  0.14 libraries: `make check` and `make check-gui` give 53 OK markers
  and six failing tests, each from a change listed below, none from a
  break:
  - ICONS and ROLES count the icon names (22) and the fallback pack's
    roles exactly; 0.14 adds icons and roles.
  - ROLES and HEADER expect a primary button to be the fallback's styled
    cell under a theme with no role pack; it's the theme's own button now.
  - TELEMETRY moves focus to a field the window now starts on, so no
    focus change is reported.
  - SELECTORMATCH expects `.b:hover { … }` to be refused; 0.14 accepts
    `:hover` and `:active` at the end of a selector.

## What may look or act different

| Change | You'll see it if | Do this |
|---|---|---|
| CSS `color` on a box reaches the labels and icons inside it (docs/design.md always said so; it wasn't done). Fields and buttons keep the control's colour; a label's own `color` wins | a box has a `color` and its labels relied on the default text colour | nothing, if you meant it; else move the `color` to the elements that should take it |
| On GNUstep, the click that activates the app acts (as on GNOME and Windows): a button takes the first mouse | an app expected a click in an inactive window only to raise it | nothing |
| On GNUstep, a window that becomes key starts at its first editable text field or text view, not its first key view (when the app sets no `initialFirstResponder`) | a screen relied on the first button being focused at launch | set `initialFirstResponder` |
| On GNUstep, `<field kind="search">` is an `NSSearchField`, as on Cocoa | code cast the field's view to a plain `NSTextField` subclass of its own | treat it as `NSSearchField` (still an `NSTextField`) |
| Under a theme with no role pack (Gumdrop, GNUstep's default), `kind="primary"` and `kind="destructive"` buttons are the theme's own buttons | a screen counted on the fallback's flat accent fill there | nothing; style them in a pack or the document if you want the fill |
| A `<scroll>` with auto height and a `max-height` is as tall as its content, clamped, as in CSS | a chat box or similar sized itself from `max-height` | nothing; give it a `height` to keep it fixed |
| A shown `<dialog>` resizes about its centre when its content lays out at a new size | a dialog's content changed size while shown | nothing |
| `<split divider="pane">` draws a grip in the middle on GNUstep; the fallback pack starts a sidebar pane at 220px and an inspector at 300px | screenshots of split views | nothing |
| The fallback pack's empty state shows a 48pt muted icon (compact stays 24pt); a list row's title ends in "…" when narrow | screenshots under Gumdrop or the default theme | nothing |
| `-tr-error` is the theme's error red: libadwaita's on GNUstep without a theme pair, a 4.5:1 red on Cocoa | text set in `-tr-error` | nothing |
| A rule ending in `:hover` or `:active` is accepted (a state condition); 0.13 refused the stylesheet | a document kept such a rule for a newer Trellis and expected 0.13's error | nothing |
| `trellis-render` parses the file again once the theme is up | a render compared with one from 0.13 under a theme with a role pack | nothing: it now matches what an app shows |
| `trellis-lint` no longer reports an editable field's long value as `clipped-text`, and prints an `info [theme-block]` note for each `@theme` block (not counted as a warning) | a CI step that counted lint lines | count `error` and `warning` lines only |

## Building

- New sources: `TRCanvasView.m`, `TRTransition.m`, `TRTableView.m`,
  `TRPreview.m`, `TREditableLabel.m`, `TRNotifications.m`,
  `TRSlider.m` and `TRBuiltinPacks.m` (generated from
  `Resources/Packs/*/roles.trellis` by `scripts/embed-packs.py`). A
  build that lists Trellis's sources itself needs them too.
- Desktop notifications on Linux run glib's `gdbus` tool (Debian's
  `libglib2.0-bin`). Without it nothing is shown, and
  `+[TRNotifications post:clicked:]` still returns YES, so install it
  where notifications matter.

## New, with nothing to change

See CHANGELOG.md for each, and the "Since 0.14" table in
[api.md](api.md): the canvas, transitions, `<table>`, `<preview>`,
`editable="in-place"`, notifications and the badge, slider marks,
`status-bar` and the other new roles, interaction states,
`hover-popover=`, `@theme` blocks, `-tr-theme-style` on boxes and
labels, theme-drawn focus rings, `TRToolbar` and `TRToolbarItem`, and
the built-in NeXT and macOS packs.
