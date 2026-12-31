/* TRSurfaceStyle.h - a role pack's style for a kind, read from code
   (unreleased; aimanager-next's chat).

   A view that draws its own text (a chat that is one NSTextView, so a
   selection runs across messages) can't be a box per message, but can
   still look the way the theme's pack says:

     TRSurfaceStyle *s = [TRSurfaceStyle styleForElement: @"message" kind: @"me"];
     [s.textColor set]; ... s.font, s.padding ...
     [s drawInRect: bubble inView: self];

   The values come from the active theme's <kind element= name=> CSS
   (var() resolved against Trellis's and the pack's tokens), falling
   through to the fallback pack, which has the message kinds me, other,
   event, code and code-inline. Read fresh each time: ask again after
   NSSystemColorsDidChangeNotification (light and dark) or a theme change.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRDefines.h"

NS_ASSUME_NONNULL_BEGIN

typedef struct { CGFloat top, left, bottom, right; } TRSurfaceInsets;

TR_MAIN_THREAD
@interface TRSurfaceStyle : NSObject
/* nil when no pack (nor the fallback) has the kind. */
+ (nullable instancetype)styleForElement:(NSString *)element kind:(NSString *)kind;
/* The kind's CSS, directives (-tr-*) included, var() resolved. */
@property (nonatomic, readonly, copy) NSString *declarations;
@property (nonatomic, readonly, nullable) NSColor *textColor;          /* color */
@property (nonatomic, readonly, nullable) NSFont *font;                /* font-family/-size/-weight; nil: none set */
@property (nonatomic, readonly) TRSurfaceInsets padding;
@property (nonatomic, readonly, nullable) NSColor *backgroundColor;    /* background-color */
@property (nonatomic, readonly, nullable) NSColor *borderColor;        /* border / border-color */
@property (nonatomic, readonly) CGFloat borderWidth;
/* Top-left, top-right, bottom-right, bottom-left, as drawn. */
- (CGFloat)cornerRadiusAtIndex:(NSUInteger)corner;
/* -tr-theme-style, or nil: the theme paints the surface. */
@property (nonatomic, readonly, nullable, copy) NSString *themeStyle;
/* The surface in r (the view's coordinates): the theme's own drawing
   when themeStyle is set and the theme answers
   -drawTrellisSurfaceStyle:inPath:frame:view:, else the background;
   then the border; inside the corners either way. */
- (void)drawInRect:(NSRect)r inView:(NSView *)view;
@end

NS_ASSUME_NONNULL_END
