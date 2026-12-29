/* WIN-03 (cromatic-theme): a pack's <kind element="header-field"
   name="search">-tr-shrink-to: 130px</kind> changes how a header narrows.
   Headless, in a theme's header bar (-setGSThemeTitlebarHeaderView:),
   header-search="auto". The fixture is close to AIManager Next's Table
   header: a long title (slot="title"), a start view-switcher, a center
   search 280 wide, an end "Needs you" button, a "New card" primary.
   Checked:
   A. compatibility: a pack without the directive and one with an invalid
      one ("wide") give the same bar at every width (today's order);
   B. with the directive, narrowing 2 pt at a time from the natural width
      to -minimumSizeKeepingPrimaries, at every width:
      - nothing overlaps, the bar fits its own width;
      - the field, while shown, is between 130 and its natural width;
      - the primaries go icon-only only once every tool is in the menu;
      - the search folds only once the primaries are icon-only;
      - the title truncates only once the search has folded, every tool
        is in the menu and the primaries are icon-only;
      - the primary is in the bar;
      and a shrink-only state (field narrower, nothing else) is seen;
   C. widening back up 2 pt at a time gives the same bar as narrowing at
      every width (no state left behind);
   D. exact boundaries: at the natural width nothing changes; at the
      width where the field is exactly 130 every tool is still in the bar;
      1 pt narrower a tool has gone into the menu;
   E. 1100, 760 and 420 pt: printed; 1100 untouched; 760 and 420 keep the
      primary; the title truncated only after the rest;
   F. the field's own min-width (180) is kept; a field narrower than 130
      (110) is never widened or shrunk;
   A also: invalid values (trailing text, other units, inf, nan, 0,
      negative, empty) and a field whose min-width is 40% give the bar
      without the directive; a 1 pt title cap counts as truncated;
   search button: it goes into the menu before the title truncates where
      that keeps the title whole (exact boundary), and wide again the bar
      is restored;
   G. an end-slot search (which doesn't fold): -compactSize and
      -minimumSize count it at 130, 90 pt less than without the directive
      for a 220 pt field; at the bar's measured width vs the window's,
      printed;
   H. measuring with the directive leaves the bar as it was.
   Below -minimumSize the items overlap (a stated limitation, printed,
   not asserted). Prints HEADERSHRINK OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"
#import "TRWindowHeader.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface BarWindow : NSWindow
@property (nonatomic, strong) NSView *headerView;
@end
@implementation BarWindow
- (BOOL)setGSThemeTitlebarHeaderView:(NSView *)v { self.headerView = v; return YES; }
- (void)headerViewNeedsLayout:(NSView *)v { (void)v; }
@end

@interface NSView (HeaderBarTheme)
- (NSArray<NSValue *> *)controlRects;
- (NSSize)naturalSize;
- (NSSize)minimumSize;
- (NSSize)compactSize;
- (NSSize)minimumSizeKeepingPrimaries;
- (NSMenu *)trellisOverflowMenu;
@end

static NSView *FindIn(NSView *root, NSString *ident)
{
  for (NSView *s in [root subviews])
    {
      if ([[s identifier] isEqual: ident]) return s;
      NSView *f = FindIn(s, ident);
      if (f) return f;
    }
  return nil;
}
static BOOL Shown(NSView *v, NSView *bar)
{
  if (v == nil || ![v isDescendantOf: bar]) return NO;
  for (NSView *a = v; a != nil && a != bar; a = [a superview]) if ([a isHidden]) return NO;
  return YES;
}
static BOOL Fits(NSView *bar, CGFloat W)
{
  NSArray *rects = [bar controlRects];
  for (NSUInteger i = 0; i < [rects count]; i++)
    {
      NSRect a = [rects[i] rectValue];
      if (NSMinX(a) < -0.5 || NSMaxX(a) > W + 0.5) return NO;
      for (NSUInteger j = i + 1; j < [rects count]; j++)
        if (NSIntersectsRect(NSInsetRect(a, 0.5, 0), [rects[j] rectValue])) return NO;
    }
  return YES;
}

static NSDictionary *gArgs;
static NSMutableArray *gWindows;

static void UsePack(NSString *kinds)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [gArgs mutableCopy] ?: [NSMutableDictionary dictionary];
  [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  if (kinds == nil) { [ud setVolatileDomain: vol forName: NSArgumentDomain]; return; }
  vol[@"TrellisRolePack"] = @"shrink";
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
  NSError *pe = nil;
  TRRolePack *pk = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
    @"<components roles-version=\"%ld\" header-search=\"auto\">%@</components>", (long)TRRolesVersion, kinds] name: @"shrink" error: &pe];
  if (pk == nil) printf("     pack: %s\n", [[pe localizedDescription] UTF8String]);
  [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
}

static NSString *const kLong = @"Hearing data pipeline for the quarterly review";

static NSString *Doc(NSString *title, NSString *fieldStyle, NSString *slot)
{
  return [NSString stringWithFormat:
    @"<column><window-header title=\"Agents\">"
    @"<button id=\"titleM\" no-outlet=\"yes\" kind=\"menu\" slot=\"title\">%@<item>Rename</item></button>"
    @"<view-switcher id=\"viewS\" no-outlet=\"yes\" slot=\"start\"><view-item>Table</view-item><view-item>Build</view-item></view-switcher>"
    @"<field id=\"goF\" no-outlet=\"yes\" kind=\"search\" slot=\"%@\" placeholder=\"Go to a card or agent\" style=\"%@\"/>"
    @"<button id=\"needB\" no-outlet=\"yes\" slot=\"end\">Needs you</button>"
    @"<button id=\"newB\" no-outlet=\"yes\" kind=\"primary\" icon=\"plus\">New card</button>"
    @"</window-header></column>", title, slot, fieldStyle];
}

static NSView *Bar(NSString *doc)
{
  NSError *e = nil;
  NSView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: doc name: @"shrink.trellis" error: NULL]
                                  owner: nil options: nil error: &e];
  if (root == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  BarWindow *w = [[BarWindow alloc] initWithContentRect: NSMakeRect(0, 0, 1200, 200) styleMask: NSWindowStyleMaskTitled
                                                backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: root];
  NSView *bar = w.headerView;
  if (bar) [[[w contentView] superview] addSubview: bar];
  [gWindows addObject: w];
  return bar;
}

typedef struct { BOOL field, sbtn, needB, switcher, icon, title, primary, fits; CGFloat fieldW, titleW; } State;

static NSView *FieldWrap(NSView *bar) { return [FindIn(bar, @"goF") superview]; }

static State Read(NSView *bar, CGFloat W, CGFloat titleNatural)
{
  State s;
  NSView *f = FindIn(bar, @"goF");
  s.field = Shown(f, bar);
  s.sbtn = Shown(FindIn(bar, @"tr-header-search-button"), bar);
  s.fieldW = NSWidth([FieldWrap(bar) frame]);
  s.needB = Shown(FindIn(bar, @"needB"), bar);
  s.switcher = Shown(FindIn(bar, @"viewS"), bar);
  NSButton *nb = (NSButton *)FindIn(bar, @"newB");
  s.icon = [nb imagePosition] == NSImageOnly;
  s.primary = Shown(nb, bar);
  s.titleW = NSWidth([[FindIn(bar, @"titleM") superview] frame]);
  /* Truncated: any cap at all (a 1 pt cap counts). */
  s.title = s.titleW < titleNatural - 0.5;
  s.fits = Fits(bar, W);
  return s;
}
static NSString *Describe(State s)
{
  return [NSString stringWithFormat: @"field %@ %.0f, search button %@, needs-you %d, switcher %d, primary %d%@, title %.0f%@, fits %d",
          s.field ? @"shown" : @"folded", s.fieldW, s.field ? @"-" : (s.sbtn ? @"in bar" : @"in menu"), s.needB, s.switcher, s.primary,
          s.icon ? @" icon-only" : @"", s.titleW, s.title ? @" (truncated)" : @"", s.fits];
}
static BOOL SameState(State a, State b)
{
  return a.field == b.field && a.needB == b.needB && a.switcher == b.switcher && a.icon == b.icon && a.primary == b.primary
         && a.title == b.title && a.sbtn == b.sbtn && (!a.field || fabs(a.fieldW - b.fieldW) < 0.5) && fabs(a.titleW - b.titleW) < 0.5;
}

