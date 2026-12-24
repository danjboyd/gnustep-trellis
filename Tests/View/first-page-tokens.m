/* The first page a program parses gets the theme's tokens (password-
   manager under Cromatica: var(--tr-cro-sidebar, #ff0000) drew red on the
   first page only; the loader installed the theme's tokens when it first
   loaded a document, after that document was parsed). Nothing else is
   loaded before: the first document parsed and loaded is checked, in
   style=, in a <style> rule, and a Trellis token the pack overrides. In
   check-gui the tokens change between parsing and loading through a pack
   registered then; FPT_THEME=1 with -GSTheme NAME takes them from a theme
   bundle's Resources/Trellis/roles.trellis, as Cromatica's come.
   Prints FIRSTPAGETOKENS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      /* FPT_THEME=1: the tokens come from the active theme's bundle
         (Resources/Trellis/roles.trellis), as Cromatica's do; run with
         -GSTheme NAME. Otherwise from a pack registered for the theme. */
      BOOL fromBundle = getenv("FPT_THEME") != NULL;
      TRRolePack *p = fromBundle ? nil : [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>--tr-cro-sidebar: #00ff00; --tr-radius: 9px;</theme-tokens></components>"
                                                       name: @"first page pack" error: &err];
      NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent: @"first-page-tokens.trellis"];
      [@"<column id=\"root\" style=\"background-color: var(--tr-cro-sidebar, #ff0000)\">"
       @"<style> .r { border-radius: var(--tr-radius); } </style><row id=\"r\" class=\"r\"/></column>"
        writeToFile: path atomically: YES encoding: NSUTF8StringEncoding error: NULL];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: path error: &err];
      /* The tokens change between parsing and loading, as the theme's do on
         the first load (the loader installs them then). */
      if (p) [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nFIRSTPAGETOKENS FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSString *bg = root.node.style.otherDeclarations[@"background-color"];
      NSView *r = [TRLoader viewWithIdentifier: @"r" inView: root];
      NSString *rad = [root nodeForSubview: r].style.otherDeclarations[@"border-radius"];
      printf("     first page: background-color %s, border-radius %s\n", [bg UTF8String], [rad UTF8String]);
      Expect("the first page parsed gets the pack's token in style= (not the fallback)", [[bg lowercaseString] isEqualToString: @"#00ff00"]);
      Expect("...and a Trellis token the pack overrides, in a <style> rule (9px)", [rad doubleValue] == 9);
      TRBoxView *second = [TRLoader loadDocument: [TRMarkupDocument documentWithContentsOfFile: path error: &err] owner: nil error: &err];
      NSString *bg2 = second.node.style.otherDeclarations[@"background-color"];
      printf("     second page: background-color %s\n", [bg2 UTF8String]);
      Expect("a second page gets it too", [[bg2 lowercaseString] isEqualToString: @"#00ff00"]);
      [[NSFileManager defaultManager] removeItemAtPath: path error: NULL];
      if (p) [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf(gFail ? "FIRSTPAGETOKENS FAIL\n" : "FIRSTPAGETOKENS OK\n");
    }
  return gFail ? 1 : 0;
}
