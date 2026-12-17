/* A <view type="NSTextView"> Trellis loads is freed whole (GNUstep): its
   -dealloc used to change its class and finish later, dropping libobjc2's
   hidden class with the associated objects Trellis gives each view, about
   9 KB a load (Card Table's endurance run, AIManager's Work screen with
   two). Loads one, a subclass of the app's and a <textarea> 200 times
   each in one window and checks the heap (glibc's in-use bytes) grows by
   less than 2 KB a load; a text view the app makes itself still works and
   is freed; an app's own subclass of TRTextView is freed with its ivars.
   Prints TEXTVIEWLEAK OK. */
#import <AppKit/AppKit.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#if defined(__GLIBC__)
#import <malloc.h>
#endif

static int gFail;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail = 1;
}

@interface AppTextView : NSTextView
@end
@implementation AppTextView
@end

/* An app's own text view on TRTextView, made by the app, with an ivar. */
@interface Payload : NSObject
@end
@implementation Payload
@end
@interface ChatView : TRTextView
{
@public
  Payload *payload;
}
@end
@implementation ChatView
@end

static void Spin(void) { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.005]]; }

int main(void)
{
  @autoreleasepool { [NSApplication sharedApplication]; }
  NSWindow *w;
  @autoreleasepool
    {
      w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 400, 300) styleMask: NSWindowStyleMaskBorderless
                                        backing: NSBackingStoreBuffered defer: NO];
      [w setReleasedWhenClosed: NO];
      [w orderFront: nil];
    }
  NSArray *cases = @[ @"<view id=\"t\" type=\"NSTextView\"/>", @"<view id=\"t\" type=\"AppTextView\"/>", @"<textarea id=\"t\">x</textarea>" ];
  for (NSString *c in cases)
    {
      __weak NSView *gone = nil;
#if defined(__GLIBC__)
      size_t at = 0;
#endif
      for (int r = 1; r <= 220; r++)
        {
          @autoreleasepool
            {
              NSError *err = nil;
              NSString *m = [NSString stringWithFormat: @"<column style=\"padding: 4px\">%@</column>", c];
              TRBoxView *root = [TRLoader loadDocument: [TRMarkupDocument documentWithString: m name: @"t.trellis" error: &err]
                                                 owner: nil options: nil error: &err];
              [w setContentView: root];
              [root setFrame: NSMakeRect(0, 0, 400, 300)];
              [root layoutTrellis];
              NSTextView *tv = (NSTextView *)[TRLoader viewWithIdentifier: @"t" inView: root];
              [tv setString: @"some text"];
              [w display];
              if (r == 220) gone = tv;
              [w setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
            }
          @autoreleasepool { Spin(); }
#if defined(__GLIBC__)
          if (r == 20) { struct mallinfo2 mi = mallinfo2(); at = mi.uordblks + mi.hblkhd; }
#endif
        }
      char what[200];
#if defined(__GLIBC__)
      struct mallinfo2 mi = mallinfo2();
      double kb = ((double)(mi.uordblks + mi.hblkhd) - (double)at) / 1024.0 / 200;
      snprintf(what, sizeof what, "%s: freed, and the heap grows under 2 KB a load (%.2f)", [c UTF8String], kb);
      Expect(what, gone == nil && kb < 2.0);
#else
      snprintf(what, sizeof what, "%s: freed", [c UTF8String]);
      Expect(what, gone == nil);
#endif
    }
  @autoreleasepool
    {
      __weak NSTextView *gone = nil;
      @autoreleasepool
        {
          NSTextView *own = [[NSTextView alloc] initWithFrame: NSMakeRect(0, 0, 200, 100)];
          [[w contentView] addSubview: own];
          [own setString: @"mine"];
          [w display];
          Expect("a text view the app makes keeps its text", [[own string] isEqualToString: @"mine"]);
          gone = own;
          [own removeFromSuperview];
        }
      Spin();
      Expect("and is freed", gone == nil);
    }
  /* TRTextView: an app's subclass, made with -initWithFrame:, is freed
     whole: its ivars released, and the heap flat. */
  {
    __weak Payload *held = nil;
    __weak ChatView *gone = nil;
#if defined(__GLIBC__)
    size_t at = 0;
#endif
    for (int r = 1; r <= 220; r++)
      {
        @autoreleasepool
          {
            ChatView *cv = [[ChatView alloc] initWithFrame: NSMakeRect(0, 0, 300, 200)];
            cv->payload = [Payload new];
            [[w contentView] addSubview: cv];
            [cv setString: @"a message\nanother"];
            [w display];
            if (r == 220) { held = cv->payload; gone = cv; }
            [cv removeFromSuperview];
          }
        @autoreleasepool { Spin(); }
#if defined(__GLIBC__)
        if (r == 20) { struct mallinfo2 mi = mallinfo2(); at = mi.uordblks + mi.hblkhd; }
#endif
      }
    char what[200];
#if defined(__GLIBC__)
    struct mallinfo2 mi = mallinfo2();
    double kb = ((double)(mi.uordblks + mi.hblkhd) - (double)at) / 1024.0 / 200;
    snprintf(what, sizeof what, "an app's TRTextView subclass: freed with its ivars, the heap under 2 KB a view (%.2f)", kb);
    Expect(what, gone == nil && held == nil && kb < 2.0);
#else
    Expect("an app's TRTextView subclass: freed with its ivars", gone == nil && held == nil);
#endif
  }
  [w close];
  printf("%s\n", gFail ? "TEXTVIEWLEAK FAIL" : "TEXTVIEWLEAK OK");
  return gFail;
}
