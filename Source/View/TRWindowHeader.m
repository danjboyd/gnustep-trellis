/* TRWindowHeader.m - <window-header>: the window's title and a toolbar
   of its items, placed by kind (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRWindowHeader.h"
#import "TRAppKitCompat.h"
#import <objc/runtime.h>
#include <math.h>
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRRoles.h"
#import "TRNode.h"
#import "TRIcon.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSWindowDecorationView.h>
#endif

/* -[NSWindow setSubtitle:] is macOS 11 and newer libs-gui (Adwaita
   alpha26); called only where the window answers it. */
@protocol TRWindowSubtitle
- (void)setSubtitle:(NSString *)subtitle;
@end

/* Theme-neutral hooks a theme's NSWindow category may provide
   (WinUITheme): the subtitle where the window has no -setSubtitle:, and a
   view for the title bar (the search field, centred in WinUI's caption). */
@protocol TRThemeWindowHooks
- (void)setGSThemeSubtitle:(NSString *)subtitle;
- (BOOL)setGSThemeTitlebarAccessoryView:(NSView *)view;   /* YES: the theme took it */
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)view;      /* the whole header; YES: taken */
- (void)headerViewNeedsLayout:(NSView *)view;             /* its natural size changed */
@end

/* The whole header as one view, for a theme that puts it in its title
   bar (-setGSThemeTitlebarHeaderView:): the start group at the left
   edge, the center group centred in the bar (moved aside rather than
   overlap), the end group at the right edge, each vertically centred.
   Built already in visual order (mirrored for right to left). Its frame
   starts at its natural size; the theme sets the frame it has room for.
   With no center group the middle is free for the theme's title. */
@class TRWindowHeader;
@interface TRHeaderBarView : NSView
{
@public
  __weak TRWindowHeader *_owner;           /* told when a layout settles (presentation) */
  NSArray<NSView *> *_groups[3];
  BOOL _laying;
  NSArray<NSString *> *_kinds, *_slots;   /* for -items, in visual order */
@public
  /* Narrow (header-search="auto"): the field and its button, and the
     primaries that can go icon-only. */
  NSView *_autoField, *_autoButton;
  NSArray<NSView *> *_primaries;
  int _state;                               /* 0 wide, 1 search button, 2 and icon-only primaries,
                                               3 icon-only primaries, the field still shown */
  NSMapTable *_saved;                       /* primary button -> @[ imagePosition, tooltip ] */
  /* Overflow (below the icon-only step): the buttons that can go into
     the more menu, in the order they go (end group last first, then the
     start group), the more button's wrap, how many are in, and which
     ones the overflow hid. */
  NSArray<NSView *> *_overflowable;
  NSView *_overflowWrap;
  NSUInteger _overflowed;
  NSHashTable *_overflowHidden;
  /* An end-group kind="menu" icon="more": the overflow goes at the top of
     its menu (aimanager-next: no second more button); how many items
     we put there. */
  __weak NSPopUpButton *_overflowHost;
  NSUInteger _hostInserted;
  /* The slot="title" item: truncated down to 90 pt before anything goes
     into the overflow. */
  NSView *_titleWrap;
  CGFloat _titleNatural, _titleCap;
  /* WIN-03 (0.14, a pack's opt-in: <kind element="header-field"
     name="search">-tr-shrink-to: 130px</kind>; since 0.14.6 the field's
     own min-width in px too): the header's search
     field shrinks to _searchFloor before anything else; then the tools
     go into the overflow, the primaries go icon-only, a center search
     folds to its button, and only then does the title truncate.
     _searchFloor 0: off (today's order). */
  NSView *_searchWrap;
  CGFloat _searchNatural, _searchCap, _searchFloor;
  NSUInteger _overflowTools;                /* how many of _overflowable are tools (its head) */
  NSString *_titleTip;
  /* -naturalSize, -compactSize and -minimumSize, worked out together and
     kept until an item changes (cromatic-theme asks them while drawing and
     from inside our own layout, where re-running the steps is unsafe).
     Keyed on which items the app or theme has hidden. */
  NSSize _mNatural, _mCompact, _mMinimum, _mKeepPrimaries;
  /* How many of _overflowable are primaries (its tail). */
  NSUInteger _overflowPrimaries;
  BOOL _mValid;
  NSString *_mKey;
  /* While the search panel holds the folded field (header-search="auto"):
     the field, and the plain view standing in for it in the bar. The
     steps and measures run on the stand-in (in _groups, _autoField and,
     if it was, _searchWrap), so their trials can't take the field back
     out of the open panel; only a settled layout that shows the field
     does (-tr_takeBackSearchField). */
  NSView *_lentField, *_standIn;
  BOOL _retired;                            /* uninstalled: the items belong to the next bar */
}
- (BOOL)hasCenterItems;
/* Its items in visual order, and each one's kind (primary, menu,
   search, view-switcher, ...) and slot (title, start, center, end, or
   ""), so a theme can draw one its own way: slot="title" is the window's
   title item (Cromatica's title plane). */
- (NSArray<NSView *> *)items;
- (NSArray<NSString *> *)itemKinds;
- (NSArray<NSString *> *)itemSlots;
/* The interactive items' frames, in the view's coordinates; any other
   point in the view is caption (a theme's hit test: drag, double-click). */
- (NSArray<NSValue *> *)controlRects;
- (BOOL)isControlAtPoint:(NSPoint)point;
/* The width all its visible items need, and its tallest item. When an
   item's frame changes, the bar lays out again and the window is sent
   -headerViewNeedsLayout: (if it answers it) to fit the bar again. */
- (NSSize)naturalSize;
/* The width with everything collapsed that can be (the search as its
   button, icon-only primaries): below it, items overlap. */
- (NSSize)minimumSize;
/* Between the two: the search as its button and primaries icon-only,
   nothing overflowed, the title item whole. */
- (NSSize)compactSize;
/* As -minimumSize, but the primaries stay in the bar, icon-only (with
   the more button holding everything else): the narrowest width at
   which the window's main actions are still buttons. */
- (NSSize)minimumSizeKeepingPrimaries;
/* The center group's width (0 without one), for a theme that packs the
   start and end groups against it as it would against its title. */
- (CGFloat)centerItemsWidth;
@end

/* The bar's own More button. From the keyboard (GNUstep) its menu opens
   under it and it takes the keys while that's open, as the action bar's More
   does: Up, Down, Home and End move over choosable items, Return, Enter and
   Space choose, Escape closes. libs-gui puts a context menu at the mouse,
   wherever the event was. */
@interface TRHeaderMoreButton : NSButton
#ifdef GNUSTEP
{
  NSPopUpButtonCell *_open;
}
- (void)tr_openMenu:(NSMenu *)menu;
- (void)tr_closeMenu;
- (NSMenu *)trellisOpenOverflowMenu;   /* while it's open from the keyboard */
#endif
@end
@implementation TRHeaderMoreButton
#ifdef GNUSTEP
- (NSMenu *)trellisOpenOverflowMenu
{
  NSMenu *m = [_open menu];
  return [[[m menuRepresentation] window] isVisible] ? m : nil;
}
- (void)tr_closeMenu
{
  if ([self trellisOpenOverflowMenu] != nil) [_open dismissPopUp];
  _open = nil;
}
static BOOL TRMoreChoosable(NSMenu *m, NSInteger i)
{
  if (i <= 0 || i >= [m numberOfItems]) return NO;   /* 0: a pull-down's hidden title */
  NSMenuItem *it = (NSMenuItem *)[m itemAtIndex: i];
  return ![it isSeparatorItem] && [it isEnabled];
}
- (void)tr_openMenu:(NSMenu *)menu
{
  [self tr_closeMenu];
  if ([menu numberOfItems] == 0) return;
  NSPopUpButtonCell *pc = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES];
  [[pc menu] setAutoenablesItems: NO];
  [pc addItemWithTitle: @"More"];
  for (NSMenuItem *it in [menu itemArray]) [[pc menu] addItem: [it copy]];
  [pc setFont: [self font]];
  [pc setPreferredEdge: [self isFlipped] ? NSMaxYEdge : NSMinYEdge];
  _open = pc;
  [pc attachPopUpWithFrame: [self bounds] inView: self];
  NSMenuView *mv = (NSMenuView *)[[pc menu] menuRepresentation];
  /* Whole on the screen: right-aligned to the button when it's too wide. */
  NSWindow *mw = [mv window], *w = [self window];
  NSRect screen = [([w screen] ?: [NSScreen mainScreen]) frame], f = [mw frame];
  if (NSMaxX(f) > NSMaxX(screen))
    {
      CGFloat right = NSMaxX([w convertRectToScreen: [self convertRect: [self bounds] toView: nil]]);
      [mw setFrameOrigin: NSMakePoint(MAX(NSMinX(screen), MIN(right, NSMaxX(screen)) - NSWidth(f)), NSMinY(f))];
    }
  for (NSInteger j = 1; j < [[pc menu] numberOfItems]; j++)
    if (TRMoreChoosable([pc menu], j)) { [mv setHighlightedItemIndex: j]; break; }
}
- (BOOL)tr_menuTakesKey:(NSEvent *)event
{
  NSMenu *m = [self trellisOpenOverflowMenu];
  if (m == nil) { _open = nil; return NO; }
  NSMenuView *mv = (NSMenuView *)[m menuRepresentation];
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] ? [cs characterAtIndex: 0] : 0;
  NSInteger n = [m numberOfItems], i = [mv highlightedItemIndex];
  if (c == NSUpArrowFunctionKey || c == NSDownArrowFunctionKey || c == NSHomeFunctionKey || c == NSEndFunctionKey)
    {
      if (c == NSHomeFunctionKey) { i = 0; c = NSDownArrowFunctionKey; }
      else if (c == NSEndFunctionKey) { i = n; c = NSUpArrowFunctionKey; }
      NSInteger step = c == NSDownArrowFunctionKey ? 1 : -1;
      if (i < 0 && step < 0) i = n;
      for (NSInteger j = i + step; j >= 0 && j < n; j += step)
        if (TRMoreChoosable(m, j)) { [mv setHighlightedItemIndex: j]; break; }
    }
  else if (c == NSCarriageReturnCharacter || c == NSEnterCharacter || c == NSNewlineCharacter || c == ' ')
    {
      [self tr_closeMenu];
      if (TRMoreChoosable(m, i)) [m performActionForItemAtIndex: i];
    }
  else if (c == 0x1b || c == NSTabCharacter || c == NSBackTabCharacter)
    {
      [self tr_closeMenu];
      return c == 0x1b;   /* Tab goes on */
    }
  return YES;
}
/* Key equivalents run before keyDown:, so a window's Escape or Return
   button would take the menu's keys. */
- (BOOL)performKeyEquivalent:(NSEvent *)event
{
  if ([event type] == NSKeyDown && [self trellisOpenOverflowMenu] != nil && [self tr_menuTakesKey: event]) return YES;
  return [super performKeyEquivalent: event];
}
- (void)keyDown:(NSEvent *)event
{
  if ([self tr_menuTakesKey: event]) return;
  [super keyDown: event];
}
- (BOOL)resignFirstResponder { [self tr_closeMenu]; return [super resignFirstResponder]; }
- (void)viewWillMoveToWindow:(NSWindow *)w { [self tr_closeMenu]; [super viewWillMoveToWindow: w]; }
#endif
@end

@implementation TRHeaderBarView
static const CGFloat kTRHeaderBarSpacing = 6;

static void TRRefitWrap(NSView *wrap, NSView *inner);
/* The control in an item's wrap (a view-switcher's is a box deeper). */
static NSView *FindOverflowInner(NSView *v)
{
  for (NSView *s in [v subviews])
    {
      if ([s isKindOfClass: [NSControl class]]) return s;
      NSView *f = FindOverflowInner(s);
      if (f) return f;
    }
  return nil;
}
static CGFloat TRGroupWidth(NSArray<NSView *> *g)
{
  CGFloat w = 0;
  NSUInteger n = 0;
  for (NSView *v in g)
    if (![v isHidden]) { w += NSWidth([v frame]); n++; }
  return n ? w + kTRHeaderBarSpacing * (n - 1) : 0;
}

- (instancetype)initWithGroups:(NSArray<NSArray<NSView *> *> *)groups
{
  if ((self = [super initWithFrame: NSZeroRect]) != nil)
    {
      for (int i = 0; i < 3; i++)
        {
          _groups[i] = [groups[i] copy];
          for (NSView *v in _groups[i])
            {
              [v removeFromSuperview];
              [self addSubview: v];
              [v setPostsFrameChangedNotifications: YES];
              [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_itemChanged:)
                                                           name: NSViewFrameDidChangeNotification object: v];
            }
        }
      NSSize n = [self naturalSize];
      [self setFrame: NSMakeRect(0, 0, n.width, n.height)];
    }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
}

/* Which items are hidden by someone else (not the steps): a theme hiding
   the title item it draws itself changes every measure. */
- (NSString *)tr_measureKey
{
  NSMutableString *k = [NSMutableString string];
  for (int g = 0; g < 3; g++)
    for (NSView *v in _groups[g])
      {
        if (v == _autoField || v == _autoButton || v == _overflowWrap
            || [_overflowable indexOfObjectIdenticalTo: v] != NSNotFound) continue;
        [k appendString: [v isHidden] ? @"1" : @"0"];
      }
  return k;
}

- (void)tr_invalidateMeasures { _mValid = NO; }

- (void)tr_updateMeasures
{
  NSString *key = [self tr_measureKey];
  if (_mValid && [key isEqualToString: _mKey]) return;
  /* Inside our own layout the steps are half done: keep the last values
     rather than run them again under it. */
  if (_laying && _mKey != nil) return;
  _mNatural = [self tr_measureNaturalSize];
  _mCompact = [self tr_measureCompactSize];
  _mMinimum = [self tr_measureMinimumSize];
  _mKeepPrimaries = [self tr_measureMinimumSizeKeepingPrimaries];
  _mKey = key;
  _mValid = YES;
}

