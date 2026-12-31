/* TRRoles.h - roles: one markup file, native under every theme (since
   0.13; docs/design-roles.md).

   A role element says what something is (<tag kind="accent">,
   <banner kind="warning">, <list-row title=...>); the active theme's role
   pack decides what it looks like. A pack is a components library (one
   <component> per role, named after the role) plus declarations for
   elements written with kind= (<button kind="primary">). Trellis owns the
   roles' props: a pack implements them and can't change them, so a
   document stays portable.

   A theme's pack file (Resources/Trellis/roles.trellis):

     <components roles-version="1" header-order="close, secondary, flexible-space, search,
                 flexible-space, primary" dialog-order="secondary, primary" toast-placement="bottom">
       <style> ... </style>
       <kind element="button" name="primary">background-color: var(--tr-accent); ...</kind>
       <theme-tokens>--tr-radius: 4px; --tr-radius-l: 8px</theme-tokens>
       <inherit roles="avatar, avatar-group"/>
       <component name="tag"> ... </component>
     </components>

   For theme T, a role comes from the first of these that has it:
     1. a pack the app registered for T (+registerPack:forTheme:);
     2. Resources/Trellis/roles.trellis in the active GSTheme's bundle;
     3. Trellis's built-in pack for T;
     4. the fallback pack (Trellis's own, drawn from the --tr-* tokens).

   Built: tag, badge, card, group, empty-state, banner, row-list,
   list-row, entry-row, nav-sidebar and nav-item (action= goes to the
   item), view-switcher with view-item children (a segmented control),
   window-header (TRWindowHeader.h), toast (TRToast.h) and dialog
   (TRDialog.h), and button and field kinds. Every role is built. An app's own
   registered element or component of a role's name shadows the role.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#ifndef TRELLIS_TRROLES_H
#define TRELLIS_TRROLES_H

#import <AppKit/AppKit.h>
#import "TRElementRegistry.h"

TR_ASSUME_NONNULL_BEGIN

/* The role schema version this Trellis implements. A pack declares the
   one it implements as <components roles-version="1">; a mismatch is
   logged once. */
TR_EXTERN const NSInteger TRRolesVersion;

/* kind= values: <button kind=...> and <field kind=...>. */
TR_EXTERN NSArray<NSString *> *TRButtonKinds(void);   /* primary, secondary, destructive, close, undo, flat, pill, menu, toolbar */
TR_EXTERN NSArray<NSString *> *TRFieldKinds(void);    /* search, title */
TR_EXTERN NSArray<NSString *> *TRTextAreaKinds(void); /* document, quote (since 0.13) */
TR_EXTERN NSArray<NSString *> *TRSplitKinds(void);    /* sidebar, inspector, bottom-panel (0.13.1) */
TR_EXTERN NSArray<NSString *> *TRPopoverKinds(void);  /* suggestions */
/* The CSS part of the active theme's declarations for <element kind=>
   (directives left out), or nil. Elements beyond the markup ones:
   "split-pane" (the side pane of <split kind=>) and "popover-selected"
   (the selected row of <popover kind=>). */
TR_EXTERN NSString * _Nullable TRKindCSS(NSString *element, NSString *kind);
/* TRKindCSS with var() resolved against Trellis's tokens and the active
   theme's pack tokens (since 0.13.1): for style strings given to
   code-built views (addSubview:style:), which don't resolve var().
   A document's own --tr-* overrides don't apply here. */
TR_EXTERN NSString * _Nullable TRResolvedKindCSS(NSString *element, NSString *kind);
/* The value of a -tr-<name> directive in the active theme's declarations
   for <element kind=>, or nil. */
TR_EXTERN NSString * _Nullable TRKindDirective(NSString *element, NSString *kind, NSString *name);

TR_MAIN_THREAD
@interface TRRolePack : NSObject
/* A components library whose component names are role names (since
   0.14.2 another name is skipped and logged, as are unknown properties
   and --tr-* tokens: +lastLoadSkipped; docs/design-roles.md). */
