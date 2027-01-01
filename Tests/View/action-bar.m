/* <action-bar> (0.14): a row of commands as one momentary segmented
   control, each <button> a segment with its own action= and arg=;
   kind="primary" marks one (-trellisPrimarySegment). When the bar is
   narrower than its commands, the last ones go into a final "More"
   segment, a menu of them, instead of wrapping: the primary stays.
   Mail's message actions wrapped to 6 rows at 900x600 with the agent
   pane open (mail-client). A pack's kind default may hand the look to
   the theme (-tr-theme-style). Run at 1x and at -GSScaleFactor 2.
   Prints ACTIONBAR OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

/* What the test reads (declared here so it builds before TRActionBar). */
@protocol ABar <NSObject>
- (NSInteger)trellisPrimarySegment;
- (NSArray<NSString *> *)trellisVisibleTitles;
- (NSArray<NSString *> *)trellisOverflowTitles;
- (NSMenu *)trellisOverflowMenu;
- (void)trellisActivateSegment:(NSInteger)segment;
- (NSString *)GSThemeStyle;
- (NSArray<NSDictionary *> *)trellisCommands;
- (NSRect)trellisFocusRingRect;
- (NSString *)trellisToneForSegment:(NSInteger)segment;
- (NSInteger)trellisFocusedSegment;
- (NSMenu *)trellisOpenOverflowMenu;
- (void)setTrellisCommandEnabled:(BOOL)enabled atIndex:(NSUInteger)index;
- (NSUInteger)setTrellisCommandsEnabled:(BOOL)enabled forAction:(NSString *)action;
- (NSUInteger)setTrellisCommandArgument:(NSString *)arg forAction:(NSString *)action;
@end

/* A click whose release reached the app before its press (libs-back:
   the first press waits on gdnc and the X queue delivers the release
   first; xdotool click 1 in Mail). The release goes through the app;
   the press goes to the control. A release far outside is queued after
   1 s so the old tracking loop ends instead of waiting for ever. */
/* Returns how long the press took to be handled. */
static NSTimeInterval InstantClick(NSControl *c, NSPoint inControl)
{
  NSWindow *w = [c window];
  NSPoint p = [c convertPoint: inControl toView: nil];
  NSTimeInterval ts = [[NSProcessInfo processInfo] systemUptime];
  NSEvent *up = [NSEvent mouseEventWithType: NSLeftMouseUp location: p modifierFlags: 0 timestamp: ts
                               windowNumber: [w windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 0];
  NSEvent *down = [NSEvent mouseEventWithType: NSLeftMouseDown location: p modifierFlags: 0 timestamp: ts + 0.001
                                 windowNumber: [w windowNumber] context: nil eventNumber: 2 clickCount: 1 pressure: 1];
  NSEvent *far = [NSEvent mouseEventWithType: NSLeftMouseUp location: NSMakePoint(-500, -500) modifierFlags: 0 timestamp: ts + 1
                                windowNumber: [w windowNumber] context: nil eventNumber: 3 clickCount: 1 pressure: 0];
  [NSApp sendEvent: up];
  NSTimer *t = [NSTimer timerWithTimeInterval: 1.0 repeats: NO block: ^(NSTimer *x) { [NSApp postEvent: far atStart: NO]; }];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer: t forMode: NSEventTrackingRunLoopMode];
  NSTimeInterval t0 = [NSDate timeIntervalSinceReferenceDate];
  [c mouseDown: down];
  NSTimeInterval took = [NSDate timeIntervalSinceReferenceDate] - t0;
  /* Drain what's left (the queued release) so it can't reach later checks. */
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSLeftMouseUpMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                    inMode: NSDefaultRunLoopMode dequeue: YES])) { }
  return took;
}
typedef NSSegmentedControl<ABar> TestBar;

/* Keys that go on up the responder chain land here. */
@interface Catcher : NSResponder
{
@public
  NSMutableString *keys;
}
@end
@implementation Catcher
- (void)keyDown:(NSEvent *)e { [keys appendString: [e charactersIgnoringModifiers] ?: @"?"]; }
- (void)escapePressed:(id)s { [keys appendString: @"<esc button>"]; }
@end

static NSEvent *Key(NSWindow *w, NSString *chars)
{
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                      windowNumber: [w windowNumber] context: nil characters: chars charactersIgnoringModifiers: chars
                         isARepeat: NO keyCode: 0];
}
static NSString *Arrow(unichar c) { return [NSString stringWithCharacters: &c length: 1]; }

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
{
@public
  NSMutableArray *calls;
}
@property (nonatomic, strong) id root, bar, after, b2, b3;   /* outlets for the ids */
@end
@implementation Owner
- (instancetype)init { if ((self = [super init])) calls = [NSMutableArray array]; return self; }
- (void)log:(NSString *)what sender:(id)s
{
  NSString *arg = [s respondsToSelector: @selector(tr_actionArgument)] ? [s tr_actionArgument] : nil;
  [calls addObject: [NSString stringWithFormat: @"%@(%@)", what, arg ?: @"-"]];
}
- (void)reply:(id)s { [self log: @"reply" sender: s]; }
- (void)replyAll:(id)s { [self log: @"replyAll" sender: s]; }
- (void)forward:(id)s { [self log: @"forward" sender: s]; }
- (void)archive:(id)s { [self log: @"archive" sender: s]; }
- (void)junk:(id)s { [self log: @"junk" sender: s]; }
- (void)trash:(id)s { [self log: @"trash" sender: s]; }
- (void)snooze:(id)s { [self log: @"snooze" sender: s]; }
@end

