/* -tr-divider-color and -tr-divider-active-color on a <split> (0.23,
   headless, GNUstep only: macOS draws its own divider). The pixels across a
   divider at rest, while the mouse drags it and with the keyboard. With
   neither set they're what they were: the theme's line, the same line
   dragged, and keyboardFocusIndicatorColor, compared with pictures of the
   code before the properties. Prints DIVIDERSTYLE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

@interface TRSplitView (DividerTest)
- (NSRect)rectOfDivider:(NSInteger)i;   /* TRSplitView.m */
@end

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

/* Takes the picture while the mouse holds a divider, then lets go. */
@interface Dragger : NSObject
{ @public NSBitmapImageRep *picture; NSPoint up; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static TRSplitView *gSplit;

static NSBitmapImageRep *Picture(void)
{
  [gSplit display];   /* GNUstep copies what the window shows */
  NSBitmapImageRep *rep = [gSplit bitmapImageRepForCachingDisplayInRect: [gSplit bounds]];
  [gSplit cacheDisplayInRect: [gSplit bounds] toBitmapImageRep: rep];
  return rep;
}
@implementation Dragger
- (void)look:(NSTimer *)t
{
  if (picture) return;   /* it repeats to wake the loop for the event posted here */
  (void)t;
  picture = Picture();
  [NSApp postEvent: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: up modifierFlags: 0 timestamp: 0 windowNumber: [gWin windowNumber]
                                        context: nil eventNumber: 0 clickCount: 1 pressure: 0] atStart: NO];
}
@end

static BOOL Load(NSString *divider, NSString *direction, NSString *style, NSString *panes)
{
  NSString *src = [NSString stringWithFormat:
    @"<column style=\"padding: 0\"><split id=\"sp\" no-outlet=\"yes\" style=\"flex-grow: 1; %@\" divider=\"%@\" direction=\"%@\">"
    @"<column class=\"a\"></column><column class=\"b\"></column><column class=\"c\"></column></split></column>"
    @"<style>.a { width: 100px; height: 80px; } .b { width: 100px; height: 80px; %@ } .c { flex-grow: 1 }</style>",
    style, divider, direction, panes];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
  gRoot = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
  if (gRoot == nil)
    {
      Expect([NSString stringWithFormat: @"loads: %@", [err localizedDescription]], NO);
      printf("DIVIDERSTYLE FAIL\n");
      exit(1);
    }
  [gWin makeFirstResponder: nil];
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWin makeKeyAndOrderFront: nil];
  gSplit = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: gRoot];
  return YES;
}

/* Divider k held by the mouse, without moving. */
static NSBitmapImageRep *Dragged(NSInteger k)
{
  NSRect r = [gSplit convertRect: [gSplit rectOfDivider: k] toView: nil];
  Dragger *d = [Dragger new];
  d->up = NSMakePoint(NSMidX(r), NSMidY(r));
  NSTimer *t = [NSTimer timerWithTimeInterval: 0.05 target: d selector: @selector(look:) userInfo: nil repeats: YES];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSEventTrackingRunLoopMode];
  [gSplit mouseDown: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: d->up modifierFlags: 0 timestamp: 0 windowNumber: [gWin windowNumber]
                                         context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
  [t invalidate];
  return d->picture;
}
/* A key through the application, so that it's the current event. */
static void Press(NSString *c)
{
  [NSApp postEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: [gWin windowNumber]
                                      context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0] atStart: NO];
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02] inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) break;
      [NSApp sendEvent: e];
    }
}
/* The split with the focus, and its first divider picked by a key that moves nothing. */
static NSBitmapImageRep *Keyed(void)
{
  [gWin makeFirstResponder: gSplit];
  Press(@"[");
  Press(@"]");
  return Picture();
}

/* The colours across divider k, from 3 points before its middle to 3 after,
   a quarter of the way along it: "#rrggbb ..." */
