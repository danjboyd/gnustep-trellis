/* A field in a list's row while its list is read again (headless, 0.23):
   what a person is typing stays, with the cursor, while the item comes back
   with the value it had when the typing began; another value shows.
   <field>, <textarea> and a number, with bind= and bind-value=, in
   <virtual>, <table> and <each>. Prints FIELDROWS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import <objc/runtime.h>

static int gFail = 0;
static void Expect(NSString *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", [what UTF8String]);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface KeyWindow : NSWindow
@end
@implementation KeyWindow
- (BOOL)canBecomeKeyWindow { return YES; }
@end

@interface Item : NSObject
@property (nonatomic, copy) NSString *key;
@property (nonatomic, strong) id name;   /* text, or a number */
@property (nonatomic) BOOL open;
@end
@implementation Item
@end

@interface Model : NSObject
@property (nonatomic, copy) NSArray *rows;
@end
@implementation Model
@end

static NSWindow *gWin;
static TRBoxView *gRoot;
static Model *gM;

static Item *New(NSString *key, id name)
{
  Item *t = [Item new];
  t.key = key;
  t.name = name;
  t.open = YES;
  return t;
}
static NSArray *Rows(BOOL numbers)
{
  NSMutableArray *a = [NSMutableArray array];
  for (int i = 0; i < 5; i++) [a addObject: New([NSString stringWithFormat: @"k%d", i], numbers ? (id)@(i) : (id)[NSString stringWithFormat: @"name %d", i])];
  return a;
}
static void Turn(void)
{
  [gRoot layoutTrellis];
  [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.03]];
  [gRoot layoutTrellis];
}
static NSString *TextOf(NSView *v)
{
  if ([v isKindOfClass: [NSTextView class]]) return [(NSTextView *)v string];
  NSText *ed = [(NSTextField *)v currentEditor];
  return ed ? [ed string] : [(NSTextField *)v stringValue];
}
static NSView *Find(NSView *v, NSString *text)
{
  BOOL types = [v isKindOfClass: [NSTextField class]] ? [(NSTextField *)v isEditable]
    : [v isKindOfClass: [NSTextView class]] && ![(NSTextView *)v isFieldEditor];
  if (types) return [TextOf(v) isEqual: text] ? v : nil;
  for (NSView *s in [v subviews]) { NSView *f = Find(s, text); if (f) return f; }
  return nil;
}
static BOOL Load(NSString *list, NSString *field, NSArray *rows)
{
  gM = [Model new];
  gM.rows = rows;
  NSString *src = [list isEqual: @"virtual"]
      ? [NSString stringWithFormat: @"<column><virtual items=\"rows\" key=\"key\" estimated-size=\"40\" height=\"250\"><template id=\"r\"><row>%@</row></template></virtual></column>", field]
    : [list isEqual: @"table"]
      ? [NSString stringWithFormat: @"<column><table items=\"rows\" key=\"key\" style=\"height: 250px\"><table-column id=\"a\" title=\"A\" width=\"200\"><template><row>%@</row></template></table-column></table></column>", field]
    : [NSString stringWithFormat: @"<column><each items=\"rows\" key=\"key\"><row>%@</row></each></column>", field];
  NSError *e = nil;
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = gM;
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"f.trellis" error: &e];
  TRBoxView *root = d ? [TRLoader loadDocument: d owner: gM options: o error: &e] : nil;
  if (root == nil) { Expect([@"load: " stringByAppendingString: [e localizedDescription]], NO); return NO; }
  [gWin makeFirstResponder: nil];
  gRoot = root;
  [gWin setContentView: gRoot];
  [gRoot setFrame: NSMakeRect(0, 0, 400, 300)];
  [gWin makeKeyAndOrderFront: nil];
  Turn();
  return YES;
}
/* Types over the text, and leaves the cursor after the first letter. */
static NSTextView *Type(NSView *v, NSString *text)
{
  [gWin makeFirstResponder: v];
  NSTextView *ed = (NSTextView *)[gWin firstResponder];
  if (![ed isKindOfClass: [NSTextView class]]) { Expect(@"the field takes the keyboard", NO); return nil; }
  [ed setSelectedRange: NSMakeRange(0, [[ed string] length])];
  [ed insertText: text];
  [ed setSelectedRange: NSMakeRange(1, 0)];
  return ed;
}
/* Being typed in still, with this text, and the cursor where it was. */
static BOOL Typing(NSView *v, NSString *text)
{
  NSTextView *ed = (NSTextView *)[gWin firstResponder];
  BOOL his = ed == (id)v || ([ed isKindOfClass: [NSTextView class]] && (id)[ed delegate] == (id)v);
  BOOL ok = his && [[ed string] isEqual: text] && NSEqualRanges([ed selectedRange], NSMakeRange(1, 0));
  if (!ok) printf("     the field's %s, [%s], cursor %s\n", his ? "edited" : "not edited", [TextOf(v) UTF8String],
                  his ? [NSStringFromRange([ed selectedRange]) UTF8String] : "none");
  return ok;
}

