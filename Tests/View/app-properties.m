/* +[TRMarkupDocument setBuiltinCustomProperties:] from an app (aimanager's
   --aim-secondary): the first document load, and a theme change after it,
   set Trellis's own tokens and keep the app's, whether it passed only its
   own or a copy of what was there with some changed. Trellis's values in
   such a copy still follow the theme. Prints APPPROPERTIES OK. */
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

static NSString *Token(NSString *name) { return [TRMarkupDocument builtinCustomProperties][name]; }
static BOOL Is(NSString *name, NSString *value) { return [Token(name) isEqualToString: value]; }

/* A page's box as wide as the app's property says. */
static CGFloat Wide(void)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column><row><box id=\"b\" style=\"width: var(--app-wide, 5px); height: 10px\"/></row></column>" name: @"p.trellis" error: &err];
  TRBoxView *box = [TRLoader loadDocument: d owner: nil options: nil error: &err];
  if (box == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return 0; }
  [box setFrame: NSMakeRect(0, 0, 300, 100)];
  [box layoutTrellis];
  return NSWidth([[TRLoader viewWithIdentifier: @"b" inView: box] frame]);
}

static void Theme(NSString *tokens)
{
  NSError *err = nil;
  TRRolePack *p = tokens == nil ? nil : [TRRolePack packWithComponentsString:
    [NSString stringWithFormat: @"<components roles-version=\"1\"><theme-tokens>%@</theme-tokens></components>", tokens] name: @"test" error: &err];
  if (tokens != nil && p == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
  [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [TRMarkupDocument setBuiltinCustomProperties: @{ @"--app-wide": @"70px" }];
      Expect("set before anything: Trellis's defaults are still there", Is(@"--app-wide", @"70px") && Token(@"--tr-radius") != nil);
      Expect("set before the first document: that document sees it", fabs(Wide() - 70) < 0.5);
      Expect("...and Trellis's own are there", Is(@"--app-wide", @"70px") && Token(@"--tr-control-height") != nil
             && [[TRMarkupDocument builtinCustomProperties] count] > [[TRMarkupDocument defaultBuiltinCustomProperties] count]);
      NSString *radius = Token(@"--tr-radius");

      Theme(@"--tr-radius: 31px; --tr-space-l: 33px;");
      Expect("the theme changes: the app's stays, the theme's are new",
             Is(@"--app-wide", @"70px") && Is(@"--tr-radius", @"31px") && Is(@"--tr-space-l", @"33px") && fabs(Wide() - 70) < 0.5);

      NSMutableDictionary *copy = [[TRMarkupDocument builtinCustomProperties] mutableCopy];
      copy[@"--app-wide"] = @"90px";
      copy[@"--tr-space-l"] = @"44px";
      [TRMarkupDocument setBuiltinCustomProperties: copy];
      Expect("a copy with two changed: at once", fabs(Wide() - 90) < 0.5 && Is(@"--tr-space-l", @"44px"));
      Theme(@"--tr-radius: 32px; --tr-space-l: 44px;");
      Expect("...a new theme: those two stay, the rest are the theme's",
             Is(@"--app-wide", @"90px") && Is(@"--tr-space-l", @"44px") && Is(@"--tr-radius", @"32px"));
      Theme(nil);
      Expect("...and back: also where a theme had the app's value", Is(@"--app-wide", @"90px") && Is(@"--tr-space-l", @"44px")
             && [Token(@"--tr-radius") isEqual: radius]);

      Theme(@"--tr-radius: 33px; --tr-space-l: 55px;");
      copy = [[TRMarkupDocument builtinCustomProperties] mutableCopy];
      [copy removeObjectForKey: @"--tr-space-l"];
      [TRMarkupDocument setBuiltinCustomProperties: copy];
      Expect("set again without one: it's the theme's at once", Is(@"--tr-space-l", @"55px") && Is(@"--app-wide", @"90px"));
      Theme(@"--tr-space-l: 56px;");
      Expect("...and follows the next theme", Is(@"--tr-space-l", @"56px") && Is(@"--app-wide", @"90px"));
      Theme(nil);

      copy = [[TRMarkupDocument defaultBuiltinCustomProperties] mutableCopy];
      copy[@"--app-other"] = @"1px";
      [TRMarkupDocument setBuiltinCustomProperties: copy];
      Theme(@"--tr-radius: 34px; --tr-font-size: 19px;");
      Expect("from the defaults: only what was changed is the app's",
             Is(@"--app-other", @"1px") && Token(@"--app-wide") == nil && Is(@"--tr-radius", @"34px") && Is(@"--tr-font-size", @"19px"));
      Theme(nil);
      printf("%s\n", gFail ? "APPPROPERTIES FAIL" : "APPPROPERTIES OK");
    }
  return gFail ? 1 : 0;
}
