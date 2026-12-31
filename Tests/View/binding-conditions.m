/* Conditions in yes/no bindings (0.22, headless): <if test=>,
   bind-hidden=, bind-enabled=, bind-class= and bind-state= follow every
   path a condition names, in a document, in an <each>, in a <virtual>'s
   rows and in a component; a broken one is a load error.
   Prints CONDITIONS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRVirtualBox.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
@property (nonatomic, copy) NSString *name, *kind;
@property (nonatomic) NSInteger unread;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic) NSInteger count;
@property (nonatomic, copy) NSString *kind, *to;
@property (nonatomic) BOOL sending;
@property (nonatomic, copy) NSArray *items;
@end
@implementation Model
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.01]];
}

static Item *MakeItem(NSString *name, NSString *kind, NSInteger unread)
{
  Item *i = [Item new];
  i.name = name; i.kind = kind; i.unread = unread;
  return i;
}

static BOOL Shows(NSView *v, NSString *text)
{
  if ([v isHidden]) return NO;
  if ([v isKindOfClass: [NSTextField class]] && [[(NSTextField *)v stringValue] isEqualToString: text]) return YES;
  for (NSView *s in [v subviews]) if (Shows(s, text)) return YES;
  return NO;
}

static NSView *Id(NSView *root, NSString *i) { return [TRLoader viewWithIdentifier: i inView: root]; }
static BOOL HasState(NSView *root, NSString *i, NSString *state)
{
  NSView *v = Id(root, i);
  return [[(TRBoxView *)[v superview] nodeForSubview: v] hasTrellisState: state];
}

static TRBoxView *Load(NSString *xml, id model, TRElementRegistry *reg, NSError **err)
{
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: xml name: @"t.trellis" error: err];
  if (doc == nil) return nil;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = model;
  if (reg) o.registry = reg;
  return [TRLoader loadDocument: doc owner: nil options: o error: err];
}

static void Refused(const char *what, NSString *xml, NSString *about)
{
  NSError *err = nil;
  TRBoxView *v = Load(xml, [Model new], nil, &err);
  NSString *said = [err localizedDescription];
  printf("     %s\n", [said UTF8String]);
  Expect(what, v == nil && [said rangeOfString: about].location != NSNotFound);
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Model *m = [Model new];
      m.count = 2;
      m.kind = @"card";
      m.items = @[ MakeItem(@"Ada", @"person", 0), MakeItem(@"Bob", @"person", 5), MakeItem(@"Hall", @"room", 9) ];
      NSError *err = nil;
      TRBoxView *root = Load(@"<column width=\"300\" height=\"400\">"
        @"<style>.many { width: 77px; } .few { width: 33px; }</style>"
        @"<if test=\"count &gt; 3 and kind != 'room'\"><label no-outlet=\"yes\">Many</label></if><else><label no-outlet=\"yes\">Few</label></else>"
        @"<label id=\"hid\" no-outlet=\"yes\" bind-hidden=\"count le 3 or kind = 'room'\">Shown</label>"
        @"<button id=\"send\" no-outlet=\"yes\" bind-enabled=\"to and not sending\">Send</button>"
        @"<label id=\"cls\" no-outlet=\"yes\" bind-class=\"many: count gt 3; few: count le 3\">Class</label>"
        @"<label id=\"st\" no-outlet=\"yes\" bind-state=\"odd: kind = 'a;b:c'; full: count ge 4\">State</label>"
        @"<column id=\"each\" no-outlet=\"yes\"><each items=\"items\" key=\"name\"><if test=\"unread > 3 and kind = 'person'\"><label bind=\"name\"/></if></each></column>"
        @"<virtual id=\"list\" template=\"r\" no-outlet=\"yes\" items=\"items\" height=\"100\" row-height=\"20\"><template id=\"r\"><row><label bind=\"name\" bind-hidden=\"unread lt 5\"/></row></template></virtual>"
        @"</column>", m, nil, &err);
      if (root == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      [root setFrame: NSMakeRect(0, 0, 300, 400)];
      [root layoutTrellis]; Turn(); [root layoutTrellis];
      NSView *hid = Id(root, @"hid"), *cls = Id(root, @"cls"), *each = Id(root, @"each"), *list = Id(root, @"list");
      NSButton *send = (NSButton *)Id(root, @"send");
      Expect("at load: <if>'s else", Shows(root, @"Few") && !Shows(root, @"Many"));
      Expect("...hidden, disabled, the class and no state", [hid isHidden] && ![send isEnabled] && NSWidth([cls frame]) == 33 && !HasState(root, @"st", @"full"));
      Expect("...each item of an <each> by its own values", !Shows(each, @"Ada") && Shows(each, @"Bob") && !Shows(each, @"Hall"));
      Expect("...and each row of a <virtual>", !Shows(list, @"Ada") && Shows(list, @"Bob") && Shows(list, @"Hall"));

      m.count = 4;
      Turn(); [root layoutTrellis];
      Expect("the first path changes: all of them follow", Shows(root, @"Many") && !Shows(root, @"Few") && ![hid isHidden]
             && NSWidth([cls frame]) == 77 && HasState(root, @"st", @"full"));
      m.kind = @"room";
      Turn(); [root layoutTrellis];
      Expect("the second path changes: they follow that too", Shows(root, @"Few") && [hid isHidden]);
      m.kind = @"a;b:c";
      Turn();
      Expect("text with ; and : in a list", HasState(root, @"st", @"odd") && HasState(root, @"st", @"full"));
      m.to = @"ada";
      Expect("to: enabled", [send isEnabled]);
      m.sending = YES;
      Expect("sending: disabled", ![send isEnabled]);
      m.sending = NO; m.to = @"";
      Expect("to empty: disabled", ![send isEnabled]);
      ((Item *)m.items[0]).unread = 6;
      Turn(); [root layoutTrellis]; Turn();
      Expect("one item's value changes: its <if> follows", Shows(each, @"Ada") && !Shows(each, @"Hall"));
      ((Item *)m.items[1]).kind = @"room";
      Turn(); [root layoutTrellis];
      Expect("...by its other path too", !Shows(each, @"Bob") && Shows(each, @"Ada"));

      /* In a component: its props, which are text. */
      TRElementRegistry *reg = [TRElementRegistry new];
      BOOL made = [reg registerComponentsFromString:
        @"<components><component name=\"x-badge\"><prop name=\"count\"/><prop name=\"tone\"/><row><label bind=\"count\" bind-hidden=\"count = 0 or tone = 'quiet'\"/></row></component></components>"
                                                  name: @"c.trellis" error: &err];
      TRBoxView *uses = made ? Load(@"<column width=\"200\" height=\"100\"><x-badge count=\"0\"/><x-badge count=\"7\"/><x-badge count=\"8\" tone=\"quiet\"/></column>", m, reg, &err) : nil;
      [uses setFrame: NSMakeRect(0, 0, 200, 100)];
      [uses layoutTrellis];
      if (uses == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      Expect("a component's props, as numbers and as text", uses && !Shows(uses, @"0") && Shows(uses, @"7") && !Shows(uses, @"8"));

      Refused("a broken bind-hidden= is a load error with the column", @"<column><label bind-hidden=\"count >\">x</label></column>", @"bind-hidden=: column 8:");
      Refused("...bind-enabled=", @"<column><button bind-enabled=\"to and\">x</button></column>", @"bind-enabled=: column 7:");
      Refused("...test=", @"<column><if test=\"count + 1 > 3\"><label>x</label></if></column>", @"test=\"count + 1 > 3\": column 7:");
      Refused("...in a list", @"<column><label bind-class=\"a: count; b: count gt\">x</label></column>", @"bind-class=: \"count gt\": column 9:");
      Refused("bind= still takes only a path", @"<column><label bind-tooltip=\"count > 3\">x</label></column>", @"use a key path");
      printf("CONDITIONS %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
