/* Anchor positioning (0.17): anchor-name, position-anchor, position-area,
   anchor(), anchor-size() and position-try-fallbacks. Prints ANCHOR OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"
#include <unistd.h>

extern int TRMathSlotsInUse(void);
static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}
static TRNode *N(NSString *decl, NSArray *kids)
{
  TRNode *n = [TRNode nodeWithStyle: decl children: kids];
  n.pixelScale = 0;
  return n;
}
static void Set(TRNode *n, NSString *decl)
{
  NSError *e = nil;
  TRStyle *s = [TRStyle styleWithDeclarations: decl error: &e];
  if (s == nil) check(NO, [e localizedDescription]);
  else n.style = s;
}
static TRDirection dir = TRDirectionLTR;
static void Lay(TRNode *r) { [r layoutWithAvailableSize: TRSizeMake(400, 300) direction: dir]; }
static NSRect In(TRNode *n, TRNode *root)
{
  NSRect r = NSMakeRect(0, 0, n.layoutFrame.width, n.layoutFrame.height);
  for (TRNode *p = n; p != root; p = p.parent) { r.origin.x += p.layoutFrame.x; r.origin.y += p.layoutFrame.y; }
  return r;
}
static void at(TRNode *n, TRNode *root, double x, double y, double w, double h, NSString *what)
{
  NSRect r = In(n, root);
  BOOL ok = fabs(r.origin.x - x) < 0.01 && fabs(r.origin.y - y) < 0.01 && fabs(r.size.width - w) < 0.01 && fabs(r.size.height - h) < 0.01;
  check(ok, ok ? what : [NSString stringWithFormat: @"%@: %@, not {%g, %g}, {%g, %g}", what, NSStringFromRect(r), x, y, w, h]);
}
static BOOL valid(NSString *d) { return [TRStyle styleWithDeclarations: d error: NULL] != nil; }

int main(void)
{
  @autoreleasepool
    {
      /* A 100 x 40 anchor at (150, 100) in a box of 400 x 300, two boxes down. */
      TRNode *save = N(@"anchor-name: --save; width: 100px; height: 40px; margin-left: 50px", nil);
      TRNode *bar = N(@"margin: 100px 0 0 100px; align-items: flex-start", @[ save ]);
      TRNode *tip = N(@"position: absolute", nil);
      TRNode *root = N(@"", @[ bar, tip ]);
