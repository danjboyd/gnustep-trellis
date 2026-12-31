/* A chat on <virtual> (0.23): keep-place="always" holds the row at the top
   where it is, by its key, also at the very top; follow="end" opens at the
   end and stays there until a scroll leaves it. 1,000 rows from 20 to
   3,000 points high, none guessed right. Without the attributes a list at
   the very top shows its new first rows, as before.
   Prints VIRTUALFOLLOW OK. */
#import <AppKit/AppKit.h>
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

@interface Rows : NSObject <TRVirtualDataSource>
@property (nonatomic, strong) NSMutableArray<NSNumber *> *keys;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *extra;   /* a key's added height */
@property (nonatomic) NSInteger told, configured;
@end
@implementation Rows
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return (NSInteger)[self.keys count]; }
- (id)virtualBox:(TRVirtualBox *)b keyForItemAtIndex:(NSInteger)i { return self.keys[(NSUInteger)i]; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  self.configured++;
  int k = [self.keys[(NSUInteger)i] intValue], m = abs(k * 7919) % 100;
  int h = (m == 0 ? 3000 : 20 + m * 3) + [self.extra[@(k)] intValue];
  NSMutableString *t = [NSMutableString stringWithFormat: @"%d", k];
  for (int n = 0; n < m % 30; n++) [t appendString: @" word"];
  [(TRBoxView *)v setStyleDeclarations: [NSString stringWithFormat: @"min-height: %dpx", h]];
  [(NSTextField *)[TRLoader viewWithIdentifier: @"t" inView: v] setStringValue: t];
}
- (void)following:(NSNotification *)n { self.told++; }
@end

static Rows *Keys(int from, int count)
{
  Rows *r = [Rows new];
  r.keys = [NSMutableArray array];
  r.extra = [NSMutableDictionary dictionary];
  for (int i = 0; i < count; i++) [r.keys addObject: @(from + i)];
  return r;
}

static TRBoxView *gRoot;
static NSWindow *gWin;
static TRVirtualBox *List(NSString *attrs, Rows *rows)
{
  NSString *src = [NSString stringWithFormat:
    @"<column><virtual id=\"v\" no-outlet=\"yes\" template=\"r\" estimated-size=\"60\" %@ style=\"flex: 1 1 0\">"
    @"<template id=\"r\"><column><text id=\"t\">x</text><field id=\"f\"/></column></template></virtual></column>", attrs];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"follow.trellis" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return nil; }
  TRVirtualBox *v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: gRoot];
  v.dataSource = rows;
  [gWin setContentSize: NSMakeSize(300, 400)];
  [gWin setContentView: gRoot];
  [gRoot layoutTrellis];
  return v;
}

static CGFloat Offset(TRVirtualBox *v) { return [[v contentView] bounds].origin.y; }
static void Scroll(TRVirtualBox *v, CGFloat y)
{
  [[v contentView] scrollToPoint: NSMakePoint(0, y)];
  [v reflectScrolledClipView: [v contentView]];
}
/* The last row's bottom against the bottom of what shows; far off if it isn't there. */
static CGFloat Gap(TRVirtualBox *v)
{
  NSView *last = [v viewForItemAtIndex: [v.dataSource numberOfItemsInVirtualBox: v] - 1];
  return last ? NSMaxY([last frame]) - Offset(v) - [v contentSize].height : 99999;
}
static BOOL AtEnd(TRVirtualBox *v)
{
  CGFloat g = Gap(v);
  if (fabs(g) >= 1) printf("     %.1f from the end\n", g);
  return fabs(g) < 1;
}
/* The row at the top of what shows, and where it is in that. */
static NSNumber *TopKey(TRVirtualBox *v, Rows *r) { return r.keys[v.visibleRange.location]; }
static CGFloat Place(TRVirtualBox *v, Rows *r, NSNumber *key)
{
  NSView *row = [v viewForItemAtIndex: (NSInteger)[r.keys indexOfObject: key]];
  return row ? NSMinY([row frame]) - Offset(v) : 99999;
}
static BOOL Still(TRVirtualBox *v, Rows *r, NSNumber *key, CGFloat was)
{
  CGFloat now = Place(v, r, key);
  if (fabs(now - was) >= 1) printf("     row %d: %.1f, was %.1f\n", [key intValue], now, was);
  return fabs(now - was) < 1;
}
static void Older(Rows *r, NSUInteger at, int first)
{
  for (int i = 0; i < 60; i++) [r.keys insertObject: @(first + i) atIndex: at + (NSUInteger)i];
}

