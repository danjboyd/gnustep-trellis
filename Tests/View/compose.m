/* Compose-style controls (headless):
   - <field style="border: none; background: transparent"> drops the bezel
     and background; font-size/font-weight reach the editing font; a
     background colour draws; the chrome comes back when the style goes;
   - <textarea>: a reading column (max-width + margin: 0 auto) inside a
     <scroll>; CSS font-size and line-height; rows= minimum height; grows
     as text is typed and shrinks back; undo; the owner as delegate gets
     textDidChange:; placeholder; bind= sets the text; swap in place keeps
     the typed text and selection;
   - rich="yes" (0.13.1): bold, italic and underline on a selection and
     for typing, kept by restyling; lists (Return continues, Return on an
     empty item ends), quotes, links; HTML out and in (round trips, and
     foreign HTML's blocks, entities and whitespace); plain paste.
   Prints COMPOSE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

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

@interface Owner : NSObject
@property (nonatomic) int changes;
@property (nonatomic, copy) NSString *draftBody;
@end
@implementation Owner
- (void)textDidChange:(NSNotification *)n { (void)n; self.changes++; }
@end

@interface FormatCounter : NSObject
@property (nonatomic) int posted;
@end
@implementation FormatCounter
- (void)formatChanged:(NSNotification *)n { (void)n; self.posted++; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

static NSString *Doc(int version)
{
  return [NSString stringWithFormat:
    @"<column style=\"height: 100%%\">\n"
    @"  <row id=\"hdr\" no-outlet=\"yes\" style=\"border-bottom: 1px solid #ccc; padding: 4px\">\n"
    @"    <field id=\"subject\" no-outlet=\"yes\" placeholder=\"Subject\" style=\"border: none; background: transparent; font-size: 20px; font-weight: bold; flex-grow: 1\"/>\n"
    @"    <field id=\"tinted\" no-outlet=\"yes\" placeholder=\"x\" style=\"background-color: #ffeecc\"/>\n"
    @"    <field id=\"plain\" no-outlet=\"yes\" placeholder=\"Plain\"/>\n"
    @"    <button id=\"pill\" no-outlet=\"yes\" style=\"background-color: #ffffff; border: 1px solid #cccccc; border-radius: 999px; padding: 4px 10px\">Shorter</button>\n"
    @"    <button id=\"outline\" no-outlet=\"yes\" style=\"border: 1px solid #cccccc\">Check facts</button>\n"
    @"  </row>\n"
    @"  <scroll id=\"sc\" no-outlet=\"yes\" style=\"flex-grow: 1\">\n"
    @"    <column style=\"padding: 10px\">\n"
    @"      <textarea id=\"body\" no-outlet=\"yes\" placeholder=\"Message\" rows=\"3\" bind=\"draftBody\"\n"
    @"                style=\"max-width: 300px; margin: 0 auto; font-size: 16px; line-height: 24px\"/>\n"
    @"      <textarea id=\"notes\" no-outlet=\"yes\" placeholder=\"Notes\"/>\n"
    @"      %@\n"
    @"    </column>\n"
    @"  </scroll>\n"
    @"</column>", version == 2 ? @"<label>Signature</label>" : @""];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *owner = [Owner new];
      owner.draftBody = @"";
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = owner;
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: Doc(1) name: @"compose.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: o error: &err] : nil;
      if (!box) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[FocusWindow alloc] initWithContentRect: NSMakeRect(0, 0, 520, 500)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 520, 500)];
      [box layoutTrellis];
      [w makeKeyAndOrderFront: nil];

      /* 1. Fields. */
      NSTextField *subject = (NSTextField *)Find(box, @"subject");
      Expect("border: none drops the bezel and border", ![subject isBezeled] && ![subject isBordered]);
      Expect("background: transparent stops drawing the background", ![subject drawsBackground]);
      NSFontManager *fm = [NSFontManager sharedFontManager];
      Expect("font-size and font-weight reach the field's (editing) font",
             fabs([[subject font] pointSize] - 20) < 0.01 && ([fm traitsOfFont: [subject font]] & NSBoldFontMask));
      [w makeFirstResponder: subject];
      NSText *fe = [subject currentEditor];
      /* Newer libs-gui copies the cell's background to the editor anyway;
         older ones paint controlColor unless Trellis's cell says otherwise. */
      Expect("a transparent field gets Trellis's field cell (editor follows its background)",
             [NSStringFromClass([[subject cell] class]) isEqual: @"TRTransparentFieldCell"]);
      Expect("while editing, the field editor doesn't paint over the transparent field",
             fe != nil && [fe respondsToSelector: @selector(drawsBackground)] && ![(NSTextView *)fe drawsBackground]);
      [w makeFirstResponder: nil];
      NSTextField *tinted = (NSTextField *)Find(box, @"tinted");
