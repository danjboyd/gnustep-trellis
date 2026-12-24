/* A segmented control or view switcher keeps its frame in every state
   (Daniel: the new app's Table|Build switcher in the header moved when
   switched). For each place it can be (a row, a window-header) and each
   segment: select it as a click would (the control's action included),
   let layout and the toolbar settle, and compare the control's frame in
   the window with the first state's. Run in the default theme and
   Adwaita (GNUmakefile). Prints SEGFRAME OK. */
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

static void Pump(NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: secs];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

@interface Owner : NSObject
@property (nonatomic) int switched;
@end
@implementation Owner
- (void)switchLook:(id)sender { (void)sender; self.switched++; }
@end

/* Redraws the window from a format with two %@ (each item's selected=),
   as the new app does after every change, and finds the control again. */
static NSSegmentedControl *FindLook(NSWindow *w, TRBoxView *b)
{
  NSView *v = [TRLoader viewWithIdentifier: @"look" inView: b];
  if ([v isKindOfClass: [NSSegmentedControl class]]) return (NSSegmentedControl *)v;
  for (NSToolbarItem *it in [[w toolbar] items])
    {
      v = [TRLoader viewWithIdentifier: @"look" inView: [it view]];
      if ([v isKindOfClass: [NSSegmentedControl class]]) return (NSSegmentedControl *)v;
    }
  return nil;
}

static void CheckRedraw(NSString *what, NSString *fmt)
{
  NSError *err = nil;
  NSString *(^Src)(NSInteger) = ^NSString *(NSInteger sel) {
    return [NSString stringWithFormat: fmt, sel == 0 ? @"yes" : @"no", sel == 1 ? @"yes" : @"no"];
  };
  TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: Src(0) name: @"r.trellis" error: &err]
                                  owner: nil options: nil error: &err];
  if (b == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 300)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [b layoutTrellis];
  [w orderFront: nil];
  Pump(0.2);
  NSRect first = NSZeroRect;
  BOOL same = YES;
  NSMutableString *log = [NSMutableString string];
  for (int round = 0; round < 2; round++)
    for (NSInteger i = 0; i < 2; i++)
      {
        TRMarkupDocument *d = [TRMarkupDocument documentWithString: Src(i) name: @"r.trellis" error: &err];
        b = [TRLoader replaceBox: (TRBoxView *)[w contentView] withDocument: d owner: nil options: nil error: &err] ?: b;
        Pump(0.15);
        [w displayIfNeeded];
        NSSegmentedControl *sc = FindLook(w, (TRBoxView *)[w contentView]);
        NSRect f = sc ? [sc convertRect: [sc bounds] toView: nil] : NSZeroRect;
        [log appendFormat: @" %ld:%@", (long)i, NSStringFromRect(f)];
        if (round == 0 && i == 0) first = f;
        else if (!NSEqualRects(f, first)) same = NO;
      }
  printf("     %s:%s\n", [what UTF8String], [log UTF8String]);
  Expect([[NSString stringWithFormat: @"%@: the same frame after each redraw", what] UTF8String], same);
  [w close];
}

/* Two screens, each with its own header row: the switcher between two
   spacers, other groups beyond them (Card Table d7e7ee2's Table and
   Build headers, made-up labels). justify-self: center keeps it at the
   row's centre on both. */
static NSString *const kTableScreen =
  @"<column><row class=\"header\" style=\"gap: 6px; padding: 4px 8px\">"
  @"<button no-outlet=\"yes\" bordered=\"no\">‹ Projects</button>"
  @"<column><button no-outlet=\"yes\" bordered=\"no\">Sample project</button></column>"
  @"<spacer/><segmented id=\"look\" no-outlet=\"yes\" style=\"justify-self: center\"><item selected=\"yes\">Table</item><item>Build</item></segmented><spacer/>"
  @"<button no-outlet=\"yes\" bordered=\"no\">New card…</button><button no-outlet=\"yes\" bordered=\"no\">Needs you · 3</button>"
  @"<row><button no-outlet=\"yes\" bordered=\"no\">−</button><label>100%</label><button no-outlet=\"yes\" bordered=\"no\">+</button></row>"
  @"<button no-outlet=\"yes\" bordered=\"no\">Fit</button></row><label>Board</label></column>";
