/* <virtual axis="horizontal"> (0.21, headless): items by width, only the
   ones on screen built, wheel, keys and Tab, what's kept in place as items
   come and go, right-to-left, the scroller, and what's refused.
   Prints VIRTUALACROSS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRScrolling.h"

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
static NSWindow *gWin;
static TRBoxView *gRoot;
static NSError *gError;
static NSArray *Cards(NSInteger from, NSInteger n)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = from; i < from + n; i++)
    [a addObject: @{ @"id": @(i), @"name": i % 10 == 7 ? [NSString stringWithFormat: @"A longer name, number %ld", (long)i] : [NSString stringWithFormat: @"C%ld", (long)i] }];
  return a;
}
static BOOL Load(NSString *src)
{
  gError = nil;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"a" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gModel;
  gRoot = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWin display];
  return YES;
}
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }
static TRVirtualBox *L(void) { return (TRVirtualBox *)V(@"list"); }
static CGFloat X(void) { return NSMinX([[L() contentView] bounds]); }
static NSRect R(NSInteger i) { return [[L() viewForItemAtIndex: i] frame]; }
/* Where an item is in the box, from its left. */
static CGFloat Shown(NSInteger i) { return NSMinX(R(i)) - X(); }
static NSView *ButtonOf(NSInteger i)
{
  for (NSView *v in [[L() viewForItemAtIndex: i] subviews]) if ([v isKindOfClass: [NSButton class]]) return v;
  return nil;
}
static NSInteger Focused(void)
{
  NSResponder *r = [gWin firstResponder];
  return [r isKindOfClass: [NSView class]] ? [L() indexOfItemView: (NSView *)r] : NSNotFound;
}
static void Spin(void) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]; }
static void Key(unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
}
static void Wheel(NSView *v, double right, double down)
{
#ifdef GNUSTEP
  NSRect r = [v visibleRect];
  [gWin sendEvent: [NSEvent mouseEventWithType: NSScrollWheel location: [v convertPoint: NSMakePoint(NSMidX(r), NSMidY(r)) toView: nil] modifierFlags: 0
                                     timestamp: 0 windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 0 pressure: 0
                                  buttonNumber: 0 deltaX: right deltaY: -down deltaZ: 0]];
#else
  CGEventRef c = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 2, (int32_t)-down, (int32_t)-right);
  [v scrollWheel: [NSEvent eventWithCGEvent: c]];
  CFRelease(c);
#endif
}

