/* Roles, step 1 (headless; docs/design-roles.md):
   - the active theme's name; the fallback pack has the in-flow roles;
   - each role builds from its props, children fill its slots, an
     element's text is a tag's text;
   - props are Trellis's: unknown or invalid ones are errors, gnome-/
     winui-/mac- ones pass; a reserved role not built yet is an error;
   - an app-registered pack overrides one role, the rest fall through;
     a pack can only define roles (another component is skipped since
     0.14.2); an app can't register a role name;
   - button and field kinds: primary paints, unknown kinds are errors;
   - lint finds nothing wrong in a roles document.
   Prints ROLES OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRIcon.h"
#import "TRWindowHeader.h"
#import "TRSwitch.h"
#import "TRWrapButton.h"
#import "TRTextArea.h"
#import "TRTokenField.h"
#import "TRInspect.h"
#import "TRLint.h"
#import "TRNode.h"
#import "TRStyle.h"
#import "TRSplitView.h"
#import "TRPopover.h"

#import <objc/runtime.h>

/* Stands in for a theme's -setGSThemeStyle: hook (Adwaita, WinUITheme). */
static char kStyleKey;
@interface NSButton (TestThemeStyle)
- (void)setGSThemeStyle:(NSString *)style;
- (NSString *)testThemeStyle;
@end
@implementation NSButton (TestThemeStyle)
- (void)setGSThemeStyle:(NSString *)style { objc_setAssociatedObject(self, &kStyleKey, style, OBJC_ASSOCIATION_COPY_NONATOMIC); }
- (NSString *)testThemeStyle { return objc_getAssociatedObject(self, &kStyleKey); }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: at a scale factor GNUstep's window frames are
   device pixels (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

@interface Owner : NSObject
@property (nonatomic, strong) NSTextField *toField;
@property (nonatomic, copy) NSString *went;
@property (nonatomic) NSInteger view;
@property (nonatomic, copy) NSString *problem;
@property (nonatomic) NSInteger toggles;
@property (nonatomic, weak) id picked;
- (void)relaunch:(id)sender;
@end
@implementation Owner
- (void)relaunch:(id)sender { (void)sender; }
- (void)toggled:(id)sender { (void)sender; self.toggles++; }
- (void)pickRow:(id)sender { self.picked = sender; }
- (void)go:(id)sender { self.went = [sender respondsToSelector: @selector(tr_actionArgument)] ? [sender tr_actionArgument] : @"?"; }
- (void)switchView:(id)sender { self.view = [(NSSegmentedControl *)sender selectedSegment]; }
@end

/* Is a box holding a slot placeholder visible under v? */
static BOOL VisibleSlotHolder(NSView *v)
{
  for (NSView *c in [v subviews])
    {
      if ([v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v isSubviewHidden: c]) continue;
      for (NSView *g in [c subviews])
        if ([[g identifier] hasPrefix: @"trslot-"]) return YES;
      if (VisibleSlotHolder(c)) return YES;
    }
  return NO;
}

static NSButton *FindButton(NSView *v, NSString *title)
{
  if ([v isKindOfClass: [NSButton class]] && [[(NSButton *)v title] isEqualToString: title]) return (NSButton *)v;
  for (NSView *c in [v subviews]) { NSButton *b = FindButton(c, title); if (b) return b; }
  return nil;
}

static NSTextField *FindText(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return (NSTextField *)v;
  for (NSView *c in [v subviews]) { NSTextField *t = FindText(c, text); if (t) return t; }
  return nil;
}

static TRBoxView *Load(NSString *src, id owner, NSError **err)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"roles.trellis" error: err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: err] : nil;
  if (b)
    {
      [b setFrame: NSMakeRect(0, 0, 600, 800)];
      [b layoutTrellis];
    }
  return b;
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

/* The texts of the labels under a view, in order. */
static void Texts(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v isEditable] && [[(NSTextField *)v stringValue] length])
    [out addObject: [(NSTextField *)v stringValue]];
  for (NSView *s in [v subviews]) Texts(s, out);
}
static NSArray *TextsIn(NSView *v) { NSMutableArray *a = [NSMutableArray array]; Texts(v, a); return a; }

static NSString *ErrorText(NSString *src)
{
  NSError *err = nil;
  TRBoxView *b = Load(src, nil, &err);
  return b ? nil : ([err localizedDescription] ?: @"(no message)");
}

static BOOL Contains(NSString *s, NSString *part) { return s != nil && [s rangeOfString: part].location != NSNotFound; }

/* The fallback pack, whatever the theme: on Cocoa ("Aqua") the built-in
   macOS pack is used without asking, and these checks are about the
   fallback's roles (trellis-conformance's 31b8a30 run). Set in the
   volatile argument domain, so no defaults file is written. nil: back to
   what the command line said. */
static NSDictionary *gTRArgsAtStart;
static void PinRolePack(NSString *value)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  if (gTRArgsAtStart == nil) gTRArgsAtStart = [[ud volatileDomainForName: NSArgumentDomain] copy] ?: @{};
  NSMutableDictionary *vol = [gTRArgsAtStart mutableCopy];
  if (value) vol[@"TrellisRolePack"] = value;
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}


