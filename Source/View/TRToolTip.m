/* TRToolTip.m - tooltip= and bind-tooltip= (0.18): -[NSView tr_toolTip].

   A tooltip's rect is fixed where it was added, so a view that has one
   adds it again when its size changes, as AppKit asks. The text is asked
   for as it shows, so a new one needs no new rect.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB. */
#import "TRToolTip.h"
#import "TRBoxView.h"

BOOL gTRToolTips = NO;

@interface TRToolTip : NSObject
{
@public
  NSString *text;
  BOOL placed, waiting;
  NSToolTipTag tag;
  NSSize size;               /* the view's, when the rect was added */
  __weak NSWindow *window;
}
@end

/* By view: one is set before the view is in a box, so before it has a
   node. Main thread, as every box. */
static NSMapTable<NSView *, TRToolTip *> *gTips;
static void TRPlace(NSView *view, TRToolTip *t);

@implementation TRToolTip
- (void)tr_tryAgain:(NSView *)view
{
  waiting = NO;
  if ([gTips objectForKey: view] == self && !placed) TRPlace(view, self);
}

- (NSString *)view:(NSView *)view stringForToolTip:(NSToolTipTag)t point:(NSPoint)p userData:(void *)data
{
  (void)view; (void)t; (void)p; (void)data;
  return text;
}
@end

static void TRTake(NSView *view, TRToolTip *t)
{
  if (t->placed) [view removeToolTip: t->tag];
  t->placed = NO;
}

static void TRPlace(NSView *view, TRToolTip *t)
{
  TRTake(view, t);
  t->size = [view bounds].size;
  t->window = [view window];
  if (t->size.width <= 0 || t->size.height <= 0) return;
  t->tag = [view addToolTipRect: [view bounds] owner: t userData: NULL];
  t->placed = t->tag != -1;
  /* gnustep-gui takes none while a tooltip, anywhere, is about to show. */
  if (!t->placed && !t->waiting)
    {
      t->waiting = YES;
      [t performSelector: @selector(tr_tryAgain:) withObject: view afterDelay: 1];
    }
}

void TRToolTipPlaced(NSView *view)
{
  TRToolTip *t = [gTips objectForKey: view];
  if (t != nil && !(t->placed && NSEqualSizes(t->size, [view bounds].size) && t->window == [view window])) TRPlace(view, t);
}

@implementation NSView (TrellisToolTip)

- (NSString *)tr_toolTip
{
  TRToolTip *t = [gTips objectForKey: self];
  return t ? t->text : nil;
}

- (void)tr_setToolTip:(NSString *)text
{
  TRToolTip *t = [gTips objectForKey: self];
  NSString *was = t ? t->text : nil;
  if ([text length] == 0) text = nil;
  if (text == was || [text isEqualToString: was]) return;
  if (text == nil)
    {
      TRTake(self, t);
      [gTips removeObjectForKey: self];
    }
  else if (t == nil)
    {
      if (gTips == nil) gTips = [NSMapTable weakToStrongObjectsMapTable];
      gTRToolTips = YES;
      t = [TRToolTip new];
      t->text = [text copy];
      [gTips setObject: t forKey: self];
      TRPlace(self, t);
    }
  else t->text = [text copy];
#ifndef GNUSTEP
  /* The accessible description, unless the app gave another. */
  NSString *help = [self accessibilityHelp];
  if ([help length] == 0 || [help isEqualToString: was]) [self setAccessibilityHelp: text];
#endif
}

@end
