/* A window resize ends where a fresh layout at the new size ends
   (headless). For each screen given (with its .sample.json), at 1280 and
   340 px wide: load, lay out in a 480 px window, resize the window and
   lay out; then load again and lay out at that size directly. Every
   visible view's frame must be the same both ways. A <virtual> list's
   content is left out (its height is an estimate that depends on what
   was measured), and so are the private subviews of controls and text
   views, which AppKit lays out lazily (on display) on macOS; the
   controls' own frames are compared.

   Then one window per screen goes through a live sequence (Mail AI's
   check): 900, 1600, 1280, 900, 1600, 1000, 1440 px, hiding and showing
   the last pane of the screen's first <split> along the way, and each
   step must match a fresh layout at that size and pane state.

   0.12.0's frame pass skipped a nested box when the engine served it
   from its cache in the last layout, but that layout's frames had not
   always reached the views, so a resized window could keep widths from
   its old size (found by Mail AI: 88 views wrong on Work.trellis).
   Prints RESIZEFRESH OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRSplitView.h"

static void Walk(NSView *v, NSString *p, NSMutableDictionary *out)
{
  if ([v isHiddenOrHasHiddenAncestor]) return;
  out[p] = NSStringFromRect([v frame]);
  if ([v isKindOfClass: [TRVirtualBox class]]) return;
  /* AppKit lays out its controls' and text views' private subviews lazily */
  if ([v isKindOfClass: [NSControl class]] || [v isKindOfClass: [NSTextView class]]) return;
  NSArray *s = [v subviews];
  for (NSUInteger i = 0; i < [s count]; i++)
    Walk(s[i], [p stringByAppendingFormat: @"/%lu", (unsigned long)i], out);
}

static TRSplitView *FirstSplit(NSView *v)
{
  if ([v isKindOfClass: [TRSplitView class]] && [[(TRSplitView *)v panes] count] >= 2) return (TRSplitView *)v;
  for (NSView *c in [v subviews])
    {
      TRSplitView *s = FirstSplit(c);
      if (s) return s;
    }
  return nil;
}

static void SetLastPane(NSView *root, BOOL shown)
{
  TRSplitView *s = FirstSplit(root);
  if (s) [s setHidden: !shown forPane: [[s panes] lastObject]];
}

static NSDictionary *FreshAt(TRMarkupDocument *d, NSDictionary *sample, double w, BOOL shown)
{
  TRBoxView *box = [TRLoader loadDocument: d owner: nil error: NULL];
  if (sample) [TRLoader applySample: sample toView: box error: NULL];
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, w, 900)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: box];
  [box setFrame: NSMakeRect(0, 0, w, 900)];
  SetLastPane(box, shown);
  [box layoutTrellis];
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  Walk(box, @"root", out);
  [win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
  [win close];
  return out;
}

/* The live sequence; returns the number of failing steps (0 without a split). */
static int LiveSequence(NSString *name, TRMarkupDocument *d, NSDictionary *sample, int *steps)
{
  TRBoxView *box = [TRLoader loadDocument: d owner: nil error: NULL];
  if (box == nil) return 0;
  if (sample) [TRLoader applySample: sample toView: box error: NULL];
  if (FirstSplit(box) == nil) return 0;
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1280, 900)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: box];
  [box setFrame: NSMakeRect(0, 0, 1280, 900)];
  [box layoutTrellis];
  double ws[] = {900, 1600, 1280, 900, 1600, 1000, 1440};
  BOOL shown[] = {YES, NO, YES, NO, YES, YES, NO};
  int bad = 0;
  for (int k = 0; k < 7; k++)
    {
      SetLastPane(box, shown[k]);
      [win setContentSize: NSMakeSize(ws[k], 900)];
      [box layoutTrellis];
      NSMutableDictionary *live = [NSMutableDictionary dictionary];
      Walk(box, @"root", live);
      NSDictionary *fresh = FreshAt(d, sample, ws[k], shown[k]);
      int n = 0;
      NSString *example = nil;
      for (NSString *key in fresh)
        if (live[key] && ![fresh[key] isEqual: live[key]])
          if (n++ == 0) example = [NSString stringWithFormat: @"%@ fresh %@, live %@", key, fresh[key], live[key]];
      (*steps)++;
      if (n)
        {
          bad++;
          printf("FAIL %s live step %d (%g px, last pane %s): %d view(s) differ; e.g. %s\n", [name UTF8String], k,
                 ws[k], shown[k] ? "shown" : "hidden", n, [example UTF8String]);
        }
    }
  [win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
  [win close];
  return bad;
}

static NSDictionary *Frames(TRMarkupDocument *d, NSDictionary *sample, double first, double w)
{
  TRBoxView *box = [TRLoader loadDocument: d owner: nil error: NULL];
  if (box == nil) return nil;
  if (sample) [TRLoader applySample: sample toView: box error: NULL];
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, first, 900)
                                              styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: box];
  [box setFrame: NSMakeRect(0, 0, first, 900)];
  [box layoutTrellis];
  if (first != w)
    {
      [win setContentSize: NSMakeSize(w, 900)];
      [box layoutTrellis];
    }
  NSMutableDictionary *out = [NSMutableDictionary dictionary];
  Walk(box, @"root", out);
  [win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
  [win close];
  return out;
}

int main(int argc, const char **argv)
{
  int fails = 0, cases = 0;
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      for (int i = 1; i < argc; i++) @autoreleasepool
        {
          /* A pool per screen: closed windows, their views and backing
             stores go before the next screen. In one pool for the whole
             run they piled up (1.6 GB at -GSScaleFactor 2, past
             check-gui's memory cap). */
          NSString *p = [NSString stringWithUTF8String: argv[i]];
          TRMarkupDocument *d = [TRMarkupDocument documentWithContentsOfFile: p error: NULL];
          if (d == nil) continue;
          NSData *sd = [NSData dataWithContentsOfFile:
            [[p stringByDeletingPathExtension] stringByAppendingPathExtension: @"sample.json"]];
          NSDictionary *sample = sd ? [NSJSONSerialization JSONObjectWithData: sd options: 0 error: NULL] : nil;
          for (NSNumber *w in @[@1280, @340])
            {
              NSDictionary *fresh = Frames(d, sample, [w doubleValue], [w doubleValue]);
              NSDictionary *resized = Frames(d, sample, 480, [w doubleValue]);
              if (fresh == nil || resized == nil) continue;
              cases++;
              int n = 0;
              NSString *example = nil;
              for (NSString *k in fresh)
                if (resized[k] && ![fresh[k] isEqual: resized[k]])
                  {
                    if (n++ == 0)
                      example = [NSString stringWithFormat: @"%@ fresh %@, resized %@", k, fresh[k], resized[k]];
                  }
              printf("%s %s @%g: %d view(s) differ%s%s\n", n ? "FAIL" : "ok  ", [[p lastPathComponent] UTF8String],
                     [w doubleValue], n, n ? "; e.g. " : "", n ? [example UTF8String] : "");
              if (n) fails++;
            }
          int steps = 0;
          int liveBad = LiveSequence([p lastPathComponent], d, sample, &steps);
          if (steps) printf("%s %s: live sequence, %d of %d steps match\n", liveBad ? "FAIL" : "ok  ",
                            [[p lastPathComponent] UTF8String], steps - liveBad, steps);
          fails += liveBad;
        }
      printf("%d screen widths checked\n", cases);
      printf("%s\n", fails || cases == 0 ? "RESIZEFRESH FAIL" : "RESIZEFRESH OK");
    }
  return fails || cases == 0 ? 1 : 0;
}
