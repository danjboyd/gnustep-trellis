/* Trellis's timers don't pile up in rarely-run modes. A timer made per
   use and added to NSModalPanelRunLoopMode or NSEventTrackingRunLoopMode
   stays in that mode's list after it fires, until the mode next runs:
   Mail saw "there are 1000 timers scheduled in mode
   NSModalPanelRunLoopMode" from bursts of deferred layouts. Counts every
   -addTimer:forMode: through bursts of deferred layouts, wheel notches
   and animated layouts, and checks each still does its job. Prints
   RUNLOOP-TIMERS OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
#import "TRGesture.h"
#import <objc/runtime.h>

extern NSUInteger TRDeadlineTimerCount(void);   /* TRBoxView.m */
extern NSUInteger TRArmedDeadlineCount(void);

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSCountedSet *gAdded;
static IMP gAddTimer;
static void CountAddTimer(id self, SEL _cmd, NSTimer *t, NSString *mode)
{
  [gAdded addObject: mode];
  ((void (*)(id, SEL, NSTimer *, NSString *))gAddTimer)(self, _cmd, t, mode);
}

static void RunFor(double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.002]];
}

@interface Owner : NSObject
@property (nonatomic) NSUInteger zooms, ends;
@end
@implementation Owner
- (void)zoom:(TRGesture *)g { if (g.phase == TRGesturePhaseEnded) _ends++; else _zooms++; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gAdded = [NSCountedSet new];
      Method m = class_getInstanceMethod([NSRunLoop class], @selector(addTimer:forMode:));
      gAddTimer = method_setImplementation(m, (IMP)CountAddTimer);
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column no-outlet=\"yes\" id=\"root\" style=\"padding: 8px\">"
        @"<row no-outlet=\"yes\" id=\"strip\" zoom-action=\"zoom:\" style=\"height: 60px; -tr-layout-transition: 50ms\">"
        @"<label no-outlet=\"yes\" id=\"a\">A</label><label no-outlet=\"yes\" id=\"b\">B</label></row></column>"
        name: @"t.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: owner error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root layoutTrellis];
      RunFor(0.05);
      TRBoxView *strip = (TRBoxView *)[TRLoader viewWithIdentifier: @"strip" inView: root];
      NSView *a = [TRLoader viewWithIdentifier: @"a" inView: root];

      /* Bursts: a change right after a layout is deferred to the frame. */
      [TRBoxView setReducesMotionOverride: @YES];
      [gAdded removeAllObjects];
      NSUInteger applied = 0;
      for (int i = 0; i < 60; i++)
        {
          [root layoutTrellis];
          CGFloat w = 20 + (i % 2) * 30;
          [strip setStyleDeclarations: [NSString stringWithFormat: @"width: %.0fpx", w] forSubview: a];
          RunFor(0.03);
          if (fabs(NSWidth([a frame]) - w) < 0.5) applied++;
        }
      printf("     deferred layouts: ModalPanel %lu, EventTracking %lu, Default %lu additions; %lu/60 applied\n",
             (unsigned long)[gAdded countForObject: NSModalPanelRunLoopMode],
             (unsigned long)[gAdded countForObject: NSEventTrackingRunLoopMode],
             (unsigned long)[gAdded countForObject: NSDefaultRunLoopMode], (unsigned long)applied);
      Expect("60 deferred layouts each ran, at the frame",
             applied == 60);
      Expect("...and added at most one timer to each rarely-run mode",
             [gAdded countForObject: NSModalPanelRunLoopMode] <= 1 && [gAdded countForObject: NSEventTrackingRunLoopMode] <= 1);

#ifdef GNUSTEP
      /* Wheel notches: each restarts the 0.3s pause that ends the gesture. */
      [gAdded removeAllObjects];
      NSPoint p = [strip convertPoint: NSMakePoint(5, 5) toView: nil];
      for (int i = 0; i < 60; i++)
        [strip scrollWheel: [NSEvent mouseEventWithType: NSScrollWheel location: p modifierFlags: NSControlKeyMask
                                              timestamp: 0 windowNumber: [win windowNumber] context: nil eventNumber: 0
                                             clickCount: 0 pressure: 0 buttonNumber: 0 deltaX: 0 deltaY: 1 deltaZ: 0]];
      RunFor(0.45);
      printf("     wheel: %lu zooms, %lu ends; EventTracking %lu additions\n", (unsigned long)owner.zooms,
             (unsigned long)owner.ends, (unsigned long)[gAdded countForObject: NSEventTrackingRunLoopMode]);
      Expect("60 Ctrl+wheel notches: one gesture, ended by the pause", owner.zooms == 60 && owner.ends == 1);
      Expect("...and at most one timer added to NSEventTrackingRunLoopMode", [gAdded countForObject: NSEventTrackingRunLoopMode] <= 1);
#endif

      /* Animated layouts, each run to the end. */
      [TRBoxView setReducesMotionOverride: @NO];
      [gAdded removeAllObjects];
      NSUInteger finished = 0;
      for (int i = 0; i < 20; i++)
        {
          CGFloat w = 30 + (i % 2) * 60;
          [strip setStyleDeclarations: [NSString stringWithFormat: @"width: %.0fpx", w] forSubview: a];
          [root layoutTrellisAnimated];
          NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 1.0];
          do { RunFor(0.01); } while ([root isAnimatingLayout] && [deadline timeIntervalSinceNow] > 0);
          if (![root isAnimatingLayout] && fabs(NSWidth([a frame]) - w) < 0.5) finished++;
        }
      printf("     animations: %lu/20 finished; ModalPanel %lu additions\n", (unsigned long)finished,
             (unsigned long)[gAdded countForObject: NSModalPanelRunLoopMode]);
      Expect("20 layout animations each ran to their end", finished == 20);
      Expect("...and at most two timers added to NSModalPanelRunLoopMode (animation, deferral)",
             [gAdded countForObject: NSModalPanelRunLoopMode] <= 2);

      /* Many boxes, each with a burst, then freed (rebuilt list rows):
         Mail saw one timer per such box stay in the rarely-run modes,
         5,000 after 45 minutes (mail-client). Now the deadlines share one
         timer per mode set. */
      [TRBoxView setReducesMotionOverride: @YES];
      [gAdded removeAllObjects];
      NSUInteger rowsApplied = 0;
      for (int i = 0; i < 150; i++)
        @autoreleasepool
          {
            TRBoxView *row = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                                @"<row no-outlet=\"yes\" style=\"padding: 4px\"><label no-outlet=\"yes\" id=\"x\">Row</label></row>"
                                name: @"r.trellis" error: &err] owner: owner error: &err];
            [win setContentView: row];
            [row layoutTrellis];
            NSView *x = [TRLoader viewWithIdentifier: @"x" inView: row];
            [row setStyleDeclarations: @"width: 33px" forSubview: x];   /* right after a layout: deferred */
            RunFor(0.025);
            if (fabs(NSWidth([x frame]) - 33) < 0.5 + TestPixel()) rowsApplied++;
          }
      [win setContentView: root];
      RunFor(0.05);
      printf("     150 rows with a burst each: %lu applied; ModalPanel %lu, EventTracking %lu additions; %lu shared deadline timers\n",
             (unsigned long)rowsApplied, (unsigned long)[gAdded countForObject: NSModalPanelRunLoopMode],
             (unsigned long)[gAdded countForObject: NSEventTrackingRunLoopMode], (unsigned long)TRDeadlineTimerCount());
      Expect("150 boxes, each with a deferred layout, then freed: each layout ran",
             rowsApplied == 150);
      Expect("...and no more timers were added to the rarely-run modes (one shared timer per mode set)",
             [gAdded countForObject: NSModalPanelRunLoopMode] <= 1 && [gAdded countForObject: NSEventTrackingRunLoopMode] <= 1
             && TRDeadlineTimerCount() <= 3);
      /* Boxes freed while their deadlines are armed (cardtable: a crash
         in the clock when a box went away mid-pulse during a drag). The
         clock outlives them, each deadline fires into nothing once and
         leaves, and the clock keeps working. */
      NSUInteger armedBefore = TRArmedDeadlineCount();
      for (int i = 0; i < 40; i++)
        @autoreleasepool
          {
            TRBoxView *row = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
                                @"<row no-outlet=\"yes\" style=\"padding: 4px\"><label no-outlet=\"yes\" id=\"x\">Row</label></row>"
                                name: @"f.trellis" error: &err] owner: owner error: &err];
            [win setContentView: row];
            [row layoutTrellis];
            NSView *x = [TRLoader viewWithIdentifier: @"x" inView: row];
            [row setStyleDeclarations: @"width: 41px" forSubview: x];   /* a deferred layout, armed */
            [win setContentView: root];                                /* the row goes, still armed */
          }
      RunFor(0.1);
      Expect("40 boxes freed with a deadline armed: no crash, and every deadline has left the clock",
             TRArmedDeadlineCount() <= armedBefore);
      if (a)
        {
          NSView *lx = a;
          [root layoutTrellis];
          [strip setStyleDeclarations: @"width: 29px" forSubview: lx];
          RunFor(0.05);
          Expect("...and the clock still runs a deadline after", fabs(NSWidth([lx frame]) - 29) < 0.5 + TestPixel());
        }
      [win close];
    }
  printf("%s\n", gFail ? "RUNLOOP-TIMERS FAIL" : "RUNLOOP-TIMERS OK");
  return gFail ? 1 : 0;
}
