/* TRFocus.m - which element has the keyboard: the :focus and
   :focus-within states, and bind-focus= (0.18).

   After each event a window says it updated. All that's done then is to
   compare the view with the keyboard to the one that had it, so typing
   styles nothing again.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRFocus.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRBinding.h"
#include <dispatch/dispatch.h>   /* base 1.32's Foundation.h doesn't */

TRMarkupElement *TRSourceElement(NSView *view);   /* TRLoader.m */

BOOL gTRFocusWatched = NO, gTRFocusWanted = NO;

@interface TRWindowFocus : NSObject
{
@public
  __weak NSView *view;
  BOOL some;                 /* a view had it, though it may be gone */
  NSUInteger tracked;        /* gTrackedCount then */
}
@end
@implementation TRWindowFocus
@end

@interface TRFocusBinding ()
{
@public
  __weak NSView *_scope;
  __weak id _context;
  NSString *_path;
  BOOL _wanted;              /* the model named an element that hasn't got it yet */
  BOOL _inside;              /* the keyboard was in the scope */
  BOOL _writing;
}
- (void)movedTo:(NSView *)view;
- (BOOL)give;
@end

static NSHashTable<NSView *> *gTracked;
static NSUInteger gTrackedCount;             /* ever: more to look at when it grows */
static NSHashTable<TRFocusBinding *> *gBindings;
static NSMapTable<NSWindow *, TRWindowFocus *> *gFocus;

@interface TRFocusObserver : NSObject
@end
static TRFocusObserver *gObserver;

/* The view with the keyboard: for a field being edited the field, not the
   window's one editor, which the fields share. */
static NSView *TRFocusView(NSWindow *w)
{
  id fr = [w firstResponder];
  if ([fr isKindOfClass: [NSTextView class]] && [(NSTextView *)fr isFieldEditor]
      && [[(NSTextView *)fr delegate] isKindOfClass: [NSView class]])
    return (NSView *)[(NSTextView *)fr delegate];
  return [fr isKindOfClass: [NSView class]] ? fr : nil;
}

static BOOL TRIsIn(NSView *view, NSView *outer) { return view != nil && outer != nil && [view isDescendantOf: outer]; }

static void TRFocusUpdate(NSWindow *w)
{
  if (w == nil) return;
  NSView *v = TRFocusView(w);
  TRWindowFocus *f = [gFocus objectForKey: w];
  BOOL moved = f == nil || f->some != (v != nil) || f->view != v;
  if (moved || f->tracked != gTrackedCount)
    {
      if (f == nil)
        {
          [gFocus setObject: f = [TRWindowFocus new] forKey: w];
#ifndef GNUSTEP
          [w addObserver: gObserver forKeyPath: @"firstResponder" options: 0 context: NULL];
#endif
        }
      f->view = v;
      f->some = v != nil;
      f->tracked = gTrackedCount;
      /* :focus is the nearest element's: a textarea's text view is inside it. */
      NSView *element = v;
      while (element != nil && TRSourceElement(element) == nil) element = [element superview];
      for (NSView *t in [gTracked allObjects])
        {
          if ([t window] != w && [t window] != nil) continue;   /* out of any: a row put by */
          TRSetBoundState(t, @"focus", t == element);
          TRSetBoundState(t, @"focus-within", TRIsIn(v, t));
        }
    }
  if (!moved && !gTRFocusWanted) return;
  NSArray *all = [gBindings allObjects];
  /* Where it came first, then where it left: with one on each field they
     write the same path. */
  if (moved)
    for (int came = 1; came >= 0; came--)
      for (TRFocusBinding *b in all)
        if ([b->_scope window] == w && TRIsIn(v, b->_scope) == came) [b movedTo: v];
  gTRFocusWanted = NO;
  for (TRFocusBinding *b in all)
    {
      if (!moved && b->_wanted && [b->_scope window] == w) [b give];
      if (b->_wanted) gTRFocusWanted = YES;
    }
}

@implementation TRFocusObserver
- (void)windowDidUpdate:(NSNotification *)note { TRFocusUpdate([note object]); }
#ifndef GNUSTEP
/* A move made by code, which no event follows. gnustep-gui's comes from
   -makeFirstResponder: (TRLoader.m). */
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)window change:(NSDictionary *)change context:(void *)context
{
  (void)path; (void)change; (void)context;
  TRFocusSoon(window);
}
#endif
@end

static void TRFocusWatch(void)
{
  if (gObserver != nil) return;
  gTRFocusWatched = YES;
  gTracked = [NSHashTable weakObjectsHashTable];
  gBindings = [NSHashTable weakObjectsHashTable];
  gFocus = [NSMapTable weakToStrongObjectsMapTable];
  gObserver = [TRFocusObserver new];
  [[NSNotificationCenter defaultCenter] addObserver: gObserver selector: @selector(windowDidUpdate:)
                                               name: NSWindowDidUpdateNotification object: nil];
}

void TRFocusTrack(NSView *view)
{
  TRFocusWatch();
  if ([gTracked containsObject: view]) return;
  [gTracked addObject: view];
  gTrackedCount++;
}

void TRUpdateFocusWithin(NSWindow *window)
{
  if (gTRFocusWatched) TRFocusUpdate(window);
}

