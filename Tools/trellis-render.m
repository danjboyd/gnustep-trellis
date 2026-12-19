/* trellis-render - lays out a Trellis screen offscreen and writes a PNG and
   a JSON frame dump (docs/design.md section 5).

   On GNUstep it refuses to run unless the home directory and the
   effective user defaults and Library all resolve inside a private
   GNUSTEP_HOME (Tools/TRIsolation.h), so it can never touch a real
   user's settings. Use scripts/run-headless.sh.

   Copyright (C) 2026 Dan Boyd
   Licensed under the GNU LGPL, version 2.1 or later; see COPYING.LIB.
*/

#import <AppKit/AppKit.h>
#import "TRArguments.h"
#import "TRBoxView.h"
#import "TRViewMeasure.h"
#import "TRLint.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRSplitView.h"
#import "TRInspect.h"
#import "TRRoles.h"
#import "TRDialog.h"
#import "TRAppKitCompat.h"
#import "TRIsolation.h"
#ifdef GNUSTEP
#ifdef _WIN32
/* The one shell32 call, declared here: <shlobj.h> pulls in COM headers
   that need Windows' `interface` macro, which gnustep-base undefines so
   that @interface works. */
HRESULT WINAPI SHGetFolderPathW(HWND hwnd, int csidl, HANDLE token, DWORD flags, LPWSTR path);
#ifndef CSIDL_PROFILE
#define CSIDL_PROFILE 0x0028
#endif
#ifndef SHGFP_TYPE_CURRENT
#define SHGFP_TYPE_CURRENT 0
#endif
#else
#import <pwd.h>
#endif
#import <unistd.h>
#endif

extern TRBoxView *TRSampleScreen(NSString *name);
extern NSArray<NSString *> *TRSampleScreenNames(void);

static void TRDie(int code, NSString *fmt, ...) NS_FORMAT_FUNCTION(2,3);
static void TRDie(int code, NSString *fmt, ...)
{
  va_list ap;
  va_start(ap, fmt);
  NSString *m = [[NSString alloc] initWithFormat: fmt arguments: ap];
  va_end(ap);
  fprintf(stderr, "trellis-render: %s\n", [m UTF8String]);
  exit(code);
}

/* Fail closed unless this process is isolated from real user settings. */
static void TRCheckIsolation(void)
{
#ifdef GNUSTEP
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  /* The real home from the password database: HOME and GNUSTEP_HOME can
     both be changed, and gnustep-base itself may use this one. */
#ifdef _WIN32
  /* Windows: the profile folder the shell reports, not USERPROFILE. */
  WCHAR prof[MAX_PATH];
  if (SHGetFolderPathW(NULL, CSIDL_PROFILE, NULL, SHGFP_TYPE_CURRENT, prof) != S_OK)
    TRDie(3, @"can't find the real profile folder; refusing to run");
  NSString *realHome = [NSString stringWithCharacters: (const unichar *)prof length: wcslen(prof)];
#else
  struct passwd *pw = getpwuid(getuid());
  if (pw == NULL || pw->pw_dir == NULL) TRDie(3, @"can't find the real home directory; refusing to run");
  NSString *realHome = [NSString stringWithUTF8String: pw->pw_dir];
#endif
  NSString *gh = env[@"GNUSTEP_HOME"] ?: @"";
  NSString *home = NSHomeDirectory();
  NSArray *lib = NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES);
  NSString *userLib = [lib firstObject];
  /* The effective defaults directory, as gnustep-base resolves it
     (GNUSTEP_CONFIG_FILE included). */
  NSString *defaults = GSDefaultsRootForUser(NSUserName());
  NSString *why = TRIsolationProblem(realHome, gh, home, userLib, defaults);
  if (why) TRDie(3, @"%@; refusing to run (use scripts/run-headless.sh)", why);
#ifndef _WIN32
  NSString *display = env[@"DISPLAY"];
  if ([display length] == 0 || [display isEqualToString: @":0"] || [display isEqualToString: @":0.0"])
    TRDie(3, @"DISPLAY is %@; trellis-render only runs on a private Xvfb display",
          display ?: @"unset");
