/* The focus ring follows changes no event caused, and survives a press
   from the keyboard (password-manager; GNUstep only: Cocoa draws its own
   rings):
   - a completion delivered on the main thread (no key, no click) hides
     the focused button and focuses another: the ring moves to it, and
     nothing of it stays over the hidden one (it waited for the next key
     or click: TRUpdateFocusRing ran only on NSWindowDidUpdate);
   - the same with only the hiding, from code: the ring goes;
   - Return (or -performClick:) on a focused button draws it pressed and
     back, over the ring above it (a button drawn to its edges, as
     Cromatica's): the ring is drawn again after, not
     lost until Tab went away and back.
   - an opaque view inside the focused box, reaching its edges, that
     redraws itself (Mail's message view): the ring over it is drawn
     again after it (mail-client).
   The window's pixels are read back after the run loop has drawn what
   was marked. Prints FOCUSQUIET OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A snapshot at one pixel per point (nearest), so the checks read the
   same pixels at any scale factor (a 1pt ring is 2 pixels at 2x). */
static NSBitmapImageRep *Grab(NSView *v)
{
  NSRect b = [v bounds];
  NSBitmapImageRep *rep = [v bitmapImageRepForCachingDisplayInRect: b];
  [v cacheDisplayInRect: b toBitmapImageRep: rep];
  NSInteger w = (NSInteger)ceil(NSWidth(b)), h = (NSInteger)ceil(NSHeight(b));
  if ([rep pixelsWide] <= w || w <= 0 || h <= 0) return rep;
  CGFloat sx = (CGFloat)[rep pixelsWide] / w, sy = (CGFloat)[rep pixelsHigh] / h;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
                                                               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                              colorSpaceName: NSCalibratedRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
  NSUInteger px[5];
  for (NSInteger y = 0; y < h; y++)
    for (NSInteger x = 0; x < w; x++)
      {
        px[0] = px[1] = px[2] = 0; px[3] = 255;
        [rep getPixel: px atX: (NSInteger)((x + 0.5) * sx) y: (NSInteger)((y + 0.5) * sy)];
        if ([rep samplesPerPixel] < 4) px[3] = 255;
        [out setPixel: px atX: x y: y];
      }
  return out;
}

#ifdef GNUSTEP
NSView *TRFocusRingTarget(NSWindow *w);

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

/* A button drawn to its edges, as a theme's can be (Cromatica's), where
   the ring overlaps it. */
@interface EdgeCell : NSButtonCell
@end
@implementation EdgeCell
- (void)drawWithFrame:(NSRect)f inView:(NSView *)v
{
  (void)v;
  [([self isHighlighted] ? [NSColor darkGrayColor] : [NSColor lightGrayColor]) set];
  NSRectFill(f);
}
@end

/* A view that draws itself, opaque, to the edges of the focused box
   (Mail's message view): its own redraw covered the ring over it. */
@interface Opaque : NSView
@property (nonatomic) int draws;
@end
@implementation Opaque
- (BOOL)isOpaque { return YES; }
- (void)drawRect:(NSRect)r { (void)r; self.draws++; [[NSColor whiteColor] set]; NSRectFill([self bounds]); }
@end

@interface Owner : NSObject
@property (nonatomic, strong) id b1, b2, b3, pane, web;
@property (nonatomic) int pressed;
@end
@implementation Owner
- (void)press:(id)s { (void)s; self.pressed++; }
/* As a background completion arrives: on the main thread, no event. */
- (void)completion:(id)arg
{
  (void)arg;
  [self.b1 setHidden: YES];
  [[self.b1 window] makeFirstResponder: self.b2];
}
- (void)hideOnly:(id)arg { (void)arg; [self.b2 setHidden: YES]; }
@end

