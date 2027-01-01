/* TRPress.m - see TRPress.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRPress.h"
#import "TRTextSelection+Internal.h"
#import "TRBoxView+Internal.h"
#import "TRContextMenu+Internal.h"
#import "TRDrag+Internal.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRMotion.h"

BOOL gTRPresses = NO;

#define TR_LONG_PRESS 0.5      /* seconds */
#define TR_STILL 4.0           /* points a press may wander */

/* TRBoxView.m */
@class TRRearmTimer;
@interface TRRearmTimer : NSObject
- (void)fireAfter:(NSTimeInterval)delay;
- (void)repeatEvery:(NSTimeInterval)interval;
- (void)stop;
- (BOOL)armed;
@end
TRRearmTimer *TRRearmTimerMake(id target, SEL action, NSArray *modes);
NSTimeInterval TRAnimationClock(void);
/* TRLoader.m */
void TRSetActionArgument(NSView *view, NSString *argument);
void TRTelemetryAction(NSView *view, SEL action);   /* TRTelemetry.m */
#ifdef GNUSTEP
BOOL TRPressAlreadyReleased(NSEvent *down);
void TRConsumeLooseRelease(void);
#endif

@interface TRBoxView (TRPress)
- (void)tr_setInteractionState:(NSString *)state active:(BOOL)on;
- (NSView *)tr_clickTargetHit:(NSView *)hit;
- (BOOL)tr_isKeyRow;
- (void)setEnabled:(BOOL)on;
- (BOOL)tr_hasGestureActions;
- (void)tr_dragBegan;
@end

/* ---- A press ---- */

@implementation TRPress
{
  BOOL _down, _inside, _fired;
  NSPoint _at;
  TRRearmTimer *_timer;
}

- (void)send:(SEL)what
{
  NSView *v = view;
  id to = target;
  if (what == NULL || v == nil || (to == nil && !chain)) return;
  [NSApp sendAction: what to: to from: v];
  TRTelemetryAction(v, what);
}
- (BOOL)enabled
{
  NSView *v = view;
  return v != nil && [(NSControl *)v isEnabled];   /* a TRActionBox has it too */
}
- (void)click { if ([self enabled]) [self send: action]; }
- (void)pressLong { if ([self enabled]) [self send: longPress]; }

- (void)look:(BOOL)pressed
{
  if (_inside == pressed) return;
  _inside = pressed;
  if ([view isKindOfClass: [TRBoxView class]]) [(TRBoxView *)view tr_setInteractionState: @"pressed" active: pressed];
}

- (void)down:(NSEvent *)event
{
  _fired = NO;
  _down = [self enabled];
  if (!_down) return;
  _at = [event locationInWindow];
  [self look: YES];
  if (longPress == NULL) return;
  if (_timer == nil) _timer = TRRearmTimerMake(self, @selector(held:), @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]);
  [_timer fireAfter: TR_LONG_PRESS];
}

- (void)held:(id)timer
{
  (void)timer;
  if (!_down) return;
  _fired = YES;
  _down = NO;
  [self look: NO];
  [self pressLong];
}

- (void)moved:(NSEvent *)event
{
  if (!_down) return;
  NSPoint p = [event locationInWindow];
  if (hypot(p.x - _at.x, p.y - _at.y) > TR_STILL) [_timer stop];
  NSView *v = view;
  [self look: NSPointInRect([v convertPoint: p fromView: nil], [v bounds])];
}

- (BOOL)release:(NSEvent *)event
{
  BOOL was = _down;
  [self cancel];
  NSView *v = view;
  return was && !_fired && NSPointInRect([v convertPoint: [event locationInWindow] fromView: nil], [v bounds]);
}

- (BOOL)isDown { return _down; }

- (void)cancel
{
  [_timer stop];
  _down = NO;
  [self look: NO];
}

- (BOOL)key:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSUInteger mods = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
  BOOL enter = c == '\r' || c == 3;
  if (enter && mods == NSEventModifierFlagOption && longPress != NULL) { if (![event isARepeat]) [self pressLong]; return YES; }
  if ((enter || c == ' ') && mods == 0 && action != NULL) { if (![event isARepeat]) [self click]; return YES; }
  return NO;
}

