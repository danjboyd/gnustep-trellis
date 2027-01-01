# Trellis public API

This page lists what Trellis 0.5 promises to keep. Anything here changes
only with a version bump and a CHANGELOG entry; anything not listed is
internal and may change without notice.

Headers install under `Trellis/`. Import `<Trellis/TrellisEngine.h>` for
the layout engine (Foundation only), and `TRBoxView.h`, `TRLoader.h`,
`TRVirtualBox.h` and `TRViewMeasure.h` for the AppKit layer.

## The .trellis format

The markup and CSS described in [agents.md](agents.md), sections 2 to 4,
are public: element names, attributes (`id`, `class`, `action`,
`no-outlet`, `default`, `wraps`, `placeholder`, `tabindex`, `a11y-label`,
`label-for`, `role` (`group`, `none`), `items`, `type`, since 0.5
`hidden`, since 0.5.1 `disabled`, since 0.6 `dir`, ...), the
`<!-- owner: Class -->` comment, `<style>` with the listed properties,
selectors and `@container` queries, and the `Screen.sample.json`
convention. Unknown properties and bad values stay errors.

Colours: hex, `rgb()`/`rgba()`, a few names, and the CSS system colours
(`Canvas`, `CanvasText`, `Field`, `FieldText`, `ButtonFace`, `ButtonText`,
`ButtonBorder`, `GrayText`, `Highlight`, `HighlightText`, `SelectedItem`,
`SelectedItemText`, `AccentColor`, `AccentColorText`, `LinkText`, `Mark`,
`MarkText`), plus `-tr-window-background`, `-tr-separator`,
`-tr-secondary-text`, `-tr-placeholder` (since 0.14.10) and `-tr-error`, and since 0.3 `-tr-warning-background`
and `-tr-warning-text` (a fixed light pair, like `Mark`/`MarkText`). System
colours resolve to AppKit's dynamic colours when the view draws, so they
follow the appearance and theme (since 0.1.1). `GrayText` and
`-tr-secondary-text` are never the text colour: where a theme's
secondary colour is the same as its text colour (libs-gui's default
theme), the next one is used (`disabledControlTextColor`) if it reads at
4.5:1 or better on both the window and a view's background (since
0.14.5), else the text colour at the lowest opacity from 55% to 90% that
does. A theme's own `secondaryLabelColor` is used as it is.
`-tr-placeholder` is an empty field's hint, and fields and text areas draw
theirs in it: a theme's `placeholderTextColor` in its System colour list,
else `disabledControlTextColor`. A disabled field's hint keeps the disabled
colour, and an app's own `placeholderAttributedString` its own. On macOS
AppKit draws a field's hint, and a `<textarea>`'s is `placeholderTextColor`.

Since 0.3, `<button bordered="no">` makes a flat, title-only button, and
`color:` on a button colours its title.

Since 0.4, `<virtual>` builds a virtualized list or grid (a
`TRVirtualBox`): attributes `layout` (`list`, `grid`), `template`,
`estimated-size`, `overscan` and `axis` (`vertical`, `horizontal`; since
0.21), and `<template id>` children. The
element's `padding`, gaps and `grid-template-columns` lay out the items;
a template whose root has `grid-column: 1 / -1` takes a whole row. In a
sample file, a virtual box's id takes `{"items": [...], "repeat": n}`,
where an entry `{"_repeat": n, "items": [...]}` is a run, `"_template"`
picks the template, and `{i}`, `{n}` and `{n:W}` number the items;
`"scroll-to": index` scrolls there. Ids repeat freely across templates.

Since 0.14, `<canvas>` (a `TRCanvasView`) places its children by hand in
a world the user pans and zooms. Each child (a `<row>`, `<column>`, `<box>`
or registered element) sits at its `left` and `top`, at its `width` and
`height` (else what its content needs), keyed by `data-key` (else `id`).
Attributes: `min-zoom`, `max-zoom`, `zoom` (the starting scale), `zoom-action`, `pan-action` (sent to the
owner with the canvas as the sender), `camera-snapshot="moving"`,
`snap-grid`, `snap-guides` and `background-drag` (`pan` or `select`); on a
child, `anchor`, `anchor-at`, `anchor-offset` and `anchor-scale="none"` make an
overlay, and `z-index` orders the children; `@zoom (max-scale: 0.4) { }`
rules in the stylesheet apply while the camera's scale is within them, and
`zoom-threshold-action` / `zoom-thresholds` report the crossings; `<template id>`
children, `template` and `overscan` serve virtual items from a
`TRCanvasDataSource` owner; an owner
that adopts `TRCanvasDelegate` decides what drags and hears clicks and
selection changes. The
camera is a view transform: panning, zooming and moving one child lay
nothing out.

Since 0.5, `<segmented>` (a `TRSegmentedControl`): `<item>` children
(`selected="yes"`) or `items`, `selected` (a title), `tracking` (`one`,
`any`, `momentary`), and `action`.

Since 0.5, `<split>` builds resizable panes (a `TRSplitView`):
attributes `direction` (`row`, `column`), `divider` (`thin`, `thick`,
`pane`: since 0.13 a wide divider with a grip in the middle on GNUstep) and `autosave`; each child is a pane, sized along the split by its
`width`/`height`, `min-`/`max-` sizes and `flex-grow`.

Since 0.4, rich text in `<label>` and `<text>`: `<b>`,
`<strong>`, `<i>`, `<em>`, `<code>`, `<br>`, and `<a action= href=>`
(see agents.md section 2). Since 0.12, `<span>`, whose style sets
`color`, `font-weight` or `font-style` on its part of the text.

Since 0.16, `transition` with `transition-property`, `-duration`,
`-timing-function` and `-delay`, `@starting-style`, `@keyframes` with
`animation` and its longhands (see agents.md section 3), and `color(srgb r g b / a)`.

Since 0.4, `-tr-layout-transition: <time> [ease-out |
linear | ease-in-out] | none` on a box (see agents.md section 3).

Since 0.4, custom properties: `--name: value` declarations
that inherit down the element tree, `var(--name[, fallback])` in any
value, and the built-in `--tr-*` tokens listed in agents.md section 3
(names and meanings are API; their values follow the theme).

## AppKit layer (libTrellis)

