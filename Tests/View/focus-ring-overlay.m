/* A focus ring where the theme draws none (headless; cardtable): with the
   keyboard on a bordered button, a segmented control, a slider or an
   action row, a ring (the accent, inside the edge) is laid over it, on
   top in its superview; on a check box or radio button, round its box or
   circle, 1px out, not round the label; a field and a flat button draw their own (no
   overlay); losing focus or the key window removes it. GNUstep only
   (Cocoa draws its own rings). Prints FOCUSOVERLAY OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A snapshot at one pixel per point (nearest), so the checks read the
   same pixels at any scale factor (a 1pt ring is 2 pixels at 2x). */
static NSBitmapImageRep *Grab(NSView *v)
{
  NSRect b = [v bounds];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
  [v cacheDisplayInRect: b toBitmapImageRep: rep];
  NSInteger w = (NSInteger)ceil(NSWidth(b)), h = (NSInteger)ceil(NSHeight(b));
  if ([rep pixelsWide] <= w || w <= 0 || h <= 0) return rep;
  CGFloat sx = (CGFloat)[rep pixelsWide] / w, sy = (CGFloat)[rep pixelsHigh] / h;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
                                                               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                              colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
  NSUInteger px[5];
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      {
        px[0] = px[1] = px[2] = 0; px[3] = 255;
        [rep getPixel: px atX: (NSInteger)((x + 0.5) * sx) y: (NSInteger)((y + 0.5) * sy)];
        if ([rep samplesPerPixel] < 4) px[3] = 255;
        [out setPixel: px atX: x y: y];
      }
  return out;
}

#ifdef GNUSTEP
NSView *TRFocusRingTarget(NSWindow *w);
void TRUpdateFocusRing(NSWindow *w);

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

/* A theme that draws the ring itself, when asked to (gThemeRing): it
   records the view and paints nothing, so no accent shows. */
static BOOL gThemeRing;
static __weak NSView *gThemeRingTarget;
static NSUInteger gThemeRingCalls;
@interface GSTheme (TestFocusRing)
- (BOOL)drawTrellisFocusRingForView:(NSView *)target inFrame:(NSRect)frame view:(NSView *)ringView;
@end
@implementation GSTheme (TestFocusRing)
- (BOOL)drawTrellisFocusRingForView:(NSView *)target inFrame:(NSRect)frame view:(NSView *)ringView
{
  gThemeRingCalls++;
  gThemeRingTarget = target;
  return gThemeRing && NSEqualRects(frame, [ringView bounds]);
}
@end

