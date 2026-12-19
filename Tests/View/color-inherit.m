/* CSS color inherits to labels and icons (mail-client: a <tag>'s color
   didn't reach its text, so Mail set the label's colour from code):
   - a <tag>'s color reaches its label; the pack's own label colour
     (.tr-tag-accent) still wins over the default;
   - from any enclosing box, the nearest one with a color;
   - a label's own color wins;
   - an editable field keeps its own colour (as do buttons: not
     checked here, they're not text fields or icons);
   - a box's color set later reaches its labels, a change follows, and
     when the box's color goes they get their own colour back;
   - a :hover color on a box reaches its label while hovered.
   Prints COLORINHERIT OK. */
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

static BOOL Is(NSColor *c, CGFloat r, CGFloat g, CGFloat b)
{
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return rgb != nil && fabs([rgb redComponent] - r) < 0.01 && fabs([rgb greenComponent] - g) < 0.01
         && fabs([rgb blueComponent] - b) < 0.01;
}

static NSColor *TextColor(TRBoxView *root, NSString *ident)
{
  NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
  return [v isKindOfClass: [NSTextField class]] ? [(NSTextField *)v textColor] : nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *src =
        @"<column id=\"root\">"
        @"  <tag id=\"due\" text=\"Due\"/>"
        @"  <tag id=\"acc\" kind=\"accent\" text=\"New\"/>"
        @"  <column id=\"outer\" style=\"color: #00ff00\">"
        @"    <box id=\"inner\"><label id=\"deep\">Deep</label></box>"
        @"    <label id=\"own\" style=\"color: #0000ff\">Own</label>"
        @"    <field id=\"field\" placeholder=\"Field\"/>"
        @"  </column>"
        @"  <box id=\"later\"><label id=\"lateLabel\">Later</label></box>"
        @"  <box id=\"hov\" class=\"hv\"><label id=\"hovLabel\">Hover</label></box>"
        @"</column>"
        @"<style>#due { color: #ff0000 } .hv:hover { color: #ff8000 }</style>";
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"c.trellis" error: &err]
                                         owner: nil error: &err];
      if (root == nil) { printf("FAIL load: %s\n", [[err description] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 400) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 400, 400)];
      [root layoutTrellis];
      [w orderFront: nil];

      TRBoxView *due = (TRBoxView *)[TRLoader viewWithIdentifier: @"due" inView: root];
      NSTextField *dueLabel = nil;
      for (NSView *s in [due subviews]) if ([s isKindOfClass: [NSTextField class]]) dueLabel = (NSTextField *)s;
      Expect("a <tag>'s color reaches its label", Is([dueLabel textColor], 1, 0, 0));
      TRBoxView *acc = (TRBoxView *)[TRLoader viewWithIdentifier: @"acc" inView: root];
      NSTextField *accLabel = nil;
      for (NSView *s in [acc subviews]) if ([s isKindOfClass: [NSTextField class]]) accLabel = (NSTextField *)s;
      Expect("an accent tag's label keeps the pack's colour", accLabel != nil && !Is([accLabel textColor], 1, 0, 0));

      Expect("a label two boxes down takes the nearest color", Is(TextColor(root, @"deep"), 0, 1, 0));
      Expect("a label's own color wins", Is(TextColor(root, @"own"), 0, 0, 1));
      Expect("an editable field keeps its own colour", !Is(TextColor(root, @"field"), 0, 1, 0));

      TRBoxView *later = (TRBoxView *)[TRLoader viewWithIdentifier: @"later" inView: root];
      NSColor *before = TextColor(root, @"lateLabel");
      [later setStyleDeclarations: @"color: #ff00ff"];
      Expect("a color set later reaches the box's label", Is(TextColor(root, @"lateLabel"), 1, 0, 1));
      [later setStyleDeclarations: @"color: #00ffff"];
      Expect("and a change follows", Is(TextColor(root, @"lateLabel"), 0, 1, 1));
      [later setStyle: [TRStyle new]];
      Expect("when the color goes, the label's own colour comes back", [TextColor(root, @"lateLabel") isEqual: before]);

      TRBoxView *hov = (TRBoxView *)[TRLoader viewWithIdentifier: @"hov" inView: root];
      NSColor *rest = TextColor(root, @"hovLabel");
      NSEvent *enter = [NSEvent enterExitEventWithType: NSEventTypeMouseEntered location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];
      NSEvent *leave = [NSEvent enterExitEventWithType: NSEventTypeMouseExited location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                          windowNumber: [w windowNumber] context: nil eventNumber: 0 trackingNumber: 0 userData: NULL];
      [hov mouseEntered: enter];
      [root layoutTrellis];
      Expect("a :hover color reaches the label while hovered", Is(TextColor(root, @"hovLabel"), 1, 0.5, 0));
      [hov mouseExited: leave];
      [root layoutTrellis];
      Expect("and goes after", [TextColor(root, @"hovLabel") isEqual: rest]);

      printf(gFail ? "COLORINHERIT FAIL\n" : "COLORINHERIT OK\n");
    }
  return gFail ? 1 : 0;
}
