/* TRPaneSheet (aimanager-next spec 1, Daniel #13430): a sheet over one
   pane. It covers the pane only (the side panel still takes clicks),
   inset by the pack's --tr-sheet-inset and filling a narrow pane; the
   pane behind is dimmed and stays dimmed when it redraws; clicks on it
   reach the sheet, not the pane; focus goes into the sheet and can't land
   in the pane; Escape and a click outside ask the delegate, which may
   refuse; content is replaced in place; the sheet follows the pane when
   the window resizes; it opens and closes animated from a card and ends
   shown or gone. Prints PANESHEET OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPaneSheet.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}
static void Turn(double seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  do [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
  while ([until timeIntervalSinceNow] > 0);
}
static NSView *Find(NSView *v, NSString *ident)
{
  if ([[v identifier] isEqualToString: ident]) return v;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, ident); if (f) return f; }
  return nil;
}
/* The mean brightness of a rect of the window (content view coords). */
static CGFloat Brightness(NSWindow *w, NSRect r)
{
  NSView *cv = [w contentView];
  [w display];
  NSBitmapImageRep *rep = [cv bitmapImageRepForCachingDisplayInRect: r];
  [cv cacheDisplayInRect: r toBitmapImageRep: rep];
  double sum = 0; long n = 0;
  for (NSInteger y = 0; y < [rep pixelsHigh]; y++)
    for (NSInteger x = 0; x < [rep pixelsWide]; x++)
      {
        NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        sum += ([c redComponent] + [c greenComponent] + [c blueComponent]) / 3; n++;
      }
  return n ? sum / n : 0;
}

@interface Delegate : NSObject <TRPaneSheetDelegate>
{
@public
  BOOL allow;
  int asked, closed;
}
@end
@implementation Delegate
- (BOOL)paneSheetShouldClose:(TRPaneSheet *)s { asked++; return allow; }
- (void)paneSheetDidClose:(TRPaneSheet *)s { closed++; }
@end

