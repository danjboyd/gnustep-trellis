/* TRCanvasView.m - <canvas> (see TRCanvasView.h).

   The canvas clips; inside it the camera view fills it, and its bounds
   are the camera: origin the offset, size the canvas's size over the
   scale. The children are the camera view's subviews, at world
   coordinates, so a camera change is one -setBounds: and nothing lays
   out.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRCanvasView.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import <objc/runtime.h>   /* associated objects, on Cocoa too */

#ifdef GNUSTEP
#define TRCanvasSourceOver NSCompositeSourceOver
#ifndef _WIN32
#include <dlfcn.h>
#endif   /* on Windows, GNUstep's headers bring in <windows.h> (GetProcAddress) */
#import <objc/runtime.h>
#else
#define TRCanvasSourceOver NSCompositingOperationSourceOver
#endif

#ifdef GNUSTEP
/* Text in a zoomed canvas, on GNUstep's cairo back end. libs-back draws
   glyphs with the cairo font's own advances (it ignores the layout's),
   and its fonts hint metrics: under a scaled transform each advance is
   rounded to device pixels, so words gain gaps and short labels clip
   (cardtable at 0.8 under Adwaita). So while a canvas draws its world at
   a scale other than 1, glyphs go where the layout put them (the
   advances CairoGState -GSShowGlyphsWithAdvances::: is given, which
   match what Trellis measured), drawn with an unhinted copy of the font
   (cairo_show_glyphs). Everything else, and the canvas at 1, is
   untouched. If the back end isn't the one this expects (no such class,
   method or ivar, or no cairo), nothing is changed. */
typedef struct _cairo_scaled_font TRCairoScaledFont;
typedef struct _cairo_font_face TRCairoFontFace;
typedef struct _cairo_font_options TRCairoFontOptions;
typedef struct { double xx, yx, xy, yy, x0, y0; } TRCairoMatrix;
typedef struct { unsigned long index; double x, y; } TRCairoGlyph;

static struct {
  BOOL tried, ready;
  ptrdiff_t scaledOffset;
  IMP draw;
  TRCairoFontFace *(*getFace)(TRCairoScaledFont *);
  void (*getFontMatrix)(TRCairoScaledFont *, TRCairoMatrix *);
  void (*getCTM)(TRCairoScaledFont *, TRCairoMatrix *);
  TRCairoFontOptions *(*optionsCreate)(void);
  void (*optionsDestroy)(TRCairoFontOptions *);
  void (*getOptions)(TRCairoScaledFont *, TRCairoFontOptions *);
  void (*setHintMetrics)(TRCairoFontOptions *, int);
  void (*setHintStyle)(TRCairoFontOptions *, int);
  TRCairoScaledFont *(*create)(TRCairoFontFace *, const TRCairoMatrix *, const TRCairoMatrix *, const TRCairoFontOptions *);
  void (*destroy)(TRCairoScaledFont *);
  void (*currentPoint)(void *, double *, double *);
  void (*setScaledFont)(void *, TRCairoScaledFont *);
  int (*textToGlyphs)(TRCairoScaledFont *, double, double, const char *, int, TRCairoGlyph **, int *, void *, void *, void *);
  void (*showGlyphs)(void *, const TRCairoGlyph *, int);
  void (*moveTo)(void *, double, double);
  void (*glyphFree)(TRCairoGlyph *);
  IMP show;   /* CairoGState -GSShowGlyphsWithAdvances::: */
} gTRCairo;
/* The advances of the glyphs being shown (set around the original
   -GSShowGlyphsWithAdvances:::, read in -drawGlyphs:length:on:). */
static const NSSize *gTRAdvances;
static size_t gTRAdvanceCount;
static int gTRUnhintedText;   /* > 0 while a scaled canvas world draws */
static char kTRUnhintedFontKey;

/* Owns an unhinted cairo font for one CairoFontInfo (an associated object). */
void TRTemplateForView(NSView *view, TRMarkupElement * __strong *t, TRMarkupDocument * __strong *doc);   /* TRLoader.m */

@interface TRUnhintedFont : NSObject
{
@public
  TRCairoScaledFont *font;
}
@end
@implementation TRUnhintedFont
- (void)dealloc { if (font && gTRCairo.destroy) gTRCairo.destroy(font); }
@end

