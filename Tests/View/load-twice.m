/* One TRMarkupDocument loaded more than once (0.15, headless): bind-class=,
   bind-var= and -setTrellisClass: in one load leave the others alone:
   - at the first load and after a change, whichever changes;
   - on a view, on one around it, and in rows built later, by the
     template of a <virtual> in the page or a top-level one that code
     registers from the document it has;
   - in a pop-over, whose content isn't under the page's views;
   - a class set from code keeps a bound one, and a load after it starts
     with the classes the markup wrote.
   Prints LOADTWICE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"
#import "TRVirtualBox.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic) BOOL on;
@property (nonatomic, copy) NSString *size;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

@interface Rows : NSObject <TRVirtualDataSource>
@end
@implementation Rows
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)b { return 1; }
- (void)virtualBox:(TRVirtualBox *)b configureView:(NSView *)v atIndex:(NSInteger)i { }
@end

static TRBoxView *Load(TRMarkupDocument *d, Model *m)
{
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  NSError *err = nil;
  TRBoxView *b = [TRLoader loadDocument: d owner: nil options: o error: &err];
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [b setFrame: NSMakeRect(0, 0, 400, 300)];
  [b layoutTrellis];
  return b;
}

static NSView *V(NSView *root, NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: root]; }

static BOOL Wide(TRBoxView *root, NSString *ident, CGFloat want)
{
  [TRLoader applyPendingBindings];
  [root layoutTrellis];
  CGFloat w = NSWidth([V(root, ident) frame]);
  if (fabs(w - want) < 0.51) return YES;
  printf("     %s: %g, not %g\n", [ident UTF8String], w, want);
  return NO;
}

static BOOL Row(TRBoxView *root, NSString *list, CGFloat want)
{
  [TRLoader applyPendingBindings];
  [root layoutTrellis];
  TRVirtualBox *vb = (TRVirtualBox *)V(root, list);
  [vb updateVirtualContent];
  NSView *row = [vb viewForItemAtIndex: 0];
  [(TRBoxView *)row layoutTrellis];
  CGFloat w = NSWidth([V(row, @"r") frame]);
  if (row != nil && fabs(w - want) < 0.51) return YES;
  printf("     a row of %s: %g, not %g\n", [list UTF8String], w, want);
  return NO;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<style>.w { height: 10px } .on { width: 200px } .v { width: var(--size) } .page.on .in { width: 90px } .k { height: 30px }</style>"
        @"<column style=\"align-items: flex-start; --size: 5px\" class=\"page\" bind-class=\"on: on\" bind-var=\"--size: size\">"
        @"<box id=\"x\" class=\"w\" bind-class=\"on: on\"/><box id=\"y\" class=\"v\"/>"
        @"<box id=\"z\" class=\"v\" bind-var=\"--size: size\"/><box id=\"in\" class=\"in\"/>"
        @"<virtual id=\"list\" items=\"items\" template=\"rows\" style=\"height: 60px; width: 300px\"><template id=\"rows\">"
        @"<column style=\"align-items: flex-start\"><box id=\"r\" class=\"in v\" style=\"height: 10px\"/></column></template></virtual>"
        @"<virtual id=\"named\" style=\"height: 60px; width: 300px\"/>"
        @"<popover id=\"pop\" anchor=\"x\"><column style=\"align-items: flex-start\"><if test=\"on\"><box id=\"p\" class=\"v\"/></if></column></popover>"
        @"</column><template id=\"t\"><column style=\"align-items: flex-start\"><box id=\"r\" class=\"v\" style=\"height: 10px\"/></column></template>"
                                                               name: @"t" error: &err];
      if (d == nil) { printf("FAIL parse: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      Model *ma = [Model new], *mb = [Model new];
      ma.on = YES; ma.size = @"30px"; mb.size = @"60px";
      TRBoxView *a = Load(d, ma), *b = Load(d, mb);
      Expect("each load starts with its own classes", Wide(a, @"x", 200) && Wide(b, @"x", 0));
      Expect("...and values", Wide(a, @"z", 30) && Wide(b, @"z", 60) && Wide(a, @"y", 30) && Wide(b, @"y", 60));
      Expect("...and what's inside follows", Wide(a, @"in", 90) && Wide(b, @"in", 0));

      Rows *rows = [Rows new];
      for (TRBoxView *page in @[ a, b ])
        {
          TRVirtualBox *vb = (TRVirtualBox *)V(page, @"named");
          if (![vb registerTemplate: @"t" ofDocument: d error: &err]) printf("FAIL %s\n", [[err localizedDescription] UTF8String]);
          vb.dataSource = rows;
        }
      ma.items = @[ @"1" ]; mb.items = @[ @"1" ];
      Expect("rows built later: the page they're in", Row(b, @"list", 60) && Row(a, @"list", 90));
      Expect("...by a top-level template too", Row(a, @"named", 30) && Row(b, @"named", 60));

      ma.on = NO;
      Expect("the first load's class goes", Wide(a, @"x", 0) && Wide(a, @"in", 0) && Wide(b, @"x", 0));
      mb.on = YES;
      Expect("the second's comes", Wide(b, @"x", 200) && Wide(b, @"in", 90) && Wide(a, @"x", 0) && Wide(a, @"in", 0));
      ma.on = YES; mb.on = NO;
      Expect("...and both at once", Wide(a, @"x", 200) && Wide(b, @"x", 0));
      ma.size = @"40px";
      Expect("a value in the first", Wide(a, @"z", 40) && Wide(b, @"z", 60) && Wide(a, @"y", 40) && Wide(b, @"y", 60));
      mb.size = @"70px";
      Expect("...in the second", Wide(a, @"z", 40) && Wide(b, @"z", 70) && Row(a, @"named", 40) && Row(b, @"named", 70));
      ma.on = NO;
      [TRLoader applyPendingBindings];
      ma.on = mb.on = YES;
      [TRLoader applyPendingBindings];
      TRBoxView *pa = [(TRPopover *)V(a, @"pop") contentBox], *pb = [(TRPopover *)V(b, @"pop") contentBox];
      for (TRBoxView *p in @[ pa, pb ]) { [p setFrame: NSMakeRect(0, 0, 200, 100)]; [p layoutTrellis]; }
      Expect("content built later in a pop-over", NSWidth([V(pa, @"p") frame]) == 40 && NSWidth([V(pb, @"p") frame]) == 70);
      mb.on = NO;
      [TRLoader applyPendingBindings];

      NSView *ax = V(a, @"x"), *bx = V(b, @"x");
      [b setTrellisClass: @"k" enabled: YES forSubview: bx];
      Expect("a class set from code on the second only", Wide(b, @"x", 0) && NSHeight([bx frame]) == 30 && NSHeight([ax frame]) == 10);
      Expect("...leaves the first's bound class", Wide(a, @"x", 200)
             && [[a trellisClassesForSubview: ax] isEqual: (@[ @"w", @"on" ])]);
      [a setTrellisClass: @"k" enabled: YES forSubview: ax];
      Expect("...and on the first keeps its own bound one", Wide(a, @"x", 200) && NSHeight([ax frame]) == 30);
      mb.on = YES;
      Expect("...which still follows the model", Wide(b, @"x", 200) && NSHeight([bx frame]) == 30);

      TRBoxView *c = [TRLoader loadDocument: d owner: nil error: &err];
      [c setFrame: NSMakeRect(0, 0, 400, 300)];
      Expect("a third load starts as the markup says", Wide(c, @"x", 0) && NSHeight([V(c, @"x") frame]) == 10
             && [[c trellisClassesForSubview: V(c, @"x")] isEqual: @[ @"w" ]]);
    }
  printf("%s\n", gFail ? "LOADTWICE FAIL" : "LOADTWICE OK");
  return gFail ? 1 : 0;
}