#define TIP @"position: absolute; width: 60px; height: 20px; position-anchor: --save; "
      struct { NSString *area; double x, y; } areas[] = {
        { @"bottom", 170, 140 }, { @"top", 170, 80 }, { @"left", 90, 110 }, { @"right", 250, 110 },
        { @"top left", 90, 80 }, { @"right bottom", 250, 140 }, { @"center", 170, 110 },
        { @"bottom span-right", 150, 140 }, { @"bottom span-left", 190, 140 }, { @"right span-bottom", 250, 100 },
        { @"right span-top", 250, 120 }, { @"block-end span-inline-end", 150, 140 }, { @"end start", 90, 140 },
        { @"y-start center", 170, 80 } };
      for (int i = 0; i < (int)(sizeof areas / sizeof *areas); i++)
        {
          Set(tip, [TIP stringByAppendingFormat: @"position-area: %@", areas[i].area]);
          Lay(root);
          at(tip, root, areas[i].x, areas[i].y, 60, 20, [@"position-area: " stringByAppendingString: areas[i].area]);
        }
      Set(tip, TIP @"position-area: bottom; margin-top: 4px");
      Lay(root);
      at(tip, root, 170, 144, 60, 20, @"...with a margin between");
      Set(tip, TIP @"position-area: bottom; justify-self: end");
      Lay(root);
      at(tip, root, 340, 140, 60, 20, @"justify-self: end is the area's end");
      Set(tip, @"position: absolute; height: 20px; position-anchor: --save; position-area: bottom center; justify-self: stretch");
      Lay(root);
      at(tip, root, 150, 140, 100, 20, @"justify-self: stretch is as wide as the anchor");
      Set(tip, @"position: absolute; width: 340px; height: 20px; position-anchor: --save; position-area: bottom");
      Lay(root);
      at(tip, root, 30, 140, 340, 20, @"centred on it while there's room");
      Set(tip, @"position: absolute; width: 380px; height: 20px; position-anchor: --save; position-area: bottom span-right");
      Lay(root);
      at(tip, root, 20, 140, 380, 20, @"...and moved to stay in the box when there isn't");

      /* anchor() and anchor-size(). */
      Set(tip, @"position: absolute; height: 20px; top: calc(anchor(--save bottom) + 4px); left: anchor(--save left); width: anchor-size(--save width)");
      Lay(root);
      at(tip, root, 150, 144, 100, 20, @"anchor() and anchor-size() by name");
      Set(tip, @"position: absolute; position-anchor: --save; bottom: anchor(top); right: anchor(center); width: calc(anchor-size() / 2); height: anchor-size(width)");
      Lay(root);
      at(tip, root, 150, 0, 50, 100, @"...by position-anchor, from the far sides");
      Set(tip, @"position: absolute; position-anchor: --save; top: anchor(25%); bottom: anchor(inside); left: anchor(outside); right: 10px");
      Lay(root);
      at(tip, root, 250, 110, 140, 30, @"...in per cent, inside and outside, and stretched between two");
      Set(tip, @"position: absolute; width: 10px; height: 10px; position-anchor: --save; top: min(anchor(bottom), 10%); left: min(anchor(right), 90%)");
      Lay(root);
      at(tip, root, 250, 30, 10, 10, @"...in a min() with a per cent");
      TRNode *text = N(@"", nil);
      text.measureBlock = ^TRSize(TRSize room, TRMeasureMode wm, TRMeasureMode hm) {
        double w = wm == TRMeasureModeUndefined ? 120 : MIN(120, room.width);
        return TRSizeMake(wm == TRMeasureModeExactly ? room.width : w, 10 * ceil(120 / MAX(1, wm == TRMeasureModeUndefined ? 120 : room.width)));
      };
      TRNode *menu = N(@"position: absolute; position-anchor: --save; position-area: bottom span-right; max-width: anchor-size(width)", @[ text ]);
      [root addChild: menu];
      Lay(root);
      at(menu, root, 150, 140, 100, 20, @"text wraps in a max-width by the anchor");
      [menu.parent removeChild: menu];

      /* No room: the other side. */
      Set(tip, TIP @"height: 170px; position-area: bottom; margin-top: 5px; position-try-fallbacks: flip-block");
      Lay(root);
      at(tip, root, 170, 130, 60, 170, @"no room on either side: the first, moved to stay in");
      Set(bar, @"margin: 230px 0 0 100px; align-items: flex-start");
      Lay(root);
      at(tip, root, 170, 55, 60, 170, @"flip-block: over it, with its margin");
      Set(tip, @"position: absolute; width: 60px; height: 50px; top: calc(anchor(--save bottom) + 4px); left: anchor(--save left); position-try-fallbacks: flip-block");
      Lay(root);
      at(tip, root, 150, 176, 60, 50, @"...and with anchor()");
      Set(tip, TIP @"width: 170px; position-area: right; position-try-fallbacks: flip-inline, top");
      Lay(root);
      at(tip, root, 115, 210, 170, 20, @"the first of a list that fits");
      Set(bar, @"margin: 230px 0 0 200px; align-items: flex-start");
      Set(tip, TIP @"width: 160px; height: 60px; position-area: bottom right; position-try-fallbacks: flip-block, flip-inline, flip-block flip-inline");
      Lay(root);
      at(tip, root, 90, 170, 160, 60, @"both");

      /* The anchor moves, on its own. */
      TRNode *other = N(@"height: 0px", nil);
      TRNode *aside = N(@"position: absolute; left: 0; top: 0; width: 400px; height: 300px", @[ tip ]);
      root = N(@"flex-direction: column", @[ other, bar, aside ]);
      Set(bar, @"margin: 100px 0 0 100px; align-items: flex-start");
      Set(tip, TIP @"position-area: bottom");
      Lay(root);
      at(tip, root, 170, 140, 60, 20, @"from a box beside the anchor's");
      Set(other, @"height: 30px");
      Lay(root);
      at(tip, root, 170, 170, 60, 20, @"a sibling pushes the anchor down, and it goes along");
      check(![aside subtreeUnchangedInLastLayout], @"...and its box is known to have changed");
      Lay(root);
      check([aside subtreeUnchangedInLastLayout], @"laid out again with no change, it isn't");

      /* Two of a name; an anchor placed by an anchor; one in itself. */
      TRNode *second = N(@"anchor-name: --a, --save; width: 20px; height: 20px", nil);
      [root insertChild: second atIndex: 2];
      Lay(root);
      at(tip, root, 0, 190, 60, 20, @"two with the name: the last");
      TRNode *chained = N(@"position: absolute; anchor-name: --tip; width: 10px; height: 10px; position-anchor: --a; position-area: right", nil);
      [root insertChild: chained atIndex: 3];
      Set(tip, @"position: absolute; width: 60px; height: 20px; position-anchor: --tip; position-area: right");
      Lay(root);
      at(chained, root, 20, 175, 10, 10, @"an anchored box");
      at(tip, root, 30, 170, 60, 20, @"...is an anchor for a later one");
      TRNode *inner = N(@"anchor-name: --save; width: 5px; height: 5px", nil);
      [tip addChild: inner];
      Set(tip, TIP @"position-area: right");
      Lay(root);
      at(tip, root, 20, 170, 60, 20, @"one inside it isn't its anchor");
      [inner.parent removeChild: inner];

      /* Hidden or gone. */
      char path[] = "/tmp/tr-anchor-XXXXXX";
      int fd = mkstemp(path), err = dup(2);
      dup2(fd, 2);
      [second.parent removeChild: second];
      [chained.parent removeChild: chained];
      Set(tip, TIP @"position-area: bottom; left: 7px; top: 9px");
      tip.identifier = @"tip";
      save.hidden = YES;
      Lay(root);
      at(tip, root, 7, 9, 60, 20, @"its anchor hidden: at its own top and left");
      save.hidden = NO;
      Lay(root);
      at(tip, root, 170, 179, 60, 20, @"...shown again: back by it");
      [save.parent removeChild: save];
      Lay(root);
      at(tip, root, 7, 9, 60, 20, @"...removed: its own again");
      Set(tip, @"position: absolute; width: 60px; height: 20px; left: anchor(--gone right, 33px); top: anchor(--gone bottom)");
      Lay(root);
      at(tip, root, 33, 0, 60, 20, @"anchor() with a fallback, and with none: auto");
      fflush(stderr);
      dup2(err, 2);
      NSString *log = [NSString stringWithContentsOfFile: @(path) encoding: NSUTF8StringEncoding error: NULL];
      close(fd);
      unlink(path);
      check([[log componentsSeparatedByString: @"tip is placed by the anchor --save"] count] == 2, @"it's said once, by name");
      check([log rangeOfString: @"--gone"].location != NSNotFound && [[log componentsSeparatedByString: @"Trellis:"] count] == 3, @"...for each anchor");
      [bar addChild: save];

      /* Right to left, a grid, a static parent and a border. */
      dir = TRDirectionRTL;
      Set(tip, TIP @"position-area: bottom span-inline-end");
      Lay(root);
      NSRect a = In(save, root);
      at(tip, root, NSMaxX(a) - 60, NSMaxY(a), 60, 20, @"rtl: span-inline-end grows to the left");
      Set(tip, @"position: absolute; width: 60px; height: 20px; left: anchor(--save end); top: anchor(--save start)");
      Lay(root);
      at(tip, root, NSMinX(a), NSMinY(a), 60, 20, @"...and end is the left side");
      dir = TRDirectionLTR;
      [tip.parent removeChild: tip];
      Set(tip, TIP @"position-area: bottom");
      TRNode *cell = N(@"grid-column: 2; anchor-name: --save; height: 30px", nil);
      TRNode *grid = N(@"display: grid; grid-template-columns: 100px 100px; grid-template-rows: 30px; border-width: 5px; width: 300px; height: 100px", @[ cell, tip ]);
      root = N(@"align-items: flex-start", @[ grid ]);
      Lay(root);
      at(tip, root, 125, 35, 60, 20, @"in a grid with a border");
      [tip.parent removeChild: tip];
      TRNode *loose = N(@"position: static; margin: 10px", @[ tip ]);
      root = N(@"flex-direction: column", @[ N(@"anchor-name: --save; width: 100px; height: 30px; margin-left: 40px", nil), loose ]);
      Lay(root);
      at(tip, root, 60, 30, 60, 20, @"in a static box: by the positioned one around it");

      TRNode *fresh = N(TIP @"position-area: right; grid-column: 2 / 3", nil), *dot = N(@"anchor-name: --dot; grid-column: 2; width: 20px", nil);
      grid = N(@"display: grid; grid-template-columns: 100px 90px 50px; grid-template-rows: 30px; height: 100px", @[ dot, fresh ]);
      fresh.style = [TRStyle styleWithDeclarations: @"position: absolute; width: 60px; height: 20px; position-anchor: --dot; position-area: right; justify-self: end; grid-column: 2 / 3" error: NULL];
      Lay(grid);
      at(fresh, grid, 130, 5, 60, 20, @"in a grid area of its own: that's what it stays in");
      TRNode *mid = N(@"position: absolute; width: 60px; height: 20px; top: anchor(--mid bottom)", nil);
      TRNode *middle = N(@"flex-direction: column; align-items: center", @[ N(@"anchor-name: --mid; height: 30px; width: 10px", nil), mid ]);
      Lay(middle);
      at(mid, middle, 170, 30, 60, 20, @"the axis with no anchor in it: as without");
      TRNode *moved = N(@"flex-direction: column", @[ N(@"height: 7px", nil) ]);
      Lay(moved);
      [moved addChild: middle];
      [middle.children[0] setStyle: [TRStyle styleWithDeclarations: @"anchor-name: --mid; height: 40px; width: 10px" error: NULL]];
      Lay(moved);
      at(mid, middle, 170, 40, 60, 20, @"moved into another tree with all that's around it");

      /* What's in it can go by its size, as the anchor gives it. */
      TRNode *half = N(@"width: 50cqw; height: 4px", nil);
      TRNode *box = N(@"position: absolute; container-type: inline-size; position-anchor: --save; position-area: bottom; width: anchor-size(width)", @[ half ]);
      [root addChild: box];
      Lay(root);
      check(fabs(half.layoutFrame.width - 50) < 0.01, @"container units inside, for the width by the anchor");

      /* The style. */
      TRStyle *st = [TRStyle styleWithDeclarations: TIP @"position-area: bottom; top: anchor(bottom); position-try-fallbacks: flip-block" error: NULL];
      check([[TRStyle styleWithDeclarations: st.cssText error: NULL].cssText isEqualToString: st.cssText]
            && [st.cssText rangeOfString: @"top: anchor(bottom)"].location != NSNotFound, @"cssText says it, and reads back");
      [st applyDeclarations: @"inset: 3px; position-area: none" error: NULL];
      check([st.cssText rangeOfString: @"anchor(bottom)"].location == NSNotFound && [st.cssText rangeOfString: @"position-area"].location == NSNotFound
            && [st.cssText rangeOfString: @"top: 3px"].location != NSNotFound, @"a later inset takes its place");
      BOOL good = YES;
      for (NSString *bad in @[ @"anchor-name: save", @"position-anchor: --a, --b", @"position-area: top bottom", @"position-area: middle", @"position-area: top left right",
                               @"top: anchor(left)", @"left: anchor(--a)", @"width: anchor(left)", @"top: anchor(bottom", @"margin-top: anchor(bottom)",
                               @"padding: anchor-size(width)", @"top: xanchor(top)", @"width: anchor-size(depth)", @"position-try-fallbacks: flip-start", @"top: anchor(bottom) 3px" ])
        if (valid(bad)) { good = NO; printf("     taken: %s\n", [bad UTF8String]); }
      check(good, @"what isn't valid is an error");
      int slots = TRMathSlotsInUse();
      Set(tip, @"position: absolute; width: 60px; height: 20px; top: min(anchor(--save bottom), 50%)");
      for (int i = 0; i < 500; i++) @autoreleasepool { Set(root.children[0], [NSString stringWithFormat: @"anchor-name: --save; height: %dpx", i]); Lay(root); }
      check(TRMathSlotsInUse() == slots, @"500 places keep no expressions");
    }
  printf("%s\n", failures ? "ANCHOR FAIL" : "ANCHOR OK");
  return failures != 0;
}
