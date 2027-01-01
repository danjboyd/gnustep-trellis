/* TRTextArea.m - a growing, CSS-styled plain-text editor.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTextArea.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRBoxView+Internal.h"
#import "TRTextSelection+Internal.h"
#import <objc/runtime.h>   /* sel_isEqual (macOS needs it too) */

@interface TRTextArea ()
- (void)tr_heightMayHaveChanged;
- (void)tr_renderRichInRange:(NSRange)range;
- (void)tr_postFormatChange;
- (void)tr_drawRichDecorations;
- (void)tr_matchFieldTextInset;
@end

/* Italic for a font with no italic face (DejaVu Sans without its oblique
   files, GNUstep's usual font): the run's glyphs are drawn slanted about
   their baseline, as an oblique face is made. */
static NSString *const TRSlantAttribute = @"TRSlant";

@interface TRRichLayoutManager : NSLayoutManager
@end
@implementation TRRichLayoutManager
- (void)drawGlyphsForGlyphRange:(NSRange)glyphRange atPoint:(NSPoint)origin
{
  NSTextStorage *ts = [self textStorage];
  NSRange chars = [self characterRangeForGlyphRange: glyphRange actualGlyphRange: NULL];
  NSUInteger i = chars.location;
  while (i < NSMaxRange(chars))
    {
      NSRange r;
      BOOL slant = [ts attribute: TRSlantAttribute atIndex: i longestEffectiveRange: &r inRange: chars] != nil;
      NSRange gr = [self glyphRangeForCharacterRange: r actualCharacterRange: NULL];
      gr = NSIntersectionRange(gr, glyphRange);
      if (!slant) { if (gr.length) [super drawGlyphsForGlyphRange: gr atPoint: origin]; i = NSMaxRange(r); continue; }
      /* One line at a time: each has its own baseline. */
      NSUInteger g = gr.location;
      while (g < NSMaxRange(gr))
        {
          NSRange line;
          NSRect frag = [self lineFragmentRectForGlyphAtIndex: g effectiveRange: &line];
          NSRange part = NSIntersectionRange(line, gr);
          if (part.length == 0) break;
          CGFloat baseline = origin.y + NSMinY(frag) + [self locationForGlyphAtIndex: part.location].y;
          NSAffineTransform *t = [NSAffineTransform transform];
          NSAffineTransformStruct m = { 1, 0, -0.2, 1, 0.2 * baseline, 0 };   /* x += 0.2 * (baseline - y): the view is flipped */
          [t setTransformStruct: m];
          [NSGraphicsContext saveGraphicsState];
          [t concat];
          [super drawGlyphsForGlyphRange: part atPoint: origin];
          [NSGraphicsContext restoreGraphicsState];
          g = NSMaxRange(part);
        }
      i = NSMaxRange(r);
    }
}
@end

#ifdef GNUSTEP
/* GNUstep's -[NSTextView dealloc], for a view that made its own text
   network, sets the view's class to NSTextView and returns, to finish in a
   second -dealloc when the network lets go of it. Setting the class drops
   libobjc2's per-object hidden class, which holds the view's associated
   objects (Trellis's source element and markup) and is freed only as part
   of the object's own destruction: about 15 KB lost per text area (Card
   Table). Take the network apart here instead, with its container no
   longer holding the view, so NSTextView's -dealloc finds no text storage
   and runs once, as an ordinary object's does. Only a network the view
   made itself (one layout manager, one container: -initWithFrame:'s);
   TRLoader calls this too, for a <view type="NSTextView"> (about 8 KB a
   view: cardtable's endurance round). */
void TRTextViewTakeApartOwnNetwork(__unsafe_unretained NSTextView *tv)
{
  /* tv is being deallocated: never retained here (ARC would release it
     again, and dealloc it twice). */
  NSTextContainer *tc = [tv textContainer];
  NSLayoutManager *lm = (NSLayoutManager *)[tc layoutManager];
  if (tc == nil || [[lm textContainers] count] != 1 || [[[lm textStorage] layoutManagers] count] != 1) return;
  Ivar held = class_getInstanceVariable([NSTextContainer class], "_textView");
  /* Read and clear the ivar as raw memory: no retain or release of a view
     that is already being deallocated. */
  __unsafe_unretained id *slot = held == NULL ? NULL
    : (__unsafe_unretained id *)(void *)((char *)(__bridge void *)tc + ivar_getOffset(held));
  if (slot != NULL && *slot == tv)
    {
      /* The container's reference is the one -initWithFrame: gave back;
         forget it without a release, as the container's own -dealloc
         would have sent us. */
      [[NSNotificationCenter defaultCenter] removeObserver: tc
                                                      name: NSViewFrameDidChangeNotification
                                                    object: tv];
      *slot = nil;
      [tv setTextContainer: nil];   /* releases the text storage, and with it the network */
    }
}

#endif

@implementation TRTextView
#ifdef GNUSTEP
- (void)dealloc
{
  TRTextViewTakeApartOwnNetwork(self);
}
#endif
@end

@implementation TRTextArea
{
  CGFloat _lineHeight;   /* CSS line-height in points, 0 for normal */
  CGFloat _lastHeight;
  NSTextFieldCell *_bezelCell;
  BOOL _bareFieldInset;
  NSSize _baseInset;     /* the inset its own look gives (a field's, or 0x2) */
  NSSize _cssPadding;    /* CSS padding, on top; not part of its measured size */
  BOOL _rich;
  NSRange _editRange;
  NSFont *_baseFont;     /* its CSS font and colour: -font and -textColor */
  NSFont *_ownFont;      /* its font as it was before a style set one */
  NSColor *_baseColor;   /* report the first character's, which rich text varies */    /* rich: where the pending edit lands, for its paragraph */
}

NSString *const TRTextAreaFormatDidChangeNotification = @"TRTextAreaFormatDidChangeNotification";
/* Rich text's meaning, kept on the text (the fonts, colours and indents
   drawn are derived from these, so restyling keeps them). */
static NSString *const TRBoldAttribute = @"TRBold";
static NSString *const TRItalicAttribute = @"TRItalic";
static NSString *const TRListAttribute = @"TRList";     /* "bullet" | "numbered", whole paragraphs */
static NSString *const TRQuoteAttribute = @"TRQuote";   /* NSNumber depth, whole paragraphs */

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

/* The textarea's own font and colour, whatever the text's runs are. */
- (void)setFont:(NSFont *)font
{
  if (font) _baseFont = _ownFont = font;
  [super setFont: font];
}
- (void)setTextColor:(NSColor *)color
{
  _baseColor = color;
  [super setTextColor: color];
}
- (NSFont *)tr_baseFont { return _baseFont ?: [self font] ?: [NSFont systemFontOfSize: 0]; }

