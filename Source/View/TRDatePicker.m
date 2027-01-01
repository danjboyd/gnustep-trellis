/* TRDatePicker.m - see TRDatePicker.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDatePicker+Internal.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRValueControls.h"
#import "TRMarkup+Internal.h"
#import "TRPopover.h"
#import "TRIcon.h"

static NSCalendar *TRGregorian(NSTimeZone *zone)
{
  NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [c setTimeZone: zone ?: [NSTimeZone localTimeZone]];
  return c;
}

#ifndef GNUSTEP

@interface TRNativeDatePicker : NSDatePicker <TRDatePicking>
@end
@implementation TRNativeDatePicker
@dynamic dateValue, minDate, maxDate, locale, timeZone, enabled, target, action;
@end

/* The calendar waits for a run on macOS: a field until then. */
NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time, TRDateCalendar calendar)
{
  (void)calendar;
  TRNativeDatePicker *p = [[TRNativeDatePicker alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)];
  [p setDatePickerStyle: NSDatePickerStyleTextFieldAndStepper];
  [p setDatePickerElements: (date ? NSDatePickerElementFlagYearMonthDay : 0) | (time ? NSDatePickerElementFlagHourMinute : 0)];
  [p setDateValue: [NSDate date]];
  return p;
}

#else

/* A declaration's value: the labels are leaves, which take no colour from
   the box round them. */
static NSString *TRCSSValue(NSString *css, NSString *name)
{
  for (NSString *d in [css componentsSeparatedByString: @";"])
    {
      NSRange c = [d rangeOfString: @":"];
      if (c.location == NSNotFound) continue;
      NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
      if ([[[d substringToIndex: c.location] stringByTrimmingCharactersInSet: ws] isEqualToString: name])
        return [[d substringFromIndex: NSMaxRange(c)] stringByTrimmingCharactersInSet: ws];
    }
  return nil;
}

/* One part of the date, or the text between two. */
@interface TRDatePart : NSObject
{
@public
  unichar letter;       /* the pattern's: y M d H h k K m a; 0: text */
  NSString *pattern;    /* its run: "MM" */
  TRBoxView *box;
  NSTextField *label;
  NSString *css;        /* its box's look now */
}
@end
@implementation TRDatePart
@end

/* What a screen reader says, from Trellis's own table (Trellis.strings in
   its bundle), or the English when there's none. */
static NSString *TRText(NSString *key)
{
  NSBundle *b = [NSBundle bundleForClass: [TRBoxView class]] ?: [NSBundle mainBundle];
  return NSLocalizedStringFromTableInBundle(key, @"Trellis", b, @"A part of a date") ?: key;
}

/* A box with one label or icon in it, in this look and no other. */
static void TRLook(TRBoxView *box, NSView *inside, NSString *css, NSString *color)
{
  box.node.style = [TRStyle new];   /* instead of the old look, not on top of it */
  [box setStyleDeclarations: css];
  NSColor *c = TRColorFromCSS(color);
  if (c == nil) return;
  if ([inside isKindOfClass: [TRIconImageView class]]) [(TRIconImageView *)inside setIconColor: c];
  else if (![c isEqual: [(NSTextField *)inside textColor]]) [(NSTextField *)inside setTextColor: c];
}

static NSTextField *TRPlainLabel(NSString *text)
{
  NSTextField *l = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [l setEditable: NO];
  [l setSelectable: NO];
  [l setBezeled: NO];
  [l setBordered: NO];
  [l setDrawsBackground: NO];
  [l setStringValue: text];
  return l;
}

static TRBoxView *TRIconBox(NSString *icon, NSString *name)
{
  TRIconImageView *i = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, 14, 14)];
  i.iconName = icon;
  TRBoxView *b = [TRBoxView boxWithStyle: @""];
  [b addSubview: i style: @"width: 14px; height: 14px; flex-shrink: 0"];
  b.tr_accessibilityLabel = name;
  b.tr_accessibilityRole = @"button";
  return b;
}

/* ---- A month to pick a day from ---- */

/* A day as the number 20260806; 0 for none. */
typedef NSInteger TRDay;
static TRDay TRDayOf(NSInteger y, NSInteger m, NSInteger d) { return y * 10000 + m * 100 + d; }
static TRDay TRDayFrom(NSDate *date, NSTimeZone *zone)
{
  if (date == nil) return 0;
  NSDateComponents *c = [TRGregorian(zone) components: NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay fromDate: date];
  return TRDayOf([c year], [c month], [c day]);
}
/* 0 for Sunday. */
static NSInteger TRWeekday(TRDay k)
{
  static const int t[] = { 0, 3, 2, 5, 0, 3, 5, 1, 4, 6, 2, 4 };
  NSInteger y = k / 10000, m = k / 100 % 100, d = k % 100;
  if (m < 3) y--;
  return (y + y / 4 - y / 100 + y / 400 + t[m - 1] + d) % 7;
}
static TRDay TRMonthsOn(TRDay k, NSInteger by)
{
  NSInteger n = (k / 10000) * 12 + k / 100 % 100 - 1 + by;
  if (n < 12 || n >= 120000) return k;   /* the years 1 to 9999 */
  NSInteger y = n / 12, m = n % 12 + 1;
  return TRDayOf(y, m, MIN(k % 100, TRDaysIn(m, y)));
}
static TRDay TRDaysOn(TRDay k, NSInteger by)
{
  NSInteger d = k % 100 + by, days = TRDaysIn(k / 100 % 100, k / 10000);
  TRDay first = k - k % 100 + 1, to = TRMonthsOn(first, d < 1 ? -1 : (d > days ? 1 : 0));
  if (d >= 1 && d <= days) return first + d - 1;
  if (to == first) return k;
  return d > days ? to + d - days - 1 : to + TRDaysIn(to / 100 % 100, to / 10000) + d - 1;
}