int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      NSString *theme = [TRRolePack activeThemeName];
      Expect("the active theme has a name", [theme length] > 0);
      TRRolePack *fb = [TRRolePack fallbackPack];
      NSSet *want = [NSSet setWithObjects: @"tag", @"badge", @"card", @"group", @"empty-state", @"banner",
                                           @"row-list", @"list-row", @"entry-row", @"toast", @"dialog", @"nav-sidebar", @"nav-item", @"kbd", @"code-block", @"switch-row", @"page", @"form-actions", @"person", @"avatar", @"avatar-group", @"disclosure", @"status-mark", nil];
      Expect("the fallback pack has the in-flow roles, toast, dialog and nav, at roles-version 1",
             [fb.roleNames isEqualToSet: want] && fb.rolesVersion == TRRolesVersion);

      Owner *owner = [Owner new];
      NSError *err = nil;
      NSString *src =
        @"<column style=\"padding: 10px; gap: 8px\">\n"
        @"  <banner id=\"bn\" no-outlet=\"yes\" kind=\"warning\" text=\"A new build is ready\">\n"
        @"    <button id=\"relaunch\" no-outlet=\"yes\" kind=\"primary\" action=\"relaunch:\">Relaunch</button>\n"
        @"  </banner>\n"
        @"  <group id=\"grp\" no-outlet=\"yes\" heading=\"Message\" description=\"Who it goes to\">\n"
        @"    <entry-row id=\"er\" no-outlet=\"yes\" label=\"To\"><field id=\"toField\" placeholder=\"Recipients\"/></entry-row>\n"
        @"  </group>\n"
        @"  <row-list id=\"rl\" no-outlet=\"yes\" heading=\"Needs me\" count=\"2\" gnome-style=\"boxed\">\n"
        @"    <list-row id=\"lr\" no-outlet=\"yes\" title=\"Quarterly plan\" subtitle=\"Jordan Lee\" meta=\"11:21\" unread=\"yes\">\n"
        @"      <tag id=\"tg\" no-outlet=\"yes\" slot=\"end\" kind=\"accent\">Reply</tag>\n"
        @"    </list-row>\n"
        @"    <list-row title=\"Team offsite\" winui-density=\"compact\"><badge slot=\"start\" count=\"3\"/></list-row>\n"
        @"  </row-list>\n"
        @"  <card id=\"cd\" no-outlet=\"yes\"><label>Inside the card</label></card>\n"
        @"  <empty-state id=\"es\" no-outlet=\"yes\" title=\"Nothing here\" text=\"Mail you're asked about shows up here.\"/>\n"
        @"</column>";
      TRBoxView *box = Load(src, owner, &err);
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      Expect("a document with every in-flow role loads", box != nil);
      Expect("banner: its text, and the button in its slot",
             [TextsIn(Find(box, @"bn")) containsObject: @"A new build is ready"]
             && [Find(Find(box, @"bn"), @"relaunch") isKindOfClass: [NSButton class]]);
      Expect("group: heading and description", [TextsIn(Find(box, @"grp")) containsObject: @"Message"]
             && [TextsIn(Find(box, @"grp")) containsObject: @"Who it goes to"]);
      {
        NSView *bn = Find(box, @"bn");
        [bn tr_setRoleText: @"The name is taken"];
        Expect("tr_setRoleText: sets a banner's text without knowing its pack", [[bn tr_roleText] isEqualToString: @"The name is taken"]
               && [TextsIn(bn) containsObject: @"The name is taken"]);
        owner.problem = @"Give the app a name";
        TRLoadOptions *lo = [TRLoadOptions new];
        lo.dataContext = owner;
        TRBoxView *bb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><banner id=\"bb\" no-outlet=\"yes\" kind=\"error\" bind=\"problem\"/></column>" name: @"b.trellis" error: NULL]
                                         owner: owner options: lo error: &err];
        Expect("bind= on a banner binds its text", [[Find(bb, @"bb") tr_roleText] isEqualToString: @"Give the app a name"]);
        owner.problem = @"Say who it's for";
        Expect("...and follows the model", [[Find(bb, @"bb") tr_roleText] isEqualToString: @"Say who it's for"]);
      }
      NSView *er = Find(box, @"er");
      Expect("entry-row: the label, and the field (an outlet) inside it",
             [TextsIn(er) containsObject: @"To"] && owner.toField != nil && [owner.toField isDescendantOf: er]);
      Expect("entry-row: its label names the control for assistive tech", [[owner.toField tr_accessibilityLabel] isEqualToString: @"To"]);
      {
        /* A group's rows share a label column; a textarea row looks like a field. */
        TRBoxView *g = Load(@"<column><group id=\"fg\" no-outlet=\"yes\" heading=\"About\">"
                            @"<entry-row label=\"Name\"><field id=\"f1\" no-outlet=\"yes\"/></entry-row>"
                            @"<entry-row label=\"What it does\"><textarea id=\"f2\" no-outlet=\"yes\"/></entry-row>"
                            @"<entry-row label=\"Who\"><field id=\"f3\" no-outlet=\"yes\"/></entry-row>"
                            @"</group></column>", nil, &err);
        [g setFrame: NSMakeRect(0, 0, 500, 300)];
        [g layoutTrellis];
        CGFloat x1 = TestRectIn(g, Find(g, @"f1")).origin.x;
        CGFloat x2 = TestRectIn(g, Find(g, @"f2")).origin.x;
        CGFloat x3 = TestRectIn(g, Find(g, @"f3")).origin.x;
        Expect("group: entry-row fields line up (shared label column)", fabs(x1 - x2) < 1 && fabs(x1 - x3) < 1 && x1 > 20);
        if (!(fabs(x1 - x2) < 1 && fabs(x1 - x3) < 1)) printf("     x: %.0f %.0f %.0f\n", x1, x2, x3);
        Expect("entry-row: a textarea draws as a field", [(TRTextArea *)Find(g, @"f2") drawsFieldBezel]);
        {
          /* A pack's min-width on the label sets the column (fun-themes:
             Gumdrop's 100pt), when it's wider than the widest label. */
          NSError *pe = nil;
          TRRolePack *lp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><style>.lp-label { min-width: 160px; }</style>"
            @"<component name=\"entry-row\"><prop name=\"label\" type=\"string\" default=\"\"/>"
            @"<row class=\"lp-row\"><label id=\"tr-entry-row-label\" class=\"lp-label\">{label}</label>"
            @"<column style=\"flex-grow: 1\"><slot/></column></row></component></components>"
                                                           name: @"label pack" error: &pe];
          if (lp == nil) printf("     label pack: %s\n", [[pe localizedDescription] UTF8String]);
          TRBoxView *g2 = Load(@"<column><group heading=\"About\">"
                               @"<entry-row label=\"Name\"><field id=\"p1\" no-outlet=\"yes\"/></entry-row>"
                               @"<entry-row label=\"Who\"><field id=\"p2\" no-outlet=\"yes\"/></entry-row>"
                               @"</group></column>", nil, &err);
          [g2 setFrame: NSMakeRect(0, 0, 500, 300)];
          [g2 layoutTrellis];
          CGFloat plain = TestRectIn(g2, Find(g2, @"p1")).origin.x;
          [TRRolePack registerPack: lp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *g3 = Load(@"<column><group heading=\"About\">"
                               @"<entry-row label=\"Name\"><field id=\"p1\" no-outlet=\"yes\"/></entry-row>"
                               @"<entry-row label=\"Who\"><field id=\"p2\" no-outlet=\"yes\"/></entry-row>"
                               @"</group></column>", nil, &err);
          [g3 setFrame: NSMakeRect(0, 0, 500, 300)];
          [g3 layoutTrellis];
          CGFloat packed = TestRectIn(g3, Find(g3, @"p1")).origin.x;
          CGFloat packed2 = TestRectIn(g3, Find(g3, @"p2")).origin.x;
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
          Expect("group: a pack's min-width on the entry-row label sets the shared column",
                 packed >= plain + 60 && fabs(packed - packed2) < 1);
          if (!(packed >= plain + 60)) printf("     field x: plain %.0f, with the pack %.0f\n", plain, packed);
        }
        /* layout="inline" is a prop (packs select on it); a stacked title
           (a pack's label above its field) stays out of the shared column. */
        TRRolePack *sp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><component name=\"entry-row\">"
          @"<prop name=\"label\" type=\"string\" default=\"\"/><prop name=\"layout\" type=\"enum\" values=\"stacked, inline\" default=\"stacked\"/>"
          @"<column class=\"t-{layout}\"><label id=\"tr-entry-row-label\">{label}</label><column><slot/></column></column>"
          @"</component></components>" name: @"stacked pack" error: &err];
        [TRRolePack registerPack: sp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *sg = Load(@"<column><group><entry-row id=\"er1\" no-outlet=\"yes\" label=\"A\" layout=\"inline\"><field id=\"s1\" no-outlet=\"yes\"/></entry-row>"
                             @"<entry-row label=\"A much longer label\"><field id=\"s2\" no-outlet=\"yes\"/></entry-row></group></column>", nil, &err);
        [sg setFrame: NSMakeRect(0, 0, 500, 300)];
        [sg layoutTrellis];
        NSView *shortLabel = Find(Find(sg, @"er1"), @"tr-entry-row-label");
        TRValue mw = [(TRBoxView *)[shortLabel superview] nodeForSubview: shortLabel].style.minWidth;
        Expect("layout= loads; stacked labels (above the field) get no shared-column min-width",
               sg != nil && shortLabel != nil && mw.unit != TRUnitPoint);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }
      {
        /* entry-row help= and invalid=, and bind-invalid=. */
        owner.problem = @"";
        TRLoadOptions *lo = [TRLoadOptions new];
        lo.dataContext = owner;
        TRBoxView *eb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><entry-row id=\"h1\" no-outlet=\"yes\" label=\"Name\" help=\"Letters only\" bind-invalid=\"problem\"><field no-outlet=\"yes\"/></entry-row>"
          @"<entry-row id=\"h2\" no-outlet=\"yes\" label=\"Plain\"><field no-outlet=\"yes\"/></entry-row>"
          @"<entry-row id=\"h3\" no-outlet=\"yes\" label=\"Static\" invalid=\"Taken\"><field no-outlet=\"yes\"/></entry-row></column>"
                                                                                   name: @"h.trellis" error: NULL]
                                         owner: owner options: lo error: &err];
        NSView *h1 = Find(eb, @"h1"), *h2 = Find(eb, @"h2"), *h3 = Find(eb, @"h3");
        NSTextField *help1 = (NSTextField *)Find(h1, @"tr-entry-row-help");
        NSTextField *help2 = (NSTextField *)Find(h2, @"tr-entry-row-help");
        NSTextField *help3 = (NSTextField *)Find(h3, @"tr-entry-row-help");
        TRBoxView *(^Sup)(NSView *) = ^TRBoxView *(NSView *v) { return (TRBoxView *)[v superview]; };
        NSString *(^Col)(NSView *) = ^NSString *(NSView *v) { return [Sup(v) nodeForSubview: v].style.otherDeclarations[@"color"]; };
        Expect("entry-row help=: shown under the field; no help: the line is hidden",
               [[help1 stringValue] isEqualToString: @"Letters only"] && ![Sup(help1) isSubviewHidden: help1]
               && [Sup(help2) isSubviewHidden: help2]);
        Expect("entry-row invalid=: the message in the error colour, and the label too",
               [[help3 stringValue] isEqualToString: @"Taken"] && [Col(help3) isEqualToString: @"-tr-error"]
               && [Col(Find(h3, @"tr-entry-row-label")) isEqualToString: @"-tr-error"]);
        owner.problem = @"Letters only, please";
        Expect("bind-invalid=: a message from the model puts the row in error",
               [[help1 stringValue] isEqualToString: @"Letters only, please"] && [Col(help1) isEqualToString: @"-tr-error"]
               && [[h1 tr_entryRowInvalid] isEqualToString: @"Letters only, please"]);
        owner.problem = @"";
        Expect("...and clearing it brings the help and its colour back",
               [[help1 stringValue] isEqualToString: @"Letters only"] && ![Col(help1) isEqualToString: @"-tr-error"]
               && [h1 tr_entryRowInvalid] == nil);
        /* list-row: an end control takes the row's title as its name; an end field gets a width. */
        TRBoxView *lb = Load(@"<column><group><list-row title=\"Who it's for\"><field id=\"lf\" no-outlet=\"yes\" slot=\"end\"/></list-row>"
                             @"<list-row title=\"Web server\"><checkbox id=\"lc\" no-outlet=\"yes\" slot=\"end\"/></list-row></group></column>", nil, &err);
        [lb setFrame: NSMakeRect(0, 0, 500, 200)];
        [lb layoutTrellis];
        Expect("list-row: end controls are named by the row's title",
               [[Find(lb, @"lf") tr_accessibilityLabel] isEqualToString: @"Who it's for"]
               && [[Find(lb, @"lc") tr_accessibilityLabel] isEqualToString: @"Web server"]);
        Expect("list-row: an end field gets a usable width", NSWidth([Find(lb, @"lf") frame]) >= 80);
      }
      {
        /* Focus-within and bare entry fields, from a pack's kinds. */
        TRRolePack *fp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\">"
          @"<kind element=\"entry-row\" name=\"focus\">background-color: #ff0000</kind>"
          @"<kind element=\"entry-field\" name=\"default\">-tr-bordered: no</kind></components>"
                                                         name: @"focus pack" error: NULL];
        [TRRolePack registerPack: fp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *fb = Load(@"<column><entry-row id=\"frow\" no-outlet=\"yes\" label=\"Name\"><field id=\"ff\" no-outlet=\"yes\"/></entry-row>"
                             @"<field id=\"other\" no-outlet=\"yes\"/></column>", nil, &err);
        NSWindow *fw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [fw setReleasedWhenClosed: NO];
        [fw setContentView: fb];
        [fw orderFront: nil];
        TRBoxView *frow = (TRBoxView *)Find(fb, @"frow");
        NSTextField *ff = (NSTextField *)Find(fb, @"ff");
        Expect("entry-field kind -tr-bordered: no: the row's field draws bare", ![ff isBezeled] && ![ff drawsBackground]);
        Expect("...a field outside entry-rows keeps its bezel", [(NSTextField *)Find(fb, @"other") isBezeled]);
        [fw makeFirstResponder: ff];
        TRUpdateFocusWithin(fw);
        [fb layoutTrellisIfNeeded];
        NSString *bgOn = frow.node.style.otherDeclarations[@"background-color"];
        [fw makeFirstResponder: Find(fb, @"other")];
        TRUpdateFocusWithin(fw);
        [fb layoutTrellisIfNeeded];
        NSString *bgOff = frow.node.style.otherDeclarations[@"background-color"];
        Expect("focus-within: the pack's focus CSS while the row's field has focus, and not after",
               [bgOn isEqualToString: @"#ff0000"] && ![bgOff isEqualToString: @"#ff0000"]);
        if (!([bgOn isEqualToString: @"#ff0000"] && ![bgOff isEqualToString: @"#ff0000"]))
          printf("     on=%s off=%s fr=%s\n", [bgOn UTF8String], [bgOff UTF8String], [NSStringFromClass([[fw firstResponder] class]) UTF8String]);
        TRBoxView *tab = Load(@"<column><entry-row label=\"What\"><textarea id=\"bt\" no-outlet=\"yes\"/></entry-row></column>", nil, &err);
        TRTextArea *bt = (TRTextArea *)Find(tab, @"bt");
        Expect("bare entry-field: a textarea drops its bezel and starts its text where a bare field does",
               ![bt drawsFieldBezel] && [bt bareFieldInset] && [[bt textContainer] lineFragmentPadding] <= 2);
        /* adwaita: the stock gallery's entry rows have fields with no id;
           those drew boxed inside the row. */
        TRBoxView *nb = Load(@"<column><entry-row label=\"Name\" help=\"Shown to others\"><field placeholder=\"Jordan Lee\"/></entry-row>"
                             @"<entry-row label=\"Tags\"><tokens/></entry-row></column>", nil, &err);
        NSMutableArray *rowFields = [NSMutableArray array];
        NSMutableArray *walk = [NSMutableArray arrayWithObject: nb];
        while ([walk count])
          {
            NSView *w = [walk lastObject];
            [walk removeLastObject];
            if ([w isKindOfClass: [NSTextField class]] && [(NSTextField *)w isEditable]) [rowFields addObject: w];
            [walk addObjectsFromArray: [w subviews]];
          }
        BOOL allBare = [rowFields count] >= 2;
        for (NSTextField *tf in rowFields) allBare = allBare && ![tf isBezeled] && ![tf drawsBackground];
        printf("     editable fields in id-less entry rows: %lu\n", (unsigned long)[rowFields count]);
        Expect("bare entry-field: a <field> or <tokens> with no id draws bare too", allBare);
        {
          /* {context}: the role a role sits in (adwaita: a group row with
             a chevron, a row-list row without; a banner in a page). */
          TRRolePack *cp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\">"
            @"<component name=\"list-row\"><prop name=\"title\"/><column class=\"in-{context}\"><label>{title}</label><label class=\"ctx\">{context}</label></column></component>"
            @"<component name=\"banner\"><prop name=\"text\"/><column><label class=\"ctx\">{context}</label></column></component>"
            @"<style>.in-group { background-color: #ff0000 }</style></components>"
                                                           name: @"context pack" error: &err];
          if (cp == nil) printf("     context pack: %s\n", [[err localizedDescription] UTF8String]);
          [TRRolePack registerPack: cp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *cb = Load(@"<column><group heading=\"G\"><list-row title=\"In group\"/></group>"
                               @"<row-list heading=\"L\"><list-row title=\"In list\"/></row-list>"
                               @"<list-row title=\"Alone\"/><page><banner text=\"B\"/></page></column>", nil, &err);
          NSMutableArray *ctxs = [NSMutableArray array];
          NSMutableArray *walk2 = [NSMutableArray arrayWithObject: cb ?: [NSView new]];
          while ([walk2 count])
            {
              NSView *w = [walk2 firstObject];
              [walk2 removeObjectAtIndex: 0];
              if ([w isKindOfClass: [NSTextField class]])
                {
                  NSString *sv = [(NSTextField *)w stringValue];
                  if ([sv isEqualToString: @"group"] || [sv isEqualToString: @"row-list"] || [sv isEqualToString: @"none"] || [sv isEqualToString: @"page"])
                    [ctxs addObject: sv];
                }
              [walk2 addObjectsFromArray: [w subviews]];
            }
          printf("     contexts: %s\n", [[ctxs componentsJoinedByString: @" "] UTF8String]);
          Expect("{context}: a list-row in a group, one in a row-list, one alone, a banner in a page",
                 [ctxs containsObject: @"group"] && [ctxs containsObject: @"row-list"]
                 && [ctxs containsObject: @"none"] && [ctxs containsObject: @"page"]);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        }
        {
          /* <kind element="split-pane" name="content"> (winuitheme: Windows
             11's content layer): the panes beside a sidebar take it; a
             nested split is wrapped in a box that carries it; without the
             kind nothing changes. */
          NSString *doc3 = @"<column style=\"width: 600px; height: 300px\"><split kind=\"sidebar\">"
                           @"<column id=\"side\" no-outlet=\"yes\"><label>Nav</label></column>"
                           @"<split id=\"inner\" no-outlet=\"yes\" kind=\"inspector\"><column id=\"list\" no-outlet=\"yes\"><label>List</label></column>"
                           @"<column id=\"insp\" no-outlet=\"yes\"><label>Info</label></column></split></split>"
                           @"<split kind=\"sidebar\"><column no-outlet=\"yes\"><label>Nav</label></column>"
                           @"<column id=\"main\" no-outlet=\"yes\"><label>Main</label></column></split></column>";
          TRBoxView *cb0 = Load(doc3, nil, &err);
          TRRolePack *cp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><kind element=\"split-pane\" name=\"content\">background-color: #ff0000; border-top-left-radius: 8px</kind></components>"
                                                           name: @"content pack" error: &err];
          [TRRolePack registerPack: cp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *cb1 = Load(doc3, nil, &err);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
          NSString *(^BG)(NSView *) = ^NSString *(NSView *v) {
            return [v isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)v).node.style.otherDeclarations[@"background-color"] : nil;
          };
          NSView *inner0 = Find(cb0, @"inner"), *inner1 = Find(cb1, @"inner");
          NSView *main0 = Find(cb0, @"main"), *main1 = Find(cb1, @"main");
          printf("     content pane: nested split's parent %s (bg %s); box pane bg %s; side bg %s\n",
                 [NSStringFromClass([[inner1 superview] class]) UTF8String], [BG([inner1 superview]) ?: @"-" UTF8String],
                 [BG(main1) ?: @"-" UTF8String], [BG(Find(cb1, @"side")) ?: @"-" UTF8String]);
          Expect("split-pane kind \"content\": the panes beside a sidebar take it (a nested split in a box), the sidebar doesn't",
                 [BG([inner1 superview]) isEqualToString: @"#ff0000"] && [BG(main1) isEqualToString: @"#ff0000"]
                 && ![BG(Find(cb1, @"side")) isEqualToString: @"#ff0000"]
                 && ![BG(Find(cb1, @"list")) isEqualToString: @"#ff0000"] && ![BG(Find(cb1, @"insp")) isEqualToString: @"#ff0000"]);
          Expect("...and without the kind, nothing is wrapped or painted",
                 ![[inner0 superview] isKindOfClass: [TRBoxView class]] && BG(main0) == nil);
        }
        {
          /* <kind element="popup" name="row">: a pop-up at a list-row's
             end takes it (adwaita: AdwComboRow), one elsewhere doesn't. */
          NSString *doc2 = @"<column style=\"width: 400px\"><list-row title=\"Style\"><popup slot=\"end\" items=\"System, Light, Dark\"/></list-row>"
                           @"<popup id=\"free\" no-outlet=\"yes\" items=\"A, B\"/></column>";
          TRBoxView *pb0 = Load(doc2, nil, &err);
          [pb0 setFrame: NSMakeRect(0, 0, 400, 200)];
          [pb0 layoutTrellis];
          TRRolePack *pp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><kind element=\"popup\" name=\"row\">margin-right: 30px</kind></components>"
                                                           name: @"popup pack" error: &err];
          [TRRolePack registerPack: pp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *pb1 = Load(doc2, nil, &err);
          [pb1 setFrame: NSMakeRect(0, 0, 400, 200)];
          [pb1 layoutTrellis];
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
          NSPopUpButton *(^RowPopup)(TRBoxView *) = ^NSPopUpButton *(TRBoxView *root) {
            NSMutableArray *w3 = [NSMutableArray arrayWithObject: root];
            while ([w3 count])
              {
                NSView *x = [w3 firstObject];
                [w3 removeObjectAtIndex: 0];
                if ([x isKindOfClass: [NSPopUpButton class]] && ![[x identifier] isEqualToString: @"free"]) return (NSPopUpButton *)x;
                [w3 addObjectsFromArray: [x subviews]];
              }
            return nil;
          };
          NSPopUpButton *p0 = RowPopup(pb0), *p1 = RowPopup(pb1);
          /* Frames added up by hand: libs-gui 0.32.0's -convertRect:fromView:
             is wrong for views outside a window (it gave 74 for both). */
          CGFloat (^EndIn)(NSView *, NSView *) = ^CGFloat (NSView *v, NSView *root) {
            CGFloat x = NSWidth([v frame]);
            for (; v && v != root; v = [v superview]) x += NSMinX([v frame]);
            return x;
          };
          CGFloat e0 = EndIn(p0, pb0), e1 = EndIn(p1, pb1);
          CGFloat f0 = NSMinX([(NSView *)Find(pb0, @"free") frame]), f1 = NSMinX([(NSView *)Find(pb1, @"free") frame]);
          printf("     row pop-up ends at %.0f, with the kind %.0f; free pop-up at %.0f, %.0f\n", e0, e1, f0, f1);
          Expect("popup kind \"row\": a pop-up at a list-row's end takes the pack's CSS, a free one doesn't",
                 p0 != nil && p1 != nil && fabs((e0 - e1) - 30) < 1 && fabs(f0 - f1) < 0.5);
        }
        NSTextField *helpLabel = (NSTextField *)Find(nb, @"tr-entry-row-help");
        Expect("...and the row's help line is left alone", helpLabel == nil || ![helpLabel isEditable]);
        [fw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }
      {
        /* Empty template parts take no space: an unnamed empty label (a group
           with no description), an empty slot (a list-row with no start). */
        TRBoxView *eg = Load(@"<column><group id=\"g0\" no-outlet=\"yes\" heading=\"Setup\">"
                             @"<entry-row label=\"Name\"><field id=\"en\" no-outlet=\"yes\"/></entry-row>"
                             @"<list-row id=\"lr\" no-outlet=\"yes\" title=\"Web server\"/></group></column>", nil, &err);
        [eg setFrame: NSMakeRect(0, 0, 460, 300)];
        [eg layoutTrellis];
        __block int visibleEmpty = 0;
        __block void (^walk)(NSView *);
        __block __weak void (^weakWalk)(NSView *);
        walk = ^(NSView *v) {
          for (NSView *c in [v subviews])
            {
              BOOL hidden = [v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v isSubviewHidden: c];
              if (hidden) continue;
              if ([c isKindOfClass: [NSTextField class]] && ![(NSTextField *)c isEditable] && [[(NSTextField *)c stringValue] length] == 0
                  && [c identifier] == nil) visibleEmpty++;
              weakWalk(c);
            }
        };
        weakWalk = walk;
        walk(Find(eg, @"g0"));
        Expect("a group with no description shows no empty label", visibleEmpty == 0);
        TRBoxView *eg2 = Load(@"<column><group id=\"g9\" no-outlet=\"yes\" heading=\"Nothing yet\"/></column>", nil, &err);
        BOOL bodyShown = VisibleSlotHolder(Find(eg2, @"g9"));
        Expect("a group with no rows hides its (bordered) body", !bodyShown);
        /* Character references decode in text and attributes. */
        TRBoxView *cr = Load(@"<column><label id=\"c1\" no-outlet=\"yes\">&#x2713; A &amp; B &#10003;&lt;</label>"
                             @"<entry-row id=\"c2\" no-outlet=\"yes\" label=\"N\" status=\"&#x2713; Available\"><field no-outlet=\"yes\"/></entry-row></column>", nil, &err);
        NSString *want1 = [NSString stringWithFormat: @"%C A & B %C<", (unichar)0x2713, (unichar)0x2713];
        NSString *want2 = [NSString stringWithFormat: @"%C Available", (unichar)0x2713];
        {
          /* <switch> and <switch-row>: state, binding, size, and the whole row toggling it. */
          owner.problem = @"";
          TRLoadOptions *so = [TRLoadOptions new];
          so.dataContext = owner;
          TRBoxView *swb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
            @"<column><switch-row id=\"sr\" no-outlet=\"yes\" title=\"Web server\" subtitle=\"An API\">"
            @"<switch id=\"sw\" no-outlet=\"yes\" state=\"yes\" action=\"toggled:\"/></switch-row>"
            @"<switch id=\"sb\" no-outlet=\"yes\" bind=\"problem\" a11y-label=\"Bound\"/></column>" name: @"sw.trellis" error: NULL]
                                           owner: owner options: so error: &err];
          NSWindow *sww = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: NO];
          [sww setReleasedWhenClosed: NO];
          [sww setContentView: swb];
          [swb setFrame: NSMakeRect(0, 0, 400, 200)];
          [swb layoutTrellis];
          TRSwitch *sw = (TRSwitch *)Find(swb, @"sw"), *sbound = (TRSwitch *)Find(swb, @"sb");
          Expect("<switch state=yes>: a TRSwitch, on, measured at a usable size",
                 [sw isKindOfClass: [TRSwitch class]] && sw.on && NSWidth([sw frame]) >= 30 && NSHeight([sw frame]) >= 16);
          Expect("switch-row: its title names the switch", [[sw tr_accessibilityLabel] isEqualToString: @"Web server"]);
          Expect("a new switch is enabled (libs-gui 0.32 starts NSSwitch disabled)", [sw isEnabled]);
          NSView *stl = Find(Find(swb, @"sr"), @"tr-switch-row-state");
          Expect("switch-row: no pack On/Off text: the state label is hidden",
                 stl != nil && [(TRBoxView *)[stl superview] isSubviewHidden: stl]);
          owner.toggles = 0;
          TRBoxView *sr = (TRBoxView *)Find(swb, @"sr");
          NSTextField *title = FindText(sr, @"Web server");
          NSPoint inTitle = [sr convertPoint: NSMakePoint(NSMidX([title bounds]), NSMidY([title bounds])) fromView: title];
          NSView *hit = [sr hitTest: [[sr superview] convertPoint: inTitle fromView: sr]];
          NSPoint winPt = [sr convertPoint: inTitle toView: nil];
          NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: winPt modifierFlags: 0 timestamp: 0
                                         windowNumber: [sww windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
          NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: winPt modifierFlags: 0 timestamp: 0
                                       windowNumber: [sww windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0];
          [hit mouseDown: down];
          [hit mouseUp: up];
          Expect("switch-row: a click on the title goes to the row, which toggles the switch and sends its action",
                 hit == sr && !sw.on && owner.toggles == 1);
          Expect("<switch bind=>: follows a boolean (empty string: off)", !sbound.on);
          owner.problem = @"yes";
          Expect("...and turns on with a truthy value", sbound.on);
          owner.problem = @"";
          [sww close];

          /* <list-row action=>: the whole row activates, the row as sender;
             a control in it keeps its click. icon= at the start. */
          {
            TRBoxView *lb = Load(@"<column><row-list heading=\"Options\">"
                                 @"<list-row id=\"lr\" no-outlet=\"yes\" title=\"Ship Thursday\" subtitle=\"Tag and build\" icon=\"search\" action=\"pickRow:\">"
                                 @"<button id=\"lrb\" no-outlet=\"yes\" slot=\"end\" action=\"toggled:\">Edit</button></list-row>"
                                 @"</row-list></column>", owner, &err);
            if (lb == nil) printf("     list-row load: %s\n", [[err localizedDescription] UTF8String]);
            NSWindow *lw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 480, 200) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: YES];
            [lw setReleasedWhenClosed: NO];
            [lw setContentView: lb];
            [lb layoutTrellis];
            TRBoxView *lr = (TRBoxView *)Find(lb, @"lr");
            NSView *lrRoot = [[lr subviews] count] == 1 && [[lr subviews][0] isKindOfClass: [TRBoxView class]] ? [lr subviews][0] : lr;
            NSTextField *lt = FindText(lr, @"Ship Thursday");
            NSPoint inT = [lt convertPoint: NSMakePoint(NSMidX([lt bounds]), NSMidY([lt bounds])) toView: nil];
            NSView *lhit = [[lw contentView] hitTest: [[[lw contentView] superview] convertPoint: inT fromView: nil]];
            owner.picked = nil;
            [lhit mouseDown: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: inT modifierFlags: 0 timestamp: 0
                                            windowNumber: [lw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
            [lhit mouseUp: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: inT modifierFlags: 0 timestamp: 0
                                          windowNumber: [lw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0]];
            Expect("list-row action=: a click on its title activates the row, the row as sender",
                   owner.picked != nil && (owner.picked == lr || owner.picked == lrRoot || [lr isDescendantOf: owner.picked] || [(NSView *)owner.picked isDescendantOf: lr]));
            NSButton *lrb = (NSButton *)Find(lb, @"lrb");
            NSPoint inB = [lrb convertPoint: NSMakePoint(NSMidX([lrb bounds]), NSMidY([lrb bounds])) toView: nil];
            Expect("...and its own button keeps its click", [[lw contentView] hitTest: [[[lw contentView] superview] convertPoint: inB fromView: nil]] == lrb);
            NSMutableArray *stack = [NSMutableArray arrayWithObject: lr];
            BOOL hasIcon = NO;
            while ([stack count])
              {
                NSView *x = [stack lastObject];
                [stack removeLastObject];
                if ([NSStringFromClass([x class]) rangeOfString: @"Icon"].location != NSNotFound && ![x isHidden] && NSWidth([x frame]) > 4) hasIcon = YES;
                [stack addObjectsFromArray: [x subviews]];
              }
            Expect("list-row icon=: an icon at the start", hasIcon);
            /* Keyboard (0.13.1): the action row is a Tab stop before its own
               controls; Return and Space activate it; focus on it turns on
               its focus-within state (the pack's focus ring). */
            {
              TRBoxView *ar = [lr acceptsFirstResponder] ? lr : ([lrRoot acceptsFirstResponder] ? (TRBoxView *)lrRoot : nil);
              [lb recalculateTrellisKeyViewLoop];
              NSEvent *(^key)(NSString *) = ^NSEvent *(NSString *c) {
                return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                    windowNumber: [lw windowNumber] context: nil characters: c charactersIgnoringModifiers: c
                                       isARepeat: NO keyCode: 0];
              };
              owner.picked = nil;
              [ar keyDown: key(@"\r")];
              BOOL byReturn = owner.picked != nil;
              owner.picked = nil;
              [ar keyDown: key(@" ")];
              BOOL bySpace = owner.picked != nil;
              owner.picked = nil;
              [ar keyDown: key(@"x")];
              BOOL notByX = owner.picked == nil;
              [lw makeFirstResponder: ar];
              [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
              TRBoxView *ringRoot = [ar.node hasTrellisState: @"focus-within"] ? ar : nil;
              for (NSView *x = ar; ringRoot == nil && x != nil; x = [x superview])
                if ([x isKindOfClass: [TRBoxView class]] && [((TRBoxView *)x).node hasTrellisState: @"focus-within"]) ringRoot = (TRBoxView *)x;
              printf("     action row %s; next key view %s\n", ar ? "focusable" : "NOT focusable", [NSStringFromClass([[ar nextKeyView] class]) UTF8String]);
              Expect("list-row action=: the row takes focus, a Tab stop before its own button",
                     ar != nil && [ar nextKeyView] == Find(lb, @"lrb"));
              Expect("...Return and Space activate it (a letter doesn't)", byReturn && bySpace && notByX);
              Expect("...and focus on the row turns on its focus ring state", ringRoot != nil && [lw firstResponder] == ar);
              /* The only row is first and last: the ring follows the boxed
                 list's corners (adwaita's note; its pack does the same). */
              NSDictionary *rd = ringRoot.node.style.otherDeclarations;
              printf("     row corners: %s %s %s %s (all: %s)\n", [[rd[@"border-top-left-radius"] description] UTF8String],
                     [[rd[@"border-top-right-radius"] description] UTF8String], [[rd[@"border-bottom-right-radius"] description] UTF8String],
                     [[rd[@"border-bottom-left-radius"] description] UTF8String], [[rd[@"border-radius"] description] UTF8String]);
              /* Per corner (the fallback pack's end rows) or all four (the
                 macOS pack rounds every row of its inset list). */
              CGFloat (^corner)(NSString *) = ^CGFloat (NSString *k) { return [(rd[k] ?: rd[@"border-radius"]) doubleValue]; };
              Expect("...and the pack rounds a boxed list's end rows, so the ring follows its corners",
                     corner(@"border-top-left-radius") > 0 && corner(@"border-top-right-radius") > 0
                     && corner(@"border-bottom-left-radius") > 0 && corner(@"border-bottom-right-radius") > 0);
            }
            NSError *le = nil;
            Expect("list-row action= naming a missing method is a load error",
                   Load(@"<column><row-list><list-row title=\"x\" action=\"nope:\"/></row-list></column>", owner, &le) == nil
                   && Contains([le localizedDescription], @"does not implement"));
            [lw setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
            [lw close];
          }
          /* Lint catches what the loader rejects: a role's unknown prop, an
             unknown label kind (the loader now rejects that too). */
          {
            NSError *lerr = nil;
            TRMarkupDocument *ld = [TRMarkupDocument documentWithString:
              @"<column><row-list><list-row title=\"x\" bogus=\"1\"/></row-list><label kind=\"body\">Hi</label><label kind=\"caption\">ok</label></column>"
              name: @"l.trellis" error: &lerr];
            NSUInteger propErr = 0, kindErr = 0;
            for (NSDictionary *f in TRRolesFindings(ld))
              {
                if ([f[@"message"] rangeOfString: @"unknown prop \"bogus\""].location != NSNotFound) propErr++;
                if ([f[@"message"] rangeOfString: @"<label kind=\"body\">"].location != NSNotFound) kindErr++;
              }
            Expect("roles lint: a role's unknown prop and an unknown label kind are errors (caption is fine)", propErr == 1 && kindErr == 1);
            {
              TRBoxView *lk = Load(@"<column><label id=\"ch\" kind=\"caption-heading\">MON</label><label id=\"dm\" kind=\"dim\">Free</label><label id=\"pl\">Free</label></column>", nil, &err);
              NSTextField *ch = (NSTextField *)Find(lk, @"ch"), *dm = (NSTextField *)Find(lk, @"dm"), *pl = (NSTextField *)Find(lk, @"pl");
              Expect("label kinds caption-heading (small, bold) and dim (muted) load with the fallback pack",
                     lk != nil && [[ch font] pointSize] < [[pl font] pointSize]
                     && ([[NSFontManager sharedFontManager] traitsOfFont: [ch font]] & NSBoldFontMask)
                     && ![[dm textColor] isEqual: [pl textColor]]);
              /* ...and dim is a different colour, not the same one twice
                 (the default theme's secondaryLabelColor is black). */
              NSColor *dr = [[dm textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
              NSColor *pr = [[pl textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
              CGFloat dd = dr && pr ? fabs([dr redComponent] - [pr redComponent]) + fabs([dr greenComponent] - [pr greenComponent])
                                      + fabs([dr blueComponent] - [pr blueComponent]) + fabs([dr alphaComponent] - [pr alphaComponent]) : 0;
              Expect("a dim label's colour differs from the text colour under any theme (GrayText isn't the text colour)", dd > 0.15);
              if (dd <= 0.15) printf("     dim %s, plain %s\n", [[dr description] UTF8String], [[pr description] UTF8String]);
            }
            Expect("the loader rejects an unknown label kind", Contains(ErrorText(@"<column><label kind=\"body\">Hi</label></column>"), @"body-strong"));
            {
              /* The fallback pack's empty state (Gumdrop, the plain theme):
                 a 48pt icon as a status page's, 24pt when compact; it was
                 32pt and the glyph drew at about 18pt (gallery sweep).
                 Over the fallback alone: on Cocoa the macOS pack is used
                 without asking, and its icon is 40pt (checked with that
                 pack below; trellis-conformance's 14338 run). */
              PinRolePack(@"none");
              TRBoxView *eb = Load(@"<column style=\"width: 600px; height: 400px\"><empty-state id=\"es\" no-outlet=\"yes\" icon=\"search\" title=\"Nothing\"/>"
                                   @"<empty-state id=\"ec\" no-outlet=\"yes\" compact=\"yes\" icon=\"search\" title=\"Nothing\"/></column>", nil, &err);
              [eb setFrame: NSMakeRect(0, 0, 600, 400)];
              [eb layoutTrellis];
              NSView *es = Find(eb, @"es"), *ec = Find(eb, @"ec");
              NSView *ei = [[es subviews] firstObject], *ci = [[ec subviews] firstObject];
              Expect("the fallback pack's empty state: a 48pt icon, 24pt when compact",
                     ei && NSWidth([ei frame]) == 48 && NSHeight([ei frame]) == 48
                     && ci && NSWidth([ci frame]) == 24 && NSHeight([ci frame]) == 24);
              if (ei && ci) printf("     empty-state icon %s, compact %s\n", [NSStringFromRect([ei frame]) UTF8String], [NSStringFromRect([ci frame]) UTF8String]);
              PinRolePack(nil);
            }
            TRBoxView *txb = Load(@"<column style=\"width: 300px\"><text id=\"tc\" no-outlet=\"yes\" kind=\"caption\">Small print</text>"
                                  @"<text id=\"tb\" no-outlet=\"yes\">Body</text></column>", nil, &err);
            Expect("<text> takes the label kinds (caption: smaller than body)",
                   [[(NSTextField *)Find(txb, @"tc") font] pointSize] < [[(NSTextField *)Find(txb, @"tb") font] pointSize]);
            Expect("...and refuses an unknown one", Contains(ErrorText(@"<column><text kind=\"body\">Hi</text></column>"), @"<text kind"));
          }
          /* A pack's own --tr-* token is in scope while its components
             are checked (fun-themes' Gumdrop pack: --tr-gumdrop-info). */
          {
            NSError *te = nil;
            TRRolePack *tp = [TRRolePack packWithComponentsString:
              @"<components roles-version=\"1\"><theme-tokens>--tr-gumdrop-info: #e9f2ff</theme-tokens>"
              @"<style>.sample { background-color: var(--tr-gumdrop-info); }</style>"
              @"<component name=\"card\"><column class=\"sample\"><slot/></column></component></components>"
                                                             name: @"own-token pack" error: &te];
            if (tp == nil) printf("     own-token pack: %s\n", [[te localizedDescription] UTF8String]);
            Expect("a pack's own --tr-* token resolves inside its components", tp != nil);
            Expect("...and stays out of scope for other documents",
                   [TRMarkupDocument builtinCustomProperties][@"--tr-gumdrop-info"] == nil);
            Expect("no theme pack failed to load here", [TRRolePack packLoadError] == nil);
          }
          /* <theme-tokens> takes CSS comments, as <style> does (cromatic-theme:
             a generated-by comment before the first token lost that token). */
          {
            NSError *ce = nil;
            TRRolePack *cp = [TRRolePack packWithComponentsString:
              @"<components roles-version=\"1\"><theme-tokens>\n/* generated by a made-up tool */\n"
              @"--tr-accent: #195D6C;\n--tr-radius: /* inline */ 6px; /* trailing */</theme-tokens>"
              @"<style>.c { background-color: var(--tr-accent); }</style>"
              @"<component name=\"card\"><column class=\"c\"><slot/></column></component></components>"
                                                             name: @"commented-token pack" error: &ce];
            if (cp == nil) printf("     commented-token pack: %s\n", [[ce localizedDescription] UTF8String]);
            printf("     commented tokens: %s\n", [[[cp themeTokens] description] UTF8String]);
            Expect("a comment in <theme-tokens> doesn't eat the token after it",
                   [[cp themeTokens][@"--tr-accent"] isEqualToString: @"#195D6C"]);
            Expect("...nor the value it sits in", [[cp themeTokens][@"--tr-radius"] isEqualToString: @"6px"]);
            Expect("...and the pack loads", cp != nil);
            Expect("...and only those two are set", [[cp themeTokens] count] == 2);
          }
          /* Built-in packs: NeXT loads, implements every role the fallback
             does (nothing falls through), and the TrellisRolePack default
             turns it on for the plain GNUstep theme only. */
          {
            Expect("the built-in packs include NeXT", [[TRRolePack builtinPackNames] containsObject: @"NeXT"]);
            TRRolePack *nx = [TRRolePack builtinPackNamed: @"NeXT"];
            Expect("the NeXT pack loads", nx != nil);
            NSMutableSet *missing = [[[TRRolePack fallbackPack] roleNames] mutableCopy];
            [missing minusSet: [nx roleNames] ?: [NSSet set]];
            Expect("the NeXT pack implements every role the fallback does", nx != nil && [missing count] == 0);
            if ([missing count]) printf("     NeXT lacks: %s\n", [[[missing allObjects] componentsJoinedByString: @", "] UTF8String]);
            Expect("an unknown built-in pack is nil", [TRRolePack builtinPackNamed: @"Nope"] == nil);
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
            NSDictionary *saved = [vol copy];
            vol[@"TrellisRolePack"] = @"NeXT";
            [ud removeVolatileDomainForName: NSArgumentDomain];
            [ud setVolatileDomain: vol forName: NSArgumentDomain];
            BOOL inPlain = [[TRRolePack packsForTheme: @"GNUstep"] containsObject: nx];
            BOOL inOther = [[TRRolePack packsForTheme: @"Adwaita"] containsObject: nx];
            [ud removeVolatileDomainForName: NSArgumentDomain];
            [ud setVolatileDomain: saved forName: NSArgumentDomain];
            Expect("TrellisRolePack=NeXT: used for the plain GNUstep theme, not for another theme", inPlain && !inOther);
            Expect("...and only while the default is set", ![[TRRolePack packsForTheme: @"GNUstep"] containsObject: nx]);
          }
          /* The macOS pack: built in, used for "Aqua" (Cocoa) without
             asking, before the fallback; TrellisRolePack=none turns it
             off. AppKit draws its buttons (empty kinds), and every role
             it leaves to the fallback is declared as left on purpose. */
          {
            TRRolePack *mac = [TRRolePack builtinPackNamed: @"macOS"];
            Expect("the macOS pack is built in and loads", mac != nil && [[TRRolePack builtinPackNames] containsObject: @"macOS"]);
            Expect("Aqua's own built-in pack is macOS; other themes have none",
                   [[TRRolePack builtinPackNameForTheme: @"Aqua"] isEqual: @"macOS"]
                   && [TRRolePack builtinPackNameForTheme: @"GNUstep"] == nil
                   && [TRRolePack builtinPackNameForTheme: @"Adwaita"] == nil);
            NSArray *aqua = [TRRolePack packsForTheme: @"Aqua"];
            Expect("packsForTheme Aqua: the macOS pack, then the fallback",
                   [aqua containsObject: mac] && [aqua lastObject] == [TRRolePack fallbackPack]
                   && [aqua indexOfObject: mac] + 1 == [aqua count] - 1);
            Expect("...and not for the plain GNUstep theme", ![[TRRolePack packsForTheme: @"GNUstep"] containsObject: mac]);
            {
              /* ...so a primary under it is AppKit's own button. */
              NSString *at = [TRRolePack activeThemeName];
              [TRRolePack registerPack: mac forTheme: at];
              NSError *me = nil;
              TRBoxView *mb = Load(@"<column><button id=\"p\" no-outlet=\"yes\" kind=\"primary\">Send</button></column>", nil, &me);
              NSButton *mpb = (NSButton *)Find(mb, @"p");
              {
                /* A view switcher: its own width, centred (not stretched). */
                NSError *ve = nil;
                TRBoxView *vb = Load(@"<column style=\"width: 600px\"><view-switcher id=\"vs\" no-outlet=\"yes\">"
                                     @"<view-item title=\"List\" selected=\"yes\"/><view-item title=\"Files\"/></view-switcher></column>", nil, &ve);
                [vb setFrame: NSMakeRect(0, 0, 600, 100)];
                [vb layoutTrellis];
                NSView *vs = Find(vb, @"vs");
                Expect("under the macOS pack a view switcher keeps its own width, centred",
                       vs != nil && NSWidth([vs frame]) < 300 && fabs(NSMidX([vs frame]) - 300) < 2);
                if (vs) printf("     switcher %s\n", [NSStringFromRect([vs frame]) UTF8String]);
              }
              {
                NSError *fe = nil;
                TRBoxView *fb = Load(@"<column><field id=\"q\" no-outlet=\"yes\" kind=\"search\" placeholder=\"Search\"/></column>", nil, &fe);
                NSView *q = Find(fb, @"q");
                /* On GNUstep too: its themes draw the search field (Gumdrop
                   rounds it, with the magnifier). */
                Expect("a search field is the toolkit's NSSearchField, sending on Return",
                       [q isKindOfClass: [NSSearchField class]] && [[(NSSearchField *)q cell] sendsWholeSearchString]
                       && [[[(NSSearchField *)q cell] placeholderString] isEqualToString: @"Search"]);
              }
              {
                /* A pill: a scope-bar button (recessed), AppKit's toggle,
                   no flat painted cell over it on or off. */
                NSError *pe = nil;
                TRBoxView *pb = Load(@"<row><button id=\"pon\" no-outlet=\"yes\" kind=\"pill\" checked=\"yes\" action=\"noop:\">Waiting</button>"
                                     @"<button id=\"poff\" no-outlet=\"yes\" kind=\"pill\" checked=\"no\" action=\"noop:\">Blocked</button></row>", nil, &pe);
                NSButton *pon = (NSButton *)Find(pb, @"pon"), *poff = (NSButton *)Find(pb, @"poff");
#ifdef GNUSTEP
                NSBezelStyle recessed = NSRecessedBezelStyle;
#else
                NSBezelStyle recessed = NSBezelStyleRecessed;
#endif
                Expect("under the macOS pack a pill is a recessed (scope-bar) toggle, AppKit's cell",
                       pon && poff && [pon bezelStyle] == recessed && [poff bezelStyle] == recessed
                       && [pon isBordered] && ![[pon cell] isKindOfClass: NSClassFromString(@"TRFlatButtonCell")]
                       && [pon state] == NSControlStateValueOn && [poff state] == NSControlStateValueOff);
              }
              {
                /* Empty states and toasts: the pack's own (a 40pt icon, the
                   description kept to 360pt; a HUD at the bottom). */
                NSError *ee = nil;
                TRBoxView *eb = Load(@"<column style=\"width: 900px; height: 400px\"><empty-state id=\"es\" no-outlet=\"yes\" icon=\"search\" title=\"Nothing waiting\" "
                                     @"text=\"Mail you're asked about shows up here, as soon as anyone sends some, and stays until you answer it or file it away.\"/></column>", nil, &ee);
                [eb setFrame: NSMakeRect(0, 0, 900, 400)];
                [eb layoutTrellis];
                NSView *es = Find(eb, @"es"), *et = es ? Find(es, @"tr-empty-state-text") : nil;
                Expect("the macOS pack draws empty states and toasts itself, toasts at the bottom",
                       [[mac roleNames] containsObject: @"empty-state"] && [[mac roleNames] containsObject: @"toast"]
                       && ![mac.inheritedRoles containsObject: @"toast"] && [mac.toastPlacement isEqual: @"bottom"]);
                Expect("...an empty state's description wraps at 360pt, centred",
                       et && NSWidth([et frame]) <= 360.5 && NSWidth([et frame]) > 200
                       && fabs(NSMidX(TestRectIn(es, et)) - NSMidX([es bounds])) < 1);
                if (et) printf("     empty-state text %s\n", [NSStringFromRect([et frame]) UTF8String]);
                /* ...and its own icon sizes: 40pt, 24pt when compact. */
                TRBoxView *mi = Load(@"<column style=\"width: 600px; height: 400px\"><empty-state id=\"es\" no-outlet=\"yes\" icon=\"search\" title=\"Nothing\"/>"
                                     @"<empty-state id=\"ec\" no-outlet=\"yes\" compact=\"yes\" icon=\"search\" title=\"Nothing\"/></column>", nil, &ee);
                [mi setFrame: NSMakeRect(0, 0, 600, 400)];
                [mi layoutTrellis];
                NSView *mis = Find(mi, @"es"), *mic = Find(mi, @"ec");
                NSView *mii = [[mis subviews] firstObject], *mci = [[mic subviews] firstObject];
                Expect("...its empty state's icon is 40pt, 24pt when compact",
                       mii && NSWidth([mii frame]) == 40 && NSHeight([mii frame]) == 40
                       && mci && NSWidth([mci frame]) == 24 && NSHeight([mci frame]) == 24);
                if (mii && mci) printf("     macOS empty-state icon %s, compact %s\n", [NSStringFromRect([mii frame]) UTF8String], [NSStringFromRect([mci frame]) UTF8String]);
              }
              {
                /* Step 2: a source-list sidebar (28pt rows) and an inset
                   list (rows inside the box's 1px border and 5px padding). */
                NSError *le = nil;
                TRBoxView *lb = Load(@"<row style=\"width: 600px\"><nav-sidebar style=\"width: 200px\">"
                                     @"<nav-item id=\"ni\" no-outlet=\"yes\" title=\"Inbox\" action=\"go:\" selected=\"yes\"/></nav-sidebar>"
                                     @"<row-list style=\"flex-grow: 1\"><list-row id=\"lr\" no-outlet=\"yes\" title=\"One\" selected=\"yes\"/></row-list></row>", nil, &le);
                [lb setFrame: NSMakeRect(0, 0, 600, 200)];
                [lb layoutTrellis];
                NSView *ni = Find(lb, @"ni"), *lr = Find(lb, @"lr");
                Expect("the macOS pack draws the sidebar, groups and lists itself",
                       [[NSSet setWithArray: @[ @"nav-sidebar", @"nav-item", @"group", @"entry-row", @"switch-row", @"row-list", @"list-row" ]]
                         isSubsetOfSet: [mac roleNames]]);
                Expect("...a sidebar row is 28pt, a list row inset in its box",
                       ni && fabs(NSHeight([ni frame]) - 28) < 0.5 && lr && fabs(NSMinX([lr frame]) - 6) < 0.5);
                if (ni && lr) printf("     nav-item %s, list-row %s\n", [NSStringFromRect([ni frame]) UTF8String],
                                     [NSStringFromRect([lr frame]) UTF8String]);
              }
              Expect("under the macOS pack a primary is AppKit's button (a plain cell)",
                     [[mpb cell] isMemberOfClass: [NSButtonCell class]]);
              if (![[mpb cell] isMemberOfClass: [NSButtonCell class]]) printf("     cell: %s\n", [NSStringFromClass([[mpb cell] class]) UTF8String]);
              [TRRolePack registerPack: nil forTheme: at];
            }
            Expect("the macOS pack leaves buttons to AppKit (an empty primary kind)",
                   [[mac declarationsForElement: @"button" kind: @"primary"] isEqual: @""]
                   && [[mac declarationsForElement: @"button" kind: @"destructive"] isEqual: @""]);
            Expect("the macOS pack puts the default button last and a destructive one first",
                   [[mac.dialogOrder lastObject] isEqual: @"primary"] && [[mac.dialogOrder firstObject] isEqual: @"destructive"]);
            NSMutableSet *unplanned = [[[TRRolePack fallbackPack] roleNames] mutableCopy];
            [unplanned minusSet: [mac roleNames] ?: [NSSet set]];
            [unplanned minusSet: [mac inheritedRoles] ?: [NSSet set]];
            Expect("every role the macOS pack doesn't draw is left to the fallback on purpose", [unplanned count] == 0);
            if ([unplanned count]) printf("     macOS neither draws nor inherits: %s\n", [[[unplanned allObjects] componentsJoinedByString: @", "] UTF8String]);
            NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
            NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
            NSDictionary *saved = [vol copy];
            vol[@"TrellisRolePack"] = @"none";
            [ud removeVolatileDomainForName: NSArgumentDomain];
            [ud setVolatileDomain: vol forName: NSArgumentDomain];
            BOOL off = ![[TRRolePack packsForTheme: @"Aqua"] containsObject: mac];
            [ud removeVolatileDomainForName: NSArgumentDomain];
            [ud setVolatileDomain: saved forName: NSArgumentDomain];
            Expect("TrellisRolePack=none: Aqua gets the fallback alone", off);
          }
          /* A released role's view identifiers are freed (libs-gui's NSView
             never releases one: Trellis gives each view a string of its own
             and its box clears them, or every role instance kept its whole
             expanded source, ~12 KiB a load). */
          {
            __weak NSString *weakIdent = nil;
            __weak NSView *weakLabel = nil;
            @autoreleasepool {
              TRBoxView *tb = Load(@"<column><tag kind=\"accent\">Leak check</tag></column>", nil, &err);
              NSView *lab = Find(tb, @"tr-tag-text");
              weakLabel = lab;
              weakIdent = [lab identifier];
              Expect("a tag's label carries its template id", [weakIdent isEqualToString: @"tr-tag-text"]);
              tb = nil; lab = nil;
            }
            Expect("a released role's label is freed", weakLabel == nil);
#ifdef GNUSTEP
            /* Under NSZombieEnabled (make check-gui) freed strings stay as
               zombies, so the weak reference isn't cleared: run it plain. */
            if (getenv("NSZombieEnabled") == NULL)
              Expect("...and so is its identifier (it would pin the expanded source)", weakIdent == nil);
#endif
          }
          /* A pack's --tr-mark colours marks. */
          {
            TRRolePack *mp = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"><theme-tokens>--tr-mark: #00ff00</theme-tokens></components>"
                                                             name: @"mark pack" error: &err];
            if (mp == nil) printf("     mark pack: %s\n", [[err localizedDescription] UTF8String]);
            [TRRolePack registerPack: mp forTheme: [TRRolePack activeThemeName]];
            TRBoxView *mb = Load(@"<column><textarea id=\"mt\" no-outlet=\"yes\">mark me</textarea></column>", nil, &err);
            TRTextArea *mt = (TRTextArea *)Find(mb, @"mt");
            [mt tr_markRange: NSMakeRange(0, 4)];
            NSColor *mc = [[[mt textStorage] attribute: NSBackgroundColorAttributeName atIndex: 1 effectiveRange: NULL]
#ifdef GNUSTEP
                            colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
                            colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
            Expect("a mark takes the pack's --tr-mark", mc != nil && [mc greenComponent] > 0.9 && [mc redComponent] < 0.1);
            [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
            TRRolePack *ip = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"><theme-tokens>--tr-icon-size: 19px</theme-tokens></components>"
                                                             name: @"icon pack" error: &err];
            [TRRolePack registerPack: ip forTheme: [TRRolePack activeThemeName]];
            TRBoxView *ib = Load(@"<column><button id=\"ib\" no-outlet=\"yes\" icon=\"search\">Find</button></column>", nil, &err);
            NSSize isz = [[(NSButton *)Find(ib, @"ib") image] size];
            [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
            TRBoxView *ib2 = Load(@"<column><button id=\"ib\" no-outlet=\"yes\" icon=\"search\">Find</button></column>", nil, &err);
            NSSize isz2 = [[(NSButton *)Find(ib2, @"ib") image] size];
            printf("     button icon: %.0f with --tr-icon-size 19, %.0f without\n", isz.width, isz2.width);
            Expect("--tr-icon-size sizes a button's icon; unset, the font size does",
                   fabs(isz.width - 19) < 0.5 && fabs(isz2.width - 19) > 0.5);
          }
          /* <avatar>: initials on a colour libadwaita would pick for the name
             (g_str_hash % 14 + 1): "Kim Aho" and "Zoë Ångström" (signed bytes)
             share slot 5, "Sam Rivera" is 12. */
          {
            TRBoxView *ab = Load(@"<row><avatar id=\"a1\" no-outlet=\"yes\" name=\"Kim Aho\"/>"
                                 @"<avatar id=\"a2\" no-outlet=\"yes\" name=\"Zoë Ångström\" size=\"48\"/>"
                                 @"<avatar id=\"a3\" no-outlet=\"yes\" name=\"Sam Rivera\"/></row>", nil, &err);
            if (ab == nil) printf("     avatar load: %s\n", [[err localizedDescription] UTF8String]);
            TRBoxView *a1 = (TRBoxView *)Find(ab, @"a1"), *a2 = (TRBoxView *)Find(ab, @"a2"), *a3 = (TRBoxView *)Find(ab, @"a3");
            NSString *(^bg)(TRBoxView *) = ^NSString *(TRBoxView *b) {
              for (NSView *x = b; x; x = [[x subviews] firstObject])
                if ([x isKindOfClass: [TRBoxView class]] && ((TRBoxView *)x).node.style.otherDeclarations[@"background-color"])
                  return ((TRBoxView *)x).node.style.otherDeclarations[@"background-color"];
              return nil;
            };
            printf("     avatar colours: %s / %s / %s; sizes %.0f %.0f\n", [bg(a1) UTF8String], [bg(a2) UTF8String], [bg(a3) UTF8String],
                   NSWidth([a1 frame]), NSWidth([a2 frame]));
            Expect("avatar: libadwaita's colour for a name (same slot, same colour; another slot differs)",
                   bg(a1) != nil && [bg(a1) isEqualToString: bg(a2)] && ![bg(a1) isEqualToString: bg(a3)]);
            Expect("avatar: initials, a round box at size= (default 32)",
                   FindText(a1, @"KA") != nil && FindText(a2, @"ZÅ") != nil
                   && fabs(NSWidth([a1 frame]) - 32) < 0.5 && fabs(NSHeight([a2 frame]) - 48) < 0.5);
            Expect("avatar: name= is required", ErrorText(@"<row><avatar/></row>") != nil);
            /* A row from a template, filled in from code: the name after load. */
            NSString *before = bg(a1);
            [a1 tr_setAvatarName: @"Sam Rivera"];
            [ab layoutTrellis];
            Expect("-tr_setAvatarName: after load: the new initials and the colour slot for the new name",
                   [[a1 tr_avatarName] isEqualToString: @"Sam Rivera"] && FindText(a1, @"SR") != nil && FindText(a1, @"KA") == nil
                   && [bg(a1) isEqualToString: bg(a3)] && ![bg(a1) isEqualToString: before] && fabs(NSWidth([a1 frame]) - 32) < 0.5);
          }
          /* A theme's "-symbolic" image on a label is drawn in the label's
             colour (it used to keep its own grey: invisible in dark). */
          {
            NSBitmapImageRep *gr = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: 16 pixelsHigh: 16
                                       bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                      colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
            unsigned char *px = [gr bitmapData];
            for (int i = 0; i < 16 * 16; i++) { px[i * 4] = 0x30; px[i * 4 + 1] = 0x30; px[i * 4 + 2] = 0x30; px[i * 4 + 3] = 0xff; }
            NSImage *shape = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
            [shape addRepresentation: gr];
            [shape setName: @"tr-test-shape-symbolic"];
            TRBoxView *icb = Load(@"<row style=\"padding: 4px\"><label id=\"ic\" no-outlet=\"yes\" icon=\"tr-test-shape\" style=\"color: #ff0000; width: 16px; height: 16px\"/></row>", nil, &err);
            NSWindow *icw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 40, 30) styleMask: NSWindowStyleMaskTitled
                                                          backing: NSBackingStoreBuffered defer: NO];
            [icw setReleasedWhenClosed: NO];
            [icw setContentView: icb];
            [icb setFrame: NSMakeRect(0, 0, 40, 30)];
            [icb layoutTrellis];
            [icw orderFront: nil];
            NSView *ic = Find(icb, @"ic");
            [ic display];
            NSBitmapImageRep *shot = [ic bitmapImageRepForCachingDisplayInRect: [ic bounds]];
            [ic cacheDisplayInRect: [ic bounds] toBitmapImageRep: shot];
            NSColor *mid = [[shot colorAtX: 8 y: 8] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            printf("     symbolic label icon pixel: %.2f %.2f %.2f\n", [mid redComponent], [mid greenComponent], [mid blueComponent]);
            Expect("a theme's -symbolic image on a label takes the label's colour",
                   [mid redComponent] > 0.8 && [mid greenComponent] < 0.2 && [mid blueComponent] < 0.2);
            [icw close];
            [shape setName: nil];
          }
          /* A role's props after load: a nav-item's count, selection and a
             "hot" count, as Mail's sidebar changes them. */
          {
            TRBoxView *nb = Load(@"<column><nav-sidebar><nav-item id=\"ni\" no-outlet=\"yes\" title=\"Inbox\" action=\"toggled:\" badge=\"3\"/>"
                                 @"<nav-item no-outlet=\"yes\" title=\"Sent\" action=\"toggled:\"/></nav-sidebar></column>", owner, &err);
            if (nb == nil) printf("     nav load: %s\n", [[err localizedDescription] UTF8String]);
            NSView *ni = Find(nb, @"ni");
            NSString *(^bgOf)(NSView *) = ^NSString *(NSView *v) {
              return [v isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)v).node.style.otherDeclarations[@"background-color"] : nil;
            };
            NSTextField *badge = FindText(ni, @"3");
            NSString *unselected = bgOf(ni);
            BOOL a1 = [ni tr_setRoleValue: @"12" forProp: @"badge"];
            BOOL a2 = [ni tr_setRoleValue: @"yes" forProp: @"selected"];
            BOOL a3 = [ni tr_setRoleValue: @"accent" forProp: @"badge-kind"];
            [nb layoutTrellis];
            TRBoxView *badgeBox = (TRBoxView *)[badge superview];
            NSString *badgeColour = [badgeBox nodeForSubview: badge].style.otherDeclarations[@"color"];
            printf("     nav-item: badge '%s' colour %s, row bg %s -> %s\n", [[badge stringValue] UTF8String], [badgeColour UTF8String],
                   [unselected UTF8String], [bgOf(ni) UTF8String]);
            Expect("nav-item after load: badge text, selected look and an accent count follow tr_setRoleValue:",
                   a1 && a2 && a3 && [[badge stringValue] isEqualToString: @"12"] && bgOf(ni) != nil && ![bgOf(ni) isEqualToString: unselected ?: @""]
                   && [[ni tr_roleValueForProp: @"selected"] isEqualToString: @"yes"] && Contains(badgeColour, @"ccent"));
            BOOL e1 = [ni tr_setRoleValue: @"error" forProp: @"badge-kind"];
            [nb layoutTrellis];
            NSString *errColour = [badgeBox nodeForSubview: badge].style.otherDeclarations[@"color"];
            BOOL w1 = [ni tr_setRoleValue: @"warning" forProp: @"badge-kind"];
            [nb layoutTrellis];
            NSString *warnColour = [badgeBox nodeForSubview: badge].style.otherDeclarations[@"color"];
            Expect("...badge-kind error and warning (a count of trouble) take the danger and warning colours",
                   e1 && w1 && Contains(errColour, @"error") && Contains(warnColour, @"warning"));
            if (!(Contains(errColour, @"error") && Contains(warnColour, @"warning")))
              printf("     error %s warning %s\n", [errColour UTF8String], [warnColour UTF8String]);
            [ni tr_setRoleValue: @"" forProp: @"badge"];
            [nb layoutTrellis];
            Expect("...an empty badge hides the count", [badgeBox isSubviewHidden: badge]);
            Expect("...a value the prop doesn't take, or an unknown prop, changes nothing",
                   ![ni tr_setRoleValue: @"hot" forProp: @"badge-kind"] && ![ni tr_setRoleValue: @"x" forProp: @"bogus"]);
            owner.toggles = 0;
            [(NSButton *)FindButton(ni, @"Inbox") performClick: nil];
            Expect("...and its button still sends the item's action", owner.toggles == 1);
          }
          /* An invalid message on an entry-row with no help=, in a group
             (App Starter, Windows QA): it shows (the slot frame pass left
             the label at 10x10 before 31e36ac). */
          {
            TRBoxView *ivb = Load(@"<column><group heading=\"About\"><entry-row id=\"ivr\" no-outlet=\"yes\" label=\"What it does\">"
                                  @"<textarea no-outlet=\"yes\"/></entry-row></group></column>", nil, &err);
            NSView *ivr = Find(ivb, @"ivr");
            [ivr tr_setEntryRowInvalid: @"Say a bit more"];
            [ivb layoutTrellis];
            NSTextField *msg = FindText(ivb, @"Say a bit more");
            BOOL shown = msg != nil && NSHeight([msg frame]) > 8 && NSWidth([msg frame]) > 50;
            for (NSView *p = msg; p && p != ivb; p = [p superview])
              if ([p isHidden] || ([[p superview] isKindOfClass: [TRBoxView class]] && [(TRBoxView *)[p superview] isSubviewHidden: p])) shown = NO;
            Expect("entry-row in a group, no help=: an invalid message shows", shown);
          }
          /* Mail's message list: row-list and list-row props after load,
             their slotted children left in place; tags under the subtitle
             (slot="detail"); a hint at the heading's end (slot="heading-end"). */
          {
            TRBoxView *mb = Load(@"<column style=\"width: 420px\"><row-list id=\"lane\" no-outlet=\"yes\" heading=\"Needs me\" count=\"2\">"
                                 @"<label slot=\"heading-end\" kind=\"caption\">J K move</label>"
                                 @"<list-row id=\"mr\" no-outlet=\"yes\" title=\"Quarterly plan\" subtitle=\"Jordan Lee\" meta=\"11:21\">"
                                 @"<tag slot=\"end\" kind=\"accent\">Reply</tag><tag slot=\"detail\">Due Fri</tag><tag slot=\"detail\">High</tag>"
                                 @"</list-row></row-list></column>", nil, &err);
            if (mb == nil) printf("     lane load: %s\n", [[err localizedDescription] UTF8String]);
            NSView *lane = Find(mb, @"lane"), *mr = Find(mb, @"mr");
            BOOL ok1 = [mr tr_setRoleValue: @"Budget review" forProp: @"title"];
            BOOL ok2 = [mr tr_setRoleValue: @"Sam Rivera" forProp: @"subtitle"];
            BOOL ok3 = [mr tr_setRoleValue: @"yes" forProp: @"selected"];
            BOOL ok4 = [lane tr_setRoleValue: @"Important" forProp: @"heading"];
            BOOL ok5 = [lane tr_setRoleValue: @"5" forProp: @"count"];
            [mb layoutTrellis];
            NSTextField *sub = FindText(mr, @"Sam Rivera"), *due = FindText(mr, @"Due Fri"), *reply = FindText(mr, @"Reply");
            NSView *duePill = [due superview];
            NSRect subR = TestRectIn(mr, sub), dueR = TestRectIn(mr, duePill);
            BOOL below = [mr isFlipped] ? NSMinY(dueR) >= NSMaxY(subR) - 0.5 : NSMaxY(dueR) <= NSMinY(subR) + 0.5;
            Expect("list-row and row-list props after load, slotted children kept (an end tag, detail tags)",
                   ok1 && ok2 && ok3 && ok4 && ok5 && FindText(mr, @"Budget review") != nil && sub != nil
                   && reply != nil && NSWidth([reply frame]) > 10 && due != nil && NSWidth([due frame]) > 10
                   && FindText(lane, @"Important") != nil && FindText(lane, @"5") != nil && FindText(lane, @"J K move") != nil);
            Expect("list-row slot=\"detail\": its children sit under the subtitle", below && NSMinX(dueR) <= NSMinX(subR) + 1);
            /* A template's row, filled in before the app adds it (Mail's lanes). */
            NSError *te = nil;
            TRMarkupDocument *td = [TRMarkupDocument documentWithString:
              @"<column><row-list id=\"tl\" no-outlet=\"yes\" heading=\"FYI\"/></column><template id=\"fyiRow\"><list-row title=\"From\" subtitle=\"Subject\"/></template>"
              name: @"t.trellis" error: &te];
            TRBoxView *tlb = td ? [TRLoader loadDocument: td owner: nil error: &te] : nil;
            NSView *trow = [TRLoader instantiateTemplate: @"fyiRow" ofDocument: td owner: nil error: &te];
            BOOL setBefore = [trow tr_setRoleValue: @"ODA DataHub" forProp: @"title"];
            [tlb addSubview: trow];
            [tlb setFrame: NSMakeRect(0, 0, 400, 300)];
            [tlb layoutTrellis];
            Expect("a template's role, props set before it's added: the new title shows once it is",
                   setBefore && FindText(trow, @"ODA DataHub") != nil && FindText(trow, @"From") == nil);
          }
          /* A page taller than its window scrolls; its footer form-actions
             stay in view below; a window sized to fit still gets it all
             (App Starter at 125% on Windows). */
          {
            NSMutableString *rows = [NSMutableString string];
            for (int i = 0; i < 12; i++) [rows appendFormat: @"<entry-row label=\"Field %d\"><field no-outlet=\"yes\"/></entry-row>", i];
            TRBoxView *pb = Load([NSString stringWithFormat: @"<column><page><group heading=\"Setup\">%@</group>"
                                  @"<form-actions><button id=\"pcreate\" no-outlet=\"yes\" kind=\"primary\">Create app</button></form-actions>"
                                  @"</page></column>", rows], nil, &err);
            NSSize full = [pb fittingSizeForWidth: 480];
            NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 480, 300) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: YES];
            [pw setReleasedWhenClosed: NO];
            [pw setContentView: pb];
            [pb layoutTrellis];
            NSScrollView *ps = (NSScrollView *)Find(pb, @"tr-page-scroll");
            NSView *create = Find(pb, @"pcreate");
            NSRect cr = TestRectIn(pb, create);
            printf("     page: fits %.0f tall; in 300: scroll %.0f of %.0f; create %s\n", full.height, NSHeight([ps frame]),
                   NSHeight([[ps documentView] frame]), [NSStringFromRect(cr) UTF8String]);
            Expect("<page> taller than its window scrolls, its form actions staying in view",
                   [ps isKindOfClass: [NSScrollView class]] && NSHeight([[ps documentView] frame]) > NSHeight([ps frame]) + 50
                   && NSContainsRect([pb bounds], cr) && NSHeight(cr) > 10 && ![create isDescendantOf: ps]);
            Expect("...and a window sized to fit it gets the whole page", full.height > 400);
#ifndef GNUSTEP
            BOOL hadVerticalScroller = [ps hasVerticalScroller];
#endif
            [pw setContentSize: NSMakeSize(900, full.height)];
            [pb setFrame: NSMakeRect(0, 0, 900, full.height)];
            [pb layoutTrellis];
            NSView *band = Find(pb, @"tr-page-actions");
            NSView *fa = [[band subviews] firstObject];
            NSView *pbody = nil;
            for (NSView *x = create; x; x = [x superview]) if (x == band) break;
            NSRect far = TestRectIn(pb, fa);
            NSView *grp = FindText(pb, @"Setup");
            /* From the heading's box up (a pack may inset the heading label itself: the macOS pack's 2px margin). */
            for (NSView *x = [grp superview]; x && x != pb; x = [x superview])
              if ([[x superview] isKindOfClass: [TRBoxView class]] && NSWidth([x frame]) <= 641 && NSWidth([x frame]) >= 600) { pbody = x; break; }
            NSRect bodyR = pbody ? TestRectIn(pb, pbody) : NSZeroRect;
            printf("     page at 900: actions %s, body %s, scroller %d\n", [NSStringFromRect(far) UTF8String], [NSStringFromRect(bodyR) UTF8String], [ps hasVerticalScroller]);
#ifdef GNUSTEP
            BOOL noVisibleScroller = ![ps hasVerticalScroller];
#else
            /* AppKit auto-hides the scroller without disabling the capability. */
            BOOL noVisibleScroller = hadVerticalScroller && [ps hasVerticalScroller]
              && [ps autohidesScrollers] && [[ps verticalScroller] isHidden];
#endif
            if (!(noVisibleScroller && fabs(NSWidth([[ps documentView] frame]) - NSWidth([ps frame])) < 0.5))
              printf("     scroller: visible-free %d, document %.1f wide in %.1f\n", noVisibleScroller,
                     NSWidth([[ps documentView] frame]), NSWidth([ps frame]));
            Expect("...fitting, no scroller (nor its column); the pinned actions line up with the page's body",
                   noVisibleScroller && fabs(NSWidth([[ps documentView] frame]) - NSWidth([ps frame])) < 0.5
                   && pbody != nil && fabs(NSMinX(far) - NSMinX(bodyR)) < 1 && fabs(NSMaxX(far) - NSMaxX(bodyR)) < 1);
            [pw setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
            [pw close];
          }
          /* TRResolvedKindCSS: the pack's var() resolved for code-built views. */
          {
            TRRolePack *vp = [TRRolePack packWithComponentsString:
              @"<components roles-version=\"1\"><theme-tokens>--tr-vtest: 13px; --tr-vtest2: var(--tr-vtest)</theme-tokens>"
              @"<kind element=\"label\" name=\"caption\">font-size: var(--tr-vtest2); color: var(--tr-nope, #123456)</kind></components>" name: @"var pack" error: &err];
            [TRRolePack registerPack: vp forTheme: [TRRolePack activeThemeName]];
            NSString *raw = TRKindCSS(@"label", @"caption"), *res = TRResolvedKindCSS(@"label", @"caption");
            [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
            printf("     kind css: %s -> %s\n", [raw UTF8String], [res UTF8String]);
            Expect("TRResolvedKindCSS resolves the pack's tokens (nested) and fallbacks",
                   [raw rangeOfString: @"var("].location != NSNotFound && [res rangeOfString: @"var("].location == NSNotFound
                   && [res rangeOfString: @"13px"].location != NSNotFound && [res rangeOfString: @"#123456"].location != NSNotFound);
          }
          /* entry-row-meta="auto": a group with a footer keeps several help
             lines under their rows, and puts a single one in the footer. */
          {
            TRRolePack *mp2 = [TRRolePack packWithComponentsString:
              @"<components roles-version=\"1\" entry-row-meta=\"auto\"><component name=\"group\" description=\"g\">"
              @"<prop name=\"heading\" type=\"string\" default=\"\"/><prop name=\"description\" type=\"string\" default=\"\"/>"
              @"<column class=\"tr-group\"><label>{heading}</label><column class=\"tr-group-body\"><slot/></column>"
              @"<column id=\"tr-group-footer\"/></column></component></components>" name: @"meta pack" error: &err];
            if (mp2 == nil) printf("     meta pack: %s\n", [[err localizedDescription] UTF8String]);
            [TRRolePack registerPack: mp2 forTheme: [TRRolePack activeThemeName]];
            TRBoxView *two = Load(@"<column><group heading=\"About\"><entry-row id=\"r1\" no-outlet=\"yes\" label=\"Name\" help=\"Letters only\"><field no-outlet=\"yes\"/></entry-row>"
                                  @"<entry-row id=\"r2\" no-outlet=\"yes\" label=\"What\" help=\"A sentence\"><field no-outlet=\"yes\"/></entry-row></group></column>", nil, &err);
            TRBoxView *one = Load(@"<column><group heading=\"About\"><entry-row id=\"s1\" no-outlet=\"yes\" label=\"Name\" help=\"Letters only\"><field no-outlet=\"yes\"/></entry-row>"
                                  @"<entry-row no-outlet=\"yes\" label=\"What\"><field no-outlet=\"yes\"/></entry-row></group></column>", nil, &err);
            [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
            NSView *h1 = FindText(two, @"Letters only"), *h2 = FindText(two, @"A sentence"), *hs = FindText(one, @"Letters only");
            BOOL inRows = h1 && h2 && [h1 isDescendantOf: Find(two, @"r1")] && [h2 isDescendantOf: Find(two, @"r2")];
            BOOL inFooter = hs && [hs isDescendantOf: Find(one, @"tr-group-footer")];
            Expect("entry-row-meta=\"auto\": two help lines stay under their rows; a lone one goes to the group footer", inRows && inFooter);
          }
          /* A pack's On/Off text follows the switch. */
          TRRolePack *op = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><kind element=\"switch-row\" name=\"default\">-tr-on-text: On; -tr-off-text: Off</kind></components>"
                                                           name: @"onoff" error: NULL];
          [TRRolePack registerPack: op forTheme: [TRRolePack activeThemeName]];
          TRBoxView *ob = Load(@"<column><switch-row id=\"or\" no-outlet=\"yes\" title=\"T\"><label slot=\"start\" id=\"ic\" no-outlet=\"yes\">I</label>"
                               @"<switch id=\"os\" no-outlet=\"yes\"/></switch-row></column>", nil, &err);
          TRSwitch *os = (TRSwitch *)Find(ob, @"os");
          NSTextField *ol = (NSTextField *)Find(Find(ob, @"or"), @"tr-switch-row-state");
          BOOL offOK = [[ol stringValue] isEqualToString: @"Off"];
          os.on = YES;
          Expect("switch-row: the pack's On/Off text follows the switch; start slot holds an icon",
                 offOK && [[ol stringValue] isEqualToString: @"On"] && Find(ob, @"ic") != nil);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        }
        {
          /* font-family on a label: a list, the first that resolves. */
          TRBoxView *fb2 = Load(@"<column><label id=\"m1\" no-outlet=\"yes\" style=\"font-family: monospace\">mono</label>"
                                @"<label id=\"m2\" no-outlet=\"yes\" style=\"font-family: 'No Such Font', monospace; font-size: 20px\">fb</label>"
                                @"<label id=\"m3\" no-outlet=\"yes\" style=\"font-family: NoSuchFontAtAll\">sys</label></column>", nil, &err);
          NSFont *mono = [NSFont userFixedPitchFontOfSize: 0];
          NSFont *f1 = [(NSTextField *)Find(fb2, @"m1") font], *f2 = [(NSTextField *)Find(fb2, @"m2") font], *f3 = [(NSTextField *)Find(fb2, @"m3") font];
          Expect("font-family: monospace gives the fixed-pitch font; a list falls through to the first that resolves; unknown gives the system font",
                 [[f1 familyName] isEqualToString: [mono familyName]] && [[f2 familyName] isEqualToString: [mono familyName]]
                 && fabs([f2 pointSize] - 20) < 0.5 && [[f3 familyName] isEqualToString: [[NSFont systemFontOfSize: 0] familyName]]);
          /* font-weight by number (cromatic-theme: 500 for a Medium face),
             on NSFontManager's scale as libs-back reads fontconfig's. */
          extern NSInteger TRFontManagerWeightForCSS(NSString *w);
          NSArray *cssW = @[@"100", @"200", @"300", @"400", @"normal", @"500", @"600", @"700", @"bold", @"800", @"900", @"bolder", @""];
          NSInteger wantW[13] = { 1, 2, 3, 5, 5, 6, 7, 9, 9, 11, 12, 0, 0 };
          BOOL mapped = YES;
          for (NSUInteger i = 0; i < [cssW count]; i++) mapped = mapped && TRFontManagerWeightForCSS(cssW[i]) == wantW[i];
          Expect("font-weight: 100 to 900 map to NSFontManager's weights (500 is Medium, 6)", mapped);
          /* A family with no face at that weight takes its nearest (here,
             a family with regular and bold only: 500 is the regular face,
             700 the bold one). */
          NSFontManager *wfm = [NSFontManager sharedFontManager];
          NSArray *members = [wfm availableMembersOfFontFamily: @"DejaVu Sans"];
          if ([members count] >= 2)
            {
              TRBoxView *wb = Load(@"<column><label id=\"w5\" no-outlet=\"yes\" style=\"font-family: 'DejaVu Sans'; font-weight: 500\">m</label>"
                                   @"<label id=\"w7\" no-outlet=\"yes\" style=\"font-family: 'DejaVu Sans'; font-weight: 700\">b</label></column>", nil, &err);
              NSFont *w5 = [(NSTextField *)Find(wb, @"w5") font], *w7 = [(NSTextField *)Find(wb, @"w7") font];
              printf("     DejaVu Sans at 500: %s (weight %ld); at 700: %s\n", [[w5 fontName] UTF8String],
                     (long)[wfm weightOfFont: w5], [[w7 fontName] UTF8String]);
              Expect("...a family without a Medium face gives its regular one at 500, and bold at 700",
                     [[w5 familyName] isEqualToString: @"DejaVu Sans"] && !([wfm traitsOfFont: w5] & NSBoldFontMask)
                     && ([wfm traitsOfFont: w7] & NSBoldFontMask));
            }
          else
            printf("     (no DejaVu Sans with two faces here: the face check is skipped)\n");
        }
        {
          /* <form-actions>: footer in the dialog order with Return/Escape; header placement moves the buttons. */
          NSString *fsrc = @"<column><window-header id=\"wh\" no-outlet=\"yes\" title=\"New\"/>"
                           @"<page id=\"pg\" no-outlet=\"yes\"><empty-state id=\"es\" no-outlet=\"yes\" compact=\"yes\" title=\"New app\"/><label>Body</label></page>"
                           @"<form-actions id=\"fa\" no-outlet=\"yes\"><button id=\"ok\" no-outlet=\"yes\" kind=\"primary\">Create</button>"
                           @"<button id=\"no\" no-outlet=\"yes\" kind=\"secondary\">Cancel</button></form-actions></column>";
          TRBoxView *fab = Load(fsrc, nil, &err);
          [fab setFrame: NSMakeRect(0, 0, 900, 400)];
          [fab layoutTrellis];
          NSView *okB = Find(fab, @"ok"), *noB = Find(fab, @"no");
          CGFloat okX = TestRectIn(fab, okB).origin.x, noX = TestRectIn(fab, noB).origin.x;
          Expect("form-actions (footer): the fallback's dialog order puts Cancel before the primary; Return and Escape on them",
                 noX < okX && [[(NSButton *)okB keyEquivalent] isEqualToString: @"\r"] && [[(NSButton *)noB keyEquivalent] isEqualToString: @"\e"]);
          NSView *pg = Find(fab, @"pg"), *esv = Find(fab, @"es");
          NSRect esr = TestRectIn(fab, esv);
          Expect("<page>: content centred at most 640 wide in a 900 window; compact empty-state doesn't grow",
                 pg != nil && NSWidth(esr) <= 641 && fabs(NSMidX(esr) - 450) < 2 && NSHeight(esr) < 150);
          NSSize fit = [fab fittingSizeForWidth: 500];
          Expect("-fittingSizeForWidth: gives the content's height at that width (and restores the layout)",
                 fit.width == 500 && fit.height > 40 && fit.height < 400 && NSWidth([fab frame]) == 900);
          TRRolePack *hp = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\" form-actions-placement=\"header\"/>"
                                                           name: @"header actions" error: NULL];
          [TRRolePack registerPack: hp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *hb = Load(fsrc, nil, &err);
          TRWindowHeader *wh = (TRWindowHeader *)Find(hb, @"wh");
          NSView *fav = Find(hb, @"fa");
          {
            /* A header with no commands installs no toolbar; sizeWindowToFitWidth: gives the root its fitting height. */
            NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 120) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
            [tw setReleasedWhenClosed: NO];
            TRBoxView *nb = Load(@"<column><window-header title=\"Plain\"/><label>Body</label></column>", nil, &err);
            [tw setContentView: nb];
            Expect("window-header with no commands: the title, no toolbar", [tw toolbar] == nil && [[tw title] isEqualToString: @"Plain"]);
            TRBoxView *cb = Load(@"<column><window-header title=\"Cmd\"><button kind=\"primary\">Go</button></window-header>"
                                 @"<label>One</label><label>Two</label><label>Three</label></column>", nil, &err);
            [tw setContentView: cb];
            NSSize want = [cb fittingSizeForWidth: 400];
            [cb sizeWindowToFitWidth: 400];
            Expect("sizeWindowToFitWidth: the root gets its fitting height, toolbar or not", NSHeight([cb frame]) >= want.height - 0.5);
            [tw close];
          }
          {
            TRBoxView *hs = Load(@"<column><page><banner id=\"hb\" no-outlet=\"yes\" text=\"\" hidden=\"yes\"/></page></column>", nil, &err);
            NSView *hbv = Find(hs, @"hb");
            Expect("hidden=\"yes\" holds for what fills a role's slot (a banner in a page)", [(TRBoxView *)[hbv superview] isSubviewHidden: hbv]);
            TRRolePack *op2 = [TRRolePack packWithComponentsString:
              @"<components roles-version=\"1\" dialog-order=\"primary, secondary\" form-actions-order=\"secondary, primary\"/>" name: @"orders" error: NULL];
            [TRRolePack registerPack: op2 forTheme: [TRRolePack activeThemeName]];
            TRBoxView *ob2 = Load(@"<column><form-actions><button id=\"o1\" no-outlet=\"yes\" kind=\"primary\">Create</button>"
                                  @"<button id=\"o2\" no-outlet=\"yes\" kind=\"secondary\">Cancel</button></form-actions></column>", nil, &err);
            [ob2 setFrame: NSMakeRect(0, 0, 400, 100)];
            [ob2 layoutTrellis];
            CGFloat x1 = TestRectIn(ob2, Find(ob2, @"o1")).origin.x;
            CGFloat x2 = TestRectIn(ob2, Find(ob2, @"o2")).origin.x;
            Expect("form-actions-order wins over dialog-order for the footer", x2 < x1);
            [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
          }
          Expect("form-actions-placement=header: the buttons join the window-header (by kind) and the row hides",
                 [wh.items count] == 2 && [wh.itemKinds containsObject: @"primary"] && [(TRBoxView *)[fav superview] isSubviewHidden: fav]
                 && [Find(wh.items[0], @"ok") isKindOfClass: [NSButton class]] == ([wh.itemKinds[0] isEqualToString: @"primary"]));
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        }
        {
          /* A pack's group footer collects its entry-rows' help lines (AdwPreferencesGroup's caption). */
          TRRolePack *gp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><component name=\"group\"><prop name=\"heading\" type=\"string\" default=\"\"/>"
            @"<prop name=\"description\" type=\"string\" default=\"\"/><column><column id=\"gbody\"><slot/></column>"
            @"<column id=\"tr-group-footer\"/></column></component></components>" name: @"footer pack" error: &err];
          [TRRolePack registerPack: gp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *gfb = Load(@"<column><group><entry-row id=\"gr1\" no-outlet=\"yes\" label=\"Name\" help=\"Letters only\"><field no-outlet=\"yes\"/></entry-row></group></column>", nil, &err);
          NSView *footer = Find(gfb, @"tr-group-footer"), *gr1 = Find(gfb, @"gr1");
          NSTextField *movedHelp = (NSTextField *)Find(footer, @"tr-entry-row-help");
          BOOL moved = movedHelp != nil && Find(gr1, @"tr-entry-row-help") == nil && [[movedHelp stringValue] isEqualToString: @"Letters only"];
          [gr1 tr_setEntryRowInvalid: @"Taken"];
          Expect("group footer: an entry-row's help line moves under the group, and invalid still reaches it",
                 moved && [[movedHelp stringValue] isEqualToString: @"Taken"]);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        }
        {
          /* Selectors across role bodies: a nested role's root matches the
             enclosing body's descendant rules, and :first-child/:last-child
             among the slot's rows. */
          TRRolePack *xp = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\"><style>"
            @".x-body .x-row { background-color: #00ff00; } .x-row { background-color: #0000ff; }"
            @".x-row:first-child { color: #111111; } .x-row:last-child { color: #222222; }</style>"
            @"<component name=\"group\"><prop name=\"heading\" type=\"string\" default=\"\"/><prop name=\"description\" type=\"string\" default=\"\"/>"
            @"<column class=\"x-body\"><slot/></column></component>"
            @"<component name=\"list-row\"><prop name=\"title\" type=\"string\" default=\"\"/><row class=\"x-row\"><label>{title}</label></row></component>"
            @"</components>" name: @"cross pack" error: &err];
          [TRRolePack registerPack: xp forTheme: [TRRolePack activeThemeName]];
          TRBoxView *xb = Load(@"<column><group><list-row id=\"r1\" no-outlet=\"yes\" title=\"a\"/><list-row id=\"r2\" no-outlet=\"yes\" title=\"b\"/>"
                               @"<list-row id=\"r3\" no-outlet=\"yes\" title=\"c\"/></group><list-row id=\"r4\" no-outlet=\"yes\" title=\"d\"/></column>", nil, &err);
          NSDictionary *(^D)(NSString *) = ^NSDictionary *(NSString *i) { return [(TRBoxView *)Find(xb, i) node].style.otherDeclarations; };
          Expect("nested role: the enclosing body's descendant rule beats a less specific one",
                 [D(@"r2")[@"background-color"] isEqualToString: @"#00ff00"] && [D(@"r4")[@"background-color"] isEqualToString: @"#0000ff"]);
          Expect("nested role: :first-child and :last-child count the slot's rows",
                 [D(@"r1")[@"color"] isEqualToString: @"#111111"] && [D(@"r3")[@"color"] isEqualToString: @"#222222"]
                 && D(@"r2")[@"color"] == nil);
          if (![D(@"r1")[@"color"] isEqualToString: @"#111111"]) printf("     r1=%s r2=%s r3=%s\n", [[D(@"r1") description] UTF8String], [[D(@"r2") description] UTF8String], [[D(@"r3") description] UTF8String]);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
          /* A pack's rules reach the app's elements in its slots (under the
             app's own), and a dialog's buttons in its actions row, counted
             in the order shown. */
          TRRolePack *sp2 = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\" dialog-order=\"secondary primary\"><style>"
            @".y-body > field { color: #123456; letter-spacing: 1px; }"
            @".y-actions > button { flex-grow: 1; color: #0000aa; } .y-actions > button:last-child { color: #aa0000; }</style>"
            @"<component name=\"group\"><prop name=\"heading\" type=\"string\" default=\"\"/><prop name=\"description\" type=\"string\" default=\"\"/>"
            @"<column class=\"y-body\"><slot/></column></component>"
            @"<component name=\"dialog\"><prop name=\"title\" type=\"string\" default=\"\"/><prop name=\"text\" type=\"string\" default=\"\"/>"
            @"<column><column><slot/></column><row id=\"tr-dialog-actions\" class=\"y-actions\"/></column></component>"
            @"</components>" name: @"slot pack" error: &err];
          [TRRolePack registerPack: sp2 forTheme: [TRRolePack activeThemeName]];
          TRBoxView *yb = Load(@"<column><style>#f2 { color: #654321 }</style>"
                               @"<group><field id=\"f1\" no-outlet=\"yes\"/><field id=\"f2\" no-outlet=\"yes\"/></group>"
                               @"<dialog id=\"yd\" no-outlet=\"yes\" title=\"Q\"><button id=\"one\" no-outlet=\"yes\">One</button>"
                               @"<button id=\"two\" no-outlet=\"yes\">Two</button></dialog></column>", nil, &err);
          if (yb == nil) printf("     slot pack load: %s\n", [[err localizedDescription] UTF8String]);
          NSDictionary *(^Y)(NSString *) = ^NSDictionary *(NSString *i) {
            NSView *v = Find(yb, i);
            TRBoxView *pb = (TRBoxView *)[v superview];
            return [pb isKindOfClass: [TRBoxView class]] ? [pb nodeForSubview: v].style.otherDeclarations : nil; };
          Expect("pack rules reach a plain element in a role's slot (> through the slot); the app's rule still wins",
                 [Y(@"f1")[@"color"] isEqualToString: @"#123456"] && [Y(@"f2")[@"color"] isEqualToString: @"#654321"]
                 && Y(@"f2")[@"letter-spacing"] != nil);
          NSView *v1 = Find(yb, @"one"), *v2 = Find(yb, @"two");
          TRBoxView *ab = (TRBoxView *)[v1 superview];
          Expect("dialog buttons: the pack's actions-row rules apply; :last-child is the last shown",
                 [ab isKindOfClass: [TRBoxView class]] && [ab nodeForSubview: v1].style.flexGrow == 1 && [ab nodeForSubview: v2].style.flexGrow == 1
                 && [Y(@"one")[@"color"] isEqualToString: @"#0000aa"] && [Y(@"two")[@"color"] isEqualToString: @"#aa0000"]);
          [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        }
        {
          /* <person>: initials from the name, picture or initials, a remove slot;
             a flat icon-only button measures and draws its icon. */
          TRBoxView *pb = Load(@"<column style=\"background-color: #ffffff\"><person id=\"p1\" no-outlet=\"yes\" name=\"Jordan Example\"/>"
                               @"<person id=\"p2\" no-outlet=\"yes\" name=\"Sam\" removable=\"yes\">"
                               @"<button slot=\"remove\" id=\"rm\" no-outlet=\"yes\" kind=\"flat\" icon=\"close\" a11y-label=\"Remove Sam\"/></person></column>", nil, &err);
          NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 100) styleMask: NSWindowStyleMaskBorderless
                                                       backing: NSBackingStoreBuffered defer: NO];
          [pw setReleasedWhenClosed: NO];
          [pw setContentView: pb];
          [pb setFrame: NSMakeRect(0, 0, 300, 100)];
          [pb layoutTrellis];
          [pb display];
          NSTextField *ini = (NSTextField *)Find(Find(pb, @"p1"), @"tr-person-initials");
          NSView *pic = Find(Find(pb, @"p1"), @"tr-person-image");
          Expect("<person>: initials from the name; no picture: the initials show",
                 [[ini stringValue] isEqualToString: @"JE"] && [(TRBoxView *)[pic superview] isSubviewHidden: pic]
                 && ![(TRBoxView *)[ini superview] isSubviewHidden: ini] && [[Find(pb, @"p1") tr_accessibilityLabel] isEqualToString: @"Jordan Example"]);
          NSView *rm = Find(pb, @"rm");
          NSBitmapImageRep *pr = [pb bitmapImageRepForCachingDisplayInRect: [pb bounds]];
          [pb cacheDisplayInRect: [pb bounds] toBitmapImageRep: pr];
          NSRect rf = TestRectIn(pb, rm);
          /* The bitmap is in device pixels (1.5 or 2 per point at a scale
             factor): read the button's own pixels. */
          CGFloat pk = NSWidth([pb bounds]) > 0 ? [pr pixelsWide] / NSWidth([pb bounds]) : 1;
          int dark = 0;
          for (NSInteger yy = (NSInteger)floor(NSMinY(rf) * pk); yy < (NSInteger)ceil(NSMaxY(rf) * pk); yy++)
            for (NSInteger xx = (NSInteger)floor(NSMinX(rf) * pk); xx < (NSInteger)ceil(NSMaxX(rf) * pk); xx++)
              if ([[[pr colorAtX: xx y: yy] colorUsingColorSpaceName: NSCalibratedRGBColorSpace] redComponent] < 0.5) dark++;
          printf("     remove button: %.0fx%.0f pt, %d dark device pixels\n", NSWidth(rf), NSHeight(rf), dark);
          Expect("a flat icon-only button (a person's remove) measures and draws its icon", NSWidth(rf) >= 12 && dark > 4);
          [pw close];
        }
        {
          /* The shared App Starter fixture loads, with its parts in place. */
          NSError *fe = nil;
          TRMarkupDocument *fd = [TRMarkupDocument documentWithContentsOfFile: @"Tests/Markup/good/app-starter-form.trellis" error: &fe];
          TRBoxView *ff = fd ? [TRLoader loadDocument: fd owner: nil options: nil error: &fe] : nil;
          NSView *prob = Find(ff, @"problem");
          Expect("the App Starter fixture loads: the real form's fields, switch, hidden banner; coverage parts",
                 ff != nil && [Find(ff, @"appName") isKindOfClass: [NSTextField class]] && [Find(ff, @"purpose") isKindOfClass: [TRTextArea class]]
                 && [Find(ff, @"owner") isKindOfClass: [NSTextField class]]
                 && [Find(ff, @"needsServer") isKindOfClass: [TRSwitch class]] && ((TRSwitch *)Find(ff, @"windowsPackage")).on
                 && [(TRBoxView *)[prob superview] isSubviewHidden: prob]);
          if (ff == nil) printf("     fixture: %s\n", [[fe localizedDescription] UTF8String]);
          [ff setFrame: NSMakeRect(0, 0, 640, 900)];
          [ff layoutTrellis];
          NSButton *create = FindButton(ff, @"Create app");
          NSRect cr = TestRectIn(ff, create);
          Expect("form-actions with no hint: the buttons sit at the end (right), not the start", create != nil && NSMaxX(cr) > 560);
        }
        {
          /* An icon label at 64px is drawn at 64 (not a 13px icon scaled), and opacity dims it. */
          TRBoxView *ib = Load(@"<column><style>.big { width: 64px; height: 64px; opacity: 0.55; }</style>"
                               @"<label id=\"bigicon\" no-outlet=\"yes\" class=\"big\" icon=\"plus\"/></column>", nil, &err);
          [ib setFrame: NSMakeRect(0, 0, 200, 100)];
          [ib layoutTrellis];
          TRIconImageView *bi = (TRIconImageView *)Find(ib, @"bigicon");
          Expect("icon label: redrawn at its laid-out size (64), dimmed by opacity",
                 [bi isKindOfClass: [TRIconImageView class]] && [[bi image] size].width >= 63 && fabs(bi.iconOpacity - 0.55) < 0.01);
        }
        Expect("&#x...; and &#...; decode in text and attributes",
               [[(NSTextField *)Find(cr, @"c1") stringValue] isEqualToString: want1]
               && [[(NSTextField *)Find(Find(cr, @"c2"), @"tr-entry-row-status") stringValue] isEqualToString: want2]);
        NSTextField *nameLabel = (NSTextField *)Find(eg, @"tr-entry-row-label");
        NSTextField *rowTitle = nil;
        rowTitle = FindText(Find(eg, @"lr"), @"Web server");
        CGFloat nx = TestRectIn(eg, nameLabel).origin.x;
        CGFloat tx = TestRectIn(eg, rowTitle).origin.x;
        Expect("a list-row with nothing in start lines its title up with an entry-row's label", fabs(nx - tx) < 1.5);
        if (fabs(nx - tx) >= 1.5) printf("     name x %.0f, title x %.0f\n", nx, tx);
      }
      {
        /* Type ramp, keycaps, banner title, success text token. */
        TRBoxView *tb = Load(@"<column><label id=\"lt\" no-outlet=\"yes\" kind=\"title\">New app</label>"
                             @"<label id=\"lc\" no-outlet=\"yes\" kind=\"caption\">Small</label><label id=\"lb\" no-outlet=\"yes\">Body</label>"
                             @"<kbd id=\"k\" no-outlet=\"yes\">Ctrl</kbd>"
                             @"<banner id=\"b1\" no-outlet=\"yes\" title=\"Heads up\" text=\"Body\"/><banner id=\"b2\" no-outlet=\"yes\" text=\"Only text\"/></column>", nil, &err);
        NSTextField *lt = (NSTextField *)Find(tb, @"lt"), *lc = (NSTextField *)Find(tb, @"lc"), *lbody = (NSTextField *)Find(tb, @"lb");
        Expect("label kind=title: larger and bold; caption: smaller than body",
               [[lt font] pointSize] > [[lbody font] pointSize] + 3
               && ([[NSFontManager sharedFontManager] traitsOfFont: [lt font]] & NSBoldFontMask)
               && [[lc font] pointSize] < [[lbody font] pointSize]);
        Expect("<kbd>: a keycap box with its text", [[Find(tb, @"k") tr_roleText] length] == 0
               && [[(NSTextField *)Find(Find(tb, @"k"), @"tr-kbd-text") stringValue] isEqualToString: @"Ctrl"]);
        NSView *t1 = Find(Find(tb, @"b1"), @"tr-banner-title"), *t2 = Find(Find(tb, @"b2"), @"tr-banner-title");
        Expect("banner title=: shown before the text; no title: hidden",
               [[(NSTextField *)t1 stringValue] isEqualToString: @"Heads up"] && ![(TRBoxView *)[t1 superview] isSubviewHidden: t1]
               && [(TRBoxView *)[t2 superview] isSubviewHidden: t2]);
        {
          /* Card Table's four (dark mode): theme-following colours. */
          NSColor *(^rgb)(NSString *) = ^NSColor *(NSString *css) {
            return [TRColorFromCSS(css) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          };
          CGFloat (^lum)(NSColor *) = ^CGFloat (NSColor *c) {
            CGFloat v[3] = { [c redComponent], [c greenComponent], [c blueComponent] };
            for (int i = 0; i < 3; i++) v[i] = v[i] <= 0.03928 ? v[i] / 12.92 : pow((v[i] + 0.055) / 1.055, 2.4);
            return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
          };
          CGFloat (^contrast)(NSColor *, NSColor *) = ^CGFloat (NSColor *a, NSColor *b) {
            CGFloat la = lum(a), lb = lum(b);
            return (MAX(la, lb) + 0.05) / (MIN(la, lb) + 0.05);
          };
          NSColor *err = rgb(@"-tr-error"), *canvas = rgb(@"Canvas");
          /* Error text on the backgrounds its controls sit on: Canvas
             (entry-row status, fallback tags and banners), the window
             (a sidebar's nav badge), a grouped fill on the window (macOS
             pack's entry rows) and the error tint on Canvas and on the
             window (macOS pack's error banner, card and tag). */
          NSColor *(^over)(NSColor *, NSColor *) = ^NSColor *(NSColor *top, NSColor *under) {
            CGFloat a = [top alphaComponent];
            return [NSColor colorWithCalibratedRed: [top redComponent] * a + [under redComponent] * (1 - a)
                                             green: [top greenComponent] * a + [under greenComponent] * (1 - a)
                                              blue: [top blueComponent] * a + [under blueComponent] * (1 - a) alpha: 1];
          };
          NSColor *win = rgb(@"-tr-window-background");
          NSColor *tintE = [TRColorFromCSS(@"-tr-error-tint") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          NSColor *subtle = [TRColorFromCSS(@"-tr-subtle-fill") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          NSArray *bgs = @[ @[ @"Canvas", canvas ], @[ @"window", win ], @[ @"grouped fill", over(subtle, win) ],
                            @[ @"error tint on Canvas", over(tintE, canvas) ], @[ @"error tint on window", over(tintE, win) ] ];
          CGFloat worst = 99;
          for (NSArray *b in bgs)
            {
              CGFloat r = contrast(err, b[1]);
              printf("     -tr-error on %s: %.2f:1\n", [b[0] UTF8String], r);
              worst = MIN(worst, r);
            }
#ifdef GNUSTEP
          /* GNUstep keeps the theme's red: checked on Canvas and the tint on
             it (the fallback pack's surfaces). The default theme's mid-grey
             window is printed, not held to 4.5:1 (any coloured text is low
             there; Adwaita's window is near white). */
          worst = MIN(contrast(err, canvas), contrast(err, over(tintE, canvas)));
#endif
          Expect("-tr-error isn't pure #ff0000, and reads at 4.5:1 on the backgrounds its controls use",
                 err && !([err redComponent] > 0.98 && [err greenComponent] < 0.02 && [err blueComponent] < 0.02)
                 && worst >= 4.5);
#ifndef GNUSTEP
          /* The same in Dark (the dynamic colours resolved under DarkAqua). */
          if (@available(macOS 11.0, *))
            {
              __block CGFloat darkWorst = 99;
              [[NSAppearance appearanceNamed: NSAppearanceNameDarkAqua] performAsCurrentDrawingAppearance: ^{
                NSColor *e = rgb(@"-tr-error"), *cv = rgb(@"Canvas"), *wn = rgb(@"-tr-window-background");
                NSColor *te = [TRColorFromCSS(@"-tr-error-tint") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                NSColor *sb = [TRColorFromCSS(@"-tr-subtle-fill") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                NSArray *dbgs = @[ @[ @"Canvas", cv ], @[ @"window", wn ], @[ @"grouped fill", over(sb, wn) ],
                                   @[ @"error tint on Canvas", over(te, cv) ], @[ @"error tint on window", over(te, wn) ] ];
                for (NSArray *b in dbgs)
                  {
                    CGFloat r = contrast(e, b[1]);
                    printf("     dark: -tr-error on %s: %.2f:1\n", [b[0] UTF8String], r);
                    darkWorst = MIN(darkWorst, r);
                  }
              }];
              Expect("...and in Dark", darkWorst >= 4.5);
            }
#endif
          NSColor *border = rgb(@"-tr-error-border");
#ifdef GNUSTEP
          Expect("-tr-error-border is the error colour (GNUstep)", border && contrast(border, err) < 1.01);
#else
          Expect("-tr-error-border keeps systemRedColor (Cocoa: only the text deepens)",
                 border && contrast(border, [[NSColor systemRedColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace]) < 1.01);
#endif
          NSColor *acc = rgb(@"AccentColor"), *accText = rgb(@"AccentColorText");
          printf("     AccentColorText on AccentColor: %.2f:1\n", contrast(acc, accText));
          Expect("AccentColorText reads on AccentColor (3:1, a filled button's text)", acc && accText && contrast(acc, accText) >= 3);
          NSColor *tint = TRColorFromCSS(@"-tr-success-tint");
          NSColor *tintRGB = [tint colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          Expect("-tr-success-tint: a faint green (beside -tr-error-tint)",
                 tintRGB && [tintRGB alphaComponent] > 0.05 && [tintRGB alphaComponent] < 0.3
                 && [tintRGB greenComponent] > [tintRGB redComponent] && [tintRGB greenComponent] > [tintRGB blueComponent]);
          NSColor *warn = rgb(@"-tr-warning-foreground");
          Expect("-tr-warning-foreground: warning text straight on Canvas (4.5:1)", warn && contrast(warn, canvas) >= 4.5);
          Expect("...and as --tr- tokens", [[TRMarkupDocument defaultBuiltinCustomProperties][@"--tr-success-tint"] isEqual: @"-tr-success-tint"]
                 && [[TRMarkupDocument defaultBuiltinCustomProperties][@"--tr-warning-foreground"] isEqual: @"-tr-warning-foreground"]);
        }
#ifdef GNUSTEP
        {
          /* A theme's System-list value for a system colour wins (Adwaita's error red). */
          NSColorList *sys = [NSColorList colorListNamed: @"System"];
          NSColor *mine = [NSColor colorWithCalibratedRed: 0.76 green: 0 blue: 0 alpha: 1];
          BOOL editable = [sys isEditable];
          if (editable) [sys setColor: mine forKey: @"systemRedColor"];
          NSColor *got = [TRColorFromCSS(@"-tr-error") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
          Expect("-tr-error takes the theme's systemRedColor from the System list",
                 !editable || (got != nil && fabs([got redComponent] - 0.76) < 0.02));
          if (editable)
            {
              /* A live palette change (light/dark flip, no theme switch):
                 text colours already applied follow it on the notification. */
              TRBoxView *lb2 = Load(@"<column><label id=\"er\" no-outlet=\"yes\" style=\"color: -tr-error\">x</label></column>", nil, &err);
              NSWindow *cw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 40) styleMask: NSWindowStyleMaskBorderless
                                                           backing: NSBackingStoreBuffered defer: NO];
              [cw setReleasedWhenClosed: NO];
              [cw setContentView: lb2];
              [cw orderFront: nil];
              NSColor *before = [[(NSTextField *)Find(lb2, @"er") textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
              [sys setColor: [NSColor colorWithCalibratedRed: 0.2 green: 0.4 blue: 0.9 alpha: 1] forKey: @"systemRedColor"];
              [[NSNotificationCenter defaultCenter] postNotificationName: NSSystemColorsDidChangeNotification object: nil];
              NSColor *after = [[(NSTextField *)Find(lb2, @"er") textColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
              Expect("NSSystemColorsDidChangeNotification: a label's text colour follows the new palette",
                     fabs([before redComponent] - 0.76) < 0.02 && fabs([after blueComponent] - 0.9) < 0.02);
              [cw close];
            }
          if (editable) [sys removeColorWithKey: @"systemRedColor"];
          if (!editable) printf("     (System list not editable here: skipped)\n");
        }
#endif
        /* <checkbox wraps="yes">: the title wraps to the width given; the
           plain checkbox stays one line; wraps= on a button is an error. */
        {
          NSString *longT = @"Send me a summary of what changed each morning, with the agent's notes on anything that needs me";
          TRBoxView *wb = Load([NSString stringWithFormat: @"<column style=\"width: 220px\"><checkbox id=\"w1\" no-outlet=\"yes\" wraps=\"yes\">%@</checkbox>"
                                 @"<checkbox id=\"w2\" no-outlet=\"yes\">Short</checkbox><radio id=\"w3\" no-outlet=\"yes\" wraps=\"yes\">%@</radio></column>", longT, longT], nil, &err);
          [wb setFrame: NSMakeRect(0, 0, 220, 600)];
          [wb layoutTrellis];
          NSButton *w1 = (NSButton *)Find(wb, @"w1"), *w2 = (NSButton *)Find(wb, @"w2"), *w3 = (NSButton *)Find(wb, @"w3");
          CGFloat one = [[w2 cell] cellSize].height;
          Expect("checkbox wraps=: the title wraps within the column, several lines tall",
                 [w1 isKindOfClass: [TRWrapButton class]] && NSWidth([w1 frame]) <= 220.5 && NSHeight([w1 frame]) > one * 2);
          Expect("radio wraps=: the same, a radio still",
                 [w3 isKindOfClass: [TRWrapButton class]] && NSHeight([w3 frame]) > one * 2);
          /* On AppKit -cellSize ignores the -title override, so a mark
             measured with its title makes the text column 1px wide and
             the checkbox hundreds of points tall: bound it. */
          Expect("checkbox wraps=: the title starts just after the mark, a few lines tall",
                 [(TRWrapButtonCell *)[w1 cell] tr_titleX] < 40 && NSHeight([w1 frame]) < one * 8);
          /* A coloured title is an attributed one: it keeps the wrap's
             left-aligned lines (a button's coloured title is centred). */
          TRBoxView *cb = Load([NSString stringWithFormat: @"<column style=\"width: 220px\"><checkbox id=\"w4\" no-outlet=\"yes\" wraps=\"yes\" style=\"color: #aa0000\">%@</checkbox></column>", longT], nil, &err);
          NSAttributedString *w4t = [(NSButton *)Find(cb, @"w4") attributedTitle];
          NSParagraphStyle *w4p = [w4t length] ? [w4t attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL] : nil;
          Expect("checkbox wraps= with a colour: the title is coloured and not centred",
                 [w4t length] && [w4t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] != nil
                 && [w4p alignment] != NSTextAlignmentCenter);
#ifndef GNUSTEP
          /* On AppKit a draw override on the cell or the button, even one
             that only calls super, drops to the legacy cell drawing and its
             lighter text; AppKit wraps the title itself. */
          Expect("checkbox wraps= on AppKit: no draw override (native text weight)",
                 [TRWrapButtonCell instanceMethodForSelector: @selector(drawInteriorWithFrame:inView:)]
                   == [NSButtonCell instanceMethodForSelector: @selector(drawInteriorWithFrame:inView:)]
                 && [TRWrapButton instanceMethodForSelector: @selector(drawRect:)]
                   == [NSButton instanceMethodForSelector: @selector(drawRect:)]);
#endif
          Expect("a checkbox without wraps= keeps one line", ![w2 isKindOfClass: [TRWrapButton class]] && NSHeight([w2 frame]) <= one + 0.5);
          Expect("button wraps=: an error naming checkbox, radio and label",
                 Contains(ErrorText(@"<column><button wraps=\"yes\">Go</button></column>"), @"wraps= is for <checkbox>"));
        }
        Expect("--tr-success-text is a built-in token", [TRMarkupDocument builtinCustomProperties][@"--tr-success-text"] != nil);
        /* entry-row status= / status-kind= / count=. */
        TRBoxView *sb = Load(@"<column><entry-row id=\"s1\" no-outlet=\"yes\" label=\"Name\" status=\"Available\" status-kind=\"success\"><field no-outlet=\"yes\"/></entry-row>"
                             @"<entry-row id=\"s2\" no-outlet=\"yes\" label=\"Plain\"><field no-outlet=\"yes\"/></entry-row></column>", nil, &err);
        NSView *s1 = Find(sb, @"s1"), *s2 = Find(sb, @"s2");
        NSTextField *st = (NSTextField *)Find(s1, @"tr-entry-row-status");
        NSView *meta2 = Find(s2, @"tr-entry-row-meta");
        Expect("entry-row status=: shown in the success colour; a row with no help, status or count has no meta line",
               [[st stringValue] isEqualToString: @"Available"] && ![(TRBoxView *)[st superview] isSubviewHidden: st]
               && [[(TRBoxView *)[st superview] nodeForSubview: st].style.otherDeclarations[@"color"] isEqualToString: @"-tr-success-text"]
               && [(TRBoxView *)[meta2 superview] isSubviewHidden: meta2]);
        [s2 tr_setEntryRowCount: @"12 / 500"];
        NSTextField *cn = (NSTextField *)Find(s2, @"tr-entry-row-count");
        Expect("-tr_setEntryRowCount: shows the count and the line", [[cn stringValue] isEqualToString: @"12 / 500"]
               && ![(TRBoxView *)[meta2 superview] isSubviewHidden: meta2] && ![(TRBoxView *)[cn superview] isSubviewHidden: cn]);
      }
      Expect("entry-row: the field fills the row after the label",
             NSWidth([owner.toField frame]) > NSWidth([er frame]) / 2);
      NSView *lr = Find(box, @"lr");
      NSArray *lt = TextsIn(lr);
      Expect("list-row: title, subtitle, meta, and a tag in its end slot",
             [lt containsObject: @"Quarterly plan"] && [lt containsObject: @"Jordan Lee"] && [lt containsObject: @"11:21"]
             && [Find(lr, @"tg") isDescendantOf: lr] && [lt containsObject: @"Reply"]);
      Expect("list-row: the end slot is after the text", NSMinX(TestRectIn(lr, Find(lr, @"tg")))
             > NSMaxX([[lr subviews][1] frame]) - 1);
      Expect("tag: the element's text is its text", [TextsIn(Find(box, @"tg")) isEqual: @[ @"Reply" ]]);
      Expect("row-list: heading and count", [TextsIn(Find(box, @"rl")) containsObject: @"Needs me"]
             && [TextsIn(Find(box, @"rl")) containsObject: @"2"] && [TextsIn(Find(box, @"rl")) containsObject: @"3"]);
      Expect("card and empty-state", [TextsIn(Find(box, @"cd")) containsObject: @"Inside the card"]
             && [TextsIn(Find(box, @"es")) containsObject: @"Nothing here"]);
      {
        /* card kind= (T7): an in-content callout, tinted by kind; plain by default. */
        TRMarkupDocument *kd = [TRMarkupDocument documentWithString:
          @"<column><card id=\"k0\" no-outlet=\"yes\"><label>Plain</label></card>"
          @"<card id=\"k1\" no-outlet=\"yes\" kind=\"error\"><label>No progress for 3 hours.</label></card>"
          @"<card id=\"k2\" no-outlet=\"yes\" kind=\"warning\"><label>Quiet</label></card></column>"
                                                               name: @"cardkind.trellis" error: NULL];
        TRBoxView *kb = [TRLoader loadDocument: kd owner: nil error: &err];
        NSString *(^borderOf)(NSString *) = ^NSString *(NSString *i) {
          NSView *v = Find(kb, i);
          if (![v isKindOfClass: [TRBoxView class]]) return nil;
          NSDictionary *od = [[(TRBoxView *)v node].style otherDeclarations];
          /* The fallback pack tints the outline; the macOS pack the fill. */
          NSString *b = od[@"border-color"] ?: od[@"border"], *f = od[@"background-color"] ?: od[@"background"];
          if (b == nil && f == nil) return (NSString *)nil;
          return [NSString stringWithFormat: @"%@ / %@", b ?: @"-", f ?: @"-"];
        };
        NSString *b0 = borderOf(@"k0"), *b1 = borderOf(@"k1"), *b2 = borderOf(@"k2");
        Expect("card kind=error and warning tint the outline (or the fill); a plain card keeps its own",
               kb != nil && Contains(b1, @"error") && Contains(b2, @"warning") && b0 != nil && ![b0 isEqual: b1]
               && [TextsIn(Find(kb, @"k1")) containsObject: @"No progress for 3 hours."]);
        if (!(Contains(b1, @"error") && Contains(b2, @"warning")))
          printf("     card borders: plain %s error %s warning %s\n", [b0 UTF8String], [b1 UTF8String], [b2 UTF8String]);
        Expect("card kind takes the tag's names, not others", Contains(ErrorText(@"<column><card kind=\"purple\"/></column>"), @"kind")
               && ErrorText(@"<column><card kind=\"info\"/><card kind=\"success\"/></column>") == nil);
        BOOL ks = [Find(kb, @"k0") tr_setRoleValue: @"error" forProp: @"kind"];
        [kb layoutTrellis];
        Expect("card kind follows tr_setRoleValue:", ks && Contains(borderOf(@"k0"), @"error"));
      }

      /* Props are Trellis's. */
      Expect("an invalid kind is a prop error", Contains(ErrorText(@"<column><tag kind=\"purple\">x</tag></column>"), @"kind"));
      Expect("an unknown prop is an error", Contains(ErrorText(@"<column><badge colour=\"red\"/></column>"), @"unknown prop"));
      Expect("gnome-, winui- and mac- props pass", ErrorText(@"<column><card gnome-x=\"1\" winui-y=\"2\" mac-z=\"3\"/></column>") == nil);
      Expect("a view-item outside a view-switcher is an error", Contains(ErrorText(@"<column><view-item title=\"A\"/></column>"), @"belongs inside <view-switcher>"));
      TRElementRegistry *appReg = [TRElementRegistry new];
      BOOL regOK = [appReg registerComponentsFromString: @"<component name=\"card\"><prop name=\"what\" type=\"string\"/>"
                                                         @"<row><label>mine: {what}</label></row></component>" name: @"app" error: NULL];
      TRLoadOptions *ao = [TRLoadOptions new];
      ao.registry = appReg;
      TRMarkupDocument *ad = [TRMarkupDocument documentWithString: @"<column><card id=\"c\" no-outlet=\"yes\" what=\"x\"/><tag id=\"t\" no-outlet=\"yes\">y</tag></column>"
                                                             name: @"app.trellis" error: NULL];
      TRBoxView *ab = [TRLoader loadDocument: ad owner: nil options: ao error: &err];
      Expect("an app's own component named like a role shadows it; other roles still work",
             regOK && [TextsIn(Find(ab, @"c")) isEqual: @[ @"mine: x" ]] && [TextsIn(Find(ab, @"t")) isEqual: @[ @"y" ]]);

      /* A pack for the active theme overrides one role. */
      TRRolePack *mine = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><component name=\"tag\">"
        @"<prop name=\"kind\" type=\"string\" default=\"neutral\"/><prop name=\"text\" type=\"string\" default=\"\"/>"
        @"<row class=\"mytag\"><label>[{text}]</label></row></component></components>" name: @"test pack" error: &err];
      Expect("a pack of roles loads", mine != nil && mine.rolesVersion == 1);
      /* Since 0.14.2 a component that isn't a role (a newer Trellis's) is
         skipped, not fatal: the pack loads without it. */
      TRRolePack *odd = [TRRolePack packWithComponentsString:
        @"<components><component name=\"mail-row\"><row/></component></components>" name: @"bad" error: NULL];
      Expect("a pack can only define roles: another component is skipped and named",
             odd != nil && ![odd.roleNames containsObject: @"mail-row"]
             && [[TRRolePack lastLoadSkipped] containsObject: @"component mail-row"]);
      [TRRolePack registerPack: mine forTheme: theme];
      TRBoxView *ob = Load(@"<column><tag id=\"t\" no-outlet=\"yes\" kind=\"accent\">Reply</tag><badge id=\"b\" no-outlet=\"yes\" count=\"4\"/></column>", nil, &err);
      Expect("the registered pack draws tag", [TextsIn(Find(ob, @"t")) isEqual: @[ @"[Reply]" ]]);
      Expect("...and badge falls through to the fallback", [TextsIn(Find(ob, @"b")) isEqual: @[ @"4" ]]);
      Expect("props are still Trellis's under another pack", Contains(ErrorText(@"<column><tag kind=\"purple\"/></column>"), @"kind"));
      [TRRolePack registerPack: nil forTheme: theme];

      /* The pack file's own kinds, placement and tokens. */
      {
        TRRolePack *fp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" header-order=\"primary, secondary, flexible-space, search\" "
          @"dialog-order=\"primary, secondary\" toast-placement=\"bottom-end\">\n"
          @"<kind element=\"button\" name=\"secondary\">background-color: #123456; border-radius: 4px</kind>\n"
          @"<theme-tokens>--tr-radius: 3px; --tr-space-m: 9px; color: red</theme-tokens>\n"
          @"<component name=\"badge\"><prop name=\"count\" type=\"string\" default=\"\"/><row><label>#{count}</label></row></component>\n"
          @"</components>" name: @"file pack" error: &err];
        if (fp == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
        Expect("a pack file sets kinds, header and dialog order, toast placement and tokens",
               fp != nil && [[fp declarationsForElement: @"button" kind: @"secondary"] hasPrefix: @"background-color: #123456"]
               && [fp.headerOrder isEqual: (@[ @"primary", @"secondary", @"flexible-space", @"search" ])]
               && [fp.dialogOrder isEqual: (@[ @"primary", @"secondary" ])] && [fp.toastPlacement isEqual: @"bottom-end"]
               && [fp.themeTokens isEqual: (@{ @"--tr-radius": @"3px", @"--tr-space-m": @"9px" })]
               && [fp.roleNames isEqualToSet: [NSSet setWithObject: @"badge"]]);
        [TRRolePack registerPack: fp forTheme: theme];
        TRBoxView *fb2 = Load(@"<column><button id=\"s\" no-outlet=\"yes\" kind=\"secondary\">Later</button>"
                              @"<row id=\"r\" no-outlet=\"yes\" style=\"gap: var(--tr-space-m)\"><label>a</label><label>b</label></row></column>", nil, &err);
        NSView *r = Find(fb2, @"r");
        Expect("...its kinds style buttons, its tokens reach documents",
               ![[(NSButton *)Find(fb2, @"s") cell] isMemberOfClass: [NSButtonCell class]]
               && fabs(NSMinX([[r subviews][1] frame]) - NSMaxX([[r subviews][0] frame]) - 9) < 0.6);
        Expect("...and the active theme's order and placement come from it",
               [[TRRolePack headerOrderForActiveTheme] isEqual: fp.headerOrder]
               && [[TRRolePack toastPlacementForActiveTheme] isEqual: @"bottom-end"]);
        [TRRolePack registerPack: nil forTheme: theme];
        TRBoxView *fb3 = Load(@"<column><row id=\"r\" no-outlet=\"yes\" style=\"gap: var(--tr-space-m)\"><label>a</label><label>b</label></row></column>", nil, &err);
        NSView *r3 = Find(fb3, @"r");
        Expect("...and stop when it's unregistered", fabs(NSMinX([[r3 subviews][1] frame]) - NSMaxX([[r3 subviews][0] frame]) - 8) < 0.6);
        /* Native kinds: the theme draws them. */
        TRRolePack *np = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\">"
          @"<kind element=\"button\" name=\"primary\">-tr-theme-style: accent</kind>"
          @"<kind element=\"button\" name=\"destructive\"/>"
          @"<kind element=\"button\" name=\"flat\">-tr-bordered: no</kind>"
          @"</components>" name: @"native pack" error: &err];
        [TRRolePack registerPack: np forTheme: theme];
        TRBoxView *nb2 = Load(@"<column><button id=\"p\" no-outlet=\"yes\" kind=\"primary\">Send</button>"
                              @"<button id=\"d\" no-outlet=\"yes\" kind=\"destructive\" confirm=\"Sure?\">Delete</button>"
                              @"<button id=\"f\" no-outlet=\"yes\" kind=\"flat\">Cc</button></column>", nil, &err);
        NSButton *pb = (NSButton *)Find(nb2, @"p"), *db = (NSButton *)Find(nb2, @"d"), *fl = (NSButton *)Find(nb2, @"f");
        Expect("-tr-theme-style: the theme's hook gets it, and no fill (a native cell)",
               [[pb testThemeStyle] isEqualToString: @"accent"] && [[pb cell] isMemberOfClass: [NSButtonCell class]]);
        Expect("an empty <kind/> stops the lookup: no fallback fill", [[db cell] isMemberOfClass: [NSButtonCell class]]);
        Expect("-tr-bordered: no gives a borderless button", ![fl isBordered]);
        [TRRolePack registerPack: nil forTheme: theme];
        /* kind="toolbar": a compact flat button for a header or tool row
           (aimanager-next): borderless, its title with little room either
           side, and tight even when the theme pack pads flat buttons. */
        {
          TRRolePack *wide = [TRRolePack packWithComponentsString:
            @"<components roles-version=\"1\">"
            @"<kind element=\"button\" name=\"flat\">background-color: transparent; padding: 6px 18px</kind>"
            @"</components>" name: @"wide flat pack" error: &err];
          [TRRolePack registerPack: wide forTheme: theme];
          TRBoxView *tb = Load(@"<column><row style=\"gap: 6px\"><button id=\"wf\" no-outlet=\"yes\" kind=\"flat\">Table look</button>"
                               @"<button id=\"tt\" no-outlet=\"yes\" kind=\"toolbar\">Table look</button>"
                               @"<button id=\"tc\" no-outlet=\"yes\" kind=\"toolbar\" checked=\"no\">Fit</button></row></column>", nil, &err);
          NSButton *wf = (NSButton *)Find(tb, @"wf"), *tt = (NSButton *)Find(tb, @"tt"), *tc = (NSButton *)Find(tb, @"tc");
          CGFloat titleW = ceil([[tt attributedTitle] size].width);
          printf("     toolbar %.0f (title %.0f), the pack's flat %.0f\n", NSWidth([tt frame]), titleW, NSWidth([wf frame]));
          Expect("kind=\"toolbar\": borderless and compact (at most 10pt beside its title), a toggle too",
                 tt != nil && ![tt isBordered] && NSWidth([tt frame]) <= titleW + 10 && tc != nil && ![tc isBordered]);
          Expect("...narrower than a theme pack's roomy flat button", NSWidth([tt frame]) + 20 < NSWidth([wf frame]));
          [TRRolePack registerPack: nil forTheme: theme];
        }
        Expect("a pack using a property this Trellis doesn't know still loads (the property dropped)",
               [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"><style>.x { -tr-future-thing: 1px; color: red }</style>"
                @"<component name=\"card\"><row class=\"x\"><slot/></row></component></components>" name: @"newer pack" error: NULL] != nil);
        Expect("<kind> without element= or name= is an error", [TRRolePack packWithComponentsString:
          @"<components><kind name=\"primary\">color: red</kind></components>" name: @"bad" error: NULL] == nil);
      }

      /* A slider in a list-row's end slot is a usable track, not a stub
         (adwaita): its natural length is HTML's 129. */
      {
        NSError *se = nil;
        TRBoxView *sb = Load(@"<column style=\"width: 600px\"><group><list-row title=\"Text size\">"
                             @"<slider id=\"sz\" no-outlet=\"yes\" slot=\"end\" min=\"9\" max=\"24\" value=\"13\" a11y-label=\"Text size\"/>"
                             @"</list-row></group></column>", nil, &se);
        if (sb == nil) printf("     slider row: %s\n", [[se localizedDescription] UTF8String]);
        [sb setFrame: NSMakeRect(0, 0, 600, 200)];
        [sb layoutTrellis];
        NSView *sz = Find(sb, @"sz");
        Expect("a slider in a list-row's end slot is a usable track (about 129 pt), not a stub",
               sz != nil && NSWidth([sz frame]) >= 120);
        if (sz) printf("     end-slot slider %s\n", [NSStringFromRect([sz frame]) UTF8String]);
      }

      /* <progress spinner="yes">: a square loading ring, shown even while
         stopped (winuitheme draws its ProgressRing for a square one). */
      {
        NSError *pe = nil;
        TRBoxView *pb = Load(@"<column style=\"width: 300px; align-items: center\"><progress id=\"sp\" no-outlet=\"yes\" spinner=\"yes\"/>"
                             @"<progress id=\"bar\" no-outlet=\"yes\" indeterminate=\"yes\"/></column>", nil, &pe);
        [pb setFrame: NSMakeRect(0, 0, 300, 100)];
        [pb layoutTrellis];
        NSProgressIndicator *sp = (NSProgressIndicator *)Find(pb, @"sp"), *bar = (NSProgressIndicator *)Find(pb, @"bar");
        Expect("progress spinner=yes: the spinning style, indeterminate, shown when stopped, 32 pt square",
               (NSInteger)[sp style] == 1 && [sp isIndeterminate] && [sp isDisplayedWhenStopped]
               && fabs(NSWidth([sp frame]) - 32) < 0.5 && fabs(NSHeight([sp frame]) - 32) < 0.5);
        Expect("...and a plain indeterminate progress is still a bar", (NSInteger)[bar style] == 0 && NSWidth([bar frame]) >= 60);
        [sp stopAnimation: nil];
      }

      /* Kinds (the fallback's: the macOS pack leaves buttons to AppKit,
         checked with that pack below). */
      PinRolePack(@"none");
      {
        /* A theme with no role pack (Gumdrop; this headless theme) draws
           primary and destructive itself (Dan, Mail under Gumdrop). */
        TRBoxView *tb = Load(@"<column><button id=\"p\" no-outlet=\"yes\" kind=\"primary\">Send</button>"
                             @"<button id=\"d\" no-outlet=\"yes\" kind=\"destructive\">Discard</button>"
                             @"<button id=\"f\" no-outlet=\"yes\" kind=\"flat\">Cc</button></column>", nil, &err);
        Expect("a theme with no role pack draws primary and destructive buttons itself",
               [[(NSButton *)Find(tb, @"p") cell] isMemberOfClass: [NSButtonCell class]]
               && [[(NSButton *)Find(tb, @"d") cell] isMemberOfClass: [NSButtonCell class]]);
        Expect("...while a flat one stays chromeless (Trellis's flat cell)",
               ![[(NSButton *)Find(tb, @"f") cell] isMemberOfClass: [NSButtonCell class]]);
      }
      /* A theme pack that leaves button kinds out: the fallback's. */
      TRRolePack *bare = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"bare" error: NULL];
      [TRRolePack registerPack: bare forTheme: [TRRolePack activeThemeName]];
      TRBoxView *kb = Load(@"<column><button id=\"p\" no-outlet=\"yes\" kind=\"primary\">Send</button>"
                           @"<button id=\"s\" no-outlet=\"yes\" kind=\"secondary\">Later</button>"
                           @"<field id=\"q\" no-outlet=\"yes\" kind=\"search\"/></column>", nil, &err);
      Expect("button and field kinds load", kb != nil);
      Expect("a primary button paints (the pack's declarations: a styled cell)",
             ![[(NSButton *)Find(kb, @"p") cell] isMemberOfClass: [NSButtonCell class]]);
      Expect("a secondary button stays a native button", [[(NSButton *)Find(kb, @"s") cell] isMemberOfClass: [NSButtonCell class]]);
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      PinRolePack(nil);
      Expect("an unknown button kind is an error", Contains(ErrorText(@"<column><button kind=\"loud\">x</button></column>"), @"use primary"));
      Expect("kind= on a checkbox is an error", Contains(ErrorText(@"<column><checkbox kind=\"primary\"/></column>"), @"kind="));
      Expect("an unknown field kind is an error", Contains(ErrorText(@"<column><field kind=\"phone\"/></column>"), @"search"));

      /* Lint. */
      TRMarkupDocument *ld = [TRMarkupDocument documentWithString: src name: @"roles.trellis" error: NULL];
      TRInspectOptions *io = [TRInspectOptions new];
      io.ownerClass = [Owner class];
      NSArray *fs = TRLintFindingsForDocument(ld, @[ @360, @800 ], io);
      NSUInteger errors = 0;
      for (TRLintFinding *f in fs) if (f.severity == TRLintSeverityError) { errors++; printf("     lint: %s\n", [f.message UTF8String]); }
      Expect("lint finds no errors in a roles document", errors == 0);

      /* Mail's compose trial: flat and pill buttons, a title field, the
         entry-row end slot, toggles. Over the fallback: the macOS pack
         makes a pill AppKit's recessed button (checked further down). */
      PinRolePack(@"none");
      {
        TRBoxView *cb = Load(@"<column>"
          @"<entry-row id=\"to\" no-outlet=\"yes\" label=\"To\"><tokens id=\"rcpt\" no-outlet=\"yes\"/>"
          @"<button id=\"cc\" no-outlet=\"yes\" slot=\"end\" kind=\"flat\">Cc</button></entry-row>"
          @"<field id=\"subj\" no-outlet=\"yes\" kind=\"title\" placeholder=\"Subject\"/>"
          @"<row><button id=\"pl\" no-outlet=\"yes\" kind=\"pill\" action=\"relaunch:\">Shorter</button>"
          @"<button id=\"tg\" no-outlet=\"yes\" checked=\"yes\">Agent</button></row></column>", owner, &err);
        if (cb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        NSView *to = Find(cb, @"to"), *cc = Find(cb, @"cc"), *rcpt = Find(cb, @"rcpt");
        Expect("entry-row: a slot=end child sits after the field, inside the row", [cc isDescendantOf: to]
               && NSMinX(TestRectIn(to, cc)) >= NSMaxX(TestRectIn(to, rcpt)) - 1);
        /* Tokens added after load, in an entry-row's slot (a display:
           contents box): the frame pass used to skip the slot, so the
           chips kept their first frames and their names didn't show. */
        {
          TRBoxView *tkb = Load(@"<column><entry-row label=\"To\"><tokens id=\"tk\" no-outlet=\"yes\"/></entry-row></column>", owner, &err);
          NSWindow *tkw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 480, 160) styleMask: NSWindowStyleMaskTitled
                                                        backing: NSBackingStoreBuffered defer: YES];
          [tkw setReleasedWhenClosed: NO];
          [tkw setContentView: tkb];
          [tkb layoutTrellis];
          TRTokenField *tk = (TRTokenField *)Find(tkb, @"tk");
          [tk setTokens: @[ @"Kim Aho <kim@example.com>", @"Sam Rivera" ]];
          [tkb layoutTrellis];
          NSView *chip = [[tk subviews] firstObject];
          NSTextField *chipName = nil;
          for (NSView *x in [chip subviews]) if ([x isKindOfClass: [NSTextField class]]) chipName = (NSTextField *)x;
          printf("     token chip %s, name %s\n", [NSStringFromRect([chip frame]) UTF8String], [NSStringFromRect([chipName frame]) UTF8String]);
          Expect("tokens set in an entry-row: each chip laid out, its name readable",
                 [[tk subviews] count] == 3 && NSHeight([chip frame]) < 40 && NSWidth([chipName frame]) > 30
                 && [[chipName stringValue] isEqualToString: @"Kim Aho"] && NSHeight([tk frame]) >= NSHeight([chip frame]));
          /* The same skip left a group's rows at their old width when the
             window widened (an entry-row's focus ring ended short). */
          TRBoxView *gb = Load(@"<column style=\"padding: 12px\"><group heading=\"Message\">"
                               @"<entry-row id=\"gr1\" no-outlet=\"yes\" label=\"To\"><field no-outlet=\"yes\"/>"
                               @"<button no-outlet=\"yes\" slot=\"end\" kind=\"flat\">Cc</button></entry-row></group></column>", owner, &err);
          [tkw setContentView: gb];
          [gb layoutTrellis];
          [gb layoutTrellis];
          NSView *gr1 = Find(gb, @"gr1");
          CGFloat narrow = NSWidth([gr1 frame]);
          [tkw setContentSize: NSMakeSize(800, 160)];
          [gb layoutTrellis];
          printf("     group row: %.0f, then %.0f in an 800 window\n", narrow, NSWidth([gr1 frame]));
          Expect("a group's entry-row follows the window when it widens", NSWidth([gr1 frame]) > narrow + 250);
          [tkw setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
          [tkw close];
        }
        Expect("kind=flat and kind=pill paint (styled cells)",
               ![[(NSButton *)cc cell] isMemberOfClass: [NSButtonCell class]]
               && ![[(NSButton *)Find(cb, @"pl") cell] isMemberOfClass: [NSButtonCell class]]);
        NSTextField *subj = (NSTextField *)Find(cb, @"subj");
        Expect("kind=title: a large unframed field", [subj isKindOfClass: [NSTextField class]] && ![subj isBezeled]
               && [[subj font] pointSize] > [NSFont systemFontSize]);
        NSButton *tg = (NSButton *)Find(cb, @"tg");
        [tg performClick: nil];
        Expect("checked=: a toggle, on then off after a click", [tg state] == NSControlStateValueOff);
        [tg performClick: nil];
        Expect("...and on again", [tg state] == NSControlStateValueOn);
        Expect("checked= on a checkbox is an error", Contains(ErrorText(@"<column><checkbox checked=\"yes\"/></column>"), @"checked="));

        /* A filter chip: <button kind="pill" checked=>. While on, the
           pack's pill-checked declarations apply on top of the pill's,
           through a click, the keyboard and -setState: alike. */
        TRBoxView *chips = Load(@"<row><button id=\"ch1\" no-outlet=\"yes\" kind=\"pill\" checked=\"yes\">Waiting</button>"
                                @"<button id=\"ch2\" no-outlet=\"yes\" kind=\"pill\" checked=\"no\">Blocked</button></row>", owner, &err);
        NSButton *ch1 = (NSButton *)Find(chips, @"ch1"), *ch2 = (NSButton *)Find(chips, @"ch2");
        TRNode *n1 = [chips nodeForSubview: ch1], *n2 = [chips nodeForSubview: ch2];
        NSString *offBg = [n2.style cssText], *onBg = [n1.style cssText];
        Expect("filter chip: on draws the pack's checked look and keeps the pill's (corners, padding)",
               [n1 hasTrellisState: @"checked"] && ![n2 hasTrellisState: @"checked"]
               && ![[n1.style cssText] isEqualToString: offBg]
               && Contains([n1.style cssText], @"border-radius: 999px") && Contains([n1.style cssText], @"padding-left"));
        [ch1 performClick: nil];
        [chips layoutTrellis];
        Expect("filter chip: a click turns it off, and it looks like the other off chip",
               [ch1 state] == NSControlStateValueOff && ![n1 hasTrellisState: @"checked"]
               && [[n1.style cssText] isEqualToString: offBg]);
        [ch2 setState: NSControlStateValueOn];
        [chips layoutTrellis];
        Expect("filter chip: -setState: from code turns the look on",
               [n2 hasTrellisState: @"checked"] && [[n2.style cssText] isEqualToString: onBg]);
        [chips setStyleDeclarations: @"margin-left: 3px" forSubview: ch2];
        [ch2 setState: NSControlStateValueOff];
        [chips layoutTrellis];
        Expect("a style set while a condition matched stays when it stops matching",
               Contains([n2.style cssText], @"margin-left: 3px") && Contains([n2.style cssText], @"border-radius: 999px"));
      }
      PinRolePack(nil);

      /* nav-sidebar, nav-item, view-switcher. */
      {
        TRBoxView *nb = Load(@"<column>"
          @"<nav-sidebar id=\"nav\" no-outlet=\"yes\">"
          @"<nav-item id=\"inbox\" no-outlet=\"yes\" title=\"Needs me\" icon=\"check\" badge=\"4\" key=\"G I\" selected=\"yes\" action=\"go:\" arg=\"inbox\"/>"
          @"<nav-item id=\"sent\" no-outlet=\"yes\" title=\"Sent\" action=\"go:\" arg=\"sent\"/>"
          @"</nav-sidebar>"
          @"<view-switcher id=\"vs\" no-outlet=\"yes\" action=\"switchView:\">"
          @"<view-item title=\"Agent\" selected=\"yes\"/><view-item title=\"Build\"/></view-switcher></column>", owner, &err);
        if (nb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        NSArray *it = TextsIn(Find(nb, @"inbox"));
        Expect("nav-item: title, badge and key", [it containsObject: @"4"] && [it containsObject: @"G I"]
               && [TextsIn(Find(nb, @"sent")) containsObject: @"Sent"] == NO);   /* titles are buttons, not labels */
        NSButton *sentButton = nil;
        for (NSView *s in [Find(nb, @"sent") subviews]) if ([s isKindOfClass: [NSButton class]]) sentButton = (NSButton *)s;
        [sentButton performClick: nil];
        Expect("nav-item: a click sends its action with its arg", [owner.went isEqualToString: @"sent"]);
        {
          /* The whole row is the click target, not just the title's words,
             and the title doesn't flash a pressed (white) look. */
          NSWindow *nw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 260, 300) styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered defer: YES];
          [nw setReleasedWhenClosed: NO];
          [nw setContentView: nb];
          [nb layoutTrellis];
          NSView *inbox = Find(nb, @"inbox");
          NSPoint blank = [inbox convertPoint: NSMakePoint(NSMaxX([inbox bounds]) - 2, NSMidY([inbox bounds])) toView: nil];
          NSView *nhit = [[nw contentView] hitTest: [[[nw contentView] superview] convertPoint: blank fromView: nil]];
          owner.went = nil;
          [nhit mouseDown: [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: blank modifierFlags: 0 timestamp: 0
                                          windowNumber: [nw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
          [nhit mouseUp: [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: blank modifierFlags: 0 timestamp: 0
                                        windowNumber: [nw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0]];
          Expect("nav-item: a click beside the title (the row's empty end) sends its action with its arg",
                 [owner.went isEqualToString: @"inbox"]);
          Expect("...and its title button has no pressed highlight", sentButton != nil && [[sentButton cell] highlightsBy] == NSNoCellMask);
          [nw close];
        }
        NSSegmentedControl *vs = (NSSegmentedControl *)Find(nb, @"vs");
        Expect("view-switcher: a segmented control with the items, the selected one selected",
               [vs isKindOfClass: [NSSegmentedControl class]] && [vs segmentCount] == 2
               && [[vs labelForSegment: 1] isEqualToString: @"Build"] && [vs selectedSegment] == 0);
        Expect("nav-item without action= is a prop error", Contains(ErrorText(@"<column><nav-item title=\"X\"/></column>"), @"action"));
      }

      /* A role inside a <template>, added in code: its pack style comes too. */
      {
        TRMarkupDocument *td = [TRMarkupDocument documentWithString:
          @"<column id=\"files\" no-outlet=\"yes\"/>\n<template id=\"fileCard\"><card><label>report.pdf</label></card></template>"
                                                               name: @"t.trellis" error: NULL];
        TRBoxView *tb = [TRLoader loadDocument: td owner: nil options: nil error: &err];
        NSView *card = [TRLoader instantiateTemplate: @"fileCard" ofDocument: td owner: nil error: &err];
        if (card == nil) printf("     template: %s\n", [[err localizedDescription] UTF8String]);
        [tb addSubview: card style: nil];
        [tb setFrame: NSMakeRect(0, 0, 300, 200)];
        [tb layoutTrellis];
        NSDictionary *od = [[(TRBoxView *)card node].style otherDeclarations];
        BOOL edge = od[@"border-color"] != nil || od[@"border"] != nil || [od[@"border-radius"] doubleValue] > 0;
        BOOL fill = od[@"background-color"] != nil || od[@"background"] != nil;
        Expect("a <card> from a <template> keeps the pack's card style (background, and an outline or corners)",
               [card isKindOfClass: [TRBoxView class]] && edge && fill);
        if (!(edge && fill)) printf("     card style: %s\n", [[od description] UTF8String]);
      }

      /* <split kind=> and <popover kind="suggestions">. */
      {
        TRBoxView *sb = Load(@"<column>"
          @"<split id=\"sp\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"500px\" style=\"flex-grow: 1\">"
          @"<column id=\"main\" no-outlet=\"yes\"><field id=\"q\" no-outlet=\"yes\" style=\"width: 120px\"/></column>"
          @"<column id=\"agent\" no-outlet=\"yes\" style=\"width: 200px\"><label>Agent</label></column></split>"
          @"<popover id=\"pop\" no-outlet=\"yes\" anchor=\"q\" kind=\"suggestions\"><label>Cy</label></popover></column>", nil, &err);
        if (sb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        [sb setFrame: NSMakeRect(0, 0, 800, 300)];
        [sb layoutTrellis];
        TRSplitView *sp = (TRSplitView *)Find(sb, @"sp");
        NSView *agent = Find(sb, @"agent"), *mainPane = Find(sb, @"main");
        NSDictionary *ad = [[(TRBoxView *)agent node].style otherDeclarations];
        NSDictionary *md = [[(TRBoxView *)mainPane node].style otherDeclarations];
        Expect("split kind=inspector: the last pane gets the theme's side-pane look, the main pane doesn't",
               ad[@"background-color"] != nil && md[@"background-color"] == nil && ![sp isPaneHidden: agent]);
        [sb setFrame: NSMakeRect(0, 0, 400, 300)];
        [sb layoutTrellis];
        Expect("collapse-below: narrower, the inspector folds away", [sp isPaneHidden: agent]);
        /* Mail's sequence: hidden in code, the window wide, shown again. */
        [sp setHidden: YES forPane: agent];
        [sb setFrame: NSMakeRect(0, 0, 860, 300)];
        [sb layoutTrellis];
        [sp setHidden: NO forPane: agent];
        [sb layoutTrellis];
        Expect("collapse-below is the split's own width: hidden in code, then shown in a wide window, it shows",
               ![sp isPaneHidden: agent]);
        TRPopover *pop = (TRPopover *)Find(sb, @"pop");
        Expect("popover kind=suggestions: the theme's list look and selected style",
               [pop isKindOfClass: [TRPopover class]] && [[pop.contentBox node].style otherDeclarations][@"background-color"] != nil
               && [pop.selectedStyle rangeOfString: @"border-radius"].location != NSNotFound);
        Expect("an unknown split or popover kind is an error",
               Contains(ErrorText(@"<column><split kind=\"drawer\"><box/><box/></split></column>"), @"inspector or bottom-panel")
               && Contains(ErrorText(@"<column><field id=\"f\" no-outlet=\"yes\"/><popover anchor=\"f\" kind=\"menu\"/></column>"), @"suggestions"));
      }

      /* <avatar-group> (deployment's T6). */
      {
        TRBoxView *gb = Load(@"<column><avatar-group id=\"g\" no-outlet=\"yes\" max=\"3\">"
          @"<avatar name=\"Jordan Lee\"/><avatar name=\"Sam Rivera\"/><avatar name=\"Host agent\"/>"
          @"<avatar name=\"Build agent\"/><avatar name=\"Planning agent\"/></avatar-group></column>", nil, &err);
        if (gb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        [gb setFrame: NSMakeRect(0, 0, 300, 100)];
        [gb layoutTrellis];
        NSView *g = Find(gb, @"g");
        NSView *slot = [TRLoader viewWithIdentifier: @"trslot-" inView: g];
        NSArray *avs = [slot subviews];
        NSView *more = [TRLoader viewWithIdentifier: @"tr-avatar-group-more" inView: g];
        NSTextField *moreText = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-avatar-group-more-text" inView: g];
        BOOL sized = [avs count] == 5 && NSWidth([avs[0] frame]) == 24 && NSHeight([avs[1] frame]) == 24;
        NSRect a0 = TestRectIn(gb, avs[0]), a1 = TestRectIn(gb, avs[1]);
        BOOL overlaps = fabs((NSMaxX(a0) - NSMinX(a1)) - 6) < 0.5;
        BOOL hiddenPast = [(TRBoxView *)slot isSubviewHidden: avs[3]] && [(TRBoxView *)slot isSubviewHidden: avs[4]]
                          && ![(TRBoxView *)slot isSubviewHidden: avs[2]];
        Expect("avatar-group: avatars take the group's size (24) and each overlaps the last by a quarter",
               sized && overlaps);
        if (!(sized && overlaps)) printf("     a0 %s a1 %s\n", [NSStringFromRect(a0) UTF8String], [NSStringFromRect(a1) UTF8String]);
        Expect("...past max they hide and a +N circle counts them, and the stack has one name",
               hiddenPast && [[moreText stringValue] isEqualToString: @"+2"] && ![more isHidden]
               && [[g tr_accessibilityLabel] isEqualToString: @"Jordan Lee, Sam Rivera, Host agent and 2 more"]);
        NSUInteger overlapFindings = 0;
        for (TRLintFinding *f in TRLintFindingsForView(gb, NSMakeSize(300, 100)))
          if ([f.rule isEqualToString: @"overlap"]) overlapFindings++;
        Expect("...and the lint knows the overlap is meant", overlapFindings == 0);
        TRBoxView *two = Load(@"<column><avatar-group id=\"g2\" no-outlet=\"yes\"><avatar name=\"Ana Ruiz\"/><avatar name=\"Lee Chen\"/></avatar-group></column>", nil, &err);
        Expect("...no +N within max", [[TRLoader viewWithIdentifier: @"tr-avatar-group-more" inView: Find(two, @"g2")] superview] != nil
               && [(TRBoxView *)[[TRLoader viewWithIdentifier: @"tr-avatar-group-more" inView: Find(two, @"g2")] superview]
                   isSubviewHidden: [TRLoader viewWithIdentifier: @"tr-avatar-group-more" inView: Find(two, @"g2")]]);
        TRBoxView *eb = Load(@"<column style=\"width: 160px\"><row-list><list-row id=\"el\" no-outlet=\"yes\" title=\"Build agent\" "
                             @"subtitle=\"Wants to run a script on the test server. Allow it?\"/></row-list></column>", nil, &err);
        [eb setFrame: NSMakeRect(0, 0, 160, 100)];
        [eb layoutTrellis];
        NSDictionary *tree = TRFrameTreeForView(eb);
        NSMutableArray *walk = [NSMutableArray arrayWithObject: tree];
        BOOL subtitleMarked = NO;
        while ([walk count])
          {
            NSDictionary *nd = walk[0]; [walk removeObjectAtIndex: 0];
            if ([nd[@"text"] hasPrefix: @"Wants"] && [nd[@"ellipsizes"] boolValue]) subtitleMarked = YES;
            if (nd[@"children"]) [walk addObjectsFromArray: nd[@"children"]];
          }
        Expect("a list-row's subtitle is meant to end in an ellipsis: the frame dump says so", subtitleMarked);
        NSUInteger clippedFindings = 0;
        for (TRLintFinding *f in TRLintFindingsForView(eb, NSMakeSize(160, 100)))
          if ([f.rule isEqualToString: @"clipped-text"]) clippedFindings++;
        Expect("...so the lint doesn't call the narrow row's cut subtitle clipped", clippedFindings == 0);
        Expect("an avatar-group holds only avatars",
               Contains(ErrorText(@"<column><avatar-group><label>x</label></avatar-group></column>"), @"only <avatar>"));
      }

      /* <disclosure> and a foldable row-list (deployment's T3, T2). */
      {
        Owner *fo = [Owner new];
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRFold test-architects"];
        NSString *src = @"<column style=\"width: 400px\">"
          @"<disclosure id=\"d\" no-outlet=\"yes\" title=\"Asked the Build agent · 4 min\" action=\"pickRow:\">"
          @"<label id=\"ans\" no-outlet=\"yes\">Yes, about a day.</label></disclosure>"
          @"<row-list id=\"arch\" no-outlet=\"yes\" heading=\"Architects\" count=\"6\" folded=\"yes\" autosave=\"test-architects\">"
          @"<list-row id=\"r1\" no-outlet=\"yes\" title=\"Planning agent\"/></row-list>"
          @"<row-list id=\"plain\" no-outlet=\"yes\" heading=\"Needs you\"><list-row title=\"Build agent\"/></row-list>"
          @"</column>";
        TRBoxView *fb = Load(src, fo, &err);
        if (fb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        NSWindow *fw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [fw setReleasedWhenClosed: NO];
        [fb setFrame: NSMakeRect(0, 0, 400, 400)];
        [fw setContentView: fb];
        [fb layoutTrellis];
        TRBoxView *d = (TRBoxView *)Find(fb, @"d");
        NSView *ans = Find(fb, @"ans");
        NSButton *dt = (NSButton *)[TRLoader viewWithIdentifier: @"tr-fold-toggle" inView: d];
        BOOL (^shown)(NSView *) = ^BOOL(NSView *x) {
          for (NSView *y = x; y != nil && y != fb; y = [y superview])
            if ([y window] == nil || ([[y superview] isKindOfClass: [TRBoxView class]] && [(TRBoxView *)[y superview] isSubviewHidden: y]))
              return NO;
          return YES;
        };
        BOOL closedFirst = !shown(ans) && ![[d tr_roleValueForProp: @"expanded"] boolValue];
        [dt performClick: nil];
        [fb layoutTrellis];
        Expect("disclosure: closed at first; its button opens it, sends its action from the disclosure, keeps its title",
               closedFirst && shown(ans) && [[d tr_roleValueForProp: @"expanded"] boolValue]
               && fo.picked == d && [[dt title] hasPrefix: @"Asked the Build agent"] && [dt image] != nil);
        /* A click at the far end of the head line closes it again. */
        NSView *head = [dt superview];
        NSRect hr = [head convertRect: [head bounds] toView: nil];
        NSPoint p = NSMakePoint(NSMaxX(hr) - 3, NSMidY(hr));
        NSView *hit = [[fw contentView] hitTest: [[[fw contentView] superview] convertPoint: p fromView: nil]];
        NSEvent *down = [NSEvent mouseEventWithType: NSEventTypeLeftMouseDown location: p modifierFlags: 0 timestamp: 0
                                       windowNumber: [fw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
        NSEvent *up = [NSEvent mouseEventWithType: NSEventTypeLeftMouseUp location: p modifierFlags: 0 timestamp: 0
                                     windowNumber: [fw windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 0];
        [hit mouseDown: down];
        [hit mouseUp: up];
        [fb layoutTrellis];
        Expect("...the whole head line is the click target", !shown(ans) && ![[d tr_roleValueForProp: @"expanded"] boolValue]);
        TRBoxView *arch = (TRBoxView *)Find(fb, @"arch"), *plain = (TRBoxView *)Find(fb, @"plain");
        NSView *r1 = Find(fb, @"r1");
        NSButton *at = (NSButton *)[TRLoader viewWithIdentifier: @"tr-fold-toggle" inView: arch];
        NSButton *pt = (NSButton *)[TRLoader viewWithIdentifier: @"tr-fold-toggle" inView: plain];
        BOOL foldedFirst = !shown(r1);
        [at performClick: nil];
        [fb layoutTrellis];
        Expect("row-list folded=\"yes\": its rows start folded and its chevron opens them, named by the heading",
               foldedFirst && shown(r1) && ![[arch tr_roleValueForProp: @"folded"] boolValue]
               && [[at tr_accessibilityLabel] isEqualToString: @"Architects"]);
        Expect("...a row-list without folded= has no chevron", pt != nil && !shown(pt));
        TRBoxView *again = Load(src, fo, &err);
        Expect("...autosave= brings back the state the user left it in",
               ![[(TRBoxView *)Find(again, @"arch") tr_roleValueForProp: @"folded"] boolValue]);
        [[NSUserDefaults standardUserDefaults] removeObjectForKey: @"TRFold test-architects"];
        /* A pack whose row-list template predates folding (Adwaita's PR
           158): the loader adds the chevron after the heading and count. */
        TRRolePack *op = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><component name=\"row-list\">"
          @"<prop name=\"heading\" type=\"string\" default=\"\"/><prop name=\"count\" type=\"string\" default=\"\"/>"
          @"<column><row id=\"oh\"><label>{heading}</label><label>{count}</label><box style=\"flex-grow: 1\"/>"
          @"<row><slot name=\"heading-end\"/></row></row><column><slot/></column></column>"
          @"</component></components>" name: @"old pack" error: &err];
        [TRRolePack registerPack: op forTheme: [TRRolePack activeThemeName]];
        TRBoxView *ob = Load(@"<column><row-list id=\"ol\" no-outlet=\"yes\" heading=\"Legacy\" count=\"2\" folded=\"yes\">"
                             @"<list-row id=\"or1\" no-outlet=\"yes\" title=\"Old importer\"/></row-list></column>", nil, &err);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        [ob setFrame: NSMakeRect(0, 0, 400, 200)];
        [ob layoutTrellis];
        NSButton *ot = (NSButton *)[TRLoader viewWithIdentifier: @"tr-fold-toggle" inView: Find(ob, @"ol")];
        NSArray *ohs = [[ot superview] subviews];
        BOOL placed = [ot isKindOfClass: [NSButton class]] && [ohs count] == 5 && ohs[2] == ot && [ot image] != nil;
        BOOL wasFolded = [(TRBoxView *)[[Find(ob, @"or1") superview] superview] isSubviewHidden: [Find(ob, @"or1") superview]]
                         || [[Find(ob, @"or1") superview] isHidden];
        [ot performClick: nil];
        Expect("...a pack template without a toggle gets a chevron after the heading and count, and it works",
               placed && ![[Find(ob, @"ol") tr_roleValueForProp: @"folded"] boolValue]);
        if (!placed) printf("     ot %p subviews %lu wasFolded %d\n", ot, (unsigned long)[ohs count], wasFolded);
        Expect("a disclosure needs a title",
               Contains(ErrorText(@"<column><disclosure><label>x</label></disclosure></column>"), @"title"));
        [fw close];
      }

      /* Fold-back (deployment): <fold-button split=> shows only while the
         split's pane is folded; it shows the pane over the content, and
         Esc, a nav-item pick or room again puts it back. */
      {
        Owner *ko = [Owner new];
        TRBoxView *kb = Load(@"<column style=\"width: 100%; height: 100%\">"
          @"<row id=\"hdr\" no-outlet=\"yes\" style=\"height: 32px\"><fold-button id=\"fbs\" no-outlet=\"yes\" split=\"outer2\"/>"
          @"<fold-button id=\"fbi\" no-outlet=\"yes\" split=\"inner2\"/></row>"
          @"<split id=\"outer2\" no-outlet=\"yes\" kind=\"sidebar\" collapse-below=\"auto\" style=\"flex: 1\">"
          @"<nav-sidebar id=\"side2\" no-outlet=\"yes\" style=\"width: 240px\"><nav-item id=\"ni2\" no-outlet=\"yes\" title=\"Agents\" action=\"go:\" arg=\"agents\"/></nav-sidebar>"
          @"<split id=\"inner2\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"auto\">"
          @"<column style=\"flex-grow: 1\"><label>Agents</label></column>"
          @"<column id=\"insp2\" no-outlet=\"yes\" style=\"width: 380px\"><label>Planning agent</label></column>"
          @"</split></split></column>", ko, &err);
        if (kb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        NSWindow *kw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1200, 500)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
        [kw setReleasedWhenClosed: NO];
        [kw setContentView: kb];
        [kw orderFront: nil];
        /* The root's own width, not the window's: macOS fits a titled
           window to the screen, which may be narrower than 1200. */
        [kb setFrame: NSMakeRect(0, 0, 1200, 500)];
        [kb layoutTrellis];
        TRSplitView *outer = (TRSplitView *)Find(kb, @"outer2"), *inner = (TRSplitView *)Find(kb, @"inner2");
        TRFoldButton *fbs = (TRFoldButton *)Find(kb, @"fbs"), *fbi = (TRFoldButton *)Find(kb, @"fbi");
        TRBoxView *hdr = (TRBoxView *)Find(kb, @"hdr");
        NSView *side = Find(kb, @"side2");
        BOOL wideHidden = [hdr isSubviewHidden: fbs] && [hdr isSubviewHidden: fbi] && [outer foldedPane] == nil;
        [kw setContentSize: NSMakeSize(800, 500)];
        [kb setFrame: NSMakeRect(0, 0, 800, 500)];
        [kb layoutTrellis];
        BOOL sideButton = ![hdr isSubviewHidden: fbs] && [hdr isSubviewHidden: fbi] && [outer foldedPane] == side
                          && [[fbs tr_accessibilityLabel] isEqualToString: @"Show sidebar"];
        Expect("fold-button: hidden while nothing is folded; at 800 the sidebar's button shows, the inspector's doesn't",
               wideHidden && sideButton);
        if (!(wideHidden && sideButton))
          printf("     wide (window %.0f): buttons hidden %d %d, folded %s; at 800: %d %d, folded %s, label %s\n",
                 NSWidth([[kw contentView] frame]), wideHidden, [hdr isSubviewHidden: fbi],
                 [[outer foldedPane] description].UTF8String ?: "nil", ![hdr isSubviewHidden: fbs], [hdr isSubviewHidden: fbi],
                 [outer foldedPane] == side ? "side" : "other", [[fbs tr_accessibilityLabel] UTF8String] ?: "nil");
        [fbs performClick: nil];
        BOOL dimmed = NO;
        for (NSView *x in [[outer superview] subviews])
          if ([NSStringFromClass([x class]) isEqualToString: @"TRFoldDim"] && NSEqualRects([x frame], [outer frame])) dimmed = YES;
        BOOL over = [outer isFoldedPaneShown] && [side window] != nil && [side window] != kw
                    && fabs(NSWidth([[side window] frame]) / K([side window]) - 240) < 1 && dimmed;
        Expect("...its click shows the sidebar over the content at its own width, the content lightly dimmed", over);
        NSButton *pick = (NSButton *)[TRLoader viewWithIdentifier: @"tr-nav-item-title" inView: Find(kb, @"ni2")];
        if (![pick isKindOfClass: [NSButton class]])
          for (NSView *b in [Find(kb, @"ni2") subviews]) if ([b isKindOfClass: [NSButton class]]) pick = (NSButton *)b;
        ko.went = nil;
        [pick performClick: nil];
        [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
        BOOL undimmed = YES;
        for (NSView *x in [[outer superview] subviews])
          if ([NSStringFromClass([x class]) isEqualToString: @"TRFoldDim"]) undimmed = NO;
        Expect("...picking a place in it sends the action and puts the sidebar back, undimmed",
               [ko.went isEqualToString: @"agents"] && ![outer isFoldedPaneShown] && [side superview] == nil && undimmed);
        [kw setContentSize: NSMakeSize(600, 500)];
        [kb setFrame: NSMakeRect(0, 0, 600, 500)];
        [kb layoutTrellis];
        [fbi performClick: nil];
        NSView *insp = Find(kb, @"insp2");
        NSWindow *iw = [insp window];
        BOOL instead = [inner isFoldedPaneShown] && iw != nil && iw != kw && fabs(NSWidth([iw frame]) / K(iw) - 380) < 1
                       && [TRLoader viewWithIdentifier: @"tr-fold-back" inView: [iw contentView]] != nil
                       && [[fbi tr_accessibilityLabel] isEqualToString: @"Show details"];
        Expect("...at 600 the inspector's button shows it over the content at its width, with a back button",
               instead);
        [inner hideFoldedPane];
        [kw setContentSize: NSMakeSize(450, 500)];
        [kb setFrame: NSMakeRect(0, 0, 450, 500)];
        [kb layoutTrellis];
        [fbi performClick: nil];
        Expect("...and at 450, wider than most of the split, instead of the content",
               [inner isFoldedPaneShown] && fabs(NSWidth([[insp window] frame]) / K([insp window]) - 450) < 1);
        [inner hideFoldedPane];
        [kw setContentSize: NSMakeSize(1200, 500)];
        [kb setFrame: NSMakeRect(0, 0, 1200, 500)];
        [kb layoutTrellis];
        Expect("...and wide again both panes are back in their splits and the buttons hide",
               [side superview] == outer && [insp superview] == inner && [hdr isSubviewHidden: fbs] && [hdr isSubviewHidden: fbi]);
        Expect("a fold-button needs split=", Contains(ErrorText(@"<column><fold-button/></column>"), @"split="));
        [kw close];
      }

      /* <split kind="bottom-panel"> (deployment's T4): stacked, the last
         pane is the panel with the theme's look; closed and opened again
         it keeps its height, and its view lives on while closed. */
      {
        TRBoxView *pb = Load(@"<column style=\"width: 100%; height: 100%\">"
          @"<split id=\"bp\" no-outlet=\"yes\" kind=\"bottom-panel\" style=\"flex: 1\">"
          @"<column id=\"content\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Agents</label></column>"
          @"<column id=\"term\" no-outlet=\"yes\" style=\"height: 200px\"><field id=\"cmd\" no-outlet=\"yes\" style=\"width: 200px\"/></column>"
          @"</split></column>", nil, &err);
        if (pb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        [pb setFrame: NSMakeRect(0, 0, 600, 600)];
        [pb layoutTrellis];
        TRSplitView *bp = (TRSplitView *)Find(pb, @"bp");
        TRBoxView *term = (TRBoxView *)Find(pb, @"term");
        NSView *content = Find(pb, @"content");
        NSDictionary *td = [term.node.style otherDeclarations];
        BOOL stacked = [bp direction] == TRSplitDirectionColumn && NSHeight([term frame]) == 200
                       && NSWidth([term frame]) == 600 && NSHeight([content frame]) > 300;
        Expect("split kind=bottom-panel: stacked, the panel last at its height, with the theme's panel look",
               stacked && td[@"background-color"] != nil && [content isKindOfClass: [TRBoxView class]]
               && [((TRBoxView *)content).node.style otherDeclarations][@"background-color"] == nil);
        [bp setDividerPositions: @[ @(600 - 260 - [bp dividerThickness]) ]];
        [bp setHidden: YES forPane: term];
        [pb setFrame: NSMakeRect(0, 0, 700, 700)];
        [pb layoutTrellis];
        BOOL closedFills = [bp isPaneHidden: term] && [term superview] == nil && NSHeight([content frame]) == 700;
        [bp setHidden: NO forPane: term];
        [pb layoutTrellis];
        Expect("...closed, the content fills and the panel's view lives on; opened again it keeps the height it was dragged to",
               closedFills && [term superview] == bp && fabs(NSHeight([term frame]) - 260) < 1);
        if (!(closedFills && fabs(NSHeight([term frame]) - 260) < 1))
          printf("     closedFills %d term h %g\n", closedFills, NSHeight([term frame]));
        /* The keyboard goes back into a panel that had it when it closed. */
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 600) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [pw setReleasedWhenClosed: NO];
        [pb removeFromSuperview];
        [pw setContentView: pb];
        [pb layoutTrellis];
        NSTextField *cmd = (NSTextField *)Find(pb, @"cmd");
        [pw makeFirstResponder: cmd];
        id frIn = [pw firstResponder];
        BOOL typingThere = frIn == cmd || ([frIn isKindOfClass: [NSText class]] && [(NSText *)frIn delegate] == (id)cmd);
        [bp setHidden: YES forPane: term];
        id frOut = [pw firstResponder];
        BOOL leftPanel = !([frOut isKindOfClass: [NSView class]] && [(NSView *)frOut isDescendantOf: term]);
        [bp setHidden: NO forPane: term];
        id frBack = [pw firstResponder];
        BOOL backInPanel = frBack == cmd || ([frBack isKindOfClass: [NSText class]] && [(NSText *)frBack delegate] == (id)cmd);
        Expect("...closed while typing in it, the keyboard leaves the panel; opened again, it goes back to where it was",
               typingThere && leftPanel && backInPanel);
        [pw close];
        Expect("...and direction=\"row\" with it is an error",
               Contains(ErrorText(@"<column><split kind=\"bottom-panel\" direction=\"row\"><box/><box/></split></column>"), @"stacks"));
      }

      /* collapse-below="auto", nested (deployment's Agents screen): the
         outer sidebar folds first, then the inner inspector; the main
         content never gets squeezed to nothing. */
      {
        TRBoxView *nb = Load(@"<row>"
          @"<split id=\"outer\" no-outlet=\"yes\" kind=\"sidebar\" collapse-below=\"auto\" style=\"flex: 1\">"
          @"<column id=\"side\" no-outlet=\"yes\" style=\"width: 240px\"><label>Today</label></column>"
          @"<split id=\"inner\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"auto\">"
          @"<column id=\"list\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Agents</label></column>"
          @"<column id=\"insp\" no-outlet=\"yes\" style=\"width: 380px\"><label>Planning agent</label></column>"
          @"</split></split></row>", nil, &err);
        if (nb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        TRSplitView *outer = (TRSplitView *)Find(nb, @"outer"), *inner = (TRSplitView *)Find(nb, @"inner");
        NSView *side = Find(nb, @"side"), *insp = Find(nb, @"insp"), *list = Find(nb, @"list");
        CGFloat widths[] = {1200, 800, 600, 1200};
        BOOL sideShown[4], inspShown[4];
        CGFloat listW[4];
        for (int i = 0; i < 4; i++)
          {
            [nb setFrame: NSMakeRect(0, 0, widths[i], 400)];
            [nb layoutTrellis];
            sideShown[i] = ![outer isPaneHidden: side];
            inspShown[i] = ![inner isPaneHidden: insp];
            listW[i] = NSWidth([list frame]);
          }
        Expect("collapse-below=auto: wide, all three panes show",
               sideShown[0] && inspShown[0] && listW[0] >= 360);
        Expect("...at 800 the outer sidebar folds first and the inspector stays",
               !sideShown[1] && inspShown[1] && listW[1] >= 360);
        Expect("...at 600 the inspector folds too and the list fills the window",
               !sideShown[2] && !inspShown[2] && listW[2] >= 590);
        Expect("...and wide again, both come back", sideShown[3] && inspShown[3]);
        Expect("collapse-below takes px or auto",
               Contains(ErrorText(@"<row><split kind=\"sidebar\" collapse-below=\"wide\"><column/><column/></split></row>"), @"or auto"));
      }

      /* -tr-system(key, fallback). */
      {
        NSColorList *sys = [NSColorList colorListNamed: @"System"];
        NSString *anyKey = [[sys allKeys] firstObject];
        NSColor *fb = TRColorFromCSS(@"-tr-system(noSuchThemeColour, #ff0000)");
#ifdef GNUSTEP
        NSColor *fbRGB = [fb colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
        /* CSS colours are sRGB; in Generic RGB #ff0000's red is 0.986. */
        NSColor *fbRGB = [fb colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
        Expect("-tr-system: a key the theme lacks gives the fallback", fbRGB != nil && [fbRGB redComponent] > 0.99 && [fbRGB greenComponent] < 0.01);
        Expect("-tr-system: a key the list has gives its colour (case kept)",
               anyKey == nil || [TRColorFromCSS([NSString stringWithFormat: @"-tr-system(%@)", anyKey]) isEqual: [sys colorWithKey: anyKey]]);
        Expect("-tr-system without a fallback for a missing key is nil", TRColorFromCSS(@"-tr-system(noSuchThemeColour)") == nil);
      }

      /* The roles lint. */
      {
        TRMarkupDocument *rd = [TRMarkupDocument documentWithString:
          @"<column>\n"
          @"  <tag kind=\"accent\" style=\"background-color: #ff0000; margin: 4px\">x</tag>\n"
          @"  <button kind=\"primary\" style=\"border-radius: 0; flex-grow: 1\">Send</button>\n"
          @"  <button kind=\"destructive\">Delete</button>\n"
          @"  <button kind=\"destructive\" confirm=\"Delete 3 messages?\">Delete</button>\n"
          @"  <dialog title=\"Unsaved\"><button kind=\"destructive\">Close without saving</button></dialog>\n"
          @"  <window-header title=\"Inbox\"><button kind=\"secondary\">Find</button>"
          @"<button kind=\"primary\" style=\"order: 2\">New</button></window-header>\n"
          @"  <card style=\"gap: 4px; width: 200px\"/>\n"
          @"</column>" name: @"lint.trellis" error: NULL];
        NSArray *rf = TRRolesFindings(rd);
        NSMutableArray *msgs = [NSMutableArray array];
        NSUInteger errs = 0, warns = 0;
        for (NSDictionary *f in rf)
          {
            [msgs addObject: [NSString stringWithFormat: @"%@:%@ %@", f[@"line"], f[@"severity"], f[@"message"]]];
            if ([f[@"severity"] isEqual: @"error"]) errs++; else warns++;
          }
        BOOL bg = NO, radius = NO, margin = NO, cardLayout = NO, packKind = NO;
        for (NSString *m in msgs)
          {
            if (Contains(m, @"<tag>: background-color")) bg = YES;
            if (Contains(m, @"kind=\"primary\">: border-radius")) radius = YES;
            if (Contains(m, @"margin")) margin = YES;
            if (Contains(m, @"<card>")) cardLayout = YES;
            if (Contains(m, @"padding")) packKind = YES;   /* the pack's own declarations aren't the author's */
          }
        Expect("roles lint: look properties on a role and a kinded button are errors; layout ones aren't",
               bg && radius && !margin && !cardLayout && !packKind && errs == 2);
        Expect("roles lint: destructive without confirm=, header secondary without icon=, order: in a header (3 warnings)",
               warns == 3);
        if (errs != 2 || warns != 3) for (NSString *m in msgs) printf("     %s\n", [m UTF8String]);
        TRInspectOptions *ro = [TRInspectOptions new];
        ro.roles = YES;
        TRElementRegistry *sh = [TRElementRegistry new];
        [sh registerComponentsFromString: @"<component name=\"badge\"><row/></component>" name: @"app" error: NULL];
        ro.registry = sh;
        TRMarkupDocument *od = [TRMarkupDocument documentWithString: @"<column><tag kind=\"accent\" style=\"color: red\">x</tag></column>"
                                                               name: @"o.trellis" error: NULL];
        NSUInteger roleErr = 0, shadow = 0;
        for (TRLintFinding *f in TRLintFindingsForDocument(od, @[ @400 ], ro))
          {
            if ([f.rule isEqual: @"role"] && f.severity == TRLintSeverityError) roleErr++;
            if ([f.message rangeOfString: @"shadows the role"].location != NSNotFound) shadow++;
          }
        Expect("TRInspectOptions.roles: role findings, and a warning for a registry element shadowing a role",
               roleErr == 1 && shadow == 1);
      }
      /* <inherit>: roles a pack leaves to the fallback on purpose. */
      {
        NSError *ie = nil;
        TRRolePack *ip = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><inherit roles=\"avatar, avatar-group\"/><inherit role=\"disclosure\"/>"
          @"<component name=\"tag\"><prop name=\"text\" type=\"string\" default=\"\"/><row><label>{text}</label></row></component></components>" name: @"inherit pack" error: &ie];
        if (ip == nil) printf("     inherit pack: %s\n", [[ie localizedDescription] UTF8String]);
        Expect("<inherit roles=/role=>: the pack loads and lists avatar, avatar-group and disclosure",
               ip != nil && [ip.inheritedRoles isEqual: [NSSet setWithObjects: @"avatar", @"avatar-group", @"disclosure", nil]]);
        NSString *theme = [TRRolePack activeThemeName];
        PinRolePack(@"none");   /* over the fallback alone: the macOS pack inherits card itself */
        [TRRolePack registerPack: ip forTheme: theme];
        Expect("...an inherited role reports as a choice for the active theme; one the pack defines (tag) or just lacks (card) doesn't",
               [TRRolePack isRoleInheritedForActiveTheme: @"avatar"] && ![TRRolePack isRoleInheritedForActiveTheme: @"tag"]
               && ![TRRolePack isRoleInheritedForActiveTheme: @"card"]);
        [TRRolePack registerPack: nil forTheme: theme];
        PinRolePack(nil);
        TRRolePack *ap = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" inherit-roles=\"person, avatar\"/>" name: @"attr pack" error: &ie];
        Expect("...also as inherit-roles= on <components> (an attribute 0.13.x ignores)",
               [ap.inheritedRoles isEqual: [NSSet setWithObjects: @"person", @"avatar", nil]]);
        NSError *be = nil;
        TRRolePack *bp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><inherit roles=\"avatar, avtar\"/></components>" name: @"typo pack" error: &be];
        Expect("...and a name that isn't a role is skipped, naming it (since 0.14.2; it failed the load before)",
               bp != nil && [bp.inheritedRoles isEqual: [NSSet setWithObject: @"avatar"]]
               && [[TRRolePack lastLoadSkipped] containsObject: @"inherit avtar"]);
      }
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "ROLES FAIL" : "ROLES OK");
  return gFail ? 1 : 0;
}