static TRBoxView *Content(NSString *title)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column style=\"background-color: #ffffff; padding: 12px; gap: 8px\"><label>%@</label>"
    @"<field id=\"sheet-field\" no-outlet=\"yes\" placeholder=\"Notes\"/></column>", title] name: @"sheet.trellis" error: &err];
  return d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      /* The fill width from the pack (a token), so the wide and narrow
         cases don't depend on the screen's size or scale. */
      TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\"><theme-tokens>--tr-sheet-fill-below: 400px;</theme-tokens></components>", (long)TRRolesVersion]
                                                    name: @"sheet" error: &err];
      [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<row style=\"width: 100%; height: 100%\">"
        @"<column id=\"side\" style=\"width: 180px; background-color: #e0e0e0; padding: 8px\"><button id=\"side-button\" no-outlet=\"yes\">Side</button></column>"
        @"<column id=\"table\" style=\"flex-grow: 1; background-color: #f0f0f0; padding: 16px; gap: 12px\">"
        @"<box id=\"card\" data-key=\"card-12\" style=\"width: 160px; height: 120px; background-color: #3366cc\"/>"
        @"<button id=\"pane-button\" no-outlet=\"yes\">In the pane</button>"
        @"<label id=\"live\">Live text</label></column></row>"
                                                       name: @"panes.trellis" error: &err];
      TRBoxView *root = d ? [TRLoader loadDocument: d owner: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\nPANESHEET FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(40, 40, 900, 560)
                                                styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setContentView: root];
      [w makeKeyAndOrderFront: nil];
      Turn(0.1); [root layoutTrellis]; Turn(0.1);
      NSView *pane = Find(root, @"table"), *card = Find(root, @"card"), *side = Find(root, @"side-button");
      NSView *live = Find(root, @"live");
      NSRect paneInRoot = [root convertRect: [pane bounds] fromView: pane];
      NSRect probe = NSMakeRect(NSMaxX(paneInRoot) - 14, NSMidY(paneInRoot), 8, 8);   /* inside the inset */
      CGFloat before = Brightness(w, probe);

      Delegate *del = [Delegate new];
      TRPaneSheet *sheet = [[TRPaneSheet alloc] initWithContent: Content(@"Parser")];
      sheet.delegate = del;
      [sheet showOverView: pane fromView: card animated: NO];
      Turn(0.05);
      NSRect sheetInRoot = [root convertRect: [sheet bounds] fromView: sheet];
      NSRect cf = sheet.contentFrame;
      printf("     pane %s, sheet %s, content %s (pane coords)\n", [NSStringFromRect(paneInRoot) UTF8String],
             [NSStringFromRect(sheetInRoot) UTF8String], [NSStringFromRect(cf) UTF8String]);
      Expect("shown over the pane, and only the pane", sheet.isShown && NSEqualRects(NSIntegralRect(sheetInRoot), NSIntegralRect(paneInRoot))
             && [TRPaneSheet sheetOverView: pane] == sheet);
      printf("     pane width %.0f (fill below 400 from the pack)\n", NSWidth(paneInRoot));
      Expect("the content is inset 24px in a wide pane (the pack's fill width)", fabs(NSMinX(cf) - 24) < 0.5 && fabs(NSWidth(cf) - (NSWidth(paneInRoot) - 48)) < 0.5);

      CGFloat dim = Brightness(w, probe);
      printf("     brightness in the pane: %.3f before, %.3f under the sheet\n", before, dim);
      Expect("the pane behind is dimmed", dim < before - 0.15);
      [(NSTextField *)live setStringValue: @"Live text, changed while the sheet is up"];
      [live setNeedsDisplay: YES];
      [pane setNeedsDisplay: YES];
      Turn(0.05);
      NSRect liveInRoot = [root convertRect: [live bounds] fromView: live];
      NSRect liveProbe = NSMakeRect(NSMaxX(liveInRoot) - 20, NSMinY(liveInRoot), 16, NSHeight(liveInRoot));
      CGFloat liveDim = Brightness(w, liveProbe);
      CGFloat dimAfter = Brightness(w, probe);
      printf("     after the pane redrew: probe %.3f, live text area %.3f\n", dimAfter, liveDim);
      Expect("...and stays dimmed after it redraws", dimAfter < before - 0.15);

      NSPoint inPane = [root convertPoint: NSMakePoint(NSMaxX(paneInRoot) - 10, NSMidY(paneInRoot)) toView: [root superview]];
      NSView *hitPane = [[w contentView] hitTest: [[w contentView] convertPoint: NSMakePoint(NSMaxX(paneInRoot) - 10, NSMidY(paneInRoot)) fromView: root]];
      NSRect sideInRoot = [root convertRect: [side bounds] fromView: side];
      NSView *hitSide = [[w contentView] hitTest: [[w contentView] convertPoint: NSMakePoint(NSMidX(sideInRoot), NSMidY(sideInRoot)) fromView: root]];
      (void)inPane;
      printf("     hit in the dimmed pane: %s; on the side button: %s\n", [NSStringFromClass([hitPane class]) UTF8String],
             [NSStringFromClass([hitSide class]) UTF8String]);
      Expect("a click in the dimmed pane reaches the sheet, not the pane", hitPane == sheet);
      Expect("the side panel still takes clicks", hitSide != nil && (hitSide == side || [hitSide isDescendantOf: side]));

      NSView *field = Find(sheet, @"sheet-field");
      NSResponder *fr = [w firstResponder];
      BOOL inSheet = [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: sheet];
      printf("     first responder: %s (in the sheet %d)\n", [NSStringFromClass([fr class]) UTF8String], inSheet);
      Expect("focus goes into the sheet", inSheet || fr == sheet);
      [w makeFirstResponder: Find(root, @"pane-button")];
      [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: w];
      fr = [w firstResponder];
      Expect("focus can't land in the dimmed pane", !([fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: pane]));
      (void)field;

      NSEvent *esc = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                  windowNumber: [w windowNumber] context: nil characters: @"\x1b"
                   charactersIgnoringModifiers: @"\x1b" isARepeat: NO keyCode: 9];
      del->allow = NO;
      [sheet keyDown: esc];
      Expect("Escape asks the delegate, which may refuse", del->asked == 1 && sheet.isShown);
      [sheet mouseDown: [NSEvent mouseEventWithType: NSLeftMouseDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                       windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
      Expect("a click on the dimmed pane asks too", del->asked == 2 && sheet.isShown);

      TRBoxView *next = Content(@"Next card");
      NSView *old = sheet.content;
      [sheet replaceContent: next forward: YES animated: NO];
      Turn(0.05);
      Expect("replaced in place: the new content where the old was", sheet.content == next && [next superview] == sheet
             && [old superview] == nil && fabs(NSMinX([next frame]) - NSMinX(cf)) < 0.01 && fabs(NSMinY([next frame]) - NSMinY(cf)) < 0.01
             && fabs(NSWidth([next frame]) - NSWidth(cf)) < 0.01 && fabs(NSHeight([next frame]) - NSHeight(cf)) < 0.01);

      [w setContentSize: NSMakeSize(1000, 600)];
      [root layoutTrellis];
      Turn(0.1);
      NSRect pane2 = [root convertRect: [pane bounds] fromView: pane], sheet2 = [root convertRect: [sheet bounds] fromView: sheet];
      printf("     after a resize: pane %s, sheet %s\n", [NSStringFromRect(pane2) UTF8String], [NSStringFromRect(sheet2) UTF8String]);
      Expect("the sheet follows the pane when the window resizes", NSEqualRects(NSIntegralRect(pane2), NSIntegralRect(sheet2)));

      del->allow = YES;
      [sheet keyDown: esc];
      Turn(0.4);
      Expect("allowed: Escape closes it, animated back to the card, and it's gone", !sheet.isShown && [sheet superview] == nil
             && del->closed == 1 && [TRPaneSheet sheetOverView: pane] == nil && ![card isHidden]);

      /* Animated open, and a narrow pane filled. */
      [w setContentSize: NSMakeSize(540, 500)];
      [root layoutTrellis];
      Turn(0.1);
      TRPaneSheet *s2 = [[TRPaneSheet alloc] initWithContent: Content(@"Narrow")];
      [s2 showOverView: pane fromView: card animated: YES];
      Turn(0.45);
      NSRect cf2 = s2.contentFrame;
      printf("     narrow pane %.0f wide: content %s; shown %d hidden %d\n", NSWidth([pane bounds]), [NSStringFromRect(cf2) UTF8String],
             s2.isShown, [s2.content isHidden]);
      Expect("a pane narrower than the pack's fill width is filled", NSEqualRects(cf2, [pane bounds]));
      Expect("opened animated from the card, the content shown at the end", s2.isShown && ![s2.content isHidden] && ![card isHidden]);
      [s2 closeAnimated: NO];
      Expect("closed without animation at once", !s2.isShown && [s2 superview] == nil);

      printf("%s\n", gFail ? "PANESHEET FAIL" : "PANESHEET OK");
      return gFail ? 1 : 0;
    }
}
