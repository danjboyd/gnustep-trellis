/* TRNode.h - a box in a Trellis layout tree.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRNODE_H
#define TRELLIS_TRNODE_H

#import "TRTypes.h"
#import "TRStyle.h"

TR_ASSUME_NONNULL_BEGIN

/* Measures a leaf's content box. `available` is a constraint on the
   content box (padding and border already removed), to be read according
   to the mode (see TRMeasureMode). Return the content size. */
typedef TRSize (^TRMeasureBlock)(TRSize available,
                                 TRMeasureMode widthMode,
                                 TRMeasureMode heightMode);

/* The first baseline of a leaf at its final size, measured from the top
   of its border box. */
typedef TRFloat (^TRBaselineBlock)(TRSize size);

/* A box. Every box with children is a flex container (Trellis v1 has no
   block layout); a box without children is a leaf, sized by its style or
   by its measure block.

   A TRNode tree is pure geometry: it knows nothing about views, so the
   engine runs identically on GNUstep, on macOS and in tests. */
@interface TRNode : NSObject

+ (instancetype)node;
/* A node whose style is parsed from a dictionary (see TRStyle) or a
   CSS declaration string. Raises NSInvalidArgumentException on a bad
   style: styles are code, and a typo should fail loudly. */
+ (instancetype)nodeWithStyle:(nullable id)styleDictionaryOrString;
/* The same from a declaration string, reporting a bad one instead of
   raising (since 0.12). */
+ (nullable instancetype)nodeWithDeclarations:(NSString *)declarations error:(NSError **)error;
+ (instancetype)nodeWithStyle:(nullable id)styleDictionaryOrString
                     children:(nullable NSArray<TRNode *> *)children;

/* The node's style. Mutating it marks the node dirty. Setting it copies. */
@property (nonatomic, copy) TRStyle *style;

/* Hidden: laid out as if `display: none`, whatever the style says, so
   showing it again restores the style's own display. Marks it dirty. */
@property (nonatomic, getter=isHidden) BOOL hidden;

/* Optional name, used in frame dumps and lint messages. */
@property (nonatomic, copy, nullable) NSString *identifier;

/* Any object the client wants to attach (the view layer stores its view). */
@property (nonatomic, weak, nullable) id context;

@property (nonatomic, readonly) NSArray<TRNode *> *children;
@property (nonatomic, readonly, weak, nullable) TRNode *parent;
- (void)addChild:(TRNode *)child;
- (void)insertChild:(TRNode *)child atIndex:(NSUInteger)index;
- (void)removeChild:(TRNode *)child;
- (void)removeAllChildren;

@property (nonatomic, copy, nullable) TRMeasureBlock measureBlock;
@property (nonatomic, copy, nullable) TRBaselineBlock baselineBlock;
/* A measured node lands on the pixel grid as text does: its far edge
   pushed out, so text is never cut. YES (since 0.14) for a measured node
   that isn't text, a container sized by what it holds (a <split>): it's
   rounded at both edges, as a box is, so it never overlaps the next item
   by a pixel. Default NO. */
@property (nonatomic) BOOL roundsAsBox;

/* Invalidates cached measurements of this node and its ancestors. Call it
   when a leaf's content (and so its measure result) changes. */
- (void)markDirty;
@property (nonatomic, readonly, getter=isDirty) BOOL dirty;

/* Lays out the tree rooted here. A defined available width or height
   lays the root out at exactly that size, unless the root's own style
   sets its size; NAN leaves that dimension to the content. */
- (void)layoutWithAvailableSize:(TRSize)available;
- (void)layoutWithAvailableSize:(TRSize)available direction:(TRDirection)direction;

/* Pixel-grid rounding applied after layout: frames are snapped to
   1/pixelScale. Default 1 (whole points). 0 disables rounding. */
@property (nonatomic) TRFloat pixelScale;
/* As a root, at a fractional pixelScale: how far its own origin is past a
   device pixel, in points. The tree is rounded to the device's pixels, not
   to steps from an origin between two. 0, 0 by default; no effect at a
   whole pixelScale. */
- (void)setPixelOffsetX:(TRFloat)x y:(TRFloat)y;

/* Results, valid after layout. */
@property (nonatomic, readonly) TRRect layoutFrame;      /* border box, relative to the parent's border box */
@property (nonatomic, readonly) TRDirection layoutDirection;
@property (nonatomic, readonly) TRSize contentSize;      /* extent of children, for scrolling */
- (TRFloat)layoutPaddingForEdge:(TREdge)edge;
- (TRFloat)layoutBorderForEdge:(TREdge)edge;
- (TRFloat)layoutMarginForEdge:(TREdge)edge;
/* Frame relative to the root of the tree. */
- (TRRect)absoluteFrame;
/* YES when the last layout of this node's tree neither laid this node or
   anything below it out anew nor moved it on the pixel grid: every frame
   in the subtree is what it was before that layout. For view layers that
   copy frames to views (since 0.12). */
@property (nonatomic, readonly) BOOL subtreeUnchangedInLastLayout;
/* The first baseline, from the top of the border box. */
- (TRFloat)layoutBaseline;
/* YES if the node's content (measured size) does not fit its frame. */
@property (nonatomic, readonly) BOOL hasOverflow;

/* The laid-out tree as JSON-ready dictionaries:
   {id, x, y, width, height, style, children:[...]} */
- (NSDictionary<NSString *, id> *)frameDump;

@end

@interface TRNode (ContainerQueries)

/* Container queries. `condition` is evaluated against the inner width of
   the nearest ancestor whose style has `container-type: inline-size` (or
   the root, if there is none), after each layout pass; when it matches,
   `declarations` are applied on top of the node's style. Accepted forms:
   "(min-width: 560px)", "(max-width: 400px)", "width >= 560px",
   "width < 400px", joined with "and". Set the node's base style before
   adding conditions. */
- (BOOL)addConditionalStyle:(NSString *)declarations
                       when:(NSString *)condition
                      error:(NSError **)error;
/* Named states for "(-tr-state: NAME)" conditions (since 0.13; the view
   layer sets focus-within on role roots). Setting one marks the node
   dirty; the condition applies at the next layout. */
- (void)setTrellisState:(NSString *)state active:(BOOL)active;
- (BOOL)hasTrellisState:(NSString *)state;
/* Zoom (since 0.14): "(min-scale: 1.6)" and "(max-scale: 0.4)"
   conditions (CSS @zoom rules) match against the trellisZoom of the
   tree's root (a <canvas> sets it on each child; 1 elsewhere). Setting a
   different value marks the root dirty if any node in the tree has a
   zoom condition. */
@property (nonatomic) CGFloat trellisZoom;
/* The scales the tree's zoom conditions switch at (NSNumbers). */
- (NSSet<NSNumber *> *)zoomThresholds;
/* The conditions that matched in the last layout. */
@property (nonatomic, readonly) NSArray<NSString *> *matchedConditions;

/* Internal (docs/api.md): where a container-query lookup continues when it
   reaches this root without finding a container. The view layer sets it
   on a scroller's content tree to the scroller's own node, so queries in
   scrolled content test the container outside the scroller. */
@property (nonatomic, weak, nullable) TRNode *containerQueryParent;

@end

TR_ASSUME_NONNULL_END

#endif
