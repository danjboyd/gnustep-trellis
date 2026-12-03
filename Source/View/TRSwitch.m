/* TRSwitch.m - <switch> (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRSwitch.h"
#import "TRRoles.h"

NSString *TRKindDirective(NSString *element, NSString *kind, NSString *name);   /* TRRoles.m */

@implementation TRSwitch

/* libs-gui 0.32 makes a new NSSwitch disabled (grey, no clicks); a
   switch is enabled until disabled="yes" says otherwise. */
- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    [self setEnabled: YES];
  return self;
}

- (BOOL)isOn { return [self state] == NSControlStateValueOn; }

- (void)setState:(NSControlStateValue)state
{
  BOOL changed = state != [self state];
  [super setState: state];
  if (changed && self.tr_stateDidChange) self.tr_stateDidChange(self);
}
- (void)setOn:(BOOL)on { [self setState: on ? NSControlStateValueOn : NSControlStateValueOff]; }

- (void)toggle
{
  if (![self isEnabled]) return;
  [self setOn: ![self isOn]];
  if ([self action]) [self sendAction: [self action] to: [self target]];
}

/* The pack's size ("-tr-size: 48 26"), else 40x22: NSSwitch's own
   intrinsic size is a few points on GNUstep. */
- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  (void)width;
  NSString *d = TRKindDirective(@"switch", @"default", @"size");
  NSArray *parts = [[d stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                     componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  if ([parts count] == 2 && [parts[0] doubleValue] > 0 && [parts[1] doubleValue] > 0)
    return NSMakeSize([parts[0] doubleValue], [parts[1] doubleValue]);
  return NSMakeSize(40, 22);
}

@end