static void TRDrawGlyphsUnhinted(id self, SEL _cmd, const NSGlyph *glyphs, int length, void *ct)
{
  void (*orig)(id, SEL, const NSGlyph *, int, void *) = (void (*)(id, SEL, const NSGlyph *, int, void *))gTRCairo.draw;
  if (gTRUnhintedText <= 0) { orig(self, _cmd, glyphs, length, ct); return; }
  TRCairoScaledFont **slot = (TRCairoScaledFont **)((char *)(__bridge void *)self + gTRCairo.scaledOffset);
  TRCairoScaledFont *hinted = *slot;
  if (hinted == NULL) { orig(self, _cmd, glyphs, length, ct); return; }
  TRUnhintedFont *u = objc_getAssociatedObject(self, &kTRUnhintedFontKey);
  if (u == nil)
    {
      u = [TRUnhintedFont new];
      TRCairoMatrix fm, ctm;
      gTRCairo.getFontMatrix(hinted, &fm);
      gTRCairo.getCTM(hinted, &ctm);
      TRCairoFontOptions *o = gTRCairo.optionsCreate();
      gTRCairo.getOptions(hinted, o);
      gTRCairo.setHintMetrics(o, 1);   /* CAIRO_HINT_METRICS_OFF */
      gTRCairo.setHintStyle(o, 1);     /* CAIRO_HINT_STYLE_NONE */
      u->font = gTRCairo.create(gTRCairo.getFace(hinted), &fm, &ctm, o);
      gTRCairo.optionsDestroy(o);
      objc_setAssociatedObject(self, &kTRUnhintedFontKey, u, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  if (u->font == NULL) { orig(self, _cmd, glyphs, length, ct); return; }
  /* Glyphs at the layout's advances. */
  if (gTRAdvances != NULL && gTRAdvanceCount == (size_t)length && length > 0)
    {
      unichar chars[length];
      for (int i = 0; i < length; i++) chars[i] = (unichar)glyphs[i];
      NSString *str = [[NSString alloc] initWithCharacters: chars length: length];
      const char *utf8 = [str UTF8String];
      double x0, y0;
      gTRCairo.currentPoint(ct, &x0, &y0);
      TRCairoGlyph *cg = NULL;
      int n = 0;
      if (utf8 && gTRCairo.textToGlyphs(u->font, x0, y0, utf8, -1, &cg, &n, NULL, NULL, NULL) == 0 && n == length)
        {
          double x = x0, y = y0;
          for (int i = 0; i < n; i++)
            {
              cg[i].x = x;
              cg[i].y = y;
              x += gTRAdvances[i].width;
              y -= gTRAdvances[i].height;   /* the text space is flipped here */
            }
          gTRCairo.setScaledFont(ct, u->font);
          gTRCairo.showGlyphs(ct, cg, n);
          gTRCairo.moveTo(ct, x, y);
          gTRCairo.glyphFree(cg);
          return;
        }
      if (cg) gTRCairo.glyphFree(cg);
    }
  *slot = u->font;
  orig(self, _cmd, glyphs, length, ct);
  *slot = hinted;
}

static void TRShowGlyphsWithAdvances(id self, SEL _cmd, const NSGlyph *glyphs, const NSSize *advances, size_t length)
{
  void (*orig)(id, SEL, const NSGlyph *, const NSSize *, size_t) = (void (*)(id, SEL, const NSGlyph *, const NSSize *, size_t))gTRCairo.show;
  if (gTRUnhintedText <= 0) { orig(self, _cmd, glyphs, advances, length); return; }
  const NSSize *savedA = gTRAdvances;
  size_t savedN = gTRAdvanceCount;
  gTRAdvances = advances;
  gTRAdvanceCount = length;
  orig(self, _cmd, glyphs, advances, length);
  gTRAdvances = savedA;
  gTRAdvanceCount = savedN;
}

static BOOL TRSetUpUnhintedText(void);

/* Whether the scaled world's text is drawn unhinted, worked out once.
   --GNU-Debug=TRCanvas logs the outcome (winuitheme: a render alone
   can't show whether the cairo lookup worked or the hinted text stayed). */
static BOOL TRPrepareUnhintedText(void)
{
  if (gTRCairo.tried) return gTRCairo.ready;
  BOOL on = TRSetUpUnhintedText();
  NSDebugLLog(@"TRCanvas", @"<canvas>: zoomed text %@", on ? @"unhinted (cairo found)"
              : @"hinted (TrellisCanvasHintedText set, or cairo or the back end's methods not found)");
  return on;
}

static BOOL TRSetUpUnhintedText(void)
{
  if (gTRCairo.tried) return gTRCairo.ready;
  gTRCairo.tried = YES;
  /* TrellisCanvasHintedText=YES: leave the back end alone (the text then
     draws as libs-back draws it under a scale). */
  if ([[NSUserDefaults standardUserDefaults] boolForKey: @"TrellisCanvasHintedText"]) return NO;
  Class c = NSClassFromString(@"CairoFontInfo");
  SEL sel = NSSelectorFromString(@"drawGlyphs:length:on:");
  Method m = c ? class_getInstanceMethod(c, sel) : NULL;
  Ivar iv = c ? class_getInstanceVariable(c, "_scaled") : NULL;
  Class gs = NSClassFromString(@"CairoGState");
  Method sm = gs ? class_getInstanceMethod(gs, NSSelectorFromString(@"GSShowGlyphsWithAdvances:::")) : NULL;
  if (m == NULL || iv == NULL || sm == NULL) return NO;
#ifdef _WIN32
  /* MSYS2's cairo (winuitheme: there's no dlfcn.h on Windows). */
  HMODULE h = GetModuleHandleA("libcairo-2.dll");
  if (h == NULL) return NO;
#define TRSYM(field, name) gTRCairo.field = (__typeof__(gTRCairo.field))GetProcAddress(h, name); if (gTRCairo.field == NULL) return NO
#else
  void *h = dlopen("libcairo.so.2", RTLD_LAZY | RTLD_NOLOAD);
  if (h == NULL) h = RTLD_DEFAULT;
#define TRSYM(field, name) gTRCairo.field = (__typeof__(gTRCairo.field))dlsym(h, name); if (gTRCairo.field == NULL) return NO
#endif
  TRSYM(getFace, "cairo_scaled_font_get_font_face");
  TRSYM(getFontMatrix, "cairo_scaled_font_get_font_matrix");
  TRSYM(getCTM, "cairo_scaled_font_get_ctm");
  TRSYM(optionsCreate, "cairo_font_options_create");
  TRSYM(optionsDestroy, "cairo_font_options_destroy");
  TRSYM(getOptions, "cairo_scaled_font_get_font_options");
  TRSYM(setHintMetrics, "cairo_font_options_set_hint_metrics");
  TRSYM(setHintStyle, "cairo_font_options_set_hint_style");
  TRSYM(create, "cairo_scaled_font_create");
  TRSYM(destroy, "cairo_scaled_font_destroy");
  TRSYM(currentPoint, "cairo_get_current_point");
  TRSYM(setScaledFont, "cairo_set_scaled_font");
  TRSYM(textToGlyphs, "cairo_scaled_font_text_to_glyphs");
  TRSYM(showGlyphs, "cairo_show_glyphs");
  TRSYM(moveTo, "cairo_move_to");
  TRSYM(glyphFree, "cairo_glyph_free");
#undef TRSYM
  gTRCairo.scaledOffset = ivar_getOffset(iv);
  gTRCairo.draw = method_setImplementation(m, (IMP)TRDrawGlyphsUnhinted);
  gTRCairo.show = method_setImplementation(sm, (IMP)TRShowGlyphsWithAdvances);
  gTRCairo.ready = YES;
  return YES;
}
#endif

static const NSTimeInterval kTRCanvasGlide = 0.25;

/* The camera view: flipped, so world y runs down as in the box model. */
@interface TRCanvasWorld : NSView
@property (nonatomic, weak) TRCanvasView *canvas;
@end
@interface TRCanvasView (TRConnectorDrawing)
- (void)drawConnectorsInWorldRect:(NSRect)r;
@end
#ifdef GNUSTEP
/* Under the scaled world view a drawn rect converted level by level can
   miss a child's invalid rect by a rounding error; NSView then leaves the
   child marked and later draws it alone, without what's behind it (text
   drawn twice, bold and smeared; a child behind another drawn in front:
   Card Table at 0.84, 0.76, 0.71). After a draw into the window, a view
   whose invalid rect the drawn rect covers to within 0.01 unit (the misses are around 1e-13;
   older libs-gui has no slack at all, newer 1e-9 of the magnitude), and
   none of whose subviews is still marked, is unmarked. Returns whether v
   stays marked. */
static Ivar gTRInvalidRectIvar;
static BOOL TRUnmarkDrawn(NSView *v, NSRect r)
{
  BOOL childMarked = NO;
  for (NSView *sub in [v subviews])
    {
      if (![sub needsDisplay]) continue;
      /* Nothing of it to draw (an empty or hidden label beside a card's
         text): its mark doesn't hold its parent's (cardtable: the card
         was drawn again alone). Shown or grown later, it marks itself,
         and marking walks up through every ancestor. */
      if ([sub isHidden] || NSIsEmptyRect([sub visibleRect])) continue;
      NSRect isect = NSIntersectionRect(r, [sub frame]);
      if (NSIsEmptyRect(isect)) { childMarked = YES; continue; }
      if (TRUnmarkDrawn(sub, [sub convertRect: isect fromView: v])) childMarked = YES;
    }
  if (![v needsDisplay]) return NO;
  if (childMarked || gTRInvalidRectIvar == NULL || [v isHiddenOrHasHiddenAncestor]) return YES;
  NSRect invalid = *(NSRect *)((char *)(__bridge void *)v + ivar_getOffset(gTRInvalidRectIvar));
  NSRect needed = NSIntersectionRect(invalid, [v visibleRect]);
  if (NSIsEmptyRect(needed) || NSContainsRect(NSInsetRect(r, -0.01, -0.01), needed))
    {
      [v setNeedsDisplay: NO];
      return NO;
    }
  return YES;
}
#endif

@implementation TRCanvasWorld
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r { [_canvas drawConnectorsInWorldRect: r]; }
- (BOOL)isOpaque { return NO; }
#ifdef GNUSTEP
/* Scaled: its text draws unhinted (see TRDrawGlyphsUnhinted). */
- (BOOL)tr_scaled { return fabs(NSWidth([self bounds]) - NSWidth([self frame])) > 0.001; }
- (void)displayRectIgnoringOpacity:(NSRect)r inContext:(NSGraphicsContext *)ctx
{
  BOOL on = [self tr_scaled] && TRPrepareUnhintedText();
  if (on) gTRUnhintedText++;
  [super displayRectIgnoringOpacity: r inContext: ctx];
  if (on) gTRUnhintedText--;
  /* Only a draw into the window clears marks (as NSView's own). */
  NSWindow *w = [self window];
  /* At any scale: unscaled, a child with nothing to draw still kept its
     card marked (no second draw then, but a pass over it each time). */
  if (w != nil && (ctx == nil || ctx == [w graphicsContext]))
    {
      if (gTRInvalidRectIvar == NULL) gTRInvalidRectIvar = class_getInstanceVariable([NSView class], "_invalidRect");
      TRUnmarkDrawn(self, NSIntersectionRect(r, [self visibleRect]));
    }
}
- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)r
{
  BOOL on = [self tr_scaled] && TRPrepareUnhintedText();
  if (on) gTRUnhintedText++;
  [super displayIfNeededInRectIgnoringOpacity: r];
  if (on) gTRUnhintedText--;
}
#endif
@end

/* While moving (camera-snapshot="moving"): the picture taken at the
   start, drawn where the camera now puts it. */
@interface TRCanvasSnapshot : NSView
@property (nonatomic, strong) NSBitmapImageRep *rep;
@property (nonatomic) TRCanvasCamera taken;
@property (nonatomic) TRCanvasCamera now;
@end
@implementation TRCanvasSnapshot
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r
{
  if (_rep == nil || _taken.scale <= 0) return;
  CGFloat k = _now.scale / _taken.scale;
  NSSize s = [self bounds].size;
  NSRect dst = NSMakeRect((_taken.offset.x - _now.offset.x) * _now.scale,
                          (_taken.offset.y - _now.offset.y) * _now.scale,
                          s.width * k, s.height * k);
  [_rep drawInRect: dst fromRect: NSZeroRect operation: TRCanvasSourceOver fraction: 1 respectFlipped: YES hints: nil];
}
@end

/* ---- Drag model ---- */

@interface TRCanvasGuide ()
@property (nonatomic, readwrite) BOOL vertical;
@property (nonatomic, readwrite) CGFloat position, from, to;
@property (nonatomic, readwrite, copy) NSString *siblingKey;
@end
@implementation TRCanvasGuide
- (NSString *)description
{
  return [NSString stringWithFormat: @"<guide %@=%g %g..%g %@>", _vertical ? @"x" : @"y", _position, _from, _to, _siblingKey];
}
@end

@interface TRCanvasDrag ()
@property (nonatomic, readwrite) TRCanvasDragPhase phase;
@property (nonatomic, readwrite, copy) NSString *key;
@property (nonatomic, readwrite, copy) NSArray<NSString *> *keys;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSValue *> *proposedPositions;
@property (nonatomic, readwrite, copy) NSDictionary<NSString *, NSValue *> *startPositions;
@property (nonatomic, readwrite) BOOL snapped;
@property (nonatomic, readwrite, copy) NSArray<TRCanvasGuide *> *guides;
@property (nonatomic, readwrite, copy) NSString *dropTargetKey;
@end
@implementation TRCanvasDrag
- (NSPoint)proposedPosition { return [_proposedPositions[_key] pointValue]; }
@end

/* A --tr-* colour (the active pack's, else Trellis's default). */
static NSColor *TRCanvasToken(NSString *token, NSColor *fallback)
{
  NSString *c = [TRRolePack themeTokensForActiveTheme][token] ?: [TRMarkupDocument builtinCustomProperties][token];
  return (c ? TRColorFromCSS(c) : nil) ?: fallback;
}

/* Under the children: the snap grid while dragging. Over them: selection
   rings, the drop target, the marquee and the guides. Neither takes
   clicks. Both draw in the canvas's coordinates. */
/* Overlays that keep their screen size: an unscaled layer over the
   world. Only its subviews take clicks. */
@interface TRCanvasPins : NSView
@end
@implementation TRCanvasPins
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { NSView *h = [super hitTest: p]; return h == self ? nil : h; }
@end

/* A template for virtual items: a <template> element or a factory, and
   its pool of views to reuse. */
@interface TRCanvasTemplate : NSObject
{
@public
  TRMarkupElement *element;
  TRMarkupDocument *document;
  NSView *(^factory)(void);
  NSMutableArray<NSView *> *pool;
}
@end
@implementation TRCanvasTemplate
@end

@interface TRCanvasConnector : NSObject
{
@public
  NSString *from, *to;
  BOOL dashed;
  NSColor *colour;
  CGFloat width;
  SEL action;
}
@end
@implementation TRCanvasConnector
@end

@interface TRCanvasAnchorSpec : NSObject
@property (nonatomic, copy) NSString *anchorKey;
@property (nonatomic) TRCanvasAnchor at;
@property (nonatomic) NSPoint offset;
@property (nonatomic) BOOL scales;
@end
@implementation TRCanvasAnchorSpec
@end

@interface TRCanvasView (TRCanvasLayers)
- (void)drawOverlayInRect:(NSRect)r;
- (void)drawUnderlayInRect:(NSRect)r;
@end

@interface TRCanvasLayer : NSView
@property (nonatomic, weak) TRCanvasView *canvas;
@property (nonatomic) BOOL over;
@end

@implementation TRCanvasView
{
  TRCanvasWorld *_world;
  TRCanvasCamera _camera;
  NSMutableDictionary<NSString *, NSView *> *_children;
  NSMutableArray<NSString *> *_order;
  /* Each key's place in _order as a number that only grows, for the
     stacking comparison (indexOfObject: made one add n squared:
     cardtable, 300 cards). */
  NSMutableDictionary<NSString *, NSNumber *> *_seq;
  NSUInteger _nextSeq;
  NSMapTable<NSView *, NSString *> *_keyOfView;
  /* A glide of the camera or of children. */
  NSTimer *_timer;
  NSTimeInterval _start;
  TRCanvasCamera _from, _to;
  BOOL _cameraGliding;
  int _glideAction;   /* at the end of a camera glide: 0 none, 1 pan, 2 zoom */
  NSMutableDictionary<NSString *, NSArray *> *_glides;   /* key -> @[from, to] (NSValue points) */
  /* Background drag, and a moving snapshot. */
  BOOL _panning;
  NSPoint _lastDrag;
  /* Press, drag, selection. */
  enum { TRPressNone, TRPressBackground, TRPressMarquee, TRPressChild } _press;
  NSString *_pressKey;
  NSPoint _pressPoint;             /* canvas coordinates */
  NSArray<NSString *> *_selected;
  NSArray<NSString *> *_marqueeBase;
  NSRect _marquee;                 /* world */
  TRCanvasDrag *_drag;
  BOOL _dragRefused;
  NSArray<NSView *> *_stackBeforeDrag;
  NSMutableDictionary<NSString *, TRCanvasAnchorSpec *> *_anchors;   /* overlay key -> where */
  NSMutableDictionary<NSString *, NSNumber *> *_z;
  NSMutableSet<NSString *> *_mouseIgnored;
  NSMutableDictionary<NSString *, TRCanvasConnector *> *_connectors;
  NSMutableArray<NSString *> *_connectorOrder;
  NSString *_pressConnector;
  TRCanvasPins *_pins;
  NSArray<NSNumber *> *_thresholds;   /* cached; nil: work it out */
  /* Virtual items. */
  NSArray<NSString *> *_vKeys;
  NSMutableArray<NSValue *> *_vFrames;
  NSArray<NSNumber *> *_vSource;   /* each entry's index in the data source */
  NSDictionary<NSString *, NSNumber *> *_vIndex;
  NSMutableDictionary<NSString *, TRCanvasTemplate *> *_templates;
  NSMapTable<NSView *, NSString *> *_viewTemplate;
  NSMutableSet<NSString *> *_realized;
  BOOL _realizing;
  CGFloat _thresholdScale;            /* the scale the children last saw */   /* the world's subviews, back to front, before the dragged ones came up */
  TRCanvasLayer *_under, *_over;
  TRCanvasSnapshot *_snapshot;
  NSTimer *_restTimer;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _camera = TRMakeCanvasCamera(0, 0, 1);
      _thresholdScale = 1;
      _overscan = 200;
      _templates = [NSMutableDictionary dictionary];
      _viewTemplate = [NSMapTable weakToStrongObjectsMapTable];
      _realized = [NSMutableSet set];
      _minZoom = 0.1;
      _maxZoom = 4;
      _children = [NSMutableDictionary dictionary];
      _order = [NSMutableArray array];
      _seq = [NSMutableDictionary dictionary];
      _keyOfView = [NSMapTable weakToStrongObjectsMapTable];
      _glides = [NSMutableDictionary dictionary];
      _selected = @[];
      _snapsToGuides = YES;
      _under = [[TRCanvasLayer alloc] initWithFrame: [self bounds]];
      _under.canvas = self;
      [self addSubview: _under];
      _world = [[TRCanvasWorld alloc] initWithFrame: [self bounds]];
      _world.canvas = self;
      _connectors = [NSMutableDictionary dictionary];
      _connectorOrder = [NSMutableArray array];
      [self addSubview: _world];
      _anchors = [NSMutableDictionary dictionary];
      _z = [NSMutableDictionary dictionary];
      _mouseIgnored = [NSMutableSet set];
      _pins = [[TRCanvasPins alloc] initWithFrame: [self bounds]];
      [self addSubview: _pins];
      _over = [[TRCanvasLayer alloc] initWithFrame: [self bounds]];
      _over.canvas = self;
      _over.over = YES;
      [self addSubview: _over];
      [self setAutoresizesSubviews: NO];
      [self applyCamera];
    }
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_restTimer invalidate];
}

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)isOpaque { return _backgroundColor != nil && [_backgroundColor alphaComponent] >= 1; }