+ (nullable instancetype)packWithComponentsString:(NSString *)source name:(NSString *)name error:(NSError **)error;
+ (nullable instancetype)packWithComponentsFile:(NSString *)path error:(NSError **)error;
@property (nonatomic, readonly, copy) NSString *name;
/* From <components roles-version="N">; 0 when not given. */
@property (nonatomic, readonly) NSInteger rolesVersion;
@property (nonatomic, readonly) TRElementRegistry *registry;
@property (nonatomic, readonly, copy) NSSet<NSString *> *roleNames;

/* Declarations for <element kind="kind"> (under the document's own
   rules); nil removes them, and an empty string means "none: let the
   theme draw" (the lookup stops there instead of reaching the fallback).
   Two directives aren't CSS but go to the control:
     -tr-theme-style: accent   calls -setGSThemeStyle: where the theme has
                               it (Adwaita's suggested-action, WinUI's
                               AccentButton), so the theme draws the kind;
     -tr-bordered: no          a borderless (flat) button, drawn by the theme. */
- (void)setDeclarations:(nullable NSString *)declarations forElement:(NSString *)element kind:(NSString *)kind;
- (nullable NSString *)declarationsForElement:(NSString *)element kind:(NSString *)kind;

/* Where <window-header> puts its items: kinds (primary, secondary,
   destructive, close, undo, search), "end" (items written slot="end")
   and "flexible-space", in toolbar order. Items of one kind keep markup order; kinds left out go last.
   nil: the next pack's. */
@property (nonatomic, copy, nullable) NSArray<NSString *> *headerOrder;
+ (NSArray<NSString *> *)headerOrderForActiveTheme;
/* Button order in <dialog>: kinds, first to last. nil: the next
   pack's. The fallback: close, secondary, flat, undo, destructive,
   primary (cancel first, the default last). */
@property (nonatomic, copy, nullable) NSArray<NSString *> *dialogOrder;
+ (NSArray<NSString *> *)dialogOrderForActiveTheme;
/* Where <toast> shows: "bottom" (centred), "bottom-end" or "top". nil:
   the next pack's. */
@property (nonatomic, copy, nullable) NSString *toastPlacement;
+ (NSString *)toastPlacementForActiveTheme;
/* form-actions-placement="header|footer" on <components> (since 0.13):
   where a <form-actions>'s buttons go. footer (the default): a row at the
   bottom of the form; header: into the document's <window-header>
   (GNOME's suggested action in the header bar), when it has one. */
@property (nonatomic, copy, nullable) NSString *formActionsPlacement;
+ (NSString *)formActionsPlacementForActiveTheme;
/* entry-row-meta= on <components> (since 0.13): where a <group>'s
   entry-rows show their help, status and count when the pack's group has
   a footer (tr-group-footer): "footer" (the default: all in the group's
   caption), "row" (each under its row), or "auto" (the footer when one
   row has such a line, under each row when several do; decided at load). */
@property (nonatomic, copy, nullable) NSString *entryRowMeta;
+ (NSString *)entryRowMetaForActiveTheme;
/* form-actions-order="…" on <components>: a footer's button order, when it
   differs from the dialog's (WinUI: a ContentDialog puts the primary first,
   a page's footer puts it last). Absent: the dialog order. */
@property (nonatomic, copy, nullable) NSArray<NSString *> *formActionsOrder;
+ (NSArray<NSString *> *)formActionsOrderForActiveTheme;
/* header-items="view|native" on <components> (after 0.13.2): how a
   <window-header>'s buttons go into the toolbar. view (the default): the
   styled button itself is the item's view. native: a button with icon= is
   a native toolbar item, its icon above its title as the toolbar's own
   caption (Aqua, NeXT); GNUstep's toolbar drops custom views taller than
   32pt, so a big icon-and-label button can't be a view there. A click,
   the overflow menu and the key equivalent all press the button, so its
   action, confirm= and enabled state still apply. */
