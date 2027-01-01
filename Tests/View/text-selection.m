/* text-selection="yes": a drag, clicks and Select All through the labels of
   a box, what Copy gets, links and buttons in it, and how it's drawn.
   Prints TEXTSELECTION OK. */
#import <AppKit/AppKit.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRMarkup.h"
#import "TRScrolling.h"
#import "TRTextSelection.h"

static int failed;
static NSWindow *gWin;
static TRBoxView *gRoot;

static void Expect(const char *what, BOOL ok) { printf("%s %s\n", ok ? "ok  " : "FAIL", what); if (!ok) failed = 1; }
static void Is(const char *what, NSString *got, NSString *want)
{
  BOOL ok = [got isEqualToString: want];
  Expect(what, ok);
  if (!ok) printf("     got \"%s\", not \"%s\"\n", [[got description] UTF8String], [want UTF8String]);
}

@interface Owner : NSObject
@property (nonatomic) int opened, pressed, dragged;
@property (nonatomic, copy) NSString *copied;
@end
@implementation Owner
- (void)open:(id)sender { (void)sender; self.opened++; }
- (void)press:(id)sender { (void)sender; self.pressed++; }
- (void)dragged:(id)drag { (void)drag; self.dragged++; }
- (void)copied:(NSView *)sender { self.copied = sender.tr_textSelection.string; }
@end
static Owner *gOwner;

static id Id(NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: gRoot]; }
static TRTextSelection *Sel(void) { return [Id(@"box") tr_textSelection]; }

static BOOL Show(NSString *markup)
{
  NSError *err = nil;
  gOwner = [Owner new];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"select.trellis" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: nil error: &err] : nil;
  if (gRoot == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); return NO; }
  [gWin setContentView: gRoot];
  [gRoot layoutTrellis];
  [gWin display];
  return YES;
}

static void Turn(void)
{
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e == nil) break;
      [NSApp sendEvent: e];
    }
  [gRoot layoutTrellis];
}

/* A point of a view, from its top left. */
static NSPoint At(NSView *v, CGFloat x, CGFloat y)
{
  return [v convertPoint: NSMakePoint(x, [v isFlipped] ? y : NSHeight([v bounds]) - y) toView: nil];
}
/* Where a label's words end that begin it: between two letters. */
static NSPoint After(NSString *ident, NSString *words)
{
  NSTextField *l = Id(ident);
  NSTextStorage *s = [[NSTextStorage alloc] initWithAttributedString: [l attributedStringValue]];
  NSLayoutManager *lm = [NSLayoutManager new];
  NSTextContainer *c = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(1e6, 1e6)];
  [c setLineFragmentPadding: 0];
  [lm addTextContainer: c];
  [s addLayoutManager: lm];
  [lm setUsesScreenFonts: [gWin userSpaceScaleFactor] == 1];
  NSRange g = [lm glyphRangeForCharacterRange: NSMakeRange(0, MAX(1, [words length])) actualCharacterRange: NULL];
  CGFloat x = [words length] ? NSMaxX([lm boundingRectForGlyphRange: g inTextContainer: c]) : 0;
  [s length];   /* kept until here */
  return At(l, x + 1, NSHeight([l bounds]) / 2);
}

static double gTime = 100;
static void Mouse(NSEventType type, NSPoint p, int clicks, NSUInteger flags)
{
  [NSApp postEvent: [NSEvent mouseEventWithType: type location: p modifierFlags: flags timestamp: gTime += 0.01
                                   windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: clicks pressure: 1] atStart: NO];
}
static void Drag(NSPoint a, NSPoint b)
{
  gTime += 5;
  Mouse(NSLeftMouseDown, a, 1, 0);
  Mouse(NSLeftMouseDragged, NSMakePoint((a.x + b.x) / 2, (a.y + b.y) / 2), 1, 0);
  Mouse(NSLeftMouseDragged, b, 1, 0);
  Mouse(NSLeftMouseUp, b, 1, 0);
  Turn();
}
static void Click(NSPoint p, int clicks, NSUInteger flags)
{
  gTime += 5;
  for (int i = 1; i <= clicks; i++)
    {
      Mouse(NSLeftMouseDown, p, i, flags);
      Mouse(NSLeftMouseUp, p, i, flags);
      Turn();
    }
}

