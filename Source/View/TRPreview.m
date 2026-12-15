/* TRPreview.m - <preview>: a quick look over the window. */

#import "TRPreview.h"
#import "TRBoxView.h"
#import "TRLoader.h"

@class TRPreview;

@interface TRPreview (TRPanel)
- (void)tr_key:(NSEvent *)e handled:(BOOL *)handled;
@end

/* The scrim over the parent window: a click closes the preview. */
@interface TRPreviewScrim : NSView
{
@public
  __weak TRPreview *preview;
}
@end
@implementation TRPreviewScrim
- (void)drawRect:(NSRect)r
{
  [[NSColor colorWithCalibratedWhite: 0 alpha: 0.25] set];
#ifdef GNUSTEP
  NSRectFillUsingOperation(r, NSCompositeSourceOver);
#else
  NSRectFillUsingOperation(r, NSCompositingOperationSourceOver);
#endif
}
- (void)mouseDown:(NSEvent *)e { [preview close]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
@end

/* Where the keyboard starts: it takes no focus, and Tab goes on to the
   content's first control. */
@interface TRPreviewAnchor : NSView
{
@public
  __weak TRBoxView *root;
}
@end
@implementation TRPreviewAnchor
- (BOOL)acceptsFirstResponder { return NO; }
- (NSView *)nextKeyView { return root.firstKeyView; }
@end

@interface TRPreviewPanel : NSPanel
{
@public
  __weak TRPreview *preview;
}
@end
@implementation TRPreviewPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)sendEvent:(NSEvent *)e
{
  if ([e type] == NSEventTypeKeyDown)
    {
      BOOL handled = NO;
      [preview tr_key: e handled: &handled];
      if (handled) return;
    }
  [super sendEvent: e];
}
- (void)cancelOperation:(id)sender { [preview close]; }
@end

@implementation TRPreview
{
  TRBoxView *_contentBox;
  TRPreviewPanel *_panel;
  NSWindow *_scrimWindow;
  __weak NSWindow *_parent;
  __weak NSResponder *_previousFocus;
  TRBoxView *_root, *_footer;
  NSScrollView *_scroll;
  NSTextField *_hintLabel;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _contentBox = [TRBoxView boxWithStyle: @"flex-direction: column"];
      _preferredWidth = 640;
    }
  return self;
}

- (TRBoxView *)contentBox { return _contentBox; }
- (BOOL)isShown { return _panel != nil && [_panel isVisible]; }

- (void)setHint:(NSString *)hint
{
  _hint = [hint copy];
  if (_hintLabel) [_hintLabel setStringValue: _hint ?: @""];
}

static NSTextField *TRPreviewLabel(NSString *s)
{
  NSTextField *f = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
  [f setStringValue: s ?: @""];
  [f setEditable: NO];
  [f setSelectable: NO];
  [f setBezeled: NO];
  [f setBordered: NO];
  [f setDrawsBackground: NO];
  return f;
}

/* Lays the content out at the panel's width; the panel as tall as it
   needs, up to the window's height less a margin (the rest scrolls). */
- (void)tr_layoutInWindow:(NSWindow *)w
{
  NSRect wf = [w frame];
  CGFloat width = MIN(_preferredWidth, NSWidth(wf) - 48);
  [_contentBox.node layoutWithAvailableSize: TRSizeMake(width, NAN)];
  CGFloat contentH = ceil(_contentBox.node.layoutFrame.height);
  [_footer.node layoutWithAvailableSize: TRSizeMake(width, NAN)];
  CGFloat footerH = [_hint length] ? ceil(_footer.node.layoutFrame.height) : 0;
  CGFloat height = MIN(contentH + footerH, NSHeight(wf) - 48);
  [_contentBox setFrame: NSMakeRect(0, 0, width, contentH)];
  [_contentBox layoutTrellis];
  NSRect frame = NSMakeRect(NSMidX(wf) - width / 2, NSMidY(wf) - height / 2, width, height);
  [_panel setFrame: frame display: NO];
  [_root setFrame: NSMakeRect(0, 0, width, height)];
  [_root layoutTrellis];
}

