/* drag-action=, draggable=, drop-action= and reorder-action= (0.20,
   headless), with the mouse's and the keyboard's own events: 4 points, a
   click below them and none after a drag, the phases, Escape, an element
   replaced in mid-drag, drops by kind, and rows moved in an <each>, a
   <virtual>, a <table> and an <outline>. Prints DRAG OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDrag.h"
#import "TRNode.h"
#import "TRVirtualBox.h"
#import "TROutlineView.h"
#import "TRScrolling.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, copy) NSArray *children;
@end
@implementation Item
@end
static Item *I(NSString *k, NSArray *children)
{
  Item *i = [Item new];
  i.key = k;
  i.children = children;
  return i;
}
static NSArray *Items(NSString *keys)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSString *k in [keys componentsSeparatedByString: @" "]) [a addObject: I(k, nil)];
  return a;
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, copy) NSSet *open;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray<TRDrag *> *drags;
@property (nonatomic, strong) NSMutableArray<NSString *> *log;
@property (nonatomic, copy) void (^during)(TRDrag *);
@property (nonatomic, copy) void (^onMove)(TRDrag *);
@end
@implementation Owner
- (void)click:(id)s { (void)s; [_log addObject: @"click"]; }
- (void)dragged:(TRDrag *)d
{
  [_drags addObject: d];
  [_log addObject: @[ @"began", @"changed", @"ended", @"cancelled" ][(NSUInteger)d.phase]];
  if (_during) _during(d);
}
- (void)dropped:(TRDrag *)d { [_log addObject: [NSString stringWithFormat: @"%@ %@ on %@", d.type, d.key, d.dropKey]]; }
- (void)moved:(TRDrag *)d
{
  [_log addObject: [NSString stringWithFormat: @"%@ before %@%@", d.key, d.beforeKey ?: @"end",
                             d.parentKey ? [@" in " stringByAppendingString: d.parentKey] : @""]];
  if (_onMove) _onMove(d);
}
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Owner *gOwner;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

static NSError *gError;
static BOOL Show(NSString *src, Model *m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  if (gRoot == nil) return NO;
  if (gWin == nil)
    {
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 400) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
    }
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 400)];
  [gRoot layoutTrellis];
  [gWin makeKeyAndOrderFront: nil];
  [gOwner.log removeAllObjects];
  [gOwner.drags removeAllObjects];
  gOwner.during = nil;
  return YES;
}

static NSPoint Mid(NSView *v) { NSRect r = [v convertRect: [v bounds] toView: nil]; return NSMakePoint(floor(NSMidX(r)), floor(NSMidY(r))); }
static NSPoint By(NSPoint p, CGFloat x, CGFloat y) { return NSMakePoint(p.x + x, p.y + y); }

/* A person's pace: a press within 50 ms of a release passes for GNOME
   Shell's early release (TRPressAlreadyReleased). */
static NSTimeInterval Clock(void) { static NSTimeInterval t = 1000; return t += 0.1; }

static void Mouse(NSEventType t, NSPoint p, NSEventModifierFlags m)
{
  [NSApp postEvent: [NSEvent mouseEventWithType: t location: p modifierFlags: m timestamp: Clock()
                                   windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1] atStart: NO];
}
static NSEvent *Key(unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: Clock()
                      windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0];
}
/* Handles what's queued. */
static void Pump(void)
{
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSUIntegerMax untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) return;
      [NSApp sendEvent: e];
    }
}
static void Drag(NSPoint a, NSPoint b)
{
  [gOwner.log removeAllObjects];
  [gOwner.drags removeAllObjects];
  Mouse(NSEventTypeLeftMouseDown, a, 0);
  Mouse(NSEventTypeLeftMouseDragged, NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2), 0);
  Mouse(NSEventTypeLeftMouseDragged, b, 0);
  Mouse(NSEventTypeLeftMouseUp, b, 0);
  Pump();
}
static BOOL Said(NSString *want)
{
  NSString *got = [gOwner.log componentsJoinedByString: @", "];
  if (![got isEqualToString: want]) printf("     \"%s\", not \"%s\"\n", [got UTF8String], [want UTF8String]);
  return [got isEqualToString: want];
}
static BOOL State(NSView *v, NSString *s) { return [v isKindOfClass: [TRBoxView class]] && [((TRBoxView *)v).node hasTrellisState: s]; }

