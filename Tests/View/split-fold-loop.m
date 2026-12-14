/* A split whose pane comes or goes on every pass must not recurse
   (headless). The pack gallery's sidebar-list-detail overflowed the
   stack under Adwaita and Gumdrop: TRSplitView -applySizes scheduled a
   layout each pass (a collapse-below="auto" pane flipping), and the
   key-view loop rebuild inside -layoutRootBody ran it at once, again and
   again. Now:
   - a layout scheduled while the key-view loop is rebuilt waits for the
     run loop (no recursion, whatever the split does);
   - a folded pane unfolds only with some room to spare, so it can't flip
     at one width;
   - but what the rebuild scheduled is laid out once, straight after it
     (Mail's first paint, +60 ms since 34936789; its case isn't reproduced
     here): a window whose first layout folds its sidebar is settled when
     -layoutTrellis returns, and the flipping split above still doesn't
     nest layouts.
   Prints SPLITFOLD OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"
#import "TRRoles.h"
#import <objc/runtime.h>

@interface TRBoxView (SplitFoldPending)
- (BOOL)layoutPending;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* -syncStyleHidden that always reports a pane coming or going. */
static IMP gSync;
static BOOL gFlip;
static int gSyncCalls;
static BOOL FlippingSync(id self, SEL _cmd)
{
  BOOL r = ((BOOL (*)(id, SEL))gSync)(self, _cmd);
  gSyncCalls++;
  return gFlip ? YES : r;
}

