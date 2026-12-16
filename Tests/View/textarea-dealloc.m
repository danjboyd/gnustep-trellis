/* A text area frees everything when it goes: its associated objects
   (Trellis's source element and markup ride on them) and its text
   network. GNUstep's -[NSTextView dealloc] set the class to NSTextView
   and finished in a second pass, which dropped libobjc2's hidden class
   and every associated object with it: about 15 KB per text area in
   Card Table. Plain and rich (rich="yes" swaps in its own container),
   loaded from markup, typed into, then dropped. Prints TEXTAREADEALLOC OK. */
#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "TRBoxView.h"
#import "TRLoader.h"
#import "TRTextArea.h"

static int gFail = 0, gLive = 0;
static char kKey;
static void Expect(const char *what, BOOL ok)
{
  printf("%s %s\n", ok ? "ok  " : "FAIL", what);
  fflush(stdout);
  if (!ok) gFail++;
}

@interface Sentinel : NSObject @end
@implementation Sentinel
- (instancetype)init { if ((self = [super init])) gLive++; return self; }
- (void)dealloc { gLive--; }
@end

/* Loads one text area, types into it in a window, drops it; YES when its
   associated object and its text storage were freed. */
static BOOL Cycle(NSString *attrs, BOOL *storageFreed)
{
  __weak NSTextStorage *weakStorage = nil;
  int before = gLive;
  @autoreleasepool
    {
      NSError *err = nil;
      NSString *src = [NSString stringWithFormat: @"<column><textarea id=\"t\" no-outlet=\"yes\" %@/></column>", attrs];
      TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: &err];
      TRBoxView *root = [TRLoader loadDocument: d owner: nil options: nil error: &err];
      NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 300, 200)
                                                styleMask: NSWindowStyleMaskTitled backing: NSBackingStoreBuffered defer: YES];
      [w setReleasedWhenClosed: NO];
      [w setContentView: root];
      TRTextArea *t = (TRTextArea *)[TRLoader viewWithIdentifier: @"t" inView: root];
      objc_setAssociatedObject(t, &kKey, [Sentinel new], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
      [w makeFirstResponder: t];
      [t insertText: @"some words"];
      weakStorage = [t textStorage];
      [w makeFirstResponder: nil];
      [w setContentView: [[NSView alloc] initWithFrame: NSZeroRect]];
      root = nil; t = nil; d = nil;
      [w close];
      w = nil;
    }
  @autoreleasepool { [[NSRunLoop currentRunLoop] runUntilDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]]; }
  *storageFreed = (weakStorage == nil);
  return gLive == before;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      BOOL storage = NO;
      BOOL assoc = Cycle(@"", &storage);
      Expect("a text area frees its associated objects", assoc);
      Expect("...and its text network", storage);
      assoc = Cycle(@"rich=\"yes\"", &storage);
      Expect("a rich text area (its own container) frees its associated objects", assoc);
      Expect("...and its text network", storage);
      int before = gLive;
      for (int i = 0; i < 50; i++) Cycle(i % 2 ? @"rich=\"yes\"" : @"", &storage);
      Expect("50 more, alternating: nothing left behind", gLive == before);
      printf("%s\n", gFail ? "TEXTAREADEALLOC FAIL" : "TEXTAREADEALLOC OK");
    }
  return gFail ? 1 : 0;
}
