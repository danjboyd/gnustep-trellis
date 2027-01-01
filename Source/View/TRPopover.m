/* TRPopover.m - an anchored floating box in a child window.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWindowUnits.h"
#import "TRPopover.h"
#import "TRPopover+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRBoxView+Internal.h"
#import "TRElementRegistry.h"
#import "TRFocus.h"
#import "TREditableLabel.h"
#import <objc/runtime.h>

static char kTROriginalTextColorKey;

/* Never key: typing stays in the anchor field. Clicks pick rows. With
   keyboard="yes" it's key, and its clicks and keys are its controls'. */
@interface TRPopoverPanel : NSPanel <TRContentSizedWindow>
{
@public
  __weak TRPopover *popover;
}
@end

@implementation TRPopoverPanel
- (BOOL)canBecomeKeyWindow { return popover.takesKeyboard; }
- (BOOL)canBecomeMainWindow { return NO; }

/* What's inside grew or shrank (an error under a field). */
- (void)trellisFitContentBox:(TRBoxView *)box
{
  (void)box;
  if (popover.takesKeyboard) [popover tr_fit];
}

- (void)cancelOperation:(id)sender { (void)sender; [popover close]; }

- (void)keyDown:(NSEvent *)event
{
  if (popover.takesKeyboard && [[event charactersIgnoringModifiers] isEqualToString: @"\033"]) [popover close];
  else [super keyDown: event];
}

/* A text view keeps Escape (GNUstep's key bindings make it complete:), so
   it's taken first: but not from an input method, or from a label being
   edited, which Escape puts back. */
- (BOOL)tr_isEscapeFromText:(NSEvent *)event
{
  NSTextView *tv = (NSTextView *)[self firstResponder];
  if (![tv isKindOfClass: [NSTextView class]] || [tv hasMarkedText]) return NO;
  if ([tv isFieldEditor] && [(id)[tv delegate] isKindOfClass: [TREditableLabel class]]) return NO;
  return [[event charactersIgnoringModifiers] isEqualToString: @"\033"];
}

- (void)sendEvent:(NSEvent *)event
{
  if (popover.takesKeyboard)
    {
      if ([event type] == NSEventTypeKeyDown && [self tr_isEscapeFromText: event]) [popover close];
      else [super sendEvent: event];
      return;
    }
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
  BOOL _placing;
  BOOL _remoteImages;
  BOOL _otherSide;        /* no room where placement says: kept while it's shown */
  NSDate *_pressedAway;   /* closed by a press on its anchor, then */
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
  NSWindow *parent = [_panel isKeyWindow] ? [_panel parentWindow] : nil;
  [[_panel parentWindow] removeChildWindow: _panel];
  [_panel orderOut: nil];
  [parent makeKeyWindow];
}

/* Taken out of its window (another document): the keyboard goes back. */
- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (_takesKeyboard && w != [self window] && [self isShown]) [self close];
  [super viewWillMoveToWindow: w];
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

/* An insertion point's rectangle may have no width. */
- (BOOL)tr_hasRect { return !NSEqualRects(_anchorRect, NSZeroRect); }

- (void)setAnchorRect:(NSRect)r
{
  if (NSEqualRects(r, _anchorRect)) return;
  _anchorRect = r;
  /* Not closed here if it's out of sight: a text view tells its delegate
     of a new line before it scrolls to it. */
  if ([self isShown]) [self tr_place];
}

- (CGFloat)tr_width
{
  TRValue w = [_contentBox.node.style width];
  if (w.unit == TRUnitPoint && w.value > 0) return w.value;
  NSView *a = [self tr_anchor];
  return a && ![self tr_hasRect] ? MAX(120, NSWidth([a bounds])) : 240;
}

- (void)tr_place
{
  if (_placing) return;
  _placing = YES;
  if ([self tr_setFrames])
    {
      [_contentBox layoutTrellis];
      [_panel display];
    }
  _placing = NO;
}