void TRRefreshVeils(NSView *v);   /* TRBoxView.m */
/* background-color from the element's CSS (0.14), whoever made the
   canvas: it wins over a colour set in code (a registered element's
   factory) and follows classes and styles set from code; with none, the
   code's colour comes back. */
static char kTRCanvasCodeBackgroundKey, kTRCanvasCSSBackgroundKey;
- (void)trellisApplyDeclarations:(NSDictionary<NSString *, NSString *> *)decls
{
  NSString *bg = decls[@"background-color"] ?: decls[@"background"];
  NSColor *c = bg ? TRColorFromCSS(bg) : nil;
  BOOL fromCSS = [objc_getAssociatedObject(self, &kTRCanvasCSSBackgroundKey) boolValue];
  if (c != nil)
    {
      if (!fromCSS)
        {
          objc_setAssociatedObject(self, &kTRCanvasCodeBackgroundKey, _backgroundColor ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
          objc_setAssociatedObject(self, &kTRCanvasCSSBackgroundKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
      [self tr_setBackgroundColor: c];
    }
  else if (fromCSS)
    {
      id code = objc_getAssociatedObject(self, &kTRCanvasCodeBackgroundKey);
      objc_setAssociatedObject(self, &kTRCanvasCSSBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      objc_setAssociatedObject(self, &kTRCanvasCodeBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [self tr_setBackgroundColor: code == [NSNull null] ? nil : code];
    }
}

/* Code setting the colour while CSS gives one: the code's colour is the
   one to put back when the CSS goes; the CSS's stays shown. */
- (void)setBackgroundColor:(NSColor *)c
{
  if ([objc_getAssociatedObject(self, &kTRCanvasCSSBackgroundKey) boolValue])
    {
      objc_setAssociatedObject(self, &kTRCanvasCodeBackgroundKey, c ?: (id)[NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      return;
    }
  [self tr_setBackgroundColor: c];
}

- (void)tr_setBackgroundColor:(NSColor *)c
{
  _backgroundColor = [c copy];
  TRRefreshVeils(self);   /* faded children fade toward the new colour */
  [self setNeedsDisplay: YES];
}

- (void)drawRect:(NSRect)r
{
  if (_backgroundColor == nil) return;
  [_backgroundColor set];
  NSRectFillUsingOperation(r, TRCanvasSourceOver);
}
- (NSView *)worldView { return _world; }

/* ---- Camera ---- */

- (CGFloat)clampScale:(CGFloat)s
{
  CGFloat lo = _minZoom > 0 ? _minZoom : 0.01, hi = _maxZoom >= lo ? _maxZoom : lo;
  if (!(s > 0)) s = 1;
  return MAX(lo, MIN(hi, s));
}

- (void)applyCamera
{
  NSRect b = [self bounds];
  [_world setFrame: b];
  CGFloat s = _camera.scale;
  [_world setBounds: NSMakeRect(_camera.offset.x, _camera.offset.y, NSWidth(b) / s, NSHeight(b) / s)];
  [_world setNeedsDisplay: YES];
  [_under setFrame: b];
  [_over setFrame: b];
  [_pins setFrame: b];
  [self placeOverlaysAnchoredTo: nil screenOnly: YES];
  if (_dataSource) [self updateRealization];
  [self checkZoomThresholds];
  [_over setNeedsDisplay: YES];
  if (_snapGrid > 0 && _drag) [_under setNeedsDisplay: YES];
  if (_snapshot)
    {
      _snapshot.now = _camera;
      [_snapshot setNeedsDisplay: YES];
    }
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize: (found by
   cardtable: the world kept its 100x100 init size). */
- (void)setFrame:(NSRect)frame
{
  [super setFrame: frame];
  if (_snapshot) [_snapshot setFrame: [self bounds]];
  [self applyCamera];
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  if (_snapshot) [_snapshot setFrame: [self bounds]];
  [self applyCamera];
}

- (TRCanvasCamera)camera { return _camera; }

- (void)setCamera:(TRCanvasCamera)camera
{
  [self stopCameraGlide];
  camera.scale = [self clampScale: camera.scale];
  _camera = camera;
  [self applyCamera];
}

- (void)setCamera:(TRCanvasCamera)camera animated:(BOOL)animated
{
  camera.scale = [self clampScale: camera.scale];
  if (!animated || [TRBoxView reducesMotion] || [self window] == nil)
    {
      [self setCamera: camera];
      return;
    }
  _from = _camera;
  _to = camera;
  _cameraGliding = YES;
  [self startTimer];
}

- (void)setMinZoom:(CGFloat)z { _minZoom = z; [self setCamera: _camera]; }
- (void)setMaxZoom:(CGFloat)z { _maxZoom = z; [self setCamera: _camera]; }

- (NSRect)visibleWorldRect
{
  NSRect b = [self bounds];
  return NSMakeRect(_camera.offset.x, _camera.offset.y, NSWidth(b) / _camera.scale, NSHeight(b) / _camera.scale);
}

- (NSPoint)worldPointForCanvasPoint:(NSPoint)p
{
  return NSMakePoint(_camera.offset.x + p.x / _camera.scale, _camera.offset.y + p.y / _camera.scale);
}

- (NSPoint)canvasPointForWorldPoint:(NSPoint)p
{
  return NSMakePoint((p.x - _camera.offset.x) * _camera.scale, (p.y - _camera.offset.y) * _camera.scale);
}

- (void)panBy:(NSSize)d
{
  TRCanvasCamera c = _camera;
  c.offset.x -= d.width / c.scale;
  c.offset.y -= d.height / c.scale;
  [self setCamera: c];
}

- (void)zoomBy:(CGFloat)factor aboutPoint:(NSPoint)p
{
  if (!(factor > 0)) return;
  NSPoint w = [self worldPointForCanvasPoint: p];
  TRCanvasCamera c = _camera;
  c.scale = [self clampScale: c.scale * factor];
  /* The world point under p stays under p. */
  c.offset = NSMakePoint(w.x - p.x / c.scale, w.y - p.y / c.scale);
  [self setCamera: c];
}

- (TRCanvasCamera)cameraFittingRect:(NSRect)r margin:(CGFloat)margin
{
  NSRect b = [self bounds];
  CGFloat aw = MAX(1, NSWidth(b) - 2 * margin), ah = MAX(1, NSHeight(b) - 2 * margin);
  CGFloat s = [self clampScale: MIN(aw / MAX(1, NSWidth(r)), ah / MAX(1, NSHeight(r)))];
  return TRMakeCanvasCamera(NSMidX(r) - NSWidth(b) / s / 2, NSMidY(r) - NSHeight(b) / s / 2, s);
}

- (BOOL)zoomToFitKey:(NSString *)key { return [self zoomToFitKey: key animated: YES]; }

- (BOOL)zoomToFitKey:(NSString *)key animated:(BOOL)animated
{
  NSRect f = [self frameForKey: key];
  if (_children[key] == nil && _vIndex[key] == nil) return NO;
  [self glideCameraTo: [self cameraFittingRect: f margin: 24] animated: animated];
  return YES;
}

- (void)zoomToFitAllAnimated:(BOOL)animated
{
  NSRect all = NSZeroRect;
  for (NSView *v in [_children objectEnumerator]) all = NSIsEmptyRect(all) ? [v frame] : NSUnionRect(all, [v frame]);
  for (NSValue *fv in _vFrames) all = NSIsEmptyRect(all) ? [fv rectValue] : NSUnionRect(all, [fv rectValue]);
  if (NSIsEmptyRect(all)) return;
  [self glideCameraTo: [self cameraFittingRect: all margin: 24] animated: animated];
}

/* A camera move of Trellis's own: the zoom (or pan) action follows when
   the camera gets there. */
- (void)glideCameraTo:(TRCanvasCamera)c animated:(BOOL)animated
{
  BOOL zoomed = fabs([self clampScale: c.scale] - _camera.scale) > 1e-9;
  [self setCamera: c animated: animated];
  if (_cameraGliding) _glideAction = zoomed ? 2 : 1;
  else [self sendCameraActionZoomed: zoomed];
}

- (void)sendCameraActionZoomed:(BOOL)zoomed
{
  SEL a = zoomed ? _zoomAction : _panAction;
  if (a == NULL || _target == nil) return;
  [NSApp sendAction: a to: _target from: self];
}

/* ---- Glides ---- */

- (void)startTimer
{
  _start = [NSDate timeIntervalSinceReferenceDate];
  if (_timer) return;
  _timer = [NSTimer timerWithTimeInterval: 1.0 / 60 target: self selector: @selector(tick:) userInfo: nil repeats: YES];
  /* Each mode by name, not NSRunLoopCommonModes: the distributions'
     gnustep-base (0.32) never fires a timer added for the common modes,
     so Card Table's Fit button glided nowhere (cardtable). */
  for (NSString *m in @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ])
    [[NSRunLoop currentRunLoop] addTimer: _timer forMode: m];
}

- (void)stopCameraGlide
{
  _cameraGliding = NO;
  _glideAction = 0;
  if ([_glides count] == 0) { [_timer invalidate]; _timer = nil; }
}

static CGFloat TREase(CGFloat t) { return t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2; }

- (void)tick:(NSTimer *)t
{
  CGFloat k = MIN(1, ([NSDate timeIntervalSinceReferenceDate] - _start) / kTRCanvasGlide);
  CGFloat e = TREase(k);
  if (_cameraGliding)
    {
      /* The scale glides geometrically, and the centre follows it. */
      NSRect b = [self bounds];
      CGFloat s = _from.scale * pow(_to.scale / _from.scale, e);
      NSPoint c0 = NSMakePoint(_from.offset.x + NSWidth(b) / _from.scale / 2, _from.offset.y + NSHeight(b) / _from.scale / 2);
      NSPoint c1 = NSMakePoint(_to.offset.x + NSWidth(b) / _to.scale / 2, _to.offset.y + NSHeight(b) / _to.scale / 2);
      NSPoint c = NSMakePoint(c0.x + (c1.x - c0.x) * e, c0.y + (c1.y - c0.y) * e);
      _camera = TRMakeCanvasCamera(c.x - NSWidth(b) / s / 2, c.y - NSHeight(b) / s / 2, s);
      if (k >= 1) { _camera = _to; _cameraGliding = NO; }
      [self applyCamera];
      if (!_cameraGliding && _glideAction) { int ga = _glideAction; _glideAction = 0; [self sendCameraActionZoomed: ga == 2]; }
    }
  for (NSString *key in [_glides allKeys])
    {
      NSView *v = _children[key];
      NSPoint a = [_glides[key][0] pointValue], z = [_glides[key][1] pointValue];
      [v setFrameOrigin: NSMakePoint(a.x + (z.x - a.x) * e, a.y + (z.y - a.y) * e)];
      [self placeOverlaysAnchoredTo: key screenOnly: NO];
      [_world setNeedsDisplay: YES];
      if (k >= 1) [_glides removeObjectForKey: key];
    }
  if (k >= 1 && !_cameraGliding && [_glides count] == 0) { [_timer invalidate]; _timer = nil; }
}

/* ---- Children ---- */

/* A TRBoxView's size: its style's px width and height, else what its
   content needs. Another view keeps its frame size (its fitting size if
   it has none). */
static NSSize TRCanvasChildSize(NSView *v)
{
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *b = (TRBoxView *)v;
      TRStyle *st = b.style;
      BOOL hasW = st.width.unit == TRUnitPoint, hasH = st.height.unit == TRUnitPoint;
      CGFloat w = hasW ? st.width.value : 0;
      if (hasW && hasH) return NSMakeSize(w, st.height.value);
      NSSize fit = [b fittingSizeForWidth: w];
      return NSMakeSize(hasW ? w : fit.width, hasH ? st.height.value : fit.height);
    }
  NSSize s = [v frame].size;
  if (s.width <= 0 || s.height <= 0)
    {
#ifdef GNUSTEP
      NSSize f = [v isKindOfClass: [NSControl class]] ? [[(NSControl *)v cell] cellSize] : NSMakeSize(100, 100);
#else
      NSSize f = [v fittingSize];
#endif
      if (s.width <= 0) s.width = f.width;
      if (s.height <= 0) s.height = f.height;
    }
  return s;
}

- (void)addChildView:(NSView *)view forKey:(NSString *)key position:(NSPoint)position
{
  if (view == nil || key == nil) return;
  if (_children[key]) [self removeChildForKey: key];
  NSSize s = TRCanvasChildSize(view);
  [view setFrame: NSMakeRect(position.x, position.y, s.width, s.height)];
  [_world addSubview: view];
  _children[key] = view;
  [_order addObject: key];
  _seq[key] = @(++_nextSeq);
  [_keyOfView setObject: key forKey: view];
  if ([view isKindOfClass: [TRBoxView class]])
    {
      ((TRBoxView *)view).node.trellisZoom = _thresholdScale;
      [(TRBoxView *)view layoutTrellis];
    }
  _thresholds = nil;
  [self placeNewViewInStack: view];
  [self placeOverlaysAnchoredTo: key screenOnly: NO];
  [_world setNeedsDisplay: YES];
}

/* ---- Connectors ---- */

- (void)addConnectorFrom:(NSString *)fromKey to:(NSString *)toKey forKey:(NSString *)key
                   dashed:(BOOL)dashed colour:(NSColor *)colour width:(CGFloat)width action:(SEL)action
{
  if (fromKey == nil || toKey == nil || key == nil) return;
  TRCanvasConnector *c = [TRCanvasConnector new];
  c->from = [fromKey copy];
  c->to = [toKey copy];
  c->dashed = dashed;
  c->colour = colour;
  c->width = width > 0 ? width : 1.5;
  c->action = action;
  if (_connectors[key] == nil) [_connectorOrder addObject: key];
  _connectors[key] = c;
  [_world setNeedsDisplay: YES];
}

- (void)removeConnectorForKey:(NSString *)key
{
  if (_connectors[key] == nil) return;
  [_connectors removeObjectForKey: key];
  [_connectorOrder removeObject: key];
  [_world setNeedsDisplay: YES];
}

- (NSArray<NSString *> *)connectorKeys { return [_connectorOrder copy]; }

/* Where the segment from a rect's centre toward p leaves the rect. */
static NSPoint TRRectExit(NSRect r, NSPoint p)
{
  NSPoint c = NSMakePoint(NSMidX(r), NSMidY(r));
  CGFloat dx = p.x - c.x, dy = p.y - c.y;
  if (fabs(dx) < 1e-9 && fabs(dy) < 1e-9) return c;
  CGFloat tx = fabs(dx) > 1e-9 ? (NSWidth(r) / 2) / fabs(dx) : CGFLOAT_MAX;
  CGFloat ty = fabs(dy) > 1e-9 ? (NSHeight(r) / 2) / fabs(dy) : CGFLOAT_MAX;
  CGFloat t = MIN(tx, ty);
  return NSMakePoint(c.x + dx * t, c.y + dy * t);
}

- (BOOL)getConnectorStart:(NSPoint *)start end:(NSPoint *)end forKey:(NSString *)key
{
  TRCanvasConnector *c = _connectors[key];
  if (c == nil) return NO;
  NSRect a = [self frameForKey: c->from], b = [self frameForKey: c->to];
  if (NSIsEmptyRect(a) || NSIsEmptyRect(b)) return NO;
  if ([_children[c->from] isHidden] || [_children[c->to] isHidden]) return NO;
  NSPoint s0 = TRRectExit(a, NSMakePoint(NSMidX(b), NSMidY(b)));
  NSPoint e0 = TRRectExit(b, NSMakePoint(NSMidX(a), NSMidY(a)));
  if (start) *start = s0;
  if (end) *end = e0;
  return YES;
}

- (void)drawConnectorsInWorldRect:(NSRect)r
{
  if ([_connectorOrder count] == 0) return;
  CGFloat s = _camera.scale > 0 ? _camera.scale : 1;
  for (NSString *key in _connectorOrder)
    {
      TRCanvasConnector *c = _connectors[key];
      NSPoint a, b;
      if (![self getConnectorStart: &a end: &b forKey: key]) continue;
      CGFloat w = c->width / s;
      NSColor *col = c->colour ?: [NSColor grayColor];
      NSBezierPath *line = [NSBezierPath bezierPath];
      [line setLineWidth: w];
      if (c->dashed)
        {
          CGFloat dash[2] = { 6 / s, 4 / s };
          [line setLineDash: dash count: 2 phase: 0];
        }
      /* Stop short of the arrowhead's tip so the line doesn't poke through it. */
      CGFloat len = hypot(b.x - a.x, b.y - a.y);
      if (len < 1e-6) continue;
      CGFloat ux = (b.x - a.x) / len, uy = (b.y - a.y) / len;
      CGFloat head = 9 / s, half = 4.5 / s;
      NSPoint base = NSMakePoint(b.x - ux * head, b.y - uy * head);
      [line moveToPoint: a];
      [line lineToPoint: base];
      [col set];
      [line stroke];
      NSBezierPath *arrow = [NSBezierPath bezierPath];
      [arrow moveToPoint: b];
      [arrow lineToPoint: NSMakePoint(base.x - uy * half, base.y + ux * half)];
      [arrow lineToPoint: NSMakePoint(base.x + uy * half, base.y - ux * half)];
      [arrow closePath];
      [arrow fill];
    }
}

- (NSString *)connectorKeyAtCanvasPoint:(NSPoint)p
{
  NSPoint w = [self worldPointForCanvasPoint: p];
  CGFloat tol = 4 / (_camera.scale > 0 ? _camera.scale : 1);
  for (NSString *key in [_connectorOrder reverseObjectEnumerator])
    {
      NSPoint a, b;
      if (![self getConnectorStart: &a end: &b forKey: key]) continue;
      CGFloat dx = b.x - a.x, dy = b.y - a.y, l2 = dx * dx + dy * dy;
      CGFloat t = l2 > 0 ? MAX(0, MIN(1, ((w.x - a.x) * dx + (w.y - a.y) * dy) / l2)) : 0;
      if (hypot(w.x - (a.x + t * dx), w.y - (a.y + t * dy)) <= tol) return key;
    }
  return nil;
}

/* ---- Virtual items ---- */

- (void)setDataSource:(id<TRCanvasDataSource>)ds
{
  _dataSource = ds;
  [self reloadData];
}

- (void)registerTemplateElement:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)document
{
  NSString *name = element.attributes[@"id"];
  if (name == nil) return;
  TRTemplateForView(self, &element, &document);
  TRCanvasTemplate *t = [TRCanvasTemplate new];
  t->element = element;
  t->document = document;
  t->pool = [NSMutableArray array];
  _templates[name] = t;
  if (_defaultTemplate == nil) _defaultTemplate = [name copy];
}

- (void)registerViewFactory:(NSView *(^)(void))factory forTemplate:(NSString *)name
{
  if (factory == nil || name == nil) return;
  TRCanvasTemplate *t = [TRCanvasTemplate new];
  t->factory = [factory copy];
  t->pool = [NSMutableArray array];
  _templates[name] = t;
  if (_defaultTemplate == nil) _defaultTemplate = [name copy];
}

- (NSInteger)virtualItemCount { return (NSInteger)[_vKeys count]; }
- (NSArray<NSString *> *)realizedKeys { return [[_realized allObjects] sortedArrayUsingSelector: @selector(compare:)]; }
- (NSUInteger)pooledViewCount
{
  NSUInteger n = 0;
  for (TRCanvasTemplate *t in [_templates objectEnumerator]) n += [t->pool count];
  return n;
}

- (NSString *)templateForIndex:(NSInteger)i
{
  NSString *name = nil;
  if ([_dataSource respondsToSelector: @selector(canvas:templateForItemAtIndex:)])
    name = [_dataSource canvas: self templateForItemAtIndex: i];
  if (name == nil || _templates[name] == nil) name = _defaultTemplate;
  if (_templates[name] == nil && [_templates count] == 1) name = [[_templates allKeys] firstObject];
  return name;
}

- (NSView *)dequeueViewForTemplate:(NSString *)name
{
  TRCanvasTemplate *t = _templates[name];
  if (t == nil) return nil;
  if ([t->pool count])
    {
      NSView *v = [t->pool lastObject];
      [t->pool removeLastObject];
      return v;
    }
  NSView *v = nil;
  if (t->factory) v = t->factory();
  else if (t->element)
    {
      NSError *err = nil;
      v = [TRLoader instantiateTemplateElement: t->element ofDocument: t->document error: &err];
      if (v == nil) NSLog(@"TRCanvasView: template '%@': %@", name, [err localizedDescription]);
    }
  if (v == nil) return nil;
  if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v setManagesKeyViewLoop: NO];
  [_viewTemplate setObject: name forKey: v];
  return v;
}

- (void)realizeIndex:(NSInteger)i
{
  NSString *key = _vKeys[i];
  NSInteger si = [_vSource[i] integerValue];
  NSView *v = [self dequeueViewForTemplate: [self templateForIndex: si]];
  if (v == nil) return;
  NSRect f = [_vFrames[i] rectValue];
  [_dataSource canvas: self configureView: v forItemAtIndex: si];
  [v setFrame: f];
  [_world addSubview: v];
  _children[key] = v;
  [_order addObject: key];
  _seq[key] = @(++_nextSeq);
  [_keyOfView setObject: key forKey: v];
  [_realized addObject: key];
  if ([v isKindOfClass: [TRBoxView class]])
    {
      ((TRBoxView *)v).node.trellisZoom = _thresholdScale;
      [(TRBoxView *)v layoutTrellis];
    }
}

- (void)unrealizeKey:(NSString *)key
{
  NSView *v = _children[key];
  _realizing = YES;
  [self removeChildForKey: key];
  _realizing = NO;
  [_realized removeObject: key];
  NSString *name = v ? [_viewTemplate objectForKey: v] : nil;
  TRCanvasTemplate *t = name ? _templates[name] : nil;
  if (t && [t->pool count] < 64) [t->pool addObject: v];
}

/* Views for the items that meet the visible world rect plus overscan;
   the rest go back to their pools. A dragged item keeps its view. */
- (void)updateRealization
{
  if (_dataSource == nil || [_vKeys count] == 0) return;
  CGFloat pad = _overscan / _camera.scale;
  NSRect want = NSInsetRect([self visibleWorldRect], -pad, -pad);
  NSMutableSet *keep = [NSMutableSet set];
  NSMutableArray *add = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_vKeys count]; i++)
    if (NSIntersectsRect([_vFrames[i] rectValue], want))
      {
        [keep addObject: _vKeys[i]];
        if (![_realized containsObject: _vKeys[i]]) [add addObject: @(i)];
      }
  for (NSString *k in [_realized allObjects])
    if (![keep containsObject: k] && ![_drag.keys containsObject: k]) [self unrealizeKey: k];
  BOOL added = [add count] > 0;
  for (NSNumber *n in add) [self realizeIndex: [n integerValue]];
  if (added)
    {
      _thresholds = nil;
      [self applyZOrder];
      for (NSNumber *n in add) [self placeOverlaysAnchoredTo: _vKeys[[n integerValue]] screenOnly: NO];
      [_world setNeedsDisplay: YES];
      [_over setNeedsDisplay: YES];
    }
}

- (void)reloadData
{
  NSInteger n = _dataSource ? [_dataSource numberOfItemsInCanvas: self] : 0;
  NSMutableArray *keys = [NSMutableArray array];
  NSMutableArray *frames = [NSMutableArray array];
  NSMutableDictionary *index = [NSMutableDictionary dictionary];
  NSMutableArray *source = [NSMutableArray array];
  for (NSInteger i = 0; i < n; i++)
    {
      NSString *k = [_dataSource canvas: self keyForItemAtIndex: i];
      if (k == nil || index[k] || (_children[k] && ![_realized containsObject: k])) continue;   /* a repeat, or a markup child's key */
      index[k] = @([keys count]);
      [keys addObject: k];
      [frames addObject: [NSValue valueWithRect: [_dataSource canvas: self frameForItemAtIndex: i]]];
      [source addObject: @(i)];
    }
  _vSource = source;
  _vKeys = keys;
  _vFrames = frames;
  _vIndex = index;
  for (NSString *k in [_realized allObjects])
    if (index[k] == nil) [self unrealizeKey: k];
  [self reloadItemsForKeys: [_realized allObjects]];
  [self updateRealization];
}

- (void)reloadItemsForKeys:(NSArray<NSString *> *)keys
{
  for (NSString *k in keys)
    {
      NSNumber *i = _vIndex[k];
      NSView *v = _children[k];
      if (i == nil || v == nil || ![_realized containsObject: k]) continue;
      [_dataSource canvas: self configureView: v forItemAtIndex: [_vSource[[i integerValue]] integerValue]];
      if (_glides[k] == nil && !(_drag && [_drag.keys containsObject: k])) [v setFrame: [_vFrames[[i integerValue]] rectValue]];
      if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v layoutTrellis];
      [self placeOverlaysAnchoredTo: k screenOnly: NO];
    }
  [_world setNeedsDisplay: YES];
}

/* ---- Zoom thresholds ---- */

- (NSArray<NSNumber *> *)zoomThresholds
{
  if (_thresholds == nil)
    {
      NSMutableSet *t = [NSMutableSet setWithArray: _extraZoomThresholds ?: @[]];
      for (NSView *v in [_children objectEnumerator])
        if ([v isKindOfClass: [TRBoxView class]]) [t unionSet: [((TRBoxView *)v).node zoomThresholds]];
      _thresholds = [[t allObjects] sortedArrayUsingSelector: @selector(compare:)];
    }
  return _thresholds;
}

- (void)setExtraZoomThresholds:(NSArray<NSNumber *> *)t
{
  _extraZoomThresholds = [t copy];
  _thresholds = nil;
}

/* The children see the new scale only when it crosses a threshold: then
   those with @zoom rules lay themselves out, and the action goes once per
   threshold crossed. */
- (void)checkZoomThresholds
{
  CGFloat old = _thresholdScale, now = _camera.scale;
  if (fabs(old - now) < 0.000001) return;
  NSMutableArray *crossed = [NSMutableArray array];
  for (NSNumber *n in [self zoomThresholds])
    {
      CGFloat t = [n doubleValue];
      if ((old <= t) != (now <= t) || (old >= t) != (now >= t)) [crossed addObject: n];
    }
  if ([crossed count] == 0) return;
  _thresholdScale = now;
  for (NSView *v in [_children objectEnumerator])
    {
      if (![v isKindOfClass: [TRBoxView class]]) continue;
      TRBoxView *b = (TRBoxView *)v;
      b.node.trellisZoom = now;
      if ([[b.node zoomThresholds] count]) [b layoutTrellis];
    }
  [_world setNeedsDisplay: YES];
  _crossedZoomingOut = now < old;
  if (_zoomThresholdAction && _target)
    {
      /* In the direction of travel. */
      NSArray *order = _crossedZoomingOut ? [[crossed reverseObjectEnumerator] allObjects] : crossed;
      for (NSNumber *n in order)
        {
          _crossedThreshold = [n doubleValue];
          [NSApp sendAction: _zoomThresholdAction to: _target from: self];
        }
    }
}

/* ---- Overlays and z-index ---- */

- (void)addOverlayView:(NSView *)view forKey:(NSString *)key anchorKey:(NSString *)anchorKey
                    at:(TRCanvasAnchor)at offset:(NSPoint)offset scalesWithCanvas:(BOOL)scales
{
  if (view == nil || key == nil || anchorKey == nil) return;
  if (_children[key]) [self removeChildForKey: key];
  TRCanvasAnchorSpec *a = [TRCanvasAnchorSpec new];
  a.anchorKey = anchorKey;
  a.at = at;
  a.offset = offset;
  a.scales = scales;
  _anchors[key] = a;
  if (_z[key] == nil) _z[key] = @1;
  NSSize s = TRCanvasChildSize(view);
  [view setFrameSize: s];
  [(scales ? (NSView *)_world : (NSView *)_pins) addSubview: view];
  _children[key] = view;
  [_order addObject: key];
  _seq[key] = @(++_nextSeq);
  [_keyOfView setObject: key forKey: view];
  if ([view isKindOfClass: [TRBoxView class]]) [(TRBoxView *)view layoutTrellis];
  [self placeNewViewInStack: view];
  [self placeOverlay: key];
}

- (NSString *)anchorKeyForKey:(NSString *)key { return _anchors[key].anchorKey; }

static NSPoint TRCanvasAnchorPoint(NSRect f, TRCanvasAnchor at)
{
  CGFloat xs[3] = { NSMinX(f), NSMidX(f), NSMaxX(f) }, ys[3] = { NSMinY(f), NSMidY(f), NSMaxY(f) };
  return NSMakePoint(xs[at % 3], ys[at / 3]);
}

- (void)placeOverlay:(NSString *)key
{
  TRCanvasAnchorSpec *a = _anchors[key];
  NSView *v = _children[key], *anchor = _children[a.anchorKey];
  if (a == nil || v == nil) return;
  BOOL show = anchor != nil && ![anchor isHidden];
  [v setHidden: !show];
  if (!show) return;
  NSPoint p = TRCanvasAnchorPoint([anchor frame], a.at);
  NSSize s = [v frame].size;
  if (a.scales)
    [v setFrameOrigin: NSMakePoint(p.x + a.offset.x - s.width / 2, p.y + a.offset.y - s.height / 2)];
  else
    {
      NSPoint c = [self canvasPointForWorldPoint: p];
      [v setFrameOrigin: NSMakePoint(round(c.x + a.offset.x - s.width / 2), round(c.y + a.offset.y - s.height / 2))];
      [_pins setNeedsDisplay: YES];
    }
}

/* Overlays on one anchor (nil: all); screenOnly: just those that keep
   their screen size (after a camera move). */
- (void)placeOverlaysAnchoredTo:(NSString *)anchorKey screenOnly:(BOOL)screenOnly
{
  if ([_anchors count] == 0) return;
  for (NSString *k in [_anchors allKeys])
    {
      TRCanvasAnchorSpec *a = _anchors[k];
      if (screenOnly && a.scales) continue;
      if (anchorKey && ![a.anchorKey isEqualToString: anchorKey]) continue;
      [self placeOverlay: k];
    }
}

- (void)placeOverlaysForKeys:(NSArray *)keys
{
  for (NSString *k in keys) [self placeOverlaysAnchoredTo: k screenOnly: NO];
}

- (BOOL)isOverlay:(NSString *)key { return _anchors[key] != nil; }

- (NSInteger)zIndexForKey:(NSString *)key { return [_z[key] integerValue]; }

/* By z-index, keeping the order of equal ones (an insertion sort: these
   are a card's few overlays). */
- (void)sortKeysByZ:(NSMutableArray<NSString *> *)keys
{
  for (NSUInteger i = 1; i < [keys count]; i++)
    {
      NSString *k = keys[i];
      NSInteger z = [_z[k] integerValue];
      NSUInteger j = i;
      while (j > 0 && [_z[keys[j - 1]] integerValue] > z) { keys[j] = keys[j - 1]; j--; }
      keys[j] = k;
    }
}

- (void)setIgnoresMouse:(BOOL)ignores forKey:(NSString *)key
{
  if (key == nil) return;
  if (ignores) [_mouseIgnored addObject: key]; else [_mouseIgnored removeObject: key];
}

- (BOOL)ignoresMouseForKey:(NSString *)key { return key && [_mouseIgnored containsObject: key]; }

- (void)setZIndex:(NSInteger)z forKey:(NSString *)key
{
  if (key == nil) return;
  NSNumber *old = _z[key];
  _z[key] = @(z);
  if (old != nil && [old integerValue] == z) return;
  /* Only this view moves (cardtable: a z-index set per card re-sorted
     and re-added every child, 13% of opening 300 cards). */
  NSView *v = _children[key];
  if (v != nil && [v superview] != nil) [self placeViewInStack: v];
  else [self applyZOrder];
}

static NSInteger TRCanvasZCompare(id a, id b, void *ctx)
{
  TRCanvasView *cv = (__bridge TRCanvasView *)ctx;
  return [cv compareStackingOf: a with: b];
}

- (NSComparisonResult)compareStackingOf:(NSView *)a with:(NSView *)b
{
  NSString *ka = [_keyOfView objectForKey: a], *kb = [_keyOfView objectForKey: b];
  NSInteger za = [_z[ka] integerValue], zb = [_z[kb] integerValue];
  if (za != zb) return za < zb ? NSOrderedAscending : NSOrderedDescending;
  NSUInteger ia = ka ? [_seq[ka] unsignedIntegerValue] : 0, ib = kb ? [_seq[kb] unsignedIntegerValue] : 0;
  return ia < ib ? NSOrderedAscending : (ia > ib ? NSOrderedDescending : NSOrderedSame);
}

/* The world's (and the pin layer's) subviews by z-index, then the order
   they were added. */
- (void)applyZOrder
{
  for (NSView *layer in @[ _world, _pins ])
    {
      NSArray *sorted = [[layer subviews] sortedArrayUsingFunction: TRCanvasZCompare context: (__bridge void *)self];
      if ([sorted isEqualToArray: [layer subviews]]) continue;
      /* Only views out of place move: re-adding one removes it from the
         window and back (GNUstep: -_viewDidMoveToWindow down its tree). */
      /* Placed in sorted order, the first k sit at 0..k-1. */
      NSView *below = nil;
      NSUInteger k = 0;
      for (NSView *v in sorted)
        {
          NSArray *now = [layer subviews];
          if (k >= [now count] || now[k] != v)
            [layer addSubview: v positioned: below ? NSWindowAbove : NSWindowBelow relativeTo: below];
          below = v;
          k++;
        }
    }
}

/* A view just added (the newest key, so above everything of its z-index
   or lower) put straight into its place in its layer's stack, which is
   kept sorted: no sort per add. */
- (void)placeNewViewInStack:(NSView *)v
{
  [self placeViewInStack: v];
}

/* Any one view put into its place among the others (which are in order):
   above the topmost that stacks below it. */
- (void)placeViewInStack:(NSView *)v
{
  NSView *layer = [v superview];
  if (layer == nil) return;
  NSArray *subs = [layer subviews];
  NSView *below = nil;
  for (NSInteger i = (NSInteger)[subs count] - 1; i >= 0; i--)
    {
      NSView *u = subs[i];
      if (u == v) continue;
      if ([self compareStackingOf: u with: v] != NSOrderedDescending) { below = u; break; }
    }
  if (below == nil && [subs firstObject] == v) return;
  if (below != nil && [subs indexOfObjectIdenticalTo: below] + 1 == [subs indexOfObjectIdenticalTo: v]) return;
  [layer addSubview: v positioned: below ? NSWindowAbove : NSWindowBelow relativeTo: below];
}

- (void)removeChildForKey:(NSString *)key
{
  NSView *v = _children[key];
  if (v == nil) return;
  [_glides removeObjectForKey: key];
  [v removeFromSuperview];
  [_children removeObjectForKey: key];
  [_order removeObject: key];
  [_seq removeObjectForKey: key];
  [_keyOfView removeObjectForKey: v];
  _thresholds = nil;
  [_anchors removeObjectForKey: key];
  [_z removeObjectForKey: key];
  [_mouseIgnored removeObject: key];
  [self placeOverlaysAnchoredTo: key screenOnly: NO];   /* its overlays hide */
  if ([_selected containsObject: key] && !(_realizing && _vIndex[key]))
    {
      NSMutableArray *sel = [_selected mutableCopy];
      [sel removeObject: key];
      _selected = sel;
    }
  [_world setNeedsDisplay: YES];
  [_over setNeedsDisplay: YES];
}

- (NSView *)childViewForKey:(NSString *)key { return _children[key]; }

/* Whether `view`, a subview of the canvas, holds its children or overlays.
   An app's own subview over the canvas doesn't move or zoom with them. */
- (BOOL)tr_holdsChildren:(NSView *)view { return view == _world || view == _pins; }
- (NSArray<NSString *> *)childKeys { return [_order copy]; }
- (NSPoint)positionForKey:(NSString *)key
{
  NSArray *g = _glides[key];
  return g ? [g[1] pointValue] : [self frameForKey: key].origin;
}
- (NSRect)frameForKey:(NSString *)key
{
  NSView *v = _children[key];
  if (v) return [v frame];
  NSNumber *i = _vIndex[key];
  return i ? [_vFrames[[i integerValue]] rectValue] : NSZeroRect;
}

- (void)setPosition:(NSPoint)position forKey:(NSString *)key
{
  [self setPosition: position forKey: key animated: NO];
}

- (void)setPosition:(NSPoint)position forKey:(NSString *)key animated:(BOOL)animated
{
  NSView *v = _children[key];
  if (v == nil) return;
  if (!animated || [TRBoxView reducesMotion] || [self window] == nil)
    {
      [_glides removeObjectForKey: key];
      [v setFrameOrigin: position];
      [self placeOverlaysAnchoredTo: key screenOnly: NO];
      [_world setNeedsDisplay: YES];
      return;
    }
  _glides[key] = @[ [NSValue valueWithPoint: [v frame].origin], [NSValue valueWithPoint: position] ];
  [self startTimer];
}

- (void)invalidateSizeForKey:(NSString *)key
{
  NSView *v = _children[key];
  if (v == nil) return;
  NSSize s = TRCanvasChildSize(v);
  [v setFrameSize: s];
  if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v layoutTrellis];
  if (_anchors[key]) [self placeOverlay: key];
  [self placeOverlaysAnchoredTo: key screenOnly: NO];
  [_world setNeedsDisplay: YES];
}