- (NSArray *)menuItems
{
  if (longPress == NULL) return @[];
  NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: longPressTitle ?: @"" action: @selector(fromMenu:) keyEquivalent: @""];
  [mi setTarget: self];
  [mi setEnabled: [self enabled]];
  return @[ mi ];
}
- (void)fromMenu:(id)sender { (void)sender; [self pressLong]; }
- (BOOL)validateMenuItem:(NSMenuItem *)item { (void)item; return [self enabled]; }
@end

NSArray<NSMenuItem *> *TRPressMenuItems(NSView *view)
{
  if (!gTRPresses) return @[];
  NSMutableArray *held = [NSMutableArray array], *swiped = [NSMutableArray array];
  for (NSView *v = view; v != nil; v = [v superview])
    {
      if (![v conformsToProtocol: @protocol(TRPressing)]) continue;
      if ([held count] == 0) [held addObjectsFromArray: [[(id<TRPressing>)v tr_press] menuItems]];
      if ([swiped count] || ![v isKindOfClass: [TRActionBox class]]) continue;
      for (NSButton *b in [[(TRActionBox *)v tr_swipe] buttons])
        {
          NSString *title = [[b title] length] ? [b title] : [b tr_accessibilityLabel] ?: @"";
          NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: title action: @selector(fromMenu:) keyEquivalent: @""];
          [mi setTarget: [(TRActionBox *)v tr_swipe]];
          [mi setRepresentedObject: b];
          [mi setEnabled: [b isEnabled]];
          [swiped addObject: mi];
        }
    }
  return [held arrayByAddingObjectsFromArray: swiped];
}

NSArray<NSString *> *TRActionNames(NSView *v)
{
  NSMutableArray *names = [NSMutableArray array];
  if (![v conformsToProtocol: @protocol(TRPressing)]) return names;
  for (NSMenuItem *mi in [[(id<TRPressing>)v tr_press] menuItems]) [names addObject: [mi title]];
  if ([v isKindOfClass: [TRActionBox class]])
    for (NSButton *b in [[(TRActionBox *)v tr_swipe] buttons])
      [names addObject: [[b title] length] ? [b title] : [b tr_accessibilityLabel] ?: @""];
  return names;
}
#ifndef GNUSTEP
/* VoiceOver's list of actions. */
static NSArray *TRCustomActions(NSView *v)
{
  NSMutableArray *out = [NSMutableArray array];
  TRPress *p = [(id<TRPressing>)v tr_press];
  if (p->longPress)
    [out addObject: [[NSAccessibilityCustomAction alloc] initWithName: p->longPressTitle ?: @"" handler: ^BOOL { [p pressLong]; return YES; }]];
  if ([v isKindOfClass: [TRActionBox class]])
    {
      for (NSButton *b in [[(TRActionBox *)v tr_swipe] buttons])
        [out addObject: [[NSAccessibilityCustomAction alloc] initWithName: [[b title] length] ? [b title] : [b tr_accessibilityLabel] ?: @""
                                                                  handler: ^BOOL { return [NSApp sendAction: [b action] to: [b target] from: b]; }]];
    }
  return out;
}
#endif

/* ---- What the three views share ---- */

/* Without arg=, as for a menu= and a drag. */
NSString *TRElsewhereArgument(NSView *v)
{
  return [v tr_dataValueForName: @"key"] ?: TRContextMenuRowKey(v);
}