static NSView *LabelIn(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return v;
  for (NSView *s in [v subviews]) { NSView *l = LabelIn(s, text); if (l) return l; }
  return nil;
}

static void Actions(void)
{
  Show(@"<column style=\"align-items: flex-start\"><button id=\"b\" no-outlet=\"yes\" action=\"click:\" drag-action=\"dragged:\" arg=\"a1\">Agent one</button>"
       @"<row id=\"r\" no-outlet=\"yes\" drag-action=\"dragged:\" data-key=\"r1\" style=\"width: 200px; height: 40px\"><label id=\"t\" no-outlet=\"yes\">A row</label></row>"
       @"<list-row id=\"l\" no-outlet=\"yes\" title=\"Both\" action=\"click:\" drag-action=\"dragged:\" arg=\"l1\"/></column>", nil);
  for (NSString *i in @[ @"b", @"l" ])
    {
      NSPoint p = Mid(V(i));
      BOOL button = [i isEqualToString: @"b"];
      Drag(p, p);
      Expect(button ? "a button with a drag-action still clicks" : "...and a row", Said(@"click"));
      Drag(p, By(p, 3, 0));
      Expect("...3 points away too", Said(@"click"));
      Drag(p, By(p, 0, -60));
      Expect("60 points is a drag, and no click", Said(@"began, changed, changed, ended"));
      Expect("...and it isn't left pressed", !State(V(@"l"), @"pressed") && ![[(NSButton *)V(@"b") cell] isHighlighted]);
      TRDrag *f = [gOwner.drags firstObject], *l = [gOwner.drags lastObject];
      Expect("...with the argument, and the points in the window", [f.key isEqual: button ? @"a1" : @"l1"] && [l.tr_actionArgument isEqual: f.key]
             && NSEqualPoints(f.locationInWindow, p) && NSEqualPoints(l.locationInWindow, By(p, 0, -60)) && NSEqualPoints(l.startInWindow, p)
             && l.view == V(i) && l.window == gWin);
      Drag(p, p);
      Expect("a click after it", Said(@"click"));
    }
  NSPoint p = Mid(V(@"t"));
  Drag(p, By(p, 4, 0));
  Expect("a row by its label, 4 points", Said(@"began, changed, ended") && [[gOwner.drags firstObject].key isEqual: @"r1"]);

  /* The modifiers, and Escape. */
  [gOwner.log removeAllObjects];
  [gOwner.drags removeAllObjects];
  Mouse(NSEventTypeLeftMouseDown, p, 0);
  Mouse(NSEventTypeLeftMouseDragged, By(p, 20, 0), 0);
  Mouse(NSEventTypeLeftMouseDragged, By(p, 20, 0), NSEventModifierFlagControl);
  [NSApp postEvent: Key(0x1b, 0) atStart: NO];
  Mouse(NSEventTypeLeftMouseUp, By(p, 20, 0), 0);
  Pump();
  Expect("Ctrl pressed is a change", Said(@"began, changed, changed, cancelled") && [gOwner.drags count] == 4
         && (gOwner.drags[2].modifierFlags & NSEventModifierFlagControl) && !(gOwner.drags[1].modifierFlags & NSEventModifierFlagControl));
  Drag(p, By(p, 30, 0));
  Expect("...and Escape cancelled that one; the next is whole", Said(@"began, changed, changed, ended"));
}

