/* A popup never wraps (aimanager-next: "Add a prerequisite" five times
   too tall). A popup's cell is a text cell that wraps, so below its
   natural width Trellis measured it as wrapped text, with the inset
   taken from the longest item minus the selected title: 360x167 at 357,
   200 and 90 px for a 415x34 popup. Expected, as GTK and AppKit have it:
   one line at its natural height at every width; given less room than
   its longest item it narrows to the room it has (not below a small
   floor), and the title is cut with an ellipsis rather than wrapped.
   Prints POPUPNARROW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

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
      Expect("a popup that fits keeps its natural size", fabs(NSWidth([small frame]) - sn.width) < 0.5 && fabs(NSHeight([small frame]) - sn.height) < 0.5);
      NSPopUpButton *tiny = Popup(longItems, 20, @"gap: 6px");
      printf("     at 20: %gx%g\n", NSWidth([tiny frame]), NSHeight([tiny frame]));
      Expect("not narrower than a small floor (room for the arrow and an ellipsis)", NSWidth([tiny frame]) >= 40);
      NSPopUpButton *cut = Popup(longItems, 200, @"gap: 6px");
      Expect("its title is cut with an ellipsis, not wrapped", [[cut cell] lineBreakMode] == NSLineBreakByTruncatingTail);
      printf(gFail ? "POPUPNARROW FAIL\n" : "POPUPNARROW OK\n");
    }
  return gFail ? 1 : 0;
}
