/* A popup never wraps (aimanager-next: "Add a prerequisite" five times
   too tall). A popup's cell is a text cell that wraps, so below its
   natural width Trellis measured it as wrapped text, with the inset
   taken from the longest item minus the selected title: 360x167 at 357,
   200 and 90 px for a 415x34 popup. Expected, as GTK and AppKit have it:
   one line at its natural height at every width; given less room than
   its longest item it narrows to the room it has (not below a small
   floor), and the title is cut with an ellipsis rather than wrapped; at
   its natural width its title area holds the widest item.
   Prints POPUPNARROW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import <objc/runtime.h>

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSPopUpButton *Popup(NSString *items, CGFloat width, NSString *rowStyle)
{
  NSError *e = nil;
  NSString *s = [NSString stringWithFormat:
    @"<column style=\"width: %gpx\"><row style=\"%@\"><popup id=\"p\" items=\"%@\"/></row></column>", width, rowStyle, items];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"p.trellis" error: &e];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &e] : nil;
  if (b == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  [b setFrame: NSMakeRect(0, 0, width, 600)];
  [b layoutTrellis];
  return (NSPopUpButton *)[TRLoader viewWithIdentifier: @"p" inView: b];
}

#ifdef GNUSTEP
/* A theme's popup: a wide arrow image at the end, and a title rect inset
   by 26 (Cromatica's, which then draws the title from 12). Stands in for
   the cell Trellis gives a <popup>; NSPopUpButtonCell's own rects are
   swapped so Trellis's -titleRectForBounds: runs on top of them. */
static NSRect ThemeTitleRect(id self, SEL _cmd, NSRect r)
{ return NSMakeRect(NSMinX(r) + 26, NSMinY(r), MAX(0, NSWidth(r) - 26), NSHeight(r)); }
static NSRect ThemeImageRect(id self, SEL _cmd, NSRect r)
{ return NSMakeRect(NSMaxX(r) - 34, NSMinY(r), 34, NSHeight(r)); }
#endif

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *longItems = @"The Table, Lead chat at the table, Charter page, A card from the old app and Added with the old names";
      NSArray *styles = @[ @"flex-wrap: wrap; gap: 6px; align-items: center", @"gap: 6px" ];
      for (NSString *style in styles)
        {
          NSPopUpButton *wide = Popup(longItems, 700, style);
          NSSize natural = [[wide cell] cellSize];
          printf("     row \"%s\": natural %gx%g\n", [style UTF8String], natural.width, natural.height);
          BOOL tall = NO, over = NO, shrinks = YES;
          for (NSNumber *n in @[ @700, @357, @200, @90 ])
            {
              CGFloat w = [n doubleValue];
              NSPopUpButton *p = Popup(longItems, w, style);
              NSRect f = [p frame];
              printf("       at %g: %gx%g\n", w, NSWidth(f), NSHeight(f));
              if (fabs(NSHeight(f) - natural.height) > 0.5) tall = YES;
              if (NSWidth(f) > MAX(w, 60) + 0.5) over = YES;
              if (w < natural.width && NSWidth(f) > w + 0.5 && w >= 60) shrinks = NO;
            }
          char what[200];
          snprintf(what, sizeof what, "[%s] one line at every width (no wrapped height)", [style UTF8String]);
          Expect(what, !tall);
          snprintf(what, sizeof what, "[%s] narrower than its longest item: it narrows to the room it has", [style UTF8String]);
          Expect(what, !over && shrinks);
        }
      NSPopUpButton *small = Popup(@"One, Two", 90, @"gap: 6px");
      NSSize sn = [[small cell] cellSize];
      /* Frames land on whole points; at a scale factor the natural size
         can be a fraction (a 24.49pt title at 2x), so up to a point over. */
      printf("     fits: %s, natural %s\n", [NSStringFromSize([small frame].size) UTF8String], [NSStringFromSize(sn) UTF8String]);
      Expect("a popup that fits keeps its natural size",
             NSWidth([small frame]) >= sn.width - 0.5 && NSWidth([small frame]) < sn.width + 1
             && NSHeight([small frame]) >= sn.height - 0.5 && NSHeight([small frame]) < sn.height + 1);
      NSPopUpButton *tiny = Popup(longItems, 20, @"gap: 6px");
      printf("     at 20: %gx%g\n", NSWidth([tiny frame]), NSHeight([tiny frame]));
      Expect("not narrower than a small floor (room for the arrow and an ellipsis)", NSWidth([tiny frame]) >= 40);
      /* At its natural width the title has room for the widest item: the
         title area ends before the chevron, and the natural width must
         allow for that (Adwaita's "System" drew as "Syst..." in a
         settings row with room to spare). */
      for (NSString *items in @[ @"System, Light, Dark", @"One, Two", longItems ])
        {
          NSPopUpButton *fit = Popup(items, 900, @"gap: 6px");
          NSPopUpButtonCell *pc = [fit cell];
          CGFloat widest = 0;
          NSDictionary *attrs = @{ NSFontAttributeName: [pc font] ?: [NSFont systemFontOfSize: 0] };
          for (NSMenuItem *mi in [pc itemArray]) widest = MAX(widest, [[mi title] sizeWithAttributes: attrs].width);
          NSRect tr = [pc titleRectForBounds: [fit bounds]];
          printf("     \"%s\": popup %g wide, title area %g, widest title %g\n", [[items substringToIndex: MIN([items length], 20)] UTF8String],
                 NSWidth([fit frame]), NSWidth(tr), widest);
          char what[200];
          snprintf(what, sizeof what, "at its natural width, the title area holds the widest item (%s)", [[items substringToIndex: MIN([items length], 20)] UTF8String]);
          Expect(what, NSWidth(tr) + 0.5 >= widest);
        }
