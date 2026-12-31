/* TRLayoutAction.m - see TRLayoutAction.h.

   The messages go out in the run loop, after the layouts. What they change
   is laid out there and then, so that it's drawn with what caused it, and
   may move others with a layout-action; that goes on for a few rounds and
   no further, as with the web's ResizeObserver.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRLayoutAction.h"
#import "TRSight.h"
#import "TRScrolling.h"
#import "TRNode.h"

BOOL gTRLayoutActions = NO, gTRScrollActions = NO;

/* After the layouts of the turn (TRBoxView.m's are at 500000). */
static const NSUInteger TRLayoutActionOrder = 500100;
static const int TRLayoutActionRounds = 4;

@interface TRLayoutAction : NSObject
{
@public
  SEL action;
  __weak id target;
  BOOL chain;            /* never had a target: the responder chain */
  BOOL scroll;           /* a scroll-action */
  BOOL told, waiting;
  NSRect said, now;      /* the frame it was last told of, and the last laid out; */
  NSSize saidAll, all;   /* for a scroll view its offset and what shows, and the whole content */
}
@end
@implementation TRLayoutAction
- (BOOL)same { return told && NSEqualRects(said, now) && NSEqualSizes(saidAll, all); }
/* Where a scroll view is now; NO for one that's hidden or without a size
   (the layout that shows it asks again). */
- (BOOL)read:(NSScrollView *)v
{
  now.origin = [v trellisScrollOffset];
  now.size = [[v contentView] bounds].size;
  all = [[v documentView] frame].size;
  return now.size.width > 0 && now.size.height > 0 && ![v isHiddenOrHasHiddenAncestor];
}
@end

/* Main thread, as every box. */
static NSMapTable<NSView *, TRLayoutAction *> *gActions, *gScrolls;
static NSMutableArray<NSArray *> *gWaiting;   /* @[ view, action ]: held for the rest of the turn */

@interface TRLayoutActionSender : NSObject
+ (void)send;
@end

static TRLayoutAction *TRActionMake(SEL action, id target)
{
  TRLayoutAction *a = [TRLayoutAction new];
  a->action = action;
  a->target = target;
  a->chain = target == nil;
  return a;
}

void TRLayoutActionSet(NSView *view, SEL action, id target)
{
  if (gActions == nil) gActions = [NSMapTable weakToStrongObjectsMapTable];
  gTRLayoutActions = YES;
  [gActions setObject: TRActionMake(action, target) forKey: view];
}

void TRScrollActionSet(NSScrollView *view, SEL action, id target)
{
  if (gScrolls == nil) gScrolls = [NSMapTable weakToStrongObjectsMapTable];
  gTRScrollActions = YES;
  TRLayoutAction *a = TRActionMake(action, target);
  a->scroll = YES;
  [gScrolls setObject: a forKey: view];
}

static BOOL gSoon;
static void TRSendSoon(void)
{
  if (gSoon) return;
  gSoon = YES;
  [[NSRunLoop currentRunLoop] performSelector: @selector(send) target: [TRLayoutActionSender class] argument: nil
                                        order: TRLayoutActionOrder
                                        modes: @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]];
}

static void TRActionWaits(NSView *view, TRLayoutAction *a)
{
  if (a->waiting || [a same]) return;
  a->waiting = YES;
  if (gWaiting == nil) gWaiting = [NSMutableArray array];
  [gWaiting addObject: @[ view, a ]];
  TRSendSoon();
}

void TRLayoutActionPlaced(NSView *view, NSRect frame)
{
  TRLayoutAction *a = [gActions objectForKey: view];
  if (a == nil) return;
  a->now = frame;
  TRActionWaits(view, a);
}

void TRScrollActionMoved(NSScrollView *view)
{
  if (gTRSights) TRSightMoved(view);
  TRLayoutAction *a = [gScrolls objectForKey: view];
  if (a != nil && [a read: view]) TRActionWaits(view, a);
}

static TRBoxView *TRBoxAround(NSView *v)
{
  while (v != nil && ![v isKindOfClass: [TRBoxView class]]) v = [v superview];
  return [(TRBoxView *)v rootBox];
}

@implementation TRLayoutActionSender

/* One round's messages; YES when there were any. */
+ (BOOL)sendWaiting:(BOOL)really boxes:(NSHashTable *)boxes
{
  BOOL any = NO;
  for (NSUInteger left = [gWaiting count]; left > 0 && [gWaiting count] > 0; left--)
    {
      NSArray *w = gWaiting[0];
      [gWaiting removeObjectAtIndex: 0];
      NSView *v = w[0];
      TRLayoutAction *a = w[1];
      a->waiting = NO;
      if (a->scroll && ![a read: (NSScrollView *)v]) continue;
      if ([a same]) continue;   /* there and back */
      a->told = YES;
      a->said = a->now;
      a->saidAll = a->all;
      id target = a->target;
      if (target == nil && !a->chain) continue;
      any = YES;
      if (!really)
        {
          static NSMutableSet *logged;
          NSView *up = [v superview];
          TRNode *n = [up isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)up nodeForSubview: v] : nil;
          NSString *name = [NSString stringWithFormat: @"%@ on %@", NSStringFromSelector(a->action), n.identifier ?: NSStringFromClass([v class])];
          if (logged == nil) logged = [NSMutableSet set];
          if (![logged containsObject: name])
            NSLog(@"Trellis: %@", a->scroll ? [NSString stringWithFormat: @"scroll-action %@ keeps scrolling it or sizing its content, so it isn't sent again for now", name]
                  : [NSString stringWithFormat: @"layout-action %@ keeps changing its own frame, so it isn't sent again for now", name]);
          [logged addObject: name];
          continue;
        }
      TRBoxView *box = TRBoxAround(v);
      if (box) [boxes addObject: box];
      /* The action may run a modal panel, or raise: the rest don't wait. */
      if ([gWaiting count] > 0) TRSendSoon();
      [NSApp sendAction: a->action to: target from: v];
    }
  return any;
}

+ (void)send
{
  gSoon = NO;
  for (int round = 0; [gWaiting count] > 0; round++)
    {
      NSHashTable *boxes = [NSHashTable hashTableWithOptions: NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
      if (![self sendWaiting: round < TRLayoutActionRounds boxes: boxes] || round == TRLayoutActionRounds) break;
      /* A pane's or a <scroll>'s content is a root in another's. */
      for (TRBoxView *b in [boxes allObjects])
        {
          [b layoutTrellisIfNeeded];
          for (NSView *up = [b superview]; up != nil; up = [up superview])
            if ([up isKindOfClass: [TRBoxView class]]) [(TRBoxView *)up layoutTrellisIfNeeded];
        }
    }
}

@end