static NSArray *Across(NSBitmapImageRep *rep, NSInteger k)
{
  BOOL row = gSplit.direction == TRSplitDirectionRow;
  NSRect d = [gSplit rectOfDivider: k], b = [gSplit bounds];
  CGFloat scale = [rep pixelsHigh] / NSHeight(b);
  NSMutableArray *a = [NSMutableArray array];
  for (int i = -3; i <= 3; i++)
    {
      NSPoint p = row ? NSMakePoint(NSMidX(d) + i, NSHeight(b) / 4) : NSMakePoint(NSWidth(b) / 4, NSMidY(d) + i);
      if (![gSplit isFlipped]) p.y = NSHeight(b) - p.y;
      NSUInteger px[5] = { 0 };
      [rep getPixel: px atX: (NSInteger)(p.x * scale) y: (NSInteger)(p.y * scale)];
      [a addObject: [NSString stringWithFormat: @"#%02lx%02lx%02lx", (unsigned long)px[0], (unsigned long)px[1], (unsigned long)px[2]]];
    }
  return a;
}
static NSUInteger Count(NSArray *a, NSString *c)
{
  NSUInteger n = 0;
  for (NSString *s in a) if ([s isEqual: c]) n++;
  return n;
}
static void Show(const char *what, NSArray *a) { printf("     %s: %s\n", what, [[a componentsJoinedByString: @" "] UTF8String]); }
/* All of a picture's colours in one number. */
static unsigned long Sum(NSBitmapImageRep *rep)
{
  unsigned long h = 5381;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSUInteger px[5] = { 0 };
        [rep getPixel: px atX: x y: y];
        h = (((h * 33 + px[0]) * 33) + px[1]) * 33 + px[2];
      }
  return h;
}

/* Without the two properties a split draws as it did before them: every
   kind of divider, both directions, three kinds of pane, each at rest,
   held by the mouse and with the keyboard (54 pictures), against
   Tests/View/divider-style.ref. That file was written by this test on the
   code before the properties. If a new gnustep-gui draws dividers another
   way, look at the pictures, then write it again:
     scripts/run-headless.sh obj/gui-tests/divider-style --reference | grep "^divider " > Tests/View/divider-style.ref */
static void Reference(BOOL write)
{
  NSString *path = @"Tests/View/divider-style.ref";
  NSArray *was = [[NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL] componentsSeparatedByString: @"\n"];
  if (!write) Expect(@"there is a reference (run it from the repository's root)", [was count] > 1);
  NSUInteger same = 0, n = 0;
  for (NSString *dir in @[ @"row", @"column" ])
    for (NSString *div in @[ @"thin", @"thick", @"pane" ])
      for (NSString *pane in @[ @"", @"background-color: #ffffff", @"border: 1px solid #00ff00" ])
        {
          Load(div, dir, @"", pane);
          NSBitmapImageRep *reps[3];
          reps[0] = Picture();
          reps[1] = Dragged(1);
          reps[2] = Keyed();
          const char *when[3] = { "at rest", "held", "keyboard" };
          for (int i = 0; i < 3; i++)
            {
              NSString *line = [NSString stringWithFormat: @"divider %@ %@ [%@] %s: %016lx", dir, div, pane, when[i], Sum(reps[i])];
              n++;
              if (write) { printf("%s\n", [line UTF8String]); continue; }
              if ([was containsObject: line]) { same++; continue; }
              printf("FAIL not as before: %s\n", [line UTF8String]);
              Show("its first divider", Across(reps[i], 0));
              Show("its second", Across(reps[i], 1));
            }
        }
  if (!write) Expect([NSString stringWithFormat: @"without the properties, %lu of %lu pictures are as before", (unsigned long)same, (unsigned long)n], n == 54 && same == n);
}

