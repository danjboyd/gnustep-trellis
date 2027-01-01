/* TRRoles.m - role packs and the fallback pack (since 0.13).

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRRoles.h"
#import <objc/runtime.h>
#import "TRMarkup.h"
#import "TRMarkup+Internal.h"
#import "TRElementSchema.h"
#import "TRLoader.h"
#import "TRBoxView.h"
#import "TRStyle.h"
#import "TRNode.h"
#import "TRNode+Internal.h"
#import "TRToast.h"
#import "TRDialog.h"
#ifdef GNUSTEP
#import <GNUstepGUI/GSTheme.h>
#endif

const NSInteger TRRolesVersion = 1;

void TRUpdateThemeTokens(void);   /* TRLoader.m */
void TRForgetThemeTokens(void);   /* TRLoader.m */

NSArray *TRButtonKinds(void) { return @[ @"primary", @"secondary", @"destructive", @"close", @"undo", @"flat", @"pill", @"menu", @"toolbar" ]; }
NSArray *TRFieldKinds(void) { return @[ @"search", @"title" ]; }
NSArray *TRTextAreaKinds(void) { return @[ @"document", @"quote" ]; }
NSArray *TRSplitKinds(void) { return @[ @"sidebar", @"inspector", @"bottom-panel" ]; }
NSArray *TRPopoverKinds(void) { return @[ @"suggestions" ]; }

/* The fallback pack: plain boxes and labels drawn from the theme's
   --tr-* tokens, so every role renders under any theme. */
/* The fallback pack's source is the engine's (TRFallbackRolesSource),
   so trellis-lint checks role props without AppKit. */


@implementation TRRolePack
{
  NSString *_name;
  NSInteger _version;
  TRElementRegistry *_registry;
  NSMutableDictionary<NSString *, NSString *> *_kinds;   /* "element kind" -> declarations */
  NSArray *_headerOrder;
  NSString *_formActionsPlacement;
  NSString *_entryRowMeta;
  NSArray *_formActionsOrder;
  NSString *_toastPlacement;
  NSArray *_dialogOrder;
  NSMutableDictionary<NSString *, NSString *> *_tokens;
  NSSet<NSString *> *_inherited;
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

- (NSString *)entryRowMeta { return _entryRowMeta; }
- (void)setEntryRowMeta:(NSString *)m { _entryRowMeta = [m copy]; }
+ (NSString *)entryRowMetaForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.entryRowMeta) return p.entryRowMeta;
  return @"footer";
}

- (NSString *)toastPlacement { return _toastPlacement; }
- (void)setToastPlacement:(NSString *)p { _toastPlacement = [p copy]; }

+ (NSString *)headerItemsForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.headerItems) return p.headerItems;
  return @"view";
}

+ (NSString *)headerTitlePlacementForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.headerTitlePlacement) return p.headerTitlePlacement;
  return @"window";
}

+ (NSString *)headerSearchForActiveTheme
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    if (p.headerSearch) return p.headerSearch;
  return @"field";
}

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
static NSString *gTRPackLoadError;   /* the last theme pack that failed to load */

+ (NSString *)packLoadError { return gTRPackLoadError; }

/* The --tr-* values a pack's <theme-tokens> set, read straight from the
   source so they're in scope while its components are checked (a pack
   may define tokens of its own, such as --tr-gumdrop-info). */
static NSDictionary *TRPackTokensInSource(NSString *source)
{
  NSMutableDictionary *t = [NSMutableDictionary dictionary];
  NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
    @"<theme-tokens\\b[^>]*>(.*?)</theme-tokens\\s*>" options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
  for (NSTextCheckingResult *m in [re matchesInString: source options: 0 range: NSMakeRange(0, [source length])])
    for (NSArray *d in TRThemeTokenDeclarations([source substringWithRange: [m rangeAtIndex: 1]]))
      if ([d[0] hasPrefix: @"--tr-"] && [d[1] length]) t[d[0]] = d[1];
  return t;
}

static NSArray<NSString *> *gTRLastPackSkipped;
+ (NSArray<NSString *> *)lastLoadSkipped { return gTRLastPackSkipped ?: @[]; }

