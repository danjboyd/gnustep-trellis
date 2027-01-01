/* TRVirtualBox.m - a scroll view that builds views only for the items
   on screen (virtualized lists and grids).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRListSelection+Internal.h"
#import "TRVirtualBox+Internal.h"
#import "TRBinding.h"
#import "TRPress.h"
#import "TRTextSelection+Internal.h"
#import "TRTableView+Internal.h"
#import "TRMarkup+Internal.h"
#import "TRLayoutAction.h"
#import "TRSight.h"
#import "TREditableLabel+Internal.h"
#include "TRTrace.h"
#import "TRBoxView+Internal.h"
#import "TRStyle+Internal.h"   /* grid placement text (Trellis-internal) */
#import "TRLoader.h"
#import "TRViewMeasure.h"
#import "TRScrollMirror+Internal.h"
#import "TRBinding.h"
#import "TRStyle.h"
#import <objc/runtime.h>
#include <dispatch/dispatch.h>   /* gnustep-base 1.32 no longer includes it */

/* The document view: flipped, so offsets read top-down as in the engine. */
void TRTemplateForView(NSView *view, TRMarkupElement * __strong *t, TRMarkupDocument * __strong *doc);   /* TRLoader.m */

@interface TRVirtualDocView : NSView
@end
@implementation TRVirtualDocView
- (BOOL)isFlipped { return YES; }
@end

/* Zero-size views at both ends of the box's part of the key-view loop.
   When focus lands on one, the box scrolls the next item in and moves
   focus there (or past the box at the ends). */
@interface TRVirtualSentinel : NSView
{
@public
  __weak TRVirtualBox *box;
  BOOL tail;
  NSSelectionDirection direction;
}
@end

@interface TRVirtualBox ()
- (void)sentinel:(TRVirtualSentinel *)s arrivedBackward:(BOOL)backward;
- (BOOL)sentinelsActive;
@end

@implementation TRVirtualSentinel
- (BOOL)acceptsFirstResponder { return [box sentinelsActive]; }
- (BOOL)canBecomeKeyView { return ![self isHiddenOrHasHiddenAncestor] && [box sentinelsActive]; }
/* Which way focus came: Cocoa knows while making the sentinel first
   responder; GNUstep only around the -selectText: that follows. */
- (BOOL)becomeFirstResponder
{
  direction = [[self window] keyViewSelectionDirection];
  /* Move focus on from the run loop, not from inside -makeFirstResponder:
     (GNUstep records the sentinel as first responder only after this
     returns; Cocoa already has, but nesting focus changes is unsafe). */
  [self performSelector: @selector(forward) withObject: nil afterDelay: 0];
  return YES;
}
- (void)selectText:(id)sender
{
  NSSelectionDirection d = [[self window] keyViewSelectionDirection];
  if (d != NSDirectSelection) direction = d;
}
- (void)forward
{
  if ([[self window] firstResponder] != self || direction == NSDirectSelection) return;
  [box sentinel: self arrivedBackward: direction == NSSelectingPrevious];
}
@end

BOOL TRFlag(NSString *v, NSString *name, BOOL *on);   /* TRLoader.m */

/* How an item view is made. */
@interface TRVirtualKind : NSObject
{
@public
  TRMarkupElement *element;
  TRMarkupDocument *document;
  NSView *(^factory)(void);
  BOOL spansRow, sticky;
  signed char listRow;     /* selection=: 1 a <list-row>, -1 not, 0 not looked yet */
  NSArray *rowTests;       /* the bind-enabled= on and around that row; nil: not looked yet */
  BOOL rowOff;             /* a disabled= on or around it */
  NSMutableArray<NSView *> *pool;
}
@end
@implementation TRVirtualKind
@end

/* What counts as at the end, as in a TRScrollBox. */
static const CGFloat TRNearEnd = 24;
/* _waitingIndex for a -scrollToEnd. */
enum { TRWaitingForEnd = -1 };

@implementation TRVirtualBox
{
#ifndef GNUSTEP
  BOOL _wheelAway;              /* the swipe under way is the page's */
#endif
  BOOL _inSetFrame;             /* -setFrame: running (Cocoa calls -setFrameSize: from it) */
  int _widthPasses;             /* nested updates after the scroller came or went */
#ifdef GNUSTEP
  /* -autohidesScrollers, which Trellis does itself, and whether the
     size, the count or a height changed since it last decided. */
  BOOL _autohide, _autohideDirty;
#endif
  /* -performBatchUpdates: nesting, and the one anchored update it owes. */
  NSInteger _batchDepth;
  BOOL _batchChanged, _batchUse;
  TRVirtualAnchor _batchAnchor;
  TRVirtualMode _mode;
  /* Section headers (0.19): the items that are ones, and the one at the
     top of what shows, which stays built and is moved as it scrolls. */
  BOOL _hasSticky, _headersDirty;
  NSIndexSet *_headers;
  NSInteger _stuck;          /* or NSNotFound */
  __weak NSView *_stuckView;
  NSString *_role;           /* for accessibility, if not list or grid */
  TRVirtualLayout *_layout;
  TRVirtualDocView *_doc;
  TRVirtualSentinel *_head, *_tail;
  NSMutableDictionary<NSString *, TRVirtualKind *> *_kinds;
  NSMutableDictionary<NSNumber *, NSView *> *_realized;    /* index -> view */
  NSMutableIndexSet *_measuredSincePlace;   /* items whose content was (re)measured */
  NSMapTable *_viewKinds;                                  /* view -> kind name */
  BOOL _needsReload, _updating, _hasKeyViews, _keyLoopDirty;
  NSRange _visible, _loopVisible;
  __weak NSView *_lastFocused;
  NSInteger _focusIndex;   /* the item that last held focus, or NSNotFound */
  /* Item keys (the data source's -virtualBox:keyForItemAtIndex:): index of
     each key as of the last reload, and measured heights by key at
     _keyedWidth. */
  NSMapTable *_indexByKey;    /* map tables: a key needn't be copyable */
  NSMapTable *_heightByKey;
  CGFloat _keyedWidth;
  NSUInteger _reloads;      /* TRDrag.m: a drag from a list without keys ends with them */
  NSMapTable *_keyOfView;   /* view -> its item's key when last configured */
  /* Rows are made once there's a size (-tr_canBuild); where it was
     scrolled to before that, by key when there are keys. */
  BOOL _wasInWindow, _scrollWaits;
  NSInteger _waitingIndex;
  id _waitingKey;
  TRVirtualScrollPosition _waitingPosition;
  /* Following the end, as a TRScrollBox does. */
  BOOL _follows, _following, _pinNow;   /* _pinNow: -scrollToEnd under way */
  BOOL _resizing, _leaveBe;             /* _leaveBe: a scroll near the end, not brought back to it */
  CGFloat _lastOffset;                  /* as of the last update: elsewhere now, somebody scrolled */
  /* The row under a held mouse button: kept, as the focused one is. */
  __weak NSView *_pressed;
  BOOL _pressEnding;
  BOOL _moving;             /* -moveItemAtIndex:toIndex: running */
  NSMapTable *_itemOfView;  /* without keys: view -> its item, likewise */
}

- (instancetype)initWithMode:(TRVirtualMode)mode
{
  /* No size until it's given one, so no rows are made for a guess. */
  if ((self = [super initWithFrame: NSZeroRect]) != nil)
    {
      _mode = mode;
      _layout = [[TRVirtualLayout alloc] initWithMode: mode];
      _overscan = 1;
      _defaultTemplate = @"item";
      _kinds = [NSMutableDictionary dictionary];
      _realized = [NSMutableDictionary dictionary];
      _measuredSincePlace = [NSMutableIndexSet indexSet];
      _viewKinds = [NSMapTable weakToStrongObjectsMapTable];
      _doc = [[TRVirtualDocView alloc] initWithFrame: NSMakeRect(0, 0, 100, 100)];
      _focusIndex = NSNotFound;
      _stuck = NSNotFound;
      _head = [[TRVirtualSentinel alloc] initWithFrame: NSZeroRect];
      _head->box = self;
      _tail = [[TRVirtualSentinel alloc] initWithFrame: NSZeroRect];
      _tail->box = self;
      _tail->tail = YES;
      [_doc addSubview: _head];
      [_doc addSubview: _tail];
      [self setHasVerticalScroller: YES];
      [self setHasHorizontalScroller: NO];
      [self setBorderType: NSNoBorder];
      [self setDrawsBackground: NO];
#ifdef GNUSTEP
      TRUsePixelClipView(self);
#endif
      [self setDocumentView: _doc];
      _needsReload = YES;
      __weak TRVirtualBox *weakSelf = self;
      _layout.spansFullRow = ^BOOL (NSInteger i) {
        TRVirtualBox *s = weakSelf;
        return s ? s->_kinds[[s kindForItem: i]]->spansRow : NO;
      };
      [self updateAccessibility];
    }
  return self;
}

