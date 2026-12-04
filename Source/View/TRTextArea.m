/* TRTextArea.m - a growing, CSS-styled plain-text editor.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTextArea.h"
#import "TRBoxView.h"
#import "TRRoles.h"

@interface TRTextArea ()
- (void)tr_heightMayHaveChanged;
- (void)tr_matchFieldTextInset;
@end

@implementation TRTextArea
{
  CGFloat _lineHeight;   /* CSS line-height in points, 0 for normal */
  CGFloat _lastHeight;
  NSTextFieldCell *_bezelCell;
  BOOL _bareFieldInset;
  NSSize _baseInset;     /* the inset its own look gives (a field's, or 0x2) */
  NSSize _cssPadding;    /* CSS padding, on top; not part of its measured size */
}

static NSString *const TRMarkAttribute = @"TRMark";

/* The text's inset: its own look's plus the CSS padding. */
- (void)tr_setBaseInset:(NSSize)inset
{
  _baseInset = inset;
  [self setTextContainerInset: NSMakeSize(inset.width + _cssPadding.width, inset.height + _cssPadding.height)];
}

- (void)tr_setTextPadding:(NSSize)padding
{
  if (NSEqualSizes(padding, _cssPadding)) return;
  _cssPadding = padding;
  [self tr_setBaseInset: _baseInset];
  [self setNeedsDisplay: YES];
}

/* Bare (an entry-row's -tr-bordered: no): the text starts where a bare
   text field's does, not a line-fragment padding further in. */
- (void)setBareFieldInset:(BOOL)bare
{
  _bareFieldInset = bare;
  [self tr_matchFieldTextInset];
}
- (void)tr_matchFieldTextInset
{
  [[self textContainer] setLineFragmentPadding: _bareFieldInset ? 0 : 5];
  [self setNeedsDisplay: YES];
}

- (void)setDrawsFieldBezel:(BOOL)flag
{
  if (flag == _drawsFieldBezel) return;
  _drawsFieldBezel = flag;
  if (flag)
    {
      [self setDrawsBackground: NO];
      [self tr_setBaseInset: NSMakeSize(4, 5)];   /* about a field's text inset */
    }
  else
    [self tr_setBaseInset: NSMakeSize(0, 2)];
  _lastHeight = 0;
  [self tr_matchFieldTextInset];
  [self tr_heightMayHaveChanged];
  [self setNeedsDisplay: YES];
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _minimumLines = 3;
      [self setRichText: NO];
      [self setImportsGraphics: NO];
      [self setAllowsUndo: YES];
      [self setEditable: YES];
      [self setSelectable: YES];
      /* Trellis owns the frame: the height comes from -trellisSizeForWidth:. */
      [self setVerticallyResizable: NO];
      [self setHorizontallyResizable: NO];
      [[self textContainer] setWidthTracksTextView: YES];
      [[self textContainer] setHeightTracksTextView: NO];
      [[self textContainer] setContainerSize: NSMakeSize(NSWidth(frame), 1e7)];
      [self tr_setBaseInset: NSMakeSize(0, 2)];
      [self setFont: [NSFont userFontOfSize: 0] ?: [NSFont systemFontOfSize: 0]];
    }
  return self;
}

- (NSDictionary *)tr_textAttributes
{
  NSMutableDictionary *a = [NSMutableDictionary dictionary];
  a[NSFontAttributeName] = [self font] ?: [NSFont systemFontOfSize: 0];
  if ([self textColor]) a[NSForegroundColorAttributeName] = [self textColor];
  if (_lineHeight > 0)
    {
      NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
      [ps setMinimumLineHeight: _lineHeight];
      [ps setMaximumLineHeight: _lineHeight];
      a[NSParagraphStyleAttributeName] = ps;
    }
  return a;
}

/* The marked ranges, from the text's own attribute (so they follow edits). */
- (NSArray<NSValue *> *)tr_markedRanges
{
  NSMutableArray *out = [NSMutableArray array];
  NSTextStorage *ts = [self textStorage];
  NSUInteger i = 0, n = [ts length];
  while (i < n)
    {
      NSRange r;
      id m = [ts attribute: TRMarkAttribute atIndex: i longestEffectiveRange: &r inRange: NSMakeRange(i, n - i)];
      if (m) [out addObject: [NSValue valueWithRange: r]];
      i = NSMaxRange(r);
    }
  return out;
}

