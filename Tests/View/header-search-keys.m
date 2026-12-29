/* Validation follow-up to header-search-overflow (Cromatica's run of
   7b684664): Escape from the focused editor, the panel's placement at the
   run's scale (run it with -GSScaleFactor 2 and 1.5 as well as 1), and
   the folded bar at 420 points. Headless, isolated: a theme header bar in
   a private Xvfb, no desktop input. Opens are action dispatch, as in
   header-search-overflow; the keys are events:
   - IN-PROCESS: an NSEvent keyDown (and keyUp) posted with
     -[NSApp sendEvent:], so it goes the event path (window -sendEvent:,
     the field editor's -keyDown:, key bindings);
   - XSENDEVENT: an X KeyPress/KeyRelease sent with XSendEvent to the
     panel's X window on the test's own Xvfb. X marks it send_event=True;
     it is NOT XTEST (no xdotool or libXtst here), so it shows the X
     backend's path, not a real keyboard's.
   Each key's delivery is confirmed first (hooks count Escape reaching
   the panel's -sendEvent: and the text view's -keyDown:, and log the
   command the key binding ran); a key that never reached the panel is
   reported UNDELIVERED, a setup failure, not a miss. After each Escape
   the key window, the panel's visibility and the bar window's first
   responder are logged; focus is not asserted.
   Cases:
   K1. the more-menu route: unmodified Escape (in-process) closes the panel;
   K2. Option+Escape (in-process) is left to the editor: delivered to it,
       the panel stays open;
   K3. Escape while the editor has marked text (composition): the panel
       stays open;
   K4. the more-menu route, unmodified Escape by XSendEvent: closes it;
   K5. the visible search-button route: in-process, then XSendEvent;
   P1/P2. placement after each open (menu, button), in screen units: the
       panel's top not above its anchor's bottom and within 12 points of
       it; the gap from the bar's bottom printed; inside the window
       across and the screen's visible frame; the field's wrap inside the
       panel's content bounds at the size it had in the bar;
   P3. the fallback (header-search="button", the toolbar hidden, so the
       search button isn't in a window; -showSearch: as a Ctrl+K item
       would): inside the window across, its top within 80 points under
       the window's top; reported NOT EXERCISED if the button stays in a
       window;
   O1/O2. a 420-point-wide window (title, then no title), the bar as wide
       as the frame view's bounds: the more control shown inside the
       bar, New card in the bar or the more menu, the title truncated,
       every shown item inside the bar; the window frame, content and
       bar widths printed (frame versus bounds).
   Prints HEADERSEARCHKEYS OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSDisplayServer.h>
#endif
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface NSView (HeaderBarTheme)
- (NSSize)naturalSize;
- (NSSize)minimumSizeKeepingPrimaries;
- (NSMenu *)trellisOverflowMenu;
- (NSArray<NSView *> *)items;
- (NSArray *)trellisAuxiliaryViews;
@end

/* ---- Hooks: where an Escape went ---- */
static int gPanelEsc, gEditorEsc, gCancel;
static NSString *gLastCmd;
static IMP gPanelSendEvent, gEditorKeyDown, gEditorCommand, gPanelCancel;
static BOOL IsEsc(NSEvent *e)
{
  return [e type] == NSKeyDown && [[e charactersIgnoringModifiers] isEqual: @"\e"];
}
static void HookPanelSendEvent(id s, SEL c, NSEvent *e)
{
  if (IsEsc(e)) gPanelEsc++;
  ((void (*)(id, SEL, NSEvent *))gPanelSendEvent)(s, c, e);
}
static void HookEditorKeyDown(id s, SEL c, NSEvent *e)
{
  if (IsEsc(e)) gEditorEsc++;
  ((void (*)(id, SEL, NSEvent *))gEditorKeyDown)(s, c, e);
}
static void HookEditorCommand(id s, SEL c, SEL cmd)
{
  gLastCmd = NSStringFromSelector(cmd);
  ((void (*)(id, SEL, SEL))gEditorCommand)(s, c, cmd);
}
static void HookPanelCancel(id s, SEL c, id sender)
{
  gCancel++;
  ((void (*)(id, SEL, id))gPanelCancel)(s, c, sender);
}
/* Overrides sel on cls only (adds it when inherited), keeping the old IMP. */
static BOOL Hook(Class cls, SEL sel, IMP imp, IMP *old)
{
  Method m = class_getInstanceMethod(cls, sel);
  if (cls == Nil || m == NULL) return NO;
  *old = method_getImplementation(m);
  if (!class_addMethod(cls, sel, imp, method_getTypeEncoding(m))) *old = method_setImplementation(m, imp);
  return YES;
}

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
static BOOL Shown(NSView *v, NSView *bar)
{
  if (v == nil || ![v isDescendantOf: bar]) return NO;
  for (NSView *a = v; a != nil && a != bar; a = [a superview]) if ([a isHidden]) return NO;
  return YES;
}
static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

