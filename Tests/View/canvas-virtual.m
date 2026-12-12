/* <canvas> virtual items (headless, Card Table's virtualization item):
   - 2,000 items from a TRCanvasDataSource and a <template>: only those
     meeting the visible world rect (plus overscan) get views;
   - panning recycles views (few distinct views over many pans);
   - zoomed out, the realized set grows to what's visible;
   - keys work unrealized: frameForKey:, zoomToFitKey:, a selection that
     outlives its view; reloadData drops removed items;
   - the configured content is the item's.
   Prints CANVASVIRTUAL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRCanvasView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

enum { kCols = 50, kRows = 40 };

@interface Owner : NSObject <TRCanvasDataSource>
@property (nonatomic) NSInteger count;
@property (nonatomic) NSInteger configured;
@property (nonatomic, strong) NSHashTable *views;
@end
@implementation Owner
- (NSInteger)numberOfItemsInCanvas:(TRCanvasView *)c { return self.count; }
- (NSString *)canvas:(TRCanvasView *)c keyForItemAtIndex:(NSInteger)i { return [NSString stringWithFormat: @"v%ld", (long)i]; }
- (NSRect)canvas:(TRCanvasView *)c frameForItemAtIndex:(NSInteger)i
{
  return NSMakeRect((i % kCols) * 220, (i / kCols) * 280, 180, 240);
}
- (void)canvas:(TRCanvasView *)c configureView:(NSView *)v forItemAtIndex:(NSInteger)i
{
  self.configured++;
  [self.views addObject: v];
  NSTextField *t = (NSTextField *)[TRLoader viewWithIdentifier: @"title" inView: v];
  [t setStringValue: [NSString stringWithFormat: @"Item %ld", (long)i]];
}
@end

/* How many item frames meet a world rect. */
static NSInteger gCount = kCols * kRows;
static NSUInteger Expected(NSRect r)
{
  NSUInteger n = 0;
  for (NSInteger i = 0; i < gCount; i++)
    if (NSIntersectsRect(NSMakeRect((i % kCols) * 220, (i / kCols) * 280, 180, 240), r)) n++;
  return n;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *owner = [Owner new];
      owner.count = kCols * kRows;
      owner.views = [NSHashTable weakObjectsHashTable];
      NSString *src =
        @"<column style=\"flex-grow: 1\"><canvas id=\"t\" no-outlet=\"yes\" overscan=\"0\" style=\"flex-grow: 1\">"
        @"<template id=\"card\"><column style=\"padding: 8px; background-color: Canvas\"><label id=\"title\" no-outlet=\"yes\">x</label></column></template>"
        @"</canvas></column>";
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"virtual.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 600) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 800, 600)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRCanvasView *cv = (TRCanvasView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      cv.camera = TRMakeCanvasCamera(0, 0, 1);

      Expect("the owner is the data source: 2,000 items", cv.dataSource == owner && cv.virtualItemCount == 2000);
      NSUInteger want = Expected(cv.visibleWorldRect);
      Expect("only the visible items have views (12 of 2,000)", want == 12 && [cv.realizedKeys count] == want
             && [[cv.worldView subviews] count] == want);
      NSView *v0 = [cv childViewForKey: @"v0"];
      NSTextField *t0 = (NSTextField *)[TRLoader viewWithIdentifier: @"title" inView: v0];
      Expect("a realized item shows its own content, at its frame",
             [[t0 stringValue] isEqual: @"Item 0"] && NSEqualRects([v0 frame], NSMakeRect(0, 0, 180, 240)));

      /* Pans: views are reused. */
      for (int i = 0; i < 40; i++) [cv panBy: NSMakeSize(-150, -90)];
      want = Expected(cv.visibleWorldRect);
      Expect("after 40 pans, still only the visible items have views", [cv.realizedKeys count] == want);
      Expect("...and views were reused (few distinct ones for 40 pans)", [owner.views count] <= 3 * want + 6);
      printf("     %lu distinct views, %ld configures, %lu pooled\n", (unsigned long)[owner.views count], (long)owner.configured,
             (unsigned long)cv.pooledViewCount);

      /* Zoomed out. */
      cv.camera = TRMakeCanvasCamera(0, 0, 0.25);
      want = Expected(cv.visibleWorldRect);
      Expect("zoomed out to 0.25: the realized set is what's visible", [cv.realizedKeys count] == want && want > 12);

      /* Keys without views. */
      cv.camera = TRMakeCanvasCamera(0, 0, 1);
      Expect("an item without a view: frameForKey: from the data source",
             [cv childViewForKey: @"v1999"] == nil && NSEqualRects([cv frameForKey: @"v1999"], NSMakeRect(49 * 220, 39 * 280, 180, 240)));
      cv.selectedKeys = @[ @"v0", @"v1999" ];
      Expect("selecting an item without a view keeps it", [cv.selectedKeys isEqual: (@[ @"v0", @"v1999" ])]);
      [cv zoomToFitKey: @"v1999" animated: NO];
      Expect("zoomToFitKey: of an item without a view goes there, and it gets one", [cv childViewForKey: @"v1999"] != nil);
      Expect("...and v0, now off screen, has given its view back but stays selected",
             [cv childViewForKey: @"v0"] == nil && [cv.selectedKeys containsObject: @"v0"]);

      /* Fewer items. */
      owner.count = gCount = 100;
      [cv reloadData];
      Expect("reloadData after the items shrink: 100 items, v1999 gone",
             cv.virtualItemCount == 100 && [cv childViewForKey: @"v1999"] == nil && NSIsEmptyRect([cv frameForKey: @"v1999"]));
      cv.camera = TRMakeCanvasCamera(0, 0, 1);
      Expect("...and the visible ones are back", [cv.realizedKeys count] == Expected(cv.visibleWorldRect));
      [w close];
    }
  printf("%s\n", gFail ? "CANVASVIRTUAL FAIL" : "CANVASVIRTUAL OK");
  return gFail ? 1 : 0;
}
