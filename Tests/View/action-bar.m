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
@end
typedef NSSegmentedControl<ABar> TestBar;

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
