/* layout-action= (0.17, headless): the owner hears of an element's frame
   once at first, when a layout changes it, and when it shows again with
   another; once a turn, after the layout, with a glide's final frame;
   what the action changes is laid out in the same turn; one that keeps
   changing itself ends, and is logged once; an owner that's gone gets
   nothing. Prints LAYOUTACTION OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"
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

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

@interface Owner : NSObject
{
@public
  NSMutableArray *seen;       /* identifiers, in order */
  NSRect last;
  BOOL inLayout;
  __weak NSView *follower;
  int chases;
}
@end
@implementation Owner
- (instancetype)init { if ((self = [super init])) seen = [NSMutableArray array]; return self; }
- (void)placed:(NSView *)v
{
  TRNode *n = [(TRBoxView *)[v superview] nodeForSubview: v];
  [seen addObject: n.identifier ?: @"-"];
  last = NSMakeRect(n.layoutFrame.x, n.layoutFrame.y, n.layoutFrame.width, n.layoutFrame.height);
  NSView *f = follower;
  if (f) [(TRBoxView *)[f superview] setStyleDeclarations: [NSString stringWithFormat: @"height: %gpx", last.size.width / 10] forSubview: f];
}
- (void)rooted:(NSView *)v { [seen addObject: @"root"]; }
/* As a modal panel would: the run loop, from inside the action. */
- (void)modal:(NSView *)v
{
  [(TRBoxView *)[v superview] setStyleDeclarations: @"height: 33px" forSubview: V(v.superview, @"other")];
  [(TRBoxView *)[v superview] layoutTrellisIfNeeded];
  Turns();
  chases = (int)[seen count];
}
- (void)chase:(NSView *)v
{
  chases++;
  [(TRBoxView *)[v superview] setStyleDeclarations: [NSString stringWithFormat: @"height: %gpx", NSHeight([v frame]) + 5] forSubview: v];
}
@end

