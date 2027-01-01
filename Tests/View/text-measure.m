/* Cached text measurement (headless). A wrapping label in a box is
   measured through a per-leaf cache; at every width, and after each kind
   of content change (new text, text edited in place in a mutable
   attributed string, a font from a style, wrapping turned off and on),
   the label's laid-out height must equal a fresh, uncached TRMeasureView
   at its width.

   Prints TEXTMEASURE OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRViewMeasure.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* The label's frame against a fresh measure at its width. */
static BOOL Matches(NSTextField *label, CGFloat *got, CGFloat *want)
{
  NSRect f = [label frame];
  TRSize s = TRMeasureView(label, TRSizeMake(NSWidth(f), NAN),
                           TRMeasureModeAtMost, TRMeasureModeUndefined);
  *got = NSHeight(f);
  *want = s.height;
  CGFloat close = MAX(0.5, TestPixel());   /* there its height is whole pixels too, rounded up */
  if (fabs(*got - *want) < close) return YES;
  /* On a fractional grid it's measured in the whole pixels there are, and
     its rounded frame can have one more: never one less, so nothing is cut. */
  if (TestPixel() == 0) return NO;
  s = TRMeasureView(label, TRSizeMake(NSWidth(f) - TestPixel(), NAN), TRMeasureModeAtMost, TRMeasureModeUndefined);
  return fabs(*got - s.height) < close;
}

static void Sweep(const char *what, TRBoxView *root, NSTextField *label)
{
  int bad = 0;
  CGFloat got = 0, want = 0;
  for (CGFloat w = 400; w >= 60; w -= 1)
    {
      [root setFrameSize: NSMakeSize(w, 300)];
      [root layoutTrellis];
      if (!Matches(label, &got, &want)) bad++;
    }
  char buf[200];
  snprintf(buf, sizeof buf, "%s: height matches a fresh measure at every width (%d off; last %.0f vs %.0f)",
           what, bad, got, want);
  Expect(buf, bad == 0);
}

/* Two list items, and a line of plain text after them or not. */
static NSAttributedString *List(CGFloat first, CGFloat head, CGFloat tail, NSTextAlignment align, BOOL plain)
{
  NSMutableParagraphStyle *item = [NSMutableParagraphStyle new];
  [item setFirstLineHeadIndent: first];
  [item setHeadIndent: head];
  [item setTailIndent: tail];
  [item setAlignment: align];
  NSFont *f = [NSFont systemFontOfSize: 12];
  NSMutableAttributedString *a = [[NSMutableAttributedString alloc]
    initWithString: @"Check the parser before the merge\nWrite down what the second run printed"
        attributes: @{ NSFontAttributeName: f, NSParagraphStyleAttributeName: item }];
  if (plain) [a appendAttributedString: [[NSAttributedString alloc] initWithString: @"\nThen stop" attributes: @{ NSFontAttributeName: f }]];
  return a;
}

/* The label in a box that shrinks to fit it: at every width, all of its
   text shows, laid out in the room the cell draws in, and the box is no
   wider than the text on one line a paragraph (about 280). */
static void Fits(const char *what, NSAttributedString *text, BOOL wraps)
{
  TRBoxView *page = [[TRBoxView alloc] initWithStyle: @"flex-direction: column; align-items: flex-start"];
  TRBoxView *bubble = [[TRBoxView alloc] initWithStyle: @"flex-direction: column; padding: 4px"];
  NSTextField *l = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [l setEditable: NO];
  [l setBezeled: NO];
  [l setDrawsBackground: NO];
  [[l cell] setWraps: wraps];
  [l setAttributedStringValue: text];
  [bubble addSubview: l style: @""];
  [page addSubview: bubble style: @"max-width: 85%"];
  int cut = 0, off = 0, seen = 0, loose = 0;
  for (int way = 0; way < 2; way++)
    for (int i = 0; i <= 500; i++)
      {
        [page setFrame: NSMakeRect(0, 0, way ? 100 + i : 600 - i, 600)];
        [page layoutTrellis];
        NSRect t = [[l cell] titleRectForBounds: [l bounds]];
        NSRect need = [text boundingRectWithSize: NSMakeSize(NSWidth(t), 1e5) options: NSStringDrawingUsesLineFragmentOrigin];
        if (!wraps && NSWidth([page frame]) < 500) continue;   /* no room for one line: cut, as any label */
        seen++;
        if (ceil(NSHeight(need)) > NSHeight(t) + 0.5) cut++;
        if (NSWidth([l frame]) > 330) loose++;
        CGFloat got, want;
        if (!Matches(l, &got, &want)) off++;
      }
  char buf[200];
  snprintf(buf, sizeof buf, "%s in a box that shrinks to it: every line shows at every width (%d of %d cut, %d off a fresh measure, %d too wide)", what, cut, seen, off, loose);
  Expect(buf, seen > 0 && cut == 0 && off == 0 && loose == 0);
}

