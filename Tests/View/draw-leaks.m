/* Draw leaks (headless, GNUstep): gnustep-gui 0.32.0 leaks a paragraph
   style and its dictionary on every draw of a field's placeholder, a
   secure field, a segment's label and a truncated segment label. Trellis's
   cells draw the same pixels without the leak (TRBoxView.m, TRLoader.m).
   Each control is redrawn many times; what's left is counted with
   GSDebugAllocation, and each is compared, pixel for pixel, with the
   stock AppKit control drawn the same way. Prints DRAWLEAKS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import <objc/runtime.h>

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
      SameAsStock("segments look as gnustep-gui draws them", tabs, [NSSegmentedCell class], &stockLeaks[3]);
      SameAsStock("...truncated ones too", narrow, [NSSegmentedCell class], &stockLeaks[4]);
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
