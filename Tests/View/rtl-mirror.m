/* dir="rtl" mirrors what GNUstep doesn't (headless): the window header's
   toolbar (back and title on the right, the primary on the left), an
   <action-bar> (at the right end, its first command drawn rightmost, More
   at the left), a <segmented> and a <view-switcher> (the first item drawn
   and hit at the right; indexes stay in markup order), label and field text
   (right aligned; text-align: start and end follow the direction; a list
   row's title too), a check box's box (on the right) and a disclosure's
   chevron (pointing left, after its title). The same document ltr is unchanged.
   Prints RTLMIRROR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRWindowHeader.h"
#import "TRIcon.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.2];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

@interface Owner : NSObject
@property (nonatomic, copy) NSString *ran;
@end
@implementation Owner
- (void)noop:(id)s { (void)s; }
- (void)one:(id)s { (void)s; self.ran = @"one"; }
- (void)two:(id)s { (void)s; self.ran = @"two"; }
- (void)go:(id)s { (void)s; self.ran = @"go"; }
@end

/* A press and release at a point in the control, the release queued
   after the press: AppKit's own tracking (gnustep-gui hits the segments'
   frames as drawn). */
static void Click(NSControl *c, NSPoint inControl)
{
  NSWindow *w = [c window];
  NSPoint p = [c convertPoint: inControl toView: nil];
  NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
  NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: p modifierFlags: 0 timestamp: ts
                                 windowNumber: [w windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 1];
  NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: p modifierFlags: 0 timestamp: ts + 0.05
                               windowNumber: [w windowNumber] context: nil eventNumber: 2 clickCount: 1 pressure: 0];
  [NSApp postEvent: up atStart: NO];
  [c mouseDown: down];
}

static NSEvent *Key(NSWindow *w, unichar c)
{
  NSString *chars = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: chars charactersIgnoringModifiers: chars
                         isARepeat: NO keyCode: 0];
}

static NSRect InRoot(NSView *v, NSView *r) { return [v convertRect: [v bounds] toView: r]; }

@interface TRSegmentedControl (RTLTest)
- (NSRect)tr_rectForSegment:(NSInteger)seg;
- (NSInteger)tr_segmentAtPoint:(NSPoint)p;
@end

/* The control's pixels, one per point; the mean x (points, from the
   left) of the pixels that pass. */
