/* TRVirtualBox item keys (headless; <table> phase 1): with
   -virtualBox:keyForItemAtIndex:, -reloadData after a sort keeps the
   item at the top of the viewport at the top, keeps the focused item's
   view (and focus in it) wherever it moved, and keeps measured heights;
   an item that went away gives up focus. Prints VIRTUALKEYS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#include <unistd.h>

static NSString *const kSpec =
  @"<column id=\"root\">\n"
  @"  <virtual id=\"list\" template=\"row\" estimated-size=\"30\">\n"
  @"    <template id=\"row\"><row class=\"row\"><text id=\"t\"/><button id=\"b\">Open</button></row></template>\n"
  @"  </virtual>\n"
  @"  <style> #list { gap: 4px; padding: 6px; } .row { gap: 8px; align-items: flex-start; } #t { flex: 1; } </style>\n"
  @"</column>\n";

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyedData : NSObject <TRVirtualDataSource>
{
@public
  NSMutableArray<NSString *> *items;   /* keys, in display order */
}
@end
@implementation KeyedData
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { return (NSInteger)[items count]; }
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { return items[(NSUInteger)i]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  NSString *k = items[(NSUInteger)i];
  NSTextField *t = (NSTextField *)[TRLoader viewWithIdentifier: @"t" inView: view];
  /* Every seventh item is long and wraps (taller than the estimate). */
  [t setStringValue: ([[k substringFromIndex: 1] integerValue] % 7 == 3)
     ? [NSString stringWithFormat: @"%@: a longer note that wraps onto more than one line at this width, so it is taller", k]
     : k];
}
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      alarm(60);
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"keys.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: doc owner: nil error: &err];
      TRVirtualBox *box = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"list" inView: root];
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      KeyedData *data = [KeyedData new];
      data->items = [NSMutableArray array];
      for (int i = 0; i < 300; i++) [data->items addObject: [NSString stringWithFormat: @"k%d", i]];
      box.dataSource = data;
      [root layoutTrellis];
      [box updateVirtualContent];
      [win makeKeyAndOrderFront: nil];

      [box scrollToItemAtIndex: 100 position: TRVirtualScrollPositionTop];
      NSInteger top = (NSInteger)box.visibleRange.location;
      NSString *topKey = data->items[(NSUInteger)top];
      CGFloat topDelta = [[box contentView] bounds].origin.y - [box.virtualLayout frameForItem: top].y;
      NSInteger fi = top + 3;
      NSString *focusKey = data->items[(NSUInteger)fi];
      [box focusFirstKeyViewOfItemAtIndex: fi];
      NSView *fview = [box viewForItemAtIndex: fi];
      NSResponder *fr = [win firstResponder];
      NSInteger tall = top + 1; while (([[data->items[(NSUInteger)tall] substringFromIndex: 1] integerValue] % 7) != 3) tall++;
      NSString *tallKey = data->items[(NSUInteger)tall];
      CGFloat tallH = [box.virtualLayout heightForItem: tall];
      Expect("setup: an item focused, a tall item measured", fview != nil && fr != nil && [box.virtualLayout isItemMeasured: tall] && tallH > 0);

      /* Sort: reverse the order. */
      data->items = [[[data->items reverseObjectEnumerator] allObjects] mutableCopy];
      [box reloadData];
      NSInteger ntop = [box indexOfItemWithKey: topKey], nf = [box indexOfItemWithKey: focusKey], nt = [box indexOfItemWithKey: tallKey];
      CGFloat nDelta = [[box contentView] bounds].origin.y - [box.virtualLayout frameForItem: ntop].y;
      printf("     top %s: %ld -> %ld (delta %.1f -> %.1f); focus %s: %ld -> %ld\n", [topKey UTF8String], (long)top, (long)ntop,
             topDelta, nDelta, [focusKey UTF8String], (long)fi, (long)nf);
      Expect("indexOfItemWithKey: follows the sort", ntop == 299 - top && nf == 299 - fi && nt == 299 - tall);
      Expect("the item at the top of the viewport stays there (same offset into it)",
             NSLocationInRange((NSUInteger)ntop, box.visibleRange) && fabs(nDelta - topDelta) < 1);
      Expect("the focused item keeps its view and the focus, at its new index",
             [box viewForItemAtIndex: nf] == fview && [win firstResponder] == fr);
      Expect("a measured height follows its item", [box.virtualLayout isItemMeasured: nt] && fabs([box.virtualLayout heightForItem: nt] - tallH) < 0.5);
      Expect("views show their new items",
             [[(NSTextField *)[TRLoader viewWithIdentifier: @"t" inView: [box viewForItemAtIndex: nf]] stringValue] hasPrefix: focusKey]);

      /* The focused item goes away. */
      [data->items removeObject: focusKey];
      [box reloadData];
      NSResponder *after = [win firstResponder];
      Expect("an item that went away gives up focus (to the list, not a recycled view)",
             [box indexOfItemWithKey: focusKey] == NSNotFound
             && !([after isKindOfClass: [NSView class]] && [(NSView *)after isDescendantOf: fview] && [fview superview] == nil));

      /* Without keys nothing changes: index-based, as before. */
      TRVirtualBox *plain = [[TRVirtualBox alloc] initWithMode: TRVirtualModeList];
      Expect("no keys: indexOfItemWithKey: is NSNotFound", [plain indexOfItemWithKey: @"k1"] == NSNotFound);
      [win close];
    }
  printf("%s\n", gFail ? "VIRTUALKEYS FAIL" : "VIRTUALKEYS OK");
  return gFail ? 1 : 0;
}
