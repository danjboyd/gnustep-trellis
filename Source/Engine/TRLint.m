/* TRLint.m - layout checks over a frames.json tree.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import "TRTransform.h"
#import "TRLint.h"
#import <math.h>

static const double kTol = 0.5;
/* The least a control can show as: a point, or the tree's "pixelSize" (a
   device pixel in points, at a display scale that isn't whole), since a
   1-point line is one pixel there: 0.8 points at 1.25. */
static __thread double gTRLeast = 1;
/* What a text may need more than it has: its need is rounded up to whole
   points, its frame is whole pixels. */
static __thread double gTRTextTol = 0.5;

static NSString *TRNodeName(NSDictionary *n, NSString *path)
{
  NSString *ident = n[@"id"];
  NSString *cls = n[@"class"] ?: @"box";
  return ident ? [NSString stringWithFormat: @"#%@", ident]
               : [NSString stringWithFormat: @"%@ at %@", cls, path];
}

static void TRAdd(NSMutableArray *out, NSString *rule, NSString *sev, NSDictionary *n,
                  NSString *path, NSString *msg)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionaryWithDictionary: @{
    @"rule": rule, @"severity": sev, @"path": path, @"message": msg}];
  if (n[@"id"]) d[@"id"] = n[@"id"];
  if (n[@"line"]) d[@"line"] = n[@"line"];
  [out addObject: d];
}

static void TRFrameOf(NSDictionary *n, double out[4])
{
  out[0] = [n[@"x"] doubleValue]; out[1] = [n[@"y"] doubleValue];
  out[2] = [n[@"width"] doubleValue]; out[3] = [n[@"height"] doubleValue];
}

