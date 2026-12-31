/* bind-var= (0.15, headless): custom properties from the data context.
   - a number, a string or a colour reaches var() on the element and
     inside it; nil gives the stylesheet's own value back;
   - changes in one turn restyle once; only what var() styles is touched;
   - a value with more in it than a value, or one that doesn't parse where
     it's used, is dropped and the rest applied;
   - each row of a <virtual> has its own, reused and new rows too, and a
     page's reaches them all;
   - what can't be bound is a load error.
   Prints BINDVAR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic) double percent;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic, strong) id percent, tint, pad, wide;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) int reads;
@end
@implementation Model
- (id)wide { _reads++; return _wide; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static CGFloat W(NSView *r, NSString *i) { return NSWidth([V(r, i) frame]); }
static CGFloat H(NSView *r, NSString *i) { return NSHeight([V(r, i) frame]); }
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }

static TRBoxView *Load(NSString *src, id m, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"r.trellis" error: err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: err] : nil;
  [b setFrame: NSMakeRect(0, 0, 400, 400)];
  [b layoutTrellis];
  return b;
}

static void Settle(TRBoxView *b) { Turn(); [b layoutTrellis]; }

static NSString *const kPage =
  @"<column style=\"align-items: flex-start\">"
  @"<row id=\"track\" bind-var=\"--fill: percent; --tint: tint; --pad: pad\"><row id=\"bar\"/><label id=\"t\">t</label></row>"
  @"<row id=\"own\" bind-var=\"--w: wide\"/><row id=\"plain\"/></column>"
  @"<style>"
  @" #track { --fill: 10; height: 20px; width: 200px; align-items: flex-start; }"
  @" #bar { width: calc(var(--fill) * 1px); height: var(--pad, 8px); flex: none; }"
  @" #t { color: var(--tint, #00ff00); }"
  @" #own { width: var(--w, 30px); height: 10px; }"
  @" #plain { width: 44px; height: 10px; }"
  @"</style>";

static BOOL Colour(NSView *r, NSString *i, CGFloat red, CGFloat green)
{
#ifdef GNUSTEP
  NSColor *c = [[(NSTextField *)V(r, i) textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  /* CSS colours are sRGB; macOS's calibrated space is Generic RGB. */
  NSColor *c = [[(NSTextField *)V(r, i) textColor] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  BOOL ok = fabs([c redComponent] - red) < 0.02 && fabs([c greenComponent] - green) < 0.02;
  if (!ok) printf("     colour of %s: r %.3f g %.3f, want r %.3f g %.3f\n", [i UTF8String], [c redComponent], [c greenComponent], red, green);
  return ok;
}

