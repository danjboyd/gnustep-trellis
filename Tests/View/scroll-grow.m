/* A <scroll>'s content grows when rows are added after loading
   (headless). Rows added to the content box with -addSubview:style: past
   the scroll view's height must make the content box tall enough to
   hold them, whether the scheduled layout runs or -layoutTrellis is
   called on the content box or on the outer root, and the last row must
   be reachable by scrolling. Found by Mail AI: the content box kept the
   clip's height, so rows below it were cut off. Prints SCROLLGROW OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static void AddRows(TRBoxView *slot, int from, int n)
{
  for (int i = from; i < from + n; i++)
    {
      TRBoxView *row = [[TRBoxView alloc] initWithStyle: @"height: 40px; background-color: #e8e8e8"];
      [row addSubview: TestLabel([NSString stringWithFormat: @"Row %d", i]) style: @""];
      [slot addSubview: row style: nil];
    }
}

static CGFloat Bottom(TRBoxView *slot)
{
  NSView *last = [[slot subviews] lastObject];
  return NSMaxY([last convertRect: [last bounds] toView: [slot superview]]);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column><scroll id=\"sc\" no-outlet=\"yes\" style=\"height: 200px\"><column id=\"rows\" no-outlet=\"yes\" style=\"gap: 4px\"/></scroll></column>"
                                                           name: @"g.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: doc owner: nil error: &err];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 400)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 400)];
      [root layoutTrellis];
      TRScrollBox *sc = (TRScrollBox *)[TRLoader viewWithIdentifier: @"sc" inView: root];
      TRBoxView *slot = (TRBoxView *)[TRLoader viewWithIdentifier: @"rows" inView: root];
      TRBoxView *content = [sc contentBox];

      /* 1. Rows added, the scheduled layout runs. */
      AddRows(slot, 0, 12);
      Turn();
      CGFloat need = Bottom(slot);
      Expect("scheduled layout: the content box grows to hold every row",
             NSHeight([content frame]) >= need && need > 400);

      /* 2. More rows, -layoutTrellis on the content box. */
      AddRows(slot, 12, 6);
      [content layoutTrellis];
      need = Bottom(slot);
      Expect("-layoutTrellis on the content box: it grows", NSHeight([content frame]) >= need);

      /* 3. More rows, -layoutTrellis on the outer root. */
      AddRows(slot, 18, 6);
      [root layoutTrellis];
      need = Bottom(slot);
      Expect("-layoutTrellis on the outer root: the content grows too", NSHeight([content frame]) >= need);

      /* 4. The last row can be scrolled to. */
      NSView *last = [[slot subviews] lastObject];
      [last scrollRectToVisible: [last bounds]];
      NSRect visible = [[sc contentView] documentVisibleRect];
      NSRect lastInDoc = [last convertRect: [last bounds] toView: content];
      Expect("the last row scrolls into view", NSContainsRect(visible, NSIntegralRect(lastInDoc))
             || NSIntersectsRect(visible, lastInDoc));

      /* 5. Rows removed: the content shrinks back (not below the clip). */
      while ([[slot subviews] count] > 2) [[[slot subviews] lastObject] removeFromSuperview];
      [content layoutTrellis];
      Expect("rows removed: the content shrinks to the clip's height",
             fabs(NSHeight([content frame]) - [sc contentSize].height) < 1);
      [w close];
    }
  printf("%s\n", gFail ? "SCROLLGROW FAIL" : "SCROLLGROW OK");
  return gFail ? 1 : 0;
}
