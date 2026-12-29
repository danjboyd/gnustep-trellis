/* A dialog shown with -beginForWindow:completion: stays where it is on
   its window when the window moves (aimanager-next 118f84a with Trellis
   cf36d7c3, Mutter on Xwayland: a new agent's dialog stayed put when its
   window moved). GNUstep/X11 only: positions are read from the X server
   (this run's own Xvfb), each X window's root position beside AppKit's
   -frame; k = X width / frame width (scale), y inverted, the frame-to-X
   offset measured before each move, k + 1 px for rounding. After each
   move the test waits across run-loop turns (at most 1.5 s) for the
   moved window to reach its X destination with frame and X agreeing and
   for the other window to hold still; otherwise the case is UNSUPPORTED.
   Notices are counted for the record only (they differ by backend).
   C0 (recorded, not counted): a plain child panel, its window moved in
      code: what the platform does by itself.
   C1 a fresh window's first move in code: the dialog moves with it.
   C2 the same window's second move in code: with it, once.
   C3 the same window moved by the X server (XMoveWindow, as a window
      manager's move arrives; libs-gui may move the child itself): with
      it, once, not twice; the dialog stays above its window (XQueryTree,
      both mapped root children, else UNSUPPORTED).
   C4 the dialog moved on its own, then the window in code and by the
      server: the dialog keeps the offset it was moved to.
   C5 resized about its top-left: the dialog stays; resized so its
      top-left moves: the dialog moves with the top-left.
   C6 moved by the server so the dialog's offset would take it past the
      visible frame (the window partly on screen): it's kept on screen;
      moved back: the dialog is back at its own offset.
   C7 ended, then the window moved: the panel doesn't move.
   C8 the same dialog shown again over another window: it follows that
      one and not the first.
   C9 its window closed while it's shown, then pumped: nothing moves it
      and nothing raises.
   Not covered: a window manager's own drag (none on Xvfb), a screen
   change, Mutter/Xwayland. Prints DIALOGFOLLOW OK. */
#import <AppKit/AppKit.h>
#if !defined(GNUSTEP) || defined(_WIN32)
/* GNUstep on X11 only: macOS moves child windows itself, and Windows has
   no X server to read positions from. */
int main(void)
{
  printf("DIALOGFOLLOW SKIP (GNUstep/X11 only)\n");
  return 0;
}
#else
#import <dlfcn.h>
#include <X11/Xlib.h>
#import <GNUstepGUI/GSDisplayServer.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0, gUnsup = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Unsupported(NSString *what)
{
  printf("UNSUPPORTED %s\n", [what UTF8String]);
  fflush(stdout);
  gUnsup++;
}

