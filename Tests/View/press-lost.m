/* A press from the keyboard (-performClick:) on a button taken out of its
   window within the 0.1 s it shows pressed (cardtable: a pane redrawn on
   news while Return pressed Send): gnustep-gui's cell held focus across
   that wait, -unlockFocus asserted, and the action was never sent. A plain
   NSButton, a Trellis <button> and a flat one, each left alone and taken
   away 30 ms in: the action is sent once, nothing is raised, and the
   button isn't left pressed; a disabled one sends nothing. Prints
   PRESSLOST OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail = 1;
}

@interface Counter : NSObject
{
@public
  int n;
  BOOL fired, firedBefore;
}
- (void)press:(id)sender;
@end
@implementation Counter
- (void)press:(id)sender { n++; firedBefore = fired; }
- (void)fire { fired = YES; }
@end

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 320, 140) styleMask: NSWindowStyleMaskBorderless
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w orderFront: nil];
      Counter *c = [Counter new];
      NSArray *kinds = @[ @"NSButton", @"<button>", @"<button bordered=no>" ];
      for (NSString *kind in kinds)
        for (int taken = 0; taken < 2; taken++)
          {
            NSButton *b = nil;
            if ([kind isEqualToString: @"NSButton"])
              {
                b = [[NSButton alloc] initWithFrame: NSMakeRect(20, 40, 120, 30)];
                [b setTitle: @"Send"];
                [[w contentView] addSubview: b];
              }
            else
              {
                NSString *m = [kind isEqualToString: @"<button>"]
                  ? @"<column style=\"padding: 8px\"><button id=\"b\" no-outlet=\"yes\">Send</button></column>"
                  : @"<column style=\"padding: 8px\"><button id=\"b\" no-outlet=\"yes\" bordered=\"no\">Send</button></column>";
                NSError *err = nil;
                TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"p.trellis" error: &err]
                                                   owner: nil options: nil error: &err];
                [w setContentView: root];
                [root setFrame: NSMakeRect(0, 0, 320, 140)];
                [root layoutTrellis];
                b = (NSButton *)[TRLoader viewWithIdentifier: @"b" inView: root];
              }
            [b setTarget: c];
            [b setAction: @selector(press:)];
            [w display];
            c->n = 0;
            c->fired = c->firedBefore = NO;
            [c performSelector: @selector(fire) withObject: nil afterDelay: 0.03];
            if (taken) [b performSelector: @selector(removeFromSuperview) withObject: nil afterDelay: 0.03];
            NSString *raised = nil;
            @try { [b performClick: nil]; }
            @catch (NSException *e) { raised = [e reason]; }
            [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
            char what[200];
            snprintf(what, sizeof what, "%s, %s: the action sent once, nothing raised, not left pressed (sent %d%s%s)",
                     [kind UTF8String], taken ? "taken out of its window meanwhile" : "left alone", c->n,
                     raised ? "; raised: " : "", raised ? [raised UTF8String] : "");
            Expect(what, c->n == 1 && raised == nil && ![[b cell] isHighlighted]);
            snprintf(what, sizeof what, "%s: a timer due while it shows pressed runs after the action, not before", [kind UTF8String]);
            if (!taken) Expect(what, c->fired && !c->firedBefore);
            if (!taken) [b removeFromSuperview];
          }
      NSButton *off = [[NSButton alloc] initWithFrame: NSMakeRect(20, 40, 120, 30)];
      [off setTitle: @"Off"];
      [off setTarget: c];
      [off setAction: @selector(press:)];
      [off setEnabled: NO];
      [[w contentView] addSubview: off];
      c->n = 0;
      [off performClick: nil];
      Expect("a disabled button sends nothing", c->n == 0);
      [w close];
    }
  printf("%s\n", gFail ? "PRESSLOST FAIL" : "PRESSLOST OK");
  return gFail;
}
