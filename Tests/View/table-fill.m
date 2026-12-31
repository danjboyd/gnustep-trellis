/* A <table>'s selected fill, as drawn (0.14.6; fun-themes saw a row keep
   it after a click on another row): the pixels of each row after real
   clicks, in the window and drawn afresh, with one row selected or
   several allowed; and a recycled row of a <virtual> list that takes
   turns between a fill and none. Prints TABLEFILL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTableView.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Owner
@end

/* Neither grey nor white: the accent, whatever the theme's is. */
static BOOL Tinted(NSColor *c)
{
  c = [c colorUsingColorSpaceName: NSDeviceRGBColorSpace];
  CGFloat r = [c redComponent], g = [c greenComponent], b = [c blueComponent];
  return MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) > 0.15;
}

/* A point near a view's right end, clear of its text. What's in the
   window (fresh = NO), or the whole content view drawn again. */
static NSColor *Pixel(NSView *v, BOOL fresh)
{
  NSView *root = [[v window] contentView];
  NSPoint p = [root convertPoint: NSMakePoint(NSMaxX([v bounds]) - 14, NSMidY([v bounds])) fromView: v];
  NSBitmapImageRep *rep;
  if (fresh)
    {
      rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
      [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
    }
  else
    {
      [root lockFocus];
      rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: [root bounds]];
      [root unlockFocus];
    }
  CGFloat y = [root isFlipped] ? p.y : NSHeight([root bounds]) - p.y;
  CGFloat k = [rep pixelsHigh] / NSHeight([root bounds]);
  return [rep colorAtX: (NSInteger)(p.x * k) y: (NSInteger)(y * k)];
}

static void Settle(NSWindow *w)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.3]];
  [w displayIfNeeded];
}

static NSString *Fills(TRTableView *t, NSArray *views, BOOL fresh)
{
  NSMutableString *s = [NSMutableString string];
  for (NSView *v in views) [s appendString: Tinted(Pixel(v, fresh)) ? @"X" : @"-"];
  return s;
}

static void Click(NSWindow *w, NSView *v)
{
  NSPoint p = [v convertPoint: NSMakePoint(60, NSMidY([v bounds])) toView: nil];
  for (NSNumber *type in @[ @(NSLeftMouseDown), @(NSLeftMouseUp) ])
    [w sendEvent: [NSEvent mouseEventWithType: [type unsignedIntegerValue] location: p modifierFlags: 0 timestamp: 0
                                 windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
}

static void Table(BOOL several)
{
  NSString *how = several ? @"several allowed" : @"one at a time";
  Owner *o = [Owner new];
  o.rows = @[ @{ @"id": @"1", @"name": @"First" }, @{ @"id": @"2", @"name": @"Second" }, @{ @"id": @"3", @"name": @"Third" } ];
  NSString *src = [NSString stringWithFormat:
    @"<column style=\"padding: 8px\"><table id=\"t\" no-outlet=\"yes\" items=\"rows\" key=\"id\"%@ style=\"flex-grow: 1\">"
    @"<table-column id=\"name\" title=\"Name\" width=\"flex\" bind=\"name\"/></table></column>", several ? @" selection=\"multiple\"" : @""];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"Selection.trellis" error: NULL];
  TRLoadOptions *opt = [TRLoadOptions new];
  opt.dataContext = o;
  TRBoxView *root = [TRLoader loadDocument: d owner: o options: opt error: NULL];
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 390, 168) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [w makeKeyAndOrderFront: nil];
  [root layoutTrellis];
  Settle(w);
  TRTableView *t = (TRTableView *)[TRLoader viewWithIdentifier: @"t" inView: root];
  TRVirtualBox *body = [t valueForKey: @"_body"];
  NSArray *rows = @[ [body viewForItemAtIndex: 0], [body viewForItemAtIndex: 1], [body viewForItemAtIndex: 2] ];
  NSArray *want = @[ @"X--", @"--X", @"-X-", @"X--" ], *at = @[ @0, @2, @1, @0 ];
  for (NSUInteger i = 0; i < [want count]; i++)
    {
      NSUInteger r = [at[i] unsignedIntegerValue];
      Click(w, rows[r]);
      Settle(w);
      NSString *drawn = Fills(t, rows, NO), *fresh = Fills(t, rows, YES);
      printf("     keys %s, in the window %s, drawn again %s\n", [[t.selectedKeys componentsJoinedByString: @","] UTF8String], [drawn UTF8String], [fresh UTF8String]);
      Expect([NSString stringWithFormat: @"%@: a click on row %lu fills that row only", how, (unsigned long)r + 1],
             [drawn isEqualToString: want[i]] && [fresh isEqualToString: want[i]]);
    }
  [w close];
}

@interface Stripes : NSObject <TRVirtualDataSource>
@end
@implementation Stripes
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return 200; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i
{
  [(TRBoxView *)v setStyleDeclarations: i % 2 ? @"height: 20px; background-color: #ff2020" : @"height: 20px; background-color: transparent"];
}
@end

static void Recycled(void)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column><virtual id=\"v\" no-outlet=\"yes\" template=\"r\" estimated-size=\"20\" style=\"flex: 1 1 0\">"
    @"<template id=\"r\"><row style=\"height: 20px\"/></template></virtual></column>" name: @"stripes.trellis" error: NULL];
  TRBoxView *root = [TRLoader loadDocument: d owner: nil error: NULL];
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(80, 80, 200, 100) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [w makeKeyAndOrderFront: nil];
  TRVirtualBox *v = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
  Stripes *s = [Stripes new];
  v.dataSource = s;
  [v reloadData];
  [root layoutTrellis];
  Settle(w);
  NSMutableDictionary *was = [NSMutableDictionary dictionary];
  int swapped = 0, seen = 0, right = 0;
  for (NSNumber *top in @[ @0, @7, @60, @61, @120, @33 ])
    {
      [v scrollToItemAtIndex: [top integerValue] position: TRVirtualScrollPositionTop];
      [root layoutTrellis];
      Settle(w);
      for (NSInteger i = [top integerValue]; i < [top integerValue] + 4; i++)
        {
          NSView *row = [v viewForItemAtIndex: i];
          if (row == nil) continue;
          NSValue *k = [NSValue valueWithNonretainedObject: row];
          if (was[k] != nil && [was[k] integerValue] % 2 != i % 2) swapped++;
          was[k] = @(i);
          seen++;
          if (Tinted(Pixel(row, NO)) == (i % 2 == 1) && Tinted(Pixel(row, YES)) == (i % 2 == 1)) right++;
        }
    }
  printf("     %d rows seen, %d right, %d in a view that had the other fill\n", seen, right, swapped);
  Expect(@"recycled rows with a fill or none draw their own", seen >= 20 && right == seen && swapped > 0);
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Table(NO);
      Table(YES);
      Recycled();
      printf("%s\n", gFail ? "TABLEFILL FAIL" : "TABLEFILL OK");
    }
  return gFail ? 1 : 0;
}