static CGFloat MeanX(NSView *v, BOOL (^pass)(CGFloat r, CGFloat g, CGFloat b))
{
  NSRect b = [v bounds];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
  [v cacheDisplayInRect: b toBitmapImageRep: rep];
  CGFloat k = [rep pixelsWide] / NSWidth(b);
  double sum = 0; long n = 0;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        if (c && pass([c redComponent], [c greenComponent], [c blueComponent])) { sum += x / k; n++; }
      }
  return n ? sum / n : -1;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      for (NSString *dir in @[ @"ltr", @"rtl" ])
        {
          BOOL rtl = [dir isEqualToString: @"rtl"];
          NSString *src = [NSString stringWithFormat:
            @"<column dir=\"%@\" style=\"padding: 8px; gap: 6px\">"
            @"<window-header title=\"Inbox\"><button id=\"back\" no-outlet=\"yes\" icon=\"back\" a11y-label=\"Back\" action=\"noop:\"/>"
            @"<button id=\"new\" no-outlet=\"yes\" kind=\"primary\" action=\"noop:\">New</button></window-header>"
            @"<action-bar id=\"ab\" no-outlet=\"yes\"><button action=\"one:\">One</button><button action=\"two:\">Two</button>"
            @"<button kind=\"primary\" action=\"go:\">Go</button></action-bar>"
            @"<label id=\"lb\" no-outlet=\"yes\" style=\"width: 300px\">Label</label>"
            @"<label id=\"st\" no-outlet=\"yes\" style=\"width: 300px; text-align: start\">Start</label>"
            @"<label id=\"en\" no-outlet=\"yes\" style=\"width: 300px; text-align: end\">End</label>"
            @"<field id=\"tf\" no-outlet=\"yes\" style=\"width: 300px\" placeholder=\"Type\"/>"
            @"<checkbox id=\"cb\" no-outlet=\"yes\">Check</checkbox>"
            @"<disclosure title=\"More options\"><label>Inside</label></disclosure>"
            @"<button id=\"ib\" no-outlet=\"yes\" icon=\"back\">Back</button>"
            @"<row><button id=\"k1\" no-outlet=\"yes\">K1</button><button id=\"k2\" no-outlet=\"yes\">K2</button><button id=\"k3\" no-outlet=\"yes\">K3</button></row>"
            @"<row-list heading=\"Rows\"><list-row title=\"Row title\" meta=\"Mon\"/></row-list>"
            @"<segmented id=\"sg\" no-outlet=\"yes\" style=\"width: 300px\"><item>A</item><item>B</item><item>C</item></segmented>"
            @"<view-switcher id=\"vs\" no-outlet=\"yes\"><view-item title=\"One\" selected=\"yes\"/><view-item title=\"Two\"/><view-item title=\"Three\"/></view-switcher>"
            @"</column>", dir];
          NSError *e = nil;
          Owner *o = [Owner new];
          TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"rtl.trellis" error: &e]
                                          owner: o options: nil error: &e];
          if (b == nil) { printf("load: %s\n", [[e localizedDescription] UTF8String]); return 1; }
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          [w setContentView: b];
          [w orderFront: nil];
          Turn();
          printf("     %s\n", [dir UTF8String]);
          CGFloat W = NSWidth([b bounds]);
          NSRect back = InRoot([TRLoader viewWithIdentifier: @"back" inView: b], b);
          NSRect nw = InRoot([TRLoader viewWithIdentifier: @"new" inView: b], b);
          printf("     back %s, new %s\n", [NSStringFromRect(back) UTF8String], [NSStringFromRect(nw) UTF8String]);
          Expect(rtl ? "header: back on the right, the primary on the left" : "header: back on the left, the primary on the right",
                 rtl ? (NSMinX(back) > W / 2 && NSMaxX(nw) < W / 2) : (NSMaxX(back) < W / 2 && NSMinX(nw) > W / 2));

          TRActionBar *ab = (TRActionBar *)[TRLoader viewWithIdentifier: @"ab" inView: b];
          NSRect abr = InRoot(ab, b);
          printf("     action bar %s\n", [NSStringFromRect(abr) UTF8String]);
          Expect(rtl ? "action bar at the right end" : "action bar at the left end",
                 rtl ? fabs(NSMaxX(abr) - (W - 8)) < 1 : fabs(NSMinX(abr) - 8) < 1);
          NSRect r0 = [ab tr_rectForSegment: 0], r2 = [ab tr_rectForSegment: 2];
          Expect(rtl ? "...One drawn rightmost, Go leftmost" : "...One drawn leftmost, Go rightmost",
                 rtl ? NSMinX(r0) > NSMinX(r2) : NSMinX(r0) < NSMinX(r2));
          Expect("...a press at One's place hits One", [ab tr_segmentAtPoint: NSMakePoint(NSMidX(r0), NSMidY(r0))] == 0);
          /* The accent fill (Go, the primary) is where Go is drawn. */
          CGFloat accent = MeanX(ab, ^BOOL(CGFloat r, CGFloat g, CGFloat bl) { return bl > 0.6 && bl - r > 0.3; });
          printf("     accent at %.1f, Go's segment %s\n", accent, [NSStringFromRect(r2) UTF8String]);
          Expect("...the accent fill is drawn under Go", accent >= NSMinX(r2) && accent <= NSMaxX(r2));
          [ab trellisActivateSegment: 0];
          Expect("...segment 0 still runs One", [o.ran isEqualToString: @"one"]);

          for (NSString *ident in @[ @"sg", @"vs" ])
            {
              TRSegmentedControl *sc = (TRSegmentedControl *)[TRLoader viewWithIdentifier: ident inView: b];
              NSRect f0 = [sc tr_rectForSegment: 0], fl = [sc tr_rectForSegment: [sc segmentCount] - 1];
              BOOL ok = rtl ? NSMinX(f0) > NSMinX(fl) : NSMinX(f0) < NSMinX(fl);
              ok = ok && [sc tr_segmentAtPoint: NSMakePoint(NSMidX(f0), NSMidY(f0))] == 0;
              printf("     %s: first %s, last %s\n", [ident UTF8String], [NSStringFromRect(f0) UTF8String], [NSStringFromRect(fl) UTF8String]);
              Expect([[NSString stringWithFormat: @"<%@>: the first item %@ and hit there", [ident isEqualToString: @"sg"] ? @"segmented" : @"view-switcher",
                       rtl ? @"at the right" : @"at the left"] UTF8String], ok);
            }
          {
            TRSegmentedControl *sg = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"sg" inView: b];
            [sg setSelectedSegment: 1];
            NSRect sb = [sg bounds];
            Click(sg, NSMakePoint(rtl ? NSMaxX(sb) - 10 : NSMinX(sb) + 10, NSMidY(sb)));
            printf("     click near the %s end of <segmented>: segment %ld\n", rtl ? "right" : "left", (long)[sg selectedSegment]);
            Expect(rtl ? "a click at the right end of <segmented> selects the first item" : "a click at the left end of <segmented> selects the first item",
                   [sg selectedSegment] == 0);
            Click(sg, NSMakePoint(rtl ? NSMinX(sb) + 10 : NSMaxX(sb) - 10, NSMidY(sb)));
            Expect("...and at the other end the last", [sg selectedSegment] == 2);
          }
          {
            /* Drawing right to left reverses the segments for the theme and
               puts them back: the order and selection after a draw. */
            TRSegmentedControl *vs2 = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"vs" inView: b];
            [vs2 display];
            Expect("...after a draw the items keep their order and selection",
                   [[vs2 labelForSegment: 0] isEqualToString: @"One"] && [vs2 selectedSegment] == 0 && [vs2 isSelectedForSegment: 0]);
          }
          {
            /* The keyboard: the arrow toward the reading end moves the mark
               to the next item, and the focus ring is drawn round it. */
            TRSegmentedControl *sg = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"sg" inView: b];
            [sg setSelectedSegment: 0];
            [w makeKeyAndOrderFront: nil];
            BOOL took = [w makeFirstResponder: sg];
            NSInteger m0 = [sg trellisFocusedSegment];
            [sg keyDown: Key(w, rtl ? NSLeftArrowFunctionKey : NSRightArrowFunctionKey)];
            NSInteger m1 = [sg trellisFocusedSegment];
            NSRect ring = [sg trellisFocusRingRect], s1 = [sg tr_rectForSegment: 1], s0 = [sg tr_rectForSegment: 0];
            printf("     keyboard: took %d, mark %ld then %ld, ring %s\n", (int)took, (long)m0, (long)m1, [NSStringFromRect(ring) UTF8String]);
            Expect(rtl ? "Left moves the mark to the next item (B), drawn left of A" : "Right moves the mark to the next item (B), drawn right of A",
                   took && m0 == 0 && m1 == 1 && (rtl ? NSMinX(s1) < NSMinX(s0) : NSMinX(s1) > NSMinX(s0)));
            Expect("...and the focus ring is round it", NSEqualRects(ring, s1));
            [w makeFirstResponder: nil];
          }
          {
            /* Tab follows reading order: right to left, K1 is rightmost and
               K2 follows it. */
            NSView *k1 = [TRLoader viewWithIdentifier: @"k1" inView: b], *k2 = [TRLoader viewWithIdentifier: @"k2" inView: b];
            [w makeFirstResponder: k1];
            [w selectNextKeyView: nil];
            NSRect r1 = InRoot(k1, b), r2 = InRoot(k2, b);
            Expect(rtl ? "Tab: K1 (rightmost) then K2, to its left" : "Tab: K1 (leftmost) then K2, to its right",
                   [w firstResponder] == k2 && (rtl ? NSMinX(r1) > NSMinX(r2) : NSMinX(r1) < NSMinX(r2)));
            [w makeFirstResponder: nil];
          }
          /* The view switcher's selected item (the first) is drawn lighter. */
          TRSegmentedControl *vs = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"vs" inView: b];
          NSRect v0 = [vs tr_rectForSegment: 0];
          CGFloat light = MeanX(vs, ^BOOL(CGFloat r, CGFloat g, CGFloat bl) { return r > 0.95 && g > 0.95 && bl > 0.95; });
          printf("     selected drawn at %.1f, segment 0 %s\n", light, [NSStringFromRect(v0) UTF8String]);
          Expect("...the selected first item is drawn at its place", light < 0 || (light >= NSMinX(v0) && light <= NSMaxX(v0)));

          NSControl *lb = (NSControl *)[TRLoader viewWithIdentifier: @"lb" inView: b];
          NSControl *st = (NSControl *)[TRLoader viewWithIdentifier: @"st" inView: b];
          NSControl *en = (NSControl *)[TRLoader viewWithIdentifier: @"en" inView: b];
          NSControl *tf = (NSControl *)[TRLoader viewWithIdentifier: @"tf" inView: b];
          NSTextAlignment lead = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
          NSTextAlignment trail = rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
          printf("     alignment: label %d, start %d, end %d, field %d\n", (int)[lb alignment], (int)[st alignment], (int)[en alignment], (int)[tf alignment]);
          Expect("label text at the leading edge", [lb alignment] == lead || (!rtl && [lb alignment] == NSTextAlignmentNatural));
          Expect("text-align: start leads", [st alignment] == lead);
          Expect("text-align: end trails", [en alignment] == trail);
          Expect("field text at the leading edge", [tf alignment] == lead || (!rtl && [tf alignment] == NSTextAlignmentNatural));

          NSButton *cb = (NSButton *)[TRLoader viewWithIdentifier: @"cb" inView: b];
          Expect(rtl ? "check box: its box on the right" : "check box: its box on the left",
                 [cb imagePosition] == (rtl ? NSImageRight : NSImageLeft));
          /* A role's parts are styled before their box is in the tree: a
             list row's title, a disclosure's chevron (layout sets them). */
          NSView *rowTitle = nil, *toggle = nil;
          NSMutableArray *walk = [NSMutableArray arrayWithObject: b];
          while ([walk count])
            {
              NSView *x = [walk lastObject];
              [walk removeLastObject];
              [walk addObjectsFromArray: [x subviews]];
              if ([x isKindOfClass: [NSTextField class]] && [[(NSTextField *)x stringValue] isEqualToString: @"Row title"]) rowTitle = x;
              if ([x isKindOfClass: [NSButton class]] && [[(NSButton *)x title] isEqualToString: @"More options"]) toggle = x;
            }
          Expect("a list row's title at the leading edge",
                 rowTitle != nil && [(NSTextField *)rowTitle alignment] == (rtl ? NSTextAlignmentRight : NSTextAlignmentLeft));
          BOOL mir = NO;
          NSString *icon = toggle ? TRButtonIconName((NSButton *)toggle, &mir) : nil;
          printf("     disclosure toggle: icon %s mirrored %d position %d\n", [icon UTF8String], (int)mir, (int)[(NSButton *)toggle imagePosition]);
          Expect(rtl ? "a disclosure's chevron points left, after its title" : "a disclosure's chevron points right, before its title",
                 toggle != nil && mir == rtl && [(NSButton *)toggle imagePosition] == (rtl ? NSImageRight : NSImageLeft));
          [(NSButton *)toggle performClick: nil];
          Turn();
          icon = TRButtonIconName((NSButton *)toggle, &mir);
          Expect("...opened, it points down", [icon isEqualToString: @"chevron-down"]);
          [(NSButton *)toggle performClick: nil];
          Turn();
          icon = TRButtonIconName((NSButton *)toggle, &mir);
          Expect("...closed again, the reading end once more", [icon isEqualToString: @"chevron-right"] && mir == rtl);
          NSButton *ib = (NSButton *)[TRLoader viewWithIdentifier: @"ib" inView: b];
          Expect("an icon button's title keeps its centre", [ib alignment] != NSTextAlignmentRight || !rtl);
          [w close];
        }
      if (gFail == 0) printf("RTLMIRROR OK\n");
    }
  return gFail ? 1 : 0;
}
