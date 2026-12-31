/* selection= on <virtual> and <row-list> (0.23, headless): clicks with and
   without Shift and the shortcut key, the arrows, Space, Select All and
   Escape, across rows a <virtual> hasn't built, over a heading and a
   hidden row, and kept by key through a reload. From events in the queue.
   Prints LIST-SELECTION OK. */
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

/* An app's own list, with a heading in it, and one that's bound. */
@interface Model : NSObject <TRVirtualDataSource>
@property (nonatomic, copy) NSArray *rows, *some;
@end
@implementation Model
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { return (NSInteger)[_rows count]; }
- (NSString *)virtualBox:(TRVirtualBox *)box templateForItemAtIndex:(NSInteger)i { return _rows[(NSUInteger)i][@"kind"]; }
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { return _rows[(NSUInteger)i][@"id"]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)v atIndex:(NSInteger)i { [v tr_setRoleValue: _rows[(NSUInteger)i][@"name"] forProp: @"title"]; }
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

static TRElementRegistry *gComponents;
static void LoadError(NSString *src, NSString *want)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column>%@</column>", src] name: @"e.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = gComponents;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  NSString *got = b ? @"it loads" : [err localizedDescription];
  BOOL ok = [got rangeOfString: want].location != NSNotFound;
  Expect(ok ? [want isEqual: @"it loads"] ? [src stringByAppendingString: @" loads"] : [@"load error: " stringByAppendingString: want] : [NSString stringWithFormat: @"%@: %@", want, got], ok);
}

