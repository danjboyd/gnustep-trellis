/* <window-header keep-row="yes"> (headless; make check-gui runs it at 1x
   and 1.5x; aimanager-next): a page whose header has no items keeps the
   row where the header is a row inside the window, so that what's below
   stays where it is from page to page. A sidebar moved up by about its
   own row's height there, and a double click on one entry pressed the
   next one. Without the attribute the row still goes. The empty bar takes
   no keyboard focus and shows no overflow mark. A theme whose title bar
   takes the header is asked for nothing. Prints HEADERKEEPROW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Pump(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *ev = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                          inMode: NSDefaultRunLoopMode dequeue: YES];
      if (ev) [NSApp sendEvent: ev];
    }
}

/* A theme that has the header in its title bar. */
@interface TitleBarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation TitleBarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
@end

static NSString * const kItems = @"<window-header title=\"All agents\"><button no-outlet=\"yes\" kind=\"primary\">New</button></window-header>";
static NSString * const kSwitch = @"<window-header title=\"Table\"><view-switcher><view-item title=\"Table\" selected=\"yes\"/><view-item title=\"List\"/></view-switcher></window-header>";
static NSString * const kKept = @"<window-header title=\"Sessions\" keep-row=\"yes\"/>";
static NSString * const kEmpty = @"<window-header title=\"Sessions\"/>";

static BOOL Swap(NSWindow *w, NSString *header)
{
  NSError *err = nil;
  NSString *s = [NSString stringWithFormat: @"<column style=\"align-items: stretch\">%@<field id=\"first\" no-outlet=\"yes\"/><field id=\"second\" no-outlet=\"yes\"/></column>", header];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"h.trellis" error: &err];
  BOOL ok = d && [TRLoader replaceBox: (TRBoxView *)[w contentView] withDocument: d owner: nil options: nil error: &err];
  if (!ok) printf("     swap: %s\n", [[err localizedDescription] UTF8String]);
  Pump(0.3);
  return ok;
}

/* The content's height, and how far its top is below the window's. */
static NSSize Where(NSWindow *w)
{
  NSRect c = [[w contentView] convertRect: [[w contentView] bounds] toView: nil];
  return NSMakeSize(NSHeight([w frame]) - NSMaxY(c), NSHeight(c));
}
static BOOL Same(NSSize a, NSSize b) { return fabs(a.width - b.width) < 0.01 && fabs(a.height - b.height) < 0.01; }
static NSString *Say(NSSize s) { return [NSString stringWithFormat: @"top %.2f, height %.2f", s.width, s.height]; }

/* The mark libs-gui shows for items that don't fit. */
static BOOL OverflowMark(NSView *v)
{
  if ([v isHidden]) return NO;
  if ([NSStringFromClass([v class]) rangeOfString: @"Clipped"].length) return YES;
  for (NSView *s in [v subviews]) if (OverflowMark(s)) return YES;
  return NO;
}

int main(int argc, char **argv)
{
  (void)argc; (void)argv;
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSUInteger style = NSTitledWindowMask | NSResizableWindowMask;
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 120, 420, 240) styleMask: style backing: NSBackingStoreBuffered defer: NO];
      [w setContentView: [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 420, 240)]];
      Swap(w, kItems);
      NSSize items = Where(w);
      CGFloat tall = NSHeight([w frame]);
      BOOL row = [w toolbar] != nil;
      printf("     with a button: %s, window %.2f, %s\n", [Say(items) UTF8String], tall, row ? "a row" : "no row");

      BOOL same = YES;
      for (int i = 0; i < 6; i++)
        {
          same &= Swap(w, kKept);
          NSSize kept = Where(w);
          if (!Same(kept, items)) printf("     kept, %d: %s\n", i, [Say(kept) UTF8String]);
          same &= Same(kept, items) && NSHeight([w frame]) == tall;
          same &= Swap(w, i % 2 ? kItems : kSwitch);
          NSSize back = Where(w);
          if (!Same(back, items)) printf("     back, %d: %s\n", i, [Say(back) UTF8String]);
          same &= Same(back, items) && NSHeight([w frame]) == tall;
        }
      Expect(@"with keep-row the content's top and height, and the window's, are the same with and without items", same);

      Swap(w, kKept);
      Expect(@"the title is the page's", [[w title] isEqualToString: @"Sessions"]);
      NSView *first = [TRLoader viewWithIdentifier: @"first" inView: [w contentView]], *at = first;
      BOOL inside = YES;
      for (int i = 0; i < 8 && at != nil; i++)
        {
          at = [at nextValidKeyView];
          inside &= at == nil || [at isDescendantOf: [w contentView]];
        }
      Expect(@"Tab never reaches the empty bar", first != nil && inside);
      [w setContentSize: NSMakeSize(90, 240)];
      Pump(0.2);
      Expect(@"nor does it show an overflow mark, in a narrow window either", !OverflowMark([[w contentView] superview]));
      [w setContentSize: NSMakeSize(420, 240)];
      Pump(0.2);

      Swap(w, kItems);
      NSSize before = Where(w);
      Swap(w, kEmpty);
      NSSize gone = Where(w);
      printf("     without keep-row: %s\n", [Say(gone) UTF8String]);
      Expect(@"without it an empty header has no row, as before", [w toolbar] == nil && (!row || gone.width < before.width - 10));
      Swap(w, kKept);
      Expect(@"and with it, coming from one without, it has", !row || Same(Where(w), before));

      TitleBarWindow *t = [[TitleBarWindow alloc] initWithContentRect: NSMakeRect(60, 120, 420, 240) styleMask: style backing: NSBackingStoreBuffered defer: NO];
      [t setContentView: [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 420, 240)]];
      Swap(t, kItems);
      NSSize bar = Where(t);
      BOOL took = t.headerView != nil;
      Swap(t, kKept);
      Expect(@"where the title bar has the header, keep-row adds no row", took && t.headerView == nil && [t toolbar] == nil && Same(Where(t), bar));

      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column><window-header title=\"x\" keep-rows=\"yes\"/></column>" name: @"bad.trellis" error: &err];
      Expect(@"a prop it doesn't know is still an error, which names it", d && ![TRLoader loadDocument: d owner: nil error: &err]
             && [[err localizedDescription] rangeOfString: @"keep-row, subtitle, title"].length > 0);
      /* Close, not just release: gnustep-gui before 0.33.0 drops a toolbar
         window's validation entry only when the window closes; a toolbar
         window released open left a dangling entry, and a crash at exit
         (as header-tab). */
      [w setReleasedWhenClosed: NO];
      [w close];
      [t setReleasedWhenClosed: NO];
      [t close];
      printf(gFail ? "HEADERKEEPROW FAILED (%d)\n" : "HEADERKEEPROW OK\n", gFail);
      fflush(stdout);
    }
  return gFail ? 1 : 0;
}