static NSDictionary *gArgs;
static NSMutableArray *gWindows;
static NSString *gSearchMode = @"auto";
static void UsePack(NSString *kinds)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [gArgs mutableCopy] ?: [NSMutableDictionary dictionary];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  if (kinds == nil) { [ud setVolatileDomain: vol forName: NSArgumentDomain]; return; }
  vol[@"TrellisRolePack"] = @"searchkeys";
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\" header-search=\"%@\">%@</components>", (long)TRRolesVersion, gSearchMode, kinds] name: @"searchkeys" error: &pe];
  if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
}

static NSString *Doc(BOOL title)
{
  return [NSString stringWithFormat:
    @"<column><window-header title=\"Agents\">%@"
    @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
    @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
    @"<button id=\"needB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>"
    @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>"
    @"</window-header></column>",
    title ? @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">Hearing data pipeline for the quarterly review<item>Rename</item></button>" : @""];
}

static NSView *Bar(NSString *doc, CGFloat width)
{
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"searchkeys.trellis" error: NULL]
                                  owner: nil options: nil error: &e];
  if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(100, 100, width, 300) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  NSView *bar = w.headerView;
  if (bar) [[[w contentView] superview] addSubview: bar];
  [bar setAutoresizingMask: NSViewMinYMargin];
  [w makeKeyAndOrderFront: nil];
  Turn();
  [gWindows addObject: w];
  return bar;
}
static void SetBarWidth(NSView *bar, CGFloat W)
{
  [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, W, 40)];
}
/* The widest width with the field folded: menu=YES its button in the
   more menu, NO the search button shown. */
static CGFloat FoldWidth(NSView *bar, BOOL menu)
{
  NSView *field = FindIn(bar, @"goF"), *sbtn = FindIn(bar, @"tr-header-search-button");
  for (CGFloat W = [bar naturalSize].width; W >= [bar minimumSizeKeepingPrimaries].width; W -= 2)
    {
      SetBarWidth(bar, W);
      if (!Shown(field, bar) && Shown(sbtn, bar) == !menu) return W;
    }
  return 0;
}
static NSWindow *Panel(NSWindow *parent)
{
  for (NSWindow *w in [parent childWindows])
    if ([NSStringFromClass([w class]) isEqual: @"TRHeaderSearchPanel"]) return w;
  return nil;
}
static NSRect OnScreen(NSView *v)
{
  if (v == nil || [v window] == nil) return NSZeroRect;
  return [[v window] convertRectToScreen: [v convertRect: [v bounds] toView: nil]];
}
static CGFloat Scale(NSWindow *w)
{
  if ([w respondsToSelector: @selector(backingScaleFactor)]) return [w backingScaleFactor];
  return 1;
}

/* Opens Search (menu, or the shown search button) and returns the panel,
   its editor first responder; NO entries only when it didn't open. */
static NSWindow *Open(NSString *tag, NSView *bar, BOOL menu)
{
  if (menu)
    {
      NSMenu *m = [bar trellisOverflowMenu];
      NSInteger i = -1;
      for (NSInteger k = 0; k < [m numberOfItems]; k++) if ([[[m itemAtIndex: k] title] isEqual: @"Search"]) i = k;
      if (i < 0) { Expect([NSString stringWithFormat: @"%@: the more menu has Search", tag], NO); return nil; }
      [m performActionForItemAtIndex: i];
    }
  else
    [(NSButton *)FindIn(bar, @"tr-header-search-button") performClick: nil];
  Turn();
  NSWindow *p = Panel([bar window]);
  NSTextField *field = (NSTextField *)FindIn([p contentView], @"goF");
  id fr = [p firstResponder];
  BOOL ok = p != nil && [p isVisible] && field != nil && [fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)field;
  Expect([NSString stringWithFormat: @"%@: (dispatch) the panel opens holding the field, its editor first responder, the panel key %d", tag, [p isKeyWindow]], ok);
  return ok ? p : nil;
}

