/* TRInspect.m - frame tree, lint and snapshots from inside an app.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWrapButton.h"
#import "TRBoxView+Internal.h"
#import "TRInspect.h"
#import "TRBackground.h"
#import "TRBoxView.h"
#import "TRViewMeasure.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRCanvasView.h"
#import "TRSplitView.h"
#import "TRAppKitCompat.h"
#import <objc/runtime.h>

/* TRLoader.m */
extern NSUInteger TRSourceLineOfView(NSView *v);

@interface TRLintFinding (TRInspect)
- (instancetype)initWithDictionary:(NSDictionary *)d;
@end

NSErrorDomain const TRSnapshotErrorDomain = @"TRSnapshotErrorDomain";

/* ---- Frame tree ---- */

/* A label meant to end in "…" when narrow (a list-row's subtitle and
   meta): the lint doesn't call its cut width clipped. */
static char kTREllipsizesKey;
void TRMarkEllipsizes(NSView *v)
{
  if (v) objc_setAssociatedObject(v, &kTREllipsizesKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}


#ifndef GNUSTEP
static NSAppearance *gAppearance;   /* the dumped tree's appearance (macOS) */
#endif

/* A colour as #rrggbb[aa], resolved now (dynamic colours under the
   tree's appearance and the theme). */
static NSString *TRHexOfColor(NSColor *c)
{
  if (c == nil) return nil;
#ifdef GNUSTEP
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (rgb == nil) rgb = [c colorUsingColorSpaceName: NSDeviceRGBColorSpace];
#else
  __block NSColor *rgb = nil;
  void (^resolve)(void) = ^{ rgb = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]]; };
  if (gAppearance) [gAppearance performAsCurrentDrawingAppearance: resolve];
  else resolve();
#endif
  if (rgb == nil) return nil;
  int r = (int)lround([rgb redComponent] * 255), g = (int)lround([rgb greenComponent] * 255);
  int b = (int)lround([rgb blueComponent] * 255), a = (int)lround([rgb alphaComponent] * 255);
  return a == 255 ? [NSString stringWithFormat: @"#%02x%02x%02x", r, g, b]
                  : [NSString stringWithFormat: @"#%02x%02x%02x%02x", r, g, b, a];
}

/* Controls a pointer or finger acts on (for the touch-target lint). */
static BOOL TRIsInteractive(NSView *v)
{
  if ([v isHidden]) return NO;
  if ([v isKindOfClass: [NSTextField class]]) return [(NSTextField *)v isEditable];
  if ([v isKindOfClass: [NSButton class]] || [v isKindOfClass: [NSSlider class]]
      || [v isKindOfClass: [NSStepper class]] || [v isKindOfClass: [NSSegmentedControl class]]
      || [v isKindOfClass: [NSColorWell class]])
    return [(NSControl *)v isEnabled];
  return NO;
}