/* The date with another day, its time of day kept, and in the range. */
static NSDate *TRDateOn(TRDay k, NSDate *date, NSTimeZone *zone, NSDate *lo, NSDate *hi)
{
  NSCalendar *cal = TRGregorian(zone);
  NSDateComponents *c = [cal components: NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond fromDate: date];
  [c setYear: k / 10000];
  [c setMonth: k / 100 % 100];
  [c setDay: k % 100];
  NSDate *d = [cal dateFromComponents: c] ?: date;
  if (lo && [d compare: lo] == NSOrderedAscending) d = lo;
  if (hi && [d compare: hi] == NSOrderedDescending) d = hi;
  return d;
}

/* One view for the keyboard and the mouse; the arrows move a mark of their
   own, and only a pick says anything. */
@interface TRMonthView : TRBoxView
- (instancetype)initWithLocale:(NSLocale *)locale zone:(NSTimeZone *)zone;
@property (nonatomic) TRDay picked, lowest, highest;
@property (nonatomic, getter=isEnabled) BOOL enabled;
@property (nonatomic, copy) void (^onPick)(TRDay day);
/* The least it needs, for a pop-over. */
@property (nonatomic, readonly) CGFloat leastWidth;
@end

@implementation TRMonthView
{
  TRDay _mark, _first;              /* the keyboard's day; the shown month's first */
  NSInteger _weekStart;             /* 0 for Sunday */
  NSDateFormatter *_title, *_full;
  NSNumberFormatter *_number;
  NSTimeZone *_zone;
  NSTextField *_heading;
  TRBoxView *_before, *_after;
  NSArray<TRBoxView *> *_cells;     /* 42, a week after another */
  NSArray<NSTextField *> *_labels;
  NSMutableArray<NSString *> *_looks;
  TRDay _days[42];
  CGFloat _cellWidth;
}

- (NSDateFormatter *)tr_formatter:(NSString *)template or:(NSString *)plain locale:(NSLocale *)locale
{
  NSDateFormatter *f = [NSDateFormatter new];
  [f setLocale: locale];
  [f setCalendar: TRGregorian(_zone)];
  [f setTimeZone: _zone ?: [NSTimeZone localTimeZone]];
  NSString *s = [NSDateFormatter dateFormatFromTemplate: template options: 0 locale: locale];
  [f setDateFormat: [s length] ? s : plain];
  return f;
}

- (instancetype)initWithLocale:(NSLocale *)wanted zone:(NSTimeZone *)zone
{
  if ((self = [super initWithStyle: @"flex-direction: column; gap: 2px"]) == nil) return nil;
  NSLocale *locale = wanted ?: [NSLocale currentLocale];
  _zone = zone;
  _enabled = YES;
  /* gnustep-base gives the current locale's, whatever the calendar's is set
     to (docs/known-issues.md). */
  NSCalendar *cal = wanted ? TRGregorian(zone) : [NSCalendar currentCalendar];
  if (wanted) [cal setLocale: wanted];
  _weekStart = (NSInteger)([cal firstWeekday] + 6) % 7;
  _title = [self tr_formatter: @"yMMMM" or: @"MMMM y" locale: locale];
  _full = [self tr_formatter: @"yMMMMEEEEd" or: @"EEEE d MMMM y" locale: locale];
  _number = [NSNumberFormatter new];
  [_number setLocale: locale];
  _looks = [NSMutableArray array];

  _heading = TRPlainLabel(@"");
  _before = TRIconBox(@"chevron-left", TRText(@"Previous month"));
  _after = TRIconBox(@"chevron-right", TRText(@"Next month"));
  TRBoxView *head = [TRBoxView boxWithStyle: @"flex-direction: row; align-items: center; margin-bottom: 4px"];
  TRBoxView *mid = [TRBoxView boxWithStyle: @"flex-direction: row; justify-content: center"];
  [mid addSubview: _heading style: @""];
  [head addSubview: _before style: @"flex-shrink: 0"];
  [head addSubview: mid style: @"flex: 1 1 0; min-width: 0"];
  [head addSubview: _after style: @"flex-shrink: 0"];
  [self addSubview: head style: @""];

  NSArray *names = [_title shortStandaloneWeekdaySymbols];
  if ([names count] != 7) names = [_title shortWeekdaySymbols];
  _cellWidth = 30;
  NSMutableArray *heads = [NSMutableArray array];
  for (NSInteger i = 0; i < 7 && [names count] == 7; i++)
    {
      NSTextField *l = TRPlainLabel(names[(NSUInteger)((i + _weekStart) % 7)]);
      [heads addObject: l];
      _cellWidth = MAX(_cellWidth, ceil([[l cell] cellSize].width) + 10);
    }
  TRBoxView *row = [TRBoxView boxWithStyle: @"flex-direction: row"];
  for (NSTextField *l in heads)
    {
      TRBoxView *b = [TRBoxView boxWithStyle: @""];
      [b addSubview: l style: @""];
      TRLook(b, l, [self tr_cell: @""], @"GrayText");
      [row addSubview: b style: @"flex: 1 0 0"];
    }
  if ([heads count]) [self addSubview: row style: @""];

  NSMutableArray *cells = [NSMutableArray array], *labels = [NSMutableArray array];
  for (int w = 0; w < 6; w++)
    {
      row = [TRBoxView boxWithStyle: @"flex-direction: row"];
      for (int i = 0; i < 7; i++)
        {
          NSTextField *l = TRPlainLabel(@"");
          TRBoxView *b = [TRBoxView boxWithStyle: @""];
          [b addSubview: l style: @""];
          [row addSubview: b style: @"flex: 1 0 0"];
          [cells addObject: b];
          [labels addObject: l];
          [_looks addObject: @"none yet"];
        }
      [self addSubview: row style: @""];
    }
  _cells = cells;
  _labels = labels;
  return self;
}

