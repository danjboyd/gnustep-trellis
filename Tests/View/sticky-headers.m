/* position: sticky on a <template>'s root (headless, 0.19): its items are
   section headers in a <virtual> (list and grid) and an <outline>. Which
   one shows at many offsets, the next one pushing it out, scrolling to a
   row under it, the keyboard, resizing, sections that go, no work for a
   header that only moves, and pixels against a full redraw. Run at 1.5x
   too. Prints STICKY OK. */
#import <AppKit/AppKit.h>
#include <objc/runtime.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TROutlineView.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Items by name; "S..." is a section. */
@interface Data : NSObject <TRVirtualDataSource>
{ @public NSMutableArray *names; int headers; }
@end
@implementation Data
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return (NSInteger)[names count]; }
- (NSString *)virtualBox:(TRVirtualBox *)b templateForItemAtIndex:(NSInteger)i { return [names[i] hasPrefix: @"S"] ? @"section" : @"item"; }
- (id)virtualBox:(TRVirtualBox *)b keyForItemAtIndex:(NSInteger)i { return names[i]; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  if ([names[i] hasPrefix: @"S"]) headers++;
  [(NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: v] setStringValue: names[i]];
}
@end

static Data *Sections(int sections, int rows)
{
  Data *d = [Data new];
  d->names = [NSMutableArray arrayWithObject: @"above"];
  for (int s = 0; s < sections; s++)
    {
      [d->names addObject: [NSString stringWithFormat: @"S%d", s]];
      for (int i = 0; i < rows; i++) [d->names addObject: [NSString stringWithFormat: @"%d-%d", s, i]];
    }
  return d;
}

static NSString *Spec(NSString *layout, NSString *css)
{
  return [NSString stringWithFormat:
    @"<column><virtual id=\"l\" no-outlet=\"yes\" layout=\"%@\" estimated-size=\"37\">"
    @"<template id=\"item\"><row class=\"i\"><label id=\"n\"/><spacer/><button id=\"b\">Open</button></row></template>"
    @"<template id=\"section\"><row class=\"s\"><label id=\"n\"/><spacer/><button id=\"b\">All</button></row></template></virtual>"
    @"<style>#l { %@ } .i { height: 40px; padding: 0 12px; align-items: center }"
    @" .s { position: sticky; top: 0; height: 30px; padding: 0 12px; align-items: center; background-color: #dde6f5 }</style></column>",
    layout, css];
}

static NSWindow *gWindow;
static TRBoxView *gRoot;
static TRBoxView *Load(NSString *spec, id context)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: spec name: @"s.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = context;
  gRoot = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (gRoot == nil) { printf("FAIL loads: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  gWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                          backing: NSBackingStoreBuffered defer: NO];
  [gWindow setReleasedWhenClosed: NO];
  [gWindow setContentView: gRoot];
  [gRoot layoutTrellis];
  [gWindow makeKeyAndOrderFront: nil];
  return gRoot;
}

static TRVirtualBox *List(Data *d, NSString *layout, NSString *css)
{
  TRVirtualBox *b = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"l" inView: Load(Spec(layout, css), nil)];
  b.dataSource = d;
  [b updateVirtualContent];
  return b;
}

static CGFloat Offset(TRVirtualBox *b) { return [[b contentView] bounds].origin.y; }
static void ScrollTo(TRVirtualBox *b, CGFloat y)
{
  [[b contentView] scrollToPoint: NSMakePoint(0, y)];
  [b reflectScrolledClipView: [b contentView]];
}

/* Where an item's view is, from the top of what shows. */
static CGFloat Top(TRVirtualBox *b, NSInteger i) { return NSMinY([[b viewForItemAtIndex: i] frame]) - Offset(b); }

/* The row a click at a point from the top would reach. */
static NSInteger RowAt(TRVirtualBox *b, CGFloat y)
{
  NSView *doc = [b documentView];
  NSView *hit = [doc hitTest: [doc convertPoint: NSMakePoint(60, Offset(b) + y) toView: [doc superview]]];
  return hit ? [b indexOfItemView: hit] : NSNotFound;
}

static NSBitmapImageRep *Shot(NSView *v)
{
  [v lockFocus];
  NSBitmapImageRep *r = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [v bounds]];
  [v unlockFocus];
  return r;
}

/* Kits before 0.33.0 leave a view dirty for good after drawing it at a
   fractional scale, and then draw it again alone, over what covers it. */
static BOOL KitLeavesViewsDirty(NSView *v)
{
  if ([v needsDisplay] && [[v subviews] count] == 0) return YES;
  for (NSView *s in [v subviews]) if (KitLeavesViewsDirty(s)) return YES;
  return NO;
}