/* ---- Input ---- */

/* The child (a direct subview of the world) at a canvas point, topmost
   first; nil: the background. */
- (NSString *)keyAtCanvasPoint:(NSPoint)p { return [self keyAtCanvasPoint: p excluding: nil]; }

- (NSString *)keyAtCanvasPoint:(NSPoint)p excluding:(NSArray *)skip
{
  return [self keyAtCanvasPoint: p excluding: skip overlays: YES];
}

- (NSString *)keyAtCanvasPoint:(NSPoint)p excluding:(NSArray *)skip overlays:(BOOL)overlays
{
  if (overlays)
    for (NSView *v in [[_pins subviews] reverseObjectEnumerator])
      {
        if ([v isHidden] || !NSPointInRect(p, [v frame])) continue;
        NSString *k = [_keyOfView objectForKey: v];
        if (k && ![skip containsObject: k] && ![_mouseIgnored containsObject: k]) return k;
      }
  NSPoint w = [self worldPointForCanvasPoint: p];
  for (NSView *v in [[_world subviews] reverseObjectEnumerator])
    {
      if ([v isHidden] || !NSPointInRect(w, [v frame])) continue;
      NSString *k = [_keyOfView objectForKey: v];
      if (k == nil || [skip containsObject: k] || [_mouseIgnored containsObject: k] || (!overlays && _anchors[k])) continue;
      return k;
    }
  return nil;
}