- (CGFloat)leastWidth { return _cellWidth * 7; }

- (NSString *)tr_cell:(NSString *)more
{
  return [NSString stringWithFormat: @"%@; flex: 1 0 0; min-width: %gpx; justify-content: center; border: 2px solid transparent; %@",
          TRResolvedKindCSS(@"date-picker", @"part") ?: @"", _cellWidth, more];
}

- (TRDay)tr_within:(TRDay)k
{
  if (_lowest && k < _lowest) k = _lowest;
  if (_highest && k > _highest) k = _highest;
  return k;
}

- (void)setPicked:(TRDay)k
{
  if (k == _picked) return;
  _picked = k;
  _mark = [self tr_within: k];
  [self tr_show];
}
- (void)setLowest:(TRDay)k { _lowest = k; _mark = [self tr_within: _mark]; [self tr_show]; }
- (void)setHighest:(TRDay)k { _highest = k; _mark = [self tr_within: _mark]; [self tr_show]; }
- (void)setEnabled:(BOOL)on
{
  if (on == _enabled) return;
  _enabled = on;
  if (!on && [[self window] firstResponder] == self) [[self window] makeFirstResponder: nil];
  [self tr_show];
}
/* Which way it runs is known only now. */
- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self tr_show];
}

/* The month before or after, if it has a day to pick. */
- (BOOL)tr_has:(NSInteger)by
{
  TRDay to = TRMonthsOn(_first, by);
  if (!_enabled || to == _first) return NO;
  return by < 0 ? !_lowest || TRMonthsOn(to, 1) > _lowest : !_highest || to <= _highest;
}

- (void)tr_show
{
  if (_mark == 0) return;
  BOOL focused = [[self window] firstResponder] == self && _enabled;
  TRDay first = _mark - _mark % 100 + 1, today = TRDayFrom([NSDate date], _zone);
  NSDate *noon = [NSDate dateWithTimeIntervalSinceReferenceDate: 43200];
  if (first != _first)
    {
      _first = first;
      [_heading setStringValue: [_title stringFromDate: TRDateOn(first, noon, _zone, nil, nil)] ?: @""];
      [(TRBoxView *)[_heading superview] invalidateSubview: _heading];
    }
  NSString *field = TRCSSValue(TRResolvedKindCSS(@"date-picker", @"default"), @"color") ?: @"CanvasText";
  NSString *active = TRResolvedKindCSS(@"date-picker", @"part-active") ?: @"";
  for (int i = 0; i < 2; i++)
    {
      TRBoxView *b = i ? _after : _before;
      TRIconImageView *icon = (TRIconImageView *)[[b subviews] firstObject];
      BOOL rtl = [self tr_isRightToLeft];
      if (icon.mirrored != rtl) icon.mirrored = rtl;
      TRLook(b, icon, [(TRResolvedKindCSS(@"date-picker", @"part") ?: @"") stringByAppendingString: @"; flex-shrink: 0; padding: 4px 8px"],
             [self tr_has: i ? 1 : -1] ? field : @"GrayText");
    }
  NSInteger lead = (TRWeekday(first) - _weekStart + 7) % 7, count = TRDaysIn(first / 100 % 100, first / 10000);
  for (NSInteger i = 0; i < 42; i++)
    {
      TRBoxView *b = _cells[(NSUInteger)i];
      NSTextField *l = _labels[(NSUInteger)i];
      TRDay k = i >= lead && i < lead + count ? first + i - lead : 0;
      BOOL can = k && _enabled && [self tr_within: k] == k, on = k && k == _picked;
      if (k != _days[i] || [_looks[(NSUInteger)i] isEqualToString: @"none yet"])
        {
          _days[i] = k;
          [l setStringValue: k ? ([_number stringFromNumber: @(k % 100)] ?: @"") : @""];
          [b invalidateSubview: l];
        }
      NSString *edge = focused && k && k == _mark ? (on ? @"CanvasText" : @"AccentColor") : (k && k == today ? @"var(--tr-border)" : nil);
      NSString *css = [self tr_cell: [NSString stringWithFormat: @"%@%@", on && _enabled ? [active stringByAppendingString: @"; "] : @"",
                                      edge ? [NSString stringWithFormat: @"border-color: %@", edge] : @""]];
      NSString *color = on && _enabled ? (TRCSSValue(active, @"color") ?: @"AccentColorText") : (can ? field : @"GrayText");
      NSString *look = [NSString stringWithFormat: @"%@|%@", css, color];
      if (![look isEqualToString: _looks[(NSUInteger)i]])
        {
          _looks[(NSUInteger)i] = look;
          TRLook(b, l, css, color);
        }
      if (k == 0) { b.tr_accessibilityLabel = nil; b.tr_accessibilityRole = TRAccessibilityRoleNone; continue; }
      NSMutableArray *says = [NSMutableArray arrayWithObject: [_full stringFromDate: TRDateOn(k, noon, _zone, nil, nil)] ?: @""];
      if (on) [says addObject: TRText(@"selected")];
      if (k == today) [says addObject: TRText(@"today")];
      if (!can) [says addObject: TRText(@"unavailable")];
      b.tr_accessibilityLabel = [says componentsJoinedByString: @", "];
      b.tr_accessibilityRole = @"button";
      if (k == _mark) self.tr_accessibilityLabel = b.tr_accessibilityLabel;   /* it has the keyboard, not the day */
    }
}

