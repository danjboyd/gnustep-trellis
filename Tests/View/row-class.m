/* -setTrellisClass:enabled:forSubview: on one copy of a <template> (a
   <virtual>'s row) changes that copy only. The copies are built from the
   same markup element, and the class used to go on it, so other rows and
   every row built later took it. Prints ROWCLASS OK. */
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
@end
@implementation Source
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return 2; }
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i { (void)box; (void)view; (void)i; }
@end

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static CGFloat W(TRBoxView *r, NSString *i) { [r layoutTrellis]; return NSWidth([V(r, i) frame]); }
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.6; }
static BOOL Set(TRBoxView *r, NSString *i, NSString *c, BOOL on) { return [r setTrellisClass: c enabled: on forSubview: V(r, i)]; }

static TRBoxView *Copy(TRMarkupDocument *d)
{
  NSError *err = nil;
  TRBoxView *b = (TRBoxView *)[TRLoader instantiateTemplate: @"t" ofDocument: d owner: nil error: &err];
  if (b == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 400, 60)];
  [b layoutTrellis];
  return b;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column/>\n"
        @"<template id=\"t\"><column style=\"align-items: flex-start\"><row id=\"r\" class=\"a\"><row id=\"i\" class=\"in\"/></row></column></template>\n"
        @"<style> .a { width: 100px; height: 20px; } .in { width: 10px; } .a.wide { width: 200px; } .wide .in { width: 50px; } "
        @".tall { height: 40px; } </style>" name: @"rc" error: &err];
      if (d == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      TRBoxView *a = Copy(d), *b = Copy(d);

      Expect("a class on one copy is set", Set(a, @"r", @"wide", YES) && Near(W(a, @"r"), 200) && Near(W(a, @"i"), 50));
      Expect("the other copy doesn't report it", ![[b trellisClassesForSubview: V(b, @"r")] containsObject: @"wide"]);
      Expect("another class on the other copy leaves it without the first",
             Set(b, @"r", @"tall", YES) && Near(W(b, @"r"), 100) && Near(W(b, @"i"), 10));
      Expect("...and the first without the second", [[a trellisClassesForSubview: V(a, @"r")] isEqual: (@[ @"a", @"wide" ])]);
      Expect("a class on something inside keeps the row's own", Set(a, @"i", @"tall", YES) && Near(W(a, @"i"), 50));
      TRBoxView *c = Copy(d);
      Expect("a new copy starts as the markup says", Near(W(c, @"r"), 100) && Near(W(c, @"i"), 10));
      Expect("it can be set on the other copy too", Set(b, @"r", @"wide", YES) && Near(W(b, @"r"), 200));
      Expect("off on one, still on the other", Set(a, @"r", @"wide", NO) && Near(W(a, @"r"), 100) && Near(W(a, @"i"), 10)
             && Near(W(b, @"r"), 200) && Near(W(b, @"i"), 50));

      Expect("inside a row with a class, a change further in still sees it",
             Set(b, @"i", @"tall", YES) && Near(W(b, @"i"), 50) && Near(NSHeight([V(b, @"i") frame]), 40));

      /* What else a page goes through leaves a row's classes alone, on
         the row and on what's inside it. */
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(20, 20, 400, 300) styleMask: NSTitledWindowMask
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: b];
      [w orderFront: nil];
      [[NSNotificationCenter defaultCenter] postNotificationName: @"GSThemeDidActivateNotification" object: nil];
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      [b layoutTrellis];
      Expect("a theme change keeps it, inside too", Near(W(b, @"r"), 200) && Near(W(b, @"i"), 50));
      [[NSNotificationCenter defaultCenter] postNotificationName: @"NSWindowDidChangeBackingPropertiesNotification" object: w];
      [w setContentSize: NSMakeSize(500, 350)];
      [b layoutTrellis];
      Expect("...a scale change and a resize too", Near(W(b, @"r"), 200) && Near(W(b, @"i"), 50));
      Set(a, @"r", @"tall", YES);
      Set(a, @"r", @"tall", NO);
      Expect("...and another copy's class (the style cache goes)", Near(W(b, @"r"), 200) && Near(W(b, @"i"), 50)
             && Near(W(a, @"r"), 100) && Near(W(a, @"i"), 10));
      [w close];

      /* Sibling pseudo-classes and a row's own copy; the page's classes
         still reach rows, those with a class of their own included. */
      TRMarkupDocument *p = [TRMarkupDocument documentWithString:
        @"<column id=\"page\" style=\"align-items: stretch\"><virtual id=\"list\" template=\"t\" style=\"height: 200px\">"
        @"<template id=\"t\"><column style=\"align-items: flex-start\"><row id=\"r\" class=\"a\"/><row id=\"q\" class=\"a\"/></column></template></virtual></column>\n"
        @"<style> .a { width: 100px; height: 20px; flex: none; } .a:last-child { width: 70px; } .wide { height: 30px; } "
        @".compact .a { width: 40px; } </style>" name: @"page" error: &err];
      TRBoxView *page = p ? [TRLoader loadDocument: p owner: nil error: &err] : nil;
      if (page == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      Source *src = [Source new];
      TRVirtualBox *vb = (TRVirtualBox *)V(page, @"list");
      vb.dataSource = src;
      [page setFrame: NSMakeRect(0, 0, 400, 300)];
      [page layoutTrellis];
      [vb reloadData];
      [vb updateVirtualContent];
      TRBoxView *r0 = (TRBoxView *)[vb viewForItemAtIndex: 0], *r1 = (TRBoxView *)[vb viewForItemAtIndex: 1];
      Expect("rows of a list: a class on the first only", r0 && r1 && Set(r0, @"q", @"wide", YES)
             && Near(W(r0, @"q"), 70) && Near(NSHeight([V(r0, @"q") frame]), 30)
             && Near(W(r1, @"q"), 70) && Near(NSHeight([V(r1, @"q") frame]), 20));
      Expect("a class on the page reaches every row", [page setTrellisClass: @"compact" enabled: YES forSubview: page]
             && Near(W(r0, @"r"), 40) && Near(W(r1, @"r"), 40));
      Expect("...and the row keeps its own", Near(NSHeight([V(r0, @"q") frame]), 30) && Near(NSHeight([V(r1, @"q") frame]), 20));
    }
  printf("%s\n", gFail ? "ROWCLASS FAIL" : "ROWCLASS OK");
  return gFail ? 1 : 0;
}
