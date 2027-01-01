/* Zoom and pan gestures (TRGesture.h), headless: zoom-action= and
   pan-action= on a row, a background drag pans (with the child's
   data-key under the pointer), the wheel zooms with Ctrl and pans with
   Shift (GNUstep: wheel events built here; AppKit: phased trackpad
   swipes on a vertical-axis box and the row), a scroll view inside passes
   them up, load errors, and a rebuilt child with the same data-key moves
   from where the old one was. Mail's calendar timeline is the model
   (fake data). Prints GESTURES OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
#import "TRGesture.h"
#import <objc/runtime.h>

static NSString *const kSpec =
  @"<column no-outlet=\"yes\" id=\"root\">\n"
  @"<row no-outlet=\"yes\" id=\"timeline\" class=\"timeline\" zoom-action=\"timelineZoom:\" pan-action=\"timelinePan:\" gesture-axis=\"horizontal\">\n"
  @"  <column no-outlet=\"yes\" id=\"b1\" class=\"tl-bucket\" style=\"flex: 36 1 0px\" data-key=\"2027-01-04\" data-kind=\"day\">\n"
  @"    <button no-outlet=\"yes\" id=\"head1\" class=\"tl-head\" action=\"focusBucket:\">Today</button>\n"
  @"    <label no-outlet=\"yes\" id=\"l1\" class=\"l4\">Standup 9:00</label><label no-outlet=\"yes\" id=\"s1\" class=\"l1\">1</label>\n"
  @"  </column>\n"
  @"  <column no-outlet=\"yes\" id=\"b2\" class=\"tl-bucket\" style=\"flex: 18 1 0px\" data-key=\"2027-01-05\">\n"
  @"    <scroll no-outlet=\"yes\" id=\"body2\" class=\"tl-body\"><column><label>Review</label></column></scroll>\n"
  @"  </column>\n"
  @"  <column no-outlet=\"yes\" id=\"b3\" class=\"tl-bucket\" style=\"flex: 6 1 0px\" data-key=\"2027-02\">\n"
  @"    <label no-outlet=\"yes\" id=\"l3\" class=\"l4\">February</label><label no-outlet=\"yes\" id=\"s3\" class=\"l1\">Feb</label>\n"
  @"  </column>\n"
  @"</row>\n"
  @"</column>\n"
  @"<template no-outlet=\"yes\" id=\"bucket\"><column class=\"tl-bucket\"><label class=\"l4\">Day</label><label class=\"l1\">D</label></column></template>\n"
  @"<style>\n"
  @"  .timeline  { height: 200px; align-items: stretch; -tr-layout-transition: 200ms; }\n"
  @"  .tl-bucket { container-type: inline-size; }\n"
  @"  .tl-body   { flex: 1; }\n"
  @"  .l1 { display: none; }\n"
  @"  @container (max-width: 89px) { .l4 { display: none; } .l1 { display: flex; } }\n"
  @"</style>\n";

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray<TRGesture *> *gestures;
@end
@implementation Owner
- (instancetype)init { if ((self = [super init])) _gestures = [NSMutableArray array]; return self; }
- (void)timelineZoom:(id)sender { [_gestures addObject: sender]; }
- (void)timelinePan:(id)sender { [_gestures addObject: sender]; }
- (void)focusBucket:(id)sender { (void)sender; }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: window (base) coordinates are device pixels at
   a GNUstep scale factor (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

static void RunFor(double seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  while ([end timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]];
}

static NSView *V(NSView *root, NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: root]; }

static NSEvent *Mouse(NSEventType type, NSWindow *w, NSPoint pInWindow, NSTimeInterval t)
{
  return [NSEvent mouseEventWithType: type location: pInWindow modifierFlags: 0 timestamp: t
                        windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

#ifdef GNUSTEP
static NSEvent *Wheel(NSWindow *w, NSPoint pInWindow, NSUInteger mods, CGFloat dx, CGFloat dy)
{
  return [NSEvent mouseEventWithType: NSScrollWheel location: pInWindow modifierFlags: mods
                           timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [w windowNumber]
                             context: nil eventNumber: 0 clickCount: 0 pressure: 0
                        buttonNumber: 0 deltaX: dx deltaY: dy deltaZ: 0];
}
#else
/* A trackpad scroll, as AppKit gets it: continuous point deltas with a
   phase (or a momentum phase). Sent straight to a view: its location is
   not the pointer's, so these checks don't read childKey. The
   momentum phase is CoreGraphics' (kCGMomentumScrollPhase*). The phase
   is AppKit's, mapped to CoreGraphics' numbering (Changed is 4 in
   NSEventPhase but Ended in kCGScrollPhase*). */
