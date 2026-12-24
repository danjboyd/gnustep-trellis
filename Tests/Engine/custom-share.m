/* An element that declares no custom properties shares its parent's
   (cromatic-theme: validating a pack with 122 tokens copied the whole
   variable dictionary for every element, about 8 ms of its 16 ms parse).
   Values are unchanged: an element that declares one gets its own
   dictionary, its children see it, and its siblings don't. Prints
   CUSTOMSHARE OK. */
#import <Foundation/Foundation.h>
#import "TrellisEngine.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  if (!ok) gFail++;
}

int main(void)
{
  @autoreleasepool
    {
      NSString *src = @"<column id=\"top\" style=\"--tr-x: 1px\">"
                      @"<row id=\"plain\"><label id=\"leaf\">a</label></row>"
                      @"<row id=\"own\" style=\"--tr-y: 2px\"><label id=\"inner\">b</label></row>"
                      @"</column>";
      NSError *e = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"cs.trellis" error: &e];
      if (d == nil) { printf("FAIL parse: %s\nCUSTOMSHARE FAIL\n", [[e localizedDescription] UTF8String]); return 1; }
      TRMarkupElement *top = d.root, *plain = top.children[0], *leaf = plain.children[0];
      TRMarkupElement *own = top.children[1], *inner = own.children[0];
      NSDictionary *vt = [d customPropertiesForElement: top], *vp = [d customPropertiesForElement: plain];
      NSDictionary *vl = [d customPropertiesForElement: leaf], *vo = [d customPropertiesForElement: own];
      NSDictionary *vi = [d customPropertiesForElement: inner];
      Expect("an element with no custom properties shares its parent's dictionary", vp == vt && vl == vt);
      Expect("...and sees the parent's values", [vl[@"--tr-x"] isEqual: @"1px"]);
      Expect("one that declares one has its own, with both values", vo != vt && [vo[@"--tr-y"] isEqual: @"2px"] && [vo[@"--tr-x"] isEqual: @"1px"]);
      Expect("...its children share it", vi == vo);
      Expect("...and its siblings don't see its value", vp[@"--tr-y"] == nil);
      Expect("the built-in tokens are still there", vl[@"--tr-accent"] != nil);
      printf(gFail ? "CUSTOMSHARE FAIL\n" : "CUSTOMSHARE OK\n");
    }
  return gFail ? 1 : 0;
}