static void Pump(NSTimeInterval secs)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: secs];
  while ([u timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: u inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

/* ---- this run's own display ---- */
static int ParentOf(int pid)
{
  char sp[64]; FILE *f; int pp = -1;
  snprintf(sp, sizeof sp, "/proc/%d/stat", pid);
  if ((f = fopen(sp, "r")))
    {
      char st[512] = "";
      if (fgets(st, sizeof st, f)) { char *r = strrchr(st, ')'); char c; if (r) sscanf(r + 1, " %c %d", &c, &pp); }
      fclose(f);
    }
  return pp;
}
static BOOL OwnDisplay(void)
{
  const char *d = getenv("DISPLAY");
  int n = -1;
  if (d == NULL || sscanf(d, ":%d", &n) != 1) return NO;
  char path[64], buf[32] = {0}, sp[64], comm[64] = "";
  snprintf(path, sizeof path, "/tmp/.X%d-lock", n);
  FILE *f = fopen(path, "r");
  if (f == NULL) return NO;
  size_t got = fread(buf, 1, sizeof buf - 1, f);
  fclose(f);
  buf[got] = 0;
  int xpid = atoi(buf);
  snprintf(sp, sizeof sp, "/proc/%d/comm", xpid);
  if ((f = fopen(sp, "r"))) { if (fgets(comm, sizeof comm, f)) comm[strcspn(comm, "\n")] = 0; fclose(f); }
  int xpp = ParentOf(xpid);
  BOOL ancestor = NO;
  for (int a = getppid(), k = 0; a > 1 && k < 32; k++, a = ParentOf(a))
    if (a == xpp) { ancestor = YES; break; }
  printf("     display %s: server pid %d (%s), its parent %d, an ancestor of this test %d\n", d, xpid, comm, xpp, ancestor);
  return strcmp(comm, "Xvfb") == 0 && ancestor;
}

/* ---- Xlib, loaded at run time, on a connection of the test's own ---- */
static Display *gDpy;
static Window gRoot;
static int gRootW, gRootH;
static Display *(*xOpen)(const char *);
static int (*xMove)(Display *, Window, int, int);
static int (*xSync)(Display *, Bool);
static Bool (*xTrans)(Display *, Window, Window, int, int, int *, int *, Window *);
static Status (*xAttrs)(Display *, Window, XWindowAttributes *);
static Status (*xTree)(Display *, Window, Window *, Window *, Window **, unsigned int *);
static int (*xFree)(void *);
static BOOL XUp(void)
{
  if (gDpy) return YES;
  void *x = dlopen("libX11.so.6", RTLD_NOW);
  if (x == NULL) return NO;
  xOpen = (Display *(*)(const char *))dlsym(x, "XOpenDisplay");
  xMove = (int (*)(Display *, Window, int, int))dlsym(x, "XMoveWindow");
  xSync = (int (*)(Display *, Bool))dlsym(x, "XSync");
  xTrans = (Bool (*)(Display *, Window, Window, int, int, int *, int *, Window *))dlsym(x, "XTranslateCoordinates");
  xAttrs = (Status (*)(Display *, Window, XWindowAttributes *))dlsym(x, "XGetWindowAttributes");
  xTree = (Status (*)(Display *, Window, Window *, Window *, Window **, unsigned int *))dlsym(x, "XQueryTree");
  xFree = (int (*)(void *))dlsym(x, "XFree");
  if (!(xOpen && xMove && xSync && xTrans && xAttrs && xTree && xFree)) return NO;
  gDpy = xOpen(NULL);
  if (gDpy == NULL) return NO;
  gRoot = DefaultRootWindow(gDpy);
  XWindowAttributes ra;
  if (!xAttrs(gDpy, gRoot, &ra)) return NO;
  gRootW = ra.width;
  gRootH = ra.height;
  return YES;
}
static Window XId(NSWindow *w)
{
#ifdef GNUSTEP
  return (Window)(uintptr_t)[GSServerForWindow(w) windowDevice: (int)[w windowNumber]];
#else
  (void)w; return 0;
#endif
}

typedef struct { int x, y, w, h, mapped; } XS;
static XS XState(NSWindow *win)
{
  XS s = {0, 0, 0, 0, 0};
  Window xw = XId(win), child;
  XWindowAttributes a;
  xSync(gDpy, False);
  if (xw && xAttrs(gDpy, xw, &a))
    {
      xTrans(gDpy, xw, gRoot, 0, 0, &s.x, &s.y, &child);
      s.w = a.width; s.h = a.height; s.mapped = a.map_state == IsViewable;
    }
  return s;
}
static CGFloat K(NSWindow *win) { XS s = XState(win); return NSWidth([win frame]) > 0 && s.w > 0 ? s.w / NSWidth([win frame]) : 1; }
static NSPoint Skew(NSWindow *win, CGFloat k)
{
  XS s = XState(win);
  NSRect f = [win frame];
  return NSMakePoint(s.x - NSMinX(f) * k, s.y - (gRootH - NSMaxY(f) * k));
}
static BOOL Near(CGFloat a, CGFloat b, CGFloat tol) { return fabs(a - b) <= tol; }
static void Log(const char *tag, NSWindow *w, NSWindow *p)
{
  XS a = XState(w), b = XState(p);
  NSRect fa = [w frame], fb = [p frame];
  printf("     %s: window X (%d, %d) %dx%d, frame {%.1f, %.1f, %.1f, %.1f}; panel X (%d, %d) %dx%d mapped %d, frame {%.1f, %.1f, %.1f, %.1f}\n",
         tag, a.x, a.y, a.w, a.h, NSMinX(fa), NSMinY(fa), NSWidth(fa), NSHeight(fa), b.x, b.y, b.w, b.h, b.mapped,
         NSMinX(fb), NSMinY(fb), NSWidth(fb), NSHeight(fb));
  fflush(stdout);
}

/* Waits for `moved` to reach `from` + (dx, dy) with its frame agreeing
   (through `skew`), and `other` to hold still for 3 polls. */
static BOOL Settle(NSWindow *moved, XS from, int dx, int dy, NSPoint skew, CGFloat k, NSWindow *other, double *took)
{
  CGFloat tol = k + 1;
  NSDate *start = [NSDate date];
  XS last = XState(other);
  int still = 0;
  while ([start timeIntervalSinceNow] > -1.5)
    {
      Pump(0.05);
      XS m = XState(moved), o = XState(other);
      NSPoint s = Skew(moved, k);
      still = (o.x == last.x && o.y == last.y) ? still + 1 : 0;
      last = o;
      if (Near(m.x, from.x + dx, tol) && Near(m.y, from.y + dy, tol) && Near(s.x, skew.x, tol) && Near(s.y, skew.y, tol) && still >= 3)
        { *took = -[start timeIntervalSinceNow]; return YES; }
    }
  *took = -[start timeIntervalSinceNow];
  return NO;
}

/* For the record: move and resize notices per window. */
@interface Catch : NSObject
@property (nonatomic) int moves, resizes, panelMoves, panelResizes;
@property (nonatomic, weak) NSWindow *window, *panel;
@property (nonatomic, weak) NSWindow *shown;
@end
@implementation Catch
- (void)willShow:(NSNotification *)n { self.shown = [n userInfo][TRDialogPanelKey]; }
- (void)note:(NSNotification *)n
{
  BOOL mv = [[n name] isEqual: NSWindowDidMoveNotification];
  if ([n object] == self.window) { if (mv) self.moves++; else self.resizes++; }
  else if ([n object] == self.panel) { if (mv) self.panelMoves++; else self.panelResizes++; }
}
@end
static Catch *gC;

static NSWindow *NewWindow(CGFloat x, CGFloat y)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, y, 700, 500) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w makeKeyAndOrderFront: nil];
  Pump(0.3);
  return w;
}
static NSWindow *Show(TRDialog *d, NSWindow *w)
{
  gC.shown = nil;
  [d beginForWindow: w completion: nil];
  Pump(0.3);
  return gC.shown;
}

