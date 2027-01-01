/* <table> (headless; docs/design-table.md phases 2 and 3, the new
   AIManager app's list of projects): columns and widths, header
   alignment, sorting (click, reverse, sorts="app"), single selection by
   key across sorts, the keyboard, action= on double click and Return,
   items= binding, load errors; multiple selection (clicks with Ctrl and
   Shift, the keys, Space, Ctrl+A, KVO), column resize by the header's
   edge, and autosave=. Prints TABLE OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTableView.h"
#import "TRVirtualBox.h"
#import "TRIcon.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, copy) NSArray *projects;
@property (nonatomic) int opens, picks, sorts;
@property (nonatomic, copy) NSString *lastArg;
@end
@implementation Owner
- (void)openProject:(id)sender { self.opens++; self.lastArg = [sender tr_actionArgument]; }
- (void)picked:(id)sender { self.picks++; }
- (void)sorted:(id)sender { self.sorts++; }
@end

static NSString *const kSpec =
  @"<column style=\"width: 600px; height: 300px\">"
  @"<table id=\"t\" no-outlet=\"yes\" items=\"projects\" key=\"id\" sort=\"name\" action=\"openProject:\" selection-action=\"picked:\" sort-action=\"sorted:\">"
  @"  <table-column id=\"name\" title=\"Project\" width=\"flex\" min-width=\"120\" sort-key=\"name\">"
  @"    <template><row><label id=\"n\" bind=\"name\"/></row></template>"
  @"  </table-column>"
  @"  <table-column id=\"kind\" title=\"Kind\" width=\"110\" sort-key=\"kind\" bind=\"kind\"/>"
  @"  <table-column id=\"needs\" title=\"Needs you\" icon=\"flag\" width=\"90\" align=\"end\" sort-key=\"needs\" bind=\"needs\"/>"
  @"</table></column>";

static NSString *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  if (d == nil) return [err localizedDescription];
  TRBoxView *b = [TRLoader loadDocument: d owner: [Owner new] options: nil error: &err];
  return b ? nil : [err localizedDescription] ?: @"";
}

static NSArray *Names(TRTableView *t)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *d in t.arrangedItems) [a addObject: d[@"name"]];
  return a;
}

static NSEvent *Key(NSWindow *w, unichar k)
{
  NSString *ch = [NSString stringWithCharacters: &k length: 1];
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: ch
       charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
}

@interface Watcher : NSObject
@property (nonatomic) int changes;
@end
@implementation Watcher
- (void)observeValueForKeyPath:(NSString *)k ofObject:(id)o change:(NSDictionary *)c context:(void *)x { self.changes++; }
@end

static NSEvent *KeyM(NSWindow *w, unichar k, NSEventModifierFlags m)
{
  NSString *ch = [NSString stringWithCharacters: &k length: 1];
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: ch
       charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
}

/* Phase 3: multiple selection, column resize, autosave=. */
static void PhaseThree(void)
{
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRTable test-projects"];
  Owner *o = [Owner new];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 1; i <= 8; i++)
    [items addObject: @{@"id": [NSString stringWithFormat: @"i%d", i], @"name": [NSString stringWithFormat: @"Item %d", i],
                        @"kind": i % 2 ? @"app" : @"theme"}];
  o.projects = items;
  NSString *spec =
    @"<column style=\"width: 600px; height: 300px\">"
    @"<table id=\"t\" no-outlet=\"yes\" items=\"projects\" key=\"id\" sort=\"name\" selection=\"multiple\" autosave=\"test-projects\""
    @"       action=\"openProject:\" selection-action=\"picked:\" sort-action=\"sorted:\">"
    @"  <table-column id=\"name\" title=\"Project\" width=\"flex\" sort-key=\"name\" bind=\"name\"/>"
    @"  <table-column id=\"kind\" title=\"Kind\" width=\"110\" sort-key=\"kind\" bind=\"kind\"/>"
    @"  <table-column id=\"note\" title=\"Note\" width=\"flex\" min-width=\"60\" bind=\"kind\"/>"
    @"</table></column>";
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: spec name: @"t3.trellis" error: &err];
  TRLoadOptions *opts = [TRLoadOptions new];
  opts.dataContext = o;
  TRBoxView *root = [TRLoader loadDocument: d owner: o options: opts error: &err];
  if (root == nil) { Expect([[NSString stringWithFormat: @"multiple loads: %@", err] UTF8String], NO); return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 600, 300)];
  [root layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  TRTableView *t = (TRTableView *)[TRLoader viewWithIdentifier: @"t" inView: root];
  [t.bodyView updateVirtualContent];
  [t layoutTrellis];
  Watcher *kvo = [Watcher new];
  [t addObserver: kvo forKeyPath: @"selectedKeys" options: 0 context: NULL];

  Expect("selection=\"multiple\" loads", t.allowsMultipleSelection);
  [t clickRow: 1 count: 1 modifiers: 0];
  Expect("multiple: a click selects one row", [t.selectedKeys isEqual: (@[ @"i2" ])] && o.picks == 1);
  [t clickRow: 3 count: 1 modifiers: NSEventModifierFlagCommand];
  Expect("...Command+click adds a row", [t.selectedKeys isEqual: (@[ @"i2", @"i4" ])] && o.picks == 2);
#ifdef GNUSTEP
  [t clickRow: 1 count: 1 modifiers: NSEventModifierFlagControl];
  Expect("...Ctrl+click toggles one off (GNUstep: Ctrl or Command)", [t.selectedKeys isEqual: (@[ @"i4" ])]);
#else
  [t clickRow: 1 count: 1 modifiers: NSEventModifierFlagCommand];
  Expect("...Command+click toggles one off", [t.selectedKeys isEqual: (@[ @"i4" ])]);
#endif
  [t clickRow: 6 count: 1 modifiers: NSEventModifierFlagShift];
  Expect("...Shift+click selects the range from the last click (the Ctrl+click)",
         [t.selectedKeys isEqual: (@[ @"i2", @"i3", @"i4", @"i5", @"i6", @"i7" ])]);
  [t clickRow: 2 count: 1 modifiers: NSEventModifierFlagShift];
  Expect("...another Shift+click: the range from the same anchor", [t.selectedKeys isEqual: (@[ @"i2", @"i3" ])]);
  Expect("selectedKeys is KVO-observable", kvo.changes >= 5);

  [w makeFirstResponder: t];
  [t clickRow: 0 count: 1 modifiers: 0];
  [t keyDown: KeyM(w, NSDownArrowFunctionKey, NSEventModifierFlagShift)];
  [t keyDown: KeyM(w, NSDownArrowFunctionKey, NSEventModifierFlagShift)];
  Expect("Shift+Down extends the selection", [t.selectedKeys isEqual: (@[ @"i1", @"i2", @"i3" ])]);
  [t keyDown: KeyM(w, NSUpArrowFunctionKey, NSEventModifierFlagShift)];
  Expect("Shift+Up shrinks it back toward the anchor", [t.selectedKeys isEqual: (@[ @"i1", @"i2" ])]);
  [t keyDown: KeyM(w, NSDownArrowFunctionKey, NSEventModifierFlagCommand)];
  [t keyDown: KeyM(w, NSDownArrowFunctionKey, NSEventModifierFlagCommand)];
  Expect("Ctrl+Down moves the focus row without selecting", [t.focusedKey isEqual: @"i4"] && [t.selectedKeys isEqual: (@[ @"i1", @"i2" ])]);
  [t keyDown: KeyM(w, ' ', 0)];
  Expect("Space toggles the focus row", [t.selectedKeys isEqual: (@[ @"i1", @"i2", @"i4" ])]);
  [t keyDown: KeyM(w, ' ', 0)];
  Expect("...and back", [t.selectedKeys isEqual: (@[ @"i1", @"i2" ])]);
  [t keyDown: KeyM(w, 'a', NSEventModifierFlagCommand)];
  Expect("Ctrl+A selects all", [t.selectedKeys count] == 8);
  [t keyDown: KeyM(w, NSDownArrowFunctionKey, 0)];
  Expect("Down alone selects just the next row", [t.selectedKeys isEqual: (@[ @"i5" ])]);
  [t keyDown: KeyM(w, NSPageDownFunctionKey, 0)];
  Expect("Page Down moves by a screen", t.selectedRow > 5 && t.selectedRow != NSNotFound);
  [t keyDown: KeyM(w, NSHomeFunctionKey, NSEventModifierFlagShift)];
  Expect("Shift+Home selects to the first row", [t.selectedKeys count] > 5 && [t.selectedKeys[0] isEqual: @"i1"]);
  [t keyDown: KeyM(w, 0x1b, 0)];
  Expect("Escape clears it", [t.selectedKeys count] == 0);
  t.selectedKeys = @[ @"i8", @"i3", @"zz" ];
  Expect("selectedKeys can be set (in shown order; unknown keys dropped)", [t.selectedKeys isEqual: (@[ @"i3", @"i8" ])]);
  o.projects = [items subarrayWithRange: NSMakeRange(0, 5)];
  Expect("items= changes: selected items that went away aren't selected", [t.selectedKeys isEqual: (@[ @"i3" ])]);
  o.projects = items;
  [t clickRow: 0 count: 1 modifiers: 0];
  [t clickRow: 2 count: 1 modifiers: NSEventModifierFlagShift];
  int opens = o.opens;
  [t clickRow: 1 count: 2 modifiers: 0];
  Expect("a double click on a selected row opens it and keeps the selection", o.opens == opens + 1 && [t.selectedKeys count] == 3);
  [t removeObserver: kvo forKeyPath: @"selectedKeys"];

  /* Four items of each kind: equal ones stay in the app's order, both ways. */
  t.sortColumn = @"kind";
  t.sortAscending = YES;
  Expect("equal values keep the app's order",
         [[t.arrangedItems valueForKey: @"id"] isEqual: (@[ @"i1", @"i3", @"i5", @"i7", @"i2", @"i4", @"i6", @"i8" ])]);
  t.sortAscending = NO;
  Expect("...reversed too",
         [[t.arrangedItems valueForKey: @"id"] isEqual: (@[ @"i2", @"i4", @"i6", @"i8", @"i1", @"i3", @"i5", @"i7" ])]);
  t.sortColumn = @"name";
  t.sortAscending = YES;

  /* Column resize: the edge between two headers. */
  NSArray *hc = [t.headerView subviews];
  CGFloat kind0 = NSWidth([hc[1] frame]), name0 = NSWidth([hc[0] frame]);
  [t dragEdgeAfterColumn: @"name" by: 40];
  [t.bodyView updateVirtualContent];
  [t layoutTrellis];
  TRBoxView *row0 = (TRBoxView *)[t.bodyView viewForItemAtIndex: 0];
  printf("     name %.0f -> %.0f, kind %.0f -> %.0f\n", name0, NSWidth([hc[0] frame]), kind0, NSWidth([hc[1] frame]));
  Expect("dragging the edge after a flex column moves it with the pointer; the other flex column gives the room",
         fabs(NSWidth([hc[0] frame]) - (name0 + 40)) < 1 && fabs(NSWidth([hc[1] frame]) - kind0) < 1 && [t widthOfColumn: @"name"] > 0);
  Expect("...and the rows' cells follow the header's", fabs(NSWidth([[row0 subviews][1] frame]) - NSWidth([hc[1] frame])) < 1);
  [t dragEdgeAfterColumn: @"kind" by: 30];
  [t layoutTrellis];
  Expect("dragging the edge after a fixed column resizes that column", fabs([t widthOfColumn: @"kind"] - (kind0 + 30)) < 1);
  [t dragEdgeAfterColumn: @"kind" by: -500];
  Expect("...not below its minimum", [t widthOfColumn: @"kind"] >= 24);
  /* With the mouse: press on the edge between Kind and Note, drag 15
     points right, let go. */
  {
    [t layoutTrellis];
    NSArray *cells = [t.headerView subviews];
    CGFloat before = NSWidth([cells[1] frame]);
    NSPoint edge = NSMakePoint((NSMaxX([cells[1] frame]) + NSMinX([cells[2] frame])) / 2, NSMidY([cells[1] frame]));
    NSPoint at = [t.headerView convertPoint: edge toView: nil];
    /* Points to window units (device pixels at a scale factor). */
    CGFloat k = [t.headerView convertSize: NSMakeSize(1, 1) toView: nil].width;
    NSEvent *(^mouse)(NSEventType, CGFloat) = ^NSEvent *(NSEventType type, CGFloat dx) {
      return [NSEvent mouseEventWithType: type location: NSMakePoint(at.x + dx * k, at.y) modifierFlags: 0 timestamp: 0
                            windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
    };
    [NSApp postEvent: mouse(NSLeftMouseDragged, 8) atStart: NO];
    [NSApp postEvent: mouse(NSLeftMouseUp, 15) atStart: NO];
    [w sendEvent: mouse(NSLeftMouseDown, 0)];
    [t layoutTrellis];
    printf("     mouse drag: kind %.0f -> %.0f\n", before, NSWidth([cells[1] frame]));
    Expect("a mouse drag on the edge between two headers resizes the column", fabs(NSWidth([cells[1] frame]) - (before + 15)) < 1.5);
  }
  [t setWidth: 120 ofColumn: @"kind"];
  [t clickHeaderOfColumn: @"kind"];
  NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey: @"TRTable test-projects"];
  Expect("autosave= keeps the widths and the sort", [saved[@"widths"][@"kind"] doubleValue] == 120 && [saved[@"sort"] isEqual: @"kind"]);
  [w close];

  /* A new load with the same autosave= puts them back (over sort=). */
  TRBoxView *root2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: spec name: @"t3b.trellis" error: &err]
                                      owner: o options: opts error: &err];
  TRTableView *t2 = (TRTableView *)[TRLoader viewWithIdentifier: @"t" inView: root2];
  Expect("autosave= restores the widths and the sort", [t2 widthOfColumn: @"kind"] == 120 && [t2.sortColumn isEqual: @"kind"] && t2.sortAscending);
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRTable test-projects"];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      o.projects = @[ @{@"id": @"p1", @"name": @"Mail", @"kind": @"app", @"needs": @2},
                      @{@"id": @"p2", @"name": @"card table", @"kind": @"app", @"needs": @0},
                      @{@"id": @"p3", @"name": @"Trellis", @"kind": @"library", @"needs": @10},
                      @{@"id": @"p4", @"name": @"adwaita", @"kind": @"theme", @"needs": @1} ];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: kSpec name: @"t.trellis" error: &err];
      TRLoadOptions *opts = [TRLoadOptions new];
      opts.dataContext = o;
      TRBoxView *root = [TRLoader loadDocument: d owner: o options: opts error: &err];
      if (root == nil) { printf("load: %s\nTABLE FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 600, 300)];
      [root layoutTrellis];
      [w orderFront: nil];
      TRTableView *t = (TRTableView *)[TRLoader viewWithIdentifier: @"t" inView: root];
      Expect("<table> is a TRTableView with three columns", [t isKindOfClass: [TRTableView class]] && [t.columns count] == 3);
      /* As an app has it: only the page is laid out. */
      BOOL first = NO;
      {
        NSView *hv = [t.headerView subviews][0], *rv = [[[t.bodyView viewForItemAtIndex: 0] subviews] firstObject];
        NSRect a = [hv convertRect: [hv bounds] toView: t], b = [rv convertRect: [rv bounds] toView: t];
        first = rv != nil && fabs(NSMinX(a) - NSMinX(b)) < 0.5 && fabs(NSWidth(a) - NSWidth(b)) < 0.5;
      }
      Expect("the headings are over their columns from the first layout", first);
      [t.bodyView updateVirtualContent];
      [t layoutTrellis];

      Expect("items= bound; sort=\"name\": sorted by name, Finder order (case-insensitive)",
             [Names(t) isEqual: (@[ @"adwaita", @"card table", @"Mail", @"Trellis" ])]);

      /* Widths: fixed columns their points; the flex one the rest; the
         header's cells line up with the rows'. */
      TRBoxView *row0 = (TRBoxView *)[t.bodyView viewForItemAtIndex: 0];
      NSArray *rc = [row0 subviews], *hc = [t.headerView subviews];
      BOOL widths = [rc count] == 3 && fabs(NSWidth([rc[1] frame]) - 110) < 1 && fabs(NSWidth([rc[2] frame]) - 90) < 1
                    && NSWidth([rc[0] frame]) > 200;
      BOOL aligned = [hc count] == 3;
      for (NSUInteger i = 0; aligned && i < 3; i++)
        {
          NSRect a = TestRectIn(t, rc[i]), b = TestRectIn(t, hc[i]);
          if (fabs(NSMinX(a) - NSMinX(b)) > 1 || fabs(NSWidth(a) - NSWidth(b)) > 1) aligned = NO;
        }
      printf("     widths: %.0f %.0f %.0f\n", NSWidth([rc[0] frame]), NSWidth([rc[1] frame]), NSWidth([rc[2] frame]));
      Expect("widths: fixed columns take their points, the flex column the rest", widths);
      Expect("header cells line up with the row cells (scroller width allowed for)", aligned);
      NSTextField *n0 = (NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: row0];
      Expect("a template cell's bind= reads the row's item", [[n0 stringValue] isEqualToString: @"adwaita"]);

      /* Sorting by header clicks. */
      [t clickHeaderOfColumn: @"needs"];
      Expect("a header click sorts by its column (numbers in order), and sends sort-action=",
             [Names(t) isEqual: (@[ @"card table", @"adwaita", @"Mail", @"Trellis" ])] && o.sorts == 1
             && [t.sortColumn isEqualToString: @"needs"] && t.sortAscending);
      [t clickHeaderOfColumn: @"needs"];
      Expect("again: reversed", [Names(t) isEqual: (@[ @"Trellis", @"Mail", @"adwaita", @"card table" ])] && !t.sortAscending);

      /* Selection by key, across a sort. */
      [t clickRow: 1 count: 1];
      Expect("a click selects the row (by key) and sends selection-action=", [t.selectedKey isEqual: @"p1"] && o.picks == 1);
      [t clickHeaderOfColumn: @"name"];
      Expect("the selection follows its item through a sort", [t.selectedKey isEqual: @"p1"] && t.selectedRow == 2);
      [t clickRow: 2 count: 2];
      Expect("a double click sends action= with the row's key as tr_actionArgument", o.opens == 1 && [o.lastArg isEqualToString: @"p1"]);

      /* Keyboard. */
      [w makeFirstResponder: t];
      [t keyDown: Key(w, NSDownArrowFunctionKey)];
      Expect("Down selects the next row", [t.selectedKey isEqual: @"p3"]);
      [t keyDown: Key(w, NSHomeFunctionKey)];
      Expect("Home the first", [t.selectedKey isEqual: @"p4"]);
      [t keyDown: Key(w, NSCarriageReturnCharacter)];
      Expect("Return opens it", o.opens == 2 && [o.lastArg isEqualToString: @"p4"]);
      [t keyDown: Key(w, 0x1b)];
      Expect("Escape clears the selection", t.selectedKey == nil);

      /* The app's data changes: a removed item leaves the selection. */
      [t clickRow: 0 count: 1];
      o.projects = @[ o.projects[0], o.projects[1], o.projects[2] ];
      Expect("items= follows the model; a selected item that went away is no longer selected",
             [t.arrangedItems count] == 3 && t.selectedKey == nil);

      /* Names with numbers sort as Finder does: digits by value, case
         ignored (gnustep-base 1.31 has no -localizedStandardCompare:). */
      NSArray *kept = o.projects;
      o.projects = @[ @{@"id": @"r10", @"name": @"Run 10", @"kind": @"app", @"needs": @0},
                      @{@"id": @"r9", @"name": @"run 9", @"kind": @"app", @"needs": @0},
                      @{@"id": @"r2", @"name": @"Run 2", @"kind": @"app", @"needs": @0} ];
      Expect("names with numbers: digits by value, case ignored (Run 2, run 9, Run 10)",
             [t.sortColumn isEqualToString: @"name"] && t.sortAscending
             && [Names(t) isEqual: (@[ @"Run 2", @"run 9", @"Run 10" ])]);
      o.projects = kept;

      /* sorts="app": the arrow and the action, the order is the app's. */
      t.sortsInApp = YES;
      [t clickHeaderOfColumn: @"kind"];
      Expect("sorts=\"app\": a header click sends sort-action= and keeps the app's order",
             [Names(t) isEqual: (@[ @"Mail", @"card table", @"Trellis" ])] && [t.sortColumn isEqualToString: @"kind"] && o.sorts >= 4);

      TRBoxView *needsHead = (TRBoxView *)[t.headerView subviews][2];
      BOOL iconHead = NO, textHead = NO;
      for (NSView *sv in [needsHead subviews])
        {
          if ([sv isKindOfClass: [TRIconImageView class]] && [((TRIconImageView *)sv).iconName isEqualToString: @"flag"]
              && [needsHead.tr_toolTip isEqualToString: @"Needs you"]) iconHead = YES;
          if ([sv isKindOfClass: [NSTextField class]]) textHead = YES;
        }
      Expect("icon=\"flag\": the header shows the icon, the title as its tooltip, no text", iconHead && !textHead);
      /* The only flex column: dragging its edge, the fixed column beyond
         gives the room and the table still fills. */
      [t dragEdgeAfterColumn: @"name" by: 20];
      Expect("the only flex column's edge: the fixed column beyond gives the room",
             [t widthOfColumn: @"name"] == 0 && fabs([t widthOfColumn: @"kind"] - 90) < 1);
      [t setWidth: 110 ofColumn: @"kind"];
      Expect("...an unknown icon is an error", [LoadError(@"<column><table><table-column bind=\"a\" title=\"A\" icon=\"nope\"/></table></column>") rangeOfString: @"not an icon Trellis has"].location != NSNotFound);
      Expect("...and an icon needs a title", [LoadError(@"<column><table><table-column bind=\"a\" icon=\"flag\"/></table></column>") rangeOfString: @"give it a title="].location != NSNotFound);
      Expect("errors: another child", [LoadError(@"<column><table><label/></table></column>") rangeOfString: @"holds <table-column>s"].location != NSNotFound);
      Expect("...no columns", [LoadError(@"<column><table/></column>") rangeOfString: @"has no <table-column>s"].location != NSNotFound);
      Expect("...a column with no cell", [LoadError(@"<column><table><table-column id=\"a\"/></table></column>") rangeOfString: @"give it a <template>"].location != NSNotFound);
      Expect("...a bad width", [LoadError(@"<column><table><table-column bind=\"a\" width=\"wide\"/></table></column>") rangeOfString: @"points (110) or flex"].location != NSNotFound);
      Expect("...sort= naming no column", [LoadError(@"<column><table sort=\"x\"><table-column bind=\"a\"/></table></column>") rangeOfString: @"not one of its columns"].location != NSNotFound);
      Expect("...a bad selection=", [LoadError(@"<column><table selection=\"many\"><table-column bind=\"a\"/></table></column>") rangeOfString: @"none, single or multiple"].location != NSNotFound);
      [w close];
      PhaseThree();
    }
  printf("%s\n", gFail ? "TABLE FAIL" : "TABLE OK");
  return gFail ? 1 : 0;
}
