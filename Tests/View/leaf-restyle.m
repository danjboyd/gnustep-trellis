/* Two 0.13.x regressions an app found by comparing pictures with 0.13.3
   (Workforce):
   - A <scroll> drew a background: TRScrollBox turned it off, then the
     pixel clip view swapped in on GNUstep drew one again, so scroll areas
     showed white on grey panels.
   - A label lost its class style: since restyle puts back a control's
     own font, -tr_applyLeafStyle: with a colour alone put back the font
     from before the class's font-size, and a template whose root is a
     label lost its style at its first layout in a box.
   Prints LEAFRESTYLE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRMarkup.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (strong) NSView *host, *sc, *note;
@end
@implementation Owner
@end

static BOOL Bold(NSFont *f)
{
  return ([[NSFontManager sharedFontManager] traitsOfFont: f] & NSBoldFontMask) != 0;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src = @"<column><column id=\"host\"/>"
        "<scroll id=\"sc\" class=\"sc\"><column><label no-outlet=\"yes\">x</label></column></scroll>"
        "<label id=\"note\" class=\"note\">Note</label>"
        "<style>.sc { height: 50px } .note { font-size: 11px; color: #777777 }"
        " .sec { font-size: 11px; font-weight: bold; color: #777777 }</style></column>"
        "<template id=\"sec\"><label class=\"sec\">Types</label></template>";
      NSError *e = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"leaf-restyle" error: &e];
      Owner *o = [Owner new];
      TRBoxView *root = d ? (TRBoxView *)[TRLoader loadDocument: d owner: o error: &e] : nil;
      if (root == nil)
        {
          printf("FAIL load: %s\n", [[e description] UTF8String]);
          printf("LEAFRESTYLE FAIL\n");
          return 1;
        }
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];

      NSScrollView *s = (NSScrollView *)o.sc;
      if (![s isKindOfClass: [NSScrollView class]]) s = [[o.sc subviews] firstObject];
      Expect("a <scroll> draws no background", [s isKindOfClass: [NSScrollView class]] && ![s drawsBackground]);
      Expect("nor does its clip view", ![[s contentView] drawsBackground]);

      NSTextField *note = (NSTextField *)o.note;
      Expect("the class's font-size applies (11)", fabs([[note font] pointSize] - 11) < 0.01);
      [note tr_applyLeafStyle: @"color: #ff0000"];
      Expect("a leaf colour keeps the class's font-size", fabs([[note font] pointSize] - 11) < 0.01);
      NSColor *red = [[note textColor] colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
      Expect("and sets the colour", red != nil && [red redComponent] > 0.9 && [red greenComponent] < 0.1);
      [root layoutTrellis];
      Expect("a layout after it keeps the font-size", fabs([[note font] pointSize] - 11) < 0.01);

      NSTextField *t = (NSTextField *)[TRLoader instantiateTemplate: @"sec" ofDocument: d owner: nil error: &e];
      Expect("a template's root label is styled when made",
             t != nil && fabs([[t font] pointSize] - 11) < 0.01 && Bold([t font]));
      [o.host addSubview: t];
      [root layoutTrellis];
      Expect("and keeps its size after its first layout in a box", fabs([[t font] pointSize] - 11) < 0.01);
      Expect("and its weight", Bold([t font]));
      Expect("and its colour", ![[t textColor] isEqual: [NSColor controlTextColor]]);

      printf("LEAFRESTYLE %s\n", gFail ? "FAIL" : "OK");
      fflush(stdout);
    }
  return gFail ? 1 : 0;
}
