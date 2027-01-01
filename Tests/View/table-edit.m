/* A <table>'s edit-on="double-click" and a column's open-action= (0.23,
   headless), with the mouse's and the keyboard's own events. First a table
   with neither, which does what it did before them. Prints TABLEEDIT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TREditableLabel.h"
#import "TRVirtualBox.h"
#import "TRTableView.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Mark : NSObject
@property (nonatomic, copy) NSString *key, *name, *address;
@end
@implementation Mark
@end

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, strong) NSMutableArray *log;
@property (nonatomic) BOOL columns;     /* log clickedColumn */
@end
@implementation Model
- (void)say:(NSString *)what by:(TRTableView *)t
{
  [_log addObject: _columns ? [NSString stringWithFormat: @"%@ %@ in %@", what, t.clickedKey, t.clickedColumn ?: @"none"]
                            : [NSString stringWithFormat: @"%@ %@", what, t.clickedKey]];
}
- (void)open:(TRTableView *)t { [self say: @"open" by: t]; }
- (void)visit:(TRTableView *)t { [self say: @"visit" by: t]; }
- (void)picked:(TRTableView *)t { [_log addObject: [@"picked " stringByAppendingString: [t.selectedKeys componentsJoinedByString: @"+"]]]; }
- (void)moved:(id)d { (void)d; [_log addObject: @"moved"]; }
- (void)renamed:(NSTextField *)l { [_log addObject: [@"renamed " stringByAppendingString: [l stringValue]]]; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static TRTableView *gTable;
static Model *gM;
static NSError *gError;

static BOOL Load(NSString *table, NSString *name, NSString *address, int rows)
{
  gM = [Model new];
  gM.log = [NSMutableArray array];
  NSMutableArray *a = [NSMutableArray array];
  for (int i = 0; i < rows; i++)
    {
      Mark *m = [Mark new];
      m.key = [NSString stringWithFormat: @"k%d", i];
      m.name = [NSString stringWithFormat: @"name %d", i];
      m.address = [NSString stringWithFormat: @"site %d", i];
      [a addObject: m];
    }
  gM.rows = a;
  [NSApp setDelegate: (id)gM];   /* the end of the responder chain, where rows send */
  NSString *src = [NSString stringWithFormat:
    @"<column><table id=\"t\" no-outlet=\"yes\" items=\"rows\" key=\"key\" action=\"open:\" %@ style=\"height: 200px\">"
    @"<table-column id=\"name\" title=\"Name\" width=\"200\" %@><template><row><label bind=\"name\" editable=\"%@\" action=\"renamed:\"/></row></template></table-column>"
    @"<table-column id=\"address\" title=\"Address\" width=\"flex\" bind=\"address\" %@/></table></column>",
    table, name, [name length] ? @"in-place" : @"no", address];
  if ([name length] == 0) src = [src stringByReplacingOccurrencesOfString: @" action=\"renamed:\"" withString: @""];
  gError = nil;
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gM;
  gRoot = d ? [TRLoader loadDocument: d owner: gM options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWin makeKeyAndOrderFront: nil];
  gTable = (TRTableView *)[TRLoader viewWithIdentifier: @"t" inView: gRoot];
  return YES;
}

static void Pump(void)
{
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02] inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) break;
      [NSApp sendEvent: e];
    }
  [gRoot layoutTrellis];
}
static void Mouse(NSEventType t, NSPoint p, int count, NSEventModifierFlags m)
{
  static NSTimeInterval clock = 1000;
  [NSApp postEvent: [NSEvent mouseEventWithType: t location: p modifierFlags: m timestamp: clock += 0.06 windowNumber: [gWin windowNumber]
                                        context: nil eventNumber: 0 clickCount: count pressure: 1] atStart: NO];
}
/* A point in a row's column, at a part of its width. */
static NSPoint In(NSInteger row, NSUInteger column, CGFloat part)
{
  NSView *cell = [[gTable.bodyView viewForItemAtIndex: row] subviews][column];
  NSRect r = [cell convertRect: [cell bounds] toView: nil];
  return NSMakePoint(floor(NSMinX(r) + NSWidth(r) * part), floor(NSMidY(r)));
}
static void Click(NSPoint p, int times, NSEventModifierFlags m)
{
  for (int i = 1; i <= times; i++) { Mouse(NSEventTypeLeftMouseDown, p, i, m); Mouse(NSEventTypeLeftMouseUp, p, i, m); }
  Pump();
}
static void Press(NSString *c, NSEventModifierFlags m)
{
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                                windowNumber: [gWin windowNumber] context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
  [gRoot layoutTrellis];
}
static NSString *Key(unichar c) { return [NSString stringWithCharacters: &c length: 1]; }
static BOOL Said(NSString *want)
{
  NSString *s = [gM.log componentsJoinedByString: @", "];
  [gM.log removeAllObjects];
  if (![s isEqual: want]) printf("     said [%s], not [%s]\n", [s UTF8String], [want UTF8String]);
  return [s isEqual: want];
}
static TREditableLabel *Label(NSInteger row)
{
  NSMutableArray *q = [NSMutableArray arrayWithObject: [gTable.bodyView viewForItemAtIndex: row] ?: [NSView new]];
  while ([q count])
    {
      NSView *v = q[0];
      [q removeObjectAtIndex: 0];
      if ([v isKindOfClass: [TREditableLabel class]]) return (TREditableLabel *)v;
      [q addObjectsFromArray: [v subviews]];
    }
  return nil;
}

