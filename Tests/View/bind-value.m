/* bind-value= (0.15, headless): a control and the model, both ways.
   - every control writes what docs/agents.md says, on its own change, and
     its action comes after the write;
   - typing leaves the field's delegate alone, and a change the model makes
     to a value (trimmed, say) shows when editing ends;
   - a value the model refuses isn't written: :state(invalid), an
     <entry-row>'s error, both gone with the next good value;
   - undo in a textarea writes the older text and registers nothing more;
   - a <virtual>'s rows write to their own item, and scrolling writes
     nothing;
   - what can't be written is a load error.
   Prints BINDVALUE OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRNode.h"
#import "TRVirtualBox.h"
#import "TRSwitch.h"
#import "TRTokenField.h"
#import "TRElementRegistry.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Item : NSObject
{ NSString *_name; }
@property (nonatomic, copy) NSString *name;
@property (nonatomic) int writes;
@end
@implementation Item
- (NSString *)name { return _name; }
- (void)setName:(NSString *)n { _name = [n copy]; _writes++; }
@end

@interface Model : NSObject
{ NSString *_subject; }
@property (nonatomic, copy) NSString *subject, *body, *colour, *size, *view, *plan;
@property (nonatomic, copy) NSArray *days, *to, *items;
@property (nonatomic) BOOL urgent, sound;
@property (nonatomic) double volume;
@property (nonatomic) NSInteger age;
@property (nonatomic) int writes;
@end
@implementation Model
- (NSString *)subject { return _subject; }
- (void)setSubject:(NSString *)s
{
  _writes++;
  _subject = [[s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]] copy];
}
- (BOOL)validateSubject:(id *)v error:(NSError **)e
{
  if (![*v isEqual: @"bad"]) return YES;
  if (e) *e = [NSError errorWithDomain: @"test" code: 1 userInfo: @{NSLocalizedDescriptionKey: @"Not that one"}];
  return NO;
}
/* Steps of 10. */
- (BOOL)validateVolume:(id *)v error:(NSError **)e { (void)e; *v = @(round([*v doubleValue] / 10) * 10); return YES; }
@end

@interface Owner : NSObject <NSTextFieldDelegate>
@property (nonatomic, strong) Model *model;
@property (nonatomic) int changes;
@property (nonatomic, strong) id seen;
@end
@implementation Owner
- (void)controlTextDidChange:(NSNotification *)n { (void)n; _changes++; }
- (void)urgentChanged:(id)sender { (void)sender; _seen = @(_model.urgent); }
@end

static void Turn(void)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 0.05];
  while ([until timeIntervalSinceNow] > 0)
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
}

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }
static NSString *Text(NSView *r, NSString *i) { return [(NSTextField *)V(r, i) stringValue]; }
static BOOL Is(id a, id b) { return a == b || [a isEqual: b]; }

static TRBoxView *Load(NSString *src, id owner, id m, NSError **err)
{
  /* The owner has no outlets. */
  src = [src stringByReplacingOccurrencesOfString: @" id=" withString: @" no-outlet=\"yes\" id="];
  src = [src stringByReplacingOccurrencesOfString: @"<template no-outlet=\"yes\"" withString: @"<template"];
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"v.trellis" error: err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = m;
  TRBoxView *b = d ? [TRLoader loadDocument: d owner: owner options: o error: err] : nil;
  if (b == nil && err && *err && owner) printf("     %s\n", [[*err localizedDescription] UTF8String]);
  [b setFrame: NSMakeRect(0, 0, 400, 600)];
  [b layoutTrellis];
  return b;
}

static NSWindow *Show(NSView *b)
{
  NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 600) styleMask: NSTitledWindowMask
                                              backing: NSBackingStoreBuffered defer: NO];
  [w setReleasedWhenClosed: NO];
  [w setContentView: b];
  [w makeKeyAndOrderFront: nil];
  Turn();
  return w;
}

/* Replaces a field's text as typing does. */
static void Type(NSWindow *w, NSView *f, NSString *s)
{
  [w makeFirstResponder: f];
  NSTextView *ed = [f isKindOfClass: [NSTextView class]] ? (NSTextView *)f : (NSTextView *)[(NSTextField *)f currentEditor];
  [ed setSelectedRange: NSMakeRange(0, [[ed string] length])];
  [ed insertText: s];
}

static void Act(NSView *v) { [(NSControl *)v sendAction: [(NSControl *)v action] to: [(NSControl *)v target]]; }

