/* Repaint on change (headless). A layout pass repaints only what changed,
   and what changed is repainted: after each change (a box resized, hidden,
   shown, restyled, a label's text, a nested move, the window resized) the
   pixels in the window match a fresh render of the same tree, and a pass
   where nothing changed draws no box at all. A virtual list scrolled far
   enough to recycle its rows, and one with an item reloaded to new text,
   matches a fresh render too, and scrolling by one pixel lays out no row.

   Prints REPAINT OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#import "TRLoader.h"
#import <objc/runtime.h>
#include <unistd.h>
#include <fcntl.h>

/* Counts every -[TRBoxView layoutTrellis] that does work (a root's), for
   boxes the test doesn't create itself (a scroll box's content box). */
static long gRootLayouts = 0;
static IMP gLayoutIMP;
static void CountingLayout(id self, SEL _cmd)
{
  if ([(TRBoxView *)self rootBox] == self) gRootLayouts++;
  ((void (*)(id, SEL))gLayoutIMP)(self, _cmd);
}

static int gFail = 0;
static long gDraws = 0;

static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface CountBox : TRBoxView
@end

/* Counts -setNeedsDisplay:YES on itself. */
static long gMarks = 0;
@interface MarkBox : TRBoxView
@end
@implementation MarkBox
- (void)setNeedsDisplay:(BOOL)flag { if (flag) gMarks++; [super setNeedsDisplay: flag]; }
@end
@implementation CountBox
- (void)drawRect:(NSRect)r { gDraws++; [super drawRect: r]; }
@end

static void Frame(NSWindow *w)
{
  /* Run the loop for 30 ms of wall time: -runMode:beforeDate: returns
     after the first source it handles, so three calls can end before a
     frame deadline (16.7 ms) fires a deferred layout. */
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.03];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
  [w displayIfNeeded];
}

/* What the window shows now, without redrawing anything. */
#ifdef GNUSTEP
static NSBitmapImageRep *OnScreen(NSView *v)
{
  [v lockFocus];
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [v bounds]];
  [v unlockFocus];
  return rep;
}
#else
#include <dlfcn.h>
typedef CGImageRef (*WLCI)(CGRect, uint32_t, uint32_t, uint32_t);
/* Cocoa: views are layer-backed and -initWithFocusedViewRect: returns nil;
   read the composited window from the window server instead. */
static NSBitmapImageRep *OnScreen(NSView *v)
{
  /* Commit pending layer drawing ([CATransaction flush], looked up at run
     time so check-view needs no QuartzCore link). */
  [NSClassFromString(@"CATransaction") performSelector: @selector(flush)];
  usleep(50000);
  static WLCI fn; if (!fn) fn = (WLCI)dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
  if (!fn) { fprintf(stderr, "no CGWindowListCreateImage\n"); return nil; }
  /* CGWindowListCreateImage is unavailable in the macOS 15 SDK but still
     in CoreGraphics; capturing our own window needs no permission. */
  CGImageRef img = fn(CGRectNull, kCGWindowListOptionIncludingWindow,
                      (CGWindowID)[[v window] windowNumber],
                      kCGWindowImageBoundsIgnoreFraming | kCGWindowImageNominalResolution);
  if (img == NULL) return nil;
  /* Copy the pixels now: the image can track the live window surface. */
  size_t W = CGImageGetWidth(img), H = CGImageGetHeight(img);
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: W pixelsHigh: H
      bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO colorSpaceName: NSDeviceRGBColorSpace
      bytesPerRow: W * 4 bitsPerPixel: 32];
  CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
  CGContextRef ctx = CGBitmapContextCreate([rep bitmapData], W, H, 8, W * 4, cs, kCGImageAlphaPremultipliedLast);
  CGContextDrawImage(ctx, CGRectMake(0, 0, W, H), img);
  CGContextRelease(ctx); CGColorSpaceRelease(cs); CGImageRelease(img);
  return rep;
}
#endif

/* The same tree drawn from scratch. */
#ifdef GNUSTEP
static NSBitmapImageRep *Fresh(NSView *v)
{
  [v display];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  return rep;
}
#else
static void MarkAll(NSView *v) { [v setNeedsDisplay: YES]; for (NSView *s in [v subviews]) MarkAll(s); }
/* Cocoa: redraw every view, then read the window the same way as OnScreen. */
static NSBitmapImageRep *Fresh(NSView *v)
{
  MarkAll(v);
  [v display];
  return OnScreen(v);
}
#endif