static BOOL AccentAt(NSBitmapImageRep *rep, NSView *root, NSPoint p)
{
  NSColor *acc = [TRColorFromCSS(@"AccentColor") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSInteger x = (NSInteger)p.x, y = (NSInteger)([root isFlipped] ? p.y : NSHeight([root bounds]) - p.y);
  NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  /* The ring is the accent at 0.6 over whatever is under: bluer than it. */
  return c && acc && [c blueComponent] - [c redComponent] > 0.15 && [acc blueComponent] - [acc redComponent] > 0.15;
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 16px; gap: 12px; align-items: stretch; background-color: #ffffff\">"
        @"<field id=\"field\" no-outlet=\"yes\" value=\"A field\"/>"
        @"<segmented id=\"seg\" no-outlet=\"yes\"><item selected=\"yes\">One</item><item>Two</item></segmented>"
        @"<slider id=\"slide\" no-outlet=\"yes\" min=\"0\" max=\"10\"/>"
        @"<button id=\"btn\" no-outlet=\"yes\">Button</button>"
        @"<button id=\"flat\" no-outlet=\"yes\" bordered=\"no\">Flat</button>"
        @"<column id=\"row\" no-outlet=\"yes\" style=\"padding: 8px\"><label>A row that can be pressed</label></column>"
        @"<checkbox id=\"check\" no-outlet=\"yes\">Requirement</checkbox>"
        @"<radio id=\"radio\" no-outlet=\"yes\">Option</radio>"
        @"</column>" name: @"f.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 360) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 420, 360)];
      [root layoutTrellis];
      [(TRBoxView *)[TRLoader viewWithIdentifier: @"row" inView: root] tr_setClickTarget: nil handler: ^{}];
      [w orderFront: nil];
      for (NSString *ident in @[ @"seg", @"slide", @"btn", @"row" ])
        {
          NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
          [w makeFirstResponder: v];
          [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
          NSView *ring = nil;
          for (NSView *s in [[v superview] subviews]) if ([NSStringFromClass([s class]) isEqualToString: @"TRFocusRingView"]) ring = s;
          [root display];
          NSBitmapImageRep *rep = Grab(root);
          NSRect f = TestRectIn(root, v);
          BOOL drawn = AccentAt(rep, root, NSMakePoint(NSMinX(f) + 1, NSMidY(f)));
          char what[160];
          snprintf(what, sizeof what, "%s focused: a ring over it, on top in its superview, drawn in the accent", [ident UTF8String]);
          /* A segmented control's ring goes round its marked segment
             (0.14: the keyboard moves the mark), the others round the view. */
          NSRect want = [v frame];
          if ([v respondsToSelector: @selector(trellisFocusRingRect)])
            want = [v convertRect: [(TRSegmentedControl *)v trellisFocusRingRect] toView: [v superview]];
          Expect(what, TRFocusRingTarget(w) == v && ring != nil && NSEqualRects([ring frame], want)
                       && [[[v superview] subviews] lastObject] == ring && drawn);
        }
      /* A check box and a radio button (cardtable: Tab to a check box
         showed nothing): the ring round the box or circle the theme drew
         (found here in the window's own picture, unfocused: the first run
         of painted columns from the control's left edge), with a 1px gap
         and the 2px ring outside it; the label has none. */
      for (NSString *ident in @[ @"check", @"radio" ])
        {
          NSButton *v = (NSButton *)[TRLoader viewWithIdentifier: ident inView: root];
          [w makeFirstResponder: nil];
          TRUpdateFocusRing(w);
          [root display];
          NSBitmapImageRep *before = Grab(root);
          NSRect f = TestRectIn(root, v);
          NSInteger top = (NSInteger)([root isFlipped] ? NSMinY(f) : NSHeight([root bounds]) - NSMaxY(f));
          NSInteger x0 = (NSInteger)NSMinX(f), h = (NSInteger)NSHeight(f);
          NSColor *bg = [[before colorAtX: x0 - 6 y: top + h / 2] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          NSInteger minX = -1, maxX = -1, minY = 99999, maxY = -1;
          for (NSInteger x = x0 - 2; x < x0 + 3 * h; x++)
            {
              BOOL painted = NO;
              for (NSInteger y = top - 4; y < top + h + 4; y++)
                {
                  NSColor *c = [[before colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                  if (fabs([c redComponent] - [bg redComponent]) + fabs([c greenComponent] - [bg greenComponent])
                      + fabs([c blueComponent] - [bg blueComponent]) > 0.06)
                    { painted = YES; minY = MIN(minY, y); maxY = MAX(maxY, y); }
                }
              if (painted) { if (minX < 0) minX = x; maxX = x; }
              else if (minX >= 0) break;
            }
          /* The painted box, in root's coordinates. */
          NSRect drawn = NSMakeRect(minX, [root isFlipped] ? minY : NSHeight([root bounds]) - maxY - 1, maxX - minX + 1, maxY - minY + 1);
          [w makeFirstResponder: v];
          [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
          NSView *ring = nil;
          for (NSView *s in [[v superview] subviews]) if ([NSStringFromClass([s class]) isEqualToString: @"TRFocusRingView"]) ring = s;
          [root display];
          NSBitmapImageRep *rep = Grab(root);
          NSRect rr = ring ? TestRectIn(root, ring) : NSZeroRect;
          /* Centred on what was drawn, and 1px gap + 2px ring bigger on
             each side (6), give or take an antialiased edge the window's
             background hides (the default radio's light lower rim). */
          CGFloat gw = NSWidth(rr) - NSWidth(drawn), gh = NSHeight(rr) - NSHeight(drawn);
          BOOL placed = minX >= 0 && fabs(NSMidX(rr) - NSMidX(drawn)) <= 1.5 && fabs(NSMidY(rr) - NSMidY(drawn)) <= 1.5
                     && gw >= 5 - TestPixel() && gw <= 9 + TestPixel() && gh >= 5 - TestPixel() && gh <= 9 + TestPixel();
          /* The picture has a dot per point: where a point isn't a whole
             number of pixels, the 2px side may show in the dot beside. */
          CGFloat px = TestPixel(), y = NSMidY(rr);
          BOOL accent = ring && (AccentAt(rep, root, NSMakePoint(NSMinX(rr) + 1, y)) || AccentAt(rep, root, NSMakePoint(NSMinX(rr) + 1 - px, y)) || AccentAt(rep, root, NSMakePoint(NSMinX(rr) + 1 + px, y)))
                             && (AccentAt(rep, root, NSMakePoint(NSMaxX(rr) - 1, y)) || AccentAt(rep, root, NSMakePoint(NSMaxX(rr) - 1 - px, y)) || AccentAt(rep, root, NSMakePoint(NSMaxX(rr) - 1 + px, y)));
          BOOL labelBare = !AccentAt(rep, root, NSMakePoint(NSMaxX(f) - 1, NSMidY(f)));
          printf("     %s: drawn %s, ring %s\n", [ident UTF8String], [NSStringFromRect(drawn) UTF8String], [NSStringFromRect(rr) UTF8String]);
          char what[200];
          snprintf(what, sizeof what, "%s focused: a ring round the %s the theme drew, 1px out, in the accent; none round the label",
                   [ident UTF8String], [ident isEqualToString: @"radio"] ? "circle" : "box");
          Expect(what, TRFocusRingTarget(w) == v && [[[v superview] subviews] lastObject] == ring && placed && accent && labelBare);
        }
      for (NSString *ident in @[ @"field", @"flat" ])
        {
          NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
          [w makeFirstResponder: v];
          [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
          char what[120];
          snprintf(what, sizeof what, "%s focused: no overlay (it draws its own)", [ident UTF8String]);
          Expect(what, TRFocusRingTarget(w) == nil);
        }
      NSView *btn = [TRLoader viewWithIdentifier: @"btn" inView: root];
      /* A theme that draws its own ring (cromatic-theme): asked first,
         with the focused view; YES and Trellis draws none. */
      {
        gThemeRing = YES;
        gThemeRingCalls = 0;
        [w makeFirstResponder: btn];
        TRUpdateFocusRing(w);
        [root display];
        NSBitmapImageRep *rep = Grab(root);
        NSRect f = TestRectIn(root, btn);
        BOOL accent = AccentAt(rep, root, NSMakePoint(NSMinX(f) + 1, NSMidY(f)));
        Expect("a theme with -drawTrellisFocusRingForView:inFrame:view: draws the ring: asked with the focused view, Trellis draws none",
               gThemeRingCalls > 0 && gThemeRingTarget == btn && !accent);
        /* A flat button draws its ring itself: the theme is asked there
           too, with the button as target and view (cromatic-theme). */
        NSView *flat = [TRLoader viewWithIdentifier: @"flat" inView: root];
        gThemeRingCalls = 0;
        gThemeRingTarget = nil;
        [w makeFirstResponder: flat];
        TRUpdateFocusRing(w);
        [root display];
        rep = Grab(root);
        f = TestRectIn(root, flat);
        accent = AccentAt(rep, root, NSMakePoint(NSMinX(f) + 1, NSMidY(f)));
        Expect("a flat button asks the theme too: it draws the ring, Trellis draws none",
               gThemeRingCalls > 0 && gThemeRingTarget == flat && !accent);
        gThemeRing = NO;
        [root display];
        rep = Grab(root);
        Expect("a flat button without the theme's ring draws its own", AccentAt(rep, root, NSMakePoint(NSMinX(f) + 1, NSMidY(f))));
        [w makeFirstResponder: nil];
        TRUpdateFocusRing(w);
      }
      [w makeFirstResponder: btn];
      TRUpdateFocusRing(w);
      /* -hitTest: takes a point in the receiver's superview's coordinates. */
      NSPoint mid = [[root superview] convertPoint: NSMakePoint(NSMidX([btn bounds]), NSMidY([btn bounds])) fromView: btn];
      NSView *hit = [root hitTest: mid];
      Expect("the ring takes no clicks (the button under it does)", TRFocusRingTarget(w) == btn && (hit == btn || [hit isDescendantOf: btn]));
      [w makeFirstResponder: nil];
      TRUpdateFocusRing(w);
      BOOL gone = TRFocusRingTarget(w) == nil;
      for (NSView *s in [[btn superview] subviews]) if ([NSStringFromClass([s class]) isEqualToString: @"TRFocusRingView"]) gone = NO;
      Expect("focus leaves: the ring goes", gone);
      [w close];
#else
      printf("     (Cocoa draws its own focus rings: nothing to check)\n");
#endif
    }
  printf("%s\n", gFail ? "FOCUSOVERLAY FAIL" : "FOCUSOVERLAY OK");
  return gFail ? 1 : 0;
}