static void Controls(void)
{
  Owner *o = [Owner new];
  Model *m = o.model = [Model new];
  m.subject = @"one"; m.body = @"text"; m.colour = @"g"; m.size = @"L"; m.view = @"List"; m.plan = @"pro";
  m.days = @[ @"tue" ]; m.to = @[ @"ann" ]; m.volume = 20; m.age = 7; m.sound = YES;
  m.writes = 0;
  NSError *err = nil;
  TRBoxView *b = Load(@"<column style=\"align-items: flex-start\">"
    @"<style>.f { width: 150px; } .f:state(invalid) { width: 170px; }</style>"
    @"<field id=\"subject\" class=\"f\" bind-value=\"subject\"/>"
    @"<label id=\"echo\" bind=\"subject\"/>"
    @"<field id=\"age\" class=\"f\" bind-value=\"age\"/>"
    @"<textarea id=\"body\" bind-value=\"body\"/>"
    @"<tokens id=\"to\" bind-value=\"to\"/>"
    @"<checkbox id=\"urgent\" title=\"Urgent\" bind-value=\"urgent\" action=\"urgentChanged:\"/>"
    @"<switch id=\"sound\" bind-value=\"sound\"/>"
    @"<slider id=\"volume\" min=\"0\" max=\"100\" bind-value=\"volume\"/>"
    @"<popup id=\"colour\" bind-value=\"colour\"><item value=\"r\">Red</item><item value=\"g\">Green</item><item>Blue</item></popup>"
    @"<segmented id=\"size\" bind-value=\"size\"><item value=\"S\">Small</item><item value=\"L\">Large</item></segmented>"
    @"<segmented id=\"days\" tracking=\"any\" bind-value=\"days\"><item value=\"mon\">M</item><item value=\"tue\">T</item></segmented>"
    @"<row><radio id=\"free\" value=\"free\" title=\"Free\" bind-value=\"plan\"/><radio id=\"pro\" value=\"pro\" title=\"Pro\" bind-value=\"plan\"/></row>"
    @"</column>", o, m, &err);
  Expect("loads", b != nil);
  if (b == nil) return;
  NSPopUpButton *colour = (NSPopUpButton *)V(b, @"colour");
  NSSegmentedControl *size = (NSSegmentedControl *)V(b, @"size"), *days = (NSSegmentedControl *)V(b, @"days");
  NSButton *urgent = (NSButton *)V(b, @"urgent"), *freeB = (NSButton *)V(b, @"free"), *pro = (NSButton *)V(b, @"pro");
  TRSwitch *sound = (TRSwitch *)V(b, @"sound");
  NSSlider *volume = (NSSlider *)V(b, @"volume");
  NSTextView *body = (NSTextView *)V(b, @"body");
  Expect("starts with the model's values", [Text(b, @"subject") isEqual: @"one"] && [Text(b, @"age") isEqual: @"7"]
         && [[body string] isEqual: @"text"] && [[(TRTokenField *)V(b, @"to") tokens] isEqual: @[ @"ann" ]]
         && [[colour titleOfSelectedItem] isEqual: @"Green"] && [size selectedSegment] == 1 && [days isSelectedForSegment: 1]
         && ![days isSelectedForSegment: 0] && [sound isOn] && [volume doubleValue] == 20
         && [pro intValue] == 1 && [freeB intValue] == 0 && [urgent intValue] == 0);
  Expect("...and writes none back", m.writes == 0);

  NSWindow *w = Show(b);
  NSTextField *subject = (NSTextField *)V(b, @"subject");
  [subject setDelegate: o];
  Type(w, subject, @"two ");
  Expect("typing writes at once", [m.subject isEqual: @"two"] && [Text(b, @"echo") isEqual: @"two"]);
  Expect("...the text being typed stays", [[[subject currentEditor] string] isEqual: @"two "]);
  Expect("...and the app's delegate hears it", [subject delegate] == o && o.changes == 1);
  [w makeFirstResponder: nil];
  Turn();
  Expect("what the model made of it shows after editing", [Text(b, @"subject") isEqual: @"two"]);

  Type(w, subject, @"bad");
  [b layoutTrellis];
  Expect("a refused value isn't written, and the field is invalid", [m.subject isEqual: @"two"] && NSWidth([subject frame]) == 170);
  [w makeFirstResponder: nil];
  Turn();
  Expect("...and stays to be corrected", [Text(b, @"subject") isEqual: @"bad"]);
  Type(w, subject, @"good");
  [b layoutTrellis];
  Expect("a good one is written and clears it", [m.subject isEqual: @"good"] && NSWidth([subject frame]) == 150);
  [w makeFirstResponder: nil];
  Turn();
  m.subject = @"code";
  Turn();
  Expect("the model's own change shows", [Text(b, @"subject") isEqual: @"code"]);

  Type(w, V(b, @"age"), @"x");
  Expect("a number's field refuses letters", m.age == 7);
  Type(w, V(b, @"age"), @"42");
  Expect("...and writes a number", m.age == 42);

  [w makeFirstResponder: body];
  [[body undoManager] removeAllActions];
  Type(w, body, @"new text");
  Expect("a textarea writes", [m.body isEqual: @"new text"]);
  Turn();
  [[body undoManager] undo];
  Expect("undo writes the older text", [[body string] isEqual: @"text"] && [m.body isEqual: @"text"]);
  Expect("...in one step, with nothing more to undo", ![[body undoManager] canUndo] && [[body undoManager] canRedo]);

  [urgent performClick: nil];
  Expect("a checkbox writes a BOOL, before its action", m.urgent && Is(o.seen, @YES));
  m.urgent = NO;
  Turn();
  Expect("...and follows the model", [urgent intValue] == 0);
  [sound toggle];
  Expect("a switch writes", !m.sound);
  [volume setDoubleValue: 47];
  Act(volume);
  Expect("a slider writes, and shows the model's step", m.volume == 50 && [volume doubleValue] == 50);
  [colour selectItemAtIndex: 0];
  Act(colour);
  Expect("a popup writes the item's value=", [m.colour isEqual: @"r"]);
  [colour selectItemAtIndex: 2];
  Act(colour);
  Expect("...or its title", [m.colour isEqual: @"Blue"]);
  m.colour = @"nothing here";
  Turn();
  Expect("...and shows none for a value it hasn't", [colour indexOfSelectedItem] == -1);
  [size setSelectedSegment: 0];
  Act(size);
  Expect("a segmented control writes the value=", [m.size isEqual: @"S"]);
  [days setSelected: YES forSegment: 0];
  Act(days);
  Expect("...an array when any can be on", Is(m.days, (@[ @"mon", @"tue" ])));
  [freeB performClick: nil];
  Expect("a radio button writes its value=", [m.plan isEqual: @"free"] && [freeB intValue] == 1 && [pro intValue] == 0);
  m.plan = @"pro";
  Turn();
  Expect("...and the group follows the model", [freeB intValue] == 0 && [pro intValue] == 1);
  [w makeFirstResponder: nil];
  [w close];
}

