/* Swapping a document version in place (+[TRLoader replaceBox:...],
   headless):
   - the new box takes the old one's place (window content view, or a
     nested box at the same position in its Trellis parent);
   - by id: focus and a field's selection, typed text, check box,
     pop-up, scroll position carry over; a bound field keeps the model's
     value;
   - a document that doesn't load leaves the old tree in place.
   Prints SWAP OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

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
      NSTextField *left = [NSTextField labelWithString: @"L"];
      NSTextField *right = [NSTextField labelWithString: @"R"];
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
             mid2 != nil && [mid2 superview] == outer && NSMinX([mid2 frame]) == 30 && NSWidth([mid2 frame]) == 80
             && NSMinX([right frame]) == 110);
      [w close];
    }
  printf("%s\n", gFail ? "SWAP FAIL" : "SWAP OK");
  return gFail ? 1 : 0;
}