/* Each measure's height includes --tr-header-top-inset. */
static CGFloat TRHeaderTopInset(void);
static NSSize TRWithTopInset(NSSize s) { s.height += TRHeaderTopInset(); return s; }
- (NSSize)naturalSize { [self tr_updateMeasures]; return TRWithTopInset(_mNatural); }
- (NSSize)compactSize { [self tr_updateMeasures]; return TRWithTopInset(_mCompact); }
- (NSSize)minimumSize { [self tr_updateMeasures]; return TRWithTopInset(_mMinimum); }
- (NSSize)minimumSizeKeepingPrimaries { [self tr_updateMeasures]; return TRWithTopInset(_mKeepPrimaries); }

- (BOOL)tr_hasSteps { return _autoField != nil || [_primaries count] > 0 || [_overflowable count] > 0 || _titleWrap != nil || _searchFloor > 0; }

/* The search field's wrap at most cap wide (0: its own width); the field
   shrinks in it down to _searchFloor (its min-width, set when the bar was
   made). */
- (void)tr_setSearchCap:(CGFloat)cap
{
  if (_searchWrap == nil || _searchFloor <= 0) return;
  if (cap >= _searchNatural - 0.5) cap = 0;
  if (cap > 0) cap = MAX(cap, _searchFloor);
  if (fabs(cap - _searchCap) < 0.5) return;
  if (_searchWrap == _standIn)
    {
      [_standIn setFrameSize: NSMakeSize(cap > 0 ? round(cap) : _searchNatural, NSHeight([_standIn frame]))];
      _searchCap = cap;
      return;
    }
  NSView *inner = [[_searchWrap subviews] firstObject];
  if (![_searchWrap isKindOfClass: [TRBoxView class]] || inner == nil) return;
  if (cap > 0)
    {
      [_searchWrap setFrameSize: NSMakeSize(round(cap), NSHeight([_searchWrap frame]))];
      [(TRBoxView *)_searchWrap layoutTrellis];
    }
  else
    TRRefitWrap(_searchWrap, inner);
  _searchCap = cap;
}

static const CGFloat kTRHeaderTitleMin = 90;

/* The title item at most cap wide (0: its own width), truncated, its full
   text the tooltip. */
- (void)tr_setTitleCap:(CGFloat)cap
{
  if (_titleWrap == nil) return;
  if (cap >= _titleNatural - 0.5) cap = 0;
  if (fabs(cap - _titleCap) < 0.5) return;
  NSControl *inner = (NSControl *)[[_titleWrap subviews] firstObject];
  if (![_titleWrap isKindOfClass: [TRBoxView class]] || inner == nil) return;
  NSString *full = [inner isKindOfClass: [NSPopUpButton class]] && [(NSPopUpButton *)inner pullsDown]
                   ? [[(NSPopUpButton *)inner itemAtIndex: 0] title] : ([inner respondsToSelector: @selector(title)] ? [(id)inner title] : nil);
  if (cap > 0)
    {
      if (_titleCap <= 0) _titleTip = [inner toolTip];
      [[inner cell] setLineBreakMode: NSLineBreakByTruncatingTail];
      if ([full length]) [inner setToolTip: full];
      /* The wrap is the item: exactly cap wide; the control shrinks in it
         (min-width: 0, set when the bar was made). */
      [_titleWrap setFrameSize: NSMakeSize(round(cap), NSHeight([_titleWrap frame]))];
      [(TRBoxView *)_titleWrap layoutTrellis];
      /* A control that won't go that narrow (a pull-down's arrow and
         padding): the wrap is as wide as it is, so -minimumSize is true. */
      CGFloat need = ceil(NSMaxX([inner frame]));
      if (need > NSWidth([_titleWrap frame]) + 0.5)
        [_titleWrap setFrameSize: NSMakeSize(need, NSHeight([_titleWrap frame]))];
    }
  else
    {
      [inner setToolTip: _titleTip];
      _titleTip = nil;
      TRRefitWrap(_titleWrap, inner);
    }
  _titleCap = cap;
}
- (NSSize)tr_measureNaturalSize
{
  if (![self tr_hasSteps]) return [self tr_sizeNow];
  BOOL was = _laying;
  int st = _state;
  NSUInteger ov = _overflowed;
  CGFloat cap = _titleCap;
  CGFloat scap = _searchCap;
  _laying = YES;
  [self tr_setOverflow: 0];
  [self tr_setTitleCap: 0];
  [self tr_setSearchCap: 0];
  [self tr_setState: 0];
  NSSize n = [self tr_sizeNow];
  [self tr_setTitleCap: cap];
  [self tr_setSearchCap: scap];
  [self tr_setOverflow: ov];
  [self tr_setState: st];
  _laying = was;
  return n;
}

/* After the cheap steps only (the search as its button, primaries icon
   only): nothing overflowed, the title item whole. A theme that draws
   the title itself caps it against this (cromatic-theme). Like
   -minimumSize, it doesn't depend on the current width. */
- (NSSize)tr_measureCompactSize
{
  int st = _state;
  NSUInteger ov = _overflowed;
  CGFloat cap = _titleCap;
  BOOL was = _laying;
  CGFloat scap = _searchCap;
  _laying = YES;
  [self tr_setOverflow: 0];
  [self tr_setTitleCap: 0];
  [self tr_setSearchCap: _searchFloor];
  [self tr_setState: 2];
  NSSize n = [self tr_sizeNow];
  [self tr_setState: st];
  [self tr_setSearchCap: scap];
  [self tr_setTitleCap: cap];
  [self tr_setOverflow: ov];
  _laying = was;
  return n;
}

- (NSSize)tr_measureMinimumSize
{
  BOOL was = _laying;
  int st = _state;
  NSUInteger ov = _overflowed;
  CGFloat cap = _titleCap;
  CGFloat scap = _searchCap;
  _laying = YES;
  [self tr_setState: 2];
  [self tr_setTitleCap: kTRHeaderTitleMin];
  [self tr_setSearchCap: _searchFloor];
  [self tr_setOverflow: [_overflowable count]];
  NSSize n = [self tr_sizeNow];
  [self tr_setOverflow: ov];
  [self tr_setTitleCap: cap];
  [self tr_setSearchCap: scap];
  [self tr_setState: st];
  _laying = was;
  return n;
}

/* As -minimumSize, but the primaries stay in the bar (icon-only): every
   other overflowable item is in the more menu, the title item at 90 pt
   (cromatic-theme #8789861: a window clamped to -minimumSize kept its
   primaries only in the menu). Measured with the same steps, so the
   widths are the real ones; the state is put back. */
- (NSSize)tr_measureMinimumSizeKeepingPrimaries
{
  BOOL was = _laying;
  int st = _state;
  NSUInteger ov = _overflowed;
  CGFloat cap = _titleCap;
  CGFloat scap = _searchCap;
  _laying = YES;
  [self tr_setState: 2];
  [self tr_setTitleCap: kTRHeaderTitleMin];
  [self tr_setSearchCap: _searchFloor];
  NSUInteger total = [_overflowable count];
  [self tr_setOverflow: total > _overflowPrimaries ? total - _overflowPrimaries : 0];
  NSSize n = [self tr_sizeNow];
  [self tr_setOverflow: ov];
  [self tr_setTitleCap: cap];
  [self tr_setSearchCap: scap];
  [self tr_setState: st];
  _laying = was;
  return n;
}

/* The first n of _overflowable hidden and in the more menu; the more
   button shown while any are. */
- (void)tr_setOverflow:(NSUInteger)n
{
  if (_overflowWrap == nil && _overflowHost == nil) return;
  if (_overflowHidden == nil) _overflowHidden = [NSHashTable weakObjectsHashTable];
  n = MIN(n, [_overflowable count]);
  for (NSUInteger i = 0; i < [_overflowable count]; i++)
    {
      NSView *v = _overflowable[i];
      if (i < n && ![v isHidden]) { [v setHidden: YES]; [_overflowHidden addObject: v]; }
      else if (i >= n && [_overflowHidden containsObject: v])
        {
          [_overflowHidden removeObject: v];
          /* The search button stays hidden while the field shows. */
          [v setHidden: v == _autoButton && (_state == 0 || _state == 3)];
        }
    }
#ifdef GNUSTEP
  /* Wide again: a menu open from the keyboard goes with its button. */
  if (n == 0 && [FindOverflowInner(_overflowWrap) isKindOfClass: [TRHeaderMoreButton class]])
    [(TRHeaderMoreButton *)FindOverflowInner(_overflowWrap) tr_closeMenu];
#endif
  [_overflowWrap setHidden: n == 0];
  if (_overflowed != n || _hostInserted > 0 || n > 0) { _overflowed = n; [self tr_fillHost]; }
  _overflowed = n;
}

/* The host more menu: what's in the overflow at its top, then a
   separator; nothing when the overflow is empty. */
- (void)tr_fillHost
{
  NSPopUpButton *host = _overflowHost;
  if (host == nil) return;
  NSMenu *hm = [host menu];
  NSInteger first = [host pullsDown] ? 1 : 0;
  for (NSUInteger i = 0; i < _hostInserted && [hm numberOfItems] > first; i++) [hm removeItemAtIndex: first];
  _hostInserted = 0;
  if (_overflowed == 0) return;
  NSArray *items = [[self trellisOverflowMenu] itemArray];
  if ([items count] == 0) return;
  NSInteger at = first;
  for (NSMenuItem *it in items)
    {
      NSMenuItem *c = [it copy];
      [hm insertItem: c atIndex: at++];
      _hostInserted++;
    }
  if ([hm numberOfItems] > at) { [hm insertItem: [NSMenuItem separatorItem] atIndex: at]; _hostInserted++; }
}

- (void)tr_overflowPickSegment:(NSMenuItem *)item
{
  NSArray *ro = [item representedObject];
  if (![ro isKindOfClass: [NSArray class]] || [ro count] != 2) return;
  NSSegmentedControl *seg = ro[0];
  [seg setSelectedSegment: [ro[1] integerValue]];
  if ([seg action]) [NSApp sendAction: [seg action] to: [seg target] from: seg];
}

/* The more menu, built from the buttons in it now, in bar order: each
   item clicks its button (the same action, target and arg). */
- (NSMenu *)trellisOverflowMenu
{
  NSMenu *m = [[NSMenu alloc] initWithTitle: @"More"];
  [m setAutoenablesItems: NO];
  /* The primaries and the search first (the window's main commands),
     then the rest in bar order. */
  NSMutableArray *ordered = [NSMutableArray array], *rest = [NSMutableArray array];
  NSArray *all = [self items];
  for (NSUInteger i = 0; i < [all count]; i++)
    {
      NSString *k = i < [_kinds count] ? _kinds[i] : @"";
      if ([k isEqualToString: @"primary"]) [ordered addObject: all[i]];
    }
  for (NSUInteger i = 0; i < [all count]; i++)
    {
      NSString *k = i < [_kinds count] ? _kinds[i] : @"";
      if ([k isEqualToString: @"search-button"]) [ordered addObject: all[i]];
      else if (![k isEqualToString: @"primary"]) [rest addObject: all[i]];
    }
  [ordered addObjectsFromArray: rest];
  for (NSView *v in ordered)
    {
      if (![_overflowHidden containsObject: v]) continue;
      NSView *inner = FindOverflowInner(v);
      if ([inner isKindOfClass: [NSSegmentedControl class]])
        {
          NSSegmentedControl *seg = (NSSegmentedControl *)inner;
          for (NSInteger i = 0; i < [seg segmentCount]; i++)
            {
              NSMenuItem *it = [[NSMenuItem alloc] initWithTitle: [seg labelForSegment: i] ?: @"" action: @selector(tr_overflowPickSegment:) keyEquivalent: @""];
              [it setTarget: self];
              [it setRepresentedObject: @[ seg, @(i) ]];
              [it setState: [seg selectedSegment] == i ? NSOnState : NSOffState];
              [it setEnabled: [seg isEnabledForSegment: i]];
              [m addItem: it];
            }
          continue;
        }
      NSButton *b = (NSButton *)inner;
      if (![b isKindOfClass: [NSButton class]]) continue;
      NSString *t = [[b title] length] ? [b title] : ([b toolTip] ?: @"");
      NSMenuItem *it = [[NSMenuItem alloc] initWithTitle: t action: @selector(performClick:) keyEquivalent: @""];
      [it setTarget: b];
      [it setEnabled: [b isEnabled]];
      [m addItem: it];
    }
  return m;
}

- (void)tr_showOverflow:(NSButton *)sender
{
  NSMenu *m = [self trellisOverflowMenu];
  NSEvent *ev = [NSApp currentEvent];
  /* libs-gui's -popUpMenuPositioningItem: returned at once from a button
     in a title bar (cromatic-theme): the context-menu path shows it. */
  if (ev == nil) return;
  if ([ev type] == NSEventTypeKeyDown)
    {
#ifdef GNUSTEP
      [(TRHeaderMoreButton *)sender tr_openMenu: m];
#else
      [m popUpMenuPositioningItem: nil atLocation: NSMakePoint(0, [sender isFlipped] ? NSHeight([sender bounds]) : 0) inView: sender];
#endif
      return;
    }
  [NSMenu popUpContextMenu: m withEvent: ev forView: sender];
}

/* Called once the groups, kinds and slots are set. */
/* -tr-shrink-to's value: a whole finite positive number, bare or in px
   ("130", "130px"); anything else (trailing text, other units, inf, nan,
   0, negative) is 0, off. */
static CGFloat TRHeaderShrinkLength(NSString *v)
{
  NSString *t = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([t length] == 0) return 0;
  NSScanner *sc = [NSScanner scannerWithString: t];
  [sc setCharactersToBeSkipped: nil];
  double d = 0;
  if (![sc scanDouble: &d]) return 0;
  NSString *rest = [t substringFromIndex: [sc scanLocation]];
  if ([rest length] && ![rest isEqualToString: @"px"]) return 0;
  if (!isfinite(d) || d <= 0) return 0;
  return (CGFloat)d;
}

/* --tr-header-top-inset (0.14.2): the band at the bar's top its items
   keep clear (a theme's resize band); px, at most 40. */
static CGFloat TRHeaderTopInset(void)
{
  NSString *v = [TRRolePack themeTokensForActiveTheme][@"--tr-header-top-inset"]
                ?: [TRMarkupDocument builtinCustomProperties][@"--tr-header-top-inset"];
  return MIN(40, TRHeaderShrinkLength(v));
}

