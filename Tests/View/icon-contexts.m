/* Icons don't pile up graphics contexts (mail-client: Mail's live
   CairoContexts grew with its actions, most made while drawing a flat
   button's icon). On cairo, gnustep-gui keeps a cached copy of an image
   once it's drawn (an offscreen window with a graphics context of its
   own) until the image goes, and -[NSImage lockFocus] draws into one.
   Three checks:
   - Kept rows (Mail keeps hundreds of built rows): each flat button
     tinted its own new icon image, which then held two contexts for as
     long as the button lived, 6 a row of three. Now the tint is shared
     by the icon's shape: adding 40 rows may add at most 10 contexts
     after the first 10 (before: 180). A theme that tints icons itself
     keeps its tinted copy with the image (Adwaita alpha27), so buttons
     share one image per shape as well (before, with it: 200).
   - Rebuilt rows: an icon label's mask was a lockFocus image cached
     under a representation that our vector icons make anew per call, so
     each rebuild kept another, up to 256. 300 rebuilds must level off:
     at most 10 more live contexts at the 300th than at the 150th
     (before: +150).
   - Kept view-switchers with icons: each segment had an image of its
     own, two contexts each while it lived (Adwaita: 4 a switcher).
   GNUstep only (GSDebugAllocationCount). Prints ICONCONTEXTS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.02];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

int main(void)
{
#ifdef GNUSTEP
  GSDebugAllocationActive(YES);
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* The theme in effect, and the one asked for with -GSTheme: a run
         meant for a theme (gate job A1: Adwaita) fails if that theme isn't
         the one that loaded. */
      GSTheme *theme = [GSTheme theme];
      NSString *asked = [[NSUserDefaults standardUserDefaults] stringForKey: @"GSTheme"];
      printf("     theme: %s (%s); asked for: %s\n", [[theme name] UTF8String] ?: "?",
             [[[theme bundle] bundlePath] UTF8String] ?: "built in", [asked length] ? [asked UTF8String] : "(none)");
      if ([asked length])
        Expect("the theme asked for is the one in effect", [[theme name] isEqualToString: asked] && [theme bundle] != nil);
      Class contextClass = NSClassFromString(@"CairoContext");
      if (contextClass == Nil)
        {
          printf("ICONCONTEXTS OK (skipped: not the cairo backend)\n");
          return 0;
        }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 200)
                                                styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w orderFront: nil];
      NSString *doc = @"<row>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"more\" a11y-label=\"More\"/>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"search\" a11y-label=\"Search\"/>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"close\" a11y-label=\"Close\"/>"
        @"<button no-outlet=\"yes\" icon=\"plus\">Add</button>"
        @"<label no-outlet=\"yes\" icon=\"flag\" role=\"none\"/>"
        @"</row>";
      /* Kept rows of flat icon buttons. */
      NSString *rowDoc = @"<row>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"more\" a11y-label=\"More\"/>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"search\" a11y-label=\"Search\"/>"
        @"<button no-outlet=\"yes\" kind=\"flat\" icon=\"flag\" a11y-label=\"Flag\" style=\"width: 40px; height: 40px\"/>"
        @"</row>";
      NSMutableArray *keptRows = [NSMutableArray array];
      int keptAt10 = 0;
      for (int i = 1; i <= 50; i++)
        {
          @autoreleasepool
            {
              NSError *err = nil;
              TRBoxView *row = [TRLoader loadDocument: [TRMarkupDocument documentWithString: rowDoc name: @"row.trellis" error: &err]
                                                owner: nil options: nil error: &err];
              if (row == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; break; }
              [keptRows addObject: row];
              [w setContentView: row];
              [w display];
              Turn();
            }
          if (i == 10) keptAt10 = GSDebugAllocationCount(contextClass);
        }
      int keptEnd = GSDebugAllocationCount(contextClass);
      printf("     kept rows: live contexts %d after 10 rows, %d after 50\n", keptAt10, keptEnd);
      Expect("kept rows of flat icon buttons share their tinted icons", keptEnd <= keptAt10 + 10);
      [keptRows removeAllObjects];

      /* Kept view-switchers with icons (under a pack that shows icons
         alone, Adwaita's): each segment had a new icon image, which kept
         two contexts while the switcher lived (before: 4 a switcher of
         two). 30 more switchers may add at most 10. */
      NSString *switcherDoc = @"<column><view-switcher>"
        @"<view-item title=\"Search\" icon=\"search\"/><view-item title=\"Flagged\" icon=\"flag\"/>"
        @"</view-switcher></column>";
      int switchersAt10 = 0;
      for (int i = 1; i <= 40; i++)
        {
          @autoreleasepool
            {
              NSError *err = nil;
              TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: switcherDoc name: @"vs.trellis" error: &err]
                                                owner: nil options: nil error: &err];
              if (box == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; break; }
              [keptRows addObject: box];
              [w setContentView: box];
              [w display];
              Turn();
            }
          if (i == 10) switchersAt10 = GSDebugAllocationCount(contextClass);
        }
      int switchersEnd = GSDebugAllocationCount(contextClass);
      printf("     kept view-switchers: live contexts %d after 10, %d after 40\n", switchersAt10, switchersEnd);
      Expect("kept view-switchers share their icon images", switchersEnd <= switchersAt10 + 10);
      [keptRows removeAllObjects];

      int settled = 0, last = 0;
      for (int i = 1; i <= 300; i++)
        {
          @autoreleasepool
            {
              NSError *err = nil;
              TRBoxView *box = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"t.trellis" error: &err]
                                                owner: nil options: nil error: &err];
              if (box == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; break; }
              [w setContentView: box];
              [w display];
              Turn();
            }
          if (i == 150) settled = GSDebugAllocationCount(contextClass);
          last = GSDebugAllocationCount(contextClass);
        }
      printf("     rebuilt rows: live contexts %d after 150 rebuilds, %d after 300\n", settled, last);
      Expect("rebuilding icon buttons and labels doesn't pile up graphics contexts", last <= settled + 10);
      [w close];
      printf(gFail ? "ICONCONTEXTS FAIL\n" : "ICONCONTEXTS OK\n");
    }
  return gFail ? 1 : 0;
#else
  printf("ICONCONTEXTS OK (skipped: GNUstep only)\n");
  return 0;
#endif
}
