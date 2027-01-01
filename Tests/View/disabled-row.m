/* A disabled <list-row> (0.23, headless): by disabled=, by bind-enabled=, by
   a disabled list around it and by the app, in and out of a list with
   selection=. A click, a double click and Return do nothing on it, and the
   arrows, a Shift range and Select All pass over it, built or not. Enabled,
   it works as before. From events in the queue. Prints DISABLED-ROW OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRElementRegistry.h"
#import "TRListSelection.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

/* An app's own list, that disables rows itself, and what the others are
   bound to. */
@interface Model : NSObject <TRVirtualDataSource>
@property (nonatomic, copy) NSArray *rows, *some;
@property (nonatomic) BOOL listOn;
@end
@implementation Model
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { return (NSInteger)[_rows count]; }
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { return _rows[(NSUInteger)i][@"id"]; }
- (BOOL)virtualBox:(TRVirtualBox *)box canSelectItemAtIndex:(NSInteger)i { return [_rows[(NSUInteger)i][@"on"] boolValue]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)v atIndex:(NSInteger)i
{
  [v tr_setRoleValue: _rows[(NSUInteger)i][@"name"] forProp: @"title"];
  [v tr_setControlsEnabled: [_rows[(NSUInteger)i][@"on"] boolValue]];
}
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray *sent;
@end
@implementation Owner
- (void)picked:(id)s { [_sent addObject: [@"picked " stringByAppendingString: [[s tr_selectedKeys] componentsJoinedByString: @"+"]]]; }
- (void)show:(id)s { [_sent addObject: [@"show " stringByAppendingString: [s tr_actionArgument] ?: @"?"]]; }
- (void)open:(id)s { [_sent addObject: [@"open " stringByAppendingString: [s tr_actionArgument] ?: @"?"]]; }
- (void)flag:(id)s { [_sent addObject: @"flag"]; }
- (void)done:(id)s { [_sent addObject: @"default button"]; }
@end

static NSWindow *gWin;
static Owner *gOwner;
static TRBoxView *gRoot;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

static void Pump(void)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.15];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES])) [NSApp sendEvent: e];
}

static NSTimeInterval gTime = 1000;
static void Click(NSView *v, NSInteger clicks, NSUInteger mods)
{
  gTime += 5;
  NSPoint p = [v convertPoint: NSMakePoint(MIN(20, NSMidX([v bounds])), NSMidY([v bounds])) toView: nil];
  for (NSInteger c = 1; c <= clicks; c++)
    for (int up = 0; up < 2; up++)
      [NSApp postEvent: [NSEvent mouseEventWithType: up ? NSLeftMouseUp : NSLeftMouseDown location: p modifierFlags: mods
                                          timestamp: gTime += 0.12 windowNumber: [gWin windowNumber] context: nil
                                        eventNumber: 0 clickCount: c pressure: up ? 0 : 1] atStart: NO];
  Pump();
}

/* Held down: the press, and that many repeats of it. */
static void Hold(unichar c, NSUInteger mods, int repeats)
{
  NSString *ch = [NSString stringWithCharacters: &c length: 1];
  for (int i = 0; i < repeats + 2; i++)
    [NSApp postEvent: [NSEvent keyEventWithType: i == repeats + 1 ? NSKeyUp : NSKeyDown location: NSZeroPoint modifierFlags: mods
                                      timestamp: [NSDate timeIntervalSinceReferenceDate] windowNumber: [gWin windowNumber] context: nil
                                     characters: ch charactersIgnoringModifiers: ch isARepeat: i > 0 && i <= repeats keyCode: 0] atStart: NO];
  Pump();
}
static void Key(unichar c, NSUInteger mods) { Hold(c, mods, 0); }

