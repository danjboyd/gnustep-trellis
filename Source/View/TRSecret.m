/* TRSecret.m - see TRSecret.h.

   The cell stays a secure one, and only what it draws changes: a plain
   cell's field editor is the window's shared one, whose undo would keep
   the password, and whose text can be copied.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRSecret.h"
#import "TRBoxView+Internal.h"
#import <objc/runtime.h>
#import <objc/message.h>

static NSString * const TRHideSecretsNote = @"TRHideSecrets";
static const CGFloat kButton = 24;

static NSString *TRText(NSString *key)
{
  NSBundle *b = [NSBundle bundleForClass: [TRBoxView class]] ?: [NSBundle mainBundle];
  return NSLocalizedStringFromTableInBundle(key, @"Trellis", b, @"The button in a password field") ?: key;
}

#ifdef GNUSTEP
NSDictionary *TRCellTypingAttributes(NSCell *cell);   /* TRBoxView.m */
#endif

@interface TRSecretFieldCell : NSSecureTextFieldCell
{
@public
  BOOL shown;
#ifdef GNUSTEP
  NSGlyphGenerator *bullets;   /* the secure editor's own, while it shows the text */
#else
  NSTextView *plain;           /* ours alone: no undo, and emptied after */
#endif
}
@end

@implementation TRSecretFieldCell

/* The text's room, less the button's. */
static NSRect TRLessButton(NSCell *cell, NSRect r, NSRect bounds)
{
  NSView *v = [cell controlView];
  if ([v tr_isRightToLeft])
    {
      CGFloat by = MAX(0, NSMinX(bounds) + kButton - NSMinX(r));
      r.origin.x += by;
      r.size.width = MAX(0, NSWidth(r) - by);
    }
  else r.size.width = MAX(0, MIN(NSMaxX(r), NSMaxX(bounds) - kButton) - NSMinX(r));
  return r;
}

- (NSSize)cellSize
{
  NSSize s = [super cellSize];
  s.width += kButton;
  return s;
}

- (void)resetCursorRect:(NSRect)frame inView:(NSView *)view
{
  [super resetCursorRect: TRLessButton(self, frame, frame) inView: view];
}

#ifdef GNUSTEP
- (NSRect)titleRectForBounds:(NSRect)b { return TRLessButton(self, [super titleRectForBounds: b], b); }

/* As gnustep-gui's: a bullet per character, in the typing attributes. */
- (NSAttributedString *)_replacementAttributedString
{
  NSString *s = [self stringValue];
  NSMutableString *t = [NSMutableString stringWithCapacity: [s length]];
  if (shown) [t setString: s];
  else for (NSUInteger i = 0; i < [s length]; i++) [t appendString: @"\u2022"];
  return [[NSAttributedString alloc] initWithString: t attributes: TRCellTypingAttributes(self)];
}

- (void)showIn:(NSTextView *)editor
{
  NSLayoutManager *lm = [editor layoutManager];
  if (shown && bullets == nil)
    {
      bullets = [lm glyphGenerator];
      [lm setGlyphGenerator: [NSGlyphGenerator sharedGlyphGenerator]];
    }
  else if (!shown && bullets != nil)
    {
      [lm setGlyphGenerator: bullets];
      bullets = nil;
    }
  else return;
  NSRange all = NSMakeRange(0, [[editor string] length]);
  [lm invalidateGlyphsForCharacterRange: all changeInLength: 0 actualCharacterRange: NULL];
  [lm invalidateLayoutForCharacterRange: all isSoft: NO actualCharacterRange: NULL];
  [editor setNeedsDisplay: YES];
}

- (NSText *)setUpFieldEditorAttributes:(NSText *)text
{
  NSText *t = [super setUpFieldEditorAttributes: text];
  if (![self drawsBackground]) [(NSTextView *)t setDrawsBackground: NO];
  bullets = nil;   /* a new editor each time */
  [self showIn: (NSTextView *)t];
  return t;
}
#else
- (NSRect)drawingRectForBounds:(NSRect)b { return TRLessButton(self, [super drawingRectForBounds: b], b); }

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
  if (!shown) { [super drawInteriorWithFrame: frame inView: view]; return; }
  struct objc_super up = { self, [NSTextFieldCell class] };
  ((void (*)(struct objc_super *, SEL, NSRect, NSView *))objc_msgSendSuper)(&up, _cmd, frame, view);
}

