/* <button kind="menu"> (headless; aimanager-next, an ask's ⋯): a pull-down
   whose <item>s are commands with their own action= (and arg=),
   <separator/>s between groups, enabled="no" kept; errors for action= on
   the button, other children, and no items. Prints MENUBUTTON OK. */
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

@interface Owner : NSObject
@property (nonatomic) int notWorth, snoozed;
@property (nonatomic, copy) NSString *lastArg;
@end
@implementation Owner
- (void)notWorth:(id)sender { self.notWorth++; self.lastArg = [sender tr_actionArgument]; }
- (void)snooze:(id)sender { self.snoozed++; self.lastArg = [sender representedObject]; }
@end

static NSString *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  if (d == nil) return [err localizedDescription];
  TRBoxView *b = [TRLoader loadDocument: d owner: [Owner new] options: nil error: &err];
  return b ? nil : [err localizedDescription] ?: @"";
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<row><button id=\"more\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" a11y-label=\"More\">"
        @"<item action=\"notWorth:\" arg=\"ask-7\">Not worth my attention</item>"
        @"<separator/>"
        @"<item action=\"snooze:\" arg=\"1h\">Snooze for an hour</item>"
        @"<item enabled=\"no\">Archived</item>"
        @"</button></row>" name: @"m.trellis" error: &err];
      TRBoxView *b = [TRLoader loadDocument: d owner: o options: nil error: &err];
      if (b == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSPopUpButton *mb = (NSPopUpButton *)[TRLoader viewWithIdentifier: @"more" inView: b];
      Expect("a menu button is a pull-down", [mb isKindOfClass: [NSPopUpButton class]] && [mb pullsDown]);
      NSMenu *m = [mb menu];
      Expect("...its items: the title slot, two commands, a separator, a disabled one",
             [m numberOfItems] == 5 && [[m itemAtIndex: 2] isSeparatorItem]
             && [[[m itemAtIndex: 1] title] isEqualToString: @"Not worth my attention"]
             && ![[m itemAtIndex: 4] isEnabled] && [[m itemAtIndex: 3] isEnabled]);
      [m performActionForItemAtIndex: 3];
      Expect("choosing an item sends its action to the owner, its arg as the sender's represented object",
             o.snoozed == 1 && o.notWorth == 0 && [o.lastArg isEqualToString: @"1h"]);
      [m performActionForItemAtIndex: 1];
      Expect("...and as tr_actionArgument, the name a button's arg= has (one action serves both)",
             o.notWorth == 1 && [o.lastArg isEqualToString: @"ask-7"]);
      o.notWorth = 0;
      /* aimanager-next's ask pane header at 400pt: an icon-only menu
         button is icon-sized, not its widest item's, so Close stays in. */
      TRMarkupDocument *h = [TRMarkupDocument documentWithString:
        @"<column><row style=\"gap: 8px; align-items: center; padding: 8px\"><label>sample-scada</label><spacer/>"
        @"<button id=\"askmenu\" no-outlet=\"yes\" kind=\"menu\" icon=\"more\" a11y-label=\"More\"><item action=\"notWorth:\" arg=\"7\">Not worth my attention…</item></button>"
        @"<button id=\"close\" no-outlet=\"yes\">Close</button></row></column>" name: @"h.trellis" error: &err];
      TRBoxView *hb = [TRLoader loadDocument: h owner: o options: nil error: &err];
      [hb setFrame: NSMakeRect(0, 0, 400, 60)];
      [hb layoutTrellis];
      NSView *am = [TRLoader viewWithIdentifier: @"askmenu" inView: hb], *cl = [TRLoader viewWithIdentifier: @"close" inView: hb];
      NSRect amr = [hb convertRect: [am bounds] fromView: am], clr = [hb convertRect: [cl bounds] fromView: cl];
      printf("     icon menu button %.0f wide; Close ends at %.0f of 400\n", NSWidth(amr), NSMaxX(clr));
      Expect("an icon-only menu button is icon-sized (not its widest item), and Close stays in at 400pt",
             NSWidth(amr) <= 48 && NSMaxX(clr) <= 400 && NSMaxX(amr) <= NSMinX(clr));
      Expect("...flat, with no title and no arrow, as an icon button",
             [[(NSPopUpButton *)am cell] arrowPosition] == NSPopUpNoArrow && [[(NSPopUpButton *)am cell] imagePosition] == NSImageOnly
             && ![(NSPopUpButton *)am isBordered] && NSWidth(amr) >= 16);
#ifdef GNUSTEP   /* TRMenuButton's keyboard is GNUstep-only (Cocoa's works already) */
      /* The keyboard: Space opens; Down skips the hidden title slot and the
         separator; disabled items aren't reached; Return chooses and closes. */
      NSWindow *kw = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 60) styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      [kw setReleasedWhenClosed: NO];
      [kw setContentView: b];
      [b setFrame: NSMakeRect(0, 0, 300, 60)];
      [b layoutTrellis];
      [kw orderFront: nil];
      NSEvent *(^key)(unichar) = ^NSEvent *(unichar k) {
        NSString *ch = [NSString stringWithCharacters: &k length: 1];
        return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                            windowNumber: [kw windowNumber] context: nil characters: ch
             charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
      };
      o.notWorth = 0; o.snoozed = 0;
      [mb keyDown: key(' ')];
      NSMenuView *mv = (NSMenuView *)[[mb menu] menuRepresentation];
      BOOL opened = [[mv window] isVisible];
      NSInteger first = [mv highlightedItemIndex];
      [mb keyDown: key(NSDownArrowFunctionKey)];
      NSInteger second = [mv highlightedItemIndex];
      [mb keyDown: key(NSDownArrowFunctionKey)];
      NSInteger third = [mv highlightedItemIndex];
      [mb keyDown: key(NSUpArrowFunctionKey)];
      [mb keyDown: key(NSUpArrowFunctionKey)];
      [mb keyDown: key(NSCarriageReturnCharacter)];
      printf("     keyboard: opened %d on %ld, Down -> %ld, %ld\n", opened, (long)first, (long)second, (long)third);
      Expect("keyboard: Space opens on the first item (not the title slot); Down skips the separator, stops before a disabled one; Up, Return chooses and closes",
             opened && first == 1 && second == 3 && third == 3 && o.notWorth == 1 && ![[mv window] isVisible]);
      [kw close];
#endif
      Expect("action= on the menu button itself is an error",
             [LoadError(@"<row><button kind=\"menu\" action=\"x:\"><item>A</item></button></row>") rangeOfString: @"put action= on its <item>s"].location != NSNotFound);
      Expect("...as is another child",
             [LoadError(@"<row><button kind=\"menu\"><label>A</label></button></row>") rangeOfString: @"holds <item>s"].location != NSNotFound);
      Expect("...and no items",
             [LoadError(@"<row><button kind=\"menu\">More</button></row>") rangeOfString: @"has no <item>s"].location != NSNotFound);
    }
  printf("%s\n", gFail ? "MENUBUTTON FAIL" : "MENUBUTTON OK");
  return gFail ? 1 : 0;
}
