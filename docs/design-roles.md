# Design: roles (one markup file, native under every theme)

Status: proposed for 0.13 (2026-12-03), from Mail AI's spec and its
WinUI boards. Nothing here is built yet. The open questions are at the
end.

## Why

Trellis lays a window out quickly, but making it look native takes most
of the time. An app that wants a GNOME header bar, a boxed list, a pill
button or a toast has to build each one from padding, radii, borders and
colours tuned by eye. The result never quite matches what the theme
draws for its own controls, and it looks wrong under any other theme.
Some conventions are also written into the markup, and they differ by
platform: which side the primary action goes on, the dialog button
order, where search lives.

A **role** says what something is. The active theme's **pack** decides
what it looks like and where it goes. App markup keeps the layout (rows,
columns, splits, sizes, the order of content) and gives up the look.

```xml
<window-header title="Quarterly plan" subtitle="Saved 11:21">
  <button kind="primary" action="send:" key="Ctrl+Return">Send</button>
  <button kind="secondary" icon="mail-attachment" action="attach:">Attach…</button>
  <field kind="search" placeholder="Search"/>
</window-header>

<row-list heading="Needs me" count="{needsMe.count}" items="needsMe" template="thread"/>

<banner kind="info" text="A new build is ready">
  <button kind="primary" action="relaunch:">Relaunch</button>
</banner>
<toast id="undoToast" text="Moved to FYI"><button kind="undo" action="undoMove:">Undo</button></toast>
```

The same file gives an Adwaita window under the Adwaita theme, a WinUI
window under WinUITheme, and a Mac window on macOS.

## Spelling

- **`kind=`, not `role=`.** `role=` is the accessibility attribute
  (`group`, `none`) and stays that way.
- **Existing elements gain kinds; no parallel elements.**
  - `<button kind="primary|secondary|destructive|close|undo">`
  - `<field kind="search">`
  - `<tokens>` inside an `<entry-row>`
  - `<split kind="sidebar|inspector">`
  A button without `kind=` is an ordinary button, as now.
- **New elements are reserved built-ins, without a prefix:**
  window-header, nav-sidebar, nav-item, row-list, list-row, group,
  entry-row, tag, badge, view-switcher, view-item, banner, toast,
  empty-state, card and dialog. An app can't register these names.
- **Theme-specific props are prefixed `gnome-`, `winui-` or `mac-`.**
  Each pack reads its own and ignores the rest. The schema lists them, so
  lint catches a typo, and the shared vocabulary isn't cut down to what
  every platform has.

## The roles

Props are typed: string, boolean, number, enum or key path, as for
registered elements. Every role also takes the common attributes (id,
class, style, bind=, hidden, a11y-label, tabindex). The pack columns say
what each theme draws. "Fallback" is the pack Trellis ships for the
plain GNUstep theme and for any theme without a pack of its own.

