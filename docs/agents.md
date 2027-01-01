# Writing Trellis UI: a guide for coding agents

Trellis lays out GNUstep and Cocoa views with CSS Flexbox and Grid. If you
know CSS, you already know most of Trellis. This page covers what is
different, the files you write, and the loop you use to check your work.
The supported API, which stays stable within a version, is listed in
[api.md](api.md). If you know SwiftUI better, start from
[swiftui-parity.md](swiftui-parity.md): each SwiftUI name with its Trellis
markup, and what Trellis doesn't have.

## 1. The loop

Always render and lint what you write. Don't trust your mental model of the
layout. Check `--appearance dark` as well as light.

```sh
. scripts/env.sh
scripts/run-headless.sh obj/trellis-render Screen.trellis --widths 340,520,800 \
    --theme Adwaita --png /tmp/screen.png --json /tmp/screen.json --lint
obj/trellis-lint Screen.trellis --owner ScreenController.h
```

1. **Look at the PNGs.** There's one per width (`/tmp/screen-340.png` and so
   on). Add `--outlines` to see box edges.
2. **Read `/tmp/screen-<w>.json`.** It holds every view's frame,
   intrinsic size, text and matched container conditions.
3. **Fix every lint error.** Rules:
   - `clipped-text`: the text doesn't fit; give it room or let it wrap.
   - `undersized`: a control is smaller than its intrinsic size.
   - `stretched`: a fixed-height control was stretched; see §4.
   - `overlap`: siblings overlap.
   - `overflow`: a child sticks out of its box.
   - `offscreen`: a view is outside the viewport.
   - `outlet` / `action`: an id or action= doesn't match the owner class.
   - `unitless`: a length has no `px`.
   - `narrow-field`: an editable field is under 40px wide. Fields have no
     useful intrinsic width: give them a `width`, `min-width` or `flex`.
   - `leaf-box-style`: a background or border on a label or control,
     which draws nothing. Only boxes draw them: wrap it in a `<row>`.
     (A `<button>` draws its own `background` and `border-radius`.)
   - `items`: `items="A|B"` is one item. Separate items with commas.
   - `physical-align`: `text-align: left` or `right` stays put in
     right-to-left text (`dir="rtl"`). Use `start` or `end`, which follow
     the direction (in left-to-right text they look the same).
   - `element`: an element Trellis doesn't have (the screen won't load).
4. **Check at least three widths:** narrow (about 340), medium (about 520)
   and wide (800 or more).

Never run GUI programs outside `scripts/run-headless.sh`. It gives each
run a private display and a throwaway `GNUSTEP_HOME`, so you can't damage
the user's settings. trellis-render refuses to run without it.

## 2. A .trellis file

```html
<!-- owner: InboxController -->
<column id="inbox" class="page">
  <row class="toolbar">
    <field id="search" placeholder="Search"/>
    <button action="compose:">New</button>
  </row>
  <scroll>
    <label id="empty" class="muted">No messages</label>
  </scroll>
</column>

<style>
  .page    { container-type: inline-size; padding: 12px; gap: 8px; }
  .toolbar { gap: 8px; }
  #search  { flex: 1; min-width: 120px; }
  .muted   { color: #77767b; }
  @container (max-width: 400px) { .toolbar { flex-wrap: wrap; } }
</style>
```

- **Structure:** one root element (`column`, `row` or `box`) and one
  `<style>` block. Add `<!-- owner: ClassName -->` so lint knows the owner
  class.
- **Elements:** `column`, `row`, `box`, `scroll`, `label`, `text` (a
  wrapping label), `field`, `button`, `checkbox`, `radio`, `popup` (with
  `<item>` children or `items="A, B"`), `image`, `slider`, `progress`,
  `stepper`, `color-well` and `date-picker` (since 0.20: `<stepper min="0" max="10" step="0.5"/>`),
  `separator`, `spacer`, `segmented` (since 0.5), `split` (resizable
  panes, since 0.5), `virtual`, `canvas` (children placed by hand at
  `left`/`top` under a pan/zoom camera, since 0.14), `switch` (on/off, `state="yes"`, since 0.13;
  in a `switch-row` for a setting),
  and `view type="MyNSViewSubclass"` (since 0.13.1, `keep="yes"` with an `id=` keeps the live instance across `replaceBox`: a running terminal, a video).
- **Text:** put a label's or button's text in its content:
  `<button>Save</button>`.
- **Outlets:** `id="search"` sets the owner's `search` property. Every id
  must have a matching object property or ivar (`search` or `_search`),
  unless you write `no-outlet="yes"`, which means the id is never
  assigned. An id whose `-set<Id>:` is some other method, or whose
  property is a scalar, is an `outlet` load error that names the method:
  rename the id rather than let the loader hand that method a view.
- **Actions:** `action="compose:"` sends `compose:` to the owner, which
  must implement it.
- **Shortcuts: `key=` on a `<button>`** (since 0.18):
  `<button key="s" action="save:">Save</button>`.
  - A character, or `backspace`, `delete`, `up`, `down`, `left`, `right`,
    `home`, `end`, `page-up` or `page-down`, goes with Command: the key the
    user's settings make Command, which is often Ctrl on GNUstep.
    `return`, `escape` and `f1` to `f12` work alone;
    `command+return` asks for both. `shift+s` and `alt+s` add those keys.
  - It works from anywhere in the window, in a `<window-header>` and in an
    `<action-bar>` (under More too). A hidden or disabled button doesn't act.
  - A button gets its key before a text field does, so leave c, v, x, a and
    z to editing. Lint has `key`: an unknown key, one used twice, one with
    no `action=`, one of those five.
  - On GNUstep, a key no view takes is tried again as if Command were down
    (gnustep-gui's window does it, for any button). So with nothing being
    edited, a plain `s` presses `key="s"`, and Delete `key="delete"`. Any
    letter key is a risk there on a button that deletes or sends: it should
    ask first, or have no key.
  - Nothing on the button shows its key. It goes before the main menu's
    item with the same key.
- **Tooltips:** `tooltip="Send it now"` on any element, or
  `bind-tooltip="path"` for the model's text (since 0.18; nil or "" for
  none). In code `view.tr_toolTip`; don't use `-setToolTip:` on a view
  Trellis lays out: under gnustep-gui it covers only the size the view had
  then. Don't put anything there that's needed: nobody can read it from the
  keyboard, and a button with only an icon still wants its `a11y-label=`.
