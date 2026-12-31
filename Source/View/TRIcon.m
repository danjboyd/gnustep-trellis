/* TRIcon.m - Trellis's icon set: theme symbolic images, vector fallback.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRIcon.h"
#import "TRRecentCache+Internal.h"
#import <objc/runtime.h>
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

/* -isTemplate/-setTemplate: exist on macOS and newer libs-gui only; older
   NSImage.h doesn't declare them, and ARC refuses an undeclared selector
   even behind respondsToSelector:. Declared here, called through a cast. */
@protocol TRTemplateImage
- (BOOL)isTemplate;
- (void)setTemplate:(BOOL)isTemplate;
@end

typedef NS_ENUM(int, TRIconKind) {
  TRIconClose, TRIconPopOut, TRIconBack, TRIconForward,
  TRIconChevronUp, TRIconChevronDown, TRIconChevronLeft, TRIconChevronRight,
  TRIconSearch, TRIconMore, TRIconCheck, TRIconPlus, TRIconMinus, TRIconAttach,
  TRIconSidebarShow,
  TRIconBold, TRIconItalic, TRIconUnderline, TRIconListBullet, TRIconListNumbered, TRIconLink, TRIconQuote,
  TRIconGrid, TRIconList, TRIconFilter, TRIconPicture, TRIconOpenMenu, TRIconFlag, TRIconCopy,
  TRIconPencil,
  TRIconCount
};

static NSString *const kTRIconNames[TRIconCount] = {
  @"close", @"pop-out", @"back", @"forward",
  @"chevron-up", @"chevron-down", @"chevron-left", @"chevron-right",
  @"search", @"more", @"check", @"plus", @"minus", @"attach", @"sidebar-show",
  @"bold", @"italic", @"underline", @"list-bullet", @"list-numbered", @"link", @"quote",
  @"grid", @"list", @"filter", @"image", @"open-menu", @"flag", @"copy",
  @"pencil"
};

static NSString *const kTRIconSymbolic[TRIconCount] = {
  @"window-close-symbolic", @"window-new-symbolic", @"go-previous-symbolic", @"go-next-symbolic",
  @"pan-up-symbolic", @"pan-down-symbolic", @"pan-start-symbolic", @"pan-end-symbolic",
  @"edit-find-symbolic", @"view-more-symbolic", @"object-select-symbolic", @"list-add-symbolic",
  @"list-remove-symbolic", @"mail-attachment-symbolic", @"sidebar-show-symbolic",
  @"format-text-bold-symbolic", @"format-text-italic-symbolic", @"format-text-underline-symbolic",
  @"view-list-bullet-symbolic", @"view-list-ordered-symbolic", @"insert-link-symbolic", @"format-indent-more-symbolic",
  /* GNOME's icon theme has no funnel: a theme that ships one names it so. */
  @"view-grid-symbolic", @"view-list-symbolic", @"funnel-symbolic", @"image-x-generic-symbolic", @"open-menu-symbolic",
  /* A flag (needs attention): GNOME's theme names it so; else the vector. */
  @"flag-outline-thin-symbolic",
  @"edit-copy-symbolic",
  /* Edit (Card Table's Draw). */
  @"document-edit-symbolic"
};

static int TRIconKindForName(NSString *name)
{
  for (int i = 0; i < TRIconCount; i++)
    if ([kTRIconNames[i] isEqualToString: name]) return i;
  return -1;
}

NSArray *TRIconNames(void)
{
  return [NSArray arrayWithObjects: kTRIconNames count: TRIconCount];
}

NSString *TRIconSymbolicName(NSString *icon)
{
  int k = TRIconKindForName(icon);
  return k < 0 ? nil : kTRIconSymbolic[k];
}

static BOOL TRIconIsDirectional(int k)
{
  return k == TRIconBack || k == TRIconForward || k == TRIconChevronLeft || k == TRIconChevronRight;
}

/* Draws the icon in a 16 x 16 box (y up), in the current colour. Plain
   ivars only: NSImageRep copies are bitwise on GNUstep. */
@interface TRIconRep : NSImageRep
{
@public
  int _kind;
  BOOL _mirrored;
}
@end

