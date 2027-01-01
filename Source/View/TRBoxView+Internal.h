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

TR_ASSUME_NONNULL_END