/* Pixels that differ by more than a rounding error. */
static NSInteger Differ(NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  if (a == nil || b == nil) return -1;
  NSInteger w = MIN([a pixelsWide], [b pixelsWide]);
  NSInteger h = MIN([a pixelsHigh], [b pixelsHigh]);
  NSInteger n = 0;
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      {
        NSColor *p = [[a colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *q = [[b colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if (fabs([p redComponent] - [q redComponent]) > 0.1
            || fabs([p greenComponent] - [q greenComponent]) > 0.1
            || fabs([p blueComponent] - [q blueComponent]) > 0.1)
          n++;
      }
  return n;
}

static long gLayouts = 0;
static NSString *gReloaded = nil;
static NSInteger gRowCount = 500;
static long gVirtualUpdates = 0;
static IMP gUpdateIMP;
static void CountingUpdate(id self, SEL _cmd, TRVirtualAnchor a, BOOL use)
{
  gVirtualUpdates++;
  ((void (*)(id, SEL, TRVirtualAnchor, BOOL))gUpdateIMP)(self, _cmd, a, use);
}

@interface CountRow : TRBoxView
@end
@implementation CountRow
- (void)layoutTrellis { gLayouts++; [super layoutTrellis]; }
@end

@interface RowSource : NSObject <TRVirtualDataSource>
@end
@implementation RowSource
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return gRowCount; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  NSTextField *t = [[v subviews] objectAtIndex: 0];
  if (i == 3 && gReloaded != nil) { [t setStringValue: gReloaded]; return; }
  [t setStringValue: (i % 3 == 0)
    ? [NSString stringWithFormat: @"Row %ld has a longer title that wraps onto a second line", (long)i]
    : [NSString stringWithFormat: @"Row %ld", (long)i]];
}
@end

/* Restyles a box from a background thread (NSThread's block initializer
   is marked non-portable on GNUstep). */
@interface OffThread : NSObject
- (void)restyle:(TRBoxView *)box;
@end
@implementation OffThread
- (void)restyle:(TRBoxView *)box { [box setStyleDeclarations: @"padding: 2px"]; }
@end

static void Check(const char *what, NSWindow *w, NSView *root)
{
  Frame(w);
  NSBitmapImageRep *now = OnScreen(root);
  NSInteger d = Differ(now, Fresh(root));
  char buf[200];
  snprintf(buf, sizeof buf, "%s: window matches a fresh render (%ld pixels differ)", what, (long)d);
  Expect(buf, d == 0);
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 200)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      CountBox *root = [[CountBox alloc] initWithStyle:
        @"flex-direction: row; flex-wrap: wrap; gap: 6px; padding: 8px; "
        @"align-items: flex-start; background-color: #ffffff"];
      CountBox *a = [[CountBox alloc] initWithStyle: @"background-color: #d02020"];
      CountBox *b = [[CountBox alloc] initWithStyle: @"background-color: #2040d0"];
      CountBox *card = [[CountBox alloc] initWithStyle:
        @"flex-direction: column; padding: 4px; gap: 4px; border-radius: 6px; "
        @"background-color: #e0e0e0"];
      CountBox *dot = [[CountBox alloc] initWithStyle: @"background-color: #20a040"];
      NSTextField *label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [label setStringValue: @"Short"];
      [label setEditable: NO];
      [label setBezeled: NO];
      [label setDrawsBackground: NO];
      [[label cell] setWraps: YES];
      [root addSubview: a style: @"width: 100px; height: 40px"];
      [root addSubview: b style: @"width: 60px; height: 40px"];
      [root addSubview: card style: @"width: 120px"];
      [card addSubview: dot style: @"width: 20px; height: 20px"];
      [card addSubview: label style: @""];
      [w setContentView: root];
      [w orderFront: nil];
#ifndef GNUSTEP
      /* Let the window server finish bringing the window in before the
         first read-back. */
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
#endif
      [root layoutTrellis];
      [w display];
      Check("first display", w, root);

      gDraws = 0;
      for (int i = 0; i < 5; i++) { [root layoutTrellis]; Frame(w); }
      Expect("a layout pass that changes nothing draws no box", gDraws == 0);

      [root setStyleDeclarations: @"width: 160px; height: 40px" forSubview: a];
      Check("a box grows and its sibling moves", w, root);

      /* A change while the run loop tracks an event (a slider drag, an
         open menu) is laid out and drawn in that same turn. */
      [root setStyleDeclarations: @"width: 130px; height: 40px" forSubview: a];
      [[NSRunLoop currentRunLoop] runMode: NSEventTrackingRunLoopMode
                               beforeDate: [NSDate distantPast]];
      Expect("a change is laid out in one turn of the event-tracking run loop",
             fabs(NSWidth([a frame]) - 130) < 0.5);
      Check("... and drawn", w, root);
      [root setStyleDeclarations: @"width: 160px; height: 40px" forSubview: a];
      Check("a box grows back", w, root);

      [root setHidden: YES forSubview: a];
      Check("a box is hidden", w, root);

      [root setHidden: NO forSubview: a];
      Check("a box is shown again", w, root);

      [b setStyleDeclarations: @"background-color: #20c0c0"];
      Check("a box's background changes", w, root);

      [card setStyleDeclarations: @"flex-direction: row; padding: 4px; gap: 4px; "
                                  @"border-radius: 6px; background-color: #e0e0e0"];
      Check("a nested child moves inside a rounded box", w, root);

      [label setStringValue: @"A much longer value that wraps onto more lines"];
      Check("a label's text grows", w, root);

      [w setContentSize: NSMakeSize(240, 220)];
      Check("the window narrows", w, root);

      [w setContentSize: NSMakeSize(320, 200)];
      Check("the window widens", w, root);

      Expect("an opaque square box says it is opaque", [a isOpaque]);
      Expect("a rounded box does not", ![card isOpaque]);
      [b setStyleDeclarations: @"background-color: rgba(0, 0, 255, 0.5)"];
      Expect("a translucent box does not", ![b isOpaque]);
      Check("a box turns translucent", w, root);

      /* A virtual list: rows recycled while scrolling, one reloaded. */
      NSWindow *lw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 260, 240)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [lw setReleasedWhenClosed: NO];
      TRVirtualBox *vb = [[TRVirtualBox alloc] initWithMode: TRVirtualModeList];
      [vb setContainerDeclarations: @"gap: 2px; padding: 4px; background-color: #ffffff" error: NULL];
      vb.estimatedSize = 30;
      [vb registerViewFactory: ^NSView *{
          CountRow *row = [[CountRow alloc] initWithStyle:
            @"padding: 4px; background-color: #f0f0ff; border: 1px solid #8080c0"];
          NSTextField *t = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
          [t setEditable: NO];
          [t setBezeled: NO];
          [t setDrawsBackground: NO];
          [[t cell] setWraps: YES];
          [row addSubview: t style: @""];
          return row;
        } forKind: @"default"];
      RowSource *src = [RowSource new];
      [lw setContentView: vb];
      vb.dataSource = src;
      [vb updateVirtualContent];
      [lw orderFront: nil];
#ifndef GNUSTEP
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
#endif
      [lw display];
      NSClipView *clip = [vb contentView];
      Check("a virtual list, first display", lw, vb);
      for (int i = 1; i <= 30; i++)
        {
          [clip scrollToPoint: NSMakePoint(0, i * 37)];
          [vb reflectScrolledClipView: clip];
          Frame(lw);
        }
      Check("a virtual list after scrolling far enough to recycle rows", lw, vb);
      gLayouts = 0;
      CGFloat y = [clip bounds].origin.y;
      for (int i = 1; i <= 10; i++)
        {
          [clip scrollToPoint: NSMakePoint(0, y + i)];
          [vb reflectScrolledClipView: clip];
          Frame(lw);
        }
      Expect("scrolling a virtual list by one pixel lays out no row", gLayouts <= (TestPixel() > 0 ? 1 : 0))   /* at 1.25x a new row comes into reach */;
      [clip scrollToPoint: NSMakePoint(0, 0)];
      [vb reflectScrolledClipView: clip];
      Frame(lw);
      gReloaded = @"Reloaded";
      [vb reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 3]];
      Check("a virtual list with a row reloaded to shorter text", lw, vb);
      gReloaded = @"Reloaded with much longer text that takes two or three lines in this narrow list";
      [vb reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 3]];
      Check("a virtual list with a row reloaded to longer text", lw, vb);

      /* Batched changes: one update for the lot, the anchor kept. */
      gReloaded = nil;
      [clip scrollToPoint: NSMakePoint(0, 30 * 37)];
      [vb reflectScrolledClipView: clip];
      Frame(lw);
      NSInteger topBefore = (NSInteger)vb.visibleRange.location;
      Method um = class_getInstanceMethod([TRVirtualBox class], @selector(updateWithAnchor:use:));
      gUpdateIMP = method_setImplementation(um, (IMP)CountingUpdate);
      gVirtualUpdates = 0;
      [vb performBatchUpdates: ^{
          gRowCount += 3;
          [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
          [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 2]];
          [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 4]];
          gRowCount -= 1;
          [vb removeItemsAtIndexes: [NSIndexSet indexSetWithIndex: 1]];
        }];
      long batched = gVirtualUpdates;
      gVirtualUpdates = 0;
      gRowCount += 2;
      [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
      [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
      long unbatched = gVirtualUpdates;
      method_setImplementation(um, gUpdateIMP);
      char vbuf[200];
      snprintf(vbuf, sizeof vbuf, "four changes in -performBatchUpdates: update once (%ld; two outside: %ld)",
               batched, unbatched);
      Expect(vbuf, batched == 1 && unbatched == 2);
      snprintf(vbuf, sizeof vbuf, "... and items inserted above keep the top row in view (%ld -> %ld)",
               (long)topBefore, (long)vb.visibleRange.location);
      Expect(vbuf, (NSInteger)vb.visibleRange.location == topBefore + 4);
      Frame(lw);
      Check("... and the window matches a fresh render", lw, vb);

      /* Boxes built before they are nested (cards filled, then added) each
         scheduled a layout while they were roots; those must not each lay
         the whole tree out again once nested. */
      NSWindow *bw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [bw setReleasedWhenClosed: NO];
      CountRow *broot = [[CountRow alloc] initWithStyle:
        @"flex-direction: row; flex-wrap: wrap; gap: 4px; background-color: #ffffff"];
      [bw setContentView: broot];
      for (int c = 0; c < 20; c++)
        {
          CountRow *bcard = [[CountRow alloc] initWithStyle: @"flex-direction: column; padding: 2px"];
          for (int r = 0; r < 3; r++)
            {
              CountRow *brow = [[CountRow alloc] initWithStyle: @"height: 8px; background-color: #ddd"];
              [bcard addSubview: brow style: @""];
            }
          [broot addSubview: bcard style: @"width: 60px"];
        }
      [bw orderFront: nil];
#ifndef GNUSTEP
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
#endif
      gLayouts = 0;
      Frame(bw);
      Frame(bw);
      char lbuf[160];
      snprintf(lbuf, sizeof lbuf, "80 boxes built bottom-up lay out as one tree, once (%ld root layouts)",
               gLayouts);
      Expect(lbuf, gLayouts <= 2);
      Check("the bottom-up tree", bw, broot);

      /* A scroll box's content is laid out once per resize, not twice. */
      TRScrollBox *sb = [[TRScrollBox alloc] initWithFrame: NSMakeRect(0, 0, 200, 150)];
      CountRow *inner = [[CountRow alloc] initWithStyle: @"height: 400px; background-color: #eee"];
      [[sb contentBox] addSubview: inner style: @""];
      [broot addSubview: sb style: @"width: 200px; height: 150px"];
      Frame(bw);
      Method m = class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis));
      gLayoutIMP = method_setImplementation(m, (IMP)CountingLayout);
      gRootLayouts = 0;
      for (int i = 0; i < 10; i++)
        [sb setFrameSize: NSMakeSize(200 + i + 1, 150)];
      snprintf(lbuf, sizeof lbuf, "10 resizes of a scroll box lay its content out at most 10 times (%ld)",
               gRootLayouts);
      Expect(lbuf, gRootLayouts > 0 && gRootLayouts <= 10);
      /* -setFrame: too: Cocoa's goes through -setFrameSize:, which must not
         add a second layout. */
      gRootLayouts = 0;
      for (int i = 0; i < 10; i++)
        [sb setFrame: NSMakeRect(0, 0, 220 + i + 1, 150)];
      snprintf(lbuf, sizeof lbuf, "10 -setFrame: resizes of a scroll box: at most 10 layouts (%ld)",
               gRootLayouts);
      Expect(lbuf, gRootLayouts > 0 && gRootLayouts <= 10);
      TRBoxView *loose = [[TRBoxView alloc] initWithStyle: @"padding: 2px"];
      [loose addSubview: [[TRBoxView alloc] initWithStyle: @"height: 10px"] style: @""];
      gRootLayouts = 0;
      for (int i = 0; i < 10; i++)
        [loose setFrame: NSMakeRect(0, 0, 100 + i + 1, 50)];
      snprintf(lbuf, sizeof lbuf, "10 -setFrame: resizes of a root box: at most 10 layouts (%ld)",
               gRootLayouts);
      Expect(lbuf, gRootLayouts > 0 && gRootLayouts <= 10);
      method_setImplementation(m, gLayoutIMP);

      /* A change from another thread is reported, with where it came from
         (NSLog on stderr, captured here). */
      int fds[2];
      if (pipe(fds) == 0)
        {
          fflush(stderr);
          int saved = dup(2);
          dup2(fds[1], 2);
          TRBoxView *off = [[TRBoxView alloc] initWithStyle: @"padding: 1px"];
          NSThread *t = [[NSThread alloc] initWithTarget: [OffThread new]
                                                selector: @selector(restyle:)
                                                  object: off];
          [t start];
          for (int i = 0; i < 200 && ![t isFinished]; i++) usleep(5000);
          fflush(stderr);
          dup2(saved, 2);
          close(saved);
          close(fds[1]);
          fcntl(fds[0], F_SETFL, O_NONBLOCK);
          char buf[8192];
          ssize_t n = read(fds[0], buf, sizeof buf - 1);
          close(fds[0]);
          buf[n > 0 ? n : 0] = 0;
          Expect("a change off the main thread is reported",
                 strstr(buf, "off the main thread") != NULL);
        }

      /* A paint-only change (background, border colour, text colour)
         repaints without a layout; a size or font change still lays out. */
      {
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 100)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        CountRow *proot = [[CountRow alloc] initWithStyle: @"padding: 4px; gap: 4px; background-color: #fff"];
        CountRow *pbox = [[CountRow alloc] initWithStyle: @"width: 50px; height: 20px; background-color: #c00"];
        NSTextField *plabel = [[NSTextField alloc] initWithFrame: NSZeroRect];
        [plabel setStringValue: @"Paint"];
        [plabel setBezeled: NO];
        [plabel setDrawsBackground: NO];
        [proot addSubview: pbox style: @""];
        [proot addSubview: plabel style: @""];
        [pw setContentView: proot];
        [pw orderFront: nil];
        Frame(pw);
        gLayouts = 0;
        [pbox setStyleDeclarations: @"width: 50px; height: 20px; background-color: #0c0; border-radius: 3px"];
        [proot setStyleDeclarations: @"color: #00f" forSubview: plabel];
        Frame(pw);
        Expect("a paint-only change lays nothing out", gLayouts == 0);
        Check("... and repaints", pw, proot);
        [pbox setStyleDeclarations: @"width: 70px; height: 20px; background-color: #0c0"];
        Frame(pw);
        Expect("a size change still lays out", gLayouts >= 1);
        gLayouts = 0;
        [proot setStyleDeclarations: @"font-size: 20px" forSubview: plabel];
        Frame(pw);
        Expect("a font change still lays out", gLayouts >= 1);
        Check("... and draws the bigger text in place", pw, proot);
        [pw orderOut: nil];
      }

      /* Style strings come in pairs: ...error: reports, the short form
         raises. */
      TRBoxView *eb = [[TRBoxView alloc] initWithStyle: @"padding: 1px"];
      NSView *child = [[NSView alloc] initWithFrame: NSZeroRect];
      [eb addSubview: child style: @""];
      NSError *err = nil;
      Expect("-setStyleDeclarations:error: reports a bad declaration",
             ![eb setStyleDeclarations: @"padding: 2px; widht: 3px" error: &err]
             && [err.domain isEqualToString: TRStyleErrorDomain]
             && err.code == TRStyleErrorInvalidDeclaration);
      err = nil;
      Expect("... and a view that isn't a subview",
             ![eb setStyleDeclarations: @"width: 3px" forSubview: [NSView new] error: &err]
             && err.code == TRStyleErrorNotASubview);
      Expect("... and accepts good declarations",
             [eb setStyleDeclarations: @"width: 3px" forSubview: child error: NULL]
             && [eb addConditionalStyle: @"width: 4px" when: @"(min-width: 10px)" error: NULL]);
      BOOL raised = NO;
      @try { [eb setStyleDeclarations: @"widht: 3px"]; }
      @catch (NSException *e) { raised = [[e name] isEqualToString: NSInvalidArgumentException]; }
      Expect("-setStyleDeclarations: still raises on a bad declaration", raised);

      /* -layoutTrellisIfNeeded lays out only when a change is pending,
         and right away (frames can be read after it). */
      {
        /* Let layouts other parts of this test left pending run first. */
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
        TRBoxView *lr = [[TRBoxView alloc] initWithStyle: @"flex-direction: row; padding: 2px"];
        TRBoxView *lc = [[TRBoxView alloc] initWithStyle: @"width: 10px; height: 10px"];
        [lr addSubview: lc style: @""];
        [lr setFrame: NSMakeRect(0, 0, 200, 50)];
        [lr layoutTrellis];
        Expect("nothing pending after a layout", !lr.needsTrellisLayout);
        [lr setStyleDeclarations: @"width: 40px" forSubview: lc];
        Expect("a style change marks the tree", lr.needsTrellisLayout && lc.needsTrellisLayout);
        [lc layoutTrellisIfNeeded];
        Expect("-layoutTrellisIfNeeded (on any box) lays it out now",
               NSWidth([lc frame]) == 40 && !lr.needsTrellisLayout);
        long before = gRootLayouts;
        IMP saved = method_setImplementation(class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis)),
                                             (IMP)CountingLayout);
        gLayoutIMP = saved;
        [lr layoutTrellisIfNeeded];
        Expect("... and does nothing when nothing is pending", gRootLayouts == before);
        [lr setNeedsTrellisLayout];
        Expect("-setNeedsTrellisLayout marks it", lr.needsTrellisLayout);
        [lr layoutTrellisIfNeeded];
        Expect("... and the next -layoutTrellisIfNeeded lays out once", gRootLayouts == before + 1);
        /* The run loop's performer was taken off: it lays out nothing more. */
        before = gRootLayouts;
        [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
        Expect("no stale layout runs from the run loop afterwards", gRootLayouts == before);
        method_setImplementation(class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis)), saved);
      }

      /* Styling boxes while a tree is built, before it's in a window,
         marks nothing for display (it's drawn whole when it joins one);
         the first display shows the styles, and a restyle once it's in a
         window still repaints. */
      {
        TRBoxView *broot = [[TRBoxView alloc] initWithStyle:
          @"flex-direction: row; flex-wrap: wrap; gap: 4px; padding: 4px; background-color: #ffffff"];
        NSMutableArray *boxes = [NSMutableArray array];
        for (int i = 0; i < 20; i++)
          {
            MarkBox *m = [[MarkBox alloc] initWithStyle: @"width: 20px; height: 20px"];
            [broot addSubview: m];
            [boxes addObject: m];
          }
        gMarks = 0;
        for (MarkBox *m in boxes)
          [broot setStyleDeclarations: @"background-color: #20a040" forSubview: m];
        Expect("restyling boxes outside a window marks none of them", gMarks == 0);
        NSWindow *bw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 80)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [bw setReleasedWhenClosed: NO];
        [bw setContentView: broot];
        [broot setFrame: NSMakeRect(0, 0, 240, 80)];
        [bw orderFront: nil];
        Frame(bw);
        Check("... and the window shows their styles when it first draws", bw, broot);
        gMarks = 0;
        [broot setStyleDeclarations: @"background-color: #d02020" forSubview: boxes[3]];
        Expect("a restyle in a window still marks the box", gMarks >= 1);
        Frame(bw);
        Check("... and repaints it", bw, broot);
        [bw orderOut: nil];
      }
    }
  printf(gFail ? "REPAINT FAIL (%d)\n" : "REPAINT OK\n", gFail);
  return gFail ? 1 : 0;
}
