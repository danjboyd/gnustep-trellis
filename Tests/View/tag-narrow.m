/* A <tag> narrower than its text ends its text with an ellipsis (Mail:
   tags as all-day ribbons in narrow timeline columns cut the text
   mid-letter). Expected: the tag fits its column, its label fits inside
   the tag's padding, the label truncates at the tail, and a tag with
   room keeps its natural width. Prints TAGNARROW OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static TRBoxView *Load(NSString *s, CGFloat w)
{
  NSError *e = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: s name: @"tn.trellis" error: &e];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &e] : nil;
  if (b == nil) { printf("     load: %s\n", [[e localizedDescription] UTF8String]); return nil; }
  [b setFrame: NSMakeRect(0, 0, w, 200)];
  [b layoutTrellis];
  return b;
}

/* The built-in packs define the tag component and its CSS again, so each
   is checked (volatile argument domain: no defaults file written). */
static void PinRolePack(NSString *value)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  NSMutableDictionary *vol = [[ud volatileDomainForName: NSArgumentDomain] mutableCopy] ?: [NSMutableDictionary dictionary];
  if (value) vol[@"TrellisRolePack"] = value; else [vol removeObjectForKey: @"TrellisRolePack"];
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}

static NSRect InRoot(NSView *v, NSView *root) { return [v convertRect: [v bounds] toView: root]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      for (NSString *pack in @[ @"", @"NeXT", @"macOS" ])
      for (NSString *wrap in @[ @"column", @"row" ])
        {
          PinRolePack([pack length] ? pack : nil);
          NSString *src = [NSString stringWithFormat:
            @"<column style=\"padding: 0\"><%@ id=\"col\" style=\"width: 60px\"><tag id=\"t\" kind=\"accent\" text=\"Quarterly planning offsite\"/></%@></column>", wrap, wrap];
          TRBoxView *b = Load(src, 300);
          if (!b) { gFail++; continue; }
          NSView *col = [TRLoader viewWithIdentifier: @"col" inView: b];
          NSView *tag = [TRLoader viewWithIdentifier: @"t" inView: b];
          NSTextField *label = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-tag-text" inView: tag];
          NSRect cr = InRoot(col, b), tr = InRoot(tag, b), lr = InRoot(label, b);
          printf("     [%s %s] column %s, tag %s, label %s\n", [pack UTF8String], [wrap UTF8String], [NSStringFromRect(cr) UTF8String],
                 [NSStringFromRect(tr) UTF8String], [NSStringFromRect(lr) UTF8String]);
          char what[160];
          snprintf(what, sizeof what, "[%s pack, in a %s] the tag fits its 60px column", [pack length] ? [pack UTF8String] : "fallback", [wrap UTF8String]);
          Expect(what, NSMaxX(tr) <= NSMaxX(cr) + 0.5);
          snprintf(what, sizeof what, "[%s pack, in a %s] its label fits inside the tag", [pack length] ? [pack UTF8String] : "fallback", [wrap UTF8String]);
          Expect(what, NSMaxX(lr) <= NSMaxX(tr) + 0.5 && NSMinX(lr) >= NSMinX(tr) - 0.5);
          snprintf(what, sizeof what, "[%s pack, in a %s] the label ends with an ellipsis (truncates at the tail)", [pack length] ? [pack UTF8String] : "fallback", [wrap UTF8String]);
          Expect(what, [[label cell] lineBreakMode] == NSLineBreakByTruncatingTail && ![[label cell] wraps]);
        }
      PinRolePack(nil);
      TRBoxView *b = Load(@"<column><tag id=\"t\" text=\"Done\"/></column>", 300);
      NSView *tag = [TRLoader viewWithIdentifier: @"t" inView: b];
      NSTextField *label = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-tag-text" inView: tag];
      Expect("a tag with room keeps its label's natural width",
             fabs(NSWidth([label frame]) - [[label cell] cellSize].width) < 1.0 + TestPixel());
      printf(gFail ? "TAGNARROW FAIL\n" : "TAGNARROW OK\n");
    }
  return gFail ? 1 : 0;
}
