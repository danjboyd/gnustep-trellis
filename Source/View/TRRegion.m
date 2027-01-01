/* TRRegion.m - <if>, <else> and <each> (since 0.15).

   A region's views are plain subviews of the box around it, so gap, flex
   and grid see them as written there. A change of the data is taken up
   once per turn of the run loop: views that go are let go, those that
   stay are kept as they are (moved without leaving the box), new ones are
   built, and the box lays out once.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TREditableLabel+Internal.h"
#import "TRListSelection+Internal.h"
#import "TRDrag+Internal.h"
#import "TRRegion.h"
#import "TRLoader.h"
#import "TRBinding.h"
#import "TRMarkup+Internal.h"

/* TRLoader.m */
extern int gTRInEach;
id TRWithLoadOptions(TRLoadOptions *options, id (^block)(void));
NSArray *TRLendAround(NSView *view, TRMarkupDocument *doc);
void TRReturnAll(NSArray *lent, TRMarkupDocument *doc);
TRMarkupElement *TRSourceElement(NSView *view);
void TRSetSourceElement(NSView *view, TRMarkupElement *element);
void TRClearOutlet(id owner, NSView *view);
TRLoadOptions *TRCurrentLoadOptions(void);
NSError *TRRegionError(TRMarkupDocument *doc, TRMarkupElement *e, NSString *why);
BOOL TRLoadBindsOutlets(TRLoadOptions *options);
/* TRLoader.m: the action is allowed and the owner has it, or the error. */
BOOL TROwnerHasAction(NSString *action, NSString *attribute, TRMarkupElement *e, TRMarkupDocument *doc, id owner, NSError **error);

@interface TRLoader (TRRegionBuilding)
+ (NSView *)tr_addChild:(TRMarkupElement *)c toBox:(TRBoxView *)box
               document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error;
@end
@interface TRBoxView (TRRegionOrder)
- (void)tr_orderSubviews:(NSArray<NSView *> *)order;
@end

@class TRRegion;

/* One place in a list: a view (held weakly: the box has it) or a region. */
@interface TRSlot : NSObject
{
@public
  __weak NSView *view;
  TRRegion *region;
}
@end
@implementation TRSlot
@end

@interface TRSlotList ()
{
@public
  __weak NSView *_view;      /* whose element the box's is: a <scroll>, or the box itself */
  __weak TRBoxView *_box;
  NSMutableArray<TRSlot *> *_slots;
}
- (void)collectViews:(NSMutableArray *)out built:(BOOL)builtOnly;
@end

/* One copy of an <each>'s content, or an <if>'s or <else>'s. */
@interface TRRegionEntry : NSObject
{
@public
  id key;
  id item;                   /* what its bindings read */
  TRSlotList *content;
  NSArray *bound;            /* its views with bindings */
}
@end
@implementation TRRegionEntry
@end

@interface TRRegion : NSObject
{
@public
  __weak TRBoxView *box;
  __weak NSView *boxView;
  TRMarkupElement *element, *orElse;
  TRMarkupDocument *doc;
  TRLoadOptions *options;
  __weak id owner;
  BOOL inEach;               /* it, or something around it, is an <each> */
  __weak id context;
  BOOL observes, pending, failed;
  id observer;
  NSMutableArray<TRRegionEntry *> *entries;
}
- (void)bindTo:(id)context observe:(BOOL)observe;
- (void)update:(BOOL)contextChanged;
- (void)forget;
@end

/* ---- Once per turn ---- */

static NSMutableArray *gFocusNext;    /* @[window, view or NSNull]: where the keyboard goes on */
static int gUpdating;

void TRRegionUpdateBegin(void)
{
  TRRestyleBegin();
  if (gUpdating++ == 0) gFocusNext = [NSMutableArray array];
}

void TRRegionUpdateEnd(void)
{
  TRRestyleEnd();
  if (--gUpdating > 0) return;
  NSArray *focus = gFocusNext;
  gFocusNext = nil;
  for (NSArray *f in focus)
    {
      NSView *v = f[1] == [NSNull null] ? nil : f[1];
      NSWindow *w = f[0];
      if ([w firstResponder] != w && [w firstResponder] != nil) continue;   /* the app put it somewhere */
      [w makeFirstResponder: [v window] == w ? v : nil];
    }
}

