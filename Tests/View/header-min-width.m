/* A header's search field with a min-width gives way before anything goes
   into the More menu, and the keyboard reaches that menu (password-manager:
   in a small window Search and Add could only be used with the mouse).
   Headless, in a theme's header bar (-setGSThemeTitlebarHeaderView:), with
   no pack directive. The header is Vault's: a center search 230 wide with
   min-width: 60px and an "Add" primary. Checked:
   A. narrowing 1 pt at a time from the natural width to -minimumSize:
      nothing overlaps or leaves the bar; the field is between 60 and 230;
      Add is in the bar until the field is at 60;
   B. widening again gives the same bar at each width;
   C. a field without a min-width keeps its width (no change for it);
   D. the pack's -tr-shrink-to: 130px and min-width: 60px: the wider wins;
   E. Tab goes through search, Add and the content when all fit, and
      through search, More and the content when Add is in the menu; wide
      again, More is no stop; Shift-Tab walks it back;
   F. Space on More opens its menu directly under the button (libs-gui puts
      a context menu at the mouse), holding Add; Escape closes it and does
      nothing; Space, Down and Return press Add, once; Tab closes it and
      goes on.
   TRSCALE in the environment sets GSScaleFactor. Prints HEADERMINWIDTH OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0, gAdded = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A theme's title bar: the bar goes into the window's frame. */
@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v
{
  [self.headerView removeFromSuperview];
  self.headerView = v;
  if (v) [([[self contentView] superview] ?: [self contentView]) addSubview: v];
  return YES;
}
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface NSView (HeaderBarTheme)
- (NSArray<NSValue *> *)controlRects;
- (NSSize)naturalSize;
- (NSSize)minimumSize;
- (NSMenu *)trellisOpenOverflowMenu;
@end

@interface Owner : NSObject
@end
@implementation Owner
- (void)add:(id)s { (void)s; gAdded++; }
@end

static NSMutableArray *gKeep;

static NSView *FindIn(NSView *root, NSString *ident)
{
  for (NSView *s in [root subviews])
    {
      if ([[s identifier] isEqual: ident]) return s;
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}
static NSView *In(BarWindow *w, NSString *ident)
{
  return FindIn(w.headerView, ident) ?: FindIn([w contentView], ident);
}
static BOOL Shown(BarWindow *w, NSString *ident)
{
  NSView *v = FindIn(w.headerView, ident);
  return v != nil && ![v isHiddenOrHasHiddenAncestor];
}
static CGFloat FieldW(BarWindow *w) { return NSWidth([[FindIn(w.headerView, @"find") superview] frame]); }
static void Width(BarWindow *w, CGFloat W) { [w.headerView setFrame: NSMakeRect(0, 0, W, 40)]; }

static BOOL Fits(NSView *bar)
{
  NSArray *r = [bar controlRects];
  for (NSUInteger i = 0; i < [r count]; i++)
    {
      NSRect a = [r[i] rectValue];
      if (NSMinX(a) < -0.5 || NSMaxX(a) > NSWidth([bar frame]) + 0.5) return NO;
      for (NSUInteger j = i + 1; j < [r count]; j++)
        if (NSIntersectsRect(NSInsetRect(a, 0.5, 0), [r[j] rectValue])) return NO;
    }
  return YES;
}

static void Turn(void)
{
  for (int i = 0; i < 4; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

static BarWindow *Window(NSString *fieldStyle, NSString *kinds)
{
  NSError *e = nil;
  NSString *theme = [TRRolePack activeThemeName];
  if (kinds != nil)
    {
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\">%@</components>", (long)TRRolesVersion, kinds] name: @"minw" error: &e];
      [TRRolePack registerPack: pk forTheme: theme];
    }
  NSString *src = [NSString stringWithFormat:
    @"<column><window-header title=\"Vault\">"
    @"<field id=\"find\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" style=\"%@\"/>"
    @"<button id=\"add\" no-outlet=\"yes\" kind=\"primary\" action=\"add:\">Add</button>"
    @"</window-header><field id=\"c1\" no-outlet=\"yes\"/><field id=\"c2\" no-outlet=\"yes\"/></column>", fieldStyle];
  Owner *o = [Owner new];
  [gKeep addObject: o];
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"minw.trellis" error: NULL]
                                     owner: o options: nil error: &e];
  if (root == nil) { printf("FAIL load: %s\n", [[e localizedDescription] UTF8String]); exit(1); }
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(80, 80, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root layoutTrellis];
  [gKeep addObject: w];
  if (kinds != nil) [TRRolePack registerPack: nil forTheme: theme];
  return w;
}

