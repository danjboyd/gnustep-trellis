/* <date-picker calendar=> (0.23, headless): the month in a pop-over and in
   the page. Keys and the mouse, min= and max=, one action and one write for
   a pick, the time of day kept, Escape, the week's first day, right to
   left, what a screen reader is told, and that nothing is cut off. Run in
   a locale that starts its week on Monday, and in one on Sunday, and at a
   scale of 1.5. Prints DATECALENDAR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDatePicker.h"
#import "TRPopover.h"
#import "TRRoles.h"
#import "TRIcon.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSDate *due;
@property (nonatomic) int writes;
@property (nonatomic) BOOL on;
@end
@implementation Model
- (void)setDue:(NSDate *)d { _due = [d copy]; _writes++; }
@end

static NSDateFormatter *gFormat;
static NSString *Text(NSDate *d) { return d ? [gFormat stringFromDate: d] : @"nil"; }
static NSDate *Date(NSString *s) { return [gFormat dateFromString: s]; }

@interface Owner : NSObject
@property (nonatomic, strong) Model *model;
@property (nonatomic, strong) NSMutableArray *heard;
@end
@implementation Owner
- (void)changed:(id)s { (void)s; [_heard addObject: Text(_model.due)]; }
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Owner *gOwner;
static NSError *gError;

static NSView<TRDatePicking> *Load(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gOwner.model;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: gOwner options: o error: &err] : nil;
  gError = err;
  if (b == nil) return nil;
  gRoot = b;
  [gWin setContentView: b];
  [b setFrame: NSMakeRect(0, 0, 500, 400)];
  [b layoutTrellis];
  return (NSView<TRDatePicking> *)[TRLoader viewWithIdentifier: @"p" inView: b];
}

#ifdef GNUSTEP
static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.04];
  while ([until timeIntervalSinceNow] > 0) [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static void Collect(NSView *v, Class c, NSMutableArray *out)
{
  if ([v isKindOfClass: c]) [out addObject: v];
  for (NSView *s in [v subviews]) Collect(s, c, out);
}
/* The one window that isn't ours: the pop-over's. */
static NSWindow *Panel(void)
{
  NSWindow *w = [[gWin childWindows] firstObject];
  return [w isVisible] ? w : nil;
}
static NSView *Month(void) { return Panel() ? (NSView *)[Panel() firstResponder] : nil; }

static void KeyTo(NSWindow *w, unichar c, NSEventModifierFlags m)
{
  NSString *s = [NSString stringWithCharacters: &c length: 1];
  [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 1
                             windowNumber: [w windowNumber] context: nil characters: s charactersIgnoringModifiers: s isARepeat: NO keyCode: 0]];
  Turn();
}
static void Key(unichar c) { KeyTo(Panel() ?: gWin, c, 0); }

