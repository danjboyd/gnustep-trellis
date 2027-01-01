/* The click that activates the app (GNUstep), decided by the pointer's
   real state when no release arrives (aimanager: a press held past the
   old half second, then slid off, still clicked). The window system's
   state is faked through TRSetPointerReaderForTesting, one reading per
   poll, so each case is exact:
   - held 1 s, then up over the button: one click;
   - held 1 s, slid off, then up: none (by the state, and by a late release);
   - up at once, the pointer elsewhere: none; over the button: one (the
     release went during the activation: Daniel's Mail Write);
   - queued events decide before the state;
   - the button hidden, or the window closed, while held: none;
   - another press, or a key, while held: none, and that event is
     handled as usual; a move without the button counts as its release;
   - the app losing the focus while held: none;
   - a release arriving after a state-decided click is swallowed, only
     in that window and within a second; one seen with the press clicks;
   - the first look at the pointer comes at once (a quick clicker);
   - a state that can't be read keeps the old rule (no release within
     0.5 s: it went during the activation, so it clicks).
   Prints ACTIVATINGCLICK OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

/* As in TRLoader.m. */
typedef enum { TRPointerUnknown = 0, TRPointerUp, TRPointerDown } TRPointerButton;
typedef struct { TRPointerButton button; NSInteger window; NSPoint screen; } TRPointerReading;
extern void TRSetPointerReaderForTesting(TRPointerReading (*reader)(void));
extern BOOL TRPressAlreadyReleased(NSEvent *down);

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic) int opens;
@end
@implementation Owner
- (void)open:(id)sender { self.opens++; }
@end

/* The script: reading n (from 1) is gScript[n - 1]; past its end, the
   last one repeats. 'D' down over the button, 'd' down elsewhere, 'U' up
   over the button, 'u' up elsewhere, '?' unknown; for a segmented control
   the button is gOver (a segment), and 'E' / 'e' are down / up over
   gOther (another segment of the same control). gAct runs at reading
   gActAt. */
static NSView *gButton;
static NSRect gOver, gOther;
static NSWindow *gWindow;
static const char *gScript;
static int gReads, gActAt;
static void (^gAct)(void);

static TRPointerReading Reader(void)
{
  gReads++;
  if (gAct && gReads == gActAt) gAct();
  size_t n = strlen(gScript);
  char c = gScript[MIN((size_t)gReads, n) - 1];
  TRPointerReading r = { TRPointerUnknown, 0, NSZeroPoint };
  if (c == '?') return r;
  r.button = (c == 'D' || c == 'd' || c == 'E') ? TRPointerDown : TRPointerUp;
  BOOL over = (c == 'D' || c == 'U'), other = (c == 'E' || c == 'e');
  NSRect s = [gWindow convertRectToScreen: [gButton convertRect: (other ? gOther : gOver) toView: nil]];
  r.window = (over || other) ? [gWindow windowNumber] : 0;
  r.screen = (over || other) ? NSMakePoint(NSMidX(s), NSMidY(s)) : NSMakePoint(NSMaxX(s) + 400, NSMaxY(s) + 400);
  return r;
}