NSString *TRRoleNameOfView(NSView *v);
static void Rows(NSView *v, NSMutableArray *into)
{
  for (NSView *s in [v subviews])
    if ([TRRoleNameOfView(s) isEqual: @"list-row"]) [into addObject: s]; else Rows(s, into);
}
static NSView *First(Class c, NSView *in)
{
  for (NSView *s in [in subviews])
    {
      NSView *f = [s isKindOfClass: c] && ![s isHidden] ? s : First(c, s);
      if (f && !([f isKindOfClass: [NSTextField class]] && [[(NSTextField *)f stringValue] length] == 0)) return f;
    }
  return nil;
}
static NSString *Title(NSView *row)
{
  NSString *t = [row tr_roleValueForProp: @"title"];
  return [t length] ? t : [(NSTextField *)First([NSTextField class], row) stringValue] ?: @"?";
}
static NSView *Row(NSView *in, NSString *title)
{
  NSMutableArray *a = [NSMutableArray array];
  Rows(in, a);
  for (NSView *r in a) if ([Title(r) isEqual: title]) return r;
  return nil;
}
/* The titles of the rows that look selected. */
static NSString *Look(NSView *in)
{
  NSMutableArray *a = [NSMutableArray array], *t = [NSMutableArray array];
  Rows(in, a);
  for (NSView *r in a) if ([[r tr_roleValueForProp: @"selected"] isEqual: @"yes"]) [t addObject: Title(r)];
  return [[t sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @"+"];
}

static void Sent(NSString *what, NSArray *want)
{
  BOOL ok = [gOwner.sent isEqual: want];
  Expect(ok ? what : [NSString stringWithFormat: @"%@: sent %@", what, [gOwner.sent componentsJoinedByString: @", "]], ok);
  [gOwner.sent removeAllObjects];
}
static void Is(NSString *what, NSString *got, NSString *want)
{
  BOOL ok = [got isEqual: want];
  Expect(ok ? what : [NSString stringWithFormat: @"%@: %@, not %@", what, got, want], ok);
}
static NSString *Keys(NSString *list) { return [[V(list) tr_selectedKeys] componentsJoinedByString: @"+"]; }
static id Focused(void) { id r = [gWin firstResponder]; return [r isKindOfClass: [TRBoxView class]] ? Title(r) : [r description]; }

/* Rows k0 to k(n-1); those in off are disabled. */
static NSArray *Items(NSInteger n, NSIndexSet *off)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = 0; i < n; i++)
    [a addObject: @{ @"id": [NSString stringWithFormat: @"k%ld", (long)i], @"name": [NSString stringWithFormat: @"Row %ld", (long)i],
                     @"on": @(![off containsIndex: (NSUInteger)i]) }];
  return a;
}
static NSIndexSet *Off(NSUInteger a, NSUInteger b)
{
  NSMutableIndexSet *s = [NSMutableIndexSet indexSetWithIndex: a];
  [s addIndex: b];
  return s;
}

