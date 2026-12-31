/* TRIcon.h - icons that can't fail per machine (since 0.13).

   icon="close" on a <button> (or an empty <label>, for decoration) shows
   one of a small set of icons. Trellis first asks [NSImage imageNamed:]
   for the freedesktop symbolic name (close -> window-close-symbolic), so a
   theme that provides symbolic images (Adwaita's tints them in the text
   colour) supplies the real icon; otherwise Trellis draws its own vector
   version in the control text colour. Font glyphs are never used: a UI
   font may lack them. back, forward and chevron-left/-right mirror in
   right-to-left layouts (the theme is asked for "<name>-rtl" first).

   Any other name (since the roles work) is the theme's: Trellis asks for
   it as written and with "-symbolic" added (mail-attachment). If the
   theme has neither, a button shows its title only and the name is
   logged once; trellis-lint warns that the theme must have it.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

/* close, pop-out, back, forward, chevron-up, chevron-down, chevron-left,
   chevron-right, search, more, check, plus, minus, attach, sidebar-show;
   since 0.13.1 the formatting set: bold, italic, underline, list-bullet,
   list-numbered, link, quote; since 0.13.4 grid, list, filter, image,
   open-menu (a grid or list view, a filter, a picture, a menu);
   unreleased: pencil (edit). */
NSArray<NSString *> *TRIconNames(void);
/* The freedesktop symbolic name for an icon, or nil if it isn't one. */
NSString * _Nullable TRIconSymbolicName(NSString *icon);
/* The theme's image if it has one, else Trellis's vector icon, size x
   size points; mirrored for right-to-left. Another name: the theme's
   image by that name (or name-symbolic), else nil. */
NSImage * _Nullable TRIconImage(NSString *icon, CGFloat size, BOOL mirrored);
/* Since 0.14 (GNUstep) a name the theme lacks is looked up once per
   theme, not on every build and resize. Naming an image (-setName:)
   forgets the misses, so it's found; call this when images arrive some
   other way (a bundle added later). */
void TRIconForgetMissingNames(void);

/* What <label icon=…> makes (since 0.13 a class of its own): the icon is
   drawn again at the view's laid-out size, so a 64px empty-state icon is
   crisp, not a 13px one scaled; `opacity` (CSS) dims it. */
@interface TRIconImageView : NSImageView
@property (nonatomic, copy, nullable) NSString *iconName;
@property (nonatomic) BOOL mirrored;
@property (nonatomic) CGFloat iconOpacity;   /* 1 by default */
/* A symbolic image (a theme's "-symbolic" one, or a template image) is
   drawn in this colour, as GTK draws symbolic icons: CSS color on the
   label, else the control text colour (since 0.13). */
@property (nonatomic, strong, nullable) NSColor *iconColor;
@end
/* The icon= a button was made with, and whether it was mirrored (for a
   native header item, which draws it at the toolbar's size). */
void TRSetButtonIconName(NSButton *button, NSString * _Nullable icon, BOOL mirrored);
NSString * _Nullable TRButtonIconName(NSButton *button, BOOL * _Nullable mirrored);
/* Whether TRIconImage gave a symbolic image (to be tinted, not drawn as is). */
BOOL TRIconImageIsSymbolic(NSImage *image);
/* Trellis's own vector icon, never the theme's (for tests and previews). */
NSImage * _Nullable TRIconVectorImage(NSString *icon, CGFloat size, BOOL mirrored);

NS_ASSUME_NONNULL_END
