/* TRContextMenu.m - see TRContextMenu.h.

   A menu is built when it opens: gnustep-gui gives each NSMenu two windows,
   and a list has one per row on screen.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRContextMenu+Internal.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRTableView.h"
#import "TRPress.h"
#import "TRMarkup+Internal.h"

BOOL gTRContextMenus = NO;
static void TROpenUnder(NSMenu *menu, NSView *view, NSRect at);

@interface TRTableView (TRContextMenu)
- (NSView *)tr_keyboardRowView;
@end

@interface TRMenuUse : NSObject
{
@public
  TRMarkupElement *element;
  __weak id owner;
}
@end
@implementation TRMenuUse
@end

/* Main thread, as every box. */
static NSMapTable<NSView *, TRMenuUse *> *gUses;
static __weak NSView *gClicked;

void TRContextMenuSet(NSView *view, TRMarkupElement *menu, id owner)
{
  if (gUses == nil) gUses = [NSMapTable weakToStrongObjectsMapTable];
  gTRContextMenus = YES;
  TRMenuUse *u = [TRMenuUse new];
  u->element = menu;
  u->owner = owner;
  [gUses setObject: u forKey: view];
}

/* The nearest of view and what's around it with a menu=. */
static NSView *TRMenuHolder(NSView *view)
{
  if (!gTRContextMenus) return nil;
  while (view != nil && [gUses objectForKey: view] == nil) view = [view superview];
  return view;
}

static NSString *TRKeyText(id key)
{
  return key == nil || [key isKindOfClass: [NSString class]] ? key : [key description];
}

NSString *TRContextMenuRowKey(NSView *clicked)
{
  NSString *arg = nil;
  for (NSView *v = clicked; arg == nil && v != nil; v = [v superview])
    {
      arg = TRKeyText(TREachKeyForView(v));
      if (arg != nil || ![v isKindOfClass: [TRVirtualBox class]]) continue;
      TRVirtualBox *list = (TRVirtualBox *)v;
      NSInteger i = [list indexOfItemView: clicked];
      if (i != NSNotFound && i >= 0 && [list.dataSource respondsToSelector: @selector(virtualBox:keyForItemAtIndex:)])
        arg = TRKeyText([list.dataSource virtualBox: list keyForItemAtIndex: i]);
    }
  return arg;
}

static NSString *TRArgumentFor(NSView *holder, NSView *clicked)
{
  return [holder tr_actionArgument] ?: [holder tr_dataValueForName: @"key"] ?: TRContextMenuRowKey(clicked);
}

@implementation TRContextMenu

+ (NSView *)clickedView { return gClicked; }

+ (NSMenu *)menuForView:(NSView *)view
{
  NSView *holder = TRMenuHolder(view);
  TRMenuUse *u = holder ? [gUses objectForKey: holder] : nil;
  NSArray *more = TRPressMenuItems(view);
  if (u == nil && [more count] == 0) return nil;
  gClicked = view;
  NSMenu *m = [[NSMenu alloc] initWithTitle: @""];
  if (u == nil)
    {
      for (NSMenuItem *mi in more) [m addItem: mi];
      return m;
    }
  NSString *arg = TRArgumentFor(holder, view);
  for (NSMenuItem *mi in TRMenuItemsFrom(u->element, u->owner))
    {
      if ([mi representedObject] == nil && ![mi isSeparatorItem]) [mi setRepresentedObject: arg];
      [m addItem: mi];
    }
  if ([more count]) [m addItem: [NSMenuItem separatorItem]];
  for (NSMenuItem *mi in more) [m addItem: mi];
  return m;
}

+ (NSMenu *)menuWithIdentifier:(NSString *)ident forView:(NSView *)view owner:(id)owner argument:(NSString *)argument
{
  TRMarkupElement *e = TRMenuForCode(ident, view);
  if (e == nil) return nil;
  NSString *why = TRMenuProblem(e);
  if (why) { NSLog(@"Trellis: <menu id=\"%@\">: %@", ident, why); return nil; }
  NSMenu *m = [[NSMenu alloc] initWithTitle: @""];
  for (NSMenuItem *mi in TRMenuItemsFrom(e, owner))
    {
      if ([mi representedObject] == nil && ![mi isSeparatorItem]) [mi setRepresentedObject: argument];
      [m addItem: mi];
    }
  return m;
}

+ (BOOL)openMenu:(NSMenu *)menu fromView:(NSView *)view { return [self tr_open: menu at: [view visibleRect] in: view]; }

+ (BOOL)openMenu:(NSMenu *)menu atPoint:(NSPoint)point inView:(NSView *)view
{
  return [self tr_open: menu at: NSMakeRect(point.x, point.y, 1, 1) in: view];
}

+ (BOOL)tr_open:(NSMenu *)menu at:(NSRect)at in:(NSView *)view
{
  if ([view window] == nil || [menu numberOfItems] == 0) return NO;
  gClicked = view;
  gTRContextMenus = YES;   /* boxes pass it their keys */
  TROpenUnder(menu, view, at);
  return YES;
}

@end

/* ---- From the keyboard ---- */

#ifdef GNUSTEP
BOOL TRMenuChoosable(NSMenu *m, NSInteger i)
{
  if (i <= 0 || i >= [m numberOfItems]) return NO;
  NSMenuItem *mi = (NSMenuItem *)[m itemAtIndex: i];
  return ![mi isSeparatorItem] && [mi isEnabled];
}

NSInteger TRMenuKey(NSMenu *m, NSEvent *event)
{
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
        if (TRMenuChoosable(m, j)) { [mv setHighlightedItemIndex: j]; break; }
      return NSNotFound;
    }
  if (c == NSCarriageReturnCharacter || c == NSEnterCharacter || c == NSNewlineCharacter || c == ' ')
    return TRMenuChoosable(m, i) ? i : -1;
  return c == 0x1b ? -1 : NSNotFound;   /* any other key: swallowed */
}

