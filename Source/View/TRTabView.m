/* TRTabView.m - tabs inside a view (local prototype on 0.13.7).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTabView.h"
#import "TRTabView+Internal.h"
#import "TRBoxView.h"
#import "TRIcon.h"
#import "TRRoles.h"
#import "TRMarkup.h"
#include <dispatch/dispatch.h>   /* dispatch_async: gnustep-base 1.32 no longer includes it */
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

/* ---- One tab --------------------------------------------------------- */

@interface TRTabItem : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSView *view;
@property (nonatomic) BOOL closable;
/* What had the keyboard inside this tab when it was last left. */
@property (nonatomic, weak) NSResponder *lastResponder;
/* Layout, in the strip's coordinates. */
@property (nonatomic) NSRect frame;
@property (nonatomic) NSRect closeFrame;
@property (nonatomic) BOOL alone;         /* it is the whole strip (loneTabFillsStrip) */
@property (nonatomic) CGFloat reserved;   /* then: what the end view takes of it, beside the close button */
@property (nonatomic) BOOL shown;
@property (nonatomic) BOOL attention;
@property (nonatomic) BOOL stripHidden;
@property (nonatomic, copy) TRTabAppearance *appearance;
@property (nonatomic, copy) NSString *toolTip;
@end

@implementation TRTabItem
@end

@implementation TRTabAppearance
- (id)copyWithZone:(NSZone *)zone
{
  TRTabAppearance *c = [[TRTabAppearance allocWithZone: zone] init];
  c.tint = _tint; c.leadingBadge = _leadingBadge; c.trailingCount = _trailingCount; c.trailingIcon = _trailingIcon;
  c.tintText = _tintText; c.countTint = _countTint; c.countText = _countText;
  return c;
}
- (BOOL)isEqual:(id)o
{
  if (![o isKindOfClass: [TRTabAppearance class]]) return NO;
  TRTabAppearance *a = o;
  return (_tint == a.tint || [_tint isEqual: a.tint]) && (_leadingBadge == a.leadingBadge || [_leadingBadge isEqual: a.leadingBadge])
         && _trailingCount == a.trailingCount && (_trailingIcon == a.trailingIcon || [_trailingIcon isEqual: a.trailingIcon])
         && (_tintText == a.tintText || [_tintText isEqual: a.tintText])
         && (_countTint == a.countTint || [_countTint isEqual: a.countTint])
         && (_countText == a.countText || [_countText isEqual: a.countText]);
}
- (NSUInteger)hash { return [_tint hash] ^ [_leadingBadge hash] ^ (NSUInteger)_trailingCount ^ [_trailingIcon hash]; }
@end

/* ---- The strip ------------------------------------------------------- */

@interface TRTabView ()
- (NSArray<TRTabItem *> *)tr_items;
- (TRTabItem *)tr_selectedItem;
- (NSRect)tr_addFrame;
- (NSRect)tr_overflowFrame;
- (void)tr_selectItem:(TRTabItem *)item byClick:(BOOL)click;
- (void)tr_selectOffset:(NSInteger)delta;
- (void)tr_selectEnd:(BOOL)last;
- (void)tr_addPressed;
- (void)tr_overflowPressedWithEvent:(NSEvent *)event;
- (void)tr_layout;
- (void)tr_moveItem:(TRTabItem *)item toIndex:(NSUInteger)index notify:(BOOL)notify;
- (void)tr_moveSelectedBy:(NSInteger)delta;
- (void)tr_moveSelectedToEnd:(BOOL)last;
- (void)tr_notifyMovedIdentifier:(NSString *)identifier toIndex:(NSUInteger)index;
- (void)tr_notifyWillMoveIdentifier:(NSString *)identifier;
- (void)tr_notifyMoveEndedUnmoved:(NSString *)identifier;
- (nullable id)tr_dropTarget;
/* An area's rounded group (TRTabArea.m): 0 for none. */
- (void)tr_setCornerRadius:(CGFloat)radius;
- (void)tr_doubleClicked:(NSString *)identifier;
- (nullable NSMenu *)tr_menuForIdentifier:(NSString *)identifier;
@end

/* What a TRTabArea answers for a tab dragged off its group's strip and
   let go (private; TRTabArea.m). */
@protocol TRTabDropTarget
- (BOOL)tr_tabView:(TRTabView *)tabView dropTab:(NSString *)identifier atWindowPoint:(NSPoint)point;
- (void)tr_tabView:(TRTabView *)tabView dragTab:(NSString *)identifier overWindowPoint:(NSPoint)point;
@end

#ifdef GNUSTEP
#define TR_OP_OVER NSCompositeSourceOver
#define TR_OP_ATOP NSCompositeSourceAtop
#else
#define TR_OP_OVER NSCompositingOperationSourceOver
#define TR_OP_ATOP NSCompositingOperationSourceAtop
#endif

#ifdef GNUSTEP
#define TR_DRAG_EVENTS (NSLeftMouseDraggedMask | NSLeftMouseUpMask | NSKeyDownMask)
#else
#define TR_DRAG_EVENTS (NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp | NSEventMaskKeyDown)
#endif

@interface TRTabStripView : NSView
- (void)tr_resetToolTips;
@end
@interface TRTabStripView ()
{
@public
  __weak TRTabView *_owner;
  __weak TRTabItem *_hover;
  BOOL _hoverClose, _hoverAdd, _hoverOverflow;
  BOOL _hovering, _tipsWait;   /* laying out for the pointer; the tooltips come after it */
  NSTrackingRectTag _tracking;
}
@end

static NSColor *TRTabToken(NSString *name, NSColor *fallback)
{
  NSColor *c = TRColorFromCSS([NSString stringWithFormat: @"var(%@)", name]);
  return c ?: fallback;
}

/* The first of two tokens the pack defines, else the fallback. */
static NSColor *TRTabToken2(NSString *name, NSString *generic, NSColor *fallback)
{
  NSColor *c = TRColorFromCSS([NSString stringWithFormat: @"var(%@)", name]);
  return c ?: TRTabToken(generic, fallback);
}

/* A token's raw value: the active pack's, else Trellis's own. */
static NSString *TRTabRaw(NSString *name)
{
  NSString *v = [TRRolePack themeTokensForActiveTheme][name] ?: [TRMarkupDocument builtinCustomProperties][name];
  return [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
}

/* The selected tab's text on a "--tr-state-NAME[, #fallback]" tint with
   no tintText: the pack's --tr-state-NAME-text, else nil (since 0.14.2;
   cromatic-theme). */
static NSColor *TRTabStateText(NSString *tint)
{
  NSString *name = [[[tint componentsSeparatedByString: @","] firstObject]
                     stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  if (![name hasPrefix: @"--tr-state-"]) return nil;
  NSString *key = [name stringByAppendingString: @"-text"];
  if ([TRRolePack themeTokensForActiveTheme][key] == nil) return nil;
  return TRColorFromCSS([NSString stringWithFormat: @"var(%@)", key]);
}

/* gnustep-gui 0.32.0 has no -isTemplate (macOS and newer libs-gui do):
   asked only where the image answers it. */
@protocol TRTabTemplateQuery
- (BOOL)isTemplate;
@end

/* An icon in a colour: a symbolic image is tinted, a full-colour one is
   drawn as is. Kept per name, size and colour (no context per draw). */
static NSImage *TRTabIcon(NSString *name, NSColor *colour)
{
  static NSMutableDictionary *cache;
  if (cache == nil) cache = [NSMutableDictionary dictionary];
  NSColor *c = [colour colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]] ?: colour;
  NSString *key = [NSString stringWithFormat: @"%@|%.3f,%.3f,%.3f,%.3f", name, [c redComponent], [c greenComponent],
                   [c blueComponent], [c alphaComponent]];
  NSImage *img = cache[key];
  if (img) return img;
  NSImage *src = TRIconImage(name, 16, NO);
  if (src == nil) return nil;
  BOOL tmpl = [src respondsToSelector: @selector(isTemplate)] && [(id<TRTabTemplateQuery>)src isTemplate];
  if (!TRIconImageIsSymbolic(src) && !tmpl) { cache[key] = src; return src; }
  img = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
  [img lockFocus];
  [src drawInRect: NSMakeRect(0, 0, 16, 16) fromRect: NSZeroRect operation: TR_OP_OVER fraction: 1.0];
  [c set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, 16, 16), TR_OP_ATOP);
  [img unlockFocus];
  if ([cache count] > 64) [cache removeAllObjects];
  cache[key] = img;
  return img;
}

static CGFloat TRTabLength(NSString *name, CGFloat fallback)
{
  NSString *v = TRTabRaw(name);
  if ([v length] == 0 || [v hasPrefix: @"var("]) return fallback;
  CGFloat f = [v doubleValue];
  return f > 0 || [v hasPrefix: @"0"] ? f : fallback;
}

static NSFont *TRTabSmallFont(void) { return [NSFont systemFontOfSize: MAX(9, [NSFont systemFontSize] - 2)]; }

/* The widths a tab's extras take: the attention dot, the leading badge,
   the trailing count and icon. */
static CGFloat TRTabBadgeWidth(NSString *text)
{
  if ([text length] == 0) return 0;
  return ceil([text sizeWithAttributes: @{ NSFontAttributeName: TRTabSmallFont() }].width) + 10;
}

