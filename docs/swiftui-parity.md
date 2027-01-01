# From SwiftUI to Trellis

For an agent or a person who thinks in SwiftUI and has to write a screen in
Trellis. Find the SwiftUI name, take the example, and read the section of
[agents.md](agents.md) it belongs to before you rely on the details.
What Trellis doesn't have is under [Gaps](#gaps): look there before you
design around something.

**Three differences behind all the others**

1. **Structure is markup, looks are CSS.** What a modifier does in SwiftUI is
   a declaration in the stylesheet. Order doesn't matter as it does with
   modifiers: a box has one padding, inside its border.
2. **The model is an Objective-C object** (`TRLoadOptions.dataContext`), read
   through KVC and followed through KVO. Bindings take a key path, or
   `!path`, and no expressions: a computed value is a property of the model.
3. **The theme draws the controls.** Use roles (`<card>`, `<entry-row>`,
   `kind="primary"`) and tokens (`var(--tr-space-m)`), and the screen fits
   Adwaita, Windows and macOS.

The examples are checked: `make check` lints each one
(`scripts/check-parity-doc.sh`) and the view test parity-doc loads it. "Since" is the version it came with, where that's 0.13 or
later. 0.15 and later aren't released yet.

## Layout

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `HStack`, `VStack` | `<row>`, `<column>`, with `gap` | `<row style="gap: 8px"><label>Name</label><field placeholder="Name"/></row>` | |
| `ZStack`, `.overlay`, `.background { }` | `position: absolute` in a box | `<box><label>Photo</label><badge count="3" style="position: absolute; top: 0; right: 0"/></box>` | |
| `Spacer`, `Divider` | `<spacer/>`, `<separator/>` | `<row><label>Left</label><spacer/><label>Right</label></row>` | |
| `Grid`, `GridRow` | `display: grid` | `<box style="display: grid; grid-template-columns: auto 1fr; gap: 8px"><label>Name</label><label>Parser</label></box>` | |
| Columns shared across groups | `subgrid` | `<box style="display: grid; grid-template-columns: auto 1fr"><box style="display: grid; grid-column: 1 / -1; grid-template-columns: subgrid"><label>Name</label><label>Parser</label></box></box>` | 0.17 |
| `LazyVGrid(.adaptive)` | `repeat(auto-fill, minmax())`; in a `<virtual layout="grid">` for hundreds | `<box style="display: grid; grid-template-columns: repeat(auto-fill, minmax(150px, 1fr)); gap: 10px"><card><label>One</label></card></box>` | |
| `.frame`, `.frame(maxWidth: .infinity)` | `width`, `min-width` and so on; `flex: 1` | `<row><field placeholder="Search" style="flex: 1; min-width: 120px; max-width: 400px"/></row>` | |
| `.fixedSize`, `.layoutPriority` | `flex-shrink: 0` | `<row><label style="flex-shrink: 0">Total</label><text>A long note that gives way</text></row>` | |
| `.padding`, `.offset` | `padding`, `margin`; `position: relative` with `top` and `left` | `<box style="padding: 12px"><label style="position: relative; top: 2px">Text</label></box>` | |
| `.alignmentGuide(.firstTextBaseline)` | `align-items: baseline` | `<row style="align-items: baseline"><label kind="title">12</label><label>open</label></row>` | |
| `.aspectRatio` | `aspect-ratio` | `<box style="width: 160px; aspect-ratio: 16 / 9"/>` | |
| `ViewThatFits`, size classes | `@container` | `<column class="page"><row class="bar"><button>Save</button></row><style>.page { container-type: inline-size; } @container (max-width: 400px) { .bar { flex-wrap: wrap; } }</style></column>` | |
| `GeometryReader`, to size by the container | `cqi` and the like, in any length | `<column style="container-type: inline-size"><label style="font-size: clamp(14px, 4cqi, 28px)">Title</label></column>` | 0.17 |
| `GeometryReader`, `.onGeometryChange`, to know a frame | `layout-action=` | `<box layout-action="chartPlaced:" style="height: 120px"/>` | 0.17 |
| `anchorPreference`, placing by another view | Anchor positioning | `<column><button style="anchor-name: --save">Save</button><label style="position: absolute; position-anchor: --save; position-area: bottom">Saved</label></column>` | 0.17 |
| `HSplitView`, `NavigationSplitView` | `<split>`; `kind="sidebar"` with `collapse-below=` | `<split kind="sidebar" collapse-below="auto" autosave="main"><nav-sidebar style="width: 200px"><nav-item title="Inbox" selected="yes" action="showInbox:"/></nav-sidebar><column style="flex-grow: 1; min-width: 360px"><label>Mail</label></column></split>` | 0.13 |
| `.inspector` | `<split kind="inspector">` | `<split kind="inspector" collapse-below="auto"><column style="flex-grow: 1; min-width: 360px"><label>Document</label></column><column style="width: 220px"><label>Details</label></column></split>` | 0.13 |
| `.environment(\.layoutDirection)` | `dir="rtl"`, and logical sides (`margin-inline-start`) | `<row dir="rtl"><label style="margin-inline-start: 8px">Name</label></row>` | |

