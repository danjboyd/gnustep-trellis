/* TRToast.m - <toast>: a passing message over its window (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRToast.h"
#import "TRBoxView+Internal.h"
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

#ifdef GNUSTEP
/* A view's own invalid rect (GNUstep keeps it in a protected ivar). */
@interface NSView (TRToastInvalid)
- (NSRect)tr_ownInvalidRect;
@end
@implementation NSView (TRToastInvalid)
- (NSRect)tr_ownInvalidRect { return _invalidRect; }
@end

#endif

@implementation TRToast
{
  TRBoxView *_content;
  NSString *_text;
  NSTimeInterval _timeout;
  TRToastPanel *_panel;
  NSMutableArray<TRToastRelay *> *_relays;
  __weak NSView *_overlayHost;   /* GNUstep: shown inside the window, over its content */
  BOOL _guarding;                /* GNUstep: the pre-display check is scheduled */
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
- (BOOL)isShown
{
  if (_overlayHost != nil && [_content superview] == _overlayHost) return YES;
  return _panel != nil && [_panel isVisible];
}
- (NSRect)screenFrame
{
  if (![self isShown]) return NSZeroRect;
  if (_overlayHost != nil && [_content superview] == _overlayHost)
    return [[_content window] convertRectToScreen: [_overlayHost convertRect: [_content frame] toView: nil]];
  return [_panel frame];
}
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
  [_content tr_layoutInSize: TRSizeMake(NAN, NAN)];
  TRRect f = _content.node.layoutFrame;
  NSSize size = NSMakeSize(ceil(f.width), ceil(f.height));
  CGFloat m = 16;
  NSString *place = [TRRolePack toastPlacementForActiveTheme];
#ifdef GNUSTEP
  /* GNUstep's X11 backend has no see-through child windows (a rounded
     toast shows black corners), so the toast goes inside the window, over
     its content, as libadwaita's AdwToastOverlay does. */
  NSView *cv = [parent contentView], *host = [cv superview];
  if (host != nil)
    {
      NSRect cf = [cv frame];
      CGFloat x = [place isEqualToString: @"bottom-end"] ? NSMaxX(cf) - size.width - m : NSMidX(cf) - size.width / 2;
      BOOL top = [place isEqualToString: @"top"];
      CGFloat y = [host isFlipped] ? (top ? NSMinY(cf) + m : NSMaxY(cf) - size.height - m)
                                   : (top ? NSMaxY(cf) - size.height - m : NSMinY(cf) + m);
      if ([_content superview] != host)
        {
          [_content removeFromSuperview];
          [host addSubview: _content positioned: NSWindowAbove relativeTo: cv];
        }
      [_content setFrame: NSMakeRect(round(x), round(y), size.width, size.height)];
      [_content layoutTrellis];
      [_content setNeedsDisplay: YES];
      _overlayHost = host;
      [self tr_scheduleGuard];
      [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(hide) object: nil];
      if (_timeout > 0) [self performSelector: @selector(hide) withObject: nil afterDelay: _timeout];
      return;
    }
#endif
  if (_panel == nil)
    {
      _panel = [[TRToastPanel alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                               styleMask: NSWindowStyleMaskBorderless
                                                 backing: NSBackingStoreBuffered defer: NO];
      [_panel setReleasedWhenClosed: NO];
      [_panel setHasShadow: YES];
      [_panel setOpaque: NO];
      if ([_panel respondsToSelector: @selector(setHidesOnDeactivate:)]) [(NSPanel *)_panel setHidesOnDeactivate: NO];
      [_panel setBackgroundColor: [NSColor clearColor]];
      [_panel setContentView: _content];
    }
  /* Where the pack puts toasts, a margin in from the window's content. */
  NSRect pr = [parent contentRectForFrameRect: [parent frame]];
  CGFloat x, y;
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

#ifdef GNUSTEP
/* gnustep-gui redraws only the views marked dirty: when something in the
   window's content redraws by itself (a list refreshing), it paints over
   the toast, a sibling above the content that nobody marked
   (mail-client: the top half of the toast went under the list). Just
   before each window display (GNUstep's autodisplay runs at order
   600000), if anything under the toast is dirty, draw it now, then redraw
   the toast's whole area in stacking order: content, then the toast.
   Redrawing the area, not the toast alone, keeps its translucent edges
   from building up. Scheduled only while the toast is shown. */
/* Whether anything in v's tree will redraw within r (v's coordinates).
   Only rects that will really be drawn count: a zero-size view keeps its
   needs-display flag for ever (it never draws), and must not keep the
   toast redrawing. */
static BOOL TRDirtyUnder(NSView *v, NSRect r)
{
  if (![v needsDisplay] || [v isHidden]) return NO;
  if (!NSIsEmptyRect(NSIntersectionRect([v tr_ownInvalidRect], r))) return YES;
  for (NSView *sv in [v subviews])
    {
      if (![sv needsDisplay]) continue;
      NSRect sr = NSIntersectionRect([sv convertRect: r fromView: v], [sv bounds]);
      if (!NSIsEmptyRect(sr) && TRDirtyUnder(sv, sr)) return YES;
    }
  return NO;
}

- (void)tr_scheduleGuard
{
  if (_guarding) return;
  _guarding = YES;
  [[NSRunLoop currentRunLoop] performSelector: @selector(tr_guardOverlay:) target: self argument: nil order: 599999
                                        modes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]];
}

- (void)tr_guardOverlay:(id)unused
{
  (void)unused;
  _guarding = NO;
  NSView *host = _overlayHost;
  if (host == nil || [_content superview] != host) return;   /* hidden: stop */
  NSRect tr = [_content frame];
  NSArray *subs = [host subviews];
  NSUInteger mine = [subs indexOfObjectIdenticalTo: _content];
  BOOL dirty = NO;
  for (NSUInteger i = 0; i < mine && !dirty; i++)
    {
      NSView *below = subs[i];
      NSRect r = NSIntersectionRect([below convertRect: tr fromView: host], [below bounds]);
      if (!NSIsEmptyRect(r) && TRDirtyUnder(below, r)) dirty = YES;
    }
  if (dirty)
    {
      for (NSUInteger i = 0; i < mine; i++) [subs[i] displayIfNeeded];
      /* Out to whole device pixels: at 1.5x the toast's edges fall
         inside pixels, which the content had just drawn over; redrawn
         only in part, they blended again each time. */
      NSRect d = [host convertRect: tr toView: nil];
      d = NSMakeRect(floor(NSMinX(d)), floor(NSMinY(d)), 0, 0);
      NSRect e = [host convertRect: tr toView: nil];
      d.size = NSMakeSize(ceil(NSMaxX(e)) - NSMinX(d), ceil(NSMaxY(e)) - NSMinY(d));
      [host displayRectIgnoringOpacity: NSIntersectionRect([host convertRect: d fromView: nil], [host bounds])];
    }
  [self tr_scheduleGuard];
}
#else
- (void)tr_scheduleGuard {}
#endif

- (void)tr_takeDown
{
  if (_overlayHost != nil && [_content superview] == _overlayHost)
    {
      [_overlayHost setNeedsDisplayInRect: [_content frame]];
      [_content removeFromSuperview];
    }
  _overlayHost = nil;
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
