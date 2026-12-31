/* TRNamedMotion.m - see TRNamedMotion.h.

   The real views are never hidden: hiding one takes the keyboard from it.
   What's on its way in lies under a patch of the colour it's on, which
   fades (as opacity does, on GNUstep), or gives way to the pictures of a
   view that grows into it.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRNamedMotion.h"
#import "TRTransition.h"
#import "TRStyle.h"
#import "TRNode.h"
#import "TRNode+Internal.h"

#ifdef GNUSTEP
#define TRNamedOver NSCompositeSourceOver
#else
#define TRNamedOver NSCompositingOperationSourceOver
#endif

/* A named view on screen. */
@interface TRNamedView : NSObject
{
@public
  __weak NSView *view;
  NSString *name;          /* nil: auto */
  NSRect rect;             /* what shows of it, in the outermost box */
  BOOL starts;             /* it has a @starting-style */
  TRNamedView *around;     /* the named view it's in */
}
@end
@implementation TRNamedView
@end

/* What's drawn for one. */
@interface TRNamedPart : NSObject
{
@public
  __weak NSView *to;       /* the view on its way in; nil: it left */
  NSBitmapImageRep *was, *becomes;
  NSRect from;
  NSColor *patch;
  NSRect now;              /* where it's drawn at the moment */
  NSRect patched;
}
@end
@implementation TRNamedPart
@end

@interface TRNamedOverlay : NSView <TRUnmanagedSubview>
{
@public
  NSArray<TRNamedPart *> *parts;
  double part;
}
@end
@implementation TRNamedOverlay
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r
{
  for (TRNamedPart *p in parts)
    {
      if (p->patch != nil && NSIntersectsRect(p->patched, r))
        {
          [(p->becomes ? p->patch : [p->patch colorWithAlphaComponent: 1 - part]) set];
          NSRectFillUsingOperation(p->patched, TRNamedOver);
        }
      if (!NSIntersectsRect(p->now, r)) continue;
      /* One that grows into another keeps its body: the new picture comes
         in over the old one, not both half there. */
      if (p->was) [p->was drawInRect: p->now fromRect: NSZeroRect operation: TRNamedOver
                            fraction: p->becomes ? 1 : 1 - part respectFlipped: YES hints: nil];
      if (p->becomes && part > 0.001) [p->becomes drawInRect: p->now fromRect: NSZeroRect operation: TRNamedOver
                                                    fraction: part respectFlipped: YES hints: nil];
    }
}
@end

/* The part of a picture of `whole` (flipped) that shows `r`. */
static NSBitmapImageRep *TRCrop(NSBitmapImageRep *rep, NSRect r, NSSize whole)
{
  if (rep == nil || whole.width <= 0 || whole.height <= 0 || [rep isPlanar]) return nil;
  double sx = [rep pixelsWide] / whole.width, sy = [rep pixelsHigh] / whole.height;
  NSInteger x = MAX(0, (NSInteger)floor(NSMinX(r) * sx + 0.01)), y = MAX(0, (NSInteger)floor(NSMinY(r) * sy + 0.01));
  NSInteger w = MIN([rep pixelsWide], (NSInteger)ceil(NSMaxX(r) * sx - 0.01)) - x;
  NSInteger h = MIN([rep pixelsHigh], (NSInteger)ceil(NSMaxY(r) * sy - 0.01)) - y;
  if (w <= 0 || h <= 0 || [rep bitsPerPixel] % 8) return nil;
  NSInteger bytes = [rep bitsPerPixel] / 8;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
    bitsPerSample: [rep bitsPerSample] samplesPerPixel: [rep samplesPerPixel] hasAlpha: [rep hasAlpha] isPlanar: NO
    colorSpaceName: [rep colorSpaceName] bitmapFormat: [rep bitmapFormat] bytesPerRow: w * bytes bitsPerPixel: [rep bitsPerPixel]];
  unsigned char *s = [rep bitmapData], *d = [out bitmapData];
  if (s == NULL || d == NULL) return nil;
  for (NSInteger row = 0; row < h; row++)
    memcpy(d + row * [out bytesPerRow], s + (y + row) * [rep bytesPerRow] + x * bytes, w * bytes);
  [out setSize: NSMakeSize(w / sx, h / sy)];
  return out;
}

static BOOL TRShows(NSView *v)
{
  return [v window] != nil && ![v isHiddenOrHasHiddenAncestor];
}

@implementation TRNamedMotion
{
  NSArray<TRNamedView *> *_was;
  NSHashTable *_shown;               /* every view on screen before */
  NSBitmapImageRep *_picture;
  NSSize _size;
  __weak TRBoxView *_top;
  TRNamedOverlay *_overlay;
  TRTransitionItem *_item;
  NSTimeInterval _start;
}

/* The named views in a tree, outer ones first; `all` gets every view. */
static void TRCollectNamed(TRBoxView *top, NSView *v, TRNamedView *around, NSMutableArray *out, NSHashTable *all)
{
  if ([v isHidden] || [v conformsToProtocol: @protocol(TRUnmanagedSubview)]) return;
  [all addObject: v];
  TRNode *n = v == top ? top.node : [[v superview] isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)[v superview] nodeForSubview: v] : nil;
  NSString *name = n.style.otherDeclarations[@"view-transition-name"];
  if (name != nil && ![[name lowercaseString] isEqualToString: @"none"])
    {
      NSRect r = [top convertRect: [v visibleRect] fromView: v];
      if (!NSIsEmptyRect(r))
        {
          TRNamedView *k = [TRNamedView new];
          k->view = v;
          k->name = [[name lowercaseString] isEqualToString: @"auto"] ? nil : name;
          k->rect = r;
          k->starts = TRStartingStyle(n) != nil;
          k->around = around;
          [out addObject: k];
          around = k;
        }
    }
  for (NSView *s in [v subviews]) TRCollectNamed(top, s, around, out, all);
}

