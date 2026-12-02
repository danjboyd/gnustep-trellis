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

## Display overhead, isolated (f65587d, Linux)

What redraws in a resize step (counted by depth in trellis-gui-bench,
local hooks):
- the root once;
- 14.8 of the 40 cards;
- their 58.9 rows;
- 117.8 of the 320 labels.

GNUstep already redraws only the views whose frames changed. So the
per-view work isn't a whole-window repaint, and there is nothing to skip
at that level.

**Redundant work found in Trellis's own box drawing.** A card cost 27 us
per draw, and a row with nothing to paint cost 2 us. -drawBoxInRect:
redid its CSS work on every draw:
- it built 8 dictionary keys with -stringWithFormat:
  (`border-left-color`...);
- it lowercased `border-style`;
- it parsed the background and border colours from their CSS text
  (trim, lowercase, hex) each time.

**Experiment** (local; not committed). The patch is
~/handoff/phase-d/phase-d-paintcache.patch, 28 lines in TRBoxView.m:
- static key arrays;
- `border-style` lowercased once per draw;
- a parsed-colour cache keyed by the CSS text, kept only for `#hex` and
  `rgb()` forms. Those are pure functions of their text. System colours
  (`canvas`, `accentcolor`...) are still looked up on every draw, because
  they follow the appearance and theme.

**Before/after,** gui-bench median of 7, base f65587d and the patch
alternating. The host was busier than in the earlier table, so compare
the columns, not the absolute times:

| key | before | after |
|---|---|---|
| cards.resize_boxdraw_ms | 0.527 | **0.378** (-28%) |
| cards.resize_ms | 5.326 | 5.183 (-0.14, within noise) |
| cards.resize_labeldraw_ms | 1.467 | 1.485 |
| cards.resize_layout_ms | 1.848 | 1.914 |
| cards.first_ms | 4.746 | 4.316 |
| cards.resize_draws | 74.693 | 74.693 |
| list.scroll_ms | 0.903 | 0.866 |

In the local depth breakdown, a card went from 27 to 19 us and a row
from 2.0 to 0.6 us. What's left of a card's time is the rounded fill
and border stroke in cairo.

**Repaint correctness, with the patch:**
- make check: 204/204 engine, conformance 4051/4051.
- check-gui: every check OK, including REPAINT, BOXPAINT, APPEARANCE
  (light and dark), RICHTEXT and APPLYSKIP.
- check-reference: OK. check-html-parity: OK.
- trellis-render PNGs at 900 px in light and dark: byte-identical before
  and after for 22 renders (11 dogfood screens x 2 appearances).
  dogfood/work/Work.trellis didn't render on either build, because
  NSBitmapImageRep's initWithFocusedViewRect: fails. That is an existing
  problem, unrelated to this change.

**Conclusion:**
- **Worth landing:** the box-drawing fix is safe and worth about
  0.15 ms per step. It goes in as its own commit with a BOXPAINT case
  that changes a system colour's appearance between draws, and a macOS
  run.
- **Not a Trellis cost:** the remaining per-view gap, about 0.7 ms
  between -drawRect: calls, is libs-gui's display machinery (lockFocus,
  clipping, gstate) for the ~190 views that redraw.
- **What would reduce it inside Trellis:** fewer NSViews, for example
  boxes drawing their plain labels themselves instead of hosting
  NSTextFields. That changes the view tree apps see, so it needs its own
  design and API review first.
- **Label text:** still 1.4 ms, served by the NSImage cache (item 1).

**Validation of the patch (goal 1159, 69d384e):**
- **The exact patch:** ~/handoff/phase-d/phase-d-paintcache.patch, sha256
  4bda9aef9d9be167..., which is 28 added and 6 removed lines in
  Source/View/TRBoxView.m. It applies cleanly to f65587d and 69d384e. It
  isn't committed.
- **The new BOXPAINT case** (69d384e, committed: it guards the old code
  as well as the new) has 9 checks:
  - two boxes sharing a colour text;
  - an upper-case spelling;
  - a restyle to a new colour, while a box with the old text keeps it;
  - rgb() after hex;
  - going back to a colour text already cached;
  - a border colour, and a per-side border colour change;
  - `canvas` following a system colour change between draws. On GNUstep
    this is the System colour list plus NSSystemColorsDidChangeNotification;
    on Cocoa, Aqua to DarkAqua and back.