#endif
#ifdef _WIN32
  /* Windows has no X display to keep private: trellis-render never orders
     its window on screen (it draws the view tree into a bitmap). But
     gnustep-base writes message-port names to the user's registry
     (HKCU\Software\GNUstepNSMessagePort) on every launch, whatever the
     private home, so a run must also be a dedicated test user's: named
     in TRELLIS_TEST_USER, and the user this process runs as. */
  NSString *testUser = env[@"TRELLIS_TEST_USER"];
  if ([testUser length] == 0 || [testUser caseInsensitiveCompare: NSUserName()] != NSOrderedSame)
    TRDie(3, @"on Windows trellis-render runs only as the dedicated test user named in "
          @"TRELLIS_TEST_USER (set: %@; running as: %@), because GNUstep writes to the user's "
          @"registry; refusing to run", [testUser length] ? testUser : @"no", NSUserName());
#endif
#endif
}

/* The frame dump is TRFrameTreeForView (TRInspect.h). */

/* ---- Outlines overlay ---- */

static void TROutline(NSView *v, NSPoint origin)
{
  if ([v isHidden]) return;
  NSRect f = [v frame];
  NSRect r = NSMakeRect(origin.x + f.origin.x, origin.y + f.origin.y, f.size.width, f.size.height);
  BOOL box = [v isKindOfClass: [TRBoxView class]];
  [(box ? [NSColor colorWithCalibratedRed: 0.1 green: 0.45 blue: 0.85 alpha: 0.8]
        : [NSColor colorWithCalibratedRed: 0.9 green: 0.3 blue: 0.1 alpha: 0.7]) set];
  NSFrameRectWithWidth(r, 1);
  if (box)
    for (NSView *c in [v subviews])
      TROutline(c, r.origin);
}

/* ---- Rendering ---- */

#ifdef GNUSTEP
/* A render bigger than its window can be. GNUstep reads the PNG back from
   the window's backing store, and Windows caps a window near the screen
   size (788 rows on a 1024x768 runner), so what lay beyond came out
   transparent or blank (winuitheme: a 1280-wide render on a 1024-wide
   runner lost everything right of x=1044). Instead: the box goes in a
   holder one tile in size, is shifted one tile at a time, and each tile
   is read back and copied into one bitmap. The window background goes
   under it, as TRSnapshot does. */
static NSBitmapImageRep *TRStitchedBitmap(TRBoxView *box, CGFloat tileW, CGFloat tileH)
{
  NSWindow *win = [box window];
  NSRect bb = [box frame];
  CGFloat W = NSWidth(bb), H = NSHeight(bb);
  if (tileW <= 0 || tileW > W) tileW = W;
  if (tileH <= 0 || tileH > H) tileH = H;
  NSView *holder = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, tileW, tileH)];
  [win setContentView: holder];
  [holder addSubview: box];
  NSBitmapImageRep *out = nil;
  NSInteger bpp = 0;   /* bytes per pixel */
  for (CGFloat top = 0; top < H; top += tileH)
    for (CGFloat left = 0; left < W; left += tileW)
      {
        CGFloat h = MIN(tileH, H - top), w = MIN(tileW, W - left);
        /* The box's point (left, top from its top) at the holder's top-left. */
        [box setFrameOrigin: NSMakePoint(-left, tileH - H + top)];
        [holder display];
        NSRect r = NSMakeRect(0, tileH - h, w, h);
        NSBitmapImageRep *tile = [holder bitmapImageRepForCachingDisplayInRect: r];
        if (tile == nil) return nil;
        [holder cacheDisplayInRect: r toBitmapImageRep: tile];
        if (out == nil)
          {
            bpp = [tile bitsPerPixel] / 8;
            out = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL pixelsWide: (NSInteger)ceil(W)
                                                          pixelsHigh: (NSInteger)ceil(H)
                                                       bitsPerSample: [tile bitsPerSample]
                                                     samplesPerPixel: [tile samplesPerPixel]
                                                            hasAlpha: [tile hasAlpha] isPlanar: NO
                                                      colorSpaceName: [tile colorSpaceName]
                                                         bytesPerRow: 0 bitsPerPixel: [tile bitsPerPixel]];
          }
        if (out == nil || bpp <= 0 || [tile bitsPerPixel] / 8 != bpp || [tile isPlanar]) return nil;
        NSInteger rows = MIN([tile pixelsHigh], [out pixelsHigh] - (NSInteger)top);
        NSInteger cols = MIN([tile pixelsWide], [out pixelsWide] - (NSInteger)left);
        for (NSInteger y = 0; y < rows; y++)
          memcpy([out bitmapData] + ((NSInteger)top + y) * [out bytesPerRow] + (NSInteger)left * bpp,
                 [tile bitmapData] + y * [tile bytesPerRow], cols * bpp);
      }
  [box removeFromSuperview];
  [box setFrameOrigin: NSZeroPoint];
  [win setContentView: box];
  if (out == nil) return nil;
  NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: out];
  [NSGraphicsContext saveGraphicsState];
  [NSGraphicsContext setCurrentContext: ctx];
  [[NSColor windowBackgroundColor] set];
  NSRectFillUsingOperation(NSMakeRect(0, 0, W, H), NSCompositeDestinationOver);
  [NSGraphicsContext restoreGraphicsState];
  return out;
}
#endif