static void Replaced(void)
{
  NSString *src = @"<column><scroll style=\"height: 100px\"><each items=\"rows\" key=\"key\"><button drag-action=\"dragged:\" bind=\"key\">A</button></each>"
    @"<column style=\"height: 400px\"/></scroll><label>Rest</label></column>";
  Model *m = [Model new];
  m.rows = Items(@"a b c");
  Show(src, m);
  __block int left = 1;
  void (^gone)(TRDrag *) = ^(TRDrag *d) {
    if (d.phase == TRDragPhaseChanged && left-- > 0) { m.rows = Items(@"b c"); [TRLoader applyPendingBindings]; }
  };
  gOwner.during = gone;
  NSPoint p = Mid(LabelIn(gRoot, @"a") ?: [[(TRScrollBox *)[[gRoot subviews] firstObject] contentBox] subviews][0]);
  Drag(p, By(p, 60, 0));
  Expect("its row taken out of the <each>: cancelled, once", Said(@"began, changed, cancelled") && [[gOwner.drags lastObject].key isEqual: @"a"]);
  gOwner.during = nil;
  Pump();

  m.rows = Items(@"a b c");
  Show(src, m);
  p = Mid([[(TRScrollBox *)[[gRoot subviews] firstObject] contentBox] subviews][0]);
  gOwner.during = ^(TRDrag *d) { if (d.phase == TRDragPhaseBegan) [gWin setContentView: [TRBoxView boxWithStyle: @"flex: 1"]]; };
  Drag(p, By(p, 60, 0));
  Expect("the whole document replaced: cancelled", Said(@"began, cancelled"));
  gOwner.during = nil;

  Show(src, m);
  Drag(Mid([[(TRScrollBox *)[[gRoot subviews] firstObject] contentBox] subviews][0]), By(p, 0, -200));
  Expect("a drag-action over a <scroll> doesn't scroll it", [(NSScrollView *)[[gRoot subviews] firstObject] trellisScrollOffset].y == 0);
}

static void Drops(void)
{
  Show(@"<row style=\"width: 400px; height: 200px\"><column style=\"width: 100px\"><row id=\"card\" no-outlet=\"yes\" draggable=\"card\" drag-action=\"dragged:\" arg=\"c1\" style=\"height: 40px\"><label>Card</label></row>"
       @"<row id=\"note\" no-outlet=\"yes\" draggable=\"note\" arg=\"n1\" style=\"height: 40px\"><label>Note</label></row></column>"
       @"<column id=\"done\" no-outlet=\"yes\" drop-action=\"dropped:\" drop-types=\"card file\" arg=\"done\" style=\"width: 100px; height: 200px\"><label id=\"in\" no-outlet=\"yes\">Done</label></column>"
       @"<column id=\"any\" no-outlet=\"yes\" drop-action=\"dropped:\" arg=\"any\" style=\"width: 100px; height: 200px\"/></row>", nil);
  NSPoint card = Mid(V(@"card")), note = Mid(V(@"note")), done = Mid(V(@"in")), any = Mid(V(@"any"));
  __block BOOL lit = NO, dragging = NO;
  NSUInteger views = [[gRoot subviews] count];
  gOwner.during = ^(TRDrag *d) {
    if (d.phase == TRDragPhaseChanged && NSEqualPoints(d.locationInWindow, done)) dragging = State(V(@"card"), @"dragging");
    /* The target lights up after the change is told: look on the next. */
    if (State(V(@"done"), @"drop-target")) lit = YES;
  };
  [gOwner.log removeAllObjects];
  Mouse(NSEventTypeLeftMouseDown, card, 0);
  Mouse(NSEventTypeLeftMouseDragged, done, 0);
  Mouse(NSEventTypeLeftMouseDragged, By(done, 2, 0), 0);
  Mouse(NSEventTypeLeftMouseUp, By(done, 2, 0), 0);
  Pump();
  Expect("a drop, after the drag's end", Said(@"began, changed, changed, ended, card c1 on done"));
  Expect("...:state(dragging) and :state(drop-target) during it", lit && dragging);
  Expect("...and not after, nor its picture", !State(V(@"done"), @"drop-target") && !State(V(@"card"), @"dragging") && [[gRoot subviews] count] == views);
  gOwner.during = nil;
  Drag(note, done);
  Expect("a kind it doesn't take: nothing", Said(@""));
  Drag(note, any);
  Expect("without drop-types=, every kind", Said(@"note n1 on any"));
  Drag(card, By(card, 0, -200));
  Expect("let go elsewhere: no drop", Said(@"began, changed, changed, ended"));
  Mouse(NSEventTypeLeftMouseDown, note, 0);
  Mouse(NSEventTypeLeftMouseDragged, any, 0);
  [NSApp postEvent: Key(0x1b, 0) atStart: NO];
  Mouse(NSEventTypeLeftMouseUp, any, 0);
  [gOwner.log removeAllObjects];
  Pump();
  Expect("Escape: no drop", Said(@"") && !State(V(@"any"), @"drop-target"));
}