static void Values(void)
{
  Model *m = [Model new];
  NSError *err = nil;
  TRBoxView *b = Load(kPage, m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("loads", NO); return; }
  printf("     bar %.1f x %.1f, own width %.1f\n", W(b, @"bar"), H(b, @"bar"), W(b, @"own"));
  Expect("nil: the stylesheet's value and the var() fallbacks", Near(W(b, @"bar"), 10) && Near(H(b, @"bar"), 8)
         && Colour(b, @"t", 0, 1) && Near(W(b, @"own"), 30));
  m.percent = @75;
#ifdef GNUSTEP
  m.tint = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
#else
  m.tint = [NSColor colorWithSRGBRed: 1 green: 0 blue: 0 alpha: 1];   /* read back in sRGB */
#endif
  m.pad = @"12px";
  m.wide = @"60px";
  Settle(b);
  Expect("a number is plain digits, in what's inside", Near(W(b, @"bar"), 75));
  Expect("a string is itself", Near(H(b, @"bar"), 12));
  Expect("a colour is a CSS colour", Colour(b, @"t", 1, 0));
  Expect("the element's own style too", Near(W(b, @"own"), 60));
  m.percent = @0.5;
  Settle(b);
  Expect("a fraction", Near(W(b, @"bar"), 0.5));
  m.percent = nil; m.tint = nil; m.pad = nil; m.wide = nil;
  Settle(b);
  Expect("nil gives the stylesheet's back", Near(W(b, @"bar"), 10) && Near(H(b, @"bar"), 8) && Colour(b, @"t", 0, 1)
         && Near(W(b, @"own"), 30));

  [b setStyleDeclarations: @"width: 99px" forSubview: V(b, @"plain")];
  m.reads = 0;
  for (int i = 0; i < 20; i++) m.wide = [NSString stringWithFormat: @"%dpx", 40 + i];
  Settle(b);
  Expect("twenty changes in a turn are read and styled once", Near(W(b, @"own"), 59) && m.reads == 1);
  Expect("a view no var() styles keeps what code set", Near(W(b, @"plain"), 99));

  for (NSString *bad in @[ @"60px; height: 90px", @"var(--tr-space-xl)", @"calc(1px + 80px)", @"URL(x)", @"a{b}", @"expression(1)" ])
    {
      m.wide = bad;
      m.percent = @33;
      Settle(b);
      Expect([[NSString stringWithFormat: @"\"%@\" is dropped", bad] UTF8String], Near(W(b, @"own"), 30) && Near(H(b, @"own"), 10));
    }
  m.pad = @"purple-ish";
  m.percent = @44;
  Settle(b);
  Expect("a value that doesn't parse there is dropped, the others applied", Near(H(b, @"bar"), 8) && Near(W(b, @"bar"), 44));
  m.pad = @"9px";
  Settle(b);
  Expect("...until a good one", Near(H(b, @"bar"), 9) && Near(W(b, @"bar"), 44));
  m.wide = @[ @1 ];
  Settle(b);
  Expect("an array isn't a value", Near(W(b, @"own"), 30));
}

static void Rows(void)
{
  Model *m = [Model new];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 200; i++) { Item *it = [Item new]; it.percent = i % 50; [items addObject: it]; }
  m.items = items;
  m.pad = @"14px";
  NSError *err = nil;
  TRBoxView *b = Load(@"<column style=\"align-items: stretch\" bind-var=\"--h: pad\">"
    @"<virtual id=\"list\" items=\"items\" template=\"t\" style=\"height: 200px\"><template id=\"t\">"
    @"<row class=\"r\" bind-var=\"--fill: percent\"><row id=\"bar\" class=\"bar\"/></row></template></virtual></column>"
    @"<style> .r { height: 20px; align-items: flex-start; } .bar { width: calc(var(--fill, 1) * 1px); height: var(--h, 5px); flex: none; } </style>", m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("rows load", NO); return; }
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"list");
  __block BOOL right = YES;
  __block int seen = 0;
  void (^check)(CGFloat) = ^(CGFloat h) {
    [vb updateVirtualContent];
    for (NSView *r in [vb visibleItemViews])
      {
        [(TRBoxView *)r layoutTrellisIfNeeded];
        NSInteger i = [vb indexOfItemView: r];
        seen++;
        if (!Near(W(r, @"bar"), [[m.items[i] valueForKey: @"percent"] doubleValue]) || !Near(H(r, @"bar"), h)) right = NO;
      }
  };
  check(14);
  Expect("each row has its item's, and the page's", right && seen > 3);
  for (int y = 0; y < 3600; y += 300)
    {
      [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: [vb contentView]];
      check(14);
    }
  Expect("...reused rows as well", right);
  m.pad = @"9px";
  Settle(b);
  check(9);
  Expect("the page's change reaches the rows shown", right);
  for (int y = 3600; y >= 0; y -= 300)
    {
      [[vb contentView] scrollToPoint: NSMakePoint(0, y)];
      [vb reflectScrolledClipView: [vb contentView]];
      check(9);
    }
  Expect("...and those built or reused later", right);
}