static void Focus(NSString *tag, NSWindow *p, NSView *bar)
{
  NSWindow *k = [NSApp keyWindow];
  id bfr = [[bar window] firstResponder];
  printf("     %s: after: key window %s%s, panel visible %d, bar window key %d, its first responder %s\n", [tag UTF8String],
         k ? [NSStringFromClass([k class]) UTF8String] : "nil", k == p ? " (the panel)" : (k == [bar window] ? " (the bar window)" : ""),
         [p isVisible], [[bar window] isKeyWindow], bfr ? [NSStringFromClass([bfr class]) UTF8String] : "nil");
}

static void Arm(void) { gPanelEsc = gEditorEsc = gCancel = 0; gLastCmd = nil; }
static void Report(NSString *tag)
{
  printf("     %s: Escape reached the panel's -sendEvent: %d, the editor's -keyDown: %d; binding ran %s; -cancelOperation: %d\n",
         [tag UTF8String], gPanelEsc, gEditorEsc, gLastCmd ? [gLastCmd UTF8String] : "(none)", gCancel);
}

/* An in-process key: keyDown and keyUp through -[NSApp sendEvent:]. */
static void PostKey(NSWindow *p, NSUInteger mods)
{
  for (int up = 0; up < 2; up++)
    {
      NSEvent *e = [NSEvent keyEventWithType: up ? NSKeyUp : NSKeyDown location: NSZeroPoint modifierFlags: mods
                                   timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [p windowNumber]
                                     context: nil characters: @"\e" charactersIgnoringModifiers: @"\e" isARepeat: NO keyCode: 9];
      [NSApp sendEvent: e];
    }
  Turn();
}

/* ---- XSendEvent (not XTEST) to the panel's X window ---- */
typedef struct {
  int type; unsigned long serial; int send_event; void *display;
  unsigned long window, root, subwindow, time;
  int x, y, x_root, y_root; unsigned int state, keycode; int same_screen;
} TKeyEvent;
typedef union { TKeyEvent key; long pad[24]; } TEvent;
static BOOL XKey(NSString *tag, NSWindow *p)
{
  static void *(*xopen)(const char *); static int (*send)(void *, unsigned long, int, long, TEvent *);
  static int (*flush)(void *); static unsigned char (*code)(void *, unsigned long); static unsigned long (*rootw)(void *);
  static void *dpy;
  if (dpy == NULL)
    {
      void *x = dlopen("libX11.so.6", RTLD_NOW);
      if (x)
        {
          xopen = (void *(*)(const char *))dlsym(x, "XOpenDisplay");
          send = (int (*)(void *, unsigned long, int, long, TEvent *))dlsym(x, "XSendEvent");
          flush = (int (*)(void *))dlsym(x, "XFlush");
          code = (unsigned char (*)(void *, unsigned long))dlsym(x, "XKeysymToKeycode");
          rootw = (unsigned long (*)(void *))dlsym(x, "XDefaultRootWindow");
        }
      if (xopen && send && flush && code && rootw) dpy = xopen(NULL);
    }
  unsigned long xw = 0;
#ifdef GNUSTEP
  xw = (unsigned long)[GSCurrentServer() windowDevice: (int)[p windowNumber]];
#endif
  printf("     %s: XSendEvent (send_event=True, not XTEST): display %p, panel X window 0x%lx\n", [tag UTF8String], dpy, xw);
  if (dpy == NULL || xw == 0) { printf("     %s: UNDELIVERED (no X connection or window)\n", [tag UTF8String]); return NO; }
  for (int up = 0; up < 2; up++)
    {
      TEvent ev;
      memset(&ev, 0, sizeof ev);
      ev.key.type = up ? 3 : 2;   /* KeyRelease : KeyPress */
      ev.key.display = dpy;
      ev.key.window = xw;
      ev.key.root = rootw(dpy);
      ev.key.x = ev.key.y = ev.key.x_root = ev.key.y_root = 1;
      ev.key.keycode = code(dpy, 0xff1b);   /* XK_Escape */
      ev.key.same_screen = 1;
      send(dpy, xw, 1, up ? (1L << 1) : (1L << 0), &ev);
    }
  flush(dpy);
  for (int i = 0; i < 6; i++) Turn();
  return YES;
}

