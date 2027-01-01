/* Swapping a document version in place (+[TRLoader replaceBox:...],
   headless):
   - the new box takes the old one's place (window content view, or a
     nested box at the same position in its Trellis parent);
   - by id: focus and a field's selection, typed text, check box,
     pop-up, scroll position carry over; a bound field keeps the model's
     value;
   - a document that doesn't load leaves the old tree in place;
   - <view type= keep="yes">: the live view moves into the new tree (in a
     box or a split pane, hidden and shown), with focus inside it.
   Prints SWAP OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRSplitView.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface FocusWindow : NSWindow
@end
@implementation FocusWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Model : NSObject
@property (nonatomic, copy) NSString *name;
@end
@implementation Model
@end

/* A live view (a terminal, say): counts instances; the keyboard goes to
   an inner view. */
static int gLiveMade = 0;
@interface LiveInner : NSView
@end
@implementation LiveInner
- (BOOL)acceptsFirstResponder { return YES; }
@end
@interface LiveView : NSView
@property (nonatomic, strong) LiveInner *inner;
@end
@implementation LiveView
- (instancetype)initWithFrame:(NSRect)r
{
  if ((self = [super initWithFrame: r]))
    {
      gLiveMade++;
      _inner = [[LiveInner alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [self addSubview: _inner];
    }
  return self;
}
@end
@interface OtherLive : NSView
@end
@implementation OtherLive
@end

static TRMarkupDocument *Doc(NSString *s)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"v.trellis" error: &err];
  if (!d) printf("     parse: %s\n", [[err localizedDescription] UTF8String]);
  return d;
}

static NSString *Version(int v)
{
  NSMutableString *rows = [NSMutableString string];
  for (int i = 0; i < 40; i++) [rows appendFormat: @"<label>Row %d (v%d)</label>", i, v];
  return [NSString stringWithFormat:
    @"<column style=\"gap: 4px; padding: 4px\">\n"
    @"  <label id=\"title\" no-outlet=\"yes\">Version %d</label>\n"
    @"  %@\n"
    @"  <field id=\"search\" no-outlet=\"yes\" placeholder=\"Search\"/>\n"
    @"  <field id=\"bound\" no-outlet=\"yes\" bind=\"name\"/>\n"
    @"  <checkbox id=\"flag\" no-outlet=\"yes\" title=\"Flag\"/>\n"
    @"  <popup id=\"pick\" no-outlet=\"yes\" items=\"One, Two, Three\"/>\n"
    @"  <scroll id=\"sc\" no-outlet=\"yes\" style=\"height: 120px\"><column>%@</column></scroll>\n"
    @"</column>\n", v, v == 2 ? @"<label>New in version 2</label>" : @"", rows];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static NSError *ErrorFor(NSString *src)
{
  NSError *e = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &e];
  if (d == nil) return e;
  return [TRLoader loadDocument: d owner: nil error: &e] ? nil : e;
}

/* A kept view is the new version's: styled by its rules from then on, and
   the old document goes. */