/* tileW / tileH > 0: capture in tiles that size (TRStitchedBitmap). */
static NSData *TRRenderPNG(TRBoxView *box, BOOL outlines, CGFloat tileW, CGFloat tileH)
{
  NSBitmapImageRep *rep = nil;
#ifdef GNUSTEP
  if (tileW > 0 || tileH > 0) rep = TRStitchedBitmap(box, tileW, tileH);
#else
  (void)tileW; (void)tileH;
#endif
  if (rep == nil) rep = [TRSnapshot bitmapForView: box error: NULL];
  if (rep == nil) return nil;
  if (outlines)
    {
      NSRect b = [box bounds];
      NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
      [NSGraphicsContext saveGraphicsState];
      [NSGraphicsContext setCurrentContext: ctx];
      /* Bitmap contexts are not flipped: flip so frames map directly. */
      NSAffineTransform *t = [NSAffineTransform transform];
      [t translateXBy: 0 yBy: NSHeight(b)];
      [t scaleXBy: 1 yBy: -1];
      [t concat];
      for (NSView *c in [box subviews]) TROutline(c, NSZeroPoint);
      [NSGraphicsContext restoreGraphicsState];
    }
  return [rep representationUsingType: NSBitmapImageFileTypePNG properties: @{}];
}

static NSString *TRWithSuffix(NSString *path, NSString *suffix)
{
  if (suffix == nil) return path;
  NSString *ext = [path pathExtension];
  return [[[path stringByDeletingPathExtension] stringByAppendingFormat: @"-%@", suffix]
           stringByAppendingPathExtension: ext];
}

