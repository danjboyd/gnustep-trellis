/* A focus ring on flat and styled buttons (headless; Card Table: a
   <button> with its own background and corners showed no focus under
   Adwaita, the theme's ring being drawn by the -drawWithFrame: the flat
   cell replaces):
   - focused, a styled button and a flat one draw a ring at their edge;
   - on an accent-coloured button the ring is in its text colour (an
     accent ring was blue on blue: cardtable, a real GNOME session);
   - outline: none turns it off;
   - focus moved away, the ring goes.
   GNUstep only (Cocoa draws its own ring, from the cell's mask, with
   Full Keyboard Access on). Prints FOCUSRING OK. */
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

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

/* How far the button's edge band (1pt in from its frame, avoiding the
   corners) is from what it was: mean colour distance. */
static NSBitmapImageRep *Snap(TRBoxView *root)
{
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  return rep;
}

static CGFloat EdgeChange(TRBoxView *root, NSView *v, NSBitmapImageRep *a, NSBitmapImageRep *b)
{
  NSRect r = TestRectIn(root, v);
  CGFloat k = [a pixelsWide] / NSWidth([root bounds]), sum = 0;
  int n = 0;
  for (CGFloat x = NSMinX(r) + 10; x < NSMaxX(r) - 10; x += 1)
    for (int side = 0; side < 2; side++)
      {
        CGFloat y = side ? NSMinY(r) + 1 : NSMaxY(r) - 1.5;
        NSInteger px = (NSInteger)(x * k), py = (NSInteger)(y * k);
        if (![root isFlipped]) py = [a pixelsHigh] - 1 - py;
#ifdef GNUSTEP
        NSColor *ca = [[a colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        NSColor *cb = [[b colorAtX: px y: py] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
        NSColor *ca = [[a colorAtX: px y: py] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
        NSColor *cb = [[b colorAtX: px y: py] colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
        sum += fabs([ca redComponent] - [cb redComponent]) + fabs([ca greenComponent] - [cb greenComponent])
               + fabs([ca blueComponent] - [cb blueComponent]);
        n++;
      }
  return n ? sum / n : 0;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column style=\"flex-grow: 1; background-color: #ffffff; padding: 20px; gap: 12px\">"
        @"<button id=\"styled\" no-outlet=\"yes\" style=\"background-color: #e8e8e8; border-radius: 8px; padding: 6px 16px; color: #000000\">Shuffle the deck</button>"
        @"<button id=\"flat\" no-outlet=\"yes\" bordered=\"no\" style=\"color: #000000\">Deal another hand</button>"
        @"<button id=\"quiet\" no-outlet=\"yes\" style=\"background-color: #e8e8e8; border-radius: 8px; padding: 6px 16px; color: #000000; outline: none\">No ring here</button>"
        @"<button id=\"accent\" no-outlet=\"yes\" style=\"background-color: AccentColor; border-radius: 6px; padding: 6px 16px; color: #ffffff\">Accept</button>"
        @"<field id=\"elsewhere\" no-outlet=\"yes\"/>"
        @"</column>" name: @"focus.trellis" error: &err] owner: nil options: nil error: &err];
      if (root == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 360, 300) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 360, 300)];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
#ifdef GNUSTEP
      NSView *elsewhere = [TRLoader viewWithIdentifier: @"elsewhere" inView: root];
      [w makeFirstResponder: elsewhere];
      NSBitmapImageRep *base = Snap(root);
      NSMutableString *seen = [NSMutableString string];
      for (NSString *ident in @[ @"styled", @"flat", @"quiet", @"accent" ])
        {
          NSView *b = [TRLoader viewWithIdentifier: ident inView: root];
          BOOL took = [w makeFirstResponder: b];
          NSBitmapImageRep *on = Snap(root);
          CGFloat d = EdgeChange(root, b, base, on);
          [seen appendFormat: @" %@ %.3f%@", ident, d, took ? @"" : @" (refused focus)"];
          if ([ident isEqual: @"quiet"])
            Expect("outline: none: focused, no ring", took && d < 0.02);
          else
            Expect([[NSString stringWithFormat: @"focused, %@ %@ button draws a ring at its edge", [ident hasPrefix: @"a"] ? @"an" : @"a", ident] UTF8String], took && d > 0.15);
        }
      [w makeFirstResponder: elsewhere];
      NSView *styled = [TRLoader viewWithIdentifier: @"styled" inView: root];
      Expect("focus moved away, the ring goes", EdgeChange(root, styled, base, Snap(root)) < 0.02);
      printf("     edge change:%s\n", [seen UTF8String]);
#endif
      [w close];
    }
  printf("%s\n", gFail ? "FOCUSRING FAIL" : "FOCUSRING OK");
  return gFail ? 1 : 0;
}
