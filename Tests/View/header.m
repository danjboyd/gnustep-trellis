/* <window-header> (roles; headless):
   - it takes no space in the document;
   - in a window it sets the title and puts up a toolbar whose items are
     the header's buttons and search field, placed by kind (secondary,
     search, primary) with flexible spaces between;
   - items keep their outlets and actions, are found by id, and kinded
     ones keep their pack's styles;
   - a swap in place puts the new header up (title, items) and keeps a
     typed search; leaving the window takes the toolbar away, once the
     header is out of the window (not while it leaves);
   - errors: a second header, a child that isn't a button or search
     field, an unknown prop.
   Prints HEADER OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRViewMeasure.h"
#import "TRWindowHeader.h"
#import "TRRoles.h"
#import <objc/runtime.h>
#if defined(GNUSTEP) && __has_include(<objc/hooks.h>)
#import <objc/hooks.h>
#include <string.h>
/* Counts calls of -state whose selector types differ from the method's
   (libobjc2 logs "Calling [... -state] with incorrect signature"). */
#define TR_COUNT_STATE_MISMATCH 1
static int gStateMismatches;
static IMP (*gPrevMismatch)(Class, SEL, struct objc_slot2 *);
static IMP CountMismatch(Class c, SEL s, struct objc_slot2 *r)
{
  if (strcmp(sel_getName(s), "state") == 0) gStateMismatches++;
  return gPrevMismatch(c, s, r);
}
#endif

/* -[NSWindow setToolbar: nil] while a watched view is still in a window:
   taking the toolbar off resizes the window, which may handle events and
   rebuild cursor rects over a half-removed tree (an assertion in GNUstep
   under Adwaita). */
static IMP gSetToolbar;
static __weak NSView *gWatched;
static int gToolbarOffWhileInWindow = -1;
static void WatchSetToolbar(id self, SEL _cmd, NSToolbar *t)
{
  if (t == nil && gWatched != nil) gToolbarOffWhileInWindow = [gWatched window] != nil;
  ((void (*)(id, SEL, NSToolbar *))gSetToolbar)(self, _cmd, t);
}

