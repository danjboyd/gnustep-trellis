# Moving from 0.11 to 0.12 (draft)

0.12 changes no layout. It makes the API read like a Cocoa API: every
public header says which pointers may be nil, names follow Apple's
guidelines, and string APIs report errors the same way everywhere. Old
spellings still compile and warn, naming their replacement; they go away
two minor releases later. For earlier changes, see
[migration-0.11.md](migration-0.11.md).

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
- Properties for existing getters (same selectors): `rootBox`,
  `inheritedLayoutDirection`, `animatingLayout`, `reducesMotion` (class),
  `hotReloadEnabled` (class), `visibleItemViews`, `dividerPositions`,
  `plainText`.

Build with `-Wdeprecated-declarations` (on by default) and work through
the warnings; each names its replacement.
