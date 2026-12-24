/* <dialog> and confirm= (roles; headless):
   - it takes no space; -beginForWindow:completion: shows it over the
     window with its title, text, content and buttons, the buttons in the
     pack's order (cancel first, the default last) whatever the markup's;
   - the primary button has Return, the cancel Escape;
   - a button sends its action, then the dialog ends and the completion
     gets it; Cancel (no action) just ends; -end gives nil;
   - confirm= on a button asks first: the action only on yes;
   - errors: two content children; confirm= off a button.
   Prints DIALOG OK. */
#import <AppKit/AppKit.h>
#import "TestControls.h"
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRDialog.h"
#import "TRRoles.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

/* Points per unit of a window's frame: at a scale factor GNUstep's
   frames are device pixels (2 per point at -GSScaleFactor 2). */
static CGFloat K(NSWindow *w)
{
#ifdef GNUSTEP
  CGFloat k = [w userSpaceScaleFactor];
  return k > 0 ? k : 1;
#else
  (void)w;
  return 1;
#endif
}

@interface Owner : NSObject
@property (nonatomic, strong) TRDialog *sendBack;
@property (nonatomic, strong) NSTextField *note;
@property (nonatomic) int sent, deleted;
@property (nonatomic) BOOL invalid, invalidByAnswer;
@end
@implementation Owner
- (void)doSendBack:(id)sender
{
  self.sent++;
  if (self.invalid) [[TRDialog dialogForButton: sender] keepOpen];
}
- (BOOL)trellisDialog:(TRDialog *)d shouldEndWithButton:(NSButton *)b { (void)d; (void)b; return !self.invalidByAnswer; }
- (void)deleteAll:(id)sender { (void)sender; self.deleted++; }
@end

static NSArray *Titles(NSArray *buttons)
{
  NSMutableArray *t = [NSMutableArray array];
  for (NSButton *b in buttons) [t addObject: [b title]];
  return t;
}

static NSString *ErrorText(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
  return b ? nil : ([err localizedDescription] ?: @"(no message)");
}
static BOOL Contains(NSString *s, NSString *p) { return s && [s rangeOfString: p].location != NSNotFound; }

/* The fallback pack, whatever the theme: on Cocoa ("Aqua") the built-in
   macOS pack is used without asking, and these checks are about the
   fallback's roles (trellis-conformance's 31b8a30 run). Set in the
   volatile argument domain, so no defaults file is written. nil: back to
   what the command line said. */
static NSDictionary *gTRArgsAtStart;
static void PinRolePack(NSString *value)
{
  NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
  if (gTRArgsAtStart == nil) gTRArgsAtStart = [[ud volatileDomainForName: NSArgumentDomain] copy] ?: @{};
  NSMutableDictionary *vol = [gTRArgsAtStart mutableCopy];
  if (value) vol[@"TrellisRolePack"] = value;
  [ud removeVolatileDomainForName: NSArgumentDomain];
  [ud setVolatileDomain: vol forName: NSArgumentDomain];
}

static NSButton *Titled(NSArray *buttons, NSString *title)
{
  for (NSButton *b in buttons) if ([[b title] isEqualToString: title]) return b;
  return nil;
}

/* Records the dialog notifications (selector-based: GNUstep marks the
   block form non-portable). */
@interface NoteLog : NSObject
@property (nonatomic, strong) NSMutableArray *seen;
@property (nonatomic, weak) NSWindow *window;
@property (nonatomic) int *calls;
@property (nonatomic) int callsAtEnd;
@end
@implementation NoteLog
- (void)note:(NSNotification *)n
{
  BOOL show = [[n name] isEqualToString: TRDialogWillShowNotification];
  NSWindow *pn = n.userInfo[TRDialogPanelKey];
  if (!show) self.callsAtEnd = *self.calls;
  [self.seen addObject: [NSString stringWithFormat: @"%@:%d:%d", show ? @"show" : @"end", n.object == self.window,
                                                     pn != nil && ![pn isVisible]]];
}
@end

/* Delivers events as an app's loop does: on GNUstep's X backend a
   window's new frame arrives as an event from the server. */
static void Pump(NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: secs];
  while ([until timeIntervalSinceNow] > 0)
    {
      NSEvent *e = [NSApp nextEventMatchingMask: NSAnyEventMask untilDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]
                                         inMode: NSDefaultRunLoopMode dequeue: YES];
      if (e) [NSApp sendEvent: e];
    }
}

