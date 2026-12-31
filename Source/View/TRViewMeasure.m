/* TRViewMeasure.m - measuring NSViews for the Trellis engine.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRViewMeasure.h"

static const CGFloat TRHuge = 100000;

static NSCell *TRCellOf(NSView *view)
{
  if ([view isKindOfClass: [NSControl class]])
    return [(NSControl *)view cell];
  return nil;
}

/* A popup's cell is a text cell that wraps, but a popup is one line
   (aimanager-next: measured as wrapped text it was five times too tall). */
BOOL TRCellWrapsText(NSCell *cell)
{
  return [cell type] == NSTextCellType && [cell wraps] && ![cell isKindOfClass: [NSPopUpButtonCell class]];
}

/* The narrowest a popup goes: its arrow and insets (its natural width
   less its longest item's title) and room for an ellipsis. */
CGFloat TRPopUpMinWidth(NSPopUpButtonCell *cell, CGFloat natural)
{
  NSDictionary *attrs = [cell font] ? @{ NSFontAttributeName: [cell font] } : @{};
  CGFloat longest = 0;
  for (NSMenuItem *item in [cell itemArray])
    longest = MAX(longest, ceil([[item title] sizeWithAttributes: attrs].width));
  CGFloat inset = MAX(0, natural - longest);
  return MIN(natural, inset + ceil([@"M\u2026" sizeWithAttributes: attrs].width));
}

/* Whether a paragraph of the text is indented, by its head, its first line
   or, from the right edge, its tail. */
static BOOL TRTextIsIndented(NSAttributedString *as)
{
  NSUInteger n = [as length];
  for (NSUInteger i = 0; i < n;)
    {
      NSRange r;
      NSParagraphStyle *p = [as attribute: NSParagraphStyleAttributeName atIndex: i effectiveRange: &r];
      if (p != nil && ([p headIndent] > 0 || [p firstLineHeadIndent] > 0 || [p tailIndent] < 0)) return YES;
      i = NSMaxRange(r);
    }
  return NO;
}

/* The room text takes laid out at a width. -boundingRectWithSize: gives
   the rect the glyphs cover, without the indent all its paragraphs have
   (a list): it came out too narrow, and wrapped again in the box made for
   it (aimanager-chat). Here each line counts with its own indents,
   wherever its alignment puts it. */
NSSize TRTextSize(NSAttributedString *as, CGFloat width)
{
  NSSize s = [as boundingRectWithSize: NSMakeSize(width, TRHuge) options: NSStringDrawingUsesLineFragmentOrigin].size;
  if (!TRTextIsIndented(as)) return s;
  NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString: as];
  NSLayoutManager *layout = [NSLayoutManager new];
  NSTextContainer *room = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(width, TRHuge)];
  [room setLineFragmentPadding: 0];
  [layout addTextContainer: room];
  [storage addLayoutManager: layout];
  NSRange glyphs = [layout glyphRangeForTextContainer: room];
  NSString *text = [as string];
  CGFloat widest = 0;
  for (NSUInteger g = glyphs.location; g < NSMaxRange(glyphs);)
    {
      NSRange line;
      CGFloat w = NSWidth([layout lineFragmentUsedRectForGlyphAtIndex: g effectiveRange: &line]);
      NSUInteger c = [layout characterIndexForGlyphAtIndex: g];
      NSParagraphStyle *p = [as attribute: NSParagraphStyleAttributeName atIndex: c effectiveRange: NULL];
      BOOL first = [text paragraphRangeForRange: NSMakeRange(c, 0)].location == c;
      widest = MAX(widest, w + (first ? [p firstLineHeadIndent] : [p headIndent]) + MAX(0, -[p tailIndent]));
      g = MAX(NSMaxRange(line), g + 1);
    }
  s.width = widest;
  return s;
}

/* The size wrapping text needs at a given cell width. We do not use
   -[NSCell cellSizeForBounds:]: in libs-gui it ignores the width (it is a
   TODO that returns -cellSize). Instead: lay the attributed string out at
   the text width, and add the cell's own insets (cellSize minus the
   single-line text size). */
static NSSize TRWrappedCellSize(NSCell *cell, CGFloat cellWidth)
{
  NSSize full = TRCellSize(cell);
  NSAttributedString *as = [cell attributedStringValue];
  if ([as length] == 0) return full;
  NSSize one = TRTextSize(as, TRHuge);
  CGFloat insetW = MAX(0, full.width - ceil(one.width));
  CGFloat insetH = MAX(0, full.height - ceil(one.height));
  CGFloat textW = MAX(1, cellWidth - insetW);
  NSSize r = TRTextSize(as, textW);
  return NSMakeSize(ceil(r.width) + insetW, ceil(r.height) + insetH);
}

/* libs-gui's NSSliderCell has no -cellSize of its own, so it inherits
   NSCell's border-only {8, 4} and a slider would get a 4pt-tall frame:
   enough for a thin track, but a theme with a real knob (Gumdrop scales its
   art to the frame) draws nothing. Give the cross axis Cocoa's regular
   slider thickness: 21pt, or 26 with tick marks. Apple's -cellSize is
   already right there.
   Along the track, Apple's -cellSize reports a huge length (40000) meaning
   "flexible" and GNUstep reports 8: Trellis uses HTML's 129 instead. */