/* A control that wants the press itself: a button, an editable or
   selectable field, a slider. A label (a field that is neither) doesn't. */
static BOOL TRCanvasWantsPress(NSView *v)
{
  for (; v != nil; v = [v superview])
    {
      if ([v isKindOfClass: [TRCanvasView class]]) return NO;
      if ([v isKindOfClass: [NSTextField class]])
        {
          NSTextField *f = (NSTextField *)v;
          if ([f isEditable] || [f isSelectable]) return YES;
          continue;
        }
      if ([v isKindOfClass: [NSControl class]] || [v isKindOfClass: [NSText class]]) return YES;
    }
  return NO;
}

/* Presses on a child's labels and background come here (to drag and
   select); presses on its controls go to them. */
- (NSView *)hitTest:(NSPoint)p
{
  NSView *hit = [super hitTest: p];
  if (hit == nil || hit == self) return hit;
  if (hit == _world || hit == (NSView *)_under || hit == (NSView *)_over || hit == (NSView *)_pins || hit == (NSView *)_snapshot) return self;
  return TRCanvasWantsPress(hit) ? hit : self;
}

- (NSArray<NSString *> *)selectedKeys { return _selected; }

- (void)setSelectedKeys:(NSArray<NSString *> *)keys
{
  NSMutableArray *sel = [NSMutableArray array];
  for (NSString *k in keys) if ((_children[k] || _vIndex[k]) && ![sel containsObject: k]) [sel addObject: k];
  _selected = [sel copy];
  [_over setNeedsDisplay: YES];
}

