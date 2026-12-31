/* TRNavStack.m - see TRNavStack.h.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRNavStack+Internal.h"
#import "TRBinding.h"
#import "TRFocus.h"
#import "TRIcon.h"
#import "TRRoles.h"
#import "TRTransition+Internal.h"
#import "TRMarkup+Internal.h"

/* TRLoader.m */
id TRWithLoadOptions(TRLoadOptions *options, id (^block)(void));
NSArray *TRLendAround(NSView *view, TRMarkupDocument *doc);
void TRReturnAll(NSArray *lent, TRMarkupDocument *doc);
void TRClearOutlet(id owner, NSView *view);
TRLoadOptions *TRCurrentLoadOptions(void);
BOOL TRLoadBindsOutlets(TRLoadOptions *options);
NSTimeInterval TRMotionTime(NSString *token, NSTimeInterval fallback);
@interface TRLoader (TRNavPages)
+ (NSView *)tr_addChild:(TRMarkupElement *)c toBox:(TRBoxView *)box
               document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error;
@end

@interface TRNavPage : NSObject
{
@public
  TRMarkupElement *element;
  id item;                   /* nil for the root */
  TRMarkupElement *built;    /* its own copy of the element, which its classes are on */
  NSView *view;              /* once it's been shown */
  NSArray *bound;            /* its views with bindings; the root's are the load's */
  id titleWatch;
  __weak NSView *focus;      /* what had the keyboard when it was covered */
}
@end
@implementation TRNavPage
@end

/* The view with the keyboard (a field, not its editor), if it's in here. */
static NSView *TRFocusIn(NSView *view)
{
  id fr = [[view window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isFieldEditor]) fr = [(NSText *)fr delegate];
  return [fr isKindOfClass: [NSView class]] && [(NSView *)fr isDescendantOf: view] ? fr : nil;
}

static void TRClearOutletsUnder(id owner, NSView *v)
{
  TRClearOutlet(owner, v);
  for (NSView *s in [v subviews]) TRClearOutletsUnder(owner, s);
}

@implementation TRNavStack
{
  TRMarkupElement *_element;
  TRMarkupDocument *_doc;
  TRLoadOptions *_options;
  __weak id _owner;
  __weak id _context;
  NSString *_bindPath;
  BOOL _observes, _bound, _pending;
  NSArray *_path;
  NSMutableArray<TRNavPage *> *_pages;   /* the root first */
  TRNavPage *_shown;
  TRBoxView *_bar, *_stage;
  NSTextField *_title;
  NSButton *_back;
  TRSlide *_slide;
}

+ (TRNavStack *)tr_stackFor:(TRMarkupElement *)element document:(TRMarkupDocument *)doc owner:(id)owner error:(NSError **)error
{
  TRNavStack *s = [self boxWithStyle: @"flex-direction: column; flex: 1; min-height: 0; min-width: 0"];
  s->_element = element;
  s->_doc = doc;
  s->_owner = owner;
  s->_options = TRCurrentLoadOptions();
  if (![[element.attributes[@"bar"] lowercaseString] isEqualToString: @"no"]) [s tr_makeBar];
  /* Pages share one cell (their grid-area), so that two can be laid out
     for a slide. */
  s->_stage = [TRBoxView boxWithStyle: @"display: grid; grid-template-columns: minmax(0, 1fr); grid-template-rows: minmax(0, 1fr)"];
  [s addSubview: s->_stage style: @"flex: 1; min-height: 0"];
  TRNavPage *root = [TRNavPage new];
  root->element = element.children[0];
  root->view = [TRLoader tr_addChild: root->element toBox: s->_stage document: doc owner: owner error: error];
  if (root->view == nil) return nil;
  s->_pages = [NSMutableArray arrayWithObject: root];
  s->_shown = root;
  [s tr_showBar];
  return s;
}

