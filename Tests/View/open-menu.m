/* A <menu> or any NSMenu opened from code (0.22, headless): under a view
   or at a point, whole on the screen wherever that is, worked by keys,
   with the owner and argument given. Prints OPENMENU OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRContextMenu.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
{
@public
  NSMutableArray *sent;
}
@end
@implementation Owner
- (void)open:(id)s { [sent addObject: [@"open " stringByAppendingString: [s tr_actionArgument] ?: @"-"]]; }
- (void)remove:(id)s { [sent addObject: [@"remove " stringByAppendingString: [s tr_actionArgument] ?: @"-"]]; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSUIntegerMax untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01] inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

#ifdef GNUSTEP
static NSWindow *gWin;
/* Without a title bar it couldn't be key, and keys go to the key window. */
@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end
/* The menu's window: the one that came since. */
static NSWindow *MenuWindow(void)
{
  for (NSWindow *w in [NSApp windows])
    if (w != gWin && [w isVisible] && [[w contentView] isKindOfClass: [NSMenuView class]]) return w;
  for (NSWindow *w in [NSApp windows])
    {
      if (w == gWin || ![w isVisible]) continue;
      for (NSView *v in [[w contentView] subviews]) if ([v isKindOfClass: [NSMenuView class]]) return w;
    }
  return nil;
}
static void Key(unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [NSApp sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                               windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];   /* which has it know its key window */
      NSError *err = nil;
      Owner *o = [Owner new];
      o->sent = [NSMutableArray array];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column><menu id=\"m\"><item action=\"open:\">Open</item><separator/><item action=\"remove:\" arg=\"all\">Remove</item><item action=\"open:\" enabled=\"no\">Off</item></menu>"
        @"<button id=\"b\" no-outlet=\"yes\">More</button></column>" name: @"t.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: doc owner: nil options: nil error: &err];
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSView *b = [TRLoader viewWithIdentifier: @"b" inView: root];
      NSMenu *m = [TRContextMenu menuWithIdentifier: @"m" forView: b owner: o argument: @"k3"];
      Expect(@"a <menu> no element names, by its id", [m numberOfItems] == 4 && [[(NSMenuItem *)[m itemAtIndex: 0] title] isEqualToString: @"Open"]
             && [(NSMenuItem *)[m itemAtIndex: 0] target] == o);
      Expect(@"an id there isn't: nil", [TRContextMenu menuWithIdentifier: @"nope" forView: b owner: o argument: nil] == nil);
      Expect(@"not in a window: NO", ![TRContextMenu openMenu: m fromView: b]);

      TRLoadOptions *opt = [TRLoadOptions new];
      opt.allowedActions = [NSSet setWithObject: @"open:"];
      err = nil;
      TRBoxView *no = [TRLoader loadDocument: doc owner: nil options: opt error: &err];
      printf("     %s\n", [[err localizedDescription] UTF8String]);
      Expect(@"an action the page may not send is a load error in a menu only code opens too", no == nil && [[err localizedDescription] rangeOfString: @"'remove:' is not allowed"].location != NSNotFound);
#ifdef GNUSTEP
      NSRect all = [[NSScreen mainScreen] visibleFrame];
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(200, 300, 160, 60) styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [root setFrame: [[gWin contentView] bounds]];
      [[gWin contentView] addSubview: root];
      [root layoutTrellis];
      [NSApp activateIgnoringOtherApps: YES];
      [gWin makeKeyAndOrderFront: nil];
      Turn();
      Expect(@"the window has the keys", [NSApp keyWindow] == gWin);
      struct { const char *name; CGFloat x, y; } at[] = {
        { "in the middle", NSMidX(all), NSMidY(all) }, { "at the bottom", NSMidX(all), NSMinY(all) }, { "at the right edge", NSMaxX(all) - 40, NSMidY(all) },
        { "in the bottom right corner", NSMaxX(all) - 40, NSMinY(all) }, { "at the left edge", NSMinX(all) - 30, NSMidY(all) }, { "at the top", NSMidX(all), NSMaxY(all) - 60 } };
      for (int i = 0; i < 6; i++)
        {
          [gWin setFrameOrigin: NSMakePoint(at[i].x, at[i].y)];
          Turn();
          NSRect from = [b convertRect: [b visibleRect] toView: nil];
          from.origin = [gWin convertBaseToScreen: from.origin];
          for (int point = 0; point < 2; point++)
            {
              NSString *name = [NSString stringWithFormat: @"%@, %s", point ? @"at a point" : @"under a view", at[i].name];
              BOOL ok = point ? [TRContextMenu openMenu: m atPoint: NSMakePoint(5, 5) inView: b] : [TRContextMenu openMenu: m fromView: b];
              NSWindow *w = MenuWindow();
              NSRect f = [w frame];
              Expect([name stringByAppendingString: @": opened, whole on the screen"], ok && w != nil && NSContainsRect(NSInsetRect(all, -1, -1), f));
              if (!point) Expect([name stringByAppendingString: @": not over the button"], NSIsEmptyRect(NSInsetRect(NSIntersectionRect(f, from), 1, 1)));
              if (!w) continue;
              if (!NSContainsRect(NSInsetRect(all, -1, -1), f)) printf("     %s in %s\n", [NSStringFromRect(f) UTF8String], [NSStringFromRect(all) UTF8String]);
              [o->sent removeAllObjects];
              Key(NSDownArrowFunctionKey);
              Key('\r');
              Expect([name stringByAppendingString: @": Down and Return choose the second item"], [o->sent isEqual: @[ @"remove all" ]] && MenuWindow() == nil);
            }
        }
      [TRContextMenu openMenu: m fromView: b];
      Key('\r');
      Expect(@"Return on the first: the argument given", [[o->sent lastObject] isEqual: @"open k3"] && MenuWindow() == nil);
      [o->sent removeAllObjects];
      [TRContextMenu openMenu: m fromView: b];
      Key(0x1b);
      Expect(@"Escape closes it, and sends nothing", [o->sent count] == 0 && MenuWindow() == nil);
#endif
      printf("OPENMENU %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
