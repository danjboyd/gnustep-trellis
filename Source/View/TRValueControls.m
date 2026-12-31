/* TRValueControls.m - see TRValueControls.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRValueControls.h"

static unichar TRPlainKey(NSEvent *event)
{
  NSString *cs = [event charactersIgnoringModifiers];
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                    | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  return m == 0 && [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
}

@implementation TRStepper

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      [self setMinValue: -1e9];
      [self setMaxValue: 1e9];
      [self setIncrement: 1];
      [self setValueWraps: NO];
      [self setAutorepeat: YES];
    }
  return self;
}

- (double)tr_onStep:(double)d
{
  double from = [self minValue] > -1e9 ? [self minValue] : 0, step = [self increment];
  if (step > 0)
    {
      double n = (d - from) / step;
      if (fabs(n - round(n)) < 1e-6) d = [[NSString stringWithFormat: @"%.12g", from + round(n) * step] doubleValue];
    }
  return MAX([self minValue], MIN([self maxValue], d));
}

/* The control adds the step itself for a click: what's sent has no 0.30000000000000004. */
- (BOOL)sendAction:(SEL)action to:(id)target
{
  double d = [self doubleValue], clean = [self tr_onStep: d];
  if (d != clean) [self setDoubleValue: clean];
  return [super sendAction: action to: target];
}

- (BOOL)acceptsFirstResponder { return [self isEnabled]; }
- (BOOL)canBecomeKeyView { return [self isEnabled] && ![self isHiddenOrHasHiddenAncestor]; }

- (void)keyDown:(NSEvent *)event
{
  double d = [self doubleValue], to = d;
  switch (TRPlainKey(event))
    {
    case NSUpArrowFunctionKey: case NSRightArrowFunctionKey: to = d + [self increment]; break;
    case NSDownArrowFunctionKey: case NSLeftArrowFunctionKey: to = d - [self increment]; break;
    case NSHomeFunctionKey: if ([self minValue] > -1e9) to = [self minValue]; break;
    case NSEndFunctionKey: if ([self maxValue] < 1e9) to = [self maxValue]; break;
    default: [super keyDown: event]; return;
    }
  if (![self isEnabled]) return;
  to = [self tr_onStep: to];
  if (to == d) return;
  [self setDoubleValue: to];
  [self sendAction: [self action] to: [self target]];
}
@end

@implementation TRColorWell

/* GNUstep's says nothing of a size; AppKit's is 44 wide. */
- (NSSize)trellisSizeForWidth:(CGFloat)width { (void)width; return NSMakeSize(44, 24); }

- (BOOL)acceptsFirstResponder { return [self isEnabled]; }
- (BOOL)canBecomeKeyView { return [self isEnabled] && ![self isHiddenOrHasHiddenAncestor]; }

- (void)keyDown:(NSEvent *)event
{
  unichar c = TRPlainKey(event);
  if (c != ' ' && c != '\r' && c != 3) { [super keyDown: event]; return; }
  if (![self isEnabled]) return;
  [self activate: YES];
  [NSApp orderFrontColorPanel: self];
}

/* Gone from its window: the panel's next colour isn't for it. */
- (void)viewWillMoveToWindow:(NSWindow *)window
{
  if (window == nil && [self isActive]) [self deactivate];
  [super viewWillMoveToWindow: window];
}
@end
