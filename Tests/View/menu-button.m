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
- (void)notWorth:(id)sender { self.notWorth++; self.lastArg = [sender representedObject]; }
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
