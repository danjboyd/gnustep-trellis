/* <popover keyboard="yes"> (0.20, headless): the keyboard goes to its
   first control and stays inside; Escape, a window becoming key and the
   button that opened it close it; the keyboard goes back where it was.
   Without the attribute nothing changes. Prints POPOVERKEYS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRPopover.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSString *name, *problem;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, weak) TRPopover *pop;
@property (nonatomic) int saves;
@end
@implementation Owner
- (void)toggle:(id)s { (void)s; [_pop show]; }
- (void)save:(id)s { (void)s; _saves++; [_pop close]; }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}
static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

static void Key(NSWindow *w, unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 1
                             windowNumber: [w windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
}
/* The control with the keyboard, for a field its editor's. */
static id Focus(NSWindow *w)
{
  id r = [w firstResponder];
  return [r isKindOfClass: [NSTextView class]] && [r isFieldEditor] ? [r delegate] : r;
}
/* As the event loop does: sent through the app, so it's the current one. */
static void Click(NSView *v)
{
  static double clock = 100;
  NSWindow *w = [v window];
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  NSEvent *(^e)(NSEventType) = ^(NSEventType t) {
    return [NSEvent mouseEventWithType: t location: p modifierFlags: 0 timestamp: clock += 0.2 windowNumber: [w windowNumber]
                               context: nil eventNumber: 0 clickCount: 1 pressure: 1];
  };
  [NSApp postEvent: e(NSEventTypeLeftMouseDown) atStart: NO];
  [NSApp postEvent: e(NSEventTypeLeftMouseUp) atStart: NO];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.6];
  NSEvent *next;
  while ((next = [NSApp nextEventMatchingMask: ~(NSUInteger)0 untilDate: until inMode: NSDefaultRunLoopMode dequeue: YES]))
    [NSApp sendEvent: next];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      Owner *owner = [Owner new];
      Model *m = [Model new];
      m.name = @"Draft";
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString:
        @"<column style=\"padding: 20px; gap: 8px; align-items: flex-start\">"
        @"<field id=\"first\" no-outlet=\"yes\" a11y-label=\"First\" style=\"width: 200px\"/>"
        @"<field id=\"second\" no-outlet=\"yes\" a11y-label=\"Second\" style=\"width: 200px\"/>"
        @"<button id=\"open\" no-outlet=\"yes\" action=\"toggle:\">Rename</button>"
        @"<popover id=\"pop\" no-outlet=\"yes\" anchor=\"open\" keyboard=\"yes\" style=\"width: 220px; padding: 8px; gap: 6px\">"
        @"<label>Name</label><field id=\"name\" no-outlet=\"yes\" bind-value=\"name\" a11y-label=\"Name\"/>"
        @"<if test=\"problem\"><label bind=\"problem\"/></if>"
        @"<button id=\"save\" no-outlet=\"yes\" action=\"save:\">Save</button></popover>"
        @"<popover id=\"buttons\" no-outlet=\"yes\" anchor=\"second\" keyboard=\"yes\"><button id=\"b1\" no-outlet=\"yes\">One</button><button>Two</button></popover>"
        @"<popover id=\"mixed\" no-outlet=\"yes\" anchor=\"second\" keyboard=\"yes\"><button>One</button><field id=\"f1\" no-outlet=\"yes\" a11y-label=\"F\"/></popover>"
        @"<popover id=\"plain\" no-outlet=\"yes\" anchor=\"second\"><label>One</label></popover>"
        @"</column>" name: @"k.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: o error: &err] : nil;
      if (box == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 200, 400, 300) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box layoutTrellis];
      [NSApp activateIgnoringOtherApps: YES];
      [w makeKeyAndOrderFront: nil];
      Turn();
      TRPopover *pop = (TRPopover *)Find(box, @"pop"), *plain = (TRPopover *)Find(box, @"plain");
      owner.pop = pop;
      NSView *second = Find(box, @"second"), *open = Find(box, @"open");
      NSView *name = Find(pop.contentBox, @"name"), *save = Find(pop.contentBox, @"save");

      [w makeFirstResponder: second];
      [plain show];
      Turn();
      Expect("without keyboard=, the window keeps the keyboard", plain.shown && [w isKeyWindow] && Focus(w) == second);
      [plain close];

      for (NSArray *t in @[ @[ @"buttons", @"b1" ], @[ @"mixed", @"f1" ] ])
        {
          TRPopover *p = (TRPopover *)Find(box, t[0]);
          [p show];
          Turn();
          Expect([[t[0] stringByAppendingString: @": the keyboard's in its first field, or button"] UTF8String],
                 Focus([p.contentBox window]) == Find(p.contentBox, t[1]));
          [p close];
        }

      [pop show];
      Turn();
      NSWindow *panel = [pop.contentBox window];
      Expect("shown: the keyboard is in its first control", pop.shown && [panel isKeyWindow] && Focus(panel) == name);
      Key(panel, '\t', 0);
      Expect("Tab: its button", Focus(panel) == save);
      Key(panel, '\t', 0);
      Expect("Tab again: round to the field, not out", Focus(panel) == name && [panel isKeyWindow]);

      CGFloat h = NSHeight(pop.screenFrame), top = NSMaxY(pop.screenFrame);
      m.problem = @"That name is taken";
      Turn();
      Expect("what appears inside makes room, its top edge staying", NSHeight(pop.screenFrame) > h + 8 && fabs(NSMaxY(pop.screenFrame) - top) < 1.5);
      m.problem = nil;
      Turn();
      Expect("...and goes again", fabs(NSHeight(pop.screenFrame) - h) < 1.5);

      [[panel fieldEditor: YES forObject: name] insertText: @"Report"];
      Key(panel, 0x1b, 0);
      Turn();
      Expect("Escape in its field closes it", !pop.shown);
      Expect("the keyboard is back where it was", [w isKeyWindow] && Focus(w) == second);
      Expect("what was typed is in the model", [m.name rangeOfString: @"Report"].length > 0);

      [pop show];
      Turn();
      [panel makeFirstResponder: save];
      Key(panel, 0x1b, 0);
      Turn();
      Expect("Escape on its button closes it too", !pop.shown && [w isKeyWindow] && Focus(w) == second);

      [pop show];
      Turn();
      [(NSButton *)save performClick: nil];
      Turn();
      Expect("closed by its own button's action", owner.saves == 1 && !pop.shown && [w isKeyWindow] && Focus(w) == second);

      NSWindow *other = [[NSWindow alloc] initWithContentRect: NSMakeRect(600, 200, 200, 100) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
      [other setReleasedWhenClosed: NO];
      [pop show];
      Turn();
      [other makeKeyAndOrderFront: nil];
      Turn();
      Expect("another window: it closes, and the keyboard isn't taken back", !pop.shown && [other isKeyWindow]);
      [other close];

#ifdef GNUSTEP   /* posted clicks reach a window's buttons here */
      [w makeKeyAndOrderFront: nil];
      Turn();
      Click(open);
      Expect("its button opens it", pop.shown);
      Click(open);
      Expect("...and the next click closes it, not opening it again", !pop.shown && [w isKeyWindow]);
      Click(open);
      Expect("...and the next opens it", pop.shown);
#else
      (void)open; (void)Click;
      [pop show];
#endif
      Turn();
      [w setContentView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]];
      Turn();
      Expect("the document swapped: it closes and the window has the keyboard", ![panel isVisible] && [w isKeyWindow]);

      struct { NSString *src, *says; } bad[] = {
        { @"<column><button id=\"b\" no-outlet=\"yes\">B</button><popover anchor=\"b\" keyboard=\"maybe\"/></column>", @"yes or no" },
        { @"<column><button id=\"b\" no-outlet=\"yes\">B</button><popover anchor=\"b\" keyboard=\"yes\" action=\"save:\"/></column>", @"Put action= on them" },
        { @"<column><row hover-popover=\"p\"><label>x</label></row><popover id=\"p\" no-outlet=\"yes\" keyboard=\"yes\"/></column>", @"hover-popover=" },
      };
      for (int i = 0; i < 3; i++)
        {
          NSError *e = nil;
          TRMarkupDocument *d = [TRMarkupDocument documentWithString: bad[i].src name: @"b" error: &e];
          BOOL loaded = d && [TRLoader loadDocument: d owner: owner options: o error: &e];
          Expect([[@"an error: " stringByAppendingString: bad[i].says] UTF8String],
                 !loaded && [[e localizedDescription] rangeOfString: bad[i].says].length > 0);
        }
      [w close];
    }
  printf("%s\n", gFail ? "POPOVERKEYS FAIL" : "POPOVERKEYS OK");
  return gFail ? 1 : 0;
}
