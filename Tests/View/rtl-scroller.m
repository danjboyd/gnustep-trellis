/* dir="rtl" puts the vertical scroller on the left (GNUstep's -tile puts
   it on the right whatever the direction): a <scroll> with the clip view
   beside it, one with a border and padding (the scroller inside them), a
   virtual list, and the scroller staying left after a resize. The same
   document ltr keeps the theme's side: the right in the Windows 95
   interface style (Adwaita's, WinUI's), the left in NeXT's (gnustep-gui's
   default), where rtl stays on the left too. GNUstep only (Cocoa mirrors
   by itself). Prints RTLSCROLL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

@interface Src : NSObject <TRVirtualDataSource>
@end
@implementation Src
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return 60; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)index
{
  (void)box;
  [(NSTextField *)view setStringValue: [NSString stringWithFormat: @"Row %ld", (long)index]];
}
@end

static NSString *Doc(NSString *dir)
{
  NSMutableString *rows = [NSMutableString string];
  for (int i = 0; i < 30; i++) [rows appendFormat: @"<label no-outlet=\"yes\">Entry %d</label>", i];
  return [NSString stringWithFormat:
    @"<row dir=\"%@\" style=\"gap: 8px; align-items: stretch\">"
    @"<scroll id=\"plain\" no-outlet=\"yes\" style=\"flex: 1; height: 120px\"><column>%@</column></scroll>"
    @"<scroll id=\"framed\" no-outlet=\"yes\" style=\"flex: 1; height: 120px; border: 1px solid #888; padding: 6px\">"
    @"<column>%@</column></scroll></row>", dir, rows, rows];
}

static void Report(const char *name, NSScrollView *s)
{
  printf("     %s: bounds %.0f wide, scroller x %.0f-%.0f, clip x %.0f-%.0f\n", name, NSWidth([s bounds]),
         NSMinX([[s verticalScroller] frame]), NSMaxX([[s verticalScroller] frame]),
         NSMinX([[s contentView] frame]), NSMaxX([[s contentView] frame]));
}

/* Scroller left of the clip view, both inside [lo, hi]. */
static BOOL OnLeft(NSScrollView *s, CGFloat lo, CGFloat hi)
{
  NSRect v = [[s verticalScroller] frame], c = [[s contentView] frame];
  return ![[s verticalScroller] isHidden] && fabs(NSMinX(v) - lo) < 0.5 && NSMinX(c) >= NSMaxX(v) - 0.5
         && fabs(NSMaxX(c) - hi) < 0.5;
}

static BOOL OnRight(NSScrollView *s, CGFloat lo, CGFloat hi)
{
  NSRect v = [[s verticalScroller] frame], c = [[s contentView] frame];
  return ![[s verticalScroller] isHidden] && fabs(NSMaxX(v) - hi) < 0.5 && NSMaxX(c) <= NSMinX(v) + 0.5
         && fabs(NSMinX(c) - lo) < 0.5;
}

static void PinScrollStyle(NSString *style)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
  vol[@"NSScrollViewInterfaceStyle"] = style;
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSUserDefaultsDidChangeNotification object: ud];
}

static BOOL Placed(NSScrollView *s, BOOL left, CGFloat lo, CGFloat hi)
{
  return left ? OnLeft(s, lo, hi) : OnRight(s, lo, hi);
}

static void Check(const char *style, const char *what, BOOL left, BOOL ok)
{
  Expect([[NSString stringWithFormat: @"%s, %s: scroller on the %s", style, what, left ? "left" : "right"] UTF8String], ok);
}

int main(void)
{
#ifndef GNUSTEP
  printf("RTLSCROLL SKIP (GNUstep only)\n");
  return 0;
#else
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      for (int pass = 0; pass < 2; pass++)
        {
          BOOL win95 = pass == 0;
          const char *st = win95 ? "Windows 95 style" : "NeXT style";
          PinScrollStyle(win95 ? @"NSWindows95InterfaceStyle" : @"NSNextStepInterfaceStyle");
        for (NSString *dir in @[@"rtl", @"ltr"])
          {
            BOOL rtl = [dir isEqualToString: @"rtl"];
            NSError *err = nil;
            TRMarkupDocument *doc = [TRMarkupDocument documentWithString: Doc(dir) name: @"rs.trellis" error: &err];
            TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
            if (!root) { printf("     load: %s\nRTLSCROLL FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 140) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
            [w setReleasedWhenClosed: NO];
            [w setContentView: root];
            [root setFrame: NSMakeRect(0, 0, 420, 140)];
            [root layoutTrellis];
            [w orderFront: nil];
            Turn();
            NSScrollView *plain = (NSScrollView *)[TRLoader viewWithIdentifier: @"plain" inView: root];
            NSScrollView *framed = (NSScrollView *)[TRLoader viewWithIdentifier: @"framed" inView: root];
            printf("     -- %s, %s\n", st, [dir UTF8String]);
            Report("plain", plain);
            Report("framed", framed);
            CGFloat pw = NSWidth([plain bounds]), fw = NSWidth([framed bounds]);
            BOOL left = rtl || !win95;
            Check(st, rtl ? "rtl <scroll>" : "ltr <scroll>", left, Placed(plain, left, 0, pw));
            Check(st, rtl ? "rtl framed <scroll> (inside border and padding)" : "ltr framed <scroll> (inside border and padding)",
                  left, Placed(framed, left, 7, fw - 7));
            /* A resize re-tiles. */
            [w setContentSize: NSMakeSize(520, 160)];
            [root setFrame: NSMakeRect(0, 0, 520, 160)];
            [root layoutTrellis];
            Turn();
            Report("plain resized", plain);
            pw = NSWidth([plain bounds]);
            Check(st, rtl ? "rtl after a resize" : "ltr after a resize", left, Placed(plain, left, 0, pw));
            [w orderOut: nil];
          }

        /* A virtual list. */
        for (int r = 1; r >= 0; r--)
          {
            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
            [w setReleasedWhenClosed: NO];
            TRVirtualBox *vb = [[TRVirtualBox alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
            [vb tr_setRightToLeft: r == 1];
            [vb registerViewFactory: ^NSView *{
              NSTextField *t = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 24)];
              [t setEditable: NO]; [t setBezeled: NO];
              return t;
            } forKind: @"default"];
            [vb setEstimatedSize: 24];
            Src *src = [Src new];
            [vb setDataSource: src];
            [[w contentView] addSubview: vb];
            [vb reloadData];
            [w orderFront: nil];
            Turn();
            Report(r ? "virtual rtl" : "virtual ltr", vb);
            BOOL vleft = r == 1 || !win95;
            Check(st, r ? "rtl virtual list" : "ltr virtual list", vleft, Placed(vb, vleft, 0, 300));
            [w orderOut: nil];
          }
        }
      printf(gFail ? "RTLSCROLL FAIL\n" : "RTLSCROLL OK\n");
      return gFail ? 1 : 0;
    }
#endif
}