/* The same from inside its content's layout, which goes on in the new size. */
- (void)tr_fit
{
  if (_placing || ![self isShown] || fabs(ceil([_contentBox heightForWidth: [self tr_width]]) - NSHeight([_contentBox frame])) < 0.5) return;
  _placing = YES;
  [self tr_setFrames];
  _placing = NO;
}

- (BOOL)tr_setFrames
{
  NSView *a = [self tr_anchor];
  NSWindow *pw = [a window];
  if (a == nil || pw == nil || _panel == nil) return NO;
  CGFloat w = [self tr_width];
  CGFloat h = ceil([_contentBox heightForWidth: w]);
  BOOL part = [self tr_hasRect];
  NSRect ar = [pw convertRectToScreen: [a convertRect: part ? _anchorRect : [a bounds] toView: nil]];
  /* Frame units: device pixels at a GNUstep scale factor. */
  CGFloat k = TRWindowFrameScale(pw);
  NSRect f;
  f.size = NSMakeSize(w * k, h * k);
  f.origin.x = NSMinX(ar) + _offset.x * k;
  CGFloat above = NSMaxY(ar) + _offset.y * k, below = NSMinY(ar) - (_offset.y + h) * k;
  BOOL up = _placement == TRPopoverPlacementAbove;
  NSRect s = part ? [[pw screen] visibleFrame] : NSZeroRect;
  if (!NSIsEmptyRect(s))
    {
      BOOL fitsAbove = above + h * k <= NSMaxY(s), fitsBelow = below >= NSMinY(s);
      if (_otherSide != up ? !fitsAbove && fitsBelow : !fitsBelow && fitsAbove) _otherSide = !_otherSide;
      if (_otherSide) up = !up;
      f.origin.x = MAX(NSMinX(s), MIN(NSMinX(f), NSMaxX(s) - NSWidth(f)));
    }
  f.origin.y = up ? above : below;
  [_panel setFrame: f display: NO];
  [_contentBox setFrame: NSMakeRect(0, 0, w, h)];
  return YES;
}

- (void)show
{
  NSView *a = [self tr_anchor];
  NSWindow *pw = [a window];
  if (a == nil || pw == nil) return;
  if (_takesKeyboard)
    {
      if ([self isShown]) { [_panel makeKeyWindow]; return; }
      /* The rest of the click that closed it: its button would open it
         again. */
      NSEventType t = [[NSApp currentEvent] type];
      BOOL same = _pressedAway && [_pressedAway timeIntervalSinceNow] > -1 && (t == NSEventTypeLeftMouseUp || t == NSEventTypeLeftMouseDown);
      _pressedAway = nil;
      if (same) return;
    }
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
  if (![self isShown]) _otherSide = NO;
  [self tr_place];
  if (![_panel parentWindow]) [pw addChildWindow: _panel ordered: NSWindowAbove];
  if (_takesKeyboard)
    {
      /* Said before it's key, or AppKit picks one of its own. */
      NSView *first = [self tr_firstControl];
      [_panel setInitialFirstResponder: first];
      [_panel makeKeyAndOrderFront: nil];
      if (first && [_panel firstResponder] == _panel) [_panel makeFirstResponder: first];   /* else bind-focus='s */
    }
  else [_panel orderFront: nil];
  if (!_observing)
    {
      NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
      if (_takesKeyboard)
        {
          [nc addObserver: self selector: @selector(tr_otherBecameKey:) name: NSWindowDidBecomeKeyNotification object: nil];
          [nc addObserver: self selector: @selector(tr_windowResigned:) name: NSApplicationDidResignActiveNotification object: NSApp];
        }
      else
        {
          [nc addObserver: self selector: @selector(tr_anchorEnded:) name: NSControlTextDidEndEditingNotification object: a];
          [nc addObserver: self selector: @selector(tr_anchorEnded:) name: NSTextDidEndEditingNotification object: a];   /* a text view */
          [nc addObserver: self selector: @selector(tr_windowResigned:) name: NSWindowDidResignKeyNotification object: pw];
        }
      [nc addObserver: self selector: @selector(tr_windowResigned:) name: NSWindowWillCloseNotification object: pw];
      /* Follow the anchor when it moves or grows (a token field wrapping). */
      [a setPostsFrameChangedNotifications: YES];
      [nc addObserver: self selector: @selector(tr_anchorMoved:) name: NSViewFrameDidChangeNotification object: a];
      [nc addObserver: self selector: @selector(tr_anchorMoved:) name: NSWindowDidMoveNotification object: pw];
      /* ...and when something it's in scrolls. */
      for (NSView *v = a; v != nil; v = [v superview])
        if ([v isKindOfClass: [NSClipView class]])
          {
            [v setPostsBoundsChangedNotifications: YES];
            [nc addObserver: self selector: @selector(tr_scrolled:) name: NSViewBoundsDidChangeNotification object: v];
          }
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
      NSWindow *parent = _takesKeyboard ? [_panel parentWindow] : nil;
      /* Not from a window the person has gone to, unless it's one that
         hangs from this one and goes with it. */
      BOOL back = parent != nil && [self tr_isOurs: [NSApp keyWindow]];
      if (_takesKeyboard) [_panel makeFirstResponder: nil];   /* what was being typed is taken */
      [[_panel parentWindow] removeChildWindow: _panel];
      [_panel orderOut: nil];
      /* Its first responder is still what it was. */
      if (back) [parent makeKeyWindow];
    }
}