static NSString *Focused(BarWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  NSString *s = [fr isKindOfClass: [NSView class]] ? [fr identifier] : nil;
  return [s isEqual: @"tr-header-overflow"] ? @"more" : s ?: @"none";
}
static NSString *Walk(BarWindow *w, NSString *from, BOOL back, int n)
{
  NSMutableArray *a = [NSMutableArray array];
  NSString *ch = back ? [NSString stringWithFormat: @"%C", (unichar)0x19] : @"\t";
  [w makeFirstResponder: In(w, from)];
  for (int i = 0; i < n; i++)
    {
      [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                                modifierFlags: back ? NSEventModifierFlagShift : 0 timestamp: 0
                                 windowNumber: [w windowNumber] context: nil characters: ch
                  charactersIgnoringModifiers: ch isARepeat: NO keyCode: 48]];
      Turn();
      [a addObject: Focused(w)];
    }
  return [a componentsJoinedByString: @","];
}
static void ExpectWalk(NSString *what, NSString *got, NSString *want)
{
  if (![got isEqual: want]) printf("     %s\n", [got UTF8String]);
  Expect([NSString stringWithFormat: @"%@: %@", what, want], [got isEqual: want]);
}

/* A key press as the app gets it: from the queue (so that it's the current
   event), then straight to the window, since without a window manager NSApp
   has no key window to send it to. */
static void Press(NSWindow *w, unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [NSApp postEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                 windowNumber: [w windowNumber] context: nil characters: s
                  charactersIgnoringModifiers: s isARepeat: NO keyCode: 0] atStart: NO];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if ([e type] == NSEventTypeKeyDown)
        {
          if (![w performKeyEquivalent: e]) [w sendEvent: e];
          break;
        }
      if (e != nil) [NSApp sendEvent: e];
    }
  Turn();
}

