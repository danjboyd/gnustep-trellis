/* A <popover> at a rectangle in its anchor (anchorRect, 0.23, headless): the
   word being typed in a text view that scrolls. It sits there, moves with
   it, follows scrolling, closes when the word is scrolled out of sight and
   when the text view ends editing, goes to the other side and stays whole on
   the screen, and never takes the keyboard. And one without a rectangle
   follows the scroll view its field is in, and is where it always was
   otherwise. Prints POPOVERRECT OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

/* What docs/agents.md shows: where the word being typed is. */
static NSRect WordRect(NSTextView *tv)
{
  NSRange word = [tv rangeForUserCompletion];
  if (word.location == NSNotFound) word = NSMakeRange([tv selectedRange].location, 0);
  NSRange g = [[tv layoutManager] glyphRangeForCharacterRange: word actualCharacterRange: NULL];
  NSRect r = [[tv layoutManager] boundingRectForGlyphRange: g inTextContainer: [tv textContainer]];
  return NSOffsetRect(r, [tv textContainerOrigin].x, [tv textContainerOrigin].y);
}

@interface Owner : NSObject <NSTextViewDelegate>
@property (nonatomic) int picks;
@property (nonatomic, strong) TRPopover *list;
@property (nonatomic) BOOL follow;
@end
@implementation Owner
- (void)pick:(id)s { (void)s; self.picks++; }
- (void)textDidChange:(NSNotification *)n { if (self.follow) self.list.anchorRect = WordRect([n object]); }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Owner *gOwner;
static NSTextView *gText;   /* gOwner is its delegate, which it doesn't keep */

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.03];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}
static id Find(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }
static void Load(NSString *src, NSPoint at)
{
  [gText setDelegate: nil];
  gText = nil;
  gOwner = [Owner new];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"p.trellis" error: &err];
  gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: nil error: &err] : nil;
  if (gRoot == nil)
    {
      Expect([NSString stringWithFormat: @"loads: %@", [err localizedDescription]], NO);
      printf("POPOVERRECT FAIL\n");
      exit(1);
    }
  [gWin setFrameOrigin: at];
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gRoot layoutTrellis];
  [gWin makeKeyAndOrderFront: nil];
  Turn();
}
static NSTextView *TextIn(NSView *v)
{
  if ([v isKindOfClass: [NSTextView class]]) return (NSTextView *)v;
  for (NSView *c in [v subviews]) { NSTextView *t = TextIn(c); if (t) return t; }
  return nil;
}
static NSRect OnScreen(NSView *v, NSRect r) { return [gWin convertRectToScreen: [v convertRect: r toView: nil]]; }
static BOOL Under(NSRect pop, NSRect a) { return fabs(NSMinX(pop) - NSMinX(a)) < 1 && fabs(NSMaxY(pop) - (NSMinY(a) - 4)) < 1; }
static BOOL Over(NSRect pop, NSRect a) { return fabs(NSMinX(pop) - NSMinX(a)) < 1 && fabs(NSMinY(pop) - (NSMaxY(a) + 4)) < 1; }

static NSString *const kText =
  @"<column><scroll style=\"height: 120px\"><textarea id=\"t\" no-outlet=\"yes\"/></scroll>"
  @"<popover id=\"p\" no-outlet=\"yes\" anchor=\"t\" action=\"pick:\" style=\"width: 160px\"><label>First</label><label>Second</label></popover></column>";

static NSTextView *LoadText(NSPoint at, TRPopover **p)
{
  Load(kText, at);
  NSTextView *tv = TextIn(Find(@"t"));
  *p = Find(@"p");
  (*p).anchorView = tv;
  gOwner.list = *p;
  [tv setDelegate: gOwner];
  gText = tv;
  NSMutableString *s = [NSMutableString string];
  for (int i = 0; i < 40; i++) [s appendFormat: @"line %d\n", i];
  [tv setString: s];
  [tv setSelectedRange: NSMakeRange(7, 0)];   /* the second line's start */
  [gWin makeFirstResponder: tv];
  [gRoot layoutTrellis];
  Turn();
  return tv;
}

static void AtARect(void)
{
  TRPopover *p;
  NSTextView *tv = LoadText(NSMakePoint(100, 300), &p);
  NSClipView *cv = [tv enclosingScrollView].contentView;
  Expect(@"a text view that scrolls", [cv isKindOfClass: [NSClipView class]] && NSHeight([tv frame]) > NSHeight([cv bounds]) + 50 && [gWin firstResponder] == tv);

  [tv insertText: @"wo"];
  NSRect word = WordRect(tv);
  p.anchorRect = word;
  [p show];
  Turn();
  NSRect first = p.screenFrame;
  Expect(@"under the word, not under the text view", p.shown && Under(first, OnScreen(tv, word)) && NSWidth(first) == 160);
  Expect(@"the text view keeps the keyboard", [gWin firstResponder] == tv && [gWin isKeyWindow]);

  gOwner.follow = YES;
  [tv insertText: @"rd an"];
  Expect(@"set again as a second word starts, it moves there", p.shown && NSMinX(p.screenFrame) > NSMinX(first) + 10 && Under(p.screenFrame, OnScreen(tv, WordRect(tv))));
  gOwner.follow = NO;

  NSRect before = p.screenFrame;
  [cv scrollToPoint: NSMakePoint(0, 10)];
  Expect(@"scrolled 10 points, it goes along", p.shown && fabs(fabs(NSMinY(p.screenFrame) - NSMinY(before)) - 10) < 1 && Under(p.screenFrame, OnScreen(tv, p.anchorRect)));
  Expect(@"its keys still work", [p trellisHandleCommand: @selector(moveDown:)] && p.selectedIndex == 0
         && [p trellisHandleCommand: @selector(insertNewline:)] && gOwner.picks == 1);
  [p show];
  [cv scrollToPoint: NSMakePoint(0, 200)];
  Expect(@"the word scrolled out of sight closes it", !p.shown);
  [cv scrollToPoint: NSMakePoint(0, 0)];
  Expect(@"...and it stays closed", !p.shown);

  /* A new line at the bottom edge: the rectangle is set before the text
     view scrolls to it. */
  [p show];
  NSRect below = NSMakeRect(5, NSMaxY([tv visibleRect]) + 5, 0, 14);
  p.anchorRect = below;
  Expect(@"set just out of sight, it isn't closed", p.shown);
  [cv scrollToPoint: NSMakePoint(0, 40)];
  Expect(@"...and the scroll there brings it along", p.shown && Under(p.screenFrame, OnScreen(tv, below)));

  [gWin makeFirstResponder: nil];
  Expect(@"the text view ends editing: closed", !p.shown);

  p.anchorRect = NSZeroRect;
  [gWin makeFirstResponder: tv];
  [p show];
  Expect(@"no rectangle: under the whole view again", p.shown && Under(p.screenFrame, OnScreen(tv, [tv bounds])));
  [p close];
}

