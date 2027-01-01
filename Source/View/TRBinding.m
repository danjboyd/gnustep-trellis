/* TRBinding.m - bindings from markup to a data context.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TREditableLabel+Internal.h"
#import "TRVirtualBox+Internal.h"
#import "TRTableView.h"
#import "TROutlineView+Internal.h"
#import "TRNavStack+Internal.h"
#import "TRBinding.h"
#import "TRFocus.h"
#import "TRSight.h"
#import "TRRegion.h"
#import "TRElementSchema.h"
#import "TRMarkup+Internal.h"
#import "TRSwitch.h"
#import "TRValueControls.h"
#import "TRDatePicker.h"
#import "TRAsyncImage.h"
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

@implementation TRComponentState
{
  NSMutableDictionary<NSString *, TRProp *> *_types;
  NSMutableDictionary *_values;
  NSDictionary *_start;      /* in a row: what they started as */
  __weak id _item;           /* ...and the item it's for */
}

- (instancetype)init
{
  if ((self = [super init]) != nil)
    {
      _types = [NSMutableDictionary dictionary];
      _values = [NSMutableDictionary dictionary];
    }
  return self;
}

- (void)tr_add:(NSString *)name type:(TRProp *)type value:(id)value
{
  _types[name] = type;
  _values[name] = value;
}
- (NSDictionary *)tr_values { return [_values copy]; }

/* A row's views are used for one item after another: a use in one starts
   anew with each. */
- (void)tr_startFor:(id)item
{
  if (_item == item && _start != nil) return;
  _item = item;
  if (_start == nil) { _start = [_values copy]; return; }
  for (NSString *k in _start) [self setValue: _start[k] forKey: k];
}

/* The value as the state's type, or nil and why not. */
- (id)tr_value:(id)v forState:(NSString *)name why:(NSString **)why
{
  TRProp *p = _types[name];
  if (v == [NSNull null]) v = nil;
  switch (p.type)
    {
      case TRPropTypeBoolean:
        if (v == nil) return @NO;
        if ([v isKindOfClass: [NSNumber class]]) return @([v boolValue]);
        break;
      case TRPropTypeNumber:
        if ([v isKindOfClass: [NSNumber class]] && isfinite([v doubleValue])
            && !(p.minimum && [v compare: p.minimum] == NSOrderedAscending)
            && !(p.maximum && [v compare: p.maximum] == NSOrderedDescending)) return v;
        break;
      case TRPropTypeString:
        if (v == nil) return @"";
        if ([v isKindOfClass: [NSString class]]) return [v copy];
        break;
      case TRPropTypeEnum:
        if (v != nil && [p.values containsObject: v]) return v;
        break;
      case TRPropTypeList:
        if (v == nil) return @[];
        if ([v isKindOfClass: [NSArray class]] && [[NSSet setWithArray: v] isSubsetOfSet: [NSSet setWithArray: p.values]]) return [v copy];
        break;
      default: break;
    }
  if (p.type == TRPropTypeNumber && [v isKindOfClass: [NSNumber class]])
    *why = p.minimum && p.maximum ? [NSString stringWithFormat: @"%@: use a number from %@ to %@", name, p.minimum, p.maximum]
      : (p.minimum ? [NSString stringWithFormat: @"%@: use %@ or more", name, p.minimum]
         : [NSString stringWithFormat: @"%@: use %@ or less", name, p.maximum]);
  else
    *why = [NSString stringWithFormat: @"%@: %@", name,
             p.type == TRPropTypeBoolean ? @"use yes or no"
             : p.type == TRPropTypeNumber ? @"use a number"
             : p.type == TRPropTypeString ? @"use a string"
             : [NSString stringWithFormat: @"use %@%@", p.type == TRPropTypeList ? @"a list of " : @"",
                [p.values componentsJoinedByString: @", "]]];
  return nil;
}

/* Its own keys first: a state may be called "description". */
- (id)valueForKey:(NSString *)k
{
  return _types[k] ? _values[k] : [super valueForKey: k];
}

- (void)setValue:(id)v forKey:(NSString *)k
{
  if (_types[k] == nil) { [super setValue: v forKey: k]; return; }
  NSString *why = nil;
  id now = [self tr_value: v forState: k why: &why];
  if (now == nil) [NSException raise: NSInvalidArgumentException format: @"Trellis: <state> %@", why];
  if ([now isEqual: _values[k]]) return;
  [self willChangeValueForKey: k];
  _values[k] = now;
  [self didChangeValueForKey: k];
}

- (BOOL)validateValue:(id *)v forKey:(NSString *)k error:(NSError **)error
{
  if (_types[k] == nil) return [super validateValue: v forKey: k error: error];
  NSString *why = nil;
  id now = [self tr_value: *v forState: k why: &why];
  if (now == nil)
    {
      if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorInvalidAttribute
                                          userInfo: @{ NSLocalizedDescriptionKey: why }];
      return NO;
    }
  *v = now;
  return YES;
}

+ (BOOL)automaticallyNotifiesObserversForKey:(NSString *)k { (void)k; return NO; }

- (NSString *)description { return [NSString stringWithFormat: @"<%@ %@>", [self class], _values]; }
@end