static void TRRegionSoon(TRRegion *r)
{
  if (r->pending) return;
  r->pending = YES;
  TRBindingSoon(r->box, TRTurnRegions, ^{ if (r->pending) [r update: NO]; });   /* one taken out meanwhile isn't */
}

/* ---- Lists ---- */

@implementation TRSlotList

- (instancetype)initWithView:(NSView *)view box:(TRBoxView *)box
{
  if ((self = [super init]) != nil)
    {
      _view = view;
      _box = box;
      _slots = [NSMutableArray array];
    }
  return self;
}

- (void)addView:(NSView *)view
{
  TRSlot *s = [TRSlot new];
  s->view = view;
  [_slots addObject: s];
}

- (BOOL)addRegionFor:(TRMarkupElement *)e document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  NSString *why = TRRegionProblem(e);
  TRLoadOptions *options = TRCurrentLoadOptions();
  if (why)
    {
      if (error) *error = TRRegionError(doc, e, why);
      return NO;
    }
  if (options.allowedElements != nil && ![options.allowedElements containsObject: e.name])
    {
      if (error) *error = TRRegionError(doc, e, [NSString stringWithFormat: @"<%@> isn't allowed here", e.name]);
      return NO;
    }
  if ([e.name isEqualToString: @"else"])
    {
      ((TRSlot *)[_slots lastObject])->region->orElse = e;   /* TRRegionProblem saw the <if> */
      return YES;
    }
  NSString *reorder = e.attributes[@"reorder-action"];
  if (reorder != nil && !TROwnerHasAction(reorder, @"reorder-action", e, doc, owner, error)) return NO;
  TRRegion *r = [TRRegion new];
  r->box = _box;
  r->boxView = _view;
  r->element = e;
  r->doc = doc;
  r->options = options;
  r->owner = owner;
  r->inEach = gTRInEach > 0 || [e.name isEqualToString: @"each"];
  r->entries = [NSMutableArray array];
  TRSlot *s = [TRSlot new];
  s->region = r;
  [_slots addObject: s];
  return YES;
}

- (void)bindTo:(id)context observe:(BOOL)observe
{
  TRRegionUpdateBegin();
  for (TRSlot *s in _slots) [s->region bindTo: context observe: observe];
  TRRegionUpdateEnd();
}

- (void)forget { for (TRSlot *s in _slots) [s->region forget]; }

- (void)collectViews:(NSMutableArray *)out built:(BOOL)builtOnly
{
  for (TRSlot *s in _slots)
    {
      NSView *v = s->view;
      if (s->region)
        { for (TRRegionEntry *e in s->region->entries) [e->content collectViews: out built: NO]; }
      else if (v != nil && !builtOnly && [v superview] == _box) [out addObject: v];
    }
}

- (NSArray *)builtViews
{
  NSMutableArray *out = [NSMutableArray array];
  [self collectViews: out built: YES];
  return out;
}

- (NSArray *)liveElements
{
  NSMutableArray *views = [NSMutableArray array], *out = [NSMutableArray array];
  [self collectViews: views built: NO];
  for (NSView *v in views)
    {
      TRMarkupElement *e = TRSourceElement(v);
      if (e) [out addObject: e];
    }
  return out;
}

/* Every view in the markup's and the data's order; one the app added
   itself stays after the view it was after. */
- (void)putInOrder
{
  TRBoxView *box = _box;
  NSMutableArray *mine = [NSMutableArray array], *order = [NSMutableArray array];
  [self collectViews: mine built: NO];
  NSHashTable *isMine = [NSHashTable hashTableWithOptions: NSPointerFunctionsObjectPointerPersonality];
  for (NSView *v in mine) [isMine addObject: v];
  NSArray *now = [[box subviews] copy];
  NSMapTable *after = [NSMapTable strongToStrongObjectsMapTable];
  NSView *last = nil;
  for (NSView *v in now)
    {
      if ([isMine containsObject: v]) { last = v; continue; }
      if (last == nil) { [order addObject: v]; continue; }
      NSMutableArray *a = [after objectForKey: last];
      if (a == nil) [after setObject: a = [NSMutableArray array] forKey: last];
      [a addObject: v];
    }
  for (NSView *v in mine)
    {
      [order addObject: v];
      [order addObjectsFromArray: [after objectForKey: v] ?: @[]];
    }
  if (![order isEqualToArray: now]) [box tr_orderSubviews: order];
}
@end

