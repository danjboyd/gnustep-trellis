/* trellis-lint - checks Trellis layouts without running them.

     trellis-lint frames.json...                 layout rules on render output
     trellis-lint Screen.trellis [--owner X.h]   syntax, styles, and bindings:
                                                 every id must be an outlet and
                                                 every action a method of the
                                                 owner class declared in X.h
                 [--schema S.json]               app-defined elements and the
                                                 allow-list, as exported by
                                                 TRElementRegistry: every
                                                 element and prop error

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <Foundation/Foundation.h>
#import "TRMotion.h"
#import "TRArguments.h"
#import "TRLint.h"
#import "TRMarkup.h"
#import "TRGradient.h"
#import "TRTransform.h"
#import "TRMarkup+Internal.h"
#import "TRBindingTest.h"
#import "TRStyle.h"
#import "TRElementSchema.h"

static int gErrors = 0, gWarnings = 0;
static TRElementSchema *gSchema;   /* --schema */
static BOOL gTokensOnly;            /* --tokens-only */
static BOOL gRoles;                 /* --roles */

static void TRReport(NSString *where, NSString *sev, NSString *rule, NSString *msg)
{
  if ([sev isEqualToString: @"error"]) gErrors++; else gWarnings++;
  printf("%s: %s [%s] %s\n", [where UTF8String], [sev UTF8String], [rule UTF8String], [msg UTF8String]);
}

/* Outlets (properties and IBOutlet ivars) and action selectors declared
   in an Objective-C header, for the @interface named `cls` (or the first
   @interface if cls is nil). A light scan, not a compiler. */
static BOOL TRScanHeader(NSString *path, NSString *cls, NSMutableSet *outlets, NSMutableSet *actions,
                         NSString **foundClass)
{
  NSString *src = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
  if (src == nil) return NO;
  NSRegularExpression *iface = [NSRegularExpression regularExpressionWithPattern:
    @"@interface\\s+(\\w+)[^\\n]*\\n([\\s\\S]*?)@end" options: 0 error: NULL];
  NSRegularExpression *prop = [NSRegularExpression regularExpressionWithPattern:
    @"@property\\s*(?:\\([^)]*\\))?([^;]*);" options: 0 error: NULL];
  NSRegularExpression *lastWord = [NSRegularExpression regularExpressionWithPattern:
    @"(\\w+)\\s*$" options: 0 error: NULL];
  NSRegularExpression *ivar = [NSRegularExpression regularExpressionWithPattern:
    @"IBOutlet\\s+\\w+\\s*\\*?\\s*(\\w+)\\s*;" options: 0 error: NULL];
  NSRegularExpression *meth = [NSRegularExpression regularExpressionWithPattern:
    @"^\\s*-\\s*\\(\\s*(?:IBAction|void)\\s*\\)\\s*(\\w+)\\s*:" options: NSRegularExpressionAnchorsMatchLines error: NULL];
  BOOL found = NO;
  for (NSTextCheckingResult *m in [iface matchesInString: src options: 0 range: NSMakeRange(0, [src length])])
    {
      NSString *name = [src substringWithRange: [m rangeAtIndex: 1]];
      if (cls && ![name isEqualToString: cls]) continue;
      NSString *body = [src substringWithRange: [m rangeAtIndex: 2]];
      NSRange all = NSMakeRange(0, [body length]);
      for (NSTextCheckingResult *p in [prop matchesInString: body options: 0 range: all])
        {
          /* "NSTextField *a, *b" declares a and b. */
          NSString *decl = [body substringWithRange: [p rangeAtIndex: 1]];
          for (NSString *piece in [decl componentsSeparatedByString: @","])
            {
              NSTextCheckingResult *w = [lastWord firstMatchInString: piece options: 0
                                                               range: NSMakeRange(0, [piece length])];
              if (w) [outlets addObject: [piece substringWithRange: [w rangeAtIndex: 1]]];
            }
        }
      for (NSTextCheckingResult *p in [ivar matchesInString: body options: 0 range: all])
        {
          /* KVC binds id="title" to an ivar _title too. */
          NSString *nm = [body substringWithRange: [p rangeAtIndex: 1]];
          [outlets addObject: nm];
          if ([nm hasPrefix: @"_"] && [nm length] > 1) [outlets addObject: [nm substringFromIndex: 1]];
        }
      for (NSTextCheckingResult *p in [meth matchesInString: body options: 0 range: all])
        [actions addObject: [[body substringWithRange: [p rangeAtIndex: 1]] stringByAppendingString: @":"]];
      *foundClass = name;
      found = YES;
      if (cls == nil) break;
    }
  return found;
}

/* ---- Colour pairing (Dark appearance / dark themes) ---- */