/* dir="rtl": the vertical scroller on the left; the clip view on whole
   device pixels (GNUstep). */
- (void)tile
{
  [super tile];
  TRMirrorScrollPartsIfRightToLeft(self);
  TRSnapClipViewToDevicePixels(self);
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [self initWithMode: TRVirtualModeList]) != nil)
    [self setFrame: frame];
  return self;
}

- (void)dealloc
{
  [NSObject cancelPreviousPerformRequestsWithTarget: _head];
  [NSObject cancelPreviousPerformRequestsWithTarget: _tail];
  _head->box = nil;
  _tail->box = nil;
}

- (TRVirtualMode)mode { return _mode; }
- (TRVirtualLayout *)virtualLayout { return _layout; }

- (BOOL)setContainerDeclarations:(NSString *)declarations error:(NSError **)error
{
  if (![_layout setContainerDeclarations: declarations error: error]) return NO;
  [self updateVirtualContent];
  return YES;
}

/* ---- Which way it runs ---- */

- (CGFloat)tr_offset
{
  NSPoint p = [[self contentView] bounds].origin;
  return _scrollsHorizontally ? p.x : p.y;
}
- (NSPoint)tr_pointAt:(CGFloat)offset { return _scrollsHorizontally ? NSMakePoint(offset, 0) : NSMakePoint(0, offset); }
- (CGFloat)tr_along:(NSSize)s { return _scrollsHorizontally ? s.width : s.height; }
- (CGFloat)tr_across:(NSSize)s { return _scrollsHorizontally ? s.height : s.width; }
- (CGFloat)tr_startOf:(NSRect)r { return _scrollsHorizontally ? NSMinX(r) : NSMinY(r); }
- (CGFloat)tr_endOf:(NSRect)r { return _scrollsHorizontally ? NSMaxX(r) : NSMaxY(r); }
- (void)tr_sizeContent:(NSSize)shown
{
  CGFloat l = _layout.contentHeight;
  [_doc setFrameSize: _scrollsHorizontally ? NSMakeSize(MAX(l, shown.width), shown.height) : NSMakeSize(shown.width, MAX(l, shown.height))];
}
- (BOOL)tr_hasScroller { return _scrollsHorizontally ? [self hasHorizontalScroller] : [self hasVerticalScroller]; }
- (void)tr_setHasScroller:(BOOL)on
{
  if (_scrollsHorizontally) [self setHasHorizontalScroller: on];
  else [self setHasVerticalScroller: on];
}

- (void)setScrollsHorizontally:(BOOL)on
{
  on = on && _mode == TRVirtualModeList;
  if (on == _scrollsHorizontally) return;
  _updating = YES;   /* the scrollers tile, and would lay it out half changed */
  BOOL had = [self tr_hasScroller];
  [self tr_setHasScroller: NO];
  _scrollsHorizontally = _layout.horizontal = on;
  [self tr_setHasScroller: had];
  [[self contentView] scrollToPoint: NSZeroPoint];
  for (NSString *k in _kinds) if (on) _kinds[k]->sticky = NO;
  if (on) _hasSticky = NO;
  [_heightByKey removeAllObjects];
#ifdef GNUSTEP
  _autohideDirty = YES;
#endif
  _updating = NO;
  [self updateVirtualContent];
}

/* text-selection="yes": the keyboard, Copy and Select All, as a box's. */
- (BOOL)acceptsFirstResponder { return (gTRTextSelecting && TRTextSelectionHasKeys(self)) || [super acceptsFirstResponder]; }
- (BOOL)canBecomeKeyView { return !(gTRTextSelecting && TRTextSelectionHasKeys(self)) && [super canBecomeKeyView]; }
- (BOOL)respondsToSelector:(SEL)s
{
  if (sel_isEqual(s, @selector(selectAll:))) return gTRTextSelecting && TRTextSelectionCanSelectAll(self);
  if (sel_isEqual(s, @selector(copy:))) return gTRTextSelections && TRTextSelectionCanCopy(self);
  return [super respondsToSelector: s];
}
- (void)selectAll:(id)sender { (void)sender; if (gTRTextSelecting) [self.tr_textSelection selectAll]; }
- (void)copy:(id)sender { (void)sender; if (gTRTextSelections && TRTextSelectionCanCopy(self)) TRTextSelectionCopy(self); }
/* Between the rows. */
- (void)mouseDown:(NSEvent *)event
{
  if (gTRTextSelecting && TRTextSelectionPress(self, event)) return;
  [super mouseDown: event];
}

- (NSView *)tr_spareViewForItem:(NSInteger)i
{
  if (![_dataSource conformsToProtocol: @protocol(TRItemSource)]) return nil;
  NSView *v = [self makeViewOfKind: [self kindForItem: i]];
  if (v == nil) return nil;
  TRRowFill outer = TRBindingFillRow(TRRowOtherItem);
  @try { [_dataSource virtualBox: self configureView: v atIndex: i]; }
  @finally { TRBindingFillRow(outer); }
  if ([v isKindOfClass: [TRBoxView class]] && !_scrollsHorizontally)
    {
      CGFloat w = [_layout widthForItem: i];
      [v setFrameSize: NSMakeSize(w, [(TRBoxView *)v heightForWidth: w])];
      [(TRBoxView *)v layoutTrellis];
    }
  return v;
}
- (void)tr_spareViewRead:(NSView *)v
{
  [_keyOfView removeObjectForKey: v];   /* it shows another item now */
  [self recycleView: v];
}

/* Nothing in an item took it. */
- (void)keyDown:(NSEvent *)event
{
  if (gTRTextSelecting && TRTextSelectionKey(self, event)) return;
  NSString *c = [event charactersIgnoringModifiers];
  NSUInteger held = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                             | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  if (!_scrollsHorizontally) { [super keyDown: event]; return; }
  CGFloat page = [self tr_along: [self contentSize]], max = MAX(0, _layout.contentHeight - page), to = [self tr_offset];
  if ([c length] != 1 || held) { [[self nextResponder] keyDown: event]; return; }
  switch ([c characterAtIndex: 0])
    {
    case NSLeftArrowFunctionKey: to -= 40; break;
    case NSRightArrowFunctionKey: to += 40; break;
    case NSPageUpFunctionKey: to -= MAX(page - 40, page / 2); break;
    case NSPageDownFunctionKey: to += MAX(page - 40, page / 2); break;
    case NSHomeFunctionKey: to = 0; break;
    case NSEndFunctionKey: [self scrollToItemAtIndex: _layout.itemCount - 1 position: TRVirtualScrollPositionBottom]; return;
    default: [[self nextResponder] keyDown: event]; return;
    }
  [[self contentView] scrollToPoint: [self tr_pointAt: MAX(0, MIN(to, max))]];
  [self reflectScrolledClipView: [self contentView]];
}

/* Up and down are for the page it's in. */
- (void)scrollWheel:(NSEvent *)event
{
  if (_scrollsHorizontally)
    {
      BOOL shift = ([event modifierFlags] & NSEventModifierFlagShift) != 0;
      BOOL away = !shift && fabs([event deltaY]) > fabs([event deltaX]);
#ifndef GNUSTEP
      /* One swipe of two fingers goes one way to its end, coasting too. */
      if ([event phase] == NSEventPhaseChanged || [event phase] == NSEventPhaseEnded || [event momentumPhase] != NSEventPhaseNone)
        away = _wheelAway;
      else _wheelAway = away;
#endif
      if (away) { [[self nextResponder] scrollWheel: event]; return; }
    }
  [super scrollWheel: event];
}

- (CGFloat)estimatedSize { return _layout.estimatedSize; }
- (void)setEstimatedSize:(CGFloat)size { _layout.estimatedSize = size; }

- (void)setDataSource:(id<TRVirtualDataSource>)ds
{
  _dataSource = ds;
  __weak TRVirtualBox *weakSelf = self;
  if ([ds respondsToSelector: @selector(virtualBox:estimatedSizeAtIndex:)])
    _layout.estimateForItem = ^TRFloat (NSInteger i) {
      TRVirtualBox *s = weakSelf;
      return s ? [s->_dataSource virtualBox: s estimatedSizeAtIndex: i] : 44;
    };
  else
    _layout.estimateForItem = nil;
  [self reloadData];
}

/* ---- Kinds ---- */

