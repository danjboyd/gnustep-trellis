/* Bindings (TRLoadOptions.dataContext, headless):
   - bind= on labels (text), check boxes (state), progress (value) from
     key paths; format= through a registered formatter; a missing key or
     nil renders empty; bind-hidden= and "!path";
   - changes to the model (KVO) update the views and re-lay them out;
   - <virtual items=> lists an array, rows bind to their item, a changed
     array reloads; template= naming a component builds rows from it with
     props from each item;
   - inside a component: bind reads props, then the registry's context
     provider (Mail AI's mail-list rows from its query);
   - slot children bind to the using document's context;
   - format= naming no formatter is a load error.
   Prints BINDING OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Thread : NSObject
@property (nonatomic, copy) NSString *subject;
@property (nonatomic) BOOL unread;
@property (nonatomic) NSInteger count;
@property (nonatomic) double progress;
@end
@implementation Thread
@end

@interface Model : NSObject
@property (nonatomic, strong) Thread *thread;
@property (nonatomic, copy) NSArray *threads;
@property (nonatomic, copy) NSString *who;
@end
@implementation Model
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static NSString *Text(NSView *r, NSString *i) { return [(NSTextField *)Find(r, i) stringValue]; }

static TRElementRegistry *Registry(void)
{
  TRElementRegistry *r = [TRElementRegistry new];
  [r registerFormatter: ^id(id v) { NSInteger n = [v integerValue]; return n == 1 ? @"1 unread" : [NSString stringWithFormat: @"%ld unread", (long)n]; }
               forName: @"count-unread"];
  NSError *err = nil;
  BOOL ok = [r registerComponentsFromString:
    @"<components>\n"
    @"  <component name=\"mail-row\"><prop name=\"subject\" type=\"string\"/><prop name=\"from\" type=\"string\"/>\n"
    @"    <row><label id=\"row-from\">{from}</label><label id=\"row-subject\">{subject}</label></row></component>\n"
    @"  <component name=\"mail-list\"><prop name=\"title\" type=\"string\"/><prop name=\"query\" type=\"string\"/>\n"
    @"    <column><label id=\"list-title\" bind=\"title\"/><label id=\"list-count\" bind=\"rows.@count\"/>\n"
    @"      <virtual id=\"list-rows\" items=\"rows\" template=\"mail-row\" style=\"height: 200px\"/>\n"
    @"      <slot/></column></component>\n"
    @"</components>\n" name: @"lib" error: &err];
  if (!ok) printf("     lib: %s\n", [[err localizedDescription] UTF8String]);
  [r setContextProvider: ^id(TRElementContext *ctx) {
       NSString *q = ctx.props[@"query"];
       NSMutableArray *rows = [NSMutableArray array];
       for (int i = 0; i < 3; i++)
         [rows addObject: @{@"from": [NSString stringWithFormat: @"Sender %d", i],
                            @"subject": [NSString stringWithFormat: @"%@ #%d", q, i]}];
       return @{@"rows": rows};
     } forComponent: @"mail-list"];
  return r;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *r = Registry();
      Model *m = [Model new];
      m.thread = [Thread new];
      m.thread.subject = @"Seed swap";
      m.thread.count = 3;
      m.thread.unread = YES;
      m.thread.progress = 0.25;
      Thread *t1 = [Thread new]; t1.subject = @"First";
      Thread *t2 = [Thread new]; t2.subject = @"Second";
      m.threads = @[t1, t2];
      m.who = @"Ada";
      NSString *src =
        @"<column>\n"
        @"  <row id=\"head\" no-outlet=\"yes\" style=\"gap: 4px\">\n"
        @"    <label id=\"subject\" no-outlet=\"yes\" bind=\"thread.subject\"/>\n"
        @"    <label id=\"count\" no-outlet=\"yes\" bind=\"thread.count\" format=\"count-unread\"/>\n"
        @"    <label id=\"dot\" no-outlet=\"yes\" bind-hidden=\"!thread.unread\">*</label>\n"
        @"    <label id=\"missing\" no-outlet=\"yes\" bind=\"thread.nothingHere\">placeholder</label>\n"
        @"  </row>\n"
        @"  <checkbox id=\"unread\" no-outlet=\"yes\" title=\"Unread\" bind=\"thread.unread\"/>\n"
        @"  <progress id=\"prog\" no-outlet=\"yes\" bind=\"thread.progress\" max=\"1\"/>\n"
        @"  <virtual id=\"list\" no-outlet=\"yes\" items=\"threads\" style=\"height: 120px\">\n"
        @"    <template id=\"t\"><row><label bind=\"subject\"/></row></template>\n"
        @"  </virtual>\n"
        @"  <mail-list id=\"ml\" no-outlet=\"yes\" title=\"Kim on the AFE\" query=\"from:kim\">\n"
        @"    <label id=\"slotted\" no-outlet=\"yes\" bind=\"who\"/>\n"
        @"  </mail-list>\n"
        @"</column>\n";
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"b.trellis" error: &err];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = r;
      o.dataContext = m;
      TRBoxView *box = [TRLoader loadDocument: doc owner: nil options: o error: &err];
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 700)
                                                styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 500, 700)];
      [box layoutTrellis];

      /* 1. Initial values. */
      Expect("bind= sets a label's text", [Text(box, @"subject") isEqual: @"Seed swap"]);
      Expect("format= runs the registered formatter", [Text(box, @"count") isEqual: @"3 unread"]);
      Expect("a missing key renders empty", [Text(box, @"missing") isEqual: @""]);
      TRBoxView *head = (TRBoxView *)Find(box, @"head");
      Expect("bind-hidden=\"!path\" shows while true", ![head isSubviewHidden: Find(box, @"dot")]);
      Expect("bind= on a check box sets its state", [(NSButton *)Find(box, @"unread") state] == NSOnState);
      Expect("bind= on a progress indicator sets its value", fabs([(NSProgressIndicator *)Find(box, @"prog") doubleValue] - 0.25) < 1e-9);

      /* 2. Changes follow. */
      CGFloat w0 = NSWidth([Find(box, @"subject") frame]);
      m.thread.subject = @"Seed swap moved to Saturday, bring labelled packets";
      m.thread.count = 1;
      m.thread.unread = NO;
      Turn();
      Expect("a changed value updates the label", [Text(box, @"subject") hasPrefix: @"Seed swap moved"]);
      Expect("and re-lays it out (wider)", NSWidth([Find(box, @"subject") frame]) > w0);
      Expect("the formatter runs again", [Text(box, @"count") isEqual: @"1 unread"]);
      Expect("bind-hidden follows (hidden when unread is no)", [head isSubviewHidden: Find(box, @"dot")]);
      Expect("the check box follows", [(NSButton *)Find(box, @"unread") state] == NSOffState);
      Thread *nt = [Thread new]; nt.subject = @"A new thread object";
      m.thread = nt;
      Turn();
      Expect("replacing an object in the path updates too", [Text(box, @"subject") isEqual: @"A new thread object"]);

      /* 3. A bound list. */
      TRVirtualBox *vb = (TRVirtualBox *)Find(box, @"list");
      [vb updateVirtualContent];
      NSArray *rows = [vb visibleItemViews];
      NSTextField *r0 = [rows count] ? (NSTextField *)[[rows[0] subviews] firstObject] : nil;
      Expect("<virtual items=> lists the array (2 rows)", [vb.dataSource numberOfItemsInVirtualBox: vb] == 2 && [rows count] == 2);
      Expect("rows bind to their item", [[r0 stringValue] isEqual: @"First"]);
      Thread *t3 = [Thread new]; t3.subject = @"Third";
      m.threads = @[t1, t2, t3];
      Turn();
      [vb updateVirtualContent];
      Expect("a changed array reloads the list (3)", [vb.dataSource numberOfItemsInVirtualBox: vb] == 3);

      /* 4. A component with a context provider. */
      NSView *ml = Find(box, @"ml");
      Expect("inside a component, bind reads a prop", [Text(ml, @"list-title") isEqual: @"Kim on the AFE"]);
      Expect("and the provider's data (rows.@count = 3)", [Text(ml, @"list-count") isEqual: @"3"]);
      TRVirtualBox *lr = (TRVirtualBox *)Find(ml, @"list-rows");
      [lr updateVirtualContent];
      NSArray *crow = [lr visibleItemViews];
      NSView *firstRow = [crow count] ? crow[0] : nil;
      NSTextField *rs = firstRow ? (NSTextField *)Find(firstRow, @"row-subject") : nil;
      Expect("template= naming a component builds rows from it, props from each item",
             [lr.dataSource numberOfItemsInVirtualBox: lr] == 3 && [[rs stringValue] isEqual: @"from:kim #0"]);
      Expect("a slot child binds to the using document's context", [Text(box, @"slotted") isEqual: @"Ada"]);

      /* 5. Errors. */
      NSError *fe = nil;
      TRMarkupDocument *bd = [TRMarkupDocument documentWithString:
        @"<column>\n  <label bind=\"x\" format=\"nope\"/>\n</column>" name: @"f" error: NULL];
      Expect("format= naming no formatter is a load error",
             [TRLoader loadDocument: bd owner: nil options: o error: &fe] == nil
             && [[fe localizedDescription] rangeOfString: @"no formatter"].location != NSNotFound);
      [w close];
    }
  printf("%s\n", gFail ? "BINDING FAIL" : "BINDING OK");
  return gFail ? 1 : 0;
}
