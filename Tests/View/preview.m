/* <preview> (headless; cardtable and deployment's Quick Look): a panel over
   its window with no buttons of its own; it takes no space where it's
   written; the keyboard starts on it; nothing focused: Left/Right page,
   Return opens, Space and Escape close; a button focused: Space presses
   it, the arrows still page; a text field focused: keys are the field's
   but Escape; closing restores the focus and tells the owner once;
   setContent: swaps in place. Prints PREVIEW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPreview.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Frame units per point: at a scale factor GNUstep's window frames are
   device pixels (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Owner : NSObject
@property (nonatomic, strong) TRPreview *look;
@property (nonatomic, strong) NSTextField *mainField, *reply;
@property (nonatomic) int opened, previous, next, allowed, closed;
@end
@implementation Owner
- (void)openCard:(id)s { self.opened++; }
- (void)previousCard:(id)s { self.previous++; }
- (void)nextCard:(id)s { self.next++; }
- (void)allow:(id)s { self.allowed++; }
- (void)trellisPreviewDidClose:(TRPreview *)p { self.closed++; }
@end

static void Key(NSWindow *w, NSString *chars)
{
  NSEvent *e = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                            windowNumber: [w windowNumber] context: nil characters: chars
             charactersIgnoringModifiers: chars isARepeat: NO keyCode: 0];
  [w sendEvent: e];
}

static NSView *Focused(NSWindow *w)
{
  NSResponder *r = [w firstResponder];
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) return (NSView *)[(NSText *)r delegate];
  return [r isKindOfClass: [NSView class]] ? (NSView *)r : nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><field id=\"mainField\" style=\"width: 200px\"/>"
        @"<preview id=\"look\" hint=\"Left · Right · Space close · Return Open\" action-open=\"openCard:\""
        @" action-previous=\"previousCard:\" action-next=\"nextCard:\" width=\"640\">"
        @"<label no-outlet=\"yes\">Parser</label>"
        @"<button id=\"allowB\" no-outlet=\"yes\" action=\"allow:\">Allow</button>"
        @"<field id=\"reply\" style=\"width: 300px\"/>"
        @"</preview></column>" name: @"p.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: o options: nil error: &err];
      if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 600) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 900, 600)];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      [w makeFirstResponder: o.mainField];
      Expect("<preview> is a TRPreview outlet that takes no space", [o.look isKindOfClass: [TRPreview class]]
             && NSWidth([o.look frame]) == 0 && !o.look.shown);

      [o.look showInWindow: w];
      NSWindow *p = [o.reply window];
      Expect("shown: its own panel over the window, 640 wide, the keyboard on the preview itself (nothing focused)",
             o.look.shown && p != nil && p != w && [p isVisible] && fabs(NSWidth([p frame]) / K(p) - 640) < 1 && Focused(p) == nil);
      Key(p, [NSString stringWithFormat: @"%C", (unichar)NSRightArrowFunctionKey]);
      Key(p, [NSString stringWithFormat: @"%C", (unichar)NSLeftArrowFunctionKey]);
      Key(p, @"\r");
      Expect("nothing focused: Right and Left page, Return opens", o.next == 1 && o.previous == 1 && o.opened == 1 && o.look.shown);

      NSView *allow = [TRLoader viewWithIdentifier: @"allowB" inView: o.look.contentBox];
      [p makeFirstResponder: allow];
      Key(p, [NSString stringWithFormat: @"%C", (unichar)NSRightArrowFunctionKey]);
      Expect("a button focused: the arrows still page", o.next == 2 && o.look.shown);

      [p makeFirstResponder: o.reply];
      Key(p, @"\r");
      Key(p, @" ");
      Expect("a text field focused: Return and Space are the field's (no open, no close)", o.opened == 1 && o.look.shown);

      TRBoxView *next = [TRBoxView boxWithStyle: @"flex-direction: column"];
      NSTextField *nl = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];
      [nl setStringValue: @"AFE audit"];
      [nl setIdentifier: @"nextTitle"];
      [next addSubview: nl];
      [o.look setContent: next];
      Expect("setContent: swaps the content in place, still shown",
             o.look.shown && [TRLoader viewWithIdentifier: @"nextTitle" inView: o.look.contentBox] != nil
             && [TRLoader viewWithIdentifier: @"allowB" inView: o.look.contentBox] == nil);

      Key(p, @"\e");
      Expect("Escape closes it, the owner told once, the window's focus back where it was",
             !o.look.shown && o.closed == 1 && ![p isVisible] && Focused(w) == o.mainField);

      [o.look showInWindow: w];
      NSWindow *p2 = [[o.look.contentBox window] isKindOfClass: [NSPanel class]] ? [o.look.contentBox window] : nil;
      Key(p2, @" ");
      Expect("nothing focused: Space closes", !o.look.shown && o.closed == 2);
      [w close];
    }
  printf("%s\n", gFail ? "PREVIEW FAIL" : "PREVIEW OK");
  return gFail ? 1 : 0;
}
