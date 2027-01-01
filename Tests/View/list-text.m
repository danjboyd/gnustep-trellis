/* text-selection="yes" on a <virtual>: a drag past rows that are built on
   the way, both ends out of sight, rows put in, moved and taken away,
   views reused, what's copied, and the keys. Prints LISTTEXT OK. */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRMarkup.h"
#import "TRScrolling.h"
#import "TRTextSelection.h"
#import "TRTextArea.h"
#import "TRVirtualBox.h"

static int failed;
static NSWindow *gWin;
static TRBoxView *gRoot;

static void Expect(const char *what, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) failed = 1; }
static void Is(const char *what, NSString *got, NSString *want)
{
  BOOL ok = [got isEqualToString: want];
  Expect(what, ok);
  if (!ok) printf("     got \"%.300s\", not \"%.300s\"\n", [[got description] UTF8String], [want UTF8String]);
}

/* Messages: who and what they say, by a number that stays theirs. */
@interface Feed : NSObject <TRVirtualDataSource>
@property (nonatomic, strong) NSMutableArray<NSNumber *> *ids;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSString *> *edited;
@property (nonatomic) BOOL keyless, silent;
@property (nonatomic) int built, asked, pressed;
@end
@implementation Feed
- (instancetype)init { if ((self = [super init])) { _ids = [NSMutableArray array]; _edited = [NSMutableDictionary dictionary]; } return self; }
- (NSString *)says:(NSInteger)i { return self.edited[self.ids[i]] ?: [NSString stringWithFormat: @"Message %@ here", self.ids[i]]; }
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return [self.ids count]; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  (void)box;
  self.built++;
  [(NSTextField *)[TRLoader viewWithIdentifier: @"who" inView: view] setStringValue: @"Ann"];
  [(NSTextField *)[TRLoader viewWithIdentifier: @"says" inView: view] setStringValue: [self says: i]];
}
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i { (void)box; return self.ids[i]; }
- (NSArray *)virtualBox:(TRVirtualBox *)box selectableTextsOfItemAtIndex:(NSInteger)i { (void)box; self.asked++; return @[ [self says: i] ]; }
- (BOOL)respondsToSelector:(SEL)s
{
  if (self.keyless && sel_isEqual(s, @selector(virtualBox:keyForItemAtIndex:))) return NO;
  if (self.silent && sel_isEqual(s, @selector(virtualBox:selectableTextsOfItemAtIndex:))) return NO;
  return [super respondsToSelector: s];
}
@end

@interface Person : NSObject
@property (nonatomic, copy) NSString *name, *says;
@end
@implementation Person
@end

@interface Owner : NSObject
@property (nonatomic) int pressed;
@property (nonatomic, copy) NSArray<TRSelectedItem *> *copied;
@property (nonatomic, copy) NSArray *people;
@end
@implementation Owner
- (void)press:(id)sender { (void)sender; self.pressed++; }
- (void)copied:(NSView *)sender { self.copied = sender.tr_textSelection.items; }
@end
static Owner *gOwner;
static Feed *gFeed;

static id Id(NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: gRoot]; }
static TRVirtualBox *List(void) { return Id(@"list"); }
static TRTextSelection *Sel(void) { return [List() tr_textSelection]; }
static NSString *Upto(int a, int b) { NSMutableArray *m = [NSMutableArray array]; for (int i = a; i <= b; i++) [m addObject: [NSString stringWithFormat: @"Message %d here", i]]; return [m componentsJoinedByString: @"\n"]; }

static BOOL Load(NSString *list, id context)
{
  NSError *err = nil;
  gOwner = gOwner ?: [Owner new];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = context;
  NSString *m = [NSString stringWithFormat: @"<column no-outlet=\"yes\" id=\"root\" style=\"padding: 10px\">%@</column>", list];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: m name: @"list.trellis" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return NO; }
  [gWin setContentView: gRoot];
  [gRoot layoutTrellis];
  return YES;
}
static NSString *const kRow = @"<template id=\"m\"><row%@><label id=\"who\" no-outlet=\"yes\" text-selection=\"no\" style=\"width: 50px\"/><label id=\"says\" no-outlet=\"yes\" wraps=\"yes\" style=\"flex: 1\"/></row></template>";