static CGFloat TRTabExtrasWidth(TRTabItem *it)
{
  CGFloat w = 0;
  if (it.attention) w += 10;
  TRTabAppearance *a = it.appearance;
  if ([a.leadingBadge length]) w += TRTabBadgeWidth(a.leadingBadge) + 6;
  if (a.trailingCount > 0) w += TRTabBadgeWidth([NSString stringWithFormat: @"%ld", (long)a.trailingCount]) + 6;
  if ([a.trailingIcon length]) w += 16 + 6;
  return w;
}

/* The area's say on a rounded group's focus line: its colour, or nil. */
@interface NSObject (TRTabGroupFrameArea)
- (nullable NSColor *)tr_ringColourForGroup:(TRTabView *)g width:(CGFloat *)width;
@end

/* Rounds a group's corners: over its other subviews, taking no clicks, it
   paints what lies outside the rounded path in the colour behind, and the
   line along the path. TRTabView draws it again after anything under it. */
@interface TRTabGroupFrame : NSView
@property (nonatomic) CGFloat radius;
@end
@implementation TRTabGroupFrame
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect b = [self bounds];
  NSBezierPath *out = [NSBezierPath bezierPathWithRect: b];
  [out appendBezierPath: [NSBezierPath bezierPathWithRoundedRect: b xRadius: _radius yRadius: _radius]];
  [out setWindingRule: NSEvenOddWindingRule];
  [TRTabToken2(@"--tr-tab-group-behind", @"--tr-window", [NSColor windowBackgroundColor]) set];
  [out fill];
  NSBezierPath *line = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(b, 0.5, 0.5) xRadius: _radius - 0.5 yRadius: _radius - 0.5];
  [line setLineWidth: 1];
  [TRTabToken(@"--tr-border", [NSColor gridColor]) set];
  [line stroke];
  /* The part of the focus line that bends inside the group's square. */
  TRTabView *g = (TRTabView *)[self superview];
  id area = [g tr_dropTarget];
  CGFloat w = 0;
  NSColor *ring = [area respondsToSelector: @selector(tr_ringColourForGroup:width:)] ? [area tr_ringColourForGroup: g width: &w] : nil;
  if (ring == nil) return;
  NSBezierPath *r = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(b, -w / 2, -w / 2) xRadius: _radius + w / 2 yRadius: _radius + w / 2];
  [r setLineWidth: w];
  [ring set];
  [r stroke];
}
@end

static NSFont *TRTabFont(void) { return [NSFont systemFontOfSize: [NSFont systemFontSize]]; }

@implementation TRTabStripView

- (BOOL)isFlipped { return YES; }
/* A Tab stop, but a click doesn't take the keyboard: the window makes a
   clicked view first responder before its -mouseDown: (libs-gui
   NSWindow.m, as AppKit), which would take it from the chat a close
   button or "+" leaves alone. A click on a tab gives it to the tab. */
- (BOOL)acceptsFirstResponder
{
  NSEvent *e = [NSApp currentEvent];
  if ([e type] == NSEventTypeLeftMouseDown && [e window] == [self window]) return NO;
  return [[_owner tr_items] count] > 0;
}
- (BOOL)canBecomeKeyView { return [[_owner tr_items] count] > 0 && ![self isHiddenOrHasHiddenAncestor] && [self window] != nil; }
- (BOOL)becomeFirstResponder { [self setNeedsDisplay: YES]; return YES; }
- (BOOL)resignFirstResponder { [self setNeedsDisplay: YES]; return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }

/* Hover: a tracking rect over the strip (libs-gui has no
   NSTrackingArea). Entering and leaving update it; moving within the
   strip does where the window sends mouse-moved events. */
- (void)tr_resetTracking
{
  if (_tracking) { [self removeTrackingRect: _tracking]; _tracking = 0; }
  if ([self window] != nil && !NSIsEmptyRect([self bounds]))
    _tracking = [self addTrackingRect: [self bounds] owner: self userData: NULL assumeInside: NO];
}
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self tr_resetTracking]; }
- (void)setFrame:(NSRect)f { [super setFrame: f]; [self tr_resetTracking]; }
- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (_tracking && w != [self window]) { [self removeTrackingRect: _tracking]; _tracking = 0; }
  [super viewWillMoveToWindow: w];
}

- (void)tr_hoverAt:(NSPoint)p
{
  TRTabItem *h = nil;
  for (TRTabItem *it in [_owner tr_items]) if (it.shown && NSPointInRect(p, it.frame)) h = it;
  BOOL hc = h != nil && NSPointInRect(p, h.closeFrame);
  BOOL ha = NSPointInRect(p, [self convertRect: [_owner tr_addFrame] fromView: _owner]);
  BOOL ho = NSPointInRect(p, [self convertRect: [_owner tr_overflowFrame] fromView: _owner]);
  if (h != _hover || hc != _hoverClose || ha != _hoverAdd || ho != _hoverOverflow)
    {
      _hover = h; _hoverClose = hc; _hoverAdd = ha; _hoverOverflow = ho;
      _hovering = YES;
      [_owner tr_layout];   /* a hovered tab shows its close button */
      _hovering = NO;
      [self setNeedsDisplay: YES];
    }
}

- (void)mouseMoved:(NSEvent *)e { [self tr_hoverAt: [self convertPoint: [e locationInWindow] fromView: nil]]; }
- (void)mouseEntered:(NSEvent *)e
{
  (void)e;
  [self tr_hoverAt: [self convertPoint: [[self window] mouseLocationOutsideOfEventStream] fromView: nil]];
}
- (void)mouseExited:(NSEvent *)e { (void)e; [self tr_hoverAt: NSMakePoint(-1e6, -1e6)]; }

- (void)mouseDown:(NSEvent *)e
{
  NSPoint p = [self convertPoint: [e locationInWindow] fromView: nil];
  if (NSPointInRect(p, [self convertRect: [_owner tr_addFrame] fromView: _owner])) { [_owner tr_addPressed]; return; }
  if (NSPointInRect(p, [self convertRect: [_owner tr_overflowFrame] fromView: _owner])) { [_owner tr_overflowPressedWithEvent: e]; return; }
#ifndef GNUSTEP
  if ([e modifierFlags] & NSEventModifierFlagControl) { [self rightMouseDown: e]; return; }   /* Ctrl-click: the menu */
#endif
  for (TRTabItem *it in [[_owner tr_items] copy])
    {
      if (!it.shown || !NSPointInRect(p, it.frame)) continue;
      if (NSPointInRect(p, it.closeFrame)) { [_owner closeTabWithIdentifier: it.identifier]; return; }
      if ([e clickCount] == 2) { [_owner tr_doubleClicked: [it.identifier copy]]; return; }
      [_owner tr_selectItem: it byClick: YES];
      /* A sole tab drags too where it can go somewhere (into another
         group of an area); a strip-hidden one never does. */
      BOOL canDrag = [[_owner tr_items] count] > 1 || [_owner tr_dropTarget] != nil;
      if ([_owner allowsReordering] && canDrag && !it.stripHidden) [self tr_trackDrag: it from: e];
      return;
    }
}

- (TRTabItem *)tr_itemAt:(NSPoint)p
{
  for (TRTabItem *it in [_owner tr_items]) if (it.shown && NSPointInRect(p, it.frame)) return it;
  return nil;
}

/* A middle click closes the tab under it, as its close button does. */
- (void)otherMouseDown:(NSEvent *)e
{
  if ([e buttonNumber] != 2) { [super otherMouseDown: e]; return; }
  TRTabItem *it = [self tr_itemAt: [self convertPoint: [e locationInWindow] fromView: nil]];
  if (it) [_owner closeTabWithIdentifier: it.identifier];
}

- (NSMenu *)menuForEvent:(NSEvent *)e
{
  TRTabItem *it = [self tr_itemAt: [self convertPoint: [e locationInWindow] fromView: nil]];
  return it ? [_owner tr_menuForIdentifier: [it.identifier copy]] : nil;
}

- (void)rightMouseDown:(NSEvent *)e
{
  NSMenu *m = [self menuForEvent: e];
  if (m) [NSMenu popUpContextMenu: m withEvent: e forView: self];
  else [super rightMouseDown: e];
}

/* Tooltips: one rect per shown tab with one, asked by point. */
- (void)tr_resetToolTips
{
#ifdef GNUSTEP
  /* The window asks each tracking rect of a view in turn, from a list
     that doesn't retain them; a tooltip is one of them. Entering the
     strip lays it out, so they'd be freed under it: after this event. */
  if (_hovering)
    {
      if (_tipsWait) return;
      _tipsWait = YES;
      __weak TRTabStripView *ws = self;
      dispatch_async(dispatch_get_main_queue(), ^{ TRTabStripView *me = ws; if (me) { me->_tipsWait = NO; [me tr_resetToolTips]; } });
      return;
    }
#endif
  [self removeAllToolTips];
  for (TRTabItem *it in [_owner tr_items])
    if (it.shown && [it.toolTip length]) [self addToolTipRect: it.frame owner: self userData: NULL];
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)tag point:(NSPoint)point userData:(void *)data
{
  (void)view; (void)tag; (void)data;
  return [self tr_itemAt: point].toolTip ?: @"";
}

/* Dragging a tab along the strip: past a neighbour's middle, it takes
   that place (the middle rule doesn't flip back and forth between tabs
   of different widths). Escape puts it back where it began. The
   delegate hears once, at the end, if it moved. */