static NSString *const kBuildScreen =
  @"<column><row class=\"header\" style=\"gap: 6px; padding: 4px 8px\">"
  @"<button no-outlet=\"yes\" bordered=\"no\">‹ Projects</button>"
  @"<column><label>Sample project</label></column>"
  @"<spacer/><segmented id=\"look\" no-outlet=\"yes\" style=\"justify-self: center\"><item>Table</item><item selected=\"yes\">Build</item></segmented><spacer/>"
  @"<label>Agents</label><button no-outlet=\"yes\" bordered=\"no\">−</button><label>1</label><button no-outlet=\"yes\" bordered=\"no\">+</button>"
  @"</row><label>Build</label></column>";

static void CheckScreens(void)
{
  NSError *err = nil;
  TRBoxView *b = [TRLoader loadDocument: [TRMarkupDocument documentWithString: kTableScreen name: @"t.trellis" error: &err]
                                  owner: nil options: nil error: &err];
  if (b == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 1000, 300)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [b layoutTrellis];
  [w orderFront: nil];
  Pump(0.2);
  NSMutableString *log = [NSMutableString string];
  NSRect first = NSZeroRect;
  BOOL same = YES, centred = YES;
  for (int i = 0; i < 4; i++)
    {
      NSString *src = (i % 2) ? kBuildScreen : kTableScreen;
      if (i > 0)
        b = [TRLoader replaceBox: (TRBoxView *)[w contentView]
                    withDocument: [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err]
                           owner: nil options: nil error: &err] ?: b;
      Pump(0.15);
      NSSegmentedControl *sc = FindLook(w, (TRBoxView *)[w contentView]);
      NSRect f = sc ? [sc convertRect: [sc bounds] toView: nil] : NSZeroRect;
      [log appendFormat: @" %@:%@", (i % 2) ? @"Build" : @"Table", NSStringFromRect(f)];
      if (i == 0) first = f;
      else if (!NSEqualRects(f, first)) same = NO;
      /* In the content's own units (base coordinates are device pixels
         at a scale factor). */
      NSRect inContent = sc ? [sc convertRect: [sc bounds] toView: [w contentView]] : NSZeroRect;
      if (fabs(NSMidX(inContent) - NSWidth([[w contentView] bounds]) / 2) > 1) centred = NO;
    }
  printf("     two screens:%s\n", [log UTF8String]);
  /* The headers need 1000pt to centre the switcher between their side
     groups (narrower, it gives way to them: right). At -GSScaleFactor 2
     the 1600-pixel test screen holds only 800pt. */
  CGFloat cw = NSWidth([[w contentView] bounds]);
  if (cw < 999)
    printf("ok   Table and Build screens: skipped, the window got %.0fpt of 1000 (screen too small at this scale)\n", cw);
  else
    Expect("Table and Build screens: the switcher (justify-self: center) has one frame, centred on its row", same && centred);
  [w close];
}

