/* grid-template-columns/rows: subgrid (0.17). A subgrid with no edges lays
   its items out as if they were its grid's own (300 random grids, with
   resizes and changes, against the same items without it); then edges, a
   gap of its own, line names, a subgrid in a subgrid, baselines, spans, no
   implicit tracks, and one whose grid isn't one any more.
   Prints SUBGRID OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"

static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.01; }
static TRNode *N(NSString *decl, NSArray *kids)
{
  TRNode *n = [TRNode nodeWithStyle: decl children: kids];
  n.pixelScale = 0;
  return n;
}
/* Text of so many characters, 10 wide and 20 high, that wraps anywhere. */
static TRNode *Text(NSString *decl, int chars)
{
  TRNode *n = N(decl, nil);
  n.measureBlock = ^TRSize(TRSize room, TRMeasureMode wm, TRMeasureMode hm) {
    double w = room.width;
    double all = chars * 10, use = wm == TRMeasureModeUndefined ? all : wm == TRMeasureModeAtMost ? MIN(all, MAX(10, w)) : w;
    return TRSizeMake(use, 20 * ceil(all / MAX(10, use)));
  };
  return n;
}
static void Lay(TRNode *r, double w) { [r layoutWithAvailableSize: TRSizeMake(w, NAN) direction: TRDirectionLTR]; }
static NSRect In(TRNode *n, TRNode *root)
{
  NSRect r = NSMakeRect(0, 0, n.layoutFrame.width, n.layoutFrame.height);
  for (TRNode *p = n; p != root; p = p.parent) { r.origin.x += p.layoutFrame.x; r.origin.y += p.layoutFrame.y; }
  return r;
}

static unsigned seed = 7;
static int R(int n) { seed = seed * 1103515245 + 12345; return (int)((seed >> 16) & 0x7fff) % n; }

static NSString *Track(void)
{
  NSArray *t = @[ @"auto", @"1fr", @"2fr", @"60px", @"minmax(30px, auto)", @"max-content", @"min-content", @"minmax(20px, 1fr)", @"fit-content(80px)" ];
  return t[R((int)[t count])];
}

/* The same items in subgrids of a row each, and right in the grid. */
static BOOL Same(NSString **why)
{
  int cols = 2 + R(3), rows = 1 + R(3);
  NSMutableArray *tc = [NSMutableArray array], *tr = [NSMutableArray array];
  for (int i = 0; i < cols; i++) [tc addObject: Track()];
  for (int i = 0; i < rows; i++) [tr addObject: R(3) ? @"auto" : @"50px"];
  NSString *grid = [NSString stringWithFormat: @"display: grid; grid-template-columns: %@; grid-template-rows: %@; gap: %dpx %dpx; align-items: %@; justify-items: %@",
    [tc componentsJoinedByString: @" "], [tr componentsJoinedByString: @" "], R(3) * 5, R(3) * 7,
    @[ @"stretch", @"start", @"center", @"end" ][R(4)], @[ @"stretch", @"start", @"center" ][R(3)]];
  NSString *own = [grid substringFromIndex: [grid rangeOfString: @"align-items"].location];
  NSMutableArray *inside = [NSMutableArray array], *flat = [NSMutableArray array], *subs = [NSMutableArray array];
  for (int r = 0; r < rows; r++)
    {
      NSMutableArray *kids = [NSMutableArray array];
      for (int c = 0; c < cols; )
        {
          int span = 1 + (c + 1 < cols && R(4) == 0), chars = 1 + R(14), m = R(4) == 0 ? 3 : 0;
          NSString *d = [NSString stringWithFormat: @"margin: %dpx", m];
          TRNode *a = Text([d stringByAppendingFormat: @"; grid-column: %d / span %d", c + 1, span], chars);
          TRNode *b = Text([d stringByAppendingFormat: @"; grid-column: %d / span %d; grid-row: %d", c + 1, span, r + 1], chars);
          [kids addObject: a];
          [inside addObject: a];
          [flat addObject: b];
          c += span;
        }
      BOOL both = R(2);
      [subs addObject: N([NSString stringWithFormat: @"display: grid; grid-template-columns: subgrid; %@grid-column: 1 / -1; %@",
                          both ? @"grid-template-rows: subgrid; " : @"", own], kids)];
      /* With rows of its own, a subgrid has an auto one in the grid's. */
      if (!both) tr[r] = @"auto";
    }
  NSRange rr = [grid rangeOfString: @"grid-template-rows: "];
  NSUInteger from = NSMaxRange(rr), to = [grid rangeOfString: @";" options: 0 range: NSMakeRange(from, [grid length] - from)].location;
  grid = [grid stringByReplacingCharactersInRange: NSMakeRange(from, to - from) withString: [tr componentsJoinedByString: @" "]];
  TRNode *g = N(grid, subs), *f = N(grid, flat);
  for (int step = 0; step < 3; step++)
    {
      double w = step == 2 ? NAN : 100 + R(500);
      if (step)
        {
          int k = R((int)[flat count]), chars = 1 + R(14);
          for (TRNode *n in @[ inside[k], flat[k] ]) { n.measureBlock = Text(@"", chars).measureBlock; [n markDirty]; }
        }
      Lay(g, w);
      Lay(f, w);
      if (!near(g.layoutFrame.width, f.layoutFrame.width) || !near(g.layoutFrame.height, f.layoutFrame.height))
        {
          *why = [NSString stringWithFormat: @"%@ at %g, step %d: grid %gx%g, not %gx%g", grid, w, step, g.layoutFrame.width, g.layoutFrame.height, f.layoutFrame.width, f.layoutFrame.height];
          return NO;
        }
      for (NSUInteger i = 0; i < [flat count]; i++)
        {
          NSRect a = In(inside[i], g), b = In(flat[i], f);
          if (!near(a.origin.x, b.origin.x) || !near(a.origin.y, b.origin.y) || !near(a.size.width, b.size.width) || !near(a.size.height, b.size.height))
            {
              *why = [NSString stringWithFormat: @"%@ at %g, step %d, item %d: %@, not %@", grid, w, step, (int)i, NSStringFromRect(a), NSStringFromRect(b)];
              return NO;
            }
        }
    }
  return YES;
}