- (NSDictionary *)tr_textAttributes
{
  NSMutableDictionary *a = [NSMutableDictionary dictionary];
  a[NSFontAttributeName] = [self tr_baseFont];
  NSColor *color = _baseColor ?: [self textColor];
  if (color) a[NSForegroundColorAttributeName] = color;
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
  if (_rich) { [self tr_renderRichInRange: NSMakeRange(0, [[self textStorage] length])]; [self tr_heightMayHaveChanged]; return; }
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
  NSFont *f = [self tr_baseFont];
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
      CGFloat em = [[self tr_baseFont] pointSize];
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
  if (_rich)
    {
      NSUInteger n = [[self textStorage] length];
      NSRange r = NSIntersectionRange(_editRange, NSMakeRange(0, n));
      if (_editRange.location <= n)
        [self tr_renderRichInRange: [[[self textStorage] string] paragraphRangeForRange: NSMakeRange(MIN(_editRange.location, n), r.length)]];
      [self tr_postFormatChange];
    }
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
  if (_rich) [self tr_drawRichDecorations];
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
  NSFont *font = [self tr_baseFont];
  if ((v = decls[@"font-size"]) != nil || decls[@"font-weight"] != nil || decls[@"font-style"] != nil)
    {
      /* A % or em is of the size it has without a style, however often
         this one is applied. */
      CGFloat size = v ? TRFontSizeFor(v, [_ownFont ?: font pointSize]) : [font pointSize];
      NSString *w = decls[@"font-weight"], *fs = decls[@"font-style"];
      BOOL bold = w && ([w isEqualToString: @"bold"] || [w integerValue] >= 600);
      BOOL italic = fs && ([fs isEqualToString: @"italic"] || [fs hasPrefix: @"oblique"]);
      NSFont *f = [NSFont userFontOfSize: size] ?: [NSFont systemFontOfSize: size];
      NSFontManager *fm = [NSFontManager sharedFontManager];
      if (bold) f = [fm convertFont: f toHaveTrait: NSBoldFontMask];
      if (italic) f = [fm convertFont: f toHaveTrait: NSItalicFontMask];
      if (f)
        {
          NSFont *own = _ownFont ?: font;
          [self setFont: f];
          _ownFont = own;
        }
    }
  if ((v = decls[@"color"]) != nil && TRColorFromCSS(v)) [self setTextColor: TRColorFromCSS(v)];
  _lineHeight = (v = decls[@"line-height"]) != nil ? TRLineHeightValue(v, [[self tr_baseFont] pointSize]) : 0;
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
/* ---- Rich composing ---------------------------------------------------- */

- (BOOL)isRich { return _rich; }
- (void)setRich:(BOOL)rich
{
  if (rich == _rich) return;
  _rich = rich;
  if (rich && ![[self layoutManager] isKindOfClass: [TRRichLayoutManager class]])
    [[self textContainer] replaceLayoutManager: [TRRichLayoutManager new]];
  [self setRichText: rich];
  [self setUsesFontPanel: NO];
  if (!rich)
    {
      NSTextStorage *ts = [self textStorage];
      NSRange all = NSMakeRange(0, [ts length]);
      for (NSString *k in @[ TRBoldAttribute, TRItalicAttribute, TRListAttribute, TRQuoteAttribute,
                             NSUnderlineStyleAttributeName, NSLinkAttributeName ])
        [ts removeAttribute: k range: all];
    }
  [self tr_restyle];
}

/* A picture or files on the pasteboard: an image NSImage can read, or
   file names (GNUstep) or file URLs (macOS). */
static BOOL TRPasteboardHoldsPictureOrFiles(NSPasteboard *pb)
{
  NSArray *types = [pb types];
#ifdef GNUSTEP
  if ([types containsObject: NSFilenamesPboardType]) return YES;
#else
  if ([types containsObject: NSPasteboardTypeFileURL]) return YES;
#endif
  return [NSImage canInitWithPasteboard: pb];
}

- (BOOL)tr_offerPasteboard:(NSPasteboard *)pb
{
  id d = [self delegate];
  if (pb == nil || ![self isEditable]
      || ![d respondsToSelector: @selector(textArea:pastePasteboard:)]
      || !TRPasteboardHoldsPictureOrFiles(pb))
    return NO;
  return [(id<TRTextAreaPasteDelegate>)d textArea: self pastePasteboard: pb];
}

- (BOOL)tr_canPasteFromPasteboard:(NSPasteboard *)pb
{
  if (pb == nil || ![self isEditable]) return NO;
  if ([pb availableTypeFromArray: [self readablePasteboardTypes]] != nil) return YES;
  return [[self delegate] respondsToSelector: @selector(textArea:pastePasteboard:)]
         && TRPasteboardHoldsPictureOrFiles(pb);
}

- (void)paste:(id)sender
{
  if ([self tr_offerPasteboard: [NSPasteboard generalPasteboard]]) return;
  [super paste: sender];
}

- (BOOL)validateUserInterfaceItem:(id<NSValidatedUserInterfaceItem>)item
{
  /* An image-only pasteboard: NSTextView disables Paste (nothing it
     reads), so a delegate that takes pictures would never be asked. */
  if (sel_isEqual([item action], @selector(paste:))
      && [[self delegate] respondsToSelector: @selector(textArea:pastePasteboard:)])
    return [self tr_canPasteFromPasteboard: [NSPasteboard generalPasteboard]];
  return [super validateUserInterfaceItem: item];
}

/* macOS's menus ask -validateMenuItem: (gnustep-gui's forwards it to
   the method above). */
- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  if (sel_isEqual([item action], @selector(paste:))
      && [[self delegate] respondsToSelector: @selector(textArea:pastePasteboard:)])
    return [self tr_canPasteFromPasteboard: [NSPasteboard generalPasteboard]];
  return [super validateMenuItem: item];
}

/* Pasting and dropping take plain text: a message keeps its own look. */
- (NSArray *)readablePasteboardTypes
{
#ifdef GNUSTEP
  return _rich ? @[ NSStringPboardType ] : [super readablePasteboardTypes];
#else
  return _rich ? @[ NSPasteboardTypeString ] : [super readablePasteboardTypes];
#endif
}

static NSColor *TRTokenColor(NSString *token, NSColor *fallback)
{
  NSString *c = [TRRolePack themeTokensForActiveTheme][token] ?: [TRMarkupDocument builtinCustomProperties][token];
  return (c ? TRColorFromCSS(c) : nil) ?: fallback;
}

static NSArray *TRRichKeys(void)
{
  return @[ TRBoldAttribute, TRItalicAttribute, NSUnderlineStyleAttributeName, NSLinkAttributeName,
            TRListAttribute, TRQuoteAttribute, TRMarkAttribute ];
}

- (CGFloat)tr_em { return [[self tr_baseFont] pointSize]; }

