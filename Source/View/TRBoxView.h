/* TRBoxView.h - an NSView container laid out by Trellis.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRBOXVIEW_H
#define TRELLIS_TRBOXVIEW_H

#import <AppKit/AppKit.h>
#import "TrellisEngine.h"
#import "TRGesture.h"

TR_ASSUME_NONNULL_BEGIN

/* A TRBoxView is a flex container whose children are real NSViews.

   - Subviews are laid out by their Trellis styles. Leaves (NSControls and
     other views) are measured by their cell size or intrinsicContentSize,
     so themes keep drawing them exactly as before: Trellis only sets
     frames.
   - Nested TRBoxViews join their parent's box tree, so a whole screen is
     laid out in one pass.
   - The outermost TRBoxView lays out whenever its size changes. To its own
     superview it is an ordinary view: it can sit inside autoresizing-mask
     or Auto Layout parents, and reports its laid-out size as
     intrinsicContentSize.
   - Non-layout declarations are applied as drawing: background-color,
     border-color, border-radius on boxes; color, font-size, font-weight,
     text-align on text controls. */
/* A view whose focusable descendants are not its subviews in order
   (TRVirtualBox): Trellis collects key views from these subtrees, in
   this order, instead. */
@protocol TRKeyViewProvider <NSObject>
/* The subtrees whose controls join the key-view loop, in order. The
   provider may list itself: it is then a Tab stop at that place (if it
   accepts first responder), as a split is between its first two panes. */
- (NSArray<NSView *> *)trellisKeyViewSubtrees;
@end

@class TRBoxView;
/* A window whose size follows its content box (a shown <dialog>'s
   panel): before each layout of its content view, the window may
   resize itself to the content's new natural size. */
@protocol TRContentSizedWindow <NSObject>
- (void)trellisFitContentBox:(TRBoxView *)box;
@end

/* Main-thread only, like AppKit (docs/api.md, "Threading and
   performance"). */
TR_MAIN_THREAD
@interface TRBoxView : NSView

+ (instancetype)boxWithStyle:(nullable NSString *)declarations;
- (instancetype)initWithStyle:(nullable NSString *)declarations;

/* This box's node in the layout tree. */
@property (nonatomic, readonly) TRNode *node;
/* Shorthand for node.style. */
@property (nonatomic, copy) TRStyle *style;
/* Style strings come in pairs: the ...error: form reports a bad
   declaration (TRStyleErrorDomain); the short form raises
   NSInvalidArgumentException, for styles written in code where a typo
   should fail loudly. Valid declarations before a bad one still apply.
   In Swift the error forms are the throwing apply...() and
   addSubview(_:validatingStyle:) (their ObjC names would collide with
   the short forms').
   The set... methods merge, like element.style.setProperty in a browser,
   not like replacing style.cssText: each call changes only the
   properties it names. Everything else stays, including what the markup's
   style= and class rules set, and anything an earlier call set. To undo
   a property, name it: `height: auto`, or `initial` (the property's
   initial value). For a layout that switches at a width, prefer an
   @container rule in the stylesheet, or -addConditionalStyle:when:. It
   applies only while its condition holds, so nothing is left over. */
- (BOOL)setStyleDeclarations:(NSString *)declarations error:(NSError **)error
    TR_SWIFT_NAME(applyStyleDeclarations(_:));
- (void)setStyleDeclarations:(NSString *)declarations;

/* Adds a subview with its style (inline CSS declarations; nil = default).
   Plain -addSubview: works too and gives the view a default style. */
- (void)addSubview:(NSView *)view style:(nullable NSString *)declarations;
/* The same, reporting a bad declaration instead of raising (since 0.12).
   The view is added either way, with the declarations before the bad
   one applied. */
- (BOOL)addSubview:(NSView *)view style:(nullable NSString *)declarations error:(NSError **)error
    TR_SWIFT_NAME(addSubview(_:validatingStyle:));
- (nullable TRNode *)nodeForSubview:(NSView *)view;
- (BOOL)setStyleDeclarations:(NSString *)declarations forSubview:(NSView *)view
                        error:(NSError **)error TR_SWIFT_NAME(applyStyleDeclarations(_:forSubview:));
