/* <status-bar> (cromatic-theme's CMP-37): one line of status text that
   takes the room and ends in "…" when narrow (not a clipped-text lint
   finding), the trailing items at the end, a pack's .tr-status-bar
   restyling it, and the text changed after load.
   Prints STATUSBAR OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRInspect.h"
#import "TRLint.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* A view's frame in root's coordinates, x only matters here. Added up by
   hand: gui 0.32.0's convertRect:toView: gives a zero origin for views in
   no window. */
static NSRect InRoot(NSView *v, NSView *root)
{
  NSRect r = [v frame];
  for (NSView *s = [v superview]; s != nil && s != root; s = [s superview])
    r = NSOffsetRect(r, NSMinX([s frame]) - NSMinX([s bounds]), NSMinY([s frame]) - NSMinY([s bounds]));
  return r;
}

static TRBoxView *Load(NSString *src)
{
  NSError *err = nil;
  TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: src name: @"sb.trellis" error: &err]
                                     owner: nil error: &err];
  if (root == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
  return root;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSString *src =
        @"<column style=\"width: 360px; height: 120px\">"
        @"  <label style=\"flex-grow: 1\">Content</label>"
        @"  <status-bar id=\"sb\" text=\"214 messages, 12 unread. Last checked a moment ago, next check in five minutes\">"
        @"    <button id=\"undo\" kind=\"flat\" action=\"noop:\">Undo</button>"
        @"  </status-bar>"
        @"</column>";
      TRBoxView *root = Load(src);
      if (root == nil) return 1;
      [root setFrame: NSMakeRect(0, 0, 360, 120)];
      [root layoutTrellis];
      NSView *sb = [TRLoader viewWithIdentifier: @"sb" inView: root];
      NSTextField *text = (NSTextField *)[TRLoader viewWithIdentifier: @"tr-status-bar-text" inView: root];
      NSView *undo = [TRLoader viewWithIdentifier: @"undo" inView: root];
      NSRect tf = InRoot(text, root), uf = InRoot(undo, root), sf = InRoot(sb, root);
      Expect("it's a role: <status-bar> loads, with the text in #tr-status-bar-text",
             sb != nil && [text isKindOfClass: [NSTextField class]] && [[text stringValue] hasPrefix: @"214 messages"]);
      Expect("it sits at the foot, full width", (fabs(NSMaxY(sf) - 120) < 1 || fabs(NSMinY(sf)) < 1) && fabs(NSWidth(sf) - 360) < 1 && NSHeight(sf) < 40);
      BOOL after = NSMinX(uf) >= NSMaxX(tf) - 0.5 && fabs(NSMaxX(uf) - NSMaxX(sf)) < 24;
      Expect("the items come after the text, at the end", after);
      if (!after) printf("     text %s, undo %s, bar %s\n", [NSStringFromRect(tf) UTF8String], [NSStringFromRect(uf) UTF8String], [NSStringFromRect(sf) UTF8String]);
      Expect("the text is narrower than it needs: it's cut", NSWidth(tf) < [[text cell] cellSize].width);
      NSUInteger clipped = 0;
      for (NSDictionary *f in TRLintFrameTree(TRFrameTreeForView(root), 360, 120))
        if ([f[@"rule"] isEqualToString: @"clipped-text"]) clipped++;
      Expect("...on purpose: no clipped-text finding", clipped == 0);
      [(id)sb tr_setRoleValue: @"Sent" forProp: @"text"];
      [root layoutTrellis];
      Expect("the text changes after load", [[text stringValue] isEqualToString: @"Sent"]);

      TRBoxView *styled = Load([src stringByAppendingString: @"<style> #sb { min-height: 38px; } </style>"]);
      [styled setFrame: NSMakeRect(0, 0, 360, 120)];
      [styled layoutTrellis];
      NSView *sb2 = [TRLoader viewWithIdentifier: @"sb" inView: styled];
      Expect("the document styles the element itself (#sb { min-height: 38px })", NSHeight([sb2 frame]) >= 37.5);

      printf(gFail ? "STATUSBAR FAIL\n" : "STATUSBAR OK\n");
    }
  return gFail ? 1 : 0;
}