| API | Header | What it is |
|---|---|---|
| `+[TRLoader loadFile:owner:error:]`, `+loadDocument:owner:error:` | TRLoader.h | Build a view tree from a .trellis file, binding outlets by `id` (KVC: object properties or object ivars, `_name` included; a same-named `-set<Id>:` that is neither, or a scalar, is an `outlet` error; `no-outlet="yes"` assigns nothing) and actions by `action=`. One document can be loaded any number of times; each load has its own bound classes and values. |
| `+[TRLoader instantiateTemplate:...]`, `+applySample:toView:error:`, `+viewWithIdentifier:inView:` | TRLoader.h | Templates, sample content, lookup by id. A template's copy has the owner you give it as the target of its actions (since 0.14.6); its ids are never outlets. `+instantiateTemplate:` on a document loaded several times uses the first load's bound classes and values: load a document of its own for others, or register the template with a view of the load you mean (`-[TRVirtualBox registerTemplate:ofDocument:error:]`). |
| `TRBoxView`: `+boxWithStyle:`, `-initWithStyle:`, `style`, `-setStyleDeclarations:`, `-addSubview:style:`, `-setStyleDeclarations:forSubview:`, `-nodeForSubview:`, `-addConditionalStyle:when:`, `-invalidateSubview:`, `-layoutTrellis`, `-rootBox`, `node`; since 0.2 `managesKeyViewLoop`, `-recalculateTrellisKeyViewLoop`, `firstKeyView`; since 0.4 `-heightForWidth:`; since 0.5 `-setHidden:forSubview:`, `-isSubviewHidden:`; since 0.6 `-inheritedLayoutDirection`; since 0.14 `-setTrellisClass:enabled:forSubview:`, `-trellisClassesForSubview:` (TRLoader.h) | TRBoxView.h | A view whose subviews Trellis lays out. Plain `-addSubview:` works too (intrinsic size). The `-setStyleDeclarations:` forms merge, like `style.setProperty` and unlike assigning `style.cssText`: a property set once stays until a later call names it (`height: auto`, or `initial`). For a narrow/wide layout switch, use `@container` or `-addConditionalStyle:when:`, which lift when the condition stops holding. | Since 0.14 they (and `-addConditionalStyle:when:`) resolve `var(--token)` and `var(--token, fallback)` against the running theme's tokens when called; a `var()` with no value and no fallback drops its declaration, logged once per name. `-setTrellisClass:enabled:forSubview:` adds or removes a class on a view loaded from markup and runs the cascade again for it and everything inside it (rebuilt, not merged; styles set from code on those views are dropped).
| `TRScrollBox` (`contentBox`; since 0.13.1 `scrollsHorizontally`) | TRLoader.h | The view `<scroll>` creates; `horizontal="auto"` lets its content be wider than the viewport and scroll sideways; since 0.13.4 `scrollbar="auto"` shows a legacy scroller only while the content overflows (default `always`). With auto height and a `max-height` it is as tall as its content, clamped by `min-height`/`max-height` (unreleased); otherwise its style alone sizes it. Unreleased: `follow="end"` / `followsEnd`, `atEnd`, `-scrollToEnd` and `TRScrollBoxFollowingDidChangeNotification`, a chat's scrolling (it stays at its end through every layout while it follows; a scroll not Trellis's own, the user's or the app's, stops following when it leaves the end). |
| `TRVirtualBox` (since 0.4): `-initWithMode:`, `mode`, `virtualLayout`, `dataSource`, `-setContainerDeclarations:error:`, `estimatedSize`, `overscan`, `waitsForWindow`, `keepsPlaceAtTop`, `followsEnd`, `atEnd`, `-scrollToEnd` (0.23), `defaultTemplate`, `-registerTemplate:ofDocument:error:`, `-registerTemplateElement:ofDocument:`, `-registerViewFactory:forKind:`, `-reloadData`, `-insertItemsAtIndexes:`, `-removeItemsAtIndexes:`, `-moveItemAtIndex:toIndex:`, `-reloadItemsAtIndexes:`, `-scrollToItemAtIndex:position:`, `-focusItemAtIndex:last:`, `-viewForItemAtIndex:`, `-indexOfItemView:`, `realizedIndexes`, `pooledViewCount`, `visibleItemViews`, `visibleRange`, `-updateVirtualContent`; `TRVirtualDataSource`; `TRVirtualScrollPosition` | TRVirtualBox.h | The view `<virtual>` creates: views only for the items on screen, reused per template, with scroll anchoring, keyboard focus across the edge, and list/grid accessibility. |
| `NSScrollView`: `trellisScrollOffset`, `trellisMaximumScrollOffset`; `TRScrollBox`: `-currentIdentifierAmong:`, `-scrollToIdentifier:position:` (since 0.17) | TRScrolling.h | Where a `<scroll>` or `<virtual>` is, from the top and the leading edge, and going there. Setting the offset lays out first and stops at the ends; no animation. Markup: `scroll-action=` tells the owner of a change. |
| `key=` on `<table>` (`keyPath`, `-keyForItem:`; since 0.13.4) | TRTableView.h | The property that names an item: the selection, the focus and a name being edited in a cell stay with it through a reload. Without it an item is its own key, compared with `isEqual:` and not copied (0.14.8): equal strings are the same item, and plain objects only the same object. |
| `+[TRLoader instantiateTemplateElement:ofDocument:error:]` (since 0.4) | TRLoader.h | A copy of a `<template>` element (top-level or inside `<virtual>`). |
| `TRFlatButtonCell` (since 0.3) | TRLoader.h | The cell of `<button bordered="no">`: draws its attributed title itself, so its colour shows under any theme. |
| Hot reload (since 0.2): `+[TRLoader setHotReloadEnabled:]`, `+hotReloadEnabled`, `+reloadChangedFiles`, `-trellisDidReload:` (owner, optional), `TRLoaderDidReloadNotification`, `TRELLIS_HOT_RELOAD` / `TRHotReload` | TRLoader.h | Development only: rebuilds boxes loaded from files when the files change. |
| Copy's pasteboard (since 0.23): `TRLoader.copyPasteboard`, `TRCopyPasteboard()` | TRLoader.h | Where Trellis's own Copy commands write; the general pasteboard when unset. |
| `TRSizeForWidth` protocol: `-trellisSizeForWidth:` | TRViewMeasure.h | Opt-in height-for-width measuring for custom views (CGFLOAT_MAX = max-content). |
| `TRMeasureView`, `TRBaselineOfView` | TRViewMeasure.h | How Trellis measures a leaf view; usable from custom measure blocks. |
| `TRColorFromCSS` | TRBoxView.h | CSS colour string to NSColor. |
| `TRRichLabel` (since 0.4): `linkTarget`, `clickedLink`, `-setTrellisRuns:`, `-trellisRuns`, `-plainText`, `-trellisRebuildRichText`, `-linkIndexAtPoint:`, `-activateLinkAtCharacterIndex:`, `-rectForLinkAtRun:` | TRLoader.h | The view a `<label>`/`<text>` with inline markup creates. |
| `-[TRMarkupElement content]` (since 0.4) | TRMarkup.h | Text pieces and child elements in document order. |
| `-[TRBoxView layoutTrellisAnimated]`, `isAnimatingLayout`, `+reducesMotion`, `+setReducesMotionOverride:`, `+setAnimationTimeOverride:`, `-stepLayoutAnimation` (since 0.4) | TRBoxView.h | Layout transitions: animate a layout explicitly, and the reduce-motion setting they honour. |
| `-[TRBoxView animate:changes:completion:]` (since 0.16) | TRBoxView.h | Animates what the block changes in this window: colours, opacity, radii and places, without a `transition` in the styles, and what comes and goes by `view-transition-name`. The completion comes later, once. docs/agents.md section 3. |
| `TRUpdateThemeTokens` (since 0.4) | TRLoader.h | Sets the built-in tokens' metrics from the running theme (loading a document does it). |
| `TRApplyLeafStyle` (since 0.4) | TRBoxView.h | Text and colour declarations on a control outside any box. |
| `TRSegmentedControl` (since 0.5): `selectedTitles` | TRLoader.h | `<segmented>`: equal segments sized for the longest label. |
| `TRActionBar` (since 0.14): `trellisPrimarySegment`, `trellisVisibleTitles`, `trellisOverflowTitles`, `trellisOverflowMenu`, `-trellisActivateSegment:`, `trellisCommands`, `-setTrellisCommandEnabled:atIndex:`, `-setTrellisCommandsEnabled:forAction:`, `-setTrellisCommandArgument:forAction:`, `-trellisFocusRingRect`, `-trellisToneForSegment:`; `TRActionBarTones` | TRLoader.h | `<action-bar>`: a momentary segmented control of `<button>` commands; the last overflow into a "More" segment's menu, the primary (`kind="primary"`, accent) stays. |
| `TRSplitView` (since 0.5): `-initWithDirection:`, `direction`, `-addPane:`, `panes`, `-setInitialSize:forPane:`, `-setMinimumSize:maximumSize:forPane:`, `-setGrowWeight:forPane:`, `-setSizingFromStyle:forPane:`, `-setHidden:forPane:`, `-isPaneHidden:` and `enabled` (since 0.5.1), `-dividerPositions`, `-setDividerPositions:`, `autosave`, `target`, `action` | TRSplitView.h | Resizable panes (`<split>`); its own NSSplitView delegate. |
| `TRKeyViewProvider` protocol (since 0.4): `-trellisKeyViewSubtrees` | TRBoxView.h | A view that supplies its focusable subtrees in order to the managed key-view loop. |
| `TRSetTabIndex`, `TRTabIndex` (since 0.2) | TRBoxView.h | A view's tab index (markup `tabindex`). |
| `TRSetEnabled` (since 0.5.1) | TRBoxView.h | Enables or disables a control, or every control inside a view (markup `disabled`); a `<list-row>` that can be pressed or selected too (since 0.23). |
| `TRSetAccessibilityLabel`/`TRAccessibilityLabel`, `TRSetAccessibilityTitleView`/`TRAccessibilityTitleView`, `TRSetAccessibilityRole`/`TRAccessibilityRole` (since 0.2); `TRSetAccessibilityCollection`/`TRAccessibilityCollection`, `TRSetAccessibilityPosition`/`TRAccessibilityPosition` (since 0.4) | TRBoxView.h | Accessibility name, label link, role, and collection count and item positions; also pushed to NSAccessibility on Cocoa. |