NSSize TRCellSize(NSCell *cell)
{
  NSSize s = [cell cellSize];
#ifndef GNUSTEP
  /* AppKit image cells can report zero for proportional image scaling. */
  if ([cell isKindOfClass: [NSImageCell class]] && [cell image] != nil
      && s.width == 0 && s.height == 0)
    s = [[cell image] size];
#endif
  /* -cellSize leaves the indents out too. */
  id value = [cell type] == NSTextCellType ? [cell objectValue] : nil;
  if ([value isKindOfClass: [NSAttributedString class]] && TRTextIsIndented(value))
    s.width += TRTextSize(value, TRHuge).width - [(NSAttributedString *)value size].width;
  if ([cell isKindOfClass: [NSSliderCell class]])
    {
      NSSliderCell *sc = (NSSliderCell *)cell;
      BOOL vertical = ([sc isVertical] == 1);
      CGFloat *along = vertical ? &s.height : &s.width;
      /* Along the track: a natural length, as HTML gives a range input
         (129px), so a slider with no room of its own to stretch into (a
         list-row's end slot) is a usable track, not a stub (adwaita). An
         author's width and flex still decide where they're set. */
      *along = 129;
#ifdef GNUSTEP
      CGFloat cross = [sc numberOfTickMarks] > 0 ? 26 : 21;
      if (vertical) s.width = MAX(s.width, cross);
      else s.height = MAX(s.height, cross);
#endif
    }
  return s;
}

TRSize TRMeasureView(NSView *view, TRSize available, TRMeasureMode wm, TRMeasureMode hm)
{
  if (view == nil) return TRSizeMake(0, 0);
  if ([view respondsToSelector: @selector(trellisSizeForWidth:)])
    {
      CGFloat w = (wm == TRMeasureModeUndefined || isnan(available.width)) ? CGFLOAT_MAX : available.width;
      NSSize s = [(id<TRSizeForWidth>)view trellisSizeForWidth: w];
      return TRSizeMake(ceil(s.width), ceil(s.height));
    }
  NSCell *cell = TRCellOf(view);
  if (cell != nil)
    {
      NSSize s = TRCellSize(cell);
      if (TRCellWrapsText(cell) && wm != TRMeasureModeUndefined && available.width < s.width)
        {
          NSSize ws = TRWrappedCellSize(cell, available.width);
          s = NSMakeSize(MIN(ws.width, s.width), ws.height);
        }
      else if ([cell isKindOfClass: [NSPopUpButtonCell class]] && wm != TRMeasureModeUndefined
               && !isnan(available.width) && available.width < s.width)
        /* Narrower than its longest item: the room it has, one line; the
           title is cut with an ellipsis. */
        s.width = MAX(available.width, TRPopUpMinWidth((NSPopUpButtonCell *)cell, s.width));
      return TRSizeMake(ceil(s.width), ceil(s.height));
    }
  NSSize ic = [view intrinsicContentSize];
  return TRSizeMake(ic.width == NSViewNoIntrinsicMetric ? 0 : ic.width,
                    ic.height == NSViewNoIntrinsicMetric ? 0 : ic.height);
}

TRFloat TRBaselineOfView(NSView *view, TRSize size)
{
  NSCell *cell = TRCellOf(view);
  NSFont *font = [cell font];
  if (cell == nil || font == nil) return size.height;
  NSRect bounds = NSMakeRect(0, 0, size.width, size.height);
  CGFloat lineH0 = [font ascender] - [font descender];
  /* Push buttons and pop-ups draw their single-line title centred in the
     whole bezel (GNUstep themes and Aqua alike); their title rects are not
     reliable for this. */
  if ([view isKindOfClass: [NSPopUpButton class]]
      || ([view isKindOfClass: [NSButton class]] && [cell isBezeled]))
    return floor((size.height - lineH0) / 2) + [font ascender];
  NSRect title = [cell titleRectForBounds: bounds];
  /* Text inside the title rect is vertically centred on GNUstep and Apple
     for single-line cells. */
  CGFloat lineH = [font ascender] - [font descender];
  CGFloat top = [view isFlipped] ? NSMinY(title) : size.height - NSMaxY(title);
  if (!TRCellWrapsText(cell)) top += MAX(0, (NSHeight(title) - lineH) / 2);
  return top + [font ascender];
}

NSString *TRContentSignature(NSView *view)
{
  NSCell *cell = TRCellOf(view);
  if (cell != nil)
    {
      NSFont *f = [cell font];
      NSString *text = [cell type] == NSTextCellType ? [cell stringValue] : @"";
      NSString *title = [cell respondsToSelector: @selector(title)] ? [(id)cell title] : @"";
      return [NSString stringWithFormat: @"%@|%@|%@|%g|%d", text, title ?: @"",
                       [f fontName] ?: @"", [f pointSize], (int)[cell wraps]];
    }
  NSSize ic = [view intrinsicContentSize];
  return [NSString stringWithFormat: @"%g,%g", ic.width, ic.height];
}

BOOL TRViewIsClipped(NSView *view, NSSize *needed)
{
  NSCell *cell = TRCellOf(view);
  if (cell == nil) return NO;
  NSSize fs = [view frame].size;
  NSSize s;
  if (TRCellWrapsText(cell))
    {
      s = TRWrappedCellSize(cell, fs.width);
      s.width = MIN(s.width, fs.width);   /* wrapped text is as wide as its box */
    }
  else
    s = TRCellSize(cell);
  if (needed) *needed = s;
  return s.width > fs.width + 0.5 || s.height > fs.height + 0.5;
}
