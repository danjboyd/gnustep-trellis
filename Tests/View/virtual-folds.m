/* bind-expanded= on a <disclosure> and a foldable <row-list> (0.23): open
   as the model says, and the user's change written there. In a <virtual>
   it's read from the row's item before the row is measured, so what's open
   stays with its item when rows are recycled or reloaded; a click measures
   the row again, without configuring it, and the row at the top stays.
   Prints VIRTUALFOLDS OK. */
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

@interface Item : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) NSNumber *open;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, strong) NSNumber *open;
@end
@implementation Model
@end

static NSArray *Items(int n, NSArray *old)
{
  NSMutableArray *a = [NSMutableArray array];
  for (int i = 0; i < n; i++)
    {
      Item *it = [Item new];
      it.key = [NSString stringWithFormat: @"k%d", i];
      it.open = old ? [(Item *)old[(NSUInteger)i] open] : @NO;
      [a addObject: it];
    }
  return a;
}

static NSWindow *gWin;
static TRBoxView *gRoot;
static TRBoxView *Show(NSString *markup, id model)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"folds.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = model;
  gRoot = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return nil; }
  [gWin setContentView: gRoot];
  [gRoot layoutTrellis];
  return gRoot;
}

static void Turn(void) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]]; }

static TRVirtualBox *gList;
static NSView *Row(NSInteger i) { return [gList viewForItemAtIndex: i]; }
static NSView *In(NSView *v, NSString *ident) { return v ? [TRLoader viewWithIdentifier: ident inView: v] : nil; }
static CGFloat High(NSInteger i) { return NSHeight([Row(i) frame]); }
static CGFloat Offset(void) { return [[gList contentView] bounds].origin.y; }
static BOOL Shown(NSInteger i) { NSView *b = In(Row(i), @"body"); return b != nil && ![b isHiddenOrHasHiddenAncestor]; }
static void Toggle(NSView *in)
{
  NSButton *b = (NSButton *)In(in, @"tr-fold-toggle");
  if (b == nil) printf("     no toggle\n");
  [b performClick: nil];
}
/* Each row starts where the one before it ends. */
static BOOL Stacked(void)
{
  NSIndexSet *s = [gList realizedIndexes];
  for (NSUInteger i = [s firstIndex]; i != NSNotFound; i = [s indexGreaterThanIndex: i])
    if ([s containsIndex: i + 1] && fabs(NSMaxY([Row((NSInteger)i) frame]) - NSMinY([Row((NSInteger)i + 1) frame])) > 0.5)
      { printf("     row %lu ends at %.1f, the next starts at %.1f\n", (unsigned long)i, NSMaxY([Row((NSInteger)i) frame]), NSMinY([Row((NSInteger)i + 1) frame])); return NO; }
  return YES;
}