static BOOL TRSpansRow(TRMarkupElement *e, TRMarkupDocument *doc)
{
  if (e == nil) return NO;
  TRStyle *st = [TRStyle new];
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    if (m.condition == nil) [st applyDeclarations: m.declarations error: NULL];
  NSString *a = [st->_gridColumnStart stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  NSString *b = [st->_gridColumnEnd stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  return [a isEqualToString: @"1"] && [b isEqualToString: @"-1"];
}

- (TRVirtualKind *)addKind:(NSString *)name
{
  TRVirtualKind *k = _kinds[name];
  if (k == nil)
    {
      k = [TRVirtualKind new];
      k->pool = [NSMutableArray array];
      _kinds[name] = k;
    }
  for (NSView *v in k->pool) [_viewKinds removeObjectForKey: v];
  [k->pool removeAllObjects];
  return k;
}

- (void)registerTemplateElement:(TRMarkupElement *)element ofDocument:(TRMarkupDocument *)doc
{
  NSString *tid = element.attributes[@"id"];
  if (tid == nil) return;
  TRTemplateForView(self, &element, &doc);
  TRVirtualKind *k = [self addKind: tid];
  k->element = element;
  k->document = doc;
  k->factory = nil;
  k->sticky = !_scrollsHorizontally && [element.children count] == 1 && [doc tr_isSticky: element.children[0]];
  k->spansRow = [element.children count] == 1 ? k->sticky || TRSpansRow(element.children[0], doc) : NO;
  if (k->sticky) _hasSticky = YES;
  _headersDirty = YES;
  _needsReload = YES;
}

- (BOOL)registerTemplate:(NSString *)templateId ofDocument:(TRMarkupDocument *)doc error:(NSError **)error
{
  TRMarkupElement *t = doc.templates[templateId];
  if (t == nil || [t.children count] != 1)
    {
      if (error) *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorTemplate userInfo: @{
        NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: no <template id=\"%@\"> with exactly one child",
                                     doc.name, templateId]}];
      return NO;
    }
  [self registerTemplateElement: t ofDocument: doc];
  return YES;
}

- (void)registerViewFactory:(NSView *(^)(void))factory forKind:(NSString *)kind
{
  TRVirtualKind *k = [self addKind: kind];
  k->element = nil;
  k->document = nil;
  k->factory = [factory copy];
  k->spansRow = NO;
  _needsReload = YES;
}

- (NSString *)kindForItem:(NSInteger)i
{
  NSString *k = nil;
  if ([_dataSource respondsToSelector: @selector(virtualBox:templateForItemAtIndex:)])
    k = [_dataSource virtualBox: self templateForItemAtIndex: i];
  if (k == nil || _kinds[k] == nil) k = _defaultTemplate;
  if (_kinds[k] == nil && [_kinds count] == 1) k = [[_kinds allKeys] firstObject];
  return k;
}

/* selection= (0.23): whether the item is a <list-row>, built or not. */
- (BOOL)tr_itemHasListRow:(NSInteger)i
{
  if (i < 0 || i >= _layout.itemCount) return NO;
  NSString *name = [self kindForItem: i];
  TRVirtualKind *k = name ? _kinds[name] : nil;
  if (k == nil) return NO;
  if (k->listRow == 0) k->listRow = k->element == nil || TRHoldsListRow(k->element) ? 1 : -1;
  return k->listRow > 0;
}

/* Whether its row can be selected, built or not: what the data source
   says, else the template's disabled= and bind-enabled= for the item. */
- (BOOL)tr_canSelectItem:(NSInteger)i
{
  id<TRVirtualDataSource> ds = _dataSource;
  if ([ds respondsToSelector: @selector(virtualBox:canSelectItemAtIndex:)]) return [ds virtualBox: self canSelectItemAtIndex: i];
  NSString *name = [self kindForItem: i];
  TRVirtualKind *k = name ? _kinds[name] : nil;
  if (k == nil || k->element == nil) return YES;
  if (k->rowTests == nil)
    {
      NSMutableArray *tests = [NSMutableArray array];
      for (TRMarkupElement *e = TRFirstListRow(k->element); e != nil; e = e == k->element ? nil : e.parent)
        {
          BOOL off = NO;
          if (e.attributes[@"disabled"] && TRFlag(e.attributes[@"disabled"], @"disabled", &off) && off) k->rowOff = YES;
          id t = e.attributes[@"bind-enabled"] ? [e tr_testForAttribute: @"bind-enabled" why: NULL] : nil;
          if (t) [tests addObject: t];
        }
      k->rowTests = tests;
    }
  if (k->rowOff) return NO;
  if ([k->rowTests count] == 0 || ![ds respondsToSelector: @selector(tr_itemAtIndex:)]) return YES;
  id item = [(id<TRItemSource>)ds tr_itemAtIndex: i];
  for (id t in k->rowTests) if (!TRBindingTestNow(t, item)) return NO;
  return YES;
}

- (NSView *)makeViewOfKind:(NSString *)name
{
  TRVirtualKind *k = _kinds[name];
  if (k == nil) return nil;
  if ([k->pool count])
    {
      NSView *v = [k->pool lastObject];
      [k->pool removeLastObject];
      return v;
    }
  NSView *v = nil;
  if (k->factory) v = k->factory();
  else if (k->element)
    {
      NSError *err = nil;
      v = [TRLoader instantiateTemplateElement: k->element ofDocument: k->document error: &err];
      if (v == nil) NSLog(@"TRVirtualBox: template '%@': %@", name, [err localizedDescription]);
    }
  if (v == nil) return nil;
  /* Item boxes are roots of their own, inside the window's loop. */
  if ([v isKindOfClass: [TRBoxView class]]) [(TRBoxView *)v setManagesKeyViewLoop: NO];
  [_viewKinds setObject: name forKey: v];
  return v;
}

/* ---- Changes ---- */

- (void)syncCount
{
  NSInteger n = _dataSource ? [_dataSource numberOfItemsInVirtualBox: self] : 0;
  _layout.itemCount = MAX(n, 0);
  _needsReload = NO;
  _headersDirty = YES;
#ifdef GNUSTEP
  _autohideDirty = YES;
#endif
}

- (void)recycleView:(NSView *)v
{
  _keyLoopDirty = YES;
  [_itemOfView removeObjectForKey: v];
  NSString *name = [_viewKinds objectForKey: v];
  TRVirtualKind *k = name ? _kinds[name] : nil;
  [v removeFromSuperview];
  /* The pool holds at most as many as are on screen, plus a margin. */
  if (k && [k->pool count] < [_realized count] + 8) [k->pool addObject: v];
  else [_viewKinds removeObjectForKey: v];
}

- (void)tr_dropSpareViews
{
  for (NSString *k in _kinds)
    {
      TRVirtualKind *kind = _kinds[k];
      for (NSView *v in kind->pool) [_viewKinds removeObjectForKey: v];
      [kind->pool removeAllObjects];
    }
}

- (void)tr_configure:(NSView *)v atIndex:(NSInteger)i
{
  /* For another item its looks are there at once; for the same one (by
     its key) a transition runs. */
  BOOL sameKey = [self hasKeys] && [[_keyOfView objectForKey: v] isEqual: [self keyAt: i]];
  id had = [_itemOfView objectForKey: v];
  if ([v isKindOfClass: [TRBoxView class]] && !sameKey)
    {
      [(TRBoxView *)v tr_jumpNextTransitions];
      if (gTRPresses) TRSwipeCloseIn(v);
    }
  TRRowFill outer = TRBindingFillRow(sameKey || (had != nil && had == [(id<TRItemSource>)_dataSource tr_itemAtIndex: i]) ? TRRowSameItem : TRRowOtherItem);
  @try { [_dataSource virtualBox: self configureView: v atIndex: i]; }
  @finally { TRBindingFillRow(outer); }
  if (gTRListSelections) TRListSelectionStyleItem(self, v, i);
  if ([self hasKeys])
    {
      if (_keyOfView == nil) _keyOfView = [NSMapTable weakToStrongObjectsMapTable];
      id k = [self keyAt: i];
      if (k != nil) [_keyOfView setObject: k forKey: v]; else [_keyOfView removeObjectForKey: v];
    }
  else if ([_dataSource conformsToProtocol: @protocol(TRItemSource)])
    {
      if (_itemOfView == nil) _itemOfView = [NSMapTable weakToStrongObjectsMapTable];
      id item = [(id<TRItemSource>)_dataSource tr_itemAtIndex: i];
      if (item != nil) [_itemOfView setObject: item forKey: v]; else [_itemOfView removeObjectForKey: v];
    }
}

/* The row whose text is being edited. */
- (NSView *)tr_editedItemView
{
  NSResponder *r = [[self window] firstResponder];
  return [r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor] ? [self focusedItemView] : nil;
}

/* The row's item has gone: what was typed there is for no other, so the
   edit ends with nothing sent. A <table> has the keyboard then. */
- (void)tr_dropEditIn:(NSView *)row
{
  if (row == nil || [row window] != [self window] || !TRDropEditIn(row)) return;
  NSView *list = [self acceptsFirstResponder] ? self : [self superview];
  [[self window] makeFirstResponder: [list acceptsFirstResponder] ? list : nil];
}