static void Check(NSString *what, NSString *src)
{
  Owner *o = [Owner new];
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"s.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: o options: nil error: &err] : nil;
  if (b == nil) { printf("     load: %s\n", [[err localizedDescription] UTF8String]); gFail++; return; }
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 900, 300)
                                            styleMask: NSWindowStyleMaskTitled | NSWindowStyleMaskResizable
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [b layoutTrellis];
  [w orderFront: nil];
  Pump(0.2);
  NSSegmentedControl *sc = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"look" inView: [[w contentView] superview] ?: b];
  if (![sc isKindOfClass: [NSSegmentedControl class]])
    for (NSToolbarItem *it in [[w toolbar] items])
      {
        NSView *v = [TRLoader viewWithIdentifier: @"look" inView: [it view]];
        if ([v isKindOfClass: [NSSegmentedControl class]]) sc = (NSSegmentedControl *)v;
      }
  if (![sc isKindOfClass: [NSSegmentedControl class]]) { printf("     %s: no control\n", [what UTF8String]); gFail++; [w close]; return; }
  NSRect first = NSZeroRect;
  BOOL same = YES;
  NSMutableString *log = [NSMutableString string];
  for (int round = 0; round < 2; round++)
    for (NSInteger i = 0; i < [sc segmentCount]; i++)
      {
        [sc setSelectedSegment: i];
        [sc sendAction: [sc action] to: [sc target]];
        [[w contentView] setNeedsDisplay: YES];
        Pump(0.15);
        [w displayIfNeeded];
        NSRect f = [sc convertRect: [sc bounds] toView: nil];
        [log appendFormat: @" %ld:%@", (long)i, NSStringFromRect(f)];
        if (round == 0 && i == 0) first = f;
        else if (!NSEqualRects(f, first)) same = NO;
      }
  printf("     %s:%s\n", [what UTF8String], [log UTF8String]);
  Expect([[NSString stringWithFormat: @"%@: the control's frame is the same in every state", what] UTF8String], same);
  [w close];
}

/* winuitheme's SelectorBar: a theme style whose items are each their own
   label's width, measured by the theme's cell. A stand-in theme here:
   the control answers GSThemeStyle "selector-bar" and its cell measures
   150 points; the control asks for that width, not equal segments. */
static NSString *SelectorBarStyle(id self, SEL _cmd) { (void)self; (void)_cmd; return @"selector-bar"; }
static NSSize SelectorBarCellSize(id self, SEL _cmd) { (void)self; (void)_cmd; return NSMakeSize(150, 30); }
static void CheckSelectorBar(void)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column><segmented id=\"s\" no-outlet=\"yes\"><item>Mine</item><item>Everyone in the team</item></segmented></column>"
                                                       name: @"sb.trellis" error: &err];
  TRBoxView *b = [TRLoader loadDocument: d owner: nil options: nil error: &err];
  NSSegmentedControl *s = (NSSegmentedControl *)[TRLoader viewWithIdentifier: @"s" inView: b];
  CGFloat equal = [(id<TRSizeForWidth>)s trellisSizeForWidth: 1000].width;
  Class sc = objc_allocateClassPair([s class], "TRTestSelectorBarControl", 0);
  class_addMethod(sc, @selector(GSThemeStyle), (IMP)SelectorBarStyle, "@@:");
  objc_registerClassPair(sc);
  Class cc = objc_allocateClassPair([[s cell] class], "TRTestSelectorBarCell", 0);
  class_addMethod(cc, @selector(cellSize), (IMP)SelectorBarCellSize, method_getTypeEncoding(class_getInstanceMethod([NSCell class], @selector(cellSize))));
  objc_registerClassPair(cc);
  object_setClass([s cell], cc);
  object_setClass(s, sc);
  CGFloat bar = [(id<TRSizeForWidth>)s trellisSizeForWidth: 1000].width;
  printf("     equal segments %.0f, selector-bar %.0f\n", equal, bar);
  Expect("a selector-bar style (WinUITheme) takes the theme cell's width, not equal segments", bar == 150 && equal > 150);
}

/* Each segment's label is centred in it (Daniel: "all our segmented
   controls have right-aligned text labels"; mail-client): the columns of
   the label's dark ink, across the middle rows, centred on the segment,
   for a short and a long label. */
