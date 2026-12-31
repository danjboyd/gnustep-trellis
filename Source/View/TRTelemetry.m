/* TRTelemetry.m - reports interactions with a loaded document.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTelemetry.h"
#import "TRLoader.h"
#import <objc/runtime.h>

TRInteractionKind const TRInteractionAction = @"action";
TRInteractionKind const TRInteractionFocus = @"focus";
TRInteractionKind const TRInteractionScroll = @"scroll";
TRInteractionKind const TRInteractionAppear = @"appear";
TRInteractionKind const TRInteractionDisappear = @"disappear";

static char kTRTelemetrySessionKey, kTRActionRelayKey;

@interface TRInteraction ()
{
@public
  NSString *_kind, *_element, *_document, *_action, *_argument;
  NSPoint _offset;
  NSTimeInterval _time;
}
@end

@implementation TRInteraction
- (TRInteractionKind)kind { return _kind; }
- (NSString *)elementIdentifier { return _element; }
- (NSString *)documentIdentifier { return _document; }
- (NSString *)action { return _action; }
- (NSString *)argument { return _argument; }
- (NSPoint)scrollOffset { return _offset; }
- (NSTimeInterval)timestamp { return _time; }
- (NSDictionary *)dictionaryRepresentation
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  d[@"kind"] = _kind;
  d[@"element"] = _element;
  d[@"document"] = _document;
  if (_action) d[@"action"] = _action;
  if (_argument) d[@"arg"] = _argument;
  if ([_kind isEqual: TRInteractionScroll]) { d[@"x"] = @(_offset.x); d[@"y"] = @(_offset.y); }
  d[@"time"] = @(_time);
  return d;
}
- (NSString *)description { return [[self dictionaryRepresentation] description]; }
@end

/* ---- A loaded document's reporting ---- */

@interface TRTelemetrySession : NSObject
{
@public
  __weak id<TRInteractionObserver> observer;
  __weak NSView *root;
  NSString *documentId;
  __weak NSView *lastFocus;
  NSMutableSet *visible;           /* ids in their scroll view's visible area */
  NSMutableSet *pendingScroll;     /* scroll views to report this turn, held until then: one freed before the
                                      flush (a closed window, rebuilt rows) was messaged after it was gone */
  NSMutableArray *watchedClips;
  BOOL flushQueued;
}
@end

static TRTelemetrySession *TRSessionForView(NSView *v)
{
  for (NSView *p = v; p != nil; p = [p superview])
    {
      TRTelemetrySession *s = objc_getAssociatedObject(p, &kTRTelemetrySessionKey);
      if (s) return s;
    }
  return nil;
}

static NSString *TRIdOf(NSView *v)
{
  NSString *i = [v identifier];
  /* AppKit gives some views ids of its own ("_NS:12"); only markup ids count. */
  return [i length] && ![i hasPrefix: @"_NS"] ? i : nil;
}

@implementation TRTelemetrySession