- (BOOL)hasKeys
{
  return [_dataSource respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)];
}

- (id)keyAt:(NSInteger)i
{
  return [_dataSource virtualBox: self keyForItemAtIndex: i];
}

- (NSInteger)indexOfItemWithKey:(id)key
{
  if (key == nil || ![self hasKeys]) return NSNotFound;
  if (_indexByKey == nil) [self rebuildKeyIndex];
  NSNumber *n = [_indexByKey objectForKey: key];
  NSInteger i = n ? [n integerValue] : NSNotFound;
  /* Inserts and removes since the reload shift indexes: check it. */
  if (i != NSNotFound && (i >= _layout.itemCount || ![[self keyAt: i] isEqual: key]))
    {
      [self rebuildKeyIndex];
      n = [_indexByKey objectForKey: key];
      i = n ? [n integerValue] : NSNotFound;
    }
  return i;
}

- (void)rebuildKeyIndex
{
  _indexByKey = [NSMapTable strongToStrongObjectsMapTable];
  for (NSInteger i = 0; i < _layout.itemCount; i++)
    {
      id k = [self keyAt: i];
      if (k != nil && [_indexByKey objectForKey: k] == nil) [_indexByKey setObject: @(i) forKey: k];
    }
}

/* -reloadData with keys: views, focus, the scroll anchor and measured
   heights follow their item to its new index. */
- (void)reloadKeyed
{
  if (_needsReload) [self syncCount];
  CGFloat offset = [self tr_offset];
  BOOL atTop = offset <= 0.5 && !_keepsPlaceAtTop;
  TRVirtualAnchor a = atTop ? (TRVirtualAnchor){ NSNotFound, 0 } : [_layout anchorForOffset: offset];
  /* The data has already changed: an item's old key is the one its view
     was configured with, not what the data source says now. */
  NSView *anchorView = a.item != NSNotFound ? _realized[@(a.item)] : nil;
  id anchorKey = anchorView ? [_keyOfView objectForKey: anchorView] : nil;
  NSView *focused = [self focusedItemView];
  NSMapTable *viewByKey = [NSMapTable strongToStrongObjectsMapTable];
  for (NSNumber *i in [_realized allKeys])
    {
      id k = [_keyOfView objectForKey: _realized[i]];
      if (k != nil && [viewByKey objectForKey: k] == nil) [viewByKey setObject: _realized[i] forKey: k];
      else [self recycleView: _realized[i]];
    }
  [_realized removeAllObjects];
  [_layout forgetMeasuredHeights];
  [self syncCount];
  NSMapTable *before = _indexByKey;
  [self rebuildKeyIndex];
  if (gTRTextSelecting) TRTextSelectionReloaded(self, before);
  _focusIndex = NSNotFound;
  BOOL sameWidth = fabs(_keyedWidth - [self tr_across: [self contentSize]]) < 0.5;
  NSMutableArray *kept = [NSMutableArray array];
  for (id k in viewByKey)
    {
      NSNumber *n = [_indexByKey objectForKey: k];
      NSView *v = [viewByKey objectForKey: k];
      if (n == nil) { [self tr_dropEditIn: v]; if (v == focused) [[self window] makeFirstResponder: self]; [self recycleView: v]; continue; }
      NSInteger i = [n integerValue];
      _realized[n] = v;
      [kept addObject: n];
      if (v == focused) _focusIndex = i;
    }
  if (sameWidth)
    for (id k in _heightByKey)
      {
        NSNumber *n = [_indexByKey objectForKey: k];
        if (n != nil) [_layout setMeasuredHeight: [[_heightByKey objectForKey: k] doubleValue] forItem: [n integerValue]];
      }
  /* Kept views show their item's current content: configure and measure. */
  for (NSNumber *n in kept)
    {
      NSView *v = _realized[n];
      [self tr_configure: v atIndex: [n integerValue]];
      [self measureView: v atIndex: [n integerValue]];
    }
  _keyLoopDirty = YES;
  NSNumber *an = anchorKey ? [_indexByKey objectForKey: anchorKey] : nil;
  if (an != nil) a.item = [an integerValue];
  [self updateWithAnchor: a use: an != nil];
}

- (NSUInteger)tr_reloads { return _reloads; }

- (void)reloadData
{
  _reloads++;
  if ([self hasKeys] && _batchDepth == 0 && !_updating)
    {
      gTRListUpdates++;
      @try { [self reloadKeyed]; }
      @finally { gTRListUpdates--; }
      [self updateAccessibility];
      return;
    }
  _indexByKey = nil;
  if (gTRTextSelecting) TRTextSelectionReloaded(self, nil);
  /* A row whose text is being edited goes where its item went. */
  NSView *edited = _itemOfView ? [self tr_editedItemView] : nil;
  id item = edited ? [_itemOfView objectForKey: edited] : nil;
  NSInteger to = NSNotFound;
  if (item != nil && [_dataSource conformsToProtocol: @protocol(TRItemSource)])
    to = [(id<TRItemSource>)_dataSource tr_indexOfItem: item];
  if (to == NSNotFound) { [self tr_dropEditIn: edited]; edited = nil; }
  [self withAnchor: ^{
    for (NSNumber *i in [_realized allKeys]) if (_realized[i] != edited) [self recycleView: _realized[i]];
    [_realized removeAllObjects];
    [_layout forgetMeasuredHeights];
    [self syncCount];
    if (edited != nil)
      {
        _realized[@(to)] = edited;
        _focusIndex = to;
        [self tr_configure: edited atIndex: to];
        [self measureView: edited atIndex: to];
      }
  } keep: NO];
  [self updateAccessibility];
}

/* Runs a change to items or sizes with the scroll position anchored to
   the item at the top of the viewport (unless at the very top). */
- (void)withAnchor:(void (^)(void))change keep:(BOOL)keep
{
  [self withAnchor: change adjust: nil keep: keep];
}

- (void)withAnchor:(void (^)(void))change adjust:(TRVirtualAnchor (^)(TRVirtualAnchor))adjust keep:(BOOL)keep
{
  if (_batchDepth > 0)
    {
      /* Inside -performBatchUpdates: the anchor is taken before the first
         change and carried across the rest; the views are updated once,
         at the end. */
      if (_needsReload && keep) [self syncCount];
      if (!_batchChanged)
        {
          CGFloat offset = [self tr_offset];
          BOOL atTop = (offset <= 0.5 && !_keepsPlaceAtTop) || !keep;
          _batchAnchor = atTop ? (TRVirtualAnchor){ NSNotFound, 0 } : [_layout anchorForOffset: offset];
          _batchUse = !atTop;
          _batchChanged = YES;
        }
      if (!keep) _batchUse = NO;
      change();
      if (adjust && _batchAnchor.item != NSNotFound) _batchAnchor = adjust(_batchAnchor);
      return;
    }
  if (_needsReload && keep) [self syncCount];
  CGFloat offset = [self tr_offset];
  BOOL atTop = (offset <= 0.5 && !_keepsPlaceAtTop) || !keep;
  TRVirtualAnchor a = atTop ? (TRVirtualAnchor){ NSNotFound, 0 } : [_layout anchorForOffset: offset];
  change();
  if (adjust && a.item != NSNotFound) a = adjust(a);
  [self updateWithAnchor: a use: !atTop && a.item != NSNotFound];
}

/* The runs of an index set, in order (portable: no block enumeration). */
static NSArray<NSValue *> *TRRuns(NSIndexSet *set)
{
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i = [set firstIndex];
  while (i != NSNotFound)
    {
      NSUInteger j = i;
      while ([set containsIndex: j + 1]) j++;
      [out addObject: [NSValue valueWithRange: NSMakeRange(i, j - i + 1)]];
      i = [set indexGreaterThanIndex: j];
    }
  return out;
}

static void TRShiftRealized(NSMutableDictionary *realized, NSInteger from, NSInteger by)
{
  NSMutableDictionary *moved = [NSMutableDictionary dictionary];
  for (NSNumber *k in [realized allKeys])
    if ([k integerValue] >= from)
      {
        moved[@([k integerValue] + by)] = realized[k];
        [realized removeObjectForKey: k];
      }
  [realized addEntriesFromDictionary: moved];
}

- (void)insertItemsAtIndexes:(NSIndexSet *)indexes
{
  _headersDirty = YES;
  if (_needsReload) { [self reloadData]; return; }
  for (NSValue *run in TRRuns(indexes))
    {
    NSRange r = [run rangeValue];
    NSInteger at = (NSInteger)r.location, n = (NSInteger)r.length;
    [self withAnchor: ^{
      TRShiftRealized(_realized, at, n);
      if (_focusIndex != NSNotFound && _focusIndex >= at) _focusIndex += n;
      _keyLoopDirty = YES;
      [_layout insertItemsAtIndex: at count: n];
      if (gTRTextSelecting && !_moving) TRTextSelectionInserted(self, at, n);
    } adjust: ^TRVirtualAnchor (TRVirtualAnchor a) {
      return [_layout anchorByAdjustingAnchor: a forInsertionAtIndex: at count: n];
    } keep: YES];
    }
  [self updateAccessibility];
}