static int64_t TRCGScrollPhase(NSUInteger phase)
{
  switch (phase)
    {
      case NSEventPhaseBegan:     return kCGScrollPhaseBegan;
      case NSEventPhaseChanged:   return kCGScrollPhaseChanged;
      case NSEventPhaseEnded:     return kCGScrollPhaseEnded;
      case NSEventPhaseCancelled: return kCGScrollPhaseCancelled;
      case NSEventPhaseMayBegin:  return kCGScrollPhaseMayBegin;
      default:                    return 0;
    }
}

static NSEvent *Swipe(NSUInteger phase, NSUInteger momentum, NSUInteger mods, int32_t dx, int32_t dy)
{
  CGEventRef c = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 2, dy, dx);
  CGEventSetIntegerValueField(c, kCGScrollWheelEventIsContinuous, 1);
  CGEventSetIntegerValueField(c, kCGScrollWheelEventPointDeltaAxis1, dy);
  CGEventSetIntegerValueField(c, kCGScrollWheelEventPointDeltaAxis2, dx);
  CGEventSetIntegerValueField(c, kCGScrollWheelEventScrollPhase, TRCGScrollPhase(phase));
  CGEventSetIntegerValueField(c, kCGScrollWheelEventMomentumPhase, (int64_t)momentum);
  CGEventSetFlags(c, (CGEventFlags)mods);
  NSEvent *e = [NSEvent eventWithCGEvent: c];
  CFRelease(c);
  return e;
}
#endif

static NSString *Phases(NSArray<TRGesture *> *gs)
{
  NSMutableString *s = [NSMutableString string];
  for (TRGesture *g in gs)
    [s appendString: g.phase == TRGesturePhaseBegan ? @"B" : g.phase == TRGesturePhaseChanged ? @"C" : @"E"];
  return s;
}

static NSString *LoadError(NSString *spec, id owner)
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"g.trellis" error: &err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: owner error: &err] : nil;
  return b ? nil : ([err localizedDescription] ?: @"(no message)");
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRBoxView setReducesMotionOverride: @NO];
      [TRBoxView setAnimationTimeOverride: @0];
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"timeline.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: owner error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 600, 200)];
      [root layoutTrellis];
      RunFor(0.05);
      TRBoxView *tl = (TRBoxView *)V(root, @"timeline");
      NSView *b1 = V(root, @"b1"), *b3 = V(root, @"b3");
      Expect("the row has both actions, aimed at the owner",
             [tl isKindOfClass: [TRBoxView class]] && sel_isEqual(tl.zoomAction, @selector(timelineZoom:))
             && sel_isEqual(tl.panAction, @selector(timelinePan:)) && tl.gestureTarget == owner
             && tl.gestureAxis == TRGestureAxisHorizontal);
      Expect("data-key and other data-* values are on the views",
             [[b1 tr_dataValueForName: @"key"] isEqualToString: @"2027-01-04"]
             && [[b1 tr_dataValueForName: @"kind"] isEqualToString: @"day"] && [b3 tr_dataValueForName: @"kind"] == nil);
      printf("     buckets: %.0f, %.0f wide\n", NSWidth([b1 frame]), NSWidth([b3 frame]));
      Expect("container queries per bucket: the wide one shows L4, the narrow one L1",
             ![V(root, @"l1") isHidden] && [V(root, @"s1") isHidden]
             && [V(root, @"l3") isHidden] && ![V(root, @"s3") isHidden]);

      /* A drag on bucket 1's label (its background, for a pan). */
      NSPoint inB1 = [b1 convertPoint: NSMakePoint(NSMidX([b1 bounds]), NSMaxY([b1 bounds]) - ([b1 isFlipped] ? 10 : 190)) toView: nil];
      NSPoint onLabel = [V(root, @"l1") convertPoint: NSMakePoint(5, 5) toView: nil];
      NSView *hit = [[[win contentView] superview] ?: [win contentView] hitTest: onLabel];
      Expect("a label in the row is background for a drag (hit: the row)", hit == tl);
      /* -hitTest: takes its superview's coordinates (points), not the
         window's (device pixels at a scale factor). */
      NSView *cvs = [[win contentView] superview];
      NSPoint (^InCvs)(NSPoint) = ^NSPoint (NSPoint p) { return cvs ? [cvs convertPoint: p fromView: nil] : p; };
      NSView *btnHit = [[win contentView] hitTest: InCvs([V(root, @"head1") convertPoint: NSMakePoint(5, 5) toView: nil])];
      Expect("a button in the row keeps its clicks", btnHit == V(root, @"head1"));
      Expect("a child box's background is the row's too (a rebuild mid-drag can't strand the drag)",
             [[win contentView] hitTest: InCvs(inB1)] == tl);
      [owner.gestures removeAllObjects];
      NSTimeInterval t0 = 100;
      [tl mouseDown: Mouse(NSEventTypeLeftMouseDown, win, onLabel, t0)];
      [tl mouseDragged: Mouse(NSEventTypeLeftMouseDragged, win, NSMakePoint(onLabel.x + 2 * K(win), onLabel.y), t0 + 0.01)];
      Expect("a 2pt move is still a click (no pan yet)", [owner.gestures count] == 0);
      [tl mouseDragged: Mouse(NSEventTypeLeftMouseDragged, win, NSMakePoint(onLabel.x + 20 * K(win), onLabel.y + K(win)), t0 + 0.02)];
      [tl mouseDragged: Mouse(NSEventTypeLeftMouseDragged, win, NSMakePoint(onLabel.x + 40 * K(win), onLabel.y), t0 + 0.03)];
      [tl mouseUp: Mouse(NSEventTypeLeftMouseUp, win, NSMakePoint(onLabel.x + 40 * K(win), onLabel.y), t0 + 0.04)];
      CGFloat sum = 0;
      for (TRGesture *g in owner.gestures) sum += g.panDelta;
      TRGesture *first = [owner.gestures firstObject], *last = [owner.gestures lastObject];
      printf("     drag: %s, sum %.1f, key %s, velocity %.0f\n", [Phases(owner.gestures) UTF8String], sum,
             [first.childKey UTF8String], last.velocity);
      Expect("a drag pans: began, changed..., ended, the deltas adding up to the drag",
             [Phases(owner.gestures) isEqualToString: @"BCCE"] && fabs(sum - 40) < 0.5 && first.kind == TRGestureKindPan);
      Expect("the gesture names the bucket under the pointer, the row and a velocity at release",
             [first.childKey isEqualToString: @"2027-01-04"] && first.view == tl && last.velocity > 100
             && last.zoomFactor == 1);

