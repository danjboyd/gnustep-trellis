/* -virtualBox:objectForItemAtIndex: (0.23): the bind-*= in a <virtual>'s
   rows with a data source of the app's own read and write the item's
   object, bound before the row is configured. A click on a fold writes it,
   a reused row shows its own item's, building or reusing a row writes
   nothing, and after an insert the row writes the new object only. Without
   the method the bindings do nothing. Prints VIRTUALOBJECTS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRListSelection.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static int gWrites;
@interface Entry : NSObject
{
  NSNumber *_open, *_done;
}
@property (nonatomic, copy) NSString *key, *name;
@property (nonatomic, strong) NSNumber *open, *done;
@property (nonatomic, assign) BOOL usable;
@property (nonatomic, assign) int writes;
@end
@implementation Entry
- (NSNumber *)open { return _open; }
- (void)setOpen:(NSNumber *)o { _open = o; self.writes++; gWrites++; }
- (NSNumber *)done { return _done; }
- (void)setDone:(NSNumber *)o { _done = o; self.writes++; gWrites++; }
@end

static Entry *Make(NSString *key)
{
  Entry *e = [Entry new];
  e.key = key;
  e.name = [@"name " stringByAppendingString: key];
  e.usable = YES;
  return e;
}

/* No objectForItemAtIndex: as an app's before 0.23. */
@interface Plain : NSObject <TRVirtualDataSource>
@property (nonatomic, strong) NSMutableArray *entries;
@property (nonatomic, copy) NSString *boundFirst;   /* the label when item 0 is configured */
@end
@implementation Plain
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return (NSInteger)[self.entries count]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  (void)box;
  if (i == 0) self.boundFirst = [(NSTextField *)[TRLoader viewWithIdentifier: @"name" inView: view] stringValue];
  [(NSTextField *)[TRLoader viewWithIdentifier: @"code" inView: view] setStringValue: [NSString stringWithFormat: @"row %ld", (long)i]];
}
@end

static long gAsked;
@interface Bound : Plain
@end
@implementation Bound
- (id)virtualBox:(TRVirtualBox *)box objectForItemAtIndex:(NSInteger)i { (void)box; gAsked++; return self.entries[(NSUInteger)i]; }
@end

@interface Keyed : Bound
@end
@implementation Keyed
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { (void)box; return [(Entry *)self.entries[(NSUInteger)i] key]; }
@end

static NSWindow *gWin;
static TRVirtualBox *gList;
static void Turn(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
  [(TRBoxView *)[gWin contentView] layoutTrellis];
}
static NSView *Row(NSInteger i) { return [gList viewForItemAtIndex: i]; }
static NSView *In(NSInteger i, NSString *ident) { NSView *v = Row(i); return v ? [TRLoader viewWithIdentifier: ident inView: v] : nil; }
static NSString *Text(NSInteger i, NSString *ident) { return [(NSTextField *)In(i, ident) stringValue]; }
static BOOL Shown(NSInteger i) { NSView *b = In(i, @"body"); return b != nil && ![b isHiddenOrHasHiddenAncestor]; }
static void Press(NSInteger i, NSString *ident)
{
  NSButton *b = (NSButton *)In(i, ident);
  if (b == nil) printf("     no %s in row %ld\n", [ident UTF8String], (long)i);
  [b performClick: nil];
}

static BOOL Show(NSString *markup, Plain *ds)
{
  NSError *err = nil;
  TRElementRegistry *reg = [TRElementRegistry new];
  [reg registerFormatter: ^id (id v) { return [NSString stringWithFormat: @"<%@>", v]; } forName: @"angle"];
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = reg;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"objects.trellis" error: &err];
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (root == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return NO; }
  [gWin setContentView: root];
  gList = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"v" inView: root];
  gList.dataSource = ds;
  [gList reloadData];
  Turn();
  return YES;
}

static NSMutableArray *Entries(int n)
{
  NSMutableArray *a = [NSMutableArray array];
  for (int i = 0; i < n; i++) [a addObject: Make([NSString stringWithFormat: @"k%d", i])];
  return a;
}

static NSString *const kRows =
  @"<column><virtual id=\"v\" no-outlet=\"yes\" estimated-size=\"60\" style=\"flex: 1 1 0\"><template id=\"r\"><column>"
  @"<label id=\"name\" bind=\"name\" format=\"angle\"/><label id=\"code\"/><checkbox id=\"done\" title=\"Done\" bind-value=\"done\"/>"
  @"<disclosure title=\"Steps\" bind-expanded=\"open\"><box id=\"body\" style=\"height: 80px\"/></disclosure>"
  @"</column></template></virtual></column>";