- (void)removeItemsAtIndexes:(NSIndexSet *)indexes
{
  _headersDirty = YES;
  if (_needsReload) { [self reloadData]; return; }
  for (NSValue *run in [TRRuns(indexes) reverseObjectEnumerator])
    {
    NSRange r = [run rangeValue];
    NSInteger at = (NSInteger)r.location, n = (NSInteger)r.length;
    [self withAnchor: ^{
      for (NSInteger i = at; i < at + n; i++)
        {
          NSView *v = _realized[@(i)];
          if (v) { [self recycleView: v]; [_realized removeObjectForKey: @(i)]; }
        }
      TRShiftRealized(_realized, at + n, -n);
      if (_focusIndex != NSNotFound)
        {
          if (_focusIndex >= at + n) _focusIndex -= n;
          else if (_focusIndex >= at) _focusIndex = NSNotFound;
        }
      _keyLoopDirty = YES;
      [_layout removeItemsAtIndex: at count: n];
      if (gTRTextSelecting && !_moving) TRTextSelectionRemoved(self, at, n);
    } adjust: ^TRVirtualAnchor (TRVirtualAnchor a) {
      return [_layout anchorByAdjustingAnchor: a forRemovalAtIndex: at count: n];
    } keep: YES];
    }
  [self updateAccessibility];
}

- (void)moveItemAtIndex:(NSInteger)from toIndex:(NSInteger)to
{
  if (from == to) return;
  void (^move)(void) = ^{
    [self removeItemsAtIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)from]];
    [self insertItemsAtIndexes: [NSIndexSet indexSetWithIndex: (NSUInteger)to]];
  };
  if (!gTRTextSelecting || self.tr_textSelection == nil || _needsReload) { move(); return; }
  /* In one go: the ends of a selection never see it without the row. */
  TRTextSelectionMoved(self, from, to);
  _moving = YES;
  [self performBatchUpdates: move];
  _moving = NO;
}

- (void)reloadItemsAtIndexes:(NSIndexSet *)indexes
{
  _headersDirty = YES;
  [self withAnchor: ^{
    for (NSUInteger i = [indexes firstIndex]; i != NSNotFound; i = [indexes indexGreaterThanIndex: i])
    {
      NSView *v = _realized[@(i)];
      if (v == nil) continue;
      /* A template change means a different view. */
      if (![[_viewKinds objectForKey: v] isEqualToString: [self kindForItem: (NSInteger)i]])
        {
          [self recycleView: v];
          [_realized removeObjectForKey: @(i)];
          continue;
        }
      [self tr_configure: v atIndex: (NSInteger)i];
      [self measureView: v atIndex: (NSInteger)i];
    }
  } keep: YES];
}

/* ---- Realization ---- */

- (CGFloat)measureView:(NSView *)v atIndex:(NSInteger)i
{
  CGFloat w = [_layout widthForItem: i];
  CGFloat h;
  if (_scrollsHorizontally)
    h = [v isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)v tr_widthForHeight: w]
      : TRMeasureView(v, TRSizeMake(NAN, w), TRMeasureModeUndefined, TRMeasureModeExactly).width;
  else if ([v isKindOfClass: [TRBoxView class]])
    h = [(TRBoxView *)v heightForWidth: w];
  else if ([v respondsToSelector: @selector(trellisSizeForWidth:)])
    h = [(id<TRSizeForWidth>)v trellisSizeForWidth: w].height;
  else
    h = TRMeasureView(v, TRSizeMake(w, NAN), TRMeasureModeExactly, TRMeasureModeUndefined).height;
  h = ceil(h);
  [_layout setMeasuredHeight: h forItem: i];
  if ([self hasKeys])
    {
      if (fabs(_keyedWidth - [self tr_across: [self contentSize]]) >= 0.5)
        {
          _keyedWidth = [self tr_across: [self contentSize]];
          [_heightByKey removeAllObjects];
        }
      id k = [self keyAt: i];
      if (k != nil)
        {
          if (_heightByKey == nil) _heightByKey = [NSMapTable strongToStrongObjectsMapTable];
          [_heightByKey setObject: @(h) forKey: k];
        }
    }
  [_measuredSincePlace addIndex: (NSUInteger)i];
  return h;
}

- (NSView *)focusedItemView
{
  NSResponder *r = [[self window] firstResponder];
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]
      && [[(NSText *)r delegate] isKindOfClass: [NSView class]])
    r = (NSView *)[(NSText *)r delegate];
  if (![r isKindOfClass: [NSView class]]) return nil;
  for (NSNumber *k in _realized)
    if ([(NSView *)r isDescendantOf: _realized[k]]) return _realized[k];
  return nil;
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  if ([self window] != nil && !_wasInWindow)
    {
      _wasInWindow = YES;
      if (_waitsForWindow) [self updateVirtualContent];
    }
  if (gTRSights && [self window] != nil) TRSightMoved(self);   /* nothing is in sight before that */
}

- (void)setWaitsForWindow:(BOOL)waits
{
  if (waits == _waitsForWindow) return;
  _waitsForWindow = waits;
  if (!waits) [self updateVirtualContent];
}

/* Is there room to make rows for? */
- (BOOL)tr_canBuild
{
  NSSize cs = [self contentSize];
  return cs.width > 0 && cs.height > 0 && (_wasInWindow || !_waitsForWindow);
}

/* ---- A press ----
   A row that's scrolled away under a held button is kept until the button
   is up and its event has been handled: the row is where it goes, and a
   selection dragged out of it past the edge starts there. */
- (NSView *)hitTest:(NSPoint)p
{
  NSView *v = [super hitTest: p];
  NSEvent *e = [NSApp currentEvent];
  if (v != nil && e != nil && [e window] == [self window]
      && ([e type] == NSEventTypeLeftMouseDown || [e type] == NSEventTypeRightMouseDown || [e type] == NSEventTypeOtherMouseDown))
    for (NSNumber *k in _realized)
      if ([v isDescendantOf: _realized[k]]) { _pressed = _realized[k]; break; }
  return v;
}

- (NSView *)tr_pressedItemView
{
  NSView *v = _pressed;
  if (v == nil) return nil;
  if ([NSEvent pressedMouseButtons] == 0 && !_pressEnding)
    {
      /* Up, but the row may not have had the event yet. */
      _pressEnding = YES;
      __weak TRVirtualBox *weakSelf = self;
      __weak NSView *was = v;
      dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        TRVirtualBox *s = weakSelf;
        if (s == nil) return;
        s->_pressEnding = NO;
        if (s->_pressed != was || [NSEvent pressedMouseButtons] != 0) return;
        s->_pressed = nil;
        [s updateVirtualContent];
      });
    }
  return v;
}

- (void)updateVirtualContent
{
  if (_needsReload) [self syncCount];
  [self updateWithAnchor: (TRVirtualAnchor){ NSNotFound, 0 } use: NO];
}

- (void)updateWithAnchor:(TRVirtualAnchor)anchor use:(BOOL)use
{
  if (_updating) return;
  TR_TRACE_BEGIN("VirtualUpdate", trace);
  gTRListUpdates++;
  @try { [self updateItemsWithAnchor: anchor use: use]; }
  @finally { gTRListUpdates--; }
  if (gTRTextSelections) TRTextSelectionRefresh(self);
  if (gTRScrollActions) TRScrollActionMoved(self);
  TR_TRACE_END("VirtualUpdate", trace);
}