void TRBindingRecord(NSView *view, NSMutableDictionary *spec)
{
  NSDictionary *was = objc_getAssociatedObject(view, &kTRBindingSpecKey);
  if (TRLoadIsComponentBody()) spec[@"component"] = @YES;
  else if (was[@"component"])
    {
      /* A use with bindings of its own, on the view its body's root was
         built as: the body's stay, apart from the use's (which another
         item's take the place of). */
      if (was[@"slots"]) spec[@"component-slots"] = was[@"slots"];
      if (was[@"hold"]) spec[@"hold"] = was[@"hold"];
      if (was[@"writer"]) spec[@"component-writer"] = was[@"writer"];
      id obs = objc_getAssociatedObject(view, &kTRBindingObserversKey);
      if (obs) spec[@"component-observers"] = obs;
      objc_setAssociatedObject(view, &kTRBindingObserversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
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
  NSDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  return spec[@"bind"] != nil || spec[@"bind-value"] != nil || spec[@"items"] != nil;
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
      *target = c->state != nil && [c->state tr_values][first] != nil ? c->state : c->provided;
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

/* ---- Typing in a field of a list's row ---- */

TRRowFill gTRRowFill;
TRRowFill TRBindingFillRow(TRRowFill fill) { TRRowFill was = gTRRowFill; gTRRowFill = fill; return was; }

/* FNV-1a, 64 bits, over the whole text (-hash samples a long one). */
static NSNumber *TRTextMark(NSString *s)
{
  unsigned long long h = 14695981039346656037ULL;
  unichar buf[256];
  NSUInteger n = [s length];
  for (NSUInteger at = 0; at < n; at += 256)
    {
      NSUInteger len = MIN((NSUInteger)256, n - at);
      [s getCharacters: buf range: NSMakeRange(at, len)];
      for (NSUInteger k = 0; k < len; k++) h = (h ^ buf[k]) * 1099511628211ULL;
    }
  return @(h);
}

/* An edit in a bound field of a row: marks of the texts it has had, from
   the one it began with. An item that comes back with one of them has no
   news: it's as before the typing, or what the field itself wrote, late.
   Marks, not texts, and only until the edit ends. In the field's binding
   spec, "typing". */
@interface TRTyping : NSObject
{
@public
  BOOL typed;
  __weak NSView *view;
  NSMutableSet *had;   /* nil: not being edited */
  NSNumber *first;
}
@end
@implementation TRTyping
- (instancetype)initWithView:(NSView *)v
{
  if ((self = [super init]) != nil)
    {
      view = v;
      BOOL tv = [v isKindOfClass: [NSTextView class]];
      NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
      [nc addObserver: self selector: @selector(began:) name: tv ? NSTextDidBeginEditingNotification : NSControlTextDidBeginEditingNotification object: v];
      [nc addObserver: self selector: @selector(changed:) name: tv ? NSTextDidChangeNotification : NSControlTextDidChangeNotification object: v];
      [nc addObserver: self selector: @selector(ended:) name: tv ? NSTextDidEndEditingNotification : NSControlTextDidEndEditingNotification object: v];
    }
  return self;
}
- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver: self]; }
static NSString *TRTextIn(id v)
{
  if ([v isKindOfClass: [NSText class]]) return [(NSText *)v string];
  NSText *ed = [(NSTextField *)v currentEditor];
  return ed ? [ed string] : [(NSTextField *)v stringValue];
}
/* Before the first change. */
- (void)began:(NSNotification *)n
{
  typed = NO;
  first = TRTextMark(TRTextIn([n object]));
  had = [NSMutableSet setWithObject: first];
}
- (void)changed:(NSNotification *)n
{
  if (had == nil) had = [NSMutableSet set];
  typed = YES;
  [had addObject: TRTextMark(TRTextIn([n object]))];
}
- (void)ended:(NSNotification *)n { (void)n; [self forget]; }
- (void)forget { typed = NO; had = nil; first = nil; }
/* What the model made of the text: trimmed, say. */
- (void)wrote:(NSString *)text { if (had != nil) [had addObject: TRTextMark(text)]; }
- (BOOL)staysOver:(NSString *)text
{
  /* An edit that's aborted ends without a notification. */
  if (gTRRowFill == TRRowOtherItem
      || ([view isKindOfClass: [NSTextField class]] && [(NSTextField *)view currentEditor] == nil)) [self forget];
  return gTRRowFill == TRRowSameItem && typed && [had containsObject: TRTextMark(text)];
}
/* The app's own change: the edit begins again from it. */
- (void)shows:(NSString *)text
{
  if (had == nil) return;
  typed = NO;
  first = TRTextMark(text);
  had = [NSMutableSet setWithObject: first];
}
@end

/* A field or text view of a row that a person can type in; not a label
   edited in place, which has rules of its own (-tr_keepsTypingOver:), nor a
   password field, of which nothing is kept elsewhere. */
static TRTyping *TRTypingIn(NSView *v)
{
  if ([v isKindOfClass: [TREditableLabel class]] || [v isKindOfClass: [NSSecureTextField class]]) return nil;
  if (!([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable])
      && !([v isKindOfClass: [NSTextView class]] && [(NSTextView *)v isEditable])) return nil;
  NSMutableDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  TRTyping *t = spec[@"typing"];
  if (t == nil && spec != nil && gTRRowFill != TRRowNone) spec[@"typing"] = t = [[TRTyping alloc] initWithView: v];
  return t;
}

void TRTypingForget(NSView *field)
{
  [(TRTyping *)((NSDictionary *)objc_getAssociatedObject(field, &kTRBindingSpecKey))[@"typing"] forget];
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
  if ([v conformsToProtocol: @protocol(TRDatePicking)])
    {
      [(id<TRDatePicking>)v setDateValue: [value isKindOfClass: [NSDate class]] ? value : [NSDate date]];
      return;
    }
  if ([v isKindOfClass: [NSColorWell class]])
    {
      NSColor *c = [value isKindOfClass: [NSColor class]] ? value : [NSColor clearColor];
      if (![[(NSColorWell *)v color] isEqual: c]) [(NSColorWell *)v setColor: c];
      return;
    }
  if ([v isKindOfClass: [NSSlider class]] || [v isKindOfClass: [NSStepper class]] || [v isKindOfClass: [NSProgressIndicator class]])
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
      /* (With bind-value= its writer has seen to that.) */
      TRTyping *typing = ((NSDictionary *)objc_getAssociatedObject(v, &kTRBindingSpecKey))[@"bind-value"] ? nil : TRTypingIn(v);
      if ([typing staysOver: str]) return;
      [typing shows: str];
      if (![[(NSTextView *)v string] isEqualToString: str]) [(NSTextView *)v setString: str];
      return;
    }
  if ([v isKindOfClass: [NSTextField class]])
    {
      NSTextField *t = (NSTextField *)v;
      if ([v isKindOfClass: [TREditableLabel class]]
          && [(TREditableLabel *)v tr_keepsTypingOver: value == nil || value == [NSNull null] ? @""
               : [value isKindOfClass: [NSAttributedString class]] ? [value string] : [value description]]) return;
      TRTyping *typing = TRTypingIn(v);
      if (typing)
        {
          NSString *str = value == nil || value == [NSNull null] ? @""
            : [value isKindOfClass: [NSAttributedString class]] ? [value string] : [value description];
          if ([typing staysOver: str]) return;
          [typing shows: str];
        }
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

/* One binding's path, followed one key at a time: the first key on the
   target, the next on that key's value, and so on. So KVO is only ever
   asked for one key: with a path of several, the old KVO of some
   gnustep-base (1.31.1 packages) throws from the app's setter when an
   object in it is replaced by one without the next key, and stays locked,
   so that the next change on another thread waits for ever. */
@class TRBindingLink;
@interface TRBindingObserver : NSObject
{
@public
  __weak NSView *view;
  NSArray<NSString *> *keys;
  NSMutableArray<TRBindingLink *> *links;   /* for the first keys */
  void (^apply)(NSView *view);
}
- (void)changed:(TRBindingLink *)link;
@end

/* One key on one object. An observer of its own, as the same object can
   come twice in a path, and the old KVO can't tell those apart. */
@interface TRBindingLink : NSObject
{
@public
  __weak TRBindingObserver *owner;
  id on;                    /* strong: KVO needs the observer gone before it */
  NSString *key;
}
@end
@implementation TRBindingLink
- (void)observeValueForKeyPath:(NSString *)kp ofObject:(id)o change:(NSDictionary *)c context:(void *)ctx
{
  (void)kp; (void)o; (void)c; (void)ctx;
  TRBindingObserver *b = owner;
  if (b == nil) return;
  if ([NSThread isMainThread]) [b changed: self];
  else dispatch_async(dispatch_get_main_queue(), ^{ [b changed: self]; });
}
- (void)stop
{
  @try { [on removeObserver: self forKeyPath: key]; } @catch (NSException *x) { }
  on = nil;
}
@end

/* Nothing to follow: these don't change, and a small string or date is no
   object KVO can take (it crashes). */
static BOOL TRIsPlainValue(id o)
{
  return o == [NSNull null] || class_isMetaClass(object_getClass(o)) || [o isKindOfClass: [NSString class]] || [o isKindOfClass: [NSValue class]]
    || [o isKindOfClass: [NSDate class]] || [o isKindOfClass: [NSData class]];
}

@implementation TRBindingObserver
- (void)dropFrom:(NSUInteger)i
{
  while ([links count] > i)
    {
      TRBindingLink *l = [links lastObject];
      [links removeLastObject];
      [l stop];
    }
}

/* A last key that isn't there is observed too: it may come. */
- (void)follow:(id)o from:(NSUInteger)i
{
  for (; i < [keys count] && o != nil; i++)
    {
      /* An array's keys and @count change as the array does. */
      if ([keys[i] hasPrefix: @"@"] || TRIsPlainValue(o)
          || [o isKindOfClass: [NSArray class]] || [o isKindOfClass: [NSSet class]] || [o isKindOfClass: [NSOrderedSet class]]) return;
      TRBindingLink *l = [TRBindingLink new];
      l->owner = self;
      l->on = o;
      l->key = keys[i];
      @try
        {
          [o addObserver: l forKeyPath: l->key options: 0 context: NULL];
          [links addObject: l];
          o = i + 1 < [keys count] ? [o valueForKey: l->key] : nil;
        }
      @catch (NSException *x) { return; }
    }
}

- (void)changed:(TRBindingLink *)link
{
  NSView *v = view;
  if (v == nil) return;
  /* (Not there if the object went while this waited for the main thread.) */
  NSUInteger i = [links indexOfObjectIdenticalTo: link];
  if (i != NSNotFound && i + 1 < [keys count])
    {
      [self dropFrom: i + 1];
      id next = nil;
      @try { next = [link->on valueForKey: link->key]; } @catch (NSException *x) { }
      [self follow: next from: i + 1];
    }
  apply(v);
}
- (void)dealloc { [self dropFrom: 0]; }
@end

id TRBindingWatch(NSView *v, id context, NSString *path, void (^apply)(NSView *))
{
  id target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  if (isFixed || target == nil || [tp length] == 0) return nil;
  TRBindingObserver *o = [TRBindingObserver new];
  o->view = v;
  o->keys = [tp componentsSeparatedByString: @"."];
  o->links = [NSMutableArray array];
  o->apply = [apply copy];
  [o follow: target from: 0];
  return [o->links count] ? o : nil;
}

id TRBindingValue(id context, NSString *path) { return TRCurrentValue(context, path); }

BOOL TRBindingTestNow(id test, id context)
{
  if ([test isKindOfClass: [TRBindingTest class]])
    return [(TRBindingTest *)test isTrueWith: ^(NSString *path) { return TRCurrentValue(context, path); }];
  BOOL negate = [test hasPrefix: @"!"];
  return TRBindingTruthy(TRCurrentValue(context, negate ? [test substringFromIndex: 1] : test)) != negate;
}

NSArray *TRBindingTestPaths(id test)
{
  if ([test isKindOfClass: [TRBindingTest class]]) return [(TRBindingTest *)test paths];
  return @[ [test hasPrefix: @"!"] ? [test substringFromIndex: 1] : test ];
}

static void TRObserve(NSView *v, id context, NSString *path, void (^apply)(NSView *))
{
  id o = TRBindingWatch(v, context, path, apply);
  if (o == nil) return;
  NSMutableArray *list = objc_getAssociatedObject(v, &kTRBindingObserversKey);
  if (list == nil)
    {
      list = [NSMutableArray array];
      objc_setAssociatedObject(v, &kTRBindingObserversKey, list, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  [list addObject: o];
}

void TRBindingForget(NSArray *views)
{
  for (NSView *v in views)
    {
      objc_setAssociatedObject(v, &kTRBindingObserversKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [(TRSlotList *)((NSDictionary *)objc_getAssociatedObject(v, &kTRBindingSpecKey))[@"slots"] forget];
      [(NSMutableDictionary *)objc_getAssociatedObject(v, &kTRBindingSpecKey) removeObjectForKey: @"scroll-keeper"];
    }
}

/* ---- <if> and <each> (0.15) ---- */

void TRBindingRecordSlots(NSView *view, TRSlotList *slots)
{
  NSMutableDictionary *spec = objc_getAssociatedObject(view, &kTRBindingSpecKey);
  if (spec) spec[@"slots"] = slots;
  else TRBindingRecord(view, [@{ @"slots": slots } mutableCopy]);
}

TRSlotList *TRBindingSlots(NSView *view)
{
  NSDictionary *spec = view ? objc_getAssociatedObject(view, &kTRBindingSpecKey) : nil;
  return spec[@"slots"] ?: spec[@"component-slots"];
}

void TRBindingActivateSlots(NSArray *views)
{
  for (NSView *v in views)
    {
      [(TRSlotList *)((NSDictionary *)objc_getAssociatedObject(v, &kTRBindingSpecKey))[@"slots"] bindTo: nil observe: NO];
      if ([v isKindOfClass: [TRAsyncImageView class]]) [(TRAsyncImageView *)v tr_start];
    }
}

/* ---- Lists ---- */

@interface TRBoundListSource : NSObject <TRItemSource>
{
@public
  NSArray *items;
  BOOL remoteImages;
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
      o.loadsRemoteImages = remoteImages;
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

/* <virtual items= key=> (0.20): with keys, a reload keeps each item's view. */
@interface TRBoundKeyedListSource : TRBoundListSource
{
@public
  NSString *keyPath;
}
@end
@implementation TRBoundKeyedListSource
- (id)virtualBox:(TRVirtualBox *)box keyForItemAtIndex:(NSInteger)i
{
  (void)box;
  return i >= 0 && i < (NSInteger)[items count] ? TRKeyPathValue(items[(NSUInteger)i], keyPath) : nil;
}
@end

static void TRBindList(TRVirtualBox *vb, NSDictionary *spec, id context, TRElementRegistry *registry, id owner)
{
  TRBoundListSource *src;
  if ([spec[@"key"] length])
    {
      TRBoundKeyedListSource *keyed = [TRBoundKeyedListSource new];
      keyed->keyPath = spec[@"key"];
      src = keyed;
    }
  else src = [TRBoundListSource new];
  src->registry = registry;
  src->owner = owner;
  NSString *tpl = spec[@"template"];
  if (tpl && [registry.elementNames containsObject: tpl])
    {
      src->componentName = tpl;
      src->remoteImages = [spec[@"remote-images"] boolValue];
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

/* ---- Classes, states and enabling (0.15) ---- */

void TRCollectEnableable(NSView *view, NSMutableArray *out);   /* TRBoxView.m */

@interface TRHeldControl : NSObject
{
@public
  __weak NSView *view;
}
@end
@implementation TRHeldControl
@end

/* The controls one bind-enabled= turned off: only those that were on, so
   turning it on again leaves a control the markup or the app disabled as
   it was. In the view's binding spec under "hold"; when the view goes, a
   control that outlives it (a keep="yes" view) is turned on again. */
@interface TREnableHold : NSObject
{
@public
  BOOL off;
  NSMutableArray *held;   /* TRHeldControl */
}
@end

static TREnableHold *TRHoldOf(NSView *v)
{
  return ((NSDictionary *)objc_getAssociatedObject(v, &kTRBindingSpecKey))[@"hold"];
}

/* The nearest hold that is off on v or a view around it, up to and
   including last (nil: to the top), other than one. */
static TREnableHold *TRHoldOver(NSView *v, NSView *last, TREnableHold *__unsafe_unretained other)
{
  for (; v != nil; v = [v superview])
    {
      TREnableHold *h = TRHoldOf(v);
      if (h != nil && h != other && h->off) return h;
      if (v == last) break;
    }
  return nil;
}

static void TRHoldAdd(TREnableHold *h, NSView *c)
{
  TRHeldControl *w = [TRHeldControl new];
  w->view = c;
  [h->held addObject: w];
}

static void TRHoldControlsIn(TREnableHold *h, NSView *root)
{
  NSMutableArray *all = [NSMutableArray array];
  TRCollectEnableable(root, all);
  /* Controls, and splits: a TRSplitView isn't an NSControl but has the
     same -isEnabled and -setEnabled:. */
  for (id c in all)
    if ([(NSControl *)c isEnabled])
      {
        [(NSControl *)c setEnabled: NO];
        TRHoldAdd(h, c);
      }
}

/* Gives back the held controls (those inside a view, or all with nil):
   on again, or on to another hold that still wants them off, looking no
   further up than inside. */
static void TRHoldGiveBack(TREnableHold *__unsafe_unretained h, NSView *inside)
{
  NSArray *was = h->held;
  h->held = [NSMutableArray array];
  for (TRHeldControl *w in was)
    {
      NSView *c = w->view;
      if (c == nil) continue;
      if (inside != nil && c != inside && ![c isDescendantOf: inside]) { [h->held addObject: w]; continue; }
      TREnableHold *over = TRHoldOver(c, inside, h);
      if (over) TRHoldAdd(over, c);
      else [(NSControl *)c setEnabled: YES];
    }
}

@implementation TREnableHold
- (instancetype)init
{
  if ((self = [super init])) held = [NSMutableArray array];
  return self;
}
- (void)dealloc
{
  if (off) TRHoldGiveBack(self, nil);
}
@end

static void TRSetBoundEnabled(NSView *v, BOOL on)
{
  NSMutableDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  TREnableHold *h = spec[@"hold"];
  if (on == (h == nil || !h->off)) return;
  if (h == nil) spec[@"hold"] = h = [TREnableHold new];
  h->off = !on;
  if (on) TRHoldGiveBack(h, nil);
  else TRHoldControlsIn(h, v);
  if (on && gTRFocusWanted) TRFocusSoon([v window]);
}

void TRBindingWillMove(NSView *view)
{
  for (NSView *p = [view superview]; p != nil; p = [p superview])
    {
      TREnableHold *h = TRHoldOf(p);
      if (h != nil && h->off) TRHoldGiveBack(h, view);
    }
}

void TRBindingDidMove(NSView *view)
{
  TREnableHold *h = TRHoldOver([view superview], nil, nil);
  if (h) TRHoldControlsIn(h, view);
}

/* ---- Once per turn (0.15) ---- */

static NSMutableArray *gTurn[3];
static BOOL gTurnSet;

BOOL TRBindingPending(void) { return gTurnSet; }

int gTRListUpdates = 0;

void TRBindingFlush(void)
{
  if (!gTurnSet || gTRPrimed > 0 || gTRListUpdates > 0) return;   /* not halfway through building, or a list's update */
  gTurnSet = NO;
  NSArray *work[3];
  for (int i = 0; i < 3; i++) { work[i] = gTurn[i]; gTurn[i] = nil; }
  TRRegionUpdateBegin();
  @try { for (int i = 0; i < 3; i++) for (void (^w)(void) in work[i]) w(); }
  @finally { TRRegionUpdateEnd(); }
}

/* view: a pixel of it is marked, so that a draw of its window in this
   turn gets to its box, which takes the changes up first. */
void TRBindingSoon(NSView *view, TRTurnPhase phase, void (^work)(void))
{
  if ([view window] != nil) [view setNeedsDisplayInRect: NSMakeRect(0, 0, 1, 1)];
  if (gTurn[phase] == nil) gTurn[phase] = [NSMutableArray array];
  [gTurn[phase] addObject: [work copy]];
  if (gTurnSet) return;
  gTurnSet = YES;
  dispatch_async(dispatch_get_main_queue(), ^{ TRBindingFlush(); });
}

@interface TRSoonMark : NSObject
{
@public
  __weak id context;
}
@end
@implementation TRSoonMark
@end

/* Runs update for v at the end of the turn, once however often it's
   asked for, unless v or the data context has gone by then. The mark in
   its spec says it's coming; taking the mark away calls it off (a view
   bound to another item). */
static void TRViewSoon(NSView *v, id context, NSString *key, TRTurnPhase phase, void (*update)(NSView *, id))
{
  NSMutableDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  if (context == nil) return;
  TRSoonMark *mark = spec[key];
  if (mark != nil && mark->context == context) return;
  spec[key] = mark = [TRSoonMark new];
  mark->context = context;
  __weak NSView *weakView = v;
  TRBindingSoon(v, phase, ^{
    NSView *view = weakView;
    if (view == nil) return;
    NSMutableDictionary *sp = objc_getAssociatedObject(view, &kTRBindingSpecKey);
    if (sp[key] != mark) return;
    [sp removeObjectForKey: key];
    id ctx = mark->context;
    if (ctx != nil) update(view, ctx);
  });
}

static NSArray *TRClassesNow(NSArray *list, id context)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSArray *p in list)
    [out addObject: @[ p[0], @(TRBindingTestNow(p[1], context) != [p[2] boolValue]) ]];
  return out;
}

static void TRUpdateClasses(NSView *v, id context)
{
  NSDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  BOOL changed = NO;
  if (!TRSetClasses(v, TRClassesNow(spec[@"bind-class"], context), &changed) || !changed) return;
  TRRestyleBegin();
  TRRestyleLater(v, TRRestyleAll, nil);
  TRRestyleEnd();
}

/* The state goes on the node that styles the view: its box's node for
   it, or its own as a root (a row). */
void TRSetBoundState(NSView *v, NSString *name, BOOL on)
{
  NSView *sup = [v superview];
  TRBoxView *box = nil;
  TRNode *n = nil;
  if ([sup isKindOfClass: [TRBoxView class]])
    {
      box = (TRBoxView *)sup;
      n = [box nodeForSubview: v];
    }
  if (n == nil && [v isKindOfClass: [TRBoxView class]])
    {
      box = (TRBoxView *)v;
      n = [box node];
    }
  if (n == nil || [n hasTrellisState: name] == on) return;
  [n setTrellisState: name active: on];
  [box setNeedsTrellisLayout];
  [v setNeedsDisplay: YES];
}

/* Applies a truth value now and, observing, whenever it changes. The
   value is read when it is applied, on the main thread. */
static void TRBindFlag(NSView *v, id context, id test, BOOL negate, BOOL observe, void (^set)(NSView *, BOOL))
{
  set(v, TRBindingTestNow(test, context) != negate);
  if (!observe) return;
  __weak id weakContext = context;
  for (NSString *path in TRBindingTestPaths(test))
    TRObserve(v, context, path, ^(NSView *view) { set(view, TRBindingTestNow(test, weakContext) != negate); });
}

/* ---- bind-var= (0.15) ---- */

NSDictionary *TRBindingVars(NSView *view)
{
  return ((NSDictionary *)objc_getAssociatedObject(view, &kTRBindingSpecKey))[@"vars"];
}

static void TRVarTell(NSString *path, NSString *what)
{
  static NSMutableSet *told;
  if (told == nil) told = [NSMutableSet set];
  if ([told containsObject: path]) return;
  [told addObject: path];
  NSLog(@"Trellis: bind-var=: %@ (from %@); not used", what, path);
}

/* A model's value as a property's: a string, a number in plain digits or
   a colour. Data reaches nothing else: no other token, file or
   declaration. */
static NSString *TRVarText(id v, NSString *path)
{
  if (v == nil || v == [NSNull null]) return nil;
  if ([v isKindOfClass: [NSNumber class]])
    {
      double d = [v doubleValue];
      if (!isfinite(d)) return nil;
      NSString *s = [NSString stringWithFormat: @"%.6f", d];
      while ([s hasSuffix: @"0"]) s = [s substringToIndex: [s length] - 1];
      if ([s hasSuffix: @"."]) s = [s substringToIndex: [s length] - 1];
      return [s isEqualToString: @"-0"] ? @"0" : s;
    }
  if ([v isKindOfClass: [NSColor class]])
    {
      NSColor *c = [v colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
      if (c != nil)
        return [NSString stringWithFormat: @"rgba(%d, %d, %d, %.3f)", (int)lround([c redComponent] * 255),
                         (int)lround([c greenComponent] * 255), (int)lround([c blueComponent] * 255), [c alphaComponent]];
    }
  if (![v isKindOfClass: [NSString class]])
    {
      TRVarTell(path, [NSString stringWithFormat: @"a %@ isn't a string, a number or a colour", NSStringFromClass([v class])]);
      return nil;
    }
  NSString *s = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *low = [s lowercaseString];
  for (NSString *bad in @[ @";", @"{", @"}", @"/*", @"\\", @"url(", @"var(", @"calc(", @"expression" ])
    if ([low rangeOfString: bad].location != NSNotFound)
      {
        TRVarTell(path, [NSString stringWithFormat: @"a value can't have \"%@\"", bad]);
        return nil;
      }
  return [s length] ? s : nil;
}

static NSDictionary *TRVarsNow(NSArray *list, id context)
{
  NSMutableDictionary *now = [NSMutableDictionary dictionary];
  for (NSArray *p in list)
    {
      NSString *s = TRVarText(TRCurrentValue(context, p[1]), p[1]);
      if (s) now[p[0]] = s;
    }
  return now;
}

/* One of a view's values doesn't parse where a rule uses it (or one of
   another view restyled with it): tries them one by one. */
static void TRSortOutVars(NSView *v)
{
  NSMutableDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  NSDictionary *now = spec[@"vars-asked"];
  NSMutableDictionary *good = [NSMutableDictionary dictionary];
  for (NSArray *p in spec[@"bind-var"])
    {
      NSString *s = now[p[0]];
      if (s == nil) continue;
      good[p[0]] = s;
      spec[@"vars"] = [good copy];
      NSError *err = nil;
      if (TRRestyleForVars(v, &err)) continue;
      TRVarTell(p[1], [NSString stringWithFormat: @"%@: %@", p[0], [err localizedDescription]]);
      [good removeObjectForKey: p[0]];
    }
  spec[@"vars"] = good;
  NSError *err = nil;
  if (!TRRestyleForVars(v, &err)) NSLog(@"Trellis: restyling for bind-var=: %@", [err localizedDescription]);
}

/* Reads a view's values and restyles it if they changed. */
static void TRUpdateVars(NSView *v, id context)
{
  NSMutableDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
  NSDictionary *now = TRVarsNow(spec[@"bind-var"], context);
  /* Compared with what was asked for, so a bad value is tried once; at
     first with what it was built with. */
  NSDictionary *was = spec[@"vars-asked"] ?: TRVarsBuiltWith(v);
  BOOL same = [now isEqual: was ?: @{}] && !(gTRPrimeFailed && spec[@"vars-asked"] == nil);
  spec[@"vars-asked"] = now;
  if (same)
    {
      if (spec[@"vars"] == nil) spec[@"vars"] = now;
      return;
    }
  spec[@"vars"] = now;
  TRVarsAreNow(v);
  __weak NSView *weakView = v;
  TRRestyleBegin();
  TRRestyleLater(v, TRRestyleVars, ^{ NSView *view = weakView; if (view) TRSortOutVars(view); });
  TRRestyleEnd();
}

void TRBindingPrime(NSArray *elements, TRMarkupDocument *doc, id context)
{
  for (TRMarkupElement *e in elements)
    {
      NSString *cls = e.attributes[@"bind-class"], *vars = e.attributes[@"bind-var"];
      /* Not a row's, and an <if>'s when that's built. */
      if ([e.name isEqualToString: @"template"] || TRIsRegionName(e.name)) continue;
      TRBindingPrime(e.children, doc, context);
      if (cls == nil && vars == nil) continue;
      /* A bad list is the loader's to report. */
      NSArray *list = cls ? [e tr_listForAttribute: @"bind-class" names: TRBindingNamesClasses why: NULL] : nil;
      if (list)
        {
          NSMutableArray *now = [[e classes] mutableCopy] ?: [NSMutableArray array];
          for (NSArray *c in TRClassesNow(list, context))
            {
              if ([c[1] boolValue] && ![now containsObject: c[0]]) [now addObject: c[0]];
              else if (![c[1] boolValue]) [now removeObject: c[0]];
            }
          if (![now isEqualToArray: [e classes] ?: @[]])
            {
              [e tr_setClassAttribute: [now count] ? [now componentsJoinedByString: @" "] : nil];
              [doc tr_forgetCachedStyles];
              [doc tr_compiledStylesChanged];
            }
        }
      list = vars ? TRParseBindingList(vars, TRBindingNamesProperties, NULL) : nil;
      if (list)
        {
          NSDictionary *now = TRVarsNow(list, context);
          if ([now isEqual: [doc tr_boundPropertiesForElement: e] ?: @{}]) continue;
          [doc tr_setBoundProperties: now forElement: e];
          [doc tr_compiledStylesChanged];
        }
    }
}

static void TRApplyVars(NSView *v, NSDictionary *spec, id context, BOOL observe)
{
  if (spec[@"bind-var"] == nil) return;
  [(NSMutableDictionary *)spec removeObjectForKey: @"vars-pending"];
  TRUpdateVars(v, context);
  if (!observe) return;
  __weak id weakContext = context;
  for (NSArray *p in spec[@"bind-var"])
    TRObserve(v, context, p[1], ^(NSView *view) {
      id c = weakContext;
      if (c) TRViewSoon(view, c, @"vars-pending", TRTurnVars, TRUpdateVars);
    });
}

static void TRApplyFlags(NSView *v, NSDictionary *spec, id context, BOOL observe)
{
  if (spec[@"bind-class"])
    {
      [(NSMutableDictionary *)spec removeObjectForKey: @"classes-pending"];
      TRUpdateClasses(v, context);
      __weak id weakContext = context;
      if (observe)
        for (NSArray *p in spec[@"bind-class"])
          for (NSString *path in TRBindingTestPaths(p[1]))
            TRObserve(v, context, path, ^(NSView *view) {
              TRViewSoon(view, weakContext, @"classes-pending", TRTurnClasses, TRUpdateClasses);
            });
    }
  for (NSArray *p in spec[@"bind-state"])
    {
      NSString *name = p[0];
      TRBindFlag(v, context, p[1], [p[2] boolValue], observe, ^(NSView *view, BOOL on) { TRSetBoundState(view, name, on); });
    }
  if (spec[@"bind-enabled"])
    TRBindFlag(v, context, spec[@"bind-enabled"], NO, observe, ^(NSView *view, BOOL on) { TRSetBoundEnabled(view, on); });
}

/* ---- Two ways: bind-value= (0.15) ---- */

NSView *TREntryRowAround(NSView *view);   /* TRLoader.m */
@interface NSView (TREntryRowMessage)
- (void)tr_setEntryRowInvalid:(NSString *)message;
- (NSString *)tr_entryRowInvalid;
@end

/* One control's side of bind-value=: reads the control, writes the model
   and shows the model's value. In the control's binding spec under
   "writer". Text controls are heard through their own notifications, so
   an app's delegate stays; the others through their action, which goes
   on to where it went once the model has the value. */
@interface TRValueWriter : NSObject
{
@public
  __weak NSView *view;
  __weak id context;
  NSString *path;
  NSArray *values;          /* segments: each one's value */
  NSDictionary *byTitle;    /* a pop-up: title -> value, where they differ */
  NSString *radioValue;
  __weak id nextTarget;
  SEL nextAction;
  id seen;                  /* what the control held when last written or shown */
  BOOL writing;             /* the model is being set: its KVO is our echo */
  BOOL applying;            /* the control is being set: its notifications are ours */
  BOOL refused;
  NSString *rowMessage;     /* the entry row's before a refusal */
}
@end

static BOOL TRIsText(NSView *v) { return [v isKindOfClass: [NSTextField class]] || [v isKindOfClass: [NSTextView class]]; }

static BOOL TRButtonIsOn(NSButton *b)
{
#ifdef GNUSTEP
  return [[[b cell] objectValue] integerValue] == NSControlStateValueOn;   /* see TRToggleButton.m */
#else
  return [b state] == NSControlStateValueOn;
#endif
}

static NSString *TRPlainText(id v)
{
  if (v == nil || v == [NSNull null]) return @"";
  return [v isKindOfClass: [NSAttributedString class]] ? [v string] : [v description];
}

static BOOL TRSameValue(id a, id b)
{
  if (a == [NSNull null]) a = nil;
  if (b == [NSNull null]) b = nil;
  return a == b || [a isEqual: b] || (a && b && [[a description] isEqualToString: [b description]]);
}

@implementation TRValueWriter

- (void)dealloc { [[NSNotificationCenter defaultCenter] removeObserver: self]; }

/* The control's value; nil for a radio button that's off (nothing to say). */
- (id)controlValue
{
  NSView *v = view;
  if ([v isKindOfClass: [NSTextView class]]) return [[(NSTextView *)v string] copy];
  if ([v isKindOfClass: [NSTextField class]])
    {
      NSText *ed = [(NSTextField *)v currentEditor];
      return [(ed ? [ed string] : [(NSTextField *)v stringValue]) copy];
    }
  if ([v isKindOfClass: [TRTokenField class]]) return [[(TRTokenField *)v tokens] copy];
  if ([v isKindOfClass: [TRSwitch class]]) return @([(TRSwitch *)v isOn]);
  if ([v isKindOfClass: [NSPopUpButton class]])
    {
      NSString *t = [(NSPopUpButton *)v titleOfSelectedItem];
      return t ? (byTitle[t] ?: t) : nil;
    }
  if ([v isKindOfClass: [NSSegmentedControl class]])
    {
      NSSegmentedControl *sc = (NSSegmentedControl *)v;
      NSMutableArray *on = [NSMutableArray array];
      for (NSInteger i = 0; i < [sc segmentCount]; i++)
        if ([sc isSelectedForSegment: i]) [on addObject: i < (NSInteger)[values count] ? values[i] : ([sc labelForSegment: i] ?: @"")];
      return [[sc cell] trackingMode] == NSSegmentSwitchTrackingSelectAny ? on : [on firstObject];
    }
  if ([v isKindOfClass: [NSSlider class]]) return @([(NSSlider *)v doubleValue]);
  if ([v isKindOfClass: [NSStepper class]])
    {
      double d = [(NSStepper *)v doubleValue];
      return d == floor(d) && fabs(d) < 1e15 ? @((long long)d) : @(d);
    }
  if ([v conformsToProtocol: @protocol(TRDatePicking)]) return [(id<TRDatePicking>)v dateValue];
  if ([v isKindOfClass: [NSColorWell class]]) return [(NSColorWell *)v color];
  if ([v isKindOfClass: [NSButton class]])
    {
      BOOL on = TRButtonIsOn((NSButton *)v);
      return radioValue ? (on ? radioValue : nil) : @(on);
    }
  return nil;
}

- (void)setControlValue:(id)value
{
  NSView *v = view;
  if (value == [NSNull null]) value = nil;
  if ([v isKindOfClass: [NSTextField class]])
    {
      NSString *s = TRPlainText(value);
      NSText *ed = [(NSTextField *)v currentEditor];
      if ([[self controlValue] isEqual: s]) return;
      if (ed)
        {
          /* Being typed in: its editor, so it keeps the keyboard. */
          [ed setString: s];
          [ed setSelectedRange: NSMakeRange([s length], 0)];
        }
      else [(NSTextField *)v setStringValue: s];
      TRInvalidate(v);
    }
  else if ([v isKindOfClass: [NSPopUpButton class]])
    {
      NSPopUpButton *p = (NSPopUpButton *)v;
      NSInteger pick = -1;
      for (NSInteger i = 0; value != nil && pick < 0 && i < [p numberOfItems]; i++)
        {
          NSString *t = [p itemTitleAtIndex: i];
          if (TRSameValue(byTitle[t] ?: t, value)) pick = i;
        }
      if ([p indexOfSelectedItem] != pick) [p selectItemAtIndex: pick];
    }
  else if ([v isKindOfClass: [NSSegmentedControl class]])
    {
      NSSegmentedControl *sc = (NSSegmentedControl *)v;
      NSArray *want = [value isKindOfClass: [NSArray class]] ? value : (value ? @[ value ] : @[]);
      NSMutableIndexSet *on = [NSMutableIndexSet indexSet];
      for (NSInteger i = 0; i < [sc segmentCount]; i++)
        for (id w in want)
          if (TRSameValue(i < (NSInteger)[values count] ? values[i] : [sc labelForSegment: i], w)) [on addIndex: i];
      /* Off first: on a pick-one control a later NO clears the pick. */
      for (NSInteger i = 0; i < [sc segmentCount]; i++)
        if (![on containsIndex: i] && [sc isSelectedForSegment: i]) [sc setSelected: NO forSegment: i];
      for (NSInteger i = 0; i < [sc segmentCount]; i++)
        if ([on containsIndex: i] && ![sc isSelectedForSegment: i])
          {
            if ([[sc cell] trackingMode] == NSSegmentSwitchTrackingSelectOne) { [sc setSelectedSegment: i]; break; }
            [sc setSelected: YES forSegment: i];
          }
    }
  else if (radioValue)
    [(NSButton *)v setState: TRSameValue(radioValue, value) ? NSControlStateValueOn : NSControlStateValueOff];
  else if ([v isKindOfClass: [NSButton class]])
    [(NSButton *)v setState: TRBindingTruthy(value) ? NSControlStateValueOn : NSControlStateValueOff];
  else TRSetContent(v, value, nil, nil);
}

- (void)showModel
{
  applying = YES;
  id now = TRCurrentValue(context, path);
  NSString *text = TRPlainText(now);
  TRTyping *typing = view ? TRTypingIn(view) : nil;
  if (typing != nil && ![text isEqual: [self controlValue]]) [typing shows: text];
  [self setControlValue: now];
  applying = NO;
  seen = [self controlValue];
  [self setRefused: NO error: nil];
}

/* A value the model refused: the control's "invalid" state, and an
   <entry-row>'s error look with the reason. */
- (void)setRefused:(BOOL)no error:(NSError *)error
{
  NSView *v = view;
  if (v == nil || (!no && !refused)) return;
  NSView *row = TREntryRowAround(v);
  if (no && !refused) rowMessage = [[row tr_entryRowInvalid] copy];
  refused = no;
  TRSetBoundState(v, @"invalid", no);
  if (row) [row tr_setEntryRowInvalid: no ? ([error localizedDescription] ?: @"") : rowMessage];
  if (!no) rowMessage = nil;
}

- (void)write
{
  id value = [self controlValue], target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  seen = value;
  if (value == nil && radioValue) return;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  if (isFixed || target == nil) return;
  id now = TRKeyPathValue(target, tp);
  /* A field on a number, tokens on a string: the model's kind of value. */
  if ([now isKindOfClass: [NSNumber class]] && [value isKindOfClass: [NSString class]])
    {
      NSScanner *sc = [NSScanner scannerWithString: value];
      double d;
      if (![sc scanDouble: &d] || ![sc isAtEnd])
        {
          [self setRefused: YES error: [NSError errorWithDomain: @"TRBinding" code: 1 userInfo:
            @{NSLocalizedDescriptionKey: @"Enter a number"}]];
          return;
        }
      value = d == floor(d) && fabs(d) < 1e15 ? @((long long)d) : @(d);
    }
  else if ([now isKindOfClass: [NSString class]] && [value isKindOfClass: [NSArray class]])
    value = [value componentsJoinedByString: @", "];
  NSError *err = nil;
  BOOL ok = NO;
  writing = YES;
  @try
    {
      id v = value;
      ok = [target validateValue: &v forKeyPath: tp error: &err];
      if (ok && !(v == now || [v isEqual: now])) [target setValue: v forKeyPath: tp];
    }
  @catch (NSException *x)
    {
      static NSMutableSet *told;
      if (told == nil) told = [NSMutableSet set];
      if (![told containsObject: path]) NSLog(@"Trellis: bind-value=\"%@\": %@", path, [x reason]);
      [told addObject: path];
      writing = NO;
      return;
    }
  writing = NO;
  [self setRefused: !ok error: err];
  if (ok && view != nil && TRIsText(view)) [TRTypingIn(view) wrote: TRPlainText(TRKeyPathValue(target, tp))];
  /* What the model made of it: a slider's step, say. Text waits for the
     end of editing, or a trimmed space couldn't be typed. */
  if (ok && !TRIsText(view)) [self showModel];
  if (radioValue)
    for (NSView *s in [[view superview] subviews])
      {
        /* The group's others, in a list row (no KVO there), and another
           group's, which AppKit turns off with the same action. */
        TRValueWriter *w = s == view ? nil : ((NSDictionary *)objc_getAssociatedObject(s, &kTRBindingSpecKey))[@"writer"];
        if (w != nil && w->radioValue) [w showModel];
      }
}

- (void)textChanged:(NSNotification *)n { (void)n; if (!applying) [self write]; }

- (void)textEnded:(NSNotification *)n
{
  (void)n;
  if (applying) return;
  if (!TRSameValue([self controlValue], seen)) [self write];
  if (!refused) [self performSelector: @selector(showAfterEditing) withObject: nil afterDelay: 0];
}

/* Once the editor has gone, what the model kept. */
- (void)showAfterEditing
{
  if (view != nil && !refused && !([view isKindOfClass: [NSTextField class]] && [(NSTextField *)view currentEditor]))
    [self showModel];
}

- (void)acted:(id)sender
{
  if (!applying) [self write];
  if (nextAction) [NSApp sendAction: nextAction to: nextTarget from: sender];
}

- (void)listen
{
  NSView *v = view;
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  if ([v isKindOfClass: [NSTextView class]])
    {
      [nc addObserver: self selector: @selector(textChanged:) name: NSTextDidChangeNotification object: v];
      [nc addObserver: self selector: @selector(textEnded:) name: NSTextDidEndEditingNotification object: v];
      return;
    }
  if ([v isKindOfClass: [NSTextField class]])
    {
      [nc addObserver: self selector: @selector(textChanged:) name: NSControlTextDidChangeNotification object: v];
      [nc addObserver: self selector: @selector(textEnded:) name: NSControlTextDidEndEditingNotification object: v];
      if (![v isKindOfClass: [NSSearchField class]]) return;   /* its clear button only sends the action */
    }
  nextTarget = [(NSControl *)v target];
  nextAction = [(NSControl *)v action];
  [(NSControl *)v setTarget: self];
  [(NSControl *)v setAction: @selector(acted:)];
}
@end

static void TRBindValue(NSView *v, NSDictionary *spec, id context, BOOL observe)
{
  TRValueWriter *w = spec[@"writer"];
  if (w == nil)
    {
      w = [TRValueWriter new];
      w->view = v;
      w->path = spec[@"bind-value"];
      w->values = spec[@"values"];
      w->byTitle = spec[@"by-title"];
      w->radioValue = spec[@"radio-value"];
      ((NSMutableDictionary *)spec)[@"writer"] = w;
      [w listen];
    }
  /* The same item with nothing new: what's typed stays, and is written to
     it from here, at the end of the edit at the latest. Only the object
     that took the typing and has the first value again was set back. */
  BOOL took = w->context == context && !w->refused;
  w->context = context;
  TRTyping *typing = TRTypingIn(v);
  NSString *now = typing ? TRPlainText(TRCurrentValue(context, w->path)) : nil;
  if ([typing staysOver: now] && !(took && ![now isEqual: [w controlValue]] && [typing->first isEqual: TRTextMark(now)])) w->seen = nil;
  else [w showModel];
  if (!observe) return;
  __weak TRValueWriter *weakWriter = w;
  TRObserve(v, context, w->path, ^(NSView *view) {
    TRValueWriter *s = weakWriter;
    (void)view;
    if (s && !s->writing) [s showModel];
  });
}

BOOL TRBindingWrite(id context, NSString *path, id value)
{
  id target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  if (isFixed || target == nil) return NO;
  @try { [target setValue: value forKeyPath: tp]; }
  @catch (NSException *x)
    {
      static NSMutableSet *told;
      if (told == nil) told = [NSMutableSet set];
      if (![told containsObject: path]) NSLog(@"Trellis: \"%@\": %@", path, [x reason]);
      [told addObject: path];
      return NO;
    }
  return YES;
}

BOOL TRBindingPathIsFixed(id context, NSString *path)
{
  id target = nil, fixed = nil;
  NSString *tp = nil;
  BOOL isFixed = NO;
  TRResolve(context, path, &target, &tp, &fixed, &isFixed);
  return isFixed;
}

/* ---- bind-expanded= (0.19) ---- */

/* The model's collection of open keys, both ways: the person's change is
   written as the kind it was, an NSSet or an NSArray (an NSArray for nil,
   which goes in a property list). */
static void TRBindExpanded(TROutlineView *ov, NSString *path, id context)
{
  __weak id weakContext = context;
  __weak TROutlineView *weakView = ov;
  __block BOOL writing = NO;
  void (^show)(void) = ^{
    id v = TRCurrentValue(weakContext, path);
    weakView.expandedKeys = [v isKindOfClass: [NSArray class]] ? [NSSet setWithArray: v] : [v isKindOfClass: [NSSet class]] ? v : [NSSet set];
  };
  show();
  TRObserve(ov, context, path, ^(NSView *view) { (void)view; if (!writing) show(); });
  ov.tr_expandedByUser = ^(id key, BOOL open) {
    id was = TRCurrentValue(weakContext, path);
    id now = [was isKindOfClass: [NSSet class]] || [was isKindOfClass: [NSArray class]] ? [was mutableCopy] : [NSMutableArray array];
    if (!open) [now removeObject: key];
    else if (![now containsObject: key]) [now addObject: key];
    writing = YES;
    BOOL ok = TRBindingWrite(weakContext, path, [now copy]);
    writing = NO;
    if (ok) show();   /* what the setter made of it */
  };
}

/* ---- bind-scroll= (0.22) ---- */

/* The keeper is in the view's spec, as a bind-value='s writer. */
static void TRBindScroll(NSView *v, NSDictionary *spec, id context, BOOL observe)
{
  NSString *path = spec[@"bind-scroll"];
  if (path == nil || !observe || ![v isKindOfClass: [NSScrollView class]]) return;
  TRScrollKeeper *k = [[TRScrollKeeper alloc] initWithView: (NSScrollView *)v context: context path: path];
  ((NSMutableDictionary *)spec)[@"scroll-keeper"] = k;
  __weak TRScrollKeeper *weakKeeper = k;
  TRObserve(v, context, path, ^(NSView *view) { (void)view; [weakKeeper modelChanged]; });
}

/* ---- Activation ---- */

static void TRApplySpec(NSView *v, NSDictionary *spec, id context, TRElementRegistry *registry, BOOL observe, id owner)
{
  TRApplyFlags(v, spec, context, observe);
  TRApplyVars(v, spec, context, observe);
  if ([v isKindOfClass: [TRAsyncImageView class]])
    {
      NSString *src = spec[@"bind-src"];
      if (src == nil) [(TRAsyncImageView *)v tr_start];
      else
        {
          __weak id weakContext = context;
          void (^load)(NSView *) = ^(NSView *view) { [(TRAsyncImageView *)view tr_setSource: TRCurrentValue(weakContext, src)]; };
          load(v);
          if (observe) TRObserve(v, context, src, load);
        }
    }
  NSString *tip = spec[@"bind-tooltip"];
  if (tip)
    {
      __weak id weakContext = context;
      void (^set)(NSView *) = ^(NSView *view) {
        id t = TRCurrentValue(weakContext, tip);
        [view tr_setToolTip: t == nil || t == [NSNull null] ? nil : [t description]];
      };
      set(v);
      if (observe) TRObserve(v, context, tip, set);
    }
  if (spec[@"bind-focus"] && observe)
    {
      TRFocusBinding *f = spec[@"focus"];
      if (f == nil) ((NSMutableDictionary *)spec)[@"focus"] = f = [[TRFocusBinding alloc] initWithView: v path: spec[@"bind-focus"]];
      __weak TRFocusBinding *weakFocus = f;
      [f bindTo: context];
      TRObserve(v, context, spec[@"bind-focus"], ^(NSView *view) { (void)view; [weakFocus modelChanged]; });
    }
  [(TRSlotList *)spec[@"slots"] bindTo: context observe: observe];
  if ([v isKindOfClass: [TRNavStack class]])
    {
      [(TRNavStack *)v tr_bindTo: context path: spec[@"bind-path"] observe: observe];
      if (observe && spec[@"bind-path"])
        TRObserve(v, context, spec[@"bind-path"], ^(NSView *view) { [(TRNavStack *)view tr_modelChanged]; });
    }
  if (spec[@"bind-value"])
    {
      TRBindValue(v, spec, context, observe);
      if (spec[@"bind-hidden"] == nil) return;
    }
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
      if (spec[@"bind-expanded"] && observe && [v isKindOfClass: [TROutlineView class]])
        TRBindExpanded((TROutlineView *)v, spec[@"bind-expanded"], context);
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
      TRBindScroll(v, spec, context, observe);   /* with its rows' keys */
      return;
    }
  TRBindScroll(v, spec, context, observe);
  if (spec[@"bind-expanded"])
    {
      NSString *path = spec[@"bind-expanded"];
      TRFoldBind(v, context, path);
      if (observe) TRObserve(v, context, path, ^(NSView *view) { TRFoldModelChanged(view); });
    }
  NSString *bind = spec[@"bind"], *format = spec[@"format"];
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
  if (spec[@"bind-hidden"])
    TRBindFlag(v, context, spec[@"bind-hidden"], NO, observe, ^(NSView *view, BOOL on) { TRSetHidden(view, on); });
}

void TRBindingActivate(NSArray *views, id context, TRElementRegistry *registry, id owner, BOOL observe)
{
  if (context == nil) return;
  TRRegionUpdateBegin();
  @try
    {
      for (NSView *v in views)
        {
          NSDictionary *spec = objc_getAssociatedObject(v, &kTRBindingSpecKey);
          if (spec) TRApplySpec(v, spec, context, registry, observe, owner);
        }
    }
  @finally { TRRegionUpdateEnd(); }
}

static void TRApplyOnceIn(NSView *root, id context, TRElementRegistry *registry)
{
  NSDictionary *spec = objc_getAssociatedObject(root, &kTRBindingSpecKey);
  /* A component's bindings are to its props, states and provided object:
     they were given an item's values of the same name. Its slots' content
     is the row's. */
  if (spec && spec[@"component"] == nil) TRApplySpec(root, spec, context, registry, NO, nil);
  [TRStateOfUse(root) tr_startFor: context];
  /* What an <if> or <each> built has been bound by it. */
  NSArray *built = [TRBindingSlots(root) builtViews];
  for (NSView *c in [[root subviews] copy])
    if (built == nil || [built indexOfObjectIdenticalTo: c] == NSNotFound) TRApplyOnceIn(c, context, registry);
  if ([root isKindOfClass: [NSScrollView class]] && [(NSScrollView *)root documentView])
    TRApplyOnceIn([(NSScrollView *)root documentView], context, registry);
}

/* A row filled for an item: styled once, whatever changed in it. */
void TRBindingApplyOnce(NSView *root, id context, TRElementRegistry *registry)
{
  TRRegionUpdateBegin();
  @try { TRApplyOnceIn(root, context, registry); }
  @finally { TRRegionUpdateEnd(); }
}
