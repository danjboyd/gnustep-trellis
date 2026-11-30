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
#import "TRBoxView.h"
#import "TRViewMeasure.h"
#import "TRLint.h"
#import "TRLoader.h"
#import "TRVirtualBox.h"
#import "TRSplitView.h"
#import "TRAppKitCompat.h"
#import "TRIsolation.h"
#ifdef GNUSTEP
#ifdef _WIN32
/* Declared here: <sddl.h> pulls in headers that need Windows' `interface`
   macro, which gnustep-base undefines so that @interface works. */
BOOL WINAPI ConvertSidToStringSidW(PSID sid, LPWSTR *stringSid);

/* The real profile folder of the user this process runs as, from the
   registry's ProfileList entry for its SID. Not from USERPROFILE, HOMEDRIVE
   or HOMEPATH: run-headless.sh points those at the private home (older
   gnustep-base takes the home from them and ignores GNUSTEP_HOME), and the
   shell's profile-folder lookup expands %USERPROFILE% from the environment
   too. nil if any step fails. */
static NSString *TRWindowsProfileFolder(void)
{
  NSString *r = nil;
  HANDLE tok = NULL;
  if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &tok)) return nil;
  DWORD n = 0;
  GetTokenInformation(tok, TokenUser, NULL, 0, &n);
  TOKEN_USER *tu = n ? (TOKEN_USER *)malloc(n) : NULL;
  LPWSTR sid = NULL;
  if (tu && GetTokenInformation(tok, TokenUser, tu, n, &n) && ConvertSidToStringSidW(tu->User.Sid, &sid))
    {
      static const WCHAR base[] = L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\ProfileList\\";
      WCHAR key[512], val[32768];
      DWORD size = sizeof val;
      if (wcslen(base) + wcslen(sid) < sizeof key / sizeof key[0])
        {
          wcscpy(key, base);
          wcscat(key, sid);
          if (RegGetValueW(HKEY_LOCAL_MACHINE, key, L"ProfileImagePath", RRF_RT_REG_SZ,   /* REG_EXPAND_SZ comes back expanded */
                           NULL, val, &size) == ERROR_SUCCESS && wcslen(val) > 0)
            r = [NSString stringWithCharacters: (const unichar *)val length: wcslen(val)];
        }
      LocalFree(sid);
    }
  free(tu);
  CloseHandle(tok);
  return r;
}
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
  /* Windows: the profile folder registered for this user's SID, not the
     environment's (see TRWindowsProfileFolder). */
  NSString *realHome = TRWindowsProfileFolder();
  if (realHome == nil) TRDie(3, @"can't find the real profile folder in the registry; refusing to run");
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
  if (why) TRDie(3, @"%@; refusing to run (use scripts/run-headless.sh). Real home %@, GNUSTEP_HOME %@, home %@",
                 why, realHome, [gh length] ? gh : @"unset", home);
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

/* ---- Frame dump ---- */

/* A colour as #rrggbb[aa], resolved now (dynamic colours under the current
   appearance and theme). */
#ifndef GNUSTEP
static NSAppearance *gAppearance;   /* --appearance on Cocoa */
#endif

static NSString *TRHexOfColor(NSColor *c)
{
  if (c == nil) return nil;
#ifdef GNUSTEP
  NSColor *rgb = [c colorUsingColorSpaceName: NSCalibratedRGBColorSpace];
  if (rgb == nil) rgb = [c colorUsingColorSpaceName: NSDeviceRGBColorSpace];
#else
  /* sRGB, resolved under the rendered appearance (dynamic colours). */
  __block NSColor *rgb = nil;
  void (^resolve)(void) = ^{ rgb = [c colorUsingColorSpace: [NSColorSpace sRGBColorSpace]]; };
  if (gAppearance) [gAppearance performAsCurrentDrawingAppearance: resolve];
  else resolve();
#endif
  if (rgb == nil) return nil;
  int r = (int)lround([rgb redComponent] * 255), g = (int)lround([rgb greenComponent] * 255);
  int b = (int)lround([rgb blueComponent] * 255), a = (int)lround([rgb alphaComponent] * 255);
  return a == 255 ? [NSString stringWithFormat: @"#%02x%02x%02x", r, g, b]
                  : [NSString stringWithFormat: @"#%02x%02x%02x%02x", r, g, b, a];
}