- (void)updateItemsWithAnchor:(TRVirtualAnchor)anchor use:(BOOL)use
{
  _updating = YES;
  if (_needsReload) [self syncCount];
  if (![self tr_canBuild])
    {
      /* Rows it made before stay, except for items that are gone. */
      for (NSNumber *k in [_realized allKeys])
        if ([k integerValue] >= _layout.itemCount)
          {
            [self recycleView: _realized[k]];
            [_realized removeObjectForKey: k];
          }
      _updating = NO;
      return;
    }
  if (_scrollWaits)
    {
      _scrollWaits = NO;
      _updating = NO;
      NSInteger i = _waitingKey ? [self indexOfItemWithKey: _waitingKey] : _waitingIndex;
      _waitingKey = nil;
      if (i == TRWaitingForEnd) [self scrollToEnd];
      else [self scrollToItemAtIndex: i position: _waitingPosition];
      _updating = YES;
      use = NO;
    }
  NSSize cs = [self contentSize];
  CGFloat along = [self tr_along: cs], across = [self tr_across: cs];
  _layout.width = across;
  CGFloat offset = [self tr_offset];
  NSRange r = NSMakeRange(0, 0);
  NSInteger stuck = NSNotFound;
  BOOL pinned = _pinNow || (_following && !_leaveBe);
  for (int pass = 0; pass < (pinned ? 8 : 4); pass++)
    {
      if (pinned) offset = _layout.contentHeight - along;
      else if (use) offset = [_layout offsetForAnchor: anchor];
      offset = MAX(0, MIN(offset, _layout.contentHeight - along));
      r = [_layout itemsForViewportOffset: offset height: along overscan: _overscan];
      stuck = [self headerAtOffset: offset];
      BOOL changed = NO;
      /* The rows near what shows, and the header over them. */
      BOOL apart = stuck != NSNotFound && !NSLocationInRange((NSUInteger)stuck, r);
      for (NSUInteger n = 0; n < r.length + (apart ? 1 : 0); n++)
        {
          /* From the side that's held still: at the end, the last first. */
          NSUInteger i = n < r.length ? r.location + (pinned ? r.length - 1 - n : n) : (NSUInteger)stuck;
          NSView *v = _realized[@(i)];
          BOOL fresh = (v == nil);
          /* The rows measured so far may fill it already, where the
             guesses didn't: the next pass has the range they make. */
          if (fresh && changed && pass < 2 && n < r.length && _mode == TRVirtualModeList)
            {
              NSRect f = [self rectOfItem: (NSInteger)i];
              if (pinned ? [self tr_endOf: f] < _layout.contentHeight - along * (1 + _overscan)
                         : [self tr_startOf: f] > offset + along * (1 + _overscan))
                break;
            }
          if (fresh)
            {
              v = [self makeViewOfKind: [self kindForItem: (NSInteger)i]];
              if (v == nil) continue;
              _realized[@(i)] = v;
              _keyLoopDirty = YES;
              [self tr_configure: v atIndex: (NSInteger)i];
              /* Under the header there may be. */
              if (_hasSticky) [_doc addSubview: v positioned: NSWindowBelow relativeTo: nil];
              else [_doc addSubview: v];
              /* Container queries in an item test the box's containers. */
              if ([v isKindOfClass: [TRBoxView class]])
                ((TRBoxView *)v).node.containerQueryParent = [self queryParent];
            }
          if (fresh || ![_layout isItemMeasured: (NSInteger)i])
            {
              CGFloat old = [_layout heightForItem: (NSInteger)i];
              if ([self measureView: v atIndex: (NSInteger)i] != old) changed = YES;
            }
        }
      if (!changed) break;
#ifdef GNUSTEP
      _autohideDirty = YES;
#endif
      if (!use && !pinned)
        {
          /* Sizes above the viewport changed: keep its top item still. */
          if (offset > 0.5) { anchor = [_layout anchorForOffset: offset]; use = YES; }
        }
    }
  /* Recycle what left the range, except the focused item and one under a
     held button. */
  NSView *pressed = [self tr_pressedItemView];
  NSView *focused = [self focusedItemView];
  if (focused != _lastFocused) { _lastFocused = focused; _keyLoopDirty = YES; }
  if (focused != nil) _focusIndex = [self indexOfItemView: focused];
  for (NSNumber *k in [_realized allKeys])
    {
      NSInteger i = [k integerValue];
      if (NSLocationInRange((NSUInteger)i, r) && i < _layout.itemCount) continue;
      NSView *v = _realized[k];
      if ((v == focused || v == pressed) && i < _layout.itemCount) continue;
      if (i == stuck) continue;
      [self recycleView: v];
      [_realized removeObjectForKey: k];
    }
  /* Place. */
  [self tr_sizeContent: cs];
  for (NSNumber *k in _realized)
    {
      NSInteger i = [k integerValue];
      NSView *v = _realized[k];
      NSRect nf = [self rectOfItem: i];
      if (i == stuck) nf.origin.y = [self topOfHeader: i atOffset: offset];
      /* A box lays itself out when its size changes (-setFrame:). Lay out
         here only an item whose content was configured and measured at an
         unchanged size; one that merely scrolled by is left alone. */
      BOOL resized = !NSEqualSizes([v frame].size, nf.size);
      if (!NSEqualRects([v frame], nf)) [v setFrame: nf];
      if ([v isKindOfClass: [TRBoxView class]] && !resized
          && [_measuredSincePlace containsIndex: (NSUInteger)i])
        [(TRBoxView *)v layoutTrellis];
      if (_mode == TRVirtualModeGrid)
        {
          NSInteger col = 0, row = [_layout rowForItem: i column: &col];
          TRSetAccessibilityPosition(v, i, row, col);
        }
      else
        TRSetAccessibilityPosition(v, i, i, 0);
    }
  [_measuredSincePlace removeAllIndexes];
  [self putHeaderOnTop: stuck];
  /* Sentinels just outside the visible items. */
  _visible = [self computeVisibleRangeAt: offset height: along];
  CGFloat top = _visible.length ? [self tr_startOf: [self rectOfItem: (NSInteger)_visible.location]] : offset;
  CGFloat bottom = _visible.length ? [self tr_endOf: [self rectOfItem: (NSInteger)NSMaxRange(_visible) - 1]] : offset;
  [_head setFrame: (NSRect){ [self tr_pointAt: top], NSZeroSize }];
  [_tail setFrame: (NSRect){ [self tr_pointAt: bottom], NSZeroSize }];
  if (fabs([self tr_offset] - offset) > 0.25)
    {
      [[self contentView] scrollToPoint: [self tr_pointAt: offset]];
      [self reflectScrolledClipView: [self contentView]];
    }
  /* Placing the items can show or hide an auto-hiding vertical scroller,
     which changes the content width: lay the items out again at the new
     width (password-manager: rows stayed too wide, a horizontal scroller
     appeared and the right edge was cut). */
  [self reflectScrolledClipView: [self contentView]];
#ifdef GNUSTEP
  if (_autohide && _autohideDirty && _widthPasses < 2)
    {
      _autohideDirty = NO;
      BOOL show = [self tr_needsScroller: along];
      if (show != [self tr_hasScroller]) [self tr_setHasScroller: show];
    }
#endif
  if (fabs([self tr_across: [self contentSize]] - across) >= 0.5 && _widthPasses < 2)
    {
      _widthPasses++;
      TRVirtualAnchor a = [_layout anchorForOffset: [self tr_offset]];
      [self updateItemsWithAnchor: a use: [self tr_offset] > 0.5];
      _widthPasses--;
      return;
    }
  _updating = NO;
  _lastOffset = [self tr_offset];
  if (_keyLoopDirty || !NSEqualRanges(_visible, _loopVisible))
    {
      _loopVisible = _visible;
      _keyLoopDirty = NO;
      [self relinkKeyViews];
    }
}

- (TRNode *)queryParent
{
  NSView *sv = [self superview];
  return [sv isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)sv nodeForSubview: self] : nil;
}

- (NSRect)rectOfItem:(NSInteger)i
{
  TRRect f = [_layout frameForItem: i];
  return NSMakeRect(f.x, f.y, f.width, f.height);
}

/* ---- Section headers ---- */

- (BOOL)isHeader:(NSInteger)i
{
  if ([(id)_dataSource respondsToSelector: @selector(tr_virtualBox:isSectionAtIndex:)]
      && ![(id<TRVirtualSections>)_dataSource tr_virtualBox: self isSectionAtIndex: i])
    return NO;
  return _kinds[[self kindForItem: i]]->sticky;
}

- (void)findHeaders
{
  if (!_headersDirty) return;
  _headersDirty = NO;
  NSMutableIndexSet *set = [NSMutableIndexSet indexSet];
  if (_hasSticky)
    for (NSInteger i = 0; i < _layout.itemCount; i++) if ([self isHeader: i]) [set addIndex: (NSUInteger)i];
  _headers = set;
}

/* The section what's at the offset is in; NSNotFound above the first. */
- (NSInteger)headerAtOffset:(CGFloat)offset
{
  if (!_hasSticky) return NSNotFound;
  [self findHeaders];
  NSInteger top = [_layout anchorForOffset: offset].item;
  if (top == NSNotFound) return NSNotFound;
  NSUInteger h = [_headers indexLessThanOrEqualToIndex: (NSUInteger)top];
  return h == NSNotFound || [self rectOfItem: (NSInteger)h].origin.y > offset ? NSNotFound : (NSInteger)h;
}

/* At the top of what shows, or as far up as the next one pushes it. */
- (CGFloat)topOfHeader:(NSInteger)i atOffset:(CGFloat)offset
{
  NSUInteger next = [_headers indexGreaterThanIndex: (NSUInteger)i];
  CGFloat y = offset;
  if (next != NSNotFound) y = MIN(y, NSMinY([self rectOfItem: (NSInteger)next]) - NSHeight([self rectOfItem: i]));
  return MAX(y, NSMinY([self rectOfItem: i]));
}

