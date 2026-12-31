/* TRPaneSheet.m - a sheet over one pane (see TRPaneSheet.h).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRPaneSheet.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRMarkup.h"
#import "TRBoxView+Internal.h"

static NSMapTable *gTRSheets;   /* pane -> sheet (weak both ways) */

static CGFloat TRSheetToken(NSString *name, CGFloat fallback)
{
  NSString *v = [TRRolePack themeTokensForActiveTheme][name] ?: [TRMarkupDocument builtinCustomProperties][name];
  return ([v length] && [v doubleValue] >= 0) ? [v doubleValue] : fallback;
}

/* Opening takes --tr-motion-slow (240 ms). Closing is a little quicker
   and moving between cards a little slower, in proportion. */
static NSTimeInterval TRSheetTime(double ofOpening)
{
  return TRMotionTime(@"--tr-motion-slow", 0.24) * ofOpening / 0.24;
}

static BOOL TRIsDescendant(NSView *v, NSView *of)
{
  return v != nil && of != nil && (v == of || [v isDescendantOf: of]);
}

@implementation TRPaneSheet
{
  NSView *_content;
  __weak NSView *_pane;
  __weak NSView *_from;
  BOOL _shown, _closing;
}

@synthesize content = _content;

+ (TRPaneSheet *)sheetOverView:(NSView *)pane
{
  return pane ? [gTRSheets objectForKey: pane] : nil;
}

- (instancetype)initWithContent:(NSView *)content
{
  if ((self = [super initWithFrame: NSZeroRect]))
    {
      _content = content;
      [self addSubview: content];
    }
  return self;
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (BOOL)isShown { return _shown; }
- (NSView *)pane { return _pane; }

/* The content's rectangle in the pane: the pack's inset on every side,
   the whole pane when it's narrower than the fill width. */
- (NSRect)tr_contentRectInBounds:(NSRect)b
{
  CGFloat inset = TRSheetToken(@"--tr-sheet-inset", 24), below = TRSheetToken(@"--tr-sheet-fill-below", 640);
  if (NSWidth(b) < below) return b;
  return NSInsetRect(b, MIN(inset, NSWidth(b) / 4), MIN(inset, NSHeight(b) / 4));
}

- (NSRect)contentFrame
{
  return [self tr_contentRectInBounds: _pane ? [_pane bounds] : [self bounds]];
}

/* Over the pane, in the window's content view: the same place, followed
   as the pane moves or resizes. */
- (void)tr_follow
{
  NSView *pane = _pane, *host = [[pane window] contentView];
  if (pane == nil || host == nil) return;
  [self setFrame: [host convertRect: [pane bounds] fromView: pane]];
  NSRect r = [self tr_contentRectInBounds: [self bounds]];
  if (!NSEqualRects([_content frame], r))
    {
      [_content setFrame: r];
      if ([_content isKindOfClass: [TRBoxView class]]) [(TRBoxView *)_content layoutTrellis];
    }
  [self setNeedsDisplay: YES];
}

- (void)tr_paneMoved:(NSNotification *)n { if (_shown) [self tr_follow]; }

/* The pane's views take no focus while it's up: focus that lands there
   (a click elsewhere, Tab) goes into the sheet. */
- (void)tr_windowUpdated:(NSNotification *)n
{
  if (!_shown || _closing) return;
  NSResponder *fr = [[self window] firstResponder];
  if ([fr isKindOfClass: [NSView class]] && TRIsDescendant((NSView *)fr, _pane) && !TRIsDescendant((NSView *)fr, self))
    [self tr_focusContent];
}

- (void)tr_focusContent
{
  NSWindow *w = [self window];
  NSView *first = nil;
  if ([_content acceptsFirstResponder]) first = _content;
  else
    {
      NSView *k = [_content nextValidKeyView];
      if (TRIsDescendant(k, _content)) first = k;
    }
  [w makeFirstResponder: first ?: (NSView *)self];
}
- (BOOL)acceptsFirstResponder { return _shown; }

- (void)showOverView:(NSView *)pane fromView:(NSView *)from animated:(BOOL)animated
{
  NSWindow *w = [pane window];
  if (_shown || w == nil || [TRPaneSheet sheetOverView: pane] != nil) return;
  _pane = pane;
  _from = from;
  if (gTRSheets == nil) gTRSheets = [NSMapTable weakToWeakObjectsMapTable];
  [gTRSheets setObject: self forKey: pane];
  [[w contentView] addSubview: self positioned: NSWindowAbove relativeTo: nil];
  _shown = YES;
  [self tr_follow];
  [pane setPostsFrameChangedNotifications: YES];
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  [nc addObserver: self selector: @selector(tr_paneMoved:) name: NSViewFrameDidChangeNotification object: pane];
  [nc addObserver: self selector: @selector(tr_paneMoved:) name: NSWindowDidResizeNotification object: w];
  [nc addObserver: self selector: @selector(tr_windowUpdated:) name: NSWindowDidUpdateNotification object: w];
  [self tr_focusContent];
  if (animated && from != nil && [from window] == w && ![from isHiddenOrHasHiddenAncestor])
    {
      [_content setHidden: YES];
      [TRViewTransition morphFromView: from toView: _content duration: TRSheetTime(0.24) completion: nil];
    }
  [self setNeedsDisplay: YES];
}

- (BOOL)requestClose
{
  if (!_shown || _closing) return NO;
  id<TRPaneSheetDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(paneSheetShouldClose:)] && ![d paneSheetShouldClose: self]) return NO;
  [self closeAnimated: YES];
  return YES;
}

