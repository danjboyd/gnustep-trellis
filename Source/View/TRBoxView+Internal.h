/* TRBoxView+Internal.h - what the loader uses from TRBoxView.m. Not
   installed: not API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRBoxView.h"

TR_ASSUME_NONNULL_BEGIN

#ifdef GNUSTEP
/* The box +loadDocument: returns, whose Return button takes Return for that
   document; not a component's body or a row the library builds. */
/* Lays the box's own tree out on its window's pixel grid: for a caller that
   then reads node.layoutFrame. Not the node's own method, which knows no
   window. */
@interface TRBoxView (TRPixelGrid)
- (void)tr_layoutInSize:(TRSize)available;
- (void)tr_layoutInSize:(TRSize)available direction:(TRDirection)direction;
@end

@interface TRBoxView (TRReturnDocument)
- (void)tr_setReturnDocument:(BOOL)on;
@end
#endif

/* The first face of a CSS font-family list that is installed (generic
   names included: monospace, system-ui, sans-serif); nil when none is.
   weight: CSS weight in GNUstep's 0-15 scale, or 0. */
/* A CSS font-size in points: px and a plain number as they are, % and em
   of the size the text has without it, rem of the system font's. */
CGFloat TRFontSizeFor(NSString *v, CGFloat inherited);
NSFont *_Nullable TRFontForFamily(NSString *list, CGFloat size, BOOL bold, NSInteger weight);

/* TRRoles.m: a value with the active theme's tokens in its var()s, nil
   when one is missing; and the time a motion token says, in seconds
   (`fallback` when it isn't a time). Reduced motion is the caller's. */
NSString *_Nullable TRValueWithThemeTokens(NSString *value);
/* Whether a theme's --tr-link-decoration underlines links; `own` when it
   doesn't say (unset, or a word it can't be). */
BOOL TRLinksUnderlined(BOOL own);
/* What the app set with +setBuiltinCustomProperties: itself (TRLoader). */
NSDictionary<NSString *, NSString *> *TRAppCustomProperties(void);
NSTimeInterval TRMotionTime(NSString *token, NSTimeInterval fallback);

@interface TRBoxView (TRTransitions)
/* The next layout of this tree shows each style at once: its row was
   filled for another item. */
- (void)tr_jumpNextTransitions;
/* What -heightForWidth: is the other way round (a horizontal <virtual>). */
- (CGFloat)tr_widthForHeight:(CGFloat)height;
/* For tests: the views whose colours and the like are on their way, and
   whether the tree has a timer going. */
- (NSUInteger)tr_paintMotionCount;
- (BOOL)tr_animationTimerArmed;
- (double)tr_animationInterval;   /* between its ticks, 0 when it isn't armed */
/* The declarations the box is painted with now. */
- (NSDictionary<NSString *, NSString *> *)tr_paint;
@end

TR_ASSUME_NONNULL_END
