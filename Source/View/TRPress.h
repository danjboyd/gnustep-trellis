/* TRPress.h - an action on something that isn't a control: action=,
   long-press-action= and <swipe-actions> (since 0.21).

     <row action="open:" long-press-action="rename:" long-press-title="Rename">
       <label bind="name"/>
       <swipe-actions edge="trailing">
         <button action="remove:">Delete</button>
       </swipe-actions>
     </row>

   A <box>, <row>, <column>, <label>, <text> or <image> with any of them is
   a stop for Tab with a focus ring. Space and Return send action=,
   Option-Return long-press-action=, and the context menu (a right click,
   the Menu key, Shift-F10) has the long press and the swipe's buttons
   after the items of the element's own menu=.

   [sender tr_actionArgument] is the element's arg=, else the key of the
   row it's in (an <each key=>'s, a <virtual>'s).

   Not installed: the attributes are the API.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRPRESS_H
#define TRELLIS_TRPRESS_H

#import "TRBoxView.h"

/* What a view does when it's pressed. */
@interface TRPress : NSObject
{
@public
  __weak NSView *view;
  __weak id target;
  BOOL chain;             /* no target: the responder chain */
  SEL action, longPress;  /* NULL: none */
  NSString *longPressTitle;
}
- (void)click;
- (void)pressLong;
/* The mouse. -release: YES for a click here. */
- (void)down:(NSEvent *)event;
- (void)moved:(NSEvent *)event;
- (BOOL)release:(NSEvent *)event;
- (void)cancel;
- (BOOL)isDown;
/* Return, Enter, Space, Option-Return; NO for any other key. */
- (BOOL)key:(NSEvent *)event;
/* For its context menu: none or one. */
- (NSArray<NSMenuItem *> *)menuItems;
@end

/* Whether there are any: boxes ask before they look. */
extern BOOL gTRPresses;
@protocol TRPressing <NSObject>
- (TRPress *)tr_press;
@end
/* What a right click on view adds to the menu: the nearest long press and
   the nearest swipe's buttons. */
NSArray<NSMenuItem *> *TRPressMenuItems(NSView *view);

/* tr_accessibilityActions. */
NSArray<NSString *> *TRActionNames(NSView *view);

@class TRSwipe;
@interface TRActionBox : TRBoxView <TRPressing>
{
  TRPress *_press;
  TRSwipe *_swipe;
  BOOL _off;
}
@property (nonatomic, getter=isEnabled) BOOL enabled;
/* Its <swipe-actions>, once they're in it. */
- (void)tr_addSwipe:(TRBoxView *)panel leading:(BOOL)leading;
- (TRSwipe *)tr_swipe;
@end

@interface TRActionLabel : NSTextField <TRPressing>
{
  TRPress *_press;
}
@end

/* An image view that can be pressed, when -tr_press has something to send. */
@interface TRActionImage : NSImageView <TRPressing>
{
  TRPress *_press;
}
@end

/* The buttons beside a row, seen when it's pulled aside: the row's bounds
   move, and the buttons are just past its edge. */
@interface TRSwipe : NSObject
/* Points it's pulled, above 0 to the left. */
@property (nonatomic, readonly) CGFloat offset;
- (NSArray<NSButton *> *)buttons;      /* the leading ones, then the trailing */
- (void)pullBy:(CGFloat)points;
- (void)letGo;                         /* stays open or closes */
- (void)close:(BOOL)animated;
- (BOOL)wheel:(NSEvent *)event;
@end
/* A press anywhere else closes the open one. */
void TRSwipeCloseOthers(NSView *pressed);
/* A row filled for another item. */
void TRSwipeCloseIn(NSView *view);

#endif