/* What Trellis remembers of edits: its TRTyping objects, as they're made. */
static NSMutableArray *gTypings;
static IMP gInit;
static id Made(id self, SEL _cmd, NSView *v)
{
  id t = ((id (*)(id, SEL, NSView *))gInit)(self, _cmd, v);
  if (t) [gTypings addObject: t];
  return t;
}
static int Remembered(void)
{
  int n = 0;
  Ivar had = class_getInstanceVariable(NSClassFromString(@"TRTyping"), "had");
  for (id t in gTypings) if (object_getIvar(t, had) != nil) n++;
  return n;
}
int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      gWin = [[KeyWindow alloc] initWithContentRect: NSMakeRect(50, 50, 400, 300) styleMask: NSTitledWindowMask backing: NSBackingStoreBuffered defer: NO];
      [gWin setReleasedWhenClosed: NO];
      NSArray *kinds = @[
        @[ @"<field bind=>", @"<field no-outlet=\"yes\" bind=\"name\" style=\"width: 150px\"/>", @"one-way" ],
        @[ @"<field bind-value=>", @"<field no-outlet=\"yes\" bind-value=\"name\" style=\"width: 150px\"/>", @"both" ],
        @[ @"<textarea bind=>", @"<textarea no-outlet=\"yes\" bind=\"name\" style=\"width: 150px; height: 30px\"/>", @"one-way" ],
        @[ @"<textarea bind-value=>", @"<textarea no-outlet=\"yes\" bind-value=\"name\" style=\"width: 150px; height: 30px\"/>", @"both" ],
        @[ @"<field> in an <if>", @"<if test=\"open\"><field no-outlet=\"yes\" bind=\"name\" style=\"width: 150px\"/></if>", @"one-way" ],
      ];
      for (NSString *list in @[ @"virtual", @"table", @"each" ])
        for (NSArray *kind in kinds)
          {
            BOOL both = [kind[2] isEqual: @"both"];
            NSString *what = [NSString stringWithFormat: @"%@, %@", list, kind[0]];
            NSArray *cases = @[ @"the same items", @"one added above", @"new objects, same keys", @"new objects, one added above", @"new objects, twice" ];
            for (NSUInteger c = 0; c < [cases count]; c++)
              {
                if (!Load(list, kind[1], Rows(NO))) continue;
                NSView *v = Find(gRoot, @"name 1");
                Type(v, @"xyz");
                Turn();
                NSArray *a = c >= 2 ? Rows(NO) : gM.rows;
                gM.rows = c == 1 || c == 3 ? [@[ New(@"new", @"new") ] arrayByAddingObjectsFromArray: a] : [a copy];
                Turn();
                if (c == 4) { gM.rows = Rows(NO); Turn(); }
                Expect([NSString stringWithFormat: @"%@, %@: what's typed stays", what, cases[c]], Typing(v, @"xyz"));
                Item *mine = nil;
                for (Item *t in gM.rows) if ([t.key isEqual: @"k1"]) mine = t;
                [gWin makeFirstResponder: nil];
                Turn();
                if (both) Expect(@"...and is the item's at the end", [mine.name isEqual: @"xyz"] && [TextOf(v) isEqual: @"xyz"]);
              }

            /* Another value than the typing began with shows. */
            if (Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                Type(v, @"xyz");
                NSArray *a = Rows(NO);
                ((Item *)a[1]).name = @"other";
                gM.rows = a;
                Turn();
                Expect([what stringByAppendingString: @", another value: it shows"], [TextOf(v) isEqual: @"other"]);
                [gWin makeFirstResponder: nil];
                Turn();
                Expect(@"...and stays", [TextOf(v) isEqual: @"other"] && [((Item *)a[1]).name isEqual: @"other"]);
              }
            /* The app has the text already, and its list is read again. */
            if (Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                Type(v, @"xyz");
                NSArray *a = Rows(NO);
                ((Item *)a[1]).name = @"xyz";
                gM.rows = a;
                Turn();
                Expect([what stringByAppendingString: @", saved and read again: the cursor stays"], Typing(v, @"xyz"));
                NSTextView *ed = (NSTextView *)[gWin firstResponder];
                [ed insertText: @"w"];
                [ed setSelectedRange: NSMakeRange(1, 0)];
                a = Rows(NO);
                ((Item *)a[1]).name = @"xyz";
                gM.rows = a;
                Turn();
                Expect(@"...and what's typed after that", Typing(v, @"xwyz"));
              }
            /* It saves at every key, and an older text comes back late. */
            if (Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                NSTextView *ed = Type(v, @"x");
                [ed setSelectedRange: NSMakeRange(1, 0)];
                [ed insertText: @"y"];
                [ed insertText: @"z"];
                [ed setSelectedRange: NSMakeRange(1, 0)];
                NSArray *a = nil;
                for (NSString *late in @[ @"x", @"xy" ])
                  {
                    a = Rows(NO);
                    ((Item *)a[1]).name = late;
                    gM.rows = a;
                    Turn();
                    Expect([NSString stringWithFormat: @"%@, an older text comes back, \"%@\": what's typed stays", what, late], Typing(v, @"xyz"));
                  }
                [gWin makeFirstResponder: nil];
                Turn();
                if (both) Expect(@"...and is the item's at the end", [((Item *)a[1]).name isEqual: @"xyz"] && [TextOf(v) isEqual: @"xyz"]);
                /* That was the last edit's. */
                [gWin makeFirstResponder: v];
                ed = (NSTextView *)[gWin firstResponder];
                [ed setSelectedRange: NSMakeRange([[ed string] length], 0)];
                [ed insertText: @"!"];
                a = Rows(NO);
                ((Item *)a[1]).name = @"xy";
                gM.rows = a;
                Turn();
                /* One-way, this edit began with what came back last. */
                if (both) Expect(@"...in the next edit that text is another value, and shows", [TextOf(v) isEqual: @"xy"]);
              }
            /* The same objects: an older text set on one, and the first. */
            if (both && ![list isEqual: @"each"] && Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                NSTextView *ed = Type(v, @"x");
                [ed setSelectedRange: NSMakeRange(1, 0)];
                [ed insertText: @"y"];
                [ed setSelectedRange: NSMakeRange(1, 0)];
                Item *t = gM.rows[1];
                t.name = @"x";
                gM.rows = [gM.rows copy];
                Turn();
                Expect([what stringByAppendingString: @", an older text set on the same object: what's typed stays"], Typing(v, @"xy"));
                [gWin makeFirstResponder: nil];
                Turn();
                Expect(@"...and is the item's at the end", [t.name isEqual: @"xy"]);
                Type(v, @"q");
                t.name = @"xy";
                gM.rows = [gM.rows copy];
                Turn();
                Expect(@"...set back to what it was: that shows", [TextOf(v) isEqual: @"xy"]);
              }
            /* Focused, nothing typed. */
            if (Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                [gWin makeFirstResponder: v];
                NSArray *a = Rows(NO);
                ((Item *)a[1]).name = @"other";
                gM.rows = a;
                Turn();
                Expect([what stringByAppendingString: @", nothing typed: the new value shows"], [TextOf(v) isEqual: @"other"]);
              }
            /* Cleared: one-way, only the field is empty. */
            if (Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                NSTextView *ed = Type(v, @"x");
                [ed setString: @""];
                [ed didChangeText];
                gM.rows = Rows(NO);
                Turn();
                Expect([what stringByAppendingString: @", cleared: stays empty while it's edited"], [TextOf(v) isEqual: @""]);
                gM.rows = Rows(NO);
                Turn();
                [gWin makeFirstResponder: nil];
                Turn();
                if (both) Expect(@"...and the item's is empty at the end", [((Item *)gM.rows[1]).name isEqual: @""]);
              }
            /* After the edit, a one-way field is the item's again. */
            if (!both && Load(list, kind[1], Rows(NO)))
              {
                NSView *v = Find(gRoot, @"name 1");
                Type(v, @"xyz");
                [gWin makeFirstResponder: nil];
                gM.rows = Rows(NO);
                Turn();
                Expect([what stringByAppendingString: @", after the edit: the item's value"], [TextOf(v) isEqual: @"name 1"]);
              }
          }

      /* The app aborts an edit, which sends nothing: a later value shows. */
      for (NSString *list in @[ @"virtual", @"table", @"each" ])
        if (Load(list, kinds[0][1], Rows(NO)))
          {
            NSView *v = Find(gRoot, @"name 1");
            Type(v, @"xyz");
            [(NSControl *)v abortEditing];
            NSArray *a = Rows(NO);
            ((Item *)a[1]).name = @"xyz";
            [(NSTextField *)v setStringValue: @"name 1"];
            gM.rows = a;
            Turn();
            Expect([list stringByAppendingString: @", an edit aborted by the app: then a new value shows"], [TextOf(v) isEqual: @"xyz"]);
          }

      /* Nothing is remembered once an edit is over, however it ends. */
      gTypings = [NSMutableArray array];
      Method init = class_getInstanceMethod(NSClassFromString(@"TRTyping"), @selector(initWithView:));
      gInit = init ? method_setImplementation(init, (IMP)Made) : NULL;
      for (NSString *list in @[ @"virtual", @"table", @"each" ])
        for (int k = 0; init != NULL && k < 4; k++)
          for (int how = 0; how < 4; how++)
            {
              [gTypings removeAllObjects];
              if (!Load(list, kinds[k][1], Rows(NO))) continue;
              Type(Find(gRoot, @"name 1"), @"xyz");
              int during = Remembered();
              NSMutableArray *a = [gM.rows mutableCopy];
              if (how == 0) [gWin makeFirstResponder: nil];
              if (how == 1) { [a removeObjectAtIndex: 1]; gM.rows = a; }
              if (how == 2) gM.rows = @[];
              if (how == 3) { ((Item *)a[1]).key = @"another"; gM.rows = a; }
              Turn();
              int after = Remembered();
              if (during != 1 || after != 0) printf("     %d while it's edited, %d after\n", during, after);
              Expect([NSString stringWithFormat: @"%@, %@, %@: nothing is remembered", list, kinds[k][0],
                      @[ @"left", @"its item removed", @"the list emptied", @"another key" ][how]], during == 1 && after == 0);
            }
      Expect(@"what it remembers can be looked at", init != NULL);
      if (init) method_setImplementation(init, gInit);

      /* A number, half typed: the item refuses it, and the field keeps it. */
      for (NSString *list in @[ @"virtual", @"table", @"each" ])
        for (int fresh = 0; fresh < 2; fresh++)
          {
            if (!Load(list, kinds[1][1], Rows(YES))) continue;
            NSView *v = Find(gRoot, @"1");
            NSTextView *ed = Type(v, @"1.5e");
            gM.rows = fresh ? Rows(YES) : [gM.rows copy];
            Turn();
            Expect([NSString stringWithFormat: @"%@, half a number, %@: stays", list, fresh ? @"new objects" : @"the same items"], Typing(v, @"1.5e"));
            [ed setSelectedRange: NSMakeRange(4, 0)];
            [ed insertText: @"1"];
            Expect(@"...and is the item's when it's whole", [((Item *)gM.rows[1]).name isEqual: @15]);
          }

      /* A password is kept nowhere but in its field: the item's shows. */
      if (Load(@"each", @"<field no-outlet=\"yes\" secure=\"yes\" bind=\"name\" style=\"width: 150px\"/>", Rows(NO)))
        {
          NSView *v = Find(gRoot, @"name 1");
          Expect(@"a password field is found", [v isKindOfClass: [NSSecureTextField class]]);
          Type(v, @"xyz");
          gM.rows = Rows(NO);
          Turn();
          Expect(@"a password field shows its item's value again", [TextOf(v) isEqual: @"name 1"]);
        }
      [gWin close];
    }
  printf(gFail ? "FIELDROWS FAIL (%d)\n" : "FIELDROWS OK\n", gFail);
  return gFail != 0;
}
