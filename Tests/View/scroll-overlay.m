/* <scroll> with overlay scrollers (headless). Run it twice: with
   -GSTheme Adwaita (overlay scrollers: the content gets the full width and
   the scroller is drawn over it) and with the default theme (legacy
   scrollers: a column of their own).

   Overlay: when the content fits, no scroller is shown and nothing is
   drawn in its strip (it used to draw a track line over the content's
   right edge); when the content overflows, the scroller is shown. Both
   keep the full width for the content.
   Legacy: unchanged, the scroller keeps its column and stays shown;
   with scrollbar="auto" (Mail's sidebar and list) it, and its track, show
   only while the content overflows, the content taking the full width
   when it fits. Across resizes over the fit line, both ways, and content
   that comes and goes, it is as in a window opened at that size.
   A scroll first laid out with no height settles its kind of scroller
   once it has one (both kinds, imitated under the default theme).
   Prints SCROLLOVERLAY OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSString *Spec(int rows, BOOL autoBar)
{
  NSMutableString *s = [NSMutableString stringWithFormat: @"<column>\n  <scroll id=\"list\"%@><column>\n",
                                                       autoBar ? @" scrollbar=\"auto\"" : @""];
  for (int i = 0; i < rows; i++)
    [s appendFormat: @"    <label>Sample item %d</label>\n", i + 1];
  [s appendString: @"  </column></scroll>\n</column>\n<style> #list { height: 160px; } </style>\n"];
  return s;
}

static BOOL ScrollerShown(NSScrollView *s)
{
  NSScroller *v = [s verticalScroller];
  return v != nil && [v superview] != nil && ![v isHidden];
}

/* Any pixel in the scroller's strip that differs from the strip's top-left
   pixel (the background)? */
static BOOL StripIsBlank(TRBoxView *root, NSScrollView *s)
{
  [root display];
  NSRect r = [root bounds];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: r];
  [root cacheDisplayInRect: r toBitmapImageRep: rep];
  NSRect sf = TestRectIn(root, s);
  NSInteger scale = (NSInteger)llround([rep pixelsWide] / r.size.width);
  NSInteger x0 = (NSInteger)((NSMaxX(sf) - 14) * scale), x1 = (NSInteger)(NSMaxX(sf) * scale) - 1;
  NSInteger y0 = (NSInteger)((r.size.height - NSMaxY(sf)) * scale), y1 = (NSInteger)((r.size.height - NSMinY(sf)) * scale) - 1;
  if ([root isFlipped]) { y0 = (NSInteger)(NSMinY(sf) * scale); y1 = (NSInteger)(NSMaxY(sf) * scale) - 1; }
  NSColor *bg = [rep colorAtX: x0 y: y0];
  for (NSInteger y = y0; y <= y1; y++)
    for (NSInteger x = x0; x <= x1; x++)
      {
        NSColor *c = [rep colorAtX: x y: y];
        if (fabs([c redComponent] - [bg redComponent]) > 0.02 || fabs([c greenComponent] - [bg greenComponent]) > 0.02
            || fabs([c blueComponent] - [bg blueComponent]) > 0.02)
          return NO;
      }
  return YES;
}

static void RunCase(const char *name, int rows, BOOL overlay, BOOL autoBar)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: Spec(rows, autoBar) name: @"overlay.trellis" error: &err];
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (root == nil) { Expect("spec loads", NO); return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 200)
                                            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [root setFrame: NSMakeRect(0, 0, 320, 200)];
  [[w contentView] addSubview: root];
  [root layoutTrellis];
  NSScrollView *s = (NSScrollView *)[TRLoader viewWithIdentifier: @"list" inView: root];
#ifndef GNUSTEP
  /* AppKit follows the system's scroller setting (System Settings >
     Appearance > Show scroll bars, and the pointing device), not a theme:
     set the style under test on the scroll view and lay out again. */
  [s setScrollerStyle: overlay ? NSScrollerStyleOverlay : NSScrollerStyleLegacy];
  [root layoutTrellis];
