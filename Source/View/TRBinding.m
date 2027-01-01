/* TRBinding.m - bindings from markup to a data context.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TREditableLabel+Internal.h"
#import "TRVirtualBox+Internal.h"
#import "TRTableView.h"
#import "TRBinding.h"
#import "TRSwitch.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRBoxView+Internal.h"
#import <objc/runtime.h>
#import "TRPopover+Internal.h"
#import "TRTokenField.h"
#import "TRTextArea.h"
#include <dispatch/dispatch.h>   /* dispatch_once: gnustep-base 1.32 no longer includes it */

static char kTRBindingSpecKey, kTRBindingObserversKey, kTRBoundListKey;
static NSMutableArray *gTRPending;   /* the current load's bound views */

@implementation TRComponentDataContext
@end

BOOL TRLoadIsComponentBody(void);   /* TRLoader.m */

void TRBindingRecord(NSView *view, NSDictionary *spec)
{
  if (TRLoadIsComponentBody())
    {
      NSMutableDictionary *m = [spec mutableCopy];
      m[@"component"] = @YES;
      spec = m;
    }
  objc_setAssociatedObject(view, &kTRBindingSpecKey, spec, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  [gTRPending addObject: view];
}

NSMutableArray *TRBindingBeginLoad(void)
{
  NSMutableArray *outer = gTRPending;
  gTRPending = [NSMutableArray array];
  return outer;
}

NSArray *TRBindingEndLoad(NSMutableArray *outer)
{
  NSArray *mine = gTRPending;
  gTRPending = outer;
  return mine;
}

BOOL TRBindingIsBound(NSView *v)
{
  return objc_getAssociatedObject(v, &kTRBindingSpecKey) != nil;
}

BOOL TRBindingTruthy(id v)
{
  if (v == nil || v == [NSNull null]) return NO;
  if ([v isKindOfClass: [NSNumber class]]) return [v boolValue];
  if ([v isKindOfClass: [NSString class]]) return [v length] > 0;
  if ([v respondsToSelector: @selector(count)]) return [(NSArray *)v count] > 0;
  return YES;
}

/* A key path's value, nil for a missing key (it renders empty). */
static id TRKeyPathValue(id object, NSString *path)
{
  if (object == nil || [path length] == 0) return nil;
  @try { return [object valueForKeyPath: path]; }
  @catch (NSException *x) { return nil; }
}

/* Where a path resolves: in a component, a prop (fixed) or the provided
   object; otherwise the context itself. */
static void TRResolve(id context, NSString *path, id *target, NSString **targetPath, id *fixed, BOOL *isFixed)
{
  *isFixed = NO;
  if ([context isKindOfClass: [TRComponentDataContext class]])
    {
      TRComponentDataContext *c = context;
      NSRange dot = [path rangeOfString: @"."];
      NSString *first = dot.location == NSNotFound ? path : [path substringToIndex: dot.location];
      if (c->props[first] != nil)
        {
          *isFixed = YES;
          id base = c->props[first];
          *fixed = dot.location == NSNotFound ? base : TRKeyPathValue(base, [path substringFromIndex: NSMaxRange(dot)]);
          return;
        }
      *target = c->provided;
      *targetPath = path;
      return;
    }
  *target = context;
  *targetPath = path;
}

static id TRCurrentValue(id context, NSString *path)
{
  id target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  return isFixed ? fixed : TRKeyPathValue(target, tp);
}

static void TRInvalidate(NSView *v)
{
  NSView *sup = [v superview];
  if ([sup isKindOfClass: [TRBoxView class]]) [(TRBoxView *)sup invalidateSubview: v];
}

/* Sets a view's content from a value (formatted). */
static void TRSetContent(NSView *v, id value, NSString *format, TRElementRegistry *registry)
{
  if (format)
    {
      TRFormatter f = [registry formatterForName: format];
      if (f) value = f(value);
    }
  if ([v isKindOfClass: [TRSwitch class]])
    {
      ((TRSwitch *)v).on = TRBindingTruthy(value);
      return;
    }
  if ([v isKindOfClass: [NSButton class]])
    {
      NSButton *b = (NSButton *)v;
      /* A number (check boxes, radio buttons): state; anything else: the title. */
      if ([value isKindOfClass: [NSNumber class]])
        { [b setState: [value boolValue] ? NSControlStateValueOn : NSControlStateValueOff]; return; }
      [b setTitle: value ? [value description] : @""];
      TRInvalidate(v);
      return;
    }
  if ([v isKindOfClass: [NSSlider class]] || [v isKindOfClass: [NSProgressIndicator class]])
    {
      double d = [value respondsToSelector: @selector(doubleValue)] ? [value doubleValue] : 0;
      [(id)v setDoubleValue: d];
      return;
    }
  if ([v isKindOfClass: [TRTokenField class]])
    {
      NSArray *t = [value isKindOfClass: [NSArray class]] ? value
        : ([value isKindOfClass: [NSString class]] ? [TRTokenField tokensFromString: value] : @[]);
      if (![[(TRTokenField *)v tokens] isEqual: t]) [(TRTokenField *)v setTokens: t];
      return;
    }
  if ([v isKindOfClass: [TRRichText class]])
    {
      NSAttributedString *as = [value isKindOfClass: [NSAttributedString class]] ? value
        : [[NSAttributedString alloc] initWithString: value == nil || value == [NSNull null] ? @"" : [value description]];
      if (![[(TRRichText *)v attributedString] isEqualToAttributedString: as]) [(TRRichText *)v setAttributedString: as];
      return;
    }
  if ([v isKindOfClass: [NSTextView class]])
    {
      NSString *str = value == nil || value == [NSNull null] ? @""
        : ([value isKindOfClass: [NSAttributedString class]] ? [value string] : [value description]);
      if (![[(NSTextView *)v string] isEqualToString: str]) [(NSTextView *)v setString: str];
      return;
    }
  if ([v isKindOfClass: [NSTextField class]])
    {
      NSTextField *t = (NSTextField *)v;
      if ([v isKindOfClass: [TREditableLabel class]]
          && [(TREditableLabel *)v tr_keepsTypingOver: value == nil || value == [NSNull null] ? @""
               : [value isKindOfClass: [NSAttributedString class]] ? [value string] : [value description]]) return;
      if ([value isKindOfClass: [NSAttributedString class]]) [t setAttributedStringValue: value];
      else [t setStringValue: value == nil || value == [NSNull null] ? @"" : [value description]];
      TRInvalidate(v);
      return;
    }
  if ([v isKindOfClass: [NSImageView class]] && [value isKindOfClass: [NSImage class]])
    [(NSImageView *)v setImage: value];
}

static void TRSetHidden(NSView *v, BOOL hide)
{
  NSView *sup = [v superview];
  if ([sup isKindOfClass: [TRBoxView class]])
    {
      if ([(TRBoxView *)sup isSubviewHidden: v] != hide) [(TRBoxView *)sup setHidden: hide forSubview: v];
    }
  else [v setHidden: hide];
}

/* One observation: a path on a target, with what to do on change. */
@interface TRBindingObserver : NSObject
{
@public
  __weak NSView *view;
  id target;              /* strong: KVO needs the observer gone before the target */
  NSString *path;
  void (^apply)(NSView *view);
}
@end

@implementation TRBindingObserver
- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)o change:(NSDictionary *)c context:(void *)ctx
{
  (void)kp; (void)o; (void)c; (void)ctx;
  void (^run)(void) = ^{ NSView *v = self->view; if (v) self->apply(v); };
  if ([NSThread isMainThread]) run(); else dispatch_async(dispatch_get_main_queue(), run);
}
- (void)dealloc
{
  @try { [target removeObserver: self forKeyPath: path]; } @catch (NSException *x) { }
}
@end