/* Clicks and keys for a label or an image that has something to send. */
#define TR_PRESS_METHODS                                                                              \
- (TRPress *)tr_press                                                                                 \
{                                                                                                     \
  if (_press == nil) { _press = [TRPress new]; _press->view = self; }                                 \
  return _press;                                                                                      \
}                                                                                                     \
- (BOOL)tr_presses { return _press != nil && (_press->action != NULL || _press->longPress != NULL); } \
- (NSString *)tr_actionArgument                                                                       \
{                                                                                                     \
  return [super tr_actionArgument] ?: ([self tr_presses] ? TRElsewhereArgument(self) : nil);          \
}                                                                                                     \
- (BOOL)acceptsFirstResponder { return [self tr_presses] ? [self isEnabled] : [super acceptsFirstResponder]; } \
- (BOOL)canBecomeKeyView                                                                              \
{                                                                                                     \
  if (![self tr_presses]) return [super canBecomeKeyView];                                            \
  return [self isEnabled] && [self window] != nil && ![self isHiddenOrHasHiddenAncestor];             \
}                                                                                                     \
- (void)mouseDown:(NSEvent *)event                                                                    \
{                                                                                                     \
  if (![self tr_presses]) { [super mouseDown: event]; return; }                                       \
  if (TRPressDown(self, _press, event)) [_press down: event];                                         \
}                                                                                                     \
- (void)mouseDragged:(NSEvent *)event                                                                 \
{                                                                                                     \
  if ([self tr_presses]) [_press moved: event]; else [super mouseDragged: event];                     \
}                                                                                                     \
- (void)mouseUp:(NSEvent *)event                                                                      \
{                                                                                                     \
  if (![self tr_presses]) { [super mouseUp: event]; return; }                                         \
  if ([_press release: event]) [_press click];                                                        \
}                                                                                                     \
- (void)keyDown:(NSEvent *)event                                                                      \
{                                                                                                     \
  if ([self tr_presses] && ([_press key: event] || TRContextMenuFromKey(event, [self window]))) return; \
  [super keyDown: event];                                                                             \
}

#ifndef GNUSTEP
#define TR_PRESS_ACCESSIBILITY                                                                        \
- (BOOL)accessibilityPerformPress                                                                     \
{                                                                                                     \
  TRPress *p = [self tr_press];                                                                       \
  if (p->action == NULL) return [super accessibilityPerformPress];                                    \
  [p click];                                                                                          \
  return YES;                                                                                         \
}                                                                                                     \
- (NSArray *)accessibilityCustomActions { return TRCustomActions(self); }
#else
#define TR_PRESS_ACCESSIBILITY
#endif

/* The start of a press. NO when it's over already, or isn't one. */
static BOOL TRPressDown(NSView *v, TRPress *p, NSEvent *event)
{
  TRContextMenuClose();
  TRSwipeCloseOthers(v);
#ifndef GNUSTEP
  if (([event modifierFlags] & NSEventModifierFlagControl) && [v menuForEvent: event]) { [v rightMouseDown: event]; return NO; }
#else
  if (TRPressAlreadyReleased(event))
    {
      /* Its release came first: a click that's over (TRBoxView.m). */
      TRConsumeLooseRelease();
      [p click];
      return NO;
    }
#endif
  return YES;
}

@implementation TRActionLabel
TR_PRESS_METHODS
TR_PRESS_ACCESSIBILITY
@end
@implementation TRActionImage
TR_PRESS_METHODS
TR_PRESS_ACCESSIBILITY
@end

/* ---- A box ---- */

/* Text, pictures and plain boxes in an element: its background. */
static BOOL TRIsBackground(NSView *v)
{
  if ([v conformsToProtocol: @protocol(TRPressing)]) return NO;
  if ([v isKindOfClass: [NSTextField class]])
    return ![(NSTextField *)v isEditable] && ![(NSTextField *)v isSelectable]
      && ([v isMemberOfClass: [NSTextField class]] || [(NSTextField *)v action] == NULL);
  if ([v isKindOfClass: [NSImageView class]]) return ![(NSImageView *)v isEditable];
  if ([v isKindOfClass: [NSProgressIndicator class]]) return YES;
  if ([v isKindOfClass: [NSControl class]]) return ![(NSControl *)v isEnabled];
  return [v isMemberOfClass: [TRBoxView class]] && ![(TRBoxView *)v tr_hasGestureActions] && ![(TRBoxView *)v tr_isKeyRow]
    && !(gTRDrags && TRDragTakes(v));
}

@interface TRSwipe ()
{
@public
  __weak TRActionBox *_row;
  TRBoxView *_leading, *_trailing;
}
- (void)adopt:(TRBoxView *)panel;
@end

@implementation TRActionBox
{
  BOOL _pulling, _maybePull;
  NSPoint _pullFrom, _pullLast;
}

- (TRPress *)tr_press
{
  if (_press == nil) { _press = [TRPress new]; _press->view = self; }
  return _press;
}
- (TRSwipe *)tr_swipe { return _swipe; }

