/* Where the keyboard is when a <dialog> opens (password-manager: a dialog
   without a text field opened with the keyboard nowhere). GNUstep,
   headless, TRSCALE sets GSScaleFactor:
   - with a primary button: on it, and Space presses it;
   - without one (Cancel beside a destructive button): on the first button
     in key-view order;
   - a disabled primary is passed over;
   - with a text field: in the field, as before;
   - a button the app chose as the panel's initial first responder stays;
   - shown again after another button was pressed: on the primary again.
   Prints DIALOGFOCUS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

#ifdef GNUSTEP
@interface Owner : NSObject
@property (nonatomic, strong) id d;
@property (nonatomic, copy) NSString *said;
@property (nonatomic, weak) NSPanel *panel;
@property (nonatomic, copy) NSString *wants;   /* what the app focuses itself */
@property (nonatomic, copy) NSString *off;     /* a button it has disabled */
@end
@implementation Owner
- (void)go:(id)s { (void)s; self.said = @"go"; }
- (void)no:(id)s { (void)s; self.said = @"no"; }
- (void)willShow:(NSNotification *)n
{
  self.panel = [n userInfo][TRDialogPanelKey];
  if (self.off) [(NSButton *)[TRLoader viewWithIdentifier: self.off inView: (TRBoxView *)[self.panel contentView]] setEnabled: NO];
  if (self.wants) [self.panel setInitialFirstResponder: [TRLoader viewWithIdentifier: self.wants inView: (TRBoxView *)[self.panel contentView]]];
}
@end

static NSString *Focused(NSWindow *w)
{
  id r = [w firstResponder];
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) r = [(NSText *)r delegate];
  return [r isKindOfClass: [NSView class]] ? ([r identifier] ?: @"?") : @"nowhere";
}
static void Turn(void)
{
  for (int i = 0; i < 4; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}
static void Press(NSWindow *w, NSString *s)
{
  NSEvent *e = [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                            windowNumber: [w windowNumber] context: nil characters: s
             charactersIgnoringModifiers: s isARepeat: NO keyCode: 0];
  if (![w performKeyEquivalent: e]) [w sendEvent: e];
  Turn();
}

static NSMutableArray *gKeep;
static Owner *Open(NSString *inside, NSString *wants, NSString *off, NSWindow *behind)
{
  Owner *o = [Owner new];
  o.wants = wants;
  o.off = off;
  [gKeep addObject: o];
  [[NSNotificationCenter defaultCenter] addObserver: o selector: @selector(willShow:) name: TRDialogWillShowNotification object: behind];
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
      [NSString stringWithFormat: @"<column><dialog id=\"d\" title=\"Question\">%@</dialog></column>", inside]
                                                                             name: @"focus.trellis" error: &err]
                                      owner: o options: nil error: &err];
  if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  [gKeep addObject: root];
  [(TRDialog *)o.d beginForWindow: behind completion: nil];
  Turn();
  return o;
}
static void Shut(Owner *o)
{
  [[NSNotificationCenter defaultCenter] removeObserver: o];
  if ([(TRDialog *)o.d isShown]) [(TRDialog *)o.d end];
  Turn();
}

#define NO_ @"<button id=\"no\" no-outlet=\"yes\" kind=\"secondary\" action=\"no:\">Cancel</button>"
#define GO @"<button id=\"go\" no-outlet=\"yes\" kind=\"primary\" action=\"go:\">Go</button>"
#endif

int main(void)
{
  @autoreleasepool
    {
      NSString *scale = [[NSProcessInfo processInfo] environment][@"TRSCALE"];
      if ([scale length])
        {
          NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
          NSMutableDictionary *args = [([ud volatileDomainForName: NSArgumentDomain] ?: @{}) mutableCopy];
          args[@"GSScaleFactor"] = scale;
          [ud removeVolatileDomainForName: NSArgumentDomain];
          [ud setVolatileDomain: args forName: NSArgumentDomain];
        }
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      gKeep = [NSMutableArray array];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(60, 60, 500, 360) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w orderFront: nil];

      Owner *o = Open(NO_ GO, nil, nil, w);
      Expect(@"with a primary button: on it", [Focused(o.panel) isEqual: @"go"]);
      Press(o.panel, @" ");
      Expect(@"Space presses it", [o.said isEqual: @"go"] && ![(TRDialog *)o.d isShown]);

      [(TRDialog *)o.d beginForWindow: w completion: nil];
      Turn();
      [o.panel makeFirstResponder: [TRLoader viewWithIdentifier: @"no" inView: (TRBoxView *)[o.panel contentView]]];
      Press(o.panel, @" ");
      Expect(@"(Cancel pressed from the keyboard)", [o.said isEqual: @"no"] && ![(TRDialog *)o.d isShown]);
      [(TRDialog *)o.d beginForWindow: w completion: nil];
      Turn();
      Expect(@"shown again: on the primary again", [Focused(o.panel) isEqual: @"go"]);
      Shut(o);

      o = Open(NO_ @"<button id=\"rm\" no-outlet=\"yes\" kind=\"destructive\" action=\"go:\">Delete</button>", nil, nil, w);
      Expect(@"without a primary: on the first button, not the destructive one", [Focused(o.panel) isEqual: @"no"]);
      Shut(o);

      o = Open(NO_ @"<button id=\"go\" no-outlet=\"yes\" kind=\"primary\" action=\"go:\">Go</button>", nil, @"go", w);
      Expect(@"a disabled primary is passed over", [Focused(o.panel) isEqual: @"no"]);
      Shut(o);

      o = Open(@"<field id=\"name\" no-outlet=\"yes\"/>" NO_ GO, nil, nil, w);
      Expect(@"with a text field: in the field", [Focused(o.panel) isEqual: @"name"]);
      Shut(o);

      o = Open(NO_ GO, @"no", nil, w);
      Expect(@"what the app chose stays", [Focused(o.panel) isEqual: @"no"]);
      Shut(o);
      [w close];
#else
      Expect(@"(Cocoa: Full Keyboard Access decides)", YES);
#endif
      printf(gFail ? "DIALOGFOCUS FAIL\n" : "DIALOGFOCUS OK\n");
    }
  return gFail ? 1 : 0;
}
