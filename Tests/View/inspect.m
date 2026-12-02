/* In-app lint and snapshots (TRInspect.h, headless):
   - TRLintFindingsForDocument finds a clipped title and an overlapping
     row at each width, with the element's line and the width, and
     nothing in the clean version;
   - linting several widths in one call gives what one call per width
     gives, in either order (Tests/View/inspect-parity.py compares the
     findings with trellis-render's on real screens);
   - an unknown element, a missing outlet and a missing action come back
     as element, outlet and action findings with their line; the owner
     class is checked without binding anything;
   - no window is left visible and the key window is unchanged;
   - TRSnapshot draws a document at a width, light and dark where the
     platform can force them, and a windowless view.
   Prints INSPECT OK. Timings are printed, not gated. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRInspect.h"
#include <time.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static double Now(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec + ts.tv_nsec / 1e9;
}

static TRMarkupDocument *Doc(NSString *src, NSString *name)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: name error: &err];
  if (d == nil) printf("FAIL parse %s: %s\n", [name UTF8String], [[err localizedDescription] UTF8String]);
  return d;
}

/* rule@width:line #id, sorted: a comparable summary. */
static NSArray *Summary(NSArray<TRLintFinding *> *fs)
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRLintFinding *f in fs)
    [out addObject: [NSString stringWithFormat: @"%@@%g:%lu %@ %@", f.rule, f.width,
                      (unsigned long)f.line, f.path, f.message]];
  return [out sortedArrayUsingSelector: @selector(compare:)];
}

static NSUInteger VisibleWindows(void)
{
  NSUInteger n = 0;
  for (NSWindow *w in [NSApp windows]) if ([w isVisible]) n++;
  return n;
}

@interface Owner : NSObject
@property (nonatomic, strong) NSView *title;
- (void)goNow:(id)sender;
@end
@implementation Owner
- (void)goNow:(id)sender { (void)sender; }
@end

static int gOwnerInits = 0;
@interface CountingOwner : Owner
@end
@implementation CountingOwner
- (instancetype)init { gOwnerInits++; return [super init]; }
@end

static NSString *const kBad =
  @"<column id=\"page\" no-outlet=\"yes\" style=\"padding: 12px; gap: 8px\">\n"
  @"  <row id=\"head\" no-outlet=\"yes\" style=\"gap: 8px\">\n"
  @"    <label id=\"title\" style=\"width: 60px\">Quarterly planning notes for the garden club</label>\n"
  @"    <label id=\"count\" no-outlet=\"yes\">3 new</label>\n"
  @"  </row>\n"
  @"  <row id=\"r1\" no-outlet=\"yes\" style=\"height: 30px\"><label>First row</label></row>\n"
  @"  <row id=\"r2\" no-outlet=\"yes\" style=\"height: 30px; margin-top: -24px\"><label>Second row</label></row>\n"
  @"  <button action=\"goNow:\">Go</button>\n"
  @"</column>\n";

static NSString *const kGood =
  @"<column id=\"page\" no-outlet=\"yes\" style=\"padding: 12px; gap: 8px\">\n"
  @"  <row style=\"gap: 8px\">\n"
  @"    <label id=\"title\" style=\"flex: 1\">Quarterly planning notes</label>\n"
  @"    <label>3 new</label>\n"
  @"  </row>\n"
  @"  <row style=\"height: 30px\"><label>First row</label></row>\n"
  @"  <row style=\"height: 30px\"><label>Second row</label></row>\n"
  @"  <button action=\"goNow:\">Go</button>\n"
  @"</column>\n";

/* Overflows at 340 only: two 200 px labels in a row. */
static NSString *const kWidthy =
  @"<column style=\"padding: 12px; gap: 8px\">\n"
  @"  <row id=\"pair\" style=\"gap: 8px\">\n"
  @"    <label style=\"width: 200px; flex-shrink: 0\">Left side</label>\n"
  @"    <label style=\"width: 200px; flex-shrink: 0\">Right side</label>\n"
  @"  </row>\n"
  @"  <text>A longer paragraph that wraps at narrow widths and not at wide ones, to move what follows.</text>\n"
  @"  <row style=\"height: 20px\"><label>Footer</label></row>\n"
  @"</column>\n";

