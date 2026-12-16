/* <table> (headless; docs/design-table.md phase 2, the new AIManager
   app's list of projects): columns and widths, header alignment, sorting
   (click, reverse, sorts="app"), single selection by key across sorts,
   the keyboard, action= on double click and Return, items= binding, and
   load errors. Prints TABLE OK. */
#import <AppKit/AppKit.h>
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
          NSRect a = [t convertRect: [rc[i] bounds] fromView: rc[i]], b = [t convertRect: [hc[i] bounds] fromView: hc[i]];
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
              && [[sv toolTip] isEqualToString: @"Needs you"]) iconHead = YES;
          if ([sv isKindOfClass: [NSTextField class]]) textHead = YES;
        }
      Expect("icon=\"flag\": the header shows the icon, the title as its tooltip, no text", iconHead && !textHead);
      Expect("...an unknown icon is an error", [LoadError(@"<column><table><table-column bind=\"a\" title=\"A\" icon=\"nope\"/></table></column>") rangeOfString: @"not an icon Trellis has"].location != NSNotFound);
      Expect("...and an icon needs a title", [LoadError(@"<column><table><table-column bind=\"a\" icon=\"flag\"/></table></column>") rangeOfString: @"give it a title="].location != NSNotFound);
      Expect("errors: another child", [LoadError(@"<column><table><label/></table></column>") rangeOfString: @"holds <table-column>s"].location != NSNotFound);
      Expect("...no columns", [LoadError(@"<column><table/></column>") rangeOfString: @"has no <table-column>s"].location != NSNotFound);
      Expect("...a column with no cell", [LoadError(@"<column><table><table-column id=\"a\"/></table></column>") rangeOfString: @"give it a <template>"].location != NSNotFound);
      Expect("...a bad width", [LoadError(@"<column><table><table-column bind=\"a\" width=\"wide\"/></table></column>") rangeOfString: @"points (110) or flex"].location != NSNotFound);
      Expect("...sort= naming no column", [LoadError(@"<column><table sort=\"x\"><table-column bind=\"a\"/></table></column>") rangeOfString: @"not one of its columns"].location != NSNotFound);
      Expect("...selection=\"multiple\" (not yet)", [LoadError(@"<column><table selection=\"multiple\"><table-column bind=\"a\"/></table></column>") rangeOfString: @"none or single"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "TABLE FAIL" : "TABLE OK");
  return gFail ? 1 : 0;
}