/* The element's colour declarations, later rules winning. */
static NSDictionary *TRColourDecls(TRMarkupDocument *doc, TRMarkupElement *e)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    {
      if (m.condition != nil) continue;   /* container-query overlays: not checked */
      for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
        {
          NSRange colon = [decl rangeOfString: @":"];
          if (colon.location == NSNotFound) continue;
          NSString *k = [[[decl substringToIndex: colon.location] stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
          NSString *v = [[[decl substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
          if ([k isEqualToString: @"background"]) k = @"background-color";
          if ([k isEqualToString: @"background-color"] || [k isEqualToString: @"color"]) d[k] = v;
        }
    }
  return d;
}

/* A colour that doesn't follow the appearance: not a system colour,
   transparent or currentColor. */
static BOOL TRIsFixedColour(NSString *v)
{
  if ([v length] == 0) return NO;
  static NSSet *dynamic;
  if (dynamic == nil)
    dynamic = [NSSet setWithObjects: @"transparent", @"currentcolor", @"inherit",
      @"canvas", @"canvastext", @"field", @"fieldtext", @"buttonface", @"buttontext", @"buttonborder",
      @"graytext", @"highlight", @"highlighttext", @"selecteditem", @"selecteditemtext",
      @"accentcolor", @"accentcolortext", @"linktext", @"mark", @"marktext",
      @"-tr-window-background", @"-tr-separator", @"-tr-secondary-text", @"-tr-error", @"-tr-success",
      @"-tr-warning-background", @"-tr-warning-text", @"-tr-success-text",
      @"-tr-warning-foreground", @"-tr-success-tint", @"-tr-error-tint", @"-tr-warning-tint", @"-tr-error-border",
      @"-tr-hover-fill", @"-tr-pressed-fill", @"-tr-subtle-fill", @"-tr-code-fill", nil];
  if ([v hasPrefix: @"-tr-system("]) return NO;   /* the theme's colour list: follows the appearance */
  if ([v hasPrefix: @"-tr-state-"]) return NO;    /* state colours (0.14): per appearance */
  return ![dynamic containsObject: v];
}

/* Elements whose text draws straight onto their parent's background
   (buttons, pop-ups and fields have their own themed backgrounds). */
static BOOL TRDrawsTextOnParent(TRMarkupElement *e)
{
  NSString *n = e.name;
  return [n isEqualToString: @"label"] || [n isEqualToString: @"text"]
      || [n isEqualToString: @"checkbox"] || [n isEqualToString: @"radio"];
}

static void TRLintColours(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      NSDictionary *d = TRColourDecls(doc, e);
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *bg = d[@"background-color"], *fg = d[@"color"];
      if (TRDrawsTextOnParent(e) && TRIsFixedColour(fg))
        {
          /* Fixed text colour: the nearest background must be fixed too. */
          NSString *under = nil;
          for (TRMarkupElement *p = e.parent; p != nil && under == nil; p = p.parent)
            under = TRColourDecls(doc, p)[@"background-color"];
          if (!TRIsFixedColour(bg) && !TRIsFixedColour(under))
            TRReport(where, @"warning", @"colour-pair", [NSString stringWithFormat:
              @"color %@ is fixed, but the background behind it follows the appearance; in a dark appearance it may vanish. Use a system colour (CanvasText, GrayText) or set a background", fg]);
        }
      if (TRIsFixedColour(bg) && ![e.name isEqualToString: @"button"] && ![e.name isEqualToString: @"popup"]
          && ![e.name isEqualToString: @"field"])
        {
          /* Fixed background: text drawn on it must not follow the appearance. */
          NSUInteger loose = 0;
          NSMutableArray *stack = [NSMutableArray arrayWithObject: e];
          while ([stack count])
            {
              TRMarkupElement *x = [stack lastObject];
              [stack removeLastObject];
              NSDictionary *xd = (x == e) ? d : TRColourDecls(doc, x);
              if (x != e && xd[@"background-color"] != nil) continue;   /* covered by its own background */
              if (TRDrawsTextOnParent(x) && xd[@"color"] == nil) loose++;
              [stack addObjectsFromArray: x.children];
            }
          if (loose > 0)
            TRReport(where, @"warning", @"colour-pair", [NSString stringWithFormat:
              @"background %@ is fixed, but %lu text element(s) on it use the system text colour; in a dark appearance they vanish. Use system colours (Canvas, CanvasText) or set color on them",
              bg, (unsigned long)loose]);
        }
    }
}

/* hidden on the element or an ancestor (the loader's reading: bare,
   "hidden" or yes hide; no/false/off/0 don't). */
static BOOL TRLintHidden(TRMarkupElement *e)
{
  for (; e != nil; e = e.parent)
    {
      NSString *h = e.attributes[@"hidden"];
      if (h == nil) continue;
      NSString *l = [h lowercaseString];
      if (![l isEqualToString: @"no"] && ![l isEqualToString: @"false"]
          && ![l isEqualToString: @"off"] && ![l isEqualToString: @"0"])
        return YES;
    }
  return NO;
}

/* Accessibility: every control needs a name assistive apps can read. */
static void TRLintAccessibility(TRMarkupDocument *doc, NSString *path)
{
  /* A role pack's bodies are templates: {icon} and the like are props,
     and the loader names some controls in code (a fold toggle from its
     heading), so these rules can't judge them. */
  if ([doc.root.name isEqualToString: @"components"]) return;
  NSMutableSet *labelled = [NSMutableSet set];
  NSMutableDictionary *byId = [NSMutableDictionary dictionary];
  for (TRMarkupElement *e in [doc allElements])
    {
      if ([e identifier]) byId[[e identifier]] = e;
      if (e.attributes[@"label-for"]) [labelled addObject: e.attributes[@"label-for"]];
    }
  NSSet *ids = [NSSet setWithArray: [byId allKeys]];
  NSSet *needsLabel = [NSSet setWithObjects: @"field", @"textarea", @"tokens", @"popup", @"slider", @"progress", @"image", @"view",
                                             @"segmented", @"switch", @"stepper", @"color-well", @"date-picker", nil];
  NSSet *titled = [NSSet setWithObjects: @"button", @"checkbox", @"radio", nil];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSDictionary *a = e.attributes;
      NSString *target = a[@"label-for"];
      if (target && ![ids containsObject: target])
        TRReport(where, @"error", @"label-for", [NSString stringWithFormat: @"label-for=\"%@\": no element with that id", target]);
      else if (target && TRLintHidden(byId[target]) && !TRLintHidden(e))
        TRReport(where, @"warning", @"label-for", [NSString stringWithFormat:
          @"label-for=\"%@\": that element is hidden but this label isn't; hide them together (wrap both in one box and hide it)", target]);
      /* A segment without a title has no name to read or click. A view
         switcher's items too: a pack may draw an item as its icon alone,
         but the title is still its name and its tooltip (a header's
         icon-only view switcher). */
      BOOL switcher = [e.name isEqualToString: @"view-switcher"];
      if ([e.name isEqualToString: @"segmented"] || switcher)
        {
          NSString *itemName = switcher ? @"view-item" : @"item";
          NSUInteger blank = 0;
          for (TRMarkupElement *c in e.children)
            if ([c.name isEqualToString: itemName]
                && [[(c.attributes[@"title"] ?: c.text ?: @"") stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
              blank++;
          if (a[@"items"])
            for (NSString *t in [a[@"items"] componentsSeparatedByString: @","])
              if ([[t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] length] == 0) blank++;
          if (blank)
            TRReport(where, @"warning", @"unlabeled", [NSString stringWithFormat:
              @"<%@> has %lu item(s) with no title: every segment needs text", e.name, (unsigned long)blank]);
        }
      /* items="A, B" is comma-separated; "A|B" or "A; B" makes one item. */
      if (([e.name isEqualToString: @"segmented"] || [e.name isEqualToString: @"popup"]) && a[@"items"]
          && [a[@"items"] rangeOfString: @","].location == NSNotFound
          && ([a[@"items"] rangeOfString: @"|"].location != NSNotFound || [a[@"items"] rangeOfString: @";"].location != NSNotFound))
        TRReport(where, @"warning", @"items", [NSString stringWithFormat:
          @"<%@ items=\"%@\"> is one item: separate items with commas, items=\"A, B, C\"", e.name, a[@"items"]]);
      /* tabindex: an integer; a positive one in a template is shared by
         every copy, so all the copies jump ahead of the rest of the
         screen (and of each other's order). */
      NSString *ti = a[@"tabindex"];
      if (ti)
        {
          NSScanner *sc = [NSScanner scannerWithString: ti];
          NSInteger tv = 0;
          if (![sc scanInteger: &tv] || ![sc isAtEnd])
            TRReport(where, @"error", @"tabindex", [NSString stringWithFormat: @"tabindex=\"%@\": use a whole number", ti]);
          else if (tv > 0)
            for (TRMarkupElement *p = e.parent; p; p = p.parent)
              if ([p.name isEqualToString: @"template"])
                {
                  TRReport(where, @"warning", @"tabindex", [NSString stringWithFormat:
                    @"tabindex=\"%ld\" in a <template>: every copy shares it, so the copies jump ahead of the rest of the screen; leave Tab in document order (drop it, or use -1)", (long)tv]);
                  break;
                }
        }
      /* disabled: yes/no, on a control or a container of controls. */
      NSString *dis = a[@"disabled"];
      if (dis)
        {
          NSString *l = dis;   /* case as the loader reads it */
          BOOL known = [l length] == 0 || [l isEqualToString: @"disabled"]
            || [@[ @"yes", @"true", @"on", @"1", @"no", @"false", @"off", @"0" ] containsObject: l];
          if (!known)
            TRReport(where, @"error", @"disabled", [NSString stringWithFormat: @"disabled=\"%@\": use yes or no", dis]);
          else if (!TRPresses(e) && [@[ @"label", @"text", @"image", @"spacer", @"separator", @"progress" ] containsObject: e.name])
            TRReport(where, @"warning", @"disabled", [NSString stringWithFormat:
              @"<%@ disabled> has no effect: only controls (and containers of them) can be disabled", e.name]);
        }
      NSString *role = a[@"role"];
      if (role && ![role isEqualToString: @"group"] && ![role isEqualToString: @"none"])
        TRReport(where, @"error", @"role", [NSString stringWithFormat: @"role \"%@\" is not supported (use group or none)", role]);
      if ([a[@"icon"] length] && ![TRIconNameList() containsObject: a[@"icon"]])
        TRReport(where, @"warning", @"icon", [NSString stringWithFormat:
          @"icon=\"%@\" is not a Trellis icon, so the theme must have it (as \"%@\" or \"%@-symbolic\"); "
          @"Trellis's: %@", a[@"icon"], a[@"icon"], a[@"icon"], [TRIconNameList() componentsJoinedByString: @", "]]);
      /* An icon-only button must say what it does. */
      if (a[@"icon"] && [e.name isEqualToString: @"button"] && ![a[@"a11y-label"] length]
          && [[(a[@"title"] ?: e.text ?: @"") stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
        {
          TRReport(where, @"error", @"icon-label", [NSString stringWithFormat:
            @"<button icon=\"%@\"> has no accessible name: add a11y-label=\"...\" (what it does, e.g. \"Close\")", a[@"icon"]]);
          continue;
        }
      if ([role isEqualToString: @"none"] || [a[@"a11y-label"] length]) continue;
      if ([e identifier] && [labelled containsObject: [e identifier]]) continue;
      /* A control in an <entry-row label=...> is named by the row (roles). */
      if ([e.parent.name isEqualToString: @"entry-row"] && [e.parent.attributes[@"label"] length]) continue;
      if ([e.parent.name isEqualToString: @"list-row"] && [a[@"slot"] isEqualToString: @"end"] && [e.parent.attributes[@"title"] length]) continue;
      if ([e.parent.name isEqualToString: @"switch-row"] && [e.parent.attributes[@"title"] length]) continue;
      NSString *n = e.name;
      if ([needsLabel containsObject: n])
        {
          if (([n isEqualToString: @"field"] || [n isEqualToString: @"textarea"] || [n isEqualToString: @"tokens"]) && [a[@"placeholder"] length]) continue;
          NSString *ident = [e identifier];
          TRReport(where, @"warning", @"unlabeled", ident
            ? [NSString stringWithFormat: @"<%@ id=\"%@\"> has no accessible name: add a <label label-for=\"%@\">, a11y-label=\"...\", or role=\"none\" if it's decorative", n, ident, ident]
            : [NSString stringWithFormat: @"<%@> has no accessible name: add a11y-label=\"...\" (or an id and a <label label-for>), or role=\"none\" if it's decorative", n]);
        }
      else if ([titled containsObject: n])
        {
          NSString *t = [(a[@"title"] ?: e.text ?: @"") stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
          if ([t length] == 0)
            TRReport(where, @"warning", @"unlabeled", [NSString stringWithFormat:
              @"<%@> has no title: put it in the element's text, <%@>Title</%@>, or use a11y-label=\"...\"", n, n, n]);
        }
    }
}

/* The element's unconditional declarations, later ones winning. */
static NSDictionary *TRAllDecls(TRMarkupDocument *doc, TRMarkupElement *e)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
    {
      if (m.condition != nil) continue;
      for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
        {
          NSRange colon = [decl rangeOfString: @":"];
          if (colon.location == NSNotFound) continue;
          NSString *k = [[[decl substringToIndex: colon.location] stringByTrimmingCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
          d[k] = [[decl substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet:
                   [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
    }
  return d;
}

/* Children of display: block don't grow or shrink (since 0.6), so flex,
   flex-grow, flex-shrink and flex-basis on them do nothing. */
static void TRLintBlockChildren(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      if (e.parent == nil || ![TRAllDecls(doc, e.parent)[@"display"] isEqualToString: @"block"]) continue;
      NSDictionary *d = TRAllDecls(doc, e);
      for (NSString *k in @[@"flex", @"flex-grow", @"flex-shrink", @"flex-basis"])
        if (d[k])
          {
            NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
            TRReport(where, @"warning", @"block-flex", [NSString stringWithFormat:
              @"<%@> %@ has no effect: its parent is display: block, whose children don't grow or shrink", e.name, k]);
            break;
          }
    }
}

/* Only boxes (column, row, box) and scroll views draw a background or a
   border; on a control or a label those declarations draw nothing. A
   <button> draws its own background and rounded corners (0.12), not a
   border. */
static void TRLintLeafBoxStyles(TRMarkupDocument *doc, NSString *path)
{
  /* Roles (0.13) are boxes their pack builds. */
  NSSet *boxes = [[NSSet setWithObjects: @"column", @"row", @"box", @"scroll", @"split", @"virtual", @"canvas", @"connector", @"template", @"popover", @"tokens", @"nav-stack", @"nav-page", @"swipe-actions", @"if", @"else", @"each", @"menu", nil]
                   setByAddingObjectsFromSet: TRRoleElementNames()];
  for (TRMarkupElement *e in [doc allElements])
    {
      if ([boxes containsObject: e.name] || [e.name isEqualToString: @"item"]) continue;
      NSDictionary *d = TRAllDecls(doc, e);
      NSMutableArray *found = [NSMutableArray array];
      BOOL button = [e.name isEqualToString: @"button"];
      /* Fields and textareas draw a background (0.13), and a field takes
         border: none (no bezel). */
      BOOL fieldLike = [e.name isEqualToString: @"field"] || [e.name isEqualToString: @"textarea"];
      for (NSString *k in @[@"background", @"background-color", @"border", @"border-color", @"border-style", @"border-radius"])
        {
          NSString *val = [[d[k] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
          BOOL noBorder = [val isEqualToString: @"none"] || [val isEqualToString: @"hidden"] || [val isEqualToString: @"0"];
          if (d[k] && !([e.name isEqualToString: @"scroll"] && [k hasPrefix: @"background"])
              && !(button && ([k hasPrefix: @"background"] || [k hasPrefix: @"border"]))
              && !(fieldLike && [k hasPrefix: @"background"])
              && !([e.name isEqualToString: @"field"] && ([k isEqualToString: @"border"] || [k isEqualToString: @"border-style"]) && noBorder))
            [found addObject: k];
        }
      if ([found count] == 0) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      TRReport(where, @"warning", @"leaf-box-style", [NSString stringWithFormat:
        @"<%@> doesn't draw %@: only boxes draw backgrounds and borders; wrap it in a <row> and style the row", e.name,
        [found componentsJoinedByString: @", "]]);
    }
}

/* text-align: left and right stay put in right-to-left text (dir="rtl");
   start and end follow the direction, as the layout does. */
static void TRLintPhysicalAlign(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *v = [[TRAllDecls(doc, e)[@"text-align"] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] lowercaseString];
      if (![v isEqualToString: @"left"] && ![v isEqualToString: @"right"]) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      TRReport(where, @"warning", @"physical-align", [NSString stringWithFormat:
        @"<%@> text-align: %@ stays on the %@ in right-to-left text; use %@, which follows the direction",
        e.name, v, v, [v isEqualToString: @"left"] ? @"start" : @"end"]);
    }
}

/* A structural pseudo-class (:nth-child(odd) ...) matched inside a
   <template>: it is resolved once, against the template, so every copy
   (every <virtual> row) gets the same answer, not one per row index. */
static void TRLintTemplateStructural(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      BOOL inTemplate = NO;
      for (TRMarkupElement *p = e; p != nil; p = p.parent)
        if ([p.name isEqualToString: @"template"]) { inTemplate = YES; break; }
      if (!inTemplate) continue;
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        if (m.usesStructuralPseudoClass)
          {
            NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
            TRReport(where, @"warning", @"template-structural", [NSString stringWithFormat:
              @"<%@> in a <template> matches a structural pseudo-class (rule at line %lu): it is matched once, "
              @"against the template, so every copy gets the same style, not one per row; style rows by index "
              @"in code (the virtual box's delegate) instead", e.name, (unsigned long)m.line]);
            break;
          }
    }
}

/* Properties TRStyle accepts but nothing applies (TRUnsupportedProperties):
   a stylesheet written for a browser loads, and these do nothing. One
   warning per element, naming them. */
/* bind-class=, bind-state= and bind-enabled= (0.15): their syntax, a
   bind-class where the loader refuses it, and :state(name) rules no
   bind-state= in the document sets (a warning: code can set one). */
/* <if>, <else> and <each> (0.15): in the right place, and an <each> with
   something to type in says which copy is whose. */
static BOOL TRHasEditable(TRMarkupElement *e)
{
  for (TRMarkupElement *c in e.children)
    if ([@[ @"field", @"textarea", @"tokens" ] containsObject: c.name] || TRHasEditable(c)) return YES;
  return NO;
}

static void TRLintRegions(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      if (!TRIsRegionName(e.name)) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *why = TRRegionProblem(e);
      if (why) TRReport(where, @"error", @"region", why);
      else if ([e.name isEqualToString: @"each"] && e.attributes[@"key"] == nil && TRHasEditable(e))
        TRReport(where, @"warning", @"each-key", @"<each> with something to type in needs key=: without it, new objects "
                                                 @"for the same items build new views, and typed text is lost");
    }
}

/* <menu> and menu= (0.18): the menu's there, right, and used. */
static void TRLintMenus(TRMarkupDocument *doc, NSString *path)
{
  NSMutableSet *used = [NSMutableSet set];
  for (TRMarkupElement *e in [doc allElements])
    if (e.attributes[@"menu"]) [used addObject: e.attributes[@"menu"]];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *m = e.attributes[@"menu"];
      if (m && TRMenuNamed(m, e, doc) == nil)
        TRReport(where, @"error", @"menu", [NSString stringWithFormat: @"menu=\"%@\": no <menu> here has that id", m]);
      if (![e.name isEqualToString: @"menu"]) continue;
      NSString *why = TRMenuProblem(e);
      if (why) TRReport(where, @"error", @"menu", why);
      else if (![used containsObject: e.attributes[@"id"]])
        TRReport(where, @"warning", @"menu", [NSString stringWithFormat: @"no element has menu=\"%@\" (fine if your code opens it)", e.attributes[@"id"]]);
    }
}

/* key= on a <button> (0.18): a key, one button each, not one that editing
   text needs, and something to do. */
static void TRLintKeys(TRMarkupDocument *doc, NSString *path)
{
  NSMutableDictionary *seen = [NSMutableDictionary dictionary];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *k = e.attributes[@"key"];
      if (k == nil || ![e.name isEqualToString: @"button"]) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *why = nil;
      TRKeyModifiers m = 0;
      NSString *key = TRParseKey(k, &m, &why);
      if (key == nil) { TRReport(where, @"error", @"key", why); continue; }
      BOOL inDialog = NO, repeated = NO;
      TRMarkupElement *component = nil;
      for (TRMarkupElement *p = e.parent; p; p = p.parent)
        {
          if ([p.name isEqualToString: @"dialog"]) inDialog = YES;
          if ([p.name isEqualToString: @"template"] || [p.name isEqualToString: @"each"]) repeated = YES;
          if ([p.name isEqualToString: @"component"]) component = p;
        }
      if (e.attributes[@"action"] == nil && !inDialog)
        TRReport(where, @"error", @"key", [NSString stringWithFormat: @"key=\"%@\" on a <button> with no action=", k]);
      if (repeated)
        TRReport(where, @"warning", @"key", [NSString stringWithFormat:
          @"key=\"%@\" on a button that's repeated: only the first one gets it", k]);
      if (m == TRKeyCommand && [key length] == 1 && [@"cvxaz" rangeOfString: key].location != NSNotFound)
        TRReport(where, @"warning", @"key", [NSString stringWithFormat:
          @"key=\"%@\": the button takes it before a text field can (copy, paste, cut, select all, undo)", k]);
      /* One of <if> and <else> is there at a time, and a dialog has its
         own window. */
      if (inDialog || component) continue;
      NSString *same = [NSString stringWithFormat: @"%lu %@", (unsigned long)m, key];
      TRMarkupElement *first = seen[same];
      if (first == nil) { seen[same] = e; continue; }
      BOOL either = NO;
      for (TRMarkupElement *p = e; p; p = p.parent)
        if ([p.name isEqualToString: @"else"] || [p.name isEqualToString: @"if"]) either = YES;
      if (!either)
        TRReport(where, @"error", @"key", [NSString stringWithFormat:
          @"key=\"%@\" is the button's on line %lu too: only the first one gets it", k, (unsigned long)first.line]);
    }
}

static BOOL TRSaysText(TRMarkupElement *e)
{
  NSDictionary *a = e.attributes;
  if ([a[@"a11y-label"] length]) return YES;
  if ([@[ @"label", @"text" ] containsObject: e.name] && (a[@"bind"] || [a[@"text"] length]
      || [[[e text] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] || [e.children count])) return YES;
  for (TRMarkupElement *c in e.children) if (![c.name isEqualToString: @"swipe-actions"] && TRSaysText(c)) return YES;
  return NO;
}

/* A control inside something that is one itself. */
static TRMarkupElement *TRControlIn(TRMarkupElement *e)
{
  static NSSet *controls;
  if (controls == nil)
    controls = [NSSet setWithObjects: @"button", @"checkbox", @"radio", @"switch", @"popup", @"segmented", @"slider", @"stepper", @"color-well",
                                      @"date-picker", @"field", @"textarea", @"tokens", @"a", nil];
  for (TRMarkupElement *c in e.children)
    {
      if ([c.name isEqualToString: @"swipe-actions"] || [c.name isEqualToString: @"menu"]) continue;
      if ([controls containsObject: c.name] || (c.attributes[@"action"] && TRPresses(c))) return c;
      TRMarkupElement *in = TRControlIn(c);
      if (in) return in;
    }
  return nil;
}

/* action= on what isn't a control. */
static void TRLintPressed(TRMarkupElement *e, NSString *where)
{
  if ([e.attributes[@"role"] length]) return;
  if (![e.name isEqualToString: @"image"] && !TRSaysText(e))      /* an image is asked for its own above */
    TRReport(where, @"warning", @"press", [NSString stringWithFormat:
      @"<%@ action> has no name for assistive apps: add a11y-label=\"...\", or a <label> in it", e.name]);
  TRMarkupElement *c = TRControlIn(e);
  if (c) TRReport(where, @"warning", @"press", [NSString stringWithFormat:
    @"<%@ action> has a <%@> in it (line %lu): it's one button to a screen reader, which may not reach the one inside. "
    @"Put the action on what's beside it, or offer the inner one in the menu= too", e.name, c.name, (unsigned long)c.line]);
}

static void TRLintStateBindings(TRMarkupDocument *doc, NSString *path)
{
  BOOL library = [doc.root.name isEqualToString: @"components"];
  NSMutableSet *set = [NSMutableSet set];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      for (NSString *k in @[ @"bind-class", @"bind-state" ])
        {
          NSString *v = e.attributes[k];
          if (v == nil) continue;
          BOOL states = [k isEqualToString: @"bind-state"];
          NSString *why = nil;
          NSArray *list = TRParseBindingList(v, states ? TRBindingNamesStates : TRBindingNamesClasses, &why);
          if (list == nil) TRReport(where, @"error", @"binding", [NSString stringWithFormat: @"%@=: %@", k, why]);
          if (states) for (NSArray *p in list) [set addObject: p[0]];
          if (states) continue;
          if (library) TRReport(where, @"error", @"binding", @TR_BIND_CLASS_SHARED);
        }
      NSString *vp = e.attributes[@"bind-value"] ? TRBindValueProblem(e) : nil;
      if (vp) TRReport(where, @"error", @"binding", [NSString stringWithFormat: @"bind-value=: %@", vp]);
      if (e.attributes[@"bind-value"]) [set addObject: @"invalid"];   /* a refused value's */
      if (e.attributes[@"bind-var"])
        {
          NSString *why = nil;
          NSArray *list = TRParseBindingList(e.attributes[@"bind-var"], TRBindingNamesProperties, &why);
          if (list == nil) TRReport(where, @"error", @"binding", [NSString stringWithFormat: @"bind-var=: %@", why]);
          else if (library) TRReport(where, @"error", @"binding", @TR_BIND_VAR_SHARED);
          for (NSArray *p in list)
            if (![doc tr_usesProperty: p[0]])
              TRReport(where, @"warning", @"var-unused", [NSString stringWithFormat: @"bind-var= sets %@, but no style here has var(%@)", p[0], p[0]]);
        }
      NSString *tip = e.attributes[@"bind-tooltip"];
      if (tip && (!TRIsBindingPath(tip) || [tip hasPrefix: @"!"]))
        TRReport(where, @"error", @"binding", [NSString stringWithFormat: @"bind-tooltip=\"%@\": use a key path", tip]);
      NSString *sight = TRSightProblem(e);
      if (sight) TRReport(where, @"error", @"visible", sight);
      else if (e.attributes[@"visible-action"] && !library)
        {
          BOOL scrolled = NO;
          for (TRMarkupElement *p = e.parent; p != nil && !scrolled; p = p.parent)
            scrolled = [@[ @"scroll", @"virtual", @"table", @"outline", @"template" ] containsObject: p.name];
          if (!scrolled) TRReport(where, @"warning", @"visible", @"visible-action= is sent when the element comes into sight in a <scroll>, <virtual>, <table> or <outline>: "
                                                                 @"there is none around it here");
        }
      NSString *sizes = TRSizeWindowProblem(e);
      if (sizes) TRReport(where, @"error", @"size-window", sizes);
      NSString *drag = TRDragProblem(e);
      if (drag && !TRIsRegionName(e.name)) TRReport(where, @"error", @"drag", drag);
      NSString *text = TRTextSelectionProblem(e);
      if (text) TRReport(where, @"error", @"text-selection", text);
      NSString *fixed = text ? nil : TRTextSelectionWarning(e);
      if (fixed) TRReport(where, @"warning", @"text-selection", fixed);
      NSString *selects = TRSelectionProblem(e);
      if (selects) TRReport(where, @"error", @"selection", selects);
      NSString *stepper = [e.name isEqualToString: @"stepper"] ? TRStepperProblem(e) : nil;
      if (stepper) TRReport(where, @"error", @"stepper", stepper);
      NSString *date = [e.name isEqualToString: @"date-picker"] ? TRDatePickerProblem(e) : nil;
      NSString *pop = [e.name isEqualToString: @"popover"] ? TRPopoverProblem(e, doc) : nil;
      NSString *image = [e.name isEqualToString: @"image"] ? TRImageProblem(e) : nil;
      if (image) TRReport(where, @"error", @"image", image);
      if (pop) TRReport(where, @"error", @"popover", pop);
      if (date) TRReport(where, @"error", @"date-picker", date);
      if ([e.name isEqualToString: @"disclosure"] || [e.name isEqualToString: @"row-list"])
        {
          NSString *problem = TRFoldProblem(e);
          if (problem) TRReport(where, @"error", @"bind-expanded", problem);
        }
      if ([e.name isEqualToString: @"outline"])
        {
          NSString *problem = TROutlineProblem(e);
          if (problem) TRReport(where, @"error", @"outline", problem);
        }
      if ([e.name isEqualToString: @"table-column"])
        {
          NSString *problem = TRTableColumnProblem(e);
          if (problem) TRReport(where, @"error", @"table-column", problem);
        }
      NSString *press = TRPressProblem(e);
      if (press) TRReport(where, @"error", @"press", press);
      else if (e.attributes[@"action"] && TRPresses(e)) TRLintPressed(e, where);
      if ([e.name isEqualToString: @"nav-stack"] || [e.name isEqualToString: @"nav-page"])
        {
          NSString *problem = TRNavProblem(e);
          if (problem) TRReport(where, @"error", @"nav-stack", problem);
        }
      if (e.attributes[@"bind-focus"])
        {
          NSString *problem = TRBindFocusProblem(e);
          if (problem) TRReport(where, @"error", @"binding", [@"bind-focus=: " stringByAppendingString: problem]);
        }
      for (NSString *k in @[ @"bind-hidden", @"bind-enabled" ])
        {
          NSString *v = e.attributes[k], *why = nil;
          if (v && TRParseTest(v, &why) == nil)
            TRReport(where, @"error", @"binding", [NSString stringWithFormat: @"%@=\"%@\": %@", k, v, why]);
        }
    }
  if (library) return;   /* a pack styles states its users' documents set */
  for (NSArray *u in [doc tr_customStatesUsed])
    if (![set containsObject: u[0]])
      TRReport([NSString stringWithFormat: @"%@:%@", path, u[1]], @"warning", @"state-unset", [NSString stringWithFormat:
        @":state(%@): no bind-state= in this document sets it (fine if your code does)", u[0]]);
}

/* All an element's declarations by name, the last one said. */
static NSDictionary *TRLintDeclared(TRMarkupDocument *doc, TRMarkupElement *e)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  for (TRMatchedDeclarations *m in [doc declarationsForElement: e]) [d addEntriesFromDictionary: TRMotionDeclarations(m.declarations)];
  return d;
}

/* cqw and its kin (0.17), in a container that takes its width from what's
   in it: in a row, with no width or flex of its own. */
static void TRLintContainerUnits(TRMarkupDocument *doc, NSString *path)
{
  NSRegularExpression *unit = [NSRegularExpression regularExpressionWithPattern: @"(?<![\\w.#-])[-+]?[\\d.]+cq(min|max|w|i)(?![\\w-])"
                                                                        options: NSRegularExpressionCaseInsensitive error: NULL];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSDictionary *own = TRLintDeclared(doc, e);
      NSString *with = nil;
      for (NSString *p in [[own allKeys] sortedArrayUsingSelector: @selector(compare:)])
        if ([unit firstMatchInString: own[p] options: 0 range: NSMakeRange(0, [own[p] length])]) { with = p; break; }
      if (with == nil) continue;
      TRMarkupElement *c = e.parent;
      NSDictionary *d = nil;
      for (; c != nil; c = c.parent)
        {
          d = TRLintDeclared(doc, c);
          if (d[@"container-type"] && ![d[@"container-type"] isEqualToString: @"normal"]) break;
        }
      if (c == nil || c.parent == nil) continue;
      NSString *way = TRLintDeclared(doc, c.parent)[@"flex-direction"];
      if (way ? ![way hasPrefix: @"row"] : ![c.parent.name isEqualToString: @"row"]) continue;
      BOOL sized = NO;
      for (NSString *p in @[ @"width", @"inline-size", @"flex", @"flex-basis", @"flex-grow" ]) if (d[p]) sized = YES;
      if (sized) continue;
      TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"warning", @"container-units",
        [NSString stringWithFormat: @"<%@> %@: %@ is part of its container's width, and <%@> on line %lu has none of its own; give it a width or flex-grow",
          e.name, with, own[with], c.name, (unsigned long)c.line]);
    }
}

/* Anchor positioning (0.17): a name no anchor-name in the document says,
   on an element or in a rule for a class that isn't on one yet. */
static void TRLintAnchors(TRMarkupDocument *doc, NSString *path)
{
  NSRegularExpression *names = [NSRegularExpression regularExpressionWithPattern: @"--[\\w-]+" options: 0 error: NULL];
  NSRegularExpression *by = [NSRegularExpression regularExpressionWithPattern: @"anchor(?:-size)?\\(\\s*(--[\\w-]+)" options: NSRegularExpressionCaseInsensitive error: NULL];
  NSRegularExpression *rule = [NSRegularExpression regularExpressionWithPattern: @"anchor-name\\s*:\\s*([^;}\"']*)" options: NSRegularExpressionCaseInsensitive error: NULL];
  NSMutableSet *there = [NSMutableSet set];
  void (^add)(NSString *) = ^(NSString *v) {
    for (NSTextCheckingResult *m in [names matchesInString: v options: 0 range: NSMakeRange(0, [v length])]) [there addObject: [v substringWithRange: [m range]]];
  };
  NSString *text = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL] ?: @"";
  text = [text stringByReplacingOccurrencesOfString: @"(?s)<!--.*?-->|/\\*.*?\\*/" withString: @"" options: NSRegularExpressionSearch range: NSMakeRange(0, [text length])];
  for (NSTextCheckingResult *m in [rule matchesInString: text options: 0 range: NSMakeRange(0, [text length])]) add([text substringWithRange: [m rangeAtIndex: 1]]);
  /* One made at run time could be any. */
  if ([text rangeOfString: @"anchor-name:\\s*[^;}\"']*(var\\(|\\{)" options: NSRegularExpressionSearch].location != NSNotFound) return;
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *v = TRLintDeclared(doc, e)[@"anchor-name"];
      if (v) add(v);
    }
  for (TRMarkupElement *e in [doc allElements])
    {
      NSDictionary *own = TRLintDeclared(doc, e);
      NSMutableSet *said = [NSMutableSet set];
      for (NSString *p in [[own allKeys] sortedArrayUsingSelector: @selector(compare:)])
        {
          NSString *v = own[p];
          NSMutableArray *used = [NSMutableArray array];
          if ([p isEqualToString: @"position-anchor"] && [v hasPrefix: @"--"]) [used addObject: v];
          for (NSTextCheckingResult *m in [by matchesInString: v options: 0 range: NSMakeRange(0, [v length])]) [used addObject: [v substringWithRange: [m rangeAtIndex: 1]]];
          for (NSString *n in used)
            {
              if ([there containsObject: n] || [said containsObject: n]) continue;
              [said addObject: n];
              TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"warning", @"anchor-name",
                [NSString stringWithFormat: @"<%@> %@: nothing in this document has anchor-name: %@", e.name, p, n]);
            }
        }
    }
}

/* view-transition-name (0.16): one name for all the copies of a view. */
static void TRLintTransitionNames(TRMarkupDocument *doc, NSString *path)
{
  for (TRMarkupElement *e in [doc allElements])
    {
      BOOL copies = NO;
      for (TRMarkupElement *a = e.parent; a != nil; a = a.parent)
        if ([@[ @"each", @"template" ] containsObject: a.name]) copies = YES;
      if (!copies) continue;
      for (TRMatchedDeclarations *m in [doc rawDeclarationsForElement: e])
        {
          NSString *v = TRMotionDeclarations(m.declarations)[@"view-transition-name"];
          if (v == nil || [@[ @"auto", @"none" ] containsObject: [v lowercaseString]]
              || [v rangeOfString: @"var("].location != NSNotFound || [v rangeOfString: @"{"].location != NSNotFound) continue;
          TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"warning", @"transition-name",
            [NSString stringWithFormat: @"<%@> view-transition-name: %@ is the same for every copy, so none moves by it; use auto, or a var() set with bind-var=", e.name, v]);
          break;
        }
    }
}

/* animation (0.16): names with no @keyframes, and frames that say what
   can't be painted between. */
static void TRLintAnimations(TRMarkupDocument *doc, NSString *path)
{
  NSDictionary *frames = [doc tr_keyframes];
  for (NSString *name in [[frames allKeys] sortedArrayUsingSelector: @selector(compare:)])
    {
      NSMutableSet *said = [NSMutableSet set];
      for (TRKeyframe *k in TRKeyframesNamed(name, frames[name][0]))
        {
          for (NSString *p in k->names)
            if (TRMotionKindOf(p) == TRMotionLayout || (TRMotionKindOf(p) == TRMotionNone && ![p hasPrefix: @"animation-"])) [said addObject: p];
        }
      if ([said count])
        TRReport([NSString stringWithFormat: @"%@:%@", path, frames[name][2]], @"warning", @"animation", [NSString stringWithFormat:
          @"@keyframes %@: %@ does nothing there: only colours, opacity, border-radius and transform do", name,
          [[[said allObjects] sortedArrayUsingSelector: @selector(compare:)] componentsJoinedByString: @", "]]);
    }
  for (TRMarkupElement *e in [doc allElements])
    {
      NSMutableSet *missing = [NSMutableSet set];
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        for (NSString *n in TRAnimationNames(TRMotionDeclarations(m.declarations)))
          if (frames[n] == nil) [missing addObject: n];
      for (NSString *n in [[missing allObjects] sortedArrayUsingSelector: @selector(compare:)])
        TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"warning", @"animation",
          [NSString stringWithFormat: @"<%@> animation: no @keyframes %@ in this document", e.name, n]);
    }
}

static NSSet *TRKnownElements(void);

static void TRLintUnsupported(TRMarkupDocument *doc, NSString *path)
{
  NSSet *unsupported = TRUnsupportedProperties();
  for (TRMarkupElement *e in [doc allElements])
    {
      NSMutableArray *found = [NSMutableArray array];
      /* box-shadow is drawn for boxes (and roles, which are boxes), not
         for controls and labels. */
      static NSSet *boxes;
      if (boxes == nil) boxes = [[NSSet setWithObjects: @"column", @"row", @"box", @"scroll", @"split", @"virtual", @"canvas", @"nav-stack", @"nav-page", nil]
                                  setByAddingObjectsFromSet: TRRoleElementNames()];
      /* transform: what's wrong with one. */
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
          {
            NSString *t = [decl stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]], *why = nil;
            if ([[t lowercaseString] hasPrefix: @"transform-origin:"])
              {
                NSString *o = TRValueWithProperties([t substringFromIndex: 17], [doc customPropertiesForElement: e]);
                if (o && !TRTransformOrigin(o, 1, 1, NULL, NULL))
                  TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"error", @"transform",
                           [NSString stringWithFormat: @"transform-origin:%@: one or two of left, right, top, bottom, center, px and %%", o]);
              }
            if ([[t lowercaseString] hasPrefix: @"-tr-content-transition:"])
              {
                NSString *o = TRValueWithProperties([t substringFromIndex: 23], [doc customPropertiesForElement: e]);
                TRTransitionItem *it = nil;
                NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
                if (o && !TRContentTransition(o, &it))
                  TRReport(where, @"error", @"content-transition",
                           [NSString stringWithFormat: @"-tr-content-transition:%@: none, or numeric with a time and a curve (numeric 250ms ease-out)", o]);
                else if (it != nil && ![e.name isEqualToString: @"label"])
                  TRReport(where, @"warning", @"content-transition",
                           [NSString stringWithFormat: @"-tr-content-transition does nothing on <%@>: only a <label> on one line has numbers that roll", e.name]);
              }
            if (![[t lowercaseString] hasPrefix: @"transform:"]) continue;
            NSString *v = TRValueWithProperties([t substringFromIndex: 10], [doc customPropertiesForElement: e]);
            if (v && !TRTransformFromString([v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]], NULL, &why))
              TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column], @"error", @"transform", why);
          }
      /* A gradient or a material: what's wrong with it, and where only a
         colour can be drawn. */
      NSMutableArray *backs = [NSMutableArray array];
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        for (NSString *decl in [m.declarations componentsSeparatedByString: @";"])
          {
            NSString *t = [decl stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            for (NSString *p in @[ @"background:", @"background-color:" ])
              if ([[t lowercaseString] hasPrefix: p])
                [backs addObject: TRValueWithProperties([t substringFromIndex: [p length]], [doc customPropertiesForElement: e]) ?: @""];
          }
      for (NSString *b in [NSOrderedSet orderedSetWithArray: backs])
        {
          NSString *at = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
          NSString *why = TRBackgroundProblem(b);
          if (why) TRReport(at, @"error", @"background", why);
          else if (TRIsGradient(b) && ([@[ @"canvas", @"split" ] containsObject: e.name]
                                       || (![boxes containsObject: e.name] && ![e.name isEqualToString: @"popover"] && [TRKnownElements() containsObject: e.name])))
            TRReport(at, @"warning", @"background", [NSString stringWithFormat: @"<%@> draws no gradient: put it on a <box> around, or give it a colour", e.name]);
        }
      /* z-index (0.14) orders a <canvas>'s children; elsewhere it does nothing. */
      BOOL canvasChild = e.parent != nil && [e.parent.name isEqualToString: @"canvas"];
      for (NSString *k in [[TRAllDecls(doc, e) allKeys] sortedArrayUsingSelector: @selector(compare:)])
        if ([unsupported containsObject: k] || ([k isEqualToString: @"box-shadow"] && ![boxes containsObject: e.name])
            || ([k isEqualToString: @"z-index"] && !canvasChild))
          [found addObject: k];
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSMutableDictionary *moves = [TRAllDecls(doc, e) mutableCopy];
      if (moves[@"transition"])
        {
          NSMutableDictionary *l = [(TRTransitionLonghands(moves[@"transition"]) ?: @{}) mutableCopy];
          [l addEntriesFromDictionary: moves];
          moves = l;
        }
      BOOL starts = NO, goes = TRTransitionItems(moves) != nil;
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        {
          if (m.condition == nil) continue;
          if ([m.condition rangeOfString: @"-tr-starting"].location != NSNotFound) starts = YES;
          else if ([m.declarations rangeOfString: @"transition"].location != NSNotFound) goes = YES;
        }
      if (starts && !goes)
        TRReport(where, @"warning", @"transition", [NSString stringWithFormat:
          @"<%@> has an @starting-style and no transition: it does nothing", e.name]);
      for (TRTransitionItem *it in TRTransitionItems(moves))
        if (![it->property isEqualToString: @"all"] && TRMotionKindOf(it->property) == TRMotionNone)
          TRReport(where, @"warning", @"transition", [NSString stringWithFormat:
            @"<%@> transition: %@ changes at once: colours, opacity, border-radius, transform, sizes, margins, padding, gaps and insets have values between",
            e.name, it->property]);
      if ([found count] == 0) continue;
      TRReport(where, @"warning", @"unsupported", [NSString stringWithFormat:
        @"<%@> %@ %@ accepted but not applied by Trellis yet: %@ no effect", e.name,
        [found componentsJoinedByString: @", "], [found count] > 1 ? @"are" : @"is",
        [found count] > 1 ? @"they have" : @"it has"]);
    }
}

