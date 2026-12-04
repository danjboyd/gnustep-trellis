/* TRRoles.m - role packs and the fallback pack (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRRoles.h"
#import <objc/runtime.h>
#import "TRMarkup.h"
#import "TRElementSchema.h"
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRStyle.h"
#import "TRNode.h"
#import "TRToast.h"
#import "TRDialog.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

const NSInteger TRRolesVersion = 1;

void TRUpdateThemeTokens(void);   /* TRLoader.m */

NSArray *TRButtonKinds(void) { return @[ @"primary", @"secondary", @"destructive", @"close", @"undo", @"flat", @"pill" ]; }
NSArray *TRFieldKinds(void) { return @[ @"search", @"title" ]; }
NSArray *TRTextAreaKinds(void) { return @[ @"document", @"quote" ]; }
NSArray *TRSplitKinds(void) { return @[ @"sidebar", @"inspector" ]; }
NSArray *TRPopoverKinds(void) { return @[ @"suggestions" ]; }

/* The fallback pack: plain boxes and labels drawn from the theme's
   --tr-* tokens, so every role renders under any theme. */
static NSString *const kTRFallbackRoles =
  @"<components roles-version=\"1\">\n"
  @"<style>\n"
  @"  .tr-tag { align-self: flex-start; align-items: center; padding: 1px var(--tr-space-s); border-radius: 999px;\n"
  @"            background-color: var(--tr-surface); border: 1px solid var(--tr-border); }\n"
  @"  .tr-tag-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-tag-accent { background-color: var(--tr-accent); border-color: var(--tr-accent); }\n"
  @"  .tr-tag-accent .tr-tag-label { color: var(--tr-accent-text); }\n"
  @"  .tr-tag-warning { background-color: var(--tr-warning); border-color: var(--tr-warning); }\n"
  @"  .tr-tag-warning .tr-tag-label { color: var(--tr-warning-text); }\n"
  @"  .tr-tag-success { border-color: var(--tr-accent); }\n"
  @"  .tr-tag-success .tr-tag-label { color: var(--tr-accent); }\n"
  @"  .tr-tag-error { border-color: var(--tr-danger); }\n"
  @"  .tr-tag-error .tr-tag-label { color: var(--tr-danger); }\n"
  @"  .tr-badge { align-self: center; align-items: center; padding: 0 var(--tr-space-s); border-radius: 999px;\n"
  @"              background-color: var(--tr-muted); }\n"
  @"  .tr-badge-label { color: var(--tr-window); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-card { gap: var(--tr-space-s); padding: var(--tr-space-m); border-radius: var(--tr-radius-l);\n"
  @"             background-color: var(--tr-surface); border: 1px solid var(--tr-muted); }\n"
  @"  .tr-group { gap: var(--tr-space-s); }\n"
  @"  .tr-group-heading { font-weight: bold; }\n"
  @"  .tr-group-description { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-group-body { border: 1px solid var(--tr-border); border-radius: var(--tr-radius); background-color: var(--tr-surface);\n"
  @"                   -tr-separators: 1px solid var(--tr-border); }\n"
  @"  .tr-empty-state { flex-grow: 1; align-items: center; justify-content: center; gap: var(--tr-space-m);\n"
  @"                    padding: var(--tr-space-xl); }\n"
  @"  .tr-empty-state-icon { width: 32px; height: 32px; }\n"
  @"  .tr-empty-state-icon- { display: none; }\n"
  @"  .tr-empty-state-title { font-size: var(--tr-title-font-size); font-weight: bold; }\n"
  @"  .tr-empty-state-text { color: var(--tr-muted); text-align: center; }\n"
  @"  .tr-empty-state-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-empty-state-compact-yes { flex-grow: 0; gap: var(--tr-space-s); padding: var(--tr-space-m) 0; }\n"
  @"  .tr-empty-state-compact-yes .tr-empty-state-icon { width: 24px; height: 24px; }\n"
  @"  .tr-form-actions { align-items: center; justify-content: flex-end; gap: var(--tr-space-m); padding: var(--tr-space-m); }\n"
  @"  .tr-form-actions-hint { flex-grow: 1; flex-shrink: 1; min-width: 0; align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-form-actions-buttons { align-items: center; gap: var(--tr-space-s); flex-shrink: 0; }\n"
  @"  .tr-person { align-items: center; gap: var(--tr-space-s); align-self: flex-start; }\n"
  @"  .tr-person-picture { width: 28px; height: 28px; border-radius: 999px; background-color: var(--tr-accent);\n"
  @"                       align-items: center; justify-content: center; flex-shrink: 0; }\n"
  @"  .tr-person-initials { color: var(--tr-accent-text); font-size: var(--tr-small-font-size); font-weight: bold; }\n"
  @"  .tr-person-image { width: 28px; height: 28px; }\n"
  @"  .tr-person-remove-no { display: none; }\n"
  @"  .tr-page { flex-grow: 1; align-items: center; padding: var(--tr-space-l) var(--tr-space-m); }\n"
  @"  .tr-page-body { width: 100%; max-width: 640px; gap: var(--tr-space-l); }\n"
  @"  .tr-banner { align-items: center; gap: var(--tr-space-m); padding: var(--tr-space-s) var(--tr-space-m);\n"
  @"               background-color: var(--tr-surface); border-bottom: 1px solid var(--tr-border); }\n"
  @"  .tr-banner-text { flex-grow: 1; flex-shrink: 1; }\n"
  @"  .tr-banner-title { font-weight: bold; flex-shrink: 0; }\n"
  @"  .tr-banner-warning .tr-banner-title { color: var(--tr-warning-text); }\n"
  @"  .tr-banner-error .tr-banner-title { color: var(--tr-danger); }\n"
  @"  .tr-banner-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-banner-warning { background-color: var(--tr-warning); }\n"
  @"  .tr-banner-warning .tr-banner-text { color: var(--tr-warning-text); }\n"
  @"  .tr-banner-error .tr-banner-text { color: var(--tr-danger); }\n"
  @"  .tr-row-list { gap: var(--tr-space-xs); }\n"
  @"  .tr-row-list-head { align-items: baseline; gap: var(--tr-space-s); }\n"
  @"  .tr-row-list-heading { font-weight: bold; }\n"
  @"  .tr-row-list-count { color: var(--tr-muted); }\n"
  @"  .tr-row-list-rows { border: 1px solid var(--tr-border); border-radius: var(--tr-radius); background-color: var(--tr-surface);\n"
  @"                      -tr-separators: 1px solid var(--tr-border); }\n"
  @"  .tr-list-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-list-row-start { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-list-row-end { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-list-row-text { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-list-row-subtitle { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-list-row-meta { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-list-row-unread-yes .tr-list-row-title { font-weight: bold; }\n"
  @"  .tr-list-row-selected-yes { background-color: var(--tr-highlight); }\n"
  @"  .tr-list-row-selected-yes .tr-list-row-title { color: var(--tr-highlight-text); }\n"
  @"  .tr-toast { align-items: center; gap: var(--tr-space-m); padding: var(--tr-space-s) var(--tr-space-m);\n"
  @"              border-radius: var(--tr-radius-l); background-color: var(--tr-text); }\n"
  @"  .tr-toast-text { color: var(--tr-window); }\n"
  @"  .tr-toast-actions { gap: var(--tr-space-s); }\n"
  @"  .tr-dialog { width: 380px; gap: var(--tr-space-m); padding: var(--tr-space-l);\n"
  @"               background-color: var(--tr-window); border: 1px solid var(--tr-border); border-radius: var(--tr-radius-l); }\n"
  @"  .tr-dialog-title { font-size: var(--tr-title-font-size); font-weight: bold; }\n"
  @"  .tr-dialog-actions { justify-content: flex-end; gap: var(--tr-space-s); }\n"
  @"  .tr-nav-sidebar { gap: 2px; padding: var(--tr-space-s); }\n"
  @"  .tr-nav-item { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-xs) var(--tr-space-s);\n"
  @"                 border-radius: var(--tr-radius); }\n"
  @"  .tr-nav-item-selected-yes { background-color: var(--tr-highlight); }\n"
  @"  .tr-nav-item-selected-yes .tr-nav-item-title { color: var(--tr-highlight-text); }\n"
  @"  .tr-nav-item-icon { width: 16px; height: 16px; }\n"
  @"  .tr-nav-item-icon- { display: none; }\n"
  @"  .tr-nav-item-space { flex-grow: 1; }\n"
  @"  .tr-nav-item-badge { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-nav-item-badge- { display: none; }\n"
  @"  .tr-nav-item-key { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-entry-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-entry-row-label { color: var(--tr-muted); flex-shrink: 0; }\n"
  @"  .tr-entry-row-field { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-entry-row-end { align-items: center; gap: var(--tr-space-xs); }\n"
  @"  .tr-switch-row { align-items: center; gap: var(--tr-space-s); padding: var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-switch-row-text { flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-switch-row-subtitle { color: var(--tr-muted); font-size: var(--tr-small-font-size); }\n"
  @"  .tr-switch-row-end { align-items: center; flex-shrink: 0; gap: var(--tr-space-s); }\n"
  @"  .tr-switch-row-start { align-items: center; flex-shrink: 0; }\n"
  @"  .tr-switch-row-state { color: var(--tr-muted); }\n"
  @"  .tr-kbd { align-self: center; padding: 0 var(--tr-space-xs); border: 1px solid var(--tr-border);\n"
  @"            border-bottom-width: 2px; border-radius: var(--tr-radius-s); background-color: var(--tr-surface); }\n"
  @"  .tr-kbd-label { font-size: var(--tr-small-font-size); }\n"
  @"  .tr-entry-row-meta { gap: var(--tr-space-s); margin: 0 var(--tr-space-m) var(--tr-space-s) var(--tr-space-m); }\n"
  @"  .tr-entry-row-help { color: var(--tr-muted); font-size: 11px; flex-grow: 1; flex-shrink: 1; min-width: 0; }\n"
  @"  .tr-entry-row-status { font-size: 11px; flex-shrink: 0; }\n"
  @"  .tr-entry-row-status-success { color: var(--tr-success-text); }\n"
  @"  .tr-entry-row-status-error { color: var(--tr-error); }\n"
  @"  .tr-entry-row-count { color: var(--tr-muted); font-size: 11px; flex-shrink: 0; }\n"
  @"</style>\n"
  @"<kind element=\"label\" name=\"title\">font-size: 20px; font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"subtitle\">font-size: var(--tr-title-font-size); font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"body-strong\">font-weight: bold</kind>\n"
  @"<kind element=\"label\" name=\"caption\">font-size: var(--tr-small-font-size); color: var(--tr-muted)</kind>\n"

  @"<component name=\"tag\" description=\"A short status label on a row\">\n"
  @"  <prop name=\"kind\" type=\"enum\" values=\"neutral, accent, warning, success, error\" default=\"neutral\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-tag tr-tag-{kind}\"><label id=\"tr-tag-text\" class=\"tr-tag-label\">{text}</label></row>\n"
  @"</component>\n"
  @"<component name=\"badge\" description=\"A count\">\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-badge\"><label class=\"tr-badge-label\">{count}</label></row>\n"
  @"</component>\n"
  @"<component name=\"card\" description=\"A grouped block of content\">\n"
  @"  <column class=\"tr-card\"><slot/></column>\n"
  @"</component>\n"
  @"<component name=\"group\" description=\"A titled set of rows\">\n"
  @"  <prop name=\"heading\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"description\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-group\">\n"
  @"    <label class=\"tr-group-heading\">{heading}</label>\n"
  @"    <label class=\"tr-group-description\" wraps=\"yes\">{description}</label>\n"
  @"    <column class=\"tr-group-body\"><slot/></column>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"empty-state\" description=\"Nothing to show yet\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"compact\" type=\"enum\" values=\"no, yes\" default=\"no\"/>\n"
  @"  <column class=\"tr-empty-state tr-empty-state-compact-{compact}\">\n"
  @"    <label class=\"tr-empty-state-icon tr-empty-state-icon-{icon}\" icon=\"{icon}\"/>\n"
  @"    <label class=\"tr-empty-state-title\">{title}</label>\n"
  @"    <label id=\"tr-empty-state-text\" class=\"tr-empty-state-text\" wraps=\"yes\">{text}</label>\n"
  @"    <row class=\"tr-empty-state-actions\"><slot/></row>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"banner\" description=\"A lasting message across the window\">\n"
  @"  <prop name=\"kind\" type=\"enum\" values=\"info, warning, error, success\" default=\"info\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-banner tr-banner-{kind}\">\n"
  @"    <label id=\"tr-banner-title\" class=\"tr-banner-title\">{title}</label>\n"
  @"    <label id=\"tr-banner-text\" class=\"tr-banner-text\" wraps=\"yes\">{text}</label>\n"
  @"    <row class=\"tr-banner-actions\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"row-list\" description=\"A list of things to act on\">\n"
  @"  <prop name=\"heading\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-row-list\">\n"
  @"    <row class=\"tr-row-list-head\"><label class=\"tr-row-list-heading\">{heading}</label>"
  @"<label class=\"tr-row-list-count\">{count}</label></row>\n"
  @"    <column class=\"tr-row-list-rows\"><slot/></column>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"list-row\" description=\"One row of a row-list\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"subtitle\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"meta\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"unread\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"selected\" type=\"boolean\" default=\"no\"/>\n"
  @"  <prop name=\"action\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-list-row tr-list-row-unread-{unread} tr-list-row-selected-{selected}\">\n"
  @"    <row class=\"tr-list-row-start\"><label class=\"tr-list-row-icon tr-list-row-icon-{icon}\" icon=\"{icon}\"/><slot name=\"start\"/></row>\n"
  @"    <column class=\"tr-list-row-text\"><label class=\"tr-list-row-title\">{title}</label>"
  @"<label class=\"tr-list-row-subtitle\">{subtitle}</label></column>\n"
  @"    <label class=\"tr-list-row-meta\">{meta}</label>\n"
  @"    <row class=\"tr-list-row-end\"><slot name=\"end\"/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"toast\" description=\"A passing message with an undo\">\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"timeout\" type=\"number\" min=\"0\" default=\"5\"/>\n"
  @"  <row class=\"tr-toast\">\n"
  @"    <label id=\"tr-toast-text\" class=\"tr-toast-text\">{text}</label>\n"
  @"    <row class=\"tr-toast-actions\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"dialog\" description=\"A question the window asks\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <column class=\"tr-dialog\">\n"
  @"    <label id=\"tr-dialog-title\" class=\"tr-dialog-title\" wraps=\"yes\">{title}</label>\n"
  @"    <label id=\"tr-dialog-text\" class=\"tr-dialog-text\" wraps=\"yes\">{text}</label>\n"
  @"    <column class=\"tr-dialog-content\"><slot/></column>\n"
  @"    <row id=\"tr-dialog-actions\" class=\"tr-dialog-actions\"/>\n"
  @"  </column>\n"
  @"</component>\n"
  @"<component name=\"nav-sidebar\" description=\"The window's top-level places\">\n"
  @"  <column class=\"tr-nav-sidebar\"><slot/></column>\n"
  @"</component>\n"
  @"<component name=\"nav-item\" description=\"One place in a nav-sidebar\">\n"
  @"  <prop name=\"title\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"action\" type=\"string\" required=\"yes\"/>\n"
  @"  <prop name=\"badge\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"key\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"selected\" type=\"boolean\" default=\"no\"/>\n"
  @"  <row class=\"tr-nav-item tr-nav-item-selected-{selected}\">\n"
  @"    <label class=\"tr-nav-item-icon tr-nav-item-icon-{icon}\" icon=\"{icon}\"/>\n"
  @"    <button class=\"tr-nav-item-title\" bordered=\"no\" action=\"{action}\" arg=\"{arg}\">{title}</button>\n"
  @"    <box class=\"tr-nav-item-space\"/>\n"
  @"    <label class=\"tr-nav-item-badge tr-nav-item-badge-{badge}\">{badge}</label>\n"
  @"    <label class=\"tr-nav-item-key\">{key}</label>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"form-actions\" description=\"A form's commit buttons (and a hint), placed by the pack\">\n"
  @"  <row class=\"tr-form-actions\">\n"
  @"    <row class=\"tr-form-actions-hint\"><slot name=\"hint\"/></row>\n"
  @"    <row class=\"tr-form-actions-buttons\"><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"person\" description=\"A person: their picture (or initials) and name, optionally removable\">\n"
  @"  <prop name=\"name\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"initials\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"image\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"removable\" type=\"enum\" values=\"no, yes\" default=\"no\"/>\n"
  @"  <row class=\"tr-person\">\n"
  @"    <row class=\"tr-person-picture\">\n"
  @"      <label id=\"tr-person-initials\" class=\"tr-person-initials\">{initials}</label>\n"
  @"      <image id=\"tr-person-image\" class=\"tr-person-image\" name=\"{image}\"/>\n"
  @"    </row>\n"
  @"    <label id=\"tr-person-name\" class=\"tr-person-name\">{name}</label>\n"
  @"    <row class=\"tr-person-remove-{removable}\"><slot name=\"remove\"/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"page\" description=\"A page of content, centred at a readable width (AdwClamp)\">\n"
  @"  <column class=\"tr-page\"><column class=\"tr-page-body\"><slot/></column></column>\n"
  @"</component>\n"
  @"<component name=\"switch-row\" description=\"An on/off setting: a title (and subtitle) with a switch at the end\">\n"
  @"  <prop name=\"title\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"subtitle\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-switch-row\">\n"
  @"    <row class=\"tr-switch-row-start\"><slot name=\"start\"/></row>\n"
  @"    <column class=\"tr-switch-row-text\">\n"
  @"      <label class=\"tr-switch-row-title\" wraps=\"yes\">{title}</label>\n"
  @"      <label class=\"tr-switch-row-subtitle\" wraps=\"yes\">{subtitle}</label>\n"
  @"    </column>\n"
  @"    <row class=\"tr-switch-row-end\"><label id=\"tr-switch-row-state\" class=\"tr-switch-row-state\"></label><slot/></row>\n"
  @"  </row>\n"
  @"</component>\n"
  @"<component name=\"kbd\" description=\"A key, as on the keyboard (a keycap)\">\n"
  @"  <prop name=\"text\" type=\"string\" default=\"\"/>\n"
  @"  <row class=\"tr-kbd\"><label id=\"tr-kbd-text\" class=\"tr-kbd-label\">{text}</label></row>\n"
  @"</component>\n"
  @"<component name=\"entry-row\" description=\"A labelled field (a field, tokens or textarea child)\">\n"
  @"  <prop name=\"label\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"help\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"invalid\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"status\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"status-kind\" type=\"enum\" values=\"none, success, error\" default=\"none\"/>\n"
  @"  <prop name=\"count\" type=\"string\" default=\"\"/>\n"
  @"  <prop name=\"layout\" type=\"enum\" values=\"stacked, inline\" default=\"stacked\"/>\n"
  @"  <column class=\"tr-entry-row-wrap tr-entry-row-layout-{layout}\">\n"
  @"    <row class=\"tr-entry-row\">\n"
  @"      <label id=\"tr-entry-row-label\" class=\"tr-entry-row-label\">{label}</label>\n"
  @"      <column class=\"tr-entry-row-field\"><slot/></column>\n"
  @"      <row class=\"tr-entry-row-end\"><slot name=\"end\"/></row>\n"
  @"    </row>\n"
  @"    <row id=\"tr-entry-row-meta\" class=\"tr-entry-row-meta\">\n"
  @"      <label id=\"tr-entry-row-help\" class=\"tr-entry-row-help\" wraps=\"yes\">{help}</label>\n"
  @"      <label id=\"tr-entry-row-status\" class=\"tr-entry-row-status tr-entry-row-status-{status-kind}\">{status}</label>\n"
  @"      <label id=\"tr-entry-row-count\" class=\"tr-entry-row-count\">{count}</label>\n"
  @"    </row>\n"
  @"  </column>\n"
  @"</component>\n"
  @"</components>\n";

