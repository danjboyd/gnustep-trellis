# Phase D: layout off the main thread, cached painting (working note)

Status: in progress on draft/phase-d (from v0.12.0). Not an API promise.
Measured 2026-12-01: background layout is not justified for resize on
GNUstep; the resize target goes through main-thread drawing costs.

Goal: a live-resize step under 4 ms on Linux (GNUstep) for the
trellis-gui-bench cards scenario (40 cards, 320 labels), without
changing any layout result. macOS reaches the same code paths.

## Where a resize step goes (draft/phase-d c92394f, Linux)

trellis-gui-bench, cards scenario, median of 7 runs (min-max), 101 steps
of 8 px each. The engine/apply/measure split and the timestamps came from
local timing hooks in TRBoxView.m that weren't committed. The patch is
kept outside the repo so the run can be repeated.

| part | ms per step |
|---|---|
| whole step | **4.73** (4.38-4.96) |
| -layoutTrellis | 1.65 (1.50-1.75) |
| - engine (TRNode layout) | 1.12 (1.05-1.18) |
| - of which text measurement | 0.035 (`--wrap 0`); 0.33 (`--wrap 1`) |
| - applying frames to views | 0.42 (0.36-0.44) |
| - leaf signatures | 0.11 |
| label -drawRect: (320 NSTextFields) | 1.42 (1.32-1.51) |
| box -drawRect: (201 boxes) | 0.50 (0.47-0.54) |
| the rest | about 1.1 |

Where "the rest" is, from timestamps inside each step:
- **Before layout:** 0.03 ms. Layout starts right away inside
  -setContentSize:, and no window work comes before it.
- **From layout's end to the first draw:** 0.12-0.16 ms.
- **After the last draw:** 0.23-0.31 ms (the flush).
- **The remaining ~0.7 ms** falls between the views' -drawRect: calls.
  It is GNUstep's per-view display work (lockFocus, clipping, the
  background of each of the 521 views).

Text measurement: with `--wrap 0` every one of the 377 measure calls per
step is answered from TRTextMeasureCache. With `--wrap 1`, 41 per step
(of 160 wrapping labels) fall outside a cached span and lay the text out
again.

Keys: `cards.resize_layout_ms`, `cards.resize_boxdraw_ms`,
`cards.resize_labeldraw_ms` (c9e1a50).

## Is layout off the main thread justified? Not for resize on GNUstep.

The engine is 1.12 ms of a 4.73 ms step, so a background engine could
remove at most about 24% of the step, and only if something else ran
while it computed. On GNUstep nothing does:
- the resize is synchronous: layout starts 0.03 ms into
  -setContentSize:;
- applying frames and drawing both need the layout's result;
- nothing independent runs before the layout or alongside it.

A background engine would gain on resize only if a frame were allowed to
show the previous layout while the new one computes. That is a visible
lag, which the 4 ms goal exists to avoid. It still pays where the main
thread is free while layout runs, which is a different scenario:
- a large document loading (+loadFile:owner:completionHandler: already
  parses there);
- several independent roots;
- a data change in a big `<virtual>` list.

The resize target is better served by the main-thread costs:
- per-view display overhead, about 0.7 ms (fewer NSViews, for example a
  box drawing its plain labels itself);
- label text, 1.42 ms (the NSImage cache, item 1, about 0.35 ms at best);
- applying frames, 0.42 ms.

## Items, in the order they pay off

1. **Cached label painting.** Draw a label's text once into a bitmap
   keyed by what its pixels depend on (string and attributes, the size the
   text is laid out at, appearance, backing scale, enabled state), and
   blit it while the key holds. During a resize a label's width changes
   every step, so the key uses the *effective* width: a single-line label
   whose text fits draws the same at any width that holds it, and a
   wrapping label draws the same anywhere in a TRTextMeasureCache span
   (same line breaks). Truncated labels change with width and miss.
   - GNUstep: a Trellis text cell (TRMakeLabel's fields use it; app
     fields opt in) caching an NSImage (see below); macOS: the same cell, or
     layer backing where the app already uses layers.
   - First check, done (bench hack, not committed): an
     NSBitmapImageRep drawn with -drawInRect: costs about 78 us per label
     on GNUstep, 18x the text draw (GNUstep converts the rep every time),
     and building one on a miss is worse. An NSImage drawn after
     -lockFocus (the backend keeps a cached surface) costs about 1.8 us
     against 4.3 us for the text: with every label hitting, label drawing
     went 1.4 -> 0.55 ms but the whole step only 4.8 -> 4.45 ms. With
     truncated labels missing, expect about half that. So caching is
     worth having, NSImage-based, but it can't reach 4 ms on its own.
     Together with fewer views (above) it is the route to the target.
2. **Engine off the main thread: for loads and big data changes, not
   resize** (see the section above). The engine is already thread-safe
   per tree (0.12). What stops it is leaf measurement, which asks NSCell
   on the main thread. Plan: a background pass whose measure callbacks
   answer only from TRTextMeasureCache data (natural size, spans), which
   is plain data. Any miss abandons the pass, and the main thread lays out
   as today. The main thread then only applies frames. It doesn't touch
   the tree while a pass runs; it waits at its next mutation.

   **What must pass before it is integrated:**
   - **Identity:** for every case in check-reference and the dogfood
     screens, at each recorded width, the frames from a background pass
     equal the main-thread frames exactly (a new view check, BGLAYOUT).
     Run it with `--wrap 0` and `--wrap 1`, and with a pass forced to
     miss, so the fallback path runs too.
   - **No AppKit off the main thread:** run the whole of check-gui and
     check-view with TRELLIS_STRICT_MAIN_THREAD=1, plus a measure-callback
     guard that aborts if it reaches NSCell or NSString off the main
     thread. Also run it under TSan on Linux, and under NSZombieEnabled
     on macOS (trellis-conformance).
   - **Races:** a test that mutates styles, text and the subview list
     from the main thread while background passes run (400 changes, the
     APPLYSKIP pattern). It checks that each applied result matches a
     main-thread layout of the same tree state, and that no result from
     an older tree state is applied after a newer change.
   - **The gain is real:** gui-bench gets a scenario where the main thread
     has other work while layout runs: a 10,000-row `<virtual>` data
     reload, and a large document load. The main-thread time must drop
     by at least the engine's share, and cards.resize_ms must not get
     worse (the median of 7, old and new alternating).
3. **Frame-budget scheduler.** Coalesce layout requests to one per frame
   and, during live resize, apply the newest finished background result
   instead of queueing every size.
4. **Typed style API.** Typed setters (`TRLength`, `TRColor` values) next
   to the CSS-string ones, so code-built styles skip parsing. Independent
   of 1-3; last because it doesn't move the resize number.

## Rules

- No layout result may change: make check, check-reference and
  check-html-parity are the guard, plus a new check that a cached label's
  pixels equal a fresh draw (light and dark, 1x and 2x).
- Each item lands with its gui-bench numbers (median of 7, old and new
  alternating) and a macOS run by trellis-conformance.
