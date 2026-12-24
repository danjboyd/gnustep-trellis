/* TRInspect.h - check and picture a Trellis screen from inside an app:
   its frame tree, layout lint and a PNG snapshot (since 0.13). These are
   what trellis-render does, as library calls.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRINSPECT_H
#define TRELLIS_TRINSPECT_H

#import <AppKit/AppKit.h>
#import "TRMarkup.h"
#import "TRLint.h"
#import "TRElementRegistry.h"

TR_ASSUME_NONNULL_BEGIN

/* The frame tree of a laid-out view, as trellis-render writes it to
   frames.json under "root": each node's id, class, frame relative to its
   parent, text, measured and needed sizes, resolved colours and children.
   A view the loader built also carries "line", its element's source line.
   The root also has "windowBackground". Colours resolve under the view's
   appearance (macOS) or the running theme (GNUstep). Main thread only. */
TR_EXTERN NSDictionary<NSString *, id> *TRFrameTreeForView(NSView *root) TR_MAIN_THREAD;

/* Lint for a view as it is laid out now (no relayout): the same rules
   as trellis-render --lint, against a viewport of the given size.
   Findings carry line when the view came from the loader. */
TR_EXTERN NSArray<TRLintFinding *> *TRLintFindingsForView(NSView *root, NSSize viewport) TR_MAIN_THREAD;

/* Options for checking or picturing a document. */
TR_MAIN_THREAD
@interface TRInspectOptions : NSObject
/* Outlets and actions are checked against this class, as the loader
   checks them against an owner, but nothing is bound: no instance is
   made or touched. Nil: not checked. */
@property (nonatomic, nullable) Class ownerClass;
/* Sample content applied after loading (+[TRLoader applySample:...]). */
@property (nonatomic, copy, nullable) NSDictionary<NSString *, id> *sample;
/* The viewport height; 0 (the default) is the content's height at each
   width, as trellis-render does without --height. */
@property (nonatomic) CGFloat height;
/* App-defined elements and the allow-list, as TRLoadOptions (since
   0.13). Factories run with isInspecting set and no owner. */
@property (nonatomic, strong, nullable) TRElementRegistry *registry;
@property (nonatomic, copy, nullable) NSSet<NSString *> *allowedElements;
/* As TRLoadOptions.allowedActions (since 0.13). */
@property (nonatomic, copy, nullable) NSSet<NSString *> *allowedActions;
/* Also report TRTokensOnlyFindings for the document (rule "token";
   since 0.13): for documents an agent writes. */
@property (nonatomic) BOOL tokensOnly;
/* Also report TRRolesFindings (rule "role"; since 0.13), and a warning
   for each registry element that shadows a role. */
@property (nonatomic) BOOL roles;
/* As TRLoadOptions.bindsOutlets (default YES): NO checks actions against
   ownerClass but not outlets. */
@property (nonatomic) BOOL bindsOutlets;
@end

/* Lints the document at each width as trellis-render does: loaded fresh
   for each width and laid out offscreen at exactly that size (no window
   is shown, focus is left alone), so the findings are the tool's. Each finding
   carries its width. A document that doesn't load gives one error
   finding instead (rule element, outlet, action or build, with line), as
   the loader stops at its first error. */
TR_EXTERN NSArray<TRLintFinding *> *TRLintFindingsForDocument(TRMarkupDocument *document,
                                                              NSArray<NSNumber *> *widths,
                                                              TRInspectOptions * _Nullable options) TR_MAIN_THREAD;

typedef NS_ENUM(NSInteger, TRSnapshotAppearance) {
  TRSnapshotAppearanceCurrent = 0,  /* the app's own */
  TRSnapshotAppearanceLight,
  TRSnapshotAppearanceDark
};

TR_EXTERN NSErrorDomain const TRSnapshotErrorDomain;
typedef NS_ENUM(NSInteger, TRSnapshotErrorCode) {
  TRSnapshotErrorLoad = 1,                  /* the document doesn't load (underlying error in NSUnderlyingErrorKey) */
  TRSnapshotErrorNotDrawable = 2,           /* the view is in no window and has a superview (GNUstep) */
  TRSnapshotErrorAppearanceUnavailable = 3, /* light or dark asked for where it can't be forced */
  TRSnapshotErrorEncode = 4                 /* no bitmap or PNG came out */
};

TR_MAIN_THREAD
@interface TRSnapshot : NSObject
/* The view drawn as it is now, at its size, on the window background.
   On GNUstep a view with no window and no superview is drawn in a
   borderless offscreen window, then taken out again. */
+ (nullable NSBitmapImageRep *)bitmapForView:(NSView *)view error:(NSError **)error;
+ (nullable NSData *)PNGForView:(NSView *)view error:(NSError **)error;
/* rep at one pixel per point for a view of the given size, scaled down
   (high-quality interpolation) when it was drawn at a backing scale
   (-GSScaleFactor 2, a Retina screen); rep itself when it's already 1x.
   Snapshots are 1x whatever the screen (docs/building.md). Since 0.14. */
+ (NSBitmapImageRep *)bitmapAtOnePixelPerPoint:(NSBitmapImageRep *)rep size:(NSSize)points;
/* The document loaded fresh, laid out at the width (height: the
   options' or the content's), and drawn offscreen.
   Appearance: on macOS light and dark are forced on the screen alone.
   GNUstep has no per-view appearance, and its themes read their colour
   scheme at launch, so only TRSnapshotAppearanceCurrent works there;
   light or dark gives TRSnapshotErrorAppearanceUnavailable. */
+ (nullable NSData *)PNGForDocument:(TRMarkupDocument *)document
                              width:(CGFloat)width
                         appearance:(TRSnapshotAppearance)appearance
                            options:(nullable TRInspectOptions *)options
                              error:(NSError **)error;
@end

TR_ASSUME_NONNULL_END

#endif
