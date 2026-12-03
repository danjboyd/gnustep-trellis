/* Outlets (headless):
   - an object property, an object ivar and an _ivar are outlets;
   - an id whose -set<Id>: is some other method, or whose property is a
     scalar, is a load error of kind "outlet" naming the method, and the
     method is never called;
   - no-outlet="yes" means no assignment, even when a property matches;
   - a missing outlet is still an error without no-outlet.
   Prints OUTLETS OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRInspect.h"
#import "TRLint.h"

static int gFail = 0;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Owner : NSObject
{
@public
  NSTextField *plainIvar;
  NSButton *_underscored;
}
@property (nonatomic, strong) NSTextField *subject;
@property (nonatomic) NSInteger count;
@property (nonatomic, strong) NSTextField *quiet;
@property (nonatomic) int statusCalls;
@end
@implementation Owner
/* Not an outlet: a method that happens to be called -setStatus:. */
- (void)setStatus:(id)s { (void)s; self.statusCalls++; }
@end

static NSError *Load(NSString *src, Owner *owner, TRBoxView **out)
{
  NSError *err = nil;
  TRMarkupDocument *doc = [TRMarkupDocument documentWithString: src name: @"outlets.trellis" error: &err];
  TRBoxView *b = doc ? [TRLoader loadDocument: doc owner: owner options: nil error: &err] : nil;
  if (out) *out = b;
  return b ? nil : err;
}

int main(void)
{
  @autoreleasepool
    {
     @try {
      [NSApplication sharedApplication];
      Owner *o = [Owner new];
      TRBoxView *box = nil;
      NSError *err = Load(@"<column><field id=\"subject\"/><label id=\"plainIvar\">x</label><button id=\"underscored\">b</button></column>", o, &box);
      Expect("object property, ivar and _ivar ids load", err == nil && box != nil);
      Expect("the property got its field", [o.subject isKindOfClass: [NSTextField class]]);
      Expect("the plain ivar got its label", [o->plainIvar isKindOfClass: [NSTextField class]]);
      Expect("the _ivar got its button", [o->_underscored isKindOfClass: [NSButton class]]);

      err = Load(@"<column><label id=\"status\">Saved</label></column>", o, NULL);
      Expect("an id clashing with an unrelated -setStatus: is an outlet error",
             err != nil && [[err localizedDescription] rangeOfString: @"setStatus:"].location != NSNotFound
             && [[err localizedDescription] rangeOfString: @"isn't an outlet"].location != NSNotFound);
      Expect("...and -setStatus: was never called", o.statusCalls == 0);

      err = Load(@"<column><label id=\"count\">3</label></column>", o, NULL);
      Expect("an id naming a scalar property is an outlet error", err != nil
             && [[err localizedDescription] rangeOfString: @"isn't an outlet"].location != NSNotFound);

      err = Load(@"<column><label id=\"status\" no-outlet=\"yes\">Saved</label><field id=\"quiet\" no-outlet=\"yes\"/></column>", o, &box);
      Expect("no-outlet=\"yes\" loads despite the clash", err == nil && box != nil && o.statusCalls == 0);
      Expect("no-outlet=\"yes\" means no assignment, even with a matching property", o.quiet == nil);

      err = Load(@"<column><label id=\"nothing\">x</label></column>", o, NULL);
      Expect("a missing outlet is still an error", err != nil
             && [[err localizedDescription] rangeOfString: @"has no outlet named"].location != NSNotFound);

      TRInspectOptions *io = [TRInspectOptions new];
      io.ownerClass = [Owner class];
      TRMarkupDocument *ld = [TRMarkupDocument documentWithString: @"<column>\n  <label id=\"status\">Saved</label>\n</column>" name: @"lint.trellis" error: NULL];
      NSArray *fs = TRLintFindingsForDocument(ld, @[ @400 ], io);
      TRLintFinding *f = [fs firstObject];
      Expect("lint against the owner class reports the clash as an outlet finding at its line",
             [fs count] == 1 && [f.rule isEqual: TRLintRuleOutlet] && f.line == 2
             && [f.message rangeOfString: @"setStatus:"].location != NSNotFound);

      /* bindsOutlets = NO: a document used as data, the owner only the
         target of actions. */
      {
        Owner *d = [Owner new];
        TRLoadOptions *lo = [TRLoadOptions new];
        Expect("bindsOutlets defaults to YES", lo.bindsOutlets && [TRInspectOptions new].bindsOutlets);
        lo.bindsOutlets = NO;
        NSError *e2 = nil;
        TRMarkupDocument *dd = [TRMarkupDocument documentWithString:
          @"<column><label id=\"status\">Saved</label><field id=\"subject\"/><label id=\"briefTitle\">Brief</label></column>"
                                                               name: @"data.trellis" error: NULL];
        TRBoxView *db = [TRLoader loadDocument: dd owner: d options: lo error: &e2];
        Expect("bindsOutlets NO: clashing, matching and unknown ids all load", db != nil);
        Expect("...nothing is assigned or called", d.subject == nil && d.statusCalls == 0);
        Expect("...and the ids still name the views", [[TRLoader viewWithIdentifier: @"briefTitle" inView: db] isKindOfClass: [NSTextField class]]);
        TRInspectOptions *no = [TRInspectOptions new];
        no.ownerClass = [Owner class];
        no.bindsOutlets = NO;
        Expect("lint with bindsOutlets NO reports no outlet finding", [TRLintFindingsForDocument(dd, @[ @400 ], no) count] == 0);
      }
     } @catch (NSException *x) {
      printf("FAIL exception: %s: %s\n", [[x name] UTF8String], [[x reason] UTF8String]);
      gFail++;
     }
    }
  printf("%s\n", gFail ? "OUTLETS FAIL" : "OUTLETS OK");
  return gFail ? 1 : 0;
}
