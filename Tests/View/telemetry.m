/* Telemetry (TRLoadOptions.interactionObserver, headless):
   - actions: the owner still gets the action (sender, arg=), and the
     observer is told: element id, document id, action, arg; also from
     inside a component;
   - focus moving to a field with an id (checked on window update);
   - scrolling: one event per turn per scroll view, with the offset;
   - elements in a scroll view appearing and disappearing;
   - no observer: controls keep their own target and action.
   Prints TELEMETRY OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>   /* sel_isEqual: AppKit.h does not bring it in on macOS */
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import "TRInteraction.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface FocusWindow : NSWindow
@end
@implementation FocusWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Owner : NSObject <TRInteractionObserver>
@property (nonatomic, strong) NSMutableArray<TRInteraction *> *events;
@property (nonatomic, copy) NSString *lastArg;
@property (nonatomic) int archived;
@end
@implementation Owner
- (void)trellisInteraction:(TRInteraction *)i { [self.events addObject: i]; }
- (void)archive:(id)sender { self.archived++; self.lastArg = [sender tr_actionArgument]; }
- (NSArray *)kind:(NSString *)k
{
  return [self.events filteredArrayUsingPredicate: [NSPredicate predicateWithFormat: @"kind == %@", k]];
}
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      TRElementRegistry *reg = [TRElementRegistry new];
      [reg registerComponentsFromString:
        @"<components><component name=\"card\"><prop name=\"what\" type=\"string\"/>\n"
        @"  <row><button id=\"card-archive\" title=\"Archive {what}\" action=\"archive:\" arg=\"{what}\"/></row>\n"
        @"</component></components>" name: @"lib" error: NULL];
      NSMutableString *rows = [NSMutableString string];
      for (int i = 0; i < 30; i++) [rows appendFormat: @"<label id=\"row-%02d\" no-outlet=\"yes\" style=\"height: 20px\">Row %d</label>", i, i];
      NSString *src = [NSString stringWithFormat:
        @"<column style=\"gap: 4px\">\n"
        @"  <button id=\"archive\" no-outlet=\"yes\" title=\"Archive\" action=\"archive:\" arg=\"thread-7\"/>\n"
        @"  <field id=\"search\" no-outlet=\"yes\" placeholder=\"Search\"/>\n"
        @"  <card id=\"c\" no-outlet=\"yes\" what=\"batch\"/>\n"
        @"  <scroll id=\"list\" no-outlet=\"yes\" style=\"height: 100px\"><column>%@</column></scroll>\n"
        @"</column>\n", rows];
      Owner *owner = [Owner new];
      owner.events = [NSMutableArray array];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = reg;
      o.interactionObserver = owner;
      o.documentIdentifier = @"answer-42";
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
      TRBoxView *box = [TRLoader loadDocument: doc owner: owner options: o error: &err];
      if (!box) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[FocusWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 400, 300)];
      [box layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      Turn();

      /* Visibility at first. */
      NSArray *ap = [owner kind: TRInteractionAppear];
      NSSet *apIds = [NSSet setWithArray: [ap valueForKey: @"elementIdentifier"]];
      Expect("elements visible in the scroll view are reported as appearing (row-00, not row-29)",
             [apIds containsObject: @"row-00"] && ![apIds containsObject: @"row-29"]);
      [owner.events removeAllObjects];

      /* Actions. */
      [(NSButton *)Find(box, @"archive") performClick: nil];
      TRInteraction *a = [[owner kind: TRInteractionAction] lastObject];
      Expect("the owner still gets the action, with arg", owner.archived == 1 && [owner.lastArg isEqual: @"thread-7"]);
      Expect("the observer is told: element, document, action, arg",
             [a.elementIdentifier isEqual: @"archive"] && [a.documentIdentifier isEqual: @"answer-42"]
             && [a.action isEqual: @"archive:"] && [a.argument isEqual: @"thread-7"]);
      [(NSButton *)Find(box, @"card-archive") performClick: nil];
      a = [[owner kind: TRInteractionAction] lastObject];
      Expect("an action inside a component reports with the document's id",
             owner.archived == 2 && [a.elementIdentifier isEqual: @"card-archive"]
             && [a.documentIdentifier isEqual: @"answer-42"] && [a.argument isEqual: @"batch"]);
      NSDictionary *d = [a dictionaryRepresentation];
      Expect("dictionaryRepresentation is JSON-ready",
             [NSJSONSerialization isValidJSONObject: d] && [d[@"kind"] isEqual: @"action"]);

      /* Focus. The window starts with the field focused (its first
         editable text): move focus off it first, then back. */
      [w makeFirstResponder: nil];
      [w update];
      [w makeFirstResponder: Find(box, @"search")];
      [w update];
      TRInteraction *f = [[owner kind: TRInteractionFocus] lastObject];
      Expect("focus moving to a field is reported", [f.elementIdentifier isEqual: @"search"]);
      NSUInteger nf = [[owner kind: TRInteractionFocus] count];
      [w update];
      Expect("and only once while it stays", [[owner kind: TRInteractionFocus] count] == nf);

      /* Scrolling. */
      NSScrollView *sv = (NSScrollView *)Find(box, @"list");
      [[sv contentView] scrollToPoint: NSMakePoint(0, 200)];
      [[sv contentView] scrollToPoint: NSMakePoint(0, 400)];
      [sv reflectScrolledClipView: [sv contentView]];
      Turn();
      NSArray *sc = [owner kind: TRInteractionScroll];
      Expect("two scrolls in one turn: one event, with the last offset",
             [sc count] == 1 && [[sc[0] elementIdentifier] isEqual: @"list"] && fabs([sc[0] scrollOffset].y - [[sv contentView] bounds].origin.y) < 1
             && [sc[0] scrollOffset].y > 200);
      NSSet *gone = [NSSet setWithArray: [[owner kind: TRInteractionDisappear] valueForKey: @"elementIdentifier"]];
      NSSet *came = [NSSet setWithArray: [[owner kind: TRInteractionAppear] valueForKey: @"elementIdentifier"]];
      Expect("rows scrolled out disappear, rows scrolled in appear",
             [gone containsObject: @"row-00"] && [came containsObject: @"row-20"] && ![came containsObject: @"row-00"]);

      /* A scroll view freed between its scroll and the flush (a closed
         window, rebuilt rows) isn't messaged: Mail crashed in -flushScroll
         on a dangling pointer. NSZombieEnabled turns that into a log line. */
      {
        NSUInteger before = [[owner kind: TRInteractionScroll] count];
        @autoreleasepool
          {
            NSScrollView *gone = (NSScrollView *)Find(box, @"list");
            [[gone contentView] scrollToPoint: NSMakePoint(0, 40)];
            [gone removeFromSuperview];
          }
        sv = nil;
        Turn();
        Expect("a scroll view removed before the flush reports no scroll (and isn't messaged once freed)",
               [[owner kind: TRInteractionScroll] count] == before);
      }

      /* No observer: nothing changes. */
      Owner *plain = [Owner new];
      TRLoadOptions *o2 = [TRLoadOptions new];
      o2.registry = reg;
      NSError *e2 = nil;
      TRBoxView *b2 = [TRLoader loadDocument: doc owner: plain options: o2 error: &e2];
      NSButton *btn = (NSButton *)Find(b2, @"archive");
      Expect("without an observer a control keeps its own target and action",
             [btn target] == plain && sel_isEqual([btn action], @selector(archive:)));
      [w close];
    }
  printf("%s\n", gFail ? "TELEMETRY FAIL" : "TELEMETRY OK");
  return gFail ? 1 : 0;
}