static NSSet *TRKnownElements(void)
{
  NSSet *known = [NSSet setWithObjects:
    @"column", @"row", @"box", @"scroll", @"split", @"virtual", @"canvas", @"connector", @"template",
    @"label", @"text", @"field", @"button", @"checkbox", @"radio", @"popup", @"segmented", @"item",
    @"slider", @"stepper", @"color-well", @"date-picker", @"progress", @"image", @"separator", @"spacer", @"view", @"textarea", @"popover", @"preview", @"tokens", @"switch", @"fold-button",
    @"table", @"table-column", @"outline", @"nav-stack", @"nav-page", @"rich-text", @"swipe-actions", @"if", @"else", @"each", @"menu",
    @"a", @"b", @"strong", @"i", @"em", @"code", @"br", @"span", nil];
  return [known setByAddingObjectsFromSet: TRRoleElementNames()];
}

/* A theme role pack (a <components> root, loaded with
   +[TRRolePack packWithComponentsString:]): the checks the pack loader
   makes, so a pack lints clean where it loads (mail-client: Mail's
   GumdropCompose.trellis failed as "unknown element <components>"). */
static void TRLintRolePack(TRMarkupDocument *doc, NSString *path)
{
  NSSet *top = [NSSet setWithObjects: @"kind", @"component", @"theme-tokens", @"inherit", @"style", nil];
  NSSet *known = [TRKnownElements() setByAddingObjectsFromArray: @[ @"slot", @"prop", @"state", @"fallback" ]];
  for (TRMarkupElement *c in doc.root.children)
    {
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)c.line, (unsigned long)c.column];
      if (![top containsObject: c.name])
        {
          TRReport(where, @"error", @"role-pack", [NSString stringWithFormat:
            @"<%@> in a role pack: it holds <kind>, <component>, <theme-tokens>, <inherit> and <style>", c.name]);
          continue;
        }
      if ([c.name isEqualToString: @"theme-tokens"])
        {
          /* The loader keeps only --tr-* names with a value and logs the
             rest (cromatic-theme: a comment glued to the first token lost
             it, and the pack still checked clean). */
          for (NSArray *d in TRThemeTokenDeclarations(c.text))
            {
              if (![d[0] hasPrefix: @"--tr-"])
                TRReport(where, @"error", @"role-pack", [NSString stringWithFormat:
                  @"<theme-tokens> sets only --tr-* tokens, not \"%@\" (the loader drops it)", d[0]]);
              else if (![d[1] length])
                TRReport(where, @"error", @"role-pack", [NSString stringWithFormat:
                  @"<theme-tokens>: %@ has no value (the loader drops it)", d[0]]);
            }
        }
      if ([c.name isEqualToString: @"inherit"])
        for (NSString *r in [[NSString stringWithFormat: @"%@,%@", c.attributes[@"roles"] ?: @"", c.attributes[@"role"] ?: @""]
                              componentsSeparatedByString: @","])
          {
            NSString *t = [r stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([t length] && ![TRRoleElementNames() containsObject: t])
              TRReport(where, @"warning", @"pack-unknown", [NSString stringWithFormat:
                @"<inherit> names \"%@\", not a role in this Trellis: the loader skips it", t]);
          }
      if ([c.name isEqualToString: @"kind"] && (![c.attributes[@"element"] length] || ![c.attributes[@"name"] length]))
        TRReport(where, @"error", @"role-pack",
                 @"<kind> needs element= and name= (<kind element=\"button\" name=\"primary\">declarations</kind>)");
      if ([c.name isEqualToString: @"component"])
        {
          NSString *n = c.attributes[@"name"] ?: @"";
          TRMarkupElement *bad = nil;
          NSString *why = TRComponentStates(c, NULL, &bad);
          if (why)
            TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)(bad ?: c).line, (unsigned long)(bad ?: c).column],
                     @"error", @"component", why);
          if ([n length] == 0)
            TRReport(where, @"error", @"role-pack", @"<component> in a role pack needs name=");
          else if (TRIsRegionName(n))
            TRReport(where, @"error", @"region", [NSString stringWithFormat:
              @"<component name=\"%@\">: <%@> is a built-in element since 0.15; rename the component", n, n]);
          else if (![TRRoleElementNames() containsObject: n])
            {
              /* The loader skips it and loads the rest (since 0.14.2). */
              TRReport(where, @"warning", @"pack-unknown", [NSString stringWithFormat:
                @"<component name=\"%@\">: not a role in this Trellis, so the loader skips it (trellis-lint --print-roles lists them)", n]);
              continue;
            }
          NSMutableArray *stack = [NSMutableArray arrayWithArray: c.children];
          while ([stack count])
            {
              TRMarkupElement *e = [stack lastObject];
              [stack removeLastObject];
              if (![known containsObject: e.name])
                TRReport([NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column],
                         @"error", @"element", [NSString stringWithFormat:
                           @"unknown element <%@> in a role's body; see docs/agents.md section 2", e.name]);
              [stack addObjectsFromArray: e.children];
            }
        }
    }
}

