/* key= on <button> (0.18, headless): the key equivalent and its
   modifiers, always Command where it needs one; hidden and disabled
   buttons; an <action-bar>'s commands, under More too; load errors.
   And keys typed: sent to the window as the application does, with
   nothing being edited and in a field.
   Prints BUTTON-KEY OK. */
#import <AppKit/AppKit.h>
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

@interface Model : NSObject
@property (nonatomic) BOOL away, on;
@property (nonatomic, copy) NSString *text;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray *sent;
@end
@implementation Owner
- (void)save:(id)s { (void)s; [_sent addObject: @"save"]; }
- (void)saveAs:(id)s { (void)s; [_sent addObject: @"saveAs"]; }
- (void)find:(id)s { (void)s; [_sent addObject: @"find"]; }
- (void)go:(id)s { (void)s; [_sent addObject: @"go"]; }
- (void)reload:(id)s { (void)s; [_sent addObject: @"reload"]; }
- (void)reply:(id)s { [_sent addObject: [NSString stringWithFormat: @"reply %@", [s tr_actionArgument]]]; }
- (void)archive:(id)s { [_sent addObject: [NSString stringWithFormat: @"archive %@", [s tr_actionArgument]]]; }
@end

static NSWindow *gWin;
static Owner *gOwner;

