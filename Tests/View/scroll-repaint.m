/* Wheel-scrolling a <scroll> redraws only what scrolled (cromatic-theme,
   2026-12-18: every step of dense-list in TrellisPreview redrew the
   whole 640x480 window). The gallery's dense-list is loaded in a 640x480
   window with a toolbar, as TrellisPreview shows it; each step is a
   scroll-wheel event sent to the scroll view, then the window's update
   (toolbar validation) and display, as the run loop does. Repaint
   requests (-setNeedsDisplayInRect:) and drawing
   (-displayRectIgnoringOpacity:inContext:) are counted per view class.
   It copies on scroll only when what's behind the list is one solid
   colour (Tests/View/scroll-repaint-tint.trellis, run with "tint": a
   half-transparent box, where it mustn't), and either way the window
   after scrolling matches a full redraw pixel for pixel. Prints the
   counts, and SCROLLREPAINT OK when a step draws less than half the
   window and asks no unchanged toolbar item to repaint. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRWindowHeader.h"

#ifndef GNUSTEP
/* AppKit's scroll views are layer-backed: nothing to copy, nothing to
   test here. */
int main(void)
{
  printf("SCROLLREPAINT OK (GNUstep only: AppKit's scroll views are layer-backed)\n");
  return 0;
}
#else
static NSMutableDictionary *gAsk, *gAskArea, *gDraw, *gDrawArea;
static BOOL gCounting;

static void Add(NSMutableDictionary *n, NSMutableDictionary *a, id view, NSRect r)
{
  NSString *k = NSStringFromClass([view class]);
  n[k] = @([n[k] integerValue] + 1);
  a[k] = @([a[k] doubleValue] + MAX(0, NSWidth(r)) * MAX(0, NSHeight(r)));
}

static IMP gAskIMP, gDrawIMP;
static void AskHook(id self, SEL _cmd, NSRect r)
{
  if (gCounting) Add(gAsk, gAskArea, self, NSIntersectionRect(r, [self bounds]));
  ((void (*)(id, SEL, NSRect))gAskIMP)(self, _cmd, r);
}
static void DrawHook(id self, SEL _cmd, NSRect r, NSGraphicsContext *c)
{
  if (gCounting) Add(gDraw, gDrawArea, self, NSIntersectionRect(r, [self bounds]));
  ((void (*)(id, SEL, NSRect, NSGraphicsContext *))gDrawIMP)(self, _cmd, r, c);
}

/* Pixels of the window's content as they are on screen (GNUstep reads
   the backing store; it doesn't draw). */
static NSBitmapImageRep *Grab(NSWindow *w)
{
  NSView *v = [w contentView];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  return rep;
}

static long Differ(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  if ([a pixelsWide] != [b pixelsWide] || [a pixelsHigh] != [b pixelsHigh]) return -1;
  long n = 0;
  for (NSInteger y = 0; y < [a pixelsHigh]; y++)
    for (NSInteger x = 0; x < [a pixelsWide]; x++)
      {
        NSUInteger p[4] = {0}, q[4] = {0};
        [a getPixel: p atX: x y: y];
        [b getPixel: q atX: x y: y];
        for (int k = 0; k < 3; k++)
          if (labs((long)p[k] - (long)q[k]) > 2) { n++; break; }
      }
  return n;
}

