/* Keyboard focus on every kind of control (headless): a key window holding
   one of each built-in control, each given the keyboard in turn and drawn,
   with the focus ring following. Nothing may crash or raise: the ring's
   check-box measurement crashed in XFlush on gnustep-back 0.32.0
   (cardtable), and only a run on that version shows it. Prints
   FOCUSALL OK with the number of views focused. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)isKeyWindow { return YES; }
@end

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

static void Collect(NSView *v, NSMutableArray *out)
{
  for (NSView *s in [v subviews])
    {
      if ([s acceptsFirstResponder] && ![s isHidden]) [out addObject: s];
      Collect(s, out);
    }
}

int main(void)
{
  @autoreleasepool
    {
#ifdef GNUSTEP
      [NSApplication sharedApplication];
#endif
      NSString *src =
        @"<column style=\"padding: 12px; gap: 6px\">\n"
        @"  <row style=\"gap: 6px\"><button>Plain</button><button kind=\"flat\">Flat</button>"
        @"<button kind=\"pill\" checked=\"no\">Pill</button><button kind=\"toolbar\">Tool</button></row>\n"
        @"  <row style=\"gap: 6px\"><checkbox>Check</checkbox><checkbox state=\"on\">Checked</checkbox>"
        @"<radio>Radio</radio><switch/></row>\n"
        @"  <row style=\"gap: 6px\"><field placeholder=\"Field\"/><popup items=\"One, Two\"/>"
        @"<slider min=\"0\" max=\"10\"/></row>\n"
        @"  <segmented><item>Alpha</item><item>Beta</item></segmented>\n"
        @"  <tokens/>\n"
        @"  <scroll style=\"height: 60px\"><textarea rows=\"2\"/></scroll>\n"
        @"  <rich-text>Selectable text</rich-text>\n"
        @"</column>\n";
      NSError *err = nil;
      TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"every.trellis" error: &err]
                                         owner: nil options: nil error: &err];
      if (root == nil) { printf("load failed: %s\n", [[err localizedDescription] UTF8String]); return 2; }
      KeyWindow *w = [[KeyWindow alloc] initWithContentRect: NSMakeRect(0, 0, 520, 400) styleMask: NSWindowStyleMaskBorderless
                                                    backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      [w makeKeyAndOrderFront: nil];
      [root layoutTrellis];
      [root display];
      NSMutableArray *views = [NSMutableArray array];
      Collect(root, views);
      int focused = 0, kinds = 0;
      NSMutableSet *classes = [NSMutableSet set];
      BOOL raised = NO;
      for (NSView *v in views)
        {
          NS_DURING
            {
              if ([w makeFirstResponder: v])
                {
                  focused++;
                  [classes addObject: NSStringFromClass([v class])];
                }
              /* What the event loop does after each event: the window's
                 update, which moves the focus ring. */
              [w update];
              [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
              [w display];
            }
          NS_HANDLER
            {
              printf("raised focusing %s: %s\n", [NSStringFromClass([v class]) UTF8String], [[localException reason] UTF8String]);
              raised = YES;
            }
          NS_ENDHANDLER
        }
      kinds = (int)[classes count];
      printf("focused %d views of %d classes\n", focused, kinds);
      Expect("every control takes the keyboard and draws, with nothing raised", !raised);
      Expect("...check boxes, radio buttons, buttons, fields and the rest (at least 8 classes)", kinds >= 8);
      [w close];
    }
  printf(gFail ? "FOCUSALL FAILED (%d)\n" : "FOCUSALL OK\n", gFail);
  return gFail ? 1 : 0;
}