static NSDictionary *TRDumpView(NSView *v, TRNode *node)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  NSString *ident = [v respondsToSelector: @selector(identifier)] ? [(id)v identifier] : nil;
  if ([ident length]) d[@"id"] = ident;
  NSUInteger line = TRSourceLineOfView(v);
  if (line) d[@"line"] = @(line);
  d[@"class"] = NSStringFromClass([v class]);
  if (TRIsInteractive(v)) d[@"interactive"] = @YES;
  /* A role whose children overlap on purpose (an avatar-group's stack). */
  {
    extern NSString *TRRoleNameOfView(NSView *v);
    if ([TRRoleNameOfView(v) isEqualToString: @"avatar-group"]) d[@"overlaps"] = @"allowed";
  }
  NSRect f = [v frame];
  d[@"x"] = @(f.origin.x);
  d[@"y"] = @(f.origin.y);
  d[@"width"] = @(f.size.width);
  d[@"height"] = @(f.size.height);
  /* Hidden by the view, or by its node (hidden, display: none) even when
     it hasn't been laid out yet, as inside a parked split pane. */
  if ([v isHidden] || node.hidden || node.style.display == TRDisplayNone) d[@"hidden"] = @YES;
  /* A measured leaf's first baseline, from its top edge, as the engine
     reads it for align-items: baseline (check-reference.py replays it). */
  if (node.baselineBlock != nil)
    d[@"baseline"] = @(node.baselineBlock(TRSizeMake(f.size.width, f.size.height)));
  /* What the engine's measure block returns with no constraint (max-content):
     a control that sizes itself (-trellisSizeForWidth:) can differ from its
     cell's intrinsic size. check-reference.py replays it. */
  if (node.measureBlock != nil)
    {
      TRSize ms = node.measureBlock(TRSizeMake(TRUndefined, TRUndefined),
                                    TRMeasureModeUndefined, TRMeasureModeUndefined);
      if (!isnan(ms.width) && !isnan(ms.height))
        d[@"measured"] = @{@"width": @(ceil(ms.width)), @"height": @(ceil(ms.height))};
    }
  if (node)
    {
      NSString *decl = [node.style cssText];
      if ([decl length]) d[@"style"] = decl;
      if (node.style.position == TRPositionAbsolute) d[@"position"] = @"absolute";
      TROverflow ov = node.style.overflow;
      if (ov != TROverflowVisible)
        d[@"overflow"] = ov == TROverflowHidden ? @"hidden" : (ov == TROverflowScroll ? @"scroll" : @"auto");
      NSArray *m = node.matchedConditions;
      if ([m count]) d[@"container"] = @{@"matched": m};
      NSDictionary *o = node.style.otherDeclarations;
      if (o[@"transform"]) d[@"transform"] = o[@"transform"];
      if (o[@"transform"] && o[@"transform-origin"]) d[@"transformOrigin"] = o[@"transform-origin"];
      NSString *hex = o[@"background-color"] || o[@"background"] ? TRHexOfColor([[TRBackground of: o] middle]) : nil;
      if (hex) d[@"background"] = hex;
    }
  /* Text drawn straight onto the parent's background (labels, check boxes,
     radio buttons): its resolved colour, for the contrast lint. */
  if ([v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v drawsBackground]
      && ![(NSTextField *)v isBezeled])
    {
      NSString *hex = TRHexOfColor([(NSTextField *)v textColor]);
      if (hex) d[@"textColor"] = hex;
    }
  /* Editable fields: Cocoa's intrinsic width is the placeholder's, which
     the lint shouldn't hold a field to. */
  if ([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable]) d[@"editable"] = @YES;
  else if ([v isKindOfClass: [NSButton class]] && ![(NSButton *)v isBordered])
    {
      /* A flat button's title colour: its attributed title's, if set. */
      NSAttributedString *t = [(NSButton *)v attributedTitle];
      NSColor *c = [t length] ? [t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] : nil;
      NSString *hex = TRHexOfColor(c ?: [NSColor controlTextColor]);
      if (hex) d[@"textColor"] = hex;
    }
  if ([v isKindOfClass: [NSControl class]] && [(NSControl *)v cell] != nil)
    {
      NSCell *cell = [(NSControl *)v cell];
      NSSize ic = TRCellSize(cell);
      /* A wrapping checkbox or radio: what it needs at the width it has. */
      if ([v isKindOfClass: [TRWrapButton class]])
        ic = [(TRWrapButton *)v trellisSizeForWidth: NSWidth(f)];
      /* A flat icon-only button: the theme's padding around the glyph is
         decoration, not a minimum (a pack's chevron, a toolbar icon). */
      if ([v isKindOfClass: [NSButton class]] && ![(NSButton *)v isBordered]
          && [(NSButton *)v imagePosition] == NSImageOnly && [(NSButton *)v image] != nil)
        {
          ic = [[(NSButton *)v image] size];
          d[@"iconOnly"] = @YES;   /* padded to a target size on purpose */
        }
      d[@"intrinsic"] = @{@"width": @(ceil(ic.width)), @"height": @(ceil(ic.height))};
      if ([cell type] == NSTextCellType && ![v isKindOfClass: [NSButton class]]
          && ![v isKindOfClass: [NSPopUpButton class]])
        {
          NSString *text = [cell stringValue];
          if ([text length])
            {
              d[@"text"] = text;
              if ([objc_getAssociatedObject(v, &kTREllipsizesKey) boolValue]) d[@"ellipsizes"] = @YES;
              NSSize need;
              TRViewIsClipped(v, &need);
              d[@"needed"] = @{@"width": @(ceil(need.width)), @"height": @(ceil(need.height))};
            }
        }
      else if ([v isKindOfClass: [NSButton class]])
        d[@"title"] = [(NSButton *)v title];
    }
  if ([v isKindOfClass: [TRScrollBox class]])
    {
      TRBoxView *cb = [(TRScrollBox *)v contentBox];
      d[@"overflow"] = @"scroll";
      d[@"children"] = @[TRDumpView(cb, cb.node)];
    }
  if ([v isKindOfClass: [TRSplitView class]])
    {
      NSMutableArray *kids = [NSMutableArray array];
      for (NSView *pv in [(TRSplitView *)v panes])
        {
          NSMutableDictionary *k = [TRDumpView(pv, [pv isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)pv).node : nil) mutableCopy];
          /* A hidden pane (hidden, or display: none) is out of the split. */
          if ([(TRSplitView *)v isPaneHidden: pv]) k[@"hidden"] = @YES;
          [kids addObject: k];
        }
      d[@"split"] = [(TRSplitView *)v direction] == TRSplitDirectionRow ? @"row" : @"column";
      d[@"children"] = kids;
    }
  if ([v isKindOfClass: [TRVirtualBox class]])
    {
      /* The visible items, in the box's coordinates. */
      TRVirtualBox *vb = (TRVirtualBox *)v;
      CGFloat top = [[vb contentView] bounds].origin.y;
      NSMutableArray *kids = [NSMutableArray array];
      for (NSView *iv in [vb visibleItemViews])
        {
          NSMutableDictionary *k = [TRDumpView(iv, [iv isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)iv).node : nil) mutableCopy];
          k[@"y"] = @([iv frame].origin.y - top);
          k[@"item"] = @([vb indexOfItemView: iv]);
          [kids addObject: k];
        }
      d[@"overflow"] = @"scroll";
      d[@"virtual"] = @{@"count": @(vb.virtualLayout.itemCount), @"columns": @(vb.virtualLayout.columnCount),
                        @"contentHeight": @(vb.virtualLayout.contentHeight)};
      if ([kids count]) d[@"children"] = kids;
    }
  if ([v isKindOfClass: [TRCanvasView class]])
    {
      /* A canvas's children (back to front), each at its world position
         less the camera's offset (unscaled: frames are layout sizes),
         with its key; the canvas clips them like a scroll view. */
      TRCanvasView *cv = (TRCanvasView *)v;
      TRCanvasCamera cam = cv.camera;
      NSMutableArray *kids = [NSMutableArray array];
      for (NSString *key in cv.childKeys)
        {
          NSView *iv = [cv childViewForKey: key];
          NSMutableDictionary *k = [TRDumpView(iv, [iv isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)iv).node : nil) mutableCopy];
          NSRect wf = [iv frame];
          k[@"x"] = @(wf.origin.x - cam.offset.x);
          k[@"y"] = @(wf.origin.y - cam.offset.y);
          k[@"key"] = key;
          k[@"world"] = @{@"x": @(wf.origin.x), @"y": @(wf.origin.y)};
          [kids addObject: k];
        }
      d[@"overflow"] = @"scroll";
      d[@"canvas"] = @{@"x": @(cam.offset.x), @"y": @(cam.offset.y), @"scale": @(cam.scale), @"count": @([kids count])};
      if ([kids count]) d[@"children"] = kids;
    }
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *box = (TRBoxView *)v;
      NSMutableArray *kids = [NSMutableArray array];
      for (TRNode *c in box.node.children)
        {
          NSView *cv = c.context;
          if (cv) [kids addObject: TRDumpView(cv, c)];
        }
      if ([kids count]) d[@"children"] = kids;
    }
  return d;
}

