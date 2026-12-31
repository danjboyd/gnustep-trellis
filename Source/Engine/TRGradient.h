/* TRGradient.h - background's linear-gradient() and -tr-material(), parsed
   (since 0.20; not installed). Foundation only: the view paints it
   (TRBackground.m), and lint reads it for what's wrong.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRGRADIENT_H
#define TRELLIS_TRGRADIENT_H

#import "TRTypes.h"
#import "TRDefines.h"

TR_ASSUME_NONNULL_BEGIN

/* CSS Images 3's linear gradient: a line through the box's middle and
   colours along it. */
@interface TRGradient : NSObject
/* nil when it isn't one, with what's wrong. */
+ (nullable instancetype)gradientWithCSS:(NSString *)css why:(NSString * _Nullable * _Nullable)why;
/* The colours as written, one per stop. */
@property (nonatomic, readonly) NSArray<NSString *> *colours;
/* Where the line starts and ends in a box, y down. */
- (void)getStart:(TRPoint *)start end:(TRPoint *)end inSize:(TRSize)size;
/* Each stop's place along a line that long, 0 its start and 1 its end;
   never less than the one before. */
- (void)getPlaces:(double *)places forLength:(double)length;
@end

TR_EXTERN BOOL TRIsGradient(NSString * _Nullable css);
/* What's wrong with a background (var()s replaced) that has a function of
   ours in it, or nil. */
TR_EXTERN NSString * _Nullable TRBackgroundProblem(NSString *css);

/* The materials a pack can have a look for, and the one a background
   names: -tr-material(sidebar) is "sidebar". */
TR_EXTERN NSArray<NSString *> *TRMaterialNames(void);
TR_EXTERN NSString * _Nullable TRMaterialIn(NSString * _Nullable css);

TR_ASSUME_NONNULL_END

#endif
