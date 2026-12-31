/* TRPopover.m - an anchored floating box in a child window.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWindowUnits.h"
#import "TRPopover.h"
#import "TRPopover+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRElementRegistry.h"
#import <objc/runtime.h>

static char kTROriginalTextColorKey;

/* Never key: typing stays in the anchor field. Clicks pick rows. */
@interface TRPopoverPanel : NSPanel
{
@public
  __weak TRPopover *popover;
}
@end

@implementation TRPopoverPanel
- (BOOL)canBecomeKeyWindow { return NO; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSEventTypeLeftMouseDown)
    {
      TRPopover *p = popover;
      NSArray *rows = [p rows];
      for (NSUInteger i = 0; i < [rows count]; i++)
        {
          NSView *r = rows[i];
          NSPoint pt = [r convertPoint: [event locationInWindow] fromView: nil];
          if (NSPointInRect(pt, [r bounds]))
            {
              p.selectedIndex = (NSInteger)i;
              [p tr_sendAction];
              return;
            }
        }
    }
  [super sendEvent: event];
}
@end

@implementation TRPopover
{
  TRBoxView *_contentBox;
  TRPopoverPanel *_panel;
  NSInteger _selectedIndex;
  NSArray *_items;
  NSString *_componentName;
  TRElementRegistry *_registry;
  __weak id _rowOwner;
  BOOL _observing;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: NSZeroRect]) != nil)
    {
      (void)frame;
      _contentBox = [[TRBoxView alloc] initWithStyle: @"flex-direction: column"];
      _offset = NSMakePoint(0, 4);
      _selectedIndex = -1;
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  [_panel orderOut: nil];
}

- (TRBoxView *)contentBox { return _contentBox; }
- (NSArray *)items { return _items; }
- (BOOL)isShown { return _panel != nil && [_panel isVisible]; }
- (NSRect)screenFrame { return [self isShown] ? [_panel frame] : NSZeroRect; }

- (NSArray *)rows
{
  NSMutableArray *r = [NSMutableArray array];
  for (NSView *v in [_contentBox subviews])
    if (![_contentBox isSubviewHidden: v]) [r addObject: v];
  return r;
}

- (id)selectedItem
{
  return (_selectedIndex >= 0 && _selectedIndex < (NSInteger)[_items count]) ? _items[_selectedIndex] : nil;
}

/* ---- Anchor and placement ---- */

- (NSView *)tr_anchor
{
  if (_anchorView) return _anchorView;
  if ([_anchorIdentifier length] == 0) return nil;
  /* Looked up in the outermost Trellis box above us (the document). */
  NSView *top = self;
  for (NSView *p = [self superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]]) top = p;
  return [TRLoader viewWithIdentifier: _anchorIdentifier inView: top];
}

- (CGFloat)tr_width
{
  TRValue w = [_contentBox.node.style width];
  if (w.unit == TRUnitPoint && w.value > 0) return w.value;
  NSView *a = [self tr_anchor];
  return a ? MAX(120, NSWidth([a bounds])) : 240;
}

- (void)tr_place
{
  NSView *a = [self tr_anchor];
  NSWindow *pw = [a window];
  if (a == nil || pw == nil || _panel == nil) return;
  CGFloat w = [self tr_width];
  CGFloat h = ceil([_contentBox heightForWidth: w]);
  NSRect ar = [pw convertRectToScreen: [a convertRect: [a bounds] toView: nil]];
  /* Frame units: device pixels at a GNUstep scale factor. */
  CGFloat k = TRWindowFrameScale(pw);
  NSRect f;
  f.size = NSMakeSize(w * k, h * k);
  f.origin.x = NSMinX(ar) + _offset.x * k;
  f.origin.y = _placement == TRPopoverPlacementAbove ? NSMaxY(ar) + _offset.y * k : NSMinY(ar) - (_offset.y + h) * k;
  [_panel setFrame: f display: NO];
  [_contentBox setFrame: NSMakeRect(0, 0, w, h)];
  [_contentBox layoutTrellis];
  [_panel display];
}