static void TRObserve(NSView *v, id context, NSString *path, void (^apply)(NSView *))
{
  id target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  if (isFixed || target == nil || [tp length] == 0) return;
  TRBindingObserver *o = [TRBindingObserver new];
  o->view = v;
  o->target = target;
  o->path = [tp copy];
  o->apply = [apply copy];
  @try { [target addObserver: o forKeyPath: tp options: 0 context: NULL]; }
  @catch (NSException *x) { return; }
  NSMutableArray *list = objc_getAssociatedObject(v, &kTRBindingObserversKey);
  if (list == nil)
    {
      list = [NSMutableArray array];
      objc_setAssociatedObject(v, &kTRBindingObserversKey, list, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  [list addObject: o];
}

/* ---- Lists ---- */

@interface TRBoundListSource : NSObject <TRVirtualDataSource, TRItemSource>
{
@public
  NSArray *items;
  NSString *componentName;     /* rows built from a registered component, props from each item */
  TRElementRegistry *registry;
  id owner;
}
@end

@implementation TRBoundListSource
- (NSInteger)numberOfItemsInVirtualBox:(TRVirtualBox *)box { (void)box; return (NSInteger)[items count]; }

- (id)tr_itemAtIndex:(NSInteger)i { return i >= 0 && i < (NSInteger)[items count] ? items[(NSUInteger)i] : nil; }

- (NSInteger)tr_indexOfItem:(id)item
{
  NSUInteger i = [items indexOfObjectIdenticalTo: item];
  return i == NSNotFound ? NSNotFound : (NSInteger)i;
}

- (NSString *)virtualBox:(TRVirtualBox *)box templateForItemAtIndex:(NSInteger)i
{
  (void)i;
  return componentName ? @"trellis-component-row" : box.defaultTemplate;
}

static NSString *TRAttrText(id v)
{
  if (v == nil || v == [NSNull null]) return nil;
  if ([v isKindOfClass: [NSArray class]]) return [v componentsJoinedByString: @", "];
  if ([v isKindOfClass: [NSNumber class]] && strcmp([v objCType], @encode(char)) == 0) return [v boolValue] ? @"yes" : @"no";
  return [v description];
}

static NSString *TRAttrEscape(NSString *s)
{
  NSMutableString *m = [s mutableCopy];
  [m replaceOccurrencesOfString: @"&" withString: @"&amp;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"<" withString: @"&lt;" options: 0 range: NSMakeRange(0, [m length])];
  [m replaceOccurrencesOfString: @"\"" withString: @"&quot;" options: 0 range: NSMakeRange(0, [m length])];
  return m;
}

- (void)virtualBox:(TRVirtualBox *)box configureView:(NSView *)view atIndex:(NSInteger)i
{
  (void)box;
  id item = i < (NSInteger)[items count] ? items[i] : nil;
  if (componentName)
    {
      /* A row is a box holding one use of the component, props from the item. */
      for (NSView *old in [[view subviews] copy]) [old removeFromSuperview];
      NSDictionary *props = [registry.schema.elements objectForKey: componentName];
      NSMutableString *m = [NSMutableString stringWithFormat: @"<column><%@", componentName];
      for (NSString *p in props)
        {
          NSString *t = TRAttrText(TRKeyPathValue(item, p));
          if (t) [m appendFormat: @" %@=\"%@\"", p, TRAttrEscape(t)];
        }
      [m appendString: @"/></column>"];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: m name: @"row" error: NULL];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = registry;
      TRBoxView *row = d ? [TRLoader loadDocument: d owner: owner options: o error: NULL] : nil;
#ifdef GNUSTEP
      [row tr_setReturnDocument: NO];
#endif
      if (row && [view isKindOfClass: [TRBoxView class]])
        [(TRBoxView *)view addSubview: row style: @""];
      return;
    }
  TRBindingApplyOnce(view, item, registry);
}
@end

static void TRBindList(TRVirtualBox *vb, NSDictionary *spec, id context, TRElementRegistry *registry, id owner)
{
  TRBoundListSource *src = [TRBoundListSource new];
  src->registry = registry;
  src->owner = owner;
  NSString *tpl = spec[@"template"];
  if (tpl && [registry.elementNames containsObject: tpl])
    {
      src->componentName = tpl;
      [vb registerViewFactory: ^NSView *{ return [TRBoxView boxWithStyle: @"flex-direction: column"]; }
                      forKind: @"trellis-component-row"];
    }
  id v = TRCurrentValue(context, spec[@"items"]);
  src->items = [v isKindOfClass: [NSArray class]] ? v : ([v respondsToSelector: @selector(allObjects)] ? [v allObjects] : @[]);
  objc_setAssociatedObject(vb, &kTRBoundListKey, src, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  vb.dataSource = src;
  [vb reloadData];
  __weak id weakContext = context;
  TRObserve(vb, context, spec[@"items"], ^(NSView *view) {
    TRVirtualBox *b = (TRVirtualBox *)view;
    TRBoundListSource *s = objc_getAssociatedObject(b, &kTRBoundListKey);
    id nv = TRCurrentValue(weakContext, spec[@"items"]);
    s->items = [nv isKindOfClass: [NSArray class]] ? nv : @[];
    [b reloadData];
  });
}

/* ---- Activation ---- */

static void TRApplySpec(NSView *v, NSDictionary *spec, id context, TRElementRegistry *registry, BOOL observe, id owner)
{
  if (spec[@"items"] && [v isKindOfClass: [TRPopover class]])
    {
      TRPopover *pop = (TRPopover *)v;
      id iv = TRCurrentValue(context, spec[@"items"]);
      [pop trellisSetItems: [iv isKindOfClass: [NSArray class]] ? iv : @[]];
      if (observe)
        {
          __weak id weakContext = context;
          NSString *path = spec[@"items"];
          TRObserve(v, context, path, ^(NSView *view) {
            id nv = TRCurrentValue(weakContext, path);
            [(TRPopover *)view trellisSetItems: [nv isKindOfClass: [NSArray class]] ? nv : @[]];
          });
        }
      return;
    }
  if (spec[@"items"] && [v isKindOfClass: [TRTableView class]])
    {
      TRTableView *tv = (TRTableView *)v;
      id iv = TRCurrentValue(context, spec[@"items"]);
      tv.items = [iv isKindOfClass: [NSArray class]] ? iv : @[];
      if (observe)
        {
          __weak id weakContext = context;
          NSString *path = spec[@"items"];
          TRObserve(v, context, path, ^(NSView *view) {
            id nv = TRCurrentValue(weakContext, path);
            ((TRTableView *)view).items = [nv isKindOfClass: [NSArray class]] ? nv : @[];
          });
        }
      return;
    }
  if (spec[@"items"] && [v isKindOfClass: [TRVirtualBox class]])
    {
      if (observe) TRBindList((TRVirtualBox *)v, spec, context, registry, owner);
      return;
    }
  NSString *bind = spec[@"bind"], *format = spec[@"format"], *hidden = spec[@"bind-hidden"];
  NSString *invalidPath = spec[@"bind-invalid"];
  if (invalidPath && [v respondsToSelector: @selector(tr_setEntryRowInvalid:)])
    {
      id iv = TRCurrentValue(context, invalidPath);
      [v performSelector: @selector(tr_setEntryRowInvalid:) withObject: [iv isKindOfClass: [NSString class]] ? iv : nil];
      if (observe)
        {
          __weak id weakContext = context;
          TRObserve(v, context, invalidPath, ^(NSView *view) {
            id nv = TRCurrentValue(weakContext, invalidPath);
            [view performSelector: @selector(tr_setEntryRowInvalid:) withObject: [nv isKindOfClass: [NSString class]] ? nv : nil];
          });
        }
    }
  if (bind)
    {
      TRSetContent(v, TRCurrentValue(context, bind), format, registry);
      if (observe)
        {
          __weak id weakContext = context;
          TRObserve(v, context, bind, ^(NSView *view) {
            TRSetContent(view, TRCurrentValue(weakContext, bind), format, registry);
          });
        }
    }
  if (hidden)
    {
      BOOL negate = [hidden hasPrefix: @"!"];
      NSString *path = negate ? [hidden substringFromIndex: 1] : hidden;
      BOOL t = TRBindingTruthy(TRCurrentValue(context, path));
      TRSetHidden(v, negate ? !t : t);
      if (observe)
        {
          __weak id weakContext = context;
          TRObserve(v, context, path, ^(NSView *view) {
            BOOL tt = TRBindingTruthy(TRCurrentValue(weakContext, path));
            TRSetHidden(view, negate ? !tt : tt);
          });
        }
    }
}

void TRBindingActivate(NSArray *views, id context, TRElementRegistry *registry, id owner)
{
  if (context == nil) return;
  for (NSView *v in views)
    {
      NSDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
      if (spec) TRApplySpec(v, spec, context, registry, YES, owner);
    }
}

void TRBindingApplyOnce(NSView *root, id context, TRElementRegistry *registry)
{
  NSDictionary *spec = objc_getAssociatedObject(root, &kTRBindingSpecKey);
  /* A component's bindings are to its props and provided object: they were
     given an item's values of the same name. Its slots' content is the
     row's. */
  if (spec && spec[@"component"] == nil) TRApplySpec(root, spec, context, registry, NO, nil);
  for (NSView *c in [root subviews]) TRBindingApplyOnce(c, context, registry);
  if ([root isKindOfClass: [NSScrollView class]] && [(NSScrollView *)root documentView])
    TRBindingApplyOnce([(NSScrollView *)root documentView], context, registry);
}
