/* dir="rtl" mirrors what GNUstep doesn't (headless): the window header's
   toolbar (back and title on the right, the primary on the left), an
   <action-bar> (at the right end, its first command rightmost, a press on
   a segment still runs that segment's command), label and field text
   (right aligned; text-align: start and end follow the direction), and a
   check box's box (on the right). The same document ltr is unchanged.
   Prints RTLMIRROR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRWindowHeader.h"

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

static NSRect InRoot(NSView *v, NSView *r) { return [v convertRect: [v bounds] toView: r]; }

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
          NSMutableArray *labels = [NSMutableArray array];
          for (NSInteger s = 0; s < [ab segmentCount]; s++) [labels addObject: [ab labelForSegment: s] ?: @""];
          printf("     action bar %s: %s\n", [NSStringFromRect(abr) UTF8String], [[labels componentsJoinedByString: @" "] UTF8String]);
          Expect(rtl ? "action bar at the right end" : "action bar at the left end",
                 rtl ? fabs(NSMaxX(abr) - (W - 8)) < 1 : fabs(NSMinX(abr) - 8) < 1);
          Expect(rtl ? "...its commands from the right: Go Two One" : "...its commands from the left: One Two Go",
                 [[labels componentsJoinedByString: @" "] isEqualToString: rtl ? @"Go Two One" : @"One Two Go"]);
          [ab trellisActivateSegment: 0];
          Expect(rtl ? "...the leftmost segment runs Go" : "...the leftmost segment runs One",
                 [o.ran isEqualToString: rtl ? @"go" : @"one"]);
          NSInteger ps = [ab trellisPrimarySegment];
          Expect("...the primary segment is Go's", ps >= 0 && [[ab labelForSegment: ps] isEqualToString: @"Go"]);
          o.ran = nil;
          [ab trellisActivateSegment: rtl ? 2 : 0];
          Expect("...One's segment runs One", [o.ran isEqualToString: @"one"]);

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
          [w close];
        }
      if (gFail == 0) printf("RTLMIRROR OK\n");
    }
  return gFail ? 1 : 0;
}
