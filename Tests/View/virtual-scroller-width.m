/* A virtual list whose scroller auto-hides (password-manager): when the
   list grows past the viewport and the vertical scroller appears, the
   rows narrow to the new content width (no horizontal overflow, no cut
   right edge), and widen again when it goes. Prints VSCROLLW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

@interface Src : NSObject <TRVirtualDataSource>
@property (nonatomic) NSInteger count;
@end
@implementation Src
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return self.count; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index
{
  (void)box;
  [(NSTextField *)view setStringValue: [NSString stringWithFormat: @"Row %ld", (long)index]];
}
@end

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

static CGFloat WidestRow(TRVirtualBox *vb, NSInteger n)
{
  CGFloat w = 0;
  for (NSInteger i = 0; i < n; i++)
    {
      NSView *v = [vb viewForItemAtIndex: i];
      if (v) w = MAX(w, NSMaxX([v frame]));
    }
  return w;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      TRVirtualBox *vb = [[TRVirtualBox alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
      [vb setAutohidesScrollers: YES];
      [vb registerViewFactory: ^NSView *{
        NSTextField *t = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 24)];
        [t setEditable: NO]; [t setBezeled: NO];
        return t;
      } forKind: @"default"];
      [vb setEstimatedSize: 24];
      Src *src = [Src new];
      src.count = 2;
      [vb setDataSource: src];
      [[w contentView] addSubview: vb];
      [vb reloadData];
      Turn();
      CGFloat wide = [vb contentSize].width;
      printf("     2 rows: content %.0f, rows %.0f, scroller %d\n", wide, WidestRow(vb, 2), [[vb verticalScroller] isHidden] ? 0 : (int)[vb hasVerticalScroller]);
      Expect("two rows fill the content width", fabs(WidestRow(vb, 2) - wide) < 0.5);

      src.count = 50;
      [vb insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(2, 48)]];
      Turn();
      CGFloat narrow = [vb contentSize].width;
      printf("     50 rows: content %.0f, rows %.0f\n", narrow, WidestRow(vb, 50));
      Expect("after growing, no row is wider than the content", WidestRow(vb, 50) <= narrow + 0.5);
      Expect("... and the rows fill it", fabs(WidestRow(vb, 50) - narrow) < 0.5);

      src.count = 2;
      [vb removeItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(2, 48)]];
      Turn();
      CGFloat back = [vb contentSize].width;
      printf("     back to 2: content %.0f, rows %.0f\n", back, WidestRow(vb, 2));
      Expect("after shrinking, the rows fill the content width again", fabs(WidestRow(vb, 2) - back) < 0.5);
      [w close];
      printf(gFail ? "VSCROLLW FAIL\n" : "VSCROLLW OK\n");
      return gFail ? 1 : 0;
    }
}