- (void)tr_makeBar
{
  /* The button in the middle of a third, the title in the middle. */
  _bar = [TRBoxView boxWithStyle: [@"display: grid; grid-template-columns: minmax(0, 1fr) minmax(0, auto) minmax(0, 1fr);"
    @" align-items: center; gap: 8px; padding: 6px 8px; min-height: 40px; " stringByAppendingString: TRKindCSS(@"nav-stack", @"bar") ?: @""]];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<row style=\"min-width: 0\"><button id=\"tr-nav-back\" kind=\"secondary\" icon=\"chevron-left\">Back</button></row>" name: @"nav-stack" error: NULL];
  TRBoxView *lead = [TRLoader loadDocument: d owner: nil options: nil error: NULL];
  _back = (NSButton *)[TRLoader viewWithIdentifier: @"tr-nav-back" inView: lead];
  [_back setTarget: self];
  [_back setAction: @selector(tr_back:)];
  TRStyleHeaderButton(_back, @"secondary", NO, (TRBoxView *)[_back superview], d, d.root.children[0]);
  _title = [[NSTextField alloc] initWithFrame: NSZeroRect];
  [_title setEditable: NO]; [_title setSelectable: NO]; [_title setBordered: NO]; [_title setBezeled: NO]; [_title setDrawsBackground: NO];
  [[_title cell] setLineBreakMode: NSLineBreakByTruncatingTail];
  [_title setFont: [NSFont boldSystemFontOfSize: 0]];
  [_bar addSubview: lead style: @"grid-column: 1; min-width: 0"];
  [_bar addSubview: _title style: [@"grid-column: 2; min-width: 0; " stringByAppendingString: TRKindCSS(@"nav-stack", @"title") ?: @""]];
  [self addSubview: _bar style: @"flex-shrink: 0"];
}

/* ---- What shows ---- */

- (NSString *)pageName { return _shown->element.attributes[@"name"]; }
- (NSView *)pageView { return _shown->view; }
- (NSString *)pageTitle { return [self tr_titleOf: _shown]; }
- (NSButton *)backButton { return _back; }

/* What a page's bindings read: its item, or for the root and for a page
   that a string names, what the stack's do. */
- (id)tr_contextOf:(TRNavPage *)p
{
  return p->item == nil || [p->item isKindOfClass: [NSString class]] ? _context : p->item;
}

- (NSString *)tr_titleOf:(TRNavPage *)p
{
  NSString *path = p->element.attributes[@"bind-title"];
  id t = path ? TRBindingValue([self tr_contextOf: p], path) : p->element.attributes[@"title"];
  return t == nil || t == [NSNull null] ? @"" : [t description];
}

- (void)tr_watchTitleOf:(TRNavPage *)p
{
  NSString *path = p->element.attributes[@"bind-title"];
  __weak TRNavStack *weakSelf = self;
  p->titleWatch = path && _observes
    ? TRBindingWatch(self, [self tr_contextOf: p], path, ^(NSView *v) { (void)v; [weakSelf tr_showBar]; }) : nil;
}

- (void)tr_showBar
{
  if (_bar == nil) return;
  NSString *title = [self tr_titleOf: [_pages lastObject]];
  BOOL root = [_pages count] < 2;
  [_title setStringValue: title];
  [_bar invalidateSubview: _title];
  [self setHidden: root && [title length] == 0 forSubview: _bar];
  TRBoxView *lead = (TRBoxView *)[_back superview];
  [lead setHidden: root forSubview: _back];
  if (root) return;
  NSString *before = [self tr_titleOf: _pages[[_pages count] - 2]];
  if ([before length] == 0) before = @"Back";
  [_back setTitle: before];
  if ([_back imagePosition] == NSImageOnly) _back.tr_toolTip = before;
  [lead invalidateSubview: _back];
}

/* ---- The path ---- */

- (NSArray *)path { return _path ?: @[]; }

- (void)setPath:(NSArray *)path
{
  _path = [path copy];
  if (_pending) return;
  _pending = YES;
  __weak TRNavStack *weakSelf = self;
  TRBindingSoon(self, TRTurnRegions, ^{ [weakSelf tr_update]; });
}