int main(void)
{
  @autoreleasepool
    {
      NSString *scale = [[NSProcessInfo processInfo] environment][@"TRSCALE"];
      if ([scale length])
        {
          NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
          NSMutableDictionary *args = [([ud volatileDomainForName: NSArgumentDomain] ?: @{}) mutableCopy];
          args[@"GSScaleFactor"] = scale;
          [ud removeVolatileDomainForName: NSArgumentDomain];
          [ud setVolatileDomain: args forName: NSArgumentDomain];
        }
      [NSApplication sharedApplication];
      gKeep = [NSMutableArray array];

      BarWindow *w = Window(@"width: 230px; min-width: 60px", nil);
      NSView *bar = w.headerView;
      CGFloat natural = [bar naturalSize].width, least = [bar minimumSize].width;
      printf("     natural %.0f, minimum %.0f, scale %.2g\n", natural, least, [w userSpaceScaleFactor]);
      BOOL fits = YES, range = YES, order = YES, same = YES, shrunk = NO, menu = NO;
      NSMutableDictionary *was = [NSMutableDictionary dictionary];
      for (CGFloat W = natural + 5; W >= least; W -= 1)
        {
          Width(w, W);
          CGFloat f = FieldW(w);
          BOOL add = Shown(w, @"add");
          fits &= Fits(bar);
          range &= f >= 59.5 - TestPixel() && f <= 230.5 + TestPixel();
          if (add && f < 229) shrunk = YES;
          if (!add && !menu) { menu = YES; Width(w, W + 1); order &= FieldW(w) < 61.5; }
          was[@(W)] = [NSString stringWithFormat: @"%d %.0f", add, f];
        }
      for (CGFloat W = least; W <= natural + 5; W += 1)
        {
          CGFloat key = natural + 5 - round(natural + 5 - W);
          Width(w, key);
          if (was[@(key)] != nil)
            same &= [was[@(key)] isEqual: [NSString stringWithFormat: @"%d %.0f", Shown(w, @"add"), FieldW(w)]];
        }
      Expect(@"A nothing overlaps or leaves the bar at any width", fits);
      Expect(@"A the field is between its min-width and its width", range);
      Expect(@"A it gets narrower while Add stays", shrunk);
      Expect(@"A Add goes into the menu, and only once the field is at its min-width", menu && order);
      Expect(@"B wider again, the bar is the same", same);

      BarWindow *plain = Window(@"width: 230px", nil);
      Width(plain, [plain.headerView naturalSize].width - 20);
      Expect(@"C a field without a min-width keeps its width", fabs(FieldW(plain) - 230) < 1 + TestPixel());

      BarWindow *both = Window(@"width: 230px; min-width: 60px",
                               @"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");
      Width(both, [both.headerView minimumSize].width);
      BarWindow *own = Window(@"width: 230px; min-width: 150px",
                              @"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");
      Width(own, [own.headerView minimumSize].width);
      Expect(@"D the wider of the pack's and the field's own counts",
             fabs(FieldW(both) - 130) < 1 && fabs(FieldW(own) - 150) < 1);

      [w makeKeyAndOrderFront: nil];
      Width(w, natural + 5);
      Turn();
      ExpectWalk(@"E Tab, all in the bar", Walk(w, @"c2", NO, 4), @"find,add,c1,c2");
      Width(w, least);
      Turn();
      ExpectWalk(@"E Tab, Add in the menu", Walk(w, @"c2", NO, 4), @"find,more,c1,c2");
      ExpectWalk(@"E Shift-Tab, Add in the menu", Walk(w, @"c1", YES, 4), @"more,find,c2,c1");

      NSButton *more = (NSButton *)FindIn(bar, @"tr-header-overflow");
      NSRect r = [w convertRectToScreen: [more convertRect: [more bounds] toView: nil]];
      [w makeFirstResponder: more];
      Press(w, ' ');
      NSMenu *menu1 = [more trellisOpenOverflowMenu];
      Expect(@"F Space on More opens its menu, with Add in it", menu1 != nil && [menu1 indexOfItemWithTitle: @"Add"] > 0);
      NSRect mf = [[[menu1 menuRepresentation] window] frame];
      printf("     the menu %s, the button %s\n", [NSStringFromRect(mf) UTF8String], [NSStringFromRect(r) UTF8String]);
      Expect(@"F directly under the button", menu1 != nil && fabs(NSMaxY(mf) - NSMinY(r)) <= 8 && NSMinX(mf) < NSMaxX(r) && NSMaxX(mf) > NSMinX(r));
      Press(w, 0x1b);
      Expect(@"F Escape closes it and does nothing", [more trellisOpenOverflowMenu] == nil && gAdded == 0);
      Expect(@"F the keyboard is still on More", [Focused(w) isEqual: @"more"]);
      Press(w, ' ');
      Press(w, NSDownArrowFunctionKey);
      Press(w, '\r');
      Expect(@"F Space, Down, Return press Add, once", [more trellisOpenOverflowMenu] == nil && gAdded == 1);
      Press(w, ' ');
      Press(w, '\t');
      Expect(@"F Tab closes it and goes on", [more trellisOpenOverflowMenu] == nil && [Focused(w) isEqual: @"c1"] && gAdded == 1);

      Width(w, natural + 5);
      Turn();
      ExpectWalk(@"E wide again, More is no stop", Walk(w, @"c2", NO, 4), @"find,add,c1,c2");
      for (id k in gKeep) if ([k isKindOfClass: [NSWindow class]]) [k close];
      printf(gFail ? "HEADERMINWIDTH FAIL\n" : "HEADERMINWIDTH OK\n");
    }
  return gFail ? 1 : 0;
}
