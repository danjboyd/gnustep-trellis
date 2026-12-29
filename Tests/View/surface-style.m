/* TRSurfaceStyle (aimanager-next's chat, one text view): a pack's kind
   read from code.
   - the fallback pack has message me, other, event, code, code-inline;
   - me: a background, padding and round corners; code: a fixed-pitch
     font; event: smaller and muted; an unknown kind is nil;
   - a theme's pack overrides it (var() resolved against its tokens),
     border and per-corner radii included;
   - -drawInRect:inView: fills inside the corners and strokes the border.
   Prints SURFACESTYLE OK. */
#import <AppKit/AppKit.h>
#import "TRSurfaceStyle.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail = 1;
}

/* A colour (a style's, or a drawn pixel) against CSS components. CSS
   colours are sRGB; on macOS Generic RGB isn't sRGB (gamma 1.8), and the
   style's colour checks read there failed in trellis-conformance's 14417
   run. So on Cocoa both are read in sRGB; GNUstep keeps its generic
   reading. Near() stays for expectations that aren't CSS colours (the
   window's own white). */
static BOOL NearIn(NSColor *c, NSColorSpace *space, CGFloat r, CGFloat g, CGFloat b)
{
  NSColor *x = [c colorUsingColorSpace: space];
  return x && fabs([x redComponent] - r) < 0.02 && fabs([x greenComponent] - g) < 0.02 && fabs([x blueComponent] - b) < 0.02;
}
static BOOL NearCSS(NSColor *c, CGFloat r, CGFloat g, CGFloat b)
{
#ifdef GNUSTEP
  return NearIn(c, [NSColorSpace genericRGBColorSpace], r, g, b);
#else
  return NearIn(c, [NSColorSpace sRGBColorSpace], r, g, b);
#endif
}
static BOOL Near(NSColor *c, CGFloat r, CGFloat g, CGFloat b)
{
  NSColor *x = [c colorUsingColorSpace: [NSColorSpace genericRGBColorSpace]];
  return x && fabs([x redComponent] - r) < 0.02 && fabs([x greenComponent] - g) < 0.02 && fabs([x blueComponent] - b) < 0.02;
}