/* Classifies an Escape that should close the panel. */
static void ExpectClosed(NSString *tag, NSWindow *p, NSView *bar)
{
  Report(tag);
  Focus(tag, p, bar);
  if (gPanelEsc == 0)
    {
      printf("     %s: UNDELIVERED: Escape never reached the panel (a setup failure, not a miss)\n", [tag UTF8String]);
      Expect([NSString stringWithFormat: @"%@: the Escape was delivered to the panel", tag], NO);
      return;
    }
  Expect([NSString stringWithFormat: @"%@: delivered; Escape closes the panel", tag], ![p isVisible]);
}

static void Placement(NSString *tag, NSWindow *p, NSView *bar, NSView *anchor, NSSize wrapInBar)
{
  CGFloat s = Scale([bar window]);
  NSRect pf = [p frame], wf = [[bar window] frame], br = OnScreen(bar), ar = OnScreen(anchor);
  NSRect vis = [[[bar window] screen] ?: [NSScreen mainScreen] visibleFrame];
  NSView *wrap = [FindIn([p contentView], @"goF") superview];
  NSRect wr = [wrap convertRect: [wrap bounds] toView: [p contentView]], cb = [[p contentView] bounds];
  CGFloat ga = NSMinY(ar) - NSMaxY(pf), gb = NSMinY(br) - NSMaxY(pf);
  printf("     %s: scale %.2f; panel %s, window %s, bar %s, anchor %s\n", [tag UTF8String], s, [NSStringFromRect(pf) UTF8String],
         [NSStringFromRect(wf) UTF8String], [NSStringFromRect(br) UTF8String], [NSStringFromRect(ar) UTF8String]);
  printf("     %s: gap under the anchor %.1f (%.1f pt), under the bar's bottom %.1f (%.1f pt); content bounds %s, wrap %s (in the bar %s)\n",
         [tag UTF8String], ga, ga / s, gb, gb / s, [NSStringFromRect(cb) UTF8String], [NSStringFromRect(wr) UTF8String],
         [NSStringFromSize(wrapInBar) UTF8String]);
  Expect([NSString stringWithFormat: @"%@: the panel's top not above its anchor's bottom", tag], anchor != nil && ga >= -0.5);
  Expect([NSString stringWithFormat: @"%@: ...and within 12 points under it", tag], anchor != nil && ga <= 12 * s + 0.5);
  Expect([NSString stringWithFormat: @"%@: inside the window across", tag], NSMinX(pf) >= NSMinX(wf) - 0.5 && NSMaxX(pf) <= NSMaxX(wf) + 0.5);
  Expect([NSString stringWithFormat: @"%@: inside the screen's visible frame", tag], NSContainsRect(NSInsetRect(vis, -0.5, -0.5), pf));
  Expect([NSString stringWithFormat: @"%@: the field's wrap inside the content bounds, at its size in the bar", tag],
         wrap != nil && NSContainsRect(NSInsetRect(cb, -0.5, -0.5), wr)
         && fabs(NSWidth(wr) - wrapInBar.width) < 0.5 && fabs(NSHeight(wr) - wrapInBar.height) < 0.5);
}

static void Close(NSWindow *p) { if ([p isVisible]) { [(id)p cancelOperation: nil]; Turn(); } }