static BOOL Show(int count, NSString *row, NSString *more)
{
  gFeed = [Feed new];
  for (int i = 0; i < count; i++) [gFeed.ids addObject: @(i)];
  NSString *m = [NSString stringWithFormat: @"<style>.chat { --tr-selected-text: #ffff00; --tr-selected-text-background: #ff0000; }</style>"
                          @"<virtual id=\"list\" class=\"chat\" no-outlet=\"yes\" text-selection=\"yes\" %@ style=\"flex: none; height: 120px; width: 300px\">%@</virtual>",
                          more, [NSString stringWithFormat: kRow, row]];
  if (!Load(m, nil)) { Expect("loads", NO); return NO; }
  List().defaultTemplate = @"m";
  List().dataSource = gFeed;
  [gRoot layoutTrellis];
  [gWin display];
  return YES;
}

static void Turn(void)
{
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) break;
      [NSApp sendEvent: e];
    }
  [gRoot layoutTrellis];
}

/* A point of a view, from its top left. */
static NSPoint At(NSView *v, CGFloat x, CGFloat y)
{
  return [v convertPoint: NSMakePoint(x, [v isFlipped] ? y : NSHeight([v bounds]) - y) toView: nil];
}
/* Where a label's words end that begin it: between two letters. */
static NSPoint After(NSInteger item, NSString *words)
{
  NSTextField *l = (NSTextField *)[TRLoader viewWithIdentifier: @"says" inView: [List() viewForItemAtIndex: item]];
  NSTextStorage *s = [[NSTextStorage alloc] initWithAttributedString: [l isKindOfClass: [TRRichText class]] ? [(TRRichText *)(id)l textStorage] : [l attributedStringValue]];
  NSLayoutManager *lm = [NSLayoutManager new];
  NSTextContainer *c = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(1e6, 1e6)];
  [c setLineFragmentPadding: 0];
  [lm addTextContainer: c];
  [s addLayoutManager: lm];
  [lm setUsesScreenFonts: [gWin userSpaceScaleFactor] == 1];
  NSRange g = [lm glyphRangeForCharacterRange: NSMakeRange(0, MAX(1, [words length])) actualCharacterRange: NULL];
  CGFloat x = [words length] ? NSMaxX([lm boundingRectForGlyphRange: g inTextContainer: c]) : 0;
  [s length];   /* kept until here */
  return At(l, x + 1, NSHeight([l bounds]) / 2);
}

static double gTime = 100;
static void Mouse(NSEventType type, NSPoint p, int clicks, NSUInteger flags)
{
  [NSApp postEvent: [NSEvent mouseEventWithType: type location: p modifierFlags: flags timestamp: gTime += 0.01
                                   windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: clicks pressure: 1] atStart: NO];
}
static void Drag(NSPoint a, NSPoint b)
{
  gTime += 5;
  Mouse(NSLeftMouseDown, a, 1, 0);
  Mouse(NSLeftMouseDragged, NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2), 1, 0);
  Mouse(NSLeftMouseDragged, b, 1, 0);
  Mouse(NSLeftMouseUp, b, 1, 0);
  Turn();
}
static void Click(NSPoint p, int clicks, NSUInteger flags)
{
  gTime += 5;
  for (int i = 1; i <= clicks; i++)
    {
      Mouse(NSLeftMouseDown, p, i, flags);
      Mouse(NSLeftMouseUp, p, i, flags);
      Turn();
    }
}

static void Key(unichar c, NSUInteger flags)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  for (int down = 1; down >= 0; down--)
    [NSApp postEvent: [NSEvent keyEventWithType: down ? NSKeyDown : NSKeyUp location: NSZeroPoint modifierFlags: flags | NSFunctionKeyMask timestamp: gTime += 0.1
                                   windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0] atStart: NO];
  Turn();
}

static void To(CGFloat y) { [List() setTrellisScrollOffset: NSMakePoint(0, y)]; Turn(); [gWin display]; }

/* How many pixels of an item's words are in the selection's red. */
static int Red(NSInteger item)
{
  NSView *v = [TRLoader viewWithIdentifier: @"says" inView: [List() viewForItemAtIndex: item]];
  if (v == nil) return -1;
  NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: r];
  int n = 0;
  for (NSInteger y = 0; y < [r pixelsHigh]; y++) for (NSInteger x = 0; x < [r pixelsWide]; x++)
    {
      NSColor *c = [[r colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
      if ([c redComponent] > 0.8 && [c greenComponent] < 0.2 && [c blueComponent] < 0.2) n++;
    }
  return n;
}

/* A pressed row is kept a little longer than the press. */
static void Let(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.5];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  Turn();
  [gWin display];
}