- (void)tr_trackDrag:(TRTabItem *)it from:(NSEvent *)down
{
  NSPoint start = [self convertPoint: [down locationInWindow] fromView: nil];
  NSUInteger origin = [[_owner tr_items] indexOfObjectIdenticalTo: it];
  BOOL dragging = NO, cancelled = NO, detached = NO, willSent = NO;
  NSString *ident = [it.identifier copy];
  id target = [_owner tr_dropTarget];
  NSPoint last = [down locationInWindow];
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: TR_DRAG_EVENTS untilDate: [NSDate distantFuture]
                                         inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (e == nil) break;
      if ([e type] == NSEventTypeKeyDown)
        {
          NSString *s = [e charactersIgnoringModifiers];
          if ([s length] && [s characterAtIndex: 0] == 0x1b) { cancelled = YES; break; }
          continue;
        }
      last = [e locationInWindow];
      if ([e type] == NSEventTypeLeftMouseUp) break;
      NSPoint p = [self convertPoint: [e locationInWindow] fromView: nil];
      if (!dragging && fabs(p.x - start.x) < 4 && fabs(p.y - start.y) < 4) continue;
      dragging = YES;
      /* Well off the strip (above, below, or past either end: another
         group's strip can sit at the same height), with somewhere else to
         go: the tab goes back to its place here and the area shows where
         it would land. p is in this strip's coordinates. */
      NSRect sb = [self bounds];
      BOOL off = target != nil && (p.y < NSMinY(sb) - 12 || p.y > NSMaxY(sb) + 12
                                   || p.x < NSMinX(sb) - 12 || p.x > NSMaxX(sb) + 12);
      if (off != detached)
        {
          detached = off;
          NSUInteger here = [[_owner tr_items] indexOfObjectIdenticalTo: it];
          if (detached && here != origin) [_owner tr_moveItem: it toIndex: origin notify: NO];
          if (!detached) [target tr_tabView: _owner dragTab: nil overWindowPoint: NSZeroPoint];   /* back on the strip: no hint */
        }
      if (detached) { [target tr_tabView: _owner dragTab: it.identifier overWindowPoint: last]; continue; }
      NSArray<TRTabItem *> *items = [_owner tr_items];
      NSMutableArray<TRTabItem *> *others = [items mutableCopy];
      [others removeObjectIdenticalTo: it];
      BOOL rtl = [_owner tr_isRightToLeft];
      NSUInteger at = NSNotFound, lastShown = NSNotFound;
      for (NSUInteger k = 0; k < [others count]; k++)
        {
          TRTabItem *o = others[k];
          if (!o.shown) continue;
          lastShown = k;
          CGFloat mid = NSMidX(o.frame);
          if (at == NSNotFound && (rtl ? p.x > mid : p.x < mid)) at = k;
        }
      if (at == NSNotFound) at = lastShown == NSNotFound ? [others count] : lastShown + 1;
      if (at != [items indexOfObjectIdenticalTo: it])
        {
          if (!willSent) { willSent = YES; [_owner tr_notifyWillMoveIdentifier: ident]; }
          [_owner tr_moveItem: it toIndex: at notify: NO];
        }
    }
  if (detached) [target tr_tabView: _owner dragTab: nil overWindowPoint: NSZeroPoint];   /* clears its hint */
  NSUInteger now = [[_owner tr_items] indexOfObjectIdenticalTo: it];
  if (cancelled || detached)
    {
      if (now != origin) [_owner tr_moveItem: it toIndex: origin notify: NO];
      if (willSent) [_owner tr_notifyMoveEndedUnmoved: ident];   /* back as it was: closes the will, no move */
      if (detached && !cancelled) [target tr_tabView: _owner dropTab: ident atWindowPoint: last];   /* Escape drops nothing */
      return;
    }
  /* The tab is already where the drag left it (moved without notice on
     the way): tell the delegate once, against where it started. */
  if (dragging && willSent && now != NSNotFound)
    {
      TRTabView *owner = _owner;           /* identifier and index taken before the callback */
      if (now == origin) [owner tr_notifyMoveEndedUnmoved: ident];
      else [owner tr_notifyMovedIdentifier: ident toIndex: now];
    }
}

- (void)keyDown:(NSEvent *)e
{
  NSString *s = [e charactersIgnoringModifiers];
  unichar c = [s length] ? [s characterAtIndex: 0] : 0;
  BOOL rtl = [_owner tr_isRightToLeft];
  BOOL shift = ([e modifierFlags] & NSEventModifierFlagShift) != 0;
  if (shift && [_owner allowsReordering])
    switch (c)
      {
        case NSLeftArrowFunctionKey: [_owner tr_moveSelectedBy: rtl ? 1 : -1]; return;
        case NSRightArrowFunctionKey: [_owner tr_moveSelectedBy: rtl ? -1 : 1]; return;
        case NSHomeFunctionKey: [_owner tr_moveSelectedToEnd: NO]; return;
        case NSEndFunctionKey: [_owner tr_moveSelectedToEnd: YES]; return;
        default: break;
      }
  switch (c)
    {
      case NSLeftArrowFunctionKey: [_owner tr_selectOffset: rtl ? 1 : -1]; return;
      case NSRightArrowFunctionKey: [_owner tr_selectOffset: rtl ? -1 : 1]; return;
      case NSHomeFunctionKey: [_owner tr_selectEnd: NO]; return;
      case NSEndFunctionKey: [_owner tr_selectEnd: YES]; return;
      case NSDeleteFunctionKey: case 0x7f: case 0x08:
        {
          TRTabItem *sel = [_owner tr_selectedItem];
          if (sel.closable) [_owner closeTabWithIdentifier: sel.identifier];
          return;
        }
      default: break;
    }
  [super keyDown: e];
}

- (void)tr_drawGlyphX:(NSRect)r colour:(NSColor *)c
{
  NSRect g = NSInsetRect(r, NSWidth(r) / 2 - 4, NSHeight(r) / 2 - 4);
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p moveToPoint: NSMakePoint(NSMinX(g), NSMinY(g))]; [p lineToPoint: NSMakePoint(NSMaxX(g), NSMaxY(g))];
  [p moveToPoint: NSMakePoint(NSMaxX(g), NSMinY(g))]; [p lineToPoint: NSMakePoint(NSMinX(g), NSMaxY(g))];
  [p setLineWidth: 1.5]; [p setLineCapStyle: NSRoundLineCapStyle];
  [c set]; [p stroke];
}

- (void)tr_drawGlyphPlus:(NSRect)r colour:(NSColor *)c
{
  NSPoint m = NSMakePoint(NSMidX(r), NSMidY(r));
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p moveToPoint: NSMakePoint(m.x - 5, m.y)]; [p lineToPoint: NSMakePoint(m.x + 5, m.y)];
  [p moveToPoint: NSMakePoint(m.x, m.y - 5)]; [p lineToPoint: NSMakePoint(m.x, m.y + 5)];
  [p setLineWidth: 1.5]; [p setLineCapStyle: NSRoundLineCapStyle];
  [c set]; [p stroke];
}

- (void)tr_drawOverflowTitle:(NSString *)s in:(NSRect)r colour:(NSColor *)c
{
  NSDictionary *a = @{ NSFontAttributeName: TRTabFont(), NSForegroundColorAttributeName: c };
  NSSize z = [s sizeWithAttributes: a];
  [s drawAtPoint: NSMakePoint(floor(NSMidX(r) - z.width / 2), floor(NSMidY(r) - z.height / 2)) withAttributes: a];
}

- (void)tr_drawGlyphMore:(NSRect)r colour:(NSColor *)c
{
  [c set];
  for (int i = -1; i <= 1; i++)
    [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(NSMidX(r) + i * 5 - 1.5, NSMidY(r) - 1.5, 3, 3)] fill];
}

- (void)tr_fillRounded:(NSRect)r colour:(NSColor *)c
{
  [self tr_fillRounded: r colour: c radius: TRTabLength(@"--tr-tab-radius", 6)];
}

- (void)tr_fillRounded:(NSRect)r colour:(NSColor *)c radius:(CGFloat)radius
{
  [c set];
  if (radius <= 0) { NSRectFill(r); return; }
  [[NSBezierPath bezierPathWithRoundedRect: r xRadius: radius yRadius: radius] fill];
}

