/* TRIcon.h - icons that can't fail per machine (since 0.13).

   icon="close" on a <button> (or an empty <label>, for decoration) shows
   one of a small set of icons. Trellis first asks [NSImage imageNamed:]
   for the freedesktop symbolic name (close -> window-close-symbolic), so a
   theme that provides symbolic images (Adwaita's tints them in the text
   colour) supplies the real icon; otherwise Trellis draws its own vector
   version in the control text colour. Font glyphs are never used: a UI
   font may lack them. back, forward and chevron-left/-right mirror in
   right-to-left layouts (the theme is asked for "<name>-rtl" first).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/* close, pop-out, back, forward, chevron-up, chevron-down, chevron-left,
   chevron-right, search, more, check, plus, minus, attach. */
NSArray<NSString *> *TRIconNames(void);
/* The freedesktop symbolic name for an icon, or nil if it isn't one. */
NSString * _Nullable TRIconSymbolicName(NSString *icon);
/* The theme's image if it has one, else Trellis's vector icon, size x
   size points; mirrored for right-to-left. nil for an unknown name. */
NSImage * _Nullable TRIconImage(NSString *icon, CGFloat size, BOOL mirrored);
/* Trellis's own vector icon, never the theme's (for tests and previews). */
NSImage * _Nullable TRIconVectorImage(NSString *icon, CGFloat size, BOOL mirrored);

NS_ASSUME_NONNULL_END
