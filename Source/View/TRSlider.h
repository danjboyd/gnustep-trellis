/* TRSlider.h - the slider <slider> makes (since 0.13.4), with marks on
   its track.

     slider.marks = @[ @{@"value": @0.3, @"color": @"#1f7a43", @"tip": @"Merged"} ];

   Each mark is drawn on the slider's own track, under the knob, at its
   value (the same place the knob would be), in its CSS colour (the
   theme's accent if none); hovering one shows its tip. Clicks and drags
   are the slider's, as before.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface TRSlider : NSSlider
/* @{@"value": NSNumber, @"color": CSS colour (optional), @"tip": string (optional)} */
@property (nonatomic, copy) NSArray<NSDictionary<NSString *, id> *> *marks;
/* Where a value sits along the track, in the slider's coordinates (for
   the test, and for an app drawing beside the slider). */
- (NSPoint)tr_pointForValue:(double)value;
@end

NS_ASSUME_NONNULL_END