- (void)tr_drawBadge:(NSString *)s in:(NSRect)r fill:(NSColor *)fill text:(NSColor *)fg
{
  [fill set];
  [[NSBezierPath bezierPathWithRoundedRect: r xRadius: NSHeight(r) / 2 yRadius: NSHeight(r) / 2] fill];
  NSFont *f = TRTabSmallFont();
  NSDictionary *a = @{ NSFontAttributeName: f, NSForegroundColorAttributeName: fg };
  NSSize sz = [s sizeWithAttributes: a];
  [s drawAtPoint: NSMakePoint(NSMidX(r) - sz.width / 2, NSMidY(r) - sz.height / 2) withAttributes: a];
}

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect b = [self bounds];
  NSColor *text = TRTabToken(@"--tr-text", [NSColor controlTextColor]);
  NSColor *muted = TRTabToken(@"--tr-muted", [NSColor disabledControlTextColor]);
  NSColor *accent = TRTabToken(@"--tr-accent", [NSColor selectedControlColor]);
  NSColor *border = TRTabToken(@"--tr-border", [NSColor gridColor]);
  NSColor *hover = TRTabToken2(@"--tr-tab-hover-fill", @"--tr-hover-fill", [[NSColor controlTextColor] colorWithAlphaComponent: 0.07]);
  NSColor *pressed = TRTabToken2(@"--tr-tab-selected-fill", @"--tr-pressed-fill", [[NSColor controlTextColor] colorWithAlphaComponent: 0.16]);
  NSColor *idle = TRColorFromCSS(@"var(--tr-tab-fill)");
  NSColor *tabText = TRTabToken2(@"--tr-tab-text", @"--tr-muted", muted);
  NSColor *selText = TRTabToken2(@"--tr-tab-selected-text", @"--tr-text", text);
  NSString *indicatorRaw = TRTabRaw(@"--tr-tab-indicator");
  BOOL noIndicator = [indicatorRaw isEqualToString: @"none"];
  NSColor *indicator = noIndicator ? nil : TRTabToken2(@"--tr-tab-indicator", @"--tr-accent", accent);
  NSColor *attention = TRTabToken2(@"--tr-tab-attention", @"--tr-accent", accent);
  NSColor *closeHover = TRTabToken2(@"--tr-tab-close-hover-fill", @"--tr-hover-fill", hover);
  CGFloat radius = TRTabLength(@"--tr-tab-radius", 6);
  CGFloat gap = MAX(0, MIN(TRTabLength(@"--tr-tab-strip-gap", 4), 12));
  NSString *themeStyle = TRTabRaw(@"--tr-tab-theme-style");
  id theme = nil;
#ifdef GNUSTEP
  if ([themeStyle length] && ![themeStyle isEqualToString: @"none"]
      && [[GSTheme theme] respondsToSelector: @selector(drawTrellisTabStyle:frame:state:view:)])
    theme = [GSTheme theme];
#endif

  TRTabItem *sel = [_owner tr_selectedItem];
  /* The strip's hairline; a tab reaching the bottom edge (gap 0, or a
     theme drawing its whole frame) covers it, joining the content. */
  [border set];
  NSRectFill([self centerScanRect: NSMakeRect(0, NSMaxY(b) - 1, NSWidth(b), 1)]);
  TRTabItem *firstShown = nil, *lastShown = nil;
  for (TRTabItem *x in [_owner tr_items]) if (x.shown) { if (firstShown == nil) firstShown = x; lastShown = x; }
  NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
  [ps setLineBreakMode: NSLineBreakByTruncatingTail];
  NSFont *font = TRTabFont();
  BOOL rtl = [_owner tr_isRightToLeft];
  for (TRTabItem *it in [_owner tr_items])
    {
      if (!it.shown) continue;
      NSRect f = it.frame;
      BOOL selected = it == sel;
      TRTabAppearance *ap = it.appearance;
      NSColor *tint = [ap.tint length] ? TRColorFromCSS([NSString stringWithFormat: @"var(%@)", ap.tint]) : nil;
      NSRect body = NSInsetRect(f, 2, 4);
      if (it.alone) body = f;
      else if (selected && gap < 4) body.size.height += 4 - gap;   /* flipped: grows toward the content */
      BOOL themed = NO;
#ifdef GNUSTEP
      if (theme)
        {
          NSMutableDictionary *st = [NSMutableDictionary dictionaryWithObjectsAndKeys:
            @(selected), @"selected", @(it == _hover), @"hover", @(it.attention), @"attention",
            @(it == firstShown), @"first", @(it == lastShown), @"last", nil];
          if (tint) st[@"tint"] = tint;
          if (it.alone) st[@"alone"] = @YES;
          themed = [(id<TRThemeTab>)theme drawTrellisTabStyle: themeStyle frame: f state: st view: self];
        }
#endif
      if (themed) ;
      else if (selected)
        {
          [self tr_fillRounded: body colour: tint ?: pressed radius: it.alone ? 0 : radius];
          if (gap == 0 && radius > 0)   /* square where it joins the content */
            {
              [tint ?: pressed set];
              NSRectFillUsingOperation(NSMakeRect(NSMinX(body), NSMaxY(body) - radius, NSWidth(body), radius), TR_OP_OVER);
            }
        }
      else if (it == _hover) [self tr_fillRounded: body colour: hover radius: radius];
      else if (idle) [self tr_fillRounded: body colour: idle radius: radius];
      if (!themed && !selected && tint)
        {
          [tint set];
          NSRectFill([self centerScanRect: NSMakeRect(NSMinX(body) + 2, NSMinY(body), NSWidth(body) - 4, 2)]);
        }
      if (selected && indicator && !tint && !themed && !it.alone)
        {
          [indicator set];
          NSRectFill([self centerScanRect: NSMakeRect(NSMinX(f) + 8, NSMaxY(b) - 3, NSWidth(f) - 16, 3)]);
        }
      NSColor *onTint = [ap.tintText length] ? TRColorFromCSS([NSString stringWithFormat: @"var(%@)", ap.tintText]) : nil;
      if (onTint == nil && tint) onTint = TRTabStateText(ap.tint);
      NSColor *fg = selected ? ((tint && onTint) ? onTint : selText) : tabText;
      NSRect close = it.closeFrame;
      CGFloat start = NSMinX(f) + 12, end = NSMaxX(f) - 12;
      if (!NSIsEmptyRect(close))
        {
          if (rtl) start = NSMaxX(close) + 4; else end = NSMinX(close) - 4;
        }
      if (rtl) start += it.reserved; else end -= it.reserved;
      /* Leading: the attention dot, then the badge; trailing (before the
         close button): the icon, then the count. Mirrored right to left. */
      CGFloat mid = NSMidY(f);
      if (it.attention)
        {
          CGFloat x = rtl ? end - 6 : start;
          NSRect dot = NSMakeRect(x, mid - 3, 6, 6);
          /* On a surface it may match (a selected tab in its tint, or a
             theme's background): a 1.5 pt ring in the text colour. */
          if (themed || (selected && tint))
            {
              [fg set];
              [[NSBezierPath bezierPathWithOvalInRect: NSInsetRect(dot, -1.5, -1.5)] fill];
            }
          [attention set];
          [[NSBezierPath bezierPathWithOvalInRect: dot] fill];
          if (rtl) end -= 10; else start += 10;
        }
      if ([ap.leadingBadge length])
        {
          CGFloat bw = TRTabBadgeWidth(ap.leadingBadge);
          NSRect br = NSMakeRect(rtl ? end - bw : start, mid - 8, bw, 16);
          [self tr_drawBadge: ap.leadingBadge in: br fill: (selected || !tint) ? [fg colorWithAlphaComponent: 0.14] : tint
                        text: (selected || !tint) ? fg : (onTint ?: selText)];
          if (rtl) end -= bw + 6; else start += bw + 6;
        }
      if (ap.trailingCount > 0)
        {
          NSString *n = [NSString stringWithFormat: @"%ld", (long)ap.trailingCount];
          CGFloat bw = TRTabBadgeWidth(n);
          NSRect br = NSMakeRect(rtl ? start : end - bw, mid - 8, bw, 16);
          NSColor *cf = [ap.countTint length] ? TRColorFromCSS([NSString stringWithFormat: @"var(%@)", ap.countTint]) : nil;
          NSColor *ct = [ap.countText length] ? TRColorFromCSS([NSString stringWithFormat: @"var(%@)", ap.countText]) : nil;
          [self tr_drawBadge: n in: br fill: cf ?: [fg colorWithAlphaComponent: 0.14] text: ct ?: fg];
          if (rtl) start += bw + 6; else end -= bw + 6;
        }
      if ([ap.trailingIcon length])
        {
          NSRect ir = NSMakeRect(rtl ? start : end - 16, mid - 8, 16, 16);
          NSImage *icon = TRTabIcon(ap.trailingIcon, fg);
          if (icon)
            [icon drawInRect: ir fromRect: NSZeroRect operation: TR_OP_OVER fraction: 1.0
                 respectFlipped: YES hints: nil];
          if (rtl) start += 22; else end -= 22;
        }
      NSDictionary *attrs = @{ NSFontAttributeName: font, NSForegroundColorAttributeName: fg,
                               NSParagraphStyleAttributeName: ps };
      CGFloat lh = ceil([font ascender] - [font descender]);
      NSRect tr = NSMakeRect(start, NSMidY(f) - lh / 2, MAX(0, end - start), lh);
      [it.title drawInRect: tr withAttributes: attrs];
      if (!NSIsEmptyRect(close))
        {
          if (it == _hover && _hoverClose) [self tr_fillRounded: close colour: closeHover radius: radius];
          [self tr_drawGlyphX: close colour: fg];
        }
      if (selected && [[self window] firstResponder] == self)
        {
          NSRect ring = NSInsetRect(f, 3, 5);
#ifdef GNUSTEP
          [[GSTheme theme] drawFocusFrame: ring view: self];
#else
          [NSGraphicsContext saveGraphicsState];
          NSSetFocusRingStyle(NSFocusRingOnly);
          [[NSBezierPath bezierPathWithRoundedRect: ring xRadius: 5 yRadius: 5] fill];
          [NSGraphicsContext restoreGraphicsState];
#endif
        }
    }
  NSRect add = [self convertRect: [_owner tr_addFrame] fromView: _owner];
  if (!NSIsEmptyRect(add))
    {
      if (_hoverAdd) [self tr_fillRounded: NSInsetRect(add, 2, 4) colour: hover];
      [self tr_drawGlyphPlus: add colour: muted];
    }
  NSRect more = [self convertRect: [_owner tr_overflowFrame] fromView: _owner];
  if (!NSIsEmptyRect(more))
    {
      if (_hoverOverflow) [self tr_fillRounded: NSInsetRect(more, 2, 4) colour: hover];
      NSString *title = [_owner overflowTitle];
      if (title) [self tr_drawOverflowTitle: title in: more colour: muted];
      else [self tr_drawGlyphMore: more colour: muted];
    }
}

