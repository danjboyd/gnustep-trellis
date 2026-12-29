/* Validation follow-up to header-search-overflow (Cromatica's run of
   7b684664): the panel's placement at the run's scale (run it with
   -GSScaleFactor 2 and 1.5 as well as 1), the folded bar at 420 and 300
   points, and Escape from the focused editor. Headless, isolated: a
   theme header bar in a private Xvfb, no desktop input. Opens are action
   dispatch, as in header-search-overflow. Three sections, each in its
   own fixtures, so one can't mask another:
   GEOMETRY (no keys):
   P1/P2. placement after a menu open and a button open, in screen units:
       the panel's top not above its anchor's bottom and within 12
       points under the lower of its and the bar's bottoms; inside the window across and the screen's visible
       frame; the field's wrap inside the panel's content bounds at its
       size in the bar. A panel top above the bar's bottom is reported
       as OVERLAP (counted, printed in points), even when the anchor
       checks pass, and fails: the candidate must not overlap.
   P3. the fallback (header-search="button", the toolbar hidden, so the
       search button isn't in a window; -showSearch: as a Ctrl+K item
       would): inside the window across, its top within 80 points under
       the window's top; NOT EXERCISED (unsupported) if the button
       stays in a window.
   O1/O2. a 420-point window (title, then no title), the bar as wide as
       the frame view's bounds: the more control shown, New card in the
       bar or the more menu, every shown item inside the bar and no two
       overlapping; the window frame, content and bar widths printed.
   O3. a 300-point window with the title, checked to need truncation
       (the title's natural width plus the more control's exceeds the
       bar): the same checks, and the title truncated.
   X KEYS (optional, only with -TrellisXSendEventProbe YES; before any
   in-process key; a fresh window each):
   X1 (menu route), X2 (button route): Escape sent with XSendEvent to the
       panel's X window on the test's own Xvfb. X marks it
       send_event=True; it is NOT XTEST (no xdotool or libXtst here).
       One that never reaches the panel is XUNDELIVERED, counted apart
       from the in-process results (never a pass): a real keyboard's
       path still needs XTEST, at Cromatica.
   IN-PROCESS KEYS (an NSEvent keyDown/keyUp through -[NSApp sendEvent:]):
   K1 (menu), K5 (button): Escape closes the panel;
   K2. Option+Escape is left to the editor, the panel stays open;
   K3. Escape while the editor composes (setMarkedText: "k" with the
       selection {0, 1} inside it; a one-character marked "k" verified
       before, logged after): the panel stays open.
   For every key: the key window and the X input focus are logged on
   open, after settling, and just before and after the key; hooks count
   Escape reaching the panel's -sendEvent: and the editor's -keyDown:
   and log the command the key binding ran. Outcomes: no key window
   before the key = UNSUPPORTED (counted, never a pass); a key that
   didn't reach the panel = FAIL (undelivered); reached but the panel
   still open = FAIL (delivered, unhandled). Focus is logged, not
   asserted. Prints HEADERSEARCHKEYS OK, or INCOMPLETE (rc 2) when
   something was unsupported and nothing failed. */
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
/* Screen units per point. GNUstep: -userSpaceScaleFactor (frames are
   device pixels at a scale factor; -backingScaleFactor reads 1 there),
   checked against the run's -GSScaleFactor and against the measured
   frame width over the content's bounds width (no window manager, so no
   decorations). Cocoa: screen coordinates are points, so 1; its backing
   pixels (-backingScaleFactor) are printed, not used. A disagreement is
   a setup failure. */