/* ---- One region ---- */

/* Where the keyboard goes when the view that has it is about to go: the
   next key view that stays, or nil (the window). */
static void TRFocusLeaving(NSView *leaving)
{
  NSWindow *w = [leaving window];
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  if (w == nil || ![fr isKindOfClass: [NSView class]] || ![(NSView *)fr isDescendantOf: leaving]) return;
  id next = [NSNull null];
  NSView *v = fr;
  for (int i = 0; i < 1000 && (v = [v nextKeyView]) != nil && v != fr; i++)
    if (![v isDescendantOf: leaving] && [v superview] != nil && [v canBecomeKeyView]
        && ![NSStringFromClass([v class]) hasSuffix: @"Sentinel"]) { next = v; break; }
  [gFocusNext addObject: @[ w, next ]];
}

static void TRClearOutletsIn(id owner, NSView *v)
{
  TRClearOutlet(owner, v);
  for (NSView *s in [v subviews]) TRClearOutletsIn(owner, s);
}

@implementation TRRegion

- (void)forget
{
  observer = nil;
  pending = NO;
  for (TRRegionEntry *e in entries) TRBindingForget(e->bound);
  for (TRRegionEntry *e in entries) [e->content forget];
}

- (void)bindTo:(id)ctx observe:(BOOL)observe
{
  BOOL changed = ctx != context || !observe;
  context = ctx;
  observes = observe;
  observer = nil;
  id test = [element tr_testForAttribute: @"test" why: NULL];
  if (observe && ctx != nil)
    {
      __weak TRRegion *weakSelf = self;
      NSMutableArray *following = [NSMutableArray array];
      for (NSString *path in test ? TRBindingTestPaths(test) : @[ element.attributes[@"items"] ])
        {
          id o = TRBindingWatch(box, ctx, path, ^(NSView *v) {
            TRRegion *r = weakSelf;
            (void)v;
            if (r) TRRegionSoon(r);
          });
          if (o) [following addObject: o];
        }
      observer = following;
    }
  TRRegionUpdateBegin();
  [self update: changed];
  TRRegionUpdateEnd();
}

/* What to show now: a key and an item each. */
- (void)want:(NSMutableArray *)keys items:(NSMutableArray *)items
{
  id ctx = context, null = [NSNull null];
  if ([element.name isEqualToString: @"if"])
    {
      BOOL yes = TRBindingTestNow([element tr_testForAttribute: @"test" why: NULL], ctx);
      if (!yes && orElse == nil) return;
      [keys addObject: yes ? @"if" : @"else"];
      [items addObject: ctx ?: null];
      return;
    }
  id v = TRBindingValue(ctx, element.attributes[@"items"]);
  NSArray *all = [v isKindOfClass: [NSArray class]] ? v : ([v respondsToSelector: @selector(allObjects)] ? [v allObjects] : @[]);
  NSString *kp = element.attributes[@"key"];
  NSMutableDictionary *seen = [NSMutableDictionary dictionary];
  for (id item in all)
    {
      id k = kp ? TRBindingValue(item, kp) : nil;
      if (k == nil) k = [NSValue valueWithNonretainedObject: item];
      NSNumber *n = seen[k];
      seen[k] = @([n integerValue] + 1);
      if (n) k = @[ k, n ];   /* the same key again: the second, the third... */
      [keys addObject: k];
      [items addObject: item];
    }
}