## Data and state

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `@Observable`, `@ObservedObject` | The data context; `bind=` shows a value | `<label bind="thread.subject"/>` | 0.13 |
| `@Binding`, `$draft.subject` | `bind-value=`, both ways, with KVC validation | `<field bind-value="draft.subject" placeholder="Subject"/>` | 0.15 |
| `@State` | `<state>` in a `<component>` | See [Components](#components) | 0.15 |
| `if`, `else` | `<if>`, `<else>`: built and let go | `<column><if test="error"><label bind="error"/></if><else><label>Up to date</label></else></column>` | 0.15 |
| `ForEach(items, id:)` | `<each items= key=>`: up to about a hundred | `<column><each items="drafts" key="ident"><label bind="subject"/></each></column>` | 0.15 |
| `.opacity(x ? 1 : 0)`, `.hidden()` to keep the view | `bind-hidden=` | `<label bind-hidden="!isLate">Late</label>` | 0.13 |
| `if count > 3 && kind != .card` | A condition in `test=`, `bind-hidden=`, `bind-enabled=`, `bind-class=` or `bind-state=` | `<column><if test="count > 3 and kind != 'card'"><label>Many</label></if></column>` | 0.22 |
| `.disabled(!canSend)` | `bind-enabled=`, on a control, a box around several, or a `<list-row>` (since 0.23) | `<button bind-enabled="canSend" action="send:">Send</button>` | 0.15 |
| A modifier with a condition | `bind-state=` with `:state()`; `bind-class=` when what's inside changes too | `<row class="msg" bind-state="picked: isPicked"><label bind="subject"/><style>.msg:state(picked) { background-color: var(--tr-state-accent-tint); }</style></row>` | 0.15 |
| A modifier with a number or colour from data | `bind-var=` | `<row class="track" bind-var="--fill: job.percent"><row class="bar"/><style>.track { --fill: 0; } .bar { width: calc(var(--fill) * 1%); height: 6px; background-color: var(--tr-accent); }</style></row>` | 0.15 |
| `Text(date, format:)` | `format=`, a formatter the app registers (`-registerFormatter:forName:`) | `<label bind="sent" format="day"/>` | 0.13 |
| `.environment`, for data | The data context; for a component `-setContextProvider:forComponent:` | In code | 0.13 |
| `.environment`, for looks | Custom properties: they inherit | `<column style="--gap: 6px"><row style="gap: var(--gap)"><label>One</label><label>Two</label></row></column>` | |
| `@SceneStorage`, for panes and folds | `autosave=` on `<split>`, `<table>`, `<disclosure>` and a foldable `<row-list>` | `<disclosure title="Details" autosave="details"><label>More</label></disclosure>` | 0.13 |

## Lists and scrolling

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `List`, a few rows | `<row-list>` with `<list-row>` | `<row-list heading="Needs you" count="1"><list-row title="Parser" subtitle="Waiting" action="open:"/></row-list>` | 0.13 |
| `List`, `LazyVStack`, many rows | `<virtual>`: views only for what's on screen | `<virtual items="threads" estimated-size="44"><template id="t"><row><label bind="subject"/></row></template></virtual>` | 0.13 |
| `LazyHStack` | `<virtual axis="horizontal">` | `<virtual axis="horizontal" items="threads" estimated-size="120" style="height: 60px"><template id="t"><row><label bind="subject"/></row></template></virtual>` | 0.21 |
| `LazyHGrid` | `<virtual layout="grid" axis="horizontal">` with `grid-template-rows` | `<virtual layout="grid" axis="horizontal" items="threads" estimated-size="120" style="height: 120px; grid-template-rows: repeat(2, 1fr)"><template id="t"><row><label bind="subject"/></row></template></virtual>` | 0.23 |
| `Table`, `sortOrder`, `selection` | `<table>`; `selection="multiple"` too | `<table items="projects" key="id" sort="name" selection="multiple" action="open:"><table-column id="name" title="Project" width="flex" sort-key="name" bind="name"/></table>` | 0.13 |
| `OutlineGroup`, `List(children:)` | `<outline>` | `<outline items="folders" children="children" key="path" bind-expanded="open" action="show:"><template id="f"><row><label bind="name"/></row></template></outline>` | 0.19 |
| `Table` with `DisclosureTableRow` | `<outline>` with `<table-column>`s | `<outline items="calls" children="callees" key="path" sort="self"><table-column title="Function" sort-key="name" bind="name"/><table-column id="self" title="Self" width="80" align="end" sort-key="selfTime" sort-first="descending" bind="selfTime"/></outline>` | 0.23 |
| A `TextField` in a `TableColumn`; `.contextMenu(forSelectionType:primaryAction:)` | `edit-on="double-click"`, and `open-action=` for one column's double click | `<table items="bookmarks" key="id" action="open:"><table-column id="title" title="Title" width="flex" edit-on="double-click"><template><label bind="title" editable="in-place" action="renamed:"/></template></table-column></table>` | 0.23 |
| `Section`, `pinnedViews: .sectionHeaders` | `position: sticky; top: 0` on a `<template>`'s root | `<virtual><template id="message"><row><label id="subject"/></row></template><template id="day"><row style="position: sticky; top: 0; background-color: Canvas"><label id="date"/></row></template></virtual>` | 0.19 |
| `NavigationStack(path:)`, `navigationDestination`, `navigationTitle` | `<nav-stack>` with a `<nav-page>` for each kind; the path is the model's array | `<nav-stack bind-path="path" page="kind"><nav-page name="home" title="Projects"><label>All of them</label></nav-page><nav-page name="project" bind-title="name"><label bind="summary"/></nav-page></nav-stack>` | 0.19 |
| `Section` | `heading=` on `<row-list>` or `<group>`; in a `<virtual>`, a template for the header | `<group heading="Setup" description="For everyone"><entry-row label="Name"><field placeholder="Name"/></entry-row></group>` | 0.13 |
| `ScrollView` | `<scroll>`; `horizontal="auto"` | `<scroll horizontal="auto"><row><label>Wide</label></row></scroll>` | 0.13 |
| `.onScrollGeometryChange` | `scroll-action=`, then `trellisScrollOffset` | `<scroll scroll-action="pageScrolled:"><label>Text</label></scroll>` | 0.17 |
| `.onAppear` on a list's last row, `.onScrollVisibilityChange` | `visible-action=`, sooner with `visible-margin=` | `<scroll><column><label visible-action="loadMore:" visible-margin="400px">Loading more</label></column></scroll>` | 0.22 |
| `.scrollPosition($position)` to come back to it | `bind-scroll=` | `<scroll bind-scroll="place"><label>Text</label></scroll>` | 0.22 |
| `ScrollViewReader`, `.scrollPosition(id:)` | `-scrollToIdentifier:position:`, `-currentIdentifierAmong:`; in a `<virtual>`, `-scrollToItemAtIndex:position:` | In code | 0.17 |
| `.defaultScrollAnchor(.bottom)` | `follow="end"` (`<virtual>` since 0.23) | `<scroll follow="end"><label>Hello</label></scroll>` | 0.14 |
| `ContentUnavailableView` | `<empty-state>` | `<empty-state icon="search" title="No results" text="Try another word"/>` | 0.13 |

## Controls

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `Text`, several lines | `<label>` is one line, `<text>` wraps; `-tr-max-lines` for `.lineLimit` | `<text style="-tr-max-lines: 2">A long description</text>` | 0.14 |
| `Text` with Markdown or an `AttributedString` | `<b>`, `<i>`, `<code>`, `<a>` in a label; `<rich-text>` for a string from the app | `<text>Run <code>make</code>, then <a action="open:" href="482">see #482</a>.</text>` | |
| `Label`, `Image(systemName:)` | `icon=` on a label or a button | `<button icon="attach" a11y-label="Attach" action="attach:"/>` | 0.13 |
| `Image`, with an image from the model | `<image name=>` or `src=`; `bind=` for an `NSImage` | `<image bind="photo" a11y-label="Photo" style="width: 64px; height: 64px"/>` | |
| `Button`, `role:`, `.buttonStyle` | `kind="primary"`, `"flat"`, `"destructive"`; `confirm=` asks first | `<button kind="destructive" confirm="Delete 3 messages?" action="delete:">Delete</button>` | 0.13 |
| `.keyboardShortcut(.defaultAction)`, `.cancelAction` | `kind="primary"` in `<form-actions>` or a `<dialog>`: Return and Escape | `<form-actions><button action="cancel:">Cancel</button><button kind="primary" action="save:">Save</button></form-actions>` | 0.13 |
| `.keyboardShortcut("s")` | `key="s"`, with Command; `key="shift+s"`, `key="f5"` | `<button key="s" action="save:">Save</button>` | 0.18 |
| `ControlGroup` | `<action-bar>`: what doesn't fit goes in a menu | `<action-bar><button kind="primary" action="reply:">Reply</button><button action="archive:">Archive</button></action-bar>` | 0.14 |
| `Menu` | `<button kind="menu">` | `<button kind="menu" title="More"><item action="rename:">Rename</item><separator/><item action="remove:">Remove</item></button>` | 0.13 |
| `@FocusState`, `.focused` | `bind-focus="PATH"`, whose value is an id; `:focus` and `:focus-within` for styles | `<column bind-focus="focused"><field id="name" no-outlet="yes"/><field id="email" no-outlet="yes"/></column>` | 0.18 |
| `.help` | `tooltip=`, `bind-tooltip=` | `<button action="send:" tooltip="Send it now">Send</button>` | 0.18 |
| `.contextMenu` | `menu="ID"`, naming a `<menu>`. From code, since 0.22: `+[TRContextMenu openMenu:fromView:]` or `+openMenu:atPoint:inView:` | `<column><menu id="rowMenu"><item action="remove:">Remove</item></menu><row menu="rowMenu" arg="a"><label>One</label></row></column>` | 0.18 |
| `.draggable`, `.dropDestination` | `draggable=` names a kind; `drop-action=` takes it. In one window | `<row><row draggable="card" arg="c1"><label>One</label></row><column drop-action="dropped:" drop-types="card" arg="bin"><label>Bin</label></column></row>` | 0.20 |
| `.onMove` | `reorder-action=`, on `<virtual>`, `<outline>` and (0.23) `<table>` too; Option and an arrow from the keyboard | `<each items="cards" key="id" reorder-action="moved:"><row><label bind="title"/></row></each>` | 0.20 |
| `.textSelection(.enabled)` | `text-selection="yes"` on the box round the text: one selection through all its labels. GNUstep only so far; not in `<rich-text>` or a `<virtual>` yet | `<column text-selection="yes"><label>One</label><label>Two</label></column>` | 0.24 |
| `DragGesture` | `drag-action=`: began, changed, ended, cancelled | `<button drag-action="dragged:" arg="a1">Agent</button>` | 0.20 |
| `Stepper` | `<stepper>`, beside what shows the number | `<row style="align-items: center"><label bind="count"/><stepper min="0" max="10" bind-value="count" a11y-label="Count"/></row>` | 0.20 |
| `AsyncImage` | `<image src="https://...">` or `bind-src=`, with `placeholder=`, `:state(loading)`, `:state(failed)`; the app allows https with `loadsRemoteImages` | `<column><image bind-src="photo" a11y-label="Photo" placeholder="none.png" style="width: 40px; height: 40px"/></column>` | 0.20 |
| `.onTapGesture`, `.onLongPressGesture` | `action=`, `long-press-action=` on a box, a label or an image; from the keyboard too | `<row action="open:" long-press-action="rename:" long-press-title="Rename"><label>Ada</label></row>` | 0.21 |
| `.swipeActions` | `<swipe-actions>` in a row; in its context menu too. No full swipe | `<row><label>Ada</label><swipe-actions><button action="remove:">Delete</button></swipe-actions></row>` | 0.21 |
| `.contentTransition(.numericText())` | `-tr-content-transition: numeric` on a `<label>` | `<label style="-tr-content-transition: numeric 250ms">41</label>` | 0.21 |
| `.spring(duration:bounce:)` | `-tr-spring(0.3)` as the curve; the time is when it's over, where SwiftUI's goes on | `<column><style>.k { transition: transform 500ms -tr-spring(0.3); } .k:hover { transform: scale(1.1); }</style><box class="k" style="width: 40px; height: 40px"/></column>` | 0.21 |
| `.scaleEffect`, `.rotationEffect` | `transform: scale() rotate()`, `transform-origin`; clicks go by where the view is | `<column><box style="width: 40px; height: 40px; transform: rotate(5deg) scale(1.1)"/></column>` | 0.21 |
| `LinearGradient` | `background: linear-gradient(...)` | `<column><box style="height: 40px; background: linear-gradient(to right, #3050c0, transparent)"/></column>` | 0.20 |
| `.background(.regularMaterial)` | `background: -tr-material(name)`; the theme's pack says how it looks | `<column style="background: -tr-material(sidebar)"><label>Places</label></column>` | 0.20 |
| `DatePicker` | `<date-picker>`; `show="time"` or `"date-time"` | `<date-picker show="date-time" min="2026-01-01" bind-value="starts" a11y-label="Starts"/>` | 0.20 |
| `.datePickerStyle(.graphical)` | `calendar="inline"`, or `calendar="popover"` to open it from the field (GNUstep; the plain field on macOS for now) | `<date-picker calendar="inline" bind-value="starts" a11y-label="Starts"/>` | 0.23 |
| `ColorPicker` | `<color-well>` | `<color-well bind-value="tint" a11y-label="Tint"/>` | 0.20 |
| `Toggle` | `<checkbox>`, `<switch>` in a `<switch-row>`, `<button checked=>` | `<switch-row title="Notify me" bind-value="notifies"><switch/></switch-row>` | 0.13 |
| `Picker` | `<popup>`, `<segmented>`, `<radio>` | `<popup a11y-label="Colour" bind-value="draft.colour"><item value="r">Red</item><item value="g">Green</item></popup>` | 0.15 |
| `TextField`, `SecureField`, `.searchable` | `<field>`, `secure="yes"`, `kind="search"` | `<field secure="yes" placeholder="Password"/>` | |
| `TextEditor` | `<textarea>`; it grows with its text; `rich="yes"` for formatting | `<scroll style="max-height: 120px"><textarea rows="2" bind-value="draft.body" placeholder="Message"/></scroll>` | 0.13 |
| Renaming in place | `editable="in-place"` | `<label kind="title" editable="in-place" action="renamed:">Parser</label>` | 0.13 |
| Token fields | `<tokens>` | `<tokens bind-value="draft.to" placeholder="To"/>` | 0.13 |
| `Slider`, `ProgressView` | `<slider>`, `<progress>`; `spinner="yes"` | `<progress max="100" bind="job.percent" a11y-label="Progress"/>` | |
| `Form`, `LabeledContent` | `<page>`, `<group>`, `<entry-row>`, with help and errors | `<group heading="Account"><entry-row label="Email" help="We never share it"><field bind-value="email"/></entry-row></group>` | 0.13 |
| `GroupBox`, `DisclosureGroup` | `<card>`, `<disclosure>`; `isExpanded:` is `bind-expanded=` (0.23) | `<disclosure title="Advanced"><checkbox title="Verbose"/></disclosure>` | 0.13 |
| `.badge` | `<badge>`, `<tag>`, `badge=` on a `<nav-item>` | `<row><label>Inbox</label><badge count="3"/><tag kind="warning">Late</tag></row>` | 0.13 |

## Windows and presentation

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `.navigationTitle`, `.toolbar` | `<window-header>` | `<column><window-header title="Inbox"><button kind="primary" action="compose:">New</button></window-header><label>Mail</label></column>` | 0.13 |
| `.windowResizability(.contentSize)` | `size-window="height"` on the root: the height only, the width stays the person's | `<column size-window="height"><label>Name</label><field no-outlet="yes" placeholder="Name"/></column>` | 0.22 |
| `.alert`, `.confirmationDialog`, `.sheet` | `<dialog>`, shown with `-beginForWindow:completion:` | `<column><dialog title="Send back?" text="Say what to change."><textarea placeholder="Note"/><button kind="secondary">Cancel</button><button kind="primary" action="sendBack:">Send back</button></dialog></column>` | 0.13 |
| `.popover`, `attachmentAnchor: .rect` | `<popover anchor=>`, shown with `-show`; `anchorRect` in code (0.23) for a part of the anchor; `hover-popover=`; `keyboard="yes"` (0.20) to type in it | `<column><field id="to" no-outlet="yes" placeholder="To"/><popover anchor="to"><label>Suggestion</label></popover></column>` | 0.13 |
| `.quickLookPreview` | `<preview>` | `<column><preview hint="Space close"><label>Card</label></preview></column>` | 0.13 |
| `TabView`, a fixed few | `<view-switcher>` with an `<if>` or `bind-hidden=` for each part | `<view-switcher a11y-label="View" bind-value="view"><view-item title="Board" value="board"/><view-item title="List" value="list"/></view-switcher>` | 0.15 |
| `TabView`, tabs that open and close | `TRTabView` | In code | 0.14 |
| A passing message | `<toast>` | `<column><toast text="Saved" timeout="4"/></column>` | 0.13 |
| `Canvas` you pan and zoom | `<canvas>`: views at places in a world | `<canvas min-zoom="0.2" max-zoom="3"><card data-key="a" style="left: 40px; top: 20px; width: 160px"><label>One</label></card></canvas>` | 0.14 |
| `MagnifyGesture`, horizontal pan | `zoom-action=`, `pan-action=` | `<row zoom-action="zoomed:" pan-action="panned:"><label data-key="a">One</label></row>` | 0.13 |

## Looks and motion

| SwiftUI | Trellis | Example | Since |
|---|---|---|---|
| `.background`, `.border`, `.cornerRadius`, `.shadow` | The CSS of the same names, on a box | `<box style="background-color: var(--tr-surface); border: 1px solid var(--tr-border); border-radius: var(--tr-radius); box-shadow: 0 1px 3px rgba(0,0,0,0.2); padding: 8px"><label>Card</label></box>` | |
| `.font(.title)`, `.foregroundStyle(.secondary)` | `kind=` on a label; tokens | `<column><label kind="title">Parser</label><label style="color: var(--tr-muted)">Idle</label></column>` | 0.13 |
| `@Environment(\.colorScheme)` | Nothing to write: tokens and system colours follow | `<label style="color: var(--tr-text)">Text</label>` | |
| `.onHover`, a pressed look | `:hover`, `:active` | `<row class="r"><label>One</label><style>.r:hover { background-color: var(--tr-highlight); }</style></row>` | 0.14 |
| `.animation(_:value:)` | `transition` | `<box class="c"><style>.c { background-color: var(--tr-surface); transition: background-color var(--tr-motion-fast) var(--tr-motion-curve); }</style></box>` | 0.16 |
| `withAnimation { }` | `-animate:changes:completion:` | In code | 0.16 |
| `.transition(.opacity)` | `@starting-style` for what comes; `view-transition-name: auto` for what goes too | `<column><if test="open"><label class="t">Saved</label></if><style>.t { transition: opacity 200ms; } @starting-style { .t { opacity: 0; } }</style></column>` | 0.16 |
| `.matchedGeometryEffect` | The same `view-transition-name` on both, in `-animate:changes:completion:` | `<column><if test="open"><card style="view-transition-name: card"><label>All of it</label></card></if><else><row style="view-transition-name: card"><label>Short</label></row></else></column>` | 0.16 |
| `PhaseAnimator`, `KeyframeAnimator` | `@keyframes` with `animation` | `<label class="run">Running<style>.run { animation: breathe 2s ease-in-out infinite; } @keyframes breathe { 50% { opacity: 0.4; } }</style></label>` | 0.16 |
| Rows that move when others come or go | `-tr-layout-transition` | `<column style="-tr-layout-transition: 200ms"><label>One</label><label>Two</label></column>` | |
| `accessibilityReduceMotion` | Nothing to write: motion stops by itself | | |
| `.accessibilityLabel` | `a11y-label=`, `label-for=` | `<button icon="close" a11y-label="Close" action="close:"/>` | |

## Components

A SwiftUI `View` of your own, with parameters, `@State` and a
`@ViewBuilder`, is a `<component>` with `<prop>`, `<state>` and `<slot>`:

```xml
<components>
  <component name="x-section">
    <prop name="title" type="string"/>
    <state name="open" type="boolean" default="yes"/>
    <column>
      <switch-row title="{title}" bind-value="open"><switch/></switch-row>
      <box bind-hidden="!open"><slot/></box>
    </column>
  </component>
</components>
```

Used as `<x-section title="Filters"><label>Late only</label></x-section>`, once
the library is registered with
`-[TRElementRegistry registerComponentsFromFile:error:]` and the registry is in
`TRLoadOptions`.

| SwiftUI | Trellis |
|---|---|
| `ViewModifier`, `ButtonStyle` | A class in the stylesheet; for every app under a theme, the theme's role pack ([design-roles.md](design-roles.md)) |
| `NSViewRepresentable` | `<view type="MyView">`, or an element of your own (`-registerElement:props:factory:`) |
| `sizeThatFits(_:)` | `-trellisSizeForWidth:` ([agents.md](agents.md), section 6) |
| `#Preview` | `trellis-render` for pictures at each width, TrellisPreview, and hot reload |

## Gaps

What SwiftUI has and Trellis doesn't. Each says what to do meanwhile. If a
screen needs one of these, tell gnustep-cssbox rather than work around it in
several apps.

**Input**

| SwiftUI | Meanwhile |
|---|---|
| **Drags to another window or app** (`Transferable`) | AppKit's dragging in a view of your own |
| **`MultiDatePicker`, a range of dates** | Two `<date-picker>`s, the second with the first's date as its `minDate` |

**Structure**

| SwiftUI | Meanwhile |
|---|---|
| **`.refreshable`** | A button |
| **Arithmetic and calls in bindings** (`a + b > 3`, `name.isEmpty`) | A property of the model. Comparisons with `and`, `or` and `not` work |

**Drawing and motion**

| SwiftUI | Meanwhile |
|---|---|
| **`Shape`, `Path`, `Canvas` to draw in, Swift Charts** | A view of your own with `-drawRect:`, sized by `-trellisSizeForWidth:` |
| **`RadialGradient`, `AngularGradient`, `.blur`, `.mask`** | An image, or a view of your own. A material (`-tr-material()`) blurs nothing |

**On GNUstep only**

| SwiftUI | Meanwhile |
|---|---|
| **VoiceOver and the like** | Labels and roles are kept, but gnustep-gui passes nothing on to a screen reader. Write them all the same: on macOS they work |
| **Colour emoji, joined Arabic** | They don't draw: see [known-issues.md](known-issues.md) |