static void Turn(void)
{
  for (int i = 0; i < 4; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
}

static NSBitmapImageRep *Pixels(NSView *root)
{
  NSBitmapImageRep *rep = Grab(root);
  return rep;
}

/* The ring is the accent at 0.6 over the button: bluer than grey. */
static BOOL Ring(NSBitmapImageRep *rep, NSView *root, NSView *v)
{
  NSRect f = TestRectIn(root, v);
  NSPoint p = NSMakePoint(NSMinX(f) + 1, NSMidY(f));
  NSInteger x = (NSInteger)p.x, y = (NSInteger)([root isFlipped] ? p.y : NSHeight([root bounds]) - p.y);
  NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return c && [c blueComponent] - [c redComponent] > 0.15;
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      NSError *err = nil;
      Owner *o = [Owner new];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 16px; gap: 12px; align-items: stretch; background-color: #ffffff\">"
        @"<button id=\"b1\" action=\"press:\">First</button>"
        @"<button id=\"b2\" action=\"press:\">Second</button>"
        @"<button id=\"b3\" action=\"press:\">Third</button>"
        @"<column id=\"pane\" style=\"height: 40px; padding: 0; align-items: stretch\"><opaque-view id=\"web\" style=\"flex: 1\"/></column>"
        @"</column>" name: @"q.trellis" error: &err];
      TRElementRegistry *reg = [TRElementRegistry new];
      [reg registerElement: @"opaque-view" props: @{} acceptsChildren: NO
                   factory: ^NSView *(TRElementContext *c, NSError **e) {
                     (void)c; (void)e;
                     return [[Opaque alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
                   } error: NULL];
      TRLoadOptions *lo = [TRLoadOptions new];
      lo.registry = reg;
      TRBoxView *root = [TRLoader loadDocument: d owner: o options: lo error: &err];
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 300, 200)];
      [root layoutTrellis];
      [w orderFront: nil];
      [w makeFirstResponder: o.b1];
      [w update];
      [w display];
      Turn();
      Expect("set up: the ring is on the first button", TRFocusRingTarget(w) == o.b1 && Ring(Pixels(root), root, o.b1));

      [o performSelectorOnMainThread: @selector(completion:) withObject: nil waitUntilDone: NO];
      Turn();
      NSBitmapImageRep *rep = Pixels(root);
      printf("     after the completion: ring on %s\n", TRFocusRingTarget(w) == o.b2 ? "b2" : TRFocusRingTarget(w) == o.b1 ? "b1" : "none");
      Expect("a completion with no event hides the focused button and focuses another: the ring moves to it",
             TRFocusRingTarget(w) == o.b2 && Ring(rep, root, o.b2));

      [w update];   /* the ring on b2 either way, for the next check */
      [o performSelectorOnMainThread: @selector(hideOnly:) withObject: nil waitUntilDone: NO];
      Turn();
      Expect("...hiding the focused button from code, with no event: the ring goes", TRFocusRingTarget(w) != o.b2);

      EdgeCell *ec = [[EdgeCell alloc] initTextCell: @"Third"];
      [ec setTarget: o]; [ec setAction: @selector(press:)];
      [o.b3 setCell: ec];
      [o.b3 setNeedsDisplay: YES];
      [w makeFirstResponder: o.b3];
      [w update];
      [w display];
      Turn();
      BOOL before = Ring(Pixels(root), root, o.b3);
      int n = o.pressed;
      [o.b3 performClick: nil];
      Turn();
      BOOL after = Ring(Pixels(root), root, o.b3);
      printf("     press: ring before %d, after %d; first responder still the button: %d\n", before, after, [w firstResponder] == o.b3);
      Expect("a press from the keyboard sends the action", o.pressed == n + 1);
      Expect("...and the ring is drawn again after the button's pressed drawing", before && after);

      /* A focusable box whose opaque child reaches its edges. */
      TRBoxView *pane = o.pane;
      [pane tr_setClickTarget: nil handler: ^{}];
      Opaque *web = o.web;
      [w makeFirstResponder: pane];
      [w update];
      [w display];
      Turn();
      BOOL shown = TRFocusRingTarget(w) == pane && Ring(Pixels(root), root, pane);
      int d0 = web.draws;
      [web setNeedsDisplay: YES];   /* it repaints on its own */
      [w displayIfNeeded];
      Turn();
      BOOL kept = Ring(Pixels(root), root, pane);
      printf("     opaque child: ring before %d, after its own redraw %d (it drew %d times)\n", shown, kept, web.draws - d0);
      Expect("an opaque child redrawn on its own doesn't cover the focused box's ring", shown && kept && web.draws > d0);
#else
      printf("     (Cocoa draws its own focus rings)\n");
#endif
      printf(gFail ? "FOCUSQUIET FAIL\n" : "FOCUSQUIET OK\n");
    }
  return gFail ? 1 : 0;
}
