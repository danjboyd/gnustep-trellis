/* The fallback role pack builds without recursing when one of its
   components uses a kind (a <button kind="flat">): building it compiles
   its components, and a kind asks for the active packs, which include the
   fallback pack still being built. Before 0.14.1 that recursed until the
   stack ran out (SIGILL on the first load; aimanager-chat). A fresh
   process: the fallback source is replaced before anything loads, with
   kind="flat" on the disclosure toggle; then a document loads. Prints
   FALLBACKRECURSION OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

extern NSString *TRFallbackRolesSource(void);
extern void TRSetFallbackRolesSourceForTesting(NSString *source);

int main(void)
{
  int fail = 0;
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src = TRFallbackRolesSource();
      NSString *marker = @"<button id=\"tr-fold-toggle\" class=\"tr-disclosure-toggle\"";
      if ([src rangeOfString: marker].location == NSNotFound)
        {
          printf("SETUP FAIL the disclosure toggle isn't in the fallback source\nFALLBACKRECURSION FAIL\n");
          return 1;
        }
      TRSetFallbackRolesSourceForTesting([src stringByReplacingOccurrencesOfString: marker
                                                                         withString: [marker stringByAppendingString: @" kind=\"flat\""]]);
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column><label>hi</label><disclosure title=\"More\"/></column>"
                                                            name: @"fr.trellis" error: &err];
      TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
      printf("%s a document loads with a kind inside the fallback pack (no recursion)\n", b ? "ok  " : "FAIL");
      if (b == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); fail++; }
      TRRolePack *fb = [TRRolePack fallbackPack];
      printf("%s the fallback pack is built and among the active packs\n",
             (fb && [[TRRolePack packsForTheme: @"GNUstep"] containsObject: fb]) ? "ok  " : "FAIL");
      if (!(fb && [[TRRolePack packsForTheme: @"GNUstep"] containsObject: fb])) fail++;
    }
  printf("%s\n", fail ? "FALLBACKRECURSION FAIL" : "FALLBACKRECURSION OK");
  return fail ? 1 : 0;
}
