# Moving from 0.14 to 0.21

For an app on 0.14. Read the part for each version you pass.

**Most apps have nothing to change.** No public method, class, element or
attribute was removed or renamed. All the CSS that's new since 0.14 was a
load error there, so no stylesheet that loaded changes its meaning.

How 0.15 to 0.19 were checked, on GNUstep, against v0.14.1 (0.20 and 0.21
have not been put through this yet; what's said of them is from their code
and tests):

- Its 38 screens (Examples, dogfood, Tests/Markup/good) at 480 and 900
  points: every view's frame and every pixel is the same in all 76 renders,
  and trellis-lint says the same about each.
- Its view tests, built against the 0.19 headers and libraries: all pass
  but `table` and `tokens`, which read a tooltip with `-toolTip` (see 0.18).
  Its 204 engine cases pass.
- Each clash and change in behaviour below marked "tried" was run in both
  versions. The others are from the code and its tests.

None of this was run on macOS.

**If your build lists Trellis's sources itself,** add the new ones. In
`Source/Engine`: `TRAnchor.m`, `TRGradient.m`, `TRMotion.m`,
`TRRecentCache.m`, `TRRollDigits.m`, `TRTransform.m`. In
`Source/View`: `TRAsyncImage.m`, `TRBackground.m`, `TRContextMenu.m`,
`TRDatePicker.m`, `TRDrag.m`, `TRFocus.m`, `TRLayoutAction.m`,
`TRNamedMotion.m`, `TRNavStack.m`, `TROutlineView.m`, `TRPaintMotion.m`,
`TRPress.m`, `TRRegion.m`, `TRRollingCell.m`, `TRScrolling.m`,
`TRToolTip.m`, `TRTransformOverlay.m`, `TRValueControls.m`.

## Names that are taken now

This is all most apps need to look at. (Tried.)

| Since | Element names | Attributes every element takes |
|---|---|---|
| 0.15 | `if`, `else`, `each` | `bind-class`, `bind-state`, `bind-enabled`, `bind-value`, `bind-var` |
| 0.17 | | `layout-action` |
| 0.18 | `menu` | `menu`, `tooltip`, `bind-tooltip`, `bind-focus` |
| 0.19 | `outline`, `nav-stack`, `nav-page` | |
| 0.20 | `stepper`, `color-well`, `date-picker` | `drag-action`, `draggable`, `drop-action`, `drop-types` |
| 0.21 | `swipe-actions` | |
| 0.24 | | `text-selection`, `copy-action` |

- **An element or `<component>` of yours with one of those names** is
  refused when it's registered: "<menu> is a built-in element". Rename it.
- **A prop of yours with one of those names** is refused too: "<my-chart>:
  "tooltip" is an attribute every element has". Rename the prop, or drop it
  if Trellis's own does the job.
- **One of those attributes already in your markup,** where 0.14 ignored it,
  works now. `tooltip=` shows a tooltip; `menu=` with no `<menu>` of that id
  is a load error. So does `key=` on a `<button>` (0.18): `key="s"` is a
  shortcut, and a key Trellis doesn't know is a load error.

`trellis-lint` finds these in markup. A clash in registration shows only
when the app runs, as the error from `-registerElement:...` or
`-registerComponentsFromFile:error:`: check that you log it.

## 0.15

**To change:** the names above.

**Different with no change:**

- `+replaceBox:withDocument:` keeps a field's typed text when its only
  binding is `bind-hidden=`. It used to drop it.
- Bindings in the body of a component inside a row read the component's own
  context. They were given the row's item.
- `-setTrellisClass:enabled:forSubview:` on something around a `<virtual>`
  reaches rows kept for reuse, and the first rows of a list that was empty.