- (void)tr_addSwipe:(TRBoxView *)panel leading:(BOOL)leading
{
  if (_swipe == nil) { _swipe = [TRSwipe new]; _swipe->_row = self; }
  if (leading) _swipe->_leading = panel; else _swipe->_trailing = panel;
  [_swipe adopt: panel];
#ifndef GNUSTEP
  if ([self respondsToSelector: @selector(setClipsToBounds:)]) [self setClipsToBounds: YES];
#endif
}

- (BOOL)isEnabled { return !_off; }
- (void)setEnabled:(BOOL)on
{
  if (_off == !on) return;
  _off = !on;
  [_press cancel];
  [super setEnabled: on];   /* and the keyboard leaves it */
}

- (NSString *)tr_actionArgument { return [super tr_actionArgument] ?: TRElsewhereArgument(self); }

- (BOOL)tr_isKeyRow { return !_off || [super tr_isKeyRow]; }

- (NSView *)tr_clickTargetHit:(NSView *)hit
{
  if (hit == nil || hit == self) return hit;
  for (NSView *v = hit; v != self && v != nil; v = [v superview]) if (!TRIsBackground(v)) return hit;
  return self;
}

- (void)keyDown:(NSEvent *)event
{
  /* A key what's inside didn't want isn't for this. */
  if ([[self window] firstResponder] == self)
    {
      if ([_press key: event]) return;
      if ([[event charactersIgnoringModifiers] isEqualToString: @"\e"] && [_swipe offset] != 0) { [_swipe close: YES]; return; }
    }
  [super keyDown: event];
}

- (void)tr_dragBegan { [_press cancel]; _maybePull = NO; [super tr_dragBegan]; }

- (void)mouseDown:(NSEvent *)event
{
  if (_off) { [super mouseDown: event]; return; }
  if ([_swipe offset] != 0)
    {
      /* Pulled aside: a click on the row puts it back. */
      TRContextMenuClose();
      [_swipe close: YES];
      return;
    }
  if (gTRTextSelecting) TRTextSelectionPress(self, event);
  if (gTRDrags) TRDragPress(self, event);
  if (!TRPressDown(self, [self tr_press], event)) return;
  _pulling = NO;
  _maybePull = _swipe != nil;
  _pullFrom = _pullLast = [event locationInWindow];
  [_press down: event];
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint p = [event locationInWindow];
  if (_pulling)
    {
      [_swipe pullBy: _pullLast.x - p.x];
      _pullLast = p;
      return;
    }
  if (gTRDrags && TRDragMoved(self, event)) return;
  CGFloat dx = p.x - _pullFrom.x, dy = p.y - _pullFrom.y;
  if (_maybePull && fabs(dx) > TR_STILL && fabs(dx) > fabs(dy) && !(gTRDrags && TRDragTakes(self)))
    {
      _pulling = YES;
      [_press cancel];
      [_swipe pullBy: _pullLast.x - p.x];
      _pullLast = p;
      return;
    }
  /* (Sideways on a row that swipes is the swipe's.) */
  if (gTRTextSelecting && !(_maybePull && fabs(dx) >= fabs(dy)) && TRTextSelectionTakesOver(self, event)) return;
  [_press moved: event];
}

- (void)mouseUp:(NSEvent *)event
{
  _maybePull = NO;
  if (_pulling) { _pulling = NO; [_swipe letGo]; return; }
  if ([_press release: event]) [_press click];
}

- (void)scrollWheel:(NSEvent *)event
{
  if (!_off && [_swipe wheel: event]) return;
  [super scrollWheel: event];
}

#ifndef GNUSTEP
TR_PRESS_ACCESSIBILITY
static void TRTextIn(NSView *v, NSMutableArray *out)
{
  if ([v isHidden]) return;
  if ([v isKindOfClass: [NSTextField class]]) { if ([[(NSTextField *)v stringValue] length]) [out addObject: [(NSTextField *)v stringValue]]; return; }
  if ([[v tr_accessibilityLabel] length]) { [out addObject: [v tr_accessibilityLabel]]; return; }
  for (NSView *s in [v subviews]) TRTextIn(s, out);
}
- (NSString *)accessibilityLabel
{
  if ([[self tr_accessibilityLabel] length] || _press == nil || _press->action == NULL) return [super accessibilityLabel];
  NSMutableArray *all = [NSMutableArray array];
  for (NSView *s in [self subviews]) TRTextIn(s, all);
  return [all count] ? [all componentsJoinedByString: @", "] : [super accessibilityLabel];
}
#endif
@end

