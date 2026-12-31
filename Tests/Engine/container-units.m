/* cqw, cqh, cqi, cqb, cqmin, cqmax (0.17): each against its container, in
   calc() and clamp(), inwards from container to container, with @container
   rules and later declarations over them, through a resize; and a container
   sized by them ends, the same each time, and says so once.
   Prints CQUNITS OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"
#include <unistd.h>
extern int TRMathSlotsInUse(void);

TRStyle *TRStartingStyle(TRNode *n);   /* TRContainerQuery.m */

static int failures = 0;
static void check(BOOL ok, NSString *what)
{
  if (!ok) failures++;
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
}
static BOOL near(double a, double b) { return fabs(a - b) < 0.02; }

static TRNode *N(NSString *decl, NSArray *kids)
{
  TRNode *n = [TRNode nodeWithStyle: decl children: kids];
  n.pixelScale = 0;
  return n;
}
static void Lay(TRNode *r, double w, double h) { [r layoutWithAvailableSize: TRSizeMake(w, h) direction: TRDirectionLTR]; }

/* A declaration's width on an item in a 400x200 size container with 10px
   of padding: 380x180 inside. */
static double In(NSString *decl)
{
  TRNode *c = N([NSString stringWithFormat: @"flex-shrink: 0; %@", decl], nil);
  Lay(N(@"width: 400px; height: 200px; padding: 10px; container-type: size", @[ c ]), 400, 200);
  return c.layoutFrame.width;
}

