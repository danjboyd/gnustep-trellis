/* <tokens> (TRTokenField, headless):
   - strings round-trip exactly ("Doe, J" <j@...> keeps its quoting);
     display names and initials; splitting at top-level commas only;
   - bind= fills chips; a comma in the typed text, or Return, commits;
     the owner's shouldAddToken: normalises or refuses; Backspace in an
     empty editor removes the last token; action= on every change;
   - the owner gets the editor's commands first, so a <popover> anchored on
     the field works (moveDown selects, the pick adds the token), and ending
     editing commits and closes the popover;
   - many tokens wrap, and the field grows;
   - swap in place keeps an unbound field's tokens.
   Prints TOKENS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTokenField.h"
#import "TRPopover.h"
#import "TRElementRegistry.h"
#import "TRNode.h"
#import "TRStyle.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface FocusWindow : NSWindow
@end
@implementation FocusWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Owner : NSObject <TRTokenFieldDelegate>
@property (nonatomic, copy) NSArray *recipients;
@property (nonatomic, copy) NSArray *suggestions;
@property (nonatomic, weak) TRPopover *popover;
@property (nonatomic, weak) TRTokenField *field;
@property (nonatomic) int changes, textChanges;
@end
@implementation Owner
- (void)changed:(id)sender { (void)sender; self.changes++; }
- (NSString *)tokenField:(TRTokenField *)f avatarStyleForToken:(NSString *)t
{
  (void)f;
  return [t hasPrefix: @"Ada"] ? @"background-color: #26a269; color: #ffffff" : nil;
}
- (void)controlTextDidChange:(NSNotification *)n { (void)n; self.textChanges++; }
- (NSString *)tokenField:(TRTokenField *)f shouldAddToken:(NSString *)t
{
  (void)f;
  if ([t rangeOfString: @"@"].location == NSNotFound) return nil;   /* refuse */
  return [t stringByReplacingOccurrencesOfString: @"  " withString: @" "];
}
- (BOOL)control:(NSControl *)c textView:(NSTextView *)tv doCommandBySelector:(SEL)cmd
{
  (void)c; (void)tv;
  return [self.popover trellisHandleCommand: cmd];
}
- (void)pick:(TRPopover *)p
{
  NSDictionary *s = p.selectedItem;
  [self.field addToken: [NSString stringWithFormat: @"%@ <%@>", s[@"name"], s[@"address"]]];
  [p close];
}
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *Find(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

static NSUInteger Chips(TRTokenField *f) { return [[f subviews] count] - 1; }

static void Type(TRTokenField *f, NSString *s)
{
  [[f editor] setStringValue: s];
  [(id)f controlTextDidChange: [NSNotification notificationWithName: NSControlTextDidChangeNotification object: [f editor]]];
}

static BOOL Command(TRTokenField *f, SEL cmd)
{
  /* AppKit declares textView nonnull; a throwaway text view keeps -Wnonnull quiet. */
  static NSTextView *tv;
  if (tv == nil) tv = [NSTextView new];
  return [(id)f control: [f editor] textView: tv doCommandBySelector: cmd];
}

int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      /* 1. Parsing. */
      NSArray *parsed = [TRTokenField tokensFromString: @"\"Doe, J\" <j@example.invalid>, Ada Example <ada@example.invalid>,bob@example.invalid"];
      Expect("splits at top-level commas only, keeping each string exactly",
             [parsed isEqual: (@[ @"\"Doe, J\" <j@example.invalid>", @"Ada Example <ada@example.invalid>", @"bob@example.invalid" ])]);
      Expect("display names: the quoted name, the name, the bare address",
             [[TRTokenField displayNameForToken: parsed[0]] isEqual: @"Doe, J"]
             && [[TRTokenField displayNameForToken: parsed[1]] isEqual: @"Ada Example"]
             && [[TRTokenField displayNameForToken: parsed[2]] isEqual: @"bob@example.invalid"]
             && [[TRTokenField displayNameForToken: @"<cy@example.invalid>"] isEqual: @"cy@example.invalid"]);
      Expect("initials: DJ, AE, B", [[TRTokenField initialsForToken: parsed[0]] isEqual: @"DJ"]
             && [[TRTokenField initialsForToken: parsed[1]] isEqual: @"AE"] && [[TRTokenField initialsForToken: parsed[2]] isEqual: @"B"]);
      Expect("initials skip punctuation: \"Atlas (PM)\" AP, \"R&D bot\" RB, \"(x)\" X, \"[...]\" its first character",
             [[TRTokenField initialsForToken: @"Atlas (PM)"] isEqual: @"AP"] && [[TRTokenField initialsForToken: @"R&D bot"] isEqual: @"RB"]
             && [[TRTokenField initialsForToken: @"(x)"] isEqual: @"X"] && [[TRTokenField initialsForToken: @"[...]"] isEqual: @"["]);

      /* 2. Markup and binding. */
      TRElementRegistry *reg = [TRElementRegistry new];
      [reg registerComponentsFromString:
        @"<components><component name=\"suggestion\"><prop name=\"name\" type=\"string\"/><prop name=\"address\" type=\"string\"/>\n"
        @"  <row style=\"padding: 4px\"><label>{name}</label></row></component></components>" name: @"lib" error: NULL];
      Owner *owner = [Owner new];
      owner.recipients = @[ @"\"Doe, J\" <j@example.invalid>", @"Ada Example <ada@example.invalid>" ];
      owner.suggestions = @[ @{@"name": @"Cy Placeholder", @"address": @"cy@example.invalid"} ];
      TRLoadOptions *o = [TRLoadOptions new];
      o.registry = reg;
      o.dataContext = owner;
      NSString *src =
        @"<column style=\"padding: 10px; gap: 6px\">\n"
        @"  <tokens id=\"to\" no-outlet=\"yes\" placeholder=\"To\" bind=\"recipients\" action=\"changed:\" style=\"width: 260px\"/>\n"
        @"  <popover id=\"sug\" no-outlet=\"yes\" anchor=\"to\" items=\"suggestions\" template=\"suggestion\" action=\"pick:\" style=\"width: 260px\"/>\n"
        @"  <tokens id=\"cc\" no-outlet=\"yes\" placeholder=\"Cc\">ben@example.invalid</tokens>\n"
        @"</column>";
      NSError *err = nil;
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"tok.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: o error: &err] : nil;
      if (!box) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      NSWindow *w = [[FocusWindow alloc] initWithContentRect: NSMakeRect(100, 100, 400, 300)
                                                   styleMask: NSWindowStyleMaskBorderless
                                                     backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 400, 300)];
      [box layoutTrellis];
      [w makeKeyAndOrderFront: nil];
      TRTokenField *to = (TRTokenField *)Find(box, @"to");
      owner.field = to;
      owner.popover = (TRPopover *)Find(box, @"sug");
      Expect("<tokens> is a TRTokenField; bind= gives 2 chips holding the exact strings",
             [to isKindOfClass: [TRTokenField class]] && Chips(to) == 2 && [[to tokens] isEqual: owner.recipients]
             && [[[to subviews][0] tr_toolTip] isEqual: owner.recipients[0]]);
      {
        /* Per-token avatar colour from the owner. */
        TRBoxView *adaChip = [to subviews][1], *doeChip = [to subviews][0];
        NSDictionary *ada = [[adaChip nodeForSubview: [adaChip subviews][0]] style].otherDeclarations;
        NSDictionary *doe = [[doeChip nodeForSubview: [doeChip subviews][0]] style].otherDeclarations;
        Expect("tokenField:avatarStyleForToken: colours one token's initials circle, the others keep the field's",
               [ada[@"background-color"] isEqual: @"#26a269"] && ![doe[@"background-color"] isEqual: @"#26a269"]);
      }
      CGFloat h0 = NSHeight([to frame]);

      /* 3. Typing. */
      Type(to, @"Cy  Placeholder <cy@example.invalid>,");
      Expect("a top-level comma commits, through shouldAddToken: (normalised)",
             [[to tokens] count] == 3 && [[to tokens][2] isEqual: @"Cy Placeholder <cy@example.invalid>"] && [[to typedText] isEqual: @""]);
      Expect("action= sent on the change; the owner got controlTextDidChange:", owner.changes == 1 && owner.textChanges >= 1);
      Type(to, @"nobody,");
      Expect("refused by shouldAddToken: the text stays", [[to tokens] count] == 3 && [[to typedText] isEqual: @"nobody"]);
      Type(to, @"\"Roe, R\" <r@example.invalid>");
      Expect("a comma inside quotes doesn't commit", [[to tokens] count] == 3);
      Expect("Return commits", Command(to, @selector(insertNewline:)) && [[to tokens] count] == 4
             && [[to tokens][3] isEqual: @"\"Roe, R\" <r@example.invalid>"]);
      Expect("Backspace in an empty editor removes the last token", Command(to, @selector(deleteBackward:)) && [[to tokens] count] == 3);
      Expect("Tab in an empty editor isn't taken (focus moves on)", !Command(to, @selector(insertTab:)));

      /* 4. With a popover. */
      TRPopover *sug = owner.popover;
      [w makeFirstResponder: [to editor]];
      [sug show];
      Turn();
      Expect("the popover anchors under the token field", sug.shown
             && fabs(NSMaxY(sug.screenFrame) - (NSMinY([w convertRectToScreen: [to convertRect: [to bounds] toView: nil]]) - 4 * [to convertSize: NSMakeSize(1, 1) toView: nil].width)) < 0.5);   /* 4pt, in window units */
      Expect("the owner gets the editor's commands first (moveDown selects in the popover)",
             Command(to, @selector(moveDown:)) && sug.selectedIndex == 0);
      Command(to, @selector(insertNewline:));
      id fr = [w firstResponder];
      Expect("after the pick (addToken:), the inline editor still has the focus",
             fr == [to editor] || ([fr isKindOfClass: [NSText class]] && [(NSText *)fr delegate] == (id)[to editor]));
      Expect("the pick adds the token and closes the popover", [[to tokens] count] == 4
             && [[to tokens][3] isEqual: @"Cy Placeholder <cy@example.invalid>"] && !sug.shown);
      [sug show];
      [[to editor] setStringValue: @"dee@example.invalid"];
      [(id)to controlTextDidEndEditing: [NSNotification notificationWithName: NSControlTextDidEndEditingNotification object: [to editor]]];
      Expect("ending editing commits the typed text and closes the popover", [[to tokens] count] == 5 && !sug.shown);

      /* 5. Wrapping. */
      [to setTokens: [[to tokens] arrayByAddingObjectsFromArray: @[ @"Eve Example <eve@example.invalid>", @"Fay Example <fay@example.invalid>" ]]];
      [box layoutTrellis];
      Expect("many tokens wrap and the field grows", NSHeight([to frame]) > h0 + 10);

      /* 6. Swap keeps an unbound field's tokens. */
      TRTokenField *cc = (TRTokenField *)Find(box, @"cc");
      Expect("initial tokens from the element's text", [[cc tokens] isEqual: @[ @"ben@example.invalid" ]]);
      [cc addToken: @"Gus Example <gus@example.invalid>"];
      TRMarkupDocument *d2 = [TRMarkupDocument documentWithString: src name: @"tok.trellis" error: NULL];
      TRBoxView *b2 = [TRLoader replaceBox: box withDocument: d2 owner: owner options: o error: &err];
      TRTokenField *cc2 = (TRTokenField *)Find(b2, @"cc");
      Expect("swap in place keeps the tokens", [[cc2 tokens] count] == 2 && [[cc2 tokens][1] isEqual: @"Gus Example <gus@example.invalid>"]);
      [w close];
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "TOKENS FAIL" : "TOKENS OK");
  return gFail ? 1 : 0;
}