static NSView *Row(NSString *key)
{
  NSView *l = LabelIn(gRoot, key);
  if (l == nil) printf("     no row %s\n", [key UTF8String]);
  return l;
}

static void Reorder(void)
{
  Model *m = [Model new];
  m.rows = Items(@"a b c d");
  Show(@"<column><each items=\"rows\" key=\"key\" reorder-action=\"moved:\"><row style=\"height: 30px\"><label bind=\"key\"/></row></each></column>", m);
  Drag(Mid(Row(@"a")), By(Mid(Row(@"c")), 0, -10));
  Expect("an <each>'s row, under the third", Said(@"a before d"));
  Drag(Mid(Row(@"d")), By(Mid(Row(@"a")), 0, 10));
  Expect("...over the first", Said(@"d before a"));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"d")), 0, -10));
  Expect("...at the end", Said(@"b before end"));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"a")), 0, -10));
  Expect("...where it is: nothing", Said(@""));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"c")), 0, 10));
  Expect("...before the next: nothing", Said(@""));
  NSView *row = [Row(@"b") superview];
  Expect("a row takes the keyboard", [gWin makeFirstResponder: row]);
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSUpArrowFunctionKey, NSEventModifierFlagOption)];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, 0)];
  Expect("Option and an arrow move it", Said(@"b before a, b before d"));
  [gWin makeFirstResponder: [Row(@"d") superview]];
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...the last goes no further", Said(@""));

  Show(@"<column><row><each items=\"rows\" key=\"key\" reorder-action=\"moved:\"><row style=\"width: 50px; height: 30px\"><label bind=\"key\"/></row></each></row></column>", m);
  Drag(Mid(Row(@"a")), By([Row(@"c") convertPoint: NSMakePoint(NSMaxX([Row(@"c") bounds]), 5) toView: nil], 30, 0));
  Expect("rows beside one another go by the side", Said(@"a before d"));
  [gWin makeFirstResponder: [Row(@"b") superview]];
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSLeftArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...and Option and Left", Said(@"b before a"));

  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 100; i++) [many addObject: I([NSString stringWithFormat: @"k%d", i], nil)];
  m.rows = many;
  Show(@"<column style=\"height: 300px\"><virtual id=\"v\" no-outlet=\"yes\" items=\"rows\" key=\"key\" reorder-action=\"moved:\" estimated-size=\"30\" style=\"height: 300px\">"
       @"<template id=\"r\"><row style=\"height: 30px\"><label bind=\"key\"/></row></template></virtual></column>", m);
  Drag(Mid(Row(@"k1")), By(Mid(Row(@"k4")), 0, -10));
  Expect("a <virtual>'s row", Said(@"k1 before k5"));
  TRVirtualBox *vb = (TRVirtualBox *)V(@"v");
  /* Held at the bottom edge until the list has scrolled its row away: a
     row under a held button keeps its view (0.23; it went before). */
  [gOwner.log removeAllObjects];
  NSRect r = [vb convertRect: [vb bounds] toView: nil];
  NSPoint edge = NSMakePoint(NSMidX(r), NSMinY(r) + 4), from = Mid(Row(@"k1"));
  Mouse(NSEventTypeLeftMouseDown, from, 0);
  Mouse(NSEventTypeLeftMouseDragged, By(from, 0, -20), 0);
  Mouse(NSEventTypeLeftMouseDragged, edge, 0);
  __block BOOL lost = NO, again = NO;
  NSView *held = [vb viewForItemAtIndex: 1];
  NSTimer *t = [NSTimer timerWithTimeInterval: 0.05 repeats: YES block: ^(NSTimer *tm) {
    [gWin makeFirstResponder: nil];   /* the row with the keyboard keeps its view */
    if ([vb viewForItemAtIndex: 1] != held) lost = YES;
    for (NSUInteger i = [[vb realizedIndexes] firstIndex]; i != NSNotFound; i = [[vb realizedIndexes] indexGreaterThanIndex: i])
      if (i != 1 && State([vb viewForItemAtIndex: (NSInteger)i], @"dragging")) again = YES;
    if ([vb trellisScrollOffset].y < 600) return;
    [tm invalidate];
    Mouse(NSEventTypeLeftMouseUp, edge, 0);
  }];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSEventTrackingRunLoopMode];
  Pump();
  NSString *said = [gOwner.log firstObject];
  Expect("held at the edge it scrolls; its row stays, far out of sight, and the drag goes on", held != nil && !lost && [gOwner.log count] == 1 && [said hasPrefix: @"k1 before k"]
         && [[said substringFromIndex: 11] intValue] >= 28);
  if (lost || [gOwner.log count] != 1) printf("     lost %d, %s\n", lost, [[gOwner.log description] UTF8String]);
  Expect("...and no other row has its state", !again);

  /* One that runs across (0.21). */
  Show(@"<column style=\"height: 300px\"><virtual id=\"v\" no-outlet=\"yes\" axis=\"horizontal\" items=\"rows\" key=\"key\" reorder-action=\"moved:\" style=\"height: 80px\">"
       @"<template id=\"r\"><row style=\"width: 50px\"><label bind=\"key\"/></row></template></virtual></column>", m);
  Drag(Mid(Row(@"k1")), By(Mid(Row(@"k4")), 60, 0));
  Expect("a row of one that runs across", Said(@"k1 before k5"));
  TRVirtualBox *across = (TRVirtualBox *)V(@"v");
  [gOwner.log removeAllObjects];
  r = [across convertRect: [across bounds] toView: nil];
  NSPoint side = NSMakePoint(NSMaxX(r) - 4, NSMidY(r));
  from = Mid(Row(@"k1"));
  Mouse(NSEventTypeLeftMouseDown, from, 0);
  Mouse(NSEventTypeLeftMouseDragged, By(from, 20, 0), 0);
  Mouse(NSEventTypeLeftMouseDragged, side, 0);
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 8];
  t = [NSTimer timerWithTimeInterval: 0.05 repeats: YES block: ^(NSTimer *tm) {
    if ([across trellisScrollOffset].x < 600 && [late timeIntervalSinceNow] > 0) return;
    [tm invalidate];
    Mouse(NSEventTypeLeftMouseUp, side, 0);
  }];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSEventTrackingRunLoopMode];
  Pump();
  said = [gOwner.log firstObject];
  Expect("...held at its right edge it scrolls", [across trellisScrollOffset].x >= 600 && [said hasPrefix: @"k1 before k"] && [[said substringFromIndex: 11] intValue] >= 18);

  /* A <table> (0.23), its header above the rows. */
  m.rows = Items(@"a b c d");
  NSString *table = @"<column style=\"height: 300px\"><table id=\"t\" no-outlet=\"yes\" items=\"rows\" key=\"key\" selection=\"multiple\" action=\"click:\" %@ style=\"height: 200px\">"
    @"<table-column id=\"one\" title=\"One\" width=\"flex\" bind=\"key\"/><table-column id=\"two\" title=\"Two\" width=\"80\"><template><row><label text=\"x\"/></row></template></table-column></table></column>";
  Show([NSString stringWithFormat: table, @"reorder-action=\"moved:\""], m);
  TRTableView *tb = (TRTableView *)V(@"t");
  Drag(Mid(Row(@"a")), By(Mid(Row(@"c")), 0, -10));
  Expect("a <table>'s row, under the third", Said(@"a before d"));
  Drag(Mid(Row(@"d")), By(Mid(Row(@"a")), 0, 10));
  Expect("...over the first", Said(@"d before a"));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"d")), 0, -10));
  Expect("...at the end", Said(@"b before end"));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"a")), 0, -10));
  Expect("...where it is: nothing", Said(@""));
  Drag(Mid(LabelIn([tb.bodyView viewForItemAtIndex: 0], @"x")), By(Mid(Row(@"c")), 0, -10));
  Expect("...by a cell of its own making", Said(@"a before d"));
  Drag(Mid(Row(@"a")), By(Mid(Row(@"a")), 1, 1));
  Expect("...a click selects, and moves nothing", Said(@"") && [tb.selectedKeys isEqual: @[ @"a" ]]);
  [gWin makeFirstResponder: tb];
  [tb setSelectedKeys: @[ @"b", @"c" ]];
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSUpArrowFunctionKey, NSEventModifierFlagOption)];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...Option and an arrow move the row with the keyboard, the selection as it was",
         Said(@"c before b, c before end") && [tb.selectedKeys isEqual: (@[ @"b", @"c" ])]);
  [tb setSelectedKeys: @[ @"d" ]];
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...the last goes no further", Said(@"") && [tb.selectedKeys isEqual: @[ @"d" ]]);

  /* The app moves it: the row, still selected, stays in sight. */
  m.rows = many;
  __weak Model *wm = m;
  void (^move)(TRDrag *) = ^(TRDrag *d) {
    NSMutableArray *a = [wm.rows mutableCopy];
    Item *it = nil;
    for (Item *i in a) if ([i.key isEqual: d.key]) it = i;
    [a removeObject: it];
    NSUInteger at = [a count];
    for (NSUInteger i = 0; i < [a count]; i++) if ([((Item *)a[i]).key isEqual: d.beforeKey]) at = i;
    [a insertObject: it atIndex: at];
    wm.rows = a;
  };
  gOwner.onMove = move;
  [gRoot layoutTrellis];
  [tb setSelectedKeys: @[ @"k0" ]];
  for (int i = 0; i < 12; i++) { [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)]; [gRoot layoutTrellis]; }
  NSView *moved = [tb.bodyView viewForItemAtIndex: 12];
  Expect("...moved twelve down, it's still selected and in sight", tb.selectedRow == 12 && moved != nil && NSHeight([moved visibleRect]) >= NSHeight([moved bounds]) - 1);
  gOwner.onMove = nil;

  /* Without it: the same keys do what they did. */
  m.rows = Items(@"a b c d");
  Show([NSString stringWithFormat: table, @""], m);
  tb = (TRTableView *)V(@"t");
  Drag(Mid(Row(@"a")), By(Mid(Row(@"c")), 0, -10));
  Expect("a <table> without it: a drag selects the row pressed, as ever", Said(@"") && [tb.selectedKeys isEqual: @[ @"a" ]]);
  [gWin makeFirstResponder: tb];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...and Option and Down selects the next", Said(@"") && [tb.selectedKeys isEqual: @[ @"b" ]]);

  Item *b1 = I(@"b1", nil), *b2 = I(@"b2", nil);
  m.rows = @[ I(@"a", nil), I(@"b", @[ b1, b2 ]), I(@"c", @[ I(@"c1", nil) ]), I(@"d", nil) ];
  m.open = [NSSet setWithObject: @"b"];
  Show(@"<column style=\"height: 300px\"><outline id=\"o\" no-outlet=\"yes\" items=\"rows\" children=\"children\" key=\"key\" bind-expanded=\"open\" reorder-action=\"moved:\" style=\"height: 300px\">"
       @"<template id=\"r\"><row style=\"height: 32px\"><label bind=\"key\"/></row></template></outline></column>", m);
  Drag(Mid(Row(@"a")), Mid(Row(@"c")));
  Expect("an <outline>'s row, into a closed one", Said(@"a before end in c"));
  Drag(Mid(Row(@"a")), By(Mid(Row(@"b1")), 0, -10));
  Expect("...among an open one's", Said(@"a before b2 in b"));
  Drag(Mid(Row(@"d")), By(Mid(Row(@"b")), 0, -13));
  Expect("...first in an open one", Said(@"d before b1 in b"));
  Drag(Mid(Row(@"b2")), By(Mid(Row(@"a")), 0, 10));
  Expect("...out to the top level", Said(@"b2 before a"));
  Drag(Mid(Row(@"b")), By(Mid(Row(@"b2")), 0, 10));
  Expect("...never into itself", Said(@""));
  TROutlineView *o = (TROutlineView *)V(@"o");
  [gWin makeFirstResponder: o];
  [o setSelectedKeys: @[ @"b2" ]];
  [gOwner.log removeAllObjects];
  [gWin sendEvent: Key(NSUpArrowFunctionKey, NSEventModifierFlagOption)];
  [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)];
  Expect("...Option and Up among its siblings", Said(@"b2 before b1 in b") && [o.selectedKeys isEqual: @[ @"b2" ]]);
  m.rows = many;
  [gRoot layoutTrellis];
  gOwner.onMove = move;
  [o setSelectedKeys: @[ @"k0" ]];
  for (int i = 0; i < 12; i++) { [gWin sendEvent: Key(NSDownArrowFunctionKey, NSEventModifierFlagOption)]; [gRoot layoutTrellis]; }
  gOwner.onMove = nil;
  moved = [o.bodyView viewForItemAtIndex: 12];
  Expect("...moved twelve down, it's still in sight", o.selectedRow == 12 && moved != nil && NSHeight([moved visibleRect]) >= NSHeight([moved bounds]) - 1);
}

