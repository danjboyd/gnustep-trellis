/* Replacing a document that has a <window-header> keeps the window's
   size (headless; run with -GSScaleFactor 2 by make check-gui). The
   header's toolbar comes down with the old document and goes up with the
   new one; at a scale factor its height is a fraction of a point
   (44.03pt at 2x), and each swap left the content half a point to a
   point shorter and the window a pixel shorter: a view switcher in the
   header crept up the window at every screen change. Nor may the window
   be seen to shrink and grow back, where libs-gui moves it there over a
   fraction of a second. Nor may a swap bring back the size from before
   the app's -setContentSize: (a frame restored, then sized, then a
   document swapped), also where the theme shows the toolbar in the title
   bar and libs-gui moves nothing. Prints
   HEADERREPLACE OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSWindowDecorationView.h>
#endif
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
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

static NSString *Doc(int i)
{
  return [NSString stringWithFormat:
    @"<column><window-header title=\"Screen %d\">"
    @"<view-switcher><view-item title=\"Table\" selected=\"%@\"/><view-item title=\"Build\" selected=\"%@\"/></view-switcher>"
    @"<button no-outlet=\"yes\" kind=\"primary\">New</button></window-header><label>Body %d</label></column>",
    i, i % 2 ? @"no" : @"yes", i % 2 ? @"yes" : @"no", i];
}

static void Swap(NSWindow *w, int i)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: Doc(i) name: @"h.trellis" error: &err];
  if (![TRLoader replaceBox: (TRBoxView *)[w contentView] withDocument: d owner: nil options: nil error: &err])
    printf("     swap: %s\n", [[err localizedDescription] UTF8String]);
}

#ifdef GNUSTEP
/* A theme that shows the toolbar in the title bar: libs-gui's steps for
   putting it up and taking it down move nothing, and the size its frame
   view keeps isn't the window's. */
@implementation GSWindowDecorationView (TRTest)
- (void)test_keepContentHeight:(CGFloat)h width:(CGFloat)w { contentRect.size = NSMakeSize(w, h); }
@end
static void NoStep(id self, SEL _cmd, id toolbarView) { (void)self; (void)_cmd; (void)toolbarView; }
static GSWindowDecorationView *Decoration(NSWindow *w)
{
  NSView *v = [w contentView];
  while (v != nil && ![v isKindOfClass: [GSWindowDecorationView class]]) v = [v superview];
  return (GSWindowDecorationView *)v;
}
#endif

/* A restored frame, then the app's own size, then two swaps. */
static void Sized(BOOL inTitleBar)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(20, 20, 300, 200)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setFrame: NSMakeRect(20, 20, 700, 550) display: NO];
  [w saveFrameUsingName: @"header-replace"];
  [w setFrame: NSMakeRect(20, 20, 300, 200) display: NO];
  NSError *err = nil;
  [w setContentView: [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(0) name: @"h.trellis" error: &err]
                                      owner: nil options: nil error: &err]];
  [(TRBoxView *)[w contentView] layoutTrellis];
  [w orderFront: nil];
  [w setFrameAutosaveName: @"header-replace"];
  [w setFrameUsingName: @"header-replace"];
  Pump(0.3);
  NSSize restored = [w frame].size;
  [w setContentSize: NSMakeSize(400, 300)];
  Pump(0.1);
  NSSize sized = [w frame].size;
#ifdef GNUSTEP
  if (inTitleBar) [Decoration(w) test_keepContentHeight: 550 width: 700];
#endif
  for (int i = 1; i <= 2; i++) { Swap(w, i); Pump(0.3); }
  NSSize now = [w frame].size;
  printf("     restored %s, sized %s, swapped %s\n", [NSStringFromSize(restored) UTF8String], [NSStringFromSize(sized) UTF8String], [NSStringFromSize(now) UTF8String]);
  Expect(inTitleBar ? "...where the theme has the toolbar in the title bar" : "restored, sized, then swapped: the app's size stays",
         fabs(restored.width - sized.width) > 50 && fabs(now.width - sized.width) < 0.5 && fabs(now.height - sized.height) < 0.5);
  [w setFrameAutosaveName: @""];
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(0) name: @"h.trellis" error: &err]
                                      owner: nil options: nil error: &err];
      if (b == nil) { printf("load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 300)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: b];
      [b layoutTrellis];
      [w orderFront: nil];
      Pump(0.3);
      printf("     scale %g\n", [w userSpaceScaleFactor]);
      NSSize content0 = [[w contentView] frame].size;
      NSRect frame0 = [w frame];
      printf("     first: window %s, content %s\n", [NSStringFromRect(frame0) UTF8String], [NSStringFromSize(content0) UTF8String]);
      CGFloat worstContent = 0, worstFrame = 0, worstOnTheWay = 0;
      for (int i = 1; i <= 6; i++)
        {
          TRMarkupDocument *d = [TRMarkupDocument documentWithString: Doc(i) name: @"h.trellis" error: &err];
          [TRLoader replaceBox: (TRBoxView *)[w contentView] withDocument: d owner: nil options: nil error: &err];
          for (int t = 0; t < 15; t++)
            {
              worstOnTheWay = MAX(worstOnTheWay, fabs(NSHeight([w frame]) - NSHeight(frame0)));
              Pump(0.02);
            }
          NSSize c = [[w contentView] frame].size;
          NSRect f = [w frame];
          worstContent = MAX(worstContent, fabs(c.height - content0.height));
          worstFrame = MAX(worstFrame, MAX(fabs(NSHeight(f) - NSHeight(frame0)), fabs(NSMinY(f) - NSMinY(frame0))));
          printf("     replace %d: window %s, content %s\n", i, [NSStringFromRect(f) UTF8String], [NSStringFromSize(c) UTF8String]);
        }
      Expect("six replacements: the content keeps its height", worstContent < 0.25);
      Expect("...and the window its height and place", worstFrame < 0.5);
      Expect("...all the way through", worstOnTheWay < 0.5);
      [w close];
      Sized(NO);
#ifdef GNUSTEP
      SEL steps[2] = { @selector(addToolbarView:), @selector(removeToolbarView:) };
      for (int i = 0; i < 2; i++)
        method_setImplementation(class_getInstanceMethod([GSWindowDecorationView class], steps[i]), (IMP)NoStep);
      Sized(YES);
#endif
      if (gFail == 0) printf("HEADERREPLACE OK\n");
    }
  return gFail ? 1 : 0;
}