## Engine (libTrellisEngine, Foundation only)

| API | Header | What it is |
|---|---|---|
| `TRNode`: construction (`+node`, `+nodeWithStyle:`), tree (`children`, `parent`, `-addChild:`, `-insertChild:atIndex:`, `-removeChild:`, `-removeAllChildren`), `style`, `identifier`, `context`, `measureBlock`, `baselineBlock`, `-markDirty`, `dirty`; since 0.5 `hidden` | TRNode.h | A layout box. |
| Layout: `-layoutWithAvailableSize:`, `-layoutWithAvailableSize:direction:`, `pixelScale`, `layoutFrame`, `layoutDirection`, `contentSize`, `-layoutPaddingForEdge:`, `-layoutBorderForEdge:`, `-layoutMarginForEdge:`, `-absoluteFrame`, `-layoutBaseline`, `hasOverflow`, `-frameDump` | TRNode.h | Running layout and reading results. Frames are border boxes relative to the parent's border box. |
| Container queries: `-addConditionalStyle:when:error:`, `matchedConditions`; since 0.13 `-setTrellisState:active:`, `-hasTrellisState:` | TRNode.h | `@container`-style conditional declarations. A `"(-tr-state: NAME)"` condition matches while the node has that named state (Trellis sets `focus-within` on entry and list rows, `checked` on an on toggle). Declarations set later with `-setStyleDeclarations:` are kept under the overlays. |
| `TRStyle`: `+style`, `+styleWithDeclarations:[error:]`, `+styleWithDictionary:error:`, `-applyDeclarations:error:`, `-applyDictionary:error:`, `-setValue:forProperty:error:`, the typed properties, the per-edge accessors, `-declarationString`, `otherDeclarations` | TRStyle.h | Layout properties by CSS name or typed. |
| `TRTypes.h`: `TRValue`, `TRSize`, `TRRect`, `TRPoint`, `TREdge`, `TRMeasureMode`, the enums (`TRDisplay`, `TRAlign`, ...), `TRPx`, `TRAutoValue`, `TRNoneValue`, `TRUndefined` | TRTypes.h | Value types. New enum members may be added at the end. |
| `TRMarkupDocument`, `TRMarkupElement`, `TRMatchedDeclarations` | TRMarkup.h | Parsed .trellis documents (read-only). Since 0.4: `-customPropertiesForElement:`, `+setBuiltinCustomProperties:`, `+builtinCustomProperties`, `+defaultBuiltinCustomProperties`; `-declarationsForElement:` returns resolved declarations. What an app sets with `+setBuiltinCustomProperties:` (its own names, or another value for a `--tr-` one) stays when a document loads or the theme changes (since 0.14.7). |
| `TRVirtualLayout` (since 0.4): `-initWithMode:`, `mode`, `-setContainerDeclarations:error:`, `width`, `itemCount`, `estimatedSize`, `spansFullRow`, `estimateForItem`, `-setMeasuredHeight:forItem:`, `-isMeasured:`, `-forgetMeasuredHeights`, `-insertItemsAtIndex:count:`, `-removeItemsAtIndex:count:`, `contentHeight`, `columnCount`, `-frameForItem:`, `-widthForItem:`, `-heightForItem:`, `-rowForItem:column:`, `-itemsForViewportOffset:height:overscan:`, the anchor methods; `TRVirtualMode`, `TRVirtualAnchor` | TRVirtualLayout.h | The window engine behind `<virtual>`: item heights only, no views. |
| `TRLintFrameTree` | TRLint.h | Lint a frame dump (what trellis-render --lint and TrellisPreview use). |
| `TRStyleErrorDomain`, `TRMarkupErrorDomain`; since 0.12 `TRStyleErrorCode`, `TRMarkupErrorCode` | TRStyle.h, TRMarkup.h | Error domains and their codes (the values Trellis has always used). Messages may change; `file:line:col` stays in the message. |

## Since 0.12 (draft)

docs/upgrading.md covers moving from 0.14 to 0.21. docs/migration-0.13.md covers moving from 0.12 (no renames or removals). docs/migration-0.12.md lists every 0.12 rename. In short: the tables above
still describe 0.11's spellings, which keep working with a deprecation
warning; the 0.12 names are `-setCSSValue:forProperty:error:`, `cssText`,
`-setMarginForAllEdges:` and friends, `TRVirtualScrollPosition*`,
`-focusFirstKeyViewOfItemAtIndex:`/`-focusLastKeyViewOfItemAtIndex:`,
`-isItemMeasured:`, `-anchorByAdjustingAnchor:for...`,
`paneSizesAutosaveName`, and the `NSView (Trellis)` category
(`tr_tabIndex`, `tr_accessibilityLabel`, `tr_accessibilityTitleView`,
`tr_accessibilityRole`, `-tr_setControlsEnabled:`,
`-tr_applyLeafStyle:`) in place of the `TRSet...()` functions. New API:
`TRDefines.h`, the `...error:` style setters on TRBoxView,
`TRStyleErrorCode`/`TRMarkupErrorCode`, `TRLintFindings()`/
`TRLintFinding`, `TRLoaderOwner`, `TRBoxView+Testing.h` (test hooks, out
of TRBoxView.h), `needsTrellisLayout`, `-setNeedsTrellisLayout`,
`-layoutTrellisIfNeeded`, `-[TRNode subtreeUnchangedInLastLayout]`.
Every public header is annotated for nullability.

## Since 0.23 (draft)

| API | Header | What |
|---|---|---|
| `open-action=` on `<list-row>` | - | A double click, Return or Enter, once, the row as the sender. A single click and Space send `action=`. On a `<table-column>` it's the double click in that column only, and Return sends the table's `action=`. docs/agents.md section 3 |
| `edit-on="double-click"` and `open-action=` on `<table-column>` (`TRTableColumn.editsOnDoubleClick`, `openAction`); `TRTableView.clickedColumn`, `-editRowWithKey:column:`, `-clickRow:column:count:modifiers:` (0.23) | TRTableView.h | What a double click in a column does: edits the cell's `<label editable="in-place">` (F2 too), or sends an action of the column's own. Not in an `<outline>` yet. docs/agents.md, "Tables" |
| `selection=`, `selection-action=` on `<virtual>` and `<row-list>`; `NSView.tr_selectedKeys`, `tr_selectedKey` | TRListSelection.h | Which `<list-row>`s are selected, by key, with `<table>`'s clicks and keys. The list's view is the sender. Setting them sends nothing. docs/agents.md section 3 |
| `-virtualBox:canSelectItemAtIndex:` (optional) | TRVirtualBox.h | With `selection=` and a data source of your own: NO for a row the user can't select, built or not. With `items=`, or `-virtualBox:objectForItemAtIndex:`, the template's `disabled=` and `bind-enabled=` say it. |
| `-virtualBox:objectForItemAtIndex:` (optional) | TRVirtualBox.h | With a data source of your own: what the `bind-*=` in the item's template read and write, as with `items=`. Bound before `-virtualBox:configureView:atIndex:`. docs/agents.md section 3 |

Known limit (GNUstep): on a gnustep-base built with its old KVO (`GNUSTEP_BASE_HAVE_NEWKVO=0` in base.make, as in Debian packages of 1.31.1), an observer reads the property at every change, so each binding costs a read per change, not one per turn of the run loop. The `bind-var` test counts the reads and fails there.

Known limit (the same gnustep-base, as in the package 1.31.1-2), for app code that uses KVO itself: with an observer on a path of several keys, replacing an object in the path by one that lacks the next key raises an exception in the app's setter, and a later change from a background thread can hang. Nor may an observer remove other observers of the same key while it's being told: put it off to the next turn of the run loop. On the toolchain's gnustep-base (newer KVO) the cases tried didn't hang; macOS hasn't been tried; the 1.31.1-3 package is unknown. Trellis's bindings aren't affected (0.23): a path like `thread.title` is followed one key at a time, and a missing key shows nothing. A property that names such a path in `+keyPathsForValuesAffecting...` isn't reported there when the path changes: call `-willChangeValueForKey:` and `-didChangeValueForKey:` for it, or name keys of the object itself.

## Since 0.22 (draft)