int main(int argc, const char **argv)
{
  (void)argc; (void)argv;
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSArray *widths = @[@340, @520, @800];
      NSWindow *keyBefore = [NSApp keyWindow];
      NSUInteger visibleBefore = VisibleWindows();

      /* 1. The bad plan's two problems, at every width, with lines. */
      TRMarkupDocument *bad = Doc(kBad, @"bad.trellis");
      TRInspectOptions *o = [TRInspectOptions new];
      o.ownerClass = [Owner class];
      NSArray<TRLintFinding *> *fs = TRLintFindingsForDocument(bad, widths, o);
      int clipped = 0, overlap = 0, linesOK = 1, widthsSeen = 0;
      for (TRLintFinding *f in fs)
        {
          if ([f.rule isEqualToString: TRLintRuleClippedText] && [f.identifier isEqualToString: @"title"])
            { clipped++; if (f.line != 3) linesOK = 0; }
          else if ([f.rule isEqualToString: TRLintRuleOverlap] && [f.identifier isEqualToString: @"r2"])
            { overlap++; if (f.line != 7) linesOK = 0; }
          if (f.width == 340 || f.width == 520 || f.width == 800) widthsSeen++;
        }
      printf("bad plan: %s\n", [[Summary(fs) componentsJoinedByString: @" | "] UTF8String]);
      Expect("clipped title found at each of 3 widths", clipped == 3);
      Expect("overlapping row found at each of 3 widths", overlap == 3);
      Expect("findings carry the element's source line", linesOK && clipped && overlap);
      Expect("every finding carries its width", widthsSeen == (int)[fs count] && [fs count] > 0);
      Expect("clipped-text and overlap are errors",
             [fs count] && [[fs filteredArrayUsingPredicate: [NSPredicate predicateWithFormat: @"severity != %d",
               TRLintSeverityError]] count] == 0);

      /* 2. The clean plan reports nothing. */
      TRMarkupDocument *good = Doc(kGood, @"good.trellis");
      NSArray *gfs = TRLintFindingsForDocument(good, widths, o);
      if ([gfs count]) printf("good plan: %s\n", [[Summary(gfs) componentsJoinedByString: @" | "] UTF8String]);
      Expect("clean plan: no findings at any width", [gfs count] == 0);

      /* 3. Several widths in one call = one call per width. */
      TRMarkupDocument *wd = Doc(kWidthy, @"widthy.trellis");
      NSMutableArray *fresh = [NSMutableArray array];
      for (NSNumber *w in widths) [fresh addObjectsFromArray: TRLintFindingsForDocument(wd, @[w], nil)];
      NSArray *up = TRLintFindingsForDocument(wd, widths, nil);
      NSArray *down = TRLintFindingsForDocument(wd, @[@800, @520, @340], nil);
      printf("widthy: %s\n", [[Summary(fresh) componentsJoinedByString: @" | "] UTF8String]);
      Expect("width-dependent finding present (overflow at 340 only)",
             [[Summary(fresh) componentsJoinedByString: @" "] rangeOfString: @"@340"].location != NSNotFound
             && [[Summary(fresh) componentsJoinedByString: @" "] rangeOfString: @"@800"].location == NSNotFound);
      Expect("several widths in one call = one call per width", [Summary(up) isEqual: Summary(fresh)]);
      Expect("and in descending order too", [Summary(down) isEqual: Summary(fresh)]);

      /* 4. Load errors as findings, with lines; nothing bound. */
      NSArray *e1 = TRLintFindingsForDocument(Doc(@"<column>\n  <mail-lane kind=\"x\"/>\n</column>\n", @"e1"), widths, nil);
      Expect("unknown element: one element finding at line 2",
             [e1 count] == 1 && [[e1[0] rule] isEqualToString: TRLintRuleElement] && [e1[0] line] == 2
             && [e1[0] severity] == TRLintSeverityError);
      NSArray *e2 = TRLintFindingsForDocument(Doc(@"<column>\n\n  <label id=\"nosuch\">x</label>\n</column>\n", @"e2"), widths, o);
      Expect("missing outlet on the owner class: outlet finding at line 3",
             [e2 count] == 1 && [[e2[0] rule] isEqualToString: TRLintRuleOutlet] && [e2[0] line] == 3);
      NSArray *e3 = TRLintFindingsForDocument(Doc(@"<column>\n  <button action=\"launch:\">L</button>\n</column>\n", @"e3"), widths, o);
      Expect("missing action on the owner class: action finding at line 2",
             [e3 count] == 1 && [[e3[0] rule] isEqualToString: TRLintRuleAction] && [e3[0] line] == 2);
      NSArray *e4 = TRLintFindingsForDocument(Doc(@"<column>\n  <button action=\"launch:\">L</button>\n</column>\n", @"e4"), widths, nil);
      Expect("no owner class: outlets and actions not checked", [e4 count] == 0);
      o.ownerClass = [CountingOwner class];
      (void)TRLintFindingsForDocument(bad, widths, o);
      Expect("owner class checked without making an instance", gOwnerInits == 0);
      NSError *le = nil;
      (void)[TRLoader loadDocument: Doc(@"<column>\n  <mail-lane/>\n</column>\n", @"e5") owner: nil error: &le];
      Expect("load error userInfo: kind element, line 2",
             [le.userInfo[TRMarkupErrorKindKey] isEqualToString: @"element"]
             && [le.userInfo[TRMarkupErrorLineKey] integerValue] == 2);

      /* 5. TRLintFindingsForView on a live tree = the document call. */
      TRBoxView *live = [TRLoader loadDocument: bad owner: nil error: NULL];
#ifdef GNUSTEP
      NSWindow *lw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 520, 300)
                                                 styleMask: NSBorderlessWindowMask
                                                   backing: NSBackingStoreBuffered defer: NO];
      [lw setReleasedWhenClosed: NO];
      [lw setContentView: live];