static void KeepPlace(void)
{
  for (NSString *attrs in @[@"", @"keep-place=\"scrolled\"", @"keep-place=\"always\""])
    {
      BOOL always = [attrs hasSuffix: @"always\""];
      printf("     <virtual %s>\n", [attrs UTF8String]);
      Rows *r = Keys(0, 1000);
      TRVirtualBox *v = List(attrs, r);
      NSNumber *top = TopKey(v, r);
      Older(r, 0, -60);
      [v reloadData];
      if (always) Expect("60 older rows at the very top: the first row stays", [top intValue] == 0 && Still(v, r, top, 0));
      else Expect("60 older rows at the very top: they show", Offset(v) < 0.5 && [TopKey(v, r) intValue] == -60);
      [v updateVirtualContent];
      if (always) Expect("...and once settled", Still(v, r, top, 0));

      [v scrollToItemAtIndex: 500 position: TRVirtualScrollPositionTop];
      Scroll(v, Offset(v) + 7);
      top = TopKey(v, r);
      CGFloat was = Place(v, r, top);
      Older(r, 0, -160);
      [v reloadData];
      Expect("in the middle, 60 more at the top: the row stays", Still(v, r, top, was));
      Older(r, [r.keys indexOfObject: top] - 3, -260);
      [v reloadData];
      Expect("...60 just above it", Still(v, r, top, was));
      [gWin setContentSize: NSMakeSize(180, 400)];
      [gRoot layoutTrellis];
      Expect("...narrower, the text wrapping", fabs([v contentSize].width - 180) < 30 && [TopKey(v, r) isEqual: top] && Still(v, r, top, was));
      Older(r, 0, -360);
      [v insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 60)]];
      Expect("...inserted, not reloaded", Still(v, r, top, was));
    }
  Rows *r = Keys(0, 1000);
  TRVirtualBox *v = List(@"keep-place=\"always\"", r);
  Older(r, 0, -60);
  [v insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 60)]];
  Expect("always, at the very top: inserted rows go above", Still(v, r, @0, 0));
  r = Keys(0, 1000);
  v = List(@"keep-place=\"always\"", r);
  [v performBatchUpdates: ^{
    Older(r, 0, -60);
    [v insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(0, 60)]];
  }];
  Expect("...in a batch too", Still(v, r, @0, 0));
}