- (void)remove:(TRRegionEntry *)e
{
  NSMutableArray *views = [NSMutableArray array];
  [e->content collectViews: views built: NO];
  id own = owner;
  BOOL outlets = !inEach && own != nil && TRLoadBindsOutlets(options), gone = [element.name isEqualToString: @"each"];
  for (NSView *v in views)
    {
      TRFocusLeaving(v);
      /* Its item has gone: what was typed there is for no other. (An <if>'s
         is still there, and gets it.) */
      if (gone) TRDropEditIn(v);
      TRBindingWillMove(v);
    }
  TRBindingForget(e->bound);
  [e->content forget];
  for (NSView *v in views)
    {
      [v removeFromSuperview];
      if (outlets) TRClearOutletsIn(own, v);
    }
}

- (TRRegionEntry *)build:(id)key item:(id)item
{
  TRMarkupElement *from = [key isEqual: @"else"] && orElse ? orElse : element;
  TRBoxView *b = box;
  static BOOL toldRow;
  NSString *reorder = element.attributes[@"reorder-action"];
  BOOL each = [element.name isEqualToString: @"each"], positional = [doc tr_hasPositionalRules];
  TRRegionEntry *e = [TRRegionEntry new];
  e->key = key;
  e->item = item;
  e->content = [[TRSlotList alloc] initWithView: boxView box: b];
  __block NSError *err = nil;
  id own = owner;
  NSMutableArray *outer = TRBindingBeginLoad();
  NSArray *lent = TRLendAround([b window] || [b superview] ? b : nil, doc);
  if (inEach) gTRInEach++;
  NSMutableArray *views = [NSMutableArray array];
  gTRPrimed++;
  @try
    {
      if (!inEach && context != nil) TRBindingPrime(from.children, doc, context);
      id ok = TRWithLoadOptions(options, ^id {
        for (TRMarkupElement *c in from.children)
          {
            NSError *e1 = nil;
            if (TRIsRegionName(c.name))
              {
                if (![e->content addRegionFor: c document: self->doc owner: own error: &e1]) { err = e1; return nil; }
                continue;
              }
            NSView *v = [TRLoader tr_addChild: c toBox: b document: self->doc owner: own error: &e1];
            if (v == nil) { err = e1; return nil; }
            /* Each copy has a place of its own among the box's children. */
            if (each && positional) TRSetSourceElement(v, [TRSourceElement(v) tr_copyForOneView]);
            if (reorder != nil && [v isKindOfClass: [TRBoxView class]])
              TRDragSetAction(v, @"reorder-action", NSSelectorFromString(reorder), own);
            else if (reorder != nil && !toldRow)
              {
                toldRow = YES;
                NSLog(@"Trellis: <each reorder-action=>: a <%@> can't be dragged; put it in a <row>", c.name);
              }
            [e->content addView: v];
            [views addObject: v];
          }
        return @YES;
      });
      if (ok == nil && !failed)
        {
          failed = YES;
          NSLog(@"Trellis: <%@>: %@", element.name, [err localizedDescription]);
        }
    }
  @finally
    {
      gTRPrimed--;
      if (inEach) gTRInEach--;
      TRReturnAll(lent, doc);
      e->bound = TRBindingEndLoad(outer);
    }
  for (NSView *v in views) TRBindingDidMove(v);   /* the box may be bind-enabled= off */
  return e;
}

- (void)bindEntry:(TRRegionEntry *)e
{
  id item = e->item == [NSNull null] ? nil : e->item;
  if (item != nil) TRBindingActivate(e->bound, item, options.registry, owner, observes);
  [e->content bindTo: item observe: observes];
}

