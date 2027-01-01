/* A loading ring under reduced motion (0.14.6): it says that something is
   happening, so it goes on turning, as the platforms' own do; and a bar
   still takes its value. Prints PROGRESSMOTION OK. */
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

/* Starting is all there is to see of a ring from outside, headless. */
@interface NSProgressIndicator (Starts)
- (void)test_startAnimation:(id)sender;
@end
#import <objc/runtime.h>
static int gStarts;
@implementation NSProgressIndicator (Starts)
- (void)test_startAnimation:(id)sender { gStarts++; [self test_startAnimation: sender]; }
@end

static TRBoxView *Load(void)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString:
    @"<column style=\"width: 200px\"><progress id=\"ring\" no-outlet=\"yes\" spinner=\"yes\"/>"
    @"<progress id=\"bar\" no-outlet=\"yes\" max=\"10\" value=\"3\"/></column>" name: @"p.trellis" error: NULL];
  return [TRLoader loadDocument: d owner: nil error: NULL];
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      method_exchangeImplementations(class_getInstanceMethod([NSProgressIndicator class], @selector(startAnimation:)),
                                     class_getInstanceMethod([NSProgressIndicator class], @selector(test_startAnimation:)));
      [TRBoxView setReducesMotionOverride: @NO];
      TRBoxView *a = Load();
      Expect("a ring turns, a bar with a value doesn't", a != nil && gStarts == 1);
      [TRBoxView setReducesMotionOverride: @YES];
      gStarts = 0;
      TRBoxView *b = Load();
      Expect("under reduced motion the ring turns too", b != nil && gStarts == 1);
      NSProgressIndicator *bar = (NSProgressIndicator *)[TRLoader viewWithIdentifier: @"bar" inView: b];
      Expect("the bar has its value", [bar doubleValue] == 3 && ![bar isIndeterminate]);
      [bar setDoubleValue: 7];
      Expect("...and takes the next at once", [bar doubleValue] == 7);
      [TRBoxView setReducesMotionOverride: nil];
      printf("%s\n", gFail ? "PROGRESSMOTION FAIL" : "PROGRESSMOTION OK");
    }
  return gFail ? 1 : 0;
}