static void InAList(void)
{
  Data *d = Sections(30, 12);
  TRVirtualBox *b = List(d, @"list", @"");
  Expect("above the first section nothing sticks", Top(b, 0) == 0 && Top(b, 1) == 40);
  /* Every offset: rows of 40 and headers of 30, a section 510 long from 40. */
  int wrong = 0, clicks = 0, n = 0;
  for (CGFloat y = 41; y < 6000; y += 7, n++)
    {
      ScrollTo(b, y);
      int s = (int)floor((y - 40) / 510);
      NSInteger h = 1 + s * 13;
      CGFloat next = 40 + (s + 1) * 510 - y;       /* the next header, from the top */
      CGFloat want = MIN(0, next - 30);
      if (fabs(Top(b, h) - want) > 0.5) { if (!wrong++) printf("     at %.0f: header %d is at %.1f, not %.1f\n", y, (int)h, Top(b, h), want); }
      if (want == 0 && RowAt(b, 15) != h) clicks++;
    }
  Expect([[NSString stringWithFormat: @"at %d offsets the section's header is at the top, or pushed out", n] UTF8String], wrong == 0);
  Expect("...over the rows, for clicks too", clicks == 0);
  wrong = 0;
  for (CGFloat y = 5990; y > 41; y -= 7)
    {
      ScrollTo(b, y);
      int s = (int)floor((y - 40) / 510);
      if (40 + (s + 1) * 510 - y > 30 && RowAt(b, 15) != 1 + s * 13) wrong++;
    }
  Expect("...scrolling up as well", wrong == 0);
  Expect("...and few views are built", [[b realizedIndexes] count] < 40);

  /* A header that only moves is left alone. */
  ScrollTo(b, 1100);
  NSView *header = [b viewForItemAtIndex: 27];
  int before = d->headers;
  for (CGFloat y = 1100; y < 1130; y += 2) ScrollTo(b, y);
  Expect("scrolling in a section keeps the header's view and doesn't configure it",
         [b viewForItemAtIndex: 27] == header && d->headers == before);

  /* Rows land below it. */
  [b scrollToItemAtIndex: 60 position: TRVirtualScrollPositionTop];
  Expect("scrolling a row to the top puts it below its header", fabs(Top(b, 60) - 30) < 0.5 && fabs(Top(b, 53)) < 0.5);
  [b scrollToItemAtIndex: 58 position: TRVirtualScrollPositionNearest];
  Expect("...and so does showing one above", fabs(Top(b, 58) - 30) < 0.5);
  [b scrollToItemAtIndex: 53 position: TRVirtualScrollPositionTop];
  Expect("...a header goes to the top itself", fabs(Top(b, 53)) < 0.5 && fabs(Top(b, 54) - 30) < 0.5);

  /* The keyboard. */
  ScrollTo(b, 1100);
  NSView *button = [TRLoader viewWithIdentifier: @"b" inView: [b viewForItemAtIndex: 27]];
  Expect("Tab reaches the header that's over its rows", [[b trellisKeyViewSubtrees] containsObject: [b viewForItemAtIndex: 27]]);
  [gWindow makeFirstResponder: button];
  for (CGFloat y = 1100; y < 3000; y += 40) ScrollTo(b, y);
  Expect("the keyboard stays in a header scrolled away", [gWindow firstResponder] == button);
  for (CGFloat y = 3000; y > 1100; y -= 40) ScrollTo(b, y);
  Expect("...and back", [gWindow firstResponder] == button && fabs(Top(b, 27)) < 0.5);
  [gWindow makeFirstResponder: nil];

  /* A size, a section that goes, and a reload. */
  [gWindow setContentSize: NSMakeSize(300, 200)];
  [gRoot layoutTrellis];
  Expect("a resize keeps it at the top, at the new width",
         fabs(Top(b, 27)) < 0.5 && NSWidth([[b viewForItemAtIndex: 27] frame]) == [b contentSize].width);
  ScrollTo(b, 1200);
  NSInteger at = RowAt(b, 60);
  [d->names insertObject: @"Snew" atIndex: at - 3];
  [b insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: at - 3]];
  ScrollTo(b, Offset(b) + 1);
  Expect("a section that comes in above the rows takes over", RowAt(b, 1) == at - 3);
  [d->names removeObjectAtIndex: at - 3];
  [b removeItemsAtIndexes: [NSIndexSet indexSetWithIndex: at - 3]];
  NSRange gone = NSMakeRange(16, 3);
  NSArray *kept = [d->names subarrayWithRange: gone];
  [d->names removeObjectsInRange: gone];
  [b removeItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: gone]];
  ScrollTo(b, 1200);
  Expect("rows that go from a section above leave the right header", RowAt(b, 1) == 24);
  [d->names insertObjects: kept atIndexes: [NSIndexSet indexSetWithIndexesInRange: gone]];
  [b insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: gone]];
  ScrollTo(b, 1200);
  [d->names removeObjectsInRange: NSMakeRange(27, 13)];
  [b removeItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(27, 13)]];
  NSInteger top = RowAt(b, 1);
  NSTextField *l = top == NSNotFound ? nil : (NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: [b viewForItemAtIndex: top]];
  Expect("a section that goes takes its header with it", [d->names[top] hasPrefix: @"S"] && [[l stringValue] isEqual: d->names[top]]
         && ![[l stringValue] isEqual: @"S2"]);
  [d->names removeAllObjects];
  [d->names addObjectsFromArray: @[ @"a", @"b" ]];
  [b reloadData];
  Expect("...and so does a list without any", [[b realizedIndexes] count] == 2 && Top(b, 0) == 0);
  [gWindow close];
}

