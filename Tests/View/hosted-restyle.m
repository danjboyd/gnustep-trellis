/* Restyling reaches what's shown outside the page's own views (0.15,
   headless): a page's bound value and class in the content of a
   <popover> (closed, open, and opened again), a <preview>, a <dialog>, a
   <toast> and a <window-header>, and in a split's hidden pane; an open
   pop-over fits its new content; and what a host adds to a style (the
   pack's header and toast buttons, a selected row, a pane in the fold's
   overlay) is there after it. Prints HOSTEDRESTYLE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"
#import "TRPreview.h"
#import "TRSplitView.h"
#import "TRNode.h"
#import "TRStyle.h"
#import "TRRoles.h"

@interface TRSplitView (Test)
- (BOOL)tr_isSlidingFoldedPane;
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSString *size;
@property (nonatomic) BOOL on, open;
@end
@implementation Model
@end

@interface Owner : NSObject
@end
@implementation Owner
- (void)act:(id)s { (void)s; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static TRBoxView *gRoot;
static NSView *V(NSView *in, NSString *ident)
{
  NSView *v = [TRLoader viewWithIdentifier: ident inView: in];
  if (v == nil) printf("     no %s\n", [ident UTF8String]);
  return v;
}

static NSWindow *Show(NSString *src, Model *m)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"h.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  static Owner *owner;
  owner = [Owner new];
  gRoot = d ? [TRLoader loadDocument: d owner: owner options: o error: &err] : nil;
  if (gRoot == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400) styleMask: NSWindowStyleMaskTitled
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 600, 400)];
  [gRoot layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  Turn();
  return w;
}

/* The width a view's style asks for, wherever it's shown. */
static double Asks(NSView *v)
{
  NSView *sup = [v superview];
  TRNode *n = [sup isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sup nodeForSubview: v] : nil;
  if (n == nil && [v isKindOfClass: [TRBoxView class]]) n = ((TRBoxView *)v).node;
  return n ? n.style.width.value : -1;
}

static NSString *StyleOf(NSView *v)
{
  NSView *sup = [v superview];
  TRNode *n = [sup isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sup nodeForSubview: v] : nil;
  if (n == nil && [v isKindOfClass: [TRBoxView class]]) n = ((TRBoxView *)v).node;
  return [NSString stringWithFormat: @"%@ %@", [n.style description], [n.style otherDeclarations]];
}

static void Popovers(void)
{
  Model *m = [Model new];
  m.size = @"30px";
  NSWindow *w = Show(@"<style>.v { width: var(--size); height: var(--size) } .c { width: 10px; height: 5px } .page.on .c { width: 90px }</style>"
    @"<column class=\"page\" style=\"--size: 5px; align-items: flex-start\" bind-class=\"on: on\" bind-var=\"--size: size\">"
    @"<box id=\"y\" no-outlet=\"yes\" class=\"v\"/><label id=\"at\" no-outlet=\"yes\">Anchor</label>"
    @"<popover id=\"pop\" no-outlet=\"yes\" anchor=\"at\" style=\"width: 200px\"><row id=\"r1\" no-outlet=\"yes\"><box id=\"p\" no-outlet=\"yes\" class=\"v\"/>"
    @"<box id=\"c\" no-outlet=\"yes\" class=\"c\"/><label id=\"t\" no-outlet=\"yes\">One</label></row><row id=\"r2\"  no-outlet=\"yes\"><label>Two</label></row></popover>"
    @"<preview id=\"pre\" no-outlet=\"yes\"><box id=\"q\" no-outlet=\"yes\" class=\"v\"/></preview></column>", m);
  TRPopover *pop = (TRPopover *)V(gRoot, @"pop");
  TRBoxView *in = [pop contentBox];
  Expect("a pop-over's content starts with the page's value", Asks(V(in, @"p")) == 30);
  m.size = @"44px";
  [TRLoader applyPendingBindings];
  [gRoot layoutTrellis];
  Expect("...and follows it while closed", NSWidth([V(gRoot, @"y") frame]) == 44 && Asks(V(in, @"p")) == 44);
  Expect("...a preview's too", Asks(V([(TRPreview *)V(gRoot, @"pre") contentBox], @"q")) == 44);
  [pop show];
  Turn();
  Expect("opened, it's laid out so", [pop isShown] && NSWidth([V(in, @"p") frame]) == 44);
  CGFloat tall = NSHeight([in frame]);
  pop.selectedIndex = 0;
  NSString *picked = StyleOf(V(in, @"r1")), *text = [[(NSTextField *)V(in, @"t") textColor] description];
  m.size = @"66px";
  m.on = YES;
  [TRLoader applyPendingBindings];
  [gRoot layoutTrellis];
  Turn();
  Expect("a change while it's open", NSWidth([V(in, @"p") frame]) == 66);
  Expect("...the page's class too", NSWidth([V(in, @"c") frame]) == 90);
  Expect("...it grows by as much", fabs(NSHeight([in frame]) - tall - 22) < 0.51);
  Expect("...the selected row still looks it", [StyleOf(V(in, @"r1")) isEqual: picked]
         && [[[(NSTextField *)V(in, @"t") textColor] description] isEqual: text]);
  [pop close];
  m.size = @"20px";
  m.on = NO;
  [TRLoader applyPendingBindings];
  [pop show];
  Turn();
  Expect("closed, changed and opened again", NSWidth([V(in, @"p") frame]) == 20 && NSWidth([V(in, @"c") frame]) == 10);
  [pop close];
  [w close];
}