/* Down at a point, held at another until a row is built, then let go. */
static void Hold(NSPoint a, NSPoint edge, NSPoint b, BOOL (^until)(void))
{
  gTime += 5;
  Mouse(NSLeftMouseDown, a, 1, 0);
  Mouse(NSLeftMouseDragged, edge, 1, 0);
  NSDate *late = [NSDate dateWithTimeIntervalSinceNow: 20];
  __block BOOL done = NO;
  __block __weak void (^again)(void);
  void (^look)(void) = ^{
    if (done) return;
    if (until() || [late timeIntervalSinceNow] < 0) { done = YES; Mouse(NSLeftMouseDragged, b, 1, 0); Mouse(NSLeftMouseUp, b, 1, 0); return; }
    void (^next)(void) = again;
    NSTimer *u = [NSTimer timerWithTimeInterval: 0.05 target: [NSBlockOperation blockOperationWithBlock: next] selector: @selector(start) userInfo: nil repeats: NO];
    [[NSRunLoop currentRunLoop] addTimer: u forMode: NSEventTrackingRunLoopMode];
  };
  again = look;
  NSTimer *u = [NSTimer timerWithTimeInterval: 0.05 target: [NSBlockOperation blockOperationWithBlock: look] selector: @selector(start) userInfo: nil repeats: NO];
  [[NSRunLoop currentRunLoop] addTimer: u forMode: NSEventTrackingRunLoopMode];
  Turn();
}

static void Dragging(void)
{
  printf("     a drag through rows built on the way\n");
  if (!Show(200, @"", @"copy-action=\"copied:\"")) return;
  TRVirtualBox *list = List();
  NSPoint low = At(list, 200, 118), high = At(list, 200, 2);
  Hold(After(1, @"Message "), low, low, ^BOOL { return [list visibleRange].location > 60; });
  NSArray *lines = [Sel().string componentsSeparatedByString: @"\n"];
  NSInteger last = [lines count];
  printf("     %ld rows\n", (long)last);
  Expect("held at the edge: it goes on through rows that weren't built", last > 60);
  Expect("every row once, in order, from where it began",
         [lines[0] isEqualToString: @"1 here"] && [[[lines subarrayWithRange: NSMakeRange(1, last - 2)] componentsJoinedByString: @"\n"] isEqualToString: Upto(2, (int)last - 1)]);
  Let();
  Expect("let go: where it began isn't built any more", [list viewForItemAtIndex: 1] == nil);
  To(0);
  Expect("scrolled back: the first row is highlighted in part, the next whole, the one above not",
         Red(0) == 0 && Red(1) > 50 && Red(2) > Red(1));

  /* Backwards, from the end up. */
  To(1e6);
  NSInteger at = NSMaxRange([list visibleRange]) - 2;
  Hold(After(at, @"Message"), high, high, ^BOOL { return [list visibleRange].location < 120; });
  lines = [Sel().string componentsSeparatedByString: @"\n"];
  Expect("upwards: the same, the other way round",
         [[lines lastObject] isEqualToString: @"Message"] && [lines count] > 60
           && [[[lines subarrayWithRange: NSMakeRange(1, [lines count] - 2)] componentsJoinedByString: @"\n"]
                isEqualToString: Upto((int)at - (int)[lines count] + 2, (int)at - 1)]);
  To(0);
  Let();
  Expect("both ends out of sight, neither built", [list viewForItemAtIndex: at] == nil && [list viewForItemAtIndex: at - (NSInteger)[lines count] + 1] == nil);
  NSString *was = Sel().string;
  Expect("...and what's copied has their words", [was hasSuffix: [NSString stringWithFormat: @"Message %ld here\nMessage", (long)at - 1]]);

  [NSApp sendAction: @selector(copy:) to: nil from: nil];
  TRSelectedItem *a = [gOwner.copied firstObject], *m = gOwner.copied[3], *z = [gOwner.copied lastObject];
  Expect("copy-action= is sent, and the items are there, by key and index",
         [gOwner.copied count] == [lines count] && [m.key isEqual: @(m.index)] && m.index == a.index + 3 && z.index == at);
  Expect("a row between is whole, one cut off isn't", m.isWhole && !z.isWhole && [z.texts isEqual: @[ @"Message" ]]);
}

