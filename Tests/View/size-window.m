/* size-window="height" (0.22): the window follows its content's height, the
   top edge where it was; a height someone else sets goes back once it has
   stood still; minSize, maxSize and the screen hold. Prints SIZEWINDOW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRMarkup.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    @autoreleasepool
      {
        NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02] inMode: NSDefaultRunLoopMode dequeue: YES];
        if (e) [NSApp sendEvent: e];
      }
}

static BOOL Near(CGFloat a, CGFloat b) { return fabs(a - b) < 1.5; }
static BOOL Fits(NSWindow *w, CGFloat want) { return Near(NSHeight([[w contentView] bounds]), want); }

static NSString *Load(NSString *s, TRBoxView **box)
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: s name: @"t.trellis" error: &err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
  if (box) *box = b;
  return b ? nil : [err localizedDescription];
}

/* A window that says it is full screen, or whose size a tiling window
   manager keeps: any other goes back a moment later. */
@interface KeptWindow : NSWindow
{ @public NSSize keep; int asked; BOOL full; }
@end
@implementation KeptWindow
- (NSUInteger)styleMask { return [super styleMask] | (full ? NSWindowStyleMaskFullScreen : 0); }
- (void)putBack
{
  NSRect f = [self frame];
  f.size = keep;
  [super setFrame: f display: YES];
}
- (void)setFrame:(NSRect)f display:(BOOL)flag
{
  [super setFrame: f display: flag];
  if (keep.width < 1 || NSEqualSizes(f.size, keep)) return;
  asked++;
  [self performSelector: @selector(putBack) withObject: nil afterDelay: 0.05];
}
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRBoxView *root = nil;
      NSString *why = Load(@"<column size-window=\"height\" style=\"padding: 10px\"><box id=\"a\" no-outlet=\"yes\" style=\"height: 100px; flex-shrink: 0\"/>"
                           @"<label id=\"t\" no-outlet=\"yes\" style=\"white-space: normal\">one two three four five six seven eight nine ten eleven twelve</label></column>", &root);
      if (root == nil) { printf("FAIL load: %s\n", [why UTF8String]); return 1; }
      Expect(@"the markup sets sizesWindowHeight", root.sizesWindowHeight);
      NSView *a = [TRLoader viewWithIdentifier: @"a" inView: root];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(200, 300, 400, 50) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root layoutTrellis];
      CGFloat natural = [root fittingSizeForWidth: NSWidth([root bounds])].height;
      Expect(@"before it's shown: the content's height", natural > 110 && Fits(w, natural));
      [w orderFront: nil];
      Turn(0.6);
      Expect(@"shown: the content's height", Fits(w, natural));

      CGFloat top = NSMaxY([w frame]);
      [root setStyleDeclarations: @"height: 160px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      Expect(@"content that grew: so does the window", Fits(w, natural + 60));
      Expect(@"...its top edge where it was", Near(NSMaxY([w frame]), top));
      [root setStyleDeclarations: @"height: 40px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      Expect(@"content that shrank: so does the window", Fits(w, natural - 60) && Near(NSMaxY([w frame]), top));
      /* A move of the content view that changes only its pixel grid (at a
         fractional scale) is a layout, not somebody's resize: the window
         still follows its content at once (0.23, aimanager-hub-2). At a
         whole scale the grid doesn't change, and this is the control. */
      NSRect rf = [root frame];
      [root setFrame: NSOffsetRect(rf, 0.5, 0)];
      [root setFrame: rf];
      [root setStyleDeclarations: @"height: 70px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      printf("     grid-only move at %.2fx: window content %.1f, want %.1f\n", [w userSpaceScaleFactor], NSHeight([[w contentView] bounds]), natural - 30);
      Expect(@"a move that only changes the pixel grid isn't a resize: the window follows at once", Fits(w, natural - 30));

      /* Someone else's sizes. */
      NSRect f = [w frame];
      CGFloat fitted = NSHeight(f);
      f.size.height += 90;
      f.origin.y -= 90;
      [w setFrame: f display: YES];
      Expect(@"an edge being dragged: left alone", Near(NSHeight([w frame]), fitted + 90));
      [root setStyleDeclarations: @"height: 50px; flex-shrink: 0" forSubview: a];
      Turn(0.15);
      Expect(@"...also when the content changes meanwhile", Near(NSHeight([w frame]), fitted + 90));
      Turn(0.7);
      Expect(@"...once it stands still, the content's height again", Fits(w, natural - 50));
      f = [w frame];
      f.size.width = 150;
      [w setFrame: f display: YES];
      Turn(0.7);
      CGFloat narrow = [root fittingSizeForWidth: NSWidth([root bounds])].height;
      Expect(@"a narrower window: the text wraps, and the height follows", narrow > natural - 50 + 5 && Fits(w, narrow) && Near(NSWidth([w frame]), 150));

      /* Limits. */
      NSRect vis = [[w screen] ?: [NSScreen mainScreen] visibleFrame];
      [w setMaxSize: NSMakeSize(10000, NSHeight([w frame]) + 20)];
      CGFloat most = [w maxSize].height;
      [root setStyleDeclarations: @"height: 400px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      Expect(@"no taller than maxSize", Near(NSHeight([w frame]), most));
      [w setMaxSize: NSMakeSize(10000, 10000)];
      [root setStyleDeclarations: @"height: 5000px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      f = [w frame];
      Expect(@"no taller than the screen, and on it", NSHeight(f) <= NSHeight(vis) + 1 && NSMinY(f) >= NSMinY(vis) - 1 && NSMaxY(f) <= NSMaxY(vis) + 1);
      [w setMinSize: NSMakeSize(50, 300)];
      [root setStyleDeclarations: @"height: 10px; flex-shrink: 0" forSubview: a];
      Turn(0.2);
      Expect(@"no lower than minSize", Near(NSHeight([w frame]), 300));

      [w setMinSize: NSMakeSize(50, 20)];
      root.sizesWindowHeight = NO;
      f = [w frame];
      [root setStyleDeclarations: @"height: 90px; flex-shrink: 0" forSubview: a];
      Turn(0.6);
      Expect(@"turned off: the window keeps its size", NSEqualSizes([w frame].size, f.size));
      [w close];

      /* Zoomed, full screen, and a size that's kept. */
      TRBoxView *z = nil;
      Load(@"<column size-window=\"height\"><box style=\"height: 100px\"/></column>", &z);
      KeptWindow *kw = [[KeptWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 200) styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                       backing: NSBackingStoreBuffered defer: NO];
      [kw setReleasedWhenClosed: NO];
      [kw setContentView: z];
      [kw orderFront: nil];
      Turn(0.6);
      Expect(@"a second window: the content's height", Fits(kw, 100));
      [kw setFrame: vis display: YES];
      Turn(0.7);
      Expect(@"zoomed: left alone", NSEqualSizes([kw frame].size, vis.size));
      kw->full = YES;
      [kw setFrame: NSMakeRect(100, 100, 300, 260) display: YES];
      Turn(0.7);
      Expect(@"full screen: left alone", Near(NSHeight([kw frame]), 260));
      kw->full = NO;
      kw->keep = NSMakeSize(300, 260);
      [z layoutTrellis];
      Turn(4);
      printf("     asked %d times\n", kw->asked);
      Expect(@"a window manager that keeps its own size is asked a few times, not for ever", kw->asked >= 1 && kw->asked <= 3 && Near(NSHeight([kw frame]), 260));
      kw->keep = NSZeroSize;
      [kw close];

      /* Without it, and inside another view: nothing. */
      TRBoxView *plain = nil;
      Load(@"<column size-window=\"height\"><box style=\"height: 100px\"/></column>", &plain);
      NSWindow *w2 = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 260) styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: NO];
      [w2 setReleasedWhenClosed: NO];
      NSSize was = [w2 frame].size;
      [plain setFrame: NSMakeRect(0, 0, 200, 200)];
      [[w2 contentView] addSubview: plain];
      [w2 orderFront: nil];
      Turn(0.6);
      Expect(@"not the window's contentView: the window keeps its size", NSEqualSizes([w2 frame].size, was));
      [w2 close];

      Expect(@"not on the root: a load error", [Load(@"<column><row size-window=\"height\"/></column>", NULL) rangeOfString: @"goes on the document's root"].location != NSNotFound);
      Expect(@"another value: a load error", [Load(@"<column size-window=\"both\"/>", NULL) rangeOfString: @"use \"height\""].location != NSNotFound);
      printf("%s\n", gFail ? "SIZEWINDOW FAIL" : "SIZEWINDOW OK");
    }
  return gFail != 0;
}
