/* <label icon=…> keeps its icon when the system colours change under a
   theme that sets --tr-font-family (Cromatica): the colour refresh styles
   every leaf again, and -setFont: on a GNUstep image view drops its image
   (password-manager, Vault, high contrast on Windows). Prints ICONCOLOUR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRIcon.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(void)
{
  for (int i = 0; i < 5; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}
static TRIconImageView *FindIcon(NSView *v)
{
  if ([v isKindOfClass: [TRIconImageView class]]) return (TRIconImageView *)v;
  for (NSView *s in [v subviews]) { TRIconImageView *i = FindIcon(s); if (i) return i; }
  return nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* A theme font family, set as Cromatica's pack sets it: its
         <theme-tokens>, through a pack registered for the active theme. */
      NSError *perr = nil;
      TRRolePack *pack = [TRRolePack packWithComponentsString:
        [NSString stringWithFormat: @"<components roles-version=\"%ld\"><theme-tokens>--tr-font-family: DejaVu Sans</theme-tokens></components>", (long)TRRolesVersion]
                                                         name: @"font-pack" error: &perr];
      if (pack == nil) { printf("pack: %s\n", [[perr localizedDescription] UTF8String]); return 2; }
      [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 8px\"><label icon=\"search\" style=\"width: 24px; height: 24px\"></label><label>Text</label></column>"
                                                               name: @"icon.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 120) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];
      [w orderFront: nil];
      Turn();
      TRIconImageView *icon = FindIcon(root);
      Expect("the label made an icon view with its image", icon != nil && [icon image] != nil);
      printf("     theme font family: %s; icon font %s\n",
             [[TRMarkupDocument builtinCustomProperties][@"--tr-font-family"] UTF8String] ?: "(none)",
             [[[icon font] fontName] UTF8String] ?: "(none)");
      for (int i = 0; i < 2; i++)
        {
          [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
          Turn();
          [root layoutTrellis];
          Turn();
        }
      Expect("after the system colours change (twice), it still has its image", [icon image] != nil);
      [w close];
      printf("ICONCOLOUR %s\n", gFail ? "FAIL" : "OK");
      return gFail ? 1 : 0;
    }
}