int main(void)
{
  @autoreleasepool
    {
      int bad = 0;
      for (int i = 0; i < 300; i++)
        @autoreleasepool {
          NSString *why = nil;
          if (Same(&why)) continue;
          if (bad++ < 4) printf("     %s\n", [why UTF8String]);
        }
      check(bad == 0, [NSString stringWithFormat: @"300 random grids: as without the subgrid (%d not)", bad]);

      /* A form: groups with padding and a border, labels lined up. */
      TRNode *l1 = Text(@"", 4), *f1 = N(@"height: 20px", nil), *l2 = Text(@"", 12), *f2 = N(@"height: 20px", nil);
      TRNode *g1 = N(@"display: grid; grid-column: span 2; grid-template-columns: subgrid; padding: 8px; border-width: 1px; margin: 0 4px", @[ l1, f1 ]);
      TRNode *g2 = N(@"display: grid; grid-column: span 2; grid-template-columns: subgrid", @[ l2, f2 ]);
      TRNode *form = N(@"display: grid; grid-template-columns: auto 1fr; gap: 10px", @[ g1, g2 ]);
      Lay(form, 400);
      check(near(In(f1, form).origin.x, 130) && near(In(f2, form).origin.x, 130), @"fields of two groups start at the same place");
      check(near(In(l1, form).origin.x, 13) && near(l1.layoutFrame.width, 107) && near(NSMaxX(In(f1, form)), 387) && near(NSMaxX(In(f2, form)), 400),
            @"...with one group's margin, border and padding taken off its ends");
      l1.measureBlock = Text(@"", 15).measureBlock;
      [l1 markDirty];
      Lay(form, 400);
      check(near(In(f1, form).origin.x, 173) && near(In(f2, form).origin.x, 173), @"a longer label in one, with its edge, moves both");

      /* Its own gap: the gaps share their middles. */
      TRNode *a = N(@"", nil), *b = N(@"", nil), *c = N(@"", nil);
      TRNode *wide = N(@"display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 30px", @[ a, b, c ]);
      TRNode *three = N(@"display: grid; grid-template-columns: 100px 100px 100px; column-gap: 10px", @[ wide ]);
      Lay(three, 400);
      check(near(a.layoutFrame.width, 90) && near(b.layoutFrame.x, 120) && near(b.layoutFrame.width, 80) && near(c.layoutFrame.x, 230) && near(c.layoutFrame.width, 90),
            @"a wider gap than the grid's takes half from each side");
      wide.style = [TRStyle styleWithDeclarations: @"display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; column-gap: 0" error: NULL];
      Lay(three, 400);
      check(near(b.layoutFrame.x, 105) && near(b.layoutFrame.width, 110), @"none gives it back");

      /* Names, its own and the grid's; a subgrid that spans by its names. */
      TRNode *x = N(@"grid-column: mid", nil), *y = N(@"grid-column: own", nil), *z = N(@"grid-column: 9 / 12; grid-row: 2", nil);
      TRNode *named = N(@"display: grid; grid-column-start: 2; grid-column-end: span 3; grid-template-columns: subgrid [first] [own] repeat(auto-fill, [rest])", @[ x, y, z ]);
      Lay(N(@"display: grid; grid-template-columns: 50px 60px [mid] 70px 80px", @[ named ]), 400);
      check(near(x.layoutFrame.x, 60) && near(x.layoutFrame.width, 70), @"the grid's line name, from inside");
      check(near(y.layoutFrame.x, 60), @"its own");
      check(near(z.layoutFrame.x, 130) && near(z.layoutFrame.width, 80), @"lines past its end are its last");
      TRNode *by = N(@"display: grid; grid-template-columns: subgrid [a] [b] [c]", @[ N(@"", nil) ]);
      Lay(N(@"display: grid; grid-template-columns: 50px 60px 70px", @[ by ]), 400);
      check(near(by.layoutFrame.width, 110), @"three names and no span: two columns");

      /* One in one. */
      TRNode *deep = Text(@"grid-column: 2", 9);
      TRNode *in2 = N(@"display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; padding-right: 5px", @[ deep ]);
      TRNode *in1 = N(@"display: grid; grid-column: 1 / -1; grid-template-columns: subgrid; padding-right: 6px", @[ in2 ]);
      TRNode *out = N(@"display: grid; grid-template-columns: 30px auto; justify-content: start", @[ in1 ]);
      Lay(out, 400);
      check(near(In(deep, out).origin.x, 30) && near(deep.layoutFrame.width, 90) && near(in1.layoutFrame.width, 131), @"a subgrid in a subgrid sizes the outermost's column");

      /* Rows: cards whose parts line up. */
      TRNode *t1 = Text(@"width: 50px", 4), *t2 = Text(@"width: 50px", 14), *p1 = N(@"height: 10px", nil), *p2 = N(@"height: 30px", nil);
      TRNode *k1 = N(@"display: grid; grid-row: span 2; grid-template-rows: subgrid; padding: 5px", @[ t1, p1 ]);
      TRNode *k2 = N(@"display: grid; grid-row: span 2; grid-template-rows: subgrid; padding: 5px", @[ t2, p2 ]);
      TRNode *cards = N(@"display: grid; grid-template-columns: auto auto; justify-content: start", @[ k1, k2 ]);
      Lay(cards, 400);
      check(near(In(p1, cards).origin.y, 65) && near(In(p2, cards).origin.y, 65) && near(cards.layoutFrame.height, 100), @"rows: the second parts of two cards start together");

      /* Baselines across subgrids of a row, one with an edge. */
      TRNode *(^line)(double, double) = ^TRNode *(double h, double base) {
        TRNode *n = N([NSString stringWithFormat: @"width: 20px; height: %gpx", h], nil);
        n.measureBlock = ^TRSize(TRSize room, TRMeasureMode wm, TRMeasureMode hm) { return TRSizeMake(20, h); };
        n.baselineBlock = ^TRFloat(TRSize size) { return base; };
        return n;
      };
      TRNode *low = line(40, 35), *high = line(20, 10);
      TRNode *b1 = N(@"display: grid; grid-template-rows: subgrid; align-items: baseline; padding-top: 6px", @[ low ]);
      TRNode *b2 = N(@"display: grid; grid-template-rows: subgrid; align-items: baseline", @[ high ]);
      TRNode *bases = N(@"display: grid; grid-template-columns: auto auto; justify-content: start", @[ b1, b2 ]);
      Lay(bases, 400);
      check(near(In(low, bases).origin.y, 6) && near(In(high, bases).origin.y, 31) && near(bases.layoutFrame.height, 51), @"baselines line up from one subgrid to the next");

      /* More than fits in a line, and a size keyword inside. */
      TRNode *o1 = N(@"grid-row: 1", nil), *o2 = N(@"grid-row: 1", nil), *o3 = Text(@"grid-row: 1; width: max-content", 7);
      TRNode *over = N(@"display: grid; grid-column: 1 / -1; grid-template-columns: subgrid", @[ o1, o2, o3 ]);
      TRNode *two = N(@"display: grid; grid-template-columns: 40px auto; justify-content: start", @[ over ]);
      Lay(two, 400);
      check(near(o3.layoutFrame.x, 40) && near(o3.layoutFrame.width, 70) && near(two.layoutFrame.width, 400) && near(over.layoutFrame.width, 110), @"no room left in a line: over its last column");

      /* Not in a grid any more, and none to begin with. */
      TRNode *was = form;
      was.style = [TRStyle styleWithDeclarations: @"flex-direction: column" error: NULL];
      Lay(was, 400);
      check(near(In(f2, was).origin.x, 0) && f2.layoutFrame.y > 0, @"in a column its subgrids have one column of their own");
      was.style = [TRStyle styleWithDeclarations: @"display: grid; grid-template-columns: auto 1fr; gap: 10px" error: NULL];
      Lay(was, 400);
      check(near(In(f2, was).origin.x, 173), @"...and in a grid again, its");
      NSError *e = nil;
      check([TRStyle styleWithDeclarations: @"grid-template-columns: subgrid 40px" error: &e] == nil && [TRStyle styleWithDeclarations: @"grid-auto-rows: subgrid" error: &e] == nil,
            @"with sizes, or for implicit tracks: an error");
    }
  printf("%s\n", failures ? "SUBGRID FAIL" : "SUBGRID OK");
  return failures != 0;
}