/* Elements the loader knows (TRLoader.m); anything else fails to load. */
static void TRLintElements(TRMarkupDocument *doc, NSString *path)
{
  if ([doc.root.name isEqualToString: @"components"])
    {
      TRLintRolePack(doc, path);
      return;
    }
  if (gTokensOnly)
    for (NSDictionary *f in TRTokensOnlyFindings(doc))
      TRReport([NSString stringWithFormat: @"%@:%@", path, f[@"line"]], @"error", f[@"rule"], f[@"message"]);
  if (gRoles)
    for (NSDictionary *f in TRRolesFindings(doc))
      TRReport([NSString stringWithFormat: @"%@:%@", path, f[@"line"]], f[@"severity"], f[@"rule"], f[@"message"]);
  if (gSchema)
    {
      /* Registered elements, their props and the allow-list. */
      for (NSDictionary *f in [gSchema findingsForDocument: doc])
        TRReport([NSString stringWithFormat: @"%@:%@:%@", path, f[@"line"], f[@"column"]],
                 @"error", f[@"rule"], f[@"message"]);
      return;
    }
  NSSet *known = TRKnownElements();
  for (TRMarkupElement *e in [doc allElements])
    if (![known containsObject: e.name])
      {
        NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
        TRReport(where, @"error", @"element", [NSString stringWithFormat:
          @"unknown element <%@>; see docs/agents.md section 2 for the elements Trellis has", e.name]);
      }
}

