/* An icon name the theme lacks is looked up once, not on every build and
   resize (mail-client's stress test under Cromatica: GNUstep doesn't
   remember a miss, so each +[NSImage imageNamed:] miss searched the disk,
   about 12 ms, twice for a plain name; 5.8 of 18.3 s of stalls). Counts
   +imageNamed: calls through a test-only swizzle. A name the app
   names later (-setName:) is found.
   Prints ICONMISS OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRIcon.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static NSCountedSet *gAsked;
static IMP gOrig;
static id CountingImageNamed(id self, SEL _cmd, NSString *name)
{
  if (name) [gAsked addObject: name];
  return ((id (*)(id, SEL, NSString *))gOrig)(self, _cmd, name);
}

static NSUInteger Asked(NSArray *names)
{
  NSUInteger n = 0;
  for (NSString *s in names) n += [gAsked countForObject: s];
  return n;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gAsked = [NSCountedSet set];
      Method m = class_getClassMethod([NSImage class], @selector(imageNamed:));
      gOrig = method_setImplementation(m, (IMP)CountingImageNamed);

      /* A name the theme lacks, asked for three times. */
      NSArray *fam = @[ @"tr-no-such-icon", @"tr-no-such-icon-symbolic" ];
      for (int i = 0; i < 3; i++) TRIconImage(@"tr-no-such-icon", 16, NO);
      printf("     %lu lookups for a missing plain name, 3 builds\n", (unsigned long)Asked(fam));
      Expect("a missing name is looked up once (plain, then -symbolic), not per build", Asked(fam) <= 2);

      /* Trellis's own kinds: the theme's symbolic name is looked up once
         too when the theme lacks it (then the vector icon is drawn). */
      NSString *sym = TRIconSymbolicName(@"back");
      BOOL themeHas = sym && [NSImage imageNamed: sym] != nil;
      [gAsked removeAllObjects];
      NSImage *a = TRIconImage(@"back", 16, NO), *b = TRIconImage(@"back", 24, NO), *c = TRIconImage(@"back", 16, NO);
      printf("     theme has %s: %s; %lu lookups in 3 builds\n", [sym UTF8String], themeHas ? "yes" : "no",
             (unsigned long)Asked(@[ sym ?: @"" ]));
      Expect("a kind still draws (the vector icon or the theme's)", a && b && c);
      Expect("...and a kind the theme lacks is looked up once", themeHas || Asked(@[ sym ?: @"" ]) <= 1);

      /* A name found by its -symbolic form: the plain miss isn't asked
         again when the image is made. */
      NSImage *reg = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
      [reg setName: @"tr-found-symbolic"];
      [gAsked removeAllObjects];
      for (int i = 0; i < 3; i++) TRIconImage(@"tr-found", 16, NO);
      printf("     %lu lookups of the missing plain name tr-found in 3 builds\n", (unsigned long)[gAsked countForObject: @"tr-found"]);
      Expect("the plain miss behind a -symbolic hit is asked once", [gAsked countForObject: @"tr-found"] <= 1);
      Expect("...and the image is found each time", TRIconImage(@"tr-found", 16, NO) != nil);

      /* An image the app registers after a miss: naming it is enough. */
      Expect("a name not yet registered: nil", TRIconImage(@"tr-late-icon", 16, NO) == nil);
      NSImage *late = [[NSImage alloc] initWithSize: NSMakeSize(16, 16)];
      [late setName: @"tr-late-icon"];
      Expect("an image named after a miss is found (-setName: forgets the misses)",
             TRIconImage(@"tr-late-icon", 16, NO) != nil);
      [gAsked removeAllObjects];
      TRIconImage(@"tr-no-such-icon", 16, NO);
      TRIconForgetMissingNames();
      TRIconImage(@"tr-no-such-icon", 16, NO);
      Expect("TRIconForgetMissingNames() asks again", Asked(fam) >= 3);

      printf(gFail ? "ICONMISS FAIL\n" : "ICONMISS OK\n");
    }
  return gFail ? 1 : 0;
}