@implementation TRRolePack
{
  NSString *_name;
  NSInteger _version;
  TRElementRegistry *_registry;
  NSMutableDictionary<NSString *, NSString *> *_kinds;   /* "element kind" -> declarations */
  NSArray *_headerOrder;
  NSString *_formActionsPlacement;
  NSArray *_formActionsOrder;
  NSString *_toastPlacement;
  NSArray *_dialogOrder;
  NSMutableDictionary<NSString *, NSString *> *_tokens;
}

- (NSDictionary *)themeTokens { return [_tokens copy] ?: @{}; }
- (void)setValue:(NSString *)value forThemeToken:(NSString *)token
{
  if (_tokens == nil) _tokens = [NSMutableDictionary dictionary];
  if (value) _tokens[token] = value; else [_tokens removeObjectForKey: token];
}

+ (NSDictionary *)themeTokensForActiveTheme
{
  NSMutableDictionary *t = [NSMutableDictionary dictionary];
  for (TRRolePack *p in [[self packsForTheme: [self activeThemeName]] reverseObjectEnumerator])
    [t addEntriesFromDictionary: p.themeTokens];
  return t;
}

- (NSArray *)dialogOrder { return _dialogOrder; }
- (void)setDialogOrder:(NSArray *)order { _dialogOrder = [order copy]; }

