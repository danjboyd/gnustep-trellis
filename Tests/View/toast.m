/* <toast> (roles; headless):
   - it takes no space; -show puts it up over its window in a child
     window, bottom centre (the fallback's placement), with its text;
   - -showWithText: changes the text; one outlet serves every message;
   - a click on its undo button sends the action, then it goes;
   - it goes after its timeout, on -hide, and when its view leaves the
     window (a swap in place);
   - only buttons go inside.
   Prints TOAST OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRToast.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, strong) TRToast *undoToast;
@property (nonatomic) int undone;
@end
@implementation Owner
- (void)undoMove:(id)sender { (void)sender; self.undone++; }
@end

static void Turn(double s)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: s];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSString *TextOf(TRToast *t)
{
  NSView *l = [TRLoader viewWithIdentifier: @"tr-toast-text" inView: t.contentBox];
  return [l isKindOfClass: [NSTextField class]] ? [(NSTextField *)l stringValue] : nil;
}

static NSString *const kDoc =
  @"<column>\n"
  @"  <label id=\"body\" no-outlet=\"yes\">Body</label>\n"
  @"  <toast id=\"undoToast\" text=\"Moved to FYI\" timeout=\"0\">\n"
  @"    <button id=\"undo\" no-outlet=\"yes\" kind=\"undo\" action=\"undoMove:\">Undo</button>\n"
  @"  </toast>\n"
  @"</column>";

int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      Owner *owner = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: kDoc name: @"t.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: &err] : nil;
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      TRToast *t = owner.undoToast;
      {
        /* The pack's toast-button kind reaches the toast's buttons. */
        TRRolePack *tp = [TRRolePack packWithComponentsString:
          @"<components roles-version=\"1\"><kind element=\"toast-button\" name=\"undo\">-tr-bordered: no</kind></components>"
                                                         name: @"toast pack" error: NULL];
        [TRRolePack registerPack: tp forTheme: [TRRolePack activeThemeName]];
        TRBoxView *tb = [TRLoader loadDocument: [TRMarkupDocument documentWithString: kDoc name: @"t2.trellis" error: NULL]
                                         owner: [Owner new] options: nil error: &err];
        NSButton *u = (NSButton *)[TRLoader viewWithIdentifier: @"undo" inView: tb];
        Expect("toast-button kind: the pack's directives reach the toast's undo button", u != nil && ![u isBordered]);
        [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      }
      Expect("<toast> is a TRToast outlet with its text, not shown", [t isKindOfClass: [TRToast class]]
             && [TextOf(t) isEqualToString: @"Moved to FYI"] && !t.shown);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 500, 300)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 500, 300)];
      [box layoutTrellis];
      NSView *body = [TRLoader viewWithIdentifier: @"body" inView: box];
      Expect("it takes no space", NSHeight([body frame]) < 40 && NSWidth([t frame]) == 0);
      [w orderFront: nil];
      [t show];
      Turn(0.05);
      /* The content on screen, in the window frame's units: GNUstep's
         -contentRectForFrameRect: gives a size in points at a scale factor. */
      NSRect pr = [w convertRectToScreen: [[w contentView] convertRect: [[w contentView] bounds] toView: nil]], tf = t.screenFrame;
      Expect("-show: over the window, bottom centre", t.shown && NSWidth(tf) > 20
             && fabs(NSMidX(tf) - NSMidX(pr)) < 1.5 && NSMinY(tf) >= NSMinY(pr) && NSMinY(tf) - NSMinY(pr) < 40);
#ifdef GNUSTEP
      Expect("on GNUstep the toast is inside the window (no see-through child window)",
             [t.contentBox window] == w && [[w childWindows] count] == 0);
#endif
      [t showWithText: @"Marked done"];
      Expect("-showWithText: changes the text", [TextOf(t) isEqualToString: @"Marked done"] && t.shown);
      NSButton *undo = (NSButton *)[TRLoader viewWithIdentifier: @"undo" inView: box];
      Expect("its button is found from the document's root", [undo isKindOfClass: [NSButton class]]);
      [undo performClick: nil];
      Expect("a click on undo sends the action, then the toast goes", owner.undone == 1 && !t.shown);
      t.timeout = 0.2;
      [t show];
      Expect("shown again", t.shown);
      Turn(0.5);
      Expect("it goes after its timeout", !t.shown);
      t.timeout = 0;
      [t show];
      [t hide];
      Expect("-hide", !t.shown);
      [t show];
      TRMarkupDocument *d2 = [TRMarkupDocument documentWithString: kDoc name: @"t.trellis" error: NULL];
      TRBoxView *b2 = [TRLoader replaceBox: box withDocument: d2 owner: owner options: nil error: &err];
      Expect("a swap takes the old toast down; the outlet is the new one", b2 != nil && !t.shown && owner.undoToast != t);
      [w close];
      TRMarkupDocument *bad = [TRMarkupDocument documentWithString: @"<column><toast><label>x</label></toast></column>"
                                                              name: @"b.trellis" error: NULL];
      NSError *e2 = nil;
      Expect("only buttons go inside", [TRLoader loadDocument: bad owner: nil options: nil error: &e2] == nil
             && [[e2 localizedDescription] rangeOfString: @"holds <button>s"].location != NSNotFound);
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "TOAST FAIL" : "TOAST OK");
  return gFail ? 1 : 0;
}