NSDictionary *TRFrameTreeForView(NSView *root)
{
#ifndef GNUSTEP
  NSAppearance *saved = gAppearance;
  gAppearance = [root effectiveAppearance];
#endif
  TRNode *node = [root isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)root).node : nil;
  NSMutableDictionary *tree = [TRDumpView(root, node) mutableCopy];
  NSString *winBg = TRHexOfColor([NSColor windowBackgroundColor]);
  if (winBg) tree[@"windowBackground"] = winBg;
  CGFloat k = node.pixelScale;
  if (k > 1 && fabs(k - round(k)) > 0.001) tree[@"pixelSize"] = @(1 / k);
#ifndef GNUSTEP
  gAppearance = saved;
#endif
  return tree;
}

NSArray<TRLintFinding *> *TRLintFindingsForView(NSView *root, NSSize viewport)
{
  return TRLintFindings(TRFrameTreeForView(root), viewport.width, viewport.height);
}

/* ---- Checking a document ---- */

@implementation TRInspectOptions
{
  BOOL _noOutlets;
}
- (BOOL)bindsOutlets { return !_noOutlets; }
- (void)setBindsOutlets:(BOOL)f { _noOutlets = !f; }
@end

/* Stands in for an owner of a class when checking outlets and actions:
   answers as an instance of the class would, and binds nothing. */