static void Changing(void)
{
  printf("     the rows change\n");
  if (!Show(200, @"", @"")) return;
  TRVirtualBox *list = List();
  Drag(After(1, @"Message "), After(4, @"Message"));
  NSString *was = Sel().string;
  Is("from one row to another", was, @"1 here\nMessage 2 here\nMessage 3 here\nMessage");
  Expect("the list has the keyboard, and is no Tab stop", [gWin firstResponder] == list && ![list canBecomeKeyView]);

  /* Long enough for several lines: the rows below move down. */
  NSString *more = @"and a good deal more, enough of it that the words go on over the end of the line and the row gets taller";
  CGFloat y = NSMinY([[list viewForItemAtIndex: 4] frame]);
  NSMutableIndexSet *grown = [NSMutableIndexSet indexSetWithIndex: 1];
  [grown addIndex: 3];
  [grown addIndex: 4];
  for (NSNumber *k in @[ @1, @3, @4 ]) gFeed.edited[k] = [NSString stringWithFormat: @"Message %@ here %@", k, more];
  [list reloadItemsAtIndexes: grown];
  Expect("the ends' rows and one between grow: the rows are taller", NSMinY([[list viewForItemAtIndex: 4] frame]) > y + 10);
  Is("...the ends stay where they were, the one between is in it whole", Sel().string,
     [NSString stringWithFormat: @"1 here %@\nMessage 2 here\nMessage 3 here %@\nMessage", more, more]);
  [gFeed.edited removeAllObjects];
  [list reloadItemsAtIndexes: grown];
  Is("...and back", Sel().string, was);

  for (int i = 0; i < 30; i++) [gFeed.ids insertObject: @(1000 + i) atIndex: 0];
  [list reloadData];
  Is("rows put in above, a reload by key: the same words", Sel().string, was);
  [gFeed.ids insertObject: @2000 atIndex: 0];
  [list insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
  Is("one put in, and said so: the same", Sel().string, was);
  [gFeed.ids removeObjectsInRange: NSMakeRange(0, 31)];
  [list reloadData];
  Is("...and gone again", Sel().string, was);

  [gFeed.ids removeObject: @1];
  [list reloadData];
  Is("the row of the upper end goes: from the next one", Sel().string, @"Message 2 here\nMessage 3 here\nMessage");
  NSUInteger i = [gFeed.ids indexOfObject: @4];
  [gFeed.ids removeObjectAtIndex: i];
  [list removeItemsAtIndexes: [NSIndexSet indexSetWithIndex: i]];
  Is("the row of the lower end: to the one before it", Sel().string, @"Message 2 here\nMessage 3 here");
  gFeed.edited[@3] = @"Mess";
  [list reloadItemsAtIndexes: [NSIndexSet indexSetWithIndex: [gFeed.ids indexOfObject: @3]]];
  Is("an end's row gets shorter: to its end", Sel().string, @"Message 2 here\nMess");

  NSUInteger from = [gFeed.ids indexOfObject: @2];
  [gFeed.ids removeObjectAtIndex: from];
  [gFeed.ids insertObject: @2 atIndex: from + 4];
  [list moveItemAtIndex: from toIndex: from + 4];
  Is("an end's row moves past the other's: what's between the two places", Sel().string, @"Message 5 here\nMessage 6 here\nMessage 7 here");
  [gFeed.ids removeObjectAtIndex: 0];
  [gFeed.ids insertObject: @0 atIndex: 10];
  [list moveItemAtIndex: 0 toIndex: 10];
  Is("a row moves from above it to below: the same", Sel().string, @"Message 5 here\nMessage 6 here\nMessage 7 here");

  [gFeed.ids removeAllObjects];
  for (int k = 500; k < 520; k++) [gFeed.ids addObject: @(k)];
  [list reloadData];
  Expect("none of its rows is left: nothing is selected", [Sel().string length] == 0 && [Sel().items count] == 0);

  if (!Show(50, @"", @"")) return;
  gFeed.keyless = YES;
  List().dataSource = gFeed;
  Turn();
  Drag(After(1, @"Message "), After(3, @"Message"));
  Expect("without keys it selects", [Sel().string hasPrefix: @"1 here"]);
  [gFeed.ids insertObject: @99 atIndex: 0];
  [List() insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: 0]];
  Expect("...and follows what's said to be put in", [Sel().string hasPrefix: @"1 here"]);
  [List() reloadData];
  Expect("...and a reload clears it", [Sel().string length] == 0);
}

