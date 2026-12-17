/* <rich-text> (headless): an app's attributed string shown read-only,
   selectable and copyable, sized by width; CSS font and colour under runs
   that have none; bind= with an attributed string; a link click sends
   action= to the owner; not a Tab stop; freed whole. Prints RICHTEXTEL OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

@interface Owner : NSObject
{
@public
  id link;
  id sender;
  int opened;
}
- (void)openLink:(id)sender;
@end
@implementation Owner
- (void)openLink:(id)s { sender = s; link = [(TRRichText *)s clickedLink]; opened++; }
@end

@interface Chat : NSObject
@property (nonatomic, copy) NSAttributedString *body;
@end
@implementation Chat
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSAttributedString *Message(void)
{
  NSMutableAttributedString *m = [[NSMutableAttributedString alloc] initWithString:
    @"The build is green on every target; see the run for the details of each check, then ship it."];
  NSFont *bold = [[NSFontManager sharedFontManager] convertFont: [NSFont systemFontOfSize: 13] toHaveTrait: NSBoldFontMask];
  [m addAttribute: NSFontAttributeName value: bold range: NSMakeRange(13, 5)];                 /* "green" */
  [m addAttribute: NSLinkAttributeName value: @"https://example.com/run/7" range: NSMakeRange(42, 3)];   /* "run" */
  return m;
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      Owner *owner = [Owner new];
      Chat *chat = [Chat new];
      NSError *err = nil;
      NSString *src =
        @"<column>\n"
        @"  <rich-text id=\"msg\" no-outlet=\"yes\" class=\"msg\" action=\"openLink:\">Loading</rich-text>\n"
        @"  <rich-text id=\"bound\" no-outlet=\"yes\" bind=\"body\"/>\n"
        @"  <field id=\"after\" no-outlet=\"yes\"/>\n"
        @"</column>\n"
        @"<style> .msg { font-size: 15px; color: #336699; } </style>\n";
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = chat;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"rt.trellis" error: NULL]
                                         owner: owner options: o error: &err];
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      TRRichText *msg = (TRRichText *)[TRLoader viewWithIdentifier: @"msg" inView: root];
      TRRichText *bound = (TRRichText *)[TRLoader viewWithIdentifier: @"bound" inView: root];
      Expect("<rich-text> is a TRRichText (a TRTextView), read-only and selectable",
             [msg isKindOfClass: [TRRichText class]] && [msg isKindOfClass: [TRTextView class]]
             && ![msg isEditable] && [msg isSelectable] && ![msg drawsBackground]);
      Expect("...its markup text stands in until the app sets a string", [[msg string] isEqualToString: @"Loading"]);

      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 300)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root layoutTrellis];

      msg.attributedString = Message();
      [root layoutTrellis];
      NSTextStorage *ts = [msg textStorage];
      NSFont *f0 = [ts attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
      NSFont *fb = [ts attribute: NSFontAttributeName atIndex: 14 effectiveRange: NULL];
      NSColor *c0 = [[ts attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]
                     colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
      NSColor *want = [TRColorFromCSS(@"#336699") colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
      Expect("runs with no font take the CSS font-size; a run with its own (bold) keeps it",
             fabs([f0 pointSize] - 15) < 0.01 && fabs([fb pointSize] - 13) < 0.01
             && ([[NSFontManager sharedFontManager] traitsOfFont: fb] & NSBoldFontMask));
      Expect("runs with no colour take the CSS color",
             c0 != nil && want != nil && fabs([c0 redComponent] - [want redComponent]) < 0.01
             && fabs([c0 greenComponent] - [want greenComponent]) < 0.01 && fabs([c0 blueComponent] - [want blueComponent]) < 0.01);
      Expect("...and attributedString is the app's string, unstyled",
             [msg.attributedString isEqualToAttributedString: Message()]);

      /* Sized by width, as a label: wraps when narrow, one line when wide. */
      CGFloat oneLine = [msg trellisSizeForWidth: 2000].height;
      NSSize narrow = [msg trellisSizeForWidth: 160];
      NSSize maxContent = [msg trellisSizeForWidth: CGFLOAT_MAX];
      Expect("sizes by width: taller when narrow, one line at its max-content width",
             narrow.height > 2.5 * oneLine && maxContent.width > 400 && maxContent.width < 2000
             && fabs([msg trellisSizeForWidth: maxContent.width].height - oneLine) < 0.5);
      Expect("...and layout gives it that height at its width",
             fabs(NSHeight([msg frame]) - [msg trellisSizeForWidth: NSWidth([msg frame])].height) < 1
             && NSWidth([msg frame]) > 100);
      if (!(narrow.height > 2.5 * oneLine))
        printf("     oneLine=%.1f narrow=%.1f max=%.1fx%.1f frame=%s\n", oneLine, narrow.height, maxContent.width,
               maxContent.height, [NSStringFromRect([msg frame]) UTF8String]);

      /* Selectable and copyable: Copy is on with a selection. */
      [msg setSelectedRange: NSMakeRange(4, 5)];
      NSMenuItem *copyItem = [[NSMenuItem alloc] initWithTitle: @"Copy" action: @selector(copy:) keyEquivalent: @""];
      Expect("with a selection, Copy is enabled",
             [[[msg string] substringWithRange: [msg selectedRange]] isEqualToString: @"build"]
             && [msg validateUserInterfaceItem: copyItem]);
#ifdef GNUSTEP
      /* (Cocoa's text view writes no pasteboard in a session without a
         login window, a plain NSTextView included: checked here only.) */
      NSPasteboard *pb = [NSPasteboard pasteboardWithUniqueName];
      BOOL wrote = [msg writeSelectionToPasteboard: pb types: @[ NSPasteboardTypeString ]];
      Expect("...and the selection copies as text", wrote && [[pb stringForType: NSPasteboardTypeString] isEqualToString: @"build"]);
      [pb releaseGlobally];
#endif

      /* Not a Tab stop; a click still makes it first responder. */
      Expect("not a Tab stop, but takes a click", ![msg canBecomeKeyView] && [msg acceptsFirstResponder]);

      /* A link sends action= to the owner. */
      [msg clickedOnLink: @"https://example.com/run/7" atIndex: 43];
      Expect("a link click sends action= with clickedLink set (and cleared after)",
             owner->opened == 1 && owner->sender == msg && [owner->link isEqual: @"https://example.com/run/7"]
             && msg.clickedLink == nil);

      /* ...from a real click on the link's text (the view's own mouse
         handling, not a direct call). */
      {
        NSLayoutManager *lm = [msg layoutManager];
        NSRange g = [lm glyphRangeForCharacterRange: NSMakeRange(42, 3) actualCharacterRange: NULL];
        NSRect r = [lm boundingRectForGlyphRange: g inTextContainer: [msg textContainer]];
        NSPoint p = NSMakePoint(NSMidX(r) + [msg textContainerOrigin].x, NSMidY(r) + [msg textContainerOrigin].y);
        NSPoint inWin = [msg convertPoint: p toView: nil];
        NSEvent *(^ev)(NSEventType, NSPoint) = ^NSEvent *(NSEventType t, NSPoint at) {
          return [NSEvent mouseEventWithType: t location: at modifierFlags: 0 timestamp: [[NSProcessInfo processInfo] systemUptime]
                                windowNumber: [win windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1];
        };
        [NSApp postEvent: ev(NSEventTypeLeftMouseUp, inWin) atStart: NO];
        [msg mouseDown: ev(NSEventTypeLeftMouseDown, inWin)];
        Expect("a click on a link's text sends action=", owner->opened == 2 && [owner->link isEqual: @"https://example.com/run/7"]);
        if (owner->opened != 2) printf("     opened=%d at %s\n", owner->opened, [NSStringFromPoint(p) UTF8String]);
        /* A click on plain text doesn't. */
        NSRange g0 = [lm glyphRangeForCharacterRange: NSMakeRange(1, 1) actualCharacterRange: NULL];
        NSRect r0 = [lm boundingRectForGlyphRange: g0 inTextContainer: [msg textContainer]];
        inWin = [msg convertPoint: NSMakePoint(NSMidX(r0) + [msg textContainerOrigin].x, NSMidY(r0) + [msg textContainerOrigin].y) toView: nil];
        [NSApp postEvent: ev(NSEventTypeLeftMouseUp, inWin) atStart: NO];
        [msg mouseDown: ev(NSEventTypeLeftMouseDown, inWin)];
        Expect("...and a click on plain text doesn't", owner->opened == 2);
      }

      /* bind= takes an attributed string, or plain text. */
      chat.body = Message();
      Expect("bind= sets the attributed string", [bound.attributedString isEqualToAttributedString: Message()]);
      chat.body = (id)@"plain words";
      Expect("...and plain text", [[bound string] isEqualToString: @"plain words"]);

      /* An action the owner lacks is a load error. */
      NSError *aerr = nil;
      TRBoxView *bad = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column><rich-text action=\"nothingHere:\"/></column>" name: @"b.trellis" error: NULL] owner: owner options: nil error: &aerr];
      Expect("an action the owner lacks is a load error",
             bad == nil && [[aerr localizedDescription] rangeOfString: @"does not implement"].location != NSNotFound);

#ifdef GNUSTEP
      /* Freed whole when it goes (TRTextView; Cocoa's text views go
         later, a plain NSTextView's too). */
      __weak TRRichText *gone = nil;
      @autoreleasepool
        {
          TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
            @"<column><rich-text id=\"x\" no-outlet=\"yes\">gone soon</rich-text></column>" name: @"g.trellis" error: NULL]
                                          owner: nil options: nil error: NULL];
          gone = (TRRichText *)[TRLoader viewWithIdentifier: @"x" inView: b];
          ((TRRichText *)gone).attributedString = Message();
          b = nil;
        }
      @autoreleasepool
        {
          NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
          while ([until timeIntervalSinceNow] > 0)
            [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
        }
      Expect("freed when its box goes", gone == nil);
#endif
      [win close];
    }
  printf(gFail ? "RICHTEXTEL FAIL\n" : "RICHTEXTEL OK\n");
  return gFail ? 1 : 0;
}