int main(int argc, char **argv)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRBoxView *root = [[TRBoxView alloc] initWithStyle: @"flex-direction: column; padding: 4px"];
      [root setFrame: NSMakeRect(0, 0, 400, 300)];
      NSTextField *label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [label setEditable: NO];
      [label setBezeled: NO];
      [label setDrawsBackground: NO];
      [[label cell] setWraps: YES];
      [label setStringValue: @"Some value text that wraps onto several lines at narrow widths"];
      [root addSubview: label style: @""];
      [root layoutTrellis];
      Sweep("plain text", root, label);
      /* A live resize goes both ways, a pixel at a time: the cached width
         intervals must agree with a fresh measure going up too. */
      {
        int bad = 0;
        CGFloat got = 0, want = 0;
        for (CGFloat w = 60; w <= 400; w += 1)
          {
            [root setFrameSize: NSMakeSize(w, 300)];
            [root layoutTrellis];
            if (!Matches(label, &got, &want)) bad++;
          }
        char buf[200];
        snprintf(buf, sizeof buf, "growing a pixel at a time matches a fresh measure (%d off)", bad);
        Expect(buf, bad == 0);
      }
      NSArray *samples = @[ @"Short words in a row of text that wraps",
                            @"Supercalifragilisticexpialidocious and antidisestablishmentarianism",
                            @"a b c d e f g h i j k l m n o p q r s t u v w x y z 0 1 2 3 4 5 6",
                            @"Mixed   spacing,  punctuation! And (brackets) — dashes – too." ];
      for (NSString *t in samples)
        {
          [label setStringValue: t];
          Sweep([t UTF8String], root, label);
        }

      [label setStringValue: @"Now a much longer piece of text, long enough that it needs a "
                             @"good many more lines than before at the same widths"];
      Sweep("new text", root, label);

      NSMutableAttributedString *m = [[NSMutableAttributedString alloc]
        initWithString: @"Short"
            attributes: @{ NSFontAttributeName: [NSFont systemFontOfSize: 12] }];
      [label setAttributedStringValue: m];
      [root layoutTrellis];
      [m appendAttributedString: [[NSAttributedString alloc]
        initWithString: @" and then a lot more text added to the same object in place"
            attributes: @{ NSFontAttributeName: [NSFont systemFontOfSize: 12] }]];
      [label setAttributedStringValue: m];
      [root invalidateSubview: label];
      Sweep("attributed text edited in place", root, label);

      [label setStringValue: @"Some value text that wraps onto several lines at narrow widths"];
      [root setStyleDeclarations: @"font-size: 20px" forSubview: label];
      [root layoutTrellis];
      Sweep("a bigger font from a style", root, label);

      /* line-height: the label's lines are that tall, measured and kept
         when its text is set again. */
      {
        [label setStringValue: @"One"];
        [root setStyleDeclarations: @"font-size: 14px; line-height: 2" forSubview: label];
        [root setFrameSize: NSMakeSize(300, 300)];
        [root layoutTrellis];
        CGFloat one = NSHeight([label frame]);
        [label setStringValue: @"Two lines of text, long enough to wrap in this narrow column"];
        [root setFrameSize: NSMakeSize(120, 300)];
        [root layoutTrellis];
        CGFloat lines = NSHeight([label frame]) / one;
        char lbuf[160];
        snprintf(lbuf, sizeof lbuf, "line-height: 2 on 14px text: 28 a line (%.1f), kept after new text (%.2f lines)",
                 one, lines);
        Expect(lbuf, fabs(one - 28) <= 1.5 && fabs(lines - round(lines)) < 0.05 && lines >= 2);
        [root setStyleDeclarations: @"line-height: normal" forSubview: label];
        [root setFrameSize: NSMakeSize(300, 300)];
        [label setStringValue: @"One"];
        [root layoutTrellis];
        snprintf(lbuf, sizeof lbuf, "line-height: normal goes back to the font's own (%.1f)", NSHeight([label frame]));
        Expect(lbuf, NSHeight([label frame]) < one - 4);
        /* letter-spacing: 2px after each of 10 characters, kept after new
           text of the same length. */
        [[label cell] setWraps: NO];
        [root setStyleDeclarations: @"letter-spacing: normal" forSubview: label];
        [label setStringValue: @"ABCDEFGHIJ"];
        [root layoutTrellis];
        CGFloat plainW = [[label cell] cellSize].width;
        [root setStyleDeclarations: @"letter-spacing: 2px" forSubview: label];
        [root layoutTrellis];
        CGFloat spacedW = [[label cell] cellSize].width;
        [label setStringValue: @"KLMNOPQRST"];
        [root layoutTrellis];
        NSNumber *kern = [[label attributedStringValue] attribute: NSKernAttributeName atIndex: 0
                                                            effectiveRange: NULL];
        /* Between the letters (GNUstep's typesetter adds none after the
           last one; a browser does: 20). */
        snprintf(lbuf, sizeof lbuf, "letter-spacing: 2px widens 10 letters by 18-20 (%.0f), kept after new text (kern %.1f)",
                 spacedW - plainW, [kern doubleValue]);
        Expect(lbuf, spacedW - plainW >= 17.5 && spacedW - plainW <= 20.5 && fabs([kern doubleValue] - 2) < 0.01);
        [root setStyleDeclarations: @"letter-spacing: normal" forSubview: label];
        [[label cell] setWraps: YES];
        [label setStringValue: @"Some value text that wraps onto several lines at narrow widths"];
        [root setStyleDeclarations: @"font-size: 20px" forSubview: label];
      }

      /* Paragraphs with indents (aimanager-chat: a list in a message's
         bubble lost its last line). */
      Fits("a list, indented by 24", List(24, 24, 0, NSTextAlignmentLeft, NO), YES);
      Fits("a list with hanging marks", List(0, 24, 0, NSTextAlignmentLeft, NO), YES);
      Fits("a first line indented", List(24, 0, 0, NSTextAlignmentLeft, NO), YES);
      Fits("a list set to the right", List(24, 24, 0, NSTextAlignmentRight, NO), YES);
      Fits("paragraphs kept from the right edge", List(0, 0, -30, NSTextAlignmentLeft, NO), YES);
      Fits("a list and a plain line", List(24, 24, 0, NSTextAlignmentLeft, YES), YES);
      Fits("a list set to the right and a plain line", List(24, 24, 0, NSTextAlignmentRight, YES), YES);
      Fits("a list that doesn't wrap", List(24, 24, 0, NSTextAlignmentLeft, NO), NO);
      Fits("text without indents", List(0, 0, 0, NSTextAlignmentLeft, NO), YES);

      [[label cell] setWraps: NO];
      [root invalidateSubview: label];
      [root setFrameSize: NSMakeSize(120, 300)];
      [root layoutTrellis];
      CGFloat oneLine = NSHeight([label frame]);
      [[label cell] setWraps: YES];
      [root invalidateSubview: label];
      [root layoutTrellis];
      Expect("wrapping off then on: one line, then several",
             NSHeight([label frame]) > oneLine + 0.5);
      Sweep("wrapping back on", root, label);
    }
  /* white-space: pre, pre-wrap and pre-line keep the markup's line
     breaks (aimanager-next); pre keeps leading spaces; normal joins. */
  @autoreleasepool
    {
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 10px; gap: 8px\">\n"
        @"  <text id=\"pre\" no-outlet=\"yes\" style=\"white-space: pre\">\n    indented line\nsecond line\n  </text>\n"
        @"  <text id=\"wrap\" no-outlet=\"yes\" style=\"white-space: pre-wrap\">line one\nline two</text>\n"
        @"  <text id=\"line\" no-outlet=\"yes\" class=\"pl\">\n      first    line\n      second line\n  </text>\n"
        @"  <text id=\"normal\" no-outlet=\"yes\">collapsed\n  to one</text>\n"
        @"</column>\n<style> .pl { white-space: pre-line; } </style>"
        name: @"ws.trellis" error: &err];
      TRBoxView *b = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      [b setFrame: NSMakeRect(0, 0, 400, 400)];
      [b layoutTrellis];
      NSTextField *(^F)(NSString *) = ^NSTextField *(NSString *i) { return (NSTextField *)[TRLoader viewWithIdentifier: i inView: b]; };
      CGFloat one = NSHeight([F(@"normal") frame]);
      Expect("white-space: pre keeps leading spaces and the line break, not the markup's own first and last lines",
             [[F(@"pre") stringValue] isEqualToString: @"    indented line\nsecond line"] && NSHeight([F(@"pre") frame]) > one * 1.5);
      Expect("white-space: pre-wrap keeps the line break", [[F(@"wrap") stringValue] isEqualToString: @"line one\nline two"]
             && NSHeight([F(@"wrap") frame]) > one * 1.5);
      Expect("white-space: pre-line (from a rule) keeps line breaks and collapses spaces",
             [[F(@"line") stringValue] isEqualToString: @"first line\nsecond line"] && NSHeight([F(@"line") frame]) > one * 1.5);
      Expect("normal (no white-space) joins the lines, as before", [[F(@"normal") stringValue] isEqualToString: @"collapsed to one"]);
    }
  printf(gFail ? "TEXTMEASURE FAIL (%d)\n" : "TEXTMEASURE OK\n", gFail);
  return gFail ? 1 : 0;
}