- **Pressing what isn't a control** (since 0.21): `action=` on a `<row>`,
  `<column>`, `<box>`, `<label>`, `<text>` or `<image>`.

  ```xml
  <each items="messages" key="id">
    <row action="open:" long-press-action="rename:" long-press-title="Rename">
      <label bind="subject"/>
      <swipe-actions><button action="remove:">Delete</button></swipe-actions>
    </row>
  </each>
  ```

  - **Use a `<button>` where one will do,** and a `<table>` for rows that are
    picked. This is for a card, a thumbnail, a row that opens.
  - **Keys:** it's a Tab stop with a focus ring; Space, Return and Enter send
    the action. It's a button to assistive apps, named by its text or its
    `a11y-label=`. A control inside keeps its own clicks and keys, but a
    screen reader may not reach it: lint warns.
  - **Which one:** `[sender tr_actionArgument]` is the element's `arg=`,
    else its `data-key=`, else its row's key. As with a button, a
    `<virtual>`'s rows send up the responder chain.
  - `:hover` and `:active` style a box. A label or an image has none of its
    own: put one in a box for that.
  - **`<list-row action="show:" open-action="open:">`** (since 0.23): a
    click and Space send `action=`; a double click and Return send
    `open-action=`, once, after the first click's `action=`. So `action=`
    should be something quick that opening can follow: selecting the row.
    (On a `<table-column>`, `open-action=` is the double click only: Return
    sends the table's `action=`.)
  - **`selection="multiple"`** (or `"single"`) on a `<virtual>` or a
    `<row-list>` (since 0.23): Trellis keeps which `<list-row>`s are
    selected and gives them `selected`, so don't set that yourself. The
    clicks and keys are `<table>`'s. `selection-action=` is sent when the
    user changes it, with the list as the sender:

    ```xml
    <virtual id="mail" selection="multiple" selection-action="picked:">
      <template id="row"><list-row title="From" open-action="open:"/></template>
      <template id="day"><label kind="caption">Today</label></template>
    </virtual>
    ```

    `[sender tr_selectedKeys]` has their keys, in order. A `<virtual>`'s are
    its `key=` or its data source's `-virtualBox:keyForItemAtIndex:`; in a
    `<row-list>` they're the `<each>`'s, or a written row's `arg=` or
    `data-key=`. An item whose template has no `<list-row>` is a heading: the
    arrows and a Shift range go over it. Shift- and shortcut-clicks don't
    send a row's `action=`. A row that's gone after a reload is no longer
    selected, and nothing is sent for that.
    Write the row in the list itself: one inside a component is a load error.
    A row that's disabled (`disabled=`, `bind-enabled=`) can't be selected:
    the arrows, a Shift range and Select All pass over it. With a data
    source of your own, answer `-virtualBox:canSelectItemAtIndex:` as well
    as disabling the row: it's asked for rows that aren't built. A row
    that's disabled while it's selected stays selected, and code can still
    select one. It can still be dragged, where the list allows that.
  - **`long-press-action=`** is sent after half a second held still. Nobody
    finds that by looking, so it needs `long-press-title=`, its name in the
    context menu, and Option-Return does it from the keyboard. Only while
    the element itself has the keyboard: in a text field inside it,
    Option-Return is the field's own.
  - **`<swipe-actions>`** in a `<row>`, `<column>` or `<box>` holds
    `<button>`s that show when it's pulled aside, with two fingers or by
    dragging: `edge="trailing"` (the default), `edge="leading"`, or one of
    each. They're in its context menu too, after its own `menu=`, and
    that's how the keyboard gets to them (Menu key, Shift+F10). One is open
    at a time; a click elsewhere, Escape or a button's action closes it.
    Pulling all the way does nothing by itself. A row that's dragged
    (`drag-action=`, `reorder-action=`) opens by scrolling only.
- **Context menus: `<menu>` and `menu=`** (since 0.18):

  ```xml
  <column>
    <menu id="rowMenu">
      <item action="open:">Open</item>
      <separator/>
      <item action="remove:" icon="close">Remove</item>
    </menu>
    <table items="projects" key="id" menu="rowMenu">…</table>
  </column>
  ```

  - `<menu>` goes directly in a `<column>`, `<row>` or `<box>` and takes no
    space. Any element opens it with `menu="rowMenu"`: on a right click (a
    Ctrl-click too on macOS), or with the Menu key or Shift+F10 while the
    keyboard is there. The nearest element with a `menu=` has it.
  - **Which one was clicked:** `[sender tr_actionArgument]` is the item's
    `arg=`; without one, the element's `arg=` or `data-key=`, or else the
    row's key (`<table key=>`, `<each key=>`, a `<virtual>` with item keys).
    `+[TRContextMenu clickedView]` is the view itself. A right click in a
    `<table>` leaves the selection as it was.
  - An `<item>` takes `action=`, `arg=`, `icon=`, `title=`, `enabled="no"`
    and `key=`. The owner's `-validateMenuItem:` turns items off as the
    menu opens; compare actions with `sel_isEqual()`, as GNUstep's
    selectors aren't unique.
  - `key=` only shows a shortcut there. A `<button key=>` or the main
    menu's item is what makes it work.
  - Put the commands somewhere visible as well: nobody can see that a
    context menu is there. Lint has `menu`: no such menu, one nobody opens.
  - From code (since 0.22), for a button of your own or a place that was
    clicked: `[TRContextMenu openMenu: m fromView: button]`, or
    `openMenu:atPoint:inView:`. It opens below, or above when there's no
    room, whole on the screen, and takes the arrow keys, Return and Escape.
    `m` is any NSMenu; `+menuWithIdentifier:forView:owner:argument:` makes
    one from a `<menu>` in the markup.
- **A window as tall as its content** (since 0.22): `size-window="height"`
  on the document's root element, whose box is the window's contentView. A
  row that appears, or text that wraps, resizes the window; the top edge
  stays where it was.
  - The width stays the person's. A height they drag to goes back to the
    content's when they let go. (GNUstep isn't told of a drag the window
    manager does: there it's when the size has stood still for 0.4 s.)
  - The window's `minSize` and `maxSize` hold, and it's never taller than
    the screen. It's left alone while zoomed or full screen.
  - A long list needs a height of its own, in a `<scroll>` with
    `max-height`: else the window grows with it.
  - From code: `root.sizesWindowHeight = YES`. A `<dialog>` and a
    `<popover>` follow their content already.
- **Pictures from an address or the model** (since 0.20):
  `<image bind-src="person.photo" placeholder="person.png" a11y-label="Photo"/>`, or
  `src="https://..."`. The value is an address, a path (beside the document
  if relative) or an NSURL; nil shows the placeholder. It's fetched and
  decoded off the main thread, and dropped if the view goes or asks for
  another.
  - **Allow it:** https needs `options.loadsRemoteImages = YES`. Otherwise,
    and when nothing usable comes, the placeholder stays and
    `:state(failed)` matches; meanwhile `:state(loading)` does. A failed one
    is tried again when it's next asked for. Fetching tells the server the
    picture is being looked at, so don't allow it for documents you didn't
    write.
  - **Give it a width and a height,** or the layout moves as it arrives.
  - **Limits:** PNG, JPEG or GIF from an address (any kind from a file), 20
    MB, 50 million pixels. No cookies or passwords are sent, and a redirect
    must be to https too. The pictures used last are kept in memory, up to
    32 MB of pixels, and nothing on disk.
  - **On GNUstep, use gnustep-base 1.32 or later for addresses.** Before it, a
    request made just as another is cancelled now and then never starts, and
    its picture stays `:state(loading)` until it's asked for again.
  - A plain `src="logo.png"` is as before: there when the document is.
- **Gradients** (since 0.20): `background: linear-gradient(to right,
  var(--brand), transparent)`, on a box, a role or a `<scroll>`. An angle
  (`90deg`, `0.25turn`), `to` a side or a corner, or nothing for downwards;
  stops at a percentage or in px, two places for a band. `background-color`
  shows under it, so give one for text to read on. It doesn't move in a
  `transition`: change the opacity of a box over it. Not here: radial and
  conic ones, layers, a place between two colours.
- **Materials** (since 0.20): `background: -tr-material(sidebar)` for a
  surface that should look as the theme's do: `window`, `content`,
  `sidebar`, `inspector`, `header`, `card` or `popover`. The pack says how
  in `<kind element="material" name="sidebar">`: `background`,
  `background-color`, or `-tr-theme-style` for the theme to draw it. Nothing
  behind is blurred. A control takes only its colour.
- **A small form in a pop-over** (since 0.20): `<popover anchor="rename"
  keyboard="yes">` around a field and a button, shown with `-show` from the
  anchor's action. The keyboard goes to its first text field, or with none
  its first control. Tab stays inside,
  and Escape or a click elsewhere closes it; then it's back where it was.
  What was typed is kept, not undone, so write it to the model from a
  "Save" button if Escape should drop it. Close it yourself (`-close`) after
  that button. Its controls have the actions: `action=` on the pop-over is
  an error, and so is a `hover-popover=` that takes the keyboard.
- **Suggestions at the word being typed** (since 0.23): a `<popover>` whose
  `anchorView` is the text view and whose `anchorRect` is a rectangle in it.
  Set the rectangle again as the word changes, from `-textDidChange:`:

  ```objc
  /* the pop-over: <popover id="complete" anchor="editor" items="matches" template="match"
                            action="insertMatch:" style="width: 220px"/> */
  - (void)textDidChange:(NSNotification *)n
  {
    NSTextView *tv = [n object];
    NSRange word = [tv rangeForUserCompletion];
    if (word.location == NSNotFound || word.length == 0) { [self.complete close]; return; }
    NSLayoutManager *lm = [tv layoutManager];
    NSRange g = [lm glyphRangeForCharacterRange: word actualCharacterRange: NULL];
    NSRect r = [lm boundingRectForGlyphRange: g inTextContainer: [tv textContainer]];
    self.complete.anchorView = tv;
    self.complete.anchorRect = NSOffsetRect(r, [tv textContainerOrigin].x, [tv textContainerOrigin].y);
    [self.complete show];
  }
  - (BOOL)textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd { return [self.complete trellisHandleCommand: cmd]; }
  ```

  The text view keeps the keyboard. Where the screen has no room the list
  goes to the word's other side, or further left. It closes when the word
  is scrolled out of sight and when the text view ends editing. With a
  rectangle and no `width`, it's 240 wide.
- **Dates: `<date-picker>`** (since 0.20): `show="date"` (the default),
  `"time"` or `"date-time"`; `min=` and `max=` as `2026-08-06` or
  `2026-08-06 09:30`, local time. The order and the 12 or 24 hours are the
  locale's. A model's `nil` shows now, and is written only by a change. In
  code the view is `TRDatePicking`: don't rely on its class. A screen reader
  hears the parts' names from the `Trellis` strings table, English for now. No ranges.
- **A month to pick from: `calendar=` on `<date-picker>`** (since 0.23).
  `calendar="popover"` puts a button at the field's end that opens the
  month under it, as Alt+Down does; `calendar="inline"` shows the month in
  the page, with the time under it for `show="date-time"`.

  ```xml
  <date-picker calendar="popover" min="2026-08-06" bind-value="due" a11y-label="Due"/>
  ```

  The arrows move by a day or a week, Page Up and Page Down by a month,
  Home and End to the week's ends; Return, Space or a click picks. Only a
  pick writes and sends the `action=`, once, with the time of day kept;
  Escape closes the pop-over and changes nothing. A pick is also sent when
  it's the day shown already: a model's `nil` shows today. Days outside
  `min=` and `max=` can't be picked. The week begins on the system
  locale's day. The days look like the field's parts (`part` and
  `part-active` in a pack). On macOS it's the plain field for now.
- **Dragging** (since 0.20), within one window. Three attributes, for
  three jobs:

  ```xml
  <button drag-action="agentDragged:" arg="a1">Agent one</button>

  <row draggable="card" arg="c1"><label>Fix the roof</label></row>
  <column drop-action="cardDropped:" drop-types="card" arg="done">…</column>

  <each items="cards" key="id" reorder-action="cardMoved:">
    <row><label bind="title"/></row>
  </each>
  ```

  ```objc
  - (void)cardMoved:(TRDrag *)d
  {
    /* d.key goes before d.beforeKey; nil is the end. */
  }
  ```

  - **`drag-action=`** (a `<row>`, `<column>`, `<box>` or `<button>`) only
    tells you: `phase` is began, changed, ended or cancelled, with
    `locationInWindow` and `modifierFlags`. You show what you like.
  - **`draggable="card"`** names the kind of thing it is, in one word. A
    picture of it follows the pointer, and lists scroll at their edges. A
    `drop-action=` hears of a drop: `key` is what was dragged, `dropKey`
    what it was dropped on. Without `drop-types=` it takes every kind.
  - **`reorder-action=`** (an `<each>`, `<virtual>`, `<outline>` or, since
    0.23, `<table>` with `key=`) lets a person move its rows. It's sent once, at the end, and
    not for a row put back where it was. **Trellis moves nothing: change
    your array.** In an `<outline>`, `parentKey` is the row it goes in, nil
    at the top level. The rows need a box at their root (a `<table>` has
    its own). A `<table>` that sorts can't have it: that's a load error.
  - **`key`** is the element's `arg=`, else its `data-key=`, else its row's
    key. `reorder-action=` always has the row's key.
  - A drag starts 4 points from the press. Less is a click, and a drag
    sends none. One that began always ends once: Escape cancels it, and so
    does its element being replaced, taken out of its list or its document
    swapped. (Only if the owner itself is gone is nothing sent.)
  - **Styles:** `:state(dragging)` on what's dragged with `draggable=` or
    `reorder-action=`, `:state(drop-target)` on what would take it.
  - **From the keyboard:** rows that can be moved take the keyboard, and
    Option (Alt) with an arrow moves the one that has it. Give them a
    `:focus` style. Drops have no keys: offer the same thing in a menu too.
  - Not here: drags to or from another window or app, several rows at
    once (in a `<table selection="multiple">` the one pressed, or the one
    with the keyboard, moves).
- **Selecting text** (since 0.24) through several labels, as on a web page:

  ```xml
  <scroll><column text-selection="yes">
    <label text-selection="no">Ann, 10:42</label>
    <text>A drag can begin here</text>
    <text>and end here.</text>
  </column></scroll>
  ```

  - **What a person can do:** drag, also past the edge of a `<scroll>`;
    double-click a word, triple-click a label, click with Shift to move the
    end; Select All and Copy, while the box has the keyboard. A press on
    its text gives it that; Tab doesn't stop at it.
  - **What's in it:** the `<label>`s and `<text>`s, in document order. Not
    buttons and fields, nor what's hidden or has `text-selection="no"`.
    Not `<rich-text>` or a `<virtual>`'s rows yet.
  - **Copy** writes plain text: a space between labels side by side, a new
    line between others. With `copy-action="copyLog:"` it writes nothing
    and sends that, and you write what you like:

    ```objc
    - (void)copyLog:(NSView *)box
    {
      NSString *words = box.tr_textSelection.string;   /* TRTextSelection.h */
    }
    ```

  - **A link in it** is followed when the button is let go. Moved 4 points
    first, it selects instead. Elsewhere a link opens on the press.
  - **A row with `action=`, `drag-action=` or `draggable=`** keeps its
    presses: a selection can go through its text, not begin there.
  - **Colours:** the theme's, or `--tr-selected-text` and
    `--tr-selected-text-background`, set on the box or round it. Trellis
    doesn't check their contrast.
  - A window has one. It ends when a label it begins or ends in is taken
    away. **On macOS the attributes load and do nothing yet.**
- **Flat buttons:** `<button bordered="no">` draws the title only (chips
  on a coloured bar); `color:` colours a button's title. Setting the
  title later in code drops the colour: set `attributedTitle` instead.
- **Segmented controls (since 0.5):** `<segmented action="viewChanged:"
  selected="Tiles"><item>Tiles</item><item>Table</item></segmented>` (or
  `items="Tiles, Table"`). `tracking="one"` (default: a switch),
  `"any"` (toggles; mark several with `<item selected="yes">`) or
  `"momentary"` (buttons, which hold no selection, so `selected` is an
  error there). Since 0.14 the keyboard works every segmented
  control (`<segmented>`, `<view-switcher>`, `<action-bar>`): it's one
  Tab stop; Left and Right move a mark between enabled segments (Home
  and End to the ends), Space, Return and Enter press the marked one
  (as they press a focused button), and other keys (an app's own) go on
  up the responder chain. The focus ring (keyboard focus only)
  goes round the marked segment; a theme reads `trellisFocusedSegment`. Segments share the width equally and the
  control asks for room for its longest label. In code it's a
  `TRSegmentedControl`: `selectedTitles` reads and sets the selection; in
  a sample file, `{"selected": "Table"}` or a list of titles.
- **Action bars (since 0.14):** `<action-bar><button action="reply:"
  arg="m1" kind="primary">Reply</button><button action="archive:"
  arg="m1">Archive</button>…</action-bar>`: a row of commands as one
  joined, momentary segmented control (a `TRActionBar`). Each `<button>`
  is a segment with its own `action=`, `arg=` (the action reads it as
  `[sender tr_actionArgument]`), `enabled=` and `icon=`; `kind="primary"`
  marks one, drawn in the accent. A button with a title shows the title
  (its icon goes to the menu); one with an icon alone shows the icon.
  When the bar is narrower than its commands, the last ones go into a
  final "More" segment, a menu of them, and the primary stays: it never
  wraps, so give it `flex: 1` (or a width) in a row to let it shrink. A
  pack's `<kind element="action-bar" name="default">` styles it, and
  `-tr-theme-style` there hands the look to the theme. It's one Tab stop.
  From code: `setTrellisCommandsEnabled:forAction:` (nil: all of them,
  say when nothing is selected), `setTrellisCommandEnabled:atIndex:`,
  `setTrellisCommandArgument:forAction:` (the message the commands act
  on), and `trellisCommands` lists them (title, action, arg, icon,
  enabled, primary, tone, priority) for an app that mirrors them in a
  toolbar. `tone="info|success|warning|attention|…"` (the state names)
  on a command says what it does, for a theme that colours each command
  (Cromatica); the bar's `more-tone=` is More's; Trellis's own drawing
  ignores them. `priority="1"` keeps a command visible longer than
  those with less (0 by default, negatives allowed; equal ones go from
  the end). Rank every command you want kept, not only the one: with
  `Reply priority="2"`, `Done priority="1"`, `Reply all priority="-1"`
  the narrowest bar is Reply | More, and Reply all is the first to go
  (Done alone at 1 would push an unranked Reply out first; a
  `kind="primary"` command always stays). A bar
  never grows wider than its segments, even under `flex: 1`. A pack's
  `--tr-action-bar-item-padding` (12px a side) and
  `--tr-action-bar-seam` (0; room between two commands for a theme's
  seam) set the segments' widths.
- **Hiding (since 0.5):** `hidden` (or `hidden="yes"`) starts an element
  hidden; in code, `[box setHidden: NO forSubview: view]` shows it again.
  A hidden view is laid out as if `display: none`, but its style is left
  alone, so showing it restores the style's own `display` (no need to
  write `display: flex` back). A plain `-setHidden:` on the view doesn't
  last: the next layout shows or hides views by their style and this
  flag. In a sample file, `"hidden": true` does the same.
- **Disabling (since 0.5.1):** `disabled` on a control greys it out; on a
  container (a row, a column, a split) it disables every control inside,
  like an HTML fieldset, and leaves labels as they are. In code,
  `TRSetEnabled(view, YES)` turns a control or a container back on (a
  plain `-setEnabled:` works for one control). Disabled controls stay in
  the Tab order and Tab skips them, so enabling one needs no relayout. A
  virtual box's items aren't reached: set them up from the data source.
  A `<list-row>` that can be pressed or selected is turned off too (since
  0.23): a click, a double click and Return do nothing on it, and Tab
  passes it. Its labels keep their colour; to show it's off, set a class
  with the same test: `bind-class="off: !ready" bind-enabled="ready"`.
  In a sample file, `"disabled": true` does the same. Lint warns on
  `disabled` on a label, text, image, spacer, separator or progress bar.
- **Right-to-left (since 0.6):** `dir="rtl"` on an element (as in HTML)
  sets `direction: rtl` for it and its content; style rules and inline
  styles can still override it. Rows run right to left, and logical sides
  (`margin-inline-start` ...) swap. Split panes and scroll views keep the
  direction of the element around them. `dir` takes `ltr` or `rtl`; any
  other value is an error. On Cocoa, an app running in a right-to-left
  localization lays out rtl by default. Tab order stays document order,
  which is reading order in either direction. Split panes are not
  reordered: the first pane stays on the left.
- **Hiding what has the keyboard** moves the focus to the next control
  that shows, or to the window. If it's still with the window when the
  view shows again, the view gets it back with its selection (since
  0.14.7).
- **Return and the primary button:** a button with `default="yes"` takes
  Return. In a document that fills its window (the content view, or all
  there is in it) it does so from anywhere in the window, as in AppKit.
  On GNUstep a window that holds more than one document (a list beside a
  form, a sheet over a page) gives Return only to the document with the
  keyboard in it (since 0.14.6; before, the first one took it from all of
  them, and a Return typed elsewhere could send a form). On macOS it is
  still AppKit's choice. A `<dialog>`'s primary takes Return anywhere in
  the dialog.
- **Return in a text area is a new line** (GNUstep since 0.14.6; before,
  a form's primary button took it, except in a `<dialog>`). Control or
  Command with Return presses the primary from there. To send with Return
  from a text area, as a chat does, take `insertNewline:` in its delegate.
- **Keyboard focus:** Tab follows document order, as in a browser:
  Trellis links the controls into the window's key-view loop after every
  layout, so controls hidden by `display: none`, a container query or
  `hidden` drop out and come back by themselves; if the focused control
  is hidden, focus moves to the next one. CSS `order` doesn't change it.
  `tabindex="1"`, `"2"`, ... go first, in that order; `tabindex="-1"`
  leaves a control out. Don't put a positive one in a `<template>`
  (lint warns): every copy shares it. Scrolled content joins the loop. For the first
  responder, use the root box's `firstKeyView`. The loop wraps through
  the root box, so a screen whose controls are all hidden or disabled
  never stalls Tab.
  - **Styles** (since 0.18): `.f:focus` is the element with the keyboard,
    `.group:focus-within` that one and those around it. At the end of a
    selector only. The theme still draws its focus ring.
  - **From the model** (since 0.18): `bind-focus="focused"` on the element
    around a form. The value is the id of the element that has the
    keyboard, a string. Set it and the keyboard goes there; when the person
    moves it, the model is set. nil: nothing in the form has it.

    ```xml
    <column bind-focus="focused">
      <field id="name" no-outlet="yes"/>
      <field id="email" no-outlet="yes"/>
    </column>
    ```

    An id of a container means its first control. One that's hidden,
    disabled or not built yet (an `<if>`) gets the keyboard once it can
    take it, unless the person moves on first. An element with no id, or
    in an `<each>` or `<virtual>` row, sets nil. Not in a `<template>`:
    put it around the list. Controls in a `<window-header>` aren't in it.
- **Accessibility:** every control needs a name a screen reader can read.
  Name a control with a visible label, `<label label-for="theme">Theme</label>`,
  or with `a11y-label="Snooze"` when there's no visible text (a popup that
  shows its value, an icon button, a text view). `role="group"` names a
  container (with `a11y-label`); `role="none"` hides a decorative image.
  trellis-lint warns `unlabeled` for fields (a placeholder counts),
  popups, segmented controls, sliders, progress bars, images and custom
  views without a name, for buttons and checkboxes without a title, and
  for a segmented item with no text. A segmented control's name is the
  group's (`a11y-label="View"`); its items name themselves. It also warns
  when a `label-for` target is hidden but its label isn't: hide them
  together by hiding a box that holds both. On Cocoa these reach
  NSAccessibility; on GNUstep they're recorded but not yet exposed (see
  known-issues.md).