static void EntryRow(void)
{
  Owner *o = [Owner new];
  Model *m = [Model new];
  m.subject = @"one";
  NSError *err = nil;
  TRBoxView *b = Load(@"<column><entry-row id=\"r\" label=\"Subject\" help=\"Short\"><field id=\"f\" bind-value=\"subject\"/></entry-row></column>", o, m, &err);
  Expect("a field in an entry row loads", b != nil);
  if (b == nil) return;
  NSWindow *w = Show(b);
  id row = V(b, @"r");
  Type(w, V(b, @"f"), @"bad");
  Expect("the entry row shows the model's reason", Is([row valueForKey: @"tr_entryRowInvalid"], @"Not that one"));
  Type(w, V(b, @"f"), @"fine");
  Expect("...until a good value", [[row valueForKey: @"tr_entryRowInvalid"] length] == 0);
  [w makeFirstResponder: nil];
  [w close];
}

static void Rows(void)
{
  Owner *o = [Owner new];
  Model *m = [Model new];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 300; i++)
    {
      Item *it = [Item new];
      it.name = [NSString stringWithFormat: @"item %d", i];
      it.writes = 0;
      [items addObject: it];
    }
  m.items = items;
  NSError *err = nil;
  TRBoxView *b = Load(@"<column style=\"align-items: stretch\"><virtual id=\"list\" items=\"items\" template=\"t\" style=\"height: 200px\">"
                      @"<template id=\"t\"><row style=\"height: 24px\"><field id=\"f\" bind-value=\"name\" style=\"width: 120px\"/></row></template></virtual></column>", o, m, &err);
  Expect("a bound list loads", b != nil);
  if (b == nil) return;
  NSWindow *w = Show(b);
  TRVirtualBox *vb = (TRVirtualBox *)V(b, @"list");
  [vb updateVirtualContent];
  NSView *r1 = [vb viewForItemAtIndex: 1];
  Expect("a row shows its item", [Text(r1, @"f") isEqual: @"item 1"]);
  if (r1 == nil) { [w close]; return; }
  Type(w, V(r1, @"f"), @"edited");
  Expect("typing in a row writes to its item only", [[items[1] name] isEqual: @"edited"] && [items[1] writes] == 1 && [items[0] writes] == 0);
  [w makeFirstResponder: nil];
  Turn();
  int before = 0, after = 0;
  for (Item *it in items) before += it.writes;
  NSScrollView *sv = vb;
  BOOL right = YES;
  for (int y = 0; y <= 6000; y += 700)
    {
      [[sv contentView] scrollToPoint: NSMakePoint(0, y)];
      [sv reflectScrolledClipView: [sv contentView]];
      [vb updateVirtualContent];
      Turn();
      NSInteger i = y / 24 + 2;
      NSView *r = i < 300 ? [vb viewForItemAtIndex: i] : nil;
      if (r && ![Text(r, @"f") isEqual: [items[i] name]]) right = NO;
    }
  for (Item *it in items) after += it.writes;
  Expect("scrolling writes nothing", before == after);
  Expect("...and reused rows show their items", right);
  [w close];
}