/* Controls a pointer or finger acts on (for the touch-target lint). */
static BOOL TRIsInteractive(NSView *v)
{
  if ([v isHidden]) return NO;
  if ([v isKindOfClass: [NSTextField class]]) return [(NSTextField *)v isEditable];
  if ([v isKindOfClass: [NSButton class]] || [v isKindOfClass: [NSSlider class]]
      || [v isKindOfClass: [NSStepper class]] || [v isKindOfClass: [NSSegmentedControl class]]
      || [v isKindOfClass: [NSColorWell class]])
    return [(NSControl *)v isEnabled];
  return NO;
}

static NSDictionary *TRDumpView(NSView *v, TRNode *node)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  NSString *ident = [v respondsToSelector: @selector(identifier)] ? [(id)v identifier] : nil;
  if ([ident length]) d[@"id"] = ident;
  d[@"class"] = NSStringFromClass([v class]);
  if (TRIsInteractive(v)) d[@"interactive"] = @YES;
  NSRect f = [v frame];
  d[@"x"] = @(f.origin.x);
  d[@"y"] = @(f.origin.y);
  d[@"width"] = @(f.size.width);
  d[@"height"] = @(f.size.height);
  /* Hidden by the view, or by its node (hidden, display: none) even when
     it hasn't been laid out yet, as inside a parked split pane. */
  if ([v isHidden] || node.hidden || node.style.display == TRDisplayNone) d[@"hidden"] = @YES;
  /* A measured leaf's first baseline, from its top edge, as the engine
     reads it for align-items: baseline (check-reference.py replays it). */
  if (node.baselineBlock != nil)
    d[@"baseline"] = @(node.baselineBlock(TRSizeMake(f.size.width, f.size.height)));
  /* What the engine's measure block returns with no constraint (max-content):
     a control that sizes itself (-trellisSizeForWidth:) can differ from its
     cell's intrinsic size. check-reference.py replays it. */
  if (node.measureBlock != nil)
    {
      TRSize ms = node.measureBlock(TRSizeMake(TRUndefined, TRUndefined),
                                    TRMeasureModeUndefined, TRMeasureModeUndefined);
      if (!isnan(ms.width) && !isnan(ms.height))
        d[@"measured"] = @{@"width": @(ceil(ms.width)), @"height": @(ceil(ms.height))};
    }
  if (node)
    {
      NSString *decl = [node.style declarationString];
      if ([decl length]) d[@"style"] = decl;
      if (node.style.position == TRPositionAbsolute) d[@"position"] = @"absolute";
      TROverflow ov = node.style.overflow;
      if (ov != TROverflowVisible)
        d[@"overflow"] = ov == TROverflowHidden ? @"hidden" : (ov == TROverflowScroll ? @"scroll" : @"auto");
      NSArray *m = node.matchedConditions;
      if ([m count]) d[@"container"] = @{@"matched": m};
      NSString *bg = node.style.otherDeclarations[@"background-color"] ?: node.style.otherDeclarations[@"background"];
      NSString *hex = bg ? TRHexOfColor(TRColorFromCSS(bg)) : nil;
      if (hex) d[@"background"] = hex;
    }
  /* Text drawn straight onto the parent's background (labels, check boxes,
     radio buttons): its resolved colour, for the contrast lint. */
  if ([v isKindOfClass: [NSTextField class]] && ![(NSTextField *)v drawsBackground]
      && ![(NSTextField *)v isBezeled])
    {
      NSString *hex = TRHexOfColor([(NSTextField *)v textColor]);
      if (hex) d[@"textColor"] = hex;
    }
  /* Editable fields: Cocoa's intrinsic width is the placeholder's, which
     the lint shouldn't hold a field to. */
  if ([v isKindOfClass: [NSTextField class]] && [(NSTextField *)v isEditable]) d[@"editable"] = @YES;
  else if ([v isKindOfClass: [NSButton class]] && ![(NSButton *)v isBordered])
    {
      /* A flat button's title colour: its attributed title's, if set. */
      NSAttributedString *t = [(NSButton *)v attributedTitle];
      NSColor *c = [t length] ? [t attribute: NSForegroundColorAttributeName atIndex: 0 effectiveRange: NULL] : nil;
      NSString *hex = TRHexOfColor(c ?: [NSColor controlTextColor]);
      if (hex) d[@"textColor"] = hex;
    }
  if ([v isKindOfClass: [NSControl class]] && [(NSControl *)v cell] != nil)
    {
      NSCell *cell = [(NSControl *)v cell];
      NSSize ic = TRCellSize(cell);
      d[@"intrinsic"] = @{@"width": @(ceil(ic.width)), @"height": @(ceil(ic.height))};
      if ([cell type] == NSTextCellType && ![v isKindOfClass: [NSButton class]]
          && ![v isKindOfClass: [NSPopUpButton class]])
        {
          NSString *text = [cell stringValue];
          if ([text length])
            {
              d[@"text"] = text;
              NSSize need;
              TRViewIsClipped(v, &need);
              d[@"needed"] = @{@"width": @(ceil(need.width)), @"height": @(ceil(need.height))};
            }
        }
      else if ([v isKindOfClass: [NSButton class]])
        d[@"title"] = [(NSButton *)v title];
    }
  if ([v isKindOfClass: [TRScrollBox class]])
    {
      TRBoxView *cb = [(TRScrollBox *)v contentBox];
      d[@"overflow"] = @"scroll";
      d[@"children"] = @[TRDumpView(cb, cb.node)];
    }
  if ([v isKindOfClass: [TRSplitView class]])
    {
      NSMutableArray *kids = [NSMutableArray array];
      for (NSView *pv in [(TRSplitView *)v panes])
        {
          NSMutableDictionary *k = [TRDumpView(pv, [pv isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)pv).node : nil) mutableCopy];
          /* A hidden pane (hidden, or display: none) is out of the split. */
          if ([(TRSplitView *)v isPaneHidden: pv]) k[@"hidden"] = @YES;
          [kids addObject: k];
        }
      d[@"split"] = [(TRSplitView *)v direction] == TRSplitDirectionRow ? @"row" : @"column";
      d[@"children"] = kids;
    }
  if ([v isKindOfClass: [TRVirtualBox class]])
    {
      /* The visible items, in the box's coordinates. */
      TRVirtualBox *vb = (TRVirtualBox *)v;
      CGFloat top = [[vb contentView] bounds].origin.y;
      NSMutableArray *kids = [NSMutableArray array];
      for (NSView *iv in [vb visibleItemViews])
        {
          NSMutableDictionary *k = [TRDumpView(iv, [iv isKindOfClass: [TRBoxView class]] ? ((TRBoxView *)iv).node : nil) mutableCopy];
          k[@"y"] = @([iv frame].origin.y - top);
          k[@"item"] = @([vb indexOfItemView: iv]);
          [kids addObject: k];
        }
      d[@"overflow"] = @"scroll";
      d[@"virtual"] = @{@"count": @(vb.virtualLayout.itemCount), @"columns": @(vb.virtualLayout.columnCount),
                        @"contentHeight": @(vb.virtualLayout.contentHeight)};
      if ([kids count]) d[@"children"] = kids;
    }
  if ([v isKindOfClass: [TRBoxView class]])
    {
      TRBoxView *box = (TRBoxView *)v;
      NSMutableArray *kids = [NSMutableArray array];
      for (TRNode *c in box.node.children)
        {
          NSView *cv = c.context;
          if (cv) [kids addObject: TRDumpView(cv, c)];
        }
      if ([kids count]) d[@"children"] = kids;
    }
  return d;
}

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