/* A <virtual> of 200 rows in sight at the top; 1, 2 and 150 are off. */
static void Virtual(NSString *name, NSString *what)
{
  TRVirtualBox *list = (TRVirtualBox *)V(name);
  printf("-- %s\n", [what UTF8String]);
  Click(Row(list, @"Row 0"), 1, 0);
  Sent(@"a row that's on", (@[ @"picked k0", @"show k0" ]));
  Click(Row(list, @"Row 1"), 1, 0);
  Click(Row(list, @"Row 1"), 2, 0);
  Click(Row(list, @"Row 1"), 1, NSShiftKeyMask);
  Click(Row(list, @"Row 1"), 1, NSCommandKeyMask);
  Sent(@"clicks on one that's off", (@[]));
  Is(@"leave the selection", Keys(name), @"k0");
  Is(@"and the keyboard", Focused(), @"Row 0");
  Key(NSDownArrowFunctionKey, 0);
  Sent(@"Down goes over the two that are off", (@[ @"picked k3" ]));
  Key(NSUpArrowFunctionKey, 0);
  Sent(@"and Up", (@[ @"picked k0" ]));
  Click(Row(list, @"Row 4"), 1, NSShiftKeyMask);
  Sent(@"a Shift range leaves them out", (@[ @"picked k0+k3+k4" ]));
  Key('a', NSCommandKeyMask);
  Expect(@"Select All leaves out one that was never built", [[list tr_selectedKeys] count] == 197 && ![[list tr_selectedKeys] containsObject: @"k150"]);
  list.tr_selectedKeys = @[ @"k149" ];
  [list scrollToItemAtIndex: 148 position: TRVirtualScrollPositionTop];
  Pump();
  [gWin makeFirstResponder: Row(list, @"Row 149")];
  [gOwner.sent removeAllObjects];
  Key(NSDownArrowFunctionKey, 0);
  Sent(@"Down goes over it", (@[ @"picked k151" ]));
  [list scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
  Pump();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];   /* or it has no key window for actions to go to */
      gOwner = [Owner new];
      gOwner.sent = [NSMutableArray array];
      Model *m = [Model new];
      NSMutableIndexSet *off = [Off(1, 2) mutableCopy];
      [off addIndex: 150];
      m.rows = Items(200, off);
      m.some = Items(4, Off(1, 9));
      m.listOn = YES;
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      NSError *err = nil;
      gRoot = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column>"
        @"<list-row id=\"plain\" no-outlet=\"yes\" title=\"Plain\" arg=\"p\" action=\"show:\" open-action=\"open:\" disabled=\"yes\"/>"
        @"<list-row id=\"next\" no-outlet=\"yes\" title=\"Next\" arg=\"n\" action=\"show:\"/>"
        @"<virtual id=\"bound\" no-outlet=\"yes\" items=\"rows\" key=\"id\" height=\"200\" selection=\"multiple\" selection-action=\"picked:\">"
        @"<template id=\"row\"><column bind-enabled=\"on\"><list-row action=\"show:\" open-action=\"open:\"><label slot=\"start\" bind=\"name\"/></list-row></column></template></virtual>"
        @"<virtual id=\"own\" no-outlet=\"yes\" template=\"mine\" height=\"200\" selection=\"multiple\" selection-action=\"picked:\">"
        @"<template id=\"mine\"><list-row title=\"Row\" action=\"show:\" open-action=\"open:\"/></template></virtual>"
        @"<column bind-enabled=\"listOn\"><row-list id=\"few\" no-outlet=\"yes\" selection=\"multiple\" selection-action=\"picked:\"><column><each items=\"some\" key=\"id\">"
        @"<list-row bind-enabled=\"on\" action=\"show:\" open-action=\"open:\"><label slot=\"start\" bind=\"name\"/><button slot=\"end\" action=\"flag:\">Flag</button></list-row></each></column></row-list></column>"
        @"<button id=\"ok\" no-outlet=\"yes\" default=\"yes\" action=\"done:\">OK</button></column>"
                                                                                  name: @"rows.trellis" error: &err]
                                  owner: gOwner options: o error: &err];
      if (gRoot == nil) { printf("FAIL load: %s\nDISABLED-ROW FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 420, 760) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gWin contentView] bounds]];
      [[gWin contentView] addSubview: gRoot];
      [gWin setDelegate: (id)gOwner];   /* a <virtual>'s rows send up the chain */
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Pump();
      [(TRVirtualBox *)V(@"own") setDataSource: m];
      [(TRVirtualBox *)V(@"own") reloadData];
      Pump();

      /* On its own. */
      NSView *plain = V(@"plain");
      Expect(@"the keyboard starts elsewhere", [gWin makeFirstResponder: nil]);
      Click(plain, 1, 0);
      Click(plain, 2, 0);
      Sent(@"disabled=\"yes\": a click and a double click do nothing", (@[]));
      Expect(@"it can't have the keyboard", ![plain acceptsFirstResponder] && ![plain canBecomeKeyView]);
      [gWin makeFirstResponder: V(@"next")];
      [gWin selectPreviousKeyView: nil];
      Expect(@"Shift-Tab passes it", [gWin firstResponder] != plain);
      [plain tr_setControlsEnabled: YES];
      [gWin makeFirstResponder: V(@"next")];
      [gWin selectPreviousKeyView: nil];
      Expect(@"turned on, Shift-Tab goes to it with no layout between", [gWin firstResponder] == plain);
      Key('\r', 0);
      Sent(@"Return opens it", (@[ @"open p" ]));
      Click(plain, 1, 0);
      Sent(@"and a click is sent", (@[ @"show p" ]));
      [plain tr_setControlsEnabled: NO];
      Expect(@"turned off, the keyboard goes on to the next", [gWin firstResponder] == V(@"next"));

      Virtual(@"bound", @"items= and bind-enabled=");
      Virtual(@"own", @"a data source of the app's");

      /* A <row-list>, live. */
      printf("-- <row-list>\n");
      NSView *few = V(@"few");
      Click(Row(few, @"Row 0"), 1, 0);
      Sent(@"a row that's on", (@[ @"picked k0", @"show k0" ]));
      Click(Row(few, @"Row 1"), 2, 0);
      Click(First([NSButton class], Row(few, @"Row 1")), 1, 0);
      Sent(@"clicks on one that's off, and on its button", (@[]));
      Key(NSDownArrowFunctionKey, 0);
      Sent(@"Down goes over it", (@[ @"picked k2" ]));
      [m setSome: Items(4, Off(2, 9))];
      Pump();
      Is(@"a selected row that goes off stays selected", Keys(@"few"), @"k2");
      Is(@"the keyboard goes to the next one in the list", Focused(), @"Row 3");
      Key('\r', 0);
      Sent(@"Return doesn't open the one that's off, nor press the default button", (@[]));
      Key(NSUpArrowFunctionKey, 0);
      Sent(@"Up goes over it, to the one that's on again", (@[ @"picked k1" ]));
      Key('\r', 0);
      Sent(@"which opens", (@[ @"open k1" ]));
      m.listOn = NO;
      Pump();
      Click(Row(few, @"Row 3"), 2, 0);
      Sent(@"bind-enabled= around the list turns off every row", (@[]));
      id at = [gWin firstResponder];
      Expect(@"and the keyboard leaves it", !([at isKindOfClass: [NSView class]] && [at isDescendantOf: few]));
      m.listOn = YES;
      Pump();
      Click(Row(few, @"Row 3"), 1, 0);
      Sent(@"and on again", (@[ @"picked k3", @"show k3" ]));
      Click(Row(few, @"Row 2"), 1, 0);
      Sent(@"but not the one that was off itself", (@[]));
      [gWin orderOut: nil];
    }
  printf(gFail ? "DISABLED-ROW FAIL (%d)\n" : "DISABLED-ROW OK\n", gFail);
  return gFail != 0;
}
