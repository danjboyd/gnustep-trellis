/* A closed <popup> opens on Up and Down (password-manager: libs-gui moved
   the hidden menu's highlight, so the arrows seemed dead). In a window, by
   key events, TRSCALE sets GSScaleFactor:
   - Up, Down and Space open it with the current item highlighted, change
     nothing and send nothing;
   - Escape closes it without a change;
   - open, the arrows pass over a separator and a disabled item, and Return
     chooses, once;
   - an empty or disabled popup stays closed.
   Prints POPUPARROWS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0, gSent = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, strong) NSPopUpButton *pick, *none;
@end
@implementation Owner
- (void)picked:(id)s { (void)s; gSent++; }
@end

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

static void Press(NSWindow *w, unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                             windowNumber: [w windowNumber] context: nil characters: s
              charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
  for (int i = 0; i < 3; i++)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
}
static NSMenuView *Menu(NSPopUpButton *p) { return (NSMenuView *)[[p menu] menuRepresentation]; }
static BOOL Open(NSPopUpButton *p) { return [[Menu(p) window] isVisible]; }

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
      NSError *err = nil;
      Owner *o = [Owner new];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 12px\"><popup id=\"pick\" action=\"picked:\"/><popup id=\"none\"/></column>"
                                                            name: @"arrows.trellis" error: &err];
      TRBoxView *root = d ? [TRLoader loadDocument: d owner: o options: nil error: &err] : nil;
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(100, 200, 260, 160) styleMask: NSWindowStyleMaskTitled
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      NSPopUpButton *p = o.pick;
      [p addItemsWithTitles: @[ @"One", @"Two", @"Three" ]];
      [[p menu] addItem: [NSMenuItem separatorItem]];
      [p addItemsWithTitles: @[ @"Off", @"Six" ]];
      [[p menu] setAutoenablesItems: NO];
      [[p itemAtIndex: 4] setEnabled: NO];
      [p selectItemAtIndex: 1];
      [root layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      Press(w, 0xf746);   /* let the window settle: a key nothing takes */

      unichar opens[3] = { NSUpArrowFunctionKey, NSDownArrowFunctionKey, ' ' };
      NSString *names[3] = { @"Up", @"Down", @"Space" };
      for (int i = 0; i < 3; i++)
        {
          [w makeFirstResponder: p];
          Expect([NSString stringWithFormat: @"%@: closed before", names[i]], !Open(p));
          Press(w, opens[i]);
          Expect([NSString stringWithFormat: @"%@ opens it, on the current item", names[i]], Open(p) && [Menu(p) highlightedItemIndex] == 1);
          Expect([NSString stringWithFormat: @"%@ changes nothing", names[i]], [p indexOfSelectedItem] == 1 && gSent == 0);
          Press(w, 0x1b);
          Expect([NSString stringWithFormat: @"%@: Escape closes it without a change", names[i]], !Open(p) && [p indexOfSelectedItem] == 1 && gSent == 0);
        }

      Press(w, NSDownArrowFunctionKey);
      Press(w, NSDownArrowFunctionKey);
      Press(w, NSDownArrowFunctionKey);
      Expect(@"open, Down passes over a separator and a disabled item", Open(p) && [Menu(p) highlightedItemIndex] == 5);
      Press(w, '\r');
      Expect(@"Return chooses it, once, and closes", !Open(p) && [p indexOfSelectedItem] == 5 && gSent == 1);
      Press(w, NSUpArrowFunctionKey);
      Expect(@"opened again, it starts on the new item", Open(p) && [Menu(p) highlightedItemIndex] == 5);
      Press(w, NSUpArrowFunctionKey);
      Press(w, 0x1b);
      Expect(@"moved and escaped: still the same item", !Open(p) && [p indexOfSelectedItem] == 5 && gSent == 1);

      [w makeFirstResponder: o.none];
      Press(w, NSDownArrowFunctionKey);
      Expect(@"an empty popup stays closed", !Open(o.none));
      [w makeFirstResponder: p];
      [p setEnabled: NO];
      [p keyDown: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                               windowNumber: [w windowNumber] context: nil characters: @"\uf701"
                charactersIgnoringModifiers: @"\uf701" isARepeat: NO keyCode: 0]];
      Expect(@"a disabled popup stays closed", !Open(p));
      [w close];
      printf(gFail ? "POPUPARROWS FAIL\n" : "POPUPARROWS OK\n");
    }
  return gFail ? 1 : 0;
}