- **Sample content:** put it in `Screen.sample.json`, keyed by id. It's
  used only by trellis-render.

**Rich text in labels.** A `<label>` or `<text>` may contain `<b>` (or
`<strong>`), `<i>` (or `<em>`), `<code>`, `<span>`, `<br/>` and links.
Whitespace collapses as in HTML, and the runs follow the label's
`color`, `font-size` and `text-align`. A `<span>` (or any of these, by
class or `style=`) may set `color`, `font-weight` and `font-style` for
its part of the text; layout properties don't apply to part of a text.
`font-style: italic` on a whole label uses the italic face when the
font has one (nothing otherwise); in runs it slants if there is none.

```xml
<text class="note">Ticket <a action="openTicket:" href="482">#482</a> is <b>blocked</b>;
  run <code>make check</code>.<br/>See <a href="https://example.com/guide">the guide</a>.</text>
```

- `<a action="openTicket:" href="482">` sends `openTicket:` to the owner
  with the label as sender; `[(TRRichLabel *)sender clickedLink]` is the
  href. trellis-lint checks the action like any other.
- `<a href="https://...">` with no action opens the URL (http, https and
  mailto only).
- Links draw in `LinkText`, underlined. On GNUstep the underline and the
  slant of `<i>` (when the font has no italic face) may not draw.
- Links are clicked, not tabbed to: put anything the keyboard must reach
  in a button.
- `<code>` is in the pack's `--tr-mono-font-family` (fallback `monospace`,
  the user's fixed-pitch font) at 0.95 of the text size, on the pack's
  `--tr-code-fill` (fallback: the text colour at 6%, so it shows on a
  window, a surface or a panel alike). Since 0.14.1.
- A block of code is a `<code-block>` (since 0.14.1): its body as
  written, in the mono face on the code fill, with a Copy button. With
  the end tag on a line of its own, that line's indentation is the
  markup's and comes off every line; the code keeps its own (here,
  `make check` is indented by two spaces).
  `lang="sh"` puts a small line at the start of the head; long lines
  scroll sideways, or wrap with `wrap="yes"`. Copy puts the code on the
  general pasteboard; an app with its own copy finds the button by
  `id="tr-code-copy"` and sets its target and action. Change the code
  with `[block tr_setRoleValue: code forProp: @"text"]`, and wrapping
  with `forProp: @"wrap"`.

  ```xml
  <code-block lang="sh">
  make clean
    make check TESTS=retry
  </code-block>
  ```

## 3. CSS that works

- **Properties:** `display` (`flex`, `none`, `block`, `flow-root`, the same as `block` here, and
  `contents`: the element draws no box and its children are laid out as its parent's), `flex-direction`,
  `flex-wrap`, `flex-flow`, `flex`, `flex-grow`, `flex-shrink`,
  `flex-basis`, `justify-content`, `align-items`, `align-self`,
  `align-content` (`justify-*` also take physical `left`/`right`; `justify-content` and `align-content` take a `safe`/`unsafe` prefix; on `align-items`/`align-self` a flex container accepts it and ignores it), `place-*`, `gap`, `row-gap`, `column-gap`, `order`,
  `width`, `height`, `min-*`, `max-*`, `aspect-ratio`, `margin` (with
  `auto`), `padding`, `border` (width only for layout), `position`
  (`relative`, `absolute`, `static`), `top`, `right`, `bottom`, `left`, `inset`,
  `overflow`, `box-sizing`, `direction`.
  `padding` insets a box's children and a `<textarea>`'s text. A
  `<label>` or `<text>` isn't a box: padding makes its frame bigger
  but its text still starts at the edge (lint: `label-padding`). Put
  the label in a `<box>` with the padding, or use `margin`.
- **Logical properties** follow each box's `direction` (horizontal writing
  only): `margin-inline-start`/`-end`, `padding-inline-*`,
  `border-inline-*`, `inset-inline-*`, the `-block-*` forms (top and
  bottom), the shorthands `margin-inline`, `padding-inline`,
  `inset-inline` (and `-block`), and `inline-size`/`block-size` with
  `min-`/`max-`. Prefer them for start/end spacing so rtl works.