@interface BigModel : NSObject
@property (nonatomic) BOOL big;
@end
@implementation BigModel
@end
static TRMarkupDocument *KeptDoc(NSString *rules)
{
  return Doc([NSString stringWithFormat: @"<column bind-class=\"big: big\">"
    @"<view id=\"k\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" class=\"k\"/><style>%@</style></column>", rules]);
}
static void KeptSource(NSWindow *w)
{
  BigModel *m = [BigModel new];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  __weak TRMarkupDocument *was = nil;
  TRBoxView *b = nil;
  NSView *k = nil;
  @autoreleasepool
    {
      TRMarkupDocument *d = KeptDoc(@".k { height: 20px } .big .k { height: 25px }");
      was = d;
      TRBoxView *first = [TRLoader loadDocument: d owner: nil options: o error: NULL];
      [w setContentView: first];
      [first layoutTrellis];
      k = Find(first, @"k");
      b = [TRLoader replaceBox: first withDocument: KeptDoc(@".k { height: 40px } .big .k { height: 80px }") owner: nil options: o error: NULL];
    }
  @autoreleasepool { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]; }
  [b layoutTrellis];
  Expect("keep: the new version's height", Find(b, @"k") == k && NSHeight([k frame]) == 40);
  Expect("...the old document is gone", was == nil);
  m.big = YES;
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  [b layoutTrellis];
  Expect("...and a class that changes later goes by the new version's rules", NSHeight([k frame]) == 80);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Model *m = [Model new];
      m.name = @"From the model";
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      NSError *err = nil;
      TRBoxView *v1 = [TRLoader loadDocument: Doc(Version(1)) owner: nil options: o error: &err];
      NSWindow *w = [[FocusWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 500)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: v1];
      [v1 setFrame: NSMakeRect(0, 0, 400, 500)];
      [v1 layoutTrellis];
      [w makeKeyAndOrderFront: nil];

      /* The user's state in version 1. */
      NSTextField *search = (NSTextField *)Find(v1, @"search");
      [search setStringValue: @"kim afe"];
      [w makeFirstResponder: search];
      id fe = [w firstResponder];
      if ([fe isKindOfClass: [NSText class]]) [(NSText *)fe setSelectedRange: NSMakeRange(4, 3)];
      [(NSTextField *)Find(v1, @"bound") setStringValue: @"typed over a bound field"];
      [(NSButton *)Find(v1, @"flag") setState: NSOnState];
      [(NSPopUpButton *)Find(v1, @"pick") selectItemAtIndex: 2];
      NSScrollView *sc = (NSScrollView *)Find(v1, @"sc");
      [[sc contentView] scrollToPoint: NSMakePoint(0, 100)];
      [sc reflectScrolledClipView: [sc contentView]];
      CGFloat before = [[sc contentView] bounds].origin.y;

      /* 1. A failing version leaves version 1. */
      NSError *fe1 = nil;
      TRBoxView *bad = [TRLoader replaceBox: v1 withDocument: Doc(@"<column><nonsense/></column>") owner: nil options: o error: &fe1];
      Expect("a version that doesn't load: nil, error, old tree stays",
             bad == nil && fe1 != nil && [w contentView] == v1);

      /* 2. Version 2 in place. */
      TRBoxView *v2 = [TRLoader replaceBox: v1 withDocument: Doc(Version(2)) owner: nil options: o error: &err];
      if (!v2) printf("     swap: %s\n", [[err localizedDescription] UTF8String]);
      Expect("the new version is the window's content", v2 != nil && [w contentView] == v2);
      Expect("it is version 2", [[(NSTextField *)Find(v2, @"title") stringValue] isEqual: @"Version 2"]);
      Expect("typed text carries over", [[(NSTextField *)Find(v2, @"search") stringValue] isEqual: @"kim afe"]);
      id nfr = [w firstResponder];
      NSView *focused = [nfr isKindOfClass: [NSText class]] ? [(NSText *)nfr delegate] : nfr;
      Expect("focus moves to the field with the same id", focused == Find(v2, @"search"));
      Expect("and keeps its selection",
             [nfr isKindOfClass: [NSText class]] && NSEqualRanges([(NSText *)nfr selectedRange], NSMakeRange(4, 3)));
      Expect("a check box's state carries over", [(NSButton *)Find(v2, @"flag") state] == NSOnState);
      Expect("a pop-up's selection carries over", [(NSPopUpButton *)Find(v2, @"pick") indexOfSelectedItem] == 2);
      NSScrollView *sc2 = (NSScrollView *)Find(v2, @"sc");
      Expect("the scroll position carries over", before > 0 && fabs([[sc2 contentView] bounds].origin.y - before) < 1);
      Expect("a bound field shows the model's value, not the old text",
             [[(NSTextField *)Find(v2, @"bound") stringValue] isEqual: @"From the model"]);

      /* 3. A nested box, at the same position. */
      TRBoxView *outer = [[TRBoxView alloc] initWithStyle: @"flex-direction: row; gap: 0"];
      NSTextField *left = TestLabel(@"L");
      NSTextField *right = TestLabel(@"R");
      TRBoxView *mid = [TRLoader loadDocument: Doc(@"<row style=\"width: 50px\"><label>mid v1</label></row>") owner: nil error: NULL];
      [outer addSubview: left style: @"width: 30px"];
      [outer addSubview: mid style: nil];
      [outer addSubview: right style: @"width: 30px"];
      [w setContentView: outer];
      [outer setFrame: NSMakeRect(0, 0, 400, 50)];
      [outer layoutTrellis];
      TRBoxView *mid2 = [TRLoader replaceBox: mid withDocument: Doc(@"<row style=\"width: 80px\"><label>mid v2</label></row>") owner: nil options: nil error: &err];
      [outer layoutTrellis];
      Expect("a nested box is replaced at its position (between L and R, new width)",
             mid2 != nil && [mid2 superview] == outer && TestIs(NSMinX([mid2 frame]), 30) && TestIs(NSWidth([mid2 frame]), 80)
             && TestIs(NSMinX([right frame]), 110));

      /* A value the new markup states wins over the old view's: the app
         redraws from its model (aimanager-next's filter chip stayed on
         after Clear redrew it checked="no"). Unstated ones carry over. */
      {
        NSString *(^Chips)(NSString *, NSString *) = ^NSString *(NSString *chk, NSString *sel) {
          return [NSString stringWithFormat:
            @"<column><row><button id=\"pf-resp\" no-outlet=\"yes\" kind=\"pill\" checked=\"%@\">Responsibility</button>"
            @"<checkbox id=\"loose\" no-outlet=\"yes\" title=\"Loose\"/>"
            @"<segmented id=\"mode\" no-outlet=\"yes\"><item selected=\"%@\">Table</item><item>Build</item></segmented></row></column>",
            chk, sel];
        };
        TRBoxView *c1 = [TRLoader loadDocument: Doc(Chips(@"no", @"yes")) owner: nil error: &err];
        NSButton *chip = (NSButton *)Find(c1, @"pf-resp");
        [chip setState: NSOnState];   /* the click */
        [(NSButton *)Find(c1, @"loose") setState: NSOnState];
        [(NSSegmentedControl *)Find(c1, @"mode") setSelectedSegment: 1];
        TRBoxView *c2 = [TRLoader replaceBox: c1 withDocument: Doc(Chips(@"yes", @"no")) owner: nil options: nil error: &err];
        Expect("the app's redraw with checked=\"yes\": on", [(NSButton *)Find(c2, @"pf-resp") state] == NSOnState);
        TRBoxView *c3 = [TRLoader replaceBox: c2 withDocument: Doc(Chips(@"no", @"yes")) owner: nil options: nil error: &err];
        Expect("...Clear redraws it checked=\"no\": off, though the old chip was on",
               [(NSButton *)Find(c3, @"pf-resp") state] == NSOffState);
        Expect("...a segmented control's selected= wins over the old selection too",
               [(NSSegmentedControl *)Find(c3, @"mode") selectedSegment] == 0);
        Expect("...a check box whose markup says nothing still keeps what was clicked",
               [(NSButton *)Find(c3, @"loose") state] == NSOnState);
      }

      /* A secure field starts empty in the new version, whichever of the
         two versions says secure="yes"; the field beside it carries over. */
      {
        NSString *(^Form)(BOOL) = ^NSString *(BOOL secure) {
          return [NSString stringWithFormat: @"<column><field id=\"user\" no-outlet=\"yes\"/>"
                  @"<field id=\"entry\" no-outlet=\"yes\" secure=\"%@\"/></column>", secure ? @"yes" : @"no"];
        };
        BOOL from[3] = { YES, YES, NO }, to[3] = { YES, NO, YES };
        const char *what[3] = { "a secure field isn't carried over", "...nor into a plain field with its id", "...nor a plain field's text into a secure one" };
        for (int i = 0; i < 3; i++)
          {
            TRBoxView *f1 = [TRLoader loadDocument: Doc(Form(from[i])) owner: nil error: &err];
            [(NSTextField *)Find(f1, @"user") setStringValue: @"kim"];
            [(NSTextField *)Find(f1, @"entry") setStringValue: @"swordfish"];
            BOOL typed = [[(NSTextField *)Find(f1, @"entry") stringValue] isEqual: @"swordfish"]
              && [Find(f1, @"entry") isKindOfClass: [NSSecureTextField class]] == from[i];
            TRBoxView *f2 = [TRLoader replaceBox: f1 withDocument: Doc(Form(to[i])) owner: nil options: nil error: &err];
            NSTextField *e2 = (NSTextField *)Find(f2, @"entry");
            Expect(what[i], typed && e2 != nil && [e2 isKindOfClass: [NSSecureTextField class]] == to[i]
                   && [[e2 stringValue] length] == 0);
            Expect("...the field beside it is", [[(NSTextField *)Find(f2, @"user") stringValue] isEqual: @"kim"]);
          }
      }

      /* 4. keep="yes": the live view itself moves across. */
      TRBoxView *k1 = [TRLoader loadDocument: Doc(@"<column><label>one</label>"
                         @"<view id=\"term\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" style=\"height: 60px\"/>"
                         @"<view id=\"plain\" no-outlet=\"yes\" type=\"LiveView\" style=\"height: 20px\"/></column>")
                                         owner: nil error: &err];
      [w setContentView: k1];
      [k1 setFrame: NSMakeRect(0, 0, 400, 300)];
      [k1 layoutTrellis];
      LiveView *term = (LiveView *)Find(k1, @"term");
      NSView *plain = Find(k1, @"plain");
      [w makeFirstResponder: term.inner];
      int made = gLiveMade;
      NSError *ke = nil;
      TRBoxView *kbad = [TRLoader replaceBox: k1 withDocument: Doc(@"<column><view id=\"term\" type=\"LiveView\" keep=\"yes\"/><nonsense/></column>")
                                      owner: nil options: nil error: &ke];
      Expect("keep: a version that doesn't load leaves the live view in the old tree",
             kbad == nil && [term superview] == k1 && [w contentView] == k1);
      TRBoxView *k2 = [TRLoader replaceBox: k1 withDocument: Doc(@"<column><label>two</label><label>more</label>"
                         @"<view id=\"term\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" style=\"height: 90px\"/>"
                         @"<view id=\"plain\" no-outlet=\"yes\" type=\"LiveView\" style=\"height: 20px\"/></column>")
                                      owner: nil options: nil error: &err];
      [k2 layoutTrellis];
      if (!k2) printf("     keep swap: %s\n", [[err localizedDescription] UTF8String]);
      Expect("keep: the same instance is in the new tree; a view without keep is new",
             k2 != nil && Find(k2, @"term") == term && [term superview] == k2 && Find(k2, @"plain") != plain
             && gLiveMade == made + 1);
      /* keep across a window-header change (aimanager-next: the board's
         header subtitle changes during zoom; Card Table lives in the kept
         view and must survive). */
      {
        NSWindow *hw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [hw setReleasedWhenClosed: NO];
        NSString *(^Board)(NSString *) = ^NSString *(NSString *sub) {
          return [NSString stringWithFormat: @"<column><window-header title=\"Board\" subtitle=\"%@\">"
                  @"<button no-outlet=\"yes\" kind=\"primary\">New card</button></window-header>"
                  @"<split><column style=\"width: 160px\"><label>Side</label></column>"
                  @"<view id=\"board\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" style=\"flex-grow: 1\"/></split></column>", sub];
        };
        TRBoxView *h1 = [TRLoader loadDocument: Doc(Board(@"12 cards")) owner: nil error: &err];
        [hw setContentView: h1];
        [h1 setFrame: NSMakeRect(0, 0, 600, 400)];
        [h1 layoutTrellis];
        LiveView *board = (LiveView *)Find(h1, @"board");
        NSView *cardTable = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 50, 50)];
        [board addSubview: cardTable];
        TRBoxView *h2 = [TRLoader replaceBox: h1 withDocument: Doc(Board(@"zoomed: Parser")) owner: nil options: nil error: &err];
        if (!h2) printf("     header keep: %s\n", [[err localizedDescription] UTF8String]);
        [h2 layoutTrellis];
        Expect("keep across a window-header change: the same view, its own subview inside",
               h2 != nil && Find(h2, @"board") == board && [cardTable superview] == board && [board window] == hw);
        TRBoxView *h3 = [TRLoader replaceBox: h2 withDocument: Doc(Board(@"back")) owner: nil options: nil error: &err];
        Expect("...and again on the next change", h3 != nil && Find(h3, @"board") == board && [cardTable superview] == board);
        /* A screen without the slot (Today) parks the live view; the next
           screen with the slot gets the same one back (aimanager-next). */
        TRBoxView *today = [TRLoader replaceBox: h3 withDocument: Doc(@"<column><label>Today</label></column>")
                                          owner: nil options: nil error: &err];
        Expect("a version without the kept view's element parks it, alive",
               today != nil && Find(today, @"board") == nil && [TRLoader parkedKeptView: @"board"] == board && [board window] == nil);
        TRBoxView *back = [TRLoader replaceBox: today withDocument: Doc(Board(@"back again")) owner: nil options: nil error: &err];
        Expect("...and the next version with it gets the same instance back, its subview inside, no longer parked",
               back != nil && Find(back, @"board") == board && [cardTable superview] == board && [board window] == hw
               && [TRLoader parkedKeptView: @"board"] == nil);
        /* The old box freed while the view is parked: it clears its
           subviews' identifiers as it goes, and the view must still be
           found by its id when it comes back (aimanager-next's project
           switch; the view straight in a column, as there). */
        {
          NSWindow *pw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                       backing: NSBackingStoreBuffered defer: NO];
          [pw setReleasedWhenClosed: NO];
          NSString *withK = @"<column><view type=\"LiveView\" id=\"pk\" no-outlet=\"yes\" keep=\"yes\"/></column>";
          NSView *pk = nil;
          __weak TRBoxView *weakA = nil;
          TRBoxView *b = nil;
          @autoreleasepool
            {
              TRBoxView *a = [TRLoader loadDocument: Doc(withK) owner: nil error: &err];
              [pw setContentView: a];
              pk = Find(a, @"pk");
              weakA = a;
              b = [TRLoader replaceBox: a withDocument: Doc(@"<column><label>other</label></column>") owner: nil options: nil error: &err];
              a = nil;
            }
          [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
          printf("     parked: old box freed %d, id now %s\n", weakA == nil, [[pk identifier] ?: @"(nil)" UTF8String]);
          TRBoxView *c = [TRLoader replaceBox: b withDocument: Doc(withK) owner: nil options: nil error: &err];
          Expect("...a parked view whose old box was freed comes back with its id, found by viewWithIdentifier:",
                 pk != nil && c != nil && [[pk identifier] isEqualToString: @"pk"] && Find(c, @"pk") == pk && [pk window] == pw);
          [pw close];
        }
        TRBoxView *away = [TRLoader replaceBox: back withDocument: Doc(@"<column><label>Agents</label></column>")
                                         owner: nil options: nil error: &err];
        [TRLoader dropKeptView: @"board"];
        TRBoxView *fresh = [TRLoader replaceBox: away withDocument: Doc(Board(@"fresh")) owner: nil options: nil error: &err];
        Expect("...and one the app dropped is built anew", fresh != nil && Find(fresh, @"board") != nil
               && Find(fresh, @"board") != board && [TRLoader parkedKeptView: @"board"] == nil);
        [hw close];
      }
      /* Two fields with the same id in kept views (two chats, each with its
         "say" box): each keeps its own text, and the keyboard stays in the
         one it was in (aimanager-next). */
      {
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        NSString *(^Two)(NSString *) = ^NSString *(NSString *n) {
          return [NSString stringWithFormat: @"<column><label>%@</label><field id=\"own\" no-outlet=\"yes\"/>"
                  @"<view id=\"twokept\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" style=\"height: 200px\"/></column>", n];
        };
        TRBoxView *t1 = [TRLoader loadDocument: Doc(Two(@"3")) owner: nil error: &err];
        [tw setContentView: t1];
        [t1 setFrame: NSMakeRect(0, 0, 400, 300)];
        [t1 layoutTrellis];
        NSView *kept = Find(t1, @"twokept");
        NSTextView *a = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 100, 40)], *b = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 50, 100, 40)];
        for (NSTextView *t in @[a, b]) { [t setIdentifier: @"say"]; [kept addSubview: t]; }
        [a setString: @"for the first"];
        [b setString: @"for the second"];
        [b setSelectedRange: NSMakeRange(3, 4)];
        [(NSTextField *)Find(t1, @"own") setStringValue: @"typed"];
        [tw makeFirstResponder: b];
        TRBoxView *t2 = [TRLoader replaceBox: t1 withDocument: Doc(Two(@"4")) owner: nil options: nil error: &err];
        if (!t2) printf("     two kept: %s\n", [[err localizedDescription] UTF8String]);
        Expect("keep: two fields with one id inside it each keep their own text",
               t2 != nil && Find(t2, @"twokept") == kept && [[a string] isEqual: @"for the first"] && [[b string] isEqual: @"for the second"]);
        Expect("...and the keyboard stays in the one it was in, its selection too",
               [tw firstResponder] == b && NSEqualRanges([b selectedRange], NSMakeRange(3, 4)));
        Expect("...while a field that isn't kept still gets its text back",
               [[(NSTextField *)Find(t2, @"own") stringValue] isEqual: @"typed"]);
        /* A one-line field: given the keyboard it selects all its text, and
           the next key would replace what was typed. */
        NSTextField *f = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 100, 100, 24)], *g = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 130, 100, 24)];
        for (NSTextField *t in @[f, g]) { [t setIdentifier: @"answer"]; [kept addSubview: t]; }
        [f setStringValue: @"other"];
        [g setStringValue: @"the first one"];
        [tw makeFirstResponder: g];
        [[g currentEditor] setSelectedRange: NSMakeRange(4, 5)];
        /* A scroll view of the application's own keeps its place. */
        NSScrollView *sv = [[NSScrollView alloc] initWithFrame: NSMakeRect(120, 0, 80, 60)];
        [sv setDocumentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 80, 600)]];
        [kept addSubview: sv];
        [[sv contentView] scrollToPoint: NSMakePoint(0, 210)];
        TRBoxView *t3 = [TRLoader replaceBox: t2 withDocument: Doc(Two(@"5")) owner: nil options: nil error: &err];
        NSText *ed = [g currentEditor];
        Expect("...and a field's selection is what it was, not all its text",
               t3 != nil && ed != nil && NSEqualRanges([ed selectedRange], NSMakeRange(4, 5)));
        [ed insertText: @"last"];
        Expect("...so typing replaces only that", [[ed string] isEqual: @"the last one"] && [[f stringValue] isEqual: @"other"]);
        Expect("...and a scroll view stays where it was scrolled to", TestIs(NSMinY([[sv contentView] bounds]), 210));
        /* Parked, with the keyboard in it: a new field with the same id gets
           neither its text nor the keyboard. */
        TRBoxView *t4 = [TRLoader replaceBox: t3 withDocument: Doc(@"<column><field id=\"answer\" no-outlet=\"yes\"/></column>") owner: nil options: nil error: &err];
        NSTextField *n = (NSTextField *)Find(t4, @"answer");
        Expect("...and a parked view gives its text and keyboard to no other field",
               n != nil && n != g && [[n stringValue] length] == 0 && [n currentEditor] == nil);
        [TRLoader dropKeptView: @"twokept"];
        [tw close];
      }
      Expect("keep: it takes the new version's place and style", TestIs(NSHeight([term frame]), 90)
             && [[k2 subviews] count] == 4 && [k2 nodeForSubview: term] != nil);
      Expect("keep: the keyboard stays in it", [w firstResponder] == term.inner);
      TRBoxView *k3 = [TRLoader replaceBox: k2 withDocument: Doc(@"<column><view id=\"term\" no-outlet=\"yes\" type=\"OtherLive\" keep=\"yes\"/></column>")
                                      owner: nil options: nil error: &err];
      Expect("keep: a different type= builds a new view", k3 != nil && [Find(k3, @"term") isKindOfClass: [OtherLive class]]);
      Expect("keep needs an id", ErrorFor(@"<column><view type=\"LiveView\" keep=\"yes\"/></column>") != nil);

      /* 5. In a bottom panel, hidden and shown again. */
      NSString *(^Panel)(BOOL) = ^NSString *(BOOL hidden) {
        return [NSString stringWithFormat: @"<column><split id=\"sp\" no-outlet=\"yes\" kind=\"bottom-panel\" style=\"flex-grow: 1\">"
                @"<column><label>main</label></column>"
                @"<view id=\"term\" no-outlet=\"yes\" type=\"LiveView\" keep=\"yes\" style=\"height: 80px\"%@/></split></column>",
                hidden ? @" hidden=\"yes\"" : @""];
      };
      TRBoxView *p1 = [TRLoader loadDocument: Doc(Panel(NO)) owner: nil error: &err];
      [w setContentView: p1];
      [p1 setFrame: NSMakeRect(0, 0, 400, 300)];
      [p1 layoutTrellis];
      LiveView *pt = (LiveView *)Find(p1, @"term");
      [w makeFirstResponder: pt.inner];
      TRBoxView *p2 = [TRLoader replaceBox: p1 withDocument: Doc(Panel(NO)) owner: nil options: nil error: &err];
      [p2 layoutTrellis];
      TRSplitView *sp2 = (TRSplitView *)Find(p2, @"sp");
      Expect("keep in a split pane: same instance, a pane of the new split, focus kept",
             pt != nil && Find(p2, @"term") == pt && [pt superview] == sp2 && [[sp2 panes] containsObject: pt]
             && [w firstResponder] == pt.inner);
      TRBoxView *p3 = [TRLoader replaceBox: p2 withDocument: Doc(Panel(YES)) owner: nil options: nil error: &err];
      [p3 layoutTrellis];
      TRSplitView *sp3 = (TRSplitView *)Find(p3, @"sp");
      Expect("...hidden in the next version: still that instance, out of the split",
             [[sp3 panes] containsObject: pt] && [pt superview] != sp3);
      TRBoxView *p4 = [TRLoader replaceBox: p3 withDocument: Doc(Panel(NO)) owner: nil options: nil error: &err];
      [p4 layoutTrellis];
      TRSplitView *sp4 = (TRSplitView *)Find(p4, @"sp");
      Expect("...shown again: the same instance is back in the split",
             Find(p4, @"term") == pt && [pt superview] == sp4 && NSHeight([pt frame]) > 0);
      KeptSource(w);
      [w close];
    }
  printf("%s\n", gFail ? "SWAP FAIL" : "SWAP OK");
  return gFail ? 1 : 0;
}