#define TEMPLATE @"<template id=\"card\"><column style=\"padding: 4px 10px\"><label bind=\"name\"/><button>Open</button></column></template>"
#define LIST(MORE, STYLE) @"<virtual id=\"list\" axis=\"horizontal\" items=\"cards\" key=\"id\" estimated-size=\"60\" " MORE " style=\"height: 100px; gap: 6px; padding: 5px 8px; " STYLE "\">" TEMPLATE @"</virtual>"

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gModel = [Model new];
      gModel.cards = Cards(0, 1000);
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];

      if (!Load(@"<column><button id=\"before\">Before</button>" LIST(@"", @"") @"<button id=\"after\">After</button></column>"))
        { printf("FAIL %s\nVIRTUALACROSS FAIL\n", [[gError localizedDescription] UTF8String]); return 1; }
      TRVirtualBox *l = L();
      NSSize in = [l contentSize];
      Expect("the box is as tall as it says, and as wide as its room", NSHeight([l frame]) == 100 && NSWidth([l frame]) == 400);
      Expect("the first item is at the left, as tall as the box inside its padding", NSEqualPoints(R(0).origin, NSMakePoint(8, 5)) && NSHeight(R(0)) == in.height - 10);
      Expect("the next is beside it, a gap away", NSMinY(R(1)) == 5 && NSMinX(R(1)) == NSMaxX(R(0)) + 6);
      Expect("each is as wide as what's in it", NSWidth(R(7)) > NSWidth(R(1)) + 40 && NSWidth(R(1)) > 20);
      NSUInteger built = [[l realizedIndexes] count];
      Expect("only what's near is built", built > 5 && built < 40);
      Expect("the content is long, and no taller", NSWidth([[l documentView] frame]) > 40000 && NSHeight([[l documentView] frame]) == in.height);
      Expect("a scroller along the bottom, none at the side", [l hasHorizontalScroller] && ![l hasVerticalScroller]);

      /* Scrolling */
      Wheel(l, 3, 0);
      CGFloat x = X();
      Expect("a wheel to the right", x > 0);
      Wheel(l, 0, 3);
      Expect("one down isn't for it", X() == x);
      [l scrollToItemAtIndex: 500 position: TRVirtualScrollPositionTop];
      Expect("to an item: at the left", fabs(Shown(500)) < 1 && [l visibleRange].location <= 500 && [[l realizedIndexes] count] < 60);
      [l scrollToItemAtIndex: 500 position: TRVirtualScrollPositionBottom];
      Expect("...at the right", fabs(Shown(500) + NSWidth(R(500)) - in.width) < 1);
      [l scrollToItemAtIndex: 500 position: TRVirtualScrollPositionCenter];
      Expect("...in the middle", fabs(Shown(500) + NSWidth(R(500)) / 2 - in.width / 2) < 1);
      x = X();
      [l scrollToItemAtIndex: 501 position: TRVirtualScrollPositionNearest];
      Expect("...not at all when it shows", X() == x);
      Expect("trellisScrollOffset is along it", [l trellisScrollOffset].x == X() && [l trellisScrollOffset].y == 0);

      /* What shows stays where it is as others come and go. */
      [l scrollToItemAtIndex: 500 position: TRVirtualScrollPositionTop];
      id key = gModel.cards[500][@"id"];
      gModel.cards = [Cards(5000, 20) arrayByAddingObjectsFromArray: gModel.cards];
      [TRLoader applyPendingBindings];
      [gRoot layoutTrellis];
      NSInteger now = [l indexOfItemWithKey: key];
      Expect("items put in before it: it stays put", now == 520 && fabs(Shown(now)) < 1);
      [gRoot setFrame: NSMakeRect(0, 0, 300, 300)];
      [gRoot layoutTrellis];
      Expect("...and when the window narrows", fabs(Shown(now)) < 1 && NSWidth([l frame]) == 300);
      [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
      [gRoot layoutTrellis];

      /* Keys, with the keyboard on a button in an item. */
      [l scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
      [l focusFirstKeyViewOfItemAtIndex: 1];
      Expect("a button in it has the keyboard", Focused() == 1 && [gWin firstResponder] == ButtonOf(1));
      x = X();
      Key(NSRightArrowFunctionKey);
      Expect("Right", X() == x + 40);
      Key(NSLeftArrowFunctionKey);
      Expect("Left", X() == x);
      Key(NSPageDownFunctionKey);
      Expect("Page Down: most of what shows", X() > x + in.width / 2 && X() < x + in.width);
      Key(NSEndFunctionKey);
      NSInteger last = l.virtualLayout.itemCount - 1;
      Expect("End: the last item, whole", NSMaxRange([l visibleRange]) == (NSUInteger)last + 1 && Shown(last) + NSWidth(R(last)) <= in.width + 0.5);
      Expect("...the focused one is kept", Focused() == 1);
      Key(NSHomeFunctionKey);
      Expect("Home", X() == 0);

      /* Tab, past what shows. */
      NSInteger edge = (NSInteger)NSMaxRange([l visibleRange]) - 1;
      [l focusFirstKeyViewOfItemAtIndex: edge];
      x = X();
      for (int i = 0; i < 3; i++) { [gWin selectNextKeyView: nil]; Spin(); }
      Expect("Tab goes on to the items after, and shows them", Focused() == edge + 3 && X() > x && Shown(edge + 3) + NSWidth(R(edge + 3)) <= in.width + 0.5);
      for (int i = 0; i < 3; i++) { [gWin selectPreviousKeyView: nil]; Spin(); }
      Expect("...and back", Focused() == edge);

      /* A wheel turned down over it scrolls the page. */
      Load(@"<column><scroll id=\"page\"><column>" LIST(@"", @"") @"<box style=\"height: 900px; flex: none\"/></column></scroll></column>");
      NSScrollView *page = (NSScrollView *)V(@"page");
      if (![page isKindOfClass: [NSScrollView class]]) page = [page enclosingScrollView];
      Wheel(L(), 0, 2);
      Expect("a wheel down over it scrolls the page it's in", NSMinY([[page contentView] bounds]) > 0 && X() == 0);

      /* Right to left */
      Load(@"<column dir=\"rtl\">" LIST(@"", @"") @"</column>");
      Expect("right to left: the first is still at the left, and shows", NSMinX(R(0)) == 8 && X() == 0 && NSMinX(R(1)) > NSMinX(R(0)));
      Expect("...the offset is from it", [L() trellisScrollOffset].x == 0);
      [L() setTrellisScrollOffset: NSMakePoint(100, 0)];
      Expect("...set too", X() == 100 && [L() trellisScrollOffset].x == 100);
      Load(@"<column>" LIST(@"dir=\"rtl\"", @"") @"</column>");
      Expect("...and with dir= on it", NSMinX(R(0)) == 8 && NSMinX(R(1)) > NSMinX(R(0)));

      /* Few enough to fit: no scroller, and the room is theirs. */
      gModel.cards = Cards(0, 3);
      Load(@"<column>" LIST(@"", @"") @"</column>");
      [L() setAutohidesScrollers: YES];
      [gRoot layoutTrellis];
      Expect("all fit: no scroller when it hides itself", ![L() hasHorizontalScroller] && NSHeight(R(0)) == 90);
      gModel.cards = Cards(0, 50);
      [TRLoader applyPendingBindings];
      [gRoot layoutTrellis];
      [L() setAutohidesScrollers: YES];
#ifdef GNUSTEP
      Expect("...one when they don't, and the items are under it no more", [L() hasHorizontalScroller] && NSHeight(R(0)) == [L() contentSize].height - 10 && NSHeight(R(0)) < 90);
#endif
      [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
      gModel.cards = @[];
      [TRLoader applyPendingBindings];
      [gRoot layoutTrellis];
      Expect("none at all", [[L() realizedIndexes] count] == 0 && X() == 0);

      /* In a row it's as tall as the row. */
      gModel.cards = Cards(0, 50);
      Load(@"<column><row style=\"height: 80px; align-items: stretch\"><virtual id=\"list\" axis=\"horizontal\" items=\"cards\" key=\"id\" style=\"flex: 1\">" TEMPLATE @"</virtual></row></column>");
      Expect("in a row, stretched", NSHeight([L() frame]) == 80 && NSWidth([L() frame]) == 400 && NSHeight(R(0)) == [L() contentSize].height);

      /* Square ones: a taller box makes them wider, and what's at the left stays. */
      gModel.cards = Cards(0, 200);
      Load(@"<column><virtual id=\"list\" axis=\"horizontal\" items=\"cards\" key=\"id\" style=\"flex: 1\"><template id=\"s\"><box style=\"aspect-ratio: 1\"/></template></virtual></column>");
      [gRoot setFrame: NSMakeRect(0, 0, 400, 100)];
      [gRoot layoutTrellis];
      Expect("as wide as they're tall", NSWidth(R(0)) == NSHeight(R(0)) && NSHeight(R(0)) == [L() contentSize].height);
      [L() scrollToItemAtIndex: 90 position: TRVirtualScrollPositionTop];
      [gRoot setFrame: NSMakeRect(0, 0, 400, 160)];
      [gRoot layoutTrellis];
      Expect("...wider in a taller box, the one at the left still there", NSWidth(R(90)) == [L() contentSize].height && fabs(Shown(90)) < 1);
      gModel.cards = Cards(0, 50);
      Load(@"<column><row style=\"height: 80px; align-items: stretch\"><virtual id=\"list\" axis=\"horizontal\" items=\"cards\" key=\"id\" style=\"flex: 1\">" TEMPLATE @"</virtual></row></column>");

      /* From code, and back. */
      TRVirtualBox *v = L();
      v.scrollsHorizontally = NO;
      Expect("turned to run down", ![v hasHorizontalScroller] && [v hasVerticalScroller] && NSMinX(R(1)) == 0 && NSMinY(R(1)) >= NSMaxY(R(0)));
      v = [[TRVirtualBox alloc] initWithMode: TRVirtualModeGrid];
      v.scrollsHorizontally = YES;
      Expect("a grid isn't", !v.scrollsHorizontally && [v hasVerticalScroller]);

      struct { NSString *src, *says; } bad[] = {
        { @"<column><virtual axis=\"across\">" TEMPLATE @"</virtual></column>", @"use vertical or horizontal" },
        { @"<column><virtual axis=\"horizontal\" layout=\"grid\">" TEMPLATE @"</virtual></column>", @"a grid only runs down" },
        { @"<column><virtual axis=\"horizontal\"><template id=\"h\"><row style=\"position: sticky; top: 0\"><label>x</label></row></template></virtual></column>", @"has no section headers" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof bad[0]; i++)
        {
          BOOL no = !Load(bad[i].src) && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0;
          Expect([[@"refused: " stringByAppendingString: bad[i].says] UTF8String], no);
          if (!no) printf("     %s\n", gError ? [[gError localizedDescription] UTF8String] : "loaded");
        }
      [gWin close];
    }
  printf("%s\n", gFail ? "VIRTUALACROSS FAIL" : "VIRTUALACROSS OK");
  return gFail ? 1 : 0;
}