static void TRUsage(void)
{
  fprintf(stderr,
    "usage: trellis-render (Screen.trellis [--sample S.json] | --screen NAME)\n"
    "                      [--width W | --widths W1,W2,...] [--height H]\n"
    "                      [--png out.png] [--json out.json] [--outlines] [--lint] [--theme NAME] [--pack roles.trellis]\n"
    "                      [--appearance light|dark] [--dialog ID] [-DefaultsKey value ...] [--GNU-Debug=NAME]\n"
    "--dialog ID renders the document's <dialog id=ID> as it opens, centred over a dimmed backdrop\n"
    "screens: %s\n", [[TRSampleScreenNames() componentsJoinedByString: @", "] UTF8String]);
  exit(2);
}

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      NSArray<NSString *> *args = TRArguments(argc, argv);
      NSString *screen = nil, *png = nil, *json = nil, *file = nil, *samplePath = nil;
      NSMutableArray *widths = [NSMutableArray array];
      double height = NAN;
      BOOL outlines = NO, printLint = NO;
      NSString *theme = nil, *appearance = nil, *packPath = nil, *dialogId = nil;
      for (int i = 1; i < argc; i++)
        {
          NSString *a = args[i];
          NSString *next = (i + 1 < argc) ? args[i + 1] : nil;
          if ([a isEqualToString: @"--screen"] && next) { screen = next; i++; }
          else if ([a isEqualToString: @"--width"] && next) { [widths addObject: @([next doubleValue])]; i++; }
          else if ([a isEqualToString: @"--widths"] && next)
            {
              for (NSString *w in [next componentsSeparatedByString: @","])
                [widths addObject: @([w doubleValue])];
              i++;
            }
          else if ([a isEqualToString: @"--height"] && next) { height = [next doubleValue]; i++; }
          else if ([a isEqualToString: @"--png"] && next) { png = next; i++; }
          else if ([a isEqualToString: @"--json"] && next) { json = next; i++; }
          else if ([a isEqualToString: @"--outlines"]) outlines = YES;
          else if ([a isEqualToString: @"--lint"]) printLint = YES;
          else if ([a isEqualToString: @"--theme"] && next) { theme = next; i++; }
          else if ([a isEqualToString: @"--sample"] && next) { samplePath = next; i++; }
          else if ([a isEqualToString: @"--appearance"] && next) { appearance = next; i++; }
          else if ([a isEqualToString: @"--pack"] && next) { packPath = next; i++; }
          else if ([a isEqualToString: @"--dialog"] && next) { dialogId = next; i++; }
          /* -Key value: an NSUserDefaults argument (GNUstep already put it
             in the argument domain), e.g. -GnomeThemeColorScheme force-dark. */
          else if ([a hasPrefix: @"-"] && ![a hasPrefix: @"--"] && next) i++;
          /* --GNU-Debug=NAME: GNUstep's debug logging, read by NSProcessInfo
             itself (--GNU-Debug=TRCanvas: whether zoomed canvas text drew
             unhinted). */
          else if ([a hasPrefix: @"--GNU-Debug="]) continue;
          else if ([[a pathExtension] caseInsensitiveCompare: @"trellis"] == NSOrderedSame && file == nil) file = a;
          else TRUsage();
        }
      if (screen == nil && file == nil) TRUsage();
      TRMarkupDocument *doc = nil;
      NSDictionary *sample = nil;
      if (file)
        {
          NSError *err = nil;
          doc = [TRMarkupDocument documentWithContentsOfFile: file error: &err];
          if (doc == nil) TRDie(1, @"%@", [err localizedDescription]);
          if (samplePath == nil)
            {
              NSString *guess = [[file stringByDeletingPathExtension] stringByAppendingPathExtension: @"sample.json"];
              if ([[NSFileManager defaultManager] fileExistsAtPath: guess]) samplePath = guess;
            }
          if (samplePath)
            {
              NSData *sd = [NSData dataWithContentsOfFile: samplePath];
              sample = sd ? [NSJSONSerialization JSONObjectWithData: sd options: 0 error: &err] : nil;
              if (![sample isKindOfClass: [NSDictionary class]])
                TRDie(1, @"%@: not a JSON object (%@)", samplePath, err ? [err localizedDescription] : @"unreadable");
            }
          screen = [[file lastPathComponent] stringByDeletingPathExtension];
        }
      if ([widths count] == 0) [widths addObject: @480];

      TRCheckIsolation();
      if (appearance && ![appearance isEqualToString: @"light"] && ![appearance isEqualToString: @"dark"])
        TRUsage();
      if (theme || appearance)
        {
          /* Volatile (argument-domain) settings: nothing is written to disk. */
          NSUserDefaults *defs = [NSUserDefaults standardUserDefaults];
          NSMutableDictionary *args = [[defs volatileDomainForName: NSArgumentDomain] mutableCopy]
            ?: [NSMutableDictionary dictionary];
          if (theme) args[@"GSTheme"] = theme;
#ifdef GNUSTEP
          /* GNUstep has no appearance API; Adwaita and WinUITheme read their
             colour scheme from a default. */
          if (appearance)
            {
              BOOL dark = [appearance isEqualToString: @"dark"];
              args[@"GnomeThemeColorScheme"] = dark ? @"force-dark" : @"force-light";
              args[@"WinUIThemeColorScheme"] = dark ? @"2" : @"1";
            }
#endif
          [defs removeVolatileDomainForName: NSArgumentDomain];
          [defs setVolatileDomain: args forName: NSArgumentDomain];
        }
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      /* --pack FILE: a role pack registered for the active theme, as an app
         would, so a pack can be tried without installing a theme. The file
         is parsed again after it, so its tokens are in scope. */
      if (packPath)
        {
          NSError *err = nil;
          TRRolePack *pk = [TRRolePack packWithComponentsFile: packPath error: &err];
          if (pk == nil)
            {
              fprintf(stderr, "trellis-render: the role pack %s doesn't load: %s\n", [packPath UTF8String],
                      [[err localizedDescription] UTF8String]);
              return 3;
            }
          [TRRolePack registerPack: pk forTheme: [TRRolePack activeThemeName]];
        }
      /* Parsed again now the theme is up, as an app parses after launch:
         the active packs' tokens (a theme bundle's, a TrellisRolePack
         built-in's, --pack's) are then in scope. */
      if (file)
        {
          NSError *err = nil;
          TRUpdateThemeTokens();
          doc = [TRMarkupDocument documentWithContentsOfFile: file error: &err];
          if (doc == nil) TRDie(1, @"%@", [err localizedDescription]);
        }
      /* On macOS no NSApplication or window is created: the view tree draws
         straight into a bitmap (cacheDisplayInRect:), so rendering never
         needs a WindowServer/Aqua session and is safe over ssh. */

      int lintErrors = 0;
      for (NSNumber *wn in widths)
        {
          double W = [wn doubleValue];
          NSString *suffix = [widths count] > 1 ? [NSString stringWithFormat: @"%g", W] : nil;
          TRBoxView *box;
          if (doc)
            {
              NSError *err = nil;
              /* No owner: outlets and actions are not bound when rendering
                 (trellis-lint --owner checks them). */
              box = [TRLoader loadDocument: doc owner: nil error: &err];
              if (box == nil) TRDie(1, @"%@", [err localizedDescription]);
              if (sample && ![TRLoader applySample: sample toView: box error: &err])
                TRDie(1, @"%@", [err localizedDescription]);
            }
          else
            box = TRSampleScreen(screen);
          if (box == nil) TRDie(2, @"unknown screen '%@'", screen);
          if (dialogId)
            {
              /* The dialog as it opens (its pack's content at its natural
                 size), centred over a dimmed stage the size of the render,
                 as a modal dialog sits over its window. */
              NSView *dv = [TRLoader viewWithIdentifier: dialogId inView: box];
              if (![dv isKindOfClass: [TRDialog class]]) TRDie(1, @"no <dialog id=\"%@\"> in %@", dialogId, file ?: screen);
              TRDialog *dlg = (TRDialog *)dv;
              NSSize ns = [dlg naturalSize];
              TRBoxView *content = [dlg contentBox];
              [content removeFromSuperview];
              TRBoxView *stage = [TRBoxView boxWithStyle: @"flex-direction: column; align-items: center; justify-content: center; "
                                                          @"padding: 32px 16px; background-color: rgba(0, 0, 0, 0.3)"];
              [stage addSubview: content style: [NSString stringWithFormat: @"width: %gpx; max-width: 100%%; flex-shrink: 0", ceil(ns.width)]];
              box = stage;
            }

          double H = height;
          if (isnan(H))
            {
              /* Content height at this width. */
              [box.node layoutWithAvailableSize: TRSizeMake(W, NAN)];
              H = ceil(box.node.layoutFrame.height);
            }
#ifdef GNUSTEP
          NSWindow *win = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, W, H)
                                                      styleMask: NSBorderlessWindowMask
                                                        backing: NSBackingStoreBuffered
                                                          defer: NO];
          [win setReleasedWhenClosed: NO];
          [win setContentView: box];
