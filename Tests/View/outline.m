/* <outline> (headless, 0.19): only the rows on screen are built, a closed
   item's children aren't gone through, opening keeps the scroll position,
   bind-expanded= both ways, the keyboard in both directions, children
   that come and go, a key met twice, load errors. Prints OUTLINE OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TROutlineView.h"
#import "TRTableView+Internal.h"
#import "TRVirtualBox.h"
#import "TRContextMenu.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A folder that counts how often its children are asked for. */
@interface Folder : NSObject
@property (nonatomic, copy) NSString *path, *name;
@property (nonatomic, copy) NSArray *children;
@property (nonatomic) int reads;
@property (nonatomic) BOOL hasMore;
@end
@implementation Folder
@synthesize children = _children;
- (NSArray *)children { _reads++; return _children; }
@end

static Folder *F(NSString *path, NSArray *children)
{
  Folder *f = [Folder new];
  f.path = path;
  f.name = [path lastPathComponent];
  f.children = children;
  f.hasMore = [children count] > 0;
  return f;
}

@interface Owner : NSObject
@property (nonatomic, copy) NSArray *folders;
@property (nonatomic, copy) id open;
@property (nonatomic) BOOL keepsA;      /* refuses to close "a" */
@property (nonatomic) int shows, picks, writes;
@property (nonatomic, copy) NSString *lastArg;
@end
@implementation Owner
- (void)setOpen:(id)open
{
  self.writes++;
  if (self.keepsA && ![open containsObject: @"a"]) open = [[NSSet setWithSet: open] setByAddingObject: @"a"];
  _open = [open copy];
}
- (void)show:(id)sender { self.shows++; self.lastArg = [sender tr_actionArgument]; }
- (void)picked:(id)sender { self.picks++; }
@end

static NSString *Spec(NSString *attrs, NSString *dir)
{
  return [NSString stringWithFormat:
    @"<column dir=\"%@\" style=\"width: 400px; height: 300px\">"
    @"<menu id=\"m\"><item action=\"show:\">Show</item></menu>"
    @"<outline menu=\"m\" id=\"t\" no-outlet=\"yes\" items=\"folders\" key=\"path\" bind-expanded=\"open\" action=\"show:\" selection-action=\"picked:\" %@>"
    @"<template id=\"row\"><row><label id=\"n\" bind=\"name\"/></row></template></outline></column>", dir, attrs];
}

static NSWindow *gWindow;
static TRBoxView *gRoot;
static TROutlineView *Load(Owner *o, NSString *spec)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: spec name: @"o.trellis" error: &err];
  TRLoadOptions *opts = [TRLoadOptions new];
  opts.dataContext = o;
  gRoot = d ? [TRLoader loadDocument: d owner: o options: opts error: &err] : nil;
  if (gRoot == nil) { printf("FAIL loads: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  gWindow = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                          backing: NSBackingStoreBuffered defer: NO];
  [gWindow setReleasedWhenClosed: NO];
  [gWindow setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWindow makeKeyAndOrderFront: nil];
  TROutlineView *t = (TROutlineView *)[TRLoader viewWithIdentifier: @"t" inView: gRoot];
  [t.bodyView updateVirtualContent];
  [gRoot layoutTrellis];
  return t;
}

static void Turn(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
  [gRoot layoutTrellis];
}

static void Press(TROutlineView *t, unichar k)
{
  NSString *ch = [NSString stringWithCharacters: &k length: 1];
  [t keyDown: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                           windowNumber: [gWindow windowNumber] context: nil characters: ch
            charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0]];
  [gRoot layoutTrellis];
}

static NSString *Rows(TROutlineView *t)
{
  NSMutableArray *a = [NSMutableArray array];
  for (Folder *f in t.arrangedItems) [a addObject: f.path];
  return [a componentsJoinedByString: @" "];
}

static NSTextField *LabelOf(TROutlineView *t, id key)
{
  NSInteger i = [[t.arrangedItems valueForKey: @"path"] indexOfObject: key];
  return (NSTextField *)[TRLoader viewWithIdentifier: @"n" inView: [t.bodyView viewForItemAtIndex: i]];
}

