/* A shown <dialog>'s window is transient for its parent on X11
   (password-manager: without WM_TRANSIENT_FOR a window manager may raise
   the parent over the dialog). Reads the hint with Xlib (loaded at run
   time) on the first show, after an end, and on a second show over a
   second window. GNUstep/X11 only. Prints DLGTRANS OK. */
#import <AppKit/AppKit.h>
#import <dlfcn.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSDisplayServer.h>
#endif
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

#ifdef GNUSTEP
typedef int (*GetTransientFn)(void *, unsigned long, unsigned long *);
typedef int (*SyncFn)(void *, int);
static GetTransientFn gGet;
static SyncFn gSync;

/* libs-back's -windowDevice: (behind -windowRef) is the X window id. */
static unsigned long XId(NSWindow *w) { return (unsigned long)[w windowRef]; }

static unsigned long TransientFor(NSWindow *w)
{
  void *dpy = [GSCurrentServer() serverDevice];
  if (dpy == NULL || XId(w) == 0) return 0;
  gSync(dpy, 0);
  unsigned long p = 0;
  return gGet(dpy, XId(w), &p) ? p : 0;
}
#endif

int main(void)
{
#ifndef GNUSTEP
  printf("DLGTRANS SKIP (GNUstep/X11 only)\n");
  return 0;
#else
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      void *x = dlopen("libX11.so.6", RTLD_NOW | RTLD_GLOBAL);
      gGet = x ? (GetTransientFn)dlsym(x, "XGetTransientForHint") : NULL;
      gSync = x ? (SyncFn)dlsym(x, "XSync") : NULL;
      if (gGet == NULL || gSync == NULL || ![NSStringFromClass([GSCurrentServer() class]) hasPrefix: @"XG"])
        { printf("DLGTRANS SKIP (no X11 back end)\n"); return 0; }
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column><dialog id=\"d\" no-outlet=\"yes\" title=\"Delete entry?\" text=\"This can't be undone.\">"
        @"<button kind=\"secondary\">Cancel</button><button kind=\"destructive\">Delete</button></dialog></column>"
                                                                 name: @"dt.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
      TRDialog *dlg = (TRDialog *)[TRLoader viewWithIdentifier: @"d" inView: root];
      if (dlg == nil) { printf("     load: %s\nDLGTRANS FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      Turn();

      [dlg beginForWindow: w completion: nil];
      Turn();
      NSWindow *panel = nil;
      for (NSWindow *c in [NSApp windows])
        if (c != w && [c isVisible] && [c parentWindow] == w) panel = c;
      Expect("the dialog's window is a child of its window", panel != nil);
      unsigned long t = panel ? TransientFor(panel) : 0;
      printf("     parent 0x%lx, dialog 0x%lx transient for 0x%lx\n", XId(w), panel ? XId(panel) : 0, t);
      Expect("shown: WM_TRANSIENT_FOR is its window", panel && t == XId(w) && t != 0);
      [dlg end];
      Turn();

      NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(150, 150, 400, 300)
                                                 styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      [w2 makeKeyAndOrderFront: nil];
      Turn();
      [dlg beginForWindow: w2 completion: nil];
      Turn();
      unsigned long t2 = panel ? TransientFor(panel) : 0;
      printf("     second show over 0x%lx: transient for 0x%lx\n", XId(w2), t2);
      Expect("shown again over another window: transient for that one", t2 == XId(w2) && t2 != 0);
      [dlg end];
      [w2 orderOut: nil];
      [w orderOut: nil];
      printf(gFail ? "DLGTRANS FAIL\n" : "DLGTRANS OK\n");
      return gFail ? 1 : 0;
    }
#endif
}