- (NSTextView *)fieldEditorForView:(NSView *)view
{
  if (!shown) return [super fieldEditorForView: view];
  if (plain == nil)
    {
      plain = [[NSTextView alloc] initWithFrame: NSZeroRect];
      [plain setFieldEditor: YES];
      [plain setAllowsUndo: NO];
    }
  return plain;
}
#endif
@end

/* An eye; crossed out while the text is shown. */
@interface TRRevealButton : NSButton
@end
@implementation TRRevealButton

/* A click leaves the keyboard in the field; Tab comes here. */
- (BOOL)acceptsFirstResponder
{
  NSEventType t = [[NSApp currentEvent] type];
  return [self isEnabled] && t != NSEventTypeLeftMouseDown;
}
- (BOOL)canBecomeKeyView { return [self isEnabled]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { (void)event; return NO; }
- (BOOL)becomeFirstResponder { [self setNeedsDisplay: YES]; return YES; }
- (BOOL)resignFirstResponder { [self setNeedsDisplay: YES]; return YES; }
- (void)resetCursorRects { [self addCursorRect: [self bounds] cursor: [NSCursor arrowCursor]]; }

- (void)drawRect:(NSRect)dirty
{
  (void)dirty;
  NSRect b = [self bounds];
  CGFloat x = NSMidX(b), y = NSMidY(b);
  NSColor *c = [self isEnabled] ? [NSColor controlTextColor] : [NSColor disabledControlTextColor];
  [[c colorWithAlphaComponent: [c alphaComponent] * ([[self cell] isHighlighted] ? 1.0 : 0.7)] set];
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p setLineWidth: 1.3];
  [p moveToPoint: NSMakePoint(x - 7, y)];
  [p curveToPoint: NSMakePoint(x + 7, y) controlPoint1: NSMakePoint(x - 3.5, y + 5.5) controlPoint2: NSMakePoint(x + 3.5, y + 5.5)];
  [p curveToPoint: NSMakePoint(x - 7, y) controlPoint1: NSMakePoint(x + 3.5, y - 5.5) controlPoint2: NSMakePoint(x - 3.5, y - 5.5)];
  [p closePath];
  [p stroke];
  [[NSBezierPath bezierPathWithOvalInRect: NSMakeRect(x - 2, y - 2, 4, 4)] fill];
  if ([(TRSecretField *)[self superview] isRevealed])
    {
      p = [NSBezierPath bezierPath];
      [p setLineWidth: 1.5];
      [p moveToPoint: NSMakePoint(x - 6, y - 6)];
      [p lineToPoint: NSMakePoint(x + 6, y + 6)];
      [p stroke];
    }
  if ([[self window] firstResponder] == self && [[self window] isKeyWindow])
    {
      [[NSColor keyboardFocusIndicatorColor] set];
      p = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(b, 2, 2) xRadius: 3 yRadius: 3];
      [p setLineWidth: 2];
      [p stroke];
    }
}
@end

@implementation TRSecretField
{
  TRRevealButton *_button;
  NSTimer *_watch;   /* only while shown: it holds the field, and stops itself once that's out of sight */
}

+ (Class)cellClass { return [TRSecretFieldCell class]; }

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) == nil) return nil;
  _button = [[TRRevealButton alloc] initWithFrame: NSMakeRect(0, 0, kButton, NSHeight(frame))];
  [_button setTitle: @""];
  [_button setBordered: NO];
  [_button setTarget: self];
  [_button setAction: @selector(toggle:)];
  [self addSubview: _button];
  [self label];
  [self place];
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

- (NSButton *)revealButton { return _button; }
- (NSArray *)trellisKeyViewSubtrees { return @[ self, _button ]; }