- (void)tr_installOverflow
{
  [self tr_invalidateMeasures];
  static NSSet *stay;
  if (stay == nil) stay = [NSSet setWithObjects: @"primary", @"title", @"search", @"search-button", @"close", @"view-switcher", @"overflow", @"menu", nil];
  NSMutableArray *startC = [NSMutableArray array], *endC = [NSMutableArray array], *switchers = [NSMutableArray array];
  NSMutableArray *searchB = [NSMutableArray array], *prims = [NSMutableArray array];
  NSArray *items = [self items];
  /* WIN-03: the search field's floor is the pack's -tr-shrink-to on its
     header-field search kind, or the field's own min-width, whichever is
     wider; neither (or not a positive length in px): off. Never wider than
     the field is. A min-width that isn't in px (a percentage, calc())
     can't be compared, so that field keeps its width. */
  CGFloat floorW = TRHeaderShrinkLength(TRKindDirective(@"header-field", @"search", @"shrink-to"));
  for (NSUInteger i = 0; i < [items count]; i++)
    {
      if (![_kinds[i] isEqualToString: @"search"] || ![items[i] isKindOfClass: [TRBoxView class]]) continue;
      TRBoxView *wrap = (TRBoxView *)items[i];
      NSView *inner = [[wrap subviews] firstObject];
      TRNode *node = inner ? [wrap nodeForSubview: inner] : nil;
      if (node == nil) break;
      TRValue mw = node.style.minWidth;
      if (mw.unit == TRUnitPoint) floorW = MAX(floorW, mw.value);
      else if (mw.unit != TRUnitUndefined && mw.unit != TRUnitAuto) break;
      CGFloat natural = NSWidth([wrap frame]);
      if (floorW > 0 && floorW < natural - 0.5)
        {
          _searchWrap = wrap;
          _searchNatural = natural;
          _searchFloor = ceil(floorW);
          [wrap setStyleDeclarations: [NSString stringWithFormat: @"flex-shrink: 1; min-width: %gpx", _searchFloor] forSubview: inner];
        }
      break;
    }
  for (NSUInteger i = 0; i < [items count]; i++)
    {
      NSView *v = items[i];
      NSString *k = _kinds[i], *sl = _slots[i];
      NSView *inner = FindOverflowInner(v);
      if ([sl isEqualToString: @"title"])
        {
          if (_titleWrap == nil && [inner isKindOfClass: [NSButton class]] && [v isKindOfClass: [TRBoxView class]])
            {
              _titleWrap = v;
              _titleNatural = NSWidth([v frame]);
              [(TRBoxView *)v setStyleDeclarations: @"min-width: 0; flex-shrink: 1" forSubview: inner];
            }
          continue;
        }
      if ([k isEqualToString: @"menu"] && [inner isKindOfClass: [NSPopUpButton class]] && _overflowHost == nil
          && [_groups[2] indexOfObjectIdenticalTo: v] != NSNotFound)
        {
          NSPopUpButton *pb = (NSPopUpButton *)inner;
          id ro = [pb numberOfItems] ? [[pb itemAtIndex: 0] representedObject] : nil;
          if ([ro isEqual: @"tr-icon:more"]) _overflowHost = pb;
          continue;
        }
      /* Last of all (Cromatica's 42 pt at 420): the search button, then
         the primaries. */
      if ([k isEqualToString: @"search-button"] && [inner isKindOfClass: [NSButton class]]) { [searchB addObject: v]; continue; }
      if ([k isEqualToString: @"primary"] && [inner isKindOfClass: [NSButton class]] && ![inner isKindOfClass: [NSPopUpButton class]])
        { [prims addObject: v]; continue; }
      if ([k isEqualToString: @"view-switcher"] && ![sl isEqualToString: @"center"]
          && [inner isKindOfClass: [NSSegmentedControl class]] && [_groups[1] indexOfObjectIdenticalTo: v] == NSNotFound)
        { [switchers addObject: v]; continue; }
      if ([stay containsObject: k] || [sl isEqualToString: @"center"]) continue;
      if (![inner isKindOfClass: [NSButton class]] || [inner isKindOfClass: [NSPopUpButton class]]) continue;
      if ([_groups[0] indexOfObjectIdenticalTo: v] != NSNotFound) [startC addObject: v];
      else if ([_groups[2] indexOfObjectIdenticalTo: v] != NSNotFound) [endC addObject: v];
    }
  if (_titleNatural <= kTRHeaderTitleMin) _titleWrap = nil;
  if ([startC count] + [endC count] + [switchers count] + [searchB count] + [prims count] == 0) return;
  NSMutableArray *order = [NSMutableArray array];
  [order addObjectsFromArray: [[endC reverseObjectEnumerator] allObjects]];
  [order addObjectsFromArray: [[startC reverseObjectEnumerator] allObjects]];
  [order addObjectsFromArray: [[switchers reverseObjectEnumerator] allObjects]];
  [order addObjectsFromArray: searchB];
  [order addObjectsFromArray: [[prims reverseObjectEnumerator] allObjects]];
  _overflowable = order;
  _overflowPrimaries = [prims count];
  _overflowTools = [endC count] + [startC count] + [switchers count];
  if (_overflowHost != nil) return;   /* the app's more menu hosts it */
  NSButton *mb = [[TRHeaderMoreButton alloc] initWithFrame: NSMakeRect(0, 0, 32, 28)];
  [mb setTitle: @"More"];
  NSImage *img = TRIconImage(@"more", 16, NO);
  if (img) { [mb setImage: img]; [mb setImagePosition: NSImageOnly]; }
  [mb setToolTip: @"More"];
  [mb setBezelStyle: NSBezelStyleRounded];
  [mb setIdentifier: @"tr-header-overflow"];
  [mb setTarget: self];
  [mb setAction: @selector(tr_showOverflow:)];
  NSString *hbord = TRKindDirective(@"header-button", @"secondary", @"bordered");
  if (hbord && ([hbord isEqualToString: @"no"] || [hbord isEqualToString: @"false"])) [mb setBordered: NO];
  TRBoxView *wrap = [[TRBoxView alloc] initWithFrame: NSMakeRect(0, 0, 40, 30)];
  [wrap setStyleDeclarations: @"flex-direction: row; align-items: center"];
  [wrap addSubview: mb];
  wrap.managesKeyViewLoop = NO;   /* a stop in the window's loop */
  NSString *hcss = TRKindCSS(@"header-button", @"secondary");
  if ([hcss length]) [wrap setStyleDeclarations: hcss forSubview: mb];
  TRRefitWrap(wrap, mb);
  [wrap setHidden: YES];
  [self addSubview: wrap];
  _overflowWrap = wrap;
  _groups[2] = [_groups[2] arrayByAddingObject: wrap];
  _kinds = [_kinds arrayByAddingObject: @"overflow"];
  _slots = [_slots arrayByAddingObject: @"end"];
}

static void TRRefitWrap(NSView *wrap, NSView *inner)
{
  if (![wrap isKindOfClass: [TRBoxView class]]) return;
  TRBoxView *b = (TRBoxView *)wrap;
  [b invalidateSubview: inner];
  [b.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
  TRRect f = b.node.layoutFrame;
  [b setFrameSize: NSMakeSize(ceil(f.width), MAX(NSHeight([b frame]), ceil(f.height)))];
  [b layoutTrellis];
}

/* 0: the field, labelled primaries; 1: the search button instead of the
   field; 2: and the primaries icon-only (their titles as tooltips). */
- (void)tr_setState:(int)st
{
  BOOL fold = st == 1 || st == 2, icons = st == 2 || st == 3;
  if (_autoField != nil)
    {
      if (!fold && [_autoField superview] != self
          && ([_autoField superview] == nil || [[_autoField window] respondsToSelector: @selector(tr_close)]))
        {
          /* Back from the search panel (it held the field while open). */
          id panel = [_autoField window];
          if ([panel respondsToSelector: @selector(tr_close)]) [panel performSelector: @selector(tr_close)];
          [_autoField removeFromSuperview];
          [self addSubview: _autoField];
        }
      [_autoField setHidden: fold];
      [_autoButton setHidden: !fold || [_overflowHidden containsObject: _autoButton]];
    }
  if (_saved == nil) _saved = [NSMapTable strongToStrongObjectsMapTable];
  for (NSView *wrap in _primaries)
    {
      NSButton *b = (NSButton *)[[wrap subviews] firstObject];
      if (![b isKindOfClass: [NSButton class]] || [b image] == nil) continue;
      BOOL iconOnly = [b imagePosition] == NSImageOnly;
      if (icons && !iconOnly && [_saved objectForKey: b] == nil)
        {
          [_saved setObject: @[ @([b imagePosition]), [b toolTip] ?: @"" ] forKey: b];
          if ([[b toolTip] length] == 0) [b setToolTip: [b title]];
          [b setImagePosition: NSImageOnly];
          TRRefitWrap(wrap, b);
        }
      else if (!icons && [_saved objectForKey: b] != nil)
        {
          NSArray *o = [_saved objectForKey: b];
          [b setImagePosition: (NSCellImagePosition)[o[0] integerValue]];
          [b setToolTip: [o[1] length] ? o[1] : nil];
          [_saved removeObjectForKey: b];
          TRRefitWrap(wrap, b);
        }
    }
  _state = st;
}

/* The fewest steps that fit the width: the search as its button, the
   primaries icon-only, then buttons into the more menu one by one. */
- (void)tr_fit
{
  if (![self tr_hasSteps]) return;
  CGFloat W = NSWidth([self bounds]);
  [self tr_setOverflow: 0];
  [self tr_setTitleCap: 0];
  [self tr_setSearchCap: 0];
  [self tr_setState: 0];
  /* The title's text can change (aimanager-next: the agent's name). */
  if (_titleWrap != nil) _titleNatural = NSWidth([_titleWrap frame]);
  if (_searchWrap != nil) _searchNatural = NSWidth([_searchWrap frame]);
  if (W <= 0 || [self tr_sizeNow].width <= W + 0.5) return;
  if (_searchWrap != nil && _searchFloor > 0)
    {
      [self tr_fitSearchFirst: W];
      return;
    }
  if (_autoField != nil)
    {
      [self tr_setState: 1];
      if ([self tr_sizeNow].width <= W + 0.5) return;
    }
  [self tr_setState: 2];
  if ([self tr_sizeNow].width <= W + 0.5) return;
  if (_titleWrap != nil)
    {
      CGFloat need = [self tr_sizeNow].width - W;
      [self tr_setTitleCap: MAX(kTRHeaderTitleMin, _titleNatural - need)];
      if ([self tr_sizeNow].width <= W + 0.5) return;
    }
  for (NSUInteger n = 1; n <= [_overflowable count]; n++)
    {
      [self tr_setOverflow: n];
      if ([self tr_sizeNow].width <= W + 0.5) break;
    }
  /* Room left over goes back to the title. */
  if (_titleWrap != nil && _titleCap > 0)
    {
      CGFloat spare = W - [self tr_sizeNow].width;
      if (spare > 1)
        {
          CGFloat was = _titleCap;
          [self tr_setTitleCap: MIN(_titleNatural, _titleCap + floor(spare))];
          if ([self tr_sizeNow].width > W + 0.5) [self tr_setTitleCap: was];
        }
    }
}

/* WIN-03's order (the pack's -tr-shrink-to): the search shrinks; the
   tools go into the overflow (end group last first, the start group,
   start/end switchers); the primaries go icon-only; a center search folds
   to its button; that button goes into the menu; the title truncates
   (down to 90 pt); last the primaries go in too. Room left over goes back to the
   title, then the search. */
- (void)tr_fitSearchFirst:(CGFloat)W
{
  BOOL (^fits)(void) = ^BOOL { return [self tr_sizeNow].width <= W + 0.5; };
  NSUInteger n = 0, total = [_overflowable count], tools = MIN(_overflowTools, total);
  [self tr_setSearchCap: _searchNatural - ([self tr_sizeNow].width - W)];
  if (fits()) return;
  BOOL done = NO;
  for (n = 1; n <= tools && !done; n++)
    {
      [self tr_setOverflow: n];
      done = fits();
    }
  if (!done) { [self tr_setState: 3]; done = fits(); }
  if (!done && _autoField != nil) { [self tr_setState: 2]; done = fits(); }
  /* The folded search's button goes into the menu before the title
     truncates, and stays there as the bar narrows further: the title
     then loses at most what the width does (no jump where the button
     would come back). */
  NSUInteger next = tools;
  if (!done && _autoButton != nil && tools < total && _overflowable[tools] == _autoButton)
    {
      next = tools + 1;
      [self tr_setOverflow: next];
      done = fits();
    }
  if (!done && _titleWrap != nil)
    {
      [self tr_setTitleCap: MAX(kTRHeaderTitleMin, _titleNatural - ([self tr_sizeNow].width - W))];
      done = fits();
    }
  for (n = next + 1; n <= total && !done; n++)
    {
      [self tr_setOverflow: n];
      done = fits();
    }
  /* Room left over: the title first, then the search (while shown). */
  CGFloat spare = W - [self tr_sizeNow].width;
  if (spare > 1 && _titleWrap != nil && _titleCap > 0)
    {
      CGFloat was = _titleCap;
      [self tr_setTitleCap: MIN(_titleNatural, _titleCap + floor(spare))];
      if (!fits()) [self tr_setTitleCap: was];
      spare = W - [self tr_sizeNow].width;
    }
  if (spare > 1 && _searchCap > 0 && ![_searchWrap isHidden])
    {
      CGFloat was = _searchCap;
      [self tr_setSearchCap: MIN(_searchNatural, _searchCap + floor(spare))];
      if (!fits()) [self tr_setSearchCap: was];
    }
}

- (NSSize)tr_sizeNow
{
  CGFloat w = 0, h = 0;
  int n = 0;
  for (int i = 0; i < 3; i++)
    {
      CGFloat gw = TRGroupWidth(_groups[i]);
      if (gw > 0) { w += gw; n++; }
      for (NSView *v in _groups[i])
        if (![v isHidden]) h = MAX(h, NSHeight([v frame]));
    }
  return NSMakeSize(ceil(w + (n > 1 ? 2 * kTRHeaderBarSpacing * (n - 1) : 0)), ceil(h));
}

- (CGFloat)centerItemsWidth { return TRGroupWidth(_groups[1]); }

/* An item's frame changed: lay out again, and tell the window its
   natural size may have changed. */
- (void)tr_itemsChanged
{
  if (_laying || _retired) return;
  [self tr_invalidateMeasures];
  [self tr_layout];
  NSWindow *w = [self window];
  if ([w respondsToSelector: @selector(headerViewNeedsLayout:)])
    [(id<TRThemeWindowHooks>)w headerViewNeedsLayout: self];
}

- (void)tr_itemChanged:(NSNotification *)n
{
  if ([n object] == _lentField) return;   /* in the search panel, laid out there */
  [self tr_itemsChanged];
}

- (BOOL)hasCenterItems { return [_groups[1] count] > 0; }

- (NSArray<NSView *> *)items
{
  NSMutableArray *a = [NSMutableArray array];
  for (int g = 0; g < 3; g++)
    for (NSView *v in _groups[g])
      [a addObject: v == _standIn && _lentField != nil ? _lentField : v];   /* the real field, even while the panel holds it */
  return a;
}
- (NSArray<NSString *> *)itemKinds { return _kinds; }
- (NSArray<NSString *> *)itemSlots { return _slots; }

- (NSArray<NSValue *> *)controlRects
{
  NSMutableArray *r = [NSMutableArray array];
  for (int g = 0; g < 3; g++)
    for (NSView *v in _groups[g])
      if (![v isHidden]) [r addObject: [NSValue valueWithRect: [v frame]]];
  return r;
}

- (BOOL)isControlAtPoint:(NSPoint)point
{
  for (NSValue *v in [self controlRects])
    if (NSPointInRect(point, [v rectValue])) return YES;
  return NO;
}
- (BOOL)mouseDownCanMoveWindow { return YES; }
- (BOOL)isOpaque { return NO; }

- (void)tr_place:(NSArray<NSView *> *)g at:(CGFloat)x
{
  /* Centred in what's below the top inset (the bar isn't flipped). */
  CGFloat H = MAX(0, NSHeight([self bounds]) - TRHeaderTopInset());
  for (NSView *v in g)
    {
      if ([v isHidden]) continue;
      NSSize sz = [v frame].size;
      [v setFrameOrigin: NSMakePoint(round(x), round((H - sz.height) / 2))];
      x += sz.width + kTRHeaderBarSpacing;
    }
}

- (void)tr_layout
{
  if (_retired) return;
  BOOL was = _laying;
  _laying = YES;
  [self tr_fit];
  if (_standIn != nil && ![_standIn isHidden]) [self tr_takeBackSearchField];
  [self tr_layoutGroups];
  _laying = was;
  if (!was) [(id)_owner performSelector: @selector(tr_barDidLayout:) withObject: self];
}

/* The search panel is about to take the folded field: a stand-in of its
   size takes its place in the bar. */
- (void)tr_lendSearchField
{
  if (_autoField == nil || _standIn != nil || [_autoField superview] != self) return;
  NSView *f = _autoField;
  NSView *s = [[NSView alloc] initWithFrame: [f frame]];
  [s setHidden: [f isHidden]];
  for (int g = 0; g < 3; g++)
    {
      NSUInteger i = [_groups[g] indexOfObjectIdenticalTo: f];
      if (i == NSNotFound) continue;
      NSMutableArray *a = [_groups[g] mutableCopy];
      a[i] = s;
      _groups[g] = [a copy];
    }
  [self addSubview: s];
  _lentField = f;
  _standIn = s;
  _autoField = s;
  if (_searchWrap == f) _searchWrap = s;
  [f setHidden: NO];
}

/* A layout shows the field again: it leaves the panel (closing it) for
   the stand-in's place, at the stand-in's size. */
- (void)tr_takeBackSearchField
{
  NSView *f = _lentField, *s = _standIn;
  if (f == nil || s == nil) return;
  for (int g = 0; g < 3; g++)
    {
      NSUInteger i = [_groups[g] indexOfObjectIdenticalTo: s];
      if (i == NSNotFound) continue;
      NSMutableArray *a = [_groups[g] mutableCopy];
      a[i] = f;
      _groups[g] = [a copy];
    }
  _autoField = f;
  if (_searchWrap == s) _searchWrap = f;
  _lentField = _standIn = nil;
  id panel = [f window];
  if ([panel respondsToSelector: @selector(tr_close)]) [panel performSelector: @selector(tr_close)];
  [f removeFromSuperview];
  [self addSubview: f];
  [f setHidden: [s isHidden]];
  [f setFrame: [s frame]];
  if ([f isKindOfClass: [TRBoxView class]]) [(TRBoxView *)f layoutTrellis];
  [s removeFromSuperview];
}

/* The header is uninstalled: stop watching the items first (a theme may
   keep this bar, and the next bar's layout changes the same views), take
   back a field the search panel holds, let the items go, and forget them,
   so nothing this bar is later asked (a layout, a measure) touches views
   another bar now shows. */
- (void)tr_retire
{
  if (_retired) return;
  _retired = YES;
  _owner = nil;
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  for (int g = 0; g < 3; g++)
    for (NSView *v in _groups[g])
      [nc removeObserver: self name: NSViewFrameDidChangeNotification object: v];
  if (_lentField != nil) [nc removeObserver: self name: NSViewFrameDidChangeNotification object: _lentField];
  [self tr_takeBackSearchField];
  for (int g = 0; g < 3; g++)
    {
      for (NSView *v in _groups[g]) [v removeFromSuperview];
      _groups[g] = @[];
    }
  _kinds = _slots = @[];
  _autoField = _autoButton = _overflowWrap = _titleWrap = _searchWrap = nil;
  _primaries = _overflowable = @[];
  _overflowHost = nil;
  _saved = nil;
  [_overflowHidden removeAllObjects];
}

- (void)tr_layoutGroups
{
  CGFloat W = NSWidth([self bounds]);
  CGFloat lw = TRGroupWidth(_groups[0]), cw = TRGroupWidth(_groups[1]), rw = TRGroupWidth(_groups[2]);
  [self tr_place: _groups[0] at: 0];
  [self tr_place: _groups[2] at: W - rw];
  CGFloat lo = lw > 0 ? lw + 2 * kTRHeaderBarSpacing : 0;
  CGFloat hi = rw > 0 ? W - rw - 2 * kTRHeaderBarSpacing : W;
  /* Centred on the window, not on the space left over (the theme's
     buttons and title take unequal room at the two ends). */
  CGFloat mid = W / 2;
  NSWindow *win = [self window];
  if (win != nil)
    mid = [self convertPoint: NSMakePoint(NSWidth([win frame]) / 2, 0) fromView: nil].x;
  CGFloat x = mid - cw / 2;
  if (x + cw > hi) x = hi - cw;
  if (x < lo) x = lo;
  [self tr_place: _groups[1] at: x];
}

- (void)setFrameOrigin:(NSPoint)origin
{
  [super setFrameOrigin: origin];
  [self tr_layout];
}

- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  [self tr_layout];
}

