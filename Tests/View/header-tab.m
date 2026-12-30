/* Tab reaches a <window-header>'s controls and leaves them (password-
   manager under Cromatica: the search the theme put in its title bar,
   and the toolbar's buttons, had a key loop of their own, so Tab from the
   search did nothing and the content couldn't be reached). Expected, as
   GTK's header bar: the header's controls take their place in the
   window's one loop, in document order, then the content, then round
   again; Shift-Tab walks it back. Checked with the search in the title
   bar (a window with -setGSThemeTitlebarAccessoryView:, as Cromatica's)
   and in the toolbar. The window still starts in the content's first
   field. Prints HEADERTAB OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A theme's title bar: the view goes into the window's frame, beside the
   content view, as Cromatica's caption holds it. */
@interface TitlebarWindow : NSWindow
@property (nonatomic) BOOL hosts;
@property (nonatomic, strong) NSView *accessory;
@end
@implementation TitlebarWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
- (BOOL)setGSThemeTitlebarAccessoryView:(NSView *)v
{
  if (!self.hosts) return NO;
  [self.accessory removeFromSuperview];
  self.accessory = v;
  if (v)
    {
      NSView *frame = [[self contentView] superview] ?: [self contentView];
      [v setFrameOrigin: NSMakePoint(10, 2)];
      [frame addSubview: v];
    }
  return YES;
}
@end

@interface Owner : NSObject
@property (nonatomic, strong) id add, query, c1, c2;
@end
@implementation Owner
- (void)add:(id)s { (void)s; }
@end

static NSView *Focused(NSWindow *win)
{
  id fr = [win firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

static void SendTab(NSWindow *win, BOOL back)
{
  NSString *ch = back ? [NSString stringWithFormat: @"%C", (unichar)0x19] : @"\t";
  NSEvent *e = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint
                           modifierFlags: back ? NSEventModifierFlagShift : 0
                               timestamp: 0 windowNumber: [win windowNumber] context: nil
                              characters: ch charactersIgnoringModifiers: ch
                               isARepeat: NO keyCode: 48];
  [win sendEvent: e];
}

static void Turn(void)
{
  for (int i = 0; i < 3; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}

static NSString *Name(Owner *o, NSView *v)
{
  if (v == nil) return @"nil";
  if (v == o.add) return @"add";
  if (v == o.query) return @"query";
  if (v == o.c1) return @"c1";
  if (v == o.c2) return @"c2";
  return @"?";
}

static void Run(BOOL titlebar)
{
  NSString *src =
    @"<column style=\"padding: 8px\">"
    @"<window-header title=\"Vault\"><button id=\"add\" kind=\"primary\" action=\"add:\">Add</button>"
    @"<field id=\"query\" kind=\"search\" placeholder=\"Search\"/></window-header>"
    @"<field id=\"c1\"/><field id=\"c2\"/></column>";
  Owner *o = [Owner new];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"ht.trellis" error: &err];
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: o options: nil error: &err] : nil;
  if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  TitlebarWindow *w = [[TitlebarWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                                        styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                          backing: NSBackingStoreBuffered defer: NO];
  w.hosts = titlebar;
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  Turn();
  const char *where = titlebar ? "search in the title bar" : "search in the toolbar";
  printf("     [%s] query in a window: %s, in the content: %s\n", where,
         [o.query window] == w ? "yes" : "no", [o.query isDescendantOf: root] ? "yes" : "no");

  char what[200];
  snprintf(what, sizeof what, "[%s] the window still starts in the content's first field, not the header's search", where);
  Expect(what, [w initialFirstResponder] == o.c1);

  [w makeFirstResponder: o.c1];
  NSMutableArray *fwd = [NSMutableArray array];
  for (int i = 0; i < 4; i++) { SendTab(w, NO); Turn(); [fwd addObject: Name(o, Focused(w))]; }
  NSString *f = [fwd componentsJoinedByString: @","];
  printf("     [%s] Tab from c1: %s\n", where, [f UTF8String]);
  snprintf(what, sizeof what, "[%s] Tab goes through the header's controls and the content, round again (c2,add,query,c1)", where);
  Expect(what, [f isEqualToString: @"c2,add,query,c1"]);

  [w makeFirstResponder: o.query];
  SendTab(w, NO); Turn();
  snprintf(what, sizeof what, "[%s] Tab from the search reaches the content", where);
  Expect(what, Focused(w) == o.c1);

  [w makeFirstResponder: o.c1];
  NSMutableArray *back = [NSMutableArray array];
  for (int i = 0; i < 4; i++) { SendTab(w, YES); Turn(); [back addObject: Name(o, Focused(w))]; }
  NSString *b = [back componentsJoinedByString: @","];
  printf("     [%s] Shift-Tab from c1: %s\n", where, [b UTF8String]);
  snprintf(what, sizeof what, "[%s] Shift-Tab walks it back (query,add,c2,c1)", where);
  Expect(what, [b isEqualToString: @"query,add,c2,c1"]);
  /* Close, not just order out: gnustep-gui before 0.33.0 drops a toolbar
     window's validation entry only when the window closes, and a window
     with a header toolbar released without closing left a dangling entry
     that the next toolbar window's teardown retained (a crash at exit). */
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Run(YES);
      Run(NO);
      printf(gFail ? "HEADERTAB FAIL\n" : "HEADERTAB OK\n");
    }
  return gFail ? 1 : 0;
}