/* ---- Pulled aside ---- */

/* What a swipe's button does itself. */
@interface TRSwipeButton : NSObject
{
@public
  NSButton *button;       /* in the row, which has the swipe */
  __weak id target;
  BOOL chain, argued;
  SEL action;
}
@end
@implementation TRSwipeButton
@end

static __weak TRSwipe *gPulled;

@implementation TRSwipe
{
  NSMutableArray<TRSwipeButton *> *_buttons;
  CGFloat _offset, _from, _to;
  NSTimeInterval _start;
  TRRearmTimer *_glide, *_rest;
  CGFloat _last;          /* the way it was pulled last */
  BOOL _wheeling;
}
@synthesize offset = _offset;

- (NSArray *)buttons
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRBoxView *panel in @[ (id)_leading ?: [NSNull null], (id)_trailing ?: [NSNull null] ])
    for (TRSwipeButton *b in _buttons)
      if ([panel isKindOfClass: [TRBoxView class]] && [b->button isDescendantOf: panel]
          && ![(TRBoxView *)[b->button superview] isSubviewHidden: b->button]) [out addObject: b->button];
  return out;
}

- (void)adopt:(TRBoxView *)panel
{
  if (_buttons == nil) _buttons = [NSMutableArray array];
  for (NSView *v in [panel subviews])
    {
      if (![v isKindOfClass: [NSButton class]]) continue;
      TRSwipeButton *b = [TRSwipeButton new];
      b->button = (NSButton *)v;
      b->target = [b->button target];
      b->chain = [b->button target] == nil;
      b->action = [b->button action];
      b->argued = [v tr_actionArgument] != nil;
      [_buttons addObject: b];
      [b->button setTarget: self];
      [b->button setAction: @selector(pressed:)];
    }
  [_row setHidden: YES forSubview: panel];
}

- (void)pressed:(NSButton *)sender
{
  for (TRSwipeButton *b in _buttons)
    {
      if (b->button != sender) continue;
      if (!b->argued) TRSetActionArgument(sender, [_row tr_actionArgument]);
      [self close: YES];
      id to = b->target;
      if (b->action && (to != nil || b->chain)) [NSApp sendAction: b->action to: to from: sender];
      return;
    }
}
- (void)fromMenu:(NSMenuItem *)item
{
  NSButton *b = [item representedObject];
  if ([b isKindOfClass: [NSButton class]] && [b isEnabled]) [NSApp sendAction: [b action] to: [b target] from: b];
}
- (BOOL)validateMenuItem:(NSMenuItem *)item { return [(NSButton *)[item representedObject] isEnabled]; }

/* The panel past that side: the trailing one is on the right unless the
   row runs from the right. */
- (TRBoxView *)panelOn:(BOOL)right
{
  TRBoxView *row = _row;
  return right == ([[row node] layoutDirection] != TRDirectionRTL) ? _trailing : _leading;
}

- (void)put:(CGFloat)x
{
  TRBoxView *row = _row;
  if (row == nil) return;
  if (x != 0 && _offset == 0)
    {
      TRSwipe *other = gPulled;
      if (other != self) [other close: YES];
      gPulled = self;
    }
  if (x != 0)
    {
      TRBoxView *show = [self panelOn: x > 0], *hide = [self panelOn: x < 0];
      if (hide && ![row isSubviewHidden: hide]) [row setHidden: YES forSubview: hide];
      if (show == nil) x = 0;
      else
        {
          if ([row isSubviewHidden: show])
            {
              [row setHidden: NO forSubview: show];
              [row layoutTrellis];
            }
          CGFloat w = NSWidth([show frame]);
          x = MAX(-w, MIN(w, x));
        }
    }
  if (x == 0)
    {
      for (TRBoxView *p in @[ (id)_leading ?: [NSNull null], (id)_trailing ?: [NSNull null] ])
        if ([p isKindOfClass: [TRBoxView class]] && ![row isSubviewHidden: p]) [row setHidden: YES forSubview: p];
      if (gPulled == self) gPulled = nil;
    }
  if (x == _offset) return;
  _offset = x;
  [row setBoundsOrigin: NSMakePoint(x, [row bounds].origin.y)];
  [row setNeedsDisplay: YES];
}

