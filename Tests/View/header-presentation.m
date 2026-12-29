/* -[TRWindowHeader placement] and -searchPresentation, and
   TRWindowHeaderPresentationDidChangeNotification (TRWindowHeader.h).
   Fixture windows stand in for themes: HostWindow answers
   -setGSThemeTitlebarHeaderView: (taking the header, or refusing it as
   set), PlainWindow doesn't answer it. No theme is named. Run at
   -GSScaleFactor 1, 1.5 and 2 (check-gui).
   T1. Before the window is first shown, the state is already right:
       hosted (Titlebar), refused and plain (Toolbar), no items
       (TitleOnly), no search (Absent), header-search="button" in a
       toolbar (Button); a hosted bar's Inline, Button and Overflow at
       its widths. Then exactly one notice each, at the end of the turn.
   T2. Resizing a hosted bar, a width per turn, down and back up: one
       notice per change of the search's presentation, none in between,
       none while a frame is being set. A change and its reversal in one
       turn: no notice.
   T3. Detached: None and Absent. Detach and re-attach in separate turns:
       a notice each; in one turn: none. Moved to a refusing window: one
       notice (Titlebar -> Toolbar).
   T4. An observer that reads the properties and resizes inside the
       notice: what it reads is what a fresh read gives; no notice from
       inside it; one more at the next turn when the state changed.
   T5. No search: Absent at every width; no notice from resizing.
   T7. Next's pattern (#8809111): one decision before first show. The
       full header (Table/Build, Search, agent menu, Share, Settings, New
       card) is kept where the window hosts it; elsewhere the document is
       swapped for a reduced header (title, Share, Settings) and the
       app's own tool row. Exactly one of each control, in one place, no
       second toolbar, nothing left of the first header; the controls
       work (an action, the search field takes the keyboard).
   T7F. Diagnostic for T7's first focus (test only; no responder is
       resigned or cleared by the test): fresh windows, refused host.
       B reduced document only, no swap; C swapped, Search focused first,
       before any click; D swapped, the first focus a turn later; E
       swapped, a failed first focus retried in the same turn. Passive
       hooks log -makeFirstResponder: and every -becomeFirstResponder /
       -resignFirstResponder with its result; snapshots before the swap,
       after it, after show, and before and after the first focus: the
       first responder (class, identifier, field editor's delegate),
       which document's tree it's in, the key window, the field's flags.
       Recorded, not counted.
   T8. SIMULATED theme activation (GSThemeDidActivateNotification posted
       and the fixture's answer flipped; no GSTheme is switched): the
       choice made at load holds both ways, the same single set still
       works, no notice. A real theme switch isn't exercised here.
   Prints HEADERPRESENTATION OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface HostWindow : NSWindow
@property (nonatomic) BOOL accepts;
@property (nonatomic, strong) NSView *headerView;
@property (nonatomic) int offers;
@end
@implementation HostWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v
{
  if (v != nil) self.offers++;
  if (v == nil) { [self.headerView removeFromSuperview]; self.headerView = nil; return YES; }
  if (!self.accepts) return NO;
  self.headerView = v;
  [[[self contentView] superview] addSubview: v];
  [v setFrame: NSMakeRect(0, NSHeight([[[self contentView] superview] bounds]) - 40, [v frame].size.width, 40)];
  return YES;
}
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
- (BOOL)canBecomeKeyWindow { return YES; }
@end
@interface PlainWindow : NSWindow
@end
@implementation PlainWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface NSView (HeaderBarTheme)
- (NSSize)naturalSize;
- (NSSize)minimumSizeKeepingPrimaries;
@end

@interface Owner : NSObject
@property (nonatomic) int newCards, shares, settings;
@end
@implementation Owner
- (void)newCard:(id)s { (void)s; self.newCards++; }
- (void)share:(id)s { (void)s; self.shares++; }
- (void)settings:(id)s { (void)s; self.settings++; }
@end

static NSDictionary *gArgs;
static NSMutableArray *gWindows;
static NSMutableArray *gNotices;
static BOOL gInFrame;
static int gNoticesInFrame;

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

static void UsePack(NSString *mode, NSString *kinds)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [gArgs mutableCopy] ?: [NSMutableDictionary dictionary];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  if (mode == nil) { [ud setVolatileDomain: vol forName: NSArgumentDomain]; return; }
  vol[@"TrellisRolePack"] = @"presentation";
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\" header-search=\"%@\">%@</components>", (long)TRRolesVersion, mode, kinds ?: @""]
                                                   name: @"presentation" error: &pe];
  if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
}

static NSString *const kFull =
  @"<column><window-header title=\"Agents\">"
  @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
  @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"center\" placeholder=\"Go to a card or agent\" style=\"width: 280px\"/>"
  @"<button id=\"agentM\" no-outlet=\"yes\" kind=\"menu\" slot=\"end\">Agent<item>Rename</item></button>"
  @"<button id=\"shareB\" no-outlet=\"yes\" action=\"share:\">Share</button>"
  @"<button id=\"settingsB\" no-outlet=\"yes\" action=\"settings:\">Settings</button>"
  @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
  @"</window-header></column>";
static NSString *const kReduced =
  @"<column><window-header title=\"Agents\">"
  @"<button id=\"shareB\" no-outlet=\"yes\" action=\"share:\">Share</button>"
  @"<button id=\"settingsB\" no-outlet=\"yes\" action=\"settings:\">Settings</button>"
  @"</window-header>"
  @"<row id=\"ownRow\" no-outlet=\"yes\">"
  @"<view-switcher id=\"viewS\" no-outlet=\"yes\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
  @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" placeholder=\"Go to a card or agent\" style=\"width: 200px\"/>"
  @"<button id=\"agentM\" no-outlet=\"yes\" kind=\"menu\">Agent<item>Rename</item></button>"
  @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\" action=\"newCard:\">New card</button>"
  @"</row></column>";
static NSString *const kNoSearch =
  @"<column><window-header title=\"Agents\">"
  @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
  @"<button id=\"needB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>"
  @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>"
  @"</window-header></column>";
static NSString *const kTitleOnly = @"<column><window-header title=\"Agents\"></window-header></column>";

static NSView *Load(NSString *doc, id owner)
{
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"presentation.trellis" error: NULL]
                                  owner: owner options: nil error: &e];
  if (root == nil) printf("     load: %s\n", [[e localizedDescription] UTF8String]);
  return root;
}
static TRWindowHeader *HeaderIn(NSView *v)
{
  if ([v isKindOfClass: [TRWindowHeader class]]) return (TRWindowHeader *)v;
  for (NSView *s in [v subviews]) { TRWindowHeader *h = HeaderIn(s); if (h) return h; }
  return nil;
}
static NSView *FindIn(NSView *root, NSString *ident)
{
  for (NSView *s in [root subviews])
    {
      if ([[s identifier] isEqual: ident]) return s;
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}
static void Collect(NSView *root, NSString *ident, NSMutableSet *into)
{
  if (root == nil) return;
  if ([[root identifier] isEqual: ident]) [into addObject: [NSValue valueWithNonretainedObject: root]];
  for (NSView *s in [root subviews]) Collect(s, ident, into);
}
/* Every view with this identifier the window shows anywhere (its frame
   view's tree, with the header bar, and its toolbar's item views). */