static void TRLintNode(NSDictionary *n, NSString *path, double absX, double absY,
                       double vw, double vh, BOOL insideScroller, NSMutableArray *out)
{
  if ([n[@"hidden"] boolValue]) return;
  double x = [n[@"x"] doubleValue], y = [n[@"y"] doubleValue];
  double w = [n[@"width"] doubleValue], h = [n[@"height"] doubleValue];
  double ax = absX + x, ay = absY + y;
  NSString *name = TRNodeName(n, path);

  NSDictionary *needed = n[@"needed"];
  NSDictionary *intrinsic = n[@"intrinsic"];
  /* Text squeezed into a column a few characters wide wraps down the page
     (winuitheme's banner: a long action button kept its width and the
     message took one or two characters a line). From the one-line width
     (intrinsic) and the width it got: fewer than 4 characters a line. */
  if (needed && n[@"text"] && intrinsic && ![n[@"ellipsizes"] boolValue] && ![n[@"editable"] boolValue])
    {
      NSString *text = n[@"text"];
      double iw = [intrinsic[@"width"] doubleValue];
      NSUInteger len = [text length];
      if (len >= 8 && iw > 0 && w > 0 && w < iw)
        {
          double perLine = len * w / iw;
          if (perLine < 4)
            TRAdd(out, @"narrow-text", @"warning", n, path,
                  [NSString stringWithFormat: @"%@: its text wraps about %.0f characters a line in a %g-wide column "
                            @"(a sibling takes the room): give it a min-width, or let the row wrap", name, MAX(1, floor(perLine)), w]);
        }
    }
  if (needed && n[@"text"])
    {
      double nw = [needed[@"width"] doubleValue], nh = [needed[@"height"] doubleValue];
      /* Meant to end in "…" (ellipsizes): only a cut height counts. An
         editable field scrolls its text sideways while it's edited, so a
         long value is fine there too: only its height counts (fun-themes). */
      if ([n[@"ellipsizes"] boolValue] || [n[@"editable"] boolValue]) nw = 0;
      if (nw > w + gTRTextTol || nh > h + gTRTextTol)
        TRAdd(out, @"clipped-text", @"error", n, path,
              [NSString stringWithFormat: @"%@: text needs %gx%g, has %gx%g",
                        name, ceil(nw), ceil(nh), w, h]);
    }
  else if (intrinsic)
    {
      double iw = [intrinsic[@"width"] doubleValue], ih = [intrinsic[@"height"] doubleValue];
      /* An editable field's intrinsic width (Cocoa: its placeholder) isn't
         a minimum; only its height is checked. */
      if ([n[@"editable"] boolValue]) iw = 0;
      if (iw > w + kTol || ih > h + kTol)
        TRAdd(out, @"undersized", @"error", n, path,
              [NSString stringWithFormat: @"%@ (%@) is %gx%g, smaller than its intrinsic %gx%g",
                        name, n[@"class"], w, h, iw, ih]);
      /* ...so an editable field with no width or flex shrinks to a sliver. */
      else if ([n[@"editable"] boolValue] && w >= 1 && w < 40)
        TRAdd(out, @"narrow-field", @"warning", n, path,
              [NSString stringWithFormat: @"%@ (%@) is only %g wide: an editable field has no useful "
                        @"intrinsic width; give it a width, min-width or flex", name, n[@"class"], w]);
    }

  /* Fixed-height controls (push buttons, pop-ups, single-line fields)
     stretched far beyond their natural height: usually a flex-basis or
     align-items: stretch meant for the other axis. */
  NSString *cls = n[@"class"];
  if (intrinsic && !n[@"needed"] && ![n[@"iconOnly"] boolValue] &&
      ([cls hasSuffix: @"Button"] || [cls hasSuffix: @"PopUpButton"] || [cls isEqualToString: @"NSTextField"]))
    {
      double ih = [intrinsic[@"height"] doubleValue];
      if (ih > 0 && h > ih * 1.5 + 4)
        TRAdd(out, @"stretched", @"warning", n, path,
              [NSString stringWithFormat: @"%@ (%@) is %g tall; its natural height is %g "
                        @"(check flex-basis/align-items for the cross axis)", name, cls, h, ih]);
    }

  /* A control laid out with no width or height is invisible: usually a
     view with no intrinsic size and no width/height/flex. */
  if (![cls isEqualToString: @"NSView"] && ![cls isEqualToString: @"TRBoxView"]
      && [n[@"children"] count] == 0 && (w < gTRLeast || h < gTRLeast))
    TRAdd(out, @"collapsed", @"warning", n, path,
          [NSString stringWithFormat: @"%@ (%@) is %gx%g: give it a width/height or flex", name, cls, w, h]);

  if (!insideScroller && (ax < -kTol || ay < -kTol || (vw > 0 && ax + w > vw + kTol) || (vh > 0 && ay + h > vh + kTol)))
    TRAdd(out, @"offscreen", @"warning", n, path,
          [NSString stringWithFormat: @"%@ (%g,%g %gx%g) extends outside the %gx%g viewport",
                    name, ax, ay, w, h, vw, vh]);

  NSArray *kids = n[@"children"];
  NSString *ov = n[@"overflow"];
  /* display: contents draws no box: its children join this node's flow
     (their frames are relative to it at this node's origin), and it isn't
     checked as a box itself. */
  /* Frame dumps from older tools may have no style, or a non-string one:
     a message to nil returns a zeroed range (location 0), not NSNotFound. */
  BOOL (^styleHas)(NSDictionary *, NSString *) = ^BOOL(NSDictionary *d, NSString *what) {
    id st = d[@"style"];
    return [st isKindOfClass: [NSString class]] && [st rangeOfString: what].location != NSNotFound;
  };
  BOOL (^isContents)(NSDictionary *) = ^BOOL(NSDictionary *d) {
    return styleHas(d, @"display: contents");
  };
  BOOL clips = [ov isEqualToString: @"hidden"] || [ov isEqualToString: @"scroll"]
            || [ov isEqualToString: @"auto"];
  NSMutableArray *flow = [NSMutableArray array];
  for (NSUInteger i = 0; i < [kids count]; i++)
    {
      NSDictionary *c = kids[i];
      NSString *cp = [NSString stringWithFormat: @"%@/%lu", path, (unsigned long)i];
      if ([c[@"hidden"] boolValue]) continue;
      double cx = [c[@"x"] doubleValue], cy = [c[@"y"] doubleValue];
      double cw = [c[@"width"] doubleValue], ch = [c[@"height"] doubleValue];
      /* Pixel rounding rounds a measured (text) leaf's fractional size up,
         as Yoga does, so it may stick out of its parent by up to one
         pixel; that isn't a layout problem. */
      double farTol = c[@"intrinsic"] != nil ? 1.0 + kTol : kTol;   /* not "far": a Windows macro */
      if (isContents(c))
        {
          NSArray *gk = c[@"children"];
          for (NSUInteger g = 0; g < [gk count]; g++)
            {
              NSDictionary *gc = gk[g];
              if (![gc[@"hidden"] boolValue] && ![gc[@"position"] isEqualToString: @"absolute"]
                  && [gc[@"width"] doubleValue] > 0 && [gc[@"height"] doubleValue] > 0)
                [flow addObject: @[gc, [NSString stringWithFormat: @"%@/%lu", cp, (unsigned long)g]]];
            }
          TRLintNode(c, cp, ax, ay, vw, vh, insideScroller || clips, out);
          continue;
        }
      /* A <split>'s pane fills its slot: the split sets its frame from
         the pane sizes, and a margin would move it off the divider. */
      if ([n[@"class"] isEqualToString: @"TRSplitView"] && styleHas(c, @"margin"))
        TRAdd(out, @"split-pane-margin", @"warning", c, cp,
              [NSString stringWithFormat: @"%@: a <split> pane fills its slot, so margin= is ignored; "
                                          @"use padding on the pane, or a box inside it with the margin", TRNodeName(c, cp)]);
      /* A shown pane the split gave no room: its panes' sizes add up to
         more than the split has (a sidebar and an inspector in a narrow
         window). */
      if ([n[@"class"] isEqualToString: @"TRSplitView"] && [kids count] > 1 && (cw < 1 || ch < 1))
        TRAdd(out, @"split-pane-squeezed", @"warning", c, cp,
              [NSString stringWithFormat: @"%@: this <split> pane got no room, as the other panes take it all; "
                                          @"give the side pane collapse-below=\"auto\" (or a px length) so it folds away when narrow",
                                          TRNodeName(c, cp)]);
      /* A label or text field is a native text view, not a box: padding
         makes its frame bigger, but its text still starts at the frame's
         edge (a <textarea> does inset its text). */
      if (([c[@"class"] isEqualToString: @"NSTextField"] || [c[@"class"] isEqualToString: @"TRRichLabel"])
          && [c[@"style"] isKindOfClass: [NSString class]])
        {
          NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:
            @"(^|[;\\s])padding(-(left|right|top|bottom|inline-start|inline-end|block-start|block-end|inline|block))?\\s*:\\s*([^;]*)"
                                                                              options: 0 error: NULL];
          BOOL padded = NO;
          for (NSTextCheckingResult *m in [re matchesInString: c[@"style"] options: 0 range: NSMakeRange(0, [c[@"style"] length])])
            {
              NSString *v = [c[@"style"] substringWithRange: [m rangeAtIndex: 4]];
              for (NSString *tok in [v componentsSeparatedByCharactersInSet: [NSCharacterSet whitespaceCharacterSet]])
                if ([tok length] && [tok doubleValue] != 0) padded = YES;
            }
          if (padded)
            TRAdd(out, TRLintRuleLabelPadding, @"warning", c, cp,
                  [NSString stringWithFormat: @"%@: padding on a label or text field makes its frame bigger but doesn't move "
                                              @"its text; put the label in a <box> with the padding, or use margin",
                                              TRNodeName(c, cp)]);
        }
      if (!clips && (cx < -kTol || cy < -kTol || cx + cw > w + farTol || cy + ch > h + farTol))
        TRAdd(out, @"overflow", @"warning", c, cp,
              [NSString stringWithFormat: @"%@ (%g,%g %gx%g) overflows %@ (%gx%g)",
                        TRNodeName(c, cp), cx, cy, cw, ch, name, w, h]);
      if (![c[@"position"] isEqualToString: @"absolute"] && cw > 0 && ch > 0)
        [flow addObject: @[c, cp]];
      /* Content of a scrolling/clipping box may extend past the viewport. */
      TRLintNode(c, cp, ax, ay, vw, vh, insideScroller || clips, out);
    }
  for (NSUInteger i = 0; i < [kids count]; i++)
    {
      TRTransform t;
      double box[4], r[4];
      if ([kids[i][@"hidden"] boolValue] || ![kids[i][@"transform"] isKindOfClass: [NSString class]]
          || !TRTransformFromString(kids[i][@"transform"], &t, NULL) || TRTransformIsNone(t)) continue;
      TRFrameOf(kids[i], box);
      TRTransformedBounds(t, kids[i][@"transformOrigin"], box, r);
      for (NSUInteger j = i + 1; j < [kids count]; j++)
        {
          double b[4];
          TRFrameOf(kids[j], b);
          if ([kids[j][@"hidden"] boolValue] || MIN(r[0] + r[2], b[0] + b[2]) - MAX(r[0], b[0]) <= kTol
              || MIN(r[1] + r[3], b[1] + b[3]) - MAX(r[1], b[1]) <= kTol) continue;
          NSString *p = [NSString stringWithFormat: @"%@/%lu", path, (unsigned long)i];
          TRAdd(out, @"transform-covers", @"warning", kids[i], p, [NSString stringWithFormat:
            @"%@ is drawn over %@, which comes after it: a view with a transform is above all the others", TRNodeName(kids[i], p),
            TRNodeName(kids[j], [NSString stringWithFormat: @"%@/%lu", path, (unsigned long)j])]);
          break;
        }
    }
  if (isContents(n)) return;   /* its parent checked its children's overlaps */
  if ([n[@"overlaps"] isEqual: @"allowed"]) return;   /* meant to (an avatar-group) */
  for (NSUInteger i = 0; i < [flow count]; i++)
    for (NSUInteger j = i + 1; j < [flow count]; j++)
      {
        NSDictionary *a = flow[i][0], *b = flow[j][0];
        double ix = MIN([a[@"x"] doubleValue] + [a[@"width"] doubleValue],
                        [b[@"x"] doubleValue] + [b[@"width"] doubleValue])
                  - MAX([a[@"x"] doubleValue], [b[@"x"] doubleValue]);
        double iy = MIN([a[@"y"] doubleValue] + [a[@"height"] doubleValue],
                        [b[@"y"] doubleValue] + [b[@"height"] doubleValue])
                  - MAX([a[@"y"] doubleValue], [b[@"y"] doubleValue]);
        if (ix > kTol && iy > kTol)
          TRAdd(out, @"overlap", @"error", b, flow[j][1],
                [NSString stringWithFormat: @"%@ overlaps %@ by %gx%g",
                          TRNodeName(b, flow[j][1]), TRNodeName(a, flow[i][1]), ix, iy]);
      }
}