- (void)changeSelection:(NSArray *)keys
{
  if ([keys isEqualToArray: _selected]) return;
  [self setSelectedKeys: keys];
  if ([_delegate respondsToSelector: @selector(canvasSelectionDidChange:)]) [_delegate canvasSelectionDidChange: self];
}

- (TRCanvasDrag *)currentDrag { return _drag; }
- (NSRect)marqueeRect { return _press == TRPressMarquee ? _marquee : NSZeroRect; }

static BOOL TRCanvasFreePlacement(NSEvent *e)
{
  NSUInteger m = [e modifierFlags];
#ifdef GNUSTEP
  /* GNUstep's default keyboard settings report Alt as Command. */
  return (m & (NSEventModifierFlagOption | NSEventModifierFlagCommand)) != 0;
#else
  return (m & NSEventModifierFlagOption) != 0;
#endif
}

/* Proposed positions for a drag by a world delta: the snap grid moves the
   pressed child onto it, then a guide within a few screen points of a
   sibling's edge or centre wins. */
- (void)proposeDelta:(NSPoint)d free:(BOOL)free
{
  NSDictionary *start = _drag.startPositions;
  BOOL snapped = NO;
  NSMutableArray *guides = [NSMutableArray array];
  if (!free && _snapGrid > 0)
    {
      NSPoint s0 = [start[_drag.key] pointValue];
      NSPoint p = NSMakePoint(round((s0.x + d.x) / _snapGrid) * _snapGrid, round((s0.y + d.y) / _snapGrid) * _snapGrid);
      d = NSMakePoint(p.x - s0.x, p.y - s0.y);
      snapped = YES;
    }
  if (!free && _snapsToGuides)
    {
      NSRect box = NSZeroRect;
      for (NSString *k in _drag.keys)
        {
          NSRect f = [_children[k] frame];
          NSPoint s0 = [start[k] pointValue];
          f.origin = NSMakePoint(s0.x + d.x, s0.y + d.y);
          box = NSIsEmptyRect(box) ? f : NSUnionRect(box, f);
        }
      CGFloat tol = 5 / _camera.scale;
      CGFloat bestX = tol + 1, bestY = tol + 1;
      NSString *kx = nil, *ky = nil;
      CGFloat gx = 0, gy = 0;
      for (NSString *k in _order)
        {
          if ([_drag.keys containsObject: k] || _anchors[k]) continue;
          NSView *v = _children[k];
          if ([v isHidden]) continue;
          NSRect f = [v frame];
          CGFloat sx[3] = { NSMinX(f), NSMidX(f), NSMaxX(f) }, bx[3] = { NSMinX(box), NSMidX(box), NSMaxX(box) };
          CGFloat sy[3] = { NSMinY(f), NSMidY(f), NSMaxY(f) }, by[3] = { NSMinY(box), NSMidY(box), NSMaxY(box) };
          for (int i = 0; i < 3; i++)
            for (int j = 0; j < 3; j++)
              {
                CGFloat dx = sx[i] - bx[j], dy = sy[i] - by[j];
                if (fabs(dx) < fabs(bestX)) { bestX = dx; kx = k; gx = sx[i]; }
                if (fabs(dy) < fabs(bestY)) { bestY = dy; ky = k; gy = sy[i]; }
              }
        }
      if (kx && fabs(bestX) <= tol)
        {
          d.x += bestX;
          NSRect f = [_children[kx] frame], b = NSOffsetRect(box, bestX, 0);
          TRCanvasGuide *g = [TRCanvasGuide new];
          g.vertical = YES; g.position = gx; g.siblingKey = kx;
          g.from = MIN(NSMinY(f), NSMinY(b)); g.to = MAX(NSMaxY(f), NSMaxY(b));
          [guides addObject: g];
          snapped = YES;
        }
      if (ky && fabs(bestY) <= tol)
        {
          d.y += bestY;
          NSRect f = [_children[ky] frame];
          NSRect b = NSOffsetRect(box, (kx && fabs(bestX) <= tol) ? bestX : 0, bestY);
          TRCanvasGuide *g = [TRCanvasGuide new];
          g.vertical = NO; g.position = gy; g.siblingKey = ky;
          g.from = MIN(NSMinX(f), NSMinX(b)); g.to = MAX(NSMaxX(f), NSMaxX(b));
          [guides addObject: g];
          snapped = YES;
        }
    }
  NSMutableDictionary *prop = [NSMutableDictionary dictionary];
  for (NSString *k in _drag.keys)
    {
      NSPoint s0 = [start[k] pointValue];
      prop[k] = [NSValue valueWithPoint: NSMakePoint(s0.x + d.x, s0.y + d.y)];
    }
  _drag.proposedPositions = prop;
  _drag.snapped = snapped;
  _drag.guides = guides;
}