/* GNUstep's -setFrame: doesn't go through -setFrameSize:. */
- (void)setFrame:(NSRect)frame
{
  [super setFrame: frame];
  [self tr_layout];
}

- (void)setFrameSize:(NSSize)size
{
  [super setFrameSize: size];
  [self tr_layout];
}
@end

static void TRSetWindowSubtitle(NSWindow *w, NSString *subtitle)
{
  if ([w respondsToSelector: @selector(setSubtitle:)]) [(id<TRWindowSubtitle>)w setSubtitle: subtitle ?: @""];
  else if ([w respondsToSelector: @selector(setGSThemeSubtitle:)]) [(id<TRThemeWindowHooks>)w setGSThemeSubtitle: subtitle ?: @""];
}

/* The header whose subtitle the window shows (compared, never messaged):
   a header leaving the window clears only a subtitle it put there, so a
   header swapped in first keeps its own. */
static char kTRSubtitleOwnerKey;

static NSUInteger gTRHeaderSerial;

@interface TRWindowHeader () <NSToolbarDelegate>
@end

/* A native header item's target: it presses the button, so the button's
   own action relay (confirm=, the app's target) runs, from a click, the
   overflow menu or the key equivalent; and it enables the item while the
   button is enabled. */
@interface TRHeaderItemRelay : NSObject
@property (nonatomic, weak) NSButton *button;
- (void)press:(id)sender;
@end
@implementation TRHeaderItemRelay
- (void)press:(id)sender
{
  (void)sender;
  NSButton *b = _button;
  if (b != nil && [b isEnabled]) [b performClick: b];
}
- (BOOL)validateToolbarItem:(NSToolbarItem *)item { (void)item; return [_button isEnabled]; }
- (BOOL)validateMenuItem:(NSMenuItem *)item { (void)item; return [_button isEnabled]; }
- (BOOL)validateUserInterfaceItem:(id)item { (void)item; return [_button isEnabled]; }
@end

/* The button inside a header item's wrapper (a box holding one button). */
static NSButton *TRHeaderItemButton(NSView *v)
{
  if ([v isKindOfClass: [NSButton class]]) return (NSButton *)v;
  NSView *inner = [[v subviews] firstObject];
  return [inner isKindOfClass: [NSButton class]] ? (NSButton *)inner : nil;
}

/* The panel the search field opens in (header-search="button"): it can
   become key (the field is typed in), Escape or another window taking the
   keyboard closes it. */
/* The theme's popover panels (Adwaita #74): a panel whose class adopts
   GSThemePopoverPanel, borderless and not opaque, gets the theme's popover
   body (fill, rounded corners, border; libs-back's shadow) when the theme
   says so in its Info (GSThemeDrawsPopoverPanels); the content then
   draws no fill or border of its own. Named, not linked: the theme looks
   the protocol up by name. */
@protocol GSThemePopoverPanel
@end
static BOOL TRThemeDrawsPopoverPanels(void)
{
#ifdef GNUSTEP
  Class themeClass = NSClassFromString(@"GSTheme");
  id theme = [themeClass respondsToSelector: @selector(theme)] ? [themeClass performSelector: @selector(theme)] : nil;
  NSDictionary *info = [theme respondsToSelector: @selector(infoDictionary)] ? [theme performSelector: @selector(infoDictionary)] : nil;
  id flag = info[@"GSThemeDrawsPopoverPanels"];
  return [flag respondsToSelector: @selector(boolValue)] && [flag boolValue];
#else
  return NO;
#endif
}

@interface TRHeaderSearchPanel : NSPanel <GSThemePopoverPanel>
{
@public
  __weak id tr_owner;   /* the header whose field it holds: told when it closes */
}
@end
@implementation TRHeaderSearchPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (void)cancelOperation:(id)sender { [self tr_close]; }
/* Escape closes the panel. GNUstep's key bindings send Escape to the
   field editor as complete:, so -cancelOperation: never came; a plain
   Escape is taken here, before the editor. With a modifier, or while
   the editor composes (marked text, an input method's), it goes on to
   the editor. Focus is left to the window's own ordering out. */
- (void)sendEvent:(NSEvent *)event
{
  if ([event type] == NSEventTypeKeyDown && [[event charactersIgnoringModifiers] isEqualToString: @"\x1b"]
      && ([event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                   | NSEventModifierFlagOption | NSEventModifierFlagCommand)) == 0)
    {
      id fr = [self firstResponder];
      if (!([fr respondsToSelector: @selector(hasMarkedText)] && [fr hasMarkedText]))
        {
          [self tr_close];
          return;
        }
    }
  [super sendEvent: event];
}
- (void)resignKeyWindow
{
  [super resignKeyWindow];
  [self tr_close];
}
- (void)tr_close
{
  if (![self isVisible]) return;
  [[self parentWindow] removeChildWindow: self];
  [self orderOut: nil];
  [tr_owner performSelector: @selector(tr_searchPanelDidClose)];
}
@end

#ifdef GNUSTEP
/* How much putting this window's toolbar up grew its frame. */
static char kTRToolbarGrowthKey;

/* The view that draws the window's frame, whatever is in the window (the
   content view may be out of it while a document is replaced). */
@implementation NSWindow (TRDecoration)
- (GSWindowDecorationView *)tr_decoration { return _wv; }
@end
/* In the builds of libs-gui that move the window: the move under way, or
   nil, and its end now. */
@interface GSWindowDecorationView (TRToolbarMove)
- (id)_toolbarAnimation;
- (void)_finishToolbarAnimation;
@end
#endif

/* Puts a toolbar up or takes it down, keeping the window's autosaved
   frame right. libs-gui's -setToolbar: nil shrinks the window while the
   old toolbar still counts as visible, so the save that the resize
   triggers takes the toolbar's height off a second time: a window with
   a frame autosave name came back that much shorter at every launch
   (aimanager-next). Saving again once the toolbar is set writes the
   frame libs-gui means to keep (the frame less any toolbar now up).

   At a scale factor the toolbar is a fraction of a point tall (44.03pt
   at 2x) and the window's frame whole device pixels, and libs-gui
   rounds the two ways differently: putting it up grew the window by 88
   pixels and taking it down shrank it by 89. Each document swap left
   the window a pixel shorter and lower (a view switcher in the header
   crept up the window), and an autosaved window came back a pixel
   shorter at every launch. Taking a toolbar down now takes off what
   putting it up added, its top edge kept.

   Some builds of libs-gui move a visible window to its new height over
   a fraction of a second, so the frame read here was one on the way: what
   it "grew" by was wrong, the pixel was lost again, and a replaced
   document's window shrank by a toolbar and grew back in view. The move
   is ended here, at its end, which rounds once more, so two pixels may be
   missing, and the top edge one out. Only when there is one: a theme that
   shows the toolbar in the title bar moves nothing, and asking the frame
   view for its size there (-changeWindowHeight: 0, as this did) set one
   from before the app's last -setContentSize: (aimanager-next, Adwaita). */