/* ---- Contrast of resolved colours ---- */

static BOOL TRParseHex(NSString *hex, double rgba[4])
{
  if (![hex hasPrefix: @"#"] || ([hex length] != 7 && [hex length] != 9)) return NO;
  unsigned v[4] = {0, 0, 0, 255};
  for (int i = 0; i < ([hex length] == 9 ? 4 : 3); i++)
    {
      unsigned x = 0;
      [[NSScanner scannerWithString: [hex substringWithRange: NSMakeRange(1 + 2 * i, 2)]] scanHexInt: &x];
      v[i] = x;
    }
  for (int i = 0; i < 4; i++) rgba[i] = v[i] / 255.0;
  return YES;
}

static double TRLuminance(const double c[3])
{
  double l[3];
  for (int i = 0; i < 3; i++)
    l[i] = c[i] <= 0.03928 ? c[i] / 12.92 : pow((c[i] + 0.055) / 1.055, 2.4);
  return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2];
}

/* WCAG contrast of text over a background (the text's alpha blended in). */
static double TRContrast(NSString *fg, NSString *bg)
{
  double f[4], b[4];
  if (!TRParseHex(fg, f) || !TRParseHex(bg, b)) return 21;
  double mixed[3];
  for (int i = 0; i < 3; i++) mixed[i] = f[i] * f[3] + b[i] * (1 - f[3]);
  double lf = TRLuminance(mixed), lb = TRLuminance(b);
  return (MAX(lf, lb) + 0.05) / (MIN(lf, lb) + 0.05);
}

