# Known issues

## GNUstep (libs-gui)

- **`-[NSCell cellSizeForBounds:]` ignores the width.** It is a stub that
  returns `-cellSize` (libs-gui `Source/NSCell.m:2002`, `// TODO: Resize the
  text to fit`, master 662f890). Trellis measures wrapping text with
  `-[NSAttributedString boundingRectWithSize:options:]` plus the cell's own
  insets instead (`Source/View/TRViewMeasure.m`). Reproducer:
  Tests/Upstream/cellsize-for-bounds.m (plain MRC Objective-C, no blocks;
  prints FAIL against the libs-gui in our toolchain: 286x15 either way). Possibly worth an upstream issue, filed through
  upstream.propose. Nothing has been filed.
- **`NSSliderCell` has no `-cellSize`,** so it inherits NSCell's border-only
  {8, 4} and a slider would get a 4pt-tall frame. Trellis floors a slider's
  cross axis at Cocoa's regular thickness (21pt, 26 with tick marks) on
  GNUstep (`TRCellSize` in `Source/View/TRViewMeasure.m`). Before that,
  Gumdrop, which scales its slider art to the frame, drew no slider at all.
  Reproducer: Tests/Upstream/slider-cellsize.m (plain MRC Objective-C;
  prints FAIL: 8x4, knobThickness 0). Possibly worth an upstream issue,
  filed through upstream.propose. Nothing has been filed.
- The two reproducers are written to build with GCC (no ARC, no blocks)
  but haven't been compiled with it yet: this VM's gcc has no Objective-C
  front end (gobjc). Both build and fail as expected with clang.
- **Activating a theme twice in one process can crash** (infinite
  recursion in the Adwaita theme's method overrides). The cause is in
  libs-gui's GSTheme, which records a theme's original methods when the
  bundle loads rather than when it's activated; the theme itself needs no
  change. Patched libs-gui builds that carry the fix don't crash, and a
  fix is being prepared for upstream (link to follow). On libs-gui without
  the fix, TrellisPreview's light/dark switch relaunches the app instead
  of activating the theme again; the relaunch is only needed there.
- **Symbols the UI font lacks can draw as "?"** (▸ ◂ in a button title,
  say). libs-gui substitutes another installed font for a missing glyph
  when it finds one (DejaVu Sans covers these), but on a machine whose
  fonts it doesn't pick, the glyph is lost. Install a font with the
  symbols (DejaVu Sans), or use characters the UI font has.
- **Colour emoji draw as "?" on the X11 backend.** libs-back's cairo
  backend doesn't draw colour bitmap fonts (Noto Color Emoji), even when
  fontconfig finds one, so an emoji (the gallery chat's 👍) shows as "?".
  Not a missing font, and nothing Trellis can fix; use a monochrome symbol
  where it matters. (Arabic also draws unjoined: libs-gui does no shaping.)
- `_NET_WORKAREA` warnings on stderr under bare Xvfb (no window manager)
  are harmless.

- **Text-field cells wrap by default on GNUstep** (Apple's labels don't).
  The loader sets `wraps` explicitly on every label and field, so layout
  and lint behave the same on both platforms.
- **No accessibility API on views.** GNUstep's AppKit declares the
  NSAccessibility protocols, but NSView and the controls implement none of
  the setters (`setAccessibilityLabel:`, `setAccessibilityTitleUIElement:`,
  `setAccessibilityRole:`, `setAccessibilityElement:`), and there's no
  bridge to AT-SPI. Trellis records `a11y-label`, `label-for` and `role`
  (readable with `TRAccessibilityLabel` and friends) and sets them on
  NSAccessibility only where the selectors exist, so they take effect on
  Cocoa today and on GNUstep once libs-gui gains them.
- **A calendar's first weekday is the system locale's** on gnustep-base,
  also after `-setLocale:` with another one: it's read once, when the
  calendar is made. So `<date-picker calendar=>` begins the week as the
  system does, even if its `locale` is set to another in code.
- **NSScanner** on GNUstep doesn't skip leading whitespace when a scan
  fails; Apple's does. Trellis parsers avoid NSScanner for multi-token
  input.
- **gnustep-gui 0.32.0: close a window with a header toolbar before releasing it.**
  NSToolbar's validation center forgets a toolbar window only when it
  closes. A window holding a `<window-header>` with items (it puts up an
  NSToolbar), released without `-close`, leaves a dangling entry. The next
  toolbar window's teardown then retains the freed window, and the app
  crashes or corrupts memory, often at exit. Close windows before dropping
  them (`-close` with `releasedWhenClosed` NO is enough). Fixed in
  gnustep-gui 0.33.0 (`-[GSValidationCenter removeObserver:window:]` walks
  the validation objects instead of their windows).
- **gnustep-gui 0.32.0: don't call `-layoutSubtreeIfNeeded`.** Its constraint
  engine (GSAutoLayoutEngine) corrupts the heap or crashes there, even in a
  window with only plain AppKit views. A Trellis tree doesn't need it: call
  `-layoutTrellis` (or `-layoutTrellisIfNeeded`) on any box, or
  `-adjustSubviews` on a split in a plain parent.

## Trellis

- **Baselines of buttons and pop-ups** are computed by centring the font line box in the bezel (fixed 2026-11-13; it was about 3 px off under Adwaita).
- `display: block` is a column whose children don't flex, not CSS block
  flow: margins don't collapse (see design.md section 4a).
- An abspos box whose containing block is beyond a `position: static`
  parent can lie outside that parent's view, which may clip it.
- Split panes aren't mirrored in rtl: the first pane stays on the left.
- Logical properties assume horizontal writing (`writing-mode` isn't
  supported): inline is left/right, block is top/bottom.
- **Outlets need real properties (since 0.13).** The loader assigns an
  id to the owner only when the owner's class declares an object
  property or object ivar by that name. Answering `-respondsToSelector:`
  for a setter at run time no longer makes an id an outlet. For a
  document whose ids are only names for views (an agent-written screen),
  load with `TRLoadOptions.bindsOutlets = NO`.