@interface TRInspectOwnerProbe : NSObject
{
  Class _cls;
}
- (instancetype)initWithClass:(Class)cls;
@end

@implementation TRInspectOwnerProbe
- (instancetype)initWithClass:(Class)cls
{
  if ((self = [super init]) != nil) _cls = cls;
  return self;
}
- (Class)class { return _cls; }
- (BOOL)respondsToSelector:(SEL)sel { return [_cls instancesRespondToSelector: sel]; }
- (void)setValue:(id)value forKey:(NSString *)key { (void)value; (void)key; }
@end

@interface TRLoadOptions (TRInspecting)
- (void)setTrellisInspecting:(BOOL)flag;
@end

static NSString *TRRuleForLoadError(NSError *err)
{
  NSString *kind = err.userInfo[TRMarkupErrorKindKey];
  if ([kind isEqualToString: @"element"]) return TRLintRuleElement;
  if ([kind isEqualToString: @"prop"]) return TRLintRuleProp;
  if ([kind isEqualToString: @"outlet"]) return TRLintRuleOutlet;
  if ([kind isEqualToString: @"action"]) return TRLintRuleAction;
  return TRLintRuleBuild;
}

/* Builds the document's views, owner probe and sample applied. */
static TRBoxView *TRInspectLoad(TRMarkupDocument *doc, TRInspectOptions *options, NSError **error)
{
  id owner = options.ownerClass ? [[TRInspectOwnerProbe alloc] initWithClass: options.ownerClass] : nil;
  TRLoadOptions *lo = nil;
  if (options.registry || options.allowedElements || options.allowedActions || !options.bindsOutlets)
    {
      lo = [TRLoadOptions new];
      lo.bindsOutlets = options.bindsOutlets;
      lo.registry = options.registry;
      lo.allowedElements = options.allowedElements;
      lo.allowedActions = options.allowedActions;
      [lo setTrellisInspecting: YES];
    }
  TRBoxView *box = [TRLoader loadDocument: doc owner: owner options: lo error: error];
  if (box == nil) return nil;
  if (options.sample && ![TRLoader applySample: options.sample toView: box error: error]) return nil;
  return box;
}

/* An offscreen home for drawing and layout on GNUstep (never ordered
   front, so it takes no focus); nil on macOS, where views draw without
   a window. */
static NSWindow *TRInspectWindow(NSView *content, NSSize size)
{
#ifdef GNUSTEP
  NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, size.width, size.height)
                                              styleMask: NSBorderlessWindowMask
                                                backing: NSBackingStoreBuffered
                                                  defer: NO];
  [win setReleasedWhenClosed: NO];
  [win setContentView: content];
  return win;
#else
  (void)content; (void)size;
  return nil;
#endif
}