static NSData *TRRenderPNG(TRBoxView *box, BOOL outlines)
{
  NSRect b = [box bounds];
#ifdef GNUSTEP
  [box display];
#endif
  NSBitmapImageRep *rep = [box bitmapImageRepForCachingDisplayInRect: b];
  [box cacheDisplayInRect: b toBitmapImageRep: rep];
  {
    /* Where the screen paints no background, show the window background
       (as a window on screen would), drawn under what's there. */
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep: rep];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext: ctx];
    void (^fill)(void) = ^{
      [[NSColor windowBackgroundColor] set];
#ifdef GNUSTEP
      NSRectFillUsingOperation(b, NSCompositeDestinationOver);
#else
      NSRectFillUsingOperation(b, NSCompositingOperationDestinationOver);
#endif
    };
#ifndef GNUSTEP
    if (gAppearance) [gAppearance performAsCurrentDrawingAppearance: fill]; else
#endif
    fill();
    [NSGraphicsContext restoreGraphicsState];
  }
  if (outlines)
    {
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
    "                      [--png out.png] [--json out.json] [--outlines] [--lint] [--theme NAME]\n"
    "                      [--appearance light|dark] [-DefaultsKey value ...]\n"
    "screens: %s\n", [[TRSampleScreenNames() componentsJoinedByString: @", "] UTF8String]);
  exit(2);
}

