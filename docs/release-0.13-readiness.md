# Trellis 0.13 readiness (2026-12-04)

A release candidate report for review. Nothing here releases anything:
the 0.13 release, its tag and any main move stay Dan's call, and no
consumer pin was changed by this review.

**Candidate:** draft/0.13-integration 4b26dfc5 (242 commits after
v0.12.1; 111 CHANGELOG entries under Unreleased).

## Verdict

Ready to release after three small items (see "Before release"). No known
regression against v0.12.1; one known gap in coverage (Windows for the
last two merges).

## Compatibility with v0.12.1

Checked against the v0.12.1 tag (details in [migration-0.13.md](migration-0.13.md)):

- Public headers: additions only; the installed header list only grows.
- v0.12.1's own tests against 0.13's libraries: 26/26 view tests, 204/204
  engine cases, isolation and resize-fresh pass.
- v0.12.1's 28 screens: lint clean; 56/56 renders (480 and 900 wide) lay
  out identically; 9 differ in paint, all from the two documented
  border-radius fixes (verified by zoomed crops).
- v0.12.1's renderer hangs on dogfood/work/Work.trellis; 0.13 renders it.

## Test evidence at the candidate

| Platform | Stack | Result | Who |
|---|---|---|---|
| Linux | toolchain gnustep-base 1.31 / gui 0.32 (series) | build, make check, check-gui all OK (every view suite) | gnustep-cssbox, each merge |
| Linux, Adwaita | theme 0762fa9, light and dark, 480/900 | 68/68 renders of the 17 good fixtures, no crash; findings pre-existing | gnustep-cssbox |
| macOS | AppKit | PASS at 5e9ff8a (merged tree) and the ae3a6a6 delta (headless + screen slot) | trellis-conformance |
| Windows | MSYS2 CLANG64, gnustep-base 1.32 / gui 0.33 | builds and renders, 30 renders identical to the day before, at 7474e18 | winuitheme run 47373084108 |
| Windows | App Starter CI (gnustep-cli v0.1.14, base 1.31.1) | 4/4 jobs green at 7474e18 | app-starter-kit run 47378866177 |
| Windows desktop | Server 2025, 125% | three findings, all fixed in the candidate | workforce-winqa via App Starter |

## Fixed during qualification (with failing-first tests)

- Header crash: replacing a content view that held a `<window-header>`
  with commands crashed GNUstep under Adwaita (found rendering App
  Starter's form). header.m.
- Slot frame pass: views in a role's slot kept stale frames (token chips
  nameless, group rows not following resizes, invalid messages hidden).
  roles.m, and resize-fresh now covers the role fixtures.
- Timer pile-up in rarely-run run-loop modes (Mail). runloop-timers.m.
- Negative frames at launch (gnustep-trellis #3). negative-sizes.m.
- Windows build on gnustep-base 1.32 (dispatch.h).
- Thin split divider grab, `<page>` scrolling, textarea Tab, flat button
  title truncation, symbolic icon tint, header button heights.

## Before release

1. **VERSION** still reads 0.12.1 on integration: bump to 0.13.0 in the
   release commit.
2. ~~Windows at the candidate~~: done. winuitheme's MSYS2 CI built and
   rendered 4b26dfc (run 47412731810) and 988f3ae, 0 lint.
3. ~~gnustep-trellis #3 retest~~: done. agent-workforce-windows verified
   0 negative-width warnings on Windows (from 5) and closed the issue.

Since the report: integration moved to 657eb6e (page actions follow the
pack, entry-row-meta switch, split drag coalescing), each macOS-checked
or GNUstep-only. Windows at 657eb6e: winuitheme run 47422042429, clean
build, 0 lint in 36 renders, pixel-identical to 988f3ae; the split drag
change (80918bb) is covered by Linux check-gui only (no interactive drag
on the Windows VM). The only remaining item is the VERSION bump.

## Known gaps (not blocking)

- `<list-row action=>` has no keyboard activation yet (documented).
- Rich text composing (Mail, approved as ask #10729) is not in 0.13; it
  is the next work item and can ship in 0.13.1.
- A collapsed sidebar rail has no role; Mail keeps its own.
- No GCC Objective-C on this host, so upstream patches can't pass
  UPSTREAM_POLICY's GCC check here (none are pending).