static CGFloat LabelX(TROutlineView *t, id key)
{
  NSTextField *l = LabelOf(t, key);
  return NSMinX([l convertRect: [l bounds] toView: t]);
}

static NSString *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  if (d == nil) return [err localizedDescription];
  return [TRLoader loadDocument: d owner: [Owner new] options: nil error: &err] ? nil : [err localizedDescription] ?: @"";
}

static NSArray *Tree(void)
{
  return @[ F(@"a", @[ F(@"a/1", @[ F(@"a/1/x", nil) ]), F(@"a/2", nil) ]), F(@"b", @[ F(@"b/1", nil) ]), F(@"c", nil) ];
}

static void Basics(void)
{
  Owner *o = [Owner new];
  o.folders = Tree();
  o.open = [NSSet setWithObjects: @"a", @"gone", nil];
  o.writes = 0;
  TROutlineView *t = Load(o, Spec(@"", @"ltr"));
  Expect("an open item's children follow it", [Rows(t) isEqual: @"a a/1 a/2 b c"]);
  Expect("...levels", [t levelOfKey: @"a"] == 0 && [t levelOfKey: @"a/1"] == 1 && [t levelOfKey: @"a/1/x"] == NSNotFound);
  Expect("...a level is indented", LabelX(t, @"a/1") - LabelX(t, @"a") == 16);
  Expect("...an item with no children lines up with one that has some", fabs(LabelX(t, @"c") - LabelX(t, @"b")) < 0.5);
  Expect("...the template's label shows the item", [[LabelOf(t, @"a/2") stringValue] isEqual: @"2"]);

  [t setKey: @"b" expanded: YES];
  Expect("opening writes the model, as the set it was", [o.open isEqual: ([NSSet setWithObjects: @"a", @"b", @"gone", nil])]);
  Expect("...once, and keeps the key no item has", o.writes == 1 && [Rows(t) isEqual: @"a a/1 a/2 b b/1 c"]);
  o.open = @[ @"b" ]; Turn();
  Expect("the model opens and closes rows, from an array too", [Rows(t) isEqual: @"a b b/1 c"]);
  [t setKey: @"a" expanded: YES];
  Expect("...and an array is written back as one", [o.open isEqual: (@[ @"b", @"a" ])]);
  o.open = [NSSet setWithObject: @"a"]; Turn();
  o.keepsA = YES;
  [t setKey: @"a" expanded: NO]; Turn();
  Expect("a setter that keeps a row open wins", [Rows(t) isEqual: @"a a/1 a/2 b c"] && [t isKeyExpanded: @"a"]);
  o.keepsA = NO;
  o.open = nil; Turn();
  Expect("nil closes them all", [Rows(t) isEqual: @"a b c"]);
  [t setKey: @"a" expanded: YES];
  Expect("...and is written as an array", [o.open isEqual: @[ @"a" ]]);

  /* The pointer: the chevron opens, the rest of the row selects. */
  NSView *row = [t.bodyView viewForItemAtIndex: 1];
  NSView *cell = [[row subviews] firstObject], *chevron = [[cell subviews] firstObject];
  NSPoint at = [chevron convertPoint: NSMakePoint(NSMidX([chevron bounds]), NSMidY([chevron bounds])) toView: nil];
  NSView *hit = [[gWindow contentView] hitTest: [[[gWindow contentView] superview] convertPoint: at fromView: nil]];
  Expect("the chevron takes its own click", hit == chevron);
  [hit mouseDown: [NSEvent mouseEventWithType: NSLeftMouseDown location: at modifierFlags: 0 timestamp: 0
                                 windowNumber: [gWindow windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
  [gRoot layoutTrellis];
  Expect("...which opens the row and selects nothing", [t isKeyExpanded: @"a/1"] && t.selectedKey == nil);
  [t clickRow: 1 count: 1];
  Expect("a click on the row selects it", [t.selectedKey isEqual: @"a/1"] && [t isKeyExpanded: @"a/1"]);
  t.selectedKey = nil;
  NSMenu *menu = [TRContextMenu menuForView: LabelOf(t, @"a/2")];
  Expect("menu= on it gets the row's key", [[[menu itemAtIndex: 0] title] isEqual: @"Show"]
         && [NSApp sendAction: [[menu itemAtIndex: 0] action] to: [[menu itemAtIndex: 0] target] from: [menu itemAtIndex: 0]]
         && [o.lastArg isEqual: @"a/2"]);
  o.shows = 0;
  Expect("accessibility calls it an outline", [t.bodyView.tr_accessibilityRole isEqual: @"outline"]);
#ifndef GNUSTEP
  Expect("...its rows have a level, and say whether they're open",
         [row accessibilityDisclosureLevel] == 1 && [row isAccessibilityDisclosed]);
#endif

  /* The keyboard. */
  [gWindow makeFirstResponder: t];
  o.open = [NSSet set]; Turn();
  Press(t, NSHomeFunctionKey);
  Press(t, NSRightArrowFunctionKey);
  Expect("Right opens the row", [t.selectedKey isEqual: @"a"] && [t isKeyExpanded: @"a"]);
  Press(t, NSRightArrowFunctionKey);
  Expect("...then goes to its first child", [t.selectedKey isEqual: @"a/1"]);
  Press(t, NSRightArrowFunctionKey); Press(t, NSRightArrowFunctionKey); Press(t, NSRightArrowFunctionKey);
  Expect("...and stays on an item with none", [t.selectedKey isEqual: @"a/1/x"]);
  int picks = o.picks;
  [t setKey: @"a" expanded: NO];
  Expect("closing an item over the selection selects it, and says so", [t.selectedKey isEqual: @"a"] && o.picks == picks + 1);
  [t setKey: @"a" expanded: YES];
  t.selectedKey = @"a/2";
  Press(t, NSLeftArrowFunctionKey);
  Expect("Left goes to the parent", [t.selectedKey isEqual: @"a"]);
  Press(t, NSLeftArrowFunctionKey);
  Expect("...then closes it", ![t isKeyExpanded: @"a"] && [t.selectedKey isEqual: @"a"]);
  Press(t, NSDownArrowFunctionKey);
  Press(t, NSCarriageReturnCharacter);
  Expect("Down, then Return sends action= with the key", [t.selectedKey isEqual: @"b"] && o.shows == 1 && [o.lastArg isEqual: @"b"]);

  /* The model closing over the selection doesn't send selection-action=. */
  o.open = [NSSet setWithObject: @"b"]; Turn();
  t.selectedKey = @"b/1";
  picks = o.picks;
  o.open = [NSSet set]; Turn();
  Expect("the model closing over the selection moves it, unsent", [t.selectedKey isEqual: @"b"] && o.picks == picks);

  /* Children that come and go. */
  Folder *a = o.folders[0];
  o.open = [NSSet setWithObject: @"a"]; Turn();
  NSView *kept = [t.bodyView viewForItemAtIndex: 1];
  a.children = [a.children arrayByAddingObject: F(@"a/3", nil)]; Turn();
  Expect("a child added to an open item shows", [Rows(t) isEqual: @"a a/1 a/2 a/3 b c"]);
  Expect("...the other rows keep their views", kept != nil && [t.bodyView viewForItemAtIndex: 1] == kept);
  t.selectedKey = @"a/3";
  a.children = @[ F(@"a/2", nil) ]; Turn();
  Expect("...and removed ones go, selected or not", [Rows(t) isEqual: @"a a/2 b c"] && t.selectedKey == nil);
  /* New children and another item opened before the turn ends: the rows'
     layouts ran the reload that waits for its end, inside this one. */
  NSException *raised = nil;
  a.children = @[ F(@"a/4", nil), F(@"a/5", nil) ];
  @try { [t setKey: @"b" expanded: ![t isKeyExpanded: @"b"]]; [t setKey: @"b" expanded: ![t isKeyExpanded: @"b"]]; }
  @catch (NSException *x) { raised = x; printf("     %s\n", [[x reason] UTF8String]); }
  Expect("children changed and another item opened in one turn", raised == nil && [Rows(t) rangeOfString: @"a/4 a/5"].location != NSNotFound);
  Turn();
  Expect("...and once it's over", [Rows(t) rangeOfString: @"a/4 a/5"].location != NSNotFound && [Rows(t) rangeOfString: @"a/2"].location == NSNotFound);

  a.children = @[]; Turn();
  Expect("...to the last", [Rows(t) isEqual: @"a b c"]);

  /* The same key twice, and a folder inside itself. */
  Folder *loop = F(@"loop", nil);
  loop.children = @[ loop, F(@"in", nil), F(@"in", nil) ];
  o.open = [NSSet setWithObject: @"loop"];
  o.folders = @[ loop, F(@"end", nil) ]; Turn();
  Expect("a cycle ends, and a key met twice is shown once", [Rows(t) isEqual: @"loop in end"]);
  loop.children = nil;
  [gWindow close];
}

static void RightToLeft(void)
{
  Owner *o = [Owner new];
  o.folders = Tree();
  TROutlineView *t = Load(o, Spec(@"", @"rtl"));
  [gWindow makeFirstResponder: t];
  Press(t, NSHomeFunctionKey);
  Press(t, NSLeftArrowFunctionKey);
  Expect("right-to-left: Left opens", [t isKeyExpanded: @"a"]);
  Press(t, NSLeftArrowFunctionKey);
  Expect("...then goes to the first child", [t.selectedKey isEqual: @"a/1"]);
  NSTextField *in = LabelOf(t, @"a/1"), *out = LabelOf(t, @"a");
  Expect("...which is indented from the right",
         NSMaxX([[in superview] convertRect: [[in superview] bounds] toView: t])
         == NSMaxX([[out superview] convertRect: [[out superview] bounds] toView: t]) - 16);
  Press(t, NSRightArrowFunctionKey); Press(t, NSRightArrowFunctionKey);
  Expect("...and Right goes back and closes", [t.selectedKey isEqual: @"a"] && ![t isKeyExpanded: @"a"]);
  [gWindow close];
}

static void Big(void)
{
  Owner *o = [Owner new];
  NSMutableArray *all = [NSMutableArray array];
  for (int i = 0; i < 10000; i++)
    {
      NSMutableArray *in = [NSMutableArray array];
      if (i == 50) for (int j = 0; j < 1000; j++) [in addObject: F([NSString stringWithFormat: @"%d/%d", i, j], nil)];
      else [in addObject: F([NSString stringWithFormat: @"%d/0", i], nil)];
      [all addObject: F([NSString stringWithFormat: @"%d", i], in)];
    }
  o.folders = all;
  o.open = [NSSet set];
  NSDate *t0 = [NSDate date];
  TROutlineView *t = Load(o, Spec(@"expandable=\"hasMore\"", @"ltr"));
  printf("     10,000 items load in %.0f ms\n", -[t0 timeIntervalSinceNow] * 1000);
  Expect("10,000 items: only the rows near the screen are built", [[t.bodyView realizedIndexes] count] < 60);
  int reads = 0;
  for (Folder *f in all) reads += f.reads;
  Expect("...and with expandable= no closed item's children are read", reads == 0);

  [t.bodyView scrollToItemAtIndex: 50 position: TRVirtualScrollPositionTop];
  [t.bodyView updateVirtualContent]; [gRoot layoutTrellis];
  CGFloat y = [[t.bodyView contentView] bounds].origin.y;
  t0 = [NSDate date];
  [t setKey: @"50" expanded: YES];
  [gRoot layoutTrellis]; [gWindow display];
  printf("     opening 1,000 children among 10,000 rows: %.0f ms\n", -[t0 timeIntervalSinceNow] * 1000);
  Expect("...opening keeps the scroll position", [t.arrangedItems count] == 11000 && y > 100
         && fabs([[t.bodyView contentView] bounds].origin.y - y) < 1);
  Expect("...and builds only what shows", [[t.bodyView realizedIndexes] count] < 60);
  reads = 0;
  for (Folder *f in all) if (f != all[50]) reads += f.reads;
  Expect("...and reads no other item's children", reads == 0);
  t0 = [NSDate date];
  [t setKey: @"50" expanded: NO];
  [gRoot layoutTrellis]; [gWindow display];
  printf("     closing them: %.0f ms\n", -[t0 timeIntervalSinceNow] * 1000);
  t0 = [NSDate date];
  Press(t, NSEndFunctionKey);
  for (int i = 0; i < 20; i++) Press(t, NSUpArrowFunctionKey);
  printf("     a key press near the end: %.1f ms\n", -[t0 timeIntervalSinceNow] * 1000 / 21);
  [gWindow close];
}

static void Errors(void)
{
  NSString *row = @"<template id=\"r\"><label bind=\"name\"/></template>";
  NSString *(^with)(NSString *, NSString *) = ^(NSString *attrs, NSString *in) {
    return LoadError([NSString stringWithFormat: @"<column><outline items=\"folders\" %@>%@</outline></column>", attrs, in]);
  };
  Expect("a whole <outline> loads", with(@"key=\"path\"", row) == nil);
  Expect("no key= is an error that names it", [with(@"", row) rangeOfString: @"key="].length > 0);
  Expect("...no template", [with(@"key=\"path\"", @"") rangeOfString: @"<template>"].length > 0);
  Expect("...two templates", [with(@"key=\"path\"", [row stringByAppendingString: row]) rangeOfString: @"one <template>"].length > 0);
  Expect("...selection=\"some\"", [with(@"key=\"path\" selection=\"some\"", row) rangeOfString: @"<outline selection="].length > 0);
  Expect("...bind-expanded=\"!open\"", [with(@"key=\"path\" bind-expanded=\"!open\"", row) rangeOfString: @"bind-expanded="].length > 0);
  Expect("...an action the owner lacks", [with(@"key=\"path\" action=\"nope:\"", row) rangeOfString: @"nope:"].length > 0);
}

/* A pack's indent and disclosure. */
static void Packed(void)
{
  NSError *err = nil;
  TRRolePack *p = [TRRolePack packWithComponentsString:
    @"<components roles-version=\"1\"><kind element=\"outline\" name=\"default\">-tr-indent: 30</kind>"
    @"<kind element=\"outline\" name=\"disclosure\">width: 24px</kind></components>" name: @"outline pack" error: &err];
  if (p == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
  [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
  Owner *o = [Owner new];
  o.folders = Tree();
  o.open = [NSSet setWithObject: @"a"];
  TROutlineView *t = Load(o, Spec(@"", @"ltr"));
  Expect("a pack sets the indent", fabs(LabelX(t, @"a/1") - LabelX(t, @"a") - 30) < 0.5);
  NSView *cell = [[[t.bodyView viewForItemAtIndex: 0] subviews] firstObject];
  Expect("...and the chevron's box", NSWidth([[[cell subviews] firstObject] frame]) == 24);
  [gWindow close];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
}

/* <table-column>s: a header, the indent and the chevron in the first
   column only, the others in line at every level. */
static NSString *ColumnSpec(NSString *attrs)
{
  return [NSString stringWithFormat:
    @"<column style=\"width: 400px; height: 300px\">"
    @"<outline id=\"t\" no-outlet=\"yes\" items=\"folders\" key=\"path\" bind-expanded=\"open\" action=\"show:\" %@>"
    @"<table-column id=\"name\" title=\"Name\"><template><label id=\"n\" bind=\"name\"/></template></table-column>"
    @"<table-column id=\"path\" title=\"Path\" width=\"90\" align=\"end\" bind=\"path\"/>"
    @"</outline></column>", attrs];
}

static NSRect CellRect(TROutlineView *t, NSInteger row, NSUInteger col)
{
  NSView *c = [[t.bodyView viewForItemAtIndex: row] subviews][col];
  return [c convertRect: [c bounds] toView: t];
}

static void Columns(void)
{
  Owner *o = [Owner new];
  o.folders = Tree();
  TROutlineView *t = Load(o, ColumnSpec(@"autosave=\"calls\""));
  Expect("columns: a header with both", ![t.headerView isHidden] && NSHeight([t.headerView frame]) > 0 && [[t.headerView subviews] count] == 2);
  Expect("...closed at first", [Rows(t) isEqual: @"a b c"]);
  o.open = [NSSet setWithObjects: @"a", @"a/1", nil]; Turn();
  Expect("...opened", [Rows(t) isEqual: @"a a/1 a/1/x a/2 b c"]);
  Expect("the first column is indented a level at a time",
         fabs(LabelX(t, @"a/1") - LabelX(t, @"a") - 16) < 0.5 && fabs(LabelX(t, @"a/1/x") - LabelX(t, @"a") - 32) < 0.5);
  BOOL line = YES;
  NSView *h = [t.headerView subviews][1];
  NSRect hr = [h convertRect: [h bounds] toView: t];
  for (NSInteger i = 0; i < 6; i++)
    line = line && fabs(NSMinX(CellRect(t, i, 1)) - NSMinX(hr)) < 0.5 && fabs(NSWidth(CellRect(t, i, 1)) - 90) < 0.5;
  Expect("...the second is under its heading at every level", line);
  NSTextField *second = (NSTextField *)((TRTableRowView *)[t.bodyView viewForItemAtIndex: 2])->cells[1];
  Expect("...with its bind= as text", [[second stringValue] isEqual: @"a/1/x"]);
  Expect("...and nothing to open in it", [[[[t.bodyView viewForItemAtIndex: 0] subviews][1] subviews] count] == 1);
  [t setWidth: 120 ofColumn: @"path"]; Turn();
  Expect("a column's new width is every row's", fabs(NSWidth(CellRect(t, 0, 1)) - 120) < 0.5 && fabs(NSWidth(CellRect(t, 2, 1)) - 120) < 0.5);
  Expect("...the indent stays", fabs(LabelX(t, @"a/1/x") - LabelX(t, @"a") - 32) < 0.5);
  t.selectedKey = @"a/1";
  Press(t, NSLeftArrowFunctionKey);
  Expect("the keyboard closes a row", [Rows(t) isEqual: @"a a/1 a/2 b c"] && ![o.open containsObject: @"a/1"]);
  Press(t, NSRightArrowFunctionKey);
  Expect("...and opens it", [Rows(t) isEqual: @"a a/1 a/1/x a/2 b c"]);
  [gWindow close];
  t = Load(o, ColumnSpec(@"autosave=\"calls\""));
  Expect("autosave= keeps the width", [t widthOfColumn: @"path"] == 120);
  [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRTable calls"];
  [gWindow close];

  NSString *(^bad)(NSString *) = ^(NSString *in) {
    return LoadError([NSString stringWithFormat: @"<column><outline items=\"folders\" key=\"path\">%@</outline></column>", in]);
  };
  NSString *col = @"<table-column title=\"A\" bind=\"name\"/>";
  Expect("a column beside a <template> is an error",
         [bad([col stringByAppendingString: @"<template><label bind=\"name\"/></template>"]) rangeOfString: @"not both"].location != NSNotFound);
  Expect("...and a column with nothing to show", [bad(@"<table-column id=\"x\" title=\"A\"/>") rangeOfString: @"give it a <template>"].location != NSNotFound);
}

/* A header click sorts the items under each parent among themselves. */
static NSString *SortSpec(NSString *attrs)
{
  return [NSString stringWithFormat:
    @"<column style=\"width: 400px; height: 300px\">"
    @"<outline id=\"t\" no-outlet=\"yes\" items=\"folders\" key=\"path\" bind-expanded=\"open\" selection-action=\"picked:\" %@>"
    @"<table-column id=\"name\" title=\"Name\" sort-key=\"name\" bind=\"name\"/>"
    @"<table-column id=\"size\" title=\"Size\" width=\"90\" sort-key=\"path\" sort-first=\"descending\" bind=\"path\"/>"
    @"</outline></column>", attrs];
}

static void Sorting(void)
{
  Owner *o = [Owner new];
  o.folders = @[ F(@"b", @[ F(@"b/2", nil), F(@"b/10", @[ F(@"b/10/z", nil), F(@"b/10/y", nil) ]) ]), F(@"a", nil), F(@"c", @[ F(@"c/1", nil) ]) ];
  o.open = [NSSet setWithObjects: @"b", @"b/10", nil];
  TROutlineView *t = Load(o, SortSpec(@""));
  Expect("no sort=: the app's order", [Rows(t) isEqual: @"b b/2 b/10 b/10/z b/10/y a c"]);
  t.selectedKey = @"b/2";
  [t clickHeaderOfColumn: @"name"]; Turn();
  Expect("a header sorts each item's children, which stay under it", [Rows(t) isEqual: @"a b b/2 b/10 b/10/y b/10/z c"]);
  Expect("...their levels too", [t levelOfKey: @"b/10/y"] == 2 && [t levelOfKey: @"c"] == 0);
  Expect("...the selection stays with its item", [t.selectedKey isEqual: @"b/2"] && t.selectedRow == 2);
  [t clickHeaderOfColumn: @"name"]; Turn();
  Expect("...again, reversed", [Rows(t) isEqual: @"c b b/10 b/10/z b/10/y b/2 a"]);
  [t clickHeaderOfColumn: @"size"]; Turn();
  Expect("sort-first=\"descending\" begins with the largest", !t.sortAscending && [Rows(t) isEqual: @"c b b/10 b/10/z b/10/y b/2 a"]);
  [t clickHeaderOfColumn: @"size"]; Turn();
  Expect("...then the smallest", t.sortAscending && [Rows(t) isEqual: @"a b b/2 b/10 b/10/y b/10/z c"]);
  [t setKey: @"c" expanded: YES]; Turn();
  [(Folder *)o.folders[2] setChildren: @[ F(@"c/3", nil), F(@"c/1", nil) ]]; Turn();
  Expect("new children are sorted in", [Rows(t) isEqual: @"a b b/2 b/10 b/10/y b/10/z c c/1 c/3"]);
  [gWindow close];

  t = Load(o, SortSpec(@"sort=\"size\""));
  Expect("sort= goes by sort-first=", !t.sortAscending);
  [gWindow close];
  t = Load(o, SortSpec(@"sort=\"size\" sort-direction=\"ascending\""));
  Expect("...unless sort-direction= is there", t.sortAscending);
  [gWindow close];
  t = Load(o, SortSpec(@"sort=\"name\" sorts=\"app\""));
  Expect("sorts=\"app\": the app's order", [Rows(t) hasPrefix: @"b b/2 b/10 b/10/z"]);
  [gWindow close];

  /* The selected item goes away. */
  for (NSString *how in @[ @"", @"selection-fallback=\"parent\"" ])
    {
      o = [Owner new];
      o.folders = Tree();
      o.open = [NSSet setWithObjects: @"a", @"a/1", nil];
      t = Load(o, SortSpec(how));
      t.selectedKey = @"a/1/x";
      [(Folder *)o.folders[0] setChildren: @[ F(@"a/2", nil) ]]; Turn();
      if ([how length] == 0) Expect("the selected item gone: nothing is selected", t.selectedKey == nil);
      else Expect("...or with selection-fallback= the nearest around it, unsent", [t.selectedKey isEqual: @"a"] && o.picks == 0);
      [gWindow close];
    }
  Expect("sort-key= with reorder-action= is an error",
         [LoadError(SortSpec(@"reorder-action=\"show:\"")) rangeOfString: @"not both"].location != NSNotFound);
  Expect("...and a sort= no column has", [LoadError(SortSpec(@"sort=\"x\"")) rangeOfString: @"<outline sort"].location != NSNotFound);
  Expect("...and another selection-fallback=", [LoadError(SortSpec(@"selection-fallback=\"next\"")) rangeOfString: @"parent"].location != NSNotFound);
}

/* It goes when its window does, with rows open and children watched. */
static void Freed(void)
{
  Owner *o = [Owner new];
  o.folders = Tree();
  o.open = [NSSet setWithObject: @"a"];
  __weak TROutlineView *weak = nil;
  @autoreleasepool
    {
      TROutlineView *t = Load(o, Spec(@"", @"ltr"));
      weak = t;
      [gWindow setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      [gWindow close];
      gWindow = nil; gRoot = nil; t = nil;
    }
  @autoreleasepool { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]]; }
  Expect("it's freed with its window", weak == nil);
  [(Folder *)o.folders[0] setChildren: @[]];
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Basics();
      RightToLeft();
      Big();
      Errors();
      Packed();
      Columns();
      Sorting();
      Freed();
      printf(gFail ? "OUTLINE FAIL (%d)\n" : "OUTLINE OK\n", gFail);
    }
  return gFail != 0;
}