- (void)setStyleDeclarations:(NSString *)declarations forSubview:(NSView *)view;
/* Hides or shows a subview (markup: hidden="yes"). A hidden subview is
   laid out as if `display: none`, but its style is left alone, so showing
   it again needs no `display:` of its own. (A plain -setHidden: on the
   view doesn't last: the next layout shows or hides views by their
   style.) isSubviewHidden: is YES for either hidden or display: none. */
- (void)setHidden:(BOOL)hidden forSubview:(NSView *)view;
/* A click anywhere in the box (outside `target` itself, which handles its
   own) calls the handler: a switch-row's whole row toggles its switch
   (since 0.13). nil removes it. */
- (void)tr_setClickTarget:(nullable NSView *)target handler:(nullable void (^)(void))handler;
/* What a double click and Return do instead, once there's a click handler
   (a <list-row>'s open-action=, 0.23). For TRLoader. */
- (void)tr_setOpenHandler:(nullable void (^)(void))handler;
- (BOOL)isSubviewHidden:(NSView *)view;

/* Container queries (see TRNode). */
- (BOOL)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                      error:(NSError **)error TR_SWIFT_NAME(applyConditionalStyle(_:when:));
- (BOOL)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                 forSubview:(NSView *)view error:(NSError **)error
    TR_SWIFT_NAME(applyConditionalStyle(_:when:forSubview:));
- (void)addConditionalStyle:(NSString *)declarations when:(NSString *)condition;
- (void)addConditionalStyle:(NSString *)declarations when:(NSString *)condition
                 forSubview:(NSView *)view;

/* Call after changing a subview's content (text, image) outside Trellis;
   it is remeasured on the next layout. Text and title changes of
   NSControls are noticed automatically. */
- (void)invalidateSubview:(NSView *)view;

/* Lays out now (only meaningful on the outermost box). */
/* The size this box wants at a given width (since 0.13): the height its
   content lays out to. Size a window to its form:
     [window setContentSize: [root fittingSizeForWidth: 600]];
   0 for the width gives the natural (max-content) width too. The box's
   current layout is restored. */
- (NSSize)fittingSizeForWidth:(CGFloat)width;
/* Sizes this box's window so the box gets its fitting size at `width`,
   allowing for what else the window puts in its content area (a
   window-header's command bar on some themes). The box must be in a
   window. */
- (void)sizeWindowToFitWidth:(CGFloat)width;
/* The window follows this box's height (since 0.22): when the content grows
   or shrinks, the window does too, with its top edge where it was. In
   markup, size-window="height" on the document's root. The box has to be
   the window's contentView. The width stays the person's; a height they
   drag to goes back to the content's when they let go. The window's
   minSize and maxSize hold, and it is never taller than the screen. Not
   while it's full screen or zoomed. */
@property (nonatomic) BOOL sizesWindowHeight;           /* default NO */
- (void)layoutTrellis;
/* Coalesced layout, like AppKit's needsLayout (since 0.12). Changes
   (styles, subviews, content, hidden flags) mark the tree, and it is
   laid out once, before the next display. -setNeedsTrellisLayout marks
   it for a change Trellis can't see; -layoutTrellisIfNeeded lays out
   now only if something is pending (otherwise it costs nothing): call
   it before reading frames right after a change, instead of
   -layoutTrellis, which always lays out. Any box of the tree will do. */
@property (nonatomic, readonly) BOOL needsTrellisLayout;
- (void)setNeedsTrellisLayout;
- (void)layoutTrellisIfNeeded;
/* The outermost TRBoxView of this tree. */
@property (nonatomic, readonly) TRBoxView *rootBox;
/* The direction this box's layout tree inherits: the enclosing box's at
   this point (across split panes and scroll views), else the app's user
   interface layout direction, else ltr. `direction` in a style overrides
   it. (since 0.6) */
@property (nonatomic, readonly) TRDirection inheritedLayoutDirection;
/* Layout transitions (opt-in). A box whose style has
   `-tr-layout-transition: 200ms [ease-out | linear | ease-in-out]`
   animates its subviews (and, unless they say `none`, nested boxes'
   subviews) from their old frames to their new ones when a layout comes
   from a content or style change: a view shown or hidden, a class or style
   swapped, text that grew. Resizing the window never animates, views
   appearing for the first time just appear, and a new change mid-way
   starts from where the views are. Off when the user asks for reduced
   motion: the system setting on Cocoa, the TRReduceMotion default or
   TRELLIS_REDUCE_MOTION=1 on GNUstep, or +setReducesMotionOverride:. */
