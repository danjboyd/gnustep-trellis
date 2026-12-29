/* <split autosave=> keeps the sizes the user chose (headless;
   aimanager-next: saved 971, 616 became 320, 380 on switching tables,
   because hiding or showing a pane saved whatever sizes the panes had).
   - P1 a pane hidden before the first layout, then shown: the saved
     sizes stay, and the layout uses them;
   - P2 hidden state: out of the split while hidden, back at its size;
   - P3 a small window squeezes the panes; a hide and a show then leave
     the saved sizes alone, and growing back gives them again;
   - P4 a fresh load restores them, steady over three table switches;
   - P5 -setDividerPositions:, P6 the keyboard and P7 a drag save;
   - P8 after a drag, squeeze, hide and show save nothing;
   - P9 a fresh load restores the dragged size;
   - P10 collapsed="overlay": showing and hiding the folded pane works
     as before and leaves its saved sizes alone.
   A step that didn't happen as asked is UNSUPPORTED (a failure here).
   Prints SPLITAUTOSAVE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

static int gFail = 0, gUnsup = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Unsupported(const char *what)
{
  printf("UNSUPPORTED %s\n", what);
  fflush(stdout);
  gUnsup++;
}

static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

static NSEvent *Mouse(NSEventType type, NSWindow *win, NSPoint p)
{
  return [NSEvent mouseEventWithType: type location: p modifierFlags: 0 timestamp: 0
                        windowNumber: [win windowNumber] context: nil eventNumber: 0
                          clickCount: 1 pressure: 1];
}

static NSString *gName, *gKey;
static NSArray *Seed(void) { return @[@450, @700, @300]; }

static TRBoxView *Load(void)
{
  NSString *spec = [NSString stringWithFormat:
    @"<column style=\"flex-grow: 1\">\n"
    @"  <split id=\"sp\" no-outlet=\"yes\" autosave=\"%@\" style=\"flex-grow: 1\">\n"
    @"    <column id=\"a\" no-outlet=\"yes\" style=\"width: 320px; min-width: 150px\"><label>Tables</label></column>\n"
    @"    <column id=\"b\" no-outlet=\"yes\" style=\"flex-grow: 1; min-width: 200px\"><label>Rows</label></column>\n"
    @"    <column id=\"c\" no-outlet=\"yes\" style=\"width: 380px; min-width: 150px\"><label>Inspector</label></column>\n"
    @"  </split>\n"
    @"</column>\n", gName];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: spec name: @"split-autosave.trellis" error: &err];
  TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
  if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  return root;
}

static NSArray *Saved(void) { return [[NSUserDefaults standardUserDefaults] arrayForKey: gKey]; }
static const char *Str(NSArray *a) { return a ? [[a componentsJoinedByString: @", "] UTF8String] : "(none)"; }

typedef struct { TRBoxView *root; NSWindow *win; TRSplitView *sp; NSView *a, *b, *c; } Doc;

static Doc Open(BOOL layout, CGFloat width)
{
  Doc d = {0};
  d.root = Load();
  if (d.root == nil) return d;
  d.sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: d.root];
  d.a = [TRLoader viewWithIdentifier: @"a" inView: d.root];
  d.b = [TRLoader viewWithIdentifier: @"b" inView: d.root];
  d.c = [TRLoader viewWithIdentifier: @"c" inView: d.root];
  if (layout)
    {
      d.win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, width, 400) styleMask: NSWindowStyleMaskTitled
                                            backing: NSBackingStoreBuffered defer: NO];
      [d.win setReleasedWhenClosed: NO];
      [d.win setContentView: d.root];
      [d.root setFrame: NSMakeRect(0, 0, width, 400)];
      [d.root layoutTrellis];
    }
  return d;
}
static void Place(Doc *d, CGFloat width)
{
  if (d->win == nil)
    {
      d->win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, width, 400) styleMask: NSWindowStyleMaskTitled
                                             backing: NSBackingStoreBuffered defer: NO];
      [d->win setReleasedWhenClosed: NO];
      [d->win setContentView: d->root];
    }
  [d->root setFrame: NSMakeRect(0, 0, width, 400)];
  [d->root layoutTrellis];
}
static void Close(Doc *d)
{
  if (d->win) { [d->win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]]; [d->win close]; }
  d->win = nil;
}

static NSArray *Sizes(Doc *d)
{
  return @[@(round(NSWidth([d->a frame]))), @(round(NSWidth([d->b frame]))), @(round(NSWidth([d->c frame])))];
}
static BOOL Near(NSArray *x, NSArray *y)
{
  if ([x count] != [y count]) return NO;
  for (NSUInteger i = 0; i < [x count]; i++) if (fabs([x[i] doubleValue] - [y[i] doubleValue]) > 1) return NO;
  return YES;
}
static BOOL InSplit(Doc *d, NSView *v) { return [v superview] == d->sp; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gName = [NSString stringWithFormat: @"split-autosave-%d", (int)getpid()];
      gKey = [@"TRSplitView Panes " stringByAppendingString: gName];
      NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
      NSArray *seed = Seed();
      [ud setObject: seed forKey: gKey];

      /* The full width that fits the saved sizes exactly. */
      Doc probe = Open(YES, 1000);
      if (probe.sp == nil) { printf("SPLITAUTOSAVE FAIL\n"); return 1; }
      CGFloat thick = [probe.sp dividerThickness];
      Close(&probe);
      CGFloat full = 450 + 700 + 300 + 2 * thick, narrow = 900;
      [ud setObject: seed forKey: gKey];
      printf("     divider %.0f; full width %.0f, narrow %.0f; saved %s\n", thick, full, narrow, Str(Saved()));

      /* P1, P2: hidden before the first layout. */
      {
        Doc d = Open(NO, 0);
        [d.sp setHidden: YES forPane: d.c];
        Expect("P1: a hide before the first layout leaves the saved sizes", Near(Saved(), seed));
        Expect("P2: hidden, the pane is out of the split", [d.sp isPaneHidden: d.c] && !InSplit(&d, d.c));
        Place(&d, full);
        printf("     P1: laid out with the inspector hidden: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
        Expect("P1: the first layout starts from the saved sizes", fabs(NSWidth([d.a frame]) - 450) <= 1);
        [d.sp setHidden: NO forPane: d.c];
        [d.root layoutTrellis];
        printf("     P1: shown: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
        Expect("P1: shown again, the panes are at the saved sizes", Near(Sizes(&d), seed));
        Expect("P1: and the saved sizes are unchanged", Near(Saved(), seed));
        Expect("P2: shown, the pane is back in the split at its size",
               ![d.sp isPaneHidden: d.c] && InSplit(&d, d.c) && fabs(NSWidth([d.c frame]) - 300) <= 1);

        /* P3: squeezed by a small window. */
        Place(&d, narrow);
        NSArray *sq = Sizes(&d);
        CGFloat sum = [sq[0] doubleValue] + [sq[1] doubleValue] + [sq[2] doubleValue];
        printf("     P3: at %.0f: %s\n", narrow, Str(sq));
        if (sum >= 1450 - 1) Unsupported("P3: the narrow window didn't squeeze the panes");
        else
          {
            [d.sp setHidden: YES forPane: d.c];
            [d.root layoutTrellis];
            Expect("P3: hidden while squeezed: the saved sizes stay", Near(Saved(), seed));
            Expect("P2: hidden while squeezed, the pane is out of the split", [d.sp isPaneHidden: d.c] && !InSplit(&d, d.c));
            [d.sp setHidden: NO forPane: d.c];
            [d.root layoutTrellis];
            Expect("P3: shown while squeezed: the saved sizes stay", Near(Saved(), seed));
            Place(&d, full);
            printf("     P3: back at full width: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
            Expect("P3: grown back, the panes are at the saved sizes", Near(Sizes(&d), seed));
          }
        Close(&d);
      }

      /* P4: a fresh load, then three table switches. */
      Doc d = Open(YES, full);
      printf("     P4: fresh load: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
      Expect("P4: a fresh load restores the saved sizes", Near(Sizes(&d), seed));
      BOOL steady = YES;
      for (int i = 0; i < 3; i++)
        {
          [d.sp setHidden: YES forPane: d.c];
          [d.root layoutTrellis];
          [d.sp setHidden: YES forPane: d.b];
          [d.root layoutTrellis];
          [d.sp setHidden: NO forPane: d.b];
          [d.root layoutTrellis];
          [d.sp setHidden: NO forPane: d.c];
          [d.root layoutTrellis];
          printf("     P4: switch %d: %s; saved %s\n", i + 1, Str(Sizes(&d)), Str(Saved()));
          if (!Near(Sizes(&d), seed) || !Near(Saved(), seed)) steady = NO;
        }
      Expect("P4: three table switches: the sizes and the saved sizes don't change", steady);

      /* P5: in code. */
      [d.sp setDividerPositions: @[@400]];
      printf("     P5: -setDividerPositions: @[400]: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
      if (fabs(NSWidth([d.a frame]) - 400) > 1) Unsupported("P5: the divider didn't go to 400");
      else Expect("P5: -setDividerPositions: saves", Near(Saved(), Sizes(&d)) && [Saved()[0] intValue] == 400);

      /* P6: the keyboard. */
      [d.win makeKeyAndOrderFront: nil];
      [d.win makeFirstResponder: d.sp];
      if ([d.win firstResponder] != d.sp) Unsupported("P6: the split didn't take the keyboard");
      else
        {
          unichar c = NSRightArrowFunctionKey;
          NSString *s = [NSString stringWithCharacters: &c length: 1];
          [d.sp keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                      windowNumber: [d.win windowNumber] context: nil characters: s
                       charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
          printf("     P6: Right: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
          if (fabs(NSWidth([d.a frame]) - 410) > 1) Unsupported("P6: Right didn't move the divider 10 pt");
          else Expect("P6: a keyboard move saves", Near(Saved(), Sizes(&d)) && [Saved()[0] intValue] == 410);
        }

      /* P7: a drag, 60 pt to the left. */
      {
        [d.root display];
        CGFloat divX = NSMaxX([d.a frame]) + thick / 2, from = NSWidth([d.a frame]);
        NSPoint at = [d.sp convertPoint: NSMakePoint(divX, 200) toView: nil];
        NSPoint to = NSMakePoint(at.x - 60 * K(d.win), at.y);
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, d.win, to) atStart: NO];
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, d.win, to) atStart: NO];
        [d.sp mouseDown: Mouse(NSEventTypeLeftMouseDown, d.win, at)];
        printf("     P7: drag from %.0f: %s; saved %s\n", from, Str(Sizes(&d)), Str(Saved()));
        if (fabs(NSWidth([d.a frame]) - (from - 60)) > 1) Unsupported("P7: the drag didn't move the divider 60 pt");
        else Expect("P7: a drag saves", Near(Saved(), Sizes(&d)) && fabs([Saved()[0] doubleValue] - (from - 60)) <= 1);
      }
      NSArray *chosen = Saved();

      /* P8: after the drag, squeeze, hide and show save nothing. */
      Place(&d, narrow);
      [d.sp setHidden: YES forPane: d.c];
      [d.root layoutTrellis];
      [d.sp setHidden: NO forPane: d.c];
      [d.root layoutTrellis];
      Place(&d, full);
      printf("     P8: squeezed, hidden, shown, grown: %s; saved %s\n", Str(Sizes(&d)), Str(Saved()));
      Expect("P8: after a drag, a squeeze and a hide save nothing", [Saved() isEqual: chosen]);
      Close(&d);

      /* P9: a fresh load restores the dragged size. */
      {
        Doc e = Open(YES, full);
        printf("     P9: fresh load: %s; saved %s\n", Str(Sizes(&e)), Str(Saved()));
        Expect("P9: a fresh load restores the dragged size", Near(Sizes(&e), chosen));
        Close(&e);
      }

      /* P10: collapsed="overlay". */
      {
        NSString *oname = [gName stringByAppendingString: @"-o"];
        NSString *okey = [@"TRSplitView Panes " stringByAppendingString: oname];
        NSArray *oseed = @[@880, @320];
        [ud setObject: oseed forKey: okey];
        NSString *spec = [NSString stringWithFormat:
          @"<column style=\"flex-grow: 1\"><split id=\"sp\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"1600px\" collapsed=\"overlay\" autosave=\"%@\" style=\"flex-grow: 1\">"
          @"<column id=\"main\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Canvas</label></column>"
          @"<column id=\"chat\" no-outlet=\"yes\" style=\"width: 320px\"><label>Chat</label></column>"
          @"</split></column>", oname];
        NSError *err = nil;
        TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: spec name: @"o.trellis" error: &err] owner: nil error: &err];
        if (root == nil) { printf("     overlay load: %s\n", [[err localizedDescription] UTF8String]); Expect("P10 SETUP: the overlay document loads", NO); }
        else
          {
            NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 500) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
            [w setReleasedWhenClosed: NO];
            [w setContentView: root];
            [root setFrame: NSMakeRect(0, 0, 1200, 500)];
            [root layoutTrellis];
            [w orderFront: nil];
            TRSplitView *sp = (TRSplitView *)[TRLoader viewWithIdentifier: @"sp" inView: root];
            NSView *chat = [TRLoader viewWithIdentifier: @"chat" inView: root];
            if ([sp foldedPane] != chat) Unsupported("P10: at 1200 the chat isn't folded");
            else
              {
                [sp setHidden: YES forPane: chat];
                [sp setHidden: NO forPane: chat];
                [root layoutTrellis];
                Expect("P10: -setHidden:NO shows the folded pane over the content", [sp isFoldedPaneShown]);
                [sp setHidden: YES forPane: chat];
                Expect("P10: -setHidden:YES puts it back", ![sp isFoldedPaneShown]);
                printf("     P10: saved %s\n", Str([ud arrayForKey: okey]));
                Expect("P10: showing and hiding the folded pane leaves its saved sizes", [[ud arrayForKey: okey] isEqual: oseed]);
              }
            [sp hideFoldedPane];
            [w setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
            [w close];
          }
        [ud removeObjectForKey: okey];
      }

      [ud removeObjectForKey: gKey];
    }
  printf("     %d unsupported\n", gUnsup);
  printf(gFail || gUnsup ? "SPLITAUTOSAVE FAIL\n" : "SPLITAUTOSAVE OK\n");
  return gFail || gUnsup ? 1 : 0;
}