static void ExpectError(const char *what, NSString *body, NSString *want)
{
  NSError *err = nil;
  TRBoxView *b = Load([NSString stringWithFormat: @"<column>\n%@\n</column>", body], nil, [Model new], &err);
  NSString *msg = [err localizedDescription] ?: @"(loaded)";
  BOOL ok = b == nil && [msg rangeOfString: want].location != NSNotFound && [msg hasPrefix: @"v.trellis:2:"];
  if (!ok) printf("     got: %s\n", [msg UTF8String]);
  Expect(what, ok);
}

/* In a component a prop can't be written; its provider's object can. */
static void ComponentProps(void)   /* not Component: a macOS type */
{
  TRElementRegistry *r = [TRElementRegistry new];
  NSError *err = nil;
  BOOL reg = [r registerComponentsFromString:
    @"<components><component name=\"x-fixed\"><prop name=\"t\" type=\"string\"/><row><field bind-value=\"t\"/></row></component>"
    @"<component name=\"x-open\"><prop name=\"t\" type=\"string\"/><row><field id=\"f\" bind-value=\"subject\"/></row></component></components>"
    name: @"lib" error: &err];
  Expect("components register", reg);
  Model *m = [Model new];
  m.subject = @"one";
  [r setContextProvider: ^id (TRElementContext *c) { (void)c; return m; } forComponent: @"x-open"];
  TRLoadOptions *o = [TRLoadOptions new];
  o.registry = r;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: @"<column><x-fixed t=\"a\"/></column>" name: @"c" error: &err];
  err = nil;
  TRBoxView *b = [TRLoader loadDocument: d owner: nil options: o error: &err];
  Expect("a component's prop can't be written", b == nil && [[err localizedDescription] rangeOfString: @"props"].location != NSNotFound);
  d = [TRMarkupDocument documentWithString: @"<column><x-open t=\"a\"/></column>" name: @"c" error: &err];
  b = [TRLoader loadDocument: d owner: nil options: o error: &err];
  NSArray *row = [[[b subviews] firstObject] subviews];
  NSWindow *w = b ? Show(b) : nil;
  if (w) Type(w, [row firstObject], @"in a component");
  Expect("...but its provider's object can", [m.subject isEqual: @"in a component"]);
  [w makeFirstResponder: nil];
  [w close];
}

int main(void)
{
  @autoreleasepool {
    [NSApplication sharedApplication];
    Controls();
    EntryRow();
    Rows();
    ComponentProps();
    ExpectError("a label has no value to write", @"<label bind-value=\"subject\"/>", @"no value to write");
    ExpectError("a negated path", @"<checkbox title=\"x\" bind-value=\"!urgent\"/>", @"isn't a key path");
    ExpectError("bind= beside it", @"<field bind=\"subject\" bind-value=\"subject\"/>", @"one-way form");
    ExpectError("format= beside it", @"<field format=\"%@\" bind-value=\"subject\"/>", @"format= is one way");
    ExpectError("a momentary segmented", @"<segmented tracking=\"momentary\" items=\"A, B\" bind-value=\"size\"/>", @"keeps no selection");
    /* Views and writers go together: a change afterwards does nothing. */
    Model *m = [Model new];
    @autoreleasepool { NSError *e = nil; Load(@"<column><field bind-value=\"subject\"/></column>", [Owner new], m, &e); }
    m.subject = @"later";
    Turn();
    Expect("a change after the view has gone is harmless", YES);
  }
  printf("%s\n", gFail ? "BINDVALUE FAIL" : "BINDVALUE OK");
  return gFail != 0;
}