int main(void)
{
  @autoreleasepool
    {
      check(near(In(@"width: 10cqw"), 38) && near(In(@"width: 10cqi"), 38), @"cqw and cqi: of the container's content width");
      check(near(In(@"width: 10cqh"), 18) && near(In(@"width: 10cqb"), 18), @"cqh and cqb: of its height");
      check(near(In(@"width: 10cqmin"), 18) && near(In(@"width: 10cqmax"), 38), @"cqmin and cqmax");
      check(near(In(@"width: calc(50cqw - 2 * 5cqh)"), 172) && near(In(@"width: clamp(20px, 4cqi, 30px)"), 20)
            && near(In(@"width: MIN(100CQW, 33.5cqw)"), 127.3), @"in calc(), clamp() and min(), in capitals, with a fraction");
      check(near(In(@"width: 10cqw; width: 50px"), 50) && near(In(@"width: 50px; width: 10cqw"), 38)
            && near(In(@"padding: 0 5cqw; padding-left: 1px; width: 0; box-sizing: content-box"), 20), @"the last declaration counts, longhand over shorthand");
      check([TRStyle styleWithDeclarations: @"width: 5cqx" error: NULL] == nil && [TRStyle styleWithDeclarations: @"width: cqw" error: NULL] == nil,
            @"no such unit: an error");

      /* cqh looks past an inline-size container; three containers deep. */
      TRNode *leaf = N(@"width: 50cqw; height: 10cqh; flex-shrink: 0", nil);
      TRNode *c3 = N(@"width: 50cqw; container-type: inline-size; flex-shrink: 0; flex-direction: column", @[ leaf ]);
      TRNode *c2 = N(@"width: 50cqw; container-type: inline-size; flex-shrink: 0; flex-direction: column", @[ c3 ]);
      TRNode *root = N(@"container-type: size; flex-direction: column", @[ c2 ]);
      Lay(root, 800, 400);
      check(near(c2.layoutFrame.width, 400) && near(c3.layoutFrame.width, 200) && near(leaf.layoutFrame.width, 100) && near(leaf.layoutFrame.height, 40),
            @"containers in containers, and cqh of the nearest with a size");
      Lay(root, 400, 200);
      check(near(leaf.layoutFrame.width, 50) && near(leaf.layoutFrame.height, 20), @"a resize goes all the way in");
      Lay(root, 400, 200);
      check(near(leaf.layoutFrame.width, 50), @"...and laid out again it stays");

      /* With @container, both ways round, and a style set later. */
      TRNode *q = N(@"width: 10cqw; flex-shrink: 0", nil);
      [q addConditionalStyle: @"width: 20cqw" when: @"(min-width: 500px)" error: NULL];
      TRNode *r = N(@"container-type: inline-size", @[ q ]);
      Lay(r, 400, 100);
      double a = q.layoutFrame.width;
      Lay(r, 600, 100);
      double b = q.layoutFrame.width;
      Lay(r, 300, 100);
      check(near(a, 40) && near(b, 120) && near(q.layoutFrame.width, 30), @"@container over them, and back");
      q.style = [TRStyle styleWithDeclarations: @"width: 50cqw; flex-shrink: 0" error: NULL];
      check(near(q.style.width.value, 150), @"a new style starts from the size it knows");
      TRStyle *was = q.style;
      Lay(r, 200, 100);
      check(near(q.layoutFrame.width, 100) && q.style != was, @"another size is another style, as views go by");

      [q addConditionalStyle: @"opacity: 0" when: @"(-tr-starting)" error: NULL];
      Lay(r, 200, 100);
      check(near(TRStartingStyle(q).width.value, 100), @"what @starting-style starts from has them too");

      /* A container as wide as what's in it. */
      char path[] = "/tmp/cq-units-XXXXXX";
      int fd = mkstemp(path), err = dup(2);
      dup2(fd, 2);
      TRNode *half = N(@"width: 50cqw; flex-shrink: 0", nil), *fixed = N(@"width: 100px; flex-shrink: 0", nil);
      TRNode *chased = N(@"container-type: inline-size; flex-shrink: 0", @[ fixed, half ]);
      chased.identifier = @"chased";
      TRNode *over = N(@"width: 120cqw; flex-shrink: 0", nil), *ten = N(@"width: 10px; flex-shrink: 0", nil);
      TRNode *grows = N(@"container-type: inline-size; flex-shrink: 0", @[ ten, over ]);
      grows.identifier = @"grows";
      TRNode *top = N(@"flex-direction: row", @[ chased, grows ]);
      Lay(top, 1000, 100);
      double w1 = chased.layoutFrame.width, g1 = grows.layoutFrame.width;
      BOOL whole = near(100 + half.layoutFrame.width, w1) && near(10 + over.layoutFrame.width, g1);
      for (int i = 0; i < 20; i++) { [top markDirty]; Lay(top, 1000, 100); }
      fflush(stderr);
      dup2(err, 2);
      NSString *log = [NSString stringWithContentsOfFile: @(path) encoding: NSUTF8StringEncoding error: NULL];
      close(fd);
      unlink(path);
      check(w1 > 190 && w1 <= 200 && g1 < 400, @"a container sized by its own units ends");
      check(whole, @"...with the values it was laid out with");
      check(near(chased.layoutFrame.width, w1) && near(grows.layoutFrame.width, g1), @"...the same after twenty more layouts");
      check([[log componentsSeparatedByString: @"container chased "] count] == 2, @"...and says so once, by name");
      chased.style = [TRStyle styleWithDeclarations: @"container-type: inline-size; flex-shrink: 0; width: 300px" error: NULL];
      grows.style = [TRStyle styleWithDeclarations: @"container-type: inline-size; flex-shrink: 0; width: 50px" error: NULL];
      Lay(top, 1000, 100);
      check(near(half.layoutFrame.width, 150) && near(over.layoutFrame.width, 60), @"with a width of its own it's right");
    }
  /* min() with a % in it is kept as an expression: one a style, not one
     for every width there ever was. */
  int slots = TRMathSlotsInUse();
  @autoreleasepool
    {
      TRNode *part = N(@"width: min(20cqw, 50%); height: 10px", nil), *same = N(@"width: min(300px, 50%); height: 10px", nil);
      TRNode *box = N(@"container-type: inline-size; align-items: flex-start", @[ part, same ]);
      BOOL right = YES;
      for (int i = 0; i < 2000; i++)
        @autoreleasepool {
          double w = 100 + i * 0.5;
          Lay(box, w, 100);
          TRStyle *copy = [part.style copy];
          right = right && near(part.layoutFrame.width, w * 0.2) && near(same.layoutFrame.width, MIN(300, w / 2));
          part.style = copy;
        }
      Lay(box, 700, 100);
      check(right && near(part.layoutFrame.width, 140), @"min() of cqw and %, at 2000 widths");
      check(TRMathSlotsInUse() - slots <= 3, @"...holds on to no more expressions than there are");
    }
  check(TRMathSlotsInUse() - slots <= 1, @"...and to none once its style is gone");
  printf("%s\n", failures ? "CQUNITS FAIL" : "CQUNITS OK");
  return failures != 0;
}