static NSPopUpButtonCell *gOpen;
static __weak NSWindow *gOpenWindow;
static __weak NSResponder *gOpenResponder;

@interface TRContextMenuWatcher : NSObject
@end
@implementation TRContextMenuWatcher
+ (void)windowDidUpdate:(NSNotification *)note
{
  (void)note;
  if ([gOpenWindow firstResponder] != gOpenResponder) TRContextMenuClose();
}
+ (void)windowDidResignKey:(NSNotification *)note { (void)note; TRContextMenuClose(); }
@end

void TRContextMenuClose(void)
{
  if (gOpen == nil) return;
  NSPopUpButtonCell *pc = gOpen;
  gOpen = nil;
  [[NSNotificationCenter defaultCenter] removeObserver: [TRContextMenuWatcher class]];
  if ([[[[pc menu] menuRepresentation] window] isVisible]) [pc dismissPopUp];
}

BOOL TRContextMenuTakesKey(NSEvent *event, NSWindow *window)
{
  if (gOpen == nil || window != gOpenWindow || [event type] != NSEventTypeKeyDown) return NO;
  NSMenu *m = [gOpen menu];
  if (![[[m menuRepresentation] window] isVisible]) { TRContextMenuClose(); return NO; }
  NSInteger chosen = TRMenuKey(m, event);
  if (chosen == NSNotFound) return YES;
  TRContextMenuClose();
  if (chosen > 0) [m performActionForItemAtIndex: chosen];
  return YES;
}

/* gnustep-gui lets a pop-up go off the side of the screen. Below what
   opened it, else above, else as far in as it goes. */
static void TRKeepOnScreen(NSWindow *w, NSRect from, NSScreen *screen)
{
  NSRect all = [screen visibleFrame], f = [w frame];
  if (NSWidth(all) <= 0 || NSHeight(all) <= 0) return;
  NSPoint p = NSMakePoint(NSMinX(f), NSMinY(from) - NSHeight(f));
  if (p.y < NSMinY(all) && NSMaxY(from) + NSHeight(f) <= NSMaxY(all)) p.y = NSMaxY(from);
  p.y = MAX(NSMinY(all), MIN(p.y, NSMaxY(all) - NSHeight(f)));
  p.x = MAX(NSMinX(all), MIN(p.x, NSMaxX(all) - NSWidth(f)));
  if (!NSEqualPoints(p, f.origin)) [w setFrameOrigin: p];
}

static void TROpenUnder(NSMenu *menu, NSView *view, NSRect at)
{
  TRContextMenuClose();
  [menu update];   /* the owner validates */
  NSPopUpButtonCell *pc = [[NSPopUpButtonCell alloc] initTextCell: @"" pullsDown: YES];
  [[pc menu] setAutoenablesItems: NO];
  [pc addItemWithTitle: @""];
  for (NSMenuItem *mi in [menu itemArray]) [[pc menu] addItem: [mi copy]];
  [pc setPreferredEdge: [view isFlipped] ? NSMaxYEdge : NSMinYEdge];
  gOpen = pc;
  gOpenWindow = [view window];
  gOpenResponder = [gOpenWindow firstResponder];
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  [nc addObserver: [TRContextMenuWatcher class] selector: @selector(windowDidUpdate:)
             name: NSWindowDidUpdateNotification object: gOpenWindow];
  [nc addObserver: [TRContextMenuWatcher class] selector: @selector(windowDidResignKey:)
             name: NSWindowDidResignKeyNotification object: gOpenWindow];
  [pc attachPopUpWithFrame: at inView: view];
  NSRect from = [view convertRect: at toView: nil];
  from.origin = [gOpenWindow convertBaseToScreen: from.origin];
  TRKeepOnScreen([(NSMenuView *)[[pc menu] menuRepresentation] window], from, [gOpenWindow screen]);
  for (NSInteger j = 1; j < [[pc menu] numberOfItems]; j++)
    if (TRMenuChoosable([pc menu], j)) { [(NSMenuView *)[[pc menu] menuRepresentation] setHighlightedItemIndex: j]; break; }
}
#else
void TRContextMenuClose(void) {}
BOOL TRContextMenuTakesKey(NSEvent *event, NSWindow *window) { (void)event; (void)window; return NO; }
static void TROpenUnder(NSMenu *menu, NSView *view, NSRect r)
{
  [menu popUpMenuPositioningItem: nil atLocation: NSMakePoint(NSMinX(r), [view isFlipped] ? NSMaxY(r) : NSMinY(r)) inView: view];
}
#endif

BOOL TRContextMenuFromKey(NSEvent *event, NSWindow *window)
{
  if (!gTRContextMenus) return NO;
  NSString *cs = [event charactersIgnoringModifiers];
  unichar c = [cs length] == 1 ? [cs characterAtIndex: 0] : 0;
  NSEventModifierFlags m = [event modifierFlags] & (NSEventModifierFlagShift | NSEventModifierFlagControl
                                                    | NSEventModifierFlagOption | NSEventModifierFlagCommand);
  if (!(c == NSMenuFunctionKey && m == 0) && !(c == NSF10FunctionKey && m == NSEventModifierFlagShift)) return NO;
  id fr = [window firstResponder];
  if (![fr isKindOfClass: [NSView class]]) return NO;
  NSView *view = fr;
  if ([view isKindOfClass: [TRTableView class]])
    view = [(TRTableView *)view tr_keyboardRowView] ?: view;
  NSMenu *menu = [TRContextMenu menuForView: view];
  if (menu == nil) return NO;
  TROpenUnder(menu, view, [view visibleRect]);
  return YES;
}