- (void)pullBy:(CGFloat)points
{
  [_glide stop];
  if (points != 0) _last = points;
  [self put: _offset + points];
}

- (void)glideTo:(CGFloat)x animated:(BOOL)animated
{
  [_rest stop];
  _wheeling = NO;
  _from = _offset;
  _to = x;
  if (!animated || [TRBoxView reducesMotion] || ![[_row window] isVisible]) { [_glide stop]; [self put: x]; return; }
  if (x == _offset) return;
  _start = TRAnimationClock();
  if (_glide == nil) _glide = TRRearmTimerMake(self, @selector(step:), @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]);
  [_glide repeatEvery: 1.0 / 60];
}
- (void)step:(id)timer
{
  (void)timer;
  double t = (TRAnimationClock() - _start) / 0.2;
  if (t >= 1 || t < 0) { [_glide stop]; [self put: _to]; return; }
  CGFloat x = _from + (_to - _from) * (1 - pow(1 - t, 3));
  [self put: x == 0 ? _to : x];
}

/* Open when it's a third of the way out and not on its way back. */
- (void)letGo
{
  if (_offset == 0) { [self glideTo: 0 animated: NO]; return; }
  CGFloat w = NSWidth([[self panelOn: _offset > 0] frame]);
  BOOL back = _last != 0 && (_last > 0) != (_offset > 0);
  [self glideTo: fabs(_offset) >= w / 3 && !back ? copysign(w, _offset) : 0 animated: YES];
}

- (void)close:(BOOL)animated { if (_offset != 0 || _to != 0) [self glideTo: 0 animated: animated]; }

- (BOOL)wheel:(NSEvent *)event
{
  BOOL precise = NO, ended = NO, phased = NO;
#ifdef GNUSTEP
  CGFloat left = [event deltaX], up = [event deltaY];       /* above 0: to the right end */
#else
  CGFloat left = -[event scrollingDeltaX], up = [event scrollingDeltaY];
  precise = [event hasPreciseScrollingDeltas];
  if ([event momentumPhase] != NSEventPhaseNone) return _offset != 0;
  phased = [event phase] != NSEventPhaseNone;
  ended = ([event phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
#endif
  if (ended && _wheeling) { [self letGo]; return YES; }
  if ([event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagCommand | NSEventModifierFlagShift)) return NO;
  if (!_wheeling && (left == 0 || fabs(left) <= fabs(up))) return NO;
  if (!_wheeling && _offset == 0 && [self panelOn: left > 0] == nil) return NO;   /* for what's around it */
  _wheeling = YES;
  if (!precise && left != 0)
    {
      /* A notch of a wheel: far enough to open or to close. */
      if (_offset == 0) [self put: copysign(1, left)];     /* laid out: its width */
      TRBoxView *p = [self panelOn: _offset != 0 ? _offset > 0 : left > 0];
      [self pullBy: copysign(MAX(16 * fabs(left), NSWidth([p frame]) / 3 + 1), left)];
    }
  else [self pullBy: left];
  if (phased) return YES;
  if (_rest == nil) _rest = TRRearmTimerMake(self, @selector(rested:), @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]);
  [_rest fireAfter: 0.15];
  return YES;
}
- (void)rested:(id)timer { (void)timer; if (_wheeling) [self letGo]; }
@end

void TRSwipeCloseOthers(NSView *pressed)
{
  TRSwipe *s = gPulled;
  if (s != nil && ![pressed isDescendantOf: s->_row]) [s close: YES];
}

void TRSwipeCloseIn(NSView *view)
{
  TRSwipe *s = gPulled;
  if (s != nil && [s->_row isDescendantOf: view]) [s close: NO];
}