#endif
  CGFloat sw = [s frame].size.width, doc = [[s documentView] frame].size.width;
  BOOL fits = [[s documentView] frame].size.height <= [s contentSize].height + 0.5;
  char msg[256];
  if (overlay)
    {
      snprintf(msg, sizeof msg, "%s: content gets the full width (%g of %g)", name, doc, sw);
      Expect(msg, fabs(doc - sw) < 0.5);
      if (fits)
        {
#ifdef GNUSTEP
          /* AppKit keeps an overlay scroller in the view tree and fades it
             out, so "shown" is only checked here; the strip is checked on
             both. */
          snprintf(msg, sizeof msg, "%s: no scroller when the content fits", name);
          Expect(msg, !ScrollerShown(s));
#endif
          snprintf(msg, sizeof msg, "%s: nothing drawn in the scroller strip", name);
          Expect(msg, StripIsBlank(root, s));
        }
#ifdef GNUSTEP
      else
        {
          snprintf(msg, sizeof msg, "%s: scroller shown when the content overflows", name);
          Expect(msg, ScrollerShown(s));
        }
#endif
    }
  else if (autoBar && fits)
    {
      snprintf(msg, sizeof msg, "%s: scrollbar=auto, content fits: no scroller, no track", name);
      Expect(msg, !ScrollerShown(s) && StripIsBlank(root, s));
      snprintf(msg, sizeof msg, "%s: ...and the content takes the full width (%g of %g)", name, doc, sw);
      Expect(msg, fabs(doc - sw) < 0.5);
    }
  else
    {
      snprintf(msg, sizeof msg, "%s: legacy scroller keeps its column (%g of %g)", name, doc, sw);
      Expect(msg, doc < sw - 0.5 && fabs(doc - [s contentSize].width) < 0.5);
      snprintf(msg, sizeof msg, "%s: legacy scroller stays shown", name);
      Expect(msg, ScrollerShown(s));
    }
  [root removeFromSuperview];
}

/* An auto-hiding scroller while the window is resized over the fit line,
   up and down and in width (the text wraps), and while content comes and
   goes: always as in a document loaded at that size. */
static void HideExtra(TRBoxView *root, BOOL hide)
{
  [(TRBoxView *)[TRLoader viewWithIdentifier: @"rows" inView: root] setHidden: hide
                                                                  forSubview: [TRLoader viewWithIdentifier: @"extra" inView: root]];
  [root layoutTrellis];
}

static NSString *gText = @"One paragraph that wraps when the window is narrow, and more so when it is narrower still.";

/* `css`: more rules for the document. */
static NSScrollView *Sweep(CGFloat w, CGFloat h, NSString *css, TRBoxView **root, NSWindow **win)
{
  NSString *src = @"<column id=\"top\"><scroll id=\"list\" scrollbar=\"auto\"><column id=\"rows\">"
    @"<text id=\"first\">FIRST</text>"
    @"<text>Another paragraph that wraps when the window is narrow, and more so when it is narrower still.</text>"
    @"<label id=\"extra\">A row that comes and goes</label></column></scroll></column>"
    @"<style> #top, #list { flex-grow: 1; min-height: 0; } CSS</style>";
  src = [src stringByReplacingOccurrencesOfString: @"CSS" withString: css];
  src = [src stringByReplacingOccurrencesOfString: @"FIRST" withString: gText];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"sweep.trellis" error: &err];
  *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (*root == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return nil; }
  *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 400)
                                     styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [*win setReleasedWhenClosed: NO];
  [*root setFrame: NSMakeRect(0, 0, w, h)];
  [[*win contentView] addSubview: *root];
  [*root layoutTrellis];
  return (NSScrollView *)[TRLoader viewWithIdentifier: @"list" inView: *root];
}

static BOOL gShown;
static BOOL AsLoaded(TRBoxView *root, NSScrollView *s, NSString *css, BOOL extra)
{
  @autoreleasepool
    {
      TRBoxView *fresh = nil;
      NSWindow *w = nil;
      NSScrollView *f = Sweep(NSWidth([root frame]), NSHeight([root frame]), css, &fresh, &w);
      if (!extra) HideExtra(fresh, YES);
      gShown = ScrollerShown(s);
      NSRect a = [[s documentView] frame], b = [[f documentView] frame];
      BOOL ok = gShown == ScrollerShown(f) && fabs(NSWidth(a) - NSWidth(b)) < 0.5 && fabs(NSHeight(a) - NSHeight(b)) < 0.5
        && gShown == (NSHeight(a) > NSHeight([s frame]) + 0.5);
      if (!ok)
        printf("     %g x %g: scroller %d, content %g x %g; loaded so: %d, %g x %g\n", NSWidth([root frame]), NSHeight([root frame]),
               gShown, NSWidth(a), NSHeight(a), ScrollerShown(f), NSWidth(b), NSHeight(b));
      [w close];
      return ok;
    }
}