- (void)update:(BOOL)contextChanged
{
  pending = NO;
  TRBoxView *b = box;
  NSView *bv = boxView;
  if (b == nil || bv == nil) return;
  NSMutableArray *keys = [NSMutableArray array], *items = [NSMutableArray array];
  [self want: keys items: items];
  NSMutableDictionary *old = [NSMutableDictionary dictionary];
  for (TRRegionEntry *e in entries) old[e->key] = e;
  NSArray *before = [entries copy];
  BOOL outerFailed = gTRPrimeFailed;
  gTRPrimeFailed = NO;
  NSMutableArray *next = [NSMutableArray array];
  for (id k in keys)
    {
      TRRegionEntry *e = old[k];
      if (e) [old removeObjectForKey: k];
      [next addObject: e ?: [NSNull null]];
    }
  TRRegionUpdateBegin();
  for (TRRegionEntry *e in before) if (old[e->key] == e) [self remove: e];
  NSMutableArray *fresh = [NSMutableArray array];
  for (NSUInteger i = 0; i < [next count]; i++)
    {
      TRRegionEntry *e = next[i];
      if ((id)e == [NSNull null])
        {
          next[i] = e = [self build: keys[i] item: items[i]];
          [fresh addObject: e];
        }
      else if (contextChanged || e->item != items[i])
        {
          TRBindingForget(e->bound);
          e->item = items[i];
          [fresh addObject: e];
        }
    }
  BOOL moved = ![next isEqualToArray: before];
  entries = next;
  /* A row that stays and has its item anew, by key (in another context
     it's another list, unless that's a row's own item again). An <if> is
     part of the row it's in. */
  BOOL each = [element.name isEqualToString: @"each"];
  for (TRRegionEntry *e in fresh)
    {
      TRRowFill outer = gTRRowFill;
      BOOL same = [before indexOfObjectIdenticalTo: e] != NSNotFound && (outer == TRRowSameItem || (each && !contextChanged));
      TRBindingFillRow(same ? TRRowSameItem : inEach || outer != TRRowNone ? TRRowOtherItem : TRRowNone);
      @try { [self bindEntry: e]; }
      @finally { TRBindingFillRow(outer); }
    }
  if (moved)
    {
      TRSlotList *all = TRBindingSlots(bv);
      [all putInOrder];
      TRMarkupElement *me = TRSourceElement(bv);
      if (me != nil && ![me tr_isInTemplate]) [me tr_setLiveChildren: [all liveElements]];
      if ([doc tr_hasPositionalRules] || gTRPrimeFailed) TRRestyleLater(bv, TRRestylePlaces, nil);
      [b setNeedsTrellisLayout];
    }
  gTRPrimeFailed = outerFailed;
  TRRegionUpdateEnd();
  if (gTRListSelections) TRListSelectionRowsChanged(bv);
}
@end

/* ---- Context menus ---- */

/* The <each>'s that a view is in: the innermost with key=. */
static TRRegion *TREachInSlots(TRSlotList *list, NSView *view)
{
  for (TRSlot *s in list->_slots)
    for (TRRegionEntry *e in s->region != nil ? s->region->entries : @[])
      {
        TRRegion *inner = TREachInSlots(e->content, view);
        if (inner) return inner;
        if (s->region->element.attributes[@"key"] == nil) continue;
        NSMutableArray *views = [NSMutableArray array];
        [e->content collectViews: views built: NO];
        if ([views containsObject: view]) return s->region;
      }
  return nil;
}

NSArray<NSArray *> *TREachRows(NSView *view)
{
  NSView *box = [view superview];
  TRSlotList *list = box ? TRBindingSlots(box) : nil;
  if (list == nil && box != nil) list = TRBindingSlots([[box superview] superview]);
  TRRegion *r = list ? TREachInSlots(list, view) : nil;
  NSMutableArray *out = [NSMutableArray array];
  for (TRRegionEntry *e in r != nil ? r->entries : @[])
    {
      NSMutableArray *views = [NSMutableArray array];
      [e->content collectViews: views built: NO];
      [out addObject: @[ e->key, views ]];
    }
  return out;
}

static id TRKeyInSlots(TRSlotList *list, NSView *view)
{
  for (TRSlot *s in list->_slots)
    for (TRRegionEntry *e in s->region != nil ? s->region->entries : @[])
      {
        id inner = TRKeyInSlots(e->content, view);
        if (inner) return inner;
        if (s->region->element.attributes[@"key"] == nil) continue;
        NSMutableArray *views = [NSMutableArray array];
        [e->content collectViews: views built: NO];
        if ([views containsObject: view]) return e->key;
      }
  return nil;
}

id TREachKeyForView(NSView *view)
{
  NSView *box = [view superview];
  TRSlotList *list = box ? TRBindingSlots(box) : nil;
  if (list == nil && box != nil) list = TRBindingSlots([[box superview] superview]);   /* a <scroll>'s content box */
  return list ? TRKeyInSlots(list, view) : nil;
}