/* What's drawn for a run with these meanings, over the textarea's style. */
- (NSDictionary *)tr_visualAttributesFor:(NSDictionary *)meaning base:(NSDictionary *)base
{
  NSMutableDictionary *a = [base mutableCopy];
  for (NSString *k in TRRichKeys()) if (meaning[k]) a[k] = meaning[k];
  NSFont *f = base[NSFontAttributeName];
  NSFontManager *fm = [NSFontManager sharedFontManager];
  if ([meaning[TRBoldAttribute] boolValue]) f = [fm convertFont: f toHaveTrait: NSBoldFontMask] ?: f;
  if ([meaning[TRItalicAttribute] boolValue])
    {
      NSFont *it = [fm convertFont: f toHaveTrait: NSItalicFontMask];
      if (it && ([fm traitsOfFont: it] & NSItalicFontMask)) f = it;
      else a[TRSlantAttribute] = @YES;   /* no italic face: slanted by TRRichLayoutManager */
    }
  a[NSFontAttributeName] = f;
  if (meaning[NSLinkAttributeName])
    a[NSForegroundColorAttributeName] = TRTokenColor(@"--tr-link", [NSColor blueColor]);
  if (meaning[TRMarkAttribute]) a[NSBackgroundColorAttributeName] = TRMarkColor();
  NSInteger depth = [meaning[TRQuoteAttribute] integerValue];
  BOOL list = meaning[TRListAttribute] != nil;
  if (depth > 0 || list)
    {
      NSMutableParagraphStyle *ps = [(base[NSParagraphStyleAttributeName] ?: [NSParagraphStyle defaultParagraphStyle]) mutableCopy];
      CGFloat indent = depth * 1.2 * [self tr_em] + (list ? 2.4 * [self tr_em] : 0);
      [ps setHeadIndent: indent];
      [ps setFirstLineHeadIndent: indent];
      a[NSParagraphStyleAttributeName] = ps;
    }
  if (depth > 0 && !meaning[NSLinkAttributeName])
    a[NSForegroundColorAttributeName] = TRTokenColor(@"--tr-muted", [NSColor grayColor]);
  return a;
}

static NSDictionary *TRMeaningOf(NSDictionary *attrs)
{
  NSMutableDictionary *m = [NSMutableDictionary dictionary];
  for (NSString *k in TRRichKeys()) if (attrs[k]) m[k] = attrs[k];
  return m;
}

/* Paragraph meanings (list, quote) are the paragraph's last character's,
   so a character typed at its start, which takes the paragraph before's
   attributes, joins this one. */
- (void)tr_normalizeParagraphsInRange:(NSRange)range
{
  NSTextStorage *ts = [self textStorage];
  NSString *s = [ts string];
  NSUInteger n = [s length], i = range.location;
  while (i < NSMaxRange(range) && i < n)
    {
      NSRange pr = [s paragraphRangeForRange: NSMakeRange(i, 0)];
      if (pr.length == 0) break;
      NSUInteger last = NSMaxRange(pr) - 1;
      for (NSString *k in @[ TRListAttribute, TRQuoteAttribute ])
        {
          id v = [ts attribute: k atIndex: last effectiveRange: NULL];
          if (v) [ts addAttribute: k value: v range: pr]; else [ts removeAttribute: k range: pr];
        }
      i = NSMaxRange(pr);
    }
}