- (NSArray *)tr_modelPath
{
  id v = TRBindingValue(_context, _bindPath);
  return [v isKindOfClass: [NSArray class]] ? v : @[];
}

- (void)tr_modelChanged { self.path = [self tr_modelPath]; }

- (void)tr_bindTo:(id)context path:(NSString *)path observe:(BOOL)observe
{
  _context = context;
  _bindPath = [path copy];
  _observes = observe;
  if (path) _path = [[self tr_modelPath] copy];
  [self tr_watchTitleOf: _pages[0]];
  [self tr_update];
  _bound = YES;
}

- (BOOL)tr_goTo:(NSArray *)path
{
  if (_bindPath && _context && TRBindingWrite(_context, _bindPath, path)) self.path = [self tr_modelPath];
  else self.path = path;
  return [self.path isEqual: path];
}

- (void)pushItem:(id)item { [self tr_goTo: [self.path arrayByAddingObject: item]]; }

- (BOOL)pop
{
  NSUInteger n = [self.path count];
  return n > 0 && [self tr_goTo: [self.path subarrayWithRange: NSMakeRange(0, n - 1)]];
}

- (BOOL)popToRoot { return [self.path count] > 0 && [self tr_goTo: @[]]; }

- (void)tr_back:(id)sender { (void)sender; [self pop]; }

/* ---- Pages ---- */

- (TRMarkupElement *)tr_pageFor:(id)item
{
  NSString *key = _element.attributes[@"page"];
  id name = [item isKindOfClass: [NSString class]] ? item : key ? TRBindingValue(item, key) : nil;
  for (TRMarkupElement *e in _element.children)
    if ([e.attributes[@"name"] isEqual: name]) return e;
  NSLog(@"Trellis: <nav-stack>: no <nav-page name=\"%@\">; what's after it in the path isn't shown", name);
  return nil;
}

- (void)tr_build:(TRNavPage *)p
{
  __block NSError *err = nil;
  id owner = _owner, context = [self tr_contextOf: p];
  NSMutableArray *outer = TRBindingBeginLoad();
  NSArray *lent = TRLendAround(_stage, _doc);
  p->built = [_doc tr_copyForPage: p->element];
  @try
    {
      p->view = TRWithLoadOptions(_options, ^id {
        NSError *e1 = nil;
        NSView *v = [TRLoader tr_addChild: p->built toBox: self->_stage document: self->_doc owner: owner error: &e1];
        err = e1;
        return v;
      });
    }
  @finally
    {
      TRReturnAll(lent, _doc);
      p->bound = TRBindingEndLoad(outer);
    }
  if (p->view == nil)
    {
      NSLog(@"Trellis: <nav-page name=\"%@\">: %@", p->element.attributes[@"name"], [err localizedDescription]);
      p->view = [TRBoxView boxWithStyle: @""];
      [_stage addSubview: p->view style: @"grid-area: 1 / 1"];
      p->bound = nil;
    }
  TRBindingDidMove(p->view);   /* the stack may be bind-enabled= off */
  if (context != nil) TRBindingActivate(p->bound, context, _options.registry, owner, _observes);
}

/* A page that's left for good. */
- (void)tr_drop:(TRNavPage *)p
{
  NSView *v = p->view;
  p->titleWatch = nil;
  if (v == nil) return;
  if (TRFocusIn(v)) [[self window] makeFirstResponder: nil];
  TRBindingWillMove(v);
  TRBindingForget(p->bound);
  [v removeFromSuperview];
  id owner = _owner;
  if (owner != nil && TRLoadBindsOutlets(_options)) TRClearOutletsUnder(owner, v);
  if (p->built) [_doc tr_forgetCopy: p->built];
  p->built = nil;
  p->view = nil;
  p->bound = nil;
}