- (void)updateDropTargetAt:(NSPoint)canvasPoint
{
  NSString *t = [self keyAtCanvasPoint: canvasPoint excluding: _drag.keys overlays: NO];
  if (t && [_delegate respondsToSelector: @selector(canvas:canDropKeys:onKey:)]
      && ![_delegate canvas: self canDropKeys: _drag.keys onKey: t])
    t = nil;
  _drag.dropTargetKey = t;
}

- (BOOL)askDelegate
{
  return [_delegate respondsToSelector: @selector(canvas:shouldApplyDrag:)] && [_delegate canvas: self shouldApplyDrag: _drag];
}

- (void)moveToProposed
{
  for (NSString *k in _drag.keys)
    {
      [_glides removeObjectForKey: k];
      [_children[k] setFrameOrigin: [_drag.proposedPositions[k] pointValue]];
    }
  [self placeOverlaysForKeys: _drag.keys];
}

/* What a drag draws where it now is, in canvas points: the dragged
   children with their shadows and overlays, the connectors that end at
   them, the drop target's ring and the guides. A step of a drag marks this
   before and after, not the whole canvas: on GNUstep a mark on a view that
   isn't opaque draws everything under it again. */
- (NSRect)dragRect
{
  NSRect u = NSZeroRect;
  CGFloat s = _camera.scale > 0 ? _camera.scale : 1, room = 40 * s + 6;
  for (NSString *k in _drag.keys)
    if (_children[k]) u = NSUnionRect(u, NSInsetRect([self canvasRectForWorldRect: [_children[k] frame]], -room, -room));
  for (NSString *ok in _anchors)
    {
      NSView *v = _children[ok];
      if (v == nil || [v isHidden] || ![_drag.keys containsObject: _anchors[ok].anchorKey]) continue;
      u = NSUnionRect(u, NSInsetRect([v convertRect: [v bounds] toView: self], -room, -room));
    }
  for (NSString *key in _connectorOrder)
    {
      TRCanvasConnector *c = _connectors[key];
      NSPoint a, b;
      if (![_drag.keys containsObject: c->from] && ![_drag.keys containsObject: c->to]) continue;
      if (![self getConnectorStart: &a end: &b forKey: key]) continue;
      a = [self canvasPointForWorldPoint: a];
      b = [self canvasPointForWorldPoint: b];
      u = NSUnionRect(u, NSInsetRect(NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(a.x - b.x), fabs(a.y - b.y)), -10 - c->width, -10 - c->width));
    }
  if (_drag.dropTargetKey)
    u = NSUnionRect(u, NSInsetRect([self canvasRectForWorldRect: [_children[_drag.dropTargetKey] frame]], -8, -8));
  for (TRCanvasGuide *g in _drag.guides)
    {
      NSPoint a = [self canvasPointForWorldPoint: g.vertical ? NSMakePoint(g.position, g.from) : NSMakePoint(g.from, g.position)];
      NSPoint b = [self canvasPointForWorldPoint: g.vertical ? NSMakePoint(g.position, g.to) : NSMakePoint(g.to, g.position)];
      u = NSUnionRect(u, NSInsetRect(NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(a.x - b.x), fabs(a.y - b.y)), -2, -2));
    }
  return NSIntersectionRect(NSIntegralRect(u), [self bounds]);
}

- (void)restoreDragStart:(BOOL)animated
{
  for (NSString *k in _drag.keys)
    [self setPosition: [_drag.startPositions[k] pointValue] forKey: k animated: animated];
}

- (void)finishDrag
{
  /* Back to their places in the stack (a group stays behind its cards). */
  if (_stackBeforeDrag)
    {
      NSView *below = nil;
      for (NSView *v in _stackBeforeDrag)
        {
          if ([v superview] != _world) continue;
          [_world addSubview: v positioned: NSWindowAbove relativeTo: below];
          below = v;
        }
      _stackBeforeDrag = nil;
    }
  [self applyZOrder];
  _drag = nil;
  [_under setNeedsDisplay: YES];
  [_over setNeedsDisplay: YES];
}

/* Escape cancels a drag: the children go back. */
- (void)cancelOperation:(id)sender
{
  if (_drag == nil) return;
  _drag.phase = TRCanvasDragPhaseCancelled;
  [self askDelegate];
  [self restoreDragStart: YES];
  [self finishDrag];
  _press = TRPressNone;
}

- (void)keyDown:(NSEvent *)event
{
  if (_drag && [[event charactersIgnoringModifiers] isEqualToString: @"\e"]) { [self cancelOperation: self]; return; }
  [super keyDown: event];
}

- (BOOL)acceptsFirstResponder { return _drag != nil; }

- (void)beginMoving
{
  if (!_snapshotsWhileMoving || _snapshot != nil || [self window] == nil) return;
  NSRect b = [self bounds];
  NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect: b];
  if (rep == nil) return;
  [self cacheDisplayInRect: b toBitmapImageRep: rep];
  _snapshot = [[TRCanvasSnapshot alloc] initWithFrame: b];
  _snapshot.rep = rep;
  _snapshot.taken = _camera;
  _snapshot.now = _camera;
  [_world setHidden: YES];
  [_pins setHidden: YES];
  [self addSubview: _snapshot positioned: NSWindowBelow relativeTo: _over];
}

- (void)endMoving
{
  [_restTimer invalidate];
  _restTimer = nil;
  if (_snapshot == nil) return;
  [_snapshot removeFromSuperview];
  _snapshot = nil;
  [_world setHidden: NO];
  [_pins setHidden: NO];
  [self placeOverlaysAnchoredTo: nil screenOnly: YES];
  [self setNeedsDisplay: YES];
}

/* A wheel has no end: the gesture ends after a short rest. */
- (void)restSoon
{
  [_restTimer invalidate];
  _restTimer = [NSTimer scheduledTimerWithTimeInterval: 0.15 target: self selector: @selector(restTimer:) userInfo: nil repeats: NO];
}
- (void)restTimer:(NSTimer *)t { _restTimer = nil; [self endMoving]; }

