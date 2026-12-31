/* TRNamedMotion.h - view-transition-name: what a change made by
   -animate:changes:completion: did to the named views, in pictures (not
   installed; TRBoxView.m runs it).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRNAMEDMOTION_H
#define TRELLIS_TRNAMEDMOTION_H

#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRMotion.h"

@interface TRNamedMotion : NSObject
/* The named views on screen in a window's outermost box, and how it all
   looks; nil when no style names a view. */
+ (instancetype)before:(TRBoxView *)top;
/* After the change is laid out: lays its pictures over the box. NO when
   no named view came, left or was replaced. */
- (BOOL)after:(TRBoxView *)top timing:(TRTransitionItem *)item at:(NSTimeInterval)clock;
/* One frame; NO when it's over, with the pictures gone. */
- (BOOL)stepAt:(NSTimeInterval)clock;
- (void)stop;
@end

/* TRTransition.m: a view's picture as it is on screen. */
NSBitmapImageRep *TRViewPicture(NSView *v);
/* TRBoxView.m: the opaque colour a view is on. */
NSColor *TRColourBehind(NSView *v);

#endif