/* Text with less than 3:1 contrast against the nearest background (the
   window background when no box sets one): typically a fixed background
   with text that follows the appearance, or the other way round. */
static void TRLintContrast(NSDictionary *n, NSString *path, NSString *under, NSMutableArray *out)
{
  if ([n[@"hidden"] boolValue]) return;
  NSString *bg = n[@"background"];
  double b[4];
  if (bg && TRParseHex(bg, b) && b[3] > 0)
    {
      /* A translucent background (Cocoa's GrayText is black at 50%) is
         blended over what's below it, as it is drawn. */
      double u[4];
      if (b[3] < 1 && under && TRParseHex(under, u))
        under = [NSString stringWithFormat: @"#%02x%02x%02x",
                  (int)lround(255 * (b[0] * b[3] + u[0] * (1 - b[3]))),
                  (int)lround(255 * (b[1] * b[3] + u[1] * (1 - b[3]))),
                  (int)lround(255 * (b[2] * b[3] + u[2] * (1 - b[3])))];
      else
        under = bg;
    }
  NSString *fg = n[@"textColor"];
  NSString *text = n[@"text"] ?: n[@"title"];
  /* An avatar's initials are decorative (its name is the accessible
     label), and libadwaita's own palette is under 3:1 on some colours. */
  BOOL decorative = [n[@"id"] isEqualToString: @"tr-avatar-initials"];
  if (fg && under && [text length] > 0 && !decorative)
    {
      double c = TRContrast(fg, under);
      if (c < 3.0)
        TRAdd(out, @"low-contrast", @"warning", n, path, [NSString stringWithFormat:
          @"%@: text %@ on %@ has contrast %.1f:1 (needs 3:1); use system colours (CanvasText on Canvas, GrayText)",
          TRNodeName(n, path), fg, under, c]);
    }
  NSArray *kids = n[@"children"];
  for (NSUInteger i = 0; i < [kids count]; i++)
    TRLintContrast(kids[i], [NSString stringWithFormat: @"%@/%lu", path, (unsigned long)i], under, out);
}