| Role | Props | Adwaita | WinUITheme | macOS (Aqua) | Fallback |
|---|---|---|---|---|---|
| window-header | title, subtitle; children: buttons, `field kind=search`, view-switcher | header bar: title and subtitle centred, primary at the end, search in the bar | title bar text and a CommandBar below it, primary first | unified toolbar with the title and subtitle in the titlebar, primary at the trailing end | a top row: title on the left, buttons on the right |
| button kind | kind, confirm, icon, key | suggested (accent pill), flat, destructive (red), header close | AccentButton, Button or AppBarButton, plain with a confirm flyout | default button (Return), bordered, destructive role | accent, plain, red text |
| field kind=search | placeholder | search entry | AutoSuggestBox | NSSearchField | search field |
| nav-sidebar, nav-item | title, icon, badge, selected, action | sidebar rows with a count pill | NavigationView pane, InfoBadge | source-list sidebar | a column of rows |
| row-list, list-row | heading, count, items, template; title, subtitle, meta, unread, icon; children as accessories | boxed list, AdwActionRow | ListView; a card per row at wide widths | inset rows with separators | rows with separators |
| group | heading, description | AdwPreferencesGroup | a settings group with a header | a grouped form section | a titled column |
| entry-row | label; one field, tokens or textarea child | AdwEntryRow | TextBox with a header | a labelled row | a label and the field in a row |
| tag | kind=neutral, accent, warning, success or error | small tinted pill | rounded label in the accent or system colour | rounded label | rounded label |
| badge | count | pill at the row's end | InfoBadge | count capsule | rounded count |
| view-switcher, view-item | selected; title, icon | AdwViewSwitcher | SelectorBar | segmented control | segmented control |
| banner | kind, text; buttons | AdwBanner | InfoBar (severity from kind) | a tinted bar under the toolbar | a tinted row |
| toast | text, timeout; a `button kind=undo` | AdwToast at the bottom centre | InfoBar in a corner | a small panel at the top centre | a bottom row |
| empty-state | icon, title, text; buttons | AdwStatusPage | a centred icon, title and text | the same, with Mac metrics | the same |
| card | (children) | `.card` | Card (layer fill, stroke, radius) | a rounded box with a material-like fill | a rounded box |
| dialog | title, text; buttons | AdwAlertDialog: cancel left of the default, default at the end | ContentDialog: primary first, Close last | NSAlert order: default at the right | a sheet |
| split kind | kind=sidebar or inspector | AdwNavigationSplitView or OverlaySplitView; collapses when narrow | NavigationView pane; folds to a rail of icons | NSSplitView sidebar and inspector | TRSplitView, as now |

### Decisions taken with Mail

- **Destructive buttons.** A pack never adds a confirmation by itself.
  `confirm="Delete 3 messages?"` is an optional prop that every pack
  honours:
  - WinUI with a confirm flyout;
  - Adwaita with an alert dialog;
  - macOS with an alert;
  - the fallback with a sheet.

  Without confirm=, GNOME draws red and WinUI a plain button. Roles lint
  warns about a destructive button with neither confirm= nor an undo
  path.
- **Toasts.** The pack owns the overlay host at window level. The app
  writes `<toast>` anywhere, and the pack lifts it into a per-window
  overlay. The app shows it through its outlet (`-show`, then it hides
  after `timeout`). No overlay box is needed in app markup.
- **Command-bar icons.** Not required. A pack falls back to text when
  there's no icon. Roles lint warns about a secondary button inside
  window-header without icon=, citing WinUI. A primary button keeps its
  label everywhere.

### Order and placement

- **Inside window-header and dialog, the pack orders buttons by kind.**
  Markup order means nothing there, and apps must not depend on it.
- **Everywhere else, markup order is layout order,** as now.
- **Tab order** follows the placed order. Parity checks compare Tab
  order across themes with a role-aware map.

## How it works

### Packs

A pack is three things, keyed by theme name:

1. **A components library:** `roles.trellis`, components-as-data, one
   `<component>` per role. It uses only plain elements and the theme's
   `--tr-*` tokens.
2. **Factories,** where a component can't draw the role. A WinUI
   InfoBadge or an Adwaita header-bar title needs a real view, so a pack
   may register a factory for a role instead.
3. **Placement hooks** for the roles that live outside the box: header,
   toast host and dialog. See "Window-time placement" below.

Trellis owns the schema of each role: its props, kinds and children. A
pack implements roles. It can't change their props, so a document stays
portable.

**Lookup:** for theme name T, Trellis tries these in order:
1. a pack the app registered for T;
2. `Resources/Trellis/roles.trellis` in the active theme's bundle;
3. Trellis's built-in pack for T (Aqua);
4. the fallback.

A role missing from one pack falls through to the next. A theme can
ship a partial pack, and every role always renders.

**Theme name:** `[[GSTheme theme] name]` on GNUstep (an empty name is
"GNUstep"), and "Aqua" on Cocoa.

**API sketch:**

```objc
@interface TRRolePack : NSObject
+ (instancetype)packWithComponentsFile:(NSString *)path error:(NSError **)e;
- (void)setFactory:(TRElementFactory)f forRole:(NSString *)role;
- (void)setPlacement:(id<TRRolePlacement>)p;   // header, toast host, dialog
@end
+[TRRolePack registerPack:forTheme:]          // app-registered (step 1)
+[TRRolePack activeThemeName]
```