static void Drawn(void)
{
  printf("     views used again\n");
  if (!Show(200, @"", @"")) return;
  Drag(After(1, @"Message "), After(3, @"Message"));
  int one = Red(1), two = Red(2), three = Red(3);
  printf("     red: %d, %d, %d; above %d, below %d\n", one, two, three, Red(0), Red(4));
  Expect("the ends are highlighted in part, a row between whole, the others not", one > 50 && three > 50 && two > one && two > three && Red(0) == 0 && Red(4) == 0);
  To(2000);
  int any = 0;
  NSIndexSet *built = [List() realizedIndexes];
  for (NSUInteger i = [built firstIndex]; i != NSNotFound; i = [built indexGreaterThanIndex: i]) any += MAX(0, Red(i));
  Expect("their views, used for other rows, show none of it", any == 0 && [List() viewForItemAtIndex: 2] == nil);
  To(0);
  printf("     red: %d, %d, %d; above %d, below %d\n", Red(1), Red(2), Red(3), Red(0), Red(4));
  Expect("scrolled back: as it was", abs(Red(1) - one) < 10 && abs(Red(2) - two) < 10 && abs(Red(3) - three) < 10 && Red(0) == 0 && Red(4) == 0);
}

static void Keys(void)
{
  printf("     the keys\n");
  if (!Show(100000, @"", @"")) return;
  TRVirtualBox *list = List();
  Drag(After(0, @"Message "), After(0, @"Message 0"));
  int built = gFeed.built;
  [NSApp sendAction: @selector(selectAll:) to: nil from: nil];
  Expect("Select All in 100,000 rows builds none and asks for no text", gFeed.built == built && gFeed.asked == 0);
  [[NSPasteboard generalPasteboard] declareTypes: @[ NSStringPboardType ] owner: nil];
  [NSApp sendAction: @selector(copy:) to: nil from: nil];
  NSArray *lines = [[[NSPasteboard generalPasteboard] stringForType: NSStringPboardType] componentsSeparatedByString: @"\n"];
  printf("     %lu lines, %d asked, %d built\n", (unsigned long)[lines count], gFeed.asked, gFeed.built - built);
  Expect("Copy has them all, and builds none: each that isn't built is asked for once",
         [lines count] == 100000 && [[lines lastObject] isEqualToString: @"Message 99999 here"] && gFeed.built == built && gFeed.asked < 100000 && gFeed.asked > 99900);

  if (!Show(60, @"", @"")) return;
  list = List();
  Drag(After(1, @"Message "), After(1, @"Message 1"));
  Is("a drag in a row", Sel().string, @"1");
  for (int i = 0; i < 6; i++) Key(NSRightArrowFunctionKey, NSShiftKeyMask);
  Is("Shift and Right: to the start of the next row, so nothing of it", Sel().string, @"1 here");
  Key(NSRightArrowFunctionKey, NSShiftKeyMask);
  Is("...and its first letter", Sel().string, @"1 here\nM");
  for (int i = 0; i < 30; i++) Key(NSDownArrowFunctionKey, NSShiftKeyMask);
  lines = [Sel().string componentsSeparatedByString: @"\n"];
  printf("     %lu rows, showing %s\n", (unsigned long)[lines count], [NSStringFromRange([list visibleRange]) UTF8String]);
  Expect("Down through rows that weren't built, and they're scrolled into sight", [lines count] == 32 && NSLocationInRange(32, [list visibleRange]));
  for (int i = 0; i < 32; i++) Key(NSUpArrowFunctionKey, NSShiftKeyMask);
  Expect("Up again, past where it began: turned round", [[[Sel().string componentsSeparatedByString: @"\n"] lastObject] isEqualToString: @"Message "] && NSLocationInRange(0, [list visibleRange]));
  To(600);
  CGFloat y = [list trellisScrollOffset].y;
  NSString *was = Sel().string;
  Key(NSDownArrowFunctionKey, 0);
  Expect("arrows without Shift leave it be", [Sel().string isEqualToString: was] && [list trellisScrollOffset].y >= y);
  Key(NSRightArrowFunctionKey, NSShiftKeyMask);
  Expect("a key with its end out of sight brings that back", NSLocationInRange(0, [list visibleRange]));
}