static int gFail = 0;
/* A theme's -setGSThemeStyle: on segmented controls, recorded. */
static char kStyleKey;
@interface TRSegmentedControl (HeaderTestThemeStyle)
- (void)setGSThemeStyle:(NSString *)style;
- (NSString *)recordedThemeStyle;
@end
@implementation TRSegmentedControl (HeaderTestThemeStyle)
- (void)setGSThemeStyle:(NSString *)style { objc_setAssociatedObject(self, &kStyleKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
- (NSString *)recordedThemeStyle { return objc_getAssociatedObject(self, &kStyleKey); }
@end

static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, strong) NSButton *composeButton;
@property (nonatomic, strong) NSTextField *query;
@property (nonatomic) int composed;
@end
@implementation Owner
- (void)compose:(id)sender { (void)sender; self.composed++; }
- (void)find:(id)sender { (void)sender; }
@end

/* A theme's window hooks (WinUITheme): subtitle and a title-bar view. */
@interface HookWindow : NSWindow
@property (nonatomic, copy) NSString *themeSubtitle;
@property (nonatomic, strong) NSView *titlebarView;
@property (nonatomic) int titlebarCalls;
@property (nonatomic) BOOL refuse;
@end
@implementation HookWindow
- (void)setGSThemeSubtitle:(NSString *)s { self.themeSubtitle = s; }
- (BOOL)setGSThemeTitlebarAccessoryView:(NSView *)v { if (self.refuse && v) return NO; self.titlebarView = v; self.titlebarCalls++; return YES; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSString *Doc(NSString *title)
{
  return [NSString stringWithFormat:
    @"<column style=\"padding: 0\">\n"
    @"  <window-header id=\"hdr\" no-outlet=\"yes\" title=\"%@\" subtitle=\"3 unread\" gnome-search=\"end\">\n"
    @"    <button id=\"composeButton\" kind=\"primary\" action=\"compose:\">New</button>\n"
    @"    <button id=\"find\" no-outlet=\"yes\" kind=\"secondary\" icon=\"search\" action=\"find:\">Find</button>\n"
    @"    <field id=\"query\" kind=\"search\" placeholder=\"Search\"/>\n"
    @"  </window-header>\n"
    @"  <label id=\"body\" no-outlet=\"yes\">Body</label>\n"
    @"</column>", title];
}

static NSString *ErrorText(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"h.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
  return b ? nil : ([err localizedDescription] ?: @"(no message)");
}
static BOOL Contains(NSString *s, NSString *p) { return s && [s rangeOfString: p].location != NSNotFound; }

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


/* Is v in w's toolbar? On Cocoa an item's view joins the window only while
   the window is shown and the item fits in the bar (an overflowed item's
   view has no window), so look for v in the toolbar's items instead. */
static BOOL InToolbar(NSView *v, NSWindow *w)
{
#ifdef GNUSTEP
  return [v window] == w;
#else
  for (NSToolbarItem *it in [[w toolbar] items])
    if ([it view] && [v isDescendantOf: [it view]]) return YES;
  return NO;
#endif
}

int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      PinRolePack(@"none");   /* the checks up to the macOS block are the fallback's */
      /* ...under a theme pack that leaves button kinds out (a theme with no
         pack at all draws primary itself: roles.m). */
      [TRRolePack registerPack: [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"></components>" name: @"bare" error: NULL]
                      forTheme: [TRRolePack activeThemeName]];
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: Doc(@"Inbox") name: @"h.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: &err] : nil;
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      Expect("a document with a window-header loads", box != nil);
      TRWindowHeader *h = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"hdr" inView: box];
      Expect("the header is a TRWindowHeader with 3 items, kinds as written",
             [h isKindOfClass: [TRWindowHeader class]]
             && [h.itemKinds isEqual: (@[ @"primary", @"secondary", @"search" ])]);
      Expect("outlets inside the header are set", [owner.composeButton isKindOfClass: [NSButton class]]
             && [owner.query isKindOfClass: [NSTextField class]]);
      [box setFrame: NSMakeRect(0, 0, 500, 300)];
      [box layoutTrellis];
      NSView *body = [TRLoader viewWithIdentifier: @"body" inView: box];
      Expect("it takes no space: the body is at the top", NSMaxY([body frame]) > 300 - 30 || NSMinY([body frame]) < 30);
      Expect("before a window: no toolbar", h.toolbar == nil);

      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      Turn();
      NSToolbar *tb = [w toolbar];
      Expect("in a window: the header's toolbar is up, and the title is set",
             tb != nil && tb == h.toolbar && [[w title] isEqualToString: @"Inbox"]);
      NSMutableArray *order = [NSMutableArray array];
      for (NSToolbarItem *it in [tb items])
        {
          NSView *inner = [[[it view] subviews] firstObject];
          if ([[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) [order addObject: @"|"];
          else [order addObject: [inner identifier] ?: @"?"];
        }
      Expect("placed by kind: secondary, space, search, space, primary",
             [order isEqual: (@[ @"find", @"|", @"query", @"|", @"composeButton" ])]);
      if (![order isEqual: (@[ @"find", @"|", @"query", @"|", @"composeButton" ])])
        printf("     order: %s\n", [[order componentsJoinedByString: @" "] UTF8String]);
      Expect("the items are in the window, found by id from the root",
             InToolbar(owner.composeButton, w) && [TRLoader viewWithIdentifier: @"query" inView: box] == owner.query);
      [owner.composeButton performClick: nil];
      Expect("an item's action reaches the owner", owner.composed == 1);
      Expect("a primary item keeps its pack's styling (a styled cell)",
             ![[owner.composeButton cell] isMemberOfClass: [NSButtonCell class]]);
      Expect("the search field has the pack's width", NSWidth([owner.query frame]) > 150);

      h.title = @"Re: Quarterly plan";
      h.subtitle = @"Saved 11:21";
      Expect("setting the header's title while it's up retitles the window", [[w title] isEqualToString: @"Re: Quarterly plan"]);

      /* Swap in place. */
      [owner.query setStringValue: @"budget"];
      NSButton *oldCompose = owner.composeButton;
      TRMarkupDocument *d2 = [TRMarkupDocument documentWithString: Doc(@"Sent") name: @"h.trellis" error: NULL];
#ifdef TR_COUNT_STATE_MISMATCH
      gPrevMismatch = _objc_selector_type_mismatch2;
      _objc_selector_type_mismatch2 = CountMismatch;
#endif
      TRBoxView *b2 = [TRLoader replaceBox: box withDocument: d2 owner: owner options: nil error: &err];
#ifdef TR_COUNT_STATE_MISMATCH
      _objc_selector_type_mismatch2 = gPrevMismatch;
      Expect("a swap reads the buttons' state without a signature mismatch (aimanager-next)", gStateMismatches == 0);
      if (gStateMismatches) printf("     %d mismatched -state calls\n", gStateMismatches);
#endif
      Turn();
      TRWindowHeader *h2 = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"hdr" inView: b2];
      Expect("after a swap: the new header's toolbar and title",
             b2 != nil && [w toolbar] == h2.toolbar && h2.toolbar != nil && [[w title] isEqualToString: @"Sent"]);
      Expect("...with the new items in it", owner.composeButton != oldCompose && InToolbar(owner.composeButton, w)
             && !InToolbar(oldCompose, w) && [oldCompose window] == nil);
      Expect("...and the typed search kept", [[owner.query stringValue] isEqualToString: @"budget"]);

      /* Leaving the window. */
      gSetToolbar = method_setImplementation(class_getInstanceMethod([NSWindow class], @selector(setToolbar:)), (IMP)WatchSetToolbar);
      gWatched = h2;
      [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 500, 300)]];
      Turn();
      Expect("leaving the window takes the toolbar away", [w toolbar] == nil && h2.toolbar == nil);
      Expect("...once the header is out of the window, not while it is leaving",
             gToolbarOffWhileInWindow == 0);
      [w close];

      /* A primary Trellis draws (the fallback pack fills it) is as tall as
         the bar's other items, not just its padded title. One with a big
         font sets the bar's height here, so the others must match it. */
      {
        TRMarkupDocument *pd = [TRMarkupDocument documentWithString:
          @"<column><window-header id=\"ph\" no-outlet=\"yes\" title=\"Compose\">"
          @"<button id=\"pc\" no-outlet=\"yes\" kind=\"secondary\" action=\"compose:\" style=\"font-size: 22px\">Attach</button>"
          @"<button id=\"ps\" no-outlet=\"yes\" kind=\"primary\" action=\"compose:\">Send</button>"
          @"</window-header><label>Body</label></column>" name: @"p.trellis" error: &err];
        TRBoxView *pb = pd ? [TRLoader loadDocument: pd owner: owner error: &err] : nil;
        NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 300) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: YES];
        [pw setReleasedWhenClosed: NO];
        [pw setContentView: pb];
        Turn();
        TRWindowHeader *ph = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"ph" inView: pb];
        NSView *sendWrap = nil, *attachWrap = nil;
        for (NSView *it in ph.items)
          {
            NSButton *b = [[it subviews] firstObject];
            if ([[b title] isEqualToString: @"Send"]) sendWrap = it;
            if ([[b title] isEqualToString: @"Attach"]) attachWrap = it;
          }
        NSView *send = [[sendWrap subviews] firstObject];
        printf("     header items: Attach %.0f tall, Send %.0f (button %.0f)\n", NSHeight([attachWrap frame]),
               NSHeight([sendWrap frame]), NSHeight([send frame]));
        Expect("a header's primary is as tall as its tallest item, the button filling it",
               sendWrap != nil && NSHeight([attachWrap frame]) > 24 && fabs(NSHeight([sendWrap frame]) - NSHeight([attachWrap frame])) < 0.5
               && fabs(NSHeight([send frame]) - NSHeight([sendWrap frame])) < 0.5);
        [pw setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
        [pw close];
      }

      /* Two view switchers (aimanager-next's All projects bar): taken, in
         markup order, by the search. */
      {
        TRMarkupDocument *vd = [TRMarkupDocument documentWithString:
          @"<column><window-header title=\"All projects\" subtitle=\"47 projects\">"
          @"<view-switcher id=\"scopeV\" no-outlet=\"yes\"><view-item title=\"Mine\" selected=\"yes\"/><view-item title=\"Everyone\"/></view-switcher>"
          @"<view-switcher id=\"lookV\" no-outlet=\"yes\"><view-item title=\"Table\" selected=\"yes\"/><view-item title=\"List\"/></view-switcher>"
          @"<field kind=\"search\" id=\"findV\" no-outlet=\"yes\" placeholder=\"Search projects\"/>"
          @"<button id=\"filtersV\" no-outlet=\"yes\">Filters</button>"
          @"<button id=\"newV\" no-outlet=\"yes\" kind=\"primary\" slot=\"end\">New project</button></window-header></column>"
          name: @"v.trellis" error: NULL];
        NSError *verr = nil;
        TRBoxView *vb = [TRLoader loadDocument: vd owner: nil options: nil error: &verr];
        if (vb == nil) printf("     load: %s\n", [[verr localizedDescription] UTF8String]);
        Expect("a window-header takes view switchers, more than one", vb != nil);
        NSWindow *vw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 900, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [vw setReleasedWhenClosed: NO];
        [vw setContentView: vb];
        NSMutableArray *vo = [NSMutableArray array];
        for (NSToolbarItem *it in [[vw toolbar] items])
          [vo addObject: [[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ? @"|"
                         : ([[[[it view] subviews] firstObject] identifier] ?: @"?")];
        NSArray *want = @[ @"filtersV", @"|", @"scopeV", @"lookV", @"findV", @"|", @"newV" ];
        Expect("...placed by kind: the switchers in markup order just before the search", [vo isEqual: want]);
        if (![vo isEqual: want]) printf("     order: %s\n", [[vo componentsJoinedByString: @" "] UTF8String]);
        [vw close];
      }
      /* slot="end": a secondary or toggle at the trailing group. */
      {
        TRMarkupDocument *ed = [TRMarkupDocument documentWithString:
          @"<column><window-header id=\"eh\" no-outlet=\"yes\" title=\"Re: Plan\">"
          @"<button id=\"closeB\" no-outlet=\"yes\" kind=\"close\">Close</button>"
          @"<button id=\"agentB\" no-outlet=\"yes\" slot=\"end\" checked=\"no\">Agent</button>"
          @"<button id=\"sendB\" no-outlet=\"yes\" kind=\"primary\">Send</button></window-header></column>" name: @"e.trellis" error: NULL];
        TRBoxView *eb = [TRLoader loadDocument: ed owner: nil options: nil error: &err];
        NSWindow *ew = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [ew setReleasedWhenClosed: NO];
        [ew setContentView: eb];
        NSMutableArray *eo = [NSMutableArray array];
        for (NSToolbarItem *it in [[ew toolbar] items])
          [eo addObject: [[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ? @"|"
                         : ([[[[it view] subviews] firstObject] identifier] ?: @"?")];
        Expect("slot=end puts an item in the trailing group, before the primary",
               [eo isEqual: (@[ @"closeB", @"|", @"agentB", @"sendB" ])]);
        if (![eo isEqual: (@[ @"closeB", @"|", @"agentB", @"sendB" ])]) printf("     order: %s\n", [[eo componentsJoinedByString: @" "] UTF8String]);
        [ew close];

        /* A lone primary still goes to the end: the order's leading
           flexible space is kept. */
        TRMarkupDocument *ld = [TRMarkupDocument documentWithString:
          @"<column><window-header title=\"New app\"><button id=\"createB\" no-outlet=\"yes\" kind=\"primary\">Create app</button>"
          @"</window-header></column>" name: @"l.trellis" error: NULL];
        TRBoxView *lb = [TRLoader loadDocument: ld owner: nil options: nil error: &err];
        NSWindow *lw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [lw setReleasedWhenClosed: NO];
        [lw setContentView: lb];
        NSMutableArray *lo = [NSMutableArray array];
        for (NSToolbarItem *it in [[lw toolbar] items])
          [lo addObject: [[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier] ? @"|"
                         : ([[[[it view] subviews] firstObject] identifier] ?: @"?")];
        Expect("a lone primary is pushed to the end (leading flexible space kept)", [lo isEqual: (@[ @"|", @"createB" ])]);
        if (![lo isEqual: (@[ @"|", @"createB" ])]) printf("     order: %s\n", [[lo componentsJoinedByString: @" "] UTF8String]);
        [lw close];
      }

      /* Theme hooks: item kinds in identifiers, search in the title bar, subtitle. */
      {
        TRMarkupDocument *hd = [TRMarkupDocument documentWithString: Doc(@"Inbox") name: @"h.trellis" error: NULL];
        Owner *o2 = [Owner new];
        TRBoxView *hb = [TRLoader loadDocument: hd owner: o2 options: nil error: &err];
        HookWindow *hw = [[HookWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        [hw setReleasedWhenClosed: NO];
        [hw setContentView: hb];
        NSMutableArray *ids = [NSMutableArray array];
        for (NSToolbarItem *it in [[hw toolbar] items]) [ids addObject: [it itemIdentifier]];
        BOOL kinds = NO, noSearch = YES;
        for (NSString *i in ids)
          {
            if ([i hasPrefix: @"TRHeader.primary."]) kinds = YES;
            if ([i hasPrefix: @"TRHeader.search."]) noSearch = NO;
          }
        Expect("toolbar identifiers carry the item's kind (TRHeader.<kind>.…)", kinds);
        Expect("a window with -setGSThemeTitlebarAccessoryView: gets the search, which leaves the toolbar",
               noSearch && hw.titlebarCalls == 1 && [o2.query isDescendantOf: hw.titlebarView]);
        if ([hw respondsToSelector: @selector(setSubtitle:)])   /* macOS 11+: the window's own */
          Expect("the window's -setSubtitle: is preferred", hw.themeSubtitle == nil);
        else
          Expect("no -setSubtitle:: the subtitle goes to -setGSThemeSubtitle:", [hw.themeSubtitle isEqualToString: @"3 unread"]);
        [hw setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        Expect("leaving the window takes the title-bar view back (nil)", hw.titlebarView == nil && [hw toolbar] == nil);
        /* A theme that can't host it says NO: the search stays in the toolbar. */
        HookWindow *nw = [[HookWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        nw.refuse = YES;
        [nw setReleasedWhenClosed: NO];
        TRBoxView *nb = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(@"Inbox") name: @"h.trellis" error: NULL]
                                         owner: [Owner new] options: nil error: &err];
        [nw setContentView: nb];
        BOOL inBar = NO;
        for (NSToolbarItem *it in [[nw toolbar] items]) if ([[it itemIdentifier] hasPrefix: @"TRHeader.search."]) inBar = YES;
        Expect("a theme that refuses the title-bar view (NO): the search stays in the toolbar", inBar && nw.titlebarView == nil);
        [nw close];
        [hw close];
      }

      /* Swapping headers: one without a subtitle leaves the window with
         none, whichever header came before (aimanager-next). */
      {
        HookWindow *sw = [[HookWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 200) styleMask: NSWindowStyleMaskTitled
                                                         backing: NSBackingStoreBuffered defer: NO];
        [sw setReleasedWhenClosed: NO];
        NSString *(^shown)(void) = ^NSString *(void) {
          if ([sw respondsToSelector: @selector(subtitle)]) return [sw valueForKey: @"subtitle"] ?: @"";
          return sw.themeSubtitle ?: @"";
        };
        NSView *(^load)(NSString *) = ^NSView *(NSString *m) {
          NSError *e = nil;
          return [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"sw.trellis" error: NULL]
                                  owner: nil options: nil error: &e];
        };
        NSString *a = @"<column><window-header title=\"Hearing data pipeline\" subtitle=\"Projects\">"
                      @"<button no-outlet=\"yes\" kind=\"primary\">New</button></window-header></column>";
        NSString *b = @"<column><window-header title=\"Today\"/></column>";
        NSString *c = @"<column><window-header title=\"Today\">"
                      @"<button no-outlet=\"yes\" kind=\"primary\">New</button></window-header></column>";
        [sw setContentView: load(a)];
        BOOL setA = [shown() isEqualToString: @"Projects"];
        [sw setContentView: load(b)];
        BOOL clearB = [shown() length] == 0 && [[sw title] isEqualToString: @"Today"];
        [sw setContentView: load(a)];
        [sw setContentView: load(c)];
        BOOL clearC = [shown() length] == 0;
        [sw setContentView: load(a)];
        [sw setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        BOOL clearGone = [shown() length] == 0;
        /* A header that comes in before the old one leaves keeps its own. */
        NSView *holder = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 600, 200)];
        NSView *va = load(a), *vb = load(@"<column><window-header title=\"Inbox\" subtitle=\"3 unread\"/></column>");
        [sw setContentView: holder];
        [holder addSubview: va];
        [holder addSubview: vb];
        [va removeFromSuperview];
        BOOL keepsNew = [shown() isEqualToString: @"3 unread"];
        Expect("a header without a subtitle clears the one an earlier header set (title-only and with items)",
               setA && clearB && clearC);
        Expect("...a header leaving the window takes its subtitle with it, but not a newer header's",
               clearGone && keepsNew);
        if (!(setA && clearB && clearC && clearGone && keepsNew))
          printf("     setA=%d clearB=%d clearC=%d gone=%d keepsNew=%d now=\"%s\"\n", setA, clearB, clearC, clearGone, keepsNew, [shown() UTF8String]);
        [sw close];
      }

      /* view-switcher kind: scope (which items) or view (the default).
         A pack's scope kind hands the look to the theme (winuitheme:
         a SelectorBar). */
      {
        TRRolePack *sp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><kind element=\"view-switcher\" name=\"scope\">"
          @"-tr-theme-style: selector-bar</kind></components>" name: @"scope pack" error: &err];
        [TRRolePack registerPack: sp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *sb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><view-switcher id=\"sc1\" no-outlet=\"yes\" kind=\"scope\"><view-item title=\"Mine\"/><view-item title=\"Everyone\"/></view-switcher>"
          @"<view-switcher id=\"sc2\" no-outlet=\"yes\"><view-item title=\"Table\"/><view-item title=\"List\"/></view-switcher></column>"
          name: @"s.trellis" error: NULL] owner: nil options: nil error: &err];
        if (sb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        TRSegmentedControl *s1 = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"sc1" inView: sb];
        TRSegmentedControl *s2 = (TRSegmentedControl *)[TRLoader viewWithIdentifier: @"sc2" inView: sb];
        Expect("view-switcher kind=scope: the pack's theme style reaches the control; a view switcher gets none",
               [[s1 recordedThemeStyle] isEqualToString: @"selector-bar"] && [s2 recordedThemeStyle] == nil);
        NSError *kerr = nil;
        TRBoxView *bad = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><view-switcher kind=\"tabs\"><view-item title=\"A\"/></view-switcher></column>" name: @"b.trellis" error: NULL]
                                          owner: nil options: nil error: &kerr];
        Expect("...and another kind is an error naming view and scope",
               bad == nil && [[kerr localizedDescription] rangeOfString: @"use view or scope"].location != NSNotFound);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* header-title-placement="header" (winuitheme): the title and
         subtitle as the header's first item, the window's title the app's. */
      {
        TRRolePack *tp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" header-title-placement=\"header\"></components>" name: @"title pack" error: &err];
        [TRRolePack registerPack: tp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *thb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><window-header id=\"th\" no-outlet=\"yes\" title=\"All projects\" subtitle=\"47 projects\">"
          @"<button id=\"thNew\" no-outlet=\"yes\" kind=\"primary\">New project</button></window-header></column>"
          name: @"t.trellis" error: NULL] owner: nil options: nil error: &err];
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setTitle: @"Example App"];
        [tw setContentView: thb];
        TRWindowHeader *th = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"th" inView: thb];
        NSToolbarItem *firstItem = [[[tw toolbar] items] firstObject];
        NSTextField *tt = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-header-title" inView: [firstItem view]];
        NSTextField *ts = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-header-subtitle" inView: [firstItem view]];
        Expect("header-title-placement=header: the title and subtitle are the header's first item; the window keeps its title",
               [[tw title] isEqualToString: @"Example App"] && [[tt stringValue] isEqualToString: @"All projects"]
               && [[ts stringValue] isEqualToString: @"47 projects"]);
        th.title = @"Mine";
        th.subtitle = @"";
        Expect("...setting the header's title updates its label, not the window's; an empty subtitle hides",
               [[tt stringValue] isEqualToString: @"Mine"] && [[tw title] isEqualToString: @"Example App"] && [ts isHidden]);
        [tw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* header-search="button" (adwaita, deployment): one markup for both
         themes; the field opens under a search button. */
      {
        TRRolePack *sp2 = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" header-search=\"button\"></components>" name: @"search pack" error: &err];
        [TRRolePack registerPack: sp2 forTheme: [TRRolePack activeThemeName]];
        Owner *so = [Owner new];
        TRBoxView *shb = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><window-header id=\"sh\" no-outlet=\"yes\" title=\"All projects\">"
          @"<field kind=\"search\" id=\"query\" placeholder=\"Search projects\"/>"
          @"<button id=\"shNew\" no-outlet=\"yes\" kind=\"primary\">New project</button></window-header></column>"
          name: @"s.trellis" error: NULL] owner: so options: nil error: &err];
        if (shb == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
        NSWindow *sw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 200) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [sw setReleasedWhenClosed: NO];
        [sw setContentView: shb];
        [sw orderFront: nil];
        TRWindowHeader *sh = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"sh" inView: shb];
        BOOL buttonInBar = NO, fieldInBar = NO;
        for (NSToolbarItem *it in [[sw toolbar] items])
          {
            NSView *inner = [[[it view] subviews] firstObject];
            if ([[inner identifier] isEqualToString: @"tr-header-search-button"]) buttonInBar = YES;
            if (inner == owner.query || inner == so.query) fieldInBar = YES;
          }
        Expect("header-search=button: a search button in the bar, not the field; the field is still the outlet",
               buttonInBar && !fieldInBar && [so.query isKindOfClass: [NSTextField class]] && !sh.searchShown);
        [sh showSearch: nil];
        Expect("...showSearch: opens the field under it, in a panel of its own",
               sh.searchShown && [so.query window] != nil && [so.query window] != sw && [[so.query window] isVisible]);
        [[so.query window] cancelOperation: nil];
        Expect("...and Escape closes it", !sh.searchShown);
        Protocol *pp = NSProtocolFromString(@"GSThemePopoverPanel");
        Expect("...its panel (and <preview>'s) adopt GSThemePopoverPanel, found by name as the theme looks it up",
               pp != nil && class_conformsToProtocol(NSClassFromString(@"TRHeaderSearchPanel"), pp)
               && class_conformsToProtocol(NSClassFromString(@"TRPreviewPanel"), pp));
        [sw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* -tr-item-display: icon (adwaita): view-items with an icon show it
         alone, the title kept for the tooltip; without the pack, titles. */
      {
        NSString *src = @"<column><view-switcher id=\"look2\" no-outlet=\"yes\">"
                        @"<view-item title=\"Table\" icon=\"grid\"/><view-item title=\"List\" icon=\"list\"/><view-item title=\"Plain\"/></view-switcher></column>";
        TRBoxView *plainB = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"i.trellis" error: NULL] owner: nil options: nil error: &err];
        NSSegmentedControl *ps = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"look2" inView: plainB];
        TRRolePack *ip = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><kind element=\"view-switcher\" name=\"default\">-tr-item-display: icon</kind></components>"
                                                          name: @"icon pack" error: &err];
        [TRRolePack registerPack: ip forTheme: [TRRolePack activeThemeName]];
        TRBoxView *iconB = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"i.trellis" error: NULL] owner: nil options: nil error: &err];
        NSSegmentedControl *is = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"look2" inView: iconB];
        Expect("-tr-item-display: icon shows an item's icon alone; an item without one keeps its title; without the pack, titles",
               [[ps labelForSegment: 0] isEqualToString: @"Table"] && [is imageForSegment: 0] != nil
               && [[is labelForSegment: 0] length] == 0 && [[is labelForSegment: 2] isEqualToString: @"Plain"]);
        TRBoxView *onlyB = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
          @"<column><view-switcher id=\"look3\" no-outlet=\"yes\"><view-item title=\"Table\" icon=\"grid\"/>"
          @"<view-item title=\"List\" icon=\"list\"/></view-switcher></column>" name: @"o.trellis" error: NULL] owner: nil options: nil error: &err];
        id os = [TRLoader viewWithIdentifier: @"look3" inView: onlyB];
        NSSize osz = [(id<TRSizeForWidth>)os trellisSizeForWidth: 1000];
        Expect("...and an icon-only switcher measures its 34pt segments (Table | List, not clipped in the header)",
               osz.width >= 2 * 34 && [(NSSegmentedControl *)os widthForSegment: 0] == 34);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* The pack's header-button kind: icon over label, borderless. */
      {
        TRRolePack *hp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><kind element=\"header-button\" name=\"secondary\">"
          @"-tr-image-position: above; -tr-bordered: no</kind></components>" name: @"hdr pack" error: &err];
        [TRRolePack registerPack: hp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *pb = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(@"Inbox") name: @"h.trellis" error: NULL]
                                         owner: [Owner new] options: nil error: &err];
        NSButton *find = (NSButton *)[TRLoader viewWithIdentifier: @"find" inView: pb];
        Expect("header-button kind: the secondary with an icon goes icon-over-label, borderless",
               [find imagePosition] == NSImageAbove && ![find isBordered]);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* header-items="native" (fun-themes, Gumdrop): a button with icon=
         becomes a native toolbar item, the icon above its title as the
         toolbar's caption; a click, the overflow menu and the key
         equivalent press the button; the search stays a view, with no
         caption of its own. */
      {
        TRRolePack *np = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" header-items=\"native\"></components>" name: @"native pack" error: &err];
        if (np == nil) printf("     native pack: %s\n", [[err localizedDescription] UTF8String]);
        [TRRolePack registerPack: np forTheme: [TRRolePack activeThemeName]];
        Expect("header-items=native reads back", [[TRRolePack headerItemsForActiveTheme] isEqualToString: @"native"]);
        Owner *no = [Owner new];
        NSString *src = @"<column style=\"padding: 0\">"
          @"<window-header id=\"hdr\" no-outlet=\"yes\" title=\"Postbox\">"
          @"<button id=\"composeButton\" kind=\"secondary\" icon=\"plus\" action=\"compose:\">New Message</button>"
          @"<button id=\"find\" no-outlet=\"yes\" kind=\"secondary\" icon=\"back\" action=\"find:\">Reply</button>"
          @"<field id=\"query\" kind=\"search\" placeholder=\"Search messages\"/>"
          @"</window-header><label id=\"body\" no-outlet=\"yes\">Content</label></column>";
        TRBoxView *nbx = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"n.trellis" error: NULL]
                                          owner: no options: nil error: &err];
        if (nbx == nil) printf("     native doc: %s\n", [[err localizedDescription] UTF8String]);
        NSWindow *nw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
        [nw setReleasedWhenClosed: NO];
        [nw setContentView: nbx];
        Turn();
        NSToolbar *ntb = [nw toolbar];
        NSToolbarItem *compose = nil, *search = nil;
        for (NSToolbarItem *it in [ntb items])
          {
            if ([[it label] isEqualToString: @"New Message"]) compose = it;
            if ([[it itemIdentifier] hasPrefix: @"TRHeader.search."]) search = it;
          }
        Expect("native: the toolbar shows icons and labels", [ntb displayMode] == NSToolbarDisplayModeIconAndLabel);
        Expect("native: an icon button is an item with an image and its title as the label, no custom view",
               compose != nil && [compose image] != nil && [compose view] == nil);
        Expect("native: the item's image is the toolbar's size (24pt), not the button's",
               compose != nil && [[compose image] size].height >= 23);
        Expect("native: the search stays a view, its caption empty (no duplicate text)",
               search != nil && [search view] != nil && [[search label] length] == 0
               && [[search paletteLabel] isEqualToString: @"Search messages"]);
        Expect("native: the search view belongs to the window toolbar", InToolbar([search view], nw));
        int before = no.composed;
        if (compose) [NSApp sendAction: [compose action] to: [compose target] from: compose];
        Expect("native: a click presses the button (its action runs once)", no.composed == before + 1);
        NSButton *cb = no.composeButton;
        [cb setEnabled: NO];
        BOOL valid = [[compose target] respondsToSelector: @selector(validateToolbarItem:)]
                   && [(id)[compose target] validateToolbarItem: compose];
        Expect("native: a disabled button disables its item (validation)", !valid);
        [NSApp sendAction: [compose action] to: [compose target] from: compose];
        Expect("native: ...and pressing it then does nothing", no.composed == before + 1);
        [cb setEnabled: YES];
        TRWindowHeader *nh = (TRWindowHeader *)[TRLoader viewWithIdentifier: @"hdr" inView: nbx];
        [cb setKeyEquivalent: @"n"];   /* as an app sets one */
        NSUInteger cmd = [cb keyEquivalentModifierMask];
        NSEvent *ke = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: cmd
                                      timestamp: 0 windowNumber: [nw windowNumber] context: nil
                                     characters: [cb keyEquivalent] charactersIgnoringModifiers: [cb keyEquivalent]
                                      isARepeat: NO keyCode: 0];
        BOOL handled = [[nw contentView] performKeyEquivalent: ke];
        /* The header view is hidden, and AppKit offers hidden views no key
           equivalents (trellis-conformance): the root box routes them. */
        Expect("native: the button's key equivalent still presses it, through the document's root",
               [[cb keyEquivalent] length] && handled && no.composed == before + 2);
        (void)nh;
        [nw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        Expect("without the pack: back to view items", [[TRRolePack headerItemsForActiveTheme] isEqualToString: @"view"]);
        Expect("header-items= takes only view or native", [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\" header-items=\"big\"></components>" name: @"bad" error: NULL] == nil);
      }

      /* The macOS pack (Cocoa's own): native toolbar items in the same
         places, and an AppKit-drawn primary. */
      {
        [TRRolePack registerPack: [TRRolePack builtinPackNamed: @"macOS"] forTheme: [TRRolePack activeThemeName]];
        Owner *mo = [Owner new];
        TRBoxView *mbx = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Doc(@"Inbox") name: @"m.trellis" error: NULL]
                                          owner: mo options: nil error: &err];
        NSWindow *mw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 300)
                                                   styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                     backing: NSBackingStoreBuffered defer: NO];
        [mw setReleasedWhenClosed: NO];
        [mw setContentView: mbx];
        Turn();
        NSMutableArray *morder = [NSMutableArray array];
        for (NSToolbarItem *it in [[mw toolbar] items])
          {
            NSView *inner = [[[it view] subviews] firstObject];
            if ([[it itemIdentifier] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) [morder addObject: @"|"];
            else if ([it view] == nil) [morder addObject: [NSString stringWithFormat: @"item:%@", [it label]]];
            else [morder addObject: [inner identifier] ?: @"?"];
          }
        Expect("macOS pack: placed by kind, the secondary a native item (its label, no view)",
               [morder isEqual: (@[ @"item:Find", @"|", @"query", @"|", @"composeButton" ])]);
        if (![morder isEqual: (@[ @"item:Find", @"|", @"query", @"|", @"composeButton" ])])
          printf("     order: %s\n", [[morder componentsJoinedByString: @" "] UTF8String]);
        Expect("...and the primary is AppKit's button (a plain cell)",
               [[mo.composeButton cell] isMemberOfClass: [NSButtonCell class]]);
        [mw close];
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }

      /* The window's default button cell (fun-themes: Gumdrop pulses it):
         a root's Return button, unless the app set its own; cleared when
         hidden or when the root leaves; the app's own is never replaced. */
      {
        NSString *dsrc = @"<column><field id=\"df\" no-outlet=\"yes\"/>"
          @"<form-actions><button id=\"cancelB\" no-outlet=\"yes\" action=\"find:\">Cancel</button>"
          @"<button id=\"saveB\" no-outlet=\"yes\" kind=\"primary\" action=\"compose:\">Save Changes</button></form-actions></column>";
        TRBoxView *db = [TRLoader loadDocument: [TRMarkupDocument documentWithString: dsrc name: @"d.trellis" error: NULL]
                                         owner: [Owner new] options: nil error: &err];
        NSButton *save = (NSButton *)[TRLoader viewWithIdentifier: @"saveB" inView: db];
        NSWindow *dw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 200)
                                                   styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
        [dw setReleasedWhenClosed: NO];
        [dw setContentView: db];
        [db layoutTrellis];
        Turn();
