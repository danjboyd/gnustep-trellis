/* A role prop that only changes how the role is painted (a row selected:
   its colours) asks for no layout. One that changes its size still does,
   and a container condition matched at the last layout goes on applying.
   The element's own style stays over the pack's look. Prints ROLEPROPLAYOUT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRNode.h"
#import "TRStyle.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  if (!ok) gFail++;
}

static void UsePack(NSString *selected)
{
  NSError *err = nil;
  TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\"><component name=\"list-row\">"
    @"<prop name=\"title\" type=\"string\" default=\"\"/><prop name=\"meta\" type=\"string\" default=\"\"/>"
    @"<prop name=\"selected\" type=\"boolean\" default=\"no\"/>"
    @"<row class=\"lr lr-{selected}\"><label class=\"lr-t\">{title}</label><label>{meta}</label><row><slot name=\"end\"/></row></row></component>"
    @"<style>.lr { min-height: 30px; padding: 4px; } .lr-t { font-size: 13px; } %@</style></components>", (long)TRRolesVersion, selected]
                                                 name: @"role-prop-layout" error: &err];
  if (p == nil) { printf("FAIL pack: %s\n", [[err localizedDescription] UTF8String]); gFail++; }
  [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
}

static TRBoxView *Load(TRBoxView **row)
{
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
    @"<column id=\"c\" no-outlet=\"yes\"><list-row id=\"r\" no-outlet=\"yes\" title=\"One\" meta=\"9:13\"/></column>" name: @"r.trellis" error: &err]
                                     owner: nil options: nil error: &err];
  *row = (TRBoxView *)[TRLoader viewWithIdentifier: @"r" inView: root];
  if (*row == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [root setFrame: NSMakeRect(0, 0, 400, 100)];
  [root layoutTrellis];
  return root;
}

static NSTextField *Title(NSView *row)
{
  for (NSView *s in [row subviews])
    if ([s isKindOfClass: [NSTextField class]]) return (NSTextField *)s;
  return nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRBoxView *row = nil, *root;

      UsePack(@".lr-yes { background-color: #003366; } .lr-yes .lr-t { color: #ffffff; }");
      root = Load(&row);
      Expect(@"laid out, nothing is pending", ![root needsTrellisLayout]);
      Expect(@"selected is taken", [row tr_setRoleValue: @"yes" forProp: @"selected"]);
      Expect(@"only its colours change: no layout", ![root needsTrellisLayout]);
      NSColor *c = [[Title(row) textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect(@"...and the title's colour is the new one", [c redComponent] > 0.9 && [c greenComponent] > 0.9);
      [row tr_setRoleValue: @"no" forProp: @"selected"];
      c = [[Title(row) textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      Expect(@"back again: no layout, and the first colour", ![root needsTrellisLayout] && [c redComponent] < 0.9);
      [row tr_setRoleValue: @"Two" forProp: @"title"];
      Expect(@"another text lays out", [root needsTrellisLayout] && [[Title(row) stringValue] isEqualToString: @"Two"]);

      /* A condition that matched at the last layout. */
      root = Load(&row);
      TRBoxView *parent = (TRBoxView *)[row superview];
      [parent addConditionalStyle: @"min-height: 60px" when: @"(max-width: 450px)" forSubview: row];
      [root layoutTrellis];
      Expect(@"narrow: the condition's height", NSHeight([row frame]) == 60);
      [row tr_setRoleValue: @"yes" forProp: @"selected"];
      Expect(@"selected with a condition matched: no layout", ![root needsTrellisLayout]);
      [root setNeedsTrellisLayout];
      [root layoutTrellis];
      Expect(@"...and its height still applies", NSHeight([row frame]) == 60);
      [row tr_setRoleValue: @"no" forProp: @"selected"];
      [root setFrame: NSMakeRect(0, 0, 600, 100)];
      [root layoutTrellisIfNeeded];
      Expect(@"a prop change and then wider: the condition no longer applies", NSHeight([row frame]) < 60);
      [root setNeedsTrellisLayout];
      [root setFrameSize: NSMakeSize(400, 100)];
      [row tr_setRoleValue: @"yes" forProp: @"selected"];
      [root layoutTrellisIfNeeded];
      Expect(@"narrow again as the prop changes: it's laid out and applies", ![root needsTrellisLayout] && NSHeight([row frame]) == 60);

      /* A look that changes what the row measures. */
      UsePack(@".lr-yes { min-height: 44px; } .lr-yes .lr-t { font-size: 21px; }");
      root = Load(&row);
      [row tr_setRoleValue: @"yes" forProp: @"selected"];
      Expect(@"a taller selected row with larger text: a layout is pending", [root needsTrellisLayout]);
      [root layoutTrellisIfNeeded];
      Expect(@"...and it's taller", NSHeight([row frame]) == 44);
      UsePack(@".lr-yes .lr-t { font-size: 21px; }");
      root = Load(&row);
      [row tr_setRoleValue: @"yes" forProp: @"selected"];
      Expect(@"only a larger title: a layout is pending", [root needsTrellisLayout]);

      /* The element's own style, over the pack's look, after a prop too. */
      UsePack(@".lr { align-items: center; } .lr-yes { background-color: #003366; min-height: 40px; }");
      NSError *err = nil;
      root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column><list-row id=\"r\" class=\"msg\" style=\"padding-left: 21px\" no-outlet=\"yes\" title=\"One\" meta=\"9:13\"/></column>"
        @"<style>.msg { align-items: flex-start; } .tall { min-height: 77px; }</style>" name: @"own.trellis" error: &err] owner: nil options: nil error: &err];
      row = (TRBoxView *)[TRLoader viewWithIdentifier: @"r" inView: root];
      [root setFrame: NSMakeRect(0, 0, 400, 100)];
      [root layoutTrellis];
      TRNode *(^node)(void) = ^{ return [(TRBoxView *)[row superview] nodeForSubview: row]; };
      Expect(@"at load: the rule's and the style='s", node().style.alignItems == TRAlignFlexStart && NSMinX([Title(row) frame]) == 21);
      [row tr_setRoleValue: @"yes" forProp: @"selected"];
      [root layoutTrellisIfNeeded];
      Expect(@"after a prop: both stay", node().style.alignItems == TRAlignFlexStart && NSMinX([Title(row) frame]) == 21);
      Expect(@"...with the pack's new look under them", NSHeight([row frame]) == 40);
      [root setTrellisClass: @"tall" enabled: YES forSubview: row];
      [root layoutTrellisIfNeeded];
      Expect(@"a class set afterwards applies", NSHeight([row frame]) == 77);
      [root setTrellisClass: @"tall" enabled: NO forSubview: row];
      [root layoutTrellisIfNeeded];
      Expect(@"...and, taken away, leaves the selected look, not the first one", NSHeight([row frame]) == 40);

      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      printf("ROLEPROPLAYOUT %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
