/* A bezelled field that fills its row keeps its right border, at any scale
   (headless; Vault, 0.13.7: at 1.5x a form's fields had no right border,
   and at 2x the toolbar's search field lost a pixel on the right).

   Run once per scale by check-gui (-GSScaleFactor 1, 1.25, 1.5, 2). For
   each root width (integer and fractional), a row holding a field that
   fills it, hosted in a parent exactly that wide:
     FIT  the field's frame ends at or before the root's real width
          (within 0.001 device pixel);
     INK  the field's last device column inside its frame is drawn as an
          unclipped reference draws it: the same field, the same width and
          the same pixel phase, in a root 20pt wider. The reference column
          must differ from the background first (a background pixel alone
          proves nothing); then the two columns must match.
   The same for kind="search". <popup> is printed as an observation only
   (no assertion); NSComboBox has no markup element and is not covered.
   GNUstep only (bitmaps read back from the window, as the scale tests
   do). Prints FIELDEDGE OK, or FIELDEDGE FAIL and exits 1.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(BOOL ok, NSString *what)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

static TRBoxView *Load(NSString *markup)
{
  NSError *err = nil;
  TRBoxView *v = [TRLoader loadDocument: [TRMarkupDocument documentWithString: markup name: @"field-edge.trellis" error: &err]
                                  owner: nil options: nil error: &err];
  if (v == nil)
    printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  return v;
}

/* Mean RGB of device column cx over rows y0..y1 (device pixels, top-down)
   of the window's bitmap. */
