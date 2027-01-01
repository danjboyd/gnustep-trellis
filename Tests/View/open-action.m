/* open-action= on <list-row> (0.23, headless): one click sends action=,
   a double click opens once and never sends action= again, Return and
   Enter open, Space clicks. In a plain list and in a <virtual>, from
   events in the queue. Prints OPEN-ACTION OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray *sent;
@end
@implementation Owner
- (void)pick:(id)s { [_sent addObject: [@"pick " stringByAppendingString: [s tr_actionArgument] ?: @"?"]]; }
- (void)open:(id)s { [_sent addObject: [@"open " stringByAppendingString: [s tr_actionArgument] ?: @"?"]]; }
- (void)flag:(id)s { [_sent addObject: @"flag"]; }
- (void)done:(id)s { [_sent addObject: @"default button"]; }
@end

static NSWindow *gWin;
static Owner *gOwner;
static TRBoxView *gRoot;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

/* What's in the queue goes through the app, as in -run. */
static void Pump(void)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: 0.15];
  NSEvent *e;
  while ((e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: end inMode: NSDefaultRunLoopMode dequeue: YES])) [NSApp sendEvent: e];
}

/* Each event so many seconds after the last. */
static NSTimeInterval gGap = 0.12, gTime = 1000;

static void Mouse(NSView *v, NSPoint in, NSInteger clicks)
{
  gTime += 5;
  NSPoint p = [v convertPoint: in toView: nil];
  for (NSInteger c = 1; c <= clicks; c++)
    for (int up = 0; up < 2; up++)
      [NSApp postEvent: [NSEvent mouseEventWithType: up ? NSLeftMouseUp : NSLeftMouseDown location: p modifierFlags: 0
                                          timestamp: gTime += gGap windowNumber: [gWin windowNumber] context: nil
                                        eventNumber: 0 clickCount: c pressure: up ? 0 : 1] atStart: NO];
  Pump();
}

/* Held down: the press, and that many repeats of it. */
static void Hold(NSString *ch, int repeats)
{
  for (int i = 0; i < repeats + 2; i++)
    [NSApp postEvent: [NSEvent keyEventWithType: i == repeats + 1 ? NSKeyUp : NSKeyDown location: NSZeroPoint modifierFlags: 0
                                      timestamp: [NSDate timeIntervalSinceReferenceDate] windowNumber: [gWin windowNumber] context: nil
                                     characters: ch charactersIgnoringModifiers: ch isARepeat: i > 0 && i <= repeats keyCode: 0] atStart: NO];
  Pump();
}
static void Key(NSString *ch) { Hold(ch, 0); }

static void Sent(NSString *what, NSArray *want)
{
  Expect([NSString stringWithFormat: @"%@%@", what, [gOwner.sent isEqual: want] ? @"" : [@": sent " stringByAppendingString: [gOwner.sent componentsJoinedByString: @", "]]],
         [gOwner.sent isEqual: want]);
  [gOwner.sent removeAllObjects];
}

static void Rows(NSView *v, NSMutableArray *into)
{
  for (NSView *s in [v subviews])
    {
      if ([s tr_roleValueForProp: @"title"]) [into addObject: s];
      Rows(s, into);
    }
}