@implementation TRIconRep

static void TRLine(NSBezierPath *p, CGFloat x0, CGFloat y0, CGFloat x1, CGFloat y1)
{
  [p moveToPoint: NSMakePoint(x0, y0)];
  [p lineToPoint: NSMakePoint(x1, y1)];
}

static void TRPolyline(NSBezierPath *p, int n, const CGFloat *xy)
{
  [p moveToPoint: NSMakePoint(xy[0], xy[1])];
  for (int i = 1; i < n; i++) [p lineToPoint: NSMakePoint(xy[2 * i], xy[2 * i + 1])];
}

- (BOOL)draw
{
  NSSize sz = [self size];
  NSGraphicsContext *gc = [NSGraphicsContext currentContext];
  [gc saveGraphicsState];
  NSAffineTransform *t = [NSAffineTransform transform];
  if (_mirrored)
    {
      [t translateXBy: sz.width yBy: 0];
      [t scaleXBy: -1 yBy: 1];
    }
  [t scaleXBy: sz.width / 16.0 yBy: sz.height / 16.0];
  [t concat];
  /* Whatever operation the context was left in (a copy fill leaves Copy
     behind on GNUstep), an icon composites over. */
#ifdef GNUSTEP
  [gc setCompositingOperation: NSCompositeSourceOver];
#else
  [gc setCompositingOperation: NSCompositingOperationSourceOver];
#endif
  [[NSColor controlTextColor] set];

  NSBezierPath *p = [NSBezierPath bezierPath];
  [p setLineWidth: 1.5];
  [p setLineCapStyle: NSLineCapStyleRound];
  [p setLineJoinStyle: NSLineJoinStyleRound];
  BOOL fill = NO;
  switch (_kind)
    {
      case TRIconClose:
        TRLine(p, 4, 4, 12, 12); TRLine(p, 4, 12, 12, 4); break;
      case TRIconPopOut:
        {
          const CGFloat box[] = { 8, 12, 3.5, 12, 3.5, 3.5, 12, 3.5, 12, 8 };
          TRPolyline(p, 5, box);
          TRLine(p, 8, 8, 13, 13);
          const CGFloat head[] = { 9.5, 13, 13, 13, 13, 9.5 };
          TRPolyline(p, 3, head);
          break;
        }
      case TRIconBack:
        {
          TRLine(p, 13, 8, 3, 8);
          const CGFloat head[] = { 7, 12, 3, 8, 7, 4 };
          TRPolyline(p, 3, head);
          break;
        }
      case TRIconForward:
        {
          TRLine(p, 3, 8, 13, 8);
          const CGFloat head[] = { 9, 12, 13, 8, 9, 4 };
          TRPolyline(p, 3, head);
          break;
        }
      case TRIconChevronUp:    { const CGFloat c[] = { 4, 6, 8, 10, 12, 6 }; TRPolyline(p, 3, c); break; }
      case TRIconChevronDown:  { const CGFloat c[] = { 4, 10, 8, 6, 12, 10 }; TRPolyline(p, 3, c); break; }
      case TRIconChevronLeft:  { const CGFloat c[] = { 10, 4, 6, 8, 10, 12 }; TRPolyline(p, 3, c); break; }
      case TRIconChevronRight: { const CGFloat c[] = { 6, 4, 10, 8, 6, 12 }; TRPolyline(p, 3, c); break; }
      case TRIconSearch:
        [p appendBezierPathWithOvalInRect: NSMakeRect(3, 5, 8, 8)];
        TRLine(p, 9.8, 6.2, 13.5, 2.5);
        break;
      case TRIconMore:
        fill = YES;
        for (int i = 0; i < 3; i++)
          [p appendBezierPathWithOvalInRect: NSMakeRect(2.25 + 4.5 * i, 6.75, 2.5, 2.5)];
        break;
      case TRIconCheck:
        { const CGFloat c[] = { 3, 8.5, 6.5, 5, 13, 11.5 }; TRPolyline(p, 3, c); break; }
      case TRIconPlus:
        TRLine(p, 3, 8, 13, 8); TRLine(p, 8, 3, 8, 13); break;
      case TRIconMinus:
        TRLine(p, 3, 8, 13, 8); break;
      case TRIconAttach:
        [p moveToPoint: NSMakePoint(10.5, 6)];
        [p lineToPoint: NSMakePoint(10.5, 11.5)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(8.25, 11.5) radius: 2.25 startAngle: 0 endAngle: 180];
        [p lineToPoint: NSMakePoint(6, 4.5)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(7.5, 4.5) radius: 1.5 startAngle: 180 endAngle: 360];
        [p lineToPoint: NSMakePoint(9, 10.5)];
        break;
      case TRIconGrid:
        /* Four tiles: a grid view. */
        [p appendBezierPathWithRoundedRect: NSMakeRect(2.75, 2.75, 4.25, 4.25) xRadius: 1 yRadius: 1];
        [p appendBezierPathWithRoundedRect: NSMakeRect(9, 2.75, 4.25, 4.25) xRadius: 1 yRadius: 1];
        [p appendBezierPathWithRoundedRect: NSMakeRect(2.75, 9, 4.25, 4.25) xRadius: 1 yRadius: 1];
        [p appendBezierPathWithRoundedRect: NSMakeRect(9, 9, 4.25, 4.25) xRadius: 1 yRadius: 1];
        break;
      case TRIconList:
        /* Rows: a list view. */
        for (int i = 0; i < 3; i++)
          {
            CGFloat y = 4 + 4 * i;
            TRLine(p, 3, y, 3.6, y);
            TRLine(p, 6, y, 13, y);
          }
        break;
      case TRIconFilter:
        {
          /* A funnel. */
          const CGFloat f[] = { 2.5, 12.5, 13.5, 12.5, 9.25, 7.5, 9.25, 3, 6.75, 4.25, 6.75, 7.5, 2.5, 12.5 };
          TRPolyline(p, 7, f);
          break;
        }
      case TRIconPicture:
        {
          /* A framed picture: a sun and hills. */
          [p appendBezierPathWithRoundedRect: NSMakeRect(2.5, 3, 11, 10) xRadius: 1.5 yRadius: 1.5];
          const CGFloat hills[] = { 2.5, 5, 6, 8.5, 8.5, 6.5, 10.5, 8, 13.5, 5 };
          TRPolyline(p, 5, hills);
          [p appendBezierPathWithOvalInRect: NSMakeRect(9, 9, 2, 2)];
          break;
        }
      case TRIconFlag:
        {
          /* A pole and a pennant with a notched tail (needs attention). */
          TRLine(p, 4, 2.5, 4, 13.5);
          const CGFloat f[] = { 4, 13.5, 12.5, 13.5, 10.25, 10.75, 12.5, 8, 4, 8 };
          TRPolyline(p, 5, f);
          break;
        }
      case TRIconCopy:
        /* Two sheets, the front one at the bottom left (copy). */
        [p appendBezierPathWithRoundedRect: NSMakeRect(2.75, 2.75, 7.5, 8.5) xRadius: 1.5 yRadius: 1.5];
        [p moveToPoint: NSMakePoint(5.75, 13.25)];
        [p lineToPoint: NSMakePoint(11.75, 13.25)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(11.75, 11.75) radius: 1.5 startAngle: 90 endAngle: 0 clockwise: YES];
        [p lineToPoint: NSMakePoint(13.25, 5.75)];
        break;
      case TRIconPencil:
        {
          /* A pencil at 45 degrees: the body, the cut point, a band at the
             eraser end (edit). */
          /* Outline: tip at (2.5, 2.5); the body runs up and right. */
          const CGFloat o[] = { 2.5, 2.5, 3.25, 5.75, 11, 13.5, 13.5, 11, 5.75, 3.25, 2.5, 2.5 };
          TRPolyline(p, 6, o);
          TRLine(p, 3.25, 5.75, 5.75, 3.25);   /* where the cut point starts */
          TRLine(p, 9.5, 12, 12, 9.5);         /* the band by the end */
          break;
        }
      case TRIconOpenMenu:
        TRLine(p, 3, 4, 13, 4); TRLine(p, 3, 8, 13, 8); TRLine(p, 3, 12, 13, 12); break;
      case TRIconSidebarShow:
        /* A window with a pane at the start. */
        [p appendBezierPathWithRoundedRect: NSMakeRect(2.75, 3.25, 10.5, 9.5) xRadius: 1.5 yRadius: 1.5];
        TRLine(p, 6.5, 3.25, 6.5, 12.75);
        break;
      case TRIconBold:
        /* A heavy B: a stem and two bowls. */
        [p setLineWidth: 2.2];
        [p moveToPoint: NSMakePoint(4.5, 2.75)];
        [p lineToPoint: NSMakePoint(4.5, 13.25)];
        [p lineToPoint: NSMakePoint(8.5, 13.25)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(8.5, 10.75) radius: 2.5 startAngle: 90 endAngle: 270 clockwise: YES];
        [p lineToPoint: NSMakePoint(4.5, 8.25)];
        [p moveToPoint: NSMakePoint(8.5, 8.25)];
        [p lineToPoint: NSMakePoint(9, 8.25)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(9, 5.5) radius: 2.75 startAngle: 90 endAngle: 270 clockwise: YES];
        [p lineToPoint: NSMakePoint(4.5, 2.75)];
        break;
      case TRIconItalic:
        TRLine(p, 7, 13, 12.5, 13);
        TRLine(p, 3.5, 3, 9, 3);
        TRLine(p, 9.75, 13, 6.25, 3);
        break;
      case TRIconUnderline:
        [p moveToPoint: NSMakePoint(4.5, 13)];
        [p lineToPoint: NSMakePoint(4.5, 8.5)];
        [p appendBezierPathWithArcWithCenter: NSMakePoint(8, 8.5) radius: 3.5 startAngle: 180 endAngle: 360];
        [p lineToPoint: NSMakePoint(11.5, 13)];
        TRLine(p, 3.5, 2.5, 12.5, 2.5);
        break;
      case TRIconListBullet:
        for (int i = 0; i < 3; i++)
          {
            CGFloat y = 12 - 4 * i;
            [p appendBezierPathWithOvalInRect: NSMakeRect(2.6, y - 0.4, 0.8, 0.8)];
            TRLine(p, 6, y, 13.5, y);
          }
        break;
      case TRIconListNumbered:
        /* 1, 2 and 3 drawn as strokes, beside three lines. */
        TRLine(p, 3, 10.5, 3, 13.5); TRLine(p, 2.2, 12.8, 3, 13.5);
        { const CGFloat two[] = { 2, 9, 4, 9, 4, 8, 2, 7, 2, 6, 4, 6 }; TRPolyline(p, 6, two); }
        { const CGFloat three[] = { 2, 4.5, 4, 4.5, 3, 3.25, 4, 2.25, 4, 1.5, 2, 1.5 }; TRPolyline(p, 6, three); }
        TRLine(p, 6, 12, 13.5, 12); TRLine(p, 6, 7.5, 13.5, 7.5); TRLine(p, 6, 3, 13.5, 3);
        break;
      case TRIconLink:
        {
          /* Two chain links at 45 degrees. */
          NSBezierPath *l = [NSBezierPath bezierPath];
          [l appendBezierPathWithRoundedRect: NSMakeRect(1.5, 6, 7.5, 4) xRadius: 2 yRadius: 2];
          [l appendBezierPathWithRoundedRect: NSMakeRect(7, 6, 7.5, 4) xRadius: 2 yRadius: 2];
          NSAffineTransform *rt = [NSAffineTransform transform];
          [rt translateXBy: 8 yBy: 8];
          [rt rotateByDegrees: 45];
          [rt translateXBy: -8 yBy: -8];
          [l transformUsingAffineTransform: rt];
          [p appendBezierPath: l];
          break;
        }
      case TRIconQuote:
        [p setLineWidth: 2];
        TRLine(p, 3, 3, 3, 13);
        [p stroke];
        p = [NSBezierPath bezierPath];
        [p setLineWidth: 1.5];
        [p setLineCapStyle: NSLineCapStyleRound];
        TRLine(p, 6.5, 12, 13.5, 12); TRLine(p, 6.5, 8, 13.5, 8); TRLine(p, 6.5, 4, 11, 4);
        break;
      default:
        break;
    }
  if (fill) [p fill]; else [p stroke];
  [gc restoreGraphicsState];
  return YES;
}
@end