static NSString *const kBar =
  @"<column id=\"root\" style=\"align-items: flex-start\">"
  @"<action-bar id=\"bar\">"
  @"<button action=\"reply:\" arg=\"m1\" kind=\"primary\">Reply</button>"
  @"<button action=\"replyAll:\" arg=\"m1\">Reply All</button>"
  @"<button action=\"forward:\" arg=\"m1\">Forward</button>"
  @"<button action=\"archive:\" arg=\"m1\" icon=\"check\">Archive</button>"
  @"<button action=\"junk:\" arg=\"m1\">Junk</button>"
  @"<button action=\"trash:\" arg=\"m1\" enabled=\"no\">Delete</button>"
  @"<button action=\"snooze:\" arg=\"m1\">Snooze</button>"
  @"</action-bar>"
  @"<label id=\"after\">after</label>"
  @"</column>";

static TRBoxView *Load(NSString *src, id owner, NSError **err)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"ab.trellis" error: err];
  return doc ? [TRLoader loadDocument: doc owner: owner error: err] : nil;
}

static NSString *LoadError(NSString *bar)
{
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column>%@</column>", bar], [Owner new], &err);
  return b ? nil : ([err localizedDescription] ?: @"(no message)");
}

static NSString *Join(NSArray *a) { return [a componentsJoinedByString: @"|"]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRBoxView *root = Load(kBar, owner, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); printf("ACTIONBAR FAIL\n"); return 1; }
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 120)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 900, 120)];
      [root layoutTrellis];
      NSView *v = [TRLoader viewWithIdentifier: @"bar" inView: root];
      printf("     the bar is a %s\n", v ? [NSStringFromClass([v class]) UTF8String] : "(none)");
      BOOL isBar = [v isKindOfClass: NSClassFromString(@"TRActionBar")];
      Expect("<action-bar> builds a TRActionBar (one segmented control)", isBar && [v isKindOfClass: [NSSegmentedControl class]]);
      if (!isBar) { printf("ACTIONBAR FAIL\n"); return 1; }
      TestBar *bar = (TestBar *)v;
      NSView *after = [TRLoader viewWithIdentifier: @"after" inView: root];

      /* Wide: every command shows, no More. */
      printf("     900 wide: %s (bar %g wide)\n", [Join([bar trellisVisibleTitles]) UTF8String], NSWidth([bar frame]));
      Expect("wide: all seven commands are segments, no More",
             [[bar trellisVisibleTitles] count] == 7 && [bar segmentCount] == 7 && [[bar trellisOverflowTitles] count] == 0);
      Expect("momentary: no segment stays selected", [[bar cell] trackingMode] == NSSegmentSwitchTrackingMomentary);
      Expect("the primary is Reply (segment 0)", [bar trellisPrimarySegment] == 0);
      Expect("Delete (enabled=\"no\") is a disabled segment", ![bar isEnabledForSegment: 5] && [bar isEnabledForSegment: 4]);
      CGFloat oneRow = NSHeight([bar frame]);

      /* A click on a segment sends that button's action and arg. */
      [bar trellisActivateSegment: 2];
      Expect("a segment sends its own action with its arg (forward(m1))",
             [owner->calls count] == 1 && [[owner->calls lastObject] isEqual: @"forward(m1)"]);
      [bar trellisActivateSegment: 5];
      Expect("a disabled segment sends nothing", [owner->calls count] == 1);
      Expect("...and the bar keeps no argument after the send", [bar tr_actionArgument] == nil);

      /* Narrow: the last commands go into More; the bar stays one row. */
      [root setFrame: NSMakeRect(0, 0, 330, 120)];
      [root layoutTrellis];
      NSArray *vis = [bar trellisVisibleTitles], *over = [bar trellisOverflowTitles];
      printf("     330 wide: %s + More[%s] (bar %g wide, %ld segments)\n", [Join(vis) UTF8String], [Join(over) UTF8String],
             NSWidth([bar frame]), (long)[bar segmentCount]);
      Expect("narrow: some commands overflow", [over count] > 0 && [vis count] + [over count] == 7);
      Expect("...into a last segment labelled More", [bar segmentCount] == (NSInteger)[vis count] + 1
             && [[bar labelForSegment: [bar segmentCount] - 1] isEqual: @"More"]);
      Expect("...from the end, in order", [over count] && [[over lastObject] isEqual: @"Snooze"]
             && [[vis firstObject] isEqual: @"Reply"]);
      Expect("the bar fits its box (no wider than 330)", NSMaxX([bar frame]) <= 330.5);
      Expect("...and stays one row (no taller than when wide)", fabs(NSHeight([bar frame]) - oneRow) < 0.5);
      Expect("the label below stays right below it", NSMaxY([after frame]) <= 120.5 && fabs(NSMinY([after frame]) - NSMaxY([bar frame])) < 12);
      NSMenu *menu = [bar trellisOverflowMenu];
      Expect("More's menu lists the overflowed commands", menu && [menu numberOfItems] == (NSInteger)[over count]);
      NSMenuItem *last = [menu numberOfItems] ? [menu itemAtIndex: [menu numberOfItems] - 1] : nil;
      if (last) printf("     last item: %s, %s, arg %s, target is the owner: %s\n", [[last title] UTF8String],
                       [NSStringFromSelector([last action]) UTF8String], [[last tr_actionArgument] UTF8String] ?: "(none)",
                       [last target] == owner ? "yes" : "no");
      Expect("...each with its action and arg (Snooze: snooze: m1)",
             last && [[last title] isEqual: @"Snooze"] && sel_isEqual([last action], @selector(snooze:))
             && [[last tr_actionArgument] isEqual: @"m1"] && [last target] == owner);
      NSInteger delIdx = menu ? [menu indexOfItemWithTitle: @"Delete"] : -1;
      Expect("...and a disabled command is a disabled item", delIdx < 0 || ![[menu itemAtIndex: delIdx] isEnabled]);
      [owner->calls removeAllObjects];
      if (last) [NSApp sendAction: [last action] to: [last target] from: last];
      Expect("choosing an overflowed item sends its action (snooze(m1))", [[owner->calls lastObject] isEqual: @"snooze(m1)"]);
      [owner->calls removeAllObjects];
      [bar trellisActivateSegment: 0];
      Expect("a visible segment still sends its own (reply(m1))", [[owner->calls lastObject] isEqual: @"reply(m1)"]);

      /* Narrowest: the primary and More, nothing else. */
      [root setFrame: NSMakeRect(0, 0, 40, 120)];
      [root layoutTrellis];
      printf("     40 wide: %s + More[%s]\n", [Join([bar trellisVisibleTitles]) UTF8String], [Join([bar trellisOverflowTitles]) UTF8String]);
      Expect("narrowest: the primary stays, everything else is in More",
             [[bar trellisVisibleTitles] isEqual: @[ @"Reply" ]] && [[bar trellisOverflowTitles] count] == 6);
      Expect("...and the primary is still marked", [bar trellisPrimarySegment] == 0);

      /* Wide again: every command comes back. */
      [root setFrame: NSMakeRect(0, 0, 900, 120)];
      [root layoutTrellis];
      Expect("wide again: all seven back, no More", [[bar trellisVisibleTitles] count] == 7 && [bar segmentCount] == 7);
      Expect("...and the arg-less send still works", ([bar trellisActivateSegment: 3], [[owner->calls lastObject] isEqual: @"archive(m1)"]));

      /* The primary draws in the accent; the others don't. */
      {
        [root display];
        NSRect br = [bar bounds];
        NSBitmapImageRep *rep = [bar bitmapImageRepForCachingDisplayInRect: br];
        [bar cacheDisplayInRect: br toBitmapImageRep: rep];
        CGFloat x0 = 6, x1 = [bar widthForSegment: 0] + 8;   /* inside Reply's segment, off its label; inside Reply All's */
        CGFloat sy = (CGFloat)[rep pixelsHigh] / NSHeight(br), sx = (CGFloat)[rep pixelsWide] / NSWidth(br);
        NSInteger py = (NSInteger)(NSHeight(br) / 2 * sy);
        NSColor *p0 = [[rep colorAtX: (NSInteger)(x0 * sx) y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *p1 = [[rep colorAtX: (NSInteger)(x1 * sx) y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *acc = [TRColorFromCSS(@"AccentColor") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        BOOL (^near)(NSColor *, NSColor *) = ^BOOL(NSColor *a, NSColor *b) {
          return a && b && fabs([a redComponent] - [b redComponent]) < 0.08 && fabs([a greenComponent] - [b greenComponent]) < 0.08
            && fabs([a blueComponent] - [b blueComponent]) < 0.08;
        };
        printf("     primary pixel %.2f %.2f %.2f, next %.2f %.2f %.2f, accent %.2f %.2f %.2f\n",
               [p0 redComponent], [p0 greenComponent], [p0 blueComponent], [p1 redComponent], [p1 greenComponent], [p1 blueComponent],
               [acc redComponent], [acc greenComponent], [acc blueComponent]);
        Expect("the primary segment is filled with the accent", near(p0, acc));
        Expect("...and the next one isn't", !near(p1, acc));
      }

      /* Mail's trial (mail-client): an instant click (release before
         press) acts; no segment stays selected after a command; the
         focus ring covers the segments, not a flex-stretched frame. */
      {
        [owner->calls removeAllObjects];
        [win orderFront: nil];
        CGFloat mid = [bar widthForSegment: 0] + [bar widthForSegment: 1] / 2;   /* Reply All */
        NSTimeInterval took = InstantClick(bar, NSMakePoint(mid, NSHeight([bar bounds]) / 2));
        printf("     instant click: %s, in %.2f s\n", [[owner->calls componentsJoinedByString: @", "] UTF8String], took);
        Expect("an instant click (release first) sends the segment's command at once", [owner->calls containsObject: @"replyAll(m1)"] && took < 0.5);
        BOOL any = NO;
        for (NSInteger i = 0; i < [bar segmentCount]; i++) any = any || [bar isSelectedForSegment: i];
        Expect("...and leaves no segment selected", !any);
        [bar setSelected: YES forSegment: 2];   /* as GNUstep's momentary tracking leaves it */
        [bar trellisActivateSegment: 2];
        any = NO;
        for (NSInteger i = 0; i < [bar segmentCount]; i++) any = any || [bar isSelectedForSegment: i];
        Expect("a command clears the momentary selection before it's sent", !any);

        /* A plain segmented control takes the instant click too. */
        Owner *o4 = [Owner new];
        TRBoxView *r4 = Load(@"<column style=\"align-items: flex-start\"><segmented id=\"b3\" action=\"reply:\">"
                             @"<item>One</item><item>Two</item></segmented></column>", o4, &err);
        NSWindow *w4 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 200, 300, 60) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [w4 setReleasedWhenClosed: NO];
        [w4 setContentView: r4];
        [r4 setFrame: NSMakeRect(0, 0, 300, 60)];
        [r4 layoutTrellis];
        [w4 orderFront: nil];
        [r4 display];
        NSSegmentedControl *sc = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"b3" inView: r4];
        NSTimeInterval took4 = InstantClick(sc, NSMakePoint(NSWidth([sc bounds]) * 0.75, NSHeight([sc bounds]) / 2));
        printf("     <segmented> instant click: segment %ld, %lu sent, in %.2f s\n", (long)[sc selectedSegment], (unsigned long)[o4->calls count], took4);
        Expect("<segmented>: an instant click selects the segment and sends the action at once",
               [sc selectedSegment] == 1 && [o4->calls count] == 1 && took4 < 0.5);
        [w4 orderOut: nil];

        /* The bar stretched by flex: 1 in a row. */
        Owner *o5 = [Owner new];
        TRBoxView *r5 = Load(@"<row><action-bar id=\"b2\" style=\"flex: 1\"><button action=\"reply:\">Reply</button>"
                             @"<button action=\"junk:\">Junk</button></action-bar></row>", o5, &err);
        [r5 setFrame: NSMakeRect(0, 0, 600, 40)];
        [r5 layoutTrellis];
        NSView *b5 = [TRLoader viewWithIdentifier: @"b2" inView: r5];
        CGFloat segs = 0;
        for (NSInteger i = 0; i < [(NSSegmentedControl *)b5 segmentCount]; i++) segs += [(NSSegmentedControl *)b5 widthForSegment: i];
        NSRect ring = [b5 respondsToSelector: @selector(trellisFocusRingRect)] ? [(TestBar *)b5 trellisFocusRingRect] : [b5 bounds];
        printf("     flex: 1 bar %g wide, segments %g, ring %g\n", NSWidth([b5 frame]), segs, NSWidth(ring));
        Expect("a stretched bar's focus ring covers its segments, not its frame", NSWidth(ring) <= segs + 4);
      }

      /* What Mail needs to adopt it: commands on and off after load,
         their argument changed, and the list (Gumdrop mirrors them in
         the toolbar). */
      {
        NSArray *cmds = [bar respondsToSelector: @selector(trellisCommands)] ? [bar trellisCommands] : nil;
        Expect("trellisCommands lists all seven, with action, arg, icon and primary",
               [cmds count] == 7 && [cmds[0][@"action"] isEqual: @"reply:"] && [cmds[0][@"primary"] boolValue]
               && [cmds[3][@"icon"] isEqual: @"check"] && [cmds[0][@"arg"] isEqual: @"m1"] && [cmds[5][@"enabled"] boolValue] == NO);
        if ([bar respondsToSelector: @selector(setTrellisCommandsEnabled:forAction:)])
          {
            Expect("all off (no email selected): 7 changed", [bar setTrellisCommandsEnabled: NO forAction: nil] == 7);
            BOOL anyOn = NO;
            for (NSInteger i = 0; i < [bar segmentCount]; i++) anyOn = anyOn || [bar isEnabledForSegment: i];
            Expect("...and every segment is disabled", !anyOn);
            [owner->calls removeAllObjects];
            [bar trellisActivateSegment: 0];
            Expect("...so nothing is sent", [owner->calls count] == 0);
            [bar setTrellisCommandsEnabled: YES forAction: nil];
            [bar setTrellisCommandEnabled: NO atIndex: 1];
            Expect("one off by index (Reply All)", ![bar isEnabledForSegment: 1] && [bar isEnabledForSegment: 0]);
            Expect("a new argument for every command (m2)", [bar setTrellisCommandArgument: @"m2" forAction: nil] == 7);
            [bar trellisActivateSegment: 0];
            Expect("...reaches the action (reply(m2))", [[owner->calls lastObject] isEqual: @"reply(m2)"]);
            [root setFrame: NSMakeRect(0, 0, 330, 120)];
            [root layoutTrellis];
            NSMenu *m = [bar trellisOverflowMenu];
            NSMenuItem *sn = [m numberOfItems] ? [m itemAtIndex: [m numberOfItems] - 1] : nil;
            Expect("...and More's items (Snooze: m2)", [[sn tr_actionArgument] isEqual: @"m2"]);
            [root setFrame: NSMakeRect(0, 0, 900, 120)];
            [root layoutTrellis];
          }
        else
          Expect("TRActionBar has setTrellisCommandsEnabled:forAction:", NO);
      }

      /* Daniel's pick for Mail under Cromatica (ask 13726): a colour per
         command by what it does (tone=, the state names), room for the
         theme's seams (pack tokens), which commands stay longest
         (priority=), and the bar no wider than its segments under flex: 1
         (Cromatica paints the last segment out to the frame). */
      {
        Owner *o6 = [Owner new];
        NSString *six = @"<button action=\"reply:\" tone=\"info\">Reply</button>"
                        @"<button action=\"replyAll:\" tone=\"info\">Reply all</button>"
                        @"<button action=\"forward:\" tone=\"info\">Forward</button>"
                        @"<button action=\"junk:\" tone=\"warning\">Needs me</button>"
                        @"<button action=\"archive:\" tone=\"success\" priority=\"1\">Done</button>"
                        @"<button action=\"snooze:\" tone=\"attention\">Move</button>";
        TRBoxView *r6 = Load([NSString stringWithFormat: @"<row><action-bar id=\"b2\" more-tone=\"attention\" style=\"flex: 1\">%@</action-bar></row>", six], o6, &err);
        if (r6 == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        TestBar *b6 = r6 ? (TestBar *)[TRLoader viewWithIdentifier: @"b2" inView: r6] : nil;
        [r6 setFrame: NSMakeRect(0, 0, 900, 40)];
        [r6 layoutTrellis];
        CGFloat segs = 0;
        for (NSInteger i = 0; i < [b6 segmentCount]; i++) segs += [b6 widthForSegment: i];
        printf("     flex: 1 in 900: frame %g, segments %g\n", NSWidth([b6 frame]), segs);
        Expect("flex: 1 leaves the bar's frame at its segments' width (a theme paints to the frame)",
               b6 && NSWidth([b6 frame]) <= segs + 2.5 && NSWidth([b6 frame]) >= segs);
        BOOL tones = [b6 respondsToSelector: @selector(trellisToneForSegment:)];
        Expect("tone= per command: Reply info, Needs me warning, Done success, Move attention",
               tones && [[b6 trellisToneForSegment: 0] isEqual: @"info"] && [[b6 trellisToneForSegment: 3] isEqual: @"warning"]
               && [[b6 trellisToneForSegment: 4] isEqual: @"success"] && [[b6 trellisToneForSegment: 5] isEqual: @"attention"]);
        Expect("...listed in trellisCommands", tones && [[b6 trellisCommands][4][@"tone"] isEqual: @"success"]);

        /* Narrow: Done (priority 1) stays; Reply all goes before it. */
        CGFloat w3 = 0;
        for (NSInteger i = 0; i < 3; i++) w3 += [b6 widthForSegment: i];   /* about Reply, Reply all, Forward */
        [r6 setFrame: NSMakeRect(0, 0, w3 + 10, 40)];
        [r6 layoutTrellis];
        NSArray *v6 = [b6 trellisVisibleTitles];
        printf("     priority at %g: %s + More[%s]\n", w3 + 10, [Join(v6) UTF8String], [Join([b6 trellisOverflowTitles]) UTF8String]);
        Expect("priority=\"1\" keeps Done visible while others go to More", [v6 containsObject: @"Done"] && [[b6 trellisOverflowTitles] count] > 0);
        NSArray *equal = [v6 subarrayWithRange: NSMakeRange(0, MAX([v6 count], 1u) - 1)];
        Expect("...the others, of equal priority, in order from the first", [equal count] > 0
               && [equal isEqual: [@[ @"Reply", @"Reply all", @"Forward", @"Needs me" ] subarrayWithRange: NSMakeRange(0, [equal count])]]);
        Expect("...in markup order", [v6 count] < 2 || [v6 indexOfObject: @"Done"] == [v6 count] - 1 || ![v6 containsObject: @"Move"]);
        Expect("More takes more-tone= (attention)", tones && [[b6 trellisToneForSegment: [b6 segmentCount] - 1] isEqual: @"attention"]);
        NSString *te = LoadError(@"<action-bar><button action=\"reply:\" tone=\"petrol\">R</button></action-bar>");
        Expect("a bad tone is a load error naming the list", te && [te rangeOfString: @"attention"].location != NSNotFound);
        Expect("a bad priority is a load error", LoadError(@"<action-bar><button action=\"reply:\" priority=\"high\">R</button></action-bar>") != nil);

        /* The theme's seams: pack tokens widen each segment. */
        [r6 setFrame: NSMakeRect(0, 0, 1200, 40)];
        [r6 layoutTrellis];
        CGFloat before0 = [b6 widthForSegment: 0], beforeLast = [b6 widthForSegment: 5];
        TRRolePack *sp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><theme-tokens>--tr-action-bar-item-padding: 20px; --tr-action-bar-seam: 10px;</theme-tokens></components>"
                                                          name: @"seam pack" error: &err];
        [TRRolePack registerPack: sp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *r7 = Load([NSString stringWithFormat: @"<row><action-bar id=\"b3\">%@</action-bar></row>", six], [Owner new], &err);
        [r7 setFrame: NSMakeRect(0, 0, 1200, 40)];
        [r7 layoutTrellis];
        TestBar *b7 = (TestBar *)[TRLoader viewWithIdentifier: @"b3" inView: r7];
        printf("     seam pack: Reply %g -> %g, Move (last) %g -> %g\n", before0, [b7 widthForSegment: 0], beforeLast, [b7 widthForSegment: 5]);
        Expect("--tr-action-bar-item-padding (20 a side) and --tr-action-bar-seam (10 between) widen the segments",
               fabs([b7 widthForSegment: 0] - (before0 + 16 + 10)) < 0.5 && fabs([b7 widthForSegment: 5] - (beforeLast + 16)) < 0.5);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* The keyboard (mail-client: Tab reached the bar, then nothing could
         be pressed). Left and Right move a focus mark between enabled
         segments, Home and End to the ends, Space, Return and Enter press
         the marked one; every other key (Mail's J, K, E, R) goes on up. */
      {
        Owner *o8 = [Owner new];
        TRBoxView *r8 = Load(@"<column style=\"align-items: flex-start\"><action-bar id=\"b2\">"
                             @"<button action=\"reply:\">Reply</button><button action=\"replyAll:\" enabled=\"no\">Reply all</button>"
                             @"<button action=\"forward:\">Forward</button><button action=\"archive:\">Done</button>"
                             @"</action-bar></column>", o8, &err);
        NSWindow *w8 = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 300, 600, 60) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [w8 setReleasedWhenClosed: NO];
        [w8 setContentView: r8];
        [r8 setFrame: NSMakeRect(0, 0, 600, 60)];
        [r8 layoutTrellis];
        Catcher *catcher = [Catcher new];
        catcher->keys = [NSMutableString string];
        [r8 setNextResponder: catcher];
        TestBar *b8 = (TestBar *)[TRLoader viewWithIdentifier: @"b2" inView: r8];
        [w8 makeKeyAndOrderFront: nil];
        BOOL took = [w8 makeFirstResponder: b8];
        BOOL has = [b8 respondsToSelector: @selector(trellisFocusedSegment)];
        Expect("the bar takes focus, marking its first command", took && has && [b8 trellisFocusedSegment] == 0);
        NSString *right = Arrow(NSRightArrowFunctionKey), *left = Arrow(NSLeftArrowFunctionKey);
        [b8 keyDown: Key(w8, right)];
        Expect("Right skips the disabled Reply all (Forward)", has && [b8 trellisFocusedSegment] == 2);
        [b8 keyDown: Key(w8, @" ")];
        Expect("Space presses the marked command (forward)", [[o8->calls lastObject] isEqual: @"forward(-)"]);
        BOOL any = NO;
        for (NSInteger i = 0; i < [b8 segmentCount]; i++) any = any || [b8 isSelectedForSegment: i];
        Expect("...and leaves nothing selected", !any);
        [b8 keyDown: Key(w8, Arrow(NSEndFunctionKey))];
        Expect("End goes to the last (Done)", has && [b8 trellisFocusedSegment] == 3);
        [b8 keyDown: Key(w8, right)];
        Expect("Right at the end stays", has && [b8 trellisFocusedSegment] == 3);
        [b8 keyDown: Key(w8, Arrow(NSHomeFunctionKey))];
        [b8 keyDown: Key(w8, left)];
        Expect("Home goes to the first; Left there stays", has && [b8 trellisFocusedSegment] == 0);
        NSRect ring = [b8 respondsToSelector: @selector(trellisFocusRingRect)] ? [b8 trellisFocusRingRect] : NSZeroRect;
        Expect("the ring goes round the marked command only", fabs(NSWidth(ring) - [b8 widthForSegment: 0]) < 3);
        [catcher->keys setString: @""];
        [b8 keyDown: Key(w8, @"j")];
        Expect("other keys (j) go on up the responder chain", [catcher->keys isEqual: @"j"]);
        /* Return and Enter press it too, as they press a focused button
           (password-manager: Return did nothing on a focused segment). */
        [o8->calls removeAllObjects];
        [b8 keyDown: Key(w8, @"\r")];
        [b8 keyDown: Key(w8, [NSString stringWithFormat: @"%C", (unichar)3])];
        printf("     Return, Enter: %s; up the chain: \"%s\"\n", [[o8->calls componentsJoinedByString: @", "] UTF8String], [catcher->keys UTF8String]);
        Expect("Return and Enter press the marked command (reply), as Space does, and don't go on up",
               [o8->calls isEqual: (@[ @"reply(-)", @"reply(-)" ])] && [catcher->keys isEqual: @"j"]);
        [w8 makeFirstResponder: nil];
        Expect("out of focus, no command is marked", has && [b8 trellisFocusedSegment] == -1);

        /* More from the keyboard (mail-client: Space on More opened
           nothing in Mail): its menu opens under it with the first item
           highlighted; Up and Down move, Return chooses, Escape closes;
           no key reaches the app while it's open. */
        [r8 setFrame: NSMakeRect(0, 0, 150, 60)];
        [r8 layoutTrellis];
        [w8 makeFirstResponder: nil];
        [w8 makeFirstResponder: b8];
        printf("     narrow keyboard bar: %s + More[%s]\n", [Join([b8 trellisVisibleTitles]) UTF8String], [Join([b8 trellisOverflowTitles]) UTF8String]);
        [b8 keyDown: Key(w8, Arrow(NSEndFunctionKey))];
        NSInteger moreSeg = [b8 segmentCount] - 1;
        BOOL onMore = has && [b8 trellisFocusedSegment] == moreSeg && [[b8 labelForSegment: moreSeg] isEqual: @"More"];
        Expect("End marks More", onMore);
#ifdef GNUSTEP
        /* GNUstep: Trellis drives More's menu from the keyboard (NSMenuView);
           Cocoa's pull-down menu has its own keyboard handling. */
        BOOL canOpen = [b8 respondsToSelector: @selector(trellisOpenOverflowMenu)];
        [o8->calls removeAllObjects];
        [catcher->keys setString: @""];
        if (onMore) [b8 keyDown: Key(w8, @" ")];
        NSMenu *om = canOpen ? [b8 trellisOpenOverflowMenu] : nil;
        NSMenuView *mv = (NSMenuView *)[om menuRepresentation];
        BOOL shown = om && [[mv window] isVisible];
        printf("     Space on More: menu %s, highlighted %ld of %ld\n", shown ? "open" : "not open",
               (long)(shown ? [mv highlightedItemIndex] : -1), (long)[om numberOfItems]);
        Expect("Space on More opens its menu", shown);
        NSInteger first = shown ? [mv highlightedItemIndex] : -1;
        NSString *firstOn = nil;
        for (NSMenuItem *mi in [[b8 trellisOverflowMenu] itemArray]) if ([mi isEnabled]) { firstOn = [mi title]; break; }
        Expect("...with the first enabled command highlighted (Reply all is off: Forward)",
               shown && first >= 0 && [[[om itemAtIndex: first] title] isEqual: firstOn] && [firstOn isEqual: @"Forward"]);
        [b8 keyDown: Key(w8, Arrow(NSDownArrowFunctionKey))];
        NSInteger second = shown ? [mv highlightedItemIndex] : -1;
        Expect("Down moves to the next command", shown && second > first);
        [b8 keyDown: Key(w8, @"j")];
        Expect("while it's open no key reaches the app", [catcher->keys length] == 0);
        NSString *chosen = second >= 0 ? [[om itemAtIndex: second] title] : nil;
        [b8 keyDown: Key(w8, @"\r")];
        printf("     Return chose %s: %s\n", [chosen UTF8String] ?: "(none)", [[o8->calls componentsJoinedByString: @", "] UTF8String]);
        Expect("Return chooses it (its command runs) and closes the menu",
               [o8->calls count] == 1 && ![[mv window] isVisible] && [b8 trellisOpenOverflowMenu] == nil);
        Expect("...and the mark stays on More", has && [b8 trellisFocusedSegment] == moreSeg);
        /* It opens below the bar, not over what's above it (mail-client:
           it covered the email's subject). */
        [b8 keyDown: Key(w8, @" ")];
        NSMenu *om1 = canOpen ? [b8 trellisOpenOverflowMenu] : nil;
        NSWindow *mw = [[om1 menuRepresentation] window];
        NSRect barOnScreen = [b8 convertRect: [b8 bounds] toView: nil];
        barOnScreen.origin = [w8 convertBaseToScreen: barOnScreen.origin];
        printf("     menu window y %g..%g, bar y %g..%g (screen)\n", NSMinY([mw frame]), NSMaxY([mw frame]),
               NSMinY(barOnScreen), NSMaxY(barOnScreen));
        Expect("More's keyboard menu opens below the bar", mw && NSMaxY([mw frame]) <= NSMinY(barOnScreen) + 2);

        /* Escape while it's open closes the menu, even with a button whose
           key equivalent is Escape in the window (Mail's drawer Close):
           key equivalents run before keyDown:. */
        NSButton *esc = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
        [esc setKeyEquivalent: @"\e"];
        [esc setTarget: catcher];
        [esc setAction: @selector(escapePressed:)];
        [r8 addSubview: esc];
        [catcher->keys setString: @""];
        [NSApp sendEvent: Key(w8, @"\e")];
        printf("     Escape through the app: menu %s, %s\n", [b8 trellisOpenOverflowMenu] ? "still open" : "closed",
               [catcher->keys length] ? [catcher->keys UTF8String] : "no button");
        Expect("Escape through the app closes the menu, not the window's Escape button",
               om1 && [b8 trellisOpenOverflowMenu] == nil && [catcher->keys length] == 0);
        [b8 keyDown: Key(w8, @" ")];
        [catcher->keys setString: @""];
        BOOL tookEsc = [w8 performKeyEquivalent: Key(w8, @"\e")];
        Expect("...and as a key equivalent: the bar takes Escape before the window's Escape button",
               tookEsc && [b8 trellisOpenOverflowMenu] == nil && [catcher->keys length] == 0);
        [esc removeFromSuperview];
        if ([b8 trellisOpenOverflowMenu]) [b8 keyDown: Key(w8, @"\e")];

        [o8->calls removeAllObjects];
        [b8 keyDown: Key(w8, @" ")];
        NSMenu *om2 = canOpen ? [b8 trellisOpenOverflowMenu] : nil;
        [b8 keyDown: Key(w8, Arrow(0x1b))];
        Expect("Escape closes it without a command", om2 != nil && [b8 trellisOpenOverflowMenu] == nil
               && ![[[om2 menuRepresentation] window] isVisible] && [o8->calls count] == 0);
#else
        printf("     SKIP More's keyboard menu: Cocoa's own pull-down handles its keys\n");
#endif
        [w8 makeFirstResponder: nil];

        /* <segmented>: the same keys; Space selects. */
        Owner *o9 = [Owner new];
        TRBoxView *r9 = Load(@"<column style=\"align-items: flex-start\"><segmented id=\"b3\" action=\"reply:\">"
                             @"<item>One</item><item>Two</item><item>Three</item></segmented></column>", o9, &err);
        [w8 setContentView: r9];
        [r9 setFrame: NSMakeRect(0, 0, 600, 60)];
        [r9 layoutTrellis];
        NSSegmentedControl *s9 = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"b3" inView: r9];
        [w8 makeFirstResponder: s9];
        [s9 keyDown: Key(w8, right)];
        [s9 keyDown: Key(w8, right)];
        [s9 keyDown: Key(w8, @" ")];
        Expect("<segmented>: Right, Right, Space selects Three and sends the action",
               [s9 selectedSegment] == 2 && [o9->calls count] == 1);
        [w8 orderOut: nil];
      }

      /* A primary that isn't first stays visible when the rest overflow. */
      Owner *o2 = [Owner new];
      TRBoxView *r2 = Load(@"<column style=\"align-items: flex-start\"><action-bar id=\"b2\">"
                           @"<button action=\"archive:\">Archive</button><button action=\"junk:\">Junk</button>"
                           @"<button action=\"trash:\">Delete</button><button action=\"reply:\" kind=\"primary\">Reply</button>"
                           @"</action-bar></column>", o2, &err);
      TestBar *b2 = r2 ? (TestBar *)[TRLoader viewWithIdentifier: @"b2" inView: r2] : nil;
      [r2 setFrame: NSMakeRect(0, 0, 40, 60)];
      [r2 layoutTrellis];
      printf("     a late primary at 40 wide: %s + More[%s]\n", [Join([b2 trellisVisibleTitles]) UTF8String], [Join([b2 trellisOverflowTitles]) UTF8String]);
      Expect("a primary placed last stays visible; the others overflow",
             [[b2 trellisVisibleTitles] isEqual: @[ @"Reply" ]] && [b2 trellisPrimarySegment] == 0);
      [b2 trellisActivateSegment: 0];
      Expect("...and its segment sends its action", [[o2->calls lastObject] isEqual: @"reply(-)"]);

      /* The pack's kind default reaches the control (as view-switcher). */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><kind element=\"action-bar\" name=\"default\">-tr-theme-style: linked</kind></components>"
                                                       name: @"action-bar pack" error: &err];
      if (p == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRBoxView *r3 = Load(@"<column><action-bar id=\"b3\"><button action=\"reply:\">Reply</button></action-bar></column>", [Owner new], &err);
      id b3 = r3 ? [TRLoader viewWithIdentifier: @"b3" inView: r3] : nil;
      Expect("a pack's -tr-theme-style on kind default reaches the bar",
             ![b3 respondsToSelector: @selector(GSThemeStyle)] || [[b3 GSThemeStyle] isEqual: @"linked"]);
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      /* Load errors. */
      NSString *e1 = LoadError(@"<action-bar><label>x</label></action-bar>");
      Expect("only <button>s inside", e1 && [e1 rangeOfString: @"<button>"].location != NSNotFound);
      NSString *e2 = LoadError(@"<action-bar><button kind=\"primary\" action=\"reply:\">A</button><button kind=\"primary\" action=\"reply:\">B</button></action-bar>");
      Expect("one primary at most", e2 && [e2 rangeOfString: @"primary"].location != NSNotFound);
      NSString *e3 = LoadError(@"<action-bar></action-bar>");
      Expect("an empty bar is an error", e3 != nil);
      NSString *e4 = LoadError(@"<action-bar><button kind=\"destructive\" action=\"trash:\">D</button></action-bar>");
      Expect("a kind other than primary is an error", e4 && [e4 rangeOfString: @"primary"].location != NSNotFound);
      NSString *e5 = LoadError(@"<action-bar><button action=\"noSuchAction:\">D</button></action-bar>");
      Expect("an action the owner lacks is an error", e5 && [e5 rangeOfString: @"noSuchAction:"].location != NSNotFound);
      NSString *e6 = LoadError(@"<action-bar action=\"reply:\"><button action=\"reply:\">A</button></action-bar>");
      Expect("action= on the bar itself is an error (it goes on each button)", e6 != nil);

      printf(gFail ? "ACTIONBAR FAIL\n" : "ACTIONBAR OK\n");
    }
  return gFail ? 1 : 0;
}
