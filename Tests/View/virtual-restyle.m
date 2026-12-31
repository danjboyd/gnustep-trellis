/* A class set on something around a <virtual> reaches rows that aren't on
   screen at the time: those it keeps for reuse, and those built later
   for a list that had none. Prints VIRTUALRESTYLE OK. */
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

@interface Source : NSObject <TRVirtualDataSource>
{ @public NSInteger count; }
@end
@implementation Source
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return count; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i { (void)box; (void)view; (void)i; }
@end

static BOOL Heights(TRVirtualBox *vb, CGFloat h)
{
  [vb updateVirtualContent];
  BOOL all = [[vb visibleItemViews] count] > 0;
  for (NSView *r in [vb visibleItemViews])
    {
      [(TRBoxView *)r layoutTrellisIfNeeded];
      if (fabs(NSHeight([[TRLoader viewWithIdentifier: @"bar" inView: r] frame]) - h) > 0.6) all = NO;
    }
  return all;
}

static void Count(TRVirtualBox *vb, Source *s, NSInteger n) { s->count = n; [vb reloadData]; [vb updateVirtualContent]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"align-items: stretch\"><virtual id=\"list\" template=\"t\" style=\"height: 200px\"><template id=\"t\">"
        @"<row class=\"r\"><row id=\"bar\" class=\"bar\"/></row></template></virtual></column>"
        @"<style> .r { height: 20px; align-items: flex-start; } .bar { width: 9px; height: 14px; flex: none; } "
        @".low .bar { height: 3px; } </style>" name: @"vr" error: &err];
      TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (b == nil) { printf("     %s\nVIRTUALRESTYLE FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      TRVirtualBox *vb = (TRVirtualBox *)[TRLoader viewWithIdentifier: @"list" inView: b];
      Source *src = [Source new];
      vb.dataSource = src;
      [b setFrame: NSMakeRect(0, 0, 300, 300)];
      [b layoutTrellis];

      Count(vb, src, 20);
      Expect("rows start as the markup says", Heights(vb, 14));
      Count(vb, src, 2);   /* the others are put aside */
      [b setTrellisClass: @"low" enabled: YES forSubview: b];
      Count(vb, src, 20);
      Expect("rows put aside come back with the page's new class", Heights(vb, 3));
      Count(vb, src, 0);
      [b setTrellisClass: @"low" enabled: NO forSubview: b];
      Count(vb, src, 20);
      Expect("a list that was empty has it too", Heights(vb, 14));
    }
  printf("%s\n", gFail ? "VIRTUALRESTYLE FAIL" : "VIRTUALRESTYLE OK");
  return gFail != 0;
}