int main(int argc, const char **argv)
{
  @autoreleasepool
    {
      NSString *screen = nil, *png = nil, *json = nil, *file = nil, *samplePath = nil;
      NSMutableArray *widths = [NSMutableArray array];
      double height = NAN;
      BOOL outlines = NO, printLint = NO;
      NSString *theme = nil, *appearance = nil;
      for (int i = 1; i < argc; i++)
        {
          NSString *a = [NSString stringWithUTF8String: argv[i]];
          NSString *next = (i + 1 < argc) ? [NSString stringWithUTF8String: argv[i + 1]] : nil;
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
          /* -Key value: an NSUserDefaults argument (GNUstep already put it
             in the argument domain), e.g. -GnomeThemeColorScheme force-dark. */
          else if ([a hasPrefix: @"-"] && ![a hasPrefix: @"--"] && next) i++;
          else if ([[a pathExtension] isEqualToString: @"trellis"] && file == nil) file = a;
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
              [box setAppearance: ap];
              gAppearance = ap;   /* dynamic colours in the dump resolve under it */
            }
#endif
          [box setFrame: NSMakeRect(0, 0, W, H)];
          [box layoutTrellis];

          NSMutableDictionary *tree = [TRDumpView(box, box.node) mutableCopy];
          NSString *winBg = TRHexOfColor([NSColor windowBackgroundColor]);   /* resolved under the appearance */
          if (winBg) tree[@"windowBackground"] = winBg;
          NSArray *lint = TRLintFrameTree(tree, W, H);
          for (NSDictionary *f in lint)
            {
              if ([f[@"severity"] isEqualToString: @"error"]) lintErrors++;
              if (printLint)
                printf("%s %s [%s] %s\n", [suffix ?: @"" UTF8String], [f[@"severity"] UTF8String],
                       [f[@"rule"] UTF8String], [f[@"message"] UTF8String]);
            }
          if (json)
            {
              NSDictionary *doc = @{
                @"trellis": @"0.1", @"source": file ?: [NSString stringWithFormat: @"sample:%@", screen],
                @"theme": theme ?: @"default",
                @"viewport": @{@"width": @(W), @"height": @(H), @"scale": @1},
                @"root": tree, @"lint": lint };
              NSData *data = [NSJSONSerialization dataWithJSONObject: doc
                                                             options: NSJSONWritingPrettyPrinted error: NULL];
              if (![data writeToFile: TRWithSuffix(json, suffix) atomically: YES])
                TRDie(1, @"cannot write %@", TRWithSuffix(json, suffix));
            }
          if (png)
            {
              NSData *data = TRRenderPNG(box, outlines);
              if (data == nil || ![data writeToFile: TRWithSuffix(png, suffix) atomically: YES])
                TRDie(1, @"cannot write %@", TRWithSuffix(png, suffix));
            }
          printf("%s: %gx%g, %lu lint finding(s)\n", [screen UTF8String], W, H,
                 (unsigned long)[lint count]);
#ifdef GNUSTEP
          [win close];
#endif
        }
      return lintErrors ? 1 : 0;
    }
}
