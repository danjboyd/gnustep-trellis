# Right-to-left layout, scale factors and large text

## Right to left

Put `dir="rtl"` on any element; its subtree lays out from the right.
`dir="ltr"` inside turns a part back (a phone number, code).

What Trellis mirrors (GNUstep and macOS alike unless noted):

- rows and the order of children; margins, padding and borders given with
  logical names (`margin-inline-start`, `padding-inline-end`);
- `text-align: start` and `end`, and labels and fields with no
  `text-align`, which go to the right;
- the window header's toolbar items (leading items at the right);
- `<segmented>`, `<view-switcher>` and `<action-bar>`: the first segment
  at the right, rounded on the outside, with the keyboard mark and Tab
  order following;
- check boxes and radio buttons (the box on the right), a button's icon
  beside its title, directional icons (back, chevrons);
- side-by-side `<split>` panes (GNUstep): the first pane at the right
  edge, a folded start pane sliding in from the right, the arrow keys
  moving the divider the way they point. Sizes and `dividerPositions`
  stay in reading order.

In code, read the direction with `-[NSView tr_isRightToLeft]`
(`trellisRightToLeft` in Swift), never `userInterfaceLayoutDirection`:
GNUstep's always says left to right.

Write `start` and `end`, not `left` and `right`: `text-align: left`
stays on the left in right-to-left text. trellis-lint warns about it
(`physical-align`).

**Not mirrored yet:**
- gnustep-gui draws each run of Hebrew or Arabic correctly, but lays the
  runs of a mixed line out left to right (it ignores the paragraph's base
  direction).

A `<scroll>` or virtual list in right-to-left text has its vertical
scroller on the left (gnustep-gui's own layout keeps the theme's side;
Trellis mirrors it). Left to right it stays on the theme's side: the right
in Adwaita and WinUI (the Windows 95 interface style), the left in
gnustep-gui's default NeXT style.

## Scale factors

Trellis lays out in points, and the frames follow GNUstep's
`GSScaleFactor`. check-gui passes at 1x, 1.5x and 2x.

Frames are rounded to whole points at whole scales. At 1.25x and 1.5x whole
points fall between device pixels, so a box rounds its tree to the pixels of
its window instead (`TRNode`'s `pixelScale` and `-setPixelOffsetX:y:`), also
where the box itself starts between two. A frame can then be a fraction of a
point, such as 8.8 at 1.25x. What a label or control measures is rounded up
to whole pixels there, so its text keeps the room it needs. Three things
aren't on that grid: the steps of an animated frame before its last, a
canvas's children and overlays, and frames set outside the layout (a virtual
list's rows, an app's own views).

At 1.5x a scroll view's clip view and scrollers
sit on whole device pixels, and its scroll position stays on them, so
text in it is sharp and a scroll to 400 stays at 400 (gnustep-gui's own
19 pt scroller is 28.5 pixels there, and it rounded each scroll again).
Two checks allow for what a fractional scale can't avoid: a window starts
on a whole pixel, so a popover can sit up to one device pixel off its
anchor; and a tiled trellis-render capture may differ from a whole one in
a few anti-aliased pixels (by 16 levels in 255 at most). At 1x and 2x both
are exact.

To test a layout at a scale, give the app
`-GSScaleFactor 1.5`, or set it in the GNUSTEP_HOME used by
scripts/run-headless.sh.

## Large text

Controls and labels size to their fonts; nothing in Trellis assumes 12pt.
check-gui lays out every dogfood and example screen at an 18pt system
font as well (`-NSFontSize 18`). Fixed track sizes in your own markup,
such as `minmax(150px, 1fr)` holding a single-line label, can still cut
text at large sizes. Run `trellis-render Screen.trellis --lint -NSFontSize 18`
to find them.