static void TRSetWindowToolbar(NSWindow *w, NSToolbar *toolbar)
{
#ifdef GNUSTEP
  NSRect before = [w frame];
  BOOL wasUp = [w toolbar] != nil;
  GSWindowDecorationView *deco = [w tr_decoration];
#endif
  [w setToolbar: toolbar];
#ifdef GNUSTEP
  if ([deco respondsToSelector: @selector(_finishToolbarAnimation)]
      && [deco respondsToSelector: @selector(_toolbarAnimation)] && [deco _toolbarAnimation] != nil)
    {
      [deco _finishToolbarAnimation];
      NSRect f = [w frame];
      CGFloat off = NSMaxY(before) - NSMaxY(f);
      if (off != 0 && fabs(off) <= 2.5) [w setFrame: NSOffsetRect(f, 0, off) display: NO];
    }
  NSRect after = [w frame];
  if (toolbar != nil && !wasUp)
    objc_setAssociatedObject(w, &kTRToolbarGrowthKey, @(NSHeight(after) - NSHeight(before)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
  else if (toolbar == nil && wasUp)
    {
      NSNumber *grew = objc_getAssociatedObject(w, &kTRToolbarGrowthKey);
      objc_setAssociatedObject(w, &kTRToolbarGrowthKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      CGFloat want = NSHeight(before) - [grew doubleValue];
      if (grew != nil && NSHeight(after) != want && fabs(NSHeight(after) - want) <= 2.5)
        [w setFrame: NSMakeRect(NSMinX(after), NSMaxY(after) - want, NSWidth(after), want) display: NO];
    }
  NSString *name = [w frameAutosaveName];
  if ([name length]) [w saveFrameUsingName: name];
#endif
}

/* keep-row's empty item: not TRHeader., which themes read as an item of a kind. */
static NSString * const kTRRowItemPrefix = @"TRHeaderRow.";

@implementation TRWindowHeader
{
  NSMutableArray<NSView *> *_items;
  NSMutableArray<NSString *> *_kinds;
  NSMutableArray<NSString *> *_slots;
  NSToolbar *_toolbar;
  __weak NSWindow *_installed;
  NSArray<NSString *> *_order;     /* toolbar item identifiers, placed */
  NSString *_prefix;               /* this header's item identifiers */
  NSView *_titlebarItem;           /* the search, when the window hosts it in its title bar */
  TRHeaderBarView *_headerBar;     /* the whole header, when the window hosts it in its title bar */
  BOOL _forBar;                    /* placing for the header bar: header-search="auto"'s button too */
  NSString *_title, *_subtitle;
  TRHeaderSearchPanel *_searchPanel;
  NSSize _searchBoxSize;           /* the field's size in the panel: measured where it lives (bar, toolbar), kept while the panel holds it */
  NSSize _searchHomeSize;          /* the field's frame in its toolbar item when the panel borrowed it (the toolbar's layout: up to its max) */
  __weak NSView *_searchButton;
  NSPointerArray *_keyItems;       /* the items the window's key loop last held (weak) */
  __weak id _focusAtResize;        /* what had the keyboard when the window last resized (a field editor's field) */
  NSMutableDictionary<NSString *, TRHeaderItemRelay *> *_relays;   /* header-items="native" */
  BOOL _native, _nativeShown;
  /* Presentation (-placement, -searchPresentation): the search as the
     header bar last settled it (read while it lays out), what was last
     posted, and whether a check is queued for the end of the turn. */
  TRHeaderSearchPresentation _settledSearch;
  TRHeaderPlacement _postedPlacement;
  TRHeaderSearchPresentation _postedSearch;
  BOOL _presentationQueued;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  if ((self = [super initWithFrame: frame]) != nil)
    {
      _items = [NSMutableArray array];
      _kinds = [NSMutableArray array];
      _slots = [NSMutableArray array];
      _prefix = [NSString stringWithFormat: @"%lu", (unsigned long)++gTRHeaderSerial];
    }
  return self;
}

- (void)dealloc
{
  /* A queued check holds the header until it runs; nothing is left for
     one to reach once the header goes. */
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(tr_postPresentationIfChanged) object: nil];
  [self tr_uninstall];
}

NSString * const TRWindowHeaderPresentationDidChangeNotification = @"TRWindowHeaderPresentationDidChangeNotification";

- (TRHeaderPlacement)placement
{
  if (_installed == nil) return TRHeaderPlacementNone;
  if (_headerBar != nil) return TRHeaderPlacementTitlebar;
  if (_toolbar != nil) return TRHeaderPlacementToolbar;
  return TRHeaderPlacementTitleOnly;
}

/* In a header bar: the field shown in it, else the search button shown
   (Button) or in the more menu (Overflow). The field the search panel
   holds isn't in the bar. */
- (TRHeaderSearchPresentation)tr_searchInBar:(TRHeaderBarView *)bar field:(NSView *)field button:(NSView *)button
{
  if (field != nil && [field isDescendantOf: bar])
    {
      BOOL shown = YES;
      for (NSView *a = field; a != nil && a != bar; a = [a superview]) if ([a isHidden]) shown = NO;
      if (shown) return TRHeaderSearchInline;
    }
  if (button != nil && [button isDescendantOf: bar])
    {
      if ([bar->_overflowHidden containsObject: button]) return TRHeaderSearchOverflow;
      if (![button isHidden]) return TRHeaderSearchButton;
    }
  return TRHeaderSearchAbsent;
}

- (void)tr_searchField:(NSView **)field button:(NSView **)button
{
  *field = *button = nil;
  for (NSUInteger i = 0; i < [_items count]; i++)
    {
      if ([_kinds[i] isEqualToString: @"search"]) *field = _items[i];
      else if ([_kinds[i] isEqualToString: @"search-button"]) *button = _items[i];
    }
}

- (TRHeaderSearchPresentation)searchPresentation
{
  if (_installed == nil) return TRHeaderSearchAbsent;
  NSView *field, *button;
  [self tr_searchField: &field button: &button];
  if (field == nil && button == nil) return TRHeaderSearchAbsent;
  if (_headerBar != nil)
    return _headerBar->_laying ? _settledSearch : [self tr_searchInBar: _headerBar field: field button: button];
  if (field != nil && _titlebarItem == field) return TRHeaderSearchInline;
  /* What a user can reach after layout: Inline only while the toolbar
     shows the field; when it has moved the field into its own overflow,
     Overflow if that menu's entry opens the search (a search field item
     to open in the panel), else nothing reaches it. */
  for (NSUInteger i = 0; i < [_items count]; i++)
    if (_items[i] == field && [_order containsObject: [self tr_identifierForItem: i]])
      {
        /* Before the window is first shown its toolbar hasn't laid out
           or moved anything into its overflow. Once shown, visibleItems
           is the truth, even empty (everything overflowed). Limitation:
           a window hidden again (ordered out, miniaturized) isn't
           visible either, so while hidden a search in the toolbar's
           overflow reads Inline; it reads Overflow again once shown. */
        BOOL laidOut = [_installed isVisible];
        if (!laidOut || [self tr_toolbarShowsItem: field]) return TRHeaderSearchInline;
        return _searchFieldItem != nil ? TRHeaderSearchOverflow : TRHeaderSearchAbsent;
      }
  for (NSUInteger i = 0; i < [_items count]; i++)
    if (_items[i] == button && [_order containsObject: [self tr_identifierForItem: i]]) return TRHeaderSearchButton;
  return TRHeaderSearchAbsent;
}

/* A header bar's layout settled: its search as now shown, and a check. */
- (void)tr_barDidLayout:(TRHeaderBarView *)bar
{
  NSView *field, *button;
  [self tr_searchField: &field button: &button];
  _settledSearch = (field == nil && button == nil) ? TRHeaderSearchAbsent : [self tr_searchInBar: bar field: field button: button];
  [self tr_queuePresentationCheck];
  [self tr_keyItemsMayHaveChanged];
}

/* The window's key loop holds the header's items it shows (in a header
   bar or toolbar). Which those are changes without the document's own
   layout: the bar folds the search to its button or back, the panel
   borrows the field and closes. The loop is rebuilt at the end of the
   turn when the set differs from the one it was last built with, so Tab
   reaches the button standing in for the field and doesn't stop at a
   field in a closed panel. */
- (void)tr_keyItemsMayHaveChanged
{
  NSArray *now = [self trellisInstalledKeyViewItems];
  BOOL same = _keyItems != nil && [_keyItems count] == [now count];
  for (NSUInteger i = 0; same && i < [now count]; i++)
    if ([_keyItems pointerAtIndex: i] != (__bridge void *)now[i]) same = NO;
  if (same) return;
  TRBoxView *root = [self tr_rootBox];
  if (root == nil) return;
  [NSObject cancelPreviousPerformRequestsWithTarget: root selector: @selector(recalculateTrellisKeyViewLoop) object: nil];
  [root performSelector: @selector(recalculateTrellisKeyViewLoop) withObject: nil afterDelay: 0];
}

/* The panel closed. In the toolbar placement, a field the toolbar holds
   an item for goes back to that item, at the size it had there; focus
   isn't moved (the panel's ordering out already gave it back). */
- (void)tr_searchPanelDidClose
{
  NSView *box = _searchFieldItem;
  NSUInteger i = box ? [_items indexOfObjectIdenticalTo: box] : NSNotFound;
  if (_headerBar == nil && _toolbar != nil && i != NSNotFound && [box superview] == [_searchPanel contentView]
      && [_order containsObject: [self tr_identifierForItem: i]])
    {
      NSString *ident = [self tr_identifierForItem: i];
      for (NSToolbarItem *it in [_toolbar items])
        if ([[it itemIdentifier] isEqualToString: ident])
          {
            [box removeFromSuperview];
            NSSize back = _searchHomeSize.width > 0 ? _searchHomeSize : _searchBoxSize;
            if (back.width > 0) [box setFrameSize: back];
            [it setView: box];
#ifdef GNUSTEP
            /* GNUstep's -setView: does nothing for the view the item
               already has, and its back view puts that view back only when
               it next lays out (-[GSToolbarBackView layout]), so until
               the toolbar's next reload the field had no window (P1w).
               Setting the item's label, unchanged, is the public way to
               have the toolbar reload now: the same item and back view,
               the field back in the main window. */
            if ([box superview] == nil) [it setLabel: [it label] ?: @""];
#endif
            break;
          }
    }
  [self tr_keyItemsMayHaveChanged];
}

/* One check at the end of the turn, whatever changed how often in it:
   a notice only if the final state differs from the last one posted
   (reading the properties doesn't count as posting). Never from inside
   a layout, an install or an uninstall. */
- (void)tr_queuePresentationCheck
{
  if (_presentationQueued) return;
  _presentationQueued = YES;
  [self performSelector: @selector(tr_postPresentationIfChanged) withObject: nil afterDelay: 0
                inModes: @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ]];
}

- (void)tr_postPresentationIfChanged
{
  _presentationQueued = NO;
  TRHeaderPlacement p = [self placement];
  TRHeaderSearchPresentation sp = [self searchPresentation];
  if (p == _postedPlacement && sp == _postedSearch) return;
  _postedPlacement = p;
  _postedSearch = sp;
  [[NSNotificationCenter defaultCenter] postNotificationName: TRWindowHeaderPresentationDidChangeNotification object: self];
}

- (void)addItem:(NSView *)item kind:(NSString *)kind
{
  [self addItem: item kind: kind slot: nil];
}

void TRViewTreeChanged(void);   /* TRLoader.m: header items are found by id */
- (void)addItem:(NSView *)item kind:(NSString *)kind slot:(NSString *)slot
{
  TRViewTreeChanged();
  if ([kind isEqualToString: @"search-button"])
    {
      NSView *inner = [[item subviews] firstObject];
      _searchButton = inner ?: item;
      if ([inner isKindOfClass: [NSButton class]])
        {
          [(NSButton *)inner setTarget: self];
          [(NSButton *)inner setAction: @selector(tr_searchButtonPressed:)];
        }
    }
  [_items addObject: item];
  [_kinds addObject: kind];
  [_slots addObject: slot ?: @""];
}

- (NSString *)title { return _title; }
/* The title item's labels follow the title and subtitle; an empty
   subtitle hides its label. */
- (void)tr_updateTitleItem
{
  NSView *t = [TRLoader viewWithIdentifier: @"tr-header-title" inView: _titleItem];
  NSView *st = [TRLoader viewWithIdentifier: @"tr-header-subtitle" inView: _titleItem];
  if ([t isKindOfClass: [NSTextField class]]) [(NSTextField *)t setStringValue: _title ?: @""];
  if ([st isKindOfClass: [NSTextField class]])
    {
      [(NSTextField *)st setStringValue: _subtitle ?: @""];
      if ([[st superview] isKindOfClass: [TRBoxView class]])
        [(TRBoxView *)[st superview] setHidden: [_subtitle length] == 0 forSubview: st];
    }
  if ([_titleItem isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *b = (TRBoxView *)_titleItem;
      [b invalidateSubview: t];
      [b invalidateSubview: st];
      [b.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
      TRRect f = b.node.layoutFrame;
      [b setFrameSize: NSMakeSize(ceil(f.width), ceil(f.height))];
      [b layoutTrellis];
    }
}

- (void)setTitle:(NSString *)title
{
  _title = [title copy];
  if (_titleItem) { [self tr_updateTitleItem]; return; }
  if (_installed && _title) [_installed setTitle: _title];
}

- (NSString *)subtitle { return _subtitle; }
- (void)setSubtitle:(NSString *)subtitle
{
  _subtitle = [subtitle copy];
  if (_titleItem) { [self tr_updateTitleItem]; return; }
  if (_installed) [self tr_claimWindowSubtitle: _installed];
}

- (NSArray *)items { return [_items copy]; }
- (NSArray *)itemKinds { return [_kinds copy]; }

/* header-search="button": the field opens under the search button. */
- (BOOL)searchShown { return _searchPanel != nil && [_searchPanel isVisible]; }

/* The toolbar's overflow menu entry for a search it moved out of the bar. */
- (void)tr_searchFromOverflowMenu:(id)sender
{
  [self showSearch: sender];
}

- (void)tr_searchButtonPressed:(id)sender
{
  if ([self searchShown]) [_searchPanel tr_close];
  else [self showSearch: sender];
}

- (IBAction)showSearch:(id)sender
{
  NSView *box = _searchFieldItem;
  if (box == nil)
    {
      /* No search button: the field shown inline (bar, toolbar or title
         bar) takes the keyboard, if it shows. */
      NSView *inline_ = nil, *button = nil;
      [self tr_searchField: &inline_ button: &button];
      NSView *f = [[inline_ subviews] firstObject] ?: inline_;
      NSWindow *iw = [f window];
      if (![self tr_itemShowsField: inline_ field: f] || ![f acceptsFirstResponder]) return;
      [iw makeKeyAndOrderFront: nil];
      [iw makeFirstResponder: f];
      return;
    }
  NSView *field = [[box subviews] firstObject];
  /* The toolbar shows the field itself (header-search="auto"): it takes
     the keyboard there; the panel is for a field it can't show. */
  if (_headerBar == nil && [box window] == _installed && [self tr_itemShowsField: box field: field] && [field acceptsFirstResponder])
    {
      [_installed makeKeyAndOrderFront: nil];
      [_installed makeFirstResponder: field];
      return;
    }
  if (!_searchPanel || ![self searchShown])
    {
      NSWindow *w = _installed ?: [self window];
      if (w == nil) return;
      /* In a theme's header bar the field is one of the bar's items: it
         leaves a stand-in, so the bar's refits keep it in the panel. */
      if (_headerBar != nil && [box superview] == _headerBar) [_headerBar tr_lendSearchField];
      /* The field's size: measured while it's still where it lives (and
         after an uninstall, which forgets it); while the panel holds it,
         the size it was given, not its last layout in the panel. */
      BOOL inPanel = _searchPanel != nil && [box superview] == [_searchPanel contentView];
      /* Toolbar placement: the frame the toolbar gave it, before the
         panel's measuring below resizes it to its natural size. The
         item's maximum is natural + a device pixel (2076), so the two
         differ by up to that pixel; the toolbar's own layout may still
         resize it later. */
      if (!inPanel && _headerBar == nil && _toolbar != nil) _searchHomeSize = [box frame].size;
      if (!inPanel || _searchBoxSize.width <= 0)
        {
          if ([box isKindOfClass: [TRBoxView class]])
            {
              TRBoxView *b = (TRBoxView *)box;
              [b.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
              TRRect f = b.node.layoutFrame;
              [b setFrame: NSMakeRect(0, 0, MAX(200, ceil(f.width)), ceil(f.height))];
              [b layoutTrellis];
            }
          _searchBoxSize = [box frame].size;
        }
      NSSize sz = _searchBoxSize;
      if (_searchPanel == nil)
        {
          _searchPanel = [[TRHeaderSearchPanel alloc] initWithContentRect: NSMakeRect(0, 0, sz.width + 16, sz.height + 16)
                                                                styleMask: NSWindowStyleMaskBorderless
                                                                  backing: NSBackingStoreBuffered defer: NO];
          [_searchPanel setReleasedWhenClosed: NO];
          _searchPanel->tr_owner = self;
          [_searchPanel setHidesOnDeactivate: YES];
          BOOL themed = TRThemeDrawsPopoverPanels();
          if (themed)
            {
              [_searchPanel setOpaque: NO];
              [_searchPanel setBackgroundColor: [NSColor clearColor]];
            }
          TRBoxView *pad = [TRBoxView boxWithStyle: themed ? @"padding: 8px"
                                                         : @"padding: 8px; background-color: Canvas; border: 1px solid -tr-separator"];
          [_searchPanel setContentView: pad];
        }
      TRBoxView *pad = (TRBoxView *)[_searchPanel contentView];
      if ([box superview] != pad) { [box removeFromSuperview]; [pad addSubview: box]; }
      /* The pad's insets as laid out (its padding, and a border when the
         theme doesn't draw the panel; at any scale): lay out, see what
         the field got, and grow the panel by the difference, so the field
         is exactly sz. 16 is the first guess (padding alone). */
      NSSize content = NSMakeSize(sz.width + 16, sz.height + 16);
      for (int pass = 0; pass < 3; pass++)
        {
          [_searchPanel setContentSize: content];
          [pad setFrame: NSMakeRect(0, 0, content.width, content.height)];
          [pad layoutTrellis];
          NSSize got = [box frame].size;
          CGFloat dw = sz.width - got.width, dh = sz.height - got.height;
          if (fabs(dw) < 0.5 && fabs(dh) < 0.5) break;
          content.width += dw;
          content.height += dh;
        }
      /* Under the search button when it's shown; when the button is in
         the header bar's more menu, under the more control (the bar's, or
         the app's kind="menu" icon="more" hosting it); else at the right
         of the window's content top (under a header bar). Never over the
         header bar: its top goes under the lower of the anchor's and the
         bar's bottoms. In screen units throughout: on GNUstep at a scale
         factor window frames are device pixels, so the frame is the
         content size times the scale, and the gap scales too. Kept in
         the window across, then on the screen. */
      CGFloat k = 1;
#ifdef GNUSTEP
      if ([_searchPanel userSpaceScaleFactor] > 0) k = [_searchPanel userSpaceScaleFactor];
#endif
      NSSize fs = NSMakeSize(content.width * k, content.height * k);
      CGFloat gap = 4 * k;
      NSView *btn = _searchButton;
      if (btn == nil || [btn window] == nil || [btn isHiddenOrHasHiddenAncestor])
        {
          btn = nil;
          NSView *more = _headerBar != nil ? (_headerBar->_overflowHost ?: _headerBar->_overflowWrap) : nil;
          if (more != nil && [more window] != nil && ![more isHiddenOrHasHiddenAncestor]) btn = more;
        }
      NSView *barView = (_headerBar != nil && [_headerBar window] == w && ![_headerBar isHiddenOrHasHiddenAncestor]) ? _headerBar : nil;
      NSRect bar = barView ? [w convertRectToScreen: [barView convertRect: [barView bounds] toView: nil]] : NSZeroRect;
      NSRect win = [w frame];
      NSPoint origin;
      if (btn != nil)
        {
          NSRect anchor = [[btn window] convertRectToScreen: [btn convertRect: [btn bounds] toView: nil]];
          CGFloat top = NSMinY(anchor);
          if (barView) top = MIN(top, NSMinY(bar));
          origin = NSMakePoint(NSMinX(anchor), top - gap - fs.height);
        }
      else
        {
          NSView *cv = [w contentView];
          NSRect c = cv ? [w convertRectToScreen: [cv convertRect: [cv bounds] toView: nil]] : win;
          CGFloat top = barView ? MIN(NSMaxY(c), NSMinY(bar)) : NSMaxY(c);
          origin = NSMakePoint(NSMaxX(c) - fs.width - gap, top - gap - fs.height);
        }
      origin.x = MAX(NSMinX(win), MIN(origin.x, NSMaxX(win) - fs.width));
      NSScreen *screen = [w screen] ?: [NSScreen mainScreen];
      if (screen != nil)
        {
          NSRect vis = [screen visibleFrame];
          origin.x = MAX(NSMinX(vis), MIN(origin.x, NSMaxX(vis) - fs.width));
          origin.y = MAX(NSMinY(vis), MIN(origin.y, NSMaxY(vis) - fs.height));
        }
      [_searchPanel setFrameOrigin: origin];
      [w addChildWindow: _searchPanel ordered: NSWindowAbove];
      [_searchPanel makeKeyAndOrderFront: nil];
    }
  [_searchPanel makeFirstResponder: field];
  [self tr_keyItemsMayHaveChanged];   /* the field left the window's loop */
}
- (NSToolbar *)toolbar { return _toolbar; }

/* For +viewWithIdentifier:inView: and swap in place: views that belong
   to the document but live elsewhere (here, in the toolbar). */
- (NSArray *)trellisAuxiliaryViews { return [_items copy]; }

/* The header's controls take their place in the window's one key loop
   (TRBoxView's, which asks for them here): the items the toolbar or the
   theme's title bar shows, in document order. On their own, outside the
   document's tree, each wrap made a loop of its own, so Tab never left
   them (password-manager: the search in Cromatica's title bar). */
- (NSArray<NSView *> *)trellisInstalledKeyViewItems
{
  NSWindow *w = _installed;
  if (w == nil) return @[];
  NSMutableArray *out = [NSMutableArray array];
  for (NSView *item in _items)
    if ([item window] == w && ![item isHiddenOrHasHiddenAncestor] && [self tr_toolbarShowsItem: item]) [out addObject: item];
  /* The bar's own More button, last, while it holds something. */
  NSView *more = _headerBar != nil ? _headerBar->_overflowWrap : nil;
  if (more != nil && [more window] == w && ![more isHiddenOrHasHiddenAncestor]) [out addObject: more];
  return out;
}

/* TRBoxView's loop builder: the items it now holds. */
- (NSArray<NSView *> *)trellisKeyViewItemsForLoop
{
  NSArray *out = [self trellisInstalledKeyViewItems];
  _keyItems = [NSPointerArray weakObjectsPointerArray];
  for (NSView *v in out) [_keyItems addPointer: (__bridge void *)v];
  return out;
}

/* The document's outermost box, whose loop holds this header's items. */
- (TRBoxView *)tr_rootBox
{
  TRBoxView *outer = nil;
  for (NSView *p = [self superview]; p != nil; p = [p superview])
    if ([p isKindOfClass: [TRBoxView class]]) outer = (TRBoxView *)p;
  return outer;
}

- (void)tr_setItemsManageKeyLoops:(BOOL)yn
{
  for (NSView *item in _items)
    if ([item isKindOfClass: [TRBoxView class]] && ((TRBoxView *)item).managesKeyViewLoop != yn)
      ((TRBoxView *)item).managesKeyViewLoop = yn;
}

/* Installed and uninstalled once the move is done, not before: taking
   the toolbar off resizes the window, which can handle events (and
   rebuild cursor rects over the whole view tree) while this header's
   content view is still half out of it: GNUstep asserted in
   -convertRect:fromView: under Adwaita when an app replaced a content
   view holding a header. */
- (void)viewDidMoveToWindow
{
  [super viewDidMoveToWindow];
  NSWindow *w = [self window];
  if (_installed != nil && w != _installed) [self tr_uninstall];
  if (w != nil && w != _installed) [self tr_install];
  [self tr_queuePresentationCheck];
}

/* The identifiers in the pack's order: items of each kind in markup
   order, flexible spaces between, kinds the order doesn't name last. */
- (NSArray *)tr_placedIdentifiers
{
  return [self tr_identifiersMirrored: [self tr_mirrorsToolbar]];
}

- (BOOL)tr_isCenterItem:(NSUInteger)i { return [_slots[i] isEqualToString: @"center"]; }

/* The window's main menu: a kind="menu" with icon="more", not in the start
   or title slot. GNOME's main menu and WinUI's More sit outermost, after
   the primary (aimanager-next's ⋯; cromatic-theme). */
- (BOOL)tr_isMainMenuItem:(NSUInteger)i
{
  if (![_kinds[i] isEqualToString: @"menu"]) return NO;
  if ([_slots[i] isEqualToString: @"start"] || [_slots[i] isEqualToString: @"title"] || [_slots[i] isEqualToString: @"center"]) return NO;
  NSView *v = _items[i];
  NSView *inner = [v isKindOfClass: [NSPopUpButton class]] ? v : [[v subviews] firstObject];
  if (![inner isKindOfClass: [NSPopUpButton class]] || [(NSPopUpButton *)inner numberOfItems] == 0) return NO;
  return [[[(NSPopUpButton *)inner itemAtIndex: 0] representedObject] isEqual: @"tr-icon:more"];
}

- (NSArray *)tr_identifiersMirrored:(BOOL)mirrored
{
  NSArray *order = [TRRolePack headerOrderForActiveTheme];
  /* The title item (header-title-placement="header") leads. */
  if (![order containsObject: @"title"]) order = [@[ @"title" ] arrayByAddingObjectsFromArray: order];
  /* A pack whose order predates view switchers: they go just before the
     search, else before the trailing group, not after the primary. */
  if (![order containsObject: @"view-switcher"])
    {
      NSMutableArray *o = [order mutableCopy] ?: [NSMutableArray array];
      NSUInteger at = [o indexOfObject: @"search"];
      if (at == NSNotFound) at = [o indexOfObject: @"end"];
      if (at == NSNotFound) at = [o count];
      [o insertObject: @"view-switcher" atIndex: at];
      order = o;
    }
  NSMutableArray *ids = [NSMutableArray array];
  NSMutableIndexSet *placed = [NSMutableIndexSet indexSet];
  /* slot="start": first, in markup order, before the pack's order (the
     title item still leads). */
  if ([order containsObject: @"title"])
    for (NSUInteger i = 0; i < [_items count]; i++)
      if ([_kinds[i] isEqualToString: @"title"] && ![_slots[i] length])
        {
          [ids addObject: [self tr_identifierForItem: i]];
          [placed addIndex: i];
        }
  /* slot="title" (one item: the window's title menu, a theme's title
     plane) leads the start group; then slot="start". */
  for (NSUInteger i = 0; i < [_items count]; i++)
    if ([_slots[i] isEqualToString: @"title"])
      {
        [ids addObject: [self tr_identifierForItem: i]];
        [placed addIndex: i];
      }
  for (NSUInteger i = 0; i < [_items count]; i++)
    if ([_slots[i] isEqualToString: @"start"])
      {
        [ids addObject: [self tr_identifierForItem: i]];
        [placed addIndex: i];
      }
  for (NSString *slot in order)
    {
      if ([slot isEqualToString: @"flexible-space"])
        {
          /* A leading one counts too: with only the end group present (a
             lone primary), it still pushes that group to the end. */
          if (![[ids lastObject] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier])
            [ids addObject: NSToolbarFlexibleSpaceItemIdentifier];
          continue;
        }
      for (NSUInteger i = 0; i < [_items count]; i++)
        if ([self tr_isCenterItem: i] || [placed containsIndex: i]) continue;
        else if ([slot isEqualToString: @"end"] ? [_slots[i] isEqualToString: @"end"]
                                           : (![_slots[i] isEqualToString: @"end"]
                                              && ([_kinds[i] isEqualToString: slot]
                                                  || ([slot isEqualToString: @"search"] && [_kinds[i] isEqualToString: @"search-button"]))))
          {
            [ids addObject: [self tr_identifierForItem: i]];
            [placed addIndex: i];
          }
    }
  for (NSUInteger i = 0; i < [_items count]; i++)
    if (![placed containsIndex: i] && ![self tr_isCenterItem: i])
      [ids addObject: [self tr_identifierForItem: i]];
  /* The main menu last of all. */
  for (NSUInteger i = 0; i < [_items count]; i++)
    if ([self tr_isMainMenuItem: i])
      {
        NSString *ident = [self tr_identifierForItem: i];
        if ([ids containsObject: ident]) { [ids removeObject: ident]; [ids addObject: ident]; }
      }
  /* header-search="auto": the toolbar shows the field, not its button. */
  if (_searchAuto && !_forBar)
    for (NSUInteger i = 0; i < [_items count]; i++)
      if ([_kinds[i] isEqualToString: @"search-button"])
        [ids removeObject: [self tr_identifierForItem: i]];
  while ([[ids lastObject] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) [ids removeLastObject];
  /* slot="center": between flexible spaces, after the start group (the
     items before the order's first flexible space); both spaces kept, so
     it sits midway between whatever is on either side. */
  NSMutableArray *center = [NSMutableArray array];
  for (NSUInteger i = 0; i < [_items count]; i++)
    if ([self tr_isCenterItem: i] && !(_searchAuto && !_forBar && [_kinds[i] isEqualToString: @"search-button"]))
      [center addObject: [self tr_identifierForItem: i]];
  if ([center count])
    {
      NSString *flex = NSToolbarFlexibleSpaceItemIdentifier;
      NSUInteger at = [ids indexOfObject: flex];
      NSMutableArray *group = [NSMutableArray arrayWithObject: flex];
      [group addObjectsFromArray: center];
      [group addObject: flex];
      if (at == NSNotFound) [ids addObjectsFromArray: group];
      else [ids replaceObjectsInRange: NSMakeRange(at, 1) withObjectsFromArray: group];
    }
  /* Right to left: the bar reads from the right, so the back button and
     the title lead there and the primary ends on the left (GNOME HIG and
     WinUI mirror the header bar). */
  if (mirrored)
    {
      NSArray *rev = [[ids reverseObjectEnumerator] allObjects];
      [ids setArray: rev];
      if (![center count])
        while ([[ids firstObject] isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) [ids removeObjectAtIndex: 0];
    }
  return ids;
}

/* GNUstep's toolbar never mirrors; Cocoa's does in an rtl app, so there
   only a header whose direction differs from the app's is turned round. */
- (BOOL)tr_mirrorsToolbar
{
  BOOL barRTL = NO;
  SEL uild = NSSelectorFromString(@"userInterfaceLayoutDirection");
  if ([NSApp respondsToSelector: uild])
    {
      NSInteger (*get)(id, SEL) = (NSInteger (*)(id, SEL))[NSApp methodForSelector: uild];
      barRTL = get(NSApp, uild) == 1;
    }
  return _rightToLeft != barRTL;
}

/* TRHeader.<kind>.<header>.<index>: a theme reads the kind to draw the
   item (AppBarButton chrome for secondary, AccentButton for primary). */
- (NSString *)tr_identifierForItem:(NSUInteger)i
{
  return [NSString stringWithFormat: @"TRHeader.%@.%@.%lu", _kinds[i], _prefix, (unsigned long)i];
}

/* keep-row, and the header would be a row inside this window. */
- (BOOL)tr_keepsEmptyRowIn:(NSWindow *)w
{
#ifdef GNUSTEP
  return _keepsRow && ![w respondsToSelector: @selector(setGSThemeTitlebarHeaderView:)];
#else
  (void)w;
  return NO;
#endif
}

/* As wide as nothing, and as tall as a button in the bar. A plain view:
   no focus, nothing to read out, nothing for an overflow menu. */
- (NSToolbarItem *)tr_emptyRowItem:(NSString *)ident
{
  CGFloat tall = 0;
  if (_rowSample != nil)
    {
      [_rowSample.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
      tall = ceil(_rowSample.node.layoutFrame.height);
    }
  NSSize size = NSMakeSize(1, MAX(tall, (CGFloat)1));
  NSToolbarItem *it = [[NSToolbarItem alloc] initWithItemIdentifier: ident];
  [it setLabel: @""];
  [it setPaletteLabel: @""];
  [it setView: [[NSView alloc] initWithFrame: NSMakeRect(0, 0, size.width, size.height)]];
  [it setMinSize: size];
  [it setMaxSize: size];
  return it;
}

- (void)tr_install
{
  NSWindow *w = [self window];
  if (w == nil) return;
  [self tr_uninstall];
  _order = [self tr_placedIdentifiers];
  _titlebarItem = nil;
  /* Each item at its natural size, its styles applied. */
  CGFloat tallest = 0;
  for (NSView *item in _items)
    if ([item isKindOfClass: [TRBoxView class]])
      {
        TRBoxView *wrap = (TRBoxView *)item;
        [wrap.node layoutWithAvailableSize: TRSizeMake(NAN, NAN)];
        TRRect f = wrap.node.layoutFrame;
        [wrap setFrame: NSMakeRect(0, 0, ceil(f.width), ceil(f.height))];
        [wrap layoutTrellis];
        tallest = MAX(tallest, ceil(f.height));
      }
  /* A button Trellis draws (a styled one: the fallback pack's primary)
     is as tall as the bar's other items, which the theme draws at its
     toolbar height; at its own size it sat small beside them (Mail's
     Send under Adwaita without a pack). */
  for (NSView *item in _items)
    {
      NSView *inner = [[item subviews] firstObject];
      if (![item isKindOfClass: [TRBoxView class]] || ![inner isKindOfClass: [NSButton class]]
          || ![[(NSButton *)inner cell] isKindOfClass: [TRFlatButtonCell class]]
          || NSHeight([item frame]) >= tallest) continue;
      TRBoxView *wrap = (TRBoxView *)item;
      [wrap setStyleDeclarations: @"align-items: stretch"];
      [wrap setFrame: NSMakeRect(0, 0, NSWidth([wrap frame]), tallest)];
      [wrap layoutTrellis];
    }
  /* A theme that puts the whole header in its title bar (a header bar,
     an extended title bar) takes it as one view; NO keeps the toolbar. */
  if ([w respondsToSelector: @selector(setGSThemeTitlebarHeaderView:)] && [_items count] > 0)
    {
      TRHeaderBarView *bar = [self tr_makeHeaderBar];
      if ([(id<TRThemeWindowHooks>)w setGSThemeTitlebarHeaderView: bar])
        {
          _headerBar = bar;
          [self tr_setItemsManageKeyLoops: NO];
          [[self tr_rootBox] performSelector: @selector(recalculateTrellisKeyViewLoop) withObject: nil afterDelay: 0];
          if (_title && !_titleItem) [w setTitle: _title];
          [self tr_claimWindowSubtitle: w];
          _installed = w;
          return;
        }
      for (int g = 0; g < 3; g++)
        for (NSView *v in bar->_groups[g]) [v removeFromSuperview];
    }
  /* A theme that hosts a view in its title bar may take the search (it
     says NO when it can't: no caption to host it); otherwise the search
     stays in the toolbar. */
  if ([w respondsToSelector: @selector(setGSThemeTitlebarAccessoryView:)])
    for (NSUInteger i = 0; i < [_items count]; i++)
      if ([_kinds[i] isEqualToString: @"search"]
          && [(id<TRThemeWindowHooks>)w setGSThemeTitlebarAccessoryView: _items[i]])
        {
          _titlebarItem = _items[i];
          NSMutableArray *o = [_order mutableCopy];
          [o removeObject: [self tr_identifierForItem: i]];
          _order = o;
          break;
        }
  /* The items join the document's loop, not loops of their own; it's
     rebuilt once the toolbar holds them. */
  [self tr_setItemsManageKeyLoops: NO];
  [[self tr_rootBox] performSelector: @selector(recalculateTrellisKeyViewLoop) withObject: nil afterDelay: 0];
  /* No items left (a header whose commands went to a footer, or one
     that has none): the title and subtitle only, no empty command bar. */
  if ([_order count] == 0 && ![self tr_keepsEmptyRowIn: w])
    {
      if (_title && !_titleItem) [w setTitle: _title];
      [self tr_claimWindowSubtitle: w];
      _installed = w;
      return;
    }
  /* keep-row: one item with nothing in it holds the row open. */
  if ([_order count] == 0) _order = @[ [NSString stringWithFormat: @"%@%@", kTRRowItemPrefix, _prefix] ];
  /* Decided before the toolbar exists: GNUstep asks the delegate for its
     items as soon as it's set. */
  _native = [[TRRolePack headerItemsForActiveTheme] isEqualToString: @"native"];
  _relays = [NSMutableDictionary dictionary];
  BOOL anyNative = NO;
  if (_native)
    for (NSView *item in _items)
      if (TRButtonIconName(TRHeaderItemButton(item), NULL)) anyNative = YES;
  _nativeShown = anyNative;
  _toolbar = [[NSToolbar alloc] initWithIdentifier: [@"TRHeader." stringByAppendingString: _prefix]];
  [_toolbar setDelegate: self];
  [_toolbar setAllowsUserCustomization: NO];
  [_toolbar setAutosavesConfiguration: NO];
  /* Native items show the toolbar's own caption under the icon. */
  [_toolbar setDisplayMode: anyNative ? NSToolbarDisplayModeIconAndLabel : NSToolbarDisplayModeIconOnly];
  TRSetWindowToolbar(w, _toolbar);
  if (_title && !_titleItem) [w setTitle: _title];
  [self tr_claimWindowSubtitle: w];
  _installed = w;
  /* The toolbar moves items into its own overflow and back as the window
     narrows and widens: the key loop follows. */
  [[NSNotificationCenter defaultCenter] addObserver: self selector: @selector(tr_toolbarWindowDidResize:)
                                               name: NSWindowDidResizeNotification object: w];
}

- (void)tr_toolbarWindowDidResize:(NSNotification *)n
{
  (void)n;
  _focusAtResize = [self tr_focusOwner: [_installed firstResponder]];
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(tr_toolbarResizeSettled) object: nil];
  [self performSelector: @selector(tr_toolbarResizeSettled) withObject: nil afterDelay: 0];
}

/* What has the keyboard: a field editor stands for the field it edits
   now (one editor is shared, so its identity says nothing). */
- (id)tr_focusOwner:(id)r
{
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) return [(NSText *)r delegate];
  return r;
}

/* The header item holding this responder (a field editor counts as its
   field), or NSNotFound. */
- (NSUInteger)tr_itemIndexForResponder:(id)r
{
  if ([r isKindOfClass: [NSText class]] && [(NSText *)r isFieldEditor]) r = [(NSText *)r delegate];
  if (![r isKindOfClass: [NSView class]]) return NSNotFound;
  for (NSUInteger i = 0; i < [_items count]; i++)
    if ([(NSView *)r isDescendantOf: _items[i]]) return i;
  return NSNotFound;
}

/* The view in a shown item that takes the keyboard, or nil. */
- (NSView *)tr_keyViewInShownItem:(NSView *)item
{
  NSWindow *w = _installed;
  if ([item window] != w || [item isHiddenOrHasHiddenAncestor] || ![self tr_toolbarShowsItem: item]) return nil;
  NSRect vis = [item visibleRect];
  if (NSWidth(vis) < 1 || NSHeight(vis) < 1) return nil;
  NSMutableArray *queue = [NSMutableArray arrayWithObject: item];
  while ([queue count])
    {
      NSView *v = queue[0];
      [queue removeObjectAtIndex: 0];
      if ([v acceptsFirstResponder] && ![v isHiddenOrHasHiddenAncestor]) return v;
      [queue addObjectsFromArray: [v subviews]];
    }
  return nil;
}

/* After the window resized: the key loop follows what the toolbar now
   shows, and if the toolbar just put the focused item into its overflow,
   where nothing shows it, the keyboard moves to the next item it shows,
   in the loop's order, else on to what follows the header (the body).
   Only when focus is where it was at the resize: a change made since
   (by the app or the user) is left alone. */
- (void)tr_toolbarResizeSettled
{
  NSWindow *w = _installed;
  id fr = [w firstResponder];
  id owner = [self tr_focusOwner: fr];
  id before = _focusAtResize;
  _focusAtResize = nil;
  /* The same control as at the resize, compared by what the editor
     edits now, not by the editor; and it still belongs to an item. */
  NSUInteger i = (w != nil && owner != nil && owner == before) ? [self tr_itemIndexForResponder: owner] : NSNotFound;
  /* Out of the window (GNUstep's overflow detaches it) or not among the
     toolbar's visible items. */
  BOOL stranded = i != NSNotFound && !([_items[i] window] == w && [self tr_toolbarShowsItem: _items[i]]);
  /* The toolbar may have moved the search into its overflow or back. */
  [self tr_queuePresentationCheck];
  if (!stranded)
    {
      [self tr_keyItemsMayHaveChanged];
      return;
    }
  NSView *gone = _items[i];
  /* The loop first, now, so what follows the header skips the hidden items. */
  TRBoxView *root = [self tr_rootBox];
  if (root != nil)
    {
      [NSObject cancelPreviousPerformRequestsWithTarget: root selector: @selector(recalculateTrellisKeyViewLoop) object: nil];
      [root recalculateTrellisKeyViewLoop];
    }
  /* A refusal (the editor won't end editing: a validation failed) is
     final: nothing further is tried, the nil fallback included. */
  for (NSUInteger k = i + 1; k < [_items count]; k++)
    {
      NSView *next = [self tr_keyViewInShownItem: _items[k]];
      if (next == nil) continue;
      if ([w makeFirstResponder: next] || [w firstResponder] == fr) return;
    }
  /* Past the header: what Tab from its last shown item reaches. */
  NSArray *shown = [self trellisInstalledKeyViewItems];
  NSView *from = nil;
  for (NSView *it in [shown reverseObjectEnumerator])
    if ([_items indexOfObjectIdenticalTo: it] < i) { from = [self tr_keyViewInShownItem: it]; if (from) break; }
  /* Bounded: raw -nextKeyView steps, at most 64, stopping where the
     walk started (a loop with no eligible view past the header). Not
     -nextValidKeyView: libs-gui's loops until it finds a valid view or
     comes back to the receiver, so a chain that cycles without the
     receiver would never return. */
  NSView *start = from ?: [w contentView];
  NSView *v = [start nextKeyView];
  for (int guard = 0; v != nil && v != start && guard < 64; guard++, v = [v nextKeyView])
    {
      if ([v isDescendantOf: gone] || [self tr_itemIndexForResponder: v] != NSNotFound) continue;
      if (![v canBecomeKeyView]) continue;
      NSRect vis = [v visibleRect];
      if ([v window] != w || [v isHiddenOrHasHiddenAncestor] || NSWidth(vis) < 1 || NSHeight(vis) < 1) continue;
      if ([w makeFirstResponder: v] || [w firstResponder] == fr) return;
    }
  /* Nothing shown takes it: the window, so no hidden control keeps it.
     makeFirstResponder: asks the current responder to resign, so an
     editor that refuses keeps the keyboard; nothing is forced. */
  if ([w firstResponder] == fr) [w makeFirstResponder: nil];
}

/* In the toolbar placement, whether the toolbar shows this item (not
   in its own overflow); YES for an item it doesn't hold. */
- (BOOL)tr_toolbarShowsItem:(NSView *)item
{
  if (_toolbar == nil || _headerBar != nil || [_installed toolbar] != _toolbar) return YES;
  NSUInteger i = [_items indexOfObjectIdenticalTo: item];
  if (i == NSNotFound) return YES;
  NSString *ident = [self tr_identifierForItem: i];
  if (![_order containsObject: ident]) return YES;
  if (![_toolbar respondsToSelector: @selector(visibleItems)]) return YES;
  for (NSToolbarItem *it in [_toolbar visibleItems])
    if ([[it itemIdentifier] isEqualToString: ident]) return YES;
  return NO;
}

/* A view the user can see and type in now: in a shown window, not
   hidden, with some area showing, and not in the toolbar's overflow. */
- (BOOL)tr_itemShowsField:(NSView *)item field:(NSView *)f
{
  NSWindow *w = [f window];
  if (f == nil || w == nil || ![w isVisible] || [f isHiddenOrHasHiddenAncestor]) return NO;
  NSRect v = [f visibleRect];
  if (NSWidth(v) < 1 || NSHeight(v) < 1) return NO;
  return [self tr_toolbarShowsItem: item];
}

/* The window shows this header's subtitle, or none: a header without one
   doesn't leave the subtitle an earlier header set (with the title in the
   header's first item, the item shows it and the window none). */
- (void)tr_claimWindowSubtitle:(NSWindow *)w
{
  NSString *s = _titleItem ? nil : _subtitle;
  TRSetWindowSubtitle(w, s);
  objc_setAssociatedObject(w, &kTRSubtitleOwnerKey,
                           [s length] ? [NSValue valueWithPointer: (__bridge void *)self] : nil,
                           OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/* The groups in visual order: start (before the first flexible space),
   center (slot="center"), end; reversed for right to left. */
- (TRHeaderBarView *)tr_makeHeaderBar
{
  _forBar = YES;
  NSArray *ids = [self tr_identifiersMirrored: _rightToLeft];
  _forBar = NO;
  NSMutableDictionary *byId = [NSMutableDictionary dictionary];
  NSMutableSet *centerIds = [NSMutableSet set];
  for (NSUInteger i = 0; i < [_items count]; i++)
    {
      NSString *ident = [self tr_identifierForItem: i];
      byId[ident] = _items[i];
      if ([self tr_isCenterItem: i]) [centerIds addObject: ident];
    }
  NSMutableArray *start = [NSMutableArray array], *center = [NSMutableArray array], *end = [NSMutableArray array];
  BOOL pastFlex = NO;
  for (NSString *ident in ids)
    {
      if ([ident isEqualToString: NSToolbarFlexibleSpaceItemIdentifier]) { pastFlex = YES; continue; }
      NSView *v = byId[ident];
      if (v == nil) continue;
      if ([centerIds containsObject: ident]) [center addObject: v];
      else [pastFlex ? end : start addObject: v];
    }
  TRHeaderBarView *bar = [[TRHeaderBarView alloc] initWithGroups: @[ start, center, end ]];
  bar->_owner = self;
  NSMutableArray *kinds = [NSMutableArray array], *slots = [NSMutableArray array];
  for (NSView *v in [bar items])
    {
      NSUInteger i = [_items indexOfObjectIdenticalTo: v];
      [kinds addObject: i == NSNotFound ? @"" : _kinds[i]];
      [slots addObject: i == NSNotFound ? @"" : _slots[i]];
    }
  bar->_kinds = kinds;
  bar->_slots = slots;
  NSMutableArray *prim = [NSMutableArray array];
  for (NSUInteger i = 0; i < [kinds count]; i++)
    {
      NSView *v = [bar items][i];
      if ([kinds[i] isEqualToString: @"primary"]) [prim addObject: v];
      if (_searchAuto && [kinds[i] isEqualToString: @"search"]) bar->_autoField = v;
      if (_searchAuto && [kinds[i] isEqualToString: @"search-button"]) bar->_autoButton = v;
    }
  if (bar->_autoField == nil || bar->_autoButton == nil) bar->_autoField = bar->_autoButton = nil;
  bar->_primaries = prim;
  [bar tr_installOverflow];
  NSSize n = [bar naturalSize];
  [bar setFrame: NSMakeRect(0, 0, n.width, n.height)];
  return bar;
}

- (void)tr_uninstall
{
  if (_installed != nil)
    [[NSNotificationCenter defaultCenter] removeObserver: self name: NSWindowDidResizeNotification object: _installed];
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(tr_keyItemsMayHaveChanged) object: nil];
  [NSObject cancelPreviousPerformRequestsWithTarget: self selector: @selector(tr_toolbarResizeSettled) object: nil];
  _focusAtResize = nil;
  if (_searchPanel != nil) [_searchPanel tr_close];
  _searchBoxSize = NSZeroSize;   /* a theme or scale may change before it's next shown */
  _searchHomeSize = NSZeroSize;
  NSWindow *w = _installed;
  if (w != nil && [objc_getAssociatedObject(w, &kTRSubtitleOwnerKey) pointerValue] == (__bridge void *)self)
    {
      objc_setAssociatedObject(w, &kTRSubtitleOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      TRSetWindowSubtitle(w, nil);
    }
  /* Only a toolbar this header put there: with none (a title-only
     header), nil == nil cleared the window's toolbar while its content
     view was being removed, and a theme that tiles its decoration then
     (Adwaita) converted rects across the half-removed tree. */
  if (w != nil && _toolbar != nil && [w toolbar] == _toolbar) TRSetWindowToolbar(w, nil);
  if (w != nil && _titlebarItem != nil && [w respondsToSelector: @selector(setGSThemeTitlebarAccessoryView:)])
    [(id<TRThemeWindowHooks>)w setGSThemeTitlebarAccessoryView: nil];
  _titlebarItem = nil;
  if (_headerBar != nil)
    {
      /* The bar stops watching its items before anything here moves them,
         takes back a field the search panel still holds, and lets them go;
         then the theme lets the bar go. */
      [_headerBar tr_retire];
      if (w != nil && [w respondsToSelector: @selector(setGSThemeTitlebarHeaderView:)])
        [(id<TRThemeWindowHooks>)w setGSThemeTitlebarHeaderView: nil];
      _headerBar = nil;
    }
  _relays = nil;
  [self tr_setItemsManageKeyLoops: YES];
  [_toolbar setDelegate: nil];
  _toolbar = nil;
  _installed = nil;
}

/* Its items' key equivalents. A native item's button isn't in the
   window's view tree, so its key equivalent comes through the document's root box (TRBoxView
   -performKeyEquivalent:): this header view is hidden, and AppKit offers
   hidden views none. */
- (BOOL)tr_performItemKeyEquivalent:(NSEvent *)event
{
  NSUInteger mask = NSEventModifierFlagShift | NSEventModifierFlagControl
                  | NSEventModifierFlagOption | NSEventModifierFlagCommand;
  for (TRHeaderItemRelay *r in [_relays allValues])
    {
      NSButton *b = r.button;
      NSString *k = [b keyEquivalent];
      if ([k length] == 0 || ![b isEnabled]) continue;
      if ([[event charactersIgnoringModifiers] isEqualToString: k]
          && ([event modifierFlags] & mask) == ([b keyEquivalentModifierMask] & mask))
        {
          [r press: self];
          return YES;
        }
    }
  /* The others are in the toolbar or the title bar: in the window, but
     not in its content view, which is all that's asked. */
  NSView *content = [_installed contentView];
  if (content != nil)
    for (NSView *item in [_items copy])
      if ([item window] == _installed && ![item isDescendantOf: content]
          && [item performKeyEquivalent: event]) return YES;
  return NO;
}

- (BOOL)tr_hasNativeItems { return [_relays count] > 0; }

/* ---- NSToolbarDelegate ---- */

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)ident
 willBeInsertedIntoToolbar:(BOOL)flag
{
  (void)toolbar; (void)flag;
  if ([ident hasPrefix: kTRRowItemPrefix]) return [self tr_emptyRowItem: ident];
  NSArray *parts = [ident componentsSeparatedByString: @"."];
  if ([parts count] != 4 || ![parts[0] isEqualToString: @"TRHeader"] || ![parts[2] isEqualToString: _prefix]) return nil;
  NSUInteger i = (NSUInteger)[parts[3] integerValue];
  if (i >= [_items count]) return nil;
  NSView *v = _items[i];
  NSToolbarItem *it = [[NSToolbarItem alloc] initWithItemIdentifier: ident];
  NSButton *nb = _native ? TRHeaderItemButton(v) : nil;
  BOOL mirrored = NO;
  NSString *icon = TRButtonIconName(nb, &mirrored);
  if (icon != nil)
    {
      /* header-items="native": the icon at the toolbar's size, the title
         as its caption, a press of the button as its action. */
      CGFloat size = [[TRMarkupDocument builtinCustomProperties][@"--tr-header-icon-size"] doubleValue];
      NSImage *img = TRIconImage(icon, size > 0 ? size : 24, mirrored);
      TRHeaderItemRelay *relay = [TRHeaderItemRelay new];
      relay.button = nb;
      _relays[ident] = relay;
      [it setLabel: [nb title] ?: @""];
      [it setPaletteLabel: [nb title] ?: @""];
      if (img) [it setImage: img];
      [it setTarget: relay];
      [it setAction: @selector(press:)];
      [it setEnabled: [nb isEnabled]];
      NSString *tip = [nb tr_toolTip] ?: [nb toolTip];
      if ([tip length]) [it setToolTip: tip];
      if ([it respondsToSelector: @selector(setVisibilityPriority:)] && [_kinds[i] isEqualToString: @"primary"])
        [it setVisibilityPriority: NSToolbarItemVisibilityPriorityHigh];
      return it;
    }
  NSView *inner = [[v subviews] firstObject];
  NSString *label = [inner isKindOfClass: [NSButton class]] ? [(NSButton *)inner title]
                  : ([inner isKindOfClass: [NSTextField class]] ? [[(NSTextField *)inner cell] placeholderString] : nil);
  /* With native items the bar shows captions: a custom view (the search)
     keeps its label for the overflow menu only. */
  if (_native && _nativeShown)
    {
      [it setPaletteLabel: label ?: @""];
      [it setLabel: @""];
    }
  else
    [it setLabel: label ?: @""];
  [it setView: v];
  if ([_kinds[i] isEqualToString: @"search"] && _searchFieldItem != nil)
    {
      /* The toolbar's overflow menu entry for the search: it opens the
         search (the panel), titled even when the bar shows no captions. */
      NSString *title = [label length] ? label
        : [[NSBundle bundleForClass: [TRWindowHeader class]] localizedStringForKey: @"Search" value: @"Search" table: @"Trellis"];
      NSMenuItem *mi = [[NSMenuItem alloc] initWithTitle: title action: @selector(tr_searchFromOverflowMenu:) keyEquivalent: @""];
      [mi setTarget: self];
      [it setMenuFormRepresentation: mi];
    }
#ifdef GNUSTEP
  /* Its natural size, with one device pixel of width slack in the
     maximum: at a 2x user scale GNUstep's toolbar rounded a fixed-width
     item out of its clip after laying out the flexible spaces (fun-themes'
     patch, checked at 1, 1.25, 1.5 and 2x, regular and compact). */
  NSSize fs = [v frame].size;
  NSSize maximum = fs;
  CGFloat scale = MAX((CGFloat)1, [(_installed ?: [self window]) userSpaceScaleFactor]);
  maximum.width += 1.0 / scale;
  [it setMinSize: fs];
  [it setMaxSize: maximum];
  /* libs-gui keeps it (its toolbar ignores it); a theme drawing the bar
     can overflow by it, as Cocoa does: the search first, the primary last. */
  if ([it respondsToSelector: @selector(setVisibilityPriority:)])
    {
      if ([_kinds[i] isEqualToString: @"primary"]) [it setVisibilityPriority: NSToolbarItemVisibilityPriorityHigh];
      else if ([_kinds[i] isEqualToString: @"search"]) [it setVisibilityPriority: NSToolbarItemVisibilityPriorityLow];
    }
#else
  [v setTranslatesAutoresizingMaskIntoConstraints: NO];
  [v removeConstraints: [v constraints]];   /* a header put up again */
  /* In a narrow window the bar overflows from the end: keep what the
     window is for (primary) and give up the search first. */
  if ([_kinds[i] isEqualToString: @"primary"]) [it setVisibilityPriority: NSToolbarItemVisibilityPriorityHigh];
  else if ([_kinds[i] isEqualToString: @"search"]) [it setVisibilityPriority: NSToolbarItemVisibilityPriorityLow];
  [[v.widthAnchor constraintEqualToConstant: NSWidth([v frame])] setActive: YES];
  [[v.heightAnchor constraintEqualToConstant: NSHeight([v frame])] setActive: YES];
#endif
  return it;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return _order ?: @[];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
  (void)toolbar;
  return _order ?: @[];
}

@end