static NSString *LoadError(NSString *src)
{
  NSError *err = nil;
  TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err] owner: gOwner options: nil error: &err];
  return b ? @"" : [err localizedDescription];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];   /* or it has no key window for actions to go to */
      gOwner = [Owner new];
      gOwner.sent = [NSMutableArray array];
      Model *m = [Model new];
      m.rows = @[ @{ @"ident": @"v1", @"name": @"Virtual one" }, @{ @"ident": @"v2", @"name": @"Virtual two" } ];
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      NSError *err = nil;
      gRoot = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
        @"<column>"
        @"<list-row id=\"both\" no-outlet=\"yes\" title=\"Both\" action=\"pick:\" open-action=\"open:\" arg=\"b\"><button id=\"in\" no-outlet=\"yes\" slot=\"end\" action=\"flag:\">Flag</button></list-row>"
        @"<list-row id=\"only\" no-outlet=\"yes\" title=\"Open only\" open-action=\"open:\" arg=\"o\"/>"
        @"<list-row id=\"plain\" no-outlet=\"yes\" title=\"Plain\" action=\"pick:\" arg=\"p\"/>"
        @"<virtual id=\"list\" no-outlet=\"yes\" items=\"rows\" key=\"ident\" template=\"r\" height=\"100\"><template id=\"r\"><list-row title=\"Row\" action=\"pick:\" open-action=\"open:\"/></template></virtual>"
        @"<button id=\"ok\" no-outlet=\"yes\" default=\"yes\" action=\"done:\">OK</button></column>"
                                                                                  name: @"open.trellis" error: &err]
                                  owner: gOwner options: o error: &err];
      if (gRoot == nil) { printf("FAIL load: %s\nOPEN-ACTION FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 360) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gRoot setFrame: [[gWin contentView] bounds]];
      [[gWin contentView] addSubview: gRoot];
      [gWin setDelegate: (id)gOwner];   /* a <virtual>'s rows send up the chain */
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Pump();

      NSPoint at = NSMakePoint(40, 12);
      Mouse(V(@"both"), at, 1);
      Sent(@"one click: action=", @[ @"pick b" ]);
      Mouse(V(@"both"), at, 2);
      Sent(@"a double click: action= for the first, open-action= for the second", @[ @"pick b", @"open b" ]);
      Mouse(V(@"both"), at, 3);
      Sent(@"a triple click opens once", @[ @"pick b", @"open b" ]);
      NSView *in = V(@"in");
      Mouse(in, NSMakePoint(NSMidX([in bounds]), NSMidY([in bounds])), 1);
      Sent(@"a button in the row keeps its click", @[ @"flag" ]);
      Mouse(V(@"only"), at, 1);
      Sent(@"open-action= alone: one click sends nothing", @[]);
      Mouse(V(@"only"), at, 2);
      Sent(@"...and two open", @[ @"open o" ]);
      Mouse(V(@"plain"), at, 2);
      Sent(@"without open-action= each click is action=, as before", @[ @"pick p", @"pick p" ]);

      gGap = 0.02;
      Mouse(V(@"both"), at, 2);
      Sent(@"a very fast double click opens once too", @[ @"pick b", @"open b" ]);
      Mouse(V(@"plain"), at, 2);
      Sent(@"...and is two clicks, not three, without open-action=", @[ @"pick p", @"pick p" ]);
      gGap = 0.12;

      [gWin makeFirstResponder: V(@"both")];
      Expect(@"the row has the keyboard", [gWin firstResponder] == V(@"both"));
      Key(@"\r");
      Sent(@"Return opens, and doesn't reach the default button", @[ @"open b" ]);
      Key(@"\x03");
      Sent(@"so does Enter", @[ @"open b" ]);
      Hold(@"\r", 3);
      Sent(@"held down, it opens once", @[ @"open b" ]);
      Key(@" ");
      Sent(@"Space is a click", @[ @"pick b" ]);
      [gWin makeFirstResponder: V(@"only")];
      Expect(@"open-action= alone makes a Tab stop", [gWin firstResponder] == V(@"only"));
      Key(@"\r");
      Sent(@"Return opens it, the default button hears nothing", @[ @"open o" ]);
      [gWin makeFirstResponder: V(@"plain")];
      Key(@"\r");
      Sent(@"Return on a row without open-action= is action=, as before", @[ @"pick p" ]);

      NSMutableArray *rows = [NSMutableArray array];
      Rows(V(@"list"), rows);
      Expect(@"the virtual list has its rows", [rows count] == 2);
      if ([rows count] == 2)
        {
          Mouse(rows[1], at, 2);
          Sent(@"a double click in a <virtual>, with the row's key", @[ @"pick v2", @"open v2" ]);
          [gWin makeFirstResponder: rows[0]];
          Key(@"\r");
          Sent(@"Return in a <virtual>", @[ @"open v1" ]);
        }
      Expect(@"its accessibility actions say Open", [[V(@"both") tr_accessibilityActions] isEqual: @[ @"Open" ]]
                                                    && [[V(@"plain") tr_accessibilityActions] count] == 0);

      NSString *e1 = LoadError(@"<column><row open-action=\"open:\"><label>x</label></row></column>");
      Expect([@"on a <row>: a load error: " stringByAppendingString: e1], [e1 rangeOfString: @"open-action= is for <list-row> and <table-column>, not <row>"].location != NSNotFound);
      NSString *e2 = LoadError(@"<column><list-row title=\"x\" open-action=\"nope:\"/></column>");
      Expect([@"an action the owner hasn't: a load error: " stringByAppendingString: e2], [e2 rangeOfString: @"open-action 'nope:'"].location != NSNotFound);
      printf("OPEN-ACTION %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
