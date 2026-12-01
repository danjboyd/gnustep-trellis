/* The 0.12 API contract (headless):
   - every name deprecated in 0.12 still works and does what its
     replacement does (they warn at compile time; silenced here);
   - the ...error: forms report a bad declaration with a code and apply
     the good ones, the short forms raise;
   - documents parse on several threads while the main thread changes
     the built-in tokens, and min()/max() lengths intern from several
     threads (the engine's process-wide tables are synchronized).
   Prints APICOMPAT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRVirtualBox.h"
#import "TRSplitView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Parser : NSObject
{
@public
  int ok, failed;
}
- (void)run:(id)unused;
@end
@implementation Parser
- (void)run:(id)unused
{
  for (int i = 0; i < 200; i++)
    @autoreleasepool
      {
        NSString *src = [NSString stringWithFormat:
          @"<column class=\"c\"><label id=\"l\" class=\"t\">%d</label></column>\n"
          @"<style> .c { padding: var(--tr-space-m); gap: min(%dpx, 50%%); } "
          @".t { width: max(%dpx, 10%%); } </style>", i, i % 37, i % 41];
        TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: NULL];
        if (d != nil && [[d declarationsForElement: d.root] count] > 0) ok++;
        else failed++;
      }
}
@end

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
      /* TRVirtualScroll* enumerators equal their replacements. */
      Expect("TRVirtualScrollTop == TRVirtualScrollPositionTop",
             TRVirtualScrollTop == TRVirtualScrollPositionTop
             && TRVirtualScrollNearest == TRVirtualScrollPositionNearest
             && TRVirtualScrollCenter == TRVirtualScrollPositionCenter
             && TRVirtualScrollBottom == TRVirtualScrollPositionBottom);

      /* TRVirtualLayout: -init, -isMeasured:, -anchor:after...: */
      TRVirtualLayout *L = [[TRVirtualLayout alloc] init];
      L.width = 300;
      L.itemCount = 50;
      [L setMeasuredHeight: 30 forItem: 3];
      Expect("-[TRVirtualLayout init] is a list; -isMeasured: == -isItemMeasured:",
             L.mode == TRVirtualModeList && [L isMeasured: 3] == [L isItemMeasured: 3] && [L isMeasured: 3]
             && ![L isMeasured: 4]);
      TRVirtualAnchor a = { 10, 5 };
      TRVirtualAnchor x1 = [L anchor: a afterInsertAt: 2 count: 3];
      TRVirtualAnchor y1 = [L anchorByAdjustingAnchor: a forInsertionAtIndex: 2 count: 3];
      TRVirtualAnchor x2 = [L anchor: a afterRemoveAt: 2 count: 3];
      TRVirtualAnchor y2 = [L anchorByAdjustingAnchor: a forRemovalAtIndex: 2 count: 3];
      Expect("-anchor:afterInsertAt:/afterRemoveAt: == the new names",
             x1.item == y1.item && x1.delta == y1.delta && x2.item == y2.item && x2.delta == y2.delta);

      /* TRSplitView.autosave is paneSizesAutosaveName. */
      TRSplitView *sv = [[TRSplitView alloc] initWithDirection: TRSplitDirectionRow];
      sv.autosave = @"compat-test";
      Expect("TRSplitView.autosave sets paneSizesAutosaveName",
             [sv.paneSizesAutosaveName isEqualToString: @"compat-test"] && [sv.autosave isEqualToString: @"compat-test"]);
      sv.paneSizesAutosaveName = nil;

      /* The NSView functions and the category share their settings. */
      NSButton *b = [[NSButton alloc] initWithFrame: NSZeroRect];
      TRSetTabIndex(b, 3);
      TRSetAccessibilityRole(b, @"group");
      TRSetEnabled(b, NO);
      Expect("TRSetTabIndex/Role/Enabled == the NSView (Trellis) members",
             b.tr_tabIndex == 3 && TRTabIndex(b) == 3
             && [b.tr_accessibilityRole isEqualToString: TRAccessibilityRoleGroup] && ![b isEnabled]);
      [b tr_setControlsEnabled: YES];

      /* TRBoxView: -isAnimatingLayout, +reducesMotion still answer. */
      TRBoxView *box = [[TRBoxView alloc] initWithStyle: @"padding: 2px"];
      Expect("TRBoxView animatingLayout and reducesMotion keep their selectors",
             [box isAnimatingLayout] == box.animatingLayout
             && [TRBoxView reducesMotion] == TRBoxView.reducesMotion);
#pragma clang diagnostic pop

      /* Errors: the pairs. */
      NSError *err = nil;
      TRNode *n = [TRNode nodeWithDeclarations: @"width: 10px; widht: 3px" error: &err];
      Expect("+nodeWithDeclarations:error: reports a bad declaration",
             n == nil && err.code == TRStyleErrorInvalidDeclaration
             && [err.domain isEqualToString: TRStyleErrorDomain]);
      n = [TRNode nodeWithDeclarations: @"width: 10px" error: NULL];
      Expect("... and builds a node from good ones", n != nil && n.style.width.value == 10);
      BOOL raised = NO;
      @try { (void)[TRNode nodeWithStyle: @"widht: 3px"]; }
      @catch (NSException *e) { raised = YES; }
      Expect("+nodeWithStyle: still raises", raised);
      NSView *child = [[NSView alloc] initWithFrame: NSZeroRect];
      err = nil;
      BOOL added = [box addSubview: child style: @"width: 20px; hieght: 3px" error: &err];
      Expect("-addSubview:style:error: adds the view, applies the good declarations and reports the bad one",
             !added && [child superview] == box && [box nodeForSubview: child].style.width.value == 20
             && err.code == TRStyleErrorInvalidDeclaration);

      /* Threads: four parsers while the main thread swaps the tokens. */
      NSMutableArray *parsers = [NSMutableArray array], *threads = [NSMutableArray array];
      for (int t = 0; t < 4; t++)
        {
          Parser *p = [Parser new];
          [parsers addObject: p];
          NSThread *th = [[NSThread alloc] initWithTarget: p selector: @selector(run:) object: nil];
          [threads addObject: th];
          [th start];
        }
      NSDictionary *base = [TRMarkupDocument defaultBuiltinCustomProperties];
      BOOL running = YES;
      for (int i = 0; running && i < 4000; i++)
        {
          NSMutableDictionary *d = [base mutableCopy];
          d[@"--tr-space-m"] = [NSString stringWithFormat: @"%dpx", 4 + i % 9];
          [TRMarkupDocument setBuiltinCustomProperties: d];
          running = NO;
          for (NSThread *th in threads) if (![th isFinished]) running = YES;
          usleep(500);
        }
      int ok = 0, failed = 0;
      for (Parser *p in parsers) { ok += p->ok; failed += p->failed; }
      char buf[160];
      snprintf(buf, sizeof buf, "documents parse on 4 threads while the tokens change (%d ok, %d failed)",
               ok, failed);
      Expect(buf, ok == 800 && failed == 0);
      [TRMarkupDocument setBuiltinCustomProperties: base];
    }
  printf(gFail ? "APICOMPAT FAIL (%d)\n" : "APICOMPAT OK\n", gFail);
  return gFail ? 1 : 0;
}
