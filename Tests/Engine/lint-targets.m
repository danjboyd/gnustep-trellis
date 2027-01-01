/* The touch-target lint (WCAG 2.2, 2.5.8): small controls are flagged
   only when their 24 px circle reaches another target; hidden controls,
   non-interactive views and targets in another scroller don't count.
   Also the split-pane-margin rule on frame dumps without a style.
   Prints LINTTARGETS OK. */
#import <Foundation/Foundation.h>
#import "TRLint.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

static NSDictionary *Box(double x, double y, double w, double h, NSArray *kids, NSDictionary *extra)
{
  NSMutableDictionary *d = [@{@"class": @"TRBoxView", @"x": @(x), @"y": @(y), @"width": @(w), @"height": @(h)} mutableCopy];
  if (kids) d[@"children"] = kids;
  [d addEntriesFromDictionary: extra ?: @{}];
  return d;
}

static NSDictionary *Btn(NSString *ident, double x, double y, double w, double h)
{
  return @{@"class": @"NSButton", @"id": ident, @"interactive": @YES,
           @"x": @(x), @"y": @(y), @"width": @(w), @"height": @(h)};
}

static NSUInteger Covers(NSArray *kids)
{
  NSUInteger n = 0;
  for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 400, 300, kids, nil), 400, 300))
    if ([f[@"rule"] isEqualToString: @"transform-covers"]) n++;
  return n;
}

static NSUInteger Targets(NSArray *kids)
{
  NSUInteger n = 0;
  for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 400, 300, kids, nil), 400, 300))
    if ([f[@"rule"] isEqualToString: @"touch-target"]) n++;
  return n;
}

