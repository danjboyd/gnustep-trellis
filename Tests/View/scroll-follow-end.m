/* <scroll follow="end">, a chat's scrolling (aimanager-next, Daniel
   #13537/#13542): it opens at its end and stays there after every layout
   (new messages, a message growing as it streams in, a resize) while it
   follows. Only the user's own scrolling stops following (more than about
   a line up) and starts it again (back at the end); a layout never does.
   -scrollToEnd goes back and follows. A <scroll> without follow= opens at
   the top as before. Prints FOLLOWEND OK. */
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

static void Turn(void)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: 0.1];
  while ([u timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: u];
}

/* How far the visible part is from the content's end. */
static CGFloat FromEnd(NSScrollView *s)
{
  return NSHeight([[s documentView] frame]) - NSMaxY([s documentVisibleRect]);
}

/* What the user's scrolling does (wheel, scroller, Page Up): the clip
   view moves, and the scroll view is told. */
static void UserScrollTo(NSScrollView *s, CGFloat y)
{
  NSClipView *cv = [s contentView];
  CGFloat most = MAX(0, NSHeight([[s documentView] frame]) - NSHeight([cv bounds]));
  [cv scrollToPoint: NSMakePoint(0, MIN(MAX(0, y), most))];
  [s reflectScrolledClipView: cv];
}

static TRBoxView *Message(NSString *text)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    [NSString stringWithFormat: @"<column style=\"padding: 4px\"><label wraps=\"yes\">%@</label></column>", text]
                                                       name: @"m.trellis" error: &err];
  return [TRLoader loadDocument: d owner: nil error: &err];
}