#ifdef GNUSTEP
      NSColor *tc = [[tinted backgroundColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
      /* CSS colours are sRGB on Cocoa; Generic (calibrated) RGB shifts them by ~15/255. */
      NSColor *tc = [[tinted backgroundColor] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
      Expect("background-color draws that colour", [tinted drawsBackground] && fabs([tc redComponent] - 1) < 0.01
             && fabs([tc blueComponent] - 0.8) < 0.01);
      TRFlatButtonCell *pc = (TRFlatButtonCell *)[(NSButton *)Find(box, @"pill") cell];
      TRFlatButtonCell *oc = (TRFlatButtonCell *)[(NSButton *)Find(box, @"outline") cell];
      Expect("a styled button's border draws an outline in border-color",
             [pc isKindOfClass: [TRFlatButtonCell class]] && pc.borderColor != nil && pc.fillColor != nil);
      Expect("a border alone makes a button styled (outline, no fill)",
             [oc isKindOfClass: [TRFlatButtonCell class]] && oc.borderColor != nil && oc.fillColor == nil);
      NSTextField *plain = (NSTextField *)Find(box, @"plain");
      Expect("an unstyled field keeps its bezel", [plain isBezeled]);
      TRBoxView *hdr = (TRBoxView *)Find(box, @"hdr");
      [hdr setStyleDeclarations: @"border-style: solid; background: initial" forSubview: subject];
      [box layoutTrellis];
      Expect("the bezel and background come back when the style is overridden", [subject isBezeled] && [subject drawsBackground]);
      [hdr setStyleDeclarations: @"border: none; background: transparent; font-size: 20px; font-weight: bold; flex-grow: 1" forSubview: subject];
      [box layoutTrellis];

      /* 2. Textarea. */
      TRTextArea *body = (TRTextArea *)Find(box, @"body");
      Expect("<textarea> is a TRTextArea, plain text with undo", [body isKindOfClass: [TRTextArea class]]
             && ![body isRichText] && [body allowsUndo]);
      Expect("max-width + margin: 0 auto: a 300 px column, centred", fabs(NSWidth([body frame]) - 300) < 0.5
             && fabs(NSMidX([body frame]) - NSMidX([[body superview] bounds])) < 1);
      Expect("font-size from CSS", fabs([[body font] pointSize] - 16) < 0.01);
      CGFloat h0 = NSHeight([body frame]);
      Expect("rows=3 with line-height 24px: 3 lines tall when empty (72 + insets)", fabs(h0 - (72 + 4)) < 1);
      Expect("placeholder kept", [body.placeholderString isEqual: @"Message"]);
      Expect("the owner (it has -textDidChange:) is the delegate", [body delegate] == (id)owner);

      [w makeFirstResponder: body];
      for (int i = 0; i < 9; i++) [body insertText: i ? @"\nAnother line of the reply" : @"Hi Kim,"];
      Turn();
      CGFloat h1 = NSHeight([body frame]);
      Expect("typing 9 lines grows it (to 9 x 24 + insets)", fabs(h1 - (9 * 24 + 4)) < 1);
      Expect("the delegate got textDidChange:", owner.changes >= 9);
      NSScrollView *sc = (NSScrollView *)Find(box, @"sc");
      Expect("the scroll view's content grew with it", NSHeight([[sc documentView] frame]) >= h1 + 20);
      [[body undoManager] undo];
      Turn();
      Expect("undo works", [[body string] length] < [@"Hi Kim," length] + 8 * 26);

      [body setString: @""];
      Turn();
      Expect("emptied, it shrinks back to rows=3", fabs(NSHeight([body frame]) - h0) < 1);

      /* 3. Binding sets it. */
      owner.draftBody = @"Drafted by the agent.\nSecond line.";
      Turn();
      Expect("bind= sets the text", [[body string] isEqual: @"Drafted by the agent.\nSecond line."]);

      /* 4. Swap keeps an (unbound) textarea's typed text and selection;
            a bound one follows the model. */
      TRTextArea *notes = (TRTextArea *)Find(box, @"notes");
      [notes setString: @"Typed by the user"];
      [notes setSelectedRange: NSMakeRange(6, 2)];
      TRMarkupDocument *d2 = [TRMarkupDocument documentWithString: Doc(2) name: @"compose.trellis" error: &err];
      TRBoxView *b2 = [TRLoader replaceBox: box withDocument: d2 owner: owner options: nil error: &err];
      if (!b2) printf("     swap: %s\n", [[err localizedDescription] UTF8String]);
      TRTextArea *notes2 = (TRTextArea *)Find(b2, @"notes");
      Expect("swap in place keeps a textarea's text and selection",
             [[notes2 string] isEqual: @"Typed by the user"] && NSEqualRanges([notes2 selectedRange], NSMakeRange(6, 2)));
      [w close];
      /* Max-content: a textarea with no width given gets a real width
         (about 20 characters), not CGFLOAT_MAX squeezed to nothing. */
      TRTextArea *bare = [[TRTextArea alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      NSSize mc = [bare trellisSizeForWidth: CGFLOAT_MAX];
      Expect("max-content: a textarea's natural width is finite and at least ~20 characters",
             mc.width < 2000 && mc.width >= 10 * [[bare font] pointSize]);
      TRMarkupDocument *rd = [TRMarkupDocument documentWithString:
        @"<row style=\"width: 400px\"><column style=\"flex-grow: 1; min-width: 0\"><textarea id=\"t\" no-outlet=\"yes\" rows=\"3\"/></column></row>"
                                                             name: @"r.trellis" error: NULL];
      TRBoxView *rb = [TRLoader loadDocument: rd owner: nil options: nil error: &err];
      [rb setFrame: NSMakeRect(0, 0, 400, 100)];
      [rb layoutTrellis];
      Expect("a textarea in a growing column fills it (not 0 wide)", NSWidth([Find(rb, @"t") frame]) > 300);

      /* kind="document" and "quote" (the pack's look), CSS padding as a
         text inset, marks. */
      TRMarkupDocument *kd = [TRMarkupDocument documentWithString:
        @"<column><textarea id=\"doc\" no-outlet=\"yes\" kind=\"document\" rows=\"2\">Hi Sam, the plan looks right.</textarea>"
        @"<textarea id=\"q\" no-outlet=\"yes\" kind=\"quote\" rows=\"1\">Sam wrote: ship it?</textarea>"
        @"<textarea id=\"pad\" no-outlet=\"yes\" rows=\"1\" style=\"padding: 10px 30px\">x</textarea>"
        @"<textarea id=\"bare\" no-outlet=\"yes\" rows=\"1\">x</textarea></column>" name: @"k.trellis" error: &err];
      TRBoxView *kb = kd ? [TRLoader loadDocument: kd owner: nil options: nil error: &err] : nil;
      [kb setFrame: NSMakeRect(0, 0, 400, 300)];
      [kb layoutTrellis];
      TRTextArea *dta = (TRTextArea *)Find(kb, @"doc"), *pad = (TRTextArea *)Find(kb, @"pad"), *bta = (TRTextArea *)Find(kb, @"bare");
      Expect("textarea kind=document: flat (no background) with the text inset",
             ![dta drawsBackground] && [dta textContainerInset].width >= 8 && [dta textContainerInset].height >= 8);
      Expect("textarea kind=quote: flat, muted", ![(TRTextArea *)Find(kb, @"q") drawsBackground]);
      Expect("padding on a textarea insets its text and adds to its height, not twice",
             fabs([pad textContainerInset].width - 30) < 0.5 && fabs([pad textContainerInset].height - 12) < 0.5
             && fabs(NSHeight([pad frame]) - NSHeight([bta frame]) - 20) < 0.5);
      [dta tr_markRange: NSMakeRange(8, 4)];
      Expect("a mark: one marked range, on the --tr-mark colour", [dta.tr_markedRanges count] == 1
             && NSEqualRanges([dta.tr_markedRanges[0] rangeValue], NSMakeRange(8, 4))
             && [[dta textStorage] attribute: NSBackgroundColorAttributeName atIndex: 9 effectiveRange: NULL] != nil);
      [[dta textStorage] replaceCharactersInRange: NSMakeRange(0, 0) withString: @"Oh, "];
      [dta trellisApplyDeclarations: @{ @"font-size": @"15px" }];
      Expect("...which moves with an edit and survives a restyle",
             [dta.tr_markedRanges count] == 1 && NSEqualRanges([dta.tr_markedRanges[0] rangeValue], NSMakeRange(12, 4)));
      [dta tr_clearMarks];
      Expect("...and clears", [dta.tr_markedRanges count] == 0
             && [[dta textStorage] attribute: NSBackgroundColorAttributeName atIndex: 13 effectiveRange: NULL] == nil);
      /* Tab leaves a textarea, as in a form; accepts-tab types one. */
      {
        TRMarkupDocument *td = [TRMarkupDocument documentWithString:
          @"<column><textarea id=\"ta\" no-outlet=\"yes\" rows=\"2\"/><field id=\"after\" no-outlet=\"yes\"/>"
          @"<textarea id=\"code\" no-outlet=\"yes\" rows=\"2\" accepts-tab=\"yes\"/></column>" name: @"t.trellis" error: &err];
        TRBoxView *tb = td ? [TRLoader loadDocument: td owner: nil options: nil error: &err] : nil;
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskTitled
                                                     backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tb];
        [tb layoutTrellis];
        [tw makeKeyAndOrderFront: nil];
        TRTextArea *ta = (TRTextArea *)Find(tb, @"ta"), *code = (TRTextArea *)Find(tb, @"code");
        NSView *after = Find(tb, @"after");
        [tw makeFirstResponder: ta];
        [ta insertTab: nil];
        id fr = [tw firstResponder];
        BOOL movedOn = fr == after || ([fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)after);
        Expect("Tab in a textarea moves focus to the next field, typing nothing", movedOn && [[ta string] length] == 0);
        [tw makeFirstResponder: ta];
        [ta insertBacktab: nil];
        Expect("...and Shift-Tab moves back, typing nothing", [tw firstResponder] != ta && [[ta string] length] == 0);
        [tw makeFirstResponder: code];
        [code insertTab: nil];
        Expect("accepts-tab=\"yes\": Tab types a tab", [[code string] isEqualToString: @"\t"] && [tw firstResponder] == code);
        [tw close];
      }
      /* Rich composing (0.13.1). */
      {
        NSError *re = nil;
        TRMarkupDocument *rd = [TRMarkupDocument documentWithString:
          @"<column><textarea id=\"rt\" no-outlet=\"yes\" rich=\"yes\" rows=\"4\" style=\"width: 400px\">Hello world</textarea></column>" name: @"r.trellis" error: &re];
        TRBoxView *rb = rd ? [TRLoader loadDocument: rd owner: nil options: nil error: &re] : nil;
        [rb setFrame: NSMakeRect(0, 0, 420, 300)];
        [rb layoutTrellis];
        TRTextArea *rt = (TRTextArea *)Find(rb, @"rt");
        Expect("rich=\"yes\" makes a rich textarea that pastes plain text",
               [rt isRich] && [[rt readablePasteboardTypes] count] == 1);
        FormatCounter *counter = [FormatCounter new];
        [[NSNotificationCenter defaultCenter] addObserver: counter selector: @selector(formatChanged:) name: TRTextAreaFormatDidChangeNotification object: rt];
        NSFontManager *fm = [NSFontManager sharedFontManager];
        [rt setSelectedRange: NSMakeRange(0, 5)];
        [rt tr_toggleBold: nil];
        NSFont *f0 = [[rt textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
        NSFont *f6 = [[rt textStorage] attribute: NSFontAttributeName atIndex: 6 effectiveRange: NULL];
        printf("     bold: f0 %s traits %lx, f6 %s, state %d, posted %d\n", [[f0 fontName] UTF8String], (unsigned long)[fm traitsOfFont: f0],
               [[f6 fontName] UTF8String], [[rt tr_formatState][@"bold"] boolValue], counter.posted);
        Expect("bold on a selection: drawn bold there only, the state says so, a format notification",
               ([fm traitsOfFont: f0] & NSBoldFontMask) && !([fm traitsOfFont: f6] & NSBoldFontMask)
               && [[rt tr_formatState][@"bold"] boolValue] && counter.posted > 0);
        Expect("...and the HTML is <p><b>Hello</b> world</p>", [[rt tr_HTMLString] isEqualToString: @"<p><b>Hello</b> world</p>"]);
        [rt trellisApplyDeclarations: @{ @"font-size": @"20px" }];
        f0 = [[rt textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
        Expect("restyling keeps the bold (and takes the new size)", ([fm traitsOfFont: f0] & NSBoldFontMask) && fabs([f0 pointSize] - 20) < 0.5);
        int before = counter.posted;
        [rt setSelectedRange: NSMakeRange(2, 0)];
        Expect("setting the selection from code posts the format notification", counter.posted > before);
        [rt setSelectedRange: NSMakeRange(0, 5)];
        [rt tr_toggleBold: nil];
        Expect("bold again on an all-bold selection removes it", [[rt tr_HTMLString] isEqualToString: @"<p>Hello world</p>"]);
        [rt setSelectedRange: NSMakeRange(11, 0)];
        [rt tr_toggleItalic: nil];
        Expect("with nothing selected, italic is for what's typed next", [[rt tr_formatState][@"italic"] boolValue]);
        [rt insertText: @"!"];
        Expect("...and the typed text is italic", [[rt tr_HTMLString] isEqualToString: @"<p>Hello world<i>!</i></p>"]);

        [rt tr_setHTMLString: @"<ul><li>one</li><li>two</li></ul><p>after</p>"];
        Expect("lists round-trip through HTML", [[rt tr_HTMLString] isEqualToString: @"<ul><li>one</li><li>two</li></ul><p>after</p>"]);
        [rt setSelectedRange: NSMakeRange(1, 0)];
        NSParagraphStyle *lps = [[rt textStorage] attribute: NSParagraphStyleAttributeName atIndex: 1 effectiveRange: NULL];
        Expect("a list item is indented and its state says bullet", [lps headIndent] > 5 && [[rt tr_formatState][@"list"] isEqual: @"bullet"]);
        [rt setSelectedRange: NSMakeRange(7, 0)];   /* the end of "two" */
        [rt insertNewline: nil];
        BOOL continued = [[rt tr_formatState][@"list"] isEqual: @"bullet"];
        [rt insertNewline: nil];
        Expect("Return in a list item continues the list; Return on the empty item ends it",
               continued && [rt tr_formatState][@"list"] == nil);
        [rt tr_setHTMLString: @"<ul><li>a</li></ul><p>b</p>"];
        [rt setSelectedRange: NSMakeRange(2, 0)];
        [rt insertText: @"x"];
        Expect("typing at the start of the paragraph after a list keeps it out of the list",
               [[rt tr_HTMLString] isEqualToString: @"<ul><li>a</li></ul><p>xb</p>"]);
        [rt setSelectedRange: NSMakeRange(0, 1)];
        [rt tr_toggleNumberedList: nil];
        Expect("numbered list on a bullet item switches it", [[rt tr_HTMLString] isEqualToString: @"<ol><li>a</li></ol><p>xb</p>"]);
        [rt setSelectedRange: NSMakeRange(2, 0)];
        [rt tr_toggleQuote: nil];
        Expect("quote on a paragraph", [[rt tr_HTMLString] isEqualToString: @"<ol><li>a</li></ol><blockquote><p>xb</p></blockquote>"]
               && [[rt tr_formatState][@"quote"] boolValue]);

        NSString *lh = @"<p>See <a href=\"https://example.com/a?b=1&amp;c=2\">docs</a> &amp; more</p>";
        [rt tr_setHTMLString: lh];
        [rt setSelectedRange: NSMakeRange(5, 0)];
        Expect("links round-trip, escaped, and the state names the URL",
               [[rt tr_HTMLString] isEqualToString: lh] && [[rt tr_formatState][@"link"] isEqual: @"https://example.com/a?b=1&c=2"]);
        [rt tr_setLink: nil];
        Expect("removing the link at the insertion point removes the whole link", [[rt tr_HTMLString] isEqualToString: @"<p>See docs &amp; more</p>"]);
        [rt setSelectedRange: NSMakeRange(4, 4)];
        [rt tr_setLink: @"https://example.org"];
        Expect("linking a selection", [[rt tr_HTMLString] isEqualToString: @"<p>See <a href=\"https://example.org\">docs</a> &amp; more</p>"]);
        [rt setSelectedRange: NSMakeRange(4, 4)];
        [rt tr_toggleUnderline: nil];
        Expect("a run that is linked and underlined nests the tags", [[rt tr_HTMLString] isEqualToString: @"<p>See <a href=\"https://example.org\"><u>docs</u></a> &amp; more</p>"]);

        NSString *qh = @"<blockquote><p>Sam wrote</p><blockquote><p>deep</p></blockquote></blockquote><p>reply</p>";
        [rt tr_setHTMLString: qh];
        Expect("nested quotes round-trip", [[rt tr_HTMLString] isEqualToString: qh]);
        [rt tr_setHTMLString: @"<html><head><title>t</title><style>p{}</style></head><body><div>Hi&nbsp;<STRONG>there</STRONG></div>"
                              @"<script>x()</script><!-- c --><p>  two   spaces </p><br><p>e&#8212;&#x2014;nd <span class=\"x\">kept</span></p></body></html>"];
        NSString *got = [rt tr_HTMLString];
        printf("     imported: %s\n", [got UTF8String]);
        Expect("HTML from elsewhere: blocks, strong, entities, whitespace; script, style and comments dropped",
               [got isEqualToString: @"<p>Hi\u00a0<b>there</b></p><p>two spaces</p><p><br></p><p>e\u2014\u2014nd kept</p>"]);
        [rt setRich: NO];
        Expect("rich=\"no\" again drops the formatting", ![rt isRich] && [[rt tr_HTMLString] rangeOfString: @"<b>"].location == NSNotFound);
        [[NSNotificationCenter defaultCenter] removeObserver: counter];
      }
      NSError *ke = nil;
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString: @"<column><textarea kind=\"fancy\"/></column>" name: @"b.trellis" error: &ke];
      Expect("textarea kind=\"fancy\" is an error naming document and quote",
             bd && [TRLoader loadDocument: bd owner: nil options: nil error: &ke] == nil
             && [[ke localizedDescription] rangeOfString: @"document or quote"].location != NSNotFound);
    }
  printf("%s\n", gFail ? "COMPOSE FAIL" : "COMPOSE OK");
  return gFail ? 1 : 0;
}