static NSString *Page(NSString *inside)
{
  return [[NSString stringWithFormat: @"<column id=\"root\" style=\"padding: 10px; gap: 6px; align-items: flex-start\">%@</column>", inside]
    stringByReplacingOccurrencesOfString: @" id=" withString: @" no-outlet=\"yes\" id="];
}

static void Selecting(void)
{
  printf("     a box of labels\n");
  if (!Show(Page(@"<column id=\"box\" text-selection=\"yes\" style=\"gap: 6px; align-items: flex-start\">"
                 @"<label id=\"who\" text-selection=\"no\">Ann, 10:42</label>"
                 @"<label id=\"a\">First line here</label>"
                 @"<row style=\"gap: 20px\"><label id=\"b\">Left words</label><label id=\"c\">right words</label></row>"
                 @"<button id=\"go\" action=\"press:\">Press</button>"
                 @"<label hidden=\"yes\">Not seen</label>"
                 @"<text id=\"d\">Last of <b>them</b> all</text></column>"
                 @"<column id=\"other\" text-selection=\"yes\"><label id=\"o\">Another box</label></column>"
                 @"<field id=\"f\" value=\"typed\" style=\"width: 120px\"/>"))) { Expect("loads", NO); return; }

  Expect("nothing is selected at first", [Sel().string length] == 0 && Sel() != nil && [Id(@"root") tr_textSelection] == nil);
  Drag(After(@"a", @"First "), After(@"c", @"right"));
  Is("a drag: from a letter to a letter, a space between labels in a row", Sel().string, @"line here\nLeft words right");
  Drag(After(@"c", @"right"), After(@"a", @"First "));
  Is("...and the same backwards", Sel().string, @"line here\nLeft words right");
  Drag(At(Id(@"who"), 2, 4), At(Id(@"d"), 300, 400));
  Is("from above to below: all but names, buttons and what's hidden", Sel().string, @"First line here\nLeft words right words\nLast of them all");
  Expect("the box has the keyboard, and is no Tab stop",
         [gWin firstResponder] == Id(@"box") && ![Id(@"box") canBecomeKeyView]);

  Drag(After(@"o", @""), After(@"o", @"Another"));
  Expect("another box's selection ends this one's", [Sel().string length] == 0 && [[Id(@"other") tr_textSelection].string isEqualToString: @"Another"]);

  Click(After(@"a", @"First li"), 2, 0);
  Is("a double click: the word", Sel().string, @"line");
  Click(After(@"a", @"First li"), 3, 0);
  Is("a triple click: the label", Sel().string, @"First line here");
  Click(After(@"a", @"First "), 1, 0);
  Is("a click: nothing", Sel().string, @"");
  Drag(After(@"a", @"First "), After(@"a", @"First line"));
  Click(After(@"b", @"Left"), 1, NSShiftKeyMask);
  Is("Shift and a click: to there", Sel().string, @"line here\nLeft");

  /* The menu's commands go to what has the keyboard. */
  [[NSPasteboard generalPasteboard] declareTypes: @[ NSStringPboardType ] owner: nil];
  Expect("Copy goes to the box", [NSApp sendAction: @selector(copy:) to: nil from: nil]);
  Is("...as plain text", [[NSPasteboard generalPasteboard] stringForType: NSStringPboardType], @"line here\nLeft");
  [NSApp sendAction: @selector(selectAll:) to: nil from: nil];
  Is("Select All", Sel().string, @"First line here\nLeft words right words\nLast of them all");
  [gWin makeFirstResponder: Id(@"f")];
  Expect("a field takes the keyboard: the words stay selected, and Copy isn't the box's",
         [Sel().string length] > 20 && ![Id(@"box") respondsToSelector: @selector(copy:)] && ![Id(@"box") respondsToSelector: @selector(selectAll:)]);

  Drag(At(Id(@"go"), 10, 8), At(Id(@"d"), 20, 8));
  Expect("a press on a button is the button's", [Sel().string length] > 20 && gOwner.pressed == 0);
  Click(At(Id(@"go"), 10, 8), 1, 0);
  Expect("...and a click presses it", gOwner.pressed == 1);

  Drag(After(@"a", @"First "), After(@"c", @"right"));
  [(NSTextField *)Id(@"c") setStringValue: @"rig"];
  Is("a label that gets shorter: to its end", Sel().string, @"line here\nLeft words rig");
  [(NSView *)Id(@"c") removeFromSuperview];
  Is("the label of an end goes: nothing is selected", Sel().string, @"");
}

