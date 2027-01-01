/* The focus ring goes where its view goes (0.14.10, headless): a button
   whose title gets longer under a key, an action row whose text does, one
   that moves as something above it grows, and one in a layout that moves
   things in steps. What's drawn is read after the key's own layout and
   before any other event. GNUstep only (Cocoa draws its own). Run at a
   scale of 1.5 too. Prints FOCUSRINGFOLLOWS OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
NSView *TRFocusRingTarget(NSWindow *w);

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

static KeyWindow *gWin;
static TRBoxView *gRoot;
static NSView *V(NSString *ident) { return [TRLoader viewWithIdentifier: ident inView: gRoot]; }

@interface Owner : NSObject
@end
@implementation Owner
- (void)longer:(id)s { [(NSButton *)s setTitle: @"A title that is a good deal longer"]; [gRoot invalidateSubview: s]; }
- (void)above:(id)s { (void)s; [(NSTextField *)V(@"top") setStringValue: @"one\ntwo\nthree"]; [(TRBoxView *)[V(@"top") superview] invalidateSubview: V(@"top")]; }
@end

/* As -run does: the event, then the windows are told, and what it asked
   for is laid out and drawn as the run loop turns. */
static void Space(void)
{
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 1
                                windowNumber: [gWin windowNumber] context: nil characters: @" " charactersIgnoringModifiers: @" " isARepeat: NO keyCode: 0]];
  [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: gWin];
}
static void Turn(NSTimeInterval s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *RingIn(NSView *v)
{
  if ([NSStringFromClass([v class]) isEqualToString: @"TRFocusRingView"]) return v;
  for (NSView *s in [v subviews]) { NSView *r = RingIn(s); if (r) return r; }
  return nil;
}

/* The accent over white, at a point of the root, as it's drawn now. */
static BOOL Blue(NSBitmapImageRep *rep, NSPoint p)
{
  CGFloat k = [rep pixelsWide] / NSWidth([gRoot bounds]);
  CGFloat y = [gRoot isFlipped] ? p.y : NSHeight([gRoot bounds]) - p.y;
  NSColor *c = [[rep colorAtX: (NSInteger)(p.x * k) y: (NSInteger)(y * k)] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return [c blueComponent] - [c redComponent] > 0.15;
}
static BOOL Drawn(NSView *v, NSRect was)
{
  NSRect f = TestRectIn(gRoot, v), ring = TestRectIn(gRoot, RingIn(gRoot));
  NSBitmapImageRep *rep = [gRoot bitmapImageRepForCachingDisplayInRect: [gRoot bounds]];
  [gRoot cacheDisplayInRect: [gRoot bounds] toBitmapImageRep: rep];
  BOOL at = TRFocusRingTarget(gWin) == v && NSEqualRects(f, ring);
  BOOL left = Blue(rep, NSMakePoint(NSMinX(f) + 1, NSMidY(f))), right = Blue(rep, NSMakePoint(NSMaxX(f) - 1, NSMidY(f)));
  /* Nothing left of it where its right edge, or all of it, was. */
  NSPoint old = NSMakePoint(NSMaxX(was) - 1, NSMidY(was));
  BOOL gone = NSEqualRects(f, was) || (NSPointInRect(old, NSInsetRect(f, 2, 2)) ? YES : !Blue(rep, old));
  if (NSPointInRect(old, NSInsetRect(f, 2, 2)))
    {
      /* Inside now: the ring's upright would show between its edges. */
      gone = !Blue(rep, NSMakePoint(old.x, NSMinY(f) + 5)) && !Blue(rep, NSMakePoint(old.x, NSMaxY(f) - 5));
    }
  if (!(at && left && right && gone))
    printf("     the view at %s, the ring at %s; drawn at its left %d, right %d, not where it was %d\n", [NSStringFromRect(f) UTF8String],
           [NSStringFromRect(ring) UTF8String], left, right, gone);
  return at && left && right && gone;
}

static void Load(NSString *src)
{
  static Owner *owner;
  if (owner == nil) owner = [Owner new];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"f.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: owner error: &err] : nil;
  if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  gRoot = b;
  [gWin setContentView: b];
  [b setFrame: NSMakeRect(0, 0, 420, 240)];
  [b layoutTrellis];
}
static NSRect Focus(NSString *ident)
{
  NSView *v = V(ident);
  [gWin makeFirstResponder: v];
  [gWin display];
  Turn(0.05);
  return TestRectIn(gRoot, v);
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 240) styleMask: NSWindowStyleMaskBorderless
                                            backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin orderFront: nil];
      NSString *head = @"<column style=\"padding: 16px; gap: 12px; align-items: flex-start; background-color: #ffffff\">";

      Load([head stringByAppendingString: @"<button id=\"b\" no-outlet=\"yes\" action=\"longer:\">Short</button></column>"]);
      NSRect was = Focus(@"b");
      Expect("a button with the keyboard has its ring", Drawn(V(@"b"), was));
      Space();
      Turn(0.1);
      Expect("its title is longer", NSWidth([V(@"b") frame]) > NSWidth(was) + 40);
      Expect("...and the ring is round all of it, before another event", Drawn(V(@"b"), was));

      Load([head stringByAppendingString: @"<label id=\"top\" no-outlet=\"yes\">one</label><button id=\"b\" no-outlet=\"yes\" action=\"above:\">Move</button></column>"]);
      was = Focus(@"b");
      Space();
      Turn(0.1);
      Expect("one that moved down", !NSEqualRects(TestRectIn(gRoot, V(@"b")), was));
      Expect("...has its ring with it", Drawn(V(@"b"), was));

      Load([head stringByAppendingString: @"<row id=\"r\" no-outlet=\"yes\" style=\"padding: 8px\"><label id=\"text\" no-outlet=\"yes\">A row</label></row></column>"]);
      [(TRBoxView *)V(@"r") tr_setClickTarget: nil handler: ^{ [(NSTextField *)V(@"text") setStringValue: @"A row with more to say"]; [(TRBoxView *)V(@"r") invalidateSubview: V(@"text")]; }];
      was = Focus(@"r");
      Space();
      Turn(0.1);
      Expect("an action row whose text grew", NSWidth([V(@"r") frame]) > NSWidth(was) + 40 && Drawn(V(@"r"), was));

      /* The box between the two moves, not the button in it. */
      Load([head stringByAppendingString: @"<label id=\"top\" no-outlet=\"yes\">one</label><row><column><button id=\"b\" no-outlet=\"yes\" action=\"above:\">Move</button></column></row></column>"]);
      was = Focus(@"b");
      Space();
      Turn(0.1);
      Expect("one whose box moved", !NSEqualRects(TestRectIn(gRoot, V(@"b")), was) && Drawn(V(@"b"), was));

      Load([NSString stringWithFormat: @"%@<label id=\"top\" no-outlet=\"yes\">one</label><button id=\"b\" no-outlet=\"yes\" action=\"above:\">Move</button></column>",
            [head stringByReplacingOccurrencesOfString: @"padding: 16px" withString: @"-tr-layout-transition: 400ms; padding: 16px"]]);
      was = Focus(@"b");
      Space();
      Turn(0.15);
      NSRect mid = TestRectIn(gRoot, V(@"b"));
      BOOL moving = [gRoot isAnimatingLayout], with = NSEqualRects(mid, TestRectIn(gRoot, RingIn(gRoot)));
      Expect("a layout that moves in steps: the ring goes along", moving && !NSEqualRects(mid, was) && with);
      Turn(0.6);
      Expect("...to the end", ![gRoot isAnimatingLayout] && Drawn(V(@"b"), was));
      [gWin close];
#endif
    }
  printf("%s\n", gFail ? "FOCUSRINGFOLLOWS FAIL" : "FOCUSRINGFOLLOWS OK");
  return gFail ? 1 : 0;
}