#ifdef GNUSTEP
      /* With no image beside it (a theme such as Adwaita draws its own
         chevron and passes the title's own frame), the title area is the
         cell's own: it lost 4px at the end, and a bold "System" that fit
         drew as "Syst...". */
      {
        NSPopUpButton *np = Popup(@"System, Light, Dark", 900, @"gap: 6px");
        NSPopUpButtonCell *pc = [np cell];
        [pc setImagePosition: NSNoImage];
        NSRect r = NSMakeRect(11, 1, 63, 31);
        IMP plain = method_getImplementation(class_getInstanceMethod([NSPopUpButtonCell class], @selector(titleRectForBounds:)));
        NSRect mine = [pc titleRectForBounds: r];
        NSRect stock = ((NSRect (*)(id, SEL, NSRect))plain)(pc, @selector(titleRectForBounds:), r);
        printf("     no image: title area %g, NSPopUpButtonCell's %g\n", NSWidth(mine), NSWidth(stock));
        Expect("with no image beside it, the title area isn't cut short", NSWidth(mine) + 0.5 >= NSWidth(stock));
      }
      /* A wide arrow and an inset title (mail-client, under Cromatica):
         "Dock: Auto" fits its popup and drew as "Dock: ...". */
      {
        NSPopUpButton *dp = Popup(@"Dock: Auto, Dock: Below, Dock: Right", 900, @"gap: 6px");
        NSPopUpButtonCell *pc = [dp cell];
        Class c = [NSPopUpButtonCell class];
        SEL ts = @selector(titleRectForBounds:), is = @selector(imageRectForBounds:);
        Method tm = class_getInstanceMethod(c, ts), im = class_getInstanceMethod(c, is);
        IMP t0 = method_getImplementation(tm), i0 = method_getImplementation(im);
        class_replaceMethod(c, ts, (IMP)ThemeTitleRect, method_getTypeEncoding(tm));
        class_replaceMethod(c, is, (IMP)ThemeImageRect, method_getTypeEncoding(im));
        NSSize n = [pc cellSize];
        NSRect at = NSMakeRect(0, 0, n.width, n.height), tight = NSMakeRect(0, 0, n.width - 20, n.height);
        NSRect full = [pc titleRectForBounds: at], less = [pc titleRectForBounds: tight];
        /* As a theme draws it: the title rect is asked for a frame inside
           the button's (Cromatica: 126pt of a 129pt button), so that frame
           alone says nothing about whether the popup is narrow. */
        NSRect was = [dp frame];
        [dp setFrameSize: n];
        [pc setControlView: dp];  // as -drawWithFrame:inView: leaves it
        NSRect inset = [pc titleRectForBounds: NSMakeRect(1.5, 0, n.width - 3, n.height)];
        [dp setFrameSize: NSMakeSize(n.width - 20, n.height)];
        NSRect insetLess = [pc titleRectForBounds: NSMakeRect(1.5, 0, n.width - 23, n.height)];
        [dp setFrame: was];
        class_replaceMethod(c, ts, t0, method_getTypeEncoding(tm));
        class_replaceMethod(c, is, i0, method_getTypeEncoding(im));
        printf("     wide arrow, inset title: natural %g, title area %g; 20 narrower: %g\n", n.width, NSWidth(full), NSWidth(less));
        Expect("at its natural width a popup keeps the theme's title area", fabs(NSWidth(full) - (n.width - 26)) < 0.5);
        Expect("narrower than that, the title ends before the arrow", NSMaxX(less) <= n.width - 20 - 34 - 3.5);
        printf("     drawn 1.5 inside the button: title area %g; 20 narrower: %g\n", NSWidth(inset), NSWidth(insetLess));
        Expect("drawn in a frame inside the button's, at its natural width: still the theme's title area", fabs(NSWidth(inset) - (n.width - 29)) < 0.5);
        Expect("the same in a narrower button: the title ends before the arrow", NSMaxX(insetLess) <= n.width - 21.5 - 34 - 3.5);
      }
#endif
      NSPopUpButton *cut = Popup(longItems, 200, @"gap: 6px");
      Expect("its title is cut with an ellipsis, not wrapped", [[cut cell] lineBreakMode] == NSLineBreakByTruncatingTail);
      printf(gFail ? "POPUPNARROW FAIL\n" : "POPUPNARROW OK\n");
    }
  return gFail ? 1 : 0;
}