static void InList(NSString *fold, NSString *end, const char *what)
{
  printf("     %s\n", what);
  Model *m = [Model new];
  m.items = Items(1000, nil);
  [(Item *)m.items[2] setOpen: @YES];
  Show([NSString stringWithFormat:
    @"<column><virtual id=\"v\" no-outlet=\"yes\" items=\"items\" key=\"key\" template=\"r\" estimated-size=\"40\" style=\"flex: 1 1 0\">"
    @"<template id=\"r\"><column><field id=\"f\"/>%@ bind-expanded=\"open\"><box id=\"body\" style=\"height: 100px\"/>%@</column></template></virtual></column>", fold, end], m);
  gList = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: gRoot];
  CGFloat shut = High(0), open = High(2);
  Expect("open as its item says, and measured so", open >= shut + 100 && Shown(2) && !Shown(0) && Stacked());

  NSView *row = Row(1);
  [(NSTextField *)In(row, @"f") setStringValue: @"draft"];
  Toggle(row);
  Expect("a click opens it, and its item says so", [[(Item *)m.items[1] open] boolValue] && Shown(1) && fabs(High(1) - open) < 1);
  Expect("...the rows after it move", Stacked());
  Turn();
  Expect("...it's the same row, as it was", Row(1) == row && [[(NSTextField *)In(row, @"f") stringValue] isEqualToString: @"draft"] && Stacked());

  [gList scrollToItemAtIndex: 500 position: TRVirtualScrollPositionTop];
  Turn();
  BOOL none = YES;
  for (NSInteger i = (NSInteger)[[gList realizedIndexes] firstIndex]; i <= (NSInteger)[[gList realizedIndexes] lastIndex]; i++)
    if (Shown(i) || fabs(High(i) - shut) > 1) none = NO;
  Expect("far away, no recycled row is open", none);
  Toggle(Row(501));
  [[gList contentView] scrollToPoint: NSMakePoint(0, Offset() + 7)];
  [gList reflectScrolledClipView: [gList contentView]];
  CGFloat was = NSMinY([Row(500) frame]) - Offset();
  Toggle(Row(502));
  CGFloat now = NSMinY([Row(500) frame]) - Offset();
  Expect("one opened further down: the row at the top stays", fabs(now - was) < 1 && Shown(502) && Stacked());
  Toggle(Row(499));
  now = NSMinY([Row(500) frame]) - Offset();
  Expect("...and one just above the top", fabs(now - was) < 1 && [[(Item *)m.items[499] open] boolValue] && Stacked());
  [gList scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
  Turn();
  Expect("back at the top, 1 and 2 are open as before", Shown(1) && Shown(2) && !Shown(0) && !Shown(3) && fabs(High(1) - open) < 1 && Stacked());

  m.items = Items(1000, m.items);
  Turn();
  Expect("reloaded with new items for the same keys", Shown(1) && Shown(2) && !Shown(0) && Stacked());
  [(Item *)m.items[1] setOpen: @NO];
  [gList reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: 1]];
  Turn();
  Expect("the model shut one", !Shown(1) && fabs(High(1) - shut) < 1 && Stacked());
  Toggle(Row(2));
  Turn();
  Expect("a click shuts one", !Shown(2) && ![[(Item *)m.items[2] open] boolValue] && fabs(High(2) - shut) < 1 && Stacked());

  gList.followsEnd = YES;
  Toggle(Row(998));
  Turn();
  Expect("in a list that follows its end, the end stays in sight",
         Shown(998) && gList.atEnd && fabs(NSMaxY([Row(999) frame]) - Offset() - [gList contentSize].height) < 1);
}

static void Alone(void)
{
  Model *m = [Model new];
  Show(@"<column><disclosure id=\"d\" no-outlet=\"yes\" title=\"More\" expanded=\"yes\" bind-expanded=\"open\"><box id=\"body\" no-outlet=\"yes\" style=\"height: 50px\"/></disclosure></column>", m);
  NSView *d = [TRLoader viewWithIdentifier: @"d" inView: gRoot], *body = [TRLoader viewWithIdentifier: @"body" inView: gRoot];
  Expect("in a page: nothing in the model, as the markup says", ![body isHiddenOrHasHiddenAncestor]);
  m.open = @NO;
  Turn();
  [gRoot layoutTrellis];
  Expect("...shut by the model", [body isHiddenOrHasHiddenAncestor]);
  Toggle(d);
  [gRoot layoutTrellis];
  Expect("...opened by a click, and written", [m.open boolValue] && ![body isHiddenOrHasHiddenAncestor]);
}

static void Errors(void)
{
  Expect("bind-expanded=\"!open\" is an error", Show(@"<column><disclosure title=\"a\" bind-expanded=\"!open\"/></column>", nil) == nil);
  Expect("...on a <row-list> that doesn't fold", Show(@"<column><row-list heading=\"a\" bind-expanded=\"open\"/></column>", nil) == nil);
  Expect("...with autosave=", Show(@"<column><disclosure title=\"a\" autosave=\"a\" bind-expanded=\"open\"/></column>", nil) == nil);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 300, 500) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      InList(@"<disclosure title=\"Steps\"", @"</disclosure>", "<disclosure>");
      InList(@"<row-list heading=\"Steps\" foldable=\"yes\" folded=\"yes\"", @"</row-list>", "<row-list>");
      Alone();
      Errors();
      [gWin close];
      printf("%s\n", gFail ? "VIRTUALFOLDS FAIL" : "VIRTUALFOLDS OK");
    }
  return gFail ? 1 : 0;
}
