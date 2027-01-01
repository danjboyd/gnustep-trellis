/* A link in wrapped text takes the click where it's drawn, at every width:
   the text is laid out again to find it, and GNUstep draws a label with no
   padding beside its lines. Nor is there a gap between two letters of a
   <rich-text>'s link. Prints LINKWIDTHS OK. */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRMarkup.h"
#import "TRTextArea.h"

@interface TRRichText (Link)
- (NSUInteger)tr_linkIndexAtPoint:(NSPoint)p;
@end

static int failed;
static void Expect(const char *what, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) failed = 1; }

static NSView *Find(NSView *v, Class c)
{
  if ([v isKindOfClass: c]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, c); if (f) return f; }
  return nil;
}

/* Where the coloured word is drawn: everything else is grey. */
static NSRect Ink(NSView *v)
{
  NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: r];
  double k = [r pixelsWide] / NSWidth([v bounds]);
  NSInteger x0 = NSIntegerMax, y0 = NSIntegerMax, x1 = -1, y1 = -1;
  for (NSInteger y = 0; y < [r pixelsHigh]; y++)
    for (NSInteger x = 0; x < [r pixelsWide]; x++)
      {
        NSColor *c = [[r colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
        if ([c alphaComponent] < 0.3 || [c blueComponent] - [c redComponent] < 0.25) continue;
        x0 = MIN(x0, x); x1 = MAX(x1, x); y0 = MIN(y0, y); y1 = MAX(y1, y);
      }
  return x1 < 0 ? NSZeroRect : NSMakeRect(x0 / k, y0 / k, (x1 - x0 + 1) / k, (y1 - y0 + 1) / k);
}

/* The whole points of a rectangle where there's no link (the mouse is on
   whole points at 1x). */
static int Dead(NSRect r, NSUInteger (^at)(NSPoint))
{
  int dead = 0;
  for (CGFloat x = ceil(NSMinX(r)) + 1; x < NSMaxX(r) - 1; x++)
    for (CGFloat y = ceil(NSMinY(r)); y < NSMaxY(r); y++)
      if (at(NSMakePoint(x, y)) == NSNotFound) dead++;
  return dead;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 200) styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      int seen = 0, missed = 0, outside = 0, aside = 0, richSeen = 0, richMissed = 0, dead = 0, richDead = 0;
      for (int width = 150; width < 330; width++)
        @autoreleasepool
          {
            NSError *err = nil;
            TRMarkupDocument *d = [TRMarkupDocument documentWithString:
              [NSString stringWithFormat: @"<column style=\"align-items: flex-start\">"
                @"<label style=\"width: %dpx; white-space: normal; color: black\">Read the notes about the release, then "
                @"<a href=\"https://example.com/x\">open</a> the page and go on reading.</label>"
                @"<rich-text id=\"rich\" style=\"width: %dpx\"/></column>", width, width] name: @"links.trellis" error: &err];
            TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
            if (root == nil) { printf("%s\n", [[err localizedDescription] UTF8String]); return 1; }
            TRRichText *rich = (TRRichText *)[TRLoader viewWithIdentifier: @"rich" inView: root];
            NSMutableAttributedString *s = [[NSMutableAttributedString alloc]
              initWithString: @"Read the notes about the release, then open the page and go on reading."];
            [s addAttributes: @{ NSLinkAttributeName: @"https://example.com/x", NSForegroundColorAttributeName: [NSColor blueColor] }
                       range: [[s string] rangeOfString: @"open"]];
            [rich setAttributedString: s];
            [root setFrame: NSMakeRect(0, 0, 400, 200)];
            [w setContentView: root];
            [root layoutTrellis];
            [w orderFront: nil];
            [root display];

            TRRichLabel *label = (TRRichLabel *)Find(root, [TRRichLabel class]);
            NSRect ink = Ink(label), box = [label rectForLinkAtRun: 1];
            NSPoint middle = NSMakePoint(NSMidX(ink), NSMidY(ink));
            if (!NSIsEmptyRect(ink))
              {
                seen++;
                if ([label linkIndexAtPoint: middle] == NSNotFound) missed++;
                if (!NSPointInRect(middle, box)) outside++;
                dead += Dead(ink, ^(NSPoint p) { return [label linkIndexAtPoint: p]; });
                if (NSPointInRect(middle, box) && fabs(NSMidX(box) - NSMidX(ink)) > 1.5) aside++;
              }
            ink = Ink(rich);
            if (!NSIsEmptyRect(ink))
              {
                richSeen++;
                if ([rich tr_linkIndexAtPoint: NSMakePoint(NSMidX(ink), NSMidY(ink))] == NSNotFound) richMissed++;
                richDead += Dead(ink, ^(NSPoint p) { return [rich tr_linkIndexAtPoint: p]; });
              }
          }
      printf("     label: %d widths; the link's middle isn't a link at %d, is outside its rectangle at %d, and is over 1.5pt aside at %d\n",
             seen, missed, outside, aside);
      printf("     rich-text: %d widths; the link's middle isn't a link at %d\n", richSeen, richMissed);
      printf("     points of the drawn link that aren't a link: label %d, rich-text %d\n", dead, richDead);
      Expect("the link was drawn at every width", seen == 180 && richSeen == 180);
      Expect("a label's link takes the click where it's drawn", missed == 0 && dead == 0);
      Expect("...and its rectangle is round it", outside == 0 && aside == 0);
      Expect("a rich-text's link takes the click where it's drawn", richMissed == 0 && richDead == 0);
      [w close];
      printf("LINKWIDTHS %s\n", failed ? "FAIL" : "OK");
    }
  return failed;
}
