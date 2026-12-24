/* The fallback role pack's source is parsed once at launch (mail-client:
   about 20 ms parsing the same pack again). The roles' props schema and
   the fallback pack both read it; they now share one parsed document, and
   the pack still has its components and kinds. Counted by swizzling
   +[TRMarkupDocument documentWithString:name:error:]. Prints ROLESPARSE OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRRoles.h"
#import "TRMarkup.h"
#import "TRElementSchema.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static IMP gParse;
static int gFallbackParses;
static id CountParse(id self, SEL _cmd, NSString *src, NSString *name, NSError **e)
{
  if ([src isEqualToString: TRFallbackRolesSource()]) gFallbackParses++;
  return ((id (*)(id, SEL, NSString *, NSString *, NSError **))gParse)(self, _cmd, src, name, e);
}

int main(void)
{
  @autoreleasepool
    {
      Method m = class_getClassMethod([TRMarkupDocument class], @selector(documentWithString:name:error:));
      gParse = method_setImplementation(m, (IMP)CountParse);
      [NSApplication sharedApplication];
      TRElementSchema *schema = TRRolePropsSchema();
      TRRolePack *pack = [TRRolePack fallbackPack];
      Expect("the props schema and the fallback pack load", schema != nil && pack != nil);
      Expect("...from one parse of the fallback source", gFallbackParses == 1);
      Expect("...and the pack keeps its kinds (label title)", [pack declarationsForElement: @"label" kind: @"title"] != nil);
      printf(gFail ? "ROLESPARSE FAIL\n" : "ROLESPARSE OK\n");
    }
  return gFail ? 1 : 0;
}