/* By name. One that two views have counts for neither. */
static NSDictionary *TRByName(NSArray<TRNamedView *> *list)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  NSMutableSet *twice = [NSMutableSet set];
  for (TRNamedView *k in list)
    {
      if (k->name == nil) continue;
      if (d[k->name]) [twice addObject: k->name];
      d[k->name] = k;
    }
  static NSMutableSet *told;   /* main thread, as every box */
  for (NSString *n in twice)
    {
      if (told == nil) told = [NSMutableSet set];
      if (![told containsObject: n])
        NSLog(@"Trellis: two views on screen have view-transition-name: %@, so neither moves by it (auto needs no name)", n);
      [told addObject: n];
    }
  for (TRNamedView *k in list) if (k->name && [twice containsObject: k->name]) d[k->name] = [NSNull null];
  return d;
}

+ (instancetype)before:(TRBoxView *)top
{
  if (!gTRNamesSeen || !TRShows(top)) return nil;
  TRNamedMotion *m = [self new];
  NSMutableArray *list = [NSMutableArray array];
  m->_shown = [NSHashTable weakObjectsHashTable];
  TRCollectNamed(top, top, nil, list, m->_shown);
  m->_was = list;
  m->_size = [top bounds].size;
  if ([list count]) m->_picture = TRViewPicture(top);
  return m;
}

- (BOOL)after:(TRBoxView *)top timing:(TRTransitionItem *)item at:(NSTimeInterval)clock
{
  if (!TRShows(top) || !NSEqualSizes(_size, [top bounds].size)) return NO;
  NSMutableArray<TRNamedView *> *is = [NSMutableArray array];
  TRCollectNamed(top, top, nil, is, nil);
  NSDictionary *before = TRByName(_was), *now = TRByName(is);
  NSMutableArray *parts = [NSMutableArray array];
  NSMutableSet *used = [NSMutableSet set];      /* what's in a named view that takes part comes along with it */
  NSBitmapImageRep *picture = nil;
  id none = [NSNull null];
  for (TRNamedView *k in is)
    {
      if (k->around && [used containsObject: k->around]) { [used addObject: k]; continue; }
      if ([_shown containsObject: k->view]) continue;    /* it was here: it glides, if it moves */
      TRNamedView *old = k->name ? before[k->name] : nil;
      if ((id)old == none || (k->name && now[k->name] == none)) continue;
      TRNamedPart *p = [TRNamedPart new];
      p->to = k->view;
      p->patch = [TRColourBehind(k->view) colorUsingColorSpaceName: NSCalibratedRGBColorSpace] ?: [NSColor whiteColor];
      if (old)
        {
          if (picture == nil) picture = TRViewPicture(top);
          p->from = old->rect;
          p->was = TRCrop(_picture, old->rect, _size);
          p->becomes = TRCrop(picture, k->rect, _size);
          [used addObject: old];
          if (p->was == nil || p->becomes == nil) continue;
        }
      else if (k->starts) continue;
      [used addObject: k];
      [parts addObject: p];
    }
  NSUInteger came = 0;
  for (TRNamedView *k in _was)
    {
      if ([used containsObject: k]) continue;
      if (k->around && [used containsObject: k->around]) { [used addObject: k]; continue; }
      if ((k->view != nil && TRShows(k->view)) || (k->name && (before[k->name] == none || now[k->name] != nil))) continue;
      TRNamedPart *p = [TRNamedPart new];
      p->from = k->rect;
      p->was = TRCrop(_picture, k->rect, _size);
      if (p->was == nil) continue;
      [used addObject: k];
      [parts insertObject: p atIndex: came++];    /* under what comes */
    }
  _was = nil;
  _shown = nil;
  _picture = nil;
  if ([parts count] == 0) return NO;
  _top = top;
  _item = item;
  _start = clock + item->delay;
  _overlay = [[TRNamedOverlay alloc] initWithFrame: [top bounds]];
  _overlay->parts = parts;
  [top addSubview: _overlay positioned: NSWindowAbove relativeTo: nil];
  return [self stepAt: clock];
}

- (BOOL)stepAt:(NSTimeInterval)clock
{
  TRBoxView *top = _top;
  double t = _item->duration > 0 ? (clock - _start) / _item->duration : 1;
  if (t >= 1 || top == nil || [_overlay superview] != top || !NSEqualSizes(_size, [top bounds].size))
    {
      [self stop];
      return NO;
    }
  double k = TRTimingAt(_item->timing, MAX(0, t));    /* a spring goes past the end */
  _overlay->part = MAX(0, MIN(1, k));
  for (TRNamedPart *p in _overlay->parts)
    {
      [_overlay setNeedsDisplayInRect: NSUnionRect(p->now, p->patched)];
      NSView *to = p->to;
      if (p->patch)
        {
          /* It may be on its way itself, with what's around it. */
          p->patched = to && TRShows(to) ? [top convertRect: [to visibleRect] fromView: to] : NSZeroRect;
          if (p->becomes)
            {
              NSRect a = p->from, b = p->patched;
              p->now = NSMakeRect(a.origin.x + (b.origin.x - a.origin.x) * k, a.origin.y + (b.origin.y - a.origin.y) * k,
                                  MAX(0, a.size.width + (b.size.width - a.size.width) * k), MAX(0, a.size.height + (b.size.height - a.size.height) * k));
            }
        }
      else p->now = p->from;
      [_overlay setNeedsDisplayInRect: NSUnionRect(p->now, p->patched)];
    }
  return YES;
}

- (void)stop
{
  [_overlay removeFromSuperview];
  _overlay = nil;
}

@end
