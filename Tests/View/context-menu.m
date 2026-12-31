/* <menu> and menu= (0.18, headless): the nearest one, its items, their
   argument from the element or its row, the owner's validation; opened by
   a right click and by the Menu key and Shift+F10; load errors.
   Prints CONTEXT-MENU OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTableView.h"
#import "TRVirtualBox.h"
#import "TRContextMenu.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

@interface Owner : NSObject
@property (nonatomic, strong) NSMutableArray *sent;
@property (nonatomic) BOOL locked;
@property (nonatomic, strong) NSView *seen;
@end
@implementation Owner
- (void)note:(NSString *)what from:(id)s
{
  [_sent addObject: [NSString stringWithFormat: @"%@ %@", what, [s tr_actionArgument]]];
  self.seen = [TRContextMenu clickedView];
}
- (void)open:(id)s { [self note: @"open" from: s]; }
- (void)remove:(id)s { [self note: @"remove" from: s]; }
- (void)help:(id)s { [self note: @"help" from: s]; }
- (BOOL)validateMenuItem:(NSMenuItem *)i { return !(_locked && sel_isEqual([i action], @selector(remove:))); }
@end

static NSWindow *gWin;
static Owner *gOwner;
static TRBoxView *gRoot;
static NSView *V(NSString *i) { return [TRLoader viewWithIdentifier: i inView: gRoot]; }

/* The menu a click opened. Under GNUstep it's caught, not shown (it
   would track the mouse); on Cocoa it opens, and is closed at once. */
static NSMenu *gShown;
static int gOpened;
#ifdef GNUSTEP
static void Caught(id self, SEL _cmd, NSMenu *m, NSEvent *e, NSView *v)
{
  (void)self; (void)_cmd; (void)e; (void)v;
  gShown = m;
  gOpened++;
}
#else
@interface Closer : NSObject
@end
@implementation Closer
- (void)opened:(NSNotification *)n
{
  gShown = [n object];
  gOpened++;
  [gShown performSelector: @selector(cancelTrackingWithoutAnimation) withObject: nil afterDelay: 0
                  inModes: @[ NSEventTrackingRunLoopMode, NSRunLoopCommonModes ]];
}
@end
#endif

static NSEvent *Mouse(NSEventType t, NSView *v, NSEventModifierFlags m)
{
  NSPoint p = [v convertPoint: NSMakePoint(NSMidX([v bounds]), NSMidY([v bounds])) toView: nil];
  return [NSEvent mouseEventWithType: t location: p modifierFlags: m timestamp: 0 windowNumber: [gWin windowNumber]
                             context: nil eventNumber: 0 clickCount: 1 pressure: 1];
}
static NSMenu *RightClick(NSView *v)
{
  gShown = nil;
  [gWin sendEvent: Mouse(NSRightMouseDown, v, 0)];
  return gShown;
}
static NSString *Titles(NSMenu *m)
{
  NSMutableArray *a = [NSMutableArray array];
  for (NSMenuItem *i in [m itemArray]) [a addObject: [i isSeparatorItem] ? @"-" : [i title]];
  return m ? [a componentsJoinedByString: @","] : @"none";
}
static NSString *Choose(NSMenu *m, NSInteger i)
{
  [gOwner.sent removeAllObjects];
  if (m) [m performActionForItemAtIndex: i];
  return [gOwner.sent componentsJoinedByString: @","];
}

static BOOL Key(unichar c, NSEventModifierFlags m)
{
  NSString *ch = [NSString stringWithCharacters: &c length: 1];
  NSEvent *e = [NSEvent keyEventWithType: NSKeyDown location: NSZeroPoint modifierFlags: m timestamp: 0
                            windowNumber: [gWin windowNumber] context: nil characters: ch
             charactersIgnoringModifiers: ch isARepeat: NO keyCode: 0];
  if ([gWin performKeyEquivalent: e]) return YES;
  [gWin sendEvent: e];
  return NO;
}

static BOOL Says(NSString *body, NSString *what)
{
  NSError *err = nil;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: [NSString stringWithFormat: @"<column>%@</column>", body] name: @"e.trellis" error: &err];
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: [Owner new] options: nil error: &err] : nil;
  NSString *e = b ? @"no error" : [err localizedDescription];
  if ([e rangeOfString: what].location == NSNotFound) { printf("     got: %s\n", [e UTF8String]); return NO; }
  return YES;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
#ifdef GNUSTEP
      method_setImplementation(class_getClassMethod([NSMenu class], @selector(popUpContextMenu:withEvent:forView:)), (IMP)Caught);
#else
      Closer *closer = [Closer new];
      [[NSNotificationCenter defaultCenter] addObserver: closer selector: @selector(opened:)
                                                   name: NSMenuDidBeginTrackingNotification object: nil];
