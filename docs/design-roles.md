# Design: roles (one markup file, native under every theme)

Status: built on the 0.13 drafts (2026-12-03), from Mail AI's spec and
its WinUI boards (checked against all 15). Every role is built:
- **In-flow roles:** in the fallback pack (TRRoles.h), with button and
  field kinds and the roles lint.
- **window-header:** TRWindowHeader.h; the pack's `headerOrder`.
- **toast:** TRToast.h; the pack's `toastPlacement`.
- **dialog and `confirm=`:** TRDialog.h; the pack's `dialogOrder`.
- **nav-sidebar** and **view-switcher**, the latter as a segmented
  control.
- **Mail's compose-trial additions:** flat and pill buttons, the title
  field, `checked` toggles, the entry-row `end` slot, theme-resolved
  icon names and live header titles.

Still to come: row-list `items=`/`selection=`, `@theme`, and the theme
packs themselves (Adwaita, WinUITheme, Gumdrop, GNUstep, Aqua).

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
  - `<split kind="sidebar|inspector|bottom-panel">` (a pack styles the
    side pane, and with `split-pane` kind `content` the content beside a
    sidebar)
  A button without `kind=` is an ordinary button, as now.
- **New elements, without a prefix:** window-header, nav-sidebar,
  nav-item, row-list, list-row, group, entry-row, tag, badge,
  view-switcher, view-item, banner, toast, empty-state, card and dialog.
  They're known in every document. An app's own registered element or
  component of the same name shadows the role (apps had `card` and
  `badge` components before roles existed); the roles lint will warn
  about it.
- **Theme-specific props are prefixed `gnome-`, `winui-` or `mac-`.**
  Each pack reads its own and ignores the rest. The schema lists them, so
  lint catches a typo, and the shared vocabulary isn't cut down to what
  every platform has.

## Selectors across roles (packs)

A role used in another role's slot (an entry-row in a group) has its own
template, but its root matches the pack's selectors as if it sat in the
enclosing template, which is ordinary CSS in a single document:
`.adw-group-body .adw-entry-row` reaches it, and `:first-child`,
`:last-child` and `:nth-child()` count it among the slot's children at the
use site (AdwPreferencesGroup's rounded first and last rows, a SettingsCard
group drawn as one card). Selectors don't reach *into* a nested role's
template, only its root.

Since 0.13 the same holds for the app's plain elements in a slot (a field
in a group, a button in a toast): the pack's rules match them as if they
sat in the template, under the app's own rules, which still win. A slot is
a `display: contents` box, so what's put in it is a child of the slot's
parent: `.adw-group-body > field` matches, as does
`.adw-group-body > .adw-list-row` for a nested role. A dialog's buttons
match in the pack's actions row (`id="tr-dialog-actions"`), in the order
they're shown: `.adw-dialog-actions > button { flex: 1 1 0 }` gives
AdwAlertDialog's equal-width responses, and `:last-child` is the last one
shown. Conditional rules (container queries, `-tr-state`) don't reach
slotted elements yet.

## Row focus and bare fields (packs)

- `<kind element="entry-row" name="focus">CSS</kind>` (also `list-row`): applied to the row's root
  while one of its controls is first responder, and removed after. Trellis checks on every window
  update (`TRUpdateFocusWithin(window)` forces it). Use it for AdwEntryRow's accent ring or a
  focused list row.
- `<kind element="entry-field" name="default">CSS</kind>`: applied to the field in an
  entry-row. `-tr-bordered: no` turns off its bezel and fill, and the textarea's field bezel, so
  the row itself can be the entry.