/* ---- Target size (WCAG 2.2, 2.5.8 minimum) ---- */

static const double kTarget = 24;

/* Targets with absolute frames, each tagged with its scope: the nearest
   scrolling or clipping ancestor (content inside a scroller only meets
   other content of that scroller; its off-screen part isn't over what's
   outside it). */
static void TRCollectTargets(NSDictionary *n, NSString *path, double ax, double ay, NSString *scope,
                             NSMutableArray *out)
{
  if ([n[@"hidden"] boolValue]) return;
  double x = ax + [n[@"x"] doubleValue], y = ay + [n[@"y"] doubleValue];
  if ([n[@"interactive"] boolValue])
    [out addObject: @{@"node": n, @"path": path, @"scope": scope,
                      @"x": @(x), @"y": @(y), @"w": n[@"width"] ?: @0, @"h": n[@"height"] ?: @0}];
  NSString *ov = n[@"overflow"];
  NSString *inner = ([ov isEqualToString: @"scroll"] || [ov isEqualToString: @"hidden"] || [ov isEqualToString: @"auto"])
    ? path : scope;
  NSArray *kids = n[@"children"];
  for (NSUInteger i = 0; i < [kids count]; i++)
    TRCollectTargets(kids[i], [NSString stringWithFormat: @"%@/%lu", path, (unsigned long)i], x, y, inner, out);
}

/* Distance from a point to a rectangle (0 inside). */
static double TRDistToRect(double px, double py, double x, double y, double w, double h)
{
  double dx = MAX(MAX(x - px, 0), px - (x + w)), dy = MAX(MAX(y - py, 0), py - (y + h));
  return sqrt(dx * dx + dy * dy);
}

/* A control smaller than 24x24 passes if a 24 px circle on its centre
   touches no other target, nor another small target's circle (the
   spacing exception). */
static void TRLintTargets(NSDictionary *root, NSMutableArray *out)
{
  NSMutableArray *t = [NSMutableArray array];
  TRCollectTargets(root, @"root", 0, 0, @"", t);
  for (NSUInteger i = 0; i < [t count]; i++)
    {
      NSDictionary *a = t[i];
      double aw = [a[@"w"] doubleValue], ah = [a[@"h"] doubleValue];
      if (aw <= 0 || ah <= 0 || (aw >= kTarget - kTol && ah >= kTarget - kTol)) continue;
      double cx = [a[@"x"] doubleValue] + aw / 2, cy = [a[@"y"] doubleValue] + ah / 2;
      NSDictionary *hit = nil;
      for (NSUInteger j = 0; j < [t count] && hit == nil; j++)
        {
          if (j == i) continue;
          NSDictionary *b = t[j];
          if (![b[@"scope"] isEqualToString: a[@"scope"]]) continue;
          double bw = [b[@"w"] doubleValue], bh = [b[@"h"] doubleValue];
          if (bw <= 0 || bh <= 0) continue;
          BOOL bSmall = bw < kTarget - kTol || bh < kTarget - kTol;
          double d = bSmall
            ? hypot(cx - ([b[@"x"] doubleValue] + bw / 2), cy - ([b[@"y"] doubleValue] + bh / 2))
            : TRDistToRect(cx, cy, [b[@"x"] doubleValue], [b[@"y"] doubleValue], bw, bh);
          if (d < (bSmall ? kTarget : kTarget / 2) - kTol) hit = b;
        }
      if (hit)
        TRAdd(out, @"touch-target", @"warning", a[@"node"], a[@"path"], [NSString stringWithFormat:
          @"%@ is %gx%g, under the 24x24 minimum, and too close to %@ (WCAG 2.5.8): make it at least 24 px, or space it out",
          TRNodeName(a[@"node"], a[@"path"]), aw, ah, TRNodeName(hit[@"node"], hit[@"path"])]);
    }
}