int main(void)
{
  @autoreleasepool
    {
      Expect("24x24 targets touching each other pass", Targets(@[Btn(@"a", 0, 0, 24, 24), Btn(@"b", 24, 0, 24, 24)]) == 0);
      Expect("16x16 icons 2 px apart are flagged (both)",
             Targets(@[Btn(@"a", 0, 0, 16, 16), Btn(@"b", 18, 0, 16, 16)]) == 2);
      Expect("16x16 icons 30 px apart pass (spacing exception)",
             Targets(@[Btn(@"a", 0, 0, 16, 16), Btn(@"b", 30, 0, 16, 16)]) == 0);
      Expect("22 px tall push buttons in a row with a gap pass",
             Targets(@[Btn(@"a", 0, 0, 90, 22), Btn(@"b", 96, 0, 90, 22)]) == 0);
      Expect("22 px tall rows stacked 1 px apart are flagged",
             Targets(@[Btn(@"a", 0, 0, 120, 22), Btn(@"b", 0, 23, 120, 22)]) == 2);
      Expect("a small target near a big one: flagged within 12 px, not at 12",
             Targets(@[Btn(@"a", 0, 0, 16, 16), Btn(@"big", 18, 0, 80, 30)]) == 1 && Targets(@[Btn(@"a", 0, 0, 16, 16), Btn(@"big", 20, 0, 80, 30)]) == 0);
      NSMutableDictionary *hidden = [Btn(@"b", 18, 0, 16, 16) mutableCopy];
      hidden[@"hidden"] = @YES;
      Expect("hidden controls don't count", Targets(@[Btn(@"a", 0, 0, 16, 16), hidden]) == 0);
      NSDictionary *label = @{@"class": @"NSTextField", @"x": @18, @"y": @0, @"width": @40, @"height": @16};
      Expect("non-interactive views don't count", Targets(@[Btn(@"a", 0, 0, 16, 16), label]) == 0);
      NSDictionary *scroller = Box(0, 20, 200, 100, @[Box(0, 0, 200, 400, @[Btn(@"in", 0, -18, 16, 16)], nil)],
                                   @{@"overflow": @"scroll"});
      Expect("targets in another scroller don't count",
             Targets(@[Btn(@"out", 0, 0, 16, 16), scroller]) == 0);
      /* Workforce: legacy frame dumps without a style field. */
      NSUInteger (^SplitMargins)(id) = ^NSUInteger(id style) {
        NSDictionary *pane = Box(0, 0, 100, 100, nil, style ? @{@"style": style} : nil);
        NSMutableDictionary *split = [Box(0, 0, 100, 100, @[pane], nil) mutableCopy];
        split[@"class"] = @"TRSplitView";
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(split, 100, 100))
          if ([f[@"rule"] isEqualToString: @"split-pane-margin"]) n++;
        return n;
      };
      Expect("split-pane-margin: a pane with no style, an empty or a non-string one isn't flagged",
             SplitMargins(nil) == 0 && SplitMargins(@"") == 0 && SplitMargins(@42) == 0);
      Expect("split-pane-margin: a pane with margin is still flagged", SplitMargins(@"margin: 4px") == 1);
      NSUInteger (^Squeezed)(double) = ^NSUInteger(double mainWidth) {
        NSMutableDictionary *split = [Box(0, 0, 600, 100, @[Box(0, 0, mainWidth, 100, nil, nil),
                                                           Box(mainWidth + 1, 0, 600 - mainWidth - 1, 100, nil, nil)], nil) mutableCopy];
        split[@"class"] = @"TRSplitView";
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(split, 600, 100))
          if ([f[@"rule"] isEqualToString: @"split-pane-squeezed"]) n++;
        return n;
      };
      Expect("split-pane-squeezed: a shown pane with no width is flagged, one with room isn't",
             Squeezed(0) == 1 && Squeezed(200) == 0);
      NSUInteger (^Overlaps)(BOOL) = ^NSUInteger(BOOL allowed) {
        NSMutableDictionary *stack = [Box(0, 0, 60, 24, @[Box(0, 0, 24, 24, nil, nil), Box(18, 0, 24, 24, nil, nil)], nil) mutableCopy];
        if (allowed) stack[@"overlaps"] = @"allowed";
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 100, 50, @[stack], nil), 100, 50))
          if ([f[@"rule"] isEqualToString: @"overlap"]) n++;
        return n;
      };
      Expect("overlap: children that overlap are flagged, unless their box allows it (an avatar-group)",
             Overlaps(NO) == 1 && Overlaps(YES) == 0);
      NSUInteger (^Clipped)(BOOL, double) = ^NSUInteger(BOOL ellipsizes, double height) {
        NSMutableDictionary *l = [@{@"class": @"NSTextField", @"x": @0, @"y": @0, @"width": @80, @"height": @(height),
                                    @"text": @"Wants to run a script", @"needed": @{@"width": @150, @"height": @15}} mutableCopy];
        if (ellipsizes) l[@"ellipsizes"] = @YES;
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 200, 100, @[l], nil), 200, 100))
          if ([f[@"rule"] isEqualToString: @"clipped-text"]) n++;
        return n;
      };
      Expect("clipped-text: a label meant to end in an ellipsis isn't flagged for width, still is for height",
             Clipped(NO, 15) == 1 && Clipped(YES, 15) == 0 && Clipped(YES, 10) == 1);
      NSUInteger (^IconButton)(BOOL) = ^NSUInteger(BOOL iconOnly) {
        NSMutableDictionary *b = [@{@"class": @"NSButton", @"x": @0, @"y": @0, @"width": @24, @"height": @24,
                                    @"intrinsic": @{@"width": @12, @"height": @12}} mutableCopy];
        if (iconOnly) b[@"iconOnly"] = @YES;
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 100, 50, @[b], nil), 100, 50))
          if ([f[@"rule"] isEqualToString: @"stretched"]) n++;
        return n;
      };
      Expect("stretched: a push button twice its height is flagged; a flat icon button padded to a 24px target isn't",
             IconButton(NO) == 1 && IconButton(YES) == 0);
      /* A 1-point line is one pixel, 0.8 points, where a point is 1.25. */
      NSUInteger (^Collapsed)(id, double) = ^NSUInteger(id pixel, double h) {
        NSMutableDictionary *t = [Box(0, 0, 200, 100, @[@{@"class": @"NSBox", @"x": @0, @"y": @0, @"width": @80, @"height": @(h)}], nil) mutableCopy];
        if (pixel) t[@"pixelSize"] = pixel;
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(t, 200, 100)) if ([f[@"rule"] isEqualToString: @"collapsed"]) n++;
        return n;
      };
      Expect("collapsed: a line of one device pixel isn't, where a pixel is less than a point; thinner is, and so is 0.8 elsewhere",
             Collapsed(@0.8, 0.8) == 0 && Collapsed(@0.8, 0.5) == 1 && Collapsed(nil, 0.8) == 1 && Collapsed(nil, 1) == 0);
      /* A text's need is rounded up to whole points, its frame is whole pixels. */
      NSUInteger (^Cut)(id, double) = ^NSUInteger(id pixel, double w) {
        NSMutableDictionary *t = [Box(0, 0, 200, 100, @[@{@"class": @"NSTextField", @"text": @"Some words", @"x": @0, @"y": @0, @"width": @(w), @"height": @20,
                                                          @"needed": @{@"width": @84, @"height": @20}}], nil) mutableCopy];
        if (pixel) t[@"pixelSize"] = pixel;
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(t, 200, 100)) if ([f[@"rule"] isEqualToString: @"clipped-text"]) n++;
        return n;
      };
      Expect("clipped-text: less than a point too narrow isn't, where a pixel is less than a point; a whole point is, and so is 0.8 elsewhere",
             Cut(@0.8, 83.2) == 0 && Cut(@0.8, 83) == 1 && Cut(nil, 83.2) == 1 && Cut(nil, 84) == 0);
      NSUInteger (^LabelPads)(NSString *, id) = ^NSUInteger(NSString *cls, id style) {
        NSMutableDictionary *l = [@{@"class": cls, @"x": @0, @"y": @0, @"width": @80, @"height": @20} mutableCopy];
        if (style) l[@"style"] = style;
        NSUInteger n = 0;
        for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 200, 100, @[l], nil), 200, 100))
          if ([f[@"rule"] isEqualToString: @"label-padding"]) n++;
        return n;
      };
      Expect("label-padding: a label with padding is flagged (longhand, shorthand, logical, a rich label)",
             LabelPads(@"NSTextField", @"padding-left: 10px; padding-top: 0px") == 1 && LabelPads(@"NSTextField", @"padding: 0 4px") == 1
             && LabelPads(@"NSTextField", @"color: red; padding-inline-start: 6px") == 1 && LabelPads(@"TRRichLabel", @"padding: 2px") == 1);
      Expect("label-padding: zero padding, no style, a textarea or a box aren't flagged",
             LabelPads(@"NSTextField", @"padding-left: 0px; padding-top: 0px") == 0 && LabelPads(@"NSTextField", nil) == 0
             && LabelPads(@"NSTextField", @42) == 0 && LabelPads(@"TRTextArea", @"padding: 6px") == 0
             && LabelPads(@"TRBoxView", @"padding: 6px") == 0 && LabelPads(@"NSTextField", @"margin: 4px") == 0);
      NSArray *f = TRLintFrameTree(Box(0, 0, 400, 300, @[Btn(@"close", 0, 0, 16, 16), Btn(@"pin", 18, 0, 16, 16)], nil), 400, 300);
      NSString *msg = [f count] ? f[0][@"message"] : @"";
      Expect("the message names the target, its size and the neighbour",
             [msg rangeOfString: @"#close"].location != NSNotFound && [msg rangeOfString: @"16x16"].location != NSNotFound
             && [msg rangeOfString: @"#pin"].location != NSNotFound && [f[0][@"severity"] isEqualToString: @"warning"]);
      if ([msg length]) printf("     %s\n", [msg UTF8String]);
      NSArray<TRLintFinding *> *objs = TRLintFindings(Box(0, 0, 400, 300,
        @[Btn(@"close", 0, 0, 16, 16), Btn(@"pin", 18, 0, 16, 16)], nil), 400, 300);
      TRLintFinding *first = [objs count] ? objs[0] : nil;
      Expect("TRLintFindings: the same findings as objects",
             [objs count] == [f count] && [first.rule isEqualToString: TRLintRuleTouchTarget]
             && first.severity == TRLintSeverityWarning && [first.identifier isEqualToString: @"close"]
             && [first.message isEqualToString: msg]
             && [first.dictionaryRepresentation isEqualToDictionary: f[0]]);

      /* transform-covers: 100 by 20 at (50, 50) turned a quarter is 20 by 100. */
      NSDictionary *turned = Box(50, 50, 100, 20, nil, @{ @"transform": @"rotate(90deg)" });
      Expect("a turned view over a later sibling", Covers(@[ turned, Box(50, 80, 100, 20, nil, nil) ]) == 1);
      Expect("...one before it is under it anyway", Covers(@[ Box(50, 80, 100, 20, nil, nil), turned ]) == 0);
      Expect("...one it doesn't reach, or that's hidden", Covers(@[ turned, Box(120, 80, 100, 20, nil, nil), Box(50, 80, 100, 20, nil, @{ @"hidden": @YES }) ]) == 0);
      Expect("...not turned after all", Covers(@[ Box(50, 50, 100, 20, nil, @{ @"transform": @"rotate(360deg)" }), Box(50, 60, 100, 20, nil, nil) ]) == 0);
    }
  /* clipped-text: a static label's cut value is an error; an editable
     field scrolls its value while edited, so only its height counts. */
  {
    NSDictionary *(^Field)(BOOL) = ^NSDictionary *(BOOL editable) {
      return @{@"class": @"NSTextField", @"x": @0, @"y": @0, @"width": @148, @"height": @22,
               @"text": @"Alexandria Morgan-Parker", @"editable": @(editable),
               @"needed": @{@"width": @203, @"height": @22}};
    };
    NSUInteger staticCut = 0, editCut = 0;
    for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 340, 100, @[Field(NO)], nil), 340, 100))
      if ([f[@"rule"] isEqualToString: @"clipped-text"]) staticCut++;
    for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 340, 100, @[Field(YES)], nil), 340, 100))
      if ([f[@"rule"] isEqualToString: @"clipped-text"]) editCut++;
    Expect("clipped-text: a static label's cut text is reported", staticCut == 1);
    Expect("clipped-text: an editable field's long value isn't (it scrolls while edited)", editCut == 0);
  }
  /* narrow-text: a wrapping label squeezed to a few characters a line
     (winuitheme's stress banner); a label at a sane width isn't. */
  {
    NSDictionary *(^Label)(double) = ^NSDictionary *(double w) {
      return @{@"class": @"NSTextField", @"x": @0, @"y": @0, @"width": @(w), @"height": @200,
               @"text": @"The connection to the server was lost",
               @"intrinsic": @{@"width": @240, @"height": @17}, @"needed": @{@"width": @(w), @"height": @200}};
    };
    NSUInteger squeezed = 0, fine = 0;
    for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 340, 300, @[Label(20)], nil), 340, 300))
      if ([f[@"rule"] isEqualToString: @"narrow-text"]) squeezed++;
    for (NSDictionary *f in TRLintFrameTree(Box(0, 0, 340, 300, @[Label(120)], nil), 340, 300))
      if ([f[@"rule"] isEqualToString: @"narrow-text"]) fine++;
    Expect("narrow-text: a label wrapping ~3 characters a line in a 20-wide column is reported", squeezed == 1);
    Expect("narrow-text: the same label at 120 wide (~18 a line) isn't", fine == 0);
  }
  printf(gFail ? "LINTTARGETS FAIL\n" : "LINTTARGETS OK\n");
  return gFail ? 1 : 0;
}