#endif
#ifndef GNUSTEP
          if (appearance)
            {
              NSAppearance *ap = [NSAppearance appearanceNamed:
                [appearance isEqualToString: @"dark"] ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
              [box setAppearance: ap];   /* dynamic colours in the dump resolve under it */
            }
#endif
          [box setFrame: NSMakeRect(0, 0, W, H)];
          [box layoutTrellis];
          CGFloat stripH = 0, stripW = 0;
#ifdef GNUSTEP
          /* Windows caps a window near the screen size: capture a bigger
             render in tiles (TRStitchedBitmap). TRELLIS_RENDER_STRIP=N
             forces N-tall strips and TRELLIS_RENDER_TILE_W=N N-wide tiles,
             to test that path where windows aren't capped. */
          {
            /* The window's frame says what was asked for, not what Windows
               granted (a window never ordered on screen isn't read back), so
               go by the screen: anything bigger than it, less a margin for
               the window's metrics, is captured in tiles. */
            NSRect screen = [[NSScreen mainScreen] frame];
            CGFloat winH = NSHeight([[win contentView] frame]), winW = NSWidth([[win contentView] frame]);
            CGFloat limitH = winH, limitW = winW;
            if (NSHeight(screen) > 100) limitH = MIN(limitH, NSHeight(screen) - 40);
            if (NSWidth(screen) > 100) limitW = MIN(limitW, NSWidth(screen) - 20);
            NSDictionary *env = [[NSProcessInfo processInfo] environment];
            double forceH = [env[@"TRELLIS_RENDER_STRIP"] doubleValue], forceW = [env[@"TRELLIS_RENDER_TILE_W"] doubleValue];
            if (forceH > 0) stripH = MIN(forceH, H);
            else if (limitH + 0.5 < H) stripH = floor(limitH);
            if (forceW > 0) stripW = MIN(forceW, W);
            else if (limitW + 0.5 < W) stripW = floor(limitW);
            if (png && ((stripH > 0 && stripH < H && forceH <= 0) || (stripW > 0 && stripW < W && forceW <= 0)))
              fprintf(stderr, "trellis-render: a %gx%g render is bigger than the screen allows a window (%gx%g): "
                      "capturing it in tiles\n", W, H, stripW > 0 ? stripW : W, stripH > 0 ? stripH : H);
            if (stripH >= H) stripH = 0;
            if (stripW >= W) stripW = 0;
          }
#endif

          NSDictionary *tree = TRFrameTreeForView(box);
          NSArray *lint = TRLintFrameTree(tree, W, H);
          for (NSDictionary *f in lint)
            {
              if ([f[@"severity"] isEqualToString: @"error"]) lintErrors++;
              if (printLint)
                printf("%s %s [%s] %s\n", [suffix ?: @"" UTF8String], [f[@"severity"] UTF8String],
                       [f[@"rule"] UTF8String], [f[@"message"] UTF8String]);
            }
          /* Which pack drew each role on the screen: a pack test reports
             the roles that fell through to the fallback. */
          NSMutableDictionary *rolePacks = [NSMutableDictionary dictionary];
          NSMutableSet *rolesInherited = [NSMutableSet set];   /* on the fallback by the pack's choice */
          {
            extern NSString *TRRoleNameOfView(NSView *v);
            NSMutableArray *stack = [NSMutableArray arrayWithObject: box];
            while ([stack count])
              {
                NSView *v = [stack lastObject];
                [stack removeLastObject];
                NSString *role = TRRoleNameOfView(v);
                if ([role length] && rolePacks[role] == nil)
                  {
                    TRRolePack *rp = [TRRolePack packForRole: role];
                    rolePacks[role] = rp == nil ? @"none"
                                    : rp == [TRRolePack fallbackPack] ? @"fallback" : ([rp name] ?: @"?");
                    if ([TRRolePack isRoleInheritedForActiveTheme: role]) [rolesInherited addObject: role];
                  }
                [stack addObjectsFromArray: [v subviews]];
              }
          }
          if (json)
            {
              NSMutableDictionary *doc = [@{
                @"trellis": @"0.1", @"source": file ?: [NSString stringWithFormat: @"sample:%@", screen],
                @"theme": theme ?: @"default",
                @"viewport": @{@"width": @(W), @"height": @(H), @"scale": @1},
                @"root": tree, @"lint": lint } mutableCopy];
              doc[@"rolePacks"] = rolePacks;
              doc[@"rolesInherited"] = [[rolesInherited allObjects] sortedArrayUsingSelector: @selector(compare:)];
              doc[@"activeTheme"] = [TRRolePack activeThemeName];
              if ([TRRolePack packLoadError]) doc[@"packError"] = [TRRolePack packLoadError];
              NSData *data = [NSJSONSerialization dataWithJSONObject: doc
                                                             options: NSJSONWritingPrettyPrinted error: NULL];
              if (![data writeToFile: TRWithSuffix(json, suffix) atomically: YES])
                TRDie(1, @"cannot write %@", TRWithSuffix(json, suffix));
            }
          if (png)
            {
              NSData *data = TRRenderPNG(box, outlines, stripW, stripH);
              if (data == nil || ![data writeToFile: TRWithSuffix(png, suffix) atomically: YES])
                TRDie(1, @"cannot write %@", TRWithSuffix(png, suffix));
            }
          printf("%s: %gx%g, %lu lint finding(s)\n", [screen UTF8String], W, H,
                 (unsigned long)[lint count]);
#ifdef GNUSTEP
          [win close];
#endif
        }
      /* A theme pack that didn't load leaves every role on the fallback:
         a test of that pack must not pass. */
      NSString *packErr = [TRRolePack packLoadError];
      if (packErr)
        {
          fprintf(stderr, "trellis-render: %s\n", [packErr UTF8String]);
          return 3;
        }
      return lintErrors ? 1 : 0;
    }
}