+ (NSArray *)dialogOrderForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.dialogOrder) return p.dialogOrder;
  return @[];
}

- (NSArray *)formActionsOrder { return _formActionsOrder; }
- (void)setFormActionsOrder:(NSArray *)o { _formActionsOrder = [o copy]; }

+ (NSArray *)formActionsOrderForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.formActionsOrder) return p.formActionsOrder;
  return [self dialogOrderForActiveTheme];
}

- (NSString *)formActionsPlacement { return _formActionsPlacement; }
- (void)setFormActionsPlacement:(NSString *)p { _formActionsPlacement = [p copy]; }

+ (NSString *)formActionsPlacementForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.formActionsPlacement) return p.formActionsPlacement;
  return @"footer";
}

- (NSString *)toastPlacement { return _toastPlacement; }
- (void)setToastPlacement:(NSString *)p { _toastPlacement = [p copy]; }

+ (NSString *)toastPlacementForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.toastPlacement) return p.toastPlacement;
  return @"bottom";
}

- (NSArray *)headerOrder { return _headerOrder; }
- (void)setHeaderOrder:(NSArray *)order { _headerOrder = [order copy]; }

+ (NSArray *)headerOrderForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.headerOrder) return p.headerOrder;
  return @[];
}

static NSMutableDictionary<NSString *, TRRolePack *> *gTRRegisteredPacks;
static NSMutableDictionary *gTRThemeBundlePacks;   /* theme name -> pack or NSNull */
static NSMutableSet *gTRVersionWarned;