static void RunSweep(void)
{
  TRBoxView *root = nil;
  NSWindow *w = nil;
  NSScrollView *s = Sweep(400, 300, @"", &root, &w);
  Expect("sweep: the document loads", s != nil);
  if (s == nil) return;
  struct { const char *name; CGFloat w0, h0, dw, dh; int n; } legs[] = {
    { "shorter", 400, 200, 0, -3, 60 }, { "taller", 400, 23, 0, 3, 60 },
    { "narrower", 600, 90, -7, 0, 65 }, { "wider", 152, 90, 7, 0, 65 },
  };
  for (int l = 0; l < 4; l++)
    {
      int bad = 0, flips = 0;
      BOOL first = NO, last = NO;
      for (int i = 0; i < legs[l].n; i++)
        {
          [root setFrame: NSMakeRect(0, 0, legs[l].w0 + i * legs[l].dw, legs[l].h0 + i * legs[l].dh)];
          [root layoutTrellis];
          if (!AsLoaded(root, s, @"", YES)) bad++;
          if (i == 0) first = gShown;
          else if (gShown != last) flips++;
          last = gShown;
        }
      char msg[200];
      snprintf(msg, sizeof msg, "auto, %s step by step: the scroller %s once, and each step is as loaded at that size", legs[l].name,
               l % 2 ? "goes" : "comes");
      Expect(msg, bad == 0 && flips == 1 && first == (l % 2 == 1) && last == (l % 2 == 0));
    }
  /* The same room, other content: a height that only the last row overflows. */
  [root setFrame: NSMakeRect(0, 0, 400, 30)];   /* overflows: the content is as high as it needs */
  [root layoutTrellis];
  CGFloat all = NSHeight([[s documentView] frame]);
  [root setFrame: NSMakeRect(0, 0, 400, all - 4)];
  [root layoutTrellis];
  BOOL ok = AsLoaded(root, s, @"", YES) && gShown;
  for (int i = 0; i < 2; i++)
    {
      HideExtra(root, YES);
      ok = AsLoaded(root, s, @"", NO) && !gShown && ok;
      HideExtra(root, NO);
      ok = AsLoaded(root, s, @"", YES) && gShown && ok;
    }
  Expect("auto, the same size: a row hidden takes the scroller away, shown again brings it back", ok);

  /* A text a letter shorter each time: for a while it takes two lines
     beside the scroller, as before, and one at the full width. */
  NSString *was = gText;
  int bad = 0, flips = 0;
  BOOL last = YES;
  NSMutableString *t = [NSMutableString string];
  while ([t length] < 90) [t appendString: @"in it "];
  for (NSUInteger n = 88; n > 40; n -= 2)
    {
      gText = [[t substringToIndex: n] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      [(NSTextField *)[TRLoader viewWithIdentifier: @"first" inView: root] setStringValue: gText];
      [root layoutTrellis];
      [root layoutTrellis];   /* a text set on the view itself is noticed during the first */
      if (!AsLoaded(root, s, @"", YES)) bad++;
      if (gShown != last) flips++;
      last = gShown;
    }
  gText = was;
  Expect("auto, the same size: a text that gets shorter lets the scroller go as soon as it fits without", bad == 0 && flips == 1 && !last);
  [(NSTextField *)[TRLoader viewWithIdentifier: @"first" inView: root] setStringValue: gText];
  [root layoutTrellis];

  /* Padding on the scroll at the same size: less height, then less width. */
  TRBoxView *top = (TRBoxView *)[s superview];
  NSString *const kPads[] = { @"padding-top: 0px", @"padding-top: 12px", @"padding-top: 0px", @"padding-left: 180px", @"padding-left: 0px" };
  [root setFrame: NSMakeRect(0, 0, 400, all + 6)];
  bad = flips = 0;
  for (int i = 0; i < 5; i++)
    {
      [top setStyleDeclarations: kPads[i] forSubview: s];
      [root layoutTrellis];
      BOOL now = ScrollerShown(s);
      if (i > 0 && now != last) flips++;
      if (now != (i == 1 || i == 3)) bad++;
      last = now;
    }
  Expect("auto, the same size: padding on the scroll itself counts, in height and in width", bad == 0 && flips == 4);
  [root setFrame: NSMakeRect(0, 0, 400, all - 4)];
  [root layoutTrellis];

  /* A scroller an app turned off or on itself is put right. */
  [s setHasVerticalScroller: NO];
  [root layoutTrellis];
  Expect("auto: a needed scroller an app took away is back at the next layout", AsLoaded(root, s, @"", YES) && gShown);
  [w close];

  /* The list keeps its size; a container query on the page around it takes
     the last row away. */
  NSString *css = @"#top { container-type: inline-size; } #list { width: 300px; } @container (min-width: 500px) { #extra { display: none; } }";
  s = Sweep(450, all - 4, css, &root, &w);
  Expect("a container query outside the list: the document loads", s != nil);
  if (s == nil) return;
  bad = flips = 0;
  last = ScrollerShown(s);
  for (int i = 1; i <= 6; i++)
    {
      [root setFrame: NSMakeRect(0, 0, i % 2 ? 550 : 450, all - 4)];
      [root layoutTrellis];
      if (!AsLoaded(root, s, css, YES)) bad++;
      if (gShown != last) flips++;
      last = gShown;
    }
  Expect("auto, the same size: a container query outside the list changes its rows, and the scroller goes and comes", bad == 0 && flips == 6);
  [w close];
}

#ifdef GNUSTEP
/* Overlay scrollers with any theme: the content view as wide as the scroll
   view, under the scroller. */
#import <objc/runtime.h>
@interface NSScrollView (Insets)
- (void)tr_insetsLeft:(CGFloat *)l right:(CGFloat *)r low:(CGFloat *)lo high:(CGFloat *)hi;
@end
static IMP gTile;
static BOOL gOverlayTile;
static void Tile(NSScrollView *self, SEL _cmd)
{
  ((void (*)(id, SEL))gTile)(self, _cmd);
  NSClipView *cv = [self contentView];
  NSRect f = [cv frame];
  if (!gOverlayTile || NSWidth(f) <= 0 || NSHeight(f) <= 0) return;
  CGFloat left = 0, right = 0, low = 0, high = 0;
  if ([self respondsToSelector: @selector(tr_insetsLeft:right:low:high:)]) [self tr_insetsLeft: &left right: &right low: &low high: &high];
  f.origin.x = left;
  f.size.width = NSWidth([self bounds]) - left - right;
  [cv setFrame: f];
}

/* First laid out before it has a height (a view that lays out in its
   -init): what kind of scroller it has isn't known yet, and used to be
   settled then, as legacy (aimanager-chat). */
static void RunEarly(BOOL overlay)
{
  Method m = class_getInstanceMethod([NSScrollView class], @selector(tile));
  gTile = method_setImplementation(m, (IMP)Tile);
  gOverlayTile = overlay;
  for (int early = 0; early < 2; early++)
    for (int rows = 2; rows <= 30; rows += 28)
      {
        NSMutableString *spec = [NSMutableString stringWithString: @"<column id=\"root\"><scroll id=\"list\"><column>"];
        for (int i = 0; i < rows; i++) [spec appendFormat: @"<label>Sample item %d</label>", i + 1];
        [spec appendString: @"</column></scroll></column><style>#list { flex: 1 1 0; min-height: 0; }</style>"];
        TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: spec name: @"early" error: NULL] owner: nil error: NULL];
        NSScrollView *s = (NSScrollView *)[TRLoader viewWithIdentifier: @"list" inView: root];
        if (early)
          {
            [root setFrame: NSMakeRect(0, 0, 100, 0)];
            [root layoutTrellis];
            if (rows == 2) Expect("laid out first at 100 x 0", NSWidth([s frame]) == 100 && NSHeight([s frame]) == 0);
          }
        [root setFrame: NSMakeRect(0, 0, 200, 160)];
        [root layoutTrellis];
        BOOL want = !overlay || rows == 30;
        NSString *what = [NSString stringWithFormat: @"%@%@ scrollers, content that %@: the scroller is %@",
          early ? @"...then with room, " : @"", overlay ? @"overlay" : @"legacy", rows == 2 ? @"fits" : @"doesn't", want ? @"shown" : @"not"];
        Expect([what UTF8String], ScrollerShown(s) == want);
      }
  method_setImplementation(m, gTile);
}
#endif

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSString *theme = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"];
      BOOL overlay = [theme isEqualToString: @"Adwaita"];
      printf("theme %s (%s scrollers expected)\n", theme ? [theme UTF8String] : "default", overlay ? "overlay" : "legacy");
      RunCase("fits", 2, overlay, NO);
      RunCase("overflows", 30, overlay, NO);
      RunCase("auto fits", 2, overlay, YES);
      RunCase("auto overflows", 30, overlay, YES);
      if (!overlay) RunSweep();
      if (!overlay) RunEarly(NO);
      RunEarly(YES);
#else
      /* Both styles, set on the scroll view, whatever the system prefers. */
      printf("AppKit (system prefers %s scrollers; both tested)\n",
             [NSScroller preferredScrollerStyle] == NSScrollerStyleOverlay ? "overlay" : "legacy");
      RunCase("legacy fits", 2, NO, NO);
      RunCase("legacy overflows", 30, NO, NO);
      RunCase("legacy auto fits", 2, NO, YES);
      RunCase("legacy auto overflows", 30, NO, YES);
      RunCase("overlay fits", 2, YES, NO);
      RunCase("overlay overflows", 30, YES, NO);
#endif
      printf("%s\n", gFail ? "SCROLLOVERLAY FAIL" : "SCROLLOVERLAY OK");
    }
  (void)argc; (void)argv;
  return gFail ? 1 : 0;
}