static void Check(void)
{
  NSString *both = @"-tr-divider-color: #ff0000; -tr-divider-active-color: #0000ff";
  for (NSString *dir in @[ @"row", @"column" ])
    for (NSString *div in @[ @"thin", @"thick" ])
      {
        NSString *n = [NSString stringWithFormat: @"%@ %@: ", dir, div];
        Load(div, dir, @"", @"background-color: #ffffff");
        NSRect was = [gSplit rectOfDivider: 1];
        NSBitmapImageRep *rest = Picture(), *drag = Dragged(1);
        Expect([n stringByAppendingString: @"with neither, dragging looks like resting"], drag != nil && Sum(rest) == Sum(drag));
        Load(div, dir, both, @"background-color: #ffffff");
        Expect([n stringByAppendingString: @"the dividers don't move"], NSEqualRects(was, [gSplit rectOfDivider: 1]));
        NSArray *a = Across(Picture(), 1);
        Show("at rest", a);
        Expect([n stringByAppendingString: @"the line has its colour"], Count(a, @"#ff0000") >= 1 && Count(a, @"#0000ff") == 0);
        NSBitmapImageRep *held = Dragged(1);
        a = Across(held, 1);
        Show("held", a);
        Expect([n stringByAppendingString: @"held, the active colour"], Count(a, @"#0000ff") >= 1 && Count(a, @"#ff0000") == 0);
        Expect([n stringByAppendingString: @"...and only that divider"], Count(Across(held, 0), @"#ff0000") >= 1 && Count(Across(held, 0), @"#0000ff") == 0);
        Expect([n stringByAppendingString: @"let go, the line again"], Count(Across(Picture(), 1), @"#ff0000") >= 1 && Count(Across(Picture(), 1), @"#0000ff") == 0);
        NSBitmapImageRep *keyed = Keyed();
        Show("keyboard", Across(keyed, 0));
        Expect([n stringByAppendingString: @"the keyboard's divider too"], Count(Across(keyed, 0), @"#0000ff") >= 1 && Count(Across(keyed, 1), @"#0000ff") == 0);
      }

  Load(@"pane", @"row", both, @"");
  NSRect d = [gSplit rectOfDivider: 1];
  NSBitmapImageRep *rep = Picture();
  NSUInteger px[5] = { 0 };
  CGFloat scale = [rep pixelsHigh] / NSHeight([gSplit bounds]);
  [rep getPixel: px atX: (NSInteger)(NSMidX(d) * scale) y: (NSInteger)(NSMidY(d) * scale)];
  Expect(@"pane: the grip has the line's colour", px[0] > 200 && px[1] < 60 && px[2] < 60);

  Load(@"thin", @"row", both, @"border: 1px solid #00ff00");
  NSArray *a = Across(Picture(), 1);
  Show("beside a border", a);
  Expect(@"beside a pane's border, no second line", Count(a, @"#ff0000") == 0);
  Expect(@"...but the active colour shows", Count(Across(Dragged(1), 1), @"#0000ff") >= 1);

  /* A window that opens with the split as its first key view: no bar. */
  Load(@"thin", @"row", both, @"");
  Press(@"x");
  Dragged(1);   /* the last event is a mouse's */
  [gWin makeFirstResponder: gSplit];
  Expect(@"focus that no key gave shows no bar", [gWin firstResponder] == gSplit && Count(Across(Picture(), 0), @"#0000ff") == 0);
  Press(@"]");
  Expect(@"...until a key is pressed there", Count(Across(Picture(), 1), @"#0000ff") >= 1);
  [gWin makeFirstResponder: nil];
  Expect(@"...and it goes with the focus", Count(Across(Picture(), 1), @"#0000ff") == 0);

  Load(@"thin", @"row", @"", @"");
  unsigned long plain = Sum(Picture()), plainKeyed = Sum(Keyed());
  Load(@"thin", @"row", @"-tr-divider-color: nonsense; -tr-divider-active-color: nonsense", @"");
  Expect(@"a colour that isn't one: as if not set", Sum(Picture()) == plain && Sum(Keyed()) == plainKeyed);
}
#endif

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 300) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      if (argc > 1 && strcmp(argv[1], "--reference") == 0) { Reference(YES); return 0; }
      Check();
      Reference(NO);
      [gWin close];
#else
      (void)argc; (void)argv;
      Expect(@"macOS draws its own divider (skipped)", YES);
#endif
    }
  printf(gFail ? "DIVIDERSTYLE FAIL (%d)\n" : "DIVIDERSTYLE OK\n", gFail);
  return gFail != 0;
}
