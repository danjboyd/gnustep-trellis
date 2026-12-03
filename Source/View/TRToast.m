/* TRToast.m - <toast>: a passing message over its window (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRToast.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRNode.h"

@interface TRToastPanel : NSPanel
@end
@implementation TRToastPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
@end

/* A button's own target and action, kept while the toast relays them. */
@interface TRToastRelay : NSObject
{
@public
  __weak id target;
  SEL action;
  __weak NSButton *button;
}
@end
@implementation TRToastRelay
@end

@implementation TRToast
{
  TRBoxView *_content;
  NSString *_text;
  NSTimeInterval _timeout;
  TRToastPanel *_panel;
  NSMutableArray<TRToastRelay *> *_relays;
}

- (instancetype)initWithContent:(TRBoxView *)content
{
  if ((self = [super initWithFrame: NSZeroRect]) != nil)
    {
      _content = content;
      _timeout = 5;
      _relays = [NSMutableArray array];
    }
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self];
  [self tr_takeDown];
}

- (TRBoxView *)contentBox { return _content; }
- (NSTimeInterval)timeout { return _timeout; }
- (void)setTimeout:(NSTimeInterval)t { _timeout = t; }
- (BOOL)isShown { return _panel != nil && [_panel isVisible]; }
- (NSRect)screenFrame { return [self isShown] ? [_panel frame] : NSZeroRect; }
- (NSArray *)trellisAuxiliaryViews { return @[ _content ]; }

- (NSString *)text { return _text; }
- (void)setText:(NSString *)text
{
  _text = [text copy];
  NSView *label = [TRLoader viewWithIdentifier: @"tr-toast-text" inView: _content];
  if ([label isKindOfClass: [NSTextField class]])
    {
      [(NSTextField *)label setStringValue: _text ?: @""];
      NSView *sv = [label superview];
      if ([sv isKindOfClass: [TRBoxView class]]) [(TRBoxView *)sv invalidateSubview: label];
    }
}

- (void)showWithText:(NSString *)text
{
  [self setText: text];
  [self show];
}

/* Buttons in the toast: their action, then the toast goes. */
- (void)tr_relayButtonsIn:(NSView *)v
{
  if ([v isKindOfClass: [NSButton class]] && [(NSButton *)v target] != self)
    {
      TRToastRelay *r = [TRToastRelay new];
      r->target = [(NSButton *)v target];
      r->action = [(NSButton *)v action];
      r->button = (NSButton *)v;
      [_relays addObject: r];
      [(NSButton *)v setTarget: self];
      [(NSButton *)v setAction: @selector(tr_buttonPressed:)];
    }
  for (NSView *s in [v subviews]) [self tr_relayButtonsIn: s];
}

- (void)tr_buttonPressed:(id)sender
{
  for (TRToastRelay *r in _relays)
    if (r->button == sender)
      {
        if (r->action) [NSApp sendAction: r->action to: r->target from: sender];
        break;
      }
  [self hide];
}

- (void)show
{
  NSWindow *parent = [self window];
  if (parent == nil) return;
  if ([_relays count] == 0) [self tr_relayButtonsIn: _content];
  [_content.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
  TRRect f = _content.node.layoutFrame;
  NSSize size = NSMakeSize(ceil(f.width), ceil(f.height));
  if (_panel == nil)
    {
      _panel = [[TRToastPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                               styleMask: NSWindowStyleMaskBorderless
                                                 backing: NSBackingStoreBuffered defer: NO];
      [_panel setReleasedWhenClosed: NO];
      [_panel setHasShadow: YES];
      [_panel setOpaque: NO];
      [_panel setBackgroundColor: [NSColor clearColor]];
      [_panel setContentView: _content];
    }
  /* Where the pack puts toasts, a margin in from the window's content. */
  NSRect pr = [parent contentRectForFrameRect: [parent frame]];
  CGFloat m = 16, x, y;
  NSString *place = [TRRolePack toastPlacementForActiveTheme];
  if ([place isEqualToString: @"bottom-end"]) x = NSMaxX(pr) - size.width - m;
  else x = NSMidX(pr) - size.width / 2;
  if ([place isEqualToString: @"top"]) y = NSMaxY(pr) - size.height - m;
  else y = NSMinY(pr) + m;
  [_panel setFrame: NSMakeRect(round(x), round(y), size.width, size.height) display: NO];
  [_content setFrame: NSMakeRect(0, 0, size.width, size.height)];
  [_content layoutTrellis];
  if (![_panel parentWindow]) [parent addChildWindow: _panel ordered: NSWindowAbove];
  [_panel orderFront: nil];
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(hide) object: nil];
  if (_timeout > 0) [self performSelector: @selector(hide) withObject: nil afterDelay: _timeout];
}

- (void)tr_takeDown
{
  if (_panel == nil) return;
  NSWindow *parent = [_panel parentWindow];
  if (parent) [parent removeChildWindow: _panel];
  [_panel orderOut: nil];
}

- (void)hide
{
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(hide) object: nil];
  [self tr_takeDown];
}

- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (w != [self window]) [self hide];
  [super viewWillMoveToWindow: w];
}

@end
