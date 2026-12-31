/* TRSlider.m - a slider with marks on its track. */

#import "TRSlider.h"
#import "TRBoxView.h"

@interface TRSliderCell : NSSliderCell
@end

@implementation TRSlider
{
  NSMutableArray<NSNumber *> *_markTips;
}

+ (Class)cellClass { return [TRSliderCell class]; }

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      if (![[self cell] isKindOfClass: [TRSliderCell class]])
        {
          TRSliderCell *c = [TRSliderCell new];
          [self setCell: c];
        }
      _marks = @[];
    }
  return self;
}

/* The value's place: the knob's centre at that value, as the cell lays the
   knob out (the track, less half a knob at each end). */
- (NSPoint)tr_pointForValue:(double)value
{
  NSSliderCell *c = [self cell];
  NSRect track = [c trackRect];
  if (NSIsEmptyRect(track)) track = [self bounds];
  CGFloat knob = [c knobThickness];
  double lo = [self minValue], hi = [self maxValue];
  double f = hi > lo ? MAX(0, MIN(1, (value - lo) / (hi - lo))) : 0;
  if ([self isVertical])
    {
      CGFloat span = NSHeight(track) - knob;
      CGFloat y = [self isFlipped] ? NSMaxY(track) - knob / 2 - f * span : NSMinY(track) + knob / 2 + f * span;
      return NSMakePoint(NSMidX(track), y);
    }
  CGFloat span = NSWidth(track) - knob;
  return NSMakePoint(NSMinX(track) + knob / 2 + f * span, NSMidY(track));
}

- (NSRect)tr_rectForMark:(NSDictionary *)m
{
  NSPoint p = [self tr_pointForValue: [m[@"value"] doubleValue]];
  NSRect b = [self bounds];
  if ([self isVertical]) return NSMakeRect(NSMinX(b) + 2, p.y - 1.5, NSWidth(b) - 4, 3);
  return NSMakeRect(p.x - 1.5, NSMidY(b) - 6, 3, 12);
}

- (void)tr_resetTips
{
  /* By tag: the slider may have a tooltip= of its own, and gnustep-gui's
     -removeAllToolTips has left every second one. */
  for (NSNumber *tag in _markTips) [self removeToolTip: [tag integerValue]];
  _markTips = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_marks count]; i++)
    if ([_marks[i][@"tip"] length])
      {
        NSToolTipTag tag = [self addToolTipRect: NSInsetRect([self tr_rectForMark: _marks[i]], -3, -3)
                                          owner: self userData: (void *)(intptr_t)i];
        if (tag != -1) [_markTips addObject: @(tag)];
      }
}

- (NSString *)view:(NSView *)v stringForToolTip:(NSToolTipTag)tag point:(NSPoint)p userData:(void *)data
{
  NSUInteger i = (NSUInteger)(intptr_t)data;
  return i < [_marks count] ? _marks[i][@"tip"] : nil;
}

- (void)setMarks:(NSArray *)marks
{
  _marks = [marks copy] ?: @[];
  [self tr_resetTips];
  [self setNeedsDisplay: YES];
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  [self tr_resetTips];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self tr_resetTips];
}

- (void)tr_drawMarks
{
  for (NSDictionary *m in _marks)
    {
      NSColor *c = [m[@"color"] length] ? TRColorFromCSS(m[@"color"]) : nil;
      [(c ?: [NSColor selectedControlColor]) set];
      NSRect r = [self tr_rectForMark: m];
      [[NSBezierPath bezierPathWithRoundedRect: r xRadius: 1.5 yRadius: 1.5] fill];
    }
}

@end

@implementation TRSliderCell
/* The track first, then the marks, then (in the cell) the knob over them. */
- (void)drawBarInside:(NSRect)rect flipped:(BOOL)flipped
{
  [super drawBarInside: rect flipped: flipped];
  NSView *v = [self controlView];
  if ([v isKindOfClass: [TRSlider class]]) [(TRSlider *)v tr_drawMarks];
}
@end