static NSWindow *w;
static TRBoxView *Make(NSString *markup, id owner, Model *m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"la" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: owner options: o error: &err] : nil;
  if (b == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return nil; }
  [TRBoxView setAnimationTimeOverride: @100];
  w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  [b layoutTrellis];
  return b;
}
static NSUInteger Count(Owner *o, NSString *i) { NSUInteger n = 0; for (NSString *s in o->seen) n += [s isEqualToString: i]; return n; }

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    [TRBoxView setReducesMotionOverride: @NO];
    Owner *o = [Owner new];
    TRBoxView *b = Make(@"<column layout-action=\"rooted:\"><row id=\"a\" no-outlet=\"yes\" class=\"a\" layout-action=\"placed:\"/><row id=\"c\" no-outlet=\"yes\" class=\"c\"/>"
                        @"<label id=\"l\" no-outlet=\"yes\" layout-action=\"placed:\">Text</label></column>"
                        @"<style>.a { height: 20px; } .c { height: 10px; } .tall { height: 50px; } .slow { transition: height 1s linear; }</style>", o, nil);
    if (b == nil) return 1;
    Expect("not from inside the layout", [o->seen count] == 0);
    Turns();
    Expect("once each at first: a box, a control, the outermost", Count(o, @"a") == 1 && Count(o, @"l") == 1 && Count(o, @"root") == 1 && [o->seen count] == 3);
    [o->seen removeAllObjects];
    [b layoutTrellis];
    Turns();
    Expect("a layout that changes nothing: nothing", [o->seen count] == 0);
    [w setContentSize: NSMakeSize(500, 300)];
    [b layoutTrellis];
    [w setContentSize: NSMakeSize(600, 300)];
    [b layoutTrellis];
    Turns();
    Expect("two resizes in a turn: one message, with the last", Count(o, @"a") == 1 && Count(o, @"root") == 1 && Count(o, @"l") == 1);
    [o->seen removeAllObjects];
    [w setContentSize: NSMakeSize(500, 300)];
    [b layoutTrellis];
    [w setContentSize: NSMakeSize(600, 300)];
    [b layoutTrellis];
    Turns();
    Expect("there and back in a turn: none", [o->seen count] == 0);

    NSView *a = V(b, @"a"), *c = V(b, @"c"), *l = V(b, @"l");
    [b setTrellisClass: @"tall" enabled: YES forSubview: c];
    Turns();
    Expect("one that's only moved hears too", Count(o, @"l") == 1 && Count(o, @"a") == 0 && o->last.origin.y == 70);
    [o->seen removeAllObjects];
    [b setStyleDeclarations: @"display: none" forSubview: l];
    [b setTrellisClass: @"tall" enabled: NO forSubview: c];
    Turns();
    Expect("hidden: nothing", [o->seen count] == 0);
    [b setStyleDeclarations: @"display: flex" forSubview: l];
    Turns();
    Expect("shown again somewhere else: it hears", Count(o, @"l") == 1 && o->last.origin.y == 30);
    [o->seen removeAllObjects];

    [b setTrellisClass: @"slow" enabled: YES forSubview: a];
    Turns();
    [b setTrellisClass: @"tall" enabled: YES forSubview: a];
    [b layoutTrellisIfNeeded];
    Turns();
    Expect("a glide: one message, with the final frame", Count(o, @"a") == 1 && NSHeight([a frame]) == 20 && Count(o, @"l") == 1 && o->last.origin.y == 60);
    [TRBoxView setAnimationTimeOverride: @101.5];
    [b stepLayoutAnimation];
    Turns();
    Expect("...and none on the way or at the end", [o->seen count] == 2 && NSHeight([a frame]) == 50);
    [b setTrellisClass: @"slow" enabled: NO forSubview: a];
    Turns();
    [o->seen removeAllObjects];

    /* The action sizes a neighbour, which moves the label below. */
    o->follower = c;
    [w setContentSize: NSMakeSize(400, 300)];
    [b layoutTrellis];
    Turn();
    Expect("what the action changes is laid out in the same turn", NSHeight([c frame]) == 40 && NSMinY([l frame]) == 90);
    Expect("...and who moved by it hears, then it's over", Count(o, @"a") == 1 && Count(o, @"l") == 2);
    Turns();
    Expect("...with nothing after it", [o->seen count] == 4);
    o->follower = nil;
    [w close];

    /* It changes its own frame each time. */
    char path[] = "/tmp/layout-action-XXXXXX";
    int fd = mkstemp(path), err = dup(2);
    dup2(fd, 2);
    b = Make(@"<column><row id=\"loop\" no-outlet=\"yes\" style=\"height: 20px\" layout-action=\"chase:\"/></column>", o, nil);
    for (int i = 0; i < 4; i++) Turns();
    int chases = o->chases;
    double h = NSHeight([V(b, @"loop") frame]);
    [w setContentSize: NSMakeSize(300, 300)];
    [b layoutTrellis];
    for (int i = 0; i < 4; i++) Turns();
    fflush(stderr);
    dup2(err, 2);
    NSString *log = [NSString stringWithContentsOfFile: @(path) encoding: NSUTF8StringEncoding error: NULL];
    close(fd);
    unlink(path);
    Expect("one that keeps changing itself: 4 rounds, laid out as it last said", chases == 4 && h == 40);
    Expect("...4 more when something else changes it", o->chases == 8);
    Expect("...logged once, by name", [[log componentsSeparatedByString: @"layout-action chase: on loop"] count] == 2);
    [w close];

    Owner *mo = [Owner new];
    b = Make(@"<column><row id=\"m\" no-outlet=\"yes\" style=\"height: 5px\" layout-action=\"modal:\"/><row id=\"other\" no-outlet=\"yes\" style=\"height: 5px\" layout-action=\"placed:\"/></column>", mo, nil);
    Turns();
    Expect("a modal panel in an action doesn't keep the others waiting", mo->chases > 0 && Count(mo, @"other") >= 1 && mo->last.size.height == 33);
    [w close];

    /* Rows of an <each>, and an owner that goes. */
    Model *m = [Model new];
    m.rows = @[ @1, @2, @3 ];
    __weak Owner *weak = nil;
    @autoreleasepool {
      Owner *gone = [Owner new];
      weak = gone;
      b = Make(@"<column><each items=\"rows\"><row style=\"height: 10px\" layout-action=\"placed:\"/></each></column>", gone, m);
      Turns();
      Expect("each row of an <each>", [gone->seen count] == 3);
      [gone->seen removeAllObjects];
      m.rows = @[ @1, @2, @3, @4 ];
      Turns();
      Expect("...and a new one alone", [gone->seen count] == 1);
    }
    [o->seen removeAllObjects];
    [NSApp setDelegate: (id)o];   /* in the responder chain, with the same method */
    [w setContentSize: NSMakeSize(300, 300)];
    [b layoutTrellis];
    Turns();
    [NSApp setDelegate: nil];
    Expect("the owner has gone (nothing keeps it): no message to anyone", weak == nil && [o->seen count] == 0);
    [w close];

    NSError *e = nil;
    TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column layout-action=\"missing:\"/>" name: @"bad" error: &e];
    Expect("a method the owner hasn't: a load error", d != nil && [TRLoader loadDocument: d owner: o error: &e] == nil && [[e localizedDescription] rangeOfString: @"layout-action 'missing:'"].location != NSNotFound);
    [TRBoxView setAnimationTimeOverride: nil];
  }
  printf("%s\n", gFail ? "LAYOUTACTION FAIL" : "LAYOUTACTION OK");
  return gFail != 0;
}
