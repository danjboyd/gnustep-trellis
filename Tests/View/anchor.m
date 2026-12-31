/* Anchor positioning in a window (0.17, headless): a callout by a button
   goes along when the window, the button or its own class changes, turns
   over when there's no room, comes in an <if>, and draws where it is.
   Prints ANCHORVIEW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRBoxView+Testing.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
@interface Model : NSObject
@property (nonatomic) BOOL open;
@end
@implementation Model
@end

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    NSError *err = nil;
    TRMarkupDocument *d = [TRMarkupDocument documentWithString:
      @"<column class=\"page\"><row id=\"top\" class=\"top\"/>"
      @"<row class=\"bar\"><row id=\"save\" class=\"save\"/></row>"
      @"<column class=\"layer\"><row id=\"badge\" class=\"badge\"/></column>"
      @"<if test=\"open\"><row id=\"menu\" class=\"menu\"/></if></column>"
      @"<style>.page { align-items: stretch; } .top { height: 20px; flex-shrink: 0; } .tall { height: 100px; }"
      @" .bar { justify-content: flex-end; height: 30px; flex-shrink: 0; } .save { width: 80px; height: 30px; anchor-name: --save; }"
      @" .layer { position: absolute; left: 0; right: 0; top: 0; bottom: 0; }"
      @" .badge { position: absolute; width: 10px; height: 10px; background: #ff0000; top: calc(anchor(--save top) - 5px); left: calc(anchor(--save right) - 15px); }"
      @" .menu { position: absolute; width: 120px; height: 60px; position-anchor: --save; position-area: bottom span-left; position-try-fallbacks: flip-block; }"
      @" .left { position-area: left; }</style>" name: @"anchor" error: &err];
    Model *m = [Model new];
    TRLoadOptions *o = [TRLoadOptions new];
    o.dataContext = m;
    TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: o error: &err] : nil;
    if (b == nil) { printf("FAIL %s\n", [[err localizedDescription] UTF8String]); return 1; }
    NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
    [w setReleasedWhenClosed: NO];
    [w setContentView: b];
    [w orderFront: nil];
    [b layoutTrellis];
    BOOL (^at)(NSString *, double, double, double, double) = ^BOOL(NSString *name, double x, double y, double wd, double h) {
      NSView *v = [TRLoader viewWithIdentifier: name inView: b];
      NSRect r = v ? [b convertRect: [v bounds] fromView: v] : NSZeroRect;
      BOOL ok = v != nil && NSEqualRects(r, NSMakeRect(x, y, wd, h));
      if (!ok) printf("     %s: %s\n", [name UTF8String], [NSStringFromRect(r) UTF8String]);
      return ok;
    };
    Expect("a badge on the button's corner", at(@"badge", 385, 15, 10, 10));
    NSBitmapImageRep *rep = [b bitmapImageRepForCachingDisplayInRect: [b bounds]];
    [b cacheDisplayInRect: [b bounds] toBitmapImageRep: rep];
    double k = [rep pixelsWide] / 400.0;
    NSColor *c = [[rep colorAtX: (NSInteger)(390 * k) y: (NSInteger)(20 * k)] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
    Expect("...drawn there", [c redComponent] > 0.9 && [c greenComponent] < 0.1);
    [w setContentSize: NSMakeSize(500, 300)];
    [b layoutTrellis];
    Expect("the window is wider: it goes along", at(@"badge", 485, 15, 10, 10));
    m.open = YES;
    [TRLoader viewWithIdentifier: @"menu" inView: b];
    [b layoutTrellis];
    Expect("a menu an <if> brings is under the button, right edges together", at(@"menu", 380, 50, 120, 60));
    TRBoxView *top = (TRBoxView *)[TRLoader viewWithIdentifier: @"top" inView: b];
    [(TRBoxView *)[top superview] setTrellisClass: @"tall" enabled: YES forSubview: top];
    [b layoutTrellis];
    Expect("what's above the button grows: both go along", at(@"badge", 485, 95, 10, 10) && at(@"menu", 380, 130, 120, 60));
    [w setContentSize: NSMakeSize(500, 170)];
    [b layoutTrellis];
    Expect("no room under it: over it", at(@"menu", 380, 40, 120, 60));
    TRBoxView *menu = (TRBoxView *)[TRLoader viewWithIdentifier: @"menu" inView: b];
    [(TRBoxView *)[menu superview] setTrellisClass: @"left" enabled: YES forSubview: menu];
    [b layoutTrellis];
    Expect("a class with another position-area", at(@"menu", 300, 85, 120, 60));
    [(TRBoxView *)[menu superview] setTrellisClass: @"left" enabled: NO forSubview: menu];
    [w setContentSize: NSMakeSize(500, 300)];
    [b layoutTrellis];
    Expect("...and without it again", at(@"menu", 380, 130, 120, 60));
    m.open = NO;
    [b layoutTrellis];
    Expect("closed", [TRLoader viewWithIdentifier: @"menu" inView: b] == nil);
    [w close];
  }
  printf("%s\n", gFail ? "ANCHORVIEW FAIL" : "ANCHORVIEW OK");
  return gFail != 0;
}