int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      PinRolePack(@"none");
      Owner *owner = [Owner new];
      NSError *err = nil;
      NSString *src =
        @"<column>\n"
        @"  <label id=\"body\" no-outlet=\"yes\">Body</label>\n"
        @"  <dialog id=\"sendBack\" title=\"Send back to the agent?\" text=\"Say what to change.\">\n"
        @"    <button id=\"go\" no-outlet=\"yes\" kind=\"primary\" action=\"doSendBack:\">Send back</button>\n"
        @"    <field id=\"note\" placeholder=\"Note\"/>\n"
        @"    <button id=\"cancel\" no-outlet=\"yes\" kind=\"secondary\">Cancel</button>\n"
        @"  </dialog>\n"
        @"  <button id=\"del\" no-outlet=\"yes\" kind=\"destructive\" confirm=\"Delete 3 messages?\" action=\"deleteAll:\">Delete</button>\n"
        @"</column>";
      TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"d.trellis" error: &err];
      TRBoxView *box = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: &err] : nil;
      if (box == nil) printf("     load: %s\n", [[err localizedDescription] UTF8String]);
      TRDialog *d = owner.sendBack;
      Expect("<dialog> is a TRDialog outlet, not shown; the field inside is an outlet",
             [d isKindOfClass: [TRDialog class]] && !d.shown && [owner.note isDescendantOf: d.contentBox]);
      Expect("buttons in the pack's order: Cancel, then Send back", [Titles(d.buttons) isEqual: (@[ @"Cancel", @"Send back" ])]);
      Expect("Return on the primary, Escape on the cancel",
             [[d.buttons[1] keyEquivalent] isEqualToString: @"\r"] && [[d.buttons[0] keyEquivalent] isEqualToString: @"\e"]);
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400)
                                                styleMask: NSWindowStyleMaskTitled
                                                  backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w setContentView: box];
      [box setFrame: NSMakeRect(0, 0, 600, 400)];
      [box layoutTrellis];
      [w orderFront: nil];
      Expect("it takes no space", NSWidth([d frame]) == 0);
      __block NSButton *got = nil;
      __block int calls = 0;
      [d beginForWindow: w completion: ^(NSButton *p) { got = p; calls++; }];
      NSRect pr = [w convertRectToScreen: [[w contentView] convertRect: [[w contentView] bounds] toView: nil]], df = d.screenFrame;
      Expect("shown over the window, centred across it", d.shown && [TRDialog shownDialogForWindow: w] == d
             && fabs(NSMidX(df) - NSMidX(pr)) < 1.5 && NSContainsRect(pr, df));
      [d.buttons[1] performClick: nil];
      Expect("Send back: its action, then it ends with that button", owner.sent == 1 && !d.shown && got == d.buttons[1] && calls == 1);
      [d beginForWindow: w completion: ^(NSButton *p) { got = p; calls++; }];
      [d.buttons[0] performClick: nil];
      Expect("Cancel: no action, ends with Cancel", owner.sent == 1 && !d.shown && got == d.buttons[0] && calls == 2);
      [d beginForWindow: w completion: ^(NSButton *p) { got = p; calls++; }];
      [d end];
      Expect("-end: the completion gets nil", !d.shown && got == nil && calls == 3 && [TRDialog shownDialogForWindow: w] == nil);
      /* For a theme that dims the window behind a dialog (adwaita): WillShow
         before the panel is ordered front, DidEnd after it is ordered out
         and before the completion; object the window, the panel in userInfo. */
      {
        NoteLog *nl = [NoteLog new];
        nl.seen = [NSMutableArray array];
        nl.window = w;
        nl.calls = &calls;
        nl.callsAtEnd = -1;
        [[NSNotificationCenter defaultCenter] addObserver: nl selector: @selector(note:) name: TRDialogWillShowNotification object: nil];
        [[NSNotificationCenter defaultCenter] addObserver: nl selector: @selector(note:) name: TRDialogDidEndNotification object: nil];
        [d beginForWindow: w completion: ^(NSButton *p) { got = p; calls++; }];
        [d beginForWindow: w completion: nil];   /* already shown: no second WillShow */
        [d end];
        [[NSNotificationCenter defaultCenter] removeObserver: nl];
        NSArray *seen = nl.seen;
        int callsAtEnd = nl.callsAtEnd;
        printf("     dialog notifications: %s\n", [[seen componentsJoinedByString: @" "] UTF8String]);
        Expect("WillShow before the panel shows and DidEnd after it's gone, once each, the window as object",
               [seen isEqual: (@[ @"show:1:1", @"end:1:1" ])]);
        Expect("...DidEnd before the completion runs", callsAtEnd == 3 && calls == 4);
        calls = 3;
      }

      /* A form that isn't valid keeps the dialog up. */
      owner.invalid = YES;
      [d beginForWindow: w completion: ^(NSButton *p) { got = p; calls++; }];
      [d.buttons[1] performClick: nil];
      Expect("-keepOpen from the action: the action ran, the dialog stays, no completion",
             owner.sent == 2 && d.shown && calls == 3);
      owner.invalid = NO;
      owner.invalidByAnswer = YES;
      [d.buttons[1] performClick: nil];
      Expect("-trellisDialog:shouldEndWithButton: NO keeps it up too", owner.sent == 3 && d.shown && calls == 3);
      owner.invalidByAnswer = NO;
      [d.buttons[1] performClick: nil];
      Expect("...and once valid it ends with the button", owner.sent == 4 && !d.shown && calls == 4 && got == d.buttons[1]);

      /* Text set before showing is measured; title/text are settable. */
      {
        [d beginForWindow: w completion: nil];
        CGFloat h0 = NSHeight(d.screenFrame);
        [d end];
        d.text = @"These three messages couldn't be sent: the first has no recipient, the second is too large for "
                 @"the server, and the third has an attachment that was moved after you added it. Fix them and try again.";
        d.title = @"Some messages weren't sent";
        [d beginForWindow: w completion: nil];
        Expect("text set before -beginForWindow: is measured (the dialog grows)", NSHeight(d.screenFrame) > h0 + 15
               && [d.title isEqualToString: @"Some messages weren't sent"]);
        [d end];
      }

      /* confirm= */
      NSButton *del = (NSButton *)[TRLoader viewWithIdentifier: @"del" inView: box];
      [del performClick: nil];
      TRDialog *c = [TRDialog shownDialogForWindow: w];
      Expect("confirm=: a click asks first, no action yet", c != nil && c.shown && owner.deleted == 0
             && [Titles(c.buttons) isEqual: (@[ @"Cancel", @"Delete" ])]);
      [Titled(c.buttons, @"Cancel") performClick: nil];
      Expect("Cancel: still no action", owner.deleted == 0 && [TRDialog shownDialogForWindow: w] == nil);
      [del performClick: nil];
      c = [TRDialog shownDialogForWindow: w];
      [Titled(c.buttons, @"Delete") performClick: nil];
      Expect("Delete: now the action", owner.deleted == 1);

      /* The macOS pack (Cocoa's own): a destructive button goes first, away
         from the default (Apple's HIG: "Don't Save" leftmost). */
      {
        NSString *theme = [TRRolePack activeThemeName];
        [TRRolePack registerPack: [TRRolePack builtinPackNamed: @"macOS"] forTheme: theme];
        [del performClick: nil];
        c = [TRDialog shownDialogForWindow: w];
        Expect("macOS pack: the confirm puts Delete first, then Cancel",
               c != nil && [Titles(c.buttons) isEqual: (@[ @"Delete", @"Cancel" ])]);
        /* NSAlert since macOS 11: narrow (260pt), the two buttons
           sharing the width side by side. */
        if (c != nil && [c.buttons count] == 2)
          {
            NSButton *b0 = c.buttons[0], *b1 = c.buttons[1];
            NSRect r0 = TestRectIn(c.contentBox, b0), r1 = TestRectIn(c.contentBox, b1);
            Expect("...an alert 260pt wide, its two buttons side by side at one width",
                   fabs(NSWidth(c.screenFrame) / K(w) - 260) < 1 && fabs(NSWidth(r0) - NSWidth(r1)) < 1.5
                   && fabs(NSMinY(r0) - NSMinY(r1)) < 0.5 && NSWidth(r0) > 100);
            printf("     alert %s, buttons %s %s\n", [NSStringFromRect(c.screenFrame) UTF8String],
                   [NSStringFromRect(r0) UTF8String], [NSStringFromRect(r1) UTF8String]);
          }
        [Titled(c.buttons, @"Cancel") performClick: nil];
        Expect("...and Cancel there still takes no action", owner.deleted == 1 && [TRDialog shownDialogForWindow: w] == nil);
        [TRRolePack registerPack: nil forTheme: theme];
      }
      [w close];

      /* Return in a dialog's textarea types a line break; Ctrl+Return
         presses the primary (cardtable). */
      {
        Owner *to = [Owner new];
        NSError *terr = nil;
        TRMarkupDocument *td = [TRMarkupDocument documentWithString:
          @"<column><label no-outlet=\"yes\">Body</label>"
          @"<dialog id=\"sendBack\" title=\"New chat\"><textarea id=\"tarea\" no-outlet=\"yes\"/>"
          @"<button no-outlet=\"yes\" kind=\"secondary\">Cancel</button>"
          @"<button no-outlet=\"yes\" kind=\"primary\" action=\"doSendBack:\">Start</button></dialog></column>"
          name: @"t.trellis" error: &terr];
        TRBoxView *tb = [TRLoader loadDocument: td owner: to options: nil error: &terr];
        if (tb == nil) printf("     load: %s\n", [[terr localizedDescription] UTF8String]);
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tb];
        [tb setFrame: NSMakeRect(0, 0, 600, 400)];
        [tb layoutTrellis];
        [tw orderFront: nil];
        [to.sendBack beginForWindow: tw completion: nil];
        NSView *area = [TRLoader viewWithIdentifier: @"tarea" inView: to.sendBack.contentBox];
        NSWindow *panel = [area window];
        [panel makeFirstResponder: area];
        NSEvent *(^Key)(NSEventModifierFlags) = ^NSEvent *(NSEventModifierFlags m) {
          return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                              windowNumber: [panel windowNumber] context: nil characters: @"\r"
               charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: 36];
        };
        BOOL took = [panel performKeyEquivalent: Key(0)];
        Expect("Return in a dialog's textarea isn't the primary's key equivalent (the textarea gets it)",
               panel != nil && [panel firstResponder] == area && !took && to.sent == 0);
        took = [panel performKeyEquivalent: Key(NSEventModifierFlagControl)];
        Expect("...Ctrl+Return there presses the primary", took && to.sent == 1);
        [tw close];
      }

      /* Return in a field with its own action= sends the field's action;
         Ctrl+Return presses the primary. A field without one leaves
         Return to the primary (aimanager-next's "Add person" box). */
      {
        Owner *to = [Owner new];
        NSError *terr = nil;
        TRMarkupDocument *td = [TRMarkupDocument documentWithString:
          @"<column><label no-outlet=\"yes\">Body</label>"
          @"<dialog id=\"sendBack\" title=\"Share\"><column no-outlet=\"yes\">"
          @"<field id=\"addField\" no-outlet=\"yes\" action=\"deleteAll:\"/><field id=\"plain\" no-outlet=\"yes\"/></column>"
          @"<button no-outlet=\"yes\" kind=\"primary\" action=\"doSendBack:\">Done</button></dialog></column>"
          name: @"f.trellis" error: &terr];
        TRBoxView *tb = [TRLoader loadDocument: td owner: to options: nil error: &terr];
        if (tb == nil) printf("     load: %s\n", [[terr localizedDescription] UTF8String]);
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 600, 400) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tb];
        [tb setFrame: NSMakeRect(0, 0, 600, 400)];
        [tb layoutTrellis];
        [tw orderFront: nil];
        [to.sendBack beginForWindow: tw completion: nil];
        NSView *add = [TRLoader viewWithIdentifier: @"addField" inView: to.sendBack.contentBox];
        NSView *plain = [TRLoader viewWithIdentifier: @"plain" inView: to.sendBack.contentBox];
        NSWindow *panel = [add window];
        NSEvent *(^Key)(NSEventModifierFlags) = ^NSEvent *(NSEventModifierFlags m) {
          return [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                              windowNumber: [panel windowNumber] context: nil characters: @"\r"
               charactersIgnoringModifiers: @"\r" isARepeat: NO keyCode: 36];
        };
        [panel makeFirstResponder: add];
        BOOL took = [panel performKeyEquivalent: Key(0)];
        Expect("Return in a dialog field with action= isn't the primary's (the field gets it)",
               panel != nil && !took && to.sent == 0 && to.sendBack.shown);
        took = [panel performKeyEquivalent: Key(NSEventModifierFlagControl)];
        Expect("...Ctrl+Return there presses the primary", took && to.sent == 1);
        [to.sendBack beginForWindow: tw completion: nil];
        [panel makeFirstResponder: plain];
        took = [panel performKeyEquivalent: Key(0)];
        Expect("Return in a field without an action still presses the primary", took && to.sent == 2);
        [tw close];
      }

      /* No text= takes no line under the title; setting text brings it
         back (cardtable). A shown dialog follows its content's size
         (aimanager-next's sharing dialog). */
      {
        Owner *to = [Owner new];
        NSError *terr = nil;
        TRMarkupDocument *td = [TRMarkupDocument documentWithString:
          @"<column><label no-outlet=\"yes\">Body</label>"
          @"<dialog id=\"sendBack\" title=\"Share\"><column id=\"shareBody\" no-outlet=\"yes\"><label>one</label></column>"
          @"<button no-outlet=\"yes\" kind=\"primary\">Done</button></dialog></column>"
          name: @"g.trellis" error: &terr];
        TRBoxView *tb = [TRLoader loadDocument: td owner: to options: nil error: &terr];
        if (tb == nil) printf("     load: %s\n", [[terr localizedDescription] UTF8String]);
        NSWindow *tw = [[NSWindow alloc] initWithContentRect: NSMakeRect(100, 100, 700, 600) styleMask: NSWindowStyleMaskTitled
                                                      backing: NSBackingStoreBuffered defer: NO];
        [tw setReleasedWhenClosed: NO];
        [tw setContentView: tb];
        [tb setFrame: NSMakeRect(0, 0, 700, 600)];
        [tb layoutTrellis];
        [tw orderFront: nil];
        TRDialog *g = to.sendBack;
        NSView *tl = [TRLoader viewWithIdentifier: @"tr-dialog-text" inView: g.contentBox];
        TRBoxView *tlp = (TRBoxView *)[tl superview];
        [g beginForWindow: tw completion: nil];
        CGFloat h0 = NSHeight(g.screenFrame);
        Expect("no text=: the text line is out of layout", tl != nil && [tlp isKindOfClass: [TRBoxView class]]
               && [tlp isSubviewHidden: tl]);
        g.text = @"Permission asks go to the owners.";
        [g.contentBox layoutTrellis];
        Pump(0.3);
        CGFloat h1 = NSHeight(g.screenFrame);
        Expect("...text set while shown brings it back, and the dialog grows to show it",
               ![tlp isSubviewHidden: tl] && h1 > h0 + 10);
        g.text = nil;
        [g.contentBox layoutTrellis];
        Pump(0.3);
        Expect("...and nil text takes it out again", [tlp isSubviewHidden: tl] && fabs(NSHeight(g.screenFrame) - h0) < 1.5);
        printf("     dialog heights: no text %.0f, with text %.0f\n", h0, h1);

        NSRect before = g.screenFrame;
        TRBoxView *body = (TRBoxView *)[TRLoader viewWithIdentifier: @"shareBody" inView: g.contentBox];
        TRMarkupDocument *tall = [TRMarkupDocument documentWithString:
          @"<column id=\"shareBody\" no-outlet=\"yes\"><label>one</label><label>two</label><label>three</label>"
          @"<label>four</label><label>five</label><label>Permission asks go to the owners.</label></column>"
          name: @"tall.trellis" error: &terr];
        TRBoxView *nb = [TRLoader replaceBox: body withDocument: tall owner: to options: nil error: &terr];
        if (nb == nil) printf("     replace: %s\n", [[terr localizedDescription] UTF8String]);
        Pump(0.4);
        NSRect after = g.screenFrame;
        NSButton *done = g.buttons[0];
        NSRect dr = TestRectIn(g.contentBox, done);
        printf("     sharing dialog %s -> %s\n", [NSStringFromRect(before) UTF8String], [NSStringFromRect(after) UTF8String]);
        Expect("a shown dialog grows when its content does (replaceBox:), about its centre",
               nb != nil && NSHeight(after) > NSHeight(before) + 40 && fabs(NSMidY(after) - NSMidY(before)) < 1.5
               && fabs(NSMidX(after) - NSMidX(before)) < 1.5);
        Expect("...its content fills it, Done inside", fabs(NSWidth([g.contentBox frame]) * K(w) - NSWidth(after)) < 0.5 && fabs(NSHeight([g.contentBox frame]) * K(w) - NSHeight(after)) < 0.5
               && NSContainsRect([g.contentBox bounds], dr) && NSMinY(dr) >= 0);
        [g end];
        [tw close];
      }

      Expect("two content children are an error", Contains(ErrorText(
        @"<column><dialog><field/><field/><button>OK</button></dialog></column>"), @"one content element"));
      Expect("confirm= off a button is an error", Contains(ErrorText(
        @"<column><field confirm=\"Sure?\"/></column>"), @"confirm= is for <button>"));
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "DIALOG FAIL" : "DIALOG OK");
  return gFail ? 1 : 0;
}
