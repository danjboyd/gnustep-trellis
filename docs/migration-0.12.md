# Moving from 0.11 to 0.12

0.12's main change is the API, which now reads like a Cocoa API: every
public header says which pointers may be nil, names follow Apple's
guidelines, and string APIs report errors the same way everywhere. Old
spellings still compile and warn, naming their replacement; they go away
two minor releases later. For earlier changes, see
[migration-0.11.md](migration-0.11.md).

Layout results only change where 0.11 ignored or refused something:
a `<button>` styled with a background or `border-radius` now draws them
and sizes to its title, `line-height`, `letter-spacing` and
`font-style` now apply, `<span>` and structural pseudo-classes
(`:first-child`, `:nth-child()`...) now load instead of failing. See
CHANGELOG.md for each.

## What may stop compiling

| Change | If your code did this | Do this |
|---|---|---|
| `TRStyle`'s instance variables and `TRStyleStorage` left TRStyle.h (they were documented as internal) | read `style->_s` or a grid ivar | use TRStyle's properties, or `cssText` |
| `+[TRBoxView setAnimationTimeOverride:]` and `-stepLayoutAnimation` moved to `TRBoxView+Testing.h` | called them (tests) | `#import <Trellis/TRBoxView+Testing.h>` |
| Nullability annotations | passed `nil` where a header now says non-null | clang warns (`-Wnonnull`); pass a value, or check the header for the nullable variant |

## Renamed (old names deprecated)

| 0.11 | 0.12 |
|---|---|
| `-[TRStyle setValue:forProperty:error:]` | `-setCSSValue:forProperty:error:` |
| `-[TRStyle setMargin:]`, `-setPadding:`, `-setGap:` | `-setMarginForAllEdges:`, `-setPaddingForAllEdges:`, `-setRowAndColumnGap:` |
| `-[TRStyle declarationString]` | `cssText` |
| `+[TRStyle styleWithDeclarations:]` | `+styleWithDeclarations:error:` |
| `TRVirtualScrollNearest`, `...Top`, `...Center`, `...Bottom` | `TRVirtualScrollPositionNearest`, `...Top`, `...Center`, `...Bottom` |
| `-[TRVirtualBox focusItemAtIndex:last:]` | `-focusFirstKeyViewOfItemAtIndex:`, `-focusLastKeyViewOfItemAtIndex:` |
| `-[TRVirtualLayout isMeasured:]` | `-isItemMeasured:` |
| `-[TRVirtualLayout anchor:afterInsertAt:count:]`, `...afterRemoveAt:count:` | `-anchorByAdjustingAnchor:forInsertionAtIndex:count:`, `...forRemovalAtIndex:count:` |
| `-[TRVirtualLayout init]` | `-initWithMode:` (designated) |
| `TRSplitView.autosave` | `paneSizesAutosaveName` (markup is still `autosave=`) |
| `TRSetTabIndex(v, n)`, `TRTabIndex(v)` | `v.tr_tabIndex` |
| `TRSetAccessibilityLabel(v, s)`, `TRAccessibilityLabel(v)` | `v.tr_accessibilityLabel` |
| `TRSetAccessibilityTitleView(v, t)`, `TRAccessibilityTitleView(v)` | `v.tr_accessibilityTitleView` |
| `TRSetAccessibilityRole(v, r)`, `TRAccessibilityRole(v)` | `v.tr_accessibilityRole` (`TRAccessibilityRoleGroup`, `...None`) |
| `TRSetEnabled(v, b)` | `[v tr_setControlsEnabled: b]` |
| `TRApplyLeafStyle(v, d)` | `[v tr_applyLeafStyle: d]` |

Most of these are mechanical. A first pass with sed (check the diff):

```sh
sed -i -E \
  -e 's/setValue:([^]]*)forProperty:/setCSSValue:\1forProperty:/g' \
  -e 's/\bdeclarationString\b/cssText/g' \
  -e 's/\bTRVirtualScroll(Nearest|Top|Center|Bottom)\b/TRVirtualScrollPosition\1/g' \
  -e 's/\bisMeasured:/isItemMeasured:/g' \
  -e 's/TRTabIndex\(([^()]+)\)/[\1 tr_tabIndex]/g' \
  your-sources.m
```

## Added

- `TRDefines.h`: `TR_ASSUME_NONNULL_BEGIN/END`, `TR_DEPRECATED`,
  `TR_UNAVAILABLE`, `TR_MAIN_THREAD`, `TR_SWIFT_NAME`, `TR_EXTERN`
  (GNUstep's `NS_ASSUME_NONNULL_BEGIN` and `NS_UNAVAILABLE` expand to
  nothing, so Trellis uses its own).
- Every public header is annotated for nullability and generics; C
  functions are `extern "C"` under C++; TRBoxView, TRVirtualBox and
  TRSplitView are main-actor in Swift.
- Error codes: `TRStyleErrorCode` (including `TRStyleErrorNotASubview`) and
  `TRMarkupErrorCode`, the values Trellis has always used.
