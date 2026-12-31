/* Draw leaks (headless, GNUstep): gnustep-gui 0.32.0 leaks a paragraph
   style and its dictionary on every draw of a field's placeholder, a
   secure field, a segment's label and a truncated segment label. Trellis's
   cells draw the same pixels without the leak (TRBoxView.m, TRLoader.m).
   Each control is redrawn many times; what's left is counted with
   GSDebugAllocation, and each is compared, pixel for pixel, with the
   stock AppKit control drawn the same way.
   Links in a label: finding one under a point and its rectangle (a click,
   and every reset of the cursor rects) leave nothing behind either
   (aimanager-chat: 10 KB a call, 17 MB after scrolling a chat).
   Prints DRAWLEAKS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import <objc/runtime.h>
#ifdef __GLIBC__
#include <malloc.h>
#endif

static int gFail;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail = 1;
}

#ifdef GNUSTEP
static const int kDraws = 300;

/* Objects of these classes left after kDraws redraws of v. */
static int Leftover(NSView *v)
{
  for (int i = 0; i < 10; i++) @autoreleasepool { [v display]; }
  GSDebugAllocationList(YES);
  for (int i = 0; i < kDraws; i++) @autoreleasepool { [v display]; }
  const char *list = GSDebugAllocationList(YES);
  int most = 0;
  for (NSString *line in [[NSString stringWithUTF8String: list ? list : ""] componentsSeparatedByString: @"\n"])
    {
      NSArray *f = [line componentsSeparatedByString: @"\t"];
      if ([f count] >= 2 && ([f[1] hasPrefix: @"NSMutableParagraphStyle"] || [f[1] hasPrefix: @"GSDictionary"]))
        most = MAX(most, [f[0] intValue]);
    }
  return most;
}

#if defined(__GLIBC__) && __GLIBC_PREREQ(2, 33)
/* KB each call leaves allocated, after a few to warm up. */
static double KBLeft(void (^call)(void))
{
  double used[2];
  for (int k = 0; k < 2; k++)
    {
      for (int i = 0; i < (k ? 500 : 20); i++) @autoreleasepool { call(); }
      struct mallinfo2 m = mallinfo2();
      used[k] = (double)(m.uordblks + m.hblkhd);
    }
  return (used[1] - used[0]) / 1024 / 500;
}

static void LinkLeaks(void)
{
  TRRichLabel *l = [[TRRichLabel alloc] initWithFrame: NSMakeRect(0, 0, 300, 40)];
  [l setTrellisRuns: @[ @{ @"text": @"see " }, @{ @"text": @"the page", @"link": @YES, @"href": @"https://example.com" } ]];
  NSRect link = [l rectForLinkAtRun: 1];
  NSPoint on = NSMakePoint(NSMidX(link), NSMidY(link));
  Expect("a label's link has a rectangle, and is found in its middle", !NSIsEmptyRect(link) && [l linkIndexAtPoint: on] != NSNotFound);
  double rect = KBLeft(^{ [l rectForLinkAtRun: 1]; }), hit = KBLeft(^{ [l linkIndexAtPoint: on]; });
  printf("     links: %.2f KB left by each rectangle, %.2f KB by each hit test\n", rect, hit);
  Expect("a link's rectangle leaves nothing behind", rect < 0.5);
  Expect("...nor does finding the link under a point", hit < 0.5);
}
#else
static void LinkLeaks(void) { printf("     links: not checked (needs glibc 2.33's mallinfo2)\n"); }
#endif

static NSData *Pixels(NSView *v)
{
  [v display];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  return [NSData dataWithBytes: [rep bitmapData] length: (NSUInteger)([rep bytesPerRow] * [rep pixelsHigh])];
}

/* The same control drawn with Trellis's cell and with the stock cell
   class it replaces: the workaround must not change a pixel. Also checks
   the leak is gnustep-gui's: with the stock class, it's back (when this
   gnustep-gui has it; *leaks gets the count). */
static void SameAsStock(const char *what, NSControl *c, Class stock, int *leaks)
{
  NSView *host = [c superview];
  id cell = [c cell];
  Class mine = object_getClass(cell);
  NSData *a = Pixels(host);
  object_setClass(cell, stock);
  NSData *b = Pixels(host);
  if (leaks) *leaks = Leftover(c);
  object_setClass(cell, mine);
  Expect(what, mine != stock && [a isEqual: b]);
}

/* Whether this gnustep-gui's own NSSegmentedCell centres a label (the
   libs-gui fix; 0.32.0 and master before it put a short label right of
   centre, Trellis's cell no longer does): a lone 200pt segment, "Mi",
   its ink's middle within 2pt of the centre. */