#endif
      gOwner = [Owner new];
      gOwner.sent = [NSMutableArray array];
      Model *model = [Model new];
      model.rows = @[ @{ @"id": @"a", @"name": @"One" }, @{ @"id": @"b", @"name": @"Two" } ];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString:
        @"<column id=\"root\" no-outlet=\"yes\" menu=\"page\"><menu id=\"page\"><item action=\"help:\">Help</item></menu>"
        @"<menu id=\"row\"><item action=\"open:\" key=\"command+return\">Open</item><separator/>"
        @"<item action=\"remove:\" icon=\"close\">Remove</item><item action=\"open:\" arg=\"all\">Open all</item>"
        @"<item enabled=\"no\">Archived</item></menu>"
        @"<row id=\"card\" no-outlet=\"yes\" menu=\"row\" arg=\"card-1\" style=\"height: 30px\"><label id=\"in\" no-outlet=\"yes\">In a row</label></row>"
        @"<row><label id=\"plain\" no-outlet=\"yes\" menu=\"row\" data-key=\"k7\">A label of its own</label><label id=\"other\" no-outlet=\"yes\">Another</label></row>"
        @"<column id=\"list\" no-outlet=\"yes\"><each items=\"rows\" key=\"id\"><row menu=\"row\" style=\"height: 24px\"><label bind=\"name\"/></row></each></column>"
        @"<table id=\"table\" no-outlet=\"yes\" items=\"rows\" key=\"id\" menu=\"row\" style=\"height: 90px\">"
        @"<table-column id=\"n\" title=\"Name\" width=\"flex\" bind=\"name\"/></table>"
        @"<button id=\"b\" no-outlet=\"yes\" action=\"help:\" menu=\"row\" arg=\"btn\">Button</button><field id=\"f\" no-outlet=\"yes\" menu=\"row\"/></column>"
        name: @"m.trellis" error: &err];
      TRLoadOptions *opts = [TRLoadOptions new];
      opts.dataContext = model;
      gRoot = d ? [TRLoader loadDocument: d owner: gOwner options: opts error: &err] : nil;
      if (gRoot == nil) { printf("FAIL load: %s\n", [[err localizedDescription] UTF8String]); return 1; }
      gWin = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 500, 500) styleMask: NSWindowStyleMaskTitled
                                           backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      [gWin setContentView: gRoot];
      [gRoot setFrame: NSMakeRect(0, 0, 500, 500)];
      [gRoot layoutTrellis];
      [gWin makeKeyAndOrderFront: nil];
      TRTableView *t = (TRTableView *)V(@"table");
      [t.bodyView updateVirtualContent];
      [t layoutTrellis];

      Expect("a <menu> has no view", [[gRoot subviews] count] == 6);
      NSMenu *m = RightClick(V(@"in"));
      Expect("a right click on what's in an element opens its menu", [Titles(m) isEqual: @"Open,-,Remove,Open all,Archived"]);
      Expect("an item's action, with the element's arg=", [Choose(m, 0) isEqual: @"open card-1"]);
      Expect("...and what was clicked", gOwner.seen == V(@"in"));
      Expect("an item's own arg= goes first", [Choose(m, 3) isEqual: @"open all"]);
      NSMenuItem *first = (NSMenuItem *)[m itemAtIndex: 0];
      Expect("key= shows, with Command", [[first keyEquivalent] isEqual: @"\r"]
             && ([first keyEquivalentModifierMask] & NSEventModifierFlagCommand));
      Expect("icon= is its image", [[m itemAtIndex: 2] image] != nil && [first image] == nil);
      [m update];
      Expect("enabled=\"no\" stays off", ![[m itemAtIndex: 4] isEnabled] && [[m itemAtIndex: 2] isEnabled]);
      gOwner.locked = YES;
      m = RightClick(V(@"in"));
      [m update];
      Expect("the owner's -validateMenuItem: is asked", ![[m itemAtIndex: 2] isEnabled] && [[m itemAtIndex: 0] isEnabled]);
      gOwner.locked = NO;

      Expect("a label's own, with its data-key=", [Choose(RightClick(V(@"plain")), 0) isEqual: @"open k7"]);
      Expect("beside it: the menu of what's around", [Titles(RightClick(V(@"other"))) isEqual: @"Help"]);
      NSArray *copies = [V(@"list") subviews];
      Expect("in an <each>: the row's key", [Choose(RightClick(copies[0]), 0) isEqual: @"open a"]
             && [Choose(RightClick([copies[1] subviews][0]), 0) isEqual: @"open b"]);
      model.rows = [model.rows arrayByAddingObject: @{ @"id": @"c", @"name": @"Three" }];
      [gRoot layoutTrellis];
      copies = [V(@"list") subviews];
      Expect("...a row that came later", [copies count] == 3 && [Choose(RightClick(copies[2]), 0) isEqual: @"open c"]);
      [t.bodyView updateVirtualContent];
      [t layoutTrellis];
      NSView *r1 = [t.bodyView viewForItemAtIndex: 1];
      Expect("a table's: the clicked row's key, selection as it was",
             [Choose(RightClick(r1), 2) isEqual: @"remove b"] && t.selectedRow == NSNotFound);
      Expect("a button's", [Choose(RightClick(V(@"b")), 0) isEqual: @"open btn"]);