void TRFocusSoon(NSWindow *window)
{
  static NSHashTable *windows;
  if (window == nil) return;
  if (windows == nil) windows = [NSHashTable weakObjectsHashTable];
  BOOL set = [windows count] > 0;
  [windows addObject: window];
  if (set) return;
  dispatch_async(dispatch_get_main_queue(), ^{
    NSArray *all = [windows allObjects];
    [windows removeAllObjects];
    if (gTRFocusWanted)
      {
        /* What the model asked for may be built, or shown, by a layout. */
        for (TRFocusBinding *b in [gBindings allObjects])
          {
            if (!b->_wanted) continue;
            NSView *box = b->_scope;
            for (NSView *p = box; p != nil; p = [p superview]) if ([p isKindOfClass: [TRBoxView class]]) box = p;
            if ([box isKindOfClass: [TRBoxView class]]) [(TRBoxView *)box layoutTrellisIfNeeded];
          }
      }
    for (NSWindow *w in all) TRFocusUpdate(w);
  });
}

static BOOL TRCanTake(NSView *v)
{
  return [v acceptsFirstResponder] && ![v isHiddenOrHasHiddenAncestor]
         && (![v isKindOfClass: [NSControl class]] || [(NSControl *)v isEnabled]);
}

@implementation TRFocusBinding

- (instancetype)initWithView:(NSView *)view path:(NSString *)path
{
  if ((self = [super init]) != nil)
    {
      _scope = view;
      _path = [path copy];
      TRFocusWatch();
      [gBindings addObject: self];
    }
  return self;
}

- (NSString *)value
{
  id v = TRBindingValue(_context, _path);
  return v == nil || v == [NSNull null] || [[v description] length] == 0 ? nil : [v description];
}

- (void)bindTo:(id)context
{
  _context = context;
  if ([self value] != nil) [self modelChanged];   /* nil at the start asks for nothing */
}

- (void)modelChanged
{
  if (_writing) return;
  _wanted = YES;
  gTRFocusWanted = YES;
  TRFocusSoon([_scope window]);
}

/* The id of the nearest element with one; the scope's own only when it
   has the keyboard itself. One inside a list's row says nothing: every
   row has it. */
- (NSString *)identifierFor:(NSView *)view
{
  NSString *found = nil;
  BOOL any = NO;             /* an element inside the scope */
  for (NSView *p = view; p != nil; p = [p superview])
    {
      TRMarkupElement *e = TRSourceElement(p);
      if (found == nil && [e.attributes[@"id"] length] && !(p == _scope && any)) found = e.attributes[@"id"];
      if (p == _scope) break;
      if (e != nil) any = YES;
      for (TRMarkupElement *x = e.parent; x != nil; x = x.parent)
        {
          if ([x.name isEqualToString: @"each"] || [x.name isEqualToString: @"template"]) { found = nil; break; }
          if (![x.name isEqualToString: @"if"] && ![x.name isEqualToString: @"else"]) break;
        }
    }
  return found;
}

- (void)write:(NSString *)ident
{
  _wanted = NO;
  _writing = YES;
  BOOL ok = TRBindingWrite(_context, _path, ident);
  _writing = NO;
  /* A setter may name another element, or keep the one it had. */
  NSString *now = [self value];
  if (ok && now != ident && ![now isEqualToString: ident]) [self modelChanged];
}

- (void)movedTo:(NSView *)view
{
  if (_wanted && [self give]) return;
  NSView *scope = _scope;
  BOOL was = _inside;
  _inside = TRIsIn(view, scope);
  if (!_inside && !was) return;
  NSString *now = [self value];
  NSView *named = now ? [TRLoader viewWithIdentifier: now inView: scope] : nil;
  if (_inside)
    {
      if (named != nil && TRIsIn(view, named)) return;   /* a group that still has it */
      NSString *ident = [self identifierFor: view];
      if (ident != now && ![ident isEqualToString: now]) [self write: ident];
    }
  else if (named != nil) [self write: nil];   /* else another bind-focus= has written where it went */
}

/* Gives the keyboard to what the model names; NO if that can't take it. */
- (BOOL)give
{
  NSView *scope = _scope;
  NSWindow *w = [scope window];
  if (w == nil) return NO;
  NSString *ident = [self value];
  NSView *has = TRFocusView(w);
  if (ident == nil)
    {
      _wanted = NO;
      _inside = NO;
      if (TRIsIn(has, scope)) [w makeFirstResponder: nil];
      return YES;
    }
  NSView *named = [TRLoader viewWithIdentifier: ident inView: scope], *take = nil;
  if (named == nil) return NO;
  if (!TRIsIn(has, named))
    {
      if (TRCanTake(named)) take = named;
      else for (NSView *k in TRKeyViewsIn(named)) if (TRCanTake(k)) { take = k; break; }
      if (take == nil) return NO;
    }
  _wanted = NO;
  _inside = YES;
  /* Refused, by a field with something it can't accept: the model hears
     where the keyboard still is. */
  if (take != nil && ![w makeFirstResponder: take]) [self movedTo: TRFocusView(w)];
  return YES;
}

@end