static void Rows(Bound *ds, const char *what)
{
  printf("     %s\n", what);
  ds.entries = Entries(300);
  [(Entry *)ds.entries[2] setOpen: @YES];
  for (Entry *e in ds.entries) e.writes = 0;
  gWrites = 0;
  if (!Show(kRows, ds)) { Expect("loads", NO); return; }
  Expect("bound to its object, with the registry's format", [Text(1, @"name") isEqualToString: @"<name k1>"]);
  Expect("...before it's configured", [ds.boundFirst isEqualToString: @"<name k0>"] && [Text(1, @"code") isEqualToString: @"row 1"]);
  Expect("open as the object says", Shown(2) && !Shown(0) && !Shown(1));
  Expect("building the rows writes nothing", gWrites == 0);

  Press(1, @"tr-fold-toggle");
  Turn();
  Entry *one = ds.entries[1];
  Expect("a click on a fold writes its object, once", Shown(1) && [one.open boolValue] && one.writes == 1 && gWrites == 1);
  Press(0, @"done");
  Entry *zero = ds.entries[0];
  Expect("...and one on a checkbox", [zero.done boolValue] && zero.writes == 1 && gWrites == 2);

  gWrites = 0;
  BOOL none = YES;
  for (NSInteger at = 20; at < 290; at += 9)
    {
      [gList scrollToItemAtIndex: at position: TRVirtualScrollPositionTop];
      Turn();
      if (Shown(at) || [(NSButton *)In(at, @"done") state] != NSOffState
          || ![Text(at, @"name") isEqualToString: [NSString stringWithFormat: @"<name k%ld>", (long)at]]) none = NO;
    }
  Expect("a reused row shows its own item's", none);
  [gList scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
  Turn();
  Expect("...and back at the top they're as they were", Shown(1) && Shown(2) && !Shown(0) && [(NSButton *)In(0, @"done") state] == NSOnState);
  Expect("reusing rows writes nothing", gWrites == 0);

  /* One more above: each index has another object. */
  Entry *came = Make(@"new");
  [ds.entries insertObject: came atIndex: 0];
  [gList reloadData];
  [gList scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
  Turn();
  Expect("after an insert above, every row is its new object's",
         [Text(0, @"name") isEqualToString: @"<name new>"] && !Shown(0) && !Shown(1) && Shown(2) && Shown(3)
         && [(NSButton *)In(0, @"done") state] == NSOffState && [(NSButton *)In(1, @"done") state] == NSOnState);
  Expect("...with nothing written", gWrites == 0);
  int was = zero.writes, wasOne = one.writes;
  Press(0, @"tr-fold-toggle");
  Press(0, @"done");
  Turn();
  Expect("...and a click writes the new one only",
         [came.open boolValue] && [came.done boolValue] && came.writes == 2 && gWrites == 2 && zero.writes == was && one.writes == wasOne);
}

static void Without(void)
{
  printf("     without the method\n");
  Plain *ds = [Plain new];
  ds.entries = Entries(20);
  [(Entry *)ds.entries[1] setOpen: @YES];
  gWrites = 0;
  if (!Show(kRows, ds)) { Expect("loads", NO); return; }
  Press(0, @"tr-fold-toggle");
  Turn();
  Expect("the row is the app's own: nothing read, nothing written",
         [Text(1, @"name") length] == 0 && [Text(1, @"code") isEqualToString: @"row 1"] && !Shown(1) && Shown(0) && gWrites == 0);
}

/* nil: as the markup says, until the person changes it. */
static void Untouched(void)
{
  printf("     expanded=\"yes\", and nothing in the objects\n");
  Keyed *ds = [Keyed new];
  ds.entries = Entries(200);
  if (!Show([kRows stringByReplacingOccurrencesOfString: @"title=\"Steps\"" withString: @"title=\"Steps\" expanded=\"yes\""], ds))
    { Expect("loads", NO); return; }
  gWrites = 0;
  Press(0, @"tr-fold-toggle");
  Turn();
  BOOL all = Shown(1);
  for (NSInteger at = 10; at < 190; at += 7)
    {
      [gList scrollToItemAtIndex: at position: TRVirtualScrollPositionTop];
      Turn();
      if (!Shown(at)) all = NO;
    }
  [gList scrollToItemAtIndex: 0 position: TRVirtualScrollPositionTop];
  Turn();
  NSUInteger set = 0;
  for (Entry *e in ds.entries) if (e.open) set++;
  Expect("every fold is open but the one that was shut, the only one written", all && !Shown(0) && Shown(1) && set == 1 && gWrites == 1);
}

static void Click(NSView *v)
{
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  for (int up = 0; up < 2; up++)
    [NSApp postEvent: [NSEvent mouseEventWithType: up ? NSLeftMouseUp : NSLeftMouseDown location: p modifierFlags: 0
                                        timestamp: 100 + up * 0.12 windowNumber: [gWin windowNumber] context: nil
                                      eventNumber: 0 clickCount: 1 pressure: up ? 0 : 1] atStart: NO];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                    inMode: NSDefaultRunLoopMode dequeue: YES]))
    [NSApp sendEvent: e];
}