#ifdef GNUSTEP
      gShown = nil;
      [NSApp postEvent: Mouse(NSLeftMouseUp, V(@"in"), NSEventModifierFlagControl) atStart: NO];
      [gWin sendEvent: Mouse(NSLeftMouseDown, V(@"in"), NSEventModifierFlagControl)];
      Expect("a Ctrl-click doesn't, under GNUstep", gShown == nil);

      /* From the keyboard. */
      [gOwner.sent removeAllObjects];
      [gWin makeFirstResponder: t];
      [t clickRow: 1 count: 1];
      Key(NSMenuFunctionKey, 0);
      Expect("the Menu key opens it: Down goes past the separator", Key(NSDownArrowFunctionKey, 0) && [gOwner.sent count] == 0);
      Expect("...Return chooses, for the row with the keyboard", Key('\r', 0) && [[gOwner.sent componentsJoinedByString: @","] isEqual: @"remove b"]);
      Expect("...and then it's closed", !Key('x', 0));
      [gOwner.sent removeAllObjects];
      Key(NSF10FunctionKey, NSEventModifierFlagShift);
      Expect("Shift+F10 too; Escape closes it", Key(0x1b, 0) && [gOwner.sent count] == 0 && !Key('x', 0));
      Key(NSF10FunctionKey, 0);
      Expect("F10 alone doesn't", !Key('x', 0));
      Key(NSMenuFunctionKey, 0);
      [gWin makeFirstResponder: V(@"b")];
      [[NSNotificationCenter defaultCenter] postNotificationName: NSWindowDidUpdateNotification object: gWin];
      Expect("the keyboard going elsewhere closes it", !Key('x', 0));
      [gWin makeFirstResponder: V(@"f")];
      Key(NSMenuFunctionKey, 0);
      Expect("text being edited keeps its own", !Key('\t', 0));
      [gWin makeFirstResponder: V(@"f")];
      Key(NSF10FunctionKey, NSEventModifierFlagShift);
      Expect("...with Shift+F10 too", !Key('\t', 0));
      gOwner.locked = YES;
      [gOwner.sent removeAllObjects];
      [gWin makeFirstResponder: t];
      Key(NSMenuFunctionKey, 0);
      Key(NSDownArrowFunctionKey, 0);
      Key('\r', 0);
      Expect("the keyboard goes past what the owner turned off", [[gOwner.sent componentsJoinedByString: @","] isEqual: @"open all"]);
      gOwner.locked = NO;
#else
      gShown = nil;
      gOpened = 0;
      [NSApp postEvent: Mouse(NSLeftMouseUp, V(@"in"), NSEventModifierFlagControl) atStart: NO];
      [gWin sendEvent: Mouse(NSLeftMouseDown, V(@"in"), NSEventModifierFlagControl)];
      printf("     opened %d times: %s\n", gOpened, [Titles(gShown) UTF8String]);
      Expect("macOS: a Ctrl-click opens it, once", gOpened == 1 && [Choose(gShown, 0) isEqual: @"open card-1"]);
      [gWin makeFirstResponder: t];
      [t clickRow: 1 count: 1];
      gShown = nil;
      gOpened = 0;
      Key(NSF10FunctionKey, NSEventModifierFlagShift);
      printf("     opened %d times: %s\n", gOpened, [Titles(gShown) UTF8String]);
      Expect("macOS: Shift+F10 opens it, for the row with the keyboard", gOpened == 1 && [Choose(gShown, 2) isEqual: @"remove b"]);
#endif

      Expect("no such menu", Says(@"<row menu=\"x\"/>", @"no <menu> here has that id"));
      Expect("a menu with no id", Says(@"<menu><item action=\"open:\">x</item></menu>", @"needs an id="));
      Expect("...with no items", Says(@"<menu id=\"m\"/>", @"has no <item>s"));
      Expect("...with something else in it", Says(@"<menu id=\"m\"><label>x</label></menu>", @"not <label>"));
      Expect("...an item that does nothing", Says(@"<menu id=\"m\"><item>x</item></menu>", @"needs action="));
      Expect("...a bad key", Says(@"<menu id=\"m\"><item action=\"open:\" key=\"enter\">x</item></menu>", @"return, escape"));
      Expect("...somewhere else", Says(@"<scroll><menu id=\"m\"><item action=\"open:\">x</item></menu></scroll>", @"goes directly in"));
      Expect("an action the owner lacks", Says(@"<menu id=\"m\"><item action=\"fly:\">x</item></menu><row menu=\"m\"/>", @"does not implement -fly:"));
      [gWin close];
      printf("CONTEXT-MENU %s\n", gFail ? "FAIL" : "OK");
    }
  return gFail != 0;
}