- (void)showInWindow:(NSWindow *)w
{
  if (w == nil) return;
  if ([self isShown]) [self close];
  _parent = w;
  _previousFocus = [w firstResponder];
  /* The scrim: a child window over the parent's frame. */
  _scrimWindow = [[NSWindow alloc] initWithContentRect: [w frame] styleMask: NSWindowStyleMaskBorderless
                                               backing: NSBackingStoreBuffered defer: NO];
  [_scrimWindow setReleasedWhenClosed: NO];
  [_scrimWindow setOpaque: NO];
  [_scrimWindow setBackgroundColor: [NSColor clearColor]];
  TRPreviewScrim *scrim = [[TRPreviewScrim alloc] initWithFrame: [[_scrimWindow contentView] bounds]];
  scrim->preview = self;
  [_scrimWindow setContentView: scrim];
  [_scrimWindow setFrame: [w frame] display: NO];
  /* The panel: the content in a scroll view, the hint line under it. */
  _panel = [[TRPreviewPanel alloc] initWithContentRect: NSMakeRect(0, 0, _preferredWidth, 400)
                                             styleMask: NSWindowStyleMaskBorderless
                                               backing: NSBackingStoreBuffered defer: NO];
  _panel->preview = self;
  [_panel setReleasedWhenClosed: NO];
  /* The theme may draw it as its own (rounded, a shadow, a material). */
  if ([_panel respondsToSelector: @selector(setGSThemeStyle:)])
    [(id)_panel performSelector: @selector(setGSThemeStyle:) withObject: @"preview"];
  _root = [TRBoxView boxWithStyle: @"flex-direction: column; background-color: Canvas; border: 1px solid -tr-separator"];
  _scroll = [[NSScrollView alloc] initWithFrame: NSMakeRect(0, 0, _preferredWidth, 300)];
  [_scroll setHasVerticalScroller: YES];
  [_scroll setBorderType: NSNoBorder];
  [_scroll setDrawsBackground: NO];
  [_contentBox removeFromSuperview];
  [_scroll setDocumentView: _contentBox];
  [_root addSubview: _scroll style: @"flex-grow: 1; flex-shrink: 1; min-height: 0"];
  _footer = [TRBoxView boxWithStyle: @"flex-direction: row; justify-content: center; padding: 8px 12px; border-top: 1px solid -tr-separator"];
  _hintLabel = TRPreviewLabel(_hint);
  [_footer addSubview: _hintLabel style: @"color: GrayText; font-size: 11px"];
  [_root addSubview: _footer style: [_hint length] ? @"" : @"display: none"];
  [_panel setContentView: _root];
  TRPreviewAnchor *anchor = [[TRPreviewAnchor alloc] initWithFrame: NSZeroRect];
  anchor->root = _root;
  [_root addSubview: anchor style: @"display: none"];
  [_panel setInitialFirstResponder: anchor];
  [self tr_layoutInWindow: w];
  [w addChildWindow: _scrimWindow ordered: NSWindowAbove];
  [_scrimWindow orderFront: nil];
  [w addChildWindow: _panel ordered: NSWindowAbove];
  [_panel makeKeyAndOrderFront: nil];
  [_panel makeFirstResponder: nil];   /* the preview itself */
}

- (void)close
{
  if (_panel == nil) return;
  NSWindow *w = _parent;
  TRPreviewPanel *p = _panel;
  _panel = nil;
  p->preview = nil;
  [w removeChildWindow: p];
  [p orderOut: nil];
  if (_scrimWindow)
    {
      [w removeChildWindow: _scrimWindow];
      [_scrimWindow orderOut: nil];
      _scrimWindow = nil;
    }
  /* The content back out of the scroll view properly: a clip view whose
     document view was only removed from it messages it when it goes. */
  [_scroll setDocumentView: nil];
  [_contentBox removeFromSuperview];
  _scroll = nil;
  _root = nil;
  _footer = nil;
  _hintLabel = nil;
  if (w)
    {
      [w makeKeyWindow];
      NSResponder *prev = _previousFocus;
      if (prev) [w makeFirstResponder: prev];
    }
  id o = _owner;
  if ([o respondsToSelector: @selector(trellisPreviewDidClose:)]) [o trellisPreviewDidClose: self];
}

- (void)setContent:(NSView *)content
{
  if (content == nil) return;
  NSResponder *fr = [_panel firstResponder];
  BOOL focusInOld = [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: _contentBox];
  for (NSView *s in [[_contentBox subviews] copy]) [s removeFromSuperview];
  if ([content isKindOfClass: [TRBoxView class]]) [_contentBox addSubview: content style: @"flex-shrink: 0"];
  else [_contentBox addSubview: content];
  if (_panel && _parent) [self tr_layoutInWindow: _parent];
  if (focusInOld) [_panel makeFirstResponder: nil];
}

/* Keys (see TRPreview.h). */
- (void)tr_send:(SEL)action
{
  id o = _owner;
  if (action && [o respondsToSelector: action]) [NSApp sendAction: action to: o from: self];
}

- (void)tr_key:(NSEvent *)e handled:(BOOL *)handled
{
  NSString *c = [e charactersIgnoringModifiers];
  unichar ch = [c length] ? [c characterAtIndex: 0] : 0;
  BOOL esc = ch == 27, space = ch == ' ', ret = (ch == '\r' || ch == '\n' || ch == 3);
  BOOL left = ch == NSLeftArrowFunctionKey, right = ch == NSRightArrowFunctionKey;
  NSResponder *fr = [_panel firstResponder];
  BOOL inText = [fr isKindOfClass: [NSText class]] || [fr isKindOfClass: [NSTextField class]];
  BOOL onControl = !inText && [fr isKindOfClass: [NSControl class]];
  if (esc) { [self close]; *handled = YES; return; }
  if (inText) return;
  if (left || right)
    {
      [self tr_send: left ? _previousAction : _nextAction];
      *handled = YES;
      return;
    }
  if (onControl) return;   /* Space and Return press the focused control */
  if (space) { [self close]; *handled = YES; return; }
  if (ret) { [self tr_send: _openAction]; *handled = YES; return; }
}

@end
