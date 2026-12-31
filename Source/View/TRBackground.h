/* TRBackground.h - what a box's background comes to: a colour, a gradient
   over it, a theme's surface (not installed).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

@interface TRBackground : NSObject
/* From a style's declarations; a material is looked up in the packs, so
   ask again when the theme may have changed. */
+ (instancetype)of:(NSDictionary *)decls;
@property (nonatomic, readonly, copy) NSString *colour, *gradient;   /* CSS, or nil */
@property (nonatomic, readonly, copy) NSString *surface;             /* a material's -tr-theme-style */
/* The gradient, in a path whose box is `r` in a flipped view or not. */
- (void)drawGradientInPath:(NSBezierPath *)path rect:(NSRect)r flipped:(BOOL)flipped;
/* One colour to stand for all of it: text over it, a ring's contrast. */
- (NSColor *)middle;
@end