/* What the header over an item covers of the top, for scrolling to it. */
- (CGFloat)headerHeightOver:(NSInteger)i
{
  if (!_hasSticky) return 0;
  [self findHeaders];
  NSUInteger h = [_headers indexLessThanOrEqualToIndex: (NSUInteger)i];
  return h == NSNotFound || (NSInteger)h == i ? 0 : NSHeight([self rectOfItem: (NSInteger)h]);
}

static NSComparisonResult TRLastOnTop(id a, id b, void *last)
{
  if (a == b) return NSOrderedSame;
  return a == (__bridge id)last ? NSOrderedDescending : b == (__bridge id)last ? NSOrderedAscending : NSOrderedSame;
}

- (void)putHeaderOnTop:(NSInteger)i
{
  if (!_hasSticky) return;
  NSView *v = i == NSNotFound ? nil : _realized[@(i)];
  if (i != _stuck || v != _stuckView) _keyLoopDirty = YES;
  _stuck = i;
  _stuckView = v;
  /* Sorted, not added again: that would take the keyboard from it. */
  if (v != nil && [[_doc subviews] lastObject] != v)
    {
      [_doc sortSubviewsUsingFunction: TRLastOnTop context: (__bridge void *)v];
      [v setNeedsDisplay: YES];
    }
}

- (NSRange)computeVisibleRangeAt:(CGFloat)offset height:(CGFloat)h
{
  NSRange r = [_layout itemsForViewportOffset: offset height: h overscan: 0];
  return r;
}

- (NSRange)visibleRange { return _visible; }

- (void)relinkKeyViews
{
  for (NSView *p = [self superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]])
      {
        [[(TRBoxView *)p rootBox] recalculateTrellisKeyViewLoop];
        return;
      }
}

- (void)performBatchUpdates:(void (NS_NOESCAPE ^)(void))updates
{
  _batchDepth++;
  updates();
  if (--_batchDepth > 0 || !_batchChanged) return;
  _batchChanged = NO;
  [self updateWithAnchor: _batchAnchor use: _batchUse && _batchAnchor.item != NSNotFound];
  [self updateAccessibility];
}

- (void)tr_setSticky:(BOOL)sticky forKind:(NSString *)name
{
  _kinds[name]->sticky = sticky;
  _hasSticky = _hasSticky || sticky;
  _headersDirty = YES;
}

- (void)tr_setCollectionRole:(NSString *)role { _role = [role copy]; [self updateAccessibility]; }

- (void)updateAccessibility
{
  if (_batchDepth > 0) return;   /* once, when the batch ends */
  if (gTRListSelections) TRListSelectionRowsChanged(self);
  TRSetAccessibilityCollection(self, _role ?: _mode == TRVirtualModeGrid ? @"grid" : @"list",
                               _layout.itemCount, _mode == TRVirtualModeGrid ? _layout.columnCount : 0);
}

/* ---- Keyboard ---- */

- (NSArray<NSView *> *)trellisKeyViewSubtrees
{
  NSMutableArray *out = [NSMutableArray array];
  [out addObject: _head];
  NSView *focused = [self focusedItemView];
  NSArray *keys = [[_realized allKeys] sortedArrayUsingSelector: @selector(compare:)];
  BOOL any = NO;
  for (NSNumber *k in keys)
    {
      NSView *v = _realized[k];
      if (!NSLocationInRange([k unsignedIntegerValue], _visible) && v != focused && [k integerValue] != _stuck) continue;
      [out addObject: v];
      any = YES;
    }
  _hasKeyViews = any && [self itemHasKeyViews];
  [out addObject: _tail];
  return out;
}

static void TRAddKeyViews(NSView *v, NSMutableArray *out)
{
  if ([v isHidden]) return;
  if ([v isKindOfClass: [TRBoxView class]])
    {
      for (TRNode *c in ((TRBoxView *)v).node.children)
        if ([c.context isKindOfClass: [NSView class]]) TRAddKeyViews(c.context, out);
      return;
    }
  if ([v canBecomeKeyView] || [v acceptsFirstResponder])
    {
      if ([v tr_tabIndex] >= 0) [out addObject: v];
      return;
    }
  for (NSView *s in [v subviews]) TRAddKeyViews(s, out);
}

- (BOOL)itemHasKeyViews
{
  for (NSNumber *k in _realized)
    {
      NSMutableArray *a = [NSMutableArray array];
      TRAddKeyViews(_realized[k], a);
      if ([a count]) return YES;
    }
  return NO;
}

/* Whether AppKit itself can move focus between the items' controls. */
- (BOOL)itemKeyViewsAreValid
{
  for (NSNumber *k in _realized)
    {
      NSMutableArray *a = [NSMutableArray array];
      TRAddKeyViews(_realized[k], a);
      for (NSView *v in a) if ([v canBecomeKeyView]) return YES;
      if ([a count]) return NO;
    }
  return NO;
}

- (BOOL)sentinelsActive
{
  return _hasKeyViews && _layout.itemCount > 0;
}

- (BOOL)focusFirstKeyViewOfItemAtIndex:(NSInteger)index
{
  return [self focusItemAtIndex: index fromEnd: NO];
}

- (BOOL)focusLastKeyViewOfItemAtIndex:(NSInteger)index
{
  return [self focusItemAtIndex: index fromEnd: YES];
}

- (BOOL)focusItemAtIndex:(NSInteger)index last:(BOOL)last
{
  return [self focusItemAtIndex: index fromEnd: last];
}

- (BOOL)focusItemAtIndex:(NSInteger)index fromEnd:(BOOL)last
{
  if (index < 0 || index >= _layout.itemCount) return NO;
  [self scrollToItemAtIndex: index position: TRVirtualScrollPositionNearest];
  NSView *v = _realized[@(index)];
  if (v == nil) return NO;
  NSMutableArray *a = [NSMutableArray array];
  TRAddKeyViews(v, a);
  if ([a count] == 0) return NO;
  BOOL ok = [[self window] makeFirstResponder: last ? [a lastObject] : a[0]];
  /* The loop follows the focused item (an off-screen one stays in it). */
  [self relinkKeyViews];
  _lastFocused = v;
  _focusIndex = index;
  return ok;
}

- (void)sentinel:(TRVirtualSentinel *)s arrivedBackward:(BOOL)backward
{
  NSWindow *w = [self window];
  NSInteger n = _layout.itemCount;
  NSInteger first = _visible.length ? (NSInteger)_visible.location : 0;
  NSInteger last = _visible.length ? (NSInteger)NSMaxRange(_visible) - 1 : -1;
  /* Leaving through an edge. When the items' controls are valid key views
     (GNUstep; Cocoa with full keyboard access), AppKit moves focus between
     them itself and reaches a sentinel only from the edge item, so step
     from the edge. When they aren't (Cocoa buttons without full keyboard
     access), every Tab lands on a sentinel straight from the focused item,
     and only Trellis moves focus, so _focusIndex is current: step from
     there, or the visible items in between would be skipped. */
  NSInteger from = _focusIndex;
  if (from != NSNotFound && from < n && _realized[@(from)] != nil && ![self itemKeyViewsAreValid])
    {
      if (!s->tail && backward) first = from;
      if (s->tail && !backward) last = from;
    }
  if (!s->tail)
    {
      if (!backward)
        {
          /* Tabbing in from before: the first visible item with key views. */
          for (NSInteger i = first; i <= last && i < n; i++)
            if ([self focusFirstKeyViewOfItemAtIndex: i]) return;
          [w selectKeyViewFollowingView: _tail];
        }
      else
        {
          for (NSInteger i = first - 1; i >= 0; i--)
            if ([self focusLastKeyViewOfItemAtIndex: i]) return;
          [w selectKeyViewPrecedingView: _head];
        }
    }
  else
    {
      if (!backward)
        {
          for (NSInteger i = last + 1; i < n; i++)
            if ([self focusFirstKeyViewOfItemAtIndex: i]) return;
          [w selectKeyViewFollowingView: _tail];
        }
      else
        {
          /* Shift-Tabbing in from after: the last visible item. */
          for (NSInteger i = last; i >= first && i >= 0; i--)
            if ([self focusLastKeyViewOfItemAtIndex: i]) return;
          [w selectKeyViewPrecedingView: _head];
        }
    }
}

/* ---- Scrolling ---- */

/* ---- Following the end ---- */

- (CGFloat)tr_distanceFromEnd
{
  return _layout.contentHeight - [self tr_offset] - [self tr_along: [self contentSize]];
}

- (void)tr_setFollowing:(BOOL)on
{
  if (on == _following) return;
  _following = on;
  if (_follows)
    [[NSNotificationCenter defaultCenter] postNotificationName: TRScrollBoxFollowingDidChangeNotification object: self];
}