static void Click(NSView *v)
{
  static double clock = 100;
  NSWindow *w = [v window];
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  for (int up = 0; up < 2; up++)
    [w sendEvent: [NSEvent mouseEventWithType: up ? NSEventTypeLeftMouseUp : NSEventTypeLeftMouseDown location: p modifierFlags: 0
                                    timestamp: clock += 0.2 windowNumber: [w windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
  Turn();
}

/* The box a screen reader calls something that begins or ends so. */
static TRBoxView *Said(NSView *in, NSString *part)
{
  NSMutableArray *all = [NSMutableArray array];
  Collect(in, [TRBoxView class], all);
  for (TRBoxView *b in all) if (b != in && [b.tr_accessibilityLabel rangeOfString: part].length) return b;
  return nil;
}
static NSString *Cell(TRBoxView *b) { return [(NSTextField *)[[b subviews] firstObject] stringValue]; }

/* The days as shown, a row for a week, "." for none. */
static NSArray<NSString *> *Rows(NSView *month)
{
  NSMutableArray *rows = [NSMutableArray array];
  for (NSView *r in [month subviews])
    {
      if ([[r subviews] count] != 7) continue;
      NSMutableArray *t = [NSMutableArray array];
      for (NSView *b in [r subviews]) { NSString *s = Cell((TRBoxView *)b); [t addObject: [s length] ? s : @"."]; }
      [rows addObject: [t componentsJoinedByString: @" "]];
    }
  return rows;
}
/* The day with the keyboard's mark: its edge says so. */
static NSString *Mark(NSView *month)
{
  NSMutableArray *all = [NSMutableArray array];
  Collect(month, [TRBoxView class], all);
  for (TRBoxView *b in all)
    {
      NSString *edge = b.node.style.otherDeclarations[@"border-color"] ?: b.node.style.otherDeclarations[@"border-left-color"];
      if (b.tr_accessibilityLabel && ([edge isEqualToString: @"AccentColor"] || [edge isEqualToString: @"CanvasText"])) return b.tr_accessibilityLabel;
    }
  return nil;
}
static BOOL At(NSString *day)
{
  NSString *m = Mark(Month() ?: (NSView *)[gWin firstResponder]);
  if (![m hasPrefix: day]) printf("     the mark is on %s, not %s\n", [m UTF8String], [day UTF8String]);
  return [m hasPrefix: day];
}
static BOOL Is(NSString *want)
{
  NSString *got = Text(gOwner.model.due);
  if (![got isEqualToString: want]) printf("     %s, not %s\n", [got UTF8String], [want UTF8String]);
  return [got isEqualToString: want];
}
static void Set(NSString *date)
{
  gOwner.model.due = Date(date);
  [TRLoader applyPendingBindings];
  gOwner.model.writes = 0;
  [gOwner.heard removeAllObjects];
}
static BOOL Once(void) { return gOwner.model.writes == 1 && [gOwner.heard count] == 1; }
static BOOL Quiet(void) { return gOwner.model.writes == 0 && [gOwner.heard count] == 0; }

/* Every cell and its text inside the view it's in, and the last column's
   fill drawn as wide as the first's. */
static NSInteger FillWidth(NSView *month, TRBoxView *cell)
{
  [[month window] display];
  NSView *top = [[month window] contentView];
  NSBitmapImageRep *rep = [top bitmapImageRepForCachingDisplayInRect: [top bounds]];
  [top cacheDisplayInRect: [top bounds] toBitmapImageRep: rep];
  CGFloat k = [rep pixelsWide] / NSWidth([top bounds]);
  NSRect r = [cell convertRect: [cell bounds] toView: top];
  NSInteger y = (NSInteger)(([top isFlipped] ? NSMinY(r) + 4 : NSHeight([top bounds]) - NSMaxY(r) + 4) * k), n = 0;
  NSColor *want = [TRColorFromCSS(@"#c00000") colorUsingColorSpaceName: NSDeviceRGBColorSpace];
  for (NSInteger x = 0; x < [rep pixelsWide]; x++)
    {
      NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSDeviceRGBColorSpace];
      if (fabs([c redComponent] - [want redComponent]) < 0.05 && [c greenComponent] < 0.05 && [c blueComponent] < 0.05) n++;
    }
  return n;
}
static BOOL Fits(NSView *month)
{
  NSMutableArray *labels = [NSMutableArray array];
  Collect(month, [NSTextField class], labels);
  NSView *top = [[month window] contentView];
  for (NSTextField *l in labels)
    {
      if ([[l stringValue] length] == 0) continue;
      NSRect in = [l convertRect: [l bounds] toView: top];
      if (!NSContainsRect(NSInsetRect([top bounds], -0.01, -0.01), in) || NSWidth([l bounds]) + 0.5 < [[l cell] cellSize].width)
        {
          printf("     \"%s\" needs %g, has %s\n", [[l stringValue] UTF8String], [[l cell] cellSize].width, [NSStringFromRect(in) UTF8String]);
          return NO;
        }
    }
  return [labels count] > 42;
}

static void Popover(BOOL monday)
{
  NSView<TRDatePicking> *p = Load(@"<column style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"popover\" show=\"date-time\" bind-value=\"due\" "
                                  @"bind-enabled=\"on\" min=\"2026-10-10 09:30\" max=\"2027-03-20\" action=\"changed:\" a11y-label=\"Due\"/></column>");
  Expect("it loads", p != nil);
  if (p == nil) return;
  Set(@"2027-01-15 14:06");
  Turn();
  Expect("a button that says what it does", Said(p, @"Show calendar") != nil && Panel() == nil);

  Click(Said(p, @"Show calendar"));
  Expect("it opens the month, with the keyboard", Panel() != nil && [Panel() isKeyWindow] && Month() != (NSView *)Panel());
  if (Month() == nil) return;
  NSArray *rows = Rows(Month());
  Expect(monday ? "Monday first" : "Sunday first", [rows count] == 7
         && [rows[0] isEqualToString: monday ? @"Mo Di Mi Do Fr Sa So" : @"Sun Mon Tue Wed Thu Fri Sat"]
         && [rows[1] isEqualToString: monday ? @". . . . 1 2 3" : @". . . . . 1 2"]
         && [rows[6] isEqualToString: monday ? @". . . . . . ." : @"31 . . . . . ."]);
  if (gFail) printf("     %s\n", [[rows componentsJoinedByString: @" / "] UTF8String]);
  Expect("the day picked, said in full", [Said(Month(), @", selected").tr_accessibilityLabel hasPrefix: monday ? @"Freitag, 15. Januar 2027" : @"Friday, January 15, 2027"]);
  Expect("the month's buttons too", Said(Month(), @"Previous month") && Said(Month(), @"Next month"));
  Expect("nothing is cut off", Fits(Month()));

  NSString *(^d)(int, int, int) = ^(int y, int m, int day) {
    NSArray *de = @[ @"Januar", @"Februar", @"März", @"Oktober", @"November", @"Dezember" ], *en = @[ @"January", @"February", @"March", @"October", @"November", @"December" ];
    NSUInteger i = (NSUInteger)(m <= 3 ? m - 1 : m - 7);
    NSDateFormatter *f = [NSDateFormatter new];
    [f setLocale: [[NSLocale alloc] initWithLocaleIdentifier: monday ? @"de_DE" : @"en_US"]];
    [f setDateFormat: @"EEEE"];
    NSString *wd = [f stringFromDate: Date([NSString stringWithFormat: @"%d-%02d-%02d 12:00", y, m, day])];
    return monday ? [NSString stringWithFormat: @"%@, %d. %@ %d", wd, day, de[i], y] : [NSString stringWithFormat: @"%@, %@ %d, %d", wd, en[i], day, y];
  };
  Key(NSRightArrowFunctionKey);
  Expect("Right: a day on", At(d(2027, 1, 16)));
  Expect("...and what has the keyboard says so", [Month().tr_accessibilityLabel hasPrefix: d(2027, 1, 16)]);
  Key(NSLeftArrowFunctionKey);
  Key(NSLeftArrowFunctionKey);
  Expect("Left: a day back", At(d(2027, 1, 14)));
  Key(NSDownArrowFunctionKey);
  Expect("Down: a week on", At(d(2027, 1, 21)));
  Key(NSUpArrowFunctionKey);
  Key(NSUpArrowFunctionKey);
  Expect("Up: a week back", At(d(2027, 1, 7)));
  Key(NSHomeFunctionKey);
  Expect("Home: the week's first day", At(monday ? d(2027, 1, 4) : d(2027, 1, 3)));
  Key(NSEndFunctionKey);
  Expect("End: its last", At(monday ? d(2027, 1, 10) : d(2027, 1, 9)));
  Key(NSPageUpFunctionKey);
  Expect("Page Up: a month back, over the new year", At(monday ? d(2026, 12, 10) : d(2026, 12, 9)));
  Key(NSPageDownFunctionKey);
  for (int i = 0; i < 2; i++) Key(NSUpArrowFunctionKey);
  Expect("arrows go over it too", At(monday ? d(2026, 12, 27) : d(2026, 12, 26)));
  for (int i = 0; i < 4; i++) Key(NSPageUpFunctionKey);
  Expect("min=: it stops there", At(d(2026, 10, 10)));
  Key(NSLeftArrowFunctionKey);
  Expect("...and no arrow passes it", At(d(2026, 10, 10)));
  Expect("the day before says it can't be picked", [Said(Month(), monday ? @" 9. Oktober" : @"October 9").tr_accessibilityLabel hasSuffix: @"unavailable"]);
  Click(Said(Month(), @"Previous month"));
  Expect("no month before it", At(d(2026, 10, 10)));
  Click(Said(Month(), monday ? @" 9. Oktober" : @"October 9"));
  Expect("a click on a day out of range does nothing", Panel() != nil && Quiet());
  Expect("nothing is written on the way", Quiet() && Is(@"2027-01-15 14:06"));
  Key(0x1b);
  Expect("Escape: closed, nothing changed", Panel() == nil && Quiet() && Is(@"2027-01-15 14:06"));
  Expect("...and the field has the keyboard", [gWin isKeyWindow] && [gWin firstResponder] == p);

  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  Expect("Alt and Down opens it, on the day it shows", Panel() != nil && At(d(2027, 1, 15)));
  Key(NSDownArrowFunctionKey);
  Key('\r');
  Expect("Return picks: the time of day kept", Panel() == nil && Is(@"2027-01-22 14:06"));
  Expect("...one action, one write", Once() && [gOwner.heard isEqual: @[ @"2027-01-22 14:06" ]]);

  Set(@"2027-01-15 14:06");
  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  Click(Said(Month(), @"Next month"));
  Expect("Next month", At(d(2027, 2, 15)) && Quiet());
  Click(Said(Month(), monday ? @" 28. Februar" : @"February 28"));
  Expect("a click picks", Panel() == nil && Is(@"2027-02-28 14:06") && Once());

  Set(@"2026-10-20 08:00");
  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  Click(Said(Month(), monday ? @" 10. Oktober" : @"October 10"));
  Expect("the first day at 8:00 is before min=: its 9:30", Is(@"2026-10-10 09:30") && Once());

  /* No date yet: the field shows today, and picking today is a pick. */
  p.minDate = p.maxDate = nil;
  gOwner.model.due = nil;
  [TRLoader applyPendingBindings];
  gOwner.model.writes = 0;
  [gOwner.heard removeAllObjects];
  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  Expect("today says so", [Said(Month(), @"selected, today").tr_accessibilityLabel length] > 0);
  Key(' ');
  Expect("no date: picking today writes it", gOwner.model.due != nil && Once());

  /* Right to left: what's ahead is at the left. */
  p = Load(@"<column dir=\"rtl\" style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"popover\" bind-value=\"due\" "
           @"bind-enabled=\"on\" action=\"changed:\" a11y-label=\"Due\"/></column>");
  Set(@"2027-01-15 14:06");
  [gWin makeFirstResponder: p];
  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  TRBoxView *first = Said(Month(), monday ? @" 15. Januar" : @"January 15"), *next = Said(Month(), monday ? @" 16. Januar" : @"January 16");
  Expect("right to left: the next day is at the left", NSMinX([next frame]) < NSMinX([first frame]));
  Expect("...and so is the next month's button", NSMinX([Said(Month(), @"Next month") frame]) < NSMinX([Said(Month(), @"Previous month") frame])
         && [[[Said(Month(), @"Next month") subviews] firstObject] mirrored]);
  Key(NSLeftArrowFunctionKey);
  Expect("...Left is a day on", At(d(2027, 1, 16)));
  Key(0x1b);

  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  gOwner.model.on = NO;
  [TRLoader applyPendingBindings];
  Turn();
  Expect("bind-enabled= off closes it", Panel() == nil && Quiet());
  Click(Said(p, @"Show calendar"));
  Expect("...and it doesn't open", Panel() == nil);
  gOwner.model.on = YES;
  [TRLoader applyPendingBindings];
  [gWin makeFirstResponder: p];
  KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
  Expect("on again", Panel() != nil);
  Load(@"<column><label>another page</label></column>");
  Turn();
  Expect("another page: gone with its field", Panel() == nil && [gWin isKeyWindow]);
}

static void Inline(BOOL monday)
{
  NSView<TRDatePicking> *p = Load(@"<column style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"inline\" show=\"date-time\" bind-value=\"due\" "
                                  @"bind-enabled=\"on\" action=\"changed:\" a11y-label=\"Due\"/></column>");
  Expect("inline: it loads", p != nil);
  if (p == nil) return;
  Set(@"2027-01-15 14:06");
  NSView *month = [p subviews][0], *time = [p subviews][1];
  [gWin makeFirstResponder: month];
  Turn();
  Expect("nothing is cut off in the page", Fits(month));
  Expect("the time is under it", [time conformsToProtocol: @protocol(TRDatePicking)] && [[(id<TRDatePicking>)time dateValue] isEqual: p.dateValue]);
  Key(NSRightArrowFunctionKey);
  Key(NSPageDownFunctionKey);
  Expect("the arrows write nothing", Quiet() && Is(@"2027-01-15 14:06") && At(monday ? @"Dienstag, 16. Februar 2027" : @"Tuesday, February 16, 2027"));
  Key(' ');
  Expect("Space picks, the time of day kept", Is(@"2027-02-16 14:06") && Once());
  Expect("...and the time follows", [[(id<TRDatePicking>)time dateValue] isEqual: p.dateValue]);
  [gOwner.heard removeAllObjects];
  gOwner.model.writes = 0;
  [gWin makeFirstResponder: time];
  Turn();
  Key(NSUpArrowFunctionKey);
  Expect("the time is the picker's too", Is(@"2027-02-16 15:06") && Once());
  Set(@"2026-11-03 10:00");
  Expect("the model's date shows", Said(month, @"November") != nil && [Said(month, @", selected").tr_accessibilityLabel rangeOfString: @"3"].length);
  p = Load(@"<column style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"inline\" bind-value=\"due\" a11y-label=\"Due\"/></column>");
  Expect("a date alone has no time under it", p != nil && [[p subviews] count] == 1);
}

/* The picked day's fill, in the first and in the last column. */
static void Pixels(void)
{
  TRRolePack *pack = [TRRolePack packWithComponentsString: @"<components roles-version=\"1\"><kind element=\"date-picker\" name=\"part-active\">background-color: #c00000; color: #c00000</kind>"
                      @"<kind element=\"date-picker\" name=\"part\">border-radius: 0; padding: 1px 2px</kind></components>" name: @"p" error: NULL];
  [TRRolePack registerPack: pack forTheme: [TRRolePack activeThemeName]];
  NSView<TRDatePicking> *p = Load(@"<column style=\"align-items: flex-start\"><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"popover\" bind-value=\"due\" a11y-label=\"Due\"/></column>");
  [gWin makeFirstResponder: p];
  NSInteger wide[2] = { 0, 0 };
  CGFloat cell = 0, scale = 1;
  for (int i = 0; i < 2; i++)
    {
      Set(@"2027-01-13 12:00");
      KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
      Key(i ? NSEndFunctionKey : NSHomeFunctionKey);
      Key(' ');
      KeyTo(gWin, NSDownArrowFunctionKey, NSEventModifierFlagOption);
      TRBoxView *on = Said(Month(), @", selected");
      wide[i] = on ? FillWidth(Month(), on) : 0;
      cell = NSWidth([on bounds]);
      NSBitmapImageRep *rep = [[Panel() contentView] bitmapImageRepForCachingDisplayInRect: [[Panel() contentView] bounds]];
      scale = [rep pixelsWide] / NSWidth([[Panel() contentView] bounds]);
      Expect(i ? "the last column fits" : "the first column fits", Fits(Month()));
      Key(0x1b);
    }
  printf("     a cell of %g points at %gx: %ld and %ld pixels filled\n", cell, scale, (long)wide[0], (long)wide[1]);
  Expect("the day's fill is as wide in the first and the last column, and whole", labs(wide[0] - wide[1]) <= 1 && wide[0] >= (NSInteger)((cell - 5) * scale));
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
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
      gOwner.model.on = YES;
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 300, 500, 400) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin makeKeyAndOrderFront: nil];
#ifdef GNUSTEP
      BOOL monday = [[[NSLocale currentLocale] localeIdentifier] hasPrefix: @"de"];
      printf("     %s\n", [[[NSLocale currentLocale] localeIdentifier] UTF8String]);
      [NSApp setDelegate: (id)gOwner];
      Popover(monday);
      Inline(monday);
      Pixels();
#else
      Expect("a plain field for now", Load(@"<column><date-picker id=\"p\" no-outlet=\"yes\" calendar=\"popover\" bind-value=\"due\"/></column>") != nil);
#endif
      struct { NSString *src, *says; } bad[] = {
        { @"<column><date-picker calendar=\"yes\"/></column>", @"popover or inline" },
        { @"<column><date-picker calendar=\"inline\" show=\"time\"/></column>", @"picks a day" },
      };
      for (NSUInteger i = 0; i < sizeof bad / sizeof *bad; i++)
        {
          Load(bad[i].src);
          Expect([[@"an error: " stringByAppendingString: bad[i].src] UTF8String], [[gError localizedDescription] rangeOfString: bad[i].says].length > 0);
        }
      [gWin close];
    }
  printf("%s\n", gFail ? "DATECALENDAR FAIL" : "DATECALENDAR OK");
  return gFail ? 1 : 0;
}
