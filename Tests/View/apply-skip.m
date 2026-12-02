/* Skipping unchanged subtrees in the frame pass (headless). After every
   layout, each visible view's frame must equal its node's layout frame,
   whatever changed: one label's text, a style, a hidden flag, a view
   added or removed, the window resized, a fractional move, a measuring
   layout between passes. Runs a fixed
   pseudo-random sequence of 400 changes over nested boxes, and counts
   how many nested boxes the frame pass actually walked, to show that a
   local change re-applies only the path to it. Prints APPLYSKIP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"

static int gFail = 0;
static long gWalks = 0;

@interface TRBoxView (ApplyForTest)
- (void)applyFramesInheriting:(double)inherited easing:(int)easing;
@end
@interface WalkBox : TRBoxView
@end
@implementation WalkBox
- (void)applyFramesInheriting:(double)i easing:(int)e { gWalks++; [super applyFramesInheriting: i easing: e]; }
@end

/* Every visible view placed where its node says. */
static int Mismatches(TRBoxView *box)
{
  int bad = 0;
  for (TRNode *c in box.node.children)
    {
      NSView *v = c.context;
      if (v == nil || [v isHidden] || c.style.display == TRDisplayContents) continue;
      TRRect f = c.layoutFrame;
      if (!NSEqualRects([v frame], NSMakeRect(f.x, f.y, f.width, f.height))) bad++;
      if ([v isKindOfClass: [TRBoxView class]]) bad += Mismatches((TRBoxView *)v);
    }
  return bad;
}

static unsigned gSeed = 12345;
static unsigned Rand(unsigned n) { gSeed = gSeed * 1103515245u + 12345u; return (gSeed >> 16) % n; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      WalkBox *root = [[WalkBox alloc] initWithStyle: @"flex-direction: row; flex-wrap: wrap; gap: 6px; padding: 7.5px"];
      NSMutableArray *cards = [NSMutableArray array], *labels = [NSMutableArray array];
      for (int i = 0; i < 12; i++)
        {
          WalkBox *card = [[WalkBox alloc] initWithStyle: @"flex: 1 1 160px; flex-direction: column; gap: 3px; padding: 4px"];
          [root addSubview: card style: @""];
          [cards addObject: card];
          for (int r = 0; r < 3; r++)
            {
              WalkBox *row = [[WalkBox alloc] initWithStyle: @"flex-direction: row; gap: 4px"];
              [card addSubview: row style: @""];
              NSTextField *t = [NSTextField labelWithString: @"Some text here"];
              [[t cell] setWraps: YES];
              [row addSubview: t style: @"flex: 1 1 0"];
              [labels addObject: t];
            }
        }
      [root setFrame: NSMakeRect(0, 0, 800, 600)];
      [root layoutTrellis];
      int bad = Mismatches(root);
      long localWalks = 0, localPasses = 0;
      for (int step = 0; step < 400; step++)
        {
          unsigned k = Rand(8);
          NSTextField *t = labels[Rand((unsigned)[labels count])];
          TRBoxView *row = (TRBoxView *)[t superview];
          WalkBox *card = cards[Rand((unsigned)[cards count])];
          switch (k)
            {
              case 0: case 1:
                [t setStringValue: Rand(2) ? @"Short" : @"A much longer text that wraps onto more lines than before"];
                break;
              case 2:
                [root setStyleDeclarations: Rand(2) ? @"padding: 9px" : @"padding: 4px" forSubview: card];
                break;
              case 3:
                [row setHidden: ![row isSubviewHidden: t] forSubview: t];
                break;
              case 4:
                [root setFrame: NSMakeRect(0, 0, 500 + Rand(500) + 0.5 * Rand(2), 600)];
                break;
              case 5:
                {
                  NSTextField *n = [NSTextField labelWithString: @"Added"];
                  [row addSubview: n style: @""];
                  if ([[row subviews] count] > 3) [[row subviews][1] removeFromSuperview];
                }
                break;
              case 6:
                [root setStyleDeclarations: Rand(2) ? @"padding: 7.25px" : @"padding: 7.5px"];
                break;
              case 7:
                {
                  /* A layout whose frames never reach the views (a measuring
                     pass), then the real one at that size: the engine serves
                     it from the cache the measuring pass filled, but the
                     views still hold the size before (0.12.0 skipped them). */
                  CGFloat w = 500 + Rand(500);
                  [root.node layoutWithAvailableSize: TRSizeMake(w, NAN)];
                  [root setFrame: NSMakeRect(0, 0, w, 600)];
                }
                break;
            }
          gWalks = 0;
          [root layoutTrellis];
          if (k == 0 || k == 1) { localWalks += gWalks; localPasses++; }
          bad += Mismatches(root);
        }
      printf("%s every visible view matches its node after 400 changes (%d mismatches)\n", bad ? "FAIL" : "ok  ", bad);
      if (bad) gFail++;
      double avg = localPasses ? (double)localWalks / localPasses : 0;
      /* 49 boxes; a text change walks the root, one card and one row. */
      printf("%s a text change walks %.1f of 49 boxes on average\n", avg < 10 ? "ok  " : "FAIL", avg);
      if (avg >= 10) gFail++;
    }
  printf(gFail ? "APPLYSKIP FAIL (%d)\n" : "APPLYSKIP OK\n", gFail);
  return gFail ? 1 : 0;
}