- (void)tr_renderRichInRange:(NSRange)range
{
  NSTextStorage *ts = [self textStorage];
  NSUInteger n = [ts length];
  NSDictionary *base = [self tr_textAttributes];
  range = NSIntersectionRange(range, NSMakeRange(0, n));
  [ts beginEditing];
  if (range.length)
    {
      [self tr_normalizeParagraphsInRange: range];
      NSMutableArray *runs = [NSMutableArray array];
      NSUInteger i = range.location;
      while (i < NSMaxRange(range))
        {
          NSRange r;
          NSDictionary *at = [ts attributesAtIndex: i longestEffectiveRange: &r inRange: range];
          [runs addObject: @[ [NSValue valueWithRange: r], TRMeaningOf(at) ]];
          i = NSMaxRange(r);
        }
      for (NSArray *run in runs)
        [ts setAttributes: [self tr_visualAttributesFor: run[1] base: base] range: [run[0] rangeValue]];
    }
  [ts endEditing];
  /* Links in the theme's link colour (the text view's own default is
     a fixed blue, unreadable on a dark background), underlined unless the
     theme says not. Only here, not in the text's own attributes: an
     underline there is the writer's, and goes into the HTML as <u>. */
  NSMutableDictionary *link = [@{ NSForegroundColorAttributeName: TRTokenColor(@"--tr-link", [NSColor blueColor]) } mutableCopy];
  if (TRLinksUnderlined(YES)) link[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
  [self setLinkTextAttributes: link];
  NSDictionary *typing = TRMeaningOf([self typingAttributes] ?: @{});
  [self setTypingAttributes: [self tr_visualAttributesFor: typing base: base]];
  if (base[NSParagraphStyleAttributeName]) [self setDefaultParagraphStyle: base[NSParagraphStyleAttributeName]];
  [self setNeedsDisplay: YES];
}

- (void)tr_postFormatChange
{
  [[NSNotificationCenter defaultCenter] postNotificationName: TRTextAreaFormatDidChangeNotification object: self];
}

/* Every selection change, the user's or code's, ends in the platform's
   primitive setter: the ranges form on AppKit, the single range on
   GNUstep (its ranges form calls that). */
#ifdef GNUSTEP
- (void)setSelectedRange:(NSRange)range affinity:(NSSelectionAffinity)affinity stillSelecting:(BOOL)still
{
  [super setSelectedRange: range affinity: affinity stillSelecting: still];
  if (_rich && !still) [self tr_postFormatChange];
}
#else
- (void)setSelectedRanges:(NSArray *)ranges affinity:(NSSelectionAffinity)affinity stillSelecting:(BOOL)still
{
  [super setSelectedRanges: ranges affinity: affinity stillSelecting: still];
  if (_rich && !still) [self tr_postFormatChange];
}
#endif

- (BOOL)shouldChangeTextInRange:(NSRange)range replacementString:(NSString *)string
{
  BOOL ok = [super shouldChangeTextInRange: range replacementString: string];
  if (ok && _rich) _editRange = NSMakeRange(range.location, string ? [string length] : range.length);
  return ok;
}

/* Undoable attribute changes over range: the text system records the
   old attributes between these two calls. */
- (BOOL)tr_beginChange:(NSRange)range
{
  return [self shouldChangeTextInRange: range replacementString: nil];
}
- (void)tr_endChange:(NSRange)range
{
  [self tr_renderRichInRange: [[[self textStorage] string] paragraphRangeForRange: range]];
  [self didChangeText];
}

/* Whether every character in range has a true value for key. */
- (BOOL)tr_range:(NSRange)range all:(NSString *)key
{
  NSTextStorage *ts = [self textStorage];
  NSUInteger i = range.location;
  while (i < NSMaxRange(range))
    {
      NSRange r;
      id v = [ts attribute: key atIndex: i longestEffectiveRange: &r inRange: range];
      if (![v boolValue] && ![v isKindOfClass: [NSString class]]) return NO;
      i = NSMaxRange(r);
    }
  return range.length > 0;
}

- (void)tr_toggleInline:(NSString *)key value:(id)on
{
  if (!_rich) return;
  NSRange sel = [self selectedRange];
  if (sel.length == 0)
    {
      NSMutableDictionary *m = [TRMeaningOf([self typingAttributes] ?: @{}) mutableCopy];
      if ([m[key] boolValue]) [m removeObjectForKey: key]; else m[key] = on;
      [self setTypingAttributes: [self tr_visualAttributesFor: m base: [self tr_textAttributes]]];
      [self tr_postFormatChange];
      return;
    }
  if (![self tr_beginChange: sel]) return;
  NSTextStorage *ts = [self textStorage];
  if ([self tr_range: sel all: key]) [ts removeAttribute: key range: sel];
  else [ts addAttribute: key value: on range: sel];
  [self tr_endChange: sel];
}

- (IBAction)tr_toggleBold:(id)sender { (void)sender; [self tr_toggleInline: TRBoldAttribute value: @YES]; }
- (IBAction)tr_toggleItalic:(id)sender { (void)sender; [self tr_toggleInline: TRItalicAttribute value: @YES]; }
- (IBAction)tr_toggleUnderline:(id)sender { (void)sender; [self tr_toggleInline: NSUnderlineStyleAttributeName value: @(NSUnderlineStyleSingle)]; }

/* The selected paragraphs, and whether the insertion point sits in an
   empty last paragraph (no characters to carry the meaning). */
- (NSRange)tr_selectedParagraphs
{
  NSString *s = [[self textStorage] string];
  return [s paragraphRangeForRange: NSIntersectionRange([self selectedRange], NSMakeRange(0, [s length]))];
}

- (void)tr_setParagraph:(NSString *)key value:(id)value
{
  if (!_rich) return;
  NSRange pr = [self tr_selectedParagraphs];
  NSMutableDictionary *m = [TRMeaningOf([self typingAttributes] ?: @{}) mutableCopy];
  if (value) m[key] = value; else [m removeObjectForKey: key];
  if (pr.length && [self tr_beginChange: pr])
    {
      NSTextStorage *ts = [self textStorage];
      if (value) [ts addAttribute: key value: value range: pr]; else [ts removeAttribute: key range: pr];
      [self tr_endChange: pr];
    }
  [self setTypingAttributes: [self tr_visualAttributesFor: m base: [self tr_textAttributes]]];
  [self tr_postFormatChange];
}

/* A paragraph's meaning: its last character's, or what's typed next
   when it's empty. */
- (id)tr_paragraphValue:(NSString *)key
{
  NSTextStorage *ts = [self textStorage];
  NSRange pr = [self tr_selectedParagraphs];
  if (pr.length == 0) return [self typingAttributes][key];
  return [ts attribute: key atIndex: NSMaxRange(pr) - 1 effectiveRange: NULL];
}

- (void)tr_setList:(NSString *)kind
{
  if (kind && ![kind isEqualToString: @"bullet"] && ![kind isEqualToString: @"numbered"]) kind = nil;
  [self tr_setParagraph: TRListAttribute value: kind];
}
- (IBAction)tr_toggleBulletList:(id)sender
{
  (void)sender;
  [self tr_setList: [[self tr_paragraphValue: TRListAttribute] isEqual: @"bullet"] ? nil : @"bullet"];
}
- (IBAction)tr_toggleNumberedList:(id)sender
{
  (void)sender;
  [self tr_setList: [[self tr_paragraphValue: TRListAttribute] isEqual: @"numbered"] ? nil : @"numbered"];
}
- (IBAction)tr_toggleQuote:(id)sender
{
  (void)sender;
  [self tr_setParagraph: TRQuoteAttribute value: [[self tr_paragraphValue: TRQuoteAttribute] integerValue] > 0 ? nil : @1];
}

- (void)tr_setLink:(NSString *)url
{
  if (!_rich) return;
  NSTextStorage *ts = [self textStorage];
  NSRange sel = [self selectedRange];
  if ([url length] == 0) url = nil;
  if (sel.length == 0)
    {
      if (url == nil)
        {
          NSUInteger at = sel.location > 0 ? sel.location - 1 : 0;
          if (at >= [ts length]) return;
          NSRange r;
          if ([ts attribute: NSLinkAttributeName atIndex: at longestEffectiveRange: &r inRange: NSMakeRange(0, [ts length])] == nil) return;
          sel = r;
        }
      else
        {
          /* The URL as its own linked text. */
          NSMutableDictionary *m = [TRMeaningOf([self typingAttributes] ?: @{}) mutableCopy];
          m[NSLinkAttributeName] = url;
          NSAttributedString *as = [[NSAttributedString alloc] initWithString: url attributes: [self tr_visualAttributesFor: m base: [self tr_textAttributes]]];
          if (![self shouldChangeTextInRange: sel replacementString: url]) return;
          [ts replaceCharactersInRange: sel withAttributedString: as];
          [self didChangeText];
          [self setSelectedRange: NSMakeRange(sel.location + [url length], 0)];
          m = [TRMeaningOf([self typingAttributes] ?: @{}) mutableCopy];
          [m removeObjectForKey: NSLinkAttributeName];
          [self setTypingAttributes: [self tr_visualAttributesFor: m base: [self tr_textAttributes]]];
          return;
        }
    }
  if (![self tr_beginChange: sel]) return;
  if (url) [ts addAttribute: NSLinkAttributeName value: url range: sel];
  else [ts removeAttribute: NSLinkAttributeName range: sel];
  [self tr_endChange: sel];
}

static NSString *TRLinkString(id v)
{
  if ([v isKindOfClass: [NSURL class]]) return [(NSURL *)v absoluteString];
  return [v isKindOfClass: [NSString class]] ? v : nil;
}

- (NSDictionary *)tr_formatState
{
  NSMutableDictionary *st = [NSMutableDictionary dictionary];
  NSRange sel = NSIntersectionRange([self selectedRange], NSMakeRange(0, [[self textStorage] length]));
  NSDictionary *at = sel.length ? nil : TRMeaningOf([self typingAttributes] ?: @{});
  st[@"bold"] = @(at ? [at[TRBoldAttribute] boolValue] : [self tr_range: sel all: TRBoldAttribute]);
  st[@"italic"] = @(at ? [at[TRItalicAttribute] boolValue] : [self tr_range: sel all: TRItalicAttribute]);
  st[@"underline"] = @(at ? [at[NSUnderlineStyleAttributeName] integerValue] != 0 : [self tr_range: sel all: NSUnderlineStyleAttributeName]);
  id list = [self tr_paragraphValue: TRListAttribute];
  if (list) st[@"list"] = list;
  st[@"quote"] = @([[self tr_paragraphValue: TRQuoteAttribute] integerValue] > 0);
  NSTextStorage *ts = [self textStorage];
  NSUInteger li = sel.length ? sel.location : (sel.location > 0 ? sel.location - 1 : 0);
  id link = at ? at[NSLinkAttributeName] : nil;
  if (link == nil && li < [ts length]) link = [ts attribute: NSLinkAttributeName atIndex: li effectiveRange: NULL];
  if (TRLinkString(link)) st[@"link"] = TRLinkString(link);
  return st;
}

/* Return on an empty list item ends the list (as in every mail composer). */
- (void)insertNewline:(id)sender
{
  if (_rich && [self selectedRange].length == 0 && [self tr_paragraphValue: TRListAttribute])
    {
      NSRange pr = [self tr_selectedParagraphs];
      NSString *s = [[self textStorage] string];
      NSString *body = [[s substringWithRange: pr] stringByTrimmingCharactersInSet: [NSCharacterSet newlineCharacterSet]];
      if ([body length] == 0) { [self tr_setList: nil]; return; }
    }
  [super insertNewline: sender];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  if (_rich && [[self window] firstResponder] == self)
    {
      NSUInteger mods = [event modifierFlags] & NSEventModifierFlagDeviceIndependentFlagsMask;
      NSString *ch = [[event charactersIgnoringModifiers] lowercaseString];
      if ((mods & ~NSEventModifierFlagCapsLock) == NSEventModifierFlagCommand)
        {
          if ([ch isEqualToString: @"b"]) { [self tr_toggleBold: nil]; return YES; }
          if ([ch isEqualToString: @"i"]) { [self tr_toggleItalic: nil]; return YES; }
          if ([ch isEqualToString: @"u"]) { [self tr_toggleUnderline: nil]; return YES; }
        }
    }
  return [super performKeyEquivalent: event];
}

/* The rect (view coordinates) of the line a paragraph starts on. */
- (NSRect)tr_firstLineRectOfParagraph:(NSRange)pr
{
  NSLayoutManager *lm = [self layoutManager];
  NSPoint o = [self textContainerOrigin];
  NSRect r;
  if (pr.location < [[self textStorage] length])
    {
      NSUInteger g = [lm glyphRangeForCharacterRange: NSMakeRange(pr.location, 1) actualCharacterRange: NULL].location;
      r = [lm lineFragmentRectForGlyphAtIndex: g effectiveRange: NULL];
    }
  else
    r = [lm extraLineFragmentRect];
  return NSOffsetRect(r, o.x, o.y);
}

/* Bullets and numbers in the list indent, and a bar beside quotes. */
- (void)tr_drawRichDecorations
{
  NSTextStorage *ts = [self textStorage];
  NSString *s = [ts string];
  NSUInteger n = [s length], i = 0, number = 0;
  CGFloat em = [self tr_em], pad = [[self textContainer] lineFragmentPadding];
  NSPoint o = [self textContainerOrigin];
  NSColor *muted = TRTokenColor(@"--tr-muted", [NSColor grayColor]);
  NSLayoutManager *lm = [self layoutManager];
  BOOL done = NO;
  while (!done)
    {
      NSRange pr = i < n ? [s paragraphRangeForRange: NSMakeRange(i, 0)] : NSMakeRange(n, 0);
      NSDictionary *meaning;
      if (pr.length) meaning = TRMeaningOf([ts attributesAtIndex: NSMaxRange(pr) - 1 effectiveRange: NULL]);
      else
        {
          /* The empty paragraph after a final newline: what's typed next. */
          done = YES;
          if (n > 0 && [s characterAtIndex: n - 1] != '\n') break;
          if (!([self selectedRange].location == n)) break;
          meaning = TRMeaningOf([self typingAttributes] ?: @{});
        }
      NSString *list = meaning[TRListAttribute];
      NSInteger depth = [meaning[TRQuoteAttribute] integerValue];
      number = [list isEqual: @"numbered"] ? number + 1 : 0;
      if (list || depth > 0)
        {
          NSRect line = [self tr_firstLineRectOfParagraph: pr];
          if (depth > 0)
            {
              NSRect all = line;
              if (pr.length)
                {
                  NSRange gr = [lm glyphRangeForCharacterRange: pr actualCharacterRange: NULL];
                  NSRect b = [lm boundingRectForGlyphRange: gr inTextContainer: [self textContainer]];
                  all = NSMakeRect(NSMinX(line), NSMinY(line), NSWidth(line), MAX(NSHeight(line), NSMaxY(b) + o.y - NSMinY(line)));
                }
              [muted set];
              for (NSInteger d = 0; d < depth; d++)
                NSRectFill(NSMakeRect(o.x + pad + d * 1.2 * em, NSMinY(all) + 1, 2.5, NSHeight(all) - 2));
            }
          if (list)
            {
              NSString *marker = [list isEqual: @"numbered"] ? [NSString stringWithFormat: @"%lu.", (unsigned long)number] : @"\u2022";
              NSMutableDictionary *a = [[self tr_textAttributes] mutableCopy];
              if (depth > 0) a[NSForegroundColorAttributeName] = muted;
              NSSize ms = [marker sizeWithAttributes: a];
              /* Where the item's text starts, less a gap. */
              CGFloat textX = o.x + pad + depth * 1.2 * em + 2.4 * em;
              if (pr.location < n)
                {
                  NSUInteger g = [lm glyphRangeForCharacterRange: NSMakeRange(pr.location, 1) actualCharacterRange: NULL].location;
                  textX = NSMinX(line) + [lm locationForGlyphAtIndex: g].x;
                }
              CGFloat right = textX - 0.4 * em;
              [marker drawAtPoint: NSMakePoint(right - ms.width, NSMinY(line) + (NSHeight(line) - ms.height) / 2) withAttributes: a];
            }
        }
      i = NSMaxRange(pr);
      if (i >= n && pr.length) { if ([s characterAtIndex: n - 1] != '\n') done = YES; }
    }
}

/* ---- HTML ---------------------------------------------------------------- */

static NSString *TREscapeHTML(NSString *s, BOOL attribute)
{
  NSMutableString *m = [s mutableCopy];
  [m replaceOccurrencesOfString: @"&" withString: @"&amp;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"<" withString: @"&lt;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @">" withString: @"&gt;" options: 0 range: NSMakeRange(0, [m length])];
  if (attribute) [m replaceOccurrencesOfString: @"\"" withString: @"&quot;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @" " withString: @"<br>" options: 0 range: NSMakeRange(0, [m length])];
  return m;
}

- (NSString *)tr_HTMLString
{
  NSTextStorage *ts = [self textStorage];
  NSString *s = [ts string];
  NSUInteger n = [s length], i = 0;
  NSMutableString *out = [NSMutableString string];
  NSMutableArray *blocks = [NSMutableArray array];   /* open "blockquote", "ul", "ol" */
  while (i < n)
    {
      NSRange pr = [s paragraphRangeForRange: NSMakeRange(i, 0)];
      NSRange cr = pr;
      while (cr.length && [[NSCharacterSet newlineCharacterSet] characterIsMember: [s characterAtIndex: NSMaxRange(cr) - 1]]) cr.length--;
      NSDictionary *pm = [ts attributesAtIndex: NSMaxRange(pr) - 1 effectiveRange: NULL];
      NSMutableArray *want = [NSMutableArray array];
      for (NSInteger d = 0; d < [pm[TRQuoteAttribute] integerValue]; d++) [want addObject: @"blockquote"];
      if (pm[TRListAttribute]) [want addObject: [pm[TRListAttribute] isEqual: @"numbered"] ? @"ol" : @"ul"];
      NSUInteger keep = 0;
      while (keep < [blocks count] && keep < [want count] && [blocks[keep] isEqual: want[keep]]) keep++;
      while ([blocks count] > keep) { [out appendFormat: @"</%@>", [blocks lastObject]]; [blocks removeLastObject]; }
      for (NSUInteger k = keep; k < [want count]; k++) { [out appendFormat: @"<%@>", want[k]]; [blocks addObject: want[k]]; }
      NSString *tag = pm[TRListAttribute] ? @"li" : @"p";
      [out appendFormat: @"<%@>", tag];
      /* Inline tags kept open across runs while they still apply. */
      NSMutableArray *open = [NSMutableArray array];   /* @[tag, value] */
      NSUInteger j = cr.location;
      while (j < NSMaxRange(cr))
        {
          NSRange r;
          NSDictionary *at = [ts attributesAtIndex: j longestEffectiveRange: &r inRange: cr];
          NSMutableArray *need = [NSMutableArray array];
          NSString *href = TRLinkString(at[NSLinkAttributeName]);
          if (href) [need addObject: @[ @"a", href ]];
          if ([at[TRBoldAttribute] boolValue]) [need addObject: @[ @"b", @"" ]];
          if ([at[TRItalicAttribute] boolValue]) [need addObject: @[ @"i", @"" ]];
          if ([at[NSUnderlineStyleAttributeName] integerValue]) [need addObject: @[ @"u", @"" ]];
          NSUInteger same = 0;
          while (same < [open count] && same < [need count] && [open[same] isEqual: need[same]]) same++;
          while ([open count] > same) { [out appendFormat: @"</%@>", [open lastObject][0]]; [open removeLastObject]; }
          for (NSUInteger k = same; k < [need count]; k++)
            {
              NSArray *t = need[k];
              if ([t[0] isEqual: @"a"]) [out appendFormat: @"<a href=\"%@\">", TREscapeHTML(t[1], YES)];
              else [out appendFormat: @"<%@>", t[0]];
              [open addObject: t];
            }
          [out appendString: TREscapeHTML([s substringWithRange: r], NO)];
          j = NSMaxRange(r);
        }
      while ([open count]) { [out appendFormat: @"</%@>", [open lastObject][0]]; [open removeLastObject]; }
      if (cr.length == 0) [out appendString: @"<br>"];
      [out appendFormat: @"</%@>", tag];
      i = NSMaxRange(pr);
    }
  while ([blocks count]) { [out appendFormat: @"</%@>", [blocks lastObject]]; [blocks removeLastObject]; }
  return out;
}

static NSString *TRDecodeEntities(NSString *s)
{
  if ([s rangeOfString: @"&"].location == NSNotFound) return s;
  NSDictionary *named = @{ @"amp": @"&", @"lt": @"<", @"gt": @">", @"quot": @"\"", @"apos": @"'", @"nbsp": @" " };
  NSMutableString *out = [NSMutableString string];
  NSUInteger i = 0, n = [s length];
  while (i < n)
    {
      NSRange amp = [s rangeOfString: @"&" options: 0 range: NSMakeRange(i, n - i)];
      if (amp.location == NSNotFound) { [out appendString: [s substringFromIndex: i]]; break; }
      [out appendString: [s substringWithRange: NSMakeRange(i, amp.location - i)]];
      NSRange semi = [s rangeOfString: @";" options: 0 range: NSMakeRange(amp.location, MIN((NSUInteger)12, n - amp.location))];
      NSString *rep = nil;
      if (semi.location != NSNotFound)
        {
          NSString *name = [s substringWithRange: NSMakeRange(amp.location + 1, semi.location - amp.location - 1)];
          if ([name hasPrefix: @"#"])
            {
              unsigned long long cp = 0;
              if ([name hasPrefix: @"#x"] || [name hasPrefix: @"#X"])
                [[NSScanner scannerWithString: [name substringFromIndex: 2]] scanHexLongLong: &cp];
              else
                cp = (unsigned long long)[[name substringFromIndex: 1] longLongValue];
              if (cp > 0 && cp < 0x110000)
                {
                  if (cp < 0x10000) { unichar c = (unichar)cp; rep = [NSString stringWithCharacters: &c length: 1]; }
                  else
                    {
                      unichar pair[2] = { (unichar)(0xD800 + ((cp - 0x10000) >> 10)), (unichar)(0xDC00 + ((cp - 0x10000) & 0x3FF)) };
                      rep = [NSString stringWithCharacters: pair length: 2];
                    }
                }
            }
          else rep = named[[name lowercaseString]];
        }
      if (rep) { [out appendString: rep]; i = NSMaxRange(semi); }
      else { [out appendString: @"&"]; i = amp.location + 1; }
    }
  return out;
}

static NSString *TRHTMLAttribute(NSString *tagBody, NSString *name)
{
  NSString *lower = [tagBody lowercaseString];
  NSUInteger from = 0, n = [lower length];
  while (from < n)
    {
      NSRange r = [lower rangeOfString: name options: 0 range: NSMakeRange(from, n - from)];
      if (r.location == NSNotFound) return nil;
      from = NSMaxRange(r);
      if (r.location > 0 && ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [lower characterAtIndex: r.location - 1]]) continue;
      NSUInteger k = NSMaxRange(r);
      while (k < n && [lower characterAtIndex: k] == ' ') k++;
      if (k >= n || [lower characterAtIndex: k] != '=') continue;
      k++;
      while (k < n && [lower characterAtIndex: k] == ' ') k++;
      if (k >= n) return nil;
      unichar q = [tagBody characterAtIndex: k];
      if (q == '"' || q == '\'')
        {
          NSRange e = [tagBody rangeOfString: [NSString stringWithCharacters: &q length: 1] options: 0 range: NSMakeRange(k + 1, n - k - 1)];
          if (e.location == NSNotFound) return nil;
          return TRDecodeEntities([tagBody substringWithRange: NSMakeRange(k + 1, e.location - k - 1)]);
        }
      NSUInteger e = k;
      while (e < n && ![[NSCharacterSet whitespaceAndNewlineCharacterSet] characterIsMember: [tagBody characterAtIndex: e]] && [tagBody characterAtIndex: e] != '>') e++;
      return TRDecodeEntities([tagBody substringWithRange: NSMakeRange(k, e - k)]);
    }
  return nil;
}

- (void)tr_setHTMLString:(NSString *)html
{
  NSMutableAttributedString *doc = [NSMutableAttributedString new];
  NSMutableAttributedString *para = [NSMutableAttributedString new];
  __block BOOL paraOpen = NO;   /* a <li> opened a paragraph that may stay empty */
  __block NSInteger quote = 0;
  NSInteger bold = 0, italic = 0, under = 0;
  NSMutableArray *links = [NSMutableArray array], *lists = [NSMutableArray array];
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSMutableArray *paraMeanings = [NSMutableArray array];   /* each paragraph's list and quote */
  /* Ends the paragraph being read: always for <br>, else only when it
     has text (or a <li> began it). */
  void (^flushRecord)(BOOL) = ^(BOOL force) {
    if ([para length] == 0 && !force && !paraOpen) return;
    while ([para length] && [[para string] characterAtIndex: [para length] - 1] == ' ')
      [para deleteCharactersInRange: NSMakeRange([para length] - 1, 1)];
    NSMutableDictionary *pa = [NSMutableDictionary dictionary];
    if ([lists count]) pa[TRListAttribute] = [lists lastObject];
    if (quote > 0) pa[TRQuoteAttribute] = @(quote);
    if ([paraMeanings count]) [doc appendAttributedString: [[NSAttributedString alloc] initWithString: @"\n"]];
    [paraMeanings addObject: pa];
    [doc appendAttributedString: para];
    [para setAttributedString: [NSAttributedString new]];
    paraOpen = NO;
  };
  NSUInteger i = 0, n = [html length];
  while (i < n)
    {
      unichar c = [html characterAtIndex: i];
      if (c == '<')
        {
          if ([html length] >= i + 4 && [[html substringWithRange: NSMakeRange(i, 4)] isEqualToString: @"<!--"])
            {
              NSRange e = [html rangeOfString: @"-->" options: 0 range: NSMakeRange(i + 4, n - i - 4)];
              i = e.location == NSNotFound ? n : NSMaxRange(e);
              continue;
            }
          NSRange gt = [html rangeOfString: @">" options: 0 range: NSMakeRange(i, n - i)];
          if (gt.location == NSNotFound) break;
          NSString *body = [html substringWithRange: NSMakeRange(i + 1, gt.location - i - 1)];
          i = NSMaxRange(gt);
          BOOL closing = [body hasPrefix: @"/"];
          NSString *t = closing ? [body substringFromIndex: 1] : body;
          NSUInteger e = 0;
          while (e < [t length] && ([[NSCharacterSet alphanumericCharacterSet] characterIsMember: [t characterAtIndex: e]])) e++;
          NSString *tag = [[t substringToIndex: e] lowercaseString];
          if (!closing && ([tag isEqualToString: @"script"] || [tag isEqualToString: @"style"] || [tag isEqualToString: @"head"] || [tag isEqualToString: @"title"]))
            {
              NSRange end = [html rangeOfString: [NSString stringWithFormat: @"</%@", tag] options: NSCaseInsensitiveSearch range: NSMakeRange(i, n - i)];
              if (end.location == NSNotFound) { i = n; break; }
              NSRange g2 = [html rangeOfString: @">" options: 0 range: NSMakeRange(end.location, n - end.location)];
              i = g2.location == NSNotFound ? n : NSMaxRange(g2);
              continue;
            }
          NSSet *paras = [NSSet setWithObjects: @"p", @"div", @"h1", @"h2", @"h3", @"h4", @"h5", @"h6", @"tr", @"pre", nil];
          if ([paras containsObject: tag]) flushRecord(NO);
          else if ([tag isEqualToString: @"br"]) { flushRecord(YES); }
          else if ([tag isEqualToString: @"li"]) { flushRecord(NO); if (!closing) paraOpen = YES; }
          else if ([tag isEqualToString: @"ul"] || [tag isEqualToString: @"ol"])
            {
              flushRecord(NO);
              if (closing) { if ([lists count]) [lists removeLastObject]; }
              else [lists addObject: [tag isEqualToString: @"ol"] ? @"numbered" : @"bullet"];
            }
          else if ([tag isEqualToString: @"blockquote"]) { flushRecord(NO); quote = MAX(0, quote + (closing ? -1 : 1)); }
          else if ([tag isEqualToString: @"b"] || [tag isEqualToString: @"strong"]) bold = MAX(0, bold + (closing ? -1 : 1));
          else if ([tag isEqualToString: @"i"] || [tag isEqualToString: @"em"]) italic = MAX(0, italic + (closing ? -1 : 1));
          else if ([tag isEqualToString: @"u"]) under = MAX(0, under + (closing ? -1 : 1));
          else if ([tag isEqualToString: @"a"])
            {
              if (closing) { if ([links count]) [links removeLastObject]; }
              else [links addObject: TRHTMLAttribute(body, @"href") ?: [NSNull null]];
            }
          continue;
        }
      NSRange lt = [html rangeOfString: @"<" options: 0 range: NSMakeRange(i, n - i)];
      NSUInteger end = lt.location == NSNotFound ? n : lt.location;
      NSString *raw = [html substringWithRange: NSMakeRange(i, end - i)];
      i = end;
      /* Collapse whitespace as HTML does. */
      NSMutableString *text = [NSMutableString string];
      BOOL space = NO;
      for (NSUInteger k = 0; k < [raw length]; k++)
        {
          unichar ch = [raw characterAtIndex: k];
          if ([ws characterIsMember: ch]) { space = YES; continue; }
          if (space) [text appendString: @" "];
          space = NO;
          [text appendFormat: @"%C", ch];
        }
      if (space) [text appendString: @" "];
      NSString *decoded = TRDecodeEntities(text);
      if ([para length] == 0 || [[para string] characterAtIndex: [para length] - 1] == ' ')
        while ([decoded hasPrefix: @" "]) decoded = [decoded substringFromIndex: 1];
      if ([decoded length] == 0) continue;
      NSMutableDictionary *m = [NSMutableDictionary dictionary];
      if (bold) m[TRBoldAttribute] = @YES;
      if (italic) m[TRItalicAttribute] = @YES;
      if (under) m[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
      id href = [links lastObject];
      if ([href isKindOfClass: [NSString class]]) m[NSLinkAttributeName] = href;
      [para appendAttributedString: [[NSAttributedString alloc] initWithString: decoded attributes: m]];
    }
  flushRecord(NO);
  /* Each paragraph's meaning on its characters and its newline. */
  NSString *s = [doc string];
  NSUInteger p = 0, idx = 0;
  while (idx < [paraMeanings count])
    {
      NSRange pr = p < [s length] ? [s paragraphRangeForRange: NSMakeRange(p, 0)] : NSMakeRange([s length], 0);
      NSDictionary *pa = paraMeanings[idx++];
      [doc removeAttribute: TRListAttribute range: pr];
      [doc removeAttribute: TRQuoteAttribute range: pr];
      for (NSString *k in pa) if (pr.length) [doc addAttribute: k value: pa[k] range: pr];
      if (pr.length == 0) break;
      p = NSMaxRange(pr);
    }
  [[self textStorage] setAttributedString: doc];
  /* An empty last paragraph keeps its list or quote for what's typed next. */
  NSDictionary *lastPara = [paraMeanings lastObject];
  NSMutableDictionary *typing = [NSMutableDictionary dictionary];
  if (lastPara && [s length] > 0 && [s hasSuffix: @"\n"]) [typing addEntriesFromDictionary: lastPara];
  [self setTypingAttributes: typing];
  [self tr_restyle];
  [self setSelectedRange: NSMakeRange([[self textStorage] length], 0)];
  [self setNeedsDisplay: YES];
}
@end

/* ---- <rich-text> -------------------------------------------------------- */

@implementation TRRichText
{
  NSAttributedString *_source;   /* as the app gave it: restyling starts here */
  NSFont *_baseFont;
  NSColor *_baseColor;
  id _clickedLink;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _source = [NSAttributedString new];
      [self setRichText: YES];
      [self setImportsGraphics: NO];
      [self setEditable: NO];
      [self setSelectable: YES];
      [self setDrawsBackground: NO];
      [self setVerticallyResizable: NO];
      [self setHorizontallyResizable: NO];
      [self setTextContainerInset: NSZeroSize];
      [[self textContainer] setLineFragmentPadding: 0];   /* the text lines up with the labels around it */
      [[self textContainer] setWidthTracksTextView: YES];
      [[self textContainer] setHeightTracksTextView: NO];
      [[self textContainer] setContainerSize: NSMakeSize(NSWidth(frame), 1e7)];
    }
  return self;
}

- (NSFont *)tr_baseFont { return _baseFont ?: [NSFont systemFontOfSize: 0]; }
- (NSColor *)tr_baseColor { return _baseColor ?: [NSColor controlTextColor]; }

/* The app's string with the element's font and colour under runs that
   have none. */
- (NSAttributedString *)tr_styled
{
  NSMutableAttributedString *m = [_source mutableCopy];
  NSRange all = NSMakeRange(0, [m length]);
  NSFont *f = [self tr_baseFont];
  NSColor *c = [self tr_baseColor];
  /* By hand: gnustep-base has no -enumerateAttribute:…usingBlock:. */
  NSString *keys[2] = { NSFontAttributeName, NSForegroundColorAttributeName };
  id values[2] = { f, c };
  for (int k = 0; k < 2; k++)
    for (NSUInteger i = 0; i < all.length; )
      {
        NSRange r;
        id v = [_source attribute: keys[k] atIndex: i longestEffectiveRange: &r inRange: all];
        if (v == nil) [m addAttribute: keys[k] value: values[k] range: r];
        i = NSMaxRange(r);
      }
  return m;
}

- (void)tr_render
{
  [[self textStorage] setAttributedString: [self tr_styled]];
  [self setSelectedRange: NSMakeRange(0, 0)];
  NSView *sup = [self superview];
  if ([sup isKindOfClass: [TRBoxView class]]) [(TRBoxView *)sup invalidateSubview: self];
  [self setNeedsDisplay: YES];
}

- (NSAttributedString *)attributedString { return [_source copy]; }
- (void)setAttributedString:(NSAttributedString *)s
{
  _source = s ? [s copy] : [NSAttributedString new];
  [self tr_render];
}
- (void)setString:(NSString *)string
{
  [self setAttributedString: [[NSAttributedString alloc] initWithString: string ?: @""]];
}

- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  NSAttributedString *s = [[self textStorage] length] ? [self textStorage]
    : [[NSAttributedString alloc] initWithString: @" " attributes: @{ NSFontAttributeName: [self tr_baseFont] }];
  /* Measured on a copy, so the live layout isn't disturbed. */
  NSTextStorage *ts = [[NSTextStorage alloc] initWithAttributedString: s];
  NSLayoutManager *lm = [NSLayoutManager new];
  NSTextContainer *tc = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(MAX(1, width), 1e7)];
  [tc setLineFragmentPadding: 0];
  [lm addTextContainer: tc];
  [ts addLayoutManager: lm];
  [lm glyphRangeForTextContainer: tc];
  NSRect used = [lm usedRectForTextContainer: tc];
  /* Max-content (a width like CGFLOAT_MAX): the longest line, as a
     label's. */
  CGFloat w = width >= 1e6 ? ceil(used.size.width) : width;
  if ([[self textStorage] length] == 0 && width >= 1e6) w = 0;
  return NSMakeSize(w, ceil(used.size.height));
}