+ (instancetype)packWithComponentsString:(NSString *)source name:(NSString *)name error:(NSError **)error
{
  NSDictionary *own = TRPackTokensInSource(source);
  if ([own count] == 0) return [self tr_packWithComponentsString: source name: name error: error];
  NSDictionary *saved = [TRMarkupDocument builtinCustomProperties];
  NSMutableDictionary *scope = [saved mutableCopy] ?: [NSMutableDictionary dictionary];
  [scope addEntriesFromDictionary: own];
  [TRMarkupDocument setBuiltinCustomProperties: scope];
  @try { return [self tr_packWithComponentsString: source name: name error: error]; }
  @finally { [TRMarkupDocument setBuiltinCustomProperties: saved]; }
}

+ (instancetype)tr_packWithComponentsString:(NSString *)source name:(NSString *)name error:(NSError **)error
{
  NSError *err = nil;
  /* The fallback's source is parsed once, shared with the roles' props. */
  TRMarkupDocument *doc = source == TRFallbackRolesSource() ? TRFallbackRolesDocument()
                          : [TRMarkupDocument documentWithString: source name: name error: &err];
  /* A pack written for a newer Trellis may use a property or a --tr-*
     token this one doesn't know: drop what names it (logged once), rather
     than lose the whole pack (cromatic-theme, 0.14.2). */
  NSMutableArray<NSString *> *skipped = [NSMutableArray array];
  if (doc == nil)
    {
      source = TRReadablePackSource(source, name, skipped);
      if ([skipped count]) { err = nil; doc = [TRMarkupDocument documentWithString: source name: name error: &err]; }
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
        /* A role this Trellis doesn't have (a newer one's): skipped, the
           rest of the pack loads. An unnamed component is still an error. */
        NSString *role = c.attributes[@"name"] ?: @"";
        if ([role length] == 0)
          {
            if (error)
              *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
                NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@:%lu: <component> in a role pack needs name=",
                                             name, (unsigned long)c.line]}];
            return nil;
          }
        NSLog(@"Trellis: role pack %@:%lu: skipping <component name=\"%@\">: not a role in this Trellis (written for a newer one?)",
              name, (unsigned long)c.line, role);
        [skipped addObject: [NSString stringWithFormat: @"component %@", role]];
        NSString *pat = [NSString stringWithFormat: @"<component\\b[^>]*\\bname\\s*=\\s*\"%@\"[^>]*?(/>|>.*?</component\\s*>)",
                                                    [NSRegularExpression escapedPatternForString: role]];
        NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern: pat options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
        if (re) source = [re stringByReplacingMatchesInString: source options: 0 range: NSMakeRange(0, [source length]) withTemplate: @""];
      }
  /* <kind> elements are the pack's, not components: out before the
     library is registered. */
  NSRegularExpression *kindRE = [NSRegularExpression regularExpressionWithPattern:
    @"<(kind|theme-tokens|inherit)\\b[^>]*?(/>|>.*?</(kind|theme-tokens|inherit)\\s*>)" options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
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
        NSString *t = [w stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([t length]) [out addObject: t];
      }
    return out;
  };
  if (ra[@"header-order"]) p.headerOrder = list(ra[@"header-order"]);
  if (ra[@"dialog-order"]) p.dialogOrder = list(ra[@"dialog-order"]);
  if (ra[@"toast-placement"]) p.toastPlacement = ra[@"toast-placement"];
  if (ra[@"header-items"])
    {
      if (![@[ @"view", @"native" ] containsObject: ra[@"header-items"]])
        {
          if (error)
            *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
              NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: <components header-items=\"%@\">: use view or native",
                                           name, ra[@"header-items"]]}];
          return nil;
        }
      p.headerItems = ra[@"header-items"];
    }
  if (ra[@"header-title-placement"])
    {
      if (![@[ @"window", @"header" ] containsObject: ra[@"header-title-placement"]])
        {
          if (error)
            *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
              NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: <components header-title-placement=\"%@\">: use window or header",
                                           name, ra[@"header-title-placement"]]}];
          return nil;
        }
      p.headerTitlePlacement = ra[@"header-title-placement"];
    }
  if (ra[@"header-search"])
    {
      if (![@[ @"field", @"button", @"auto" ] containsObject: ra[@"header-search"]])
        {
          if (error)
            *error = [NSError errorWithDomain: TRMarkupErrorDomain code: TRMarkupErrorBuild userInfo: @{
              NSLocalizedDescriptionKey: [NSString stringWithFormat: @"%@: <components header-search=\"%@\">: use field, button or auto",
                                           name, ra[@"header-search"]]}];
          return nil;
        }
      p.headerSearch = ra[@"header-search"];
    }
  if (ra[@"form-actions-placement"]) p.formActionsPlacement = ra[@"form-actions-placement"];
  if (ra[@"entry-row-meta"]) p.entryRowMeta = ra[@"entry-row-meta"];
  if (ra[@"form-actions-order"]) p.formActionsOrder = list(ra[@"form-actions-order"]);
  /* <inherit roles="avatar, avatar-group"/> (or role=): left to the next
     pack on purpose. */
  /* Also inherit-roles= on <components>: an attribute Trellis 0.13.x
     ignores, so a pack that names them still loads there (adwaita). */
  NSMutableSet *inherited = [NSMutableSet set];
  NSMutableArray *sources = [NSMutableArray array];
  if (ra[@"inherit-roles"]) [sources addObject: @[ ra[@"inherit-roles"], @(doc.root.line) ]];
  for (TRMarkupElement *c in doc.root.children)
    if ([c.name isEqualToString: @"inherit"])
      [sources addObject: @[ [NSString stringWithFormat: @"%@,%@", c.attributes[@"roles"] ?: @"", c.attributes[@"role"] ?: @""], @(c.line) ]];
  for (NSArray *src in sources)
      for (NSString *r in list(src[0]))
        {
          if (![TRRoleElementNames() containsObject: r])
            {
              /* A newer Trellis's role: nothing to inherit here. */
              NSLog(@"Trellis: role pack %@:%lu: skipping inherited role \"%@\": not a role in this Trellis (written for a newer one?)",
                    name, (unsigned long)[src[1] unsignedLongValue], r);
              [skipped addObject: [NSString stringWithFormat: @"inherit %@", r]];
              continue;
            }
          if ([p.roleNames containsObject: r])
            NSLog(@"Trellis: role pack %@: <inherit> names %@, which the pack also defines (its own template wins)", name, r);
          [inherited addObject: r];
        }
  p->_inherited = [inherited copy];
  gTRLastPackSkipped = [skipped copy];
  /* <theme-tokens>--tr-radius: 4px; --tr-space-m: 8px</theme-tokens>: the
     --tr-* values while this pack's theme is active. */
  for (TRMarkupElement *c in doc.root.children)
    if ([c.name isEqualToString: @"theme-tokens"])
      for (NSArray *d in TRThemeTokenDeclarations(c.text))
        {
          if ([d[0] hasPrefix: @"--tr-"] && [d[1] length]) p->_tokens[d[0]] = d[1];
          else
            NSLog(@"Trellis: role pack %@: <theme-tokens> sets only --tr-* tokens, not %@", name, d[0]);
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
- (NSSet *)inheritedRoles { return _inherited ?: [NSSet set]; }

+ (BOOL)isRoleInheritedForActiveTheme:(NSString *)role
{
  for (TRRolePack *p in [self packsForTheme: [self activeThemeName]])
    {
      if ([p.roleNames containsObject: role]) return NO;
      if ([p.inheritedRoles containsObject: role]) return YES;
    }
  return NO;
}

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
  TRForgetThemeTokens();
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

extern NSArray<NSString *> *TRBuiltinPackNames(void);   /* TRBuiltinPacks.m */
extern NSString *TRBuiltinPackSource(NSString *name);

+ (NSArray<NSString *> *)builtinPackNames { return TRBuiltinPackNames(); }

+ (TRRolePack *)builtinPackNamed:(NSString *)name
{
  static NSMutableDictionary *loaded;
  if (name == nil) return nil;
  if (loaded == nil) loaded = [NSMutableDictionary dictionary];
  id cached = loaded[name];
  if (cached) return cached == [NSNull null] ? nil : cached;
  NSString *src = TRBuiltinPackSource(name);
  NSError *err = nil;
  TRRolePack *p = src ? [self packWithComponentsString: src name: [NSString stringWithFormat: @"Trellis %@ pack", name] error: &err] : nil;
  if (src && p == nil) NSLog(@"Trellis: the built-in %@ pack doesn't load: %@", name, [err localizedDescription]);
  loaded[name] = p ?: (id)[NSNull null];
  return p;
}

/* The TrellisRolePack default: a built-in pack the user picked for the
   plain GNUstep theme. */
static TRRolePack *TRUserBuiltinPack(NSString *themeName)
{
  if (![themeName isEqualToString: @"GNUstep"]) return nil;
  NSString *name = [[NSUserDefaults standardUserDefaults] stringForKey: @"TrellisRolePack"];
  return [name length] ? [TRRolePack builtinPackNamed: name] : nil;
}

/* A theme's own built-in pack, used without asking: macOS on Cocoa
   ("Aqua"). TrellisRolePack=none turns it off (the fallback alone). */
+ (NSString *)builtinPackNameForTheme:(NSString *)themeName
{
  if ([[[NSUserDefaults standardUserDefaults] stringForKey: @"TrellisRolePack"] isEqualToString: @"none"]) return nil;
  if ([themeName isEqualToString: @"Aqua"]) return @"macOS";
  return nil;
}

+ (TRRolePack *)fallbackPack
{
  static TRRolePack *fallback;
  /* Building it compiles its components, and a control with a kind in
     one (a flat button) asks for the packs, so for this one: nil until
     it's built, not a recursion without end (a SIGILL on the first load;
     aimanager-chat). */
  static BOOL building;
  if (fallback == nil && building) return nil;
  if (fallback == nil)
    {
      NSError *err = nil;
      building = YES;
      @try { fallback = [self packWithComponentsString: TRFallbackRolesSource() name: @"Trellis fallback roles" error: &err]; }
      @finally { building = NO; }
      if (fallback == nil)
        [NSException raise: NSInternalInconsistencyException format: @"the fallback role pack doesn't load: %@",
                                                                      [err localizedDescription]];
      [fallback setDeclarations: @"background-color: var(--tr-accent); color: var(--tr-accent-text); "
                                 @"border-radius: var(--tr-radius); padding: var(--tr-space-xs) var(--tr-space-m)"
                     forElement: @"button" kind: @"primary"];
      [fallback setDeclarations: @"background-color: var(--tr-surface); color: var(--tr-danger); "
                                 @"border: 1px solid var(--tr-error-border); border-radius: var(--tr-radius); "
                                 @"padding: var(--tr-space-xs) var(--tr-space-m)"
                     forElement: @"button" kind: @"destructive"];
      [fallback setDeclarations: @"width: 220px" forElement: @"field" kind: @"search"];
      /* A side pane starts at a sidebar's width, not half the window (the
         pack gallery's sidebar-list-detail at 900). The app's own width
         on the pane wins; a drag wins over both. */
      [fallback setDeclarations: @"background-color: var(--tr-sidebar); border-right: 1px solid var(--tr-border); "
                                 @"width: 220px; min-width: 160px"
                     forElement: @"split-pane" kind: @"sidebar"];
      [fallback setDeclarations: @"background-color: var(--tr-sidebar); border-left: 1px solid var(--tr-border); "
                                 @"width: 300px; min-width: 220px"
                     forElement: @"split-pane" kind: @"inspector"];
      [fallback setDeclarations: @"background-color: var(--tr-sidebar); border-top: 1px solid var(--tr-border)"
                     forElement: @"split-pane" kind: @"bottom-panel"];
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
      /* A compact flat button for a header or tool row (aimanager-next:
         Table look, New area and Fit on the chips' line): a theme's
         header-bar button metrics (libadwaita's .flat in a header bar,
         WinUI's compact AppBarButton, a macOS toolbar item). Here it
         stays tight whatever a theme pack gives flat buttons. */
      [fallback setDeclarations: @"background-color: transparent; border-radius: var(--tr-radius-s); "
                                 @"padding: var(--tr-space-xs) var(--tr-space-s)"
                     forElement: @"button" kind: @"toolbar"];
      [fallback setDeclarations: @"background-color: var(--tr-highlight); color: var(--tr-highlight-text)"
                     forElement: @"button" kind: @"toolbar-checked"];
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
      /* Hover and pressed (0.14): a state layer over the row, so a selected
         row keeps its colour (libadwaita: 7% and 16% of the text colour).
         An action list-row and a nav-item take them. */
      for (NSString *role in @[ @"nav-item", @"list-row" ])
        {
          [fallback setDeclarations: @"-tr-tint: var(--tr-hover-fill)" forElement: role kind: @"hover"];
          [fallback setDeclarations: @"-tr-tint: var(--tr-pressed-fill)" forElement: role kind: @"pressed"];
        }
      /* Navigation first, the search in the middle, what the window is
         for at the end. */
      fallback.toastPlacement = @"bottom";
      fallback.dialogOrder = @[ @"close", @"secondary", @"flat", @"undo", @"destructive", @"primary" ];
      fallback.headerOrder = @[ @"close", @"secondary", @"flat", @"flexible-space", @"view-switcher", @"search", @"flexible-space",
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
      if (p == nil)
        {
          gTRPackLoadError = [NSString stringWithFormat: @"the %@ theme's role pack doesn't load: %@", themeName, [err localizedDescription]];
          NSLog(@"Trellis: %@", gTRPackLoadError);
        }
    }
  gTRThemeBundlePacks[themeName] = p ?: (id)[NSNull null];
  return p;
#else
  (void)themeName;
  return nil;
#endif
}

/* A theme with no role pack of its own (Gumdrop, GNUstep's default)
   draws its own buttons: the fallback's CSS-filled primary and
   destructive (flat accent and outlined red, as libadwaita) looked
   foreign among its bezels (Dan, Mail under Gumdrop). Its NSButton
   draws them, and Return still makes a primary the window's default
   button, which such themes draw as theirs. Flat and pill stay
   chromeless. */
+ (TRRolePack *)themeControlsPack
{
  static TRRolePack *pack;
  if (pack == nil)
    {
      NSError *err = nil;
      pack = [self packWithComponentsString: @"<components roles-version=\"1\"></components>"
                                       name: @"Trellis theme controls" error: &err];
      [pack setDeclarations: @"" forElement: @"button" kind: @"primary"];
      [pack setDeclarations: @"" forElement: @"button" kind: @"destructive"];
    }
  return pack;
}

+ (NSArray *)packsForTheme:(NSString *)themeName
{
  NSMutableArray *out = [NSMutableArray array];
  TRRolePack *p = gTRRegisteredPacks[themeName];
  if (p) [out addObject: p];
  p = TRUserBuiltinPack(themeName);
  if (p) [out addObject: p];
  p = [self themeBundlePackForTheme: themeName];
  if (p) [out addObject: p];
  p = [self builtinPackNamed: [self builtinPackNameForTheme: themeName]];
  if (p && ![out containsObject: p]) [out addObject: p];
  if ([out count] == 0 && [self themeControlsPack]) [out addObject: [self themeControlsPack]];
  TRRolePack *fallback = [self fallbackPack];   /* nil only while it is being built */
  if (fallback) [out addObject: fallback];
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
    {
      NSString *t = [piece stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      /* -tr-* are directives for the loader, except -tr-tint, a paint property. */
      if (![t hasPrefix: @"-tr-"] || [t hasPrefix: @"-tr-tint"]) [css addObject: piece];
    }
  return [css count] ? [css componentsJoinedByString: @";"] : nil;
}

NSString *TRResolvedKindCSS(NSString *element, NSString *kind)
{
  NSString *s = TRKindCSS(element, kind);
  if (s == nil || [s rangeOfString: @"var("].location == NSNotFound) return s;
  NSMutableDictionary *vars = [[TRMarkupDocument builtinCustomProperties] mutableCopy] ?: [NSMutableDictionary dictionary];
  [vars addEntriesFromDictionary: [TRRolePack themeTokensForActiveTheme]];
  /* A few passes, for tokens whose values use other tokens. */
  for (int pass = 0; pass < 4 && [s rangeOfString: @"var("].location != NSNotFound; pass++)
    {
      NSMutableString *out = [NSMutableString string];
      NSUInteger i = 0, n = [s length];
      while (i < n)
        {
          NSRange r = [s rangeOfString: @"var(" options: 0 range: NSMakeRange(i, n - i)];
          if (r.location == NSNotFound) { [out appendString: [s substringFromIndex: i]]; break; }
          [out appendString: [s substringWithRange: NSMakeRange(i, r.location - i)]];
          /* The matching parenthesis, so a fallback may hold its own var(). */
          NSUInteger j = NSMaxRange(r), depth = 1;
          while (j < n && depth) { unichar c = [s characterAtIndex: j++]; if (c == '(') depth++; else if (c == ')') depth--; }
          if (depth) { [out appendString: [s substringFromIndex: r.location]]; break; }
          NSString *inner = [s substringWithRange: NSMakeRange(NSMaxRange(r), j - 1 - NSMaxRange(r))];
          NSRange comma = [inner rangeOfString: @","];
          NSString *name = [(comma.location == NSNotFound ? inner : [inner substringToIndex: comma.location])
                            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          NSString *fb = comma.location == NSNotFound ? nil
            : [[inner substringFromIndex: NSMaxRange(comma)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
          [out appendString: vars[name] ?: fb ?: @""];
          i = j;
        }
      s = out;
    }
  return s;
}

void TRRolesInstallKindProvider(void)
{
  static BOOL done;
  if (done) return;
  done = YES;
  TRSetKindDeclarationsProvider(^NSString *(NSString *element, NSString *kind) {
    /* <text> (wrapping prose) takes the label type ramp too. */
    if ([element isEqualToString: @"text"]) return TRKindCSS(@"label", kind);
    return TRKindCSS(element, kind);
  });
  TRSetKindThemeDrawnProvider(^BOOL (NSString *element, NSString *kind) {
    return [TRKindDirective(element, kind, @"theme-style") length] > 0;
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
  NSString *mode = [TRRolePack entryRowMetaForActiveTheme];
  if ([mode isEqualToString: @"row"]) return;
  NSMutableArray *rows = [NSMutableArray array];
  TRCollectEntryRows(group, rows);
  if ([mode isEqualToString: @"auto"])
    {
      /* Several lines in one caption don't say which row they're for:
         they stay under their rows. One goes to the caption. */
      NSUInteger withMeta = 0;
      for (NSView *row in rows)
        for (NSString *ident in @[ @"tr-entry-row-help", @"tr-entry-row-status", @"tr-entry-row-count" ])
          {
            NSTextField *l = (NSTextField *)[TRLoader viewWithIdentifier: ident inView: row];
            if ([l isKindOfClass: [NSTextField class]] && [[l stringValue] length]) { withMeta++; break; }
          }
      if (withMeta >= 2) return;
    }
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
      /* An action row focused itself counts too (it draws the same ring). */
      BOOL on = frView != nil && [frView isDescendantOf: root];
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

/* ---- Role props after load ---- */

@interface TRBoxView (TRRolePropsParsedStyle)
- (void)trellisSetParsedStyle:(TRStyle *)style forSubview:(NSView *)view;
@end

TRStyle *TRStyleWithOwnRules(NSView *v, NSView *fresh, TRStyle *look);   /* TRLoader.m */
static char kTRRoleNameKey, kTRRolePropsKey;

/* Marks the parts of a role just built, so that views the app adds later
   aren't taken for them. A slot holds the app's own. */
static void TRMarkRoleParts(NSView *v)
{
  if ([v isKindOfClass: [NSScrollView class]]) { TRMarkRoleParts([(NSScrollView *)v documentView]); return; }
  if (![v isKindOfClass: [TRBoxView class]]) return;
  for (NSView *s in [v subviews])
    {
      TRNode *n = [(TRBoxView *)v nodeForSubview: s];
      if (n) n->_rolePart = YES;
      if (![[s identifier] hasPrefix: @"trslot-"]) TRMarkRoleParts(s);
    }
}

/* The loader notes each role it builds: its name and its props as text. */
void TRRoleNoteLoaded(NSView *v, NSString *name, NSDictionary *props)
{
  TRMarkRoleParts(v);
  NSMutableDictionary *text = [NSMutableDictionary dictionary];
  NSDictionary *schema = TRRolePropsSchema().elements[name];
  for (NSString *k in props)
    {
      if (schema[k] == nil && ![@[ @"action", @"arg", @"icon" ] containsObject: k]) continue;   /* computed */
      id val = props[k];
      if ([val isKindOfClass: [NSArray class]]) text[k] = [val componentsJoinedByString: @", "];
      else if ([val isKindOfClass: [NSNumber class]])
        text[k] = (strcmp([val objCType], @encode(BOOL)) == 0 || [val class] == [@YES class]) ? ([val boolValue] ? @"yes" : @"no")
                                                                                              : [NSString stringWithFormat: @"%g", [val doubleValue]];
      else if (val) text[k] = [val description];
    }
  objc_setAssociatedObject(v, &kTRRoleNameKey, name, OBJC_ASSOCIATION_COPY_NONATOMIC);
  objc_setAssociatedObject(v, &kTRRolePropsKey, text, OBJC_ASSOCIATION_COPY_NONATOMIC);
}

/* The role a loaded view was built for, or nil (for the frame dump). */
NSString *TRRoleNameOfView(NSView *v)
{
  return v ? objc_getAssociatedObject(v, &kTRRoleNameKey) : nil;
}

static NSString *TRXMLAttr(NSString *v)
{
  return [[[[v ?: @"" stringByReplacingOccurrencesOfString: @"&" withString: @"&amp;"]
             stringByReplacingOccurrencesOfString: @"<" withString: @"&lt;"]
            stringByReplacingOccurrencesOfString: @"\"" withString: @"&quot;"]
           stringByReplacingOccurrencesOfString: @">" withString: @"&gt;"];
}

static BOOL TRHoldsSlot(NSView *v)
{
  if ([[v identifier] hasPrefix: @"trslot-"]) return YES;
  for (NSView *s in [v subviews]) if (TRHoldsSlot(s)) return YES;
  return NO;
}

/* The fresh build's look onto the old views, while the two trees match. */
static void TRCopyLook(NSView *old, NSView *fresh)
{
  /* A part in a <scroll> (a code-block's code): through to its content. */
  if ([old isKindOfClass: [NSScrollView class]] && [fresh isKindOfClass: [NSScrollView class]])
    {
      /* Which way it scrolls follows the props too (a code-block's wrap). */
      if ([old isKindOfClass: [TRScrollBox class]] && [fresh isKindOfClass: [TRScrollBox class]]
          && [(TRScrollBox *)old scrollsHorizontally] != [(TRScrollBox *)fresh scrollsHorizontally])
        [(TRScrollBox *)old setScrollsHorizontally: [(TRScrollBox *)fresh scrollsHorizontally]];
      TRCopyLook([(NSScrollView *)old documentView], [(NSScrollView *)fresh documentView]);
      return;
    }
  if (![old isKindOfClass: [TRBoxView class]] || ![fresh isKindOfClass: [TRBoxView class]]) return;
  NSArray *os = [old subviews], *ns = [fresh subviews];
  TRBoxView *ob = (TRBoxView *)old, *nb = (TRBoxView *)fresh;
  /* Pair the role's own parts in order: same class and identifier. A
     child the app added (Mail's absolute click-catcher on each row) has
     no counterpart in the rebuilt role, and is skipped, not a reason to
     leave the parts unstyled (mail-client). It may look just like a part
     (a plain box with no identifier): only what the role was built with
     is marked as one. */
  NSUInteger next = 0;
  for (NSView *n in ns)
    {
      NSView *o = nil;
      for (NSUInteger k = next; k < [os count]; k++)
        {
          NSView *c = os[k];
          TRNode *cn = [ob nodeForSubview: c];
          if (cn != nil && !cn->_rolePart) continue;
          NSString *ci = [c identifier], *ni = [n identifier];
          if ([c class] == [n class] && (ci == ni || [ci isEqualToString: ni])) { o = c; next = k + 1; break; }
        }
      if (o == nil) continue;
      /* A slot holds the app's children: left as it is. */
      if ([[o identifier] hasPrefix: @"trslot-"]) continue;
      TRNode *nn = [nb nodeForSubview: n];
      /* A named part holding a slot (a card's head around title-end)
         still takes the template's look; an unnamed one keeps what its
         children gave it (a selected list-row's detail text). */
      if (nn && [ob nodeForSubview: o] && (!TRHoldsSlot(o) || [[o identifier] hasPrefix: @"tr-"]))
        [ob trellisSetParsedStyle: nn.style forSubview: o];
      /* Shown or hidden follows the new props for template parts (an
         empty badge); a box holding a slot keeps what its children gave it. */
      if (!TRHoldsSlot(o)) [ob setHidden: [nb isSubviewHidden: n] forSubview: o];
      /* Set only where it differs, as text or in its attributes: setting
         it lays the whole tree out. */
      if ([o isKindOfClass: [NSButton class]])
        {
          NSButton *to = (NSButton *)o, *from = (NSButton *)n;
          if (![[to title] isEqualToString: [from title]] || ![[to attributedTitle] isEqualToAttributedString: [from attributedTitle]])
            {
              [to setTitle: [from title]];
              [ob invalidateSubview: o];
            }
        }
      else if ([o isKindOfClass: [NSTextField class]])
        {
          NSTextField *to = (NSTextField *)o, *from = (NSTextField *)n;
          if (![[to stringValue] isEqualToString: [from stringValue]]
              || ![[to attributedStringValue] isEqualToAttributedString: [from attributedStringValue]])
            {
              [to setStringValue: [from stringValue]];
              [ob invalidateSubview: o];
            }
        }
      TRCopyLook(o, n);
    }
}

@implementation NSView (TRRoleProps)
- (NSString *)tr_roleValueForProp:(NSString *)prop
{
  return [objc_getAssociatedObject(self, &kTRRolePropsKey) objectForKey: prop];
}

- (BOOL)tr_setRoleValue:(NSString *)value forProp:(NSString *)prop
{
  if (prop == nil) return NO;
  return [self tr_setRoleValues: @{ prop: value ?: (id)[NSNull null] }];
}

- (BOOL)tr_setRoleValues:(NSDictionary<NSString *, id> *)values
{
  NSString *name = objc_getAssociatedObject(self, &kTRRoleNameKey);
  NSDictionary *props = objc_getAssociatedObject(self, &kTRRolePropsKey);
  /* In a box, or a root box of its own (a template's row before the app
     adds it to its list). */
  BOOL inBox = [[self superview] isKindOfClass: [TRBoxView class]];
  if (name == nil || values == nil || (!inBox && ![self isKindOfClass: [TRBoxView class]])) return NO;
  NSMutableDictionary *p = [props mutableCopy] ?: [NSMutableDictionary dictionary];
  for (NSString *prop in values)
    {
      id value = values[prop];
      if (![prop isKindOfClass: [NSString class]]) return NO;
      if (TRRolePropsSchema().elements[name][prop] == nil && ![@[ @"icon" ] containsObject: prop]) return NO;
      if ([value isKindOfClass: [NSNull class]]) [p removeObjectForKey: prop];
      else if ([value isKindOfClass: [NSString class]]) p[prop] = value;
      else return NO;
    }
  if ([p isEqualToDictionary: props ?: @{}]) return YES;
  NSMutableString *src = [NSMutableString stringWithFormat: @"<row><%@ id=\"tr-role-rebuild\" no-outlet=\"yes\"", name];
  for (NSString *k in p) [src appendFormat: @" %@=\"%@\"", k, TRXMLAttr(p[k])];
  [src appendFormat: @"/></row>"];
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"role" error: &err];
  TRBoxView *fresh = doc ? [TRLoader loadDocument: doc owner: nil error: &err] : nil;
  NSView *nv = fresh ? [TRLoader viewWithIdentifier: @"tr-role-rebuild" inView: fresh] : nil;
  if (![nv isKindOfClass: [TRBoxView class]]) return NO;   /* not a value the prop takes */
  NSView *freshParent = [nv superview];
  TRStyle *rootStyle = [freshParent isKindOfClass: [TRBoxView class]] ? [(TRBoxView *)freshParent nodeForSubview: nv].style : nil;
  if (rootStyle != nil) rootStyle = TRStyleWithOwnRules(self, nv, rootStyle);
  if (rootStyle != nil && inBox)
    [(TRBoxView *)[self superview] trellisSetParsedStyle: rootStyle forSubview: self];
  else if (rootStyle != nil)
    {
      ((TRBoxView *)self).node.style = rootStyle;   /* a root: its own node */
      [(TRBoxView *)self setNeedsTrellisLayout];
    }
  TRCopyLook(self, nv);
  objc_setAssociatedObject(self, &kTRRolePropsKey, p, OBJC_ASSOCIATION_COPY_NONATOMIC);
  [self setNeedsDisplay: YES];
  return YES;
}
@end

@implementation NSView (TRAvatar)
- (NSString *)tr_avatarName { return [self tr_roleValueForProp: @"name"]; }
- (void)tr_setAvatarName:(NSString *)name
{
  if ([objc_getAssociatedObject(self, &kTRRoleNameKey) isEqualToString: @"avatar"])
    [self tr_setRoleValue: name forProp: @"name"];
}
@end