- **Mutation checks:**
  - A cache keyed wrongly (by the text's length) fails 15 BOXPAINT checks.
  - A cache that also stores system colour names passes. Their NSColor
    objects resolve dynamically on both platforms, so freezing the object
    doesn't freeze the colour. The text-form limit in the patch is
    therefore a precaution that the test can't demonstrate.
- **Linux checks with the patch:** check-gui reports APPEARANCE OK
  (Adwaita light and dark, every screen with no low-contrast finding),
  BOXPAINT OK (all 9 new checks), REPAINT OK and PREVIEWEXPORT OK, and
  the whole of check-gui passes. Running Tests/View/appearance.sh by hand
  outside make fails to load the libraries (rc 127); run it through
  `make check-gui`.
- **macOS** (trellis-conformance, mac-02 arm64, at 6f84ba5 and at
  e56a36f without the cache): 0 build warnings, make check 4051/4051 and
  engine 204/204, BOXPAINT OK in 10 of 10 runs under NSZombieEnabled both
  ways. The canvas check reads 1.00 under Aqua and 0.12 under DarkAqua,
  then back, every run.
- **Not checked yet:** Windows.

**Limits of the benchmark result:**
- **One scenario:** trellis-gui-bench cards, which has 40 cards with a
  solid hex background, 1 px hex border and 4 px radius, in a borderless
  window on Xvfb. Boxes with system colours or no paint gain less; boxes
  with many per-side borders gain more.
- **Linux only,** on a shared host under other agents' load. The whole
  step moved 0.3-0.6 ms between sessions, more than the 0.15 ms gain, so
  the resize total can't show the change. Only the box-draw key, which
  times the changed code, does: 0.527 -> 0.378 ms, median of 7 runs,
  alternating.
- **The cache** is process-wide, main-thread only (like drawing), and
  stops adding entries at 1,024. An app with more distinct colour texts
  falls back to parsing for the extras. That is correct, just slower.
- **The decision:** worth landing for the code-quality reason, since it
  stops formatting strings during drawRect:, but it won't move the 4 ms
  target on its own. Landed (6f84ba5) after the macOS run of BOXPAINT passed.

## Label image cache: measured, dropped (2026-12-02)

Built and measured, not landed: a GNUstep text-field cell (loader labels
and the bench's labels) that draws a label's text once into an NSImage
(-lockFocus, so GNUstep keeps a backend surface) and draws the image
while string, font, colour, alignment, enabled, highlight, height and the
system colour generation are unchanged; a left-aligned label whose text
fits (single-line, or wrapping but fitting on one line) used "fits" in
place of its width. Pixels were identical to a direct draw.

Inside trellis-gui-bench (cards resize, 7 alternating runs):

| | per call | share of label draws |
|---|---|---|
| cache hit (image draw) | 4.3 us | 73% |
| truncated label (text, can't be cached) | 18.4 us | 26% |
| image built (miss) | (first draws) | 1.7% |

- A hit costs about what drawing a short label's text costs here (~5 us);
  the earlier 1.8 us figure came from a micro-benchmark outside a real
  frame pass. Label draw per step: 1.37 ms without the cache, 1.40-1.46
  ms with it. No gain on GNUstep, so the cache stays out (patches in the
  handoff notes).
- The real cost is truncation: about 60% of label drawing time in this
  bench goes to truncated labels at 18 us each. libs-gui's
  -[NSCell _resizeAttributedString:forRect:] cuts one character at a time
  and re-measures the whole string (-size, ~4 us) after each cut, plus two
  full-string -size calls around it. A layout of the string once, then a
  lookup in its glyph positions, would make a truncated draw cost about as
  much as an untruncated one. That is an upstream (libs-gui) change:
  candidate for upstream.propose, with a test, after the GCC check.
- Prototyped outside libs-gui (copy of its tail truncation against
  alternatives; 10 strings incl. ligatures, combining marks, Cyrillic,
  Arabic, CJK; 4 fonts; plain and mixed-attribute runs; every 3 px):
  - one text layout, prefix widths from glyph positions: 18.1 vs 23.9 us
    per call, but 106 of 8,198 results differ (a cut inside an fi/ffl
    ligature maps to the ligature glyph): not exact, rejected;
  - the same search with a better first guess (the proportional cut
    also makes room for the ellipsis, then steps to the exact boundary):
    0 of 8,198 differ, 5.2 measurements against 6.2, 18.1 vs 20.9 us:
    about 0.1 ms per resize step in the bench.
  - The truncation needs several full-string measurements whatever the
    search; a large win needs either cheaper measuring (not exact with
    ligatures) or remembering each label's last cut point (new state in
    NSCell, an ABI change upstream). Neither is worth an upstream patch
    for 0.1-0.3 ms. Prototype: handoff notes (trunc-prototype.m).
- macOS is untouched: its label drawing goes through layers already.

## Items, in the order they pay off

1. **Cached label painting** (measured and dropped on GNUstep: see
   "Label image cache" above; the cost is truncation in libs-gui). Draw a label's text once into a bitmap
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
   instead of queueing every size. Design and evidence below ("Frame-
   budget scheduler"); implementation waits on that evidence.
4. **Typed style API.** Typed setters (`TRLength`, `TRColor` values) next
   to the CSS-string ones, so code-built styles skip parsing. Independent
   of 1-3; last because it doesn't move the resize number.

## Frame-budget scheduler: design and evidence (2026-12-02)

**Today.** Any change (style, subview added or removed, hidden flag,
`-invalidateSubview:`) schedules one layout for the next run-loop turn
(-performSelector:target:argument:order:modes: in the default, modal and
event-tracking modes). Changes in one turn coalesce; changes in separate
turns (timers, network callbacks, one per event) each get a layout. A
burst of updates arriving a few ms apart therefore lays the tree out far
more often than the screen can show.

**Benchmark scenario** (trellis-gui-bench `burst.*`, added here): the
cards screen; 120 label text changes 2 ms apart (each followed by
-invalidateSubview:, as app code does), a 60 Hz frame tick that draws
(-displayIfNeeded, as a display link would) and a 5 ms probe timer
standing in for input events. Mode `turn` is today's scheduling; mode
`frame` emulates a frame-budget scheduler in the bench (the change
cancels the scheduled layout; the tick lays out once, then draws).
Keys: layouts, main-thread busy time, ticks late by more than half a
frame, worst tick lateness, worst probe lateness, and the time from the
last update to the frame that shows it. Linux, 2 runs each:

| cards | mode | layouts | busy ms | late ticks | worst tick ms | worst input ms | last shown ms |
|---|---|---|---|---|---|---|---|
| 40 | turn | 120 | 43-54 | 0 | 1.1-1.5 | 1.8-2.0 | 9.7-10.7 |
| 40 | frame | 15 | 24.2-24.7 | 0 | 1.0-1.5 | 2.4-4.2 | 5.6-7.6 |
| 150 | turn | 120 | 141-149 | 0 | 1.8-2.5 | 2.9-4.8 | 6.3-10.3 |
| 150 | frame | 16 | 42-57 | 0 | 1.0-1.1 | 2.3-5.7 | 6.4-16.8 |
| 400 | turn | 120 | 386-387 | 1 | 8.6-9.3 | 8.9-12.2 | 9.2-10.4 |
| 400 | frame | 21-24 | 146-210 | 0 | 1.1-1.8 | 7.4-13.2 | 12.4-14.0 |

**What it shows.**
- Coalescing to the frame halves the main thread's work during a burst
  at every size (−45% to −70%), because 120 layouts become one per frame.
- Missed frames only appear once the per-update layouts add up to more
  than the frame budget: at 400 cards (386 ms of work in a 240 ms burst)
  ticks run up to 9 ms late; with frame coalescing none do. At 40-150
  cards neither mode misses a frame on this machine.
- Input latency does not improve: what an input event waits for is the
  one layout block in front of it, and a 400-card layout is a block of
  several ms either way. A scheduler doesn't shorten a layout; background
  layout (item 2) is what would.
- Latency to show the last change stays within one frame either way.

So the scheduler is worth building for bursty apps with large trees
(dashboards, mail lists with live updates), but it is not the route to
the resize target, and it should not delay a lone change.

**Design (pending implementation).**
- **Adaptive, not a fixed frame clock.** The first change after the tree
  last drew schedules a layout for the next run-loop turn, as today, so a
  single change shows as soon as now. A change that arrives within one
  frame interval (1/60 s, or the screen's refresh) of the last layout is
  coalesced: the layout is moved to that frame's deadline (a timer at
  last layout + interval, in the same run-loop modes). Live resize is
  unchanged (-setFrameSize: lays out synchronously).
- **Guarantees kept.**
  - `-layoutTrellis` and `-layoutTrellisIfNeeded` stay synchronous: a
    pending, deferred layout runs at once, so code that reads frames
    right after a change (as documented) still sees them.
  - **Nothing draws stale.** The root runs a pending layout before the
    window draws it: `-viewWillDraw` on the root (Cocoa) and the same
    hook in GNUstep's -displayIfNeeded path; a deferred layout is never
    skipped by a draw.
  - **Input sees current frames.** A pending layout runs before hit
    testing (`-hitTest:` on the root box) and before the key-view loop is
    walked, so a click or Tab during a burst lands on what the user sees.
  - Event tracking (a slider drag, an open menu) keeps working: the
    deadline timer is in the tracking modes too.
  - Animations (CSS transitions) start from the coalesced layout, as now.
- **Off switch.** A class property (`TRBoxView.coalescesLayoutToFrames`,
  default YES once it lands; NO restores today's per-turn layout) and an
  environment variable for comparisons.

**What must pass before it lands.**
- `burst.*` at 400 cards: 0 late ticks and busy time down at least 40%;
  at 40 cards, `cards.text_ms`, `cards.restyle_ms` and
  `burst.turn.last_shown_ms` (lone changes) no worse (median of 7,
  alternating).
- A view test (SCHEDULE): during a burst, `-layoutTrellisIfNeeded` gives
  current frames; a click through `-hitTest:` hits the view at its new
  place; a draw never shows a frame older than the last change before
  it; a lone change lays out on the next turn.
- check-gui, check-view (macOS) and the RESIZEFRESH/APPLYSKIP family
  unchanged.

### Draft implementation, measured (2026-12-02)

`TRBoxView.coalescesLayoutToFrames` (default YES; `TRELLIS_FRAME_COALESCE=0`
turns it off) on draft/phase-d. A change within one frame of the root's
last layout is moved to that frame's deadline (performSelector afterDelay
in the layout's run-loop modes); a lone change still lays out on the next
turn. While deferred the root skips -displayIfNeeded* (GNUstep draws every
window each run-loop turn; flushing the layout before each draw would
defeat coalescing, so the draw waits instead and nothing draws stale);
Cocoa's -viewWillDraw lays out first. -layoutTrellisIfNeeded,
-layoutTrellis, -hitTest: on the root and the key-view loop run a deferred
layout at once; -setFrameSize: (live resize) lays out at once.

The burst scenario now uses the real scheduler, autodisplay (no drawing
on the tick) and real mouse-down/up events through NSApp (hit-testing),
every 100 ms (a fast user). Linux, median of 5 (min-max):

| | 40 turn | 40 frame | 400 turn | 400 frame |
|---|---|---|---|---|
| layouts | 120 | 17 | 120 | 24 (21-32) |
| busy ms | 57.8 | 41.3 | 489 (409-596) | 179 (131-334) |
| late ticks | 0 | 0 | 6 (0-19) | 0 (0-7) |
| worst tick ms | 1.5 | 1.2 | 14.9 | 1.3 (1.1-27.7) |
| mean input ms | 10.1 | 9.9 | 2.6 (0.0-4.8) | 6.7 (0.9-7.0) |
| worst input ms | 17.2 | 17.2 | 6.6 (0.1-17.3) | 17.1 (2.1-17.3) |
| last change shown ms | 0.4 | 9.7 | - | - |
| box draws | 251 | 892 | 15 | 99 |

- **Busy time:** -29% at 40 cards, -63% at 400.
- **Missed frames:** none at 40 either way; at 400 cards the median goes
  from 6 late ticks (worst ~15 ms late) to 0 (one run of 5 had 7).
- **Input latency:** not improved. At 40 cards both modes sit at the same
  ~10 ms (the measuring loop's own floor); at 400 cards the coalesced
  mode is worse in the median and noisy (an event that arrives while a
  deferred layout is due waits for that layout). Needs a better input
  measure before it can be called neutral.
- **Showing a change** in a burst waits up to a frame (median 9.7 ms),
  as designed; a lone change is unaffected (cards.text_ms 0.133 -> 0.124,
  restyle, resize, scroll and page unchanged, 5 alternating runs).
- **Draws go up** (251 -> 892 box draws at 40 cards): GNUstep keeps one
  invalid rectangle per view, so a coalesced layout that moves things in
  distant cards invalidates their union and redraws everything between.
  The busy time includes this and still falls, but a scheduler that
  lands should invalidate per moved view without unions growing (or be
  off on GNUstep for scattered changes).
- **Hit-test flush:** with clicks every 5 ms each click runs the pending
  layout and coalescing mostly goes (120 -> 50 layouts at 40 cards).
  Normal click rates leave it intact.

SCHEDULE (check-gui) covers: lone change next turn, burst deferred and
laid out once, -layoutTrellisIfNeeded current, hit test at the new place,
no drawing while deferred then drawn laid out, live resize at once, and
the off switch. check-gui, make check, reference, parity and migration
pass with it on.

### Follow-ups: redraw union fixed, input measured apart (2026-12-02)

**Redraw union.** Isolated: holding the draw lets a burst's scattered
invalidations reach the root (the first opaque ancestor: rounded cards
aren't opaque) and GNUstep merges them into one rect. Fix: while
deferred, the root keeps invalidated rects apart (up to 48, then union)
and, after the layout, merges only rects that contain or mostly overlap
each other and draws each on its own. Box draws at 40 cards: 892 -> 267
(today's per-turn layout: 251). SCHEDULE checks pixels after a scattered
burst against a full redraw (0 differ; dropping the held rects makes
288 differ).

**Input latency, apart from the bench's event polling.** A 1 ms probe
timer's lateness (how long an input event arriving then would wait for
the main thread) and the time spent handling each click (hit-testing
runs a deferred layout first). 7 runs per cell, median [min-max]:

| clicks / cards | | layouts | busy ms | late ticks | worst tick ms | wait p50 ms | wait p95 ms | wait max ms | click mean ms | click max ms |
|---|---|---|---|---|---|---|---|---|---|---|
| 100 ms / 40 | turn | 120 | 52.7 [50-70] | 0 [0-0] | 1.4 | 0.66 | 1.25 | 1.9 [1.7-10.3] | 0.45 | 1.5 |
| | frame | 16 | 40.3 [31-47] | 0 [0-0] | 1.1 | 0.57 | 1.06 | 3.8 [2.7-4.4] | 0.87 | 2.0 |
| 100 ms / 400 | turn | 120 | 449 [404-582] | 3 [0-12] | 13.3 [7.9-18.4] | 0.91 | 6.7 | 16.9 [8.0-18.8] | 0.51 | 1.4 |
| | frame | 25 [21-27] | 206 [125-228] | 0 [0-0] | 1.1 [1.0-3.5] | 0.57 | 6.4 | 13.1 [9.0-14.1] | 5.0 [3.0-6.8] | 8.2 [4.8-12.2] |
| 5 ms / 40 | turn | 120 | 53.4 | 0 | 1.3 | 0.68 | 1.31 | 2.2 | 0.11 | 1.2 |
| | frame | 50 | 44.9 | 0 | 1.6 | 0.60 | 1.09 | 2.3 | 0.43 | 1.9 |
| 5 ms / 400 | turn | 120 | 397 [365-431] | 0 [0-3] | 6.8 | 0.86 | 6.3 | 8.9 | 0.17 | 1.3 |
| | frame | 79 [69-93] | 309 [247-432] | 0 [0-4] | 7.0 | 0.80 | 4.7 | 8.9 | 2.7 | 7.5 |

- **Missed frames at 400 cards** (100 ms clicks): 3 [0-12] late ticks
  -> 0 [0-0] in all 7 runs; worst tick 13.3 ms -> 1.1 ms.
- **Busy time:** -23% (40), -54% (400).
- **Waiting for the main thread:** about the same or a little better
  (p95 1.25 -> 1.06 ms at 40, 6.7 -> 6.4 at 400); the worst wait is
  higher at 40 (1.9 -> 3.8 ms) and lower at 400 (16.9 -> 13.1 ms).
- **A click during a burst pays for the deferred layout** inside its
  handling: 0.5 -> 5.0 ms mean (8.2 max) at 400 cards. Today that layout
  already ran in an earlier turn. So click response gets up to one
  layout slower while a burst is under way; that is the price of the
  hit-test guarantee.
- **Frequent clicks (every 5 ms)** keep flushing: 79 layouts instead of
  120 at 400 cards, busy -22%, no late ticks either way.

## Rules

- No layout result may change: make check, check-reference and
  check-html-parity are the guard, plus a new check that a cached label's
  pixels equal a fresh draw (light and dark, 1x and 2x).
- Each item lands with its gui-bench numbers (median of 7, old and new
  alternating) and a macOS run by trellis-conformance.
