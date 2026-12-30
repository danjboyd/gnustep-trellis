/* A role's parts inside a <scroll> follow its props after load (headless):
   a pack whose tag holds its label in a scroll, then
   tr_setRoleValue:forProp: shows the new text there too. Before, the
   look was copied only through boxes, so the label kept its old text
   while the call said YES. Prints ROLESCROLL OK. Made-up data. */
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
      NSString *theme = [TRRolePack activeThemeName];
      TRRolePack *pack = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><component name=\"tag\">"
        @"<prop name=\"kind\" type=\"string\" default=\"neutral\"/><prop name=\"text\" type=\"string\" default=\"\"/>"
        @"<row><scroll horizontal=\"auto\" scrollbar=\"auto\"><column><label id=\"tr-tag-text\">{text}</label></column></scroll></row>"
        @"</component></components>" name: @"scroll tag" error: &err];
      Expect("a pack whose tag holds its text in a scroll loads", pack != nil);
      [TRRolePack registerPack: pack forTheme: theme];
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: @"<column><tag id=\"t\" no-outlet=\"yes\">Waiting</tag></column>"
                                                              name: @"role-scroll.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      NSView *tag = [TRLoader viewWithIdentifier: @"t" inView: root];
      NSTextField *label = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-tag-text" inView: tag];
      Expect("the text is drawn inside the scroll", [label isKindOfClass: [NSTextField class]]
             && [[label stringValue] isEqualToString: @"Waiting"]);
      BOOL set = [tag tr_setRoleValue: @"Done" forProp: @"text"];
      label = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-tag-text" inView: tag];
      Expect("tr_setRoleValue: shows the new text inside the scroll", set && [[label stringValue] isEqualToString: @"Done"]);
      [TRRolePack registerPack: nil forTheme: theme];
      printf(gFail ? "ROLESCROLL FAIL (%d)\n" : "ROLESCROLL OK\n", gFail);
      return gFail ? 1 : 0;
    }
}