#ifdef GNUSTEP
      /* The wheel: Ctrl zooms, Shift pans, plain vertical is left alone. */
      [owner.gestures removeAllObjects];
      [V(root, @"l1") scrollWheel: Wheel(win, onLabel, NSControlKeyMask, 0, 1)];
      [V(root, @"l1") scrollWheel: Wheel(win, onLabel, NSControlKeyMask, 0, 1)];
      Expect("Ctrl+wheel up zooms in (from a label inside: it travels up)",
             [Phases(owner.gestures) isEqualToString: @"BC"] && owner.gestures[0].kind == TRGestureKindZoom
             && owner.gestures[0].zoomFactor > 1.05 && [owner.gestures[0].childKey isEqualToString: @"2027-01-04"]);
      [V(root, @"l1") scrollWheel: Wheel(win, onLabel, NSControlKeyMask, 0, -1)];
      Expect("Ctrl+wheel down zooms out", [owner.gestures lastObject].zoomFactor < 0.95);
      RunFor(0.45);
      Expect("a pause ends the wheel's gesture", [Phases(owner.gestures) isEqualToString: @"BCCE"]
             && [owner.gestures lastObject].kind == TRGestureKindZoom);
      [owner.gestures removeAllObjects];
      [tl scrollWheel: Wheel(win, onLabel, NSShiftKeyMask, 0, -2)];
      [tl scrollWheel: Wheel(win, onLabel, 0, 0, 3)];
      Expect("Shift+wheel pans; then a plain vertical scroll is no gesture",
             [Phases(owner.gestures) isEqualToString: @"B"] && owner.gestures[0].kind == TRGestureKindPan
             && owner.gestures[0].panDelta == -20);
      [tl scrollWheel: Wheel(win, onLabel, NSControlKeyMask, 0, 1)];
      Expect("switching to a zoom ends the pan first",
             [Phases(owner.gestures) isEqualToString: @"BEB"] && [owner.gestures lastObject].kind == TRGestureKindZoom);
      RunFor(0.45);
      [owner.gestures removeAllObjects];
      [tl scrollWheel: Wheel(win, onLabel, 0, -4, 0)];
      Expect("a horizontal (tilt) scroll pans", [owner.gestures count] == 1 && owner.gestures[0].panDelta == -40);
      RunFor(0.45);
      /* A scroll view inside: it keeps vertical scrolls, passes the rest up. */
      NSScrollView *body = (NSScrollView *)V(root, @"body2");
      NSPoint inBody = [body convertPoint: NSMakePoint(5, 5) toView: nil];
      [owner.gestures removeAllObjects];
      [body scrollWheel: Wheel(win, inBody, 0, 0, -1)];
      Expect("a vertical scroll in a scroll view inside stays there", [owner.gestures count] == 0);
      [body scrollWheel: Wheel(win, inBody, NSControlKeyMask, 0, 1)];
      [body scrollWheel: Wheel(win, inBody, NSShiftKeyMask, 0, 1)];
      Expect("Ctrl and Shift scrolls in it reach the row (zoom, then pan, in bucket 2)",
             [Phases(owner.gestures) isEqualToString: @"BEB"] && owner.gestures[0].kind == TRGestureKindZoom
             && [owner.gestures lastObject].kind == TRGestureKindPan
             && [owner.gestures[0].childKey isEqualToString: @"2027-01-05"]);
      RunFor(0.45);
