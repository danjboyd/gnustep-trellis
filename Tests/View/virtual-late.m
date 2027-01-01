/* A <virtual> makes rows only once it has a size (0.23), and with
   wait-for-window="yes" not before it's in a window; a scroll asked for
   earlier happens then. A row under a held mouse button stays while it's
   scrolled away, as the focused one does, and goes once the button is up.
   Prints VIRTUALLATE OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* The mouse, as the test says it is. */
static NSUInteger gButtons;
static NSUInteger Buttons(id self, SEL _cmd) { return gButtons; }

@interface Rows : NSObject <TRVirtualDataSource>
@property (nonatomic) NSInteger count, configured;
@property (nonatomic) NSInteger first;          /* item 0's key */
@end
@implementation Rows
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return self.count; }
- (id)virtualBox:(TRVirtualBox *)b keyForItemAtIndex:(NSInteger)i { return @(self.first + i); }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  self.configured++;
  [(NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: v] setStringValue: [NSString stringWithFormat: @"%ld", (long)(self.first + i)]];
}
@end

static TRVirtualBox *List(NSString *more, Rows *rows, TRBoxView **root)
{
  NSString *src = [NSString stringWithFormat:
    @"<column><virtual id=\"v\" no-outlet=\"yes\" template=\"r\" estimated-size=\"30\" %@ style=\"flex: 1 1 0\">"
    @"<template id=\"r\"><row style=\"height: 20px\"><label id=\"n\">x</label></row></template></virtual></column>", more];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"late.trellis" error: &err];
  *root = [TRLoader loadDocument: d owner: nil error: &err];
  if (*root == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  TRVirtualBox *v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: *root];
  v.dataSource = rows;
  [v reloadData];
  return v;
}

static NSWindow *Window(NSView *root)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 200, 100) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  if (root) [w setContentView: root];
  [w makeKeyAndOrderFront: nil];
  return w;
}

static NSString *TopText(TRVirtualBox *v)
{
  NSView *r = [v viewForItemAtIndex: (NSInteger)v.visibleRange.location];
  return [(NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: r] stringValue];
}

static void Wait(NSTimeInterval s) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: s]]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      method_setImplementation(class_getClassMethod([NSEvent class], @selector(pressedMouseButtons)), (IMP)Buttons);
      TRBoxView *root = nil;

      Rows *a = [Rows new];
      a.count = 500;
      TRVirtualBox *v = List(@"", a, &root);
      Expect("no row is made before there's a size", a.configured == 0 && [v.realizedIndexes count] == 0);
      [root setFrame: NSMakeRect(0, 0, 200, 0)];
      [root layoutTrellis];
      Expect("nor with a width only", a.configured == 0);
      [root setFrame: NSMakeRect(0, 0, 200, 100)];
      [root layoutTrellis];
      printf("     %ld rows for 100 points, %ld configured\n", (long)[v.realizedIndexes count], (long)a.configured);
      Expect("with a size there are rows, each configured once, in a window or not",
             [v.realizedIndexes count] >= 5 && a.configured == (NSInteger)[v.realizedIndexes count] && [TopText(v) isEqualToString: @"0"]);
      NSInteger had = (NSInteger)[v.realizedIndexes count];
      [v setFrameSize: NSMakeSize(200, 0)];
      a.count = 3;
      [v reloadData];
      Expect("no size again: the rows of items that are left stay", [v.realizedIndexes count] == 3 && had > 3);
      a.count = 500;
      [v reloadData];
      [v setFrameSize: NSMakeSize(200, 100)];
      Expect("...and it goes on when it has one", (NSInteger)[v.realizedIndexes count] >= 5 && [TopText(v) isEqualToString: @"0"]);

      /* Scrolled before there's a size: by key when it has changed since. */
      Rows *b = [Rows new];
      b.count = 500;
      v = List(@"", b, &root);
      [v scrollToItemAtIndex: 200 position: TRVirtualScrollPositionTop];
      Expect("a scroll waits too", b.configured == 0);
      b.first = -10;       /* ten more came in above */
      b.count = 510;
      [v reloadData];
      [root setFrame: NSMakeRect(0, 0, 200, 100)];
      [root layoutTrellis];
      printf("     at the top: %s\n", [TopText(v) UTF8String]);
      Expect("...and goes to the same item", [TopText(v) isEqualToString: @"200"]);
      [v scrollToItemAtIndex: 5 position: TRVirtualScrollPositionTop];
      [root setFrame: NSMakeRect(0, 0, 200, 140)];
      [root layoutTrellis];
      Expect("...once", [TopText(v) isEqualToString: @"-5"]);

      Rows *c = [Rows new];
      c.count = 500;
      v = List(@"wait-for-window=\"yes\"", c, &root);
      [root setFrame: NSMakeRect(0, 0, 200, 100)];
      [root layoutTrellis];
      Expect("wait-for-window: a size isn't enough", v.waitsForWindow && c.configured == 0);
      NSWindow *w = Window(root);
      [root layoutTrellis];
      Expect("...in the window it has rows", c.configured > 0 && [TopText(v) isEqualToString: @"0"]);
      [w setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [root setFrame: NSMakeRect(0, 0, 200, 160)];
      [root layoutTrellis];
      [v scrollToItemAtIndex: 100 position: TRVirtualScrollPositionTop];
      Expect("...and works on out of it", [TopText(v) isEqualToString: @"100"]);
      [w close];

      /* A press. */
      Rows *p = [Rows new];
      p.count = 500;
      v = List(@"", p, &root);
      w = Window(root);
      [root layoutTrellis];
      NSView *row = [v viewForItemAtIndex: 1];
      NSPoint at = [row convertPoint: NSMakePoint(100, 10) toView: nil];
      gButtons = 1;
      /* Through the queue, so it's the app's current event. */
      [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: at modifierFlags: 0 timestamp: 0 windowNumber: [w windowNumber]
                                            context: nil eventNumber: 0 clickCount: 1 pressure: 1] atStart: YES];
      [NSApp sendEvent: [NSApp nextEventMatchingMask: NSLeftMouseDownMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 1]
                                              inMode: NSDefaultRunLoopMode dequeue: YES]];
      NSRect f = [row frame];
      [v scrollToItemAtIndex: 300 position: TRVirtualScrollPositionTop];
      Wait(0.4);
      [v scrollToItemAtIndex: 400 position: TRVirtualScrollPositionTop];
      Expect("a pressed row is kept, scrolled far away", [v viewForItemAtIndex: 1] == row && [row superview] != nil);
      Expect("...where it was", NSEqualRects([row frame], f));
      Expect("...and only that one", [v viewForItemAtIndex: 0] == nil && [v viewForItemAtIndex: 2] == nil);
      p.first = -10;
      p.count = 510;
      [v reloadData];
      Expect("...as its item, when rows come in above", [v viewForItemAtIndex: 11] == row && NSMinY([row frame]) > NSMinY(f) + 100);
      gButtons = 0;
      [v scrollToItemAtIndex: 300 position: TRVirtualScrollPositionTop];
      Expect("the button up: still there for its event", [v viewForItemAtIndex: 11] == row);
      Wait(0.5);
      Expect("...then it goes", [v viewForItemAtIndex: 11] == nil);
      [v scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
      Expect("the list is as ever", [TopText(v) isEqualToString: @"-10"]);
      [w close];
      printf("%s\n", gFail ? "VIRTUALLATE FAIL" : "VIRTUALLATE OK");
    }
  return gFail ? 1 : 0;
}
