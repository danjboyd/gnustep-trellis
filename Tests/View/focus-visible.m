/* The focus ring is for the keyboard (headless, real clicks and keys;
   GNUstep only: Cocoa draws its own rings): a click that moves the focus
   (to a segmented control, a slider), or whose action does (a button's:
   gnustep-gui gives a clicked button no focus itself), shows none; Tab and
   Shift-Tab show it, and an arrow in a clicked control does; the next
   click that moves the focus hides it, one that doesn't leaves it. Code
   that moves the focus between events changes neither. A flat button,
   which draws its own, does the same. Prints FOCUSVISIBLE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

NSView *TRFocusRingTarget(NSWindow *w);

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Turn(NSTimeInterval s)
{
  NSDate *u = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([u timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e != nil) [NSApp sendEvent: e];
      [NSApp updateWindows];
    }
}

static NSWindow *gWin;

@interface Own : NSObject
{
@public
  __weak NSView *next;
}
@end
@implementation Own
- (void)go:(id)s { (void)s; if (next) [gWin makeFirstResponder: next]; }
@end

static void Click(NSView *v)
{
  NSPoint p = [v convertPoint: NSMakePoint(MIN(8, NSMidX([v bounds])), NSMidY([v bounds])) toView: nil];
  NSTimeInterval t = [[NSProcessInfo processInfo] systemUptime];
  for (int up = 0; up < 2; up++)
    [NSApp postEvent: [NSEvent mouseEventWithType: up ? NSLeftMouseUp : NSLeftMouseDown location: p modifierFlags: 0 timestamp: t
                                     windowNumber: [[v window] windowNumber] context: nil eventNumber: 1 clickCount: 1 pressure: 1] atStart: NO];
  Turn(0.1);
}

static void Key(unichar c, NSUInteger mods)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  for (int up = 0; up < 2; up++)
    [NSApp postEvent: [NSEvent keyEventWithType: up ? NSKeyUp : NSKeyDown location: NSZeroPoint modifierFlags: mods
                                      timestamp: [[NSProcessInfo processInfo] systemUptime] windowNumber: [gWin windowNumber]
                                        context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0] atStart: NO];
  Turn(0.1);
}

static NSData *Look(NSView *v)
{
  [v display];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: [v bounds]];
  [v cacheDisplayInRect: [v bounds] toBitmapImageRep: rep];
  return [NSData dataWithBytes: [rep bitmapData] length: [rep bytesPerRow] * [rep pixelsHigh]];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      Own *own = [Own new];
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 12px; gap: 10px\"><button no-outlet=\"yes\" id=\"go\" action=\"go:\">Go</button>"
        @"<segmented no-outlet=\"yes\" id=\"s\" items=\"One, Two, Three\"/><button no-outlet=\"yes\" id=\"a\">First</button>"
        @"<button no-outlet=\"yes\" id=\"f\" kind=\"flat\">Flat</button><button no-outlet=\"yes\" id=\"b\">Second</button>"
        @"<slider no-outlet=\"yes\" id=\"r\" min=\"0\" max=\"10\"/></column>" name: @"visible" error: NULL] owner: own error: NULL];
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 220) styleMask: NSTitledWindowMask
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: root];
      [root layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Turn(0.1);
#define V(i) [TRLoader viewWithIdentifier: @i inView: root]
#define RING TRFocusRingTarget(gWin)
      NSView *go = V("go"), *a = V("a"), *b = V("b"), *f = V("f"), *s = V("s"), *r = V("r");
#define IS(v, ring) ([gWin firstResponder] == (v) && RING == (ring))
      Expect("the window is key", [gWin isKeyWindow]);
      NSData *flat = Look(f);
      Click(s);
      Expect("a click on a segmented control focuses it, without a ring", IS(s, nil));
      Key('\t', 0);
      Expect("Tab goes on, with a ring", IS(a, a));
      own->next = nil;
      Click(go);
      Expect("a click that leaves the focus leaves the ring", IS(a, a));
      Click(r);
      Expect("a click elsewhere that moves it hides the ring", IS(r, nil));
      Key(NSBackTabCharacter, NSShiftKeyMask);
      Expect("Shift-Tab shows it too", IS(b, b));

      own->next = a;
      Click(go);
      Expect("a button's action that moves the focus, sent by a click: none", IS(a, nil));
      [gWin makeFirstResponder: go];
      Turn(0.05);
      Expect("code that moves it later shows none", IS(go, nil));
      Key(' ', 0);
      Expect("...the same action, sent by Space: a ring", IS(a, a));
      [gWin makeFirstResponder: b];
      Expect("...which code that moves it later keeps", IS(b, b));

      own->next = f;
      Click(go);
      Expect("a flat button focused by a click draws no ring either", [gWin firstResponder] == f && [Look(f) isEqual: flat]);
      Click(s);
      Key('\t', 0);
      Key('\t', 0);
      Expect("...and one reached by Tab does", [gWin firstResponder] == f && ![Look(f) isEqual: flat]);

      Click(s);
      Key('x', 0);
      Expect("a key that moves nothing shows none", IS(s, nil));
      Key(NSRightArrowFunctionKey, 0);
      Expect("an arrow in a clicked control does", IS(s, s));
      [gWin close];
      printf("%s\n", gFail ? "FOCUSVISIBLE FAIL" : "FOCUSVISIBLE OK");
    }
  return gFail ? 1 : 0;
}