static void TRInspectDone(NSWindow *win)
{
  if (win == nil) return;
  [win setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
  [win close];
}

/* The viewport height at a width: the options' or the content's. */
static CGFloat TRInspectHeight(TRBoxView *box, CGFloat W, CGFloat height)
{
  if (height > 0) return height;
  [box tr_layoutInSize: TRSizeMake(W, NAN)];
  return ceil(box.node.layoutFrame.height);
}

/* Lays a freshly loaded box out at a width in trellis-render's order:
   height first, then a window of exactly that size (GNUstep, made by the
   caller), then the box's frame and a layout. A tree laid out at one size
   and then resized can keep stale sizes in nested scroll and grid
   content, so each width gets a fresh tree, as the tool gives it. */
static void TRInspectLayoutAt(TRBoxView *box, CGFloat W, CGFloat H)
{
  [box setFrame: NSMakeRect(0, 0, W, H)];
  [box layoutTrellis];
}

NSArray<TRLintFinding *> *TRLintFindingsForDocument(TRMarkupDocument *doc, NSArray<NSNumber *> *widths,
                                                    TRInspectOptions *options)
{
  NSMutableArray *out = [NSMutableArray array];
  if (options.tokensOnly)
    for (NSDictionary *f in TRTokensOnlyFindings(doc))
      [out addObject: [[TRLintFinding alloc] initWithDictionary: f]];
  if (options.roles)
    {
      for (NSDictionary *f in TRRolesFindings(doc))
        [out addObject: [[TRLintFinding alloc] initWithDictionary: f]];
      /* An app's own element or component named like a role shadows it. */
      for (NSString *n in options.registry.elementNames)
        if ([TRRoleElementNames() containsObject: n])
          [out addObject: [[TRLintFinding alloc] initWithDictionary: @{
            @"rule": @"role", @"severity": @"warning", @"path": @"", @"line": @0, @"column": @0,
            @"message": [NSString stringWithFormat: @"the registry's own <%@> shadows the role of that name; rename it, "
                                                     @"or drop it to get the theme's", n]}]];
    }
  for (NSNumber *wn in widths)
    {
      @autoreleasepool
        {
          NSError *err = nil;
          CGFloat W = [wn doubleValue];
          TRBoxView *box = TRInspectLoad(doc, options, &err);
          if (box == nil)
            {
              NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary: @{
                @"rule": TRRuleForLoadError(err), @"severity": @"error", @"path": @"",
                @"message": [err localizedDescription] ?: @"the document doesn't load"}];
              if (err.userInfo[TRMarkupErrorLineKey]) d[@"line"] = err.userInfo[TRMarkupErrorLineKey];
              [out addObject: [[TRLintFinding alloc] initWithDictionary: d]];
              return out;   /* the same at every width */
            }
          CGFloat H = TRInspectHeight(box, W, options.height);
          NSWindow *win = TRInspectWindow(box, NSMakeSize(W, H));
          TRInspectLayoutAt(box, W, H);
          for (NSDictionary *f in TRLintFrameTree(TRFrameTreeForView(box), W, H))
            {
              NSMutableDictionary *d = [f mutableCopy];
              d[@"width"] = wn;
              [out addObject: [[TRLintFinding alloc] initWithDictionary: d]];
            }
          TRInspectDone(win);
        }
    }
  return out;
}

/* ---- Snapshots ---- */

static NSError *TRSnapshotError(TRSnapshotErrorCode code, NSString *msg, NSError *under)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject: msg forKey: NSLocalizedDescriptionKey];
  if (under) info[NSUnderlyingErrorKey] = under;
  return [NSError errorWithDomain: TRSnapshotErrorDomain code: code userInfo: info];
}

@implementation TRSnapshot