- (void)layoutTrellisAnimated;          /* this layout animates (if the style says) */
/* Animates what `changes` changes, as if every view in this window said
   `transition: all <timing>` for it (since 0.16): colours, opacity, radii
   and places. timing is a time, a curve and a delay ("250ms ease-out"); it
   raises for anything else. A view's own `transition` goes before it,
   property by property, and `transition: none` keeps the view out.

   Changes made before the call are taken up first, without this motion.
   The block's own are laid out before the call returns. completion is
   called later, once, from the run loop: YES when everything is there (at
   once under reduced motion, or with nothing to move), NO when another
   call or a layout that moves something cut it short, or nobody could see it any more. A call
   inside `changes` is part of the outer one, with the outer's time.
   docs/agents.md section 3. */
- (void)animate:(NSString *)timing changes:(void (^)(void))changes
     completion:(nullable void (^)(BOOL finished))completion;
@property (nonatomic, readonly, getter=isAnimatingLayout) BOOL animatingLayout;
@property (class, nonatomic, readonly) BOOL reducesMotion;
/* Frame-budget scheduling (draft, Phase D). YES: a change that comes
   within one frame (1/60 s) of the tree's last layout waits for that
   frame's deadline, so a burst of changes lays out once per frame; a
   lone change still lays out on the next run-loop turn. Until the
   deferred layout runs the tree doesn't draw (no stale frames), and
   -layoutTrellisIfNeeded, -layoutTrellis, hit-testing and the key-view
   loop run it at once. NO: one layout per run-loop turn, as before.
   Default YES on GNUstep, NO on macOS (whose display cycle already
   keeps frames on time); TRELLIS_FRAME_COALESCE=0 or 1 overrides. */
@property (class, nonatomic) BOOL coalescesLayoutToFrames;
+ (void)setReducesMotionOverride:(nullable NSNumber *)reduce;   /* nil: follow the system */
/* Zoom and pan gestures (TRGesture.h; since 0.13): the action is sent to
   gestureTarget (nil: up the responder chain) with a TRGesture as the
   sender. zoom-action=, pan-action= and gesture-axis= in markup. */
@property (nonatomic, weak, nullable) id gestureTarget;
@property (nonatomic, nullable) SEL zoomAction;
@property (nonatomic, nullable) SEL panAction;
@property (nonatomic) TRGestureAxis gestureAxis;
/* Test hooks (a fixed animation clock, one animation frame) are in
   TRBoxView+Testing.h since 0.12. */

/* The height this box's content needs at a width (content changes since
   the last layout included); the layout is left as it was. */
- (CGFloat)heightForWidth:(CGFloat)width;

/* Keyboard focus order. The outermost TRBoxView links its focusable
   descendants into a nextKeyView loop after every layout: views with a
   positive tab index first (ascending), then the rest in document order;
   hidden views and tab index -1 are left out. CSS `order` doesn't change
   it, as in browsers. On GNUstep the chain is open and wraps through a
   private sentinel view (last -> sentinel -> first) that leads back in
   only while some member can become key, so a loop whose views are all
   hidden or disabled ends the search instead of spinning (GNUstep's
   -nextValidKeyView doesn't stop on its own). On Cocoa it is a
   closed ring (last -> first): AppKit's search stops by itself, and its
   key-view bookkeeping relies on the plain getters. Set
   managesKeyViewLoop = NO to build your own (Trellis then unlinks the
   views it linked). */
@property (nonatomic) BOOL managesKeyViewLoop;          /* default YES */
- (void)recalculateTrellisKeyViewLoop;
/* Interaction states (since 0.14): a box that tracks them sets the node
   states "hover" (the pointer is over it) and "pressed" (held down on it,
   or on its click target), which "(-tr-state: hover)" conditions (a role
   pack's hover and pressed kinds) style. */
- (void)tr_setTracksInteractionStates:(BOOL)on;
- (BOOL)tr_tracksInteractionStates;
- (void)tr_setInteractionState:(NSString *)state active:(BOOL)on;
/* hover-popover="id" (since 0.14): that <popover> opens, anchored to the
   box, after half a second of hover, and closes when the pointer leaves. */