- (void)drawRect:(NSRect)r
{
  [super drawRect: r];
  if (!gTRTextSelections) return;
  NSPoint o = [self textContainerOrigin];
  TRTextSelectionDraw(self, [self textStorage], NSMakeRect(o.x, o.y, [[self textContainer] containerSize].width, 1e7), [[self layoutManager] usesScreenFonts]);
}

/* Not a Tab stop (a transcript of messages would be all stops); a click
   still selects. */
- (BOOL)canBecomeKeyView { return NO; }

- (id)clickedLink { return _clickedLink; }
- (void)clickedOnLink:(id)link atIndex:(NSUInteger)charIndex
{
  if (_action != NULL)
    {
      _clickedLink = link;
      [NSApp sendAction: _action to: _target from: self];
      _clickedLink = nil;
      return;
    }
#ifdef GNUSTEP
  /* gnustep-gui's asks only a delegate; Cocoa's then opens the URL. */
  id d = [self delegate];
  if ([d respondsToSelector: @selector(textView:clickedOnLink:atIndex:)]
      && [(id<NSTextViewDelegate>)d textView: self clickedOnLink: link atIndex: charIndex]) return;
  NSURL *u = [link isKindOfClass: [NSURL class]] ? link
    : ([link isKindOfClass: [NSString class]] ? [NSURL URLWithString: link] : nil);
  if ([[u scheme] length]) [[NSWorkspace sharedWorkspace] openURL: u];
#else
  [super clickedOnLink: link atIndex: charIndex];
#endif
}