@property (nonatomic, copy, nullable) NSString *headerItems;
+ (NSString *)headerItemsForActiveTheme;
/* header-title-placement="window|header" on <components> (since 0.13.4):
   where a <window-header>'s title and subtitle go. window (the default):
   the window's title (and -setSubtitle:). header: a leading item in the
   header's own row, a box (kind header-title) holding #tr-header-title and
   #tr-header-subtitle (kinds header-title-label, header-subtitle-label),
   the window's title left to the app (WinUI: the app name in the title
   bar, the page title in the command bar). */
@property (nonatomic, copy, nullable) NSString *headerTitlePlacement;
+ (NSString *)headerTitlePlacementForActiveTheme;
/* header-search="field|button" on <components> (since 0.13.4): how a
   <window-header>'s <field kind="search"> shows. field (the default): the
   field in the header (or the title bar, where the theme hosts it).
   button: a search button in its place, the same field opening under it
   in a small panel (Adwaita's search button); -[TRWindowHeader
   showSearch:] opens it too (Ctrl+K). */
@property (nonatomic, copy, nullable) NSString *headerSearch;
+ (NSString *)headerSearchForActiveTheme;

/* Token values while this pack's theme is active (--tr-radius,
   --tr-space-m, ...; the file form is <theme-tokens>). Packs earlier in
   the lookup win. */
@property (nonatomic, readonly, copy) NSDictionary<NSString *, NSString *> *themeTokens;
- (void)setValue:(nullable NSString *)value forThemeToken:(NSString *)token;
+ (NSDictionary<NSString *, NSString *> *)themeTokensForActiveTheme;

/* inherit-roles="avatar, avatar-group" on <components>, or
   <inherit roles="avatar, avatar-group"/> (after 0.13.3): roles the pack
   leaves to the next pack in the lookup (usually the fallback) on
   purpose, so a pack test reports them as a choice, not a gap. An unknown
   role name is skipped and logged (since 0.14.2; before, it failed the
   pack's load). Trellis 0.13.x ignores the attribute
   but rejects the element, so a pack for both uses the attribute. */
@property (nonatomic, readonly, copy) NSSet<NSString *> *inheritedRoles;
/* YES when the first of the active theme's packs to say anything about
   the role leaves it on purpose (an earlier pack that has it wins). */
+ (BOOL)isRoleInheritedForActiveTheme:(NSString *)role;

/* nil unregisters. Documents loaded afterwards use it. */
+ (void)registerPack:(nullable TRRolePack *)pack forTheme:(NSString *)themeName;
/* [[GSTheme theme] name] on GNUstep ("GNUstep" when it has none); "Aqua"
   on macOS. */
+ (NSString *)activeThemeName;
+ (TRRolePack *)fallbackPack;
/* Packs compiled into Trellis (since 0.13.3): "NeXT" (NeXTSTEP 3.3 for
   the plain GNUstep theme). Opt-in: an app registers one
   (+registerPack:forTheme:), or the user sets the TrellisRolePack default
   to its name, which applies while the plain GNUstep theme is active. */
+ (NSArray<NSString *> *)builtinPackNames;
+ (nullable TRRolePack *)builtinPackNamed:(NSString *)name;
/* The built-in pack a theme uses without asking (since 0.14): "macOS"
   for "Aqua" (Cocoa). It comes after an app's registered pack and the
   theme bundle's, before the fallback. nil for other themes, and when
   the TrellisRolePack default is "none". */
+ (nullable NSString *)builtinPackNameForTheme:(NSString *)themeName;
/* Why the active theme's Resources/Trellis/roles.trellis didn't load (nil
   when it loaded or there is none). Roles then come from the fallback, so
   a test of a pack should fail on this: trellis-render exits 3. */
+ (nullable NSString *)packLoadError;
/* What the last pack that loaded skipped because this Trellis doesn't
   know it (since 0.14.2): "property P", "token --tr-T", "component R",
   "inherit R", each once. Each is also logged. Empty when nothing was. */