static void Links(void)
{
  printf("     links\n");
  if (!Show(Page(@"<column id=\"box\" text-selection=\"yes\" copy-action=\"copied:\" style=\"gap: 6px; align-items: flex-start\">"
                 @"<label id=\"a\"><a action=\"open:\">Open the page</a> and read</label><label id=\"b\">Below it</label></column>"
                 @"<label id=\"out\"><a action=\"open:\">Outside</a> of it</label>"))) { Expect("loads", NO); return; }
  NSPoint on = After(@"a", @"Open"), near = NSMakePoint(on.x + 3, on.y);
  gTime += 5;
  Mouse(NSLeftMouseDown, on, 1, 0);
  Mouse(NSLeftMouseDragged, near, 1, 0);
  Mouse(NSLeftMouseUp, near, 1, 0);
  Turn();
  Expect("let go within 4 points: the link is followed", gOwner.opened == 1 && [Sel().string length] == 0);
  Drag(on, After(@"b", @"Below"));
  Expect("farther: it isn't", gOwner.opened == 1);
  Is("...and the words are selected from there", Sel().string, @" the page and read\nBelow");
  [NSApp sendAction: @selector(copy:) to: nil from: nil];
  Is("copy-action= is sent, with the box", gOwner.copied, @" the page and read\nBelow");

  /* Outside such a box a link opens as the button goes down, as before. */
  gTime += 5;
  [NSApp sendEvent: [NSEvent mouseEventWithType: NSLeftMouseDown location: After(@"out", @"Out") modifierFlags: 0 timestamp: gTime
                                   windowNumber: [gWin windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
  Expect("a link outside the box opens on the press", gOwner.opened == 2);
  Mouse(NSLeftMouseUp, After(@"out", @"Out"), 1, 0);
  Turn();
}

static void Inside(void)
{
  printf("     what else can be in it\n");
  if (!Show(Page(@"<column id=\"box\" text-selection=\"yes\" style=\"gap: 6px; align-items: flex-start\">"
                 @"<label id=\"cut\" style=\"flex: none; width: 90px\">A label that is cut short with dots</label>"
                 @"<row id=\"row\" action=\"press:\" a11y-label=\"Row\"><text id=\"in\">In a row with <b>an</b> action</text></row>"
                 @"<row drag-action=\"dragged:\" arg=\"x\"><text id=\"drag\">In a row to <b>drag</b></text></row>"
                 @"<label id=\"z\">The end</label></column>"))) { Expect("loads", NO); return; }
  NSTextField *cut = Id(@"cut");
  Expect("the label is cut", [[[(id)[cut cell] performSelector: @selector(trellisDrawnString)] description] hasSuffix: @"\u2026"]);
  Drag(At(cut, 1, 4), At(cut, 88, 4));
  Is("a label cut short: its dots stand for the rest", Sel().string, @"A label that is cut short with dots");
  [Sel() clear];
  Drag(At(Id(@"in"), 2, 6), At(Id(@"z"), 30, 6));
  Expect("a row with an action keeps its presses", [Sel().string length] == 0);
  Click(At(Id(@"in"), 2, 6), 1, 0);
  Expect("...and its click", gOwner.pressed == 1);
  Drag(At(Id(@"drag"), 2, 6), At(Id(@"z"), 30, 6));
  Expect("a row to drag keeps its drag", [Sel().string length] == 0 && gOwner.dragged > 1);
  Drag(At(cut, 1, 4), At(Id(@"z"), 60, 6));
  Is("their text is selected from outside", Sel().string,
     @"A label that is cut short with dots\nIn a row with an action\nIn a row to drag\nThe end");
}

static NSBitmapImageRep *Picture(NSView *v)
{
  NSBitmapImageRep *r = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: r];
  return r;
}
/* How many pixels between x and x1 (points) are about a colour. */
static int Count(NSBitmapImageRep *r, double k, CGFloat x0, CGFloat x1, int red, int green, int blue)
{
  int n = 0;
  for (NSInteger y = 0; y < [r pixelsHigh]; y++)
    for (NSInteger x = ceil(x0 * k); x < floor(x1 * k) && x < [r pixelsWide]; x++)
      {
        NSColor *c = [[r colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
        if (fabs([c redComponent] - red) < 0.2 && fabs([c greenComponent] - green) < 0.2 && fabs([c blueComponent] - blue) < 0.2) n++;
      }
  return n;
}

static void Drawn(void)
{
  printf("     how it's drawn\n");
  /* Words in blue on white; selected, yellow on red. */
  if (!Show([NSString stringWithFormat: @"<style>.chat { --tr-selected-text: #ffff00; --tr-selected-text-background: #ff0000; }</style>%@",
             Page(@"<column id=\"box\" class=\"chat\" text-selection=\"yes\" style=\"gap: 6px; align-items: flex-start; background-color: #ffffff\">"
                  @"<label id=\"a\" style=\"color: #0000ff; background-color: #ffffff\">HHHHHHHH HHHHHHHH</label>"
                  @"<label id=\"b\" style=\"color: #0000ff; background-color: #ffffff\">HHHHHHHH <b>HHHH</b>HHHH</label>"
                  @"<label id=\"c\" style=\"background-color: #ffffff\">HHHHHHHH HHHHHHHHH</label>"
                  @"<text id=\"w\" style=\"width: 90px; color: #0000ff; background-color: #ffffff\">HHHHH HHHHH HHHHH HHHHH</text></column>")]))
    { Expect("loads", NO); return; }
  for (NSString *ident in @[ @"a", @"b", @"c" ])
    {
      NSTextField *l = Id(ident);
      if ([ident isEqualToString: @"c"])   /* an app's attributed text in a plain label */
        {
          [l setAttributedStringValue: [(NSTextField *)Id(@"b") attributedStringValue]];
          [gWin display];
        }
      NSBitmapImageRep *before = Picture(l);
      double k = [before pixelsWide] / NSWidth([l bounds]);
      CGFloat half = [l convertPoint: After(ident, @"HHHHHHHH ") fromView: nil].x - 1, all = NSWidth([l bounds]);
      int blue = Count(before, k, 0, half, 0, 0, 1);
      Drag(After(ident, @"HHHHHHHH "), At(l, all + 30, NSHeight([l bounds]) / 2));
      [gWin display];
      NSBitmapImageRep *r = Picture(l);
      printf("     %s, unselected half: %d blue, %d red; selected half: %d blue, %d red, %d yellow\n", [ident UTF8String],
             Count(r, k, 0, half - 1, 0, 0, 1), Count(r, k, 0, half - 1, 1, 0, 0), Count(r, k, half + 1, all, 0, 0, 1),
             Count(r, k, half + 1, all, 1, 0, 0), Count(r, k, half + 1, all, 1, 1, 0));
      Expect("the unselected half is as it was", blue > 50 && abs(Count(r, k, 0, half, 0, 0, 1) - blue) <= blue / 20 && Count(r, k, 0, half - 1, 1, 0, 0) == 0);
      Expect("the selected half has the tokens' colours, and nothing of its own",
             Count(r, k, half + 1, all, 0, 0, 1) == 0 && Count(r, k, half + 1, all, 1, 0, 0) > 100 && Count(r, k, half + 1, all, 1, 1, 0) > 50);
      [Sel() clear];
      [gWin display];
      NSBitmapImageRep *again = Picture(l);
      Expect("cleared: as before", Count(again, k, 0, all, 1, 0, 0) == 0 && Count(again, k, 0, all, 0, 0, 1) == Count(before, k, 0, all, 0, 0, 1));
    }
  NSTextField *w = Id(@"w");
  Drag(At(w, 1, 2), At(w, 1, NSHeight([w bounds]) - 3));
  NSBitmapImageRep *r = Picture(w);
  double k = [r pixelsWide] / NSWidth([w bounds]);
  printf("     wrapped: \"%s\", %d red\n", [Sel().string UTF8String], Count(r, k, 0, 90, 1, 0, 0));
  Expect("wrapped words: line by line", [Sel().string hasPrefix: @"HHHHH "] && [Sel().string length] < 23 && Count(r, k, 0, 90, 1, 0, 0) > 200);
}

static void Scrolled(void)
{
  printf("     past the edge\n");
  NSMutableString *rows = [NSMutableString string];
  for (int i = 0; i < 40; i++) [rows appendFormat: @"<label id=\"r%d\">Row %d</label>", i, i];
  if (!Show(Page([NSString stringWithFormat: @"<scroll id=\"s\" style=\"flex: none; height: 120px; width: 300px\"><column id=\"box\" text-selection=\"yes\">%@</column></scroll>", rows])))
    { Expect("loads", NO); return; }
  NSPoint from = At(Id(@"r0"), 1, 4), low = At(Id(@"s"), 200, 118);
  gTime += 5;
  Mouse(NSLeftMouseDown, from, 1, 0);
  Mouse(NSLeftMouseDragged, low, 1, 0);
  /* The pointer is still for a moment, then lets go. */
  [NSTimer scheduledTimerWithTimeInterval: 0 target: gOwner selector: @selector(description) userInfo: nil repeats: NO];
  NSTimer *up = [NSTimer timerWithTimeInterval: 0.5 target: [NSBlockOperation blockOperationWithBlock: ^{ Mouse(NSLeftMouseUp, low, 1, 0); }]
                                      selector: @selector(start) userInfo: nil repeats: NO];
  [[NSRunLoop currentRunLoop] addTimer: up forMode: NSEventTrackingRunLoopMode];
  Turn();
  NSUInteger rowsIn = [[Sel().string componentsSeparatedByString: @"\n"] count];
  printf("     %lu rows, scrolled to %g\n", (unsigned long)rowsIn, [(NSScrollView *)Id(@"s") trellisScrollOffset].y);
  Expect("held at the edge, it scrolls and selects on", [(NSScrollView *)Id(@"s") trellisScrollOffset].y > 50 && rowsIn > 10);
}

static void Refused(void)
{
  printf("     what's refused\n");
  struct { NSString *src, *says; } bad[] = {
    { @"<label text-selection=\"yes\">A</label>", @"put it on the <column>, <row> or <box>" },
    { @"<column text-selection=\"maybe\"/>", @"yes or no" },
    { @"<column copy-action=\"copied:\"/>", @"needs text-selection" },
    { @"<column text-selection=\"yes\" copy-action=\"nothing:\"/>", @"does not implement" },
  };
  for (size_t i = 0; i < sizeof bad / sizeof *bad; i++)
    {
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: Page(bad[i].src) name: @"bad.trellis" error: &err];
      TRBoxView *v = d ? [TRLoader loadDocument: d owner: gOwner options: nil error: &err] : nil;
      Expect([[@"refused: " stringByAppendingString: bad[i].says] UTF8String], v == nil && [[err localizedDescription] rangeOfString: bad[i].says].location != NSNotFound);
    }
}

int main(void)
{
  @autoreleasepool
    {
      setvbuf(stdout, NULL, _IOLBF, 0);
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 420, 300) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
      Turn();
      Selecting();
      Links();
      Inside();
      Drawn();
      Scrolled();
      Refused();
      [gWin close];
      printf("TEXTSELECTION %s\n", failed ? "FAIL" : "OK");
    }
  return failed;
}