static NSEvent *Mouse(NSEventType t, NSPoint p)
{
  return [NSEvent mouseEventWithType: t location: p modifierFlags: 0 timestamp: [[NSProcessInfo processInfo] systemUptime]
                        windowNumber: [gWindow windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

/* One activating click: the app becomes active, the press reaches the
   button. Returns the clicks it made; *took is how long it tracked. */
static int Press(Owner *owner, const char *script, int actAt, void (^act)(void), NSTimeInterval *took)
{
  gScript = script;
  gReads = 0;
  gActAt = actAt;
  gAct = act;
  int before = owner.opens;
  [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidBecomeActiveNotification object: NSApp];
  NSPoint mid = [gButton convertPoint: NSMakePoint(NSMidX(gOver), NSMidY(gOver)) toView: nil];
  NSDate *t0 = [NSDate date];
  [gButton mouseDown: Mouse(NSEventTypeLeftMouseDown, mid)];
  if (took) *took = -[t0 timeIntervalSinceNow];
  gAct = nil;
  return owner.opens - before;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      Owner *owner = [Owner new];
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<row style=\"flex-grow: 1; padding: 20px\"><button id=\"b\" no-outlet=\"yes\" action=\"open:\">Write</button></row>"
        name: @"a.trellis" error: &err] owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 80) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 80)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSButton *b = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: root];
      gButton = b;
      gOver = [b bounds];
      gWindow = w;
      TRSetPointerReaderForTesting(Reader);
      NSPoint mid = [b convertPoint: NSMakePoint(NSMidX([b bounds]), NSMidY([b bounds])) toView: nil];
      NSPoint off = NSMakePoint(mid.x + 500, mid.y + 500);
      NSTimeInterval took = 0;

      /* aimanager's three. Readings come every 0.1 s after the first at
         0.05 s: ten downs are a second held. */
      Expect("held 1 s, then up over the button: one click",
             Press(owner, "DDDDDDDDDDU", 0, nil, &took) == 1 && took > 0.9 && ![[b cell] isHighlighted]);
      Expect("a quick click, the pointer moving on at once: one click, soon (the first look comes before it has gone)",
             Press(owner, "Uu", 0, nil, &took) == 1 && took < 0.2);
      Expect("held 1 s, slid off, then up: none", Press(owner, "DDDDDdddddu", 0, nil, NULL) == 0 && ![[b cell] isHighlighted]);
      Expect("...while off the button it shows unpressed", ({
               __block BOOL lit = YES;
               Press(owner, "DDDdddu", 5, ^{ lit = [[b cell] isHighlighted]; }, NULL);
               !lit; }));
      Expect("held, slid off, and its release arrives late, off the button: none", Press(owner, "DDDddd", 6, ^{
               [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, off) atStart: NO]; }, NULL) == 0);
      Expect("up at once with the pointer elsewhere (no release seen): none, not left pressed",
             Press(owner, "u", 0, nil, &took) == 0 && took < 1.0 && ![[b cell] isHighlighted]);
      Expect("up at once over the button (the release went during the activation): one click, soon",
             Press(owner, "U", 0, nil, &took) == 1 && took < 1.0);

      /* Queued events decide first (7). */
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, mid) atStart: NO];
      Expect("a queued release over the button clicks, whatever the state says", Press(owner, "u", 0, nil, NULL) == 1 && gReads == 0);
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, off) atStart: NO];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, off) atStart: NO];
      Expect("a queued drag off and release there: none", Press(owner, "U", 0, nil, NULL) == 0);

      /* Recheck before clicking (1). */
      Expect("the button hidden while held: none", Press(owner, "DDDU", 2, ^{ [b setHidden: YES]; }, NULL) == 0);
      [b setHidden: NO];
      Expect("the button disabled while held: none", Press(owner, "DDDU", 2, ^{ [b setEnabled: NO]; }, NULL) == 0);
      [b setEnabled: YES];

      /* A press that never ends (6). */
      Expect("the window closed while held: none, and tracking ends", Press(owner, "D", 3, ^{ [w orderOut: nil]; }, &took) == 0
             && took < 2.0);
      [w orderFront: nil];
      Expect("another press while held: none, and tracking ends", Press(owner, "D", 3, ^{
               [NSApp postEvent: Mouse(NSEventTypeLeftMouseDown, mid) atStart: NO]; }, &took) == 0 && took < 2.0);
      NSEvent *next = [NSApp nextEventMatchingMask: NSLeftMouseDownMask untilDate: [NSDate distantPast]
                                            inMode: NSDefaultRunLoopMode dequeue: YES];
      Expect("...and that press is left queued, to be handled as usual", next != nil);
      /* A state stuck at "down" (the release lost under Xwayland). */
      Expect("a key while the state says down: none, tracking ends", Press(owner, "D", 3, ^{
               [NSApp postEvent: [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0
                                                  timestamp: 0 windowNumber: [w windowNumber] context: nil characters: @"a"
                                charactersIgnoringModifiers: @"a" isARepeat: NO keyCode: 0] atStart: NO]; }, &took) == 0 && took < 2.0);
      next = [NSApp nextEventMatchingMask: NSKeyDownMask untilDate: [NSDate distantPast] inMode: NSDefaultRunLoopMode dequeue: YES];
      Expect("...and the key is left queued, to be handled as usual", next != nil);
      Expect("a move over the button while the state says down: one click (the button is up)", Press(owner, "D", 3, ^{
               [NSApp postEvent: Mouse(NSEventTypeMouseMoved, mid) atStart: NO]; }, &took) == 1 && took < 2.0);
      Expect("a move off the button while the state says down: none", Press(owner, "D", 3, ^{
               [NSApp postEvent: Mouse(NSEventTypeMouseMoved, off) atStart: NO]; }, &took) == 0 && took < 2.0);
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, off) atStart: NO];
      Expect("dragged off, then (the release lost out there) a move back over the button: none", Press(owner, "D", 3, ^{
               [NSApp postEvent: Mouse(NSEventTypeMouseMoved, mid) atStart: NO]; }, NULL) == 0);
      Expect("seen off by the state, then up over the button with no release: none", Press(owner, "DDddDU", 0, nil, NULL) == 0);
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, off) atStart: NO];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, mid) atStart: NO];
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, mid) atStart: NO];
      Expect("dragged off and back, and released over the button: one click (a real release, as any button)",
             Press(owner, "D", 0, nil, NULL) == 1);
      Expect("the app losing the focus while held: none", Press(owner, "D", 3, ^{
               [[NSNotificationCenter defaultCenter] postNotificationName: NSApplicationDidResignActiveNotification object: NSApp]; },
             &took) == 0 && took < 2.0);

      /* A late release after a state-decided click (2). */
      Expect("a click decided by the state (up over the button)", Press(owner, "U", 0, nil, NULL) == 1);
      NSEvent *down = Mouse(NSEventTypeLeftMouseDown, mid);
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseUp, mid)];
      Expect("...swallows its release when that arrives late (not seen as a release of the next press)", !TRPressAlreadyReleased(down));
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseUp, mid)];
      Expect("...and only that one", TRPressAlreadyReleased(Mouse(NSEventTypeLeftMouseDown, mid)));
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseDown, off)];   /* clears the record */
      /* ...but not a release in another window (the first click in a
         window the click opened, release then press under GNOME Shell),
         nor in the same window a second later. */
      NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(500, 100, 200, 80) styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      [w2 orderFront: nil];
      Press(owner, "U", 0, nil, NULL);
      NSEvent *up2 = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: NSMakePoint(50, 40) modifierFlags: 0
                                       timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [w2 windowNumber]
                                         context: nil eventNumber: 0 clickCount: 1 pressure: 1];
      [NSApp sendEvent: up2];
      NSEvent *down2 = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: NSMakePoint(50, 40) modifierFlags: 0
                                         timestamp: [up2 timestamp] windowNumber: [w2 windowNumber] context: nil
                                       eventNumber: 0 clickCount: 1 pressure: 1];
      Expect("...not a release in another window after it (its first click, release then press): that counts",
             TRPressAlreadyReleased(down2));
      [w2 close];
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseDown, off)];
      Press(owner, "U", 0, nil, NULL);
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 1.1]];
      NSEvent *late = Mouse(NSEventTypeLeftMouseUp, mid);
      [NSApp sendEvent: late];
      Expect("...nor one in the same window more than a second later",
             TRPressAlreadyReleased([NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: mid modifierFlags: 0
                                                      timestamp: [late timestamp] windowNumber: [w windowNumber] context: nil
                                                    eventNumber: 0 clickCount: 1 pressure: 1]));
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseDown, off)];

      /* A release already seen at the press's time and place: it clicks
         at once, no look at the pointer. */
      [NSApp sendEvent: Mouse(NSEventTypeLeftMouseUp, mid)];
      Expect("a release already seen with the press (GNOME Shell's order): one click, at once, no reading",
             Press(owner, "u", 0, nil, &took) == 1 && gReads == 0 && took < 0.2);

      /* No state to read: the old rule. */
      Expect("a state that can't be read, nothing queued: it clicks (the release went during the activation)",
             Press(owner, "?", 0, nil, &took) == 1 && took < 1.0);
      [NSApp postEvent: Mouse(NSEventTypeLeftMouseDragged, off) atStart: NO];
      Expect("...held (a drag), then the window closes: none, and tracking ends",
             Press(owner, "?", 3, ^{ [w orderOut: nil]; }, &took) == 0 && took < 2.0);

      /* <segmented>: the segment pressed is the button (colleague agent:
         it still clicked after half a second, wherever the pointer was). */
      [w orderFront: nil];
      TRBoxView *sroot = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<row style=\"flex-grow: 1; padding: 20px\"><segmented id=\"s\" no-outlet=\"yes\" action=\"open:\">"
        @"<item>One</item><item>Two</item></segmented></row>"
        name: @"s.trellis" error: &err] owner: owner options: nil error: &err];
      if (sroot == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [w setContentView: sroot];
      [sroot setFrame: NSMakeRect(0, 0, 300, 80)];
      [sroot layoutTrellis];
      NSSegmentedControl *sc = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"s" inView: sroot];
      NSRect sb = [sc bounds];
      gButton = sc;
      gOver = NSMakeRect(NSMinX(sb) + 2, NSMinY(sb), NSWidth(sb) / 2 - 4, NSHeight(sb));
      gOther = NSOffsetRect(gOver, NSWidth(sb) / 2, 0);
      [sc setSelectedSegment: 1];
      Expect("<segmented>: held 1 s on a segment, then up over it: one click, that segment",
             Press(owner, "DDDDDDDDDDU", 0, nil, &took) == 1 && took > 0.9 && [sc selectedSegment] == 0);
      [sc setSelectedSegment: 1];
      Expect("<segmented>: held 1 s, slid off the control, then up: none, selection kept",
             Press(owner, "DDDDDdddddu", 0, nil, NULL) == 0 && [sc selectedSegment] == 1);
      [sc setSelectedSegment: 1];
      Expect("<segmented>: held, slid onto the other segment, up there: none",
             Press(owner, "DDDEEEe", 0, nil, NULL) == 0 && [sc selectedSegment] == 1);
      [sc setSelectedSegment: 1];
      Expect("<segmented>: a quick click: one click, soon",
             Press(owner, "Uu", 0, nil, &took) == 1 && took < 0.2 && [sc selectedSegment] == 0);
      [sc setSelectedSegment: 1];
      Expect("<segmented>: no state to read: it clicks, as before",
             Press(owner, "?", 0, nil, &took) == 1 && took < 1.0 && [sc selectedSegment] == 0);

      TRSetPointerReaderForTesting(NULL);
      [w close];
    }
  printf("%s\n", gFail ? "ACTIVATINGCLICK FAIL" : "ACTIVATINGCLICK OK");
  return gFail ? 1 : 0;
}