/* What a table with neither did before 0.23's columns. */
static void Plain(void)
{
  Expect(@"a plain table loads", Load(@"selection=\"multiple\" selection-action=\"picked:\"", @"", @"", 6));
  Click(In(1, 0, 0.1), 1, 0);
  Expect(@"plain: a click selects", Said(@"picked k1"));
  Click(In(2, 0, 0.1), 2, 0);
  Expect(@"plain: a double click opens, in the first column", Said(@"picked k2, open k2"));
  Click(In(3, 1, 0.5), 2, 0);
  Expect(@"plain: ...and in the second", Said(@"picked k3, open k3"));
  Click(In(4, 1, 0.9), 3, 0);
  Expect(@"plain: a third click opens again", Said(@"picked k4, open k4, open k4"));
  Click(In(1, 0, 0.1), 1, NSEventModifierFlagControl);
  Click(In(3, 0, 0.1), 1, NSEventModifierFlagShift);
  Click(In(2, 0, 0.1), 2, 0);
  Expect(@"plain: Ctrl, Shift, and a double click", Said(@"picked k1+k4, picked k1+k2+k3, picked k2, open k2"));
  Press(@"\r", 0);
  Press(Key(NSDownArrowFunctionKey), 0);
  Press(Key(NSF2FunctionKey), 0);
  Press(@" ", 0);
  Press(@"\e", 0);
  Press(@" ", 0);
  Press(@"\e", 0);
  Expect(@"plain: Return, Down, F2, Space and Escape", Said(@"open k2, picked k3, picked , picked k3, picked "));
}