static char kTRIconSymbolicKey;

NSImage *TRIconVectorImage(NSString *icon, CGFloat size, BOOL mirrored)
{
  int k = TRIconKindForName(icon);
  if (k < 0) return nil;
  if (size <= 0) size = 13;
  TRIconRep *rep = [[TRIconRep alloc] init];
  rep->_kind = k;
  rep->_mirrored = mirrored && TRIconIsDirectional(k);
  [rep setSize: NSMakeSize(size, size)];
  NSImage *img = [[NSImage alloc] initWithSize: NSMakeSize(size, size)];
  [img addRepresentation: rep];
  if ([img respondsToSelector: @selector(setTemplate:)]) [(id<TRTemplateImage>)img setTemplate: YES];   /* macOS tints it */
  /* A shape to tint, as a theme's symbolic image is: an icon label draws
     it in its CSS colour or the text colour as resolved when it draws
     (it was drawn as cached, black on Adwaita's dark window). */
  objc_setAssociatedObject(img, &kTRIconSymbolicKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  return img;
}


BOOL TRIconImageIsSymbolic(NSImage *image)
{
  return image != nil && [objc_getAssociatedObject(image, &kTRIconSymbolicKey) boolValue];
}

/* Names the theme lacks, remembered (0.14, GNUstep): GNUstep doesn't
   remember a miss, so each +imageNamed: miss searched the disk again,
   about 12 ms, on every build and resize (mail-client, Mail under
   Cromatica). A theme change starts afresh, and so does registering any
   image by name (-[NSImage setName:], wrapped once here: it calls the
   original, then forgets), so an image an app names later is found.
   TRIconForgetMissingNames() does it by hand (images added another way).
   Hits aren't kept here: AppKit keeps them. Cocoa remembers misses
   itself: nothing is cached there. */
static NSMutableSet *gTRMissingImages;
static NSString *gTRMissingTheme;

#ifdef GNUSTEP
static IMP gTROrigSetName;
static BOOL TRSetNameForgetting(id self, SEL _cmd, NSString *name)
{
  BOOL ok = ((BOOL (*)(id, SEL, NSString *))gTROrigSetName)(self, _cmd, name);
  if (name != nil) TRIconForgetMissingNames();
  return ok;
}

static void TRWatchImageNames(void)
{
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    Method m = class_getInstanceMethod([NSImage class], @selector(setName:));
    if (m != NULL) gTROrigSetName = method_setImplementation(m, (IMP)TRSetNameForgetting);
  });
}
#endif