static NSColor *TRMarkColor(void)
{
  /* The active pack's token first (adwaita: the accent over the view),
     then the built-in (CSS Mark). */
  NSString *c = [TRRolePack themeTokensForActiveTheme][@"--tr-mark"] ?: [TRMarkupDocument builtinCustomProperties][@"--tr-mark"];
  return (c ? TRColorFromCSS(c) : nil) ?: [NSColor selectedTextBackgroundColor];
}

- (void)tr_applyMarks:(NSArray<NSValue *> *)ranges
{
  NSTextStorage *ts = [self textStorage];
  NSColor *c = TRMarkColor();
  for (NSValue *v in ranges)
    {
      NSRange r = NSIntersectionRange([v rangeValue], NSMakeRange(0, [ts length]));
      if (r.length == 0) continue;
      [ts addAttribute: TRMarkAttribute value: @YES range: r];
      [ts addAttribute: NSBackgroundColorAttributeName value: c range: r];
    }
  [self setNeedsDisplay: YES];
}

- (void)tr_markRange:(NSRange)range { [self tr_applyMarks: @[ [NSValue valueWithRange: range] ]]; }

- (void)tr_clearMarks
{
  NSTextStorage *ts = [self textStorage];
  for (NSValue *v in [self tr_markedRanges])
    {
      [ts removeAttribute: TRMarkAttribute range: [v rangeValue]];
      [ts removeAttribute: NSBackgroundColorAttributeName range: [v rangeValue]];
    }
  [self setNeedsDisplay: YES];
}

/* Restyles the whole text (plain text: one style) and future typing. */
- (void)tr_restyle
{
  NSDictionary *a = [self tr_textAttributes];
  NSTextStorage *ts = [self textStorage];
  NSArray *marks = [self tr_markedRanges];
  if ([ts length]) [ts setAttributes: a range: NSMakeRange(0, [ts length])];
  if ([marks count]) [self tr_applyMarks: marks];
  [self setTypingAttributes: a];
  if (a[NSParagraphStyleAttributeName]) [self setDefaultParagraphStyle: a[NSParagraphStyleAttributeName]];
  [self tr_heightMayHaveChanged];
}

- (CGFloat)tr_oneLineHeight
{
  NSFont *f = [self font] ?: [NSFont systemFontOfSize: 0];
  if (_lineHeight > 0) return _lineHeight;
  NSLayoutManager *lm = [NSLayoutManager new];
  return ceil([lm defaultLineHeightForFont: f]);
}

- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  NSSize inset = _baseInset;   /* the CSS padding is Trellis's to add */
  CGFloat pad = [[self textContainer] lineFragmentPadding];
  CGFloat w = MAX(1, width - 2 * inset.width);
  /* Measured on a copy, so the live layout isn't disturbed. */
  NSString *s = [self string] ?: @"";
  if ([s length] == 0 || [s hasSuffix: @"\n"]) s = [s stringByAppendingString: @" "];
  NSTextStorage *ts = [[NSTextStorage alloc] initWithString: s attributes: [self tr_textAttributes]];
  NSLayoutManager *lm = [NSLayoutManager new];
  NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(w, 1e7)];
  [tc setLineFragmentPadding: pad];
  [lm addTextContainer: tc];
  [ts addLayoutManager: lm];
  [lm glyphRangeForTextContainer: tc];
  NSRect used = [lm usedRectForTextContainer: tc];
  CGFloat h = ceil(used.size.height);
  CGFloat minH = [self tr_oneLineHeight] * MAX((NSUInteger)1, _minimumLines);
  /* Max-content (a width like CGFLOAT_MAX): the longest line, at least
     about 20 characters as an HTML <textarea> (cols=20) is, not the
     width offered, which a flex container would squeeze to nothing. */
  CGFloat outW = width;
  if (width >= 1e6)
    {
      CGFloat em = [([self font] ?: [NSFont systemFontOfSize: 0]) pointSize];
      outW = MAX(ceil(used.size.width) + 2 * pad, 10 * em) + 2 * inset.width;
    }
  return NSMakeSize(outW, MAX(h, minH) + 2 * inset.height);
}

- (void)tr_heightMayHaveChanged
{
  NSView *sup = [self superview];
  if (![sup isKindOfClass: [TRBoxView class]]) return;
  CGFloat h = [self trellisSizeForWidth: NSWidth([self frame])].height;
  if (fabs(h - _lastHeight) < 0.5) return;
  _lastHeight = h;
  [(TRBoxView *)sup invalidateSubview: self];
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  _lastHeight = size.height;
}

