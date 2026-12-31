/* Coalesced updates (0.15, headless):
   - a load styles each view once, with its first bind-class= and
     bind-var= values, also an <if>'s content;
   - the changes of a turn restyle each view once, one under another that
     is restyled anyway not again; on and off in a turn does nothing;
   - +applyPendingBindings does it at once;
   - a row is styled once more when it's filled, whatever changed in it;
   - a value that doesn't parse is left out alone, at load, in an <if>
     and later; one meant for an item that has gone isn't used;
   - a layout or a draw in the same turn has the changes;
   - a value that is nil at first leaves the stylesheet's, without a word.
   Prints COALESCE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

extern NSUInteger gTRRestyled;   /* TRLoader.m */

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic) BOOL on, wide, tall;
@property (nonatomic, copy) NSString *w, *h;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static CGFloat Wd(NSView *r, NSString *i) { return NSWidth([[TRLoader viewWithIdentifier: i inView: r] frame]); }
static CGFloat Ht(NSView *r, NSString *i) { return NSHeight([[TRLoader viewWithIdentifier: i inView: r] frame]); }
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }

static NSString *const kStyle = @"<style> .r { width: 50px; height: var(--h, 10px); flex: none; } .wide { width: 90px; } "
  @".wide .in { width: 33px; } .tall { height: 44px; } .v { width: var(--w, 20px); height: var(--h, 10px); flex: none; } "
  @".in { width: 12px; height: var(--h, 5px); flex: none; } </style>";

static TRBoxView *Load(NSString *body, id m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column style=\"align-items: flex-start\">%@</column>%@", body, kStyle]
                                                        name: @"c.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  gTRRestyled = 0;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
  if (b == nil) printf("     (%s)\n", [[err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 400, 400)];
  [b layoutTrellis];
  return b;
}

/* The pixel in the middle of the left half. */
static NSColor *Drawing(NSView *v)
{
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  return [[rep colorAtX: [rep pixelsWide] / 4 y: [rep pixelsHigh] / 2] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}
static BOOL Red(NSColor *c) { return [c redComponent] > 0.8 && [c greenComponent] < 0.2 && [c blueComponent] < 0.2; }
static BOOL Blue(NSColor *c) { return [c blueComponent] > 0.8 && [c greenComponent] < 0.2 && [c redComponent] < 0.2; }

static int gDrawnRed = 0;
@interface Probe : NSView
@end
@implementation Probe
- (void)drawRect:(NSRect)r { (void)r; if (NSWidth([[self superview] frame]) > 390) gDrawnRed++; }
@end

static void Drawn(void)
{
  Model *m = [Model new];
  NSString *src = @"<row id=\"p\" class=\"p\" bind-class=\"hot: on\"><view type=\"Probe\" style=\"width: 5px; height: 5px\"/></row>"
                  @"<style> .p { width: 380px; height: 400px; background-color: #0000ff; } .p.hot { width: 400px; background-color: #ff0000; } </style>";
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"d" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column>%@</column>%@",
      [src substringToIndex: [src rangeOfString: @"<style>"].location], [src substringFromIndex: [src rangeOfString: @"<style>"].location]] name: @"d" error: &err]
                                      owner: nil options: o error: &err] : nil;
  if (b == nil) { printf("     (%s)\n", [[err localizedDescription] UTF8String]); Expect("the drawing loads", NO); return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 400) styleMask: NSBorderlessWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w orderFront: nil];
  Turn();
  Expect("drawn as it is", Blue(Drawing(b)));
  m.on = YES;
  Expect("a class changed, a picture taken in the same turn has it", Red(Drawing(b)));
  Turn();
  Expect("...and still has it", Red(Drawing(b)));
  m.on = NO;
  [w displayIfNeeded];
  gDrawnRed = 0;
  m.on = YES;
  [w displayIfNeeded];
  Expect("the window's own draw too", gDrawnRed > 0);
  m.on = NO;
  [b layoutTrellis];
  Expect("and a layout", Near(Wd(b, @"p"), 380));
  [w close];
}