static void CheckLabelCentre(void)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 240, 24) styleMask: NSWindowStyleMaskBorderless
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  NSView *root = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 240, 24)];
  [w setContentView: root];
  TRSegmentedControl *sc = [[TRSegmentedControl alloc] initWithFrame: NSMakeRect(0, 0, 240, 24)];
  [sc setSegmentCount: 2];
  [sc setLabel: @"Mi" forSegment: 0];
  [sc setLabel: @"Unread Messages" forSegment: 1];
  [sc setWidth: 120 forSegment: 0];
  [sc setWidth: 120 forSegment: 1];
  [root addSubview: sc];
  [sc setFrame: NSMakeRect(0, 0, 240, 24)];
  [w orderFront: nil];
  [root display];
  NSBitmapImageRep *rep = [root bitmapImageRepForCachingDisplayInRect: [root bounds]];
  [root cacheDisplayInRect: [root bounds] toBitmapImageRep: rep];
  BOOL ok = YES;
  /* The rep is in device pixels (480 wide at 2x): scan in pixels, report
     in points. */
  double k = [rep pixelsWide] / NSWidth([root bounds]);
  for (int seg = 0; seg < 2; seg++)
    {
      int first = -1, last = -1;
      for (int x = (int)((seg * 120 + 6) * k); x < (int)((seg * 120 + 114) * k); x++)
        for (int y = (int)(8 * k); y <= (int)(16 * k); y++)
          {
            NSColor *c = [[rep colorAtX: x y: y] colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
            if (([c redComponent] + [c greenComponent] + [c blueComponent]) / 3 < 0.45)
              {
                if (first < 0) first = x;
                last = x;
                break;
              }
          }
      double centre = (first + last + 1) / 2.0 / k - 0.5, want = seg * 120 + 60;
      if (first >= 0) { first = (int)(first / k); last = (int)(last / k); }
      printf("     segment %d label ink %d-%d, centre %.1f (segment centre %.0f)\n", seg, first, last, centre, want);
      ok = ok && first >= 0 && fabs(centre - want) <= 2;
    }
  Expect("segment labels are centred in their segments, short and long", ok);
  [w close];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      Check(@"segmented in a row",
            @"<column><row><label>Look</label><segmented id=\"look\" no-outlet=\"yes\" action=\"switchLook:\">"
            @"<item selected=\"yes\">Table</item><item>Build</item></segmented><label>after</label></row></column>");
      Check(@"view-switcher in a row",
            @"<column><row><view-switcher id=\"look\" no-outlet=\"yes\" action=\"switchLook:\">"
            @"<view-item title=\"Table\" selected=\"yes\"/><view-item title=\"Build\"/></view-switcher><label>after</label></row></column>");
      Check(@"view-switcher in a window-header",
            @"<column><window-header title=\"All projects\">"
            @"<view-switcher id=\"look\" no-outlet=\"yes\" action=\"switchLook:\">"
            @"<view-item title=\"Table\" selected=\"yes\"/><view-item title=\"Build\"/></view-switcher>"
            @"<button no-outlet=\"yes\" kind=\"primary\">New area</button></window-header><label>Body</label></column>");
      CheckScreens();
      CheckSelectorBar();
      CheckLabelCentre();
      CheckRedraw(@"view-switcher in a window-header, the window redrawn",
            @"<column><window-header title=\"All projects\">"
            @"<view-switcher id=\"look\" no-outlet=\"yes\">"
            @"<view-item title=\"Table\" selected=\"%@\"/><view-item title=\"Build\" selected=\"%@\"/></view-switcher>"
            @"<button no-outlet=\"yes\" kind=\"primary\">New area</button></window-header><label>Body</label></column>");
      CheckRedraw(@"segmented in a row, the window redrawn",
            @"<column><row><label>Look</label><segmented id=\"look\" no-outlet=\"yes\">"
            @"<item selected=\"%@\">Table</item><item selected=\"%@\">Build</item></segmented><label>after</label></row></column>");
    }
  printf("%s\n", gFail ? "SEGFRAME FAIL" : "SEGFRAME OK");
  return gFail ? 1 : 0;
}