/* A role pack's own --tr-* tokens (<theme-tokens>), in scope while it's
   read, as +[TRRolePack packWithComponentsString:] does. */
static NSDictionary *TRPackTokensInFile(NSString *path)
{
  NSString *source = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
  NSMutableDictionary *t = [NSMutableDictionary dictionary];
  if ([source rangeOfString: @"<theme-tokens"].location == NSNotFound) return t;
  NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
    @"<theme-tokens\\b[^>]*>(.*?)</theme-tokens\\s*>" options: NSRegularExpressionDotMatchesLineSeparators error: NULL];
  for (NSTextCheckingResult *m in [re matchesInString: source options: 0 range: NSMakeRange(0, [source length])])
    for (NSString *piece in [[source substringWithRange: [m rangeAtIndex: 1]] componentsSeparatedByString: @";"])
      {
        NSRange colon = [piece rangeOfString: @":"];
        if (colon.location == NSNotFound) continue;
        NSString *k = [[piece substringToIndex: colon.location] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        NSString *v = [[piece substringFromIndex: NSMaxRange(colon)] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([k hasPrefix: @"--tr-"] && [v length]) t[k] = v;
      }
  return t;
}

static void TRLintTrellisFile(NSString *path, NSString *header);
static void TRLintTrellis(NSString *path, NSString *header)
{
  NSDictionary *own = TRPackTokensInFile(path);
  if ([own count] == 0) { TRLintTrellisFile(path, header); return; }
  NSDictionary *saved = [TRMarkupDocument builtinCustomProperties];
  NSMutableDictionary *scope = [saved mutableCopy] ?: [NSMutableDictionary dictionary];
  [scope addEntriesFromDictionary: own];
  [TRMarkupDocument setBuiltinCustomProperties: scope];
  @try { TRLintTrellisFile(path, header); }
  @finally { [TRMarkupDocument setBuiltinCustomProperties: saved]; }
}

static void TRLintTrellisFile(NSString *path, NSString *header)
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithContentsOfFile: path error: &err];
  if (doc == nil)
    {
      /* A role pack that names a property or --tr-* token this Trellis
         doesn't know still loads, without it (TRReadablePackSource): a
         warning per name, then the rest is checked. */
      NSString *source = [NSString stringWithContentsOfFile: path encoding: NSUTF8StringEncoding error: NULL];
      NSMutableArray<NSString *> *skipped = [NSMutableArray array];
      if (source && [source rangeOfString: @"<components"].location != NSNotFound)
        {
          NSString *readable = TRReadablePackSource(source, path, skipped);
          NSError *e2 = nil;
          if ([skipped count]) doc = [TRMarkupDocument documentWithString: readable name: path error: &e2];
          if (doc)
            for (NSString *what in skipped)
              TRReport(path, @"warning", @"pack-unknown", [NSString stringWithFormat:
                @"%@ isn't known to this Trellis: the loader drops what uses it and loads the rest of the pack", what]);
        }
      if (doc == nil)
        {
          TRReport(path, @"error", @"syntax", [err localizedDescription]);
          return;
        }
    }
  /* Ids are unique per scope: the main tree, and each template or pack
     component (their copies are separate trees). A component is a scope
     by its own name, not only when doc.templates holds it: with a
     libs-base 1.32 toolchain it didn't, and two components sharing an id
     were reported as a duplicate. */
  NSMutableDictionary *scopes = [NSMutableDictionary dictionary];
  for (TRMarkupElement *e in [doc allElements])
    {
      NSString *ident = [e identifier];
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      TRMarkupElement *scope = nil;
      for (TRMarkupElement *p = e.parent; p; p = p.parent)
        if ([p.name isEqualToString: @"template"] || [p.name isEqualToString: @"component"] || [p.name isEqualToString: @"each"]) { scope = p; break; }
      if (scope == nil)
        for (NSString *k in doc.templates)
          for (TRMarkupElement *p = e; p; p = p.parent)
            if (p == doc.templates[k]) scope = p;
      NSValue *key = [NSValue valueWithNonretainedObject: scope];
      NSMutableSet *ids = scopes[key];
      if (ids == nil) scopes[key] = ids = [NSMutableSet set];
      if (ident && [ids containsObject: ident])
        TRReport(where, @"error", @"duplicate-id", [NSString stringWithFormat: @"id '%@' is used twice", ident]);
      if (ident) [ids addObject: ident];
      /* Unitless lengths are accepted but are not CSS. */
      for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
        {
          NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
            @"(?:^|;)\\s*(width|height|min-width|min-height|max-width|max-height|gap|padding|margin|flex-basis|top|left|right|bottom)\\s*:\\s*([1-9][0-9.]*)\\s*(?:;|$)"
                                                                               options: 0 error: NULL];
          NSTextCheckingResult *r = [re firstMatchInString: m.declarations options: 0
                                                     range: NSMakeRange(0, [m.declarations length])];
          if (r)
            TRReport(where, @"warning", @"unitless", [NSString stringWithFormat: @"%@: %@ has no unit (write %@px)",
                       [m.declarations substringWithRange: [r rangeAtIndex: 1]],
                       [m.declarations substringWithRange: [r rangeAtIndex: 2]],
                       [m.declarations substringWithRange: [r rangeAtIndex: 2]]]);
        }
    }
  /* <virtual>: templates only, and template= names one of them. */
  for (TRMarkupElement *e in [doc allElements])
    {
      if (![e.name isEqualToString: @"virtual"]) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSMutableSet *ids = [NSMutableSet set];
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"template"] || c.attributes[@"id"] == nil || [c.children count] != 1)
            TRReport(where, @"error", @"virtual", [NSString stringWithFormat:
              @"<virtual> may only contain <template id=\"...\"> elements with one child each, not <%@>", c.name]);
          else
            [ids addObject: c.attributes[@"id"]];
        }
      NSString *t = e.attributes[@"template"];
      /* template= may name a registered component, a row being one use. */
      BOOL component = t != nil && ![ids containsObject: t] && gSchema.elements[t] != nil;
      if ([ids count] == 0 && !component)
        TRReport(where, @"error", @"virtual", @"<virtual> has no <template>");
      NSMutableArray *in = [NSMutableArray arrayWithArray: e.children];
      NSString *stateful = component && [gSchema tr_hasState: t] ? t : nil;
      while (stateful == nil && [in count])
        {
          TRMarkupElement *c = [in lastObject];
          [in removeLastObject];
          [in addObjectsFromArray: c.children];
          if ([gSchema tr_hasState: c.name]) stateful = c.name;
        }
      if (stateful)
        TRReport(where, @"warning", @"row-state", [NSString stringWithFormat:
          @"<%@> has <state>, which a <virtual>'s row loses when it scrolls away: keep it in the item, or use <each key=>", stateful]);
      if (t && !component && ![ids containsObject: t])
        TRReport(where, @"error", @"virtual", [NSString stringWithFormat: @"template=\"%@\" is not one of its <template>s", t]);
      NSString *why = TRVirtualProblem(e);
      if (why) TRReport(where, @"error", @"virtual", why);
      else if ([e.attributes[@"axis"] isEqualToString: @"horizontal"])
        {
          if ([[e.attributes[@"dir"] lowercaseString] isEqualToString: @"rtl"])
            TRReport(where, @"warning", @"virtual",
              @"<virtual axis=\"horizontal\" dir=\"rtl\">: its first item is still at the left. Only what's in each item goes right to left");
          /* Across a row it stretches; down a column nothing gives it a height. */
          BOOL sized = [@[ @"row", @"split" ] containsObject: e.parent.name ?: @""];
          for (TRMatchedDeclarations *m in [doc declarationsForElement: e])
            for (NSString *d in [m.declarations componentsSeparatedByString: @";"])
                {
                  NSString *k = [[[d componentsSeparatedByString: @":"][0] stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
                  NSString *v = [d substringFromIndex: MIN([d length], [d rangeOfString: @":"].location == NSNotFound ? [d length] : [d rangeOfString: @":"].location + 1)];
                  v = [v stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
                  if ([@[ @"height", @"aspect-ratio", @"flex-grow", @"flex-basis", @"position", @"grid-area" ] containsObject: k]
                      || ([k isEqualToString: @"min-height"] && [v doubleValue] > 0)
                      || ([k isEqualToString: @"flex"] && ![v isEqualToString: @"none"])) sized = YES;
                }
          if (!sized)
            TRReport(where, @"warning", @"virtual",
              @"<virtual axis=\"horizontal\"> has no height, so it doesn't show: its items are as tall as it is. Give it height: or flex:");
        }
    }
  /* <split>: direction and divider values, at least one pane. */
  for (TRMarkupElement *e in [doc allElements])
    {
      if (![e.name isEqualToString: @"split"]) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *dir = e.attributes[@"direction"];
      if (dir && ![dir isEqualToString: @"row"] && ![dir isEqualToString: @"column"])
        TRReport(where, @"error", @"split", [NSString stringWithFormat: @"direction=\"%@\": use row or column", dir]);
      NSString *div = e.attributes[@"divider"];
      if (div && ![div isEqualToString: @"thin"] && ![div isEqualToString: @"thick"] && ![div isEqualToString: @"pane"])
        TRReport(where, @"error", @"split", [NSString stringWithFormat: @"divider=\"%@\": use thin, thick or pane", div]);
      if ([e.children count] == 0)
        TRReport(where, @"error", @"split", @"<split> has no panes");
    }
  /* <segmented>: items, tracking, selection. */
  for (TRMarkupElement *e in [doc allElements])
    {
      if (![e.name isEqualToString: @"segmented"]) continue;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSMutableArray *titles = [NSMutableArray array];
      NSUInteger chosen = 0;
      for (TRMarkupElement *c in e.children)
        {
          if (![c.name isEqualToString: @"item"])
            {
              TRReport(where, @"error", @"segmented", [NSString stringWithFormat:
                @"<segmented> may only contain <item> elements, not <%@>", c.name]);
              continue;
            }
          NSString *sel = c.attributes[@"selected"];
          if ([sel isEqualToString: @"yes"] || [sel isEqualToString: @"true"]) chosen++;
          [titles addObject: c.attributes[@"title"] ?: [c text] ?: @""];
        }
      for (NSString *t in [e.attributes[@"items"] componentsSeparatedByString: @","])
        [titles addObject: [t stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
      if ([titles count] == 0)
        TRReport(where, @"error", @"segmented", @"<segmented> has no items (use <item> children or items=\"A, B\")");
      NSString *tracking = e.attributes[@"tracking"] ?: @"one";
      if (![tracking isEqualToString: @"one"] && ![tracking isEqualToString: @"any"] && ![tracking isEqualToString: @"momentary"])
        TRReport(where, @"error", @"segmented", [NSString stringWithFormat: @"tracking=\"%@\": use one, any or momentary", tracking]);
      NSString *sel = e.attributes[@"selected"];
      if (sel && ![titles containsObject: sel])
        TRReport(where, @"error", @"segmented", [NSString stringWithFormat: @"selected=\"%@\": no item has that title", sel]);
      if (sel) chosen++;
      if ([tracking isEqualToString: @"momentary"] && chosen > 0)
        TRReport(where, @"error", @"segmented", @"<segmented tracking=\"momentary\"> has no selection; drop selected");
      if ([tracking isEqualToString: @"one"] && chosen > 1)
        TRReport(where, @"error", @"segmented", @"<segmented tracking=\"one\"> can select only one item");
    }
  TRLintColours(doc, path);
  TRLintAccessibility(doc, path);
  TRLintBlockChildren(doc, path);
  TRLintLeafBoxStyles(doc, path);
  TRLintPhysicalAlign(doc, path);
  TRLintUnsupported(doc, path);
  TRLintAnimations(doc, path);
  TRLintTransitionNames(doc, path);
  TRLintContainerUnits(doc, path);
  TRLintAnchors(doc, path);
  TRLintElements(doc, path);
  TRLintTemplateStructural(doc, path);
  TRLintStateBindings(doc, path);
  TRLintRegions(doc, path);
  TRLintKeys(doc, path);
  TRLintMenus(doc, path);
  if (header == nil) return;
  NSMutableSet *outlets = [NSMutableSet set], *actions = [NSMutableSet set];
  NSString *cls = nil;
  if (!TRScanHeader(header, doc.ownerClassName, outlets, actions, &cls))
    {
      TRReport(header, @"error", @"owner", doc.ownerClassName
        ? [NSString stringWithFormat: @"no @interface %@ in this header", doc.ownerClassName]
        : @"no @interface in this header");
      return;
    }
  for (TRMarkupElement *e in [doc allElements])
    {
      BOOL inTemplate = NO;   /* an <each>'s ids aren't outlets either */
      for (TRMarkupElement *p = e; p; p = p.parent)
        if ([p.name isEqualToString: @"template"] || [p.name isEqualToString: @"each"]) inTemplate = YES;
      for (TRMarkupElement *t in [doc.templates allValues])
        for (TRMarkupElement *p = e; p; p = p.parent) if (p == t) inTemplate = YES;
      NSString *where = [NSString stringWithFormat: @"%@:%lu:%lu", path, (unsigned long)e.line, (unsigned long)e.column];
      NSString *ident = [e identifier];
      NSString *noOutlet = e.attributes[@"no-outlet"];
      if (ident && !inTemplate && ![e.name isEqualToString: @"menu"] && ![noOutlet isEqualToString: @"yes"] && ![outlets containsObject: ident])
        TRReport(where, @"error", @"outlet", [NSString stringWithFormat:
          @"id '%@' has no matching outlet in %@ (%@)", ident, cls, header]);
      for (NSString *k in @[@"action", @"zoom-action", @"pan-action", @"long-press-action", @"layout-action", @"scroll-action", @"visible-action", @"drag-action", @"drop-action", @"reorder-action", @"copy-action"])
        {
          NSString *action = e.attributes[k];
          if (action && ![actions containsObject: action])
            TRReport(where, @"error", @"action", [NSString stringWithFormat:
              @"%@ '%@' is not declared by %@ (%@)", k, action, cls, header]);
        }
    }
}

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      NSArray<NSString *> *args = TRArguments(argc, argv);
      NSString *owner = nil;
      NSMutableArray *inputs = [NSMutableArray array];
      for (int i = 1; i < argc; i++)
        {
          NSString *a = args[i];
          if ([a isEqualToString: @"--owner"] && i + 1 < argc)
            owner = args[++i];
          else if ([a isEqualToString: @"--tokens-only"])
            gTokensOnly = YES;
          else if ([a isEqualToString: @"--roles"])
            gRoles = YES;
          else if ([a isEqualToString: @"--schema"] && i + 1 < argc)
            {
              NSString *sp = args[++i];
              NSData *sd = [NSData dataWithContentsOfFile: sp];
              id json = sd ? [NSJSONSerialization JSONObjectWithData: sd options: 0 error: NULL] : nil;
              NSError *serr = nil;
              gSchema = json ? [TRElementSchema schemaWithJSONObject: json error: &serr] : nil;
              if (gSchema == nil)
                {
                  fprintf(stderr, "trellis-lint: %s: %s\n", [sp UTF8String],
                          serr ? [[serr localizedDescription] UTF8String] : "not a JSON schema");
                  return 2;
                }
            }
          else
            [inputs addObject: a];
        }
      if ([inputs count] == 0)
        {
          fprintf(stderr, "usage: trellis-lint frames.json... | Screen.trellis [--owner Owner.h] [--schema Schema.json] [--tokens-only] [--roles]\n");
          return 2;
        }
      for (NSString *path in inputs)
        {
          if ([[path pathExtension] caseInsensitiveCompare: @"trellis"] == NSOrderedSame)
            {
              TRLintTrellis(path, owner);
              continue;
            }
          NSData *data = [NSData dataWithContentsOfFile: path];
          NSDictionary *doc = data ? [NSJSONSerialization JSONObjectWithData: data options: 0 error: NULL] : nil;
          if (![doc isKindOfClass: [NSDictionary class]] || doc[@"root"] == nil)
            {
              TRReport(path, @"error", @"input", @"not a Trellis frame dump or .trellis file");
              continue;
            }
          NSDictionary *vp = doc[@"viewport"];
          for (NSDictionary *f in TRLintFrameTree(doc[@"root"], [vp[@"width"] doubleValue], [vp[@"height"] doubleValue]))
            TRReport(path, f[@"severity"], f[@"rule"], f[@"message"]);
        }
      printf("%d error(s), %d warning(s)\n", gErrors, gWarnings);
      return gErrors ? 1 : 0;
    }
}
