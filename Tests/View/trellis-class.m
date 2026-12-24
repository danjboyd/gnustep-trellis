/* Classes from code, and var() in styles set from code (0.14).
   -setTrellisClass:enabled:forSubview: changes a loaded element's class
   and runs the cascade again for it and everything inside it: rules
   that match gain their declarations, rules that no longer match lose
   theirs (a replace, not a merge), descendant rules and @container
   rules follow, style= still wins. -setStyleDeclarations: resolves
   var(--name[, fallback]) against the token table (the theme's pack
   included); one it can't resolve is dropped and logged, the rest
   apply. aimanager-next asked for both (one app, several themes: state
   classes rather than colours in code). Prints TRELLISCLASS OK. */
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

static NSColor *RGB(NSColor *c)
{
#ifdef GNUSTEP
  return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
}

static BOOL Same(NSColor *a, NSColor *b)
{
  a = RGB(a); b = RGB(b);
  return a && b && fabs([a redComponent] - [b redComponent]) < 0.01 && fabs([a greenComponent] - [b greenComponent]) < 0.01
    && fabs([a blueComponent] - [b blueComponent]) < 0.01;
}

static TRBoxView *gRoot;
static NSView *V(NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: gRoot]; }
static void Layout(void) { [gRoot layoutTrellis]; }
static CGFloat W(NSString *ident) { Layout(); return NSWidth([V(ident) frame]); }
static CGFloat H(NSString *ident) { Layout(); return NSHeight([V(ident) frame]); }
static TRBoxView *BoxOf(NSString *ident) { return (TRBoxView *)[V(ident) superview]; }
/* The short form, an exception reported instead of raised (it would
   bring up GNUstep's alert, which hangs headless). */