@interface Pad : NSView
@property (nonatomic, strong) TRSurfaceStyle *style;
@end
@implementation Pad
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r { (void)r; [[NSColor whiteColor] set]; NSRectFill([self bounds]); [self.style drawInRect: NSMakeRect(10, 10, 80, 40) inView: self]; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      /* 1. The fallback pack. */
      NSArray *kinds = @[ @"me", @"other", @"event", @"code", @"code-inline" ];
      BOOL all = YES;
      for (NSString *k in kinds) all = all && [TRSurfaceStyle styleForElement: @"message" kind: k] != nil;
      Expect("the fallback pack has message me, other, event, code and code-inline", all);
      TRSurfaceStyle *me = [TRSurfaceStyle styleForElement: @"message" kind: @"me"];
      Expect("me: a background, padding, round corners",
             me.backgroundColor != nil && me.padding.left > 0 && me.padding.top > 0 && [me cornerRadiusAtIndex: 0] >= 6);
      TRSurfaceStyle *code = [TRSurfaceStyle styleForElement: @"message" kind: @"code"];
      BOOL fixed = code.font != nil && ([code.font isFixedPitch] || [[code.font fontName] isEqual: [[NSFont userFixedPitchFontOfSize: 12] fontName]]);
      Expect("code: the fixed-pitch font on a background", fixed && code.backgroundColor != nil);
      if (!fixed) printf("     code font: %s (fixed pitch font %s)\n", [[code.font fontName] UTF8String], [[[NSFont userFixedPitchFontOfSize: 12] fontName] UTF8String]);
      TRSurfaceStyle *ev = [TRSurfaceStyle styleForElement: @"message" kind: @"event"];
      Expect("event: smaller, muted", ev.font != nil && [ev.font pointSize] < [NSFont systemFontSize] + 0.01 && ev.textColor != nil);
      Expect("an unknown kind is nil", [TRSurfaceStyle styleForElement: @"message" kind: @"nonesuch"] == nil);

      /* 2. A theme's pack overrides it. */
      [[NSUserDefaults standardUserDefaults] removeVolatileDomainForName: NSArgumentDomain]; [[NSUserDefaults standardUserDefaults] setVolatileDomain: @{@"TrellisRolePack": @"chat"} forName: NSArgumentDomain];
      NSError *err = nil;
      TRRolePack *p = [TRRolePack packWithComponentsString: [NSString stringWithFormat:
        @"<components roles-version=\"%ld\"><theme-tokens>--tr-chat-tint: #3366cc;</theme-tokens>"
        @"<kind element=\"message\" name=\"me\">background-color: var(--tr-chat-tint); color: #ffffff; padding: 6px 12px; "
        @"border-radius: 14px; border-bottom-right-radius: 4px; border: 2px solid #102040; -tr-theme-style: bubble</kind>"
        @"</components>", (long)TRRolesVersion] name: @"chat" error: &err];
      if (p == nil) printf("     pack: %s\n", [[err localizedDescription] UTF8String]);
      [TRRolePack registerPack: p forTheme: [TRRolePack activeThemeName]];
      me = [TRSurfaceStyle styleForElement: @"message" kind: @"me"];
      Expect("a theme's pack: its background (var() resolved) and text colour",
             NearCSS(me.backgroundColor, 0.2, 0.4, 0.8) && NearCSS(me.textColor, 1, 1, 1));
      Expect("...padding 6 12, corners 14 with the bottom-right 4",
             me.padding.top == 6 && me.padding.left == 12 && me.padding.right == 12 && [me cornerRadiusAtIndex: 0] == 14
             && [me cornerRadiusAtIndex: 2] == 4);
      Expect("...its border, and -tr-theme-style", me.borderWidth == 2 && NearCSS(me.borderColor, 0x10/255.0, 0x20/255.0, 0x40/255.0)
             && [me.themeStyle isEqual: @"bubble"]);
      Expect("...kinds it doesn't set still come from the fallback", [TRSurfaceStyle styleForElement: @"message" kind: @"code"] != nil);

      /* 3. Drawing. */
      Pad *pad = [[Pad alloc] initWithFrame: NSMakeRect(0, 0, 100, 60)];
      pad.style = me;
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 60) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: pad];
      [w orderFront: nil];
      [w display];
      NSBitmapImageRep *rep = [pad bitmapImageRepForCachingDisplayInRect: [pad bounds]];
      [pad cacheDisplayInRect: [pad bounds] toBitmapImageRep: rep];
      CGFloat s = [rep pixelsWide] / 100.0;
      NSColor *mid = [rep colorAtX: (NSInteger)(50 * s) y: (NSInteger)(30 * s)];
      NSColor *corner = [rep colorAtX: (NSInteger)(11 * s) y: (NSInteger)(11 * s)];
      NSColor *edge = [rep colorAtX: (NSInteger)(50 * s) y: (NSInteger)(10.5 * s)];
      Expect("drawn: the background inside", NearCSS(mid, 0.2, 0.4, 0.8));
      if (!NearCSS(mid, 0.2, 0.4, 0.8)) printf("     mid %s corner %s edge %s (scale %.2f)\n", [[mid description] UTF8String], [[corner description] UTF8String], [[edge description] UTF8String], s);
      Expect("...not in the rounded corner", Near(corner, 1, 1, 1));
      Expect("...the border on the edge", NearCSS(edge, 0x10/255.0, 0x20/255.0, 0x40/255.0));
      [TRRolePack registerPack: nil forTheme: [TRRolePack activeThemeName]];
      [w close];
    }
  printf("%s\n", gFail ? "SURFACESTYLE FAIL" : "SURFACESTYLE OK");
  return gFail ? 1 : 0;
}
