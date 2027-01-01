/* A box hidden and shown again (bind-hidden=), in two windows with the
   same ids (PerformanceDashboard): the field that had the keyboard has it
   again, with its selection, unless something else has taken it; a kept
   NSTextView is as tall as its box says, however much text it has.
   Prints HIDESHOW OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Data : NSObject
@property (nonatomic, copy) NSString *title;
@property (nonatomic) BOOL hide;
@end
@implementation Data
@end

@interface Win : NSObject
{
@public
  NSWindow *w; TRBoxView *box; Data *d; NSTextField *name, *other; NSTextView *notes;
}
@end
@implementation Win
- (void)hide:(BOOL)on { d.hide = on; [box layoutTrellis]; }
- (void)turn { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]; }
- (void)type:(NSString *)s
{
  for (NSUInteger i = 0; i < [s length]; i++)
    {
      NSString *c = [s substringWithRange: NSMakeRange(i, 1)];
      [w sendEvent: [NSEvent keyEventWithType: NSEventTypeKeyDown location: NSZeroPoint modifierFlags: 0 timestamp: 0
        windowNumber: [w windowNumber] context: nil characters: c charactersIgnoringModifiers: c isARepeat: NO keyCode: 0]];
    }
}
- (NSString *)text { return [name currentEditor] ? [[name currentEditor] string] : [name stringValue]; }
@end

static Win *Make(NSString *title, CGFloat x, NSString *more)
{
  Win *r = [Win new];
  r->d = [Data new];
  r->d.title = title;
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: [NSString stringWithFormat:
    @"<column style=\"padding: 12px\"><box bind-hidden=\"hide\"><column><label bind=\"title\"/><field id=\"name\" no-outlet=\"yes\"/>"
    @"<view id=\"notes\" no-outlet=\"yes\" type=\"NSTextView\" keep=\"yes\" style=\"height: 80px\"/></column></box>"
    @"%@<label>below</label></column>", more] name: @"hide.trellis" error: &err];
  TRLoadOptions *o = [TRLoadOptions new];
  o.dataContext = r->d;
  r->box = doc ? [TRLoader loadDocument: doc owner: nil options: o error: &err] : nil;
  if (r->box == nil) { printf("     %s\n", [[err localizedDescription] UTF8String]); exit(1); }
  r->w = [[NSWindow alloc] initWithContentRect: NSMakeRect(x, 100, 300, 250) styleMask: NSTitledWindowMask
                                       backing: NSBackingStoreBuffered defer: NO];
  [r->w setReleasedWhenClosed: NO];
  [r->w setContentView: r->box];
  [r->box layoutTrellis];
  [r->w makeKeyAndOrderFront: nil];
  r->name = (NSTextField *)[TRLoader viewWithIdentifier: @"name" inView: r->box];
  r->other = (NSTextField *)[TRLoader viewWithIdentifier: @"other" inView: r->box];
  r->notes = (NSTextView *)[TRLoader viewWithIdentifier: @"notes" inView: r->box];
  return r;
}

static BOOL Tall(Win *a)
{
  CGFloat h = NSHeight([a->notes frame]);
  if (fabs(h - 80) >= 0.5) printf("     %.1f high\n", h);
  return fabs(h - 80) < 0.5;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      [NSApp finishLaunching];
      Win *a = Make(@"A", 20, @""), *b = Make(@"B", 340, @"");
      Expect("the text view is 80 high", Tall(a) && Tall(b));
      [a->w makeKeyAndOrderFront: nil];
      [a->w makeFirstResponder: a->name];
      [a type: @"alice"];
      [[a->name currentEditor] setSelectedRange: NSMakeRange(3, 2)];
      [a hide: YES];
      Expect("hidden, the field hasn't the keyboard", [a->name currentEditor] == nil && [[a text] isEqualToString: @"alice"]);
      [a type: @"Z"];
      [a hide: NO];
      Expect("shown, it has, with what was selected", [a->name currentEditor] != nil && NSEqualRanges([[a->name currentEditor] selectedRange], NSMakeRange(3, 2)));
      [a type: @"Q"];
      Expect("...and typing goes there", [[a text] isEqualToString: @"aliQ"]);
      Expect("the other window's is as it was", [[b text] length] == 0 && [[a->box window] firstResponder] != [b->w firstResponder]);
      Expect("the text view is 80 high after that", Tall(a) && Tall(b));

      [a->w makeFirstResponder: a->notes];
      [a type: @"note"];
      [a turn];
      Expect("...with a line typed", Tall(a) && [[a->notes string] isEqualToString: @"note"]);
      NSTextView *was = a->notes;
      [a->notes setSelectedRange: NSMakeRange(1, 2)];
      [a hide: YES];
      [a turn];
      [a hide: NO];
      [a turn];
      Expect("a text view gets the keyboard back too", [a->w firstResponder] == was && NSEqualRanges([was selectedRange], NSMakeRange(1, 2)));
      Expect("...80 high", Tall(a));
      NSMutableString *many = [NSMutableString string];
      for (int i = 0; i < 40; i++) [many appendString: @"line\n"];
      [a->notes setString: many];
      [a turn];
      Expect("...with 40 lines", Tall(a));
      [a->w makeFirstResponder: nil];
      [a->notes setString: @""];
      [a hide: YES]; [a hide: NO];
      [a turn];
      Expect("...and with none", Tall(a));
      Win *n = Make(@"N", 20, @"<view id=\"free\" no-outlet=\"yes\" type=\"NSTextView\"/>");
      NSTextView *free = (NSTextView *)[TRLoader viewWithIdentifier: @"free" inView: n->box];
      [free setString: @"one\ntwo\nthree"];
      [n->box layoutTrellis];
      [n turn];
      Expect("a text view without a height still sizes itself", [free isVerticallyResizable] && ![n->notes isVerticallyResizable]);
      [n->w close];
      Expect("nothing had the keyboard: nothing gets it", [a->w firstResponder] == a->w);

      /* Another field takes it meanwhile. */
      Win *c = Make(@"C", 660, @"<field id=\"other\" no-outlet=\"yes\"/>");
      [c->w makeFirstResponder: c->name];
      [c hide: YES];
      [c->w makeFirstResponder: c->other];
      [c hide: NO];
      Expect("another field has it now: it keeps it", [c->other currentEditor] != nil && [c->name currentEditor] == nil);
      [c hide: YES];
      [c->w makeFirstResponder: nil];
      [c hide: NO];
      Expect("...and that was the end of it", [c->name currentEditor] == nil);

      /* Hidden with the keyboard, and gone before it's shown. */
      [b->w makeFirstResponder: b->name];
      [b hide: YES];
      [b->name removeFromSuperview];
      b->name = nil;
      [b hide: NO];
      Expect("a field that's gone gets nothing", [b->w firstResponder] == b->w);
      [a->w close]; [b->w close]; [c->w close];
      printf("%s\n", gFail ? "HIDESHOW FAIL" : "HIDESHOW OK");
    }
  return gFail ? 1 : 0;
}