| API | Header | |
|---|---|---|
| A condition in `test=`, `bind-hidden=`, `bind-enabled=`, `bind-class=` or `bind-state=`: `count > 3 and kind != 'card'` (0.22) | TRLoader.h (`TRLoadOptions.dataContext`) | Follows every key path it names. The other bindings still take a key path only. |
| `+[TRContextMenu openMenu:fromView:]`, `+openMenu:atPoint:inView:`, `+menuWithIdentifier:forView:owner:argument:` | TRContextMenu.h | Opens an NSMenu from code under a view or at a point, whole on the screen, worked by keys; and makes one from a `<menu>`. On macOS the call returns when the menu has closed. |
| `visible-action="loadMore:"`, `visible-margin="400px"` on any element | TRLoader.h | The owner hears when it comes into sight in the scroller around it, once until it has left. In a `<virtual>` by the row's key. docs/agents.md section 5. In a `<virtual>`'s rows it goes up the responder chain from the row. |
| `bind-scroll="path"` on `<scroll>` and `<virtual>` | TRLoader.h (`TRLoadOptions.dataContext`) | The place, both ways: an NSNumber of points, or for a `<virtual key=>` an NSDictionary of `key` and `offset` (a property list when the key is one). nil: left where it is. |
| `bind-expanded="path"` on `<disclosure>` and `<row-list foldable="yes">` (0.23) | TRLoader.h (`TRLoadOptions.dataContext`) | Whether it's open, both ways: read as a yes/no, written as an NSNumber. nil: as the markup says. In a `<virtual>`'s row the path is the item's. Not with `autosave=`. docs/agents.md, "Folds in rows". |

A condition's grammar:

```
test  = and { "or" and }
and   = not { "and" not }
not   = "not" not | "!" path | [ "!" ] "(" test ")" | value [ op value ]
op    = "=" "==" "!=" "<" "<=" ">" ">=", or "lt" "le" "gt" "ge" for the last four
value = key path | number | 'text' | "text" | nil
```

