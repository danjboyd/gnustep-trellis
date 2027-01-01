/* A name edited in a list's row while the items change (headless, 0.14.8):
   what's typed stays, and is for the item it was started on. If that has
   gone, nothing is sent. <table> with and without key=, <virtual items=>;
   items that can't be copied. Prints EDITROWS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TREditableLabel.h"
#import "TRVirtualBox.h"
#import "TRTableView.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

/* Doesn't copy, and is equal only to itself. */
@interface It : NSObject
@property (nonatomic, copy) NSString *key, *name;
@end
@implementation It
@end
static It *Item(NSString *key, NSString *name)
{
  It *t = [It new];
  t.key = key;
  t.name = name;
  return t;
}

/* The key of the row a view is in, as an app looks it up: by its index. */
static NSString *RowKey(NSView *v, NSArray *rows)
{
  for (NSView *u = v; u != nil; u = [u superview])
    {
      NSView *l = [[[u superview] superview] superview];
      if (![l isKindOfClass: [TRVirtualBox class]] || [(TRVirtualBox *)l documentView] != [u superview]) continue;
      NSInteger i = [(TRVirtualBox *)l indexOfItemView: u];
      return i == NSNotFound || i >= (NSInteger)[rows count] ? @"no row" : [(It *)rows[(NSUInteger)i] key];
    }
  return @"no row";
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@property (nonatomic, strong) NSMutableArray *log;
@end
@implementation Model
- (void)renamed:(id)s { [_log addObject: [NSString stringWithFormat: @"%@=%@", RowKey(s, _rows), [s stringValue]]]; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Model *gM;
static TREditableLabel *Find(NSView *v, NSString *text)
{
  if ([v isKindOfClass: [TREditableLabel class]] && [[(NSTextField *)v stringValue] isEqual: text]) return (TREditableLabel *)v;
  for (NSView *s in [v subviews]) { TREditableLabel *l = Find(s, text); if (l) return l; }
  return nil;
}
static void Key(NSString *c)
{
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
                                windowNumber: [gWin windowNumber] context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
}
static void Turn(void)
{
  [gRoot layoutTrellis];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
  [gRoot layoutTrellis];
}
static TRVirtualBox *List(void)
{
  NSView *v = [TRLoader viewWithIdentifier: @"v" inView: gRoot];
  return [v isKindOfClass: [TRTableView class]] ? [(TRTableView *)v bodyView] : (TRVirtualBox *)v;
}
static BOOL Load(NSString *markup, NSArray *rows)
{
  gM = [Model new];
  gM.log = [NSMutableArray array];
  gM.rows = rows;
  [NSApp setDelegate: (id)gM];   /* the end of the responder chain, where rows send */
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: markup name: @"e.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gM;
  gRoot = d ? [TRLoader loadDocument: d owner: gM options: o error: &err] : nil;
  if (gRoot == nil) { Expect([@"load: " stringByAppendingString: [err localizedDescription]], NO); return NO; }
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 200)];
  [gWin makeKeyAndOrderFront: nil];
  Turn();
  return YES;
}
static NSArray *Sixty(void)
{
  NSMutableArray *a = [NSMutableArray array];
  for (int i = 0; i < 60; i++) [a addObject: Item([NSString stringWithFormat: @"k%d", i], [NSString stringWithFormat: @"n%d", i])];
  return a;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 200) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      NSString *cell = @"<label bind=\"name\" editable=\"in-place\" action=\"renamed:\"/>";
      NSString *table = [NSString stringWithFormat: @"<column><table id=\"v\" no-outlet=\"yes\" items=\"rows\" key=\"key\" style=\"height: 200px\"><table-column id=\"a\" title=\"A\" width=\"flex\"><template>%@</template></table-column></table></column>", cell];
      NSArray *lists = @[
        @[ @"<table key=>", table ],
        @[ @"<table>", [table stringByReplacingOccurrencesOfString: @" key=\"key\"" withString: @""] ],
        @[ @"<virtual>", [NSString stringWithFormat: @"<column><virtual id=\"v\" no-outlet=\"yes\" items=\"rows\" estimated-size=\"30\" height=\"200\"><template id=\"t\"><row style=\"height: 30px\">%@</row></template></virtual></column>", cell] ] ];
      NSArray *cases = @[ @"nothing changes", @"the same items again", @"one added above", @"one removed above", @"the order reversed", @"a new name for it",
                          @"scrolled far away", @"scrolled away, then one added", @"its item removed", @"another object in its place" ];
      for (NSArray *list in lists)
        for (NSUInteger c = 0; c < [cases count]; c++)
          {
            if (!Load(list[1], Sixty())) continue;
            TREditableLabel *l = Find(gRoot, @"n2");
            [l beginEditingInPlace];
            Key(@"X"); Key(@"Y");
            NSMutableArray *a = [gM.rows mutableCopy];
            if (c == 6 || c == 7) { [List() scrollToItemAtIndex: 50 position: TRVirtualScrollPositionTop]; Turn(); }
            if (c == 2 || c == 7) [a insertObject: Item(@"new", @"new") atIndex: 0];
            if (c == 3) [a removeObjectAtIndex: 0];
            if (c == 4) a = [[[a reverseObjectEnumerator] allObjects] mutableCopy];
            if (c == 5) ((It *)a[2]).name = @"other";
            if (c == 8) [a removeObjectAtIndex: 2];
            if (c == 9) a[2] = Item(@"k2", @"n2");
            if (c != 0 && c != 6) gM.rows = a;
            Turn();
            /* A key names the item, whichever object has it. */
            BOOL gone = c == 8 || (c == 9 && list != lists[0]);
            BOOL still = [l isEditingInPlace];
            if (still) { Key(@"Z"); Key(@"\r"); }
            Turn();
            NSString *said = [gM.log componentsJoinedByString: @","];
            BOOL right = still == !gone && [said isEqual: gone ? @"" : @"k2=XYZ"];
            if (!right) printf("     editing %d, sent [%s]\n", still, [said UTF8String]);
            Expect([NSString stringWithFormat: @"%@, %@: %@", list[0], cases[c], gone ? @"the edit ends, nothing sent" : @"what was typed is for its item"], right);
            if (gone) Expect(list == lists[2] ? @"...and no row shows it" : @"...no row shows it, and the table has the keyboard",
                             Find(gRoot, @"XY") == nil && [gWin firstResponder] == (list == lists[2] ? (id)gWin : [TRLoader viewWithIdentifier: @"v" inView: gRoot]));
          }

      /* A new name while it's edited. */
      for (NSArray *list in lists)
        {
          if (!Load(list[1], Sixty())) continue;
          TREditableLabel *l = Find(gRoot, @"n2");
          [l beginEditingInPlace];
          Key(@"X");
          ((It *)gM.rows[2]).name = @"other";
          gM.rows = [gM.rows mutableCopy];
          Turn();
          Key(@"\e");
          Expect([NSString stringWithFormat: @"%@: Escape shows the new name", list[0]], ![l isEditingInPlace] && [[l stringValue] isEqual: @"other"] && [gM.log count] == 0);
          [l beginEditingInPlace];
          ((It *)gM.rows[2]).name = @"third";
          gM.rows = [gM.rows mutableCopy];
          Turn();
          Key(@"\r");
          Expect(@"...so does Return with nothing typed, and it sends nothing", ![l isEditingInPlace] && [[l stringValue] isEqual: @"third"] && [gM.log count] == 0);
          [l beginEditingInPlace];
          ((It *)gM.rows[2]).name = @"fourth";
          gM.rows = [gM.rows mutableCopy];
          Turn();
          [gWin makeFirstResponder: nil];
          Expect(@"...and leaving it", ![l isEditingInPlace] && [[l stringValue] isEqual: @"fourth"] && [gM.log count] == 0);
        }

      /* A <table> without key=: an item is its own key. */
      if (Load(lists[1][1], Sixty()))
        {
          TRTableView *t = (TRTableView *)[TRLoader viewWithIdentifier: @"v" inView: gRoot];
          It *third = gM.rows[2];
          [t clickRow: 2 count: 1];
          NSMutableArray *a = [gM.rows mutableCopy];
          [a insertObject: Item(@"new", @"n2") atIndex: 0];
          gM.rows = a;
          Turn();
          Expect(@"items that can't be copied: shown, selected, and followed", Find(gRoot, @"n3") != nil && t.selectedRow == 3 && t.selectedItem == third && t.selectedKey == third);
        }
      NSString *words = [lists[1][1] stringByReplacingOccurrencesOfString: @"bind=\"name\"" withString: @"bind=\"description\""];
      if (Load(words, @[ @"one", @"two", @"three" ]))
        {
          TRTableView *t = (TRTableView *)[TRLoader viewWithIdentifier: @"v" inView: gRoot];
          [t clickRow: 1 count: 1];
          gM.rows = @[ @"zero", @"one", [NSMutableString stringWithString: @"two"] ];
          Turn();
          Expect(@"...and equal ones are still the same one", t.selectedRow == 2);
        }
      [NSApp setDelegate: nil];
      [gWin close];
    }
  printf(gFail ? "EDITROWS FAIL (%d)\n" : "EDITROWS OK\n", gFail);
  return gFail != 0;
}