#ifdef GNUSTEP
        Expect("the primary (Return) button is the window's default button cell", [dw defaultButtonCell] == [save cell]);
        /* AppKit manages its default button itself; Trellis does this on
           GNUstep only. */
        [(TRBoxView *)[save superview] setHidden: YES forSubview: save];
        [db layoutTrellis];
        Turn();
        Expect("hidden: it's no longer the default cell", [dw defaultButtonCell] != [save cell]);
        [(TRBoxView *)[save superview] setHidden: NO forSubview: save];
        [db layoutTrellis];
        Turn();
        Expect("shown again: the default cell again", [dw defaultButtonCell] == [save cell]);
        [dw setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
        Expect("the root leaves the window: the default cell is cleared", [dw defaultButtonCell] == nil);
        NSButtonCell *mine = [[NSButtonCell alloc] initTextCell: @"Mine"];
        [dw setDefaultButtonCell: mine];
        [dw setContentView: db];
        [db layoutTrellis];
        Turn();
        Expect("an app's own default cell is kept", [dw defaultButtonCell] == mine);
#else
        /* AppKit: a Return key equivalent is what makes the default button
           (it draws and presses it); Trellis leaves -defaultButtonCell to
           AppKit there (e1240045; trellis-conformance's dd4633b run). */
        Expect("the primary (Return) button has Return as its key equivalent (AppKit's default button)",
               [[save keyEquivalent] isEqualToString: @"\r"]);
#endif
        [dw close];
      }

      /* Errors. */
      Expect("a second header is an error", Contains(ErrorText(
        @"<column><window-header title=\"a\"/><window-header title=\"b\"/></column>"), @"one <window-header>"));
      Expect("a child that isn't a button or search field is an error", Contains(ErrorText(
        @"<column><window-header><label>x</label></window-header></column>"), @"holds <button>s"));
      Expect("an unknown prop is an error", Contains(ErrorText(
        @"<column><window-header colour=\"red\"/></column>"), @"unknown prop"));
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "HEADER FAIL" : "HEADER OK");
  return gFail ? 1 : 0;
}
