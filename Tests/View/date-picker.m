/* <date-picker> (0.20, headless): both ways with the model, its range, its
   load errors; and GNUstep's own control: the locale's order and clock,
   the keyboard and the mouse, a date never written half-typed.
   Prints DATEPICKER OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDatePicker.h"
#import "TRValueControls.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSDate *due;
@property (nonatomic) BOOL on;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) Model *model;
@property (nonatomic, strong) NSMutableArray *heard;
@end
static NSString *Text(NSDate *d);
@implementation Owner
- (void)changed:(id)s { (void)s; [_heard addObject: Text(_model.due)]; }
@end

static NSDateFormatter *gFormat;
static NSString *Text(NSDate *d) { return [gFormat stringFromDate: d]; }
static NSDate *Date(NSString *s) { return [gFormat dateFromString: s]; }

static NSWindow *gWin;
static TRBoxView *gRoot;
static Owner *gOwner;
static NSError *gError;

static BOOL Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gOwner.model;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  if (b == nil) return NO;
  gRoot = b;
  [gWin setContentView: b];
  [b setFrame: NSMakeRect(0, 0, 400, 300)];
  [b layoutTrellis];
  return YES;
}

#ifdef GNUSTEP
static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.03];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}
static void Type(NSString *s)
{
  for (NSUInteger i = 0; i < [s length]; i++)
    {
      NSString *c = [s substringWithRange: NSMakeRange(i, 1)];
      [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 1
                                    windowNumber: [gWin windowNumber] context: nil characters: c charactersIgnoringModifiers: c
                                       isARepeat: NO keyCode: 0]];
    }
}
static void Key(unichar c) { Type([NSString stringWithCharacters: &c length: 1]); }

static void Collect(NSView *v, NSMutableArray *labels)
{
  if ([v isKindOfClass: [NSTextField class]]) [labels addObject: v];
  for (NSView *s in [v subviews]) Collect(s, labels);
}
static NSString *Shows(NSView *v)
{
  NSMutableArray *l = [NSMutableArray array];
  Collect(v, l);
  /* CLDR's space before AM may be a narrow one. */
  return [[[l valueForKey: @"stringValue"] componentsJoinedByString: @""] stringByReplacingOccurrencesOfString: @"\u202f" withString: @" "];
}
static void Click(NSView *v, NSPoint at)
{
  NSPoint p = [v convertPoint: at toView: nil];
  static double clock = 100;
  NSEvent *(^e)(NSEventType) = ^(NSEventType t) {
    return [NSEvent mouseEventWithType: t location: p modifierFlags: 0 timestamp: clock += 0.2 windowNumber: [gWin windowNumber]
                               context: nil eventNumber: 0 clickCount: 1 pressure: 1];
  };
  [NSApp postEvent: e(NSEventTypeLeftMouseUp) atStart: NO];
  [gWin sendEvent: e(NSEventTypeLeftMouseDown)];
  [NSApp nextEventMatchingMask: NSLeftMouseUpMask untilDate: nil inMode: NSDefaultRunLoopMode dequeue: YES];
}
static BOOL Is(NSString *want)
{
  NSString *got = Text(gOwner.model.due);
  if (![got isEqualToString: want]) printf("     %s, not %s\n", [got UTF8String], [want UTF8String]);
  return [got isEqualToString: want];
}

static BOOL Has(NSView *box, NSString *property, NSString *value)
{
  return [[(TRBoxView *)box node].style.otherDeclarations[property] isEqualToString: value];
}
/* The label in the part with a fill of its own, and how many have one. */
static NSTextField *ActiveLabel(NSView *p)
{
  for (NSView *v in [p subviews])
    if ([v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v node].style.otherDeclarations[@"background-color"]) return (NSTextField *)[[v subviews] firstObject];
  return nil;
}
static int Active(NSView *p)
{
  int n = 0;
  for (NSView *v in [p subviews])
    if ([v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v node].style.otherDeclarations[@"background-color"]) n++;
  return n;
}

