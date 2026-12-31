/* scroll-action= and where a scroll is (0.17, headless): the owner hears
   when a <scroll> or a <virtual> is scrolled, by the user or by code, when
   what shows or the whole content has another size, once a turn and once at
   first; the offset is from the leading edge; a place is found and gone to
   by id. Prints SCROLLACTION OK. */
#import <AppKit/AppKit.h>
#import "TRScrolling.h"
#import "TRNode.h"
#include <unistd.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void) { [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]]; }
static void Turns(void) { for (int i = 0; i < 4; i++) Turn(); }
static id V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static BOOL Is(NSPoint p, double x, double y) { return fabs(p.x - x) < 0.01 && fabs(p.y - y) < 0.01; }

@interface Owner : NSObject <TRVirtualDataSource>
{
@public
  int count, rows;
  NSPoint last;
  BOOL chase, grow, growAlways;
  CGFloat drawn;   /* two's height when the turn's drawing would come */
  __weak NSScrollView *grown;
}
@end
@implementation Owner
- (void)scrolled:(NSScrollView *)s
{
  count++;
  last = s.trellisScrollOffset;
  if (chase) s.trellisScrollOffset = NSMakePoint(0, last.y + 10);
  if (growAlways)
    [((TRScrollBox *)s).contentBox setStyleDeclarations: [NSString stringWithFormat: @"height: %gpx", NSHeight([V(s, @"two") frame]) + 10] forSubview: V(s, @"two")];
  if (grow)
    {
      grow = NO;
      [((TRScrollBox *)s).contentBox setStyleDeclarations: @"height: 900px" forSubview: V(s, @"two")];
      grown = s;
      [[NSRunLoop currentRunLoop] performSelector: @selector(draw) target: self argument: nil order: 600000 modes: @[ NSDefaultRunLoopMode ]];
    }
}
- (void)draw { drawn = NSHeight([V(grown, @"two") frame]); }
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return rows; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i { }
@end