static void Errors(void)
{
  struct { NSString *src, *says; } bad[] = {
    { @"<column><label drag-action=\"dragged:\">x</label></column>", @"can't be dragged" },
    { @"<column><row drag-action=\"nothing:\"/></column>", @"does not implement" },
    { @"<column><row draggable=\"two words\"/></column>", @"one word" },
    { @"<column><row drop-types=\"card\"/></column>", @"needs drop-action=" },
    { @"<column><row reorder-action=\"moved:\"/></column>", @"for <each>, <virtual>, <table> and <outline>" },
    { @"<column><table items=\"rows\" reorder-action=\"moved:\"><table-column id=\"a\" bind=\"key\"/></table></column>", @"give the <table> key=" },
    { @"<column><table items=\"rows\" key=\"key\" reorder-action=\"moved:\"><table-column id=\"a\" bind=\"key\"/><table-column id=\"b\" sort-key=\"key\"/></table></column>", @"not both" },
    { @"<column><table items=\"rows\" key=\"key\" sorts=\"app\" reorder-action=\"moved:\"><table-column id=\"a\" bind=\"key\"/></table></column>", @"not both" },
    { @"<column><table items=\"rows\" key=\"key\" reorder-action=\"nothing:\"><table-column id=\"a\" bind=\"key\"/></table></column>", @"does not implement" },
    { @"<column><each items=\"rows\" reorder-action=\"moved:\"><row/></each></column>", @"key=" },
    { @"<column><each items=\"rows\" key=\"key\" reorder-action=\"nothing:\"><row/></each></column>", @"does not implement" },
    { @"<column><virtual items=\"rows\" reorder-action=\"moved:\"><template id=\"t\"><row/></template></virtual></column>", @"key=" },
  };
  for (NSUInteger i = 0; i < sizeof bad / sizeof *bad; i++)
    {
      BOOL loaded = Show(bad[i].src, [Model new]);
      BOOL right = !loaded && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0;
      if (!right) printf("     %s: %s\n", [bad[i].src UTF8String], [[gError localizedDescription] UTF8String]);
      Expect([[@"an error: " stringByAppendingString: bad[i].says] UTF8String], right);
    }
}