- (void)show
{
  NSView *a = [self tr_anchor];
  NSWindow *pw = [a window];
  if (a == nil || pw == nil) return;
  if (_panel == nil)
    {
      _panel = [[TRPopoverPanel alloc] initWithContentRect: NSMakeRect(0, 0, 10, 10)
                                                 styleMask: NSWindowStyleMaskBorderless
                                                   backing: NSBackingStoreBuffered defer: NO];
      _panel->popover = self;
      [_panel setReleasedWhenClosed: NO];
      [_panel setHasShadow: YES];
      [_panel setHidesOnDeactivate: YES];
      [_panel setContentView: _contentBox];
    }
  [self tr_place];
  if (![_panel parentWindow]) [pw addChildWindow: _panel ordered: NSWindowAbove];
  [_panel orderFront: nil];
  if (!_observing)
    {
      NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
      [nc addObserver: self selector: @selector(tr_anchorEnded:) name: NSControlTextDidEndEditingNotification object: a];
      [nc addObserver: self selector: @selector(tr_windowResigned:) name: NSWindowDidResignKeyNotification object: pw];
      [nc addObserver: self selector: @selector(tr_windowResigned:) name: NSWindowWillCloseNotification object: pw];
      /* Follow the anchor when it moves or grows (a token field wrapping). */
      [a setPostsFrameChangedNotifications: YES];
      [nc addObserver: self selector: @selector(tr_anchorMoved:) name: NSViewFrameDidChangeNotification object: a];
      [nc addObserver: self selector: @selector(tr_anchorMoved:) name: NSWindowDidMoveNotification object: pw];
      _observing = YES;
    }
  [self tr_restyleRows];
}

- (void)close
{
  if (_observing)
    {
      [[NSNotificationCenter defaultCenter] removeObserver: self];
      _observing = NO;
    }
  if (_panel)
    {
      [[_panel parentWindow] removeChildWindow: _panel];
      [_panel orderOut: nil];
    }
}

- (void)tr_anchorEnded:(NSNotification *)n { (void)n; [self close]; }
- (void)tr_anchorMoved:(NSNotification *)n { (void)n; if ([self isShown]) [self tr_place]; }
- (void)tr_windowResigned:(NSNotification *)n { (void)n; [self close]; }

/* ---- Selection ---- */