#else
      /* AppKit trackpad scrolls (phased), on a vertical-axis box and on
         the horizontal row. */
      {
        Owner *vo = [Owner new];
        NSError *verr = nil;
        TRMarkupDocument *vdoc = [TRMarkupDocument documentWithString:
          @"<column no-outlet=\"yes\" id=\"vt\" pan-action=\"timelinePan:\" zoom-action=\"timelineZoom:\" gesture-axis=\"vertical\" style=\"height: 200px\">"
          @"<column no-outlet=\"yes\" id=\"vb1\" data-key=\"08:00\" style=\"flex: 1\"><label>Standup</label></column></column>"
          name: @"v.trellis" error: &verr];
        TRBoxView *vt = vdoc ? [TRLoader loadDocument: vdoc owner: vo error: &verr] : nil;
        [vt setFrame: NSMakeRect(0, 0, 300, 200)];
        [vt layoutTrellis];
        NSEvent *sw = Swipe(NSEventPhaseBegan, 0, 0, 0, -30);
        printf("     swipe: phase %lu, precise %d, dy %.1f\n", (unsigned long)[sw phase], (int)[sw hasPreciseScrollingDeltas], [sw scrollingDeltaY]);
        [vt scrollWheel: sw];
        [vt scrollWheel: Swipe(NSEventPhaseChanged, 0, 0, 0, -10)];
        [vt scrollWheel: Swipe(NSEventPhaseChanged, 0, 0, 20, 2)];
        [vt scrollWheel: Swipe(NSEventPhaseEnded, 0, 0, 0, 0)];
        CGFloat vsum = 0;
        for (TRGesture *g in vo.gestures) vsum += g.panDelta;
        printf("     vertical swipe: %s, sum %.1f\n", [Phases(vo.gestures) UTF8String], vsum);
        Expect("gesture-axis=vertical: a two-finger vertical swipe pans, began to ended, and stays a pan when it drifts across",
               vt != nil && [Phases(vo.gestures) isEqualToString: @"BCCE"] && vo.gestures[0].kind == TRGestureKindPan
               && [vo.gestures lastObject].kind == TRGestureKindPan && fabs(vsum + 40) < 0.5);
        [vo.gestures removeAllObjects];
        [vt scrollWheel: Swipe(NSEventPhaseNone, kCGMomentumScrollPhaseContinue, 0, 0, -12)];
        Expect("momentum after the swipe is not reported", [vo.gestures count] == 0);
        [vt scrollWheel: Swipe(NSEventPhaseBegan, 0, 0, -30, 0)];
        Expect("a horizontal swipe on a vertical-axis box is no gesture", [vo.gestures count] == 0);
        [vt scrollWheel: Swipe(NSEventPhaseEnded, 0, 0, 0, 0)];
        [vt scrollWheel: Swipe(NSEventPhaseBegan, 0, kCGEventFlagMaskControl, 0, 10)];
        [vt scrollWheel: Swipe(NSEventPhaseEnded, 0, kCGEventFlagMaskControl, 0, 0)];
        Expect("Ctrl with a swipe zooms on it", [Phases(vo.gestures) isEqualToString: @"BE"]
               && vo.gestures[0].kind == TRGestureKindZoom && vo.gestures[0].zoomFactor > 1.05);
        [owner.gestures removeAllObjects];
        [tl scrollWheel: Swipe(NSEventPhaseBegan, 0, 0, 0, -30)];
        [tl scrollWheel: Swipe(NSEventPhaseEnded, 0, 0, 0, 0)];
        Expect("a vertical swipe on the horizontal row is left alone", [owner.gestures count] == 0);
        [tl scrollWheel: Swipe(NSEventPhaseBegan, 0, 0, -25, 0)];
        [tl scrollWheel: Swipe(NSEventPhaseChanged, 0, 0, -5, 0)];
        [tl scrollWheel: Swipe(NSEventPhaseEnded, 0, 0, 0, 0)];
        Expect("a horizontal swipe on the row pans", [Phases(owner.gestures) isEqualToString: @"BCE"]
               && owner.gestures[0].kind == TRGestureKindPan && owner.gestures[0].panDelta == -25);
        [owner.gestures removeAllObjects];
      }
