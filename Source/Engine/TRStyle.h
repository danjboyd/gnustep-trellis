/* TRStyle.h - the CSS properties of one Trellis box.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRSTYLE_H
#define TRELLIS_TRSTYLE_H

#import "TRTypes.h"

TR_ASSUME_NONNULL_BEGIN

@class TRNode;


/* A TRStyle holds the layout properties of one box using exact CSS names
   and initial values. Three ways to set them, all equivalent:

     style.flexDirection = TRFlexDirectionColumn;          // typed
     [style setValue:@"column" forProperty:@"flex-direction"];  // name/value
     [style applyDeclarations:@"flex-direction: column; gap: 8px" error:NULL];

   Declarations that are not layout properties (background-color, color,
   font-size, border-radius, ...) are kept in -otherDeclarations for the
   view layer. There are no selectors and no cascade. */
@interface TRStyle : NSObject <NSCopying>

+ (instancetype)style;
/* Parse a declaration block: "display:flex; gap: 8px; padding: 4px 8px".
   Returns nil and fills *error on a syntax error or unknown value. */
+ (nullable instancetype)styleWithDeclarations:(NSString *)declarations error:(NSError **)error;
+ (nullable instancetype)styleWithDeclarations:(NSString *)declarations
    TR_DEPRECATED("Use +styleWithDeclarations:error: (this one hides why it returned nil)") TR_SWIFT_UNAVAILABLE;
/* Keys: camelCase or kebab-case CSS names. Values: NSNumber (px) or
   NSString (any CSS value: "50%", "auto", "1 1 0", "4px 8px"). */
+ (nullable instancetype)styleWithDictionary:(NSDictionary<NSString *, id> *)dict error:(NSError **)error;

- (BOOL)applyDeclarations:(NSString *)declarations error:(NSError **)error;
- (BOOL)applyDictionary:(NSDictionary<NSString *, id> *)dict error:(NSError **)error;
/* One property by CSS name (camelCase or kebab-case). */
- (BOOL)setCSSValue:(id)value forProperty:(NSString *)property error:(NSError **)error;
- (BOOL)setValue:(id)value forProperty:(NSString *)property error:(NSError **)error
    TR_DEPRECATED("Use -setCSSValue:forProperty:error: (this name reads like key-value coding)");

/* Non-layout declarations, keyed by kebab-case name, values as written. */
@property (nonatomic, readonly) NSDictionary<NSString *, NSString *> *otherDeclarations;

/* The box this style belongs to; changes mark it dirty. */
@property (nonatomic, weak, nullable) TRNode *owner;

/* Typed accessors. */
@property (nonatomic) TRDisplay display;
@property (nonatomic) TRPosition position;
@property (nonatomic) TRDirection direction;
@property (nonatomic) TRFlexDirection flexDirection;
@property (nonatomic) TRFlexWrap flexWrap;
@property (nonatomic) TRAlign justifyContent;
@property (nonatomic) TRAlign alignItems;
@property (nonatomic) TRAlign alignSelf;
@property (nonatomic) TRAlign alignContent;
@property (nonatomic) TROverflow overflow;
@property (nonatomic) TRBoxSizing boxSizing;
@property (nonatomic) TRFloat flexGrow;
@property (nonatomic) TRFloat flexShrink;
@property (nonatomic) TRValue flexBasis;
@property (nonatomic) TRValue width;
@property (nonatomic) TRValue height;
@property (nonatomic) TRValue minWidth;
@property (nonatomic) TRValue minHeight;
@property (nonatomic) TRValue maxWidth;
@property (nonatomic) TRValue maxHeight;
@property (nonatomic) TRFloat aspectRatio;
@property (nonatomic) TRValue rowGap;
@property (nonatomic) TRValue columnGap;
@property (nonatomic) NSInteger order;
- (TRValue)marginForEdge:(TREdge)edge;
- (void)setMargin:(TRValue)v forEdge:(TREdge)edge;
- (TRValue)paddingForEdge:(TREdge)edge;
- (void)setPadding:(TRValue)v forEdge:(TREdge)edge;
- (TRValue)borderWidthForEdge:(TREdge)edge;
- (void)setBorderWidth:(TRValue)v forEdge:(TREdge)edge;
- (TRValue)insetForEdge:(TREdge)edge;
- (void)setInset:(TRValue)v forEdge:(TREdge)edge;
/* Convenience: all four edges; both gaps. */
- (void)setMarginForAllEdges:(TRValue)v;
- (void)setPaddingForAllEdges:(TRValue)v;
- (void)setRowAndColumnGap:(TRValue)v;
- (void)setMargin:(TRValue)v TR_DEPRECATED("Use -setMarginForAllEdges:");
- (void)setPadding:(TRValue)v TR_DEPRECATED("Use -setPaddingForAllEdges:");
- (void)setGap:(TRValue)v TR_DEPRECATED("Use -setRowAndColumnGap:");

/* The style as CSS declarations, non-initial values only. */
@property (nonatomic, readonly, copy) NSString *cssText;
- (NSString *)declarationString TR_DEPRECATED("Use cssText");

@end

/* Properties TRStyle accepts (they land in otherDeclarations) that
   nothing applies yet: a stylesheet that uses them loads, but they have
   no effect. trellis-lint warns about them (rule `unsupported`). The set
   shrinks as they are implemented. Since 0.12. */
TR_EXTERN NSSet<NSString *> *TRUnsupportedProperties(void);

TR_EXTERN NSErrorDomain const TRStyleErrorDomain;
/* Codes in TRStyleErrorDomain (since 0.12; the values are those Trellis
   has always used). The message (localizedDescription) may change. */
typedef NS_ENUM(NSInteger, TRStyleErrorCode) {
  TRStyleErrorInvalidDeclaration = 1,   /* a syntax error or unknown property or value */
  TRStyleErrorInvalidStyleObject = 2,   /* +[TRNode nodeWithStyle:] given something else */
  TRStyleErrorInvalidCondition = 3,     /* a container-query condition it can't read */
  TRStyleErrorNotASubview = 4           /* a TRBoxView call named a view that isn't its subview */
};

TR_ASSUME_NONNULL_END

#endif