- (void)tr_markTo:(TRDay)k
{
  _mark = [self tr_within: k];
  [self tr_show];
}
- (void)tr_pick
{
  if (_enabled && _onPick && [self tr_within: _mark] == _mark) _onPick(_mark);
}

- (BOOL)acceptsFirstResponder { return _enabled; }
- (BOOL)canBecomeKeyView { return _enabled && ![self isHiddenOrHasHiddenAncestor] && [self window] != nil; }
- (BOOL)becomeFirstResponder
{
  BOOL ok = [super becomeFirstResponder];
  if (ok) [self performSelector: @selector(tr_show) withObject: nil afterDelay: 0];
  return ok;
}
- (BOOL)resignFirstResponder
{
  BOOL ok = [super resignFirstResponder];
  if (ok) [self performSelector: @selector(tr_show) withObject: nil afterDelay: 0];
  return ok;
}
- (NSView *)hitTest:(NSPoint)p { return [super hitTest: p] ? self : nil; }
- (BOOL)tr_press:(NSEvent *)event in:(NSView *)v { return NSPointInRect([v convertPoint: [event locationInWindow] fromView: nil], [v bounds]); }

- (void)mouseDown:(NSEvent *)event
{
  if (!_enabled) return;
  [[self window] makeFirstResponder: self];
  for (int i = 0; i < 2; i++)
    if ([self tr_press: event in: i ? _after : _before])
      {
        if ([self tr_has: i ? 1 : -1]) [self tr_markTo: TRMonthsOn(_mark, i ? 1 : -1)];
        return;
      }
  for (NSUInteger i = 0; i < 42; i++)
    if (_days[i] && [self tr_within: _days[i]] == _days[i] && [self tr_press: event in: _cells[i]])
      {
        [self tr_markTo: _days[i]];
        [self tr_pick];
        return;
      }
}

- (void)keyDown:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  if (m != 0 || !_enabled) { [super keyDown: event]; return; }
  NSInteger ahead = [self tr_isRightToLeft] ? -1 : 1, into = (TRWeekday(_mark) - _weekStart + 7) % 7;
  switch (c)
    {
    case NSLeftArrowFunctionKey: [self tr_markTo: TRDaysOn(_mark, -ahead)]; return;
    case NSRightArrowFunctionKey: [self tr_markTo: TRDaysOn(_mark, ahead)]; return;
    case NSUpArrowFunctionKey: [self tr_markTo: TRDaysOn(_mark, -7)]; return;
    case NSDownArrowFunctionKey: [self tr_markTo: TRDaysOn(_mark, 7)]; return;
    case NSPageUpFunctionKey: [self tr_markTo: TRMonthsOn(_mark, -1)]; return;
    case NSPageDownFunctionKey: [self tr_markTo: TRMonthsOn(_mark, 1)]; return;
    case NSHomeFunctionKey: [self tr_markTo: TRDaysOn(_mark, -into)]; return;
    case NSEndFunctionKey: [self tr_markTo: TRDaysOn(_mark, 6 - into)]; return;
    case ' ': case '\r': case 3: [self tr_pick]; return;
    }
  [super keyDown: event];
}
@end

@interface TRDateField : TRBoxView <TRDatePicking>
- (void)tr_setShowsDate:(BOOL)date time:(BOOL)time;
- (void)tr_opensCalendar;   /* calendar="popover" */
@end

@implementation TRDateField
{
  BOOL _date, _time;
  NSMutableArray<TRDatePart *> *_parts;
  TRDatePart *_active;
  NSString *_typed;      /* digits typed into the active part, not a value yet */
  TRStepper *_stepper;
  NSDateFormatter *_formatter;
  BOOL _opens;
  TRBoxView *_opener;
  TRPopover *_popover;   /* not in the view tree: it has a window of its own */
  TRMonthView *_month;
}
@synthesize dateValue = _dateValue, minDate = _minDate, maxDate = _maxDate, locale = _locale, timeZone = _timeZone;
@synthesize enabled = _enabled, target = _target, action = _action;

- (void)tr_setShowsDate:(BOOL)date time:(BOOL)time
{
  _date = date;
  _time = time;
  _enabled = YES;
  _dateValue = [NSDate date];
  [self tr_rebuild];
}

- (void)tr_opensCalendar
{
  _opens = YES;
  [self tr_rebuild];
}

/* "d.M.y, HH:mm" as parts, from the locale. */
- (NSString *)tr_format
{
  NSString *want = _date ? (_time ? @"yMdjm" : @"yMd") : @"jm";
  NSString *f = [NSDateFormatter dateFormatFromTemplate: want options: 0 locale: _locale ?: [NSLocale currentLocale]];
  return [f length] ? f : (_date ? (_time ? @"y-MM-dd HH:mm" : @"y-MM-dd") : @"HH:mm");   /* a base without ICU */
}