@end

/* ---- The tab view ---------------------------------------------------- */

@implementation TRTabView
{
  BOOL _inLayout;                      /* tr_layout is running (frame writes may come back to it) */
  NSSize _laidOutSize;                 /* the bounds size tr_layout last laid out */
  NSMutableArray<TRTabItem *> *_items;
  TRTabItem *_selected;
  TRTabStripView *_strip;
  NSView *_content;
  NSRect _addFrame, _overflowFrame;   /* strip coordinates */
  BOOL _overflowCounted;               /* the overflow button is wide enough for its words */
  TRTabGroupFrame *_corners;           /* an area's rounded group, else nil */
  __weak id _dropTarget;               /* a TRTabArea (TRTabArea.m) */
}

- (id)tr_dropTarget { return _dropTarget; }
- (void)tr_setDropTarget:(id)target { _dropTarget = target; }
/* What had the keyboard inside a tab: its view's current responder if
   it's selected and holds it, else what it remembered. */
- (NSResponder *)tr_lastResponderForTab:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  NSWindow *w = [self window];
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor] && [[(NSText *)fr delegate] isKindOfClass: [NSView class]])
    fr = [(NSText *)fr delegate];
  if (it == _selected && [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: it.view]) return fr;
  return it.lastResponder;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) == nil) return nil;
  _items = [NSMutableArray array];
  _allowsReordering = YES;
  _minimumTabWidth = 96;
  _maximumTabWidth = 200;
  _strip = [[TRTabStripView alloc] initWithFrame: NSZeroRect];
  _strip->_owner = self;
  _content = [[NSView alloc] initWithFrame: NSZeroRect];
  [self addSubview: _strip];
  [self addSubview: _content];
  if ([_strip respondsToSelector: @selector(setAccessibilityRole:)])
    [_strip performSelector: @selector(setAccessibilityRole:) withObject: @"AXTabGroup"];
  [self tr_layout];
  return self;
}

- (void)dealloc { if (_corners) [[NSNotificationCenter defaultCenter] removeObserver: self]; }

- (void)tr_setCornerRadius:(CGFloat)radius
{
  if (radius <= 0 && _corners == nil) return;
  NSNotificationCenter *c = [NSNotificationCenter defaultCenter];
  if (radius <= 0)
    {
      [c removeObserver: self name: NSViewBoundsDidChangeNotification object: nil];
      [_corners removeFromSuperview];
      _corners = nil;
      [self setNeedsDisplay: YES];
      return;
    }
  if (_corners == nil)
    {
      _corners = [[TRTabGroupFrame alloc] initWithFrame: [self bounds]];
      [_corners setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
      [c addObserver: self selector: @selector(tr_scrolled:) name: NSViewBoundsDidChangeNotification object: nil];
    }
  if ([[self subviews] lastObject] != _corners) [self addSubview: _corners positioned: NSWindowAbove relativeTo: nil];
  if (!NSEqualRects([_corners frame], [self bounds])) [_corners setFrame: [self bounds]];
  if (_corners.radius != radius) { _corners.radius = radius; [_corners setNeedsDisplay: YES]; }
}

/* A clip view moves its pixels when it scrolls, and a corner's with them:
   the columns the corners stand in are drawn anew. */
- (void)tr_scrolled:(NSNotification *)n
{
  NSView *clip = [n object];
  if (_corners == nil || ![clip isKindOfClass: [NSClipView class]] || ![clip isDescendantOf: _content]) return;
  NSRect b = [self bounds], v = [clip convertRect: [clip bounds] toView: self];
  CGFloat r = ceil(_corners.radius);
  NSRect side[2] = { NSMakeRect(0, 0, r, NSHeight(b)), NSMakeRect(NSWidth(b) - r, 0, r, NSHeight(b)) };
  for (int i = 0; i < 2; i++)
    {
      NSRect s = NSIntersectionRect(side[i], v);
      if (NSIsEmptyRect(s) || (NSMinY(s) >= r && NSMaxY(s) <= NSHeight(b) - r)) continue;   /* clear of the corners */
      [clip setNeedsDisplayInRect: [clip convertRect: s fromView: self]];
    }
}

#ifdef GNUSTEP
/* On GNUstep a view that draws alone draws over a sibling that lies on it:
   after what's under them, the corners once more. */
- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)r
{
  BOOL draws = _corners != nil && [self needsDisplay];
  [super displayIfNeededInRectIgnoringOpacity: r];
  if (draws) [_corners displayRectIgnoringOpacity: [_corners bounds]];
}
#endif

- (BOOL)isFlipped { return YES; }
- (NSView *)tabStrip { return _strip; }
- (NSView *)contentView { return _content; }
- (NSArray<TRTabItem *> *)tr_items { return _items; }
- (TRTabItem *)tr_selectedItem { return _selected; }
- (NSRect)tr_addFrame { return [self convertRect: _addFrame fromView: _strip]; }
- (NSRect)tr_overflowFrame { return [self convertRect: _overflowFrame fromView: _strip]; }

- (BOOL)stripCollapsed { return [_items count] == 1 && _items[0].stripHidden; }

- (CGFloat)stripHeight
{
  if ([self stripCollapsed]) return 0;
  return ceil(TRTabLength(@"--tr-tab-height", MAX(30.0, [NSFont systemFontSize] * 2 + 6)));
}

- (void)setNeedsAttention:(BOOL)flag forTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil || it.attention == flag) return;
  if (flag && it == _selected) return;   /* the tab in front needs none */
  it.attention = flag;
  [self tr_relayoutStrip];
}

- (BOOL)needsAttentionForTabWithIdentifier:(NSString *)identifier { return [self tr_item: identifier].attention; }

- (void)setAppearance:(TRTabAppearance *)appearance forTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil) return;
  it.appearance = appearance;
  [self tr_relayoutStrip];
}

- (TRTabAppearance *)appearanceForTabWithIdentifier:(NSString *)identifier { return [[self tr_item: identifier].appearance copy]; }

- (void)setStripHidden:(BOOL)flag forTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil || it.stripHidden == flag) return;
  it.stripHidden = flag;
  _laidOutSize = NSZeroSize;
  [self tr_layout];
}

- (BOOL)stripHiddenForTabWithIdentifier:(NSString *)identifier { return [self tr_item: identifier].stripHidden; }

- (void)setAccessoryView:(NSView *)v
{
  if (v == _accessoryView) return;
  [_accessoryView removeFromSuperview];
  _accessoryView = v;
  if (v) [_strip addSubview: v];
  _laidOutSize = NSZeroSize;
  [self tr_layout];
}

/* Something that changes a tab's width or look, not the bounds. */
- (void)tr_relayoutStrip
{
  _laidOutSize = NSZeroSize;
  [self tr_layout];
  [_strip setNeedsDisplay: YES];
}

- (NSSize)trellisSizeForWidth:(CGFloat)width { return NSMakeSize(width, [self stripHeight]); }

- (TRTabItem *)tr_item:(NSString *)identifier
{
  for (TRTabItem *it in _items) if ([it.identifier isEqualToString: identifier]) return it;
  return nil;
}

- (NSArray<NSString *> *)tabIdentifiers { return [_items valueForKey: @"identifier"]; }
- (NSString *)selectedIdentifier { return _selected.identifier; }
- (NSString *)titleForTabWithIdentifier:(NSString *)identifier { return [self tr_item: identifier].title; }
- (NSView *)viewForTabWithIdentifier:(NSString *)identifier { return [self tr_item: identifier].view; }

- (NSArray<NSString *> *)shownTabIdentifiers
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRTabItem *it in _items) if (it.shown) [out addObject: it.identifier];
  return out;
}

- (NSArray<NSString *> *)overflowTabIdentifiers
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRTabItem *it in _items) if (!it.shown) [out addObject: it.identifier];
  return out;
}

- (NSRect)rectForTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  return it.shown ? [self convertRect: it.frame fromView: _strip] : NSZeroRect;
}

- (NSRect)closeButtonRectForTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  return it.shown && !NSIsEmptyRect(it.closeFrame) ? [self convertRect: it.closeFrame fromView: _strip] : NSZeroRect;
}

- (NSRect)addButtonRect { return NSIsEmptyRect(_addFrame) ? NSZeroRect : [self tr_addFrame]; }
- (NSRect)overflowButtonRect { return NSIsEmptyRect(_overflowFrame) ? NSZeroRect : [self tr_overflowFrame]; }

/* The number in the app's language; `whole` with the word for tabs, for
   someone who doesn't see where it stands. */
