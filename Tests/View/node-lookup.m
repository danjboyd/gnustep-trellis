/* -nodeForSubview: starts where it found the last one (0.14.2, headless).
   It has to be each view's own node all the same: in and out of order,
   after subviews are added, removed, replaced and put in another order,
   and nil for one that isn't there (any more).
   Prints NODELOOKUP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRNode.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Every view's node, asked for in an order that goes with step. */
static BOOL Right(TRBoxView *b, NSUInteger step)
{
  NSArray *views = [b subviews];
  NSUInteger n = [views count];
  if (n != [b.node.children count]) return NO;
  for (NSUInteger k = 0; k < n; k++)
    {
      NSView *v = views[(k * step) % n];
      TRNode *found = [b nodeForSubview: v], *own = nil;
      for (TRNode *c in b.node.children) if (c.context == v) own = c;
      if (found == nil || found != own) return NO;
    }
  return YES;
}
static BOOL AllRight(TRBoxView *b) { return Right(b, 1) && Right(b, 7) && Right(b, [[b subviews] count] - 1); }

static NSView *Leaf(void) { return [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 5, 5)]; }

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    TRBoxView *b = [TRBoxView boxWithStyle: @"flex-direction: column"];
    BOOL added = YES;
    NSMutableArray *v = [NSMutableArray array];
    for (int i = 0; i < 50; i++)
      {
        NSView *l = Leaf();
        [v addObject: l];
        [b addSubview: l style: @"height: 5px"];
        if ([b nodeForSubview: l] != [b.node.children lastObject]) added = NO;
      }
    Expect("each one just added", added);
    Expect("in order, across and backwards", AllRight(b));

    [b nodeForSubview: v[49]];
    TRNode *gone = [b nodeForSubview: v[48]];
    [v[48] removeFromSuperview];
    [v[49] removeFromSuperview];
    Expect("the last ones removed: nil", gone != nil && [b nodeForSubview: v[48]] == nil && [b nodeForSubview: v[49]] == nil);
    Expect("...and the others right", AllRight(b));
    [b nodeForSubview: v[10]];
    [v[10] removeFromSuperview];
    [v[0] removeFromSuperview];
    Expect("some from the middle and the start", AllRight(b) && [b nodeForSubview: v[10]] == nil && [b nodeForSubview: v[11]] != nil);

    [b nodeForSubview: v[20]];
    TRNode *n20 = [b nodeForSubview: v[20]], *n30 = [b nodeForSubview: v[30]];
    [b.node removeChild: n20];
    [b.node insertChild: n20 atIndex: 0];
    [b.node removeChild: n30];
    [b.node insertChild: n30 atIndex: 40];
    Expect("in another order: the same nodes", [b nodeForSubview: v[20]] == n20 && [b nodeForSubview: v[30]] == n30 && AllRight(b));

    NSView *other = Leaf();
    [b replaceSubview: v[25] with: other];
    Expect("replaced", [b nodeForSubview: v[25]] == nil && [b nodeForSubview: other] != nil && AllRight(b));

    TRBoxView *c = [TRBoxView boxWithStyle: @""];
    [c addSubview: v[20] style: @""];
    Expect("moved to another box", [b nodeForSubview: v[20]] == nil && [c nodeForSubview: v[20]] == c.node.children[0] && AllRight(b));
    [b addSubview: v[20] style: @""];
    Expect("...and back", [c nodeForSubview: v[20]] == nil && [b nodeForSubview: v[20]] != nil && AllRight(b));

    for (NSView *s in [[b subviews] copy]) [s removeFromSuperview];
    Expect("none left", [b nodeForSubview: v[5]] == nil && [b.node.children count] == 0);
    [b addSubview: v[5] style: @""];
    Expect("one again", [b nodeForSubview: v[5]] == b.node.children[0]);
  }
  printf("%s\n", gFail ? "NODELOOKUP FAIL" : "NODELOOKUP OK");
  return gFail != 0;
}