/* A list with no rows when the page changes: the rows built afterwards
   have the new styles. These rows bind nothing themselves. */
static void Refilled(void)
{
  Model *m = [Model new];
  m.items = @[ [Item new], [Item new] ];
  m.pad = @"14px";
  NSError *err = nil;
  TRBoxView *b = Load(@"<column style=\"align-items: stretch\" bind-var=\"--h: pad\">"
    @"<virtual id=\"list\" items=\"items\" template=\"t\" style=\"height: 200px\"><template id=\"t\">"
    @"<row class=\"r\"><row id=\"bar\" class=\"bar\"/></row></template></virtual></column>"
    @"<style> .r { height: 20px; align-items: flex-start; } .bar { width: 9px; height: var(--h, 5px); flex: none; } "
    @".low .bar { height: 3px; } </style>", m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("the plain list loads", NO); return; }
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"list");
  CGFloat (^height)(void) = ^{
    Settle(b);
    [vb updateVirtualContent];
    TRBoxView *r = (TRBoxView *)[vb viewForItemAtIndex: 1];
    [r layoutTrellisIfNeeded];
    return r ? H(r, @"bar") : (CGFloat)-1;
  };
  NSArray *items = m.items;
  Expect("a plain list has the page's value", Near(height(), 14));
  m.items = @[];
  Expect("...emptied", height() < 0);
  m.pad = @"17px";
  Settle(b);
  m.items = items;
  Expect("...and filled again, the page's new one", Near(height(), 17));
  m.items = @[];
  height();
  [b setTrellisClass: @"low" enabled: YES forSubview: b];
  m.items = items;
  Expect("a class set on the page meanwhile, too", Near(height(), 3));
}

/* Two hundred views change in one turn: all follow, together. */
static void Many(void)
{
  Model *m = [Model new];
  NSMutableString *s = [NSMutableString stringWithString: @"<column style=\"align-items: flex-start\">"];
  for (int i = 0; i < 200; i++) [s appendFormat: @"<row id=\"n%d\" class=\"n\" bind-var=\"--fill: percent\"/>", i];
  [s appendString: @"</column><style> .n { width: calc(var(--fill, 1) * 1px); height: 1px; flex: none; } </style>"];
  NSError *err = nil;
  TRBoxView *b = Load(s, m, &err);
  if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); Expect("200 views load", NO); return; }
  for (int i = 0; i <= 50; i++) m.percent = @(i);
  Settle(b);
  BOOL all = YES;
  for (int i = 0; i < 200; i++) if (!Near(W(b, [NSString stringWithFormat: @"n%d", i]), 50)) all = NO;
  Expect("200 views follow one turn's changes", all);
}

static void ExpectError(const char *what, NSString *body, NSString *want)
{
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column>\n%@\n</column>", body], [Model new], &err);
  NSString *msg = [err localizedDescription] ?: @"(loaded)";
  BOOL ok = b == nil && [msg rangeOfString: want].location != NSNotFound && [msg hasPrefix: @"r.trellis:2:"];
  if (!ok) printf("     got: %s\n", [msg UTF8String]);
  Expect(what, ok);
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    Values();
    Rows();
    Refilled();
    Many();
    ExpectError("a name without --", @"<row bind-var=\"fill: percent\"/>", @"isn't a custom property");
    ExpectError("a negated path", @"<row bind-var=\"--fill: !percent\"/>", @"takes a value");
    ExpectError("no path", @"<row bind-var=\"--fill\"/>", @"needs a key path");
    Model *m = [Model new];
    @autoreleasepool { NSError *e = nil; Load(kPage, m, &e); }
    m.percent = @5;
    @autoreleasepool { NSError *e = nil; Load(kPage, m, &e); m.percent = @6; }
    Turn();
    Expect("a change whose view has gone is harmless", YES);
  }
  printf("%s\n", gFail ? "BINDVAR FAIL" : "BINDVAR OK");
  return gFail != 0;
}