#endif

      /* Load errors. */
      Expect("a missing gesture action is a load error",
             [LoadError(@"<row zoom-action=\"nope:\"><label>x</label></row>", owner) rangeOfString: @"zoom-action 'nope:'"].location != NSNotFound);
      Expect("gesture actions on a control are an error",
             [LoadError(@"<column><label pan-action=\"timelinePan:\">x</label></column>", owner) rangeOfString: @"are for <row>, <column> and <box>"].location != NSNotFound);
      Expect("gesture-axis takes horizontal or vertical",
             [LoadError(@"<row gesture-axis=\"diagonal\"><label>x</label></row>", owner) rangeOfString: @"horizontal or vertical"].location != NSNotFound);

      /* A rebuild: Mail replaces the buckets with new views and weights.
         The one keeping its data-key moves from where the old one was. */
      NSRect oldB1 = [b1 frame];
      for (NSView *v in [[tl subviews] copy]) [v removeFromSuperview];
      NSView *n1 = [TRLoader instantiateTemplate: @"bucket" ofDocument: doc owner: owner error: &err];
      NSView *n2 = [TRLoader instantiateTemplate: @"bucket" ofDocument: doc owner: owner error: &err];
      [n1 tr_setDataValue: @"2027-01-03" forName: @"key"];
      [n2 tr_setDataValue: @"2027-01-04" forName: @"key"];
      [tl addSubview: n1 style: @"flex: 30 1 0px"];
      [tl addSubview: n2 style: @"flex: 10 1 0px"];
      [TRBoxView setAnimationTimeOverride: @50];
      [tl layoutTrellisAnimated];
      NSRect start2 = [n2 frame], start1 = [n1 frame];
      [TRBoxView setAnimationTimeOverride: @50.1];
      [root stepLayoutAnimation];
      NSRect mid2 = [n2 frame];
      [TRBoxView setAnimationTimeOverride: @51];
      [root stepLayoutAnimation];
      NSRect end2 = [n2 frame];
      printf("     keyed: x %.0f -> %.0f -> %.0f (old bucket at %.0f, %.0f wide; ends %.0f wide)\n",
             NSMinX(start2), NSMinX(mid2), NSMinX(end2), NSMinX(oldB1), NSWidth(oldB1), NSWidth(end2));
      Expect("a child with a departed sibling's data-key starts at its frame and animates",
             fabs(NSMinX(start2) - NSMinX(oldB1)) <= TestPixel() && fabs(NSWidth(start2) - NSWidth(oldB1)) <= TestPixel() && NSMinY(start2) == NSMinY(oldB1) && NSHeight(start2) == NSHeight(oldB1) && NSMinX(mid2) > NSMinX(oldB1) + 1 && NSMinX(mid2) < NSMinX(end2) - 1
             && TestIs(NSMinX(end2), 450) && TestIs(NSWidth(end2), 150));
      Expect("a child with a new key just appears", NSEqualRects(start1, [n1 frame]) && TestIs(NSWidth(start1), 450));
      Expect("the rebuilt buckets keep their container queries (450 wide: L4)",
             ![[n1 subviews][0] isHidden] && [[n1 subviews][1] isHidden]);

      [win close];
      if (gFail == 0) printf("GESTURES OK\n");
      else printf("GESTURES FAIL (%d)\n", gFail);
      return gFail ? 1 : 0;
    }
}