typedef enum { ByCode, ByServer } How;
/* Moves w by (ax, ay) points; YES once settled; the X deltas out. */
static BOOL Move(const char *tag, NSWindow *w, NSWindow *p, CGFloat ax, CGFloat ay, How how, int *wdx, int *wdy, int *pdx, int *pdy)
{
  CGFloat k = K(w);
  NSPoint skew = Skew(w, k);
  XS w0 = XState(w), p0 = XState(p);
  int dx = (int)lround(ax * k), dy = (int)lround(-ay * k);
  gC.window = w; gC.panel = p; gC.moves = gC.resizes = gC.panelMoves = gC.panelResizes = 0;
  if (how == ByServer)
    {
      xMove(gDpy, XId(w), w0.x + dx, w0.y + dy);
      xSync(gDpy, False);
    }
  else
    [w setFrameOrigin: NSMakePoint(NSMinX([w frame]) + ax, NSMinY([w frame]) + ay)];
  double took = 0;
  BOOL ok = Settle(w, w0, dx, dy, skew, k, p, &took);
  XS w1 = XState(w), p1 = XState(p);
  *wdx = w1.x - w0.x; *wdy = w1.y - w0.y; *pdx = p1.x - p0.x; *pdy = p1.y - p0.y;
  printf("     %s: %s by (%.0f, %.0f) pt, settled %d in %.2f s: window X (%d, %d) -> (%d, %d), panel X (%d, %d) -> (%d, %d); "
         "notices (record): window move %d resize %d, panel move %d resize %d\n", tag, how == ByServer ? "server move" : "code move", ax, ay,
         ok, took, w0.x, w0.y, w1.x, w1.y, p0.x, p0.y, p1.x, p1.y, gC.moves, gC.resizes, gC.panelMoves, gC.panelResizes);
  fflush(stdout);
  if (!ok) Unsupported([NSString stringWithFormat: @"%s: the window didn't reach its destination with frame and X agreeing in 1.5 s", tag]);
  return ok;
}
static BOOL Followed(NSWindow *w, int wdx, int wdy, int pdx, int pdy) { CGFloat t = K(w) + 1; return Near(pdx, wdx, t) && Near(pdy, wdy, t); }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      if (!OwnDisplay() || !XUp())
        {
          printf("UNSUPPORTED: the display isn't this run's own Xvfb, or Xlib didn't load\nDIALOGFOLLOW FAIL\n");
          return 1;
        }
      gC = [Catch new];
      NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
      [nc addObserver: gC selector: @selector(willShow:) name: TRDialogWillShowNotification object: nil];
      [nc addObserver: gC selector: @selector(note:) name: NSWindowDidMoveNotification object: nil];
      [nc addObserver: gC selector: @selector(note:) name: NSWindowDidResizeNotification object: nil];
      int wdx, wdy, pdx, pdy;

      /* C0: control (recorded). */
      {
        NSWindow *w = NewWindow(100, 300);
        NSPanel *p = [[NSPanel alloc] initWithContentRect: NSMakeRect(250, 450, 200, 100) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
        [p setReleasedWhenClosed: NO];
        [w addChildWindow: p ordered: NSWindowAbove];
        [p orderFront: nil];
        Pump(0.3);
        if (Move("C0 (recorded)", w, p, 120, -80, ByCode, &wdx, &wdy, &pdx, &pdy))
          printf("     C0 (recorded): a plain child %s on a first code move\n", Followed(w, wdx, wdy, pdx, pdy) ? "followed" : "stayed put");
        [w removeChildWindow: p];
        [p close];
        [w close];
        Pump(0.3);
      }

      /* C1-C3 on one window. */
      {
        NSWindow *w = NewWindow(100, 300);
        TRDialog *d = [TRDialog confirmationWithText: @"Create a new agent?" actionTitle: @"Create" destructive: NO];
        NSWindow *p = Show(d, w);
        Expect(@"SETUP: the dialog is shown, with its panel", p != nil && [d isShown]);
        if (p)
          {
            Log("C1 before", w, p);
            if (Move("C1", w, p, 120, -80, ByCode, &wdx, &wdy, &pdx, &pdy))
              Expect(@"C1: a window's first move in code: the dialog moves with it", Followed(w, wdx, wdy, pdx, pdy));
            if (Move("C2", w, p, -50, 30, ByCode, &wdx, &wdy, &pdx, &pdy))
              Expect(@"C2: its second move in code: the dialog moves with it, once", Followed(w, wdx, wdy, pdx, pdy));
            if (Move("C3", w, p, -90, 60, ByServer, &wdx, &wdy, &pdx, &pdy))
              Expect(@"C3: moved by the server: the dialog moves with it, once", Followed(w, wdx, wdy, pdx, pdy));
            Window xw = XId(w), xp = XId(p), r, par, wpar = 0, ppar = 0, *kids = NULL;
            unsigned int n = 0;
            if (xTree(gDpy, xw, &r, &wpar, &kids, &n) && kids) xFree(kids);
            kids = NULL;
            if (xTree(gDpy, xp, &r, &ppar, &kids, &n) && kids) xFree(kids);
            kids = NULL;
            long iw = -1, ip = -1;
            n = 0;
            if (xTree(gDpy, gRoot, &r, &par, &kids, &n))
              {
                for (unsigned int i = 0; i < n; i++) { if (kids[i] == xw) iw = i; if (kids[i] == xp) ip = i; }
                if (kids) xFree(kids);
              }
            XS ws = XState(w), ps = XState(p);
            printf("     C3: window root index %ld (mapped %d), panel %ld (mapped %d) of %u\n", iw, ws.mapped, ip, ps.mapped, n);
            if (wpar != gRoot || ppar != gRoot || !ws.mapped || !ps.mapped || iw < 0 || ip < 0)
              Unsupported(@"C3 stacking: the two X windows aren't both mapped children of the root");
            else
              Expect(@"C3: the dialog stays above its window", ip > iw);
          }
        [d end];
        Pump(0.2);
        [w close];
        Pump(0.3);
      }

      /* C4: an offset of the user's own. */
      {
        NSWindow *w = NewWindow(100, 300);
        TRDialog *d = [TRDialog confirmationWithText: @"Create a new agent?" actionTitle: @"Create" destructive: NO];
        NSWindow *p = Show(d, w);
        if (p)
          {
            CGFloat kp = K(p);
            NSPoint pskew = Skew(p, kp);
            XS p0 = XState(p);
            [p setFrameOrigin: NSMakePoint(NSMinX([p frame]) + 30, NSMinY([p frame]) + 20)];
            double took = 0;
            BOOL moved = Settle(p, p0, (int)lround(30 * kp), (int)lround(-20 * kp), pskew, kp, w, &took);
            XS p1 = XState(p);
            printf("     C4: the dialog moved in code by (30, 20) pt: settled %d in %.2f s, panel X (%d, %d) -> (%d, %d)\n", moved, took, p0.x, p0.y, p1.x, p1.y);
            if (!moved) Unsupported(@"C4: the dialog's own move didn't settle");
            else
              {
                if (Move("C4 code", w, p, 60, -40, ByCode, &wdx, &wdy, &pdx, &pdy))
                  Expect(@"C4: after the dialog was moved, a code move keeps that offset", Followed(w, wdx, wdy, pdx, pdy));
                if (Move("C4 server", w, p, -40, 20, ByServer, &wdx, &wdy, &pdx, &pdy))
                  Expect(@"C4: and a server move keeps it", Followed(w, wdx, wdy, pdx, pdy));
              }
          }
        else Expect(@"C4 SETUP: the dialog is shown", NO);

        /* C5: resizes. */
        if (p)
          {
            XS w0 = XState(w), p0 = XState(p);
            NSRect f = [w frame];
            gC.window = w; gC.panel = p; gC.resizes = gC.moves = 0;
            [w setFrame: NSMakeRect(NSMinX(f), NSMinY(f) - 100, NSWidth(f) + 200, NSHeight(f) + 100) display: YES];
            Pump(0.5);
            XS w1 = XState(w), p1 = XState(p);
            printf("     C5: resized by (+200, +100) about its top-left: window X (%d, %d) %dx%d -> (%d, %d) %dx%d, panel X (%d, %d) -> (%d, %d); "
                   "notices (record): resize %d move %d\n", w0.x, w0.y, w0.w, w0.h, w1.x, w1.y, w1.w, w1.h, p0.x, p0.y, p1.x, p1.y, gC.resizes, gC.moves);
            if (w1.w == w0.w || w1.x != w0.x || w1.y != w0.y) Unsupported(@"C5: the resize about the top-left didn't happen as asked");
            else Expect(@"C5: resized about its top-left: the dialog stays", p1.x == p0.x && p1.y == p0.y);
            f = [w frame];
            w0 = w1; p0 = p1;
            gC.resizes = gC.moves = 0;
            [w setFrame: NSMakeRect(NSMinX(f) - 50, NSMinY(f), NSWidth(f) + 50, NSHeight(f) + 50) display: YES];
            Pump(0.5);
            w1 = XState(w); p1 = XState(p);
            printf("     C5: resized by (+50, +50) from its top-left corner: window X (%d, %d) -> (%d, %d), panel X (%d, %d) -> (%d, %d); "
                   "notices (record): resize %d move %d\n", w0.x, w0.y, w1.x, w1.y, p0.x, p0.y, p1.x, p1.y, gC.resizes, gC.moves);
            if (w1.x == w0.x && w1.y == w0.y) Unsupported(@"C5: the top-left didn't move");
            else Expect(@"C5: resized so its top-left moves: the dialog moves with the top-left",
                        Followed(w, w1.x - w0.x, w1.y - w0.y, p1.x - p0.x, p1.y - p0.y));
          }
        [d end];
        Pump(0.2);
        [w close];
        Pump(0.3);
      }

      /* C6: kept on screen, then back. */
      {
        NSWindow *w = NewWindow(100, 300);
        TRDialog *d = [TRDialog confirmationWithText: @"Create a new agent?" actionTitle: @"Create" destructive: NO];
        NSWindow *p = Show(d, w);
        if (p)
          {
            /* By the server (as a window manager may): -setFrameOrigin: on a
               titled window keeps it on screen, and the dialog with it.
               The window ends partly on screen, the dialog's own offset
               taking its right half past the visible frame. */
            CGFloat k = K(w);
            XS w0 = XState(w), p0 = XState(p);
            int offx = p0.x - w0.x, offy = p0.y - w0.y;
            NSRect vis = [[w screen] visibleFrame];
            int visR = (int)lround(NSMaxX(vis) * k);
            int dest = (int)lround(visR - offx - p0.w / 2.0);
            CGFloat ax = (dest - w0.x) / k;
            printf("     C6: screen X %dx%d, visible frame {%.1f, %.1f, %.1f, %.1f} (right edge X %d); offset (%d, %d); window to X %d\n", gRootW, gRootH,
                   NSMinX(vis), NSMinY(vis), NSWidth(vis), NSHeight(vis), visR, offx, offy, dest);
            if (Move("C6 out", w, p, ax, 0, ByServer, &wdx, &wdy, &pdx, &pdy))
              {
                XS p1 = XState(p), w1 = XState(w);
                printf("     C6: window X (%d, %d); panel X (%d, %d) %dx%d, right edge %d; its offset would put the right edge at %d\n", w1.x, w1.y,
                       p1.x, p1.y, p1.w, p1.h, p1.x + p1.w, w1.x + offx + p1.w);
                Expect(@"C6: the window is partly on screen and the dialog's offset would take it past the edge",
                       w1.x < visR && w1.x + offx + p1.w > visR + k + 1);
                Expect(@"C6: the dialog is kept on screen, at the edge", Near(p1.x + p1.w, visR, k + 1) && Near(p1.y - w1.y, offy, k + 1));
                if (Move("C6 back", w, p, -ax, 0, ByServer, &wdx, &wdy, &pdx, &pdy))
                  {
                    XS p2 = XState(p), w2 = XState(w);
                    printf("     C6: back: window X (%d, %d), panel X (%d, %d): offset (%d, %d)\n", w2.x, w2.y, p2.x, p2.y, p2.x - w2.x, p2.y - w2.y);
                    Expect(@"C6: moved back, the dialog is at its own offset again", Near(p2.x - w2.x, offx, k + 1) && Near(p2.y - w2.y, offy, k + 1));
                  }
              }
          }
        else Expect(@"C6 SETUP: the dialog is shown", NO);

        /* C7: ended, then moved. */
        if (p)
          {
            [d end];
            Pump(0.2);
            NSRect before = [p frame];
            [w setFrameOrigin: NSMakePoint(NSMinX([w frame]) + 70, NSMinY([w frame]) - 30)];
            Pump(0.4);
            printf("     C7: after end, panel frame {%.1f, %.1f} -> {%.1f, %.1f}, shown %d\n", NSMinX(before), NSMinY(before), NSMinX([p frame]),
                   NSMinY([p frame]), [d isShown]);
            Expect(@"C7: ended, the panel doesn't move with the window", NSEqualPoints(before.origin, [p frame].origin) && ![d isShown]);

            /* C8: shown again over another window. */
            NSWindow *b = NewWindow(300, 200);
            NSWindow *p2 = Show(d, b);
            Expect(@"C8 SETUP: shown again", p2 != nil && [d isShown]);
            if (p2)
              {
                NSRect pb = [p2 frame];
                [w setFrameOrigin: NSMakePoint(NSMinX([w frame]) - 70, NSMinY([w frame]) + 30)];
                Pump(0.4);
                Expect(@"C8: the first window moving doesn't move it", NSEqualPoints(pb.origin, [p2 frame].origin));
                if (Move("C8", b, p2, 50, 40, ByCode, &wdx, &wdy, &pdx, &pdy))
                  Expect(@"C8: it follows the window it's shown over now", Followed(b, wdx, wdy, pdx, pdy));

                /* C9: its window closed while it's shown. */
                NSRect pc = [p2 frame];
                BOOL raised = NO;
                @try
                  {
                    [b close];
                    Pump(0.3);
                    [w setFrameOrigin: NSMakePoint(NSMinX([w frame]) + 40, NSMinY([w frame]))];
                    Pump(0.3);
                  }
                @catch (NSException *e) { raised = YES; printf("     C9: raised %s\n", [[e reason] UTF8String]); }
                Expect(@"C9: its window closed while shown: nothing raises and nothing moves it", !raised && NSEqualPoints(pc.origin, [p2 frame].origin));
              }
            [d end];
            Pump(0.2);
          }
        [w close];
        Pump(0.3);
      }
      printf("     not covered: a window manager's drag (none on Xvfb), a screen change, Mutter/Xwayland\n");
    }
  printf("     %d unsupported\n", gUnsup);
  printf(gFail || gUnsup ? "DIALOGFOLLOW FAIL\n" : "DIALOGFOLLOW OK\n");
  return gFail || gUnsup ? 1 : 0;
}
#endif