static NSArray *Items(NSInteger n, NSInteger without)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = 0; i < n; i++)
    if (i != without)
      [a addObject: @{ @"id": [NSString stringWithFormat: @"k%ld", (long)i], @"name": [NSString stringWithFormat: @"Row %ld", (long)i],
                       @"kind": i == 3 ? @"head" : @"row" }];
  return a;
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
      m.rows = Items(200, -1);
      m.some = @[ @{ @"id": @1, @"name": @"One" }, @{ @"id": @2, @"name": @"Two" }, @{ @"id": @3, @"name": @"Three" }, @{ @"id": @4, @"name": @"Four" } ];
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      NSError *err = nil;
      gRoot = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column>"
        @"<field id=\"first\" no-outlet=\"yes\"/>"
        @"<virtual id=\"list\" no-outlet=\"yes\" template=\"row\" height=\"200\" selection=\"multiple\" selection-action=\"picked:\">"
        @"<template id=\"row\"><list-row title=\"Row\" action=\"show:\" open-action=\"open:\"/></template>"
        @"<template id=\"head\"><label>Heading</label></template></virtual>"
        @"<row-list id=\"few\" no-outlet=\"yes\" selection=\"multiple\" selection-action=\"picked:\"><column><each items=\"some\" key=\"id\"><list-row><label slot=\"start\" bind=\"name\"/><button slot=\"end\" action=\"flag:\">Flag</button></list-row></each></column></row-list>"
        @"<row-list id=\"one\" no-outlet=\"yes\" selection=\"single\" selection-action=\"picked:\"><list-row title=\"A\" arg=\"a\" action=\"show:\"/><list-row title=\"B\" arg=\"b\" action=\"show:\"/></row-list>"
        @"<button id=\"ok\" no-outlet=\"yes\" default=\"yes\" action=\"done:\">OK</button></column>"
                                                                                  name: @"list.trellis" error: &err]
                                  owner: gOwner options: o error: &err];
      if (gRoot == nil) { printf("FAIL load: %s\nLIST-SELECTION FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 420, 620) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gWin contentView] bounds]];
      [[gWin contentView] addSubview: gRoot];
      [gWin setDelegate: (id)gOwner];   /* a <virtual>'s rows send up the chain */
      TRVirtualBox *list = (TRVirtualBox *)V(@"list");
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Pump();
      list.dataSource = m;
      [list reloadData];
      Pump();
      NSUInteger shift = NSShiftKeyMask, cmd = NSCommandKeyMask;

      /* A <virtual>. */
      Click(Row(list, @"Row 1"), 1, 0);
      Sent(@"a click selects the row, and sends action=", (@[ @"picked k1", @"show k1" ]));
      Is(@"it looks selected", Look(list), @"Row 1");
      Click(Row(list, @"Row 1"), 1, 0);
      Sent(@"a click on the one selected row sends action= only", (@[ @"show k1" ]));
      Click(Row(list, @"Row 4"), 1, shift);
      Sent(@"Shift-click takes the range without the heading in it, and sends no action=", (@[ @"picked k1+k2+k4" ]));
      Is(@"they all look it", Look(list), @"Row 1+Row 2+Row 4");
      Click(Row(list, @"Row 2"), 1, cmd);
      Sent(@"a click with the shortcut key takes one out", (@[ @"picked k1+k4" ]));
      Click(Row(list, @"Row 2"), 1, cmd);
      Sent(@"and puts it back", (@[ @"picked k1+k2+k4" ]));
      Click(Row(list, @"Row 4"), 2, 0);
      Sent(@"a double click opens once", (@[ @"picked k4", @"show k4", @"open k4" ]));
      Key(NSUpArrowFunctionKey, 0);
      Sent(@"Up goes over the heading", (@[ @"picked k2" ]));
      Is(@"with the keyboard", Focused(), @"Row 2");
      Key(NSDownArrowFunctionKey, shift);
      Sent(@"Shift-Down adds the next one", (@[ @"picked k2+k4" ]));
      Key(NSUpArrowFunctionKey, shift);
      Sent(@"and Shift-Up gives it back", (@[ @"picked k2" ]));
      Key('\r', 0);
      Sent(@"Return opens, not the default button", (@[ @"open k2" ]));
      Hold('\r', 0, 3);
      Sent(@"held down, it opens once", (@[ @"open k2" ]));
      Key(NSEndFunctionKey, shift);
      Expect(@"Shift-End takes rows that were never built", [[list tr_selectedKeys] count] == 197 && [[[list tr_selectedKeys] lastObject] isEqual: @"k199"]);
      Is(@"and goes there", Focused(), @"Row 199");
      Expect(@"where the rows look selected", [Row(list, @"Row 198") tr_roleValueForProp: @"selected"] != nil
             && [[Row(list, @"Row 198") tr_roleValueForProp: @"selected"] isEqual: @"yes"]);
      [gOwner.sent removeAllObjects];
      Key(NSHomeFunctionKey, 0);
      Sent(@"Home", (@[ @"picked k0" ]));
      Is(@"rows used again don't keep the look", Look(list), @"Row 0");
      Key(NSPageDownFunctionKey, 0);
      NSInteger page = (NSInteger)list.visibleRange.length, to = [[[list tr_selectedKey] substringFromIndex: 1] integerValue];
      Expect(([NSString stringWithFormat: @"Page Down goes about a page (%ld rows show, to %ld)", (long)page, (long)to]), page > 4 && page < 40 && labs(to - page) < 4);
      Key(NSHomeFunctionKey, 0);
      [gOwner.sent removeAllObjects];
      Key(NSDownArrowFunctionKey, cmd);
      Sent(@"the shortcut key and an arrow move the keyboard only", (@[]));
      Is(@"to the next row", Focused(), @"Row 1");
      Key(' ', 0);
      Sent(@"where Space adds it", (@[ @"picked k0+k1" ]));
      list.tr_selectedKeys = @[ @"k2", @"k150", @"nobody" ];
      Sent(@"set from code, nothing is sent", (@[]));
      Is(@"and a key no row has is left out", Keys(@"list"), @"k2+k150");
      m.rows = Items(200, 1);
      [list reloadData];
      Pump();
      Is(@"a reload keeps them by key", Keys(@"list"), @"k2+k150");
      Is(@"and their look, a place further up", Look(list), @"Row 2");
      m.rows = Items(200, 2);
      [list reloadData];
      Pump();
      Is(@"one that's gone isn't selected", Keys(@"list"), @"k150");
      Sent(@"which the app did itself, so nothing is sent", (@[]));
      Click(Row(list, @"Row 1"), 1, 0);
      [gOwner.sent removeAllObjects];
      Expect(@"Select All goes to the row's list", [NSApp sendAction: @selector(selectAll:) to: nil from: nil] && [[list tr_selectedKeys] count] == 198);
      [gOwner.sent removeAllObjects];
      Key(0x1b, 0);
      Sent(@"Escape selects none", (@[ @"picked " ]));
      Is(@"nor do any look it", Look(list), @"");

      /* Tab: one stop. */
      [gWin makeFirstResponder: Row(list, @"Row 1")];
      [gWin selectNextKeyView: nil];
      Pump();
      id at = [gWin firstResponder];
      Expect(@"Tab leaves the list", [at isKindOfClass: [NSView class]] && ![at isDescendantOf: list]);
      Is(@"for the first row of the next one", Focused(), @"One");
      [gWin selectPreviousKeyView: nil];
      Pump();
      Is(@"and Shift-Tab goes back to where it was", Focused(), @"Row 1");

      /* A <row-list>. */
      NSView *few = V(@"few");
      Click(Row(few, @"One"), 1, 0);
      Sent(@"a <row-list>'s rows select without an action=", (@[ @"picked 1" ]));
      NSView *three = Row(few, @"Three");
      [(TRBoxView *)[three superview] setHidden: YES forSubview: three];
      [gRoot layoutTrellis];
      Click(Row(few, @"Four"), 1, shift);
      Sent(@"a range leaves out a hidden row", (@[ @"picked 1+2+4" ]));
      [(TRBoxView *)[three superview] setHidden: NO forSubview: three];
      [gRoot layoutTrellis];
      NSView *b = First([NSButton class], Row(few, @"Two"));
      gTime += 5;
      Click(b, 1, 0);
      Sent(@"a button in a row keeps its click", (@[ @"flag" ]));
      Is(@"and leaves the selection", Keys(@"few"), @"1+2+4");
      m.some = @[ @{ @"id": @4, @"name": @"Four" }, @{ @"id": @5, @"name": @"Five" }, @{ @"id": @1, @"name": @"One, renamed" } ];
      Pump();
      Is(@"an <each> keeps it by key, in the new order", Keys(@"few"), @"4+1");
      Is(@"and its look", Look(few), @"Four+One, renamed");
      Expect(@"the list's heading can change", [few tr_setRoleValue: @"New" forProp: @"heading"]);
      Is(@"and the selection stays", Keys(@"few"), @"4+1");
      [gOwner.sent removeAllObjects];

      /* One at a time. */
      NSView *one = V(@"one");
      Click(Row(one, @"A"), 1, 0);
      Sent(@"selection=\"single\": a click", (@[ @"picked a", @"show a" ]));
      Click(Row(one, @"B"), 1, shift);
      Sent(@"Shift is a click like any other", (@[ @"picked b", @"show b" ]));
      Key(NSUpArrowFunctionKey, shift);
      Sent(@"and an arrow like any other", (@[ @"picked a" ]));
      Key(' ', 0);
      Sent(@"Space still sends action=", (@[ @"show a" ]));
      Key(NSUpArrowFunctionKey, 0);
      Sent(@"Up on the first row stays", (@[]));

      LoadError(@"<virtual items=\"r\" selection=\"multiple\"><template id=\"a\"><list-row/></template></virtual>", @"give the <virtual> key=");
      LoadError(@"<virtual items=\"r\" key=\"id\" selection=\"many\"><template id=\"a\"><list-row/></template></virtual>", @"none, single or multiple");
      LoadError(@"<virtual items=\"r\" key=\"id\" selection=\"single\"><template id=\"a\"><label/></template></virtual>", @"selects <list-row>s");
      LoadError(@"<virtual items=\"r\" key=\"id\" selection-action=\"picked:\"><template id=\"a\"><list-row/></template></virtual>", @"needs selection=");
      LoadError(@"<virtual items=\"r\" key=\"id\" selection=\"single\" selection-action=\"nope:\"><template id=\"a\"><list-row/></template></virtual>", @"nope:");
      LoadError(@"<row-list selection=\"single\"><list-row title=\"A\"/></row-list>", @"names rows by key");
      LoadError(@"<row-list selection=\"single\"><column><each items=\"r\"><list-row title=\"A\"/></each></column></row-list>", @"names rows by key");

      /* Rows the list can't see, in a component. */
      gComponents = [TRElementRegistry new];
      NSError *cerr = nil;
      Expect(@"the components register", [gComponents registerComponentsFromString:
        @"<components><component name=\"x-row\"><column><list-row title=\"A\" data-key=\"a\"/></column></component>"
        @"<component name=\"x-outer\"><column><x-row/></column></component>"
        @"<component name=\"x-own\"><column><row-list selection=\"single\"><list-row title=\"A\" data-key=\"a\"/></row-list></column></component>"
        @"<component name=\"x-note\"><column><label>Note</label></column></component></components>" name: @"c.trellis" error: &cerr]);
      LoadError(@"<row-list selection=\"single\"><x-row/></row-list>", @"inside a component (<x-row>): write the row in the <row-list> itself");
      LoadError(@"<row-list selection=\"single\"><column><x-outer/></column></row-list>", @"inside a component (<x-outer>)");
      LoadError(@"<virtual items=\"r\" key=\"id\" selection=\"single\"><template id=\"a\"><x-row/></template></virtual>",
                @"inside a component (<x-row>): write the row in the <template> itself");
      LoadError(@"<row-list selection=\"none\"><x-row/></row-list>", @"it loads");
      LoadError(@"<row-list selection=\"single\"><x-note/><list-row title=\"B\" data-key=\"b\"/></row-list>", @"it loads");
      LoadError(@"<column><x-own/></column>", @"it loads");
      printf("LIST-SELECTION %s\n", gFail ? "FAIL" : "OK");
      return gFail != 0;
    }
}
