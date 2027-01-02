/* TRLoader.m - builds views from .trellis layout files.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#if defined(GNUSTEP) && !defined(_GNU_SOURCE)
#define _GNU_SOURCE 1   /* dladdr's Dl_info (TRStockSegmentDrawing) */
#endif
#import "TRListSelection+Internal.h"
#import "TRLoader.h"
#import "TRScrollMirror+Internal.h"
#include "TRTrace.h"
#import "TRSplitView.h"
#import "TRVirtualBox.h"
#import "TRCanvasView.h"
#import "TRViewMeasure.h"
#import "TRAppKitCompat.h"
#import "TRBinding.h"
#import "TRRegion.h"
#import "TRTelemetry.h"
#import "TRIcon.h"
#import "TRTextArea.h"
#import "TRSwitch.h"
#import "TRValueControls.h"
#import "TRDatePicker+Internal.h"
#import "TRBackground.h"
#import "TRAsyncImage.h"
#import "TRTransformOverlay.h"
#import "TRRollingCell.h"
#import "TRPress.h"
#import "TRWrapButton.h"
#import "TRToggleButton.h"
#import "TRPopover+Internal.h"
#import "TRMarkup+Internal.h"
#import "TRBoxView+Internal.h"
#import "TRLayoutAction.h"
#import "TRSight.h"
#import "TRContextMenu+Internal.h"
#import "TRDrag+Internal.h"
#import "TRFocus.h"
#import "TRNode+Internal.h"
#import "TRTokenField.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"
#import "TRToast.h"
#import "TRDialog.h"
#import "TRPreview.h"
#import "TREditableLabel.h"
#import "TRSlider.h"
#import "TRTableView.h"
#import "TROutlineView.h"
#import "TRNavStack+Internal.h"
#import "TRTransition.h"
#import <objc/runtime.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
static BOOL TRIconRightToLeft(TRMarkupElement *e);
static int TRExplicitDirection(TRMarkupElement *e);
#ifndef _WIN32
#include <dlfcn.h>
#endif   /* on Windows, GNUstep's headers bring in <windows.h> */
#endif
#ifdef GNUSTEP
#import <GNUstepGUI/GSDisplayServer.h>
#endif
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

static NSError *TRLoadErrorV(TRMarkupDocument *doc, TRMarkupElement *e, NSString *kind, NSString *fmt, va_list ap)
{
  NSString *m = [[NSString alloc] initWithFormat: fmt arguments: ap];
  NSString *full = [NSString stringWithFormat: @"%@:%lu:%lu: %@", doc.name,
                     (unsigned long)e.line, (unsigned long)e.column, m];
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary: @{
    NSLocalizedDescriptionKey: full, TRMarkupErrorLineKey: @(e.line), TRMarkupErrorColumnKey: @(e.column)}];
  if (kind) info[TRMarkupErrorKindKey] = kind;
  return [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: info];
}

static NSError *TRLoadError(TRMarkupDocument *doc, TRMarkupElement *e, NSString *fmt, ...) NS_FORMAT_FUNCTION(3,4);
static NSError *TRLoadError(TRMarkupDocument *doc, TRMarkupElement *e, NSString *fmt, ...)
{
  va_list ap;
  va_start(ap, fmt);
  NSError *err = TRLoadErrorV(doc, e, nil, fmt, ap);
  va_end(ap);
  return err;
}

/* The same, tagged with what went wrong: element, outlet or action. */
static NSError *TRLoadErrorOfKind(TRMarkupDocument *doc, TRMarkupElement *e, NSString *kind, NSString *fmt, ...) NS_FORMAT_FUNCTION(4,5);
static NSError *TRLoadErrorOfKind(TRMarkupDocument *doc, TRMarkupElement *e, NSString *kind, NSString *fmt, ...)
{
  va_list ap;
  va_start(ap, fmt);
  NSError *err = TRLoadErrorV(doc, e, kind, fmt, ap);
  va_end(ap);
  return err;
}

/* The element each loaded view was built from (for file:line in lint),
   and the document whose rules styled it. */
/* They are in the view's TRNode: a box's own, or the one its box has for it.
   An association costs a view about 6.7 KB with libobjc2, the first one,
   whatever it holds. A view without a node (in no box) still has them as
   associations, and they move with it, in and out of a box. */
static char kTRSourceElementKey;
static char kTRSourceDocumentKey;
static BOOL gTRSourceToAdd;   /* the view being built goes into a box next (+viewToAddForElement:...) */
/* Its element until then: such a view gets no association. */
static struct { __unsafe_unretained NSView *view; __strong TRMarkupElement *element; } gTRSourceWaiting;

static TRNode *TRSourceNode(NSView *v)
{
  if ([v isKindOfClass: [TRBoxView class]]) return ((TRBoxView *)v).node;
  NSView *box = [v superview];
  return [box isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)box nodeForSubview: v] : nil;
}
static void TRSourceStopWaiting(void)
{
  NSView *v = gTRSourceWaiting.view;
  if (v != nil) objc_setAssociatedObject(v, &kTRSourceElementKey, gTRSourceWaiting.element, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  gTRSourceWaiting.view = nil;
  gTRSourceWaiting.element = nil;
}
TRMarkupElement *TRSourceElement(NSView *v)
{
  if (v == nil) return nil;
  TRNode *n = TRSourceNode(v);
  if (n != nil) return n->_sourceElement;
  if (v == gTRSourceWaiting.view) return gTRSourceWaiting.element;
  return objc_getAssociatedObject(v, &kTRSourceElementKey);
}
void TRSetSourceElement(NSView *v, TRMarkupElement *e)
{
  TRNode *n = TRSourceNode(v);
  if (n != nil) n->_sourceElement = e;
  else if (v == gTRSourceWaiting.view) gTRSourceWaiting.element = e;
  else objc_setAssociatedObject(v, &kTRSourceElementKey, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
static TRMarkupDocument *TRSourceDocument(NSView *v)
{
  if (v == nil) return nil;
  TRNode *n = TRSourceNode(v);
  return n != nil ? n->_sourceDocument : objc_getAssociatedObject(v, &kTRSourceDocumentKey);
}
static void TRSetSourceDocument(NSView *v, TRMarkupDocument *doc)
{
  TRNode *n = TRSourceNode(v);
  if (n != nil) n->_sourceDocument = doc;
  else objc_setAssociatedObject(v, &kTRSourceDocumentKey, doc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
/* A box got a node for a view that has no node of its own, or lets go of
   it (TRBoxView.m). */
void TRSourceJoinsNode(NSView *v, TRNode *n)
{
  if (v == gTRSourceWaiting.view)
    {
      n->_sourceElement = gTRSourceWaiting.element;
      n->_sourceDocument = nil;
      gTRSourceWaiting.view = nil;
      gTRSourceWaiting.element = nil;
      return;
    }
  n->_sourceElement = objc_getAssociatedObject(v, &kTRSourceElementKey);
  n->_sourceDocument = objc_getAssociatedObject(v, &kTRSourceDocumentKey);
  if (n->_sourceElement) objc_setAssociatedObject(v, &kTRSourceElementKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if (n->_sourceDocument) objc_setAssociatedObject(v, &kTRSourceDocumentKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void TRSourceLeavesNode(NSView *v, TRNode *n)
{
  TRMarkupElement *e = n->_sourceElement;
  TRMarkupDocument *doc = n->_sourceDocument;
  n->_sourceElement = nil;
  n->_sourceDocument = nil;
  if (e) objc_setAssociatedObject(v, &kTRSourceElementKey, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if (doc) objc_setAssociatedObject(v, &kTRSourceDocumentKey, doc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
NSUInteger TRSourceLineOfView(NSView *v)
{
  TRMarkupElement *e = TRSourceElement(v);
  return e ? e.line : 0;
}

static char kTRPendingLabelFor, kTRPendingLabelForElement;

/* Every view under root, scrolled content included. */
static void TRAllViews(NSView *v, NSMutableArray *out)
{
  [out addObject: v];
  if ([v isKindOfClass: [NSScrollView class]] && [(NSScrollView *)v documentView])
    TRAllViews([(NSScrollView *)v documentView], out);
  else
    for (NSView *s in [v subviews]) TRAllViews(s, out);
}

/* Links each label-for label to its control. */
static BOOL TRResolveLabelFor(NSView *root, TRMarkupDocument *doc, NSError **error)
{
  NSMutableArray *views = [NSMutableArray array];
  TRAllViews(root, views);
  NSMutableDictionary *byId = [NSMutableDictionary dictionary];
  for (NSView *v in views) if ([v identifier]) byId[[v identifier]] = v;
  for (NSView *v in views)
    {
      NSString *target = objc_getAssociatedObject(v, &kTRPendingLabelFor);
      if (target == nil) continue;
      TRMarkupElement *e = objc_getAssociatedObject(v, &kTRPendingLabelForElement);
      objc_setAssociatedObject(v, &kTRPendingLabelFor, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      objc_setAssociatedObject(v, &kTRPendingLabelForElement, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      NSView *control = byId[target];
      if (control == nil)
        {
          if (error) *error = TRLoadError(doc, e, @"label-for=\"%@\": no element with that id", target);
          return NO;
        }
      [control tr_setAccessibilityTitleView: v];
    }
  return YES;
}

/* Is the owner's <id> an outlet? Only an object property or an object ivar
   (<id> or _<id>) is. A -set<Id>: of some other kind (a method that does
   something else, or a scalar property) is a clash: handing it the view
   used to crash far from the cause. */
typedef NS_ENUM(NSInteger, TROutletMatch) {
  TROutletMatchNone = 0,
  TROutletMatchOutlet,
  TROutletMatchOtherSetter
};

static NSString *TROutletSetterName(NSString *ident)
{
  return [NSString stringWithFormat: @"set%@%@:", [[ident substringToIndex: 1] uppercaseString],
                                       [ident substringFromIndex: 1]];
}

static TROutletMatch TROutletMatchForOwner(id owner, NSString *ident)
{
  Class cls = [owner class];
  const char *name = [ident UTF8String];
  BOOL scalarSeen = NO;
  for (Class c = cls; c != Nil; c = class_getSuperclass(c))
    {
      objc_property_t p = class_getProperty(c, name);
      if (p != NULL)
        {
          const char *attrs = property_getAttributes(p);
          if (attrs != NULL && strncmp(attrs, "T@", 2) == 0) return TROutletMatchOutlet;
          scalarSeen = YES;
          break;
        }
    }
  if (!scalarSeen)
    {
      Ivar iv = class_getInstanceVariable(cls, name);
      if (iv == NULL) iv = class_getInstanceVariable(cls, [[@"_" stringByAppendingString: ident] UTF8String]);
      if (iv != NULL)
        {
          const char *t = ivar_getTypeEncoding(iv);
          if (t != NULL && t[0] == '@') return TROutletMatchOutlet;
          scalarSeen = YES;
        }
    }
  if (scalarSeen || [owner respondsToSelector: NSSelectorFromString(TROutletSetterName(ident))])
    return TROutletMatchOtherSetter;
  return TROutletMatchNone;
}

/* Views that belong to a document but live elsewhere (a window header's
   items, in the window's toolbar). */
/* -[NSView setGSThemeStyle:] (Adwaita, WinUITheme): declared here, called
   where the theme provides it. */
@protocol TRGSThemeStyle
- (void)setGSThemeStyle:(NSString *)style;
@end
@protocol TRGSThemeStyleGetter
- (NSString *)GSThemeStyle;
@end

@protocol TRAuxiliaryViews
- (NSArray *)trellisAuxiliaryViews;
@end

static NSArray *TRSubviewsAndAuxiliary(NSView *v)
{
  if ([v respondsToSelector: @selector(trellisAuxiliaryViews)])
    return [[v subviews] arrayByAddingObjectsFromArray: [(id<TRAuxiliaryViews>)v trellisAuxiliaryViews]];
  return [v subviews];
}

/* With what a pop-over and a preview show too, in windows of their own:
   for styling. (By id those are looked up in their contentBox.) */
static NSArray *TRSubviewsAndHosted(NSView *v)
{
  if ([v isKindOfClass: [TRPopover class]]) return [[v subviews] arrayByAddingObject: [(TRPopover *)v contentBox]];
  if ([v isKindOfClass: [TRPreview class]]) return [[v subviews] arrayByAddingObject: [(TRPreview *)v contentBox]];
  return [TRSubviewsAndAuxiliary(v) copy];
}

/* What a host does once the views it holds outside the tree have been
   styled again: puts back what it adds to their styles, and fits. */
@protocol TRHostsViews
- (void)tr_hostedViewsRestyled;
@end

/* The roles' props are Trellis's: the fallback pack's schema. */
void TRRolesInstallKindProvider(void);
void TRAttachConfirmation(NSButton *button, NSString *text, BOOL destructive);
static TRElementSchema *TRRoleSchema(void)
{
  static TRElementSchema *schema;
  if (schema == nil) schema = [[TRRolePack fallbackPack].registry schema];
  return schema;
}

static BOOL TRYes(NSString *v)
{
  return v && ([v isEqualToString: @"yes"] || [v isEqualToString: @"true"] || [v isEqualToString: @"on"]
               || [v isEqualToString: @"1"]);
}

/* A yes/no attribute, HTML-style: bare, its own name, yes, true, on or 1
   mean yes; no, false, off or 0 mean no. Returns NO for anything else. */
BOOL TRFlag(NSString *v, NSString *name, BOOL *on)
{
  if ([v isEqualToString: @"no"] || [v isEqualToString: @"false"] || [v isEqualToString: @"off"]
      || [v isEqualToString: @"0"])
    { *on = NO; return YES; }
  if ([v length] == 0 || TRYes(v) || [v isEqualToString: name]) { *on = YES; return YES; }
  return NO;
}

/* ------------------------------------------------------------------ */

@interface TRElementRegistry (TRComponentCopies)
/* TRElementRegistry.m: the body for one use, as if its markup had been
   expanded with the props and parsed. */
- (nullable TRMarkupDocument *)tr_documentForComponent:(NSString *)name props:(NSDictionary *)props error:(NSError **)error;
@end

@interface TRBoxView (TRGestureScroll)
- (BOOL)tr_hasGestureActions;
- (BOOL)tr_handleGestureScroll:(NSEvent *)event;
@end

/* A styled <scroll>'s background and border, drawn by a view under its
   clip view: AppKit doesn't ask an NSScrollView subclass to draw itself
   (layer-backed on macOS), and the clip view covers the inside anyway. */
@interface TRScrollChrome : NSView
{
@public
  __weak TRScrollBox *scroll;
}
@end

@interface TRScrollBox (TRChrome)
- (TRNode *)tr_styleNode;
@end

#ifdef GNUSTEP
/* libs-gui gives a popup's title its full width whatever the frame
   (NSMenuItemCell -titleRectForBounds:), so a narrowed popup's title ran
   under its arrow and was never cut: end the title before the arrow, and
   NSCell's own truncation adds the ellipsis. */
@interface TRPopUpButtonCell : NSPopUpButtonCell
@end
@implementation TRPopUpButtonCell
- (NSRect)titleRectForBounds:(NSRect)r
{
  NSRect t = [super titleRectForBounds: r];
  NSRect img = [self imageRectForBounds: r];
  /* Clear of the arrow image beside the title. With none (a theme that
     draws its own chevron passes the title's own frame: Adwaita), the
     title keeps its whole rect: 4px off the end cut a bold "System"
     that fit to "Syst...". */
  if (NSWidth(img) <= 0 || NSMinX(img) <= NSMinX(t)) return t;
  /* Wide enough for its widest title: nothing to cut. A theme may inset
     the title rect and draw from further left (Cromatica: a 34pt arrow, a
     title rect from 26, drawn from 12), so what is left of the rect before
     the arrow can be too little for a title that fits. The rect may be
     inset too (Cromatica draws a 129pt button in 126), so the button's own
     width says whether it is narrowed; the rect does where the cell isn't
     a button's own. */
  CGFloat width = NSWidth(r);
  NSView *v = [self controlView];
  if ([v isKindOfClass: [NSPopUpButton class]] && [(NSPopUpButton *)v cell] == self) width = MAX(width, NSWidth([v bounds]));
  if (width + 0.5 >= [self cellSize].width) return t;
  CGFloat maxX = NSMinX(img) - 4;
  if (NSMaxX(t) > maxX) t.size.width = MAX(0, maxX - NSMinX(t));
  return t;
}
@end
#endif

@implementation TRScrollChrome
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)dirty
{
  TRNode *n = [scroll tr_styleNode];
  if (n == nil) return;
  NSDictionary *d = n.style.otherDeclarations;
  CGFloat bw = [n layoutBorderForEdge: TREdgeTop];
  NSString *radius = d[@"border-radius"];
  TRBackground *back = [TRBackground of: d];
  NSString *bc = d[@"border-color"] ?: d[@"border-top-color"];
  NSRect r = [self bounds];
  CGFloat rad = MIN(MAX(0, [radius doubleValue]), MIN(NSWidth(r), NSHeight(r)) / 2);
  NSColor *fill = back.colour ? TRColorFromCSS(back.colour) : nil;
  NSBezierPath *shape = [NSBezierPath bezierPathWithRoundedRect: r xRadius: rad yRadius: rad];
  if (fill)
    {
      [fill set];
      [shape fill];
    }
  if (back.gradient) [back drawGradientInPath: shape rect: r flipped: [self isFlipped]];
  NSColor *stroke = bc ? TRColorFromCSS(bc) : nil;
  if (bw > 0 && stroke)
    {
      NSRect in = NSInsetRect(r, bw / 2, bw / 2);
      CGFloat ir = MAX(0, rad - bw / 2);
      NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect: in xRadius: ir yRadius: ir];
      [p setLineWidth: bw];
      [stroke set];
      [p stroke];
    }
}
@end

#ifdef GNUSTEP
@implementation TRClipView
- (NSPoint)constrainScrollPoint:(NSPoint)p
{
  NSView *doc = [self documentView];
  if (doc == nil) return [super constrainScrollPoint: p];
  NSRect df = [doc frame], b = [self bounds];
  if (NSWidth(df) <= NSWidth(b)) p.x = NSMinX(df);
  else p.x = MAX(NSMinX(df), MIN(p.x, NSMaxX(df) - NSWidth(b)));
  if (NSHeight(df) <= NSHeight(b)) p.y = NSMinY(df);
  else p.y = MAX(NSMinY(df), MIN(p.y, NSMaxY(df) - NSHeight(b)));
  NSSize k = [self convertSize: NSMakeSize(1, 1) toView: nil];
  CGFloat kx = fabs(k.width) > 0 ? fabs(k.width) : 1, ky = fabs(k.height) > 0 ? fabs(k.height) : 1;
  p.x = NSMinX(df) + round((p.x - NSMinX(df)) * kx) / kx;
  p.y = NSMinY(df) + round((p.y - NSMinY(df)) * ky) / ky;
  return p;
}
@end

@implementation TRScroller
- (BOOL)isOpaque
{
  NSSize k = [self convertSize: NSMakeSize(1, 1) toView: nil];
  if (fabs(fabs(k.width) - round(fabs(k.width))) > 0.001 || fabs(fabs(k.height) - round(fabs(k.height))) > 0.001)
    return NO;
  return [super isOpaque];
}
@end
#endif

NSString *const TRScrollBoxFollowingDidChangeNotification = @"TRScrollBoxFollowingDidChangeNotification";

#ifdef GNUSTEP
@interface TRRearmTimer : NSObject   /* TRBoxView.m */
- (void)fireAfter:(NSTimeInterval)delay;
- (void)stop;
- (BOOL)armed;
@end
TRRearmTimer *TRRearmTimerMake(id target, SEL action, NSArray *modes);
#endif

@implementation TRScrollBox
{
  TRBoxView *_box;
  int _overlay;            /* -1 not known yet, 0 legacy, 1 overlay scrollers */
  BOOL _inSetFrame;        /* -setFrame: running (Cocoa calls -setFrameSize: from it) */
  BOOL _layingOut;         /* -layoutContent running */
  BOOL _horizontal;        /* scrollsHorizontally */
  BOOL _boxAsked;          /* -layoutContent called for the content box's own layout */
  BOOL _autohide;          /* GNUstep: -autohidesScrollers, which Trellis does itself */
  TRScrollChrome *_chrome; /* its border and background, when styled */
  BOOL _follows;           /* followsEnd */
  BOOL _following;         /* at the end and staying there (only scrolls not ours change it) */
  BOOL _ownScroll;         /* a scroll Trellis makes, or a resize: not the user's */
  CGFloat _fitHeight;      /* content height last measured for a fitting scroll (-1 none) */
#ifdef GNUSTEP
  /* Whether an auto-hiding legacy scroller was needed, and what for. */
  struct { BOOL known, shown; CGFloat full, room, height; NSUInteger around; uint32_t changes; } _auto;
  TRRearmTimer *_autoCheck;   /* armed: the last layouts took the answer from one before them */
#endif
}

/* border and border-radius on a <scroll> (aimanager-next's note boxes):
   its style is its node's in the box around it. The scroll draws its
   background and border itself, and the clip view and scrollers sit
   inside the border and padding, as a box's content does. The content
   isn't clipped to the radius: padding of a third of it keeps square
   content inside the curve. */
- (TRNode *)tr_styleNode
{
  NSView *sv = [self superview];
  return [sv isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sv nodeForSubview: self] : nil;
}

static CGFloat TRScrollInset(TRNode *n, TREdge e)
{
  return n ? MAX(0, [n layoutBorderForEdge: e] + [n layoutPaddingForEdge: e]) : 0;
}

/* Inner edges in the scroll view's own coordinates. */
- (void)tr_insetsLeft:(CGFloat *)l right:(CGFloat *)r low:(CGFloat *)lo high:(CGFloat *)hi
{
  TRNode *n = [self tr_styleNode];
  *l = TRScrollInset(n, TREdgeLeft);
  *r = TRScrollInset(n, TREdgeRight);
  CGFloat t = TRScrollInset(n, TREdgeTop), b = TRScrollInset(n, TREdgeBottom);
  *lo = [self isFlipped] ? t : b;
  *hi = [self isFlipped] ? b : t;
}

/* The clip view and scrollers, tiled over the whole view, moved inside
   the insets: an edge in the near half moves in by the near inset, one in
   the far half by the far one (a scroller keeps its width). -contentSize
   is the clip view's size, so the content is laid out to fit inside. */
- (void)tile
{
  [self tr_tileParts];
  TRSnapClipViewToDevicePixels(self);
}

- (void)tr_tileParts
{
  [super tile];
  TRMirrorScrollPartsIfRightToLeft(self);
  /* The chrome under everything, over the whole view, when the style
     has a border or a radius to draw. */
  TRNode *sn = [self tr_styleNode];
  BOOL styled = sn != nil && ([sn layoutBorderForEdge: TREdgeTop] > 0 || sn.style.otherDeclarations[@"border-radius"] != nil
                               || [TRBackground of: sn.style.otherDeclarations].gradient != nil);
  if (styled && _chrome == nil)
    {
      _chrome = [[TRScrollChrome alloc] initWithFrame: [self bounds]];
      _chrome->scroll = self;
    }
  if (_chrome != nil)
    {
      if (styled && [[self subviews] firstObject] != _chrome)
        [self addSubview: _chrome positioned: NSWindowBelow relativeTo: nil];
      else if (!styled && [_chrome superview] != nil)
        [_chrome removeFromSuperview];
      [_chrome setFrame: [self bounds]];
      [_chrome setNeedsDisplay: YES];
    }
  CGFloat l, r, lo, hi;
  [self tr_insetsLeft: &l right: &r low: &lo high: &hi];
  if (l <= 0 && r <= 0 && lo <= 0 && hi <= 0) return;
  NSRect b = [self bounds];
  CGFloat W = NSWidth(b), H = NSHeight(b);
  NSArray *parts = @[ [self contentView] ?: [NSNull null], [self verticalScroller] ?: [NSNull null],
                      [self horizontalScroller] ?: [NSNull null] ];
  for (id p in parts)
    {
      if (p == [NSNull null] || [(NSView *)p superview] != self) continue;
      NSRect f = [(NSView *)p frame];
      CGFloat x0 = NSMinX(f) - NSMinX(b), x1 = NSMaxX(f) - NSMinX(b);
      CGFloat y0 = NSMinY(f) - NSMinY(b), y1 = NSMaxY(f) - NSMinY(b);
      x0 += x0 <= W / 2 ? l : -r;
      x1 += x1 <= W / 2 ? l : -r;
      y0 += y0 <= H / 2 ? lo : -hi;
      y1 += y1 <= H / 2 ? lo : -hi;
      [(NSView *)p setFrame: NSMakeRect(NSMinX(b) + x0, NSMinY(b) + y0, MAX(0, x1 - x0), MAX(0, y1 - y0))];
    }
}


/* Also while a subclass's -layoutContent runs after [super layoutContent]
   (Workforce resizes its content box there): that resize asks for a
   layout, which must lay the box out, not call the subclass again. */
- (BOOL)trellisLayingOutContent { return _layingOut || _boxAsked; }

- (BOOL)scrollsHorizontally { return _horizontal; }

- (void)setScrollsHorizontally:(BOOL)on
{
  if (on == _horizontal) return;
  _horizontal = on;
  if (!on) [self setHasHorizontalScroller: NO];
  [self layoutContent];
}

#ifdef GNUSTEP
/* Trellis shows and hides the scroller itself (-layoutContentNow), so
   gnustep-gui's own autohiding stays off. In gnustep-gui 0.32 it also
   weighs a horizontal scroller nobody asked for: with content right at
   the fit line, showing the vertical scroller narrowed the clip view, a
   horizontal one came, then went, and -tile and -reflectScrolledClipView:
   recursed until the stack overflowed (AIManager's ask view). */
- (void)setAutohidesScrollers:(BOOL)flag
{
  [super setAutohidesScrollers: NO];
  if (flag == _autohide) return;
  _autohide = flag;
  if ([self window] != nil) [self layoutContent];
}

- (BOOL)autohidesScrollers { return _autohide; }
#endif

- (void)trellisLayoutContentForBox
{
  _boxAsked = YES;
  [self layoutContent];
  _boxAsked = NO;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _overlay = -1;
      _fitHeight = -1;
      _box = [TRBoxView boxWithStyle: @"flex-direction: column"];
      [self setHasVerticalScroller: YES];
      [self setHasHorizontalScroller: NO];
      [self setBorderType: NSNoBorder];
      [self setDrawsBackground: NO];
#ifdef GNUSTEP
      TRUsePixelClipView(self);
#endif
      [self setDocumentView: _box];
#ifdef GNUSTEP
      /* -[NSScrollView setFrame:] autoresizes the clip view and scrollers
         before it tiles them; shrinking below the scroller's width, that
         pass alone gives the clip view a negative width (a warning each
         time, and -tile gives up on too small a size). -tile places them
         after every frame change anyway (gnustep-trellis #3; found by
         trellis-conformance in gnustep-gui's source). */
      [self setAutoresizesSubviews: NO];
#endif
    }
  return self;
}

- (TRBoxView *)contentBox
{
  return _box;
}

/* A box around this scroll view with gesture actions (TRGesture.h) gets
   the scrolls this one doesn't take: a zoom, or a pan along an axis this
   one doesn't scroll. */
- (void)scrollWheel:(NSEvent *)event
{
  for (NSView *a = [self superview]; a != nil; a = [a superview])
    {
      if (![a isKindOfClass: [TRBoxView class]]) continue;
      TRBoxView *b = (TRBoxView *)a;
      if (![b tr_hasGestureActions]) continue;
      BOOL zoom = ([event modifierFlags] & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) != 0;
      BOOL free = b.gestureAxis == TRGestureAxisHorizontal ? ![self hasHorizontalScroller] : ![self hasVerticalScroller];
      if ((zoom || free) && [b tr_handleGestureScroll: event]) return;
      break;
    }
  [super scrollWheel: event];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  if (gTRSights && [self window] != nil) TRSightMoved(self);   /* nothing is in sight before that */
}

- (void)layoutContent
{
  _layingOut = YES;
  [self layoutContentNow];
  [self tr_keepEnd];
  _layingOut = NO;
  if (gTRScrollActions) TRScrollActionMoved(self);
}

/* Follow the end: how far the visible part is from it, and back to it. */
- (CGFloat)tr_distanceFromEnd
{
  NSView *doc = [self documentView];
  NSRect vis = [self documentVisibleRect];
  return [doc isFlipped] ? NSHeight([doc frame]) - NSMaxY(vis) : NSMinY(vis);
}

- (void)tr_keepEnd
{
  if (!_follows || !_following) return;
  NSClipView *cv = [self contentView];
  NSView *doc = [self documentView];
  if (cv == nil || doc == nil) return;
  NSPoint p = [cv bounds].origin;
  p.y = [doc isFlipped] ? MAX(0, NSHeight([doc frame]) - NSHeight([cv bounds])) : 0;
  if (fabs(p.y - [cv bounds].origin.y) < 0.25) return;
  BOOL was = _ownScroll;
  _ownScroll = YES;
  [cv scrollToPoint: p];   /* p.y is already in range: 0 to content less viewport */
  [self reflectScrolledClipView: cv];
  _ownScroll = was;
}

- (void)tr_setFollowing:(BOOL)on
{
  if (on == _following) return;
  _following = on;
  if (_follows)
    [[NSNotificationCenter defaultCenter] postNotificationName: TRScrollBoxFollowingDidChangeNotification object: self];
}

/* Every scroll of the clip view comes here: the ones Trellis makes
   (layout, the clamp when content shrinks, a resize) leave following as
   it is; any other (the user, the app) sets it from where it ends up. */
- (void)reflectScrolledClipView:(NSClipView *)cv
{
  [super reflectScrolledClipView: cv];
  if (gTRScrollActions && !_layingOut) TRScrollActionMoved(self);
  if (!_follows || _ownScroll || _layingOut || _inSetFrame || cv != [self contentView]) return;
  [self tr_setFollowing: [self tr_distanceFromEnd] <= 24];
}

- (BOOL)followsEnd { return _follows; }
- (void)setFollowsEnd:(BOOL)on
{
  if (on == _follows) return;
  _follows = on;
  _following = on;
  if (on) [self tr_keepEnd];
}

- (BOOL)atEnd { return _follows ? _following : [self tr_distanceFromEnd] <= 24; }

- (void)scrollToEnd
{
  if (_follows) [self tr_setFollowing: YES];
  BOOL f = _follows, was = _following;
  _follows = YES; _following = YES;
  [self tr_keepEnd];
  _follows = f; _following = f ? YES : was;
}

#ifdef GNUSTEP
/* The widths of the boxes from here out, as one number: what container
   queries in a scroll's content can see besides the content itself. */
static NSUInteger TRContainerWidths(TRNode *n)
{
  NSUInteger h = 5381;
  for (; n != nil; n = n.parent ?: n.containerQueryParent)
    h = (h * 33) ^ (NSUInteger)llround(n.layoutFrame.width * 64);
  return h;
}
#endif

#ifdef GNUSTEP
/* The resizing stopped: whether the scroller is needed, in full. */
- (void)tr_checkAutoScroller
{
  if (!_auto.known) return;
  [_autoCheck stop];
  _auto.known = NO;
  [self layoutContent];
}
- (void)viewDidEndLiveResize
{
  [super viewDidEndLiveResize];
  if ([_autoCheck armed]) [self tr_checkAutoScroller];
}
#endif

- (void)layoutContentNow
{
  /* Container queries in the content test the container outside the
     scroller (the content box is a separate Trellis root). */
  NSView *sv = [self superview];
  if ([sv isKindOfClass: [TRBoxView class]])
    _box.node.containerQueryParent = [(TRBoxView *)sv nodeForSubview: self];
  NSSize cs = [self contentSize];
#ifdef GNUSTEP
  /* A theme with overlay scrollers (Adwaita) gives the content the full
     width and draws the scroller over it. The style is read once, while
     the scroller is still on: a scroll view without one always has the
     full width. Legacy scrollers keep their column and stay on (turning
     them off would change the content width). Not before the scroll has
     room: its content is 0 x 0 while its frame has no height (a view that
     lays out before it has a frame), which isn't a column's doing. */
  CGFloat insL, insR, insLo, insHi;
  [self tr_insetsLeft: &insL right: &insR low: &insLo high: &insHi];
  if (_overlay < 0 && [self hasVerticalScroller] && [self frame].size.width > 0 && cs.width > 0 && cs.height > 0)
    _overlay = fabs(cs.width + insL + insR - [self frame].size.width) < 0.5 ? 1 : 0;
#endif
  /* A scroll view narrower than a legacy scroller: GNUstep's content
     size goes negative where AppKit's stops at 0 (gnustep-trellis #3). */
  cs.width = MAX(0, cs.width);
  cs.height = MAX(0, cs.height);
#ifdef GNUSTEP
  /* The auto-hiding case below lays the content out itself. */
  BOOL autoLegacy = _overlay == 0 && [self autohidesScrollers];
  if (!autoLegacy)
#endif
  [_box tr_layoutInSize: TRSizeMake(cs.width, NAN) direction: [_box inheritedLayoutDirection]];
#ifdef GNUSTEP
  /* Overlay scrollers: like AppKit's overlay style, have one only when
     there is something to scroll. -autohidesScrollers isn't enough: the
     theme still draws its inner border beside a hidden scroller, a line
     over the content's right edge. The content width doesn't change. */
  if (_overlay == 1)
    {
      BOOL needs = ceil(_box.node.layoutFrame.height) > cs.height + 0.5;
      if (needs != [self hasVerticalScroller])
        {
          CGFloat w = cs.width;
          [self setHasVerticalScroller: needs];
          cs = [self contentSize];
          cs.width = MAX(0, cs.width);
          cs.height = MAX(0, cs.height);
          if (fabs(cs.width - w) > 0.5)   /* not overlay after all: lay out again */
            [_box tr_layoutInSize: TRSizeMake(cs.width, NAN) direction: [_box inheritedLayoutDirection]];
        }
    }
  /* Legacy scrollers that auto-hide (a <page>): a scroller, and its column,
     only when the content, laid out at the full width, doesn't fit;
     GNUstep's own autohide left the column taken. That takes a layout at
     each width, and a resize step comes here twice: the answer stands
     while the content is as it was, in the same room. */
  else if (autoLegacy)
    {
      CGFloat full = MAX(0, NSWidth([self frame]) - insL - insR);
      CGFloat room = NSHeight([self frame]) - insLo - insHi;
      NSUInteger around = TRContainerWidths(_box.node.containerQueryParent);
      BOOL same = _auto.known && _auto.changes == TRNodeChangeCount(_box.node) && _auto.shown == [self hasVerticalScroller]
        && _auto.full == full && _auto.room == room && _auto.around == around;
      /* While it's being resized, content that was far from fitting still
         is: laid out beside its scroller only, and looked at again once
         the resizing stops. Not when that layout says otherwise. */
      BOOL skipped = NO;
      if (!same && _auto.known && _auto.shown && [self hasVerticalScroller] && _auto.height >= 2 * room
          && _auto.changes == TRNodeChangeCount(_box.node))
        {
          [_box tr_layoutInSize: TRSizeMake(cs.width, NAN) direction: [_box inheritedLayoutDirection]];
          skipped = _box.node.layoutFrame.height >= 2 * room;
        }
      if (skipped)
        {
          if (_autoCheck == nil)
            _autoCheck = TRRearmTimerMake(self, @selector(tr_checkAutoScroller),
                                          @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]);
          [_autoCheck fireAfter: 0.25];
        }
      else if (!same)
        {
          [_autoCheck stop];
          [_box tr_layoutInSize: TRSizeMake(full, NAN) direction: [_box inheritedLayoutDirection]];
          CGFloat height = _box.node.layoutFrame.height;
          BOOL needs = ceil(height) > room + 0.5;
          if (needs != [self hasVerticalScroller]) [self setHasVerticalScroller: needs];
          cs = [self contentSize];
          cs.width = MAX(0, cs.width);
          cs.height = MAX(0, cs.height);
          _auto.known = YES;
          _auto.shown = needs;
          _auto.full = full;
          _auto.room = room;
          _auto.around = around;
          _auto.height = height;
        }
      if (!skipped && (same || fabs(cs.width - full) > 0.5))
        [_box tr_layoutInSize: TRSizeMake(cs.width, NAN) direction: [_box inheritedLayoutDirection]];
      _auto.changes = TRNodeChangeCount(_box.node);
    }
#endif
  /* Sideways scrolling: as wide as the content's max-content width, or
     the viewport. The horizontal scroller shows only when needed; a
     legacy one takes height, so the height is read after it. The content
     is never laid out at the viewport's width first, so the scroll
     position stays (Workforce's org chart lost it that way). */
  CGFloat width = cs.width;
  if (_horizontal)
    {
      [_box tr_layoutInSize: TRSizeMake(NAN, NAN) direction: [_box inheritedLayoutDirection]];
      CGFloat want = ceil(_box.node.layoutFrame.width);
      BOOL needs = want > cs.width + 0.5;
      if (needs != [self hasHorizontalScroller])
        {
          [self setHasHorizontalScroller: needs];
          cs.height = MAX(0, [self contentSize].height);
        }
      width = MAX(cs.width, want);
      [_box tr_layoutInSize: TRSizeMake(width, NAN) direction: [_box inheritedLayoutDirection]];
    }
  CGFloat h = MAX(ceil(_box.node.layoutFrame.height), cs.height);
  /* A scroll sized by its content (-tr_contentSizeForWidth:): when the
     content's height changes (a <textarea> gains a line), the box around
     the scroll measures it again. */
  TRNode *sn = [self tr_styleNode];
  if (sn.measureBlock != nil && _fitHeight >= 0
      && fabs(ceil(_box.node.layoutFrame.height) - _fitHeight) > 0.5)
    {
      _fitHeight = ceil(_box.node.layoutFrame.height);
      [sn markDirty];
      [(TRBoxView *)sv setNeedsTrellisLayout];
    }
  /* The box lays itself out when its size changes (-setFrame:); lay out
     here only when it didn't, so a resize isn't laid out twice. */
  NSSize old = [_box frame].size;
  [_box setFrame: NSMakeRect(0, 0, width, h)];
  if (NSEqualSizes(old, [_box frame].size)) [_box layoutTrellis];
}

/* The size of a scroll whose height is its content's (auto height and a
   max-height; the box around it measures it with this): the content laid
   out at the width it would have, less a legacy scroller's column, and
   that content's height. The box clamps it by min-height and max-height,
   and the scroll scrolls past max-height. */
- (TRSize)tr_contentSizeForWidth:(TRFloat)w
{
  CGFloat reserve = 0;
  if (_overlay != 1 && [self hasVerticalScroller] && NSWidth([self frame]) > 0)
    {
      CGFloat l, r, lo, hi;
      [self tr_insetsLeft: &l right: &r low: &lo high: &hi];
      reserve = MAX(0, NSWidth([self frame]) - l - r - [self contentSize].width);
    }
  TRFloat cw = isnan(w) ? TRUndefined : MAX(0, w - reserve);
  [_box tr_layoutInSize: TRSizeMake(cw, TRUndefined) direction: [_box inheritedLayoutDirection]];
  TRRect f = _box.node.layoutFrame;
  _fitHeight = ceil(f.height);
  return TRSizeMake(isnan(w) ? ceil(f.width) + reserve : w, _fitHeight);
}

/* GNUstep's -setFrame: does not go through -setFrameSize:, so both; on
   Cocoa it does, and the outer -setFrame: lays out once. */
- (void)setFrameSize:(NSSize)size
{
  BOOL was = _ownScroll;
  _ownScroll = YES;   /* the clip view resized and clamped: not a scroll of the user's */
  [super setFrameSize: size];
  _ownScroll = was;
  if (!_inSetFrame) [self layoutContent];
}

- (void)setFrame:(NSRect)frame
{
  BOOL outer = !_inSetFrame;
  _inSetFrame = YES;
  [super setFrame: frame];
  if (!outer) return;
  _inSetFrame = NO;
  [self layoutContent];
}

@end

/* ------------------------------------------------------------------ */

void TRSetPressedFromView(NSView *v, BOOL pressed);   /* TRBoxView.m */

/* A :hover / :active rule (a "(-tr-state: hover|pressed)" condition) on a
   box: the box tracks the pointer to set it. :focus and :focus-within, on
   any view: TRFocus.m does. */
static void TRTrackStatesForCondition(NSView *v, NSString *condition)
{
  if ([condition rangeOfString: @"-tr-state: focus"].location != NSNotFound) TRFocusTrack(v);
  if (![v isKindOfClass: [TRBoxView class]] || condition == nil) return;
  if ([condition rangeOfString: @"-tr-state: hover"].location != NSNotFound
      || [condition rangeOfString: @"-tr-state: pressed"].location != NSNotFound)
    [(TRBoxView *)v tr_setTracksInteractionStates: YES];
}
static NSString *TRResolveVars(NSString *s, TRMarkupDocument *doc, TRMarkupElement *e);

/* A pack's hover and pressed kinds for a role root ("nav-item hover"):
   "(-tr-state: X)" conditions, and the box tracks the states. */
static void TRRegisterStateKinds(TRBoxView *root, NSString *role, TRMarkupDocument *doc, TRMarkupElement *e)
{
  BOOL any = NO;
  for (NSString *state in @[ @"hover", @"pressed" ])
    {
      NSString *css = TRResolveVars(TRKindCSS(role, state), doc, e);
      if ([css length] == 0) continue;
      NSError *err = nil;
      if ([root addConditionalStyle: css when: [NSString stringWithFormat: @"(-tr-state: %@)", state] error: &err]) any = YES;
      else NSLog(@"Trellis: a pack's %@ %@ kind doesn't parse: %@", role, state, [err localizedDescription]);
    }
  if (any) [root tr_setTracksInteractionStates: YES];
}

#ifndef GNUSTEP
/* Cocoa delivers the activating click, and a press before its release:
   nothing for the GNUstep repairs below to do (TRActionBar's -mouseDown: asks). */
BOOL TRAppJustActivated(void) { return NO; }
BOOL TRPressAlreadyReleased(NSEvent *down) { (void)down; return NO; }
void TRConsumeLooseRelease(void) {}
#endif

#ifdef GNUSTEP
/* The click that activates the app (into one of its windows from
   another app) doesn't press a button: the press reached the button while
   the app activated, the release was handled during the activation, and
   the button's tracking loop was left waiting, stuck pressed, until the
   next click (cardtable, under GNOME Shell; Dan clicking into Card Table
   from another app). NSWindow activates the app inside the mouse-down,
   before it asks -acceptsFirstMouse:, so that click is the one within
   moments of NSApplicationDidBecomeActive. Any other click into a window
   that isn't key goes through, as stock GNUstep's buttons take it:
   switching between an app's own windows (a compose window's Send, a
   title-bar close under Gumdrop) is one click, not two (Dan, Mail). A
   panel that becomes key only when needed keeps click-through always. */
BOOL TRAppJustActivated(void);
static IMP gTRButtonFirstMouse;
static BOOL TRButtonAcceptsFirstMouse(id self, SEL _cmd, NSEvent *event)
{
  NSWindow *w = [(NSView *)self window];
  BOOL keyOnlyIfNeeded = [w isKindOfClass: [NSPanel class]] && [(NSPanel *)w becomesKeyOnlyIfNeeded];
  (void)keyOnlyIfNeeded;   /* every click goes through now: see TRButtonMouseDown */
  return ((BOOL (*)(id, SEL, NSEvent *))gTRButtonFirstMouse)(self, _cmd, event);
}

/* The same click when the window was already key but the app wasn't
   active (GNOME Shell focuses the window on the click, then sends it):
   NSWindow activates the app inside the mouse-down, the release is
   handled there, and the button's tracking loop waited for it (stuck
   pressed until the next click; cardtable). A press that arrives as the
   app becomes active is the activating click: ignored. */
static NSTimeInterval gTRAppActivatedAt;
static NSTimeInterval gTRAppResignedAt;   /* the app last lost the focus */

@interface TRActivationWatcher : NSObject
@end
@implementation TRActivationWatcher
- (void)becameActive:(NSNotification *)n { gTRAppActivatedAt = [NSDate timeIntervalSinceReferenceDate]; }
- (void)resignedActive:(NSNotification *)n { gTRAppResignedAt = [NSDate timeIntervalSinceReferenceDate]; }
@end

/* A release that came before its press. Under GNOME Shell (mutter's
   click-to-focus grab replaying the press), the first click after a
   window maps arrives as mouse-up then mouse-down, with one timestamp
   (cardtable's event log): a control then tracked a press whose release
   had gone, and sat pressed until the next click. Every left mouse-up and
   mouse-down going through -[NSApplication sendEvent:] is noted; a press
   right after an unmatched release at the same time and place is a click
   that already ended. */
static struct { BOOL pending; NSTimeInterval ts; NSPoint loc; NSInteger win; } gTRLooseUp;
/* A release that belongs to an activating click already decided by the
   pointer's state: swallowed when it arrives (see TRActivatingClick), in
   that window, within a second. Set only when no release had been seen:
   the first click in a window that has just mapped can come as release
   then press under GNOME Shell, and that release must still count. */
static struct { BOOL armed; NSInteger win; NSTimeInterval until; } gTRSwallowRelease;
static IMP gTRAppSendEvent;
/* Ctrl+Left/Right move by word in text, Shift extending the selection,
   and Ctrl+Home/End go to the ends, as in GTK (Daniel: "I can't use
   ctrl-arrow to select a single word"). GNUstep's default bindings put
   words on Alt and lines on Control, and a Ctrl key mapped to Command
   (as Daniel's is) has no binding at all: either modifier counts here.
   Cocoa keeps its own (Option for words, Command for lines). */
SEL TRTextWordCommand(NSEvent *e)
{
#ifdef GNUSTEP
  if ([e type] != NSEventTypeKeyDown) return NULL;
  NSEventModifierFlags m = [e modifierFlags];
  if (!(m & (NSEventModifierFlagControl | NSEventModifierFlagCommand)) || (m & NSEventModifierFlagOption)) return NULL;
  NSString *chars = [e charactersIgnoringModifiers];
  if ([chars length] != 1) return NULL;
  BOOL shift = (m & NSEventModifierFlagShift) != 0;
  switch ([chars characterAtIndex: 0])
    {
      case NSLeftArrowFunctionKey:
        return shift ? @selector(moveWordBackwardAndModifySelection:) : @selector(moveWordBackward:);
      case NSRightArrowFunctionKey:
        return shift ? @selector(moveWordForwardAndModifySelection:) : @selector(moveWordForward:);
      case NSHomeFunctionKey:
        return shift ? @selector(moveToBeginningOfDocumentAndModifySelection:) : @selector(moveToBeginningOfDocument:);
      case NSEndFunctionKey:
        return shift ? @selector(moveToEndOfDocumentAndModifySelection:) : @selector(moveToEndOfDocument:);
      default: break;
    }
#else
  (void)e;
#endif
  return NULL;
}

/* The text view a word key goes to: the first responder of the event's
   window, if it's text that shows a caret or selection. */
static BOOL TRTextTakesWordKey(NSEvent *e)
{
  SEL cmd = TRTextWordCommand(e);
  if (cmd == NULL) return NO;
  NSWindow *w = [e window] ?: [NSApp keyWindow];
  NSResponder *fr = [w firstResponder];
  if (![fr isKindOfClass: [NSTextView class]] || ![(NSTextView *)fr isSelectable]) return NO;
  /* A view that handles the key in its own -keyDown: asks for it first
     (aimanager's chat box: Ctrl+Home in an empty box scrolls the chat). */
  if ([fr respondsToSelector: @selector(tr_wantsKeyDownFirst:)] && [(id)fr tr_wantsKeyDownFirst: e]) return NO;
  id owner = [(NSTextView *)fr isFieldEditor] ? [(NSTextView *)fr delegate] : nil;
  if ([owner respondsToSelector: @selector(tr_wantsKeyDownFirst:)] && [owner tr_wantsKeyDownFirst: e]) return NO;
  [(NSTextView *)fr doCommandBySelector: cmd];
  return YES;
}

@interface TRBoxView (TRActionRow)
- (BOOL)tr_isActionRow;
@end

/* Return and Enter on a row with the keyboard (a <list-row> with action= or
   open-action=) go to the row. GNUstep offers every key to the window's
   key equivalents first, and its default button took them. */
static BOOL TRRowTakesReturn(NSEvent *e)
{
  NSString *c = [e charactersIgnoringModifiers];
  if (![c isEqualToString: @"\r"] && ![c isEqualToString: @"\x03"]) return NO;
  if ([e modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption)) return NO;
  NSWindow *w = [NSApp windowWithWindowNumber: [e windowNumber]] ?: [NSApp keyWindow];
  id fr = [w firstResponder];
  if (![fr isKindOfClass: [TRBoxView class]] || ![(TRBoxView *)fr tr_isActionRow]) return NO;
  [w sendEvent: e];
  return YES;
}

static void TRAppSendEvent(id self, SEL _cmd, NSEvent *e)
{
  NSEventType t = [e type];
  /* Escape and Return while a label edits in place: to it, before any
     button's key equivalent (cardtable's "Close (Esc)"). */
  if (t == NSEventTypeKeyDown && TREditableLabelTakesKey(e)) return;
  if (t == NSEventTypeKeyDown && TRTextTakesWordKey(e)) return;
  if (t == NSEventTypeKeyDown && TRRowTakesReturn(e)) return;
  if (t == NSEventTypeLeftMouseDown) gTRSwallowRelease.armed = NO;
  if (t == NSEventTypeLeftMouseUp && gTRSwallowRelease.armed)
    {
      gTRSwallowRelease.armed = NO;
      if ([e windowNumber] == gTRSwallowRelease.win && [NSDate timeIntervalSinceReferenceDate] < gTRSwallowRelease.until)
        return;   /* the activating click's late release: already decided */
    }
  if (t == NSEventTypeLeftMouseUp)
    {
      gTRLooseUp.pending = YES;
      gTRLooseUp.ts = [e timestamp];
      gTRLooseUp.loc = [e locationInWindow];
      gTRLooseUp.win = [e windowNumber];
    }
  ((void (*)(id, SEL, NSEvent *))gTRAppSendEvent)(self, _cmd, e);
  if (t == NSEventTypeLeftMouseDown) gTRLooseUp.pending = NO;   /* handled: the next press starts clean */
}

BOOL TRPressAlreadyReleased(NSEvent *down)
{
  if (!gTRLooseUp.pending || down == nil || [down type] != NSEventTypeLeftMouseDown) return NO;
  NSPoint p = [down locationInWindow];
  return [down windowNumber] == gTRLooseUp.win && fabs([down timestamp] - gTRLooseUp.ts) < 0.05
         && fabs(p.x - gTRLooseUp.loc.x) < 4 && fabs(p.y - gTRLooseUp.loc.y) < 4;
}

void TRConsumeLooseRelease(void) { gTRLooseUp.pending = NO; }

/* The pointer as the window system has it now, for the activating click
   below: whether the primary button is down, whether the pointer is over
   one of this app's windows (and which), and where, in screen
   coordinates. GNUstep's +[NSEvent pressedMouseButtons] always says 0,
   so the button is read from the window system: X11's XQueryPointer
   (found at run time: the X back end has libX11 loaded; the server maps
   swapped buttons, so button 1 is the primary), Windows'
   GetAsyncKeyState (the primary is the right button when they're
   swapped). Anything that can't be read is TRPointerUnknown. A test
   replaces the reader (TRSetPointerReaderForTesting). */
typedef enum { TRPointerUnknown = 0, TRPointerUp, TRPointerDown } TRPointerButton;
typedef struct { TRPointerButton button; NSInteger window; NSPoint screen; } TRPointerReading;
typedef TRPointerReading (*TRPointerReader)(void);
static TRPointerReader gTRPointerReader;
void TRSetPointerReaderForTesting(TRPointerReading (*reader)(void)) { gTRPointerReader = reader; }

static TRPointerReading TRReadPointer(void)
{
  if (gTRPointerReader) return gTRPointerReader();
  TRPointerReading r = { TRPointerUnknown, 0, NSZeroPoint };
  GSDisplayServer *server = GSCurrentServer();
  if (server == nil) return r;
  int win = 0;
  r.screen = [server mouseLocationOnScreen: -1 window: &win];
  r.window = win;
#ifdef _WIN32
  /* The Windows back end doesn't say which window: its window numbers
     are the windows' handles. */
  POINT wp;
  if (!GetCursorPos(&wp)) return r;
  HWND hw = WindowFromPoint(wp);
  r.window = hw ? (NSInteger)(intptr_t)GetAncestor(hw, GA_ROOT) : 0;
  /* GetAsyncKeyState says 0 when this thread may not read the keys (another
     desktop in front): only a window of ours being key makes "up" mean up. */
  if ([NSApp keyWindow] == nil) return r;
  int vk = GetSystemMetrics(23 /* SM_SWAPBUTTON */) ? 2 /* VK_RBUTTON */ : 1 /* VK_LBUTTON */;
  r.button = (GetAsyncKeyState(vk) & 0x8000) ? TRPointerDown : TRPointerUp;
#else
  typedef int (*QueryFn)(void *, unsigned long, unsigned long *, unsigned long *, int *, int *, int *, int *, unsigned int *);
  typedef unsigned long (*RootFn)(void *);
  static QueryFn query;
  static RootFn root;
  static BOOL looked;
  if (!looked)
    {
      looked = YES;
      query = (QueryFn)dlsym(RTLD_DEFAULT, "XQueryPointer");
      root = (RootFn)dlsym(RTLD_DEFAULT, "XDefaultRootWindow");
    }
  void *dpy = [server respondsToSelector: @selector(serverDevice)] ? [server serverDevice] : NULL;
  if (query == NULL || root == NULL || dpy == NULL) return r;
  unsigned long rw, cw;
  int rx, ry, wx, wy;
  unsigned int mask = 0;
  if (!query(dpy, root(dpy), &rw, &cw, &rx, &ry, &wx, &wy, &mask)) return r;   /* the pointer is on another screen */
  r.button = (mask & (1 << 8) /* Button1Mask */) ? TRPointerDown : TRPointerUp;
#endif
  return r;
}

/* Whether the pointer, as read, is over the button: on its window, in
   its visible part. Xwayland can report a stale place once the pointer
   has left its windows; the window check catches that. */
static BOOL TRPointerOver(NSView *b, TRPointerReading r, NSPoint *inView)
{
  NSWindow *w = [b window];
  if (w == nil || r.window != [w windowNumber]) return NO;
  NSRect vis = [b visibleRect];
  if (NSIsEmptyRect(vis)) return NO;
  NSRect onScreen = [w convertRectToScreen: [b convertRect: vis toView: nil]];
  if (!NSPointInRect(r.screen, onScreen)) return NO;
  if (inView)
    {
      /* Proportionally, so a scale factor (frames in device pixels) and a
         flipped view both come out right. */
      CGFloat fx = NSWidth(onScreen) > 0 ? (r.screen.x - NSMinX(onScreen)) / NSWidth(onScreen) : 0;
      CGFloat fy = NSHeight(onScreen) > 0 ? (r.screen.y - NSMinY(onScreen)) / NSHeight(onScreen) : 0;
      inView->x = NSMinX(vis) + fx * NSWidth(vis);
      inView->y = [b isFlipped] ? NSMaxY(vis) - fy * NSHeight(vis) : NSMinY(vis) + fy * NSHeight(vis);
    }
  return YES;
}

/* A press the button may still act on: its window is still showing, and
   it is still there to press. */
static BOOL TRButtonStillPressable(NSControl *b, NSWindow *w)
{
  return [b window] == w && [w isVisible] && [b isEnabled] && ![b isHiddenOrHasHiddenAncestor];
}

/* The click that activates the app acts, as on GNOME and Windows (Daniel:
   clicking Mail's Write from AIManager only raised the window). Its
   release may already have been handled during the activation, or been
   lost (cardtable's stuck press), so it isn't tracked the usual way. The
   button shows the press; then, in order:
   - events that arrive decide first: a release, or a move without the
     button, clicks if it's over the button; a drag follows the pointer;
     another press or a key ends it all with no click (that event is then
     handled as usual);
   - with nothing queued, the pointer's state decides: still down, the
     press is followed, the state read again about every 0.1 s (a release
     can be lost); up, the click went during the activation, and clicks
     only if the pointer is over the button;
   - a move, or "up" read from the state, with no release seen clicks
     only if the pointer was never seen off the button since the press:
     let go out there, the pointer coming back isn't a click;
   - the window closing, the button going, or the app losing the focus
     ends it with no click.
   A release already seen at the press's time and place clicks at once.
   Where the state can't be read, the old rule stands: nothing at all
   within 0.5 s means the release went during the activation. */
/* The tracking, for any control: `over` says whether a point (in the
   control's bounds) is on the part that was pressed (the whole button, or
   one segment); `show` draws the press, in or out. It returns whether to
   click, and `*at` is the last point known (the press's, a release's or
   the pointer's as read). */
typedef BOOL (^TRPressOver)(NSPoint p);
typedef void (^TRPressShow)(BOOL inside);
static BOOL TRTrackActivatingPress(NSControl *b, NSEvent *down, TRPressOver over, TRPressShow show, NSPoint *at)
{
  NSWindow *w = [b window];
  *at = [b convertPoint: [down locationInWindow] fromView: nil];
  show(YES);
  NSTimeInterval began = [NSDate timeIntervalSinceReferenceDate];
  /* Its release already went, at the press's time and place (GNOME
     Shell's first click after a window maps): the click is over. */
  if (TRPressAlreadyReleased(down))
    {
      TRConsumeLooseRelease();
      show(NO);
      return YES;
    }
  /* The first look at the pointer comes at once after the queued events:
     someone who clicks quickly and moves on is off the button by half a
     second. Then every 0.1 s. */
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  BOOL inside = YES, held = NO, click = NO, wentOff = NO;
  for (;;)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSLeftMouseUpMask | NSLeftMouseDraggedMask | NSLeftMouseDownMask
                                                 | NSMouseMovedMask | NSKeyDownMask
                                      untilDate: until inMode: NSEventTrackingRunLoopMode dequeue: YES];
      if (!TRButtonStillPressable(b, w) || (gTRAppResignedAt > began && ![NSApp isActive]))
        {
          if (e != nil && ([e type] == NSEventTypeLeftMouseDown || [e type] == NSEventTypeKeyDown)) [NSApp postEvent: e atStart: YES];
          break;
        }
      if (e != nil)
        {
          if ([e type] == NSEventTypeLeftMouseDown || [e type] == NSEventTypeKeyDown)
            {
              /* Another press, or a key: this one's release was lost (a
                 state stuck at "down"), and the app mustn't sit waiting
                 with the key queued. It's handled as usual. */
              [NSApp postEvent: e atStart: YES];
              break;
            }
          NSPoint p = [b convertPoint: [e locationInWindow] fromView: nil];
          inside = [e window] == w && NSPointInRect(p, [b bounds]) && over(p);
          if (inside) *at = p;
          /* A move without the button is as good as its release: it clicks
             over the button (the release went during the activation, or
             was lost), whatever a stale state says. */
          if ([e type] == NSEventTypeLeftMouseUp) { click = inside; break; }
          /* ...but not once the pointer has been off the button: it was
             let go out there, and this is the pointer coming back. */
          if ([e type] == NSEventTypeMouseMoved) { click = inside && !wentOff; break; }
          held = YES;
          if (!inside) wentOff = YES;
          show(inside);
          until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
          continue;
        }
      TRPointerReading r = TRReadPointer();
      if (r.button == TRPointerUnknown)
        {
          /* No event within half a second: the release went during the
             activation. Held (a drag): wait for its release. */
          if (!held && [NSDate timeIntervalSinceReferenceDate] - began >= 0.5) { click = YES; break; }
          until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
          continue;
        }
      if (r.button == TRPointerDown)
        {
          held = YES;
          NSPoint p;
          inside = TRPointerOver(b, r, &p) && over(p);
          if (inside) *at = p;
          if (!inside) wentOff = YES;
          show(inside);
          until = [NSDate dateWithTimeIntervalSinceNow: 0.1];
          continue;
        }
      /* Up with no release seen: it went during the activation, or was
         lost. A late one is swallowed. */
      NSPoint p;
      click = TRPointerOver(b, r, &p) && over(p) && !wentOff;
      if (click) *at = p;
      gTRSwallowRelease.armed = YES;
      gTRSwallowRelease.win = [w windowNumber];
      gTRSwallowRelease.until = [NSDate timeIntervalSinceReferenceDate] + 1.0;
      break;
    }
  show(NO);
  return click && TRButtonStillPressable(b, w);
}

static void TRActivatingClick(NSButton *b, NSEvent *down)
{
  if (![b isEnabled]) return;
  NSCell *cell = [b cell];
  NSPoint at;
  BOOL click = TRTrackActivatingPress(b, down, ^BOOL (NSPoint p) { (void)p; return YES; },
                                      ^(BOOL inside) {
                                        if ([cell isHighlighted] == inside) return;
                                        [cell setHighlighted: inside];
                                        if (inside) [b display]; else [b setNeedsDisplay: YES];
                                      }, &at);
  if (click) [b performClick: b];
}

static void TRButtonMouseDown(id self, SEL _cmd, NSEvent *event)
{
  if (TRAppJustActivated()) { TRActivatingClick((NSButton *)self, event); return; }
  if (TRPressAlreadyReleased(event))
    {
      /* Its release came first: the click is over. Click it now. */
      TRConsumeLooseRelease();
      if ([(NSControl *)self isEnabled]) [(NSButton *)self performClick: self];
      return;
    }
  IMP up = class_getMethodImplementation([NSControl class], _cmd);
  ((void (*)(id, SEL, NSEvent *))up)(self, _cmd, event);
}

BOOL TRAppJustActivated(void) { return [NSDate timeIntervalSinceReferenceDate] - gTRAppActivatedAt < 0.3; }

/* A text view Trellis loaded (<view type="NSTextView">, a subclass of
   the app's) loses its associated objects when GNUstep's -dealloc changes
   its class (see TRTextViewTakeApartOwnNetwork in TRTextArea.m): about
   8 KB a view per load, two in AIManager's Work screen. Before
   NSTextView's own -dealloc runs, a view that carries a source element
   (so Trellis made it) has its own network taken apart. TRTextArea does
   this in its own -dealloc. Views the app made itself are left alone. */
void TRTextViewTakeApartOwnNetwork(__unsafe_unretained NSTextView *tv);
/* A class by name, without a message to it: a +load that messages an
   AppKit class runs NSResponder's +initialize, which reads the app's
   settings before its main() (aimanager-next sets a damaged settings file
   aside first thing in main). */
static Class TRClassNamed(const char *name) { return (Class)objc_getClass(name); }
static IMP gTROrigTextViewDealloc;
static void TRTextViewDealloc(__unsafe_unretained id self, SEL _cmd)
{
  if (TRSourceElement(self) != nil)
    TRTextViewTakeApartOwnNetwork(self);
  ((void (*)(id, SEL))gTROrigTextViewDealloc)(self, _cmd);
}
@implementation NSTextView (TRLoadedDealloc)
+ (void)load
{
  Method m = class_getInstanceMethod(TRClassNamed("NSTextView"), NSSelectorFromString(@"dealloc"));
  if (m && m != class_getInstanceMethod(TRClassNamed("NSView"), NSSelectorFromString(@"dealloc")))
    gTROrigTextViewDealloc = method_setImplementation(m, (IMP)TRTextViewDealloc);
}
@end

/* A press from the keyboard (-performClick:, Return on a default button,
   Space) that isn't lost. gnustep-gui's -[NSCell performClickWithFrame:
   inView:] locks focus on the button, draws it pressed, runs the run loop
   for 0.1 s, draws it again, unlocks focus, and only then sends the
   action: a button taken out of its window meanwhile (a pane redrawn when
   news comes) failed -unlockFocus's assertion and the action was never
   sent (cardtable: Return on Send). Here focus is held only to draw each
   state, the button is kept alive, and the action always goes. As
   NSButtonCell's: its sound, then the cell's. Subclasses with their own
   (pop-ups) keep theirs; TRFlatButtonCell's calls this. */
void TRFocusRingRedrawOver(NSView *v);
static void TRButtonCellPerformClick(id self, SEL _cmd, NSRect frame, NSView *view)
{
  NSButtonCell *c = self;
  if (![c isEnabled]) return;
  NSSound *sound = [c sound];
  if (sound) [sound play];
  [c setNextState];
  NSView *keep = view;   /* held until the action is sent */
  if (keep != nil && [keep canDraw])
    {
      [keep lockFocus];
      [c highlight: YES withFrame: frame inView: keep];
      [keep unlockFocus];
      TRFocusRingRedrawOver(keep);
      [[keep window] flushWindow];
      /* The pressed look shows for 0.1 s without running the run loop: a
         timer or a reply could change the page between the key and what
         it does (aimanager: a question answered under its Return). */
      [NSThread sleepForTimeInterval: 0.1];
      if ([keep window] != nil && [keep canDraw])
        {
          [keep lockFocus];
          [c highlight: NO withFrame: frame inView: keep];
          [keep unlockFocus];
          TRFocusRingRedrawOver(keep);
          [[keep window] flushWindow];
        }
      else [c setHighlighted: NO];
    }
  SEL send = NSSelectorFromString(@"_sendActionFrom:");
  if ([c respondsToSelector: send]) ((BOOL (*)(id, SEL, id))[c methodForSelector: send])(c, send, keep);
  else if ([c action]) [NSApp sendAction: [c action] to: [c target] from: keep];
}

#endif /* GNUSTEP */

/* The id index below is the same on Cocoa; the GNUstep-only code goes on after it. */
/* Changes to any view tree, for the id index (viewWithIdentifier:inView:). */
static NSUInteger gTRViewTreeGeneration = 1;
static char kTRIdIndexKey, kTRIdIndexedAuxKey;
void TRViewTreeChanged(void) { gTRViewTreeGeneration++; }
/* A change at v (Trellis's containers report theirs) matters only to a
   tree an index covers: one in a window, under a root holding an index,
   or under an auxiliary view (a header item, a hidden pane, a dialog's
   content) an index reached, which indexing marks. A scratch document (a
   role rebuilt for a new prop, a template copy being filled) is none of
   these, so building it doesn't throw the indexes away. NSView's own
   methods aren't swizzled (that would touch every view in the app); what
   Trellis containers don't report, the check on use and the walk on a
   miss cover. */
void TRViewTreeChangedAt(NSView *v)
{
  if (v == nil || [v window] != nil) { gTRViewTreeGeneration++; return; }
  for (NSView *s = v; s != nil; s = [s superview])
    if (objc_getAssociatedObject(s, &kTRIdIndexKey) != nil || objc_getAssociatedObject(s, &kTRIdIndexedAuxKey) != nil)
      { gTRViewTreeGeneration++; return; }
}

@interface TRViewRef : NSObject { @public __weak NSView *view; }   /* weak: the index lives on the root and mustn't keep its tree alive */   /* strong: weak refs slow libobjc2 retains */
@end
@implementation TRViewRef
@end

@interface TRIdIndex : NSObject
{
@public
  NSUInteger generation;
  NSMutableDictionary<NSString *, TRViewRef *> *map;   /* nil: one plain walk so far */
}
@end
@implementation TRIdIndex
@end

static void TRIndexViews(NSView *root, NSMutableDictionary *map)
{
  NSString *ident = [root identifier];
  if ([ident length] && map[ident] == nil)
    {
      TRViewRef *r = [TRViewRef new];
      r->view = root;
      map[ident] = r;
    }
  NSArray *subs;
  if ([root isKindOfClass: [TRVirtualBox class]]) subs = @[];
  else if ([root isKindOfClass: [NSScrollView class]])
    {
      NSView *doc = [(NSScrollView *)root documentView];
      subs = doc ? @[doc] : @[];
    }
  else if ([root respondsToSelector: @selector(trellisAuxiliaryViews)])
    {
      NSArray *aux = [(id<TRAuxiliaryViews>)root trellisAuxiliaryViews];
      for (NSView *a in aux) objc_setAssociatedObject(a, &kTRIdIndexedAuxKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      subs = [[root subviews] arrayByAddingObjectsFromArray: aux];
    }
  else subs = [root subviews];
  for (NSView *v in subs) TRIndexViews(v, map);
}
#ifdef GNUSTEP

@implementation NSButton (TRFirstMouse)
+ (void)load
{
  /* NSButtonCell's own (never NSCell's, which other cells inherit). */
  SEL pcs = @selector(performClickWithFrame:inView:);
  Method pc = class_getInstanceMethod(TRClassNamed("NSButtonCell"), pcs);
  if (pc && pc != class_getInstanceMethod(TRClassNamed("NSCell"), pcs)) method_setImplementation(pc, (IMP)TRButtonCellPerformClick);
  else if (pc) class_addMethod(TRClassNamed("NSButtonCell"), pcs, (IMP)TRButtonCellPerformClick, method_getTypeEncoding(pc));
  Method m = class_getInstanceMethod(TRClassNamed("NSButton"), @selector(acceptsFirstMouse:));
  if (m && gTRButtonFirstMouse == NULL) gTRButtonFirstMouse = method_setImplementation(m, (IMP)TRButtonAcceptsFirstMouse);
  /* NSButton inherits -mouseDown: from NSControl: give it its own. */
  class_addMethod(TRClassNamed("NSButton"), @selector(mouseDown:), (IMP)TRButtonMouseDown, "v@:@");
  Method se = class_getInstanceMethod(TRClassNamed("NSApplication"), @selector(sendEvent:));
  if (se && gTRAppSendEvent == NULL) gTRAppSendEvent = method_setImplementation(se, (IMP)TRAppSendEvent);
  static TRActivationWatcher *watcher;
  watcher = [TRActivationWatcher new];
  [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(becameActive:)
                                               name: NSApplicationDidBecomeActiveNotification object: nil];
  [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(resignedActive:)
                                               name: NSApplicationDidResignActiveNotification object: nil];
}
@end

/* ---- A focus ring where the theme draws none (GNUstep) ----
   With the keyboard on a bordered button, a segmented control, a slider,
   a pop-up, a <table> or an action row, GNUstep themes (Adwaita among
   them) draw nothing, so keyboard use loses its place (cardtable: Cancel
   and the main button of every dialog, tabs, the timeline, chat rows).
   The same ring a flat button draws (libadwaita: 2px, the accent at
   half strength, inside the edge) on a view laid over the focused one,
   topmost in its superview, which takes no clicks; it follows the first
   responder of the key window. Text fields, text areas and flat buttons
   draw their own. On a check box or radio button the ring goes round the
   box or the circle, 1px out from it (libadwaita's outline), not round the
   label (cardtable). */
@interface TRFocusRingView : NSView <TRUnmanagedSubview>
{
@public
  __weak NSView *target;
  BOOL round;   /* a radio button's: a circle */
}
@end
#ifdef GNUSTEP
/* A theme can draw the ring itself (since 0.14; cromatic-theme: a ring
   that follows its own silhouette): it's asked first, with the focused
   view and the ring's frame in the ring view, and YES means Trellis draws
   none. */
@protocol TRThemeFocusRing
- (BOOL)drawTrellisFocusRingForView:(NSView *)target inFrame:(NSRect)frame view:(NSView *)ringView;
@end
#endif
#ifdef GNUSTEP
/* A flat button draws its ring in itself, not in the overlay: a theme
   that draws its own (cromatic-theme) is asked first there too, with the
   button as both target and view. YES when it drew one. */
static BOOL TRThemeDrewFocusRing(NSView *target, NSRect frame)
{
  id theme = [GSTheme theme];
  if (target == nil || ![theme respondsToSelector: @selector(drawTrellisFocusRingForView:inFrame:view:)]) return NO;
  [NSGraphicsContext saveGraphicsState];
  BOOL drawn = [(id<TRThemeFocusRing>)theme drawTrellisFocusRingForView: target inFrame: frame view: target];
  [NSGraphicsContext restoreGraphicsState];
  return drawn;
}
#endif
/* CSS's :focus-visible, libadwaita's rule too: the ring is for whoever
   works from the keyboard. The focus moved by a click (in a segmented
   control, a table), or by the action a click sent (gnustep-gui gives a
   clicked button no focus itself), puts the window here; moved by a key,
   or a key that moves within a control, takes it out. Moved by code at
   any other time (an answer from the network), it stays as it was. */
static NSHashTable *gTRFocusedByMouse;
static BOOL TRFocusIsVisible(NSWindow *w) { return ![gTRFocusedByMouse containsObject: w]; }
static NSUInteger gTRRingsShown;   /* rings in a view tree (none: no work on each redraw) */
@implementation TRFocusRingView
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)viewWillMoveToSuperview:(NSView *)sup
{
  if ([self superview] == nil && sup != nil) gTRRingsShown++;
  else if ([self superview] != nil && sup == nil && gTRRingsShown > 0) gTRRingsShown--;
  [super viewWillMoveToSuperview: sup];
}
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)r
{
  NSRect b = [self bounds];
#ifdef GNUSTEP
  id theme = [GSTheme theme];
  NSView *t = target;
  if (t && [theme respondsToSelector: @selector(drawTrellisFocusRingForView:inFrame:view:)])
    {
      [NSGraphicsContext saveGraphicsState];
      BOOL drawn = [(id<TRThemeFocusRing>)theme drawTrellisFocusRingForView: t inFrame: b view: self];
      [NSGraphicsContext restoreGraphicsState];
      if (drawn) return;
    }
#endif
  NSRect inner = NSInsetRect(b, 2, 2);
  if (NSWidth(inner) <= 0 || NSHeight(inner) <= 0) return;
  CGFloat rad = round ? MIN(NSWidth(b), NSHeight(b)) / 2 : MIN(6, MIN(NSWidth(b), NSHeight(b)) / 2), ri = MAX(0, rad - 2);
  NSColor *accent = TRColorFromCSS(@"AccentColor") ?: [NSColor keyboardFocusIndicatorColor];
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: b xRadius: rad yRadius: rad];
  [path appendBezierPath: ri > 0 ? [NSBezierPath bezierPathWithRoundedRect: inner xRadius: ri yRadius: ri]
                                 : [NSBezierPath bezierPathWithRect: inner]];
  [path setWindingRule: NSEvenOddWindingRule];
  [[accent colorWithAlphaComponent: 0.6] set];
  [path fill];
}
@end

/* A check box or radio button: the image it shows its state with (the
   theme draws it there, at the image's size, left of the title). 0 if v
   isn't one; 1 a check box; 2 a radio button. */
static int TRToggleKind(NSView *v)
{
  if (![v isKindOfClass: [NSButton class]] || [v isKindOfClass: [NSPopUpButton class]]) return 0;
  NSButtonCell *c = [(NSButton *)v cell];
  if ([c isBordered] || [c imagePosition] != NSImageLeft) return 0;
  NSString *name = [[c image] name];
  if ([name isEqualToString: @"GSSwitch"] || [name isEqualToString: @"NSSwitch"]) return 1;
  if ([name isEqualToString: @"GSRadio"] || [name isEqualToString: @"NSRadioButton"]) return 2;
  return 0;
}

/* Where a check box's box or a radio button's circle is drawn, across the
   control: its left edge and size. Themes draw their own (Adwaita: 18pt or
   more, 2pt in), so it's measured: the cell, without its title, drawn into
   a small transparent bitmap, and what it painted. Once per theme, kind and
   height. The image's place and size if nothing painted. */
static NSMutableDictionary *gTRIndicatorBoxes;
static NSRect TRIndicatorBox(NSButton *b)
{
  NSRect f = [b frame];
  int kind = TRToggleKind(b);
  NSString *key = [NSString stringWithFormat: @"%@/%d/%g", [[GSTheme theme] name] ?: @"", kind, NSHeight(f)];
  if (gTRIndicatorBoxes == nil) gTRIndicatorBoxes = [NSMutableDictionary dictionary];
  NSValue *known = gTRIndicatorBoxes[key];
  NSRect box = NSZeroRect;
  if (known) box = [known rectValue];
  else
    {
      NSInteger W = (NSInteger)ceil(MAX(3 * NSHeight(f), 48)), H = (NSInteger)ceil(NSHeight(f));
      NSButtonCell *c = [[b cell] copy];
      [c setTitle: @""];
      [c setState: NSOffState];
      [c setHighlighted: NO];
      [c setShowsFirstResponder: NO];   /* GNUstep's own dotted rect round the cell */
      NSBitmapImageRep *rep = nil;
      if (H > 0)
        {
#ifdef GNUSTEP
          /* gnustep-back 0.32.0 gives +graphicsContextWithBitmapImageRep: no
             surface: nothing is drawn, and -flushGraphics crashes in XFlush
             with no display (cardtable). An image's focus draws on every
             version; the pixels are read back from it. */
          NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(W, H)];
          [img lockFocus];
          [[NSColor clearColor] set];
          NSRectFillUsingOperation(NSMakeRect(0, 0, W, H), NSCompositeCopy);
          [c drawWithFrame: NSMakeRect(0, 0, W, H) inView: b];
          rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: NSMakeRect(0, 0, W, H)];
          [img unlockFocus];
#else
          rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: W pixelsHigh: H
                                                     bitsPerSample: 8 samplesPerPixel: 4 hasAlpha: YES isPlanar: NO
                                                    colorSpaceName: NSDeviceRGBColorSpace bytesPerRow: 0 bitsPerPixel: 0];
          NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
          if (ctx == nil) rep = nil;
          else
            {
              memset([rep bitmapData], 0, (size_t)([rep bytesPerRow] * H));
              [NSGraphicsContext saveGraphicsState];
              [NSGraphicsContext setCurrentContext: ctx];
              [c drawWithFrame: NSMakeRect(0, 0, W, H) inView: b];
              [ctx flushGraphics];
              [NSGraphicsContext restoreGraphicsState];
            }
#endif
        }
      if (rep != nil && [rep bitsPerSample] == 8 && [rep samplesPerPixel] >= 3 && ![rep isPlanar])
        {
          /* Painted: unlike the right half, where only the cell's own
             background (or nothing) is, as the title is empty. */
          NSInteger RW = MIN(W, [rep pixelsWide]), RH = MIN(H, [rep pixelsHigh]);
          NSInteger spp = [rep samplesPerPixel], bpp = [rep bitsPerPixel] / 8;
          BOOL alpha = [rep hasAlpha] && spp >= 4;
          NSInteger minX = RW, maxX = -1, minY = RH, maxY = -1;
          unsigned char *px = [rep bitmapData];
          NSInteger bpr = [rep bytesPerRow];
          unsigned char *bg = px + (RH / 2) * bpr + (RW * 3 / 4) * bpp;
          for (NSInteger y = 0; y < RH; y++)
            for (NSInteger x = 0; x < RW; x++)
              {
                unsigned char *p = px + y * bpr + x * bpp;
                /* Clearly painted, not a faint antialiased edge: on a
                   transparent background, mostly opaque; on the cell's own,
                   a clear change of colour. */
                BOOL painted = alpha && bg[3] < 32 ? p[3] > 96
                             : abs(p[0] - bg[0]) + abs(p[1] - bg[1]) + abs(p[2] - bg[2]) > 60;
                if (painted)
                  { minX = MIN(minX, x); maxX = MAX(maxX, x); minY = MIN(minY, y); maxY = MAX(maxY, y); }
              }
          /* Only the vertical size is kept: indicators are centred on the
             control's height, whichever way the bitmap is flipped. */
          if (maxX >= minX && maxY >= minY) box = NSMakeRect(minX, 0, maxX - minX + 1, maxY - minY + 1);
        }
      if (NSIsEmptyRect(box))
        {
          NSSize is = [[[b cell] image] size];
          box = NSMakeRect(0, 0, MIN(is.width, NSWidth(f)), MIN(is.height, NSHeight(f)));
        }
      gTRIndicatorBoxes[key] = [NSValue valueWithRect: box];
    }
  return box;
}

/* Where the ring goes, in v's superview: the box or circle of a check box
   or radio button with a 1px gap and the 2px ring outside it; else v. */
/* A switch (NSSwitch; on Cocoa from 10.15) draws no focus of its own on
   GNUstep: the keyboard sweep found a focused switch with no ring. */
static BOOL TRIsSwitch(NSView *v)
{
  Class sw = NSClassFromString(@"NSSwitch");
  return sw != Nil && [v isKindOfClass: sw];
}

static NSRect TRFocusRingFrame(NSView *v)
{
  NSRect f = [v frame];
  /* An action bar stretched wider than its segments (flex: 1): round
     the segments (mail-client, Adwaita). */
  if ([v respondsToSelector: @selector(trellisFocusRingRect)])
    {
      NSRect r = [(TRActionBar *)v trellisFocusRingRect];
      if ([v superview]) r = [v convertRect: r toView: [v superview]];
      return r;
    }
  if (TRIsSwitch(v)) return NSInsetRect(f, -3, -3);   /* round the whole track */
  if (TRToggleKind(v) == 0) return f;
  NSRect ib = TRIndicatorBox((NSButton *)v);
  if (NSWidth(ib) <= 0 || NSHeight(ib) <= 0) return f;
  NSRect box = NSMakeRect(NSMinX(f) + NSMinX(ib), NSMinY(f) + floor((NSHeight(f) - NSHeight(ib)) / 2), NSWidth(ib), NSHeight(ib));
  return NSInsetRect(box, -3, -3);
}

static BOOL TRWantsFocusRing(NSView *v)
{
  if ([v isKindOfClass: [NSPopUpButton class]]) return YES;
  if ([v isKindOfClass: [NSButton class]])
    {
      NSButtonCell *c = [(NSButton *)v cell];
      if ([c isKindOfClass: [TRFlatButtonCell class]]) return NO;   /* draws its own */
      return [c isBordered] || TRToggleKind(v) != 0;
    }
  if ([v isKindOfClass: [NSSegmentedControl class]] || [v isKindOfClass: [NSSlider class]]) return YES;
  if ([v isKindOfClass: [TRStepper class]] || [v isKindOfClass: [TRColorWell class]]) return YES;
  if ([v isKindOfClass: [TRTableView class]]) return YES;
  if (TRIsSwitch(v)) return YES;
  if ([v isKindOfClass: [TRBoxView class]] || [v conformsToProtocol: @protocol(TRPressing)]) return [v acceptsFirstResponder];   /* an action row */
  return NO;
}

static NSMapTable *gTRFocusRings;   /* window -> its ring */

NSView *TRFocusRingTarget(NSWindow *w)
{
  TRFocusRingView *ring = [gTRFocusRings objectForKey: w];
  return [ring superview] ? ring->target : nil;
}

void TRUpdateFocusRing(NSWindow *w)
{
  if (w == nil) return;
  if (gTRFocusRings == nil) gTRFocusRings = [NSMapTable weakToStrongObjectsMapTable];
  TRFocusRingView *ring = [gTRFocusRings objectForKey: w];
  id fr = [w isKeyWindow] ? [w firstResponder] : nil;
  NSView *v = ([fr isKindOfClass: [NSView class]] && [(NSView *)fr superview] != nil && ![(NSView *)fr isHiddenOrHasHiddenAncestor]
               && TRFocusIsVisible(w) && TRWantsFocusRing(fr)) ? fr : nil;
  if (v == nil)
    {
      if ([ring superview])
        {
          [[ring superview] setNeedsDisplayInRect: [ring frame]];
          [ring removeFromSuperview];
        }
      if (ring) ring->target = nil;
      return;
    }
  if (ring == nil)
    {
      ring = [[TRFocusRingView alloc] initWithFrame: NSZeroRect];
      [gTRFocusRings setObject: ring forKey: w];
    }
  /* The ring lies just outside the control: in a box no bigger than the
     control (a switch-row's switch, alone in its slot) it was clipped to
     the box, leaving only its corners. It goes in the nearest ancestor
     with room for it, short of a scroll view's clip view or the window. */
  NSView *sup = [v superview];
  NSRect rf = TRFocusRingFrame(v);
  while (!NSContainsRect([sup bounds], rf) && [sup superview] != nil && ![sup isKindOfClass: [NSClipView class]]
         && sup != [w contentView])
    {
      rf = [sup convertRect: rf toView: [sup superview]];
      sup = [sup superview];
    }
  if ([ring superview] != sup || [[sup subviews] lastObject] != ring)
    {
      if ([ring superview]) [[ring superview] setNeedsDisplayInRect: [ring frame]];
      [ring removeFromSuperview];
      [sup addSubview: ring positioned: NSWindowAbove relativeTo: nil];
    }
  if (ring->target != v || !NSEqualRects([ring frame], rf))
    {
      [sup setNeedsDisplayInRect: [ring frame]];
      ring->target = v;
      ring->round = TRToggleKind(v) == 2 || TRIsSwitch(v);   /* a radio's circle, a switch's pill */
      [ring setFrame: rf];
      [ring setNeedsDisplay: YES];
    }
}

/* A layout of `box` has put its views in place: the ring goes with the
   focused one, before any of it is drawn. NSWindowDidUpdate comes before
   the layout that a key's change asks for, so the ring stood at the old
   place till the next event. */
void TRFocusRingFollow(NSView *box)
{
  if (gTRRingsShown == 0) return;
  NSWindow *w = [box window];
  TRFocusRingView *ring = w ? [gTRFocusRings objectForKey: w] : nil;
  NSView *t = [ring superview] ? ring->target : nil;
  if (t == nil || ![t isDescendantOf: box]) return;
  if (!NSEqualRects([[t superview] convertRect: TRFocusRingFrame(t) toView: [ring superview]], [ring frame])) TRUpdateFocusRing(w);
}

/* Drawing a view outside -display (a button drawn pressed and back from
   the keyboard) paints over a ring laid over it, which nothing marked:
   it was lost until focus went away and back (password-manager). */
void TRFocusRingRedrawOver(NSView *v)
{
  TRFocusRingView *ring = v ? [gTRFocusRings objectForKey: [v window]] : nil;
  if ([ring superview] != nil && ring->target == v) [ring setNeedsDisplay: YES];
}

@interface TRFocusRingWatcher : NSObject
@end
@implementation TRFocusRingWatcher
- (void)update:(NSNotification *)n
{
  NSWindow *w = [n object];
  /* An arrow in a control that was clicked (a table's row, a segment). */
  NSEvent *e = TRFocusIsVisible(w) ? nil : [NSApp currentEvent];
  if (e != nil && [e type] == NSKeyDown && [e window] == w && [[e charactersIgnoringModifiers] length] == 1)
    switch ([[e charactersIgnoringModifiers] characterAtIndex: 0])
      {
        case NSUpArrowFunctionKey: case NSDownArrowFunctionKey: case NSLeftArrowFunctionKey: case NSRightArrowFunctionKey:
        case NSHomeFunctionKey: case NSEndFunctionKey: case NSPageUpFunctionKey: case NSPageDownFunctionKey:
          [gTRFocusedByMouse removeObject: w];
      }
  TRUpdateFocusRing(w);
}
@end

/* NSWindowDidUpdate comes after events only: focus moved, or the focused
   view hidden, by code no event ran (a completion delivered on the main
   thread) left the ring where it was, over whatever was there, until the
   next key or click (password-manager). So the ring follows
   -makeFirstResponder: and the hiding of the view it's on too. */
static IMP gTRWindowMakeFirstResponder, gTRViewSetHidden, gTRViewSetNeedsDisplayInRect;

/* Keyboard focus follows into view (aimanager-next-windows: Tab went to a
   card's run buttons scrolled out of sight, and nothing moved). Set while
   the window moves along the key-view loop (Tab, Shift-Tab): only then
   does a new first responder scroll into view; a click or the app's own
   -makeFirstResponder: scrolls nothing. */
static int gTRKeyViewMove;
static IMP gTRSelectNext, gTRSelectPrevious, gTRSelectFollowing, gTRSelectPreceding;
static void TRSelectNext(id self, SEL _cmd, id sender)
{ gTRKeyViewMove++; ((void (*)(id, SEL, id))gTRSelectNext)(self, _cmd, sender); gTRKeyViewMove--; }
static void TRSelectPrevious(id self, SEL _cmd, id sender)
{ gTRKeyViewMove++; ((void (*)(id, SEL, id))gTRSelectPrevious)(self, _cmd, sender); gTRKeyViewMove--; }
static void TRSelectFollowing(id self, SEL _cmd, NSView *v)
{ gTRKeyViewMove++; ((void (*)(id, SEL, NSView *))gTRSelectFollowing)(self, _cmd, v); gTRKeyViewMove--; }
static void TRSelectPreceding(id self, SEL _cmd, NSView *v)
{ gTRKeyViewMove++; ((void (*)(id, SEL, NSView *))gTRSelectPreceding)(self, _cmd, v); gTRKeyViewMove--; }

/* The control and its ring, with 8pt round them, into view in every scroll
   it's in, innermost first, each only as far as needed. A scroll made
   here isn't Trellis's own, so a follow="end" scroll stops following. */
static void TRScrollFocusIntoView(NSView *v)
{
  if (v == nil || [v window] == nil) return;
  NSRect r = [v bounds];
  if ([v superview]) r = NSUnionRect(r, [v convertRect: TRFocusRingFrame(v) fromView: [v superview]]);
  r = NSInsetRect(r, -8, -8);
  for (NSView *a = [v superview]; a != nil; a = [a superview])
    {
      if (![a isKindOfClass: [NSClipView class]]) continue;
      NSClipView *cv = (NSClipView *)a;
      NSView *doc = [cv documentView];
      if (doc == nil || !(v == doc || [v isDescendantOf: doc])) continue;
      /* A virtual box brings its focused item in itself, item by item;
         scrolling further realizes others under its Tab walk. */
      static Class virt;
      if (virt == Nil) virt = NSClassFromString(@"TRVirtualBox");
      if (virt != Nil && [[cv superview] isKindOfClass: virt]) continue;
      NSRect b = [cv bounds], want = [cv convertRect: r fromView: v], df = [doc frame];
      NSPoint p = b.origin;
      /* The near edge wins when it can't all fit. */
      if (NSMaxX(want) > NSMaxX(b)) p.x += NSMaxX(want) - NSMaxX(b);
      if (NSMinX(want) < p.x) p.x = NSMinX(want);
      if (NSMaxY(want) > p.y + NSHeight(b)) p.y = NSMaxY(want) - NSHeight(b);
      if (NSMinY(want) < p.y) p.y = NSMinY(want);
      /* In range: the content's start to its end less the viewport. */
      p.x = MAX(NSMinX(df), MIN(p.x, NSMaxX(df) - NSWidth(b)));
      p.y = MAX(NSMinY(df), MIN(p.y, NSMaxY(df) - NSHeight(b)));
      /* Less than a point is rounding (a fractional scale), not out of view. */
      if (fabs(p.x - b.origin.x) < 1) p.x = b.origin.x;
      if (fabs(p.y - b.origin.y) < 1) p.y = b.origin.y;
      if (NSEqualPoints(p, b.origin)) continue;
      [cv scrollToPoint: p];
      if ([[cv superview] isKindOfClass: [NSScrollView class]])
        [(NSScrollView *)[cv superview] reflectScrolledClipView: cv];
    }
}

/* gnustep-gui redraws an opaque view alone, not the siblings over it: a
   view inside the focused one that repainted itself (Mail's message
   view, reaching the edge of a focused box) covered the ring there, the
   ring being the target's sibling (mail-client). So what's marked under
   the ring marks the ring too, which then draws after it. */
static void TRViewSetNeedsDisplayInRect(id self, SEL _cmd, NSRect r)
{
  ((void (*)(id, SEL, NSRect))gTRViewSetNeedsDisplayInRect)(self, _cmd, r);
  if (NSIsEmptyRect(r) || ![NSThread isMainThread]) return;
  if (gTRTransformOverlays > 0) TRTransformMarked(self, r);
  if (gTRRingsShown == 0) return;
  NSWindow *w = [(NSView *)self window];
  TRFocusRingView *ring = w ? [gTRFocusRings objectForKey: w] : nil;
  NSView *t = ring ? ring->target : nil;
  if (t == nil || self == ring || [ring superview] == nil || !(self == t || [(NSView *)self isDescendantOf: t])) return;
  NSRect inRing = NSIntersectionRect([ring convertRect: r fromView: self], [ring bounds]);
  if (!NSIsEmptyRect(inRing))
    ((void (*)(id, SEL, NSRect))gTRViewSetNeedsDisplayInRect)(ring, _cmd, inRing);
}
static BOOL TRWindowMakeFirstResponder(id self, SEL _cmd, NSResponder *r)
{
  id was = [(NSWindow *)self firstResponder];
  NSEvent *e = [NSApp currentEvent];
  NSEventType t = e != nil && [e window] == self ? [e type] : 0;
  /* Before the views are told, and draw themselves focused. */
  if (gTRKeyViewMove > 0 || (r != was && t == NSKeyDown)) [gTRFocusedByMouse removeObject: self];
  else if (r != was && (t == NSLeftMouseDown || t == NSLeftMouseUp || t == NSRightMouseDown || t == NSOtherMouseDown))
    {
      if (gTRFocusedByMouse == nil) gTRFocusedByMouse = [NSHashTable weakObjectsHashTable];
      [gTRFocusedByMouse addObject: self];
    }
  BOOL ok = ((BOOL (*)(id, SEL, NSResponder *))gTRWindowMakeFirstResponder)(self, _cmd, r);
  /* Not the field editor a text field puts in (that would scroll the
     field's own text): the field itself comes through here first. */
  if (ok && gTRKeyViewMove > 0 && [r isKindOfClass: [NSView class]]
      && !([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]))
    TRScrollFocusIntoView((NSView *)r);
  if ([gTRFocusRings objectForKey: self] != nil || [self isKeyWindow]) TRUpdateFocusRing(self);
  if (gTRFocusWatched) TRFocusSoon(self);
  return ok;
}
static void TRViewSetHidden(id self, SEL _cmd, BOOL hidden)
{
  ((void (*)(id, SEL, BOOL))gTRViewSetHidden)(self, _cmd, hidden);
  NSWindow *w = hidden ? [(NSView *)self window] : nil;
  TRFocusRingView *ring = w ? [gTRFocusRings objectForKey: w] : nil;
  NSView *t = ring ? ring->target : nil;
  if (t != nil && [ring superview] != nil && (t == self || [t isDescendantOf: self])) TRUpdateFocusRing(w);
}

@implementation NSWindow (TRFocusRing)
+ (void)load
{
  static TRFocusRingWatcher *watcher;
  watcher = [TRFocusRingWatcher new];
  for (NSString *name in @[ NSWindowDidUpdateNotification, NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification ])
    [[NSNotificationCenter defaultCenter] addObserver: watcher selector: @selector(update:) name: name object: nil];
  Method mfr = class_getInstanceMethod(TRClassNamed("NSWindow"), @selector(makeFirstResponder:));
  if (mfr && gTRWindowMakeFirstResponder == NULL)
    gTRWindowMakeFirstResponder = method_setImplementation(mfr, (IMP)TRWindowMakeFirstResponder);
  struct { SEL sel; IMP *orig; IMP repl; } km[] = {
    { @selector(selectNextKeyView:), &gTRSelectNext, (IMP)TRSelectNext },
    { @selector(selectPreviousKeyView:), &gTRSelectPrevious, (IMP)TRSelectPrevious },
    { @selector(selectKeyViewFollowingView:), &gTRSelectFollowing, (IMP)TRSelectFollowing },
    { @selector(selectKeyViewPrecedingView:), &gTRSelectPreceding, (IMP)TRSelectPreceding },
  };
  for (size_t i = 0; i < sizeof km / sizeof km[0]; i++)
    {
      Method m = class_getInstanceMethod(TRClassNamed("NSWindow"), km[i].sel);
      if (m && *km[i].orig == NULL) *km[i].orig = method_setImplementation(m, km[i].repl);
    }
  Method sh = class_getInstanceMethod(TRClassNamed("NSView"), @selector(setHidden:));
  if (sh && gTRViewSetHidden == NULL) gTRViewSetHidden = method_setImplementation(sh, (IMP)TRViewSetHidden);
  Method nd = class_getInstanceMethod(TRClassNamed("NSView"), @selector(setNeedsDisplayInRect:));
  if (nd && gTRViewSetNeedsDisplayInRect == NULL)
    gTRViewSetNeedsDisplayInRect = method_setImplementation(nd, (IMP)TRViewSetNeedsDisplayInRect);
}
@end
#endif

NSImage *TRIconSharedImage(NSString *icon, CGFloat size, BOOL mirrored);   /* TRIcon.m: one image per shape, for controls that only draw it */
#ifdef GNUSTEP
/* A template image (Trellis's icons) drawn tinted, from a cache. gnustep-gui
   tints a template on every draw by building a new NSCachedImageRep, an
   offscreen window with its X round trips (mail-client: 50-90 ms each on a
   loaded Xwayland desktop, 16 windows over four drag-selects). The tint is
   the current colour, as gnustep-gui's: so the tinted image is made once
   per image, colour and size, as a plain bitmap, and drawn from then on.
   NO when img isn't a template (the caller draws it as before). */
@protocol TRTemplateQuery
- (BOOL)isTemplate;
@end
id TRIconShapeOwner(NSImage *img);   /* TRIcon.m: the shape an icon image draws (a representation, or a vector icon's name) */
static NSMapTable *gTRTintedTemplates;   /* shape -> key -> tinted image */
static BOOL TRDrawTemplateTinted(NSImage *img, NSRect dst, CGFloat fraction)
{
  /* A template, or a shape Trellis tints (its vector icons, a theme's
     symbolic image): gnustep-gui 0.32.0 has no -isTemplate, and there a
     flat button's icon kept the colour it was drawn in. */
  BOOL tmpl = img != nil && [img respondsToSelector: @selector(isTemplate)] && [(id<TRTemplateQuery>)img isTemplate];
  if (img == nil || !(tmpl || TRIconImageIsSymbolic(img))) return NO;
  if (NSWidth(dst) <= 0 || NSHeight(dst) <= 0) return YES;
  NSGraphicsContext *ctx = [NSGraphicsContext currentContext];
  CGFloat r = 0, g = 0, b = 0, a = 1;
  DPScurrentrgbcolor(ctx, &r, &g, &b);
  DPScurrentalpha(ctx, &a);
  NSInteger W = (NSInteger)ceil(NSWidth(dst)), H = (NSInteger)ceil(NSHeight(dst));
  NSString *key = [NSString stringWithFormat: @"%.4f/%.4f/%.4f/%.4f/%ldx%ld", r, g, b, a, (long)W, (long)H];
  /* Keyed by the shape, not the image: TRIconImage() makes a new image
     per button, sharing the theme image's representations, and our vector
     icons make a new representation too. Keyed by the image, every button
     tinted its own, drawing its image into a new offscreen image, and the
     image kept a cached copy (an offscreen window with a graphics context)
     for as long as the button lived (mail-client: 518 of Mail's 629 live
     contexts, its rows' flat buttons). */
  id owner = TRIconShapeOwner(img) ?: img;
  if (gTRTintedTemplates == nil) gTRTintedTemplates = [NSMapTable strongToStrongObjectsMapTable];
  NSMutableDictionary *byKey = [gTRTintedTemplates objectForKey: owner];
  if (byKey == nil)
    {
      /* Held strongly (a vector icon's key is a string made per call), so
         bounded: an app's own template images are shapes too. */
      if ([gTRTintedTemplates count] >= 128) [gTRTintedTemplates removeAllObjects];
      byKey = [NSMutableDictionary dictionary];
      [gTRTintedTemplates setObject: byKey forKey: owner];
    }
  NSImage *tinted = byKey[key];
  if (tinted == nil)
    {
      /* Once: the colour, cut to the image's shape, read back as a bitmap
         (an image's focus is itself a cached window; it isn't kept). */
      NSImage *work = [[NSImage alloc] initWithSize: NSMakeSize(W, H)];
      [work lockFocus];
      NSRect all = NSMakeRect(0, 0, W, H);
      [[NSColor clearColor] set];
      NSRectFillUsingOperation(all, NSCompositeCopy);
      [[NSColor colorWithDeviceRed: r green: g blue: b alpha: a] set];
      NSRectFill(all);
      [img drawInRect: all fromRect: NSZeroRect operation: NSCompositeDestinationIn fraction: 1.0
       respectFlipped: YES hints: nil];
      NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: all];
      [work unlockFocus];
      tinted = [[NSImage alloc] initWithSize: NSMakeSize(W, H)];
      if (rep) [tinted addRepresentation: rep];
      if ([byKey count] > 16) [byKey removeAllObjects];   /* a button animating its colour */
      byKey[key] = tinted;
    }
  [tinted drawInRect: dst fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: fraction
      respectFlipped: YES hints: nil];
  return YES;
}
#endif

@implementation TRFlatButtonCell
{
  __weak NSView *_trView;   /* the button: GNUstep's -controlView is set only by NSButtonCell's own drawing */
  BOOL _trPressing;         /* inside a real press (tracking, or -performClick:) */
#ifdef GNUSTEP
  /* Hover (libadwaita buttons lighten under the pointer): a tracking rect
     put back when the button's place in the window moves, checked at
     each draw (as TRBoxView's); the pointer's place decides. */
  NSTrackingRectTag _trHoverTag;
  NSRect _trHoverWindowRect;
  __weak NSView *_trHoverView;
  BOOL _trHoverInside;
#endif
}

#ifdef GNUSTEP
- (void)dealloc
{
  NSView *v = _trHoverView;
  if (v && _trHoverTag) [v removeTrackingRect: _trHoverTag];
}

- (void)mouseEntered:(NSEvent *)event
{
  _trHoverInside = YES;
  [_trHoverView setNeedsDisplay: YES];
}

- (void)mouseExited:(NSEvent *)event
{
  _trHoverInside = NO;
  [_trHoverView setNeedsDisplay: YES];
}

/* The tracking rect where the button is now; whether the pointer is on it. */
- (BOOL)tr_updateHoverInView:(NSView *)view
{
  NSWindow *w = [view window];
  NSRect vis = [view visibleRect];
  NSRect r = w ? [view convertRect: vis toView: nil] : NSZeroRect;
  if (view != _trHoverView || !NSEqualRects(r, _trHoverWindowRect))
    {
      NSView *old = _trHoverView;
      if (old && _trHoverTag) [old removeTrackingRect: _trHoverTag];
      _trHoverTag = 0;
      _trHoverView = view;
      _trHoverWindowRect = r;
      if (!NSIsEmptyRect(r))
        {
          NSPoint m = [view convertPoint: [w mouseLocationOutsideOfEventStream] fromView: nil];
          _trHoverInside = NSPointInRect(m, vis);
          _trHoverTag = [view addTrackingRect: vis owner: self userData: NULL assumeInside: _trHoverInside];
        }
      else _trHoverInside = NO;
    }
  if (!_trHoverInside || w == nil) return NO;
  NSPoint m = [view convertPoint: [w mouseLocationOutsideOfEventStream] fromView: nil];
  return NSPointInRect(m, vis);
}
#endif

/* The press shows only while a press runs. Under GNOME Shell the click
   that activates the window left the cell highlighted with no tracking
   (cardtable): the layer, and a row's pressed state, stayed on. */
- (BOOL)trackMouse:(NSEvent *)event inRect:(NSRect)frame ofView:(NSView *)view untilMouseUp:(BOOL)untilUp
{
  _trPressing = YES;
  if ([self isHighlighted]) { TRSetPressedFromView(view, YES); [view setNeedsDisplay: YES]; }
  BOOL r = [super trackMouse: event inRect: frame ofView: view untilMouseUp: untilUp];
  _trPressing = NO;
  [view setNeedsDisplay: YES];
  return r;
}

#ifdef GNUSTEP
/* GNUstep's -performClick: goes through the cell (Cocoa has no such
   method on NSButtonCell). */
- (void)performClickWithFrame:(NSRect)frame inView:(NSView *)view
{
  _trPressing = YES;
  [super performClickWithFrame: frame inView: view];
  _trPressing = NO;
}
#endif

/* A press on a flat button (a nav-item's title) shows on the row that
   tracks interaction states, if there is one. Cocoa's tracking calls
   -highlight:withFrame:inView:; GNUstep's NSControl only -setHighlighted:
   (found by adwaita with real X presses). */
- (void)highlight:(BOOL)flag withFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
  if (controlView) _trView = controlView;
  [super highlight: flag withFrame: cellFrame inView: controlView];
  if (!flag || _trPressing) TRSetPressedFromView(controlView, flag);
}

- (void)setHighlighted:(BOOL)flag
{
  [super setHighlighted: flag];
  NSView *v = _trView ?: [self controlView];
  if (v && (!flag || _trPressing)) TRSetPressedFromView(v, flag);
}

/* No highlight of the cell's own: a flat button's highlight drew its
   title in the theme's selected-text colour (white) on its light fill,
   so the label vanished while pressed (cardtable; a nav-item title had
   the same, 0.13). The press shows as a layer instead (below). */
- (instancetype)initTextCell:(NSString *)s
{
  if ((self = [super initTextCell: s]) != nil) [self setHighlightsBy: NSNoCellMask];
  return self;
}

/* A row that tracks interaction states shows the press itself. */
static BOOL TRPressShownAbove(NSView *v)
{
  for (NSView *a = [v superview]; a != nil; a = [a superview])
    if ([a isKindOfClass: [TRBoxView class]] && [(TRBoxView *)a tr_tracksInteractionStates]) return YES;
  return NO;
}

/* The focus ring's corner radius: the button's own, or a flat button's
   4pt (as its pressed layer). */
- (CGFloat)tr_ringRadiusForFrame:(NSRect)frame
{
  return MIN(_fillColor || _borderColor ? _cornerRadius : MAX(_cornerRadius, 4), MIN(NSWidth(frame), NSHeight(frame)) / 2);
}

#ifndef GNUSTEP
/* Cocoa draws the ring itself, around this shape. */
- (void)drawFocusRingMaskWithFrame:(NSRect)frame inView:(NSView *)view
{
  if (_hidesFocusRing) return;
  CGFloat r = [self tr_ringRadiusForFrame: frame];
  [[NSBezierPath bezierPathWithRoundedRect: frame xRadius: r yRadius: r] fill];
}

- (NSRect)focusRingMaskBoundsForFrame:(NSRect)frame inView:(NSView *)view
{
  return _hidesFocusRing ? NSZeroRect : frame;
}
#endif

- (void)drawWithFrame:(NSRect)frame inView:(NSView *)view
{
  if (view) _trView = view;
  [self tr_drawWithFrame: frame inView: view];
#ifdef GNUSTEP
  /* Focused from the keyboard: libadwaita's ring (outline: 2px solid
     alpha(accent, 0.5); outline-offset: -2px). NSButton keeps
     showsFirstResponder for the first responder of the key window;
     the theme's ring is drawn by the -drawWithFrame: this replaces. */
  if (!_hidesFocusRing && [self showsFirstResponder] && [self isEnabled]
      && view != nil && [[view window] firstResponder] == view && TRFocusIsVisible([view window])
      && !TRThemeDrewFocusRing(view, frame))
    {
      NSColor *accent = TRColorFromCSS(@"AccentColor") ?: [NSColor keyboardFocusIndicatorColor];
      NSColor *ring = [accent colorWithAlphaComponent: 0.5];
      /* On a fill close to the accent (a suggested action: Accept, Send)
         the accent ring vanishes, blue on blue (cardtable): the title's
         colour instead, as the ring is drawn inside the edge. */
      NSColor *fill = [_fillColor colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      NSColor *acc = [accent colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      if (fill && acc && [fill alphaComponent] > 0.5
          && fabs([fill redComponent] - [acc redComponent]) + fabs([fill greenComponent] - [acc greenComponent])
             + fabs([fill blueComponent] - [acc blueComponent]) < 0.6)
        {
          NSColor *text = _titleColor;
          if (text == nil && [[self attributedTitle] length])
            text = [[self attributedTitle] attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL];
          ring = [text ?: [NSColor whiteColor] colorWithAlphaComponent: 0.75];
        }
      CGFloat r = [self tr_ringRadiusForFrame: frame];
      CGFloat ri = MAX(0, r - 2);
      NSRect inner = NSInsetRect(frame, 2, 2);
      if (NSWidth(inner) > 0 && NSHeight(inner) > 0)
        {
          NSBezierPath *path = r > 0 ? [NSBezierPath bezierPathWithRoundedRect: frame xRadius: r yRadius: r]
                                     : [NSBezierPath bezierPathWithRect: frame];
          [path appendBezierPath: ri > 0 ? [NSBezierPath bezierPathWithRoundedRect: inner xRadius: ri yRadius: ri]
                                            : [NSBezierPath bezierPathWithRect: inner]];
          [path setWindingRule: NSEvenOddWindingRule];
          [ring set];
          [path fill];
        }
    }
#endif
#ifdef GNUSTEP
  /* Under the pointer, not pressed: libadwaita's hover layer (a row that
     tracks states shows its own). Cocoa buttons don't hover. */
  if (view != nil && !TRPressShownAbove(view) && [self tr_updateHoverInView: view]
      && [self isEnabled] && !([self isHighlighted] && _trPressing))
    {
      NSString *hcss = [TRMarkupDocument builtinCustomProperties][@"--tr-hover-fill"] ?: @"-tr-hover-fill";
      NSColor *hc = TRColorFromCSS(hcss);
      if (hc)
        {
          CGFloat r = [self tr_ringRadiusForFrame: frame];
          [hc set];
          [(r > 0 ? [NSBezierPath bezierPathWithRoundedRect: frame xRadius: r yRadius: r]
                  : [NSBezierPath bezierPathWithRect: frame]) fill];
        }
    }
#endif
  /* Pressed, with no fill of its own to darken: the pressed layer. */
  BOOL hasFill = _fillColor != nil;
  if ([self isHighlighted] && _trPressing && !hasFill && !TRPressShownAbove(view))
    {
      NSString *css = [TRMarkupDocument builtinCustomProperties][@"--tr-pressed-fill"] ?: @"-tr-pressed-fill";
      NSColor *c = TRColorFromCSS(css);
      if (c)
        {
          CGFloat r = MIN(MAX(_cornerRadius, 4), MIN(NSWidth(frame), NSHeight(frame)) / 2);
          [c set];
          [[NSBezierPath bezierPathWithRoundedRect: frame xRadius: r yRadius: r] fill];
        }
    }
}

- (void)tr_drawWithFrame:(NSRect)frame inView:(NSView *)view
{
  /* A transparent fill draws nothing (on GNUstep, setting clearColor and
     filling erased what came next). */
#ifdef GNUSTEP
  if (_fillColor != nil && [[_fillColor colorUsingColorSpaceName: NSCalibratedRGBColorSpace] alphaComponent] > 0)
#else
  if (_fillColor != nil && [[_fillColor colorUsingColorSpace: [NSColorSpace sRGBColorSpace]] alphaComponent] > 0)
#endif
    {
      NSColor *c = _fillColor;
      if ([self isHighlighted] && _trPressing) c = [c blendedColorWithFraction: 0.2 ofColor: [NSColor blackColor]] ?: c;
      if (![self isEnabled]) c = [c colorWithAlphaComponent: [c alphaComponent] * 0.5];
      /* CSS clamps a radius to half the shorter side. */
      CGFloat r = MIN(_cornerRadius, MIN(NSWidth(frame), NSHeight(frame)) / 2);
      [c set];
      if (r > 0) [[NSBezierPath bezierPathWithRoundedRect: frame xRadius: r yRadius: r] fill];
      else [[NSBezierPath bezierPathWithRect: frame] fill];
    }
  if (_borderColor != nil)
    {
      /* A 1px outline inside the frame (CSS border on a styled button). */
      NSRect b = NSInsetRect(frame, 0.5, 0.5);
      CGFloat r = MIN(MAX(0, _cornerRadius - 0.5), MIN(NSWidth(b), NSHeight(b)) / 2);
      NSBezierPath *p = r > 0 ? [NSBezierPath bezierPathWithRoundedRect: b xRadius: r yRadius: r]
                              : [NSBezierPath bezierPathWithRect: b];
      [p setLineWidth: 1];
      NSColor *c = [self isEnabled] ? _borderColor : [_borderColor colorWithAlphaComponent: [_borderColor alphaComponent] * 0.5];
      [c set];
      [p stroke];
    }
  [self drawInteriorWithFrame: frame inView: view];
}

/* The image (icon=) before the title, or alone (icon-only flat buttons:
   a toast's close, a person's remove); 4pt between them. */
- (NSSize)tr_imageSize
{
  NSImage *img = [self image];
  if (img == nil || [self imagePosition] == NSNoImage) return NSZeroSize;
  return [img size];
}

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
  NSAttributedString *t = [self attributedTitle];
  BOOL imageOnly = [self imagePosition] == NSImageOnly;
  if (imageOnly) t = nil;
  NSSize is = [self tr_imageSize];
  if ([t length] == 0 && is.width <= 0) return;
  /* Dimmed when disabled; pressed, the title keeps its colour (a pressed
     layer shows the press, -drawWithFrame:inView:). */
  BOOL dim = ![self isEnabled];
  if ([t length] && dim)
    {
      NSMutableAttributedString *m = [t mutableCopy];
      NSColor *c = [t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL]
                   ?: [NSColor controlTextColor];
      [m addAttribute: NSForegroundColorAttributeName value: [c colorWithAlphaComponent: 0.6]
                range: NSMakeRange(0, [m length])];
      t = m;
    }
  NSSize s = [t length] ? [t size] : NSZeroSize;
  CGFloat gap = (is.width > 0 && s.width > 0) ? 4 : 0;
  /* A title wider than the button (a nav-item squeezed by its badge) is
     cut at its end with an ellipsis and starts at the leading edge, not
     clipped on both sides around the middle. */
  CGFloat room = NSWidth(frame) - is.width - gap;
  BOOL cut = NO;
  if ([t length] && s.width > room + 0.5 && room > 0)
    {
      NSMutableAttributedString *m = [t mutableCopy];
      NSDictionary *attrs = [t attributesAtIndex: 0 effectiveRange: NULL];
      NSAttributedString *dots = [[NSAttributedString alloc] initWithString: @"\u2026" attributes: attrs];
      NSUInteger keep = [m length];
      while (keep > 0)
        {
          keep--;
          NSMutableAttributedString *c = [[m attributedSubstringFromRange: NSMakeRange(0, keep)] mutableCopy];
          [c appendAttributedString: dots];
          if ([c size].width <= room || keep == 0) { t = c; break; }
        }
      s = [t size];
      cut = YES;
    }
  CGFloat total = is.width + gap + s.width;
  /* The image after the title (right to left: the leading side is the
     right; a cut title then starts there too). */
  BOOL imageAfter = [self imagePosition] == NSImageRight;
  NSTextAlignment align = cut ? (imageAfter ? NSTextAlignmentRight : NSTextAlignmentLeft) : [self alignment];
  CGFloat x = align == NSTextAlignmentLeft || align == NSTextAlignmentNatural ? NSMinX(frame)
            : align == NSTextAlignmentRight ? NSMaxX(frame) - total
            : NSMidX(frame) - total / 2;
  if (!cut && (align == NSTextAlignmentNatural || align == NSTextAlignmentJustified)) x = NSMidX(frame) - total / 2;
  CGFloat textX = imageAfter ? x : x + (is.width > 0 ? is.width + gap : 0);
  if (is.width > 0)
    {
      CGFloat imageX = imageAfter ? x + s.width + gap : x;
      NSRect ir = [view centerScanRect: NSMakeRect(imageX, NSMidY(frame) - is.height / 2, is.width, is.height)];
#ifdef GNUSTEP
      /* The icon in the title's colour: a template is tinted with the
         current colour, which was whatever the last draw left (black, so
         a disclosure's chevron drew black on Adwaita's dark window). */
      NSAttributedString *full = [self attributedTitle];
      NSColor *ic = [full length] ? [full attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] : nil;
      [NSGraphicsContext saveGraphicsState];
      [(ic ?: _titleColor ?: [NSColor controlTextColor]) set];
      BOOL tinted = TRDrawTemplateTinted([self image], ir, dim ? 0.5 : 1.0);
      [NSGraphicsContext restoreGraphicsState];
      if (!tinted)
      [[self image] drawInRect: ir fromRect: NSZeroRect operation: NSCompositeSourceOver
#else
      [[self image] drawInRect: ir fromRect: NSZeroRect operation: NSCompositingOperationSourceOver
#endif
                      fraction: dim ? 0.5 : 1.0 respectFlipped: YES hints: nil];
    }
  if ([t length])
    {
      NSRect r = NSMakeRect(textX, NSMidY(frame) - s.height / 2, s.width, s.height);
      /* drawAtPoint: never wraps; drawInRect: with the text's exact width
         can wrap the last word onto a clipped second line after rounding. */
      [t drawAtPoint: [view centerScanRect: r].origin];
    }
}

- (NSSize)cellSize
{
  NSAttributedString *t = [self imagePosition] == NSImageOnly ? nil : [self attributedTitle];
  NSSize s = [t length] ? [t size] : NSZeroSize;
  NSSize is = [self tr_imageSize];
  CGFloat w = ceil(s.width) + ceil(is.width) + ((is.width > 0 && s.width > 0) ? 4 : 0);
  CGFloat h = MAX(ceil(s.height), ceil(is.height));
  if (_sizesToTitle) return NSMakeSize(w, h);
  return NSMakeSize(w + 8, h + 4);
}

- (void)setTitle:(NSString *)title
{
  if (_titleColor == nil) { [super setTitle: title]; return; }
  NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
  [ps setAlignment: NSTextAlignmentCenter];
  NSDictionary *attrs = @{ NSForegroundColorAttributeName: _titleColor,
                           NSFontAttributeName: [self font] ?: [NSFont systemFontOfSize: 0],
                           NSParagraphStyleAttributeName: ps };
  [self setAttributedTitle: [[NSAttributedString alloc] initWithString: title ?: @"" attributes: attrs]];
}

- (id)copyWithZone:(NSZone *)zone
{
  TRFlatButtonCell *c = [super copyWithZone: zone];
  c->_titleColor = _titleColor;
  c->_fillColor = _fillColor;
  c->_borderColor = _borderColor;
  c->_cornerRadius = _cornerRadius;
  c->_sizesToTitle = _sizesToTitle;
  c->_hidesFocusRing = _hidesFocusRing;
#ifdef GNUSTEP
  /* The tracking rect is this cell's, not the copy's. */
  c->_trHoverTag = 0;
  c->_trHoverView = nil;
  c->_trHoverWindowRect = NSZeroRect;
  c->_trHoverInside = NO;
#endif
  return c;
}

@end

/* ------------------------------------------------------------------ */

@interface TRPlaceholderView : TRBoxView
@end
@implementation TRPlaceholderView
@end

NSString *const TRLoaderDidReloadNotification = @"TRLoaderDidReloadNotification";

#ifndef TR_NO_HOT_RELOAD
/* A box made from a file, watched for changes while hot reload is on. */
@interface TRHotReloadEntry : NSObject
{
@public
  NSString *path;
  NSData *contents;
  __weak id owner;
  __weak TRBoxView *box;
  TRLoadOptions *options;
}
@end
@implementation TRHotReloadEntry
@end

/* The watched boxes: a list of entries each holding its box weakly, not a
   weak-keyed NSMapTable. Enumerating one of those is wrong on libs-base
   1.31.1 (its key enumerator returns a weak key's runtime record, not the
   object) and after a removal on later libs-base (fast enumeration can
   still hand back the removed key); both crashed. A __weak ivar is the
   runtime's, the same on every libs-base. */
static NSMutableArray *gWatched;      /* TRHotReloadEntry */
static NSTimer *gReloadTimer;
static int gHotReload = -1;           /* -1: not decided yet */

static BOOL TRHotReloadOn(void)
{
  if (gHotReload < 0)
    {
      NSString *env = [[[NSProcessInfo processInfo] environment] objectForKey: @"TRELLIS_HOT_RELOAD"];
      gHotReload = ([env length] && ![env isEqualToString: @"0"])
                || [[NSUserDefaults standardUserDefaults] boolForKey: @"TRHotReload"];
    }
  return gHotReload == 1;
}

@interface TRLoader (HotReloadTimer)
+ (void)_hotReloadTick:(NSTimer *)timer;
@end
#endif

@interface TRLoader (TRSampleDepth)
+ (BOOL)applySample:(NSDictionary *)sample toView:(NSView *)root depth:(int)depth error:(NSError **)error;
@end

static NSView *TRFindView(NSString *identifier, NSView *root);

/* YES if an element's unconditional style sets a background or rounded
   corners (what a box would draw). */
static BOOL TRElementPaintsBox(TRMarkupDocument *doc, TRMarkupElement *e)
{
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    {
      if (m.condition != nil) continue;
      TRStyle *st = [TRStyle new];
      [st applyDeclarations: m.declarations error: NULL];
      NSDictionary *o = st.otherDeclarations;
      if (o[@"background-color"] || o[@"background"] || o[@"border-radius"]) return YES;
      NSString *bs = [o[@"border-style"] lowercaseString];
      if (o[@"border-color"] && bs && ![bs isEqualToString: @"none"] && ![bs isEqualToString: @"hidden"]) return YES;
    }
  return NO;
}

/* Sample content for a <virtual>: "items" cycled up to `repeat` times
   the count. An entry {"_repeat": n, "items": [...]} expands in place to
   n rounds of its items (a group of a given size). In strings, "{i}" is
   the item's number in the whole list and "{n}" its number in its run
   (both from 1; "{n:4}" pads to 4 digits); "_template" picks the
   template. Used by trellis-render and Preview. */
@interface TRVirtualSample : NSObject <TRVirtualDataSource>
{
@public
  NSArray *items;
  NSInteger repeat;
  NSMutableArray *runs;      /* [entries, start, count] */
  NSInteger perRound;
}
@end

static char kTRVirtualSampleKey;

@implementation TRVirtualSample
- (void)buildRuns
{
  runs = [NSMutableArray array];
  NSInteger start = 0;
  for (id it in items)
    {
      NSDictionary *d = [it isKindOfClass: [NSDictionary class]] ? it : @{};
      NSArray *sub = [d[@"items"] isKindOfClass: [NSArray class]] && d[@"_repeat"] ? d[@"items"] : nil;
      NSArray *entries = sub ?: @[d];
      NSInteger count = sub ? (NSInteger)[sub count] * MAX([d[@"_repeat"] integerValue], 0) : 1;
      if (count == 0 || [entries count] == 0) continue;
      [runs addObject: @[entries, @(start), @(count)]];
      start += count;
    }
  perRound = start;
}
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box
{
  if (runs == nil) [self buildRuns];
  return perRound * repeat;
}
- (NSDictionary *)itemAt:(NSInteger)i run:(NSInteger *)inRun
{
  if (runs == nil) [self buildRuns];
  if (perRound == 0) return @{};
  NSInteger k = i % perRound;
  for (NSArray *r in runs)
    {
      NSInteger st = [r[1] integerValue], c = [r[2] integerValue];
      if (k < st + c)
        {
          NSArray *entries = r[0];
          if (inRun) *inRun = k - st;
          return entries[(NSUInteger)(k - st) % [entries count]];
        }
    }
  return @{};
}
- (NSString *)virtualBox:(TRVirtualBox *)box templateForItemAtIndex:(NSInteger)i
{
  return [self itemAt: i run: NULL][@"_template"];
}
static NSString *TRSampleString(NSString *s, NSInteger i, NSInteger n)
{
  if ([s rangeOfString: @"{"].location == NSNotFound) return s;
  s = [s stringByReplacingOccurrencesOfString: @"{i}" withString: [NSString stringWithFormat: @"%ld", (long)(i + 1)]];
  s = [s stringByReplacingOccurrencesOfString: @"{n}" withString: [NSString stringWithFormat: @"%ld", (long)(n + 1)]];
  for (int w = 2; w <= 6; w++)
    s = [s stringByReplacingOccurrencesOfString: [NSString stringWithFormat: @"{n:%d}", w]
                                     withString: [NSString stringWithFormat: @"%0*ld", w, (long)(n + 1)]];
  return s;
}
static id TRSampleSubst(id v, NSInteger i, NSInteger n)
{
  if ([v isKindOfClass: [NSString class]]) return TRSampleString(v, i, n);
  if ([v isKindOfClass: [NSDictionary class]])
    {
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      for (id k in v) d[k] = TRSampleSubst(((NSDictionary *)v)[k], i, n);
      return d;
    }
  if ([v isKindOfClass: [NSArray class]])
    {
      NSMutableArray *a = [NSMutableArray array];
      for (id x in v) [a addObject: TRSampleSubst(x, i, n)];
      return a;
    }
  return v;
}
- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  NSInteger n = 0;
  NSDictionary *it = TRSampleSubst([self itemAt: i run: &n], i, n);
  NSError *err = nil;
  if (![TRLoader applySample: it toView: view depth: 1 error: &err])
    NSLog(@"sample item %ld: %@", (long)i, [err localizedDescription]);
}
@end

/* ------------------------------------------------------------------ */
#pragma mark Rich text labels

static NSSet *TRInlineNames(void)
{
  static NSSet *set;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    set = [NSSet setWithObjects: @"b", @"strong", @"i", @"em", @"code", @"a", @"br", @"span", nil];
  });
  return set;
}

/* YES if every child (recursively) is an inline element. */
static BOOL TRAllInline(TRMarkupElement *e)
{
  for (TRMarkupElement *c in e.children)
    if (![TRInlineNames() containsObject: c.name] || !TRAllInline(c)) return NO;
  return YES;
}

/* An inline element's own style (from the stylesheet or style=), on top
   of what it inherits: color, font-weight and font-style only. Runs are
   pieces of one text, so layout properties don't apply to them. */
static void TRApplyRunStyle(TRMarkupDocument *doc, TRMarkupElement *c, NSMutableDictionary *st)
{
  if (doc == nil) return;
  for (TRMatchedDeclarations *m in [doc declarationsForElement: c])
    {
      if (m.condition != nil) continue;
      TRStyle *s = [TRStyle new];
      [s applyDeclarations: m.declarations error: NULL];
      NSDictionary *o = s.otherDeclarations;
      NSString *v;
      if ((v = o[@"color"]) != nil) st[@"color"] = v;
      if ((v = o[@"font-weight"]) != nil)
        {
          if ([v isEqualToString: @"bold"] || [v isEqualToString: @"bolder"] || [v integerValue] >= 600)
            st[@"b"] = @YES;
          else
            [st removeObjectForKey: @"b"];
        }
      if ((v = o[@"font-style"]) != nil)
        {
          if ([v isEqualToString: @"italic"] || [v hasPrefix: @"oblique"]) st[@"i"] = @YES;
          else [st removeObjectForKey: @"i"];
        }
    }
}

/* Flattens rich content into runs {text, b, i, code, color, href,
   action}, collapsing whitespace across run boundaries as HTML does. */
static void TRCollectRuns(TRMarkupDocument *doc, TRMarkupElement *e, NSDictionary *style, NSMutableArray *runs)
{
  for (id piece in e.content)
    {
      if ([piece isKindOfClass: [NSString class]])
        {
          NSMutableDictionary *r = [style mutableCopy];
          r[@"text"] = piece;
          [runs addObject: r];
          continue;
        }
      TRMarkupElement *c = piece;
      NSMutableDictionary *st = [style mutableCopy];
      NSString *n = c.name;
      if ([n isEqualToString: @"br"]) { [runs addObject: @{@"text": @"\n", @"br": @YES}]; continue; }
      if ([n isEqualToString: @"b"] || [n isEqualToString: @"strong"]) st[@"b"] = @YES;
      if ([n isEqualToString: @"i"] || [n isEqualToString: @"em"]) st[@"i"] = @YES;
      if ([n isEqualToString: @"code"]) st[@"code"] = @YES;
      if ([n isEqualToString: @"a"])
        {
          st[@"link"] = @YES;
          if (c.attributes[@"href"]) st[@"href"] = c.attributes[@"href"];
          if (c.attributes[@"action"]) st[@"action"] = c.attributes[@"action"];
        }
      TRApplyRunStyle(doc, c, st);
      TRCollectRuns(doc, c, st, runs);
    }
}

static NSArray *TRCollapseRuns(NSArray *runs)
{
  NSMutableArray *out = [NSMutableArray array];
  BOOL lastSpace = YES;   /* trims the start */
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  for (NSDictionary *r in runs)
    {
      if (r[@"br"]) { [out addObject: r]; lastSpace = YES; continue; }
      NSString *t = r[@"text"];
      NSMutableString *m = [NSMutableString string];
      for (NSUInteger i = 0; i < [t length]; i++)
        {
          unichar c = [t characterAtIndex: i];
          if ([ws characterIsMember: c]) { if (!lastSpace) [m appendString: @" "]; lastSpace = YES; }
          else { [m appendFormat: @"%C", c]; lastSpace = NO; }
        }
      if ([m length] == 0) continue;
      NSMutableDictionary *n = [r mutableCopy];
      n[@"text"] = m;
      [out addObject: n];
    }
  /* trim the end */
  while ([out count])
    {
      NSMutableDictionary *last = [[out lastObject] mutableCopy];
      NSString *t = last[@"text"];
      if (last[@"br"] == nil && [t hasSuffix: @" "])
        {
          t = [t substringToIndex: [t length] - 1];
          if ([t length] == 0) { [out removeLastObject]; continue; }
          last[@"text"] = t;
          [out replaceObjectAtIndex: [out count] - 1 withObject: last];
        }
      break;
    }
  return out;
}

static NSString *const TRRunAttributeName = @"TRRunIndex";

#ifdef GNUSTEP
void TRAdoptFieldCell(NSTextField *f);              /* TRBoxView.m */
NSDictionary *TRCellTypingAttributes(NSCell *cell); /* TRBoxView.m: owned */

@interface NSCell (TRShorten)
- (BOOL)_shouldShortenStringForRect:(NSRect)rect size:(NSSize)size length:(NSUInteger)length;
@end
@protocol TRSegmentItem
- (void)setFrame:(NSRect)frame;
@end

/* gnustep-gui 0.32.0 leaks the typing attributes once per labelled
   segment per draw, and again when a label is truncated (see TRBoxView.m;
   fixed upstream). This cell runs gnustep-gui's own drawing with them
   released, unless a theme has replaced -[NSSegmentedCell drawSegment:
   inFrame:withView:] (Adwaita does): then the theme's runs, as it would
   for any segmented control. */
/* The shared library (or DLL) code at p belongs to; NULL if unknown.
   Windows has no dladdr (password-manager's MSYS2 CLANG64 build). */
static const void *TRModuleOf(const void *p)
{
#ifdef _WIN32
  HMODULE h = NULL;
  if (!GetModuleHandleExA(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                          (LPCSTR)p, &h))
    return NULL;
  return (const void *)h;
#else
  Dl_info d;
  return dladdr(p, &d) ? d.dli_fbase : NULL;
#endif
}

static BOOL TRStockSegmentDrawing(void)
{
  static IMP seen;
  static BOOL stock;
  IMP now = class_getMethodImplementation([NSSegmentedCell class], @selector(drawSegment:inFrame:withView:));
  if (now != seen)
    {
      IMP gui = class_getMethodImplementation([NSSegmentedCell class], @selector(segmentCount));
      const void *mine = TRModuleOf((const void *)now);
      stock = mine != NULL && mine == TRModuleOf((const void *)gui);
      seen = now;
    }
  return stock;
}

/* Set while TRSegmentedCell draws a label itself: its -_drawText:inFrame:
   is for that only. Otherwise the theme's (or gnustep-gui's) runs, as a
   theme that replaces segment drawing calls it (Gumdrop's draws the label
   centred in the whole segment; this override hid it, Daniel). */
static BOOL gTRDrawingStockSegmentLabel;

@interface TRSegmentedCell : NSSegmentedCell
@end

/* The text colour of an action bar's primary segment while its label
   draws (nil otherwise). */
static NSColor *gTRSegmentLabelColor;

/* An <action-bar>'s primary command (0.14): the accent fill, joined to
   its neighbours (square inner edges, rounded outer ends), unless a
   pack's -tr-theme-style hands the look to the theme. */
static NSFont *TRActionBarBold(NSFont *f);
/* While a right-to-left segmented control draws on GNUstep: the control,
   and the index of its last segment. Its cell draws with its segments in
   reverse order (see TRSegmentedCell), so a segment index the drawing
   hands out is a place from the left; the control's own questions (its
   primary, a segment's tone) map it back. */
static __unsafe_unretained NSView *gTRMirroredSegments;
static NSInteger gTRMirroredLast;
static NSInteger TRSegmentIndexForDrawing(NSView *view, NSInteger seg)
{
  return (view != nil && view == gTRMirroredSegments && seg >= 0) ? gTRMirroredLast - seg : seg;
}

static BOOL TRIsPrimarySegment(NSView *view, NSInteger seg)
{
  if (![view isKindOfClass: [TRActionBar class]] || seg != [(TRActionBar *)view trellisPrimarySegment]) return NO;
  return !([view respondsToSelector: @selector(GSThemeStyle)] && [[(id<TRGSThemeStyleGetter>)view GSThemeStyle] length]);
}

static void TRFillPrimarySegment(NSRect frame, BOOL first, BOOL last, NSView *view, CGFloat radius)
{
  NSColor *accent = TRColorFromCSS(@"AccentColor") ?: [NSColor selectedControlColor];
  NSRect r = NSInsetRect(frame, 0, 1);
  if (first) { r.origin.x += 1; r.size.width -= 1; }
  if (last) r.size.width -= 1;
  if (view != nil) r = [view centerScanRect: r];
  CGFloat rad = MIN(radius, NSHeight(r) / 2);
  NSBezierPath *p = [NSBezierPath bezierPath];
  CGFloat x0 = NSMinX(r), x1 = NSMaxX(r), y0 = NSMinY(r), y1 = NSMaxY(r);
  [p moveToPoint: NSMakePoint(x0 + (first ? rad : 0), y0)];
  if (last) [p appendBezierPathWithArcFromPoint: NSMakePoint(x1, y0) toPoint: NSMakePoint(x1, y1) radius: rad];
  else [p lineToPoint: NSMakePoint(x1, y0)];
  if (last) [p appendBezierPathWithArcFromPoint: NSMakePoint(x1, y1) toPoint: NSMakePoint(x0, y1) radius: rad];
  else [p lineToPoint: NSMakePoint(x1, y1)];
  if (first) [p appendBezierPathWithArcFromPoint: NSMakePoint(x0, y1) toPoint: NSMakePoint(x0, y0) radius: rad];
  else [p lineToPoint: NSMakePoint(x0, y1)];
  if (first) [p appendBezierPathWithArcFromPoint: NSMakePoint(x0, y0) toPoint: NSMakePoint(x1, y0) radius: rad];
  else [p lineToPoint: NSMakePoint(x0, y0)];
  [p closePath];
  [accent set];
  [p fill];
}

static NSColor *TRPrimarySegmentTextColor(NSSegmentedCell *cell, NSInteger seg)
{
  NSColor *c = TRColorFromCSS(@"AccentColorText") ?: [NSColor whiteColor];
  return [cell isEnabledForSegment: seg] ? c : [c colorWithAlphaComponent: 0.5];
}
@implementation TRSegmentedCell
/* Segments are buttons in every HIG: libadwaita's linked buttons and
   toggle groups, WinUI's segmented control and Aqua's are as tall as a
   push button. gnustep-gui sizes a segmented cell from its font alone
   (26pt under Adwaita, where a button is 34), so it is at least as tall
   as a bezelled push button of the same font in the current theme. */
- (NSSize)cellSize
{
  NSSize s = [super cellSize];
  static NSButtonCell *probe;
  if (probe == nil)
    {
      probe = [[NSButtonCell alloc] initTextCell: @"M"];
      [probe setBezelStyle: NSRoundedBezelStyle];
      [probe setBordered: YES];
    }
  [probe setFont: [self font]];
  [probe setControlSize: [self controlSize]];
  s.height = MAX(s.height, ceil([probe cellSize].height));
  return s;
}
/* Right to left (dir="rtl"): gnustep-gui lays segments out from the left
   and a theme rounds and separates them by index (Adwaita), so the cell
   draws with its segments in reverse order: the first at the right, the
   ends rounded on the outside. Each segment keeps the frame it was drawn
   in, which gnustep-gui's tracking hits; the order and the selection are
   put back after. Any room the segments don't fill is at the left. */
- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)view
{
  static Ivar itemsIvar, selIvar;
  if (itemsIvar == NULL) itemsIvar = class_getInstanceVariable([NSSegmentedCell class], "_items");
  if (selIvar == NULL) selIvar = class_getInstanceVariable([NSSegmentedCell class], "_selected_segment");
  NSView *cv = [self controlView] ?: view;
  NSMutableArray *items = itemsIvar ? object_getIvar(self, itemsIvar) : nil;
  if (![cv tr_isRightToLeft] || selIvar == NULL || ![items isKindOfClass: [NSMutableArray class]] || [items count] < 2
      || gTRMirroredSegments != nil)
    {
      [super drawInteriorWithFrame: cellFrame inView: view];
      return;
    }
  NSInteger n = (NSInteger)[items count];
  CGFloat fixed = 0;
  BOOL anyFree = NO;
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat w = [self widthForSegment: i];
      if (w > 0) fixed += w; else anyFree = YES;
    }
  NSRect f = cellFrame;
  if (!anyFree && fixed < NSWidth(f))
    f.origin.x += NSWidth(f) - fixed;   /* gnustep-gui stops at the width, not the right edge */
  NSInteger *sel = (NSInteger *)(void *)((char *)(__bridge void *)self + ivar_getOffset(selIvar));
  NSInteger saved = *sel;
  NSArray *order = [items copy];
  [items setArray: [[order reverseObjectEnumerator] allObjects]];
  if (saved >= 0 && saved < n) *sel = n - 1 - saved;
  gTRMirroredSegments = cv;
  gTRMirroredLast = n - 1;
  @try
    {
      [super drawInteriorWithFrame: f inView: view];
    }
  @finally
    {
      gTRMirroredSegments = nil;
      [items setArray: order];
      *sel = saved;
    }
}

- (void)drawSegment:(NSInteger)seg inFrame:(NSRect)frame withView:(NSView *)view
{
  static Ivar items;
  if (items == NULL) items = class_getInstanceVariable([NSSegmentedCell class], "_items");
  NSArray *all = items ? object_getIvar(self, items) : nil;
  BOOL primary = TRIsPrimarySegment([self controlView] ?: view, seg);
  NSInteger last = [self segmentCount] - 1;
  BOOL atLeft = seg == 0, atRight = seg == last;
  if (!TRStockSegmentDrawing() || ![all isKindOfClass: [NSArray class]] || seg < 0 || (NSUInteger)seg >= [all count])
    {
      [super drawSegment: seg inFrame: frame withView: view];
      if (primary)
        {
          /* A theme's own segment drawing: the fill and label over it. */
          TRFillPrimarySegment(frame, atLeft, atRight, view, 5);
          NSString *l = [self labelForSegment: seg];
          if ([l length])
            {
              NSMutableDictionary *at = [TRCellTypingAttributes(self) mutableCopy];
              at[NSForegroundColorAttributeName] = TRPrimarySegmentTextColor(self, seg);
              /* Themes that draw segments themselves (Adwaita) set labels
                 bold, as GNOME's buttons: so does this one. */
              NSFont *f = at[NSFontAttributeName] ?: [self font];
              if (f) at[NSFontAttributeName] = TRActionBarBold(f);
              NSSize sz = [l sizeWithAttributes: at];
              [l drawInRect: NSMakeRect(NSMidX(frame) - sz.width / 2, NSMidY(frame) - sz.height / 2, sz.width, sz.height)
             withAttributes: at];
            }
        }
      return;
    }
  id segment = all[(NSUInteger)seg];
  if ([segment respondsToSelector: @selector(setFrame:)]) [(id<TRSegmentItem>)segment setFrame: frame];
  NSString *label = [self labelForSegment: seg];
  NSImage *image = [self imageForSegment: seg];
  [[GSTheme theme] drawSegmentedControlSegment: self
                                     withFrame: frame
                                        inView: [self controlView]
                                         style: [self segmentStyle]
                                         state: [self isSelectedForSegment: seg] ? GSThemeSelectedState : GSThemeNormalState
                                   roundedLeft: atLeft
                                  roundedRight: atRight];
  if (primary) TRFillPrimarySegment(frame, atLeft, atRight, view, 1.5);   /* the stock bezel is square */
  /* The whole segment: -_drawText:inFrame: places the label by the
     cell's alignment (centred) and shortens it to fit. gnustep-gui also
     centred it here first, which put every label right of centre
     (Daniel; the libs-gui fix drops it the same way). */
  if (label)
    {
      gTRDrawingStockSegmentLabel = YES;
      gTRSegmentLabelColor = primary ? TRPrimarySegmentTextColor(self, seg) : nil;
      [self _drawText: label inFrame: frame];
      gTRSegmentLabelColor = nil;
      gTRDrawingStockSegmentLabel = NO;
    }
  if (image)
    {
      NSSize size = [image size];
      NSRect r = NSMakeRect(MAX(NSMidX(frame) - size.width / 2, 0), MAX(NSMidY(frame) - size.height / 2, 0), size.width, size.height);
      if (view != nil) r = [view centerScanRect: r];
      if (!TRDrawTemplateTinted(image, r, 1.0))
        [image drawInRect: r fromRect: NSZeroRect operation: NSCompositeSourceOver fraction: 1.0];
    }
}

- (void)_drawText:(NSString *)text inFrame:(NSRect)frame
{
  if (!gTRDrawingStockSegmentLabel)
    {
      [super _drawText: text inFrame: frame];
      return;
    }
  if (text == nil) return;
  NSDictionary *attributes = TRCellTypingAttributes(self);
  if (gTRSegmentLabelColor)
    {
      NSMutableDictionary *m = [attributes mutableCopy];
      m[NSForegroundColorAttributeName] = gTRSegmentLabelColor;
      attributes = m;
    }
  NSSize size = [text sizeWithAttributes: attributes];
  if ([self respondsToSelector: @selector(_shouldShortenStringForRect:size:length:)]
      && [self _shouldShortenStringForRect: frame size: size length: [text length]])
    {
      [self _drawAttributedText: [[NSAttributedString alloc] initWithString: text attributes: attributes] inFrame: frame];
      return;
    }
  /* Centred on the text's height, as gnustep-gui does. */
  frame.origin.y = NSMidY(frame) - size.height / 2;
  frame.size.height = size.height;
  [text drawInRect: frame withAttributes: attributes];
}
@end
#endif

/* A <button> with drag-action= or draggable=. */
@interface TRDragButton : NSButton
@end
@implementation TRDragButton
- (void)mouseDown:(NSEvent *)event
{
  if (!TRDragButtonPress(self, event)) [super mouseDown: event];
}
@end

#ifndef GNUSTEP
/* Cocoa draws a segmented control in order: a segment draws as itself. */
static NSInteger TRSegmentIndexForDrawing(NSView *view, NSInteger seg) { (void)view; return seg; }
#endif

BOOL TRPressAlreadyReleased(NSEvent *down);
void TRConsumeLooseRelease(void);
#ifdef GNUSTEP
void TRUpdateFocusRing(NSWindow *w);
#endif

@implementation TRSegmentedControl
{
  NSInteger _keySegment;   /* the segment the keyboard marks, while focused; -1 */
@protected
  BOOL _keyPress;          /* inside a press from the keyboard */
}
#ifdef GNUSTEP
+ (Class)cellClass { return [TRSegmentedCell class]; }
#endif

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame])) _keySegment = -1;
  return self;
}

/* ---- The keyboard (0.14; mail-client: Tab reached an <action-bar>,
   then nothing could be pressed: gnustep-gui's segmented control has no
   keys). Left and Right move a mark between enabled segments (mirrored
   right to left), Home and End go to the ends, Space, Return and Enter
   press the marked one, as they press a focused button; any other key
   goes on up the responder chain (an app's list keys). Only the marked
   segment shows focus. */

- (BOOL)acceptsFirstResponder { return [self isEnabled]; }

/* Overridden by an action bar, whose More menu may be open. */
- (BOOL)tr_menuTakesKey:(NSEvent *)event { return NO; }
- (void)tr_closeOverflow { }

- (BOOL)tr_segmentUsable:(NSInteger)i
{
  return i >= 0 && i < [self segmentCount] && [self isEnabledForSegment: i];
}

- (void)tr_markSegment:(NSInteger)i
{
  if (i == _keySegment) return;
  _keySegment = i;
  [self setNeedsDisplay: YES];
#ifdef GNUSTEP
  TRUpdateFocusRing([self window]);
#endif
}

- (BOOL)becomeFirstResponder
{
  BOOL ok = [super becomeFirstResponder];
  if (ok)
    {
      NSInteger start = [self selectedSegment];
      if (![self tr_segmentUsable: start])
        for (start = 0; start < [self segmentCount] && ![self tr_segmentUsable: start]; start++) ;
      [self tr_markSegment: start < [self segmentCount] ? start : -1];
    }
  return ok;
}

- (BOOL)resignFirstResponder
{
  BOOL ok = [super resignFirstResponder];
  if (ok)
    {
      [self tr_closeOverflow];
      [self tr_markSegment: -1];
    }
  return ok;
}

- (NSInteger)trellisFocusedSegment
{
  if (_keySegment >= [self segmentCount]) _keySegment = -1;
  return _keySegment;
}

- (NSInteger)tr_usableFrom:(NSInteger)i step:(NSInteger)step
{
  for (NSInteger j = i + step; j >= 0 && j < [self segmentCount]; j += step)
    if ([self tr_segmentUsable: j]) return j;
  return i;
}



- (void)keyDown:(NSEvent *)event
{
  if ([self tr_menuTakesKey: event]) return;
  NSString *k = [event charactersIgnoringModifiers];
  NSUInteger mods = [event modifierFlags] & (NSCommandKeyMask | NSControlKeyMask | NSAlternateKeyMask);
  unichar c = [k length] == 1 ? [k characterAtIndex: 0] : 0;
  NSInteger cur = [self trellisFocusedSegment], n = [self segmentCount];
  BOOL rtl = [self tr_isRightToLeft];
  if (mods == 0 && n > 0)
    switch (c)
      {
      case NSRightArrowFunctionKey:
      case NSLeftArrowFunctionKey:
        {
          NSInteger step = (c == NSRightArrowFunctionKey) != rtl ? 1 : -1;
          [self tr_markSegment: cur < 0 ? [self tr_usableFrom: step > 0 ? -1 : n step: step] : [self tr_usableFrom: cur step: step]];
          return;
        }
      case NSHomeFunctionKey: [self tr_markSegment: [self tr_usableFrom: -1 step: 1]]; return;
      case NSEndFunctionKey: [self tr_markSegment: [self tr_usableFrom: n step: -1]]; return;
      case '\r':
      case 3:   /* Enter */
        /* As a focused button takes them (password-manager); with no
           segment marked, Return goes on up (a default button). */
        if (![self tr_segmentUsable: cur]) break;
        /* fall through */
      case ' ':
        if ([self tr_segmentUsable: cur])
          {
            _keyPress = YES;
            [self tr_clickSegment: cur];
            _keyPress = NO;
          }
        return;
      default: break;
      }
  [[self nextResponder] keyDown: event];
}

/* Where a segment draws (bounds coordinates), as -tr_segmentAtPoint:
   finds them. */
- (NSRect)tr_rectForSegment:(NSInteger)seg
{
  NSInteger n = [self segmentCount];
  CGFloat fixed = 0;
  NSInteger free = 0;
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat w = [self widthForSegment: i];
      if (w > 0) fixed += w; else free++;
    }
  CGFloat share = free ? MAX(0, (NSWidth([self bounds]) - fixed) / free) : 0;
  CGFloat x = NSMinX([self bounds]);
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat w = [self widthForSegment: i];
      if (w <= 0) w = share;
      if (i == seg)
        {
          NSRect r = NSMakeRect(x, NSMinY([self bounds]), w, NSHeight([self bounds]));
          if ([self tr_mirrorsSegments]) r.origin.x = NSMinX([self bounds]) + NSMaxX([self bounds]) - NSMaxX(r);
          return r;
        }
      x += w;
    }
  return [self bounds];
}

/* GNUstep's segmented control never mirrors: right to left, TRSegmentedCell
   draws each segment at its mirror image (Cocoa's mirrors itself). */
- (BOOL)tr_mirrorsSegments
{
#ifdef GNUSTEP
  return [self tr_isRightToLeft];
#else
  return NO;
#endif
}

/* The focus ring: round the marked segment, else the control. */
- (NSRect)trellisFocusRingRect
{
  NSInteger k = [self trellisFocusedSegment];
  return k >= 0 ? [self tr_rectForSegment: k] : [self bounds];
}

- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  NSFont *f = [self font] ?: [NSFont systemFontOfSize: 0];
  NSFont *bold = [[NSFontManager sharedFontManager] convertFont: f toHaveTrait: NSBoldFontMask];
  CGFloat widest = 0;
  NSInteger n = [self segmentCount];
  for (NSInteger i = 0; i < n; i++)
    {
      NSString *l = [self labelForSegment: i] ?: @"";
      for (NSFont *font in bold ? @[f, bold] : @[f])
        widest = MAX(widest, [l sizeWithAttributes: @{NSFontAttributeName: font}].width);
    }
  NSSize cell = TRCellSize([self cell]);
  CGFloat h = MAX(cell.height, ceil([f ascender] - [f descender]) + 8);
  /* A theme style whose items are each their own label's width
     (WinUITheme's SelectorBar): the theme's cell measures them. */
  if ([self respondsToSelector: @selector(GSThemeStyle)]
      && [[(id<TRGSThemeStyleGetter>)self GSThemeStyle] isEqualToString: @"selector-bar"] && cell.width > 0)
    return NSMakeSize(ceil(cell.width), MAX(h, 24));
  /* Labelled segments share the widest label's width; a segment with a
     width set (an icon-only one: 34pt) keeps it, and an image counts
     where there's no label (adwaita: an icon switcher was clipped). */
  CGFloat w = 2;
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat fixed = [self widthForSegment: i];
      if (fixed > 0) { w += fixed; continue; }
      CGFloat content = ceil(widest);
      NSImage *img = [self imageForSegment: i];
      if (img && [[self labelForSegment: i] length] == 0) content = MAX(content, ceil([img size].width));
      w += content + 24;
    }
  return NSMakeSize(MAX(w, cell.width), MAX(h, 24));
}

/* The segment under a point (bounds coordinates): by the set widths, the
   rest sharing what's left equally (as the cell draws them). */
- (NSInteger)tr_segmentAtPoint:(NSPoint)p
{
  NSInteger n = [self segmentCount];
  if (n <= 0 || !NSPointInRect(p, [self bounds])) return -1;
  if ([self tr_mirrorsSegments]) p.x = NSMinX([self bounds]) + NSMaxX([self bounds]) - p.x;
  CGFloat fixed = 0;
  NSInteger free = 0;
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat w = [self widthForSegment: i];
      if (w > 0) fixed += w; else free++;
    }
  CGFloat share = free ? MAX(0, (NSWidth([self bounds]) - fixed) / free) : 0;
  CGFloat x = NSMinX([self bounds]);
  for (NSInteger i = 0; i < n; i++)
    {
      CGFloat w = [self widthForSegment: i];
      if (w <= 0) w = share;
      if (p.x < x + w) return i;
      x += w;
    }
  return -1;
}

/* A click on a segment, done here: select it (one), toggle it (any), or
   neither (momentary), then send the action. */
- (void)tr_clickSegment:(NSInteger)i
{
  if (i < 0 || ![self isEnabled] || ![self isEnabledForSegment: i]) return;
  NSSegmentSwitchTracking mode = [[self cell] trackingMode];
  if (mode == NSSegmentSwitchTrackingSelectAny) [self setSelected: ![self isSelectedForSegment: i] forSegment: i];
  else [self setSelectedSegment: i];
  [self sendAction: [self action] to: [self target]];
  if (mode == NSSegmentSwitchTrackingMomentary) [self setSelected: NO forSegment: i];
}

/* A press whose release reached the app first (libs-back: the first
   press waits on gdnc and the X queue hands over the release before it;
   mail-client: xdotool click 1 was lost on an <action-bar>), or the press
   that activates the app: the tracking loop would wait for a release
   that already went. As TRButtonMouseDown does for buttons: the click is
   over, so act on it now. Otherwise AppKit tracks as usual. */
/* After a click, the keyboard mark goes where the click went
   (password-manager: the click that focused the control marked the
   segment selected before it, so the ring sat on the old one until an
   arrow key). A control that picks one marks its selection; others (any,
   momentary, an action bar) the clicked segment. Only while focused. */
- (void)tr_markAfterClickAt:(NSInteger)clicked
{
  if ([[self window] firstResponder] != self) return;
  NSInteger i = clicked;
  if ([[self cell] trackingMode] == NSSegmentSwitchTrackingSelectOne && [self tr_segmentUsable: [self selectedSegment]])
    i = [self selectedSegment];
  if ([self tr_segmentUsable: i]) [self tr_markSegment: i];
}

- (void)mouseDown:(NSEvent *)event
{
  BOOL released = TRPressAlreadyReleased(event);
  if (released || TRAppJustActivated())
    {
      NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
      if (released) TRConsumeLooseRelease();
#ifdef GNUSTEP   /* on macOS the app is never "just activated" here: TRAppJustActivated */
      else
        {
          /* Activating: as a button's activating click (TRActivatingClick),
             with the segment pressed as the button: a press held past half
             a second and let go off that segment isn't a click. */
          if (![self isEnabled]) return;
          NSInteger pressed = [self tr_segmentAtPoint: p];
          __unsafe_unretained TRSegmentedControl *me = self;
          BOOL click = TRTrackActivatingPress(self, event,
                                              ^BOOL (NSPoint q) { return [me tr_segmentAtPoint: q] == pressed; },
                                              ^(BOOL inside) { (void)inside; }, &p);
          if (!click) return;
        }
#endif
      NSInteger i = [self tr_segmentAtPoint: p];
      [self tr_clickSegment: i];
      [self tr_markAfterClickAt: i];
      return;
    }
  NSInteger down = [self tr_segmentAtPoint: [self convertPoint: [event locationInWindow] fromView: nil]];
  [super mouseDown: event];
  [self tr_markAfterClickAt: down];
}

- (NSArray<NSString *> *)selectedTitles
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSInteger i = 0; i < [self segmentCount]; i++)
    if ([self isSelectedForSegment: i]) [a addObject: [self labelForSegment: i] ?: @""];
  return a;
}

- (void)setSelectedTitles:(NSArray<NSString *> *)titles
{
  /* Clear first, then pick: on a pick-one control, a NO for a later
     segment cleared the one just picked (mail-client). Pick-one takes
     the first segment named, as the selected segment themes draw. */
  NSInteger n = [self segmentCount], first = -1;
  for (NSInteger i = 0; i < n; i++)
    if (first < 0 && [titles containsObject: [self labelForSegment: i] ?: @""]) first = i;
  for (NSInteger i = 0; i < n; i++)
    if ([self isSelectedForSegment: i] && ![titles containsObject: [self labelForSegment: i] ?: @""]) [self setSelected: NO forSegment: i];
  if ([[self cell] trackingMode] == NSSegmentSwitchTrackingSelectOne)
    {
      if (first >= 0) [self setSelectedSegment: first];
      return;
    }
  for (NSInteger i = 0; i < n; i++)
    if ([titles containsObject: [self labelForSegment: i] ?: @""]) [self setSelected: YES forSegment: i];
}

@end

/* ------------------------------------------------------------------ */

void TRSetActionArgument(NSView *view, NSString *argument);

/* tone= on an <action-bar> command: the state names (--tr-state-*). */
NSArray<NSString *> *TRActionBarTones(void)
{
  return @[ @"neutral", @"info", @"accent", @"success", @"warning", @"error", @"draft", @"attention" ];
}

/* key= as AppKit has it. The mask is always set: gnustep-gui's buttons
   start with none, though it documents Command, and a bare "s" would
   press them. Command, never Control: the user's defaults say which keys
   those are. */
static NSString *TRKeyFromMarkup(NSString *text, NSEventModifierFlags *mask, NSString **why)
{
  TRKeyModifiers m = 0;
  NSString *k = TRParseKey(text, &m, why);
  *mask = ((m & TRKeyShift) ? NSEventModifierFlagShift : 0) | ((m & TRKeyAlt) ? NSEventModifierFlagOption : 0)
        | ((m & TRKeyCommand) ? NSEventModifierFlagCommand : 0);
  return k;
}

/* Indexes of an action bar's items (the context): more priority= first,
   equal ones in order. */
static NSInteger TRCompareByPriority(id a, id b, void *context)
{
  NSArray *items = (__bridge NSArray *)context;
  NSInteger pa = [items[[a unsignedIntegerValue]][@"priority"] integerValue], pb = [items[[b unsignedIntegerValue]][@"priority"] integerValue];
  return pa > pb ? NSOrderedAscending : pa < pb ? NSOrderedDescending : [(NSNumber *)a compare: b];
}

@implementation TRActionBar
{
  NSArray<NSDictionary *> *_items;   /* title, image, action, arg, enabled, primary */
  __weak id _owner;
  NSArray<NSNumber *> *_shown, *_hidden;   /* item indexes */
  NSMenu *_menu;
  BOOL _applied;
  NSString *_moreTone;
  NSPopUpButtonCell *_morePopUp;   /* More opened from the keyboard (GNUstep) */
}

- (void)tr_setMoreTone:(NSString *)tone { _moreTone = [tone copy]; }

static CGFloat TRActionBarToken(NSString *name, CGFloat dflt)
{
  NSString *v = [TRMarkupDocument builtinCustomProperties][name];
  return [v length] ? MAX(0, [v doubleValue]) : dflt;
}

- (void)tr_setItems:(NSArray<NSDictionary *> *)items owner:(id)owner
{
  _items = [items copy];
  _owner = owner;
  [[self cell] setTrackingMode: NSSegmentSwitchTrackingMomentary];
  [self setTarget: self];
  [self setAction: @selector(tr_segmentClicked:)];
  _applied = NO;
  [self tr_fitWidth: CGFLOAT_MAX];
}

static NSFont *TRActionBarBold(NSFont *f)
{
  return [[NSFontManager sharedFontManager] convertFont: f toHaveTrait: NSBoldFontMask] ?: f;
}

/* A segment's own width: its label in the bold face too (themes draw
   either), plus an image; an image alone is 34pt (libadwaita's linked
   image buttons). */
- (CGFloat)tr_widthOfTitle:(NSString *)title image:(NSImage *)image
{
  NSFont *f = [self font] ?: [NSFont systemFontOfSize: 0];
  CGFloat w = 0;
  for (NSFont *font in @[ f, TRActionBarBold(f) ])
    w = MAX(w, [title ?: @"" sizeWithAttributes: @{NSFontAttributeName: font}].width);
  if ([title length] == 0) return image ? 34 : 24;
  return ceil(w) + 2 * TRActionBarToken(@"--tr-action-bar-item-padding", 12);
}

- (CGFloat)tr_widthOfItem:(NSUInteger)i
{
  NSString *t = _items[i][@"title"];
  return [self tr_widthOfTitle: t image: [t length] ? nil : _items[i][@"image"]];
}

- (CGFloat)tr_moreWidth { return [self tr_widthOfTitle: @"More" image: nil]; }

/* Which commands show at a width: all if they fit; else, in order, as
   many as fit beside More, the primary always. Returns the bar's width. */
- (CGFloat)tr_arrangeForWidth:(CGFloat)width shown:(NSArray **)shownOut hidden:(NSArray **)hiddenOut
{
  NSUInteger n = [_items count];
  CGFloat seam = TRActionBarToken(@"--tr-action-bar-seam", 0);
  CGFloat all = 2 + (n > 1 ? seam * (n - 1) : 0);
  for (NSUInteger i = 0; i < n; i++) all += [self tr_widthOfItem: i];
  NSMutableArray *shown = [NSMutableArray array], *hidden = [NSMutableArray array];
  if (all <= width + 0.5 || n == 0)
    {
      for (NSUInteger i = 0; i < n; i++) [shown addObject: @(i)];
      if (shownOut) *shownOut = shown;
      if (hiddenOut) *hiddenOut = hidden;
      return all;
    }
  /* The primary always; then by priority= (higher stays longer), equal
     ones in order, until one doesn't fit. Shown in markup order. */
  NSUInteger primary = NSNotFound;
  for (NSUInteger i = 0; i < n; i++) if ([_items[i][@"primary"] boolValue]) { primary = i; break; }
  NSMutableIndexSet *keep = [NSMutableIndexSet indexSet];
  CGFloat used = 2 + [self tr_moreWidth];
  if (primary != NSNotFound) { [keep addIndex: primary]; used += [self tr_widthOfItem: primary] + seam; }
  NSMutableArray *order = [NSMutableArray array];
  for (NSUInteger i = 0; i < n; i++) if (i != primary) [order addObject: @(i)];
  [order sortUsingFunction: TRCompareByPriority context: (__bridge void *)_items];
  for (NSNumber *i in order)
    {
      CGFloat w = [self tr_widthOfItem: [i unsignedIntegerValue]] + seam;
      if (used + w > width + 0.5) break;
      [keep addIndex: [i unsignedIntegerValue]];
      used += w;
    }
  for (NSUInteger i = 0; i < n; i++) [([keep containsIndex: i] ? shown : hidden) addObject: @(i)];
  if (shownOut) *shownOut = shown;
  if (hiddenOut) *hiddenOut = hidden;
  return used;
}

- (void)tr_fitWidth:(CGFloat)width
{
  NSArray *shown = nil, *hidden = nil;
  [self tr_arrangeForWidth: width shown: &shown hidden: &hidden];
  if (_applied && [shown isEqual: _shown] && [hidden isEqual: _hidden]) return;
  _shown = shown;
  _hidden = hidden;
  _applied = YES;
  BOOL more = [hidden count] > 0;
  NSInteger count = (NSInteger)[shown count] + (more ? 1 : 0);
  CGFloat seam = TRActionBarToken(@"--tr-action-bar-seam", 0);
  [self setSegmentCount: count];
  id cell = [self cell];
  BOOL tips = [cell respondsToSelector: @selector(setToolTip:forSegment:)];
  for (NSInteger s = 0; s < (NSInteger)[shown count]; s++)
    {
      NSDictionary *it = _items[[shown[(NSUInteger)s] unsignedIntegerValue]];
      NSString *title = it[@"title"] ?: @"";
      [self setLabel: title forSegment: s];
      /* A titled command shows its title; its icon is for More's menu
         (a segment draws an image over its label). An icon alone shows. */
      NSImage *img = [title length] ? nil : it[@"image"];
      [self setImage: img forSegment: s];
      [self setWidth: [self tr_widthOfTitle: title image: img] + (s < count - 1 ? seam : 0) forSegment: s];
      [self setEnabled: [it[@"enabled"] boolValue] forSegment: s];
      if (tips) [cell setToolTip: it[@"tooltip"] ?: title forSegment: s];
    }
  _menu = nil;
  if (more)
    {
      NSInteger s = count - 1;
      [self setLabel: @"More" forSegment: s];
      [self setImage: nil forSegment: s];
      [self setWidth: [self tr_moreWidth] forSegment: s];
      [self setEnabled: YES forSegment: s];
      if (tips) [cell setToolTip: @"More" forSegment: s];
      _menu = [[NSMenu alloc] initWithTitle: @"More"];
      [_menu setAutoenablesItems: NO];
      for (NSNumber *i in hidden)
        {
          NSDictionary *it = _items[[i unsignedIntegerValue]];
          NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: it[@"title"] ?: @""
                                                      action: NSSelectorFromString(it[@"action"])
                                                keyEquivalent: @""];
          [mi setTarget: _owner];
          if (it[@"arg"]) [mi setRepresentedObject: it[@"arg"]];
          if (it[@"image"]) [mi setImage: it[@"image"]];
          [mi setEnabled: [it[@"enabled"] boolValue]];
          [_menu addItem: mi];
        }
    }
  [self setNeedsDisplay: YES];
}

- (NSSize)trellisSizeForWidth:(CGFloat)width
{
  NSSize s = [super trellisSizeForWidth: width];
  return NSMakeSize([self tr_arrangeForWidth: width shown: NULL hidden: NULL], s.height);
}

/* No wider than its segments: a bar given more room (flex: 1) keeps its
   own width, at the start, as a theme paints its silhouette to the
   view's bounds (mail-client: Cromatica stretched the last segment). */
- (CGFloat)tr_clampedWidth:(CGFloat)width
{
  if (_items == nil) return width;
  return MIN(width, ceil([self tr_arrangeForWidth: width shown: NULL hidden: NULL]));
}

- (void)setFrameSize:(NSSize)size
{
  size.width = [self tr_clampedWidth: size.width];
  [super setFrameSize: size];
  if (_items) [self tr_fitWidth: size.width];
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize:. */
- (void)setFrame:(NSRect)frame
{
  CGFloat w = [self tr_clampedWidth: NSWidth(frame)];
  if ([self tr_isRightToLeft]) frame.origin.x += NSWidth(frame) - w;
  frame.size.width = w;
  [super setFrame: frame];
  if (_items) [self tr_fitWidth: w];
}

/* The theme's colour for a segment, by what its command does (tone=,
   one of the state names); More's is the bar's more-tone=. Nil: none. */
- (NSString *)trellisToneForSegment:(NSInteger)segment
{
  segment = TRSegmentIndexForDrawing(self, segment);
  if (segment < 0) return nil;
  if ((NSUInteger)segment < [_shown count]) return _items[[_shown[(NSUInteger)segment] unsignedIntegerValue]][@"tone"];
  return (_menu && segment == [self segmentCount] - 1) ? _moreTone : nil;
}

- (NSInteger)trellisPrimarySegment
{
  for (NSUInteger s = 0; s < [_shown count]; s++)
    if ([_items[[_shown[s] unsignedIntegerValue]][@"primary"] boolValue]) return TRSegmentIndexForDrawing(self, (NSInteger)s);
  return -1;
}

- (NSArray<NSString *> *)tr_titles:(NSArray *)indexes
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSNumber *i in indexes) [a addObject: _items[[i unsignedIntegerValue]][@"title"] ?: @""];
  return a;
}
- (NSArray<NSString *> *)trellisVisibleTitles { return [self tr_titles: _shown]; }
- (NSArray<NSString *> *)trellisOverflowTitles { return [self tr_titles: _hidden]; }
- (NSMenu *)trellisOverflowMenu { return _menu; }

- (void)tr_segmentClicked:(id)sender
{
  [self trellisActivateSegment: [self selectedSegment]];
}

/* More from the keyboard (GNUstep). The menu is a pull-down attached
   under the segment; while it's open the bar takes every key: Up, Down,
   Home and End move over choosable items, Return, Enter or Space choose,
   Escape closes. Focus stays on the bar, marked on More. */
- (NSMenu *)trellisOpenOverflowMenu
{
  NSMenu *m = [_morePopUp menu];
  return [[[m menuRepresentation] window] isVisible] ? m : nil;
}

- (void)tr_closeOverflow
{
  if (_morePopUp == nil) return;
  if ([[[[_morePopUp menu] menuRepresentation] window] isVisible]) [_morePopUp dismissPopUp];
  _morePopUp = nil;
}

#ifdef GNUSTEP
- (void)tr_openOverflowFromKeyboard:(NSInteger)segment
{
  [self tr_closeOverflow];
  NSPopUpButtonCell *pc = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES];
  [[pc menu] setAutoenablesItems: NO];
  [pc addItemWithTitle: @"More"];
  for (NSMenuItem *mi in [_menu itemArray]) [[pc menu] addItem: [mi copy]];
  [pc setFont: [self font]];
  /* Below the bar (mail-client: a new cell's default edge put it over
     what's above, on an unflipped bar). */
  [pc setPreferredEdge: [self isFlipped] ? NSMaxYEdge : NSMinYEdge];
  _morePopUp = pc;
  [pc attachPopUpWithFrame: [self tr_rectForSegment: segment] inView: self];
  NSMenuView *mv = (NSMenuView *)[[pc menu] menuRepresentation];
  for (NSInteger j = 1; j < [[pc menu] numberOfItems]; j++)
    if (TRMenuChoosable([pc menu], j)) { [mv setHighlightedItemIndex: j]; break; }
}

/* Key equivalents run before keyDown:, so a window's Escape button
   (Mail's drawer Close) took Escape while More's menu was open. */
- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  if ([self trellisOpenOverflowMenu] != nil && [event type] == NSKeyDown) return [self tr_menuTakesKey: event];
  /* key= (0.18), in the bar or under More alike. */
  NSEventModifierFlags all = NSEventModifierFlagShift | NSEventModifierFlagControl
                           | NSEventModifierFlagOption | NSEventModifierFlagCommand;
  for (NSDictionary *it in _items)
    if (it[@"key"] && [[event charactersIgnoringModifiers] isEqualToString: it[@"key"]]
        && ([event modifierFlags] & all) == [it[@"key-mask"] unsignedIntegerValue] && [self tr_sendItem: it]) return YES;
  return [super performKeyEquivalent: event];
}

- (BOOL)tr_menuTakesKey:(NSEvent *)event
{
  NSMenu *m = [self trellisOpenOverflowMenu];
  if (m == nil) { _morePopUp = nil; return NO; }
  NSInteger chosen = TRMenuKey(m, event);
  if (chosen != NSNotFound)
    {
      [self tr_closeOverflow];
      if (chosen > 0) [m performActionForItemAtIndex: chosen];
    }
  /* Any other key: swallowed while the menu is open. */
  return YES;
}
#endif

/* A click handled by TRSegmentedControl (an instant or activating one). */
- (void)tr_clickSegment:(NSInteger)i
{
  if (i < 0 || ![self isEnabled]) return;
  [self trellisActivateSegment: i];
}

- (NSRect)trellisFocusRingRect
{
  if ([self trellisFocusedSegment] >= 0) return [super trellisFocusRingRect];
  CGFloat w = 0;
  for (NSInteger s = 0; s < [self segmentCount]; s++) w += [self widthForSegment: s];
  NSRect b = [self bounds];
  if (w <= 0 || w + 2 >= NSWidth(b)) return b;
  return NSMakeRect(NSMinX(b), NSMinY(b), w + 2, NSHeight(b));
}

- (NSArray<NSDictionary *> *)trellisCommands
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSDictionary *it in _items)
    {
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      for (NSString *k in @[ @"title", @"action", @"arg", @"icon", @"enabled", @"primary", @"tone", @"priority" ])
        if (it[k]) d[k] = it[k];
      [a addObject: d];
    }
  return a;
}

- (void)tr_reapply
{
  _applied = NO;
  [self tr_fitWidth: NSWidth([self frame]) > 0 ? NSWidth([self frame]) : CGFLOAT_MAX];
}

- (NSUInteger)tr_setValue:(id)value forKey:(NSString *)key action:(NSString *)action index:(NSUInteger)index
{
  NSMutableArray *items = [_items mutableCopy];
  NSUInteger changed = 0;
  for (NSUInteger i = 0; i < [items count]; i++)
    {
      if (index != NSNotFound && i != index) continue;
      if (action && ![items[i][@"action"] isEqual: action]) continue;
      NSMutableDictionary *it = [items[i] mutableCopy];
      if (value) it[key] = value; else [it removeObjectForKey: key];
      items[i] = it;
      changed++;
    }
  if (changed) { _items = items; [self tr_reapply]; }
  return changed;
}

- (void)setTrellisCommandEnabled:(BOOL)enabled atIndex:(NSUInteger)index
{
  if (index < [_items count]) [self tr_setValue: @(enabled) forKey: @"enabled" action: nil index: index];
}

- (NSUInteger)setTrellisCommandsEnabled:(BOOL)enabled forAction:(NSString *)action
{
  return [self tr_setValue: @(enabled) forKey: @"enabled" action: action index: NSNotFound];
}

- (NSUInteger)setTrellisCommandArgument:(NSString *)arg forAction:(NSString *)action
{
  return [self tr_setValue: [arg copy] forKey: @"arg" action: action index: NSNotFound];
}

- (BOOL)tr_sendItem:(NSDictionary *)it
{
  if (![it[@"enabled"] boolValue] || [it[@"action"] length] == 0) return NO;
  TRSetActionArgument(self, it[@"arg"]);
  [NSApp sendAction: NSSelectorFromString(it[@"action"]) to: _owner from: self];
  TRSetActionArgument(self, nil);
  return YES;
}

- (void)trellisActivateSegment:(NSInteger)segment
{
  /* GNUstep's momentary tracking leaves the segment selected: clear it
     first, as the command may rebuild or resize the bar (mail-client: the
     highlight stayed, then sat on another command after a resize). */
  for (NSInteger s = 0; s < [self segmentCount]; s++)
    if ([self isSelectedForSegment: s]) [self setSelected: NO forSegment: s];
  [self setNeedsDisplay: YES];
  if (segment < 0) return;
  if ((NSUInteger)segment < [_shown count])
    {
      [self tr_sendItem: _items[[_shown[(NSUInteger)segment] unsignedIntegerValue]]];
      return;
    }
  if (_menu == nil || segment != [self segmentCount] - 1) return;
#ifdef GNUSTEP
  /* From the keyboard: a pull-down under More that the bar drives, as
     TRMenuButton's (gnustep-gui's -popUpMenuPositioningItem:… only places
     the menu, with no loop for keys: mail-client, Space on More showed
     nothing). */
  if (_keyPress)
    {
      [self tr_openOverflowFromKeyboard: segment];
      return;
    }
#endif
  /* More: its menu under the segment (the event's, for a click). */
  NSEvent *ev = [NSApp currentEvent];
  if (ev && ([ev type] == NSLeftMouseDown || [ev type] == NSLeftMouseUp))
    [NSMenu popUpContextMenu: _menu withEvent: ev forView: self];
  else
    {
      CGFloat x = NSMinX([self tr_rectForSegment: segment]) + 1;
      [_menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(x, [self isFlipped] ? NSHeight([self bounds]) : 0) inView: self];
    }
}

@end

/* ------------------------------------------------------------------ */

@implementation TRRichLabel
{
  NSArray *_runs;
}

- (void)setTrellisRuns:(NSArray *)runs
{
  _runs = [runs copy];
  [self trellisRebuildRichText];
}

- (NSArray *)trellisRuns { return _runs; }

- (NSString *)plainText
{
  NSMutableString *m = [NSMutableString string];
  for (NSDictionary *r in _runs) [m appendString: r[@"text"]];
  return m;
}

/* A <code-block>'s text as written, less the markup's own indentation:
   a line break right after the start tag goes, and when the end tag
   sits on a line of its own, that line's indentation is the margin and
   comes off every line (as in a Swift multi-line string), so code keeps
   its own indentation wherever the block is nested. */
static NSString *TRCodeBlockText(NSString *raw)
{
  NSString *s = raw ?: @"";
  if ([s hasPrefix: @"\r\n"]) s = [s substringFromIndex: 2];
  else if ([s hasPrefix: @"\n"]) s = [s substringFromIndex: 1];
  NSRange nl = [s rangeOfString: @"\n" options: NSBackwardsSearch];
  if (nl.location == NSNotFound) return s;
  NSString *margin = [s substringFromIndex: NSMaxRange(nl)];
  if ([[margin stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length]) return s;
  s = [s substringToIndex: nl.location];
  if ([margin length] == 0) return s;
  NSMutableArray *lines = [NSMutableArray array];
  for (NSString *l in [s componentsSeparatedByString: @"\n"])
    [lines addObject: [l hasPrefix: margin] ? [l substringFromIndex: [margin length]] : l];
  return [lines componentsJoinedByString: @"\n"];
}

/* A code token: the active pack's <theme-tokens> first, then Trellis's. */
static NSString *TRCodeToken(NSString *name)
{
  return [TRRolePack themeTokensForActiveTheme][name] ?: [TRMarkupDocument builtinCustomProperties][name];
}

/* Re-applies the runs over the label's current font, colour and
   alignment (after a style change, and when set). */
- (void)trellisRebuildRichText
{
  NSFont *base = [self font] ?: [NSFont systemFontOfSize: 0];
  NSColor *color = [self textColor] ?: [NSColor controlTextColor];
  NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
  [ps setAlignment: [self alignment]];
  [ps setLineBreakMode: [[self cell] wraps] ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail];
  NSMutableAttributedString *out = [NSMutableAttributedString new];
  NSFontManager *fm = [NSFontManager sharedFontManager];
  NSUInteger idx = 0;
  for (NSDictionary *r in _runs)
    {
      NSFont *f = base;
      if (r[@"code"])   /* the pack's mono face (--tr-mono-font-family), 0.95 of the text */
        f = TRFontForFamily(TRCodeToken(@"--tr-mono-font-family") ?: @"monospace", [base pointSize] * 0.95, NO, 0)
            ?: [NSFont userFixedPitchFontOfSize: [base pointSize] * 0.95] ?: base;
      if (r[@"b"]) f = [fm convertFont: f toHaveTrait: NSBoldFontMask] ?: f;
      BOOL slant = NO;
      if (r[@"i"])
        {
          NSFont *it = [fm convertFont: f toHaveTrait: NSItalicFontMask];
          if (it && ([fm traitsOfFont: it] & NSItalicFontMask)) f = it;
          else slant = YES;   /* no italic face installed: a synthetic slant */
        }
      NSColor *runColor = r[@"color"] ? (TRColorFromCSS(r[@"color"]) ?: color) : color;
      NSMutableDictionary *attrs = [@{ NSFontAttributeName: f, NSForegroundColorAttributeName: runColor,
                                       NSParagraphStyleAttributeName: ps, TRRunAttributeName: @(idx) } mutableCopy];
      if (slant) attrs[NSObliquenessAttributeName] = @0.2;
      if (r[@"code"])   /* behind it, the pack's --tr-code-fill (0.14.1) */
        {
          NSColor *fill = TRColorFromCSS(TRCodeToken(@"--tr-code-fill") ?: @"-tr-code-fill");
          if (fill) attrs[NSBackgroundColorAttributeName] = fill;
        }
      if (r[@"link"])
        {
          /* --tr-link, as a rich <textarea>'s links (since 0.23): a theme's
             pack or an app (+setBuiltinCustomProperties:) may set it; it is
             LinkText until one does. */
          attrs[NSForegroundColorAttributeName] = TRColorFromCSS(@"var(--tr-link)") ?: TRColorFromCSS(@"LinkText") ?: [NSColor blueColor];
          if (TRLinksUnderlined(YES)) attrs[NSUnderlineStyleAttributeName] = @(NSUnderlineStyleSingle);
          /* gnustep-gui draws no underline under text with a link attribute
             outside a text view. When the theme asks for one, the label goes
             without the attribute: clicks use the runs. */
#ifdef GNUSTEP
          BOOL attribute = !TRLinksUnderlined(NO);
#else
          BOOL attribute = YES;
#endif
          if (attribute && r[@"href"]) attrs[NSLinkAttributeName] = r[@"href"];
        }
      [out appendAttributedString: [[NSAttributedString alloc] initWithString: r[@"text"] attributes: attrs]];
      idx++;
    }
  [self setAttributedStringValue: out];
}

/* The layout of the text as the cell draws it (for hit testing). The
   storage holds the manager, not the other way round: the caller keeps
   *storage while it uses the rest. (Tied to the manager instead, the two
   kept each other: 10 KB left behind by every call.) */
- (NSLayoutManager *)trellisLayoutWithContainer:(NSTextContainer **)tc origin:(NSPoint *)origin
                                        storage:(NSTextStorage * __strong *)storage
{
  NSRect r = [[self cell] titleRectForBounds: [self bounds]];
  NSTextStorage *ts = [[NSTextStorage alloc] initWithAttributedString: [self attributedStringValue]];
  NSLayoutManager *lm = [NSLayoutManager new];
  NSTextContainer *c = [[NSTextContainer alloc] initWithContainerSize: NSMakeSize(NSWidth(r), 1e7)];
#ifdef GNUSTEP
  [c setLineFragmentPadding: 0];   /* as it draws a cell's text */
#else
  [c setLineFragmentPadding: 2];
#endif
  [lm addTextContainer: c];
  [ts addLayoutManager: lm];
  [lm glyphRangeForTextContainer: c];
  if (tc) *tc = c;
  if (origin) *origin = r.origin;
  *storage = ts;
  return lm;
}

- (NSUInteger)linkIndexAtPoint:(NSPoint)p
{
  NSTextContainer *c = nil;
  NSPoint o;
  __attribute__((objc_precise_lifetime)) NSTextStorage *ts = nil;
  NSLayoutManager *lm = [self trellisLayoutWithContainer: &c origin: &o storage: &ts];
  NSPoint q = NSMakePoint(p.x - o.x, [self isFlipped] ? p.y - o.y : NSMaxY([[self cell] titleRectForBounds: [self bounds]]) - p.y);
  NSRect used = [lm usedRectForTextContainer: c];
  if (!NSPointInRect(q, NSInsetRect(used, -1, -1))) return NSNotFound;
  CGFloat frac = 0;
  NSUInteger g = [lm glyphIndexForPoint: q inTextContainer: c fractionOfDistanceThroughGlyph: &frac];
  NSUInteger ci = [lm characterIndexForGlyphAtIndex: g];
  NSAttributedString *s = [self attributedStringValue];
  if (ci >= [s length]) return NSNotFound;
  NSNumber *run = [s attribute: TRRunAttributeName atIndex: ci effectiveRange: NULL];
  if (run == nil || _runs[[run unsignedIntegerValue]][@"link"] == nil) return NSNotFound;
  return ci;
}

- (NSRect)rectForLinkAtRun:(NSUInteger)runIndex
{
  NSAttributedString *s = [self attributedStringValue];
  NSRange want = NSMakeRange(NSNotFound, 0);
  for (NSUInteger i = 0; i < [s length]; )
    {
      NSRange er;
      NSNumber *run = [s attribute: TRRunAttributeName atIndex: i effectiveRange: &er];
      if ([run unsignedIntegerValue] == runIndex) { want = er; break; }
      i = NSMaxRange(er);
    }
  if (want.location == NSNotFound) return NSZeroRect;
  NSTextContainer *c = nil;
  NSPoint o;
  __attribute__((objc_precise_lifetime)) NSTextStorage *ts = nil;
  NSLayoutManager *lm = [self trellisLayoutWithContainer: &c origin: &o storage: &ts];
  return [self trellisRectForCharacters: want layout: lm container: c origin: o];
}

/* The characters' rectangle in the label, from a layout made by -trellisLayoutWithContainer:. */
- (NSRect)trellisRectForCharacters:(NSRange)want layout:(NSLayoutManager *)lm container:(NSTextContainer *)c origin:(NSPoint)o
{
  NSRange gr = [lm glyphRangeForCharacterRange: want actualCharacterRange: NULL];
  NSRect r = [lm boundingRectForGlyphRange: gr inTextContainer: c];
  if ([self isFlipped]) return NSOffsetRect(r, o.x, o.y);
  NSRect title = [[self cell] titleRectForBounds: [self bounds]];
  return NSMakeRect(o.x + r.origin.x, NSMaxY(title) - NSMaxY(r), r.size.width, r.size.height);
}

- (BOOL)activateLinkAtCharacterIndex:(NSUInteger)ci
{
  NSAttributedString *s = [self attributedStringValue];
  if (ci >= [s length]) return NO;
  NSNumber *run = [s attribute: TRRunAttributeName atIndex: ci effectiveRange: NULL];
  if (run == nil) return NO;
  NSDictionary *r = _runs[[run unsignedIntegerValue]];
  if (r[@"link"] == nil) return NO;
  _clickedLink = r[@"href"];
  if (r[@"action"])
    {
      SEL sel = NSSelectorFromString(r[@"action"]);
      return [NSApp sendAction: sel to: _linkTarget from: self];
    }
  NSURL *url = r[@"href"] ? [NSURL URLWithString: r[@"href"]] : nil;
  NSString *scheme = [[url scheme] lowercaseString];
  if (url && ([scheme isEqualToString: @"https"] || [scheme isEqualToString: @"http"] || [scheme isEqualToString: @"mailto"]))
    return [[NSWorkspace sharedWorkspace] openURL: url];
  return NO;
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger ci = [self linkIndexAtPoint: p];
  if (ci == NSNotFound) { [super mouseDown: event]; return; }
  [self activateLinkAtCharacterIndex: ci];
}

/* Each link's rectangle as -rectForLinkAtRun: gives it, from one pass over the text and one layout for them all:
   that method makes a layout of the whole label per call, and the cursor rects of a window are reset on every
   scroll and resize, so a label with many links, or a list of many labels with links, cost a layout per link each
   time. */
- (void)resetCursorRects
{
  [super resetCursorRects];
  NSAttributedString *s = [self attributedStringValue];
  NSMutableArray<NSValue *> *links = nil;
  NSMutableIndexSet *seen = nil;
  for (NSUInteger i = 0; i < [s length]; )
    {
      NSRange er;
      NSNumber *run = [s attribute: TRRunAttributeName atIndex: i effectiveRange: &er];
      NSUInteger ri = [run unsignedIntegerValue];   /* nil: 0, as -rectForLinkAtRun: takes it */
      if (ri < [_runs count] && _runs[ri][@"link"] && ![seen containsIndex: ri])   /* a run's first range, as there */
        {
          if (!links) { links = [NSMutableArray array]; seen = [NSMutableIndexSet indexSet]; }
          [seen addIndex: ri];
          [links addObject: [NSValue valueWithRange: er]];
        }
      i = NSMaxRange(er);
    }
  if (!links) return;
  NSTextContainer *c = nil;
  NSPoint o;
  __attribute__((objc_precise_lifetime)) NSTextStorage *ts = nil;
  NSLayoutManager *lm = [self trellisLayoutWithContainer: &c origin: &o storage: &ts];
  for (NSValue *v in links)
    {
      NSRect r = [self trellisRectForCharacters: [v rangeValue] layout: lm container: c origin: o];
      if (!NSIsEmptyRect(r)) [self addCursorRect: r cursor: [NSCursor pointingHandCursor]];
    }
}

@end

/* Compiled template styles. A <template>'s elements match the same rules
   every time a copy is made (a <virtual> row), so while copies are built,
   each element's selector matching and CSS parsing is done once and kept:
   later copies get a copy of the parsed style. Keyed weakly by element,
   so a reloaded document starts afresh. */
/* Lines up with TROutletMatchForOwner: the outlet for an id let go. */
void TRClearOutlet(id owner, NSView *view)
{
  NSString *ident = [view identifier];
  if (owner == nil || [ident length] == 0 || TROutletMatchForOwner(owner, ident) != TROutletMatchOutlet) return;
  @try { if ([owner valueForKey: ident] == view) [owner setValue: nil forKey: ident]; }
  @catch (NSException *x) { }
}

@interface TRCompiledStyle : NSObject
{
@public
  TRStyle *style;            /* the unconditional declarations, parsed */
  NSArray *conditionals;     /* TRMatchedDeclarations with a condition */
  NSUInteger generation;     /* the document's when compiled */
}
@end
@implementation TRCompiledStyle
@end

@interface TRBoxView (TRParsedStyle)
- (void)trellisSetParsedStyle:(TRStyle *)style forSubview:(NSView *)view;
@end

static int gTRCompilingTemplate = 0;
int gTRPrimed = 0;          /* building with bind-var= values nothing has tried yet */
BOOL gTRPrimeFailed = NO;   /* ...and one was bad */
int gTRInEach = 0;   /* building an <each>'s content (TRRegion.m): ids there aren't outlets */
/* The owner a template is being copied for (+instantiateTemplate:...): the
   target of its actions, not the holder of its ids as outlets. */
static __unsafe_unretained id gTRTemplateOwner = nil;

/* The options of the load in progress (main thread only), and the schema
   to check each element against (nil: no registry and no allow-list,
   elements as before). */
static TRLoadOptions *gTRLoadOptions;
static TRElementSchema *gTRLoadSchema;
static BOOL gTRLoadInspecting;
static char kTRDocumentOptionsKey;
static char kTRComponentBaseStyleKey;
static char kTRComponentDocKey;   /* a role's body document (its pack's rules), on the body's root box */

/* A role pack's rules for an app element in one of its slots: the pack's
   document matched against the element as if it sat under `host` (the
   slot, or the row it moves to) among `siblings`. Unconditional rules
   only; they go under the app's own. */
static NSString *TRPackDeclarationsFor(TRMarkupDocument *packDoc, TRMarkupElement *host, NSArray *siblings,
                                       TRMarkupElement *e)
{
  if (packDoc == nil || host == nil) return nil;
  TRMarkupElement *standIn = [e hostedStandInWithParent: host siblings: siblings];
  NSMutableArray *parts = [NSMutableArray array];
  for (TRMatchedDeclarations *m in [packDoc declarationsForElement: standIn])
    if (m.condition == nil) [parts addObject: m.declarations];
  return [parts count] ? [parts componentsJoinedByString: @"; "] : nil;
}
static char kTRFormActionsKey;
/* The slot a component's body is about to be built into (roles' selectors
   across bodies): set around building each slot child. */
static TRMarkupElement *gTRPendingHostParent;
static NSArray *gTRPendingHostSiblings;
static __weak TRMarkupElement *gTRPendingHostUse;   /* a <form-actions> box: its @[button, element] pairs */
static char kTRActionArgumentKey;
static char kTRErrorBoundaryKey;

void TRSetActionArgument(NSView *view, NSString *argument)
{
  objc_setAssociatedObject(view, &kTRActionArgumentKey, argument, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

@implementation NSView (TRActionArgument)
- (NSString *)tr_actionArgument { return objc_getAssociatedObject(self, &kTRActionArgumentKey); }
@end
@implementation NSMenuItem (TRActionArgument)
- (NSString *)tr_actionArgument
{
  id a = [self representedObject];
  return [a isKindOfClass: [NSString class]] ? a : nil;
}
@end

static BOOL TRActionAllowed(NSString *action)
{
  NSSet *allowed = [gTRLoadOptions allowedActions];
  return allowed == nil || [allowed containsObject: action];
}
static NSString *TRAllowedActionList(void)
{
  return [[[[gTRLoadOptions allowedActions] allObjects] sortedArrayUsingSelector: @selector(compare:)]
           componentsJoinedByString: @", "];
}
/* The items' actions: allowed here, and the owner's. */
static BOOL TRMenuActionsAllowed(TRMarkupElement *menu, TRMarkupDocument *doc, id owner, NSError **error)
{
  for (TRMarkupElement *c in menu.children)
    {
      NSString *act = c.attributes[@"action"];
      if (act == nil) continue;
      if (!TRActionAllowed(act))
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@' is not allowed here (allowed: %@)", act, TRAllowedActionList());
          return NO;
        }
      if (owner != nil && ![owner respondsToSelector: NSSelectorFromString(act)])
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@': %@ does not implement -%@",
                                                act, NSStringFromClass([owner class]), act);
          return NO;
        }
    }
  return YES;
}
/* The first component used in here whose body has a <list-row>, or uses a
   component that does: a list's selection= doesn't see into it. A list in
   here with a selection of its own looks for itself. */
static TRMarkupElement *TRComponentWithRow(TRMarkupElement *e, TRElementRegistry *registry, int depth)
{
  if (registry == nil || depth >= 16) return nil;   /* 16: as deep as components nest */
  for (TRMarkupElement *c in e.children)
    {
      if ([[registry componentNames] containsObject: c.name])
        {
          TRMarkupElement *body = [registry tr_documentForComponent: c.name props: @{} error: NULL].root;
          if (body && (TRHoldsListRow(body) || TRComponentWithRow(body, registry, depth + 1))) return c;
        }
      TRMarkupElement *in = TRSelecting(c) ? nil : TRComponentWithRow(c, registry, depth);
      if (in) return in;
    }
  return nil;
}
static int gTRComponentDepth = 0;
static BOOL gTRBoundaryActive = NO;
static BOOL gTRSchemaSkipFallbackCheck = NO;

@interface TRElementContext (TRLoader)
- (instancetype)initWithProps:(NSDictionary *)props name:(NSString *)name identifier:(NSString *)ident
                        owner:(id)owner inspecting:(BOOL)inspecting line:(NSUInteger)line;
@end
@interface TRLoadOptions (TRInspecting)
- (BOOL)trellisInspecting;
- (void)setTrellisInspecting:(BOOL)flag;
@end
/* Image reps decoded off the main thread for the load in progress
   (+loadFile:owner:completionHandler:), keyed by path. */
static NSDictionary *gTRPreloadedImageReps;
static NSString *TRImagePath(TRMarkupDocument *doc, NSString *src);
static void TRCheckMainThreadEntry(const char *what)
{
  if (![NSThread isMainThread])
    NSLog(@"Trellis: %s called off the main thread; call it on the main thread", what);
}
/* Off only in the test that compares compiled and parsed copies. */
BOOL gTRCompileTemplateStyles = YES;
/* The element's compiled style hangs on the element (an associated
   object), so it goes with it. It was a global weak-key map table, whose
   values GNUstep can keep after the key dies, holding on to substrings
   of each component's expanded markup (fun-themes' allocation trace). */
static char kTRCompiledStyleKey;

static TRCompiledStyle *TRCompiledStyleFor(TRMarkupElement *e, TRMarkupDocument *doc)
{
  TRCompiledStyle *cs = objc_getAssociatedObject(e, &kTRCompiledStyleKey);
  if (cs != nil && cs->generation == [doc tr_styleGeneration]) return cs;
  NSMutableArray *base = [NSMutableArray array], *cond = [NSMutableArray array];
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    [(m.condition == nil ? base : cond) addObject: m.condition == nil ? (id)m.declarations : (id)m];
  TRStyle *st = [TRStyle new];
  /* A bad declaration takes the uncompiled path, which reports it. */
  if (![st applyDeclarations: [base componentsJoinedByString: @"; "] error: NULL]) return nil;
  cs = [TRCompiledStyle new];
  cs->style = st;
  cs->conditionals = cond;
  cs->generation = [doc tr_styleGeneration];
  objc_setAssociatedObject(e, &kTRCompiledStyleKey, cs, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return cs;
}

@implementation TRLoadOptions
{
  TRElementRegistry *_registry;
  NSSet *_allowed;
  BOOL _inspecting;
  NSSet *_allowedActions;
  BOOL _isolates;
  id _dataContext;
  __weak id<TRInteractionObserver> _interactionObserver;
  NSString *_documentIdentifier;
  BOOL _remoteImages;
  BOOL _noOutlets;       /* bindsOutlets, inverted so the default is YES */
@public
  BOOL _componentBody;   /* loading a component's body: ids are not outlets */
  NSMutableArray *_boundaryErrors;
}

- (id<TRInteractionObserver>)interactionObserver { return _interactionObserver; }
- (void)setInteractionObserver:(id<TRInteractionObserver>)o { _interactionObserver = o; }
- (NSString *)documentIdentifier { return _documentIdentifier; }
- (void)setDocumentIdentifier:(NSString *)d { _documentIdentifier = [d copy]; }
- (id)dataContext { return _dataContext; }
- (void)setDataContext:(id)c { _dataContext = c; }
- (NSSet *)allowedActions { return _allowedActions; }
- (void)setAllowedActions:(NSSet *)a { _allowedActions = [a copy]; }
- (BOOL)isolatesElementErrors { return _isolates; }
- (void)setIsolatesElementErrors:(BOOL)f { _isolates = f; }
- (NSArray *)boundaryErrors { return [_boundaryErrors copy] ?: @[]; }
- (BOOL)loadsRemoteImages { return _remoteImages; }
- (void)setLoadsRemoteImages:(BOOL)f { _remoteImages = f; }
- (BOOL)bindsOutlets { return !_noOutlets; }
- (void)setBindsOutlets:(BOOL)f { _noOutlets = !f; }

static void TRCheckAllowedNames(NSSet *allowed, TRElementRegistry *registry)
{
  NSSet *builtIn = [TRElementSchema builtInElementNames];
  NSSet *registered = registry.elementNames ?: [NSSet set];
  for (NSString *n in allowed)
    if (![builtIn containsObject: n] && ![registered containsObject: n] && ![TRRoleElementNames() containsObject: n])
      [NSException raise: NSInvalidArgumentException
                  format: @"allowedElements: <%@> is neither a built-in element nor registered", n];
}

- (TRElementRegistry *)registry { return _registry; }
- (void)setRegistry:(TRElementRegistry *)registry
{
  if (_allowed) TRCheckAllowedNames(_allowed, registry);
  _registry = registry;
}
- (NSSet *)allowedElements { return _allowed; }
- (void)setAllowedElements:(NSSet *)allowed
{
  if (allowed) TRCheckAllowedNames(allowed, _registry);
  _allowed = [allowed copy];
}
- (BOOL)trellisInspecting { return _inspecting; }
- (void)setTrellisInspecting:(BOOL)flag { _inspecting = flag; }
@end

/* Runs block with the options of a load in place (nested loads restore
   the outer ones). */
/* For TRRegion.m. */
TRLoadOptions *TRCurrentLoadOptions(void) { return gTRLoadOptions; }
TRElementRegistry *TRRegistryOfDocument(TRMarkupDocument *doc)
{
  return [(TRLoadOptions *)objc_getAssociatedObject(doc, &kTRDocumentOptionsKey) registry];
}
BOOL TRLoadIsComponentBody(void) { return gTRLoadOptions != nil && gTRLoadOptions->_componentBody; }
BOOL TRLoadBindsOutlets(TRLoadOptions *options)
{
  return options == nil || (!options->_componentBody && options.bindsOutlets);
}
NSError *TRRegionError(TRMarkupDocument *doc, TRMarkupElement *e, NSString *why)
{
  return TRLoadErrorOfKind(doc, e, @"region", @"%@", why);
}

id TRWithLoadOptions(TRLoadOptions *options, id (^block)(void))
{
  TRLoadOptions *outerOptions = gTRLoadOptions;
  TRElementSchema *outerSchema = gTRLoadSchema;
  BOOL outerInspecting = gTRLoadInspecting;
  TRRolesInstallKindProvider();
  gTRLoadOptions = options;
  gTRLoadSchema = nil;
  gTRLoadInspecting = [options trellisInspecting];
  if (options.registry || options.allowedElements)
    {
      gTRLoadSchema = options.registry ? options.registry.schema : [TRElementSchema new];
      gTRLoadSchema.allowedElements = options.allowedElements;
    }
  id result = nil;
  @try { result = block(); }
  @finally
    {
      gTRLoadOptions = outerOptions;
      gTRLoadSchema = outerSchema;
      gTRLoadInspecting = outerInspecting;
    }
  return result;
}

NSTextField *TRRoleTextLabel(NSView *v);

/* A role's template parts with nothing in them take no space (CSS's
   :empty, which packs can't write): an unnamed label whose text is empty,
   an empty slot, and a plain box (no fill or border) left holding only
   hidden things. Named labels (ids) are their owners' to show. */
static BOOL TRBoxPaints(TRBoxView *b, NSView *sub)
{
  TRNode *n = [b nodeForSubview: sub];
  NSDictionary *d = n.style.otherDeclarations;
  if (d[@"background-color"] || d[@"background"]) return YES;
  for (TREdge e = TREdgeLeft; e <= TREdgeBottom; e++)
    if ([n layoutBorderForEdge: e] > 0) return YES;
  return NO;
}
static BOOL TRHideIfEmpty(NSView *v)
{
  NSView *sup = [v superview];
  if (![sup isKindOfClass: [TRBoxView class]]) return NO;
  if (![(TRBoxView *)sup isSubviewHidden: v]) [(TRBoxView *)sup setHidden: YES forSubview: v];
  return YES;
}
static BOOL TRAllHidden(TRBoxView *b)
{
  for (NSView *s in [b subviews])
    if (![b isSubviewHidden: s]) return NO;
  return YES;
}
/* Folding for <disclosure> and a foldable row-list. The state is the
   role's prop (expanded, or folded), so the template's {prop} classes
   follow it; the slot (the app's content) is hidden in code, so it works
   with any pack's template. autosave= keeps the state in the user's
   defaults under "TRFold <name>". */
/* A boolean prop's value: the schema gives an NSNumber, a set one a string. */
static BOOL TRPropYes(id v)
{
  if ([v isKindOfClass: [NSNumber class]]) return [v boolValue];
  return [v isKindOfClass: [NSString class]] && TRYes(v);
}

static NSString *TRFoldDefaultsKey(NSString *name)
{
  return [name length] ? [@"TRFold " stringByAppendingString: name] : nil;
}

static void TRApplyFold(TRBoxView *root, NSButton *toggle, NSView *body, NSString *prop, BOOL openWhenYes, BOOL open)
{
  NSString *value = (open == openWhenYes) ? @"yes" : @"no";
  if (TRPropYes([root tr_roleValueForProp: prop]) != (open == openWhenYes)) [root tr_setRoleValue: value forProp: prop];
  /* What folds is the slot, with the boxes around it that hold nothing
     else (a row-list's bordered card), so no empty frame stays. */
  NSView *fold = body;
  while (fold != nil && [fold superview] != root && [[fold superview] isKindOfClass: [TRBoxView class]]
         && [[[fold superview] subviews] count] == 1)
    fold = [fold superview];
  NSView *holder = [fold superview];
  if ([holder isKindOfClass: [TRBoxView class]] && [(TRBoxView *)holder isSubviewHidden: fold] == open)
    [(TRBoxView *)holder setHidden: !open forSubview: fold];
  if (toggle != nil)
    {
      /* The chevron points at what opens: down when open, toward the
         reading end when closed. */
      BOOL rtl = [toggle tr_isRightToLeft];
      CGFloat sz = [[toggle font] pointSize];
      NSString *icon = open ? @"chevron-down" : @"chevron-right";
      NSImage *img = TRIconSharedImage(icon, sz, rtl);
      if (img) [toggle setImage: img];
      TRSetButtonIconName(toggle, icon, rtl);   /* layout redraws it for the direction it finds */
#ifndef GNUSTEP
      if ([toggle respondsToSelector: @selector(setAccessibilityExpanded:)]) [toggle setAccessibilityExpanded: open];
#endif
      if ([[toggle superview] isKindOfClass: [TRBoxView class]]) [(TRBoxView *)[toggle superview] invalidateSubview: toggle];
    }
}

@interface TRNavRelay : NSObject
{
@public
  __weak id target;
  SEL action;
}
- (void)fire:(id)sender;
@end
@implementation TRNavRelay
- (void)fire:(id)sender
{
  [NSApp sendAction: action to: target from: sender];
  [[NSNotificationCenter defaultCenter] postNotificationName: @"TRNavItemDidActivateNotification" object: sender];
}
@end
static char kTRNavRelayKey;

@interface TRLoader (TRFoldViews)
+ (NSArray *)tr_allViewsOfClass:(Class)cls in:(NSView *)v;
@end

/* <view type= keep="yes">: replaceBox moves the live view into the new
   tree instead of building another (a running terminal, a video). */
@interface TRBoxView (TRKeepExchange)
- (BOOL)tr_exchangeSubview:(NSView *)old withView:(NSView *)view;
@end
@interface TRSplitView (TRKeepExchange)
- (BOOL)tr_exchangePane:(NSView *)old withView:(NSView *)view;
@end
static NSHashTable *gTRKeptViews;           /* weak: views built from keep="yes" */
static NSMutableDictionary *gTRKeepOffer;   /* during a replaceBox load: id -> the old tree's kept view */
static NSMutableArray *gTRKeepSwaps;        /* during a replaceBox load: @[stand-in, kept view] */
/* Kept views whose element a replaceBox: left out (another screen, with
   no slot for them): held here, by id, until a later version has the
   element again or the app drops them (aimanager-next: Card Table across
   screen switches). */
static NSMutableDictionary<NSString *, NSView *> *gTRParkedKept;

@interface TRFoldTarget : NSObject
{
@public
  __weak TRBoxView *root;
  __weak NSButton *toggle;
  __weak NSView *body;
  __weak id owner;
  NSString *prop, *autosave, *path;   /* path: bind-expanded= */
  __weak id context;
  BOOL openWhenYes, openAtFirst;
  SEL action;
}
- (void)toggle:(id)sender;
- (void)show;
@end

/* A state change the user makes (a disclosure opening) takes --tr-motion,
   ease-out: 200 ms, about libadwaita's and WinUI's expander. */

@interface TRBoxView (TRStateMotion)
- (void)tr_animateNextLayoutFor:(NSTimeInterval)seconds;
@end

/* The list a fold's row is in measures the row again. */
static void TRFoldResized(NSView *fold)
{
  for (NSView *v = [fold superview]; v != nil; v = [v superview])
    if ([v isKindOfClass: [TRVirtualBox class]]) { [(TRVirtualBox *)v tr_remeasureRowOf: fold]; return; }
}

@implementation TRFoldTarget
/* As the model says; YES if that changed it. */
- (BOOL)showModel
{
  TRBoxView *r = root;
  if (r == nil) return NO;
  id v = TRBindingValue(context, path);
  BOOL open = v == nil || v == [NSNull null] ? openAtFirst : TRBindingTruthy(v);
  if ((TRPropYes([r tr_roleValueForProp: prop]) == openWhenYes) == open) return NO;
  TRApplyFold(r, toggle, body, prop, openWhenYes, open);
  return YES;
}

- (void)show
{
  if ([self showModel]) TRFoldResized(root);
}

- (void)toggle:(id)sender
{
  TRBoxView *r = root;
  if (r == nil) return;
  BOOL open = TRPropYes([r tr_roleValueForProp: prop]) == openWhenYes;
  /* Saved first: re-rendering the role for its new prop value reads it. */
  NSString *key = TRFoldDefaultsKey(autosave);
  if (key) [[NSUserDefaults standardUserDefaults] setBool: !open forKey: key];
  /* What's below slides to its new place (GNOME and WinUI animate an
     expander); reduced motion makes it jump. */
  [r tr_animateNextLayoutFor: TRMotionTime(@"--tr-motion", 0.2)];
  TRApplyFold(r, toggle, body, prop, openWhenYes, !open);
  if (path && TRBindingWrite(context, path, @(!open))) [self showModel];   /* what the setter made of it */
  TRFoldResized(r);
  if (action) [NSApp sendAction: action to: owner from: r];
}
@end

static char kTRFoldTargetKey;

static void TRInstallFold(TRBoxView *root, NSButton *toggle, NSView *body, NSString *prop, BOOL openWhenYes,
                          NSString *autosave, NSString *name, SEL action, id owner)
{
  TRFoldTarget *t = [TRFoldTarget new];
  t->root = root; t->toggle = toggle; t->body = body; t->owner = owner;
  t->prop = prop; t->openWhenYes = openWhenYes; t->action = action;
  t->autosave = [autosave length] ? [autosave copy] : nil;
  objc_setAssociatedObject(root, &kTRFoldTargetKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  BOOL open = TRPropYes([root tr_roleValueForProp: prop]) == openWhenYes;
  NSString *key = TRFoldDefaultsKey(t->autosave);
  if (key && [[NSUserDefaults standardUserDefaults] objectForKey: key])
    open = [[NSUserDefaults standardUserDefaults] boolForKey: key];
  t->openAtFirst = open;
  if (toggle == nil && [name length])
    {
      /* The pack's template has no toggle (a row-list from before
         folding): add a chevron button after the heading's labels. */
      NSTextField *heading = nil;
      for (NSView *f in [TRLoader tr_allViewsOfClass: [NSTextField class] in: root])
        if ([[(NSTextField *)f stringValue] isEqualToString: name]) { heading = (NSTextField *)f; break; }
      TRBoxView *head = [[heading superview] isKindOfClass: [TRBoxView class]] ? (TRBoxView *)[heading superview] : nil;
      if (head != nil)
        {
          NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 16, 16)];
          [b setBordered: NO];
          [b setTitle: @""];
          [b setIdentifier: @"tr-fold-toggle"];
          /* After the last label of the run that starts with the heading
             (heading, count); the boxes after it move behind the button. */
          NSArray *subs = [[head subviews] copy];
          NSUInteger at = [subs indexOfObject: heading];
          while (at + 1 < [subs count] && [subs[at + 1] isKindOfClass: [NSTextField class]]) at++;
          NSArray *after = [subs subarrayWithRange: NSMakeRange(at + 1, [subs count] - at - 1)];
          BOOL movable = YES;
          for (NSView *x in after) if (![x isKindOfClass: [TRBoxView class]]) movable = NO;
          /* A 24pt target around the 16pt glyph, and the head line centred
             on it (a baseline row would leave the text above the chevron). */
          [head addSubview: b style: @"width: 24px; height: 24px; align-self: center; margin-inline-start: -4px"];
          if (movable)
            for (NSView *x in after)
              {
                BOOL wasHidden = [head isSubviewHidden: x];
                [x removeFromSuperview];
                [head addSubview: x];
                if (wasHidden) [head setHidden: YES forSubview: x];
              }
          toggle = b;
          t->toggle = b;
        }
    }
  if (toggle != nil)
    {
      [toggle setTarget: t];
      [toggle setAction: @selector(toggle:)];
      [[toggle cell] setHighlightsBy: NSNoCellMask];
      [toggle setImagePosition: [[toggle title] length] ? NSImageLeft : NSImageOnly];
      if ([name length] && [[toggle title] length] == 0 && [[toggle tr_accessibilityLabel] length] == 0)
        [toggle tr_setAccessibilityLabel: name];
      /* The whole head, not only the button, takes the click; its line
         is centred on the 24pt button (a baseline row would leave the
         text above the chevron). */
      NSView *head = [toggle superview];
      if ([head isKindOfClass: [TRBoxView class]] && head != root) [(TRBoxView *)head setStyleDeclarations: @"align-items: center"];
      if ([head isKindOfClass: [TRBoxView class]] && head != root)
        {
          __weak NSButton *weakToggle = toggle;
          [(TRBoxView *)head tr_setClickTarget: toggle handler: ^{
            NSButton *b = weakToggle;
            if (b != nil && [b isEnabled]) [b performClick: nil];
          }];
        }
    }
  TRApplyFold(root, toggle, body, prop, openWhenYes, open);
}

void TRFoldBind(NSView *view, id context, NSString *path)
{
  TRFoldTarget *t = objc_getAssociatedObject(view, &kTRFoldTargetKey);
  if (t == nil) return;
  t->context = context;
  t->path = path;
  [t showModel];   /* a row is measured after it's configured */
}

void TRFoldModelChanged(NSView *view)
{
  [(TRFoldTarget *)objc_getAssociatedObject(view, &kTRFoldTargetKey) show];
}

static void TRHideEmptyTemplateParts(NSView *v)
{
  for (NSView *s in [[v subviews] copy])
    {
      if ([[s identifier] hasPrefix: @"trslot-"])
        {
          if ([[s subviews] count] == 0) TRHideIfEmpty(s);
          continue;                         /* the app's content: its own */
        }
      if ([s isKindOfClass: [NSTextField class]] && ![(NSTextField *)s isEditable]
          && [[(NSTextField *)s stringValue] length] == 0 && [s identifier] == nil)
        {
          TRHideIfEmpty(s);
          continue;
        }
      if ([s isKindOfClass: [TRBoxView class]])
        {
          TRHideEmptyTemplateParts(s);
          /* A box left with only hidden things goes, unless it paints; a
             box that held a slot goes even then (a group's bordered body
             with no rows: no empty 1px card). */
          BOOL heldSlot = NO;
          for (NSView *c in [s subviews]) if ([[c identifier] hasPrefix: @"trslot-"]) heldSlot = YES;
          if ([[s subviews] count] > 0 && TRAllHidden((TRBoxView *)s) && [v isKindOfClass: [TRBoxView class]]
              && (heldSlot || !TRBoxPaints((TRBoxView *)v, s)))
            TRHideIfEmpty(s);
        }
    }
}
void TRRegisterFocusWithinRoot(TRBoxView *root, NSString *css);
void TRMarkEntryRowRoot(NSView *row);
void TRGroupCollectEntryMeta(NSView *group);

/* A group's entry-rows share a label column: every row label (the pack's
   id tr-entry-row-label) gets the widest one's width as its min-width,
   so the fields line up. */
static void TRCollectIdentified(NSView *v, NSString *ident, NSMutableArray *out)
{
  if ([[v identifier] isEqualToString: ident]) [out addObject: v];
  for (NSView *s in [v subviews]) TRCollectIdentified(s, ident, out);
}
static void TRAlignEntryRowLabels(NSView *group)
{
  NSMutableArray *labels = [NSMutableArray array];
  TRCollectIdentified(group, @"tr-entry-row-label", labels);
  if ([labels count] < 2) return;
  CGFloat w = 0;
  /* Only labels beside their field share a column; a pack's stacked
     (floating) title sits above it and keeps its own width. */
  NSMutableArray *side = [NSMutableArray array];
  for (NSView *l in labels)
    {
      NSView *sup = [l superview];
      if (![sup isKindOfClass: [TRBoxView class]]) continue;
      TRFlexDirection d = [(TRBoxView *)sup node].style.flexDirection;
      if (d == TRFlexDirectionRow || d == TRFlexDirectionRowReverse) [side addObject: l];
    }
  labels = side;
  if ([labels count] < 2) return;
  /* The column starts at the pack's own min-width on the label (a fixed
     label column, as Gumdrop's 100pt), read once before Trellis sets it. */
  static char kTRPackLabelMin;
  for (NSView *l in labels)
    {
      NSView *sup = [l superview];
      TRNode *node = [sup isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sup nodeForSubview: l] : nil;
      NSNumber *packMin = objc_getAssociatedObject(l, &kTRPackLabelMin);
      if (packMin == nil && node != nil)
        {
          TRValue mv = node.style.minWidth;
          packMin = @(mv.unit == TRUnitPoint ? mv.value : 0);
          objc_setAssociatedObject(l, &kTRPackLabelMin, packMin, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
      w = MAX(w, [packMin doubleValue]);
      if ([l isKindOfClass: [NSControl class]]) w = MAX(w, ceil([[(NSControl *)l cell] cellSize].width));
    }
  if (w <= 0) return;
  for (NSView *l in labels)
    {
      NSView *sup = [l superview];
      TRNode *node = [sup isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sup nodeForSubview: l] : nil;
      if (node == nil) continue;
      node.style.minWidth = TRPx(w);
      [node markDirty];
    }
}


/* The menu button itself: libs-gui's pull-down keyboard (Space opens,
   arrows move, Return chooses, Escape closes) starts Down at the hidden
   title slot (index 0), so Down then Return chose nothing; and it lands
   on separators and disabled items. Here the arrows move over choosable
   items only, Home and End go to the ends, and choosing closes it. */
@interface TRMenuButton : NSPopUpButton
@end
@implementation TRMenuButton
#ifdef GNUSTEP   /* NSMenuView is GNUstep's; Cocoa's pull-down keyboard already works */
- (BOOL)tr_choosable:(NSInteger)i
{
  if (i < 0 || i >= [self numberOfItems]) return NO;
  if ([self pullsDown] && i == 0) return NO;
  NSMenuItem *mi = (NSMenuItem *)[self itemAtIndex: i];   /* id <NSMenuItem> in gnustep-gui */
  return ![mi isSeparatorItem] && [mi isEnabled];
}
- (void)keyDown:(NSEvent *)ev
{
  NSString *cs = [ev charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSMenuView *mv = (NSMenuView *)[[self menu] menuRepresentation];
  BOOL open = [[mv window] isVisible];
  if (open && (c == NSUpArrowFunctionKey || c == NSDownArrowFunctionKey || c == NSHomeFunctionKey || c == NSEndFunctionKey))
    {
      NSInteger n = [self numberOfItems], i = [mv highlightedItemIndex];
      if (c == NSHomeFunctionKey) { i = -1; c = NSDownArrowFunctionKey; }
      else if (c == NSEndFunctionKey) { i = n; c = NSUpArrowFunctionKey; }
      NSInteger step = c == NSDownArrowFunctionKey ? 1 : -1;
      if (i < 0 && step < 0) i = n;
      for (NSInteger j = i + step; j >= 0 && j < n; j += step)
        if ([self tr_choosable: j]) { [mv setHighlightedItemIndex: j]; break; }
      return;
    }
  if (open && (c == NSCarriageReturnCharacter || c == NSEnterCharacter || c == NSNewlineCharacter || c == ' '))
    {
      NSInteger i = [mv highlightedItemIndex];
      [[self cell] dismissPopUp];
      if ([self tr_choosable: i]) [[self menu] performActionForItemAtIndex: i];
      return;
    }
  [super keyDown: ev];
  /* Opened from the keyboard: the first item is highlighted, as GTK and
     WinUI do (libs-gui keeps the last chosen one). */
  if (!open && [self pullsDown] && [[mv window] isVisible])
    for (NSInteger j = 0; j < [self numberOfItems]; j++)
      if ([self tr_choosable: j]) { [mv setHighlightedItemIndex: j]; break; }
}
#endif
@end

/* A <popup>. Up and Down open it, like Space, with the current item
   highlighted: libs-gui moved the hidden menu's highlight and showed
   nothing. Nothing changes until an item is chosen. */
@interface TRPopUpButton : TRMenuButton
@end
@implementation TRPopUpButton
#ifdef GNUSTEP
- (void)keyDown:(NSEvent *)ev
{
  NSString *cs = [ev charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSMenuView *mv = (NSMenuView *)[[self menu] menuRepresentation];
  if (![[mv window] isVisible] && (c == NSUpArrowFunctionKey || c == NSDownArrowFunctionKey || c == ' '))
    {
      if (![self isEnabled]) return;
      if ([self numberOfItems] == 0) { NSBeep(); return; }
      [[self cell] attachPopUpWithFrame: [self bounds] inView: self];
      [mv setHighlightedItemIndex: [self indexOfSelectedItem]];
      return;
    }
  [super keyDown: ev];
}
#endif
@end

/* A menu button's cell (<button kind="menu">): sized by its own title and
   icon, not its widest item (a pull-down's default), since the menu that
   drops down is as wide as it needs regardless (aimanager-next: an ask's
   icon-only ⋯ was 220pt wide, the width of "Not worth my attention…"). */
@interface TRMenuButtonCell : NSPopUpButtonCell
@end
@implementation TRMenuButtonCell
- (NSSize)cellSize
{
  NSMenuItem *t = [self numberOfItems] > 0 ? (NSMenuItem *)[self itemAtIndex: 0] : nil;
  if (t == nil) return [super cellSize];
  NSImage *img = [t image];
  /* libs-gui's pull-down cellSize ignores item images. */
  NSPopUpButtonCell *one = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES];
  [one addItemWithTitle: [t title] ?: @""];
  [one setFont: [self font]];
  [one setControlSize: [self controlSize]];
  [one setBordered: [self isBordered]];
  [one setArrowPosition: [self arrowPosition]];
  NSSize s = [one cellSize];
  if (img != nil && [self imagePosition] == NSImageOnly)
    {
      /* Icon only: an icon button's size in this theme. */
      NSButtonCell *b = [[NSButtonCell alloc] initImageCell: img];
      [b setButtonType: NSMomentaryPushInButton];
      [b setBezelStyle: NSRoundedBezelStyle];
      [b setBordered: YES];
      [b setImagePosition: NSImageOnly];
      NSSize bs = [b cellSize];
      return NSMakeSize(MAX(bs.width, s.height), MAX(bs.height, s.height));
    }
  if (img != nil) s.width += [img size].width + 4;
  return s;
}
#ifdef GNUSTEP
/* libs-gui drops a pull-down's menu from the button's left edge whatever
   room is left, so near the screen's right edge its end was cut off
   (aimanager-next: a trailing ⋯). As GTK's menus do, a menu that doesn't
   fit is right-aligned to the button instead, and kept on screen. Cocoa
   already does this. */
- (void)attachPopUpWithFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
  [super attachPopUpWithFrame: cellFrame inView: controlView];
  NSWindow *mw = [[[self menu] menuRepresentation] window];
  NSWindow *cw = [controlView window];
  if (mw == nil || cw == nil) return;
  NSScreen *screen = [cw screen] ?: [NSScreen mainScreen];
  NSRect sf = [screen frame], f = [mw frame];
  NSRect b = [controlView convertRect: cellFrame toView: nil];
  b.origin = [cw convertBaseToScreen: b.origin];
  CGFloat x = NSMinX(f);
  if (NSMaxX(f) > NSMaxX(sf)) x = NSMaxX(b) - NSWidth(f);
  if (x + NSWidth(f) > NSMaxX(sf)) x = NSMaxX(sf) - NSWidth(f);
  if (x < NSMinX(sf)) x = NSMinX(sf);
  if (x != NSMinX(f)) [mw setFrameOrigin: NSMakePoint(x, NSMinY(f))];
}
#endif
@end

#ifdef GNUSTEP
/* A label's cell that keeps its laid-out text (GNUstep). Stock
   NSTextFieldCell drawing goes through NSStringDrawing's 16-entry shared
   cache: with hundreds of labels on screen (a canvas of cards) every draw
   misses, so each label is typeset again on every frame of a pan (about
   half of a pan step at 200 cards: cardtable). This cell keeps its own
   text storage, layout manager and container, built when the text,
   attributes, title rect or font mode change, and otherwise only draws
   the glyphs, the same way NSStringDrawing does (same container size, no
   line-fragment padding, the same clip rule). An unflipped focus view,
   editing, or an attributed value it can't key cheaply goes to the stock
   drawing. The theme's -titleRectForBounds: is kept too, for the same
   frame and state (Adwaita measures there: adwaita #164). */
@interface NSFont (TRFontFlipHack)
+ (void)_setFontFlipHack:(BOOL)flip;
@end

@interface TRBoxView (TRForgetText)   /* TRBoxView.m */
- (void)tr_forgetTextOf:(NSView *)view;
@end

@interface TRLabelCell : TRRollingCell
{
  NSTextStorage *_trStorage;
  NSLayoutManager *_trLayout;
  NSTextContainer *_trContainer;
  NSRect _trUsed;
  /* What the layout was built from. */
  NSString *_trString;
  NSFont *_trFont;
  NSColor *_trColor;
  NSTextAlignment _trAlign;
  NSLineBreakMode _trBreak;
  BOOL _trEnabled, _trScreenFonts, _trValid;
  NSSize _trSize;
  /* The theme's title rect, for a frame. */
  NSRect _trForFrame, _trTitleRect;
  BOOL _trTitleValid;
  __unsafe_unretained id _trTheme;   /* compared only */
@public
  __weak NSView *_trLabel;   /* -controlView is nil until the first drawing */
}
@end

@implementation TRLabelCell
- (id)copyWithZone:(NSZone *)zone
{
  TRLabelCell *c = [super copyWithZone: zone];
  /* GNUstep copies cells bit for bit (NSCopyObject): the copy holds the
     original's pointers without having retained them. Clear them without
     a release (assigning nil would release the original's objects). */
  *(void **)(void *)&c->_trStorage = NULL; *(void **)(void *)&c->_trLayout = NULL;
  *(void **)(void *)&c->_trContainer = NULL; *(void **)(void *)&c->_trString = NULL;
  *(void **)(void *)&c->_trFont = NULL; *(void **)(void *)&c->_trColor = NULL;
  *(void **)(void *)&c->_trLabel = NULL;
  c->_trValid = NO; c->_trTitleValid = NO;
  return c;
}

BOOL TRScreenFontsNow(void)
{
  NSAffineTransformStruct ts = [[NSAffineTransform transform] transformStruct];
  NSGraphicsContext *ctxt = [NSGraphicsContext currentContext];
  if ([ctxt respondsToSelector: @selector(GSCurrentCTM)])
    ts = [(NSAffineTransform *)[(id)ctxt GSCurrentCTM] transformStruct];
  return ts.m11 == 1.0 && ts.m12 == 0.0 && ts.m21 == 0.0 && fabs(ts.m22) == 1.0;
}

- (NSRect)tr_titleRectForFrame:(NSRect)frame
{
  id theme = [NSClassFromString(@"GSTheme") performSelector: @selector(theme)];
  if (_trTitleValid && NSEqualRects(frame, _trForFrame) && theme == _trTheme) return _trTitleRect;
  _trTheme = theme;
  _trTitleRect = [self titleRectForBounds: frame];
  _trForFrame = frame;
  _trTitleValid = YES;
  return _trTitleRect;
}

- (void)tr_invalidateText { _trValid = NO; _trTitleValid = NO; }
/* The text last laid out for drawing (tests). */
- (NSString *)trellisDrawnString { return _trValid ? [[_trStorage string] copy] : nil; }
/* A new value. An empty one lets go of the last text here: drawing it
   never gets to the layout below, and a closed dialog is neither drawn
   nor laid out again. Told whether it's empty, not asking -stringValue:
   while the label's text is selected (a field editor), that has the control
   validate, which sets the value again, and round it goes. */
- (void)tr_valueChangedToEmpty:(BOOL)empty
{
  [self tr_invalidateText];
  if (!empty) return;
  NSView *label = _trLabel, *box = [label superview];
  if ([box isKindOfClass: [TRBoxView class]]) [(TRBoxView *)box tr_forgetTextOf: label];
  _trStorage = nil; _trLayout = nil; _trContainer = nil;
  _trString = nil;
}
- (void)setStringValue:(NSString *)s { [super setStringValue: s]; [self tr_valueChangedToEmpty: [s length] == 0]; }
- (void)setObjectValue:(id)o { [super setObjectValue: o]; [self tr_valueChangedToEmpty: o == nil || ([o respondsToSelector: @selector(length)] && [o length] == 0)]; }
- (void)setAttributedStringValue:(NSAttributedString *)a { [super setAttributedStringValue: a]; [self tr_valueChangedToEmpty: [a length] == 0]; }
- (void)setFont:(NSFont *)f { [super setFont: f]; [self tr_invalidateText]; }
- (void)setTextColor:(NSColor *)c { [super setTextColor: c]; [self tr_invalidateText]; }
- (void)setAlignment:(NSTextAlignment)a { [super setAlignment: a]; [self tr_invalidateText]; }
- (void)setLineBreakMode:(NSLineBreakMode)m { [super setLineBreakMode: m]; [self tr_invalidateText]; }
- (void)setWraps:(BOOL)w { [super setWraps: w]; [self tr_invalidateText]; }
- (void)setEnabled:(BOOL)e { [super setEnabled: e]; [self tr_invalidateText]; }
- (void)setBezeled:(BOOL)b { [super setBezeled: b]; [self tr_invalidateText]; }
- (void)setBordered:(BOOL)b { [super setBordered: b]; [self tr_invalidateText]; }
- (void)setPlaceholderString:(NSString *)p { [super setPlaceholderString: p]; [self tr_invalidateText]; }

/* The width of s as one line, laid out here. */
- (CGFloat)tr_lineWidthOf:(NSAttributedString *)s
{
  [_trStorage replaceCharactersInRange: NSMakeRange(0, [_trStorage length]) withAttributedString: s];
  [_trLayout glyphRangeForTextContainer: _trContainer];
  return NSWidth([_trLayout usedRectForTextContainer: _trContainer]);
}

/* A single-line label cut at its tail ends with an ellipsis. Trellis puts
   it in itself: libs-gui before 0.33 lays a truncating line out as
   clipped, so this path cut the text mid-letter with no ellipsis
   (password-manager), where the stock cell drawing shortens with "...".
   The longest prefix (whole characters, trailing spaces dropped) that
   fits with "\u2026" after it, measured by this layout so a newer
   typesetter sees a line that fits and leaves it alone. */
- (NSAttributedString *)tr_tailTruncated:(NSAttributedString *)as toWidth:(CGFloat)w height:(CGFloat)h
{
  NSString *s = [as string];
  NSUInteger n = [s length];
  if ([self wraps] || [self lineBreakMode] != NSLineBreakByTruncatingTail || n < 2 || w <= 0
      || [s rangeOfCharacterFromSet: [NSCharacterSet newlineCharacterSet]].location != NSNotFound)
    return as;
  /* Plainly short (font advances, no layout; a margin for kerning): as
     it was, with no second layout for every label that fits. */
  NSFont *f = [as attribute: NSFontAttributeName atIndex: 0 effectiveRange: NULL];
  if (f && [f widthOfString: s] < w * 0.9 - 2) return as;
  [_trContainer setContainerSize: NSMakeSize(1e7, h)];
  if ([self tr_lineWidthOf: as] <= w) return as;
  NSMutableArray *ends = [NSMutableArray array];
  for (NSUInteger i = 0; i < n; )
    {
      i = NSMaxRange([s rangeOfComposedCharacterSequenceAtIndex: i]);
      if (i < n) [ends addObject: @(i)];
    }
  NSDictionary *at = [as attributesAtIndex: n - 1 effectiveRange: NULL];
  NSAttributedString *dots = [[NSAttributedString alloc] initWithString: @"\u2026" attributes: at];
  NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
  NSAttributedString *best = dots;
  NSInteger lo = 0, hi = (NSInteger)[ends count] - 1;
  while (lo <= hi)
    {
      NSInteger mid = (lo + hi) / 2;
      NSUInteger k = [ends[mid] unsignedIntegerValue];
      while (k > 0 && [space characterIsMember: [s characterAtIndex: k - 1]]) k--;
      NSMutableAttributedString *c = [[as attributedSubstringFromRange: NSMakeRange(0, k)] mutableCopy];
      [c appendAttributedString: dots];
      if ([self tr_lineWidthOf: c] <= w) { best = c; lo = mid + 1; }
      else hi = mid - 1;
    }
  return best;
}

/* Wrapped text taller than the cell (-tr-max-lines: a card's title)
   ends its last whole line with an ellipsis: the longest prefix that,
   with "\u2026" after it, still lays out within the height. Only the
   drawn copy changes; the label's value stays whole. */
- (CGFloat)tr_wrappedHeightOf:(NSAttributedString *)s width:(CGFloat)w
{
  [_trStorage replaceCharactersInRange: NSMakeRange(0, [_trStorage length]) withAttributedString: s];
  [_trContainer setContainerSize: NSMakeSize(w, 1e7)];
  [_trLayout glyphRangeForTextContainer: _trContainer];
  return NSMaxY([_trLayout usedRectForTextContainer: _trContainer]);
}

- (NSAttributedString *)tr_wrappedTruncated:(NSAttributedString *)as size:(NSSize)size
{
  NSString *s = [as string];
  NSUInteger n = [s length];
  if (n < 2) return as;
  NSMutableArray *ends = [NSMutableArray array];
  for (NSUInteger i = 0; i < n; )
    {
      i = NSMaxRange([s rangeOfComposedCharacterSequenceAtIndex: i]);
      if (i < n) [ends addObject: @(i)];
    }
  NSDictionary *at = [as attributesAtIndex: n - 1 effectiveRange: NULL];
  NSAttributedString *dots = [[NSAttributedString alloc] initWithString: @"\u2026" attributes: at];
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSAttributedString *best = dots;
  NSInteger lo = 0, hi = (NSInteger)[ends count] - 1;
  while (lo <= hi)
    {
      NSInteger mid = (lo + hi) / 2;
      NSUInteger k = [ends[mid] unsignedIntegerValue];
      while (k > 0 && [space characterIsMember: [s characterAtIndex: k - 1]]) k--;
      NSMutableAttributedString *c = [[as attributedSubstringFromRange: NSMakeRange(0, k)] mutableCopy];
      [c appendAttributedString: dots];
      if ([self tr_wrappedHeightOf: c width: size.width] <= size.height + 0.5) { best = c; lo = mid + 1; }
      else hi = mid - 1;
    }
  return best;
}

- (void)drawInteriorWithFrame:(NSRect)cellFrame inView:(NSView *)controlView
{
  id value = [self objectValue];
  if (([controlView isKindOfClass: [NSControl class]] && [(NSControl *)controlView currentEditor] != nil)
      || ![[NSView focusView] isFlipped]
      || [value isKindOfClass: [NSAttributedString class]] || [[self stringValue] length] == 0)
    {
      [super drawInteriorWithFrame: cellFrame inView: controlView];
      return;
    }
  NSRect rect = [self tr_titleRectForFrame: cellFrame];
  if (rect.size.width <= 0 || rect.size.height <= 0) return;
  if (_trRoll != nil && [self tr_drawRollIn: rect]) return;
  NSString *str = [self stringValue];
  NSFont *font = [self font];
  NSColor *color = [self textColor];
  BOOL enabled = [self isEnabled], screen = TRScreenFontsNow();
  if (!_trValid || _trString != str || _trFont != font || _trColor != color || _trAlign != [self alignment]
      || _trBreak != [self lineBreakMode] || _trEnabled != enabled || _trScreenFonts != screen
      || !NSEqualSizes(_trSize, rect.size))
    {
      NSAttributedString *as = [self attributedStringValue];
      if (!enabled && [as length])
        {
          NSMutableDictionary *at = [[as attributesAtIndex: 0 effectiveRange: NULL] mutableCopy];
          at[NSForegroundColorAttributeName] = [NSColor disabledControlTextColor];
          as = [[NSAttributedString alloc] initWithString: [as string] attributes: at];
        }
      if (_trStorage == nil)
        {
          _trStorage = [NSTextStorage new];
          _trLayout = [NSLayoutManager new];
          [_trStorage addLayoutManager: _trLayout];
          _trContainer = [[NSTextContainer alloc] initWithContainerSize: rect.size];
          [_trContainer setLineFragmentPadding: 0];
          [_trLayout addTextContainer: _trContainer];
        }
      [_trLayout setUsesScreenFonts: screen];
      as = [self tr_tailTruncated: as toWidth: rect.size.width height: rect.size.height];
      [_trStorage replaceCharactersInRange: NSMakeRange(0, [_trStorage length]) withAttributedString: as];
      [_trContainer setContainerSize: rect.size];
      NSRange laid = [_trLayout glyphRangeForTextContainer: _trContainer];
      _trUsed = [_trLayout usedRectForTextContainer: _trContainer];
      /* Lines past the container's height aren't laid out at all: not
         every glyph placed means it overflows. */
      if ([self wraps] && (NSMaxRange(laid) < [_trLayout numberOfGlyphs] || NSMaxY(_trUsed) > rect.size.height + 0.5))
        {
          as = [self tr_wrappedTruncated: as size: rect.size];
          [_trStorage replaceCharactersInRange: NSMakeRange(0, [_trStorage length]) withAttributedString: as];
          [_trContainer setContainerSize: rect.size];
          [_trLayout glyphRangeForTextContainer: _trContainer];
          _trUsed = [_trLayout usedRectForTextContainer: _trContainer];
        }
      _trString = str; _trFont = font; _trColor = color; _trAlign = [self alignment];
      _trBreak = [self lineBreakMode]; _trEnabled = enabled; _trScreenFonts = screen; _trSize = rect.size;
      _trValid = YES;
    }
  /* As NSStringDrawing's draw_in_rect (a flipped focus view). */
  BOOL clip = !(_trUsed.origin.x >= 0 && _trUsed.origin.y <= 0
                && NSMaxX(_trUsed) <= rect.size.width && NSMaxY(_trUsed) <= rect.size.height);
  if (clip)
    {
      [NSGraphicsContext saveGraphicsState];
      NSRectClip(rect);
    }
  NSRange r = [_trLayout glyphRangeForBoundingRect: NSMakeRect(0, 0, rect.size.width, rect.size.height)
                                   inTextContainer: _trContainer];
  [_trLayout drawBackgroundForGlyphRange: r atPoint: rect.origin];
  [_trLayout drawGlyphsForGlyphRange: r atPoint: rect.origin];
  if (clip) [NSGraphicsContext restoreGraphicsState];
}
@end
#endif

/* The items of a <menu>, made as it opens. What's wrong with them was
   found when the element that names it was loaded. */
NSArray<NSMenuItem *> *TRMenuItemsFrom(TRMarkupElement *menu, id owner)
{
  NSMutableArray *out = [NSMutableArray array];
  for (TRMarkupElement *c in menu.children)
    {
      if ([c.name isEqualToString: @"separator"]) { [out addObject: [NSMenuItem separatorItem]]; continue; }
      NSDictionary *a = c.attributes;
      BOOL off = a[@"enabled"] && !TRYes(a[@"enabled"]);
      NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: a[@"title"] ?: [c text] ?: @""
                                                  action: off ? NULL : NSSelectorFromString(a[@"action"]) keyEquivalent: @""];
      [mi setTarget: owner];
      [mi setEnabled: !off];
      if (a[@"arg"]) [mi setRepresentedObject: a[@"arg"]];
      if (a[@"key"])
        {
          NSEventModifierFlags mask = 0;
          NSString *key = TRKeyFromMarkup(a[@"key"], &mask, NULL);
          if (key) { [mi setKeyEquivalent: key]; [mi setKeyEquivalentModifierMask: mask]; }
        }
      if ([a[@"icon"] length])
        {
          NSImage *img = TRIconSharedImage(a[@"icon"], 16, TRIconRightToLeft(c));
          if (img) [mi setImage: img];
        }
      [out addObject: mi];
    }
  return out;
}

/* The name of an icon-only More menu that has none of its own: the
   string the action bar's More segment uses, looked up in Trellis's
   Localizable.strings when an app or bundle supplies one. */
static NSString *TRHeaderMoreName(void)
{
  return [[NSBundle bundleForClass: [TRWindowHeader class]] localizedStringForKey: @"More" value: @"More" table: nil];
}

/* Where Trellis's Copy commands write (+copyPasteboard). */
static NSPasteboard *gCopyPasteboard;

NSPasteboard *TRCopyPasteboard(void)
{
  return gCopyPasteboard ?: [NSPasteboard generalPasteboard];
}

@implementation TRLoader

+ (NSPasteboard *)copyPasteboard { return gCopyPasteboard; }
+ (void)setCopyPasteboard:(NSPasteboard *)board { gCopyPasteboard = board; }

/* The element's white-space, as its unconditional rules and style set it
   (the last one wins), or nil. */
static NSString *TRWhiteSpaceOf(TRMarkupDocument *doc, TRMarkupElement *e)
{
  NSString *ws = nil;
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    {
      if (m.condition != nil || [m.declarations rangeOfString: @"white-space"].location == NSNotFound) continue;
      for (NSString *d in [m.declarations componentsSeparatedByString: @";"])
        {
          NSRange c = [d rangeOfString: @":"];
          if (c.location == NSNotFound) continue;
          NSString *k = [[d substringToIndex: c.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([k isEqualToString: @"white-space"])
            ws = [[[d substringFromIndex: NSMaxRange(c)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        }
    }
  return ws;
}

/* An element's text as written. pre and pre-wrap: every space and line
   break, less a line break right after the start tag and a last line of
   only spaces before the end tag (the markup's own indentation, as HTML's
   <pre> drops the first). pre-line: the line breaks, spaces in each line
   collapsed, empty lines at the ends dropped. */
static NSString *TRPreformattedText(TRMarkupElement *e, BOOL collapseSpaces)
{
  NSMutableString *raw = [NSMutableString string];
  for (id c in e.content) if ([c isKindOfClass: [NSString class]]) [raw appendString: c];
  [raw replaceOccurrencesOfString: @"\r\n" withString: @"\n" options: 0 range: NSMakeRange(0, [raw length])];
  NSMutableArray *lines = [[raw componentsSeparatedByString: @"\n"] mutableCopy];
  NSCharacterSet *blank = [NSCharacterSet whitespaceCharacterSet];
  if (collapseSpaces)
    {
      for (NSUInteger i = 0; i < [lines count]; i++)
        {
          NSMutableArray *w = [NSMutableArray array];
          for (NSString *p in [lines[i] componentsSeparatedByCharactersInSet: blank]) if ([p length]) [w addObject: p];
          lines[i] = [w componentsJoinedByString: @" "];
        }
      while ([lines count] && [lines[0] length] == 0) [lines removeObjectAtIndex: 0];
      while ([lines count] && [[lines lastObject] length] == 0) [lines removeLastObject];
    }
  else
    {
      if ([lines count] > 1 && [lines[0] length] == 0) [lines removeObjectAtIndex: 0];
      if ([lines count] > 1 && [[lines lastObject] stringByTrimmingCharactersInSet: blank].length == 0) [lines removeLastObject];
    }
  return [lines componentsJoinedByString: @"\n"];
}

void TRSetAccessibilityButton(NSView *view);   /* TRBoxView.m */
TRMarkupElement *TRSourceElement(NSView *view);

static NSTextField *TRMakeLabelOf(Class class, NSString *text, BOOL wraps)
{
  NSTextField *f = [[class alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
#ifdef GNUSTEP
  TRLabelCell *cell = [[TRLabelCell alloc] initTextCell: @""];
  cell->_trLabel = f;
  [f setCell: cell];
#else
  [f setCell: [[TRRollingCell alloc] initTextCell: @""]];
#endif
  [f setStringValue: text ?: @""];
  [f setEditable: NO];
  [f setSelectable: NO];
  [f setBezeled: NO];
  [f setBordered: NO];
  [f setDrawsBackground: NO];
  /* Explicit either way: GNUstep text-field cells wrap by default, Apple's
     do not. Labels are single-line unless asked; lint flags clipping. */
  [[f cell] setWraps: wraps];
  [[f cell] setLineBreakMode: wraps ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail];
  return f;
}
static NSTextField *TRMakeLabel(NSString *text, BOOL wraps) { return TRMakeLabelOf([NSTextField class], text, wraps); }

/* Builds the view for one element (and its subtree). */
BOOL TROwnerHasAction(NSString *action, NSString *attribute, TRMarkupElement *e, TRMarkupDocument *doc, id owner, NSError **error)
{
  if (!TRActionAllowed(action))
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@' is not allowed here (allowed: %@)", attribute, action, TRAllowedActionList());
      return NO;
    }
  if (owner != nil && ![owner respondsToSelector: NSSelectorFromString(action)])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@", attribute, action,
                                            NSStringFromClass([owner class]), action);
      return NO;
    }
  return YES;
}

/* sort=, sort-direction=, sorts= and autosave= of a <table> or an <outline>. */
+ (BOOL)tr_setUpSortOf:(TRTableView *)tv from:(TRMarkupElement *)e columns:(NSArray<TRTableColumn *> *)cols
              document:(TRMarkupDocument *)doc error:(NSError **)error
{
  NSDictionary *a = e.attributes;
  if (a[@"sorts"] && ![@[ @"trellis", @"app" ] containsObject: a[@"sorts"]])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ sorts=\"%@\">: trellis (the default) or app", e.name, a[@"sorts"]);
      return NO;
    }
  tv.sortsInApp = [a[@"sorts"] isEqualToString: @"app"];
  if (a[@"sort-direction"] && ![@[ @"ascending", @"descending" ] containsObject: a[@"sort-direction"]])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ sort-direction=\"%@\">: ascending or descending", e.name, a[@"sort-direction"]);
      return NO;
    }
  NSUInteger at = a[@"sort"] ? [[cols valueForKey: @"identifier"] indexOfObject: a[@"sort"]] : NSNotFound;
  tv.sortAscending = a[@"sort-direction"] ? [a[@"sort-direction"] isEqualToString: @"ascending"]
                                          : at == NSNotFound || !cols[at].sortsDescendingFirst;
  if (a[@"sort"])
    {
      if (at == NSNotFound)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ sort=\"%@\">: not one of its columns' ids", e.name, a[@"sort"]);
          return NO;
        }
      tv.sortColumn = a[@"sort"];
    }
  if ([a[@"autosave"] length]) tv.autosaveName = a[@"autosave"];   /* after sort=: a kept sort wins */
  return YES;
}

/* The <table-column>s of a <table> or an <outline>; nil with *error. */
+ (NSArray<TRTableColumn *> *)tr_columnsOf:(TRMarkupElement *)e owner:(id)owner document:(TRMarkupDocument *)doc error:(NSError **)error
{
  NSMutableArray *cols = [NSMutableArray array];
  NSMutableSet *ids = [NSMutableSet set];
  for (TRMarkupElement *c in e.children)
    {
      if (![c.name isEqualToString: @"table-column"])
        {
          if (error) *error = TRLoadError(doc, c, @"<%@> holds <table-column>s, not <%@>", e.name, c.name);
          return nil;
        }
      NSDictionary *ca = c.attributes;
      NSString *why = TRTableColumnProblem(c);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column>: %@", why);
          return nil;
        }
      TRTableColumn *col = [TRTableColumn new];
      col.editsOnDoubleClick = ca[@"edit-on"] != nil;
      if (ca[@"open-action"])
        {
          if (!TROwnerHasAction(ca[@"open-action"], @"open-action", c, doc, owner, error)) return nil;
          col.openAction = NSSelectorFromString(ca[@"open-action"]);
        }
      col.identifier = ca[@"id"] ?: ca[@"sort-key"] ?: ca[@"bind"] ?: [NSString stringWithFormat: @"column%lu", (unsigned long)[cols count]];
      if ([ids containsObject: col.identifier])
        {
          if (error) *error = TRLoadError(doc, c, @"<table-column id=\"%@\">: two columns with one id", col.identifier);
          return nil;
        }
      [ids addObject: col.identifier];
      col.title = ca[@"title"] ?: @"";
      col.sortKey = ca[@"sort-key"];
      col.bindKey = ca[@"bind"];
      if (ca[@"sort-first"] && ![@[ @"ascending", @"descending" ] containsObject: ca[@"sort-first"]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column sort-first=\"%@\">: ascending or descending", ca[@"sort-first"]);
          return nil;
        }
      col.sortsDescendingFirst = [ca[@"sort-first"] isEqualToString: @"descending"];
      if (ca[@"icon"])
        {
          if (TRIconImage(ca[@"icon"], 14, NO) == nil)
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column icon=\"%@\">: not an icon Trellis has", ca[@"icon"]);
              return nil;
            }
          if ([col.title length] == 0)
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column icon=>: give it a title= too (its tooltip and accessible name)");
              return nil;
            }
          col.iconName = ca[@"icon"];
        }
      NSString *w = ca[@"width"];
      if (w && ![w isEqualToString: @"flex"])
        {
          if (!([w doubleValue] > 0))
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column width=\"%@\">: points (110) or flex", w);
              return nil;
            }
          col.width = [w doubleValue];
        }
      if (ca[@"min-width"]) col.minWidth = [ca[@"min-width"] doubleValue];
      if (ca[@"align"])
        {
          if (![@[ @"start", @"center", @"end" ] containsObject: ca[@"align"]])
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<table-column align=\"%@\">: start, center or end", ca[@"align"]);
              return nil;
            }
          col.align = ca[@"align"];
        }
      for (TRMarkupElement *t in c.children)
        {
          if (![t.name isEqualToString: @"template"] || [t.children count] != 1 || col.templateElement)
            {
              if (error) *error = TRLoadError(doc, t, @"<table-column> may hold one <template> with one child (the cell)");
              return nil;
            }
          col.templateElement = t;
          col.document = doc;
        }
      if (col.templateElement == nil && col.bindKey == nil && col.sortKey == nil)
        {
          if (error) *error = TRLoadError(doc, c, @"<table-column id=\"%@\">: give it a <template> cell, or bind= (a label showing that property)", col.identifier);
          return nil;
        }
      [cols addObject: col];
    }
  if ([cols count] == 0)
    {
      if (error) *error = TRLoadError(doc, e, @"<%@> has no <table-column>s", e.name);
      return nil;
    }
  return cols;
}

/* selection= and the actions of a <table> or an <outline>. */
+ (BOOL)tr_setUpRowsOf:(TRTableView *)tv from:(TRMarkupElement *)e owner:(id)owner document:(TRMarkupDocument *)doc
                 error:(NSError **)error
{
  NSDictionary *a = e.attributes;
  NSString *sel = a[@"selection"] ?: @"single";
  if (![@[ @"none", @"single", @"multiple" ] containsObject: sel])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ selection=\"%@\">: none, single or multiple", e.name, sel);
      return NO;
    }
  tv.allowsSelection = ![sel isEqualToString: @"none"];
  tv.allowsMultipleSelection = [sel isEqualToString: @"multiple"];
  for (NSString *k in @[ @"action", @"selection-action", @"sort-action" ])
    {
      NSString *act = a[k];
      if (act == nil) continue;
      if (!TRActionAllowed(act))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@' is not allowed here (allowed: %@)", act, TRAllowedActionList());
          return NO;
        }
      SEL s = NSSelectorFromString(act);
      if (owner != nil && ![owner respondsToSelector: s])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@", k, act, NSStringFromClass([owner class]), act);
          return NO;
        }
      if ([k isEqualToString: @"action"]) tv.action = s;
      else if ([k isEqualToString: @"selection-action"]) tv.selectionAction = s;
      else tv.sortAction = s;
    }
  tv.target = owner;
  return YES;
}

/* -viewForElement:..., for a view that goes into a box next. */
+ (NSView *)viewToAddForElement:(TRMarkupElement *)e document:(TRMarkupDocument *)doc
                          owner:(id)owner error:(NSError **)error
{
  TRSourceStopWaiting();
  gTRSourceToAdd = YES;
  NSView *v = [self viewForElement: e document: doc owner: owner error: error];
  gTRSourceToAdd = NO;
  if (gTRSourceWaiting.view != v)
    {
      if (v != nil) TRSourceStopWaiting();   /* it's inside v */
      gTRSourceWaiting.view = nil;
      gTRSourceWaiting.element = nil;
    }
  return v;
}

+ (NSView *)viewForElement:(TRMarkupElement *)e document:(TRMarkupDocument *)doc
                     owner:(id)owner error:(NSError **)error
{
  BOOL toAdd = gTRSourceToAdd;
  gTRSourceToAdd = NO;
  NSString *n = e.name;
  NSDictionary *a = e.attributes;
  NSString *text = [e text];
  NSView *v = nil;
  BOOL container = NO;

  if (TRIsRegionName(n))
    {
      /* A box's children loop takes the ones it can hold. */
      if (error) *error = TRLoadErrorOfKind(doc, e, @"region", @"%@", TRRegionProblem(e)
        ?: [NSString stringWithFormat: @"<%@> can't be used here; put a <column> or a <row> around it", n]);
      return nil;
    }

  /* App-defined elements and the allow-list (TRLoadOptions). */
  NSDictionary *props = nil;
  BOOL registeredElement = gTRLoadOptions.registry != nil && [gTRLoadOptions.registry.elementNames containsObject: n];
  if (registeredElement && gTRLoadOptions.isolatesElementErrors && !gTRBoundaryActive)
    {
      /* Error boundary: build it; on failure, the fallback instead. */
      gTRBoundaryActive = YES;
      NSError *err = nil;
      NSView *built = nil;
      @try { built = [self viewForElement: e document: doc owner: owner error: &err]; }
      @finally { gTRBoundaryActive = NO; }
      if (built != nil) return built;
      if (gTRLoadOptions->_boundaryErrors == nil) gTRLoadOptions->_boundaryErrors = [NSMutableArray array];
      if (err) [gTRLoadOptions->_boundaryErrors addObject: err];
      return [self fallbackForElement: e document: doc owner: owner error: error];
    }
  if (gTRSchemaSkipFallbackCheck == NO && [n isEqualToString: @"fallback"])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"element", @"<fallback> belongs inside a registered element or component");
      return nil;
    }
  if (gTRLoadSchema)
    {
      NSError *err = nil;
      props = [gTRLoadSchema checkElement: e inDocument: doc error: &err];
      if (props == nil)
        {
          if (error) *error = err;
          return nil;
        }
    }
  TRElementFactory factory = gTRLoadOptions.registry ? [gTRLoadOptions.registry factoryForElement: n] : nil;
  BOOL component = gTRLoadOptions.registry != nil && [gTRLoadOptions.registry.componentNames containsObject: n];

  BOOL isRole = !component && factory == nil && [TRRoleElementNames() containsObject: n];   /* the app's own shadows a role */
  /* <view-switcher> is the native segmented control (view-item children);
     a view-item anywhere else is an error. */
  if (isRole && [n isEqualToString: @"view-switcher"]) isRole = NO;
  /* <action-bar> is native too: one segmented control (TRActionBar). */
  if (isRole && [n isEqualToString: @"action-bar"]) isRole = NO;
  if (isRole && [n isEqualToString: @"view-item"])
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"element", @"<view-item> belongs inside <view-switcher>");
      return nil;
    }
  /* A component role takes action= and arg= as props (its pack puts them
     on the control inside); the generic wiring below skips it. */
  BOOL roleActionAsProp = isRole && ![n isEqualToString: @"window-header"];

  if (([n isEqualToString: @"label"] || [n isEqualToString: @"text"]) && a[@"kind"] && ![TRLabelKinds() containsObject: a[@"kind"]])
    {
      /* The type ramp (since 0.13); an unknown kind used to load unstyled. */
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ kind=\"%@\">: use %@", n, a[@"kind"],
                                            [TRLabelKinds() componentsJoinedByString: @", "]);
      return nil;
    }
  if (isRole && [n isEqualToString: @"window-header"])
    {
      v = [self windowHeaderForElement: e document: doc owner: owner error: error];
      if (v == nil) return nil;
    }
  else if (isRole)
    {
      /* A role (docs/design-roles.md): the props Trellis defines for it,
         drawn by the active theme's pack. */
      TRRolePack *pack = [TRRolePack packForRole: n];
      if (pack == nil)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"element", @"<%@> is a role that isn't built yet (see docs/design-roles.md)", n);
          return nil;
        }
      NSError *err = nil;
      NSDictionary *rp = [TRRoleSchema() checkElement: e inDocument: doc error: &err];
      if (rp == nil)
        {
          if (error) *error = err;
          return nil;
        }
      /* icon= is an attribute every element has; roles read it as a prop. */
      if (a[@"icon"])
        {
          NSMutableDictionary *m = [rp mutableCopy];
          m[@"icon"] = a[@"icon"];
          rp = m;
        }
      if (roleActionAsProp && (a[@"action"] || a[@"arg"]))
        {
          NSMutableDictionary *m = [rp mutableCopy];
          if (a[@"action"]) m[@"action"] = a[@"action"];
          if (a[@"arg"]) m[@"arg"] = a[@"arg"];
          rp = m;
        }
      /* <tag kind="accent">Waiting</tag>: the text is the text prop. */
      NSString *body = [e.text stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([n isEqualToString: @"code-block"] && [body length])
        {
          /* Code keeps its spaces and line breaks: the raw text runs
             (e.text joins words with single spaces). */
          NSMutableString *raw = [NSMutableString string];
          for (id c in e.content) if ([c isKindOfClass: [NSString class]]) [raw appendString: c];
          body = TRCodeBlockText(raw);
        }
      if ([body length] && a[@"text"] == nil && TRRoleSchema().elements[n][@"text"] != nil)
        {
          NSMutableDictionary *m = [rp mutableCopy];
          m[@"text"] = body;
          rp = m;
        }
      if ([n isEqualToString: @"row-list"] && (a[@"folded"] || a[@"autosave"]) && !a[@"foldable"])
        {
          /* folded= (or autosave=) makes a row-list foldable. */
          NSMutableDictionary *m = [rp mutableCopy];
          m[@"foldable"] = @"yes";
          rp = m;
        }
      if ([n isEqualToString: @"avatar-group"])
        {
          /* Only avatars; "+N" for those past max. */
          NSUInteger count = 0;
          for (TRMarkupElement *c in e.children)
            {
              if (![c.name isEqualToString: @"avatar"])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"element", @"<avatar-group> holds only <avatar>s, not <%@>", c.name);
                  return nil;
                }
              count++;
            }
          NSInteger max = [rp[@"max"] integerValue] > 0 ? [rp[@"max"] integerValue] : 3;
          NSMutableDictionary *m = [rp mutableCopy];
          m[@"more"] = (NSInteger)count > max ? [NSString stringWithFormat: @"+%ld", (long)(count - max)] : @"";
          rp = m;
        }
      if ([n isEqualToString: @"avatar"])
        {
          /* Initials, and a colour as libadwaita picks one: g_str_hash of
             the name (djb2 over signed bytes) % 14 + 1, so a name gets the
             colour it has in GNOME apps. The initials are 40% of the size. */
          NSMutableDictionary *m = [rp mutableCopy];
          uint32_t h = 5381;
          for (const char *p = [rp[@"name"] UTF8String] ?: ""; *p; p++) h = (h << 5) + h + (uint32_t)(int32_t)(int8_t)*p;
          m[@"color"] = @(h % 14 + 1);
          m[@"initials"] = [TRTokenField initialsForToken: rp[@"name"]];
          rp = m;
        }
      if ([n isEqualToString: @"person"] && [rp[@"initials"] length] == 0 && [rp[@"name"] length])
        {
          /* Initials from the name, as a token chip shows them. */
          NSMutableDictionary *m = [rp mutableCopy];
          m[@"initials"] = [TRTokenField initialsForToken: rp[@"name"]];
          rp = m;
        }
      {
        /* {context} in a template (since 0.14): the nearest role this
           one sits in at the use site, or "none": a pack can tell a row
           in a group from one in a row-list, or a banner in a page
           (adwaita: a chevron on a group row that opens something, a
           property value's size, a callout banner). */
        NSString *ctx = @"none";
        for (TRMarkupElement *p = e.parent; p != nil; p = p.parent)
          if ([TRRoleElementNames() containsObject: p.name]) { ctx = p.name; break; }
        NSMutableDictionary *m = [rp mutableCopy];
        m[@"context"] = ctx;
        rp = m;
      }
      v = [self viewForComponentElement: e props: rp registry: pack.registry document: doc owner: owner error: error];
      if (v == nil) return nil;
      TRHideEmptyTemplateParts(v);
      {
        extern void TRRoleNoteLoaded(NSView *v, NSString *name, NSDictionary *props);
        TRRoleNoteLoaded(v, n, rp);
      }
      if ([n isEqualToString: @"avatar"] && [v isKindOfClass: [TRBoxView class]])
        {
          /* size= (a template's style can't take a prop): the circle, and
             initials at 40% of it. */
          CGFloat d = [rp[@"size"] doubleValue] > 0 ? [rp[@"size"] doubleValue] : 32;
          [(TRBoxView *)v setStyleDeclarations: [NSString stringWithFormat: @"width: %gpx; height: %gpx", d, d]];
          NSView *ini = [TRLoader viewWithIdentifier: @"tr-avatar-initials" inView: v];
          if ([[ini superview] isKindOfClass: [TRBoxView class]])
            [(TRBoxView *)[ini superview] setStyleDeclarations: [NSString stringWithFormat: @"font-size: %gpx", round(d * 0.4)] forSubview: ini];
        }
      if ([n isEqualToString: @"avatar-group"] && [v isKindOfClass: [TRBoxView class]])
        {
          /* Each avatar after the first overlaps the last by a quarter of
             the size (as GNOME and WinUI stacks do); an avatar without its
             own size= takes the group's; past max they're hidden and the
             "+N" circle counts them. The lint knows this overlap is meant. */
          CGFloat d = [rp[@"size"] doubleValue] > 0 ? [rp[@"size"] doubleValue] : 24;
          NSInteger max = [rp[@"max"] integerValue] > 0 ? [rp[@"max"] integerValue] : 3;
          NSString *overlap = [NSString stringWithFormat: @"margin-inline-start: -%gpx", round(d / 4)];
          TRBoxView *slot = (TRBoxView *)[TRLoader viewWithIdentifier: @"trslot-" inView: v];
          NSArray *kids = [slot isKindOfClass: [TRBoxView class]] ? [[slot subviews] copy] : @[];
          NSMutableArray *names = [NSMutableArray array];
          NSUInteger i = 0;
          for (TRMarkupElement *c in e.children)
            {
              if (i >= [kids count]) break;
              NSView *av = kids[i];
              if (c.attributes[@"size"] == nil && [av isKindOfClass: [TRBoxView class]])
                {
                  [(TRBoxView *)av setStyleDeclarations: [NSString stringWithFormat: @"width: %gpx; height: %gpx", d, d]];
                  NSView *ini = [TRLoader viewWithIdentifier: @"tr-avatar-initials" inView: av];
                  if ([[ini superview] isKindOfClass: [TRBoxView class]])
                    [(TRBoxView *)[ini superview] setStyleDeclarations: [NSString stringWithFormat: @"font-size: %gpx", round(d * 0.4)]
                                                          forSubview: ini];
                }
              if (i > 0) [slot setStyleDeclarations: overlap forSubview: av];
              if ((NSInteger)i >= max) [slot setHidden: YES forSubview: av];
              if ([c.attributes[@"name"] length]) [names addObject: c.attributes[@"name"]];
              i++;
            }
          NSView *more = [TRLoader viewWithIdentifier: @"tr-avatar-group-more" inView: v];
          if ([[more superview] isKindOfClass: [TRBoxView class]] && [more isKindOfClass: [TRBoxView class]])
            {
              TRBoxView *mh = (TRBoxView *)[more superview];
              if ([rp[@"more"] length] == 0) [mh setHidden: YES forSubview: more];
              else
                {
                  [mh setStyleDeclarations: [NSString stringWithFormat: @"width: %gpx; height: %gpx; %@", d, d, overlap] forSubview: more];
                  NSView *mt = [TRLoader viewWithIdentifier: @"tr-avatar-group-more-text" inView: more];
                  if ([[mt superview] isKindOfClass: [TRBoxView class]])
                    [(TRBoxView *)[mt superview] setStyleDeclarations: [NSString stringWithFormat: @"font-size: %gpx", round(d * 0.4)]
                                                         forSubview: mt];
                }
            }
          /* One name for the stack: "Jordan Lee, Sam Rivera and 2 more". */
          if ([v tr_accessibilityLabel] == nil && [names count])
            {
              NSArray *shown = [names subarrayWithRange: NSMakeRange(0, MIN((NSUInteger)max, [names count]))];
              NSString *label = [shown componentsJoinedByString: @", "];
              if ([names count] > [shown count])
                label = [NSString stringWithFormat: @"%@ and %lu more", label, (unsigned long)([names count] - [shown count])];
              [v tr_setAccessibilityLabel: label];
            }
        }
      if ([n isEqualToString: @"person"])
        {
          /* The picture when there is one, else the initials. */
          NSImageView *pic = (NSImageView *)[TRLoader viewWithIdentifier: @"tr-person-image" inView: v];
          NSView *ini = [TRLoader viewWithIdentifier: @"tr-person-initials" inView: v];
          BOOL hasPicture = [pic isKindOfClass: [NSImageView class]] && [pic image] != nil;
          NSView *gone = hasPicture ? ini : pic;
          if ([[gone superview] isKindOfClass: [TRBoxView class]]) [(TRBoxView *)[gone superview] setHidden: YES forSubview: gone];
          if ([rp[@"name"] length] && [v tr_accessibilityLabel] == nil) [v tr_setAccessibilityLabel: rp[@"name"]];
        }
      if ([n isEqualToString: @"card"])
        {
          /* Card parts: the head shows with a title or a title-end, the
             status with a word; a plain card is as it was. One name for
             the card: "Parser, Building". */
          NSView *head = [TRLoader viewWithIdentifier: @"tr-card-head" inView: v];
          NSView *end = [TRLoader viewWithIdentifier: @"trslot-title-end" inView: v];
          BOOL hasEnd = end != nil && [[end subviews] count] > 0;
          if ([[head superview] isKindOfClass: [TRBoxView class]] && [rp[@"title"] length] == 0 && !hasEnd)
            [(TRBoxView *)[head superview] setHidden: YES forSubview: head];
          NSView *status = [TRLoader viewWithIdentifier: @"tr-card-status" inView: v];
          if ([[status superview] isKindOfClass: [TRBoxView class]] && [rp[@"status"] length] == 0)
            [(TRBoxView *)[status superview] setHidden: YES forSubview: status];
          NSMutableArray *words = [NSMutableArray array];
          if ([rp[@"title"] length]) [words addObject: rp[@"title"]];
          if ([rp[@"status"] length]) [words addObject: rp[@"status"]];
          if ([words count] && [v tr_accessibilityLabel] == nil) [v tr_setAccessibilityLabel: [words componentsJoinedByString: @", "]];
        }
      /* bind= on a role with text binds that text (its pack's label). */
      if (a[@"bind"] && TRRoleTextLabel(v) != nil)
        {
          NSMutableDictionary *spec = [NSMutableDictionary dictionary];
          spec[@"bind"] = a[@"bind"];
          if (a[@"format"]) spec[@"format"] = a[@"format"];
          TRBindingRecord(TRRoleTextLabel(v), spec);
          NSMutableDictionary *ma = [a mutableCopy];
          [ma removeObjectForKey: @"bind"];
          [ma removeObjectForKey: @"format"];
          a = ma;
        }
      if ([n isEqualToString: @"entry-row"])
        {
          /* The pack's entry-field kind on the row's own field(s): CSS,
             and -tr-bordered: no for a bare field (AdwEntryRow). */
          NSString *fcss = TRKindCSS(@"entry-field", @"default");
          NSString *fb = TRKindDirective(@"entry-field", @"default", @"bordered");
          BOOL bare = fb != nil && !TRYes(fb);
          for (TRMarkupElement *c in e.children)
            {
              if (c.attributes[@"slot"] != nil) continue;
              NSMutableArray *fields = [NSMutableArray array];
              if ([c identifier]) { NSView *fv = [TRLoader viewWithIdentifier: [c identifier] inView: v]; if (fv) [fields addObject: fv]; }
              else if ([c.name isEqualToString: @"textarea"]) [fields addObjectsFromArray: [TRLoader tr_allViewsOfClass: [TRTextArea class] in: v]];
              else if ([c.name isEqualToString: @"field"] || [c.name isEqualToString: @"tokens"])
                {
                  /* A field with no id (adwaita: the stock settings and
                     form screens drew it boxed inside the row): the
                     row's editable text field, not the pack's own labels
                     (ids tr-...) nor a text area's insides. */
                  for (NSTextField *tf in [TRLoader tr_allViewsOfClass: [NSTextField class] in: v])
                    {
                      if ([[tf identifier] hasPrefix: @"tr-"]) continue;
                      if (![tf isEditable] && ![tf isBezeled]) continue;
                      BOOL inArea = NO;
                      for (NSView *s = [tf superview]; s != nil && s != v; s = [s superview])
                        if ([s isKindOfClass: [TRTextArea class]]) { inArea = YES; break; }
                      if (!inArea && ![fields containsObject: tf]) [fields addObject: tf];
                    }
                }
              for (NSView *fv in fields)
                {
                  if ([fv isKindOfClass: [TRTextArea class]])
                    {
                      [(TRTextArea *)fv setDrawsFieldBezel: !bare];
                      [(TRTextArea *)fv setBareFieldInset: bare];
                    }
                  else if (bare && [fv isKindOfClass: [NSTextField class]])
                    {
                      [(NSTextField *)fv setBezeled: NO];
                      [(NSTextField *)fv setBordered: NO];
                      [(NSTextField *)fv setDrawsBackground: NO];
                    }
                  if ([fcss length] && [[fv superview] isKindOfClass: [TRBoxView class]])
                    [(TRBoxView *)[fv superview] setStyleDeclarations: TRResolveVars(fcss, doc, c) forSubview: fv];
                }
            }
        }
      if ([n isEqualToString: @"list-row"] || [n isEqualToString: @"switch-row"])
        {
          /* The pack's popup kind "row" on a <popup> at the row's end
             (adwaita: AdwComboRow, the value and a chevron with no fill):
             its CSS and -tr-theme-style, as entry-field is for an
             entry-row's field. Without an id, the row's only pop-up. */
          NSString *pcss = TRKindCSS(@"popup", @"row");
          NSString *pts = TRKindDirective(@"popup", @"row", @"theme-style");
          if ([pcss length] || [pts length])
            {
              NSUInteger popups = 0;
              for (TRMarkupElement *c in e.children) if ([c.name isEqualToString: @"popup"]) popups++;
              for (TRMarkupElement *c in e.children)
                {
                  if (![c.name isEqualToString: @"popup"] || ![c.attributes[@"slot"] isEqualToString: @"end"]) continue;
                  NSView *pv = nil;
                  if ([c identifier]) pv = [TRLoader viewWithIdentifier: [c identifier] inView: v];
                  else if (popups == 1)
                    {
                      NSArray *all = [TRLoader tr_allViewsOfClass: [NSPopUpButton class] in: v];
                      if ([all count] == 1) pv = all[0];
                    }
                  if (![pv isKindOfClass: [NSPopUpButton class]]) continue;
                  if ([pts length] && [pv respondsToSelector: @selector(setGSThemeStyle:)])
                    [(id<TRGSThemeStyle>)pv setGSThemeStyle: pts];
                  if ([pcss length] && [[pv superview] isKindOfClass: [TRBoxView class]])
                    [(TRBoxView *)[pv superview] setStyleDeclarations: TRResolveVars(pcss, doc, c) forSubview: pv];
                }
            }
        }
      if (([n isEqualToString: @"entry-row"] || [n isEqualToString: @"list-row"]) && [v isKindOfClass: [TRBoxView class]])
        TRRegisterFocusWithinRoot((TRBoxView *)v, TRResolveVars(TRKindCSS(n, @"focus"), doc, e));
      if ([n isEqualToString: @"group"])
        {
          TRAlignEntryRowLabels(v);
          TRGroupCollectEntryMeta(v);
        }
      if ([n isEqualToString: @"form-actions"])
        {
          /* Buttons in the pack's dialog order (cancel/primary), Return
             and Escape on them; header placement is done once the
             document is built (+tr_placeFormActionsIn:). */
          NSMutableArray *pairs = [NSMutableArray array];
          for (TRMarkupElement *c in e.children)
            {
              if (c.attributes[@"slot"] != nil || ![c.name isEqualToString: @"button"]) continue;
              NSView *bv = nil;
              NSUInteger idx = [e.children indexOfObject: c];
              NSArray *btns = [TRLoader tr_allButtonsIn: [TRLoader viewWithIdentifier: @"trslot-" inView: v]];
              NSUInteger bi = 0;
              for (NSUInteger k = 0; k < idx; k++)
                if (((TRMarkupElement *)e.children[k]).attributes[@"slot"] == nil && [((TRMarkupElement *)e.children[k]).name isEqualToString: @"button"]) bi++;
              if (bi < [btns count]) bv = btns[bi];
              if (bv) [pairs addObject: @[ bv, c ]];
            }
          NSArray *order = [TRRolePack formActionsOrderForActiveTheme];
          NSUInteger (^rank)(NSString *) = ^NSUInteger (NSString *k) {
            NSUInteger r = [order indexOfObject: k ?: @"secondary"];
            return r == NSNotFound ? [order count] : r;
          };
          /* Stable insertion sort by the order's rank. */
          NSMutableArray *sorted = [NSMutableArray array];
          for (NSArray *p in pairs)
            {
              NSUInteger r = rank(((TRMarkupElement *)p[1]).attributes[@"kind"]), at = [sorted count];
              while (at > 0 && rank(((TRMarkupElement *)sorted[at - 1][1]).attributes[@"kind"]) > r) at--;
              [sorted insertObject: p atIndex: at];
            }
          TRBoxView *slotBox = (TRBoxView *)[TRLoader viewWithIdentifier: @"trslot-" inView: v];
          if ([slotBox isKindOfClass: [TRBoxView class]] && [sorted count] > 1)
            {
              /* The pack's order, by flex order (each button keeps its style). */
              NSInteger pos = 0;
              for (NSArray *p in sorted)
                if ([p[0] superview] == slotBox)
                  [slotBox setStyleDeclarations: [NSString stringWithFormat: @"order: %ld", (long)pos++] forSubview: p[0]];
            }
          BOOL cancelSet = NO;
          for (NSArray *p in sorted)
            {
              NSButton *b = p[0];
              NSString *k = ((TRMarkupElement *)p[1]).attributes[@"kind"] ?: @"secondary";
              if ([k isEqualToString: @"primary"] && [[b keyEquivalent] length] == 0) [b setKeyEquivalent: @"\r"];
              else if (!cancelSet && ([k isEqualToString: @"secondary"] || [k isEqualToString: @"close"]) && [[b keyEquivalent] length] == 0)
                { [b setKeyEquivalent: @"\e"]; cancelSet = YES; }
            }
          objc_setAssociatedObject(v, &kTRFormActionsKey, sorted, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
      if ([n isEqualToString: @"list-row"] && ([rp[@"action"] length] || [a[@"open-action"] length] || TRInSelectingList(e)) && [v isKindOfClass: [TRBoxView class]])
        {
          /* action= (since 0.13): the whole row activates (AdwActionRow),
             with the row as the sender; controls in it keep their clicks.
             open-action= (since 0.23): a double click or Return. In a list
             with selection= a click selects it, whether or not it has either. */
          NSString *act = [rp[@"action"] length] ? rp[@"action"] : nil, *open = [a[@"open-action"] length] ? a[@"open-action"] : nil;
          if (act && !TROwnerHasAction(act, @"action", e, doc, owner, error)) return nil;
          if (open && !TROwnerHasAction(open, @"open-action", e, doc, owner, error)) return nil;
          SEL rsel = act ? NSSelectorFromString(act) : NULL, osel = open ? NSSelectorFromString(open) : NULL;
          __weak id weakOwner = owner;
          __weak NSView *weakRow = v;
          TRRegisterStateKinds((TRBoxView *)v, n, doc, e);
          [(TRBoxView *)v tr_setClickTarget: nil handler: ^{
            NSView *row = weakRow;
            if (row && rsel) [NSApp sendAction: rsel to: weakOwner from: row];
          }];
          if (osel)
            [(TRBoxView *)v tr_setOpenHandler: ^{
              NSView *row = weakRow;
              if (row) [NSApp sendAction: osel to: weakOwner from: row];
            }];
        }
      if ([n isEqualToString: @"nav-item"] && [v isKindOfClass: [TRBoxView class]])
        {
          /* The whole row is the place's click target (AdwSidebar, a
             NavigationView item), not just its title's words, with the
             title button as the sender as before. The title doesn't flash
             a pressed look: a borderless button's highlight drew its text
             in the theme's selected-text colour (white). Whatever button
             the pack's template has, the first one is the title. */
          NSButton *title = nil;
          for (NSView *b in [TRLoader tr_allViewsOfClass: [NSButton class] in: v]) { title = (NSButton *)b; break; }
          if (title != nil)
            {
              [[title cell] setHighlightsBy: NSNoCellMask];
              TRRegisterStateKinds((TRBoxView *)v, n, doc, e);   /* the row shows hover and press instead */
              __weak NSButton *weakTitle = title;
              [(TRBoxView *)v tr_setClickTarget: title handler: ^{
                NSButton *b = weakTitle;
                if (b != nil && [b isEnabled] && [b action] != NULL) [NSApp sendAction: [b action] to: [b target] from: b];
              }];
              /* Every activation (click, keyboard) goes through a relay that
                 then says so: an overlaid sidebar closes once a place is
                 picked in it. The title stays the sender. */
              if ([title action] != NULL)
                {
                  TRNavRelay *relay = [TRNavRelay new];
                  relay->target = [title target];
                  relay->action = [title action];
                  objc_setAssociatedObject(title, &kTRNavRelayKey, relay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                  [title setTarget: relay];
                  [title setAction: @selector(fire:)];
                }
            }
        }
      if (([n isEqualToString: @"disclosure"] || ([n isEqualToString: @"row-list"] && TRPropYes(rp[@"foldable"])))
          && [v isKindOfClass: [TRBoxView class]])
        {
          /* Folding (since 0.13.1): <disclosure> opens and closes; a
             row-list with folded= or foldable="yes" folds its rows away
             (AdwExpanderRow, a WinUI Expander). The pack's template marks
             its toggle button id="tr-fold-toggle" (else its first button);
             what folds is the slot. The whole head is the click target. */
          BOOL disc = [n isEqualToString: @"disclosure"];
          NSString *act = rp[@"action"];
          SEL fsel = NULL;
          if ([act length])
            {
              if (!TRActionAllowed(act))
                {
                  if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                        act, TRAllowedActionList());
                  return nil;
                }
              fsel = NSSelectorFromString(act);
              if (owner != nil && ![owner respondsToSelector: fsel])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@': %@ does not implement -%@",
                                                        act, NSStringFromClass([owner class]), act);
                  return nil;
                }
            }
          NSButton *toggle = (NSButton *)[TRLoader viewWithIdentifier: @"tr-fold-toggle" inView: v];
          if (![toggle isKindOfClass: [NSButton class]])
            {
              toggle = nil;
              for (NSView *b in [TRLoader tr_allViewsOfClass: [NSButton class] in: v]) { toggle = (NSButton *)b; break; }
            }
          NSView *body = [TRLoader viewWithIdentifier: @"trslot-" inView: v];   /* the default slot */
          TRInstallFold((TRBoxView *)v, toggle, body, disc ? @"expanded" : @"folded", disc,
                        rp[@"autosave"], disc ? rp[@"title"] : rp[@"heading"], fsel, owner);
        }
      if ([n isEqualToString: @"code-block"] && [v isKindOfClass: [TRBoxView class]])
        {
          /* Copy (the pack marks it id="tr-code-copy") puts the code on the
             general pasteboard; an app with its own copy sets the
             button's target and action. wrap="yes": long lines wrap, so
             the scroll doesn't scroll sideways. */
          NSButton *copy = (NSButton *)[TRLoader viewWithIdentifier: @"tr-code-copy" inView: v];
          if ([copy isKindOfClass: [NSButton class]])
            {
              [copy setTarget: v];
              [copy setAction: @selector(tr_copyCodeBlock:)];
            }
          TRScrollBox *scroll = (TRScrollBox *)[TRLoader viewWithIdentifier: @"tr-code-scroll" inView: v];
          if ([scroll isKindOfClass: [TRScrollBox class]] && TRPropYes(rp[@"wrap"])) scroll.scrollsHorizontally = NO;
        }
      if ([n isEqualToString: @"switch-row"])
        {
          /* The whole row is the switch's click target; its title names it. */
          TRSwitch *sw = nil;
          for (NSView *s in [TRLoader tr_allViewsOfClass: [TRSwitch class] in: v]) { sw = (TRSwitch *)s; break; }
          if (sw != nil && [v isKindOfClass: [TRBoxView class]])
            {
              __weak TRSwitch *weakSwitch = sw;
              [(TRBoxView *)v tr_setClickTarget: sw handler: ^{ [weakSwitch toggle]; }];
              /* The pack's On/Off text (WinUI's ToggleSwitch), kept in step:
                 <kind element="switch-row" name="default">-tr-on-text: On;
                 -tr-off-text: Off</kind>, shown in the label tr-switch-row-state. */
              NSTextField *stateLabel = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-switch-row-state" inView: v];
              NSString *onText = TRKindDirective(@"switch-row", @"default", @"on-text");
              NSString *offText = TRKindDirective(@"switch-row", @"default", @"off-text");
              if ([stateLabel isKindOfClass: [NSTextField class]])
                {
                  __weak NSTextField *weakLabel = stateLabel;
                  void (^update)(TRSwitch *) = ^(TRSwitch *s) {
                    NSTextField *l = weakLabel;
                    if (l == nil) return;
                    NSString *t = s.on ? onText : offText;
                    [l setStringValue: t ?: @""];
                    if ([[l superview] isKindOfClass: [TRBoxView class]])
                      {
                        TRBoxView *sup = (TRBoxView *)[l superview];
                        if ([sup isSubviewHidden: l] == ([t length] > 0)) [sup setHidden: [t length] == 0 forSubview: l];
                        [sup invalidateSubview: l];
                      }
                  };
                  sw.tr_stateDidChange = update;
                  update(sw);
                }
              if ([rp[@"title"] length] && ([sw tr_accessibilityLabel] == nil || [[sw tr_accessibilityLabel] length] == 0))
                [sw tr_setAccessibilityLabel: rp[@"title"]];
            }
        }
      if ([n isEqualToString: @"banner"])
        {
          /* No title: no title label (or its gap). */
          NSView *bt = [TRLoader viewWithIdentifier: @"tr-banner-title" inView: v];
          if (bt != nil && [rp[@"title"] length] == 0 && [[bt superview] isKindOfClass: [TRBoxView class]])
            [(TRBoxView *)[bt superview] setHidden: YES forSubview: bt];
        }
      if ([n isEqualToString: @"list-row"])
        {
          /* Its title, subtitle and meta end in "…" when the row is narrow, as
             libadwaita's rows do: meant, so the lint doesn't call it
             clipped. Found by text, so any pack's template works. */
          extern void TRMarkEllipsizes(NSView *v);
          for (NSView *t in [TRLoader tr_allViewsOfClass: [NSTextField class] in: v])
            {
              NSString *sv = [(NSTextField *)t stringValue];
              if ([sv length] && ([sv isEqualToString: rp[@"title"] ?: @""] || [sv isEqualToString: rp[@"subtitle"] ?: @""]
                                  || [sv isEqualToString: rp[@"meta"] ?: @""]))
                TRMarkEllipsizes(t);
            }
        }
      if ([n isEqualToString: @"list-row"])
        for (TRMarkupElement *c in e.children)
          if ([c.attributes[@"slot"] isEqualToString: @"end"] && [c identifier])
            {
              NSView *cv = [TRLoader viewWithIdentifier: [c identifier] inView: v];
              /* The row's title names an end control that has no name of its own. */
              if (cv != nil && [rp[@"title"] length] && c.attributes[@"a11y-label"] == nil
                  && ([cv tr_accessibilityLabel] == nil || [[cv tr_accessibilityLabel] length] == 0)
                  && !([cv isKindOfClass: [NSButton class]] && [[(NSButton *)cv title] length]))
                [cv tr_setAccessibilityLabel: rp[@"title"]];
              /* An end field has no useful intrinsic width: give it one. */
              if ([cv isKindOfClass: [NSTextField class]] && [(NSTextField *)cv isEditable]
                  && c.attributes[@"style"] == nil && [[cv superview] isKindOfClass: [TRBoxView class]])
                [(TRBoxView *)[cv superview] setStyleDeclarations: @"width: 180px; flex-shrink: 1; min-width: 80px" forSubview: cv];
            }
      if ([n isEqualToString: @"entry-row"])
        {
          TRMarkEntryRowRoot(v);
          [v tr_setEntryRowHelp: rp[@"help"]];          /* hides an empty help line */
          [v tr_setEntryRowInvalid: rp[@"invalid"]];
        }
      if ([n isEqualToString: @"entry-row"] && [rp[@"label"] length])
        {
          /* The row's label names its control (assistive tech, lint). */
          for (TRMarkupElement *c in e.children)
            if (c.attributes[@"slot"] == nil && c.attributes[@"a11y-label"] == nil && [c identifier])
              {
                NSView *cv = [TRLoader viewWithIdentifier: [c identifier] inView: v];
                if (cv != nil && [[cv tr_accessibilityLabel] length] == 0) [cv tr_setAccessibilityLabel: rp[@"label"]];
              }
        }
      if ([n isEqualToString: @"dialog"])
        {
          v = [self dialogFromContent: (TRBoxView *)v element: e document: doc error: error];
          if (v == nil) return nil;
        }
      if ([n isEqualToString: @"page"] && [v isKindOfClass: [TRBoxView class]])
        {
          /* A page scrolls when it's taller than its window (AdwPreferences-
             Page, a WinUI settings page), its form's actions staying in view
             below it (unless the pack puts them in the header). The scroll
             reports its content's height, so a window sized to fit the page
             still fits it all; it shrinks and scrolls only when it must. */
          TRBoxView *frame = [TRBoxView boxWithStyle: @"flex-direction: column; flex-grow: 1; min-height: 0"];
          TRScrollBox *sc = [[TRScrollBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
          [sc setIdentifier: @"tr-page-scroll"];
          [sc setAutohidesScrollers: YES];   /* a page that fits shows no scroller */
          [frame addSubview: sc style: @"flex: 1 1 auto; min-height: 0"];
          TRBoxView *content = [sc contentBox];
          __weak TRBoxView *weakContent = content;
          TRNode *scNode = [frame nodeForSubview: sc];
          scNode.measureBlock = ^TRSize(TRSize avail, TRMeasureMode wm, TRMeasureMode hm) {
            (void)wm; (void)hm;
            TRBoxView *cb = weakContent;
            if (cb == nil) return TRSizeMake(0, 0);
            /* As the content will lay out at that width (its fitting size,
               which restores its layout). */
            NSSize f = [cb fittingSizeForWidth: isnan(avail.width) ? 0 : avail.width];
            return TRSizeMake(isnan(avail.width) ? f.width : avail.width, ceil(f.height));
          };
          [content addSubview: v];
          if (![[TRRolePack formActionsPlacementForActiveTheme] isEqualToString: @"header"])
            {
              /* The pinned actions line up with the page: its side and
                 bottom padding and its body's width, as the pack set them
                 (WinUI: 40px sides, a 560px body). */
              TRStyle *ps = ((TRBoxView *)v).node.style;
              TRBoxView *body = nil;
              for (NSView *sv in [v subviews]) if ([sv isKindOfClass: [TRBoxView class]]) { body = (TRBoxView *)sv; break; }
              CGFloat (^pt)(TRValue) = ^CGFloat(TRValue x) { return x.unit == TRUnitPoint ? x.value : 0; };
              CGFloat padL = pt([ps paddingForEdge: TREdgeLeft]), padR = pt([ps paddingForEdge: TREdgeRight]);
              CGFloat padB = pt([ps paddingForEdge: TREdgeBottom]);
              TRValue bodyMax = body ? body.node.style.maxWidth : (TRValue){ 0, TRUnitUndefined, 0 };
              NSString *maxCSS = bodyMax.unit == TRUnitPoint ? [NSString stringWithFormat: @"max-width: %gpx; ", bodyMax.value] : @"";
              for (TRBoxView *fa in [TRLoader tr_allViewsOfClass: [TRBoxView class] in: v])
                {
                  if ([objc_getAssociatedObject(fa, &kTRFormActionsKey) count] == 0) continue;
                  [fa removeFromSuperview];
                  TRBoxView *band = [TRBoxView boxWithStyle: [NSString stringWithFormat:
                    @"flex-direction: column; align-items: center; flex-shrink: 0; padding: 0 %gpx %gpx %gpx", padR, padB, padL]];
                  [band setIdentifier: @"tr-page-actions"];
                  [band addSubview: fa style: [maxCSS length] ? [NSString stringWithFormat: @"align-self: center; width: 100%%; %@", maxCSS]
                                                              : @"align-self: stretch"];
                  [frame addSubview: band style: @"flex-shrink: 0"];
                }
            }
          v = frame;
        }
      if ([n isEqualToString: @"toast"])
        {
          /* Its content shows over the window, in a child window. */
          for (TRMarkupElement *c in e.children)
            if (![c.name isEqualToString: @"button"])
              {
                if (error) *error = TRLoadErrorOfKind(doc, c, @"element", @"<toast> holds <button>s (an undo), not <%@>", c.name);
                return nil;
              }
          /* The pack's toast-button kind styles the toast's buttons (the
             undo in the toast's own foreground colour). */
          for (TRMarkupElement *c in e.children)
            {
              NSView *bv = [c identifier] ? [TRLoader viewWithIdentifier: [c identifier] inView: v] : nil;
              if (bv == nil)
                for (NSView *s in [TRLoader tr_allButtonsIn: v]) if ([[(NSButton *)s title] isEqualToString: c.text ?: @""]) bv = s;
              NSString *tk = c.attributes[@"kind"] ?: @"secondary";
              NSString *tcss = TRKindCSS(@"toast-button", tk);
              NSString *tb = TRKindDirective(@"toast-button", tk, @"bordered");
              if ([bv isKindOfClass: [NSButton class]] && tb && !TRYes(tb)) [(NSButton *)bv setBordered: NO];
              if ([bv isKindOfClass: [NSButton class]] && [tcss length] && [[bv superview] isKindOfClass: [TRBoxView class]])
                [(TRBoxView *)[bv superview] setStyleDeclarations: TRResolveVars(tcss, doc, c) forSubview: bv];
            }
          TRToast *t = [[TRToast alloc] initWithContent: (TRBoxView *)v];
          t.timeout = [rp[@"timeout"] doubleValue];
          if (rp[@"text"]) t.text = rp[@"text"];
          v = t;
        }
    }
  else if (component)
    {
      v = [self viewForComponentElement: e props: props ?: @{} registry: gTRLoadOptions.registry
                               document: doc owner: owner error: error];
      if (v == nil) return nil;
    }
  else if (factory)
    {
      TRElementContext *ctx = [[TRElementContext alloc] initWithProps: props ?: @{} name: n
                                                           identifier: [e identifier]
                                                                owner: gTRLoadInspecting ? nil : owner
                                                           inspecting: gTRLoadInspecting line: e.line];
      NSError *ferr = nil;
      v = factory(ctx, &ferr);
      if (v == nil)
        {
          if (error)
            *error = ferr ? TRLoadError(doc, e, @"<%@>: %@", n, [ferr localizedDescription])
                          : TRLoadError(doc, e, @"<%@>: the factory returned no view", n);
          return nil;
        }
      if ([gTRLoadSchema.elementsAcceptingChildren containsObject: n])
        {
          if (![v isKindOfClass: [TRBoxView class]])
            {
              if (error) *error = TRLoadError(doc, e, @"<%@> accepts children, so its factory must return a TRBoxView", n);
              return nil;
            }
          container = YES;
        }
    }
  else if ([n isEqualToString: @"nav-stack"] || [n isEqualToString: @"nav-page"])
    {
      NSString *why = TRNavProblem(e);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      container = [n isEqualToString: @"nav-page"];
      if (container) v = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
      else v = [TRNavStack tr_stackFor: e document: doc owner: owner error: error];
      if (v == nil) return nil;
    }
  else if ([n isEqualToString: @"column"] || [n isEqualToString: @"row"] || [n isEqualToString: @"box"] || [n isEqualToString: @"swipe-actions"])
    {
      v = [[(TRPresses(e) ? [TRActionBox class] : [TRBoxView class]) alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
      container = YES;
    }
  else if ([n isEqualToString: @"scroll"])
    {
      NSString *hz = a[@"horizontal"];
      if (hz && ![hz isEqualToString: @"auto"] && ![hz isEqualToString: @"no"])
        {
          if (error) *error = TRLoadError(doc, e, @"<scroll horizontal=\"%@\">: use auto or no", hz);
          return nil;
        }
      NSString *bar = a[@"scrollbar"];
      if (bar && ![bar isEqualToString: @"auto"] && ![bar isEqualToString: @"always"])
        {
          if (error) *error = TRLoadError(doc, e, @"<scroll scrollbar=\"%@\">: use auto or always", bar);
          return nil;
        }
      v = [[TRScrollBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
      if ([hz isEqualToString: @"auto"]) [(TRScrollBox *)v setScrollsHorizontally: YES];
      /* scrollbar="auto": a legacy (always-shown) scroller, and its track,
         only while the content doesn't fit, as a <page> has. Overlay
         scrollers come and go anyway. */
      if ([bar isEqualToString: @"auto"]) [(TRScrollBox *)v setAutohidesScrollers: YES];
      NSString *follow = a[@"follow"];
      if (follow && ![follow isEqualToString: @"end"] && ![follow isEqualToString: @"none"])
        {
          if (error) *error = TRLoadError(doc, e, @"<scroll follow=\"%@\">: use end or none", follow);
          return nil;
        }
      if ([follow isEqualToString: @"end"]) [(TRScrollBox *)v setFollowsEnd: YES];
    }
  else if ([n isEqualToString: @"virtual"])
    {
      NSString *layout = a[@"layout"] ?: @"list";
      NSString *why = TRVirtualProblem(e);
      if (why)
        {
          if (error) *error = TRLoadError(doc, e, @"%@", why);
          return nil;
        }
      TRVirtualBox *vb = [[TRVirtualBox alloc] initWithMode: [layout isEqualToString: @"grid"]
                                                          ? TRVirtualModeGrid : TRVirtualModeList];
      vb.scrollsHorizontally = [a[@"axis"] isEqualToString: @"horizontal"];
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"template"] || c.attributes[@"id"] == nil || [c.children count] != 1)
            {
              if (error) *error = TRLoadError(doc, c, @"<virtual> may only contain <template id=\"...\"> elements with one child each");
              return nil;
            }
          [vb registerTemplateElement: c ofDocument: doc];
        }
      if (a[@"template"]) vb.defaultTemplate = a[@"template"];
      else if ([e.children count]) vb.defaultTemplate = ((TRMarkupElement *)e.children[0]).attributes[@"id"];
      if (a[@"estimated-size"]) vb.estimatedSize = [a[@"estimated-size"] doubleValue];
      if (a[@"overscan"]) vb.overscan = [a[@"overscan"] doubleValue];
      if (TRYes(a[@"wait-for-window"])) vb.waitsForWindow = YES;
      NSString *follow = a[@"follow"], *place = a[@"keep-place"];
      if (follow && ![follow isEqualToString: @"end"] && ![follow isEqualToString: @"none"])
        {
          if (error) *error = TRLoadError(doc, e, @"<virtual follow=\"%@\">: use end or none", follow);
          return nil;
        }
      if (place && ![place isEqualToString: @"always"] && ![place isEqualToString: @"scrolled"])
        {
          if (error) *error = TRLoadError(doc, e, @"<virtual keep-place=\"%@\">: use always or scrolled", place);
          return nil;
        }
      vb.keepsPlaceAtTop = [place isEqualToString: @"always"];
      vb.followsEnd = [follow isEqualToString: @"end"];
      NSMutableArray *base = [NSMutableArray array];
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        if (m.condition == nil) [base addObject: m.declarations];
      NSError *err = nil;
      if (![vb setContainerDeclarations: [base componentsJoinedByString: @"; "] error: &err])
        {
          if (error) *error = TRLoadError(doc, e, @"%@", [err localizedDescription]);
          return nil;
        }
      if ((why = TRVirtualGridProblem(e, doc)) != nil)
        {
          if (error) *error = TRLoadError(doc, e, @"%@", why);
          return nil;
        }
      v = vb;
    }
  else if ([n isEqualToString: @"table"])
    {
      /* <table> (TRTableView.h): <table-column>s, one row per item. */
      NSArray<TRTableColumn *> *cols = [self tr_columnsOf: e owner: owner document: doc error: error];
      if (cols == nil) return nil;
      TRTableView *tv = [TRTableView tableWithColumns: cols];
      tv.registry = gTRLoadOptions.registry;
      tv.keyPath = a[@"key"];
      if (![self tr_setUpSortOf: tv from: e columns: cols document: doc error: error]) return nil;
      if (![self tr_setUpRowsOf: tv from: e owner: owner document: doc error: error]) return nil;
      v = tv;
    }
  else if ([n isEqualToString: @"outline"])
    {
      /* <outline> (TROutlineView.h): one <template>, or <table-column>s; one
         row per open item. */
      NSString *why = TROutlineProblem(e);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      TROutlineView *ov;
      if ([[e.children[0] name] isEqualToString: @"table-column"])
        {
          NSArray<TRTableColumn *> *cols = [self tr_columnsOf: e owner: owner document: doc error: error];
          if (cols == nil) return nil;
          ov = [TROutlineView tableWithColumns: cols];
          if (![self tr_setUpSortOf: ov from: e columns: cols document: doc error: error]) return nil;
        }
      else ov = [TROutlineView outlineWithTemplate: e.children[0] ofDocument: doc];
      ov.registry = gTRLoadOptions.registry;
      ov.keyPath = a[@"key"];
      if (a[@"children"]) ov.childrenKeyPath = a[@"children"];
      ov.expandableKeyPath = a[@"expandable"];
      ov.selectsParentOfRemoved = [a[@"selection-fallback"] isEqualToString: @"parent"];
      if (![self tr_setUpRowsOf: ov from: e owner: owner document: doc error: error]) return nil;
      v = ov;
    }
  else if ([n isEqualToString: @"canvas"])
    {
      /* <canvas> (TRCanvasView.h): its children are placed by hand. */
      TRCanvasView *cv = [[TRCanvasView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
      for (NSString *k in @[ @"min-zoom", @"max-zoom" ])
        if (a[k])
          {
            double z = [a[k] doubleValue];
            if (!(z > 0))
              {
                if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas %@=\"%@\">: a scale above 0 (1 is actual size)", k, a[k]);
                return nil;
              }
            if ([k isEqualToString: @"min-zoom"]) cv.minZoom = z; else cv.maxZoom = z;
          }
      /* zoom="1.6": the camera's starting scale (a mockup or a render at
         a zoom level), within min-zoom and max-zoom. */
      if (a[@"zoom"])
        {
          double z = [a[@"zoom"] doubleValue];
          if (!(z > 0))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas zoom=\"%@\">: a scale above 0 (1 is actual size)", a[@"zoom"]);
              return nil;
            }
          cv.camera = TRMakeCanvasCamera(0, 0, MAX(cv.minZoom, MIN(cv.maxZoom, z)));
        }
      NSString *snap = a[@"camera-snapshot"];
      if (snap && ![snap isEqualToString: @"moving"] && ![snap isEqualToString: @"never"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas camera-snapshot=\"%@\">: use moving or never", snap);
          return nil;
        }
      cv.snapshotsWhileMoving = [snap isEqualToString: @"moving"];
      if (a[@"snap-grid"])
        {
          double g = [a[@"snap-grid"] doubleValue];
          if (!(g >= 0))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas snap-grid=\"%@\">: a length in world units (20px), or 0", a[@"snap-grid"]);
              return nil;
            }
          cv.snapGrid = g;
        }
      for (NSString *k in @[ @"snap-guides" ])
        if (a[k])
          {
            BOOL on = YES;
            if (!TRFlag(a[k], k, &on))
              {
                if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas %@=\"%@\">: use yes or no", k, a[k]);
                return nil;
              }
            cv.snapsToGuides = on;
          }
      NSString *bd = a[@"background-drag"];
      if (bd && ![bd isEqualToString: @"pan"] && ![bd isEqualToString: @"select"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas background-drag=\"%@\">: use pan or select", bd);
          return nil;
        }
      cv.backgroundDragSelects = [bd isEqualToString: @"select"];
      if ([owner conformsToProtocol: @protocol(TRCanvasDelegate)]) cv.delegate = owner;
      if (a[@"overscan"]) cv.overscan = [a[@"overscan"] doubleValue];
      if (a[@"template"]) cv.defaultTemplate = a[@"template"];
      if (a[@"zoom-thresholds"])
        {
          NSMutableArray *ts = [NSMutableArray array];
          for (NSString *w in [a[@"zoom-thresholds"] componentsSeparatedByString: @","])
            {
              NSString *t = [w stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
              if ([t length] == 0) continue;
              NSScanner *sc = [NSScanner scannerWithString: t];
              double d;
              if (![sc scanDouble: &d] || ![sc isAtEnd] || !(d > 0))
                {
                  if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<canvas zoom-thresholds=\"%@\">: scales above 0, comma-separated (\"0.4, 1.6\")", a[@"zoom-thresholds"]);
                  return nil;
                }
              [ts addObject: @(d)];
            }
          cv.extraZoomThresholds = ts;
        }
      /* Its own background-color (it isn't a box, so nothing else paints it). */
      {
        NSString *bg = nil;
        for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
          {
            if (m.condition != nil) continue;
            for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
              {
                NSRange colon = [decl rangeOfString: @":"];
                if (colon.location == NSNotFound) continue;
                NSString *k = [[decl substringToIndex: colon.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                if ([k isEqualToString: @"background-color"] || [k isEqualToString: @"background"])
                  bg = [[decl substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
              }
          }
        /* var(--x): the token's value where the canvas is. */
        NSDictionary *vars = [doc customPropertiesForElement: e];
        for (int depth = 0; depth < 4 && [bg hasPrefix: @"var("] && [bg hasSuffix: @")"]; depth++)
          {
            NSString *inner = [bg substringWithRange: NSMakeRange(4, [bg length] - 5)];
            NSRange comma = [inner rangeOfString: @","];
            NSString *name = [(comma.location == NSNotFound ? inner : [inner substringToIndex: comma.location])
                               stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
            bg = vars[name] ?: (comma.location == NSNotFound ? nil
                                : [[inner substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]);
          }
        if (bg) cv.backgroundColor = TRColorFromCSS(bg);
      }
      NSUInteger anon = 0;
      NSMutableArray *anchored = [NSMutableArray array];   /* @[element, anchor key] */
      for (TRMarkupElement *c in e.children)
        {
          if ([c.name isEqualToString: @"connector"])
            {
              /* An arrow between two children (TRCanvasView.h). */
              NSDictionary *ca = c.attributes;
              if ([ca[@"from"] length] == 0 || [ca[@"to"] length] == 0)
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<connector> needs from= and to= (the children's keys)");
                  return nil;
                }
              SEL csel = NULL;
              if (ca[@"action"])
                {
                  if (!TRActionAllowed(ca[@"action"]))
                    {
                      if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                            ca[@"action"], TRAllowedActionList());
                      return nil;
                    }
                  csel = NSSelectorFromString(ca[@"action"]);
                  if (owner != nil && ![owner respondsToSelector: csel])
                    {
                      if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@': %@ does not implement -%@",
                                                            ca[@"action"], NSStringFromClass([owner class]), ca[@"action"]);
                      return nil;
                    }
                }
              NSMutableDictionary *cd = [NSMutableDictionary dictionary];
              for (TRMatchedDeclarations *m in [doc declarationsForElement: c])
                {
                  if (m.condition != nil) continue;
                  for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
                    {
                      NSRange colon = [decl rangeOfString: @":"];
                      if (colon.location == NSNotFound) continue;
                      cd[[[decl substringToIndex: colon.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]] =
                        [[decl substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                    }
                }
              NSString *bstyle = cd[@"border-style"];
              NSColor *bcol = cd[@"border-color"] ? TRColorFromCSS(cd[@"border-color"]) : (cd[@"color"] ? TRColorFromCSS(cd[@"color"]) : nil);
              CGFloat bw = cd[@"border-width"] ? [cd[@"border-width"] doubleValue] : 1.5;
              NSString *ckey = ca[@"data-key"] ?: ca[@"id"] ?: [NSString stringWithFormat: @"tr-connector-%@-%@", ca[@"from"], ca[@"to"]];
              [cv addConnectorFrom: ca[@"from"] to: ca[@"to"] forKey: ckey
                            dashed: [bstyle isEqualToString: @"dashed"] || [bstyle isEqualToString: @"dotted"]
                            colour: bcol width: bw action: csel];
              continue;
            }
          if ([c.name isEqualToString: @"template"])
            {
              /* For virtual items (TRCanvasDataSource): not drawn itself. */
              if (c.attributes[@"id"] == nil || [c.children count] != 1)
                {
                  if (error) *error = TRLoadError(doc, c, @"<template> in a <canvas> needs an id and exactly one child");
                  return nil;
                }
              [cv registerTemplateElement: c ofDocument: doc];
              continue;
            }
          NSView *child = [self viewForElement: c document: doc owner: owner error: error];
          if (child == nil) return nil;
          NSView *placed = child;
          TRStyle *st = nil;
          if ([child isKindOfClass: [TRBoxView class]])
            {
              if (![self applyStylesOf: c toView: child inBox: nil document: doc error: error]) return nil;
              st = ((TRBoxView *)child).style;
            }
          else
            {
              /* A label, an image, a control: in a box of its own, which
                 sizes to it. */
              TRBoxView *wrap = [TRBoxView boxWithStyle: @"flex-direction: column; align-items: flex-start"];
              [wrap addSubview: child];
              if (![self applyStylesOf: c toView: child inBox: wrap document: doc error: error]) return nil;
              st = [wrap nodeForSubview: child].style;
              placed = wrap;
            }
          TRValue l = [st insetForEdge: TREdgeLeft], t = [st insetForEdge: TREdgeTop];
          NSPoint at = NSMakePoint(l.unit == TRUnitPoint ? l.value : 0, t.unit == TRUnitPoint ? t.value : 0);
          NSString *key = c.attributes[@"data-key"] ?: c.attributes[@"id"] ?: [NSString stringWithFormat: @"tr-canvas-%lu", (unsigned long)anon++];
          if ([cv childViewForKey: key])
            {
              if (error) *error = TRLoadError(doc, c, @"<canvas>: two children with the key \"%@\" (data-key, else id)", key);
              return nil;
            }
          NSDictionary *ca = c.attributes;
          if (ca[@"anchor"])
            {
              NSArray *spots = @[ @"top-left", @"top", @"top-right", @"left", @"center", @"right", @"bottom-left", @"bottom", @"bottom-right" ];
              NSString *spot = ca[@"anchor-at"] ?: @"center";
              NSUInteger si = [spots indexOfObject: spot];
              if (si == NSNotFound)
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"anchor-at=\"%@\": use %@", spot, [spots componentsJoinedByString: @", "]);
                  return nil;
                }
              NSPoint off = NSZeroPoint;
              if (ca[@"anchor-offset"])
                {
                  NSMutableArray *nums = [NSMutableArray array];
                  for (NSString *tok in [ca[@"anchor-offset"] componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
                    {
                      if ([tok length] == 0) continue;
                      NSString *num = [tok hasSuffix: @"px"] ? [tok substringToIndex: [tok length] - 2] : tok;
                      NSScanner *sc = [NSScanner scannerWithString: num];
                      double d;
                      if (![sc scanDouble: &d] || ![sc isAtEnd] || [nums count] == 2) { nums = nil; break; }
                      [nums addObject: @(d)];
                    }
                  if ([nums count] == 0)
                    {
                      if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"anchor-offset=\"%@\": one or two lengths (\"-6px 6px\": x then y)", ca[@"anchor-offset"]);
                      return nil;
                    }
                  off = NSMakePoint([nums[0] doubleValue], [[nums lastObject] doubleValue]);
                }
              NSString *sc = ca[@"anchor-scale"];
              if (sc && ![sc isEqualToString: @"none"] && ![sc isEqualToString: @"canvas"])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"anchor-scale=\"%@\": use none (keeps its size on screen) or canvas", sc);
                  return nil;
                }
              [cv addOverlayView: placed forKey: key anchorKey: ca[@"anchor"] at: (TRCanvasAnchor)si offset: off
                scalesWithCanvas: ![sc isEqualToString: @"none"]];
              [anchored addObject: @[ c, ca[@"anchor"] ]];
            }
          else
            [cv addChildView: placed forKey: key position: at];
          NSString *z = st.otherDeclarations[@"z-index"];
          if (z && ![z isEqualToString: @"auto"]) [cv setZIndex: [z integerValue] forKey: key];
        }
      if ([owner conformsToProtocol: @protocol(TRCanvasDataSource)]) cv.dataSource = owner;
      if (cv.target == nil && [cv.connectorKeys count]) cv.target = owner;
      for (NSArray *pair in anchored)
        if ([cv childViewForKey: pair[1]] == nil && NSIsEmptyRect([cv frameForKey: pair[1]]))
          {
            if (error) *error = TRLoadErrorOfKind(doc, pair[0], @"prop", @"anchor=\"%@\": no child of this <canvas> has that key", pair[1]);
            return nil;
          }
      v = cv;
    }
  else if ([n isEqualToString: @"split"])
    {
      /* kind="bottom-panel" (since 0.13.1) stacks: the panel is the last
         pane, under the content (a terminal, a log). */
      BOOL bottomPanel = [a[@"kind"] isEqualToString: @"bottom-panel"];
      if (bottomPanel && a[@"direction"] && ![a[@"direction"] isEqualToString: @"column"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<split kind=\"bottom-panel\"> stacks its panes: leave out direction= or use column");
          return nil;
        }
      NSString *dir = a[@"direction"] ?: (bottomPanel ? @"column" : @"row");
      if (![dir isEqualToString: @"row"] && ![dir isEqualToString: @"column"])
        {
          if (error) *error = TRLoadError(doc, e, @"<split direction=\"%@\">: use row or column", dir);
          return nil;
        }
      if ([e.children count] == 0)
        {
          if (error) *error = TRLoadError(doc, e, @"<split> has no panes");
          return nil;
        }
      TRSplitView *sv = [[TRSplitView alloc] initWithDirection: [dir isEqualToString: @"column"]
                                                                ? TRSplitDirectionColumn : TRSplitDirectionRow];
      sv.unhidingShowsFoldedPane = [a[@"collapsed"] isEqualToString: @"overlay"];
      /* kind="sidebar|inspector" (roles): the side pane (first or last)
         gets the theme's look; collapse-below= hides it when narrow. */
      NSString *splitKind = a[@"kind"];
      if (splitKind && ![TRSplitKinds() containsObject: splitKind])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<split kind=\"%@\">: use sidebar, inspector or bottom-panel", splitKind);
          return nil;
        }
      if (a[@"collapsed"] && ![a[@"collapsed"] isEqualToString: @"overlay"] && ![a[@"collapsed"] isEqualToString: @"hide"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<split collapsed=\"%@\">: use overlay or hide", a[@"collapsed"]);
          return nil;
        }
      if (a[@"collapse-below"] && !splitKind)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<split collapse-below=> needs kind=\"sidebar\", \"inspector\" or \"bottom-panel\"");
          return nil;
        }
      NSUInteger paneIndex = 0, paneCount = [e.children count];
      NSString *divider = a[@"divider"];
      if (divider)
        {
          if ([divider isEqualToString: @"thin"]) [sv setDividerStyle: NSSplitViewDividerStyleThin];
          else if ([divider isEqualToString: @"thick"]) [sv setDividerStyle: NSSplitViewDividerStyleThick];
          else if ([divider isEqualToString: @"pane"]) [sv setDividerStyle: NSSplitViewDividerStylePaneSplitter];
          else
            {
              if (error) *error = TRLoadError(doc, e, @"<split divider=\"%@\">: use thin, thick or pane", divider);
              return nil;
            }
        }
      for (TRMarkupElement *c in e.children)
        {
          NSView *pv = [self viewForElement: c document: doc owner: owner error: error];
          if (pv == nil) return nil;
          /* The content beside a sidebar (since 0.14; winuitheme): a pack's
             <kind element="split-pane" name="content"> styles the other
             panes of a <split kind="sidebar"> (Windows 11 sets content on
             a lighter layer with a rounded top-start corner beside the
             navigation pane). No fallback, so other packs are unchanged,
             and the app's own declarations on the pane still win. A pane
             that isn't a box (a nested inspector split) is wrapped in one
             to carry the paint, only when the pack styles it. */
          NSString *contentCSS = nil;
          if ([splitKind isEqualToString: @"sidebar"] && paneIndex > 0)
            {
              contentCSS = TRKindCSS(@"split-pane", @"content");
              if ([contentCSS length] && ![pv isKindOfClass: [TRBoxView class]])
                {
                  TRBoxView *layer = [TRBoxView boxWithStyle: @"flex-direction: column"];
                  [layer addSubview: pv style: @"flex-grow: 1; align-self: stretch; min-height: 0; min-width: 0"];
                  pv = layer;
                }
            }
          [sv addPane: pv];
          NSString *h = c.attributes[@"hidden"];
          BOOL hidePane = NO;
          if (h && !TRFlag(h, @"hidden", &hidePane))
            {
              if (error) *error = TRLoadError(doc, c, @"hidden=\"%@\": use yes or no", h);
              return nil;
            }
          /* The pane's sizing declarations go to the split; the rest style
             the pane itself, which the split sizes. */
          NSMutableArray *base = [NSMutableArray array];
          BOOL side = splitKind != nil && (([splitKind isEqualToString: @"sidebar"] && paneIndex == 0)
                                           || (([splitKind isEqualToString: @"inspector"] || [splitKind isEqualToString: @"bottom-panel"])
                                               && paneIndex == paneCount - 1));
          paneIndex++;
          if (side)
            {
              NSString *kc = TRKindCSS(@"split-pane", splitKind);
              /* A pack's split-pane kind that only colours the pane (no
                 width) keeps the fallback's sizing: without it the pane
                 started at half the split, and a folding pane's threshold
                 moved with its own size (adwaita, fun-themes). */
              if ([kc rangeOfString: @"width"].location == NSNotFound)
                {
                  NSMutableArray *sizing = [NSMutableArray array];
                  for (NSString *piece in [[[TRRolePack fallbackPack] declarationsForElement: @"split-pane" kind: splitKind] ?: @""
                                            componentsSeparatedByString: @";"])
                    if ([piece rangeOfString: @"width"].location != NSNotFound) [sizing addObject: piece];
                  if ([sizing count]) [base addObject: [sizing componentsJoinedByString: @";"]];
                }
              if ([kc length]) [base addObject: TRResolveVars(kc, doc, c)];
            }
          else if ([contentCSS length])
            [base addObject: TRResolveVars(contentCSS, doc, c)];
          NSArray *matched = [doc declarationsForElement: c];
          for (TRMatchedDeclarations *m in matched)
            if (m.condition == nil) [base addObject: m.declarations];
          NSString *joined = [base componentsJoinedByString: @"; "];
          TRStyle *st = [TRStyle new];
          NSError *err = nil;
          if (![st applyDeclarations: joined error: &err])
            {
              if (error) *error = TRLoadError(doc, c, @"%@", [err localizedDescription]);
              return nil;
            }
          [sv setSizingFromStyle: st forPane: pv];
          if ([pv isKindOfClass: [TRBoxView class]])
            {
              TRBoxView *pb = (TRBoxView *)pv;
              @try { [pb setStyleDeclarations: joined]; }
              @catch (NSException *x)
                {
                  if (error) *error = TRLoadError(doc, c, @"%@", [x reason]);
                  return nil;
                }
              /* The box keeps its sizing declarations: as a split pane it
                 fills its frame (TRNodeSetFillsAvailable), and the split
                 reads them, container queries included, to size it. */
              for (TRMatchedDeclarations *m in matched)
                if (m.condition != nil) [pb addConditionalStyle: m.declarations when: m.condition];
              if (side && a[@"collapse-below"])
                {
                  /* Judged on the split's own width, not a container's. */
                  NSString *cb = a[@"collapse-below"];
                  if ([cb isEqualToString: @"auto"])
                    [sv setCollapsesWhenNarrowForPane: pv];
                  else if (![cb hasSuffix: @"px"] || [cb doubleValue] <= 0)
                    {
                      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<split collapse-below=\"%@\">: a length in px, or auto", cb);
                      return nil;
                    }
                  else
                    [sv setCollapseBelow: [cb doubleValue] forPane: pv];
                }
            }
          else
            [pv tr_applyLeafStyle: joined];
          if (hidePane) [sv setHidden: YES forPane: pv];
        }
      if (a[@"autosave"]) sv.paneSizesAutosaveName = a[@"autosave"];
      v = sv;
    }
  else if ([n isEqualToString: @"label"] && [a[@"icon"] length])
    {
      /* A decorative icon: an image view 1em square. */
      if ([[a[@"text"] ?: text ?: @"" stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length])
        {
          if (error) *error = TRLoadError(doc, e, @"<label icon=\"%@\"> must be empty: put the text in a sibling <label>", a[@"icon"]);
          return nil;
        }
      CGFloat em = [[NSFont systemFontOfSize: 0] pointSize];
      NSImage *img = TRIconImage(a[@"icon"], em, TRIconRightToLeft(e));
      if (img == nil) TRWarnMissingIcon(a[@"icon"]);   /* the theme lacks it: an empty square */
      TRIconImageView *iv = [[TRIconImageView alloc] initWithFrame: NSMakeRect(0, 0, em, em)];
      iv.iconName = a[@"icon"];
      iv.mirrored = TRIconRightToLeft(e);
      [iv setImage: img];
      [iv setImageScaling: NSImageScaleProportionallyUpOrDown];
      v = iv;
    }
  else if ([n isEqualToString: @"label"] || [n isEqualToString: @"text"])
    {
      /* white-space: pre, pre-wrap or pre-line keeps the markup's line
         breaks (and pre and pre-wrap its spaces): a message as sent, code,
         an indented quote (aimanager-next). The text is then laid out over
         several lines. normal and nowrap: the words, as before. */
      NSString *ws = TRWhiteSpaceOf(doc, e);
      BOOL keep = a[@"text"] == nil && ([ws isEqualToString: @"pre"] || [ws isEqualToString: @"pre-wrap"]
                                        || [ws isEqualToString: @"pre-line"]);
      NSString *body = a[@"text"] ?: (keep ? TRPreformattedText(e, [ws isEqualToString: @"pre-line"]) : text);
      BOOL wrapsL = keep || [n isEqualToString: @"text"] || TRYes(a[@"wraps"]);
      NSString *ed = a[@"editable"];
      if (ed && ![ed isEqualToString: @"in-place"] && ![ed isEqualToString: @"no"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ editable=\"%@\">: use in-place (a heading that edits where it is), or a <field>", n, ed);
          return nil;
        }
      if ([ed isEqualToString: @"in-place"])
        {
          /* Edits where it is (cardtable: a card's title). */
          TREditableLabel *el = [[TREditableLabel alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
          [el setStringValue: body ?: @""];
          el.multiLine = wrapsL;
          if (a[@"max-length"]) el.maxLength = (NSUInteger)MAX(0, [a[@"max-length"] integerValue]);
          if (a[@"placeholder"]) [el setPlaceholderString: a[@"placeholder"]];
          /* The owner hears shouldSaveText: and the limits with or without action=. */
          [el setTarget: owner];
          if (a[@"max-lines"])
            {
              if (!wrapsL || [a[@"max-lines"] integerValue] < 1)
                {
                  if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"max-lines=\"%@\": a number of lines (1 or more), on a <text> or a wrapping label", a[@"max-lines"]);
                  return nil;
                }
              el.maxLines = (NSUInteger)[a[@"max-lines"] integerValue];
            }
          [[el cell] setWraps: wrapsL];
          [[el cell] setLineBreakMode: wrapsL ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail];
          [[el cell] setScrollable: !wrapsL];
          v = el;
        }
      else
        v = TRMakeLabelOf(TRPresses(e) ? [TRActionLabel class] : [NSTextField class], body, wrapsL);
    }
  else if ([n isEqualToString: @"popover"])
    {
      /* A popover opened by hover-popover= is anchored to whichever box
         is hovered, so it needs no anchor of its own. */
      BOOL hoverTarget = NO;
      if ([a[@"anchor"] length] == 0 && a[@"id"])
        for (TRMarkupElement *x in [doc allElements])
          if ([x.attributes[@"hover-popover"] isEqualToString: a[@"id"]]) { hoverTarget = YES; break; }
      if ([a[@"anchor"] length] == 0 && !hoverTarget)
        {
          if (error) *error = TRLoadError(doc, e, @"<popover> needs anchor=\"id\" (the element it hangs from), or an element's hover-popover= naming it");
          return nil;
        }
      TRPopover *pop = [[TRPopover alloc] initWithFrame: NSZeroRect];
      pop.anchorIdentifier = a[@"anchor"];
      NSString *why = TRPopoverProblem(e, doc);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      pop.takesKeyboard = [a[@"keyboard"] isEqualToString: @"yes"];
      NSString *pl = a[@"placement"];
      if (pl && ![pl isEqualToString: @"below"] && ![pl isEqualToString: @"above"])
        {
          if (error) *error = TRLoadError(doc, e, @"<popover placement=\"%@\">: use below or above", pl);
          return nil;
        }
      if ([pl isEqualToString: @"above"]) pop.placement = TRPopoverPlacementAbove;
      if (a[@"offset"])
        {
          NSArray *parts = [[a[@"offset"] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                            componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          pop.offset = NSMakePoint([parts[0] doubleValue], [parts count] > 1 ? [[parts lastObject] doubleValue] : 4);
        }
      if (a[@"kind"] && ![TRPopoverKinds() containsObject: a[@"kind"]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<popover kind=\"%@\">: use suggestions", a[@"kind"]);
          return nil;
        }
      NSString *kindSelected = a[@"kind"] ? TRKindCSS(@"popover-selected", a[@"kind"]) : nil;
      pop.selectedStyle = TRResolveVars(a[@"selected-style"] ?: kindSelected
                                        ?: @"background-color: var(--tr-highlight); color: var(--tr-highlight-text)", doc, e);
      if (a[@"items"])
        {
          NSString *tpl = a[@"template"];
          TRElementRegistry *reg = gTRLoadOptions.registry;
          if (tpl == nil || ![[reg componentNames] containsObject: tpl])
            {
              if (error) *error = TRLoadError(doc, e, @"<popover items=> needs template=\"name\" naming a registered component (one row per item)");
              return nil;
            }
          [pop trellisSetRowComponent: tpl registry: reg owner: [gTRLoadOptions trellisInspecting] ? nil : owner];
          [pop tr_setLoadsRemoteImages: gTRLoadOptions.loadsRemoteImages];
        }
      v = pop;
    }
  else if ([n isEqualToString: @"preview"])
    {
      /* A quick look over the window (TRPreview.h). */
      TRPreview *pv = [[TRPreview alloc] initWithFrame: NSZeroRect];
      pv.hint = a[@"hint"];
      if (a[@"width"]) pv.preferredWidth = MAX(200, [a[@"width"] doubleValue]);
      pv.owner = [gTRLoadOptions trellisInspecting] ? nil : owner;
      for (NSString *k in @[ @"action-open", @"action-previous", @"action-next" ])
        {
          NSString *act = a[k];
          if (act == nil) continue;
          if (!TRActionAllowed(act))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@' is not allowed here (allowed: %@)", act, TRAllowedActionList());
              return nil;
            }
          SEL sel = NSSelectorFromString(act);
          if (owner != nil && ![owner respondsToSelector: sel])
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@", k, act,
                                                    NSStringFromClass([owner class]), act);
              return nil;
            }
          if ([k isEqualToString: @"action-open"]) pv.openAction = sel;
          else if ([k isEqualToString: @"action-previous"]) pv.previousAction = sel;
          else pv.nextAction = sel;
        }
      v = pv;
    }
  else if ([n isEqualToString: @"tokens"])
    {
      TRTokenField *tf = [[TRTokenField alloc] initWithFrame: NSMakeRect(0, 0, 200, 28)];
      tf.tokenStyle = TRResolveVars(a[@"token-style"] ?: @"background-color: var(--tr-highlight); color: var(--tr-highlight-text); border-radius: 999px", doc, e);
      if (a[@"avatar-style"]) tf.avatarStyle = TRResolveVars(a[@"avatar-style"], doc, e);
      if (a[@"placeholder"]) tf.placeholderString = a[@"placeholder"];
      NSString *initial = a[@"value"] ?: text;
      if ([initial length]) tf.tokens = [TRTokenField tokensFromString: initial];
      tf.owner = [gTRLoadOptions trellisInspecting] ? nil : owner;
      v = tf;
    }
  else if ([n isEqualToString: @"textarea"])
    {
      if (a[@"kind"] && ![TRTextAreaKinds() containsObject: a[@"kind"]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<textarea kind=\"%@\">: use %@", a[@"kind"],
                                                [TRTextAreaKinds() componentsJoinedByString: @" or "]);
          return nil;
        }
      TRTextArea *ta = [[TRTextArea alloc] initWithFrame: NSMakeRect(0, 0, 200, 60)];
      [ta setString: a[@"value"] ?: text ?: @""];
      if (a[@"placeholder"]) ta.placeholderString = a[@"placeholder"];
      if (a[@"rows"] && [a[@"rows"] integerValue] > 0) ta.minimumLines = (NSUInteger)[a[@"rows"] integerValue];
      ta.acceptsTab = TRYes(a[@"accepts-tab"]);
      if (TRYes(a[@"rich"]))
        {
          ta.rich = YES;
          if (a[@"html"]) [ta tr_setHTMLString: a[@"html"]];
        }
      if (a[@"editable"] && !TRYes(a[@"editable"])) [ta setEditable: NO];
      if (owner != nil && ([owner respondsToSelector: @selector(textDidChange:)]
                           || [owner respondsToSelector: @selector(textArea:pastePasteboard:)]))
        [ta setDelegate: owner];
      [[ta undoManager] removeAllActions];
      v = ta;
    }
  else if ([n isEqualToString: @"rich-text"])
    {
      /* The app sets the attributed string (or binds it); text in the
         markup is a plain stand-in until then. */
      TRRichText *rt = [[TRRichText alloc] initWithFrame: NSMakeRect(0, 0, 200, 20)];
      [rt setString: a[@"value"] ?: text ?: @""];
      v = rt;
    }
  else if ([n isEqualToString: @"field"])
    {
      if (a[@"kind"] && ![TRFieldKinds() containsObject: a[@"kind"]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<field kind=\"%@\">: use %@", a[@"kind"],
                                                [TRFieldKinds() componentsJoinedByString: @" or "]);
          return nil;
        }
      NSTextField *f = TRYes(a[@"secure"]) ? [[NSSecureTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]
                                          : [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      /* kind="search": the toolkit's search field (the magnifier, a clear
         button; rounded on Cocoa, as the HIG asks, and as a GNUstep theme
         draws it: Gumdrop does). It sends its action as a text field
         does, on Return (and when cleared), not on every keystroke. */
      if ([a[@"kind"] isEqualToString: @"search"] && !TRYes(a[@"secure"]))
        {
          NSSearchField *sf = [[NSSearchField alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
          [[sf cell] setSendsWholeSearchString: YES];
          f = sf;
        }
#ifdef GNUSTEP
      TRAdoptFieldCell(f);   /* gnustep-gui 0.32.0's placeholder and secure-field leaks (TRBoxView.m) */
#endif
      [f setStringValue: a[@"value"] ?: text ?: @""];
      [[f cell] setWraps: NO];
      [[f cell] setScrollable: YES];
      if (a[@"placeholder"]) [[f cell] setPlaceholderString: a[@"placeholder"]];
      if (a[@"editable"] && !TRYes(a[@"editable"])) [f setEditable: NO];
      v = f;
    }
  else if ([n isEqualToString: @"button"] && [a[@"kind"] isEqualToString: @"menu"])
    {
      if (a[@"key"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<button kind=\"menu\">: key= is for a button with an action");
          return nil;
        }
      /* A menu button (Adwaita's MenuButton, WinUI's DropDownButton, a
         pull-down on macOS): its <item>s are commands, each with its own
         action=; <separator/> between groups (aimanager-next: an ask's ⋯). */
      if (a[@"action"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<button kind=\"menu\">: put action= on its <item>s");
          return nil;
        }
      NSPopUpButton *mb = [[TRMenuButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10) pullsDown: YES];
      {
        TRMenuButtonCell *mc = [[TRMenuButtonCell alloc] initTextCell: @"" pullsDown: YES];
        [mb setCell: mc];
      }
      [[mb menu] setAutoenablesItems: NO];
      [mb addItemWithTitle: a[@"title"] ?: text ?: @""];
      if (a[@"icon"])
        {
          NSImage *img = TRIconSharedImage(a[@"icon"], 16, TRIconRightToLeft(e));
          if (img) [[mb itemAtIndex: 0] setImage: img];
          /* Which icon (a header's more menu hosts the overflow). */
          [[mb itemAtIndex: 0] setRepresentedObject: [@"tr-icon:" stringByAppendingString: a[@"icon"]]];
          /* Icon only: the icon alone, as GNOME's and WinUI's icon menu
             buttons (no title, no arrow). */
          if ([a[@"title"] ?: text ?: @"" length] == 0)
            {
              [[mb cell] setImagePosition: NSImageOnly];
              [[mb cell] setArrowPosition: NSPopUpNoArrow];
              [mb setBordered: NO];
            }
        }
      for (TRMarkupElement *c in e.children)
        {
          if ([c.name isEqualToString: @"separator"]) { [[mb menu] addItem: [NSMenuItem separatorItem]]; continue; }
          if (![c.name isEqualToString: @"item"])
            {
              if (error) *error = TRLoadError(doc, c, @"<button kind=\"menu\"> holds <item>s and <separator/>s, not <%@>", c.name);
              return nil;
            }
          NSDictionary *ca = c.attributes;
          NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: ca[@"title"] ?: [c text] ?: @"" action: NULL keyEquivalent: @""];
          if (ca[@"action"])
            {
              if (!TRActionAllowed(ca[@"action"]))
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                        ca[@"action"], TRAllowedActionList());
                  return nil;
                }
              SEL isel = NSSelectorFromString(ca[@"action"]);
              if (owner != nil && ![owner respondsToSelector: isel])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@': %@ does not implement -%@",
                                                        ca[@"action"], NSStringFromClass([owner class]), ca[@"action"]);
                  return nil;
                }
              [mi setTarget: owner];
              [mi setAction: isel];
            }
          if (ca[@"arg"]) [mi setRepresentedObject: ca[@"arg"]];
          if (ca[@"enabled"] && !TRYes(ca[@"enabled"])) [mi setEnabled: NO];
          [[mb menu] addItem: mi];
        }
      if ([[mb menu] numberOfItems] < 2)
        {
          if (error) *error = TRLoadError(doc, e, @"<button kind=\"menu\"> has no <item>s");
          return nil;
        }
      /* A pack may hand the look to the theme. */
      NSString *mts = TRKindDirective(@"button", @"menu", @"theme-style");
      if ([mts length] && [mb respondsToSelector: @selector(setGSThemeStyle:)])
        [(id<TRGSThemeStyle>)mb setGSThemeStyle: mts];
      v = mb;
    }
  else if ([n isEqualToString: @"button"] || [n isEqualToString: @"checkbox"] || [n isEqualToString: @"radio"])
    {
      if (a[@"kind"] && (![n isEqualToString: @"button"] || ![TRButtonKinds() containsObject: a[@"kind"]]))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@ kind=\"%@\">: %@", n, a[@"kind"],
                                                [n isEqualToString: @"button"]
                                                  ? [NSString stringWithFormat: @"use %@", [TRButtonKinds() componentsJoinedByString: @", "]]
                                                  : @"kind= is for <button> and <field>");
          return nil;
        }
      /* wraps="yes" (since 0.13): a long checkbox or radio title wraps to
         its width, the mark level with the first line. */
      BOOL wrapTitle = TRYes(a[@"wraps"]);
      if (wrapTitle && [n isEqualToString: @"button"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<button wraps=\"yes\">: wraps= is for <checkbox>, <radio> and <label>");
          return nil;
        }
      /* A <button checked=> follows its state: TRToggleButton.h. */
      BOOL toggle = a[@"checked"] != nil && [n isEqualToString: @"button"];
      NSButton *b = wrapTitle ? [[TRWrapButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]
                  : toggle ? [[TRToggleButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]
                  : a[@"drag-action"] || a[@"draggable"] ? [[TRDragButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)]
                           : [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      BOOL flat = [n isEqualToString: @"button"] && a[@"bordered"] != nil && !TRYes(a[@"bordered"]);
      /* A theme pack's kind may ask for a borderless button. */
      NSString *kindBordered = (a[@"kind"] && a[@"bordered"] == nil) ? TRKindDirective(@"button", a[@"kind"], @"bordered") : nil;
      if ([n isEqualToString: @"button"] && kindBordered && !TRYes(kindBordered)) flat = YES;
      /* A button styled with a background or rounded corners is drawn
         as a browser draws it, by a flat cell that fills its box. */
      BOOL styled = [n isEqualToString: @"button"] && TRElementPaintsBox(doc, e);
      if (styled) flat = YES;
      /* bordered="no": a flat, title-only button (chips on a bar). Its cell
         draws the title itself, so a color: set on it shows even under
         themes that draw push-button titles in their own colour. */
      if (flat)
        {
          TRFlatButtonCell *fc = [[TRFlatButtonCell alloc] initTextCell: @""];
          fc.sizesToTitle = styled;
          [b setCell: fc];
        }
      if ([n isEqualToString: @"checkbox"]) [b setButtonType: NSButtonTypeSwitch];
      else if ([n isEqualToString: @"radio"]) [b setButtonType: NSButtonTypeRadio];
      else if (!flat)
        {
          /* -tr-bezel in a pack's button kind ("default" for a button
             without kind=): square, a square bevel (NeXT); recessed, a
             scope-bar button (the macOS pack's pill: AppKit draws its on
             state as a dark recessed fill); else the rounded push. */
          NSString *bz = [n isEqualToString: @"button"] ? TRKindDirective(@"button", a[@"kind"] ?: @"default", @"bezel") : nil;
#ifdef GNUSTEP
          [b setBezelStyle: [bz isEqualToString: @"square"] ? NSRegularSquareBezelStyle
                          : [bz isEqualToString: @"recessed"] ? NSRecessedBezelStyle : NSBezelStyleRounded];
#else
          [b setBezelStyle: [bz isEqualToString: @"square"] ? NSBezelStyleSmallSquare
                          : [bz isEqualToString: @"recessed"] ? NSBezelStyleRecessed : NSBezelStyleRounded];
#endif
        }
      if (flat) [b setBordered: NO];
      [b setTitle: a[@"title"] ?: text ?: @""];
      if ([a[@"icon"] length])
        {
          if (![n isEqualToString: @"button"])
            {
              if (error) *error = TRLoadError(doc, e, @"icon= is for <button> and <label>, not <%@>", n);
              return nil;
            }
          /* --tr-icon-size (since 0.13): the pack's button icon size
             (libadwaita: 16), else the title's font size. */
          CGFloat iconSize = [[TRMarkupDocument builtinCustomProperties][@"--tr-icon-size"] doubleValue];
          /* Shared per shape (TRIconSharedImage, TRIcon.m): a theme that
             tints icons keeps its tinted copy with the image, and each copy
             drawn keeps a graphics context, so an image per button kept two
             per button (Adwaita alpha27; mail-client's rows). */
          NSImage *img = TRIconSharedImage(a[@"icon"], iconSize > 0 ? iconSize : [[b font] pointSize], TRIconRightToLeft(e));
          TRSetButtonIconName(b, a[@"icon"], TRIconRightToLeft(e));   /* a native header item redraws it bigger */
          if (img == nil) TRWarnMissingIcon(a[@"icon"]);   /* the theme lacks it: the title only */
          else
            {
              [b setImage: img];
              [b setImagePosition: [[b title] length] ? NSImageLeft : NSImageOnly];
            }
        }
      if (a[@"checked"])
        {
          /* A toggle (since 0.13): pressed while on. */
          BOOL on = NO;
          if (![n isEqualToString: @"button"] || !TRFlag(a[@"checked"], @"checked", &on))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", [n isEqualToString: @"button"]
                                                      ? @"checked=\"%@\": use yes or no" : @"checked= is for <button> (a toggle), not <%@>",
                                                    [n isEqualToString: @"button"] ? a[@"checked"] : n);
              return nil;
            }
          [b setButtonType: NSButtonTypePushOnPushOff];
          [b setState: on ? NSControlStateValueOn : NSControlStateValueOff];
        }
      if (a[@"state"]) [b setState: TRYes(a[@"state"]) ? NSControlStateValueOn : NSControlStateValueOff];
      if (a[@"kind"])
        {
          /* A theme pack's kind may hand the look to the theme. */
          NSString *ts = TRKindDirective(@"button", a[@"kind"], @"theme-style");
          if ([ts length] && [b respondsToSelector: @selector(setGSThemeStyle:)])
            [(id<TRGSThemeStyle>)b setGSThemeStyle: ts];
        }
      if (toggle)
        {
          /* The pack's look while on: <kind element="button"
             name="KIND-checked">, KIND "default" without kind=. */
          TRToggleButton *tb = (TRToggleButton *)b;
          NSString *ck = [NSString stringWithFormat: @"%@-checked", a[@"kind"] ?: @"default"];
          NSString *css = TRKindCSS(@"button", ck);
          tb.checkedDeclarations = [css length] ? TRResolveVars(css, doc, e) : nil;
          NSString *cts = TRKindDirective(@"button", ck, @"theme-style");
          if (cts)
            {
              tb.checkedThemeStyle = cts;
              tb.uncheckedThemeStyle = a[@"kind"] ? (TRKindDirective(@"button", a[@"kind"], @"theme-style") ?: @"") : @"";
            }
        }
      if (TRYes(a[@"default"])) [b setKeyEquivalent: @"\r"];
      if (a[@"key"])
        {
          NSEventModifierFlags mask = 0;
          NSString *why = nil, *key = [n isEqualToString: @"button"] ? TRKeyFromMarkup(a[@"key"], &mask, &why) : nil;
          if (key == nil)
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<%@>: %@", n, why ?: @"key= is for <button>");
              return nil;
            }
          [b setKeyEquivalent: key];
          [b setKeyEquivalentModifierMask: mask];
        }
      v = b;
    }
  else if ([n isEqualToString: @"popup"])
    {
      NSPopUpButton *p = [[TRPopUpButton alloc] initWithFrame: NSMakeRect(0, 0, 10, 10) pullsDown: NO];
#ifdef GNUSTEP
      [p setCell: [[TRPopUpButtonCell alloc] initTextCell: @"" pullsDown: NO]];
#endif
      /* One line: narrower than its longest item, the title is cut. */
      [[p cell] setLineBreakMode: NSLineBreakByTruncatingTail];
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"item"])
            {
              if (error) *error = TRLoadError(doc, c, @"<popup> may only contain <item> elements, not <%@>", c.name);
              return nil;
            }
          [p addItemWithTitle: c.attributes[@"title"] ?: [c text]];
        }
      if (a[@"items"])
        for (NSString *t in [a[@"items"] componentsSeparatedByString: @","])
          [p addItemWithTitle: [t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
      if (a[@"selected"]) [p selectItemWithTitle: a[@"selected"]];
      v = p;
    }
  else if ([n isEqualToString: @"action-bar"])
    {
      if (a[@"action"] || a[@"arg"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<action-bar>: put action= and arg= on each <button>");
          return nil;
        }
      NSMutableArray *items = [NSMutableArray array];
      BOOL havePrimary = NO;
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"button"])
            {
              if (error) *error = TRLoadError(doc, c, @"<action-bar> holds <button>s, not <%@>", c.name);
              return nil;
            }
          NSDictionary *ca = c.attributes;
          NSString *k = ca[@"kind"];
          if (k && ![k isEqualToString: @"primary"])
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<action-bar> <button kind=\"%@\">: only kind=\"primary\" (one command)", k);
              return nil;
            }
          if (k && havePrimary)
            {
              if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<action-bar> has one kind=\"primary\" <button> at most");
              return nil;
            }
          havePrimary = havePrimary || k != nil;
          NSString *act = ca[@"action"];
          if (act)
            {
              if (!TRActionAllowed(act))
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                        act, TRAllowedActionList());
                  return nil;
                }
              if (owner != nil && ![owner respondsToSelector: NSSelectorFromString(act)])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"action", @"action '%@': %@ does not implement -%@",
                                                        act, NSStringFromClass([owner class]), act);
                  return nil;
                }
            }
          NSString *title = ca[@"title"] ?: [c text] ?: @"";
          NSMutableDictionary *it = [NSMutableDictionary dictionary];
          it[@"title"] = title;
          if (act) it[@"action"] = act;
          if (ca[@"arg"]) it[@"arg"] = ca[@"arg"];
          if (ca[@"tooltip"]) it[@"tooltip"] = ca[@"tooltip"];
          if (ca[@"key"])
            {
              NSEventModifierFlags mask = 0;
              NSString *why = nil, *key = TRKeyFromMarkup(ca[@"key"], &mask, &why);
              if (key == nil)
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<button>: %@", why);
                  return nil;
                }
              it[@"key"] = key;
              it[@"key-mask"] = @(mask);
            }
          it[@"enabled"] = @(!ca[@"enabled"] || TRYes(ca[@"enabled"]));
          it[@"primary"] = @(k != nil);
          if (ca[@"tone"])
            {
              if (![TRActionBarTones() containsObject: ca[@"tone"]])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<action-bar> <button tone=\"%@\">: use %@",
                                                        ca[@"tone"], [TRActionBarTones() componentsJoinedByString: @", "]);
                  return nil;
                }
              it[@"tone"] = ca[@"tone"];
            }
          if (ca[@"priority"])
            {
              NSScanner *sc = [NSScanner scannerWithString: ca[@"priority"]];
              NSInteger pr = 0;
              if (![sc scanInteger: &pr] || ![sc isAtEnd])
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"<action-bar> <button priority=\"%@\">: a whole number (higher stays visible longer; 0 by default)", ca[@"priority"]);
                  return nil;
                }
              it[@"priority"] = @(pr);
            }
          if ([ca[@"icon"] length])
            {
              it[@"icon"] = ca[@"icon"];
              NSImage *img = TRIconImage(ca[@"icon"], 16, TRIconRightToLeft(c));
              if (img) it[@"image"] = img;
            }
          [items addObject: it];
        }
      if ([items count] == 0)
        {
          if (error) *error = TRLoadError(doc, e, @"<action-bar> has no <button>s");
          return nil;
        }
      if (a[@"more-tone"] && ![TRActionBarTones() containsObject: a[@"more-tone"]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<action-bar more-tone=\"%@\">: use %@",
                                                a[@"more-tone"], [TRActionBarTones() componentsJoinedByString: @", "]);
          return nil;
        }
      TRActionBar *ab = [[TRActionBar alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)];
      [ab tr_setMoreTone: a[@"more-tone"]];
      [ab tr_setItems: items owner: owner];
      NSString *ts = TRKindDirective(@"action-bar", a[@"kind"] ?: @"default", @"theme-style");
      if ([ts length] == 0 && a[@"kind"]) ts = TRKindDirective(@"action-bar", @"default", @"theme-style");
      if ([ts length] && [ab respondsToSelector: @selector(setGSThemeStyle:)])
        [(id<TRGSThemeStyle>)ab setGSThemeStyle: ts];
      v = ab;
    }
  else if ([n isEqualToString: @"segmented"] || [n isEqualToString: @"view-switcher"])
    {
      NSMutableArray *titles = [NSMutableArray array], *icons = [NSMutableArray array];
      NSMutableIndexSet *chosen = [NSMutableIndexSet indexSet];
      NSString *itemName = [n isEqualToString: @"view-switcher"] ? @"view-item" : @"item";
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: itemName])
            {
              if (error) *error = TRLoadError(doc, c, @"<%@> may only contain <%@> elements, not <%@>", n, itemName, c.name);
              return nil;
            }
          if (TRYes(c.attributes[@"selected"])) [chosen addIndex: [titles count]];
          [titles addObject: c.attributes[@"title"] ?: [c text] ?: @""];
          [icons addObject: c.attributes[@"icon"] ?: @""];
        }
      if (a[@"items"])
        for (NSString *t in [a[@"items"] componentsSeparatedByString: @","])
          [titles addObject: [t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
      if ([titles count] == 0)
        {
          if (error) *error = TRLoadError(doc, e, @"<segmented> has no items (use <item> children or items=\"A, B\")");
          return nil;
        }
      NSString *tracking = a[@"tracking"] ?: @"one";
      NSSegmentSwitchTracking mode;
      if ([tracking isEqualToString: @"one"]) mode = NSSegmentSwitchTrackingSelectOne;
      else if ([tracking isEqualToString: @"any"]) mode = NSSegmentSwitchTrackingSelectAny;
      else if ([tracking isEqualToString: @"momentary"]) mode = NSSegmentSwitchTrackingMomentary;
      else
        {
          if (error) *error = TRLoadError(doc, e, @"<segmented tracking=\"%@\">: use one, any or momentary", tracking);
          return nil;
        }
      if (a[@"selected"])
        {
          NSUInteger i = [titles indexOfObject: a[@"selected"]];
          if (i == NSNotFound)
            {
              if (error) *error = TRLoadError(doc, e, @"<segmented selected=\"%@\">: no item has that title", a[@"selected"]);
              return nil;
            }
          [chosen addIndex: i];
        }
      if (mode == NSSegmentSwitchTrackingMomentary && [chosen count])
        {
          /* AppKit never keeps a selection on a momentary control. */
          if (error) *error = TRLoadError(doc, e, @"<segmented tracking=\"momentary\"> has no selection; drop selected");
          return nil;
        }
      if (mode == NSSegmentSwitchTrackingSelectOne && [chosen count] > 1)
        {
          if (error) *error = TRLoadError(doc, e, @"<segmented tracking=\"one\"> can select only one item");
          return nil;
        }
      TRSegmentedControl *sc = [[TRSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 100, 24)];
      [sc setSegmentCount: [titles count]];
      [[sc cell] setTrackingMode: mode];
      for (NSUInteger i = 0; i < [titles count]; i++)
        {
          [sc setLabel: titles[i] forSegment: i];
          [sc setWidth: 0 forSegment: i];   /* size to the label */
        }
      for (NSUInteger i = [chosen firstIndex]; i != NSNotFound; i = [chosen indexGreaterThanIndex: i])
        [sc setSelected: YES forSegment: i];
      if ([n isEqualToString: @"view-switcher"])
        {
          /* A pack's -tr-item-display: icon shows items that have an icon=
             as the icon alone, the title as its tooltip (libadwaita's
             linked image buttons; adwaita). */
          NSString *vk0 = a[@"kind"] ?: @"view";
          NSString *disp = TRKindDirective(@"view-switcher", [vk0 isEqualToString: @"view"] ? @"default" : vk0, @"item-display");
          if (disp == nil && ![vk0 isEqualToString: @"view"]) disp = TRKindDirective(@"view-switcher", @"default", @"item-display");
          if ([disp isEqualToString: @"icon"])
            for (NSUInteger i = 0; i < [icons count] && i < [titles count]; i++)
              {
                if ([icons[i] length] == 0) continue;
                /* Shared per icon: each image drawn keeps a cached copy
                   (TRIconSharedImage, TRIcon.m). */
                NSImage *img = TRIconSharedImage(icons[i], 16, NO);
                if (img == nil) continue;
                [sc setImage: img forSegment: i];
                [sc setLabel: @"" forSegment: i];
                [sc setWidth: 34 forSegment: i];   /* libadwaita's linked image buttons: 34pt at least */
                if ([[sc cell] respondsToSelector: @selector(setToolTip:forSegment:)])
                  [(id)[sc cell] setToolTip: titles[i] forSegment: i];
              }
          /* kind: what it switches, view (the default) or scope (which
             items: Mine | Everyone). A pack's kind may hand the look to
             the theme (WinUI: a SelectorBar for scope). */
          NSString *vk = a[@"kind"] ?: @"view";
          if (![vk isEqualToString: @"view"] && ![vk isEqualToString: @"scope"])
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<view-switcher kind=\"%@\">: use view or scope", vk);
              return nil;
            }
          NSString *ts = TRKindDirective(@"view-switcher", [vk isEqualToString: @"view"] ? @"default" : vk, @"theme-style");
          if ([ts length] && [sc respondsToSelector: @selector(setGSThemeStyle:)])
            [(id<TRGSThemeStyle>)sc setGSThemeStyle: ts];
        }
      v = sc;
    }
  else if ([n isEqualToString: @"image"])
    {
      NSString *why = TRImageProblem(e);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      BOOL later = a[@"bind-src"] != nil || (a[@"src"] && TRImageSourceIsAddress(a[@"src"]));
      NSImageView *iv = [[(later ? [TRAsyncImageView class] : TRPresses(e) ? [TRActionImage class] : [NSImageView class]) alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      NSImage *img = nil;
      if (later)
        {
          TRAsyncImageView *av = (TRAsyncImageView *)iv;
          NSString *ph = a[@"placeholder"];
          if ([ph length]) img = [[NSImage alloc] initWithContentsOfFile: TRImagePath(doc, ph)] ?: [NSImage imageNamed: ph];
          av.placeholder = img;
          av.directory = [doc.name stringByDeletingLastPathComponent];
          av.allowsRemote = gTRLoadOptions.loadsRemoteImages;
          av.loads = ![gTRLoadOptions trellisInspecting];
          av.firstSource = a[@"src"];
        }
      else if (a[@"src"])
        {
          NSString *path = TRImagePath(doc, a[@"src"]);
          NSArray *reps = gTRPreloadedImageReps[path];
          if ([reps count])
            {
              /* Decoded off the main thread by +loadFile:owner:completionHandler:. */
              img = [[NSImage alloc] initWithSize: [(NSImageRep *)reps[0] size]];
              [img addRepresentations: reps];
            }
          else
            img = [[NSImage alloc] initWithContentsOfFile: path];
        }
      else if ([a[@"name"] length])   /* empty: no picture (a role's unset image prop) */
        img = [NSImage imageNamed: a[@"name"]];
      [iv setImage: img];
      [iv setImageScaling: NSImageScaleProportionallyUpOrDown];
      v = iv;
    }
  else if ([n isEqualToString: @"switch"])
    {
      TRSwitch *sw = [[TRSwitch alloc] initWithFrame: NSMakeRect(0, 0, 40, 22)];
      NSString *st = a[@"state"] ?: a[@"checked"];
      if (st) sw.on = TRYes(st);
      v = sw;
    }
  else if ([n isEqualToString: @"slider"])
    {
      TRSlider *s = [[TRSlider alloc] initWithFrame: NSMakeRect(0, 0, 100, 20)];   /* marks: TRSlider.h */
      if (a[@"min"]) [s setMinValue: [a[@"min"] doubleValue]];
      if (a[@"max"]) [s setMaxValue: [a[@"max"] doubleValue]];
      if (a[@"value"]) [s setDoubleValue: [a[@"value"] doubleValue]];
      v = s;
    }
  else if ([n isEqualToString: @"stepper"])
    {
      NSString *why = TRStepperProblem(e);
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      TRStepper *s = [[TRStepper alloc] initWithFrame: NSMakeRect(0, 0, 19, 28)];   /* TRValueControls.h */
      if (a[@"min"]) [s setMinValue: [a[@"min"] doubleValue]];
      if (a[@"max"]) [s setMaxValue: [a[@"max"] doubleValue]];
      if (a[@"step"]) [s setIncrement: [a[@"step"] doubleValue]];
      [s setDoubleValue: a[@"value"] ? [a[@"value"] doubleValue] : MAX(0, [s minValue])];
      v = s;
    }
  else if ([n isEqualToString: @"date-picker"])
    {
      NSString *why = TRDatePickerProblem(e), *show = a[@"show"] ?: @"date";
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      NSView<TRDatePicking> *dp = TRDatePickerMake(![show isEqualToString: @"time"], ![show isEqualToString: @"date"],
                                                   [a[@"calendar"] isEqualToString: @"popover"] ? TRDateCalendarPopover
                                                   : a[@"calendar"] ? TRDateCalendarInline : TRDateCalendarNone);
      if (a[@"min"]) dp.minDate = TRDateFromMarkup(a[@"min"]);
      if (a[@"max"]) dp.maxDate = TRDateFromMarkup(a[@"max"]);
      v = dp;
    }
  else if ([n isEqualToString: @"color-well"])
    {
      TRColorWell *cw = [[TRColorWell alloc] initWithFrame: NSMakeRect(0, 0, 44, 24)];
      NSColor *c = a[@"value"] ? TRColorFromCSS(a[@"value"]) : nil;
      if (a[@"value"] && c == nil)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<color-well value=\"%@\">: not a colour", a[@"value"]);
          return nil;
        }
      if (c) [cw setColor: c];
      v = cw;
    }
  else if ([n isEqualToString: @"progress"])
    {
      NSProgressIndicator *p = [[NSProgressIndicator alloc] initWithFrame: NSMakeRect(0, 0, 100, 16)];
      [p setIndeterminate: TRYes(a[@"indeterminate"]) || TRYes(a[@"spinner"])];
      /* spinner="yes": the platform's spinning style (a loading ring);
         always indeterminate. Square by default (32px). */
      if (TRYes(a[@"spinner"]))
        {
#ifdef GNUSTEP
          [p setStyle: NSProgressIndicatorSpinningStyle];   /* the older name: Debian's libs-gui has it too */
#else
          [p setStyle: NSProgressIndicatorStyleSpinning];
#endif
          /* A loading ring spins; a stopped spinning indicator is hidden by
             default (GNUstep and AppKit), so it would show nothing. It
             turns under reduced motion too: it says work is going on. */
          [p setDisplayedWhenStopped: YES];
          [p startAnimation: nil];
        }
      if (a[@"max"]) [p setMaxValue: [a[@"max"] doubleValue]];
      if (a[@"value"]) [p setDoubleValue: [a[@"value"] doubleValue]];
      v = p;
    }
  else if ([n isEqualToString: @"separator"])
    {
      NSBox *b = [[NSBox alloc] initWithFrame: NSMakeRect(0, 0, 100, 1)];
      [b setBoxType: NSBoxSeparator];
      [b setTitlePosition: NSNoTitle];
      v = b;
    }
  else if ([n isEqualToString: @"spacer"])
    v = [[NSView alloc] initWithFrame: NSZeroRect];
  else if ([n isEqualToString: @"fold-button"])
    {
      /* The way to a pane a split folded away (collapse-below=). */
      if ([a[@"split"] length] == 0)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<fold-button> needs split=\"id\" (the split whose pane folds)");
          return nil;
        }
      TRFoldButton *fb = [[TRFoldButton alloc] initWithFrame: NSMakeRect(0, 0, 24, 24)];
      fb.splitIdentifier = a[@"split"];
      v = fb;
    }
  else if ([n isEqualToString: @"view"])
    {
      NSString *type = a[@"type"];
      Class cls = type ? NSClassFromString(type) : Nil;
      NSString *keepAttr = a[@"keep"];
      BOOL keep = NO;
      if (keepAttr && !TRFlag(keepAttr, @"keep", &keep))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<view keep=\"%@\">: use yes or no", keepAttr);
          return nil;
        }
      if (keep && [a[@"id"] length] == 0)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<view keep=\"yes\"> needs an id= (replaceBox matches the view by it)");
          return nil;
        }
      if (cls && [cls isSubclassOfClass: [NSView class]])
        {
          NSView *kept = keep ? gTRKeepOffer[a[@"id"]] : nil;
          if (kept != nil && [kept class] == cls)
            {
              /* A stand-in until the load succeeds; then the live view
                 takes its place (the old tree is untouched till then). */
              [gTRKeepOffer removeObjectForKey: a[@"id"]];
              v = [[NSView alloc] initWithFrame: [kept frame]];
              [gTRKeepSwaps addObject: @[ v, kept ]];
            }
          else
            {
              v = [[cls alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
              if (keep)
                {
                  if (gTRKeptViews == nil) gTRKeptViews = [NSHashTable weakObjectsHashTable];
                  [gTRKeptViews addObject: v];
                }
            }
        }
      else
        {
          TRPlaceholderView *ph = [TRPlaceholderView boxWithStyle:
            @"min-height: 40px; min-width: 80px; align-items: center; justify-content: center; "
            @"background-color: #efe6f7; border: 1px solid #a68bc4"];
          [ph addSubview: TRMakeLabel(type ?: @"view", NO) style: @"color: #6a4c93"];
          v = ph;
        }
    }
  else
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"element", @"unknown element <%@>", n);
      return nil;
    }

  if (([n isEqualToString: @"label"] || [n isEqualToString: @"text"]) && [e.children count] && TRAllInline(e))
    {
      /* Rich text: <b>, <i>, <code>, <span>, <a action= href=>, <br>. */
      NSMutableArray *runs = [NSMutableArray array];
      TRCollectRuns(doc, e, @{}, runs);
      BOOL wraps = [n isEqualToString: @"text"] || TRYes(a[@"wraps"]);
      TRRichLabel *rl = [[TRRichLabel alloc] initWithFrame: NSMakeRect(0, 0, 10, 10)];
      [rl setEditable: NO];
      [rl setSelectable: NO];
      [rl setBezeled: NO];
      [rl setBordered: NO];
      [rl setDrawsBackground: NO];
      [[rl cell] setWraps: wraps];
      [[rl cell] setLineBreakMode: wraps ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail];
      rl.linkTarget = owner;
      for (NSDictionary *r in runs)
        if (r[@"action"] && !TRActionAllowed(r[@"action"]))
          {
            if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"<a action=\"%@\"> is not allowed here (allowed: %@)",
                                                  r[@"action"], TRAllowedActionList());
            return nil;
          }
      for (NSDictionary *r in runs)
        if (r[@"action"] && owner != nil && ![owner respondsToSelector: NSSelectorFromString(r[@"action"])])
          {
            if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"<a action=\"%@\">: %@ does not implement -%@",
                                            r[@"action"], NSStringFromClass([owner class]), r[@"action"]);
            return nil;
          }
      [rl setTrellisRuns: TRCollapseRuns(runs)];
      v = rl;
      container = NO;
    }

  if (!container && !component && !isRole && ![n isEqualToString: @"popup"] && ![n isEqualToString: @"segmented"] && ![n isEqualToString: @"view-switcher"]
      && ![n isEqualToString: @"action-bar"] && ![n isEqualToString: @"preview"]
      && !([n isEqualToString: @"button"] && [a[@"kind"] isEqualToString: @"menu"])
      && ![n isEqualToString: @"scroll"]
      && ![n isEqualToString: @"virtual"] && ![n isEqualToString: @"split"] && ![n isEqualToString: @"popover"]
      && ![n isEqualToString: @"canvas"] && ![n isEqualToString: @"table"] && ![n isEqualToString: @"outline"] && ![n isEqualToString: @"nav-stack"]
      && ![v isKindOfClass: [TRRichLabel class]] && [e.children count]
      && !(registeredElement && [e.children count] == 1 && [[e.children[0] name] isEqualToString: @"fallback"]))
    {
      if (error) *error = TRLoadError(doc, e.children[0], @"<%@> cannot contain elements", n);
      return nil;
    }

  NSString *ident = [e identifier];
  /* A string of its own, not a substring of the document's source: libs-gui
     (0.32 and master) never releases a view's identifier in -dealloc, so a
     substring kept the whole source alive, ~12 KiB a role instance per load
     (fun-themes' trace). TRBoxView's -dealloc also clears them. */
  if (ident) [v setIdentifier: [NSString stringWithString: ident]];
  if (a[@"tabindex"]) [v tr_setTabIndex: [a[@"tabindex"] integerValue]];
  /* dir= on it or an ancestor: the control's own direction too (a segmented
     control's start, arrow keys, a theme drawing it). Without dir= a view
     keeps the app's. */
  {
    int d = TRExplicitDirection(e);
    if (d != 0) [v tr_setRightToLeft: d > 0];
    /* A check box or radio button reads from the right: its box there,
       its title beside it. (An icon beside a title moves at layout.) */
    if (d > 0 && ([n isEqualToString: @"checkbox"] || [n isEqualToString: @"radio"])
        && [v isKindOfClass: [NSButton class]] && [(NSButton *)v imagePosition] == NSImageLeft)
      {
        [(NSButton *)v setImagePosition: NSImageRight];
        [(NSButton *)v setAlignment: NSTextAlignmentRight];
      }
  }

  /* Accessibility. label-for is resolved once the whole tree exists. */
  if (a[@"a11y-label"]) [v tr_setAccessibilityLabel: a[@"a11y-label"]];
  if (a[@"tooltip"]) [v tr_setToolTip: a[@"tooltip"]];
  NSString *role = a[@"role"];
  if (role)
    {
      if (![role isEqualToString: @"group"] && ![role isEqualToString: @"none"])
        {
          if (error) *error = TRLoadError(doc, e, @"role \"%@\" is not supported (use group or none)", role);
          return nil;
        }
      [v tr_setAccessibilityRole: role];
    }
  if (a[@"label-for"])
    {
      objc_setAssociatedObject(v, &kTRPendingLabelFor, a[@"label-for"], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      objc_setAssociatedObject(v, &kTRPendingLabelForElement, e, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

  if (toAdd && TRSourceNode(v) == nil)
    {
      TRSourceStopWaiting();   /* none should be */
      gTRSourceWaiting.view = v;
    }
  TRSetSourceElement(v, e);

  /* Action. */
  NSString *action = (roleActionAsProp || [v isKindOfClass: [TRTableView class]]) ? nil : a[@"action"];   /* a table took its own */
  if (action && ([v isKindOfClass: [TRPopover class]] || [v isKindOfClass: [TRTokenField class]]
                 || [v isKindOfClass: [TRRichText class]] || [v conformsToProtocol: @protocol(TRDatePicking)]))
    {
      if (!TRActionAllowed(action))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                action, TRAllowedActionList());
          return nil;
        }
      SEL psel = NSSelectorFromString(action);
      if (owner != nil && ![owner respondsToSelector: psel])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@': %@ does not implement -%@",
                                                action, NSStringFromClass([owner class]), action);
          return nil;
        }
      [(id)v setTarget: owner];
      [(id)v setAction: psel];
      action = nil;
    }
  /* On what isn't a control (0.21): TRPress.h. */
  {
    /* Before 0.21 a label took any action= and never sent it: a document
       that has one still loads, and lint says it does nothing. */
    BOOL idle = action && !TRPresses(e) && a[@"long-press-action"] == nil && [v isKindOfClass: [NSTextField class]];
    NSString *why = idle ? nil : TRPressProblem(e);
    if (why)
      {
        if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
        return nil;
      }
    if (TRPresses(e) && [v conformsToProtocol: @protocol(TRPressing)])
      {
        TRPress *p = [(id<TRPressing>)v tr_press];
        p->target = owner;
        p->chain = owner == nil;
        gTRPresses = gTRContextMenus = YES;
        if (action)
          {
            if (!TROwnerHasAction(action, @"action", e, doc, owner, error)) return nil;
            p->action = NSSelectorFromString(action);
            action = nil;
            if (role == nil) TRSetAccessibilityButton(v);
          }
        if (a[@"long-press-action"])
          {
            if (!TROwnerHasAction(a[@"long-press-action"], @"long-press-action", e, doc, owner, error)) return nil;
            p->longPress = NSSelectorFromString(a[@"long-press-action"]);
            p->longPressTitle = [a[@"long-press-title"] copy];
          }
        if ([v isKindOfClass: [TRActionBox class]]) TRRegisterStateKinds((TRBoxView *)v, n, doc, e);
      }
  }
  if (action)
    {
      if (![v isKindOfClass: [NSControl class]])
        {
          if (error) *error = TRLoadError(doc, e, @"<%@> does not send actions", n);
          return nil;
        }
      if (!TRActionAllowed(action))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@' is not allowed here (allowed: %@)",
                                                action, TRAllowedActionList());
          return nil;
        }
      SEL sel = NSSelectorFromString(action);
      if (owner != nil && ![owner respondsToSelector: sel])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"action '%@': %@ does not implement -%@",
                                          action, NSStringFromClass([owner class]), action);
          return nil;
        }
      [(NSControl *)v setTarget: owner];
      [(NSControl *)v setAction: sel];
      if (gTRLoadOptions.interactionObserver != nil) TRTelemetryRelayAction((NSControl *)v);
    }
  if (a[@"confirm"])
    {
      /* confirm="...": ask first (TRDialog.h); the action only on yes. */
      if (![v isKindOfClass: [NSButton class]] || ![n isEqualToString: @"button"])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"confirm= is for <button>, not <%@>", n);
          return nil;
        }
      TRAttachConfirmation((NSButton *)v, a[@"confirm"], [a[@"kind"] isEqualToString: @"destructive"]);
    }
  if (a[@"arg"])
    objc_setAssociatedObject(v, &kTRActionArgumentKey, a[@"arg"], OBJC_ASSOCIATION_COPY_NONATOMIC);
  /* data-NAME= (TRGesture.h): values the app reads back from the view. */
  for (NSString *attr in e.attributeOrder)
    if ([attr hasPrefix: @"data-"] && [attr length] > 5)
      [v tr_setDataValue: a[attr] forName: [attr substringFromIndex: 5]];
  /* hover-popover= (0.14): a box opens that <popover> on hover. */
  if (a[@"hover-popover"])
    {
      if (![v isKindOfClass: [TRBoxView class]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"hover-popover= is for <row>, <column>, <box> and roles, not <%@>", n);
          return nil;
        }
      [(TRBoxView *)v tr_setHoverPopoverIdentifier: a[@"hover-popover"]];
    }
  /* zoom-action= pan-action= gesture-axis= (TRGesture.h). */
  if ([v isKindOfClass: [TRCanvasView class]] && (a[@"zoom-action"] || a[@"pan-action"] || a[@"zoom-threshold-action"]))
    {
      TRCanvasView *cv = (TRCanvasView *)v;
      for (NSString *k in @[@"zoom-action", @"pan-action", @"zoom-threshold-action"])
        {
          NSString *ga = a[k];
          if (ga == nil) continue;
          if (!TRActionAllowed(ga))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@' is not allowed here (allowed: %@)",
                                                    k, ga, TRAllowedActionList());
              return nil;
            }
          SEL gsel = NSSelectorFromString(ga);
          if (owner != nil && ![owner respondsToSelector: gsel])
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@",
                                                    k, ga, NSStringFromClass([owner class]), ga);
              return nil;
            }
          if ([k isEqualToString: @"zoom-action"]) cv.zoomAction = gsel;
          else if ([k isEqualToString: @"pan-action"]) cv.panAction = gsel;
          else cv.zoomThresholdAction = gsel;
        }
      cv.target = owner;
    }
  else if (a[@"zoom-action"] || a[@"pan-action"] || a[@"gesture-axis"])
    {
      if (![v isKindOfClass: [TRBoxView class]]
          || !([n isEqualToString: @"row"] || [n isEqualToString: @"column"] || [n isEqualToString: @"box"]))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"zoom-action=, pan-action= and gesture-axis= are for <row>, <column> and <box>, not <%@>", n);
          return nil;
        }
      TRBoxView *gb = (TRBoxView *)v;
      NSString *axis = a[@"gesture-axis"];
      if (axis && !([axis isEqualToString: @"horizontal"] || [axis isEqualToString: @"vertical"]))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"gesture-axis=\"%@\": horizontal or vertical", axis);
          return nil;
        }
      gb.gestureAxis = [axis isEqualToString: @"vertical"] ? TRGestureAxisVertical : TRGestureAxisHorizontal;
      for (NSString *k in @[@"zoom-action", @"pan-action"])
        {
          NSString *ga = a[k];
          if (ga == nil) continue;
          if (!TRActionAllowed(ga))
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@' is not allowed here (allowed: %@)",
                                                    k, ga, TRAllowedActionList());
              return nil;
            }
          SEL gsel = NSSelectorFromString(ga);
          if (owner != nil && ![owner respondsToSelector: gsel])
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@",
                                                    k, ga, NSStringFromClass([owner class]), ga);
              return nil;
            }
          if ([k isEqualToString: @"zoom-action"]) gb.zoomAction = gsel; else gb.panAction = gsel;
        }
      gb.gestureTarget = owner;
    }

  /* menu= (0.18), on any element: TRContextMenu.h. */
  if (a[@"menu"])
    {
      TRMarkupElement *menu = TRMenuNamed(a[@"menu"], e, doc);
      NSString *why = menu ? TRMenuProblem(menu) : [NSString stringWithFormat: @"menu=\"%@\": no <menu> here has that id", a[@"menu"]];
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, menu ?: e, @"prop", @"%@", why);
          return nil;
        }
      if (!TRMenuActionsAllowed(menu, doc, owner, error)) return nil;
      TRContextMenuSet(v, menu, owner);
    }

  /* drag-action= draggable= drop-action= reorder-action= (0.20): TRDrag.h. */
  if (a[@"drag-action"] || a[@"draggable"] || a[@"drop-action"] || a[@"drop-types"] || a[@"reorder-action"])
    {
      NSString *why = TRDragProblem(e);
      if (why == nil && (a[@"drag-action"] || a[@"draggable"])
          && !([v isKindOfClass: [TRBoxView class]] || [v isKindOfClass: [TRDragButton class]] || [v isKindOfClass: [TRToggleButton class]]))
        why = [NSString stringWithFormat: @"<%@> can't be dragged: put drag-action= or draggable= on a <row>, <column>, <box> or <button>", n];
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
      for (NSString *k in @[ @"drag-action", @"drop-action", @"reorder-action" ])
        {
          if (a[k] == nil) continue;
          if (!TROwnerHasAction(a[k], k, e, doc, owner, error)) return nil;
          TRDragSetAction(v, k, NSSelectorFromString(a[k]), owner);
        }
      if (a[@"draggable"]) TRDragSetType(v, a[@"draggable"]);
      if (a[@"drop-types"])
        {
          NSMutableSet *types = [NSMutableSet setWithArray:
            [a[@"drop-types"] componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]];
          [types removeObject: @""];
          TRDragSetDropTypes(v, types);
        }
    }

  /* selection= on a <virtual> or a <row-list> (0.23): TRListSelection.h. */
  TRMarkupElement *rows = TRSelecting(e) ? TRComponentWithRow(e, gTRLoadOptions.registry, 0) : nil;
  NSString *selects = rows ? [NSString stringWithFormat: @"selection= can't select a <list-row> inside a component (<%@>): write the row in the <%@> itself",
                                                         rows.name, [n isEqualToString: @"virtual"] ? @"template" : n]
                           : TRSelectionProblem(e);
  if (selects)
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", selects);
      return nil;
    }
  if (([n isEqualToString: @"virtual"] || [n isEqualToString: @"row-list"]) && [a[@"selection"] length] && ![a[@"selection"] isEqualToString: @"none"])
    {
      NSString *act = [a[@"selection-action"] length] ? a[@"selection-action"] : nil;
      if (act && !TROwnerHasAction(act, @"selection-action", e, doc, owner, error)) return nil;
      TRListSelectionSet(v, [a[@"selection"] isEqualToString: @"multiple"], act ? NSSelectorFromString(act) : NULL, owner);
    }

  NSString *sizes = TRSizeWindowProblem(e);
  if (sizes == nil && a[@"size-window"] && TRLoadIsComponentBody()) sizes = @"size-window= goes on the document's root element, not in a component";
  if (sizes)
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", sizes);
      return nil;
    }
  if (a[@"size-window"] && [v isKindOfClass: [TRBoxView class]]) ((TRBoxView *)v).sizesWindowHeight = YES;

  /* layout-action= (0.17), on any element; scroll-action= on what scrolls. */
  NSString *sight = TRSightProblem(e);
  if (sight)
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", sight);
      return nil;
    }
  if (a[@"bind-scroll"] && gTRLoadOptions.dataContext != nil && TRBindingPathIsFixed(gTRLoadOptions.dataContext, a[@"bind-scroll"]))
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"bind-scroll=: \"%@\" is one of the component's props, which nothing can write", a[@"bind-scroll"]);
      return nil;
    }
  for (NSString *k in @[ @"layout-action", @"scroll-action", @"visible-action" ])
    {
      NSString *la = a[k];
      if (la == nil) continue;
      BOOL scroll = [k isEqualToString: @"scroll-action"];
      if (scroll && ![v isKindOfClass: [TRScrollBox class]] && ![v isKindOfClass: [TRVirtualBox class]])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"<%@> has no scroll-action: put it on a <scroll> or a <virtual>", n);
          return nil;
        }
      if (!TRActionAllowed(la))
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@' is not allowed here (allowed: %@)", k, la, TRAllowedActionList());
          return nil;
        }
      if (owner != nil && ![owner respondsToSelector: NSSelectorFromString(la)])
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"action", @"%@ '%@': %@ does not implement -%@",
                                                k, la, NSStringFromClass([owner class]), la);
          return nil;
        }
      double margin = 0;
      if (a[@"visible-margin"]) TRVisibleMargin(a[@"visible-margin"], &margin);
      if ([k isEqualToString: @"visible-action"]) TRVisibleActionSet(v, e, NSSelectorFromString(la), owner, margin);
      else if (scroll) TRScrollActionSet((NSScrollView *)v, NSSelectorFromString(la), owner);
      else TRLayoutActionSet(v, NSSelectorFromString(la), owner);
    }

  /* Bindings: recorded now, bound to the data context once loaded. */
  NSArray *classList = nil, *stateList = nil, *varList = nil;
  id enabledTest = nil, hiddenTest = nil;
  if (a[@"bind-class"] || a[@"bind-state"] || a[@"bind-enabled"] || a[@"bind-hidden"] || a[@"bind-var"])
    {
      NSString *why = nil, *which = @"bind-class";
      if (a[@"bind-class"])
        {
          classList = [e tr_listForAttribute: @"bind-class" names: TRBindingNamesClasses why: &why];
          if (classList && gTRLoadOptions != nil && gTRLoadOptions->_componentBody)
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%s", TR_BIND_CLASS_SHARED);
              return nil;
            }
        }
      if (why == nil && a[@"bind-state"])
        {
          which = @"bind-state";
          stateList = [e tr_listForAttribute: @"bind-state" names: TRBindingNamesStates why: &why];
        }
      if (why == nil && a[@"bind-var"])
        {
          which = @"bind-var";
          varList = [e tr_listForAttribute: @"bind-var" names: TRBindingNamesProperties why: &why];
          if (varList && gTRLoadOptions != nil && gTRLoadOptions->_componentBody)
            {
              if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%s", TR_BIND_VAR_SHARED);
              return nil;
            }
        }
      if (why == nil && a[@"bind-enabled"])
        {
          which = @"bind-enabled";
          enabledTest = [e tr_testForAttribute: which why: &why];
        }
      if (why == nil && a[@"bind-hidden"])
        {
          which = @"bind-hidden";
          hiddenTest = [e tr_testForAttribute: which why: &why];
        }
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@=: %@", which, why);
          return nil;
        }
    }
  if (a[@"bind-tooltip"] && (!TRIsBindingPath(a[@"bind-tooltip"]) || [a[@"bind-tooltip"] hasPrefix: @"!"]))
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"bind-tooltip=: use a key path");
      return nil;
    }
  NSString *foldPath = [n isEqualToString: @"disclosure"] || [n isEqualToString: @"row-list"] ? a[@"bind-expanded"] : nil;
  if (foldPath)
    {
      NSString *why = TRFoldProblem(e);
      if (why == nil && gTRLoadOptions.dataContext != nil && TRBindingPathIsFixed(gTRLoadOptions.dataContext, foldPath))
        why = [NSString stringWithFormat: @"bind-expanded=: \"%@\" is one of the component's props, which nothing can write", foldPath];
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"%@", why);
          return nil;
        }
    }
  if (a[@"bind-focus"])
    {
      NSString *why = TRBindFocusProblem(e);
      if (why == nil && gTRLoadOptions.dataContext != nil && TRBindingPathIsFixed(gTRLoadOptions.dataContext, a[@"bind-focus"]))
        why = [NSString stringWithFormat: @"\"%@\" is one of the component's props, which nothing can write", a[@"bind-focus"]];
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"bind-focus=: %@", why);
          return nil;
        }
    }
  NSView *valueView = nil;   /* what bind-value= reads and writes */
  if (a[@"bind-value"])
    {
      NSString *why = TRBindValueProblem(e);
      if (why == nil && gTRLoadOptions.dataContext != nil && TRBindingPathIsFixed(gTRLoadOptions.dataContext, a[@"bind-value"]))
        why = [NSString stringWithFormat: @"\"%@\" is one of the component's props, which nothing can write", a[@"bind-value"]];
      valueView = [n isEqualToString: @"switch-row"] ? [[self tr_allViewsOfClass: [TRSwitch class] in: v] firstObject] : v;
      if (why == nil && valueView == nil) why = @"put a <switch/> in the <switch-row>";
      if (why)
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"bind-value=: %@", why);
          return nil;
        }
      if (valueView != v)
        TRBindingRecord(valueView, [@{ @"bind-value": a[@"bind-value"] } mutableCopy]);
    }
  if (a[@"bind"] || [v isKindOfClass: [TRAsyncImageView class]] || valueView == v || classList || stateList || varList || a[@"bind-enabled"] || a[@"bind-tooltip"] || a[@"bind-focus"] || a[@"bind-scroll"] || a[@"bind-hidden"] || foldPath || ([n isEqualToString: @"entry-row"] && a[@"bind-invalid"])
      || (([n isEqualToString: @"virtual"] || [n isEqualToString: @"popover"] || [n isEqualToString: @"table"] || [n isEqualToString: @"outline"]) && a[@"items"])
      || [n isEqualToString: @"nav-stack"])
    {
      if (a[@"format"] && [gTRLoadOptions.registry formatterForName: a[@"format"]] == nil)
        {
          if (error) *error = TRLoadError(doc, e, @"format=\"%@\": no formatter by that name is registered", a[@"format"]);
          return nil;
        }
      NSMutableDictionary *spec = [NSMutableDictionary dictionary];
      for (NSString *k in @[@"bind", @"bind-invalid", @"bind-tooltip", @"bind-focus", @"bind-scroll", @"format", @"items", @"key", @"template", @"bind-expanded", @"bind-path", @"bind-src"])
        if (a[k]) spec[k] = a[k];
      if (gTRLoadOptions.loadsRemoteImages) spec[@"remote-images"] = @YES;   /* for rows made from components */
      if (hiddenTest) spec[@"bind-hidden"] = hiddenTest;
      if (enabledTest) spec[@"bind-enabled"] = enabledTest;
      if (classList) spec[@"bind-class"] = classList;
      if (stateList) spec[@"bind-state"] = stateList;
      if (valueView == v)
        {
          spec[@"bind-value"] = a[@"bind-value"];
          if ([n isEqualToString: @"radio"]) spec[@"radio-value"] = a[@"value"] ?: [(NSButton *)v title];
          /* What each choice writes: its value=, else its title. */
          NSMutableArray *vals = [NSMutableArray array];
          NSMutableDictionary *byTitle = [NSMutableDictionary dictionary];
          for (TRMarkupElement *c in e.children)
            {
              NSString *t = c.attributes[@"title"] ?: [c text] ?: @"";
              [vals addObject: c.attributes[@"value"] ?: t];
              if (c.attributes[@"value"]) byTitle[t] = c.attributes[@"value"];
            }
          if ([v isKindOfClass: [NSPopUpButton class]]) spec[@"by-title"] = byTitle;
          else if ([v isKindOfClass: [NSSegmentedControl class]]) spec[@"values"] = vals;
        }
      if (varList) spec[@"bind-var"] = varList;
      TRBindingRecord(v, spec);
    }

  /* Outlet (not for ids inside a component's body: each use would
     overwrite the last). */
  if (ident && owner != nil && owner != gTRTemplateOwner && !TRYes(a[@"no-outlet"]) && !gTRInEach
      && !(gTRLoadOptions != nil && (gTRLoadOptions->_componentBody || !gTRLoadOptions.bindsOutlets)))
    {
      TROutletMatch m = TROutletMatchForOwner(owner, ident);
      if (m == TROutletMatchOutlet)
        [owner setValue: v forKey: ident];
      else if (m == TROutletMatchOtherSetter)
        {
          /* A -set<Id>: that isn't an object property or ivar is some
             other method; handing it the view crashes later, far away. */
          if (error) *error = TRLoadErrorOfKind(doc, e, @"outlet",
                                                @"id '%@': %@ has a -%@ method or a non-object '%@', but no object property or ivar by that name, "
                                                @"so it isn't an outlet (rename the id, declare an object property, or no-outlet=\"yes\")",
                                                ident, NSStringFromClass([owner class]), TROutletSetterName(ident), ident);
          return nil;
        }
      else
        {
          if (error) *error = TRLoadErrorOfKind(doc, e, @"outlet", @"id '%@': %@ has no outlet named '%@' (add a property, or no-outlet=\"yes\")",
                                          ident, NSStringFromClass([owner class]), ident);
          return nil;
        }
    }

  /* Children. */
  TRBoxView *box = container ? (TRBoxView *)v
                 : ([v isKindOfClass: [TRScrollBox class]] ? [(TRScrollBox *)v contentBox]
                    : ([v isKindOfClass: [TRPopover class]] ? [(TRPopover *)v contentBox]
                       : ([v isKindOfClass: [TRPreview class]] ? [(TRPreview *)v contentBox] : nil)));
  if (box)
    {
      TRSlotList *slots = nil;   /* with <if> or <each> in it */
      for (TRMarkupElement *c in e.children) if (TRIsRegionName(c.name)) { slots = [[TRSlotList alloc] initWithView: v box: box]; break; }
      for (TRMarkupElement *c in e.children)
        {
          if (registeredElement && [c.name isEqualToString: @"fallback"]) continue;   /* the error boundary's */
          if ([c.name isEqualToString: @"menu"])
            {
              /* No view: built as it opens (TRContextMenu.m). */
              NSString *why = TRMenuProblem(c);
              if (why)
                {
                  if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"%@", why);
                  return nil;
                }
              /* Code may open it, for an owner of its own (0.22). */
              if (!TRMenuActionsAllowed(c, doc, nil, error)) return nil;
              continue;
            }
          if (TRIsRegionName(c.name))
            {
              if (![slots addRegionFor: c document: doc owner: owner error: error]) return nil;
              continue;
            }
          NSView *cv = [self tr_addChild: c toBox: box document: doc owner: owner error: error];
          if (cv == nil) return nil;
          [slots addView: cv];
        }
      if (slots) TRBindingRecordSlots(v, slots);
      if ([v isKindOfClass: [TRActionBox class]])
        for (NSView *s in [[v subviews] copy])
          {
            TRMarkupElement *se = TRSourceElement(s);
            if ([se.name isEqualToString: @"swipe-actions"])
              [(TRActionBox *)v tr_addSwipe: (TRBoxView *)s leading: [se.attributes[@"edge"] isEqualToString: @"leading"]];
          }
    }
  /* disabled: a control, or every control inside a container (like an
     HTML fieldset), after the children exist. */
  NSString *dis = a[@"disabled"];
  if (dis)
    {
      BOOL off = NO;
      if (!TRFlag(dis, @"disabled", &off))
        {
          if (error) *error = TRLoadError(doc, e, @"disabled=\"%@\": use yes or no", dis);
          return nil;
        }
      if (off) [v tr_setControlsEnabled: NO];
    }
  return v;
}

/* Builds one child into a box, last, with its hidden= and its style. */
+ (NSView *)tr_addChild:(TRMarkupElement *)c toBox:(TRBoxView *)box
               document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  NSView *cv = [self viewToAddForElement: c document: doc owner: owner error: error];
  if (cv == nil) return nil;
  [box addSubview: cv];
  NSString *h = c.attributes[@"hidden"];
  if (h)
    {
      /* HTML-style: a bare hidden (or hidden="hidden") hides too. */
      BOOL hide = NO;
      if (!TRFlag(h, @"hidden", &hide))
        {
          if (error) *error = TRLoadError(doc, c, @"hidden=\"%@\": use yes or no", h);
          return nil;
        }
      [box setHidden: hide forSubview: cv];
    }
  if (![self applyStylesOf: c toView: cv inBox: box document: doc error: error]) return nil;
  return cv;
}

/* While building, a bind-var= value that doesn't parse where a rule uses
   it is no reason for the load to fail: the element gets its style
   without them, and TRBinding.m finds out which one it was. */
+ (BOOL)applyStylesOf:(TRMarkupElement *)e toView:(NSView *)v inBox:(TRBoxView *)box
             document:(TRMarkupDocument *)doc error:(NSError **)error
{
  NSError *err = nil;
  if ([self tr_applyStylesOf: e toView: v inBox: box document: doc error: &err]) return YES;
  if (gTRPrimed > 0)
    {
      NSMapTable *bound = [doc tr_swapBoundProperties: nil];
      BOOL ok = [bound count] > 0 && [self tr_applyStylesOf: e toView: v inBox: box document: doc error: NULL];
      [doc tr_swapBoundProperties: bound];
      if (ok) { gTRPrimeFailed = YES; return YES; }
    }
  if (error) *error = err;
  return NO;
}

+ (BOOL)tr_applyStylesOf:(TRMarkupElement *)e toView:(NSView *)v inBox:(TRBoxView *)box
             document:(TRMarkupDocument *)doc error:(NSError **)error
{
  /* For -setTrellisClass:enabled:forSubview: (the cascade runs again). */
  TRSetSourceDocument(v, doc);
  /* A component's root (a role in a template, say) carries its body's
     own style, which the compiled path doesn't know: the full path. */
  TRCompiledStyle *cs = (gTRCompilingTemplate && gTRCompileTemplateStyles && ![v isKindOfClass: [TRPopover class]]
                         && objc_getAssociatedObject(v, &kTRComponentBaseStyleKey) == nil)
    ? TRCompiledStyleFor(e, doc) : nil;
  if (cs != nil)
    {
      @try
        {
          if (box == nil) [(TRBoxView *)v setStyle: cs->style];
          else [box trellisSetParsedStyle: cs->style forSubview: v];
          for (TRMatchedDeclarations *m in cs->conditionals)
            {
              if (box == nil) [(TRBoxView *)v addConditionalStyle: m.declarations when: m.condition];
              else [box addConditionalStyle: m.declarations when: m.condition forSubview: v];
              TRTrackStatesForCondition(v, m.condition);
            }
        }
      @catch (NSException *ex)
        {
          if (error) *error = TRLoadError(doc, e, @"%@", [ex reason]);
          return NO;
        }
      return YES;
    }
  if ([v isKindOfClass: [TRPreview class]])
    {
      /* Its own styles go to its content (a column: padding, gap); it
         takes no space where it's written. */
      NSMutableArray *ps = [NSMutableArray arrayWithObject: @"flex-direction: column; padding: 16px; gap: 12px"];
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        if (m.condition == nil) [ps addObject: m.declarations];
      [[(TRPreview *)v contentBox] setStyleDeclarations: [ps componentsJoinedByString: @"; "]];
      if (box) [box setStyleDeclarations: @"display: none" forSubview: v];
      return YES;
    }
  if ([v isKindOfClass: [TRWindowHeader class]] || [v isKindOfClass: [TRToast class]] || [v isKindOfClass: [TRDialog class]])
    {
      /* It takes no space where it's written: it shows over the window. */
      if (box) [box setStyleDeclarations: @"display: none" forSubview: v];
      return YES;
    }
  if ([v isKindOfClass: [TRPopover class]])
    {
      NSMutableArray *ps = [NSMutableArray arrayWithObject: @"flex-direction: column"];   /* rows stack */
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        if (m.condition == nil) [ps addObject: m.declarations];
      @try
        {
          [[(TRPopover *)v contentBox] setStyleDeclarations: [ps componentsJoinedByString: @"; "]];
          if (box) [box setStyleDeclarations: @"display: none" forSubview: v];
        }
      @catch (NSException *ex)
        {
          if (error) *error = TRLoadError(doc, e, @"%@", [ex reason]);
          return NO;
        }
      return YES;
    }
  NSMutableArray *base = [NSMutableArray array];
  /* A component's body root keeps its own style under the use site's. */
  NSString *componentBase = objc_getAssociatedObject(v, &kTRComponentBaseStyleKey);
  if ([componentBase length]) [base addObject: componentBase];
  NSArray *matched = [doc declarationsForElement: e];
  for (TRMatchedDeclarations *m in matched)
    if (m.condition == nil) [base addObject: m.declarations];
  @try
    {
      NSString *joined = [base componentsJoinedByString: @"; "];
      if (box == nil)
        [(TRBoxView *)v setStyleDeclarations: joined];
      else
        [box setStyleDeclarations: joined forSubview: v];
      for (TRMatchedDeclarations *m in matched)
        {
          if (m.condition == nil) continue;
          if (box == nil) [(TRBoxView *)v addConditionalStyle: m.declarations when: m.condition];
          else [box addConditionalStyle: m.declarations when: m.condition forSubview: v];
          TRTrackStatesForCondition(v, m.condition);
        }
    }
  @catch (NSException *ex)
    {
      if (error) *error = TRLoadError(doc, e, @"%@", [ex reason]);
      return NO;
    }
  return YES;
}

/* A role's new look (*fresh, built from its pack for other props) with *v's
   own element over it: its style=, and the document's rules for it, which
   go over the pack's at load too. *look is the fresh root's style. The new
   look also becomes what a later class change starts from. */
TRStyle *TRStyleWithOwnRules(NSView *v, NSView *fresh, TRStyle *look)
{
  objc_setAssociatedObject(v, &kTRComponentBaseStyleKey, objc_getAssociatedObject(fresh, &kTRComponentBaseStyleKey), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRMarkupElement *e = TRSourceElement(v);
  TRMarkupDocument *doc = TRSourceDocument(v);
  if (e == nil || doc == nil) return look;
  TRStyle *st = nil;
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    {
      if (m.condition != nil) continue;   /* the node keeps its conditions */
      if (st == nil) st = [look copy];
      [st applyDeclarations: m.declarations error: NULL];
    }
  return st ?: look;
}

/* A box loaded from a file is watched while hot reload is on. */
static void TRWatchLoadedFile(TRBoxView *box, NSString *path, id owner, TRLoadOptions *options)
{
#ifndef TR_NO_HOT_RELOAD
  if (box != nil && TRHotReloadOn())
    {
      if (gWatched == nil) gWatched = [NSMutableArray array];
      TRHotReloadEntry *en = [TRHotReloadEntry new];
      en->path = [path copy];
      en->contents = [NSData dataWithContentsOfFile: path];
      en->owner = owner;
      en->box = box;
      en->options = options;
      [gWatched addObject: en];
      [TRLoader setHotReloadEnabled: YES];   /* starts the timer */
    }
#else
  (void)box; (void)path; (void)owner; (void)options;
#endif
}

+ (TRBoxView *)loadFile:(NSString *)path owner:(id)owner error:(NSError **)error
{
  return [self loadFile: path owner: owner options: nil error: error];
}

+ (TRBoxView *)loadFile:(NSString *)path owner:(id)owner options:(TRLoadOptions *)options error:(NSError **)error
{
  TR_TRACE_BEGIN("Parse", trace);
  TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: path error: error];
  TR_TRACE_END("Parse", trace);
  if (doc == nil) return nil;
  TRBoxView *box = [self loadDocument: doc owner: owner options: options error: error];
  TRWatchLoadedFile(box, path, owner, options);
  return box;
}

/* The path an <image src=> refers to, relative to the document. */
static NSString *TRImagePath(TRMarkupDocument *doc, NSString *src)
{
  if ([src isAbsolutePath]) return src;
  return [[doc.name stringByDeletingLastPathComponent] stringByAppendingPathComponent: src];
}

+ (void)loadFile:(NSString *)path owner:(id)owner
 completionHandler:(void (^)(TRBoxView *box, NSError *error))handler
{
  TRCheckMainThreadEntry("+[TRLoader loadFile:owner:completionHandler:]");
  NSString *p = [path copy];
  void (^done)(TRBoxView *, NSError *) = [handler copy];
  dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
    /* Off the main thread: read and parse the file, decode its images
       (bitmap reps are plain data; NSImages are made on the main thread). */
    NSError *err = nil;
    TRMarkupDocument *doc;
    NSMutableDictionary *reps = [NSMutableDictionary dictionary];
    @autoreleasepool
      {
        TR_TRACE_BEGIN("Parse", trace);
        doc = [TRMarkupDocument documentWithContentsOfFile: p error: &err];
        TR_TRACE_END("Parse", trace);
        for (TRMarkupElement *e in doc ? [doc allElements] : @[])
          {
            NSString *src = [e.name isEqualToString: @"image"] ? e.attributes[@"src"] : nil;
            if (src == nil || TRImageSourceIsAddress(src)) continue;   /* TRAsyncImage.m loads those */
            NSString *ip = TRImagePath(doc, src);
            if (reps[ip] != nil) continue;
            NSData *d = [NSData dataWithContentsOfFile: ip];
            NSArray *r = d ? [NSBitmapImageRep imageRepsWithData: d] : nil;
            if ([r count]) reps[ip] = r;
          }
      }
    dispatch_async(dispatch_get_main_queue(), ^{
      TRBoxView *box = nil;
      NSError *e2 = err;
      if (doc != nil)
        {
          NSDictionary *saved = gTRPreloadedImageReps;
          gTRPreloadedImageReps = reps;
          box = [TRLoader loadDocument: doc owner: owner error: &e2];
          gTRPreloadedImageReps = saved;
          TRWatchLoadedFile(box, p, owner, nil);
        }
      if (done) done(box, box ? nil : e2);
    });
  });
}

#ifndef TR_NO_HOT_RELOAD
+ (void)setHotReloadEnabled:(BOOL)enabled
{
  gHotReload = enabled ? 1 : 0;
  if (enabled && gReloadTimer == nil)
    {
      gReloadTimer = [NSTimer timerWithTimeInterval: 0.5 target: self
                                           selector: @selector(_hotReloadTick:)
                                           userInfo: nil repeats: YES];
      [[NSRunLoop currentRunLoop] addTimer: gReloadTimer forMode: NSDefaultRunLoopMode];
      [[NSRunLoop currentRunLoop] addTimer: gReloadTimer forMode: NSModalPanelRunLoopMode];
      [[NSRunLoop currentRunLoop] addTimer: gReloadTimer forMode: NSEventTrackingRunLoopMode];
    }
  else if (!enabled)
    {
      [gReloadTimer invalidate];
      gReloadTimer = nil;
    }
}

+ (BOOL)hotReloadEnabled { return TRHotReloadOn(); }

+ (void)_hotReloadTick:(NSTimer *)timer
{
  (void)timer;
  [self reloadChangedFiles];
}

+ (NSUInteger)reloadChangedFiles
{
  if (!TRHotReloadOn() || gWatched == nil) return 0;
  NSUInteger n = 0;
  for (TRHotReloadEntry *en in [gWatched copy])
    {
      TRBoxView *old = en->box;
      if (old == nil) { [gWatched removeObjectIdenticalTo: en]; continue; }
      NSData *now = [NSData dataWithContentsOfFile: en->path];
      if (now == nil || [now isEqualToData: en->contents]) continue;
      en->contents = now;
      NSView *sv = [old superview];
      if ([sv isKindOfClass: [TRBoxView class]])
        {
          fprintf(stderr, "trellis hot reload: %s: can't replace a box nested in another Trellis box\n",
                  [en->path UTF8String]);
          continue;
        }
      NSError *err = nil;
      id owner = en->owner;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: en->path error: &err];
      TRBoxView *box = doc ? [self loadDocument: doc owner: owner options: en->options error: &err] : nil;
      if (box == nil)
        {
          fprintf(stderr, "trellis hot reload: %s (keeping the old layout)\n", [[err localizedDescription] UTF8String]);
          continue;
        }
      NSWindow *win = [old window];
      if (win != nil && [win contentView] == old)
        [win setContentView: box];
      else if (sv != nil)
        {
          [box setFrame: [old frame]];
          [box setAutoresizingMask: [old autoresizingMask]];
          [sv replaceSubview: old with: box];
        }
      else
        [box setFrame: [old frame]];
      [box layoutTrellis];
      en->box = box;
      if ([owner respondsToSelector: @selector(trellisDidReload:)]) [owner trellisDidReload: box];
      [[NSNotificationCenter defaultCenter] postNotificationName: TRLoaderDidReloadNotification
                                                          object: box
                                                        userInfo: @{@"oldBox": old, @"path": en->path}];
      n++;
    }
  return n;
}
#else
+ (void)setHotReloadEnabled:(BOOL)enabled { (void)enabled; }
+ (BOOL)hotReloadEnabled { return NO; }
+ (NSUInteger)reloadChangedFiles { return 0; }
#endif

/* The built-in tokens' metrics from the running theme (fonts, control
   and field heights, scroller width), refreshed at each load. */
static NSString *TRPxString(CGFloat v)
{
  return [NSString stringWithFormat: @"%gpx", round(v * 2) / 2];
}

/* Measured once per theme, not per load (cardtable: 4.5% of opening 300
   cards measured a theme button each time): redone when what they depend
   on changes, or when a pack is registered (TRForgetThemeTokens). */
static NSString *gTRThemeTokensKey;
void TRForgetThemeTokens(void) { gTRThemeTokensKey = nil; }

static NSString *TRThemeTokensKey(void)
{
  NSString *pack = [[NSUserDefaults standardUserDefaults] stringForKey: @"TrellisRolePack"] ?: @"";
#ifdef GNUSTEP
  return [NSString stringWithFormat: @"%@|%@|%g|%g|%g", [TRRolePack activeThemeName], pack,
                   [NSFont systemFontSize], [NSFont smallSystemFontSize], [NSFont labelFontSize]];
#else
  NSAppearance *ap = [NSApp effectiveAppearance] ?: [NSAppearance currentAppearance];
  return [NSString stringWithFormat: @"%@|%@|%g|%g|%g|%@|%ld", [TRRolePack activeThemeName], pack,
                   [NSFont systemFontSize], [NSFont smallSystemFontSize], [NSFont labelFontSize],
                   [ap name] ?: @"", (long)[NSScroller preferredScrollerStyle]];
#endif
}

/* The theme's tokens as last set here, and what the app had set over
   them: its own names, and --tr- ones it gave another value. */
static NSDictionary *gTRThemeTokensSet, *gTRAppTokens;

/* What the app has set with +setBuiltinCustomProperties:. It may have
   started from a copy of what was there, so a value that is Trellis's
   (the last theme's, or the default) isn't the app's. */
static NSDictionary *TRAppTokensNow(NSDictionary *defaults)
{
  NSDictionary *now = [TRMarkupDocument builtinCustomProperties];
  NSMutableDictionary *app = [NSMutableDictionary dictionary];
  for (NSString *k in now)
    {
      NSString *v = now[k];
      if ([v isEqual: gTRAppTokens[k]] || (![v isEqual: gTRThemeTokensSet[k]] && ![v isEqual: defaults[k]])) app[k] = v;
    }
  return app;
}

/* What the app chose itself, over a theme's tokens wherever both are read
   (a <textarea>'s links, --tr-link-decoration), as builtinCustomProperties
   already has it for a <label>'s var(--tr-link). */
NSDictionary *TRAppCustomProperties(void)
{
  return TRAppTokensNow([TRMarkupDocument defaultBuiltinCustomProperties]);
}

void TRUpdateThemeTokens(void)
{
  NSString *key = TRThemeTokensKey();
  if (gTRThemeTokensKey != nil && [key isEqualToString: gTRThemeTokensKey]) return;
  gTRThemeTokensKey = key;
  NSMutableDictionary *t = [[TRMarkupDocument defaultBuiltinCustomProperties] mutableCopy];
  NSDictionary *app = TRAppTokensNow(t);   /* before a pack loads: that sets them for a while */
  t[@"--tr-font-size"] = TRPxString([NSFont systemFontSize]);
  t[@"--tr-small-font-size"] = TRPxString([NSFont smallSystemFontSize]);
  t[@"--tr-label-font-size"] = TRPxString([NSFont labelFontSize]);
  t[@"--tr-title-font-size"] = TRPxString(round([NSFont systemFontSize] * 1.3));
  NSButton *b = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)];
  [b setBezelStyle: NSBezelStyleRounded];
  [b setTitle: @"Ag"];
  t[@"--tr-control-height"] = TRPxString(ceil(TRCellSize([b cell]).height));
  NSTextField *f = [[NSTextField alloc] initWithFrame: NSMakeRect(0, 0, 80, 20)];
  [f setStringValue: @"Ag"];
  t[@"--tr-field-height"] = TRPxString(ceil(TRCellSize([f cell]).height));
  CGFloat sw = 15;
#ifdef GNUSTEP
  sw = [NSScroller scrollerWidth];
#else
  sw = [NSScroller scrollerWidthForControlSize: NSControlSizeRegular scrollerStyle: [NSScroller preferredScrollerStyle]];
#endif
  t[@"--tr-scroller-width"] = TRPxString(sw);
  /* The active theme's role packs may set token values (radius, spacing). */
  NSDictionary *packTokens = [TRRolePack themeTokensForActiveTheme];
  [t addEntriesFromDictionary: packTokens];
  /* Before the tokens (whose change drops the cached cascades): @layer
     defaults yields to the new pack's tokens. */
  [TRMarkupDocument setThemeTokenNames: [NSSet setWithArray: [packTokens allKeys]]];
  gTRThemeTokensSet = [t copy];
  [TRMarkupDocument tr_setThemeTokens: gTRThemeTokensSet];
  [t addEntriesFromDictionary: app];
  gTRAppTokens = app;
  [TRMarkupDocument setBuiltinCustomProperties: t];
}

+ (void)applyPendingBindings
{
  NSAssert([NSThread isMainThread], @"applyPendingBindings is for the main thread");
  TRBindingFlush();
}

+ (TRBoxView *)loadDocument:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  return [self loadDocument: doc owner: owner options: nil error: error];
}

+ (TRBoxView *)loadDocument:(TRMarkupDocument *)doc owner:(id)owner options:(TRLoadOptions *)options
                      error:(NSError **)error
{
  TR_TRACE_BEGIN("Load", trace);
  if (options == nil || !options->_componentBody) doc = [doc tr_documentForLoad];
  /* Template copies made later (a <virtual>'s rows) use these options. */
  /* None to keep and none kept: nothing to set. Setting nil has libobjc2
     make a class for the document all the same, 6.7 KB. */
  if (options != nil || objc_getAssociatedObject(doc, &kTRDocumentOptionsKey) != nil)
    objc_setAssociatedObject(doc, &kTRDocumentOptionsKey, options, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  __block NSError *err = nil;
  BOOL outerFailed = gTRPrimeFailed;
  gTRPrimeFailed = NO;
  NSMutableArray *outerBindings = TRBindingBeginLoad();
  TRBoxView *box = nil;
  @try
    {
      gTRPrimed++;
      if (options.dataContext != nil && !options->_componentBody) TRBindingPrime(doc.root ? @[ doc.root ] : @[], doc, options.dataContext);
      box = TRWithLoadOptions(options, ^id {
        NSError *e = nil;
        TRBoxView *b = [self buildDocument: doc owner: owner error: &e];
        if (b != nil && ![self tr_placeFormActionsIn: b document: doc error: &e]) b = nil;
        err = e;
        return b;
      });
    }
  @finally
    {
      gTRPrimed--;
      NSArray *bound = TRBindingEndLoad(outerBindings);
      if (box != nil && options.dataContext != nil)
        TRBindingActivate(bound, options.dataContext, options.registry, owner, YES);
      else if (box != nil)
        TRBindingActivateSlots(bound);   /* <if test="!x"> and <else> show without data */
      if (box != nil && options.interactionObserver != nil && !options->_componentBody)
        TRTelemetryStart(box, options.interactionObserver, options.documentIdentifier ?: [doc name]);
      gTRPrimeFailed = outerFailed;
    }
  if (box == nil && error) *error = err;
#ifdef GNUSTEP
  if (box != nil && !(options != nil && options->_componentBody)) [box tr_setReturnDocument: YES];
#endif
  TR_TRACE_END("Load", trace);
  return box;
}

/* What an error boundary shows for an element that failed: its use
   site's <fallback> child (built by the using document), or a one-line
   placeholder. */
+ (NSView *)fallbackForElement:(TRMarkupElement *)e document:(TRMarkupDocument *)doc owner:(id)owner
                         error:(NSError **)error
{
  TRBoxView *box = [TRBoxView boxWithStyle: @"flex-direction: column"];
  [box setIdentifier: [e identifier] ? [NSString stringWithString: [e identifier]] : @""];
  TRMarkupElement *fb = nil;
  for (TRMarkupElement *c in e.children)
    if ([c.name isEqualToString: @"fallback"]) { fb = c; break; }
  if (fb != nil)
    {
      for (TRMarkupElement *c in fb.children)
        {
          NSView *cv = [self viewToAddForElement: c document: doc owner: owner error: error];
          if (cv == nil) return nil;
          [box addSubview: cv];
          if (![self applyStylesOf: c toView: cv inBox: box document: doc error: error]) return nil;
        }
      if ([fb.children count] == 0 && [fb.text length])
        [box addSubview: TRMakeLabel(fb.text, YES) style: @""];
    }
  else
    {
      NSTextField *t = TRMakeLabel([NSString stringWithFormat: @"<%@> couldn't be shown", e.name], YES);
      [t setTextColor: [NSColor disabledControlTextColor]];
      [box addSubview: t style: @""];
    }
  objc_setAssociatedObject(box, &kTRErrorBoundaryKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return box;
}

void TRStyleHeaderButton(NSButton *hb, NSString *hk, BOOL tip, TRBoxView *box, TRMarkupDocument *doc, TRMarkupElement *e)
{
  NSString *pos = TRKindDirective(@"header-button", hk, @"image-position");
  if ([hb image] != nil && pos)
    {
      if ([pos isEqualToString: @"above"]) [hb setImagePosition: NSImageAbove];
      else if ([pos isEqualToString: @"left"]) [hb setImagePosition: NSImageLeft];
      else if ([pos isEqualToString: @"only"])
        {
          /* Icon-only (GNOME's flat header buttons): the label becomes the tooltip. */
          [hb setImagePosition: NSImageOnly];
          if (tip && hb.tr_toolTip == nil && [[hb title] length]) hb.tr_toolTip = [hb title];
        }
    }
  NSString *hbord = TRKindDirective(@"header-button", hk, @"bordered");
  if (hbord && !TRYes(hbord)) [hb setBordered: NO];
  NSString *hcss = TRKindCSS(@"header-button", hk);
  if ([hcss length]) [box setStyleDeclarations: TRResolveVars(hcss, doc, e) forSubview: hb];
}

/* <window-header title= subtitle=>: buttons and one search field, each
   built (outlets, actions, styles) in a box of its own, for the window's
   toolbar (TRWindowHeader.h). */
+ (NSView *)windowHeaderForElement:(TRMarkupElement *)e document:(TRMarkupDocument *)doc
                             owner:(id)owner error:(NSError **)error
{
  NSDictionary *a = e.attributes;
  for (NSString *attr in e.attributeOrder)
    if (![TRCommonElementAttributes() containsObject: attr] && !TRIsThemeSpecificAttribute(attr)
        && ![attr isEqualToString: @"title"] && ![attr isEqualToString: @"subtitle"] && ![attr isEqualToString: @"keep-row"])
      {
        if (error) *error = TRLoadErrorOfKind(doc, e, @"prop", @"<window-header>: unknown prop \"%@\" (props: keep-row, subtitle, title)", attr);
        return nil;
      }
  TRMarkupElement *first = nil;
  for (TRMarkupElement *x in [doc allElements])
    if ([x.name isEqualToString: @"window-header"]) { first = x; break; }
  if (first != e)
    {
      if (error) *error = TRLoadErrorOfKind(doc, e, @"element", @"a window has one <window-header> (the first is at line %lu)",
                                            (unsigned long)first.line);
      return nil;
    }
  TRWindowHeader *h = [[TRWindowHeader alloc] initWithFrame: NSZeroRect];
  /* As the boxes lay out: dir= on it or an ancestor, else the app's. */
  {
    int d = TRExplicitDirection(e);
    h.rightToLeft = d ? d > 0 : [NSApp respondsToSelector: @selector(userInterfaceLayoutDirection)]
                                && [(id)NSApp userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
  }
  if ([[TRRolePack headerTitlePlacementForActiveTheme] isEqualToString: @"header"])
    {
      /* The title and subtitle in the header's own row (WinUI: the page
         title at the start of the command bar), styled by the pack. */
      NSString *boxCSS = TRKindCSS(@"header-title", @"default") ?: @"flex-direction: row; align-items: baseline; gap: var(--tr-space-m)";
      NSString *titleCSS = TRKindCSS(@"header-title-label", @"default") ?: @"font-size: var(--tr-title-font-size); font-weight: bold";
      NSString *subCSS = TRKindCSS(@"header-subtitle-label", @"default") ?: @"font-size: var(--tr-small-font-size); color: var(--tr-muted)";
      TRBoxView *tb = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
      [tb setStyleDeclarations: TRResolveVars(boxCSS, doc, e)];
      NSTextField *tl = TRMakeLabel(@"", NO), *sl = TRMakeLabel(@"", NO);
      [tl setIdentifier: @"tr-header-title"];
      [sl setIdentifier: @"tr-header-subtitle"];
      [tb addSubview: tl style: TRResolveVars(titleCSS, doc, e)];
      [tb addSubview: sl style: TRResolveVars(subCSS, doc, e)];
      h.titleItem = tb;
      [h addItem: tb kind: @"title" slot: nil];
    }
  h.title = a[@"title"];
  h.subtitle = a[@"subtitle"];
#ifdef GNUSTEP
  if (TRYes(a[@"keep-row"]))
    {
      /* Wrapped as the items below, so that an empty row is as tall as
         one with a button in it, in every theme and pack. */
      TRMarkupDocument *sd = [TRMarkupDocument documentWithString: @"<row><button no-outlet=\"yes\">X</button></row>" name: @"keep-row" error: NULL];
      TRMarkupElement *sb = [sd.root.children firstObject];
      NSView *sv = sb ? [self viewToAddForElement: sb document: sd owner: nil error: NULL] : nil;
      if (sv != nil)
        {
          TRBoxView *wrap = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
          [wrap setStyleDeclarations: @"flex-direction: row; align-items: center"];
          [wrap addSubview: sv];
          if ([self applyStylesOf: sb toView: sv inBox: wrap document: sd error: NULL]) h.rowSample = wrap;
        }
      h.keepsRow = YES;
    }
#endif
  BOOL search = NO;
  for (TRMarkupElement *c in e.children)
    {
      BOOL isSearch = [c.name isEqualToString: @"field"] && [c.attributes[@"kind"] isEqualToString: @"search"];
      /* View switchers (any number: Mine/Everyone and Table/List,
         aimanager-next) sit in the header bar, by the search. */
      BOOL isSwitcher = [c.name isEqualToString: @"view-switcher"];
      if (!([c.name isEqualToString: @"button"] || isSearch || isSwitcher))
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"element",
                                                @"<window-header> holds <button>s, <view-switcher>s and one <field kind=\"search\">, not <%@>", c.name);
          return nil;
        }
      if (isSearch && search)
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"element", @"<window-header> has one search field");
          return nil;
        }
      search |= isSearch;
      NSView *cv = [self viewToAddForElement: c document: doc owner: owner error: error];
      if (cv == nil) return nil;
      TRBoxView *wrap = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
      [wrap setStyleDeclarations: @"flex-direction: row; align-items: center"];
      [wrap addSubview: cv];
      if (![self applyStylesOf: c toView: cv inBox: wrap document: doc error: error]) return nil;
      NSString *hsMode = isSearch ? [TRRolePack headerSearchForActiveTheme] : nil;
      BOOL hsAuto = [hsMode isEqualToString: @"auto"] && [c.attributes[@"slot"] isEqualToString: @"center"];
      if (isSearch && ([hsMode isEqualToString: @"button"] || hsAuto))
        {
          /* A search button in the field's place; the field (still the
             app's outlet, same action and bindings) opens under it. */
          h.searchFieldItem = wrap;
          NSButton *sb = [[NSButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 28)];
          [sb setTitle: @"Search"];
          NSImage *img = TRIconImage(@"search", 16, NO);
          if (img) { [sb setImage: img]; [sb setImagePosition: NSImageOnly]; }
          sb.tr_toolTip = @"Search";
          [sb setBezelStyle: NSBezelStyleRounded];
          [sb setIdentifier: @"tr-header-search-button"];
          NSString *hcss = TRKindCSS(@"header-button", @"secondary");
          NSString *hbord = TRKindDirective(@"header-button", @"secondary", @"bordered");
          if (hbord && !TRYes(hbord)) [sb setBordered: NO];
          TRBoxView *bw = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 40, 30)];
          [bw setStyleDeclarations: @"flex-direction: row; align-items: center"];
          [bw addSubview: sb];
          /* A pack can style the folded search button on its own (since
             0.14.2; cromatic-theme): <kind element="header-button"
             name="search">, over the header-button look. */
          NSString *scss = TRKindCSS(@"header-button", @"search");
          NSString *sbord = TRKindDirective(@"header-button", @"search", @"bordered");
          if (sbord) [sb setBordered: TRYes(sbord)];
          NSString *both = [hcss length] && [scss length] ? [NSString stringWithFormat: @"%@;%@", hcss, scss] : ([scss length] ? scss : hcss);
          if ([both length]) [bw setStyleDeclarations: TRResolveVars(both, doc, c) forSubview: sb];
          [sb tr_setAccessibilityLabel: @"Search"];
          [h addItem: bw kind: @"search-button" slot: c.attributes[@"slot"]];
          if (!hsAuto) continue;
          /* auto: the field is an item too; the header bar shows whichever fits. */
          h.searchAuto = YES;
          [h addItem: wrap kind: @"search" slot: c.attributes[@"slot"]];
          continue;
        }
      if ([cv isKindOfClass: [NSButton class]])
        {
          /* The pack's header-button kind: a command-bar look (WinUI's
             AppBarButton, icon over label), set up and measured here. */
          TRStyleHeaderButton((NSButton *)cv, c.attributes[@"kind"] ?: @"secondary", c.attributes[@"bind-tooltip"] == nil, wrap, doc, c);
        }
      NSString *slot = c.attributes[@"slot"];
      if (slot && ![@[ @"title", @"start", @"center", @"end" ] containsObject: slot])
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"prop", @"slot=\"%@\" in <window-header>: use title, start, center or end", slot);
          return nil;
        }
      /* An icon-only More menu with no name of the author's (title,
         a11y-label, tooltip): "More", its accessible name and tooltip,
         as the action bar's own More segment. */
      if ([c.attributes[@"icon"] isEqualToString: @"more"] && [cv isKindOfClass: [NSPopUpButton class]]
          && [[cv tr_accessibilityLabel] length] == 0 && [[cv toolTip] length] == 0 && [c.attributes[@"title"] length] == 0
          && ([(NSPopUpButton *)cv numberOfItems] == 0 || [[[(NSPopUpButton *)cv itemAtIndex: 0] title] length] == 0))
        {
          NSString *more = TRHeaderMoreName();
          [cv tr_setAccessibilityLabel: more];
          [cv setToolTip: more];
        }
      [h addItem: wrap kind: isSearch ? @"search" : isSwitcher ? @"view-switcher" : (c.attributes[@"kind"] ?: @"secondary") slot: slot];
    }
  return h;
}

/* form-actions-placement="header": each <form-actions>'s buttons join
   the document's <window-header> (by kind, so the header order places
   them), and the form-actions row goes; without a header they stay. */
+ (BOOL)tr_placeFormActionsIn:(TRBoxView *)root document:(TRMarkupDocument *)doc error:(NSError **)error
{
  if (![[TRRolePack formActionsPlacementForActiveTheme] isEqualToString: @"header"]) return YES;
  TRWindowHeader *h = (TRWindowHeader *)[[self tr_allViewsOfClass: [TRWindowHeader class] in: root] firstObject];
  if (h == nil) return YES;
  for (TRBoxView *fa in [self tr_allViewsOfClass: [TRBoxView class] in: root])
    {
      NSArray *pairs = objc_getAssociatedObject(fa, &kTRFormActionsKey);
      if ([pairs count] == 0) continue;
      for (NSArray *p in pairs)
        {
          NSView *bv = p[0];
          TRMarkupElement *c = p[1];
          [bv removeFromSuperview];
          TRBoxView *wrap = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 100, 30)];
          [wrap setStyleDeclarations: @"flex-direction: row; align-items: center"];
          [wrap addSubview: bv];
          if (![self applyStylesOf: c toView: bv inBox: wrap document: doc error: error]) return NO;
          [h addItem: wrap kind: c.attributes[@"kind"] ?: @"secondary" slot: nil];
        }
      objc_setAssociatedObject(fa, &kTRFormActionsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      if ([[fa superview] isKindOfClass: [TRBoxView class]]) [(TRBoxView *)[fa superview] setHidden: YES forSubview: fa];
      else [fa setHidden: YES];
    }
  return YES;
}

+ (NSArray *)tr_allViewsOfClass:(Class)cls in:(NSView *)v
{
  NSMutableArray *out = [NSMutableArray array];
  if ([v isKindOfClass: cls]) [out addObject: v];
  for (NSView *s in [v subviews]) [out addObjectsFromArray: [self tr_allViewsOfClass: cls in: s]];
  return out;
}

+ (NSArray *)tr_allButtonsIn:(NSView *)v
{
  NSMutableArray *out = [NSMutableArray array];
  if ([v isKindOfClass: [NSButton class]]) [out addObject: v];
  for (NSView *s in [v subviews]) [out addObjectsFromArray: [self tr_allButtonsIn: s]];
  return out;
}

/* <dialog>: the pack's dialog built with every child in its slot; the
   buttons move to its actions row, in the pack's order, styled there. */
+ (NSView *)dialogFromContent:(TRBoxView *)content element:(TRMarkupElement *)e
                     document:(TRMarkupDocument *)doc error:(NSError **)error
{
  NSMutableArray *buttonEls = [NSMutableArray array];
  NSUInteger others = 0;
  for (TRMarkupElement *c in e.children)
    {
      if ([c.name isEqualToString: @"button"]) [buttonEls addObject: c];
      else if (++others > 1)
        {
          if (error) *error = TRLoadErrorOfKind(doc, c, @"element", @"<dialog> holds one content element (a field, textarea, tokens or box) and <button>s");
          return nil;
        }
    }
  TRBoxView *actions = (TRBoxView *)[TRLoader viewWithIdentifier: @"tr-dialog-actions" inView: content];
  TRBoxView *slot = (TRBoxView *)[TRLoader viewWithIdentifier: @"trslot-" inView: content];
  if (![actions isKindOfClass: [TRBoxView class]] || ![slot isKindOfClass: [TRBoxView class]])
    {
      if (error) *error = TRLoadError(doc, e, @"<dialog>: the theme's role pack has no row with id \"tr-dialog-actions\" and slot");
      return nil;
    }
  /* The slot's subviews are the children in order. */
  NSArray *built = [slot subviews];
  NSMutableArray *pairs = [NSMutableArray array];
  NSUInteger k = 0;
  for (TRMarkupElement *c in e.children)
    {
      if (k >= [built count]) break;
      NSView *cv = built[k++];
      if ([c.name isEqualToString: @"button"]) [pairs addObject: @[ c, cv ]];
    }
  NSArray *order = [TRRolePack dialogOrderForActiveTheme];
  /* Stable: by the order's kinds, markup order within a kind; kinds it
     doesn't name last. */
  NSMutableArray *sorted = [NSMutableArray array];
  for (NSString *kind in order)
    for (NSArray *p in pairs)
      if ([(((TRMarkupElement *)p[0]).attributes[@"kind"] ?: @"secondary") isEqualToString: kind]) [sorted addObject: p];
  for (NSArray *p in pairs)
    if (![sorted containsObject: p]) [sorted addObject: p];
  pairs = sorted;
  NSMutableArray *buttons = [NSMutableArray array], *kinds = [NSMutableArray array];
  /* The pack's rules see the buttons in its actions row, in this order
     (.adw-dialog-actions > button, :last-child is the last shown). */
  TRMarkupDocument *packDoc = objc_getAssociatedObject(content, &kTRComponentDocKey);
  TRMarkupElement *actionsEl = nil;
  for (TRMarkupElement *pe in [packDoc allElements])
    if ([[pe identifier] isEqualToString: @"tr-dialog-actions"]) { actionsEl = pe; break; }
  NSMutableArray *buttonOrder = [NSMutableArray array];
  for (NSArray *p in pairs) [buttonOrder addObject: p[0]];
  for (NSArray *p in pairs)
    {
      TRMarkupElement *c = p[0];
      NSView *bv = p[1];
      [bv removeFromSuperview];
      [actions addSubview: bv];
      objc_setAssociatedObject(bv, &kTRComponentBaseStyleKey, TRPackDeclarationsFor(packDoc, actionsEl, buttonOrder, c),
                               OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      if (![self applyStylesOf: c toView: bv inBox: actions document: doc error: error]) return nil;
      [buttons addObject: bv];
      [kinds addObject: c.attributes[@"kind"] ?: @"secondary"];
    }
  return [[TRDialog alloc] initWithContent: content buttons: buttons kinds: kinds];
}

/* A component used in a document: its body expanded with the props,
   loaded with the library's styles, and the use site's children put in
   its slots (built and styled by the using document). */
+ (NSView *)viewForComponentElement:(TRMarkupElement *)e props:(NSDictionary *)props
                           registry:(TRElementRegistry *)registry
                           document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  NSString *n = e.name;
  if (gTRComponentDepth >= 16)
    {
      if (error) *error = TRLoadError(doc, e, @"<%@>: components nest more than 16 deep (a component uses itself?)", n);
      return nil;
    }
  NSArray *slots = [registry slotNamesForComponent: n];
  NSMutableDictionary *fill = [NSMutableDictionary dictionary];   /* slot -> children */
  for (TRMarkupElement *c in e.children)
    {
      if ([c.name isEqualToString: @"fallback"]) continue;   /* the error boundary's */
      NSString *sn = c.attributes[@"slot"] ?: @"";
      if (![slots containsObject: sn])
        {
          if (error)
            *error = TRLoadErrorOfKind(doc, c, @"element", @"<%@ slot=\"%@\">: <%@> has no %@ (slots: %@)", c.name, sn, n,
                                       [sn length] ? [NSString stringWithFormat: @"slot \"%@\"", sn] : @"unnamed slot",
                                       [slots count] ? [slots componentsJoinedByString: @", "] : @"none");
          return nil;
        }
      if (fill[sn] == nil) fill[sn] = [NSMutableArray array];
      [fill[sn] addObject: c];
    }
  /* The body parsed once per component, copied per use with the props
     in (a list's rows parsed it once each). */
  NSError *err = nil;
  TRMarkupDocument *fdoc = [registry tr_documentForComponent: n props: props error: &err];
  /* Used in another body's slot: the root matches selectors from there
     (.tr-group-body .tr-list-row, :first-child among the slot's rows). */
  if (fdoc != nil && gTRPendingHostUse == e)
    [fdoc.root setHostParent: gTRPendingHostParent siblings: gTRPendingHostSiblings use: e];
  gTRPendingHostUse = nil;
  TRBoxView *box = nil;
  if (fdoc != nil)
    {
      TRLoadOptions *inner = [TRLoadOptions new];
      inner.registry = registry;          /* components may use components */
      inner.loadsRemoteImages = gTRLoadOptions.loadsRemoteImages;
      inner.allowedActions = gTRLoadOptions.allowedActions;   /* the document's action allow-list holds inside */
      TRComponentDataContext *dc = [TRComponentDataContext new];
      dc->props = props;
      TRContextProvider provider = [registry contextProviderForComponent: n];
      if (provider)
        {
          TRElementContext *ctx = [[TRElementContext alloc] initWithProps: props name: n identifier: [e identifier]
                                                                     owner: [gTRLoadOptions trellisInspecting] ? nil : owner
                                                                inspecting: [gTRLoadOptions trellisInspecting] line: e.line];
          dc->provided = provider(ctx);
        }
      dc->state = [registry tr_newStateForComponent: n props: props error: &err];
      inner.dataContext = dc;
      inner.interactionObserver = gTRLoadOptions.interactionObserver;   /* actions inside report to the document */
      inner->_componentBody = YES;        /* the library is trusted: no allow-list inside */
      if ([gTRLoadOptions trellisInspecting]) [inner setTrellisInspecting: YES];
      gTRComponentDepth++;
      if (err == nil) box = [TRLoader loadDocument: fdoc owner: owner options: inner error: &err];   /* else a state's default */
      gTRComponentDepth--;
    }
  if (box == nil)
    {
      if (error) *error = TRLoadError(doc, e, @"<%@>: %@", n, [err localizedDescription] ?: @"the component doesn't build");
      return nil;
    }
  /* The body root's own declarations, kept under the use site's. */
  NSMutableArray *rootDecl = [NSMutableArray array];
  for (TRMatchedDeclarations *m in [fdoc declarationsForElement: fdoc.root])
    if (m.condition == nil) [rootDecl addObject: m.declarations];
  objc_setAssociatedObject(box, &kTRComponentBaseStyleKey, [rootDecl componentsJoinedByString: @"; "],
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(box, &kTRComponentDocKey, fdoc, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  /* Slots. */
  for (NSString *sn in slots)
    {
      NSArray *kids = fill[sn];
      if ([kids count] == 0) continue;     /* the slot's own default content stays */
      TRBoxView *ph = (TRBoxView *)[TRLoader viewWithIdentifier: [@"trslot-" stringByAppendingString: sn] inView: box];
      if (![ph isKindOfClass: [TRBoxView class]]) continue;
      for (NSView *old in [[ph subviews] copy]) [old removeFromSuperview];
      TRMarkupElement *slotElement = nil;
      for (TRMarkupElement *fe in [fdoc allElements])
        if ([[fe identifier] isEqualToString: [@"trslot-" stringByAppendingString: sn]]) { slotElement = fe; break; }
      /* The slot is a display: contents box: what's put in it counts as a
         child of the slot's parent (.tr-group-body > .tr-list-row). */
      if (slotElement.parent != nil) slotElement = slotElement.parent;
      for (TRMarkupElement *c in kids)
        {
          gTRPendingHostParent = slotElement;
          gTRPendingHostSiblings = kids;
          gTRPendingHostUse = c;
          NSView *cv = [self viewToAddForElement: c document: doc owner: owner error: error];
          gTRPendingHostUse = nil;
          gTRPendingHostParent = nil;
          gTRPendingHostSiblings = nil;
          if (cv == nil) return nil;
          [ph addSubview: cv];
          /* hidden= on what fills a slot, as on any child. */
          NSString *h = c.attributes[@"hidden"];
          if (h)
            {
              BOOL hide = NO;
              if (!TRFlag(h, @"hidden", &hide))
                {
                  if (error) *error = TRLoadError(doc, c, @"hidden=\"%@\": use yes or no", h);
                  return nil;
                }
              [ph setHidden: hide forSubview: cv];
            }
          /* The pack's rules for it there (.tr-dialog-actions > button),
             under the app's. A role's root already matched them (host). */
          if (objc_getAssociatedObject(cv, &kTRComponentBaseStyleKey) == nil)
            {
              NSString *pd = TRPackDeclarationsFor(fdoc, slotElement, kids, c);
              if (pd) objc_setAssociatedObject(cv, &kTRComponentBaseStyleKey, pd, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
          if (![self applyStylesOf: c toView: cv inBox: ph document: doc error: error]) return nil;
        }
    }
  return box;
}

/* ---- A component's state (0.15) ---- */

TRComponentState *TRStateOfUse(NSView *v)
{
  TRMarkupDocument *d = objc_getAssociatedObject(v, &kTRComponentDocKey);
  TRLoadOptions *o = d ? objc_getAssociatedObject(d, &kTRDocumentOptionsKey) : nil;
  id c = o.dataContext;
  return [c isKindOfClass: [TRComponentDataContext class]] ? ((TRComponentDataContext *)c)->state : nil;
}

+ (id)stateOfComponent:(NSView *)view
{
  return view ? TRStateOfUse(view) : nil;
}

/* The states of the uses with an id, by the ids of the uses around them:
   ids inside a component are each use's own. One without an id can't be
   told from the next, nor can what's in it. */
static void TRCollectUseState(NSView *v, NSString *path, NSMutableDictionary *out)
{
  if (objc_getAssociatedObject(v, &kTRComponentDocKey) != nil)
    {
      if ([[v identifier] length] == 0) return;
      path = [path stringByAppendingFormat: @"%@/", [v identifier]];
      NSDictionary *vals = [TRStateOfUse(v) tr_values];
      if (vals && out[path] == nil) out[path] = vals;
    }
  for (NSView *c in TRSubviewsAndAuxiliary(v)) TRCollectUseState(c, path, out);
}

static void TRRestoreUseState(NSView *v, NSString *path, NSDictionary *from)
{
  if (objc_getAssociatedObject(v, &kTRComponentDocKey) != nil)
    {
      if ([[v identifier] length] == 0) return;
      path = [path stringByAppendingFormat: @"%@/", [v identifier]];
      TRComponentState *st = TRStateOfUse(v);
      NSDictionary *had = from[path], *has = [st tr_values];
      for (NSString *k in had)
        {
          id val = had[k];
          if (has[k] != nil && [st validateValue: &val forKey: k error: NULL]) [st setValue: val forKey: k];
        }
    }
  for (NSView *c in TRSubviewsAndAuxiliary(v)) TRRestoreUseState(c, path, from);
}

/* ---- Swap in place ---- */

/* A field whose typed text goes to the one with its id in the next
   version. A secure field starts empty there. */
static BOOL TRFieldCarriesText(NSView *v)
{
  return [v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable]
    && ![v isKindOfClass: [NSSecureTextField class]];
}

/* moved: keep="yes" views, those the new tree takes over and those it leaves
   parked. They stay the same views, so nothing of theirs is saved or put back: ids are only unique
   within one document, and an application's own content in two kept views may
   use the same ones (aimanager-next: what was typed in one chat's box was put
   in another's). */
static void TRCollectState(NSView *v, NSMutableDictionary *state, NSSet *moved)
{
  if ([moved containsObject: v]) return;
  NSString *ident = [v identifier];
  if ([ident length] && state[ident] == nil && !TRBindingIsBound(v))
    {
      NSMutableDictionary *s = [NSMutableDictionary dictionary];
      if ([v isKindOfClass: [NSScrollView class]])
        s[@"scroll"] = [NSValue valueWithPoint: [[(NSScrollView *)v contentView] bounds].origin];
      else if ([v isKindOfClass: [NSPopUpButton class]])
        s[@"index"] = @([(NSPopUpButton *)v indexOfSelectedItem]);
      else if ([v isKindOfClass: [NSSegmentedControl class]])
        s[@"segment"] = @([(NSSegmentedControl *)v selectedSegment]);
      else if ([v isKindOfClass: [NSSlider class]])
        s[@"double"] = @([(NSSlider *)v doubleValue]);
      else if ([v isKindOfClass: [NSStepper class]])
        s[@"double"] = @([(NSStepper *)v doubleValue]);
      else if ([v conformsToProtocol: @protocol(TRDatePicking)])
        s[@"date"] = [(id<TRDatePicking>)v dateValue];
      else if ([v isKindOfClass: [TRColorWell class]])
        s[@"colour"] = [(NSColorWell *)v color];
      else if ([v isKindOfClass: [NSButton class]])
        {
#ifdef GNUSTEP
          /* GNUstep's headers give -state the unsigned NSControlStateValue
             and its library NSInteger, so a typed call logs "incorrect
             signature" (aimanager-next): read it as the cell's object value. */
          s[@"state"] = @([[[(NSButton *)v cell] objectValue] integerValue]);
#else
          s[@"state"] = @([(NSButton *)v state]);
#endif
        }
      else if (TRFieldCarriesText(v))
        s[@"text"] = [(NSTextField *)v stringValue] ?: @"";
      else if ([v isKindOfClass: [TRTokenField class]])
        {
          s[@"tokens"] = [(TRTokenField *)v tokens];
          s[@"typed"] = [(TRTokenField *)v typedText];
        }
      else if ([v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isEditable])
        {
          s[@"textview"] = [[(NSTextView *)v string] copy] ?: @"";
          s[@"range"] = [NSValue valueWithRange: [(NSTextView *)v selectedRange]];
        }
      if ([s count]) state[ident] = s;
    }
  for (NSView *c in TRSubviewsAndAuxiliary(v)) TRCollectState(c, state, moved);
}

/* The new version's markup states this control's value itself (checked=
   or state= on a toggle, check box or switch; selected= on a segment):
   an app redrawing from its model says what it is, and that wins over
   what the old view had (aimanager-next's filter chip stayed on after
   Clear redrew it checked="no"). */
static BOOL TRMarkupStatesValue(NSView *v)
{
  TRMarkupElement *e = TRSourceElement(v);
  if (e == nil) return NO;
  if ([v isKindOfClass: [NSSegmentedControl class]])
    {
      for (TRMarkupElement *c in e.children)
        if (c.attributes[@"selected"] != nil) return YES;
      return e.attributes[@"selected"] != nil;
    }
  if ([v isKindOfClass: [NSButton class]] && ![v isKindOfClass: [NSPopUpButton class]])
    return e.attributes[@"checked"] != nil || e.attributes[@"state"] != nil;
  return NO;
}

static void TRRestoreState(NSView *v, NSDictionary *state, NSSet *moved)
{
  if ([moved containsObject: v]) return;
  NSString *ident = [v identifier];
  NSDictionary *s = [ident length] && !TRBindingIsBound(v) && !TRMarkupStatesValue(v) ? state[ident] : nil;
  if (s)
    {
      if (s[@"scroll"] && [v isKindOfClass: [NSScrollView class]])
        {
          NSScrollView *sv = (NSScrollView *)v;
          NSClipView *cv = [sv contentView];
#ifdef GNUSTEP
          NSPoint p = [cv constrainScrollPoint: [s[@"scroll"] pointValue]];
#else
          NSRect r = [cv bounds];
          r.origin = [s[@"scroll"] pointValue];
          NSPoint p = [cv constrainBoundsRect: r].origin;
#endif
          [cv scrollToPoint: p];
          [sv reflectScrolledClipView: [sv contentView]];
        }
      else if (s[@"index"] && [v isKindOfClass: [NSPopUpButton class]])
        {
          NSInteger i = [s[@"index"] integerValue];
          if (i >= 0 && i < [(NSPopUpButton *)v numberOfItems]) [(NSPopUpButton *)v selectItemAtIndex: i];
        }
      else if (s[@"segment"] && [v isKindOfClass: [NSSegmentedControl class]])
        {
          NSInteger i = [s[@"segment"] integerValue];
          if (i >= 0 && i < [(NSSegmentedControl *)v segmentCount]) [(NSSegmentedControl *)v setSelectedSegment: i];
        }
      else if (s[@"double"] && [v isKindOfClass: [NSSlider class]])
        [(NSSlider *)v setDoubleValue: [s[@"double"] doubleValue]];
      else if (s[@"double"] && [v isKindOfClass: [NSStepper class]])
        [(NSStepper *)v setDoubleValue: [s[@"double"] doubleValue]];
      else if (s[@"date"] && [v conformsToProtocol: @protocol(TRDatePicking)])
        [(id<TRDatePicking>)v setDateValue: s[@"date"]];
      else if (s[@"colour"] && [v isKindOfClass: [TRColorWell class]])
        [(NSColorWell *)v setColor: s[@"colour"]];
      else if (s[@"state"] && [v isKindOfClass: [NSButton class]])
        [(NSButton *)v setState: [s[@"state"] integerValue]];
      else if (s[@"text"] && TRFieldCarriesText(v))
        [(NSTextField *)v setStringValue: s[@"text"]];
      else if (s[@"tokens"] && [v isKindOfClass: [TRTokenField class]])
        {
          [(TRTokenField *)v setTokens: s[@"tokens"]];
          [(TRTokenField *)v setTypedText: s[@"typed"]];
        }
      else if (s[@"textview"] && [v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isEditable])
        {
          [(NSTextView *)v setString: s[@"textview"]];
          NSRange r = [s[@"range"] rangeValue];
          if (NSMaxRange(r) <= [s[@"textview"] length]) [(NSTextView *)v setSelectedRange: r];
        }
    }
  for (NSView *c in TRSubviewsAndAuxiliary(v)) TRRestoreState(c, state, moved);
}

/* The view that has the keyboard focus in a window (a field, not its
   field editor), and the field editor's selection. */
static NSView *TRFocusedView(NSWindow *w, NSRange *selection)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor])
    {
      if (selection) *selection = [(NSText *)fr selectedRange];
      fr = [(NSText *)fr delegate];
    }
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

/* keep="yes" views under v by id, hidden panes included. */
static void TRCollectKept(NSView *v, NSMutableDictionary *offer)
{
  if ([gTRKeptViews containsObject: v] && [[v identifier] length] && offer[[v identifier]] == nil)
    {
      offer[[v identifier]] = v;
      return;   /* its own subviews are its business */
    }
  for (NSView *c in TRSubviewsAndAuxiliary(v)) TRCollectKept(c, offer);
}

static BOOL TRViewIsInside(NSView *v, NSView *root)
{
  for (NSView *p = v; p != nil; p = [p superview]) if (p == root) return YES;
  return NO;
}

+ (void)dropKeptView:(NSString *)identifier
{
  NSView *v = identifier ? gTRParkedKept[identifier] : nil;
  if (v == nil) return;
  [gTRParkedKept removeObjectForKey: identifier];
  [gTRKeptViews removeObject: v];
}

+ (nullable NSView *)parkedKeptView:(NSString *)identifier { return identifier ? gTRParkedKept[identifier] : nil; }

+ (TRBoxView *)replaceBox:(TRBoxView *)old withDocument:(TRMarkupDocument *)doc owner:(id)owner
                  options:(TRLoadOptions *)options error:(NSError **)error
{
  TRCheckMainThreadEntry("+replaceBox:withDocument:");
  /* keep="yes" views in the old tree, offered to the new one by id. */
  NSMutableDictionary *offer = [NSMutableDictionary dictionary];
  if ([gTRKeptViews count]) TRCollectKept(old, offer);
  for (NSString *pid in gTRParkedKept) if (offer[pid] == nil) offer[pid] = gTRParkedKept[pid];
  NSMutableDictionary *savedOffer = gTRKeepOffer;
  NSMutableArray *savedSwaps = gTRKeepSwaps;
  gTRKeepOffer = offer;
  gTRKeepSwaps = [NSMutableArray array];
  TRBoxView *box = [self loadDocument: doc owner: owner options: options error: error];
  NSArray *swaps = gTRKeepSwaps;
  gTRKeepOffer = savedOffer;
  gTRKeepSwaps = savedSwaps;
  if (box == nil) return nil;   /* the old tree stays */
  /* Offers this version didn't take wait for a later one; those it took
     are no longer parked. */
  if (gTRParkedKept == nil) gTRParkedKept = [NSMutableDictionary dictionary];
  for (NSArray *pair in swaps)
    {
      NSView *kept = pair[1];
      for (NSString *pid in [gTRParkedKept allKeysForObject: kept]) [gTRParkedKept removeObjectForKey: pid];
    }
  for (NSString *pid in offer)
    {
      NSView *kv = offer[pid];
      gTRParkedKept[pid] = kv;
      [gTRKeptViews addObject: kv];
    }

  NSMutableDictionary *state = [NSMutableDictionary dictionary];
  NSMutableSet *moved = [NSMutableSet set];
  for (NSArray *pair in swaps) [moved addObject: pair[1]];
  [moved addObjectsFromArray: [offer allValues]];   /* and those that wait, parked, for a version that has them */
  TRCollectState(old, state, moved);
  NSMutableDictionary *uses = [NSMutableDictionary dictionary];
  TRCollectUseState(old, @"", uses);
  if ([uses count]) TRRestoreUseState(box, @"", uses);   /* before the first layout */
  NSWindow *win = [old window];
  NSRange sel = NSMakeRange(NSNotFound, 0);
  NSView *focused = win ? TRFocusedView(win, &sel) : nil;
  NSString *focusId = focused && TRViewIsInside(focused, old) ? [focused identifier] : nil;

  for (NSView *kv in moved) if (focused && TRViewIsInside(focused, kv)) focusId = nil;   /* that very view or none, not another with its id */

  /* The live views move in now (out of the old tree, which is going). */
  NSView *keptFocus = nil;
  for (NSArray *pair in swaps)
    {
      NSView *stand = pair[0], *kept = pair[1];
      if (focused && TRViewIsInside(focused, kept)) keptFocus = focused;
      /* A parked view's old box clears its subviews' identifiers when it
         goes (GNUstep never releases them; cd8b54d): it takes the
         element's id again, or viewWithIdentifier: can't find it
         (aimanager-next's project switch). */
      if ([[stand identifier] length] && ![[kept identifier] isEqualToString: [stand identifier]])
        [kept setIdentifier: [stand identifier]];
      NSView *sup = [stand superview];
      /* It's this version's from now on: styled by its rules, and the old
         document can go. */
      TRMarkupElement *from = TRSourceElement(stand);
      TRMarkupDocument *fromDoc = TRSourceDocument(stand);
      BOOL done = NO;
      TRBindingWillMove(kept);
      if ([sup isKindOfClass: [TRBoxView class]]) done = [(TRBoxView *)sup tr_exchangeSubview: stand withView: kept];
      else if ([sup isKindOfClass: [TRSplitView class]]) done = [(TRSplitView *)sup tr_exchangePane: stand withView: kept];
      else if (sup != nil)
        {
          [kept removeFromSuperview];
          [kept setFrame: [stand frame]];
          [kept setAutoresizingMask: [stand autoresizingMask]];
          [sup replaceSubview: stand with: kept];
          done = YES;
        }
      if (!done)
        for (TRSplitView *sv in [self tr_allViewsOfClass: [TRSplitView class] in: box])
          if ([sv tr_exchangePane: stand withView: kept]) { done = YES; break; }
      if (done)
        {
          TRSetSourceElement(kept, from);
          TRSetSourceDocument(kept, fromDoc);
        }
      TRBindingDidMove(kept);
      if (done) [gTRKeptViews addObject: kept];
    }

  NSView *sv = [old superview];
  if (win != nil && [win contentView] == old)
    [win setContentView: box];
  else if ([sv isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *parent = (TRBoxView *)sv;
      TRNode *oldNode = [parent nodeForSubview: old];
      NSUInteger idx = oldNode ? [parent.node.children indexOfObject: oldNode] : NSNotFound;
      NSString *css = [box.node.style cssText];
      [old removeFromSuperview];
      [parent addSubview: box style: css];
      TRNode *nn = [parent nodeForSubview: box];
      if (nn != nil && idx != NSNotFound && idx < [parent.node.children count])
        {
          [parent.node removeChild: nn];
          [parent.node insertChild: nn atIndex: idx];
        }
      [parent setNeedsTrellisLayout];
      [parent layoutTrellisIfNeeded];
    }
  else if (sv != nil)
    {
      [box setFrame: [old frame]];
      [box setAutoresizingMask: [old autoresizingMask]];
      [sv replaceSubview: old with: box];
    }
  else
    [box setFrame: [old frame]];
  [box layoutTrellis];

  TRRestoreState(box, state, moved);
  BOOL inKept = keptFocus != nil && TRViewIsInside(keptFocus, box);
  if (win && (focusId || inKept))
    {
      /* Inside a kept view: the same view, moved. A field given the keyboard
         selects all its text, so the caret goes back there too. */
      NSView *nf = inKept ? keptFocus : [TRLoader viewWithIdentifier: focusId inView: box];
      if (nf && [nf acceptsFirstResponder] && [win makeFirstResponder: nf])
        {
          id fe = [win firstResponder];
          if (sel.location != NSNotFound && [fe isKindOfClass: [NSText class]])
            {
              NSUInteger len = [[(NSText *)fe string] length];
              if (NSMaxRange(sel) <= len) [(NSText *)fe setSelectedRange: sel];
            }
        }
    }
  else if (win && focused && TRViewIsInside(focused, old))
    [win makeFirstResponder: box];   /* the focused view is gone: keep focus in the new tree */
  return box;
}

/* icon=: right to left if the element or an ancestor says dir="rtl", or,
   with no dir= at all, if the application lays out right to left. */
/* 1 if the element or its nearest ancestor with dir= says rtl, -1 if
   ltr, 0 with no dir= at all. */
static int TRExplicitDirection(TRMarkupElement *e)
{
  for (TRMarkupElement *p = e; p != nil; p = p.parent)
    {
      NSString *d = p.attributes[@"dir"];
      if ([d isEqualToString: @"rtl"]) return 1;
      if ([d isEqualToString: @"ltr"]) return -1;
    }
  return 0;
}

static BOOL TRIconRightToLeft(TRMarkupElement *e)
{
  for (TRMarkupElement *p = e; p != nil; p = p.parent)
    {
      NSString *d = p.attributes[@"dir"];
      if ([d isEqualToString: @"rtl"]) return YES;
      if ([d isEqualToString: @"ltr"]) return NO;
    }
#ifdef GNUSTEP
  /* No -userInterfaceLayoutDirection: the preferred language's direction. */
  NSString *lang = [[NSLocale preferredLanguages] firstObject];
  return lang != nil && [NSLocale characterDirectionForLanguage: lang] == NSLocaleLanguageDirectionRightToLeft;
#else
  return [NSApp userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
#endif
}

/* var(--name[, fallback]) in a run-time style string, from the element's
   custom properties (the theme's --tr-* tokens included). */
static NSString *TRResolveVars(NSString *s, TRMarkupDocument *doc, TRMarkupElement *e)
{
  if ([s rangeOfString: @"var("].location == NSNotFound) return s;
  NSMutableDictionary *vars = [[TRMarkupDocument builtinCustomProperties] mutableCopy] ?: [NSMutableDictionary dictionary];
  NSDictionary *own = doc ? [doc customPropertiesForElement: e] : nil;
  if (own) [vars addEntriesFromDictionary: own];
  NSMutableString *out = [NSMutableString string];
  NSUInteger i = 0, n = [s length];
  while (i < n)
    {
      NSRange r = [s rangeOfString: @"var(" options: 0 range: NSMakeRange(i, n - i)];
      if (r.location == NSNotFound) { [out appendString: [s substringFromIndex: i]]; break; }
      [out appendString: [s substringWithRange: NSMakeRange(i, r.location - i)]];
      NSRange close = [s rangeOfString: @")" options: 0 range: NSMakeRange(NSMaxRange(r), n - NSMaxRange(r))];
      if (close.location == NSNotFound) { [out appendString: [s substringFromIndex: r.location]]; break; }
      NSString *inner = [s substringWithRange: NSMakeRange(NSMaxRange(r), close.location - NSMaxRange(r))];
      NSRange comma = [inner rangeOfString: @","];
      NSString *name = [(comma.location == NSNotFound ? inner : [inner substringToIndex: comma.location])
                        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      NSString *fb = comma.location == NSNotFound ? nil
        : [[inner substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      [out appendString: vars[name] ?: fb ?: @""];
      i = NSMaxRange(close);
    }
  return out;
}

/* An icon= that's neither one of Trellis's nor in the theme: logged once
   per name; the button keeps its title. */
static void TRWarnMissingIcon(NSString *name)
{
  static NSMutableSet *warned;
  if (warned == nil) warned = [NSMutableSet set];
  if ([warned containsObject: name]) return;
  [warned addObject: name];
  NSLog(@"Trellis: icon=\"%@\" isn't a Trellis icon and the theme has no image by that name (or %@-symbolic)", name, name);
}

+ (TRBoxView *)buildDocument:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  TRUpdateThemeTokens();
  TRMarkupElement *root = doc.root;
  if (![@[@"column", @"row", @"box"] containsObject: root.name])
    {
      if (error) *error = TRLoadError(doc, root, @"the root element must be <column>, <row> or <box>, not <%@>", root.name);
      return nil;
    }
  NSView *v = [self viewForElement: root document: doc owner: owner error: error];
  if (v == nil) return nil;
  if (![self applyStylesOf: root toView: v inBox: nil document: doc error: error]) return nil;
  if (!TRResolveLabelFor(v, doc, error)) return nil;
  return (TRBoxView *)v;
}

+ (NSView *)instantiateTemplate:(NSString *)templateId ofDocument:(TRMarkupDocument *)doc
                          owner:(id)owner error:(NSError **)error
{
  TRMarkupElement *t = doc.templates[templateId];
  if (t == nil || [t.children count] != 1)
    {
      if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorTemplate userInfo: @{
        NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: no <template id=\"%@\"> with exactly one child",
                                     doc.name, templateId]}];
      return nil;
    }
  if (owner == nil) return [self instantiateTemplateElement: t ofDocument: doc error: error];
  NSError *err = nil;
  NSView *v = [self tr_copyOfTemplate: t document: doc owner: owner error: &err];
  if (v != nil) return v;
  /* Before 0.14.6 the owner wasn't used: a template it can't answer for
     still loads, with its actions going up the responder chain. */
  v = [self instantiateTemplateElement: t ofDocument: doc error: error];
  if (v != nil)
    NSLog(@"Trellis: template \"%@\": its actions go up the responder chain, not to %@: %@",
          templateId, NSStringFromClass([owner class]), [err localizedDescription]);
  return v;
}

/* A copy of a <template> element's one child (top-level, or inside a
   <virtual>). Template instances are not outlets of the owner. */
+ (NSView *)instantiateTemplateElement:(TRMarkupElement *)t ofDocument:(TRMarkupDocument *)doc
                                 error:(NSError **)error
{
  return [self tr_copyOfTemplate: t document: doc owner: nil error: error];
}

+ (NSView *)tr_copyOfTemplate:(TRMarkupElement *)t document:(TRMarkupDocument *)doc
                        owner:(id)owner error:(NSError **)error
{
  TRMarkupElement *e = t.children[0];
  NSView *v = nil;
  BOOL styled = NO;
  gTRCompilingTemplate++;
  __unsafe_unretained id outer = gTRTemplateOwner;
  gTRTemplateOwner = owner;
  TRLoadOptions *options = gTRLoadOptions ?: objc_getAssociatedObject(doc, &kTRDocumentOptionsKey);
  __block NSError *err = nil;
  @try
    {
      v = TRWithLoadOptions(options, ^id {
        NSError *e1 = nil;
        NSView *made = [self viewForElement: e document: doc owner: owner error: &e1];
        BOOL ok = made != nil && (![made isKindOfClass: [TRBoxView class]]
                                  || [self applyStylesOf: e toView: made inBox: nil document: doc error: &e1]);
        err = e1;
        return ok ? made : nil;
      });
      styled = v != nil;
    }
  @finally
    {
      gTRCompilingTemplate--;
      gTRTemplateOwner = outer;
    }
  if (v == nil && error) *error = err;
  if (v == nil || !styled) return nil;
  if ([v isKindOfClass: [TRBoxView class]])
    ;   /* styled above */
  else
    {
      /* A control as the template's root: no box styles it, so here. */
      NSMutableArray *base = [NSMutableArray array];
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        if (m.condition == nil) [base addObject: m.declarations];
      [v tr_applyLeafStyle: [base componentsJoinedByString: @"; "]];
    }
  if (!TRResolveLabelFor(v, doc, error)) return nil;
  return v;
}

/* ---- Finding views by id: an index per root ----
   The walk visits every view, so a part after a long list cost a pass over
   all of it (mail-client: 660 lookups opening ten messages). While no
   Trellis container reports a change (TRViewTreeChangedAt), a root's
   second lookup builds a map of first occurrences in one walk, and later
   hits come from it, checked on use: the view still has the id and is
   still under the root. A miss, or a hit that fails the check, walks as
   before, so an answer is never wrong, only sometimes slow. */
+ (NSView *)viewWithIdentifier:(NSString *)identifier inView:(NSView *)root
{
  if (root == nil || [identifier length] == 0) return TRFindView(identifier, root);
  TRIdIndex *ix = objc_getAssociatedObject(root, &kTRIdIndexKey);
  if (ix == nil || ix->generation != gTRViewTreeGeneration)
    {
      /* The first lookup since the tree changed: a plain walk. */
      if (ix == nil)
        {
          ix = [TRIdIndex new];
          objc_setAssociatedObject(root, &kTRIdIndexKey, ix, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
      ix->generation = gTRViewTreeGeneration;
      ix->map = nil;
      return TRFindView(identifier, root);
    }
  if (ix->map == nil)
    {
      ix->map = [NSMutableDictionary dictionary];
      TRIndexViews(root, ix->map);
    }
  TRViewRef *r = ix->map[identifier];
  NSView *v = r ? r->view : nil;
  if (v != nil && [[v identifier] isEqualToString: identifier])
    {
      NSView *up = v;
      while (up != nil && up != root) up = [up superview];
      if (up == root) return v;
    }
  /* A miss, a view reached only through an auxiliary view (a header
     item), or one renamed in a way no Trellis container reported
     (-setIdentifier: from code): the walk decides. A rename makes the
     index be built again next time. */
  if (v != nil && ![[v identifier] isEqualToString: identifier]) ix->map = nil;
  return TRFindView(identifier, root);
}

static NSView *TRFindView(NSString *identifier, NSView *root)
{
  if ([[root identifier] isEqualToString: identifier]) return root;
  NSArray *subs;
  if ([root isKindOfClass: [TRVirtualBox class]]) subs = @[];
  else if ([root isKindOfClass: [NSScrollView class]])
    {
      /* A scroll view may have no document view (a custom NSScrollView). */
      NSView *doc = [(NSScrollView *)root documentView];
      subs = doc ? @[doc] : @[];
    }
  else subs = TRSubviewsAndAuxiliary(root);
  for (NSView *s in subs)
    {
      NSView *f = TRFindView(identifier, s);
      if (f) return f;
    }
  return nil;
}

+ (BOOL)applySample:(NSDictionary *)sample toView:(NSView *)root error:(NSError **)error
{
  return [self applySample: sample toView: root depth: 0 error: error];
}

+ (BOOL)applySample:(NSDictionary *)sample toView:(NSView *)root depth:(int)depth error:(NSError **)error
{
  for (NSString *ident in sample)
    {
      if ([ident hasPrefix: @"_"]) continue;   /* comments / metadata */
      NSView *v = [self viewWithIdentifier: ident inView: root];
      if (v == nil)
        {
          if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorSample userInfo: @{
            NSLocalizedDescriptionKey: [NSString stringWithFormat: @"sample: no view with id '%@'", ident]}];
          return NO;
        }
      id val = sample[ident];
      NSDictionary *d = [val isKindOfClass: [NSDictionary class]] ? val : nil;
      if ([v isKindOfClass: [TRVirtualBox class]])
        {
          if (depth > 0 || ![d[@"items"] isKindOfClass: [NSArray class]])
            {
              if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorSample userInfo: @{
                NSLocalizedDescriptionKey: [NSString stringWithFormat:
                  @"sample: '%@' is a <virtual>; give {\"items\": [...], \"repeat\": n}", ident]}];
              return NO;
            }
          TRVirtualSample *src = [TRVirtualSample new];
          src->items = d[@"items"];
          src->repeat = MAX([d[@"repeat"] integerValue], 1);
          /* The box holds its data source weakly; the sample lives with it. */
          objc_setAssociatedObject(v, &kTRVirtualSampleKey, src, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
          [(TRVirtualBox *)v setDataSource: src];
          if (d[@"scroll-to"]) [(TRVirtualBox *)v scrollToItemAtIndex: [d[@"scroll-to"] integerValue]
                                                             position: TRVirtualScrollPositionTop];
          continue;
        }
      NSString *str = [val isKindOfClass: [NSString class]] ? val : d[@"string"];
      if ([v isKindOfClass: [NSPopUpButton class]])
        {
          NSArray *items = [val isKindOfClass: [NSArray class]] ? val : d[@"items"];
          if (items) { [(NSPopUpButton *)v removeAllItems]; [(NSPopUpButton *)v addItemsWithTitles: items]; }
          if (d[@"selected"]) [(NSPopUpButton *)v selectItemWithTitle: d[@"selected"]];
        }
      else if ([v isKindOfClass: [TRSegmentedControl class]])
        {
          id sel = d[@"selected"] ?: str;
          if ([sel isKindOfClass: [NSString class]]) sel = @[sel];
          if ([sel isKindOfClass: [NSArray class]]) [(TRSegmentedControl *)v setSelectedTitles: sel];
        }
      else if ([v isKindOfClass: [NSButton class]])
        {
          NSString *title = d[@"title"] ?: str;
          if (title) [(NSButton *)v setTitle: title];
          if (d[@"state"]) [(NSButton *)v setState: [d[@"state"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff];
        }
      else if ([v isKindOfClass: [NSControl class]])
        {
          if (str) [(NSControl *)v setStringValue: str];
          if (d[@"value"]) [(NSControl *)v setDoubleValue: [d[@"value"] doubleValue]];
        }
      else if ([v isKindOfClass: [NSProgressIndicator class]] && d[@"value"])
        [(NSProgressIndicator *)v setDoubleValue: [d[@"value"] doubleValue]];
      if (d[@"disabled"]) [v tr_setControlsEnabled: ![d[@"disabled"] boolValue]];
      if (d[@"hidden"])
        {
          if ([[v superview] isKindOfClass: [TRBoxView class]])
            [(TRBoxView *)[v superview] setHidden: [d[@"hidden"] boolValue] forSubview: v];
          else if ([[v superview] isKindOfClass: [TRSplitView class]])
            [(TRSplitView *)[v superview] setHidden: [d[@"hidden"] boolValue] forPane: v];
          else
            [v setHidden: [d[@"hidden"] boolValue]];
        }
    }
  return YES;
}

@end

/* ---- Classes from code (0.14) ---- */

@interface TRBoxView (TRResetStyleForward)
- (void)trellisResetStyleForSubview:(nullable NSView *)view;
@end

/* The <entry-row> a control is in, or nil. */
NSView *TREntryRowAround(NSView *view)
{
  for (NSView *p = view; p != nil; p = [p superview])
    if ([TRSourceElement(p).name isEqualToString: @"entry-row"]) return p;
  return nil;
}

/* The box a loaded view's style lives in: its superview's node for it,
   or the view itself as a root box (nil box). NO when neither. */
static BOOL TRStyleHome(NSView *v, TRBoxView **box)
{
  NSView *sup = [v superview];
  if ([sup isKindOfClass: [TRBoxView class]] && [(TRBoxView *)sup nodeForSubview: v] != nil)
    { *box = (TRBoxView *)sup; return YES; }
  if ([v isKindOfClass: [TRBoxView class]]) { *box = nil; return YES; }
  return NO;
}

/* A <template>'s views share its elements, but a class set on one (it
   has its own copy of the element) and its bind-var= values are that
   view's. While it and its content are styled they are on the shared
   element, which the content's rules see as their ancestor. Returns what
   to put back, or nil. */
static NSArray *TRLend(NSView *v, TRMarkupDocument *doc)
{
  TRMarkupElement *e = TRSourceElement(v), *own = [e tr_shared];
  if (e == nil || TRSourceDocument(v) != doc) return nil;
  TRMarkupElement *shared = own ?: e;
  NSDictionary *vars = TRBindingVars(v), *had = [doc tr_boundPropertiesForElement: shared] ?: @{};
  NSArray *live = [TRBindingSlots(v) liveElements];
  if (own == nil && live == nil && (vars == nil || [had isEqual: vars])) return nil;
  id null = [NSNull null];
  TRMarkupElement *up = own ? [own tr_styleParent] : nil;
  NSArray *beside = [up tr_liveChildren];
  NSArray *was = @[ shared, shared.attributes[@"class"] ?: null, had, [shared tr_liveChildren] ?: null, up ?: null, beside ?: null ];
  if (own) [shared tr_setClassAttribute: e.attributes[@"class"]];
  if (live) [shared tr_setLiveChildren: live];
  NSUInteger at = beside ? [beside indexOfObjectIdenticalTo: e] : NSNotFound;
  if (at != NSNotFound)
    {
      /* Its content sees the shared element: that one is in its place. */
      NSMutableArray *m = [beside mutableCopy];
      m[at] = shared;
      [up tr_setLiveChildren: m];
    }
  [doc tr_setBoundProperties: vars ?: had forElement: shared];
  return was;
}

static void TRReturn(NSArray *was, TRMarkupDocument *doc)
{
  if (was == nil) return;
  id null = [NSNull null];
  id cls = was[1] == null ? nil : was[1];
  TRMarkupElement *e = was[0];
  if (cls != e.attributes[@"class"]) [e tr_setClassAttribute: cls];
  [e tr_setLiveChildren: was[3] == null ? nil : was[3]];
  if (was[5] != null) [(TRMarkupElement *)was[4] tr_setLiveChildren: was[5]];
  [doc tr_setBoundProperties: was[2] forElement: e];
}

/* What the views around one lend, the outermost first (each finds itself
   in the one around it), and giving it back the other way. */
NSArray *TRLendAround(NSView *view, TRMarkupDocument *doc)
{
  NSMutableArray *up = [NSMutableArray array], *lent = [NSMutableArray array];
  for (NSView *p = [view superview]; p != nil; p = [p superview]) [up addObject: p];
  for (NSView *p in [up reverseObjectEnumerator])
    {
      NSArray *was = TRLend(p, doc);
      if (was) [lent insertObject: was atIndex: 0];
    }
  return lent;
}

void TRReturnAll(NSArray *lent, TRMarkupDocument *doc)
{
  for (NSArray *was in lent) TRReturn(was, doc);
}

/* A top-level template the app registers with a view, from the document
   it has: the view's own load's, whose values and classes its rows take. */
void TRTemplateForView(NSView *v, TRMarkupElement * __strong *t, TRMarkupDocument * __strong *doc)
{
  TRMarkupDocument *own = TRSourceDocument(v);
  if (*doc == nil || [own tr_loadedFrom] != *doc) return;
  NSString *name = (*t).attributes[@"id"];
  if (name == nil || (*doc).templates[name] != *t) return;
  *t = own.templates[name];
  *doc = own;
}

TRMarkupElement *TRMenuForCode(NSString *ident, NSView *view)
{
  for (NSView *v = view; v != nil; v = [v superview])
    {
      TRMarkupElement *e = TRSourceElement(v);
      TRMarkupDocument *doc = TRSourceDocument(v);
      TRMarkupElement *m = e && doc ? TRMenuNamed(ident, e, doc) : nil;
      if (m) return m;
    }
  return nil;
}
/* Runs the cascade again for every view under (and including) v that
   was loaded from doc; varsOnly: those a var() styles. NO and the first
   error if a style didn't parse. */
NSUInteger gTRRestyled = 0;   /* views styled again, for tests */

/* A <window-header>'s and a <toast>'s buttons have the pack's look over
   their own style, as when they were built. */
static void TRStyleHostedButton(NSView *v, TRBoxView *box, TRMarkupElement *e, TRMarkupDocument *doc)
{
  if (box == nil || ![v isKindOfClass: [NSButton class]] || ![e.name isEqualToString: @"button"]) return;
  NSString *in = e.parent.name;
  NSString *role = [in isEqualToString: @"window-header"] ? @"header-button" : [in isEqualToString: @"toast"] ? @"toast-button" : nil;
  NSString *css = role ? TRKindCSS(role, e.attributes[@"kind"] ?: @"secondary") : nil;
  if ([css length]) [box setStyleDeclarations: TRResolveVars(css, doc, e) forSubview: v];
}

static BOOL TRRestyleTree(NSView *v, TRMarkupDocument *doc, BOOL varsOnly, NSError **error)
{
  BOOL ok = YES;
  NSArray *lent = TRLend(v, doc);
  TRMarkupElement *e = TRSourceElement(v);
  TRBoxView *box = nil;
  if (e != nil && TRSourceDocument(v) == doc && TRStyleHome(v, &box)
      && (!varsOnly || [doc tr_elementUsesVars: e]))
    {
      gTRRestyled++;
      objc_setAssociatedObject(e, &kTRCompiledStyleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      if (box) [box trellisResetStyleForSubview: v];
      else [(TRBoxView *)v trellisResetStyleForSubview: nil];
      NSError *err = nil;
      if (![TRLoader applyStylesOf: e toView: v inBox: box document: doc error: &err])
        {
          ok = NO;
          if (error) *error = err;
        }
      TRStyleHostedButton(v, box, e, doc);
      if ([v isKindOfClass: [NSControl class]] || [v isKindOfClass: [NSTextField class]]) [box invalidateSubview: v];
      [v setNeedsDisplay: YES];
    }
  /* Rows put aside for reuse have the styles of before. */
  if ([v isKindOfClass: [TRVirtualBox class]]) [(TRVirtualBox *)v tr_dropSpareViews];
  for (NSView *s in TRSubviewsAndHosted(v))
    {
      NSError *err = nil;
      if (TRRestyleTree(s, doc, varsOnly, &err)) continue;
      if (ok && error) *error = err;
      ok = NO;
    }
  if ([v respondsToSelector: @selector(tr_hostedViewsRestyled)]) [(id<TRHostsViews>)v tr_hostedViewsRestyled];
  TRReturn(lent, doc);
  return ok;
}

/* ---- Restyles, collected (0.15) ----

   Between Begin and End each view asked for is noted; End restyles each
   once, and none that is under another restyled as thoroughly. */

@interface TRRestyle : NSObject
{
@public
  NSView *view;
  TRMarkupDocument *doc;
  TRRestyleKind kind;
  void (^failed)(void);
}
@end
@implementation TRRestyle
@end

static int gRestyling = 0;
static NSMutableArray<TRRestyle *> *gRestyles;
static NSMutableDictionary<NSValue *, TRRestyle *> *gRestyleOf;

static BOOL TRRestyleNow(NSView *view, TRMarkupDocument *doc, TRRestyleKind kind, NSError **error)
{
  NSArray *lent = TRLendAround(view, doc);
  BOOL ok = YES;
  if (kind == TRRestylePlaces)
    {
      NSArray *mine = TRLend(view, doc);
      for (NSView *s in TRSubviewsAndHosted(view))
        {
          NSError *err = nil;
          if (TRRestyleTree(s, doc, NO, &err)) continue;
          if (ok && error) *error = err;
          ok = NO;
        }
      if ([view respondsToSelector: @selector(tr_hostedViewsRestyled)]) [(id<TRHostsViews>)view tr_hostedViewsRestyled];
      TRReturn(mine, doc);
    }
  else ok = TRRestyleTree(view, doc, kind == TRRestyleVars, error);
  TRReturnAll(lent, doc);
  return ok;
}

void TRRestyleBegin(void) { gRestyling++; }

void TRRestyleLater(NSView *view, TRRestyleKind kind, void (^failed)(void))
{
  TRMarkupDocument *doc = TRSourceDocument(view);
  if (doc == nil) return;
  if (gRestyles == nil) { gRestyles = [NSMutableArray array]; gRestyleOf = [NSMutableDictionary dictionary]; }
  NSValue *k = [NSValue valueWithNonretainedObject: view];
  TRRestyle *r = gRestyleOf[k];
  if (r == nil)
    {
      gRestyleOf[k] = r = [TRRestyle new];
      r->view = view;
      r->doc = doc;
      r->kind = kind;
      [gRestyles addObject: r];
    }
  else if (r->kind != kind) r->kind = TRRestyleAll;
  if (failed) r->failed = [failed copy];
}

void TRRestyleEnd(void)
{
  if (--gRestyling > 0 || gRestyles == nil) return;
  NSArray *all = gRestyles;
  NSDictionary *of = gRestyleOf;
  gRestyles = nil;
  gRestyleOf = nil;
  NSMutableArray *tops = [NSMutableArray array];
  NSMutableDictionary *under = [NSMutableDictionary dictionary];   /* a top -> what to tell if it fails */
  for (TRRestyle *r in all)
    {
      TRRestyle *top = r;
      for (NSView *p = [r->view superview]; p != nil; p = [p superview])
        {
          TRRestyle *o = of[[NSValue valueWithNonretainedObject: p]];
          if (o != nil && o->doc == r->doc && (o->kind != TRRestyleVars || r->kind == TRRestyleVars)) top = o;
        }
      if (top == r) [tops addObject: r];
      if (r->failed == nil) continue;
      NSValue *k = [NSValue valueWithNonretainedObject: top->view];
      if (under[k] == nil) under[k] = [NSMutableArray array];
      [under[k] addObject: r->failed];
    }
  for (TRRestyle *r in tops)
    {
      NSError *err = nil;
      if (TRRestyleNow(r->view, r->doc, r->kind, &err)) continue;
      NSArray *tell = under[[NSValue valueWithNonretainedObject: r->view]];
      if (tell == nil) NSLog(@"Trellis: restyling after a change: %@", [err localizedDescription]);
      for (void (^f)(void) in tell) f();
    }
}

BOOL TRRestyleForVars(NSView *view, NSError **error)
{
  TRMarkupDocument *doc = TRSourceDocument(view);
  if (TRSourceElement(view) == nil || doc == nil) return YES;
  TRVarsAreNow(view);
  return TRRestyleNow(view, doc, TRRestyleVars, error);
}

/* A view's values for the document: rows built later are under it too. */
void TRVarsAreNow(NSView *view)
{
  TRMarkupElement *e = TRSourceElement(view);
  TRMarkupDocument *doc = TRSourceDocument(view);
  if (e == nil || doc == nil || [e tr_isInTemplate]) return;
  [doc tr_setBoundProperties: TRBindingVars(view) forElement: e];
  [doc tr_compiledStylesChanged];
}

/* The values a view was built with (TRBindingPrime). */
NSDictionary *TRVarsBuiltWith(NSView *view)
{
  TRMarkupElement *e = TRSourceElement(view);
  TRMarkupDocument *doc = TRSourceDocument(view);
  return e == nil || [e tr_isInTemplate] ? nil : [doc tr_boundPropertiesForElement: e];
}

@implementation TRBoxView (TRCodeBlock)
- (void)tr_copyCodeBlock:(id)sender
{
  NSString *code = [self tr_roleValueForProp: @"text"];
  if (code == nil) return;
  NSPasteboard *pb = TRCopyPasteboard();
  [pb declareTypes: @[NSPasteboardTypeString] owner: nil];
  [pb setString: code forType: NSPasteboardTypeString];
}
@end

/* Turns classes (@[name, on]) on and off, without restyling. NO if the
   view can't have any. */
BOOL TRSetClasses(NSView *view, NSArray<NSArray *> *classes, BOOL *changed)
{
  TRMarkupElement *e = TRSourceElement(view);
  TRMarkupDocument *doc = TRSourceDocument(view);
  /* A role's parts are its pack's (a copy of its body): the document's
     rules don't reach them, so a class there would do nothing. */
  if (e == nil || doc == nil || [e tr_isCopy]) return NO;
  NSMutableArray *now = [[e classes] mutableCopy] ?: [NSMutableArray array];
  for (NSArray *c in classes)
    {
      BOOL has = [now containsObject: c[0]], on = [c[1] boolValue];
      if (has == on) continue;
      *changed = YES;
      if (on) [now addObject: c[0]];
      else [now removeObject: c[0]];
    }
  if (!*changed) return YES;
  /* A <template>'s copies are all built from its one element: this view
     gets its own, or every row (and every later one) took the class. */
  if ([e tr_shared] == nil && [e tr_isInTemplate])
    {
      e = [e tr_copyForOneView];
      TRSetSourceElement(view, e);
    }
  [e tr_setClassAttribute: [now count] ? [now componentsJoinedByString: @" "] : nil];
  [doc tr_forgetCachedStyles];
  if (![e tr_isInTemplate]) [doc tr_compiledStylesChanged];   /* a list with no rows now builds them later */
  return YES;
}

@implementation TRBoxView (TRTrellisClasses)

- (NSArray<NSString *> *)trellisClassesForSubview:(NSView *)view
{
  if (view != self && ![view isDescendantOf: self]) return nil;
  TRMarkupElement *e = TRSourceElement(view);
  return e ? [e classes] : nil;
}

- (BOOL)setTrellisClass:(NSString *)name enabled:(BOOL)enabled forSubview:(NSView *)view
{
  if (view == nil || [name length] == 0) return NO;
  if (view != self && ![view isDescendantOf: self]) return NO;
  if (!TRIsClassName(name)) return NO;
  BOOL changed = NO;
  if (!TRSetClasses(view, @[ @[ name, @(enabled) ] ], &changed)) return NO;
  if (!changed) return YES;
  NSError *err = nil;
  if (!TRRestyleNow(view, TRSourceDocument(view), TRRestyleAll, &err))
    NSLog(@"Trellis: restyling after a class change: %@", [err localizedDescription]);
  return YES;
}

@end