- (void)label
{
  NSString *s = TRText([self isRevealed] ? @"Hide what's typed" : @"Show what's typed");
  [_button tr_setAccessibilityLabel: s];
  [_button setToolTip: s];
}

- (void)place
{
  NSRect b = [self bounds];
  NSRect f = NSMakeRect([self tr_isRightToLeft] ? NSMinX(b) : NSMaxX(b) - kButton, NSMinY(b), kButton, NSHeight(b));
  if (!NSEqualRects(f, [_button frame])) [_button setFrame: f];
}

- (void)setFrame:(NSRect)frame { [super setFrame: frame]; [self place]; }   /* gnustep-gui: not by way of -setFrameSize: */
- (void)setFrameSize:(NSSize)size { [super setFrameSize: size]; [self place]; }
- (void)viewDidMoveToWindow { [super viewDidMoveToWindow]; [self place]; }
- (void)tr_setRightToLeft:(BOOL)on { [super tr_setRightToLeft: on]; [self place]; }
- (void)setEnabled:(BOOL)on
{
  [super setEnabled: on];
  [_button setEnabled: on];
  if (!on) [self setRevealed: NO];
}

- (void)toggle:(id)sender { (void)sender; [self setRevealed: ![self isRevealed]]; }

- (BOOL)isRevealed { return ((TRSecretFieldCell *)[self cell])->shown; }

- (void)setRevealed:(BOOL)on
{
  TRSecretFieldCell *cell = [self cell];
  if (on && ([self window] == nil || ![self isEnabled])) on = NO;
  if (cell->shown == on) return;
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
#ifdef GNUSTEP
  cell->shown = on;
  NSText *ed = [self currentEditor];
  if (ed) [cell showIn: (NSTextView *)ed];
#else
  /* AppKit's secure editor can't show its text: another editor, with the
     same text and selection. Aborted, so nothing is sent. */
  NSText *ed = [self currentEditor];
  NSString *typed = [[ed string] copy];
  NSRange sel = ed ? [ed selectedRange] : NSMakeRange(0, 0);
  if (ed) [self abortEditing];
  cell->shown = on;
  if (ed)
    {
      [cell setStringValue: typed];
      [[self window] makeFirstResponder: self];
      [[self currentEditor] setSelectedRange: sel];
    }
  if (!on) [cell->plain setString: @""];
#endif
  [_watch invalidate];
  _watch = nil;
  [nc removeObserver: self name: TRHideSecretsNote object: nil];
  if (on)
    {
      [nc addObserver: self selector: @selector(hideNow:) name: TRHideSecretsNote object: nil];
      /* gnustep-gui tells a view nothing when what it's in is hidden, or
         its window is ordered out. */
      _watch = [NSTimer timerWithTimeInterval: 0.2 target: self selector: @selector(look) userInfo: nil repeats: YES];
      for (NSString *mode in @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ])
        [[NSRunLoop currentRunLoop] addTimer: _watch forMode: mode];
    }
  [self label];
  [_button setNeedsDisplay: YES];
  [self setNeedsDisplay: YES];
}

- (void)hideNow:(NSNotification *)n { (void)n; [self setRevealed: NO]; }

- (void)look
{
  if ([self isHiddenOrHasHiddenAncestor] || ![[self window] isVisible] || [[self window] isMiniaturized]) [self setRevealed: NO];
}

- (void)viewWillMoveToWindow:(NSWindow *)w
{
  if (w != [self window]) [self setRevealed: NO];
  [super viewWillMoveToWindow: w];
}

- (void)setHidden:(BOOL)hidden
{
  if (hidden) [self setRevealed: NO];
  [super setHidden: hidden];
}

/* Another secret than the one that was asked to be shown. */
- (void)setStringValue:(NSString *)s
{
  if (![[self stringValue] isEqualToString: s ?: @""]) [self setRevealed: NO];
  [super setStringValue: s];
}
@end

void TRHideSecrets(void)
{
  [[NSNotificationCenter defaultCenter] postNotificationName: TRHideSecretsNote object: nil];
}