static void Editing(void)
{
  Expect(@"a table with both loads", Load(@"", @"edit-on=\"double-click\"", @"open-action=\"visit:\"", 60));
  gM.columns = YES;
  TREditableLabel *l = Label(1);
  Click(In(1, 0, 0.1), 1, 0);
  Expect(@"a click on the name selects, and edits nothing", ![l isEditingInPlace] && [gTable.selectedKey isEqual: @"k1"] && [gWin firstResponder] == gTable && Said(@""));
  Click(In(1, 0, 0.1), 2, 0);
  Expect(@"a double click edits it, and doesn't open", [l isEditingInPlace] && [l currentEditor] != nil && Said(@""));
  Press(@"N", 0); Press(@"\r", 0);
  Expect(@"...Return saves, and the table has the keyboard", ![l isEditingInPlace] && [gWin firstResponder] == gTable && Said(@"renamed N"));
  Press(Key(NSDownArrowFunctionKey), 0);
  Expect(@"...so Down goes on from there", [gTable.selectedKey isEqual: @"k2"]);
  l = Label(2);
  Click(In(2, 0, 0.9), 2, 0);
  Expect(@"beside the text in its cell too", [l isEditingInPlace]);
  Press(@"N", 0); Press(@"\e", 0);
  Expect(@"...Escape puts the name back", ![l isEditingInPlace] && [[l stringValue] isEqual: @"name 2"] && [gWin firstResponder] == gTable && Said(@""));
  Click(In(2, 0, 0.1), 3, 0);
  Expect(@"a third click is the editor's", [l isEditingInPlace] && Said(@""));
  Press(@"M", 0); Press(@"\t", 0);
  Expect(@"Tab saves, and the table has the keyboard", ![l isEditingInPlace] && [gWin firstResponder] == gTable && Said(@"renamed M"));
  Click(In(2, 0, 0.1), 2, 0);
  Press(@"P", 0);
  Click(In(4, 1, 0.5), 1, 0);
  Expect(@"a click on another row saves, and selects it", ![l isEditingInPlace] && [gTable.selectedKey isEqual: @"k4"] && Said(@"renamed P"));
  Click(In(3, 0, 0.1), 2, NSEventModifierFlagControl);
  Expect(@"with Ctrl it does what the table does", ![Label(3) isEditingInPlace] && Said(@"open k3 in name"));

  Click(In(3, 1, 0.5), 2, 0);
  Expect(@"a double click on the address sends the column's action", Said(@"visit k3 in address"));
  Click(In(3, 1, 0.5), 3, 0);
  Expect(@"...once, whatever follows", Said(@"visit k3 in address"));
  Press(@"\r", 0);
  Expect(@"Return sends the table's", Said(@"open k3 in none"));
  Press(Key(NSF2FunctionKey), 0);
  Expect(@"F2 edits the selected row", [Label(3) isEditingInPlace] && Said(@""));
  Press(@"Q", 0); Press(@"\r", 0);
  Expect(@"...and saves", Said(@"renamed Q"));
  Press(Key(NSF2FunctionKey), NSEventModifierFlagShift);
  Expect(@"not with Shift", ![Label(3) isEditingInPlace]);

  Expect(@"from code, a row out of sight", [gTable editRowWithKey: @"k50" column: nil] && [Label(50) isEditingInPlace]
         && NSHeight([Label(50) visibleRect]) > 0);
  Press(@"\e", 0);
  Expect(@"...not one that isn't there, or a column that doesn't edit",
         ![gTable editRowWithKey: @"nobody" column: nil] && ![gTable editRowWithKey: @"k50" column: @"address"] && ![gTable editRowWithKey: @"k50" column: @"none"]);

  /* Rows that can be dragged too: aimanager-web's bookmarks. */
  Expect(@"with reorder-action= too", Load(@"reorder-action=\"moved:\"", @"edit-on=\"double-click\"", @"open-action=\"visit:\"", 6));
  NSPoint p = In(1, 0, 0.1);
  Click(p, 1, 0);
  Mouse(NSEventTypeLeftMouseDown, p, 2, 0);
  Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x, p.y - 30), 2, 0);
  Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x, p.y - 60), 2, 0);
  Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x, p.y - 60), 2, 0);
  Pump();
  l = Label(1);
  Expect(@"a double click edits, and its second press drags no row", [l isEditingInPlace] && Said(@""));
  Press(@"R", 0);
  Click(In(1, 0, 0.05), 1, 0);
  Expect(@"a click in the text is the editor's", [l isEditingInPlace] && [[[l currentEditor] string] isEqual: @"R"]);
  Press(@"\r", 0);
  Expect(@"...and it saves", Said(@"renamed R"));
  p = In(1, 0, 0.1);
  Mouse(NSEventTypeLeftMouseDown, p, 1, 0);
  Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x, p.y - 30), 1, 0);
  Mouse(NSEventTypeLeftMouseDragged, NSMakePoint(p.x, p.y - 60), 1, 0);
  Mouse(NSEventTypeLeftMouseUp, NSMakePoint(p.x, p.y - 60), 1, 0);
  Pump();
  Expect(@"a drag by the name moves the row", ![Label(1) isEditingInPlace] && Said(@"moved"));

  Expect(@"an action the owner doesn't have is an error", !Load(@"", @"", @"open-action=\"nothing:\"", 1)
         && [[gError localizedDescription] rangeOfString: @"does not implement"].length);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 300) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      Plain();
      Editing();
      [NSApp setDelegate: nil];
      [gWin close];
    }
  printf(gFail ? "TABLEEDIT FAIL (%d)\n" : "TABLEEDIT OK\n", gFail);
  return gFail != 0;
}
