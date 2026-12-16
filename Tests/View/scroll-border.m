/* border, border-radius and padding on a <scroll> (headless; aimanager-
   next's note boxes): the scroll draws its border, as a box does, and its
   clip view and scroller sit inside the border and padding, the content
   laid out at the clip view's width. Prints SCROLLBORDER OK. */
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

static BOOL IsRed(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return [c redComponent] > 0.6 && [c greenComponent] < 0.35 && [c blueComponent] < 0.35;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<row style=\"padding: 20px; background-color: #ffffff; align-items: flex-start\">"
        @"<scroll id=\"s\" no-outlet=\"yes\" style=\"flex: 0 0 auto; width: 260px; height: 90px; border: 2px solid #c01c28;"
        @" border-radius: 10px; padding: 6px; background-color: #f6f5f4\"><textarea id=\"t\" no-outlet=\"yes\" rows=\"3\"/></scroll>"
        @"<scroll id=\"plain\" no-outlet=\"yes\" style=\"flex: 0 0 auto; width: 200px; height: 90px\"><label>x</label></scroll></row>"
        name: @"sb.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 560, 140) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 560, 140)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRScrollBox *s = (TRScrollBox *)[TRLoader viewWithIdentifier: @"s" inView: root];
      TRScrollBox *plain = (TRScrollBox *)[TRLoader viewWithIdentifier: @"plain" inView: root];
      NSRect sf = [s bounds], clip = [[s contentView] frame];
      Expect("the scroll keeps its border box (260 x 90)", fabs(NSWidth([s frame]) - 260) < 0.5 && fabs(NSHeight([s frame]) - 90) < 0.5);
      Expect("its clip view sits inside the border and padding (8pt each side)",
             NSMinY(clip) >= NSMinY(sf) + 7.5 && NSMaxY(clip) <= NSMaxY(sf) - 7.5
             && NSMinX(clip) >= NSMinX(sf) + 7.5 && NSMaxX(clip) <= NSMaxX(sf) - 7.5);
      NSScroller *vs = [s hasVerticalScroller] ? [s verticalScroller] : nil;
      Expect("...and so does its scroller", vs == nil || [vs superview] != s
             || (NSMinX([vs frame]) >= NSMinX(sf) + 7.5 && NSMaxX([vs frame]) <= NSMaxX(sf) - 7.5
                 && NSMinY([vs frame]) >= NSMinY(sf) + 7.5 && NSMaxY([vs frame]) <= NSMaxY(sf) - 7.5));
      Expect("the content is laid out at the clip view's width", fabs(NSWidth([s.contentBox frame]) - NSWidth(clip)) < 1);
      if (fabs(NSWidth([s.contentBox frame]) - NSWidth(clip)) >= 1)
        printf("     content %.1f, clip %.1f\n", NSWidth([s.contentBox frame]), NSWidth(clip));
      NSRect pc = [[plain contentView] frame];
      Expect("a scroll with no border or padding keeps its clip view at its edges",
             NSMinY(pc) < 0.5 && fabs(NSMaxY(pc) - NSHeight([plain bounds])) < 0.5);
      /* The border is drawn: red along the scroll's top edge, inside the
         corners, and not at the very corner (rounded). */
      [root display];
      NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
      [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
      CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
      NSRect f = TestRectIn(root, s);
      NSInteger topY = (NSInteger)((([root isFlipped] ? NSMinY(f) : NSHeight([root bounds]) - NSMaxY(f)) + 1) * k);
      NSInteger reds = 0;
      for (NSInteger x = (NSInteger)((NSMinX(f) + 20) * k); x < (NSInteger)((NSMaxX(f) - 20) * k); x++)
        if (IsRed(rep, x, topY)) reds++;
      NSInteger span = (NSInteger)((NSWidth(f) - 40) * k);
      Expect("the scroll draws its border along the top", reds > span * 0.9);
      NSInteger cornerX = (NSInteger)((NSMinX(f) + 0.5) * k), cornerY = (NSInteger)((([root isFlipped] ? NSMinY(f) : NSHeight([root bounds]) - NSMaxY(f)) + 0.5) * k);
      Expect("...with rounded corners (the very corner isn't red)", !IsRed(rep, cornerX, cornerY));
      [w close];
    }
  printf("%s\n", gFail ? "SCROLLBORDER FAIL" : "SCROLLBORDER OK");
  return gFail ? 1 : 0;
}
