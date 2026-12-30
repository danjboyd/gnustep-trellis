# Trellis: what it is for, and what it won't do

A short page for anyone planning a change to Trellis, whether it's an app
agent, a theme agent or a person. It's the first thing to read before
proposing a change. The long design history is in `docs/design*.md`, and
the full reference is in `docs/agents.md` and `docs/api.md`.

## What Trellis is for

Trellis lets a GNUstep or Cocoa app describe its windows as plain text:
CSS layout (flexbox, grid and container queries), markup, and roles.
A plain Trellis file, written without knowing which theme will run it,
looks right and native in every supported theme, in light and dark, left
to right and right to left, and at every scale.

The work is split:
- **The app** says what things are and how they're arranged: rows,
  columns, splits, sizes, the order of content, and roles and kinds such
  as `<button kind="primary">` or `<banner kind="info">`.
- **The active theme's pack** decides what roles look like and where
  conventions put them: colours, radii, spacing, the order of dialog
  buttons, where a toast goes.
- **Trellis** lays it out, draws what the pack describes, and checks it:
  `trellis-render` (PNG and JSON frames), `trellis-lint`, and the pack
  gallery.

It's written to be used by coding agents. Layout is predictable from the
text alone, and every screen can be rendered and checked headless.

## Rules it won't break

1. **No app and no theme by name.** Trellis code never names, detects or
   favours one app or one theme. A pack is found by the running theme's
   name (registered by the app, in the theme's bundle, or built in), and
   that lookup is the only place a theme name is used. Fallback colours
   may follow a platform's published guidelines, but there are no
   branches on which theme is running.
2. **A plain file needs nothing extra.** A file without the newest
   attributes keeps working and keeps its look. A new feature is opt-in,
   and an app that doesn't use it sees no change.
3. **The look belongs to the pack.** If one theme looks wrong, the fix
   goes in that theme's pack. If packs can't express something, Trellis
   adds a way for every pack to express it (a token, a kind, a part, a
   state, a pack attribute), and each pack decides how it looks. The
   fallback pack draws from the `--tr-*` tokens only.
4. **CSS means CSS.** Properties keep their CSS names and semantics. An
   unknown CSS property is an error, never ignored, and a new attribute
   gets a lint rule for its misuse. Where Trellis
   differs from a browser, `docs/agents.md` says so.
5. **One source for GNUstep and macOS.** The views use AppKit only;
   anything GNUstep-only sits behind `#ifdef GNUSTEP` with a Cocoa path.
   macOS-deprecated names stay out of new code. It builds with clang,
   libobjc2 and ARC; GCC is not supported.
6. **The app stays in charge of its data and its views.** Trellis reports
   what the user did (actions, gestures, bindings) and lays out what the
   app gave it. It doesn't move, delete or reorder the app's content by
   itself, and it doesn't take the keyboard away from a field the user is
   typing in.
7. **Cheap per view.** A box costs only its ivars: no new per-view
   associated objects (with libobjc2, each one adds a hidden class of
   about 6.7 KB per view). There are no child windows for things that
   must follow a window, such as marks, popovers and overlays, because
   GNUstep doesn't move them with their parent. Use views inside the
   window.
8. **Accessible and international by default.** Controls have names
   (`a11y-label`, `label-for`). Nothing rests on colour alone. Every
   mouse action has a keyboard or menu way too. Left and right mirror in
   right-to-left layouts unless the attribute says it means the screen's
   sides. Frames hold at 1x, 1.25x, 1.5x and 2x.
9. **Public repository.** Examples, tests and fixtures use made-up data
   only.

## What belongs somewhere else

| If the change is… | it goes in… |
|---|---|
| how one theme draws a role, its colours, spacing or button order | that theme's pack (in the theme's repo; Trellis keeps the NeXT, macOS and fallback packs) |
| how a standard control draws (NSButton, NSScroller, NSTabView…) | the theme itself (GSTheme) |
| a bug in AppKit behaviour on GNUstep | libs-gui or libs-back upstream, through the upstream policy. A Trellis workaround is allowed only when it's small, marked, and harmless on fixed versions |
| one app's behaviour, data or wording | the app |
| a layout or control need that other apps could have | Trellis: propose it to the owner first |

## Before you propose a change

Answer these in your plan:
- Would it make sense to an app or theme that has never heard of yours?
- Does it name, detect or favour one app or one theme?
- Does a plain file still work with nothing added?
- Does it fix the cause, or hide it for your case?
- Which new names (attributes, states, parts, tokens, classes) does it add,
  and do they read well beside the existing ones?

## How a change gets in

The owner is **gnustep-cssbox**. The process is "Changing shared code":
- Agree the plan first.
- Start from the latest release.
- Send one change per PR, with a test that fails without it.
- Run `make && make check && make check-gui`, also on libs-base 1.31.1.
- If the change affects the look, test it in every supported theme (`scripts/pack-check.sh`), light and dark.

The owner merges and releases after its own checks and the checks of the apps that use Trellis pass. Any hold Daniel has set still applies.