- (void)tr_add:(unichar)letter text:(NSString *)text
{
  if ([text length] == 0) return;
  TRDatePart *p = [TRDatePart new];
  p->letter = letter;
  p->pattern = text;
  p->label = TRPlainLabel(@"");
  p->box = [TRBoxView boxWithStyle: @""];
  [p->box addSubview: p->label style: @""];
  if (letter == 0)
    {
      /* Which way it runs is the box's; these marks would show as text. */
      for (NSString *mark in @[ @"\u200e", @"\u200f" ]) text = [text stringByReplacingOccurrencesOfString: mark withString: @""];
      [p->label setStringValue: text];
    }
  [self addSubview: p->box style: @""];
  [_parts addObject: p];
}

- (void)tr_rebuild
{
  unichar was = _active ? _active->letter : 0;
  for (TRDatePart *p in _parts) [p->box removeFromSuperview];
  [_stepper removeFromSuperview];
  [_opener removeFromSuperview];
  [_popover close];
  _parts = [NSMutableArray array];
  _active = nil;
  _typed = nil;
  _formatter = [NSDateFormatter new];
  [_formatter setLocale: _locale ?: [NSLocale currentLocale]];
  [_formatter setTimeZone: _timeZone ?: [NSTimeZone localTimeZone]];
  [self setStyleDeclarations: [@"flex-direction: row; align-items: center; " stringByAppendingString: TRResolvedKindCSS(@"date-picker", @"default") ?: @""]];
  NSString *f = [self tr_format];
  NSMutableString *between = [NSMutableString string];
  BOOL quoted = NO;
  for (NSUInteger i = 0, n = [f length]; i < n; )
    {
      unichar c = [f characterAtIndex: i];
      if (c == '\'')
        {
          if (i + 1 < n && [f characterAtIndex: i + 1] == '\'') { [between appendString: @"'"]; i += 2; continue; }
          quoted = !quoted;
          i++;
          continue;
        }
      if (quoted || !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')))
        {
          [between appendFormat: @"%C", c];
          i++;
          continue;
        }
      NSUInteger j = i;
      while (j < n && [f characterAtIndex: j] == c) j++;
      [self tr_add: 0 text: between];
      [between setString: @""];
      [self tr_add: c text: [f substringWithRange: NSMakeRange(i, j - i)]];
      i = j;
    }
  [self tr_add: 0 text: between];
  for (TRDatePart *p in _parts) if (p->letter == was && was != 0) _active = p;
  if (_stepper == nil)
    {
      /* For the mouse; the parts have the keyboard. */
      _stepper = [[TRStepper alloc] initWithFrame: NSMakeRect(0, 0, 19, 28)];
      [_stepper tr_setTabIndex: -1];
      [_stepper setTarget: self];
      [_stepper setAction: @selector(tr_stepped:)];
    }
  [self addSubview: _stepper style: @"margin-inline-start: 6px; flex-shrink: 0"];
  if (_opens)
    {
      _opener = TRIconBox(@"chevron-down", TRText(@"Show calendar"));
      [self addSubview: _opener style: @"padding: 4px 6px; flex-shrink: 0"];
    }
  [self tr_show];
}

/* ---- The calendar ---- */

- (void)tr_openCalendar
{
  if (!_opens || !_enabled || [self window] == nil || [_popover isShown]) return;
  [self tr_takeTyped];
  if (_popover == nil)
    {
      _popover = [[TRPopover alloc] initWithFrame: NSZeroRect];
      _popover.takesKeyboard = YES;
      _popover.anchorView = self;
    }
  [_month removeFromSuperview];
  _month = [[TRMonthView alloc] initWithLocale: _locale zone: _timeZone];
  _month.lowest = TRDayFrom(_minDate, _timeZone);
  _month.highest = TRDayFrom(_maxDate, _timeZone);
  _month.picked = TRDayFrom(_dateValue, _timeZone);
  __weak TRDateField *me = self;
  _month.onPick = ^(TRDay k) { [me tr_picked: k]; };
  TRBoxView *box = _popover.contentBox;
  [box setStyleDeclarations: [NSString stringWithFormat: @"flex-direction: column; padding: 8px; background-color: Canvas; "
                              @"border: 1px solid var(--tr-border); border-radius: var(--tr-radius-s); direction: %@; width: %gpx",
                              [self tr_isRightToLeft] ? @"rtl" : @"ltr", _month.leastWidth + 18]];
  [box addSubview: _month style: @""];
  [_popover show];
  if ([_popover isShown]) [[_month window] makeFirstResponder: _month];
}

/* Closed first: the action may take this field away. */
- (void)tr_picked:(TRDay)k
{
  [_popover close];
  _typed = nil;
  _dateValue = TRDateOn(k, _dateValue, _timeZone, _minDate, _maxDate);
  [self tr_show];
  /* Said even when it's the day it was: a model with no date shows today. */
  if (_action) [NSApp sendAction: _action to: _target from: self];
}

- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (w != [self window]) [_popover close];
  [super viewWillMoveToWindow: w];
}

/* ---- What it shows ---- */

- (NSDateComponents *)tr_components
{
  return [TRGregorian(_timeZone) components: NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay
                                             | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond
                                   fromDate: _dateValue];
}