static NSString *TRDeclValue(NSString *decls, NSString *name)
{
  for (NSString *d in [decls componentsSeparatedByString: @";"])
    {
      NSRange c = [d rangeOfString: @":"];
      if (c.location == NSNotFound) continue;
      NSString *k = [[d substringToIndex: c.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([k isEqualToString: name])
        return [[d substringFromIndex: NSMaxRange(c)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
    }
  return nil;
}

static NSString *TRCSSColor(NSColor *c)
{
  /* CSS colours are read back as sRGB on Cocoa, so convert to sRGB there
     (Generic RGB would shift them by ~15/255). */
#ifdef GNUSTEP
  NSColor *r = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  NSColor *r = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  if (r == nil) return @"#3584e4";
  return [NSString stringWithFormat: @"rgba(%d, %d, %d, %.3f)", (int)lround([r redComponent] * 255),
          (int)lround([r greenComponent] * 255), (int)lround([r blueComponent] * 255), [r alphaComponent]];
}

static void TRTextFieldsIn(NSView *v, NSMutableArray *out)
{
  if ([v isKindOfClass: [NSTextField class]]) [out addObject: v];
  for (NSView *c in [v subviews]) TRTextFieldsIn(c, out);
}

- (void)tr_restyleRows
{
  NSArray *rows = [self rows];
  /* Without selected-style: the system's selection colours. */
  NSString *sel = _selectedStyle ?: [NSString stringWithFormat: @"background-color: %@; color: %@",
#ifdef GNUSTEP
                                       TRCSSColor([NSColor alternateSelectedControlColor]),
#else
                                       TRCSSColor([NSColor selectedContentBackgroundColor]),
#endif
                                       TRCSSColor([NSColor alternateSelectedControlTextColor])];
  NSString *selText = TRDeclValue(sel, @"color");
  NSColor *selColor = selText ? TRColorFromCSS(selText) : nil;
  NSString *selBg = TRDeclValue(sel, @"background-color") ?: TRDeclValue(sel, @"background");
  for (NSUInteger i = 0; i < [rows count]; i++)
    {
      NSView *r = rows[i];
      BOOL on = (NSInteger)i == _selectedIndex;
      [_contentBox setStyleDeclarations: on && selBg ? [NSString stringWithFormat: @"background-color: %@", selBg]
                                                     : @"background-color: transparent"
                             forSubview: r];
      NSMutableArray *fields = [NSMutableArray array];
      TRTextFieldsIn(r, fields);
      for (NSTextField *f in fields)
        {
          /* Its own colour, and the one put here last. */
          NSArray *kept = objc_getAssociatedObject(f, &kTROriginalTextColorKey);
          NSColor *orig = kept ? kept[0] : [f textColor];
          if (orig == nil) continue;
          NSColor *c = on && selColor ? selColor : orig;
          objc_setAssociatedObject(f, &kTROriginalTextColorKey, (@[ orig, c ]), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
          [f setTextColor: c];
        }
      [r setNeedsDisplay: YES];
    }
  [_contentBox layoutTrellis];
  if ([self isShown]) [_panel display];
}

/* The rows have their own styles again (TRLoader.m): a text colour that's
   not the one last put here is the new one to go back to, and an open
   pop-over keeps its selection and fits what's in it now. */
- (void)tr_hostedViewsRestyled
{
  NSMutableArray *fields = [NSMutableArray array];
  for (NSView *r in [self rows]) TRTextFieldsIn(r, fields);
  for (NSTextField *f in fields)
    {
      NSArray *kept = objc_getAssociatedObject(f, &kTROriginalTextColorKey);
      if (kept != nil && ![[f textColor] isEqual: kept[1]])
        objc_setAssociatedObject(f, &kTROriginalTextColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  if (![self isShown]) return;
  [self tr_restyleRows];
  [self tr_place];
}

- (NSInteger)selectedIndex { return _selectedIndex; }
- (void)setSelectedIndex:(NSInteger)i
{
  if (i < 0 || i >= (NSInteger)[[self rows] count]) i = -1;
  _selectedIndex = i;
  [self tr_restyleRows];
}

- (void)tr_sendAction
{
  if (_action == NULL || _selectedIndex < 0) return;
  [NSApp sendAction: _action to: _target from: self];
}

- (BOOL)trellisHandleCommand:(SEL)cmd
{
  if (![self isShown]) return NO;
  NSInteger n = (NSInteger)[[self rows] count];
  if (sel_isEqual(cmd, @selector(moveDown:)))
    {
      if (n) self.selectedIndex = _selectedIndex < 0 ? 0 : MIN(n - 1, _selectedIndex + 1);
      return YES;
    }
  if (sel_isEqual(cmd, @selector(moveUp:)))
    {
      if (n) self.selectedIndex = _selectedIndex <= 0 ? 0 : _selectedIndex - 1;
      return YES;
    }
  if (sel_isEqual(cmd, @selector(insertNewline:)) || sel_isEqual(cmd, @selector(insertTab:)))
    {
      if (_selectedIndex < 0) return NO;
      [self tr_sendAction];
      return YES;
    }
  if (sel_isEqual(cmd, @selector(cancelOperation:)))
    {
      [self close];
      return YES;
    }
  return NO;
}

- (BOOL)trellisHandleKeyEvent:(NSEvent *)event
{
  if ([event type] != NSEventTypeKeyDown || ![self isShown]) return NO;
  NSString *ch = [event charactersIgnoringModifiers];
  if ([ch length] != 1) return NO;
  unichar c = [ch characterAtIndex: 0];
  SEL cmd = NULL;
  switch (c)
    {
      case NSUpArrowFunctionKey: cmd = @selector(moveUp:); break;
      case NSDownArrowFunctionKey: cmd = @selector(moveDown:); break;
      case '\r': case 3: cmd = @selector(insertNewline:); break;
      case '\t': cmd = @selector(insertTab:); break;
      case 27: cmd = @selector(cancelOperation:); break;
      default: return NO;
    }
  return [self trellisHandleCommand: cmd];
}

/* ---- Rows from items ---- */

static NSString *TRPopAttrText(id v)
{
  if (v == nil || v == [NSNull null]) return nil;
  if ([v isKindOfClass: [NSArray class]]) return [v componentsJoinedByString: @", "];
  return [v description];
}

static NSString *TRPopAttrEscape(NSString *s)
{
  NSMutableString *m = [s mutableCopy];
  [m replaceOccurrencesOfString: @"&" withString: @"&amp;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"<" withString: @"&lt;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"\"" withString: @"&quot;" options: 0 range: NSMakeRange(0, [m length])];
  return m;
}

- (void)trellisSetRowComponent:(NSString *)name registry:(TRElementRegistry *)registry owner:(id)owner
{
  _componentName = [name copy];
  _registry = registry;
  _rowOwner = owner;
}

- (void)trellisSetItems:(NSArray *)items
{
  _items = [items copy];
  if (_componentName == nil) return;
  for (NSView *old in [[_contentBox subviews] copy]) [old removeFromSuperview];
  NSArray *props = [[_registry.schema.elements objectForKey: _componentName] allKeys];
  for (id item in _items)
    {
      NSMutableString *m = [NSMutableString stringWithFormat: @"<column><%@", _componentName];
      for (NSString *p in props)
        {
          id val = nil;
          @try { val = [item valueForKeyPath: p]; } @catch (NSException *x) { val = nil; }
          NSString *t = TRPopAttrText(val);
          if (t) [m appendFormat: @" %@=\"%@\"", p, TRPopAttrEscape(t)];
        }
      [m appendString: @"/></column>"];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: m name: @"popover-row" error: NULL];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = _registry;
      TRBoxView *row = d ? [TRLoader loadDocument: d owner: _rowOwner options: o error: NULL] : nil;
      if (row) [_contentBox addSubview: row style: @""];
    }
  if (_selectedIndex >= (NSInteger)[_items count]) _selectedIndex = [_items count] ? 0 : -1;
  if ([self isShown]) [self tr_place];
  [self tr_restyleRows];
}
@end
