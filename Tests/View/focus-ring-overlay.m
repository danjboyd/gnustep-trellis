/* A focus ring where the theme draws none (headless; cardtable): with the
   keyboard on a bordered button, a segmented control, a slider or an
   action row, a ring (the accent, inside the edge) is laid over it, on
   top in its superview; a field and a flat button draw their own (no
   overlay); losing focus or the key window removes it. GNUstep only
   (Cocoa draws its own rings). Prints FOCUSOVERLAY OK. */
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
void TRUpdateFocusRing(NSWindow *w);

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

static BOOL AccentAt(NSBitmapImageRep *rep, NSView *root, NSPoint p)
{
  NSColor *acc = [TRColorFromCSS(@"AccentColor") colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  NSInteger x = (NSInteger)p.x, y = (NSInteger)([root isFlipped] ? p.y : NSHeight([root bounds]) - p.y);
  NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  /* The ring is the accent at 0.6 over whatever is under: bluer than it. */
  return c && acc && [c blueComponent] - [c redComponent] > 0.15 && [acc blueComponent] - [acc redComponent] > 0.15;
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 16px; gap: 12px; align-items: stretch; background-color: #ffffff\">"
        @"<field id=\"field\" no-outlet=\"yes\" value=\"A field\"/>"
        @"<segmented id=\"seg\" no-outlet=\"yes\"><item selected=\"yes\">One</item><item>Two</item></segmented>"
        @"<slider id=\"slide\" no-outlet=\"yes\" min=\"0\" max=\"10\"/>"
        @"<button id=\"btn\" no-outlet=\"yes\">Button</button>"
        @"<button id=\"flat\" no-outlet=\"yes\" bordered=\"no\">Flat</button>"
        @"<column id=\"row\" no-outlet=\"yes\" style=\"padding: 8px\"><label>A row that can be pressed</label></column>"
        @"</column>" name: @"f.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 420, 360) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 420, 360)];
      [root layoutTrellis];
      [(TRBoxView *)[TRLoader viewWithIdentifier: @"row" inView: root] tr_setClickTarget: nil handler: ^{}];
      [w orderFront: nil];
      for (NSString *ident in @[ @"seg", @"slide", @"btn", @"row" ])
        {
          NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
          [w makeFirstResponder: v];
          [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
          NSView *ring = nil;
          for (NSView *s in [[v superview] subviews]) if ([NSStringFromClass([s class]) isEqualToString: @"TRFocusRingView"]) ring = s;
          [root display];
          NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
          [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
          NSRect f = TestRectIn(root, v);
          BOOL drawn = AccentAt(rep, root, NSMakePoint(NSMinX(f) + 1, NSMidY(f)));
          char what[160];
          snprintf(what, sizeof what, "%s focused: a ring over it, on top in its superview, drawn in the accent", [ident UTF8String]);
          Expect(what, TRFocusRingTarget(w) == v && ring != nil && NSEqualRects([ring frame], [v frame])
                       && [[[v superview] subviews] lastObject] == ring && drawn);
        }
      for (NSString *ident in @[ @"field", @"flat" ])
        {
          NSView *v = [TRLoader viewWithIdentifier: ident inView: root];
          [w makeFirstResponder: v];
          [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
          char what[120];
          snprintf(what, sizeof what, "%s focused: no overlay (it draws its own)", [ident UTF8String]);
          Expect(what, TRFocusRingTarget(w) == nil);
        }
      NSView *btn = [TRLoader viewWithIdentifier: @"btn" inView: root];
      [w makeFirstResponder: btn];
      TRUpdateFocusRing(w);
      /* -hitTest: takes a point in the receiver's superview's coordinates. */
      NSPoint mid = [[root superview] convertPoint: NSMakePoint(NSMidX([btn bounds]), NSMidY([btn bounds])) fromView: btn];
      NSView *hit = [root hitTest: mid];
      Expect("the ring takes no clicks (the button under it does)", TRFocusRingTarget(w) == btn && (hit == btn || [hit isDescendantOf: btn]));
      [w makeFirstResponder: nil];
      TRUpdateFocusRing(w);
      BOOL gone = TRFocusRingTarget(w) == nil;
      for (NSView *s in [[btn superview] subviews]) if ([NSStringFromClass([s class]) isEqualToString: @"TRFocusRingView"]) gone = NO;
      Expect("focus leaves: the ring goes", gone);
      [w close];
#else
      printf("     (Cocoa draws its own focus rings: nothing to check)\n");
#endif
    }
  printf("%s\n", gFail ? "FOCUSOVERLAY FAIL" : "FOCUSOVERLAY OK");
  return gFail ? 1 : 0;
}
