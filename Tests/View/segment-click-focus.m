/* A click on a segment moves the keyboard mark there (password-manager:
   clicking "15 min" in an unfocused <segmented> selected it, but the
   focus ring went to the previously selected "5 min" until Right was
   pressed). Covers the click that becomes first responder, the instant
   click (release already in), the tracked click (AppKit's loop), a click
   while already focused, and an <action-bar> (no selection: the clicked
   segment). Prints SEGCLICK OK. */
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

@interface Owner : NSObject
@property (nonatomic) int calls;
@end
@implementation Owner
- (void)pick:(id)sender { (void)sender; self.calls++; }
@end

@interface NSView (TRSegFocus)
- (NSInteger)trellisFocusedSegment;
@end

static NSPoint SegmentCentre(NSSegmentedControl *c, NSInteger i)
{
  CGFloat total = 0, x = 0;
  NSInteger n = [c segmentCount];
  for (NSInteger s = 0; s < n; s++) total += [c widthForSegment: s];
  CGFloat scale = total > 0 ? NSWidth([c bounds]) / total : 1;
  if (total <= 0) return NSMakePoint(NSWidth([c bounds]) * (i + 0.5) / n, NSMidY([c bounds]));
  for (NSInteger s = 0; s < i; s++) x += [c widthForSegment: s] * scale;
  return NSMakePoint(x + [c widthForSegment: i] * scale / 2, NSMidY([c bounds]));
}

/* The press with its release already in the queue first (libs-back),
   handled at once by Trellis's instant path. */
static void InstantClick(NSControl *c, NSPoint inControl)
{
  NSWindow *w = [c window];
  NSPoint p = [c convertPoint: inControl toView: nil];
  NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
  NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: p modifierFlags: 0 timestamp: ts
                               windowNumber: [w windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 0];
  NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: p modifierFlags: 0 timestamp: ts + 0.001
                                 windowNumber: [w windowNumber] context: nil eventNumber: 2 clickCount: 1 pressure: 1];
  [NSApp sendEvent: up];
  [c mouseDown: down];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSLeftMouseUpMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                    inMode: NSDefaultRunLoopMode dequeue: YES])) { }
}

/* An ordinary press: the release is queued after it, and AppKit's own
   tracking loop takes it. */
static void TrackedClick(NSControl *c, NSPoint inControl)
{
  NSWindow *w = [c window];
  NSPoint p = [c convertPoint: inControl toView: nil];
  NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
  NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: p modifierFlags: 0 timestamp: ts
                                 windowNumber: [w windowNumber] context: nil eventNumber: 3 clickCount: 1 pressure: 1];
  NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: p modifierFlags: 0 timestamp: ts + 0.05
                               windowNumber: [w windowNumber] context: nil eventNumber: 4 clickCount: 1 pressure: 0];
  [NSApp postEvent: up atStart: NO];
  [c mouseDown: down];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSLeftMouseUpMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                    inMode: NSDefaultRunLoopMode dequeue: YES])) { }
}

static NSWindow *Host(TRBoxView *root)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 200, 460, 80) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 460, 80)];
  [root layoutTrellis];
  [w orderFront: nil];
  [root display];
  return w;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      Owner *o = [Owner new];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column style=\"align-items: flex-start\"><segmented id=\"seg\" no-outlet=\"yes\" action=\"pick:\" "
        @"items=\"1 min, 5 min, 15 min, 1 hour\" selected=\"5 min\"/></column>" name: @"s.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: o options: nil error: &err] : nil;
      NSSegmentedControl *sc = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"seg" inView: root];
      if (sc == nil) { printf("     load: %s\nSEGCLICK FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = Host(root);
      Expect("starts with 5 min selected", [sc selectedSegment] == 1);

      /* Unfocused: the click makes it first responder (as NSWindow does
         before -mouseDown:), which marks the old selection; the click
         must move the mark. */
      [w makeFirstResponder: sc];
      InstantClick(sc, SegmentCentre(sc, 2));
      printf("     instant click on 15 min: selected %ld, marked %ld\n", (long)[sc selectedSegment], (long)[sc trellisFocusedSegment]);
      Expect("instant click: 15 min selected and marked", [sc selectedSegment] == 2 && [sc trellisFocusedSegment] == 2);

      [w makeFirstResponder: nil];
      [w makeFirstResponder: sc];
      TrackedClick(sc, SegmentCentre(sc, 3));
      printf("     tracked click on 1 hour: selected %ld, marked %ld\n", (long)[sc selectedSegment], (long)[sc trellisFocusedSegment]);
      Expect("tracked click: 1 hour selected and marked", [sc selectedSegment] == 3 && [sc trellisFocusedSegment] == 3);

      TrackedClick(sc, SegmentCentre(sc, 0));
      Expect("already focused: the mark follows the click", [sc selectedSegment] == 0 && [sc trellisFocusedSegment] == 0);

      /* Not first responder (an app that refuses focus): no mark. */
      [w makeFirstResponder: nil];
      InstantClick(sc, SegmentCentre(sc, 1));
      Expect("unfocused (no first responder): selected, nothing marked", [sc selectedSegment] == 1 && [sc trellisFocusedSegment] < 0);
      [w orderOut: nil];

      /* An action bar: no selection; the clicked segment is marked. */
      Owner *o2 = [Owner new];
      TRMarkupDocument *d2 = [TRMarkupDocument documentWithString:
        @"<column style=\"align-items: flex-start\"><action-bar id=\"bar\" no-outlet=\"yes\">"
        @"<button action=\"pick:\">Reply</button><button action=\"pick:\">Forward</button>"
        @"<button action=\"pick:\">Archive</button></action-bar></column>" name: @"b.trellis" error: &err];
      TRBoxView *r2 = d2 ? [TRLoader loadDocument: d2 owner: o2 options: nil error: &err] : nil;
      NSSegmentedControl *bar = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"bar" inView: r2];
      NSWindow *w2 = Host(r2);
      [w2 makeFirstResponder: bar];
      InstantClick(bar, SegmentCentre(bar, 2));
      printf("     action bar click on Archive: %d sent, marked %ld\n", o2.calls, (long)[bar trellisFocusedSegment]);
      Expect("action bar: the click acts and marks the clicked segment", o2.calls == 1 && [bar trellisFocusedSegment] == 2);
      [w2 orderOut: nil];
      printf(gFail ? "SEGCLICK FAIL\n" : "SEGCLICK OK\n");
      return gFail ? 1 : 0;
    }
}