static void Others(void)
{
  printf("     rows with an action, and items=\n");
  if (!Show(50, @" action=\"press:\" a11y-label=\"Message\"", @"")) return;
  gOwner.pressed = 0;
  Click(After(2, @"Message"), 1, 0);
  Expect("a click on a row is the row's", gOwner.pressed == 1 && [Sel().string length] == 0);
  Drag(After(2, @"Message "), After(3, @"Message"));
  Is("moved: it selects, and the action isn't sent", Sel().string, @"2 here\nMessage");
  Expect("...", gOwner.pressed == 1);

  if (!Show(200, @"", @"")) return;
  gFeed.silent = YES;
  List().dataSource = gFeed;
  Turn();
  Drag(After(1, @"Message "), After(1, @"Message 1"));
  [Sel() selectAll];
  NSArray *all = Sel().items;
  TRSelectedItem *far = all[150];
  Expect("a data source that doesn't say: the rows that aren't built are there, whole, with no texts",
         [all count] == 200 && far.index == 150 && [far.key isEqual: @150] && far.isWhole && [far.texts count] == 0);
  Expect("...and not in the plain text", [[Sel().string componentsSeparatedByString: @"\n"] count] < 60);

  NSMutableArray *people = [NSMutableArray array];
  for (int i = 0; i < 120; i++) { Person *p = [Person new]; p.name = [NSString stringWithFormat: @"Name %d", i]; p.says = @"hello"; [people addObject: p]; }
  gOwner.people = people;
  if (!Load(@"<virtual id=\"list\" no-outlet=\"yes\" text-selection=\"yes\" items=\"people\" key=\"name\" template=\"p\" style=\"flex: none; height: 120px; width: 300px\">"
             "<template id=\"p\"><row style=\"gap: 20px\"><label bind=\"name\"/><label bind=\"says\"/></row></template></virtual>", gOwner)) { Expect("loads", NO); return; }
  Turn();
  NSView *row = [List() viewForItemAtIndex: 60];
  [Sel() selectAll];
  NSArray *lines = [Sel().string componentsSeparatedByString: @"\n"];
  Expect("items=: rows that aren't built are read too, side by side with a space",
         row == nil && [lines count] == 120 && [lines[60] isEqualToString: @"Name 60 hello"] && [[lines lastObject] isEqualToString: @"Name 119 hello"]);
  [gRoot layoutTrellis];
  Expect("...and the rows that are built show what they did", [[(NSTextField *)[[[List() viewForItemAtIndex: 1] subviews] firstObject] stringValue] isEqualToString: @"Name 1"]);
}

static void Refused(void)
{
  struct { NSString *src, *says; } bad[] = {
    { @"<virtual text-selection=\"yes\" selection=\"single\"><template id=\"t\"><list-row title=\"a\"/></template></virtual>", @"text-selection= or selection=, not both" },
    { @"<virtual text-selection=\"yes\" axis=\"horizontal\"><template id=\"t\"><label>a</label></template></virtual>", @"can't have text-selection" },
  };
  for (size_t i = 0; i < sizeof bad / sizeof *bad; i++)
    {
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column>%@</column>", bad[i].src] name: @"bad.trellis" error: &err];
      TRBoxView *v = d ? [TRLoader loadDocument: d owner: gOwner options: nil error: &err] : nil;
      Expect([[@"refused: " stringByAppendingString: bad[i].says] UTF8String], v == nil && [[err localizedDescription] rangeOfString: bad[i].says].location != NSNotFound);
    }
}

int main(void)
{
  @autoreleasepool
    {
      setvbuf(stdout, NULL, _IOLBF, 0);
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 420, 300) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      gOwner = [Owner new];
      [gWin setDelegate: (id)gOwner];   /* a <template>'s actions go up the responder chain */
      Dragging();
      Changing();
      Drawn();
      Keys();
      Others();
      Refused();
      [gWin close];
      printf("LISTTEXT %s\n", failed ? "FAIL" : "OK");
    }
  return failed;
}
