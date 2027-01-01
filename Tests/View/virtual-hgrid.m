/* <virtual layout="grid" axis="horizontal"> (0.23, headless): items fill a
   column from the top, then the next to the right; grid-template-rows
   gives the heights and the widest item each column's width; only what's
   near is built, and what shows stays put as others come and go; arrow
   keys, moving items, right-to-left, and what's refused.
   Prints VIRTUALHGRID OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRDrag.h"
#import "TRListSelection.h"
#import "TRLoader.h"
#import "TRScrolling.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *cards;
@end
@implementation Model
@end

static Model *gModel;
static TRBoxView *gRoot;
static NSError *gError;

static NSWindow *gWin;
@interface Owner : NSObject
@property (nonatomic, strong) id moved, before;
@property (nonatomic, assign) NSRect mark;
@property (nonatomic, assign) NSPoint at;
@end
@implementation Owner
- (void)picked:(id)sender { (void)sender; }
/* While the mouse is held: where the line that shows the place is. */
- (void)look:(NSTimer *)t
{
  (void)t;
  for (NSView *v in [[gWin contentView] subviews])
    {
      Ivar m = class_getInstanceVariable([v class], "mark");
      if (m == NULL) continue;
      self.mark = [v convertRect: *(NSRect *)((char *)(__bridge void *)v + ivar_getOffset(m)) toView: nil];
    }
  [NSApp postEvent: [NSEvent mouseEventWithType: NSLeftMouseUp location: self.at modifierFlags: 0 timestamp: 300
                                   windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0] atStart: NO];
}
- (void)moved:(TRDrag *)drag { self.moved = drag.key; self.before = drag.beforeKey; }
@end
static Owner *gOwner;

/* Every tenth is a wide one. */
static NSArray *Cards(NSInteger from, NSInteger n)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = from; i < from + n; i++)
    [a addObject: @{ @"id": @(i), @"name": i % 10 == 7 ? [NSString stringWithFormat: @"A longer name, number %ld", (long)i] : [NSString stringWithFormat: @"C%ld", (long)i] }];
  return a;
}
static void Lay(CGFloat w, CGFloat h)
{
  [gRoot setFrame: NSMakeRect(0, 0, w, h)];
  [gRoot layoutTrellis];
}
static BOOL Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"a" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gModel;
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  [gWin setContentView: gRoot];
  Lay(400, 300);
  [gWin display];
  return YES;
}
static TRVirtualBox *L(void) { return (TRVirtualBox *)[TRLoader viewWithIdentifier: @"list" inView: gRoot]; }
static CGFloat X(void) { return NSMinX([[L() contentView] bounds]); }
static NSRect R(NSInteger i) { return [[L() viewForItemAtIndex: i] frame]; }
static CGFloat Shown(NSInteger i) { return NSMinX(R(i)) - X(); }
static BOOL Is(CGFloat a, CGFloat b) { return fabs(a - b) < 1; }
static void Pump(void)
{
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]))
    [NSApp sendEvent: e];
}
static void Key(unichar c, NSUInteger mods)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: mods timestamp: 0
                                windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
  Pump();
}
static void Click(NSInteger i)
{
  NSView *v = [L() viewForItemAtIndex: i];
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  for (int up = 0; up < 2; up++)
    [NSApp postEvent: [NSEvent mouseEventWithType: up ? NSLeftMouseUp : NSLeftMouseDown location: p modifierFlags: 0
                                        timestamp: 100 + up * 0.12 windowNumber: [gWin windowNumber] context: nil
                                      eventNumber: 0 clickCount: 1 pressure: up ? 0 : 1] atStart: NO];
  Pump();
}
static NSInteger Picked(void)
{
  id k = [L() tr_selectedKey];
  return k ? [L() indexOfItemWithKey: k] : NSNotFound;
}

