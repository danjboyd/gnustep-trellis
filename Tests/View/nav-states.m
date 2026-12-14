/* Hover and pressed looks for nav-item rows (headless; Mail's held-down
   look, Dan's chat #9527): packs style them with "hover" and "pressed"
   kinds (a -tr-tint state layer by default), Trellis sets the states.
   - a nav-item row tracks them; pressing its title (the flat button's
     highlight) or the row background sets "pressed", releasing clears it;
   - mouseEntered/Exited set and clear "hover";
   - the default layer darkens the row, and a selected row's colour shows
     through it;
   - a pack's own pressed kind is used.
   Prints NAVSTATES OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import <objc/runtime.h>

/* The row's pressed-state changes, recorded (a real press runs a tracking
   loop: the state is on only inside it). */
static NSMutableArray *gPressed;
static IMP gSetState;
static void RecordState(id self, SEL _cmd, NSString *state, BOOL on)
{
  if ([state isEqual: @"pressed"]) [gPressed addObject: @(on)];
  ((void (*)(id, SEL, NSString *, BOOL))gSetState)(self, _cmd, state, on);
}

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic) int picks;
@end
@implementation Owner
- (void)pick:(id)sender { self.picks++; }
@end

static NSButton *TitleButton(NSView *v, NSString *title)
{
  for (NSView *s in [v subviews])
    {
      if ([s isKindOfClass: [NSButton class]] && [[(NSButton *)s title] isEqual: title]) return (NSButton *)s;
      NSButton *b = TitleButton(s, title);
      if (b) return b;
    }
  return nil;
}

static TRBoxView *RowOf(NSView *v)
{
  for (NSView *a = v; a; a = [a superview])
    if ([a isKindOfClass: [TRBoxView class]] && [(TRBoxView *)a tr_tracksInteractionStates]) return (TRBoxView *)a;
  return nil;
}

