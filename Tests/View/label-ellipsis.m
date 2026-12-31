/* A single-line label narrower than its text ends with an ellipsis
   (password-manager: wraps="no" labels in a row with flex: 1 and
   min-width: 0 were cut mid-letter on libs-gui 0.32, whose typesetter
   lays truncating lines out as clipped). Trellis puts the ellipsis in
   itself, so this holds on any libs-gui: the text drawn ends with
   U+2026 and fits; a label with room keeps all its text, also after
   widening again; spaces before the ellipsis are dropped; a wrapping
   label is left alone. GNUstep only (Cocoa truncates itself). Prints
   LABELELL OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface NSCell (TRDrawn)
- (NSString *)trellisDrawnString;
@end

static NSString *Drawn(NSTextField *f)
{
  [f display];
  NSCell *c = [f cell];
  return [c respondsToSelector: @selector(trellisDrawnString)] ? [c trellisDrawnString] : nil;
}

static CGFloat WidthOf(NSString *s, NSTextField *f)
{
  return [s sizeWithAttributes: @{ NSFontAttributeName: [f font] }].width;
}

int main(void)
{
#ifndef GNUSTEP
  printf("LABELELL SKIP (GNUstep only)\n");
  return 0;
#else
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      NSString *m =
        @"<column style=\"padding: 8px; gap: 6px; align-items: stretch\">"
        @"<row style=\"gap: 6px\"><label id=\"flex\" no-outlet=\"yes\" wraps=\"no\" style=\"flex: 1; min-width: 0\">"
        @"Flex label with a long line of text in it</label><button>Copy</button></row>"
        @"<row style=\"gap: 6px\"><column style=\"flex: 1; min-width: 0\"><label id=\"sub\" no-outlet=\"yes\" wraps=\"no\">"
        @"user@example.com and more text here</label></column><button>Go</button></row>"
        @"<label id=\"space\" no-outlet=\"yes\" wraps=\"no\">Wwwwwwwwwwwwwww Wwwwwwwwwwwwwwwwwww</label>"
        @"<label id=\"short\" no-outlet=\"yes\" wraps=\"no\">Fits</label>"
        @"<label id=\"wrap\" no-outlet=\"yes\" wraps=\"yes\">A wrapping label with a long line of text in it</label>"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: m name: @"le.trellis" error: &err];
      TRBoxView *root = doc ? [TRLoader loadDocument: doc owner: nil options: nil error: &err] : nil;
      if (!root) { printf("     load: %s\nLABELELL FAIL\n", [[err localizedDescription] UTF8String]); return 1; }
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 180, 200) styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [root setFrame: NSMakeRect(0, 0, 180, 200)];
      [root layoutTrellis];
      [w orderFront: nil];
      [root display];

      for (NSString *i in @[@"flex", @"sub"])
        {
          NSTextField *f = (NSTextField *)[TRLoader viewWithIdentifier: i inView: root];
          NSString *d = Drawn(f);
          printf("     %s (%.0f wide): \"%s\"\n", [i UTF8String], NSWidth([f frame]), d ? [d UTF8String] : "(none)");
          Expect([[NSString stringWithFormat: @"%@: cut text ends with an ellipsis", i] UTF8String],
                 [d hasSuffix: @"…"] && [d length] > 2);
          Expect([[NSString stringWithFormat: @"%@: ... and fits the label", i] UTF8String],
                 d && WidthOf(d, f) <= NSWidth([f frame]) + 1);
          Expect([[NSString stringWithFormat: @"%@: ... keeps the text's start", i] UTF8String],
                 d && [[f stringValue] hasPrefix: [d substringToIndex: [d length] - 1]]);
        }

      NSTextField *sp = (NSTextField *)[TRLoader viewWithIdentifier: @"space" inView: root];
      NSString *ds = Drawn(sp);
      printf("     space: \"%s\"\n", ds ? [ds UTF8String] : "(none)");
      Expect("no space before the ellipsis", [ds hasSuffix: @"…"] && ![ds hasSuffix: @" …"]);

      NSTextField *sh = (NSTextField *)[TRLoader viewWithIdentifier: @"short" inView: root];
      Expect("a label with room keeps its text", [Drawn(sh) isEqualToString: @"Fits"]);

      NSTextField *wr = (NSTextField *)[TRLoader viewWithIdentifier: @"wrap" inView: root];
      NSString *dw = Drawn(wr);
      Expect("a wrapping label is not cut", dw == nil || [dw isEqualToString: [wr stringValue]]);

      /* Widen: the whole text comes back. */
      [w setContentSize: NSMakeSize(600, 200)];
      [root setFrame: NSMakeRect(0, 0, 600, 200)];
      [root layoutTrellis];
      NSTextField *fl = (NSTextField *)[TRLoader viewWithIdentifier: @"flex" inView: root];
      NSString *dwide = Drawn(fl);
      printf("     flex widened (%.0f wide): \"%s\"\n", NSWidth([fl frame]), dwide ? [dwide UTF8String] : "(none)");
      Expect("widened: the whole text again", [dwide isEqualToString: [fl stringValue]]);

      /* Set to nothing, a label lets go of the text it drew. */
      for (int how = 0; how < 3; how++)
        {
          __weak NSString *drawn = nil;
          BOOL drew = NO;
          @autoreleasepool
            {
              NSString *t = [[NSMutableString stringWithFormat: @"Short text number %d", how] copy];
              drawn = t;
              [sh setStringValue: t];
              [root layoutTrellis];
              [root display];
              drew = [Drawn(sh) isEqualToString: t];
              t = nil;
            }
          @autoreleasepool
            {
              if (how == 0) [sh setStringValue: @""];
              else if (how == 1) [sh setObjectValue: nil];
              else [sh setAttributedStringValue: [[NSAttributedString alloc] initWithString: @""]];
              [root layoutTrellis];
            }
          Ivar iv = class_getInstanceVariable([[sh cell] class], "_trStorage");
          NSTextStorage *kept = iv ? object_getIvar([sh cell], iv) : nil;
          printf("     emptied %d: drew %d, string kept %d, %lu characters laid out\n", how, drew, drawn != nil, (unsigned long)[kept length]);
          Expect("a label set to nothing keeps none of its last text", drew && iv != NULL && drawn == nil && [kept length] == 0);
        }

      /* ...also in a dialog that's closed when it's emptied, which is never
         drawn or laid out again; and so does a password field in one. */
      for (int secure = 0; secure < 2; secure++)
        {
          TRBoxView *doc = [TRLoader loadDocument: [TRMarkupDocument documentWithString: secure
            ? @"<column><dialog id=\"dl\" title=\"T\"><field id=\"v\" secure=\"yes\"/><button kind=\"primary\">Done</button></dialog></column>"
            : @"<column><dialog id=\"dl\" title=\"T\"><label id=\"v\">x</label><button kind=\"primary\">Done</button></dialog></column>"
            name: @"closed" error: NULL] owner: nil error: NULL];
          TRDialog *dl = (TRDialog *)[TRLoader viewWithIdentifier: @"dl" inView: doc];
          while (dl != nil && ![dl isKindOfClass: [TRDialog class]]) dl = (TRDialog *)[dl superview];
          NSTextField *v = (NSTextField *)[TRLoader viewWithIdentifier: @"v" inView: doc];
          __weak NSString *drawn = nil;
          @autoreleasepool
            {
              NSString *t = [[NSMutableString stringWithFormat: @"Sample text in dialog %d", secure] copy];
              drawn = t;
              [v setStringValue: t];
              t = nil;
              [dl beginForWindow: w completion: ^(NSButton *b) { (void)b; [v setStringValue: @""]; }];
              [[v window] display];
            }
          BOOL shown = drawn != nil && [[v window] isVisible];
          @autoreleasepool { [dl end]; }
          printf("     closed dialog: shown %d, visible after %d, text kept %d\n", shown, [[v window] isVisible], drawn != nil);
          Expect(secure ? "a password field emptied in a closed dialog: its text is gone at once"
                        : "a label emptied in a closed dialog: its text is gone at once",
                 shown && ![[v window] isVisible] && [[v stringValue] length] == 0 && drawn == nil);
        }

      [w orderOut: nil];
      printf(gFail ? "LABELELL FAIL\n" : "LABELELL OK\n");
      return gFail ? 1 : 0;
    }
#endif
}
