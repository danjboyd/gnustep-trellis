/* TRWrapButton.m - <checkbox wraps="yes">, <radio wraps="yes"> (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWrapButton.h"

static const CGFloat TRWrapHuge = 100000;

/* The title as the cell has it, set to word-wrap. */
static NSAttributedString *TRWrappingTitle(NSAttributedString *title)
{
  if ([title length] == 0) return title;
  NSMutableAttributedString *m = [title mutableCopy];
  NSRange all = NSMakeRange(0, [m length]);
  NSParagraphStyle *old = [m attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
  NSMutableParagraphStyle *ps = old ? [old mutableCopy] : [NSMutableParagraphStyle new];
  [ps setLineBreakMode: NSLineBreakByWordWrapping];
  [m addAttribute: NSParagraphStyleAttributeName value: ps range: all];
  return m;
}

static CGFloat TRLineHeight(NSFont *f)
{
  f = f ?: [NSFont systemFontOfSize: 0];
  return ceil([f ascender] - [f descender]);
}

@implementation TRWrapButtonCell
{
  BOOL _markOnly;   /* while the theme draws the mark: no title */
}

- (instancetype)initTextCell:(NSString *)s
{
  if ((self = [super initTextCell: s]) != nil)
    {
      [self setWraps: YES];
      [self setLineBreakMode: NSLineBreakByWordWrapping];
    }
  return self;
}

- (NSString *)title { return _markOnly ? @"" : [super title]; }
- (NSString *)alternateTitle { return _markOnly ? @"" : [super alternateTitle]; }
- (NSAttributedString *)attributedTitle
{ return _markOnly ? [[NSAttributedString alloc] initWithString: @""] : [super attributedTitle]; }
- (NSAttributedString *)attributedAlternateTitle
{ return _markOnly ? [[NSAttributedString alloc] initWithString: @""] : [super attributedAlternateTitle]; }

/* The mark alone, as the theme sizes it (its cell size with no title). */
- (NSSize)tr_markSize
{
#ifdef GNUSTEP
  _markOnly = YES;
  NSSize s = [self cellSize];
  _markOnly = NO;
  return s;
#else
  /* AppKit's -cellSize reads the title ivar, not -title or -attributedTitle
     (its drawing does read them), so measure a copy with no title. */
  NSButtonCell *c = [self copy];
  [c setTitle: @""];
  [c setAlternateTitle: @""];
  return [c cellSize];
#endif
}

/* Where the title starts: after the mark and a small gap (Adwaita's 4pt
   indicator gap less its 2pt end pad; GNUstep's image-text distance). */
- (CGFloat)tr_titleX
{
  CGFloat markW = ceil([self tr_markSize].width);
#ifndef GNUSTEP
  /* AppKit's own one-line title position (22 for a regular checkbox, where
     the mark is 18), so a wrapped title lines up with unwrapped ones. */
  NSSize one = [self cellSize];
  CGFloat x = NSMinX([self titleRectForBounds: NSMakeRect(0, 0, one.width, one.height)]);
  if (x > markW && x <= markW + 12) return ceil(x);
#endif
  return markW + 2;
}

- (CGFloat)tr_lineHeight { return TRLineHeight([self font]); }

/* The title's height wrapped to a text width. */
- (CGFloat)tr_titleHeightForWidth:(CGFloat)textW
{
  NSAttributedString *t = TRWrappingTitle([self attributedTitle]);
  if ([t length] == 0) return 0;
  return ceil(NSHeight([t boundingRectWithSize: NSMakeSize(MAX(1, textW), TRWrapHuge)
                                       options: NSStringDrawingUsesLineFragmentOrigin]));
}

#ifdef GNUSTEP
/* One line: drawn as the theme always draws it. More: the theme draws the
   mark beside the first line, in a one-line frame, and Trellis the title
   wrapped beside it. Themes (Adwaita) that draw the whole interior
   themselves size the mark from the frame, so it never gets the tall one.
   Not on AppKit: there any -drawInteriorWithFrame: override (or a
   -drawRect: on the button), even one that only calls super, drops the
   button to the legacy cell drawing and its lighter text; AppKit wraps a
   cell with wraps= and word wrapping itself, the mark beside the first
   line, so it draws as is. */
- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
  NSSize one = [self cellSize];
  CGFloat x = [self tr_titleX];
  CGFloat textW = NSWidth(frame) - x;
  CGFloat textH = [self tr_titleHeightForWidth: textW];
  CGFloat line = [self tr_lineHeight];
  if (NSWidth(frame) >= one.width - 0.5 || textH <= line + 1 || [[self title] length] == 0)
    {
      [super drawInteriorWithFrame: frame inView: view];
      return;
    }
  BOOL flipped = [view isFlipped];
  NSRect markFrame = NSMakeRect(NSMinX(frame), flipped ? NSMinY(frame) : NSMaxY(frame) - one.height,
                                MIN(NSWidth(frame), ceil([self tr_markSize].width)), one.height);
  _markOnly = YES;
  [super drawInteriorWithFrame: markFrame inView: view];
  _markOnly = NO;

  NSMutableAttributedString *t = [TRWrappingTitle([self attributedTitle]) mutableCopy];
  NSRange all = NSMakeRange(0, [t length]);
  if ([t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] == nil || ![self isEnabled])
    [t addAttribute: NSForegroundColorAttributeName
              value: [self isEnabled] ? [NSColor controlTextColor] : [NSColor disabledControlTextColor]
              range: all];
  CGFloat pad = MAX(0, floor((one.height - line) / 2));   /* the first line centred on the mark */
  NSRect r = NSMakeRect(NSMinX(frame) + x, 0, MAX(1, textW), MIN(textH, NSHeight(frame) - pad));
  r.origin.y = flipped ? NSMinY(frame) + pad : NSMaxY(frame) - pad - NSHeight(r);
  [t drawWithRect: r options: NSStringDrawingUsesLineFragmentOrigin];
}
#endif

@end

@implementation TRWrapButton

+ (Class)cellClass { return [TRWrapButtonCell class]; }

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil && ![[self cell] isKindOfClass: [TRWrapButtonCell class]])
    [self setCell: [[TRWrapButtonCell alloc] initTextCell: @""]];
  return self;
}

/* The single-line size where it fits; narrower, the mark and its gap
   (the cell's size less the title's) beside the title wrapped to the
   rest. */
- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  TRWrapButtonCell *cell = (TRWrapButtonCell *)[self cell];
  NSSize one = [cell cellSize];
  if ([[self title] length] == 0 || width >= one.width) return one;
#ifndef GNUSTEP
  /* AppKit lays the wrapped title out itself: ask it, so the frame is
     exactly its height and the mark sits beside the first line (AppKit
     centres the content in a taller frame). */
  NSSize s = [cell cellSizeForBounds: NSMakeRect(0, 0, width, TRWrapHuge)];
  return NSMakeSize(MIN(width, ceil(s.width)), MAX(one.height, ceil(s.height)));
#else
  CGFloat x = [cell tr_titleX];
  CGFloat textW = MAX(1, width - x);
  CGFloat textH = [cell tr_titleHeightForWidth: textW];
  NSAttributedString *t = TRWrappingTitle([self attributedTitle]);
  CGFloat usedW = ceil(NSWidth([t boundingRectWithSize: NSMakeSize(textW, TRWrapHuge)
                                               options: NSStringDrawingUsesLineFragmentOrigin]));
  CGFloat pad = MAX(0, floor((one.height - [cell tr_lineHeight]) / 2));
  return NSMakeSize(MIN(width, x + usedW), MAX(one.height, textH + 2 * pad));
#endif
}

@end
