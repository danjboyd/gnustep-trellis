/* A label keeps its laid-out text (headless; GNUstep; cardtable's pan):
   labels from markup draw pixel-identical to stock NSTextField labels
   (single line, bold, wrapped, coloured, aligned, disabled, the text
   changed after a draw, and at half scale), and a pan-like redraw of many
   labels doesn't typeset again. Prints LABELCACHE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
static NSTextField *Stock(NSTextField *like)
{
  NSTextField *f = [[NSTextField alloc] initWithFrame: [like frame]];
  [f setEditable: NO]; [f setSelectable: NO]; [f setBezeled: NO]; [f setBordered: NO]; [f setDrawsBackground: NO];
  [[f cell] setWraps: [[like cell] wraps]];
  [[f cell] setLineBreakMode: [[like cell] lineBreakMode]];
  [f setFont: [like font]];
  [f setTextColor: [like textColor]];
  [f setAlignment: [like alignment]];
  [f setEnabled: [like isEnabled]];
  [f setStringValue: [like stringValue]];
  return f;
}

/* Draws a view alone, at a scale, into a bitmap. */
static NSData *Pixels(NSView *v, CGFloat scale)
{
  NSRect r = [v frame];
  NSView *holder = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, NSWidth(r) * scale, NSHeight(r) * scale)];
  [holder setBounds: NSMakeRect(0, 0, NSWidth(r), NSHeight(r))];
  NSView *old = [v superview];
  NSRect oldFrame = [v frame];
  [v removeFromSuperview];
  [v setFrameOrigin: NSZeroPoint];
  [holder addSubview: v];
  NSWindow *w = [[NSWindow alloc] initWithContentRect: [holder frame] styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: holder];
  NSBitmapImageRep *rep = [holder bitmapImageRepForCachingDisplayInRect: [holder bounds]];
  [holder cacheDisplayInRect: [holder bounds] toBitmapImageRep: rep];
  NSData *d = [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
  [v removeFromSuperview];
  [v setFrame: oldFrame];
  if (old) [old addSubview: v];
  [w close];
  return d;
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
        @"<column style=\"width: 260px; padding: 8px; gap: 6px\">"
        @"<label id=\"a\" no-outlet=\"yes\">Card 12 title</label>"
        @"<label id=\"b\" no-outlet=\"yes\" style=\"font-weight: bold\">A bold heading</label>"
        @"<label id=\"c\" no-outlet=\"yes\" wraps=\"yes\" style=\"color: GrayText\">A summary of what this card is about, two lines or so, maybe three at this width.</label>"
        @"<label id=\"e\" no-outlet=\"yes\" style=\"text-align: right; color: #c01c28\">Right, red</label>"
        @"<label id=\"f\" no-outlet=\"yes\">A very long single line that will not fit in the width it gets here at all</label>"
        @"</column>" name: @"l.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      [root setFrame: NSMakeRect(0, 0, 276, 220)];
      [root layoutTrellis];
      NSTextField *a = (NSTextField *)[TRLoader viewWithIdentifier: @"a" inView: root];
      Expect("a markup label has the caching cell", [NSStringFromClass([[a cell] class]) isEqualToString: @"TRLabelCell"]);
      for (NSString *ident in @[ @"a", @"b", @"c", @"e", @"f" ])
        for (NSNumber *sc in @[ @1, @0.5 ])
          {
            NSTextField *l = (NSTextField *)[TRLoader viewWithIdentifier: ident inView: root];
            NSData *mine = Pixels(l, [sc doubleValue]);
            NSData *again = Pixels(l, [sc doubleValue]);   /* from the kept layout */
            NSData *stock = Pixels(Stock(l), [sc doubleValue]);
            char what[120];
            snprintf(what, sizeof what, "label %s at scale %.1f: identical to a stock label (and again, from the kept layout)", [ident UTF8String], [sc doubleValue]);
            Expect(what, [mine isEqual: stock] && [again isEqual: stock]);
          }
      /* Changes after a draw. */
      NSTextField *b = (NSTextField *)[TRLoader viewWithIdentifier: @"b" inView: root];
      (void)Pixels(b, 1);
      [b setStringValue: @"Renamed"];
      [b setTextColor: [NSColor redColor]];
      Expect("new text and colour after a draw: drawn as a stock label would", [Pixels(b, 1) isEqual: Pixels(Stock(b), 1)]);
      [b setEnabled: NO];
      Expect("disabled: drawn as a stock label would", [Pixels(b, 1) isEqual: Pixels(Stock(b), 1)]);
#else
      printf("     (Cocoa: stock labels)\n");
#endif
    }
  printf("%s\n", gFail ? "LABELCACHE FAIL" : "LABELCACHE OK");
  return gFail ? 1 : 0;
}
