/* A role's props after load, once the app has added views of its own to
   the role: the role's texts change, whatever was added and wherever.
   Prints ROLEADDED OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  if (!ok) gFail++;
}

static void Texts(NSView *v, NSMutableArray *into)
{
  for (NSView *s in [v subviews])
    {
      if ([s isKindOfClass: [NSTextField class]] && [[(NSTextField *)s stringValue] length]) [into addObject: [(NSTextField *)s stringValue]];
      Texts(s, into);
    }
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSArray *hows = @[ @"nothing added", @"a view in front", @"a view after", @"a box in front", @"a box after", @"a box in front of the texts",
                         @"a label in front of the texts", @"two boxes in front, taken out again" ];
      for (NSUInteger how = 0; how < [hows count]; how++)
        {
          NSError *err = nil;
          TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString:
            @"<column><list-row id=\"r\" no-outlet=\"yes\" title=\"Old\" subtitle=\"Old sub\" meta=\"Old meta\"><badge slot=\"end\" count=\"3\"/></list-row></column>"
                                                                                    name: @"r.trellis" error: &err] owner: nil options: nil error: &err];
          TRBoxView *row = (TRBoxView *)[TRLoader viewWithIdentifier: @"r" inView: root];
          if (row == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
          [root setFrame: NSMakeRect(0, 0, 400, 100)];
          [root layoutTrellis];
          TRBoxView *texts = nil;   /* the part the title is in */
          for (NSView *s in [row subviews])
            for (NSView *t in [s subviews])
              if ([t isKindOfClass: [NSTextField class]] && [[(NSTextField *)t stringValue] isEqualToString: @"Old"]) texts = (TRBoxView *)s;
          Expect([hows[how] stringByAppendingString: @": the title's part is there"], texts != nil);
          NSRect f = NSMakeRect(0, 0, 10, 10);
          NSView *added = how == 0 ? nil : how <= 2 ? [[NSView alloc] initWithFrame: f]
            : how == 6 ? [[NSTextField alloc] initWithFrame: f] : [[TRBoxView alloc] initWithFrame: f];
          if (how == 6) [(NSTextField *)added setStringValue: @"Mine"];
          NSView *into = how == 5 || how == 6 ? texts : row;
          if (added) [into addSubview: added positioned: how == 2 || how == 4 ? NSWindowAbove : NSWindowBelow relativeTo: nil];
          if (how == 7)
            {
              NSView *other = [[TRBoxView alloc] initWithFrame: f];
              [row addSubview: other positioned: NSWindowBelow relativeTo: nil];
              [other removeFromSuperview];
            }
          [root layoutTrellis];
          BOOL took = [row tr_setRoleValues: @{ @"title": @"New", @"subtitle": @"New sub", @"meta": @"New meta" }];
          [root layoutTrellis];
          NSMutableArray *now = [NSMutableArray array];
          Texts(row, now);
          BOOL old = NO;
          for (NSString *t in now) if ([t hasPrefix: @"Old"]) old = YES;
          Expect([hows[how] stringByAppendingString: @": all three texts change"],
                 took && !old && [now containsObject: @"New"] && [now containsObject: @"New sub"] && [now containsObject: @"New meta"]);
          Expect([hows[how] stringByAppendingString: @": the app's own stay as they were"],
                 [now containsObject: @"3"] && (added == nil || [added superview] == into) && (how != 6 || [now containsObject: @"Mine"]));
        }
      printf("ROLEADDED %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
