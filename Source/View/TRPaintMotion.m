/* TRPaintMotion.m - what a view paints on the way from one style to
   another.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRPaintMotion.h"
#import "TRBoxView.h"
#import "TRTransform.h"

enum { ChBackground, ChColor, ChBorder, ChOutline = ChBorder + 4, ChOpacity, ChTransform, ChRadius, ChCount = ChRadius + 4 };

static NSString *const kNames[ChCount] = {
  @"background-color", @"color", @"border-left-color", @"border-top-color", @"border-right-color", @"border-bottom-color",
  @"outline-color", @"opacity", @"transform", @"border-top-left-radius", @"border-top-right-radius", @"border-bottom-right-radius",
  @"border-bottom-left-radius" };

typedef struct {
  BOOL on;
  BOOL given;           /* by -animate:changes:, not the style */
  double from[4], to[4];        /* a colour: red, green, blue (times alpha), alpha; a transform: its scales and degrees */
  double back[4];               /* where a change of mind would go back to */
  double speed[4];              /* a spring's at the start, a second */
  double part;                  /* 1, or how much of the way a turned one has */
  double start, duration;       /* start is after the delay */
  TRTiming timing;
} TRRun;

BOOL TROutlineOf(NSDictionary *d, CGFloat *outWidth, NSString **outColour)
{
  NSString *shorthand = d[@"outline"];
  if (shorthand == nil && d[@"outline-style"] == nil && d[@"outline-width"] == nil && d[@"outline-color"] == nil) return NO;
  CGFloat width = 3;   /* CSS's medium */
  NSString *style = @"none", *colour = nil;
  for (NSString *w in [[shorthand ?: @"" stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                        componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
    {
      if ([w length] == 0) continue;
      NSString *l = [w lowercaseString];
      if ([@[ @"none", @"hidden", @"solid", @"dashed", @"dotted", @"double", @"auto" ] containsObject: l]) style = l;
      else if ([l hasSuffix: @"px"] || ([l doubleValue] > 0 && [l rangeOfCharacterFromSet: [NSCharacterSet letterCharacterSet]].location == NSNotFound))
        width = [l doubleValue];
      else if ([l isEqualToString: @"thin"]) width = 1;
      else if ([l isEqualToString: @"medium"]) width = 3;
      else if ([l isEqualToString: @"thick"]) width = 5;
      else colour = colour ? [colour stringByAppendingFormat: @" %@", w] : w;
    }
  if (d[@"outline-style"]) style = [d[@"outline-style"] lowercaseString];
  if (d[@"outline-width"]) width = [d[@"outline-width"] doubleValue];
  if (d[@"outline-color"]) colour = d[@"outline-color"];
  if ([style isEqualToString: @"none"] || [style isEqualToString: @"hidden"] || width <= 0) return NO;
  *outWidth = width;
  *outColour = colour;
  return YES;
}

static BOOL TRColourParts(NSColor *c, double out[4])
{
#ifdef GNUSTEP
  c = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  c = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  if (c == nil) return NO;
  /* Times alpha, as CSS does: a fade from nothing isn't a fade from black. */
  out[3] = [c alphaComponent];
  out[0] = [c redComponent] * out[3];
  out[1] = [c greenComponent] * out[3];
  out[2] = [c blueComponent] * out[3];
  return YES;
}

/* A property's value in a style; NO when it isn't one that has values
   between (a style that isn't set has its initial one). */
static BOOL TRPartsOf(NSDictionary *d, int ch, double out[4])
{
  out[0] = out[1] = out[2] = out[3] = 0;
  if (ch >= ChRadius) { out[0] = MAX(0, [d[kNames[ch]] ?: d[@"border-radius"] doubleValue]); return YES; }
  if (ch == ChOpacity) { NSString *o = d[@"opacity"]; out[0] = o ? MAX(0, MIN(1, [o doubleValue])) : 1; return YES; }
  NSString *css = d[kNames[ch]];
  if (ch == ChTransform)
    {
      TRTransform t = { 1, 1, 0 };
      if (css && !TRTransformFromString(css, &t, NULL)) return NO;
      out[0] = t.scaleX; out[1] = t.scaleY; out[2] = t.degrees;
      return YES;
    }
  NSColor *none = nil;
  if (ch == ChBackground)
    {
      if (css == nil) css = d[@"background"];
      if (css == nil || [css isEqualToString: @"none"]) return YES;
    }
  else if (ch == ChColor) none = [NSColor controlTextColor];
  else if (ch == ChOutline)
    {
      CGFloat w;
      css = nil;
      if (!TROutlineOf(d, &w, &css)) return YES;
      if (css == nil) css = d[@"color"];
      none = [NSColor controlTextColor];
    }
  else { if (css == nil) css = d[@"border-color"]; none = [NSColor grayColor]; }
  NSColor *c = css ? TRColorFromCSS(css) : none;
  return c != nil && TRColourParts(c, out);
}

static BOOL TRSameParts(const double a[4], const double b[4])
{
  for (int i = 0; i < 4; i++) if (fabs(a[i] - b[i]) > 0.0005) return NO;
  return YES;
}

static NSString *TRPartsText(int ch, const double v[4])
{
  if (ch >= ChRadius) return [NSString stringWithFormat: @"%.3fpx", MAX(0, v[0])];
  if (ch == ChOpacity) return [NSString stringWithFormat: @"%.4f", MAX(0, MIN(1, v[0]))];
  if (ch == ChTransform) return TRTransformText((TRTransform){ v[0], v[1], v[2] });
  /* A curve may go past its ends. */
  double a = MAX(0, MIN(1, v[3])), k = a > 0.0001 ? 1 / a : 0;
  return [NSString stringWithFormat: @"color(srgb %.5f %.5f %.5f / %.5f)", MAX(0, MIN(1, v[0] * k)), MAX(0, MIN(1, v[1] * k)),
                   MAX(0, MIN(1, v[2] * k)), a];
}

/* An animation under way. */
@interface TRAnimationRun : NSObject
{
@public
  TRAnimationItem *item;
  double start;        /* before the delay */
  double paused;       /* the time it was paused at, NAN while it runs */
  BOOL still;
}
@end
@implementation TRAnimationRun
@end

@implementation TRPaintMotion
{
  TRRun _runs[ChCount];
  NSMutableArray<TRAnimationRun *> *_animations;
}

static double TROutput(const TRRun *r, double clock)
{
  return TRTimingAt(r->timing, r->duration > 0 ? (clock - r->start) / r->duration : 1);
}

static void TRRunValue(const TRRun *r, double clock, double out[4])
{
  double k = TROutput(r, clock);
  double push = r->duration > 0 ? TRTimingPush(r->timing, (clock - r->start) / r->duration) * r->duration : 0;
  for (int i = 0; i < 4; i++) out[i] = r->from[i] + (r->to[i] - r->from[i]) * k + r->speed[i] * push;
}

- (BOOL)movesGiven
{
  for (int ch = 0; ch < ChCount; ch++) if (_runs[ch].on && _runs[ch].given) return YES;
  return NO;
}

- (void)from:(NSDictionary *)old to:(NSDictionary *)now given:(TRTransitionItem *)given at:(NSTimeInterval)clock
{
  NSArray *items = TRTransitionItemsOver(now, given);
  for (int ch = 0; ch < ChCount; ch++)
    {
      TRRun *r = &_runs[ch];
      if (r->on && clock >= r->start + r->duration) r->on = NO;
      TRTransitionItem *it = TRTransitionFor(items, kNames[ch]);
      double to[4], was[4];
      /* One from code goes on through a restyle that ends in the same. */
      if (it == nil && r->on && r->given && TRPartsOf(now, ch, to) && TRSameParts(r->to, to)) continue;
      if (it == nil || !TRPartsOf(now, ch, to)) { r->on = NO; continue; }
      if (r->on && TRSameParts(r->to, to)) continue;   /* still on its way there */
      BOOL turned = NO;
      double part = 1, speed[4] = { 0, 0, 0, 0 };
      if (r->on && it->timing.spring != 0)
        {
          /* A spring goes on at the speed it's taken over at, in all of
             its time, wherever it's sent. */
          double soon = 0.0001, later[4];
          TRRunValue(r, clock, was);
          TRRunValue(r, clock + soon, later);
          if (clock >= r->start) for (int i = 0; i < 4; i++) speed[i] = (later[i] - was[i]) / soon;
        }
      else if (r->on)
        {
          TRRunValue(r, clock, was);
          turned = TRSameParts(r->back, to);
          if (turned) part = MAX(0, MIN(1, fabs(TROutput(r, clock) * r->part + (1 - r->part))));
        }
      else if (!TRPartsOf(old, ch, was)) continue;
      if (TRSameParts(was, to) || MAX(0, it->duration) + it->delay <= 0) { r->on = NO; continue; }
      double back[4];
      for (int i = 0; i < 4; i++) back[i] = turned ? r->to[i] : was[i];
      r->on = YES;
      r->given = it == given;
      for (int i = 0; i < 4; i++) { r->from[i] = was[i]; r->to[i] = to[i]; r->back[i] = back[i]; r->speed[i] = speed[i]; }
      r->part = part;
      r->duration = it->duration * part;
      r->start = clock + (it->delay < 0 ? it->delay * part : it->delay);
      r->timing = it->timing;
    }
}

- (void)stopTransitions
{
  for (int ch = 0; ch < ChCount; ch++) _runs[ch].on = NO;
}

- (void)animate:(NSArray<TRAnimationItem *> *)items at:(NSTimeInterval)clock still:(BOOL)still
{
  if (items == nil) { _animations = nil; return; }
  NSMutableArray *next = [NSMutableArray array];
  for (TRAnimationItem *it in items)
    {
      TRAnimationRun *run = nil;
      for (TRAnimationRun *r in _animations)
        if ([r->item->name isEqualToString: it->name] && [next indexOfObjectIdenticalTo: r] == NSNotFound) { run = r; break; }
      if (run == nil)
        {
          run = [TRAnimationRun new];
          run->start = clock;
          run->paused = NAN;
        }
      run->item = it;
      run->still = still;
      if (it->paused && isnan(run->paused)) run->paused = clock;
      else if (!it->paused && !isnan(run->paused)) { run->start += clock - run->paused; run->paused = NAN; }
      [next addObject: run];
    }
  _animations = next;
}

/* How far a run is in its frames, 0 to 1; NO when it has no say now. */
static BOOL TRProgress(TRAnimationRun *r, double clock, double *out)
{
  TRAnimationItem *it = r->item;
  double t = (isnan(r->paused) ? clock : r->paused) - r->start - it->delay, times;
  BOOL over = it->duration <= 0 ? t >= 0 : t >= it->duration * it->count;
  if (r->still)
    {
      /* As if it were over; one that never is stands at the style's own. */
      if (isinf(it->count)) return NO;
      over = YES;
    }
  if (!over && t < 0)
    {
      if (!it->holdsBefore) return NO;
      times = 0;
    }
  else if (over)
    {
      if (!it->holdsAfter || isinf(it->count)) return NO;
      times = it->count;
    }
  else times = t / it->duration;
  double whole = floor(times), part = times - whole;
  if (over && part == 0 && times > 0) { whole -= 1; part = 1; }   /* the end of the last time, not the start of another */
  BOOL back = it->reversed;
  if (it->alternates && fmod(whole, 2) == 1) back = !back;
  *out = back ? 1 - part : part;
  return YES;
}

/* Whether a keyframe says something about a property. */
static BOOL TRSays(NSDictionary *d, int ch)
{
  if (d[kNames[ch]]) return YES;
  if (ch == ChBackground) return d[@"background"] != nil;
  if (ch == ChOutline) return d[@"outline"] != nil;
  if (ch >= ChRadius) return d[@"border-radius"] != nil;
  return ch >= ChBorder && ch < ChOutline && d[@"border-color"] != nil;
}

/* A property's value at a point of an animation; NO when its frames
   don't mention it. Where they have no first or last value, the style's. */
static BOOL TRFrameValue(TRAnimationItem *it, double p, int ch, NSDictionary *now, double out[4])
{
  TRKeyframe *a = nil, *b = nil;
  BOOL any = NO;
  for (TRKeyframe *k in it->frames)
    {
      if (!TRSays(k->declarations, ch)) continue;
      any = YES;
      if (k->at <= p) a = k;
      else if (b == nil) b = k;
    }
  if (!any) return NO;
  double x[4], y[4];
  if (!TRPartsOf(a ? a->declarations : now, ch, x)) return NO;
  if (b == nil && a != nil && a->at >= 1) { memcpy(out, x, sizeof x); return YES; }
  if (!TRPartsOf(b ? b->declarations : now, ch, y)) return NO;
  double from = a ? a->at : 0, to = b ? b->at : 1;
  double k = to > from ? TRTimingAt(a && a->timed ? a->timing : it->timing, (p - from) / (to - from)) : 1;
  for (int i = 0; i < 4; i++) out[i] = x[i] + (y[i] - x[i]) * k;
  return YES;
}

- (BOOL)movesAt:(NSTimeInterval)clock { return [self tr_moves: clock fast: NO]; }
- (BOOL)movesFastAt:(NSTimeInterval)clock { return [self tr_moves: clock fast: YES]; }

- (BOOL)tr_moves:(NSTimeInterval)clock fast:(BOOL)fast
{
  if (rolls > 0) return YES;
  for (int ch = 0; ch < ChCount; ch++) if (_runs[ch].on) return YES;
  for (TRAnimationRun *r in _animations)
    {
      TRAnimationItem *it = r->item;
      if (r->still || !isnan(r->paused) || it->duration <= 0) continue;
      if (fast && isinf(it->count) && it->duration >= 1) continue;
      if (clock - r->start - it->delay < it->duration * it->count) return YES;
    }
  return NO;
}

- (BOOL)isEmpty
{
  if (rolls > 0) return NO;
  for (int ch = 0; ch < ChCount; ch++) if (_runs[ch].on) return NO;
  return [_animations count] == 0;
}

- (NSDictionary *)declarations:(NSDictionary *)now at:(NSTimeInterval)clock
{
  NSMutableDictionary *d = nil;
  BOOL sides = NO;
  for (TRAnimationRun *r in _animations)
    {
      double p = 0, v[4];
      if (!TRProgress(r, clock, &p)) continue;
      for (int ch = 0; ch < ChCount; ch++)
        {
          if (!TRFrameValue(r->item, p, ch, now, v)) continue;
          if (d == nil) d = [now mutableCopy];
          d[kNames[ch]] = TRPartsText(ch, v);
          if (ch >= ChBorder && ch < ChOutline) sides = YES;
        }
    }
  /* A transition goes before an animation of the same property. */
  for (int ch = 0; ch < ChCount; ch++)
    {
      TRRun *r = &_runs[ch];
      if (!r->on) continue;
      if (clock >= r->start + r->duration) { r->on = NO; continue; }
      if (d == nil) d = [now mutableCopy];
      double v[4];
      TRRunValue(r, clock, v);
      d[kNames[ch]] = TRPartsText(ch, v);
      if (ch >= ChBorder && ch < ChOutline) sides = YES;
    }
  if (sides)
    {
      /* Every side by its own name, and the one colour a border of one
         look is drawn with. */
      for (int ch = ChBorder; ch < ChOutline; ch++)
        if (d[kNames[ch]] == nil && now[@"border-color"]) d[kNames[ch]] = now[@"border-color"];
      if (d[kNames[ChBorder]]) d[@"border-color"] = d[kNames[ChBorder]];
    }
  return d;
}
@end