static void Own(NSView<TRDatePicking> *p)
{
  Model *m = gOwner.model;
  p.locale = [[NSLocale alloc] initWithLocaleIdentifier: @"en_US"];
  Expect("en_US: month first, 12 hours", [Shows(p) isEqualToString: @"8/6/2026, 2:06 PM"]);
  if (gFail) printf("     %s\n", [Shows(p) UTF8String]);
  p.locale = [[NSLocale alloc] initWithLocaleIdentifier: @"de_DE"];
  [gRoot layoutTrellis];
  Expect("de_DE: day first, 24 hours", [Shows(p) isEqualToString: @"6.8.2026, 14:06"]);
  Expect("it has a size", NSWidth([p frame]) > 100 && NSHeight([p frame]) > 16);
  NSMutableArray *names = [NSMutableArray array];
  for (NSView *v in [p subviews]) if (v.tr_accessibilityLabel) [names addObject: v.tr_accessibilityLabel];
  Expect("each part says what it is, and its value", [names count] == 5 && [names[0] isEqualToString: @"Day 6"]
         && [names[1] hasPrefix: @"Month A"] && [names[4] isEqualToString: @"Minute 06"]);

  [gWin makeFirstResponder: p];
  Key(NSLeftArrowFunctionKey);   /* the month was first, and still has the keyboard */
  Turn();
  [gOwner.heard removeAllObjects];
  Key(NSUpArrowFunctionKey);
  Expect("Up: the day after, the action once the model has it", Is(@"2026-08-07 14:06") && [gOwner.heard isEqual: @[ @"2026-08-07 14:06" ]]);
  Type(@"2");
  Expect("2 waits for another digit", Is(@"2026-08-07 14:06") && [Shows(p) hasPrefix: @"2."]);
  Type(@"5");
  Expect("25, and on to the month", Is(@"2026-08-25 14:06"));
  Type(@"4");
  Expect("4 is April at once, and on to the year", Is(@"2026-04-25 14:06"));
  Type(@"202");
  Expect("a year is four digits", Is(@"2026-04-25 14:06"));
  Type(@"8");
  Expect("...then it's taken", Is(@"2028-04-25 14:06"));
  Key(NSLeftArrowFunctionKey);   /* from the hour */
  Type(@"27");
  Key(NSRightArrowFunctionKey);
  Expect("two digits and away: this century", Is(@"2027-04-25 14:06"));
  Key(NSDownArrowFunctionKey);
  Expect("Down on the hour", Is(@"2027-04-25 13:06"));
  Type(@"9");
  Expect("9 o'clock at once", Is(@"2027-04-25 09:06"));
  Type(@"5");
  Expect("5 on the minute waits", Is(@"2027-04-25 09:06"));
  Key(0x1b);
  Expect("...Escape drops it", Is(@"2027-04-25 09:06") && [Shows(p) hasSuffix: @"09:06"]);
  Type(@"5");
  [gWin makeFirstResponder: nil];
  Expect("...and leaving takes it", Is(@"2027-04-25 09:05"));

  m.due = Date(@"2027-01-31 09:05");
  [TRLoader applyPendingBindings];
  Expect("the model's date shows", [Shows(p) isEqualToString: @"31.1.2027, 09:05"]);
  [gRoot layoutTrellis];
  NSView *month = [p subviews][2];
  Click(p, NSMakePoint(NSMidX([month frame]), NSMidY([month frame])));
  Key(NSUpArrowFunctionKey);
  Expect("a click on the month; from January 31, the last of February", Is(@"2027-02-28 09:05"));
  for (int i = 0; i < 11; i++) Key(NSUpArrowFunctionKey);
  Expect("...round to January, the year as it was", Is(@"2027-01-28 09:05"));
  for (NSView *s in [p subviews])
    if ([s isKindOfClass: [TRStepper class]]) Click(s, NSMakePoint(NSMidX([s bounds]), [s isFlipped] ? NSHeight([s bounds]) - 4 : 4));
  Expect("its arrows step the same part", Is(@"2027-12-28 09:05"));

  p.minDate = Date(@"2027-03-10 00:00");
  Type(@"2");
  Expect("not before min=", Is(@"2027-03-10 00:00"));
  p.locale = [[NSLocale alloc] initWithLocaleIdentifier: @"en_US"];
  m.due = Date(@"2027-05-01 00:30");
  [TRLoader applyPendingBindings];
  Expect("half past midnight is 12:30 AM", [Shows(p) isEqualToString: @"5/1/2027, 12:30 AM"]);
  for (int i = 0; i < 5; i++) Key(NSRightArrowFunctionKey);
  Type(@"p");
  Expect("p on AM/PM", Is(@"2027-05-01 12:30"));
  Key(NSUpArrowFunctionKey);
  Expect("...and Up", Is(@"2027-05-01 00:30"));
  /* Its look: the field's, a part's and the active part's, from Trellis's
     own pack, then from one that says otherwise. */
  Key(NSUpArrowFunctionKey);
  Key(NSUpArrowFunctionKey);
  Expect("the fallback: a field, and the part with the keyboard filled",
         Has(p, @"background-color", @"Canvas") && [[(TRBoxView *)p node] layoutBorderForEdge: TREdgeLeft] == 1 && Active(p) == 1
         && [[ActiveLabel(p) textColor] isEqual: TRColorFromCSS(@"AccentColorText")]);
  TRRolePack *pack = [TRRolePack packWithComponentsString:
    @"<components roles-version=\"1\"><kind element=\"date-picker\" name=\"default\">background-color: #102030; color: #ffeedd</kind>"
    @"<kind element=\"date-picker\" name=\"part-active\">background-color: #405060; color: #010203</kind></components>" name: @"p" error: NULL];
  [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
  p.locale = p.locale;   /* as built under that pack */
  Expect("a pack's look instead", Has(p, @"background-color", @"#102030") && [[ActiveLabel(p) textColor] isEqual: TRColorFromCSS(@"#010203")]
         && Has([ActiveLabel(p) superview], @"background-color", @"#405060"));
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
  p.locale = p.locale;
  m.on = NO;
  [TRLoader applyPendingBindings];
  Expect("off: no part is filled", Active(p) == 0);
  Key(NSUpArrowFunctionKey);
  Expect("bind-enabled= off: it lets go of the keyboard", Is(@"2027-05-01 00:30") && ![p acceptsFirstResponder] && [gWin firstResponder] != p);
}
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gFormat = [NSDateFormatter new];
      [gFormat setLocale: [[NSLocale alloc] initWithLocaleIdentifier: @"en_US_POSIX"]];
      [gFormat setDateFormat: @"yyyy-MM-dd HH:mm"];
      gOwner = [Owner new];
      gOwner.model = [Model new];
      gOwner.heard = [NSMutableArray array];
      gOwner.model.due = Date(@"2026-08-06 14:06");
      gOwner.model.on = YES;
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      BOOL ok = Load(@"<column style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" show=\"date-time\" bind-value=\"due\" bind-enabled=\"on\" action=\"changed:\" a11y-label=\"Due\"/>"
                     @"<date-picker id=\"r\" no-outlet=\"yes\" min=\"2026-01-01\" max=\"2026-12-31 18:00\"/></column>");
      if (!ok) { printf("FAIL load: %s\n", [[gError localizedDescription] UTF8String]); return 1; }
      [gWin makeKeyAndOrderFront: nil];
      NSView<TRDatePicking> *p = (NSView<TRDatePicking> *)[TRLoader viewWithIdentifier: @"p" inView: gRoot];
      NSView<TRDatePicking> *r = (NSView<TRDatePicking> *)[TRLoader viewWithIdentifier: @"r" inView: gRoot];
      Expect("the model's date", [Text(p.dateValue) isEqualToString: @"2026-08-06 14:06"]);
      Expect("min= and max=", [Text(r.minDate) isEqualToString: @"2026-01-01 00:00"] && [Text(r.maxDate) isEqualToString: @"2026-12-31 18:00"]);
      Expect("without a value, now; nothing written", fabs([r.dateValue timeIntervalSinceNow]) < 60 && [gOwner.heard count] == 0);
#ifdef GNUSTEP
      Own(p);
#endif
      struct { NSString *src, *says; } bad[] = {
        { @"<column><date-picker show=\"week\"/></column>", @"date, time or date-time" },
        { @"<column><date-picker min=\"2026-02-30\"/></column>", @"a date as" },
        { @"<column><date-picker max=\"soon\"/></column>", @"a date as" },
        { @"<column><date-picker min=\"2026-05-01\" max=\"2026-04-01\"/></column>", @"after max=" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof *bad; i++)
        Expect([[@"an error: " stringByAppendingString: bad[i].src] UTF8String],
               !Load(bad[i].src) && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0);
      [gWin close];
    }
  printf("%s\n", gFail ? "DATEPICKER FAIL" : "DATEPICKER OK");
  return gFail ? 1 : 0;
}