NSArray<NSDictionary *> *TRLintFrameTree(NSDictionary *root, double vw, double vh)
{
  NSMutableArray *out = [NSMutableArray array];
  double least = [root[@"pixelSize"] doubleValue];
  gTRLeast = least > 0 && least < 1 ? least - 0.001 : 1;
  gTRTextTol = least > 0 && least < 1 ? 0.999 : kTol;
  TRLintNode(root, @"root", 0, 0, vw, vh, NO, out);
  TRLintContrast(root, @"root", root[@"windowBackground"], out);
  TRLintTargets(root, out);
  return out;
}

/* ---- Findings as objects ---- */

TRLintRule const TRLintRuleClippedText = @"clipped-text";
TRLintRule const TRLintRuleUndersized = @"undersized";
TRLintRule const TRLintRuleStretched = @"stretched";
TRLintRule const TRLintRuleCollapsed = @"collapsed";
TRLintRule const TRLintRuleOverlap = @"overlap";
TRLintRule const TRLintRuleOverflow = @"overflow";
TRLintRule const TRLintRuleOffscreen = @"offscreen";
TRLintRule const TRLintRuleLowContrast = @"low-contrast";
TRLintRule const TRLintRuleTouchTarget = @"touch-target";
TRLintRule const TRLintRuleTransformCovers = @"transform-covers";
TRLintRule const TRLintRuleSplitPaneMargin = @"split-pane-margin";
TRLintRule const TRLintRuleSplitPaneSqueezed = @"split-pane-squeezed";
TRLintRule const TRLintRuleLabelPadding = @"label-padding";
TRLintRule const TRLintRuleElement = @"element";
TRLintRule const TRLintRuleOutlet = @"outlet";
TRLintRule const TRLintRuleAction = @"action";
TRLintRule const TRLintRuleBuild = @"build";
TRLintRule const TRLintRuleProp = @"prop";
TRLintRule const TRLintRuleToken = @"token";

@implementation TRLintFinding
{
  NSDictionary *_dict;
}

- (instancetype)initWithDictionary:(NSDictionary *)d
{
  if ((self = [super init]) != nil) _dict = [d copy];
  return self;
}

- (id)copyWithZone:(NSZone *)zone { return self; }
- (TRLintRule)rule { return _dict[@"rule"] ?: @""; }
- (TRLintSeverity)severity
{
  return [_dict[@"severity"] isEqualToString: @"error"] ? TRLintSeverityError : TRLintSeverityWarning;
}
- (NSString *)identifier { id i = _dict[@"id"]; return [i isKindOfClass: [NSString class]] ? i : nil; }
- (NSString *)path { return _dict[@"path"] ?: @""; }
- (NSString *)message { return _dict[@"message"] ?: @""; }
- (NSUInteger)line { return [_dict[@"line"] unsignedIntegerValue]; }
- (double)width { return [_dict[@"width"] doubleValue]; }
- (NSDictionary *)dictionaryRepresentation { return _dict; }
- (NSString *)description { return [NSString stringWithFormat: @"<TRLintFinding %@ %@: %@>", self.rule, self.path, self.message]; }
@end

NSArray<TRLintFinding *> *TRLintFindings(NSDictionary *root, double vw, double vh)
{
  NSMutableArray *out = [NSMutableArray array];
  for (NSDictionary *d in TRLintFrameTree(root, vw, vh))
    [out addObject: [[TRLintFinding alloc] initWithDictionary: d]];
  return out;
}