+ (instancetype)packWithComponentsString:(NSString *)source name:(NSString *)name error:(NSError **)error
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: source name: name error: &err];
  /* A pack written for a newer Trellis may use a property this one
     doesn't know: drop it (logged), rather than lose the whole pack. */
  for (int tries = 0; doc == nil && tries < 32; tries++)
    {
      NSString *msg = [err localizedDescription] ?: @"";
      NSRange r = [msg rangeOfString: @"unknown property \""];
      if (r.location == NSNotFound) break;
      NSUInteger start = NSMaxRange(r);
      NSRange end = [msg rangeOfString: @"\"" options: 0 range: NSMakeRange(start, [msg length] - start)];
      if (end.location == NSNotFound) break;
      NSString *prop = [msg substringWithRange: NSMakeRange(start, end.location - start)];
      NSLog(@"Trellis: role pack %@: dropping unknown property \"%@\" (written for a newer Trellis?)", name, prop);
      NSString *pattern = [NSString stringWithFormat: @"%@\\s*:[^;}\"]*;?", [NSRegularExpression escapedPatternForString: prop]];
      NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern: pattern options: 0 error: NULL];
      NSString *next = re ? [re stringByReplacingMatchesInString: source options: 0
                                                           range: NSMakeRange(0, [source length]) withTemplate: @""] : source;
      if ([next isEqualToString: source]) break;
      source = next;
      err = nil;
      doc = [TRMarkupDocument documentWithString: source name: name error: &err];
    }
  if (doc == nil)
    {
      if (error) *error = err;
      return nil;
    }
  /* Only role names: a pack can't add elements. */
  for (TRMarkupElement *c in doc.root.children)
    if ([c.name isEqualToString: @"kind"]
        && (![c.attributes[@"element"] length] || ![c.attributes[@"name"] length]))
      {
        if (error)
          *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
            NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu: <kind> needs element= and name= "
                                         @"(<kind element=\"button\" name=\"primary\">declarations</kind>)",
                                         name, (unsigned long)c.line]}];
        return nil;
      }
    else if ([c.name isEqualToString: @"component"] && ![TRRoleElementNames() containsObject: c.attributes[@"name"] ?: @""])
      {
        if (error)
          *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
            NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu: <component name=\"%@\"> in a role pack: not a role (roles: %@)",
                                         name, (unsigned long)c.line, c.attributes[@"name"],
                                         [[[TRRoleElementNames() allObjects] sortedArrayUsingSelector: @selector(compare:)]
                                           componentsJoinedByString: @", "]]}];
        return nil;
      }
  /* <kind> elements are the pack's, not components: out before the
     library is registered. */
  NSRegularExpression *kindRE = [NSRegularExpression regularExpressionWithPattern:
    @"<(kind|theme-tokens)\\b[^>]*?(/>|>.*?</(kind|theme-tokens)\\s*>)" options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
  NSString *library = [kindRE stringByReplacingMatchesInString: source options: 0
                                                         range: NSMakeRange(0, [source length]) withTemplate: @""];
  TRElementRegistry *reg = [TRElementRegistry new];
  if (![reg registerComponentsFromString: library name: name error: error]) return nil;
  TRRolePack *p = [self new];
  p->_name = [name copy];
  NSDictionary *ra = doc.root.attributes;
  p->_version = [ra[@"roles-version"] integerValue];
  p->_registry = reg;
  p->_kinds = [NSMutableDictionary dictionary];
  p->_tokens = [NSMutableDictionary dictionary];
  for (TRMarkupElement *c in doc.root.children)
    if ([c.name isEqualToString: @"kind"])
      /* An empty <kind/> is "nothing: let the theme draw", and stops the
         lookup (it doesn't fall through to the fallback's fill). */
      [p setDeclarations: [c.text ?: @"" stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
              forElement: c.attributes[@"element"] kind: c.attributes[@"name"]];
  NSArray *(^list)(NSString *) = ^NSArray *(NSString *v) {
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *w in [v componentsSeparatedByString: @","])
      {
        NSString *t = [w stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
        if ([t length]) [out addObject: t];
      }
    return out;
  };
  if (ra[@"header-order"]) p.headerOrder = list(ra[@"header-order"]);
  if (ra[@"dialog-order"]) p.dialogOrder = list(ra[@"dialog-order"]);
  if (ra[@"toast-placement"]) p.toastPlacement = ra[@"toast-placement"];
  if (ra[@"form-actions-placement"]) p.formActionsPlacement = ra[@"form-actions-placement"];
  if (ra[@"form-actions-order"]) p.formActionsOrder = list(ra[@"form-actions-order"]);
  /* <theme-tokens>--tr-radius: 4px; --tr-space-m: 8px</theme-tokens>: the
     --tr-* values while this pack's theme is active. */
  for (TRMarkupElement *c in doc.root.children)
    if ([c.name isEqualToString: @"theme-tokens"])
      for (NSString *piece in [c.text componentsSeparatedByString: @";"])
        {
          NSRange colon = [piece rangeOfString: @":"];
          if (colon.location == NSNotFound) continue;
          NSString *k = [[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          NSString *v = [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([k hasPrefix: @"--tr-"] && [v length]) p->_tokens[k] = v;
          else if ([k length])
            NSLog(@"Trellis: role pack %@: <theme-tokens> sets only --tr-* tokens, not %@", name, k);
        }
  return p;
}

+ (instancetype)packWithComponentsFile:(NSString *)path error:(NSError **)error
{
  NSError *err = nil;
  NSString *src = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: &err];
  if (src == nil)
    {
      if (error) *error = err;
      return nil;
    }
  return [self packWithComponentsString: src name: path error: error];
}

- (NSString *)name { return _name; }
- (NSInteger)rolesVersion { return _version; }
- (TRElementRegistry *)registry { return _registry; }
- (NSSet *)roleNames { return _registry.componentNames; }

- (void)setDeclarations:(NSString *)declarations forElement:(NSString *)element kind:(NSString *)kind
{
  NSString *key = [NSString stringWithFormat: @"%@ %@", element, kind];
  if (declarations) _kinds[key] = [declarations copy]; else [_kinds removeObjectForKey: key];
}

- (NSString *)declarationsForElement:(NSString *)element kind:(NSString *)kind
{
  return _kinds[[NSString stringWithFormat: @"%@ %@", element, kind]];
}

+ (void)registerPack:(TRRolePack *)pack forTheme:(NSString *)themeName
{
  if (gTRRegisteredPacks == nil) gTRRegisteredPacks = [NSMutableDictionary dictionary];
  if (pack) gTRRegisteredPacks[themeName] = pack; else [gTRRegisteredPacks removeObjectForKey: themeName];
  TRUpdateThemeTokens();   /* documents parsed from now on see its tokens */
}

+ (NSString *)activeThemeName
{
#ifdef GNUSTEP
  NSString *n = [[GSTheme theme] name];
  return [n length] ? n : @"GNUstep";
#else
  return @"Aqua";
#endif
}

+ (TRRolePack *)fallbackPack
{
  static TRRolePack *fallback;
  if (fallback == nil)
    {
      NSError *err = nil;
      fallback = [self packWithComponentsString: kTRFallbackRoles name: @"Trellis fallback roles" error: &err];
      if (fallback == nil)
        [NSException raise: NSInternalInconsistencyException format: @"the fallback role pack doesn't load: %@",
                                                                      [err localizedDescription]];
      [fallback setDeclarations: @"background-color: var(--tr-accent); color: var(--tr-accent-text); "
                                 @"border-radius: var(--tr-radius); padding: var(--tr-space-xs) var(--tr-space-m)"
                     forElement: @"button" kind: @"primary"];
      [fallback setDeclarations: @"background-color: var(--tr-surface); color: var(--tr-danger); "
                                 @"border: 1px solid var(--tr-danger); border-radius: var(--tr-radius); "
                                 @"padding: var(--tr-space-xs) var(--tr-space-m)"
                     forElement: @"button" kind: @"destructive"];
      [fallback setDeclarations: @"width: 220px" forElement: @"field" kind: @"search"];
      [fallback setDeclarations: @"background-color: var(--tr-sidebar); border-right: 1px solid var(--tr-border)"
                     forElement: @"split-pane" kind: @"sidebar"];
      [fallback setDeclarations: @"background-color: var(--tr-sidebar); border-left: 1px solid var(--tr-border)"
                     forElement: @"split-pane" kind: @"inspector"];
      [fallback setDeclarations: @"background-color: var(--tr-window); border: 1px solid var(--tr-border); "
                                 @"border-radius: var(--tr-radius); padding: var(--tr-space-xs)"
                     forElement: @"popover" kind: @"suggestions"];
      [fallback setDeclarations: @"background-color: var(--tr-highlight); color: var(--tr-highlight-text); "
                                 @"border-radius: var(--tr-radius-s)"
                     forElement: @"popover-selected" kind: @"suggestions"];
      [fallback setDeclarations: @"background-color: transparent; border-radius: var(--tr-radius); "
                                 @"padding: var(--tr-space-xs) var(--tr-space-s)"
                     forElement: @"button" kind: @"flat"];
      [fallback setDeclarations: @"background-color: var(--tr-surface); border: 1px solid var(--tr-border); "
                                 @"border-radius: 999px; padding: 2px var(--tr-space-m); font-size: var(--tr-small-font-size)"
                     forElement: @"button" kind: @"pill"];
      /* <textarea kind=>: a flat editor filling its place (a composer's
         body), and muted quoted text. */
      [fallback setDeclarations: @"background-color: transparent; padding: var(--tr-space-l) var(--tr-space-xl)"
                     forElement: @"textarea" kind: @"document"];
      [fallback setDeclarations: @"background-color: transparent; color: var(--tr-muted); padding: var(--tr-space-s) var(--tr-space-xl)"
                     forElement: @"textarea" kind: @"quote"];
      /* A toggle while on (<button kind="pill" checked=>: a filter chip). */
      [fallback setDeclarations: @"background-color: var(--tr-accent); border-color: var(--tr-accent); color: var(--tr-accent-text)"
                     forElement: @"button" kind: @"pill-checked"];
      [fallback setDeclarations: @"background-color: var(--tr-highlight); color: var(--tr-highlight-text)"
                     forElement: @"button" kind: @"flat-checked"];
      [fallback setDeclarations: @"border: none; background-color: transparent; "
                                 @"font-size: var(--tr-title-font-size); font-weight: bold"
                     forElement: @"field" kind: @"title"];
      /* Navigation first, the search in the middle, what the window is
         for at the end. */
      fallback.toastPlacement = @"bottom";
      fallback.dialogOrder = @[ @"close", @"secondary", @"flat", @"undo", @"destructive", @"primary" ];
      fallback.headerOrder = @[ @"close", @"secondary", @"flat", @"flexible-space", @"search", @"flexible-space",
                                @"end", @"undo", @"destructive", @"primary" ];
    }
  return fallback;
}

/* Resources/Trellis/roles.trellis in the active theme's bundle, read once
   per theme name. */
+ (TRRolePack *)themeBundlePackForTheme:(NSString *)themeName
{
#ifdef GNUSTEP
  if (![themeName isEqualToString: [self activeThemeName]]) return nil;
  if (gTRThemeBundlePacks == nil) gTRThemeBundlePacks = [NSMutableDictionary dictionary];
  id cached = gTRThemeBundlePacks[themeName];
  if (cached) return cached == [NSNull null] ? nil : cached;
  NSString *path = [[[GSTheme theme] bundle] pathForResource: @"roles" ofType: @"trellis" inDirectory: @"Trellis"];
  TRRolePack *p = nil;
  if (path)
    {
      NSError *err = nil;
      p = [self packWithComponentsFile: path error: &err];
      if (p == nil) NSLog(@"Trellis: the %@ theme's role pack doesn't load: %@", themeName, [err localizedDescription]);
    }
  gTRThemeBundlePacks[themeName] = p ?: (id)[NSNull null];
  return p;
#else
  (void)themeName;
  return nil;
#endif
}

+ (NSArray *)packsForTheme:(NSString *)themeName
{
  NSMutableArray *out = [NSMutableArray array];
  TRRolePack *p = gTRRegisteredPacks[themeName];
  if (p) [out addObject: p];
  p = [self themeBundlePackForTheme: themeName];
  if (p) [out addObject: p];
  /* Built-in packs per theme come with later steps; the fallback serves. */
  [out addObject: [self fallbackPack]];
  for (TRRolePack *q in out)
    if (q != [self fallbackPack] && q.rolesVersion != TRRolesVersion)
      {
        if (gTRVersionWarned == nil) gTRVersionWarned = [NSMutableSet set];
        if (![gTRVersionWarned containsObject: q.name])
          {
            [gTRVersionWarned addObject: q.name];
            NSLog(@"Trellis: role pack %@ implements roles-version %ld; this Trellis implements %ld",
                  q.name, (long)q.rolesVersion, (long)TRRolesVersion);
          }
      }
  return out;
}

+ (TRRolePack *)packForRole:(NSString *)role
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if ([p.roleNames containsObject: role]) return p;
  return nil;
}

@end

/* kind= declarations come from the active theme's packs, first that has
   them. Installed by the loader before its first load. */
/* The active theme's declarations for <element kind=>, the first pack
   that has any (an empty string stops the lookup). */
static NSString *TRActiveKindDeclarations(NSString *element, NSString *kind)
{
  for (TRRolePack *p in [TRRolePack packsForTheme: [TRRolePack activeThemeName]])
    {
      NSString *d = [p declarationsForElement: element kind: kind];
      if (d) return d;
    }
  return nil;
}

/* -tr-theme-style and -tr-bordered are directives to the loader, not CSS. */
static NSArray *TRSplitDeclarations(NSString *d)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSString *piece in [d componentsSeparatedByString: @";"])
    if ([[piece stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length])
      [out addObject: piece];
  return out;
}

NSString *TRKindDirective(NSString *element, NSString *kind, NSString *name)
{
  NSString *want = [@"-tr-" stringByAppendingString: name];
  for (NSString *piece in TRSplitDeclarations(TRActiveKindDeclarations(element, kind)))
    {
      NSRange colon = [piece rangeOfString: @":"];
      if (colon.location == NSNotFound) continue;
      NSString *k = [[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([k isEqualToString: want])
        return [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
  return nil;
}

NSString *TRKindCSS(NSString *element, NSString *kind)
{
  NSMutableArray *css = [NSMutableArray array];
  for (NSString *piece in TRSplitDeclarations(TRActiveKindDeclarations(element, kind)))
    if (![[piece stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] hasPrefix: @"-tr-"])
      [css addObject: piece];
  return [css count] ? [css componentsJoinedByString: @";"] : nil;
}

void TRRolesInstallKindProvider(void)
{
  static BOOL done;
  if (done) return;
  done = YES;
  TRSetKindDeclarationsProvider(^NSString *(NSString *element, NSString *kind) {
    return TRKindCSS(element, kind);
  });
}

NSTextField *TRRoleTextLabel(NSView *v)
{
  for (NSString *ident in @[ @"tr-banner-text", @"tr-empty-state-text", @"tr-tag-text" ])
    {
      NSView *l = [TRLoader viewWithIdentifier: ident inView: v];
      if ([l isKindOfClass: [NSTextField class]]) return (NSTextField *)l;
    }
  return nil;
}

@implementation NSView (TRRoleText)
- (NSString *)tr_roleText
{
  if ([self isKindOfClass: [TRToast class]]) return [(TRToast *)self text];
  if ([self isKindOfClass: [TRDialog class]]) return [(TRDialog *)self text];
  return [TRRoleTextLabel(self) stringValue];
}
- (void)tr_setRoleText:(NSString *)text
{
  if ([self isKindOfClass: [TRToast class]]) { [(TRToast *)self setText: text]; return; }
  if ([self isKindOfClass: [TRDialog class]]) { [(TRDialog *)self setText: text]; return; }
  NSTextField *l = TRRoleTextLabel(self);
  if (l == nil) return;
  [l setStringValue: text ?: @""];
  for (NSView *v = l; [v superview] != nil; v = [v superview])
    if ([[v superview] isKindOfClass: [TRBoxView class]]) [(TRBoxView *)[v superview] invalidateSubview: v];
}
@end

static char kTREntryHelpKey, kTREntryInvalidKey, kTREntryColoursKey;

@protocol TRGSThemeStyleSetter
- (void)setGSThemeStyle:(NSString *)style;
@end

static char kTREntryPartsKey, kTREntryRowRootKey;

/* A row's meta parts, also after a group moved them to its footer. */
static NSView *TREntryPart(NSView *row, NSString *ident)
{
  NSDictionary *parts = objc_getAssociatedObject(row, &kTREntryPartsKey);
  NSView *v = parts[ident];
  return v ?: [TRLoader viewWithIdentifier: ident inView: row];
}

static NSTextField *TREntryLabel(NSView *row, NSString *ident)
{
  NSView *v = TREntryPart(row, ident);
  return [v isKindOfClass: [NSTextField class]] ? (NSTextField *)v : nil;
}

@interface TRBoxView (TRParsedStyle)
- (void)trellisSetParsedStyle:(TRStyle *)style forSubview:(NSView *)view;
@end

void TRMarkEntryRowRoot(NSView *row)
{
  objc_setAssociatedObject(row, &kTREntryRowRootKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void TRCollectEntryRows(NSView *v, NSMutableArray *out)
{
  for (NSView *s in [v subviews])
    {
      if (objc_getAssociatedObject(s, &kTREntryRowRootKey)) { [out addObject: s]; continue; }
      TRCollectEntryRows(s, out);
    }
}

/* A pack's group with a footer (id tr-group-footer: AdwPreferencesGroup's
   caption under the boxed list): its entry-rows' meta lines (help,
   status, count) move there, in row order, keeping their style; the rows
   find them through kTREntryPartsKey, so help/invalid/status still work. */
void TRGroupCollectEntryMeta(NSView *group)
{
  TRBoxView *footer = (TRBoxView *)[TRLoader viewWithIdentifier: @"tr-group-footer" inView: group];
  if (![footer isKindOfClass: [TRBoxView class]]) return;
  NSMutableArray *rows = [NSMutableArray array];
  TRCollectEntryRows(group, rows);
  for (NSView *row in rows)
    {
      NSView *meta = [TRLoader viewWithIdentifier: @"tr-entry-row-meta" inView: row];
      TRBoxView *from = (TRBoxView *)[meta superview];
      if (meta == nil || ![from isKindOfClass: [TRBoxView class]]) continue;
      NSMutableDictionary *parts = [NSMutableDictionary dictionary];
      for (NSString *ident in @[ @"tr-entry-row-meta", @"tr-entry-row-help", @"tr-entry-row-status", @"tr-entry-row-count" ])
        {
          NSView *p = [TRLoader viewWithIdentifier: ident inView: row];
          if (p) parts[ident] = p;
        }
      objc_setAssociatedObject(row, &kTREntryPartsKey, parts, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      TRStyle *st = [[from nodeForSubview: meta].style copy];
      BOOL hidden = [from isSubviewHidden: meta];
      [meta removeFromSuperview];
      [footer addSubview: meta];
      if (st) [footer trellisSetParsedStyle: st forSubview: meta];
      if (hidden) [footer setHidden: YES forSubview: meta];
    }
}

static void TREntryShow(NSView *v, BOOL show)
{
  NSView *sup = [v superview];
  if ([sup isKindOfClass: [TRBoxView class]])
    {
      if ([(TRBoxView *)sup isSubviewHidden: v] == show) [(TRBoxView *)sup setHidden: !show forSubview: v];
      [(TRBoxView *)sup invalidateSubview: v];
    }
  else [v setHidden: !show];
}

static void TREntryFields(NSView *v, NSMutableArray *out)
{
  if (([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable]) || [v isKindOfClass: [NSTextView class]])
    [out addObject: v];
  for (NSView *s in [v subviews]) TREntryFields(s, out);
}

/* Each meta label shows only with text; the line (id tr-entry-row-meta,
   in packs that have one) only when one of them does. */
static void TREntryRefreshMeta(NSView *row)
{
  BOOL any = NO;
  for (NSString *ident in @[ @"tr-entry-row-help", @"tr-entry-row-status", @"tr-entry-row-count" ])
    {
      NSTextField *l = TREntryLabel(row, ident);
      if (l == nil) continue;
      BOOL has = [[l stringValue] length] > 0;
      TREntryShow(l, has);
      any |= has;
    }
  NSView *meta = TREntryPart(row, @"tr-entry-row-meta");
  if (meta != nil) TREntryShow(meta, any);
}

@implementation NSView (TREntryRowState)
- (void)tr_setEntryRowStatus:(NSString *)status kind:(NSString *)kind
{
  NSTextField *l = TREntryLabel(self, @"tr-entry-row-status");
  if (l == nil) return;
  [l setStringValue: status ?: @""];
  NSString *c = [kind isEqualToString: @"success"] ? [TRMarkupDocument builtinCustomProperties][@"--tr-success-text"]
              : [kind isEqualToString: @"error"] ? [TRMarkupDocument builtinCustomProperties][@"--tr-error"] : nil;
  if (c != nil && [[l superview] isKindOfClass: [TRBoxView class]])
    [(TRBoxView *)[l superview] setStyleDeclarations: [NSString stringWithFormat: @"color: %@", c] forSubview: l];
  TREntryRefreshMeta(self);
}
- (void)tr_setEntryRowCount:(NSString *)count
{
  NSTextField *l = TREntryLabel(self, @"tr-entry-row-count");
  if (l == nil) return;
  [l setStringValue: count ?: @""];
  TREntryRefreshMeta(self);
}

- (NSString *)tr_entryRowInvalid { return objc_getAssociatedObject(self, &kTREntryInvalidKey); }

- (void)tr_setEntryRowHelp:(NSString *)help
{
  objc_setAssociatedObject(self, &kTREntryHelpKey, [help copy], OBJC_ASSOCIATION_COPY_NONATOMIC);
  [self tr_setEntryRowInvalid: [self tr_entryRowInvalid]];
}

- (void)tr_setEntryRowInvalid:(NSString *)message
{
  BOOL invalid = [message length] > 0;
  objc_setAssociatedObject(self, &kTREntryInvalidKey, invalid ? [message copy] : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
  NSTextField *help = TREntryLabel(self, @"tr-entry-row-help");
  NSTextField *label = TREntryLabel(self, @"tr-entry-row-label");
  /* Colours go through the label's style (a plain -setTextColor: is
     redone from it at the next layout): the pack's own colour is kept the
     first time, to come back. */
  NSMutableDictionary *orig = objc_getAssociatedObject(self, &kTREntryColoursKey);
  if (orig == nil)
    {
      orig = [NSMutableDictionary dictionary];
      for (NSArray *pair in @[ @[ @"help", help ?: [NSNull null] ], @[ @"label", label ?: [NSNull null] ] ])
        {
          NSView *l = pair[1];
          if ((id)l == [NSNull null] || ![[l superview] isKindOfClass: [TRBoxView class]]) continue;
          NSString *c = [(TRBoxView *)[l superview] nodeForSubview: l].style.otherDeclarations[@"color"];
          orig[pair[0]] = c ?: @"";
        }
      objc_setAssociatedObject(self, &kTREntryColoursKey, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
  NSString *errCSS = [TRMarkupDocument builtinCustomProperties][@"--tr-error"] ?: @"#c01c28";
  NSString *helpText = objc_getAssociatedObject(self, &kTREntryHelpKey);
  NSString *shown = invalid ? message : helpText;
  for (NSArray *pair in @[ @[ @"help", help ?: [NSNull null] ], @[ @"label", label ?: [NSNull null] ] ])
    {
      NSTextField *l = pair[1];
      if ((id)l == [NSNull null] || ![[l superview] isKindOfClass: [TRBoxView class]]) continue;
      NSString *c = invalid ? errCSS : orig[pair[0]];
      if ([c length]) [(TRBoxView *)[l superview] setStyleDeclarations: [NSString stringWithFormat: @"color: %@", c] forSubview: l];
    }
  if (help != nil) [help setStringValue: shown ?: @""];
  TREntryRefreshMeta(self);
  NSMutableArray *fields = [NSMutableArray array];
  TREntryFields(self, fields);
  for (NSView *f in fields)
    {
      if ([f respondsToSelector: @selector(setGSThemeStyle:)]) [(id<TRGSThemeStyleSetter>)f setGSThemeStyle: invalid ? @"invalid" : @""];
      [f setNeedsDisplay: YES];
    }
  [self setNeedsDisplay: YES];
}
@end

/* ---- Focus-within ---- */

static NSHashTable *gTRFocusRoots;

@interface TRFocusWithinObserver : NSObject
@end
@implementation TRFocusWithinObserver
- (void)windowDidUpdate:(NSNotification *)note { TRUpdateFocusWithin([note object]); }
@end

void TRUpdateFocusWithin(NSWindow *w)
{
  if (w == nil || [gTRFocusRoots count] == 0) return;
  id fr = [w firstResponder];
  NSView *frView = nil;
  if ([fr isKindOfClass: [NSTextView class]] && [(NSTextView *)fr isFieldEditor]
      && [[(NSTextView *)fr delegate] isKindOfClass: [NSView class]])
    frView = (NSView *)[(NSTextView *)fr delegate];   /* a text field being edited */
  else if ([fr isKindOfClass: [NSView class]])
    frView = fr;
  for (TRBoxView *root in [gTRFocusRoots allObjects])
    {
      if ([root window] != w) continue;
      BOOL on = frView != nil && frView != root && [frView isDescendantOf: root];
      if (on == [root.node hasTrellisState: @"focus-within"]) continue;
      [root.node setTrellisState: @"focus-within" active: on];
      [root setNeedsTrellisLayout];
      [root setNeedsDisplay: YES];
    }
}

void TRRegisterFocusWithinRoot(TRBoxView *root, NSString *css)
{
  if (root == nil || [css length] == 0) return;
  NSError *err = nil;
  if (![root addConditionalStyle: css when: @"(-tr-state: focus-within)" error: &err])
    {
      NSLog(@"Trellis: a pack's focus kind doesn't parse: %@", [err localizedDescription]);
      return;
    }
  if (gTRFocusRoots == nil)
    {
      static TRFocusWithinObserver *observer;
      gTRFocusRoots = [NSHashTable weakObjectsHashTable];
      observer = [TRFocusWithinObserver new];
      [[NSNotificationCenter defaultCenter] addObserver: observer selector: @selector(windowDidUpdate:)
                                                   name: NSWindowDidUpdateNotification object: nil];
    }
  [gTRFocusRoots addObject: root];
}