- A value alone must be a key path; a comparison needs at least one.
- Numbers compare as numbers, also with text that is one (a component's prop); text by its characters, and dates in order. Values that have no order (a missing one, a number and a word) make `<`, `<=`, `>` and `>=` false and `!=` true.
- `nil` is a missing value or NSNull: `error = nil`. The empty text is `''`.
- No arithmetic and no calls. That is on purpose, and won't change.
- What doesn't parse is a load error naming the attribute and the column in it, and a lint error.
- `and`, `or`, `not`, `nil`, `lt`, `le`, `gt` and `ge` can't be a path inside a condition. Alone, as `bind-hidden="nil"`, they are the path they always were.

## Since 0.21 (draft)

| API | Header | What |
|---|---|---|
| `transform: scale() rotate()`, `transform-origin` | - | Paint only: frames, clicks and focus go by where the view is on GNUstep. **A view with one is drawn above everything else in its tree of boxes** (a window's, a scroll's, a list row's), whatever comes after it, and may reach out of its own box; an `overflow` other than `visible` clips it. The outermost box of a tree takes none, and a box's shadow stays where the box is. docs/agents.md section 5. A blinking caret in a turned or scaled field may flicker at the place it would have without the transform |
| `action=` on `<row>`, `<column>`, `<box>`, `<label>`, `<text>`, `<image>` | - | A click, Space or Return; the element is a Tab stop. docs/agents.md section 3 |
| `long-press-action=`, `long-press-title=` on the same | - | Held half a second. Option-Return does it while the element itself has the keyboard; a text field inside keeps that key. In the context menu by its title |
| `<swipe-actions edge="leading \| trailing">` in a `<row>`, `<column>` or `<box>` | - | `<button>`s shown when it's pulled aside, and in its context menu. The row's bounds move; nothing is laid out again |
| `NSView.tr_accessibilityActions` (Swift `trellisAccessibilityActions`) | names | The long press and the swipe's buttons. Cocoa: `accessibilityCustomActions` |
| `axis="horizontal"` on `<virtual>`; `TRVirtualBox.scrollsHorizontally`, `TRVirtualLayout.horizontal` | TRVirtualBox.h, TRVirtualLayout.h | A list that runs from left to right, in a right-to-left app too. `estimated-size=` is a width; `TRVirtualScrollPositionTop` is the left edge and `Bottom` the right. With `layout="grid"` (since 0.23) it has the rows of `grid-template-rows`. docs/agents.md section 5 |
| `-tr-content-transition: none \| numeric [time] [curve] [delay]` on a `<label>` | - | The digits that change roll. 250ms and `ease-out` when not said. A paint-only motion: the string, the size and accessibility have the new text at once. docs/agents.md section 5 |
| `-tr-divider-color: <colour>` and `-tr-divider-active-color: <colour>` on a `<split>` (0.23) | - | The dividers' line, and the one divider that is dragged or moved with the keyboard. GNUstep only so far: on macOS they load and do nothing. docs/agents.md, "Split views" |
| `-tr-spring`, `-tr-spring(bounce)` as a timing function | - | A damped spring, bounce 0 (the default) to below 1. The time is when it's over, so a completion comes then. docs/agents.md section 5 |
| `TRLintRuleTransformCovers` (`transform-covers`) | TRLint.h | Such a view covers a later sibling |

## Since 0.20 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `drag-action=`, `draggable=` on a `<row>`, `<column>`, `<box>` or `<button>`; `drop-action=` and `drop-types=` on any element; `reorder-action=` on `<each>`, `<virtual>`, `<outline>` and (0.23) a `<table>` that doesn't sort; the actions' sender, `TRDrag` (`phase`, `key`, `tr_actionArgument`, `type`, `locationInWindow`, `startInWindow`, `modifierFlags`, `window`, `view`, `dropView`, `dropKey`, `beforeKey`, `parentKey`) | TRDrag.h | Dragging within a window. docs/agents.md, "Dragging". A drag that began always ends once, as ended or cancelled, except when the action's owner is gone: then nothing more is sent. Known limit (GNUstep on X11): files can't be dragged to or from another application, whether by Trellis or by an AppKit view of your own, and a view registered for files can be handed those of an earlier drag. libs-back's X11 drag code doesn't pass a drag's file list between applications. AppKit's own file drags should work on macOS; that isn't tested here |
| `<stepper>`: `TRStepper` (an `NSStepper`); `<color-well>`: `TRColorWell` (an `NSColorWell`) | TRValueControls.h | Steps a number, picks a colour; `bind-value=` writes both. docs/agents.md section 5 |
| `<image src="https://...">`, `<image bind-src= placeholder=>`, `:state(loading)`, `:state(failed)`; `TRLoadOptions.loadsRemoteImages` (NO by default) | TRLoader.h | A picture fetched and decoded off the main thread. https and files only. Limits: 20 MB a download, 50 million pixels, PNG, JPEG or GIF from an address; 32 MB of decoded pixels kept, by last use. Since 0.20. docs/agents.md section 5. On gnustep-base before 1.32 a request now and then never starts, and that picture stays in `:state(loading)` until it's asked for again. A gnustep-base without NSURLSession (the Debian packages of 1.31.1) loads files only: an address is `:state(failed)` |
| `background: linear-gradient(...)`, `background: -tr-material(name)`; `<kind element="material">` `window`, `content`, `sidebar`, `inspector`, `header`, `card`, `popover` | (CSS) | Paint only, on boxes, roles and `<scroll>`; a control takes a material's colour. Since 0.20. docs/agents.md section 5 |
| `<date-picker>`: a view that is `TRDatePicking` (`dateValue`, `minDate`, `maxDate`, `locale`, `timeZone`, `enabled`, `target`, `action`); `<kind element="date-picker">` `default`, `part`, `part-active`; `calendar="popover"` or `"inline"` (0.23) | TRDatePicker.h | Picks a day, a time or both, also from a month; its class isn't API. On macOS `calendar=` shows the plain field for now. docs/agents.md section 5 |
| `key=` on `<virtual items=>` | (markup) | Names an item: a reload keeps its view, and what's being typed in its `<field>` if the item's value is as before (0.23) |

## Since 0.19 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `<outline>`: `TROutlineView` (a `TRTableView`; `childrenKeyPath`, `expandableKeyPath`, `expandedKeys`, `selectsParentOfRemoved`, `-isKeyExpanded:`, `-setKey:expanded:`, `-levelOfKey:`); `<kind element="outline" name="disclosure">`, and `-tr-indent` in its `default` kind | TROutlineView.h | A tree, since 0.19; with `<table-column>`s, sorting, `autosave=` and `selection-fallback=` since 0.23. docs/agents.md, "Trees" |
| `<nav-stack>` with `<nav-page>`s: `TRNavStack` (`path`, `-pushItem:`, `-pop`, `-popToRoot`, `pageName`, `pageTitle`, `pageView`, `backButton`); `<kind element="nav-stack" name="bar">` and `name="title"` | TRNavStack.h | Pages that open over one another, since 0.19. docs/agents.md, "Pages that open over one another" |
| `position: sticky; top: 0` on the root of a `<template>` in a `<virtual>` or an `<outline>` | (markup) | Section headers that stay. docs/agents.md section 5 |

## Since 0.18 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `:focus`, `:focus-within`; `bind-focus="path"` on any element | (markup) | Styles for the keyboard's place, and that place in the model, by id. docs/agents.md, "Keyboard focus" |
| `tooltip=` and `bind-tooltip=` on any element; `tr_toolTip` (`trellisToolTip`) on NSView | TRBoxView.h | A tooltip over all of the view, at any size. docs/agents.md, "Tooltips" |
| `<menu id="m">` and `menu="m"` on any element; `TRContextMenu` (`+clickedView`, `+menuForView:`) | TRContextMenu.h | Context menus, from the mouse and the keyboard. docs/agents.md, "Context menus" |
| `key="s"` on `<button>`, in an `<action-bar>` too | TRLoader.h | The button's key equivalent, with Command except for `return`, `escape` and `f1` to `f12`. docs/agents.md, "Shortcuts" |

## Since 0.17 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `layout-action="chartPlaced:"` on any element | (markup) | The owner hears when a layout gave it another frame, once a turn. docs/agents.md section 5 |

## Since 0.15 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `bind-class="name: path; other: !path"`, `bind-state="name: path"`, `bind-enabled="path"` on any element; `:state(name)` at the end of a selector | TRLoader.h (`TRLoadOptions.dataContext`) | Classes, named states and enabling from the data context, kept current by KVO and applied on the main thread. `:state(name)` also matches a state set with `-[TRNode setTrellisState:active:]`. `bind-enabled` turns back on only the controls it turned off. Known limits: `bind-class` inside a component is a load error (every use shares its elements' classes; use `bind-state`), and two views loaded from one `TRMarkupDocument` object share classes too, so parse the document once per view when it uses `bind-class`; a control added to a container while its `bind-enabled` is off isn't turned off. |
| `bind-value="path"` on `<field>`, `<textarea>`, `<tokens>`, `<checkbox>`, `<radio>`, `<switch>`, `<switch-row>`, `<slider>`, `<stepper>`, `<color-well>`, `<date-picker>`, `<popup>`, `<segmented>`, `<view-switcher>` and `<button checked=>` | TRLoader.h (`TRLoadOptions.dataContext`) | A control's value, both ways, through KVC validation; what each writes is in docs/agents.md section 5. A refused value sets the state `invalid`. Known limits: code that sets the control's target or action after loading replaces the writes; a `rich="yes"` textarea isn't supported. |
| `bind-var="--name: path"` on any element | TRLoader.h (`TRLoadOptions.dataContext`) | Custom properties from the data context: strings, numbers (plain digits) and NSColors. Applied at the end of the run-loop turn. Known limits: a load error inside a component; two views loaded from one `TRMarkupDocument` object share the values rows built later see, so parse the document once per view. |
| `+[TRLoader applyPendingBindings]` | TRLoader.h | Applies now what bindings hold for the end of the turn of the run loop (`bind-class=`, `bind-var=`, `<if>`, `<each>`). A Trellis layout, a draw of the window or a picture of a box (`-cacheDisplayInRect:toBitmapImageRep:`) does it too. Main thread only. |
| `<state name= type= default=>` in a `<component>`; `+[TRLoader stateOfComponent:]` | TRLoader.h, TRElementRegistry.h | Values each use of a component has of its own, read and written by its body's bindings and, with KVC, by code. docs/agents.md section 5. Known limits: a `<virtual>`'s row starts anew for each item; hot reload keeps them only for uses with an id. |
| `<if test="path">`, `<else>`, `<each items="path" key="path">` | TRLoader.h (`TRLoadOptions.dataContext`) | Views that come and go with the data context, with no box of their own. docs/agents.md section 5. Known limits: an error in their content is logged when it's built, not returned by the load; they can't be a component's own children. Their names can no longer be registered with TRElementRegistry. |
| `+[TRLoader loadFile:owner:options:error:]` | TRLoader.h | `+loadFile:owner:error:` with options (a data context, a registry). Hot reload uses the same options again. |

## Since 0.14 (draft)

| Symbol | Header | Notes |
|---|---|---|
| `TRCanvasView`: `camera`, `-setCamera:animated:`, `minZoom`, `maxZoom`, `visibleWorldRect`, `-panBy:`, `-zoomBy:aboutPoint:`, `-zoomToFitKey:`, `-zoomToFitKey:animated:`, `-zoomToFitAllAnimated:`, `-worldPointForCanvasPoint:`, `-canvasPointForWorldPoint:`, `-addChildView:forKey:position:`, `-removeChildForKey:`, `-childViewForKey:`, `childKeys`, `-positionForKey:`, `-setPosition:forKey:`, `-setPosition:forKey:animated:`, `-invalidateSizeForKey:`, `-frameForKey:`, `target`, `zoomAction`, `panAction`, `snapshotsWhileMoving`, `worldView`, `backgroundColor`, `-keyAtCanvasPoint:`, `selectedKeys`, `backgroundDragSelects`, `snapGrid`, `snapsToGuides`, `delegate`, `currentDrag`, `marqueeRect`, `-addOverlayView:forKey:anchorKey:at:offset:scalesWithCanvas:`, `-anchorKeyForKey:`, `-setZIndex:forKey:`, `-zIndexForKey:`, `zoomThresholdAction`, `extraZoomThresholds`, `zoomThresholds`, `crossedThreshold`, `crossedZoomingOut`, `dataSource`, `-reloadData`, `-reloadItemsForKeys:`, `-registerTemplateElement:ofDocument:`, `-registerViewFactory:forTemplate:`, `defaultTemplate`, `overscan`, `realizedKeys`, `pooledViewCount`, `virtualItemCount`; `TRCanvasDataSource`; `TRCanvasAnchor`; `TRCanvasCamera`, `TRMakeCanvasCamera()`; `TRCanvasDelegate`, `TRCanvasDrag`, `TRCanvasGuide`, `TRCanvasDragPhase` | TRCanvasView.h | `<canvas>`: children at app-given world positions under a pan/zoom camera (Card Table). |
| `TRViewTransition`: `+viewWithDataKey:inView:`, `+morphFromView:toView:duration:completion:`, `+morphKey:fromView:toView:duration:completion:`, `+slideFromView:toView:forward:duration:completion:`, `+isRunningInWindow:`; `TRUnmanagedSubview` | TRTransition.h | Shared-element and slide transitions between views, on an overlay of pictures (Card Table). |
| `+[TRRolePack builtinPackNameForTheme:]` | TRRoles.h | The built-in pack a theme uses without asking: "macOS" for "Aqua". |
| `TRTabView`: `delegate`, `tabIdentifiers`, `-addTabWithIdentifier:title:view:closable:`, `-insertTabWithIdentifier:title:view:closable:atIndex:`, `-removeTabWithIdentifier:`, `-closeTabWithIdentifier:`, `-titleForTabWithIdentifier:`, `-setTitle:forTabWithIdentifier:`, `-viewForTabWithIdentifier:`, `selectedIdentifier`, `-selectTabWithIdentifier:`, `showsAddButton`, `minimumTabWidth`, `maximumTabWidth`, `shownTabIdentifiers`, `overflowTabIdentifiers`, `-rectForTabWithIdentifier:`, `-closeButtonRectForTabWithIdentifier:`, `addButtonRect`, `overflowButtonRect`, `-overflowMenu`, `tabStrip`, `contentView`, `stripHeight`; `TRTabViewDelegate` | TRTabView.h | Tabs inside a view, the unselected views kept (aimanager-next's chat tabs). Code only. |
| `TRTabView` (since 0.14.2): `allowsReordering`, `-moveTabWithIdentifier:toIndex:`, `layoutState`, `-restoreLayoutState:`, `-setNeedsAttention:forTabWithIdentifier:`, `-needsAttentionForTabWithIdentifier:`, `-setAppearance:forTabWithIdentifier:`, `-appearanceForTabWithIdentifier:`, `-setStripHidden:forTabWithIdentifier:`, `-stripHiddenForTabWithIdentifier:`, `stripCollapsed`, `accessoryView`, `-setToolTip:forTabWithIdentifier:`, `-toolTipForTabWithIdentifier:`; `TRThemeTab` (a GNUstep theme draws tabs under `--tr-tab-theme-style`; design-roles.md); `TRTabAppearance` (`tint`, `tintText`, `leadingBadge`, `trailingCount`, `countTint`, `countText`, `trailingIcon`); delegate `-tabView:didMoveTabWithIdentifier:toIndex:`, `-tabView:willMoveTabWithIdentifier:`, `-tabView:didCancelMoveTabWithIdentifier:`, `-tabView:didDoubleClickTabWithIdentifier:`, `-tabView:menuForTabWithIdentifier:` | TRTabView.h | Reordering by drag and keys, a saved order, how each tab looks, attention, a place without a strip, a view at the strip's end. |
| `TRTabArea` (since 0.14.2): `delegate`, `minimumGroupSize`, `groups`, `tabIdentifiers`, `focusedGroup`, `-groupForTabWithIdentifier:`, `-addTabWithIdentifier:title:view:closable:` (and `…inGroupOfTab:`, `…besideTab:edge:`), `-closeTabWithIdentifier:`, `-removeTabWithIdentifier:`, `-moveTabWithIdentifier:toGroupOfTab:atIndex:`, `-moveTabWithIdentifier:toNewGroupBeside:edge:`, `-setAppearance:forTabWithIdentifier:`, `-setNeedsAttention:forTabWithIdentifier:`, `-setStripHidden:forTabWithIdentifier:`, `zoomedTabIdentifier`, `-showDropOfIdentifier:atWindowPoint:`, `-hideDrop`, `-dropTabWithIdentifier:title:view:closable:atWindowPoint:`, `layoutState`, `-restoreLayoutState:`; `TRTabAreaDelegate` (`-tabAreaLayoutWillChange:`, `-tabAreaLayoutDidChange:`, `-tabArea:shouldMoveTabWithIdentifier:toGroupOfTab:`, `-tabArea:layoutForDrop:`, `-tabArea:didFocusGroup:` and `outlinesFocusedGroup` (since 0.14.4), `-tabArea:accessoryViewForGroup:`, `-tabArea:didSelectTabWithIdentifier:`, `-tabArea:didDoubleClickTabWithIdentifier:`, `-tabArea:menuForTabWithIdentifier:`, close and add); `-setToolTip:forTabWithIdentifier:` | TRTabArea.h | Tab groups side by side and nested: tabs dragged between groups or onto an edge, an exact drop mark, Undo through will-change, enlarge, a saved layout. Code only. A drop on a group's strip or in its middle is a tab there; on the outer quarter of a side, a new group; a group whose strip is hidden takes its edges only. `-tabArea:layoutForDrop:` may return another layout for a drop: it's called on the main thread when the place under the pointer changes and again at the drop, whose answer is used, so the mark equals the result only when it answers the same way twice; it must be quick, and mustn't change the area or open anything. |

## Since 0.13 (draft)

Checking and picturing a screen from inside an app (TRInspect.h), what
trellis-render does, as library calls. All main thread only.

| Symbol | Header | Notes |
|---|---|---|
| `TRFrameTreeForView()` | TRInspect.h | A laid-out view's frame tree, as frames.json's `root` (trellis-render now uses it). Nodes built by the loader carry `line`. |
| `TRLintFindingsForView()` | TRInspect.h | Lint a view as laid out now, against a viewport size. |
| `TRLintFindingsForDocument()`, `TRInspectOptions` (`ownerClass`, `sample`, `height`) | TRInspect.h | Lint at each width as trellis-render does (a fresh load laid out offscreen at that size) (no window shown, focus untouched). Findings carry `width` and `line`. A document that doesn't load gives one `element`, `outlet`, `action` or `build` finding. Outlets and actions are checked against `ownerClass` without making an instance. |
| `TRSnapshot` (`+bitmapForView:error:`, `+PNGForView:error:`, `+PNGForDocument:width:appearance:options:error:`), `TRSnapshotAppearance`, `TRSnapshotErrorDomain`/`TRSnapshotErrorCode` | TRInspect.h | PNG of a view or of a document at a width. Light and dark are forced on macOS only; GNUstep gives `TRSnapshotErrorAppearanceUnavailable` for them. |
| `TRLintFinding.line`, `.width`; `TRLintRuleElement`, `TRLintRuleOutlet`, `TRLintRuleAction`, `TRLintRuleBuild` | TRLint.h | |
| `TRMarkupErrorLineKey`, `TRMarkupErrorColumnKey`, `TRMarkupErrorKindKey` | TRMarkup.h | userInfo of syntax and build errors; the kind is `element`, `outlet`, `action` or `prop`. |
| `TRElementRegistry` (`-registerElement:props:acceptsChildren:factory:error:`, `-registerElement:props:factory:`, `elementNames`, `-setSummary:forElement:`, `schema`, `-factoryForElement:`, `-schemaJSONWithAllowedElements:`), `TRElementContext` (`props`, `elementName`, `identifier`, `owner`, `isInspecting`, `line`), `TRElementFactory` | TRElementRegistry.h | App-defined elements: `<mail-lane kind="fyi" .../>` built by the app's factory, with props checked and typed first. id, class, style and the other common attributes work as on any element. |
| `TRLoadOptions` (`registry`, `allowedElements`), `+[TRLoader loadDocument:owner:options:error:]` | TRLoader.h | Load with registered elements and an allow-list. An element outside the list, or unknown, is an `element` error; a bad prop is a `prop` error. An allow-list name that is neither built in nor registered raises. Template copies made later use the options the document was loaded with. |
| `TRProp` (`string`, `boolean:`, `number`, `numberFrom:to:`, `enumOf:`, `listOf:`, `keyPath` and their `default:` forms; `required`, `describedAs:`), `TRElementSchema`, `TRCommonElementAttributes()` | TRElementSchema.h | Foundation only: the props and allow-list without factories, as JSON (`JSONObject`, `+schemaWithJSONObject:error:`) and checked per element or per document. |
| `size-window="height"` on the root element, `TRBoxView.sizesWindowHeight` (since 0.22) | TRBoxView.h | The window is as tall as the content: it follows as that grows or shrinks, the top edge kept. Waits while the size is being dragged. Keeps to minSize, maxSize and the screen; nothing while zoomed or full screen. The box has to be the contentView. |
| `-[TRBoxView fittingSizeForWidth:]`, `-sizeWindowToFitWidth:` (since 0.13) | TRBoxView.h | The size a box's content lays out to at a width (0: its natural width), and a window sized so its box gets that, allowing for a window-header's bar. |
| `TRSwitch` (`on`, `tr_stateDidChange`, `-toggle`) | TRSwitch.h | `<switch>` and `<switch-row>` (since 0.13): an NSSwitch the theme draws, at the size its pack gives (`<kind element="switch" name="default">-tr-size: W H</kind>`). |
| `TRWrapButton`, `TRWrapButtonCell` | TRWrapButton.h | `<checkbox wraps="yes">`, `<radio wraps="yes">` (since 0.13): the title wraps to the width given, the mark level with its first line. AppKit draws it natively; on GNUstep the theme draws the mark and Trellis the title. |
| `<button checked=>` toggles; `<kind element="button" name="KIND-checked">` | TRRoles.h | A toggle (since 0.13) pressed while on. Its pack's `KIND-checked` declarations (and `-tr-theme-style`) apply while it's on, through clicks, keys, `-setState:` and bindings: `<button kind="pill" checked="no">` is a filter chip. |
| `TRDialog` (`-beginForWindow:completion:`, `-end`, `buttons`, `contentBox`, `shown`, `+confirmationWithText:actionTitle:destructive:`, `+shownDialogForWindow:`; since 0.13.1 `TRDialogWillShowNotification`, `TRDialogDidEndNotification`, `TRDialogPanelKey`); `TRRolePack.dialogOrder`; `confirm=` on `<button>` | TRDialog.h, TRRoles.h | `<dialog>` (since 0.13): a question over the window, buttons in the pack's order; `confirm=` asks before a button's action. When it opens, the keyboard is in its first text field, else (GNUstep, since 0.14.6) on its default button, else on its first button; an `initialFirstResponder` set in `TRDialogWillShowNotification` is kept. |
| `TRToast` (`-show`, `-showWithText:`, `-hide`, `text`, `timeout`, `shown`, `screenFrame`); `TRRolePack.toastPlacement`, `+toastPlacementForActiveTheme` | TRToast.h, TRRoles.h | `<toast>` (since 0.13): a passing message over its window, placed by the pack. |
| `TRWindowHeader` (`title`, `subtitle`, `items`, `itemKinds`, `toolbar`; since 0.14.2 `placement`, `searchPresentation`, `TRWindowHeaderPresentationDidChangeNotification`, `-showSearch:`); `TRRolePack.headerOrder`, `+headerOrderForActiveTheme`; since 0.14.2 the `header-search` button kind and `--tr-header-top-inset` | TRWindowHeader.h, TRRoles.h | `<window-header>` (since 0.13): the window's title and a toolbar of its items, placed by kind; in a theme's title bar (0.14.2), one row with the search folding to a button and then into the overflow (docs/design-roles.md). Since 0.14.6 a search field with a `min-width` in px shrinks to it before anything overflows, and Tab reaches the overflow button. |
| `TRRolePack` (`+packWithComponentsString:name:error:`, `+packWithComponentsFile:error:`, `+registerPack:forTheme:`, `+activeThemeName`, `+fallbackPack`, `+packsForTheme:`, `+packForRole:`, `-setDeclarations:forElement:kind:`; since 0.14.2 `+lastLoadSkipped`, `TRReadablePackSource()`: a pack's unknown names are skipped, not fatal), `TRRolesVersion`, `TRButtonKinds()`, `TRFieldKinds()`; `TRRoleElementNames()`, `TRIsThemeSpecificAttribute()`, `TRThemeTokenDeclarations()` (since 0.13.4), `TRRolesFindings()`, `TRInspectOptions.roles`, `trellis-lint --roles`; `TRSetKindDeclarationsProvider()` | TRRoles.h, TRElementSchema.h, TRMarkup.h | Roles (since 0.13; docs/design-roles.md): role elements and `kind=` drawn by the active theme's pack, with props Trellis owns. |
| `-[TRElementRegistry registerComponentsFromString:name:error:]`, `-registerComponentsFromFile:error:`, `componentNames`, `-expandedMarkupForComponent:props:`, `-slotNamesForComponent:`; `+[TRProp propWithJSONObject:]` | TRElementRegistry.h, TRElementSchema.h | Components defined as data: a `<components>` library of `<component name=…>` with `<prop>`s and one body, expanded where used (`{prop}` substitution, named and unnamed `<slot>`s with default content, the library's `<style>`; ids in a body aren't outlets, actions reach the owner). No rebuild to add one. |
| `<tokens placeholder= bind= action= token-style= avatar-style=>`; `TRTokenField`: `tokens`, `typedText`, `editor`, `-addToken:`, `-removeTokenAtIndex:`, `-commitTypedText`, `+displayNameForToken:`, `+initialsForToken:`, `+tokensFromString:`; `TRTokenFieldDelegate` | TRTokenField.h | Recipient chips: strings round-trip exactly ("Name <addr>", quoting kept); chips show name (or address) and initials; comma/Return/focus-out commit, Backspace removes; the owner gets the editor's commands and text changes first (a <popover> anchored on it works) and can normalise or refuse tokens; bind= takes an array or a string. |
| `<popover anchor= placement= offset= action= selected-style= items= template= keyboard=>`; `TRPopover`: `-show`, `-close`, `shown`, `takesKeyboard` (0.20), `rows`, `selectedIndex`, `selectedItem`, `items`, `-trellisHandleCommand:`, `contentBox`, `anchorView`, `anchorRect` (0.23: a rectangle in the anchor view, such as the word being typed), `screenFrame` | TRPopover.h | A floating box anchored under (or above) an element, in a never-key child window (not clipped), laid out by Trellis, taking no space where written. Rows: its children, or one registered component per item of a bound array (KVO). The owner forwards the anchor field's key commands (up/down select, Return/Tab send the action, Escape closes); a click picks a row; it follows its anchor, scrolling included (0.23), and closes when the anchor ends editing or the window resigns key. With `keyboard="yes"` (0.20) it does take the keyboard, and has controls, not rows to pick: docs/agents.md section 5. |
| `<rich-text>` (`TRRichText`, since 0.13: `attributedString`, `target`, `action`, `clickedLink`, `-trellisApplyDeclarations:`) | TRTextArea.h | An app's attributed string (rendered Markdown, a chat message), read-only, selectable and copyable, its height its text's at its width; CSS font and colour under runs with none; bind= takes an attributed string or text; action= gets link clicks; not a Tab stop. |
| `<textarea>` (`TRTextArea`: `placeholderString`, `minimumLines`, `-trellisApplyDeclarations:`; since 0.13 `kind="document"`/`"quote"`, CSS `padding` as the text inset (`-tr_setTextPadding:`), `-tr_markRange:`, `-tr_clearMarks`, `tr_markedRanges` on the `--tr-mark` colour; since 0.13.1 `rich="yes"`/`html=`, `rich`, `tr_toggleBold:` `tr_toggleItalic:` `tr_toggleUnderline:` `tr_toggleBulletList:` `tr_toggleNumberedList:` `tr_toggleQuote:`, `tr_setList:`, `tr_setLink:`, `tr_formatState`, `TRTextAreaFormatDidChangeNotification`, `tr_HTMLString`, `tr_setHTMLString:`; since 0.13 `TRTextAreaPasteDelegate` `-textArea:pastePasteboard:` for a pasted picture or files, `tr_offerPasteboard:`, `tr_canPasteFromPasteboard:`); `<field>` `border: none` / `background` | TRTextArea.h | A growing plain-text editor (height = its text at the given width, at least rows= lines; put it in a <scroll>), undo, CSS font/colour/line-height/background, placeholder=, the owner as delegate when it has -textDidChange: or -textArea:pastePasteboard: (asked first when Paste holds a picture or files; YES = taken), bind=, kept by swap in place. Fields: border: none drops the bezel, background: transparent or a colour. |
| `icon=` on `<button>` and `<label>`; `TRIconNames`, `TRIconSymbolicName`, `TRIconImage`, `TRIconVectorImage`, since 0.14 `TRIconForgetMissingNames` (a name the theme lacks is looked up once per theme; call it after registering an image by a name a document already asked for); engine `TRIconNameList` | TRIcon.h, TRElementSchema.h | Icons that can't fail per machine: close, pop-out, back, forward, chevron-up/-down/-left/-right, search, more, check, plus, minus, attach, sidebar-show; since 0.13.1 bold, italic, underline, list-bullet, list-numbered, link, quote; since 0.14.1 copy (two sheets, `edit-copy-symbolic`). The theme's freedesktop symbolic image first (Adwaita tints it), else Trellis's vector drawing in the control text colour, 1em; directional icons mirror right to left. Any other name is looked up in the theme (as written, then with -symbolic); if it's missing the button shows its title and the name is logged once (lint: a warning); an icon-only button needs a11y-label (lint error). |
| `TRLoadOptions.interactionObserver`, `.documentIdentifier`; `TRInteractionObserver`, `TRInteraction` | TRLoader.h, TRInteraction.h | Telemetry for elements with an id: actions (with arg=), focus, scrolling (once per turn per scroll view, with the offset), appearing in and leaving a scroll view's visible area; each event names the element and the document. Main thread; nothing leaves the process. With an observer, controls' target/action are a relay that sends the action on unchanged. |
| `+[TRLoader replaceBox:withDocument:owner:options:error:]` | TRLoader.h | Swap a new version of a document in place (window content, plain superview, or the same position in a Trellis box), carrying over by id focus and selection, typed text, check boxes, pop-ups, segments, sliders and scroll positions; bound views follow the model. A `secure="yes"` field starts empty in the new version (since 0.14.5). Since 0.13.1 a `<view type= id= keep="yes">` moves the old tree's live instance (same id, same class) into the new tree instead of building another, keeping the new version's place, style and hidden state, and the keyboard and cursor if they were inside. Ids are unique within one document: nothing inside a kept view is carried over by id, so an application's own content in two kept views may use the same ones. On a load error, returns nil and the old tree stays. |
| `TRLoadOptions.dataContext`; `bind=`, `bind-hidden=`, `format=`, `<virtual items=>`; `-[TRElementRegistry registerFormatter:forName:]`, `-setContextProvider:forComponent:`, `TRFormatter`, `TRContextProvider` | TRLoader.h, TRElementRegistry.h | One-way bindings from a KVC data context, kept current by KVO: label/field text, check-box state, slider/progress value, hiding; formatters; bound lists (rows bind to their item, or are a named component with props from the item); inside a component, props first, then the context provider's data. A missing key renders empty. |
| `TRLoadOptions.allowedActions`, `.isolatesElementErrors`, `.boundaryErrors`; `-[NSView tr_actionArgument]` (`arg=`); `TRInspectOptions.allowedActions`, `.tokensOnly`; `TRTokensOnlyFindings()`, `TRLintRuleToken`; `-[TRMarkupDocument rawDeclarationsForElement:]` | TRLoader.h, TRInspect.h, TRElementSchema.h, TRMarkup.h | For documents an agent writes: only listed actions (controls, links, component bodies); an action's argument; error boundaries (a failing registered element or component shows its `<fallback>` or a placeholder, errors collected); a tokens-only check (literal colours and spacing/type lengths are findings; `trellis-lint --tokens-only`). |
| `zoom-action=`, `pan-action=`, `gesture-axis=` on `<row>`/`<column>`/`<box>`; `TRBoxView.zoomAction`, `.panAction`, `.gestureTarget`, `.gestureAxis`; `TRGesture` (`kind`, `phase`, `zoomFactor`, `panDelta`, `velocity`, `locationInView`, `childKey`, `view`, `event`); `data-NAME=`, `-[NSView tr_dataValueForName:]`, `-tr_setDataValue:forName:` | TRGesture.h, TRBoxView.h | Zoom and pan gestures (since 0.13): a pinch or Ctrl+wheel zooms, a swipe, tilt wheel, Shift+wheel or background drag along the axis pans; the action gets a `TRGesture` (raw deltas, began/changed/ended, the `data-key` of the child under the pointer) as its sender. Scrolls across the axis are left to scroll views. Under `-tr-layout-transition`, a new child with the `data-key` of one just removed moves from where that one was. |
| `TRInspectOptions.registry`, `.allowedElements`; `TRLintRuleProp` | TRInspect.h, TRLint.h | The lint and snapshots build registered elements (factories run with `isInspecting` and no owner). |

## Threading and performance

Trellis views (`TRBoxView`, `TRVirtualBox`, `TRSplitView`, the loader's
views) are main-thread only, like AppKit. A Trellis change made on
another thread is logged once with a backtrace; set
`TRELLIS_STRICT_MAIN_THREAD=1` to abort there instead (tests, debugging).
The engine (`TRNode`, `TRStyle`, `TRVirtualLayout`) has no AppKit in it:
a tree may be built and laid out on any one thread at a time.

Loading without blocking (since 0.12): `+[TRLoader
loadFile:owner:completionHandler:]` reads and parses the file and
decodes its `<image src=>` files on a background queue, then builds the
views on the main thread and calls the handler there (box, or nil and
an error). Use it for screens opened while the app is running.

Thread safety in detail (since 0.12): parsing a document
(`TRMarkupDocument`) and laying out a `TRNode` tree may run on any
thread, one tree at a time, with other trees on other threads; the
engine's process-wide tables (interned min()/max() expressions, the
built-in `--tr-` tokens) are synchronized. `TRLoader` builds views, so it
is main-thread only, like the views it builds.

Errors (since 0.12). Calls that take CSS come in pairs. The `...error:`
form reports a bad declaration as an `NSError` in `TRStyleErrorDomain` or
`TRMarkupErrorDomain` (codes `TRStyleErrorCode`, `TRMarkupErrorCode`)
and applies the declarations before it; the short form raises
`NSInvalidArgumentException` with the same message, for styles written in
code where a typo should fail at once. Pairs: `-[TRBoxView
setStyleDeclarations:]`, `...forSubview:`, `-addSubview:style:`,
`-addConditionalStyle:when:[forSubview:]`, and `+[TRNode
nodeWithStyle:]` / `+nodeWithDeclarations:error:`. `-[TRBoxView
initWithStyle:]` raises; to check a style, create the box and call
`-setStyleDeclarations:error:`. Loading markup never raises: it returns
nil and an error with `file:line:col`. Typed setters (`TRStyle`
properties) don't fail.

Changes don't lay out at once. Setting a style, adding or removing a
view, hiding one, or `-invalidateSubview:` schedules one layout per
run-loop turn; it runs before the window draws, also while an event is
tracked (a slider drag, an open menu). Trellis can't see
`-setStringValue:` on a control: after changing a label's text, call
`-invalidateSubview:` on its box (or the next layout picks it up). A layout repaints only views whose frame, visibility or style
changed. To read frames right after a change, call
`-layoutTrellisIfNeeded` (since 0.12): it lays out only if a change is
pending, and costs nothing otherwise. `-layoutTrellis` always lays out;
prefer letting the scheduled layout run. Either one, on a document's
root, also lays out the `<scroll>` contents inside it that have a change
waiting (since 0.13.2; each scroll's content box is a layout root of its
own). `-setNeedsTrellisLayout`
schedules one for a change Trellis can't see, and `needsTrellisLayout`
says whether one is pending. A layout re-applies frames only where the
engine laid something out anew: an unchanged part of the tree costs
almost nothing (`-[TRNode subtreeUnchangedInLastLayout]`).

Trellis marks its phases as signpost intervals (`Layout`, `Engine`,
`Apply`, `Draw`, `VirtualUpdate`, `Parse`, `Load`). On macOS they are
`os_signpost` intervals (subsystem `org.gnustep.trellis`, category
PointsOfInterest) for Instruments. On GNUstep they go to Performance
Dashboard when its `libgsperf` is in the process (link it, or set
`TRELLIS_SIGNPOSTS=1` to load it): `gstrace report <trace> signposts`.
Without a recording each mark costs one branch. The names may change.

`trellis-gui-bench` (a GUI tool: run it through scripts/run-headless.sh)
measures frame time, box draws and layouts for live resize, restyles and
virtual-list scrolling with real text; its output format may change.

## Tools

- `trellis-lint Screen.trellis --schema Schema.json` (since 0.13) checks
  a document against an exported element schema: every unknown or
  disallowed element and every bad prop, not only the first.

`trellis-lint`, `trellis-render` (`--widths`, `--height`, `--theme`,
`--sample`, `--png`, `--json`, `--lint`, and since 0.1.1 `--appearance
light|dark` and `-DefaultsKey value` pass-through), `trellis-case` and
TrellisPreview are supported, with their documented options.
`trellis-bench` (since 0.4 with `--virtual N`) is a measuring tool; its
output format may change.

The frame-dump JSON keys `x`, `y`, `width`, `height`, `class`, `id`,
`children`, `intrinsic` and `lint` are stable. Since 0.1.1 the dump also
carries the resolved colours `background`, `textColor` and
`windowBackground`, and since 0.4 a virtual box's `virtual` (count,
columns, content height) with its visible items as `children` (each with
its `item` index, `y` relative to the viewport), and `interactive` on
controls (for the `touch-target` lint). Other keys may be added.

## Internal (not part of the API)

- `TRStyleStorage`, `TRStyleStorageInitial()` and TRStyle's instance
  variables: since 0.12 in the uninstalled `TRStyle+Internal.h`, out of
  TRStyle.h. The storage layout changes between versions. Use TRStyle's
  properties.
- `TRNode+Internal.h`, `TRGrid.h`, and everything in `Source/Engine/*.m`
  not declared in an installed header.
- `TRCellSize` and `TRContentSignature` in TRViewMeasure.h.
- `-[TRNode containerQueryParent]` (set by the view layer for scrolled
  content and virtual items).
- The layout cache, rounding details below one pixel, and lint wording.