/* Without keys the row being typed in follows its object, also in a long
   list, where not every object is asked for. */
static void Typing(void)
{
  printf("     typing in a row of a long list\n");
  Bound *ds = [Bound new];
  ds.entries = Entries(100000);
  if (!Show(@"<column><virtual id=\"v\" no-outlet=\"yes\" estimated-size=\"30\" style=\"flex: 1 1 0\"><template id=\"r\">"
            @"<row><field id=\"f\" bind-value=\"name\"/></row></template></virtual></column>", ds))
    { Expect("loads", NO); return; }
  [gList scrollToItemAtIndex: 60000 position: TRVirtualScrollPositionTop];
  Turn();
  NSView *row = Row(60002);
  [gWin makeFirstResponder: In(60002, @"f")];
  NSText *ed = [gWin fieldEditor: NO forObject: In(60002, @"f")];
  [ed selectAll: nil];
  [(NSTextView *)ed insertText: @"half typed"];
  for (int i = 0; i < 3; i++) [ds.entries insertObject: Make([NSString stringWithFormat: @"new%d", i]) atIndex: 60000];
  gAsked = 0;
  [gList reloadData];
  long asked = gAsked;
  Turn();
  Expect("three more above it: it's the same row, with what was typed",
         [gList indexOfItemView: row] == 60005 && [[gWin firstResponder] isKindOfClass: [NSText class]] && [[ed string] isEqualToString: @"half typed"]);
  printf("     %ld asked for\n", asked);
  Expect("...found from where it was", asked < 200);
  [ds.entries removeObjectsInRange: NSMakeRange(0, 60001)];
  [gList reloadData];
  Turn();
  Expect("a long way up, and found", [gList indexOfItemView: row] == 4 && [[ed string] isEqualToString: @"half typed"]);
  [ds.entries removeObjectAtIndex: 4];
  [gList reloadData];
  Turn();
  Expect("gone: nobody is typing", ![[gWin firstResponder] isKindOfClass: [NSText class]]);
}

static void Selecting(void)
{
  printf("     with selection=\n");
  Keyed *ds = [Keyed new];
  ds.entries = Entries(100);
  [(Entry *)ds.entries[1] setUsable: NO];
  [(Entry *)ds.entries[90] setUsable: NO];
  if (!Show(@"<column><virtual id=\"v\" no-outlet=\"yes\" selection=\"multiple\" estimated-size=\"24\" style=\"flex: 1 1 0\"><template id=\"r\">"
            @"<list-row title=\"One\" bind-enabled=\"usable\"><label id=\"name\" slot=\"detail\" bind=\"name\"/></list-row></template></virtual></column>", ds))
    { Expect("loads", NO); return; }
  Click(Row(0));
  Expect("a click selects a row", [[gList tr_selectedKeys] isEqual: @[ @"k0" ]]);
  Expect("...and Select All goes to its list", [NSApp sendAction: @selector(selectAll:) to: nil from: nil]);
  NSSet *keys = [NSSet setWithArray: [gList tr_selectedKeys] ?: @[]];
  printf("     %lu selected\n", (unsigned long)[keys count]);
  Expect("Select All passes over what bind-enabled= turns off, built or not",
         [keys count] == 98 && ![keys containsObject: @"k1"] && ![keys containsObject: @"k90"]);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];   /* or Select All has no key window to go to */
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 300, 500) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      Rows([Keyed new], "with keys");
      Rows([Bound new], "without keys");
      Without();
      Untouched();
      Typing();
      Selecting();
      [gWin close];
      printf("%s\n", gFail ? "VIRTUALOBJECTS FAIL" : "VIRTUALOBJECTS OK");
    }
  return gFail ? 1 : 0;
}