- `TRBoxView`: `-setStyleDeclarations:error:`, `...forSubview:error:`,
  `-addConditionalStyle:when:error:`, `...forSubview:error:`. The short
  forms still raise: use them for styles written in code.
- `NSView (Trellis)`: `tr_tabIndex`, `tr_accessibilityLabel`,
  `tr_accessibilityTitleView`, `tr_accessibilityRole`,
  `-tr_setControlsEnabled:`, `-tr_applyLeafStyle:`.
- `TRLintFindings()` and `TRLintFinding` (typed lint results;
  `TRLintFrameTree` stays as the JSON form).
- `TRLoaderOwner`, a protocol for `-trellisDidReload:`.
- `+[TRNode nodeWithDeclarations:error:]` and `-[TRBoxView
  addSubview:style:error:]`, completing the rule that every CSS-taking
  call has an `...error:` form (docs/api.md, "Errors").
- Thread safety: the engine's process-wide tables (interned min()/max()
  expressions, the built-in `--tr-` tokens) are synchronized, so documents
  parse and node trees lay out on any thread, one tree at a time.
  `TRLoader` is main-thread only, like the views it builds.
- Layout and loading: `needsTrellisLayout`,
  `-setNeedsTrellisLayout`, `-layoutTrellisIfNeeded` (AppKit's
  needsLayout pattern), `+[TRLoader loadFile:owner:completionHandler:]`
  (parses and decodes images off the main thread), and
  `-[TRNode subtreeUnchangedInLastLayout]`. Behaviour: setting a tab
  index now schedules a layout (the Tab order is no longer rebuilt on
  every pass, so it waits for a scheduled one); a missing file now
  gives an error on GNUstep too.
- Properties for existing getters (same selectors): `rootBox`,
  `inheritedLayoutDirection`, `animatingLayout`, `reducesMotion` (class),
  `hotReloadEnabled` (class), `visibleItemViews`, `dividerPositions`,
  `plainText`.

Build with `-Wdeprecated-declarations` (on by default) and work through
the warnings; each names its replacement.

## Review status

The Phase B commits on draft/api-0.12, in order: 0bfbfd2 (TRDefines.h,
nullability, generics), 3d7a572 (TRStyle internals out of the header,
error codes), a70cee0 (TRStyle renames), 8f48885 (TRBoxView error forms,
renames, properties), a9b40d6 (NSView (Trellis)), e681e94
(TRLintFinding), d403d7f (test hooks, TRLoaderOwner, this note),
1e8a436 (threading and error contract).

Compatibility is tested, not assumed: Tests/View/api-compat.m (APICOMPAT)
calls every deprecated name and checks it behaves like its replacement;
LOGICALSTYLE and A11Y do the same for the TRStyle and accessibility
renames. The only source breaks are the two in "What may stop
compiling".

Checked so far:
- Linux: make check, check-gui, check-reference, check-migration and
  parity pass at 1e8a436.
- macOS: d403d7f builds with 0 warnings with Apple clang 17, passes check
  and check-view (22/22), and Swift 6.1 imports the annotations as
  intended (TRBoxView @MainActor, `trellisTabIndex`,
  `TRVirtualScrollPosition.top`, `try style.setCSSValue(_:forProperty:)`).
- macOS at 1e8a436/c6cdc4e (arm64): check, check-view 23/23 with
  APICOMPAT (its four-thread part passed 21 runs under zombies), TRLoader
  main-actor and `try TRNode(declarations:)` verified in Swift 6.1.

Swift names of the error forms. Their ObjC names would import with the
same Swift names as the short forms, so they carry explicit ones:
`try box.applyStyleDeclarations(_:)`, `applyStyleDeclarations(_:forSubview:)`,
`applyConditionalStyle(_:when:[forSubview:])` and
`addSubview(_:validatingStyle:)`; the deprecated `+styleWithDeclarations:`
(no error) is not imported, so `try TRStyle(declarations:)` is the
throwing one. Verified on macOS at 521488c (Swift 6.1.2, Swift 6 mode):
all five import as `throws`, the short forms keep their names, the old
`addSubview(_:style:error:)` spelling gets a rename fix-it, and the gui
build has 0 warnings.

Nothing is left to check on macOS for Phase B.

Phase C (898b017 to 724c6cb, docs d8fa4e9) passed on macOS at d8fa4e9
(trellis-conformance, mac-02 arm64): 0 build warnings; make check,
check-html-parity (R1 to R6 match, B3 known), check-view 25/25 under
NSZombieEnabled (APPLYSKIP, TEMPLATECOMPILE, ASYNCLOAD, REPAINT with the
needsTrellisLayout checks), check-reference, check-migration,
check-importers and check-preview. gui-bench medians of 7, 9c2a6a8 ->
d8fa4e9: a pass with nothing changed 0.477 -> 0.109 ms, resize 6.75 ->
5.87 ms with 73.5 -> 61.7 draws per step, the rest unchanged.