/* A click on something that could be dragged holds nothing. */
static void Kept(void)
{
  __weak NSWindow *gone = nil;
  __weak TRBoxView *root = nil;
  @autoreleasepool
    {
      gWin = nil;
      Model *m = [Model new];
      m.rows = Items(@"a b");
      Show(@"<column><virtual items=\"rows\" key=\"key\" reorder-action=\"moved:\" style=\"height: 100px\"><template id=\"r\"><row style=\"height: 30px\"><label bind=\"key\"/></row></template></virtual></column>", m);
      gone = gWin;
      root = gRoot;
      NSPoint p = Mid(Row(@"a"));
      Drag(p, p);
      [gWin close];
      [gWin setContentView: nil];
      gWin = nil;
      gRoot = nil;
    }
  for (int i = 0; i < 20 && (gone || root); i++)
    @autoreleasepool { [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]; }
  Expect("a click on a row keeps neither its views nor its window", root == nil && gone == nil);
  if (root || gone) printf("     views %d, window %d\n", root != nil, gone != nil);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gOwner = [Owner new];
      gOwner.drags = [NSMutableArray array];
      gOwner.log = [NSMutableArray array];
      Actions();
      Replaced();
      Drops();
      Reorder();
      Errors();
      gRoot = nil;
      Kept();
    }
  printf("%s\n", gFail ? "DRAG FAIL" : "DRAG OK");
  return gFail ? 1 : 0;
}