- **Grid** (`display: grid`): `grid-template-columns` and
  `grid-template-rows` take `px`, `%`, `fr`, `auto`, `min-content`,
  `max-content`, `minmax()` and `repeat(N | auto-fill | auto-fit, …)`,
  with line names in brackets (`[side-start] 200px [side-end main] 1fr`,
  also inside `repeat()`).
  Also `grid-template-areas`, `grid-auto-rows` and `grid-auto-columns` (one or more sizes),
  `grid-auto-flow: row | column`, `grid-row`, `grid-column` (`2 / 4`,
  `span 2`, `1 / -1`, a line name: `main`, `2 col`, `span col`,
  `-1 col`), `grid-area` (an area name or four lines). A name that
  isn't found falls on the implicit lines after the grid, as in CSS.
  `justify-items`, `justify-self`, `align-items`, `align-self` (each
  with an optional `safe`/`unsafe` prefix: `safe` puts an item that
  overflows its area at the area's start; unsafe is the default),
  `justify-content` and `align-content`. `align-items`/`align-self:
  baseline` lines up the items that start in the same row (an item
  without text uses its bottom edge as its baseline).
  `fit-content(N)` (px or %) caps a track at N.
  `grid-auto-flow` takes `dense`.
  **`subgrid`** (since 0.17) lines up what's in separate groups:

  ```css
  .form  { display: grid; grid-template-columns: auto 1fr; gap: 8px; }
  .group { display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; }
  ```

  Every group's labels share the form's first column, as wide as the widest
  of them; a group may have padding, a border and a `gap` of its own. Also
  for `grid-template-rows` (cards whose titles, texts and buttons line up:
  `grid-row: span 3; grid-template-rows: subgrid`), with line names after
  it, and in one another. The subgrid has to be the grid's own child, or
  one through `display: contents`. It fills its area along that axis
  whatever its size and alignment, and has no implicit tracks there; one
  whose `direction` differs from its grid's keeps columns of its own.
- **Drawing:** `background-color` and `border-color`/`border-radius` on
  boxes; `border-style` (or the style in `border:`) `solid`, `dashed`,
  `dotted` or `double` (since 0.5; `groove`, `ridge`, `inset` and `outset`
  draw solid, and `none` or `hidden` in `border:` means no border);
  per-side borders `border-top`/`-right`/`-bottom`/`-left: 1px solid
  -tr-separator` and their `-color`/`-style` longhands (since 0.5; sides
  that differ draw square corners); `color`, `font-size`, `font-weight` and `text-align` on text
  controls (`font-size` in px, or since 0.14.3 in `%` or `em` of the size the
  text has without it: sizes don't inherit, so not of a box around it); `white-space: nowrap`, and on `<label>` and `<text>`
  `white-space: pre` (spaces and line breaks as written: code, indented
  text), `pre-wrap` (the same, and long lines wrap) and `pre-line` (line
  breaks kept, spaces collapsed). A line break right after the start tag
  and a last line of only spaces before the end tag are the markup's own
  indentation and are dropped.
- **Layout transitions (opt-in):** `-tr-layout-transition: 200ms` on a box
  (optionally `linear` or `ease-in-out`; the default is ease-out) makes its
  subviews, and nested boxes' unless they say `none`, glide to their new
  frames when the layout changes because content or style changed: a
  panel shown or hidden, an expander opened, a class swapped. Window
  resizes never animate, and nothing animates when the user asks for
  reduced motion. Use it on the root of a screen with expanders or
  dismissable banners; keep it at 150-250 ms.
  A `<disclosure>` or foldable `<row-list>` the user opens or closes does
  this by itself (200 ms, since 0.14): what's below it slides instead of
  jumping, with or without the property, unless a box on the way says
  `none`; reduced motion makes it jump.
  When the app rebuilds a box's children (new views), a child with the
  same `data-key="..."` as one it replaced glides from where that one was
  (since 0.13); others just appear.
- **Transitions: `transition`** (since 0.16), as in CSS:

  ```css
  .card { background: Canvas; transition: background-color 150ms, width 200ms ease-out; }
  .card:hover { background: -tr-hover-fill; }
  ```

  - Painted from one value to the next: `background-color` (or
    `background`), `color`, `border-color` and its sides, `outline-color`,
    `opacity`, `border-radius` and its corners. It doesn't matter what
    changed the style: a class, `:hover`, `:state()`, a container query, code.
  - `width`, `height`, their `min-` and `max-`, `margin`, `padding`,
    `border-width`, `gap`, `flex-basis`, `inset` and the like: the box glides
    to its new frame, with what moves beside it. **Unlike a browser,** its
    content is laid out once, at the final size, not at every step.
  - Curves: `ease` (when none is named), `linear`, `ease-in`, `ease-out`,
    `ease-in-out`, `cubic-bezier()`. A second time is the delay. `all` works.
  - **Springs** (since 0.21): `-tr-spring`, or `-tr-spring(0.3)` with a
    bounce from 0 to below 1, wherever a curve goes:
    `transition: transform 500ms -tr-spring(0.3)`. The time is when it's
    over, and most of the way is behind it long before, so give it about
    twice an `ease-out`'s. A painted value (`transform`, `opacity`, a colour)
    sent elsewhere on its way keeps its speed, and takes all of its time
    again; a glide starts again from rest. Colours and opacity can't go past
    their ends, so a bounce shows on `transform` and sizes. 0.2 to 0.4 is
    lively; more is a toy.
  - **Numbers that roll** (since 0.21): `-tr-content-transition: numeric 250ms`
    on a `<label>`. When its text changes at a layout (a binding asks for
    one), the digits that differ roll: up when the number grew, down when
    it shrank. Whole parts are matched from the right, decimals from the
    point; digits, separators and words that stay don't move. For counts,
    totals and clocks, not for text that merely has a digit in it.
    - The value, the size and what a screen reader says are new at once. So
      a label that gets narrower cuts off what's going: give a number that
      changes length a `width`, and `text-align: right`.
    - It just changes under reduced motion, in a wrapped or rich text, when
      it's cut short with "…", and when there isn't a number, or not as
      many as before. One that changes again on its way starts from its
      last value, so keep the time under how often it changes.
  - Turned back halfway (the pointer leaves), it starts from where it is and
    takes only as long as it had come.
  - **`@starting-style`:** where a view starts from when it comes (an `<if>`,
    an `<each>`'s new item, `-addSubview:`) or is shown again, with all
    that's in it:

    ```css
    .toast { opacity: 1; transition: opacity 200ms; }
    @starting-style { .toast { opacity: 0; } }
    ```

    At the top level of a stylesheet or in a `@container`. Unlike a
    browser's: not when a window opens; colours, opacity and radii only
    (its place is there at once); and it counts over the element's own rules
    whatever their selectors. A view that goes is gone at once.
  - Otherwise nothing moves at the first layout, when a view is shown, in a
    `<virtual>`'s row filled for another item (a reload with keys goes over
    for the same item), under reduced motion, and,
    for glides, while the window is resized.
  - Put `color`'s on the element with the text: a label that inherits its
    colour changes at once.
  - With `-tr-layout-transition` in the same place, a glide `transition` asks
    for uses `transition`'s time and curve. `-tr-layout-transition` is for
    layouts that change without a style of their own changing (an item added,
    a text that grew).
  - On GNUstep a box's `opacity` is a veil in the colour behind it, so a fade
    over a picture isn't exact.
  - Lint: `transition` for a property with no values between.
- **`transform`: turned and scaled** (since 0.21): `transform: rotate(-3deg)
  scale(1.05)`, about the middle or `transform-origin`.

  ```css
  .card { transition: transform 150ms ease-out; }
  .card:hover { transform: scale(1.02); }
  @keyframes spin { to { transform: rotate(1turn); } }
  ```

  - Paint only. Nothing beside it moves, and a click lands where the view
    is, not where it's drawn. So keep a turn or a scale of something with
    controls small.
  - It's drawn above all the others in its window, scroll or list row,
    out of its own box too. Lint `transform-covers` says when that covers a
    later sibling. Its shadow stays behind, and the outermost box takes none.
  - `scale(x, y)` with two numbers goes after `rotate()`. No `translate()`
    (use `inset` or a margin), `skew()`, `matrix()` or 3D.
- **One change, animated from code** (since 0.16):

  ```objc
  [box animate: @"250ms ease-out" changes: ^{ model.open = YES; } completion: ^(BOOL finished) { ... }];
  ```

  - It's as if every view in the window said `transition: all 250ms ease-out`
    for that change: colours, opacity, radii and places, with bindings, `<if>`
    and `<each>` included, and what's in a `<scroll>`. Any box in the window
    can be asked. The text is a time, a curve and a delay, or the theme's:
    `@"var(--tr-motion) var(--tr-motion-curve)"`.
  - What was changed before the call is taken up first, without the motion.
    The block's changes are laid out when the call returns.
  - A view's own `transition` goes before it, property by property.
    `transition: none` keeps a view out.
  - `completion` comes later, once: YES when everything is there (in the next
    turn under reduced motion, or with nothing to move), NO when another call
    or a layout that moves something cut it short, or nobody can see it.
  - A call inside the block is part of the outer one, with its time.
  - **Views that come and go: `view-transition-name`.** Without one, a view an
    `<if>` or `<each>` brings is just there, and one it takes away just goes.

    ```css
    .row { view-transition-name: auto; }          /* fades in and out */
    .card, .detail { view-transition-name: card; }  /* one grows into the other */
    ```

    `auto` goes by the view itself. With a name, a new view that has the name
    of one that went grows out of its place. A name on two views at once
    counts for neither (lint: `transition-name`, for a name in an `<each>` or
    `<template>`). A view's `@starting-style` goes before its fading in. What's
    inside a named view that takes part moves with it. The pictures are only
    drawn over the real views, which have the mouse and the keyboard all along;
    resizing the window ends them. Outside this call the name does nothing.
  - Prefer `transition` in the stylesheet for what always moves, a hover or a
    selection. This is for a change that should move only sometimes.
- **Animations: `@keyframes`** (since 0.16), as in CSS:

  ```css
  @keyframes breathe { 50% { opacity: 0.4; } }
  .running { animation: breathe 2s ease-in-out infinite; }
  ```

  - `animation:` takes a name, time, curve, delay, count (`infinite`),
    direction, fill mode and `paused`, in a list for several; or say each by
    its longhand. Frames are `from`, `to` and percentages; a property without
    a first or last frame goes from or to the style's own value. A frame's
    `animation-timing-function` is its way to the next one.
  - Colours, `opacity` and radii, as for `transition`. Lint: `animation`
    for a layout property in a frame, or a name with no `@keyframes` in the
    document.
  - It runs from when its view is on screen, a window's first showing
    included (unlike `@starting-style`), and starts over when the view was
    hidden. A `<virtual>`'s row used for another item goes on with its own.
  - It costs a repaint of its view 60 times a second, and nothing when the
    view is hidden or its window isn't shown. An infinite animation of 1s or
    more steps at 30 frames a second.
  - Under reduced motion nothing moves: a finite one is over at once
    (`forwards` and `both` show its last frame), an infinite one isn't there.
    Don't let motion be the only sign that something runs.
  - Frames come from the document's own stylesheet: `animation:` set from
    code with `-setStyleDeclarations:` finds none. Set a class.
- **Colours: use system colours,** so the UI follows Light/Dark on macOS
  and the GNUstep theme (Adwaita light or dark, Gumdrop). Use `Canvas` with
  `CanvasText` for a content background and its text,
  `-tr-window-background` for panels, `GrayText` for secondary text,
  `AccentColor` for accented backgrounds (`LinkText` for coloured text: Cocoa's
  accent colour doesn't adapt to Dark; on GNUstep both take the theme's
  selection blue, or a fixed blue when the theme's is grey, as in the
  default theme), `Highlight` with `HighlightText` for selections,
  `ButtonFace`/`ButtonText`, `Field`/`FieldText`, `LinkText`,
  `-tr-separator` for borders and `-tr-error` for errors.
  `Mark` with `MarkText` and `-tr-warning-background` with
  `-tr-warning-text` (a soft peach with dark brown) are highlights that
  stay light in both appearances: always pair them with their own text
  colour.
  - A fixed colour (`#fff`) next to a system one breaks in the other
    appearance: white text on white.
  - trellis-lint warns (`colour-pair`) about a fixed background with text
    that follows the system, or the reverse.
  - `trellis-render --appearance dark --lint` reports `low-contrast` text
    from the resolved colours.
- **Target size:** `trellis-render --lint` (and Preview's inspector) warn
  with `touch-target` when a control is under 24x24 px and its 24 px
  circle reaches another control (WCAG 2.2, 2.5.8). Desktop controls about
  22 px tall pass with a normal gap; tight rows of small icon buttons
  don't. Give them `min-width`/`min-height: 24px` or a `gap`.
- **Units:** `px`, `%` and `auto`, and `calc()` mixing them anywhere a
  length goes (`width: calc(100% - 24px)`, `margin: calc(5% + 4px) 8px`;
  `+ - * /` and parentheses), and `min()`, `max()` and `clamp()`, alone
  or nested (`width: clamp(200px, 40%, 480px)`); none of them in grid
  track lists. `width`, `height`, their `min-`/`max-`
  forms and `flex-basis` also take `min-content`, `max-content`,
  `fit-content` and `stretch` (since 0.8; `flex-basis: stretch` acts as
  `content`, as in Yoga), and `initial` (their initial value: `auto`, or
  `none` for `max-*`).
- **Selectors:** `type`, `.class`, `#id`, `a b`, `a > b`, and comma
  lists. Since 0.12, the structural pseudo-classes `:first-child`,
  `:last-child`, `:only-child`, `:nth-child(an+b | odd | even)`,
  `:nth-last-child()`, `:first-of-type`, `:last-of-type`,
  `:only-of-type`, `:nth-of-type()`, `:nth-last-of-type()` and
  `:not(compound)`. They count siblings in the markup (a `hidden` element
  still counts) and are matched when the screen loads, so views added
  later through the API don't re-match. In a `<template>` they match the
  template once, not each `<virtual>` row (lint: `template-structural`).
  At the end of a selector only: `:hover` and `:active` (since 0.14),
  `:focus` and `:focus-within` (since 0.18; "Keyboard focus" below), and
  `:state(name)` (since 0.15), a state `bind-state=` sets (section 5).
  Like `@container` rules, these apply over `style=`.
  **Not supported:** `:focus-visible` and other state pseudo-classes, attribute
  selectors, `+`, `~`, and `!important` ordering.
- **Container queries:**
  `@container (min-width: 560px) { ... }` and `(max-width: ...)`. The
  condition tests the nearest ancestor with
  `container-type: inline-size`. Put that on your root.
- **Sizes by the container: `cqi` and its kin** (since 0.17), in any length,
  `calc()`, `min()`, `max()` and `clamp()` too:

  ```css
  .card { container-type: inline-size; flex-grow: 1; }
  .card-title { font-size: clamp(14px, 4cqi, 28px); }   /* 4% of the card's width */
  ```

  - `cqw` and `cqi`: 1% of the content width of the nearest ancestor with a
    `container-type`; `cqh` and `cqb`: of the content height of the nearest
    with `container-type: size`; `cqmin` and `cqmax`: the smaller and the
    larger of the two. Without such an ancestor, the outermost box counts.
  - An element is never its own container: put the unit on what's inside.
  - **Give the container a size of its own** (a width, `flex-grow`, or a
    column's full width). Trellis has no size containment: a container as
    wide as content sized by it has no answer. Trellis then stops after 8
    passes, keeps those sizes and logs the container's name once (lint:
    `container-units`, for one in a row with no width or flex).
- **By another element: anchor positioning** (since 0.17), for a badge, a
  callout or a menu inside the window:

  ```css
  .save  { anchor-name: --save; }
  .saved { position: absolute; position-anchor: --save;
           position-area: bottom span-right; margin-top: 4px;
           position-try-fallbacks: flip-block; }
  .dot   { position: absolute; top: calc(anchor(--save top) - 4px); left: calc(anchor(--save right) - 6px); }
  .list  { position: absolute; position-anchor: --field; position-area: bottom; width: anchor-size(width); }
  ```

  - `position-area`: one or two of `top`, `bottom`, `left`, `right`,
    `center`, `span-` and one of the sides, and `span-all`; `start` and
    `end`, `inline-` and `block-` too. `bottom` is under the anchor and
    centred on it; `bottom span-right` is under it with the left edges
    together. `margin` is the gap; `align-self` and `justify-self` move it
    within the area.
  - `anchor(side)` in `top`, `right`, `bottom` and `left`, and
    `anchor-size(width)` in the sizes, with a name before the side for
    another anchor and a fallback after a comma. Both work in `calc()`.
  - `position-try-fallbacks`: `flip-block`, `flip-inline`, both, or another
    `position-area`, in a list. The first with room is taken, or else the
    element's own.
  - **Put it last in the box it may cover,** mostly the root: "room" is in
    the element's containing block, which is its **parent** here, and its
    parent's view clips it. The anchor can be anywhere in the same layout,
    in a component too, but not across the edge of a `<scroll>`. What has
    to leave the window is a `<popover>`.
  - Of two anchors with a name, the last counts, so one name for an
    `<each>`'s rows only finds the last row.
  - With the anchor hidden or gone, the element is placed by its own `top`,
    `left` and so on, and that's logged once. Lint: `anchor-name`, for a
    name nothing in the document has.
- **Your look below the theme's (since 0.14):** `@layer defaults { ... }`
  holds rules that sit below the active theme's role pack: after
  Trellis's element defaults, before the pack's `kind=` declarations,
  property by property. Put the colours and metrics you want when the
  theme has nothing to say there; a theme whose pack styles that kind
  keeps its own look; where its kind sets `-tr-theme-style`, your
  layer's background, border and shadow are dropped for that control so
  the theme draws it. Tokens follow the same order: a `--tr-*` token
  you set in the layer gives way where the pack's `<theme-tokens>` set
  it ("my state colours unless the theme has its own"). Your ordinary
  rules still beat the pack, and `style=` beats everything. `defaults`
  is the only layer name. It sits at the top level of a stylesheet, not
  inside `@container` or another `@layer`.
- **Custom properties and tokens:** declare `--name: value` on an element
  (usually the root) and use `var(--name)` or `var(--name, fallback)` in
  any value. They inherit down the tree, and a descendant can redefine
  them. Built-in tokens are defined everywhere, and the metric ones come
  from the running theme, so prefer them to hard-coded numbers:
  - fonts: `--tr-font-size`, `--tr-small-font-size`,
    `--tr-label-font-size`, `--tr-title-font-size`;
  - controls: `--tr-control-height`, `--tr-field-height`,
    `--tr-scroller-width`;
  - spacing and corners: `--tr-space-xs` (2px), `-s` (4), `-m` (8),
    `-l` (12), `-xl` (20); `--tr-radius-s` (4), `--tr-radius` (6),
    `--tr-radius-l` (10);
  - motion (since 0.16): `--tr-motion-fast` (120ms), `--tr-motion` (200ms),
    `--tr-motion-slow` (240ms) and `--tr-motion-curve` (`ease-out`):
    `transition: background-color var(--tr-motion-fast) var(--tr-motion-curve)`.
    A pack sets them, and Trellis's own motion follows
    (docs/design-roles.md, "Motion tokens");
  - colours (aliases of the system colours above): `--tr-text`,
    `--tr-surface`, `--tr-window`, `--tr-content` (the main work area;
    `--tr-window` until a theme sets it; since 0.14), `--tr-inspector`
    (a side panel beside the work; `--tr-surface` until a theme sets it;
    since 0.14), `--tr-muted`, `--tr-border`,
    `--tr-accent`, `--tr-accent-text`, `--tr-link`, `--tr-danger`,
    `--tr-warning` / `--tr-warning-text`, `--tr-highlight` /
    `--tr-highlight-text`, `--tr-selected-text` /
    `--tr-selected-text-background` (words selected with
    `text-selection=`; the theme's pair until set; since 0.24),
    `--tr-mark` (a marked range's background, since 0.13); `--tr-icon-size` (a button icon's size; unset: the
    title's font size; since 0.13);
  - `--tr-link-decoration: underline | none` (since 0.23): whether links
    are underlined, in a `<label>` and a rich `<textarea>`. Unset, each
    keeps what it does without it. For links in text you draw yourself,
    read the word:
    `[TRMarkupDocument builtinCustomProperties][@"--tr-link-decoration"]`;
  - states (since 0.14): `--tr-state-NAME` (a solid fill) with
    `--tr-state-NAME-text` (text on it), and `--tr-state-NAME-tint` (a
    pale fill) with `--tr-state-NAME-tint-text` (text on the tint), for
    `neutral`, `info`, `accent`, `success`, `warning`, `error`, `draft`
    and `attention`. Use them for your own state colours, so a theme's
    pack can restyle them with the roles. Each follows light and dark.
    Since Trellis defines them, `var(--tr-state-info, #1c71d8)` takes
    Trellis's (or the theme's) value, never your fallback: to keep a
    colour of your own, set the token yourself, in your pack's
    `<theme-tokens>` or on your root.

  ```css
  .app  { --gap: var(--tr-space-m); gap: var(--gap); padding: var(--tr-space-l); }
  .card { --gap: var(--tr-space-s); gap: var(--gap); border-radius: var(--tr-radius); }
  @container (max-width: 399px) { .app { --gap: var(--tr-space-s); gap: var(--gap); } }
  ```

  An undefined `var()` without a fallback is an error at the element. A
  custom property set inside `@container` applies only inside that block
  (write the `var()` uses there too, as above). `var()` works inside
  `calc()` and the other math functions: `calc(var(--gap) * 2)`.
- **States from code (since 0.14):** to change how a loaded element
  looks when its state changes, flip a class and let the stylesheet
  (and the theme's pack) style it, rather than setting colours in code:
  `[box setTrellisClass: @"unread" enabled: YES forSubview: row]`. The
  cascade runs again for that element and everything inside it, so
  `.unread .title { ... }` follows, and removing the class takes its
  declarations away. Styles you set from code on those views are
  dropped; set them again after. Parts inside a role refuse it (their
  pack styles them). When you do set styles from code,
  `setStyleDeclarations:` resolves `var(--tr-state-error)` and
  `var(--x, fallback)` against the theme's tokens at the time of the
  call; an unknown token without a fallback drops that declaration and
  logs it.
- **Unknown properties and bad values are errors,** with `file:line:col`.

## 4. Where Trellis is not the browser

| Topic | Browser CSS | Trellis |
|---|---|---|
| Every element | block or inline | a **flex container** (default `flex-direction: row`) |
| `<row>` | n/a | `flex-direction: row; align-items: center` |
| `<column>` | n/a | `flex-direction: column` (items stretch to full width) |
| `display: block` | block flow | a column whose children don't flex (since 0.6) |
| `box-sizing` | `content-box` | **`border-box`**: `width` includes padding and border |
| `position: absolute` | relative to the nearest positioned ancestor | the same, but boxes default to `position: relative`, so that's the **parent** unless it is `position: static` |
| `last baseline` | aligns last baselines | aligns as `end` (its fallback) |
| No block or inline flow, floats or tables | | use rows and columns |

**`display: block` is a column whose children don't flex.** Trellis has
no block flow: a block stacks its children top to bottom and stretches
them across, like a column, so the whole engine stays one layout model.
Since 0.6 it matches the browser where a column used to differ:

1. **Children keep their size.** They never grow or shrink, and
   `flex`, `flex-grow`, `flex-shrink` and `flex-basis` on them do nothing
   (trellis-lint warns). A `height: 100px` child in a 50px-tall block
   overflows, as in a browser. Use a `<column>` when children should flex.
2. **Percentage heights follow CSS.** A child's `height: 50%` resolves
   only against a definite height: a fixed height, a stretched flex item,
   or a flexed item of a column with a definite height (css-flexbox 9.8).
   Against an auto height it acts as `auto`. This holds for every box,
   not only blocks.
3. **Margins never collapse**, between siblings or through a parent. This
   is still a difference from the browser.

The WPT importer tags cases that rely on block flow `requires: block-layout`.
The runner still runs them, and all of them pass.

**The most common mistake:** `flex-basis` (and the third value of
`flex`) applies to the *main* axis. `flex: 1 1 160px` means 160px wide in
a row but **160px tall in a column**. If a container switches direction
in a container query, set `flex-basis` only inside the query that makes
it a row. Lint reports this as `stretched`.

## 5. Patterns

- **Label column in a form:** each field is a `row` with a
  `flex: 0 0 120px; text-align: right` label and a `flex: 1` control. At
  narrow widths, switch the row to `flex-direction: column` with a
  container query.
- **Push items apart:** `<spacer/>` (which is `flex: 1`), or
  `margin-left: auto` on the item to push right.
- **Pages with and without header buttons:** write
  `<window-header title="Sessions" keep-row="yes"/>` on a page whose
  header has no children (since 0.23). Where the header is a row inside
  the window (WinUITheme, the plain theme), the row then stays, empty, and
  a sidebar below it doesn't move from page to page. Without it the row
  goes, and a double click on one entry can press the next. In a title bar
  (Adwaita, macOS) it changes nothing.
- **Centre one item on a row, whatever its neighbours** (a view switcher
  in a header row, as GNOME's header bar centres its title):
  `<spacer/><segmented style="justify-self: center">…</segmented><spacer/>`.
  A Trellis extension (CSS ignores `justify-self` in flex): the item sits
  at the row's centre, and the spacers either side give and take the
  difference, so it doesn't move when the groups beyond them change (a
  screen switch). Without room it stays where the spacers put it.
- **Equal buttons that wrap:** `#options { flex-wrap: wrap; gap: 6px }` and
  `#options > button { flex: 1 1 160px }` (in a row).
- **Truncating vs wrapping:** labels don't wrap by default. Use `<text>` or
  `wraps="yes"` for paragraphs. A long `<checkbox>` or `<radio>` title takes
  `wraps="yes"` too: it wraps to the width given, with the mark beside the
  first line (`wraps=` on a `<button>` is an error).
- **Page layout:** use a grid with `grid-template-areas` on the root,
  and swap the areas in a container query for narrow widths (see
  `Examples/TrellisDemo/Dashboard.trellis`).
- **Responsive cards:**
  `grid-template-columns: repeat(auto-fill, minmax(150px, 1fr))`. The
  number of columns follows the width, and you don't need a query.
- **Hide on narrow screens:** `@container (max-width: 499px) { #share { display: none } }`.
- **Scrolling content:** wrap it in `<scroll>`. The scroll view takes the
  remaining space (`flex: 1`), and its content is a column. Content
  wider than the window (a chart, a timeline, an org chart):
  `<scroll horizontal="auto">`. The content takes its natural width and
  scrolls sideways when it doesn't fit. Text in it doesn't wrap unless
  its box has a width.
- **A box that grows with its text (a chat composer):** give the
  `<scroll>` a `max-height` and no `height`:
  `<scroll style="flex: 1; min-height: 22px; max-height: 132px"><textarea rows="1"/></scroll>`.
  It is as tall as its content, from `min-height` up to `max-height`,
  then scrolls. A scroll without `max-height` is sized by its style only.
- **Filter chips:** a row of `<button kind="pill" checked="no"
  action="filterChanged:">Waiting</button>`, not `<tag>` (a tag is a status
  label: no action, no focus). Read `[sender state]` in the action; the
  theme's pack draws a chip that is on (an accent pill under Adwaita).
- **When a size or place changes: `layout-action=`** (since 0.17), on any
  element: `<box id="chart" layout-action="chartPlaced:">`. The owner gets
  the view when a layout gave it another frame in its parent, once at first,
  and when it's shown again somewhere else. Not for scrolling, nor when its
  parent moves as a whole. Reach for a `@container` rule or `cqi` first; this
  is for what a stylesheet can't do (points of a chart, a thumbnail's size).
  - It comes in the run loop after the layout, once a turn. What the action
    changes is laid out before the next draw.
  - While the view glides, `[sender frame]` is on its way; the final frame is
    `[(TRBoxView *)[sender superview] nodeForSubview: sender].layoutFrame`.
  - An action that keeps changing its own view's frame is sent 4 times, then
    logged and left until something else changes the frame.
- **When it's scrolled: `scroll-action=`** (since 0.17), on a `<scroll>` or a
  `<virtual>`: `<scroll id="page" scroll-action="pageScrolled:">`. The owner
  gets the scroll view when its place, the size of what shows or the size of
  its content changed, once at first, and once a turn however far it went.
  For a shadow under a header, "back to top", or loading more near the end.
  - `sender.trellisScrollOffset` is how far it is from the top and the
    leading edge (the right one in right-to-left), and
    `trellisMaximumScrollOffset` the furthest it goes. Set the offset to
    scroll. `#import <Trellis/TRScrolling.h>`.
  - A table of contents: `[scroll currentIdentifierAmong: ids]` in the
    action, and `-scrollToIdentifier:position:` for a click on an entry. In a
    `<virtual>`, use `visibleRange` and `-scrollToItemAtIndex:position:`.
  - A chat that stays at its end: `follow="end"` (`<scroll>`; `<virtual>`
    since 0.23), not an action.
  - An action that scrolls again each time is stopped after 4, as above.
- **When something comes into sight: `visible-action=`** (since 0.22), on any
  element in a `<scroll>`, `<virtual>`, `<table>` or `<outline>`. For loading
  more, marking as read, or starting work a row needs.

  ```xml
  <scroll><column>
    <each items="messages" key="ident"><row><label bind="text"/></row></each>
    <if test="hasMore"><label visible-action="loadMore:" visible-margin="400px">Loading more</label></if>
  </column></scroll>
  ```

  - Sent once when it comes into sight, and again only after it has left.
    A reload that keeps it in sight sends nothing. So if a page of results
    is too short to push "Loading more" out of sight, ask for the next one
    when the page arrives.
  - `visible-margin=` counts it from that many points away. In a list only
    rows that are built can count, by default one viewport ahead
    (`overscan=`).
  - `[sender tr_actionArgument]` is its `arg=`, its `data-key=` or its row's
    key. Give the list a `key=`: without one, a row is its number.
  - In a `<virtual>`, for "Loading more" end the items with one of its own
    kind, and show it with `<if test="kind = 'more'">` in the template. The
    rows send up the responder chain, from the row and not from the key
    window: the window's delegate gets it.
  - Only the nearest scroller counts, and nothing is sent before it's in a
    window. Hiding and showing the whole scroller isn't leaving.
- **Coming back to the same place: `bind-scroll="path"`** (since 0.22), on a
  `<scroll>` or a `<virtual>`. The model has the place after each turn that
  scrolled, and setting it scrolls there. Rows and sizes may come later: it
  goes there once it can, unless the person scrolls first.
  - The value is a number of points; in a `<virtual key=>`, a dictionary
    with the first row's `key` and the `offset` into it, as rows above are
    measured only when seen. Keep the value as it is; don't make one up,
    except `0` for the top.
  - `nil` leaves it where it is. A `<scroll follow="end">` that is at its
    end writes `nil`, and so comes back to the end.
- **Zoom and pan (a timeline):** `zoom-action=` and `pan-action=` on the
  row; give each child a `data-key`. The action gets a `TRGesture`: rebuild
  the children for the new range and lay out, with
  `-tr-layout-transition` on the row, and a child keeping its `data-key`
  glides from where it was. `gesture-axis="vertical"` for a column.
- **Tables (columns, sorting, a selected row): `<table>`.** One row per
  item of `items=`, only the visible rows built (it's a `<virtual>`
  inside). Don't build a table from a `<virtual>` and your own header row.

  ```xml
  <table id="projects" items="projects" key="id" sort="name"
         action="openProject:" selection-action="picked:">
    <table-column id="name" title="Project" width="flex" sort-key="name">
      <template><row><label bind="name"/></row></template>
    </table-column>
    <table-column id="kind" title="Kind" width="110" sort-key="kind" bind="kind"/>
    <table-column id="needs" title="Needs you" width="90" align="end" sort-key="needsCount" bind="needsCount"/>
  </table>
  ```

  - A column's cell is its `<template>` (`bind=` inside reads the row's
    item), or `bind=` alone for a label. `width=` is points or `flex`
    (sharing the rest; `min-width=` a floor); `align=` start, center, end.
  - A click on a column with `sort-key=` sorts by it, again reverses;
    `sort-first="descending"` (since 0.23) begins with the largest, for
    times and sizes. `sort-action=` tells the app. `sorts="app"`: the app orders `items=`
    (a paged list); the header still shows the sort.
  - A cell may hold a `<label editable="in-place" action="renamed:">`. What's
    typed stays through a reload and is for the item it was started on; if
    that has gone, nothing is sent. Without `key=`, an item is known by being
    the same object, so give a table whose items you build anew `key=`.
    The same goes for rows in a `<virtual>` and an `<each>` (0.23).
  - **A `<field>` in a row** (`<virtual>`, `<table>`, `<each>`; since 0.23)
    keeps what's typed, and the cursor, when the list is read again with the
    value the item had before, or with what you saved earlier in the same
    edit. Another value shows at once, where a label edited in place keeps
    the typing. Use `bind-value=` there, and `key=` if
    the items are built anew: the text goes on to the new item. With `bind=`
    only the field has it, until its `action=` tells you. Password fields
    take the item's value at each reload.
  - `key=` names an item: the selection, focus and scroll stay with it
    through a sort or a refresh. A click selects; Up/Down/Home/End move;
    Escape clears; a double click or Return sends `action=` with the
    row's key as `[sender tr_actionArgument]`. `selection="none"` for a
    read-only table. `selection="multiple"`: Ctrl+click, Shift+click,
    Shift+arrow keys and Ctrl+A, as in a file manager.
  - **Editing a cell** (since 0.23): `edit-on="double-click"` on a
    `<table-column>` whose cell has one `<label editable="in-place">`. A
    click selects the row; a double click anywhere in the cell edits it, and
    so do F2 and `-[TRTableView editRowWithKey:column:]` (a Rename menu
    item). Return or Tab saves and Escape doesn't; the table then has the
    keyboard. With Ctrl, Shift, Option or Command held, a double click sends
    `action=` as elsewhere.
  - **`open-action="visit:"` on a `<table-column>`** (since 0.23) is sent for
    a double click in that column, in place of `action=`; Return sends the
    table's `action=`, since no column has the keyboard. (A `<list-row
    open-action=>` is sent for Return too.) The sender is the table:
    `clickedKey` is the row's key and `clickedColumn` the column's id.

    ```xml
    <table items="bookmarks" key="id" action="open:" reorder-action="moved:">
      <table-column id="title" title="Title" width="flex" edit-on="double-click">
        <template><label bind="title" editable="in-place" action="renamed:"/></template>
      </table-column>
      <table-column id="address" title="Address" width="flex" bind="address"/>
    </table>
    ```
  - `reorder-action="moved:"` (since 0.23) on a table that doesn't sort
    lets a person move its rows ("Dragging", above).

- **Pages that open over one another: `<nav-stack>`** (since 0.19). The
  model has the path, an array of what's open over the first page:

  ```xml
  <nav-stack bind-path="path" page="kind">
    <nav-page name="home" title="Projects">
      <virtual items="projects"><template id="p"><row><label bind="name"/></row></template></virtual>
    </nav-page>
    <nav-page name="project" bind-title="name"><label bind="summary"/></nav-page>
  </nav-stack>
  ```

  - Open a page by setting the path: `self.path = [self.path
    arrayByAddingObject: project]`. Each object is its page's data
    context, and `page=` is its property that names the `<nav-page>`. A
    string in the path is a page's name; that page reads what the stack does.
  - Going back writes the shorter array. A setter that keeps the old one
    keeps the page. Without `bind-path=`, use `-pushItem:`, `-pop` and
    `-popToRoot` on the `TRNavStack`.
  - The bar has the page's title and a button named for the page before.
    `bar="no"` leaves it out; the key still goes back: Alt+Left, or
    Command+[ on macOS. A text being edited keeps that key.
  - A page is built when it's first shown. While others cover it, it keeps
    its views, with what was typed, scrolled and focused. Popped, it's freed:
    keep what has to last in the model.
  - Changes in one turn of the run loop make one slide, none under reduced
    motion.
  - A pack styles the button as the window header's (`header-button`), and
    the bar with `<kind element="nav-stack" name="bar">` and `name="title"`.

- **Section headers that stay: `position: sticky`** (since 0.19). On the
  root of a `<template>` in a `<virtual>`, it makes the items with that
  template section headers: the one over the rows that show stays at the
  top until the next one pushes it out.

  ```xml
  <virtual id="messages">
    <template id="message"><row class="message"><label id="subject"/></row></template>
    <template id="day"><row class="day"><label id="date"/></row></template>
  </virtual>
  <style>
    .day { position: sticky; top: 0; background-color: Canvas; padding: 6px 12px; }
  </style>
  ```

  - Give it a background: the rows go under it.
  - It only takes `top: 0`. In a grid a header fills its row. In an
    `<outline>` the top-level rows are the headers.
  - Scrolling to a row, from code or with the keyboard, stops below it.
  - It works nowhere else: not in a `<scroll>`, and not on something
    inside a row. A `<table>`'s header stays without it.
  - At a fractional scale, gnustep-gui before 0.33.0 paints labels of the
    rows under it over it.

- **Trees: `<outline>`** (since 0.19). A row opens to show its children;
  only the visible rows are built.

  ```xml
  <outline items="folders" children="children" key="path"
           bind-expanded="open" action="show:">
    <template id="folder"><row><label bind="name"/></row></template>
  </outline>
  ```

  - `children=` is the item's property with an array of its children
    (`children` if you leave it out), and `key=`, which it needs, the one
    that names an item in the whole tree. An item whose key is there
    already is left out and logged.
  - `bind-expanded=` is the model's NSSet or NSArray of the open items'
    keys. It's written back as the kind it was; a key no item has stays in.
  - Trellis adds the indent and the chevron; the template is only the row.
  - An open item's children are observed. A closed item's are read while
    its row is on screen, to see whether it needs a chevron. If reading
    them is slow, `expandable="hasChildren"` names a property to ask
    instead; the children are then read when it opens.
  - Selection, keys and `action=` are `<table>`'s. Right opens a row, then
    goes to its first child; Left closes it, or goes to its parent (the
    other way round in right-to-left). Closing an item over the selected
    row selects that item.
  - A pack sets the indent and the chevron's box:
    `<kind element="outline" name="default">-tr-indent: 20</kind>`,
    `<kind element="outline" name="disclosure">width: 20px</kind>`.
  - **Columns** (since 0.23): `<table-column>`s in place of the
    `<template>`, as in a `<table>`. The first has the indent and the
    chevron; the others stay in line. For a profiler's call tree:

    ```xml
    <outline items="calls" children="callees" key="path" autosave="calls">
      <table-column title="Function" bind="name"/>
      <table-column title="Self" width="80" align="end" bind="selfTime"/>
    </outline>
    ```

    `autosave=` keeps the widths. The first column always starts at its
    leading edge, so `align=` moves only its heading.
  - **Sorting** (since 0.23) is `<table>`'s: `sort-key=` on a column,
    `sort=`, `sort-direction=`, `sorts="app"`, `sort-action=`. The items
    under each parent are sorted among themselves. With
    `reorder-action=` it's a load error: a sorted row has no place of its
    own to be dragged to. Drop one of the two.
  - `selection-fallback="parent"` (since 0.23): when the selected item goes
    away, the nearest one it was in that's still there is selected.
    Without it nothing is. Like any change from code it doesn't send
    `selection-action=`; `selectedKey` can be observed.
  - **A key is for the whole tree, not for one parent.** A function called
    from two places is two rows, so its name can't be the key: the second
    would be left out. Give each call its path: `main/draw/blur` and
    `main/save/blur`. Keep it the same when the tree is built again, or
    what's open and selected is lost.
  - It has no editing.

- **State from the model: `bind-class=`, `bind-state=`, `bind-enabled=`**
  (since 0.15; any element). Load with `TRLoadOptions.dataContext` and
  change the model; don't restyle or disable views from code.

  ```xml
  <column bind-enabled="!sending">
    <row class="msg" bind-state="picked: isPicked; late: job.isLate">
      <label bind="subject"/>
    </row>
    <button bind-enabled="canSend" action="send:">Send</button>
  </column>
  <style>
    .msg:state(picked) { background-color: var(--tr-state-accent-tint); }
  </style>
  ```

  - `name: key.path` entries separated by `;`, with `!key.path` for "while
    false". True is as for `bind-hidden=`: yes, a nonzero number, a
    non-empty string or collection. A missing key is false.
  - A condition can stand for the path (since 0.22), here and in
    `bind-hidden=` and `<if test=>`: `bind-enabled="to and not sending"`,
    `bind-state="late: days > 3 and kind != 'draft'"`. Comparisons are
    `=`, `!=`, `<`, `<=`, `>` and `>=`; joined with `and`, `or`, `not`
    and brackets, not `&&` or `||`. In an attribute XML wants `&lt;` for `<`:
    write `lt` and `le` (and `gt`, `ge`) instead. Text goes in
    `'quotes'`; `nil` is a missing value. There's no arithmetic and
    there are no calls: give the model a property for those. A mistake is
    a load error, and lint's, with its column.
  - Prefer `bind-state=` with `:state(name)`: it's cheaper than a class and
    works in `<virtual>` rows. Names are lower case; `hover`, `pressed`,
    `focus`, `focus-within` and `checked` are Trellis's own. A state styles its own
    element, not what's inside it (`.a:state(x) .b` isn't supported).
  - `bind-class=` turns a class on and off, so descendant rules
    (`.wide .inner`) follow. Each copy of a `<template>` has its own.
    Inside a component it's a load error: every use shares its classes.
  - `bind-enabled="path"` enables a control, or every control in a
    container. A control is on only when every binding around it agrees;
    one that `disabled="yes"` or the app turned off stays off.
  - Changes in one turn of the run loop make one layout. `bind-class=`,
    `bind-var=`, `<if>` and `<each>` are taken up together at the end of
    the turn, or sooner if a layout or a draw comes first; the others at
    once. Code that needs the new views or classes right after changing the
    model calls `[TRLoader applyPendingBindings]`. A change made on another
    thread is applied on the main thread.
  - `[TRLoader loadFile:owner:options:error:]` keeps the bindings through
    hot reload.
  - Lint: `binding` (an entry that doesn't parse), `state-unset` (a
    `:state(name)` no `bind-state=` in the document sets).

- **Forms: `bind-value="key.path"`, both ways** (since 0.15). The control
  shows the data context's value and writes the user's changes back.
  `bind=` stays one-way (for labels, and fields only shown). Load with
  `TRLoadOptions.dataContext`; no outlets or delegate needed.

  ```xml
  <column>
    <entry-row label="Subject"><field bind-value="draft.subject"/></entry-row>
    <checkbox title="Urgent" bind-value="draft.urgent"/>
    <popup a11y-label="Colour" bind-value="draft.colour"><item value="r">Red</item><item value="g">Green</item></popup>
    <button bind-enabled="draft.subject" action="send:">Send</button>
  </column>
  ```

  | Element | Writes | When |
  |---|---|---|
  | `<field>`, `<textarea>` | a string; a number if the model's value is one now | each change while typing |
  | `<tokens>` | an array of strings (joined with ", " if the model's value is a string) | a token comes or goes |
  | `<checkbox>`, `<switch>`, `<switch-row>`, `<button checked=>` | a BOOL (NSNumber) | the click |
  | `<radio>` | its `value=`, else its title; give the group one path | turned on |
  | `<slider>` | a double | its action |
  | `<stepper>` | a number, on its step | its action |
  | `<color-well>` | an NSColor | its action, as the panel changes |
  | `<date-picker>` | an NSDate; the parts not shown stay as they were | a part changes; not while a number is half typed |
  | `<popup>`, `<segmented>`, `<view-switcher>` | the item's `value=`, else its title | the choice |
  | `<segmented tracking="any">` | an array of those | each click |

  - The control's `action=` is sent after the write, so it reads the new
    value from the model. Name it in the markup: code that sets the
    control's target or action later takes the writes' place. The field's
    delegate is the app's.
  - A value is checked first with KVC validation
    (`-validateSubject:error:`), which may also replace it. A refused one
    isn't written: the control matches `:state(invalid)`, an `<entry-row>`
    around it shows the error's description, and the next good value
    clears both. So does a letter typed in a number's field.
  - What the model makes of a value (trimmed, rounded) shows at once in
    other controls, and in text when editing ends.
  - A `<virtual>`'s row writes to its own item. Scrolling writes nothing.
  - Not for a component's props (nothing can write those), `!path`, or
    with `format=`: load errors, and lint's `binding`.
- **Values for the stylesheet: `bind-var="--name: key.path; ..."`** (since
  0.15; any element, `<virtual>` rows too). It sets custom properties from
  the data context, for `var(--name)` in the element's styles and its
  content's. Use it for amounts and colours that come from data, in place
  of `-setStyleDeclarations:` from code.

  ```xml
  <row class="track" bind-var="--fill: job.percent; --tint: job.colour">
    <row class="bar"/>
  </row>
  <style>
    .track { --fill: 0; }
    .bar { width: calc(var(--fill) * 1%); height: 6px; background-color: var(--tint, #3584e4); }
  </style>
  ```

  - A number goes in as plain digits: the unit is the stylesheet's
    (`calc(var(--fill) * 1%)`). A string goes in as it is (`12px`,
    `#ff0000`), an NSColor as a CSS colour.
  - nil, or a missing key, gives the stylesheet's own value back, so
    declare a default or give `var()` a fallback; the parser asks for one.
  - A string with `;`, `{`, `}`, `/*`, a backslash, `url(`, `var(`,
    `calc(` or `expression` isn't used, nor is a value that doesn't parse
    where a rule uses it: each key path is logged once.
  - Changes in one turn of the run loop restyle once, at its end. Only
    views whose rules have a `var()` are styled again; those lose what
    `-setStyleDeclarations:forSubview:` set on them.
  - Not inside a component (a load error): bind it on the element around.
    A component's own rules don't see the page's properties.
  - For yes or no, use `bind-state=`: it's cheaper.
  - Lint: `binding`, and `var-unused` (no style here has `var(--name)`).

- **Parts that come and go: `<if>`, `<else>`, `<each>`** (since 0.15).
  Load with `TRLoadOptions.dataContext`; don't add and remove subviews
  from code for this.

  ```xml
  <column class="mails">
    <if test="error"><label class="error" bind="error"/></if>
    <else><label>Up to date</label></else>
    <each items="drafts" key="ident">
      <row class="draft"><label bind="subject"/><field bind-value="note" placeholder="Note"/></row>
    </each>
  </column>
  ```

  - They have no view or box: what's inside is laid out directly in the
    box around them (its gap, flex and grid), and selectors see through
    them: `.mails > .draft`. `:first-child` and `:nth-child()` count the
    views that are there now. They take no `class=`, `id=` or `style=`.
  - `test=` is a key path, `!path` or a condition (`count > 3`, since
    0.22; the state bindings above have the rules), true as for
    `bind-hidden=`.
    `<else>` comes right after its `<if>` (a comment may come between).
  - An `<if>`'s content is built when it's first needed and let go when
    it isn't, with any text typed in it. To hide something and keep it,
    use `bind-hidden=`. Outlets inside are set when it's built and set to
    nil when it goes: expect nil. If the keyboard was in it, it goes to
    the next key view.
  - `<each>` has one copy of its content per item, whose bindings read the
    item and follow it. `key=` names what tells items apart: a copy whose
    key stays keeps its views, typed text and the keyboard, even when the
    model hands over new objects or another order. Without `key=`, the
    same object is the same item. Give every item its own key. Ids inside
    aren't outlets: use bindings.
  - Changes in one turn of the run loop make one update and one layout.
    Change a list by setting it (or through `-mutableArrayValueForKey:`):
    KVO doesn't see an array changed in place.
  - They go directly in `<column>`, `<row>`, `<box>`, `<scroll>`,
    `<popover>`, `<preview>` or each other, and work in a component and in
    a `<virtual>`'s rows. Not as a component's own children (put a
    `<column>` around), and not around `<item>`s.
  - `<each>` builds a view for every item: for more than about a hundred,
    use `<virtual>`.
  - In a stylesheet with positional rules (`:first-child`), a change styles
    the box's children again: they lose what
    `-setStyleDeclarations:forSubview:` set on them.
  - An error in the content (an unknown element, say) shows when it's
    first built, in the log. Lint finds most of them: run it. Lint also has
    `region` (misplaced or incomplete) and `each-key` (something to type in
    without `key=`).

- **A component's own state: `<state>`** (since 0.15). For what only the
  component cares about: whether it's open, which tab shows, text not
  sent yet. What the app has to know belongs in the model.

  ```xml
  <component name="x-disclosure">
    <prop name="title" type="string"/>
    <state name="open" type="boolean" default="no"/>
    <column>
      <switch-row title="{title}" bind-value="open"><switch/></switch-row>
      <box bind-hidden="!open"><slot/></box>
      <if test="open"><label bind="title"/></if>
    </column>
  </component>
  ```

  - `type=` is string (as when left out), boolean, number, enum or list,
    with `values=`, `min=` and `max=` as a `<prop>`'s. `default=` may have
    props in it (`default="{start}"`). With none: no, 0, "", the first
    value, an empty list.
  - Each use has its own values. Any binding in the body reads one by
    name, and `bind-value=` writes it. Braces are for props: `{open}` is an
    error, `bind="open"` isn't.
  - A state goes before a key of the same name in the object from
    `-setContextProvider:forComponent:`, always. One named as a `<prop>`
    is an error.
  - From code: `[[TRLoader stateOfComponent: view] setValue: @YES forKey:
    @"open"]`, with the view the use was built as (`viewWithIdentifier:`
    with the use's id). It can be observed. A value of the wrong type
    raises; `-validateValue:forKey:error:` asks first.
  - It lasts as long as the use's views. An `<each>` with `key=` keeps it
    with its item, and `+replaceBox:withDocument:` and hot reload keep it
    for a use with an `id=` (and an id on every component around it). A
    `<virtual>`'s row starts anew for each item, so state there is lost by
    scrolling: keep it in the item. Lint: `row-state`.
  - A `<slot>` can't be inside an `<if>` or `<each>`: slots are filled once.
    Hide a box around it, as above.

- **Long lists and walls (hundreds of items or more): `<virtual>`.** Only
  the items on screen get views, so 10,000 rows cost what 30 do. Each
  item is a copy of a `<template>`; the owner's code (or a sample file)
  supplies the data. Ids may repeat across templates.

  ```xml
  <virtual id="wall" layout="grid" template="tile" estimated-size="110">
    <template id="tile"><column class="tile"><label id="name"/><text id="status"/></column></template>
    <template id="group"><label id="title" class="group"/></template>
  </virtual>
  <style>
    #wall  { grid-template-columns: repeat(auto-fill, minmax(230px, 1fr)); gap: 10px; padding: 12px; }
    .group { grid-column: 1 / -1; font-weight: bold; }   /* a whole row: a header */
  </style>
  ```

  - `layout="list"` (default) is one item per row; `grid` uses the
    element's `grid-template-columns`. Margins on items are ignored; use
    `padding` inside the template.
  - Sample file: `{"wall": {"items": [{"_template": "group", "title":
    "Working (3)"}, {"_repeat": 3, "items": [{"name": "agent-{n:2}",
    "status": "Working"}]}]}}`. `trellis-render` then shows the wall
    filled, and lints the visible items.
  - In code, set `dataSource` (`TRVirtualDataSource`: count, configure a
    view for an index, optionally the template per index) and report
    changes with `-insertItemsAtIndexes:` and friends. A reused view still
    holds the previous item's content, so set every field.
  - Keyboard and accessibility come built in: Tab walks the items in
    order and scrolls past the edge; the box is a list or grid with the
    full count.
  - Rows are made once the list has a size (since 0.23), so an app's
    configure isn't called at load. `wait-for-window="yes"` waits for its
    first window too: for rows that need one, or that cost a lot. You can
    scroll to an item before that; it's there when the rows are.
  - **A chat: `follow="end" keep-place="always"`** (since 0.23).
    `follow="end"` opens at the last row and stays there as rows come, the
    last one grows (tell the list with `-reloadItemsAtIndexes:`) or the
    list is resized. A scroll that ends more than **24 points** from the
    end stops it, and one that comes back starts it again; `<scroll
    follow="end">` uses the same 24, and there's no setting. For a "jump
    to latest" button: `atEnd`, `-scrollToEnd`, and
    `TRScrollBoxFollowingDidChangeNotification` with the list as its
    object.
  - `keep-place="always"` is for older messages that load at the top: the
    row being read stays where it is, by its key, also at the very top.
    Without it (or with `scrolled`) a list at the very top shows the new
    rows, which suits a log with the newest first.
  - **Folds in rows: `bind-expanded="open"`** on a `<disclosure>` or a
    `<row-list foldable="yes">` (since 0.23) keeps what's open in the
    row's item (a settable property), so it's the item's and not the
    view's. Without it a recycled row shows the fold as another item left
    it. A click measures the row again by itself. A change made in
    code to an item on show needs `-reloadItemsAtIndexes:`, as for its
    other values. Outside a list the path is the document's data
    context's, and followed both ways. Not with `autosave=`.
  - **Bindings with a data source of your own** (since 0.23), for rows
    that are partly built in code: `-virtualBox:objectForItemAtIndex:`
    gives each item's object, and the template's `bind-*=` read and write
    it as they do an `items=` item. The row is bound first, then
    `-virtualBox:configureView:atIndex:` sets the rest:

    ```xml
    <virtual id="log" estimated-size="40" style="flex: 1 1 0">
      <template id="step"><disclosure title="Steps" bind-expanded="open"><column id="body" no-outlet="yes"/></disclosure></template>
    </virtual>
    ```

    ```objc
    - (id)virtualBox:(TRVirtualBox *)box objectForItemAtIndex:(NSInteger)i { return entries[i]; }
    - (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)row atIndex:(NSInteger)i
    {
      [self fill: [TRLoader viewWithIdentifier: @"body" inView: row] forEntry: entries[i]];
    }
    ```

    Give the object settable properties (`open` here): an immutable
    dictionary can't be written. Without the method the template's
    `bind-*=` do nothing.
  - The row with the keyboard, and one under a held mouse button, stay
    alive and in place while they're scrolled away.
  - **Sideways: `axis="horizontal"`** (since 0.21), a list that runs from
    left to right:

    ```xml
    <virtual id="covers" axis="horizontal" items="albums" key="id" estimated-size="120" style="height: 150px; gap: 8px">
      <template id="cover"><column><image bind-src="art" role="none"/><label bind="title"/></column></template>
    </virtual>
    ```

    - Give it a height (in a `<row>`, `flex: 1` and the row's height):
      items are as tall as it is, less its padding and scroller, and as
      wide as they measure. Lint warns without one. `estimated-size=` is a
      width.
    - Shift and the wheel, or two fingers sideways, scroll it. Up and down
      scroll the page it's in. With the keyboard on something in it, Left,
      Right, Page Up, Page Down, Home and End scroll it, unless the control
      takes them.
    - **Several rows: `layout="grid"`** (since 0.23), with their heights in
      `grid-template-rows`. Items fill a column from the top, then the next
      one to the right; a column is as wide as its widest item. In a list
      with `selection=`, Down goes to the next item and Right to the next
      column:

      ```xml
      <virtual id="photos" layout="grid" axis="horizontal" items="photos" key="id" estimated-size="120"
               style="height: 260px; grid-template-rows: repeat(2, 1fr); gap: 8px">
        <template id="photo"><column><image bind-src="art" role="none"/><label bind="title"/></column></template>
      </virtual>
      ```

      `grid-template-columns` is an error there.
    - It has no section headers.
    - It doesn't mirror yet: in a right-to-left app the first item is still
      at the left, in a list and in a grid; what's in each item goes right
      to left.
- **Resizable panes: `<split>`** (since 0.5). Each child is a pane, with a
  draggable divider between neighbours. Along the split, a pane's CSS
  `width` (or `height` in a column) is its starting size, `min-`/`max-`
  limit dragging, and `flex-grow` picks the panes that take the extra
  space when the window grows (the last pane when none says).
  `autosave="name"` keeps the divider positions in the user defaults
  across launches. A pane fills its slot, so `margin` on a pane is
  ignored (lint says so: `split-pane-margin`); use `padding`, or a box
  inside the pane with the margin.

  ```xml
  <split autosave="main-window">
    <column class="sidebar">...</column>
    <split class="content" direction="column">
      <scroll class="list">...</scroll>
      <column class="detail">...</column>
    </split>
  </split>
  <style>
    .sidebar { width: 220px; min-width: 160px; max-width: 360px; }
    .content { flex-grow: 1; }
    .list    { height: 240px; min-height: 120px; }
  </style>
  ```

  - `direction="row"` (default: side by side) or `"column"` (stacked);
    `divider="thin"` (default), `"thick"` or `"pane"` (wide, with a grip in
    the middle that says it drags: use it where the divider must be found).
  - **The divider's colours** (since 0.23), in the split's style:
    `-tr-divider-color: var(--tr-border)` is its line (all of a `"thick"`
    one, the grip of a `"pane"` one), and `-tr-divider-active-color:
    AccentColor` the one divider that is being dragged or moved with the
    keyboard. Where a pane has a border on that edge, the border stays the
    line, and only the active colour shows. The active band is 1pt wider
    than the divider on each side, but under the panes: beside panes with a
    background, a thin divider's is 1pt wide. With the keyboard it shows
    once a key gave the split the focus or was pressed in it, so not when a
    window opens. Without these the dividers look as they did. **On macOS
    both load and do nothing yet:** AppKit draws its own divider.
  - The split fills the remaining space (`flex: 1`), like `<scroll>`.
  - In code: `-dividerPositions`, `-setDividerPositions:` (clamped to the
    limits, saved under `autosave`), and `target`/`action`, sent after
    the user drags a divider.
  - Keyboard: the split is a Tab stop after its first pane (on macOS
    only with full keyboard access, like buttons). Left/Right (Up/Down
    when stacked) move the divider 10pt, 1pt with Option; Home and End
    move it to its limits; `[` and `]` pick the divider when there are
    several. Keyboard moves are saved and send the action, like drags.
    `disabled` on a split stops dragging and the keyboard too.
  - A pane can be hidden: `hidden` on it in markup, or
    `[split setHidden: YES forPane: pane]` in code (`-isPaneHidden:`).
    The pane and its divider leave and the other panes take its space;
    shown again, it comes back in its place at the size it had. Focus in
    a pane being hidden moves to the next view, and goes back to where it
    was when the pane is shown again (since 0.13.1: a terminal panel the
    user was typing in is ready to type in when it reopens). Use it for a sidebar or
    inspector the user toggles. (`-setHidden:forSubview:` is for box
    children; a pane belongs to the split.) While hidden, the pane is
    out of the view tree (its `superview` is nil): to show it again keep
    the split (an outlet) and call `-setHidden: NO forPane:`, never
    `[pane superview]`.
  - `kind="bottom-panel"` (since 0.13.1) stacks the panes (no
    `direction=` needed) and gives the last one the theme's panel look:
    a terminal or log under the content. Close it with `-setHidden:
    YES forPane:`; its view stays alive (a terminal keeps running) and
    it opens again at the height it had.
  - With `kind="sidebar"` or `"inspector"`, `collapse-below=` folds the
    side pane away when the split is narrow: a length (`"560px"`) or
    `"auto"` (since 0.13.1), which folds it when the split can't fit it
    plus what the other panes need (a main pane needs its `min-width`,
    or 360px). In a sidebar split holding an inspector split, both
    `auto`, the sidebar folds first, then the inspector. Without it, a
    narrow window squeezes the main pane to nothing (lint:
    `split-pane-squeezed`). A folded pane is hidden, so give the user a
    way back: `<fold-button split="id"/>` (since 0.13.1), in the header,
    shows only while that split has a pane folded; its click shows the
    pane over the content (a sidebar at its width; an inspector too, or,
    wider than three quarters of the split, instead of the content, with
    a back button). Esc, a click back in the window, picking a
    `<nav-item>` in it, or room to show it again puts it back. In code:
    `-foldedPane`, `-showFoldedPane`, `-hideFoldedPane` and
    `TRSplitViewFoldDidChangeNotification`.
  - Until the user drags a divider (or autosave restores sizes), a pane
    follows its CSS size as it changes, container queries included
    (since 0.13), and a pane box fills the space the split gives it.
    A dragged or restored size wins from then on.
  - `display: none` in a pane's style hides it the same way (since 0.7.1),
    so a container query can drop a sidebar at narrow widths:
    `@container (max-width: 500px) { .side { display: none; } }`. It comes
    back when the query stops matching. A pane is out while either
    `hidden` or `display: none` holds; `-isPaneHidden:` reports either.

## 6. From code

```objc
TRBoxView *row = [TRBoxView boxWithStyle: @"flex-direction: row; gap: 8px; align-items: center"];
[row addSubview: titleField style: @"flex: 1"];
[row addSubview: okButton];                      // its intrinsic size
[row addConditionalStyle: @"flex-direction: column" when: @"width < 400px"];

NSError *err;
TRBoxView *screen = [TRLoader loadFile: @"Inbox.trellis" owner: self error: &err];
```

Call `-[TRBoxView invalidateSubview:]` after changing a view's content
outside Trellis, for example an image. Text and title changes on
NSControls are noticed automatically.

**Hot reload while you develop.** Run the app with `TRELLIS_HOT_RELOAD=1`
(or the `TRHotReload` default) and edit its .trellis files: every box
loaded with `+loadFile:owner:error:` is rebuilt within half a second of a
save. The new box takes the old one's place, outlets and actions are
bound again, and the owner gets `-trellisDidReload:`; refill content
there. A file that doesn't load is reported on stderr and the old layout
stays. It's off unless you turn it on, and release builds can compile it
out with `make hot_reload=no`. Boxes nested inside another Trellis box
aren't swapped.

A custom view whose height depends on its width (a text view at natural
height, say) can implement `-trellisSizeForWidth:` (the `TRSizeForWidth`
protocol in TRViewMeasure.h). Trellis calls it with the width on offer,
or `CGFLOAT_MAX` for the view's max-content size, and lays it out in one
pass. This is the way to put custom-drawn content (chat bubbles, a
chart) in a layout: return the height your drawing needs at that width,
and call `-[TRBoxView invalidateSubview:]` when the content changes. For
rendered Markdown or any other attributed string, use `<rich-text>`
instead (since 0.13): set its `attributedString` (or `bind=` it) and it
shows the text read-only, selectable and copyable, at its height for the
width it gets; `action=` receives link clicks (`clickedLink`). Trellis
renders no Markdown itself: the app makes the string. Without it, a custom view is measured by its intrinsic content
size (or its frame). Outlets bind by KVC, so an `IBOutlet` ivar `_title` serves
`id="title"`, and lint accepts it.

**Weak tables on GNUstep: walk them with `allObjects` only.** On gnustep-base
up to 1.31.1, `for (x in table)` over an `NSHashTable` or `NSMapTable` with a
weak side can crash once a member has been freed, and `anyObject`, an enumerator
over the weak side, or `dictionaryRepresentation` with weak keys crashes even
when nothing has. Looking up, counting, adding and removing are safe, and so is
enumerating a map's strong side. GNUstep's master has fixed most of this
(libs-base 7aefe057dd, July 2026), but not `for (key in map)` over strong keys
and weak values: that still hands out the keys of freed values. Keep to
`allObjects` until the oldest base you support has the fix; for such a map, use
`[[map keyEnumerator] allObjects]`. In Trellis's own code `make check` refuses
the unsafe walks.