**New** ([api.md, since 0.15](api.md#since-015-draft)):

- `bind-class=`, `bind-state=` with `:state(name)`, `bind-enabled=`: state
  from the model on any element.
- `bind-value=`: two-way bindings on fields and controls.
- `bind-var=`: custom properties from the model.
- `<if>`, `<else>`, `<each>`: views that come and go with the model.
- `<state>` in a `<component>`: values each use has of its own.
- `+[TRLoader loadFile:owner:options:error:]`.

## 0.16

**To change:** nothing.

**Different with no change:**

- `-tr-layout-transition` works on what's in a `<scroll>`. It used to jump
  there. Take the property off if you want the jump.
- A layout that moves nothing no longer cuts a glide short.

**New** ([api.md, AppKit layer](api.md#appkit-layer-libtrellis); the CSS is
in [agents.md](agents.md) section 3):

- `transition`, `@starting-style`, `@keyframes` and `animation`.
- `-[TRBoxView animate:changes:completion:]` and `view-transition-name`.
- Motion tokens a pack can set: `--tr-motion`, `-fast`, `-slow`, `-curve`.
- `color(srgb r g b / a)`.

## 0.17

**To change:** the name above.

**Different with no change:** nothing known.

**New** ([api.md, AppKit layer](api.md#appkit-layer-libtrellis); the CSS is
in [agents.md](agents.md) section 3):

- Container units: `cqw`, `cqh`, `cqi`, `cqb`, `cqmin`, `cqmax`.
- `subgrid`.
- Anchor positioning: `anchor-name`, `position-area`, `anchor()` and more.
- `layout-action=` and `scroll-action=`; `trellisScrollOffset`.
- [swiftui-parity.md](swiftui-parity.md): each SwiftUI concept in Trellis.

## 0.18

**To change:**

- The names above.
- **Tooltips Trellis sets itself** (a `<table>`'s headings, `<tokens>`, a
  header's icon buttons) are read with `tr_toolTip`. `-toolTip` is empty for
  them now. (Tried.) `-setToolTip:` on your own views works as it did.
- **A command in an `<action-bar>` with both a title and `tooltip=`** shows
  the tooltip. It showed the title.
- **`bind-state="focus: ..."`** and `focus-within`, new in 0.15, are refused:
  Trellis sets those states. Use another name.

**Different with no change, on GNUstep:**

- **A hidden button, or one in a hidden box, doesn't act on its key.** In
  0.14, Return pressed a hidden `default="yes"` button. (Tried.) If you
  relied on that, send the action from the field instead.
- **A button in a `<window-header>` acts on its key equivalent** without
  `header-items="native"`. (Tried.) Look for two buttons with one key.
- A Command+Return button is no longer made the window's default, so it
  isn't drawn as one. **A plain Return can still press it:** see below.

**Know this before you use `key=` on GNUstep.** When no view takes a key
that's typed, gnustep-gui's window tries it again as if Command were down.
So with nothing being edited, a plain `s` presses a button with `key="s"`,
a plain Delete one with `key="delete"`, and Alt+F one with `key="alt+f"`.
Any NSButton with a Command key does the same. (Tried.) Don't give a key to
a button that deletes or sends unless it asks first.

**New** ([api.md, since 0.18](api.md#since-018-draft)):

- `key=` on a button: keyboard shortcuts.
- `<menu>` and `menu=`: context menus.
- `tooltip=` and `bind-tooltip=`; `tr_toolTip` in code.
- `:focus`, `:focus-within` and `bind-focus=`.

## 0.19

**To change:** the names above.

**Different with no change:** nothing known.

**New** ([api.md, since 0.19](api.md#since-019-draft)):

- `<outline>`: a tree with rows that open and close.
- `position: sticky` on a `<template>`'s root: section headers that stay.
- `<nav-stack>`: pages that open over one another.

At a fractional scale, `position: sticky` needs gnustep-gui 0.33.0: older
ones paint a covered row's text over the header.

## 0.20

**To change:**

- The names above.
- An `<image src=>` with an address that's neither https nor a file is a
  load error. It drew nothing before.

**Different with no change:** lint has an error for a `background:` with
layers, `url()` or a gradient other than `linear-gradient()`. They drew
nothing before either. A `linear-gradient()` is drawn now.

**New:** dragging and dropping, and rows a person can reorder;
`<stepper>`, `<color-well>`, `<date-picker>`; `<popover keyboard="yes">`;
gradients and `-tr-material()`; pictures from an address, which are off
until `TRLoadOptions.loadsRemoteImages` is set. Use gnustep-base 1.32 or
later for those.

## 0.21

**To change:**

- The names above.
- **`action=` on a `<label>`, `<text>` or `<image>` is sent now,** and the
  element becomes a Tab stop. It was taken and ignored. Look for one you
  left there: `grep -nE '<(label|text|image)[^>]* action=' *.trellis`. On a
  `<row>`, `<column>` or `<box>` it was a load error, so there's nothing to
  look for.

**Different with no change:** in `-animate:changes:completion:`, a
`cubic-bezier()` that goes past its end does so for a view that grows into
another by `view-transition-name` too.

**New:** `transform`; springs; digits that roll; `action=`, long presses and
swipe actions on what isn't a control; `<virtual axis="horizontal">`.
