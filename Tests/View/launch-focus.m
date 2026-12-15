/* What has keyboard focus when a window first becomes key (GNUstep,
   headless; aimanager-next): the first editable text field if there is
   one, else nothing, not the first button (which came up with a focus
   ring); Tab from nothing goes to the first control. An app's own
   initialFirstResponder is kept. Prints LAUNCHFOCUS OK. */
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

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static NSWindow *Show(NSString *src, TRBoxView **rootOut)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"f.trellis" error: &err];
  TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
  if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskBorderless
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  [root setFrame: NSMakeRect(0, 0, 400, 200)];
  [root layoutTrellis];
  [w makeKeyAndOrderFront: nil];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
  if (rootOut) *rootOut = root;
  return w;
}

/* The view that has focus: a field being edited reports its field editor. */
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
#ifdef GNUSTEP
      TRBoxView *r1 = nil;
      NSWindow *w1 = Show(@"<column><button id=\"side\" no-outlet=\"yes\" kind=\"flat\">Today</button>"
                          @"<button id=\"other\" no-outlet=\"yes\">Agents</button></column>", &r1);
      NSView *side = [TRLoader viewWithIdentifier: @"side" inView: r1];
      Expect("buttons only: nothing has focus when the window first becomes key (no ring on the first button)",
             [w1 isKeyWindow] && Focused(w1) == nil);
      [w1 selectNextKeyView: nil];
      Expect("...and Tab from there goes to the first button", Focused(w1) == side);
      [w1 close];

      TRBoxView *r2 = nil;
      NSWindow *w2 = Show(@"<column><button id=\"side2\" no-outlet=\"yes\" kind=\"flat\">Today</button>"
                          @"<field id=\"find\" no-outlet=\"yes\" style=\"width: 200px\"/></column>", &r2);
      NSView *find = [TRLoader viewWithIdentifier: @"find" inView: r2];
      Expect("with a text field: the field has focus, not the button before it", Focused(w2) == find);
      [w2 close];

      /* The app's own choice stands. */
      NSError *err = nil;
      TRMarkupDocument *d3 = [TRMarkupDocument documentWithString:
        @"<column><field id=\"a\" no-outlet=\"yes\" style=\"width: 200px\"/><button id=\"b\" no-outlet=\"yes\">Go</button></column>"
        name: @"g.trellis" error: &err];
      TRBoxView *r3 = [TRLoader loadDocument: d3 owner: nil options: nil error: &err];
      KeyWindow *w3 = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 200) styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w3 setReleasedWhenClosed: NO];
      NSView *bb = [TRLoader viewWithIdentifier: @"b" inView: r3];
      [w3 setInitialFirstResponder: bb];
      [w3 setContentView: r3];
      [r3 setFrame: NSMakeRect(0, 0, 400, 200)];
      [r3 layoutTrellis];
      [w3 makeKeyAndOrderFront: nil];
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.2]];
      Expect("an app's own initialFirstResponder is kept", [w3 initialFirstResponder] == bb);
      [w3 close];
#else
      Expect("GNUstep only (AppKit picks the initial focus itself)", YES);
#endif
    }
  printf("%s\n", gFail ? "LAUNCHFOCUS FAIL" : "LAUNCHFOCUS OK");
  return gFail ? 1 : 0;
}