- (void)tr_setHoverPopoverIdentifier:(nullable NSString *)ident;
- (nullable NSString *)tr_hoverPopoverIdentifier;
/* The first view in the loop (for -[NSWindow setInitialFirstResponder:]). */
@property (nonatomic, readonly, nullable) NSView *firstKeyView;
@end

/* Enables or disables a control, or every control inside a view (markup:
   disabled), and a <list-row> that can be pressed or selected (since
   0.23); labels and plain images are left as they are. Boxes, scrolled content and split panes (hidden ones too)
   are searched; a virtual box's items are not (they're rebuilt as they
   scroll: disable them from the data source). Disabled controls stay in
   the key-view loop, which skips them, so enabling one later needs no
   relayout. */
TR_EXTERN void TRSetEnabled(NSView *view, BOOL enabled)
    TR_DEPRECATED("Use -[NSView tr_setControlsEnabled:]");

/* The tab index of a view (markup: tabindex="N"); 0 when unset. */
TR_EXTERN void TRSetTabIndex(NSView *view, NSInteger index) TR_DEPRECATED("Use -[NSView tr_tabIndex]");
TR_EXTERN NSInteger TRTabIndex(NSView *view) TR_DEPRECATED("Use -[NSView tr_tabIndex]");

/* Accessibility (markup: a11y-label, label-for, role). Trellis records
   these on every platform; on Cocoa they are also set through
   NSAccessibility. GNUstep's AppKit has no accessibility setters yet, so
   there they are only readable through these functions. */
TR_EXTERN void TRSetAccessibilityLabel(NSView *view, NSString *_Nullable label)
    TR_DEPRECATED("Use -[NSView tr_accessibilityLabel]");
/* The explicit label, else the text of the view's title view, else nil. */
TR_EXTERN NSString *_Nullable TRAccessibilityLabel(NSView *view)
    TR_DEPRECATED("Use -[NSView tr_accessibilityLabel]");
/* The label that names a control (markup: <label label-for="id">). */
TR_EXTERN void TRSetAccessibilityTitleView(NSView *view, NSView *_Nullable titleView)
    TR_DEPRECATED("Use -[NSView tr_accessibilityTitleView]");
TR_EXTERN NSView *_Nullable TRAccessibilityTitleView(NSView *view)
    TR_DEPRECATED("Use -[NSView tr_accessibilityTitleView]");
/* "group" (a named container) or "none" (hidden from assistive apps). */
TR_EXTERN void TRSetAccessibilityRole(NSView *view, NSString *_Nullable role)
    TR_DEPRECATED("Use -[NSView tr_accessibilityRole]");
TR_EXTERN NSString *_Nullable TRAccessibilityRole(NSView *view)
    TR_DEPRECATED("Use -[NSView tr_accessibilityRole]");
/* Collections (TRVirtualBox): role "list" or "grid" with the item count
   (and column count; 0 for lists), and each item's index, row and
   column. Cocoa: AXList / AXGrid, accessibilityRowCount,
   accessibilityColumnCount, accessibilityIndex. */
TR_EXTERN void TRSetAccessibilityCollection(NSView *view, NSString *role, NSInteger count, NSInteger columns);
TR_EXTERN BOOL TRAccessibilityCollection(NSView *view, NSInteger *_Nullable count,
                                         NSInteger *_Nullable columns);
TR_EXTERN void TRSetAccessibilityPosition(NSView *view, NSInteger index, NSInteger row, NSInteger column);
/* NO if the view has no position (not an item of a collection). */
TR_EXTERN BOOL TRAccessibilityPosition(NSView *view, NSInteger *_Nullable index,
                                       NSInteger *_Nullable row, NSInteger *_Nullable column);

/* Applies the text and colour declarations (color, font-*, text-align,
   background-color, ...) to a leaf view outside any box, as a box does
   for its subviews (template roots that are controls). */
TR_EXTERN void TRApplyLeafStyle(NSView *view, NSString *_Nullable declarations)
    TR_DEPRECATED("Use -[NSView tr_applyLeafStyle:]");

/* CSS colour strings: #rgb, #rrggbb, #rrggbbaa, rgb(), rgba(), a few
   names, and CSS system colours (Canvas, CanvasText, ...; dynamic). */