- (NSString *)tr_text:(NSString *)pattern
{
  [_formatter setDateFormat: pattern];
  return [_formatter stringFromDate: _dateValue] ?: @"";
}

- (NSString *)tr_nameOf:(TRDatePart *)p
{
  switch (p->letter)
    {
    case 'y': return TRText(@"Year");
    case 'M': case 'L': return TRText(@"Month");
    case 'd': return TRText(@"Day");
    case 'm': return TRText(@"Minute");
    case 'a': return TRText(@"AM/PM");
    case 'H': case 'h': case 'K': case 'k': return TRText(@"Hour");
    }
  return nil;   /* a day period, an era: shown, not edited */
}

- (void)tr_show
{
  BOOL focused = [[self window] firstResponder] == self;
  [(TRIconImageView *)[[_opener subviews] firstObject] setIconColor: TRColorFromCSS(!_enabled ? @"GrayText"
    : (TRCSSValue(TRResolvedKindCSS(@"date-picker", @"default"), @"color") ?: @"CanvasText"))];
  NSString *plain = TRResolvedKindCSS(@"date-picker", @"part") ?: @"", *active = TRResolvedKindCSS(@"date-picker", @"part-active") ?: @"";
  for (TRDatePart *p in _parts)
    {
      BOOL on = p == _active && focused && _enabled;
      if (p->letter != 0)
        {
          NSString *text = on && _typed ? _typed : [self tr_text: p->pattern];
          if (![[p->label stringValue] isEqualToString: text])
            {
              [p->label setStringValue: text];
              [p->box invalidateSubview: p->label];
            }
          NSString *name = [self tr_nameOf: p];
          if (name)
            p->box.tr_accessibilityLabel = [NSString stringWithFormat: @"%@ %@", name, [self tr_text: p->letter == 'M' ? @"MMMM" : p->pattern]];
        }
      NSString *css = p->letter == 0 ? @"" : (on ? [NSString stringWithFormat: @"%@; %@", plain, active] : plain);
      if (![css isEqualToString: p->css])
        {
          /* Instead of the old look, not on top of it. */
          p->css = css;
          p->box.node.style = [TRStyle new];
          [p->box setStyleDeclarations: [@"flex-shrink: 0; " stringByAppendingString: css]];
        }
      NSColor *c = on ? TRColorFromCSS(TRCSSValue(active, @"color") ?: @"AccentColorText")
                      : TRColorFromCSS(!_enabled ? @"GrayText" : (TRCSSValue(TRResolvedKindCSS(@"date-picker", @"default"), @"color") ?: @"CanvasText"));
      if (c && ![c isEqual: [p->label textColor]]) [p->label setTextColor: c];
    }
}

- (void)setDateValue:(NSDate *)d
{
  if (d == nil) d = [NSDate date];
  if ([d isEqual: _dateValue]) return;
  _dateValue = [d copy];
  _typed = nil;
  _month.picked = TRDayFrom(_dateValue, _timeZone);
  [self tr_show];
}
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; [self tr_rebuild]; }
- (void)setTimeZone:(NSTimeZone *)z { _timeZone = [z copy]; [self tr_rebuild]; }
- (void)setEnabled:(BOOL)on
{
  if (on == _enabled) return;
  _enabled = on;
  [_stepper setEnabled: on];
  if (!on) [_popover close];
  if (!on && [[self window] firstResponder] == self) [[self window] makeFirstResponder: nil];
  [self tr_show];
}

/* ---- Changing it ---- */

- (void)tr_change:(NSDateComponents *)c
{
  [c setDay: MIN([c day], TRDaysIn([c month], [c year]))];
  NSDate *d = [TRGregorian(_timeZone) dateFromComponents: c];
  if (d == nil) return;
  if (_minDate && [d compare: _minDate] == NSOrderedAscending) d = _minDate;
  if (_maxDate && [d compare: _maxDate] == NSOrderedDescending) d = _maxDate;
  _typed = nil;
  if ([d isEqual: _dateValue]) { [self tr_show]; return; }
  _dateValue = [d copy];
  [self tr_show];
  if (_action) [NSApp sendAction: _action to: _target from: self];
}

/* The active part's lowest and highest numbers, and its own now. */
- (BOOL)tr_range:(NSInteger *)lo to:(NSInteger *)hi now:(NSInteger *)now in:(NSDateComponents *)c
{
  switch (_active ? _active->letter : 0)
    {
    case 'y': *lo = 1; *hi = 9999; *now = [c year]; return YES;
    case 'M': case 'L': *lo = 1; *hi = 12; *now = [c month]; return YES;
    case 'd': *lo = 1; *hi = TRDaysIn([c month], [c year]); *now = [c day]; return YES;
    case 'm': *lo = 0; *hi = 59; *now = [c minute]; return YES;
    case 'H': *lo = 0; *hi = 23; *now = [c hour]; return YES;
    case 'k': *lo = 1; *hi = 24; *now = [c hour] ?: 24; return YES;
    case 'h': *lo = 1; *hi = 12; *now = [c hour] % 12 ?: 12; return YES;
    case 'K': *lo = 0; *hi = 11; *now = [c hour] % 12; return YES;
    case 'a': *lo = 0; *hi = 1; *now = [c hour] >= 12; return YES;
    }
  return NO;
}

