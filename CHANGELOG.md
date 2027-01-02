# Changelog

Trellis follows semantic versioning once 1.0 ships; before that, a minor
version may change the API listed in docs/api.md, and says so here.

## Unreleased (0.23)

- **Fixed (cromatic-theme):** where a theme's pack and the app both set `--tr-link` or `--tr-link-decoration`, a `<label>`'s link took the app's colour but a rich `<textarea>`'s took the pack's, and the pack's decoration won in both. What the app sets with `+setBuiltinCustomProperties:` now wins everywhere, as docs/api.md says. Test link-decoration. (not yet run on macOS)
- **Fixed (fractional scale factors, aimanager-hub-2):** in a window with `size-window="height"`, a move of its content that only changed the device-pixel grid was taken for somebody's resize, and the window stopped following its content for 0.4 s. Only a new size is a resize now. Test size-window.
- **Fixed (GNUstep with the old KVO):** a binding with a path of several keys (`thread.title`) could hang an app. Where an object in the path was replaced by one without the next key, or a key was missing to begin with, KVO threw from the app's setter and stayed locked, and the next change made on another thread waited for ever. That is gnustep-base built with `GNUSTEP_BASE_HAVE_NEWKVO=0`, as the 1.31.1 packages are. Trellis now follows a path itself, one key at a time, everywhere: an object that lacks a key shows nothing, and the next one that has it is followed again. Tests binding, binding-path, bind-state. (not yet run on macOS)
- **Fixed (GNUstep):** a binding to a key of a short string or a date (`name.length`) could crash the app, as KVO can't observe one. Trellis no longer asks it to: such a value doesn't change, its owner's key does. Test binding-path. (not yet run on macOS)
- **Docs:** a known limit on that gnustep-base: each binding costs a read at every change.
- **Docs:** another known limit there, for app code that observes a path of several keys itself (docs/api.md).
- **Docs:** and one for an app's own observer that removes other observers of the same key while it's being told, which can hang the app there (docs/api.md).
- **Changed:** a `<label>`'s link takes `--tr-link`, as a rich `<textarea>`'s links do and as design-roles.md says; it took `LinkText` directly. Nothing changes where nobody sets `--tr-link`: it is `LinkText` until a theme's pack or an app (`+setBuiltinCustomProperties:`) sets it. The NeXT pack sets it, so its label links are black now, like its text-area links. An app can set `--tr-link` and `--tr-link-decoration` for itself. Test link-decoration. (not yet run on macOS)
- **Added:** `TRLoader.copyPasteboard` and `TRCopyPasteboard()`: where Trellis's own Copy commands write (a `<code-block>`'s Copy button). Unset, it's the general pasteboard, as before. An app can send them to a board of its own, and a test to a `pasteboardWithUniqueName`, so the real Copy runs without the shared clipboard. Paste still reads the general pasteboard. Test code-block presses Copy into a private board. (not yet run on macOS)
- **Tests:** isolation-verdict is in two tests fixed in the source: isolation-verdict, with the directory it makes unreadable by chmod, runs in Linux's `make check`; isolation-verdict-nochmod, every other verdict and no permission change, runs there too and is the one Makefile.macos runs. A setup or cleanup step that fails is a FAIL, and running the chmod case as root fails instead of passing.
- **Fixed (GNUstep):** programs didn't link against the Debian packages of gnustep-base 1.31.1. `<image>` from an address (new in 0.23) uses NSURLSession, which that package's headers have and its library hasn't. It's looked up by name now. Without it an `<image>` with an address shows its placeholder, in the state `failed`, and one line in the log says why; files load. Test async-images. (GNUstep only)
- **Added (GNUstep; aimanager-next):** `keep-row="yes"` on `<window-header>`: a header with no items keeps its row, empty, where the header is a row inside the window (WinUITheme, the plain theme), so that a sidebar below it stays where it is between pages with and without buttons. Where the theme's title bar has the header, and on macOS, it changes nothing. Without it an empty header has no row, as before. Test header-keep-row.
- **Added (aimanager-next):** `--tr-link-decoration: underline | none`, which a theme's pack sets beside `--tr-link`: whether links are underlined, in a `<label>` and a rich `<textarea>`. Unset, nothing changes. An app reads it through `+[TRMarkupDocument builtinCustomProperties]`. On GNUstep a `<label>`'s link with an `href=` isn't underlined by itself (gnustep-gui leaves that out); with `underline` it is. Test link-decoration. (not yet run on macOS)
- **Fixed:** a tab that came to the front because the one before it was closed kept its attention dot. Test tab-parts. (not yet run on macOS)
- **Internal:** `-[TRTabView tr_parts]` (TRTabView+Internal.h): what a tab strip has in it, in reading order, with words, places and a press that does what a click does. Nothing feeds it to a screen reader yet. Trellis's strings have "Close %@", "New tab" and "needs attention" more. Test tab-parts. (not yet run on macOS)
- **Changed:** a `<virtual>` (and a `<table>` or `<outline>`) makes no rows while it has no width or height. It used to start 100 points square and make rows for that before its first layout. An item it's told to scroll to before then shows once it has a size. `wait-for-window="yes"`, or `TRVirtualBox.waitsForWindow`, also waits for the first window. Test virtual-late. (not yet run on macOS)
- **Added (aimanager-chat):** a row under a held mouse button stays while it's scrolled away, as the focused one does, so its release isn't lost. (not yet run on macOS)
- **Fixed:** `-scrollToItemAtIndex:position:` stopped short of the item when rows near it were another height than estimated. (not yet run on macOS)
- **Added (aimanager-chat):** a chat on `<virtual>`. `follow="end"` (`followsEnd`, `atEnd`, `-scrollToEnd`) opens at the end and stays there as rows come or grow, as a `<scroll>` does, until a scroll leaves it by more than 24 points. `keep-place="always"` (`keepsPlaceAtTop`) keeps the row at the top still when rows come in above it, also at the very top; a list without it shows them there, as before. Test virtual-follow. (not yet run on macOS)
- **Added (aimanager-chat):** `bind-expanded="path"` on a `<disclosure>` and a foldable `<row-list>`: open as the model says, and the user's change written there. In a `<virtual>`'s row the path is the item's, read before the row is measured, so what's open stays with its item through recycling and reloads. Test virtual-folds. (not yet run on macOS)
- **Fixed:** a fold the user opened in a `<virtual>`'s row didn't change the row's height until it was reloaded. (not yet run on macOS)
- **Added (performancedashboard):** `<outline>` takes `<table-column>`s in place of its `<template>`: a header, widths that can be dragged and kept with `autosave=`, and the indent and chevron in the first column. Test outline. (not yet run on macOS)
- **Added (performancedashboard):** an `<outline>` with columns sorts as a `<table>` does, the items under each parent among themselves. `sort-first="descending"` on a `<table-column>`, in both, makes its first click begin with the largest. `selection-fallback="parent"` on an `<outline>` selects the nearest item around the selected one when that goes away. Test outline. (not yet run on macOS)
- **Added (aimanager-web):** `reorder-action="moved:"` on a `<table>` with `key=`: a person moves its rows with the mouse, or with Option (Alt) and an arrow, as in a `<virtual>`; the app changes its model. On a table that sorts (`sort-key=`, `sort=` or `sorts=`) it's a load error. In an `<outline>` too, a row moved from the keyboard now stays in sight. Test drag. (not yet run on macOS)
- **Added (aimanager-web):** `edit-on="double-click"` on a `<table-column>` edits its cell's `<label editable="in-place">` on a double click, on F2, or from `-[TRTableView editRowWithKey:column:]`; a single click still selects the row, and the table has the keyboard afterwards. `open-action="visit:"` on a `<table-column>` is sent for a double click in that column in place of the table's `action=`, with the column in `clickedColumn`. A table with neither works as before. In an `<outline>`'s columns both are load errors for now. Test table-edit. (not yet run on macOS)
- **Added (mail-client):** `open-action="open:"` on `<list-row>`: a double click, Return or Enter sends it, once, with the row as the sender. A single click and Space still send `action=`, and the second click of a double click doesn't send it again. Without `action=` a click only gives the row the keyboard. VoiceOver has it as the row's Open action. A load error on any other element. Test open-action. (not yet run on macOS)
- **Fixed (GNUstep):** Return on a `<list-row action=>` that has the keyboard pressed the window's default button instead: it goes to the row now. Test open-action.
- **Fixed (GNUstep):** a second click less than 50 ms after the first one's release sent a row's `action=` twice, at its press and at its release. Test open-action.
- **Added (mail-client, workforce):** `selection="single|multiple"` with `selection-action="picked:"` on `<virtual>` and `<row-list>`: their `<list-row>`s are selected as a `<table>`'s rows are, by the same code. A click selects a row; Shift-click, a click with the shortcut key, Shift and the arrows, Space and Select All choose several; Up, Down, Home, End and the page keys move, over headings and hidden rows, to rows a `<virtual>` hasn't built too; Escape selects none. The selection is kept by key through a reload, and a selected row has the pack's `selected` look. The list is one Tab stop. `tr_selectedKeys` and `tr_selectedKey` on the list's view (TRListSelection.h). VoiceOver hears which rows are selected. Load errors for rows that no key names. Test list-selection. (not yet run on macOS)
- **Changed:** Return held down on a `<table>` row opens it once, as on a `<list-row open-action=>`; it opened again at every repeat. Tests list-selection, open-action. (not yet run on macOS)
- **Changed:** `[sender tr_actionArgument]` of a `<list-row action=>` without `arg=` is its `data-key=`, else its list's key, as for everything else that can be pressed. It was nil. (not yet run on macOS)
- **Changed:** a disabled `<list-row>` is off itself: a click, a double click and Return do nothing on it, the keyboard passes it, and in a list with `selection=` it can't be selected by the user. Before, `disabled=` and `bind-enabled=` on a row, or on a box around it, only turned off the controls in it, and the row's `action=` was still sent. To keep the row working, disable the controls and not the row. Test disabled-row. (not yet run on macOS)
- **Added:** `layout="grid"` with `axis="horizontal"` on `<virtual>`, SwiftUI's `LazyHGrid`: several rows, as `grid-template-rows` says, that run from left to right. Items fill a column from the top, then the next; only those near are built. It was a load error. Test virtual-hgrid. (not yet run on macOS)
- **Added:** `-virtualBox:canSelectItemAtIndex:`, for a `<virtual selection=>` with a data source of its own: which rows the arrows, a Shift range and Select All pass over, built or not. With `items=` the template's `disabled=` and `bind-enabled=` say it. Test disabled-row. (not yet run on macOS)
- **Fixed (0.14.8's known gap):** a `<field>` or `<textarea>` in a row of a `<virtual>`, `<table>` or `<each>` lost what was being typed when its list was read again. The text and the cursor stay now while the item comes back with the value it had when the typing began, a half-typed number too; so does an older text of the same edit, from an app that saves at every key and hears back late. Another value still shows at once; to keep the typing whatever comes, use `<label editable="in-place">`. If its objects are new, `bind-value=` writes the text to the new one. Needs `key=`, or the same objects. Password fields aren't covered: nothing of their text is kept elsewhere. Test field-rows. (not yet run on macOS)
- **Added (GNUstep; workforce):** `-tr-divider-color` and `-tr-divider-active-color` in a `<split>`'s style: the dividers' line, and the one divider that is dragged or moved with the keyboard. The keyboard's shows once a key is used, not when a window opens. A split without them looks as before. On macOS they load and do nothing yet. Test divider-style.
- **Added (workforce):** `TRPopover.anchorRect`, a rectangle in the anchor view: a list of completions at the word being typed in a text view. It goes to the other side, or further left, where the screen has no room, and closes when the rectangle is scrolled out of sight. docs/agents.md section 5 shows it. Test popover-rect. (not yet run on macOS)
- **Changed:** every `<popover>` follows its anchor when a scroll view it's in scrolls; it was left behind where it opened. There's no switch to get that back: close it from your own scroll observer if it shouldn't move. Test popover-rect. (not yet run on macOS)
- **Changed:** a `<popover>` whose anchor is a text view or a `<textarea>` closes when that ends editing, as with a field. (not yet run on macOS)
- **Changed:** when the item of an `<each>` row whose label is being edited is removed, or without `key=` replaced by another object, nothing is sent, as in a `<table>` or a `<virtual>` since 0.14.8. It sent its action from a row that was going, which an app that looks up the row's place took for the next item. An `<if>` that hides a label being edited still saves it. Test edit-rows. (not yet run on macOS)
- **Added (GNUstep):** `calendar="popover"` and `calendar="inline"` on `<date-picker>`: a month to pick a day from, opened from the field or in the page, by mouse and keyboard. docs/agents.md section 5. On macOS it shows the plain field for now. Test date-calendar.
- **Changed:** `open-action` is an attribute of its own: an app that registered a prop with that name has to rename it.
- **Faster (GNUstep, aimanager-chat):** resizing a window with a long `<scroll scrollbar="auto">`, under a theme whose scroll bars take up room: 300 chat messages take 59 ms a step instead of 72 (62 in 0.13.3). Content at least twice as tall as the room is laid out once a step, not twice, and whether it still needs its scroll bar is checked in full when the resizing stops. So if the content fits only at the width without the bar (an `@container` rule that shortens it there), the bar can stay until then. A bar that's needed still shows at once. Test scroll-rest.
- **Tests:** each-order times its 1,000 and 2,000 items turn about and takes the best of 60 rounds, so other work on the machine no longer fails it. The limit is the same.
- **Added (aimanager-chat):** `-virtualBox:objectForItemAtIndex:`, for a `<virtual>` with a data source of its own: the object the `bind-*=` in an item's template read and write, as with `items=`. So a fold's `bind-expanded=`, a checkbox or a field works in rows that are partly built in code. Without it nothing changes. Without keys, a row being typed in is looked for from where it was, so a reload of a long list asks for few objects. Test virtual-objects. (not yet run on macOS)

## Unreleased (0.22)

- **Added (cocoaterminal):** `size-window="height"` on the document's root element, or `TRBoxView.sizesWindowHeight`: the window is as tall as its content, and follows it with the top edge kept. It waits while the size is being dragged. Test size-window.
- **Added (aimanager-next):** `+[TRContextMenu openMenu:fromView:]` and `+openMenu:atPoint:inView:` open a menu from code: below, or above when there's no room, whole on the screen, and worked by keys. `+menuWithIdentifier:forView:owner:argument:` makes one from a `<menu>`. Test open-menu.
- **Changed:** the context menu a key opens stays whole on the screen too, and a `<menu>` that no element names is held to the page's allowed actions when it's loaded.
- **Added (aimanager-next, mail-client):** `visible-action="loadMore:"` on any element: the owner hears when it comes into sight in its `<scroll>`, `<virtual>`, `<table>` or `<outline>`, once until it has left it again. `visible-margin="400px"` counts it sooner. Test visible-action.
- **Added (aimanager-next):** `bind-scroll="path"` on `<scroll>` and `<virtual>`: the place is kept in the model, and gone back to, by row in a list with `key=`. Test visible-action.
- **Changed:** `visible-action` and `visible-margin` are attributes every element takes now: an app that registered a prop of either name has to rename it.
- **Added (cocoaterminal, password-manager, aimanager-next):** conditions in the yes/no bindings: `<if test="count > 3 and kind != 'card'">`, and the same in `bind-hidden=`, `bind-enabled=`, `bind-class=` and `bind-state=`. Comparisons, `and`, `or`, `not` and brackets; no arithmetic and no calls. `lt`, `le`, `gt` and `ge` can be written for the signs. Each path named is followed. Tests binding-test, binding-conditions.
- **Changed:** a `bind-hidden=` that isn't a key path or a condition (`bind-hidden="a b"`) is a load error with the column, and lint's. It was silently false before. The wording of the errors for the other four changed too.
- **Less memory:** a loaded box, label or control no longer costs an extra 6.7 KB on GNUstep. A view's element and document were its associated objects, and libobjc2 gives each object that has one a class of its own. They're in its `TRNode` now, and are associated only while the view is in no box. (not yet run on macOS) A laid out `<row>` with one label takes 14 KB instead of 28, with five labels 39 instead of 80. How long they're kept hasn't changed. Tests source-lifetime, footprint.
- **Less memory:** a bare `TRBoxView` takes 4.4 KB instead of 6.7, and a `<row>` with one label 26.7 KB instead of 35.6 (Linux, libobjc2). A box makes its four view tables, and a style its right-to-left half, when they're first needed, and a document loaded without options no longer gets an empty association (6.7 KB). Test footprint holds the figures under a ceiling.
- **Docs:** docs/api.md lists a known limit on GNUstep/X11: files can't be dragged to or from another application.
- **Fixed:** a `keep="yes"` view was still styled by the old version's rules after `+replaceBox:withDocument:` when a class, a state or the theme changed later, and kept that whole document in memory. It's the new version's from the swap on. Test swap. (not yet run on macOS)
- **Fixed:** an `<outline>` whose open item got new children raised an exception when the list was reloaded again in the same turn (another item opened, say): a row's layout ran the pending reload in the middle of the list's own. A list now finishes placing its rows first. Test outline. (not yet run on macOS)

## Unreleased (0.21)

- **Added:** `transform: rotate(5deg) scale(1.05)` with `transform-origin`, in styles, `transition`, `@keyframes`, `@starting-style` and `-animate:changes:completion:`. It's paint only: the layout, the mouse and the keyboard go by where the view is. A view with one is drawn above all the others in its tree; lint `transform-covers` says when that covers a later sibling. docs/agents.md section 5. Test transform.
- **Added:** `-tr-spring` and `-tr-spring(0.3)` wherever a curve goes: `transition`, `animation`, `-animate:changes:completion:`, `-tr-layout-transition` and the packs' `--tr-motion-curve`. The number is the bounce. The time written is when it's over. A painted value sent elsewhere on its way keeps its speed. docs/agents.md section 5. Test spring.
- **Changed:** in `-animate:changes:completion:`, a `cubic-bezier()` that goes past its end now does so for a view that grows into another by `view-transition-name`. It stopped at the end before.
- **Added:** `-tr-content-transition: numeric 250ms` on a `<label>`: when its number changes, the digits that differ roll, up when it grew and down when it shrank. The value, the size and the accessible text are new at once. docs/agents.md section 5. Test rolling-numbers.
- **Added:** `action=` on `<row>`, `<column>`, `<box>`, `<label>`, `<text>` and `<image>`: a click, Space or Return sends it. The element is a Tab stop with a focus ring and a button to assistive apps. `bind-enabled=` and `disabled` hold it. docs/agents.md section 3. Test press.
- **Added:** `long-press-action=` with `long-press-title=` on the same elements: held for half a second, Option-Return, or its item in the context menu.
- **Added:** `<swipe-actions edge="trailing">` in a row: its buttons show when the row is pulled aside by two fingers or by dragging, and are in the row's context menu. `NSView.tr_accessibilityActions` lists them with the long press.
- **Added:** `<virtual axis="horizontal">` (`TRVirtualBox.scrollsHorizontally`): a list that runs from left to right and builds only what shows. Left, Right, Home, End and the page keys scroll it; a wheel turned up or down scrolls the page around it. No section headers, no grids, and the first item is at the left in a right-to-left app too. Lint warns when it has no height, and about `dir="rtl"` on it. Test virtual-across.
- **Added:** a row dragged to the left or right edge of such a list (`reorder-action=`) scrolls it.
- **Changed:** `swipe-actions` is a built-in element name now: an app that registered an element with it has to rename it.
- **Changed:** `action=` on a `<label>`, `<text>` or `<image>` was taken and never sent. It's sent now. On a label with an icon or with formatted text it still does nothing, and lint says so: put it on a `<box>` around it. A label edited in place keeps its own `action=`.

## Unreleased (0.20)

- **Added:** drag and drop within a window. `drag-action="dragged:"` on a `<button>`, `<row>`, `<column>` or `<box>` sends a `TRDrag` as a drag begins, changes, ends or is cancelled, with the element's argument, the point in the window and the modifier keys. `draggable="card"` gives an element a kind, and `drop-action="dropped:" drop-types="card"` on another takes it. `reorder-action="moved:"` on an `<each>`, `<virtual>` or `<outline>` with `key=` lets a person move its rows with the mouse, or with Option (Alt) and an arrow; the app changes its model. A drag starts 4 points from the press, and then no click is sent. Escape cancels it, and so does its element or row going away. trellis-lint: `drag`. docs/agents.md, "Dragging". Test drag.
- **Added:** `<stepper min= max= step=>` and `<color-well>`, with `bind-value=` (a number on the step, an NSColor), `bind-enabled=` and `action=`. Under GNUstep they take the keyboard, which its own don't: the arrows, Home and End step a stepper, and Space or Return opens the colour panel. trellis-lint: `stepper`. Test value-controls.
- **Added:** `<date-picker show="date|time|date-time" min= max=>` with `bind-value=` (an NSDate). It's NSDatePicker on macOS. GNUstep's only shows a date, so there it's Trellis's own: a part each for day, month, year, hour and minute in the locale's order, stepped by the arrows and typed into. Packs style it with `<kind element="date-picker">` `default`, `part` and `part-active`. docs/agents.md section 5. Test date-picker.
- **Added:** `<popover keyboard="yes">` holds controls: showing it puts the keyboard in its first text field or control, Tab stays inside, Escape or a click elsewhere closes it, and the keyboard goes back where it was. It follows its content's height. In code, `takesKeyboard`. Without the attribute nothing changes. docs/agents.md section 5. Test popover-keyboard.
- **Added:** `background: linear-gradient(...)` on boxes, roles and scrolls: angles, `to` sides and corners, stops in % or px, and `var()`. `background-color` shows under it. Other gradients, layers and `url()` are now lint errors; they drew nothing before too.
- **Added:** `background: -tr-material(sidebar)` (window, content, sidebar, inspector, header, card, popover): the look is the pack's, from `<kind element="material">`, which can be a colour, a gradient or the theme's own surface. A plain colour without one. No blur. docs/agents.md section 5. Test gradients.
- **Added:** `<image src="https://...">` and `<image bind-src="photo">` (an address, a path or an NSURL), fetched and decoded off the main thread, with `placeholder=`, `:state(loading)` and `:state(failed)`. Views that want the same picture share one request, and the ones used last are kept, up to 32 MB of pixels. https addresses are off until `TRLoadOptions.loadsRemoteImages` is set. docs/agents.md section 5. Test async-images.
- **Changed:** an `<image src=>` with an address other than https or file is a load error. It drew nothing before.
- **Changed:** `stepper`, `color-well` and `date-picker` are built-in element names now: an app that registered an element with one of them has to rename it.
- **Added:** `key="path"` on a `<virtual items=>`: a reload keeps each item's view, focus and place, as with a data source's `-virtualBox:keyForItemAtIndex:`.
- **Changed:** `drag-action`, `draggable`, `drop-action` and `drop-types` are attributes every element takes now: an app that registered a prop of one of those names has to rename it. Trellis sets the states `dragging` and `drop-target` itself.

## Unreleased (0.19)

- **Added:** docs/upgrading.md: from 0.14 to 0.19, what to change and what behaves differently.
- **Added:** `<outline items="folders" children="children" key="path">`: a tree with rows that open and close, only the visible ones built. `bind-expanded="open"` keeps the open items' keys in the model, as an NSSet or an NSArray. Selection, the keyboard and `action=` are `<table>`'s; Right opens and Left closes. A pack sets the indent and the disclosure's look. trellis-lint: `outline`. docs/agents.md section 5. Test outline.
- **Added:** `position: sticky; top: 0` on the root of a `<template>` in a `<virtual>` or an `<outline>`: its items are section headers. The one over the rows that show stays at the top until the next pushes it out; in an `<outline>`, that's the top-level rows. Anywhere else it's still an error, which says where it works. docs/agents.md section 5. Test sticky-headers.
- **Added:** `<nav-stack bind-path="path" page="kind">` with `<nav-page name="project" bind-title="name">`s: pages that slide over one another, from the model's array of what's open, with a bar that has a way back. A covered page keeps its views; a popped one is freed. Alt+Left (Command+[ on macOS) goes back. trellis-lint: `nav-stack`. docs/agents.md section 5. Test nav-stack.
- **Changed:** `outline`, `nav-stack` and `nav-page` are built-in element names now: an app that registered an element with one of them has to rename it.

## Unreleased (0.18)

- **Fixed:** on macOS, the library had no `TRPaneSheet`: Makefile.macos didn't list it. `make check` compares the two makefiles' sources now (scripts/check-sources.sh).
- **Fixed:** on macOS, `:focus` and `bind-focus=` follow a move of the keyboard made by code at the end of the turn, as under GNUstep. Test focus.
- **Added:** `:focus` and `:focus-within` at the end of a selector: the element with the keyboard, and those around it. `bind-focus="path"`: the model's value is the id of the element that has the keyboard; setting it moves the keyboard, and it follows the person. docs/agents.md, "Keyboard focus". Test focus.
- **Changed:** `bind-focus` is an attribute every element takes now, and `focus` a state Trellis sets itself: an app with a prop `bind-focus`, or `bind-state="focus: ..."`, has to rename it.
- **Added:** `tooltip="..."` and `bind-tooltip="path"` on any element; in code `tr_toolTip` (`trellisToolTip`) on any view. It covers the view whatever its size becomes: under gnustep-gui `-setToolTip:` covers only the size the view had when it was set. docs/agents.md, "Tooltips". Test tooltip.
- **Changed:** `tooltip` and `bind-tooltip` are attributes every element takes now: an app that registered a prop of either name has to rename it. The tooltips Trellis gives itself (table headings, `<tokens>`, the header's icon buttons) are read with `tr_toolTip`, not `-toolTip`.
- **Changed:** an `<action-bar>` command with both a title and `tooltip=` shows the tooltip. It showed the title.
- **Fixed:** a `<slider>` with two or more marks with a tooltip kept some of the old ones when its marks or size changed.
- **Added:** context menus: `<menu id="rowMenu">` with `<item>`s, and `menu="rowMenu"` on any element. A right click opens it (a Ctrl-click too on macOS), and so does the Menu key or Shift+F10. The action's argument is the element's or the clicked row's key. trellis-lint: `menu`. docs/agents.md, "Context menus". Test context-menu.
- **Changed:** `menu` is a built-in element name and an attribute every element takes now: an app that registered an element `menu`, or a prop of that name, has to rename it.
- **Added:** `key="s"` on a `<button>`: a keyboard shortcut, with Command unless it's `return`, `escape` or a function key; `shift+`, `alt+` and `command+` add those. In a `<window-header>` and an `<action-bar>` (under More too) as well. trellis-lint: `key`. docs/agents.md, "Shortcuts". Test button-key.
- **Behaviour change:** a hidden button, or one in a hidden box, no longer acts on its key equivalent under GNUstep, as on macOS. So Return and Escape don't press a hidden primary or cancel button.
- **Behaviour change:** Trellis makes a button the window's default under GNUstep only if its key is Return alone, not `command+return`. A plain Return can still press one there, when no view takes the key: gnustep-gui's window tries an unused key again with Command (docs/upgrading.md, 0.18). Test button-key.
- **Fixed:** the key equivalent of a button in a `<window-header>` worked only with `header-items="native"`: the toolbar isn't in the content view, which is all that's asked for keys. Tests button-key, header.

## Unreleased (0.17)

- **Added:** container query units: `cqw`, `cqh`, `cqi`, `cqb`, `cqmin` and `cqmax` in any length, `calc()` and `clamp()` too. A container sized by its own content in them stops after 8 passes and is logged once. trellis-lint: `container-units`. docs/agents.md section 3. Tests container-units.
- **Added:** `layout-action="chartPlaced:"` on any element: the owner hears when a layout gave it another frame. One message a turn, after the layout; an action that keeps changing its own frame ends after 4 rounds. trellis-lint checks the method with `--owner`. docs/agents.md section 5. Test layout-action.
- **Changed:** `layout-action` is an attribute every element takes now: an app that registered a prop of that name has to rename it.
- **Added:** `subgrid` for `grid-template-columns` and `grid-template-rows`: a grid's child grid shares its tracks, so labels and fields line up across groups. 18 of 23 web-platform cases that were skipped pass; the other 5 fail in plain grids too (Tests/Conformance/known-gaps.json). docs/agents.md section 3. Test subgrid.
- **Added:** anchor positioning: `anchor-name`, `position-anchor`, `position-area`, `anchor()`, `anchor-size()` and `position-try-fallbacks` place an absolutely positioned element by another one, and on its other side when there's no room. trellis-lint: `anchor-name`. docs/agents.md section 3. Tests anchor (engine and view).
- **Added:** `scroll-action="pageScrolled:"` on `<scroll>` and `<virtual>`: the owner hears, once a turn, when it's scrolled, resized or its content is. `trellisScrollOffset` (from the leading edge; settable) and `trellisMaximumScrollOffset` on both; `-currentIdentifierAmong:` and `-scrollToIdentifier:position:` on a `<scroll>`. New header TRScrolling.h. trellis-lint checks the method with `--owner`. docs/agents.md section 5. Test scroll-action.
- **Added:** docs/swiftui-parity.md: each SwiftUI concept with its Trellis markup, and the gaps. `make check` lints every example (scripts/check-parity-doc.sh); test parity-doc loads them.

## Unreleased (0.16)

- **Added:** CSS `transition` (and its four longhands): colours, `opacity`, `border-radius` and `outline-color` go from one style to the next, whatever changed it (a class, `:hover`, `bind-state=`, a container query, code). On a width, height, margin, padding, gap or inset the box glides to its new frame, and what moves with it goes along. Curves: `linear`, `ease`, `ease-in`, `ease-out`, `ease-in-out`, `cubic-bezier()`. trellis-lint: `transition`. docs/agents.md section 3. Test transition.
- **Added:** `@starting-style { .toast { opacity: 0 } }`: what a view that comes, or is shown again, starts its transition from. trellis-lint: `transition`. Test transition.
- **Added:** `-[TRBoxView animate:changes:completion:]`: animates what a block changes, colours and places, without a `transition` in the styles. docs/agents.md section 3. Test animate-changes.
- **Added:** `@keyframes` and `animation` (with its longhands): colours, `opacity` and radii, on boxes and on text. No timer runs for an animation nobody sees. trellis-lint: `animation`. docs/agents.md section 3. Test keyframes.
- **Added:** `color(srgb r g b / a)` as a colour.
- **Behaviour change:** `-tr-layout-transition` works in a `<scroll>`. What's in one used to jump there; it glides now, as anywhere else. Test transition.
- **Added:** `view-transition-name` (a name, or `auto`), for `-animate:changes:completion:`: a view that comes fades in, one that leaves fades out, and one that another takes the name of grows into it. trellis-lint: `transition-name`. docs/agents.md section 3. Test named-motion.
- **Added:** motion tokens: `--tr-motion-fast` (120ms), `--tr-motion` (200ms), `--tr-motion-slow` (240ms) and `--tr-motion-curve` (`ease-out`). A pack's `<theme-tokens>` can set them; disclosures, folded panes and pane sheets take their times from them (the defaults are what they were). `-animate:changes:completion:` takes them in `var()`. docs/design-roles.md. Test motion-tokens.
- **Changed:** a layout that moves nothing (a label's new text of the same size) no longer cuts a glide short.

## Unreleased (0.15)

- **Added (Daniel #14906):** state from the data context on any element. `bind-class="unread: thread.unread; busy: !idle"` puts classes on and off; `bind-state="picked: isPicked"` sets a named state that the stylesheet matches with `:state(picked)`, per row in a `<virtual>` too; `bind-enabled="!sending"` enables a control or a container's controls, and on again leaves one that `disabled=` or the app turned off as it was. trellis-lint checks them (`binding`, and `state-unset` for a `:state()` nothing sets). docs/agents.md section 5; limits in docs/api.md. Test bind-state; trellis-gui-bench times 200 bound views (`bound.`, `state.`, `class.`).
- `bind-class=`, `bind-var=`, `<if>` and `<each>` changes are taken up together at the end of the turn of the run loop, each view restyled once; a layout, a draw or `+[TRLoader applyPendingBindings]` takes them up sooner. A load reads the first values before it builds the views, so they're styled once. Test coalesce.
- **Faster:** a box finds a subview's node where it found the last one, in place of a scan of all of them: 200 labels in a column load in about 10 ms (17 before).
- **Added:** two-way bindings: `bind-value="draft.subject"` on fields, textareas, tokens, checkboxes, radio buttons, switches, sliders, popups and segmented controls shows the data context's value and writes the user's changes back, through KVC validation; `<item value=>` and `<radio value=>` say what a choice writes. A refused value isn't written: the control matches `:state(invalid)` and an `<entry-row>` shows the error. `action=` is sent after the write, and the field's delegate stays the app's. docs/agents.md section 5. Test bind-value; trellis-gui-bench `field.`, `value.`.
- **Added:** `bind-var="--fill: job.percent; --tint: job.colour"` sets custom properties from the data context on any element, per row in a `<virtual>` too, for `var()` in its styles and its content's. Numbers go in as plain digits (`calc(var(--fill) * 1%)`), strings as they are, NSColors as CSS colours; a value that holds more than a value is dropped. Changes in a turn restyle once. trellis-lint warns of one no style uses (`var-unused`). docs/agents.md section 5. Test bind-var; trellis-gui-bench `vars.`.
- **Fixed:** after `-setTrellisClass:enabled:forSubview:` on something around a `<virtual>`, rows it had kept for reuse, and new rows of a list that was empty at the time, had the page's old classes. Test bind-var.
- **Added:** `<if test="path">` with `<else>`, and `<each items="path" key="path">`: views that come and go with the data context. They have no box of their own, so the box around lays their content out directly, and selectors see through them (`:first-child` counts the views there now). An `<each>` keeps the views, typed text and keyboard of items whose key stays, and builds only new ones. Changes in a turn make one update. trellis-lint: `region`, `each-key`. docs/agents.md section 5. Test if-each; trellis-gui-bench `each.`.
- **Added:** `<state name="open" type="boolean" default="no"/>` in a `<component>`, beside `<prop>`: values each use has of its own. The body's bindings read them by name, `bind-value=` writes them, and `+[TRLoader stateOfComponent:]` gives them to code (KVC and KVO). Kept by an `<each key=>` with its item and by `+replaceBox:withDocument:` with the use's id. trellis-lint: `component`, `row-state`. docs/agents.md section 5. Test component-state.
- **Changed:** a `<slot>` inside an `<if>` or `<each>` is an error when the library is registered: what was put in it never showed.
- **Fixed:** a component in a row: bindings in its body were given the row's item. Test component-state.
- **Fixed:** trellis-lint took a `<virtual template=>` that names a component (with `--schema`) for an error.
- **Changed:** `if`, `else` and `each` are built-in element names now: an app that registered one with TRElementRegistry has to rename it.
- **Changed:** `bind-class`, `bind-state`, `bind-enabled`, `bind-value` and `bind-var` are attributes every element takes now: an app that registered a prop of one of those names has to rename it.
- **Added:** `bind-class=` works in a `<template>`: each copy has its own classes.
- **Added:** `+[TRLoader loadFile:owner:options:error:]`: a file with a data context or a registry. Hot reload loads the changed file with the same options.
- **Fixed:** `+replaceBox:withDocument:` dropped a field's typed text (and other carried-over state) when the field's only binding was `bind-hidden=`. Only `bind=` and `items=` say the model has the value.
- **Fixed:** `-setTrellisClass:enabled:forSubview:` built a 140 KB character set at each call.
- **Fixed:** one `TRMarkupDocument` loaded more than once: a class or value from `bind-class=`, `bind-var=` or `-setTrellisClass:enabled:forSubview:` in one of the loads changed the others, or was lost. Each load has its own now, and starts with the classes the markup has, not those an earlier one was left with. Test load-twice.
- **Changed:** `+[TRLoader instantiateTemplate:ofDocument:owner:error:]` on a document loaded several times uses the first load's bound classes and values. It used the last one's.
- **Fixed:** a change of a bound class or value, or of a class from code, left what's shown outside the page's own views in its old style: the content of a `<popover>`, `<preview>`, `<dialog>` or `<toast>`, a `<window-header>`'s items and a split's hidden pane. An open pop-over fits its new content. Test hosted-restyle.
- **Faster:** an `<each>` whose items change order, or get one more, takes time by their number, not its square: about 7 ms for 2,000 rows (190 before). Test each-order.

## 0.14.12 (unreleased)

- **Fixed (fractional scale factors, aimanager-hub-2):** 0.14.11 put a tab area's groups on device pixels, but took the area's place in the window in device pixels as if it were points. At 1.5x, an area starting an odd number of pixels from the window's edge (beside a sidebar, or in a window of odd height) had every group edge half a pixel off; at 1.25x and 1.75x most offsets were off. The offset is now converted to points. Test tab-area N16, at an odd offset both ways. The scroll creep at 1.25x and 1.75x is a separate fault and remains.
- **Fixed:** a layout whose measure block throws now ends its trace span too.

## 0.14.11 (2027-01-01)

- **Fixed (GNUstep, fractional scale factors):** at 1.5x a chat's scroll position in a `<tab-area>` group crept a third of a point at each layout when a group beside it narrowed, a whole point after three. A group's edges now fall on device pixels, so at 1.5x the 1 pt gap between groups is one device pixel wider (4/3 pt). At 1x and 2x nothing changes. At 1.25x a smaller creep is still there. Test tab-area. (not yet run on macOS, where nothing changes)
- **Fixed (GNUstep):** a link in a wrapped `<label>` or `<text>` didn't take a click at some widths (16 of 180 in the test). Trellis lays the text out again to find the link, with Cocoa's padding of 2 beside the lines; GNUstep draws with none, so a line could break somewhere else. At the other widths the link's area was 2pt aside. Test link-widths. (GNUstep only)
- **Fixed:** in a `<rich-text>`, a click exactly between two letters of a link was lost: at 1x a tenth of the link in the test. Test link-widths. (not yet run on macOS)
- **Fixed (GNUstep, aimanager-next):** loading Trellis read the app's settings before its `main()`: three `+load` methods sent a message to AppKit classes, which ran `NSResponder`'s `+initialize`. An app that sets a damaged settings file aside first thing in `main()` was too late. They look the classes up by name now. Test settings-before-main. (not yet run on macOS)
- **Fixed (aimanager-hub-2):** a tree laid out inside a measure block whose own measure block threw left the outer tree going on with the inner one's pixel grid and layout stamp, if the measure block caught the exception: at a fractional inner scale, what the outer tree measured next was rounded to the inner one's pixels. They come back however the layout ends. Test free-root-fits.
- **Fixed (fractional scale factors, aimanager-hub-2):** at 1.25x and 1.75x a box that sizes itself, laid out again at the size it gave, could offer its text a device pixel less than the text took, and the text wrapped to a second line (about a quarter of the cases). Such a box's own width and height now go up to a whole device pixel; a size it's given stays as it was. Test free-root-fits.

## 0.14.10 (2027-01-01)

- **Fixed (GNUstep):** the focus ring Trellis lays over a button, an action row and the like stayed where it was when its view grew or moved because of a key, till the next key or click: a button whose title got longer had a ring round its first part. It goes along with each layout now, an animated one included. Test focus-ring-follows.
- **Fixed (GNUstep, aimanager-colleague-agent):** a `<segmented>`'s activating click still took no event within half a second as a click, on the segment under the press, even held and slid off. It follows the pointer as a button's activating click does since 0.14.8, with the segment pressed as the button: let go on another segment, or off the control, it isn't a click. Test activating-click. (not yet run on macOS)
- **Fixed (mail-client, cromatic-theme):** the hint in an empty `<field>`, search field, `<tokens>` or `<textarea>` was in the disabled-text colour whatever the theme wanted. It takes the theme's `placeholderTextColor`, a key in its System colour list, and looks as before under a theme without one. A disabled field's hint and an app's own `placeholderAttributedString` keep their colours. In styles the colour is `-tr-placeholder`. On macOS this changes `<textarea>` only, to AppKit's `placeholderTextColor`. Test placeholder-colour. (not yet run on macOS)
- **Faster (aimanager):** a rich label's link cursor rects came from a layout of the whole label for each link, made again at every scroll and resize of its window. They come from one layout a label now, over the same rectangles as `-rectForLinkAtRun:`: 100 labels with three links each, 21.5 ms before, 7.9 ms now. Test link-cursor-rects. (not yet run on macOS)

## 0.14.9 (2027-01-01)

- **Fixed (GNUstep, fractional scale factors, aimanager-next):** at 1.25x and 1.5x every view a layout places begins and ends on a whole device pixel. Frames were rounded to whole points, which fall between pixels there, so a view's edge row or column was mixed anew with what lay under it at each partial redraw, and lines and text edges were soft. Frames are now whole device pixels, not whole points, at those scales: a test that compares them with whole points has to allow for a pixel. At 1x and 2x, and on macOS, they are as before. A canvas's children and overlays keep whole points, so their size doesn't change with the zoom. Test whole-pixels. (not yet run on macOS)
- **Fixed (lint, fractional scale factors):** a line of one device pixel, 0.8 points at 1.25x, isn't reported as `collapsed`, and a text less than a point short isn't `clipped-text`. Test lint-targets. (not yet run on macOS)
- **Fixed (GNUstep, aimanager-next):** with only a small part of a box drawn again at its round corner, `-tr-hatch`'s stripes showed a few pixels outside the corner, at any scale, and stayed there. cairo does that with lines stroked inside a round clip; the stripes are filled areas now. Test hatch-clip. (not yet run on macOS)
- **Fixed (aimanager-next):** a tab that came to the front because its neighbour was closed kept its attention dot. Test tab-area (N4). (not yet run on macOS)


## 0.14.8 (2027-01-01)

- **Fixed (GNUstep, aimanager):** a button pressed from the keyboard (Return, Space, a key equivalent) turned the run loop for a tenth of a second while it showed pressed, so a timer or a delayed perform due then ran before the button's action. It waits without turning it now, and they run after the action. Test press-lost.
- **Fixed (GNUstep, aimanager):** the click that activates the app clicked its button even when the pointer was held past half a second and slid off before the release. With no release arriving, the pointer's real state decides now (read from X11 or Windows), looked at once and then every 0.1 s: still down, the press is followed; up, it clicks only if the pointer is over the button and was never seen off it. A move without the button counts as the release, by the same rule. Another press, a key, the window closing, the button hidden or disabled, or the app losing the focus ends it with no click, and a late release of a click already made is dropped (in that window, within a second). Where the state can't be read, it's as before: no release within half a second means it went during the activation, and the button clicks. Tried on GNOME Shell 48 with Xwayland (headless, a virtual pointer): the same results as 0.14.7, no release seen to go missing, so the lost-release paths are covered by the test alone. On Windows it builds and the full suite of one app passes, but that app's click test passes on 0.14.6 too, so the Windows pointer reading isn't shown at work yet. Test activating-click.
- **Fixed (mail-client):** `-tr_setRoleValues:` dropped the role element's own style: what its `style=` and the document's rules for its classes had set went back to the pack's at the first change, and a class set from code later started from the look before the change. The element's own now stays over the pack's look, as at load. Test role-prop-layout. (not yet run on macOS)
- **Fixed (GNUstep, PerformanceDashboard):** Trellis's tools, and apps that don't name libdispatch themselves, may not link on gnustep-base 1.32 (`undefined reference to dispatch_once`). Both libraries use libdispatch and name it now; only their Windows build did. (not yet run on macOS)
- **Fixed:** a name being edited in a list's row (`<label editable="in-place">`) could be sent for another item. In a `<virtual items=>`, a reload that moved the rows ended the edit and sent its action from whichever row now had that place. The row goes where its item goes now, and the edit goes on. The item is known by being the same object. Test edit-rows. (not yet run on macOS)
- **Fixed:** in a `<table>` with `key=`, each reload wiped what had been typed so far. A label being edited keeps its text now, whatever its `bind=` becomes; if the edit ends without a change, the newest text shows. (not yet run on macOS)
- **Changed:** when the item being edited is removed, or without `key=` replaced by another object, the edit ends and nothing is sent. It sent its action before, from a row that had gone or was another item's. What was typed is lost then; to keep it, give the `<table>` a `key=`, or read the label's text while it's edited (`-currentEditor`). A `<field>` in such a row ends the same way. (not yet run on macOS)
- **Fixed:** a `<table>` without `key=` whose items don't implement `NSCopying` threw while it was laid out. An item is its own key, and needs no copy now. (not yet run on macOS)
- **Tests:** headless-long-tmpdir counts only the gdnc it started, so another test's left running no longer fails it.
- **Known gap:** a plain `<field bind="name">` in a list's row still takes its item's value again at a reload, over what's being typed. Nothing goes to another item. Use `<label editable="in-place">` there, or hold the reload until the edit ends. (not yet run on macOS)

## 0.14.7 (2026-12-31)

- **Fixed (PerformanceDashboard):** a field that had the keyboard when its box was hidden (`bind-hidden=`, `hidden`, `display: none`) didn't get it back when the box showed again, and what was typed then was lost. It has it again, with its selection, unless something else has taken it since. Test hide-show. (not yet run on macOS)
- **Fixed (PerformanceDashboard):** a `<view type="NSTextView">` shrank to its text, one line, after an edit or when its box was hidden and shown, and grew past its box with a lot of it. One the layout gives a height, by its style or by stretching it, keeps that height: Trellis turns its `verticallyResizable` off, so an app that moves it into a scroll view of its own has to turn it on again. One the layout gives none sizes itself, as before. (not yet run on macOS)
- **Fixed (GNUstep, aimanager-next):** since 0.14.5, a window restored by its autosave name and then given a size with `-setContentSize:` went back to the restored size at the next document swap, where the theme shows the toolbar in the title bar (Adwaita). Trellis ended a toolbar's move that was never made. It ends one now only when libs-gui is moving the window. Test header-replace.
- **Fixed (aimanager):** the first document load, and each theme change, dropped the properties of its own an app had set with `+[TRMarkupDocument setBuiltinCustomProperties:]`. They stay now. Setting only its own names before the first load also left Trellis's built-in roles without the tokens they use; Trellis's are now always there under the app's. Test app-properties. (not yet run on macOS)
- **Changed:** a `--tr-` token an app gave another value with `+setBuiltinCustomProperties:` keeps it when a document loads or the theme changes. It went back to the theme's value before. To give it back to the theme, set the properties again without that token: it has the theme's value at once, and follows later themes. (not yet run on macOS)

## 0.14.6 (2026-12-31)

- **Fixed (GNUstep, aimanager; since 0.14.5):** a label an app made selectable (`setSelectable: YES`) ran out of stack when the focus left it with its text selected. 0.14.5's change to drop an emptied label's text asked the cell for its `-stringValue`, which, while the label has its field editor, has the control validate and set the value again. The setters now say whether the value is empty. Test selectable-label.
- **Fixed:** `+[TRLoader instantiateTemplate:ofDocument:owner:error:]` ignored its owner, so a button or switch in the copy had an action and no target. The owner is their target now, as in a loaded document. Ids in a template still aren't outlets. Without an owner, or with one that doesn't answer all of the template's actions (logged), they go up the responder chain as before; so do the rows of a `<virtual>`. Test template-owner. (not yet run on macOS)
- **Fixed (GNUstep, themes with overlay scrollers such as Adwaita):** a `<scroll>` first laid out before it had a height kept its scroll bar for good, also with content that fits. Which kind of scroller the theme draws was settled then, from a content size of 0 x 0. It's settled now once the scroll has room (aimanager-chat). Test scroll-overlay.
- **Changed (GNUstep):** the focus ring shows only for keyboard focus, as in libadwaita and CSS's `:focus-visible`. Tab, Shift-Tab, or an arrow in a control that was clicked shows it; a click that moves the focus, or whose action does, hides it until then. A flat button's own ring does the same, and a theme's `-drawTrellisFocusRingForView:inFrame:view:` is asked only when a ring is due. Test focus-visible.
- **Faster (mail-client):** scrolled content and panes that changed in the same layout each had the whole window's key-view loop rebuilt; the outermost one being laid out now does it once, at its end. A box laid out alone, or in another window, rebuilds at once as before, and the order hasn't changed. Test key-view-loop.
- **Faster (mail-client):** a role prop that only changes how the role is painted (a `<list-row>`'s `selected`, where the pack changes its colours) laid out the whole tree the row is in. It asks for no layout now, as `-setStyleDeclarations:forSubview:` already did, also when a container condition matched at the last layout still does. A prop that changes a text, a size or a font lays out as before. Test role-prop-layout.
- **Added (password-manager):** a `<window-header>`'s search field with a `min-width` in px gets narrower, down to that width, before anything goes into the More menu. Until now only a theme's pack could allow that (`-tr-shrink-to`); with both, the wider one counts. In a theme's title bar row only. A field without a `min-width` keeps its width. Test header-min-width.
- **Changed:** a header search field that already has a `min-width` narrower than its width now shrinks to it in a small window; it kept its full width before. To keep that, take the `min-width` out or make it as wide as the field.
- **Fixed (GNUstep, password-manager):** the header's More button ("…") couldn't be reached with Tab, so in a small window what had gone into it was for the mouse only. It's a stop after the header's own items while it holds something. Opened from the keyboard, its menu is under the button, not at the mouse, and works by keys: arrows, Home, End, Return, Space, Escape, and Tab to go on. An app that handles keys itself can ask the focused button for `-trellisOpenOverflowMenu`, as with an action bar, and leave them to it while that isn't nil. Test header-min-width.
- **Fixed (GNUstep, password-manager):** Up and Down on a closed `<popup>` moved the hidden menu's highlight, so the keys seemed dead. They open it now, as Space does, with the current item highlighted; nothing changes until an item is chosen, and Escape closes it. While it's open the arrows pass over separators and disabled items, and Home and End work, as in a `kind="menu"` button. Test popup-arrows.
- **Fixed (GNUstep, password-manager):** a `<dialog>` without a text field opened with the keyboard nowhere: no ring, and Space did nothing. Its default (primary) button has it now, else the first enabled button in key-view order, which beside a destructive button is usually Cancel. Shown again, a dialog starts there again. Space now presses that button, so an app or test that pressed Space in such a dialog for another button needs a Tab first (Vault's keyboard walk did). A text field still comes first, and what the app focused itself (in `TRDialogWillShowNotification`, or the panel's `initialFirstResponder`) stays. Test dialog-focus.
- **Added (aimanager-next):** `showsOverflowCount` on `TRTabView` and `TRTabArea` (off by default): the button for the tabs that don't fit reads "3 more" in place of the three dots, so it can stand beside an app's own "…" menu. It's as wide as the longest number it may have to show, so the tabs don't move with the count; where one tab and the words don't both fit, it's the dots. Its menu's title says "3 more tabs". `overflowTitle` is what it reads. Test tab-view, part M (not yet run on macOS).
- **Fixed:** a `<table>` row kept the accent fill after another row was selected, so every row clicked stayed blue. Its style is added to what the row has, and an unselected row's never said it has no fill. Test table-fill, which reads the pixels. (not yet run on macOS)
- **Changed:** a `<progress spinner="yes">` turns under reduced motion too, as the platforms' own do. It stood still since it was added, which looks as if the work had stopped. Test progress-motion. (not yet run on macOS)
- **Tests:** escape-steps: Escape through the steps of a sheet, and a field's insertion point after a `<popover>` closes. Both already worked.
- **Changed (GNUstep; App Starter):** Return in a several-line text area types a new line in every window, as it did in a `<dialog>`. A form's primary button took it before. Control or Command with Return presses the primary from there. An app that sent with Return through the primary has to take `insertNewline:` in the text area's delegate. Test textarea-return.
- **Changed (GNUstep): Return in a window with more than one document.** Since 0.13.4 the first document with a Return button (`default="yes"`, a dialog's or form's primary) took every Return in its window, also one typed in another document or with the keyboard in none of them (AIManager sent answers that way). A document now takes Return only while the keyboard is inside it, unless it fills its window: it's the content view, or all there is in it. A dialog keeps Return in its own window. A Return button whose class has its own `-performKeyEquivalent:` is asked and may refuse (aimanager's, while a terminal in the page has the keyboard); others are clicked. Test return-documents.

## 0.14.5 (2026-12-31)

- **Fixed (macOS; trellis-conformance):** the AppKit library didn't compile on macOS from v0.13.4 to v0.14.4, so none of those releases could be built there. Shared code used names declared only for GNUstep (the id index, the click repairs, the segment drawing order, a key-loop protocol) and the canvas view's runtime import. `Tests/Scripts/cocoa-guards.py`, now in `make check`, fails when shared code leans on a GNUstep-only declaration. Three view tests compile on Cocoa now as well. The GUI suite hasn't run on macOS yet.
- **Faster (since v0.13.4):** a layout does less for views that need nothing. After each one, every box was asked for a shadow that spills past its parent, and every label for its alignment in case it reads right to left. A resize step of 300 chat entries takes 7% less than in v0.14.3 with the scroll bar always shown. What's drawn hasn't changed. Test placed-notes.
- **Release check:** `scripts/speed-against-release.sh` times a resize step with this checkout and with the last release, turn about, and fails when this one takes more than 1.05 times as long. Run it before a release (docs/building.md).
- **Security: a typed password no longer carries over to the next screen.** `+replaceBox:withDocument:` carried a `secure="yes"` field's text over by id like any other field's, so a lock screen whose password field had the same id came up already holding the password. The field starts empty now; a bound one follows the model as before. A half-typed password is lost when the screen is replaced under it. Test swap.
- **Security (GNUstep):** a label set to an empty value kept its last text in memory until it was next laid out and drawn, which in a closed dialog is never. It's dropped at once now. Test label-ellipsis.
- **Security:** layout kept the text of a password field as of the last layout, to see changes by and to measure with, so a password stayed in memory after its field was emptied in a closed dialog. It holds none of a secure field's text now. Test label-ellipsis.
- **Security (GNUstep):** after a document was replaced, or its box left the window, the window kept its first text field, and what was typed in it, as its `initialFirstResponder`. It lets go of it now, and the next document's field takes its place. An app's own choice is kept as before. Test launch-focus.
- **Checks (GNUstep):** a check of `make check-gui` that's killed at its time limit says so and gives its name (`FAIL binding: timed out after 60 s`). It printed nothing before, and only the exit code told. `scripts/run-headless.sh` prints the line for any command that `timeout` ends.
- **Fixed (GNUstep):** secondary text (`GrayText`, `-tr-secondary-text`, `--tr-muted`: captions, subtitles, dim labels) was too faint to read well where a theme gives no secondary colour of its own: 3.2:1 on the default theme's window. It was a side effect of 0.14 making that text dim at all (c3bf6f87), which took the theme's disabled text colour as it was. That colour is used now only if it reads at 4.5:1 on both the window and a view's background; else the text colour, as dim as it can be and still read. Such text is darker under the default theme than in 0.14.4. A theme's own secondary colour is left alone: Adwaita's is #828282, libadwaita's 55% dim (3.7:1 on its window), so under Adwaita this changes nothing. Test dim-contrast.
- **Added (aimanager-next):** a `TRTabArea`'s groups can stand apart and have round corners: `--tr-tab-group-gap` (1px, at most 24), `--tr-tab-group-radius` (0, at most 24) and `--tr-tab-group-behind` (what shows outside the corners; else `--tr-window`). The whole gap drags; a group alone or enlarged has none. The defaults draw as before. Test tab-area N14.
- **Added (aimanager-next, cromatic-theme):** `loneTabFillsStrip` on `TRTabView` and `TRTabArea` (off by default): a group's only tab is a title bar as wide as its strip, with the same close button, menu and drag. A theme that draws tabs hears the state `alone`. Test tab-area N15.
- **Fixed (mail-client):** a popup at its natural width was still cut ("Dock: Auto" drew as "Dock: ...") under a theme that draws it in a frame inside the button's own (Cromatica: 126pt of 129pt): the frame was taken for a narrowed popup. The button's own width decides now. Test popup-narrow, also at 2x.
- **Fixed (aimanager-next):** after a resize, a box could keep its views where the old width had them, buttons past its edge included, until something in it changed. It happened when a view beside it measures itself by laying out a tree of its own: that layout's stamp stayed in place of the outer one's, so what had been laid out before it looked unchanged and its frames weren't applied. Test nested-stamp.

## 0.14.4 (2026-12-31)

- **Faster (GNUstep, aimanager-chat; since v0.13.4):** a resize step of a long `<scroll scrollbar="auto">` under a theme with always-shown scroll bars laid its content out six times: at each layout once for nothing, once at the full width to see whether the bar is needed, and once beside it. It is three now: the first is gone, and the answer is kept while the content, the scroll's size and the containers around it are the same. 300 chat entries: 91 ms a step before, 73 now, 65 with `scrollbar="always"`. When the bar shows hasn't changed. Tests speed-ids (auto against always) and scroll-overlay (step by step over the fit line, in both directions).
- **Fixed (aimanager-chat):** each look for a link in a label with inline markup (a click on the label, and every link's cursor rectangle each time the window resets them, as scrolling does) left about 10 KB behind for good: 17 MB after scrolling through a long chat. Nothing is kept now. Test draw-leaks.
- **Fixed (aimanager-chat):** a label whose paragraphs are indented (a list) was measured without the indents. In a box that shrinks to its text it wrapped once more than measured, and its last line was cut off. Head, first-line and tail indents count now. Test text-measure.
- **Fixed (aimanager-chat):** `font-size` in `%`, `em` or `rem` on a label, a button, `<text>`, `<textarea>` or a `TRSurfaceStyle` was read as points: `115%` drew at 115 points. `%` and `em` are now of the size the text has without it, `rem` of the system font's. px and a plain number are points, as before. Test leaf-restyle.
- **Added (aimanager-next):** `-tabArea:layoutForDrop:` on `TRTabAreaDelegate`: the app's say on a drop's layout, for places with a least size that move their neighbours or fold into one. Asked for the mark when the place under the pointer changes, and once more at the drop, whose answer is used. nil, or no method, changes nothing. Test tab-area N12.
- **Added (aimanager-next):** `TRTabArea.outlinesFocusedGroup`: a line round the group in use, in the key window, in `--tr-tab-group-focus` (else the accent). And `-tabArea:didFocusGroup:`, sent when `focusedGroup` is another one. Off by default. Test tab-area N13.

- **Known limit (packaged GNUstep):** a gnustep-base built without its new KVO code (`GNUSTEP_BASE_HAVE_NEWKVO=0` in base.make, as in some 1.31.1 packages) throws NSUnknownKeyException from an app's setter when a document binds a key that doesn't exist below the object being replaced. The `binding` check-gui test fails there for that reason. Correct keys work. A gnustep-base built with the default setting has no such fault.

## 0.14.3 (2026-12-31)

- **Fixed:** v0.14.2 was built with the previous version: its VERSION file and GNUmakefile still said 0.14.1, so the library was installed as libTrellis.so.0.14.1. Test check-version.sh (make check) fails when VERSION, GNUmakefile and the newest CHANGELOG heading differ.
- **Fixed (GNUstep builds that animate a toolbar; aimanager-next):** where libs-gui moves a visible window over a fraction of a second as its toolbar comes or goes, replacing a document with a `<window-header>` made the window shrink by the toolbar and grow back in view, and at a scale factor left it a pixel shorter each time; at 2x a window with a frame autosave name came back shorter at every launch. Trellis read the window's frame while it was on its way. A header's toolbar now goes up and comes down at once, as it does on plain libs-gui, so one that appears or goes in a window on screen isn't animated either. `Tests/View/header-replace.m` also checks the height all the way through.
- **Fixed:** once an app had added a plain box, or a label, in front of a role's own parts (a `<list-row>`'s), `-tr_setRoleValues:` said YES and left some of the role's texts as they were, or wrote one into the app's label: the app's view was taken for the part. Only what the role was built with counts as one now. Test role-added-view.
- **Fixed (aimanager-next):** dragging a group's only tab beside another group in a `TRTabArea` marked half of that group as it was. Its old group goes with it and the others grow, so the tab landed in a larger place than the mark. The mark is now worked out on a copy of the layout and is exactly the new group. Test tab-area U3c.
- **Fixed (aimanager-next):** a `TRTabArea`'s drop mark went behind what it marks. A canvas whose child is dragged draws at every step, over the mark, and only the part of it over the tabs showed. What it lies on is now drawn whole at each step, the mark last. Test tab-area N7b.
- **Fixed (aimanager-next):** moving the pointer into a `TRTabView`'s tab strip could touch freed memory. GNUstep walks a window's tracking rects from a list that doesn't retain them, and laying the strip out on entry replaced the tooltips' rects during that walk. They're now replaced after the event. Test H in tab-view.
- **Fixed:** `TRTabView.m` used dispatch without including `<dispatch/dispatch.h>`, which gnustep-base 1.32 no longer pulls in.
- **Test harness:** two runs of `scripts/run-headless.sh` could be given one virtual display when they shared /tmp but not a network namespace (a sandbox), and the first to finish took the other's display along: a test that was killed that way said nothing. X's own lock file decides now. `scripts/check-run-headless.sh` tries that case too, and fails on any stray line the script prints while it waits for its display.
- **Test harness:** `make check` refuses code that walks a weak NSHashTable or NSMapTable other than by `allObjects`: gnustep-base up to 1.31.1 can crash on it. Trellis had no such walk. `scripts/check-weak-tables.py`.

## 0.14.2 (2026-12-31)

- **Fixed (GNUstep, mail-client; a v0.13.4 regression):** under a theme with a wide popup arrow and an inset title (Cromatica), a popup's title that fits was cut: "Dock: Auto" drew as "Dock: …". A popup as wide as its widest title, or wider, keeps the theme's own title area; only a narrower one ends its title before the arrow. `Tests/View/popup-narrow.m`.
- **Fixed (macOS):** Makefile.macos left out TRPaneSheet.m (since 0.13.5), and this release's TRSurfaceStyle.m and TRTabArea.m, so the macOS library didn't link with the new header and tab area. All three are built now. Test check-sources.sh (make check) fails when GNUmakefile and Makefile.macos list different sources.
- **Fixed:** `-setTrellisClass:enabled:forSubview:` on a view inside one copy of a `<template>` (a `<virtual>`'s row) changed the class for every other copy, and rows built later started with it. A class now belongs to the view it was set on; a class on the page around the list still reaches every row. Known limit: outside a template, two views loaded from one `TRMarkupDocument` object still share classes; parse the document once per view. Test row-class.
- **Fixed:** after `-setTrellisClass:enabled:forSubview:` on something around a `<virtual>`, rows it had put aside for reuse, and new rows of a list that was empty at the time, had the old classes' styles. Test virtual-restyle.
- **Faster:** a box finds a subview's node where it found the last one, in place of a copy and a scan of all of them on each call. Boxes with many subviews load and change faster. Test node-lookup.
- **Fixed:** a component in a `<virtual>`'s row or a `<table>`'s cell: `bind=`, `bind-hidden=` and `format=` in its body were given the row's item, so a `title` prop showed the item's `title`. They read the component's props and provided object again; what's in its slots reads the item. If an app relied on the old behaviour: a component's prop now wins over the item's key of the same name; to show the item's, put a bound label in a slot, or name the component itself as the `template=`, whose props come from the item. Test row-component.
- **Fixed (winuitheme; gnustep-base 1.32):** TRIcon.m and TRNotifications.m call `dispatch_once` without including `<dispatch/dispatch.h>`, which gnustep-base 1.32 no longer pulls in, so Trellis 0.14.0 and 0.14.1 didn't build there. Both include it now. Test check-dispatch-include.sh (make check) finds any source that uses libdispatch without the include.
- **Added (aimanager-next, cromatic-theme; Daniel's mockups, ask 14279):** `<window-header>` in a theme's title bar is one row. A theme window with `-setGSThemeTitlebarHeaderView:` (Adwaita's header bar, WinUI's extended title bar, Cromatica) takes the whole header as one view: `slot="start"` at the leading edge, `slot="center"` centred in the window, `slot="end"` and the primaries at the trailing edge, mirrored right to left. Empty space moves the window. A theme that says NO keeps today's toolbar.
- **Added:** a narrow bar gives way in steps, and nothing is dropped. With `header-search="auto"` the search field shrinks first (a pack's `-tr-shrink-to`), then folds to a Search button, then into the More menu; the tools go into the More menu; the primaries go icon-only, their titles kept as tooltips; the title truncates last. An end-group `kind="menu" icon="more"` hosts the overflow, so there's no second More button. `-naturalSize`, `-compactSize`, `-minimumSize` and `-minimumSizeKeepingPrimaries` are there for themes.
- **Added:** where the header went: `-[TRWindowHeader placement]` (None, Toolbar, Titlebar, TitleOnly) and `-searchPresentation` (Absent, Inline, Button, Overflow), right before the window is first shown, with `TRWindowHeaderPresentationDidChangeNotification`.
- **Added:** the keyboard follows the bar. Tab and Shift-Tab reach the search wherever it shows (field, button, the More menu's entry). Ctrl+K (`-showSearch:`) focuses an inline field or opens the folded one under its button; Escape closes it, and the field keeps its text. An icon-only More menu is named More. Keyboard focus moved by Tab scrolls into view, through nested scrolls; a click doesn't scroll.
- **Added (cromatic-theme):** `<kind element="header-button" name="search">` styles the folded search button, and `--tr-header-top-inset` keeps the bar's items out of a band at its top (a theme's resize band). Header-only kinds for the search field and view switchers (`header-field`, `header-view-switcher`).
- **Added (aimanager-next):** `TRSurfaceStyle` reads a pack's kind from code, for a view that draws its own text (a chat in one text view); the fallback pack has `message` kinds me, other, event, code and code-inline. Tokens `--tr-sidebar-selected` and `--tr-sidebar-selected-text` (winuitheme). `icon="pencil"`.
- **Changed (cromatic-theme):** a role pack written for a newer Trellis loads. An unknown property, an undefined `--tr-*` token, a component that isn't a role here, or an unknown role in `<inherit>` is skipped and logged once (`+[TRRolePack lastLoadSkipped]`), and `trellis-lint` warns (`pack-unknown`) rather than erroring; before, any of them made the whole pack fall back. A file that isn't well-formed, a `<kind>` or `<component>` without its names, an invalid value and an unknown element still fail the pack. Test pack-newer and the newer-pack lint fixture.
- **Known limits (Adwaita alpha27/28):** resizing the window can take the keyboard focus away from a field in the bar. That's a libs-gui bug, being fixed in the theme and libs-gui, and Trellis has no workaround. At 760 pt under Adwaita the More button still shows, so narrow windows in that theme reach the overflow sooner.
- **Added (aimanager-next's places, Daniel #14474 step 2):** `TRTabView` reorders by drag and keys (Shift with an arrow, Home or End) and saves its order (`layoutState`); Escape during a drag puts the tab back. `TRTabArea` (TRTabArea.h) holds tab groups side by side and nested: a tab dragged onto another group's strip joins it, onto a group's edge makes a new group there, with a mark of exactly the result; the shortcut modifier with Option and an arrow moves the tab by keys. `-tabAreaLayoutWillChange:` comes before every change (for Undo and Back with `restoreLayoutState:`), `-tabArea:shouldMoveTabWithIdentifier:toGroupOfTab:` can refuse a move, dividers stop at `minimumGroupSize`. A tab can open straight into a group or beside one (one will-change, one did-change). `zoomedTabIdentifier` enlarges one group and keeps the others alive. A drag that began outside the area (a canvas card, a list row) shows the same mark (`-showDropOfIdentifier:atWindowPoint:`, `-hideDrop`) and drops into a group or a new one (`-dropTabWithIdentifier:title:view:closable:atWindowPoint:`). Every tab's view stays alive through moves, splits, zoom and restores. Tests tab-area and tab-reorder (check-gui).
- **Added (aimanager-next, cromatic-theme):** how a tab looks, per tab (`TRTabAppearance`: a tint token, a leading badge, a trailing count, a trailing icon), attention (a dot until the tab is selected), a sole tab that hides the strip (a place without a tab; it can't be closed or dragged), and a view at the strip's end (`accessoryView`; in an area, `-tabArea:accessoryViewForGroup:`). Packs style tabs with the `--tr-tab-*` tokens (docs/design-roles.md). Test tab-area N1-N6.
- **Added (aimanager-next):** in an area, a group's only tab drags into another group (its group goes); a tab's double click, right-click menu and selection reach the delegate (`-tabView:didDoubleClickTabWithIdentifier:`, `-tabView:menuForTabWithIdentifier:`, and the same on TRTabAreaDelegate with `-tabArea:didSelectTabWithIdentifier:`); a middle click closes a tab as its close button does; tooltips per tab; `tintText`, `countTint` and `countText` on TRTabAppearance; colour tokens may carry a fallback (`"--tr-state-info, #1c71d8"`). `-tabView:willMoveTabWithIdentifier:` comes before a reorder (and `-tabView:didCancelMoveTabWithIdentifier:` closes it when a drag ends where it began or is cancelled; `didMove` still means the order changed), and an area sends will-change before a reorder and before a close from the strip, so every did-change has its will-change. Test tab-area N9.
- **Added (cromatic-theme):** a GNUstep theme can draw tabs: with `--tr-tab-theme-style: NAME` in the pack, a GSTheme implementing `-drawTrellisTabStyle:frame:state:view:` (TRThemeTab) draws each tab's background with its tint and state, and Trellis draws the title, badges, close button and dot over it. `--tr-tab-strip-gap` (4; 0 joins the selected tab to the content). A state tint's selected text takes `--tr-state-NAME-text`. Test tab-area N10.
- **Changed (aimanager-next):** the middle of a `TRTabArea` group takes a tab as its strip does, for a tab's own drag and for `-dropTabWithIdentifier:title:view:closable:atWindowPoint:`; the mark covers the whole group. It took nothing before. The outer quarter on each side still makes a new group, and a group whose strip is hidden still takes edges only.
- **Fixed:** `-[TRTabArea restoreLayoutState:]` keeps each group's saved selection; it re-selected the tab that had the keyboard. `-setFrame:` lays a TRTabArea out on GNUstep (it doesn't go through `-setFrameSize:` there), and an enlarged group is no longer laid out narrow first or re-added at each layout, which took it out of the window and lost the keyboard (test N8).
- **Fixed:** `-tr-pulse` kept its timer running, 30 wakeups a second, in a hidden tab, a window off screen and a miniaturized one. It now stops there and goes on by itself when it can be seen again. Test pulse-unseen.
- **Fixed:** each new value of a `min()`, `max()` or `clamp()` with a percentage (`width: min(50%, 301px)`, then `302px`, from code or `bind-var=`) was kept for good, and slowed the next one down: 9 µs for the first, 214 µs after 47,000. An expression now goes with the last style that has it. Test math-table.
- **Fixed:** the caches of parsed styles, parsed stylesheets and tinted icons have a limit that holds: the last 512, 64 and 256. On GNUstep each different style set from code (`width: 301px`, then `302px`) was kept for good, about 2.2 KB each. Test recent-cache.
- **Fixed:** trellis-gui-bench links on Windows (MinGW needs `-lpthread` for `clock_gettime`), and Trellis builds there without warnings: menu items are cast from the `id <NSMenuItem>` gnustep-gui gives, two sorts use a function (gnustep-base 1.32 marks the block ones as not portable), and what only Linux's notifications use is only built there. `+[TRNotifications post:clicked:]` no longer keeps a block it can't call on Windows.
- **Fixed (aimanager-next, aimanager-next-windows, aimanager-hub-2):** `+replaceBox:withDocument:` carried text, focus and scroll positions over by id inside `keep="yes"` views too. With the same id in two of an application's own fields there, one field's text landed in the other and the keyboard went to the first. A kept view, moved across or parked, now keeps its own, and the keyboard returns to the very view that had it with the cursor where it was. Test swap.

## 0.14.1 (2026-12-30)

On v0.14.0: apps' reports and small additions. Nothing removed or renamed.

- **Added (aimanager-chat):** code tokens `--tr-code-fill` and `--tr-mono-font-family`; inline `<code>` uses both, and a pack's own values come first. `<code-block>`: code as written (no wrapping or markup inside), on the code fill, with a Copy button. Role properties now reach parts inside a `<scroll>`.
- **Added (aimanager):** a text view that handles Ctrl+Left/Right or Ctrl+Home/End in its own `-keyDown:` can ask for them with `-tr_wantsKeyDownFirst:` (TRLoader.h). On GNUstep, Trellis otherwise sends those keys to the text view with the keyboard as word and document moves (`-doCommandBySelector:`), so its `-keyDown:` never sees them. For a text field, the field editor asks the field. Cocoa doesn't remap these keys. Test word-keys.
- **Added (cocoa-terminal):** `make install` writes `trellis.pc` and `trellis-engine.pc` to the installation domain's `Libraries/pkgconfig`, for CMake and other builds (docs/building.md). Test check-pkgconfig.sh (make check).
- **Fixed (password-manager's Vault; GNUstep at 1.25x to 2x):** a field's right edge was cut off when its row ended between two device pixels (a form 493.5 wide at 1.5x, a toolbar search field 217.5 wide at 2x). The pixel grid no longer rounds a box past its root's real edge when the box fits inside it, and a bezelled text field rounds as a box, not as text. Text still rounds up, so its last word isn't cut off. Tests round-within (make check) and field-edge-scale (check-gui at 1, 1.25, 1.5 and 2x).
- **Fixed (aimanager-chat):** the first load of a document could die with SIGILL when the fallback role pack had a component using a kind: building the pack asked for the active packs, which included the pack being built. Test fallback-recursion.
- **Fixed (aimanager-chat):** trellis-lint reported the same id in two `<component>`s of a pack as a duplicate. Each component is its own id scope.
- **Fixed (Workforce):** `scripts/env.sh` warned falsely when the toolchain's GNUstep folder is a symbolic link.
- **Test harness (aimanager-colleague-agent):** `scripts/run-headless.sh` lets Xvfb pick a free display (`-displayfd`), so runs started at the same moment no longer share one; without `-displayfd` it scans from :90 as before and takes a number only when the lock file names its own server. Displays now start from the lowest free number, and the script exports `TRELLIS_PRIVATE_DISPLAY` and `TRELLIS_XVFB_PID`; trellis-render accepts `:0` only when it is that display. Test check-run-headless.sh (check-gui).

## 0.14.0 (2026-12-30)

On v0.13.7: chat tabs for aimanager-next (#14185/#14190). The 0.14
header work (one-row header, search overflow) is not in this candidate.

- **Added (aimanager-next, Daniel #14470):** `TRTabView` (TRTabView.h), tabs inside a view, code API only (no markup element). Each tab holds an app view that stays in place, hidden when not selected, so a text view keeps its text, selection and scroll. Tabs share the width between `minimumTabWidth` and `maximumTabWidth`; what doesn't fit goes to an overflow menu listing every tab, and the selected tab always shows. Optional "+" (`showsAddButton`, `-tabViewAddTab:`). Closing asks the delegate (`-tabView:shouldCloseTabWithIdentifier:`), and a NO changes nothing; closing an inactive tab keeps the selection and the keyboard. The strip is one Tab stop: Left/Right (mirrored right to left), Home/End, Delete; the shortcut modifier with PageUp/PageDown from inside. Each tab remembers what had the keyboard in it. Drawn with the `--tr-*` tokens. Known limits: on GNUstep, hover follows the pointer within the strip only where the window sends mouse-moved events; no reordering, docking or saved layout yet. Test tab-view (380 pt; default theme and Adwaita in check-gui).
- **Fixed (Workforce; regressions since 0.13.3):** on GNUstep a `<scroll>` (and a virtual list) drew a background again, so scroll areas showed white on grey panels. The pixel clip view swapped in since 0.13.4 now keeps the scroll view's background setting. Separately, a label lost its class style in two cases since 0.13.4's restyle change. `-tr_applyLeafStyle:` with a colour alone put back the font from before the class's font-size. A template whose root is a label lost its style at its first layout in a box. A leaf style now changes the control's own look: what it names stays, and what it doesn't name is left as it is. Test leaf-restyle (default theme and Adwaita).
  **Visible change from 0.13.4 to 0.13.7:** a `<scroll>` that names no background shows what is under it again, the pane or the window, instead of white. To keep a scroll area white or another fill, give it a `background-color` (for example `var(--tr-surface)`).
- **Fixed (mail-client; GNUstep; from the 0.14 RC line, 815aece5 and a50183a5):** icons no longer pile up graphics contexts: Trellis's template tints and icon masks are shared per icon shape, and icon buttons, menu buttons, disclosure chevrons and view-switcher segments share one image per shape and size, so a theme that tints icons itself (Adwaita alpha27) keeps one tinted copy per shape, not two contexts per control. Known limit: `<action-bar>` button icons still get an image each. Test icon-contexts (default theme and Adwaita).
- **Tests:** APPEARANCE, INSPECTPARITY and RENDERTILES print trellis-render's exit status and last output lines when a render fails.
- **Test harness (from the 0.14 RC line):** check-gui's `TRELLIS_GUI_NOT_REQUIRED` (48f8de45): checks a gate names beforehand as not required on one configuration still run, their lines prefixed `[not required here: NAME]`, without changing the exit status; unset, every check counts. SCROLLQUERY prints its reason when trellis-render writes no JSON (b99f5bc3).
- **Tests:** speed-ids builds its labels with `TestLabel()`, so the view tests compile against gnustep-gui 0.32.0's headers again (`+[NSTextField labelWithString:]` isn't declared there; the test was broken that way since 0.13.4).
- **Tests (gnustep-gui 0.32.0):** keyboard-sweep and header-tab close their windows instead of only ordering them out, and segmented-height, split-rtl and split lay out with `-layoutTrellis` instead of AppKit's `-layoutSubtreeIfNeeded`. Two gnustep-gui 0.32.0 bugs crashed them, and both are fixed in gnustep-gui 0.33.0. In the first, a window with a toolbar that is released without `-close` leaves a dangling entry in NSToolbar's validation center. In the second, `-layoutSubtreeIfNeeded` crashes even with plain AppKit views. docs/known-issues.md describes both for apps.

## 0.13.7 (unreleased)

On v0.13.6: fixes only, for apps' reports. No new API.

- **Fixed (GNUstep, password-manager's Vault):** a virtual list whose auto-hiding scroller sat at the fit line could re-enter `-tile` until the stack ran out (at 1.25x and 1.5x, and on a short list's first layout off the pixel grid). A virtual list now hides and shows its auto-hiding scroller itself, and its decision assumes nothing about row heights. Known limit: rows that shrink to less than half their height when the scroller appears can leave the scroller shown until the next change; it recovers. Horizontal virtual lists are not supported.
- **Fixed (GNUstep, aimanager-next):** a `TRDialog` panel stayed put when its window moved in code (and when dragged, on gnustep-gui builds that don't move child windows). It now keeps its offset from its window's top-left, held on the screen's visible frame, follows the window it is shown over now, and keeps a move of the dialog itself. Where gnustep-gui already carries child windows on a drag, nothing moves it twice.
- **Fixed (aimanager-next):** hiding or showing a `<split>` pane saved the panes' sizes of that moment over the saved ones (`autosave=`): the starting sizes before the first layout, or sizes a small window had squeezed them to. Only a drag, the keyboard and `-setDividerPositions:` save now. Known limit: after a drag, squeezing the window and growing it again can leave a pane a point or two off until the next load; that isn't saved.

## 0.13.6 (2026-12-28)

On v0.13.5: fixes its empty-`<popup/>` regression, and adds a chat's scrolling for AIManager Next's Card Table.

- `TRSurfaceStyle` (TRSurfaceStyle.h): a pack's `<kind element= name=>` read from code (text colour, font, padding, background, border, corners, and `-drawInRect:inView:`, which hands `-tr-theme-style` to the theme), for a view that draws its own text; the fallback pack has `message` kinds `me`, `other`, `event`, `code` and `code-inline` (aimanager-next's chat, one text view). New tokens `--tr-sidebar-selected` and `--tr-sidebar-selected-text` (default: the highlight).
- `header-search="auto"` (pack): a `slot="center"` search field stays a field in a theme's header bar while it fits, becomes the search button below that, and then the primaries go icon-only (title as tooltip); `-minimumSize` on the bar. The toolbar keeps the field (adwaita).
- Fixed: `-invalidateSubview:` now clears the leaf's text-measure cache, so a change it doesn't key on (a button's image position) is measured afresh.
- `<window-header>` items take `slot="title"` (the window's title item, a theme's title plane), `slot="start"` (first, in markup order) and `slot="center"` (centred on the window), and a theme can take the whole header into its title bar as one view: a window answering `-setGSThemeTitlebarHeaderView:` gets the items laid out start, centre and end (mirrored right to left), which move the window when dragged on empty space, with each item's kind and slot, a control hit test, its natural size and a callback when that changes; a theme that says NO keeps the toolbar (Daniel, via deployment; aimanager-next's approved title bar).
- `icon="pencil"` (edit): a built-in icon, the theme's `document-edit-symbolic` when it has one, else Trellis's vector pencil. Card Table's Draw button used U+270E, which Windows' UI font lacks (aimanager-next).
- **Fixed (GNUstep, aimanager-next; a v0.13.5 regression):** a document with an empty `<popup/>` (one an app fills from code) failed to load: the title-colour reset asked the pop-up for its attributed title, which GNUstep raises on with no items.
- **Added (aimanager-next, Daniel #13537/#13542):** `<scroll follow="end">` (`followsEnd`, `atEnd`, `-scrollToEnd`, `TRScrollBoxFollowingDidChangeNotification` on `TRScrollBox`): a chat's scrolling. It opens at its end and stays there after every layout (new messages, content swapped, a message growing later, the scroll resized) while it follows; only a scroll that isn't Trellis's own layout (the user's, or the app's `-scrollPoint:`) stops following, more than about a line from the end, and starts it again at the end.

## 0.13.5 (2026-12-28)

On v0.13.4: the roles for one plain app file in every theme (aimanager-next, Daniel #13430): tones, `<status-mark>`, card parts and a sheet over one pane, which the built-in packs draw and theme packs adopt by class; and fixes apps reported.

- **Added (aimanager-next, Daniel #13430):** `TRPaneSheet`, a sheet over one pane: the pane behind dimmed and inert, the pack's insets, opening from a card and closing back to it, sideways replacement, Escape and outside clicks asking the delegate. docs/design-roles.md. Test pane-sheet.
- **Changed (aimanager-next):** paused stripes are drawn in the tone's text at 35% (`-tr-hatch` takes an opacity), so they show on light fills; a wrapped label cut by `-tr-max-lines` ends its last line with "…" (GNUstep), and the clamp measures real lines.
- **Added (aimanager-next, Daniel #13430):** card parts: `title=`, `status=`, `size=`, `surface=`, `highlighted=`, `draft=`, `dimmed=`, `stale=` and the `footer` and `title-end` slots on `<card>`; the tone tints the head and the status dot; all states draw inside the app's frame. `surface="overlay"` on `tag` and `badge`. A plain card is unchanged. New `-tr-max-lines: N` caps a wrapping label at N lines (the card title uses 2). A role's named part that holds a slot (the card head) now takes the new look on `tr_setRoleValue:`. docs/design-roles.md. Test card-parts.
- **Added (aimanager-next, Daniel #13430):** `<status-mark label= tone= emphasis= form=>`, a small state shape and its word: `text` (shape beside the word), `pill`, `mark` (shape only; the word stays the accessible name). Not a control. docs/design-roles.md. Test status-mark.
- **Added (aimanager-next, Daniel #13430):** `tone=`, `emphasis=` and `pattern=` on `tag`, `badge`, `banner`, `list-row` and `card`: the state colours (`--tr-state-*`) on any of them, solid for `emphasis="strong"`, text only for `quiet`, a ring for `outline`, hatching for `pattern="paused"`. The role root gets `tr-tone-NAME`, `tr-emphasis-VALUE` and `tr-pattern-VALUE`, and `.tr-tone-NAME` sets `--tr-tone`, `-text`, `-tint` and `-tint-text` for packs. Drawn by the fallback, NeXT and macOS packs; theme packs with their own templates add the classes. docs/design-roles.md. Test tone-roles.
- **Fixed:** copying a label's cell (GNUstep) released the original's text storage and layout manager, so the label later drew through freed objects and could crash. GNUstep copies cells bit for bit; the copy now clears those pointers without releasing them. Test label-cell-copy (zombies on).
- **Fixed (mail-client):** `setSelectedTitles:` on a pick-one `<segmented>` picked only the last segment correctly: for the others a later segment's NO cleared the pick, and themes that draw from `selectedSegment` (Cromatica, Gumdrop) showed none. It now clears, then picks the first segment named. Test segmented-titles.
- **Fixed:** a button whose style stops naming a `color` (restyled, or `color: initial`) shows its own title colour again: bezel, flat (`bordered="no"`) and styled buttons kept the old colour. A title colour the app set itself with `-setAttributedTitle:` is left alone. A colour the app set directly on a flat cell's `titleColor` is cleared by such a restyle. Test button-colour-reset.
- **Fixed:** `initial` (or `unset`) on a paint or text property (`color`, `font-weight`, `background-color`, ...) set from code or in a stylesheet now means "not set": the control's own colour and font come back. It was kept as a value nothing parses, so the old override stayed. Test reparent-colours (which also checks a control moved between boxes with `-addSubview:`).

## 0.13.4 (2026-12-28)

On the line apps pin today (d3c581d3, Mail's 44ab34e4): the multi-theme work AIManager Next needs for Cromatica (`@layer defaults` with tokens, `--tr-state-*` tokens, classes and `var()` from code, restyling that puts back what the new style doesn't name, `--tr-content`/`--tr-inspector`, canvas `background-color` from CSS), plus the fixes below. Not the 0.14 line (draft/0.13-agent-screens).

- **Fixed:** a Trellis tree that is out of every window during a light/dark (or high-contrast) change shows the new colours when it is put back in one, or first shown: a view the app removed and adds back later, a page built ahead of time, a reused view. Its text colours were only refreshed for trees in windows when the change came. Test dynamic-colours (which also checks pack tokens, nested `--tr-muted` overrides, override removal and today's `var()` error texts through light, dark and light).
- **Fixed (GNUstep):** a `<label icon=…>` keeps its icon when the system colours change (light/dark, high contrast) under a theme whose pack sets `--tr-font-family`. The colour refresh styled the icon view's font, and `-setFont:` on an image cell drops its image (password-manager). An icon takes only `color` and `opacity` from its style. Test icon-colour-change.
- **Added:** a folded pane shown over the content (`-showFoldedPane`, `<fold-button>`, `collapsed="overlay"`) slides in from its edge over 200 ms, ease-out, inside its overlay (libadwaita's overlay sidebar, WinUI's NavigationView pane): a sidebar from the left, an inspector from the right, swapped right to left. Reduced motion shows it at once; hiding it mid-slide stops the slide. Side-by-side splits only. Test fold-slide.
- **Added:** a `<disclosure>` or foldable `<row-list>` the user opens or closes moves what's below it over 200 ms, ease-out (GNOME's and WinUI's expanders animate), without `-tr-layout-transition` on the screen; a box that says `-tr-layout-transition: none` stops it, and reduced motion turns it off. Only the user's toggle animates: loading, autosaved state and window resizes don't. Test disclosure-motion.
- **Fixed (GNUstep, fractional scale factors):** at 1.5x a `<scroll>`'s or virtual list's clip view and scrollers sit on whole device pixels and the scroll origin stays on them (sharp text; a scroll to 400 no longer drifted to 401 over a few layouts; an unscrolled view sits exactly at 0); the scroller no longer darkens its edges as parts of it redraw; trellis-render's 1.5x captures downsample by area, so tiled and whole renders agree. check-gui passes at 1.5x (popover placement allows one device pixel; render-tiles a few anti-aliased pixels, only at fractional scales; the roles icon check reads device pixels). Test scroll-pixel-grid.
- **Fixed (GNUstep):** in right-to-left text a `<scroll>` and a virtual list put their vertical scroller on the left, the clip view beside it, inside any border and padding; `-tr_setRightToLeft:` on a scroll view re-tiles it. Left to right nothing changes. Test rtl-scroller.
- **Fixed (GNUstep):** a single-line label narrower than its text ends with an ellipsis on any libs-gui. Before 0.33 libs-gui lays a truncating line out as clipped, so labels were cut mid-letter (password-manager); Trellis now shortens the text itself. Test label-ellipsis.
- **Fixed:** a click on a segment of a focused `<segmented>` or `<action-bar>` moves the keyboard mark (focus ring) there. The click that focused the control used to mark the segment selected before it (password-manager). Test segment-click-focus.
- **Fixed (GNUstep):** a shown `<toast>` stays on top when the window content under it redraws by itself (a list refreshing after a bulk delete covered the toast's top half, mail-client). Before each window display, if anything under the toast will redraw, Trellis draws it and then the toast's area in stacking order. Only while a toast is shown; nothing redraws when idle. Test toast-overpaint.
- **Fixed:** a `<virtual>` list whose vertical scroller auto-hides lays its rows out again when the scroller comes or goes, so rows match the new content width (they stayed at the old width: a horizontal scroller and a cut right edge, password-manager). Test virtual-scroller-width.
- **Tests:** check-gui runs resize-fresh a second time at an 18pt system font (1.5x large text) over every dogfood and example screen. A large-text lint sweep (12 vs 18pt) found no new Trellis clipping: the new findings are in the deliberately bad before-* screens and the fixed 150px grid tracks of the demo's Dashboard and the desk dogfood.
- **Fixed (GNUstep, right to left):** a side-by-side `<split>` in `dir="rtl"` runs from the right: the first pane (the sidebar) at the right edge, its divider at its left, a folded start pane sliding in from the right, and the arrow keys moving the divider the way they point. Sizes and `dividerPositions` stay in reading order. Test split-rtl. (gnustep-gui still draws mixed-direction runs in a label left to right; each run reads correctly.)
- **Fixed (GNUstep):** a `<segmented>` or `<view-switcher>` is as tall as a push button in the current theme, as libadwaita's linked buttons, WinUI's and Aqua's segmented controls are (under Adwaita 34pt, not gnustep-gui's 26). Test segmented-height (default theme and Adwaita).
- **Changed (lint):** trellis-lint warns `physical-align` on `text-align: left` or `right`, which stays put in right-to-left text; `start` and `end` follow the direction. The NeXT pack's entry-row label, the desk dogfood and the demo's Settings now use `end`/`start` (no change in left-to-right text).
- **Fixed (GNUstep, right to left):** `dir="rtl"` mirrored rows but not the controls GNUstep can't mirror itself (its `-setUserInterfaceLayoutDirection:` does nothing). Now a `<window-header>`'s toolbar reads from the right (back and title there, the primary on the left; on Cocoa only where the header's direction differs from the app's, as Cocoa mirrors an rtl app's toolbar); a `<segmented>`, `<view-switcher>` or `<action-bar>` draws its first item at the right, its ends rounded on the outside under any theme (the cell draws with its segments reversed and puts them back; indexes, selection and the keyboard keep markup order, as Cocoa's do), clicks hit what is drawn, and an action bar sits at the right end with More at the left; a label or field with no `text-align` is right aligned, and `text-align: start` and `end` follow the direction (`end` was always right); a check box or radio button has its box on the right; a flat button's icon (a disclosure's chevron) draws after its title, and a role's labels and icons (a list row's title, a disclosure's chevron, which were styled before their box knew its direction) follow the direction their node lays out in. **Added:** `NSView.tr_rightToLeft` (`trellisRightToLeft`), set from `dir=` by markup, for code that lays out or draws by direction. Test: rtl-mirror.
- **Fixed (GNUstep, HiDPI):** `trellis-render`'s tiled capture at a scale factor stitched device-pixel tiles at point offsets, and judged the screen's size in pixels as points. Tiles are brought to a pixel per point first, so a tiled render is the same bytes as a whole one at 2x too.
- **Fixed (HiDPI):** snapshots (`+[TRSnapshot bitmapForView:error:]`, `PNGForView:`, TrellisPreview `--snapshot` and File > Export PNG…) came out at the screen's backing scale (twice the size at `-GSScaleFactor 2`), against docs/building.md's promise of 1x whatever the screen. They're scaled to a pixel per point: at a whole scale (2x) each point is the exact mean of its pixels. **Added:** `+[TRSnapshot bitmapAtOnePixelPerPoint:size:]`.
- **Fixed (Windows):** `TRLoader.m` included `<dlfcn.h>`, which MSYS2 CLANG64 doesn't have (password-manager's build stopped there). The one `dladdr` use (is the segmented cell's drawing gnustep-gui's own?) uses `GetModuleHandleEx` on Windows.
- **Fixed (GNUstep, HiDPI):** at a scale factor, windows Trellis sizes itself came out at half size: a `<popover>` (and its offset), a `<preview>` panel, a `<split>`'s folded sidebar or inspector shown over the content (whose content was also laid out at twice the window), and the extra height a box's window grows by for a toolbar. GNUstep's window frames are device pixels at a scale factor; these were sized in points. The roles, preview and popover tests check sizes in points at any scale.
- **Fixed (GNUstep, HiDPI):** at a scale factor, dragging a `<table>` column edge moved it twice as far as the pointer (at 2x): the drag measured in window units (device pixels). It now measures in the header's units. `Tests/View/table.m` drags 15pt at any scale.
- **Fixed (GNUstep, HiDPI):** at a scale factor a `<dialog>` (and the confirmation and alert dialogs) came up at half its size, and was placed by its parent's size in points: its panel was sized in points while GNUstep's window frames are device pixels. It is now sized and centred in the frame's units, and grows about its centre at any scale. `make check-gui` also runs the dialog test at `-GSScaleFactor 2`.
- **Fixed (GNUstep, HiDPI):** at a scale factor (`-GSScaleFactor 2`), a window with a `<window-header>` lost a device pixel of height each time its header's toolbar came down and went up again: libs-gui grew the window by 88 pixels for the 44.03pt toolbar and shrank it by 89. Replacing the document (`+replaceBox:withDocument:...`) moved the window and crept a header's view switcher up it at every screen change, and a window with a frame autosave name came back a pixel shorter at every launch. Taking the toolbar down now takes off exactly what putting it up added. `Tests/View/header-replace.m` runs at 2x in `make check-gui`.
- **Changed (lint):** trellis-lint's `unlabeled` warning covers a `<view-switcher>`'s items: a `<view-item>` with no title (an icon alone) has no name for a screen reader, even where a pack shows only the icon. Icon-only buttons in a window header or an action bar were already `icon-label` errors; there are now cases for both.
- **Fixed:** a `<split kind="sidebar|inspector|bottom-panel">` showed two lines between the side pane and the content, in two greys: the pane's border on that edge (the fallback, NeXT and macOS packs give it one) and the split's thin divider beside it. Where a pane borders the divider, the divider draws no line of its own; a split without one keeps its line. `Tests/View/split-edge-line.m`.
- **Fixed (GNUstep):** under a theme that draws its own popup chevron (Adwaita), a popup's title lost 4px at its end, so a title that fit was cut short: a settings row's "System" drew as "Syst...". With no arrow image beside it, the title keeps its whole area. `Tests/View/popup-narrow.m`.
- **Fixed (mail-client):** a `<tag>` narrower than its text (an all-day ribbon in a narrow timeline column) kept its text's width, ran past its column and was cut mid-letter. The tag component's row now has `max-width: 100%; min-width: 0` and its label `min-width: 0; flex-shrink: 1`, inline in the fallback, NeXT and macOS packs, so the label narrows and ends with an ellipsis. A theme pack that defines its own tag component needs the same two inline styles. `Tests/View/tag-narrow.m` (each built-in pack).
- **Faster (mail-client, cromatic-theme):** the fallback role pack's source is parsed once at launch, shared by the roles' props schema and the pack (`TRFallbackRolesDocument()`), and an element that declares no custom properties shares its parent's variables instead of copying them. `Tests/View/roles-parse-once.m`, `Tests/Engine/custom-share.m`.
- **Fixed (GNUstep):** a focused switch showed no focus at all, and the ring around a checkbox, radio or switch was clipped to the box around it (a switch-row's switch, a checkbox in a row slot), leaving its corners or nothing. A switch now gets Trellis's ring as a pill around its track, and the ring goes in the nearest ancestor with room for it. `Tests/View/keyboard-sweep.m` (in `make check-gui`) sweeps every pack-gallery document: every control in the Tab loop, the loop goes round, the ring on each focused control and not clipped, and Space, Right and Space, or Right operate buttons, segmented controls and sliders (on macOS, non-text controls only with Full Keyboard Access on).
- **Faster (mail-client):** `+viewWithIdentifier:inView:` keeps an index per root while no Trellis container reports a change, so repeated lookups no longer walk the whole tree: about 0.9 ms to 0.01 ms a lookup among 300 list-rows. Hits are checked on use; a miss still walks, so an answer is never stale. Building a scratch document (a role rebuilt for a prop) doesn't throw the index away.
- **Added (mail-client):** `-tr_setRoleValues:` sets several of a role's props with one rebuild; NSNull removes one; NO and no change if any prop or value is refused. `-tr_setRoleValue:forProp:` now goes through it. `Tests/View/speed-ids.m`.
- **Fixed (password-manager):** a program's first page didn't get the theme's tokens: under Cromatica every `var(--tr-cro-..., fallback)` drew its fallback there, while later pages were right. A document cached its elements' custom properties while it was parsed, before the first load installed the theme's tokens; the cache now starts again when the tokens change. `Tests/View/first-page-tokens.m`.
- **Fixed (mail-client, GNUstep):** an opaque view inside a focused box that repainted itself (Mail's message view, at the box's edge) covered the focus ring there: gnustep-gui redraws an opaque view alone, not the siblings over it. What's marked for display under the ring now marks the ring too. A focusable box no longer needs padding the ring's width. `Tests/View/focus-ring-quiet.m`.
- **Changed (password-manager):** Return and Enter press the marked segment of a focused `<segmented>`, `<view-switcher>` or `<action-bar>`, as Space does and as they press a focused button; they went on up the responder chain. Other keys still do. `Tests/View/action-bar.m`.
- **Fixed (password-manager, GNUstep):** the focus ring followed only events. Focus moved, or the focused view hidden, by code no event ran (a completion delivered on the main thread) left the ring over the old place until the next key or click; it now follows `-makeFirstResponder:` and the hiding of its view. And Return or Space on a button drawn to its edges lost the ring, which the pressed drawing painted over; the ring is drawn again after. `Tests/View/focus-ring-quiet.m`.
- **Fixed (password-manager):** Tab couldn't reach or leave a `<window-header>`'s controls. Those in the toolbar, or in a theme's title bar (Cromatica's search), had a key loop of their own, outside the document's tree. They now take the header's place in the window's one loop, in document order, and Shift-Tab walks it back; the window still starts in the content's first field. `Tests/View/header-tab.m`.
- **Fixed (aimanager-next):** a `<split>` whose flexed width came out fractional ended a pixel over the next item, hiding its `border-left`. A measured node lands on the pixel grid as text does (its far edge pushed out); a split is measured by its panes but isn't text, and is now rounded at both edges as a box is. `TRNode.roundsAsBox` (since 0.14). `Tests/View/split-round.m`.
- **Added (mail-client, cromatic-theme):** `<action-bar>`: a row of commands as one joined, momentary segmented control (`TRActionBar`), each `<button>` a segment with its own `action=` and `arg=`, `kind="primary"` drawn in the accent. When it's narrow the last commands go into a final "More" segment's menu and the primary stays, so it's always one row (Mail's seven message actions wrapped to 6 rows at 900x600). A pack's action-bar kind `default` styles it. docs/agents.md, docs/design-roles.md. `Tests/View/action-bar.m` (in `make check-gui`, at 1x and 2x).
- **Fixed (aimanager-next):** a dialog from `-beginForWindow:completion:` is modal to its window, as GTK's are: the window behind, dimmed, took clicks (Share open, a click behind switched the screen). While the dialog shows, clicks on the window's content are held and bring the dialog to the front, and the window made key hands it back to the dialog; the title bar still moves and closes the window, and other windows stay live. `Tests/View/dialog-modal.m`.
- **Fixed (aimanager-next):** a popup whose longest item didn't fit was measured as wrapped text and drawn several times too tall (a 415x34 popup at 360x167), and wouldn't narrow below that. A popup is one line now: given less room than its longest item it takes the room it has (not less than its arrow and an ellipsis), and on GNUstep its title is cut with an ellipsis before the arrow instead of running under it. `Tests/View/popup-narrow.m`.
- **Added (aimanager-next):** tokens `--tr-content` (the main work area) and `--tr-inspector` (a side panel), which are `--tr-window` and `--tr-surface` until a theme's pack sets them, so nothing changes for an app that moves to them. A canvas takes `background-color` from its element's CSS, also when a registered element's factory makes it and sets a colour in code: the CSS wins, follows classes and styles set from code, and the code's colour comes back when it goes. `Tests/View/canvas-css.m`, `Tests/View/token-colour.m`.
- **Added (aimanager-next):** `TRColorFromCSS` resolves `var(--token[, fallback])`, fallbacks nested, against the token table with the running theme's pack included, as `-setStyleDeclarations:` does: for a colour set in code, such as a `TRCanvasView`'s `backgroundColor`. nil when nothing resolves; a theme change doesn't redo it. `Tests/View/token-colour.m`.
- **Fixed (GNUstep):** under Adwaita's dark scheme some icons drew black on the dark window: a disclosure's chevron (any flat button's icon: it was tinted with whatever colour the last draw left current, not its title's), and an icon label too large for the theme's raster (an empty state's 64pt icon), which used Trellis's vector icon, drawn as cached rather than tinted. A flat button's icon now takes its title's colour (on gnustep-gui 0.32.0 too, which has no `-isTemplate`: Trellis tints its own shapes there), and a vector icon is tinted like a theme's symbolic one, so it follows CSS `color` (the fallback pack's muted empty-state icon) and the appearance. `Tests/View/icons.m`.
- **Fixed (GNUstep):** under the default GNUstep theme every dim label, caption, card and list subtitle and empty-state description drew in full black: libs-gui's System list gives `secondaryLabelColor` the text colour, and `GrayText` (`--tr-muted`) took it first. `GrayText` and `-tr-secondary-text` now skip a colour that is the text colour, and fall back to `disabledControlTextColor` (dark grey there), else the text colour at 55%. Themes with their own grey (Adwaita, Gumdrop) are unchanged. docs/api.md. `Tests/View/roles.m` compares the dim and plain label colours, not the colour objects.
- **Changed:** the fallback pack's empty state (themes without a role pack: Gumdrop, the default theme) shows a 48pt icon in the muted colour, as a status page does, rather than 32pt in the text colour; compact stays 24pt. `Tests/View/roles.m`.
- **Fixed:** `scripts/pack-check.sh` run from a shell without the toolchain's environment (a plain login shell, no `scripts/env.sh`) failed a clean pack with "the pack doesn't lint clean": `trellis-lint` couldn't load gnustep-base, and the loader's "error while loading shared libraries" matched as a lint error. The pack lint now runs in the toolchain's environment, as the renders do, and a lint that doesn't run is reported as such (exit 2). `Tests/Scripts/pack-check-lint-env.sh` (in `make check`).
- **Fixed (cromatic-theme; GNUstep):** a theme's own focus ring (`-[GSTheme drawTrellisFocusRingForView:inFrame:view:]`) wasn't asked for a borderless (flat) button, which draws its ring itself rather than in Trellis's overlay, so Cromatica's Flat button showed Trellis's half-transparent accent ring (a pale blend) in place of the theme's. The flat button now asks the theme first, with itself as the target and the view. docs/design-roles.md, "A theme's own focus ring". `Tests/View/focus-ring-overlay.m`.
- **Fixed (aimanager-next; GNUstep):** a document swap or hot reload logged "Calling [NSButtonCell -state] with incorrect signature" (q vs Q) once per button with an `id`, 28 times in Card Table's window test. Saving a button's state across the swap called `-state` with the unsigned `NSControlStateValue` type gnustep-gui's headers give it, while the method returns NSInteger; it now reads the cell's object value, as `TRToggleButton` already does. `Tests/View/header.m` counts mismatched `-state` calls across a swap (libobjc2's type-mismatch hook).
- **Added (winuitheme):** `<kind element="split-pane" name="content">` in a pack styles the panes beside a `<split kind="sidebar">` (Windows 11's content layer: lighter, with a rounded top-start corner). No fallback, so other packs are unchanged; a nested split is wrapped in a box that carries the style, only when the pack has the kind. docs/design-roles.md, "The content beside a sidebar". `Tests/View/roles.m`.
- **Fixed (Daniel; mail-client):** under Gumdrop, Trellis's segmented controls and view-switchers (Mail's tabs) still drew their labels right of centre. Gumdrop runs gnustep-gui's segment drawing and then draws the label itself, centred in the whole segment, from its own `-_drawText:inFrame:`, but TRSegmentedCell's override of that method hid it. Trellis's now draws only the labels Trellis's own segment drawing asks for, and leaves the rest to the theme. `Tests/View/segmented-frame.m` runs under Gumdrop as well (when it's installed; `Tests/Scripts/have-theme.sh NAME`).
- **Fixed (Daniel; mail-client):** segmented-control labels drew right of centre (a short one far right) on GNUstep wherever the theme doesn't draw its own (the default theme, among others). Trellis's leak-free copy of gnustep-gui's segment drawing centred the label and then let the cell centre it again; the label now gets the whole segment and the cell's alignment places it. gnustep-gui has the same bug; a libs-gui patch is on its way upstream. `Tests/View/segmented-frame.m` measures where each label's ink is; `Tests/View/draw-leaks.m` compares with the stock cell, without the labels where gnustep-gui still has the bug.
- **Added (cromatic-theme; GNUstep):** a theme can draw the focus ring Trellis lays over bordered controls: `-[GSTheme drawTrellisFocusRingForView:inFrame:view:]` is asked first, and YES means Trellis draws none (Cromatica draws one that follows its buttons' silhouette, where two rings showed). docs/design-roles.md, "A theme's own focus ring". `Tests/View/focus-ring-overlay.m`.
- **Changed (cromatic-theme):** on a host without the Adwaita theme, `make check-gui` now passes: APPEARANCE, the dark scheme in PREVIEWEXPORT and the Adwaita run of SCROLLOVERLAY print an `OK (skipped: Adwaita theme not installed)` line in place of failing. `Tests/Scripts/have-theme.sh` does the lookup; `TRELLIS_REQUIRE_ADWAITA=1` makes a missing theme a failure again, for a gate where it must be there.
- **Fixed (cromatic-theme):** `font-weight: 500` (or 100 to 300, 600, 800, 900) with a `font-family` gave the family's regular face (or bold from 600): only regular and bold were ever asked for. The weight now goes to NSFontManager on its own scale, as libs-back reads fontconfig's (500 is Medium, 6), and a family without a face at that weight still gives its nearest. `Tests/View/roles.m` (the mapping, and the fallback; this host has no Medium face to load).
- **Added (cromatic-theme; GNUstep):** `-tr-theme-style: NAME` on any box: the theme paints the box's surface through `-[GSTheme drawTrellisSurfaceStyle:inPath:frame:view:]` (when it has it) in the border-box shape, and Trellis skips the `background-color`; CSS still lays out and draws the border. A pack can give a tag, badge, selected row or card title the material the theme gives its buttons. It used to be rejected as an unknown property. docs/design-roles.md, "A theme's surface on a box". `Tests/View/box-paint.m`.
- **Added (adwaita):** `<kind element="popup" name="row">` in a role pack: its CSS and `-tr-theme-style` go to a `<popup slot="end">` in a list-row or switch-row, as `entry-field` does for an entry-row's field, so stock markup gets AdwComboRow's flat value-and-chevron with no change. `Tests/View/roles.m`.
- **Added (adwaita):** `{context}` in a role pack's templates: the nearest role the role sits in at the use site (`group`, `row-list`, `page`, ...), or `none`. Selectors don't reach into a nested role's template, so a pack couldn't tell a row in a preferences group (a chevron when it opens something, a property value at body size) from one in a row-list (no chevron, a timestamp), or a banner in a page (a rounded callout) from one at the top. docs/design-roles.md, "Packs". `Tests/View/roles.m`.
- **Fixed (adwaita):** a `box-shadow` that reached past the box painting it (the shadowed box's parent) was cut off there: a card exactly as wide as its page column had no side shadow, and one as tall had none at all. As in CSS, the ancestors now paint the part that spills, each outside the child that painted its own part, so the shadow is painted once and looks the same as one whose parent has room. A box that clips (`overflow` other than visible), a hidden box or a non-box view on the way still stops it. `Tests/View/box-paint.m`.
- **Fixed (adwaita):** an `<entry-row>` whose `<field>` or `<tokens>` had no `id` kept its bezel and fill when the pack's `entry-field` kind says `-tr-bordered: no` (AdwEntryRow's bare field), so the stock settings and form screens drew a boxed field inside the row. The row now finds its own editable field without an id, leaving the pack's labels (`tr-…` ids) alone. `Tests/View/roles.m`.
- **Fixed (cromatic-theme):** a CSS comment in a role pack's `<theme-tokens>` (`/* generated by … */`) was read as part of the next token's name, so that token was dropped with only a log line, while `trellis-lint` passed the pack and `pack-check` exited 0. Comments are now removed first, as in `<style>`; `trellis-lint` reports a `<theme-tokens>` name that isn't `--tr-*` or has no value (the loader drops both); and `scripts/pack-check.sh` lints the pack file itself and fails (1) when it doesn't lint clean. `TRThemeTokenDeclarations()` (TRElementSchema.h) is the one reader for both. `Tests/View/roles.m`.
- **Fixed (tests; cromatic-theme):** `make check` stopped at `Tests/Scripts/env-sh-vars.sh` when Trellis was built on a GNUstep already on PATH (a gnustep-cli root) with no `~/opt/trellis-toolchain`: the test ran env.sh with only `/usr/bin:/bin` on PATH, so it found no toolchain. It now gives env.sh the toolchain the run uses: `TRELLIS_TOOLCHAIN`, else the default folder, else the directory of the `gnustep-config` on PATH. It fails with a plain message when there is none.
- **Changed (cardtable):** `<split divider="pane">` draws a grip on GNUstep: a short rounded bar (3 by 36) in the middle of the divider, along it (upright between side-by-side panes, flat between stacked ones), in the pack's `--tr-muted` colour, stronger while it's dragged. It replaces the theme's dimple (the default theme's dot; Adwaita drew none, so nothing said the divider drags). `thin` and `thick` are unchanged; macOS draws its own pane splitter. `Tests/View/split-grip.m` (default theme and Adwaita).
- **Fixed (aimanager-next):** a window with a frame autosave name and a `<window-header>` that puts up a toolbar no longer comes back a toolbar's height shorter at each launch on GNUstep. libs-gui's `-setToolbar: nil` shrinks the window while the old toolbar still counts as visible, so the autosave it triggers took the toolbar's height off twice; the header now saves the frame again after it puts its toolbar up or takes it down. `Tests/View/header-autosave.m` (four launches on one name; default theme and Adwaita).
- **Added (aimanager-next):** a `<textarea>` hands a pasted picture or files to the app. When the pasteboard holds an image (anything NSImage reads) or files, Paste asks the delegate's optional `-textArea:pastePasteboard:` (`TRTextAreaPasteDelegate`) first; YES means the app took it and no text is pasted, NO pastes the text as before. Paste stays enabled for a picture-only pasteboard when the delegate implements it (NSTextView would grey it out), and the owner becomes the delegate when it implements the method. Owners without it behave as before. `Tests/View/textarea-paste.m` (private pasteboards; default theme and Adwaita).
- **Fixed (libs-base 1.31.1, the version on Debian 13 and Daniel's laptop):** `+[TRDialog dialogForButton:]` (an action keeping its dialog open calls it) and every hot-reload check crashed. Both looked things up by enumerating a weak-keyed NSMapTable, and 1.31.1's key enumerator returns the weak reference's runtime record instead of the object (libs-base fixed it later). Later libs-base can also hand back a key removed during the same reload. The shown dialogs and the hot-reload watch list are now plain lists whose entries hold their window, dialog or box in `__weak` ivars, which behave the same on every libs-base. `Tests/View/dialog.m` and `Tests/View/hot-reload.m` crashed on the base-1_31_1 tag before and pass now; they also pass on the toolchain's libs-base.
- **Fixed (GNUstep; mail-client):** every draw of a flat button or segment with an icon (a template image) made a new offscreen X window: gnustep-gui tints a template by building an NSCachedImageRep each time, with X round trips that cost 50-90 ms each on a loaded Xwayland desktop (16 windows over four drag-selects in Mail). Trellis now tints each icon once per colour and size into a plain bitmap and draws that; the pixels are the same. `Tests/View/template-icon-cache.m` (default and Adwaita: 90 cache windows over 30 redraws of three icon buttons before, 0 after).
- **Fixed (GNUstep 0.32.0; cardtable, aimanager-next):** since 52773fe9 (in 0d5bbee2), giving the keyboard to a `<checkbox>` or `<radio>` crashed the app on gnustep-back 0.32.0 (Debian 13's and Daniel's laptop): the focus ring measures the theme's box by drawing the cell into a bitmap context, which that version gives no surface, and its flush called XFlush with no display. On GNUstep the cell is now drawn into an image's focus and read back, which works on every version; macOS is unchanged. `Tests/View/focus-every-control.m` gives the keyboard to one of each control in a key window (default and Adwaita); on 0.32.0 it crashed without the change.
- **Changed (layout; aimanager-next):** a `<scroll>` with auto height and a `max-height` is now as tall as its content, clamped by `min-height` and `max-height`, as in CSS: a chat box starts one line tall, grows a line at a time as text is typed, scrolls once it reaches `max-height`, and comes back down when cleared. It stayed at its `min-height` before, with the text scrolling inside one line. A scroll without a `max-height`, or with a `height`, keeps the size its style gives it, as before. `Tests/View/scroll-fit.m` (default and Adwaita).
- **Added (deployment; the new AIManager app, Card Table):** `<rich-text>` (`TRRichText`, in `TRTextArea.h`), so both apps show ObjcMarkdown's output the same way. It shows an attributed string the app sets (`attributedString`) or binds (`bind=`, an attributed string or text) read-only, selectable and copyable, and is as tall as its text at the width layout gives it. Runs with no font or colour take the element's CSS `font-size`, `font-weight`, `font-style` and `color`. A click on a link sends `action=` to the owner with `clickedLink` set; without one, the delegate or the system opens it. On GNUstep the text view itself only told a delegate. It isn't a Tab stop, and it is freed whole (`TRTextView`). Trellis renders no Markdown itself. `Tests/View/rich-text-element.m` (default and Adwaita).
- **Fixed (aimanager-next):** when an app swapped one screen's `<window-header subtitle="Projects">` for a header with no subtitle, the window kept "Projects" under the new title: a header only ever set a subtitle, never cleared one. A header now gives the window its subtitle or none as it comes in, and takes its own subtitle with it as it leaves (not one a newer header has set). With `header-title-placement="header"` the window shows none, the header's first item showing it. `Tests/View/header.m`.
- **Added:** `TRTextView` (in `TRTextArea.h`), an NSTextView with no look of its own for an app's own text views to inherit from. On GNUstep it is freed whole: plain NSTextView's `-dealloc` changes the class of a view that made its own text network, so a subclass's ivars, its associated objects and the network itself were never released (cardtable: 19 KB per conversation view). `<textarea>` (TRTextArea) now inherits from it. On macOS it is plain NSTextView.
- **Fixed (GNUstep; cardtable, deployment):** every `<view type="NSTextView">` (or a subclass of the app's) leaked about 9.5 KB per load. GNUstep's `-[NSTextView dealloc]` changes the view's class to finish later, which dropped libobjc2's hidden class with the associated objects Trellis gives each view; AIManager's Work screen has two. Trellis now takes such a view's own text network apart before NSTextView's `-dealloc` runs, as `<textarea>` already did, so it is freed in one pass. Text views the app makes itself are left alone. `Tests/View/textview-leak.m` (9.5 KB a load without the change, 0.00 with).
- **Fixed (GNUstep; aimanager-next):** a `<button kind="menu">` near the screen's right edge dropped its menu from the button's left edge regardless, so the end of the menu was cut off. A menu that doesn't fit is now right-aligned to the button and kept on screen, as GTK's are (Cocoa already did this). `Tests/View/menu-edge.m`.
- **Fixed (GNUstep; cardtable):** a press from the keyboard (Return on a default button, Space, `-performClick:`) was lost when the button left its window within the 0.1 s it shows pressed (a pane redrawn as news arrived): gnustep-gui's cell held focus across that wait, `-unlockFocus` asserted, and the action was never sent. Trellis's NSButtonCell press holds focus only to draw each state, keeps the button alive, and always sends the action; the sound and disabled buttons as before. In libs-gui master too. `Tests/View/press-lost.m` (fails without the change on 0.32.0).
- **Fixed (GNUstep; cardtable):** with the keyboard on a `<checkbox>` or `<radio>`, nothing showed (the focus ring left them out). The ring now goes round the box or the circle the theme draws, 1px out from it, as libadwaita's outline does, not round the label: the indicator is measured from the theme's own drawing (Adwaita's is larger and 2pt in), once per theme, kind and height. `Tests/View/focus-ring-overlay.m` (default theme and Adwaita).
- **Fixed (tests; adwaita):** on gnustep-gui 0.32.0, `-convertRect:fromView:`/`toView:` drop the offsets when the views aren't in a window (fixed upstream in libs-gui 008bce5c8), so check-gui on Daniel's libraries failed 11 roles checks and the menu-button width though the layouts were right. Tests measure with `TestRectIn()`; box-shadow drawing and the laid-out children list use the same two-point conversion. `Tests/View/rect-in.m`.
- **Fixed (cardtable; GNUstep):** gnustep-gui 0.32.0 (Debian 13's) leaks a paragraph style and its dictionary on every draw of a field's placeholder, a secure field, and each segment label (and again for a truncated one); cardtable measured ~14 KB per card open. Trellis's `<field>` and `<segmented>` cells now run gnustep-gui's own drawing with the dictionary released (fixed upstream in libs-gui since); the pixels are unchanged. A theme that replaces the segment drawing (Adwaita does) draws as before, leak included: that is the theme's to fix. `Tests/View/draw-leaks.m`.
- **Fixed (tests):** `scripts/run-headless.sh` kept older gnustep-base (Debian 13's 1.31.1, which ignores GNUSTEP_HOME and HOME) in the real ~/GNUstep: it now gives the run a private copy of the active GNUstep.conf whose user folders are in the private home, and no per-user config file. Tools that check isolation (trellis-render) still refuse there, since 1.31.1's home comes from the password file.
- **Added (table phase 3; the new AIManager app):** `<table selection="multiple">`: a click selects one row, Ctrl+click (Command on macOS; either on GNUstep) toggles one, Shift+click selects the range from the last click; Shift+arrows extend it, Ctrl+arrows move the focus row (an accent outline) without selecting, Space toggles it, Ctrl+A and Edit > Select All select all, Page Up and Page Down move by a screen. `selectedKeys` (KVO-observable, in the order shown) and `focusedKey`; a run of selected rows reads as one block. Dragging the edge between two headers resizes the columns, the edge following the pointer (a flex column next to it keeps the table filled); `autosave=` keeps the widths and the sort in the user's defaults. `Tests/View/table.m`.
- **Fixed (winuitheme):** a segmented control or view switcher whose theme style is `selector-bar` (WinUITheme's SelectorBar, items each their own label's width) asks for the width the theme's cell measures, not equal segments the width of the widest label, which left extra space before the next control. `Tests/View/segmented-frame.m`.
- **Fixed (GNUstep; Card Table):** a text area leaked about 15 KB when it went: its associated objects (Trellis's source element and markup) and libobjc2's per-object class. GNUstep's `-[NSTextView dealloc]` sets the view's class to NSTextView and finishes in a second pass, which drops that hidden class. A text area now takes its text network apart in its own `-dealloc`, so NSTextView's runs once. `Tests/View/textarea-dealloc.m`.
- **Added (aimanager-next):** `<button kind="toolbar">`: a compact, borderless button for a header or tool row (Table look, New area and Fit on the filter chips' line). The fallback pack keeps it tight (4pt beside the title) even when a theme pack pads `flat` buttons; a pack's `toolbar` and `toolbar-checked` kinds give its own header-bar metrics. `Tests/View/roles.m`.
- **Fixed (build; mail-client):** libTrellis didn't compile against gnustep-base 1.31 (Debian's), which has no `-localizedStandardCompare:`; `<table>` now spells out the same order (case-insensitive, digits by value).
- **Fixed (the new AIManager app):** on gnustep-base 1.31.1 with no locale (LANG=C), `<table>` sorted capitals first: that release drops NSCaseInsensitiveSearch when NSNumericSearch is set. Names are now compared lowercased with NSNumericSearch alone, the literal order breaking ties.
- **Fixed (aimanager-next):** `replaceBox:` kept a toggle's old state over the new markup's `checked=`, so a filter chip redrawn `checked="no"` after Clear stayed on (and a segmented control's `selected=` lost to its old selection). A value the new markup states (`checked=` or `state=` on a toggle, check box or switch; `selected=` on a segment) now wins; unstated ones still carry over. `Tests/View/swap.m`.
- **Added (GNUstep; Daniel):** in a text field or text area, Ctrl+Left and Ctrl+Right move by word, with Shift extending the selection, and Ctrl+Home/End go to the start or end, as in GTK apps. GNUstep's default bindings put words on Alt and line ends on Control, and a Ctrl key mapped to Command had no binding, so Ctrl+Shift+Arrow couldn't select a word. Either modifier counts; Alt keeps GNUstep's bindings; Cocoa is unchanged (Option for words). `Tests/View/word-keys.m`.
- **Added (layout; Daniel, Card Table's Table|Build switcher):** `justify-self: center` on an item of a row centres it on the row, whatever its neighbours; the growing items beside it (`<spacer/>`s) give and take the difference, and without room it stays where flex put it. A Trellis extension: CSS ignores `justify-self` in flex. A switcher between two spacers moved by half the difference between the groups beyond them whenever the screen changed. Engine cases in `Tests/Engine/cases/flex.json`; `Tests/View/segmented-frame.m` (default and Adwaita) checks a segmented control's frame through every state, in place and across redraws.
- **Fixed (GNUstep; aimanager-next):** a parked `keep="yes"` view came back without its id when its old box had been freed meanwhile (a box clears its subviews' identifiers as it goes, since GNUstep never releases them), so `viewWithIdentifier:` didn't find it and the app's project switch left the first board on screen. A kept view takes its element's id again as it moves in. `Tests/View/swap.m`.
- **Changed (`<dialog>`; aimanager-next, cardtable):** a shown dialog follows its content: when its content lays out at a new size (a `replaceBox:`, a list that loads after it opens, text set while shown), the panel resizes about its centre, kept on screen (the sharing dialog's Done was cut off). **Added:** `-[TRDialog sizeToContent]` for content changed where layout doesn't see it, and `TRContentSizedWindow` (a window a root box asks to fit before each layout). A dialog with no `text=` takes no line under its title; setting `text` brings it back (a 27px gap). Return in a dialog field with its own `action=` sends the field's action (an "Add person" box); Ctrl+Return presses the primary there; a field without an action still leaves Return to the primary. `Tests/View/dialog.m`.
- **Added (lint; mail-client):** a file whose root is `<components>` is linted as a theme role pack, as `+[TRRolePack packWithComponentsString:]` loads it: its own `<theme-tokens>` are in scope; top-level children must be `<kind>` (with `element=` and `name=`), `<component>` (a role's name), `<theme-tokens>`, `<inherit>` or `<style>`; a role's body uses known elements. Accessibility and icon rules, which can't judge template bodies, are skipped there. It was "unknown element <components>", so the Claude plugin's lint hook would have blocked every edit of a pack. `-tr-hover-fill`, `-tr-pressed-fill` and `-tr-subtle-fill` count as dynamic colours. `make check` lints the built-in packs (0 errors) and a bad pack (its four mistakes).
- **Added (cardtable):** `max-lines=` on `<text editable="in-place">` (and wrapping labels): typed lines (line breaks + 1, whatever the width); a change past it is taken back and `editableLabelDidReachMaxLength:` is sent. An editable label's target is now always the owner, so `shouldSaveText:` and the limit callbacks reach it without `action=`. `Tests/View/editable-label.m`.
- **Fixed (GNUstep; cardtable):** a box with `opacity` styled before it was placed (loaded, then added to a canvas) faded toward the window's colour, so on a light canvas in a dark window it went dark grey. The colour behind is worked out again when a box moves to a superview or window, and when a canvas's `backgroundColor` changes. `Tests/View/canvas-veil.m`.
- **Changed (cardtable, edit-in-place):** while a label edits in place, its text is the theme's text colour on the text background (a white heading on a blue box was edited white on white); Escape and Return go to the editor before any button's key equivalent (a "Close (Esc)" button was pressed instead); and Escape cancels on GNUstep, whose key bindings send `complete:` for it. **Added:** `placeholder=` (a hint while empty, never edited as text); target methods `editableLabel:shouldSaveText:` (NO keeps the editor open on Return; on leaving, the old text returns), `editableLabelDidReachMaxLength:`, `editableLabelDidBeginEditing:` and `editableLabelDidEndEditing:`; `-beginEditingInPlaceWithText:original:` (reopen with what was typed) and `-endEditingInPlaceSaving:`. `Tests/View/editable-label.m`.
- **Faster (GNUstep; cardtable's pan):** a label keeps its laid-out text (`TRLabelCell`) and the theme's title rect, and typesets again only when its text, font, colour, alignment, size, state or font mode changes. Stock drawing goes through NSStringDrawing's 16-entry shared cache, which hundreds of labels on screen miss on every frame. A pan step with 200 cards (800 labels) at 1920x1080 went from 26 to 14 ms under Adwaita and from 17 to 13 ms in the default theme (labels hidden: 9 ms). Drawing is pixel-identical to stock labels. `Tests/View/label-cache.m`.
- **Added (aimanager-next):** a `flag` icon (needs attention; the theme's `flag-outline-thin-symbolic`, else a vector pole and pennant), and `icon=` on `<table-column>`: the header shows the icon, the title becomes its tooltip and accessible name (U+2691 drew as "?" with no font for it). `Tests/View/table.m`, `Tests/View/icons.m`.
- **Fixed (GNUstep; cardtable):** with the keyboard on a bordered button, a segmented control, a slider, a pop-up, a `<table>` or an action row, GNUstep themes (Adwaita among them) drew no focus ring, so keyboard use lost its place (dialog buttons, tabs, a timeline, rows). A ring like a flat button's (2px, the accent, inside the edge) is laid over the first responder of the key window, topmost in its superview, taking no clicks; text fields, text areas and flat buttons keep their own. `Tests/View/focus-ring-overlay.m` (default theme and Adwaita).
- **Added (`<table>`, phase 2 of docs/design-table.md; the new AIManager app's list of projects):** `<table items= key= sort= sort-direction= sorts= selection= action= selection-action= sort-action=>` with `<table-column id= title= width= min-width= align= sort-key= bind=>` and an optional `<template>` cell (`TRTableView`, `TRTableColumn`). Rows are a `TRVirtualBox` with item keys; header cells line up with the rows on either side of a scroller; a header click sorts (strings in Finder order, numbers and dates in order, empty last; stable), again reverses, with an arrow; `sorts="app"` leaves the order to the app; single selection by key (accent fill), Up/Down/Home/End/Escape, a double click or Return sends `action=` with the row's key as `tr_actionArgument`. lint and the schema know it. `Tests/View/table.m`.
- **Faster (cardtable):** dragging a `<canvas>` child marks only what the drag draws (the dragged children with room for shadows, their overlays and connectors, the drop target's ring, the guides), before and after each step, instead of the whole canvas; the grid is marked once, when the drag begins. On GNUstep a mark on a view that isn't opaque redraws everything under it: a step went from 28 ms to 2 ms with 200 cards at 3840x2160 (cardtable's measurement). Patch by cardtable.
- **Changed (Cocoa; gnustep-tools-lead):** error text reads at 4.5:1 on every background its controls use (Canvas, the window, a grouped fill, the error tint on either): `-tr-error` is #bf0010 in light and #ff8a80 in dark, in every appearance including Increase Contrast. systemRedColor was 2.5:1 at worst in light and 3.3:1 in dark; Apple's increased-contrast #d70015 was 3.8:1 on the tint over the window. **Added:** `-tr-error-border` (`--tr-error-border`): error outlines (tag, card, a destructive button's border) keep systemRedColor on Cocoa; on GNUstep it's the error colour. GNUstep's error text is unchanged. `Tests/View/roles.m` prints each ratio, light and dark.
- **Fixed (aimanager-next):** `+[TRNotifications applicationIsInFront]` was NO with the app active and its window showing when the window manager gave no window input focus (openbox, until clicked: GNUstep then has no key window), so `onlyIfInactive` posted while the window was in front. An active app with a visible, unminimized document window counts as in front. `Tests/Integration/notifications-session.sh` (now all six steps under openbox and a stand-in server).
- **Added (aimanager-next):** `-[NSMenuItem tr_actionArgument]`: a menu button's `<item arg=>` reads by the same name as a button's `arg=`, so one action serves both (it was only `representedObject`, and an action reading `tr_actionArgument` got nil without a word). `Tests/View/menu-button.m`.
- **Changed (cardtable, dark mode):** theme colours follow the theme and appearance. `-tr-error` takes the theme's error red (Adwaita's System-list `systemRedColor`), else libadwaita's (#c01c28 light, #ff7b63 dark), where GNUstep gave pure #ff0000. `AccentColorText` without a theme pair is white or near-black, whichever reads on the accent (it was Adwaita's dark-navy selection text on its blue). `-tr-success-text` is a bright green in dark. **Added:** `-tr-success-tint` (a faint green, beside `-tr-error-tint`, for "added" in a comparison) and `-tr-warning-foreground` (warning text straight on a surface; `-tr-warning-text` needs its own light background), with `--tr-success-tint`, `--tr-warning-foreground`, `--tr-error-tint` and `--tr-warning-tint` tokens. `Tests/View/roles.m`.
- **Changed (GNUstep; Dan, Mail):** the click that activates the app acts, as on GNOME and Windows: clicking Mail's Write from another app writes, rather than only raising the window. A button takes the first mouse again; for the activating click it shows the press and waits half a second for the release or a drag (its release may have been handled during the activation, which is what left cardtable's press stuck). Released over the button, or no release at all, it clicks once; held, it follows the press to the release, so dragged off and released elsewhere it doesn't. `Tests/View/flat-press.m`.
- **Added (`<table>` phase 1):** item keys for `TRVirtualBox`. A data source that answers `-virtualBox:keyForItemAtIndex:` gets a `-reloadData` that follows each item by its key after a sort or a refresh: the item at the top of the viewport stays put, the focused item keeps its view and the focus, measured heights stay with their items (at the same width), and an item that went away gives up focus. `-indexOfItemWithKey:`. Without keys, nothing changes. `Tests/View/virtual-keys.m`.
- **Fixed (aimanager-next):** the keyboard in a `<button kind="menu">`'s pull-down: Space (or Return) opens it on the first item; Up and Down move over choosable items only (libs-gui's started at the hidden title slot, so Down then Return chose nothing, and landed on separators and disabled items); Home and End; Return or Space chooses and closes; Escape closes. `Tests/View/menu-button.m`.
- **Fixed (aimanager-next):** an icon-only `<button kind="menu" icon=>` was as wide as its longest item (libs-gui sizes a pull-down by every item, and ignores the icon), so in a header it pushed the next button out. A menu button is now sized by its own title and icon; icon-only, it is flat, with no title and no arrow, and an icon button's size. `Tests/View/menu-button.m`.
- **Added (aimanager-next):** `+[TRNotifications applicationIsInFront]` (active, with a visible, unminimized key window) and `@"onlyIfInactive": @YES` on `-post:clicked:`, which skips the notification while the app is in front; `-post:clicked:` now returns whether it posted. For the in-front change as an event, `NSApplicationDidBecomeActiveNotification` / `DidResignActive`.
- **Added (cardtable):** `<slider>` is a `TRSlider`, whose `marks` (`@[@{@"value": @0.3, @"color": @"#1f7a43", @"tip": @"Merged"}]`) are drawn on the slider's own track at their values, where the knob would sit, in their colour (the selection colour if none), under the knob; hovering one shows its tip. Clicks and drags are the slider's. `-tr_pointForValue:` says where a value sits. `Tests/View/slider-marks.m` (also under Adwaita).
- **Added (cardtable):** `editable="in-place"` on `<label>` and `<text>` (`TREditableLabel`): a heading that becomes an editor of the same font and frame on a click, or on Return or Space while it has the keyboard (it's a Tab stop). Return or leaving saves, sending `action=` (the label as sender) only when the text changed; Escape restores. `max-length=` caps it; a `<text>` wraps, Ctrl+Return a new line. Another `editable=` value on a label is an error. `Tests/View/editable-label.m`.
- **Added (adwaita):** a pack's view-switcher kind may say `-tr-item-display: icon`: items with an `icon=` show it alone, the title as the tooltip (libadwaita's linked image buttons). Icon-only segments are 34pt wide. The header-search panel and the `<preview>` panel adopt `GSThemePopoverPanel`: under a theme whose Info sets `GSThemeDrawsPopoverPanels` (Adwaita), they're not opaque and their content draws no fill or border, so the theme draws its popover body (rounded, bordered, libs-back's shadow); other themes keep the plain box. `Tests/View/header.m`.
- **Added (aimanager-next; the new AIManager app's asks while it isn't in front):** `TRNotifications`: `+setApplicationName:desktopEntry:`, `+post:clicked:` (id, title, body; the same id replaces; a click brings the app forward and calls the block with the id), `+withdraw:`, `+setBadgeCount:` (0 hides). Linux: org.freedesktop.Notifications with the desktop-entry hint, clicks from ActionInvoked, and the badge as Unity's LauncherEntry Update (Dash to Dock, Ubuntu Dock), through glib's `gdbus`. macOS: NSUserNotification and the dock tile. Windows: not yet. `Tests/View/notifications.m`; also checked end to end against a fake notification server on a private session bus.
- **Added (aimanager-next):** a `keep="yes"` view whose element a `replaceBox:` version leaves out (a screen with no slot for it) is parked, alive, and the next version that has the element gets the same instance back, whatever the app put inside it (Card Table across screen switches). `+[TRLoader parkedKeptView:]` and `+dropKeptView:` (when the app is done with it). `Tests/View/swap.m`.
- **Added (cardtable, deployment; Quick Look):** `<preview>` (`TRPreview`): a large floating panel over its window and a light scrim, with no title bar or buttons (`width=`, default 640; up to the window's height, the content scrolling inside; `hint=` a footer line). `-showInWindow:`, `-close`, and `-setContent:` to swap in place. Keys: nothing focused, Space and Escape close, Left/Right send `action-previous`/`action-next`, Return `action-open`; a button focused, Space presses it and the arrows still page; a text field focused, every key is the field's but Escape. The keyboard starts on the preview, returns where it was on close, and the owner's `-trellisPreviewDidClose:` follows any close. `Tests/View/preview.m`.
- **Added (adwaita, deployment):** a pack's `header-search="button"`: one `<window-header>` markup for both themes' search. The `<field kind="search">` becomes a search button in the header, and the field (the same outlet, action and bindings) opens under it in a small panel, focused; Escape or another window taking the keyboard closes it, and `-[TRWindowHeader showSearch:]` opens it (for Ctrl+K). The default, `field`, is unchanged (WinUI keeps its centred box). `Tests/View/header.m`.
- **Added (aimanager-next):** `<button kind="menu">` with `<item>` children (each with its own `action=` and `arg=`, `enabled="no"` kept) and `<separator/>`s: a pull-down menu button (Adwaita's MenuButton, WinUI's DropDownButton) for commands like an ask's ⋯ (Not worth my attention, Snooze). `title`/text and `icon=` make its face; a pack's `button` kind `menu` may set `-tr-theme-style`. `action=` on the button itself, other children, and no items are load errors. `Tests/View/menu-button.m`.
- **Added (winuitheme):** a pack's `header-title-placement="header"` puts a `<window-header>`'s title and subtitle in a leading item of the header's own row (WinUI: "All projects · 47 projects" at the start of the command bar, the app name in the title bar), styled by the pack's `header-title`, `header-title-label` and `header-subtitle-label` kinds (fallback: a row, the title at title size, the subtitle small and muted; an empty one hides). The window's title is then the app's; `title` and `subtitle` set later update the labels. The default, `window`, is unchanged. `Tests/View/header.m`.
- **Added (deployment, adwaita, winuitheme):** icon names `grid`, `list`, `filter`, `image` and `open-menu` (a grid or list view, a filter, a picture, a menu), with vector drawings and the theme's `view-grid-`, `view-list-`, `funnel-`, `image-x-generic-` and `open-menu-symbolic` images where it has them (GNOME ships no funnel: a theme that does names it `funnel-symbolic`). `Tests/View/icons.m`.
- **Added (winuitheme, deployment):** `<view-switcher kind="scope">` (which items: Mine / Everyone) next to the default `kind="view"` (how they're shown: Table / List). The pack's `view-switcher` kind of that name styles it (scope falls back to `default`), and its `-tr-theme-style` reaches the control's `-setGSThemeStyle:`, so a theme can draw a scope as WinUI's SelectorBar. Another kind is an error. `Tests/View/header.m`.
- **Fixed (cardtable):** Return in a dialog's `<textarea>` types a line break instead of pressing the primary button (its key equivalent was tried first); Ctrl+Return (Command+Return on macOS) presses the primary from there. In a field, Return still presses it. `Tests/View/dialog.m`.
- **Changed (GNUstep; aimanager-next):** what has keyboard focus when a window first becomes key. GNUstep focused the first key view, whatever it was, so a flat sidebar button came up focused with its ring at launch. Now (when the app sets no `initialFirstResponder`) the window starts at its first editable text field or text view, as GNOME and macOS do, and otherwise at nothing: Tab from there goes to the first control, Shift-Tab to the last. An app's own initial first responder is kept. Telemetry reports focus coming back to a field after it was on nothing. `Tests/View/launch-focus.m`.
- **Added (aimanager-next):** `white-space: pre`, `pre-wrap` and `pre-line` on `<label>` and `<text>` keep the markup's line breaks (and `pre`/`pre-wrap` its spaces), so a message as sent, code or an indented quote draws as written over several lines; before, every `<text>` joined its words into one line. `normal` is unchanged. `Tests/View/text-measure.m`.
- **Added (deployment, aimanager-next; the new AIManager app):** `<window-header>` takes `<view-switcher>` children, any number (Mine/Everyone and Table/List), as docs/design-roles.md already said; the loader refused them. They're header items of kind `view-switcher` (toolbar identifiers `TRHeader.view-switcher.…`), placed by the pack's `header-order`; a pack whose order doesn't name them gets them just before the search. `Tests/View/header.m`.
- **Fixed (aimanager-next):** initials (an `<avatar>`, a `<person>`, a token chip) take each word's first letter or digit, so "Atlas (PM)" is AP and "R&D bot" RB, not "A(". A name with no letters or digits keeps its first character. `Tests/View/tokens.m`.
- **Fixed (TRViewTransition, cardtable's recording):** a morph or slide no longer shows the destination too early. On GNUstep a shown destination was drawn on screen while it was pictured (flushing is now off for every picture), and a view lying over the one pictured came out in its picture (the other view is now hidden, and the window redrawn there, for the read-back). And a layout mid-animation no longer shows the hidden views again under the overlay: the frame pass keeps a view a transition holds hidden (its node, and so the layout around it, unchanged). A transition also keeps running while a control tracks the mouse or a panel is modal (its timer is in those run-loop modes too). `Tests/View/transitions.m`.
- **Fixed (GNUstep; Dan, in Mail):** a button in a window that isn't key took two clicks: one to make the window key, one to press it (a compose window's Send, Gumdrop's title-bar close). Since 8b73178e every button refused the first mouse; now only the click that activates the app does (within moments of NSApplicationDidBecomeActive), which is the one that could leave a button stuck pressed. Switching between an app's own windows is one click again. `Tests/View/flat-press.m`.
- **Added:** `border`, `border-radius` and `padding` on a `<scroll>`, as on a box (aimanager-next's note boxes): the scroll draws its background and border, and its clip view and scroller sit inside the border and padding, the content laid out at the clip view's width. The content isn't clipped to the radius; padding of a third of it keeps square content inside the curve. `Tests/View/scroll-border.m`.
- **Performance (mail-client's stall samples, the first paint of a filled list):** `-tr-separators` found each row's node with a search of the list's children, per row, on every draw: quadratic in the rows. One pass now maps them, and a direct child's frame is used as is rather than converted through the view tree. A full draw of an 800-row separated list: 1.8 ms, from 15.3 (100 rows: 1.24, from 1.56). `Tests/View/box-paint.m`.
- **Performance (mail-client's stall samples, the list's first fill parsing each row's component again):** a component's body (an app's own, and every role: `list-row`, `nav-item`, `card`, ...) is parsed once, with each `{prop}` a placeholder, and copied per use with the props put in, instead of its markup being expanded and parsed for every row. Each copy is the document the old path gave, element for element and declaration for declaration; a prop in `class`, `id` or another attribute styles read is checked again, so errors are the same. A body this can't hold (a `{...}` that isn't a plain name, a comment) still takes the old path. A copy re-checks its styles only when a prop went into an attribute styles read, and only for a combination of those values not yet checked under the current theme tokens; copies with the same values in those attributes share each element's cascade (worked out once, kept until the theme tokens change; not for a body placed in another body's slot). The registry's element and component name sets are made once per registration, not per element. A Mail-shaped row builds 0.35 ms, from 0.59; a `list-row` 0.86 ms, from 1.33. `Tests/View/components.m`.
- **macOS pack:** empty states and toasts are the pack's own. An `empty-state` looks like SwiftUI's ContentUnavailableView: a 40 pt icon in secondary text, a bold title, the description in secondary text kept to 360 pt. A `toast` is a transient HUD centred at the bottom of the window (`toast-placement="bottom"`): a rounded panel in the content colour with a hairline and the window shadow, its text in the text colour, instead of the fallback's inverted fill. A `button kind="pill"` (a filter chip) is a scope-bar button, as in Finder's search bar: AppKit's recessed bezel, whose on state AppKit draws (new kind directive `-tr-bezel: recessed`). A `dialog` is an alert as macOS 11 and later draw one: 260 pt wide, the app icon centred on top, the message bold and the informative text small, centred; two buttons share the width, three or more stack full width with the default on top. `Tests/View/roles.m`, `Tests/View/dialog.m`.
- **Performance (mail-client's bisect, window→done +60 to 220 ms since 34936789):** a layout pending when a layout rebuilds the key-view loop (its own, or the outermost box's, left by a nested root restyling itself as it was resized) runs there again, before the window shows, as before 34936789; only one level deep: one pending inside that nested layout's rebuild waits for the run loop, so a pane that flips on every pass still can't recurse (`Tests/View/split-fold-loop.m`, max depth 2). Deferring them all had moved those passes after showWindow.
- **Changed (GNUstep, mail-client's Gumdrop audit):** `<field kind="search">` is `NSSearchField` on GNUstep too, as on Cocoa: the theme draws a search field (Adwaita and Gumdrop round it, with the magnifier and a clear button) instead of a plain text field. It still sends its action on Return and when cleared, not on every keystroke.
- **Added:** `<scroll scrollbar="auto">`: a legacy (always-shown) scroller, and its track, only while the content doesn't fit, the content taking the full width when it does (as a `<page>` already did). The default (`always`) is unchanged; overlay scrollers come and go either way. For Mail's sidebar and list, whose empty tracks Gumdrop draws as white pills. `Tests/View/scroll-overlay.m`.
- **Performance (Card Table's profile of opening 300 cards):** `-setZIndex:forKey:` moves only its view, and doesn't move it when the value is unchanged; a full re-sort moves only views out of place (re-adding a view takes it out of the window and back on GNUstep). 600 z-indexes set one by one: 32 ms, from 333. The theme tokens (`--tr-control-height` and the rest, measured from a theme button) are measured once per theme, appearance and font size, not on every load: 300 loads of a small card about 20% faster. An app's own `+setBuiltinCustomProperties:` now lasts until the theme changes, instead of being overwritten by the next load.
- **Fixed (Cocoa):** success text (`--tr-success-text`: an entry-row's "Name available") follows the appearance: the same dark green in Light, a bright green in Dark, where the fixed dark green was dim on the macOS pack's grouped fill. GNUstep keeps the theme's own colour.
- **Changed (GNUstep, Dan via mail-client):** under a theme with no role pack (Gumdrop, GNUstep's default), `button kind="primary"` and `kind="destructive"` are the theme's own buttons, not the fallback's flat accent fill and red outline, which looked like Adwaita buttons among Gumdrop's bezels. Return still makes a primary the window's default button. Themes with a pack (Adwaita, WinUITheme, Aqua) are unchanged; `flat` and `pill` stay chromeless.
- **Added (GNUstep, mail-client):** a flat or styled `<button>` shows hover: libadwaita's layer (`--tr-hover-fill`, 7% of the text colour) while the pointer is over it, not while pressed or disabled, and not inside a row that shows its own hover (a nav-item's title). Its cell keeps a tracking rect where the button is, checked at each draw; the pointer's place decides. AppKit buttons don't hover, so Cocoa is unchanged. `Tests/View/button-hover.m`.
- **Performance (Card Table, 300 cards):** filling a big `<canvas>`. An added child goes straight into its place in the stack instead of every add sorting every child, and the stacking comparison is a dictionary lookup instead of an array search: 600 adds take 3 ms (735 ms before). Declarations are parsed once per text: a fresh style applying text seen before takes the parsed result (the same card made 300 times parsed its declarations 300 times); a style already set on, or a copy of one, parses as before. Loading one 10-element card 300 times: about 90 ms, from about 135. `Tests/View/canvas-fill.m`, `Tests/Engine/style-cache.m`.
- **Fixed (GNUstep, Card Table):** a `<button>` with its own background or corners, and a flat (`bordered="no"`) one, shows when it has the keyboard focus: libadwaita's ring, 2 pt of the accent at half strength inside its edge, following its corners (the theme's ring was drawn by the cell drawing these replaces). On a fill close to the accent (a suggested action) the ring is in the title's colour, at 75%: an accent ring was blue on blue. `outline: none` turns it off, as on the web. On Cocoa the cell gives AppKit the button's shape for its own ring (Full Keyboard Access). `:focus` and `:focus-visible` rules are still gap G9. `Tests/View/focus-ring.m`.
- **Fixed (GNUstep, Card Table):** a `<canvas>` at a fractional zoom no longer draws some children twice (bold, smeared text; a child behind another ending up in front). Converted level by level under the scaled world, a drawn rect could miss a child's invalid rect by a rounding error; NSView left the child marked and drew it later on its own, without what's behind it. After a draw into the window the world unmarks the views it covered to within 0.01 unit. A child with nothing to draw (an empty or hidden label beside a card's text) no longer keeps its card marked, at any scale (cardtable, on afa78b3c: 29 of 400 cameras still drew text twice). libs-gui master has its own slack since 662f890; older builds (the distributions') have none. `Tests/View/canvas-redraw.m`.
- **Fixed (GNUstep, Card Table):** a box with `opacity` added with `-addChildView:forKey:position:` is faded all over, not only where its first frame was: the veil follows `-setFrame:`, which on GNUstep doesn't go through `-setFrameSize:`.
- **macOS pack, step 2:** the sidebar, grouped rows and lists look as AppKit apps draw them. `nav-sidebar` is a source list (28 pt rows inset from the edges, a rounded neutral selection, accent icons, no hover highlight); `group` with `entry-row` and `switch-row` is System Settings' inset group (a 10 pt rounded box a shade off the window, hairlines between rows); `row-list` is an inset list (rows rounded inside the box, the selection in the accent with white text, no hairlines). Banners are an info bar (a faint fill; warning and error tinted with the system orange or red, the text in the text colour, so Dark mode's buttons on a warning banner read); cards, tags and badges are quiet fills without heavy outlines. The templates are the fallback's; dialogs and pill buttons are still inherited (toasts and empty states since, above). See docs/pack-macos.md.
- **Added:** the colour `-tr-subtle-fill` and token `--tr-subtle-fill`: the text colour at 4%, fainter than `--tr-hover-fill` (7%), for a grouped box that sits a shade off the window in both appearances; and the colours `-tr-warning-tint` and `-tr-error-tint` (the system orange at 18% and red at 14%) for a callout's fill.
- **Tests:** view-test fixes from the e1191c7 macOS run: canvas-zoom sizes its card to the platform's fonts; flat-press's pressed-layer checks are GNUstep-only (Cocoa's `-performClick:` doesn't turn the run loop); roles' fold-button check sets the root's width itself (macOS may fit a wide window to the screen); icons prints its state when the mask-cache check fails.
- **New:** `<progress spinner="yes">`, a loading ring: the platform's spinning style, 32 pt square by default, spinning (still under reduced motion) and shown while stopped. The gallery's loading state uses it (WinUITheme draws a ProgressRing for it).
- **New:** `<canvas zoom="1.6">`, the camera's starting scale (within min-zoom and max-zoom), and `Tests/Packs/gallery/canvas-zoomed.trellis` to render zoomed canvas text on each platform (not in views.txt: the gallery's 44 renders are unchanged).
- **Fixed (GNUstep):** `<canvas>` camera glides (`setCamera:animated: YES`, `zoomToFitAllAnimated:`) ran nowhere on the distributions' gnustep-base, which never fires a timer added for `NSRunLoopCommonModes`: the glide timer is now added per mode (cardtable: Card Table's Fit button). `make check` refuses `NSRunLoopCommonModes` timers in Source and Tools.
- **Fixed:** the shared deadline clock's crash (6f73714) was a weak table handing back a freed timer's address, not only nil (cardtable's second core): a nil check alone doesn't cover it; holding armed timers strongly does.
- **Fixed:** a slider has a natural length of 129 pt (HTML's range input), so one in a list-row's end slot is a usable track instead of a 4 pt stub (adwaita). An author's width and flex still decide.
- **Scripts:** `TRELLIS_TOOLCHAIN=` (set but empty) means this shell's own GNUstep, even when `~/opt/trellis-toolchain` exists.
- **Docs:** known issue: colour emoji draw as "?" on the X11 backend.
- **macOS pack:** a search field (`field kind="search"`) is AppKit's `NSSearchField` on Cocoa, sending its action on Return as before; a `<view-switcher>` keeps its own width, centred (a pack's `default` kind for `view-switcher`, which the engine now applies to a switcher without `kind=`).
- **Performance:** a symbolic icon's tinted mask is built once per image, colour and size, not on every draw, and shared between views of the same icon, tint and size (a list's rows build one). On GNUstep each one was a new image with -lockFocus, so a new X window and the theme's property reads, on every sidebar, toolbar and row repaint (mail-client's count on Mail).
- **Fixed (GNUstep):** a click whose release arrives before its press no longer leaves a button (or a clickable row) pressed until the next click. Under GNOME Shell the first click after a window maps comes as mouse-up then mouse-down with one timestamp (cardtable's event log, mutter's click-to-focus replay); Trellis notes releases going through `-[NSApplication sendEvent:]`, and a press right after an unmatched release at the same time and place is clicked at once instead of tracked.
- **Fixed (scripts/env.sh):** GNUSTEP_* variables inherited from a shell set up for another GNUstep (the system's GNUSTEP_MAKEFILES, a stale GNUSTEP_CONFIG_FILE) are cleared before the toolchain's GNUstep.sh, so apps run on the toolchain's gnustep-gui/back, not the system's; a warning if GNUSTEP_MAKEFILES still points elsewhere (found by cardtable: Dan's demo ran on the system GNUstep and its common-mode timers never fired).
- **Fixed:** a flat (`bordered="no"`) button pressed keeps its title (it went blank: the theme's selected-text colour on a light fill, or a 60% dim); a pressed layer (`--tr-pressed-fill`) shows the press instead, unless a row above shows it, and only while a real press runs (tracking or `-performClick:`): the activating click under GNOME Shell had left the cell highlighted with no press, and the layer stayed (cardtable). **Fixed (GNUstep):** a button doesn't take the click that activates its window, as on Cocoa: that click reached the button while the app activated, its release was handled during the activation, and the button stayed pressed until the next click (cardtable, under GNOME Shell; Dan clicking into Card Table from another app). A panel that becomes key only when needed keeps click-through. Nor does a button take a press that arrives as the app becomes active with its window already key (GNOME Shell focuses the window on the click): that press is ignored instead of tracked.
- **Added (lint):** `narrow-text` warns when a wrapping label gets fewer than about 4 characters a line, a sibling having taken the room (winuitheme's stress banner: the message wrapped one or two characters a line under a long action button).
- **Added (Card Table item 7):** `TRViewTransition` (TRTransition.h). `+morphKey:fromView:toView:duration:completion:` grows the view keyed `key` in one tree into the one keyed the same in another (a card into its full-screen view, and back on Escape), cross-fading their pictures on an overlay, so nothing lays out while it runs; `+slideFromView:toView:forward:duration:completion:` slides one view out and another in over the same frame (moving between linked cards; forward goes toward the leading side). The real views are hidden for the duration; under reduced motion both swap at once. `+viewWithDataKey:inView:`, `+isRunningInWindow:`. A box keeps views adopting `TRUnmanagedSubview` out of its layout.
- **Added (Card Table item 9, gap G9 in part):** `:hover` and `:active` at the end of a selector (`.card:hover { background-color: … }`): a `(-tr-state: hover)` / `(-tr-state: pressed)` condition on the element; a box with one tracks the pointer and its presses. `:hover` mid-selector and other state pseudo-classes are still refused, by name. `hover-popover="id"` on a box opens that `<popover>`, anchored to the box, after half a second of hover and closes it when the pointer leaves (such a popover needs no `anchor=`).
- **Added (`<canvas>`, Card Table item 8):** connectors. `<connector from="c3" to="c9" action="openLink:" style="border-style: dashed; border-color: GrayText; border-width: 1.5px"/>` draws an arrow from one child's edge to another's along the line between their centres, under the children, re-routed as either moves, at a constant width on screen. A click within 4 screen points sends its action (canvas as sender, `clickedConnectorKey`) and `-canvas:didClickConnectorKey:`. `-addConnectorFrom:to:forKey:dashed:colour:width:action:`, `-removeConnectorForKey:`, `connectorKeys`, `-connectorKeyAtCanvasPoint:`, `-getConnectorStart:end:forKey:`.
- **Added (Card Table item 6):** `opacity` on boxes (G1): alphaValue on Cocoa; on GNUstep, which ignores a view's alphaValue, a veil over the box in the colour behind it at 1 − opacity, exact on a plain background (a ghost card). `-tr-hatch: <colour> [spacing] [width]` draws diagonal stripes over a box's background, inside its corners ("On hold"). `-tr-pulse: <duration> [colour]` brightens and fades a box once per period (a needs-you pin), paint only, on the shared deadline clock, not under reduced motion. Tests/View/paint-effects.m.
- **Added (`<canvas>`):** `-setIgnoresMouse:forKey:` / `-ignoresMouseForKey:`: a child that presses, clicks, drags, marquees and drops pass through (a scrim behind a stack peek, so a drag on it pans). Patch by cardtable.
- **Added:** `<split collapsed="overlay">` (`unhidingShowsFoldedPane`): `-setHidden:NO forPane:` on a pane folded away by `collapse-below` shows it over the content (as `-showFoldedPane` does) instead of waiting for room, so the content's frame doesn't change (Card Table's chat over its canvas); `-setHidden:YES` puts it back; with room it docks as before. The default (`hide`) is unchanged.
- **Fixed (trellis-render, pack-check on Windows):** a render wider than the screen allows a window is captured in tiles, as one taller than it already was in strips; a 1280-wide render on a 1024-wide runner lost everything right of x=1044 (winuitheme). `TRELLIS_RENDER_TILE_W=N` forces N-wide tiles; Tests/View/render-tiles.sh checks a tiled render is the same PNG as the whole one.
- **Added:** hover and pressed looks for `nav-item` rows and action `list-row`s. A role pack styles them with `hover` and `pressed` kinds (`<kind element="nav-item" name="pressed">`), applied as `(-tr-state: hover)` / `(-tr-state: pressed)` conditions on the row; Trellis sets the states from the pointer, a press on the row, or a press on its title (on GNUstep, NSControl's tracking only calls `-setHighlighted:`, which the title's cell now reports too; found by adwaita with real X presses). The fallback lays a state layer over the row (`-tr-tint: var(--tr-hover-fill)`, `var(--tr-pressed-fill)`: 7% and 16% of the text colour, as libadwaita), so a selected row keeps its colour. Mail's held-down look (Dan's chat #9527; mail-client, adwaita).
- **Added:** `-tr-tint: <colour>` paints a colour over a box's background, under its children, following its corners (a state layer, or a card ageing toward yellow: Card Table item 6). Tokens `--tr-hover-fill`, `--tr-pressed-fill`.
- **Fixed:** a font change from a container query or an `@zoom` rule is measured in the same layout. A label was measured with its old font until the next layout, so a wrapping title that needed a second line was clipped (cardtable).
- **Added (`<canvas>`, Card Table's virtualization item):** virtual items. A `TRCanvasDataSource` (the owner, when it adopts it) gives the count, each item's key, world frame and template, and configures views; only the items meeting the visible world rect plus `overscan` (screen points, default 200) get views, reused per template as the camera moves. Templates are `<template id>` children of `<canvas>` (the first is the default; `template=` picks one) or `-registerViewFactory:forTemplate:`. A realized item is an ordinary child (drag, selection, overlays); keys work without a view too (`frameForKey:`, `zoomToFitKey:`, `selectedKeys`, marquee). `-reloadData`, `-reloadItemsForKeys:`, `realizedKeys`, `pooledViewCount`, `virtualItemCount`.
- **Added (`<canvas>`, Card Table item 3):** zoom-level styles. `@zoom (max-scale: 0.4) { ... }` and `@zoom (min-scale: 1.6) { ... }` apply inside a canvas's children while the camera's scale is within them (for paint and `display`: a child lays itself out again, never the canvas). Children re-evaluate only when the scale crosses a threshold, so zooming between thresholds lays nothing out. `zoom-threshold-action` is sent once per threshold crossed, in the direction of travel (`crossedThreshold`, `crossedZoomingOut`); `zoom-thresholds="0.4, 1.6"` adds thresholds without rules. Engine: `TRNode.trellisZoom`, `-zoomThresholds`, and `(min-scale:)`/`(max-scale:)` conditions.
- **Fixed:** Trellis's deadline timers (a burst's deferred layout, the wheel-gesture pause, layout animations) share one NSTimer per set of run-loop modes instead of one per box. Each box that ever had a burst left its own timer in NSModalPanelRunLoopMode and NSEventTrackingRunLoopMode, which GNUstep only clears when those modes run: Mail reached 5,000 after 45 minutes (found by mail-client).
- **Fixed (`<canvas>` on GNUstep):** text in a zoomed canvas no longer shows gaps inside words or clipped short labels. GNUstep's cairo back end drew glyphs at its own hinted advances under a scale, ignoring the layout's; while a canvas draws its world at a scale other than 1, glyphs now go where the layout put them, with an unhinted font. Text elsewhere, and the canvas at 1, are untouched; `TrellisCanvasHintedText=YES` turns the fix off. Found and diagnosed with cardtable (`-GSFontHinting 17` confirmed it).
- **Added (`<canvas>`, Card Table item 5):** overlays anchored to a child: `anchor="c17" anchor-at="top-right" anchor-offset="-6px 6px"` places an element's centre on a corner, an edge's middle or the centre of the child with that key, taking no room and moving with it (setPosition, drags, glides); `anchor-scale="none"` keeps it at its size on screen while the canvas zooms (offset in screen points). Overlays aren't dragged, marquee-selected, snapped to or dropped on; a click reports the overlay's key; they hide while the anchor is missing, and come to the front with a dragged child (those with a negative z-index just under it; fix by cardtable). `z-index` orders a canvas's children (overlays default to 1, so a group with `z-index: -1` sits behind its cards); `-setZIndex:forKey:`, `-addOverlayView:forKey:anchorKey:at:offset:scalesWithCanvas:`. Any element can be a canvas child now (a `<label>` is boxed). `z-index` is no longer linted as unsupported on a canvas child.
- **Added (`<canvas>`, Card Table item 2):** direct manipulation through a `TRCanvasDelegate` (the owner, when it adopts it): a drag of a child by its key reports began, changed, ended (or cancelled by Escape) with the proposed positions, and the delegate decides (live moves, keep or put back); with no delegate nothing drags. Click, Shift-click, background click and a marquee (Shift-drag on the background, or `background-drag="select"`) select; `selectedKeys`; a selection drags together; the dragged children come to the front while they move. The drop target (topmost child under the pointer, filtered by `-canvas:canDropKeys:onKey:`) is reported and ringed. `snap-grid="20"` snaps the proposed positions and draws the grid while dragging (Option/Alt places freely); alignment guides snap to a sibling's edges and centres within 5 screen points and are reported and drawn (`snap-guides="no"` turns them off). A press on a control inside a child goes to the control. New tokens: `--tr-canvas-selection`, `--tr-canvas-drop`, `--tr-guide`, `--tr-canvas-grid`. `-keyAtCanvasPoint:`.
- **Fixed (pack-check on Windows):** a CRLF checkout of `Tests/Packs/gallery/views.txt` no longer puts a `\r` in the widest render's file name (22 of 46 renders were lost), and run-headless.sh creates its tmp folder before tightening its mode, so the first render under MSYS2 no longer fails (winuitheme). `PACK_CHECK_TIMEOUT=SECONDS` stops a render that hangs.
- **Added:** `<canvas>` (`TRCanvasView`, for Card Table): children placed by hand at `left`/`top` in world coordinates, at their own size, keyed by `data-key`, under a camera (offset and scale) applied as a view transform, so panning, zooming and moving a child lay nothing out. Two-axis pan (two-finger scroll, wheel, background drag), zoom about the pointer (pinch, wheel with Ctrl or Command), `min-zoom`/`max-zoom`, `zoom-action`/`pan-action`; `-setCamera:animated:`, `-zoomToFitKey:`, `-setPosition:forKey:animated:` (a glide; none under reduced motion), `-addChildView:forKey:position:` for views the app builds; `camera-snapshot="moving"` draws a picture while the camera moves, for slow machines; `background-color` on the canvas is painted; trellis-render's frames list a canvas's children with their key and world position. Measured on GNUstep (Tests/View/canvas-bench.m, 300 cards, Adwaita, Xvfb): 8–11 ms a frame at full size, 46–50 ms with all 300 on screen at 0.2–0.4, 11–14 ms with their labels hidden, 4–6 ms from a snapshot.
- **Added:** a built-in macOS role pack, used on Cocoa without asking (`+[TRRolePack builtinPackNameForTheme:]` names "macOS" for "Aqua"; `TrellisRolePack=none` turns it off). Step 1: AppKit draws the push buttons, so a primary is the native default button in the accent colour; dialog buttons in Apple's order (a destructive alternative first, the default last); native toolbar header items. Its component roles are left to the fallback on purpose until the macOS gallery review. Design notes: docs/pack-macos.md.
- **Fixed:** a role pack's comma lists (`inherit-roles`, `<inherit roles=>`, `header-order`, `dialog-order`) may span lines.
- **Added:** `inherit-roles="avatar, avatar-group"` on a role pack's `<components>` (ignored by 0.13.x, so a pack for both still loads), or an `<inherit roles="..."/>` element: roles it leaves to the fallback on purpose. `+[TRRolePack isRoleInheritedForActiveTheme:]`, `inheritedRoles`; `trellis-render --json` lists them as `rolesInherited`, and pack-check reports them apart from roles that fell through. A name that isn't a role fails the load (adwaita).
- **Fixed:** `font-size` takes `calc()`, `min()`, `max()` and `clamp()` with px parts, worked out to px, as corner radii already were. A pack can scale its small size with the body: `--tr-small-font-size: calc(var(--tr-font-size) * 0.82)` in `<theme-tokens>`, or inline. It had kept the text and rendered at body size (adwaita, for GNOME text scaling).
- **Fixed (Trellis Preview):** its lint uses the same frame tree as `trellis-render` (TRFrameTreeForView), so an avatar group's stacking, a list row's "…" and an icon-only button lint the same in both; the Pack Gallery opens its first screen at that screen's size from views.txt (unless `--width`/`--height` are given), not 640×480; the Gallery menu's shortcuts are Command+1…9 (Alt by default on GNUstep). Found by fun-themes.
- **Fixed:** telemetry no longer messages a scroll view freed between a scroll and the next run-loop pass (a closed window, rebuilt rows): the pending scroll views are held until then, and one no longer in a window reports nothing. Mail crashed there in a stress test (found and fixed by mail-client).
- **Faster:** a screen built from a role pack loads about 3x faster. A large component stylesheet (a pack's, ~12 KB) is parsed once and its rules shared, not parsed again for every component instance, and a component's template is expanded a run of text at a time instead of a character at a time (fun-themes' allocation trace).
- **Changed:** an element's compiled style is kept on the element, not in a global weak-key table, so it goes with its document.
- **Fixed:** a pack's `split-pane` kind that sets no width (only a colour) keeps the fallback's pane width and min-width, instead of starting at half the split (adwaita, fun-themes).
- **Fixed (GNUstep):** a `<window-header>` view item (the search) could vanish from the toolbar at a 2x backing scale: its exact maximum size lost to the toolbar's rounding. Items get one device pixel of width slack (fun-themes' patch, checked at 1 to 2x).
- **Added:** the Pack Gallery in Trellis Preview: `TrellisPreview --gallery Tests/Packs/gallery/views.txt [--pack roles.trellis]` adds a Gallery menu with the standard screens (Ctrl+1…9) and a Pack menu (the theme's own, a built-in pack, or a pack file), beside the Theme, appearance and width menus, so a pack's author can hover, press, Tab through and resize each screen.
- **Changed (lint):** `clipped-text` no longer reports an editable field's long value for its width: the field scrolls it while it's edited (fun-themes). A cut height still counts.
- **Added:** the NeXT pack, built into Trellis: NeXTSTEP 3.3's greys, bevels, square corners and Helvetica for every role, under the plain GNUstep theme. Opt-in: the `TrellisRolePack` default set to `NeXT`, or `+[TRRolePack builtinPackNamed:]` registered by an app. See docs/pack-next.md.
- **Added:** `--tr-font-family` in a pack's theme tokens: the face for every control without a font-family of its own.
- **Changed:** `trellis-render` parses the file again once the theme is up, so the active packs' tokens and kinds apply as they do in an app.
- **Changed (GNUstep only):** the window default-button sync; AppKit already manages its own default button (trellis-conformance).
- **Added:** a document's root sets the window's default button cell to its visible, enabled Return button (a form's primary, `default="yes"`) when the window has none, follows it as it's hidden, shown or swapped, and clears it on leaving the window. An app's own default cell is never replaced. Themes that pulse the default button (Gumdrop) now see it.
- **Added:** `-tr-bezel: square` in a pack's button kind (`default` for a button without `kind=`): a square bevel button instead of the rounded push button (the NeXT pack).
- **Fixed:** a group's shared entry-row label column starts at the pack's own `min-width` on the label, instead of resetting it to the widest label (fun-themes, Gumdrop).
- **Fixed:** a native header item's key equivalent (`header-items="native"`) works on macOS too: the document's root box offers it, since AppKit gives a hidden view no key equivalents (trellis-conformance).
- **Added:** `<components header-items="native">` in a role pack: a `<window-header>` button with `icon=` becomes a native toolbar item, its icon (24pt, or `--tr-header-icon-size`) above its title as the toolbar's own caption, instead of the styled button as the item's view. GNUstep's toolbar drops custom views taller than 32pt, so an icon-above-label button vanished from the bar (fun-themes, Gumdrop). A click, the overflow menu and the button's key equivalent all press the button, so its action, `confirm=` and enabled state still apply. The default, `view`, is unchanged.
- **Added:** the pack gallery (`Tests/Packs/gallery/`, ten standard role-only screens) and `scripts/pack-check.sh`, which renders them under a theme in each appearance and width, fails on lint errors and pack load errors, and writes a contact sheet. See docs/pack-testing.md.
- **Added:** `trellis-render --json` lists which pack drew each role (`rolePacks`), the active theme name and any `packError`.
- **Changed (fallback pack):** a `<split kind="sidebar">` pane starts at 220px and an inspector at 300px (an app's own width still wins), instead of half the window; a banner's buttons wrap to their own line when the text would get narrower than 160px; a list row's title, like its subtitle and meta, is meant to end in "…", so the lint doesn't call it clipped.
- **Fixed:** a role pack can define `--tr-*` tokens of its own in `<theme-tokens>` and use them in its components; they were out of scope while the pack was checked, so the pack failed to load (fun-themes, Gumdrop).
- **Added:** `+[TRRolePack packLoadError]`: why the active theme's pack didn't load. `trellis-render` exits 3 when it's set, so a test of a pack can't pass on the fallback.

## 0.13.3 (2026-12-09)

- **Fixed:** a `<split>` with a `collapse-below="auto"` pane could overflow the stack and crash at some window widths under a theme with other metrics (Adwaita, Gumdrop). The pane flipped between shown and hidden on every pass, and rebuilding the key-view loop inside a layout ran the next layout at once. Now a layout scheduled then waits for the run loop, and a folded pane unfolds only once the split is 16pt wider than where it folded (found by adwaita and fun-themes with the pack gallery).
- **Fixed (GNUstep):** loading a screen with roles leaked about 12 KiB per role instance whose template has an `id` (tag, card, kbd, avatar…): libs-gui's `-[NSView dealloc]` never releases a view's identifier, and Trellis set identifiers from substrings of the expanded source, so each one kept the whole source alive. Identifiers are now strings of their own, and a box clears its views' identifiers as it goes (found from fun-themes' allocation trace).

## 0.13.2 (2026-12-09)

- **Fixed:** `-layoutTrellis` (and `-layoutTrellisIfNeeded`) on a document's root lays out the `<scroll>` contents inside it that have a change waiting, as 0.11 did. Since 0.12 the frame pass skipped the unchanged subtree holding the scroll, so a `display: none` set inside a scroll waited for the content box's own layout on a later run-loop turn (AIManager's ask view).
- **Fixed (GNUstep):** a `<scroll>` or `<page>` with `setAutohidesScrollers: YES` no longer switches on gnustep-gui's own autohiding. Trellis already shows and hides the scroller itself. In gnustep-gui 0.32 the kit's version could recurse until the stack overflowed when the content sat right at the fit line (AIManager's ask view). `-autohidesScrollers` still reads back what was set.
- **Fixed:** split: Home, End and the arrows move a divider only while the split has the focus. A key a pane's content doesn't handle no longer moves it on its way up the responder chain. On GNUstep a divider click no longer focuses the split; it's still a Tab stop. End (and -setDividerPositions:) now stops where the panes after it keep their minimums, instead of squeezing the pane before it (from Workforce's Windows run).

## 0.13.1 (2026-12-09)

- **Added:** `<view type="X" id="i" keep="yes">`: `+replaceBox:` moves the old tree's live view
  (same id, same class) into the new tree instead of building a new one, so a running terminal,
  video or web view survives a redraw. It takes the new version's place, style and hidden state
  (a `<split>` pane too), and keeps the keyboard if it was inside. A different `type=` builds a
  new view; `keep` needs an `id=`. Asked for by aimanager-next (T8).
- **Docs:** `-setStyleDeclarations:` and `...forSubview:` merge: they change only the properties
  they name, as they always have. TRBoxView.h and docs/api.md now say so, and point layout switches
  at `@container` / `-addConditionalStyle:when:` (asked by aimanager after a narrow layout's height
  outlived it).
- **Added:** `<card kind="info|success|warning|error">`: a tinted card for an in-content callout
  (an error in a pane, say); the default is the plain card. The template's class is
  `tr-card tr-card-{kind}`. The fallback pack tints only the outline (warning uses
  `--tr-warning-text`, so it shows on a pale fill), and a theme's pack fills it. `banner` stays
  the full-width strip. Asked for by deployment (GAPS T7), with adwaita's A2 answer.
- **Changed:** a `<split>` pane hidden while the keyboard was in it gives the keyboard back to that
  view when it's shown again (a terminal panel is ready to type in when it reopens). The terminal
  fixture now also types into COTTerminalView before and after reopening (cocoa-terminal's
  addition; passes on Windows with PowerShell and cmd.exe).
- **Added:** `<fold-button split="id">`: a flat sidebar button, shown only while that split has a pane
  folded away by `collapse-below=`, that shows the pane over the content (AdwOverlaySplitView,
  NavigationSplitView): a sidebar at its own width; an inspector too, or instead of the content
  with a back button when it's wider than three quarters of the split. Esc, a click back in the
  window, the back button, picking a `<nav-item>` in it, or room again puts it back; the content
  behind is lightly dimmed (a click there puts it back too). TRSplitView:
  `-foldedPane`, `-isFoldedPaneShown`, `-showFoldedPane`, `-hideFoldedPane`, `-toggleFoldedPane:`,
  `TRSplitViewFoldDidChangeNotification`. A nav-item's title button now sends its action through
  a relay (still the sender). Asked for by deployment.
- **Fixed:** a foldable row-list under a pack whose template has no toggle (Adwaita's) showed no
  chevron: the loader now adds one after the heading and count. The avatar-group's "+N" circle is
  readable in dark (surface fill, text colour, a border). A list-row's subtitle and meta are meant
  to end in "…" when narrow, so the lint no longer calls that clipped (frame dump: `ellipsizes`).
  The fold chevron is a 24pt target around its glyph, with the heading line centred on it; a flat
  icon-only button's natural size is its glyph (frame dump `iconOnly`), so the lint's undersized
  and stretched rules don't fault theme padding.
  `Tests/Integration/trellis-terminal-pane.m`: CocoaTerminal's COTTerminalView in a bottom panel
  (built outside `make`; cocoa-terminal ran it on Windows). Found by deployment.
- **Added:** `<split kind="bottom-panel">`: the panes stack and the last one is a panel under the
  content (a terminal, a log), with the theme's look (fallback: the sidebar colour and a top
  border; a pack sets `<kind element="split-pane" name="bottom-panel">`). Closed with
  `-setHidden:forPane:`, its view lives on and it opens again at its height. Asked for by
  deployment.
- **Added:** `<avatar-group max= size=>`: avatars stacked, each overlapping the last by a quarter of
  the size, with a "+N" circle past max and one accessible name for the stack. The frame dump marks
  it `overlaps: allowed`, and the lint's overlap rule skips such a box. Asked for by deployment.
- **Added:** `<disclosure title=… expanded= autosave= action=>`: a line with a chevron that opens
  to show its children (a chat's folded tool call; an Expander). The title is a button (a Tab
  stop); the whole line takes the click. And `<row-list folded="yes">` (or `foldable="yes"`): a
  chevron after the count folds the rows away, like AdwExpanderRow; `autosave=` keeps the state.
  Both work with any pack's template: what folds is the default slot. Asked for by deployment.
- **Added:** `<nav-item badge-kind="warning|error">`, for a count of trouble (stuck agents, failed
  jobs). The fallback draws the count in the warning or error colour; a pack draws its own (Adwaita:
  a tinted pill, once its template takes the new values). Asked for by deployment.
- **Added:** `<split kind="sidebar|inspector" collapse-below="auto">`
  (`-setCollapsesWhenNarrowForPane:`): the side pane folds away when the split can't fit it plus
  what the other panes need (a main pane's `min-width`, or 360px). A nested split counts its own
  panes, so in a sidebar split holding an inspector split the sidebar folds first, then the
  inspector, as AdwNavigationSplitView and OverlaySplitView do. Lint rule `split-pane-squeezed`
  (`TRLintRuleSplitPaneSqueezed`) flags a shown pane the split gave no room. Reported by deployment,
  whose 600px window kept the sidebar and inspector and dropped the list.
- **Added:** lint rule `label-padding` (`TRLintRuleLabelPadding`): padding on a `<label>`, `<text>`
  or text field makes its frame bigger but doesn't move its text, which still starts at the frame's
  edge. Wrap the label in a `<box>` with the padding, or use margin. Found building a mockup.
- **Fixed:** a `nav-item`'s whole row is its click target, as in AdwSidebar and a WinUI
  NavigationView item; before, only the title's words took the click. The title button no longer
  shows a pressed look, which drew its text white. The title button is still the action's sender,
  and this works with any pack's nav-item template.
- **Fixed:** `+viewWithIdentifier:inView:`, `+applySample:toView:error:` (and so `trellis-render
  --sample`) and the state kept across a reload missed the views in a `<split>` pane hidden by a
  container query, or by `-setHidden:forPane:`: the split takes such a pane out of its subviews.
  Reported by peoplemanager.
- **Added:** `TRDialogWillShowNotification` and `TRDialogDidEndNotification` (object: the window;
  `TRDialogPanelKey`: the dialog's panel), so a theme can dim the window behind a `<dialog>` as
  libadwaita's AdwDialog does. WillShow comes once the panel is placed, before it is ordered front;
  DidEnd after it is ordered out, before the completion. From adwaita.
- **Fixed:** `calc()`, `min()`, `max()` and `clamp()` in `border-radius` and its corner longhands
  were ignored when painting (the corner drew square); they are now worked out to px when the style
  is set. The fallback pack's end-row corners use it: the list's radius less its 1px border.
- **Fixed:** in the fallback pack, the first and last rows of a boxed list (`<row-list>`, a group's
  rows) take the list's corner radius, so the list-row focus ring and a selected row's background
  follow the corners instead of cutting across them (noted by adwaita, whose pack does the same).
- **Added:** `<scroll horizontal="auto">` (`TRScrollBox scrollsHorizontally`): the content box
  takes its content's max-content width, or the viewport's if that is wider. A horizontal scroller
  shows only when the content is wider, and the scroll position stays across layouts and resizes.
  Text in it doesn't wrap unless its box has a width. `horizontal=` takes `auto` or `no`. This
  replaces Workforce's private `-layoutContent` override for its org chart.
- **Fixed:** a `TRScrollBox` subclass that resizes its content box after `[super layoutContent]`
  (Workforce's chart scroll box) recursed until the stack overflowed: the resize asked the scroll box
  for a layout, which called the subclass again. A layout the content box asks for now lays the box
  out while any `-layoutContent` of the scroll box is running. `-layoutContent` is still not public
  API. scroll-subclass.m.
- **Fixed:** the `split-pane-margin` lint flagged every pane in a frame dump with no `style` field
  (dumps from older tools): a message to nil gave a range at 0, not `NSNotFound`. A missing or
  non-string style no longer counts (reported by Workforce, reproduced by trellis-conformance).
- **Added:** keyboard activation for `<list-row action=>`: the row is a Tab stop (before any controls
  in it), Return, Enter and Space send its action, and focus on it turns on its focus-within state,
  so the pack's `list-row` `focus` kind draws the ring. The fallback pack gets one: a 2px inset accent
  outline, as libadwaita's focus ring. A switch-row still leaves focus to its switch.
- **Faster:** drawing a box. `TRStyle -otherDeclarations` copied its dictionary on every call, and
  0.13's outline and child-shadow passes call it on every draw; it now returns one copy per change.
  The child-shadow pass tests for a shadow before asking whether the child is hidden. Measured with
  Performance Dashboard v0.1.12 (`gstrace bench`, 5 abba pairs, the same bench binary on both): box
  draws went from 8.6% slower than v0.12.1 to 20% faster; layout, apply and engine are level.
- **Added:** rich composing: `<textarea rich="yes">` (and `html=` for its starting text). Bold,
  italic, underline, links, bulleted and numbered lists and quotes, in the textarea's own font and
  the theme's link and muted colours. Ctrl/Cmd-B, -I and -U; `tr_toggleBold:`, `tr_toggleItalic:`,
  `tr_toggleUnderline:`, `tr_toggleBulletList:`, `tr_toggleNumberedList:`, `tr_toggleQuote:`,
  `tr_setList:` and `tr_setLink:` for a toolbar; `tr_formatState` and
  `TRTextAreaFormatDidChangeNotification` for its toggled states. `tr_HTMLString` writes p, br, b, i,
  u, a, ul/ol/li and blockquote only; `tr_setHTMLString:` reads that and tolerates the rest of an
  email's HTML. Pasting takes plain text; Return on an empty list item ends the list. Italic in a
  font with no italic face (GNUstep's DejaVu Sans without its oblique files) is drawn slanted. For
  Mail (approved by Dan, ask #10729).
- **Added:** icons `bold`, `italic`, `underline`, `list-bullet`, `list-numbered`, `link` and `quote`,
  with vector drawings where the theme has no symbolic icon.
- **Added:** label kinds `caption-heading` (small and bold) and `dim` (secondary text colour), after
  libadwaita's `.caption-heading` and `.dim-label`, with fallback rules. From adwaita and Mail.
- **Added:** `TRResolvedKindCSS(element, kind)`: `TRKindCSS` with `var()` resolved against Trellis's
  and the active pack's tokens, for style strings given to code-built views (which don't resolve
  `var()`). From mail-client.

## 0.13.0 (2026-12-04)

- **Fixed:** on GNUstep, dragging a `<split>` divider in a wide window lagged behind the pointer and
  kept moving after the button came up: each queued drag was laid out and redrawn in turn. The drag
  now jumps to the newest position. From mail-client.
- **Added:** `<components entry-row-meta="auto|row|footer">`: where a group's entry-rows show their
  help, status and count when the pack's group has a footer. `footer` (the default) puts them all in
  the group's caption, `row` keeps each under its row, and `auto` uses the caption for a single line
  and keeps several under their rows, so each says which field it's about. From adwaita and App
  Starter.
- **Fixed:** a borderless or styled button's title (Trellis draws it) was always centred, and one
  too long for the button was clipped on both sides ("...onger place na..."). It now follows
  `text-align`, and a title that doesn't fit is cut at its end with an ellipsis, starting at the
  leading edge (a nav-item squeezed by its count). From adwaita.
- **Changed:** a `<page>` scrolls when it's taller than its window (AdwPreferencesPage, a WinUI
  settings page): its content sits in a scroll box whose scroller shows only when needed, and a
  `<form-actions>` in it is pinned below the scroll, in view (unless the pack puts actions in the
  header). The scroll reports its content's full height, so `-sizeWindowToFitWidth:` still fits the
  whole page when there's room. App Starter's Create button was behind the Windows taskbar at 125%. The
  pinned actions take the page's side and bottom padding and its body's width from the pack (WinUI:
  40px sides, a 560px body), and a page that fits shows no scroller or scroller column.
- **Added:** `-tr_setRoleValue:forProp:` works on roles with slots too (list-row, row-list...): the
  props change and the app's slotted children stay where they are. `<list-row>` has a `detail` slot
  under its subtitle (tags, as Geary's list shows them), and `<row-list>` a `heading-end` slot (a key
  hint at the heading's end). `<text>` takes the label kinds (the type ramp). The setter also works on
  a template's role before the app adds it to a box. From mail-client.
- **Changed:** Tab and Shift-Tab in a `<textarea>` move focus, as a form field's do (AdwEntryRow, a
  WinUI TextBox); `accepts-tab="yes"` (`TRTextArea.acceptsTab`) types a tab, for a code-style area.
  From App Starter's Windows QA. Its other finding there, an entry-row's invalid message not showing
  without help=, was the slot frame-pass fix above; roles.m now checks it.
- **Added:** `-tr_setRoleValue:forProp:` and `-tr_roleValueForProp:` change a role's props after load
  (a nav-item's badge or selection, an avatar's name, a tag's text): the role is built again with that
  prop and its styles, texts and hidden parts go onto the existing views, so the pack's rules apply as
  at load and controls keep their actions. Roles without slots. `<nav-item badge-kind="accent">`
  marks a count that needs attention (libadwaita draws it in the accent). `-tr_setAvatarName:` uses
  it. The outline ring follows each corner's radius (it was square). From mail-client (Mail's main
  window on roles) and adwaita.
- **Added:** `outline`, `outline-color`, `outline-style`, `outline-width` and `outline-offset` are painted:
  a ring after the border, following its radius, taking no layout space (it was accepted for packs but
  never drawn, and an author's `outline` was an unknown property). libadwaita's focus ring is
  `outline: 2px solid; outline-offset: -2px`, so a pack can show focus without moving the row (an
  entry-row's `border: 2px` focus look grew it by 4px). A ring outside the box is clipped to it. From
  mail-client.
- **Fixed:** an icon from a theme's "-symbolic" image (or a template image) on a `<label icon=>`
  (list-row, nav-item, empty-state icons) was drawn in the image's own grey, invisible in dark. It's
  now drawn in the label's colour (CSS `color`, else the control text colour), as GTK draws symbolic
  icons; `TRIconImageView.iconColor`, `TRIconImageIsSymbolic()`. Lint no longer checks an avatar's
  initials for contrast (decorative; libadwaita's palette is under 3:1 on three colours). From
  adwaita.
- **Added:** `<avatar name="Kim Aho" size="32"/>` (AdwAvatar): initials, round, on one of 14 colours
  picked from the name as libadwaita picks them (`g_str_hash(name) % 14 + 1`), so a person has the
  colour they have in GNOME apps. Packs set `--tr-avatar-N` and `--tr-avatar-N-text` (N = 1 to 14)
  or style `.tr-avatar-color-N`; initials are 40% of size=. `-tr_setAvatarName:` changes the name after
  load (a row filled in from a template): new initials, and the colour the pack gives that name.
  From mail-client and adwaita.
- **Added:** `trellis-lint --roles` reports what the loader rejects: a role's unknown or mistyped props
  (`<list-row bogus=>`), and an unknown `<label kind=>`, which the loader now rejects too (it used to
  load unstyled). The roles' schema comes from the fallback pack, now in the engine
  (`TRFallbackRolesSource()`, `TRRolePropsSchema()`, `TRLabelKinds()`), so lint needs no AppKit.
  `--tr-icon-size` sets a button icon's size (a pack can say 16, as libadwaita draws them), else the
  title's font size. A mark (`-tr_markRange:`) takes the active pack's `--tr-mark`. From adwaita.
- **Added:** `<list-row action="pick:">`: a click anywhere on the row sends the action with the row as
  sender (AdwActionRow), and controls in the row keep their clicks. `icon=` shows at the row's start
  (`tr-list-row-icon`). Both were in design-roles.md but not built, so `action=` was "unknown prop".
  Keyboard activation is still to come. From adwaita (aimanager's ask sheet).
- **Added:** `<textarea kind="document">` (a flat editor filling its place: a composer's body) and
  `kind="quote"` (muted quoted text), drawn by the role pack (the fallback: no background, the text
  inset). CSS `padding` on a textarea now insets its text, where it used to only grow the frame.
  Marks: `-[TRTextArea tr_markRange:]`, `-tr_clearMarks` and `tr_markedRanges` draw a range on the
  new `--tr-mark` token's colour (CSS `Mark` unless the pack sets it), moving with edits and
  surviving restyles. From mail-client (Compose on roles, gap 4).
- **Added:** lint rule `split-pane-margin` (`TRLintRuleSplitPaneMargin`): a `<split>` pane fills its
  slot, so `margin` on it is ignored; use `padding`, or a box inside with the margin. From
  mail-client.
- **Fixed:** views added after load inside a role's slot (a `display: contents` box) were never
  given their frames: token chips in an `<entry-row>` stayed at their first size, a pill with no
  name in it (Mail's To row). Rows in a `<group>` likewise kept their old width when the window
  widened, so an entry-row's focus ring ended short of the group's edge. The frame pass skipped a
  subtree the engine hadn't relaid, and a slot box always looks that way, since the engine lays its
  children out from the parent. Slots are now always walked.
- **Fixed:** a `<window-header>` button Trellis draws (a styled one, such as the fallback pack's
  `primary`) was only as tall as its padded title, beside the theme's taller toolbar buttons (Mail's
  Send under Adwaita without a role pack). It now takes the height of the header's tallest item.
- **Fixed:** under Adwaita, replacing a window's content view that held a `<window-header>` with
  commands crashed (GNUstep's "Assertion failed in TRBoxView, method convertRect:fromView:"): the
  header took its toolbar off while it was still leaving the window, and the window, resizing,
  rebuilt its cursor rects over the half-removed views. The header now takes it off once it has
  left. trellis-render hit it capturing App Starter's form, taller than the screen, in strips.
- **Fixed:** on GNUstep a thin `<split>` divider could only be grabbed on its 1pt line (and the
  click on the first pane's side of it was dropped), so a divider a theme highlighted wouldn't move.
  A thin divider now grabs from 3pt either side, as AppKit's does, with the resize cursor over that
  band. From mail-client (under Adwaita).
- **Fixed:** on GNUstep, Trellis's timers piled up in `NSModalPanelRunLoopMode` and
  `NSEventTrackingRunLoopMode` ("there are 1000 timers scheduled in mode ...", from Mail). Each
  deferred layout in a burst, each wheel notch and each layout animation made a new timer in those
  modes, and a fired timer stays in a mode's list until that mode next runs. Each box now keeps one
  timer per job and moves its fire date. From mail-client.
- **Fixed:** GNUstep logged "given negative width" (and height) at launch when a split pane or an
  early `layoutTrellis` squeezed a scroll box below its scroller: `-[NSScrollView setFrame:]`
  autoresized the clip view negative before tiling it. A scroll box now leaves its subviews to
  `-tile` on GNUstep, and Trellis never sets a negative frame (box children, a scroll box's
  content, split panes). gnustep-trellis #3, from Windows QA; cause found by trellis-conformance.
- Filter chips: a `<button checked=>` toggle now shows its state through its pack. While it is on,
  the pack's `<kind element="button" name="KIND-checked">` declarations apply on top of its kind's
  (`pill-checked` for `<button kind="pill" checked="no">`, the filter chip), following clicks, the
  keyboard, `-setState:` and bindings. The fallback pack fills an on pill with the accent. For
  AIManager's filter chips.
- **Fixed:** declarations set on a view or subview that also had conditional styles (a container
  query or a state) were dropped the next time a condition started or stopped matching, since the
  rebuild started from the style as it was when the first condition was added.
- **Fixed:** with gnustep-base 1.32 (MSYS2 today) Trellis didn't compile: Foundation no longer
  includes libdispatch, so files using `dispatch_once` now include `<dispatch/dispatch.h>`
  themselves. From winuitheme.
- Zoom and pan gestures: `zoom-action=` and `pan-action=` on a `<row>`, `<column>` or `<box>`
  (`gesture-axis="horizontal"`, the default, or `"vertical"`) send the action with a `TRGesture` as
  the sender: a trackpad pinch or Ctrl+wheel zooms (`zoomFactor`, above 1 zooms in); a swipe, tilt
  wheel, Shift+wheel or drag on the box's background pans (`panDelta` in points, `velocity` at
  release). Each event has a phase (began, changed, ended; a wheel's gesture ends 0.3s after its last
  notch), the pointer, and `childKey`: the `data-key` of the child under it. Scrolls across the axis
  still scroll, inside and around the box. `data-NAME=` on any element sets values the app reads with
  `-[NSView tr_dataValueForName:]`. Under `-tr-layout-transition`, a new child with the `data-key` of
  a child just removed moves from where that one was, so a rebuilt row animates. For Mail's calendar
  timeline.
- **Fixed:** trellis-render on Windows left the top of a render taller than about the screen
  transparent (GNUstep reads the PNG back from the window, which Windows caps near the screen
  height: 788 rows on a 1024x768 runner). It now captures such a render in strips and stitches them;
  `TRELLIS_RENDER_STRIP=N` forces N-tall strips. From winuitheme.
- Role packs: a pack's rules now reach the app's plain elements in a role's slots (a field in a
  group), under the app's own rules, and a dialog's buttons in the pack's actions row, in the order
  shown (`.adw-dialog-actions > button { flex: 1 1 0 }`). A slot counts as its parent for `>`, for
  nested roles too. From adwaita (AdwAlertDialog's equal-width responses).
- **Fixed:** `border-radius` with two to four values (`10px 0 10px 0`) rounded every corner at the
  first value. The shorthand now sets each corner (top-left clockwise, as CSS does), replaces earlier
  corner longhands, and a later longhand still overrides its corner. A style written back with
  `cssText` keeps its per-corner radii and per-side border colours when read again. From
  trellis-conformance.
- `<checkbox wraps="yes">` and `<radio wraps="yes">`: a long title wraps to the width it's given, the
  mark beside the first line at its usual size (TRWrapButton). Works with themes that draw the whole
  check box themselves (Adwaita): the theme draws the mark, Trellis the wrapped title. The render lint
  measures it at its width.
- **Fixed:** a border with uneven widths (a keycap's heavier bottom edge) drew square corners
  whatever its `border-radius`. When the sides share a colour and a solid style, it's now drawn as
  one rounded ring. From adwaita.
- **Fixed:** an icon label (`<label icon=…>`) larger than text size, such as the empty-state's
  icon, was a 13px icon scaled up and blurry. It's now drawn at its laid-out size
  (`TRIconImageView`). **Added:** `opacity` on labels and controls; icons dim themselves, other
  controls take `alphaValue`. Boxes don't take it, and trellis-lint says so. From adwaita.
- **Added (tests):** `Tests/Markup/good/app-starter-form.trellis` is the shared roles fixture, App
  Starter's "New app" form (its real NewAppWindow.trellis) plus a coverage column for the roles the
  form doesn't use yet. The fallback form-actions footer now ends at the right even with no hint. It's linted by `make check` and loaded by ROLES;
  theme packs render it to compare against their HIG.
- **Added:** on `NSSystemColorsDidChangeNotification` (a light/dark flip or a palette reload without a
  theme switch), every Trellis tree re-applies its controls' text colours and redraws. Box fills and
  borders already resolved their colours at each draw. Themes that reload a palette should post it.
  From app-starter-kit (Windows dark mode flipped live).
- **Added (forms and roles):**
  - `<person name= initials= image= removable=>`, with a picture or initials (derived from the name)
    and a `remove` slot.
  - A pack's `form-actions-order`, which falls back to dialog-order.
  - `-[TRBoxView sizeWindowToFitWidth:]`, which allows for a command bar in the content area.
- **Fixed:**
  - `hidden=` on what fills a role's slot (a banner in a `<page>`).
  - A window-header left with no commands installs no toolbar; it only sets the title and subtitle.
  - Flat and borderless buttons measured and drew without their image, and a `kind="flat"`
    icon-only button drew nothing at all: its transparent fill erased it on GNUstep.
  - Two warnings: no `imageNamed:` with an empty name, and a Cocoa build warning for the
    shadow clip's winding rule (diff from trellis-conformance).
- **Added:** `box-shadow`: offset, blur, spread and colour, in comma-separated layers (inset layers
  are skipped). A box's shadow is painted by its parent box, outside the box, as CSS clips it. On
  GNUstep the blur is drawn as stacked fills, because libs-back ignores NSShadow's blur. Cards and
  groups can take libadwaita's three-layer card shadow. A root box has no parent box, so its
  shadow isn't drawn.
- **Added:** `border-top-left-radius`, `border-top-right-radius`, `border-bottom-right-radius` and
  `border-bottom-left-radius`. Each falls back to `border-radius` and is clamped like it. A pack
  can round only a boxed list's outer corners on its first and last rows.
- **Added (packs):** a role in another role's slot matches selectors across the boundary. Its root
  takes descendant rules from the enclosing template (`.tr-group-body .tr-list-row`), and
  `:first-child`/`:last-child` count it among the slot's children
  (`-[TRMarkupElement setHostParent:siblings:use:]`). From winuitheme (a SettingsCard group) and
  adwaita (focus rings rounded on the first and last rows).
- **Added:** a pack's group template can hold `<column id="tr-group-footer">`. Its entry-rows' help
  lines (help, status, count) then move there, under the boxed list, as in
  AdwPreferencesGroup. Help, invalid, status and count updates still reach them. A bare
  textarea's text now starts exactly where a bare field's does (line-fragment padding 0). A box
  that held only an empty slot is hidden even when it has a border, so a group with no rows draws no
  empty card. From adwaita.
- **Added (roles):**
  - `<form-actions>`: commit buttons with a `hint` slot, ordered by the pack's dialog-order, with
    Return on the primary and Escape on the cancel. A pack's `form-actions-placement="header"`
    moves the buttons into the document's `<window-header>`, as GNOME's suggested action; the
    default is a footer row.
  - `<page>`: a centred content column; the pack sets `max-width`, and the fallback uses 640px.
  - `<empty-state compact="yes">`: a header-sized variant.
  - `-[TRBoxView fittingSizeForWidth:]`: the height content lays out to at a width, so a host can
    size its window to a form.

  From app-starter-kit and adwaita (Dan's App Starter form).
- **Added:** `font-family` on labels and controls. It takes a comma list and uses the first that
  resolves: a font name (`SegoeFluentIcons`), then a family (`"Segoe Fluent Icons"`); `monospace`,
  `system-ui` and `sans-serif` map to the user's fonts. It's no longer an accepted-but-ignored
  property (HTML gap G2). From winuitheme, for Fluent icon glyphs in its pack.
- **Added:** `<switch state= action= bind=>` (TRSwitch, an NSSwitch the theme draws; it's measured at
  the pack's `<kind element="switch" name="default">-tr-size: W H</kind>`, else 40x22) and
  `<switch-row title= subtitle=>` holding one. A click anywhere on the row toggles the switch and
  sends its action (`-[TRBoxView tr_setClickTarget:handler:]`), and the row's title names it.
  From app-starter-kit, adwaita and winuitheme. switch-row also has a `start` slot (for an icon), and
  a state label (id `tr-switch-row-state`) that shows the pack's
  `-tr-on-text`/`-tr-off-text` (kind switch-row/default) in step with the switch. A new switch is
  enabled; libs-gui 0.32 starts NSSwitch disabled.
- **Fixed:** numeric character references (`&#10003;`, `&#x2713;`) decode in markup text and
  attributes. The decoder is now a single pass, so `&amp;lt;` stays `&lt;`. From winuitheme.
- **Changed (GNUstep):** `-tr-success-text` (`--tr-success-text`) takes the theme's `successTextColor` or
  `successColor` from the System colour list when present, so it follows the appearance.
- **Changed (roles):** empty template parts take no space. An unnamed label with no text (a group
  with no description), an empty slot, and a plain box left with only hidden children are
  hidden, like CSS's `:empty`. Named labels (ids) stay under their owners' control. From adwaita
  and App Starter's render.
- **Added:** `<entry-row layout="stacked|inline">` (default stacked) is a prop a pack selects on
  (fallback class `tr-entry-row-layout-{layout}`). Adwaita draws stacked as AdwEntryRow's floating
  title and inline as side labels, as in Mail's To/Cc rows. A group's shared label column now
  applies only to labels beside their field. From adwaita and mail-client.
- **Fixed (GNUstep):** system colour keywords (`-tr-error`, `-tr-success`, `-tr-separator`, …) take
  the theme's value from the System colour list when it has one. libs-gui's `+systemRedColor`
  is plain red, so invalid fields were `#ff0000` under every theme. A bare entry-row's textarea
  now starts its text where a bare field does. From adwaita.
- **Added:** `<entry-row status=… status-kind="success|error" count=…>` puts trailing items on the
  help line (ids `tr-entry-row-status`, `tr-entry-row-count`; the line's id is `tr-entry-row-meta`).
  Each is hidden when empty. Code can use `-tr_setEntryRowStatus:kind:` and `-tr_setEntryRowCount:`.
  `--tr-success-text` is now a fixed readable green (`#1a7f37`; GNUstep's greenColor is `#00ff00`).
- **Added (roles):** label kinds for a type ramp, `<label kind="title|subtitle|body-strong|caption">`,
  which packs restyle with `<kind element="label" name=…>`. `<kbd>Ctrl</kbd>` is a keycap role
  (text id `tr-kbd-text`), and `<banner title=…>` puts a bold title before the text (id
  `tr-banner-title`, hidden when empty). `--tr-success-text` is a built-in token. From winuitheme
  and app-starter-kit.
- **Added (packs):** `<kind element="entry-row" name="focus">` (and `list-row`) is CSS a pack's row
  takes while one of its controls has focus (focus-within). The engine gains state conditions,
  `addConditionalStyle:… when: @"(-tr-state: focus-within)"`, and `-[TRNode setTrellisState:active:]`.
  `<kind element="entry-field" name="default">` styles the field inside an entry-row, and
  `-tr-bordered: no` draws it bare, as AdwEntryRow does. Both come from adwaita, for Dan's
  "stunning Adwaita" form.
- **Added (forms):** `<entry-row help=… invalid=… bind-invalid=keypath>`. The help line goes under the
  field (label id `tr-entry-row-help`). An invalid message replaces it, and the message and the row's label
  take the theme's `--tr-error` colour. The field gets `-setGSThemeStyle: @"invalid"`, for the
  theme's error ring. Code can use `-tr_setEntryRowInvalid:` and `-tr_setEntryRowHelp:`. In a
  static `<list-row>`, an `end` control takes the row's title as its accessible name, and an end
  field gets a 180px width. From App Starter.
- **Fixed (from App Starter's first render):** a header with only a primary button put it at the
  start, because the pack order's leading flexible space was dropped. It now goes to the end. In
  a `<group>`, entry-row labels share one column, so the fields line up; packs name the row
  label `tr-entry-row-label`. A `<textarea>` in an `<entry-row>` draws like the theme's text
  field, with its bezel, fill and text inset.
- **Changed:** an icon asked for at more than 1.25× the theme's largest raster (a 16px symbolic in a
  64px empty state) uses Trellis's vector icon, which stays crisp. Theme vectors and icons at
  their own size are kept. From adwaita.
- **Fixed:** a `border-radius` larger than the box (such as `999px` for a pill) drew an ellipse.
  It's now clamped to half the shorter side, as CSS scales it, which gives a stadium. From adwaita.
- **Added (forms in dialogs):** a dialog button's action can keep the dialog up, with
  `[[TRDialog dialogForButton: sender] keepOpen]`, or its target can answer NO to
  `-trellisDialog:shouldEndWithButton:`. Dialog and toast panels no longer hide when the app
  goes inactive (NSPanel's default), as a sheet doesn't.
- **Added:** `-tr_roleText` / `-tr_setRoleText:` on a role's view, and `bind=` on a banner,
  empty-state or tag binds its text. Packs name the text label `tr-<role>-text`. From
  app-starter-kit.
- **Changed (toast on GNUstep):** the toast shows inside its window, over the content, rather than
  in a borderless child window. X11 has no see-through child windows, so a rounded toast showed
  black corners. macOS keeps the child window.
- **Added:** `<kind element="toast-button" name=…>` styles the buttons in a `<toast>`, such as the
  undo in the toast's foreground colour. On GNUstep, header toolbar items also get visibility
  priorities where libs-gui has the method, so a theme that draws the bar can overflow
  secondaries first. From adwaita.
- **Fixed:** a `<textarea>` with no width reported its max-content width as CGFLOAT_MAX, so a
  growing column squeezed it to 0 (one inside an `<entry-row>`, say). Its natural width is now
  its longest line, at least about 20 characters.
- **Changed:** `<entry-row label=>` gives its label to its control as the accessible name (if the
  control has none), and trellis-lint no longer reports such controls as unlabeled. The
  fallback's entry-rows have more vertical padding, which clears the touch-target lint between
  rows. Found building a starter form.
- **Fixed:** `-tr-separators` copied its colour instead of blending it, so translucent colours
  such as the theme's `-tr-separator` (and `var(--tr-border)`, which uses it) drew nothing
  visible. The lines now also run across the content box, inside the padding. Reported by
  Mail AI.
- **Changed:**
  - a role pack that uses a style property this Trellis doesn't know loads anyway, with the
    property dropped and logged ("role pack X: dropping unknown property …"). Before, the
    whole pack fell back silently.
  - `-tr-image-position: only` in a header-button kind makes the button's label its tooltip.

  From adwaita.
- **Added:** `-tr-separators: 1px solid <colour>` on a box draws a hairline between consecutive
  children along its main axis, and none after the last. It looks through `display: contents`
  boxes, such as a component's slots. That's a boxed list's row separators without per-row
  borders, which can't skip the last row from inside a component. The fallback pack's row-list
  and group use it. Requested by adwaita.
- **Added:**
  - `-tr-system(key[, fallback])` colours: a colour from the System colour list by key, where
    the theme defines it, else the fallback. Packs use it for surfaces that follow light, dark
    and high contrast (Adwaita's card, toast and banner colours). The lints treat it as
    appearance-following.
  - `<kind element="header-button" name=…>` with `-tr-image-position: above|left|only` and
    `-tr-bordered: no`, so a pack sets up command-bar buttons (WinUI's AppBarButton) inside
    `<window-header>`.
- **Changed:** `-setGSThemeTitlebarAccessoryView:` returns BOOL. On NO (the theme has no caption
  to host it), the search stays in the toolbar.
- **Added (header hooks for themes):**
  - toolbar item identifiers are `TRHeader.<kind>.<header>.<index>`;
  - a window that answers `-setGSThemeTitlebarAccessoryView:` gets the search field for its
    title bar, and nil when the header leaves;
  - the subtitle goes to `-setSubtitle:`, or else `-setGSThemeSubtitle:`.

  For WinUITheme's title bar and CommandBar.
- **Fixed:** `collapse-below=` judged a container query, so with no `container-type` ancestor
  the pane tested its own width and never showed. It's now the split's own width
  (`-[TRSplitView setCollapseBelow:forPane:]`). Reported by Mail AI.
- **Added:** `-tokenField:avatarStyleForToken:` (TRTokenFieldDelegate) gives one token's
  initials circle its own declarations on top of `avatar-style=`, for example a colour per
  person, as GNOME's AdwAvatar does.
- **Added (roles):**
  - `<split kind="sidebar|inspector">`: the side pane (first or last) gets the theme's side-pane
    look (the pack's `<kind element="split-pane" name=…>`; fallback: the new `--tr-sidebar`
    token and a hairline). `collapse-below="560px"` folds it away when its container is narrower.
  - `<popover kind="suggestions">`: the theme's suggestion-list look (`popover`) and selected-row
    style (`popover-selected`), unless `selected-style=` is given.
  - `TRKindCSS()`.

  From Mail's compose-versus-mockup review.
- **Fixed (GNUstep):** `AccentColorText` (`--tr-accent-text`) resolves to the theme's System
  colour `accentTextColor` where the theme defines one, and falls back to
  `alternateSelectedControlTextColor` as before. Text on an accent fill now stays readable under
  WinUITheme's dark mode, where selection text and text on the accent differ.
- **Fixed:**
  - a role inside a `<template>` (a `<card>` row added in code) lost its pack's style, because the
    compiled template path didn't know the component's own root style;
  - the colour-pair lint treated `var(--tr-success)` as a fixed colour;
  - with `shared=no`, the tools now relink when the Trellis libraries change (a stale
    trellis-lint ran old checks).
- **Added (native kinds):** a theme pack's kind can hand the look to the theme rather than paint it:
  - `-tr-theme-style: accent` calls `-setGSThemeStyle:` where the theme has it: Adwaita's
    suggested-action, WinUITheme's AccentButton;
  - `-tr-bordered: no` gives a borderless button that the theme draws;
  - an empty `<kind …/>` means "nothing" and stops the lookup, so the fallback's fill doesn't
    apply.

  These directives aren't CSS: they never reach the style, and the lints ignore them.
- **Added (role packs in markup):** a theme's `roles.trellis` can now carry its own:
  - kind declarations: `<kind element="button" name="primary">…</kind>`;
  - placement: `header-order=`, `dialog-order=` and `toast-placement=` on `<components>`;
  - token values: `<theme-tokens>--tr-radius: 4px; …</theme-tokens>`. These apply while that
    theme is active, so an app's `var(--tr-space-m)` matches the theme.

  Packs no longer need code (`TRRolePack.themeTokens`, `setValue:forThemeToken:`).
- **Added:** `--tr-error` and `--tr-success` colour tokens.
- **Added:** `slot="end"` on `<window-header>` buttons, which puts them in the trailing group
  with the primary (`"end"` in `headerOrder`).
- **Added:** settable `TRDialog.title` and `.text`. `-beginForWindow:` now measures text set
  before it is shown.
- **Changed:**
  - the fallback card has a visible outline on any background;
  - the roles lint doesn't warn about a destructive button inside a `<dialog>`, since the
    dialog is the confirmation.

  All from Mail's compose move and the WinUITheme pack's first read.
- **Added (roles):**
  - `<nav-sidebar>` with `<nav-item title= icon= badge= key= selected= action= arg=>`: an item's title is its control, and `action=` and `arg=` go to it;
  - `<view-switcher action=>` with `<view-item title= selected=>`: a segmented control.

  Every role in docs/design-roles.md is now built.
- **Added (roles):** `<dialog title= text=>` with one content element
  (field, textarea, tokens or box) and `<button>`s (TRDialog.h). It takes
  no space in the document. `-beginForWindow:completion:` shows it over
  the window in a key child window, buttons in the pack's `dialogOrder`
  (fallback: cancel first, the default last) whatever the markup's
  order. Return presses the primary, Escape the secondary or close. A
  button sends its action, then the dialog ends and the completion gets
  the button.
- **Added:** `confirm="..."` on `<button>` asks first, in the pack's
  dialog, and sends the action only on yes.
- **Added (roles, from Mail's compose trial):**
  - `<button kind="flat">` (borderless) and `kind="pill"` (a small
    rounded chip that acts);
  - `<field kind="title">` (a large, unframed title entry);
  - `checked="yes|no"` on `<button>`, which makes it a toggle that shows
    pressed while on;
  - `slot="end"` children of `<entry-row>`, placed after the field;
  - a `sidebar-show` icon;
  - live window titles: setting a `TRWindowHeader`'s `title` or
    `subtitle` while it's up changes the window's.
- **Changed (icons):** an `icon=` name Trellis doesn't draw is looked up
  in the theme (as written, then with `-symbolic`). If the theme lacks it,
  the button shows its title and the name is logged once; it's no longer
  a load error. trellis-lint reports it as a warning.
- **Added (roles):** `<toast text= timeout=>` with an undo `<button>`
  (TRToast.h). It takes no space in the document. `-show` (or
  `-showWithText:`, so one outlet serves every message) puts it up over
  its window in a child window, where the pack's `toastPlacement` says:
  bottom centre in the fallback, `bottom-end` or `top` for other packs.
  It goes after its timeout (0 keeps it), when one of its buttons is
  clicked (after that button's action), on `-hide`, and when its view
  leaves the window. Apps need no overlay box.
- **Added (roles):** `<window-header title= subtitle=>` with `<button>`s
  and one `<field kind="search">` (TRWindowHeader.h). It takes no space
  in the document. In a window it sets the title (and the subtitle where
  the window has `-setSubtitle:`), and puts up a toolbar of its items
  placed by kind in the pack's `headerOrder`. The fallback order is
  close, secondary, search between flexible spaces, then undo,
  destructive, primary. The toolbar comes down when the view leaves the
  window, so a swap in place puts the new header up and keeps a typed
  search. Items keep outlets, actions and kind styles, and
  `+viewWithIdentifier:inView:` finds them. Toolbars no longer need code.
- **Added (roles lint):** `trellis-lint --roles`, `TRRolesFindings()` and
  `TRInspectOptions.roles`. Errors: a look property (colour, background,
  border, radius, padding, font, shadow) set by the author on a role or
  a kinded button or field. Warnings: a destructive button without
  `confirm=`; a secondary `<window-header>` button without `icon=`;
  `order:` on a button the theme places; with `TRInspectOptions`, a
  registry element that shadows a role. A pack's `kind=` declarations
  count as Trellis's, not the author's, so `--tokens-only` doesn't
  report them either.
- **Added (roles, step 1; TRRoles.h, docs/design-roles.md):** markup
  that says what something is, drawn by the active theme's role pack:
  `<tag>`, `<badge>`, `<card>`, `<group>`, `<empty-state>`, `<banner>`,
  `<row-list>`, `<list-row>` (slots `start` and `end`) and `<entry-row>`,
  plus `kind=` on `<button>` (primary, secondary, destructive, close,
  undo) and `<field>` (search). Trellis owns the props; a pack (an app's,
  `Resources/Trellis/roles.trellis` in the theme's bundle, or Trellis's
  fallback, drawn from the `--tr-*` tokens) implements them. `gnome-`,
  `winui-` and `mac-` attributes pass through to packs.
  `TRRolePack` registers packs and names the active theme.
- **Roles and app names:** the role names (window-header, nav-sidebar,
  nav-item, row-list, list-row, group, entry-row, tag, badge,
  view-switcher, view-item, banner, toast, empty-state, card, dialog) are
  known elements everywhere. An app's own registered element or
  component of the same name still wins: it shadows the role in that
  app's documents. A role that isn't built yet is a load error.
- **Changed:** `<label icon="">` and `<button icon="">` (empty) draw no
  icon, so a component can pass an optional icon through.
- **Added:** `TRLoadOptions.bindsOutlets` (default YES) and the same on
  `TRInspectOptions`. With NO, a document's ids aren't outlets: nothing
  is assigned to the owner or checked against it, and the ids still name
  views for `+viewWithIdentifier:inView:`. It's for documents an app
  loads as data, such as an agent-written screen whose ids are slots,
  with itself as the target of actions. Apps that made such ids load by
  answering `-respondsToSelector:` for any setter need it since the
  outlet change below. Requested by Mail AI.
- **Fixed (split panes):** container queries in a `<split>`'s panes
  tested the pane's own width when the split wasn't inside a TRBoxView
  (an app placed it in a plain view or made it a window's content view).
  The split now acts as the query container there, so the queries see
  its width, as they see the box's container inside a box. Reported by
  Mail AI.
- **Changed (outlets):** only an object property or object ivar named
  like the id is an outlet. An id whose `-set<Id>:` is an unrelated
  method, or whose property is a scalar, is now a load error of kind
  `outlet` naming the method (and an `outlet` lint finding against the
  owner class) instead of handing that method the view, which crashed
  later far from the cause. `no-outlet="yes"` now means the id is never
  assigned; before, it only silenced the missing-outlet error. Reported
  by Mail AI.
- **Added (in-app checks, TRInspect.h):** `TRLintFindingsForDocument()`
  lints a document at several widths offscreen, with each finding's
  width and source line, and reports load errors as `element`, `outlet`
  and `action` findings (outlets and actions checked against an owner
  class, nothing bound); `TRLintFindingsForView()` lints a live tree;
  `TRFrameTreeForView()` gives the frame tree; `TRSnapshot` draws a
  view or a document at a width to a PNG (light and dark forced on
  macOS; GNUstep draws the current appearance only).
- **Added:** `TRLintFinding.line` and `.width`; build and syntax errors
  carry `TRMarkupErrorLineKey`/`TRMarkupErrorColumnKey`, and build
  errors `TRMarkupErrorKindKey`.
- **Added (app-defined elements, TRElementRegistry.h):** register an
  element name with typed props (string, boolean, number with an optional
  range, enum, list, key path; required or with a default; a one-line
  description) and a factory; load with `TRLoadOptions` (`registry`,
  `allowedElements`). Props are checked before the factory runs: missing,
  unknown or invalid ones are load errors of kind `prop`, and elements
  that are unknown or outside the allow-list of kind `element`, each at
  its line. The schema exports as JSON (`TRElementSchema`, Foundation
  only), and `trellis-lint --schema` checks a plan against it headless.
  The lint and snapshots take the registry too. Requested by Mail AI for
  agent-written screens.
- **Added (buttons):** `border: 1px solid <colour>` on a `<button>` draws
  a 1px outline in that colour (inside its rounded corners); a border
  alone makes a button styled, as a background or radius does
  (`TRFlatButtonCell.borderColor`). trellis-lint no longer warns about
  borders on buttons.
- **Fixed:** `-[TRTokenField addToken:]` (and any chip change) keeps the
  inline editor's focus and puts the caret at the end.
- **Added (tokens):** `<tokens>` (TRTokenField.h): a wrapping row of
  chips and an inline editor. Each token is a string kept exactly as
  given (`"Doe, J" <j@example.invalid>` round-trips); its chip shows the
  name, or the address, after an initials circle. A comma outside quotes
  and `<>`, Return, or leaving the field commits typed text; Backspace in
  an empty editor removes the last token. The owner gets the inline
  editor's `-control:textView:doCommandBySelector:` and
  `-controlTextDidChange:` first (so a `<popover>` anchored on the field
  works) and can normalise or refuse a token
  (`-tokenField:shouldAddToken:`); `-addToken:` adds a picked one;
  `action=` is sent on each change; `bind=` takes an array or a
  comma-separated string; swap in place keeps the tokens. Chips:
  `token-style=` and `avatar-style=` (var() allowed; default the theme's
  highlight colours). Test: TOKENS.
- **Fixed:** a `background: transparent` field (and a token field's
  editor) stays transparent while being edited: on libs-gui versions whose
  field editor paints controlColor, Trellis's field cell turns the editor's
  background off. `-[TRPopover trellisHandleKeyEvent:]` maps arrow, Return,
  Tab and Escape key events to the popover's commands, for libs-gui
  versions whose field editor doesn't pass moveUp:/moveDown: on.
- **Fixed:** a shown `<popover>` follows its anchor when the anchor moves
  or grows; on Cocoa its default selection colour is sRGB and uses
  `selectedContentBackgroundColor` (0 warnings).
- **Added (popover):** `<popover anchor="id">` (TRPopover.h): a floating
  box under (`placement="above"`: over) its anchor, `offset="x y"`, in a
  borderless child window that never becomes key, so the keyboard stays
  in the anchor field and nothing clips it. Its content is laid out by
  Trellis with the element's style (a column); it takes no space where
  it's written. Rows are its children, or, with `items="key.path"` and
  `template="component"`, one component per item of a bound array, kept
  current. The owner shows and closes it and forwards the field's key
  commands to `-trellisHandleCommand:` (up/down select, Return/Tab send
  `action=` with the popover as sender, Escape closes); a click on a row
  selects it and sends the action; it closes when the anchor field ends
  editing or the window stops being key. The selected row takes
  `selected-style=` (default: the theme's highlight colours). Test:
  POPOVER.
- **Fixed:** `<textarea>` and `<popover>` load with a registry set (the
  registry's schema knew only the older built-ins) and pass trellis-lint;
  `<field>`/`<textarea>` backgrounds and a field's `border: none` no
  longer warn `leaf-box-style`.
- **Added (compose):** `<textarea>` (TRTextArea.h): multi-line plain text
  that grows to its text's height at the width it's given (at least
  `rows=` lines, 3 by default), so a `<scroll>` around it scrolls; undo;
  `font-size`, `font-weight`, `font-style`, `color`, `line-height` and
  `background-color` from CSS; `placeholder=`; the owner becomes its
  delegate when it implements `-textDidChange:`; `bind=` sets the text;
  swap in place keeps its text and selection. `<field>` takes
  `border: none` (no bezel or border) and `background: transparent` or a
  colour; what the field had comes back when the declarations are
  overridden. Test: COMPOSE.
- **Fixed:** TRIcon builds against libs-gui versions whose NSImage.h lacks
  `-isTemplate`/`-setTemplate:`.
- **Added (icons):** `icon="close"` on `<button>` (image only without a
  title, image left with one) and on an empty `<label>` (a decorative
  image view). The set: close, pop-out, back, forward, chevron-up,
  chevron-down, chevron-left, chevron-right, search, more, check, plus,
  minus, attach. Trellis asks `[NSImage imageNamed:]` for the freedesktop
  symbolic name first (close -> window-close-symbolic), so a theme such as
  Adwaita supplies and tints the real icon; otherwise it draws its own
  vector icon in the control text colour at 1em (a template image on
  macOS). Font glyphs are never used. back, forward and chevron-left/-right
  mirror right to left (dir="rtl" on the element or an ancestor, else the
  app's direction; the theme's "-rtl" image first). An unknown name is a
  load error and a lint error; an icon-only button without `a11y-label`
  is a lint error (`icon-label`). TRIcon.h. Test: ICONS.
- **Added (telemetry):** `TRLoadOptions.interactionObserver` (a
  `TRInteractionObserver`, held weakly) and `.documentIdentifier`.
  For elements with an id, the observer is told about actions sent
  (selector and arg=, including from inside components), focus moving to
  an element, scrolling (at most once per run-loop turn per scroll view,
  with the offset) and elements coming into or leaving a scroll view's
  visible area. Each `TRInteraction` names the element and the document
  and has a JSON-ready `dictionaryRepresentation`. Events arrive on the
  main thread; nothing leaves the process. With an observer, a control's
  target and action are a relay that sends the action on unchanged.
  Test: TELEMETRY.
- **Added (swap in place):** `+[TRLoader replaceBox:withDocument:owner:options:error:]`
  loads a new version of a document and puts it where the old box was
  (a window's content view, a plain superview, or the same position in a
  Trellis box), carrying over by id what the user had: focus and a
  field's selection, editable text, check boxes, radio buttons, pop-ups,
  segmented controls, sliders and scroll positions. Bound views take the
  model's value. If the new version doesn't load, it returns nil with the
  error and the old tree stays. Test: SWAP.
- **Added (binding):** `TRLoadOptions.dataContext` and, in markup,
  `bind="key.path"` (label and field text, check-box state, slider and
  progress value), `format="name"` (formatters registered with
  `-[TRElementRegistry registerFormatter:forName:]`, returning a string or
  attributed string), `bind-hidden="path"` / `"!path"`, and
  `<virtual items="path">` (rows bind to their item; with `template=`
  naming a registered component, each row is that component with props
  from the item). Values follow the model (KVO, main thread); a missing
  key or nil renders empty. Inside a component, bindings read its props,
  then what `-setContextProvider:forComponent:` returns for that use (for
  example the rows a query prop selects); slot children bind to the using
  document's context. One way, model to view. Test: BINDING.
- **Added (agent documents):** `TRLoadOptions.allowedActions` (an
  action outside the list, on a control, a link or inside a component's
  body, is a load error of kind `action`); `arg=` on a control, read with
  `-tr_actionArgument`; error boundaries (`isolatesElementErrors`: a
  registered element or component that fails shows its use site's
  `<fallback>` or a placeholder, the rest loads, and the errors are in
  `boundaryErrors`); tokens-only checks (`TRTokensOnlyFindings`,
  `TRInspectOptions.tokensOnly`, `trellis-lint --tokens-only`): literal
  colours and spacing, radius and type lengths must be `var(--…)` tokens.
  `-[TRMarkupDocument rawDeclarationsForElement:]` is public. Tests:
  AGENTSAFE, LINTTOKENS.
- **Added (components as data):** `-[TRElementRegistry
  registerComponentsFromString:name:error:]` (and `...FromFile:`) reads
  a `<components>` library: each `<component name=…>` declares `<prop>`s
  (the registry's types, with defaults, ranges and descriptions) and one
  body (`<column>`, `<row>` or `<box>`) built from base primitives and
  other components. Where it is used, `{prop}` in the body's text and
  attributes takes the prop's value, `<slot name=…>` takes the use site's
  children with `slot=` (or keeps its default content), the library's
  stylesheet styles the body, and the use site's class/style add to the
  body root's. Components join the schema JSON, the allow-list, the lint
  and snapshots. For apps (Mail AI) that let an agent draft components:
  no rebuild. Test: COMPONENTS.
- **Fixed (scroll):** rows added to a `<scroll>`'s content after loading
  now grow the content box: a layout the content box runs itself (the
  scheduled one, or `-layoutTrellis` on it or on the outer root) goes
  through the scroll view, which sizes the content to its height first.
  Before, the content kept its old height (the clip's), so rows past it
  were cut off and couldn't be scrolled to (found by Mail AI). Test:
  SCROLLGROW.
- **Fixed (split):** a `<split>` pane sized by its CSS now follows that
  CSS as container queries change it (Mail AI: a list pane of 430 px,
  360 px below 1000, stayed at its load-time size), until the user drags
  a divider or autosave restores sizes, which still win. A pane box now
  fills the frame the split gives it; before, a container query's width
  on a pane also sized the pane's own content, so it could be narrower
  than the pane. Panes whose frame doesn't change are laid out again only
  when resolving their container queries changed something (resize cost
  unchanged). Tests: container-query cases in SPLIT.
- **Changed (tools):** trellis-render's frames.json nodes and lint
  findings gain `line` (the element's source line) when built from a
  .trellis file. trellis-render's frame dump and PNG now come from
  libTrellis, so the tool and the API give the same findings.
- **Added (scheduling, draft):** `TRBoxView.coalescesLayoutToFrames`.
  A change that comes within one frame (1/60 s) of the tree's last layout
  waits for that frame's deadline, so a burst of changes lays out once
  per frame; a lone change still lays out on the next run-loop turn.
  While deferred the tree doesn't draw (GNUstep) or lays out before it
  draws (Cocoa), and `-layoutTrellisIfNeeded`, `-layoutTrellis`,
  hit-testing, the key-view loop and live resize run the deferred layout
  at once. Default on for GNUstep, off for macOS (whose display cycle
  already kept frames on time); `TRELLIS_FRAME_COALESCE=0`/`1` overrides.
  Measured (trellis-gui-bench burst, 120 changes 2 ms apart, 400 cards,
  Linux): main-thread time -54%, late frames 3 [0-12] -> 0 [0-0]. The
  cost: a click during a burst runs the pending layout first, about
  +5 ms of click handling at 400 cards (0.5 -> 5.0 ms mean).
- **Docs:** `-setStringValue:` on a control doesn't schedule a layout;
  call `-invalidateSubview:` after changing a label's text (docs/api.md
  said otherwise).

## 0.12.1 (2026-12-02)

A fix for a 0.12.0 layout regression; no API change.

- **Fixed (layout):** after a window resize, views inside nested boxes
  could keep frames from the old size (0.12.0 regression). The frame
  pass skipped a nested box the engine had served from its cache in the
  last layout, but when a layout ran whose frames never reached the views
  (a measuring pass, a content-height query), "unchanged since the last
  layout" was not "unchanged since the frames were applied". The skip now
  compares with the layout the tree's frame pass last applied. Found by
  Mail AI; on dogfood/work/Work.trellis 88 views were wrong after a
  resize. Tests: RESIZEFRESH (each dogfood/Examples screen resized from
  480 px to 1280 and 340 px must match a fresh layout) and a measuring
  layout step in APPLYSKIP.

## 0.12.0 (2026-12-01)

A Cocoa-style API (nullability, Apple naming with the 0.11 names
deprecated, `...error:` forms), faster layout passes and off-main-thread
loading, and HTML rendering fixes for app screens: styled buttons,
`<span>` runs, `line-height`, `letter-spacing` and structural
pseudo-classes. Read docs/migration-0.12.md: two things may stop
compiling, and setting a tab index now waits for a scheduled layout.

- **Added (layout):** `-[TRBoxView layoutTrellisIfNeeded]`
  (lays out now only if a change is pending), `-setNeedsTrellisLayout`
  and `needsTrellisLayout`, AppKit's needsLayout pattern for Trellis
  trees; `-[TRNode subtreeUnchangedInLastLayout]` for view layers.
- **Changed (performance):** a layout pass re-applies frames
  only to the parts of the tree the engine laid out anew (a pass with
  nothing changed: 0.321 -> 0.143 ms in trellis-gui-bench), rebuilds the
  Tab order only when it may have changed (not on every resize pass),
  and measures leaves without a weak-reference load each time. Setting a
  tab index now schedules a layout.
- **Added (loading):** `+[TRLoader
  loadFile:owner:completionHandler:]`: the file is read and parsed and its
  `<image src=>` files decoded on a background queue; the views are built
  on the main thread, which then calls the handler.
- **Fixed (loading):** on GNUstep, loading a file that is missing or not
  UTF-8 returned nil without an error; it now says which file and why.
- **Changed (performance):** copies of a `<template>` (the
  rows of a `<virtual>`) match and parse each element's style once; later
  copies get a copy of the parsed style. Building a row of
  dogfood/work/Work-virtual.trellis: 1.41 -> 0.56 ms (`focus`), about
  0.3 -> 0.1 ms (the tiles).

- **Added (stylesheets):** the structural pseudo-classes
  `:first-child`, `:last-child`, `:only-child`, `:nth-child()`,
  `:nth-last-child()`, `:first-of-type`, `:last-of-type`,
  `:only-of-type`, `:nth-of-type()`, `:nth-last-of-type()` (an+b, odd,
  even) and `:not(compound)`, matched when the markup loads, counting
  siblings in the markup; each counts as a class in specificity, `:not()`
  as its argument. Before, any `:` in a selector failed to load (R4 in
  Tests/Reference/html). State pseudo-classes (`:hover`, `:focus`) are
  still refused. trellis-lint warns (`template-structural`) when one
  matches inside a `<template>`, where it can't tell `<virtual>` rows
  apart. `TRMatchedDeclarations.usesStructuralPseudoClass` says which
  rules use one.

- **Changed (repainting):** styling a box that isn't in a
  window yet (a tree being loaded or built) no longer marks it for
  display; it is drawn whole when it joins a window. AIManager measured
  about 290 such marks at launch with 0.11.0 (aimanager-tickets, 0.10.1
  against v0.11.0); loading the dogfood desk screens now makes 46-60
  fewer -setNeedsDisplay: calls each. A restyle in a window repaints as
  before.

- **Added (text):** `<span>` in rich `<label>` and `<text>`:
  its style (class, id or `style=`) sets `color`, `font-weight` and
  `font-style` on its part of the text, and the same works on `<b>`,
  `<i>`, `<code>` and `<a>`. Layout properties don't apply to part of a
  text. Before, a `<span>` was an unknown element and the screen failed
  to load (R3 in Tests/Reference/html). `font-style: italic` on a whole
  label or control now uses the font's italic face when it has one (it
  was accepted and ignored); with no italic face installed it changes
  nothing, while `<i>` and italic runs fall back to a slant.
- **Added (controls):** a `<button>` whose style sets
  `background`/`background-color` or `border-radius` draws them, as a
  browser does: the fill and rounded corners cover the whole button, and
  the button is its padding around one line of title (R5: 27 px for 13 px
  bold text with `padding: 6px 12px`). Before, it stayed a bordered push
  button that ignored both (and was taller), and trellis-lint warned
  (`leaf-box-style`, which still warns about borders on a button). Its
  cell is a TRFlatButtonCell with `fillColor`, `cornerRadius` and
  `sizesToTitle`. Buttons without those properties are unchanged. A
  flat or styled button keeps its style's title colour across
  `-setTitle:` (`titleColor`); before, a new title came back in the
  default colour (black on a blue button).
- **Added (text):** `letter-spacing` on labels and text (px
  or em; `normal`), as a kern between letters. Before, it was an unknown
  property and the stylesheet rule was rejected.
- **Added (text):** `line-height` on labels and text: a
  number (times the font size), px, em or %; `normal` goes back to the
  font's own. Lines are exactly that tall, measured and drawn alike, and
  the setting survives the label's text being set again. Before, it was
  accepted and ignored. trellis-lint now warns about the properties that
  are still accepted but ignored (`unsupported`; TRUnsupportedProperties()).

- **Changed (API):** the public API reads like a Cocoa API.
  Every header is annotated for nullability and generics (`TRDefines.h`);
  names follow Apple's guidelines, with the 0.11 names deprecated (they
  warn and name the replacement); style strings on TRBoxView come in
  pairs (`...error:` reports, the short form raises); per-view settings
  are an `NSView (Trellis)` category instead of C functions; lint
  findings come as `TRLintFinding` objects; error codes are named. Two
  things may stop compiling: TRStyle's internal storage left TRStyle.h,
  and the animation test hooks moved to `TRBoxView+Testing.h`. See
  docs/migration-0.12.md.

## 0.11.0 (2026-12-01)

Layout additions (calc(), min()/max()/clamp(), named grid lines,
`display: contents`, grid baselines), a view layer that repaints and
lays out far less, profiling signposts, and draft Windows support. Read docs/migration-0.11.md: custom views
inside a box must now ask for their own repaints.

- **Fixed (memory safety):** a view's accessibility title view (markup
  `label-for`, `TRSetAccessibilityTitleView`) was held without zeroing;
  once the title view was freed (a label removed, a markup reload),
  `TRAccessibilityTitleView` and `TRAccessibilityLabel` used the freed
  object. It is now held weakly and reads as nil. Present since 0.2.
- **Changed (repainting):** a layout repaints only views whose frame,
  visibility or style changed; a pass that moves nothing repaints nothing
  (before, every box was marked for display on every pass). A custom
  view placed in a box must call `-setNeedsDisplay:` for changes to its
  own state, as AppKit expects; Trellis no longer repaints it for you on
  each layout. A box with an opaque background and square corners now
  answers YES to `-isOpaque`.
- **Changed (scheduling):** a scheduled layout runs as a run-loop
  performer in the default, modal-panel and event-tracking modes, before
  the window draws, instead of a zero-delay timer in the default mode
  only. Layouts no longer wait while a slider is dragged, a menu is open
  or (Cocoa) a window is live-resized.
- **Fixed (layout):** a box built before it was added to another box (a
  card filled, then added) left a scheduled layout behind that later laid
  the whole tree out again, once per such box (#9026). It is now dropped
  when the box is nested.
- **Fixed (performance):** a scroll box laid its content out twice per
  resize; on Cocoa, `-setFrame:` on a box, virtual box, scroll box or split
  view did its work twice (AppKit's `-setFrame:` calls `-setFrameSize:`).
  Both now do it once.
- **Changed (performance):** text measurement is cached per label until
  its value, font or wrapping changes (live resize with wrapping labels:
  16.6 to 5.8 ms a step on Linux, 19.7 to 12.2 on macOS, on
  trellis-gui-bench); a virtual box lays out a row only when its content
  changed, not on every scroll tick; the per-layout content check no
  longer formats each label's text into a string.
- **Added (threading):** a Trellis change made off the main thread is
  logged once with a backtrace; `TRELLIS_STRICT_MAIN_THREAD=1` aborts
  instead. docs/api.md gains "Threading and performance".
- **Added (profiling):** signpost intervals `Layout`, `Engine`, `Apply`,
  `Draw`, `VirtualUpdate`, `Parse` and `Load`: os_signpost on macOS
  (`org.gnustep.trellis`, PointsOfInterest), Performance Dashboard's
  libgsperf on GNUstep when it is in the process (or with
  `TRELLIS_SIGNPOSTS=1`). Anyone building the engine with their own
  build files must add `Source/Engine/TRTrace.m`.
- **Added (tooling):** `trellis-gui-bench` (GUI; run through
  scripts/run-headless.sh, or `make -f Makefile.macos gui-bench`): frame
  time, box draws and layouts for live resize, restyles and virtual-list
  scrolling with real text. Its output format may change.
- **Added (layout):** `justify-items`, `justify-self`, `align-items` and
  `align-self` take a `safe` or `unsafe` prefix, as `justify-content` and
  `align-content` already did. In a grid, `safe` puts an item that
  overflows its area at the area's start instead of centring or
  end-aligning it out of the area; `unsafe` is the default. A flex
  container accepts the prefix and ignores it. Before, the prefixed value
  was invalid and the declaration was ignored, so a stylesheet that
  already used it can lay out differently now.
- **Added (layout):** the length properties (`width`, `height`, their
  `min-`/`max-` forms, `flex-basis` and the gaps) accept `initial`, meaning
  their initial value: `auto`, `none` for `max-width`/`max-height`, `0`
  for the gaps. Before, the declaration was ignored, so an `initial` that
  reset an earlier rule now takes effect.
- **Added (platform):** TrellisPreview, the libraries and the tools build
  on Windows with MSYS2 CLANG64 and gnustep-cli's patched toolchain (draft;
  see docs/windows.md). On Windows the GUI checks run only as a dedicated
  test user (`TRELLIS_TEST_USER`), because gnustep-base writes to the
  user's registry on every launch.
- **Added (Preview):** `--resize W1xH1,W2xH2,...` resizes the window live
  and writes a snapshot and frames JSON at each size; `--watch N` (with
  `--watch-timeout S`) waits for N reloads of the file or its sample and
  writes each one. Both are for scripted checks.
- **Added (tooling):** `Tests/Parity/run.sh` and `compare.py`: the same
  open, resize, reload, render, path, isolation and dependency cases on
  Linux and Windows, compared by structure across platforms and pixel
  for pixel within one (`make check-parity` on Linux).
- **Added (layout):** named grid lines. Track lists take line names in
  brackets (`[side-start] 200px [side-end main] 1fr`, also inside
  `repeat()`), and `grid-row`/`grid-column` place by name: `main`
  (`main-start`/`main-end` first, from an area or from lines so named),
  `2 col`, `-1 col`, `span col`, `span 2 col`. A name with too few lines
  counts the implicit lines past the grid, as in CSS. Before, a track list
  with brackets was invalid and ignored, and a placement name that wasn't
  an area was auto-placed; see docs/migration-0.11.md. 191 more
  conformance cases run (3872 in all).
- **Added (layout):** `display: flow-root`, laid out as `block` (a block
  never collapses margins in Trellis, so it already establishes its own
  formatting context). Before, the declaration was invalid and ignored.
- **Added (tooling):** the WPT importer translates `rem` (from the root's
  font size) and the absolute units (`in`, `cm`, `mm`, `Q`, `pt`, `pc`) to
  px, and matches `:nth-child`, `:nth-last-child`, `:nth-of-type` and
  `:nth-last-of-type` with any An+B argument. At the same WPT commit this
  imports 74 more css-grid cases: 9 run and pass, and 65 wait on grid
  named lines.
- **Added (lint):** three trellis-lint rules: `narrow-field` (an
  editable field under 40px wide, from a frames dump), `leaf-box-style`
  (a background or border on a label or control, which only boxes draw)
  and `items` (segmented/popup `items=` with no comma is one item).
  `unlabeled` no longer warns on a button, checkbox or radio titled with
  `title=`. See docs/agents.md.
- **Added (tooling, draft):** `skills/trellis-mockup`, a Claude Code skill
  that renders a mockup headless (lint, trellis-render at three widths in
  light and dark, TrellisPreview snapshots, png-check) with a synthetic
  example; and `scripts/trellis-update.sh`, which installs the newest
  release tag into a prefix after `make check`, with `--rollback`,
  `--status` and `--dry-run`. Linux only.
- **Added (packaging):** an original TrellisPreview icon (SVG, 256 and
  1024 px PNG) in `packaging/` for the AppImage and MSI recipes.
- **Changed (lint):** an element the loader doesn't know (`<bogus>`) is
  an error. Before, trellis-lint passed it and only the loader rejected
  it, so a file that linted clean can fail lint now.
- **Added (layout):** `calc()` in lengths: px and percentages with
  `+ - * /` and parentheses, wherever a length or percentage goes
  (sizes, min/max, flex-basis, margin, padding, insets, gaps). It
  resolves like a percentage: against the same reference, and as auto
  where that reference is indefinite. Not yet in grid track lists.
  Before, such a declaration was invalid and ignored.
- **Added (layout):** `min()`, `max()` and `clamp()` in lengths, alone
  or inside `calc()` and each other (`width: clamp(200px, 40%, 480px)`,
  `padding: max(8px, 2%)`). Like `calc()`, they resolve against the
  percentage's reference, and as auto where it is indefinite. Not in
  grid track lists.
- **Added (layout):** `display: contents`. The element generates no box:
  its children are laid out as its parent's (flex items or grid items of
  the parent), and it keeps a zero frame at the parent's origin. Before,
  the value was invalid and ignored. 18 more conformance cases run.
- **Added (layout):** baseline alignment in a grid. `align-items` /
  `align-self: baseline` lines up the first baselines of the items that
  start in the same row (an item without one uses its border box's
  bottom edge), and the row grows to fit. Before, `baseline` in a grid
  was `start`. trellis-case gives Ahem text stand-ins their baseline
  (0.8 em below half the leading) unless the case sets one.
- **Fixed (layout):** `self-start` and `self-end` (on `justify-items`,
  `justify-self`, and on `align-items`/`align-self` in a column flex
  container) follow the item's own `direction`: an `rtl` item in an `ltr`
  container puts `self-start` at its right edge. Before, they were plain
  `start`/`end` of the container.
- **Added (tooling):** the WPT importer carries `direction` set on a node
  below the case root into the case (Trellis takes it per node), instead
  of skipping the test: 95 more cases.
- **Added (tooling):** the WPT importer translates css-grid's
  style-change tests (`evaluateStyleChange` and
  `evaluateStyleChangeMultiple` before and after an inline
  `el.style.prop = "value"` change) into one case per phase, ids ending
  `/before` and `/after`: 32 files, 64 cases. 56 pass. The 8 that fail are
  in `known-gaps.json`: grid baseline alignment of an item without text,
  whose baseline should be synthesized from its bottom border edge.
- **Changed (tooling):** the WPT importer reads CSS nesting (`.a { .b {} }`
  and `&`), ignores rules with `:hover`, `:focus` or `:active` (they never
  match a static page) instead of skipping the file, and implies `<body>`
  when a page omits it. One more case (col-wrap-004); the other files
  these unblocked still skip for other reasons (floats, scripts).
- **Changed (tools):** trellis-render's isolation guard is stricter: the
  home, the user Library and the user defaults directory must all resolve,
  symlinks followed, inside the private `GNUSTEP_HOME`, and a dangling or
  unreadable path component is refused. A `GNUSTEP_CONFIG_FILE` that moves
  them into the private home is accepted. Runs through
  `scripts/run-headless.sh` are unaffected; see docs/migration-0.11.md.
- **Changed (tools):** `--appearance` also sets WinUITheme's colour scheme
  (argument domain only), alongside Adwaita's.
- **Fixed (tools):** on Windows, non-ASCII file names on the command line
  arrived garbled or as nil; TrellisPreview, trellis-render and
  trellis-lint now read their arguments through NSProcessInfo. The
  `.trellis` extension is matched without case.
- **Fixed (tooling):** `scripts/env.sh` found the toolchain under `$HOME`,
  so sourcing it with a private `HOME` (as the mockup skill does) missed
  it; it now uses the account's home and exports `TRELLIS_TOOLCHAIN`.
- **Fixed (tooling):** sourcing `scripts/env.sh` overwrote the caller's
  shell variable `P`; it now uses a private name and unsets it.
- **Fixed (tooling):** `scripts/run-headless.sh` hung when the caller's
  `TMPDIR` was long (over about 60 bytes): GNUstep's message-port socket
  paths went past the 108-byte limit and the app waited forever. It now
  sets `TMPDIR` to a short `tmp` folder inside the private GNUstep home,
  and fails at once if that path would be too long.
- **Fixed (GNUstep):** with a theme whose scrollers overlay the content
  (Adwaita), a `<scroll>` drew a thin vertical line over its content's
  right edge even when there was nothing to scroll: GNUstep's theme
  draws an inner border beside the vertical scroller. Trellis now gives
  such a scroll view a vertical scroller only while its content
  overflows, as AppKit does with overlay scrollers. The content width is
  unchanged. `-hasVerticalScroller` on that scroll view now reports
  whether the content overflows. Themes with legacy scrollers (the
  default, Gumdrop) are unchanged.

## 0.10.1 (2026-11-18)

A bug fix; no layout changes.

- **Fixed:** looking up a view by id (`+[TRLoader viewWithIdentifier:inView:]`,
  `TRFindView`) threw "Tried to init array with nil object" when it
  walked past a custom scroll view (`<view type="...">` naming an
  `NSScrollView` subclass) that had no document view. TrellisPreview's
  outline overlay had the same problem. Both now treat a missing document
  view as having no children. Present since 0.1.0. If you wrapped such
  views in `<scroll><column/></scroll>` to avoid the crash, you can drop
  the wrapper.

## 0.10.0 (2026-11-18)

Layout corner cases brought closer to the browser, mostly size keywords
and shrink-to-fit grids (see docs/migration-0.10.md). Conformance is
3659/3659 on Linux, and the known gaps are down from 73 to 13, all of
them syntax Trellis doesn't support.

- **Changed (layout):** `min-height`/`max-height: min-content` (and
  `max-content`, `fit-content`) on a wrapping column with a definite
  `height` now break lines at that height, as Chrome does: the keyword's
  size is the longest line, not every item in one line. `height:
  min-content` is unchanged (one line).
- **Changed (layout):** a shrink-to-fit grid (a bounded width, such as in
  an `align-items: flex-start` column, or `width: min-content`) with less
  space than its min-content keeps its tracks' minimum sizes and
  overflows, instead of being squeezed to the space. `width: min-content`
  on a grid no longer gives 0. The same holds for the width a grid finds
  for its percentage columns before resolving them, and its
  `repeat(auto-fill/auto-fit)` columns count against a definite
  `max-width` rather than the space.
- **Changed (layout):** size keywords on flex items. A row item that
  can't shrink keeps its max-content width, so `height: fit-content`
  (min-content, max-content) is measured there, not wrapped into the
  line. In a column with an indefinite height, `stretch` on height,
  min-height or max-height acts as auto/auto/none. A `stretch` width
  (height in a row) fills the item's flex line, which in a wrapping
  container may be wider than the container.
- **Changed (layout):** size keywords on an abspos box resolve against
  the containing block less its non-auto insets, so `width: stretch`
  with `left`/`right` fills between them.
- **Changed (layout):** a root with no available width and a
  `max-width` now uses a larger `min-width` as its bound (the min wins),
  so content that grows, such as `fr` columns, fills it.
- **Changed (layout):** grids. `justify-items: auto` computes to normal,
  so auto-width items stretch (they got 0 width). Under a max-content
  width, spanning items' max-content contributions grow `auto`-minimum
  tracks. A shrink-to-fit grid's auto-fill/auto-fit columns count
  against its `min-width` when it has no `max-width`.
- **Changed (layout):** with `aspect-ratio`, a definite `min-height`
  gives a minimum width that `min-content`/`max-content` widths include.
- **Fixed:** `justify-self`/`justify-items: left` and `right` in an rtl
  grid were mirrored like start/end; they are physical edges.
- The layout changes are in docs/migration-0.10.md. Known gaps 73 to 13;
  the 13 left use syntax Trellis doesn't support (`initial`, `safe` /
  `unsafe` alignment, `display: flow-root`).

## 0.9.0 (2026-11-17)

Five layout behavior changes, each closer to the browser (see
docs/migration-0.9.md): abspos roots shrink to fit; grid auto tracks
stretch only into definite space; a root's aspect-ratio applies with a
filling auto width; column baseline groups; and abspos descendants of a
grid use their grid area. Flex intrinsic sizes follow css-flexbox 9.9.1.
Conformance is 3599/3599 on Linux and macOS, with known gaps down from 127
to 73.

- **Changed (layout):** `align-items`/`align-self: baseline` (and `last
  baseline`) in a column now forms a baseline group. The baseline is
  synthesized from each border box's start (end) edge, so the items line
  up past the largest margin. Before, it acted as flex-start. A box's own
  definite height now holds while its max-content width is measured, so a
  wrapping column with `width: max-content` breaks into lines.

- **Conformance:** a shrink-to-fit root (a float, inline-flex or
  inline-grid) inside an explicitly sized ancestor is imported as
  `width: fit-content` with that ancestor's width available, so a
  `width: 0` container gives min-content as in the browser. Six known gaps
  pass (intrinsic-size/row-005/0-3, /8, row-wrap-001/2).

- **Fixed:** the min-content width of a single-line flex row follows
  css-flexbox 9.9.1. Each item contributes the larger of its min-content
  size and its width, bounded by its flex base size when it can't grow or
  shrink. The largest desired flex fraction then decides each item's share.
  `width: min-content` (and fit-content in a narrow space) on a flex row
  gives the browser's width. max-content is never below min-content. A wrapping row's min-content is
  its largest item contribution under the same rule (gaps don't count).
- **Conformance:** the WPT importer passes an abspos root's containing
  block whatever its insets (trellis-case now shrinks such a root to fit),
  and writes a `position: fixed` root as `absolute` against the 800×600
  viewport. grid-size-shrink-to-fit-001/2 passes; known gaps 89 → 88.
- **Changed (layout):** an abspos root shrinks to fit the space it's given,
  as in CSS 2: without both left and right its auto width is fit-content,
  and without both top and bottom its auto height is its content height.
  With both insets it fills the space less the insets. Before, it always
  filled the available size.
- **Changed (layout, grid):** a grid whose width is only bounded (for
  example a shrink-to-fit grid in an `align-items: flex-start` column)
  sizes its auto columns to their content. Auto tracks stretch only into
  definite free space (CSS Grid 12.8), so an empty implicit column no
  longer takes the whole space.
- **Changed (layout):** a root with `aspect-ratio` whose auto width fills
  the available width now takes its height from the ratio, but never less
  than its content height (min-height: auto). Before, it took its content
  height. Fixes WPT stretch/aspect-ratio-1/2 and /3; known gaps are down
  to 89.
- **Fixed:** an abspos box inside static boxes whose containing block is
  a grid now takes its grid placement from that grid: its grid-row and
  grid-column name the area, as for a direct child. A grid's own
  min/max-height and min/max-width already apply when its abspos boxes
  are placed, so `bottom: 0` uses the final height. The
  `abspos-grid-descendant` skip is removed (3 cases).
- **Conformance:** the WPT importer gives an abspos root its containing
  block (the positioned ancestor's padding box, or the 800×600 viewport)
  on an axis whose size depends on it, and a `height: stretch` root its
  parent's definite height. 22 known gaps now pass: conformance is
  3581/3581 with the fix above. CSSWG #11044 cases, where a stretch box's margins count as 0
  in a parent that isn't a BFC, are tagged `margin-collapse`, and
  `min-height`/`max-height: stretch` against a definite parent is tagged
  `containing-block-height`. Known gaps are down from 127 to 91; the
  remaining stretch entries have specific reasons.

## 0.8.0 (2026-11-17)

One behavior change: a `position: static` box is no longer a containing
block (see docs/migration-0.8.md; only layouts that write `static` move).
Size keywords are added (`min-content`, `max-content`, `fit-content`,
`stretch`). Conformance is 3556/3556 on Linux. A new known-gaps list
keeps the default run honest.

- **Added:** the size keywords `min-content`, `max-content`, `fit-content`
  and `stretch` (also `-webkit-fill-available`) for `width`, `height`, their
  `min-`/`max-` forms and `flex-basis`. They are measured where the box is
  laid out: as a flex item, a grid item (in its area, once the tracks are
  sized), an abspos box or the root. Heights take the
  content height at the box's width. The intrinsic-size-keyword skip is
  removed, and conformance is 3556/3556. The 127 cases that still fail are
  listed with reasons in Tests/Conformance/known-gaps.json, a new skip list
  (`known-gap`; `--all` runs them). Most are roots sized against a
  containing block the imported case doesn't carry, flex container
  intrinsic sizing (css-flexbox 9.9.1) and grid keyword cases not yet
  analysed.
- **Changed (layout):** a `position: static` box is no longer a containing
  block. Its absolutely positioned children are placed against the nearest
  positioned ancestor's padding box (or the layout root's), as in CSS and
  Yoga 3. Insets and percentages use that box, and auto insets keep the
  static position in the real parent. Boxes default to `position: relative`,
  so layouts that never say `static` don't change. The 128 Yoga
  `position: static` cases now run by default: conformance is 3280/3280. See docs/migration-0.8.md.
- **Conformance:** the WPT importer writes `position: static` on static
  elements that have an abspos descendant, so the case's containing block
  is the CSS one. Of the six `abspos-ancestor-cb` cases, three are now
  tagged `abspos-grid-descendant` (a grid container beyond the parent is
  the containing block: its grid placement and post-min-height size don't
  reach the box yet) and three `margin-collapse` (the importer now notices
  a child's top margin collapsing through a plain-block case root when a
  y offset is measured from the root, or its bottom margin out of a checked
  auto height).
- **Fixed:** in grid row sizing, an item with `aspect-ratio`, a stretched
  or definite width and a percentage height now gets its height from the
  aspect ratio, as CSS does: the percentage counts as `auto` while the rows
  are sized. Before, the row stayed at the grid's height
  (WPT grid-item-aspect-ratio-justify-self-001).
- **Fixed:** `trellis-render` and TrellisPreview dumps mark a view hidden
  when its node is (`hidden` or `display: none`), including a parked split
  pane's subtree.

## 0.7.1 (2026-11-17)

Fixes, no API or layout-rule changes: split panes honour `display: none`,
TrellisPreview's exit codes and appearance check, and a migration guide
(docs/migration-0.7.md). Conformance 3152/3152 on Linux and macOS.

- **Fixed:** a split pane whose resolved style is `display: none` (for
  example from a container query) leaves the split like a hidden pane, and
  comes back when the style changes; it used to keep its width. Frame dumps
  (trellis-render, TrellisPreview) mark hidden panes `"hidden": true`.
- **Fixed (TrellisPreview):** `--snapshot` / `--export-json` exit 1 when
  the spec or its sample doesn't load (the snapshot of the error message is
  still written); `--appearance` takes only `light` or `dark` (exit 2
  otherwise). Its frames JSON now carries each node's `style`, `overflow`
  and matched `container` conditions, like trellis-render's.

- docs/migration-0.7.md: what changed for a screen from 0.5.x to 0.7 and
  what to check, with a fixture (Tests/Reference/migration.trellis) and
  `make check-migration`.

## 0.7.0 (2026-11-17)

Changes grid layout behavior (a minor version, so pins on 0.6.x don't
move): space from items spanning several tracks follows CSSWG #3648. No
API changes. Conformance 3152/3152 on Linux and macOS (WPT 34bdce1).

- The macOS build uses current AppKit names (no deprecation warnings);
  GNUstep is unchanged.
- Tooling: `make check-reference` (GNUmakefile and Makefile.macos)
  replays golden frame dumps from both platforms through the engine and
  checks that a changed geometry value is caught; trellis-render and
  TrellisPreview dumps record `measured` sizes; WPT refreshes are
  reviewed with Tests/Conformance/tools/snapshot_diff.py.
- **Behavior change (grid):** a spanning item's extra space now goes to
  the spanned tracks that can still take it before any track grows past
  its growth limit (CSSWG #3648, CSS Grid 2 12.5.1 "distribute space to
  non-affected tracks"). An empty intrinsic track next to a spanning item
  stays at its content size instead of absorbing the overflow. Matches
  WPT 34bdce1's revised grid-gutters-and-flex-content-001. Two older WPT
  cases that predate the change are listed in
  Tests/Conformance/upstream-stale.json.

## 0.6.0 (2026-11-17)

Changes layout behavior (a minor version, so pins on 0.5.x don't move):
children of `display: block` no longer flex, and percentage heights
resolve only against definite heights, as in CSS. Adds right-to-left
support in the view layer (`dir="rtl"`, logical properties that follow
`direction`) and `-[TRBoxView inheritedLayoutDirection]`; nothing is
removed from docs/api.md. Conformance: 2977/2977.

- **Behavior change:** children of `display: block` never grow or
  shrink, and their `flex-basis` is ignored, as in CSS block flow. A
  `height: 100px` child of a 50px block now overflows instead of being
  squeezed. Use a `<column>` (or `display: flex; flex-direction: column`)
  where children should flex. trellis-lint warns on `flex`, `flex-grow`,
  `flex-shrink` and `flex-basis` on a block's children.
- **Behavior change:** a percentage height resolves only against a
  definite height (css-flexbox 9.8): a fixed height, a stretched item,
  or a flexed item of a column whose height is definite. Inside an item
  aligned `flex-start` in a row, or an item of an auto-height column,
  `height: 50%` now acts as `auto` (it took half of the laid-out height).
  With these two, every conformance case that runs passes (2977/2977).
- **Fixed:** an absolutely positioned grid item now takes `justify-self`
  and `align-self` (or the grid's `justify-items` / `align-items`) in an
  axis whose insets are both auto, and its margins; both were ignored. A
  set inset still positions it as in CSS 2. WPT: with inline-grid cases
  enabled, wpt-grid passes 1383/1390 (was 1324).
- **Fixed:** logical properties follow `direction`: in a right-to-left box
  `margin-inline-start`, `padding-inline-start`, `border-inline-start`
  and `inset-inline-start` are the right edge (they were always the left).
  Each box maps them by its own direction, inherited when unset, and
  declaration order decides between a logical and a physical side
  (`margin-right: 5px; margin-inline-start: 10px`), as in CSS.
- **Added:** the shorthands `margin-inline`, `margin-block`,
  `padding-inline`, `padding-block`, `inset-inline` and `inset-block`,
  and the logical sizes `inline-size`, `block-size` and their `min-`/`max-`
  forms (horizontal writing only, so inline is the width).
- **Fixed:** `position: relative` offsets (`left`, `top`, ...) on grid
  items were ignored; they now move the item, against its grid area. With
  both `left` and `right` set, an rtl container uses `right`, in flex too.
- **Added:** `dir="rtl"` / `dir="ltr"` in markup, as in HTML (any other
  value is an error). A box in a split pane or a scroll view lays out with
  the direction around it; it was always ltr. On Cocoa the default follows
  `NSApp.userInterfaceLayoutDirection`. `-[TRBoxView
  inheritedLayoutDirection]` says which direction a box inherits.
- **Fixed:** `-[TRStyle declarationString]` writes logical sides back as
  logical sides, so a frame dump of an rtl screen reads back the same.
- `trellis-case` accepts a declaration string as a node's `style`, and
  no longer skips conformance cases that need logical properties
  (WPT: 4 more pass).

## 0.5.1 (2026-11-17)

Adds API (listed in docs/api.md, nothing removed): split panes that can
be hidden, keyboard resizing of split dividers, a `disabled` attribute
and `TRSetEnabled`; focus and accessibility fixes, new lint checks, a
Focus Order view in TrellisPreview, and linear-time markup parsing.

- **Fixed:** markup parsing was quadratic in the file's size (each
  element's line and column were counted from the start): 6,000 elements
  took 1.2 s to parse, now 19 ms, so TrellisPreview reloads big screens
  quickly. Load and layout were already linear (6,000 elements: about
  125 ms and 105 ms on Linux). `Tests/Engine/markup-scale.m` guards it.
- **Added:** keyboard resizing for `<split>`: the split is a Tab stop
  after its first pane (macOS: with full keyboard access); arrows move
  the divider 10pt (1pt with Option), Home/End go to the limits, `[`/`]`
  pick the divider. `TRSplitView.enabled` (and `disabled` on a split)
  stops dragging and the keyboard. A `TRKeyViewProvider` may list itself
  to be a Tab stop. TrellisPreview's focus order skips views that can't
  take focus.
- **Added:** `disabled` on a control, or on a container to disable every
  control in it (labels are left alone), and `TRSetEnabled(view, YES|NO)`
  in code; `"disabled"` in sample files. Disabled controls stay in the
  key-view loop (Tab skips them), so enabling one needs no relayout.
  trellis-lint: a bad value is an error; `disabled` on a label, text,
  image, spacer, separator or progress bar is a warning.
- **trellis-lint:** `tabindex` must be a whole number (error), and a
  positive one inside a `<template>` is a warning: every copy shares it,
  so the copies jump ahead of the rest of the screen.
- **TrellisPreview:** View > Focus Order (⌘K) numbers the controls in
  Tab order and links them; `--focus-order` for snapshots. Export Frames
  JSON adds `focusOrder` (each control's id, else its class).
- **Added:** split panes can be hidden: `hidden` on a `<split>` pane, or
  `-[TRSplitView setHidden:forPane:]` and `-isPaneHidden:`. The pane and
  its divider leave, the others take its space, and it comes back at the
  size it had; focus inside moves out. (Before, `hidden` on a pane was a
  load error.) A sample file's `"hidden"` works on panes too.

- **trellis-lint:** `unlabeled` now covers `<segmented>` (the group needs
  a name) and segmented items with no text; a `label-for` whose target is
  hidden while the label isn't is a warning. Markup tests gain
  `Tests/Markup/warn/` cases (lint must warn, not fail).
- **Fixed:** hiding the view that has keyboard focus (`hidden`,
  `-setHidden:forSubview:`, a container query) moves focus to the next
  view in the loop on Cocoa too; GNUstep already did.
- **Fixed:** while a text field was being edited, rebuilding the key-view
  loop put the field editor in it in place of the field (GNUstep).
- **Fixed:** scrolled content that hides or shows a view on its own
  layout now updates the outer box's key-view loop.

## 0.5.0 (2026-11-17)

Adds API (listed in docs/api.md, nothing removed): `<split>` resizable
panes, `<segmented>` controls, a `hidden` attribute and
`-setHidden:forSubview:`, per-side borders, and dashed, dotted and double
borders that paint as such.

- Dashed, dotted and double borders draw as such (they drew solid).
  `border: 2px none` now has no width, as in CSS.
- `hidden` attribute, `-[TRBoxView setHidden:forSubview:]` and
  `-isSubviewHidden:`, and `TRNode.hidden`: hide a view without touching
  its style, so showing it again needs no `display:`. A sample file's
  `"hidden"` uses it too (it used to set the view's own flag, which the
  next layout undid).
- On GNUstep, `AccentColor` and `LinkText` never resolve to a grey: with
  the default theme (whose selection colour is white) they drew white on
  white; they now fall back to a fixed blue. Adwaita and Gumdrop keep
  their own selection blue.
- Per-side borders: `border-top`, `-right`, `-bottom`, `-left` (and the
  logical `border-inline-*`/`border-block-*`) shorthands and the
  `border-<side>-style` longhands. Sides that differ draw separately
  (square corners). `border:`, `border-color:` and `border-style:` reset
  the sides.
- `<segmented>` and `TRSegmentedControl`: a segmented control with
  `<item>` children or `items=`, `tracking=one|any|momentary`, a
  selection by title in markup, code (`selectedTitles`) and sample files,
  sized so every label fits in the bold face too. A selection under
  `tracking="momentary"` is an error (AppKit keeps none).
- `<split>` and `TRSplitView`: resizable panes, sized from each pane's
  CSS (starting size, min/max, flex-grow), with divider positions kept
  under `autosave=` and readable and settable in code.

## 0.4.0 (2026-11-17)

Adds API (listed in docs/api.md, nothing removed): virtualized lists and
grids (docs/design-virtualization.md), CSS custom properties with
built-in theme tokens, layout transitions, rich text in labels, a
tutorial with a CI job, Preview export and appearance switching, and a
target-size lint.

- **Added:** `<virtual layout="list|grid">` and `TRVirtualBox`, a scroll
  view that builds views only for the items on screen (plus overscan):
  - each item is a copy of a `<template>`, reused from a pool per
    template; a template whose root has `grid-column: 1 / -1` takes a
    whole row (group headers);
  - items are measured when they come on screen, and scroll anchoring
    keeps the top item still through measures, inserts, removals and
    resizes;
  - Tab walks the visible items in order and scrolls the next one in past
    the edge (Shift-Tab too); the focused item is never recycled;
  - the box is a list or grid for accessibility, with the full count and
    columns, and each item records its index, row and column
    (`TRAccessibilityCollection`, `TRAccessibilityPosition`;
    NSAccessibility on Cocoa);
  - container queries inside items test the box's containers.
- **Added:** `TRVirtualLayout`, the window engine (Foundation only):
  item heights only, grid columns from the real grid engine.
- **Added:** `TRVirtualDataSource`, `-[TRBoxView heightForWidth:]`,
  `TRKeyViewProvider`, `TRApplyLeafStyle`,
  `+[TRLoader instantiateTemplateElement:ofDocument:error:]`.
- **Added:** sample files fill a virtual box (`items`, runs with
  `_repeat`, `{i}` / `{n}` / `{n:W}`, `scroll-to`); trellis-render and
  TrellisPreview dump and lint its visible items.
- **trellis-lint:** checks `<virtual>` (template children, `template=`,
  `layout=`); duplicate ids are counted per template.
- **Fixed:** a template whose root is a control now gets its text style
  (it had none).
- **Measured** at 10,000 items on Linux: the engine scrolls at 0.24 ms
  per viewport step (list) and 0.67 ms (grid with headers), flat at
  100,000, with +5 MB peak RSS against +89 MB for one ordinary tree of
  the same rows; real views in a 900x800 window, 0.95 ms (list) and
  2.8 ms (grid) per step with at most 47 and 133 views alive.
- **Tests:** Tests/Engine/virtual-layout.m (`make check`),
  Tests/View/virtual-box.m and virtual-bench.m (`make check-gui`, zombies
  on), `trellis-bench --virtual N`.
- **Dogfood:** dogfood/work/Work-virtual.trellis, the Work wall with
  2,000 made-up agents.
- **Keyboard on Cocoa:** where AppKit can't Tab to an item's controls
  (buttons without full keyboard access), Tab and Shift-Tab step from the
  focused item, one at a time (found by the macOS check; a test simulates
  it on Linux).
- **Added:** CSS custom properties in .trellis files: `--name: value`
  inherits down the element tree, and `var(--name)` /
  `var(--name, fallback)` works in any value (custom properties may use
  others; a cycle is an error). An undefined `var()` is an error at the
  element, so trellis-lint reports it. A custom property set inside an
  `@container` block applies within it.
- **Added:** built-in tokens, defined in every document: font sizes,
  control and field heights, scroller width (from the running theme via
  `TRUpdateThemeTokens`, at each load), spacing and radius steps, and
  aliases of the system colours (`--tr-accent`, `--tr-muted`, ...).
  Tests/Engine/custom-properties.m runs in `make check`.
- **Changed:** `-[TRMarkupDocument declarationsForElement:]` returns
  declarations with custom properties resolved, and TRStyle ignores
  `--name` declarations set from code.
- **Added:** the `touch-target` lint (WCAG 2.2, 2.5.8): a control under
  24x24 px whose 24 px circle reaches another control in the same
  scroller is a warning. Frame dumps mark controls `interactive`.
  Tests/Engine/lint-targets.m in `make check`; no finding in any example
  or dogfood screen at 340 and 900 px.

- **TrellisPreview:** View > Light / Dark Appearance (GNUstep: the
  Adwaita colour scheme, set for the process before the theme loads, so
  switching relaunches Preview with the same file and size; macOS: the
  window's appearance), and File > Export PNG… / Export Frames JSON…
  (trellis-render's `--json` document, with lint). Headless flags
  `--export-json` and `--appearance`. Tests/View/preview-export.sh in
  check-gui. On macOS the snapshot and JSON resolve colours under the
  chosen appearance, with the window background drawn in (found by the
  macOS check).
- **Tests:** virtual-box.m waits for focus to leave a sentinel before
  the next Tab (the hand-off is deferred; on Cocoa it could take more than
  one run-loop pass once the list scrolls). Found and fixed by the macOS
  check.

- **Docs:** docs/tutorial.md, "Build your first Trellis app": a small app
  with a layout, an owner, lint, renders at two widths, a container query
  and a smoke test. `scripts/check-tutorial.sh` extracts its files and
  steps and runs them; CI runs it on every push (including tutorial-only
  edits).

- **Added:** rich text in `<label>` and `<text>`: `<b>`/`<strong>`,
  `<i>`/`<em>`, `<code>`, `<br/>`, and links. `<a action="sel:"
  href="...">` sends the action to the owner with the label as sender
  (`clickedLink` is the href; trellis-lint checks the action); a bare
  http(s)/mailto href opens. The runs follow the label's style, and the
  view is a `TRRichLabel`. `-[TRMarkupElement content]` gives text and
  children in order. Tests/View/rich-text.m (check-gui).

- **Added:** layout transitions, opt-in: `-tr-layout-transition: 200ms`
  (with `linear` / `ease-in-out`, or `none`) on a box animates its
  subviews, and nested boxes', to their new frames after content or style
  changes. Resizes don't animate, first appearances don't, a change
  mid-way starts from the current frames, and reduced motion (Cocoa's
  setting, `TRReduceMotion` / `TRELLIS_REDUCE_MOTION=1` on GNUstep, or
  `+[TRBoxView setReducesMotionOverride:]`) turns it off.
  `-layoutTrellisAnimated` and `isAnimatingLayout` on TRBoxView, and
  for tests a fixed clock (`+setAnimationTimeOverride:`) with
  `-stepLayoutAnimation`, so animations step deterministically however
  slowly timers fire.
  Tests/View/layout-transition.m (check-gui, zombies on).

## 0.3.0 (2026-11-16)

Adds API (listed in docs/api.md, nothing removed):

- **Added:** `-tr-warning-background` and `-tr-warning-text`, a soft
  peach and dark brown pair that stays light in both appearances, like
  `Mark`/`MarkText`.
- **Added:** `<button bordered="no">` for flat, title-only buttons, and
  `color:` on buttons (it colours the title). Their cell,
  `TRFlatButtonCell`, draws the title itself: the Adwaita theme draws
  push-button titles in its own colour. trellis-render reports a flat
  button's real title colour to the contrast lint.
  Tests/View/flat-chips.trellis checks both in appearance.sh.
- **Fixed (Cocoa):** fixed CSS colours (hex, `rgb()`) are made in sRGB,
  as CSS defines them; they were generic RGB and drew slightly shifted.
  GNUstep is unchanged.
- **Dogfood:** the desk spec uses both, and pins its decision bar.

## 0.2.3 (2026-11-16)

No API changes.

- **Fixed:** a flex item's definite cross size is clamped by its min/max
  before its content is measured. A column item with `width: 100%;
  max-width: 920px` measured its height at the full width, so a wrapping
  row inside it came out a row short and overflowed. Two engine cases.
- **Tests:** Tests/Markup/run.sh takes `LINT=`, and appearance.sh and
  scroll-container-query.sh take `RENDER=`, so the macOS job can point
  them at its build.
- **Dogfood:** dogfood/desk, the triage desk shell and four cards.

## 0.2.2 (2026-11-16)

No API changes.

- **Fixed:** a hang on GNUstep (0.2.0 to 0.2.1). The managed key-view loop
  was a closed ring, and GNUstep's `-nextValidKeyView` walks a chain until
  it finds a view that can become key, nil or its start. So when every
  view in the ring was hidden or disabled, and the search started outside
  it, the search never ended. On GNUstep the chain is now open and wraps
  through a private sentinel view, which leads back in only while some
  member can take focus. On Cocoa the loop stays a closed ring, as in 0.2.1: AppKit's
  search stops on its own, and overriding the key-view getters there
  leaves dangling back-pointers (found by the macOS check). Views that
  leave the loop are unlinked, and
  `managesKeyViewLoop = NO` unlinks what Trellis linked.
  Tests/View/key-view-hang.m (KEYHANG in `make check-gui`) covers all
  hidden, all disabled, a hidden box and all `display: none`, with an
  alarm guard. On GNUstep, walking raw `-nextKeyView` now passes through
  the sentinel (a view outside the tree) between the last view and the
  first; Tab (`-nextValidKeyView`) skips it.

## 0.2.1 (2026-11-16)

No API changes.

- **Fixed:** a crash (use-after-free) when a box tree was freed with a
  layout still queued. The deferred layout now goes through a helper
  that holds the box weakly, and a box being freed schedules nothing.
  This affects v0.1.0 through v0.2.0 on GNUstep, where the delayed
  performer doesn't keep a deallocating box alive.
  Tests/View/dealloc-pending-layout.m (DEALLOC in `make check-gui`, run
  with NSZombieEnabled) covers it.
- **Fixed:** `MarkText` is black: `Mark` is a light highlight in both
  appearances, and MarkText used to follow the text colour, so it turned
  near-white on yellow in dark. Tests/View/mark.trellis covers it in
  appearance.sh.
- **Lint:** `overflow` allows a measured (text) leaf to stick out of its
  parent by up to 1 px, the pixel rounding Trellis shares with Yoga.

## 0.2.0 (2026-11-16)

Adds API (listed in docs/api.md, nothing removed): keyboard focus order,
accessibility attributes, dev hot reload.

- **Added:** opt-in dev hot reload. With `TRELLIS_HOT_RELOAD=1`, the
  `TRHotReload` default or `+[TRLoader setHotReloadEnabled:]`, boxes
  loaded from files are rebuilt in place when the file changes. Outlets
  and actions are bound again, and the owner gets `-trellisDidReload:`.
  A broken edit keeps the old layout. `make hot_reload=no` compiles it
  out.
- **Fixed:** `aspect-ratio` on a root box. A definite width or height
  now gives the other size through the ratio. Sizes are floored at
  padding plus border and clamped by min/max first, and an empty root
  with both sizes auto starts from its minimum height. Added
  `aspect-ratio: auto <ratio>`, whose ratio applies to the content box
  even under border-box. WPT css-sizing goes from 10/21 to 20/21.
- `display-table` cases are skipped by default.

- **Added:** accessibility basics. `a11y-label`, `label-for` and
  `role="group|none"` in markup, mapped to NSAccessibility on Cocoa and
  recorded on GNUstep (whose AppKit has no accessibility setters yet).
  trellis-lint warns `unlabeled` and rejects a `label-for` without a
  target or an unsupported `role`. The demos and dogfood proposals now
  label every control.
- **Added:** keyboard focus order. The outermost TRBoxView links its
  controls into a nextKeyView loop in document order after every layout,
  skipping hidden ones (container queries included); `tabindex="N"`
  overrides it and `tabindex="-1"` leaves a control out. API:
  `managesKeyViewLoop`, `-recalculateTrellisKeyViewLoop`, `firstKeyView`,
  `TRSetTabIndex`/`TRTabIndex`.
- **Fixed:** container queries inside a `<scroll>` now test the nearest
  container outside the scroller. They used to test the scroller's
  content box, so a classic, space-taking scroller shifted the
  breakpoint (Gumdrop at 520px; reported by a pilot app).

## 0.1.1 (2026-11-16)

Dark appearance and themes. In Dark (macOS) or a dark GNUstep theme, a
fixed CSS background kept its light colour while unstyled text turned
light, so text vanished.

- **CSS system colours:**
  - `Canvas`, `CanvasText`, `Field`, `FieldText`, `ButtonFace`, `ButtonText`,
    `ButtonBorder`, `GrayText`, `Highlight`, `HighlightText`, `SelectedItem`,
    `SelectedItemText`, `AccentColor`, `AccentColorText`, `LinkText`, `Mark`
    and `MarkText`;
  - plus `-tr-window-background`, `-tr-separator`, `-tr-secondary-text` and
    `-tr-error`.

  They resolve to AppKit's dynamic colours at draw time, so they follow the
  appearance and the GNUstep theme.
- **trellis-lint `colour-pair`:** warns about a fixed background with text
  that follows the system, or a fixed text colour over a system background.
- **trellis-render:** `--appearance light|dark` (DarkAqua on macOS,
  Adwaita's colour scheme on GNUstep). It passes `-DefaultsKey value`
  through, and dumps the resolved colours (`background`, `textColor`,
  `windowBackground`).
- **Render lint `low-contrast`:** text under 3:1 against its resolved
  background.
- **Specs:** the demos and dogfood specs now use system colours. The
  Tickets specs' selected rows use HighlightText. The dogfood reply text
  view no longer collapses.
- **`make check-gui`** adds Tests/View/appearance.sh, which renders every
  screen in light and dark and checks a bad fixture is caught.

## 0.1.0 (2026-11-16)

The first versioned release (private).

- **Engine (libTrellisEngine, Foundation only):**
  - CSS Flexbox and CSS Grid layout, with container queries.
  - Absolute positioning against the parent, physical and logical
    alignment keywords, `safe`/`unsafe` overflow alignment, and
    `aspect-ratio`.
  - Pixel-grid rounding.
  - Defaults: `border-box`, and `display: block` is a column flex container
    (see docs/agents.md section 4).
- **Grid:**
  - explicit and implicit tracks, including implicit tracks before the
    explicit grid;
  - `repeat()` with auto-fill/auto-fit, whose count also comes from
    min/max sizes;
  - `minmax()`, `fit-content()`, fr sizing (indefinite and min/max-bounded),
    and percentage tracks, gaps and margins;
  - named areas, auto-placement (sparse and `dense`), multi-size
    `grid-auto-rows/columns`;
  - the automatic minimum size of items;
  - abspos items in grid areas.
- **AppKit layer (libTrellis):**
  - TRBoxView, and the .trellis markup loader TRLoader (outlets by KVC,
    actions, templates, sample content);
  - view measurement, with the `TRSizeForWidth` hook for width-dependent
    views.
- **Tools:**
  - trellis-lint (markup, styles and owner bindings);
  - trellis-render (headless PNG and frame JSON with layout lint; window-free
    on macOS);
  - trellis-case (JSON conformance cases), trellis-bench, and the
    TrellisPreview app.
- **Builds:** GNUstep (gnustep-make; `make -j`, `make shared=no`,
  `make check`, `make check-gui`) and macOS (Makefile.macos, plain Apple
  clang).
- **Conformance at release, the same on Linux and macOS:**
  - Yoga gentest 906/906, WPT css-grid 1201/1201, and WPT css-flexbox
    827/838.
  - The 11 flexbox failures are the documented block-as-column divergence.
- **Known gaps:** no block or inline flow, no `calc()`, no named grid lines
  or subgrid, and abspos is relative to the parent box. See
  docs/known-issues.md.
