/* <stepper> and <color-well> (0.20, headless): built from markup, both
   ways with the model, from the mouse and the keyboard, the action after
   the write; what's kept over a reload; load errors.
   Prints VALUECONTROLS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRValueControls.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic) double dose;
@property (nonatomic) NSInteger count;
@property (nonatomic, strong) NSColor *tint;
@property (nonatomic) BOOL on;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) Model *model;
@property (nonatomic, strong) NSMutableArray *heard;
@end
@implementation Owner
- (void)dosed:(id)s { (void)s; [_heard addObject: @(_model.dose)]; }
- (void)tinted:(id)s { (void)s; if (_model.tint) [_heard addObject: _model.tint]; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Owner *gOwner;
static NSError *gError;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

static TRBoxView *Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"c.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gOwner.model;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  return b;
}

static void Key(unichar c)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [gWin sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 1
                                windowNumber: [gWin windowNumber] context: nil characters: s charactersIgnoringModifiers: s
                                   isARepeat: NO keyCode: 0]];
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
}

static BOOL Colour(NSColor *a, double r, double g, double b)
{
  a = [a colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  return a != nil && fabs([a redComponent] - r) < 0.01 && fabs([a greenComponent] - g) < 0.01 && fabs([a blueComponent] - b) < 0.01;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gOwner = [Owner new];
      Model *m = gOwner.model = [Model new];
      gOwner.heard = [NSMutableArray array];
      m.dose = 0.2;
      m.count = 3;
      m.on = YES;
      m.tint = [NSColor colorWithCalibratedRed: 1 green: 0 blue: 0 alpha: 1];
      NSString *src = @"<column style=\"align-items: flex-start\"><stepper id=\"s\" no-outlet=\"yes\" min=\"0\" max=\"1\" step=\"0.1\" bind-value=\"dose\" bind-enabled=\"on\" action=\"dosed:\" a11y-label=\"Dose\"/>"
        @"<stepper id=\"n\" no-outlet=\"yes\" bind-value=\"count\"/><stepper id=\"p\" no-outlet=\"yes\" min=\"5\" max=\"9\"/>"
        @"<color-well id=\"w\" no-outlet=\"yes\" bind-value=\"tint\" action=\"tinted:\"/><color-well id=\"f\" no-outlet=\"yes\" value=\"#00ff00\"/><label>Below</label></column>";
      gRoot = Load(src);
      if (gRoot == nil) { printf("FAIL load: %s\n", [[gError localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 300, 300) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: gRoot];
      [gRoot setFrame: NSMakeRect(0, 0, 300, 300)];
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      NSStepper *s = (NSStepper *)V(@"s"), *n = (NSStepper *)V(@"n");
      Expect("a stepper has a size and the model's value", NSWidth([s frame]) >= 10 && NSHeight([s frame]) >= 16 && [s doubleValue] == 0.2);
      Expect("...one without bind-value= starts at its min", [(NSStepper *)V(@"p") doubleValue] == 5);
      Expect("it takes the keyboard", [gWin makeFirstResponder: s] && [gWin firstResponder] == s && [s canBecomeKeyView]);
      Key(NSUpArrowFunctionKey);
      Expect("Up is a step, written before the action", m.dose == 0.3 && [gOwner.heard isEqual: @[ @0.3 ]]);
      for (int i = 0; i < 4; i++) Key(NSUpArrowFunctionKey);
      Expect("...0.1 at a time to 0.7 exactly", m.dose == 0.7);
      Key(NSEndFunctionKey);
      Key(NSUpArrowFunctionKey);
      Expect("...no further than max, and no wrap", m.dose == 1 && [gOwner.heard count] == 6);
      Key(NSHomeFunctionKey);
      Key(NSDownArrowFunctionKey);
      Expect("...nor min", m.dose == 0);
      Click(s, NSMakePoint(NSMidX([s bounds]), [s isFlipped] ? 4 : NSHeight([s bounds]) - 4));
      Expect("a click on its top half", m.dose == 0.1 && [[gOwner.heard lastObject] isEqual: @0.1]);
      for (int i = 0; i < 2; i++) Click(s, NSMakePoint(NSMidX([s bounds]), [s isFlipped] ? 4 : NSHeight([s bounds]) - 4));
      Expect("...three of them: 0.3 exactly", m.dose == 0.3 && [[gOwner.heard lastObject] isEqual: @0.3]);
      m.dose = 0.5;
      [TRLoader applyPendingBindings];
      Expect("the model's change shows", [s doubleValue] == 0.5);
      m.on = NO;
      [TRLoader applyPendingBindings];
      Key(NSUpArrowFunctionKey);
      Expect("bind-enabled= off: no steps", ![s isEnabled] && m.dose == 0.5 && ![s acceptsFirstResponder]);
      [gWin makeFirstResponder: n];
      for (int i = 0; i < 5; i++) Key(NSDownArrowFunctionKey);
      Expect("without min= it goes below 0, and writes a whole number", m.count == -2);

      NSColorWell *w = (NSColorWell *)V(@"w");
      Expect("a colour well has a size and the model's colour", NSWidth([w frame]) == 44 && NSHeight([w frame]) == 24 && Colour([w color], 1, 0, 0));
      Expect("...and value='s", Colour([(NSColorWell *)V(@"f") color], 0, 1, 0));
      m.tint = [NSColor colorWithCalibratedRed: 0 green: 0 blue: 1 alpha: 1];
      [TRLoader applyPendingBindings];
      Expect("the model's new colour shows", Colour([w color], 0, 0, 1));
      [gWin makeFirstResponder: w];
      Key(' ');
      Expect("Space opens the panel for it", [w isActive] && [[NSColorPanel sharedColorPanel] isVisible]);
      [gOwner.heard removeAllObjects];
      [[NSColorPanel sharedColorPanel] setColor: [NSColor colorWithCalibratedRed: 0 green: 1 blue: 0 alpha: 1]];
      Expect("the panel's colour is written, then the action", Colour(m.tint, 0, 1, 0) && Colour([gOwner.heard lastObject], 0, 1, 0));

      NSError *err = nil;
      TRMarkupDocument *again = [TRMarkupDocument documentWithString: [src stringByReplacingOccurrencesOfString: @"Below" withString: @"Under"] name: @"c.trellis" error: &err];
      [(NSStepper *)V(@"p") setDoubleValue: 7];
      TRLoadOptions *o = [TRLoadOptions new];
      o.dataContext = m;
      TRBoxView *next = [TRLoader replaceBox: gRoot withDocument: again owner: gOwner options: o error: &err];
      Expect("a new version of the document keeps an unbound stepper's value", next != nil
             && [(NSStepper *)[TRLoader viewWithIdentifier: @"p" inView: next] doubleValue] == 7);
      Expect("the old well has let go of the panel", ![w isActive]);
      [[NSColorPanel sharedColorPanel] orderOut: nil];

      struct { NSString *src, *says; } bad[] = {
        { @"<column><stepper min=\"a\"/></column>", @"not a number" },
        { @"<column><stepper step=\"0\"/></column>", @"more than 0" },
        { @"<column><stepper min=\"4\" max=\"4\"/></column>", @"min= is less" },
        { @"<column><color-well value=\"nope\"/></column>", @"not a colour" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof *bad; i++)
        {
          BOOL right = Load(bad[i].src) == nil && [[gError localizedDescription] rangeOfString: bad[i].says].length > 0;
          Expect([[@"an error: " stringByAppendingString: bad[i].says] UTF8String], right);
        }
      [gWin close];
    }
  printf("%s\n", gFail ? "VALUECONTROLS FAIL" : "VALUECONTROLS OK");
  return gFail ? 1 : 0;
}