static CGFloat Scale(NSWindow *w)
{
  CGFloat cw = NSWidth([[w contentView] bounds]), measured = cw > 0 ? NSWidth([w frame]) / cw : 0;
#ifdef GNUSTEP
  CGFloat usf = [w userSpaceScaleFactor];
  id req = gArgs[@"GSScaleFactor"];
  CGFloat requested = req ? [req doubleValue] : 1;
  BOOL agree = fabs(usf - measured) <= 0.01 && fabs(usf - requested) <= 0.01;
  printf("     scale: userSpaceScaleFactor %.3f, measured %.3f (frame %.1f / content %.1f), requested %.3f%s\n", usf, measured,
         NSWidth([w frame]), cw, requested, agree ? "" : " -- DISAGREE");
  if (!agree) Expect(@"SETUP: the scale factor, requested, reported and measured, agrees", NO);
  return usf > 0 ? usf : 1;
#else
  printf("     scale: Cocoa points (measured frame/content %.3f, backing pixels per point %.2f)\n", measured,
         [w respondsToSelector: @selector(backingScaleFactor)] ? [w backingScaleFactor] : 1.0);
  return 1;
#endif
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


static int gUnsup = 0, gOverlap = 0, gXUndel = 0;
static void Unsupported(NSString *what)
{
  printf("UNSUP %s\n", [what UTF8String]);
  fflush(stdout);
  gUnsup++;
}

/* ---- X: a separate connection to the test's own Xvfb (dlopen'd) ---- */
typedef struct {
  int type; unsigned long serial; int send_event; void *display;
  unsigned long window, root, subwindow, time;
  int x, y, x_root, y_root; unsigned int state, keycode; int same_screen;
} TKeyEvent;
typedef union { TKeyEvent key; long pad[24]; } TEvent;
static void *gDpy;
static int (*xSend)(void *, unsigned long, int, long, TEvent *);
static int (*xFlush)(void *);
static unsigned char (*xCode)(void *, unsigned long);
static unsigned long (*xRoot)(void *);
static int (*xFocus)(void *, unsigned long *, int *);
static BOOL XInit(void)
{
  if (gDpy) return YES;
  void *x = dlopen("libX11.so.6", RTLD_NOW);
  if (x == NULL) return NO;
  void *(*xopen)(const char *) = (void *(*)(const char *))dlsym(x, "XOpenDisplay");
  xSend = (int (*)(void *, unsigned long, int, long, TEvent *))dlsym(x, "XSendEvent");
  xFlush = (int (*)(void *))dlsym(x, "XFlush");
  xCode = (unsigned char (*)(void *, unsigned long))dlsym(x, "XKeysymToKeycode");
  xRoot = (unsigned long (*)(void *))dlsym(x, "XDefaultRootWindow");
  xFocus = (int (*)(void *, unsigned long *, int *))dlsym(x, "XGetInputFocus");
  if (xopen && xSend && xFlush && xCode && xRoot && xFocus) gDpy = xopen(NULL);
  return gDpy != NULL;
}
static unsigned long XWin(NSWindow *w)
{
#ifdef GNUSTEP
  if (w != nil) return (unsigned long)[GSCurrentServer() windowDevice: (int)[w windowNumber]];
#endif
  return 0;
}

/* The key window and the X input focus, named against the panel and
   the bar window. */
static void Focus(NSString *tag, NSString *when, NSWindow *p, NSView *bar)
{
  NSWindow *k = [NSApp keyWindow];
  unsigned long xf = 0;
  int rv = 0;
  if (XInit()) xFocus(gDpy, &xf, &rv);
  unsigned long xp = XWin(p), xb = XWin([bar window]);
  printf("     %s %s: key window %s%s; X focus 0x%lx%s; panel visible %d (X 0x%lx), bar window X 0x%lx\n", [tag UTF8String], [when UTF8String],
         k ? [NSStringFromClass([k class]) UTF8String] : "nil", k == nil ? "" : (k == p ? " (the panel)" : (k == [bar window] ? " (the bar window)" : " (another)")),
         xf, xf == 0 ? " (none)" : (xf == 1 ? " (PointerRoot)" : (xf == xp ? " (the panel)" : (xf == xb ? " (the bar window)" : " (another)"))),
         [p isVisible], xp, xb);
}

static void Arm(void) { gPanelEsc = gEditorEsc = gCancel = 0; gLastCmd = nil; }
static void Report(NSString *tag)
{
  printf("     %s: Escape reached the panel's -sendEvent: %d, the editor's -keyDown: %d; binding ran %s; -cancelOperation: %d\n",
         [tag UTF8String], gPanelEsc, gEditorEsc, gLastCmd ? [gLastCmd UTF8String] : "(none)", gCancel);
}

/* Settles after an open, logging focus on open and after. */
static void Settle(NSString *tag, NSWindow *p, NSView *bar)
{
  Focus(tag, @"on open", p, bar);
  for (int i = 0; i < 6; i++) Turn();
  Focus(tag, @"settled", p, bar);
}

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
static BOOL XKey(NSString *tag, NSWindow *p)
{
  unsigned long xw = XWin(p);
  printf("     %s: XSendEvent (send_event=True, not XTEST): display %p, panel X window 0x%lx\n", [tag UTF8String], gDpy, xw);
  if (!XInit() || xw == 0) return NO;
  for (int up = 0; up < 2; up++)
    {
      TEvent ev;
      memset(&ev, 0, sizeof ev);
      ev.key.type = up ? 3 : 2;   /* KeyRelease : KeyPress */
      ev.key.display = gDpy;
      ev.key.window = xw;
      ev.key.root = xRoot(gDpy);
      ev.key.x = ev.key.y = ev.key.x_root = ev.key.y_root = 1;
      ev.key.keycode = xCode(gDpy, 0xff1b);   /* XK_Escape */
      ev.key.same_screen = 1;
      xSend(gDpy, xw, 1, up ? (1L << 1) : (1L << 0), &ev);
    }
  xFlush(gDpy);
  for (int i = 0; i < 6; i++) Turn();
  return YES;
}

/* One Escape that should close the panel: x=YES by XSendEvent. */
static void EscapeCloses(NSString *tag, NSWindow *p, NSView *bar, BOOL x)
{
  Focus(tag, @"before the key", p, bar);
  if ([NSApp keyWindow] == nil)
    {
      Unsupported([NSString stringWithFormat: @"%@: no key window before the key (the X backend drops keys then); not sent", tag]);
      return;
    }
  Arm();
  BOOL sent = x ? XKey(tag, p) : (PostKey(p, 0), YES);
  Focus(tag, @"after the key", p, bar);
  Report(tag);
  if (!sent) { Unsupported([NSString stringWithFormat: @"%@: no X connection or panel X window", tag]); return; }
  if (gPanelEsc == 0 && x)
    {
      /* Recorded apart from the in-process result: this X backend doesn't
         turn a send_event key into an NSEvent; a real keyboard's path
         still needs XTEST (Cromatica's xdotool run). Never a pass. */
      printf("XUNDELIVERED %s: the XSendEvent Escape never reached the panel (XTEST still required)\n", [tag UTF8String]);
      gXUndel++;
    }
  else if (gPanelEsc == 0)
    Expect([NSString stringWithFormat: @"%@: UNDELIVERED: the Escape never reached the panel", tag], NO);
  else
    Expect([NSString stringWithFormat: @"%@: delivered; %@", tag, [p isVisible] ? @"UNHANDLED: the panel is still open" : @"the panel closed"],
           ![p isVisible]);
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
  if (gb < -0.5)
    {
      printf("OVERLAP %s: the panel's top is %.1f pt above the bar's bottom\n", [tag UTF8String], -gb / s);
      gOverlap++;
    }
  Expect([NSString stringWithFormat: @"%@: the panel doesn't overlap the bar (its top not above the bar's bottom)", tag], gb >= -0.5);
  Expect([NSString stringWithFormat: @"%@: the panel's top not above its anchor's bottom", tag], anchor != nil && ga >= -0.5);
  Expect([NSString stringWithFormat: @"%@: ...and within 12 points under the lower of its and the bar's bottoms", tag],
         anchor != nil && MIN(ga, gb) <= 12 * s + 0.5);
  Expect([NSString stringWithFormat: @"%@: inside the window across", tag], NSMinX(pf) >= NSMinX(wf) - 0.5 && NSMaxX(pf) <= NSMaxX(wf) + 0.5);
  Expect([NSString stringWithFormat: @"%@: inside the screen's visible frame", tag], NSContainsRect(NSInsetRect(vis, -0.5, -0.5), pf));
  Expect([NSString stringWithFormat: @"%@: the field's wrap inside the content bounds, at its size in the bar", tag],
         wrap != nil && NSContainsRect(NSInsetRect(cb, -0.5, -0.5), wr)
         && fabs(NSWidth(wr) - wrapInBar.width) < 0.5 && fabs(NSHeight(wr) - wrapInBar.height) < 0.5);
}

static void Close(NSWindow *p) { if ([p isVisible]) { [(id)p cancelOperation: nil]; Turn(); } }

/* A bar folded to the menu (menu=YES) or the search button, measured
   wide first: returns the bar, wrapInBar set; nil if no such width. */
static NSView *Folded(NSString *tag, BOOL menu, NSSize *wrapInBar)
{
  NSView *bar = Bar(Doc(YES), 1000);
  SetBarWidth(bar, [bar naturalSize].width);
  Turn();
  *wrapInBar = [[FindIn(bar, @"goF") superview] frame].size;
  CGFloat W = FoldWidth(bar, menu);
  printf("     %s: natural %.0f, folded (%s) from %.0f\n", [tag UTF8String], [bar naturalSize].width, menu ? "into the menu" : "to the button", W);
  Expect([NSString stringWithFormat: @"%@: a width with the search %@", tag, menu ? @"button in the menu" : @"button shown"], W > 0);
  return W > 0 ? bar : nil;
}

static void Overflow(NSString *tag, BOOL title, CGFloat width, BOOL truncation)
{
  NSView *bar = Bar(Doc(title), width);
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
  NSMutableArray *rects = [NSMutableArray array];
  BOOL inside = YES, apart = YES;
  for (NSView *item in [bar items])
    if (Shown(item, bar))
      {
        NSRect r = [item convertRect: [item bounds] toView: bar];
        printf("     %s: shown %s %s\n", [tag UTF8String], [[item identifier] ?: NSStringFromClass([item class]) UTF8String], [NSStringFromRect(r) UTF8String]);
        if (NSMinX(r) < -0.5 || NSMaxX(r) > NSWidth([bar bounds]) + 0.5 || NSMinY(r) < -0.5 || NSMaxY(r) > NSHeight([bar bounds]) + 0.5) inside = NO;
        for (NSValue *v in rects) if (NSIntersectsRect(NSInsetRect(r, 0.5, 0.5), NSInsetRect([v rectValue], 0.5, 0.5))) apart = NO;
        [rects addObject: [NSValue valueWithRect: r]];
      }
  NSRect mr = more ? [more convertRect: [more bounds] toView: bar] : NSZeroRect;
  printf("     %s: more control %s, New card %s\n", [tag UTF8String], [NSStringFromRect(mr) UTF8String],
         Shown(plus, bar) ? "in the bar" : (plusInMenu ? "in the more menu" : "missing"));
  Expect([NSString stringWithFormat: @"%@: the more control shown inside the bar", tag],
         Shown(more, bar) && NSContainsRect(NSInsetRect([bar bounds], -0.5, -0.5), mr));
  Expect([NSString stringWithFormat: @"%@: New card in the bar or the more menu", tag], Shown(plus, bar) || plusInMenu);
  Expect([NSString stringWithFormat: @"%@: every shown item inside the bar", tag], inside);
  Expect([NSString stringWithFormat: @"%@: no two shown items overlap", tag], apart);
  if (truncation)
    {
      CGFloat nat = [[(NSControl *)tm cell] cellSize].width;
      BOOL needs = nat + NSWidth(mr) > NSWidth([bar bounds]);
      printf("     %s: title %.1f wide, natural %.1f; natural + more control %.1f against the bar's %.1f\n", [tag UTF8String],
             NSWidth([tm frame]), nat, nat + NSWidth(mr), NSWidth([bar bounds]));
      if (!needs) Unsupported([NSString stringWithFormat: @"%@: NOT EXERCISED: the title fits without truncation", tag]);
      else Expect([NSString stringWithFormat: @"%@: the title shown and truncated", tag], Shown(tm, bar) && NSWidth([tm frame]) < nat - 0.5);
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* Once, before any window: libs-gui registers the observers that
         keep -[NSApp keyWindow] (which the X backend needs to deliver a
         key) in -finishLaunching, as a running app has. */
      [NSApp finishLaunching];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];
      gWindows = [NSMutableArray array];
      Class pc = NSClassFromString(@"TRHeaderSearchPanel");
      BOOL hooked = Hook(pc, @selector(sendEvent:), (IMP)HookPanelSendEvent, &gPanelSendEvent)
                    && Hook([NSTextView class], @selector(keyDown:), (IMP)HookEditorKeyDown, &gEditorKeyDown)
                    && Hook([NSTextView class], @selector(doCommandBySelector:), (IMP)HookEditorCommand, &gEditorCommand)
                    && Hook(pc, @selector(cancelOperation:), (IMP)HookPanelCancel, &gPanelCancel);
      Expect(@"the delivery hooks are in place", hooked);
      printf("     X connection for focus and XSendEvent: %s\n", XInit() ? "yes" : "no");
      UsePack(@"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>");
      NSSize wrapInBar;
      NSView *bar;
      NSWindow *p;

      printf("---- GEOMETRY\n");
      if ((bar = Folded(@"P1", YES, &wrapInBar)) && (p = Open(@"P1", bar, YES)))
        {
          Placement(@"P1", p, bar, FindIn(bar, @"tr-header-overflow"), wrapInBar);
          Close(p);
        }
      if ((bar = Folded(@"P2", NO, &wrapInBar)) && (p = Open(@"P2", bar, NO)))
        {
          Placement(@"P2", p, bar, FindIn(bar, @"tr-header-search-button"), wrapInBar);
          Close(p);
        }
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
        printf("     P3: toolbar %p hidden, search button %p in a window %d\n", (__bridge void *)[w toolbar], (__bridge void *)sb, [sb window] != nil);
        if (header == nil || (sb != nil && [sb window] != nil && ![sb isHiddenOrHasHiddenAncestor]))
          Unsupported(@"P3: NOT EXERCISED: the search button stays in a window");
        else
          {
            [header showSearch: nil];
            Turn();
            p = Panel(w);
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
      Overflow(@"O1 (title, 420)", YES, 420, NO);
      Overflow(@"O2 (no title, 420)", NO, 420, NO);
      Overflow(@"O3 (title, 300)", YES, 300, YES);

      if (![gArgs[@"TrellisXSendEventProbe"] boolValue])
        printf("---- X KEYS: not run (an optional diagnostic: -TrellisXSendEventProbe YES; a real keyboard's path needs XTEST, at Cromatica)\n");
      else
        {
      printf("---- X KEYS\n");
      if ((bar = Folded(@"X1", YES, &wrapInBar)) && (p = Open(@"X1", bar, YES)))
        {
          Settle(@"X1", p, bar);
          EscapeCloses(@"X1 (XSendEvent Escape, menu route)", p, bar, YES);
          Close(p);
        }
      if ((bar = Folded(@"X2", NO, &wrapInBar)) && (p = Open(@"X2", bar, NO)))
        {
          Settle(@"X2", p, bar);
          EscapeCloses(@"X2 (XSendEvent Escape, button route)", p, bar, YES);
          Close(p);
        }
        }

      printf("---- IN-PROCESS KEYS\n");
      if ((bar = Folded(@"K1", YES, &wrapInBar)) && (p = Open(@"K1", bar, YES)))
        {
          Settle(@"K1", p, bar);
          EscapeCloses(@"K1 (in-process Escape, menu route)", p, bar, NO);
          Close(p);
        }
      if ((bar = Folded(@"K5", NO, &wrapInBar)) && (p = Open(@"K5", bar, NO)))
        {
          Settle(@"K5", p, bar);
          EscapeCloses(@"K5 (in-process Escape, button route)", p, bar, NO);
          Close(p);
        }
      if ((bar = Folded(@"K2", YES, &wrapInBar)) && (p = Open(@"K2", bar, YES)))
        {
          Settle(@"K2", p, bar);
          Focus(@"K2", @"before the key", p, bar);
          if ([NSApp keyWindow] == nil) Unsupported(@"K2: no key window before the key; not sent");
          else
            {
              Arm(); PostKey(p, NSAlternateKeyMask);
              Focus(@"K2", @"after the key", p, bar);
              Report(@"K2 (in-process Option+Escape)");
              Expect(@"K2: Option+Escape delivered to the editor, the panel still open", gPanelEsc > 0 && gEditorEsc > 0 && [p isVisible]);
            }
          Close(p);
        }
      if ((bar = Folded(@"K3", YES, &wrapInBar)) && (p = Open(@"K3", bar, YES)))
        {
          Settle(@"K3", p, bar);
          NSTextView *tv = (NSTextView *)[p firstResponder];
          /* setMarkedText:selectedRange: takes the selection relative to
             the marked string; {0, 1} fits the one-character "k" (the
             whole of it). libs-gui 0.32 instead uses the range as a
             document range (it replaces it and makes it the marked
             range), so the field is first made "k": both readings then
             leave a one-character marked "k". Checked by the document's
             markedRange and the text in it, not by where it lies. */
          BOOL empty = [[tv string] length] == 0;
          [tv insertText: @"k"];
          [tv setMarkedText: @"k" selectedRange: NSMakeRange(0, 1)];
          NSRange mk = [tv markedRange];
          BOOL marked = empty && [tv hasMarkedText] && mk.location != NSNotFound && mk.length == 1
                        && NSMaxRange(mk) <= [[tv string] length] && [[[tv string] substringWithRange: mk] isEqual: @"k"];
          printf("     K3: field empty before %d; string \"%s\", marked range {%lu, %lu}\n", empty, [[tv string] UTF8String],
                 (unsigned long)mk.location, (unsigned long)mk.length);
          Expect(@"K3: the editor composes: a one-character marked range holding \"k\"", marked);
          Focus(@"K3", @"before the key", p, bar);
          if ([NSApp keyWindow] == nil) Unsupported(@"K3: no key window before the key; not sent");
          else if (marked)
            {
              Arm(); PostKey(p, 0);
              Focus(@"K3", @"after the key", p, bar);
              Report(@"K3 (in-process Escape, composing)");
              NSRange after = [tv markedRange];
              printf("     K3: after: string \"%s\", marked %d {%lu, %lu}\n", [[tv string] UTF8String], [tv hasMarkedText],
                     (unsigned long)after.location, (unsigned long)after.length);
              Expect(@"K3: Escape while composing delivered, the panel still open", gPanelEsc > 0 && [p isVisible]);
            }
          if ([tv hasMarkedText]) [tv unmarkText];
          Close(p);
        }

      for (NSWindow *w in gWindows) [w close];
      UsePack(nil);
    }
  printf("     unsupported %d, XSendEvent undelivered %d, overlap %d, failures %d\n", gUnsup, gXUndel, gOverlap, gFail);
  printf(gFail ? "HEADERSEARCHKEYS FAIL\n" : (gUnsup || gXUndel ? "HEADERSEARCHKEYS INCOMPLETE\n" : "HEADERSEARCHKEYS OK\n"));
  return gFail ? 1 : (gUnsup || gXUndel ? 2 : 0);
}