- (void)didChangeText
{
  [super didChangeText];
  [self tr_heightMayHaveChanged];
  [self setNeedsDisplay: YES];   /* the placeholder comes and goes */
}

- (void)setString:(NSString *)string
{
  [super setString: string ?: @""];
  [self tr_restyle];
  [self setNeedsDisplay: YES];
}

/* Tab leaves the field, as in a form (unless acceptsTab). */
- (void)insertTab:(id)sender
{
  if (_acceptsTab) { [super insertTab: sender]; return; }
  [[self window] selectKeyViewFollowingView: self];
}
- (void)insertBacktab:(id)sender
{
  if (_acceptsTab) { [super insertBacktab: sender]; return; }
  [[self window] selectKeyViewPrecedingView: self];
}

- (BOOL)becomeFirstResponder { [self setNeedsDisplay: YES]; return [super becomeFirstResponder]; }
- (BOOL)resignFirstResponder { [self setNeedsDisplay: YES]; return [super resignFirstResponder]; }

- (void)drawRect:(NSRect)rect
{
  if (_drawsFieldBezel)
    {
      /* The theme's text field, behind the text. */
      if (_bezelCell == nil)
        {
          _bezelCell = [[NSTextFieldCell alloc] initTextCell: @""];
          [_bezelCell setBezeled: YES];
          [_bezelCell setEditable: YES];
          [_bezelCell setDrawsBackground: YES];
          [_bezelCell setBackgroundColor: [NSColor textBackgroundColor]];
        }
      [_bezelCell setShowsFirstResponder: [[self window] firstResponder] == self];
      [_bezelCell drawWithFrame: [self bounds] inView: self];
    }
  [super drawRect: rect];
  if ([_placeholderString length] && [[self string] length] == 0)
    {
      NSMutableDictionary *a = [[self tr_textAttributes] mutableCopy];
      a[NSForegroundColorAttributeName] = [NSColor disabledControlTextColor];
      NSPoint o = [self textContainerOrigin];
      o.x += [[self textContainer] lineFragmentPadding];
      [_placeholderString drawAtPoint: o withAttributes: a];
    }
}

static CGFloat TRLineHeightValue(NSString *v, CGFloat size)
{
  v = [[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([v length] == 0 || [v isEqualToString: @"normal"]) return 0;
  double n = [v doubleValue];
  if ([v hasSuffix: @"px"]) return n;
  if ([v hasSuffix: @"em"]) return n * size;
  if ([v hasSuffix: @"%"]) return n / 100.0 * size;
  return n * size;   /* a plain number multiplies the font size */
}

- (void)trellisApplyDeclarations:(NSDictionary *)decls
{
  NSString *v;
  NSFont *font = [self font] ?: [NSFont systemFontOfSize: 0];
  if ((v = decls[@"font-size"]) != nil || decls[@"font-weight"] != nil || decls[@"font-style"] != nil)
    {
      CGFloat size = v ? [v doubleValue] : [font pointSize];
      NSString *w = decls[@"font-weight"], *fs = decls[@"font-style"];
      BOOL bold = w && ([w isEqualToString: @"bold"] || [w integerValue] >= 600);
      BOOL italic = fs && ([fs isEqualToString: @"italic"] || [fs hasPrefix: @"oblique"]);
      NSFont *f = [NSFont userFontOfSize: size] ?: [NSFont systemFontOfSize: size];
      NSFontManager *fm = [NSFontManager sharedFontManager];
      if (bold) f = [fm convertFont: f toHaveTrait: NSBoldFontMask];
      if (italic) f = [fm convertFont: f toHaveTrait: NSItalicFontMask];
      if (f) [self setFont: f];
    }
  if ((v = decls[@"color"]) != nil && TRColorFromCSS(v)) [self setTextColor: TRColorFromCSS(v)];
  _lineHeight = (v = decls[@"line-height"]) != nil ? TRLineHeightValue(v, [[self font] pointSize]) : 0;
  NSString *bg = decls[@"background-color"] ?: decls[@"background"];
  NSString *b = [[bg stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([b isEqualToString: @"transparent"] || [b isEqualToString: @"none"]) [self setDrawsBackground: NO];
  else if (bg && TRColorFromCSS(bg))
    {
      self.drawsFieldBezel = NO;   /* the app's own look */
      [self setBackgroundColor: TRColorFromCSS(bg)];
      [self setDrawsBackground: YES];
    }
  [self tr_restyle];
}
@end