/* The character under a point if it's in a link, else NSNotFound (past
   a line's end isn't). */
- (NSUInteger)tr_linkIndexAtPoint:(NSPoint)p
{
  NSLayoutManager *lm = [self layoutManager];
  NSTextContainer *tc = [self textContainer];
  NSTextStorage *ts = [self textStorage];
  if (lm == nil || tc == nil || [ts length] == 0) return NSNotFound;
  NSPoint o = [self textContainerOrigin];
  p.x -= o.x; p.y -= o.y;
  NSUInteger g = [lm glyphIndexForPoint: p inTextContainer: tc fractionOfDistanceThroughGlyph: NULL];
  if (!NSPointInRect(p, [lm boundingRectForGlyphRange: NSMakeRange(g, 1) inTextContainer: tc])) return NSNotFound;
  NSUInteger i = [lm characterIndexForGlyphAtIndex: g];
  if (i >= [ts length] || [ts attribute: NSLinkAttributeName atIndex: i effectiveRange: NULL] == nil) return NSNotFound;
  return i;
}

/* A press on a link opens it on release over the same link, as GTK's
   and WinUI's do (gnustep-gui's text view only tells a delegate). A
   press elsewhere selects. */
- (void)mouseDown:(NSEvent *)event
{
  if (gTRTextSelecting && TRTextSelectionPress(self, event)) return;
  NSUInteger i = [self tr_linkIndexAtPoint: [self convertPoint: [event locationInWindow] fromView: nil]];
  if (i == NSNotFound) { [super mouseDown: event]; return; }
  NSRange linkRange;
  id link = [[self textStorage] attribute: NSLinkAttributeName atIndex: i effectiveRange: &linkRange];
  NSEvent *e = event;
  while ([e type] != NSEventTypeLeftMouseUp)
    {
      e = [[self window] nextEventMatchingMask: NSLeftMouseUpMask | NSLeftMouseDraggedMask
                                     untilDate: [NSDate distantFuture] inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (e == nil) return;
    }
  NSUInteger j = [self tr_linkIndexAtPoint: [self convertPoint: [e locationInWindow] fromView: nil]];
  if (j != NSNotFound && NSLocationInRange(j, linkRange)) [self clickedOnLink: link atIndex: i];
}

- (void)trellisApplyDeclarations:(NSDictionary *)decls
{
  /* The whole style each time: what it no longer says goes back to the default. */
  NSString *v;
  _baseFont = nil;
  _baseColor = nil;
  if ((v = decls[@"font-size"]) != nil || decls[@"font-weight"] != nil || decls[@"font-style"] != nil)
    {
      CGFloat size = [[self tr_baseFont] pointSize];
      if (v) size = TRFontSizeFor(v, size);
      NSString *w = decls[@"font-weight"], *fs = decls[@"font-style"];
      NSFont *f = [NSFont systemFontOfSize: size];
      NSFontManager *fm = [NSFontManager sharedFontManager];
      if (w && ([w isEqualToString: @"bold"] || [w integerValue] >= 600)) f = [fm convertFont: f toHaveTrait: NSBoldFontMask];
      if (fs && ([fs isEqualToString: @"italic"] || [fs hasPrefix: @"oblique"])) f = [fm convertFont: f toHaveTrait: NSItalicFontMask];
      _baseFont = f;
    }
  if ((v = decls[@"color"]) != nil && TRColorFromCSS(v)) _baseColor = TRColorFromCSS(v);
  [self tr_render];
}
@end