static NSUInteger Count(NSWindow *w, NSString *ident)
{
  NSMutableSet *set = [NSMutableSet set];
  Collect([[w contentView] superview], ident, set);
  for (NSToolbarItem *it in [[w toolbar] items]) Collect([it view], ident, set);
  return [set count];
}
static NSString *Where(NSWindow *w, NSString *ident)
{
  NSView *v = FindIn([w contentView], ident);
  if (v) return @"content";
  if ([w isKindOfClass: [HostWindow class]] && FindIn([(HostWindow *)w headerView], ident)) return @"header bar";
  for (NSToolbarItem *it in [[w toolbar] items])
    if ([[[it view] identifier] isEqual: ident] || FindIn([it view], ident)) return @"toolbar";
  return @"nowhere";
}
static NSString *P(TRHeaderPlacement p)
{
  switch (p) {
    case TRHeaderPlacementNone: return @"None";
    case TRHeaderPlacementToolbar: return @"Toolbar";
    case TRHeaderPlacementTitlebar: return @"Titlebar";
    case TRHeaderPlacementTitleOnly: return @"TitleOnly";
  }
  return @"?";
}
static NSString *SP(TRHeaderSearchPresentation s)
{
  switch (s) {
    case TRHeaderSearchAbsent: return @"Absent";
    case TRHeaderSearchInline: return @"Inline";
    case TRHeaderSearchButton: return @"Button";
    case TRHeaderSearchOverflow: return @"Overflow";
  }
  return @"?";
}
static NSWindow *MakeWindow(int kind, BOOL accepts)
{
  NSRect r = NSMakeRect(100, 100, 1000, 300);
  NSWindow *w;
  if (kind == 0)
    {
      HostWindow *h = [[HostWindow alloc] initWithContentRect: r styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      h.accepts = accepts;
      w = h;
    }
  else
    w = [[PlainWindow alloc] initWithContentRect: r styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [gWindows addObject: w];
  return w;
}
static NSUInteger NoticesFor(TRWindowHeader *h)
{
  NSUInteger n = 0;
  for (id o in gNotices) if (o == h) n++;
  return n;
}
static void SetBarWidth(NSView *bar, CGFloat W)
{
  gInFrame = YES;
  [bar setFrame: NSMakeRect(0, NSHeight([[bar superview] bounds]) - 40, W, 40)];
  gInFrame = NO;
}

@interface Watcher : NSObject
@property (nonatomic, copy) void (^inside)(TRWindowHeader *);
@end
@implementation Watcher
- (void)notice:(NSNotification *)n
{
  [gNotices addObject: [n object]];
  if (gInFrame) gNoticesInFrame++;
  if (self.inside) self.inside([n object]);
}
@end
static Watcher *gWatcher;

/* ---- T1 ---- */
static void T1(void)
{
  UsePack(@"auto", nil);
  struct { const char *name; int kind; BOOL accepts; NSString *doc; TRHeaderPlacement p; TRHeaderSearchPresentation s; } cases[] = {
    { "hosted", 0, YES, kFull, TRHeaderPlacementTitlebar, TRHeaderSearchInline },
    { "refused", 0, NO, kFull, TRHeaderPlacementToolbar, TRHeaderSearchInline },
    { "plain", 1, NO, kFull, TRHeaderPlacementToolbar, TRHeaderSearchInline },
    { "no items", 1, NO, kTitleOnly, TRHeaderPlacementTitleOnly, TRHeaderSearchAbsent },
    { "no search, hosted", 0, YES, kNoSearch, TRHeaderPlacementTitlebar, TRHeaderSearchAbsent },
    { "no search, plain", 1, NO, kNoSearch, TRHeaderPlacementToolbar, TRHeaderSearchAbsent },
  };
  NSMutableArray *hs = [NSMutableArray array];
  [gNotices removeAllObjects];
  for (size_t i = 0; i < sizeof cases / sizeof cases[0]; i++)
    {
      NSWindow *w = MakeWindow(cases[i].kind, cases[i].accepts);
      NSView *root = Load(cases[i].doc, nil);
      TRWindowHeader *h = HeaderIn(root);
      Expect([NSString stringWithFormat: @"T1 %s: detached before it joins a window: None, Absent", cases[i].name],
             h != nil && h.placement == TRHeaderPlacementNone && h.searchPresentation == TRHeaderSearchAbsent);
      [w setContentView: root];
      printf("     T1 %s: placement %s, search %s, visible %d\n", cases[i].name, [P(h.placement) UTF8String], [SP(h.searchPresentation) UTF8String], [w isVisible]);
      Expect([NSString stringWithFormat: @"T1 %s: before first show: %@, %@", cases[i].name, P(cases[i].p), SP(cases[i].s)],
             ![w isVisible] && h.placement == cases[i].p && h.searchPresentation == cases[i].s);
      [hs addObject: h ?: (id)[NSNull null]];
    }
  Expect(@"T1: no notice inside the turn the headers joined their windows", [gNotices count] == 0);
  Turn();
  for (size_t i = 0; i < [hs count]; i++)
    Expect([NSString stringWithFormat: @"T1 %s: exactly one notice at the end of the turn", cases[i].name], NoticesFor(hs[i]) == 1);

  /* header-search="button" in a toolbar */
  UsePack(@"button", nil);
  NSWindow *w = MakeWindow(1, NO);
  NSView *root = Load(kFull, nil);
  TRWindowHeader *h = HeaderIn(root);
  [w setContentView: root];
  printf("     T1 button mode, plain: placement %s, search %s\n", [P(h.placement) UTF8String], [SP(h.searchPresentation) UTF8String]);
  Expect(@"T1 header-search=\"button\" in a toolbar: Toolbar, Button", h.placement == TRHeaderPlacementToolbar && h.searchPresentation == TRHeaderSearchButton);
  UsePack(@"auto", nil);
}

/* A hosted full header, shown, and its bar. */
static NSView *HostedBar(TRWindowHeader **hp, HostWindow **wp, NSString *doc)
{
  HostWindow *w = (HostWindow *)MakeWindow(0, YES);
  NSView *root = Load(doc, nil);
  TRWindowHeader *h = HeaderIn(root);
  [w setContentView: root];
  [w makeKeyAndOrderFront: nil];
  Turn();
  if (hp) *hp = h;
  if (wp) *wp = w;
  return w.headerView;
}

/* ---- T2 ---- */
static void T2(void)
{
  TRWindowHeader *h; HostWindow *w;
  NSView *bar = HostedBar(&h, &w, kFull);
  if (bar == nil) { Expect(@"T2: a hosted bar", NO); return; }
  CGFloat hi = [bar naturalSize].width, lo = [bar minimumSizeKeepingPrimaries].width;
  [gNotices removeAllObjects];
  gNoticesInFrame = 0;
  int changes = 0, seen[4] = {0, 0, 0, 0};
  TRHeaderSearchPresentation last = h.searchPresentation;
  NSMutableString *trail = [NSMutableString stringWithString: SP(last)];
  for (int pass = 0; pass < 2; pass++)
    for (CGFloat W = pass ? lo : hi; pass ? W <= hi : W >= lo; W += pass ? 4 : -4)
      {
        SetBarWidth(bar, W);
        Turn();
        TRHeaderSearchPresentation now = h.searchPresentation;
        seen[now]++;
        if (now != last) { changes++; [trail appendFormat: @" -> %@ (%.0f)", SP(now), W]; last = now; }
      }
  printf("     T2: widths %.0f..%.0f and back: %s; %d changes, %lu notices, %d inside a frame change\n", hi, lo, [trail UTF8String], changes,
         (unsigned long)[gNotices count], gNoticesInFrame);
  Expect(@"T2: the sweep passes through Inline, Button and Overflow", seen[TRHeaderSearchInline] && seen[TRHeaderSearchButton] && seen[TRHeaderSearchOverflow]);
  Expect(@"T2: one notice per change, none between", (NSUInteger)changes == NoticesFor(h) && [gNotices count] == (NSUInteger)changes);
  Expect(@"T2: no notice while a frame is being set", gNoticesInFrame == 0);
  {
    CGFloat lastW = lo;
    while (lastW + 4 <= hi) lastW += 4;
    CGFloat inlineAt = 0;
    for (CGFloat W = hi; W >= hi - 12; W -= 0.5)
      {
        SetBarWidth(bar, W);
        if (h.searchPresentation != TRHeaderSearchInline) { inlineAt = W + 0.5; break; }
      }
    printf("     T2: the upward sweep's last width %.1f (natural %.2f); the field shows down to %.1f, the button below it\n",
           lastW, [bar naturalSize].width, inlineAt);
    SetBarWidth(bar, hi);
    Turn();
  }
  /* A change and its reversal in one turn. */
  SetBarWidth(bar, hi);
  Turn();
  [gNotices removeAllObjects];
  SetBarWidth(bar, lo);
  SetBarWidth(bar, hi);
  Turn();
  Expect(@"T2: narrow and back in one turn: no notice", [gNotices count] == 0 && h.searchPresentation == TRHeaderSearchInline);
}

/* ---- T3 ---- */
static void T3(void)
{
  TRWindowHeader *h; HostWindow *w;
  NSView *bar = HostedBar(&h, &w, kFull);
  NSView *root = [w contentView];
  NSView *blank = [[NSView alloc] initWithFrame: [root frame]];
  (void)bar;
  [gNotices removeAllObjects];
  [w setContentView: blank];
  printf("     T3: detached: %s, %s\n", [P(h.placement) UTF8String], [SP(h.searchPresentation) UTF8String]);
  Expect(@"T3: detached: None, Absent (no field presented)", h.placement == TRHeaderPlacementNone && h.searchPresentation == TRHeaderSearchAbsent);
  Turn();
  Expect(@"T3: detach, own turn: one notice", NoticesFor(h) == 1);
  [w setContentView: root];
  Turn();
  Expect(@"T3: re-attach, own turn: one notice, Titlebar, Inline", NoticesFor(h) == 2 && h.placement == TRHeaderPlacementTitlebar
         && h.searchPresentation == TRHeaderSearchInline);
  [gNotices removeAllObjects];
  [w setContentView: blank];
  [w setContentView: root];
  Turn();
  Expect(@"T3: detach and re-attach in one turn, same final state: no notice", [gNotices count] == 0 && h.placement == TRHeaderPlacementTitlebar);
  NSWindow *r = MakeWindow(0, NO);
  [w setContentView: blank];
  [r setContentView: root];
  Turn();
  printf("     T3: moved to a refusing window: %s, %s; %lu notices; the first window's bar %p\n", [P(h.placement) UTF8String],
         [SP(h.searchPresentation) UTF8String], (unsigned long)NoticesFor(h), (__bridge void *)w.headerView);
  Expect(@"T3: moved to a refusing window in one turn: one notice, Toolbar; the first window holds no bar",
         NoticesFor(h) == 1 && h.placement == TRHeaderPlacementToolbar && w.headerView == nil && [r toolbar] == h.toolbar);
}

/* ---- T4 ---- */
static void T4(void)
{
  TRWindowHeader *h; HostWindow *w;
  NSView *bar = HostedBar(&h, &w, kFull);
  CGFloat hi = [bar naturalSize].width, lo = [bar minimumSizeKeepingPrimaries].width;
  __block int inside = 0, consistent = 1, nested = 0;
  __block NSUInteger before = 0;
  gWatcher.inside = ^(TRWindowHeader *hh) {
    if (hh != h || inside++ > 0) return;
    TRHeaderPlacement p = hh.placement;
    TRHeaderSearchPresentation s = hh.searchPresentation;
    before = [gNotices count];
    SetBarWidth(bar, hi);      /* back to the field, from inside the notice */
    if ([gNotices count] != before) nested = 1;
    consistent = p == TRHeaderPlacementTitlebar && s == TRHeaderSearchOverflow;
  };
  [gNotices removeAllObjects];
  SetBarWidth(bar, lo);
  Turn();
  gWatcher.inside = nil;
  Turn();
  printf("     T4: %lu notices; inside %d, consistent %d, nested %d; now %s\n", (unsigned long)[gNotices count], inside, consistent, nested,
         [SP(h.searchPresentation) UTF8String]);
  Expect(@"T4: inside the notice, the properties read the posted state (Overflow)", inside >= 1 && consistent);
  Expect(@"T4: no notice from inside the observer's resize", !nested);
  Expect(@"T4: one more notice at the next turn for the change it made (back to Inline)", [gNotices count] == 2 && h.searchPresentation == TRHeaderSearchInline);
}

/* ---- T5 ---- */
static void T5(void)
{
  TRWindowHeader *h; HostWindow *w;
  NSView *bar = HostedBar(&h, &w, kNoSearch);
  CGFloat hi = [bar naturalSize].width, lo = [bar minimumSizeKeepingPrimaries].width;
  [gNotices removeAllObjects];
  BOOL absent = YES;
  for (CGFloat W = hi; W >= lo; W -= 4)
    {
      SetBarWidth(bar, W);
      Turn();
      if (h.searchPresentation != TRHeaderSearchAbsent) absent = NO;
    }
  Expect(@"T5: no search: Absent at every width, no notice from resizing", absent && NoticesFor(h) == 0);
}

/* ---- T7 / T8 ---- */
static NSString *const kIds[] = { @"viewS", @"goF", @"agentM", @"newB", @"shareB", @"settingsB" };
static BOOL OneOfEach(NSWindow *w, NSString *tag)
{
  BOOL ok = YES;
  NSMutableString *s = [NSMutableString string];
  for (size_t i = 0; i < 6; i++)
    {
      NSUInteger n = Count(w, kIds[i]);
      [s appendFormat: @" %@=%lu (%@)", kIds[i], (unsigned long)n, Where(w, kIds[i])];
      if (n != 1) ok = NO;
    }
  printf("     %s:%s; toolbar %p with %lu items\n", [tag UTF8String], [s UTF8String], (__bridge void *)[w toolbar], (unsigned long)[[[w toolbar] items] count]);
  return ok;
}
static NSButton *Btn(NSView *wrap)
{
  if ([wrap isKindOfClass: [NSButton class]]) return (NSButton *)wrap;
  for (NSView *s in [wrap subviews]) { NSButton *b = Btn(s); if (b) return b; }
  return nil;
}
static NSTextField *Field(NSView *wrap)
{
  if ([wrap isKindOfClass: [NSTextField class]]) return (NSTextField *)wrap;
  for (NSView *s in [wrap subviews]) { NSTextField *f = Field(s); if (f) return f; }
  return nil;
}
static NSView *Anywhere(NSWindow *w, NSString *ident)
{
  NSView *v = FindIn([[w contentView] superview], ident);
  if (v) return v;
  for (NSToolbarItem *it in [[w toolbar] items])
    {
      if ([[[it view] identifier] isEqual: ident]) return [it view];
      if ((v = FindIn([it view], ident))) return v;
    }
  return nil;
}
static BOOL Works(NSWindow *w, Owner *o, NSString *tag)
{
  int was = o.newCards, wasS = o.shares;
  [Btn(Anywhere(w, @"newB")) performClick: nil];
  [Btn(Anywhere(w, @"shareB")) performClick: nil];
  NSTextField *f = Field(Anywhere(w, @"goF"));
  /* Already editing (the window's first key view on show): its field
     editor is the first responder, and the field itself then says
     -acceptsFirstResponder NO. That's the keyboard in the field too. */
  id fr = [w firstResponder];
  BOOL editing = f != nil && [fr isKindOfClass: [NSTextView class]] && [(NSTextView *)fr isFieldEditor] && [(NSTextView *)fr delegate] == f;
  BOOL key = f != nil && (editing || [w makeFirstResponder: f]);
  if (editing) printf("     %s: the search field is already being edited (its field editor is first responder)\n", [tag UTF8String]);
  printf("     %s: New card %d, Share %d, the search field takes the keyboard %d\n", [tag UTF8String], o.newCards - was, o.shares - wasS, key);
  [w makeFirstResponder: nil];
  return o.newCards == was + 1 && o.shares == wasS + 1 && key;
}

/* One decision before first show; then a simulated activation. */
static void T7(const char *name, int kind, BOOL accepts)
{
  Owner *o = [Owner new];
  NSWindow *w = MakeWindow(kind, accepts);
  NSView *full = Load(kFull, o);
  TRWindowHeader *fh = HeaderIn(full);
  [w setContentView: full];
  TRWindowHeader *h = fh;
  TRHeaderPlacement atLoad = fh.placement;
  BOOL keep = atLoad == TRHeaderPlacementTitlebar;
  if (!keep)
    {
      NSView *reduced = Load(kReduced, o);
      h = HeaderIn(reduced);
      [w setContentView: reduced];
    }
  [w makeKeyAndOrderFront: nil];
  Turn();
  NSString *tag = [NSString stringWithFormat: @"T7 %s", name];
  printf("     %s: placement at load %s -> %s; shown: %s, %s; the full header now %s\n", [tag UTF8String], [P(atLoad) UTF8String],
         keep ? "kept" : "reduced header + own row", [P(h.placement) UTF8String], [SP(h.searchPresentation) UTF8String], [P(fh.placement) UTF8String]);
  Expect([NSString stringWithFormat: @"%@: exactly one of each control, in one place", tag], OneOfEach(w, tag));
  if (keep)
    Expect([NSString stringWithFormat: @"%@: hosted: the full header in the bar, no toolbar", tag], h.placement == TRHeaderPlacementTitlebar && [w toolbar] == nil);
  else
    Expect([NSString stringWithFormat: @"%@: refused: the reduced header's own toolbar only (Share, Settings), the full header gone", tag],
           h.placement == TRHeaderPlacementToolbar && [w toolbar] == h.toolbar && fh.placement == TRHeaderPlacementNone && fh.toolbar == nil
           && [Where(w, @"shareB") isEqual: @"toolbar"] && [Where(w, @"settingsB") isEqual: @"toolbar"]
           && [Where(w, @"newB") isEqual: @"content"] && [Where(w, @"goF") isEqual: @"content"]);
  Expect([NSString stringWithFormat: @"%@: the controls work", tag], Works(w, o, tag));

  /* T8: simulated activation, the fixture's answer flipped. */
  NSToolbar *tb = [w toolbar];
  TRHeaderPlacement p = h.placement;
  if ([w isKindOfClass: [HostWindow class]]) ((HostWindow *)w).accepts = !accepts;
  int offers = [w isKindOfClass: [HostWindow class]] ? ((HostWindow *)w).offers : 0;
  [gNotices removeAllObjects];
  [[NSNotificationCenter defaultCenter] postNotificationName: @"GSThemeDidActivateNotification" object: nil];
  Turn();
  NSString *t8 = [NSString stringWithFormat: @"T8 %s (SIMULATED activation)", name];
  BOOL held = h.placement == p && [w toolbar] == tb
              && (![w isKindOfClass: [HostWindow class]] || ((HostWindow *)w).offers == offers);
  printf("     %s: placement %s, toolbar same %d, no new offer %d, %lu notices\n", [t8 UTF8String], [P(h.placement) UTF8String], [w toolbar] == tb,
         ![w isKindOfClass: [HostWindow class]] || ((HostWindow *)w).offers == offers, (unsigned long)[gNotices count]);
  Expect([NSString stringWithFormat: @"%@: the choice made at load holds until relaunch; no notice", t8], held && [gNotices count] == 0);
  Expect([NSString stringWithFormat: @"%@: still one of each control", t8], OneOfEach(w, t8));
  Expect([NSString stringWithFormat: @"%@: the controls still work", t8], Works(w, o, t8));
}

/* ---- T7F: passive focus diagnostics ---- */
static BOOL gWatchFocus;
static NSView *gOldRoot, *gNewRoot;
static NSString *Tree(id r, NSWindow *w)
{
  if (![r isKindOfClass: [NSView class]]) return r == w ? @"the window" : @"-";
  NSView *v = r;
  if (gOldRoot && [v isDescendantOf: gOldRoot]) return [v window] == w ? @"old doc (in window)" : @"old doc (detached)";
  if (gNewRoot && [v isDescendantOf: gNewRoot]) return [v window] == w ? @"new doc (in window)" : @"new doc (detached)";
  return [v window] == w ? @"window, other tree" : ([v window] ? @"another window" : @"no window");
}
static NSString *Desc(id r, NSWindow *w)
{
  if (r == nil) return @"nil";
  NSMutableString *m = [NSMutableString stringWithFormat: @"%@", NSStringFromClass([r class])];
  if ([r isKindOfClass: [NSView class]] && [(NSView *)r identifier]) [m appendFormat: @" #%@", [(NSView *)r identifier]];
  [m appendFormat: @" [%@]", Tree(r, w)];
  if ([r isKindOfClass: [NSTextView class]] && [(NSTextView *)r isFieldEditor])
    {
      id d = [(NSTextView *)r delegate];
      NSView *a = d;
      while (a && ![a identifier] && [a isKindOfClass: [NSView class]]) a = [a superview];
      [m appendFormat: @", field editor of %@ (%@) [%@]", d ? NSStringFromClass([d class]) : @"nil",
                       [a isKindOfClass: [NSView class]] ? [a identifier] : @"-", Tree(d, w)];
    }
  return m;
}
static NSTextField *Field(NSView *wrap);
static NSView *Anywhere(NSWindow *w, NSString *ident);
static void Snap(NSString *tag, NSWindow *w)
{
  NSTextField *f = Field(Anywhere(w, @"goF"));
  printf("     %s: first responder %s; key window %s; field %s accepts %d editable %d selectable %d enabled %d hidden-in-tree %d\n",
         [tag UTF8String], [Desc([w firstResponder], w) UTF8String],
         [NSApp keyWindow] == w ? "this" : ([NSApp keyWindow] ? [NSStringFromClass([[NSApp keyWindow] class]) UTF8String] : "nil"),
         f ? [Tree(f, w) UTF8String] : "(none)", [f acceptsFirstResponder], [f isEditable], [f isSelectable], [f isEnabled],
         [f isHiddenOrHasHiddenAncestor]);
}
static IMP gMakeFR;
static BOOL HookMakeFR(NSWindow *w, SEL s, NSResponder *r)
{
  id before = [w firstResponder];
  BOOL ok = ((BOOL (*)(id, SEL, id))gMakeFR)(w, s, r);
  if (gWatchFocus)
    printf("       -makeFirstResponder: %s -> %d; was %s; now %s\n", [Desc(r, w) UTF8String], ok, [Desc(before, w) UTF8String],
           [Desc([w firstResponder], w) UTF8String]);
  return ok;
}
/* Each class's own -becomeFirstResponder / -resignFirstResponder (only
   those a class implements itself), logged with its result. One block
   per class holds that class's original, so a call to super reaches the
   superclass's own. */
static void HookFocus(void)
{
  Method m = class_getInstanceMethod([NSWindow class], @selector(makeFirstResponder:));
  gMakeFR = method_setImplementation(m, (IMP)HookMakeFR);
  NSArray *classes = @[ [NSResponder class], [NSView class], [NSControl class], [NSTextField class], [NSText class], [NSTextView class] ];
  for (Class c in classes)
    for (int k = 0; k < 2; k++)
      {
        SEL sel = k ? @selector(resignFirstResponder) : @selector(becomeFirstResponder);
        unsigned n = 0;
        Method *ms = class_copyMethodList(c, &n);
        for (unsigned i = 0; i < n; i++)
          if (sel_isEqual(method_getName(ms[i]), sel))
            {
              IMP orig = method_getImplementation(ms[i]);
              const char *cname = class_getName(c), *sname = sel_getName(sel);
              IMP hook = imp_implementationWithBlock(^BOOL(id self_) {
                BOOL ok = ((BOOL (*)(id, SEL))orig)(self_, sel);
                if (gWatchFocus)
                  printf("         -[%s %s] on %s -> %d\n", cname, sname,
                         [Desc(self_, [self_ respondsToSelector: @selector(window)] ? [self_ window] : nil) UTF8String], ok);
                return ok;
              });
              method_setImplementation(ms[i], hook);
            }
        free(ms);
      }
}
/* mode: 'B' reduced only; 'C' swapped, Search first; 'D' swapped, the
   first focus a turn later; 'E' swapped, retried in the same turn. */
static void T7F(char mode)
{
  NSString *tag = [NSString stringWithFormat: @"T7F-%c", mode];
  Owner *o = [Owner new];
  NSWindow *w = MakeWindow(0, NO);
  gOldRoot = gNewRoot = nil;
  gWatchFocus = YES;
  printf("     %s: %s\n", [tag UTF8String], mode == 'B' ? "reduced document only, no swap" : mode == 'C' ? "swapped; Search focused first"
         : mode == 'D' ? "swapped; first focus one turn later" : "swapped; failed first focus retried in the same turn");
  if (mode == 'B')
    {
      gNewRoot = Load(kReduced, o);
      Snap([tag stringByAppendingString: @" before attach"], w);
      [w setContentView: gNewRoot];
      Snap([tag stringByAppendingString: @" after attach"], w);
    }
  else
    {
      gOldRoot = Load(kFull, o);
      [w setContentView: gOldRoot];
      Snap([tag stringByAppendingString: @" before swap"], w);
      gNewRoot = Load(kReduced, o);
      [w setContentView: gNewRoot];
      Snap([tag stringByAppendingString: @" after swap"], w);
    }
  [w makeKeyAndOrderFront: nil];
  Turn();
  Snap([tag stringByAppendingString: @" after show"], w);
  if (mode == 'D') { Turn(); Snap([tag stringByAppendingString: @" a turn later"], w); }
  NSTextField *f = Field(Anywhere(w, @"goF"));
  Snap([tag stringByAppendingString: @" before the first focus"], w);
  BOOL first = f != nil && [w makeFirstResponder: f];
  Snap([tag stringByAppendingString: @" after the first focus"], w);
  BOOL second = first;
  if (mode == 'E' && !first) { second = [w makeFirstResponder: f]; Snap([tag stringByAppendingString: @" after the retry"], w); }
  if (mode == 'C')
    {
      int was = o.newCards;
      [Btn(Anywhere(w, @"newB")) performClick: nil];
      printf("     %s: New card after the focus: %d\n", [tag UTF8String], o.newCards - was);
    }
  gWatchFocus = NO;
  printf("     %s RESULT: first focus %d%s (recorded, not counted)\n", [tag UTF8String], first,
         mode == 'E' ? [[NSString stringWithFormat: @", retry %d", second] UTF8String] : "");
  gOldRoot = gNewRoot = nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];
      gWindows = [NSMutableArray array];
      gNotices = [NSMutableArray array];
      gWatcher = [Watcher new];
      [[NSNotificationCenter defaultCenter] addObserver: gWatcher selector: @selector(notice:)
                                                   name: TRWindowHeaderPresentationDidChangeNotification object: nil];
      T1();
      T2();
      T3();
      T4();
      T5();
      UsePack(@"auto", nil);
      T7("hosted", 0, YES);
      T7("refused", 0, NO);
      T7("plain", 1, NO);
      HookFocus();
      T7F('B');
      T7F('C');
      T7F('D');
      T7F('E');
      printf("     not exercised: a real GSTheme switch (T8 posts the notification only)\n");
      for (NSWindow *w in gWindows) [w close];
      UsePack(nil, nil);
    }
  printf(gFail ? "HEADERPRESENTATION FAIL\n" : "HEADERPRESENTATION OK\n");
  return gFail ? 1 : 0;
}