static NSWindow *w;
static TRBoxView *Make(NSString *markup, id owner)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"sa" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: owner error: &err] : nil;
  if (b == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  return b;
}
/* As the wheel, the scroller and the keys do it. */
static void UserScroll(NSScrollView *s, CGFloat y)
{
  NSClipView *c = [s contentView];
  [c scrollToPoint: NSMakePoint([c bounds].origin.x, y)];
  [s reflectScrolledClipView: c];
}
static NSString *LoadError(NSString *markup, id owner)
{
  NSError *e = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"bad" error: &e];
  return d && [TRLoader loadDocument: d owner: owner error: &e] == nil ? [e localizedDescription] : nil;
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    NSString *three = @"<column><scroll id=\"s\" no-outlet=\"yes\" %@ style=\"flex: 1\" scroll-action=\"scrolled:\">"
                      @"<column id=\"one\" no-outlet=\"yes\" style=\"height: 200px\"/><column id=\"two\" no-outlet=\"yes\" style=\"height: 500px\"/>"
                      @"<column id=\"three\" no-outlet=\"yes\" style=\"height: 100px\"><row id=\"in\" no-outlet=\"yes\" style=\"height: 10px; margin-top: 50px\"/></column></scroll></column>";
    Owner *o = [Owner new];
    TRBoxView *b = Make([NSString stringWithFormat: three, @""], o);
    if (b == nil) return 1;
    TRScrollBox *s = V(b, @"s");
    Expect("not from inside the layout", o->count == 0);
    Turns();
    Expect("once at first", o->count == 1 && Is(o->last, 0, 0));
    Expect("the furthest it goes", Is(s.trellisMaximumScrollOffset, 0, 500));
    o->count = 0;
    [b layoutTrellis];
    Turns();
    Expect("a layout that changes nothing: nothing", o->count == 0);
    UserScroll(s, 40);
    UserScroll(s, 60);
    Expect("not before the turn is over", o->count == 0);
    Turns();
    Expect("the user scrolls twice in a turn: one message, with the last", o->count == 1 && Is(o->last, 0, 60));
    o->count = 0;
    UserScroll(s, 90);
    UserScroll(s, 60);
    Turns();
    Expect("there and back in a turn: none", o->count == 0);
    s.trellisScrollOffset = NSMakePoint(0, 120);
    Turns();
    Expect("code scrolls: it hears too", o->count == 1 && Is(o->last, 0, 120));
    s.trellisScrollOffset = NSMakePoint(50, 9999);
    Expect("no further than the end", Is(s.trellisScrollOffset, 0, 500));
    s.trellisScrollOffset = NSMakePoint(-50, -9);
    Expect("...or the start", Is(s.trellisScrollOffset, 0, 0));
    Turns();
    o->count = 0;
    [s.contentBox setStyleDeclarations: @"height: 600px" forSubview: V(b, @"two")];
    s.trellisScrollOffset = NSMakePoint(0, 9999);
    Expect("what waits for a layout is laid out first", Is(s.trellisScrollOffset, 0, 600));
    s.trellisScrollOffset = NSZeroPoint;
    Turns();
    Expect("the content grows: it hears, at the same place", o->count == 1 && Is(o->last, 0, 0));
    o->count = 0;
    UserScroll(s, 600);
    Turns();
    [s.contentBox setStyleDeclarations: @"height: 500px" forSubview: V(b, @"two")];
    Turns();
    Expect("it shrinks under one at its end: the new end", o->count == 2 && Is(o->last, 0, 500));
    o->count = 0;
    [w setContentSize: NSMakeSize(400, 200)];
    [b layoutTrellis];
    Turns();
    Expect("what shows has another size", o->count == 1);
    [w setContentSize: NSMakeSize(400, 300)];
    [b layoutTrellis];
    Turns();

    /* By id. */
    NSArray *ids = @[ @"one", @"two", @"three" ];
    s.trellisScrollOffset = NSZeroPoint;
    Expect("the first at the top", [[s currentIdentifierAmong: ids] isEqual: @"one"]);
    s.trellisScrollOffset = NSMakePoint(0, 199);
    Expect("the next when it gets there", [[s currentIdentifierAmong: ids] isEqual: @"two"]);
    s.trellisScrollOffset = NSMakePoint(0, 190);
    Expect("...not sooner", [[s currentIdentifierAmong: ids] isEqual: @"one"]);
    s.trellisScrollOffset = NSMakePoint(0, 500);
    Expect("the last at the very end, though it never reaches the top", [[s currentIdentifierAmong: ids] isEqual: @"three"]);
    Expect("one that isn't there doesn't count", [[s currentIdentifierAmong: @[ @"two", @"nobody" ]] isEqual: @"two"] && [s currentIdentifierAmong: @[ @"nobody" ]] == nil);
    [s.contentBox setStyleDeclarations: @"display: none" forSubview: V(b, @"three")];
    [s.contentBox layoutTrellis];
    Expect("nor one that's hidden, or in what's hidden", [[s currentIdentifierAmong: ids] isEqual: @"two"] && ![s scrollToIdentifier: @"in" position: TRVirtualScrollPositionTop]);
    [s.contentBox setStyleDeclarations: @"display: flex" forSubview: V(b, @"three")];
    Expect("to the top", [s scrollToIdentifier: @"two" position: TRVirtualScrollPositionTop] && Is(s.trellisScrollOffset, 0, 200)
           && [[s currentIdentifierAmong: ids] isEqual: @"two"]);
    Expect("to the bottom, one further in", [s scrollToIdentifier: @"in" position: TRVirtualScrollPositionBottom] && Is(s.trellisScrollOffset, 0, 460));
    Expect("nearest, shown already: stays", [s scrollToIdentifier: @"in" position: TRVirtualScrollPositionNearest] && Is(s.trellisScrollOffset, 0, 460));
    s.trellisScrollOffset = NSZeroPoint;
    Expect("nearest, below", [s scrollToIdentifier: @"in" position: TRVirtualScrollPositionNearest] && Is(s.trellisScrollOffset, 0, 460));
    s.trellisScrollOffset = NSMakePoint(0, 300);
    Expect("nearest, above", [s scrollToIdentifier: @"one" position: TRVirtualScrollPositionNearest] && Is(s.trellisScrollOffset, 0, 0));
    Expect("to the middle", [s scrollToIdentifier: @"two" position: TRVirtualScrollPositionCenter] && Is(s.trellisScrollOffset, 0, 300));
    Expect("one that isn't there: NO", ![s scrollToIdentifier: @"nobody" position: TRVirtualScrollPositionTop] && Is(s.trellisScrollOffset, 0, 300));

    /* What an action changes in the content is laid out in its turn. */
    Turns();
    o->count = 0;
    o->grow = YES;
    UserScroll(s, 10);
    Turn();
    Expect("what the action changes is laid out in the same turn, and heard of", o->drawn == 900 && o->count == 2);
    [w close];

    /* It scrolls each time. */
    char path[] = "/tmp/scroll-action-XXXXXX";
    int fd = mkstemp(path), err = dup(2);
    dup2(fd, 2);
    o->count = 0;
    o->chase = YES;
    b = Make([NSString stringWithFormat: three, @""], o);
    for (int i = 0; i < 4; i++) Turns();
    int first = o->count;
    s = V(b, @"s");
    CGFloat y = s.trellisScrollOffset.y;
    UserScroll(s, 200);
    for (int i = 0; i < 4; i++) Turns();
    fflush(stderr);
    dup2(err, 2);
    NSString *log = [NSString stringWithContentsOfFile: @(path) encoding: NSUTF8StringEncoding error: NULL];
    close(fd);
    unlink(path);
    Expect("one that scrolls again each time: 4 rounds", first == 4 && y == 40);
    Expect("...4 more at the next scroll", o->count == 8);
    Expect("...logged once, by name", [[log componentsSeparatedByString: @"scroll-action scrolled: on s"] count] == 2);
    o->chase = NO;
    Turns();
    o->count = 0;
    o->growAlways = YES;
    UserScroll(s, 0);
    for (int i = 0; i < 4; i++) Turns();
    Expect("one that sizes the content each time: 4 rounds too", o->count == 4 && NSHeight([V(b, @"two") frame]) == 540);
    o->growAlways = NO;
    [w close];

    /* Following the end; hidden at first. */
    o->count = 0;
    b = Make([NSString stringWithFormat: three, @"follow=\"end\""], o);
    Turns();
    s = V(b, @"s");
    Expect("follow=end: at the end from the first", o->count == 1 && Is(o->last, 0, 500));
    [s.contentBox setStyleDeclarations: @"height: 600px" forSubview: V(b, @"two")];
    Turns();
    Expect("...one message for the growth and the scroll it makes", o->count == 2 && Is(o->last, 0, 600));
    s.trellisScrollOffset = NSMakePoint(0, 100);
    Expect("...set from code, it stops following", !s.atEnd);
    [w close];
    Turns();
    o->count = 0;
    b = Make([NSString stringWithFormat: three, @"hidden=\"yes\""], o);
    Turns();
    Expect("hidden, never laid out: nothing", o->count == 0);
    [b setHidden: NO forSubview: V(b, @"s")];
    Turns();
    Expect("...until it shows", o->count == 1);
    [b setHidden: YES forSubview: V(b, @"s")];
    [b layoutTrellis];
    ((NSScrollView *)V(b, @"s")).trellisScrollOffset = NSMakePoint(0, 70);
    Turns();
    Expect("...scrolled while hidden: when it shows again", o->count == 1);
    [b setHidden: NO forSubview: V(b, @"s")];
    Turns();
    Expect("...with where it is", o->count == 2 && Is(o->last, 0, 70));
    ((NSScrollView *)V(b, @"s")).trellisScrollOffset = NSMakePoint(0, 80);
    [b setHidden: YES forSubview: V(b, @"s")];
    [b layoutTrellis];
    Turns();
    Expect("...hidden before the turn is over: not then", o->count == 2);
    [w close];

    /* Sideways, right to left: from the right. */
    b = Make(@"<column dir=\"rtl\"><scroll id=\"s\" no-outlet=\"yes\" horizontal=\"auto\" style=\"flex: 1\" scroll-action=\"scrolled:\"><row>"
             @"<row id=\"a\" no-outlet=\"yes\" style=\"width: 500px; height: 20px; flex-shrink: 0\"/><row id=\"z\" no-outlet=\"yes\" style=\"width: 500px; height: 20px; flex-shrink: 0\"/></row></scroll></column>", o);
    s = V(b, @"s");
    CGFloat far = s.trellisMaximumScrollOffset.x;
    s.trellisScrollOffset = NSZeroPoint;
    Expect("right to left: 0 is the right end", far >= 600 && fabs(NSMaxX([[s contentView] bounds]) - NSWidth([s.contentBox frame])) < 0.01);
    s.trellisScrollOffset = NSMakePoint(30, 0);
    Expect("...30 is 30 to the left", Is(s.trellisScrollOffset, 30, 0) && fabs([[s contentView] bounds].origin.x - (far - 30)) < 0.01);
    [s scrollToIdentifier: @"z" position: TRVirtualScrollPositionNearest];
    Expect("...one wider than what shows: its right edge", Is(s.trellisScrollOffset, 500, 0));
    [w close];

    /* A <virtual>. */
    o->rows = 1000;
    Turns();
    o->count = 0;
    b = Make(@"<column><virtual id=\"v\" no-outlet=\"yes\" estimated-size=\"20\" style=\"flex: 1\" scroll-action=\"scrolled:\"><template id=\"r\"><row style=\"height: 20px\"/></template></virtual></column>", o);
    TRVirtualBox *v = V(b, @"v");
    v.dataSource = o;
    [v reloadData];
    Turns();
    Expect("a <virtual>: once at first", o->count == 1 && Is(v.trellisMaximumScrollOffset, 0, 19700));
    o->count = 0;
    UserScroll(v, 1000);
    Turns();
    Expect("...scrolled", o->count == 1 && Is(o->last, 0, 1000) && v.visibleRange.location == 50);
    v.trellisScrollOffset = NSMakePoint(0, 99999);
    Turns();
    Expect("...from code, to the end", o->count == 2 && Is(o->last, 0, 19700) && NSMaxRange(v.visibleRange) == 1000);
    o->rows = 1100;
    [v insertItemsAtIndexes: [NSIndexSet indexSetWithIndexesInRange: NSMakeRange(1000, 100)]];
    v.trellisScrollOffset = NSMakePoint(0, 99999);
    Turns();
    Expect("...with more rows", o->count == 3 && Is(o->last, 0, 21700));
    [w close];

    /* An owner that has gone. */
    __weak Owner *weak = nil;
    @autoreleasepool {
      Owner *gone = [Owner new];
      weak = gone;
      b = Make([NSString stringWithFormat: three, @""], gone);
      Turns();
    }
    o->count = 0;
    [NSApp setDelegate: (id)o];   /* in the responder chain, with the same method */
    UserScroll(V(b, @"s"), 50);
    Turns();
    [NSApp setDelegate: nil];
    Expect("the owner has gone (nothing keeps it): no message to anyone", weak == nil && o->count == 0);
    [w close];

    Expect("a method the owner hasn't: a load error", [LoadError(@"<column><scroll scroll-action=\"missing:\"/></column>", o) rangeOfString: @"scroll-action 'missing:'"].length > 0);
    Expect("on what doesn't scroll: a load error", [LoadError(@"<column scroll-action=\"scrolled:\"/>", o) rangeOfString: @"<column> has no scroll-action"].length > 0);
  }
  printf("%s\n", gFail ? "SCROLLACTION FAIL" : "SCROLLACTION OK");
  return gFail != 0;
}
