/* One line between a side pane and the content (headless; HIG pass).
   A pack's <split kind="sidebar|inspector|bottom-panel"> pane carries a
   border on the edge that faces the content (the fallback, NeXT and
   macOS packs do), and the split drew its own thin divider beside it:
   two lines, in two greys, where GTK and AppKit draw one. Counts the
   line pixels across each seam, in each built-in pack: one. A split with
   no side pane keeps its divider line. GNUstep only (macOS draws its own
   divider). Prints SPLITEDGELINE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

@interface TRSplitView (EdgeLineTest)
- (NSRect)rectOfDivider:(NSInteger)i;   /* TRSplitView.m */
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static void PinRolePack(NSString *value)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
  if (value) vol[@"TrellisRolePack"] = value; else [vol removeObjectForKey: @"TrellisRolePack"];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}

static void Pixel(NSBitmapImageRep *rep, NSInteger x, NSInteger y, NSUInteger px[4])
{
  px[0] = px[1] = px[2] = px[3] = 0;
  if (x < 0 || y < 0 || x >= [rep pixelsWide] || y >= [rep pixelsHigh]) return;
  [rep getPixel: px atX: x y: y];
}

static double Diff(const NSUInteger a[4], const NSUInteger b[4])
{
  return (fabs((double)a[0] - b[0]) + fabs((double)a[1] - b[1]) + fabs((double)a[2] - b[2])) / 255.0;
}

/* The line pixels across the seam at divider 0: pixels within 4px of the
   divider that differ from both panes' own colour, 8px out. -1: no sample. */
static int LinesAcross(NSString *kind, NSString *direction, NSString *divider)
{
  NSString *kindAttr = kind ? [NSString stringWithFormat: @" kind=\"%@\"", kind] : @"";
  NSString *divAttr = divider ? [NSString stringWithFormat: @" divider=\"%@\"", divider] : @"";
  NSString *src = [NSString stringWithFormat:
    @"<column style=\"padding: 0\"><split id=\"sp\" no-outlet=\"yes\" style=\"flex-grow: 1\"%@%@ direction=\"%@\">"
    @"<column><label no-outlet=\"yes\">One</label></column>"
    @"<column style=\"flex-grow: 1\"><label no-outlet=\"yes\">Two</label></column></split>"
    @"</column>",
    kindAttr, divAttr, direction];
  /* inspector and bottom-panel style the last pane: put the content first. */
  if ([kind isEqualToString: @"inspector"] || [kind isEqualToString: @"bottom-panel"])
    src = [NSString stringWithFormat:
      @"<column style=\"padding: 0\"><split id=\"sp\" no-outlet=\"yes\" style=\"flex-grow: 1\"%@%@ direction=\"%@\">"
      @"<column style=\"flex-grow: 1\"><label no-outlet=\"yes\">One</label></column>"
      @"<column><label no-outlet=\"yes\">Two</label></column></split>"
      @"</column>", kindAttr, divAttr, direction];
  NSError *err = nil;
  TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err]
                                    owner: nil options: nil error: &err];
  if (box == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return -1; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 500)
                                            styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: box];
  [w orderFront: nil];
  Turn();
  TRSplitView *sv = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: box];
  [box display];
  NSRect d = [sv rectOfDivider: 0];
  NSRect inBox = [sv convertRect: d toView: box];
  NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect: [box bounds]];
  [box cacheDisplayInRect: [box bounds] toBitmapImageRep: rep];
  CGFloat scale = [rep pixelsHigh] / NSHeight([box bounds]);
  BOOL row = [direction isEqualToString: @"row"];
  /* Device pixels; the rep's rows run top down. */
  NSInteger cx = (NSInteger)floor(NSMinX(inBox) * scale), cy;
  CGFloat midAlong = row ? NSMidY(inBox) : NSMidX(inBox);
  CGFloat yTop = [box isFlipped] ? NSMinY(inBox) : NSHeight([box bounds]) - NSMaxY(inBox);
  cy = (NSInteger)floor(yTop * scale);
  NSInteger along = row ? (NSInteger)(([box isFlipped] ? midAlong : NSHeight([box bounds]) - midAlong) * scale)
                        : (NSInteger)(midAlong * scale);
  NSInteger reach = (NSInteger)ceil(4 * scale), out = (NSInteger)ceil(8 * scale);
  NSUInteger before[4], after[4], p[4];
  if (row) { Pixel(rep, cx - out, along, before); Pixel(rep, cx + out, along, after); }
  else     { Pixel(rep, along, cy - out, before); Pixel(rep, along, cy + out, after); }
  int lines = 0;
  NSMutableString *trace = [NSMutableString string];
  for (NSInteger i = -reach; i <= reach; i++)
    {
      if (row) Pixel(rep, cx + i, along, p); else Pixel(rep, along, cy + i, p);
      BOOL line = Diff(p, before) > 0.03 && Diff(p, after) > 0.03;
      if (line) lines++;
      [trace appendFormat: @"%s%02lx%02lx%02lx", line ? "*" : " ", (unsigned long)p[0], (unsigned long)p[1], (unsigned long)p[2]];
    }
  printf("     %s %s%s%s: %d line px |%s |\n", [direction UTF8String], kind ? [kind UTF8String] : "(no kind)",
         divider ? " divider=" : "", divider ? [divider UTF8String] : "", lines, [trace UTF8String]);
  [w orderOut: nil];
  return lines;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      for (NSString *pack in @[ @"", @"NeXT", @"macOS" ])
        {
          PinRolePack([pack length] ? pack : nil);
          const char *pn = [pack length] ? [pack UTF8String] : "fallback";
          char what[200];
          /* The bare divider's own line (a theme may draw it 2px wide)
             is the yardstick: a side pane adds none to it. */
          int plain = LinesAcross(nil, @"row", nil);
          snprintf(what, sizeof what, "%s pack, no kind: the divider's line is still drawn", pn);
          Expect(what, plain >= 1);
          struct { NSString *kind, *dir; } cases[] = {
            { @"sidebar", @"row" }, { @"inspector", @"row" }, { @"bottom-panel", @"column" } };
          for (unsigned i = 0; i < 3; i++)
            {
              int n = LinesAcross(cases[i].kind, cases[i].dir, nil);
              snprintf(what, sizeof what, "%s pack, kind=\"%s\": one line between the pane and the content (%d px, a bare divider %d)",
                       pn, [cases[i].kind UTF8String], n, plain);
              Expect(what, n >= 1 && n <= plain);
            }
        }
      PinRolePack(nil);
#else
      printf("ok   macOS draws its own divider (skipped)\n");
#endif
      if (gFail == 0) printf("SPLITEDGELINE OK\n");
    }
  return gFail ? 1 : 0;
}