static BOOL StockCentresLabels(void)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 24) styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  NSSegmentedControl *sc = [[NSSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 200, 24)];
  [sc setSegmentCount: 1];
  [sc setWidth: 200 forSegment: 0];
  [sc setLabel: @"Mi" forSegment: 0];
  [w setContentView: sc];
  [sc setFrame: NSMakeRect(0, 0, 200, 24)];
  [sc display];
  NSBitmapImageRep *rep = [sc bitmapImageRepForCachingDisplayInRect: [sc bounds]];
  [sc cacheDisplayInRect: [sc bounds] toBitmapImageRep: rep];
  int first = -1, last = -1;
  for (int x = 6; x < 194; x++)
    for (int y = 8; y <= 16; y++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if (([c redComponent] + [c greenComponent] + [c blueComponent]) / 3 < 0.45)
          {
            if (first < 0) first = x;
            last = x;
            break;
          }
      }
  [w close];
  return first >= 0 && fabs((first + last) / 2.0 - 100) <= 2;
}

/* Segments: the same pixels as the stock cell where this gnustep-gui
   centres labels; where it doesn't, the same segments (labels blanked
   for the comparison), as Trellis centres them and it doesn't
   (segmented-frame.m checks where the labels go). */
static void SameAsStockSegments(const char *what, NSSegmentedControl *c, BOOL stockCentres, int *leaks)
{
  NSMutableArray *labels = [NSMutableArray array];
  if (!stockCentres)
    for (NSInteger i = 0; i < [c segmentCount]; i++)
      {
        [labels addObject: [c labelForSegment: i] ?: @""];
        [c setLabel: @"" forSegment: i];
      }
  SameAsStock(what, c, [NSSegmentedCell class], leaks);
  for (NSUInteger i = 0; i < [labels count]; i++) [c setLabel: labels[i] forSegment: (NSInteger)i];
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSString *spec =
        @"<column style=\"width: 360px; padding: 8px; gap: 8px\">"
        @"  <field id=\"place\" placeholder=\"Search mail\"/>"
        @"  <field id=\"secret\" secure=\"yes\" value=\"swordfish\"/>"
        @"  <field id=\"find\" kind=\"search\" placeholder=\"Find\"/>"
        @"  <segmented id=\"tabs\"><item>Alpha</item><item>Beta</item></segmented>"
        @"  <segmented id=\"narrow\" style=\"width: 50px\"><item>Alphabetical</item><item>Chronological</item></segmented>"
        @"</column>";
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: spec name: @"d.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("load: %s\nDRAWLEAKS FAIL\n", [[err description] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 376, 240) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 376, 240)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSControl *place = (NSControl *)[TRLoader viewWithIdentifier: @"place" inView: root];
      NSControl *secret = (NSControl *)[TRLoader viewWithIdentifier: @"secret" inView: root];
      NSControl *find = (NSControl *)[TRLoader viewWithIdentifier: @"find" inView: root];
      NSControl *tabs = (NSControl *)[TRLoader viewWithIdentifier: @"tabs" inView: root];
      NSControl *narrow = (NSControl *)[TRLoader viewWithIdentifier: @"narrow" inView: root];

      LinkLeaks();

      GSDebugAllocationActive(YES);
      int n;
      n = Leftover(place);
      printf("     placeholder: %d left after %d draws\n", n, kDraws);
      Expect("a field's placeholder draws without leaking", n < kDraws / 10);
      n = Leftover(secret);
      printf("     secure field: %d left\n", n);
      Expect("a secure field draws without leaking", n < kDraws / 10);
      n = Leftover(find);
      printf("     search field placeholder: %d left\n", n);
      Expect("a search field's placeholder draws without leaking", n < kDraws / 10);
      n = Leftover(tabs);
      printf("     two segments: %d left\n", n);
      Expect("segment labels draw without leaking", n < kDraws / 10);
      n = Leftover(narrow);
      printf("     truncated segments: %d left\n", n);
      Expect("truncated segment labels draw without leaking", n < kDraws / 10);
      GSDebugAllocationActive(NO);

      /* The same pixels as the stock cells, which leak. */
      int stockLeaks[5] = { 0 };
      GSDebugAllocationActive(YES);
      SameAsStock("the placeholder looks as gnustep-gui draws it", place, [NSTextFieldCell class], &stockLeaks[0]);
      SameAsStock("the secure field's bullets look as gnustep-gui draws them", secret, [NSSecureTextFieldCell class], &stockLeaks[1]);
      SameAsStock("the search field looks as gnustep-gui draws it", find, [NSSearchFieldCell class], &stockLeaks[2]);
      BOOL stockCentres = StockCentresLabels();
      if (!stockCentres)
        printf("     (this gnustep-gui puts segment labels right of centre: segments compared without their labels)\n");
      SameAsStockSegments("segments look as gnustep-gui draws them", (NSSegmentedControl *)tabs, stockCentres, &stockLeaks[3]);
      SameAsStockSegments("...truncated ones too", (NSSegmentedControl *)narrow, stockCentres, &stockLeaks[4]);
      GSDebugAllocationActive(NO);
      printf("     with the stock cells (this gnustep-gui's own leaks): placeholder %d, secure %d, search %d, segments %d, truncated %d\n",
             stockLeaks[0], stockLeaks[1], stockLeaks[2], stockLeaks[3], stockLeaks[4]);
      [w close];
#else
      printf("     GNUstep only: Cocoa doesn't have these leaks\n");
#endif
    }
  printf("%s\n", gFail ? "DRAWLEAKS FAIL" : "DRAWLEAKS OK");
  return gFail;
}
