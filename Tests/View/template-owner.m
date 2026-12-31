/* +instantiateTemplate:ofDocument:owner:error: gives the copy's actions
   the owner as target, as loading a document does (0.14.6; from Mail:
   buttons in a row did nothing); its ids aren't outlets; an owner that
   doesn't answer an action, or none, leaves them to the responder chain.
   Prints TEMPLATEOWNER OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
@property (nonatomic, strong) id inside;        /* an outlet by name: no copy may set it */
@property (nonatomic, strong) id out;
@property (nonatomic) int goes;
@property (nonatomic, weak) id from;
@end
@implementation Owner
- (void)go:(id)sender { self.goes++; self.from = sender; }
@end

@interface Other : NSObject
@end
@implementation Other
@end

/* The end of the responder chain: the app's delegate. */
@interface Chain : NSObject <NSApplicationDelegate>
@property (nonatomic) int goes;
@end
@implementation Chain
- (void)go:(id)sender { self.goes++; }
@end

static NSString *const kDoc =
  @"<column><button id=\"out\" action=\"go:\">Out</button></column>\n"
  @"<template id=\"t\"><row id=\"r\" no-outlet=\"yes\"><button id=\"inside\" action=\"go:\">Inside</button>"
  @"<switch id=\"sw\" action=\"go:\"/><label id=\"nothing-by-this-name\">x</label></row></template>";

static NSView *V(NSView *r, NSString *i) { return [TRLoader viewWithIdentifier: i inView: r]; }

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: kDoc name: @"rows.trellis" error: &err];
      Owner *o = [Owner new];
      TRBoxView *page = [TRLoader loadDocument: d owner: o error: &err];
      Expect("the page's own button has the owner", page != nil && [(NSControl *)V(page, @"out") target] == o && o.out == V(page, @"out"));

      NSView *a = [TRLoader instantiateTemplate: @"t" ofDocument: d owner: o error: &err];
      if (a == nil) printf("     %s\n", [[err localizedDescription] UTF8String]);
      NSButton *in = (NSButton *)V(a, @"inside");
      NSControl *sw = (NSControl *)V(a, @"sw");
      Expect("a copy's button and switch have it too", in != nil && sw != nil && [in target] == o && [sw target] == o
             && sel_isEqual([in action], @selector(go:)) && sel_isEqual([sw action], @selector(go:)));
      Expect("its ids aren't outlets, and needn't be", o.inside == nil);
      [in performClick: nil];
      Expect("a click reaches the owner, once", o.goes == 1 && o.from == in);
      NSView *b = [TRLoader instantiateTemplate: @"t" ofDocument: d owner: o error: &err];
      [(NSButton *)V(b, @"inside") performClick: nil];
      Expect("so does one on the next copy", o.goes == 2 && o.from == V(b, @"inside"));

      o.out = nil;
      Expect("the page loaded again after a copy still sets its outlets", [TRLoader loadDocument: d owner: o error: &err] != nil && o.out != nil);

      /* As before: up the responder chain. */
      Chain *chain = [Chain new];
      [NSApp setDelegate: chain];
      int want = 0;
      for (NSUInteger i = 0; i < 3; i++)
        {
          const char *what[] = { "no owner: up the responder chain", "an owner without the action: the same",
                                 "a <template> element's copy: the same, though the page has an owner" };
          err = nil;
          NSView *c = i == 0 ? [TRLoader instantiateTemplate: @"t" ofDocument: d owner: nil error: &err]
                    : i == 1 ? [TRLoader instantiateTemplate: @"t" ofDocument: d owner: [Other new] error: &err]
                    : [TRLoader instantiateTemplateElement: d.templates[@"t"] ofDocument: d error: &err];
          NSButton *k = (NSButton *)V(c, @"inside");
          BOOL untargeted = k != nil && [k target] == nil && err == nil;
          [k performClick: nil];
          Expect(what[i], untargeted && chain.goes == ++want && o.goes == 2);
        }

      Expect("a template that isn't there is still an error",
             [TRLoader instantiateTemplate: @"none" ofDocument: d owner: o error: &err] == nil && err != nil);
      printf("%s\n", gFail ? "TEMPLATEOWNER FAIL" : "TEMPLATEOWNER OK");
    }
  return gFail ? 1 : 0;
}