- (void)emit:(TRInteractionKind)kind element:(NSString *)ident configure:(void (^)(TRInteraction *))config
{
  id<TRInteractionObserver> o = observer;
  if (o == nil || ident == nil) return;
  TRInteraction *e = [TRInteraction new];
  e->_kind = kind;
  e->_element = [ident copy];
  e->_document = documentId;
  e->_time = [NSDate timeIntervalSinceReferenceDate];
  if (config) config(e);
  [o trellisInteraction: e];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

/* Focus: checked when the window updates (each event turn). */
- (void)windowDidUpdate:(NSNotification *)n
{
  NSView *r = root;
  if (r == nil || [n object] != [r window]) return;
  id fr = [[r window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  /* Focus on nothing (the window): forgotten, so coming back to the same
     field is reported again. */
  if (![fr isKindOfClass: [NSView class]]) { lastFocus = nil; return; }
  if (fr == lastFocus) return;
  lastFocus = fr;
  /* The element with an id the focus is in (itself, or its nearest ancestor below the root). */
  for (NSView *p = fr; p != nil && p != [r superview]; p = [p superview])
    {
      if (p == r && !TRIdOf(p)) return;
      NSString *i = TRIdOf(p);
      if (i) { [self emit: TRInteractionFocus element: i configure: nil]; return; }
    }
}

static NSScrollView *TRScrollOfClip(NSView *clip)
{
  NSView *s = [clip superview];
  return [s isKindOfClass: [NSScrollView class]] ? (NSScrollView *)s : nil;
}

- (void)clipBoundsChanged:(NSNotification *)n
{
  NSScrollView *sv = TRScrollOfClip([n object]);
  if (sv == nil) return;
  [pendingScroll addObject: sv];
  if (!flushQueued)
    {
      flushQueued = YES;
      /* The next pass of the run loop, not a 0 s timer: on macOS a timer can
         fire 50 ms or more late while the window is on screen. */
      [[NSRunLoop currentRunLoop] performSelector: @selector(flushScroll) target: self argument: nil
                                            order: 0 modes: @[NSDefaultRunLoopMode]];
    }
}

- (void)flushScroll
{
  flushQueued = NO;
  NSSet *views = [pendingScroll copy];
  [pendingScroll removeAllObjects];
  for (NSScrollView *sv in views)
    {
      if ([sv window] == nil) continue;  /* gone from screen since: nothing to report */
      NSString *i = TRIdOf(sv);
      NSPoint o = [[sv contentView] bounds].origin;
      if (i) [self emit: TRInteractionScroll element: i configure: ^(TRInteraction *e) { e->_offset = o; }];
    }
  [self checkVisibility];
}

/* Ids inside scroll views: in or out of the visible area. */
static void TRCollectVisible(NSView *v, NSScrollView *scroll, NSMutableSet *out, NSMutableSet *all)
{
  if ([v isHiddenOrHasHiddenAncestor]) return;
  NSString *i = TRIdOf(v);
  if (i && scroll != nil && v != scroll)
    {
      [all addObject: i];
      NSClipView *clip = [scroll contentView];
      NSRect r = [v convertRect: [v bounds] toView: clip];
      if (NSWidth(r) > 0 && NSHeight(r) > 0 && NSIntersectsRect(r, [clip bounds])) [out addObject: i];
    }
  NSScrollView *inner = [v isKindOfClass: [NSScrollView class]] ? (NSScrollView *)v : scroll;
  if ([v isKindOfClass: [NSScrollView class]])
    {
      NSView *doc = [(NSScrollView *)v documentView];
      if (doc) TRCollectVisible(doc, inner, out, all);
      return;
    }
  for (NSView *c in [v subviews]) TRCollectVisible(c, inner, out, all);
}

- (void)checkVisibility
{
  NSView *r = root;
  if (r == nil) return;
  NSMutableSet *now = [NSMutableSet set], *all = [NSMutableSet set];
  TRCollectVisible(r, nil, now, all);
  NSMutableSet *appeared = [now mutableCopy];
  [appeared minusSet: visible];
  NSMutableSet *gone = [visible mutableCopy];
  [gone minusSet: now];
  for (NSString *i in [[appeared allObjects] sortedArrayUsingSelector: @selector(compare:)])
    [self emit: TRInteractionAppear element: i configure: nil];
  for (NSString *i in [[gone allObjects] sortedArrayUsingSelector: @selector(compare:)])
    [self emit: TRInteractionDisappear element: i configure: nil];
  visible = now;
}

- (void)watchClipsIn:(NSView *)v
{
  if ([v isKindOfClass: [NSScrollView class]])
    {
      NSClipView *clip = [(NSScrollView *)v contentView];
      [clip setPostsBoundsChangedNotifications: YES];
      [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(clipBoundsChanged:)
                                                   name: NSViewBoundsDidChangeNotification object: clip];
      [watchedClips addObject: clip];
      NSView *doc = [(NSScrollView *)v documentView];
      if (doc) [self watchClipsIn: doc];
      return;
    }
  for (NSView *c in [v subviews]) [self watchClipsIn: c];
}
@end

void TRTelemetryStart(NSView *root, id<TRInteractionObserver> observer, NSString *documentId)
{
  TRTelemetrySession *s = [TRTelemetrySession new];
  s->observer = observer;
  s->root = root;
  s->documentId = [documentId copy] ?: @"";
  s->visible = [NSMutableSet set];
  s->pendingScroll = [NSMutableSet set];
  s->watchedClips = [NSMutableArray array];
  objc_setAssociatedObject(root, &kTRTelemetrySessionKey, s, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [[NSNotificationCenter defaultCenter] addObserver: s selector: @selector(windowDidUpdate:)
                                               name: NSWindowDidUpdateNotification object: nil];
  [s watchClipsIn: root];
  /* The first visibility pass once laid out (a turn later). */
  [s performSelector: @selector(checkVisibility) withObject: nil afterDelay: 0];
}

/* ---- Actions ---- */

@interface TRActionRelay : NSObject
{
@public
  __weak id target;
  SEL action;
}
- (void)tr_relay:(id)sender;
@end

@implementation TRActionRelay
- (void)tr_relay:(id)sender
{
  [NSApp sendAction: action to: target from: sender];
  TRTelemetryAction(sender, action);
}
@end

void TRTelemetryAction(NSView *sender, SEL action)
{
  TRTelemetrySession *s = TRSessionForView(sender);
  NSString *i = TRIdOf(sender);
  if (s == nil || i == nil) return;
  NSString *name = NSStringFromSelector(action);
  NSString *arg = [sender tr_actionArgument];
  [s emit: TRInteractionAction element: i configure: ^(TRInteraction *e) {
    e->_action = name;
    e->_argument = [arg copy];
  }];
}

void TRTelemetryRelayAction(NSControl *c)
{
  if ([c action] == NULL) return;
  TRActionRelay *r = [TRActionRelay new];
  r->target = [c target];
  r->action = [c action];
  objc_setAssociatedObject(c, &kTRActionRelayKey, r, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [c setTarget: r];
  [c setAction: @selector(tr_relay:)];
}
