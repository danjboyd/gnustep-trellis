/* TRToggleButton.m - see TRToggleButton.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRToggleButton.h"
#import "TRBoxView.h"
#import "TRDrag+Internal.h"
#import "TRNode.h"

@protocol TRToggleThemeStyle
- (void)setGSThemeStyle:(NSString *)style;
@end

/* The button's state. GNUstep's headers type -state NSUInteger and its
   library NSInteger, so a typed call from here logs the mismatch: read
   it through the cell's object value (an NSNumber of the state) there. */
static BOOL TRToggleIsOn(NSButton *b)
{
#ifdef GNUSTEP
  return [[[b cell] objectValue] integerValue] == NSControlStateValueOn;
#else
  return [b state] == NSControlStateValueOn;
#endif
}

@implementation TRToggleButton
{
  __weak TRNode *_conditionedNode;   /* the node holding the on-state style */
}

/* Every way the state changes: code, a binding, a click (the control's
   tracking loop has finished when -mouseDown: returns), Space or Return
   (-performClick:). Not the cell: a styled button's TRFlatButtonCell
   replaces it. */
- (void)setState:(NSInteger)value { [super setState: value]; [self tr_refreshCheckedLook]; }
- (void)setObjectValue:(id)value { [super setObjectValue: value]; [self tr_refreshCheckedLook]; }
- (void)setIntValue:(int)value { [super setIntValue: value]; [self tr_refreshCheckedLook]; }
- (void)setIntegerValue:(NSInteger)value { [super setIntegerValue: value]; [self tr_refreshCheckedLook]; }
- (void)mouseDown:(NSEvent *)event
{
  if (gTRDrags && TRDragButtonPress(self, event)) return;
  [super mouseDown: event];
  [self tr_refreshCheckedLook];
}
- (void)performClick:(id)sender { [super performClick: sender]; [self tr_refreshCheckedLook]; }
- (BOOL)sendAction:(SEL)action to:(id)target
{
  /* Before the action runs, so the app sees the new look's state. */
  [self tr_refreshCheckedLook];
  return [super sendAction: action to: target];
}

- (void)tr_attachedToBox:(TRBoxView *)box node:(TRNode *)node
{
  if ([_checkedDeclarations length] && node != _conditionedNode)
    {
      NSError *err = nil;
      if ([box addConditionalStyle: _checkedDeclarations when: @"(-tr-state: checked)" forSubview: self error: &err])
        _conditionedNode = node;
      else
        NSLog(@"Trellis: a pack's checked kind doesn't parse: %@", [err localizedDescription]);
    }
  [self tr_refreshCheckedLook];
}

- (void)tr_refreshCheckedLook
{
  BOOL on = TRToggleIsOn(self);
  NSString *ts = on ? _checkedThemeStyle : _uncheckedThemeStyle;
  if (_checkedThemeStyle && [self respondsToSelector: @selector(setGSThemeStyle:)])
    [(id<TRToggleThemeStyle>)self setGSThemeStyle: ts ?: @""];
  NSView *sv = [self superview];
  if ([sv isKindOfClass: [TRBoxView class]])
    {
      TRNode *n = [(TRBoxView *)sv nodeForSubview: self];
      if (n && [n hasTrellisState: @"checked"] != on)
        {
          [n setTrellisState: @"checked" active: on];
          [(TRBoxView *)sv setNeedsTrellisLayout];
        }
    }
  [self setNeedsDisplay: YES];
}
@end