#endif
      [live setFrame: NSMakeRect(0, 0, 520, 300)];
      [live layoutTrellis];
      NSArray *vf = TRLintFindingsForView(live, NSMakeSize(520, 300));
      int vClip = 0;
      for (TRLintFinding *f in vf) if ([f.rule isEqualToString: TRLintRuleClippedText] && f.line == 3) vClip++;
      Expect("lint of a live view finds the clipped title with its line", vClip == 1);
#ifdef GNUSTEP
      [lw close];
#endif

      /* 6. Snapshots. */
      NSError *se = nil;
      NSData *png = [TRSnapshot PNGForDocument: good width: 400 appearance: TRSnapshotAppearanceCurrent
                                      options: nil error: &se];
      NSBitmapImageRep *rep = png ? [NSBitmapImageRep imageRepWithData: png] : nil;
      Expect("PNG of a document at 400 px", rep != nil && [rep pixelsWide] == 400 && [rep pixelsHigh] > 50);
#ifdef GNUSTEP
      NSData *dark = [TRSnapshot PNGForDocument: good width: 400 appearance: TRSnapshotAppearanceDark
                                       options: nil error: &se];
      Expect("GNUstep: dark refused with AppearanceUnavailable",
             dark == nil && [se.domain isEqualToString: TRSnapshotErrorDomain]
             && se.code == TRSnapshotErrorAppearanceUnavailable);
#else
      NSData *lp = [TRSnapshot PNGForDocument: good width: 400 appearance: TRSnapshotAppearanceLight options: nil error: &se];
      NSData *dp = [TRSnapshot PNGForDocument: good width: 400 appearance: TRSnapshotAppearanceDark options: nil error: &se];
      NSBitmapImageRep *lr = lp ? [NSBitmapImageRep imageRepWithData: lp] : nil;
      NSBitmapImageRep *dr = dp ? [NSBitmapImageRep imageRepWithData: dp] : nil;
      NSColor *lc = [[lr colorAtX: 2 y: 2] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
      NSColor *dc = [[dr colorAtX: 2 y: 2] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
      printf("corner: light %.2f, dark %.2f\n", [lc brightnessComponent], [dc brightnessComponent]);
      Expect("macOS: dark snapshot's background is darker than light's",
             lc && dc && [dc brightnessComponent] + 0.3 < [lc brightnessComponent]);
#endif
      NSData *bp = [TRSnapshot PNGForDocument: bad width: 300 appearance: TRSnapshotAppearanceCurrent
                                      options: nil error: &se];
      Expect("a document that loads with findings still snapshots", bp != nil);
      NSData *ep = [TRSnapshot PNGForDocument: Doc(@"<column><mail-lane/></column>", @"e6") width: 300
                                   appearance: TRSnapshotAppearanceCurrent options: nil error: &se];
      Expect("a document that doesn't load: TRSnapshotErrorLoad with the load error under it",
             ep == nil && se.code == TRSnapshotErrorLoad && se.userInfo[NSUnderlyingErrorKey] != nil);
      TRBoxView *loose = [[TRBoxView alloc] initWithStyle: @"background-color: #ff0000"];
      [loose setFrame: NSMakeRect(0, 0, 50, 30)];
      NSBitmapImageRep *lr2 = [TRSnapshot bitmapForView: loose error: &se];
      NSColor *mid = [[lr2 colorAtX: 25 y: 15] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect("a windowless view draws (red box)", mid && [mid redComponent] > 0.9 && [mid greenComponent] < 0.1);
      Expect("and is left with no window or superview, at its frame",
             [loose window] == nil && [loose superview] == nil && NSEqualRects([loose frame], NSMakeRect(0, 0, 50, 30)));

      /* 7. No side effects. */
      Expect("no window left visible", VisibleWindows() == visibleBefore);
      Expect("key window unchanged", [NSApp keyWindow] == keyBefore);

      /* 8. Timings (not gated): a ~150-view plan at 4 widths, one snapshot. */
      NSMutableString *big = [NSMutableString stringWithString: @"<column style=\"padding: 8px; gap: 4px\">\n"];
      for (int i = 0; i < 37; i++)
        [big appendFormat: @"  <row style=\"gap: 6px\"><label style=\"flex: 1\">Thread %d from a sender</label>"
                           @"<label>2h</label><button>Open</button></row>\n", i];
      [big appendString: @"</column>\n"];
      TRMarkupDocument *bd = Doc(big, @"big.trellis");
      (void)TRLintFindingsForDocument(bd, @[@340], nil);   /* warm caches */
      double t0 = Now();
      NSArray *bf = TRLintFindingsForDocument(bd, @[@340, @520, @800, @1200], nil);
      double tl = (Now() - t0) * 1000;
      t0 = Now();
      NSData *bpng = [TRSnapshot PNGForDocument: bd width: 1200 appearance: TRSnapshotAppearanceCurrent options: nil error: NULL];
      double ts = (Now() - t0) * 1000;
      printf("timing: lint 4 widths %.1f ms (%lu findings), snapshot 1200 px %.1f ms (%lu bytes)\n",
             tl, (unsigned long)[bf count], ts, (unsigned long)[bpng length]);

      printf("%s\n", gFail ? "INSPECT FAIL" : "INSPECT OK");
    }
  return gFail ? 1 : 0;
}