- (BOOL)followsEnd { return _follows; }
- (void)setFollowsEnd:(BOOL)on
{
  if (on == _follows) return;
  _follows = _following = on;
  if (on) [self updateVirtualContent];
}

- (BOOL)atEnd
{
  if (_needsReload) [self syncCount];
  return _follows ? _following : [self tr_distanceFromEnd] <= TRNearEnd;
}

- (void)scrollToEnd
{
  if (![self tr_canBuild])
    {
      _scrollWaits = !_follows;
      _waitingKey = nil;
      _waitingIndex = TRWaitingForEnd;
      [self tr_setFollowing: _follows];
      return;
    }
  _pinNow = YES;
  [self updateVirtualContent];
  _pinNow = NO;
  if (_follows) [self tr_setFollowing: YES];
}

- (void)scrollToItemAtIndex:(NSInteger)index position:(TRVirtualScrollPosition)position
{
  if (_needsReload) [self syncCount];
  if (index < 0 || index >= _layout.itemCount) return;
  if (![self tr_canBuild])
    {
      _scrollWaits = YES;
      _waitingIndex = index;
      _waitingKey = [self hasKeys] ? [self keyAt: index] : nil;
      _waitingPosition = position;
      return;
    }
  NSSize cs = [self contentSize];
  CGFloat along = [self tr_along: cs], across = [self tr_across: cs];
  _layout.width = across;
  /* The app's scroll: it follows afterwards if this ends at the end. */
  BOOL leave = _leaveBe;
  _leaveBe = YES;
  /* At least twice: a pass measures what comes near the screen, which
     moves the item by what the guesses were off. Then until it's there. */
  for (int pass = 0; pass < 8; pass++)
    {
      NSRect f = [self rectOfItem: index];
      CGFloat over = [self headerHeightOver: index];
      CGFloat cur = [self tr_offset], y = cur;
      switch (position)
        {
        case TRVirtualScrollPositionTop: y = [self tr_startOf: f] - over; break;
        case TRVirtualScrollPositionBottom: y = [self tr_endOf: f] - along; break;
        case TRVirtualScrollPositionCenter: y = ([self tr_startOf: f] + [self tr_endOf: f] - along) / 2; break;
        default:
          if ([self tr_startOf: f] - over < cur) y = [self tr_startOf: f] - over;
          else if ([self tr_endOf: f] > cur + along) y = MIN([self tr_startOf: f] - over, [self tr_endOf: f] - along);
        }
      y = MAX(0, MIN(y, _layout.contentHeight - along));
      if (pass >= 2 && fabs(y - cur) < 0.5) break;
      [self tr_sizeContent: cs];
      [[self contentView] scrollToPoint: [self tr_pointAt: y]];
      _updating = YES;
      [self reflectScrolledClipView: [self contentView]];
      _updating = NO;
      [self updateWithAnchor: (TRVirtualAnchor){ NSNotFound, 0 } use: NO];
    }
  _leaveBe = leave;
  if (_follows) [self tr_setFollowing: [self tr_distanceFromEnd] <= TRNearEnd];
}

#ifdef GNUSTEP
/* Trellis shows and hides the scroller itself (after placing the items),
   as TRScrollBox does, so gnustep-gui's own autohiding stays off. With
   the content at the fit line, the kit's -reflectScrolledClipView:
   showed or hid it, which tiled, which (snapping the clip view to device
   pixels, or in the kit itself) reflected again, until the stack
   overflowed (password-manager's Vault at 1.25x and 1.5x). */
- (void)setAutohidesScrollers:(BOOL)flag
{
  [super setAutohidesScrollers: NO];
  if (flag == _autohide) return;
  _autohide = flag;
  _autohideDirty = YES;
  if (!flag) [self tr_setHasScroller: YES];
  [self updateVirtualContent];
}

- (BOOL)autohidesScrollers { return _autohide; }

/* A scroller only when the content doesn't fit the viewport (vh) at the
   width it would have without one. With the scroller hidden the items
   are at that width already. With it shown, and every item on screen
   (with any off it, the content is taller than the viewport), they are
   measured at the full width, and again at the current one if they
   don't fit there. Rows taller at the full width than beside the
   scroller (custom rows may be) keep it: that state is stable. */
- (BOOL)tr_needsScroller:(CGFloat)vh
{
  BOOL fitsHere = _layout.contentHeight <= vh + 0.25;
  if (![self tr_hasScroller]) return !fitsHere;
  if ((NSInteger)[_realized count] < _layout.itemCount) return YES;
  CGFloat narrow = _layout.width;
  CGFloat full = [self tr_across: [NSScrollView contentSizeForFrameSize: [self frame].size hasHorizontalScroller: NO
                                                   hasVerticalScroller: NO borderType: [self borderType]]];
  if (full <= narrow + 0.5) return !fitsHere;   /* overlay scrollers: no width to win */
  _layout.width = MAX(0, full);
  for (NSNumber *k in _realized) [self measureView: _realized[k] atIndex: [k integerValue]];
  BOOL fits = _layout.contentHeight <= vh + 0.25;
  if (!fits)
    {
      _layout.width = narrow;
      for (NSNumber *k in _realized) [self measureView: _realized[k] atIndex: [k integerValue]];
    }
  return !fits;
}
#endif

- (void)reflectScrolledClipView:(NSClipView *)clip
{
  [super reflectScrolledClipView: clip];
  if (_updating || clip != [self contentView]) return;
  /* Moved, and not by an update or a resize: the user, or the app. It
     follows from near the end, but isn't pulled the rest of the way at
     once, or a slow wheel could never leave (a scroll may be told twice). */
  BOOL leave = _leaveBe;
  if (_follows && !_resizing)
    {
      CGFloat d = [self tr_distanceFromEnd];
      if (d > 0.5) _leaveBe = YES;
      if (fabs([self tr_offset] - _lastOffset) > 0.01) [self tr_setFollowing: d <= TRNearEnd];
    }
  [self updateVirtualContent];
  _leaveBe = leave;
}

/* A resize keeps the item at the top of the viewport where it was (the
   anchor is taken before the size changes). */
- (void)resizeWith:(void (^)(void))change
{
#ifdef GNUSTEP
  _autohideDirty = YES;
#endif
  CGFloat offset = [self tr_offset];
  BOOL anchored = !_updating && offset > 0.5 && _layout.itemCount > 0;
  TRVirtualAnchor a = anchored ? [_layout anchorForOffset: offset] : (TRVirtualAnchor){ NSNotFound, 0 };
  BOOL was = _resizing;
  _resizing = YES;
  change();
  _resizing = was;
  if (_needsReload) [self syncCount];
  [self updateWithAnchor: a use: anchored];
}

/* GNUstep's -setFrame: does not go through -setFrameSize:, so both; on
   Cocoa it does, and the outer -setFrame: updates once. */
- (void)setFrameSize:(NSSize)size
{
  if (_inSetFrame) { [super setFrameSize: size]; return; }
  [self resizeWith: ^{ [super setFrameSize: size]; }];
}

- (void)setFrame:(NSRect)frame
{
  if (_inSetFrame) { [super setFrame: frame]; return; }
  [self resizeWith: ^{
    self->_inSetFrame = YES;
    [super setFrame: frame];
    self->_inSetFrame = NO;
  }];
}

/* A row's content changed its height by itself (a fold the user opened):
   measured again as it is, not configured, with the row at the top still. */
- (void)tr_remeasureRowOf:(NSView *)view
{
  NSInteger i = [self indexOfItemView: view];
  NSView *row = i == NSNotFound ? nil : _realized[@(i)];
  if (row == nil || _updating || _needsReload || ![self tr_canBuild]) return;
  [self withAnchor: ^{ [self measureView: row atIndex: i]; } keep: YES];
}

/* ---- Queries ---- */

- (NSView *)viewForItemAtIndex:(NSInteger)index { return _realized[@(index)]; }

- (NSInteger)indexOfItemView:(NSView *)view
{
  for (NSNumber *k in _realized)
    if (view == _realized[k] || [view isDescendantOf: _realized[k]]) return [k integerValue];
  return NSNotFound;
}

- (NSArray<NSView *> *)visibleItemViews
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSUInteger i = _visible.location; i < NSMaxRange(_visible); i++)
    if (_realized[@(i)]) [out addObject: _realized[@(i)]];
  return out;
}

- (NSIndexSet *)realizedIndexes
{
  NSMutableIndexSet *s = [NSMutableIndexSet indexSet];
  for (NSNumber *k in _realized) [s addIndex: [k unsignedIntegerValue]];
  return s;
}

- (NSUInteger)pooledViewCount
{
  NSUInteger n = 0;
  for (NSString *k in _kinds) n += [_kinds[k]->pool count];
  return n;
}

@end
