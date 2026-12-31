/* What a layout does for the views it places, only where there is
   something to do (headless): it used to look for shadows in every box
   and for an alignment in every label, 300 chat entries paying 6 ms a
   resize step for it. Still right:
   - a shadow that spills past the box around it is drawn: loaded, after
     an unrelated layout, after resizes that make it spill and stop, in a
     <scroll>, after the document is replaced, under a container query,
     and when a style gains or loses it later;
   - a label's text-align: start and end, set later too, and a right-to-
     left label's own alignment, also when the direction comes later.
   Prints PLACEDNOTES OK. */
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

static TRMarkupDocument *Doc(void)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column id=\"page\"><label id=\"note\">Note</label>"
    @"<column id=\"tight\"><column id=\"card\"/></column>"
    @"<scroll id=\"log\"><column id=\"inner\"><column id=\"tight2\"><column id=\"card2\"/></column></column></scroll>"
    @"<column id=\"tight3\"><column id=\"card3\"/></column>"
    @"<column id=\"tight4\"><column id=\"card4\"/></column></column>"
    @"<style>#page { background-color: #ffffff; padding: 10px; gap: 20px; container-type: inline-size; }"
    @" #tight { flex: 1 1 40px; min-height: 40px; } #card { height: 40px; } #card2, #card3, #card4 { height: 20px; }"
    @" #card, #card2, #card3 { background-color: #ffffff; box-shadow: 0 6px 0 0 #ff0000; }"
    @" #log { height: 50px; flex: none; } #inner { padding-bottom: 20px; } #tight3 { flex: 1 1 20px; min-height: 20px; } #tight4 { flex: none; }"
    @" @container (min-width: 350px) { #card4 { box-shadow: 0 6px 0 0 #ff0000; } }</style>"
                                                      name: @"notes.trellis" error: &err];
  if (d == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
  return d;
}

#define V(box, i) [TRLoader viewWithIdentifier: @i inView: box]

/* Red just below the box, near its left and right ends? */
static BOOL Shadow(TRBoxView *root, NSView *k)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  NSRect f = [root convertRect: [k bounds] fromView: k];
  CGFloat s = [rep pixelsWide] / NSWidth([root bounds]);
  CGFloat y = [root isFlipped] ? NSMaxY(f) + 3 : NSHeight([root bounds]) - NSMinY(f) + 3;
  int red = 0;
  for (int i = 0; i < 2; i++)
    {
      CGFloat x = i ? NSMaxX(f) - 4 : NSMinX(f) + 4;
      NSColor *c = [[rep colorAtX: (NSInteger)(x * s) y: (NSInteger)(y * s)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      if ([c redComponent] > 0.9 && [c greenComponent] < 0.2) red++;
    }
  return red == 2;
}

/* The three that always have one. */
static BOOL Shadows(TRBoxView *root)
{
  BOOL a = Shadow(root, V(root, "card")), b = Shadow(root, V(root, "card2")), c = Shadow(root, V(root, "card3"));
  if (!a || !b || !c) printf("     shadows: %d, in the scroll %d, after it %d\n", a, b, c);
  return a && b && c;
}

static void Size(TRBoxView *root, CGFloat w, CGFloat h)
{
  [root setFrame: NSMakeRect(0, 0, w, h)];
  [root layoutTrellis];
}

static void Boxes(void)
{
  TRMarkupDocument *d = Doc();
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: NULL] : nil;
  Expect("the document loads", root != nil);
  if (root == nil) return;
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 420) styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  NSView *host = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 420, 420)];
  [w setContentView: host];
  [host addSubview: root];
  const CGFloat kShort = 245, kTall = 400;
  Size(root, 300, kShort);
  NSView *tight = V(root, "tight"), *card = V(root, "card");
  Expect("the card fills the box around it, so its shadow spills", NSHeight([tight frame]) - NSHeight([card frame]) < 1);
  Expect("shadows that spill are drawn: in a page, in a <scroll> and after it", Shadows(root));
  [(NSTextField *)V(root, "note") setStringValue: @"Another note"];
  [root layoutTrellis];
  Expect("...after a layout that changes something else", Shadows(root));
  Size(root, 340, kShort);
  Expect("...after a resize in width, to the new edge", Shadows(root));
  Size(root, 340, kTall);
  Expect("given room it doesn't spill, and is drawn", NSHeight([tight frame]) > NSHeight([card frame]) + 10
         && NSHeight([V(root, "tight3") frame]) > 30 && Shadows(root));
  /* Set while there's room, so that only the next layout can tell it spills. */
  [(TRBoxView *)tight setStyleDeclarations: @"box-shadow: 0 6px 0 0 #ff0000" forSubview: card];
  [(TRBoxView *)V(root, "tight3") setStyleDeclarations: @"box-shadow: 0 6px 0 0 #ff0000" forSubview: V(root, "card3")];
  Size(root, 340, kShort);
  Expect("short again it spills, and is drawn", NSHeight([tight frame]) - NSHeight([card frame]) < 1 && Shadows(root));

  Expect("a container query's shadow: none in a narrow page", !Shadow(root, V(root, "card4")));
  Size(root, 400, kShort);
  Expect("...drawn in a wide one", Shadow(root, V(root, "card4")));
  Size(root, 340, kShort);
  Expect("...and gone in a narrow one again", !Shadow(root, V(root, "card4")));

  /* The style was read, and drawn, without a shadow. */
  TRBoxView *tight4 = (TRBoxView *)V(root, "tight4");
  [tight4 setStyleDeclarations: @"box-shadow: 0 6px 0 0 #ff0000" forSubview: V(root, "card4")];
  Size(root, 341, kShort);
  Expect("a style that gains a shadow later has it drawn", Shadow(root, V(root, "card4")));
  [tight4 setStyleDeclarations: @"box-shadow: none" forSubview: V(root, "card4")];
  Size(root, 342, kShort);
  Expect("...and one that loses it doesn't", !Shadow(root, V(root, "card4")) && Shadows(root));

  TRBoxView *next = [TRLoader replaceBox: root withDocument: Doc() owner: nil options: nil error: NULL];
  [next layoutTrellis];
  Expect("after the document is replaced, they're drawn", next != nil && Shadows(next));
  [w close];
}

