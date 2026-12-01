# Phase D: layout off the main thread, cached painting (working note)

Status: in progress on draft/phase-d (from v0.12.0). Not an API promise.

Goal: a live-resize step under 4 ms on Linux (GNUstep) for the
trellis-gui-bench cards scenario (40 cards, 320 labels), without
changing any layout result. macOS reaches the same code paths.

## Where a resize step goes (v0.12.0, Linux, trellis-gui-bench)

| part | ms per step |
|---|---|
| whole step | 4.7-5.3 |
| -layoutTrellis | 1.6-2.1 (engine 1.3, applying frames 0.5, signatures 0.15) |
| label -drawRect: (320 NSTextFields) | 1.35-1.45 |
| box -drawRect: (201 boxes) | 0.5 |
| the rest (GNUstep's window, backing store, flush) | about 1.2 |

Keys: `cards.resize_layout_ms`, `cards.resize_boxdraw_ms`,
`cards.resize_labeldraw_ms` (c9e1a50).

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
     worth having, NSImage-based, but it can't reach 4 ms on its own;
     item 2 carries the target.
2. **Engine off the main thread.** The engine is already thread-safe per
   tree (0.12). What stops it is leaf measurement, which asks NSCell on
   the main thread. Plan: a background pass whose measure callbacks answer
   only from TRTextMeasureCache data (natural size, spans), which is plain
   data; any miss abandons the pass and the main thread lays out as today.
   The main thread then only applies frames. The tree is not touched by
   the main thread while a pass runs (it waits at the next mutation).
   - On GNUstep a resize displays synchronously inside -setContentSize:,
     so the gain is the overlap with the window's own work, not a skipped
     frame: measure that overlap before building the scheduler.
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