@interface Tools : NSObject <NSToolbarDelegate>
@end
@implementation Tools
- (void)noop:(id)sender {}
- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)t { return @[ @"a", @"b", @"c" ]; }
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)t { return @[ @"a", @"b", @"c" ]; }
- (NSToolbarItem *)toolbar:(NSToolbar *)t itemForItemIdentifier:(NSString *)ident willBeInsertedIntoToolbar:(BOOL)flag
{
  /* An app's own toolbar: with plain NSToolbarItems, gui 0.32.0 repaints
     every button after every event (see TRToolbarItem). */
  NSToolbarItem *i = [[TRToolbarItem alloc] initWithItemIdentifier: ident];
  [i setLabel: [ident uppercaseString]];
  [i setImage: [NSImage imageNamed: @"NSApplicationIcon"]];
  [i setTarget: self];
  [i setAction: @selector(noop:)];
  return i;
}
@end

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gAsk = [NSMutableDictionary new]; gAskArea = [NSMutableDictionary new];
      gDraw = [NSMutableDictionary new]; gDrawArea = [NSMutableDictionary new];
      Method m = class_getInstanceMethod([NSView class], @selector(setNeedsDisplayInRect:));
      gAskIMP = method_setImplementation(m, (IMP)AskHook);
      m = class_getInstanceMethod([NSView class], @selector(displayRectIgnoringOpacity:inContext:));
      gDrawIMP = method_setImplementation(m, (IMP)DrawHook);

      NSString *path = argc > 1 ? [NSString stringWithUTF8String: argv[1]] : @"Tests/Packs/gallery/dense-list.trellis";
      NSError *err = nil;
      NSString *src = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: &err];
      TRMarkupDocument *doc = src ? [TRMarkupDocument documentWithString: src name: [path lastPathComponent] error: &err] : nil;
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load %s: %s\n", [path UTF8String], [[err description] UTF8String]); return 1; }

      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 640, 480)
                                                styleMask: NSTitledWindowMask | NSResizableWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      /* Held until exit: tearing down a window with a toolbar, gui 0.32.0
         releases it once too often (a zombie message at the end, not in
         Trellis). */
      static NSWindow *keep;
      keep = w;
      /* A document without a <window-header> gets a plain toolbar. */
      Tools *tools = [Tools new];
      if (argc > 2 && strcmp(argv[2], "tint") == 0)
        {
          NSToolbar *tb = [[NSToolbar alloc] initWithIdentifier: @"scroll-repaint"];
          [tb setDelegate: tools];
          [w setToolbar: tb];
        }
      [root setFrame: [[w contentView] bounds]];
      [root setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [[w contentView] addSubview: root];
      [w orderFront: nil];
      [root layoutTrellis];
      [w display];
      for (int i = 0; i < 5; i++)
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];

      TRScrollBox *sv = nil;
      NSMutableArray *todo = [NSMutableArray arrayWithObject: root];
      while ([todo count] && sv == nil)
        {
          NSView *v = todo[0]; [todo removeObjectAtIndex: 0];
          if ([v isKindOfClass: [TRScrollBox class]]) sv = (TRScrollBox *)v;
          [todo addObjectsFromArray: [v subviews]];
        }
      if (sv == nil) { printf("FAIL no <scroll>\n"); return 1; }
      NSRect wf = [[[w contentView] superview] bounds];
      double windowArea = NSWidth(wf) * NSHeight(wf);
      NSPoint at = [sv convertPoint: NSMakePoint(NSMidX([sv bounds]), NSMidY([sv bounds])) toView: nil];

      int steps = 0;
      double worst = 0;
      CGFloat y0 = NSMinY([[sv contentView] bounds]);
      gCounting = YES;
      for (int dir = 0; dir < 2; dir++)
        for (int i = 0; i < 10; i++)
          {
            NSDictionary *before = [gDrawArea copy];
            NSEvent *e = [NSEvent mouseEventWithType: NSScrollWheel location: at modifierFlags: 0
                                           timestamp: 0 windowNumber: [w windowNumber] context: nil
                                         eventNumber: 0 clickCount: 1 pressure: 0
                                        buttonNumber: 0 deltaX: 0 deltaY: dir == 0 ? -1 : 1 deltaZ: 0];
            [NSApp sendEvent: e];
            [NSApp updateWindows];
            [w displayIfNeeded];
            steps++;
            /* This step's drawing, in the window's top view: a full
               redraw draws the frame view over the whole window. */
            NSString *top = NSStringFromClass([[[w contentView] superview] class]);
            double drawn = [gDrawArea[top] doubleValue] - [before[top] doubleValue];
            worst = MAX(worst, drawn);
          }
      gCounting = NO;

      /* What's on screen after scrolling by copying must be what a full
         redraw draws: scroll down three steps (stopping off the start),
         read the window, redraw it all, read it again. */
      for (int i = 0; i < 3; i++)
        {
          NSEvent *e = [NSEvent mouseEventWithType: NSScrollWheel location: at modifierFlags: 0
                                         timestamp: 0 windowNumber: [w windowNumber] context: nil
                                       eventNumber: 0 clickCount: 1 pressure: 0
                                      buttonNumber: 0 deltaX: 0 deltaY: -1 deltaZ: 0];
          [NSApp sendEvent: e];
          [NSApp updateWindows];
          [w displayIfNeeded];
        }
      NSBitmapImageRep *scrolled = Grab(w);
      [(NSView *)[w contentView] display];
      NSBitmapImageRep *fresh = Grab(w);
      long stale = Differ(scrolled, fresh);
      /* The check itself: a deliberately stale picture must differ. */
      [[w contentView] lockFocus];
      [[NSColor redColor] set];
      NSRectFill(NSMakeRect(20, 20, 40, 40));
      [[w contentView] unlockFocus];
      long canary = Differ(Grab(w), fresh);
      [(NSView *)[w contentView] display];
      CGFloat offset = NSMinY([[sv contentView] bounds]);
      CGFloat moved = fabs(NSMinY([[sv contentView] bounds]) - y0);

      printf("     %d steps; window %.0f px2; the window's top view drew at most %.0f px2 in a step\n", steps, windowArea, worst);
      printf("     the clip view's origin moved %.0f then back (0 if it never scrolled)\n", moved);
      NSArray *keys = [[[gDraw allKeys] arrayByAddingObjectsFromArray: [gAsk allKeys]] valueForKeyPath: @"@distinctUnionOfObjects.self"];
      keys = [keys sortedArrayUsingSelector: @selector(compare:)];
      printf("     %-34s %8s %12s %8s %12s\n", "class", "asks", "asked px2", "draws", "drawn px2");
      for (NSString *k in keys)
        printf("     %-34s %8ld %12.0f %8ld %12.0f\n", [k UTF8String], (long)[gAsk[k] integerValue], [gAskArea[k] doubleValue],
               (long)[gDraw[k] integerValue], [gDrawArea[k] doubleValue]);

      printf("     after 3 more steps (offset %.0f): %ld pixels differ from a full redraw; a deliberate stale square: %ld\n", offset, stale, canary);
      /* "tint": what's behind the list isn't one solid colour; it must
         not copy (and still draw right, checked above). */
      BOOL tint = argc > 2 && strcmp(argv[2], "tint") == 0;
      BOOL copies = [[sv contentView] copiesOnScroll];
      printf("     %s; the clip view %s on scroll\n", tint ? "half-transparent backdrop" : "solid backdrop", copies ? "copies" : "doesn't copy");
      int fail = 0;
      if (tint && copies) { printf("FAIL it copies over a half-transparent backdrop\n"); fail++; }
      if (offset == 0) { printf("FAIL the list didn't scroll\n"); fail++; }
      if (stale != 0) { printf("FAIL the scrolled window differs from a full redraw in %ld pixels\n", stale); fail++; }
      if (canary <= 0) { printf("FAIL the pixel check can't see a stale picture\n"); fail++; }
      NSInteger tbAsks = [gAsk[@"GSToolbarButton"] integerValue];
      if (!tint && worst > windowArea / 2) { printf("FAIL a scroll step redrew %.0f%% of the window\n", 100 * worst / windowArea); fail++; }
      if (tbAsks > 0) { printf("FAIL unchanged toolbar items asked to repaint %ld times\n", (long)tbAsks); fail++; }
      printf(fail ? "SCROLLREPAINT FAIL\n" : "SCROLLREPAINT OK\n");
      return fail ? 1 : 0;
    }
}
#endif