static void Others(void)
{
  NSError *err = nil;
  TRRolePack *pack = [TRRolePack packWithComponentsString:
    @"<components roles-version=\"1\"><kind element=\"header-button\" name=\"primary\">padding: 0 7px; opacity: 0.9</kind>"
    @"<kind element=\"toast-button\" name=\"secondary\">padding: 0 9px; opacity: 0.8</kind></components>" name: @"t" error: &err];
  Expect("a pack with looks for those buttons", pack != nil);
  [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
  Model *m = [Model new];
  m.size = @"60px";
  NSWindow *w = Show(@"<style>.v { width: var(--size) }</style>"
    @"<column style=\"--size: 5px\" bind-class=\"on: on\" bind-var=\"--size: size\">"
    @"<window-header id=\"hdr\" no-outlet=\"yes\" title=\"T\"><button id=\"hb\" no-outlet=\"yes\" kind=\"primary\" class=\"v\" action=\"act:\">New</button></window-header>"
    @"<label>Body</label>"
    @"<dialog id=\"dlg\" no-outlet=\"yes\" title=\"Ask\"><box id=\"d\" no-outlet=\"yes\" class=\"v\"/><button id=\"db\" no-outlet=\"yes\" kind=\"primary\" action=\"act:\">OK</button></dialog>"
    @"<toast id=\"tst\" no-outlet=\"yes\" text=\"Done\"><button id=\"tb\" no-outlet=\"yes\" class=\"v\" action=\"act:\">Undo</button></toast></column>", m);
  NSArray *all = @[ @"hb", @"d", @"db", @"tb" ];
  NSMutableDictionary *was = [NSMutableDictionary dictionary];
  for (NSString *i in all) was[i] = StyleOf(V(gRoot, i));
  m.on = YES;   /* a class no rule has: every view styled again, to the same */
  [TRLoader applyPendingBindings];
  BOOL same = YES;
  for (NSString *i in all)
    if (![StyleOf(V(gRoot, i)) isEqual: was[i]])
      { printf("     %s: %s\n     was %s\n", [i UTF8String], [StyleOf(V(gRoot, i)) UTF8String], [was[i] UTF8String]); same = NO; }
  Expect("a header's, a dialog's and a toast's views are what they were, the pack's look with them", same
         && [was[@"hb"] rangeOfString: @"0.9"].length > 0 && [was[@"tb"] rangeOfString: @"0.8"].length > 0);
  m.size = @"77px";
  [TRLoader applyPendingBindings];
  Expect("a header's button follows the page's value", Asks(V(gRoot, @"hb")) == 77);
  Expect("...a dialog's content", Asks(V(gRoot, @"d")) == 77);
  Expect("...a toast's button", Asks(V(gRoot, @"tb")) == 77);
  Expect("...with the pack's look still", [StyleOf(V(gRoot, @"hb")) rangeOfString: @"0.9"].length > 0
         && [StyleOf(V(gRoot, @"tb")) rangeOfString: @"0.8"].length > 0);
  [w close];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
}

static void Panes(void)
{
  Model *m = [Model new];
  m.size = @"60px";
  NSWindow *w = Show(@"<style>.v { width: var(--size); height: 10px }</style>"
    @"<column style=\"--size: 5px\" bind-class=\"on: on\" bind-var=\"--size: size\">"
    @"<split id=\"sp\" no-outlet=\"yes\" kind=\"inspector\" collapse-below=\"1600px\" style=\"flex-grow: 1\">"
    @"<column id=\"main\" no-outlet=\"yes\" style=\"flex-grow: 1\"><label>Main</label></column>"
    @"<column id=\"side\" no-outlet=\"yes\" style=\"width: 320px; align-items: flex-start\"><box id=\"s\" no-outlet=\"yes\" class=\"v\"/></column></split></column>", m);
  TRSplitView *sp = (TRSplitView *)V(gRoot, @"sp");
  NSView *side = V(gRoot, @"side");
  [w setContentSize: NSMakeSize(1200, 500)];
  [gRoot setFrame: NSMakeRect(0, 0, 1200, 500)];
  [gRoot layoutTrellis];
  Turn();
  Expect("the pane folds", [sp foldedPane] == side && [side superview] != sp);
  m.size = @"44px";
  [TRLoader applyPendingBindings];
  Expect("a folded pane's content follows the page's value", Asks(V(gRoot, @"s")) == 44);
  [sp showFoldedPane];
  Turn();
  for (int i = 0; i < 40 && [sp tr_isSlidingFoldedPane]; i++) Turn();
  NSRect f = [side frame];
  m.on = YES;
  m.size = @"55px";
  [TRLoader applyPendingBindings];
  [gRoot layoutTrellis];
  [(TRBoxView *)[side superview] layoutTrellis];
  Expect("shown over the content, it does too", [sp isFoldedPaneShown] && [side window] != nil && [side window] != w && NSWidth([V(gRoot, @"s") frame]) == 55);
  Expect("...and still fills the overlay", NSEqualRects([side frame], f) && NSHeight(f) > 100);
  if (!NSEqualRects([side frame], f)) printf("     %s was %s\n", [NSStringFromRect([side frame]) UTF8String], [NSStringFromRect(f) UTF8String]);
  [sp hideFoldedPane];
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Popovers();
      Others();
      Panes();
    }
  printf("%s\n", gFail ? "HOSTEDRESTYLE FAIL" : "HOSTEDRESTYLE OK");
  return gFail ? 1 : 0;
}
