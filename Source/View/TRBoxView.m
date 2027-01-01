/* TRBoxView.m - an NSView container laid out by Trellis.

   Only public AppKit API is used, so this builds unchanged on GNUstep and
   on macOS.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRListSelection+Internal.h"
#import "TRWindowUnits.h"
#import "TRCanvasView.h"
#import "TRBoxView.h"
#import "TRBoxView+Internal.h"
#import "TRPopover.h"
#import "TRTransition.h"
#import "TRPaintMotion.h"
#import "TRRollingCell.h"
#import "TRPress.h"
#import "TRTransformOverlay.h"
#import "TRNamedMotion.h"
#import "TRLayoutAction.h"
#import "TRToolTip.h"
#import "TRFocus.h"
#import "TRContextMenu+Internal.h"
#import "TRDrag+Internal.h"
#import "TRDatePicker.h"
#import "TRBackground.h"
#import "TRGradient.h"
#import "TRWindowHeader.h"
#import "TRIcon.h"
#import "TRNode+Internal.h"
#include "TRTrace.h"
#import "TRViewMeasure.h"
#import "TRVirtualBox.h"
#import "TRSplitView.h"
#import "TRLoader.h"
#import "TRWrapButton.h"
#import "TRToggleButton.h"
#import "TRTextArea.h"
#import <objc/runtime.h>
#import <objc/message.h>
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

/* TRWindowHeader's: the controls it put in the toolbar or title bar. */
@protocol TRInstalledKeyViewItems
- (NSArray<NSView *> *)trellisInstalledKeyViewItems;
@end

#ifdef GNUSTEP
/* -tr-theme-style on a box (since 0.14; cromatic-theme): the theme paints
   the box's surface, its material, in the border-box shape CSS gives, and
   says whether it did. CSS still lays the box out and draws its border.
   A theme without the method, or one that answers NO, gets the
   background-color as before. */
@protocol TRThemeSurface
- (BOOL)drawTrellisSurfaceStyle:(NSString *)style inPath:(NSBezierPath *)path
                          frame:(NSRect)frame view:(NSView *)view;
@end
#endif


/* TRLoader.m: the content size of a <scroll> sized by its content. */
@interface TRCanvasView (TRChildLayers)
- (BOOL)tr_holdsChildren:(NSView *)view;   /* TRCanvasView.m */
@end

@interface TRScrollBox (TRFitContent)
- (TRSize)tr_contentSizeForWidth:(TRFloat)w;
@end
#include <time.h>
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

static char kTRTabIndexKey, kTRA11yLabelKey, kTRA11yTitleKey, kTRA11yRoleKey, kTRA11yCollectionKey, kTRA11yPositionKey;
/* What a text control looked like before a style first set its font or
   text colour: a later style that names neither puts it back (a role's
   row going from selected to not, unread to read; mail-client). */
static char kTRBaseFontKey, kTRBaseTextColorKey;
static char kTRLineHeightKey;   /* NSNumber: the CSS line-height in points, on a text control */
static char kTRLetterSpacingKey;   /* NSNumber: the CSS letter-spacing in points */

/* An associated object can't be weak (OBJC_ASSOCIATION_ASSIGN doesn't
   zero), so a view's title view is held weakly by a small retained box:
   reading it after the title view is gone gives nil, not a freed pointer. */
@interface TRWeakTitleRef : NSObject
{
@public
  __weak NSView *view;
}
@end
@implementation TRWeakTitleRef
@end

/* Cocoa's NSAccessibility setters, called only where they exist. */
static void TRSendObject(NSView *v, NSString *selName, id value)
{
  SEL sel = NSSelectorFromString(selName);
  if ([v respondsToSelector: sel]) ((void (*)(id, SEL, id))objc_msgSend)(v, sel, value);
}

static void TRSendBool(NSView *v, NSString *selName, BOOL value)
{
  SEL sel = NSSelectorFromString(selName);
  if ([v respondsToSelector: sel]) ((void (*)(id, SEL, BOOL))objc_msgSend)(v, sel, value);
}

static void TRSetAccessibilityLabelImpl(NSView *, NSString *);
static NSString *TRAccessibilityLabelImpl(NSView *);
static void TRSetAccessibilityTitleViewImpl(NSView *, NSView *);
static NSView *TRAccessibilityTitleViewImpl(NSView *);
static void TRSetAccessibilityRoleImpl(NSView *, NSString *);
static NSString *TRAccessibilityRoleImpl(NSView *);
/* Off only in tests that compare against a full frame pass. */
BOOL gTRSkipUnchangedApply = YES;

/* A change inside a <scroll>'s content box (a layout root of its own)
   marks the scroll view's node in the tree around it dirty. A layout of
   that outer root then reaches the scroll view (-setFrame:, which lays
   the content out) instead of skipping it as an unchanged subtree; the
   change used to wait for the content box's own turn of the run loop
   (AIManager's ask view, 0.12 and 0.13). The same path a resize takes,
   and a hidden scroll isn't touched. (Laying the content boxes out
   from the root's layout instead sent GNUstep's autohiding scroller
   into endless recursion in AIManager.) */
static BOOL TRIsScrollContentBox(TRBoxView *b)
{
  NSScrollView *sv = [b enclosingScrollView];
  return [sv isKindOfClass: [TRScrollBox class]] && [(TRScrollBox *)sv contentBox] == b;
}

@interface TRBoxView (TRSchedulingForward)
- (void)scheduleLayout;
@end

/* What bindings hold for the end of the turn, before a layout or a draw
   shows the views without it. Not from within a layout, whose boxes are
   being walked. */
void TRBindingFlush(void);   /* TRBinding.m */
static int gTRLayoutDepth = 0;
static void TRTakePendingBindings(void)
{
  if (gTRLayoutDepth == 0 && [NSThread isMainThread]) TRBindingFlush();
}
BOOL TRBindingPending(void);
/* The outermost draw only: a draw walks the subviews too. */
static int gTRDrawDepth = 0;
static void TRLayOutPendingBindings(TRBoxView *box)
{
  if (gTRDrawDepth == 0 && gTRLayoutDepth == 0 && [NSThread isMainThread] && TRBindingPending()) [box layoutTrellisIfNeeded];
}

static void TRSetTabIndexImpl(NSView *, NSInteger);
BOOL TRTransitionHoldsHidden(NSView *v);   /* TRTransition.m: a view a running transition hides */
static NSInteger TRTabIndexImpl(NSView *);
static void TRApplyLeafStyleImpl(NSView *, NSString *);
static void TRSetEnabledImpl(NSView *, BOOL);

static void TRSendInteger(NSView *v, NSString *selName, NSInteger value)
{
  SEL sel = NSSelectorFromString(selName);
  if ([v respondsToSelector: sel]) ((void (*)(id, SEL, NSInteger))objc_msgSend)(v, sel, value);
}