static void Edges(void)
{
  TRPopover *p;
  NSRect s = [[NSScreen mainScreen] visibleFrame];
  NSTextView *tv = LoadText(NSMakePoint(100, NSMinY(s) - 180), &p);   /* the text at the screen's foot */
  NSRect word = WordRect(tv), at = OnScreen(tv, word);
  NSRect whole = OnScreen(tv, [tv bounds]);
  [p show];
  Expect(@"without a rectangle it goes off the screen, as it did", Under(p.screenFrame, whole) && NSMinY(p.screenFrame) < NSMinY(s));
  [p close];
  /* So close to the foot that the list doesn't fit under it. */
  CGFloat down = NSMinY(at) - NSMinY(s) - 30;
  [gWin setFrameOrigin: NSMakePoint(100, NSMinY([gWin frame]) - down)];
  Turn();
  at = OnScreen(tv, word);
  p.anchorRect = word;
  [p show];
  Expect(@"no room under the word: over it", Over(p.screenFrame, at));
  CGFloat h = NSHeight(p.screenFrame);
  [[p rows][1] removeFromSuperview];
  [p.contentBox layoutTrellis];
  p.anchorRect = NSOffsetRect(word, 3, 0);
  Expect(@"...and a list that gets shorter stays over it", NSHeight(p.screenFrame) < h && Over(p.screenFrame, OnScreen(tv, p.anchorRect)));
  [p close];

  p.anchorRect = word;
  [gWin setFrameOrigin: NSMakePoint(NSMaxX(s) - 60, 300)];
  Turn();
  [p show];
  Expect(@"at the screen's right edge it's whole on the screen", fabs(NSMaxX(p.screenFrame) - NSMaxX(s)) < 1);
  [p close];

  [gWin setFrameOrigin: NSMakePoint(100, NSMaxY(s) - 300)];   /* the word at the screen's top */
  Turn();
  p.placement = TRPopoverPlacementAbove;
  p.offset = NSMakePoint(0, 40);
  [p show];
  NSRect a = OnScreen(tv, word);
  Expect(@"placement=\"above\" with no room there: under it", fabs(NSMaxY(p.screenFrame) - (NSMinY(a) - 40)) < 1);
  [p close];
}

static void FieldInAScroll(void)
{
  Load(@"<column><scroll id=\"s\" no-outlet=\"yes\" style=\"height: 200px\"><column><field id=\"f\" no-outlet=\"yes\" style=\"width: 180px; margin-top: 60px\"/>"
       @"<box style=\"height: 600px\"/><popover id=\"p\" no-outlet=\"yes\" anchor=\"f\" action=\"pick:\"><label>First</label></popover></column></scroll></column>",
       NSMakePoint(100, 300));
  NSTextField *f = Find(@"f");
  TRPopover *p = Find(@"p");
  NSClipView *cv = (NSClipView *)[f enclosingScrollView].contentView;
  [gWin makeFirstResponder: f];
  [p show];
  NSRect was = p.screenFrame;
  Expect(@"a field's pop-over: under it, as wide", p.shown && Under(was, OnScreen(f, [f bounds])) && NSWidth(was) == 180);
  [cv scrollToPoint: NSMakePoint(0, 40)];
  Expect(@"its scroll view scrolls: it goes along", p.shown && fabs(NSMinY(p.screenFrame) - NSMinY(was) - 40) < 1 && Under(p.screenFrame, OnScreen(f, [f bounds])));
  [cv scrollToPoint: NSMakePoint(0, 300)];
  Expect(@"...and without a rectangle it isn't closed", p.shown && Under(p.screenFrame, OnScreen(f, [f bounds])));
  [gWin makeFirstResponder: nil];
  Expect(@"the field ends editing: closed", !p.shown);
  [cv scrollToPoint: NSMakePoint(0, 0)];
  Expect(@"scrolling a closed one does nothing", !p.shown);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(100, 300, 400, 300) styleMask: NSWindowStyleMaskBorderless backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      AtARect();
      Edges();
      FieldInAScroll();
      [gText setDelegate: nil];
      [gWin close];
    }
  printf(gFail ? "POPOVERRECT FAIL (%d)\n" : "POPOVERRECT OK\n", gFail);
  return gFail != 0;
}