- (void)tr_update
{
  _pending = NO;
  /* A change during a slide starts from where that one was going. */
  TRSlide *running = _slide;
  _slide = nil;
  [running finish];
  NSMutableArray *want = [NSMutableArray array];
  for (id item in self.path)
    {
      TRMarkupElement *e = [self tr_pageFor: item];
      if (e == nil) break;
      [want addObject: @[ item, e ]];
    }
  NSUInteger same = 0, before = [_pages count];
  while (same < [want count] && same + 1 < before && [_pages[same + 1]->item isEqual: want[same][0]]
         && _pages[same + 1]->element == want[same][1]) same++;
  NSArray *gone = [_pages subarrayWithRange: NSMakeRange(same + 1, before - same - 1)];
  [_pages removeObjectsInArray: gone];
  for (NSUInteger i = same; i < [want count]; i++)
    {
      TRNavPage *p = [TRNavPage new];
      p->item = want[i][0];
      p->element = want[i][1];
      [self tr_watchTitleOf: p];
      [_pages addObject: p];
    }
  TRNavPage *old = _shown, *now = [_pages lastObject];
  for (TRNavPage *p in gone) if (p != old) [self tr_drop: p];
  if (now == old) { [self tr_showBar]; return; }

  NSView *focus = TRFocusIn(self);
  if (focus && [focus isDescendantOf: old->view]) old->focus = focus;
  if (focus) [[self window] makeFirstResponder: nil];
  if (now->view == nil) [self tr_build: now];
  [_stage setHidden: NO forSubview: now->view];
  _shown = now;
  [self tr_showBar];
  BOOL left = [gone containsObject: old], slides = _bound && [self window] != nil && [[self window] isVisible];
  __weak TRNavStack *weakSelf = self;
  void (^done)(void) = ^{ [weakSelf tr_leave: old gone: left showing: now focus: focus != nil]; };
  if (!slides) { done(); return; }
  [[self rootBox] layoutTrellis];
  _slide = [TRSlide slideFromView: old->view toView: now->view forward: [_pages count] >= before
                         duration: TRMotionTime(@"--tr-motion-slow", 0.24) completion: done];
}

- (void)tr_leave:(TRNavPage *)old gone:(BOOL)gone showing:(TRNavPage *)now focus:(BOOL)focus
{
  _slide = nil;
  if (gone) [self tr_drop: old];
  else [_stage setHidden: YES forSubview: old->view];
  [_stage setHidden: NO forSubview: now->view];
  NSWindow *w = [self window];
  if (!focus || ([w firstResponder] != w && [w firstResponder] != nil)) return;
  /* Where the keyboard was in the page, or its first stop but a text,
     which would take the key that goes back. */
  NSView *to = now->focus;
  if (to == nil || ![to isDescendantOf: now->view] || [to isHiddenOrHasHiddenAncestor])
    {
      to = nil;
      for (NSView *v in TRKeyViewsIn(now->view))
        if (![v isKindOfClass: [NSText class]] && !([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable])) { to = v; break; }
    }
  if (to == nil && [_pages count] > 1 && [_back canBecomeKeyView]) to = _back;
  if (to) [w makeFirstResponder: to];
}

/* ---- Keys ---- */

/* Alt+Left, or Command+[ on macOS. A text that's being edited keeps it. */
- (BOOL)tr_isBackKey:(NSEvent *)event
{
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                    | NSEventModifierFlagOption | NSEventModifierFlagCommand);
#ifdef GNUSTEP
  if (c != NSLeftArrowFunctionKey || m != NSEventModifierFlagOption) return NO;
#else
  if (c != '[' || m != NSEventModifierFlagCommand) return NO;
#endif
  id fr = [[self window] firstResponder];
  if ([fr isKindOfClass: [NSText class]] && [(NSText *)fr isEditable]) return NO;
  /* With the keyboard in another stack, it's that one's. */
  for (NSView *v = [fr isKindOfClass: [NSView class]] ? fr : nil; v != nil; v = [v superview])
    if ([v isKindOfClass: [TRNavStack class]]) return [v isDescendantOf: self];
  return YES;
}

- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  if ([super performKeyEquivalent: event]) return YES;
  return ![self isHidden] && [self tr_isBackKey: event] && [self pop];
}

@end
