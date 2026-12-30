/* Rich text in labels (headless): <b>, <i>, <code>, <span>, <br> and links;
   whitespace collapsing across runs; the style's font and colour under
   the runs; clicking a link sends its action to the owner; an action the
   owner lacks is a load error. Prints RICHTEXT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static NSString *const kSpec =
  @"<column>\n"
  @"  <text id=\"note\" class=\"note\">Ticket <a action=\"openTicket:\" href=\"482\">#482</a> is <b>blocked</b>\n"
  @"    on <i>review</i>; run <code>make check</code>.<br/>See <a href=\"https://example.com/guide\">the guide</a>.</text>\n"
  @"  <label id=\"plain\">No markup here</label>\n"
  @"</column>\n"
  @"<style> .note { font-size: 15px; color: GrayText; } </style>\n";

@interface Owner : NSObject
{
@public
  NSString *opened;
  id sender;
}
- (void)openTicket:(id)sender;
@end
@implementation Owner
- (void)openTicket:(id)s { sender = s; opened = [(TRRichLabel *)s clickedLink]; }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kSpec name: @"rich.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      /* Bind links to the owner (no outlets in this spec). */
      TRRichLabel *note = (TRRichLabel *)[TRLoader viewWithIdentifier: @"note" inView: root];
      Expect("<text> with inline markup is a TRRichLabel", [note isKindOfClass: [TRRichLabel class]]);
      Expect("a plain label stays a plain text field",
             ![[TRLoader viewWithIdentifier: @"plain" inView: root] isKindOfClass: [TRRichLabel class]]);
      note.linkTarget = owner;
      NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 200)
                                                  styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: YES];
      [win setReleasedWhenClosed: NO];
      [win setContentView: root];
      [root layoutTrellis];

      NSString *plain = [note plainText];
      printf("     text: \"%s\"\n", [[plain stringByReplacingOccurrencesOfString: @"\n" withString: @"\\n"] UTF8String]);
      Expect("whitespace collapses across runs, <br> breaks the line",
             [plain isEqualToString: @"Ticket #482 is blocked on review; run make check.\nSee the guide."]);
      NSAttributedString *s = [note attributedStringValue];
      NSRange rb = [[s string] rangeOfString: @"blocked"], ri = [[s string] rangeOfString: @"review"];
      NSRange rc = [[s string] rangeOfString: @"make check"], rl = [[s string] rangeOfString: @"#482"];
      NSFontManager *fm = [NSFontManager sharedFontManager];
      NSFont *fb = [s attribute: NSFontAttributeName atIndex: rb.location effectiveRange: NULL];
      NSFont *fi = [s attribute: NSFontAttributeName atIndex: ri.location effectiveRange: NULL];
      NSFont *fc = [s attribute: NSFontAttributeName atIndex: rc.location effectiveRange: NULL];
      NSFont *f0 = [s attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
      Expect("<b> is bold", ([fm traitsOfFont: fb] & NSBoldFontMask) != 0);
      Expect("<i> is italic (or slanted when no italic face is installed)",
             ([fm traitsOfFont: fi] & NSItalicFontMask) != 0
             || [[s attribute: NSObliquenessAttributeName atIndex: ri.location effectiveRange: NULL] doubleValue] > 0);
      Expect("<code> is fixed pitch", [fc isFixedPitch] || ![[fc familyName] isEqualToString: [f0 familyName]]);
      Expect("<code> has the --tr-code-fill behind it, and plain text none",
             [s attribute: NSBackgroundColorAttributeName atIndex: rc.location effectiveRange: NULL] != nil
             && [s attribute: NSBackgroundColorAttributeName atIndex: 0 effectiveRange: NULL] == nil);
      {
        /* A pack's <theme-tokens> reach inline code (the pack's fill, not Trellis's). */
        TRRolePack *cp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><theme-tokens>--tr-code-fill: #ff0000; --tr-mono-font-family: monospace;</theme-tokens></components>"
                                                          name: @"code pack" error: &err];
        [TRRolePack registerPack: cp forTheme: [TRRolePack activeThemeName]];
        [note trellisRebuildRichText];
        NSAttributedString *sp = [note attributedStringValue];
        NSColor *red = [[sp attribute: NSBackgroundColorAttributeName atIndex: [[sp string] rangeOfString: @"make check"].location
                                effectiveRange: NULL] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        Expect("a pack's --tr-code-fill is the fill behind <code>",
               red != nil && [red redComponent] > 0.9 && [red greenComponent] < 0.1 && [red blueComponent] < 0.1);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
        [note trellisRebuildRichText];
      }
      Expect("runs take the style's font size", fabs([f0 pointSize] - 15) < 0.01 && fabs([fb pointSize] - 15) < 0.01);
      NSColor *c0 = [s attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
      NSColor *cl = [s attribute: NSForegroundColorAttributeName atIndex: rl.location effectiveRange: NULL];
      Expect("text takes the style's colour, links LinkText", c0 != nil && cl != nil && ![c0 isEqual: cl]);
      Expect("links are underlined and carry their href",
             [[s attribute: NSUnderlineStyleAttributeName atIndex: rl.location effectiveRange: NULL] integerValue] != 0
             && [[s attribute: NSLinkAttributeName atIndex: rl.location effectiveRange: NULL] isEqual: @"482"]);

      /* Hit testing: the middle of the first link's run, and plain text. */
      NSRect lr = [note rectForLinkAtRun: 1];
      NSUInteger hit = [note linkIndexAtPoint: NSMakePoint(NSMidX(lr), NSMidY(lr))];
      printf("     link rect %.0f,%.0f %.0fx%.0f, hit %lu\n", lr.origin.x, lr.origin.y, lr.size.width, lr.size.height,
             (unsigned long)hit);
      Expect("a point on the link finds it", hit != NSNotFound && NSLocationInRange(hit, rl));
      NSRect tr = [note rectForLinkAtRun: 0];
      Expect("plain text is not a link", [note linkIndexAtPoint: NSMakePoint(NSMinX(tr) + 2, NSMidY(tr))] == NSNotFound);
      Expect("following the link sends its action to the target", [note activateLinkAtCharacterIndex: hit]
             && [owner->opened isEqualToString: @"482"] && owner->sender == note);

      /* A missing action is a load error naming it. */
      TRMarkupDocument *bad = [TRMarkupDocument documentWithString:
        @"<column><label>See <a action=\"nope:\">this</a></label></column>" name: @"bad.trellis" error: &err];
      TRBoxView *br = [TRLoader loadDocument: bad owner: owner error: &err];
      Expect("an <a action> the owner lacks is a load error",
             br == nil && [[err localizedDescription] rangeOfString: @"nope:"].location != NSNotFound);
      [win close];

      /* <span>: colour (and weight, style) on part of a text, from the
         stylesheet or style= (R3 in Tests/Reference/html). */
      {
        NSString *ss = @"<column class=\"c\"><text id=\"t\" class=\"t\">devops · busy "
          @"<span class=\"faint\">(Windows patching)</span> <span style=\"font-weight: bold\">now</span>"
          @" <b><span class=\"thin\">plain</span></b></text>"
          @"<label id=\"it\" style=\"font-style: italic\">Slanted</label></column>\n"
          @"<style> .c { width: 200px; padding: 8px; background-color: #ffffff; } "
          @".t { font-size: 12.5px; color: #8a8a84; } .faint { color: #b9b9b3; } "
          @".thin { font-weight: normal; } </style>\n";
        err = nil;
        TRMarkupDocument *sd = [TRMarkupDocument documentWithString: ss name: @"span.trellis" error: &err];
        TRBoxView *sr = sd ? [TRLoader loadDocument: sd owner: nil error: &err] : nil;
        Expect("a <text> with <span>s loads", sr != nil);
        TRRichLabel *t = (TRRichLabel *)[TRLoader viewWithIdentifier: @"t" inView: sr];
        NSAttributedString *a = [t attributedStringValue];
        NSString *plain = [a string];
        NSRange rf = [plain rangeOfString: @"(Windows patching)"];
        NSRange rb = [plain rangeOfString: @"now"];
        NSRange rp = [plain rangeOfString: @"plain"];
        NSColor *(^colorAt)(NSUInteger) = ^NSColor *(NSUInteger i) {
          NSColor *c = [a attribute: NSForegroundColorAttributeName atIndex: i effectiveRange: NULL];
#ifdef GNUSTEP
          return [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
          /* CSS colours are sRGB on Cocoa (TRSRGB); calibrated is generic
             RGB there and would shift #b9b9b3 to about #ababa4. */
          return [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
        };
        BOOL (^near)(NSColor *, int, int, int) = ^BOOL(NSColor *c, int R, int G, int B) {
          return c && fabs([c redComponent] * 255 - R) < 2 && fabs([c greenComponent] * 255 - G) < 2
                   && fabs([c blueComponent] * 255 - B) < 2;
        };
        Expect("the span's text is in its own colour", rf.location != NSNotFound && near(colorAt(rf.location), 0xb9, 0xb9, 0xb3));
        Expect("the rest keeps the text's colour", near(colorAt(0), 0x8a, 0x8a, 0x84)
               && near(colorAt(rb.location), 0x8a, 0x8a, 0x84));
        Expect("the span stays in the text's flow", [plain isEqualToString:
               @"devops · busy (Windows patching) now plain"]);
        NSFontManager *fm = [NSFontManager sharedFontManager];
        NSFont *fb = [a attribute: NSFontAttributeName atIndex: rb.location effectiveRange: NULL];
        NSFont *fp = [a attribute: NSFontAttributeName atIndex: rp.location effectiveRange: NULL];
        Expect("style=\"font-weight: bold\" on a span is bold", ([fm traitsOfFont: fb] & NSBoldFontMask) != 0);
        Expect("font-weight: normal on a span inside <b> is not", ([fm traitsOfFont: fp] & NSBoldFontMask) == 0);
        NSFont *itf = [(NSTextField *)[TRLoader viewWithIdentifier: @"it" inView: sr] font];
        NSFont *itFace = [fm convertFont: [NSFont systemFontOfSize: 0] toHaveTrait: NSItalicFontMask];
        BOOL haveItalic = itFace && ([fm traitsOfFont: itFace] & NSItalicFontMask);
        Expect("font-style: italic on a label uses the italic face (when there is one)",
               !haveItalic || ([fm traitsOfFont: itf] & NSItalicFontMask) != 0);
        printf("     italic face installed: %s\n", haveItalic ? "yes" : "no");
        /* Drawn: some pixels in the span's colour and some in the text's. */
        NSWindow *sw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 216, 60)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
        [sw setReleasedWhenClosed: NO];
        [sw setContentView: sr];
        [sr setFrame: NSMakeRect(0, 0, 216, 60)];
        [sr layoutTrellis];
        [sr display];
        NSBitmapImageRep *rep = [sr bitmapImageRepForCachingDisplayInRect: [sr bounds]];
        [sr cacheDisplayInRect: [sr bounds] toBitmapImageRep: rep];
        int spanPx = 0, basePx = 0;
        for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
          for (NSInteger x = 0; x < [rep pixelsWide]; x++)
            {
              NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
              if (near(c, 0xb9, 0xb9, 0xb3)) spanPx++;
              if (near(c, 0x8a, 0x8a, 0x84)) basePx++;
            }
        printf("     pixels: %d in the span colour, %d in the text colour\n", spanPx, basePx);
        Expect("both colours are drawn", spanPx > 10 && basePx > 10);
        [sw close];
      }
    }
  printf(gFail ? "RICHTEXT FAIL\n" : "RICHTEXT OK\n");
  return gFail ? 1 : 0;
}