static void Labels(void)
{
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
    @"<column><column id=\"ltr\"><label id=\"plain\">Plain</label><label id=\"end\" style=\"text-align: end\">End</label></column>"
    @"<column id=\"rtl\" dir=\"rtl\"><label id=\"rplain\">Plain</label><label id=\"rstart\" style=\"text-align: start\">Start</label>"
    @"<label id=\"rend\" style=\"text-align: end\">End</label></column></column>" name: @"labels.trellis" error: NULL]
                                   owner: nil error: NULL];
  Expect("the labels load", root != nil);
  if (root == nil) return;
  Size(root, 300, 200);
#define A(i) [(NSTextField *)V(root, i) alignment]
  Expect("left to right: a plain label isn't right aligned, text-align: end is",
         A("plain") != NSTextAlignmentRight && A("end") == NSTextAlignmentRight);
  Expect("right to left: a plain label and start are right aligned, end is left",
         A("rplain") == NSTextAlignmentRight && A("rstart") == NSTextAlignmentRight && A("rend") == NSTextAlignmentLeft);
  TRBoxView *ltr = (TRBoxView *)V(root, "ltr");
  [ltr setStyleDeclarations: @"text-align: end" forSubview: V(root, "plain")];
  Size(root, 310, 200);
  Expect("a label that gains text-align: end later is right aligned", A("plain") == NSTextAlignmentRight);
  [ltr setStyleDeclarations: @"text-align: start" forSubview: V(root, "plain")];
  Size(root, 320, 200);
  Expect("...and text-align: start puts it back", A("plain") == NSTextAlignmentLeft);

  root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
    @"<column><column id=\"ltr\"><label id=\"plain\">Plain</label><label id=\"end\" style=\"text-align: end\">End</label></column></column>"
                                                                 name: @"turn.trellis" error: NULL] owner: nil error: NULL];
  Size(root, 300, 200);
  [root setStyleDeclarations: @"direction: rtl" forSubview: V(root, "ltr")];
  Size(root, 310, 200);
  Expect("a direction that comes later turns both", A("plain") == NSTextAlignmentRight && A("end") == NSTextAlignmentLeft);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Boxes();
      Labels();
      printf("%s\n", gFail ? "PLACEDNOTES FAIL" : "PLACEDNOTES OK");
    }
  return gFail ? 1 : 0;
}
