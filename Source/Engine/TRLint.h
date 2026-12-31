/* TRLint.h - layout checks over a frames.json tree (Foundation only).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRLINT_H
#define TRELLIS_TRLINT_H

#import <Foundation/Foundation.h>
#import "TRDefines.h"

TR_ASSUME_NONNULL_BEGIN

/* Checks a frame tree as written by trellis-render (each node: id, class,
   x, y, width, height relative to its parent; optional text, intrinsic,
   needed, overflow, position, hidden, children). Returns findings:
   {rule, severity ("error"|"warning"), id, path, message}.

   Rules: clipped-text, undersized, stretched, collapsed, overlap, overflow,
   offscreen, low-contrast (with resolved colours), and touch-target: a
   node marked "interactive" smaller than 24x24 px whose 24 px circle
   reaches another target (WCAG 2.2, 2.5.8, with its spacing exception). */
TR_EXTERN NSArray<NSDictionary<NSString *, id> *> *TRLintFrameTree(NSDictionary<NSString *, id> *root,
                                                                   double viewportWidth,
                                                                   double viewportHeight);

/* The same findings as objects (since 0.12). TRLintFrameTree stays the
   form the tools write as JSON (-dictionaryRepresentation gives it). */
typedef NSString *TRLintRule TR_EXTENSIBLE_STRING_ENUM;
TR_EXTERN TRLintRule const TRLintRuleClippedText;
TR_EXTERN TRLintRule const TRLintRuleUndersized;
TR_EXTERN TRLintRule const TRLintRuleStretched;
TR_EXTERN TRLintRule const TRLintRuleCollapsed;
TR_EXTERN TRLintRule const TRLintRuleOverlap;
TR_EXTERN TRLintRule const TRLintRuleOverflow;
TR_EXTERN TRLintRule const TRLintRuleOffscreen;
TR_EXTERN TRLintRule const TRLintRuleLowContrast;
TR_EXTERN TRLintRule const TRLintRuleTouchTarget;
/* A view with a transform is drawn over a later sibling it reaches, which
   without one would be over it. Since 0.21. */
TR_EXTERN TRLintRule const TRLintRuleTransformCovers;
/* A <split> pane with a margin, which the split ignores (since 0.13). */
TR_EXTERN TRLintRule const TRLintRuleSplitPaneMargin;
/* A shown <split> pane that got no room (since 0.13.1). */
TR_EXTERN TRLintRule const TRLintRuleSplitPaneSqueezed;
/* Padding on a label or text field, which doesn't inset its text (since
   0.13.1). */
TR_EXTERN TRLintRule const TRLintRuleLabelPadding;
/* Load errors reported as findings by TRLintFindingsForDocument (since
   0.13): an element the loader doesn't know or doesn't allow, an id with
   no outlet on the owner class, an action the owner class doesn't
   implement, and any other build error. */
TR_EXTERN TRLintRule const TRLintRuleElement;
TR_EXTERN TRLintRule const TRLintRuleOutlet;
TR_EXTERN TRLintRule const TRLintRuleAction;
TR_EXTERN TRLintRule const TRLintRuleBuild;
/* A registered element's prop missing, unknown or invalid (since 0.13). */
TR_EXTERN TRLintRule const TRLintRuleProp;
/* A literal colour or length where a design token is required (tokens-only
   mode, since 0.13). */
TR_EXTERN TRLintRule const TRLintRuleToken;

typedef NS_ENUM(NSInteger, TRLintSeverity) {
  TRLintSeverityWarning = 0,
  TRLintSeverityError
};

@interface TRLintFinding : NSObject <NSCopying>
@property (nonatomic, readonly, copy) TRLintRule rule;
@property (nonatomic, readonly) TRLintSeverity severity;
/* The node's id, if it has one. */
@property (nonatomic, readonly, copy, nullable) NSString *identifier;
/* Where the node is in the tree ("root/2/0"). */
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly, copy) NSString *message;
/* The source line of the node's element, when the tree was built by the
   loader (since 0.13); 0 if unknown. */
@property (nonatomic, readonly) NSUInteger line;
/* The viewport width the finding was found at, from
   TRLintFindingsForDocument (since 0.13); 0 otherwise. */
@property (nonatomic, readonly) double width;
/* {rule, severity, id, path, message}, as TRLintFrameTree returns, plus
   line and width when known. */
@property (nonatomic, readonly) NSDictionary<NSString *, id> *dictionaryRepresentation;
- (instancetype)init TR_UNAVAILABLE;
+ (instancetype)new TR_UNAVAILABLE;
@end

TR_EXTERN NSArray<TRLintFinding *> *TRLintFindings(NSDictionary<NSString *, id> *root,
                                                 double viewportWidth, double viewportHeight);

TR_ASSUME_NONNULL_END

#endif
