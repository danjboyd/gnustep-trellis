/* TRStyle+Internal.h - TRStyle's storage, for the engine only (not
   installed). Since 0.12 these are out of the public header: their layout
   changes between versions, and TRStyle's properties are the API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRSTYLE_INTERNAL_H
#define TRELLIS_TRSTYLE_INTERNAL_H

#import "TRStyle.h"
/* Where position: sticky (0.19) works. */
#define TR_STICKY_PLACE @"it works on the root of a <template> in a <virtual> or an <outline>, where it makes the item a section header"

TR_ASSUME_NONNULL_BEGIN

/* Raw storage, read by the layout algorithm. */
typedef struct {
  TRDisplay display;
  TRPosition position;
  TRDirection direction;
  TRFlexDirection flexDirection;
  TRFlexWrap flexWrap;
  TRAlign justifyContent;
  TRAlign alignItems;
  TRAlign alignSelf;
  TRAlign alignContent;
  TROverflow overflow;
  TRBoxSizing boxSizing;
  TRFloat flexGrow;
  TRFloat flexShrink;
  TRValue flexBasis;
  TRValue width, height;
  TRValue minWidth, minHeight;
  TRValue maxWidth, maxHeight;
  TRFloat aspectRatio;          /* width / height; NAN = auto */
  TRValue margin[4];            /* indexed by TREdge */
  TRValue padding[4];
  TRValue border[4];            /* border widths; auto is treated as 0 */
  TRValue inset[4];             /* left/top/right/bottom */
  TRValue rowGap, columnGap;
  BOOL rowGapSet, columnGapSet;  /* else normal: a subgrid takes its parent's */
  NSInteger order;
  /* Grid */
  TRAlign justifyItems;         /* normal = stretch */
  TRAlign justifySelf;          /* auto = justify-items */
  BOOL gridAutoFlowColumn;      /* grid-auto-flow: column */
  BOOL gridAutoFlowDense;       /* grid-auto-flow: ... dense */
  BOOL aspectRatioAuto;         /* aspect-ratio: auto <ratio>: the ratio applies to the content box */
  /* "safe" overflow alignment (CSS Box Alignment 4.4): when the content
     overflows, align as start. */
  BOOL justifyContentSafe, alignContentSafe;
  BOOL justifyItemsSafe, justifySelfSafe, alignItemsSafe, alignSelfSafe;
  /* self-start / self-end: start and end in the item's own direction
     (stored as TRAlignStart/End with this flag set). */
  BOOL justifyItemsSelf, justifySelfSelf, alignItemsSelf, alignSelfSelf;
} TRStyleStorage;
TR_EXTERN TRStyleStorage TRStyleStorageInitial(void);

@interface TRStyle ()
{
@public
  TRStyleStorage _s;
  /* Grid properties are kept as validated CSS text; TRGrid.m parses them. */
  NSString *_Nullable _gridTemplateColumns, *_Nullable _gridTemplateRows;
  NSString *_Nullable _gridAutoColumns, *_Nullable _gridAutoRows;
  NSArray<NSArray<NSString *> *> *_Nullable _gridTemplateAreas;   /* rows of cell names; "." = empty */
  NSString *_Nullable _gridRowStart, *_Nullable _gridRowEnd;
  NSString *_Nullable _gridColumnStart, *_Nullable _gridColumnEnd;
  /* cqw and its kin (0.17): the declarations as written, @[property,
     value], from the first that has one on, and the container's content
     size their px are for now. nil: no such unit. */
  NSMutableArray<NSArray *> *_Nullable _written;
  TRFloat _cqWidth, _cqHeight;
  /* anchor-name, position-anchor, position-area, position-try-fallbacks,
     and the insets and sizes with anchor() or anchor-size() in them, as
     written (0.17, TRAnchor.m); those are auto in _s. nil: none. */
  NSDictionary<NSString *, NSString *> *_Nullable _anchor;
}
/* Those declarations again, for another container's size. */
- (void)tr_resolveForContainerWidth:(TRFloat)width height:(TRFloat)height;
- (void)tr_shareDeclarationsOf:(TRStyle *)s;
@end

/* TRAnchor.m: 1 taken, 0 not valid, -1 not one of its declarations. */
TR_EXTERN int TRSetAnchorDeclaration(NSString *p, NSString *v, NSDictionary *_Nullable *_Nonnull anchor);
TR_EXTERN BOOL TRHasAnchors(NSString *v);
/* A length, %, or function of them worked out for this 100%. */
TR_EXTERN BOOL TRLengthNow(NSString *text, TRFloat whole, TRFloat *out);

/* min() and the like of px and % held now, by all styles (for tests). */
TR_EXTERN int TRMathSlotsInUse(void);
/* ...and the texts they're looked up by: as many. */
TR_EXTERN int TRMathTextsKnown(void);

TR_ASSUME_NONNULL_END

#endif