/* The row's colour at a point near its trailing edge (past the title). */
static NSColor *RowColour(TRBoxView *root, TRBoxView *row)
{
  [root layoutTrellis];
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect r = [root convertRect: [row bounds] fromView: row];
  CGFloat k = [rep pixelsWide] / NSWidth([root bounds]);
  NSInteger x = (NSInteger)((NSMaxX(r) - 6) * k);
  NSInteger y = (NSInteger)(NSMidY(r) * k);
  if (![root isFlipped]) y = [rep pixelsHigh] - 1 - y;
  return [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
}

static CGFloat Lum(NSColor *c) { return 0.3 * [c redComponent] + 0.59 * [c greenComponent] + 0.11 * [c blueComponent]; }

static NSEvent *Mouse(NSEventType t, NSWindow *w, NSPoint p)
{
  return [NSEvent mouseEventWithType: t location: p modifierFlags: 0 timestamp: 0 windowNumber: [w windowNumber]
                             context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}

/* The fallback pack's layers are checked (the macOS pack draws no hover:
   AppKit sidebars have none; checked at the end). */
static NSDictionary *gArgsAtStart;
static void PinRolePack(NSString *value)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  if (gArgsAtStart == nil) gArgsAtStart = [[ud volatileDomainForName: NSArgumentDomain] copy] ?: @{};
  NSMutableDictionary *vol = [gArgsAtStart mutableCopy];
  if (value) vol[@"TrellisRolePack"] = value;
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      PinRolePack(@"none");
      NSString *src =
        @"<column style=\"flex-grow: 1; background-color: #ffffff\"><nav-sidebar>"
        @"<nav-item title=\"Inbox\" action=\"pick:\" selected=\"yes\"/>"
        @"<nav-item title=\"Sent\" action=\"pick:\"/>"
        @"</nav-sidebar></column>";
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"nav.trellis" error: &err]
                                         owner: owner options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 200) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 240, 200)];
      [root layoutTrellis];
      [w orderFront: nil];
      NSButton *sent = TitleButton(root, @"Sent"), *inbox = TitleButton(root, @"Inbox");
      TRBoxView *row = RowOf(sent), *selRow = RowOf(inbox);
      Expect("a nav-item row tracks hover and pressed", row != nil && selRow != nil && row != selRow);

      NSColor *plain = RowColour(root, row);
      [RowOf(sent) tr_setInteractionState: @"pressed" active: YES];
      BOOL pressedState = [row.node hasTrellisState: @"pressed"];
      NSColor *pressed = RowColour(root, row);
      [RowOf(sent) tr_setInteractionState: @"pressed" active: NO];
      NSColor *after = RowColour(root, row);
      Expect("the row's pressed state is set (the real press on the title is checked below)", pressedState);
      Expect("...which darkens the row (the default state layer), and releasing clears it",
             Lum(pressed) < Lum(plain) - 0.05 && fabs(Lum(after) - Lum(plain)) < 0.01 && ![row.node hasTrellisState: @"pressed"]);
      printf("     row luminance: %.3f plain, %.3f pressed, %.3f after\n", Lum(plain), Lum(pressed), Lum(after));

      NSEvent *enter = [NSEvent enterExitEventWithType: NSEventTypeMouseEntered location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];
      NSEvent *leave = [NSEvent enterExitEventWithType: NSEventTypeMouseExited location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];
      [row mouseEntered: enter];
      NSColor *hover = RowColour(root, row);
      BOOL hoverState = [row.node hasTrellisState: @"hover"];
      [row mouseExited: leave];
      Expect("hover sets a lighter layer than pressed, and leaving clears it",
             hoverState && Lum(hover) < Lum(plain) - 0.01 && Lum(hover) > Lum(pressed) + 0.02 && ![row.node hasTrellisState: @"hover"]);

      /* A real press on the title: the button's own tracking loop (a
         mouse-down with the mouse-up already queued), as a user's click
         runs it. GNUstep's NSControl calls -setHighlighted:, not
         -highlight:withFrame:inView: (adwaita, real X events). */
      {
        gPressed = [NSMutableArray array];
        Method sm = class_getInstanceMethod([TRBoxView class], @selector(tr_setInteractionState:active:));
        gSetState = method_setImplementation(sm, (IMP)RecordState);
        NSPoint tp = [sent convertPoint: NSMakePoint(NSMidX([sent bounds]), NSMidY([sent bounds])) toView: nil];
        int picks0 = owner.picks;
        [NSApp postEvent: Mouse(NSEventTypeLeftMouseUp, w, tp) atStart: NO];
        [sent mouseDown: Mouse(NSEventTypeLeftMouseDown, w, tp)];
        method_setImplementation(sm, gSetState);
        Expect("a real press on the title (its tracking loop) turns the row's pressed state on, then off",
               [gPressed containsObject: @YES] && [[gPressed lastObject] isEqual: @NO] && ![row.node hasTrellisState: @"pressed"]);
        if (![gPressed containsObject: @YES]) printf("     pressed changes: %s\n", [[gPressed description] UTF8String]);
        (void)picks0;   /* a synthetic mouse-up doesn't complete GNUstep's click; real clicks are Mail's and adwaita's runs */
      }

      /* The row background: the row's own press. */
      NSPoint edge = [row convertPoint: NSMakePoint(NSMaxX([row bounds]) - 4, NSMidY([row bounds])) toView: nil];
      int before = owner.picks;
      [row mouseDown: Mouse(NSEventTypeLeftMouseDown, w, edge)];
      BOOL downPressed = [row.node hasTrellisState: @"pressed"];
      [row mouseUp: Mouse(NSEventTypeLeftMouseUp, w, edge)];
      Expect("a press on the row background shows too, and the click picks the place",
             downPressed && ![row.node hasTrellisState: @"pressed"] && owner.picks == before + 1);

      /* The selected row keeps its colour under the layer. */
      NSColor *selPlain = RowColour(root, selRow);
      [RowOf(inbox) tr_setInteractionState: @"pressed" active: YES];
      NSColor *selPressed = RowColour(root, selRow);
      [RowOf(inbox) tr_setInteractionState: @"pressed" active: NO];
      Expect("a selected row pressed keeps its selection colour showing through (not the plain pressed colour)",
             fabs(Lum(selPressed) - Lum(pressed)) > 0.02 && Lum(selPressed) < Lum(selPlain));

      /* A pack's own kind. */
      NSError *pe = nil;
      TRRolePack *pk = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><kind element=\"nav-item\" name=\"pressed\">-tr-tint: #ff0000</kind></components>"
                                                       name: @"red press" error: &pe];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      TRBoxView *r2 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"nav2.trellis" error: &err]
                                       owner: owner options: nil error: &err];
      [w setContentView: r2];
      [r2 setFrame: NSMakeRect(0, 0, 240, 200)];
      [r2 layoutTrellis];
      NSButton *s2 = TitleButton(r2, @"Sent");
      [RowOf(s2) tr_setInteractionState: @"pressed" active: YES];
      NSColor *red = RowColour(r2, RowOf(s2));
      [RowOf(s2) tr_setInteractionState: @"pressed" active: NO];
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      Expect("a pack's own pressed kind is used (a red layer)", [red redComponent] > 0.8 && [red greenComponent] < 0.3);
      {
        /* The macOS pack: hover is tracked, and draws nothing. */
        [TRRolePack registerPack: [TRRolePack builtinPackNamed: @"macOS"] forTheme: [TRRolePack activeThemeName]];
        TRBoxView *r3 = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"nav3.trellis" error: &err]
                                         owner: owner options: nil error: &err];
        [w setContentView: r3];
        [r3 setFrame: NSMakeRect(0, 0, 240, 200)];
        [r3 layoutTrellis];
        TRBoxView *mr = RowOf(TitleButton(r3, @"Sent"));
        NSColor *mPlain = RowColour(r3, mr);
        [mr mouseEntered: enter];
        BOOL mHover = [mr.node hasTrellisState: @"hover"];
        NSColor *mOver = RowColour(r3, mr);
        [mr mouseExited: leave];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        Expect("the macOS pack tracks hover on a sidebar row and draws no layer (AppKit has none)",
               mHover && fabs(Lum(mOver) - Lum(mPlain)) < 0.01);
      }
      PinRolePack(nil);
      [w close];
    }
  printf("%s\n", gFail ? "NAVSTATES FAIL" : "NAVSTATES OK");
  return gFail ? 1 : 0;
}