static void Overflow(NSString *tag, BOOL title)
{
  NSView *bar = Bar(Doc(title), 420);
  NSWindow *w = [bar window];
  CGFloat W = NSWidth([[bar superview] bounds]);
  SetBarWidth(bar, W);
  Turn();
  NSView *more = FindIn(bar, @"tr-header-overflow"), *plus = FindIn(bar, @"newB"), *tm = FindIn(bar, @"titleM");
  NSMenu *m = [bar trellisOverflowMenu];
  BOOL plusInMenu = NO;
  for (NSInteger k = 0; k < [m numberOfItems]; k++) if ([[[m itemAtIndex: k] title] isEqual: @"New card"]) plusInMenu = YES;
  printf("     %s: scale %.2f; window frame width %.1f, content bounds width %.1f, frame view bounds width %.1f, bar frame width %.1f, bounds width %.1f; natural %.1f, keeping primaries %.1f\n",
         [tag UTF8String], Scale(w), NSWidth([w frame]), NSWidth([[w contentView] bounds]), W, NSWidth([bar frame]), NSWidth([bar bounds]),
         [bar naturalSize].width, [bar minimumSizeKeepingPrimaries].width);
  BOOL inside = YES;
  for (NSView *item in [bar items])
    if (Shown(item, bar))
      {
        NSRect r = [item convertRect: [item bounds] toView: bar];
        printf("     %s: shown %s %s\n", [tag UTF8String], [[item identifier] ?: NSStringFromClass([item class]) UTF8String], [NSStringFromRect(r) UTF8String]);
        if (NSMinX(r) < -0.5 || NSMaxX(r) > NSWidth([bar bounds]) + 0.5) inside = NO;
      }
  Expect([NSString stringWithFormat: @"%@: the more control shown inside the bar", tag],
         Shown(more, bar) && NSContainsRect(NSInsetRect([bar bounds], -0.5, -0.5), [more convertRect: [more bounds] toView: bar]));
  Expect([NSString stringWithFormat: @"%@: New card in the bar or the more menu", tag], Shown(plus, bar) || plusInMenu);
  Expect([NSString stringWithFormat: @"%@: every shown item inside the bar", tag], inside);
  if (title)
    {
      CGFloat nat = [[(NSControl *)tm cell] cellSize].width;
      printf("     %s: title %.1f wide, natural %.1f\n", [tag UTF8String], NSWidth([tm frame]), nat);
      Expect([NSString stringWithFormat: @"%@: the title shown and truncated", tag], Shown(tm, bar) && NSWidth([tm frame]) < nat - 0.5);
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];
      gWindows = [NSMutableArray array];
      Class pc = NSClassFromString(@"TRHeaderSearchPanel");
      BOOL hooked = Hook(pc, @selector(sendEvent:), (IMP)HookPanelSendEvent, &gPanelSendEvent)
                    && Hook([NSTextView class], @selector(keyDown:), (IMP)HookEditorKeyDown, &gEditorKeyDown)
                    && Hook([NSTextView class], @selector(doCommandBySelector:), (IMP)HookEditorCommand, &gEditorCommand)
                    && Hook(pc, @selector(cancelOperation:), (IMP)HookPanelCancel, &gPanelCancel);
      Expect(@"the delivery hooks are in place", hooked);
      UsePack(@"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");

      /* K1-K4, P1: the more-menu route. */
      {
        NSView *bar = Bar(Doc(YES), 1000);
        SetBarWidth(bar, [bar naturalSize].width);
        Turn();
        NSSize wrapInBar = [[FindIn(bar, @"goF") superview] frame].size;
        CGFloat W = FoldWidth(bar, YES);
        printf("     menu route: natural %.0f, folded into the menu from %.0f\n", [bar naturalSize].width, W);
        Expect(@"menu route: a width with the search button in the menu", W > 0);
        NSWindow *p = W > 0 ? Open(@"K1", bar, YES) : nil;
        if (p)
          {
            Placement(@"P1", p, bar, FindIn(bar, @"tr-header-overflow"), wrapInBar);
            Arm(); PostKey(p, 0);
            ExpectClosed(@"K1 (in-process Escape)", p, bar);
            Close(p);
          }
        p = W > 0 ? Open(@"K2", bar, YES) : nil;
        if (p)
          {
            Arm(); PostKey(p, NSAlternateKeyMask);
            Report(@"K2 (in-process Option+Escape)");
            Focus(@"K2", p, bar);
            Expect(@"K2: Option+Escape delivered to the editor, the panel still open", gPanelEsc > 0 && gEditorEsc > 0 && [p isVisible]);
            Close(p);
          }
        p = W > 0 ? Open(@"K3", bar, YES) : nil;
        if (p)
          {
            NSTextView *tv = (NSTextView *)[p firstResponder];
            [tv setMarkedText: @"k" selectedRange: NSMakeRange([[tv string] length], 0)];
            BOOL marked = [tv hasMarkedText];
            Arm(); PostKey(p, 0);
            Report(@"K3 (in-process Escape, composing)");
            Focus(@"K3", p, bar);
            printf("     K3: marked text before the key %d, after %d\n", marked, [tv hasMarkedText]);
            Expect(@"K3: the editor had marked text", marked);
            Expect(@"K3: Escape while composing delivered, the panel still open", gPanelEsc > 0 && [p isVisible]);
            if ([tv hasMarkedText]) [tv unmarkText];
            Close(p);
          }
        p = W > 0 ? Open(@"K4", bar, YES) : nil;
        if (p)
          {
            Arm();
            if (XKey(@"K4", p)) ExpectClosed(@"K4 (XSendEvent Escape)", p, bar);
            else Expect(@"K4: the XSendEvent Escape was delivered to the panel", NO);
            Close(p);
          }
      }

      /* K5, P2: the visible search-button route. */
      {
        NSView *bar = Bar(Doc(YES), 1000);
        SetBarWidth(bar, [bar naturalSize].width);
        Turn();
        NSSize wrapInBar = [[FindIn(bar, @"goF") superview] frame].size;
        CGFloat W = FoldWidth(bar, NO);
        printf("     button route: the search button shown from %.0f\n", W);
        Expect(@"button route: a width with the search button shown", W > 0);
        NSWindow *p = W > 0 ? Open(@"K5", bar, NO) : nil;
        if (p)
          {
            Placement(@"P2", p, bar, FindIn(bar, @"tr-header-search-button"), wrapInBar);
            Arm(); PostKey(p, 0);
            ExpectClosed(@"K5 (in-process Escape)", p, bar);
            Close(p);
          }
        p = W > 0 ? Open(@"K5 X", bar, NO) : nil;
        if (p)
          {
            Arm();
            if (XKey(@"K5 X", p)) ExpectClosed(@"K5 X (XSendEvent Escape)", p, bar);
            else Expect(@"K5 X: the XSendEvent Escape was delivered to the panel", NO);
            Close(p);
          }
      }

      /* P3: the fallback, no anchor. */
      {
        gSearchMode = @"button";
        UsePack(@"");
        NSError *e = nil;
        NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(YES) name: @"searchkeys.trellis" error: NULL]
                                        owner: nil options: nil error: &e];
        NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1000, 300) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
        [w setReleasedWhenClosed: NO];
        [w setContentView: root];
        [w makeKeyAndOrderFront: nil];
        Turn();
        [gWindows addObject: w];
        TRWindowHeader *header = nil;
        NSMutableArray *todo = [NSMutableArray arrayWithObject: root];
        while ([todo count] && header == nil)
          {
            NSView *v = [todo lastObject];
            [todo removeLastObject];
            if ([v isKindOfClass: [TRWindowHeader class]]) header = (TRWindowHeader *)v;
            [todo addObjectsFromArray: [v subviews]];
          }
        NSView *sb = nil;
        for (NSView *item in [header trellisAuxiliaryViews])
          {
            NSView *f = [[item identifier] isEqual: @"tr-header-search-button"] ? item : FindIn(item, @"tr-header-search-button");
            if (f) sb = f;
          }
        [[w toolbar] setVisible: NO];
        Turn();
        BOOL exercised = header != nil && (sb == nil || [sb window] == nil || [sb isHiddenOrHasHiddenAncestor]);
        printf("     P3: toolbar %p hidden, search button %p in a window %d\n", (__bridge void *)[w toolbar], (__bridge void *)sb, [sb window] != nil);
        if (!exercised)
          printf("     P3: NOT EXERCISED (the search button stays in a window)\n");
        else
          {
            [header showSearch: nil];
            Turn();
            NSWindow *p = Panel(w);
            CGFloat s = Scale(w);
            NSRect pf = [p frame], wf = [w frame];
            printf("     P3: scale %.2f; panel %s, window %s; under the window's top by %.1f (%.1f pt), left of its right by %.1f\n", s,
                   [NSStringFromRect(pf) UTF8String], [NSStringFromRect(wf) UTF8String], NSMaxY(wf) - NSMaxY(pf), (NSMaxY(wf) - NSMaxY(pf)) / s,
                   NSMaxX(wf) - NSMaxX(pf));
            Expect(@"P3: (dispatch) -showSearch: opens the panel", p != nil && [p isVisible]);
            Expect(@"P3: inside the window across", p != nil && NSMinX(pf) >= NSMinX(wf) - 0.5 && NSMaxX(pf) <= NSMaxX(wf) + 0.5);
            Expect(@"P3: its top under the window's top, within 80 points", p != nil && NSMaxY(pf) <= NSMaxY(wf) + 0.5 && NSMaxY(wf) - NSMaxY(pf) <= 80 * s + 0.5);
            Close(p);
          }
        gSearchMode = @"auto";
        UsePack(@"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");
      }

      /* O1, O2: 420 points wide. */
      Overflow(@"O1 (title, 420)", YES);
      Overflow(@"O2 (no title, 420)", NO);

      for (NSWindow *w in gWindows) [w close];
      UsePack(nil);
    }
  printf(gFail ? "HEADERSEARCHKEYS FAIL\n" : "HEADERSEARCHKEYS OK\n");
  return gFail ? 1 : 0;
}