+ (NSArray<NSString *> *)lastLoadSkipped;
/* The lookup order above, for a theme (registered, theme bundle,
   built in, fallback; the ones that exist). */
+ (NSArray<TRRolePack *> *)packsForTheme:(NSString *)themeName;
/* The pack that draws a role under the active theme. */
+ (nullable TRRolePack *)packForRole:(NSString *)role;
@end

/* The text of a role with a text prop (banner, empty-state, tag, toast,
   dialog), without knowing its pack's structure: packs give the text
   label the id tr-<role>-text (tr-banner-text, tr-empty-state-text,
   tr-tag-text, tr-toast-text, tr-dialog-text). Setting it re-measures.
   bind= on such a role binds the same text. */
@interface NSView (TRRoleText)
- (nullable NSString *)tr_roleText;
- (void)tr_setRoleText:(nullable NSString *)text;
@end

/* A role's props after load (since 0.13), for roles without slots
   (nav-item, avatar, tag, badge, ...): the role is built again from its
   props with this one changed, and the new build's styles, texts and
   hidden parts go onto these views, so the pack's rules apply as at
   load; controls keep their targets and actions.
     [item tr_setRoleValue: @"12" forProp: @"badge"];
     [item tr_setRoleValue: @"yes" forProp: @"selected"];
   Returns NO (nothing changed) for a view that isn't a loaded role, an
   unknown prop, or a value the prop doesn't take. */
@interface NSView (TRRoleProps)
- (nullable NSString *)tr_roleValueForProp:(NSString *)prop;
- (BOOL)tr_setRoleValue:(nullable NSString *)value forProp:(NSString *)prop;
/* Several props, one rebuild (after 0.13.3; mail-client: about 1.4 ms a
   prop on a list-row). Values are strings; NSNull removes a prop. NO,
   and nothing changes, if any prop is unknown or any value isn't taken.
     [row tr_setRoleValues: @{ @"title": sender, @"subtitle": subject, @"meta": time }]; */
- (BOOL)tr_setRoleValues:(NSDictionary<NSString *, id> *)values;
@end

/* An <avatar>'s name after load (since 0.13): its initials and its
   colour slot follow, styled by the pack as at load (a row filled in
   from a template). On any other view these do nothing (nil). */
@interface NSView (TRAvatar)
- (nullable NSString *)tr_avatarName;
- (void)tr_setAvatarName:(NSString *)name;
@end

/* An <entry-row>'s help and invalid state (help=, invalid=,
   bind-invalid=). A non-empty message puts the row in its error look:
   the message replaces the help (label id tr-entry-row-help) in the
   theme's --tr-error colour, so does the row's label, and the row's
   field gets -setGSThemeStyle: @"invalid" where the theme has it (for
   its error ring); nil or empty restores the help and the normal look. */
@interface NSView (TREntryRowState)
- (nullable NSString *)tr_entryRowInvalid;
- (void)tr_setEntryRowInvalid:(nullable NSString *)message;
- (void)tr_setEntryRowHelp:(nullable NSString *)help;
/* status= / status-kind= ("success", "error" or "none") and count= on the
   help line (ids tr-entry-row-status, tr-entry-row-count): trailing, each
   hidden when empty. */
- (void)tr_setEntryRowStatus:(nullable NSString *)status kind:(nullable NSString *)kind;
- (void)tr_setEntryRowCount:(nullable NSString *)count;
@end

/* Focus-within (since 0.13): a role root whose pack has
   <kind element="ROLE" name="focus">CSS</kind> (entry-row, list-row)
   gets that CSS while one of its controls is first responder. Trellis
   checks on each window update; call this after changing the first
   responder outside the event loop (tests). */
TR_EXTERN void TRUpdateFocusWithin(NSWindow *window);




TR_ASSUME_NONNULL_END

#endif
