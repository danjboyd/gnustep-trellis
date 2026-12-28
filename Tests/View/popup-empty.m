/* An empty <popup/> (an app fills its menu from code after loading)
   loads, alone, coloured, and restyled without its colour: GNUstep raises
   on the attributed title of a pop-up with no items (aimanager-next:
   Card Table's "Make this a card..." form didn't load on v0.13.5).
   Prints POPUPEMPTY OK. */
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

static TRBoxView *Load(NSString *src, NSError **err)
{
  TRMarkupDocument *d = [TRMarkupDocument documentWithString: src name: @"t.trellis" error: err];
  return d ? [TRLoader loadDocument: d owner: nil options: nil error: err] : nil;
}

int main(void)
{
  @autoreleasepool
    {
      [NSApplication sharedApplication];
      NSError *err = nil;
      TRBoxView *a = nil;
      @try { a = Load(@"<column><popup id=\"a\"/></column>", &err); }
      @catch (NSException *x) { printf("     raised: %s\n", [[x reason] UTF8String]); }
      Expect("an empty <popup/> loads", a != nil);

      TRBoxView *b = nil;
      err = nil;
      @try { b = Load(@"<column><popup id=\"b\" class=\"tinted\"/><button id=\"c\" class=\"tinted\" bordered=\"no\"/></column>"
                      @"<style> .tinted { color: #aa0000 } </style>", &err); }
      @catch (NSException *x) { printf("     raised: %s\n", [[x reason] UTF8String]); }
      Expect("an empty <popup/> and an untitled button with a colour load", b != nil);

      if (b)
        {
          NSWindow *w = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 200, 80) styleMask: NSWindowStyleMaskBorderless
                                                      backing: NSBackingStoreBuffered defer: NO];
          [w setReleasedWhenClosed: NO];
          [w setContentView: b];
          [b layoutTrellis];
          NSPopUpButton *p = (NSPopUpButton *)[TRLoader viewWithIdentifier: @"b" inView: b];
          BOOL ok = YES;
          @try
            {
              [b setTrellisClass: @"tinted" enabled: NO forSubview: p];   /* the colour goes */
              [b layoutTrellis];
              [p addItemsWithTitles: @[ @"Inbox", @"Later" ]];             /* filled from code */
              [b setTrellisClass: @"tinted" enabled: YES forSubview: p];
              [b layoutTrellis];
              [w display];
            }
          @catch (NSException *x) { ok = NO; printf("     raised: %s\n", [[x reason] UTF8String]); }
          Expect("restyled without and with its colour, then filled from code: no exception, items kept",
                 ok && [p numberOfItems] == 2 && [[p titleOfSelectedItem] isEqualToString: @"Inbox"]);
          [w close];
        }
    }
  printf("%s\n", gFail ? "POPUPEMPTY FAIL" : "POPUPEMPTY OK");
  return gFail ? 1 : 0;
}
