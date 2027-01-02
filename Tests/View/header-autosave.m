/* <window-header> and a frame autosave name (headless; aimanager-next): a
   window whose header put up a toolbar comes back the size it was left at.
   libs-gui's -setToolbar: nil shrinks the window while the old toolbar
   still counts as visible, and the save that triggers took the toolbar's
   height off twice: taking the content down (as an app's window does when
   it closes) left a frame a toolbar's height too short, every time. Four
   "launches" on one autosave name: each opens a window, puts up the
   document, checks the height, and takes the content down (on macOS,
   that no launch comes back shorter than the second). Prints
   HEADERAUTOSAVE OK. */
#import <AppKit/AppKit.h>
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
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSString *const kDoc =
  @"<column>"
  @"<window-header no-outlet=\"yes\" title=\"Projects\" subtitle=\"12 open\">"
  @"<view-switcher no-outlet=\"yes\"><view-item title=\"Mine\" selected=\"yes\"/><view-item title=\"Everyone\"/></view-switcher>"
  @"<button no-outlet=\"yes\" kind=\"menu\" icon=\"more\" a11y-label=\"More\"><item action=\"x:\">X</item></button>"
  @"<field no-outlet=\"yes\" kind=\"search\" placeholder=\"Search\"/>"
  @"<button no-outlet=\"yes\" kind=\"primary\">New</button>"
  @"</window-header>"
  @"<label no-outlet=\"yes\">Body</label>"
  @"</column>";

/* One launch: returns the window's height once the document is up. Its
   window is gone when it returns, as at a process's exit: libs-gui 0.32.0
   won't give a window a frame autosave name that a live window holds. */
static CGFloat LaunchIn(NSString *name, BOOL resize, BOOL *hadToolbar);
static CGFloat Launch(NSString *name, BOOL resize, BOOL *hadToolbar)
{
  CGFloat h;
  @autoreleasepool { h = LaunchIn(name, resize, hadToolbar); }
  Turn();
  return h;
}

static CGFloat LaunchIn(NSString *name, BOOL resize, BOOL *hadToolbar)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 500)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  NSSize most = [w maxSize];
  [w setFrameAutosaveName: name];
  NSError *err = nil;
  TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: kDoc name: @"a.trellis" error: &err]
                                    owner: nil options: nil error: &err];
  if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  [w setContentView: box];
  [w orderFront: nil];
  Turn();
  if (resize)
    {
      NSRect f = [w frame];
      f.size.height = 600;
      [w setFrame: f display: YES];   /* the user's resize, saved */
      Turn();
    }
  CGFloat h = NSHeight([w frame]);
  *hadToolbar = [w toolbar] != nil;
  /* Closing: the content goes, and the header's toolbar with it. */
  [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
  Turn();
  /* No largest size is still none: with one, Windows has no maximize box. */
  Expect("with the toolbar gone, the window's largest size is what it was", [w toolbar] == nil && NSEqualSizes([w maxSize], most));
  if (!NSEqualSizes([w maxSize], most)) printf("     %.0f x %.0f, not %.0f x %.0f\n", [w maxSize].width, [w maxSize].height, most.width, most.height);
  [w close];
  Turn();
  return h;
}

/* A largest size the app set is a real limit: it's left as AppKit makes it,
   never put back to none (0.14.9.1). */
static void FiniteLimit(void)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 500)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable | NSWindowStyleMaskClosable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setMaxSize: NSMakeSize(2000, 800)];
  NSError *err = nil;
  TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: kDoc name: @"a.trellis" error: &err]
                                    owner: nil options: nil error: &err];
  [w setContentView: box];
  [w orderFront: nil];
  Turn();
  BOOL had = [w toolbar] != nil;
  [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
  Turn();
  printf("     a finite largest size: %.0f x %.0f after the toolbar went\n", [w maxSize].width, [w maxSize].height);
  Expect("an app's own largest size stays a limit when the toolbar goes", had && [w toolbar] == nil
         && [w maxSize].height <= 800 && [w maxSize].height > 0 && [w maxSize].width <= 2000);
  [w close];
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *name = [NSString stringWithFormat: @"TRHeaderAutosave.%d", (int)getpid()];
      BOOL tb = NO;
      CGFloat first = Launch(name, YES, &tb);
      Expect("the header's toolbar is up", tb);
      Expect("the window is the height it was resized to", fabs(first - 600) < 0.5);
      /* GNUstep keeps the height the user left. Cocoa's own autosave
         alternates (600, 580, 600, 580 on mac-02: what the window was
         once its toolbar went, or not), so there the check is that no
         launch comes back shorter than the second: no drift. */
#ifdef GNUSTEP
      CGFloat want = 600;
#else
      CGFloat want = -1;
#endif
      for (int i = 1; i <= 3; i++)
        {
          CGFloat h = Launch(name, NO, &tb);
          if (want < 0) want = h;
          char what[96];
          snprintf(what, sizeof what, "launch %d comes back at the height it was left at", i + 1);
#ifdef GNUSTEP
          BOOL kept = fabs(h - want) < 0.5;
#else
          BOOL kept = h > want - 0.5;
#endif
          Expect(what, tb && kept);
          if (!kept) printf("     height %.0f, not %.0f\n", h, want);
        }
      @autoreleasepool { FiniteLimit(); }
      [[NSUserDefaults standardUserDefaults] removeObjectForKey: [@"NSWindow Frame " stringByAppendingString: name]];
      if (gFail == 0) printf("HEADERAUTOSAVE OK\n");
    }
  return gFail ? 1 : 0;
}