+ (NSBitmapImageRep *)bitmapForView:(NSView *)view error:(NSError **)error
{
  NSWindow *temp = nil;
#ifdef GNUSTEP
  /* GNUstep draws only views in a window. */
  if ([view window] == nil)
    {
      if ([view superview] != nil)
        {
          if (error) *error = TRSnapshotError(TRSnapshotErrorNotDrawable,
            @"the view is in no window but has a superview: snapshot its window's view", nil);
          return nil;
        }
      NSRect f = [view frame];
      temp = TRInspectWindow(view, f.size);
      [view setFrame: NSMakeRect(0, 0, f.size.width, f.size.height)];
    }
  [view display];
#endif
  NSRect b = [view bounds];
  NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect: b];
  if (rep) [view cacheDisplayInRect: b toBitmapImageRep: rep];
  if (rep) rep = [self bitmapAtOnePixelPerPoint: rep size: b.size];
  if (temp)
    {
      NSRect f = [view frame];
      TRInspectDone(temp);
      [view setFrame: f];
    }
  if (rep == nil)
    {
      if (error) *error = TRSnapshotError(TRSnapshotErrorEncode, @"no bitmap for the view", nil);
      return nil;
    }
  /* Where the screen paints no background, show the window background
     (as a window on screen would), drawn under what's there. */
  NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext: ctx];
  void (^fill)(void) = ^{
    [[NSColor windowBackgroundColor] set];
#ifdef GNUSTEP
    NSRectFillUsingOperation(b, NSCompositeDestinationOver);
#else
    NSRectFillUsingOperation(b, NSCompositingOperationDestinationOver);
#endif
  };
#ifndef GNUSTEP
  [[view effectiveAppearance] performAsCurrentDrawingAppearance: fill];
#else
  fill();
#endif
  [NSGraphicsContext restoreGraphicsState];
  return rep;
}

+ (NSBitmapImageRep *)bitmapAtOnePixelPerPoint:(NSBitmapImageRep *)rep size:(NSSize)points
{
  NSInteger w = (NSInteger)ceil(points.width), h = (NSInteger)ceil(points.height);
  if (rep == nil || w <= 0 || h <= 0 || ([rep pixelsWide] == w && [rep pixelsHigh] == h)) return rep;
  NSBitmapImageRep *out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: w pixelsHigh: h
                                                               bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
#ifdef GNUSTEP
                                                              colorSpaceName: NSCalibratedRGBColorSpace
#else
                                                              colorSpaceName: NSDeviceRGBColorSpace
#endif
                                                                 bytesPerRow: 0 bitsPerPixel: 0];
  if (out == nil) return rep;
  [out setSize: NSMakeSize(w, h)];
  /* A whole scale (2x): each point is the mean of its k x k pixels. It
     depends on nothing outside the point, so a render captured in tiles
     (trellis-render) comes out the same bytes as a whole one. */
  NSInteger k = [rep pixelsWide] / w, spp = [rep samplesPerPixel];
  if (k >= 2 && [rep pixelsWide] == w * k && [rep pixelsHigh] == h * k && [rep bitsPerSample] == 8
      && ![rep isPlanar] && (spp == 3 || spp == 4) && [rep bitsPerPixel] == spp * 8)
    {
      const unsigned char *src = [rep bitmapData];
      unsigned char *dst = [out bitmapData];
      NSInteger sbr = [rep bytesPerRow], dbr = [out bytesPerRow], n = k * k;
      for (NSInteger y = 0; y < h; y++)
        for (NSInteger x = 0; x < w; x++)
          {
            NSUInteger sum[4] = { 0, 0, 0, 0 };
            for (NSInteger dy = 0; dy < k; dy++)
              {
                const unsigned char *p = src + (y * k + dy) * sbr + x * k * spp;
                for (NSInteger dx = 0; dx < k; dx++, p += spp)
                  for (NSInteger c = 0; c < spp; c++) sum[c] += p[c];
              }
            unsigned char *q = dst + y * dbr + x * 4;
            for (NSInteger c = 0; c < 3; c++) q[c] = (unsigned char)((sum[c] + n / 2) / n);
            q[3] = spp == 4 ? (unsigned char)((sum[3] + n / 2) / n) : 255;
          }
      return out;
    }
  /* A fractional scale (1.5x): each point is the mean of the pixels under
     it, weighted by how much of each it covers. Again nothing outside the
     point counts, so tiles that start on whole pixels (500 points at 1.5x)
     give the same bytes as a whole render; interpolated drawing read the
     pixels around each tile's edge, which a tile doesn't have
     (RENDERTILES at 1.5x). */
  CGFloat sx = (CGFloat)[rep pixelsWide] / w, sy = (CGFloat)[rep pixelsHigh] / h;
  if (sx > 1 && sy > 1 && [rep bitsPerSample] == 8 && ![rep isPlanar] && (spp == 3 || spp == 4)
      && [rep bitsPerPixel] == spp * 8)
    {
      const unsigned char *src = [rep bitmapData];
      unsigned char *dst = [out bitmapData];
      NSInteger sbr = [rep bytesPerRow], dbr = [out bytesPerRow];
      NSInteger pw = [rep pixelsWide], ph = [rep pixelsHigh];
      for (NSInteger y = 0; y < h; y++)
        {
          CGFloat y0 = y * sy, y1 = MIN((y + 1) * sy, (CGFloat)ph);
          for (NSInteger x = 0; x < w; x++)
            {
              CGFloat x0 = x * sx, x1 = MIN((x + 1) * sx, (CGFloat)pw);
              double sum[4] = { 0, 0, 0, 0 }, total = 0;
              for (NSInteger j = (NSInteger)floor(y0); j < (NSInteger)ceil(y1) && j < ph; j++)
                {
                  double wy = MIN(y1, (CGFloat)(j + 1)) - MAX(y0, (CGFloat)j);
                  if (wy <= 0) continue;
                  const unsigned char *row = src + j * sbr;
                  for (NSInteger i = (NSInteger)floor(x0); i < (NSInteger)ceil(x1) && i < pw; i++)
                    {
                      double wx = MIN(x1, (CGFloat)(i + 1)) - MAX(x0, (CGFloat)i);
                      if (wx <= 0) continue;
                      const unsigned char *p = row + i * spp;
                      double a = wx * wy;
                      for (NSInteger c = 0; c < spp; c++) sum[c] += p[c] * a;
                      total += a;
                    }
                }
              unsigned char *q = dst + y * dbr + x * 4;
              for (NSInteger c = 0; c < 3; c++) q[c] = total > 0 ? (unsigned char)MIN(255L, lround(sum[c] / total)) : 0;
              q[3] = spp == 4 ? (total > 0 ? (unsigned char)MIN(255L, lround(sum[3] / total)) : 0) : 255;
            }
        }
      return out;
    }
  NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: out];
  if (ctx == nil) return rep;
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext: ctx];
  [ctx setImageInterpolation: NSImageInterpolationHigh];
  [rep drawInRect: NSMakeRect(0, 0, w, h)];
  [NSGraphicsContext restoreGraphicsState];
  return out;
}