static NSString *TRTabString(NSString *key)
{
  return [[NSBundle bundleForClass: [TRTabView class]] localizedStringForKey: key value: key table: @"Trellis"];
}
static NSString *TRTabMoreText(NSUInteger n, BOOL whole)
{
  return [NSString stringWithFormat: TRTabString(whole ? (n == 1 ? @"%lu more tab" : @"%lu more tabs") : @"%lu more"), (unsigned long)n];
}

- (NSString *)overflowTitle
{
  return _overflowCounted && !NSIsEmptyRect(_overflowFrame) ? TRTabMoreText([[self overflowTabIdentifiers] count], NO) : nil;
}

- (void)setShowsOverflowCount:(BOOL)flag
{
  if (_showsOverflowCount == flag) return;
  _showsOverflowCount = flag;
  [self tr_relayoutStrip];
}

- (void)setLoneTabFillsStrip:(BOOL)flag
{
  if (_loneTabFillsStrip == flag) return;
  _loneTabFillsStrip = flag;
  [self tr_relayoutStrip];
}

- (void)setShowsAddButton:(BOOL)shows { _showsAddButton = shows; [self tr_layout]; }
- (void)setMinimumTabWidth:(CGFloat)w { _minimumTabWidth = MAX(24, w); [self tr_layout]; }
- (void)setMaximumTabWidth:(CGFloat)w { _maximumTabWidth = MAX(_minimumTabWidth, w); [self tr_layout]; }

/* ---- Adding and removing ---- */

- (void)addTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view closable:(BOOL)closable
{
  [self insertTabWithIdentifier: identifier title: title view: view closable: closable atIndex: [_items count]];
}

- (void)insertTabWithIdentifier:(NSString *)identifier title:(NSString *)title view:(NSView *)view
                       closable:(BOOL)closable atIndex:(NSUInteger)index
{
  if (identifier == nil || view == nil || [self tr_item: identifier] != nil) return;
  TRTabItem *it = [TRTabItem new];
  it.identifier = identifier;
  it.title = title ?: @"";
  it.view = view;
  it.closable = closable;
  [_items insertObject: it atIndex: MIN(index, [_items count])];
  /* Framed to the content only once it has a size: framing an app's view
     (a scrolled chat) to an empty rect reflows it to nothing and clamps
     its scroll; a group not laid out yet leaves the view's frame alone. */
  [self tr_frameTabView: view];
  [view setAutoresizingMask: NSViewWidthSizable | NSViewHeightSizable];
  [view setHidden: YES];
  [_content addSubview: view];
  if (_selected == nil) [self tr_show: it];
  [self tr_layout];
}

/* The keyboard is inside this view (a field editor counts as its field). */
static BOOL TRFocusInside(NSWindow *w, NSView *v)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor] && [[(NSText *)fr delegate] isKindOfClass: [NSView class]])
    fr = [(NSText *)fr delegate];
  return v != nil && [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: v];
}

- (void)removeTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil) return;
  NSWindow *w = [self window];
  BOOL focusInView = TRFocusInside(w, it.view);
  BOOL focusInStrip = [w firstResponder] == _strip;
  NSUInteger i = [_items indexOfObjectIdenticalTo: it];
  TRTabItem *next = nil;
  if (it == _selected && [_items count] > 1)
    next = i + 1 < [_items count] ? _items[i + 1] : _items[i - 1];
  /* The keyboard leaves the view before it goes, so nothing holds an
     editor in a view outside the window. */
  if (focusInView) [w makeFirstResponder: nil];
  [_items removeObjectAtIndex: i];
  [it.view removeFromSuperview];
  [it.view setHidden: NO];
  if (it == _selected)
    {
      _selected = nil;
      next.attention = NO;   /* it comes to the front, as with a click on it */
      if (next) [self tr_show: next];
    }
  [self tr_layout];
  if (focusInView || (focusInStrip && [_items count] == 0))
    {
      BOOL given = NO;
      if (next) given = [self tr_giveKeyboardTo: next];
      if (!given && [_items count] > 0) given = [w makeFirstResponder: _strip];
      if (!given) [w makeFirstResponder: nil];
    }
  if (next && [_delegate respondsToSelector: @selector(tabView:didSelectTabWithIdentifier:)])
    [_delegate tabView: self didSelectTabWithIdentifier: next.identifier];
}

- (BOOL)closeTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil || !it.closable || it.stripHidden) return NO;
  if ([_delegate respondsToSelector: @selector(tabView:shouldCloseTabWithIdentifier:)]
      && ![_delegate tabView: self shouldCloseTabWithIdentifier: identifier])
    return NO;
  NSView *v = it.view;
  NSString *ident = [it.identifier copy];
  [self removeTabWithIdentifier: identifier];
  if ([_delegate respondsToSelector: @selector(tabView:didCloseTabWithIdentifier:view:)])
    [_delegate tabView: self didCloseTabWithIdentifier: ident view: v];
  return YES;
}

/* ---- Moving and saved layout ---- */

/* Nothing but the order changes: the selection, the keyboard and the
   views stay. */
- (void)tr_moveItem:(TRTabItem *)it toIndex:(NSUInteger)index notify:(BOOL)notify
{
  NSUInteger from = [_items indexOfObjectIdenticalTo: it];
  if (from == NSNotFound || [_items count] == 0) return;
  NSUInteger to = MIN(index, [_items count] - 1);
  if (to != from)
    {
      if (notify) [self tr_notifyWillMoveIdentifier: [it.identifier copy]];
      [_items removeObjectAtIndex: from];
      [_items insertObject: it atIndex: to];
      [self tr_layout];
    }
  if (notify && to != from) [self tr_notifyMovedIdentifier: [it.identifier copy] toIndex: to];
}

/* The one place the delegate hears of a move; callers pass values taken
   before it's called, so a delegate that changes the tabs can't leave
   them reading a moved or removed item. */
- (void)tr_notifyMovedIdentifier:(NSString *)identifier toIndex:(NSUInteger)index
{
  id<TRTabViewDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(tabView:didMoveTabWithIdentifier:toIndex:)])
    [d tabView: self didMoveTabWithIdentifier: identifier toIndex: index];
}

- (void)tr_notifyWillMoveIdentifier:(NSString *)identifier
{
  id<TRTabViewDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(tabView:willMoveTabWithIdentifier:)]) [d tabView: self willMoveTabWithIdentifier: identifier];
}

- (void)tr_notifyMoveEndedUnmoved:(NSString *)identifier
{
  id<TRTabViewDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(tabView:didCancelMoveTabWithIdentifier:)]) [d tabView: self didCancelMoveTabWithIdentifier: identifier];
}

- (void)tr_doubleClicked:(NSString *)identifier
{
  id<TRTabViewDelegate> d = _delegate;
  if ([d respondsToSelector: @selector(tabView:didDoubleClickTabWithIdentifier:)]) [d tabView: self didDoubleClickTabWithIdentifier: identifier];
}

- (NSMenu *)tr_menuForIdentifier:(NSString *)identifier
{
  id<TRTabViewDelegate> d = _delegate;
  return [d respondsToSelector: @selector(tabView:menuForTabWithIdentifier:)] ? [d tabView: self menuForTabWithIdentifier: identifier] : nil;
}

- (void)setToolTip:(NSString *)toolTip forTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil) return;
  it.toolTip = toolTip;
  [_strip tr_resetToolTips];
}

- (NSString *)toolTipForTabWithIdentifier:(NSString *)identifier { return [self tr_item: identifier].toolTip; }

- (void)moveTabWithIdentifier:(NSString *)identifier toIndex:(NSUInteger)index
{
  TRTabItem *it = [self tr_item: identifier];
  if (it) [self tr_moveItem: it toIndex: index notify: YES];
}

- (void)tr_moveSelectedBy:(NSInteger)delta
{
  if (_selected == nil) return;
  NSInteger i = (NSInteger)[_items indexOfObjectIdenticalTo: _selected] + delta;
  if (i < 0 || i >= (NSInteger)[_items count]) return;   /* no wrapping */
  [self tr_moveItem: _selected toIndex: (NSUInteger)i notify: YES];
}

- (void)tr_moveSelectedToEnd:(BOOL)last
{
  if (_selected) [self tr_moveItem: _selected toIndex: last ? [_items count] - 1 : 0 notify: YES];
}

- (NSDictionary<NSString *, id> *)layoutState
{
  NSMutableDictionary *d = [@{ @"version": @1, @"order": [self tabIdentifiers] } mutableCopy];
  if (_selected) d[@"selected"] = _selected.identifier;
  return d;
}

- (BOOL)restoreLayoutState:(NSDictionary<NSString *, id> *)state
{
  if (![state isKindOfClass: [NSDictionary class]] || ![state[@"version"] isEqual: @1]) return NO;
  NSArray *order = state[@"order"];
  if (![order isKindOfClass: [NSArray class]]) return NO;
  NSMutableSet *seen = [NSMutableSet set];
  for (id x in order)
    {
      if (![x isKindOfClass: [NSString class]] || [seen containsObject: x]) return NO;
      [seen addObject: x];
    }
  id sel = state[@"selected"];
  if (sel != nil && ![sel isKindOfClass: [NSString class]]) return NO;
  NSMutableArray<TRTabItem *> *now = [NSMutableArray array];
  for (NSString *ident in order) { TRTabItem *it = [self tr_item: ident]; if (it) [now addObject: it]; }
  for (TRTabItem *it in _items) if ([now indexOfObjectIdenticalTo: it] == NSNotFound) [now addObject: it];
  [_items setArray: now];
  [self tr_layout];
  TRTabItem *want = sel ? [self tr_item: sel] : nil;
  if (want && want != _selected) [self tr_selectItem: want byClick: NO];
  return YES;
}