- (void)tr_put:(NSInteger)v in:(NSDateComponents *)c
{
  NSInteger half = [c hour] >= 12 ? 12 : 0;
  switch (_active->letter)
    {
    case 'y': [c setYear: v]; break;
    case 'M': case 'L': [c setMonth: v]; break;
    case 'd': [c setDay: v]; break;
    case 'm': [c setMinute: v]; break;
    case 'H': [c setHour: v]; break;
    case 'k': [c setHour: v % 24]; break;
    case 'h': case 'K': [c setHour: v % 12 + half]; break;
    case 'a': [c setHour: [c hour] % 12 + (v ? 12 : 0)]; break;
    }
  [self tr_change: c];
}

/* Round within the part, the others as they are. */
- (void)tr_step:(NSInteger)by
{
  [self tr_takeTyped];
  NSInteger lo, hi, now;
  NSDateComponents *c = [self tr_components];
  if (!_enabled || ![self tr_range: &lo to: &hi now: &now in: c]) return;
  NSInteger to = now + by;
  if (to > hi) to = lo;
  if (to < lo) to = hi;
  [self tr_put: to in: c];
}

- (void)tr_takeTyped
{
  if ([_typed length] == 0) { _typed = nil; return; }
  NSInteger v = [_typed integerValue], lo, hi, now;
  BOOL two = [_typed length] <= 2;
  NSDateComponents *c = [self tr_components];
  _typed = nil;
  if (![self tr_range: &lo to: &hi now: &now in: c]) return;
  if (_active->letter == 'y' && two) v += 2000;
  if (_active->letter == 'd' && v > hi && v <= 31) v = hi;
  if (v >= lo && v <= hi) [self tr_put: v in: c]; else [self tr_show];
}

/* Taken once no other digit could belong to it: "2" waits, for 20 or 25,
   but "4" is April. So a half-typed number is never written. */
- (void)tr_type:(NSInteger)digit
{
  NSInteger lo, hi, now;
  if (![self tr_range: &lo to: &hi now: &now in: [self tr_components]] || _active->letter == 'a') return;
  if (_active->letter == 'd') hi = 31;   /* the month may come after */
  if ([[_typed stringByAppendingFormat: @"%ld", (long)digit] integerValue] > hi) _typed = nil;
  _typed = [_typed ?: @"" stringByAppendingFormat: @"%ld", (long)digit];
  NSUInteger most = _active->letter == 'y' ? 4 : 2;
  if ([_typed length] < most && (_active->letter == 'y' || [_typed integerValue] * 10 <= hi)) { [self tr_show]; return; }
  TRDatePart *was = _active;
  [self tr_takeTyped];
  if (_active == was) [self tr_move: 1];
}

- (void)tr_move:(NSInteger)by
{
  NSUInteger i = _active ? [_parts indexOfObjectIdenticalTo: _active] : NSNotFound;
  if (i == NSNotFound) return;
  for (NSInteger j = (NSInteger)i + by; j >= 0 && j < (NSInteger)[_parts count]; j += by)
    if ([self tr_nameOf: _parts[(NSUInteger)j]]) { _active = _parts[(NSUInteger)j]; break; }
  [self tr_show];
}

- (void)tr_activateFirst
{
  for (TRDatePart *p in _parts) if (_active == nil && [self tr_nameOf: p]) _active = p;
}

- (void)tr_stepped:(TRStepper *)s
{
  NSInteger by = [s doubleValue] > 0 ? 1 : -1;
  [s setDoubleValue: 0];
  if ([[self window] firstResponder] != self) [[self window] makeFirstResponder: self];
  [self tr_activateFirst];
  [self tr_step: by];
}

/* ---- Mouse and keyboard ---- */

- (BOOL)acceptsFirstResponder { return _enabled; }
- (BOOL)canBecomeKeyView { return _enabled && ![self isHiddenOrHasHiddenAncestor] && [self window] != nil; }

/* The window has its new first responder after these return. */
- (BOOL)becomeFirstResponder
{
  BOOL ok = [super becomeFirstResponder];
  if (ok) { [self tr_activateFirst]; [self performSelector: @selector(tr_show) withObject: nil afterDelay: 0]; }
  return ok;
}
- (BOOL)resignFirstResponder
{
  [self tr_takeTyped];
  BOOL ok = [super resignFirstResponder];
  if (ok) [self performSelector: @selector(tr_show) withObject: nil afterDelay: 0];
  return ok;
}

- (NSView *)hitTest:(NSPoint)p
{
  NSView *v = [super hitTest: p];
  return v == nil || v == _stepper || [v isDescendantOf: _stepper] ? v : self;
}