@interface Half : Model
@property (nonatomic, strong) Model *child;
@end
@implementation Half
@end

static NSMutableString *gLog;
#ifdef GNUSTEP
static void Collect(NSString *s) { [gLog appendString: s]; }
#endif

static void NilAtFirst(void)
{
  Half *m = [Half new];
  gLog = [NSMutableString string];
#ifdef GNUSTEP
  NSLog_printf_handler *was = _NSLog_printf_handler;   /* GNUstep's hook; Cocoa has none */
  _NSLog_printf_handler = Collect;
#endif
  TRBoxView *b = Load(@"<box id=\"v\" class=\"v\" bind-var=\"--w: child.w; --h: h\" bind-class=\"tall: child.tall; wide: !child.on\"/>", m);
  Turn();
#ifdef GNUSTEP
  _NSLog_printf_handler = was;
#endif
  Expect("nil at first: the stylesheet's own values", Near(Wd(b, @"v"), 20) && Near(Ht(b, @"v"), 44) == NO && Near(Ht(b, @"v"), 10));
  if ([gLog length]) printf("     logged: %s\n", [gLog UTF8String]);
  Expect("...with nothing logged", [gLog length] == 0);
  Model *c = [Model new];
  c.w = @"66px";
  m.child = c;
  m.h = @"23px";
  Turn();
  [b layoutTrellis];
  Expect("...and it follows when there is one", Near(Wd(b, @"v"), 66) && Near(Ht(b, @"v"), 23));
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    Model *m = [Model new];
    m.wide = YES; m.on = YES; m.w = @"70px"; m.h = @"30px";
    TRBoxView *b = Load(@"<row id=\"r\" class=\"r\" bind-class=\"wide: wide; tall: tall\"><box id=\"in\" class=\"in\"/></row>"
                        @"<box id=\"v\" class=\"v\" bind-var=\"--w: w; --h: h\"/>"
                        @"<if test=\"on\"><row id=\"i\" class=\"r\" bind-class=\"wide: wide\" bind-var=\"--h: h\"><box id=\"iin\" class=\"in\"/></row></if>", m);
    Expect("a load has the first values", Near(Wd(b, @"r"), 90) && Near(Wd(b, @"in"), 33) && Near(Wd(b, @"v"), 70) && Near(Ht(b, @"v"), 30));
    Expect("...in an <if> too", Near(Wd(b, @"i"), 90) && Near(Ht(b, @"i"), 30) && Near(Wd(b, @"iin"), 33) && Near(Ht(b, @"iin"), 30));
    if (gTRRestyled) printf("     %lu restyled\n", (unsigned long)gTRRestyled);
    Expect("...and styles nothing twice", gTRRestyled == 0);

    gTRRestyled = 0;
    m.wide = NO; m.tall = YES;
    Expect("a class waits for the end of the turn", gTRRestyled == 0);
    m.wide = YES; m.tall = NO;
    Turn();
    Expect("there and back in a turn is nothing", gTRRestyled == 0);
    m.wide = NO; m.tall = YES; m.h = @"25px"; m.w = @"60px";
    Turn();
    [b layoutTrellis];
    if (gTRRestyled != 5) printf("     %lu restyled\n", (unsigned long)gTRRestyled);
    Expect("four changes style each of the five views once", gTRRestyled == 5);
    Expect("...with the last values", Near(Wd(b, @"r"), 50) && Near(Ht(b, @"r"), 44) && Near(Wd(b, @"in"), 12)
           && Near(Wd(b, @"v"), 60) && Near(Ht(b, @"i"), 25) && Near(Ht(b, @"iin"), 25));

    gTRRestyled = 0;
    m.wide = YES; m.on = NO;
    [TRLoader applyPendingBindings];
    [b layoutTrellis];
    Expect("applyPendingBindings: at once", Near(Wd(b, @"r"), 90) && [TRLoader viewWithIdentifier: @"i" inView: b] == nil);
    NSUInteger n = gTRRestyled;
    Turn();
    Expect("...and not again later", gTRRestyled == n);
    m.wide = NO; m.h = @"21px"; m.on = YES;
    Turn();
    [b layoutTrellis];
    Expect("an <if> built again has the values of now", Near(Wd(b, @"i"), 50) && Near(Ht(b, @"i"), 21) && Near(Wd(b, @"iin"), 12));
    m.on = NO; Turn();
    m.h = nil; m.on = YES; Turn();
    [b layoutTrellis];
    Expect("...none, if there is none now", Near(Ht(b, @"i"), 10) && Near(Ht(b, @"iin"), 5));

    m = [Model new];   /* the box before is still there, and follows the old one */
    b = Load(@"<row id=\"out\" class=\"r\" bind-class=\"wide: wide\"><row id=\"mid\" class=\"r in\" bind-class=\"tall: tall\"><box id=\"v\" class=\"v\" bind-var=\"--w: w\"/></row></row>", m);
    gTRRestyled = 0;
    m.wide = !m.wide; m.tall = !m.tall; m.w = @"61px";
    Turn();
    [b layoutTrellis];
    if (gTRRestyled != 3) printf("     %lu restyled\n", (unsigned long)gTRRestyled);
    Expect("changes one under another: once each", gTRRestyled == 3 && Near(Wd(b, @"v"), 61));

    Drawn();
    NilAtFirst();

    /* A value that doesn't parse. */
    m = [Model new];
    m.w = @"blue-ish 7"; m.h = @"31px"; m.on = YES;
    b = Load(@"<box id=\"v\" class=\"v\" bind-var=\"--w: w; --h: h\"/><box id=\"o\" class=\"v\" bind-var=\"--h: h\"/>"
             @"<if test=\"on\"><box id=\"i\" class=\"v\" bind-var=\"--w: w; --h: h\"/><box id=\"j\" class=\"v\" bind-var=\"--h: h\"/></if>", m);
    Expect("a bad value at load is left out", b && Near(Wd(b, @"v"), 20) && Near(Wd(b, @"i"), 20));
    Expect("...the good ones stay", Near(Ht(b, @"v"), 31) && Near(Ht(b, @"o"), 31) && Near(Ht(b, @"i"), 31) && Near(Ht(b, @"j"), 31));
    m.w = @"44px"; Turn(); [b layoutTrellis];
    Expect("...and a good one after it is used", Near(Wd(b, @"v"), 44) && Near(Wd(b, @"i"), 44));
    m.w = @"red green"; m.h = @"32px"; Turn(); [b layoutTrellis];
    Expect("a bad one later too", Near(Wd(b, @"v"), 20) && Near(Ht(b, @"v"), 32) && Near(Ht(b, @"j"), 32));

    /* Rows. */
    NSMutableArray *items = [NSMutableArray array];
    for (int i = 0; i < 6; i++) { Model *x = [Model new]; x.wide = x.tall = YES; x.w = @"15px"; x.h = @"16px"; [items addObject: x]; }
    m.items = items;
    b = Load(@"<each items=\"items\"><row class=\"r\" bind-class=\"wide: wide; tall: tall\" bind-var=\"--w: w; --h: h\">"
             @"<box class=\"v\" bind-var=\"--h: w\"/></row></each>", m);
    if (gTRRestyled != 12) printf("     %lu restyled\n", (unsigned long)gTRRestyled);
    Expect("a row's views are styled once more for its item", gTRRestyled == 12 && [[b subviews] count] == 6);

    /* The item changes, and in the same turn the row is another's. */
    b = Load(@"<each items=\"items\" key=\"on\"><row id=\"k\" class=\"r\" bind-class=\"wide: wide\" bind-var=\"--h: h\"/></each>", m);
    Model *one = [Model new], *two = [Model new];
    one.h = @"17px"; two.h = @"18px";
    m.items = @[ one ]; Turn();
    one.wide = YES; one.h = @"19px";
    m.items = @[ two ];
    Turn(); [b layoutTrellis];
    Expect("what was coming for an item that went isn't used", Near(Wd(b, @"k"), 50) && Near(Ht(b, @"k"), 18));
  }
  printf("%s\n", gFail ? "COALESCE FAIL" : "COALESCE OK");
  return gFail != 0;
}