static void Follow(void)
{
  Rows *r = Keys(0, 1000);
  TRVirtualBox *v = List(@"follow=\"end\" keep-place=\"always\"", r);
  [[NSNotificationCenter defaultCenter] addObserver: r selector: @selector(following:) name: TRScrollBoxFollowingDidChangeNotification object: v];
  Expect("follow=\"end\": it opens at the end", v.followsEnd && v.atEnd && AtEnd(v));
  if (r.configured > (NSInteger)[v.realizedIndexes count]) printf("     %ld made, %lu kept\n", (long)r.configured, (unsigned long)[v.realizedIndexes count]);
  Expect("...without making the rows before it, or any for nothing",
         [v.realizedIndexes firstIndex] > 900 && r.configured <= (NSInteger)[v.realizedIndexes count]);
  for (int i = 0; i < 5; i++) { [r.keys addObject: @(1000 + i)]; [v reloadData]; }
  Expect("...stays there as rows come", AtEnd(v));
  r.extra[@1004] = @500;
  [v reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 1004]];
  Expect("...as the last one grows", AtEnd(v));
  Older(r, 0, -60);
  [v reloadData];
  Expect("...as older ones come", AtEnd(v));
  [gWin setContentSize: NSMakeSize(180, 250)];
  [gRoot layoutTrellis];
  Expect("...and through a resize", AtEnd(v));
  [gWin setContentSize: NSMakeSize(300, 400)];
  [gRoot layoutTrellis];
  Expect("...and back", AtEnd(v) && r.told == 0);

  CGFloat o = Offset(v);
  Scroll(v, o - 10);
  Expect("a scroll 10 points up: still following, and not pulled back", v.atEnd && fabs(Offset(v) - (o - 10)) < 0.5);
  Scroll(v, o - 20);
  Scroll(v, o - 30);
  Expect("...30 points: no longer, and said so once", !v.atEnd && r.told == 1 && fabs(Offset(v) - (o - 30)) < 0.5);
  NSNumber *top = TopKey(v, r);
  CGFloat was = Place(v, r, top);
  r.extra[@1004] = @900;
  [v reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 1064]];
  [r.keys addObject: @1005];
  [v reloadData];
  Expect("...the last row grows and one comes: the row at the top stays", Still(v, r, top, was) && !v.atEnd);
  [v scrollToItemAtIndex: (NSInteger)[r.keys count] - 1 position: TRVirtualScrollPositionBottom];
  Scroll(v, Offset(v) - 60);
  r.told = 1;
  [gWin setContentSize: NSMakeSize(300, 520)];
  [gRoot layoutTrellis];
  Expect("a resize that brings the end into sight doesn't start it", AtEnd(v) && !v.atEnd && r.told == 1);
  [gWin setContentSize: NSMakeSize(300, 400)];
  [gRoot layoutTrellis];
  [v scrollToEnd];
  Expect("-scrollToEnd: there, and following", AtEnd(v) && v.atEnd && r.told == 2);
  [v scrollToItemAtIndex: 100 position: TRVirtualScrollPositionTop];
  Expect("scrolled to an item: not following", fabs(Place(v, r, r.keys[100])) < 1 && !v.atEnd && r.told == 3);
  [v scrollToItemAtIndex: (NSInteger)[r.keys count] - 1 position: TRVirtualScrollPositionBottom];
  Expect("...to the last: following again", v.atEnd && r.told == 4);
  [r.keys addObject: @1006];
  [v reloadData];
  Expect("...and a new row shows", AtEnd(v));

  /* Dragged down from far up by steps, through rows not yet measured. */
  [v scrollToItemAtIndex: 1040 position: TRVirtualScrollPositionTop];
  for (int i = 0; i < 400 && !v.atEnd; i++) Scroll(v, MIN(Offset(v) + 90, NSHeight([[v documentView] frame]) - [v contentSize].height));
  [r.keys addObject: @1007];
  [v reloadData];
  Expect("scrolled down to the end by hand: following again", v.atEnd && AtEnd(v));
  v.followsEnd = NO;
  o = Offset(v);
  [r.keys addObject: @1008];
  [v reloadData];
  Expect("followsEnd off: it stays where it is", fabs(Offset(v) - o) < 1);
  [[NSNotificationCenter defaultCenter] removeObserver: r];

  r = Keys(0, 0);
  v = List(@"follow=\"end\"", r);
  for (int i = 0; i < 30; i++) { [r.keys addObject: @(i)]; [v reloadData]; }
  Expect("an empty one that fills: at its end", v.atEnd && AtEnd(v));
  r = Keys(1, 2);
  v = List(@"follow=\"end\"", r);
  Expect("one shorter than its room: from the top", Offset(v) < 0.5 && v.atEnd);

  /* Told where to go before there's a size. */
  v = [[TRVirtualBox alloc] initWithMode: TRVirtualModeList];
  __block NSInteger made = 0;
  [v registerViewFactory: ^NSView *{
    made++;
    return [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column><text id=\"t\" no-outlet=\"yes\">x</text></column>" name: @"f" error: NULL] owner: nil error: NULL];
  } forKind: @"r"];
  v.defaultTemplate = @"r";
  r = Keys(0, 300);
  v.dataSource = r;
  [v scrollToEnd];
  Expect("-scrollToEnd before there's a size makes nothing", made == 0);
  [v setFrame: NSMakeRect(0, 0, 200, 300)];
  Expect("...and is done when there is", AtEnd(v) && !v.followsEnd && v.atEnd);
}

static void KeptRow(void)
{
  Rows *r = Keys(0, 1000);
  TRVirtualBox *v = List(@"follow=\"end\" keep-place=\"always\"", r);
  NSView *row = [v viewForItemAtIndex: 999];
  NSTextField *f = (NSTextField *)[TRLoader viewWithIdentifier: @"f" inView: row];
  [f setStringValue: @"draft"];
  [gWin makeFirstResponder: f];
  [v scrollToItemAtIndex: 10 position: TRVirtualScrollPositionTop];
  Older(r, 0, -60);
  [v reloadData];
  BOOL kept = [v viewForItemAtIndex: 1059] == row;
  [v scrollToEnd];
  Expect("a row being typed in comes back as it was", kept && [v viewForItemAtIndex: 1059] == row
         && [[f stringValue] isEqualToString: @"draft"] && AtEnd(v));
  [gWin makeFirstResponder: nil];
}

static void Errors(void)
{
  Expect("follow=\"top\" is an error", List(@"follow=\"top\"", nil) == nil);
  Expect("keep-place=\"never\" too", List(@"keep-place=\"never\"", nil) == nil);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 300, 400) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      KeepPlace();
      Follow();
      KeptRow();
      Errors();
      [gWin close];
      printf("%s\n", gFail ? "VIRTUALFOLLOW FAIL" : "VIRTUALFOLLOW OK");
    }
  return gFail ? 1 : 0;
}