- (void)scrollWheel:(NSEvent *)event
{
  CGFloat dx = [event deltaX], dy = [event deltaY];
  BOOL precise = NO;
  BOOL ended = NO;
#ifndef GNUSTEP
  precise = [event hasPreciseScrollingDeltas];
  dx = [event scrollingDeltaX];
  dy = [event scrollingDeltaY];
  ended = ([event phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0
          || ([event momentumPhase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
#endif
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  NSUInteger mods = [event modifierFlags];
  [self beginMoving];
  if (mods & (NSEventModifierFlagControl | NSEventModifierFlagCommand))
    {
      CGFloat lines = MAX(-10, MIN(10, precise ? dy / 10.0 : dy));
      if (lines != 0)
        {
          [self stopCameraGlide];
          [self zoomBy: pow(1.1, lines) aboutPoint: p];
          [self sendCameraActionZoomed: YES];
        }
    }
  else
    {
      CGFloat line = precise ? 1 : 10;
      if ((mods & NSEventModifierFlagShift) && dx == 0) { dx = dy; dy = 0; }
      if (dx != 0 || dy != 0)
        {
          [self stopCameraGlide];
          [self panBy: NSMakeSize(dx * line, dy * line)];
          [self sendCameraActionZoomed: NO];
        }
    }
  if (ended) [self endMoving]; else [self restSoon];
}

#ifndef GNUSTEP
- (void)magnifyWithEvent:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  [self beginMoving];
  [self stopCameraGlide];
  [self zoomBy: 1 + [event magnification] aboutPoint: p];
  [self sendCameraActionZoomed: YES];
  if ([event phase] & (NSEventPhaseEnded | NSEventPhaseCancelled)) { [self endMoving]; return; }
  [self restSoon];
}
#endif

- (void)mouseDown:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  BOOL shift = ([event modifierFlags] & NSEventModifierFlagShift) != 0;
  [self stopCameraGlide];
  _pressPoint = p;
  _lastDrag = p;
  _dragRefused = NO;
  NSString *key = [self keyAtCanvasPoint: p excluding: nil];
  if (key && _anchors[key])
    {
      /* An overlay: a click, never a drag or a selection. */
      _press = TRPressChild;
      _pressKey = key;
      _dragRefused = YES;
      return;
    }
  if (key)
    {
      _press = TRPressChild;
      _pressKey = key;
      if (shift)
        {
          NSMutableArray *sel = [_selected mutableCopy];
          if ([sel containsObject: key]) [sel removeObject: key]; else [sel addObject: key];
          [self changeSelection: sel];
        }
      else if (![_selected containsObject: key])
        [self changeSelection: @[ key ]];
      return;
    }
  _pressKey = nil;
  _pressConnector = [self connectorKeyAtCanvasPoint: p];
  if (shift != _backgroundDragSelects)
    {
      _press = TRPressMarquee;
      _marqueeBase = shift ? _selected : @[];
      NSPoint w = [self worldPointForCanvasPoint: p];
      _marquee = NSMakeRect(w.x, w.y, 0, 0);
      return;
    }
  _press = TRPressBackground;
  _panning = YES;
}

- (void)mouseDragged:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  switch (_press)
    {
    case TRPressBackground:
      [self beginMoving];
      [self panBy: NSMakeSize(p.x - _lastDrag.x, p.y - _lastDrag.y)];
      _lastDrag = p;
      [self sendCameraActionZoomed: NO];
      return;
    case TRPressMarquee:
      {
        NSPoint a = [self worldPointForCanvasPoint: _pressPoint], b = [self worldPointForCanvasPoint: p];
        _marquee = NSMakeRect(MIN(a.x, b.x), MIN(a.y, b.y), fabs(b.x - a.x), fabs(b.y - a.y));
        NSMutableArray *sel = [_marqueeBase mutableCopy];
        for (NSString *k in _order)
          if (!_anchors[k] && ![_mouseIgnored containsObject: k] && ![_children[k] isHidden]
              && NSIntersectsRect([_children[k] frame], _marquee) && ![sel containsObject: k])
            [sel addObject: k];
        for (NSUInteger vi = 0; vi < [_vKeys count]; vi++)
          if (NSIntersectsRect([_vFrames[vi] rectValue], _marquee) && ![sel containsObject: _vKeys[vi]])
            [sel addObject: _vKeys[vi]];
        [self changeSelection: sel];
        [_over setNeedsDisplay: YES];
        _lastDrag = p;
        return;
      }
    case TRPressChild:
      {
        if (_dragRefused) return;
        if (_drag == nil)
          {
            if (hypot(p.x - _pressPoint.x, p.y - _pressPoint.y) < 3) return;
            NSMutableArray *keys = [NSMutableArray arrayWithObject: _pressKey];
            if ([_selected containsObject: _pressKey])
              for (NSString *k in _selected) if (![keys containsObject: k]) [keys addObject: k];
            NSMutableDictionary *start = [NSMutableDictionary dictionary];
            for (NSString *k in keys) start[k] = [NSValue valueWithPoint: [self positionForKey: k]];
            _drag = [TRCanvasDrag new];
            _drag.key = _pressKey;
            _drag.keys = keys;
            _drag.startPositions = start;
            _drag.proposedPositions = start;
            _drag.guides = @[];
            _drag.phase = TRCanvasDragPhaseBegan;
            if (![self askDelegate]) { _drag = nil; _dragRefused = YES; return; }
            [[self window] makeFirstResponder: self];
            /* The dragged children come to the front while they move. */
            _stackBeforeDrag = [[_world subviews] copy];
            /* Each brings its world overlays (pins, tokens, a stack's peek
               strips) with it: those under it (z < 0) stay under it, the
               rest stay over it, each in z order (cardtable's fix). */
            for (NSString *k in keys)
              {
                NSMutableArray<NSString *> *under = [NSMutableArray array], *over = [NSMutableArray array];
                for (NSString *ok in _order)
                  {
                    TRCanvasAnchorSpec *a = _anchors[ok];
                    if (a == nil || !a.scales || ![a.anchorKey isEqualToString: k]) continue;
                    [([_z[ok] integerValue] < 0 ? under : over) addObject: ok];
                  }
                [self sortKeysByZ: under];
                [self sortKeysByZ: over];
                for (NSString *ok in under) [_world addSubview: _children[ok] positioned: NSWindowAbove relativeTo: nil];
                [_world addSubview: _children[k] positioned: NSWindowAbove relativeTo: nil];
                for (NSString *ok in over) [_world addSubview: _children[ok] positioned: NSWindowAbove relativeTo: nil];
              }
          }
        BOOL began = _drag.phase == TRCanvasDragPhaseBegan;
        NSRect was = [self dragRect];
        _drag.phase = TRCanvasDragPhaseChanged;
        [self proposeDelta: NSMakePoint((p.x - _pressPoint.x) / _camera.scale, (p.y - _pressPoint.y) / _camera.scale)
                      free: TRCanvasFreePlacement(event)];
        [self updateDropTargetAt: p];
        if ([self askDelegate]) [self moveToProposed];
        if (began) [_under setNeedsDisplay: YES];   /* the grid comes up, and stays until the drop */
        NSRect now = [self dragRect];
        [_over setNeedsDisplayInRect: was];
        [_over setNeedsDisplayInRect: now];
        _lastDrag = p;
        return;
      }
    default:
      [super mouseDragged: event];
    }
}

- (void)mouseUp:(NSEvent *)event
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  BOOL moved = hypot(p.x - _pressPoint.x, p.y - _pressPoint.y) >= 3;
  BOOL shift = ([event modifierFlags] & NSEventModifierFlagShift) != 0;
  int press = _press;
  _press = TRPressNone;
  _panning = NO;
  if (press == TRPressChild)
    {
      if (_drag)
        {
          [self proposeDelta: NSMakePoint((p.x - _pressPoint.x) / _camera.scale, (p.y - _pressPoint.y) / _camera.scale)
                        free: TRCanvasFreePlacement(event)];
          [self updateDropTargetAt: p];
          _drag.phase = TRCanvasDragPhaseEnded;
          if ([self askDelegate]) [self moveToProposed]; else [self restoreDragStart: YES];
          [self finishDrag];
          return;
        }
      if (!moved && (!_dragRefused || _anchors[_pressKey]))
        {
          if (!shift && [_selected count] > 1 && !_anchors[_pressKey]) [self changeSelection: @[ _pressKey ]];
          if ([_delegate respondsToSelector: @selector(canvas:didClickKey:event:)]) [_delegate canvas: self didClickKey: _pressKey event: event];
        }
      return;
    }
  if (press == TRPressMarquee)
    {
      [_over setNeedsDisplay: YES];
      if (moved) return;
    }
  else if (press == TRPressBackground)
    {
      [self endMoving];
      if (moved) return;
    }
  else
    {
      [super mouseUp: event];
      return;
    }
  /* A click on a connector. */
  if (_pressConnector && [_pressConnector isEqual: [self connectorKeyAtCanvasPoint: p]])
    {
      NSString *k = _pressConnector;
      _pressConnector = nil;
      _clickedConnectorKey = k;
      TRCanvasConnector *c = _connectors[k];
      if (c->action && _target) [NSApp sendAction: c->action to: _target from: self];
      if ([_delegate respondsToSelector: @selector(canvas:didClickConnectorKey:)]) [_delegate canvas: self didClickConnectorKey: k];
      return;
    }
  /* A click on the background. */
  if (!shift) [self changeSelection: @[]];
  if ([_delegate respondsToSelector: @selector(canvas:didClickKey:event:)]) [_delegate canvas: self didClickKey: nil event: event];
}

/* ---- Drawing over and under the children ---- */

- (NSRect)canvasRectForWorldRect:(NSRect)w
{
  NSPoint o = [self canvasPointForWorldPoint: w.origin];
  return NSMakeRect(o.x, o.y, NSWidth(w) * _camera.scale, NSHeight(w) * _camera.scale);
}

- (void)drawUnderlayInRect:(NSRect)r
{
  if (_drag == nil || _snapGrid <= 0) return;
  CGFloat step = _snapGrid * _camera.scale;
  if (step < 4) return;   /* too dense to read */
  NSColor *c = TRCanvasToken(@"--tr-canvas-grid", [NSColor gridColor]);
  [[c colorWithAlphaComponent: [c alphaComponent] * 0.5] set];
  NSRect b = [self bounds];
  CGFloat x0 = fmod(-_camera.offset.x * _camera.scale, step), y0 = fmod(-_camera.offset.y * _camera.scale, step);
  if (x0 < 0) x0 += step;
  if (y0 < 0) y0 += step;
  for (CGFloat x = x0; x < NSMaxX(b); x += step) NSRectFillUsingOperation(NSMakeRect(floor(x), NSMinY(b), 1, NSHeight(b)), TRCanvasSourceOver);
  for (CGFloat y = y0; y < NSMaxY(b); y += step) NSRectFillUsingOperation(NSMakeRect(NSMinX(b), floor(y), NSWidth(b), 1), TRCanvasSourceOver);
}

/* A ring just outside the child, following its corners on screen. */
static void TRCanvasRing(NSRect r, CGFloat radius, NSColor *c, CGFloat width)
{
  NSBezierPath *path = [NSBezierPath bezierPathWithRoundedRect: NSInsetRect(r, -width, -width)
                                                       xRadius: radius + width yRadius: radius + width];
  [path setLineWidth: width];
  [c set];
  [path stroke];
}

- (CGFloat)screenRadiusOfChild:(NSView *)v
{
  if (![v isKindOfClass: [TRBoxView class]]) return 0;
  CGFloat rad = [((TRBoxView *)v).style.otherDeclarations[@"border-radius"] doubleValue];
  return MIN(MAX(0, rad), MIN(NSWidth([v frame]), NSHeight([v frame])) / 2) * _camera.scale;
}

- (void)drawOverlayInRect:(NSRect)r
{
  NSColor *sel = TRCanvasToken(@"--tr-canvas-selection", [NSColor selectedControlColor]);
  for (NSString *k in _selected)
    {
      NSView *v = _children[k];
      if (v == nil || [v isHidden]) continue;
      TRCanvasRing([self canvasRectForWorldRect: [v frame]], [self screenRadiusOfChild: v], sel, 2);
    }
  if (_drag.dropTargetKey)
    {
      NSColor *drop = TRCanvasToken(@"--tr-canvas-drop", sel);
      NSView *tv = _children[_drag.dropTargetKey];
      NSRect f = [self canvasRectForWorldRect: [tv frame]];
      /* A ring only: a fill over the target would also tint the dragged
         children above it. */
      TRCanvasRing(f, [self screenRadiusOfChild: tv], drop, 3);
    }
  if (_press == TRPressMarquee && !NSIsEmptyRect(_marquee))
    {
      NSRect m = [self canvasRectForWorldRect: _marquee];
      [[sel colorWithAlphaComponent: 0.12] set];
      NSRectFillUsingOperation(m, TRCanvasSourceOver);
      NSBezierPath *path = [NSBezierPath bezierPathWithRect: NSInsetRect(m, 0.5, 0.5)];
      [path setLineWidth: 1];
      [sel set];
      [path stroke];
    }
  if ([_drag.guides count])
    {
      [TRCanvasToken(@"--tr-guide", [NSColor redColor]) set];
      for (TRCanvasGuide *g in _drag.guides)
        {
          NSPoint a = g.vertical ? NSMakePoint(g.position, g.from) : NSMakePoint(g.from, g.position);
          NSPoint z = g.vertical ? NSMakePoint(g.position, g.to) : NSMakePoint(g.to, g.position);
          a = [self canvasPointForWorldPoint: a];
          z = [self canvasPointForWorldPoint: z];
          NSRect line = g.vertical ? NSMakeRect(floor(a.x), a.y, 1, z.y - a.y) : NSMakeRect(a.x, floor(a.y), z.x - a.x, 1);
          NSRectFillUsingOperation(line, TRCanvasSourceOver);
        }
    }
}

@end

@implementation TRCanvasLayer
- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return NO; }
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (void)drawRect:(NSRect)r
{
  TRCanvasView *cv = _canvas;
  if (_over) [cv drawOverlayInRect: r]; else [cv drawUnderlayInRect: r];
}
@end