static void TRSetAccessibilityLabelImpl(NSView *view, NSString *label)
{
  objc_setAssociatedObject(view, &kTRA11yLabelKey, [label copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRSendObject(view, @"setAccessibilityLabel:", label);
}

static NSString *TRAccessibilityLabelImpl(NSView *view)
{
  NSString *l = objc_getAssociatedObject(view, &kTRA11yLabelKey);
  if ([l length]) return l;
  NSView *t = TRAccessibilityTitleViewImpl(view);
  if ([t isKindOfClass: [NSTextField class]]) return [(NSTextField *)t stringValue];
  return nil;
}

static void TRSetAccessibilityTitleViewImpl(NSView *view, NSView *titleView)
{
  TRWeakTitleRef *ref = nil;
  if (titleView != nil)
    {
      ref = [TRWeakTitleRef new];
      ref->view = titleView;
    }
  objc_setAssociatedObject(view, &kTRA11yTitleKey, ref, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRSendObject(view, @"setAccessibilityTitleUIElement:", titleView);
  if (titleView) TRSendObject(titleView, @"setAccessibilityServesAsTitleForUIElements:", @[view]);
}

static NSView *TRAccessibilityTitleViewImpl(NSView *view)
{
  TRWeakTitleRef *ref = objc_getAssociatedObject(view, &kTRA11yTitleKey);
  return ref ? ref->view : nil;
}

static void TRSetAccessibilityRoleImpl(NSView *view, NSString *role)
{
  objc_setAssociatedObject(view, &kTRA11yRoleKey, [role copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  if ([role isEqualToString: @"none"])
    TRSendBool(view, @"setAccessibilityElement:", NO);
  else if ([role isEqualToString: @"group"])
    {
      TRSendBool(view, @"setAccessibilityElement:", YES);
      TRSendObject(view, @"setAccessibilityRole:", @"AXGroup");   /* NSAccessibilityGroupRole */
    }
}

/* What the loader gives an element with action=, as TRPress.m has it. */
void TRSetAccessibilityButton(NSView *view)
{
  objc_setAssociatedObject(view, &kTRA11yRoleKey, @"button", OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRSendBool(view, @"setAccessibilityElement:", YES);
  TRSendObject(view, @"setAccessibilityRole:", @"AXButton");
}

static NSString *TRAccessibilityRoleImpl(NSView *view)
{
  return objc_getAssociatedObject(view, &kTRA11yRoleKey);
}

void TRSetAccessibilityCollection(NSView *view, NSString *role, NSInteger count, NSInteger columns)
{
  objc_setAssociatedObject(view, &kTRA11yRoleKey, [role copy], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(view, &kTRA11yCollectionKey, @[@(count), @(columns)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRSendBool(view, @"setAccessibilityElement:", YES);
  TRSendObject(view, @"setAccessibilityRole:", [role isEqualToString: @"grid"] ? @"AXGrid" : [role isEqualToString: @"outline"] ? @"AXOutline" : @"AXList");
  TRSendInteger(view, @"setAccessibilityRowCount:", columns > 0 ? (count + columns - 1) / columns : count);
  if (columns > 0) TRSendInteger(view, @"setAccessibilityColumnCount:", columns);
}

BOOL TRAccessibilityCollection(NSView *view, NSInteger *count, NSInteger *columns)
{
  NSArray *a = objc_getAssociatedObject(view, &kTRA11yCollectionKey);
  if (a == nil) return NO;
  if (count) *count = [a[0] integerValue];
  if (columns) *columns = [a[1] integerValue];
  return YES;
}

void TRSetAccessibilityPosition(NSView *view, NSInteger index, NSInteger row, NSInteger column)
{
  objc_setAssociatedObject(view, &kTRA11yPositionKey, @[@(index), @(row), @(column)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRSendInteger(view, @"setAccessibilityIndex:", index);
}

BOOL TRAccessibilityPosition(NSView *view, NSInteger *index, NSInteger *row, NSInteger *column)
{
  NSArray *a = objc_getAssociatedObject(view, &kTRA11yPositionKey);
  if (a == nil) return NO;
  if (index) *index = [a[0] integerValue];
  if (row) *row = [a[1] integerValue];
  if (column) *column = [a[2] integerValue];
  return YES;
}

static void TRSetTabIndexImpl(NSView *view, NSInteger index)
{
  objc_setAssociatedObject(view, &kTRTabIndexKey, index ? @(index) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  /* The Tab order is rebuilt on the next scheduled layout. */
  for (NSView *p = [view superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]]) { [(TRBoxView *)p scheduleLayout]; break; }
}

static NSInteger TRTabIndexImpl(NSView *view)
{
  return [objc_getAssociatedObject(view, &kTRTabIndexKey) integerValue];
}

/* ------------------------------------------------------------------ */
#pragma mark Colours

static CGFloat TRHex(NSString *s, NSUInteger i, NSUInteger len)
{
  unsigned v = 0;
  [[NSScanner scannerWithString: [s substringWithRange: NSMakeRange(i, len)]] scanHexInt: &v];
  return len == 1 ? (v * 17) / 255.0 : v / 255.0;
}

/* A fixed CSS colour. CSS hex and rgb() are sRGB: on Cocoa make them in
   sRGB (calibrated would be generic RGB, and shift on screen); GNUstep
   treats calibrated RGB as sRGB. */
static NSColor *TRSRGB(CGFloat r, CGFloat g, CGFloat b, CGFloat a)
{
#ifdef GNUSTEP
  return [NSColor colorWithCalibratedRed: r green: g blue: b alpha: a];
#else
  return [NSColor colorWithSRGBRed: r green: g blue: b alpha: a];
#endif
}

/* A theme colour by its key in the System list, or nil (asked only when
   the list has it: libs-gui logs every miss). */
static NSColor *TRThemeListColor(NSArray<NSString *> *names)
{
#ifdef GNUSTEP
  NSColorList *system = [NSColorList colorListNamed: @"System"];
  NSArray *keys = [system allKeys];
  for (NSString *k in names)
    if ([keys containsObject: k])
      {
        NSColor *t = [system colorWithKey: k];
        if (t != nil) return t;
      }
#endif
  (void)names;
  return nil;
}

static CGFloat TRLuminance(NSColor *c)
{
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (rgb == nil) return 1;
  CGFloat v[3] = { [rgb redComponent], [rgb greenComponent], [rgb blueComponent] };
  for (int i = 0; i < 3; i++) v[i] = v[i] <= 0.03928 ? v[i] / 12.92 : pow((v[i] + 0.055) / 1.055, 2.4);
  return 0.2126 * v[0] + 0.7152 * v[1] + 0.0722 * v[2];
}

#ifdef GNUSTEP
/* Whether text in c (RGB, with its alpha) reads on the window and on a
   view (a list, a card): 4.5:1 or better on each, WCAG's AA. */
static BOOL TRReadsOnBackgrounds(NSColor *c)
{
  NSColor *t = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (t == nil) return NO;
  for (NSString *name in @[ @"-tr-window-background", @"Canvas" ])
    {
      NSColor *b = [TRColorFromCSS(name) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      if (b == nil) continue;
      CGFloat a = [t alphaComponent];
      CGFloat x = TRLuminance([NSColor colorWithCalibratedRed: a * [t redComponent] + (1 - a) * [b redComponent]
                                                        green: a * [t greenComponent] + (1 - a) * [b greenComponent]
                                                         blue: a * [t blueComponent] + (1 - a) * [b blueComponent] alpha: 1]);
      CGFloat y = TRLuminance(b);
      if ((MAX(x, y) + 0.05) / (MIN(x, y) + 0.05) < 4.5) return NO;
    }
  return YES;
}
#endif

/* A colour for each appearance. On Cocoa a dynamic colour (it follows
   the view's appearance when drawn); on GNUstep, which has no appearance
   API, picked now by the theme's text background (a dark Canvas is the
   dark appearance; a theme change redraws and asks again). */
static NSColor *TRPerAppearance(NSString *name, NSColor *light, NSColor *dark)
{
#ifdef GNUSTEP
  (void)name;
  return TRLuminance([NSColor textBackgroundColor]) < 0.2 ? dark : light;
#else
  if (@available(macOS 10.15, *))
    return [NSColor colorWithName: name dynamicProvider: ^NSColor *(NSAppearance *ap) {
      BOOL d = [[ap bestMatchFromAppearancesWithNames: @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
                 isEqualToString: NSAppearanceNameDarkAqua];
      return d ? dark : light;
    }];
  return light;
#endif
}

/* var(--name[, fallback]) in a value replaced from the token table,
   innermost first, so a fallback may hold another var(). On failure
   *missing names the token (or "(unclosed var())") and the value comes
   back as far as it got. */
static NSString *TRResolveVarsInValue(NSString *piece, NSDictionary *vars, NSString **missing)
{
  NSCharacterSet *ws = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  for (int pass = 0; pass < 8 && [piece rangeOfString: @"var("].location != NSNotFound; pass++)
    {
      NSRange r = [piece rangeOfString: @"var(" options: NSBackwardsSearch];   /* innermost first */
      NSUInteger j = NSMaxRange(r), d = 1, m = [piece length];
      while (j < m && d) { unichar c = [piece characterAtIndex: j++]; if (c == '(') d++; else if (c == ')') d--; }
      if (d) { if (missing) *missing = @"(unclosed var())"; return piece; }
      NSString *inner = [piece substringWithRange: NSMakeRange(NSMaxRange(r), j - 1 - NSMaxRange(r))];
      NSRange comma = [inner rangeOfString: @","];
      NSString *name = [(comma.location == NSNotFound ? inner : [inner substringToIndex: comma.location])
                         stringByTrimmingCharactersInSet: ws];
      NSString *fb = comma.location == NSNotFound ? nil : [[inner substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet: ws];
      NSString *value = vars[name] ?: fb;
      if (value == nil) { if (missing) *missing = name; return piece; }
      piece = [piece stringByReplacingCharactersInRange: NSMakeRange(r.location, j - r.location) withString: value];
    }
  return piece;
}

NSColor *TRColorFromCSS(NSString *css)
{
  /* var(): the token's value now (the running theme's tokens, its pack's
     included). A theme change doesn't redo it: ask again. */
  if ([css rangeOfString: @"var("].location != NSNotFound)
    {
      NSString *missing = nil;
      NSString *v = TRResolveVarsInValue(css, [TRMarkupDocument builtinCustomProperties], &missing);
      if (missing != nil || [v rangeOfString: @"var("].location != NSNotFound) return nil;
      return TRColorFromCSS(v);
    }
  /* A material, where only a colour will do (a control, a canvas). */
  if (TRMaterialIn(css)) return [[TRBackground of: @{ @"background": css }] middle];
  /* -tr-system(key[, fallback]): a colour from the System colour list by
     its key (case kept), where the theme defines it, else the fallback.
     Packs use it for colours that follow light, dark and high contrast. */
  NSString *raw = [css stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  if ([[raw lowercaseString] hasPrefix: @"-tr-system("] && [raw hasSuffix: @")"])
    {
      NSString *inner = [raw substringWithRange: NSMakeRange(11, [raw length] - 12)];
      NSRange comma = [inner rangeOfString: @","];
      NSCharacterSet *ws = [NSCharacterSet whitespaceCharacterSet];
      NSString *key = [(comma.location == NSNotFound ? inner : [inner substringToIndex: comma.location])
                        stringByTrimmingCharactersInSet: ws];
      NSString *fallback = comma.location == NSNotFound ? nil
        : [[inner substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet: ws];
      NSColorList *system = [NSColorList colorListNamed: @"System"];
      if ([key length] && [[system allKeys] containsObject: key])
        {
          NSColor *col = [system colorWithKey: key];
          if (col != nil) return col;
        }
      return [fallback length] ? TRColorFromCSS(fallback) : nil;
    }
  NSString *c = [raw lowercaseString];
  if ([c hasPrefix: @"#"])
    {
      NSString *h = [c substringFromIndex: 1];
      NSUInteger n = [h length];
      if (n == 3 || n == 4)
        return TRSRGB(TRHex(h, 0, 1), TRHex(h, 1, 1), TRHex(h, 2, 1), n == 4 ? TRHex(h, 3, 1) : 1);
      if (n == 6 || n == 8)
        return TRSRGB(TRHex(h, 0, 2), TRHex(h, 2, 2), TRHex(h, 4, 2), n == 8 ? TRHex(h, 6, 2) : 1);
      return nil;
    }
  if ([c hasPrefix: @"rgb"])
    {
      NSRange open = [c rangeOfString: @"("], close = [c rangeOfString: @")"];
      if (open.location == NSNotFound || close.location == NSNotFound) return nil;
      NSString *inner = [c substringWithRange: NSMakeRange(NSMaxRange(open), close.location - NSMaxRange(open))];
      inner = [inner stringByReplacingOccurrencesOfString: @"/" withString: @","];
      NSMutableArray *parts = [NSMutableArray array];
      for (NSString *p in [inner componentsSeparatedByCharactersInSet:
                             [NSCharacterSet characterSetWithCharactersInString: @", "]])
        if ([p length]) [parts addObject: p];
      if ([parts count] < 3) return nil;
      CGFloat a = [parts count] > 3 ? [parts[3] doubleValue] : 1;
      if ([parts count] > 3 && [parts[3] hasSuffix: @"%"]) a /= 100.0;
      return TRSRGB([parts[0] doubleValue] / 255.0, [parts[1] doubleValue] / 255.0,
                    [parts[2] doubleValue] / 255.0, a);
    }
  /* color(srgb r g b / a), numbers from 0 to 1: finer steps than rgb(),
     and not kept by TRPaintColor. A transition's colours are written so. */
  if ([c hasPrefix: @"color(srgb "] && [c hasSuffix: @")"])
    {
      double v[4] = { 0, 0, 0, 1 };
      int n = sscanf([c UTF8String], "color(srgb %lf %lf %lf / %lf", &v[0], &v[1], &v[2], &v[3]);
      return n >= 3 ? TRSRGB(v[0], v[1], v[2], v[3]) : nil;
    }
  /* CSS system colours (CSS Color 4) map to AppKit's dynamic colours, so
     they follow the appearance (Light/Dark on macOS, the theme on
     GNUstep). Use them instead of fixed colours for backgrounds and text. */
  {
    static NSDictionary *sys;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
      sys = @{ @"canvas": @"textBackgroundColor", @"canvastext": @"textColor",
               @"field": @"controlBackgroundColor", @"fieldtext": @"controlTextColor",
               @"buttonface": @"controlColor", @"buttontext": @"controlTextColor",
               @"buttonborder": @"gridColor",
               @"graytext": @"secondaryLabelColor|disabledControlTextColor",
               @"highlight": @"selectedTextBackgroundColor", @"highlighttext": @"selectedTextColor",
               @"selecteditem": @"selectedContentBackgroundColor|selectedControlColor",
               @"selecteditemtext": @"alternateSelectedControlTextColor",
               @"accentcolor": @"controlAccentColor|selectedControlColor",
               @"accentcolortext": @"alternateSelectedControlTextColor",
               @"linktext": @"linkColor|selectedControlColor",
               @"mark": @"findHighlightColor|yellowColor", @"marktext": @"blackColor",   /* Mark is a light highlight in both appearances */
               /* Trellis extensions */
               @"-tr-window-background": @"windowBackgroundColor",
               @"-tr-separator": @"separatorColor|gridColor",
               @"-tr-secondary-text": @"secondaryLabelColor|disabledControlTextColor",
               @"-tr-placeholder": @"placeholderTextColor|disabledControlTextColor",   /* an empty field's hint */
               @"-tr-error": @"systemRedColor|redColor",
               @"-tr-success": @"systemGreenColor|greenColor" };
    });
    /* Soft warning tint: like Mark, a light pair that reads the same in
       both appearances (fixed, so it never flips to a dark brown). */
    /* Hover and pressed state layers (0.14): the text colour, faint, so
       they read in both appearances and over any fill (libadwaita: 7%
       and 16%). */
    /* -tr-subtle-fill (0.14): the faintest of the three, a grouped box
       on the window (System Settings' inset groups, macOS pack). */
    /* -tr-code-fill (0.14.1): behind code, 6%: between subtle and hover,
       so code stays visible on a panel that is itself subtle-filled. */
    if ([c isEqualToString: @"-tr-hover-fill"] || [c isEqualToString: @"-tr-pressed-fill"] || [c isEqualToString: @"-tr-subtle-fill"]
        || [c isEqualToString: @"-tr-code-fill"])
      {
        CGFloat alpha = [c isEqualToString: @"-tr-hover-fill"] ? 0.07 : [c isEqualToString: @"-tr-subtle-fill"] ? 0.04
                      : [c isEqualToString: @"-tr-code-fill"] ? 0.06 : 0.16;
#ifdef GNUSTEP
        /* A named system colour keeps its own alpha: go through RGB. */
        NSColor *t = [[NSColor controlTextColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace] ?: [NSColor blackColor];
        return [NSColor colorWithCalibratedRed: [t redComponent] green: [t greenComponent] blue: [t blueComponent] alpha: alpha];
#else
        return [[NSColor labelColor] colorWithAlphaComponent: alpha];   /* stays dynamic (Light/Dark) */
#endif
      }
    if ([c isEqualToString: @"-tr-warning-background"])
      return TRSRGB(0xFC/255.0, 0xEE/255.0, 0xDD/255.0, 1);
    if ([c isEqualToString: @"-tr-warning-text"])
      return TRSRGB(0x8A/255.0, 0x3B/255.0, 0x06/255.0, 1);
    /* Success as text: a green that reads on a light surface (5:1 on
       white); GNUstep's greenColor is #00ff00. */
    /* Tints for a callout's fill (0.14, macOS pack): the system orange or
       red, faint, so text in the text colour reads on it in either
       appearance (a fixed cream fill turned Dark's buttons unreadable). */
    if ([c isEqualToString: @"-tr-warning-tint"] || [c isEqualToString: @"-tr-error-tint"])
      {
        BOOL warn = [c isEqualToString: @"-tr-warning-tint"];
#ifdef GNUSTEP
        NSColor *t = [(warn ? [NSColor orangeColor] : [NSColor redColor]) colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        return [NSColor colorWithCalibratedRed: [t redComponent] green: [t greenComponent] blue: [t blueComponent] alpha: warn ? 0.18 : 0.14];
#else
        return [(warn ? [NSColor systemOrangeColor] : [NSColor systemRedColor]) colorWithAlphaComponent: warn ? 0.18 : 0.14];
#endif
      }
    /* Errors as text (Card Table: "Stop this work…"): the theme's own red
       (Adwaita sets systemRedColor per appearance), else libadwaita's
       error colours, which read on a light and a dark surface. On Cocoa,
       systemRedColor (dynamic). */
#ifdef GNUSTEP
    if ([c isEqualToString: @"-tr-error"])
      return TRThemeListColor(@[ @"errorTextColor", @"systemRedColor" ])
        ?: TRPerAppearance(@"TRError", TRSRGB(0xC0/255.0, 0x1C/255.0, 0x28/255.0, 1), TRSRGB(0xFF/255.0, 0x7B/255.0, 0x63/255.0, 1));
#endif
    /* Cocoa: errors as text read at 4.5:1 on every background their
       controls sit on: Canvas, the window, a grouped fill and the error
       tint (roles.m). systemRedColor doesn't (light #ff3b30: 2.5:1 on the
       tint over the window; dark #ff453a: 3.3:1), nor does Apple's
       increased-contrast #d70015 on the tint (3.8:1). So: a deeper red in
       light (#bf0010, 4.6:1 at worst) and a lighter one in dark (#ff8a80,
       4.9:1), in every appearance including Increase Contrast (higher
       than Apple's own there). Fills (-tr-error-tint) and borders
       (-tr-error-border) keep systemRedColor. */
#ifndef GNUSTEP
    if ([c isEqualToString: @"-tr-error"])
      {
        if (@available(macOS 10.15, *))
          return [NSColor colorWithName: @"TRErrorText" dynamicProvider: ^NSColor *(NSAppearance *ap) {
            NSString *m = [ap bestMatchFromAppearancesWithNames: @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua,
                                                                    NSAppearanceNameAccessibilityHighContrastAqua,
                                                                    NSAppearanceNameAccessibilityHighContrastDarkAqua ]];
            BOOL dark = [m isEqualToString: NSAppearanceNameDarkAqua]
                        || [m isEqualToString: NSAppearanceNameAccessibilityHighContrastDarkAqua];
            return dark ? TRSRGB(0xFF/255.0, 0x8A/255.0, 0x80/255.0, 1) : TRSRGB(0xBF/255.0, 0x00, 0x10/255.0, 1);
          }];
        return [NSColor systemRedColor];
      }
    if ([c isEqualToString: @"-tr-error-border"]) return [NSColor systemRedColor];
#else
    if ([c isEqualToString: @"-tr-error-border"]) return TRColorFromCSS(@"-tr-error");
#endif
    /* A warning as text straight on a surface (-tr-warning-text needs its
       own light background): libadwaita's warning colours; on Cocoa the
       system orange, darkened in light so it reads on white. */
    if ([c isEqualToString: @"-tr-warning-foreground"])
      return TRThemeListColor(@[ @"warningTextColor", @"warningColor" ])
        ?: TRPerAppearance(@"TRWarningForeground", TRSRGB(0x9C/255.0, 0x6E/255.0, 0x03/255.0, 1),
                           TRSRGB(0xF8/255.0, 0xE4/255.0, 0x5C/255.0, 1));
    /* "Added" beside -tr-error-tint's "removed" (a text comparison). */
    if ([c isEqualToString: @"-tr-success-tint"])
      {
#ifdef GNUSTEP
        NSColor *g = [TRThemeListColor(@[ @"successColor", @"systemGreenColor" ]) ?: TRSRGB(0x2E/255.0, 0xC2/255.0, 0x7E/255.0, 1)
                       colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
        return [NSColor colorWithCalibratedRed: [g redComponent] green: [g greenComponent] blue: [g blueComponent] alpha: 0.16];
#else
        return [[NSColor systemGreenColor] colorWithAlphaComponent: 0.16];
#endif
      }
    if ([c isEqualToString: @"-tr-success-text"])
      {
#ifdef GNUSTEP
        /* The theme's own, per appearance (WinUITheme's successColor). */
        NSColorList *system = [NSColorList colorListNamed: @"System"];
        NSArray *keys = [system allKeys];
        for (NSString *k in @[ @"successTextColor", @"successColor" ])
          if ([keys containsObject: k])
            {
              NSColor *t = [system colorWithKey: k];
              if (t != nil) return t;
            }
        /* Per appearance: dark green on light, libadwaita's bright green
           on dark (the fixed one was dim there; Card Table). */
        return TRPerAppearance(@"TRSuccessText", TRSRGB(0x1A/255.0, 0x7F/255.0, 0x37/255.0, 1),
                               TRSRGB(0x8F/255.0, 0xF0/255.0, 0xA4/255.0, 1));
#else
        /* Per appearance: the fixed dark green was too dim on Dark's
           grouped fill (mac-02, form-dialog "Name available"). Light keeps
           it; Dark takes a bright green (systemGreen's dark value). */
        if (@available(macOS 10.15, *))
          return [NSColor colorWithName: @"TRSuccessText" dynamicProvider: ^NSColor *(NSAppearance *ap) {
            BOOL dark = [[ap bestMatchFromAppearancesWithNames: @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
                          isEqualToString: NSAppearanceNameDarkAqua];
            return dark ? TRSRGB(0x32/255.0, 0xD7/255.0, 0x4B/255.0, 1) : TRSRGB(0x1A/255.0, 0x7F/255.0, 0x37/255.0, 1);
          }];
#endif
        return TRSRGB(0x1A/255.0, 0x7F/255.0, 0x37/255.0, 1);
      }
    /* State colours (0.14), the defaults of the --tr-state-* tokens:
       -tr-state-NAME (a solid fill), -text (text on it), -tint (a pale
       fill, translucent so it sits on any surface) and -tint-text (text
       on the tint over the window or Canvas). Fixed hues per appearance,
       from libadwaita's palette (a tint's text darker on a mid-grey
       window); every text reads at 4.5:1 or better on
       its fill (state-tokens.m). accent follows the theme's accent;
       info is always blue. A theme's pack replaces any of them in
       <theme-tokens>. */
    if ([c hasPrefix: @"-tr-state-"])
      {
        static NSDictionary *pal;
        static dispatch_once_t once;
        /* light, dark; 8 hex digits are RRGGBBAA */
        dispatch_once(&once, ^{
          pal = @{
            @"neutral": @[ @"5e5c64", @"c0bfbc" ], @"neutral-text": @[ @"ffffff", @"241f31" ],
            @"neutral-tint": @[ @"00000014", @"ffffff1a" ], @"neutral-tint-text": @[ @"3d3846", @"deddda" ],
            @"info": @[ @"1c71d8", @"1c71d8" ], @"info-text": @[ @"ffffff", @"ffffff" ],
            @"info-tint": @[ @"3584e426", @"3584e440" ], @"info-tint-text": @[ @"1a5fb4", @"99c1f1" ],
            @"success": @[ @"1a7f37", @"1a7f37" ], @"success-text": @[ @"ffffff", @"ffffff" ],
            @"success-tint": @[ @"2ec27e29", @"2ec27e38" ], @"success-tint-text": @[ @"146c2e", @"8ff0a4" ],
            @"warning": @[ @"e5a50a", @"e5a50a" ], @"warning-text": @[ @"1e1e1e", @"1e1e1e" ],
            @"warning-tint": @[ @"e5a50a2e", @"e5a50a38" ], @"warning-tint-text": @[ @"7a4a00", @"f8e45c" ],
            @"error": @[ @"c01c28", @"c01c28" ], @"error-text": @[ @"ffffff", @"ffffff" ],
            @"error-tint": @[ @"e01b2424", @"e01b2438" ], @"error-tint-text": @[ @"a51d2d", @"ff7b63" ],
            @"draft": @[ @"6e6d71", @"9a9996" ], @"draft-text": @[ @"ffffff", @"000000" ],
            @"draft-tint": @[ @"0000000d", @"ffffff0f" ], @"draft-tint-text": @[ @"5e5c64", @"c0bfbc" ],
            @"attention": @[ @"813d9c", @"9141ac" ], @"attention-text": @[ @"ffffff", @"ffffff" ],
            @"attention-tint": @[ @"9141ac24", @"9141ac3d" ], @"attention-tint-text": @[ @"613583", @"dc8add" ],
          };
        });
        NSString *key = [c substringFromIndex: 10];
        if ([key isEqualToString: @"accent"]) return TRColorFromCSS(@"AccentColor");
        if ([key isEqualToString: @"accent-text"]) return TRColorFromCSS(@"AccentColorText");
        if ([key isEqualToString: @"accent-tint-text"]) return TRColorFromCSS(@"CanvasText");
        if ([key isEqualToString: @"accent-tint"])
          {
            NSColor *a = TRColorFromCSS(@"AccentColor");
#ifdef GNUSTEP
            a = [a colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            return a ? [NSColor colorWithCalibratedRed: [a redComponent] green: [a greenComponent] blue: [a blueComponent]
                                                 alpha: TRLuminance([NSColor textBackgroundColor]) < 0.2 ? 0.25 : 0.15] : nil;
#else
            if (@available(macOS 10.15, *))
              return [NSColor colorWithName: @"TRStateAccentTint" dynamicProvider: ^NSColor *(NSAppearance *ap) {
                BOOL d = [[ap bestMatchFromAppearancesWithNames: @[ NSAppearanceNameAqua, NSAppearanceNameDarkAqua ]]
                           isEqualToString: NSAppearanceNameDarkAqua];
                return [[NSColor controlAccentColor] colorWithAlphaComponent: d ? 0.25 : 0.15];
              }];
            return [a colorWithAlphaComponent: 0.15];
#endif
          }
        NSArray *pair = pal[key];
        if (pair == nil) return nil;
        NSColor *two[2];
        for (int k = 0; k < 2; k++)
          {
            unsigned v = 0;
            NSString *h = pair[k];
            [[NSScanner scannerWithString: h] scanHexInt: &v];
            CGFloat a = 1;
            if ([h length] == 8) { a = (v & 0xff) / 255.0; v >>= 8; }
            CGFloat f = 1;
#ifdef GNUSTEP
            /* A light theme with a mid-grey window (GNUstep's own,
               #AAAAAA): a tint's text there takes the same hue at half
               brightness, or it falls below 4.5:1 on the tint. */
            if (k == 0 && [key hasSuffix: @"-tint-text"])
              {
                CGFloat wl = TRLuminance(TRColorFromCSS(@"-tr-window-background"));
                if (wl > 0.2 && wl < 0.6) f = 0.5;
              }
#endif
            two[k] = TRSRGB(f * ((v >> 16) & 0xff) / 255.0, f * ((v >> 8) & 0xff) / 255.0, f * (v & 0xff) / 255.0, a);
          }
        return TRPerAppearance([@"TRState-" stringByAppendingString: key], two[0], two[1]);
      }
    NSString *names = sys[c];
#ifdef GNUSTEP
    /* Text on an accent fill: the theme's own pair where it defines one
       (WinUITheme's TextOnAccentFillColorPrimary; dark text on dark mode's
       light accent). alternateSelectedControlTextColor is selection text,
       which a theme may not pair with its accent. */
    if ([c isEqualToString: @"accentcolortext"])
      {
        /* Ask only when the list has it: libs-gui logs every miss. The
           list changes with the theme, so it's checked each time (cheap). */
        NSColorList *system = [NSColorList colorListNamed: @"System"];
        if ([[system allKeys] containsObject: @"accentTextColor"])
          {
            NSColor *t = [system colorWithKey: @"accentTextColor"];
            if (t != nil) return t;
          }
        /* No pair from the theme: white or near-black, whichever reads
           better on the accent (Adwaita's blue took a dark navy selection
           text; its own primary button is white). */
        NSColor *accent = TRColorFromCSS(@"AccentColor");
        if (accent != nil)
          {
            CGFloat L = TRLuminance(accent);
            CGFloat onWhite = 1.05 / (L + 0.05), onBlack = (L + 0.05) / 0.05;
            return onWhite >= 3 || onWhite >= onBlack ? TRSRGB(1, 1, 1, 1) : TRSRGB(0.1, 0.1, 0.1, 1);
          }
      }
#endif
#ifdef GNUSTEP
    /* GNUstep has no controlAccentColor or linkColor, and its default
       theme's selectedControlColor is white: an accent or a link drawn
       with it vanishes on a light window. Skip grey candidates for these
       two and fall back to a fixed blue (themes like Adwaita and Gumdrop
       give a blue selectedControlColor, which is used). On Cocoa a grey
       accent can be the user's choice (Graphite), so it stays. */
    BOOL wantsHue = [c isEqualToString: @"accentcolor"] || [c isEqualToString: @"linktext"];
    /* Secondary text that isn't the text colour: libs-gui's System list
       gives secondaryLabelColor plain black, as controlTextColor, so under
       the default theme every dim label, caption and empty-state text drew
       full black (gallery sweep). The next name, disabledControlTextColor,
       is used instead where it reads: a theme may well make it fainter
       than text to be read (3.2:1 on the default theme's window). */
    BOOL wantsDim = [c isEqualToString: @"graytext"] || [c isEqualToString: @"-tr-secondary-text"];
    NSColor *textRGB = wantsDim ? [[NSColor controlTextColor] colorUsingColorSpaceName: NSCalibratedRGBColorSpace] : nil;
    BOOL (^sameAsText)(NSColor *) = ^BOOL (NSColor *col) {
      NSColor *rgb = textRGB ? [col colorUsingColorSpaceName: NSCalibratedRGBColorSpace] : nil;
      return rgb != nil && fabs([rgb redComponent] - [textRGB redComponent]) < 0.02
        && fabs([rgb greenComponent] - [textRGB greenComponent]) < 0.02
        && fabs([rgb blueComponent] - [textRGB blueComponent]) < 0.02
        && fabs([rgb alphaComponent] - [textRGB alphaComponent]) < 0.02;
    };
#endif
    if (names != nil)
      {
#ifdef GNUSTEP
        /* A theme's own value for a system colour, by its name in the
           System list (Adwaita, from its PR #158 on, sets systemRedColor and
           successTextColor per appearance from libadwaita; without them
           libs-gui's +systemRedColor is plain red). Asked only when the list
           has the key: libs-gui logs every miss. */
        {
          NSColorList *system = [NSColorList colorListNamed: @"System"];
          NSArray *keys = [system allKeys];
          for (NSString *name in [names componentsSeparatedByString: @"|"])
            if ([keys containsObject: name])
              {
                NSColor *t = [system colorWithKey: name];
                if (t == nil) continue;
                if (wantsHue)
                  {
                    /* The same rule as below: a grey or white accent isn't one. */
                    NSColor *rgb = [t colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                    CGFloat r = [rgb redComponent], g = [rgb greenComponent], b = [rgb blueComponent];
                    if (rgb == nil || MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) < 0.15) continue;
                  }
                if (wantsDim && (sameAsText(t) || ([name isEqualToString: @"disabledControlTextColor"] && !TRReadsOnBackgrounds(t)))) continue;
                return t;
              }
        }
#endif
        for (NSString *name in [names componentsSeparatedByString: @"|"])
          {
            SEL sel = NSSelectorFromString(name);
            if (![NSColor respondsToSelector: sel]) continue;
            NSColor *col = ((NSColor *(*)(id, SEL))[NSColor methodForSelector: sel])([NSColor class], sel);
#ifdef GNUSTEP
            if (wantsHue)
              {
                NSColor *rgb = [col colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
                CGFloat r = [rgb redComponent], g = [rgb greenComponent], b = [rgb blueComponent];
                if (rgb == nil || MAX(r, MAX(g, b)) - MIN(r, MIN(g, b)) < 0.15) continue;
              }
            if (wantsDim && (sameAsText(col) || ([name isEqualToString: @"disabledControlTextColor"] && !TRReadsOnBackgrounds(col)))) continue;
#endif
            return col;
          }
#ifdef GNUSTEP
        if (wantsHue) return TRSRGB(0.16, 0.45, 0.85, 1);
        /* No secondary colour apart from the text's, that reads: the text
           colour at libadwaita's dim-label opacity, or as much more as it
           takes to read. */
        if (wantsDim && textRGB)
          {
            NSColor *dim = nil;
            for (int pct = 55; pct <= 90; pct += 5)
              {
                dim = [textRGB colorWithAlphaComponent: pct / 100.0 * [textRGB alphaComponent]];
                if (TRReadsOnBackgrounds(dim)) break;
              }
            return dim;
          }
#endif
      }
  }
  if ([c isEqualToString: @"transparent"]) return [NSColor clearColor];
  if ([c isEqualToString: @"black"]) return [NSColor blackColor];
  if ([c isEqualToString: @"white"]) return [NSColor whiteColor];
  if ([c isEqualToString: @"gray"] || [c isEqualToString: @"grey"]) return [NSColor grayColor];
  if ([c isEqualToString: @"red"]) return [NSColor redColor];
  if ([c isEqualToString: @"green"]) return TRSRGB(0, 0.5, 0, 1);
  if ([c isEqualToString: @"blue"]) return [NSColor blueColor];
  return nil;
}

/* ------------------------------------------------------------------ */
#pragma mark Text styling of leaf controls

static void TRApplyTextStyle(NSView *view, NSDictionary *decls);

/* font-family (since 0.13): a comma list, quotes optional, the first that
   resolves wins: a font name (+fontWithName:size:, "SegoeFluentIcons"),
   then a family (NSFontManager, "Segoe Fluent Icons"); the generic
   monospace, system-ui and sans-serif map to the user's fonts. nil when
   none resolves (the system font is used). */
/* A CSS font-weight (100 to 900, normal, bold) as NSFontManager's 0 to 15
   scale, as libs-back reads fontconfig's: thin 1, ultralight 2, light 3,
   regular 5, medium 6, demibold 7, bold 9, ultrabold 11, black 12. 0 for
   none or anything else (bolder, lighter). */
NSInteger TRFontManagerWeightForCSS(NSString *w)
{
  w = [[w stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([w length] == 0) return 0;
  if ([w isEqualToString: @"normal"]) return 5;
  if ([w isEqualToString: @"bold"]) return 9;
  NSInteger n = [w integerValue];
  if (n < 1 || n > 1000) return 0;
  static const NSInteger scale[10] = { 1, 1, 2, 3, 5, 6, 7, 9, 11, 12 };   /* by hundreds, 0 to 900 */
  return scale[MIN(9, (n + 50) / 100)];
}

CGFloat TRFontSizeFor(NSString *v, CGFloat inherited)
{
  v = [[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  double n = [v doubleValue];
  if (n <= 0) return inherited;   /* a keyword, or nothing */
  if ([v hasSuffix: @"%"]) return n * inherited / 100;
  if ([v hasSuffix: @"rem"]) return n * [NSFont systemFontSize];
  if ([v hasSuffix: @"em"]) return n * inherited;
  return n;
}

NSFont *TRFontForFamily(NSString *list, CGFloat size, BOOL bold, NSInteger weight)
{
  if ([list length] == 0) return nil;
  NSFontManager *fm = [NSFontManager sharedFontManager];
  for (NSString *raw in [list componentsSeparatedByString: @","])
    {
      NSString *name = [raw stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      if ([name length] >= 2 && ([name hasPrefix: @"\""] || [name hasPrefix: @"'"]))
        name = [name substringWithRange: NSMakeRange(1, [name length] - 2)];
      if ([name length] == 0) continue;
      NSString *lower = [name lowercaseString];
      NSFont *f = nil;
      if ([lower isEqualToString: @"monospace"]) f = [NSFont userFixedPitchFontOfSize: size];
      else if ([lower isEqualToString: @"system-ui"] || [lower isEqualToString: @"sans-serif"]
               || [lower isEqualToString: @"-apple-system"])
        f = bold ? [NSFont boldSystemFontOfSize: size] : [NSFont systemFontOfSize: size];
      else
        {
          f = [NSFont fontWithName: name size: size];
          /* A weight between the family's faces (font-weight: 500, a
             Medium face; cromatic-theme) first, then regular or bold. */
          if (f == nil && weight > 0 && weight != 5 && weight != 9)
            f = [fm fontWithFamily: name traits: bold ? NSBoldFontMask : 0 weight: weight size: size];
          if (f == nil) f = [fm fontWithFamily: name traits: bold ? NSBoldFontMask : 0 weight: bold ? 9 : 5 size: size];
          if (f == nil && [name rangeOfString: @" "].location != NSNotFound)
            f = [NSFont fontWithName: [name stringByReplacingOccurrencesOfString: @" " withString: @""] size: size];
        }
      if (f == nil) continue;
      if (bold && !([fm traitsOfFont: f] & NSBoldFontMask))
        {
          NSFont *b = [fm convertFont: f toHaveTrait: NSBoldFontMask];
          if (b) f = b;
        }
      return f;
    }
  return nil;
}

/* For code reading a pack's kind (TRSurfaceStyle): the font CSS names,
   else the system font at that size and weight. */
NSFont *TRFontForCSS(NSString *family, CGFloat size, NSString *weight);
NSFont *TRFontForCSS(NSString *family, CGFloat size, NSString *weight)
{
  NSInteger w = TRFontManagerWeightForCSS(weight);
  BOOL bold = w >= 7;
  NSFont *f = TRFontForFamily(family, size, bold, w);
  return f ?: (bold ? [NSFont boldSystemFontOfSize: size] : [NSFont systemFontOfSize: size]);
}

/* A leaf style changes the control's own look: what it names becomes
   what a later box style puts back when it names neither, and what it
   doesn't name stays as it is (a colour alone keeps a class's font size;
   a template's root keeps its style through its first layout in a box). */
static void TRApplyLeafStyleImpl(NSView *view, NSString *declarations)
{
  TRStyle *st = [TRStyle new];
  if ([declarations length]) [st applyDeclarations: declarations error: NULL];
  NSDictionary *d = st.otherDeclarations;
  id baseFont = objc_getAssociatedObject(view, &kTRBaseFontKey);
  id baseColor = objc_getAssociatedObject(view, &kTRBaseTextColorKey);
  objc_setAssociatedObject(view, &kTRBaseFontKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(view, &kTRBaseTextColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  TRApplyTextStyle(view, d);
  BOOL namesFont = d[@"font-size"] != nil || d[@"font-weight"] != nil || d[@"font-style"] != nil
                   || d[@"font-family"] != nil;
  objc_setAssociatedObject(view, &kTRBaseFontKey, namesFont ? nil : baseFont, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(view, &kTRBaseTextColorKey, d[@"color"] != nil ? nil : baseColor,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* CSS line-height for a font size: a number multiplies it, px is
   absolute, % is of the font size; normal (or junk) is 0, meaning the
   font's own line height. */
static CGFloat TRLineHeightFor(NSString *v, CGFloat fontSize)
{
  v = [[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([v length] == 0 || [v isEqualToString: @"normal"]) return 0;
  double n = [v doubleValue];
  if (n <= 0) return 0;
  if ([v hasSuffix: @"px"]) return n;
  if ([v hasSuffix: @"%"]) return n * fontSize / 100;
  if ([v hasSuffix: @"em"]) return n * fontSize;
  return n * fontSize;
}

/* A text control's string with its line height and letter spacing: an
   attributed string with the control's font, colour and alignment, a
   paragraph style whose lines are exactly that tall, and a kern after
   each character, as in CSS. Measuring (-cellSize, the text cache) and
   drawing both read it. A label whose text is set again with
   -setStringValue: loses it; -refreshSignatures puts it back before the
   next layout. Editable fields are left alone. */
static BOOL TRApplyLineHeight(NSControl *ctl)
{
  NSNumber *lh = objc_getAssociatedObject(ctl, &kTRLineHeightKey);
  NSNumber *ls = objc_getAssociatedObject(ctl, &kTRLetterSpacingKey);
  if ((lh == nil && ls == nil) || ![ctl isKindOfClass: [NSTextField class]] || [(NSTextField *)ctl isEditable])
    return NO;
  NSCell *cell = [ctl cell];
  NSMutableParagraphStyle *ps = [[NSParagraphStyle defaultParagraphStyle] mutableCopy];
  [ps setAlignment: [ctl alignment]];
  [ps setLineBreakMode: [cell wraps] ? NSLineBreakByWordWrapping : [cell lineBreakMode]];
  CGFloat h = [lh doubleValue];
  if (h > 0)
    {
      [ps setMinimumLineHeight: h];
      [ps setMaximumLineHeight: h];
    }
  NSMutableDictionary *attrs = [NSMutableDictionary dictionary];
  if ([ctl font]) attrs[NSFontAttributeName] = [ctl font];
  NSColor *tc = [(NSTextField *)ctl textColor];
  if (tc) attrs[NSForegroundColorAttributeName] = tc;
  attrs[NSParagraphStyleAttributeName] = ps;
  if (ls != nil) attrs[NSKernAttributeName] = ls;
  [ctl setAttributedStringValue: [[NSAttributedString alloc] initWithString: [ctl stringValue] ?: @""
                                                                 attributes: attrs]];
  return YES;
}

/* YES if a text control has a line height and its value no longer
   carries it (its text was set again since). */
static BOOL TRLineHeightLost(NSView *v)
{
  NSNumber *lh = objc_getAssociatedObject(v, &kTRLineHeightKey);
  NSNumber *ls = objc_getAssociatedObject(v, &kTRLetterSpacingKey);
  if ((lh == nil && ls == nil) || ![v isKindOfClass: [NSTextField class]] || [(NSTextField *)v isEditable])
    return NO;
  NSAttributedString *as = [(NSTextField *)v attributedStringValue];
  if ([as length] == 0) return NO;
  if (lh != nil)
    {
      NSParagraphStyle *ps = [as attribute: NSParagraphStyleAttributeName atIndex: 0 effectiveRange: NULL];
      if (ps == nil || fabs([ps maximumLineHeight] - [lh doubleValue]) > 0.01) return YES;
    }
  if (ls != nil)
    {
      NSNumber *k = [as attribute: NSKernAttributeName atIndex: 0 effectiveRange: NULL];
      if (k == nil || fabs([k doubleValue] - [ls doubleValue]) > 0.001) return YES;
    }
  return NO;
}

/* CSS letter-spacing for a font size: px, or em of the font size;
   normal (or junk) is 0. */
static CGFloat TRLetterSpacingFor(NSString *v, CGFloat fontSize)
{
  v = [[v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([v length] == 0 || [v isEqualToString: @"normal"]) return 0;
  double n = [v doubleValue];
  if ([v hasSuffix: @"em"]) return n * fontSize;
  return n;
}

/* A field's own chrome from CSS (since 0.13): border: none (or
   border-style: none/hidden) drops the bezel and border; background:
   transparent stops drawing the background, a colour draws it. What the
   field had is kept and put back when the declarations go away (a
   conditional style that stops matching). Labels aren't touched. */
static char kTRFieldChromeKey;

#ifdef GNUSTEP
/* gnustep-gui 0.32.0 (Debian 13's) leaks the retained dictionary
   -_nonAutoreleasedTypingAttributes returns, with its paragraph style, on
   every draw of: a field's placeholder, a secure field, a segment's
   label, and a truncated cell label (cardtable measured ~14 KB per card
   open). Fixed upstream (libs-gui 8f902928f and before); these cells run
   the same code with the dictionary released, on every gnustep-gui. */
@interface NSCell (TRTypingAttributes)
- (NSDictionary *)_nonAutoreleasedTypingAttributes;
- (NSAttributedString *)_drawAttributedString;
@end
@interface NSSecureTextFieldCell (TRReplacement)
- (NSAttributedString *)_replacementAttributedString;
@end

/* The cell's typing attributes, owned (the method returns them +1). */
NSDictionary *TRCellTypingAttributes(NSCell *cell)
{
  return (__bridge_transfer NSDictionary *)(__bridge void *)[cell _nonAutoreleasedTypingAttributes];
}

/* The placeholder as -[NSTextFieldCell _drawAttributedString] draws it,
   or nil when that path wouldn't (there's text, or an attributed
   placeholder, which doesn't leak and keeps the app's colour). In the
   theme's placeholderTextColor when its System list has one; a disabled
   field's stays in the disabled-text colour. */
static NSAttributedString *TRPlaceholderToDraw(NSTextFieldCell *cell)
{
  NSString *p = [cell placeholderString];
  if (p == nil || [[cell stringValue] length] > 0 || [[cell placeholderAttributedString] length] > 0) return nil;
  NSMutableDictionary *a = [TRCellTypingAttributes(cell) mutableCopy];
  a[NSForegroundColorAttributeName] = ([cell isEnabled] ? TRColorFromCSS(@"-tr-placeholder") : nil) ?: [NSColor disabledControlTextColor];
  return [[NSAttributedString alloc] initWithString: p attributes: a];
}
#endif

/* A field cell whose field editor doesn't paint over a transparent field
   (GNUstep's paints controlColor across the field while editing). Swapped
   in with object_setClass, so it adds no ivars. On GNUstep every <field>
   gets these cells (TRAdoptFieldCell), for the placeholder leak above. */
@interface TRTransparentFieldCell : NSTextFieldCell
@end
@implementation TRTransparentFieldCell
- (NSText *)setUpFieldEditorAttributes:(NSText *)text
{
  NSText *t = [super setUpFieldEditorAttributes: text];
  if (![self drawsBackground] && [t respondsToSelector: @selector(setDrawsBackground:)])
    [(NSTextView *)t setDrawsBackground: NO];
  return t;
}
#ifdef GNUSTEP
- (NSAttributedString *)_drawAttributedString
{
  return TRPlaceholderToDraw(self) ?: [super _drawAttributedString];
}
#endif
@end
@interface TRTransparentSecureFieldCell : NSSecureTextFieldCell
@end
@implementation TRTransparentSecureFieldCell
- (NSText *)setUpFieldEditorAttributes:(NSText *)text
{
  NSText *t = [super setUpFieldEditorAttributes: text];
  if (![self drawsBackground] && [t respondsToSelector: @selector(setDrawsBackground:)])
    [(NSTextView *)t setDrawsBackground: NO];
  return t;
}
#ifdef GNUSTEP
/* As gnustep-gui's: a bullet per character, in the typing attributes. */
- (NSAttributedString *)_replacementAttributedString
{
  NSUInteger n = [[self stringValue] length];
  NSMutableString *bullets = [NSMutableString stringWithCapacity: n];
  for (NSUInteger i = 0; i < n; i++) [bullets appendString: @"\u2022"];
  return [[NSAttributedString alloc] initWithString: bullets attributes: TRCellTypingAttributes(self)];
}
#endif
@end
#ifdef GNUSTEP
@interface TRSearchFieldCell : NSSearchFieldCell
@end
@implementation TRSearchFieldCell
- (NSAttributedString *)_drawAttributedString
{
  return TRPlaceholderToDraw(self) ?: [super _drawAttributedString];
}
@end
#endif

/* A new field's cell, swapped for Trellis's (above) before anything else
   holds or associates with it. */
void TRAdoptFieldCell(NSTextField *f)
{
  id cell = [f cell];
  if ([cell class] == [NSTextFieldCell class]) object_setClass(cell, [TRTransparentFieldCell class]);
  else if ([cell class] == [NSSecureTextFieldCell class]) object_setClass(cell, [TRTransparentSecureFieldCell class]);
#ifdef GNUSTEP
  else if ([cell class] == [NSSearchFieldCell class]) object_setClass(cell, [TRSearchFieldCell class]);
#endif
}

void TRMakeFieldEditorFollowBackground(NSTextField *f)
{
  TRAdoptFieldCell(f);
  /* Already editing: the editor is set up; fix it now. */
  NSText *ed = [f currentEditor];
  if (ed && ![f drawsBackground] && [ed respondsToSelector: @selector(setDrawsBackground:)])
    [(NSTextView *)ed setDrawsBackground: NO];
}

static void TRApplyFieldChrome(NSTextField *f, NSDictionary *decls)
{
  NSString *bs = [decls[@"border-style"] lowercaseString];
  NSString *bg = decls[@"background-color"] ?: decls[@"background"];
  NSDictionary *orig = objc_getAssociatedObject(f, &kTRFieldChromeKey);
  BOOL noBorder = [bs isEqualToString: @"none"] || [bs isEqualToString: @"hidden"];
  if (orig == nil && !noBorder && bg == nil) return;
  if (orig == nil && ![f isEditable] && ![f isBezeled]) return;   /* a label */
  if (orig == nil)
    {
      orig = @{ @"bezeled": @([f isBezeled]), @"bordered": @([f isBordered]),
                @"draws": @([f drawsBackground]), @"bg": [f backgroundColor] ?: [NSColor textBackgroundColor] };
      objc_setAssociatedObject(f, &kTRFieldChromeKey, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  if (noBorder) { [f setBezeled: NO]; [f setBordered: NO]; }
  else
    {
      /* Bordered first: on Cocoa the cell has one border type, so
         -setBordered: NO after -setBezeled: YES would drop the bezel again. */
      [f setBordered: [orig[@"bordered"] boolValue]];
      [f setBezeled: [orig[@"bezeled"] boolValue]];
    }
  NSString *b = [[bg stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
  if ([b isEqualToString: @"transparent"] || [b isEqualToString: @"none"])
    {
      [f setDrawsBackground: NO];
      TRMakeFieldEditorFollowBackground(f);
    }
  else if (b != nil && TRColorFromCSS(bg) != nil)
    {
      [f setBackgroundColor: TRColorFromCSS(bg)];
      [f setDrawsBackground: YES];
    }
  else
    {
      [f setBackgroundColor: orig[@"bg"]];
      [f setDrawsBackground: [orig[@"draws"] boolValue]];
    }
  [f setNeedsDisplay: YES];
}

/* A label's or field's start: with no text-align (CSS's initial "start")
   or text-align start or end, its alignment follows the direction its
   node laid out in. Here, at layout, because a role's labels are styled
   before their box is in the tree, when their direction isn't known. */
static void TRApplyDirectionalAlignment(NSTextField *f, TRNode *node, TRStyle *st)
{
  BOOL rtl = node.layoutDirection == TRDirectionRTL;
  if (!rtl && !TRStyleAlignsText(st)) return;
  NSString *ta = st.otherDeclarations[@"text-align"];
  NSTextAlignment cur = [f alignment], want;
  if (ta == nil)
    {
      if (!rtl || (cur != NSTextAlignmentLeft && cur != NSTextAlignmentNatural)) return;
      want = NSTextAlignmentRight;
    }
  else if ([ta isEqualToString: @"start"]) want = rtl ? NSTextAlignmentRight : NSTextAlignmentLeft;
  else if ([ta isEqualToString: @"end"]) want = rtl ? NSTextAlignmentLeft : NSTextAlignmentRight;
  else return;
  if (cur != want) [f setAlignment: want];
}

/* A button's icon= in the direction its node laid out in: a directional
   icon (back, a chevron) drawn for it, and beside a title, on the
   leading side (the right, right to left). At layout, as above: a role's
   buttons get their icons before their box is in the tree. */
static void TRApplyDirectionalIcon(NSButton *b, TRNode *node)
{
  BOOL mirrored = NO;
  NSString *icon = TRButtonIconName(b, &mirrored);
  if (icon == nil || [b image] == nil) return;
  BOOL rtl = node.layoutDirection == TRDirectionRTL;
  if (rtl && [b imagePosition] == NSImageLeft && [[b title] length]) [b setImagePosition: NSImageRight];
  if (mirrored != rtl)
    {
      NSImage *img = TRIconImage(icon, [[b image] size].height, rtl);
      TRSetButtonIconName(b, icon, rtl);
      if (img) [b setImage: img];
    }
}

/* Marks a button title Trellis coloured, so a style without a colour
   can take it back off (and leave an app's own attributed title). */
static NSString *const TRStyledTitleAttribute = @"TRStyledTitle";

/* A button whose title a style coloured: a flat cell's titleColor, or
   a title carrying the mark. */
static BOOL TRHasStyledTitle(NSView *view)
{
  if (![view isKindOfClass: [NSButton class]]) return NO;
  NSButton *b = (NSButton *)view;
  if ([[b cell] isKindOfClass: [TRFlatButtonCell class]] && ((TRFlatButtonCell *)[b cell]).titleColor != nil) return YES;
  /* A pop-up with no items has no title, and GNUstep raises on its
     attributed title (aimanager-next: an empty <popup/> didn't load). */
  if ([b title] == nil) return NO;
  NSAttributedString *t = [b attributedTitle];
  return [t length] && [t attribute: TRStyledTitleAttribute atIndex: 0 effectiveRange: NULL] != nil;
}

static void TRApplyTextStyle(NSView *view, NSDictionary *decls)
{
  /* opacity on a leaf (since 0.13): an icon draws itself dimmed (GNUstep
     ignores a view's alphaValue); anything else takes alphaValue. Boxes
     don't take it (trellis-lint says so). */
  NSString *op = decls[@"opacity"];
  if (op != nil)
    {
      CGFloat o = MAX(0, MIN(1, [op doubleValue]));
      if ([view isKindOfClass: [TRIconImageView class]]) ((TRIconImageView *)view).iconOpacity = o;
      else [view setAlphaValue: o];
    }
  /* A symbolic icon takes the label's colour, and that's all of the text
     style it takes: it has no text, and -setFont: on an image cell makes it
     a text cell, which drops the image (a theme's --tr-font-family blanked
     every icon at the next system-colour refresh, password-manager). */
  if ([view isKindOfClass: [TRIconImageView class]])
    {
      ((TRIconImageView *)view).iconColor = decls[@"color"] ? TRColorFromCSS(decls[@"color"]) : nil;
      return;
    }
  /* Views that style themselves (<textarea>). */
  if ([view respondsToSelector: @selector(trellisApplyDeclarations:)])
    {
      [(id)view trellisApplyDeclarations: decls ?: @{}];
      return;
    }
  if ([view isKindOfClass: [NSScrollView class]])
    {
      TRBackground *back = [TRBackground of: decls];
      NSColor *c = back.colour ? TRColorFromCSS(back.colour) : nil;
      if (back.gradient) [(NSScrollView *)view setDrawsBackground: NO];   /* both drawn under it (TRScrollChrome) */
      else if (c)
        {
          [(NSScrollView *)view setBackgroundColor: c];
          [(NSScrollView *)view setDrawsBackground: YES];
        }
      /* A border or padding moves the clip view in; the scroll draws its
         border (TRScrollBox). */
      [(NSScrollView *)view tile];
      [view setNeedsDisplay: YES];
      return;
    }
  if ([view isKindOfClass: [NSTextField class]]) TRApplyFieldChrome((NSTextField *)view, decls);
  if (![view isKindOfClass: [NSControl class]]) return;
  /* With no text-align a label or field in rtl text starts at the right
     (CSS's initial "start"; GNUstep draws natural as left). */
  if (decls[@"text-align"] == nil && [view isKindOfClass: [NSTextField class]] && [view tr_isRightToLeft]
      && ([(NSControl *)view alignment] == NSTextAlignmentLeft || [(NSControl *)view alignment] == NSTextAlignmentNatural))
    [(NSControl *)view setAlignment: NSTextAlignmentRight];
  /* --tr-font-family (a pack's theme token, since 0.13.3): the face for
     every control without a font-family of its own (NeXT: Helvetica). */
  NSString *themeFamily = decls[@"font-family"] ? nil : [TRMarkupDocument builtinCustomProperties][@"--tr-font-family"];
  if ([decls count] == 0 && themeFamily == nil && objc_getAssociatedObject(view, &kTRBaseFontKey) == nil
      && objc_getAssociatedObject(view, &kTRBaseTextColorKey) == nil && !TRHasStyledTitle(view)) return;   /* nothing to set or put back */
  NSControl *ctl = (NSControl *)view;
  NSString *v;
  NSFont *base = objc_getAssociatedObject(ctl, &kTRBaseFontKey);
  NSFont *font = base ?: [ctl font];
  BOOL styledFont = decls[@"font-size"] != nil || decls[@"font-weight"] != nil
                    || decls[@"font-style"] != nil || decls[@"font-family"] != nil || themeFamily != nil;
  if (!styledFont && base != nil)
    {
      /* The style no longer sets the font: the control's own again. */
      objc_setAssociatedObject(ctl, &kTRBaseFontKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [ctl setFont: base];
    }
  if (font != nil && styledFont)
    {
      if (base == nil) objc_setAssociatedObject(ctl, &kTRBaseFontKey, font, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      v = decls[@"font-size"];
      /* Size and weight not named come from the control's own font, not
         from what an earlier style made it (bold stays after unread). */
      CGFloat size = v ? TRFontSizeFor(v, [font pointSize]) : [font pointSize];
      NSString *w = decls[@"font-weight"], *fs = decls[@"font-style"];
      BOOL bold = w ? ([w isEqualToString: @"bold"] || [w integerValue] >= 600)
                    : (([[NSFontManager sharedFontManager] traitsOfFont: font] & NSBoldFontMask) != 0);
      BOOL italic = fs && ([fs isEqualToString: @"italic"] || [fs hasPrefix: @"oblique"]);
      NSFont *f = TRFontForFamily(decls[@"font-family"] ?: themeFamily, size, bold, TRFontManagerWeightForCSS(w));
      if (f == nil) f = bold ? [NSFont boldSystemFontOfSize: size] : [NSFont systemFontOfSize: size];
      if (italic && f)
        {
          /* The italic face, when the system font has one (the font is
             part of the text-measure key, so sizes follow). */
          NSFont *it = [[NSFontManager sharedFontManager] convertFont: f toHaveTrait: NSItalicFontMask];
          if (it && ([[NSFontManager sharedFontManager] traitsOfFont: it] & NSItalicFontMask)) f = it;
        }
      if (f) [ctl setFont: f];
    }
  if ((v = decls[@"color"]) != nil && [ctl respondsToSelector: @selector(setTextColor:)])
    {
      NSColor *col = TRColorFromCSS(v);
      if (col && objc_getAssociatedObject(ctl, &kTRBaseTextColorKey) == nil)
        {
          /* Its own colour (this Trellis has no inherited colour). */
          objc_setAssociatedObject(ctl, &kTRBaseTextColorKey, [(NSTextField *)ctl textColor] ?: (id)[NSNull null],
                                   OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
      if (col) [(NSTextField *)ctl setTextColor: col];
    }
  else if (v == nil && [ctl respondsToSelector: @selector(setTextColor:)])
    {
      /* The style no longer sets a colour: the control's own again (an
         inherited colour, if any, is applied after this). */
      id was = objc_getAssociatedObject(ctl, &kTRBaseTextColorKey);
      if (was != nil)
        {
          objc_setAssociatedObject(ctl, &kTRBaseTextColorKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
          if (was != [NSNull null]) [(NSTextField *)ctl setTextColor: was];
        }
    }
  else if (v != nil && [ctl isKindOfClass: [NSButton class]])
    {
      /* Buttons have no text colour; colour the title instead (for flat,
         bordered="no" and styled buttons). A flat cell keeps the colour
         for a later -setTitle:; on a bezel button a new title drops it
         (set -attributedTitle, or call -invalidateSubview:). */
      NSColor *col = TRColorFromCSS(v);
      NSButton *b = (NSButton *)ctl;
      if ([[b cell] isKindOfClass: [TRFlatButtonCell class]])
        ((TRFlatButtonCell *)[b cell]).titleColor = col;
      if (col && [b title] != nil)   /* no title: an empty pop-up; nothing to colour */
        {
          NSMutableParagraphStyle *ps = [NSMutableParagraphStyle new];
          /* A wrapping checkbox or radio title is a paragraph beside the
             mark: its lines start at the left, not centred. */
          [ps setAlignment: [b isKindOfClass: [TRWrapButton class]] ? NSTextAlignmentNatural : NSTextAlignmentCenter];
          NSDictionary *attrs = @{ NSForegroundColorAttributeName: col,
                                   NSFontAttributeName: [b font] ?: [NSFont systemFontOfSize: 0],
                                   NSParagraphStyleAttributeName: ps,
                                   TRStyledTitleAttribute: @YES };
          [b setAttributedTitle: [[NSAttributedString alloc] initWithString: [b title] attributes: attrs]];
        }
    }
  else if (v == nil && [ctl isKindOfClass: [NSButton class]])
    {
      /* The style no longer colours the title: the button's own again.
         Only a title Trellis coloured (marked), not one the app set. */
      NSButton *b = (NSButton *)ctl;
      if ([[b cell] isKindOfClass: [TRFlatButtonCell class]])
        ((TRFlatButtonCell *)[b cell]).titleColor = nil;
      NSAttributedString *t = [b title] != nil ? [b attributedTitle] : nil;
      if ([t length] && [t attribute: TRStyledTitleAttribute atIndex: 0 effectiveRange: NULL] != nil)
        [b setTitle: [t string]];
    }
  /* A styled button's fill and corners (TRFlatButtonCell). */
  TRFlatButtonCell *cell = (TRFlatButtonCell *)[ctl cell];
  if ([cell isKindOfClass: [TRFlatButtonCell class]])
    {
      /* outline: none turns the focus ring off, as on the web. */
      NSString *os = [decls[@"outline-style"] lowercaseString];
      NSArray *ow = [[[decls[@"outline"] lowercaseString] ?: @"" stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                      componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
      BOOL none = [os isEqualToString: @"none"] || [os isEqualToString: @"hidden"]
                  || (os == nil && ([ow containsObject: @"none"] || [ow containsObject: @"hidden"] || [ow containsObject: @"0"]));
      if (decls[@"outline"] != nil || os != nil) cell.hidesFocusRing = none;
    }
  if ([cell isKindOfClass: [TRFlatButtonCell class]] && cell.sizesToTitle)
    {
      NSString *bg = decls[@"background-color"] ?: decls[@"background"];
      [cell setFillColor: bg ? TRColorFromCSS(bg) : nil];
      NSString *r = decls[@"border-radius"];
      [cell setCornerRadius: r ? MAX(0, [r doubleValue]) : 0];
      NSString *bs = [decls[@"border-style"] lowercaseString], *bc = decls[@"border-color"];
      BOOL visible = bs && ![bs isEqualToString: @"none"] && ![bs isEqualToString: @"hidden"];
      [cell setBorderColor: visible && bc ? TRColorFromCSS(bc) : nil];
      [ctl setNeedsDisplay: YES];
    }
  /* start and end follow the direction. */
  BOOL rtlText = [ctl tr_isRightToLeft];
  if ((v = decls[@"text-align"]) != nil)
    {
      NSTextAlignment a = rtlText ? NSTextAlignmentRight : NSTextAlignmentLeft;
      if ([v isEqualToString: @"center"]) a = NSTextAlignmentCenter;
      else if ([v isEqualToString: @"left"]) a = NSTextAlignmentLeft;
      else if ([v isEqualToString: @"right"]) a = NSTextAlignmentRight;
      else if ([v isEqualToString: @"end"]) a = rtlText ? NSTextAlignmentLeft : NSTextAlignmentRight;
      [ctl setAlignment: a];
    }

  if ((v = decls[@"white-space"]) != nil)
    {
      BOOL wrap = ![v isEqualToString: @"nowrap"] && ![v isEqualToString: @"pre"];
      [[ctl cell] setWraps: wrap];
    }
  /* line-height and letter-spacing (after the font, which multipliers
     and em are relative to). */
  NSString *lhv = decls[@"line-height"], *lsv = decls[@"letter-spacing"];
  BOOL had = objc_getAssociatedObject(ctl, &kTRLineHeightKey) != nil
             || objc_getAssociatedObject(ctl, &kTRLetterSpacingKey) != nil;
  if (lhv != nil || lsv != nil || had)
    {
      CGFloat size = [[ctl font] pointSize] ?: 12;
      CGFloat h = lhv ? TRLineHeightFor(lhv, size) : 0;
      CGFloat k = lsv ? TRLetterSpacingFor(lsv, size) : 0;
      objc_setAssociatedObject(ctl, &kTRLineHeightKey, h > 0 ? @(h) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      objc_setAssociatedObject(ctl, &kTRLetterSpacingKey, k != 0 ? @(k) : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      if (h > 0 || k != 0) TRApplyLineHeight(ctl);
      else if (had && [ctl isKindOfClass: [NSTextField class]] && ![(NSTextField *)ctl isEditable])
        [ctl setStringValue: [ctl stringValue] ?: @""];   /* back to plain text */
    }
  /* Rich labels rebuild their runs over the new font and colour. */
  if ([ctl respondsToSelector: @selector(trellisRebuildRichText)])
    [ctl performSelector: @selector(trellisRebuildRichText)];
}

/* ------------------------------------------------------------------ */

/* The target of a box's deferred layout. It holds the box weakly, so a
   box freed with a layout pending is never messaged: GNUstep's delayed
   performer doesn't keep a deallocating target alive. */
@interface TRLayoutTrigger : NSObject
{
@public
  __weak TRBoxView *box;
}
- (void)fire;
@end

@interface TRBoxView ()
- (void)runScheduledLayout;
- (void)cancelScheduledLayout;
@end

/* An ARC weak reference. GNUstep's weak NSHashTable can hand back an
   object that is being deallocated; an ARC __weak load returns nil. */
/* How many layouts are rebuilding the key-view loop, nested (main thread only). */
static NSUInteger gTRKeyLoopInLayout;
/* The outermost root whose views are being laid out, until it rebuilds
   its key-view loop: a root inside it leaves its own rebuild to that one
   (main thread only). */
static __unsafe_unretained TRBoxView *gTRLayingOutRoot;

/* What had the keyboard when a layout hid it, and what was selected in its
   field editor (location NSNotFound: not a field). */
@interface TRHiddenFocus : NSObject
{
@public
  __weak NSView *view;
  NSRange selection;
}
@end
@implementation TRHiddenFocus
@end

@interface TRWeakView : NSObject
{
@public
  __weak NSView *view;
}
@end
@implementation TRWeakView
@end

#ifdef GNUSTEP
/* The wrap point of a managed key-view chain on GNUstep: last -> sentinel
   -> first. GNUstep's -nextValidKeyView walks nextKeyView until it finds
   a view that can become key, nil or its start, so a closed ring whose
   members are all hidden or disabled made it spin. The sentinel leads
   back in only while a member can take focus, and is nil otherwise.
   Its getters never return NSView's raw link, only the box's __weak
   first/last (nil for a view being freed): GNUstep's -dealloc calls
   -nextKeyView on neighbours, and ARC would retain and autorelease a
   dying view on the way out. It is never added to a window. */
@interface TRKeyLoopSentinel : NSView
{
@public
  NSArray *members;              /* TRWeakView, shared with the box */
  __weak NSView *first, *last;
  BOOL tearingDown;
}
@end

@implementation TRKeyLoopSentinel
- (void)dealloc { tearingDown = YES; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)hasValidMember
{
  for (TRWeakView *w in members)
    {
      NSView *v = w->view;
      if (v != nil && [v canBecomeKeyView]) return YES;
    }
  return NO;
}
- (NSView *)nextKeyView
{
  if (tearingDown) return nil;
  NSView *f = first;
  return (f != nil && [self hasValidMember]) ? f : nil;
}
- (NSView *)previousKeyView
{
  if (tearingDown) return nil;
  NSView *l = last;
  return (l != nil && [self hasValidMember]) ? l : nil;
}
@end
/* One a box left in its window as it went. */
static BOOL TRIsVacantSentinel(NSView *v)
{
  return [v isKindOfClass: [TRKeyLoopSentinel class]] && ((TRKeyLoopSentinel *)v)->members == nil;
}
#endif

@implementation TRLayoutTrigger
- (void)fire
{
  TRBoxView *b = box;
  [b runScheduledLayout];
}
- (void)timerFired:(id)timer { (void)timer; [self fire]; }
@end

/* Deadlines on a few shared NSTimers. Each set of run-loop modes has one
   repeating NSTimer, added to those modes once and moved with
   -setFireDate: to the earliest armed deadline; a TRRearmTimer is a
   deadline on it. A timer made per use and added to several modes stays
   in each mode's list after it fires (or is invalidated) until that mode
   next runs; GNUstep's NSModalPanelRunLoopMode and
   NSEventTrackingRunLoopMode rarely run, so a burst of deferred layouts
   left thousands there ("there are 1000 timers scheduled in mode ...",
   seen in Mail), and so did one long-lived timer per box that ever had a
   burst: up to 5,000 after 45 minutes (mail-client). Now there is one per
   mode set, whatever the number of boxes. */
@interface TRRearmTimer : NSObject
{
@public
  __weak id _target;
  SEL _action;
  NSArray *_modes;
  NSTimeInterval _repeat;   /* > 0: fire every _repeat seconds until -stop */
  NSTimeInterval _due;      /* reference-date seconds, while armed */
  BOOL _armed;
}
- (void)fireAfter:(NSTimeInterval)delay;
- (void)repeatEvery:(NSTimeInterval)interval;
- (void)stop;
- (BOOL)armed;
- (void)invalidate;
@end

/* One shared NSTimer and the deadlines on it, per mode set. */
@interface TRDeadlineClock : NSObject
{
@public
  NSTimer *_timer;
  /* The armed TRRearmTimers, held strongly: a weak table's enumeration
     on GNUstep can hand back nil, or a timer being freed, for one whose
     box went away while it was armed (cardtable: SIGSEGV in -rearm while
     a pulsing box was rebuilt during a drag). A timer whose target has
     gone fires once more, finds it nil, and leaves. */
  NSMutableSet *_armed;
}
@end

static NSMutableDictionary<NSString *, TRDeadlineClock *> *gTRClocks;

@implementation TRDeadlineClock
+ (TRDeadlineClock *)clockForModes:(NSArray *)modes
{
  NSString *key = [modes componentsJoinedByString: @"|"];
  if (gTRClocks == nil) gTRClocks = [NSMutableDictionary dictionary];
  TRDeadlineClock *c = gTRClocks[key];
  if (c == nil)
    {
      c = [TRDeadlineClock new];
      c->_armed = [NSMutableSet set];
      c->_timer = [[NSTimer alloc] initWithFireDate: [NSDate distantFuture] interval: 1e6 target: c
                                           selector: @selector(tick:) userInfo: nil repeats: YES];
      for (NSString *m in modes) [[NSRunLoop currentRunLoop] addTimer: c->_timer forMode: m];
      gTRClocks[key] = c;
    }
  return c;
}
- (void)rearm
{
  NSTimeInterval next = DBL_MAX;
  for (TRRearmTimer *t in _armed) if (t->_armed && t->_due < next) next = t->_due;
  [_timer setFireDate: next == DBL_MAX ? [NSDate distantFuture] : [NSDate dateWithTimeIntervalSinceReferenceDate: next]];
}
- (void)tick:(NSTimer *)timer
{
  (void)timer;
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSMutableArray *due = [NSMutableArray array];
  for (TRRearmTimer *t in [_armed allObjects])
    if (t->_armed && t->_due <= now + 0.0005) [due addObject: t];
  for (TRRearmTimer *t in due)
    {
      if (t->_repeat > 0) t->_due = now + t->_repeat;
      else { t->_armed = NO; [_armed removeObject: t]; }
    }
  [self rearm];
  for (TRRearmTimer *t in due)
    {
      id target = t->_target;
      if (target == nil) { [t invalidate]; continue; }
      ((void (*)(id, SEL, id))objc_msgSend)(target, t->_action, t);
    }
}
@end

@implementation TRRearmTimer
TRRearmTimer *TRRearmTimerMake(id target, SEL action, NSArray *modes)
{
  TRRearmTimer *t = [TRRearmTimer new];
  t->_target = target;
  t->_action = action;
  t->_modes = [modes copy];
  return t;
}
- (void)fireAfter:(NSTimeInterval)delay
{
  _due = [NSDate timeIntervalSinceReferenceDate] + MAX(0, delay);
  _armed = YES;
  TRDeadlineClock *c = [TRDeadlineClock clockForModes: _modes];
  [c->_armed addObject: self];
  [c rearm];
}
- (void)repeatEvery:(NSTimeInterval)interval
{
  _repeat = interval;
  [self fireAfter: interval];
}
- (void)stop
{
  if (!_armed && _repeat == 0) return;
  _armed = NO;
  _repeat = 0;
  TRDeadlineClock *c = gTRClocks[[_modes componentsJoinedByString: @"|"]];
  if (c) { [c->_armed removeObject: self]; [c rearm]; }
}
- (BOOL)armed { return _armed; }
- (void)invalidate { [self stop]; }
@end

/* How many NSTimers Trellis keeps on the run loop for deadlines (one per
   mode set in use): for tests. */
NSUInteger TRDeadlineTimerCount(void) { return [gTRClocks count]; }

/* How many deadlines are armed on all the clocks: for tests. */
NSUInteger TRArmedDeadlineCount(void)
{
  NSUInteger n = 0;
  for (TRDeadlineClock *c in [gTRClocks allValues]) n += [c->_armed count];
  return n;
}

/* A scheduled layout runs as a run-loop performer in the modes a window
   displays in (GNUstep's autodisplay uses these three), so it isn't held
   back while an event is tracked (a slider drag, an open menu, Cocoa's
   live resize) the way a zero-delay timer in the default mode was. Its
   order is below GNUstep's autodisplay performer (600000), so a turn lays
   out first and then draws the new frames once. */
static NSArray *TRLayoutRunLoopModes(void)
{
  static NSArray *modes;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    modes = @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
  });
  return modes;
}
static const NSUInteger TRLayoutPerformOrder = 500000;

/* Frame-budget scheduling. */
static int gTRCoalesce = -1;   /* -1: not decided yet */
static const double TRFrameInterval = 1.0 / 60;
static double TRMonotonicNow(void)
{
  struct timespec ts;
  clock_gettime(CLOCK_MONOTONIC, &ts);
  return ts.tv_sec + ts.tv_nsec / 1e9;
}
static BOOL TRCoalesceOn(void)
{
  if (gTRCoalesce < 0)
    {
      /* Default on GNUstep (measured: busy -54% and no missed frames in
         bursts at 400 cards); off on Cocoa, where its display cycle
         already kept frames on time and coalescing added late ticks
         (trellis-conformance, f7ad466). TRELLIS_FRAME_COALESCE=0/1. */
      const char *e = getenv("TRELLIS_FRAME_COALESCE");
#ifdef GNUSTEP
      gTRCoalesce = (e && e[0] == '0') ? 0 : 1;
#else
      gTRCoalesce = (e && e[0] == '1') ? 1 : 0;
#endif
    }
  return gTRCoalesce == 1;
}

/* The target of a box's animation timer, holding the box weakly (an
   NSTimer retains its target). */
@interface TRAnimationTicker : NSObject
{
@public
  __weak TRBoxView *box;
}
- (void)tick:(NSTimer *)timer;
@end

@interface TRBoxView ()
- (void)animationTick;
- (NSDictionary *)tr_paint;
- (void)tr_applyBoxOpacity;
@end
void TRRefreshVeils(NSView *v);
static NSHashTable *gTRSpillingShadows;   /* shadows that spill past their painter (see -tr_drawChildShadows) */
static BOOL TRHasShadow(TRBoxView *b);
static void TRNoteShadowSpill(TRBoxView *k);

@implementation TRAnimationTicker
- (void)tick:(TRRearmTimer *)timer
{
  TRBoxView *b = box;
  if (b == nil) { [timer invalidate]; return; }
  [b animationTick];
}
@end

/* One view moving from one frame to another. */
@interface TRFrameAnimation : NSObject
{
@public
  __weak NSView *view;
  NSRect from, to;
  NSRect came;   /* where the glide it takes over from was going */
}
@end
@implementation TRFrameAnimation
@end

/* One -animate:changes:completion:, over all the roots of a window. */
@interface TRGivenMotion : NSObject
{
@public
  TRTransitionItem *item;
  __weak TRBoxView *top;
  NSHashTable *moving;       /* the roots with something on the way */
  NSMutableArray *done;      /* completions */
  BOOL cut;                  /* something didn't get there */
}
- (void)left:(TRBoxView *)root there:(BOOL)there;
- (void)over:(BOOL)finished;
@end

@interface TRBoxView (TRGivenMotion)
- (void)tr_leaveGiven:(TRGivenMotion *)run;
@end

/* The one whose changes are being laid out, in its call only. */
static TRGivenMotion *gTRGiven;

/* Set by the root while it applies frames for an animated layout. */
static NSMutableArray<TRFrameAnimation *> *gTRCollecting;

static NSNumber *gTRReduceMotionOverride;
static NSNumber *gTRAnimationTimeOverride;

/* The animation clock: real time, or the test's (setAnimationTimeOverride:). */
static NSTimeInterval TRAnimationNow(void)
{
  return gTRAnimationTimeOverride ? [gTRAnimationTimeOverride doubleValue]
                                  : [NSDate timeIntervalSinceReferenceDate];
}
/* The same clock for Trellis's other motion (a sidebar sliding over). */
NSTimeInterval TRAnimationClock(void) { return TRAnimationNow(); }

/* -tr-layout-transition: <time> [easing] | none. Returns the duration in
   seconds (0 = none), or -1 when the style doesn't say. */
static int TREasingOf(TRTiming f);
static double TRTransitionOf(TRStyle *st, int *easing)
{
  NSString *v = st.otherDeclarations[@"-tr-layout-transition"];
  if (v == nil) return -1;
  double d = 0;
  int e = 0;   /* 0 ease-out, 1 linear, 2 ease-in-out, or one of gTRCurves */
  TRTiming f;
  for (NSString *tok in [v componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
    {
      if ([tok hasSuffix: @"ms"]) d = [tok doubleValue] / 1000.0;
      else if ([tok hasSuffix: @"s"]) d = [tok doubleValue];
      else if ([tok isEqualToString: @"linear"]) e = 1;
      else if ([tok isEqualToString: @"ease-in-out"] || [tok isEqualToString: @"ease"]) e = 2;
      else if ([tok hasPrefix: @"-tr-spring"] && TRTimingFromString(tok, &f)) e = TREasingOf(f);
    }
  if (easing) *easing = e;
  return MAX(d, 0);
}

/* CSS curves for glides (transition: width ...), as easings from 3 on. */
static TRTiming gTRCurves[64];
static int gTRCurveCount;
static int TREasingOf(TRTiming f)
{
  for (int i = 0; i < gTRCurveCount; i++)
    if (memcmp(&gTRCurves[i], &f, sizeof f) == 0) return 3 + i;
  if (gTRCurveCount == 64) return 2;
  gTRCurves[gTRCurveCount] = f;
  return 3 + gTRCurveCount++;
}

static double TREase(double t, int easing)
{
  t = MAX(0, MIN(1, t));
  if (easing >= 3) return TRTimingAt(gTRCurves[easing - 3], t);
  if (easing == 1) return t;
  if (easing == 2) return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2;
  return 1 - pow(1 - t, 3);
}

/* A view Trellis moved or resized: repaint where it was and where it is.
   Neither AppKit nor GNUstep marks anything for display on a frame change,
   and a layout pass that moves nothing repaints nothing. */
static void TRInvalidateFrameChange(NSView *v, NSRect old)
{
  if ([v isHidden]) return;
  NSView *sup = [v superview];
  if (sup != nil && !NSIsEmptyRect(old)) [sup setNeedsDisplayInRect: old];
  [v setNeedsDisplay: YES];
}

/* Whether a style paints every pixel of its box: an opaque background, no
   rounded corners. Such a box answers YES to -isOpaque, so invalidating a
   view inside it stops at the box instead of repainting ancestors and
   siblings. */
static BOOL TRStylePaintsOpaque(TRStyle *st)
{
  if (st == nil || st.display == TRDisplayContents) return NO;
  NSDictionary *d = st.otherDeclarations;
  if ((d[@"background-color"] == nil && d[@"background"] == nil) || [d[@"border-radius"] doubleValue] != 0) return NO;
  TRBackground *back = [TRBackground of: d];
  if (back.surface) return NO;   /* the theme's shape */
  for (NSString *k in @[ @"border-top-left-radius", @"border-top-right-radius", @"border-bottom-right-radius", @"border-bottom-left-radius" ])
    if ([d[k] doubleValue] != 0) return NO;
  NSColor *c = back.colour ? TRColorFromCSS(back.colour) : nil;
  if (back.gradient && [c alphaComponent] < 1) c = [back middle];   /* 1 only when every stop's is */
  if (c == nil) return NO;
#ifdef GNUSTEP
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
#else
  NSColor *rgb = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]];
#endif
  return (rgb ?: c).alphaComponent >= 1.0;
}

/* Text measurement for one cell-based leaf. A live resize asks for many
   widths; each used to cost -cellSize, -attributedStringValue and two
   string layouts (TRMeasureView). The cache keeps what doesn't depend on
   the width (the natural size, the cell's insets, the attributed string)
   until the cell's value, font or wrapping changes, answers the natural
   size outright whenever the width is enough for it, and otherwise lays
   the string out once at the new width. The box also drops it when the
   leaf's content signature changes (-refreshSignatures), which catches a
   mutable value edited in place. */
@interface TRTextMeasureCache : NSObject
- (void)invalidate;
- (TRSize)sizeOfCell:(NSCell *)cell available:(TRSize)available widthMode:(TRMeasureMode)wm;
@end

@implementation TRTextMeasureCache
{
@public
  /* The leaf, held without a weak load per measurement: the box removes
     the leaf's node together with the view, and keeps the view while
     the node exists. */
  __unsafe_unretained NSView *_view;
  BOOL _cellBased;     /* an NSControl without -trellisSizeForWidth: */
  /* The node style the view's text styling (font, colour) reflects. A
     container query (or @zoom) can swap the node's style between layout
     passes; the measure then pushes the new one first, so a font change
     is measured in the same layout, not the next (cardtable). */
  TRStyle *_textStyle;
@private
  BOOL _valid, _wraps;
  id _value;
  const void *_secureAt;          /* a secure field's value: where it was, never held (only compared) */
  NSFont *_font;
  NSSize _natural, _insets;
  NSAttributedString *_text;      /* non-nil: wrapping text to lay out */
  /* Wrapping results by width interval: laying the text out at text width
     W gives lines no wider than `used`, and greedy word wrap breaks the
     same way at any width in [used, W] (each line still fits, and no
     line can take another word with less room). A live resize steps
     through widths a few points apart, so most steps land in an interval
     already measured. Kept most-recent-first; cleared with the rest. */
  struct { CGFloat lo, hi; NSSize size; } _spans[8];
  int _spanCount;
}

- (void)invalidate
{
  _valid = NO;
  _value = nil;
  _secureAt = NULL;
  _font = nil;
  _text = nil;
  _spanCount = 0;
}

/* TRViewMeasure.m: one rule for what wraps (not a popup), and how
   narrow a popup goes. */
extern BOOL TRCellWrapsText(NSCell *cell);
extern CGFloat TRPopUpMinWidth(NSPopUpButtonCell *cell, CGFloat natural);
/* ...and the room text takes, its indents included. */
extern NSSize TRTextSize(NSAttributedString *as, CGFloat width);

- (TRSize)sizeOfCell:(NSCell *)cell available:(TRSize)available widthMode:(TRMeasureMode)wm
{
  id value = [cell objectValue];
  const void *secureAt = NULL;
  if ([cell isKindOfClass: [NSSecureTextFieldCell class]])
    {
      secureAt = (__bridge const void *)value;
      value = nil;
    }
  NSFont *font = [cell font];
  BOOL wraps = secureAt == NULL && TRCellWrapsText(cell);
  if (!_valid || value != _value || secureAt != _secureAt || font != _font || wraps != _wraps)
    {
      _valid = YES;
      _value = value;
      _secureAt = secureAt;
      _font = font;
      _wraps = wraps;
      _spanCount = 0;
      _natural = TRCellSize(cell);
      _text = nil;
      if (wraps)
        {
          NSAttributedString *as = [cell attributedStringValue];
          if ([as length] > 0)
            {
              NSSize one = TRTextSize(as, 100000);
              _insets = NSMakeSize(MAX(0, _natural.width - ceil(one.width)),
                                   MAX(0, _natural.height - ceil(one.height)));
              _text = as;
            }
        }
    }
  NSSize sz = _natural;
  if (_text != nil && wm != TRMeasureModeUndefined && available.width < _natural.width)
    {
      CGFloat textW = MAX(1, available.width - _insets.width);
      int hit = -1;
      for (int i = 0; i < _spanCount; i++)
        if (textW >= _spans[i].lo && textW <= _spans[i].hi) { hit = i; break; }
      if (hit < 0)
        {
          NSSize r = TRTextSize(_text, textW);
          int n = MIN(_spanCount, 7);
          memmove(&_spans[1], &_spans[0], n * sizeof(_spans[0]));
          _spans[0].lo = r.width;
          _spans[0].hi = textW;
          _spans[0].size = NSMakeSize(MIN(ceil(r.width) + _insets.width, _natural.width),
                                      ceil(r.height) + _insets.height);
          _spanCount = n + 1;
          hit = 0;
        }
      sz = _spans[hit].size;
    }
  else if (wm != TRMeasureModeUndefined && !isnan(available.width) && available.width < _natural.width
           && [cell isKindOfClass: [NSPopUpButtonCell class]])
    /* A popup narrower than its longest item: the room it has, one line
       (its title is cut with an ellipsis). */
    sz.width = MAX(available.width, TRPopUpMinWidth((NSPopUpButtonCell *)cell, _natural.width));
  return TRSizeMake(ceil(sz.width), ceil(sz.height));
}
@end

/* A style was pushed to a leaf's text: its measure cache knows. */
static void TRNoteTextStyle(TRBoxView *box, NSView *view, TRStyle *st);
static void TRSyncScrollMeasure(TRNode *n, NSView *view);

/* What a leaf's measured size depends on, read without allocating. It
   replaces TRContentSignature() in the per-pass check, which built a
   formatted string holding the leaf's full text for every leaf on every
   layout. A cell's value is compared by identity and hash (so text edited
   in place in a mutable string is still seen), its font by identity and
   size, a non-text cell's title by content, other views by their
   intrinsic size. A secure field's text isn't held here, nor in the
   measure cache: a document that's no longer shown isn't laid out again,
   and would keep it. */
@interface TRLeafFingerprint : NSObject
{
@public
  BOOL known;
  id value;
  const void *secureAt;   /* a secure field's: only compared */
  NSUInteger valueHash;
  NSFont *font;
  CGFloat pointSize;
  BOOL wraps;
  NSString *title;
  NSSize intrinsic;
}
@end
@implementation TRLeafFingerprint
@end

/* Updates the fingerprint; YES if the content may have changed. */
static BOOL TRFingerprintUpdate(TRLeafFingerprint *fp, NSView *v)
{
  NSCell *cell = [v isKindOfClass: [NSControl class]] ? [(NSControl *)v cell] : nil;
  if (cell != nil)
    {
      BOOL text = [cell type] == NSTextCellType;
      id value = text ? [cell objectValue] : nil;
      NSUInteger hash = [value hash];
      NSFont *font = [cell font];
      CGFloat size = [font pointSize];
      BOOL wraps = [cell wraps];
      const void *secureAt = NULL;
      if (text && [cell isKindOfClass: [NSSecureTextFieldCell class]])
        {
          secureAt = (__bridge const void *)value;
          value = nil;
        }
      NSString *title = secureAt == NULL && [cell respondsToSelector: @selector(title)] ? [(id)cell title] : nil;
      if (fp->known && value == fp->value && secureAt == fp->secureAt && hash == fp->valueHash && font == fp->font
          && size == fp->pointSize && wraps == fp->wraps
          && (title == fp->title || [title isEqualToString: fp->title]))
        return NO;
      fp->value = value;
      fp->secureAt = secureAt;
      fp->valueHash = hash;
      fp->font = font;
      fp->pointSize = size;
      fp->wraps = wraps;
      fp->title = [title copy];
    }
  else
    {
      NSSize ic = [v intrinsicContentSize];
      if (fp->known && NSEqualSizes(ic, fp->intrinsic)) return NO;
      fp->intrinsic = ic;
    }
  fp->known = YES;
  return YES;
}

/* Trellis views are main-thread only, like AppKit. A change from another
   thread is a bug that shows up as a random crash or a layout that never
   happens; say so where it happens instead. Logs once with a backtrace;
   TRELLIS_STRICT_MAIN_THREAD=1 aborts (for tests and debugging). */
static void TRCheckMainThread(const char *what)
{
  if ([NSThread isMainThread]) return;
  static int warned;
  static int strict = -1;
  if (strict < 0)
    {
      const char *e = getenv("TRELLIS_STRICT_MAIN_THREAD");
      strict = (e && *e && strcmp(e, "0") != 0) ? 1 : 0;
    }
  if (!warned || strict)
    {
      warned = 1;
      NSLog(@"Trellis: %s off the main thread; Trellis views must be used from the main "
            @"thread only. Backtrace:\n%@", what, [NSThread callStackSymbols]);
    }
  if (strict) abort();
}

/* Declarations that change only how a box or its text is painted, never
   its size or anyone's position: a style change made of these repaints
   without a layout (Chromium and Compose separate paint from layout the
   same way). Everything else, font changes included, lays out. */
static BOOL TRIsPaintOnlyProperty(NSString *name)
{
  static NSSet *paint;
  static dispatch_once_t once;
  dispatch_once(&once, ^{
    paint = [NSSet setWithObjects: @"background", @"background-color", @"color", @"opacity",
             @"border-color", @"border-left-color", @"border-top-color", @"border-right-color",
             @"border-bottom-color", @"border-style", @"border-left-style", @"border-top-style",
             @"border-right-style", @"border-bottom-style", @"border-radius", @"box-shadow",
             @"border-top-left-radius", @"border-top-right-radius", @"border-bottom-right-radius", @"border-bottom-left-radius",
             @"cursor", @"outline", @"outline-color", @"outline-style", @"outline-width", @"outline-offset",
             @"-tr-layout-transition", @"-tr-divider-color", @"-tr-divider-active-color", nil];
  });
  if ([name hasPrefix: @"transition-"] || [name hasPrefix: @"animation-"] || [name isEqualToString: TRKeyframesProperty]) return YES;
  return [paint containsObject: name];
}

/* The part of a style that layout reads: its declarations without the
   paint-only ones. Two styles with the same layout text lay out alike. */
static NSString *TRLayoutText(TRStyle *st)
{
  NSMutableArray *keep = [NSMutableArray array];
  for (NSString *decl in [st.cssText componentsSeparatedByString: @"; "])
    {
      NSRange colon = [decl rangeOfString: @":"];
      NSString *name = colon.location == NSNotFound ? decl : [decl substringToIndex: colon.location];
      if (!TRIsPaintOnlyProperty(name)) [keep addObject: decl];
    }
  return [keep componentsJoinedByString: @"; "];
}

/* ------------------------------------------------------------------ */

@interface TRScrollBox (TRBoxViewLayout)
- (BOOL)trellisLayingOutContent;
- (void)trellisLayoutContentForBox;
- (void)layoutContent;
@end

NSString *TRElsewhereArgument(NSView *v);   /* TRPress.m */
NSString *TRRoleNameOfView(NSView *v);   /* TRRoles.m */
static char kTRClickHandlerKey, kTRClickTargetKey, kTROpenHandlerKey;

@interface TRWeakBox : NSObject
{
@public
  __weak NSView *view;
}
@end
@implementation TRWeakBox
@end

/* ---- Gestures (TRGesture.h) ---- */

@implementation TRGesture
{
@public
  TRGestureKind _kind;
  TRGesturePhase _phase;
  CGFloat _zoomFactor, _panDelta, _velocity;
  NSPoint _location;
  NSString *_childKey;
  __weak NSView *_view;
  NSEvent *_event;
}
- (TRGestureKind)kind { return _kind; }
- (TRGesturePhase)phase { return _phase; }
- (CGFloat)zoomFactor { return _zoomFactor; }
- (CGFloat)panDelta { return _panDelta; }
- (CGFloat)velocity { return _velocity; }
- (NSPoint)locationInView { return _location; }
- (NSString *)childKey { return _childKey; }
- (NSView *)view { return _view; }
- (NSEvent *)event { return _event; }
- (NSString *)description
{
  static const char *phases[] = { "began", "changed", "ended" };
  return [NSString stringWithFormat: @"<TRGesture %s %s factor=%g delta=%g key=%@>",
           _kind == TRGestureKindZoom ? "zoom" : "pan", phases[_phase], _zoomFactor, _panDelta, _childKey];
}
@end

static char kTRDataValuesKey;

@implementation NSView (TRDataValues)
- (NSString *)tr_dataValueForName:(NSString *)name
{
  return [objc_getAssociatedObject(self, &kTRDataValuesKey) objectForKey: name];
}
- (void)tr_setDataValue:(NSString *)value forName:(NSString *)name
{
  NSMutableDictionary *d = objc_getAssociatedObject(self, &kTRDataValuesKey);
  if (d == nil && value == nil) return;
  if (d == nil)
    {
      d = [NSMutableDictionary dictionary];
      objc_setAssociatedObject(self, &kTRDataValuesKey, d, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  if (value) d[name] = [value copy]; else [d removeObjectForKey: name];
}
@end

/* A scroll on a box with gesture actions: is it one (zoom or pan), and
   how much? NO for a scroll the box leaves to the views around it. */
static BOOL TRGestureFromScroll(NSEvent *e, TRGestureAxis axis, TRGestureKind *kind, CGFloat *amount)
{
  CGFloat dx = [e deltaX], dy = [e deltaY];
  BOOL precise = NO;
#ifndef GNUSTEP
  precise = [e hasPreciseScrollingDeltas];
  dx = [e scrollingDeltaX];
  dy = [e scrollingDeltaY];
  if ([e momentumPhase] != NSEventPhaseNone) return NO;   /* no momentum (TRGesture.h) */
#endif
  NSUInteger mods = [e modifierFlags];
  if (mods & (NSEventModifierFlagControl | NSEventModifierFlagCommand))
    {
      /* A wheel notch is about 10% (1 line); a trackpad's points less so. */
      CGFloat lines = precise ? dy / 10.0 : dy;
      lines = MAX(-10, MIN(10, lines));
      if (lines == 0) return NO;
      *kind = TRGestureKindZoom;
      *amount = pow(1.1, lines);
      return YES;
    }
  CGFloat line = precise ? 1 : 10;   /* points per wheel line */
  CGFloat along, across;
  if (axis == TRGestureAxisHorizontal)
    {
      if ((mods & NSEventModifierFlagShift) && dx == 0) { along = dy; across = 0; }
      else { along = dx; across = dy; }
    }
  else
    {
      along = dy; across = dx;
      if (mods & NSEventModifierFlagShift) return NO;
    }
  if (along == 0 || fabs(along) < fabs(across)) return NO;
  *kind = TRGestureKindPan;
  *amount = along * line;
  return YES;
}

/* Declarations set on a node: on its base style too when it has
   conditional styles (container queries, states), so the next match
   change rebuilds from them instead of dropping them; the overlays are
   then re-applied on the next pass. */
static BOOL TRNodeApplyDeclarations(TRNode *n, NSString *declarations, NSError **error)
{
  BOOL ok = [n.style applyDeclarations: declarations error: error];
  if (ok && n->_conditions != nil)
    {
      [n->_baseStyle applyDeclarations: declarations error: NULL];
      if (n->_matchedMask != 0) { n->_matchedMask = ~0ULL; [n markDirty]; }
    }
  return ok;
}

/* opacity on a box under GNUstep, which ignores a view's alphaValue: a
   veil over the box in the colour behind it, at 1 - opacity. On a plain
   background (a ghost card on a canvas) it reads as the box at that
   opacity; Cocoa uses alphaValue. Not a layout node, takes no clicks. */
@interface TRBoxVeil : NSView <TRUnmanagedSubview>
@property (nonatomic, copy) NSColor *colour;
@property (nonatomic) CGFloat radius;
@end
@implementation TRBoxVeil
- (NSView *)hitTest:(NSPoint)p { return nil; }
- (BOOL)isOpaque { return NO; }
- (void)drawRect:(NSRect)r
{
  if (_colour == nil) return;
  [_colour set];
  NSRect b = [self bounds];
  [(_radius > 0 ? [NSBezierPath bezierPathWithRoundedRect: b xRadius: _radius yRadius: _radius]
               : [NSBezierPath bezierPathWithRect: b]) fill];
}
@end

#ifdef GNUSTEP
void TRFocusRingFollow(NSView *box);   /* TRLoader.m */
#endif

@implementation TRBoxView
{
  TRNode *_node;
  NSString *_pendingDeclarations;
  /* These three and _placed are made when there's something to put in. */
  NSMapTable *_signatures;        /* view -> TRLeafFingerprint */
  NSMapTable *_textCaches;        /* view -> TRTextMeasureCache */
  NSMapTable *_appliedStyles;     /* view -> style last pushed to the control */
  BOOL _applyingFrames;
  NSUInteger _appliedStamp;       /* a tree root: the stamp of the last layout whose frames it applied */
  BOOL _layoutScheduled;
  BOOL _layoutDeferred;          /* scheduled for a frame deadline, not the next turn */
  double _lastLayoutTime;        /* monotonic seconds of the last root layout */
  NSMutableArray *_heldDirty;    /* rects invalidated while a layout is deferred (NSValue) */
  BOOL _replaying;               /* drawing the held rects one by one */
  /* The Tab order may have changed since it was last built: set by every
     scheduled layout (the tree, a style, a hidden flag or a tab index
     changed) and by a pass that shows or hides a view; a pass caused
     only by a new frame (live resize) leaves it alone. */
  NSUInteger _nodeAt;      /* where -nodeForSubview: found the last one */
  BOOL _keyLoopDirty;
  BOOL _rowOff;                  /* a disabled <list-row> (0.23) */
  BOOL _clickTaken;              /* the press was acted on at once: not again at its release */
  __weak NSCell *_defaultCell;   /* the window's default button cell this root set (a Return button) */
#ifdef GNUSTEP
  BOOL _returnDocument;          /* a document's root: Return presses its Return button, by TRReturnOnlyInside */
  BOOL _returnWasInside;         /* ...as last put to the window */
#endif
  TRNode *_exchangeNode;         /* -tr_exchangeSubview:withView: in progress: the node that stays */
  TRHiddenFocus *_hiddenFocus;   /* a root's: had the keyboard when a layout hid it */
  BOOL _tearingDown;
  TRLayoutTrigger *_trigger;
  TRRearmTimer *_deferTimer;      /* a burst's layout at the frame deadline */
  BOOL _managesKeyViewLoop;
  __weak NSView *_firstKeyView;
  __weak NSView *_lastKeyView;
  NSMutableArray *_keyLoopViews;  /* TRWeakView: the views linked last time */
#ifdef GNUSTEP
  TRKeyLoopSentinel *_keyLoopSentinel;
  __weak NSView *_launchFocus;   /* the text view this box made the window's initial first responder */
#endif
  /* Layout transitions (on the root). */
  BOOL _animateNextLayout;
  double _stateTransition;   /* one layout's transition for a state change (a disclosure opening), 0: none */
  NSMutableArray<TRFrameAnimation *> *_animations;
  double _animationInterval;       /* ...and how often */
  TRRearmTimer *_animationTimer;   /* armed while a layout animates */
  TRAnimationTicker *_animationTicker;
  NSTimeInterval _animationStart, _animationDuration;
  int _animationEasing;
  double _collectedDuration;
  int _collectedEasing;
  /* CSS transitions (0.16). A box: the styles its children had at the last
     layout, and what it paints itself while on its way from one to another.
     A root: the views on their way, and the glide a layout property asks for. */
  NSMapTable *_shown;                       /* view -> TRStyle, a copy */
  NSDictionary *_paint;
  NSMutableArray<TRPaintMotion *> *_motions;
  TRTransformOverlay *_turned;    /* a tree root: what draws its views with a transform */
  NSMapTable *_glideFrom;                   /* view -> where the running glide began */
  NSHashTable *_glideViews;                 /* the views whose own style asks for the next one */
  TRTransitionItem *_glide;
  double _glidePart;                        /* 1, or how much of the way a turned glide has */
  BOOL _onScreen;                           /* laid out in its window before */
  BOOL _jumpNext;                           /* a row filled for another item: no transitions */
  NSHashTable *_placed;           /* subviews laid out at least once */
  /* -isOpaque, cached until the style changes (-trellisStyleDidChange). */
  BOOL _opaqueKnown, _opaque;
  BOOL _fittingWindow;            /* sizesWindowHeight: its own -setFrame: is running */
  BOOL _sizedOutside;             /* ...the window's size is being changed by someone else */
  TRRearmTimer *_windowFitTimer;  /* ...for when that's over */
  CGFloat _windowFitWant;
  int _windowFitTries;
  NSTimeInterval _windowFitTime;
  BOOL _inSetFrame;               /* -setFrame: is running (Cocoa calls -setFrameSize: from it) */
  NSPoint _gridOffset;            /* as a root: its origin past a device pixel, at the last layout (-tr_useDevicePixelGrid) */
  __unsafe_unretained TRStyle *_opaqueStyle;
  /* Gestures: a wheel's open gesture (ended by a timer), a background drag. */
  BOOL _wheelOpen;
  TRGestureKind _wheelKind;
  TRRearmTimer *_wheelEndTimer;
  /* Interaction states (0.14): hover and pressed, for a pack's state kinds. */
  BOOL _tracksStates;
  BOOL _pressedInside;
  NSTrackingRectTag _hoverTag;
  NSRect _hoverWindowRect;
  id _hoverArea;                   /* Cocoa: an NSTrackingArea */
  TRRearmTimer *_pulseTimer;       /* -tr-pulse: redraws while it runs */
  TRTransitionItem *_given;        /* a root: -animate:changes: is laying out with this */
  TRGivenMotion *_givenRun;        /* ...the call it has something on the way for */
  TRGivenMotion *_changing;        /* the window's outermost: the call whose block runs */
  BOOL _givenGlide;                /* places are on the way for it */
  TRNamedMotion *_named;           /* the outermost: pictures of named views, for it */
  BOOL _marksLater;                /* tr_drawAgainWhenSeen is under way */
  TRBoxVeil *_veil;                /* GNUstep: opacity on the box */
  NSString *_hoverPopover;         /* hover-popover=: the <popover>'s id */
  TRRearmTimer *_hoverPopoverTimer;
  __weak TRPopover *_openedPopover;
  NSPoint _wheelLocation;
  BOOL _dragDown, _dragPanning;
  NSPoint _dragStart, _dragLast;
  NSTimeInterval _dragLastTime;
  CGFloat _dragVelocity;
  /* Keyed children removed since the last frame pass: data-key -> frame. */
  NSMutableDictionary<NSString *, NSValue *> *_departedKeyedFrames;
  /* The system-colour change its text colours were last set for. */
  NSUInteger _colourGeneration;
}

/* A light/dark flip (or a palette reload) without a theme switch: box
   fills and borders resolve their colours at every draw, but text colours
   were set once on the controls. On NSSystemColorsDidChangeNotification,
   every Trellis tree re-applies its controls' text styles and redraws.
   A tree out of every window then misses it: it catches up when it's put
   back in one (-viewDidMoveToWindow). */
static NSUInteger gTRColourGeneration = 1;
static void TRRefreshColours(NSView *v)
{
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *b = (TRBoxView *)v;
      b->_colourGeneration = gTRColourGeneration;
      for (NSView *s in [b subviews])
        {
          TRNode *n = [b nodeForSubview: s];
          if (n != nil && ![s isKindOfClass: [TRBoxView class]]) TRApplyTextStyle(s, n.style.otherDeclarations);
        }
      [b setNeedsDisplay: YES];
    }
  for (NSView *s in [v subviews]) TRRefreshColours(s);
}

+ (void)tr_systemColoursChanged:(NSNotification *)note
{
  (void)note;
  gTRColourGeneration++;
  for (NSWindow *w in [NSApp windows])
    {
      NSView *root = [[w contentView] superview] ?: [w contentView];
      if (root) TRRefreshColours(root);
    }
}

+ (void)initialize
{
  if (self != [TRBoxView class]) return;
  [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_systemColoursChanged:)
                                               name: NSSystemColorsDidChangeNotification object: nil];
}

- (void)tr_setClickTarget:(NSView *)target handler:(void (^)(void))handler
{
  TRWeakBox *w = nil;
  if (target) { w = [TRWeakBox new]; w->view = target; }
  objc_setAssociatedObject(self, &kTRClickTargetKey, w, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  objc_setAssociatedObject(self, &kTRClickHandlerKey, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

/* A <list-row>'s open-action= (0.23): a double click, and Return. It goes
   with a click handler, which may do nothing. */
- (void)tr_setOpenHandler:(void (^)(void))handler
{
  objc_setAssociatedObject(self, &kTROpenHandlerKey, handler, OBJC_ASSOCIATION_COPY_NONATOMIC);
}
- (BOOL)tr_opens { return objc_getAssociatedObject(self, &kTROpenHandlerKey) != nil; }

/* A click that's over. With an open-action, the second one of a double
   click opens instead of clicking again, and a third does nothing. */
- (void)tr_clicked:(NSEvent *)event
{
  void (^click)(void) = objc_getAssociatedObject(self, &kTRClickHandlerKey);
  void (^open)(void) = objc_getAssociatedObject(self, &kTROpenHandlerKey);
  if (gTRListSelections && TRListSelectionClick(self, event)) return;
  NSInteger count = [event clickCount];
  if (open == nil || count < 2) { if (click) click(); }
  else if (count == 2) open();
}

/* As a click does without the mouse, or as opening does. */
- (void)tr_press:(BOOL)opens
{
  if (_rowOff) return;
  void (^h)(void) = opens ? objc_getAssociatedObject(self, &kTROpenHandlerKey) : nil;
  if (h == nil) h = objc_getAssociatedObject(self, &kTRClickHandlerKey);
  if (h) h();
}

/* A switch-row's click target: what -hitTest: hands on (below). */
- (NSView *)tr_clickTargetHit:(NSView *)hit
{
  /* An element with an action of its own in here keeps its clicks. */
  if (gTRPresses)
    for (NSView *v = hit; v != self && v != nil; v = [v superview])
      if ([v conformsToProtocol: @protocol(TRPressing)] && [v acceptsFirstResponder]) return hit;
  /* A pan by dragging: plain boxes, text and images inside the box are
     its background, and the box takes the click itself, so the drag's
     events keep coming here when the app replaces its children mid-drag
     (they'd go to the removed child). A passive text field would also
     track the click itself. */
  BOOL drags = gTRDrags && hit != nil && hit != self && TRDragTakes(self);
  if (hit != nil && hit != self && (_panAction != NULL || drags)
      && (drags || objc_getAssociatedObject(self, &kTRClickHandlerKey) == nil)
      && (([hit isKindOfClass: [NSTextField class]] && ![(NSTextField *)hit isEditable] && ![(NSTextField *)hit isSelectable]
           && ![hit isKindOfClass: [TRRichLabel class]])   /* its links keep their clicks */
          || [hit isKindOfClass: [NSImageView class]]
          || ([hit isMemberOfClass: [TRBoxView class]] && ![(TRBoxView *)hit tr_hasGestureActions]
              && !(gTRDrags && TRDragTakes(hit))
              && objc_getAssociatedObject(hit, &kTRClickHandlerKey) == nil)))
    return self;
  if (hit == nil || objc_getAssociatedObject(self, &kTRClickHandlerKey) == nil) return hit;
  TRWeakBox *w = objc_getAssociatedObject(self, &kTRClickTargetKey);
  NSView *target = w ? w->view : nil;
  /* The target, and any other control the app put in the row, keep their clicks. */
  if (target != nil && (hit == target || [hit isDescendantOf: target])) return hit;
  if ([hit isKindOfClass: [NSControl class]] && [(NSControl *)hit isEnabled]
      && !([hit isKindOfClass: [NSTextField class]] && ![(NSTextField *)hit isEditable] && ![(NSTextField *)hit isSelectable]))
    return hit;
  return self;
}

/* An action row (a click handler with no target of its own, as
   <list-row action=> sets) takes keyboard focus and activates on Return,
   Enter or Space, as AdwActionRow and a WinUI list item do (since
   0.13.1). A row whose target is a control (a switch-row) leaves focus to
   that control. */
- (BOOL)tr_isActionRow { return !_rowOff && [self tr_hasRowAction]; }
- (BOOL)tr_hasRowAction
{
  return objc_getAssociatedObject(self, &kTRClickHandlerKey) != nil
      && objc_getAssociatedObject(self, &kTRClickTargetKey) == nil;
}
/* disabled= and bind-enabled= on or around a <list-row> that can be
   pressed or selected (0.23), named as a control's are, for the code that
   turns both off. */
- (BOOL)isEnabled { return !_rowOff; }
- (void)setEnabled:(BOOL)on
{
  if (_rowOff == !on) return;
  _rowOff = !on;
  if (on || [[self window] firstResponder] != self) return;
  /* In a list with selection= the keyboard stays in the list. A turn
     later: the list may be filling this row just now. */
  if (gTRListSelections && TRListSelectionHasRow(self))
    [self performSelector: @selector(tr_leaveOffRow) withObject: nil afterDelay: 0];
  else [[self window] selectNextKeyView: self];
}
- (void)tr_leaveOffRow
{
  if (!_rowOff || [[self window] firstResponder] != self) return;
  NSView *next = TRListSelectionRowNear(self);
  if (next) [[self window] makeFirstResponder: next];
  else [[self window] selectNextKeyView: self];
}
#ifndef GNUSTEP
/* VoiceOver's press is a click, and Open is in its list of actions. */
- (BOOL)accessibilityPerformPress
{
  if (_rowOff) return NO;
  BOOL selects = gTRListSelections && TRListSelectionHasRow(self);
  if (!selects && ![self tr_opens]) return [super accessibilityPerformPress];
  if (selects) TRListSelectionClick(self, nil);
  [self tr_press: NO];
  return YES;
}
- (NSArray *)accessibilityCustomActions
{
  void (^open)(void) = objc_getAssociatedObject(self, &kTROpenHandlerKey);
  if (open == nil || _rowOff) return [super accessibilityCustomActions];
  return @[ [[NSAccessibilityCustomAction alloc] initWithName: @"Open" handler: ^BOOL { open(); return YES; }] ];
}
#endif
/* Without arg=, an action row says which row it is as everything else that
   can be pressed does (0.23): its data-key=, else its list's key. */
- (NSString *)tr_actionArgument
{
  return [super tr_actionArgument] ?: ([self tr_isActionRow] ? TRElsewhereArgument(self) : nil);
}
/* So does a row to reorder: Option and an arrow move it. */
- (BOOL)tr_isKeyRow { return [self tr_isActionRow] || (gTRDrags && TRDragReorders(self)); }
- (BOOL)acceptsFirstResponder { return [self tr_isKeyRow] || [super acceptsFirstResponder]; }
- (BOOL)canBecomeKeyView
{
  if ([self tr_isKeyRow])
    return ![self isHiddenOrHasHiddenAncestor] && [self window] != nil
        && !(gTRListSelections && TRListSelectionHasRow(self) && !TRListSelectionIsTabStop(self));
  return [super canBecomeKeyView];
}
void TRUpdateFocusWithin(NSWindow *window);   /* TRFocus.m */
/* The window records its new first responder after these return, so
   the row's focus ring follows a turn later. */
- (void)tr_refreshFocusWithin { TRUpdateFocusWithin([self window]); }
- (BOOL)becomeFirstResponder
{
  BOOL ok = [super becomeFirstResponder];
  if (ok && gTRListSelections) TRListSelectionFocused(self);
  if (ok && [self tr_isKeyRow]) [self performSelector: @selector(tr_refreshFocusWithin) withObject: nil afterDelay: 0];
  return ok;
}
- (BOOL)resignFirstResponder
{
  BOOL ok = [super resignFirstResponder];
  if (ok && [self tr_isKeyRow]) [self performSelector: @selector(tr_refreshFocusWithin) withObject: nil afterDelay: 0];
  return ok;
}
/* Select All, on a row of a list that selects several. */
- (BOOL)respondsToSelector:(SEL)s
{
  if (sel_isEqual(s, @selector(selectAll:)) && [self methodForSelector: s] == [TRBoxView instanceMethodForSelector: s])
    return gTRListSelections && TRListSelectionTakesAll(self);
  return [super respondsToSelector: s];
}
- (void)selectAll:(id)sender { (void)sender; if (gTRListSelections && TRListSelectionTakesAll(self)) TRListSelectionAll(self); }
- (void)keyDown:(NSEvent *)event
{
  if (gTRListSelections && TRListSelectionKey(self, event)) return;
  if ([self tr_isActionRow])
    {
      NSString *ch = [event charactersIgnoringModifiers];
      NSUInteger mods = [event modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption);
      if ([ch length] == 1 && mods == 0)
        {
          unichar c = [ch characterAtIndex: 0];
          if (c == '\r' || c == 3 /* Enter */ || c == ' ')
            {
              /* Space does what a click does; Return opens, where the row
                 has an open-action. */
              if (c != ' ' && [event isARepeat] && [self tr_opens]) return;   /* held down: once */
              [self tr_press: c != ' '];
              return;
            }
        }
    }
  if (TRContextMenuFromKey(event, [self window])) return;
  if (gTRDrags && TRDragMoveKey(self, nil, event)) return;
#ifdef GNUSTEP
  /* Enter isn't the button's key equivalent, so what has the keyboard (a
     row) sees it first; then this, before the window gives it to its
     default button, another document's. */
  if (_returnDocument && TRIsPlainReturn(event) && TRReturnOnlyInside(self))
    {
      NSButton *b = TRReturnButtonAtKeyboard([self window]);
      /* This document's button: done here, pressed or refused. Going on
         would reach the window's default button, maybe another document's. */
      if (b != nil && [b isDescendantOf: self]) { TRPressReturnButton(b, event); return; }
    }
#endif
  [super keyDown: event];
}

/* menu= (0.18): the nearest one of what was clicked, up to this box; what
   isn't found goes on to the box around it. */
- (NSMenu *)menuForEvent:(NSEvent *)event
{
  if (gTRContextMenus)
    {
      TRContextMenuClose();
      NSView *hit = [self hitTest: [[self superview] ?: self convertPoint: [event locationInWindow] fromView: nil]];
      NSMenu *m = [TRContextMenu menuForView: hit ?: self];
      if (m) return m;
    }
  return [super menuForEvent: event];
}

/* A drag took over the press: it's no click. */
- (void)tr_dragBegan
{
  _dragDown = NO;
  if (!_pressedInside) return;
  _pressedInside = NO;
  [self tr_setInteractionState: @"pressed" active: NO];
}

- (void)mouseDown:(NSEvent *)event
{
  TRContextMenuClose();
  _clickTaken = NO;
  if (gTRPresses) TRSwipeCloseOthers(self);
  if (gTRDrags) TRDragPress(self, event);
#ifndef GNUSTEP
  /* A Ctrl-click is a right click; not under GNUstep, where Ctrl is
     often what Command is. */
  if (([event modifierFlags] & NSEventModifierFlagControl) && [self menuForEvent: event]) { [self rightMouseDown: event]; return; }
#endif
  if (_rowOff && [self tr_hasRowAction]) { [super mouseDown: event]; return; }
#ifdef GNUSTEP
  {
    extern BOOL TRPressAlreadyReleased(NSEvent *down);
    extern void TRConsumeLooseRelease(void);
    void (^h)(void) = objc_getAssociatedObject(self, &kTRClickHandlerKey);
    if (TRPressAlreadyReleased(event) && (h || _tracksStates))
      {
        /* Its release came first (GNOME Shell's first click): a click
           that's over. No pressed state left waiting for a mouse-up. */
        TRConsumeLooseRelease();
        _clickTaken = YES;   /* a fast double click: its own release is still to come */
        if (h) [self tr_clicked: event];
        return;
      }
  }
#endif
  if (objc_getAssociatedObject(self, &kTRClickHandlerKey) != nil)
    {
      /* Acted on at mouse-up; pressed until then (while inside). */
      _pressedInside = YES;
      [self tr_setInteractionState: @"pressed" active: YES];
      return;
    }
  if (_panAction != NULL)
    {
      _dragDown = YES;
      _dragPanning = NO;
      _dragStart = _dragLast = [self convertPoint: [event locationInWindow] fromView: nil];
      _dragLastTime = [event timestamp];
      _dragVelocity = 0;
      return;
    }
  if (_tracksStates)
    {
      /* :active on a plain box: pressed until the mouse goes up. */
      _pressedInside = YES;
      [self tr_setInteractionState: @"pressed" active: YES];
      return;
    }
  [super mouseDown: event];
}

- (void)mouseDragged:(NSEvent *)event
{
  if (gTRDrags && (!_dragDown || TRDragTakes(self)) && TRDragMoved(self, event)) return;
  if (!_dragDown && _pressedInside && objc_getAssociatedObject(self, &kTRClickHandlerKey) != nil)
    {
      NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
      [self tr_setInteractionState: @"pressed" active: NSPointInRect(p, [self bounds])];
      return;
    }
  if (!_dragDown) { [super mouseDragged: event]; return; }
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  BOOL horizontal = _gestureAxis == TRGestureAxisHorizontal;
  /* Down is positive on the vertical axis, whichever way the box flips. */
  CGFloat ySign = [self isFlipped] ? 1 : -1;
  if (!_dragPanning)
    {
      CGFloat moved = horizontal ? p.x - _dragStart.x : (p.y - _dragStart.y) * ySign;
      if (fabs(moved) < 3) return;   /* a click, not a drag, so far */
      _dragPanning = YES;
      [self tr_sendGesture: TRGestureKindPan phase: TRGesturePhaseBegan amount: 0 at: _dragStart event: event];
    }
  CGFloat d = horizontal ? p.x - _dragLast.x : (p.y - _dragLast.y) * ySign;
  NSTimeInterval dt = [event timestamp] - _dragLastTime;
  if (dt > 0) _dragVelocity = d / dt;
  _dragLast = p;
  _dragLastTime = [event timestamp];
  if (d != 0) [self tr_sendGesture: TRGestureKindPan phase: TRGesturePhaseChanged amount: d at: p event: event];
}

- (void)mouseUp:(NSEvent *)event
{
  if (_dragDown)
    {
      _dragDown = NO;
      if (_dragPanning)
        {
          _dragPanning = NO;
          /* A pause before letting go is no fling. */
          CGFloat v = ([event timestamp] - _dragLastTime) < 0.1 ? _dragVelocity : 0;
          [self tr_sendGesture: TRGestureKindPan phase: TRGesturePhaseEnded amount: 0 at: _dragLast event: event velocity: v];
        }
      return;
    }
  void (^h)(void) = _rowOff ? nil : objc_getAssociatedObject(self, &kTRClickHandlerKey);
  if (h == nil && _pressedInside)
    {
      _pressedInside = NO;
      [self tr_setInteractionState: @"pressed" active: NO];
      return;
    }
  if (h == nil) { [super mouseUp: event]; return; }
  if (_clickTaken) { _clickTaken = NO; return; }
  _pressedInside = NO;
  [self tr_setInteractionState: @"pressed" active: NO];
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  if (NSPointInRect(p, [self bounds])) [self tr_clicked: event];
}

/* ---- Interaction states (hover, pressed) ---- */

- (BOOL)tr_tracksInteractionStates { return _tracksStates; }

- (void)tr_setTracksInteractionStates:(BOOL)on
{
  if (on == _tracksStates) return;
  _tracksStates = on;
  [self tr_updateHoverTracking];
}

- (void)tr_setInteractionState:(NSString *)state active:(BOOL)on
{
  if (!_tracksStates || on == [_node hasTrellisState: state]) return;
  [_node setTrellisState: state active: on];
  [self setNeedsTrellisLayout];
  [self setNeedsDisplay: YES];
  if (_hoverPopover && [state isEqualToString: @"hover"])
    {
      if (on)
        {
          if (_hoverPopoverTimer == nil)
            _hoverPopoverTimer = TRRearmTimerMake(self, @selector(tr_hoverPopoverTimer:), @[ NSDefaultRunLoopMode ]);
          [_hoverPopoverTimer fireAfter: 0.5];
        }
      else
        {
          [_hoverPopoverTimer stop];
          TRPopover *p = _openedPopover;
          if ([p isShown]) [p close];
          _openedPopover = nil;
        }
    }
}

/* hover-popover="id" (since 0.14): the <popover> with that id opens,
   anchored to the box, after half a second of hover, and closes when
   the pointer leaves (an agent token's queue, a timeline tick's event). */
- (void)tr_setHoverPopoverIdentifier:(NSString *)ident
{
  _hoverPopover = [ident copy];
  if (ident) [self tr_setTracksInteractionStates: YES];
}

- (NSString *)tr_hoverPopoverIdentifier { return _hoverPopover; }

- (void)tr_hoverPopoverTimer:(TRRearmTimer *)t
{
  if (![_node hasTrellisState: @"hover"] || _hoverPopover == nil) return;
  NSView *top = [[self window] contentView];
  if (top == nil) { top = self; while ([top superview]) top = [top superview]; }
  NSView *found = [TRLoader viewWithIdentifier: _hoverPopover inView: top];
  if (![found isKindOfClass: [TRPopover class]]) return;
  TRPopover *p = (TRPopover *)found;
  p.anchorView = self;
  [p show];
  _openedPopover = p;
}

#ifdef GNUSTEP
/* GNUstep's views have no tracking areas: a tracking rect in window
   coordinates, put back whenever the box's place in the window moves
   (a frame change, a scroll, a draw after one). */
- (void)tr_updateHoverTracking
{
  NSWindow *w = [self window];
  NSRect r = (w && _tracksStates) ? [self convertRect: [self visibleRect] toView: nil] : NSZeroRect;
  if (NSEqualRects(r, _hoverWindowRect) && (_hoverTag != 0) == !NSIsEmptyRect(r)) return;
  if (_hoverTag != 0) { [self removeTrackingRect: _hoverTag]; _hoverTag = 0; }
  _hoverWindowRect = r;
  if (!NSIsEmptyRect(r))
    {
      NSPoint mouse = [self convertPoint: [w mouseLocationOutsideOfEventStream] fromView: nil];
      BOOL inside = NSPointInRect(mouse, [self visibleRect]);
      _hoverTag = [self addTrackingRect: [self visibleRect] owner: self userData: NULL assumeInside: inside];
      [self tr_setInteractionState: @"hover" active: inside];
    }
  NSClipView *clip = (NSClipView *)[[self enclosingScrollView] contentView];
  if (clip && _tracksStates)
    {
      [clip setPostsBoundsChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter] removeObserver: self name: NSViewBoundsDidChangeNotification object: clip];
      [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_clipScrolled:)
                                                   name: NSViewBoundsDidChangeNotification object: clip];
    }
}
- (void)tr_clipScrolled:(NSNotification *)n { [self tr_updateHoverTracking]; }
#else
- (void)tr_updateHoverTracking
{
  if (_hoverArea) { [self removeTrackingArea: _hoverArea]; _hoverArea = nil; }
  if (!_tracksStates) return;
  _hoverArea = [[NSTrackingArea alloc] initWithRect: NSZeroRect
                                            options: NSTrackingMouseEnteredAndExited | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                              owner: self userInfo: nil];
  [self addTrackingArea: _hoverArea];
}
#endif

- (void)mouseEntered:(NSEvent *)event
{
  if (_tracksStates) { [self tr_setInteractionState: @"hover" active: YES]; return; }
  [super mouseEntered: event];
}

- (void)mouseExited:(NSEvent *)event
{
  if (_tracksStates) { [self tr_setInteractionState: @"hover" active: NO]; return; }
  [super mouseExited: event];
}

/* The nearest box that tracks interaction states, from a control inside
   it (a nav-item's title button pressed): it shows the press. */
void TRSetPressedFromView(NSView *v, BOOL pressed)
{
  for (NSView *a = v; a != nil; a = [a superview])
    if ([a isKindOfClass: [TRBoxView class]] && [(TRBoxView *)a tr_tracksInteractionStates])
      {
        [(TRBoxView *)a tr_setInteractionState: @"pressed" active: pressed];
        return;
      }
}

/* ---- Gestures ---- */

- (BOOL)tr_hasGestureActions
{
  return _zoomAction != NULL || _panAction != NULL;
}

/* The data-key of the child under p (box coordinates). */
- (NSString *)tr_childKeyAt:(NSPoint)p
{
  for (NSView *v in [[self subviews] reverseObjectEnumerator])
    {
      if ([v isHidden] || !NSPointInRect(p, [v frame])) continue;
      NSString *k = [v tr_dataValueForName: @"key"];
      if (k) return k;
    }
  return nil;
}

- (void)tr_sendGesture:(TRGestureKind)kind phase:(TRGesturePhase)phase amount:(CGFloat)amount
                    at:(NSPoint)p event:(NSEvent *)event
{
  [self tr_sendGesture: kind phase: phase amount: amount at: p event: event velocity: 0];
}

- (void)tr_sendGesture:(TRGestureKind)kind phase:(TRGesturePhase)phase amount:(CGFloat)amount
                    at:(NSPoint)p event:(NSEvent *)event velocity:(CGFloat)velocity
{
  SEL sel = kind == TRGestureKindZoom ? _zoomAction : _panAction;
  if (sel == NULL) return;
  TRGesture *g = [TRGesture new];
  g->_kind = kind;
  g->_phase = phase;
  g->_zoomFactor = (kind == TRGestureKindZoom && phase != TRGesturePhaseEnded) ? amount : 1;
  if (kind == TRGestureKindZoom && phase != TRGesturePhaseEnded && amount <= 0) g->_zoomFactor = 1;
  g->_panDelta = (kind == TRGestureKindPan && phase != TRGesturePhaseEnded) ? amount : 0;
  g->_velocity = phase == TRGesturePhaseEnded ? velocity : 0;
  g->_location = p;
  g->_childKey = [self tr_childKeyAt: p];
  g->_view = self;
  g->_event = event;
  [NSApp sendAction: sel to: [self gestureTarget] from: g];
}

- (void)tr_endWheelGesture
{
  [_wheelEndTimer stop];
  if (!_wheelOpen) return;
  _wheelOpen = NO;
  [self tr_sendGesture: _wheelKind phase: TRGesturePhaseEnded amount: 0 at: _wheelLocation event: nil];
}

- (void)tr_wheelTimer:(id)t
{
  (void)t;
  [self tr_endWheelGesture];
}

/* One gesture's event, from a scroll or a pinch: phases from AppKit's
   trackpad events, else (a wheel) began at the first, ended by a pause. */
- (void)tr_gestureEvent:(NSEvent *)event kind:(TRGestureKind)kind amount:(CGFloat)amount phased:(BOOL)phased
               began:(BOOL)began ended:(BOOL)ended
{
  NSPoint p = [self convertPoint: [event locationInWindow] fromView: nil];
  if (_wheelOpen && _wheelKind != kind) [self tr_endWheelGesture];
  if (phased)
    {
      [_wheelEndTimer stop];
      if (began) { _wheelOpen = YES; _wheelKind = kind; }
      else if (!_wheelOpen)
        {
          /* Joined mid-way (the pointer came in during a swipe). */
          _wheelOpen = YES;
          _wheelKind = kind;
          [self tr_sendGesture: kind phase: TRGesturePhaseBegan amount: kind == TRGestureKindZoom ? 1 : 0 at: p event: event];
        }
      _wheelLocation = p;
      if (ended) { _wheelOpen = NO; [self tr_sendGesture: kind phase: TRGesturePhaseEnded amount: 0 at: p event: event]; }
      else [self tr_sendGesture: kind phase: began ? TRGesturePhaseBegan : TRGesturePhaseChanged amount: amount at: p event: event];
      return;
    }
  BOOL first = !_wheelOpen;
  _wheelOpen = YES;
  _wheelKind = kind;
  _wheelLocation = p;
  [self tr_sendGesture: kind phase: first ? TRGesturePhaseBegan : TRGesturePhaseChanged amount: amount at: p event: event];
  if (_wheelEndTimer == nil)
    _wheelEndTimer = TRRearmTimerMake(self, @selector(tr_wheelTimer:), @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]);
  [_wheelEndTimer fireAfter: 0.3];
}

- (BOOL)tr_handleGestureScroll:(NSEvent *)event
{
  if (![self tr_hasGestureActions]) return NO;
  TRGestureKind kind;
  CGFloat amount = 0;
  BOOL phased = NO, ended = NO;
#ifndef GNUSTEP
  NSEventPhase ph = [event phase];
  if (ph != NSEventPhaseNone && [event momentumPhase] == NSEventPhaseNone)
    {
      phased = YES;
      BOOL began = (ph & (NSEventPhaseBegan | NSEventPhaseMayBegin)) != 0;
      ended = (ph & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
      /* A trackpad gesture keeps what it began as (a pan stays a pan
         when the fingers drift across the axis). */
      if ((ended || !began) && _wheelOpen)
        {
          if (ended) { [self tr_gestureEvent: event kind: _wheelKind amount: 0 phased: YES began: NO ended: YES]; return YES; }
          if (!TRGestureFromScroll(event, _gestureAxis, &kind, &amount) || kind != _wheelKind)
            {
              kind = _wheelKind;
              amount = kind == TRGestureKindZoom ? 1 : 0;
            }
          [self tr_gestureEvent: event kind: kind amount: amount phased: YES began: NO ended: NO];
          return YES;
        }
      if (began)
        {
          /* A began that already shows the direction opens the gesture
             here: passed on, an enclosing scroll view may latch the whole
             swipe and the box never sees it. One without (MayBegin, or
             no movement yet) waits for the first changed event. */
          if (!TRGestureFromScroll(event, _gestureAxis, &kind, &amount)) return NO;
          [self tr_gestureEvent: event kind: kind amount: amount phased: YES began: YES ended: NO];
          return YES;
        }
    }
#endif
  if (!TRGestureFromScroll(event, _gestureAxis, &kind, &amount)) return NO;
  [self tr_gestureEvent: event kind: kind amount: amount phased: phased began: phased && !_wheelOpen ? YES : NO ended: ended];
  return YES;
}

- (void)scrollWheel:(NSEvent *)event
{
  if ([self tr_handleGestureScroll: event]) return;
  [super scrollWheel: event];
}

#ifndef GNUSTEP
- (void)magnifyWithEvent:(NSEvent *)event
{
  if (_zoomAction == NULL) { [super magnifyWithEvent: event]; return; }
  NSEventPhase ph = [event phase];
  BOOL began = (ph & NSEventPhaseBegan) != 0;
  BOOL ended = (ph & (NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
  CGFloat f = MAX(0.01, 1 + [event magnification]);
  [self tr_gestureEvent: event kind: TRGestureKindZoom amount: f phased: YES began: began ended: ended];
}
#endif

+ (BOOL)reducesMotion
{
  if (gTRReduceMotionOverride) return [gTRReduceMotionOverride boolValue];
  const char *env = getenv("TRELLIS_REDUCE_MOTION");
  if (env && *env && strcmp(env, "0") != 0) return YES;
  if ([[NSUserDefaults standardUserDefaults] boolForKey: @"TRReduceMotion"]) return YES;
#ifndef GNUSTEP
  NSWorkspace *ws = [NSWorkspace sharedWorkspace];
  if ([ws respondsToSelector: @selector(accessibilityDisplayShouldReduceMotion)])
    return [ws accessibilityDisplayShouldReduceMotion];
#endif
  return NO;
}

+ (void)setReducesMotionOverride:(NSNumber *)reduce
{
  gTRReduceMotionOverride = reduce;
}

+ (void)setAnimationTimeOverride:(NSNumber *)seconds
{
  gTRAnimationTimeOverride = seconds;
}

- (void)stepLayoutAnimation
{
  TRBoxView *root = [self rootBox];
  if ([root->_animationTimer armed]) [root animationTick];
}

- (BOOL)isAnimatingLayout
{
  return _animations != nil;
}

/* Running CSS transitions of colours and the like (for tests), and
   whether the tree has a timer going at all. */
- (NSUInteger)tr_paintMotionCount { return [_motions count]; }
- (BOOL)tr_animationTimerArmed { return [_animationTimer armed]; }
- (double)tr_animationInterval { return [_animationTimer armed] ? _animationInterval : 0; }

- (void)layoutTrellisAnimated
{
  TRBoxView *root = [self rootBox];
  root->_animateNextLayout = YES;
  [root layoutTrellis];
}

/* The next layout of this tree (the one a state change schedules) moves
   the views that shift for it over `seconds`, as if the root's style said
   -tr-layout-transition, unless a box says none. Off under reduced motion.
   For a change the user made (a disclosure or folding list opening), so
   what's below slides instead of jumping (GNOME's expander, WinUI's). */
- (void)tr_animateNextLayoutFor:(NSTimeInterval)seconds
{
  TRBoxView *root = [self rootBox];
  root->_stateTransition = MAX(0, seconds);
}

- (void)finishLayoutAnimation
{
  if (![self tr_paintMovesAt: TRAnimationNow()]) [_animationTimer stop];
  for (TRFrameAnimation *a in _animations)
    {
      NSView *v = a->view;
      if (v) [v setFrame: a->to];
    }
#ifdef GNUSTEP
  if (_animations != nil) TRFocusRingFollow(self);
#endif
  _animations = nil;
  _glideFrom = nil;
  _givenGlide = NO;
}

/* ---- -animate:changes:completion: (0.16) ---- */

/* The outermost root around a box: a <scroll>'s content and what's in a
   split pane are roots of their own, in the same window. */
static TRBoxView *TRTopRoot(TRBoxView *b)
{
  TRBoxView *r = [b rootBox];
  for (NSView *p = [r superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]]) { r = [(TRBoxView *)p rootBox]; p = r; }
  return r;
}

static void TREachRoot(NSView *v, void (^work)(TRBoxView *root))
{
  if ([v isKindOfClass: [TRBoxView class]] && [(TRBoxView *)v rootBox] == v) work((TRBoxView *)v);
  for (NSView *k in [[v subviews] copy]) TREachRoot(k, work);
}

- (void)tr_leaveGiven:(TRGivenMotion *)run { if (_givenRun == run) _givenRun = nil; }

- (BOOL)tr_movesGiven
{
  if (_givenGlide || _named) return YES;
  for (TRPaintMotion *m in _motions) if ([m movesGiven]) return YES;
  return NO;
}

/* After a frame (arrived: what's over got there) or a layout (it was cut
   short). */
- (void)tr_checkGiven:(BOOL)arrived
{
  TRGivenMotion *run = _givenRun;
  if (run == nil) return;
  BOOL moves = [self tr_movesGiven];
  if (moves && [_animationTimer armed]) return;
  [_named stop];
  _named = nil;
  [run left: self there: arrived && !moves];   /* still moving with no timer: nobody sees it */
}

- (void)animate:(NSString *)timing changes:(void (^)(void))changes completion:(void (^)(BOOL finished))completion
{
  NSAssert([NSThread isMainThread], @"animate:changes:completion: is for the main thread");
  NSString *time = TRValueWithThemeTokens(timing);
  TRTransitionItem *given = time ? TRTransitionFromTiming(time) : nil;
  if (given == nil)
    [NSException raise: NSInvalidArgumentException
                format: @"-animate:changes:completion: takes a time, a curve and a delay (\"250ms ease-out\"), not '%@'", timing];
  if (changes == nil) return;
  TRBoxView *top = TRTopRoot(self);
  if (top->_changing)
    {
      /* In another's changes: part of them, with its time. */
      TRGivenMotion *outer = top->_changing;
      changes();
      if (completion) [outer->done addObject: [completion copy]];
      return;
    }
  /* What was changed before goes its own way first. */
  BOOL first = !gTRTransitionsSeen;
  gTRTransitionsSeen = YES;
  [TRLoader applyPendingBindings];
  TREachRoot(top, ^(TRBoxView *r) {
    if (first || r->_shown == nil) [r layoutTrellis];
    else [r layoutTrellisIfNeeded];
    [r->_givenRun over: NO];
    [r->_named stop];
    r->_named = nil;
  });
  TRNamedMotion *named = given->duration + given->delay > 0 && ![[self class] reducesMotion] ? [TRNamedMotion before: top] : nil;
  TRGivenMotion *run = [TRGivenMotion new];
  run->item = given;
  run->top = top;
  run->moving = [NSHashTable weakObjectsHashTable];
  run->done = [NSMutableArray array];
  if (completion) [run->done addObject: [completion copy]];
  top->_changing = run;
  @try
    {
      changes();
      [TRLoader applyPendingBindings];
      gTRGiven = run;
      TREachRoot(top, ^(TRBoxView *r) { [r scheduleLayout]; });
      TREachRoot(top, ^(TRBoxView *r) { [r layoutTrellisIfNeeded]; });
    }
  @finally
    {
      gTRGiven = nil;
      top->_changing = nil;
    }
  if (named != nil && [named after: top timing: given at: TRAnimationNow()])
    {
      top->_named = named;
      top->_givenRun = run;
      [run->moving addObject: top];
      [top tr_startAnimationTimer];
    }
  for (TRBoxView *r in [run->moving allObjects]) [r tr_checkGiven: YES];
  if ([[run->moving allObjects] count] == 0) [run over: YES];
}

/* What the box is painted with: its style, or what's on the way to it. */
- (NSDictionary *)tr_paint { return _paint ?: _node.style.otherDeclarations; }

- (void)tr_setPaint:(NSDictionary *)d
{
  if (d == nil && _paint == nil) return;
  _paint = d;
  _opaqueKnown = NO;
  [self tr_applyBoxOpacity];
  for (NSView *s in [self subviews]) TRRefreshVeils(s);   /* they're in this box's colour */
  [self setNeedsDisplay: YES];
  if (TRHasShadow(self) || [gTRSpillingShadows containsObject: self]) TRNoteShadowSpill(self);
}

/* One view's paint at a time; NO when it has arrived (or left). */
- (BOOL)tr_step:(TRPaintMotion *)m at:(NSTimeInterval)clock
{
  NSView *v = m->view;
  if (v == nil) return NO;
  BOOL box = [v isKindOfClass: [TRBoxView class]];
  TRBoxView *holder = v == self ? self : (TRBoxView *)[v superview];
  if (![holder isKindOfClass: [TRBoxView class]] || [holder rootBox] != self || [v window] == nil)
    {
      if (box) [(TRBoxView *)v tr_setPaint: nil];
      return NO;
    }
  if (m->rolls > 0)
    {
      [v setNeedsDisplay: YES];
      if (clock >= m->rolls) m->rolls = 0;
    }
  if ([m isEmpty])
    {
      NSDictionary *own = (v == self ? _node : [holder nodeForSubview: v]).style.otherDeclarations;
      if (box) [(TRBoxView *)v tr_setPaint: nil]; else TRApplyTextStyle(v, own);
      if (v != self) [self tr_turn: v style: own];
      return NO;
    }
  NSDictionary *now = (v == self ? _node : [holder nodeForSubview: v]).style.otherDeclarations;
  NSDictionary *d = [m declarations: now at: clock];
  if (box) [(TRBoxView *)v tr_setPaint: d];
  else TRApplyTextStyle(v, d ?: now);
  if (v != self) [self tr_turn: v style: d ?: now];
  return ![m isEmpty];
}

- (TRTransformOverlay *)tr_turnedOverlay { return _turned; }

/* transform: the overlay above everything in this tree, under its veil. */
- (void)tr_showTurned
{
  if (_turned == nil) _turned = [[TRTransformOverlay alloc] initWithFrame: [self bounds]];
#ifndef GNUSTEP
  return;      /* it sets layers, and isn't shown */
#endif
  [_turned setFrame: [self bounds]];
  NSArray *subs = [self subviews];
  NSUInteger i = [subs count];
  while (i > 0 && [subs[i - 1] conformsToProtocol: @protocol(TRUnmanagedSubview)] && subs[i - 1] != _turned) i--;
  if (i > 0 && subs[i - 1] == _turned) return;
  if (i < [subs count]) [self addSubview: _turned positioned: NSWindowBelow relativeTo: subs[i]];
  else [self addSubview: _turned positioned: NSWindowAbove relativeTo: nil];
}

- (void)tr_hideTurned
{
  if (_turned == nil) return;
  [_turned setAll: @[]];
  [_turned removeFromSuperview];
  _turned = nil;
  [self setNeedsDisplay: YES];
}

- (void)tr_turn:(NSView *)v style:(NSDictionary *)d
{
  if (!gTRTransformsSeen) return;
  TRTransformed *o = [v isHiddenOrHasHiddenAncestor] ? nil : [TRTransformed view: v style: d];
  if (o == nil && _turned == nil) return;
  if (_turned == nil) [self tr_showTurned];
  [_turned set: o for: v];
  if ([_turned count] == 0) [self tr_hideTurned];
}

- (void)tr_collectTurned:(NSMutableArray *)out
{
  for (TRNode *c in _node.children)
    {
      NSView *v = c.context;
      if (v == nil || [v isHidden] || c.hidden || c.style.display == TRDisplayNone) continue;
      BOOL box = [v isKindOfClass: [TRBoxView class]];
      TRTransformed *o = [TRTransformed view: v style: box ? [(TRBoxView *)v tr_paint] : c.style.otherDeclarations];
      if (o) [out addObject: o];
      if (box) [(TRBoxView *)v tr_collectTurned: out];
    }
}

/* After a layout: the views that have one now, and where they are. */
- (void)tr_syncTurned
{
  if (!gTRTransformsSeen) return;
  NSMutableArray *all = [NSMutableArray array];
  [self tr_collectTurned: all];
  if ([all count] == 0) { [self tr_hideTurned]; return; }
  [self tr_showTurned];
  [_turned setAll: all];
}

/* Whether any of them still changes by itself, in a window that shows. */
- (BOOL)tr_paintMovesAt:(NSTimeInterval)clock
{
  NSWindow *w = [self window];
  if ((_motions == nil && _named == nil) || ![w isVisible] || [w isMiniaturized] || [self isHiddenOrHasHiddenAncestor]) return NO;
  if (_named) return YES;
  for (TRPaintMotion *m in _motions)
    if ([m movesAt: clock] && ![m->view isHiddenOrHasHiddenAncestor]) return YES;
  return NO;
}

/* Drawn while its window isn't up. GNUstep draws a window before it calls
   it visible, and says nothing when it is; but one that's up draws what is
   marked, and one that's away doesn't. So the box marks itself, once, for
   after this draw: the draw that then comes is one that's seen. */
- (void)tr_drawAgainWhenSeen
{
  if (_marksLater) return;
  _marksLater = YES;
  [self performSelector: @selector(tr_markAgain) withObject: nil afterDelay: 0
                inModes: @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ]];
}
- (void)tr_markAgain
{
  _marksLater = NO;
  [self setNeedsDisplay: YES];
}

- (void)tr_stepPaintAt:(NSTimeInterval)clock everything:(BOOL)everything
{
  for (NSUInteger i = [_motions count]; i-- > 0;)
    {
      TRPaintMotion *m = _motions[i];
      /* Beside a faster one, every other frame. */
      double since = clock - m->stepped;
      if (!everything && since >= 0 && since < 0.025 && ![m movesFastAt: clock] && [m movesAt: clock]) continue;
      m->stepped = clock;
      if (![self tr_step: m at: clock]) [_motions removeObjectAtIndex: i];
    }
  if ([_motions count] == 0) _motions = nil;
}

- (void)tr_startAnimationTimer
{
  if (_animationTimer == nil)
    {
      /* The ticker holds the box weakly; this box holds the ticker
         through the timer's target slot (weak), so keep it here. */
      _animationTicker = [TRAnimationTicker new];
      _animationTicker->box = self;
      _animationTimer = TRRearmTimerMake(_animationTicker, @selector(tick:), @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]);
    }
  /* One timer for the root, as fast as what moves most often needs. */
  NSTimeInterval clock = TRAnimationNow();
  BOOL fast = _animations != nil || _named != nil;
  for (TRPaintMotion *m in _motions)
    if (!fast && [m movesFastAt: clock] && ![m->view isHiddenOrHasHiddenAncestor]) fast = YES;
  double every = fast ? 1.0 / 60 : 1.0 / 30;
  if ([_animationTimer armed] && _animationInterval == every) return;
  _animationInterval = every;
  [_animationTimer repeatEvery: every];
}

/* The layout declarations two styles differ in. */
static NSSet *TRLayoutDifference(TRStyle *a, TRStyle *b)
{
  NSMutableSet *x = [NSMutableSet setWithArray: [a.cssText componentsSeparatedByString: @"; "]];
  NSSet *y = [NSSet setWithArray: [b.cssText componentsSeparatedByString: @"; "]];
  NSMutableSet *both = [x mutableCopy], *names = [NSMutableSet set];
  [both intersectSet: y];
  [x unionSet: y];
  [x minusSet: both];
  for (NSString *decl in x)
    {
      NSRange colon = [decl rangeOfString: @":"];
      NSString *n = colon.location == NSNotFound ? decl : [decl substringToIndex: colon.location];
      if (TRMotionKindOf(n) == TRMotionLayout) [names addObject: n];
    }
  return names;
}

/* The animations v's style asks for: from when it's first on screen, or
   shown again, until the style says otherwise or it's hidden. */
- (void)tr_animate:(NSView *)v node:(TRNode *)n shown:(BOOL)shown clock:(NSTimeInterval)clock
{
  NSArray *items = shown ? TRAnimationItems(n.style.otherDeclarations) : nil;
  TRPaintMotion *m = nil;
  for (TRPaintMotion *k in _motions) if (k->view == v) { m = k; break; }
  if (items == nil && m == nil) return;
  if (m == nil)
    {
      m = [TRPaintMotion new];
      m->view = v;
      if (_motions == nil) _motions = [NSMutableArray array];
      [_motions addObject: m];
    }
  [m animate: items at: clock still: [[self class] reducesMotion]];
}

/* v's style in effect against the one at the last layout: what its
   transition says about the difference. */
- (void)tr_settle:(NSView *)v node:(TRNode *)n holder:(TRBoxView *)holder animate:(BOOL)animate shown:(BOOL)shown appears:(BOOL)appears clock:(NSTimeInterval)clock
{
  TRStyle *now = n.style, *was = [holder->_shown objectForKey: v];
  NSDictionary *d = now.otherDeclarations;
  TRStyle *start = appears && animate ? TRStartingStyle(n) : nil;
  if (start) { was = start; shown = YES; }
  else if (was != nil && was.otherDeclarations == d) return;
  if (holder->_shown == nil) holder->_shown = [NSMapTable weakToStrongObjectsMapTable];
  NSArray *items = was != nil && animate && shown ? TRTransitionItemsOver(d, _given) : nil;
  TRPaintMotion *m = nil;
  for (TRPaintMotion *k in _motions) if (k->view == v) { m = k; break; }
  if (items == nil && was != nil && animate && shown && [m movesGiven] && !TRTransitionIsNone(d))
    [m from: was.otherDeclarations to: d given: nil at: clock];
  else if (items == nil) [m stopTransitions];
  else
    {
      if (m == nil)
        {
          m = [TRPaintMotion new];
          m->view = v;
          if (_motions == nil) _motions = [NSMutableArray array];
          [_motions addObject: m];
        }
      [m from: was.otherDeclarations to: d given: _given at: clock];
      if (start == nil) for (NSString *name in TRLayoutDifference(was, now))
        {
          TRTransitionItem *it = TRTransitionFor(items, name);
          if (it == nil || it->duration <= 0 || it->duration + it->delay <= 0) continue;
          if (_glide == nil || it->duration + it->delay > _glide->duration + _glide->delay) _glide = it;
          if (_glideViews == nil) _glideViews = [NSHashTable weakObjectsHashTable];
          [_glideViews addObject: v];
        }
    }
  /* A copy shares nothing with a style set again in place; the
     declarations it's told apart by are the style's own. */
  TRStyle *keep = [now copy];
  [keep tr_shareDeclarationsOf: now];
  [holder->_shown setObject: keep forKey: v];
}

/* A label's text against the one at the last layout. */
- (void)tr_roll:(NSView *)v node:(TRNode *)n animate:(BOOL)animate clock:(NSTimeInterval)clock
{
  NSString *css = n.style.otherDeclarations[@"-tr-content-transition"];
  TRRollingCell *cell = css && [v isKindOfClass: [NSTextField class]] ? [(NSTextField *)v cell] : nil;
  if (![cell isKindOfClass: [TRRollingCell class]]) return;
  TRTransitionItem *it = nil;
  if (animate) TRContentTransition(css, &it);
  NSTimeInterval until = [cell tr_settleText: it at: clock];
  if (until <= 0) return;
  TRPaintMotion *m = nil;
  for (TRPaintMotion *k in _motions) if (k->view == v) { m = k; break; }
  if (m == nil)
    {
      m = [TRPaintMotion new];
      m->view = v;
      if (_motions == nil) _motions = [NSMutableArray array];
      [_motions addObject: m];
    }
  m->rolls = until;
}

- (void)tr_settleChildren:(BOOL)animate appear:(BOOL)all visible:(BOOL)visible root:(TRBoxView *)root clock:(NSTimeInterval)clock
{
  for (TRNode *c in _node.children)
    {
      NSView *v = c.context;
      if (v == nil) continue;
      BOOL shows = !c.hidden && c.style.display != TRDisplayNone;
      BOOL here = !all && ![v isHidden] && [_placed containsObject: v];
      /* New in a box that's on screen, or shown again; with all in it. */
      BOOL appears = shows && !here;
      [root tr_animate: v node: c shown: visible && shows clock: clock];
      [root tr_settle: v node: c holder: self animate: animate shown: here && shows appears: appears clock: clock];
      [root tr_roll: v node: c animate: animate && here && shows clock: clock];
      if ([v isKindOfClass: [TRBoxView class]])
        [(TRBoxView *)v tr_settleChildren: animate && shows appear: appears visible: visible && shows root: root clock: clock];
    }
}

/* A row filled for another item isn't the one it was changing its mind:
   it shows the item's looks at once. */
- (void)tr_jumpNextTransitions { [self rootBox]->_jumpNext = YES; }

- (void)animationTick
{
  [self tr_animationFrame];
  if ([_animationTimer armed]) [self tr_startAnimationTimer];   /* at the pace of what's left */
  [self tr_checkGiven: YES];
}

- (void)tr_animationFrame
{
  NSTimeInterval clock = TRAnimationNow();
  if (_named && ![_named stepAt: clock]) _named = nil;
  if (_motions) [self tr_stepPaintAt: clock everything: NO];
  if (_animations == nil)
    {
      if (![self tr_paintMovesAt: clock])
        {
          [_animationTimer stop];
          if (_motions && ![[self window] isVisible]) [self setNeedsDisplay: YES];   /* drawing starts it again */
        }
      return;
    }
  [self tr_stepFramesAt: clock];
}

/* The moving views' places at a time; the end of it, when that's over. */
- (void)tr_stepFramesAt:(NSTimeInterval)clock
{
  NSTimeInterval t = _animationDuration > 0
    ? (clock - _animationStart) / _animationDuration : 1;
  if (t >= 1) { [self finishLayoutAnimation]; return; }
  double k = TREase(t, _animationEasing);
  for (TRFrameAnimation *a in _animations)
    {
      NSView *v = a->view;
      if (v == nil) continue;
      /* A curve that goes past its end: no less than nothing (gnustep-gui
         sees to that itself, and says so each time). */
      NSRect f = NSMakeRect(a->from.origin.x + (a->to.origin.x - a->from.origin.x) * k,
                            a->from.origin.y + (a->to.origin.y - a->from.origin.y) * k,
                            MAX(0, a->from.size.width + (a->to.size.width - a->from.size.width) * k),
                            MAX(0, a->from.size.height + (a->to.size.height - a->from.size.height) * k));
      [v setFrame: f];
    }
#ifdef GNUSTEP
  TRFocusRingFollow(self);
#endif
  [self setNeedsDisplay: YES];
}

+ (instancetype)boxWithStyle:(NSString *)declarations
{
  return [[self alloc] initWithStyle: declarations];
}

- (instancetype)initWithStyle:(NSString *)declarations
{
  if ((self = [self initWithFrame: NSMakeRect(0, 0, 100, 100)]) != nil)
    {
      if (declarations) [self setStyleDeclarations: declarations];
    }
  return self;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _node = [TRNode node];
      _node.context = self;
      _colourGeneration = gTRColourGeneration;
      _managesKeyViewLoop = YES;
      _keyLoopDirty = YES;
      [self setAutoresizesSubviews: NO];
    }
  return self;
}

- (void)dealloc
{
  /* NSView's teardown removes the subviews, which would schedule a layout
     on this (deallocating) box. */
  _tearingDown = YES;
  if (_trigger != nil)
    {
      [[NSRunLoop currentRunLoop] cancelPerformSelectorsWithTarget: _trigger];
      _trigger->box = nil;
    }
  [_deferTimer invalidate];
  [_wheelEndTimer invalidate];
  [_windowFitTimer invalidate];
  [_animationTimer invalidate];
  _animationTimer = nil;
  /* Views that outlive this root are painted as their style says. */
  for (TRPaintMotion *m in _motions)
    {
      NSView *v = m->view;
      if (v != nil && v != self && [v isKindOfClass: [TRBoxView class]]) ((TRBoxView *)v)->_paint = nil;
    }
  /* Nodes can outlive the box (a caller may hold _node): their measure
     blocks must not reach the views. */
  for (TRTextMeasureCache *c in [_textCaches objectEnumerator]) c->_view = nil;   /* weak-table ok: the values are strong */
  _node->_sourceElement = nil;   /* they go with the view, not with its node */
  _node->_sourceDocument = nil;
#ifdef GNUSTEP
  /* libs-gui's -[NSView dealloc] doesn't release the identifier: let it go
     here, for this box and the controls it holds (a box under it does its
     own). A control an app still holds loses its identifier, which only
     the loader's lookups use. */
  for (NSView *s in [self subviews])
    if (![s isKindOfClass: [TRBoxView class]]) [s setIdentifier: nil];
  [self setIdentifier: nil];
#endif
}

- (BOOL)isFlipped
{
  return YES;
}

- (BOOL)isOpaque
{
  TRStyle *st = _node.style;
  if (!_opaqueKnown || _opaqueStyle != st)
    {
      _opaque = _paint == nil && TRStylePaintsOpaque(st);
      _opaqueStyle = st;
      _opaqueKnown = YES;
    }
  return _opaque;
}

/* The box's own style changed: what it paints, and maybe its opacity. */
/* The colour a box is drawn over: the nearest opaque background behind
   it (a box's, a canvas's), else the window's. */
NSColor *TRColourBehind(NSView *v)
{
  for (NSView *a = [v superview]; a != nil; a = [a superview])
    {
      if ([a isKindOfClass: [TRBoxView class]])
        {
          NSDictionary *d = [(TRBoxView *)a tr_paint];
          NSColor *c = d[@"background-color"] || d[@"background"] ? [[TRBackground of: d] middle] : nil;
          if (c && [c alphaComponent] >= 0.99) return c;
        }
      else if ([a respondsToSelector: @selector(backgroundColor)] && ![a isKindOfClass: [NSControl class]])
        {
          NSColor *c = [(id)a backgroundColor];
          if ([c isKindOfClass: [NSColor class]] && [c alphaComponent] >= 0.99) return c;
        }
    }
  return [[v window] backgroundColor] ?: [NSColor windowBackgroundColor];
}

static NSInteger gTRVeils;   /* live veils: TRRefreshVeils walks nothing while there are none */

/* opacity on the box itself (since 0.14). */
- (void)tr_applyBoxOpacity
{
  NSString *op = [self tr_paint][@"opacity"];
  CGFloat o = op ? MAX(0, MIN(1, [op doubleValue])) : 1;
#ifdef GNUSTEP
  TRBoxVeil *veil = _veil;
  if (o >= 0.999)
    {
      if (veil) { [veil removeFromSuperview]; _veil = nil; gTRVeils--; }
      return;
    }
  if (veil == nil)
    {
      veil = _veil = [[TRBoxVeil alloc] initWithFrame: [self bounds]];
      gTRVeils++;
      [self addSubview: veil positioned: NSWindowAbove relativeTo: nil];
    }
  else if ([[self subviews] lastObject] != veil)
    [self addSubview: veil positioned: NSWindowAbove relativeTo: nil];   /* stays on top */
  [veil setFrame: [self bounds]];
  NSColor *behind = [TRColourBehind(self) colorUsingColorSpaceName: NSCalibratedRGBColorSpace] ?: [NSColor whiteColor];
  veil.colour = [NSColor colorWithCalibratedRed: [behind redComponent] green: [behind greenComponent]
                                           blue: [behind blueComponent] alpha: 1 - o];
  veil.radius = MIN(MAX(0, [[self tr_paint][@"border-radius"] doubleValue]), MIN(NSWidth([self bounds]), NSHeight([self bounds])) / 2);
  [veil setNeedsDisplay: YES];
#else
  if (fabs([self alphaValue] - o) > 0.001) [self setAlphaValue: o];
#endif
}

static NSMutableArray *gTRShadowsPlaced;   /* the running layout's: boxes it placed that have a shadow */

- (void)trellisStyleDidChange
{
  _opaqueKnown = NO;
  [self tr_applyBoxOpacity];
  /* A box not in a window yet (a tree being built or loaded) is drawn in
     full when it joins one: -addSubview: marks the added view, and a
     window's content is drawn whole. Marking it now only costs a walk
     up its superviews for every style set while loading. */
  if ([self window] != nil) [self setNeedsDisplay: YES];
  if (TRHasShadow(self) || [gTRSpillingShadows containsObject: self]) TRNoteShadowSpill(self);
}

- (TRNode *)node
{
  return _node;
}

- (TRStyle *)style
{
  return _node.style;
}

/* Whether the tree already has a layout coming: then a style change
   needn't work out if it affects layout (building a tree from markup
   restyles every box, and the first addition schedules one). */
- (BOOL)layoutPending
{
  TRBoxView *root = [self rootBox];
  return root->_layoutScheduled;
}

- (BOOL)needsTrellisLayout
{
  return [self layoutPending];
}

- (void)setNeedsTrellisLayout
{
  [[self rootBox] scheduleLayout];
}

- (void)layoutTrellisIfNeeded
{
  TRTakePendingBindings();
  TRBoxView *root = [self rootBox];
  if (!root->_layoutScheduled) return;
  /* The performer would find nothing to do; take it off the run loop. */
  TRCancelTrigger(root, root->_trigger);
  [root runScheduledLayout];
}

/* A style with transitions: its changes are taken up at the layout. */
static BOOL TRMoves(TRStyle *st) { return gTRTransitionsSeen && (TRTransitionItems(st.otherDeclarations) != nil || st.otherDeclarations[@"animation-name"] != nil); }

- (void)setStyle:(TRStyle *)style
{
  NSString *before = [self layoutPending] ? nil : TRLayoutText(_node.style);
  _node.style = style;
  [self trellisStyleDidChange];
  if (before == nil || TRMoves(_node.style) || ![TRLayoutText(_node.style) isEqualToString: before]) [self scheduleLayout];
}

/* var() in a style set from code (0.14): resolved now against the token
   table (the running theme's tokens, its pack's included), with the
   fallback where one is given and the token isn't defined. A declaration
   whose var() resolves to nothing is dropped and logged once per token;
   the rest apply. A theme change doesn't re-resolve it: set it again. */
static NSString *TRResolveCodeVars(NSString *decls)
{
  if ([decls rangeOfString: @"var("].location == NSNotFound) return decls;
  NSDictionary *vars = [TRMarkupDocument builtinCustomProperties];
  static NSMutableSet *warned;
  NSMutableArray *keep = [NSMutableArray array];
  NSUInteger n = [decls length], start = 0;
  int depth = 0;
  for (NSUInteger i = 0; i <= n; i++)
    {
      unichar ch = i < n ? [decls characterAtIndex: i] : ';';
      if (ch == '(') { depth++; continue; }
      if (ch == ')') { if (depth > 0) depth--; continue; }
      if (ch != ';' || depth != 0) continue;
      NSString *piece = [decls substringWithRange: NSMakeRange(start, i - start)];
      start = i + 1;
      NSString *missing = nil;
      piece = TRResolveVarsInValue(piece, vars, &missing);
      if (missing != nil)
        {
          @synchronized ([TRBoxView class])
            {
              if (warned == nil) warned = [NSMutableSet set];
              if (![warned containsObject: missing])
                {
                  [warned addObject: missing];
                  NSLog(@"Trellis: var(%@) in a style set from code isn't a token here and has no fallback; "
                        @"dropped \"%@\"", missing, [piece stringByTrimmingCharactersInSet:
                                                      [NSCharacterSet whitespaceAndNewlineCharacterSet]]);
                }
            }
          continue;
        }
      [keep addObject: piece];
    }
  return [keep componentsJoinedByString: @";"];
}

/* Classes set from code (0.14): a subview's style back to the default,
   no conditions, before the loader runs its cascade again. nil: this
   box's own. */
- (void)trellisResetStyleForSubview:(NSView *)view
{
  TRNode *n = view ? [self nodeForSubview: view] : _node;
  if (n == nil) return;
  n->_conditions = nil;
  n->_baseStyle = nil;
  n->_matchedMask = 0;
  n.style = [TRStyle new];
  if (view) [_signatures removeObjectForKey: view];
  [self scheduleLayout];
}

- (BOOL)setStyleDeclarations:(NSString *)declarations error:(NSError **)error
{
  declarations = TRResolveCodeVars(declarations);
  NSString *before = [self layoutPending] ? nil : TRLayoutText(_node.style);
  BOOL ok = TRNodeApplyDeclarations(_node, declarations, error);
  [self trellisStyleDidChange];
  /* A paint-only change (a background, a border colour) repaints the box
     without a layout. */
  if (before == nil || TRNodeVaries(_node) || TRMoves(_node.style) || ![TRLayoutText(_node.style) isEqualToString: before]) [self scheduleLayout];
  return ok;
}

- (void)setStyleDeclarations:(NSString *)declarations
{
  NSError *err = nil;
  if (![self setStyleDeclarations: declarations error: &err])
    [NSException raise: NSInvalidArgumentException
                format: @"Trellis: bad style \"%@\": %@", declarations, [err localizedDescription]];
}

/* ---- Children ---- */

- (BOOL)addSubview:(NSView *)view style:(NSString *)declarations error:(NSError **)error
{
  [self addSubview: view];   /* attaches with the default style */
  if ([declarations length] == 0) return YES;
  return [self setStyleDeclarations: declarations forSubview: view error: error];
}

- (void)addSubview:(NSView *)view style:(NSString *)declarations
{
  _pendingDeclarations = declarations;
  [self addSubview: view];
  _pendingDeclarations = nil;
}

void TRViewTreeChangedAt(NSView *v);   /* TRLoader.m: the id index */
void TRSourceLeavesNode(NSView *v, TRNode *n);   /* TRLoader.m: the markup a view is from */
void TRSourceJoinsNode(NSView *v, TRNode *n);
- (void)didAddSubview:(NSView *)view
{
  TRViewTreeChangedAt(self);
  [super didAddSubview: view];
  if ([view conformsToProtocol: @protocol(TRUnmanagedSubview)]) return;   /* a veil, a transition's overlay: not laid out */
  if ([self nodeForSubview: view] == nil)
    [self attachSubview: view declarations: _pendingDeclarations];
}

- (void)willRemoveSubview:(NSView *)view
{
  TRViewTreeChangedAt(self);
  if ([view conformsToProtocol: @protocol(TRUnmanagedSubview)])
    {
      /* Never laid out, so nothing to lay out again: an opacity that got
         to 1 on its way took its veil off, and the layout for that cut
         short what else was moving. */
      [super willRemoveSubview: view];
      return;
    }
  /* A keyed child leaving: a newcomer with its data-key, in the next
     frame pass, moves from here (an app rebuilding its children). */
  NSString *key = [view tr_dataValueForName: @"key"];
  if (key && ![view isHidden] && [_placed containsObject: view])
    {
      if (_departedKeyedFrames == nil) _departedKeyedFrames = [NSMutableDictionary dictionary];
      _departedKeyedFrames[key] = [NSValue valueWithRect: [view frame]];
    }
  TRNode *n = [self nodeForSubview: view];
  if (n != nil && ![view isKindOfClass: [TRBoxView class]]) TRSourceLeavesNode(view, n);
  if (n != nil && n != _exchangeNode) [_node removeChild: n];
  [_signatures removeObjectForKey: view];
  TRTextMeasureCache *tc = [_textCaches objectForKey: view];
  if (tc != nil) { tc->_view = nil; [_textCaches removeObjectForKey: view]; }
  [super willRemoveSubview: view];
  [self scheduleLayout];
}

static NSInteger TRBoxOrder(id a, id b, void *order)
{
  /* Places from 1; 0: not in the order, after all that are. */
  NSUInteger i = (NSUInteger)NSMapGet((__bridge NSMapTable *)order, (__bridge void *)a) - 1;
  NSUInteger j = (NSUInteger)NSMapGet((__bridge NSMapTable *)order, (__bridge void *)b) - 1;
  return i < j ? NSOrderedAscending : (i > j ? NSOrderedDescending : NSOrderedSame);
}

/* The same subviews in another order, none of them taken out (each keeps
   the keyboard, its typed text and its node). */
- (void)tr_orderSubviews:(NSArray<NSView *> *)order
{
  NSMapTable *places = NSCreateMapTable(NSNonOwnedPointerMapKeyCallBacks, NSIntegerMapValueCallBacks, [order count]);
  NSUInteger at = 0;
  for (NSView *v in order) NSMapInsert(places, (__bridge void *)v, (void *)++at);
  [self sortSubviewsUsingFunction: TRBoxOrder context: (__bridge void *)places];
  /* The nodes likewise, in one go: those of no view in the order after. */
  NSMutableArray *nodes = [NSMutableArray array], *others = [NSMutableArray array];
  for (NSUInteger i = 0; i < at; i++) [nodes addObject: [NSNull null]];
  for (TRNode *n in _node.children)
    {
      NSUInteger place = (NSUInteger)NSMapGet(places, (__bridge void *)n.context);
      if (place) nodes[place - 1] = n;
      else [others addObject: n];
    }
  [nodes removeObjectIdenticalTo: [NSNull null]];
  [nodes addObjectsFromArray: others];
  [_node tr_orderChildren: nodes];
  [self setNeedsDisplay: YES];
  [self scheduleLayout];
}

/* Puts `view` where `old` is, on old's node: its place, style, conditions
   and hidden state stay (replaceBox's keep="yes"). Neither may be a
   TRBoxView, whose node is its own. */
- (BOOL)tr_exchangeSubview:(NSView *)old withView:(NSView *)view
{
  TRNode *n = [self nodeForSubview: old];
  if (n == nil || view == nil || view == old
      || [old isKindOfClass: [TRBoxView class]] || [view isKindOfClass: [TRBoxView class]])
    return NO;
  if ([view superview] != nil) [view removeFromSuperview];
  [view setFrame: [old frame]];
  _exchangeNode = n;
  [old removeFromSuperview];
  [self addSubview: view];
  _exchangeNode = nil;
  [n markDirty];
  [self scheduleLayout];
  return YES;
}

- (void)attachSubview:(NSView *)view declarations:(NSString *)declarations
{
  TRNode *n;
  TRNode *reuse = _exchangeNode;
  _exchangeNode = nil;
  if ([view isKindOfClass: [TRBoxView class]])
    {
      n = [(TRBoxView *)view node];
      /* It was a root until now: its own pending layout is the new root's
         job (which schedules one for the added subview anyway). */
      [(TRBoxView *)view cancelScheduledLayout];
    }
  else if ([view isKindOfClass: [NSScrollView class]])
    {
      /* A scroll view has no intrinsic size, so it gets no measure block:
         it lays out as an empty box, sized by its style. (A measured node
         is rounded to the pixel grid as text is, floor/ceil, which can
         overlap a neighbour by a pixel.) */
      n = reuse ?: [TRNode node];
      n.measureBlock = nil;
      n.baselineBlock = nil;
      n.context = view;
    }
  else
    {
      n = reuse ?: [TRNode node];
      n.context = view;
      /* A split is measured by its panes but isn't text: on the grid as a
         box (aimanager-next: a pixel over the next item's border). */
      /* A label's width is rounded up so its last word isn't cut off. A
         field with a bezel fills its row instead: rounded up, it stuck out
         by up to a pixel and lost its right edge (Vault, 1.5x). */
      n.roundsAsBox = [view isKindOfClass: [TRSplitView class]]
        || ([view isKindOfClass: [NSTextField class]] && [(NSTextField *)view isBezeled]);
      /* Cell-based controls measure through a per-leaf cache, so live
         resize mostly does no text measuring (TRTextMeasureCache). The
         cache holds the view: measuring runs many times a pass, and a
         weak load each time showed in profiles. */
      TRTextMeasureCache *cache = [TRTextMeasureCache new];
      cache->_view = view;
      /* Width-dependent views (TRSizeForWidth) are never memoized. */
      cache->_cellBased = ![view respondsToSelector: @selector(trellisSizeForWidth:)]
                          && [view isKindOfClass: [NSControl class]];
      if (_textCaches == nil) _textCaches = [NSMapTable weakToStrongObjectsMapTable];
      [_textCaches setObject: cache forKey: view];
      __unsafe_unretained TRNode *un = n;   /* the node owns this block */
      n.measureBlock = ^TRSize(TRSize avail, TRMeasureMode wm, TRMeasureMode hm) {
        NSView *v = cache->_view;
        TRStyle *st = un.style;
        if (cache->_textStyle != nil && st != cache->_textStyle)
          {
            TRApplyTextStyle(v, st.otherDeclarations);
            cache->_textStyle = st;
          }
        NSCell *cell = cache->_cellBased ? [(NSControl *)v cell] : nil;
        if (cell == nil) return TRMeasureView(v, avail, wm, hm);
        TRSize sz = [cache sizeOfCell: cell available: avail widthMode: wm];
        /* -tr-max-lines: N (since 0.14): a wrapping label shows N lines
           at most; the rest is clipped (a card's title, aimanager-next). */
        NSString *ml = st.otherDeclarations[@"-tr-max-lines"];
        if (ml != nil && [cell wraps] && [ml integerValue] >= 1)
          {
            /* N lines as this cell lays them out, insets included: a plain
               cell like it holding N short lines, measured the same way. */
            NSTextFieldCell *probe = [[NSTextFieldCell alloc] initTextCell: @""];
            [probe setFont: [cell font]];
            [probe setWraps: YES];
            [probe setBezeled: [cell isBezeled]];
            [probe setBordered: [cell isBordered]];
            NSMutableArray *lines = [NSMutableArray array];
            for (NSInteger i = 0; i < MIN([ml integerValue], 50); i++) [lines addObject: @"Xg"];
            [probe setStringValue: [lines componentsJoinedByString: @"\n"]];
            CGFloat cap = ceil([probe cellSize].height);
            if (sz.height > cap) sz.height = cap;
          }
        return sz;
      };
      n.baselineBlock = ^TRFloat(TRSize size) {
        return TRBaselineOfView(cache->_view, size);
      };
    }
  if ([view respondsToSelector: @selector(identifier)])
    {
      NSString *ident = [(id)view identifier];
      if ([ident length]) n.identifier = ident;
    }
  if (reuse == nil) [_node addChild: n];
  if (![view isKindOfClass: [TRBoxView class]]) TRSourceJoinsNode(view, n);
  if (declarations) [self setStyleDeclarations: declarations forSubview: view];
  else if (reuse == nil && [view isKindOfClass: [NSControl class]]
           && [TRMarkupDocument builtinCustomProperties][@"--tr-font-family"] != nil)
    TRApplyTextStyle(view, @{});   /* the pack's --tr-font-family */
  /* A toggle's on-state style lives on its node here. */
  if ([view isKindOfClass: [TRToggleButton class]]) [(TRToggleButton *)view tr_attachedToBox: self node: n];
  [self scheduleLayout];
}

- (TRNode *)nodeForSubview:(NSView *)view
{
  return view ? [_node tr_childWithContext: view near: &_nodeAt] : nil;
}

- (void)setHidden:(BOOL)hidden forSubview:(NSView *)view
{
  TRNode *n = [self nodeForSubview: view];
  if (n == nil || n.hidden == hidden) return;
  n.hidden = hidden;
  [self scheduleLayout];
}

- (BOOL)isSubviewHidden:(NSView *)view
{
  TRNode *n = [self nodeForSubview: view];
  return n != nil && (n.hidden || n.style.display == TRDisplayNone);
}

- (BOOL)setStyleDeclarations:(NSString *)declarations forSubview:(NSView *)view error:(NSError **)error
{
  declarations = TRResolveCodeVars(declarations);
  TRNode *n = [self nodeForSubview: view];
  if (n == nil)
    {
      if (error) *error = [NSError errorWithDomain: TRStyleErrorDomain code: TRStyleErrorNotASubview
                                          userInfo: @{NSLocalizedDescriptionKey: @"not a subview of this box"}];
      return NO;
    }
  NSString *before = [self layoutPending] ? nil : TRLayoutText(n.style);
  BOOL ok = TRNodeApplyDeclarations(n, declarations, error);
  TRApplyTextStyle(view, n.style.otherDeclarations);
  TRNoteTextStyle(self, view, n.style);
  TRSyncScrollMeasure(n, view);
  if ([view isKindOfClass: [TRBoxView class]]) [(TRBoxView *)view trellisStyleDidChange];
  if (before == nil || TRNodeVaries(n) || TRMoves(n.style) || ![TRLayoutText(n.style) isEqualToString: before])
    {
      [_signatures removeObjectForKey: view];
      [self scheduleLayout];
    }
  return ok;
}

/* A subview's whole style from an already parsed one (TRLoader's compiled
   template styles): what -setStyleDeclarations:forSubview: does, without
   parsing. The node keeps a copy. */
static void TRNoteTextStyle(TRBoxView *box, NSView *view, TRStyle *st)
{
  TRTextMeasureCache *tc = [box->_textCaches objectForKey: view];
  if (tc) tc->_textStyle = st;
}

/* A <scroll> with auto height and a max-height is as tall as its content,
   clamped by min-height and max-height, as in CSS (a chat box that grows a
   line at a time, then scrolls). Any other scroll has no intrinsic size:
   it lays out as an empty box, sized by its style. */
static void TRSyncScrollMeasure(TRNode *n, NSView *view)
{
  if (![view isKindOfClass: [TRScrollBox class]]) return;
  TRStyle *st = n.style;
  BOOL fit = st.height.unit == TRUnitAuto
             && st.maxHeight.unit != TRUnitUndefined && st.maxHeight.unit != TRUnitAuto;
  if (fit == (n.measureBlock != nil)) return;
  if (!fit)
    {
      n.measureBlock = nil;
      return;
    }
  __weak TRScrollBox *weakScroll = (TRScrollBox *)view;
  n.measureBlock = ^TRSize(TRSize avail, TRMeasureMode wm, TRMeasureMode hm) {
    TRScrollBox *sv = weakScroll;
    if (sv == nil) return TRSizeMake(0, 0);
    return [sv tr_contentSizeForWidth: wm == TRMeasureModeUndefined ? TRUndefined : avail.width];
  };
}

- (void)trellisSetParsedStyle:(TRStyle *)style forSubview:(NSView *)view
{
  TRNode *n = [self nodeForSubview: view];
  if (n == nil) return;
  /* As in -setStyleDeclarations:forSubview:, a look that only paints
     differently (a row selected: its colours) needs no layout. */
  NSString *before = [self layoutPending] ? nil : TRLayoutText(n.style);
  if (before == nil) n.style = style;
  else if (!TRSetStyleKeepingMatches(n, style)) before = nil;
  TRApplyTextStyle(view, n.style.otherDeclarations);
  TRNoteTextStyle(self, view, n.style);
  TRSyncScrollMeasure(n, view);
  if ([view isKindOfClass: [TRBoxView class]]) [(TRBoxView *)view trellisStyleDidChange];
  if (before != nil && [TRLayoutText(n.style) isEqualToString: before]) return;
  [_signatures removeObjectForKey: view];
  [self scheduleLayout];
}

- (void)setStyleDeclarations:(NSString *)declarations forSubview:(NSView *)view
{
  if ([self nodeForSubview: view] == nil) return;
  NSError *err = nil;
  if (![self setStyleDeclarations: declarations forSubview: view error: &err])
    [NSException raise: NSInvalidArgumentException
                format: @"Trellis: bad style \"%@\" for %@: %@", declarations, view,
                        [err localizedDescription]];
}

- (BOOL)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                      error:(NSError **)error
{
  BOOL ok = [_node addConditionalStyle: TRResolveCodeVars(declarations) when: condition error: error];
  [self scheduleLayout];
  return ok;
}

- (BOOL)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                 forSubview:(NSView *)view error:(NSError **)error
{
  TRNode *n = [self nodeForSubview: view];
  if (n == nil)
    {
      if (error) *error = [NSError errorWithDomain: TRStyleErrorDomain code: TRStyleErrorNotASubview
                                          userInfo: @{NSLocalizedDescriptionKey: @"not a subview of this box"}];
      return NO;
    }
  BOOL ok = [n addConditionalStyle: TRResolveCodeVars(declarations) when: condition error: error];
  [self scheduleLayout];
  return ok;
}

- (void)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
{
  NSError *err = nil;
  if (![self addConditionalStyle: declarations when: condition error: &err])
    [NSException raise: NSInvalidArgumentException format: @"Trellis: %@", [err localizedDescription]];
}

- (void)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                 forSubview:(NSView *)view
{
  NSError *err = nil;
  if (![self addConditionalStyle: declarations when: condition forSubview: view error: &err])
    [NSException raise: NSInvalidArgumentException format: @"Trellis: %@", [err localizedDescription]];
}

- (void)invalidateSubview:(NSView *)view
{
  [[self nodeForSubview: view] markDirty];
  [_signatures removeObjectForKey: view];
  /* The leaf's measure cache too: it keys on value and font only, so a
     change it can't see (an image position, a bezel) measured as before. */
  [(TRTextMeasureCache *)[_textCaches objectForKey: view] invalidate];
  [self scheduleLayout];
}

/* ---- Layout ---- */

- (BOOL)isNestedBox
{
  NSView *sv = [self superview];
  return [sv isKindOfClass: [TRBoxView class]] && _node.parent == [(TRBoxView *)sv node];
}

/* The view inside box that has keyboard focus (a text field while its
   field editor is active), or nil. */
static NSView *TRFocusedViewIn(NSView *box)
{
  id fr = [[box window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]
      && [[(NSText *)fr delegate] isKindOfClass: [NSView class]])
    fr = [(NSText *)fr delegate];
  if (![fr isKindOfClass: [NSView class]] || fr == box || ![fr isDescendantOf: box]) return nil;
  return fr;
}

/* The keyboard back to a view that lost it by being hidden, now that it
   shows, with the selection its field had. Only while nothing else has
   taken it: the window has it, as it did when nothing else could. */
- (void)tr_restoreHiddenFocus
{
  NSView *v = _hiddenFocus->view;
  NSWindow *w = [self window];
  if (v != nil && [v window] == w && [v isDescendantOf: self] && [v isHiddenOrHasHiddenAncestor]) return;
  NSRange sel = _hiddenFocus->selection;
  _hiddenFocus = nil;
  if (v == nil || w == nil || [v window] != w || ![v isDescendantOf: self]) return;
  if ([w firstResponder] != nil && [w firstResponder] != w) return;
  if (![v acceptsFirstResponder] || ![w makeFirstResponder: v]) return;
  if (sel.location == NSNotFound || ![v respondsToSelector: @selector(currentEditor)]) return;
  NSText *ed = [(NSControl *)v currentEditor];
  if (ed != nil && NSMaxRange(sel) <= [[ed string] length]) [ed setSelectedRange: sel];
}

- (TRBoxView *)rootBox
{
  TRBoxView *b = self;
  while ([b isNestedBox]) b = (TRBoxView *)[b superview];
  return b;
}

- (void)scheduleLayout
{
  if (_tearingDown) return;
  TRCheckMainThread("a Trellis change");
  TRBoxView *root = [self rootBox];
  if (root != self) { [root scheduleLayout]; return; }
  _keyLoopDirty = YES;
  if (_layoutScheduled) return;
  _layoutScheduled = YES;
  if (TRIsScrollContentBox(self))
    {
      NSScrollView *sv = [self enclosingScrollView];
      NSView *outer = [sv superview];
      if ([outer isKindOfClass: [TRBoxView class]] && [(TRBoxView *)outer nodeForSubview: sv] != nil)
        {
          [[(TRBoxView *)outer nodeForSubview: sv] markDirty];
          /* The outer root says it needs a layout (-layoutTrellisIfNeeded,
             needsTrellisLayout); whichever layout runs first does both. */
          [(TRBoxView *)outer scheduleLayout];
        }
    }
  if (_trigger == nil)
    {
      _trigger = [TRLayoutTrigger new];
      _trigger->box = self;
    }
  double since = TRMonotonicNow() - _lastLayoutTime;
  if (TRCoalesceOn() && _lastLayoutTime > 0 && since >= 0 && since < TRFrameInterval && [self window] != nil)
    {
      /* A burst: lay out at this frame's deadline, once. */
      _layoutDeferred = YES;
      if (_deferTimer == nil)
        _deferTimer = TRRearmTimerMake(_trigger, @selector(timerFired:), TRLayoutRunLoopModes());
      [_deferTimer fireAfter: TRFrameInterval - since];
      return;
    }
  [[NSRunLoop currentRunLoop] performSelector: @selector(fire)
                                       target: _trigger
                                     argument: nil
                                        order: TRLayoutPerformOrder
                                        modes: TRLayoutRunLoopModes()];
}

/* Takes a scheduled layout's performer off the run loop (next turn or
   frame deadline). */
static void TRCancelTrigger(TRBoxView *b, id trigger)
{
  [b->_deferTimer stop];
  if (trigger == nil) return;
  [[NSRunLoop currentRunLoop] cancelPerformSelectorsWithTarget: trigger];
  [NSObject cancelPreviousPerformRequestsWithTarget: trigger];
}

+ (BOOL)coalescesLayoutToFrames { return TRCoalesceOn(); }
+ (void)setCoalescesLayoutToFrames:(BOOL)flag { gTRCoalesce = flag ? 1 : 0; }

- (void)cancelScheduledLayout
{
  if (!_layoutScheduled) return;
  _layoutScheduled = NO;
  _layoutDeferred = NO;
  TRCancelTrigger(self, _trigger);
  /* Rects held for the deferred layout go back to normal invalidation. */
  NSArray *held = _heldDirty;
  _heldDirty = nil;
  for (NSValue *v in held) [super setNeedsDisplayInRect: [v rectValue]];
}

- (void)runScheduledLayout
{
  if (!_layoutScheduled) return;
  _layoutScheduled = NO;
  /* Scheduled while this box was a root, and it has since been nested:
     the root lays the tree out (a stale layout here used to run the whole
     tree again, once for every box built before it was added). */
  TRBoxView *root = [self rootBox];
  if (root != self) { [root scheduleLayout]; return; }
  /* Content and style changes animate (if the style asks); resizes don't. */
  _animateNextLayout = YES;
  [self layoutTrellis];
}

/* A leaf's text became empty: what was kept of the last one, to see
   changes by and to measure with, goes now. The next layout, which a
   closed dialog never gets, would drop it otherwise. */
- (void)tr_forgetTextOf:(NSView *)view
{
  TRLeafFingerprint *fp = [_signatures objectForKey: view];
  if (fp != nil) { fp->known = NO; fp->value = nil; fp->title = nil; }
  [(TRTextMeasureCache *)[_textCaches objectForKey: view] invalidate];
}

/* Remeasure leaves whose content changed since the last layout. */
- (void)refreshSignatures
{
  for (TRNode *c in _node.children)
    {
      NSView *v = c.context;
      if ([v isKindOfClass: [TRBoxView class]])
        {
          [(TRBoxView *)v refreshSignatures];
          continue;
        }
      if (v == nil) continue;
      TRLeafFingerprint *fp = [_signatures objectForKey: v];
      if (fp == nil)
        {
          fp = [TRLeafFingerprint new];
          if (_signatures == nil) _signatures = [NSMapTable weakToStrongObjectsMapTable];
          [_signatures setObject: fp forKey: v];
        }
      if (TRFingerprintUpdate(fp, v))
        {
          /* New text through -setStringValue: drops a line height. */
          if (TRLineHeightLost(v) && TRApplyLineHeight((NSControl *)v)) TRFingerprintUpdate(fp, v);
          [c markDirty];
          [[_textCaches objectForKey: v] invalidate];
        }
    }
}

/* The direction a root box lays out with: that of the node holding it in
   the nearest enclosing box (a box in a split pane or a scroll view starts
   its own layout tree but keeps the outer direction), else the app's
   (right-to-left in an rtl localization on Cocoa), else ltr. A box's own
   direction property still wins. */
- (TRDirection)inheritedLayoutDirection
{
  NSView *c = self;
  for (NSView *p = [self superview]; p != nil; c = p, p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]])
      {
        TRNode *n = [(TRBoxView *)p nodeForSubview: c] ?: [(TRBoxView *)p node];
        if (n.layoutDirection != TRDirectionInherit) return n.layoutDirection;
        break;
      }
  /* Cocoa only; GNUstep's NSApplication has no layout direction. 1 is
     NSUserInterfaceLayoutDirectionRightToLeft. */
  SEL uild = NSSelectorFromString(@"userInterfaceLayoutDirection");
  if ([NSApp respondsToSelector: uild])
    {
      NSInteger (*get)(id, SEL) = (NSInteger (*)(id, SEL))[NSApp methodForSelector: uild];
      if (get(NSApp, uild) == 1) return TRDirectionRTL;
    }
  return TRDirectionLTR;
}

- (CGFloat)heightForWidth:(CGFloat)width
{
  [self refreshSignatures];
  [self tr_layoutInSize: TRSizeMake(width, NAN) direction: [self inheritedLayoutDirection]];
  CGFloat h = _node.layoutFrame.height;
  NSSize sz = [self bounds].size;
  [self tr_layoutInSize: TRSizeMake(sz.width, sz.height) direction: [self inheritedLayoutDirection]];
  return h;
}

- (CGFloat)tr_widthForHeight:(CGFloat)height
{
  [self refreshSignatures];
  [self tr_layoutInSize: TRSizeMake(NAN, height) direction: [self inheritedLayoutDirection]];
  CGFloat w = _node.layoutFrame.width;
  /* aspect-ratio: the height it's given counts as its own, which a root's
     available height doesn't. */
  TRStyle *st = _node.style;
  if (!isnan(st.aspectRatio) && st.width.unit == TRUnitAuto && st.height.unit == TRUnitAuto)
    {
      CGFloat across = 0, down = 0;   /* what the ratio leaves out */
      if (st.boxSizing == TRBoxSizingContentBox)
        {
          across = [_node layoutPaddingForEdge: TREdgeLeft] + [_node layoutPaddingForEdge: TREdgeRight]
                   + [_node layoutBorderForEdge: TREdgeLeft] + [_node layoutBorderForEdge: TREdgeRight];
          down = [_node layoutPaddingForEdge: TREdgeTop] + [_node layoutPaddingForEdge: TREdgeBottom]
                 + [_node layoutBorderForEdge: TREdgeTop] + [_node layoutBorderForEdge: TREdgeBottom];
        }
      w = MAX(0, height - down) * st.aspectRatio;
      if (st.maxWidth.unit == TRUnitPoint) w = MIN(w, st.maxWidth.value);
      if (st.minWidth.unit == TRUnitPoint) w = MAX(w, st.minWidth.value);
      w += across;
    }
  NSSize sz = [self bounds].size;
  [self tr_layoutInSize: TRSizeMake(sz.width, sz.height) direction: [self inheritedLayoutDirection]];
  return w;
}

- (void)layoutTrellis
{
  TRBoxView *root = [self rootBox];
  if (root != self) { [root layoutTrellis]; return; }
  /* The content of a <scroll>: its height comes from its content, which
     the scroll view sets (-layoutContent) before laying it out. A layout
     the content box runs itself (rows added after loading) goes through
     there too, or rows past the old height are cut off and can't be
     scrolled to (found by Mail AI). */
  NSScrollView *sv = [self enclosingScrollView];
  if ([sv isKindOfClass: [TRScrollBox class]] && [(TRScrollBox *)sv contentBox] == self
      && ![(TRScrollBox *)sv trellisLayingOutContent])
    {
      [(TRScrollBox *)sv trellisLayoutContentForBox];
      return;
    }
  TRCheckMainThread("-layoutTrellis");
  TRTakePendingBindings();
  TR_TRACE_BEGIN("Layout", trace);
  /* A layout inside this one (a scroll's content) keeps its own list. */
  NSMutableArray *outerShadows = gTRShadowsPlaced, *shadows = [NSMutableArray array];
  gTRShadowsPlaced = shadows;
  gTRLayoutDepth++;
  @try { [self layoutRoot]; }
  @finally { gTRLayoutDepth--; gTRShadowsPlaced = outerShadows; }
  for (TRBoxView *k in shadows) TRNoteShadowSpill(k);
  TR_TRACE_END("Layout", trace);
}

- (void)layoutRoot
{
  /* A layout that ends a deferral keeps holding invalidated rects while
     it moves views, then draws everything held, rect by rect. */
  BOOL holding = _layoutDeferred;
  TRCancelTrigger(self, _trigger);
  if (gTRLayingOutRoot != nil) [self layoutRootBody];
  else
    {
      gTRLayingOutRoot = self;
      @try { [self layoutRootBody]; }
      @finally { gTRLayingOutRoot = nil; }
    }
#ifdef GNUSTEP
  TRFocusRingFollow(self);
#endif
  if (holding)
    {
      _layoutDeferred = NO;
      [self drawHeldDirtyRects];
    }
}

- (void)layoutRootBody
{
  _layoutScheduled = NO;
  _lastLayoutTime = TRMonotonicNow();
  /* A <scroll>'s content is a root of its own, laid out from inside the
     layout of the one around it: it animates when that one does. */
  NSMutableArray *around = gTRCollecting;
  TRGivenMotion *run = gTRGiven != nil && gTRGiven->top == TRTopRoot(self) ? gTRGiven : nil;
  _given = run ? run->item : nil;
  BOOL animate = (_animateNextLayout || around != nil || run != nil) && ![[self class] reducesMotion] && [self window] != nil
                 && ![self inLiveResize];
  _animateNextLayout = NO;
  double stateTransition = animate && _stateTransition > 0 ? _stateTransition : -1;
  _stateTransition = 0;
  BOOL jump = _jumpNext;
  _jumpNext = NO;
  [self refreshSignatures];
  /* A window sized by its content (a shown <dialog>) gets to fit it
     first: content that grew or shrank resizes the window, and this
     layout fills the new size (aimanager-next's sharing dialog). */
  NSWindow *fw = [self window];
  if ([fw contentView] == self && [fw respondsToSelector: @selector(trellisFitContentBox:)])
    [(id<TRContentSizedWindow>)fw trellisFitContentBox: self];
  else if (_sizesWindowHeight && !_fittingWindow) [self tr_fitWindowHeight];
  NSSize sz = [self bounds].size;
  [self tr_layoutInSize: TRSizeMake(sz.width, sz.height) direction: [self inheritedLayoutDirection]];
  /* CSS transitions: what changed in each style since the last layout. */
  _glide = animate && _given && _given->duration + _given->delay > 0 ? _given : nil;
  _glideViews = nil;
  if (gTRTransitionsSeen)
    {
      NSTimeInterval clock = TRAnimationNow();
      /* In any layout, an app's own included; only a glide has to know
         that it isn't a resize. */
      BOOL may = !jump && _onScreen && [self window] != nil && ![[self class] reducesMotion];
      [self tr_settle: self node: _node holder: self animate: may shown: YES appears: NO clock: clock];
      BOOL seen = [self window] != nil;
      [self tr_animate: self node: _node shown: seen clock: clock];
      [self tr_settleChildren: may appear: NO visible: seen root: self clock: clock];
    }
  _onScreen = [self window] != nil;
  /* A running animation ends where it was heading before the new frames
     go in; an animated layout then starts from the views' current frames. */
  NSMutableDictionary *current = nil;
  double turnedPart = 1;
  /* What was moving, to go on if this layout moves nothing. */
  NSMutableArray<TRFrameAnimation *> *going = _animations;
  NSTimeInterval goingStart = _animationStart;
  BOOL goingGiven = _givenGlide;
  NSMapTable *began = _glideFrom, *heading = nil;   /* where a glide this one takes over from began, and was going */
  if (_animations != nil)
    {
      double k = _animationDuration > 0 ? TREase((TRAnimationNow() - _animationStart) / _animationDuration, _animationEasing) : 1;
      turnedPart = MAX(0, MIN(1, fabs(k * _glidePart + (1 - _glidePart))));
      if (animate)
        {
          current = [NSMutableDictionary dictionary];
          if (_glideFrom) heading = [NSMapTable weakToStrongObjectsMapTable];
          for (TRFrameAnimation *a in _animations)
            {
              NSView *v = a->view;
              if (v == nil) continue;
              current[[NSValue valueWithNonretainedObject: v]] = [NSValue valueWithRect: [v frame]];
              if (_glideFrom) [heading setObject: [NSValue valueWithRect: a->to] forKey: v];
            }
        }
      [self finishLayoutAnimation];
    }
  NSMutableArray *collected = nil;
  _collectedDuration = 0;
  _collectedEasing = 0;
  if (animate)
    {
      collected = [NSMutableArray array];
    }
  /* Focus inside a view this layout hides moves to the next view in the
     loop as it stood before (or to the window when none is left). */
  NSView *focused = TRFocusedViewIn(self);
  NSMutableArray *focusChain = nil;
  NSRange selection = NSMakeRange(NSNotFound, 0);   /* its field editor's */
  if (focused != nil)
    {
      id ed = [[self window] firstResponder];
      if (ed != focused) selection = [(NSText *)ed selectedRange];
      focusChain = [NSMutableArray array];
      NSView *v = [focused nextKeyView];
      for (int i = 0; v != nil && v != focused && i < 256; i++, v = [v nextKeyView])
        [focusChain addObject: v];
    }
  {
    TR_TRACE_BEGIN("Apply", applyTrace);
    gTRCollecting = collected;
    @try { [self applyFramesInheriting: stateTransition easing: 0]; }
    @finally { gTRCollecting = around; }
    TR_TRACE_END("Apply", applyTrace);
  }
  if (going != nil && [self window] != nil && [collected count] == 0)
    {
      BOOL same = YES;
      NSMutableArray *left = [NSMutableArray array];
      for (TRFrameAnimation *a in going)
        {
          NSView *v = a->view;
          if (v == nil || [v window] != [self window]) continue;   /* it left */
          if ([v isHidden] || !NSEqualRects([v frame], a->to)) { same = NO; break; }
          [left addObject: a];
        }
      if (same && [left count])
        {
          _animations = left;
          _animationStart = goingStart;
          _givenGlide = goingGiven;
          _glideFrom = began;
          [self tr_stepFramesAt: TRAnimationNow()];
          [self tr_startAnimationTimer];
        }
    }
  if ([collected count])
    {
      double duration;
      int easing;
      for (TRFrameAnimation *a in collected)
        {
          NSValue *cur = current[[NSValue valueWithNonretainedObject: a->view]];
          NSView *av = a->view;
          NSValue *way = av ? [heading objectForKey: av] : nil;
          a->came = way ? [way rectValue] : a->from;
          if (cur) a->from = [cur rectValue];
        }
      /* The longest duration among the moving views' boxes. */
      duration = _collectedDuration;
      easing = _collectedEasing;
      double delay = 0;
      _glidePart = 1;
      if (_glide)
        {
          /* `transition` on a width, a margin...: its own time and curve,
             for all that moves with it. Turned back halfway, it takes as
             much of its time as it had come of the way. */
          BOOL turned = began != nil;
          for (TRFrameAnimation *a in collected)
            {
              NSValue *was = a->view ? [began objectForKey: a->view] : nil;
              if (was == nil || !NSEqualRects([was rectValue], a->to)) { turned = NO; break; }
            }
          if (_glide->timing.spring != 0) turned = NO;   /* all of its time, always */
          if (turned) _glidePart = turnedPart;
          duration = _glide->duration * _glidePart;
          delay = _glide->delay < 0 ? _glide->delay * _glidePart : _glide->delay;
          easing = TREasingOf(_glide->timing);
          _glideFrom = [NSMapTable weakToStrongObjectsMapTable];
          for (TRFrameAnimation *a in collected)
            if (a->view) [_glideFrom setObject: [NSValue valueWithRect: turned ? a->came : a->from] forKey: a->view];
        }
      _animations = collected;
      _givenGlide = _given != nil && _glide != nil;
      _animationDuration = duration;
      _animationEasing = easing;
      _animationStart = TRAnimationNow() + delay;
      for (TRFrameAnimation *a in collected)
        {
          NSView *v = a->view;
          if (v) [v setFrame: a->from];
        }
      [self tr_startAnimationTimer];
    }
  _glide = nil;
  _glideViews = nil;
  if (gTRLayoutActions) TRLayoutActionPlaced(self, [self frame]);   /* the outermost, or a pane */
  if (gTRToolTips) TRToolTipPlaced(self);
  [self tr_syncTurned];
  if (_motions)
    {
      [self tr_stepPaintAt: TRAnimationNow() everything: YES];
      if ([self tr_paintMovesAt: TRAnimationNow()]) [self tr_startAnimationTimer];
      else if (_animations == nil) [_animationTimer stop];
    }
  _given = nil;
  if (run == nil) [self tr_checkGiven: NO];
  else if ([self tr_movesGiven])
    {
      _givenRun = run;
      [run->moving addObject: self];
    }
  if (gTRFocusWanted) TRFocusSoon([self window]);   /* what's waited for may be here now */
  /* Every rebuild walks the whole window. Scrolled content and panes that
     changed in the same layout each asked for one (Mail: four for one
     step down its list); inside another root's layout, that root does it
     for all of them, at its end. */
  if (gTRLayingOutRoot == self) gTRLayingOutRoot = nil;
  if (_keyLoopDirty)
    {
      _keyLoopDirty = NO;
      /* From inside a layout: a layout this one scheduled (a split pane
         that came or went) runs here once, but one scheduled during that
         nested layout waits for the run loop, instead of recursing until
         the stack overflows (adwaita and fun-themes, the pack gallery's
         sidebar-list-detail). */
      TRBoxView *outer = gTRLayingOutRoot;
      BOOL outerRebuilds = outer != nil && _managesKeyViewLoop && outer->_managesKeyViewLoop
        && [self window] != nil && [self window] == [outer window] && [self isDescendantOf: outer];
      gTRKeyLoopInLayout++;
      if (!outerRebuilds) [self recalculateTrellisKeyViewLoop];
      else
        {
          outer->_keyLoopDirty = YES;
          if (gTRKeyLoopInLayout <= 1) [self layoutTrellisIfNeeded];   /* as the rebuild does first */
        }
      gTRKeyLoopInLayout--;
      [self tr_syncDefaultButton];   /* a Return button shown, hidden or swapped */
    }
#ifdef GNUSTEP
  else if (_returnDocument && TRReturnOnlyInside(self) != _returnWasInside)
    {
      [self tr_syncDefaultButton];   /* it came to fill its window, or no longer does */
    }
#endif
  /* GNUstep moves focus itself when a view holding it is hidden (to the
     next valid key view); AppKit leaves it on the hidden view. */
  NSView *now = TRFocusedViewIn(self);
  if (focused != nil && [focused isHiddenOrHasHiddenAncestor]
      && (now == nil || [now isHiddenOrHasHiddenAncestor]))
    {
      NSView *target = nil;
      for (NSView *v in focusChain)
        if ([v isDescendantOf: self] && ![v isHiddenOrHasHiddenAncestor] && [v canBecomeKeyView])
          { target = v; break; }
      [[self window] makeFirstResponder: target];
    }
  if (focused != nil && [focused isHiddenOrHasHiddenAncestor])
    {
      _hiddenFocus = [TRHiddenFocus new];
      _hiddenFocus->view = focused;
      _hiddenFocus->selection = selection;
    }
  else if (_hiddenFocus != nil) [self tr_restoreHiddenFocus];
}

/* ---- Keyboard focus order ---- */

- (BOOL)managesKeyViewLoop { return _managesKeyViewLoop; }
- (void)setManagesKeyViewLoop:(BOOL)yn
{
  _managesKeyViewLoop = yn;
  if (!yn)
    {
      /* Hand the chain back: unlink what Trellis linked; the app links
         its own views now. */
      for (TRWeakView *w in _keyLoopViews)
        {
          NSView *v = w->view;
          if (v != nil) [v setNextKeyView: nil];
        }
      _keyLoopViews = nil;
      _firstKeyView = nil;
      _lastKeyView = nil;
#ifdef GNUSTEP
      [_keyLoopSentinel setNextKeyView: nil];
      _keyLoopSentinel = nil;
#endif
    }
}
- (NSView *)firstKeyView { return _firstKeyView; }

/* Focusable views under v in document order (a TRBoxView's subviews in
   node order, a scroller's document view, other containers' subviews). */
/* A text field that only shows text, or an image that isn't editable:
   never in the key-view loop, and left alone by TRSetEnabled. */
static BOOL TRIsLabelField(NSView *v)
{
  if ([v isKindOfClass: [NSImageView class]]) return ![(NSImageView *)v isEditable];
  return [v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v isEditable]
         && ![(NSTextField *)v isSelectable];
}

/* What disabling a view disables: itself, if a control, else every
   control (and split) inside it. A <virtual>'s rows are its own. */
void TRCollectEnableable(NSView *view, NSMutableArray *out)
{
  if ([view conformsToProtocol: @protocol(TRDatePicking)]) { [out addObject: view]; return; }
  if ([view isKindOfClass: [NSControl class]])
    {
      if (!TRIsLabelField(view) || (gTRPresses && [view conformsToProtocol: @protocol(TRPressing)])) [out addObject: view];
      return;
    }
  if ([view isKindOfClass: [TRActionBox class]]
      || ([view isKindOfClass: [TRBoxView class]] && [(TRBoxView *)view tr_hasRowAction]
          && [TRRoleNameOfView(view) isEqualToString: @"list-row"])) [out addObject: view];
  if ([view isKindOfClass: [TRVirtualBox class]]) return;
  NSArray *kids;
  if ([view isKindOfClass: [NSScrollView class]])
    kids = [(NSScrollView *)view documentView] ? @[[(NSScrollView *)view documentView]] : @[];
  else if ([view isKindOfClass: [TRSplitView class]])
    {
      [out addObject: view];
      kids = [(TRSplitView *)view panes];
    }
  else kids = [view subviews];
  for (NSView *k in kids) TRCollectEnableable(k, out);
}

static void TRSetEnabledImpl(NSView *view, BOOL enabled)
{
  NSMutableArray *all = [NSMutableArray array];
  TRCollectEnableable(view, all);
  for (id c in all) [(NSControl *)c setEnabled: enabled];   /* a TRSplitView has it too */
}

static void TRCollectKeyViews(NSView *v, NSMutableArray *out)
{
  /* A <window-header> (hidden itself): the controls it put in the toolbar
     or the title bar, in its place. */
  if ([v respondsToSelector: @selector(trellisInstalledKeyViewItems)])
    {
      NSArray *items = [v respondsToSelector: @selector(trellisKeyViewItemsForLoop)]
        ? [v performSelector: @selector(trellisKeyViewItemsForLoop)] : [(id<TRInstalledKeyViewItems>)v trellisInstalledKeyViewItems];
      for (NSView *item in items) TRCollectKeyViews(item, out);
      return;
    }
  if ([v isHidden]) return;
  if ([v isKindOfClass: [TRBoxView class]])
    {
      /* An action row is a stop itself, before the controls inside it; a
         disabled one too, passed over like a disabled control. */
      if (([(TRBoxView *)v tr_isKeyRow] || ((TRBoxView *)v)->_rowOff) && TRTabIndexImpl(v) >= 0) [out addObject: v];
      for (TRNode *c in ((TRBoxView *)v).node.children)
        if ([c.context isKindOfClass: [NSView class]]) TRCollectKeyViews(c.context, out);
      return;
    }
  if ([v conformsToProtocol: @protocol(TRKeyViewProvider)])
    {
      for (NSView *sub in [(id<TRKeyViewProvider>)v trellisKeyViewSubtrees])
        {
          /* A provider may list itself: it's a Tab stop at that place. */
          if (sub == v)
            {
              /* Always in, like a disabled control: AppKit skips it while
                 it can't take focus (disabled, or no full keyboard
                 access on macOS), and no relayout is needed after. */
              if (TRTabIndexImpl(v) >= 0) [out addObject: v];
            }
          else TRCollectKeyViews(sub, out);
        }
      return;
    }
  if ([v isKindOfClass: [NSScrollView class]])
    {
      NSView *doc = [(NSScrollView *)v documentView];
      if (doc) TRCollectKeyViews(doc, out);
      return;
    }
  /* A field editor is never a member: the field it edits is. */
  if ([v isKindOfClass: [NSText class]] && [(NSText *)v isFieldEditor]) return;
  /* A control is a leaf. A text field being edited may say it can't take
     focus (GNUstep), since its field editor has it, but it is still in
     the loop; and the field editor sits inside it. */
  if ([v isKindOfClass: [NSControl class]])
    {
      /* A disabled control stays in (AppKit skips it), so enabling it
         later needs no relayout. */
      if (([v acceptsFirstResponder] || [v canBecomeKeyView] || [(NSControl *)v currentEditor] != nil
           || (![(NSControl *)v isEnabled] && !TRIsLabelField(v)))
          && TRTabIndexImpl(v) >= 0)
        [out addObject: v];
      return;
    }
  if ([v acceptsFirstResponder] || [v canBecomeKeyView])
    {
      if (TRTabIndexImpl(v) >= 0) [out addObject: v];
      return;
    }
  for (NSView *sub in [v subviews]) TRCollectKeyViews(sub, out);
}

NSArray<NSView *> *TRKeyViewsIn(NSView *view)
{
  NSMutableArray *out = [NSMutableArray array];
  TRCollectKeyViews(view, out);
  return out;
}

/* The window's default button (its cell pulses under Aqua-like themes,
   and Return presses it): a root box's visible, enabled button whose key
   equivalent is Return (a primary, default="yes"). Set only when the
   window has none, so an app's own default cell stays; cleared when it's
   ours and the button goes, or the root leaves the window. */
#ifdef GNUSTEP
static BOOL TRReturnOnlyInside(TRBoxView *b);
#endif
static NSButton *TRFindReturnButton(NSView *v)
{
  for (NSView *s in [v subviews])
    {
      if ([s isHidden]) continue;
#ifdef GNUSTEP
      /* A document of its own in there keeps its Return to itself. */
      if ([s isKindOfClass: [TRBoxView class]] && TRReturnOnlyInside((TRBoxView *)s)) continue;
#endif
      if ([s isKindOfClass: [NSButton class]])
        {
          NSButton *b = (NSButton *)s;
          if ([[b keyEquivalent] isEqualToString: @"\r"] && ([b keyEquivalentModifierMask] & NSEventModifierFlagCommand) == 0
              && [b isEnabled]) return b;   /* not command+return */
          continue;
        }
      NSButton *b = TRFindReturnButton(s);
      if (b) return b;
    }
  return nil;
}

#ifdef GNUSTEP
/* From where Return presses a document's Return button: several documents may share a
   window, and the first one's primary took every Return, also one typed
   in another (AIManager sent answers that way). A document that is the
   window's content, or all there is in it, takes Return from anywhere as
   an AppKit default button does; any other only while the keyboard is
   inside it. (A dialog's content is no document's root: its primary takes
   Return in the dialog's own window.) */
static BOOL TRReturnOnlyInside(TRBoxView *b)
{
  if (!b->_returnDocument) return NO;
  NSWindow *w = [b window];
  NSView *cv = [w contentView];
  if (w == nil || cv == b) return NO;
  if ([b superview] != cv || [[cv subviews] count] != 1) return YES;
  NSRect f = [b frame], all = [cv bounds];
  return !(fabs(NSMinX(f) - NSMinX(all)) <= 1 && fabs(NSMinY(f) - NSMinY(all)) <= 1
           && fabs(NSMaxX(f) - NSMaxX(all)) <= 1 && fabs(NSMaxY(f) - NSMaxY(all)) <= 1);
}

/* The document a view is in whose Return stays inside; nil when none. */
static TRBoxView *TRReturnDocumentOf(NSView *v)
{
  for (; v != nil; v = [v superview])
    if ([v isKindOfClass: [TRBoxView class]] && TRReturnOnlyInside((TRBoxView *)v)) return (TRBoxView *)v;
  return nil;
}

/* The Return button of the document that has the keyboard: the innermost
   one with a button. A field being edited is where its editor is. */
static NSButton *TRReturnButtonAtKeyboard(NSWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  if (![fr isKindOfClass: [NSView class]]) return nil;
  for (TRBoxView *d = TRReturnDocumentOf(fr); d != nil; d = TRReturnDocumentOf([d superview]))
    {
      NSButton *b = TRFindReturnButton(d);
      if (b != nil) return b;
    }
  return nil;
}

/* GNUstep offers each key to the buttons before the view with the
   keyboard; AppKit gives a text view its Return first. */
static BOOL TRIsReturn(NSEvent *e)
{
  if ([e type] != NSEventTypeKeyDown) return NO;
  NSString *c = [e charactersIgnoringModifiers];
  return [c isEqualToString: @"\r"] || [c isEqualToString: @"\x03"];
}

/* Return alone. A key nothing took comes round again with
   Command added (-[NSWindow keyDown:]): that's still the same key. */
static BOOL TRIsPlainReturn(NSEvent *e)
{
  if (!TRIsReturn(e)) return NO;
  NSString *c = [e charactersIgnoringModifiers];
  NSEventModifierFlags all = NSEventModifierFlagCommand | NSEventModifierFlagControl | NSEventModifierFlagOption | NSEventModifierFlagShift;
  NSEventModifierFlags m = [e modifierFlags] & all;
  NSEvent *now = [NSApp currentEvent];
  if (m == NSEventModifierFlagCommand && now != e && now != nil && [now type] == NSEventTypeKeyDown
      && [[now charactersIgnoringModifiers] isEqualToString: c])
    m = [now modifierFlags] & all;
  return m == 0;
}

/* Is the keyboard in a text that takes new lines? */
static BOOL TRTypesLines(NSWindow *w)
{
  id fr = [w firstResponder];
  return [fr isKindOfClass: [NSTextView class]] && ![(NSTextView *)fr isFieldEditor] && [(NSTextView *)fr isEditable];
}

static BOOL TRPressReturnButton(NSButton *b, NSEvent *event)
{
  NSWindow *modal = [NSApp modalWindow], *w = [b window];
  if (modal != nil && modal != w && ![w worksWhenModal]) return NO;
  /* A button class with its own -performKeyEquivalent: may refuse Return
     (aimanager's, while a terminal in the page has the keyboard): ask it,
     as AppKit's default-button path does. */
  if (event != nil && [b methodForSelector: @selector(performKeyEquivalent:)]
                      != [NSButton instanceMethodForSelector: @selector(performKeyEquivalent:)])
    {
      /* Asked with a plain Return, whatever came (keypad Enter, Ctrl or
         Command+Return from a text area): NSButton's own compares the
         key with its "\r", so an override ending in super would refuse those. */
      NSEvent *plain = [NSEvent keyEventWithType: NSKeyDown location: [event locationInWindow] modifierFlags: 0
                                       timestamp: [event timestamp] windowNumber: [event windowNumber] context: nil
                                      characters: @"\r" charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: [event keyCode]];
      return [b performKeyEquivalent: plain ?: event];
    }
  [b performClick: nil];
  return YES;
}

- (void)tr_setReturnDocument:(BOOL)on
{
  _returnDocument = on;
  [self tr_syncDefaultButton];
}
#endif

- (void)tr_syncDefaultButton
{
#ifndef GNUSTEP
  /* AppKit makes a Return button the window's default itself, and manages
     it as the button comes and goes (trellis-conformance). */
  return;
#endif
  NSWindow *w = [self window];
  if (w == nil || [self superview] == nil) return;
  BOOL inside = NO;
#ifdef GNUSTEP
  inside = _returnWasInside = TRReturnDocumentOf(self) != nil;
#endif
  NSButton *b = TRFindReturnButton(self);
  if ([[self superview] isKindOfClass: [TRBoxView class]]) return;
  NSButtonCell *current = [w defaultButtonCell];
  BOOL ours = current != nil && current == (id)_defaultCell;
  if (current != nil && !ours) return;   /* the app's own */
  NSButtonCell *want = inside ? nil : [b cell];
  if (want == current) return;
  [w setDefaultButtonCell: want];
  _defaultCell = want;
}

- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
#ifdef GNUSTEP
  NSWindow *old = [self window];
  if (old != nil && old != newWindow && _defaultCell != nil && [old defaultButtonCell] == (id)_defaultCell)
    [old setDefaultButtonCell: nil];
  if (old != newWindow) _defaultCell = nil;
  /* The window keeps its initial first responder, and takes no nil in its
     place: a box that goes leaves it a sentinel without members, which the
     next box replaces with its own (-recalculateTrellisKeyViewLoop). */
  if (old != nil && old != newWindow)
    {
      NSView *init = [old initialFirstResponder];
      if (init != nil && (init == _launchFocus || init == _keyLoopSentinel))
        {
          [old setInitialFirstResponder: [[TRKeyLoopSentinel alloc] initWithFrame: NSZeroRect]];
          _launchFocus = nil;
        }
    }
#endif
  [super viewWillMoveToWindow: newWindow];
}

/* What's behind a faded box is known only once it's in place: a box
   styled while loading (no superview yet) took the window's colour, and
   on a canvas of another colour (light in dark mode) faded to dark grey
   (cardtable). Worked out again for it and the faded boxes inside it
   whenever it moves, and by a canvas when its colour changes. */
void TRRefreshVeils(NSView *v)
{
#ifdef GNUSTEP
  if (gTRVeils <= 0) return;
  if ([v isKindOfClass: [TRBoxView class]] && ((TRBoxView *)v)->_veil != nil) [(TRBoxView *)v tr_applyBoxOpacity];
  for (NSView *s in [v subviews]) TRRefreshVeils(s);
#else
  (void)v;
#endif
}

- (void)viewDidMoveToSuperview
{
  [super viewDidMoveToSuperview];
  if ([self superview] != nil) TRRefreshVeils(self);
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  /* Out of every window during a light/dark change: catch up. */
  if ([self window] != nil && _colourGeneration != gTRColourGeneration) TRRefreshColours(self);
  if ([self window] != nil) TRRefreshVeils(self);
  if ([self window] != nil) [self tr_syncDefaultButton];
  if (gTRFocusWatched && ![self isNestedBox]) TRFocusSoon([self window]);
  if ([self window] == nil) { [_named stop]; _named = nil; [_givenRun left: self there: NO]; }
  if ([self window] != nil && gTRTransitionsSeen && ![self isNestedBox]) [self scheduleLayout];   /* its animations start */
#ifdef GNUSTEP
  /* A document put beside others: one that had the window to itself no
     longer takes its Return. */
  if ([self window] != nil && _returnDocument)
    for (NSView *s in [[self superview] subviews])
      if (s != self && [s isKindOfClass: [TRBoxView class]]) [(TRBoxView *)s tr_syncDefaultButton];
  if (TRIsVacantSentinel([[self window] initialFirstResponder])) [self scheduleLayout];
  /* Laid out before it was in a window, or in one at another scale. */
  if (![self isNestedBox] && [self tr_useDevicePixelGrid]) [self scheduleLayout];
  if (_tracksStates) [self tr_updateHoverTracking];
#endif
}

/* Header items' key equivalents: their buttons live in the toolbar or
   (header-items="native") in no view tree, and the header view is hidden, so the root
   box offers the key to its headers before its subviews. */
static void TRCollectHeaders(NSView *v, NSMutableArray *out, int depth)
{
  if (depth > 6) return;
  for (NSView *s in [v subviews])
    {
      if ([s isKindOfClass: [TRWindowHeader class]]) [out addObject: s];
      else if ([s isKindOfClass: [TRBoxView class]]) TRCollectHeaders(s, out, depth + 1);
    }
}

/* A key to each view in it that shows. */
- (BOOL)tr_offerKey:(NSEvent *)event
{
  for (NSView *s in [[self subviews] copy])
    if (![s isHidden] && [s performKeyEquivalent: event]) return YES;
  return NO;
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  if (TRContextMenuTakesKey(event, [self window])) return YES;
  if ([self superview] == nil || ![[self superview] isKindOfClass: [TRBoxView class]])
    {
      NSMutableArray *headers = [NSMutableArray array];
      TRCollectHeaders(self, headers, 0);
      for (TRWindowHeader *h in headers)
        if ([h tr_performItemKeyEquivalent: event]) return YES;
    }
  /* What's hidden isn't offered keys: a button that bind-hidden= hides
     doesn't act. */
  if ([self isHidden]) return NO;
#ifdef GNUSTEP
  if (TRIsReturn(event) && TRTypesLines([self window]))
    {
      /* Return in a text area is a new line, not the primary's, as in a
         dialog (TRDialogPanel); Ctrl or Command with it is the primary's. */
      if (TRIsPlainReturn(event)) return NO;
      if ([self tr_offerKey: event]) return YES;
      NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagCommand | NSEventModifierFlagControl
                                                        | NSEventModifierFlagOption | NSEventModifierFlagShift);
      if (!_returnDocument || (m != NSEventModifierFlagCommand && m != NSEventModifierFlagControl)) return NO;
      NSButton *b = TRReturnButtonAtKeyboard([self window]) ?: (TRReturnOnlyInside(self) ? nil : TRFindReturnButton(self));
      return b != nil && [b isDescendantOf: self] && TRPressReturnButton(b, event);
    }
  if (_returnDocument && TRIsPlainReturn(event) && ![[event characters] isEqualToString: @"\x03"])
    {
      /* The document with the keyboard comes first, wherever it is; one
         whose Return stays inside takes none from elsewhere. */
      NSButton *b = TRReturnButtonAtKeyboard([self window]);
      if (b != nil) return [b isDescendantOf: self] && TRPressReturnButton(b, event);
      if (TRReturnOnlyInside(self)) return NO;
    }
#endif
  return [self tr_offerKey: event];
}

- (void)recalculateTrellisKeyViewLoop
{
  /* A layout pending here (one its own pass, or a nested root's, left:
     a dock restyling itself as it was resized) runs now, before the window
     shows, as it did before 34936789; one level deep only: from inside
     that nested layout's rebuild it waits for the run loop, so a pane that
     flips on every pass can't recurse. Deferring all of them cost Mail
     60-220 ms of extra passes after showWindow (mail-client's bisect). */
  if (gTRKeyLoopInLayout <= 1) [self layoutTrellisIfNeeded];
  if (!_managesKeyViewLoop) return;
  /* Only the outermost Trellis box (scrolled content joins its loop): a
     box inside another one, such as scrolled content laid out on its own,
     hands the work to the outermost. */
  TRBoxView *outer = nil;
  for (NSView *p = [self superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]]) outer = (TRBoxView *)p;
  if (outer != nil) { [outer recalculateTrellisKeyViewLoop]; return; }
  NSMutableArray *views = [NSMutableArray array];
  TRCollectKeyViews(self, views);
  /* Positive tab indexes first (ascending, stable), then document order. */
  NSMutableArray *ordered = [NSMutableArray array], *rest = [NSMutableArray array];
  for (NSView *v in views) [(TRTabIndexImpl(v) > 0 ? ordered : rest) addObject: v];
  /* Stable insertion sort by tab index (lists are short). */
  for (NSUInteger i = 1; i < [ordered count]; i++)
    {
      NSView *v = ordered[i];
      NSInteger k = TRTabIndexImpl(v);
      NSUInteger j = i;
      while (j > 0 && TRTabIndexImpl(ordered[j - 1]) > k) { ordered[j] = ordered[j - 1]; j--; }
      ordered[j] = v;
    }
  [ordered addObjectsFromArray: rest];
  /* Unlink views that left the loop, so no stale chain points into it. */
  for (TRWeakView *w in _keyLoopViews)
    {
      NSView *v = w->view;
      if (v != nil && [v nextKeyView] != nil) [v setNextKeyView: nil];
    }
  if (_keyLoopViews == nil) _keyLoopViews = [NSMutableArray array];
  [_keyLoopViews removeAllObjects];
  /* GNUstep: an open chain that wraps through a sentinel (see
     TRKeyLoopSentinel). Cocoa: a closed ring; AppKit's search stops by
     itself, and its bookkeeping relies on the plain getters. */
  NSUInteger n = [ordered count];
#ifdef GNUSTEP
  if (_keyLoopSentinel == nil && n > 0)
    _keyLoopSentinel = [[TRKeyLoopSentinel alloc] initWithFrame: NSZeroRect];
  if (_keyLoopSentinel != nil) _keyLoopSentinel->members = _keyLoopViews;
#endif
  for (NSUInteger i = 0; i < n; i++)
    {
      TRWeakView *w = [TRWeakView new];
      w->view = ordered[i];
      [_keyLoopViews addObject: w];
#ifdef GNUSTEP
      [ordered[i] setNextKeyView: (i + 1 < n) ? ordered[i + 1] : (NSView *)_keyLoopSentinel];
#else
      [ordered[i] setNextKeyView: ordered[(i + 1) % n]];
#endif
    }
  _firstKeyView = n ? ordered[0] : nil;
  _lastKeyView = n ? ordered[n - 1] : nil;
#ifdef GNUSTEP
  if (_keyLoopSentinel != nil)
    {
      _keyLoopSentinel->first = _firstKeyView;
      _keyLoopSentinel->last = _lastKeyView;
      /* The raw link too, so GNUstep's back-pointer bookkeeping matches. */
      [_keyLoopSentinel setNextKeyView: _firstKeyView];
    }
  /* What has focus when the window first becomes key. With no initial
     first responder, GNUstep focuses the first key view, whatever it is:
     a flat sidebar button came up focused, with its ring, at launch
     (aimanager-next). GNOME and macOS focus a text field, not a button.
     So the window starts at the first editable text, or at the sentinel,
     which takes no focus (Tab from there goes to the first key view,
     Shift-Tab to the last). Only when the app set none, or this box did. */
  NSWindow *w = [self window];
  NSView *init = [w initialFirstResponder];
  if (w != nil && (init == nil || init == _keyLoopSentinel || TRIsVacantSentinel(init) || (_launchFocus != nil && init == _launchFocus)))
    {
      NSView *text = nil;
      for (NSView *v in ordered)
        if (![v isDescendantOf: self]) continue;   /* a header's search, in the toolbar: not at launch */
        else if (([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable] && [(NSTextField *)v isEnabled])
            || ([v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isEditable]))
          { text = v; break; }
      NSView *want = text ?: (NSView *)_keyLoopSentinel;
      _launchFocus = text;
      if (want != nil && want != init) [w setInitialFirstResponder: want];
    }
#endif
}

/* The grid a root's frames are rounded to. Whole points at a whole scale
   factor (and on Cocoa, always), as ever. At a fractional one (GNUstep,
   1.25x or 1.5x) whole points fall between device pixels: a view that
   starts there covers half a pixel, and each partial redraw blended that
   edge again over the last. So the grid is the window's device pixels
   there, also for a box that itself starts between two. A canvas's children
   and overlays keep whole points: their size mustn't change with the zoom.
   (A view an app lays over a canvas isn't one.) YES: it isn't what it was
   at the last layout. */
- (BOOL)tr_useDevicePixelGrid
{
#ifdef GNUSTEP
  /* Not in a window yet: measured for the screen, or it would have another
     size once it is. */
  NSWindow *w = [self window];
  CGFloat k = w ? [w userSpaceScaleFactor] : [[NSScreen mainScreen] userSpaceScaleFactor], x = 0, y = 0;
  if (k <= 0 || fabs(k - round(k)) <= 0.001) k = 1;
  else
    {
      for (NSView *v = self; [v superview] != nil && k != 1; v = [v superview])
        if ([[v superview] isKindOfClass: [TRCanvasView class]] && [(TRCanvasView *)[v superview] tr_holdsChildren: v]) k = 1;
      if (k != 1 && w != nil)
        {
          NSRect b = [self bounds];   /* flipped: its top left is where it starts */
          NSPoint p = [self convertPoint: b.origin toView: nil];
          x = (p.x - round(p.x)) / k;
          y = (round(p.y) - p.y) / k;
          if (fabs(x) < 0.0001) x = 0;
          if (fabs(y) < 0.0001) y = 0;
        }
    }
  /* Under a hundredth of a pixel is the arithmetic's, not a move. */
  if (k == _node.pixelScale && fabs(x - _gridOffset.x) < 0.005 && fabs(y - _gridOffset.y) < 0.005) return NO;
  _node.pixelScale = k;
  _gridOffset = NSMakePoint(x, y);
  [_node setPixelOffsetX: x y: y];
  return YES;
#else
  return NO;
#endif
}

/* Every layout of a box's own tree, or measure of it, is on that grid. */
- (void)tr_layoutInSize:(TRSize)available direction:(TRDirection)direction
{
  [self tr_useDevicePixelGrid];
  [_node layoutWithAvailableSize: available direction: direction];
}
- (void)tr_layoutInSize:(TRSize)available { [self tr_layoutInSize: available direction: TRDirectionLTR]; }

- (void)applyFrames
{
  [self applyFramesInheriting: -1 easing: 0];
}

/* `inherited` is the layout transition in effect from the boxes above
   (-1: none said). While the root collects an animated layout, views
   that move under a transition are recorded instead of jumping. */
/* During a tree's frame pass, the layout its root applied before this
   one (0 outside a root's pass: nothing is skipped). Main thread only. */
static NSUInteger gTRAppliedStamp = 0;

- (void)applyFramesInheriting:(double)inherited easing:(int)inheritedEasing
{
  int easing = inheritedEasing;
  double own = TRTransitionOf(_node.style, &easing);
  double transition = own >= 0 ? own : inherited;
  if (own < 0) easing = inheritedEasing;
  _applyingFrames = YES;
  /* The frame pass of a tree starts at its root: the layout it applied
     last is the one every frame in the tree reflects (walked, or skipped
     as unchanged since the one before). */
  BOOL root = _node.parent == nil;
  NSUInteger outerApplied = gTRAppliedStamp;
  if (root)
    {
      gTRAppliedStamp = _appliedStamp;
      _appliedStamp = TRNodeTreeStamp(_node);
    }
  for (TRNode *c in _node.children)
    {
      NSView *v = c.context;
      if (v == nil) continue;
      TRRect f = c.layoutFrame;
      /* Container queries may have swapped the style: push text styling. */
      TRStyle *st = c.style;
      if ([_appliedStyles objectForKey: v] != st)
        {
          TRTextMeasureCache *tc = [_textCaches objectForKey: v];
          if (tc == nil || tc->_textStyle != st) TRApplyTextStyle(v, st.otherDeclarations);   /* the measure may have */
          if (tc) tc->_textStyle = st;
          if (_appliedStyles == nil) _appliedStyles = [NSMapTable weakToWeakObjectsMapTable];
          [_appliedStyles setObject: st forKey: v];
          if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v trellisStyleDidChange];
        }
      BOOL hidden = (st.display == TRDisplayNone) || c.hidden || TRTransitionHoldsHidden(v);
      BOOL wasHidden = [v isHidden];
      BOOL wasShown = !wasHidden && [_placed containsObject: v];
      if (hidden != wasHidden) [self rootBox]->_keyLoopDirty = YES;
      [v setHidden: hidden];   /* hiding repaints the superview (both kits) */
      if (wasHidden && !hidden) [v setNeedsDisplay: YES];
      /* Never a negative size (gnustep-trellis #3): GNUstep warns at every
         -setFrame: given one, and a scroll view tiles a negative clip. */
      NSRect nf = NSMakeRect(f.x, f.y, MAX(0, f.width), MAX(0, f.height));
      /* display: contents: no box, but its children's frames are relative
         to it at this box's origin; the view spans this box's bounds so
         they aren't clipped away. */
      if (st.display == TRDisplayContents)
        nf = NSMakeRect(0, 0, MAX(0, NSWidth([self bounds])), MAX(0, NSHeight([self bounds])));
      if (!hidden)
        {
          NSRect old = [v frame];
          BOOL fromKey = NO;
          if (!wasShown && !wasHidden && _departedKeyedFrames != nil && ![_placed containsObject: v])
            {
              NSString *key = [v tr_dataValueForName: @"key"];
              NSValue *was = key ? _departedKeyedFrames[key] : nil;
              if (was) { old = [was rectValue]; fromKey = YES; }
            }
          TRBoxView *glider = gTRCollecting && gTRTransitionsSeen ? [self rootBox] : nil;
          BOOL glides = glider != nil && glider->_glide != nil && !(glider->_given && TRTransitionIsNone(st.otherDeclarations)) && (transition != 0 || [glider->_glideViews containsObject: v]);
          if (gTRCollecting && (transition > 0 || glides) && (wasShown || fromKey) && !NSEqualRects(old, nf))
            {
              TRFrameAnimation *a = [TRFrameAnimation new];
              a->view = v;
              a->from = old;
              a->to = nf;
              [gTRCollecting addObject: a];
              TRBoxView *root = [self rootBox];
              if (transition > root->_collectedDuration)
                {
                  root->_collectedDuration = transition;
                  root->_collectedEasing = easing;
                }
            }
          /* A text view (<view type="NSTextView">) sizes itself to its text,
             between layouts: a height it's given is the layout's, as a
             textarea's is. One with none measures 0, and goes on doing so. */
          if (NSHeight(nf) > 0 && [v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isVerticallyResizable])
            [(NSTextView *)v setVerticallyResizable: NO];
          [v setFrame: nf];
          if (gTRLayoutActions) TRLayoutActionPlaced(v, nf);
          if (gTRToolTips) TRToolTipPlaced(v);
          if ([v isKindOfClass: [NSTextField class]]) TRApplyDirectionalAlignment((NSTextField *)v, c, st);
          else if ([v isKindOfClass: [NSButton class]]) TRApplyDirectionalIcon((NSButton *)v, c);
          /* A textarea insets its text by its CSS padding (its frame,
             like any leaf's, includes it). */
          if ([v isKindOfClass: [TRTextArea class]])
            [(TRTextArea *)v tr_setTextPadding: NSMakeSize(MAX([c layoutPaddingForEdge: TREdgeLeft], [c layoutPaddingForEdge: TREdgeRight]),
                                                            MAX([c layoutPaddingForEdge: TREdgeTop], [c layoutPaddingForEdge: TREdgeBottom]))];
          /* A box invalidates itself in -setFrame:; other views here. */
          if (![v isKindOfClass: [TRBoxView class]] && !NSEqualRects(old, nf))
            TRInvalidateFrameChange(v, old);
          if (_placed == nil) _placed = [NSHashTable weakObjectsHashTable];
          [_placed addObject: v];
        }
      /* A nested box whose subtree the engine didn't touch (served from
         its cache, not moved on the pixel grid) since the layout whose
         frames it last applied has every frame below it already applied:
         skip the walk. A local change (one label's text) then re-applies
         only the path to it. Since the layout before this one, not just
         in this one: a layout whose frames never reached the views (a
         measuring pass, a content-height query) would otherwise leave the
         views on an older size (Mail AI, 0.12.0). Never a display:
         contents box (a role's slot): the engine lays out its children
         from the parent and never this node, so it always looks
         unchanged; skipping it left children added later (a token
         field's chips, in an entry-row) at their first frames. */
      BOOL isBox = [v isKindOfClass: [TRBoxView class]];
      if (isBox && TRStyleCastsShadow(st)) [gTRShadowsPlaced addObject: v];   /* one that loses it: -trellisStyleDidChange */
      if (isBox
          && !(!hidden && wasShown && gTRSkipUnchangedApply && st.display != TRDisplayContents
               && TRNodeSubtreeUnchangedSinceStamp(c, gTRAppliedStamp)))
        [(TRBoxView *)v applyFramesInheriting: transition easing: easing];
    }
  if (root) gTRAppliedStamp = outerApplied;
  _departedKeyedFrames = nil;
  _applyingFrames = NO;
}

/* A deferred layout holds the tree's drawing until it runs (the window
   keeps its needs-display marks and draws at the frame deadline), so a
   frame never shows new content in old places. */
/* While its layout is deferred, a root keeps each invalidated rect apart
   instead of letting GNUstep grow one union rect at the opaque ancestor
   (scattered changes in a burst would union to most of the window, and
   every view inside it would redraw). They are drawn one by one after
   the deferred layout. */
static const NSUInteger TRHeldDirtyLimit = 48;

- (void)setNeedsDisplayInRect:(NSRect)r
{
  if (_layoutDeferred && !_replaying && ![self isNestedBox] && !NSIsEmptyRect(r))
    {
      if (_heldDirty == nil) _heldDirty = [NSMutableArray array];
      if ([_heldDirty count] < TRHeldDirtyLimit)
        {
          [_heldDirty addObject: [NSValue valueWithRect: r]];
#ifdef GNUSTEP
          [[self window] setViewsNeedDisplay: YES];
#endif
          return;
        }
    }
  [super setNeedsDisplayInRect: r];
}

- (void)setNeedsDisplay:(BOOL)flag
{
  if (flag && _layoutDeferred && !_replaying && ![self isNestedBox])
    {
      [self setNeedsDisplayInRect: [self bounds]];
      return;
    }
  [super setNeedsDisplay: flag];
}

/* Draws the rects held during a deferred layout, each on its own. */
- (void)drawHeldDirtyRects
{
  NSArray *rects = _heldDirty;
  _heldDirty = nil;
  NSWindow *w = [self window];
#ifndef GNUSTEP
  /* Cocoa: layer-backed windows draw at the Core Animation commit; the
     held rects simply go back to the normal invalidation. */
  for (NSValue *v in rects) [super setNeedsDisplayInRect: [v rectValue]];
  (void)w;
  return;
#else
  if (w == nil || [rects count] == 0)
    {
      for (NSValue *v in rects) [super setNeedsDisplayInRect: [v rectValue]];
      return;
    }
  /* One change arrives as several rects (the label's own mark, its old
     and new frames, its row's and card's): merge rects that contain or
     mostly overlap each other, so each area draws once. */
  NSMutableArray *merged = [NSMutableArray array];
  for (NSValue *v in rects)
    {
      NSRect r = [v rectValue];
      BOOL changed = YES;
      while (changed)
        {
          changed = NO;
          for (NSUInteger i = 0; i < [merged count]; i++)
            {
              NSRect m = [merged[i] rectValue];
              NSRect x = NSIntersectionRect(m, r);
              CGFloat small = MIN(NSWidth(m) * NSHeight(m), NSWidth(r) * NSHeight(r));
              if (!NSIsEmptyRect(x) && NSWidth(x) * NSHeight(x) >= 0.5 * small)
                {
                  r = NSUnionRect(m, r);
                  [merged removeObjectAtIndex: i];
                  changed = YES;
                  break;
                }
            }
        }
      [merged addObject: [NSValue valueWithRect: r]];
    }
  _replaying = YES;
  [w disableFlushWindow];
  [super displayIfNeeded];       /* what is already invalid draws first */
  for (NSValue *v in merged)
    {
      [super setNeedsDisplayInRect: [v rectValue]];
      [super displayIfNeeded];
    }
  [w enableFlushWindow];
  [w flushWindowIfNeeded];
  _replaying = NO;
#endif
}

#ifdef GNUSTEP
- (void)displayRectIgnoringOpacity:(NSRect)r inContext:(NSGraphicsContext *)ctx
{
  TRLayOutPendingBindings(self);
  gTRDrawDepth++;
  @try { [super displayRectIgnoringOpacity: r inContext: ctx]; }
  @finally { gTRDrawDepth--; }
}

/* GNUstep's copies what the window shows, without drawing. */
- (void)cacheDisplayInRect:(NSRect)r toBitmapImageRep:(NSBitmapImageRep *)rep
{
  if (gTRDrawDepth == 0 && gTRLayoutDepth == 0 && TRBindingPending())
    {
      TRLayOutPendingBindings(self);
      [self displayIfNeeded];
    }
  [super cacheDisplayInRect: r toBitmapImageRep: rep];
}
#endif

- (void)displayIfNeeded
{
  TRLayOutPendingBindings(self);
  if (_layoutDeferred && ![self isNestedBox]) return;
  [super displayIfNeeded];
}

- (void)displayIfNeededInRect:(NSRect)r
{
  TRLayOutPendingBindings(self);
  if (_layoutDeferred && ![self isNestedBox]) return;
  [super displayIfNeededInRect: r];
}

- (void)displayIfNeededInRectIgnoringOpacity:(NSRect)r
{
  TRLayOutPendingBindings(self);
  if (_layoutDeferred && ![self isNestedBox]) return;
  [super displayIfNeededInRectIgnoringOpacity: r];
}

- (void)displayIfNeededIgnoringOpacity
{
  TRLayOutPendingBindings(self);
  if (_layoutDeferred && ![self isNestedBox]) return;
  [super displayIfNeededIgnoringOpacity];
}

#ifndef GNUSTEP
- (void)viewWillDraw
{
  /* A draw that comes anyway (Cocoa's display cycle, -display) lays out
     first. */
  if (![self isNestedBox]) TRLayOutPendingBindings(self);
  if (_layoutScheduled && ![self isNestedBox]) [self layoutTrellisIfNeeded];
  [super viewWillDraw];
}
#endif

- (NSView *)hitTest:(NSPoint)p
{
  /* A click during a burst lands where things are going to be drawn. */
  if (![self isNestedBox]) { if (_layoutDeferred) [self layoutTrellisIfNeeded]; }
  return [self tr_clickTargetHit: [super hitTest: p]];
}

- (void)setFrameSize:(NSSize)size
{
  NSRect old = [self frame];
  [super setFrameSize: size];
  if (_veil) [_veil setFrame: [self bounds]];
  if (_inSetFrame) return;   /* -setFrame: finishes the job, once */
  if (!NSEqualSizes(old.size, size))
    {
      TRInvalidateFrameChange(self, old);
      if (![self isNestedBox]) [self tr_layoutForNewSize];
    }
}

/* GNUstep's -setFrame: does not call -setFrameSize: or -setFrameOrigin:;
   Cocoa's does. Either way the frame change is handled here, once. */
- (void)setFrame:(NSRect)frame
{
  NSRect old = [self frame];
  BOOL outer = !_inSetFrame;
  _inSetFrame = YES;
  [super setFrame: frame];
  /* GNUstep's -setFrame: doesn't go through -setFrameSize: (a canvas
     child's opacity veil kept the size it had when styled). */
  if (_veil) [_veil setFrame: [self bounds]];
  if (outer) _inSetFrame = NO;
  if (!outer) return;
  if (!NSEqualRects(old, [self frame])) TRInvalidateFrameChange(self, old);
  /* A new size is a resize (tr_layoutForNewSize); a move that only
     changed the pixel grid is a layout, not a resize: in a window that
     sizes its own height it mustn't look as if somebody resized it
     (aimanager-hub-2). */
  if ([self isNestedBox]) return;
  if (!NSEqualSizes(old.size, [self frame].size)) [self tr_layoutForNewSize];
  else if ([self tr_useDevicePixelGrid]) [self layoutTrellis];
}

- (void)setFrameOrigin:(NSPoint)origin
{
  NSRect old = [self frame];
  [super setFrameOrigin: origin];
  if (_inSetFrame) return;
  if (!NSEqualPoints(old.origin, origin)) TRInvalidateFrameChange(self, old);
}

- (void)resizeSubviewsWithOldSize:(NSSize)oldSize
{
  /* Trellis positions the subviews; nothing to do here. */
}

- (void)setSizesWindowHeight:(BOOL)flag
{
  if (_sizesWindowHeight == flag) return;
  _sizesWindowHeight = flag;
  if (!flag) [_windowFitTimer stop];
  _sizedOutside = NO;
  if (flag) [self setNeedsTrellisLayout];
}

/* A size that isn't from -tr_fitWindowHeight: a dragged edge, or the
   window manager. */
- (void)tr_layoutForNewSize
{
  if (_sizesWindowHeight && !_fittingWindow && [[self window] isVisible]) _sizedOutside = YES;
  [self layoutTrellis];
}

- (void)tr_windowFitTimer:(TRRearmTimer *)t
{
  (void)t;
  _sizedOutside = NO;
  [self layoutTrellis];
}

/* sizesWindowHeight, before a layout: the window's height becomes the
   content's at the width there is. */
- (void)tr_fitWindowHeight
{
  NSWindow *w = [self window];
  if (w == nil || [w contentView] != self) return;
  /* While an edge is dragged each size would be fought over: once it has
     stood still. (GNUstep doesn't know of a window manager's drag.) */
  if (_sizedOutside || [self inLiveResize])
    {
      if (_windowFitTimer == nil) _windowFitTimer = TRRearmTimerMake(self, @selector(tr_windowFitTimer:), @[ NSDefaultRunLoopMode ]);
      [_windowFitTimer fireAfter: 0.4];
      return;
    }
  if (([w styleMask] & NSWindowStyleMaskFullScreen) || [w isZoomed]) return;
  NSSize have = [self bounds].size;
  if (have.width < 1) return;
  [self tr_layoutInSize: TRSizeMake(have.width, NAN) direction: [self inheritedLayoutDirection]];
  CGFloat want = ceil(_node.layoutFrame.height), k = TRWindowFrameScale(w);
  NSRect f = [w frame], r = f;
  r.size.height += round((want - have.height) * k);
  NSSize min = [w minSize], max = [w maxSize];
  if (max.height > 0) r.size.height = MIN(r.size.height, max.height);
  r.size.height = MAX(r.size.height, min.height);
  NSRect vis = [[w screen] ?: [NSScreen mainScreen] visibleFrame];
  if (!NSIsEmptyRect(vis)) r.size.height = MIN(r.size.height, NSHeight(vis));
  if (fabs(NSHeight(r) - NSHeight(f)) < 0.5) return;
  /* The top edge stays, unless growing would take the bottom off the screen. */
  r.origin.y = NSMaxY(f) - NSHeight(r);
  if (!NSIsEmptyRect(vis) && NSMinY(r) < NSMinY(vis) && NSMinY(f) >= NSMinY(vis)) r.origin.y = NSMinY(vis);
  /* One that keeps its own size (a tiling window manager): give up on this
     height for a while. */
  NSTimeInterval now = TRMonotonicNow();
  if (want != _windowFitWant || now - _windowFitTime > 2) _windowFitTries = 0;
  _windowFitWant = want;
  _windowFitTime = now;
  if (++_windowFitTries > 3) return;
  _fittingWindow = YES;
  @try { [w setFrame: r display: YES]; }
  @finally { _fittingWindow = NO; }
}

- (void)sizeWindowToFitWidth:(CGFloat)width
{
  NSWindow *w = [self window];
  if (w == nil) return;
  NSSize fit = [self fittingSizeForWidth: width];
  [w setContentSize: fit];
  [self layoutTrellisIfNeeded];
  /* A toolbar (a command bar) may take part of the content area: grow the
     window by what this box came up short, keeping its top edge. */
  CGFloat shortBy = fit.height - NSHeight([self frame]);
  if (shortBy > 0.5)
    {
      NSRect f = [w frame];
      CGFloat grow = ceil(shortBy * TRWindowFrameScale(w));   /* frame units */
      f.size.height += grow;
      f.origin.y -= grow;
      [w setFrame: f display: YES];
    }
}

- (NSSize)fittingSizeForWidth:(CGFloat)width
{
  /* The box's own min/max width and height apply as in any layout. */
  [self tr_layoutInSize: TRSizeMake(width > 0 ? width : NAN, NAN) direction: [self inheritedLayoutDirection]];
  TRRect f = _node.layoutFrame;
  NSSize s = NSMakeSize(width > 0 ? width : f.width, ceil(f.height));
  if (![self isNestedBox]) [self layoutTrellis];
  return s;
}

- (NSSize)intrinsicContentSize
{
  [self tr_layoutInSize: TRSizeMake(NAN, NAN) direction: [self inheritedLayoutDirection]];
  TRRect f = _node.layoutFrame;
  NSSize s = NSMakeSize(f.width, f.height);
  /* Restore the layout for the current size. */
  if (![self isNestedBox]) [self layoutTrellis];
  return s;
}

/* ---- Drawing ---- */

static BOOL TRSameString(NSString *a, NSString *b)
{
  return a == b || [a isEqualToString: b];
}

/* One side of a border whose sides differ (no rounded corners): the edge's
   strip inside r (flipped: top is minY), solid, dashed, dotted or double. */
static void TRStrokeEdge(NSRect r, TREdge e, CGFloat bw, NSString *style)
{
  NSRect strip;
  switch (e)
    {
      case TREdgeLeft: strip = NSMakeRect(NSMinX(r), NSMinY(r), bw, NSHeight(r)); break;
      case TREdgeRight: strip = NSMakeRect(NSMaxX(r) - bw, NSMinY(r), bw, NSHeight(r)); break;
      case TREdgeTop: strip = NSMakeRect(NSMinX(r), NSMinY(r), NSWidth(r), bw); break;
      default: strip = NSMakeRect(NSMinX(r), NSMaxY(r) - bw, NSWidth(r), bw); break;
    }
  BOOL vertical = (e == TREdgeLeft || e == TREdgeRight);
  if ([style isEqualToString: @"dashed"] || [style isEqualToString: @"dotted"])
    {
      NSBezierPath *p = [NSBezierPath bezierPath];
      if (vertical)
        {
          [p moveToPoint: NSMakePoint(NSMidX(strip), NSMinY(strip))];
          [p lineToPoint: NSMakePoint(NSMidX(strip), NSMaxY(strip))];
        }
      else
        {
          [p moveToPoint: NSMakePoint(NSMinX(strip), NSMidY(strip))];
          [p lineToPoint: NSMakePoint(NSMaxX(strip), NSMidY(strip))];
        }
      [p setLineWidth: bw];
      if ([style isEqualToString: @"dashed"])
        {
          CGFloat dash[2] = { 3 * bw, 2 * bw };
          [p setLineDash: dash count: 2 phase: 0];
        }
      else
        {
          CGFloat dash[2] = { 0, 2 * bw };
          [p setLineDash: dash count: 2 phase: 0];
          [p setLineCapStyle: NSLineCapStyleRound];
        }
      [p stroke];
      return;
    }
  if ([style isEqualToString: @"double"] && bw >= 3)
    {
      CGFloat t = bw / 3;
      NSRect a = strip, b = strip;
      if (vertical) { a.size.width = t; b.size.width = t; b.origin.x += bw - t; }
      else { a.size.height = t; b.size.height = t; b.origin.y += bw - t; }
      [NSBezierPath fillRect: a];   /* source-over, unlike NSRectFill */
      [NSBezierPath fillRect: b];
      return;
    }
  [NSBezierPath fillRect: strip];
}

/* Strokes a uniform border of width bw inside r. dashed: dashes of 3bw
   with gaps of 2bw (roughly what browsers draw); dotted: round dots one
   bw across, a dot's width apart; double: two lines of bw/3 with a bw/3
   gap. Other styles (groove, ridge, inset, outset) draw solid. */
/* A rounded rect with its own radius per corner (top-left, top-right,
   bottom-right, bottom-left; the box is flipped: top is minY). */
static void TRCorner(NSBezierPath *p, NSPoint corner, NSPoint next, CGFloat r)
{
  if (r <= 0) [p lineToPoint: corner];
  else [p appendBezierPathWithArcFromPoint: corner toPoint: next radius: r];
}
static NSBezierPath *TRCornerPath(NSRect r, const CGFloat rad[4])
{
  if (rad[0] == rad[1] && rad[1] == rad[2] && rad[2] == rad[3])
    return [NSBezierPath bezierPathWithRoundedRect: r xRadius: rad[0] yRadius: rad[0]];
  CGFloat x0 = NSMinX(r), x1 = NSMaxX(r), top = NSMinY(r), bot = NSMaxY(r);
  NSBezierPath *p = [NSBezierPath bezierPath];
  [p moveToPoint: NSMakePoint(x0 + rad[0], top)];
  [p lineToPoint: NSMakePoint(x1 - rad[1], top)];
  TRCorner(p, NSMakePoint(x1, top), NSMakePoint(x1, top + rad[1]), rad[1]);
  [p lineToPoint: NSMakePoint(x1, bot - rad[2])];
  TRCorner(p, NSMakePoint(x1, bot), NSMakePoint(x1 - rad[2], bot), rad[2]);
  [p lineToPoint: NSMakePoint(x0 + rad[3], bot)];
  TRCorner(p, NSMakePoint(x0, bot), NSMakePoint(x0, bot - rad[3]), rad[3]);
  [p lineToPoint: NSMakePoint(x0, top + rad[0])];
  TRCorner(p, NSMakePoint(x0, top), NSMakePoint(x0 + rad[0], top), rad[0]);
  [p closePath];
  return p;
}

static void TRStrokeBorder(NSRect r, CGFloat bw, const CGFloat radii[4], NSString *style)
{
  if ([style isEqualToString: @"double"] && bw >= 3)
    {
      CGFloat t = bw / 3;
      for (int i = 0; i < 2; i++)
        {
          CGFloat inset = (i == 0) ? t / 2 : bw - t / 2;
          CGFloat rr[4];
          for (int k = 0; k < 4; k++) rr[k] = MAX(0, radii[k] - (inset - bw / 2));
          NSBezierPath *p = TRCornerPath(NSInsetRect(r, inset, inset), rr);
          [p setLineWidth: t];
          [p stroke];
        }
      return;
    }
  NSBezierPath *p = TRCornerPath(NSInsetRect(r, bw / 2, bw / 2), radii);
  [p setLineWidth: bw];
  if ([style isEqualToString: @"dashed"])
    {
      CGFloat dash[2] = { 3 * bw, 2 * bw };
      [p setLineDash: dash count: 2 phase: 0];
      [p setLineCapStyle: NSLineCapStyleButt];
    }
  else if ([style isEqualToString: @"dotted"])
    {
      /* Zero-length dashes with round caps draw as dots of diameter bw. */
      CGFloat dash[2] = { 0, 2 * bw };
      [p setLineDash: dash count: 2 phase: 0];
      [p setLineCapStyle: NSLineCapStyleRound];
    }
  [p stroke];
}

/* box-shadow (since 0.13): "x y [blur [spread]] colour", comma-separated
   layers; inset layers are skipped. A view can't draw outside its frame,
   so a box's shadow is painted by its parent box, under the child and
   outside the child's border box (as CSS clips it). */
static NSArray *TRShadowLayers(NSString *v)
{
  NSMutableArray *out = [NSMutableArray array];
  NSMutableString *cur = [NSMutableString string];
  int depth = 0;
  for (NSUInteger i = 0; i < [v length]; i++)
    {
      unichar c = [v characterAtIndex: i];
      if (c == '(') depth++;
      else if (c == ')') depth--;
      if (c == ',' && depth == 0) { [out addObject: [cur copy]]; [cur setString: @""]; continue; }
      [cur appendFormat: @"%C", c];
    }
  if ([cur length]) [out addObject: [cur copy]];
  return out;
}

static BOOL TRParseShadow(NSString *layer, CGFloat len[4], NSUInteger *count, NSString **colour)
{
  NSMutableArray *tokens = [NSMutableArray array];
  NSMutableString *cur = [NSMutableString string];
  int depth = 0;
  for (NSUInteger i = 0; i < [layer length]; i++)
    {
      unichar c = [layer characterAtIndex: i];
      if (c == '(') depth++;
      else if (c == ')') depth--;
      if ((c == ' ' || c == '\t') && depth == 0) { if ([cur length]) [tokens addObject: [cur copy]]; [cur setString: @""]; continue; }
      [cur appendFormat: @"%C", c];
    }
  if ([cur length]) [tokens addObject: [cur copy]];
  *count = 0;
  NSMutableArray *rest = [NSMutableArray array];
  for (NSString *t in tokens)
    {
      if ([t isEqualToString: @"inset"]) return NO;
      unichar f = [t characterAtIndex: 0];
      BOOL num = (f >= '0' && f <= '9') || f == '.' || (f == '-' && [t length] > 1 && ([t characterAtIndex: 1] >= '0' && [t characterAtIndex: 1] <= '9'));
      if (num && *count < 4 && [rest count] == 0) len[(*count)++] = [t doubleValue];
      else [rest addObject: t];
    }
  if (*count < 2) return NO;
  *colour = [rest count] ? [rest componentsJoinedByString: @" "] : @"rgba(0, 0, 0, 0.3)";
  return YES;
}

/* v's bounds in another view's coordinates. gnustep-gui 0.32.0's
   -convertRect:fromView: drops the offsets when the views aren't in a
   window (fixed upstream in 008bce5c8); -convertPoint:fromView: is right,
   and Trellis neither rotates nor scales bounds, so two corners do. */
static NSRect TRRectInView(NSView *to, NSView *v)
{
#ifdef GNUSTEP
  NSRect b = [v bounds];
  NSPoint p = [to convertPoint: b.origin fromView: v];
  NSPoint q = [to convertPoint: NSMakePoint(NSMaxX(b), NSMaxY(b)) fromView: v];
  return NSMakeRect(MIN(p.x, q.x), MIN(p.y, q.y), fabs(q.x - p.x), fabs(q.y - p.y));
#else
  return [to convertRect: [v bounds] fromView: v];
#endif
}

static void TRCollectShadowed(TRBoxView *box, NSMutableArray *out)
{
  /* Runs on every draw: the cheap test (has a shadow at all) first. */
  for (NSView *s in [box subviews])
    {
      if (![s isKindOfClass: [TRBoxView class]]) continue;
      TRBoxView *b = (TRBoxView *)s;
      TRStyle *st = b.node.style;
      BOOL contents = st.display == TRDisplayContents;
      if (!contents && st.otherDeclarations[@"box-shadow"] == nil) continue;
      if ([box isSubviewHidden: s]) continue;
      if (contents) TRCollectShadowed(b, out); else [out addObject: b];
    }
}

/* Shadows that spill past the box that paints them, its nearest box
   ancestor that isn't display: contents (adwaita, against GNOME
   Settings: a card exactly as wide as its page column had no side
   shadow; one as tall had none at all). CSS paints the spill over the
   ancestors, so each further ancestor paints it here, outside the child
   on the way down, which has painted its own part. Noted after each
   layout and style change; usually a handful. */
static TRBoxView *TRShadowPainter(TRBoxView *k)
{
  NSView *p = [k superview];
  while ([p isKindOfClass: [TRBoxView class]] && ((TRBoxView *)p).node.style.display == TRDisplayContents) p = [p superview];
  return [p isKindOfClass: [TRBoxView class]] ? (TRBoxView *)p : nil;
}

static BOOL TRHasShadow(TRBoxView *b)
{
  NSString *sv = b.node.style.otherDeclarations[@"box-shadow"];
  return sv != nil && ![[sv lowercaseString] isEqualToString: @"none"];
}

/* Where a box's shadow can reach, in its own coordinates' terms: f is
   the box in some view, the result in that view. */
static NSRect TRShadowExtent(TRBoxView *k, NSRect f)
{
  NSRect ext = NSZeroRect;
  for (NSString *layer in TRShadowLayers(k.node.style.otherDeclarations[@"box-shadow"]))
    {
      CGFloat len[4] = { 0, 0, 0, 0 };
      NSUInteger n = 0;
      NSString *colour = nil;
      if (!TRParseShadow(layer, len, &n, &colour)) continue;
      CGFloat blur = n > 2 ? MAX(0, len[2]) : 0, spread = n > 3 ? len[3] : 0;
      NSRect r = NSOffsetRect(NSInsetRect(f, -(spread + blur), -(spread + blur)), len[0], len[1]);
      ext = NSIsEmptyRect(ext) ? r : NSUnionRect(ext, r);
    }
  return ext;
}

static void TRNoteShadowSpill(TRBoxView *k)
{
  TRBoxView *p = TRHasShadow(k) ? TRShadowPainter(k) : nil;
  NSRect ext = p ? TRShadowExtent(k, TRRectInView(p, k)) : NSZeroRect;
  if (p == nil || NSIsEmptyRect(ext) || NSContainsRect([p bounds], ext))
    {
      [gTRSpillingShadows removeObject: k];
      return;
    }
  if (gTRSpillingShadows == nil) gTRSpillingShadows = [NSHashTable weakObjectsHashTable];
  [gTRSpillingShadows addObject: k];
}

/* Paints k's shadow in `in`, outside k, and outside `skip` (in `in`'s
   coordinates) when it isn't empty: the part a box further down painted. */
static void TRPaintShadow(NSView *in, TRBoxView *k, NSRect skip)
{
  {
    {
      NSDictionary *d = [k tr_paint];
      NSString *sv = d[@"box-shadow"];
      if ([[sv lowercaseString] isEqualToString: @"none"]) return;
      NSRect f = TRRectInView(in, k);
      CGFloat base = MIN(MAX(0, [d[@"border-radius"] doubleValue]), MIN(NSWidth(f), NSHeight(f)) / 2);
      static NSString *const ck[4] = { @"border-top-left-radius", @"border-top-right-radius",
                                       @"border-bottom-right-radius", @"border-bottom-left-radius" };
      CGFloat rad[4];
      for (int i = 0; i < 4; i++) rad[i] = d[ck[i]] ? MIN(MAX(0, [d[ck[i]] doubleValue]), MIN(NSWidth(f), NSHeight(f)) / 2) : base;
      NSBezierPath *boxPath = TRCornerPath(f, rad);
      /* Clip to outside the child: the bounds with the child's shape cut out. */
      NSBezierPath *outside = [NSBezierPath bezierPathWithRect: NSInsetRect(NSIsEmptyRect(skip) ? f : NSUnionRect(f, skip), -200, -200)];
      if (NSIsEmptyRect(skip)) [outside appendBezierPath: boxPath];
      else [outside appendBezierPath: [NSBezierPath bezierPathWithRect: skip]];
#ifdef GNUSTEP
      [outside setWindingRule: NSEvenOddWindingRule];
#else
      [outside setWindingRule: NSWindingRuleEvenOdd];   /* NSEvenOddWindingRule is deprecated since macOS 11 */
#endif
      NSArray *layers = TRShadowLayers(sv);
      for (NSInteger li = (NSInteger)[layers count] - 1; li >= 0; li--)   /* the first layer on top */
        {
          CGFloat len[4] = { 0, 0, 0, 0 };
          NSUInteger n = 0;
          NSString *colour = nil;
          if (!TRParseShadow(layers[li], len, &n, &colour)) continue;
          NSColor *c = TRColorFromCSS(colour);
          if (c == nil) continue;
          CGFloat dx = len[0], dy = len[1], blur = n > 2 ? MAX(0, len[2]) : 0, spread = n > 3 ? len[3] : 0;
          CGFloat sr[4];
          for (int i = 0; i < 4; i++) sr[i] = MAX(0, rad[i] + spread);
          NSRect shape = NSOffsetRect(NSInsetRect(f, -spread, -spread), dx, dy);
          [NSGraphicsContext saveGraphicsState];
          [outside addClip];
          if (blur <= 0)
            {
              [c set];
              [TRCornerPath(shape, sr) fill];
            }
          else
            {
#ifdef GNUSTEP
              /* libs-back draws NSShadow without its blur: a soft edge from
                 stacked fills, each a little smaller and as faint as the
                 colour over the steps, so the middle is the colour and the
                 edge fades out over `blur`. */
              int steps = (int)MIN(12, MAX(3, ceil(blur)));
              NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace] ?: c;
              CGFloat a = [rgb alphaComponent];
              NSColor *faint = [rgb colorWithAlphaComponent: 1 - pow(1 - a, 1.0 / steps)];
              [faint set];
              for (int k = 0; k < steps; k++)
                {
                  CGFloat grow = blur / 2 - blur * k / steps;   /* from +blur/2 out to -blur/2 in */
                  CGFloat gr[4];
                  for (int i = 0; i < 4; i++) gr[i] = MAX(0, sr[i] + grow);
                  [TRCornerPath(NSInsetRect(shape, -grow, -grow), gr) fill];
                }
#else
              /* The shape far off to the side casts its shadow back here. */
              CGFloat away = 10000;
              NSShadow *sh = [NSShadow new];
              [sh setShadowColor: c];
              [sh setShadowBlurRadius: blur];
              /* NSShadow offsets are in unflipped units; this box is flipped. */
              [sh setShadowOffset: NSMakeSize(away, 0)];
              [sh set];
              [[NSColor blackColor] set];
              [TRCornerPath(NSOffsetRect(shape, -away, 0), sr) fill];
#endif
            }
          [NSGraphicsContext restoreGraphicsState];
        }
    }
  }
}

- (void)tr_drawChildShadows
{
  NSMutableArray *kids = [NSMutableArray array];
  TRCollectShadowed(self, kids);
  for (TRBoxView *k in kids) TRPaintShadow(self, k, NSZeroRect);
  if ([gTRSpillingShadows count] == 0) return;
  for (TRBoxView *k in [gTRSpillingShadows allObjects])
    {
      TRBoxView *p = TRShadowPainter(k);
      if (p == nil || p == self || [k isHidden] || [p isSubviewHidden: k]) continue;
      /* The way down from here to the painter: boxes only, none hidden
         and none that clips (overflow), as CSS clips the shadow there.
         `below` is the last box on it that has a box (not contents). */
      TRBoxView *below = nil;
      BOOL reaches = YES;
      NSView *v = p;
      for (; v != nil && v != self; v = [v superview])
        {
          if (![v isKindOfClass: [TRBoxView class]] || [v isHidden]) { reaches = NO; break; }
          TRBoxView *bv = (TRBoxView *)v;
          if (bv.node.style.overflow != TROverflowVisible) { reaches = NO; break; }
          if ([[bv superview] isKindOfClass: [TRBoxView class]] && [(TRBoxView *)[bv superview] isSubviewHidden: bv]) { reaches = NO; break; }
          if (bv.node.style.display != TRDisplayContents) below = bv;
        }
      if (!reaches || v != self || below == nil) continue;
      TRPaintShadow(self, k, TRRectInView(self, below));
    }
}

- (void)drawRect:(NSRect)dirty
{
  if (_motions != nil && ![_animationTimer armed])
    {
      if ([self tr_paintMovesAt: TRAnimationNow()]) [self tr_startAnimationTimer];   /* seen again */
      else if (![[self window] isVisible] || [[self window] isMiniaturized]) [self tr_drawAgainWhenSeen];
    }
  if (_node.style.display == TRDisplayContents) return;   /* no box to draw */
  TR_TRACE_BEGIN("Draw", trace);
  [self drawBoxInRect: dirty];
  [self tr_drawHatch];
  [self tr_drawTint];
  [self tr_drawPulse];
#ifdef GNUSTEP
  if (_tracksStates) [self tr_updateHoverTracking];   /* moved since? (cheap when not) */
#endif
  [self tr_drawChildShadows];
  [self tr_drawOutline];
  TR_TRACE_END("Draw", trace);
}

/* Parsed colours by CSS text. Only hex and rgb() forms are kept: they
   are pure functions of the text. System colours (canvas, accentcolor...)
   are looked up every time, since they follow the appearance and theme. */
static NSColor *TRPaintColor(NSString *css)
{
  if (css == nil) return nil;
  static NSMutableDictionary *cache;
  if (cache == nil) cache = [NSMutableDictionary new];
  NSColor *c = cache[css];
  if (c != nil) return c;
  c = TRColorFromCSS(css);
  unichar first = [css length] ? [css characterAtIndex: 0] : 0;
  if (c != nil && (first == '#' || first == 'r' || first == 'R') && [cache count] < 1024)
    cache[css] = c;
  return c;
}

/* -tr-hatch: <colour> [spacing] [width] [opacity%] (since 0.14): diagonal stripes
   over the background, under the children, inside the corners ("On
   hold" in Card Table). Spacing 8px and width 2px by default. */
- (void)tr_drawHatch
{
  NSString *v = _node.style.otherDeclarations[@"-tr-hatch"];
  if (v == nil) return;
  NSMutableArray *words = [NSMutableArray array];
  for (NSString *w in [v componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]) if ([w length]) [words addObject: w];
  if ([words count] == 0) return;
  /* The colour may have spaces (rgba(...)): lengths are the trailing px words. */
  CGFloat spacing = 8, width = 2, opacity = 1;
  /* A trailing percentage is the stripes' opacity: the tone's text, made
     faint, shows on light and dark fills alike (aimanager-next). */
  if ([words count] > 1 && [[words lastObject] hasSuffix: @"%"])
    {
      opacity = MIN(1, MAX(0, [[words lastObject] doubleValue] / 100.0));
      [words removeLastObject];
    }
  NSMutableArray *lens = [NSMutableArray array];
  while ([words count] > 1 && [[words lastObject] hasSuffix: @"px"]) { [lens insertObject: [words lastObject] atIndex: 0]; [words removeLastObject]; }
  if ([lens count] >= 1) spacing = MAX(2, [lens[0] doubleValue]);
  if ([lens count] >= 2) width = MAX(0.5, [lens[1] doubleValue]);
  NSColor *c = TRPaintColor([words componentsJoinedByString: @" "]);
  if (c == nil) return;
  if (opacity < 1) c = [c colorWithAlphaComponent: [c alphaComponent] * opacity];
  NSRect b = [self bounds];
  CGFloat r = MIN(MAX(0, [[self tr_paint][@"border-radius"] doubleValue]), MIN(NSWidth(b), NSHeight(b)) / 2);
  [NSGraphicsContext saveGraphicsState];
  [(r > 0 ? [NSBezierPath bezierPathWithRoundedRect: b xRadius: r yRadius: r] : [NSBezierPath bezierPathWithRect: b]) addClip];
  /* Lines at 45 degrees, rising to the right on screen whichever way the view
     flips. Each is a filled area, not a stroked line: with a small part drawn
     again, cairo's strokes show outside a round corner's clip; fills don't. */
  NSBezierPath *stripes = [NSBezierPath bezierPath];
  CGFloat h = NSHeight(b), d = width / 2 * M_SQRT1_2;
  CGFloat low = [self isFlipped] ? NSMaxY(b) : NSMinY(b), high = [self isFlipped] ? NSMinY(b) : NSMaxY(b), up = [self isFlipped] ? -d : d;
  for (CGFloat x = NSMinX(b) - h; x < NSMaxX(b) + h; x += spacing)
    {
      [stripes moveToPoint: NSMakePoint(x - d, low + up)];
      [stripes lineToPoint: NSMakePoint(x + d, low - up)];
      [stripes lineToPoint: NSMakePoint(x + h + d, high - up)];
      [stripes lineToPoint: NSMakePoint(x + h - d, high + up)];
      [stripes closePath];
    }
  [c set];
  [stripes fill];
  [NSGraphicsContext restoreGraphicsState];
}

/* -tr-pulse: <duration> [colour] (since 0.14): a looping, paint-only
   pulse: a layer over the box (white by default) that brightens and
   fades once per duration (a needs-you pin). Nothing under reduced
   motion; it runs on the shared deadline clock at 30 frames a second. */
static BOOL TRPulseSpec(NSString *v, NSTimeInterval *period, NSColor **colour)
{
  if (v == nil) return NO;
  NSString *t = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  NSRange sp = [t rangeOfString: @" "];
  NSString *dur = sp.location == NSNotFound ? t : [t substringToIndex: sp.location];
  NSString *col = sp.location == NSNotFound ? nil : [[t substringFromIndex: sp.location + 1] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  double d = [dur doubleValue];
  if ([dur hasSuffix: @"ms"]) d /= 1000;
  if (!(d > 0.05)) return NO;
  if (period) *period = d;
  if (colour) *colour = col ? TRPaintColor(col) : [NSColor whiteColor];
  return YES;
}

/* Whether anyone can see the box: its window is up, and nothing around
   it is hidden. */
- (BOOL)tr_canBeSeen
{
  NSWindow *w = [self window];
  return [w isVisible] && ![w isMiniaturized] && ![self isHiddenOrHasHiddenAncestor];
}

- (void)tr_drawPulse
{
  NSTimeInterval period;
  NSColor *c = nil;
  BOOL on = TRPulseSpec(_node.style.otherDeclarations[@"-tr-pulse"], &period, &c) && [self window] != nil
            && ![[self class] reducesMotion];
  if (!on)
    {
      if (_pulseTimer) { [_pulseTimer stop]; _pulseTimer = nil; }
      return;
    }
  if (_pulseTimer == nil && ![self tr_canBeSeen]) [self tr_drawAgainWhenSeen];
  else if (_pulseTimer == nil)
    {
      _pulseTimer = TRRearmTimerMake(self, @selector(tr_pulseTick:), @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode ]);
      [_pulseTimer repeatEvery: 1.0 / 30];
    }
  double phase = fmod([NSDate timeIntervalSinceReferenceDate], period) / period;
  CGFloat a = 0.45 * (0.5 - 0.5 * cos(2 * M_PI * phase));
  if (c == nil || a < 0.01) return;
  NSRect b = [self bounds];
  CGFloat r = MIN(MAX(0, [[self tr_paint][@"border-radius"] doubleValue]), MIN(NSWidth(b), NSHeight(b)) / 2);
  [[c colorWithAlphaComponent: [c alphaComponent] * a] set];
  [(r > 0 ? [NSBezierPath bezierPathWithRoundedRect: b xRadius: r yRadius: r] : [NSBezierPath bezierPathWithRect: b]) fill];
}

- (void)tr_pulseTick:(TRRearmTimer *)t
{
  /* Unseen, it stops, and stays marked for display: drawn when it's seen
     again, it goes on. */
  if (![self tr_canBeSeen] || _node.style.otherDeclarations[@"-tr-pulse"] == nil || [[self class] reducesMotion])
    {
      [_pulseTimer stop];
      _pulseTimer = nil;
      [self setNeedsDisplay: YES];
      return;
    }
  [self setNeedsDisplay: YES];
}

/* Whether a pulse is running (for tests). */
- (BOOL)tr_isPulsing { return _pulseTimer != nil && [_pulseTimer armed]; }

/* -tr-tint (since 0.14): a colour laid over the box's background, under
   its children, following its corners: a hover or pressed state layer
   that leaves a selected row's colour showing through, or a card ageing
   toward yellow. */
- (void)tr_drawTint
{
  NSString *css = _node.style.otherDeclarations[@"-tr-tint"];
  if (css == nil) return;
  NSColor *c = TRPaintColor(css);
  if (c == nil) return;
  NSRect b = [self bounds];
  CGFloat r = MIN(MAX(0, [[self tr_paint][@"border-radius"] doubleValue]), MIN(NSWidth(b), NSHeight(b)) / 2);
  [c set];
  if (r > 0) [[NSBezierPath bezierPathWithRoundedRect: b xRadius: r yRadius: r] fill];
  else [[NSBezierPath bezierPathWithRect: b] fill];   /* source-over, both kits */
}

/* outline (since 0.13): a ring that takes no layout space, after the
   border, following the border radius, clipped to the box: libadwaita's
   focus ring is outline: 2px solid; outline-offset: -2px, inside the box,
   so a focused row doesn't move. A positive offset (outside the box) is
   clipped to it. */
- (void)tr_drawOutline
{
  NSDictionary *d = [self tr_paint];
  CGFloat width = 0;
  NSString *colour = nil;
  if (!TROutlineOf(d, &width, &colour)) return;
  NSColor *c = colour ? TRColorFromCSS(colour) : (d[@"color"] ? TRColorFromCSS(d[@"color"]) : [NSColor controlTextColor]);
  if (c == nil) return;
  CGFloat offset = [d[@"outline-offset"] doubleValue];
  NSRect b = [self bounds];
  NSRect outer = NSInsetRect(b, -(offset + width), -(offset + width));
  NSRect inner = NSInsetRect(outer, width, width);
  if (NSWidth(inner) <= 0 || NSHeight(inner) <= 0) return;
  /* Each corner follows the border's radius at that corner (the shorthand
     is stored as the four corners), grown or shrunk by the offset. */
  CGFloat radius = MIN(MAX(0, [d[@"border-radius"] doubleValue]), MIN(NSWidth(b), NSHeight(b)) / 2);
  static NSString *const ck[4] = { @"border-top-left-radius", @"border-top-right-radius",
                                   @"border-bottom-right-radius", @"border-bottom-left-radius" };
  CGFloat ro[4], ri[4];
  for (int i = 0; i < 4; i++)
    {
      CGFloat r = d[ck[i]] ? MIN(MAX(0, [d[ck[i]] doubleValue]), MIN(NSWidth(b), NSHeight(b)) / 2) : radius;
      ro[i] = r > 0 ? MAX(0, r + offset + width) : 0;
      ri[i] = MAX(0, ro[i] - width);
    }
  NSBezierPath *ring = TRCornerPath(outer, ro);
  [ring appendBezierPath: TRCornerPath(inner, ri)];
#ifdef GNUSTEP
  [ring setWindingRule: NSEvenOddWindingRule];
#else
  [ring setWindingRule: NSWindingRuleEvenOdd];
#endif
  [c set];
  [ring fill];
}

/* The children as laid out, looking through display: contents boxes (a
   component's slots), in this box's coordinates. */
static void TRCollectLaidOutChildren(TRBoxView *box, NSView *origin, NSMutableArray *out)
{
  /* Each subview's node from one pass over the children: -nodeForSubview:
     searches them, so per subview it was quadratic in a long list's rows
     (mail-client: the first paint of a filled list). */
  NSMapTable *nodes = nil;
  if (box.node != nil)
    {
      nodes = [NSMapTable mapTableWithKeyOptions: NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsOpaqueMemory
                                    valueOptions: NSPointerFunctionsObjectPointerPersonality | NSPointerFunctionsOpaqueMemory];
      for (TRNode *c in box.node.children)
        if (c.context != nil) [nodes setObject: c forKey: c.context];
    }
  for (NSView *s in [box subviews])
    {
      if ([s isHidden]) continue;
      if ([s isKindOfClass: [TRBoxView class]] && ((TRBoxView *)s).node.style.display == TRDisplayContents)
        {
          TRCollectLaidOutChildren((TRBoxView *)s, origin, out);
          continue;
        }
      if (nodes != nil && ((TRNode *)[nodes objectForKey: s]).style.display == TRDisplayNone) continue;
      /* A direct child's frame is already in the box's coordinates (Trellis
         doesn't rotate or scale bounds); converting walks the view tree. */
      NSRect f = (box == origin && NSEqualSizes([s bounds].size, [s frame].size)) ? [s frame]
               : TRRectInView(origin, s);
      if (NSWidth(f) <= 0 || NSHeight(f) <= 0) continue;
      [out addObject: [NSValue valueWithRect: f]];
    }
}

static NSInteger TRCompareByMinY(id x, id y, void *ctx)
{
  (void)ctx;
  CGFloat a = NSMinY([x rectValue]), b = NSMinY([y rectValue]);
  return a < b ? NSOrderedAscending : (a > b ? NSOrderedDescending : NSOrderedSame);
}
static NSInteger TRCompareByMinX(id x, id y, void *ctx)
{
  (void)ctx;
  CGFloat a = NSMinX([x rectValue]), b = NSMinX([y rectValue]);
  return a < b ? NSOrderedAscending : (a > b ? NSOrderedDescending : NSOrderedSame);
}

/* -tr-separators: 1px solid <colour> (since 0.13): a hairline between
   consecutive children along the main axis, none after the last (a boxed
   list's rows; GtkListBox.boxed-list draws the same). */
- (void)tr_drawSeparators:(NSString *)spec
{
  NSArray *parts = [[spec stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]
                     componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  NSMutableArray *words = [NSMutableArray array];
  for (NSString *p in parts) if ([p length]) [words addObject: p];
  if ([words count] == 0 || [[words[0] lowercaseString] isEqualToString: @"none"]) return;
  CGFloat width = MAX(0.5, [words[0] doubleValue]);
  NSString *colourText = [words count] >= 3 ? [[words subarrayWithRange: NSMakeRange(2, [words count] - 2)] componentsJoinedByString: @" "]
                       : ([words count] == 2 ? words[1] : nil);
  NSColor *c = colourText ? TRColorFromCSS(colourText) : [NSColor gridColor];
  if (c == nil) return;
  NSMutableArray *kids = [NSMutableArray array];
  TRCollectLaidOutChildren(self, self, kids);
  if ([kids count] < 2) return;
  NSRect a = [kids[0] rectValue], b = [kids[1] rectValue];
  BOOL vertical = fabs(NSMidY(b) - NSMidY(a)) >= fabs(NSMidX(b) - NSMidX(a));   /* children stacked top to bottom */
  [kids sortUsingFunction: vertical ? TRCompareByMinY : TRCompareByMinX context: NULL];
  /* Across the content box (inside border and padding); a boxed list has
     no padding, so its lines meet its edges. */
  NSRect inner = [self bounds];
  CGFloat l = [_node layoutBorderForEdge: TREdgeLeft] + [_node layoutPaddingForEdge: TREdgeLeft];
  CGFloat rt = [_node layoutBorderForEdge: TREdgeRight] + [_node layoutPaddingForEdge: TREdgeRight];
  CGFloat t = [_node layoutBorderForEdge: TREdgeTop] + [_node layoutPaddingForEdge: TREdgeTop];
  CGFloat bo = [_node layoutBorderForEdge: TREdgeBottom] + [_node layoutPaddingForEdge: TREdgeBottom];
  inner = NSMakeRect(NSMinX(inner) + l, NSMinY(inner) + ([self isFlipped] ? t : bo),
                     MAX(0, NSWidth(inner) - l - rt), MAX(0, NSHeight(inner) - t - bo));
  [c set];
  for (NSUInteger i = 0; i + 1 < [kids count]; i++)
    {
      NSRect p = [kids[i] rectValue], q = [kids[i + 1] rectValue];
      if (vertical)
        {
          CGFloat y = (NSMaxY(p) + NSMinY(q)) / 2;   /* sorted by minY: the gap is above p either way */
          [NSBezierPath fillRect: NSMakeRect(NSMinX(inner), round(y - width / 2), NSWidth(inner), width)];   /* blends: translucent separators */
        }
      else
        [NSBezierPath fillRect: NSMakeRect(round((NSMaxX(p) + NSMinX(q)) / 2 - width / 2), NSMinY(inner), width, NSHeight(inner))];
    }
}

- (void)drawBoxInRect:(NSRect)dirty
{
  NSDictionary *d = [self tr_paint];
  TRBackground *back = d[@"background-color"] || d[@"background"] ? [TRBackground of: d] : nil;
  NSString *bc = d[@"border-color"];
  CGFloat bw = [_node layoutBorderForEdge: TREdgeTop];
  NSRect r = [self bounds];
  /* CSS scales radii that don't fit down to fit (css-backgrounds 5.5):
     one radius for every corner, so at most half the shorter side;
     999px gives a pill, not an ellipse. */
  CGFloat radius = MIN(MAX(0, [d[@"border-radius"] doubleValue]), MIN(NSWidth(r), NSHeight(r)) / 2);
  /* Per-corner radii (border-top-left-radius...), each clamped the same way. */
  CGFloat radii[4];
  static NSString *const cornerKeys[4] = { @"border-top-left-radius", @"border-top-right-radius",
                                           @"border-bottom-right-radius", @"border-bottom-left-radius" };
  for (int k = 0; k < 4; k++)
    radii[k] = d[cornerKeys[k]] ? MIN(MAX(0, [d[cornerKeys[k]] doubleValue]), MIN(NSWidth(r), NSHeight(r)) / 2) : radius;
#ifdef GNUSTEP
  NSString *surface = d[@"-tr-theme-style"] ?: back.surface;
  if ([surface length])
    {
      id theme = [GSTheme theme];
      if ([theme respondsToSelector: @selector(drawTrellisSurfaceStyle:inPath:frame:view:)])
        {
          [NSGraphicsContext saveGraphicsState];
          BOOL drawn = [(id<TRThemeSurface>)theme drawTrellisSurfaceStyle: surface inPath: TRCornerPath(r, radii)
                                                                    frame: r view: self];
          [NSGraphicsContext restoreGraphicsState];
          if (drawn) back = nil;
        }
    }
#endif
  if (back.colour)
    {
      NSColor *c = TRPaintColor(back.colour);
      if (c)
        {
          [c set];
          [TRCornerPath(r, radii) fill];
        }
    }
  if (back.gradient) [back drawGradientInPath: TRCornerPath(r, radii) rect: r flipped: [self isFlipped]];
  NSString *seps = d[@"-tr-separators"];
  if ([seps length]) [self tr_drawSeparators: seps];
  /* Per-side widths, colours and styles (border-right: ... and friends). */
  static NSString *const colorKeys[4] = { @"border-left-color", @"border-top-color",
                                          @"border-right-color", @"border-bottom-color" };
  static NSString *const styleKeys[4] = { @"border-left-style", @"border-top-style",
                                          @"border-right-style", @"border-bottom-style" };
  NSString *allStyle = d[@"border-style"];
  if (allStyle != nil) allStyle = [allStyle lowercaseString];
  CGFloat w[4];
  NSString *col[4], *sty[4];
  BOOL uniform = YES;
  for (int e = 0; e < 4; e++)
    {
      w[e] = [_node layoutBorderForEdge: (TREdge)e];
      col[e] = d[colorKeys[e]] ?: bc;
      sty[e] = d[styleKeys[e]] ?: allStyle;
      if (e > 0 && (w[e] != w[0] || !TRSameString(col[e], col[0]) || !TRSameString(sty[e], sty[0])))
        uniform = NO;
    }
  if (uniform)
    {
      if (bw > 0)
        {
          NSColor *c = bc ? TRPaintColor(bc) : [NSColor grayColor];
          if (c)
            {
              [c set];
              TRStrokeBorder(r, bw, radii, sty[0]);
            }
        }
      return;
    }
  /* Widths differ but colour and style match, with rounded corners (a
     keycap's heavier bottom edge): the ring between the rounded outer
     edge and an inner edge inset by each side's width, so the corners
     stay round. Solid only; other styles take the per-side path. */
  BOOL rounded = radii[0] > 0 || radii[1] > 0 || radii[2] > 0 || radii[3] > 0;
  BOOL sameLook = YES;
  for (int e = 1; e < 4; e++)
    if (!TRSameString(col[e], col[0]) || !TRSameString(sty[e], sty[0])) sameLook = NO;
  if (rounded && sameLook && (sty[0] == nil || [sty[0] isEqualToString: @"solid"]))
    {
      NSColor *c = col[0] ? TRColorFromCSS(col[0]) : [NSColor grayColor];
      if (c)
        {
          /* Flipped: top is minY. w[] is left, top, right, bottom. */
          NSRect in = NSMakeRect(NSMinX(r) + w[0], NSMinY(r) + w[1],
                                 MAX(0, NSWidth(r) - w[0] - w[2]), MAX(0, NSHeight(r) - w[1] - w[3]));
          CGFloat ir[4] = { MAX(0, radii[0] - MAX(w[0], w[1])), MAX(0, radii[1] - MAX(w[2], w[1])),
                            MAX(0, radii[2] - MAX(w[2], w[3])), MAX(0, radii[3] - MAX(w[0], w[3])) };
          NSBezierPath *ring = TRCornerPath(r, radii);
          [ring appendBezierPath: TRCornerPath(in, ir)];
#ifdef GNUSTEP
          [ring setWindingRule: NSEvenOddWindingRule];
#else
          [ring setWindingRule: NSWindingRuleEvenOdd];
#endif
          [c set];
          [ring fill];
        }
      return;
    }
  for (int e = 0; e < 4; e++)
    {
      if (w[e] <= 0) continue;
      NSColor *c = col[e] ? TRPaintColor(col[e]) : [NSColor grayColor];
      if (c == nil) continue;
      [c set];
      TRStrokeEdge(r, (TREdge)e, w[e], sty[e]);
    }
}

@end

/* ------------------------------------------------------------------ */
#pragma mark NSView (Trellis)

TRAccessibilityRoleName const TRAccessibilityRoleGroup = @"group";
TRAccessibilityRoleName const TRAccessibilityRoleNone = @"none";
TRAccessibilityRoleName const TRAccessibilityRoleList = @"list";
TRAccessibilityRoleName const TRAccessibilityRoleGrid = @"grid";

static char kTRRightToLeftKey;

@implementation NSView (Trellis)
- (BOOL)tr_isRightToLeft
{
  NSNumber *n = objc_getAssociatedObject(self, &kTRRightToLeftKey);
  if (n) return [n boolValue];
  /* In a box: the direction its node and their ancestors set, else the
     box's own inherited one. */
  NSView *sv = [self superview];
  if ([sv isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *box = (TRBoxView *)sv;
      for (TRNode *node = [box nodeForSubview: self]; node != nil; node = node.parent)
        {
          TRDirection d = node.style.direction;
          if (d != TRDirectionInherit) return d == TRDirectionRTL;
        }
      return [box inheritedLayoutDirection] == TRDirectionRTL;
    }
  return [self userInterfaceLayoutDirection] == NSUserInterfaceLayoutDirectionRightToLeft;
}
- (void)tr_setRightToLeft:(BOOL)rtl
{
  objc_setAssociatedObject(self, &kTRRightToLeftKey, @(rtl), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#ifndef GNUSTEP
  [self setUserInterfaceLayoutDirection: rtl ? NSUserInterfaceLayoutDirectionRightToLeft : NSUserInterfaceLayoutDirectionLeftToRight];
#else
  /* A scroll view's vertical scroller changes side (TRScrollBox and
     TRVirtualBox mirror it in -tile). */
  if ([self isKindOfClass: [NSScrollView class]]) [(NSScrollView *)self tile];
#endif
}
- (NSInteger)tr_tabIndex { return TRTabIndexImpl(self); }
- (void)tr_setTabIndex:(NSInteger)index { TRSetTabIndexImpl(self, index); }
- (NSString *)tr_accessibilityLabel { return TRAccessibilityLabelImpl(self); }
- (void)tr_setAccessibilityLabel:(NSString *)label { TRSetAccessibilityLabelImpl(self, label); }
- (NSView *)tr_accessibilityTitleView { return TRAccessibilityTitleViewImpl(self); }
- (void)tr_setAccessibilityTitleView:(NSView *)view { TRSetAccessibilityTitleViewImpl(self, view); }
- (TRAccessibilityRoleName)tr_accessibilityRole { return TRAccessibilityRoleImpl(self); }
- (NSArray<NSString *> *)tr_accessibilityActions
{
  if ([self isKindOfClass: [TRBoxView class]] && [(TRBoxView *)self tr_opens]) return @[ @"Open" ];
  return TRActionNames(self);
}
- (void)tr_setAccessibilityRole:(TRAccessibilityRoleName)role { TRSetAccessibilityRoleImpl(self, role); }
- (void)tr_setControlsEnabled:(BOOL)enabled { TRSetEnabledImpl(self, enabled); }
- (void)tr_applyLeafStyle:(NSString *)declarations { TRApplyLeafStyleImpl(self, declarations); }
@end

@implementation TRGivenMotion
- (void)left:(TRBoxView *)root there:(BOOL)there
{
  __attribute__((objc_precise_lifetime)) TRGivenMotion *me = self;
  [moving removeObject: root];
  [root tr_leaveGiven: self];
  if (!there) cut = YES;
  if ([[moving allObjects] count] == 0) [self over: !cut];
}
/* The completions are called from the run loop: never inside the call
   that began or ended it. */
- (void)over:(BOOL)finished
{
  __attribute__((objc_precise_lifetime)) TRGivenMotion *me = self;   /* the roots let go of it here */
  for (TRBoxView *r in [moving allObjects]) [r tr_leaveGiven: self];
  [moving removeAllObjects];
  NSArray *calls = done;
  done = nil;
  if ([calls count]) dispatch_async(dispatch_get_main_queue(), ^{ for (void (^c)(BOOL) in calls) c(finished); });
}
@end


/* The functions before 0.12 (deprecated; the category above replaces them). */
void TRSetEnabled(NSView *view, BOOL enabled) { TRSetEnabledImpl(view, enabled); }
void TRSetTabIndex(NSView *view, NSInteger index) { TRSetTabIndexImpl(view, index); }
NSInteger TRTabIndex(NSView *view) { return TRTabIndexImpl(view); }
void TRSetAccessibilityLabel(NSView *view, NSString *label) { TRSetAccessibilityLabelImpl(view, label); }
NSString *TRAccessibilityLabel(NSView *view) { return TRAccessibilityLabelImpl(view); }
void TRSetAccessibilityTitleView(NSView *view, NSView *titleView) { TRSetAccessibilityTitleViewImpl(view, titleView); }
NSView *TRAccessibilityTitleView(NSView *view) { return TRAccessibilityTitleViewImpl(view); }
void TRSetAccessibilityRole(NSView *view, NSString *role) { TRSetAccessibilityRoleImpl(view, role); }
NSString *TRAccessibilityRole(NSView *view) { return TRAccessibilityRoleImpl(view); }
void TRApplyLeafStyle(NSView *view, NSString *declarations) { TRApplyLeafStyleImpl(view, declarations); }