+ (NSData *)PNGForView:(NSView *)view error:(NSError **)error
{
  NSBitmapImageRep *rep = [self bitmapForView: view error: error];
  if (rep == nil) return nil;
  NSData *png = [rep representationUsingType: NSBitmapImageFileTypePNG properties: @{}];
  if (png == nil && error) *error = TRSnapshotError(TRSnapshotErrorEncode, @"PNG encoding failed", nil);
  return png;
}

+ (NSData *)PNGForDocument:(TRMarkupDocument *)doc width:(CGFloat)width
                appearance:(TRSnapshotAppearance)appearance options:(TRInspectOptions *)options
                     error:(NSError **)error
{
#ifdef GNUSTEP
  if (appearance != TRSnapshotAppearanceCurrent)
    {
      if (error) *error = TRSnapshotError(TRSnapshotErrorAppearanceUnavailable,
        @"GNUstep can't force light or dark for one snapshot: use TRSnapshotAppearanceCurrent", nil);
      return nil;
    }
#endif
  NSError *err = nil;
  TRBoxView *box = TRInspectLoad(doc, options, &err);
  if (box == nil)
    {
      if (error) *error = TRSnapshotError(TRSnapshotErrorLoad, [err localizedDescription] ?: @"the document doesn't load", err);
      return nil;
    }
#ifndef GNUSTEP
  if (appearance != TRSnapshotAppearanceCurrent)
    [box setAppearance: [NSAppearance appearanceNamed:
      appearance == TRSnapshotAppearanceDark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua]];
#endif
  CGFloat H = TRInspectHeight(box, width, options.height);
  NSWindow *win = TRInspectWindow(box, NSMakeSize(width, H));
  TRInspectLayoutAt(box, width, H);
  NSData *png = [self PNGForView: box error: error];
  TRInspectDone(win);
  return png;
}

@end