/* Trellis's per-view settings, as properties on any view (since 0.12;
   they replace the TRSet...() functions above). Markup sets them from
   tabindex=, a11y-label=, label-for= and role=. */
typedef NSString *TRAccessibilityRoleName TR_EXTENSIBLE_STRING_ENUM;
TR_EXTERN TRAccessibilityRoleName const TRAccessibilityRoleGroup;   /* a named container */
TR_EXTERN TRAccessibilityRoleName const TRAccessibilityRoleNone;    /* hidden from assistive apps */
TR_EXTERN TRAccessibilityRoleName const TRAccessibilityRoleList;    /* set by TRVirtualBox */
TR_EXTERN TRAccessibilityRoleName const TRAccessibilityRoleGrid;    /* set by TRVirtualBox */

@interface NSView (Trellis)
/* Whether the view lays out right to left: set from dir= by markup (also
   on GNUstep, whose -setUserInterfaceLayoutDirection: does nothing); unset,
   the view's -userInterfaceLayoutDirection (the app's on Cocoa). */
@property (nonatomic, getter=tr_isRightToLeft, setter=tr_setRightToLeft:) BOOL tr_rightToLeft
    TR_SWIFT_NAME(trellisRightToLeft);
/* The tab index; 0 when unset, -1 leaves the view out of the key loop. */
@property (nonatomic, setter=tr_setTabIndex:) NSInteger tr_tabIndex TR_SWIFT_NAME(trellisTabIndex);
/* Setting gives an explicit label; reading gives it, else the text of
   the title view, else nil. On Cocoa also set through NSAccessibility. */
@property (nonatomic, copy, nullable, setter=tr_setAccessibilityLabel:) NSString *tr_accessibilityLabel
    TR_SWIFT_NAME(trellisAccessibilityLabel);
/* The label that names this control (markup: <label label-for="id">). */
@property (nonatomic, weak, nullable, setter=tr_setAccessibilityTitleView:) NSView *tr_accessibilityTitleView
    TR_SWIFT_NAME(trellisAccessibilityTitleView);
@property (nonatomic, copy, nullable, setter=tr_setAccessibilityRole:) TRAccessibilityRoleName tr_accessibilityRole
    TR_SWIFT_NAME(trellisAccessibilityRole);
/* What else can be done with it (since 0.21), by name: its long press and
   its swipe's buttons. Cocoa: accessibilityCustomActions. */
@property (nonatomic, readonly, copy) NSArray<NSString *> *tr_accessibilityActions TR_SWIFT_NAME(trellisAccessibilityActions);
/* Enables or disables this control, or every control inside this view
   (markup: disabled); see TRSetEnabled above for what is searched. */
- (void)tr_setControlsEnabled:(BOOL)enabled TR_SWIFT_NAME(trellisSetControlsEnabled(_:));
/* Applies text and colour declarations to a leaf outside any box. */
- (void)tr_applyLeafStyle:(nullable NSString *)declarations TR_SWIFT_NAME(trellisApplyLeafStyle(_:));
@end

/* tooltip= and bind-tooltip= (since 0.18). Use this and not -setToolTip:
   for a view Trellis lays out: it covers the view whatever its size
   becomes, where gnustep-gui's covers the size it had. nil or "" for none.
   On Cocoa it's the accessibility help too, unless that's set.
   gnustep-gui's views have no accessibility help to set, and -toolTip is
   nil for one set here: read it from this property. */
@interface NSView (TrellisToolTip)
@property (nonatomic, copy, nullable, setter=tr_setToolTip:) NSString *tr_toolTip TR_SWIFT_NAME(trellisToolTip);
@end

/* nil for an unknown colour. */
/* CSS colours: #hex, rgb()/rgba()/hsl()/hsla(), names, CSS system colours
   (Canvas, AccentColor, ...), Trellis's -tr-* names, and (since 0.13)
   -tr-system(key[, fallback]): the System colour list's colour for key
   where the theme defines it, else the fallback. Since 0.14, var(--token
   [, fallback]) too, resolved now against the token table (the running
   theme's pack included): for a colour set in code, such as a
   TRCanvasView's backgroundColor. A theme change doesn't redo it. */
TR_EXTERN NSColor *_Nullable TRColorFromCSS(NSString *css);

TR_ASSUME_NONNULL_END

#endif