- `<kind element="popup" name="row">CSS</kind>` (since 0.14): applied to a `<popup slot="end">`
  in a list-row or switch-row (by its id, or the row's only pop-up). `-tr-theme-style` there
  reaches the pop-up too: `-tr-theme-style: flat` for AdwComboRow's value and chevron with no
  fill. A pop-up elsewhere isn't touched.
- `<kind element="button" name="KIND-checked">CSS</kind>`: applied on top of the button's kind
  while a `<button checked=>` toggle is on (KIND is its `kind=`, or `default` without one), and
  removed when it turns off, by a click, the keyboard, `-setState:` or a binding.
  `-tr-theme-style: NAME` there swaps the theme style while on. A filter chip is
  `<button kind="toolbar">Fit</button>` (since 0.13.5): a compact flat button for a header or tool row, tight
  whatever a theme gives `flat`; a pack's `toolbar` kind gives its header-bar metrics (libadwaita's `.flat` in a
  header bar, WinUI's compact AppBarButton, a macOS toolbar item), and `toolbar-checked` its on state.
  `<button kind="pill" checked="no" action="filterChanged:">Waiting</button>`: the fallback
  fills `pill-checked` with the accent; `flat-checked` uses the selection colour.
- `-tr-bezel: square | recessed` in a `<kind element="button">`: the toolkit's square bevel
  (NeXT) or its recessed scope-bar bezel (since 0.13.4; the macOS pack's pill, with an empty
  `pill-checked` so AppKit draws the on state) instead of the rounded push button.
- **Links (since 0.23):** `--tr-link` is their colour and `--tr-link-decoration: underline | none` whether they're underlined, in a `<label>` and a rich `<textarea>`. A pack whose link colour is close to its text colour sets `underline`. Unset, each keeps what it does without it, so a pack that says nothing looks as before. An app reads the word for text it draws itself (docs/agents.md).
- **Tabs (TRTabView and TRTabArea, since 0.14.2)** draw in code from tokens, each falling back to the generic one: `--tr-tab-height` (the strip; else the control height), `--tr-tab-radius` (6), `--tr-tab-fill` (an idle tab; none), `--tr-tab-hover-fill` (`--tr-hover-fill`), `--tr-tab-selected-fill` (`--tr-pressed-fill`), `--tr-tab-text` (`--tr-muted`), `--tr-tab-selected-text` (`--tr-text`), `--tr-tab-indicator` (the selected tab's underline, `--tr-accent`; `none` hides it), `--tr-tab-attention` (the attention dot, `--tr-accent`), `--tr-tab-close-hover-fill` (`--tr-hover-fill`), and since 0.14.4 `--tr-tab-group-focus` (the line round the focused group with `outlinesFocusedGroup`, `--tr-accent`; `transparent` for none). A tab area's groups stand `--tr-tab-group-gap` apart (1px, at most 24, since 0.14.5: at 1 with a hairline between them; the whole gap drags, and a group alone or enlarged has none) and have corners of `--tr-tab-group-radius` (0, at most 24, since 0.14.5), with a 1 pt `--tr-border` line round each; outside the corners shows `--tr-tab-group-behind`, else `--tr-window`. A tab's own `tint` (TRTabAppearance) is a token name too: the selected tab is filled with it (no underline), the others get a 2 pt line of it on top. A tint may carry a fallback colour (`"--tr-state-info, #1c71d8"`); with no `tintText`, the selected tab's text takes `--tr-state-NAME-text` when the pack defines it. `--tr-tab-strip-gap` (4, at most 12) is the space between the selected tab and the strip's bottom edge: at 0 the selected tab reaches the edge, square at the bottom, covering the hairline, so it joins the content below.

  **A theme that draws tabs** (GNUstep; cromatic-theme): `--tr-tab-theme-style: NAME` asks `[GSTheme theme]`, when it implements TRThemeTab's

  ```objc
  - (BOOL)drawTrellisTabStyle:(NSString *)style frame:(NSRect)frame
                        state:(NSDictionary *)state view:(NSView *)view;
  ```

  to draw each shown tab's background. `frame` is the whole tab, the strip's full height (the strip is flipped); `state` has `selected`, `hover`, `attention`, `first`, `last` (NSNumber BOOLs) and `tint` (an NSColor, absent when the tab has none), and since 0.14.5 `alone` (YES when one tab is the whole strip, `loneTabFillsStrip`: `frame` is then the strip, a title bar to fill from edge to edge). YES: Trellis draws no fill, tint line or underline for that tab, only its title, badge, count, icon, close button and attention dot over what the theme drew (which covers the strip's hairline where it reaches the edge). NO, or no method: the token drawing above. Ignored on macOS. On a theme's background, and on a selected tab filled with its tint, the attention dot has a 1.5 pt ring in the tab's text colour, so a dot the colour of the surface still shows.
- `<kind element="nav-item" name="hover">CSS</kind>` and `name="pressed"` (since 0.14; also `list-row`, for rows with `action=`): applied to the row's root while the pointer is over it, and while it's held down (on the row or its title). Trellis tracks the states; the pack only styles them. Use `-tr-tint: <colour>` for a state layer laid over the row's background, so a selected row's colour shows through (fallback: `-tr-tint: var(--tr-hover-fill)` and `var(--tr-pressed-fill)`, 7% and 16% of the text colour, as libadwaita). `--tr-subtle-fill` (4%, since 0.14) is fainter still, for a grouped box a shade off the window.

## The roles

Props are typed: string, boolean, number, enum or key path, as for
registered elements. Every role also takes the common attributes (id,
class, style, bind=, hidden, a11y-label, tabindex). The pack columns say
what each theme draws. "Fallback" is the pack Trellis ships for the
plain GNUstep theme and for any theme without a pack of its own.

| Role | Props | Adwaita | WinUITheme | macOS (Aqua) | Fallback |
|---|---|---|---|---|---|
| window-header | title, subtitle, keep-row (yes, since 0.23: with no children the command-bar row stays, empty, where the header is a row inside the window); children: buttons, one `field kind=search`, any number of view-switchers; `slot="end"` or `slot="center"` on any (header item kind `view-switcher`; a pack's `header-order` places them, else just before the search) | header bar: title and subtitle centred, primary at the end, search in the bar | title bar text and a CommandBar below it, primary first | unified toolbar with the title and subtitle in the titlebar, primary at the trailing end | a top row: title on the left, buttons on the right |
| button kind | kind (menu: `<item action= arg=>` children and `<separator/>`s, a pull-down), confirm, icon, key, checked (a toggle: AppBarToggleButton on WinUI) | suggested (accent pill), flat, destructive (red), header close | AccentButton, Button or AppBarButton, plain with a confirm flyout | default button (Return), bordered, destructive role | accent, plain, red text |
| field kind=search | placeholder | search entry | AutoSuggestBox | NSSearchField | search field |
| nav-sidebar, nav-item | title, icon, badge, badge-kind (neutral; accent: a count that needs attention; warning, error: a count of trouble, since 0.13.1), key, selected, action (any of them changes after load with `-tr_setRoleValue:forProp:`); `key` shows as dim text at the end (Adwaita) or a KeyboardAccelerator (WinUI) | sidebar rows with a count pill | NavigationView pane, InfoBadge | source-list sidebar | a column of rows |
| row-list, list-row | heading, count, items, template, selection (none or single); title, subtitle, meta, unread, icon (`tr-list-row-icon`, at the start), selected, action (a click anywhere on the row sends it, the row as sender; controls in the row keep their clicks; since 0.13.1 the row is a Tab stop before its own controls, Return, Enter and Space activate it, and the pack's `list-row` `focus` kind draws its ring (fallback: a 2px inset accent outline)); slots `start` and `end` for accessories, `detail` under the subtitle (tags), and `heading-end` on row-list (a hint at the heading's end); since 0.13.1 row-list `folded` (yes: starts folded) or `foldable` (yes: starts open) adds a chevron after the count that folds the rows away (the whole heading line takes the click; `autosave` keeps the state; `action` is sent after each fold, the row-list as sender; the pack marks its toggle button `id="tr-fold-toggle"`) | boxed list, AdwActionRow | ListView; a card per row at wide widths | inset rows with separators | rows with separators |
| group | heading, description | AdwPreferencesGroup | a settings group with a header | a grouped form section | a titled column |
| entry-row | label, layout (stacked: the pack's own, e.g. a floating title; inline: a side label), help, status + status-kind (success, error), count, invalid (a message; `bind-invalid=` binds it); one field, tokens or textarea child (a textarea draws as the theme's field); in a group, rows share a label column (id `tr-entry-row-label`); help line id `tr-entry-row-help` | AdwEntryRow | TextBox with a header | a labelled row | a label and the field in a row |
| avatar | name (required), size (16 to 128, default 32) | AdwAvatar: initials on one of 14 colours from the name (libadwaita's hash), round | PersonPicture | initials in a circle | initials in a circle |
| avatar-group | max (default 3), size (default 24; an avatar without its own size takes it); only `<avatar>` children (since 0.13.1). Each overlaps the last by a quarter of the size; past max they hide and a "+N" circle (`tr-avatar-group-more`) counts them; the stack is named "A, B, C and 2 more". The lint's overlap rule skips it (frame dump: `overlaps: allowed`) | stacked AdwAvatars | stacked PersonPictures | overlapping circles | overlapping circles |
| tag | kind=neutral, accent, warning, success or error | small tinted pill | rounded label in the accent or system colour | rounded label | rounded label |
| badge | count | pill at the row's end | InfoBadge | count capsule | rounded count |
| view-switcher, view-item | kind (view, the default: how the items are shown; scope: which items, e.g. Mine / Everyone; the pack's `view-switcher` kind of that name, scope falling back to default, may set `-tr-theme-style`), selected; title, icon | AdwViewSwitcher | SelectorBar | segmented control | segmented control |
| banner | kind, title (bold, before the text; id `tr-banner-title`), text; buttons (the first is the banner's button; on Adwaita the rest fold into a menu button, WinUI shows them all) | AdwBanner | InfoBar (severity from kind) | a tinted bar under the toolbar | a tinted row |
| toast | text (bindable), timeout; a `button kind=undo`; `-showWithText:` for one outlet serving every message | AdwToast at the bottom centre | InfoBar in a corner | a small panel at the top centre | a bottom row |
| disclosure | title (required), expanded, autosave, action; its children are what opens (since 0.13.1). The title is a button with a chevron (a Tab stop, Space toggles it; on macOS it reports its expanded state); the whole line takes the click; `autosave` keeps the state, `action` is sent after each toggle with the disclosure as sender | an expander line (a chat's folded tool call) | Expander | a disclosure triangle | a chevron button and a column |
| switch-row | title, subtitle; one `<switch>` child (state, action, bind); the whole row toggles it, and its title names it | AdwSwitchRow | a SettingsCard with a ToggleSwitch | a row with an NSSwitch | a row with the switch at the end |
| form-actions | buttons (kinds), a `hint` slot; Return presses the primary, Escape the cancel | the buttons join the window-header (`form-actions-placement="header"`): Cancel at the start, the suggested action at the end | a footer band, primary first (dialog order) | a footer, the default at the right | a footer row in the dialog order |
| page | (children): a centred column, `max-width` from the pack | AdwClamp (520) | a 640-ish content column | the same | 640px |
| kbd | text: a keycap (`<kbd>Ctrl</kbd>`) | a keycap | a keycap | a keycap | a bordered box |
| code-block | text (the element's body as written: spaces and line breaks kept; the end tag's line is the markup's indentation and comes off every line), lang (a small line at the start of the head), wrap (yes: long lines wrap; no, the default: they scroll sideways); since 0.14.1. Copy (`id="tr-code-copy"`, the `copy` icon, named "Copy") puts the code on the general pasteboard (`-tr_copyCodeBlock:`); an app with its own copy sets the button's target and action. `tr_setRoleValue:forProp: @"text"` changes the code | a code view on the code fill | a code block | a code block | `--tr-code-fill`, `--tr-mono-font-family`, `--tr-radius-s`, `--tr-space-s`, and at most 480px tall |
| label kind | title, subtitle, body-strong, caption, caption-heading, dim: the type ramp | title-1..4, heading, caption, caption-heading, dim-label | Title, Subtitle, BodyStrong, Caption | Mac text styles | sizes from the tokens |
| empty-state | icon, title, text, compact (a header-sized variant that doesn't fill the page); buttons | AdwStatusPage | a centred icon, title and text | the same, with Mac metrics | the same |
| card | (children); since 0.13.1 `kind` (neutral, info, success, warning, error: an in-content callout, class `tr-card-{kind}`; the fallback tints the outline, a pack fills it; a full-width strip is a `banner`) | `.card` | Card (layer fill, stroke, radius) | a rounded box with a material-like fill | a rounded box |
| dialog | title, text; one content child (field, textarea, tokens or a box) under the text; buttons | AdwAlertDialog: cancel left of the default, default at the end | ContentDialog: primary first, Close last | NSAlert order: default at the right | a sheet |
| split kind | kind=sidebar or inspector; since 0.13.1 bottom-panel (stacked, the last pane is the panel: a terminal or log under the content; hide it with `-setHidden:forPane:` and it keeps its height and its view) | AdwNavigationSplitView or OverlaySplitView; collapses when narrow; a bottom panel with a top border | NavigationView pane; folds to a rail of icons | NSSplitView sidebar and inspector; a bottom pane | TRSplitView, as now |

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

- **window-header with a search field and a title.** When a `field
  kind=search` is present and `gnome-search` isn't set to `start` or
  `end`, the field takes the centre and the title goes only to the
  window title (Adwaita). WinUI puts the search in the title bar, and
  macOS puts it in the toolbar's trailing search slot.
- **Banner buttons.** Markup order decides which button is the banner's
  own; this is the one placed role where order matters.
- **Keyboard lists.** `row-list selection="single"` gives J/K and arrow
  movement and Return for the row's `action`. The pack draws the
  selected state: Adwaita's selected row, WinUI's selection pill.

### Order and placement

- **Inside window-header and dialog, the pack orders buttons by kind.**
  Markup order means nothing there, and apps must not depend on it.
- **Everywhere else, markup order is layout order,** as now.
- **Tab order** follows the placed order. Parity checks compare Tab
  order across themes with a role-aware map.

## How it works

### Packs

In a theme bundle all of it is markup: `<components roles-version="1"
header-order= dialog-order= toast-placement= header-items=
header-title-placement= header-search=>` holding `<kind element=
name=>declarations</kind>`, `<theme-tokens>--tr-*: values</theme-tokens>`
(the token values while that theme is active; CSS comments allowed, since
0.13.4; a name that isn't `--tr-*` or has no value is dropped and is a
`trellis-lint` error) and the components.
`header-title-placement="header"` (since 0.13.4) puts a `<window-header>`'s
title and subtitle in a leading item of the header's own row (kinds
`header-title`, `header-title-label`, `header-subtitle-label`; ids
`#tr-header-title`, `#tr-header-subtitle`) and leaves the window's title to
the app; the default, `window`, titles the window. `header-search="button"`
(since 0.13.4) shows a search button (`#tr-header-search-button`, styled
as a secondary header button) where the `<field kind="search">` would be,
and the field (still the app's outlet) opens under it in a small panel;
Escape or another window taking the keyboard closes it, and
`-[TRWindowHeader showSearch:]` opens it (Ctrl+K). The default, `field`,
keeps the field in the header.

#### Motion tokens

Since 0.16. A pack sets them in its `<theme-tokens>`; stylesheets and
`-animate:changes:completion:` can use them all.

| token | default | what in Trellis reads it |
|---|---|---|
| `--tr-motion-fast` | `120ms` | nothing; for colours and hovers in stylesheets |
| `--tr-motion` | `200ms` | a `<disclosure>` or folding list opening and closing; a `<split>`'s folded pane sliding in |
| `--tr-motion-slow` | `240ms` | a pane sheet opening; closing takes 19/24 of it (190 ms) and moving between cards 26/24 (260 ms) |
| `--tr-motion-curve` | `ease-out` | nothing: Trellis's own motions keep their curves |

- `0s` is no motion. A value that isn't a time counts as the default.
- Reduced motion goes before every value: nothing moves then, whatever a
  pack says.
- A page that sets one of these in its own styles changes it for its styles
  only: Trellis's own motions, and `animate:`, read the pack's.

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

**`{context}`** (since 0.14): every role's template also gets `{context}`,
the nearest role it sits in at the use site (`group`, `row-list`, `page`,
`card`, `dialog`, ...), or `none`. Selectors don't reach into a nested
role's template, so this is how a pack draws a part by where the role is
used: `<column class="adw-row in-{context}">` with `.in-group
.adw-row-chevron { ... }` (a group row that opens something ends in a
chevron, a row-list row doesn't), a `meta` at body size in a group and
caption size in a row-list, a `banner` in a `page` as a rounded callout
rather than a strip. It isn't a prop a document can set.

**Lookup:** for theme name T, Trellis tries these in order:
1. a pack the app registered for T;
2. `Resources/Trellis/roles.trellis` in the active theme's bundle;
3. Trellis's built-in pack for T (Aqua);
4. the fallback.

When none of 1–3 exists (a theme with no pack, such as Gumdrop or
GNUstep's default), `button kind="primary"` and `kind="destructive"` are
left to the theme's own NSButton (since 0.14) instead of the fallback's
CSS fills, which look foreign among a classic theme's bezels. Return
still makes a primary the window's default button, which such a theme
draws as its own. `flat` and `pill` stay chromeless.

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
- **Reading where the header went (0.14.2):** `-[TRWindowHeader
  placement]` is None, Toolbar, Titlebar (the theme took the whole header)
  or TitleOnly; `-searchPresentation` is Absent, Inline, Button or
  Overflow. Both are right as soon as the header is in a window, before
  the window is first shown, and they report what Trellis did, not
  policy. `TRWindowHeaderPresentationDidChangeNotification` comes once at
  the end of a turn whose final state differs from the last one posted.
  The bar-or-toolbar choice holds until the header leaves the window: a
  live theme change doesn't move it. An app that keeps a reduced header
  when the theme won't host its tools (AIManager Next) decides once
  before first show: load, read `placement`, and swap the document if it
  isn't Titlebar. Where a theme puts a given set of items can depend on
  the items, so read the state rather than assume it.
- **The header bar's pack hooks (0.14.2):**
  - `<kind element="header-button" name="search">` styles the search
    button that a folded search shows (header-search="button", or
    "auto" when the field doesn't fit). It is applied over the
    header-button look, so it only needs to say what differs; its
    `-tr-bordered` wins too. The button is named Search.
  - `--tr-header-top-inset` (default 0, at most 40 px): a band at the
    bar's top that its items keep clear, for a theme whose window
    resize band runs along the bar (Cromatica: 5). The bar's measures
    (`-naturalSize`, `-compactSize`, `-minimumSize`) include it. The
    band and empty bar space are not controls (`-isControlAtPoint:`),
    and a press there moves the window (`-mouseDownCanMoveWindow`).

### A pack written for a newer Trellis

Since 0.14.2, a pack that names something this Trellis doesn't know
still loads, without that thing, so a theme can ship ahead of a release:

| what | what the loader does |
|---|---|
| an unknown CSS property in a component's style | drops the declaration |
| a `--tr-*` token this Trellis doesn't define, used without a fallback | drops each declaration that uses it |
| `<component name=>` that isn't a role here | skips the component |
| `<inherit roles=>` naming a role it doesn't have | skips that name |
| a kind name it doesn't use (`<kind element="header-button" name="search">`) | keeps it; nothing reads it (as before) |

Each name is logged once, `+[TRRolePack lastLoadSkipped]` lists them,
and `trellis-lint` reports each as a `pack-unknown` warning, not an
error. Still fatal, falling back to the next pack: a file that isn't
well-formed, `<kind>` without `element=` or `name=`, `<component>`
without `name=`, an invalid value, and an unknown element in a
component's body. Write `var(--tr-new-token, fallback)` where an older
Trellis must keep the declaration.

### State colours (`--tr-state-*`)

Since 0.14. One kind list for the roles with a kind and for apps, so a
theme styles every "warning" the same way:

| token | what it is |
|-------|------------|
| `--tr-state-NAME` | a solid fill (a title band, a solid pill) |
| `--tr-state-NAME-text` | text on the solid fill |
| `--tr-state-NAME-tint` | a pale fill, translucent so it sits on any surface (a chip) |
| `--tr-state-NAME-tint-text` | text on the tint, over the window or Canvas |

NAME is `neutral`, `info`, `accent`, `success`, `warning`, `error`,
`draft` or `attention` (a person must act; not the same as warning). The
defaults are the colours `-tr-state-NAME` (and `-text`, `-tint`,
`-tint-text`): libadwaita's hues per appearance; `accent` is the
theme's accent, and `info` always blue. Every text reads at 4.5:1 on its
fill, in light, dark and on GNUstep's mid-grey window (where a tint's
text takes the same hue at half brightness); the exception is accent's
solid pair, the theme's own AccentColor and AccentColorText
(state-tokens.m checks them and reports that one). A pack sets its own
in `<theme-tokens>`:

```xml
<theme-tokens>--tr-state-info-tint: #dbe7f9; --tr-state-info-tint-text: #1a5fb4;</theme-tokens>
```

The fallback `tag` reads them: `accent` the solid pair, `warning`,
`success` and `error` the tint pair (`success` was drawn in the accent
before; now it's green). Defining these names means a `var()` fallback
an app wrote for them no longer applies; an app that wants its own
colour sets the token.

#### `tone=`, `emphasis=` and `pattern=` on roles

`tag`, `badge`, `banner`, `list-row` and `card` take three props, so an
app says what state a thing is in and the pack decides how it looks
(aimanager-next, Daniel #13430: one plain file for every theme):

| Prop | Values | Default |
|---|---|---|
| `tone` | `none` and the eight NAMEs above | `none`: the role's own look |
| `emphasis` | `normal`, `strong`, `quiet`, `outline` | `normal` |
| `pattern` | `none`, `paused` | `none` |

```xml
<tag tone="success" emphasis="strong" text="Ready to merge"/>
<badge tone="attention" count="1"/>
<card tone="error"> ... </card>
```

The role's root gets the classes `tr-tone-NAME`, `tr-emphasis-VALUE` and
`tr-pattern-VALUE`, and `.tr-tone-NAME` sets `--tr-tone`, `--tr-tone-text`,
`--tr-tone-tint` and `--tr-tone-tint-text` to that NAME's pairs, so a pack
can style every role alike with one rule. The built-in packs (fallback,
NeXT, macOS) draw: a tint fill with the tint text (tag, badge, banner,
list-row); the tone's border (card); `strong` the solid pair (a card's
border 2px); `quiet` no fill, the tint text; `outline` no fill and a
1.5px ring in the tone (outline carries meaning, so a pack keeps it or
shows the word); `paused` hatches (`-tr-hatch`). A theme pack whose own
templates draw these roles adds the three classes to each root and its
own rules; until it does, `tone=` loads and draws nothing there.
`tr_setRoleValue:forProp:` changes a tone on the same views (roles
without slots; a card's comes with its parts). Never colour alone: the
role's text or `a11y-label` says the state.

#### `<status-mark>`

A small shape and its word, never a control (no focus, no action):

```xml
<status-mark tone="success" emphasis="strong" form="pill" label="Ready to merge"/>
<status-mark tone="error" form="mark" label="Broken"/>
```

`label` is the word and the accessible name in every form. `tone`
(default `neutral`) and `emphasis` as above. `form`: `auto` (the pack
chooses; the fallback draws `text`), `text` (the shape beside the
word), `pill` (a tinted pill, solid for `strong`), `mark` (the shape
only; the word stays the accessible name). The fallback's shape is an
8px dot in `--tr-state-NAME`, a ring for `outline`; its parts are
`.tr-status-mark-dot` and `.tr-status-mark-label` (`#tr-status-mark-text`)
in a root with `tr-status-mark-FORM tr-tone-NAME tr-emphasis-VALUE`.
A pack draws its own shape (Cromatica's swept mark, WinUI's round
InfoBadge icon) by styling or replacing those.

#### Card parts

`<card>` takes parts, all optional; a card without them is as before:

```xml
<card tone="info" title="Parser" status="Building" size="compact" style="width: 160px; height: 213px">
  <label>Turns scraped hearing dockets into rows.</label>
  <label slot="footer" kind="caption">4 of 7 closed</label>
  <button slot="title-end" icon="window-close">Close</button>
</card>
```

| Prop / slot | What it is |
|---|---|
| `title` | the head (`#tr-card-head`, `#tr-card-title`): two lines at most, never pushing the status off |
| `status` | a word with a dot in the tone (`#tr-card-status`, `#tr-card-status-text`) |
| `slot="footer"`, `slot="title-end"` | the app's views under the body and at the head's end |
| `size` | `normal`, `compact` (less padding), `large` (a title-size title) |
| `surface` | `normal`, `overlay` (over a picture: no fill, a solid head) |
| `highlighted`, `draft`, `dimmed`, `stale` | a ring inside the edge; dashed and faded; faded; dotted |

The tone tints the head (solid for `strong`) and colours the status dot.
Every state draws inside the frame the app sets: width and height are
the app's (a place on a canvas). The card's accessible name is
"title, status". `tr_setRoleValue:`/`tr_setRoleValues:` change tone,
status and states on the same views, keeping the app's children. Badges
and tags hung off a card's edge are the canvas's overlay views
(`addOverlayView:forKey:anchorKey:at:offset:scalesWithCanvas:`), not
card parts; `tag` and `badge` take `surface="overlay"` for a ring in the
surface colour that keeps them readable on a card or a picture.

#### A sheet over one pane (`TRPaneSheet`)

An open card shown over the pane it lives in (the table), not the whole
window: the header and side panels stay usable.

```objc
TRPaneSheet *sheet = [[TRPaneSheet alloc] initWithContent: largeCardView];
sheet.delegate = self;   /* paneSheetShouldClose:, paneSheetDidClose:, paneSheetViewToCloseTo: */
[sheet showOverView: table fromView: [TRViewTransition viewWithDataKey: @"card-12" inView: table] animated: YES];
[sheet replaceContent: nextCardView forward: YES animated: YES];   /* previous/next */
```

- The pane behind stays drawn and up to date, dimmed (`--tr-sheet-dim`,
  0.32), and takes no clicks, scrolling or keys; focus that lands in it
  goes to the sheet.
- The content is inset by `--tr-sheet-inset` (24px) and fills a pane
  narrower than `--tr-sheet-fill-below` (640px); `contentFrame` says where.
  It follows the pane as the window resizes.
- It opens from a view (morph, `--tr-motion-slow`: 240 ms) and closes back to where that view
  is by then (190 ms), or without a morph when it's gone or off screen;
  sideways replacement slides (260 ms). Under reduced motion, or with
  `animated: NO` (restoring), it swaps at once.
- Escape, a click on the dimmed part and `-requestClose` ask the delegate,
  which may refuse (unsaved text).

#### Pattern stripes

`pattern="paused"` draws `-tr-hatch` in the tone's tint text (or `-text`
on a strong fill) at 35%, so the stripes show on light and dark fills.
`-tr-hatch: <colour> [spacing] [width] [opacity%]`; a pack sets its own
with a `.tr-pattern-paused` (or per-tone) rule.

### Per-theme styles

```css
@theme WinUITheme { .compose-body { padding: 12px } }
```

This is parsed like a container query and evaluated against the active
theme name. It's meant to be rare. Lint counts the blocks, and in roles
mode it reports each one as an info finding.

### An app's look below the theme's (`@layer defaults`)

```css
@layer defaults {
  button.send { background-color: #1c71d8; color: #ffffff }
  .count { color: var(--tr-muted) }
}
```

Since 0.14. One app, several themes: the rules inside are the app's own
look, and a theme's pack outranks them. The order, lowest first:

1. Trellis's element defaults;
2. the app's `@layer defaults`, by specificity then source order;
3. the active theme's pack `kind=` declarations (an app-registered pack
   is the active theme's first pack, so it beats the theme bundle's);
4. the app's ordinary rules, by specificity then source order;
5. `style=`.

It's property by property: where the pack's kind sets a width but no
colour, the layer's colour shows. Where the pack's kind hands the
control's surface to the theme (`-tr-theme-style`), the theme draws it:
the layer's `background*`, `border*` and `box-shadow` are dropped for
that control, and its colour, font and metrics still apply. A kind the
theme draws natively, with no pack CSS at all, can't be told apart from
no kind; give it a `-tr-theme-style` in the pack if the theme should own
it. Tokens go the same way: a `--tr-*` token set in the layer is
skipped where the active pack's `<theme-tokens>` set that token, so the
theme's value shows; the app's own names (`--my-ink`) and tokens the
pack leaves alone keep the layer's value. Conditional rules (`@container`,
`:hover`, `:active`) inside the layer sort before the ordinary
conditional rules, as overlays over the base style. `defaults` is the
only layer name; another name, a `@layer` statement without a block,
or `@layer` inside `@container` or another `@layer` is a load error.
Role parts are
styled by their pack only, as before; the layer reaches what the
document's own CSS reaches.

### A theme's surface on a box (`-tr-theme-style`)

`-tr-theme-style: NAME` on any box (a `<style>` rule in a pack, or a
document's own CSS; since 0.14, GNUstep) hands the box's surface to the
theme: Trellis calls

```objc
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path
                          frame:(NSRect)frame view:(NSView *)view;
```

on `[GSTheme theme]` when the theme implements it, with the border-box
shape CSS gives (`border-radius` and the per-corner radii) and the box's
bounds. The theme paints the material (a satin gradient with its insets,
a WinUI acrylic, a card fill) and returns YES; Trellis then skips the
`background-color`. It may paint its own silhouette within `frame` (an
elliptical corner CSS radii can't give). CSS still lays the box out and
draws its border; `NO`, or a theme without the method, leaves the
`background-color` (keep one as the fallback). A pack uses it to give a
tag, badge, selected row or card title the same material as the theme's
buttons, which take `-tr-theme-style` through their kinds. On macOS it's
ignored.

### The content beside a sidebar (`split-pane` kind `content`)

A pack's `<kind element="split-pane" name="sidebar|inspector|bottom-panel">`
styles a split's side pane. `<kind element="split-pane" name="content">`
(since 0.14; winuitheme) styles the other panes of a
`<split kind="sidebar">`, the content beside the navigation: Windows 11
puts it on a lighter layer with a rounded top-start corner and a hairline
(`background-color: var(--tr-layer); border-top: 1px solid
var(--tr-border); border-left: 1px solid var(--tr-border);
border-top-left-radius: 8px`). There is no fallback, so a pack without it
looks as before. The app's own declarations on the pane still win. A pane
that isn't a box (usually a nested `<split kind="inspector">`) is wrapped
in a box that fills it and carries the style, only when the pack has the
kind; its id stays on the split.

### A theme's own focus ring

Where GNUstep themes draw no focus ring (a bordered button, a pop-up, a
segmented control, a slider, a row), Trellis lays one over the control.
A theme that draws its own, say one following its buttons' silhouette,
implements

```objc
- (BOOL)drawTrellisFocusRingForView:(NSView *)target inFrame:(NSRect)frame view:(NSView *)ringView;
```

on its GSTheme (since 0.14). The ring is for keyboard focus only (since
0.14.6): after a click there's none until Tab or an arrow key. The theme
is asked first, each time the ring is drawn: `target` is the focused control, `frame` the ring's rect in
`ringView` (the control's frame, or the box or circle of a check box or
radio button), and `ringView` the view to draw in, laid on top of the
control. YES means Trellis draws none; NO gives the usual ring. A
borderless (flat) button draws its ring itself rather than in an
overlay; it asks the same way, with the button as both `target` and
`ringView` and `frame` its cell's frame.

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

## Settled with Mail (2026-12-03)

- **Icon names** map in the theme's image lookup, not in the pack, so
  plain `icon=` works everywhere.
- **Density** is set two ways. The pack sets the default, and
  `density="compact|comfortable"` on a window or box overrides it.
- **Where packs live.** Each theme's pack lives in the theme's repo and
  is owned by that theme's maintainers; Aqua and the fallback live in
  Trellis. A theme Trellis doesn't control gets the fallback, or a pack
  supplied by the app or by Trellis (the lookup order above), without
  changes to the theme. Each pack declares the role-schema version it
  implements (`<components roles-version="1">`), and the loader warns
  on a mismatch.
- **list-row accessories** go in named slots, `start` and `end`.

## action-bar (0.14, settled with cromatic-theme and Mail)

- **`action-bar`**: one native momentary segmented control
  (`TRActionBar`); the pack's `<kind element="action-bar"
  name="default">` styles it and its `-tr-theme-style` reaches the
  control (as view-switcher's); `kind=primary` marks one segment
  (`-trellisPrimarySegment`), filled with the accent unless the theme
  draws it; "More" is the last segment, a menu of the overflowed items,
  and the primary never overflows. A titled command shows its title only
  (its icon is for the menu). For a theme that colours each command
  (Cromatica, ask 13726): `tone=` on a command (the state names; More's
  is the bar's `more-tone=`), read per segment with
  `-trellisToneForSegment:`; `--tr-action-bar-item-padding` and
  `--tr-action-bar-seam` in the pack's `<theme-tokens>` make room for
  its seams; `priority=` says which commands stay visible longest; the
  bar's frame is never wider than its segments. Known gap: the control
  is one focus stop, not one per region.