- (void)setTitle:(NSString *)title forTabWithIdentifier:(NSString *)identifier
{
  TRTabItem *it = [self tr_item: identifier];
  if (it == nil) return;
  it.title = title ?: @"";
  [self tr_layout];
}

/* ---- Selection ---- */

/* Hides the old view and shows the new one; no keyboard change. */
- (void)tr_show:(TRTabItem *)it
{
  if (it == _selected) return;
  NSWindow *w = [self window];
  if (_selected != nil)
    {
      id fr = [w firstResponder];
      if (TRFocusInside(w, _selected.view)) _selected.lastResponder = fr;
      [_selected.view setHidden: YES];
    }
  _selected = it;
  [self tr_frameTabView: it.view];
  [it.view setHidden: NO];
  [_strip setNeedsDisplay: YES];
}

/* The keyboard to what had it inside the tab, else its first key view. */
- (BOOL)tr_giveKeyboardTo:(TRTabItem *)it
{
  NSWindow *w = [self window];
  if (w == nil || it.view == nil) return NO;
  NSResponder *r = it.lastResponder;
  if ([r isKindOfClass: [NSView class]] && [(NSView *)r isDescendantOf: it.view] && [w makeFirstResponder: r]) return YES;
  NSMutableArray *queue = [NSMutableArray arrayWithObject: it.view];
  while ([queue count])
    {
      NSView *v = queue[0];
      [queue removeObjectAtIndex: 0];
      if ([v acceptsFirstResponder] && ![v isHiddenOrHasHiddenAncestor]) return [w makeFirstResponder: v];
      [queue addObjectsFromArray: [v subviews]];
    }
  return NO;
}

- (void)tr_selectItem:(TRTabItem *)it byClick:(BOOL)click
{
  if (it == nil) return;
  if (it.attention) { it.attention = NO; _laidOutSize = NSZeroSize; }
  NSWindow *w = [self window];
  BOOL focusWasInside = TRFocusInside(w, _selected.view);
  BOOL changed = it != _selected;
  [self tr_show: it];
  [self tr_layout];
  if (click) [self tr_giveKeyboardTo: it];
  else if (focusWasInside && changed && ![self tr_giveKeyboardTo: it]) [w makeFirstResponder: _strip];
  if (changed && [_delegate respondsToSelector: @selector(tabView:didSelectTabWithIdentifier:)])
    [_delegate tabView: self didSelectTabWithIdentifier: it.identifier];
}

- (void)selectTabWithIdentifier:(NSString *)identifier
{
  [self tr_selectItem: [self tr_item: identifier] byClick: NO];
}

- (void)tr_selectOffset:(NSInteger)delta
{
  NSUInteger n = [_items count];
  if (n == 0) return;
  NSUInteger i = _selected ? [_items indexOfObjectIdenticalTo: _selected] : 0;
  NSUInteger j = (NSUInteger)(((NSInteger)i + delta % (NSInteger)n + (NSInteger)n) % (NSInteger)n);
  [self tr_selectItem: _items[j] byClick: NO];
}

- (void)tr_selectEnd:(BOOL)last
{
  if ([_items count]) [self tr_selectItem: last ? [_items lastObject] : _items[0] byClick: NO];
}

/* The shortcut modifier with PageUp/PageDown, from anywhere inside. */
- (BOOL)performKeyEquivalent:(NSEvent *)e
{
  NSEventModifierFlags m = [e modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagShift
                                                | NSEventModifierFlagOption | NSEventModifierFlagControl);
  NSString *s = [e charactersIgnoringModifiers];
  unichar c = [s length] ? [s characterAtIndex: 0] : 0;
  NSWindow *w = [self window];
  if (m == NSEventModifierFlagCommand && (c == NSPageUpFunctionKey || c == NSPageDownFunctionKey)
      && [_items count] > 1 && (TRFocusInside(w, self) || [w firstResponder] == _strip))
    {
      [self tr_selectOffset: c == NSPageUpFunctionKey ? -1 : 1];
      return YES;
    }
  if (m == (NSEventModifierFlagCommand | NSEventModifierFlagShift) && (c == NSPageUpFunctionKey || c == NSPageDownFunctionKey)
      && _allowsReordering && [_items count] > 1 && (TRFocusInside(w, self) || [w firstResponder] == _strip))
    {
      [self tr_moveSelectedBy: c == NSPageUpFunctionKey ? -1 : 1];
      return YES;
    }
  return [super performKeyEquivalent: e];
}

- (void)tr_addPressed
{
  if ([_delegate respondsToSelector: @selector(tabViewAddTab:)]) [_delegate tabViewAddTab: self];
}

- (NSMenu *)overflowMenu
{
  if (NSIsEmptyRect(_overflowFrame)) return nil;
  NSMenu *menu = [[NSMenu alloc] initWithTitle: _showsOverflowCount ? TRTabMoreText([[self overflowTabIdentifiers] count], YES) : @""];
  [menu setAutoenablesItems: NO];
  for (TRTabItem *it in _items)
    {
      NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: it.title action: @selector(tr_overflowChose:) keyEquivalent: @""];
      [mi setTarget: self];
      [mi setRepresentedObject: it.identifier];
      [mi setState: it == _selected ? NSControlStateValueOn : NSControlStateValueOff];
      [mi setEnabled: YES];
      [menu addItem: mi];
    }
  return menu;
}

- (void)tr_overflowChose:(NSMenuItem *)mi
{
  TRTabItem *it = [self tr_item: [mi representedObject]];
  if (it) [self tr_selectItem: it byClick: YES];
}

- (void)tr_overflowPressedWithEvent:(NSEvent *)e
{
  NSMenu *menu = [self overflowMenu];
  if (menu) [NSMenu popUpContextMenu: menu withEvent: e forView: _strip];
}