- (void)tr_finishClose
{
  NSWindow *w = [self window];
  NSView *back = _from;
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  if (_pane) [gTRSheets removeObjectForKey: _pane];
  [self removeFromSuperview];
  _shown = NO;
  _closing = NO;
  if (back && [back window] == w && [back acceptsFirstResponder]) [w makeFirstResponder: back];
  else if ([[w firstResponder] isKindOfClass: [NSView class]] && TRIsDescendant((NSView *)[w firstResponder], self))
    [w makeFirstResponder: nil];
  id<TRPaneSheetDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(paneSheetDidClose:)]) [d paneSheetDidClose: self];
}

- (void)closeAnimated:(BOOL)animated
{
  if (!_shown || _closing) return;
  _closing = YES;
  NSView *to = nil;
  id<TRPaneSheetDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(paneSheetViewToCloseTo:)]) to = [d paneSheetViewToCloseTo: self];
  else to = _from;
  /* Back to it only where it can be seen, in the pane. */
  NSView *pane = _pane;
  BOOL visible = to != nil && [to window] == [self window] && ![to isHiddenOrHasHiddenAncestor] && pane != nil
                 && NSIntersectsRect([pane visibleRect], [pane convertRect: [to bounds] fromView: to]);
  if (animated && visible)
    {
      __weak TRPaneSheet *weakSelf = self;
      [TRViewTransition morphFromView: _content toView: to duration: TRSheetTime(0.19) completion: ^{ [weakSelf tr_finishClose]; }];
      return;
    }
  [self tr_finishClose];
}

- (void)replaceContent:(NSView *)content forward:(BOOL)forward animated:(BOOL)animated
{
  if (content == nil || content == _content) return;
  NSView *old = _content;
  _content = content;
  [self addSubview: content];
  [content setFrame: [old frame]];
  if ([content isKindOfClass: [TRBoxView class]]) [(TRBoxView *)content layoutTrellis];
  BOOL hadFocus = [[[self window] firstResponder] isKindOfClass: [NSView class]]
                  && TRIsDescendant((NSView *)[[self window] firstResponder], old);
  void (^done)(void) = ^{
    [old removeFromSuperview];
    if (hadFocus) [self tr_focusContent];
  };
  if (animated && _shown)
    {
      [content setHidden: YES];
      [TRViewTransition slideFromView: old toView: content forward: forward duration: TRSheetTime(0.26) completion: done];
    }
  else done();
}

/* The dimmed pane: drawn over it, every click on it asks to close, and it
   scrolls nothing. */
- (void)drawRect:(NSRect)r
{
  CGFloat a = TRSheetToken(@"--tr-sheet-dim", 0.32);
  [[NSColor colorWithCalibratedWhite: 0 alpha: MIN(1, a)] set];
  NSRectFillUsingOperation(NSIntersectionRect(r, [self bounds]),
#ifdef GNUSTEP
                           NSCompositeSourceOver
#else
                           NSCompositingOperationSourceOver
#endif
                           );
}

- (NSView *)hitTest:(NSPoint)p
{
  if (!_shown || [self isHidden]) return nil;
  NSPoint local = [self convertPoint: p fromView: [self superview]];
  if (!NSPointInRect(local, [self bounds])) return nil;
  NSView *inside = [super hitTest: p];
  return inside ?: self;
}
- (void)mouseDown:(NSEvent *)e { [self requestClose]; }
- (void)rightMouseDown:(NSEvent *)e {}
- (void)otherMouseDown:(NSEvent *)e {}
- (void)scrollWheel:(NSEvent *)e {}
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }

- (void)cancelOperation:(id)sender { [self requestClose]; }
- (void)keyDown:(NSEvent *)e
{
  NSString *c = [e charactersIgnoringModifiers];
  if ([c length] == 1 && [c characterAtIndex: 0] == 0x1b) { [self requestClose]; return; }
  [super keyDown: e];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

@end