static void InAGrid(void)
{
  Data *d = Sections(10, 12);
  TRVirtualBox *b = List(d, @"grid", @"grid-template-columns: 1fr 1fr; padding: 10px; gap: 6px");
  Expect("in a grid a header takes the whole row", b.virtualLayout.columnCount == 2
         && fabs(NSWidth([[b viewForItemAtIndex: 1] frame]) - ([b contentSize].width - 20)) < 1);
  ScrollTo(b, 200);
  Expect("...and sticks", fabs(Top(b, 1)) < 0.5 && NSMinX([[b viewForItemAtIndex: 1] frame]) == 10);
  [gWindow close];
}

@interface Tree : NSObject
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, copy) NSSet *open;
@end
@implementation Tree
@end

static void InAnOutline(void)
{
  Tree *t = [Tree new];
  NSMutableArray *tops = [NSMutableArray array], *keys = [NSMutableArray array];
  for (int i = 0; i < 8; i++)
    {
      NSMutableArray *in = [NSMutableArray array];
      for (int j = 0; j < 20; j++) [in addObject: @{@"name": [NSString stringWithFormat: @"%d/%d", i, j]}];
      [tops addObject: @{@"name": [NSString stringWithFormat: @"top %d", i], @"children": in}];
      [keys addObject: [NSString stringWithFormat: @"top %d", i]];
    }
  t.items = tops;
  t.open = [NSSet setWithArray: keys];
  NSString *spec = @"<column><outline id=\"o\" no-outlet=\"yes\" items=\"items\" key=\"name\" bind-expanded=\"open\">"
    @"<template id=\"r\"><row style=\"position: sticky; top: 0; height: 24px; align-items: center\"><label bind=\"name\"/></row></template></outline></column>";
  TROutlineView *o = (TROutlineView *)[TRLoader viewWithIdentifier: @"o" inView: Load(spec, t)];
  TRVirtualBox *b = o.bodyView;
  [b updateVirtualContent];
  ScrollTo(b, 200);
  Expect("in an <outline> the top-level row sticks", fabs(Top(b, 0)) < 0.5 && RowAt(b, 10) == 0);
  Expect("...and no other", Top(b, 3) < -1 || [b viewForItemAtIndex: 3] == nil);
  o.selectedKey = @"0/10";
  NSString *up = [NSString stringWithFormat: @"%C", (unichar)NSUpArrowFunctionKey];
  for (int i = 0; i < 6; i++)
    [o keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0 windowNumber: [gWindow windowNumber]
                                  context: nil characters: up charactersIgnoringModifiers: up isARepeat: NO keyCode: 0]];
  NSInteger row = o.selectedRow;
  Expect("the keyboard's row isn't left under it", [o.selectedKey isEqual: @"0/4"]
         && Top(b, row) >= NSHeight([[b viewForItemAtIndex: 0] frame]) - 0.5);
  [o setKey: @"top 0" expanded: NO];
  [gRoot layoutTrellis];
  Expect("closing the section over the rows leaves its row showing", o.selectedRow == 0 && Top(b, 0) >= -0.5);
  [gWindow close];
}

static void Pixels(void)
{
  Data *d = Sections(30, 12);
  TRVirtualBox *b = List(d, @"list", @"");
  [gWindow display];
  int bad = 0, n = 0;
  BOOL old = NO;
  for (CGFloat y = 200; y < 1800; y += 26, n++)
    {
      ScrollTo(b, y);
      [gWindow displayIfNeeded];
      old = old || KitLeavesViewsDirty(gRoot);
      NSBitmapImageRep *p = Shot(gRoot);
      [gRoot setNeedsDisplay: YES];
      [gWindow display];
      NSBitmapImageRep *q = Shot(gRoot);
      if (memcmp([p bitmapData], [q bitmapData], (size_t)([p bytesPerRow] * [p pixelsHigh]))) bad++;
    }
  if (old && bad) printf("SKIP needs gnustep-gui >= 0.33.0 (stuck _invalidRect at fractional scale)\n");
  else Expect([[NSString stringWithFormat: @"%d scrolled frames look like a full redraw (%d don't)", n, bad] UTF8String], bad == 0);
  [gWindow close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      InAList();
      InAGrid();
      InAnOutline();
      Pixels();
      printf(gFail ? "STICKY FAIL (%d)\n" : "STICKY OK\n", gFail);
    }
  return gFail != 0;
}