static int gChanges = 0;
@interface Watcher : NSObject
@end
@implementation Watcher
- (void)changed:(NSNotification *)n { (void)n; gChanges++; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSMutableString *msgs = [NSMutableString string];
      for (int i = 0; i < 20; i++) [msgs appendFormat: @"<label no-outlet=\"yes\">Message %d</label>", i];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
        @"<column style=\"width: 100%%; height: 100%%\"><row style=\"flex: 1; gap: 8px; align-items: stretch\">"
        @"<scroll id=\"talk\" follow=\"end\" style=\"flex: 1\"><column id=\"list\" style=\"gap: 2px\">%@</column></scroll>"
        @"<scroll id=\"plain\" style=\"flex: 1\"><column>%@</column></scroll></row>"
        @"<box id=\"composer\" style=\"height: 20px; background-color: #ddd\"/></column>", msgs, msgs]
                                                       name: @"talk.trellis" error: &err];
      TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nFOLLOWEND FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 420, 140) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setContentView: root];
      [w orderFront: nil];
      [root layoutTrellis];
      [w display];
      Turn();
      TRScrollBox *talk = (TRScrollBox *)[TRLoader viewWithIdentifier: @"talk" inView: root];
      NSScrollView *plain = (NSScrollView *)[TRLoader viewWithIdentifier: @"plain" inView: root];
      TRBoxView *list = (TRBoxView *)[TRLoader viewWithIdentifier: @"list" inView: root];
      if (![talk respondsToSelector: @selector(scrollToEnd)]) { printf("FAIL no follow API\nFOLLOWEND FAIL\n"); return 1; }
      Watcher *wt = [Watcher new];
      [[NSNotificationCenter defaultCenter] addObserver: wt selector: @selector(changed:)
                                                   name: TRScrollBoxFollowingDidChangeNotification object: talk];

      printf("     opened: talk %.0f from end (content %.0f), plain at y %.0f\n", FromEnd(talk),
             NSHeight([[talk documentView] frame]), NSMinY([plain documentVisibleRect]));
      Expect("follow=end opens at its end and follows; a plain scroll opens at the top",
             NSHeight([[talk documentView] frame]) > 200 && FromEnd(talk) < 1 && talk.atEnd && NSMinY([plain documentVisibleRect]) < 1);

      /* New messages. */
      for (int i = 0; i < 3; i++) [list addSubview: Message([NSString stringWithFormat: @"New %d", i])];
      [list setNeedsTrellisLayout];
      Turn();
      printf("     after 3 new: %.0f from end\n", FromEnd(talk));
      Expect("new messages: still at the end", FromEnd(talk) < 1 && talk.atEnd);

      /* The last one grows later (streamed text, a late picture). */
      TRBoxView *last = Message(@"Streaming");
      [list addSubview: last];
      [list setNeedsTrellisLayout];
      Turn();
      NSTextField *lab = (NSTextField *)[[last subviews] firstObject];
      [lab setStringValue: @"Streaming text that keeps coming, line after line, until it wraps several times over in this narrow chat column here."];
      [last setNeedsTrellisLayout];
      Turn();
      printf("     after growing: %.0f from end\n", FromEnd(talk));
      Expect("a message that grows after it was added: still at the end", FromEnd(talk) < 1 && talk.atEnd);

      /* Resized. */
      [w setContentSize: NSMakeSize(300, 110)];
      [root layoutTrellis];
      Turn();
      printf("     after resize: %.0f from end\n", FromEnd(talk));
      Expect("a resize: still at the end", FromEnd(talk) < 1 && talk.atEnd);
      Expect("no change notified while it kept following", gChanges == 0);

      /* The user scrolls up: following stops, and new messages don't move it. */
      UserScrollTo(talk, 40);
      CGFloat y = NSMinY([talk documentVisibleRect]);
      [list addSubview: Message(@"While reading above")];
      [list setNeedsTrellisLayout];
      Turn();
      printf("     scrolled up: y %.0f -> %.0f, atEnd %d, changes %d\n", y, NSMinY([talk documentVisibleRect]), talk.atEnd, gChanges);
      Expect("scrolled up by the user: not following, stays put as messages come, one change notified",
             !talk.atEnd && fabs(NSMinY([talk documentVisibleRect]) - y) < 1 && gChanges == 1);

      /* A small nudge near the end still counts as at the end. */
      UserScrollTo(talk, NSHeight([[talk documentView] frame]));
      Expect("back at the end by the user: following again", talk.atEnd && gChanges == 2);
      UserScrollTo(talk, NSMinY([talk documentVisibleRect]) - 6);
      Expect("a few pixels up is still following", talk.atEnd && gChanges == 2);

      /* -scrollToEnd (sending a message) from anywhere. */
      UserScrollTo(talk, 0);
      [talk scrollToEnd];
      [list addSubview: Message(@"Sent")];
      [list setNeedsTrellisLayout];
      Turn();
      printf("     scrollToEnd then new: %.0f from end, atEnd %d\n", FromEnd(talk), talk.atEnd);
      Expect("-scrollToEnd goes to the end and follows again", FromEnd(talk) < 1 && talk.atEnd);

      /* aimanager-next's turn: the whole column swapped, laid out, then the
         message box under the scroll grows (the scroll gets shorter), all
         in one turn of the run loop. */
      for (NSView *v in [[list subviews] copy]) [v removeFromSuperview];
      for (int i = 0; i < 25; i++) [list addSubview: Message([NSString stringWithFormat: @"Other chat %d", i])];
      [list setNeedsTrellisLayout];
      [root layoutTrellis];
      TRBoxView *composer = (TRBoxView *)[TRLoader viewWithIdentifier: @"composer" inView: root];
      [root setStyleDeclarations: @"height: 50px; background-color: #ddd" forSubview: composer error: NULL];
      [root layoutTrellis];
      CGFloat sameTurn = FromEnd(talk);
      Turn();
      printf("     swap + relayout + composer taller, same turn: %.0f from end, after the turn %.0f; scroll %.0f high\n",
             sameTurn, FromEnd(talk), NSHeight([talk frame]));
      Expect("content swapped, then the scroll made shorter, in one turn: at the end", sameTurn < 1 && FromEnd(talk) < 1 && talk.atEnd);

      /* The user scrolls up while a message streams in, then comes back. */
      TRBoxView *stream = Message(@"Partial");
      [list addSubview: stream];
      [list setNeedsTrellisLayout];
      Turn();
      UserScrollTo(talk, NSMinY([talk documentVisibleRect]) - 80);
      y = NSMinY([talk documentVisibleRect]);
      [(NSTextField *)[[stream subviews] firstObject] setStringValue: @"Partial answer that grows and grows while the user reads something further up, wrapping again and again."];
      [stream setNeedsTrellisLayout];
      Turn();
      BOOL stayed = fabs(NSMinY([talk documentVisibleRect]) - y) < 1 && !talk.atEnd;
      UserScrollTo(talk, NSHeight([[talk documentView] frame]));
      [(NSTextField *)[[stream subviews] firstObject] setStringValue: @"Partial answer that grows and grows while the user reads something further up, wrapping again and again. And then more, now that the user is back at the end."];
      [stream setNeedsTrellisLayout];
      Turn();
      printf("     streaming while scrolled up: stayed %d; back at the end: %.0f from end, atEnd %d\n", stayed, FromEnd(talk), talk.atEnd);
      Expect("streaming while scrolled up stays put; back at the end it follows again", stayed && FromEnd(talk) < 1 && talk.atEnd);

      /* Set from code on a loaded plain scroll. */
      TRScrollBox *p2 = (TRScrollBox *)plain;
      p2.followsEnd = YES;
      [root layoutTrellis];
      Turn();
      printf("     plain, followsEnd set from code: %.0f from end\n", FromEnd(p2));
      Expect("followsEnd set from code on a loaded scroll goes to the end and follows", FromEnd(p2) < 1 && p2.atEnd);
      [w orderOut: nil];
      printf("%s\n", gFail ? "FOLLOWEND FAIL" : "FOLLOWEND OK");
      return gFail ? 1 : 0;
    }
}