#define CARD @"<template id=\"card\"><column style=\"padding: 4px 10px\"><label bind=\"name\"/></column></template>"
#define WALL(MORE, STYLE) @"<virtual id=\"list\" no-outlet=\"yes\" layout=\"grid\" axis=\"horizontal\" items=\"cards\" key=\"id\" estimated-size=\"60\" " MORE \
  " style=\"height: 200px; grid-template-rows: repeat(3, 1fr); gap: 6px 9px; padding: 5px 8px; " STYLE "\">" CARD @"</virtual>"

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gOwner = [Owner new];
      gModel = [Model new];
      gModel.cards = Cards(0, 3000);
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];

      if (!Load(@"<column>" WALL(@"", @"") @"</column>"))
        { printf("FAIL %s\nVIRTUALHGRID FAIL\n", [[gError localizedDescription] UTF8String]); return 1; }
      TRVirtualBox *l = L();
      NSSize in = [l contentSize];
      CGFloat each = (in.height - 10 - 2 * 6) / 3;
      Expect("three rows share the height, inside the padding", l.virtualLayout.columnCount == 3 && Is(NSHeight(R(0)), each) && Is(NSMinX(R(0)), 8) && Is(NSMinY(R(0)), 5));
      Expect("the second and third are under the first", Is(NSMinX(R(1)), 8) && Is(NSMinY(R(1)), 5 + each + 6) && Is(NSMinX(R(2)), 8) && Is(NSMinY(R(2)), 5 + 2 * (each + 6)));
      Expect("the fourth starts the next column, a gap away", Is(NSMinY(R(3)), 5) && Is(NSMinX(R(3)), NSMaxX(R(0)) + 9));
      Expect("a column is as wide as its widest", Is(NSWidth(R(6)), NSWidth(R(7))) && Is(NSWidth(R(8)), NSWidth(R(7))) && NSWidth(R(7)) > NSWidth(R(0)) + 40);
      NSUInteger built = [[l realizedIndexes] count];
      Expect("only what's near is built", built > 12 && built < 120);
      Expect("the content is long, and no taller", NSWidth([[l documentView] frame]) > 40000 && NSHeight([[l documentView] frame]) == in.height);
      Expect("a scroller along the bottom, none at the side", [l hasHorizontalScroller] && ![l hasVerticalScroller]);

      /* What shows stays where it is. */
      [l scrollToItemAtIndex: 1500 position: TRVirtualScrollPositionTop];
      Expect("to an item: its column at the left", Is(Shown(1500), 0) && [[l realizedIndexes] count] < 150);
      [l scrollToItemAtIndex: 1501 position: TRVirtualScrollPositionBottom];
      Expect("...at the right", Is(Shown(1501) + NSWidth(R(1501)), in.width));
      [l scrollToItemAtIndex: 1500 position: TRVirtualScrollPositionTop];
      id key = gModel.cards[1500][@"id"];
      gModel.cards = [Cards(5000, 30) arrayByAddingObjectsFromArray: gModel.cards];
      [TRLoader applyPendingBindings];
      [gRoot layoutTrellis];
      NSInteger now = [l indexOfItemWithKey: key];
      Expect("ten columns put in before it: it stays put", now == 1530 && Is(Shown(now), 0));
      [gRoot setFrame: NSMakeRect(0, 0, 300, 300)];
      [gRoot layoutTrellis];
      Expect("...and when the window narrows", Is(Shown(now), 0) && NSWidth([l frame]) == 300);

      /* Rows of their own heights, and as many as fit. */
      gModel.cards = Cards(0, 100);
      Load(@"<column>" WALL(@"", @"grid-template-rows: 30px 1fr") @"</column>");
      in = [L() contentSize];
      Expect("rows of unequal heights", NSHeight(R(0)) == 30 && Is(NSHeight(R(1)), in.height - 10 - 6 - 30) && Is(NSMinY(R(2)), 5) && NSHeight(R(2)) == 30);
      Load(@"<column><virtual id=\"list\" no-outlet=\"yes\" layout=\"grid\" axis=\"horizontal\" items=\"cards\" key=\"id\" style=\"flex: 1; grid-template-rows: repeat(auto-fill, 40px)\">" CARD @"</virtual></column>");
      NSInteger few = L().virtualLayout.columnCount;
      Lay(400, 130);
      Expect("as many rows as fit, fewer in a lower box", few == (NSInteger)((300 - (200 - in.height)) / 40) && L().virtualLayout.columnCount < few && NSMinX(R(L().virtualLayout.columnCount)) > 0);
      Load(@"<column>" WALL(@"", @"grid-template-rows: none") @"</column>");
      Expect("no rows said: one", L().virtualLayout.columnCount == 1 && NSMinX(R(1)) > NSMinX(R(0)) && Is(NSMinY(R(1)), 5));

      /* Right to left: as the one-row list. */
      Load(@"<column dir=\"rtl\">" WALL(@"", @"") @"</column>");
      Expect("right to left: the first is still at the left", Is(NSMinX(R(0)), 8) && X() == 0 && NSMinX(R(3)) > NSMinX(R(0)));

      /* A screen reader has its rows and columns. */
      NSInteger index = -1, row = -1, col = -1, count = 0, cols = 0;
      Load(@"<column>" WALL(@"", @"") @"</column>");
      BOOL place = TRAccessibilityPosition([L() viewForItemAtIndex: 7], &index, &row, &col), all = TRAccessibilityCollection(L(), &count, &cols);
      Expect("its place in the grid is said", place && index == 7 && row == 1 && col == 2 && all && count == 100 && cols == 34);

      /* Arrow keys */
      Load([@"<column>" WALL(@"selection=\"single\" selection-action=\"picked:\"", @"") @"</column>"
             stringByReplacingOccurrencesOfString: @"<column style=\"padding: 4px 10px\"><label bind=\"name\"/></column>"
                                       withString: @"<list-row title=\"Card\" action=\"picked:\"/>"]);
      Click(0);
      Expect("a click selects one", Picked() == 0);
      Key(NSDownArrowFunctionKey, 0);
      Expect("Down: the next, under it", Picked() == 1);
      Key(NSRightArrowFunctionKey, 0);
      Expect("Right: the next column", Picked() == 4);
      Key(NSDownArrowFunctionKey, 0);
      Key(NSDownArrowFunctionKey, 0);
      Expect("Down past the bottom: the top of the next", Picked() == 6);
      Key(NSLeftArrowFunctionKey, 0);
      Key(NSUpArrowFunctionKey, 0);
      Expect("Left, and Up", Picked() == 2);

      /* Moving items: the keys, and the mouse. */
      Load([@"<column>" WALL(@"reorder-action=\"moved:\"", @"") @"</column>"
             stringByReplacingOccurrencesOfString: @"<column style=\"padding: 4px 10px\"><label bind=\"name\"/></column>"
                                       withString: @"<row><label bind=\"name\"/></row>"]);
      [gWin makeFirstResponder: [L() viewForItemAtIndex: 4]];
      Key(NSDownArrowFunctionKey, NSEventModifierFlagOption);
      Expect("Option Down moves it one on", [gOwner.moved isEqual: @4] && [gOwner.before isEqual: @6]);
      gOwner.moved = nil;
      Key(NSLeftArrowFunctionKey, NSEventModifierFlagOption);
      Expect("Option Left one back", [gOwner.moved isEqual: @4] && [gOwner.before isEqual: @3]);
      gOwner.moved = nil;
      NSView *from = [L() viewForItemAtIndex: 0], *to = [L() viewForItemAtIndex: 5];
      NSPoint a = [from convertPoint: NSMakePoint(NSMidX([from bounds]), NSMidY([from bounds])) toView: nil];
      NSRect t = [to convertRect: [to bounds] toView: nil];
      NSPoint b = NSMakePoint(NSMidX(t), NSMaxY(t) - 4);
      NSUInteger types[] = { NSLeftMouseDown, NSLeftMouseDragged, NSLeftMouseDragged, NSLeftMouseUp };
      NSPoint points[] = { a, NSMakePoint(a.x + 12, a.y), b, b };
      for (int i = 0; i < 4; i++)
        [NSApp postEvent: [NSEvent mouseEventWithType: types[i] location: points[i] modifierFlags: 0 timestamp: 200 + i * 0.1
                                         windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: i < 3] atStart: NO];
      Pump();
      Expect("dropped on another's upper half: before it", [gOwner.moved isEqual: @0] && [gOwner.before isEqual: @5]);

      /* At the foot of a column the line is under its last item, not half
         way up to the next column's first. */
      gOwner.at = NSMakePoint(NSMidX(t), NSMinY(t) + 4);
      for (int i = 0; i < 3; i++)
        [NSApp postEvent: [NSEvent mouseEventWithType: types[i] location: i < 2 ? points[i] : gOwner.at modifierFlags: 0 timestamp: 290 + i * 0.1
                                         windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1] atStart: NO];
      NSTimer *look = [NSTimer timerWithTimeInterval: 0.4 target: gOwner selector: @selector(look:) userInfo: nil repeats: NO];
      [[NSRunLoop currentRunLoop] addTimer: look forMode: NSEventTrackingRunLoopMode];
      gOwner.moved = nil;
      Pump();
      Expect("dropped at a column's foot: after its last", [gOwner.moved isEqual: @0] && [gOwner.before isEqual: @6]);
      Expect("...with the line under that one", NSWidth(gOwner.mark) > 10 && fabs(NSMinY(gOwner.mark) - NSMinY(t)) < 4);

      struct { NSString *src, *says; } bad[] = {
        { @"<column>" WALL(@"", @"grid-template-columns: 1fr 1fr") @"</column>", @"use grid-template-rows" },
        { [@"<column>" WALL(@"", @"") @"</column>" stringByReplacingOccurrencesOfString: @"padding: 4px 10px" withString: @"grid-row: 1 / -1"], @"has no section headers" },
        { [@"<column>" WALL(@"", @"") @"</column>" stringByReplacingOccurrencesOfString: @"padding: 4px 10px" withString: @"grid-column: 1 / -1"], @"has no section headers" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof bad[0]; i++)
        {
          BOOL no = !Load(bad[i].src) && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0;
          Expect([[@"refused: " stringByAppendingString: bad[i].says] UTF8String], no);
          if (!no) printf("     %s\n", gError ? [[gError localizedDescription] UTF8String] : "loaded");
        }
      [gWin close];
    }
  printf("%s\n", gFail ? "VIRTUALHGRID FAIL" : "VIRTUALHGRID OK");
  return gFail ? 1 : 0;
}