static void Set(TRBoxView *box, NSString *decls, NSView *view)
{
  @try { if (view) [box setStyleDeclarations: decls forSubview: view]; else [box setStyleDeclarations: decls]; }
  @catch (NSException *ex) { printf("     raised: %s\n", [[ex reason] UTF8String]); }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *src =
        @"<column id=\"root\" style=\"container-type: inline-size; align-items: flex-start\"><style>"
        @" .card { width: 100px; height: 20px; }"
        @" .card.wide { width: 200px; }"
        @" .wide .inner { width: 150px; }"
        @" .flag { width: 30px; }"
        @" .hot { color: #ff0000; font-weight: bold; }"
        @" .danger { background-color: var(--tr-state-error); }"
        @" @container (min-width: 10px) { .tall { height: 44px; } }"
        @"</style>"
        @"<row id=\"c\" class=\"card\"><label id=\"in\" class=\"inner\">x</label></row>"
        @"<label id=\"t\" style=\"width: 60px\">t</label>"
        @"<label id=\"u\">u</label>"
        @"<tag id=\"tg\" kind=\"accent\">Tag</tag>"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"tc.trellis" error: &err];
      gRoot = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (gRoot == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [gRoot setFrame: NSMakeRect(0, 0, 500, 300)];
      CGFloat inBefore = W(@"in");
      printf("     card %gx%g, inner %g\n", W(@"c"), H(@"c"), inBefore);
      Expect("starts as markup says (card 100 wide)", fabs(W(@"c") - 100) < 0.5);

      TRBoxView *cb = BoxOf(@"c");
      BOOL ok = [cb respondsToSelector: @selector(setTrellisClass:enabled:forSubview:)];
      Expect("TRBoxView has -setTrellisClass:enabled:forSubview:", ok);
      if (ok)
        {

        Expect("adding a class succeeds", [cb setTrellisClass: @"wide" enabled: YES forSubview: V(@"c")]);
        Expect("...its rule applies (card 200 wide)", fabs(W(@"c") - 200) < 0.5);
        Expect("...and descendant rules follow (inner 150 wide)", fabs(W(@"in") - 150) < 0.5);
        Expect("the classes read back", [[cb trellisClassesForSubview: V(@"c")] isEqual: (@[ @"card", @"wide" ])]);
        Expect("adding it again changes nothing", [cb setTrellisClass: @"wide" enabled: YES forSubview: V(@"c")]
               && [[cb trellisClassesForSubview: V(@"c")] isEqual: (@[ @"card", @"wide" ])]);

        Expect("removing it succeeds", [cb setTrellisClass: @"wide" enabled: NO forSubview: V(@"c")]);
        Expect("...its declarations go (card 100 again: a replace, not a merge)", fabs(W(@"c") - 100) < 0.5);
        Expect("...and the descendant's (inner back to its own width)", fabs(W(@"in") - inBefore) < 0.5);

        Expect("style= still wins over a class added from code (t stays 60)",
               [BoxOf(@"t") setTrellisClass: @"flag" enabled: YES forSubview: V(@"t")] && fabs(W(@"t") - 60) < 0.5);
        Expect("a class on a plain element applies (u 30 wide)",
               [BoxOf(@"u") setTrellisClass: @"flag" enabled: YES forSubview: V(@"u")] && fabs(W(@"u") - 30) < 0.5);

        NSTextField *uf = (NSTextField *)V(@"u");
        NSColor *was = [uf textColor];
        [BoxOf(@"u") setTrellisClass: @"hot" enabled: YES forSubview: uf];
        Expect("a class's text colour reaches a label (red)", Same([uf textColor], TRColorFromCSS(@"#ff0000")));
        [BoxOf(@"u") setTrellisClass: @"hot" enabled: NO forSubview: uf];
        Expect("...and goes when the class does (the label's own colour again)", Same([uf textColor], was));
        Expect("an @container rule follows a class from code (card 44 tall)",
               [cb setTrellisClass: @"tall" enabled: YES forSubview: V(@"c")] && fabs(H(@"c") - 44) < 0.5);
        Expect("...and goes with it (20 tall)",
               [cb setTrellisClass: @"tall" enabled: NO forSubview: V(@"c")] && fabs(H(@"c") - 20) < 0.5);

        Expect("a rule using a token applies (danger: no unresolved var)",
               [cb setTrellisClass: @"danger" enabled: YES forSubview: V(@"c")]
               && [[cb nodeForSubview: V(@"c")].style.otherDeclarations[@"background-color"] length] > 0
               && [[cb nodeForSubview: V(@"c")].style.otherDeclarations[@"background-color"] rangeOfString: @"var("].location == NSNotFound);

        NSView *loose = [[NSView alloc] initWithFrame: NSZeroRect];
        [gRoot addSubview: loose];
        Expect("a view not from markup: NO", ![gRoot setTrellisClass: @"x" enabled: YES forSubview: loose]);
        Expect("a bad class name: NO", ![cb setTrellisClass: @"two words" enabled: YES forSubview: V(@"c")]
               && ![cb setTrellisClass: @"" enabled: YES forSubview: V(@"c")]);
        NSView *tagText = V(@"tr-tag-text");
        Expect("a part inside a role (its pack's, not the document's): NO",
               tagText != nil && ![(TRBoxView *)[tagText superview] setTrellisClass: @"flag" enabled: YES forSubview: tagText]);
        }

      /* var() in -setStyleDeclarations:. */
      TRBoxView *tb = BoxOf(@"t");
      NSString *xl = [TRMarkupDocument builtinCustomProperties][@"--tr-space-xl"];
      Set(tb, @"width: var(--tr-space-xl)", V(@"t"));
      Expect("var(--tr-space-xl) resolves in setStyleDeclarations:forSubview:", fabs(W(@"t") - [xl doubleValue]) < 0.5);
      Set(tb, @"width: var(--tr-no-such-token, 33px)", V(@"t"));
      Expect("an unknown token takes the fallback (33)", fabs(W(@"t") - 33) < 0.5);
      BOOL raised = NO;
      @try { [tb setStyleDeclarations: @"height: var(--tr-no-such-token); width: 70px" forSubview: V(@"t")]; }
      @catch (NSException *ex) { raised = YES; printf("     raised: %s\n", [[ex reason] UTF8String]); }
      Expect("an unknown token without a fallback doesn't raise; the rest apply (70)", !raised && fabs(W(@"t") - 70) < 0.5);
      NSError *verr = nil;
      Expect("...the error form says YES too (the declaration is dropped and logged)",
             [tb setStyleDeclarations: @"height: var(--tr-no-such-token)" forSubview: V(@"t") error: &verr]);
      Set(tb, @"color: var(--tr-state-error-tint-text)", V(@"t"));
      Expect("a colour token reaches the label",
             Same([(NSTextField *)V(@"t") textColor], TRColorFromCSS([TRMarkupDocument builtinCustomProperties][@"--tr-state-error-tint-text"])));
      Set(gRoot, @"padding: var(--tr-space-m, 1px)", nil);
      Expect("the root's own setStyleDeclarations: resolves var() too",
             fabs([gRoot.node.style paddingForEdge: TREdgeLeft].value - [[TRMarkupDocument builtinCustomProperties][@"--tr-space-m"] doubleValue]) < 0.5);

      /* The theme's pack sets the token: code follows it. */
      TRRolePack *p = [TRRolePack packWithComponentsString:
        @"<components roles-version=\"1\"><theme-tokens>--tr-state-info-tint-text: #123456;</theme-tokens></components>"
                                                       name: @"code token pack" error: &err];
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      [TRLoader loadDocument: [TRMarkupDocument documentWithString: @"<column/>" name: @"r.trellis" error: &err] owner: nil error: &err];
      Set(tb, @"color: var(--tr-state-info-tint-text)", V(@"t"));
      Expect("a pack's token reaches code (#123456)", Same([(NSTextField *)V(@"t") textColor], TRColorFromCSS(@"#123456")));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];

      printf(gFail ? "TRELLISCLASS FAIL\n" : "TRELLISCLASS OK\n");
    }
  return gFail ? 1 : 0;
}