/* ---- keyboard="yes" ---- */

- (NSView *)tr_firstControl
{
  /* Something to type in, as a window starts; else its first control. */
  NSArray<NSView *> *all = TRKeyViewsIn(_contentBox);
  NSView *first = [all firstObject];
  for (NSView *v in all)
    if (([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable])
        || ([v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isEditable])) { first = v; break; }
  return first;
}

- (BOOL)tr_isOurs:(NSWindow *)w
{
  for (; w != nil; w = [w parentWindow]) if (w == _panel) return YES;
  return NO;
}

- (void)tr_otherBecameKey:(NSNotification *)n
{
  NSWindow *w = [n object];
  if ([self tr_isOurs: w]) return;
  NSEvent *e = [NSApp currentEvent];
  NSView *a = [self tr_anchor];
  if (w == [a window])
    {
      NSPoint p = [e type] == NSEventTypeLeftMouseDown && [e window] == w ? [e locationInWindow] : [w mouseLocationOutsideOfEventStream];
      if (NSPointInRect([a convertPoint: p fromView: nil], [a bounds])) _pressedAway = [NSDate date];
    }
  [self close];
}

- (void)tr_anchorEnded:(NSNotification *)n { (void)n; [self close]; }
- (void)tr_anchorMoved:(NSNotification *)n { (void)n; if ([self isShown]) [self tr_place]; }
- (void)tr_scrolled:(NSNotification *)n
{
  (void)n;
  if (![self isShown]) return;
  if ([self tr_hasRect])
    {
      NSRect r = _anchorRect, seen = [[self tr_anchor] visibleRect];
      if (NSMaxX(r) < NSMinX(seen) || NSMinX(r) > NSMaxX(seen) || NSMaxY(r) <= NSMinY(seen) || NSMinY(r) >= NSMaxY(seen)) { [self close]; return; }
    }
  [self tr_place];
}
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
  if (_takesKeyboard) return;   /* its children are controls, with their own backgrounds */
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

- (void)tr_setLoadsRemoteImages:(BOOL)yes { _remoteImages = yes; }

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
      o.loadsRemoteImages = _remoteImages;
      TRBoxView *row = d ? [TRLoader loadDocument: d owner: _rowOwner options: o error: NULL] : nil;
#ifdef GNUSTEP
      [row tr_setReturnDocument: NO];
#endif
      if (row) [_contentBox addSubview: row style: @""];
    }
  if (_selectedIndex >= (NSInteger)[_items count]) _selectedIndex = [_items count] ? 0 : -1;
  if ([self isShown]) [self tr_place];
  [self tr_restyleRows];
}
@end