/* How deep -layoutTrellis nests. */
static IMP gLayout;
static int gDepth, gMaxDepth;
static void CountingLayout(id self, SEL _cmd)
{
  gDepth++;
  if (gDepth > gMaxDepth) gMaxDepth = gDepth;
  if (gDepth < 200) ((void (*)(id, SEL))gLayout)(self, _cmd);
  gDepth--;
}

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Method m = class_getInstanceMethod([TRSplitView class], @selector(syncStyleHidden));
      gSync = method_setImplementation(m, (IMP)FlippingSync);
      Method lm = class_getInstanceMethod([TRBoxView class], @selector(layoutTrellis));
      gLayout = method_setImplementation(lm, (IMP)CountingLayout);

      NSString *src =
        @"<column style=\"flex-grow: 1\">"
        @"<split id=\"sp\" no-outlet=\"yes\" kind=\"sidebar\" collapse-below=\"auto\" style=\"flex-grow: 1\">"
        @"<column id=\"side\" no-outlet=\"yes\" style=\"width: 200px\"><button title=\"One\" action=\"noop:\"/></column>"
        @"<column id=\"main\" no-outlet=\"yes\"><field id=\"f\" no-outlet=\"yes\" placeholder=\"Main\"/></column>"
        @"</split></column>";
      NSError *err = nil;
      TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err]
                                        owner: nil options: nil error: &err];
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 800, 400)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box layoutTrellis];
      Turn(0.05);

      /* Every pass "a pane came or went": layouts follow one another on
         the run loop, never inside each other. */
      gFlip = YES;
      gMaxDepth = 0;
      gSyncCalls = 0;
      [box setFrame: NSMakeRect(0, 0, 780, 400)];
      [box layoutTrellis];
      Turn(0.2);
      gFlip = NO;
      Turn(0.05);
      Expect("a split that reports a pane coming or going on every pass doesn't nest layouts (no recursion)",
             gMaxDepth < 8);
      Expect("...and its passes did run", gSyncCalls > 0);
      printf("     max -layoutTrellis depth %d, %d split passes\n", gMaxDepth, gSyncCalls);

      /* Hysteresis: find the width the sidebar folds at, then a little
         wider stays folded and comfortably wider unfolds. */
      method_setImplementation(m, gSync);
      TRSplitView *sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: box];
      NSView *side = [TRLoader viewWithIdentifier: @"side" inView: box];
      CGFloat foldAt = 0;
      for (CGFloat W = 800; W >= 300; W -= 4)
        {
          [w setContentSize: NSMakeSize(W, 400)];
          [box layoutTrellis];
          if ([side isHiddenOrHasHiddenAncestor] || [side superview] == nil) { foldAt = W; break; }
        }
      Expect("the sidebar folds when the window gets narrow", foldAt > 0);
      [w setContentSize: NSMakeSize(foldAt + 8, 400)];
      [box layoutTrellis];
      BOOL stillFolded = [side isHiddenOrHasHiddenAncestor] || [side superview] == nil;
      [w setContentSize: NSMakeSize(foldAt + 40, 400)];
      [box layoutTrellis];
      BOOL back = !([side isHiddenOrHasHiddenAncestor] || [side superview] == nil);
      Expect("folded, 8pt wider than where it folded: still folded (no flip at one width)", stillFolded);
      Expect("40pt wider: it unfolds", back);
      (void)sp;
      [w close];

      /* A pack whose split-pane kind only sets a colour keeps the
         fallback's width: the sidebar starts near 220, not half. */
      {
        NSError *pe = nil;
        TRRolePack *cp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><kind element=\"split-pane\" name=\"sidebar\">background-color: #336699</kind></components>"
                                                         name: @"colour pack" error: &pe];
        [TRRolePack registerPack: cp forTheme: [TRRolePack activeThemeName]];
        NSString *s2 = @"<column style=\"flex-grow: 1\"><split id=\"sp2\" no-outlet=\"yes\" kind=\"sidebar\" style=\"flex-grow: 1\">"
          @"<column id=\"side2\" no-outlet=\"yes\"><label>Nav</label></column>"
          @"<column no-outlet=\"yes\"><label>Main</label></column></split></column>";
        TRBoxView *b2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: s2 name: @"c.trellis" error: &err]
                                         owner: nil options: nil error: &err];
        [b2 setFrame: NSMakeRect(0, 0, 900, 400)];
        [b2 layoutTrellis];
        CGFloat sw = NSWidth([[TRLoader viewWithIdentifier: @"side2" inView: b2] frame]);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        Expect("a pack's colour-only split-pane kind keeps the fallback's sidebar width (not half)", sw > 150 && sw < 300);
        if (!(sw > 150 && sw < 300)) printf("     sidebar width %.0f of 900\n", sw);
      }
      /* A narrow window: the first layout folds the sidebar (the split
         schedules a layout during the key-view loop rebuild). It's settled
         when -layoutTrellis returns. */
      {
        NSString *s3 =
          @"<column style=\"flex-grow: 1\">"
          @"<split id=\"sp3\" no-outlet=\"yes\" kind=\"sidebar\" collapse-below=\"auto\" style=\"flex-grow: 1\">"
          @"<column id=\"side3\" no-outlet=\"yes\" style=\"width: 200px\"><button title=\"One\" action=\"noop:\"/></column>"
          @"<column no-outlet=\"yes\"><field no-outlet=\"yes\" placeholder=\"Main\"/></column>"
          @"</split></column>";
        TRBoxView *b3 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: s3 name: @"n.trellis" error: &err]
                                         owner: nil options: nil error: &err];
        NSWindow *w3 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 380, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
        [w3 setReleasedWhenClosed: NO];
        [w3 setContentView: b3];
        [b3 layoutTrellis];
        NSView *side3 = [TRLoader viewWithIdentifier: @"side3" inView: b3];
        BOOL folded = [side3 isHiddenOrHasHiddenAncestor] || [side3 superview] == nil;
        Expect("a window whose first layout folds its sidebar is settled when -layoutTrellis returns (no layout left for the run loop)",
               folded && ![b3 layoutPending]);
        if (!folded || [b3 layoutPending]) printf("     folded %d, layout pending %d\n", folded, [b3 layoutPending]);
        [w3 close];
      }
    }
  printf("%s\n", gFail ? "SPLITFOLD FAIL" : "SPLITFOLD OK");
  return gFail ? 1 : 0;
}