static void Column(NSBitmapImageRep *rep, NSInteger cx, NSInteger y0, NSInteger y1, CGFloat rgb[3])
{
  NSInteger n = 0;
  rgb[0] = rgb[1] = rgb[2] = 0;
  for (NSInteger y = y0; y <= y1; y++)
    {
      NSColor *c = [[rep colorAtX: cx y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      rgb[0] += [c redComponent]; rgb[1] += [c greenComponent]; rgb[2] += [c blueComponent];
      n++;
    }
  if (n) { rgb[0] /= n; rgb[1] /= n; rgb[2] /= n; }
}
static CGFloat Dist(const CGFloat a[3], const CGFloat b[3])
{
  return (fabs(a[0] - b[0]) + fabs(a[1] - b[1]) + fabs(a[2] - b[2])) / 3.0;
}

/* The control in `root` whose id is ident. */
static NSView *Find(NSView *v, NSString *ident)
{
  if ([[v identifier] isEqual: ident]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, ident); if (f) return f; }
  return nil;
}

static const CGFloat X0 = 10.25;   /* a fractional pixel phase for both roots */

static void Case(NSWindow *w, NSString *element, NSString *what, CGFloat width, BOOL assert)
{
  NSView *content = [w contentView];
  CGFloat scale = [w backingScaleFactor];
  for (NSView *s in [[content subviews] copy]) [s removeFromSuperview];

  /* Under test: a parent exactly `width` wide (it clips what it holds),
     the root filling it, the control filling the root. */
  NSView *parent = [[NSView alloc] initWithFrame: NSMakeRect(X0, 100, width, 40)];
  TRBoxView *root = Load([NSString stringWithFormat:
    @"<row style=\"flex-grow: 1; background-color: #ffffff\">%@</row>",
    [element stringByReplacingOccurrencesOfString: @"$STYLE" withString: @"flex-grow: 1"]]);
  if (root == nil) { if (assert) gFail++; else printf("obs  %s: did not load\n", [what UTF8String]); return; }
  [root setFrame: [parent bounds]];
  [parent addSubview: root];
  [content addSubview: parent];
  [root layoutSubtreeIfNeeded];
  NSView *ctl = Find(root, @"c");
  if (ctl == nil) { printf("     %s: no control\n", [what UTF8String]); if (assert) gFail++; return; }
  NSRect r = TestRectIn(root, ctl);

  /* The reference: the same control at the same width and pixel phase, in
     a root 20pt wider, so nothing clips its right edge. */
  NSView *rparent = [[NSView alloc] initWithFrame: NSMakeRect(X0, 20, width + 20, 40)];
  TRBoxView *rroot = Load([NSString stringWithFormat:
    @"<row style=\"flex-grow: 1; background-color: #ffffff\">%@</row>",
    [element stringByReplacingOccurrencesOfString: @"$STYLE"
                                       withString: [NSString stringWithFormat: @"flex-grow: 0; flex-shrink: 0; width: %.17gpx", (double)NSWidth(r)]]]);
  if (rroot == nil) { if (assert) gFail++; return; }
  [rroot setFrame: [rparent bounds]];
  [rparent addSubview: rroot];
  [content addSubview: rparent];
  [rroot layoutSubtreeIfNeeded];
  NSView *rctl = Find(rroot, @"c");
  if (rctl == nil) { printf("     %s: no reference control\n", [what UTF8String]); if (assert) gFail++; return; }
  NSRect rr = TestRectIn(rroot, rctl);

  [content display];
  NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect: [content bounds]];
  [content cacheDisplayInRect: [content bounds] toBitmapImageRep: rep];
  CGFloat k = [rep pixelsWide] / NSWidth([content bounds]);

  /* Device columns: the last one inside each control's right edge; rows:
     the middle half of each control (top-down in the bitmap). */
  NSRect inWin = [ctl convertRect: [ctl bounds] toView: content];
  NSRect rinWin = [rctl convertRect: [rctl bounds] toView: content];
  NSInteger cx = (NSInteger)ceil(NSMaxX(inWin) * k - 0.0005) - 1;
  NSInteger rcx = (NSInteger)ceil(NSMaxX(rinWin) * k - 0.0005) - 1;
  NSInteger H = [rep pixelsHigh];
  NSInteger y0 = H - (NSInteger)((NSMaxY(inWin) - NSHeight(inWin) / 4) * k), y1 = H - 1 - (NSInteger)((NSMinY(inWin) + NSHeight(inWin) / 4) * k);
  NSInteger ry0 = H - (NSInteger)((NSMaxY(rinWin) - NSHeight(rinWin) / 4) * k), ry1 = H - 1 - (NSInteger)((NSMinY(rinWin) + NSHeight(rinWin) / 4) * k);
  NSInteger bx = (NSInteger)floor((X0 - 4) * k);   /* the window's background, left of both roots */
  CGFloat ink[3], ref[3], bg[3];
  Column(rep, cx, y0, y1, ink);
  Column(rep, rcx, ry0, ry1, ref);
  Column(rep, bx, ry0, ry1, bg);

  NSString *tag = [NSString stringWithFormat: @"%@ at %gx, root %.17g", what, scale, (double)width];
  printf("     %s: frame ends at %.17g (reference %.17g); columns %ld / %ld; ink %.3f %.3f %.3f, reference %.3f %.3f %.3f, background %.3f %.3f %.3f\n",
         [tag UTF8String], (double)NSMaxX(r), (double)NSMaxX(rr), (long)cx, (long)rcx,
         ink[0], ink[1], ink[2], ref[0], ref[1], ref[2], bg[0], bg[1], bg[2]);
  if (!assert)
    {
      printf("obs  %s: ink matches the reference %d\n", [tag UTF8String], Dist(ink, ref) <= 0.08);
      return;
    }
  Expect(NSMaxX(r) <= width + 0.001 / scale, [NSString stringWithFormat: @"FIT %@: the frame ends inside the root", tag]);
  if (Dist(ref, bg) < 0.15)
    {
      Expect(NO, [NSString stringWithFormat: @"INK %@: the reference column is not ink (no evidence either way)", tag]);
      return;
    }
  Expect(Dist(ink, ref) <= 0.08, [NSString stringWithFormat: @"INK %@: the last column inside the frame is drawn as the reference's", tag]);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 640, 180)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setBackgroundColor: [NSColor whiteColor]];
      [w orderFront: nil];
      printf("     scale %g\n", [w backingScaleFactor]);
      CGFloat widths[] = { 493, 494, 493.5, 217.5, 217.25 };
      for (size_t i = 0; i < sizeof widths / sizeof widths[0]; i++)
        {
          Case(w, @"<field id=\"c\" no-outlet=\"yes\" style=\"$STYLE\"/>", @"field", widths[i], YES);
          Case(w, @"<field id=\"c\" no-outlet=\"yes\" kind=\"search\" style=\"$STYLE\"/>", @"search field", widths[i], YES);
          Case(w, @"<popup id=\"c\" no-outlet=\"yes\" items=\"One, Two\" style=\"$STYLE\"/>", @"popup", widths[i], NO);
        }
      printf(gFail ? "FIELDEDGE FAIL (%d)\n" : "FIELDEDGE OK\n", gFail);
      fflush(stdout);
      return gFail ? 1 : 0;
    }
}