/* ---- Layout ---- */

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  [self tr_layoutIfSizeChanged];
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize: (Cocoa's does):
   a size change is laid out here; once, on either runtime. */
- (void)setFrame:(NSRect)frame
{
  [super setFrame: frame];
  [self tr_layoutIfSizeChanged];
}

- (void)tr_layoutIfSizeChanged
{
  if (_inLayout || NSEqualSizes([self bounds].size, _laidOutSize)) return;
  [self tr_layout];
}

/* A tab's view takes the content's bounds, unless they're empty. */
- (void)tr_frameTabView:(NSView *)v
{
  NSRect cb = [_content bounds];
  if (NSWidth(cb) < 1 || NSHeight(cb) < 1) return;
  if (!NSEqualRects([v frame], cb)) [v setFrame: cb];
}

- (void)layout
{
  [super layout];
  [self tr_layout];
}

- (CGFloat)tr_naturalWidth:(TRTabItem *)it
{
  CGFloat w = ceil([it.title sizeWithAttributes: @{ NSFontAttributeName: TRTabFont() }].width) + 24
              + (it.closable && !it.stripHidden ? 20 : 0) + TRTabExtrasWidth(it);
  return MIN(_maximumTabWidth, MAX(_minimumTabWidth, w));
}

- (void)tr_layout
{
  if (_inLayout) return;
  NSRect b = [self bounds];
  /* Not sized yet (a group just made, before its area lays it out):
     nothing is framed to an empty rect. */
  if (NSWidth(b) < 1 || NSHeight(b) < 1)
    {
      /* Forget the last size, so the next real size lays out even if it
         is the same one (a tab added meanwhile has no place yet). */
      _laidOutSize = NSZeroSize;
      return;
    }
  _inLayout = YES;
  _laidOutSize = b.size;
  CGFloat H = [self stripHeight];
  [_strip setHidden: H <= 0];
  [_strip setFrame: NSMakeRect(0, 0, NSWidth(b), MIN(H, NSHeight(b) > 0 ? MAX(H, 0) : H))];
  [_content setFrame: NSMakeRect(0, H, NSWidth(b), MAX(0, NSHeight(b) - H))];
  if (_selected) [self tr_frameTabView: _selected.view];

  CGFloat W = NSWidth(b), pad = 4, button = H - 4;
  CGFloat addW = _showsAddButton ? button : 0;
  /* The accessory keeps the size the app gave it (GNUstep has no
     -fittingSize); a zero width takes a square button's. */
  NSSize acc = _accessoryView && H > 0 ? [_accessoryView frame].size : NSZeroSize;
  if (_accessoryView && acc.width < 1) acc = NSMakeSize(button, button);
  CGFloat accW = _accessoryView && H > 0 ? ceil(acc.width) + pad : 0;
  CGFloat avail = MAX(0, W - 2 * pad - addW - accW);
  NSUInteger n = [_items count];
  CGFloat widths[n ? n : 1];
  CGFloat sum = 0;
  for (NSUInteger i = 0; i < n; i++) { widths[i] = [self tr_naturalWidth: _items[i]]; sum += widths[i]; }
  BOOL overflow = n > 0 && n * _minimumTabWidth > avail;
  if (!overflow && sum > avail)
    {
      /* Shrink toward the minimum, evenly. */
      for (int round = 0; round < 8 && sum > avail + 0.5; round++)
        {
          NSUInteger shrinkable = 0;
          for (NSUInteger i = 0; i < n; i++) if (widths[i] > _minimumTabWidth) shrinkable++;
          if (shrinkable == 0) break;
          CGFloat each = (sum - avail) / shrinkable;
          sum = 0;
          for (NSUInteger i = 0; i < n; i++)
            {
              if (widths[i] > _minimumTabWidth) widths[i] = MAX(_minimumTabWidth, widths[i] - each);
              sum += widths[i];
            }
        }
      for (NSUInteger i = 0; i < n; i++) widths[i] = floor(widths[i]);
    }
  for (TRTabItem *it in _items) { it.shown = !overflow; it.alone = NO; it.reserved = 0; }
  CGFloat more = button;
  _overflowCounted = NO;
  if (overflow)
    {
      if (_showsOverflowCount)
        {
          /* As wide as the most it may have to say, so that the words don't
             decide how many tabs fit, and the number doesn't move them. */
          NSUInteger most = 0;
          for (NSUInteger m = n - 1; m > 0; m /= 10) most = most * 10 + 8;
          CGFloat w = ceil([TRTabMoreText(most, NO) sizeWithAttributes: @{ NSFontAttributeName: TRTabFont() }].width) + 16;
          if (w > button && n > 1 && avail - w >= _minimumTabWidth) { more = w; _overflowCounted = YES; }
        }
      CGFloat avail2 = MAX(0, avail - more);
      NSUInteger k = MAX((NSUInteger)1, (NSUInteger)floor(avail2 / _minimumTabWidth));
      if (k > n) k = n;
      for (NSUInteger i = 0; i < k; i++) _items[i].shown = YES;
      if (_selected && !_selected.shown)
        {
          _items[k - 1].shown = NO;
          _selected.shown = YES;
        }
      CGFloat each = floor(MIN(_maximumTabWidth, MAX(MIN(_minimumTabWidth, avail2), avail2 / k)));
      for (NSUInteger i = 0; i < n; i++) widths[i] = each;
    }
  CGFloat x = pad;
  TRTabStripView *s = _strip;
  for (NSUInteger i = 0; i < n; i++)
    {
      TRTabItem *it = _items[i];
      if (!it.shown) { it.frame = NSZeroRect; it.closeFrame = NSZeroRect; continue; }
      it.frame = NSMakeRect(x, 0, widths[i], H);
      BOOL showClose = it.closable && !it.stripHidden && (it == _selected || it == s->_hover || widths[i] >= 80);
      it.closeFrame = showClose ? NSMakeRect(NSMaxX(it.frame) - 8 - 18, floor((H - 18) / 2), 18, 18) : NSZeroRect;
      x += widths[i];
    }
  CGFloat endPad = pad;
  if (_loneTabFillsStrip && n == 1 && !_items[0].stripHidden)
    {
      /* The whole strip: its close button last, before it the end view and
         the add button. */
      TRTabItem *it = _items[0];
      it.alone = YES;
      it.shown = YES;
      overflow = NO;
      it.frame = NSMakeRect(0, 0, W, H);
      it.closeFrame = it.closable ? NSMakeRect(W - 8 - 18, floor((H - 18) / 2), 18, 18) : NSZeroRect;
      it.reserved = accW + addW;
      if (it.closable) endPad = 8 + 18 + pad;
      x = MAX(0, W - endPad - accW - addW);
    }
  _overflowFrame = overflow ? NSMakeRect(x, 2, more, button) : NSZeroRect;
  if (overflow) x += more;
  _addFrame = _showsAddButton ? NSMakeRect(x, 2, button, button) : NSZeroRect;
  if (_accessoryView)
    {
      CGFloat ah = MIN(H, ceil(acc.height > 0 ? acc.height : button));
      NSRect af = NSMakeRect(W - endPad - ceil(acc.width), floor((H - ah) / 2), ceil(acc.width), ah);
      if ([self tr_isRightToLeft]) af.origin.x = endPad;
      [_accessoryView setHidden: H <= 0];
      [_accessoryView setFrame: af];
    }
  if ([self tr_isRightToLeft])
    {
      for (TRTabItem *it in _items)
        {
          if (!it.shown) continue;
          NSRect f = it.frame, c = it.closeFrame;
          f.origin.x = W - NSMaxX(f);
          if (!NSIsEmptyRect(c)) c.origin.x = NSMinX(f) + 8;
          it.frame = f; it.closeFrame = c;
        }
      if (!NSIsEmptyRect(_overflowFrame)) _overflowFrame.origin.x = W - NSMaxX(_overflowFrame);
      if (!NSIsEmptyRect(_addFrame)) _addFrame.origin.x = W - NSMaxX(_addFrame);
    }
  [_strip tr_resetToolTips];
  [_strip setNeedsDisplay: YES];
  if (_corners && !NSEqualRects([_corners frame], b)) [_corners setFrame: b];
  _inLayout = NO;
}

@end

/* ---- What the strip has in it (TRTabView+Internal.h) ------------------- */

@implementation TRTabPart
{
  __weak TRTabView *_owner;
}

- (instancetype)initWithKind:(TRTabPartKind)kind item:(TRTabItem *)it label:(NSString *)label frame:(NSRect)frame owner:(TRTabView *)owner
{
  if ((self = [super init]) == nil) return nil;
  _kind = kind;
  _identifier = [it.identifier copy];
  _label = [label copy];
  _frame = frame;
  _owner = owner;
  if (kind != TRTabPartTab) return self;
  _selected = it == [owner tr_selectedItem];
  NSMutableArray *says = [NSMutableArray array];
  if (it.appearance.trailingCount != 0) [says addObject: [NSString stringWithFormat: @"%ld", (long)it.appearance.trailingCount]];
  if (it.attention) [says addObject: TRTabString(@"needs attention")];
  if ([says count]) _value = [says componentsJoinedByString: @", "];
  return self;
}

- (BOOL)press
{
  TRTabView *owner = _owner;
  TRTabPart *now = nil;   /* it may be held since before the strip changed */
  for (TRTabPart *p in [owner tr_parts])
    if (p.kind == _kind && (p.identifier == _identifier || [p.identifier isEqualToString: _identifier])) now = p;
  if (now == nil) return NO;
  switch (_kind)
    {
    case TRTabPartTab:
      for (TRTabItem *it in [[owner tr_items] copy]) if ([it.identifier isEqualToString: _identifier]) [owner tr_selectItem: it byClick: YES];
      return YES;
    case TRTabPartClose:
      return [owner closeTabWithIdentifier: _identifier];
    case TRTabPartAdd:
      [owner tr_addPressed];
      return YES;
    case TRTabPartOverflow:
      {
        NSPoint at = [owner convertPoint: NSMakePoint(NSMidX(now.frame), NSMidY(now.frame)) toView: nil];
#ifdef GNUSTEP
        NSEventType down = NSLeftMouseDown;
#else
        NSEventType down = NSEventTypeLeftMouseDown;
#endif
        [owner tr_overflowPressedWithEvent:
          [NSEvent mouseEventWithType: down location: at modifierFlags: 0 timestamp: [[NSProcessInfo processInfo] systemUptime]
                         windowNumber: [[owner window] windowNumber] context: nil eventNumber: 0 clickCount: 1 pressure: 1]];
        return YES;
      }
    }
  return NO;
}

@end

@implementation TRTabView (TRTabParts)

- (NSArray<TRTabPart *> *)tr_parts
{
  NSMutableArray<TRTabPart *> *out = [NSMutableArray array];
  if ([self stripCollapsed] || NSIsEmptyRect([[self tabStrip] frame])) return out;
  NSRect strip = [[self tabStrip] frame];
  void (^add)(TRTabPartKind, TRTabItem *, NSString *, NSRect) = ^(TRTabPartKind kind, TRTabItem *it, NSString *label, NSRect f) {
    [out addObject: [[TRTabPart alloc] initWithKind: kind item: it label: label frame: f owner: self]];
  };
  for (TRTabItem *it in [self tr_items])
    {
      if (!it.shown) continue;
      NSRect f = [self rectForTabWithIdentifier: it.identifier], c = [self closeButtonRectForTabWithIdentifier: it.identifier];
      NSString *badge = it.appearance.leadingBadge;
      add(TRTabPartTab, it, [badge length] ? [NSString stringWithFormat: @"%@ %@", badge, it.title] : it.title, f);
      if (!it.closable || it.stripHidden) continue;
      if (NSIsEmptyRect(c)) c = NSMakeRect([self tr_isRightToLeft] ? NSMinX(f) + 8 : NSMaxX(f) - 8 - 18, NSMinY(strip) + floor((NSHeight(strip) - 18) / 2), 18, 18);
      add(TRTabPartClose, it, [NSString stringWithFormat: TRTabString(@"Close %@"), it.title], c);
    }
  if (!NSIsEmptyRect([self overflowButtonRect])) add(TRTabPartOverflow, nil, TRTabMoreText([[self overflowTabIdentifiers] count], YES), [self overflowButtonRect]);
  if (!NSIsEmptyRect([self addButtonRect])) add(TRTabPartAdd, nil, TRTabString(@"New tab"), [self addButtonRect]);
  return out;
}

@end