static NSString *TRIconThemeKey(void)
{
#ifdef GNUSTEP
  return [[GSTheme theme] name] ?: @"";
#else
  return @"";
#endif
}

static NSImage *TRThemeImageNamed(NSString *name)
{
  if ([name length] == 0) return nil;
#ifndef GNUSTEP
  return [NSImage imageNamed: name];
#else
  TRWatchImageNames();
  @synchronized ([NSImage class])
    {
      NSString *theme = TRIconThemeKey();
      if (gTRMissingImages == nil || ![theme isEqualToString: gTRMissingTheme])
        {
          gTRMissingImages = [NSMutableSet set];
          gTRMissingTheme = [theme copy];
        }
      if ([gTRMissingImages containsObject: name]) return nil;
    }
  NSImage *img = [NSImage imageNamed: name];
  if (img == nil)
    @synchronized ([NSImage class]) { [gTRMissingImages addObject: name]; }
  return img;
#endif
}

void TRIconForgetMissingNames(void)
{
  @synchronized ([NSImage class])
    {
      gTRMissingImages = nil;
      gTRMissingTheme = nil;
    }
}

NSImage *TRIconImage(NSString *icon, CGFloat size, BOOL mirrored)
{
  if ([icon length] == 0) return nil;
  int k = TRIconKindForName(icon);
  NSImage *themed = nil;
  if (k >= 0)
    {
      NSString *sym = kTRIconSymbolic[k];
      if (mirrored && TRIconIsDirectional(k)) themed = TRThemeImageNamed([sym stringByAppendingString: @"-rtl"]);
      if (themed == nil) themed = TRThemeImageNamed(sym);
    }
  else
    {
      /* Any other name is the theme's: GNOME symbolic names as written
         (mail-attachment-symbolic) or without the suffix. */
      themed = TRThemeImageNamed(icon);
      if (themed == nil && ![icon hasSuffix: @"-symbolic"])
        themed = TRThemeImageNamed([icon stringByAppendingString: @"-symbolic"]);
      if (themed == nil) return nil;
    }
  if (themed != nil && k >= 0 && size > 0)
    {
      /* A theme's raster drawn much larger than it is (a 16px symbolic
         in a 64px empty state) is blurry: our vector draws crisp at any
         size. Theme vectors (non-bitmap reps) are kept. */
      CGFloat scale = 1;
      NSScreen *scr = [NSScreen mainScreen];
      if ([scr respondsToSelector: @selector(backingScaleFactor)]) scale = MAX(1, [scr backingScaleFactor]);
      CGFloat best = 0;
      BOOL vector = NO;
      Class cached = NSClassFromString(@"NSCachedImageRep");   /* deprecated on macOS */
      for (NSImageRep *r in [themed representations])
        {
          if (![r isKindOfClass: [NSBitmapImageRep class]] && !(cached && [r isKindOfClass: cached])) { vector = YES; break; }
          best = MAX(best, (CGFloat)[r pixelsWide]);
        }
      if (!vector && best > 0 && best * 1.25 < size * scale) return TRIconVectorImage(icon, size, mirrored);
    }
  if (themed != nil)
    {
      /* A new image sharing the theme's representations, at our size: a
         copy of an image whose content is a cached rep is empty on GNUstep,
         and resizing the named image itself would change it for everyone. */
      NSSize sz = size > 0 ? NSMakeSize(size, size) : [themed size];
      NSImage *c = [[NSImage alloc] initWithSize: sz];
      [c addRepresentations: [themed representations]];
      BOOL tmpl = [themed respondsToSelector: @selector(isTemplate)] && [(id<TRTemplateImage>)themed isTemplate];
      if (tmpl && [c respondsToSelector: @selector(setTemplate:)])
        [(id<TRTemplateImage>)c setTemplate: YES];
      /* A GNOME symbolic image (our kinds' names are all -symbolic, and so
         is any name we found by adding the suffix) is a shape to tint. */
      BOOL symbolic = tmpl || k >= 0 || [icon hasSuffix: @"-symbolic"] || TRThemeImageNamed(icon) == nil;
      if (symbolic) objc_setAssociatedObject(c, &kTRIconSymbolicKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      return c;
    }
  return TRIconVectorImage(icon, size, mirrored);
}

/* Tinted masks built (tests count them). */
static NSUInteger gTRIconMaskBuilds;

/* Masks shared between views: every row's icon view of one icon draws the
   same tinted shape. TRIconImage() makes a new NSImage per call, sharing
   the theme image's representations, so a mask's owner is the first
   representation (held by the entry, so its address can't be reused while
   cached); our vector icons get a new representation per call, so theirs
   is the shape itself, by name (mail-client: keyed by the representation,
   each rebuilt row made a mask of its own, up to the cache's 256). The
   key adds the tint as resolved and the drawn size. */
static TRRecentCache *gTRIconMasks;
/* Also TRDrawTemplateTinted's cache key (TRLoader.m; private, not in
   TRIcon.h). */
id TRIconShapeOwner(NSImage *img);
id TRIconShapeOwner(NSImage *img)
{
  NSImageRep *rep = [[img representations] firstObject];
  if ([rep isKindOfClass: [TRIconRep class]])
    {
      TRIconRep *v = (TRIconRep *)rep;
      return [NSString stringWithFormat: @"vector:%d:%d", v->_kind, (int)v->_mirrored];
    }
  return rep;
}
/* One image per icon shape and size, for controls that only draw it (a
   view-switcher's segments; private, not in TRIcon.h). On GNUstep a drawn
   image keeps a cached copy with a graphics context of its own while it
   lives, so a new image per segment kept two contexts per icon segment
   for as long as the control did (Adwaita, which draws the icons). The
   key is the shape (TRIconShapeOwner: the theme's representation, held by
   the cached image so its address can't be reused, or our vector icon by
   name), so a theme change, which brings new representations, gets new
   images. Callers mustn't change the image (size, template). */
NSImage *TRIconSharedImage(NSString *icon, CGFloat size, BOOL mirrored);
NSImage *TRIconSharedImage(NSString *icon, CGFloat size, BOOL mirrored)
{
  static NSMutableDictionary *shared;
  NSImage *fresh = TRIconImage(icon, size, mirrored);
  if (fresh == nil) return nil;
  id owner = TRIconShapeOwner(fresh);
  if (owner == nil) return fresh;
  NSString *key = [owner isKindOfClass: [NSString class]]
    ? [NSString stringWithFormat: @"%@|%.1f|%d", owner, size, (int)mirrored]
    : [NSString stringWithFormat: @"%p|%.1f|%d", (void *)owner, size, (int)mirrored];
  if (shared == nil) shared = [NSMutableDictionary dictionary];
  NSImage *have = shared[key];
  if (have != nil) return have;
  if ([shared count] >= 128) [shared removeAllObjects];
  shared[key] = fresh;
  return fresh;
}

static NSString *TRIconMaskKey(id owner, NSString *tintKey, NSSize d)
{
  if (owner == nil) return nil;
  if ([owner isKindOfClass: [NSString class]])
    return [NSString stringWithFormat: @"%@|%@|%.1fx%.1f", owner, tintKey, d.width, d.height];
  return [NSString stringWithFormat: @"%p|%@|%.1fx%.1f", (void *)owner, tintKey, d.width, d.height];
}
NSUInteger TRIconMaskBuildCount(void) { return gTRIconMaskBuilds; }

/* A colour as resolved now (a system colour follows the appearance), for
   comparing against the one a cached mask was made in. */
static NSString *TRIconTintKey(NSColor *c)
{
#ifdef GNUSTEP
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  NSColor *rgb = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  if (rgb == nil) return [c description];
  return [NSString stringWithFormat: @"%.4f %.4f %.4f %.4f", [rgb redComponent], [rgb greenComponent],
                   [rgb blueComponent], [rgb alphaComponent]];
}

@implementation TRIconImageView
{
  CGFloat _drawnSize;
  /* The symbolic image in its tint, made once: building one is a new
     image with lockFocus, on GNUstep a new X window (mail-client: on
     every sidebar, toolbar and row repaint). Rebuilt only when the image,
     the colour or the size changes. */
  NSImage *_mask, *_maskSource;
  NSString *_maskTint;
  NSSize _maskSize;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil) _iconOpacity = 1;
  return self;
}