- (void)mouseDown:(NSEvent *)event
{
  if (!_enabled) return;
  [self tr_takeTyped];
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  if (_opener && NSPointInRect(p, [_opener frame]))
    {
      [[self window] makeFirstResponder: self];
      [self tr_openCalendar];
      return;
    }
  TRDatePart *nearest = nil;
  CGFloat best = 0;
  for (TRDatePart *q in _parts)
    {
      if ([self tr_nameOf: q] == nil) continue;
      NSRect r = [q->box frame];
      CGFloat d = MAX(0, MAX(NSMinX(r) - p.x, p.x - NSMaxX(r)));
      if (nearest == nil || d < best) { nearest = q; best = d; }
    }
  if (nearest) _active = nearest;
  [[self window] makeFirstResponder: self];
  [self tr_show];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  if (_opens && m == NSEventModifierFlagOption && c == NSDownArrowFunctionKey) { [self tr_openCalendar]; return; }
  if (m != 0 || !_enabled) { [super keyDown: event]; return; }
  [self tr_activateFirst];
  NSInteger ahead = [self tr_isRightToLeft] ? -1 : 1;
  switch (c)
    {
    case NSUpArrowFunctionKey: [self tr_step: 1]; return;
    case NSDownArrowFunctionKey: [self tr_step: -1]; return;
    case NSLeftArrowFunctionKey: [self tr_takeTyped]; [self tr_move: -ahead]; return;
    case NSRightArrowFunctionKey: [self tr_takeTyped]; [self tr_move: ahead]; return;
    case 0x7f: case 0x08:
      if (_typed) { _typed = [_typed length] > 1 ? [_typed substringToIndex: [_typed length] - 1] : nil; [self tr_show]; return; }
      break;
    case 0x1b:
      if (_typed) { _typed = nil; [self tr_show]; return; }
      break;
    case '\r': case 3:
      if (_typed) { [self tr_takeTyped]; return; }
      break;
    }
  if ([[NSCharacterSet decimalDigitCharacterSet] characterIsMember: c])
    {
      NSNumber *n = [[NSNumberFormatter new] numberFromString: cs];
      [self tr_type: c >= '0' && c <= '9' ? c - '0' : [n integerValue]];
      return;
    }
  if (_active && _active->letter == 'a' && [cs length] == 1)
    {
      NSDateComponents *k = [self tr_components];
      for (int pm = 0; pm < 2; pm++)
        {
          NSString *sym = pm ? [_formatter PMSymbol] : [_formatter AMSymbol];
          if ([sym length] && [[sym lowercaseString] hasPrefix: [cs lowercaseString]]) { [self tr_put: pm in: k]; return; }
        }
    }
  [super keyDown: event];
}

@end

/* calendar="inline": the month in the page, and the time under it. */
@interface TRDateInline : TRBoxView <TRDatePicking>
- (instancetype)initWithTime:(BOOL)time;
@end

@implementation TRDateInline
{
  TRMonthView *_month;
  TRDateField *_time;
  BOOL _hasTime;
}
@synthesize dateValue = _dateValue, minDate = _minDate, maxDate = _maxDate, locale = _locale, timeZone = _timeZone;
@synthesize enabled = _enabled, target = _target, action = _action;

- (instancetype)initWithTime:(BOOL)time
{
  if ((self = [super initWithStyle: @""]) == nil) return nil;
  _hasTime = time;
  _enabled = YES;
  _dateValue = [NSDate date];
  [self tr_rebuild];
  return self;
}

- (void)tr_rebuild
{
  [_month removeFromSuperview];
  [_time removeFromSuperview];
  [self setStyleDeclarations: [(TRResolvedKindCSS(@"date-picker", @"default") ?: @"")
                               stringByAppendingString: @"; flex-direction: column; align-items: stretch; gap: 6px; padding: 8px"]];
  _month = [[TRMonthView alloc] initWithLocale: _locale zone: _timeZone];
  __weak TRDateInline *me = self;
  _month.onPick = ^(TRDay k) { [me tr_picked: k]; };
  [self addSubview: _month style: @""];
  if (_hasTime)
    {
      _time = [[TRDateField alloc] initWithFrame: NSMakeRect(0, 0, 100, 28)];
      [_time tr_setShowsDate: NO time: YES];
      _time.locale = _locale;
      _time.timeZone = _timeZone;
      _time.target = self;
      _time.action = @selector(tr_timed:);
      _time.tr_accessibilityLabel = TRText(@"Time");
      [self addSubview: _time style: @"align-self: center"];
    }
  [self tr_pass];
}

- (void)tr_pass
{
  _month.lowest = TRDayFrom(_minDate, _timeZone);
  _month.highest = TRDayFrom(_maxDate, _timeZone);
  _month.picked = TRDayFrom(_dateValue, _timeZone);
  _month.enabled = _time.enabled = _enabled;
  _time.minDate = _minDate;
  _time.maxDate = _maxDate;
  _time.dateValue = _dateValue;
}

- (void)tr_say:(NSDate *)d
{
  _dateValue = [d copy];
  [self tr_pass];
  if (_action) [NSApp sendAction: _action to: _target from: self];
}
- (void)tr_picked:(TRDay)k
{
  [self tr_say: TRDateOn(k, _dateValue, _timeZone, _minDate, _maxDate)];
}
- (void)tr_timed:(TRDateField *)f { [self tr_say: f.dateValue]; }

- (void)setDateValue:(NSDate *)d { _dateValue = [(d ?: [NSDate date]) copy]; [self tr_pass]; }
- (void)setMinDate:(NSDate *)d { _minDate = [d copy]; [self tr_pass]; }
- (void)setMaxDate:(NSDate *)d { _maxDate = [d copy]; [self tr_pass]; }
- (void)setEnabled:(BOOL)on { _enabled = on; [self tr_pass]; }
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; [self tr_rebuild]; }
- (void)setTimeZone:(NSTimeZone *)z { _timeZone = [z copy]; [self tr_rebuild]; }
@end

NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time, TRDateCalendar calendar)
{
  if (calendar == TRDateCalendarInline) return [[TRDateInline alloc] initWithTime: time];
  TRDateField *f = [[TRDateField alloc] initWithFrame: NSMakeRect(0, 0, 100, 28)];
  [f tr_setShowsDate: date time: time];
  if (calendar == TRDateCalendarPopover) [f tr_opensCalendar];
  return f;
}

#endif