### Expansion

Role elements expand at load time, like components. That has three
consequences:

- `<row-list items=… template=…>` keeps the binding and virtual list
  machinery it already has.
- Swap in place works unchanged.
- A theme switch at run time (`GSThemeDidActivateNotification`) reloads
  the open documents through the same path as hot reload.

### Window-time placement

A loaded box has no window, so window-header, toast and dialog can't be
placed at load time.

- **When it happens:** the loader records them on the root box. When the
  root moves to a window (`viewDidMoveToWindow`), the pack's placement
  object takes them:
  - **Header:** an NSToolbar with view items on GNUstep, which the
    Adwaita theme draws as a header bar, plus the window's title and
    subtitle. A unified toolbar plus titlebar on Cocoa. On WinUITheme, a
    command-bar row inserted above the content.
  - **Toast host:** an overlay box above the content.
  - **Dialog:** an object the outlet gets. `-beginForWindow:completion:`
    shows it as a sheet or a modal, per the pack.
- **Swap:** `replaceBox:` hands the placed items over by id. The toolbar
  is rebuilt only if the header's buttons changed, and focus in a header
  field survives.
- **Leaving a window:** the placement is removed when the root leaves
  the window or is released. A window holds at most one header. A second
  one is a load error.

### Per-theme styles

```css
@theme WinUITheme { .compose-body { padding: 12px } }
```

This is parsed like a container query and evaluated against the active
theme name. It's meant to be rare. Lint counts the blocks, and in roles
mode it reports each one as an info finding.

### Roles lint (`trellis-lint --roles`)

This builds on `--tokens-only`.
- **Errors:** on role elements, and on buttons with kind=, colours,
  backgrounds, borders, radii, padding and fonts. Layout properties are
  allowed: flex, gap, width, min and max sizes, order, margin and
  display.
- **Warnings:** a destructive button without confirm= or an undo; a
  secondary header button without icon=; a header or dialog that
  depends on button order (such as order: on a placed button).
- **Info:** each `@theme` block; each `gnome-`, `winui-` or `mac-` prop
  that the current pack ignores.

`TRInspectOptions` gains `roles` for in-app checks, the same way it has
`tokensOnly`.

### Checking

- **Rendering:** `trellis-render --theme <name>` renders the same file
  in each theme.
- **Parity:** `compare.py --theme-map Adwaita=WinUITheme` checks that the
  view trees and Tab order are the same, with role-aware placement.
- **Conformance:** every role gets a case in Tests/Markup, in the
  fallback and Aqua packs here and in each theme's pack in its own repo.
- **macOS:** through trellis-conformance as usual.

## Order

1. This document, checked against Mail's WinUI boards.
2. Theme name; role schemas; the fallback pack for the in-flow roles:
   tag, badge, card, group, empty-state, banner, entry-row, row-list
   and list-row, nav-sidebar, view-switcher. `kind=` on button and
   field. Conformance cases.
3. Roles lint mode.
4. Window-time placement: window-header, toast host and dialog, in the
   fallback and Aqua packs.
5. `@theme`.
6. The Adwaita pack: header-bar placement first, which needs
   `-[NSWindow setSubtitle:]` from Adwaita alpha26. It's built with the
   adwaita agent, in that repo or here, whichever ships it.
7. Mail moves compose to roles, then its main window, and reports what
   didn't fit.
8. The WinUITheme pack, once WinUITheme passes the Windows matrix.

## Open questions

- **Icon names.** TRIcon takes GNOME symbolic names and tries the
  theme's image first. A WinUI pack would map those names to Segoe Fluent
  glyphs. Does that map belong in the pack or in WinUITheme's image
  lookup? Leaning towards the theme, so plain `icon=` benefits too.
- **Density.** Is compact or comfortable a pack setting, a window prop,
  or both?
- **Where packs live.** In each theme's repo (its bundle), or in
  Trellis? Leaning towards the theme's repo, with Aqua and the fallback
  in Trellis.
- **list-row accessories.** Are they an unnamed slot, or named slots
  (`start`, `end`)? WinUI and Adwaita both have a prefix and a suffix.