static NSString *Snapshot(NSView *bar)
{
  NSMutableString *s = [NSMutableString string];
  for (NSView *v in [bar subviews]) [s appendFormat: @"%@ %d; ", NSStringFromRect([v frame]), [v isHidden]];
  [s appendFormat: @"%ld", (long)[(NSButton *)FindIn(bar, @"newB") imagePosition]];
  return s;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gArgs = [[NSUserDefaults standardUserDefaults] volatileDomainForName: NSArgumentDomain];
      gWindows = [NSMutableArray array];
      NSString *kOn = @"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: 130px</kind>";
      NSString *doc = Doc(kLong, @"width: 280px", @"center");

      /* A. Compatibility: no directive; invalid values; a field whose
         min-width isn't in px. Each against the bar without the directive. */
      BOOL (^Same)(NSView *, NSView *, NSString *) = ^BOOL(NSView *a, NSView *b, NSString *what) {
        CGFloat na = [a naturalSize].width, ma = [a minimumSize].width;
        BOOL same = fabs(na - [b naturalSize].width) < 0.5 && fabs(ma - [b minimumSize].width) < 0.5
                    && fabs([a compactSize].width - [b compactSize].width) < 0.5
                    && fabs([a minimumSizeKeepingPrimaries].width - [b minimumSizeKeepingPrimaries].width) < 0.5;
        if (!same) printf("     A: %s: measures differ\n", [what UTF8String]);
        for (CGFloat W = na + 10; same && W >= ma; W -= 7)
          {
            [a setFrame: NSMakeRect(0, 0, W, 40)];
            [b setFrame: NSMakeRect(0, 0, W, 40)];
            if (![Snapshot(a) isEqual: Snapshot(b)]) { same = NO; printf("     A: %s: differ at %.0f\n", [what UTF8String], W); }
          }
        return same;
      };
      {
        /* A fresh reference bar per value: a bar's own history (narrowed,
           then widened again) isn't part of this comparison; it's
           reported separately below. */
        BOOL all = YES;
        NSView *a = nil;
        for (NSString *v in @[ @"wide", @"130abc", @"130em", @"130%", @"130 px", @"px", @"inf", @"nan", @"1e999", @"-130", @"0", @"" ])
          {
            UsePack(@"");
            a = Bar(doc);
            UsePack([NSString stringWithFormat: @"<kind element=\"header-field\" name=\"search\">-tr-shrink-to: %@</kind>", v]);
            NSView *b = Bar(doc);
            all &= Same(a, b, [NSString stringWithFormat: @"\"%@\"", v]);
          }
        {
          /* Observation (no directive, not asserted): a bar narrowed to its
             minimum and widened again, against a fresh one, at the first
             width that differed in d037023d's run (natural + 10). */
          UsePack(@"");
          NSView *fresh = Bar(doc), *used = Bar(doc);
          CGFloat W0 = [fresh naturalSize].width + 10;
          [used setFrame: NSMakeRect(0, 0, [used minimumSize].width, 40)];
          [used setFrame: NSMakeRect(0, 0, W0, 40)];
          [fresh setFrame: NSMakeRect(0, 0, W0, 40)];
          NSString *f = Snapshot(fresh), *u = Snapshot(used);
          printf("     A (observation, no directive): narrowed then widened to %.0f %s a fresh bar\n", W0, [f isEqual: u] ? "matches" : "differs from");
          if (![f isEqual: u]) printf("       fresh %s\n       used  %s\n", [f UTF8String], [u UTF8String]);
        }
        Expect(@"A: invalid values (wide, 130abc, 130em, 130%, \"130 px\", px, inf, nan, 1e999, -130, 0, empty) give the bar without the directive", all);
        NSString *pctDoc = Doc(kLong, @"width: 280px; min-width: 40%", @"center");
        UsePack(@"");
        NSView *pa = Bar(pctDoc);
        UsePack(kOn);
        NSView *pb = Bar(pctDoc);
        Expect(@"A: a field with min-width: 40% keeps today's behaviour under the directive", Same(pa, pb, @"min-width 40%"));
        UsePack(@"");
        /* Today's order without it: at the compact width the field has folded and the primary is icon-only, every tool in the bar. */
        [a setFrame: NSMakeRect(0, 0, [a naturalSize].width + 20, 40)];
        CGFloat c = [a compactSize].width;
        [a setFrame: NSMakeRect(0, 0, c + 1, 40)];
        State s = Read(a, c + 1, 10000);
        Expect(@"A: ...today's order (the field folds before any tool goes)", !s.field && s.needB && s.switcher);
      }

      /* B, C, D, E with the directive. */
      UsePack(kOn);
      NSView *bar = Bar(doc);
      CGFloat natural = [bar naturalSize].width, keep = [bar minimumSizeKeepingPrimaries].width, minW = [bar minimumSize].width;
      [bar setFrame: NSMakeRect(0, 0, natural + 20, 40)];
      CGFloat fieldNatural = NSWidth([FieldWrap(bar) frame]);
      CGFloat titleNatural = NSWidth([[FindIn(bar, @"titleM") superview] frame]);
      printf("     natural %.0f, compact %.0f, keep %.0f, minimum %.0f; field %.0f, title %.0f\n",
             natural, [bar compactSize].width, keep, minW, fieldNatural, titleNatural);

      /* B. Narrowing. */
      NSMutableDictionary *down = [NSMutableDictionary dictionary];
      BOOL inv = YES, sawShrinkOnly = NO;
      for (CGFloat W = natural; W >= keep; W -= 2)
        {
          [bar setFrame: NSMakeRect(0, 0, W, 40)];
          State s = Read(bar, W, titleNatural);
          down[@(W)] = [NSValue valueWithBytes: &s objCType: @encode(State)];
          NSMutableArray *why = [NSMutableArray array];
          if (!s.fits) [why addObject: @"overlap"];
          if (s.field && (s.fieldW < 130 - 0.5 || s.fieldW > fieldNatural + 0.5)) [why addObject: @"field width"];
          if (s.icon && (s.needB || s.switcher)) [why addObject: @"icon-only before every tool went"];
          if (!s.field && !s.icon) [why addObject: @"folded before icon-only"];
          if (s.title && (s.field || s.needB || s.switcher || !s.icon)) [why addObject: @"title truncated early"];
          if (!s.primary) [why addObject: @"primary gone"];
          if ([why count]) { inv = NO; printf("     B: %.0f: %s (%s)\n", W, [[why componentsJoinedByString: @", "] UTF8String], [Describe(s) UTF8String]); }
          if (s.field && s.fieldW < fieldNatural - 0.5 && s.needB && s.switcher && !s.icon && !s.title) sawShrinkOnly = YES;
        }
      Expect(@"B: narrowing to keep: the order holds and nothing overlaps at every width", inv);
      Expect(@"B: ...a shrink-only state is seen (field narrower, everything else as it was)", sawShrinkOnly);

      /* C. Widening. */
      BOOL same = YES;
      for (CGFloat W = keep + fmod(natural - keep, 2); W <= natural; W += 2)
        {
          [bar setFrame: NSMakeRect(0, 0, W, 40)];
          State s = Read(bar, W, titleNatural), d;
          NSValue *v = down[@(W)];
          if (v == nil) continue;
          [v getValue: &d];
          if (!SameState(s, d)) { same = NO; printf("     C: %.0f: up %s / down %s\n", W, [Describe(s) UTF8String], [Describe(d) UTF8String]); }
        }
      Expect(@"C: widening gives the same bar as narrowing at every width", same);

      /* The search button goes into the menu before the title truncates,
         where that keeps the title whole: the narrowest width with the
         title whole and the button in the menu; 1 pt narrower the title
         is truncated. */
      CGFloat wsb = 0;
      for (CGFloat W = natural; W >= keep; W -= 2)
        {
          State d; [down[@(W)] getValue: &d];
          if (!d.field && !d.sbtn && !d.title) wsb = W;
        }
      if (wsb > 0)
        {
          for (CGFloat W = wsb - 1; W >= wsb - 2; W -= 1)
            {
              [bar setFrame: NSMakeRect(0, 0, W, 40)];
              State d = Read(bar, W, titleNatural);
              if (!d.title && !d.field && !d.sbtn) wsb = W;
            }
        }
      [bar setFrame: NSMakeRect(0, 0, wsb, 40)];
      State b0 = Read(bar, wsb, titleNatural);
      [bar setFrame: NSMakeRect(0, 0, wsb - 1, 40)];
      State b1 = Read(bar, wsb - 1, titleNatural);
      printf("     search button boundary %.0f: %s\n     %.0f: %s\n", wsb, [Describe(b0) UTF8String], wsb - 1, [Describe(b1) UTF8String]);
      Expect(@"search button: at the boundary it's in the menu, the title whole, the primary in the bar",
             wsb > 0 && !b0.field && !b0.sbtn && !b0.title && b0.primary && b0.fits);
      Expect(@"search button: 1 pt narrower the title is truncated by at most 1.5 pt, the button still in the menu, the primary in the bar",
             b1.title && b0.titleW - b1.titleW <= 1.5 && !b1.field && !b1.sbtn && b1.primary && b1.fits);
      /* Across the boundary, 1 pt at a time, narrowing then widening: the
         title never grows as the bar narrows and loses at most 1 pt (plus
         rounding) per pt; the button stays in the menu once there, and the
         menu offers the search; the primary stays in the bar. */
      {
        BOOL cont = YES, access = YES, prim = YES, back = YES;
        NSMutableDictionary *seen = [NSMutableDictionary dictionary];
        CGFloat hi = wsb + 40, lo = MAX(keep, wsb - 60), lastT = -1;
        BOOL sbtnGone = NO;
        for (CGFloat W = hi; W >= lo; W -= 1)
          {
            [bar setFrame: NSMakeRect(0, 0, W, 40)];
            State d = Read(bar, W, titleNatural);
            seen[@(W)] = [NSValue valueWithBytes: &d objCType: @encode(State)];
            if (lastT >= 0 && (d.titleW > lastT + 0.5 || lastT - d.titleW > 1.5))
              { cont = NO; printf("     boundary sweep: %.0f: title %.0f after %.0f\n", W, d.titleW, lastT); }
            lastT = d.titleW;
            if (!d.field && !d.sbtn) sbtnGone = YES;
            if (sbtnGone && d.sbtn) { cont = NO; printf("     boundary sweep: %.0f: the search button came back\n", W); }
            if (!d.field && !d.sbtn)
              {
                BOOL found = NO;
                for (NSMenuItem *it in [[bar trellisOverflowMenu] itemArray]) found |= [[it title] isEqual: @"Search"];
                if (!found) { access = NO; printf("     boundary sweep: %.0f: no Search in the menu\n", W); }
              }
            if (!d.primary) { prim = NO; printf("     boundary sweep: %.0f: primary gone\n", W); }
          }
        for (CGFloat W = lo; W <= hi; W += 1)
          {
            [bar setFrame: NSMakeRect(0, 0, W, 40)];
            State u = Read(bar, W, titleNatural), d;
            [seen[@(W)] getValue: &d];
            if (!SameState(u, d)) { back = NO; printf("     boundary sweep: %.0f: up %s / down %s\n", W, [Describe(u) UTF8String], [Describe(d) UTF8String]); }
          }
        printf("     boundary sweep %.0f..%.0f, 1 pt steps\n", hi, lo);
        Expect(@"boundary sweep: the title loses at most 1 pt per pt and never grows; the button stays in the menu", cont);
        Expect(@"boundary sweep: the menu offers Search while the button is in it", access);
        Expect(@"boundary sweep: the primary stays in the bar", prim);
        Expect(@"boundary sweep: widening 1 pt at a time gives the same bar", back);
      }
      [bar setFrame: NSMakeRect(0, 0, natural, 40)];
      State r = Read(bar, natural, titleNatural);
      Expect(@"restored: wide again, the field 280 and shown, the search button hidden, the title whole, the primary labelled",
             r.field && fabs(r.fieldW - fieldNatural) < 0.5 && !r.sbtn && !r.title && !r.icon && r.needB && r.switcher);

      /* D. Exact boundaries. */
      [bar setFrame: NSMakeRect(0, 0, natural, 40)];
      State s0 = Read(bar, natural, titleNatural);
      Expect(@"D: at the natural width nothing changes", s0.field && fabs(s0.fieldW - fieldNatural) < 0.5 && s0.needB && s0.switcher && !s0.icon && !s0.title);
      CGFloat edge = natural - (fieldNatural - 130);
      [bar setFrame: NSMakeRect(0, 0, edge, 40)];
      State s1 = Read(bar, edge, titleNatural);
      printf("     D: at %.0f: %s\n", edge, [Describe(s1) UTF8String]);
      Expect(@"D: where the field is exactly 130, every tool is still in the bar", s1.field && fabs(s1.fieldW - 130) < 0.5 && s1.needB && s1.switcher && !s1.icon);
      [bar setFrame: NSMakeRect(0, 0, edge - 1, 40)];
      State s2 = Read(bar, edge - 1, titleNatural);
      printf("     D: at %.0f: %s\n", edge - 1, [Describe(s2) UTF8String]);
      Expect(@"D: 1 pt narrower a tool has gone into the menu, the field still shown", s2.field && (!s2.needB || !s2.switcher) && !s2.icon);

      /* E. 1100, 760, 420. */
      for (NSNumber *wn in @[ @1100, @760, @420 ])
        {
          CGFloat W = [wn doubleValue];
          [bar setFrame: NSMakeRect(0, 0, W, 40)];
          State s = Read(bar, W, titleNatural);
          printf("     E: %.0f (bar %.0f): %s\n", W, NSWidth([bar frame]), [Describe(s) UTF8String]);
          if (W >= natural) Expect(@"E: 1100: untouched", s.field && fabs(s.fieldW - fieldNatural) < 0.5 && s.needB && !s.icon && !s.title);
          else Expect([NSString stringWithFormat: @"E: %.0f: fits, the primary kept, the title truncated only after the rest", W],
                      s.fits && s.primary && (!s.title || (!s.field && !s.needB && !s.switcher && s.icon)));
        }

      /* Below the minimum (a limitation, not asserted). */
      [bar setFrame: NSMakeRect(0, 0, minW - 20, 40)];
      printf("     below the minimum (%.0f): fits %d (items overlap there, as without the directive)\n", minW - 20, Fits(bar, minW - 20));

      /* F. The field's own min-width; a narrower field. */
      {
        NSView *b = Bar(Doc(kLong, @"width: 280px; min-width: 180px", @"center"));
        BOOL kept = YES;
        for (CGFloat W = [b naturalSize].width; W >= [b minimumSizeKeepingPrimaries].width; W -= 5)
          {
            [b setFrame: NSMakeRect(0, 0, W, 40)];
            State s = Read(b, W, 10000);
            if (s.field && s.fieldW < 180 - 0.5) { kept = NO; printf("     F: %.0f: field %.0f\n", W, s.fieldW); }
          }
        Expect(@"F: the field's own min-width (180) is kept", kept);
        NSView *n = Bar(Doc(kLong, @"width: 110px", @"center"));
        [n setFrame: NSMakeRect(0, 0, [n naturalSize].width + 20, 40)];
        CGFloat w0 = NSWidth([FieldWrap(n) frame]);
        BOOL untouched = w0 < 130;
        for (CGFloat W = [n naturalSize].width; W >= [n minimumSizeKeepingPrimaries].width; W -= 5)
          {
            [n setFrame: NSMakeRect(0, 0, W, 40)];
            State s = Read(n, W, 10000);
            if (s.field && fabs(s.fieldW - w0) > 0.5) { untouched = NO; printf("     F: %.0f: narrow field %.0f (was %.0f)\n", W, s.fieldW, w0); }
          }
        Expect(@"F: a field narrower than 130 is never widened or shrunk", untouched);
      }

      /* G. An end-slot search. */
      {
        UsePack(@"");
        NSView *off = Bar(Doc(kLong, @"width: 220px", @"end"));
        UsePack(kOn);
        NSView *on = Bar(Doc(kLong, @"width: 220px", @"end"));
        CGFloat dc = [off compactSize].width - [on compactSize].width, dm = [off minimumSize].width - [on minimumSize].width;
        printf("     G: compact %.0f -> %.0f, minimum %.0f -> %.0f\n", [off compactSize].width, [on compactSize].width, [off minimumSize].width, [on minimumSize].width);
        Expect(@"G: an end-slot field counts at 130 in compact and minimum (90 less for 220)", fabs(dc - 90) < 1 && fabs(dm - 90) < 1);
        NSWindow *win = [on window];
        [on setFrame: NSMakeRect(0, 0, [on naturalSize].width + 20, 40)];
        CGFloat tn = NSWidth([[FindIn(on, @"titleM") superview] frame]);
        [on setFrame: NSMakeRect(0, 0, 760, 40)];
        State s = Read(on, 760, tn);
        printf("     G: window %.0f, bar %.0f: %s\n", NSWidth([win frame]), NSWidth([on frame]), [Describe(s) UTF8String]);
        Expect(@"G: at 760 the end-slot bar fits its own width", s.fits);
      }

      /* H. Measuring leaves the bar as it was. */
      {
        BOOL clean = YES;
        NSView *titleWrap = [FindIn(bar, @"titleM") superview];
        for (CGFloat W = natural; W >= keep; W -= (natural - keep) / 5)
          {
            [bar setFrame: NSMakeRect(0, 0, W, 40)];
            for (int pass = 0; pass < 2; pass++)
              {
                [titleWrap setHidden: pass == 0];
                NSString *before = Snapshot(bar);
                (void)[bar naturalSize]; (void)[bar compactSize]; (void)[bar minimumSize]; (void)[bar minimumSizeKeepingPrimaries];
                if (![before isEqual: Snapshot(bar)]) { clean = NO; printf("     H: changed at %.0f\n", W); }
              }
          }
        Expect(@"H: measuring with the directive leaves the bar as it was", clean);
      }

      for (NSWindow *w in gWindows) [w close];
      UsePack(nil);
    }
  printf(gFail ? "HEADERSHRINK FAIL\n" : "HEADERSHRINK OK\n");
  return gFail ? 1 : 0;
}
