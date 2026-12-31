/* TRDatePicker.m - see TRDatePicker.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRDatePicker+Internal.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRValueControls.h"

static NSCalendar *TRGregorian(NSTimeZone *zone)
{
  NSCalendar *c = [[NSCalendar alloc] initWithCalendarIdentifier: NSCalendarIdentifierGregorian];
  [c setTimeZone: zone ?: [NSTimeZone localTimeZone]];
  return c;
}

/* gnustep-base's -rangeOfUnit:inUnit:forDate: has no answer for this. */
static NSInteger TRDaysIn(NSInteger month, NSInteger year)
{
  if (month == 2) return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0 ? 29 : 28;
  return month == 4 || month == 6 || month == 9 || month == 11 ? 30 : 31;
}

NSDate *TRDateFromMarkup(NSString *text)
{
  int y = 0, m = 0, d = 0, h = 0, min = 0, used = 0;
  const char *s = [text UTF8String];
  BOOL ok = sscanf(s, "%4d-%2d-%2d%n", &y, &m, &d, &used) == 3;
  if (ok && s[used] != 0)
    {
      int more = 0;
      ok = (s[used] == ' ' || s[used] == 'T') && sscanf(s + used + 1, "%2d:%2d%n", &h, &min, &more) == 2 && s[used + 1 + more] == 0;
    }
  if (!ok || y < 1 || m < 1 || m > 12 || d < 1 || d > TRDaysIn(m, y) || h < 0 || h > 23 || min < 0 || min > 59) return nil;
  NSDateComponents *c = [NSDateComponents new];
  [c setYear: y]; [c setMonth: m]; [c setDay: d]; [c setHour: h]; [c setMinute: min]; [c setSecond: 0];
  return [TRGregorian(nil) dateFromComponents: c];
}

#ifndef GNUSTEP

@interface TRNativeDatePicker : NSDatePicker <TRDatePicking>
@end
@implementation TRNativeDatePicker
@dynamic dateValue, minDate, maxDate, locale, timeZone, enabled, target, action;
@end

NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time)
{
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
}
@end
@implementation TRDatePart
@end

@interface TRDateField : TRBoxView <TRDatePicking>
- (void)tr_setShowsDate:(BOOL)date time:(BOOL)time;
@end

@implementation TRDateField
{
  BOOL _date, _time;
  NSMutableArray<TRDatePart *> *_parts;
  TRDatePart *_active;
  NSString *_typed;      /* digits typed into the active part, not a value yet */
  TRStepper *_stepper;
  NSDateFormatter *_formatter;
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
  p->label = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [p->label setEditable: NO];
  [p->label setSelectable: NO];
  [p->label setBezeled: NO];
  [p->label setBordered: NO];
  [p->label setDrawsBackground: NO];
  p->box = [TRBoxView boxWithStyle: @""];
  [p->box addSubview: p->label style: @""];
  if (letter == 0)
    {
      /* Which way it runs is the box's; these marks would show as text. */
      for (NSString *mark in @[ @"\u200e", @"\u200f" ]) text = [text stringByReplacingOccurrencesOfString: mark withString: @""];
      [p->label setStringValue: text];
    }
  [self addSubview: p->box style: @"flex-shrink: 0"];
  [_parts addObject: p];
}

- (void)tr_rebuild
{
  unichar was = _active ? _active->letter : 0;
  for (TRDatePart *p in _parts) [p->box removeFromSuperview];
  [_stepper removeFromSuperview];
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
  [self tr_show];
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
    case 'y': return @"Year";
    case 'M': case 'L': return @"Month";
    case 'd': return @"Day";
    case 'm': return @"Minute";
    case 'a': return @"AM/PM";
    case 'H': case 'h': case 'K': case 'k': return @"Hour";
    }
  return nil;   /* a day period, an era: shown, not edited */
}

- (void)tr_show
{
  BOOL focused = [[self window] firstResponder] == self;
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
      [p->box setStyleDeclarations: css];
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
  [self tr_show];
}
- (void)setLocale:(NSLocale *)l { _locale = [l copy]; [self tr_rebuild]; }
- (void)setTimeZone:(NSTimeZone *)z { _timeZone = [z copy]; [self tr_rebuild]; }
- (void)setEnabled:(BOOL)on
{
  if (on == _enabled) return;
  _enabled = on;
  [_stepper setEnabled: on];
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
  TRDatePart *near = nil;
  CGFloat best = 0;
  for (TRDatePart *q in _parts)
    {
      if ([self tr_nameOf: q] == nil) continue;
      NSRect r = [q->box frame];
      CGFloat d = MAX(0, MAX(NSMinX(r) - p.x, p.x - NSMaxX(r)));
      if (near == nil || d < best) { near = q; best = d; }
    }
  if (near) _active = near;
  [[self window] makeFirstResponder: self];
  [self tr_show];
}

- (void)keyDown:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagCommand);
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

NSView<TRDatePicking> *TRDatePickerMake(BOOL date, BOOL time)
{
  TRDateField *f = [[TRDateField alloc] initWithFrame: NSMakeRect(0, 0, 100, 28)];
  [f tr_setShowsDate: date time: time];
  return f;
}

#endif