static NSEvent *Event(unichar c, NSEventModifierFlags m)
{
  NSString *ch = [NSString stringWithCharacters: &c length: 1];
  return [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                      windowNumber: [gWin windowNumber] context: nil characters: ch
       charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
}

/* What a key sends, as "a, b"; "" for nothing. */
static NSString *Press(unichar c, NSEventModifierFlags m)
{
  [gOwner.sent removeAllObjects];
  BOOL took = [gWin performKeyEquivalent: Event(c, m)];
  NSString *s = [gOwner.sent componentsJoinedByString: @", "];
  if (took != ([s length] > 0)) return [NSString stringWithFormat: @"%@ (took %d)", s, took];
  return s;
}

/* What typing it sends: through -[NSWindow keyDown:], where gnustep-gui
   tries a key no view took again with Command. AppKit doesn't. */
static NSString *Type(unichar c, NSEventModifierFlags m)
{
  [gOwner.sent removeAllObjects];
  [NSApp sendEvent: Event(c, m)];
  return [gOwner.sent componentsJoinedByString: @", "];
}
#ifdef GNUSTEP
#define RETRIED(WHAT) WHAT
#else
#define RETRIED(WHAT) @""
#endif

static NSString *LoadError(NSString *src)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"e.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: nil options: nil error: &err] : nil;
  return b ? nil : [err localizedDescription] ?: @"";
}
static BOOL Says(NSString *src, NSString *what)
{
  NSString *e = LoadError(src);
  if (e == nil || [e rangeOfString: what].location == NSNotFound) { printf("     got: %s\n", [e UTF8String]); return NO; }
  return YES;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      const NSEventModifierFlags cmd = NSEventModifierFlagCommand, shift = NSEventModifierFlagShift,
        alt = NSEventModifierFlagOption, ctrl = NSEventModifierFlagControl;
      gOwner = [Owner new];
      gOwner.sent = [NSMutableArray array];
      Model *model = [Model new];
      model.on = YES;
      model.text = @"";
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column><button id=\"save\" no-outlet=\"yes\" key=\"s\" action=\"save:\" bind-hidden=\"away\" bind-enabled=\"on\">Save</button>"
        @"<button key=\"shift+S\" action=\"saveAs:\">Save as</button>"
        @"<box bind-hidden=\"away\"><column><button key=\"alt+f\" action=\"find:\">Find</button></column></box>"
        @"<button key=\"F5\" action=\"reload:\">Reload</button>"
        @"<button key=\"command+return\" action=\"go:\">Go</button>"
        @"<field id=\"f\" no-outlet=\"yes\" bind-value=\"text\"/>"
        @"<row id=\"narrow\" no-outlet=\"yes\" style=\"width: 500px\"><action-bar id=\"bar\" no-outlet=\"yes\" style=\"flex: 1\">"
        @"<button action=\"reply:\" arg=\"m1\" key=\"r\">Reply</button>"
        @"<button action=\"archive:\" arg=\"m1\" key=\"delete\">Archive</button></action-bar></row></column>"
        name: @"k.trellis" error: &err];
      TRLoadOptions *opts = [TRLoadOptions new];
      opts.dataContext = model;
      TRBoxView *b = d ? [TRLoader loadDocument: d owner: gOwner options: opts error: &err] : nil;
      if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: b];
      [b setFrame: NSMakeRect(0, 0, 600, 400)];
      [b layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];

      NSButton *save = (NSButton *)[TRLoader viewWithIdentifier: @"save" inView: b];
      Expect("Command is set, and Control isn't", ([save keyEquivalentModifierMask] & (cmd | ctrl)) == cmd);
      Expect("Command with the letter presses the button", [Press('s', cmd) isEqual: @"save"]);
      Expect("the letter alone doesn't", [Press('s', 0) isEqual: @""]);
      Expect("nor Control, nor Command and Alt", [Press('s', ctrl) isEqual: @""] && [Press('s', cmd | alt) isEqual: @""]);
      Expect("shift+ is another key", [Press('S', cmd | shift) isEqual: @"saveAs"]);
      Expect("alt+ goes with Command", [Press('f', cmd | alt) isEqual: @"find"] && [Press('f', alt) isEqual: @""]);
      Expect("a function key works alone", [Press(NSF5FunctionKey, NSEventModifierFlagFunction) isEqual: @"reload"]);
      Expect("command+return: not Return alone", [Press('\r', cmd) isEqual: @"go"] && [Press('\r', 0) isEqual: @""]);

      [gWin makeFirstResponder: nil];
      Expect("typed with nothing being edited: Command and the letter", [Type('s', cmd) isEqual: @"save"]);
      Expect("...the letter alone, which gnustep-gui tries with Command too", [Type('s', 0) isEqual: RETRIED(@"save")]);
      Expect("...so Delete, Alt and Return", [Type(NSDeleteFunctionKey, NSEventModifierFlagFunction) isEqual: RETRIED(@"archive m1")]
             && [Type('f', alt) isEqual: RETRIED(@"find")] && [Type('\r', 0) isEqual: RETRIED(@"go")]);
      Expect("...a key nothing has", [Type('q', 0) isEqual: @""]);

      NSTextField *f = (NSTextField *)[TRLoader viewWithIdentifier: @"f" inView: b];
      [gWin makeFirstResponder: f];
      [gOwner.sent removeAllObjects];
      [NSApp sendEvent: Event('s', 0)];
      Expect("typing the letter in a field types it", [[[f currentEditor] string] isEqual: @"s"] && [gOwner.sent count] == 0);
      Expect("...Delete too", [Type(NSDeleteFunctionKey, NSEventModifierFlagFunction) isEqual: @""]);
      Expect("Command with it still saves from there", [Press('s', cmd) isEqual: @"save"]);

      model.on = NO;
      Expect("a disabled button doesn't act", [Press('s', cmd) isEqual: @""]);
      model.on = YES;
      model.away = YES;
      [b layoutTrellis];
      Expect("nor a hidden one", [Press('s', cmd) isEqual: @""]);
      Expect("nor one in something hidden", [Press('f', cmd | alt) isEqual: @""]);
      model.away = NO;
      [b layoutTrellis];
      Expect("shown again, it does", [Press('s', cmd) isEqual: @"save"] && [Press('f', cmd | alt) isEqual: @"find"]);

      TRActionBar *bar = (TRActionBar *)[TRLoader viewWithIdentifier: @"bar" inView: b];
      Expect("an action bar's command, with its argument", [Press('r', cmd) isEqual: @"reply m1"] && [Press('r', 0) isEqual: @""]);
      [b setStyleDeclarations: @"width: 90px" forSubview: [TRLoader viewWithIdentifier: @"narrow" inView: b]];
      [b layoutTrellis];
      Expect("...under More too", [[bar trellisOverflowTitles] containsObject: @"Archive"]
             && [Press(NSDeleteFunctionKey, cmd | NSEventModifierFlagFunction) isEqual: @"archive m1"]);
      [bar setTrellisCommandsEnabled: NO forAction: @"reply:"];
      Expect("...not while it's disabled", [Press('r', cmd) isEqual: @""]);

      Expect("an unknown key", Says(@"<row><button key=\"enter\">x</button></row>", @"return, escape"));
      Expect("...in an action bar", Says(@"<row><action-bar><button key=\"\">x</button></action-bar></row>", @"return, escape"));
      Expect("shift+ with a digit", Says(@"<row><button key=\"shift+1\">x</button></row>", @"the character itself"));
      Expect("key= on a checkbox", Says(@"<row><checkbox key=\"s\">x</checkbox></row>", @"key= is for <button>"));
      Expect("key= on a menu button", Says(@"<row><button kind=\"menu\" key=\"s\"><item>x</item></button></row>", @"with an action"));
      Expect("+ is a key", LoadError(@"<row><button key=\"+\">x</button><button key=\"command++\">x</button></row>") == nil);
      [gWin close];

      /* In a window header, and in a dialog, its text area having the
         keyboard. */
      d = [TRMarkupDocument documentWithString:
        @"<column><window-header title=\"Notes\"><button key=\"n\" bind-hidden=\"away\" action=\"go:\">New</button></window-header>"
        @"<box style=\"height: 200px\"/><dialog id=\"ask\" no-outlet=\"yes\" title=\"Note\"><textarea id=\"note\" no-outlet=\"yes\" placeholder=\"Note\"/>"
        @"<button kind=\"secondary\">Cancel</button><button kind=\"primary\" key=\"command+return\" action=\"save:\">Save</button></dialog></column>"
        name: @"h.trellis" error: &err];
      b = d ? [TRLoader loadDocument: d owner: gOwner options: opts error: &err] : nil;
      if (b == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 600, 400) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: b];
      [b setFrame: NSMakeRect(0, 0, 600, 400)];
      [b layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      Expect("a window header's button", [Press('n', cmd) isEqual: @"go"] && [Press('n', 0) isEqual: @""]);
      model.away = YES;
      /* A header's item is a box of its own, laid out in the next turn. */
      [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
      Expect("...not hidden", [Press('n', cmd) isEqual: @""]);
      model.away = NO;
      TRDialog *ask = (TRDialog *)[TRLoader viewWithIdentifier: @"ask" inView: b];
      __block int ended = 0;
      [ask beginForWindow: gWin completion: ^(NSButton *p) { ended += p != nil; }];
      NSWindow *main = gWin;
      gWin = [[ask contentBox] window];
      NSTextView *note = (NSTextView *)[TRLoader viewWithIdentifier: @"note" inView: [ask contentBox]];
      Expect("the dialog's text area takes the keyboard", [gWin makeFirstResponder: note]);
      [gOwner.sent removeAllObjects];
      [gWin performKeyEquivalent: Event('\r', 0)];
      Expect("Return is the text area's", [gOwner.sent count] == 0 && ended == 0);
      Expect("command+return saves and ends the dialog", [Press('\r', cmd) isEqual: @"save"] && ended == 1);
      [main close];
      printf("BUTTON-KEY %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
