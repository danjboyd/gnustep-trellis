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

static CGFloat Points(NSView *v)
{
  if ([v isKindOfClass: [NSScrollView class]]) v = [(NSScrollView *)v documentView];
  if ([v isKindOfClass: [NSTextView class]] && [[(NSTextView *)v textStorage] length])
    return [[[(NSTextView *)v textStorage] attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL] pointSize];
  return [[(NSTextField *)v font] pointSize];
}
static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 0.05; }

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

      /* font-size in % and em is of the size the text has without it,
         however often the style is applied (aimanager-chat: 115% drew at
         115 points). */
      NSString *sizes = @"<column><label id=\"l0\" no-outlet=\"yes\">x</label><label id=\"l1\" no-outlet=\"yes\" style=\"font-size: 115%\">x</label>"
        "<label id=\"l2\" no-outlet=\"yes\" style=\"font-size: 1.5em\">x</label><label id=\"l3\" no-outlet=\"yes\" style=\"font-size: 2rem\">x</label>"
        "<label id=\"l4\" no-outlet=\"yes\" style=\"font-size: 15px\">x</label><label id=\"l5\" no-outlet=\"yes\" style=\"font-size: 15\">x</label>"
        "<text id=\"r0\" no-outlet=\"yes\">x</text><text id=\"r1\" no-outlet=\"yes\" style=\"font-size: 150%\">x</text>"
        "<textarea id=\"t0\" no-outlet=\"yes\"/><textarea id=\"t1\" no-outlet=\"yes\" style=\"font-size: 150%\"/></column>";
      TRMarkupDocument *sd = [TRMarkupDocument documentWithString: sizes name: @"sizes" error: &e];
      TRBoxView *sr = sd ? [TRLoader loadDocument: sd owner: nil error: &e] : nil;
      if (sr == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); gFail++; }
      [sr setFrame: NSMakeRect(0, 0, 300, 600)];
      for (int pass = 0; pass < 3; pass++)
        {
          if (pass)
            for (NSString *i in @[ @"l1", @"l2", @"r1", @"t1" ])
              {
                NSView *v = [TRLoader viewWithIdentifier: i inView: sr];
                NSView *held = [v superview];
                while (held != nil && ![held isKindOfClass: [TRBoxView class]]) { v = held; held = [v superview]; }
                NSString *size = [i isEqual: @"l1"] ? @"115%" : [i isEqual: @"l2"] ? @"1.5em" : @"150%";
                [(TRBoxView *)held setStyleDeclarations: [NSString stringWithFormat: @"font-size: %@; min-width: %dpx", size, pass] forSubview: v error: NULL];
              }
          [sr layoutTrellis];
          CGFloat (^P)(NSString *) = ^CGFloat (NSString *i) { return Points([TRLoader viewWithIdentifier: i inView: sr]); };
          CGFloat own = P(@"l0"), rich = P(@"r0"), area = P(@"t0"), sys = [NSFont systemFontSize];
          printf("     pass %d: own %g, 115%% %g, 1.5em %g, 2rem %g, 15px %g, 15 %g; text %g, 150%% %g; textarea %g, 150%% %g\n", pass, own,
                 P(@"l1"), P(@"l2"), P(@"l3"), P(@"l4"), P(@"l5"), rich, P(@"r1"), area, P(@"t1"));
          Expect("font-size: 115% and 1.5em on a label", own > 5 && Near(P(@"l1"), own * 1.15) && Near(P(@"l2"), own * 1.5));
          Expect("...rem is of the system font, px and a plain number are points",
                 Near(P(@"l3"), sys * 2) && Near(P(@"l4"), 15) && Near(P(@"l5"), 15));
          Expect("...the same in <text> and <textarea>", rich > 5 && area > 5 && Near(P(@"r1"), rich * 1.5) && Near(P(@"t1"), area * 1.5));
        }
      /* A template's root, whose style is there before it's in a box. */
      TRMarkupDocument *td = [TRMarkupDocument documentWithString: @"<column id=\"host\" no-outlet=\"yes\"><style>.big { font-size: 200% }</style></column>"
        "<template id=\"big\"><label class=\"big\">x</label></template>" name: @"big" error: &e];
      TRBoxView *th = [TRLoader loadDocument: td owner: nil error: &e];
      NSView *big = [TRLoader instantiateTemplate: @"big" ofDocument: td owner: nil error: &e];
      CGFloat own = Points([TRLoader viewWithIdentifier: @"l0" inView: sr]), made = Points(big);
      [th addSubview: big];
      [th setFrame: NSMakeRect(0, 0, 200, 100)];
      [th layoutTrellis];
      [th setTrellisClass: @"other" enabled: YES forSubview: big];
      [th layoutTrellis];
      printf("     a template's root at 200%%: %g made, %g later\n", made, Points(big));
      Expect("...and on a template's root, also after a restyle", Near(made, own * 2) && Near(Points(big), own * 2));

      printf("LEAFRESTYLE %s\n", gFail ? "FAIL" : "OK");
      fflush(stdout);
    }
  return gFail ? 1 : 0;
}