- (void)tr_redrawIconForSize
{
  CGFloat s = floor(MIN(NSWidth([self bounds]), NSHeight([self bounds])));
  if ([_iconName length] == 0 || s < 1 || fabs(s - _drawnSize) < 0.5) return;
  NSImage *img = TRIconImage(_iconName, s, _mirrored);
  if (img != nil)
    {
      _drawnSize = s;
      [self setImage: img];
    }
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  [self tr_redrawIconForSize];
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize:. */
- (void)setFrame:(NSRect)frame
{
  [super setFrame: frame];
  [self tr_redrawIconForSize];
}

- (void)setIconColor:(NSColor *)c
{
  _iconColor = c;
  [self setNeedsDisplay: YES];
}

- (void)setIconOpacity:(CGFloat)o
{
  _iconOpacity = MAX(0, MIN(1, o));
  [self setNeedsDisplay: YES];
}

- (void)drawRect:(NSRect)rect
{
  NSImage *img = [self image];
  if (img == nil) return;
  NSSize is = [img size];
  NSRect b = [self bounds];
  CGFloat k = (is.width > 0 && is.height > 0) ? MIN(NSWidth(b) / is.width, NSHeight(b) / is.height) : 1;
  NSSize d = NSMakeSize(is.width * k, is.height * k);
  NSRect r = NSMakeRect(NSMidX(b) - d.width / 2, NSMidY(b) - d.height / 2, d.width, d.height);
  if (TRIconImageIsSymbolic(img))
    {
      /* The shape in the text colour: fill, keep only where the image is. */
      NSColor *tint = _iconColor ?: [NSColor controlTextColor];
      NSString *tintKey = TRIconTintKey(tint);
      id owner = TRIconShapeOwner(img);
      NSString *sharedKey = TRIconMaskKey(owner, tintKey, d);
      NSArray *shared = sharedKey ? [gTRIconMasks objectForKey: sharedKey] : nil;   /* @[owner, mask] */
      if (_mask != nil && _maskSource == img && NSEqualSizes(_maskSize, d) && [_maskTint isEqualToString: tintKey])
        img = _mask;
      else if (shared != nil && (shared[0] == owner || [shared[0] isEqual: owner]))
        {
          _maskSource = img;
          _maskTint = tintKey;
          _maskSize = d;
          _mask = shared[1];
          img = _mask;
        }
      else
        {
      gTRIconMaskBuilds++;
      NSImage *mask = [[NSImage alloc] initWithSize: d];
      [mask lockFocus];
      [tint set];
      NSRectFill(NSMakeRect(0, 0, d.width, d.height));
#ifdef GNUSTEP
      [img drawInRect: NSMakeRect(0, 0, d.width, d.height) fromRect: NSZeroRect operation: NSCompositeDestinationIn
             fraction: 1 respectFlipped: NO hints: nil];
#else
      [img drawInRect: NSMakeRect(0, 0, d.width, d.height) fromRect: NSZeroRect operation: NSCompositingOperationDestinationIn
             fraction: 1 respectFlipped: NO hints: nil];
#endif
#ifdef GNUSTEP
      /* Kept as a bitmap: an image's focus is an offscreen window with a
         graphics context of its own, which a cached mask held for as long
         as it was cached (mail-client). */
      NSBitmapImageRep *bits = [[NSBitmapImageRep alloc] initWithFocusedViewRect: NSMakeRect(0, 0, d.width, d.height)];
      [mask unlockFocus];
      if (bits != nil)
        {
          mask = [[NSImage alloc] initWithSize: d];
          [mask addRepresentation: bits];
        }
#else
      [mask unlockFocus];
#endif
      _maskSource = img;
      _maskTint = tintKey;
      _maskSize = d;
      _mask = mask;
      if (sharedKey)
        {
          if (gTRIconMasks == nil) { gTRIconMasks = [[TRRecentCache alloc] initWithLimit: 256]; }
          [gTRIconMasks setObject: @[ owner, mask ] forKey: sharedKey];
        }
      img = mask;
        }
    }
#ifdef GNUSTEP
  [img drawInRect: r fromRect: NSZeroRect operation: NSCompositeSourceOver
         fraction: _iconOpacity respectFlipped: YES hints: nil];
#else
  [img drawInRect: r fromRect: NSZeroRect operation: NSCompositingOperationSourceOver
         fraction: _iconOpacity respectFlipped: YES hints: nil];
#endif
}
@end

static char kTRButtonIconKey;
void TRSetButtonIconName(NSButton *button, NSString *icon, BOOL mirrored)
{
  if (button == nil) return;
  objc_setAssociatedObject(button, &kTRButtonIconKey, [icon length] ? @[ icon, @(mirrored) ] : nil,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

NSString *TRButtonIconName(NSButton *button, BOOL *mirrored)
{
  NSArray *v = button ? objc_getAssociatedObject(button, &kTRButtonIconKey) : nil;
  if (mirrored) *mirrored = [v count] == 2 && [v[1] boolValue];
  return [v count] ? v[0] : nil;
}
